// Drives Apple's own Sing engine inside Music.
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SingState) {
    SingStateNoAudio,    // nothing is playing
    SingStateReady,      // normal vocals
    SingStateActive,     // vocals are lowered
    SingStateMissed,     // the song plays, but Sing is not on it
    SingStateOverload,   // Apple turned Sing off: the Mac is too hot or too slow
};

void SingInstall(void);
void SingSetAmount(float amount);   // 0 = normal vocals, 1 = as low as Apple allows
float SingAmount(void);
SingState SingCurrentState(void);
