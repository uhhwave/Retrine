#import "../harness-fail.h"
#import <CoreHaptics/CoreHaptics.h>
#import <AVFoundation/AVFoundation.h>
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Haptics/Haptics.h"

static BOOL enabled = YES, started, running;
static AudioUnit const unit = (AudioUnit)1;
static AudioUnitPropertyListenerProc listener;
static void *listenerContext;
static SGPlayerOutputWatcher watcher;
NSNotificationName const SGMusicHapticsSwitchesChangedNotification = @"fixture.switch";
NSNotificationName const SGSystemMusicHapticsChangedNotification = @"fixture.system";
void SGMigrateMusicHaptics(void) {}
void SGMigrateKey(NSString *from, NSString *to) {}
BOOL SGMusicHapticsOn(void) { return enabled; }
double SGHapticsStrength(NSString *key) { return 1; }
SGMusicFollows SGMusicHapticsFollows(void) { return SGMusicFollowsBeat; }
BOOL SGPlayerMusicOutputRunning(void) { return started; }
BOOL SGPlayerBeginProcessing(AudioUnit output) { return NO; }
void SGPlayerEndProcessing(void) {}
BOOL SGAudioMusicAlone(uint64_t time, float *mono, uint32_t frames) { return NO; }

@interface FixtureHardware : NSObject
@property(readonly) BOOL supportsHaptics;
@end
@implementation FixtureHardware
- (BOOL)supportsHaptics { return YES; }
@end
@interface CHHapticEngine (Fixture)
+ (FixtureHardware *)fixtureCapabilities;
@end
@implementation CHHapticEngine (Fixture)
+ (FixtureHardware *)fixtureCapabilities { return [FixtureHardware new]; }
@end

static OSStatus property(AudioUnit u, AudioUnitPropertyID key, AudioUnitScope scope, AudioUnitElement element,
                         void *value, UInt32 *size) {
    HARNESS_CHECK(u == unit && key == kAudioOutputUnitProperty_IsRunning && started);
    *(UInt32 *)value = running;
    return noErr;
}
#define capabilitiesForHardware fixtureCapabilities
#define AudioUnitGetProperty property
#define AudioUnitAddPropertyListener(u, k, cb, ctx) (listener = cb, listenerContext = ctx, noErr)
#define AudioUnitRemovePropertyListenerWithUserData(u, k, cb, ctx) (listener = NULL)
#include "MusicHaptics.m"

BOOL SGPlayerSetDemandWatcher(SGPlayerOutputWatcher next, BOOL on) {
    HARNESS_CHECK(NSThread.isMainThread);
    HARNESS_CHECK(on ? !watcher || watcher == next : watcher == next);
    watcher = on ? next : NULL;
    if (next != listenTo) next(on ? unit : NULL);
    return YES;
}

static void began(void) {
    started = running = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionInterruptionNotification object:nil
        userInfo:@{AVAudioSessionInterruptionTypeKey:@(AVAudioSessionInterruptionTypeBegan)}];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(watcher && watcher != listenTo && !sg_listening && sg_interrupted == SGInterruptedStopped);
}

int main(void) {
    @autoreleasepool {
        began();
        started = YES;
        watcher(unit);
        HARNESS_CHECK(listener && !sg_listening);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(listener && !sg_listening);
            running = YES;
            listener(listenerContext, unit, kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0);
        });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (!sg_listening && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
        HARNESS_CHECK(!listener && watcher == listenTo && sg_listening && sg_interrupted == SGUninterrupted);
        began();
        started = YES;
        watcher(unit);
        enabled = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHapticsSwitchesChangedNotification object:nil];
        HARNESS_CHECK(!listener && !watcher && !sg_listening);
    }
}
