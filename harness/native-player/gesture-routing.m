#import "Shared/Gestures/Gestures.h"
#import "Shared/Player/PlayerState.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "../harness-fail.h"
#import <objc/runtime.h>
#import <objc/message.h>

extern BOOL SGGestureHandlesTap(UIView *);
static id core;
id SGPlayer(void) { return core; }
@interface Song : NSObject
@property (nonatomic, copy) NSString *URI;
@end
@implementation Song
- (id)track { return self; }
@end
static Song *song;
static NSUInteger likes, answers;
SPTPlayerState *SGPlayerState(void) { return (id)song; }
NSString *SGURIString(id uri) { return uri; }
BOOL SGLikePlayingTrack(void) { likes++; return YES; }
id SGPlayerAdvanceRepeat(id<SPTPlayer> player, SPTPlayerOptions *options) { return nil; }
static NSInteger split = 1;
static BOOL enabled = YES;
BOOL SGFlag(NSString *key, BOOL fallback) { return enabled; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return [key isEqual:SGKeyGestureSplit] ? split : fallback; }
NSString *SGL(NSString *key, NSString *english) { return english; }
static void setLeft(SGGestureAction action) {
    split = 0;
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGKeyGestureZones: @{@"2x1": @[@(action), @(SGGestureNothing)]}}
                                                  forName:NSArgumentDomain];
}
void SGRequireClasses(NSArray *names) {}

@interface Playback : NSObject
@property double sought;
@property NSUInteger seeks;
@property BOOL playing;
@property id snapshot;
@end
@implementation Playback
- (id)state { return self.snapshot ?: self; }
- (BOOL)isPaused { return !self.playing; }
- (id)pause:(id)options { self.playing = NO; return nil; }
- (id)resume:(id)options { self.playing = YES; return nil; }
- (double)position { return 15; }
- (double)positionAsOfTimestamp { return 7; }
- (double)duration { return 20; }
- (id)seekTo:(double)seconds { self.sought = seconds; self.seeks++; return nil; }
@end
@interface WrongSeek : NSObject @end
@implementation WrongSeek
- (id)state { return [Playback new]; }
- (id)seekTo:(id)value { return nil; }
@end
@interface WrongDuration : NSObject @end
@implementation WrongDuration
- (BOOL)isPaused { return YES; }
- (double)positionAsOfTimestamp { return 7; }
- (id)duration { return @20; }
@end
@interface SPTNowPlayingPlaybackControllerImplementation : NSObject
- (id)initWithPlayer:(id)p testManager:(id)m inStreamClient:(id)c;
@end
@implementation SPTNowPlayingPlaybackControllerImplementation
- (id)initWithPlayer:(id)p testManager:(id)m inStreamClient:(id)c { return [super init]; }
- (BOOL)seekingAllowed { return NO; }
- (void)seekForwardBySeconds:(double)s {}
@end
@interface Touch : NSObject
@property UIView *view;
@property CGFloat x;
@end
@implementation Touch
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(_x, 0); }
@end

static __weak id recipient;
static SEL action;
@interface UITapGestureRecognizer (TestInput)
- (instancetype)initRecordingTarget:(id)t action:(SEL)a;
@end
@implementation UITapGestureRecognizer (TestInput)
- (instancetype)initRecordingTarget:(id)t action:(SEL)a {
    recipient = t;
    action = a;
    return [self initRecordingTarget:t action:a];
}
@end

static NSUInteger input(UIView *host, CGFloat x, BOOL fire) {
    Touch *touch = [Touch new];
    touch.view = host;
    touch.x = x;
    NSUInteger admitted = 0;
    for (UITapGestureRecognizer *tap in host.gestureRecognizers)
        if (tap.enabled && [tap.delegate gestureRecognizer:tap shouldReceiveTouch:(id)touch]) {
            admitted++;
            if (fire) ((void (*)(id, SEL, id))objc_msgSend)(recipient, action, tap);
        }
    return admitted;
}

int main(void) { @autoreleasepool {
    Method init = class_getInstanceMethod(UITapGestureRecognizer.class, @selector(initWithTarget:action:));
    class_addMethod(UITapGestureRecognizer.class, @selector(initWithTarget:action:), method_getImplementation(init), method_getTypeEncoding(init));
    method_exchangeImplementations(class_getInstanceMethod(UITapGestureRecognizer.class, @selector(initWithTarget:action:)),
        class_getInstanceMethod(UITapGestureRecognizer.class, @selector(initRecordingTarget:action:)));
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    Playback *live = [Playback new];
    core = live;
    UIView *pager = [[UIView alloc] initWithFrame:host.frame];
    pager.bounds = CGRectMake(4000000, 0, 100, 100);
    SGGestureAttach(pager);
    HARNESS_CHECK(input(pager, 4000090, YES) == 1 && live.sought == 17);
    HARNESS_CHECK(input(pager, 4000050, YES) == 1 && live.playing);
    HARNESS_CHECK(input(pager, 4000010, YES) == 1 && live.sought == 5 && live.seeks == 2);
    setLeft(SGGestureSeekForward);
    Playback *player = [Playback new];
    core = [WrongSeek new];
    SGGestureAttach(host);
    HARNESS_CHECK(!input(host, 0, YES) && !SGGestureHandlesTap(host));
    core = player;
    SGGestureAttach(host);
    HARNESS_CHECK(!SGGestureHandlesTap(host));
    HARNESS_CHECK(!input(host, 99, NO) && !SGGestureHandlesTap(host));
    HARNESS_CHECK(input(host, 1, NO) == 1 && SGGestureHandlesTap(host));
    player.snapshot = [WrongDuration new];
    HARNESS_CHECK(!SGGestureHandlesTap(host) && !input(host, 1, YES));
    player.snapshot = nil;
    HARNESS_CHECK(input(host, 1, NO) == 1);
    setLeft(SGGestureSeekBack);
    HARNESS_CHECK(!SGGestureHandlesTap(host));
    HARNESS_CHECK(input(host, 1, NO) == 1 && SGGestureHandlesTap(host));
    [host.gestureRecognizers.firstObject reset];
    HARNESS_CHECK(!SGGestureHandlesTap(host));
    setLeft(SGGestureSeekForward);
    HARNESS_CHECK(input(host, 1, YES) == 1 && player.seeks == 1 && player.sought == 17);
    UIView *reopened = [[UIView alloc] initWithFrame:host.frame];
    SGGestureAttach(reopened);
    SGGestureAttach(reopened);
    setLeft(SGGestureSeekBack);
    HARNESS_CHECK(input(reopened, 1, YES) == 1 && player.seeks == 2 && player.sought == 0);
    setLeft(SGGestureSeekForward);
    HARNESS_CHECK(input(reopened, 1, NO) == 1);
    @autoreleasepool {
        __attribute__((objc_precise_lifetime)) id controller = [[SPTNowPlayingPlaybackControllerImplementation alloc] initWithPlayer:nil testManager:nil inStreamClient:nil];
        HARNESS_CHECK(controller && !SGGestureHandlesTap(reopened));
        HARNESS_CHECK(!input(reopened, 1, YES) && player.seeks == 2);
    }
    HARNESS_CHECK(input(reopened, 1, NO) == 1 && SGGestureHandlesTap(reopened));
    setLeft(SGGestureLike);
    song = [Song new];
    SGGestureSetObserver(^(SGGestureAction action) { answers += action == SGGestureLike; });
    for (NSString *uri in @[@"spotify:episode:e", @"spotify:ad:a"]) {
        song.URI = uri;
        HARNESS_CHECK(!input(reopened, 1, YES) && !likes);
    }
    song.URI = @"spotify:track:t";
    HARNESS_CHECK(input(reopened, 1, YES) == 1 && likes == 1 && answers == 1 && player.seeks == 2);
    setLeft(SGGestureSeekForward);
    HARNESS_CHECK(input(reopened, 1, NO) == 1);
    enabled = NO;
    HARNESS_CHECK(!SGGestureHandlesTap(reopened) && !input(reopened, 1, YES) && player.seeks == 2);
    puts("gesture routing: PASS");
    return 0;
} }
