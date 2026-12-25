// Unlocks Apple's Sing engine (MediaPlaybackCore) in Music and drives it. Interface in Sing.h.
#import "Sing.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <os/log.h>
#import <stdatomic.h>

static os_log_t gLog;
static __weak id gEngine;                 // MPCPlaybackEngine
static float gAmount;                     // 0 = normal vocals, 1 = as low as Apple allows
static _Atomic(uint64_t) gBlocks;         // audio blocks that went through Apple's controller

// States of Apple's controller.
enum { kModelReady = 2, kPreparing = 3, kPrepared = 4, kOn = 5, kOff = 6, kFailed = 8 };

#define SEL_(s) sel_registerName(s)
static id    Get(id o, const char *s)   { return ((id (*)(id, SEL))objc_msgSend)(o, SEL_(s)); }
static BOOL  GetB(id o, const char *s)  { return ((BOOL (*)(id, SEL))objc_msgSend)(o, SEL_(s)); }
static void  SetB(id o, const char *s, BOOL v) { ((void (*)(id, SEL, BOOL))objc_msgSend)(o, SEL_(s), v); }
static void *IvarPtr(id o, const char *n) {
    Ivar v = o ? class_getInstanceVariable(object_getClass(o), n) : NULL;
    return v ? (char *)(__bridge void *)o + ivar_getOffset(v) : NULL;
}
static IMP Swap(Class c, const char *name, IMP imp) {
    Method m = c ? class_getInstanceMethod(c, SEL_(name)) : NULL;
    if (!m) { os_log_error(gLog, "missing: %{public}s", name); return NULL; }
    IMP old = method_getImplementation(m);
    if (!class_addMethod(c, SEL_(name), imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    return old;
}

#pragma mark 1. Device support
// On Intel Macs, this function always answers no.
extern bool MSVDeviceSupportsVocalAttenuation(void) __attribute__((weak_import));
static bool Supported(void) { return true; }
__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *new, *old; } kInterpose = { (void *)Supported, (void *)MSVDeviceSupportsVocalAttenuation };

#pragma mark 2. Vocal model
// macOS does not ship Sing's model, so the controller gets the one from Voice Isolation.
static NSString *const kModels = @"/System/Library/Components/AudioDSP.component/Contents/Resources/Tunings";
static id MacModel(void) {
    NSString *plist = [kModels stringByAppendingPathComponent:@"Generic/AU/SoundIsolation/aufx-vois-appl-nnet-vi-v0.plist"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plist];
    id m = info ? [objc_getClass("MPCVocalAttenuationModel") new] : nil;
    if (!m) return nil;
    NSDictionary *values = @{ @"basePath": kModels, @"plistPath": plist, @"identifier": @"macOS-voice-isolation-v0", @"batchSize": @1, @"processingDelay": @0.05,
        @"sampleRate": info[@"SampleRate"] ?: @48000, @"blockSize": info[@"BlockSize"] ?: @0, @"lookaheadSize": info[@"LookaheadSize"] ?: @0, @"taskIteration": info[@"TaskIteration"] ?: @1 };
    [m setValuesForKeysWithDictionary:values];
    return m;
}
static void Prepare(id self, SEL _cmd, void (^done)(NSInteger, NSError *)) {
    id model = MacModel();
    if (model) ((void (*)(id, SEL, id))objc_msgSend)(self, SEL_("setModel:"), model);
    long *state = IvarPtr(self, "_state");
    if (state && model) *state = kModelReady;
    os_log(gLog, "model: %{public}@", model ?: @"not found");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ if (done) done(model ? 2 : 3, model ? nil : [NSError errorWithDomain:@"dev.singintel" code:1 userInfo:nil]); });
}

#pragma mark 3. Direction
// This model isolates vocals while Sing's removes them, so the level changes sign when it is applied.
static void (*gApply)(id, SEL);
static void Apply(id self, SEL _cmd) {
    float *level = IvarPtr(self, "_level");
    if (!level) { gApply(self, _cmd); return; }
    float asked = *level;
    *level = -fabsf(asked);
    gApply(self, _cmd);
    *level = asked;
}

#pragma mark 4. Low Power Mode
// Apple turns Sing off in Low Power Mode. Only this check is skipped: the Mac's own setting does not change,
// and Apple's other protections (heat, late audio) stay on.
@interface SingPower : NSObject @end
@implementation SingPower
- (BOOL)isLowPowerModeEnabled { return NO; }
@end
static void (*gSetPower)(id, SEL, id);
static void SetPower(id self, SEL _cmd, id monitor) { static SingPower *p; if (!p) p = [SingPower new]; gSetPower(self, _cmd, p); }

#pragma mark 5. Controller and songs
static void (*gInitStack)(id, SEL);
static void Adopt(id self) {
    gEngine = self;
    id controller = Get(self, "vocalAttenuationController");
    BOOL byApple = controller != nil;
    if (!controller) {
        controller = ((id (*)(id, SEL, id))objc_msgSend)([objc_getClass("MPCWhiskyController") alloc], SEL_("initWithPlaybackEngine:"), self);
        Ivar v = class_getInstanceVariable(object_getClass(self), "_vocalAttenuationController");
        if (v && controller) object_setIvarWithStrongDefault(self, v, controller);
    }
    os_log(gLog, "controller: %{public}s, made by %{public}s", controller ? class_getName([controller class]) : "none", byApple ? "Apple" : "sing-intel");
}
static void InitStack(id self, SEL _cmd) { gInitStack(self, _cmd); Adopt(self); }

static void (*gProcess)(id, SEL, void *, int64_t, int64_t, uint32_t, void *, int64_t *, uint32_t *);
static void Process(id self, SEL _cmd, void *tap, int64_t index, int64_t frames, uint32_t flags, void *list, int64_t *outFrames, uint32_t *outFlags) {
    gProcess(self, _cmd, tap, index, frames, flags, list, outFrames, outFlags);
    atomic_fetch_add_explicit(&gBlocks, 1, memory_order_relaxed);
}

static BOOL IsHLS(id item) { return [item respondsToSelector:SEL_("isHLSAsset")] && GetB(item, "isHLSAsset"); }
static BOOL ItemSupports(id self, SEL _cmd) { return ![self respondsToSelector:SEL_("hasVideo")] || !GetB(self, "hasVideo"); }
static BOOL ItemConfigured(id self, SEL _cmd) { return !IsHLS(self); }
static NSInteger ItemAssetType(id self, SEL _cmd) { return IsHLS(self) ? 3 : 1; }   // 3 and above is HLS, which Sing refuses
static BOOL ItemDownloaded(id self, SEL _cmd) { return NO; }

// The song that is playing, as Music announces it.
static __weak id gActive;
static void Attach(void);
static void (*gDidBecomeActive)(id, SEL);
static void DidBecomeActive(id self, SEL _cmd) {
    gDidBecomeActive(self, _cmd);
    gActive = self;
    dispatch_async(dispatch_get_main_queue(), ^{ Attach(); });
}

void SingInstall(void) {
    gLog = os_log_create("dev.singintel", "apple");
    Class processor = objc_getClass("MPCVocalAttenuationProcessorImplementation"), controller = objc_getClass("MPCWhiskyController");
    Swap(objc_getClass("MPCVocalAttenuationModelProviderImplementation"), "prepareWithCompletion:", (IMP)Prepare);
    gApply = (void *)Swap(processor, "_applyAttenuationLevelToAudioUnit", (IMP)Apply);
    gSetPower = (void *)Swap(objc_getClass("MPCVocalAttenuationPolicyControllerParameters"), "setLowPowerModeMonitor:", (IMP)SetPower);
    gProcess = (void *)Swap(controller, "processTap:sampleIndex:numberFrames:flags:audioBufferList:numberFramesOut:flagsOut:", (IMP)Process);
    gInitStack = (void *)Swap(objc_getClass("MPCPlaybackEngine"), "_initializePlaybackStack", (IMP)InitStack);
    Class item = objc_getClass("ITMPAVItem");
    if (item) {
        class_replaceMethod(item, SEL_("supportsVocalAttenuation"), (IMP)ItemSupports, "c16@0:8");
        class_replaceMethod(item, SEL_("isConfiguredForVocalAttenuation"), (IMP)ItemConfigured, "c16@0:8");
        class_addMethod(item, SEL_("loadedAudioAssetType"), (IMP)ItemAssetType, "q16@0:8");
        class_addMethod(item, SEL_("isDownloadedAsset"), (IMP)ItemDownloaded, "c16@0:8");
        gDidBecomeActive = (void *)Swap(item, "_didBecomeActivePlayerItem", (IMP)DidBecomeActive);
    }
    os_log(gLog, "installed, device supported: %d", MSVDeviceSupportsVocalAttenuation ? MSVDeviceSupportsVocalAttenuation() : -1);
}

#pragma mark 6. Commands
// Sing refuses HLS streams, even in AAC. Music has a hidden "noHLS" switch that makes it load the plain AAC file.
// It is only set in memory: nothing is written to the settings, and it goes away when Music quits.
// - AAC with Atmos off: always on. The quality is the same and Sing is ready right away.
// - Lossless or Atmos: on only while the vocals are lowered.
static NSInteger Setting(NSString *key, NSInteger missing) {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, kCFPreferencesCurrentApplication));
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : missing;
}
static void ChooseStream(void) {
    static BOOL active;
    BOOL lossless = Setting(@"losslessEnabled", 0) && Setting(@"preferredStreamPlaybackAudioQuality", 10) > 10;   // 10 = AAC
    BOOL atmos = Setting(@"preferredDolbyAtmosPlaySetting", 10) != 30;                                             // 30 = off
    BOOL plain = gAmount > 0 || (!lossless && !atmos);
    if (plain == active) return;
    active = plain;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *args = [[d volatileDomainForName:NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary new];
    args[@"noHLS"] = plain ? @1 : nil;
    [d removeVolatileDomainForName:NSArgumentDomain];
    [d setVolatileDomain:args forName:NSArgumentDomain];
    os_log(gLog, "plain AAC file: %d (lossless %d, atmos %d, sing %d)", plain, lossless, atmos, gAmount > 0);
}

static id Controller(void) { id e = gEngine; return e ? Get(e, "vocalAttenuationController") : nil; }
static long StateOf(id c) { long *s = IvarPtr(c, "_state"); return s ? *s : 0; }
static void Update(id c, long state) { ((void (*)(id, SEL, long))objc_msgSend)(c, SEL_("_updateState:"), state); }
static float Convert(id c, const char *sel, float v) { return ((float (*)(id, SEL, float))objc_msgSend)(c, SEL_(sel), v); }
static void SetF(id o, const char *sel, float v) { ((void (*)(id, SEL, float))objc_msgSend)(o, SEL_(sel), v); }

static void ApplyLevel(id c) {
    float *low = IvarPtr(c, "_minVocalLevel"), *high = IvarPtr(c, "_maxVocalLevel");
    float min = low ? *low : 5, max = high ? *high : 100;
    SetF(gEngine, "setVocalLevel:", max - gAmount * (max - min));
}
static id CurrentItem(void) {
    id active = gActive; if (active) return active;
    id e = gEngine, q = [e respondsToSelector:SEL_("queueController")] ? Get(e, "queueController") : nil;
    return [q respondsToSelector:SEL_("currentItem")] ? Get(q, "currentItem") : nil;
}
// Apple only adds Sing to songs that load while it is on. For the song already playing, this calls the same Apple
// method right away, once per song.
static __weak id gAttached;
static void Attach(void) {
    id c = Controller(), item = CurrentItem();
    if (!c || !item || item == gAttached || StateOf(c) != kOn || IsHLS(item) || !GetB(item, "isAssetLoaded")) return;
    AVPlayerItem *player = Get(item, "playerItem");
    if (!player) return;
    gAttached = item;
    MTAudioProcessingTapRef tap = ((MTAudioProcessingTapRef (*)(id, SEL))objc_msgSend)(c, SEL_("audioProcessingTap"));
    for (AVAudioMixInputParameters *i in player.audioMix.inputParameters) if (tap && i.audioTapProcessor == tap) { os_log(gLog, "already added by Apple"); return; }
    BOOL ok = ((BOOL (*)(id, SEL, id))objc_msgSend)(c, SEL_("configureQueueItem:"), item);
    os_log(gLog, "added while playing: %d, tracks %lu, protected %d", ok, (unsigned long)player.asset.tracks.count, player.asset.hasProtectedContent);
}
static void Enable(id c, BOOL on) {
    id p = Get(c, "processor");
    SetB(gEngine, "setVocalAttenuationEnabled:", on);
    SetB(p, "setEnabled:", on);
    Update(c, GetB(p, "isEnabled") ? kOn : kOff);
    ((void (*)(id, SEL))objc_msgSend)(c, SEL_("_updateShutdownSequence"));
    os_log(gLog, "Sing %{public}s, state %ld", on ? "on" : "off", StateOf(c));
    if (on) Attach();
}
static void Sync(void);
// Same steps as -[MPCWhiskyController prepareForProcessing], which cannot be called from outside.
static void PrepareProcessing(id c) {
    Update(c, kPreparing);
    void (^done)(NSInteger, NSError *) = ^(NSInteger state, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (state != 2 || error) { os_log_error(gLog, "preparation failed: %{public}@", error); Update(c, kFailed); return; }
            id p = Get(c, "processor");
            float *low = IvarPtr(c, "_minVocalLevel"), *high = IvarPtr(c, "_maxVocalLevel"), *level = IvarPtr(c, "_vocalLevel");
            float a = ((float (*)(id, SEL))objc_msgSend)(p, SEL_("maxLevel")), b = ((float (*)(id, SEL))objc_msgSend)(p, SEL_("minLevel"));
            if (low) *low = Convert(c, "_vocalLevelForProcessorLevel:", a);
            if (high) *high = Convert(c, "_vocalLevelForProcessorLevel:", b);
            if (level) SetF(p, "setLevel:", Convert(c, "_processorLevelForVocalLevel:", *level));
            os_log(gLog, "ready, levels %.0f to %.0f", low ? *low : -1, high ? *high : -1);
            Update(c, kPrepared);
            Sync();
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        ((void (*)(id, SEL, id, id))objc_msgSend)(Get(c, "processor"), SEL_("prepareWithModel:completion:"), Get(Get(c, "modelProvider"), "model"), done);
    });
}
// Brings Apple's controller to where the slider is.
static void Sync(void) {
    id c = Controller();
    long state = StateOf(c);
    if (!c) return;
    if (gAmount > 0) {
        if (state == kModelReady) PrepareProcessing(c);
        else if (state == kPrepared || state == kOff) { ApplyLevel(c); Enable(c, YES); }
        else if (state == kOn) ApplyLevel(c);
    } else if (state == kOn) Enable(c, NO);
}

void SingSetAmount(float amount) {
    amount = fminf(fmaxf(amount, 0), 1);
    gAmount = amount;
    ChooseStream();
    Sync();
}
float SingAmount(void) { return gAmount; }

SingState SingCurrentState(void) {
    ChooseStream();   // also follows changes in Music's settings
    static uint64_t last; static CFAbsoluteTime when, moving;
    uint64_t now = atomic_load(&gBlocks);
    CFAbsoluteTime t = CFAbsoluteTimeGetCurrent();
    if (now != last) { if (t - when > 1.5) os_log(gLog, "audio goes through Sing"); last = now; when = t; }
    id c = Controller(), item = CurrentItem();
    if (gAmount > 0) { long state = StateOf(c); if (state == kModelReady || state == kPrepared || state == kOff) Sync(); Attach(); }
    Ivar blocked = c ? class_getInstanceVariable(object_getClass(c), "_disabledState") : NULL;
    if (gAmount > 0 && blocked && object_getIvar(c, blocked)) return SingStateOverload;   // heat or late audio: Apple's decision
    if (t - when <= 1.5) return gAmount > 0 ? SingStateActive : SingStateReady;
    // No audio comes through. If the song has still been moving for 2 s, Sing is not on it.
    AVPlayerItem *player = [item respondsToSelector:SEL_("playerItem")] ? Get(item, "playerItem") : nil;
    BOOL playing = player.timebase && CMTimebaseGetRate(player.timebase) > 0;
    if (!playing || gAmount <= 0) moving = t;
    return t - moving > 2 ? SingStateMissed : SingStateNoAudio;
}
