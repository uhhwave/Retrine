// What the Stage page and the head ask of the engine, checked on the Mac with Sing.x, SGStageView.m and the engine
// themselves (settings.sh builds it for Mac Catalyst; no window, no sound, a stand-in for the voice model): that the page
// in front keeps the parts told apart, so the first drag is heard at once; that it stops listening and reading in the
// background and on pause; and that Head tracking keeps the model running only while a head is heard.
//     THEOS=$HOME/theos ./settings.sh
// sim/main.m, its main renamed, gives the rest of Spotify that Sing.x asks for.
#include "build/settings/Sing.m"
#import <CoreMotion/CoreMotion.h>
#import "Settings/SGPage.h"
#import "Settings/SGPageTheme.h"

static int sg_wrong;
#define SAY(ok, ...) do { BOOL good = (ok); if (!good) sg_wrong++; printf("%s %s\n", good ? "  ok  " : "FAILED", [NSString stringWithFormat:__VA_ARGS__].UTF8String); } while (0)

#pragma mark - Spotify's player, the headphones and the page

@interface Player : NSObject
@property (nonatomic) BOOL isPlaying, isPaused, isLoading;
@property (nonatomic) double position, duration, playbackSpeed, positionAsOfTimestamp;
@property (nonatomic, strong) NSDate *timestamp;
@property (nonatomic, strong) id track, options, future;
@end
@implementation Player
@end
@interface Song : NSObject
@property (nonatomic, copy) NSString *URI;
@end
@implementation Song
@end

static Player *sg_song;
static NSMutableArray *sg_observers;
id SGPlayerState(void) { return (id)sg_song; }
void SGAddPlayerStateObserver(id observer) { [sg_observers ?: (sg_observers = [NSMutableArray array]) addObject:observer]; }

static BOOL sg_connected;
BOOL SGPlayerPlaybackIsRemote(void) { return sg_connected; }

static void play(BOOL plays) {
    sg_song.isPaused = !plays;
    for (id<SGPlayerStateObserver> each in sg_observers) [each playerStateDidChange:(id)sg_song];
}

@interface Motion : NSObject
@property (nonatomic) NSTimeInterval timestamp;
@property (nonatomic, readonly) Motion *attitude;
@property (nonatomic, readonly) double yaw;
@end
@implementation Motion
- (Motion *)attitude { return self; }
- (double)yaw { return 0; }
@end

// As HeadGestures: every listener on its own queue, one taken out told that its motion stopped, and nothing sent without
// headphones that send motion.
static NSMutableDictionary<NSString *, void (^)(CMDeviceMotion *)> *sg_listening;
static dispatch_queue_t sg_headQueue;
static BOOL sg_airPods;

BOOL SGHeadGesturesAvailable(void) { return YES; }
void SGHeadMotionListen(NSString *name, void (^handler)(CMDeviceMotion *motion)) {
    void (^old)(CMDeviceMotion *) = sg_listening[name];
    sg_listening[name] = [handler copy];
    if (old) dispatch_async(sg_headQueue, ^{ old(nil); });
}

static void moveHead(void) {
    if (!sg_airPods) return;
    Motion *motion = [Motion new];
    motion.timestamp = NSProcessInfo.processInfo.systemUptime;
    for (void (^each)(CMDeviceMotion *) in sg_listening.allValues) dispatch_async(sg_headQueue, ^{ each((id)motion); });
}

static CMAuthorizationStatus allowed(id self, SEL _cmd) { return CMAuthorizationStatusAuthorized; }

// Spotify as the page asks for it; none is made here but while a notification goes round.
@interface App : NSObject
@end
@implementation App
- (UIApplicationState)applicationState { return UIApplicationStateBackground; }
@end
static App *sg_app;
static id application(id self, SEL _cmd) { return sg_app; }

// Redesigned/Pages/ModPageBar.x's, which no page here has.
void SGDressPageBar(UIViewController *page) {}
void SGUndressPageBar(UIViewController *page) {}
void SGPlacePageBar(UIViewController *page) {}

@interface OpenStage : SGStageView
@property (nonatomic) BOOL open;
@end
@implementation OpenStage
- (UIWindow *)window { return self.open ? (UIWindow *)self : nil; }
@end

@interface SGStageView (Harness)
- (void)dragged:(UILongPressGestureRecognizer *)drag;
@end
@interface Finger : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic) UIGestureRecognizerState state;
@end
@implementation Finger
- (CGPoint)locationInView:(UIView *)view { return self.view.center; }
@end

@interface LightTheme : NSObject <SGPageTheme>
@end
@implementation LightTheme
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
- (UIColor *)canvas { return UIColor.whiteColor; }
- (UIColor *)card { return UIColor.whiteColor; }
- (UIColor *)primary { return UIColor.blackColor; }
- (UIColor *)secondary { return UIColor.darkGrayColor; }
- (UIColor *)hairline { return UIColor.lightGrayColor; }
- (UIColor *)accent { return UIColor.blueColor; }
@end

static void checkLights(OpenStage *page, BOOL light) {
    NSArray *marks = [page valueForKey:@"marks"];
    BOOL match = marks.count == SGStagePlaces;
    uint8_t rgba[4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef pixel = CGBitmapContextCreate(rgba, 1, 1, 8, sizeof rgba, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextSetBlendMode(pixel, kCGBlendModeCopy);
    for (id mark in marks) {
        CALayer *layer = [mark valueForKey:@"light"];
        CGImageRef bitmap = (__bridge CGImageRef)layer.contents;
        if (!bitmap) { match = NO; break; }
        CGFloat w = CGImageGetWidth(bitmap), h = CGImageGetHeight(bitmap);
        CGContextDrawImage(pixel, CGRectMake(-w / 2, -h / 2, w, h), bitmap);
        match &= rgba[2] >= 254 && rgba[3] >= 254 && (light ? rgba[0] == 0 && rgba[1] == 0 : rgba[0] >= 254 && rgba[1] >= 254);
    }
    CGContextRelease(pixel);
    SAY(match, @"every part’s layer has a %@ center pixel", light ? @"blue" : @"white");
}

static void show(OpenStage *page, BOOL open) {
    page.open = open;
    [page refresh];
}

static void post(NSNotificationName name, BOOL behind) {
    sg_app = behind ? [App new] : nil;
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
    sg_app = nil;
}

#pragma mark - what plays

static OSStatus song(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    static UInt32 at;
    for (UInt32 i = 0; i < frames; i++) {
        float x = 0.2f * sinf(2 * (float)M_PI * 220 * (at++ % 44100) / 44100);
        ((float *)data->mBuffers[0].mData)[i] = ((float *)data->mBuffers[1].mData)[i] = x;
    }
    if (sounding) *sounding = frames;
    return noErr;
}

// `seconds` go by: the main thread's work done, the head moved 25 times a second, and the song rendered eight times as fast
// as it plays, unless it is paused.
static const double kMotionInterval = 0.04;
static void pass(double seconds) {
    enum { kFrames = 1024 };
    static float left[kFrames], right[kFrames];
    struct { UInt32 count; AudioBuffer buffers[2]; } list = {2, {{1, sizeof left, left}, {1, sizeof right, right}}};
    for (CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + seconds; CFAbsoluteTimeGetCurrent() < end;) {
        moveHead();
        for (int k = 0; !sg_song.isPaused && k < 14; k++) stage(kFrames, (AudioBufferList *)&list, song, NULL, false);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, kMotionInterval, false);
    }
}

// Separation can still be running when the accelerated song outruns the worker and the lights stop.
static BOOL waitForStage(OpenStage *page) {
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + 3;
    do {
        pass(kMotionInterval);
        if (sg_headTurns && sg_listening[@"sing.stage.view"] && [page valueForKey:@"readings"]) return YES;
    } while (CFAbsoluteTimeGetCurrent() < end);
    return NO;
}

static BOOL separates(void) {
    SGSingEngine *engine = atomic_load(&sg_engine);
    return engine && SGSingEngineSeparating(engine);
}

int main(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSString *key in defaults.dictionaryRepresentation.allKeys) if ([key hasPrefix:@"spotifyglass.sing"]) [defaults removeObjectForKey:key];
        [defaults setBool:YES forKey:@"spotifyglass.sing.devStandIn"];
        SGPrefsChanged();
        method_setImplementation(class_getClassMethod(UIApplication.class, @selector(sharedApplication)), (IMP)application);
        method_setImplementation(class_getClassMethod(CMHeadphoneMotionManager.class, @selector(authorizationStatus)), (IMP)allowed);
        sg_listening = [NSMutableDictionary dictionary];
        sg_headQueue = dispatch_queue_create("head", DISPATCH_QUEUE_SERIAL);
        sg_song = [Player new];
        sg_song.isPlaying = YES;
        sg_song.playbackSpeed = 1;
        sg_song.duration = 200;
        sg_song.track = [Song new];
        [sg_song.track setURI:@"spotify:track:harness"];
        sg_clientRate = kSGSingRate;
        atomic_store(&sg_formatTaken, true);
        atomic_store(&sg_outputStarted, true);
        sg_outputReachable = YES;
        checkLights([[OpenStage alloc] initWithFrame:CGRectMake(0, 0, 393, 400)], NO);
        SGPageColors = [LightTheme new];
        OpenStage *page = [[OpenStage alloc] initWithFrame:CGRectMake(0, 0, 393, 400)];
        checkLights(page, YES);
        pass(0.2);

        puts("The page");
        SGSetStageOn(YES);
        play(YES);
        pass(1.2);
        SAY(!separates() && SGStageCurrentState() == SGSingStateWaiting, @"Stage on, everything home and no page: the model rests (%@)", SGStageStatusText());
        [page layoutIfNeeded];
        UIView *band = [[page valueForKey:@"marks"] lastObject];
        CGPoint place = band.center;
        band.center = CGPointMake(place.x + 30, place.y - 20);
        Finger *finger = [Finger new];
        finger.view = band;
        for (NSNumber *state in @[@(UIGestureRecognizerStateBegan), @(UIGestureRecognizerStateEnded)]) {
            finger.state = state.integerValue;
            [page dragged:(id)finger];
        }
        SAY(place.x > 0 && hypot(band.center.x - place.x, band.center.y - place.y) < 0.5, @"a part tapped on its way back arrives home");
        show(page, YES);
        pass(3);
        SAY(separates() && SGStageCurrentState() == SGSingStateSinging, @"the page opened: the parts are told apart before one is dragged (%@)", SGStageStatusText());
        SAY([page valueForKey:@"readings"] != nil, @"the lights are read");
        CALayer *voiceLight = [[page valueForKey:@"marks"][SGStageVoice] valueForKey:@"light"];
        float lit = voiceLight.opacity;
        float levels[SGStageParts] = {0};
        SAY(SGStageReadLoudness(levels) && levels[SGStageVoice] > 0, @"the singing voice has a reading");
        float original = levels[SGStageVoice];
        SGSetStageGain(SGStageVoice, .5f);
        SAY(SGStageReadLoudness(levels) && levels[SGStageVoice] == original * .5f, @"the voice light follows its Stage level");
        SGToggleStageSolo(SGStageBand);
        SAY(SGStageReadLoudness(levels) && levels[SGStageVoice] == 0, @"soloing the band extinguishes the voice reading");
        SGStageResetSpots();
        sg_giveUps = 2;
        [sg_song.track setURI:@"spotify:track:next"];
        play(NO);
        SAY(!SGSingOn() && !sg_giveUps, @"a Stage-only success clears consecutive failures on the next track");
        pass(1.2);
        SAY([page valueForKey:@"readings"] == nil, @"paused: the lights are read no more");
        SAY([[[page valueForKey:@"marks"] valueForKeyPath:@"@max.loudness"] floatValue] == 0, @"and have faded to their rest");
        SAY(voiceLight.opacity > 0 && voiceLight.opacity < lit, @"the tinted voice light dims on pause (%.3f to %.3f)", lit, voiceLight.opacity);
        play(YES);
        pass(1);
        SAY([page valueForKey:@"readings"] != nil, @"playing again: read again");
        show(page, NO);
        pass(1.5);
        SAY(!separates() && ![page valueForKey:@"readings"], @"the page closed with nothing moved: the model rests, nothing is read");

        puts("Lossless, which plays its file only over the song as it is");
        SAY(!SGSingChangesSound(), @"Stage on and resting: the file may play");
        SGToggleStageMute(SGStageVoice);
        SAY(!canRest() && SGSingChangesSound(), @"Stage-only mute wakes the resting model");
        SGToggleStageMute(SGStageVoice);
        SAY(canRest() && !SGSingChangesSound(), @"clearing the last mute releases the model");
        SGSetStageSpot(SGStageBand, (SGStageSpot){40, 3});
        SAY(SGSingChangesSound(), @"a part moved: Spotify's sound at once");
        SGStageResetSpots();
        SAY(!SGSingChangesSound(), @"every part put back: the file may play again");

        puts("The phone locked with the page open, Head tracking on, AirPods in");
        sg_airPods = YES;
        SGSetStageHead(YES);
        show(page, YES);
        SAY(waitForStage(page), @"in front: the drawing hears the head and reads the lights");
        // A lock is both, and at the first the app still says it is active.
        post(UIApplicationWillResignActiveNotification, NO);
        post(UIApplicationDidEnterBackgroundNotification, YES);
        SAY(!sg_listening[@"sing.stage.view"], @"in the background: the drawing's listener is gone");
        SAY(![page valueForKey:@"readings"], @"and the lights' timer");
        SAY(sg_listening[@"sing"] && separates(), @"the song's own stays, and the stage goes on turning with the head");
        post(UIApplicationDidBecomeActiveNotification, NO);
        SAY(waitForStage(page), @"back in front: both again");
        show(page, NO);

        puts("Head tracking alone, everything home");
        pass(3);
        SAY(separates(), @"AirPods in: the model runs");
        play(NO);
        pass(2.5);
        SAY(separates(), @"paused: kept, so the song plays on placed");
        play(YES);
        pass(0.3);
        SAY(separates(), @"playing again: still");
        sg_airPods = NO;
        pass(3);
        SAY(!separates() && sg_listening[@"sing"], @"on the speaker no motion comes: the model rests, and the head is still listened for");
        sg_airPods = YES;
        pass(0.5);
        SAY(separates(), @"AirPods in again: it runs again, from the first motion");
        SGSetStageHead(NO);
        pass(0.5);
        SAY(!separates() && !sg_listening.count, @"Head tracking off: it rests, nothing listens");

        sg_song.timestamp = [NSDate dateWithTimeIntervalSinceNow:-1];
        sg_song.positionAsOfTimestamp = 0.1;
        commanded(@"a seek", 0);
        checkLanding((id)sg_song);
        SAY(SGSingCommandRead().at != 0, @"a report near the start from before the seek is not its landing");
        sg_song.timestamp = [NSDate date];
        sg_song.positionAsOfTimestamp = 0;
        checkLanding((id)sg_song);
        SAY(!SGSingCommandRead().at, @"the next one is");
        SGSetSingOn(YES);
        SAY(!SGSingCanRetry(), @"nothing failed: no retry");
        sg_refused = kOverAirPlay;
        SAY(SGSingCurrentState() == SGSingStateFailed && !SGSingCanRetry(), @"over AirPlay: no retry");
        sg_refused = nil;
        sg_stopKind = SGSingStopBehind;
        SAY(SGSingCanRetry(), @"stopped by itself: retry offered");
        SGSetSingOn(NO);

        puts("Karaoke in the player's menu");
        NSString *savedURI = ((Song *)sg_song.track).URI;
        ((Song *)sg_song.track).URI = @"spotify:track:harness";
        SAY(SGSingMenuOffered(), @"a song, nothing missing: offered");
        sg_elsewhere = YES;
        SAY(SGSingMenuOffered(), @"off, what was last seen of another device does not count");
        sg_elsewhere = NO;
        for (NSString *uri in @[@"spotify:episode:harness", @"spotify:ad:harness", @"spotify:local:a:b:c:1"]) {
            ((Song *)sg_song.track).URI = uri;
            SAY(SGSingMenuOffered() == [uri hasPrefix:@"spotify:local:"], @"%@: %@", uri, SGSingMenuOffered() ? @"offered" : @"not offered");
        }
        ((Song *)sg_song.track).URI = @"spotify:track:harness";
        sg_connected = YES;
        SAY(!SGSingMenuOffered(), @"another device plays: not offered");
        sg_connected = NO;
        SAY(!sg_refused, @"asking changes nothing of what Karaoke does");
        ((Song *)sg_song.track).URI = savedURI;

        puts("VoiceOver with Stage off");
        SGSetStageOn(NO);
        pass(0.2);
        BOOL home = YES;
        for (UIView *mark in [page valueForKey:@"marks"]) {
            SGStagePlace place = (SGStagePlace)[[mark valueForKey:@"place"] intValue];
            SGStageSpot at = SGStageHome(place);
            // The last action puts the part back, so each is looked at by itself.
            [mark accessibilityIncrement];
            home &= SGStageSpotOf(place).degrees == at.degrees;
            for (UIAccessibilityCustomAction *each in mark.accessibilityCustomActions) {
                home &= !each.actionHandler(each) && SGStageSpotOf(place).meters == at.meters;
            }
        }
        SAY(home, @"its moves leave every part where it was");

        for (NSString *key in defaults.dictionaryRepresentation.allKeys) if ([key hasPrefix:@"spotifyglass.sing"]) [defaults removeObjectForKey:key];
        puts(sg_wrong ? "FAILED" : "all passed");
        // Without the harness's and Sing.x's own atexit work.
        fflush(stdout);
        _exit(sg_wrong != 0);
    }
}
