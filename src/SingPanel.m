#import "SingPanel.h"
#import "Sing.h"
#import <QuartzCore/QuartzCore.h>

static NSString *Text(NSString *en, NSString *fr, NSString *zh, NSString *ru) {
    NSString *lang = NSLocale.preferredLanguages.firstObject;
    return [lang hasPrefix:@"fr"] ? fr : [lang hasPrefix:@"zh"] ? zh : [lang hasPrefix:@"ru"] ? ru : en;
}

static const CGFloat kWidth = 52, kHeight = 176, kMargin = 20;

@interface SingSlider : NSView
@property (nonatomic) CGFloat voice;      // 1 = normal vocals, 0 = lowest
@property (nonatomic) CGFloat lastLow;    // last low setting, used again on click
@end

@implementation SingSlider { CALayer *_fill; NSImageView *_icon; CGFloat _dragStart, _voiceStart; BOOL _moved; }

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _voice = 1; _lastLow = 0;
    self.wantsLayer = YES;
    self.layer.cornerRadius = kWidth / 2;
    self.layer.masksToBounds = YES;
    _fill = [CALayer layer];
    [self.layer addSublayer:_fill];
    NSImage *mic = [NSImage imageWithSystemSymbolName:@"music.microphone" accessibilityDescription:nil] ?: [NSImage imageWithSystemSymbolName:@"music.mic" accessibilityDescription:nil];
    _icon = [NSImageView imageViewWithImage:[mic imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:19 weight:NSFontWeightSemibold]]];
    _icon.frame = NSMakeRect(0, 12, kWidth, 28);
    _icon.wantsLayer = YES;
    [self addSubview:_icon];
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilitySliderRole;
    self.accessibilityLabel = Text(@"Vocal volume", @"Volume de la voix", @"人声音量", @"Громкость голоса");
    [self refreshAnimated:NO];
    return self;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (id)accessibilityValue { return @(lround(self.voice * 100)); }
- (BOOL)accessibilityPerformIncrement { [self setVoice:self.voice + 0.1 animated:YES]; return YES; }
- (BOOL)accessibilityPerformDecrement { [self setVoice:self.voice - 0.1 animated:YES]; return YES; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self refreshAnimated:NO]; }

- (void)refreshAnimated:(BOOL)animated {
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    [CATransaction setAnimationDuration:0.25];
    _fill.backgroundColor = [NSColor colorWithWhite:1 alpha:0.88].CGColor;
    _fill.frame = CGRectMake(0, 0, kWidth, round(kHeight * self.voice));
    [CATransaction commit];
    _icon.contentTintColor = self.voice * kHeight > 26 ? [NSColor colorWithWhite:0.12 alpha:0.9] : NSColor.labelColor;
}

- (void)setVoice:(CGFloat)voice animated:(BOOL)animated {
    _voice = fmin(fmax(voice, 0), 1);
    if (_voice > 0.98) _voice = 1;
    SingSetAmount(1 - _voice);
    [self refreshAnimated:animated];
    self.toolTip = _voice >= 1 ? Text(@"Normal vocals", @"Voix normale", @"正常人声", @"Обычный голос")
        : [NSString stringWithFormat:Text(@"Vocals at %ld%%", @"Voix à %ld %%", @"人声 %ld%%", @"Голос: %ld %%"), lround(_voice * 100)];
}

- (void)mouseDown:(NSEvent *)event { _dragStart = event.locationInWindow.y; _voiceStart = self.voice; _moved = NO; }

- (void)mouseDragged:(NSEvent *)event {
    CGFloat delta = event.locationInWindow.y - _dragStart;
    if (!_moved && fabs(delta) < 3) return;
    _moved = YES;
    [self setVoice:_voiceStart + delta / kHeight animated:NO];
}

// A click switches between normal vocals and the last low setting.
- (void)mouseUp:(NSEvent *)event {
    if (_moved) { if (self.voice < 1) self.lastLow = self.voice; return; }
    [self setVoice:self.voice < 1 ? 1 : self.lastLow animated:YES];
}

- (void)scrollWheel:(NSEvent *)event {
    CGFloat step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / kHeight : event.scrollingDeltaY * 0.05;
    [self setVoice:self.voice + (event.directionInvertedFromDevice ? -step : step) animated:NO];
    if (self.voice < 1) self.lastLow = self.voice;
}
@end

@interface SingPanelController : NSObject
@property NSPanel *panel, *bubble;
@property SingSlider *slider;
@property NSTextField *message;
@property (weak) NSWindow *host;
@property NSMenuItem *menuItem;
@property NSInteger missedTicks;
@property BOOL hidden;
@end

static SingPanelController *gController;

static NSPanel *GlassPanel(NSSize size, CGFloat radius, NSView *content) {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:(NSRect){ NSZeroPoint, size } styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    panel.opaque = NO; panel.backgroundColor = NSColor.clearColor; panel.hasShadow = NO;
    panel.becomesKeyOnlyIfNeeded = YES; panel.releasedWhenClosed = NO; panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = NSWindowCollectionBehaviorFullScreenAuxiliary;
    NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:(NSRect){ NSZeroPoint, size }];
    glass.cornerRadius = radius;
    glass.contentView = content;
    panel.contentView = glass;
    return panel;
}

@implementation SingPanelController

- (instancetype)init {
    self = [super init];
    _slider = [[SingSlider alloc] initWithFrame:NSMakeRect(0, 0, kWidth, kHeight)];
    _panel = GlassPanel(NSMakeSize(kWidth, kHeight), kWidth / 2, _slider);
    _message = [NSTextField wrappingLabelWithString:@""];
    _message.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    _message.frame = NSMakeRect(16, 10, 214, 32);
    NSView *holder = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 246, 52)];
    [holder addSubview:_message];
    _bubble = GlassPanel(holder.frame.size, 20, holder);
    _bubble.ignoresMouseEvents = YES;
    [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSWindowDidBecomeMainNotification, NSWindowDidResizeNotification, NSWindowDidEndLiveResizeNotification, NSWindowDidExitFullScreenNotification, NSWindowDidEnterFullScreenNotification])
        [center addObserver:self selector:@selector(windowChanged:) name:name object:nil];
    return self;
}

- (void)windowChanged:(NSNotification *)note {
    NSWindow *w = note.object;
    if (w == self.host) [self place];
    else if ([note.name isEqualToString:NSWindowDidBecomeMainNotification]) [self attach:w];
}

// Only a large normal window, so neither the settings nor the MiniPlayer.
- (void)attach:(NSWindow *)w {
    if (self.hidden || !(w.styleMask & NSWindowStyleMaskTitled) || [w isKindOfClass:NSPanel.class] || w.frame.size.width < 600 || w.frame.size.height < 400) return;
    [self.panel.parentWindow removeChildWindow:self.panel];
    self.host = w;
    [self place];
    [w addChildWindow:self.panel ordered:NSWindowAbove];
}

- (void)place {
    NSRect f = self.host.frame;
    NSPoint origin = NSMakePoint(NSMaxX(f) - kWidth - kMargin, round(NSMidY(f) - kHeight / 2));
    [self.panel setFrameOrigin:origin];
    [self.bubble setFrameOrigin:NSMakePoint(origin.x - self.bubble.frame.size.width - 12, origin.y + (kHeight - self.bubble.frame.size.height) / 2)];
}

- (void)tick {
    SingState state = SingCurrentState();
    if (state == SingStateOverload && self.slider.voice < 1) {
        [self.slider setVoice:1 animated:YES];
        [self show:Text(@"Your Mac can't keep up. Vocals are back to normal.", @"Le Mac n'arrive pas à suivre. La voix est revenue à la normale.", @"这台 Mac 处理不过来，人声已恢复正常。", @"Mac не успевает. Голос снова обычный.") for:6];
        return;
    }
    BOOL wants = SingAmount() > 0;
    self.missedTicks = wants && state == SingStateMissed ? self.missedTicks + 1 : 0;
    if (self.missedTicks > 4) [self show:Text(@"Sing missed this song. Play it again.", @"Sing a raté ce morceau. Relance-le.", @"Sing 没赶上这首歌，请重新播放。", @"Sing пропустил эту песню. Включи её заново.") for:2];
}

- (void)show:(NSString *)text for:(NSTimeInterval)seconds {
    self.message.stringValue = text;
    if (!self.bubble.parentWindow && self.panel.visible) [self.panel addChildWindow:self.bubble ordered:NSWindowAbove];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideBubble) object:nil];
    [self performSelector:@selector(hideBubble) withObject:nil afterDelay:seconds];
}

- (void)hideBubble { [self.bubble.parentWindow removeChildWindow:self.bubble]; [self.bubble orderOut:nil]; }

- (void)toggle:(id)sender {
    self.hidden = !self.hidden;
    self.menuItem.state = self.hidden ? NSControlStateValueOff : NSControlStateValueOn;
    if (self.hidden) { [self hideBubble]; [self.panel.parentWindow removeChildWindow:self.panel]; [self.panel orderOut:nil]; [self.slider setVoice:1 animated:NO]; }
    else [self attach:NSApp.mainWindow ?: self.host];
}
@end

void SingPanelAttach(NSWindow *window) { [gController attach:window]; }

void SingPanelInstall(void) {
    gController = [SingPanelController new];
    gController.menuItem = [[NSMenuItem alloc] initWithTitle:Text(@"Sing Slider", @"Curseur Sing", @"Sing 滑块", @"Ползунок Sing") action:@selector(toggle:) keyEquivalent:@"s"];
    gController.menuItem.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
    gController.menuItem.target = gController;
    gController.menuItem.state = NSControlStateValueOn;
    [NSApp.windowsMenu addItem:NSMenuItem.separatorItem];
    [NSApp.windowsMenu addItem:gController.menuItem];
    if (NSApp.mainWindow) [gController attach:NSApp.mainWindow];
}
