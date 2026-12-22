// The field reports in window coordinates. The morph owns that transform and can change it
// without a layout, just as the display-link follower does after UIKit completes the open.
#import <UIKit/UIKit.h>
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRBackdropInk.h"
#import "harness-fail.h"

static UIView *lastInkSource;
static BOOL lastInkMoving;
void SGRBackdropInkSetSource(UIView *source, BOOL moving) {
    lastInkSource = source;
    lastInkMoving = moving;
}
void SGRBackdropInkFollow(CFTimeInterval duration) {}
static BOOL SGRPlayerMotionMoving(void) { return NO; }
static BOOL SGRPlayerVisualiserMoving(void) { return NO; }

static BOOL landscapeCovers;
static BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return landscapeCovers; }

@interface SettledSceneStub : NSObject
@property (nonatomic) UISceneActivationState activationState;
@end
@implementation SettledSceneStub
@end

@interface SettledScreen : UIView
@property (nonatomic, strong) SettledSceneStub *windowScene;
@end
@implementation SettledScreen
@end

static SettledScreen *screen;
static CGRect drawn;
@interface SGRArtworkField : UIView
@property (nonatomic) BOOL offscreen;
@property (nonatomic) BOOL artworkMoving, backdropCovered;
@end
@implementation SGRArtworkField
- (UIWindow *)window { return (UIWindow *)screen; }
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view { return drawn; }
@end

FIELD_GEOMETRY

int main(void) { @autoreleasepool {
    SettledSceneStub *scene = [SettledSceneStub new];
    scene.activationState = UISceneActivationStateForegroundActive;
    screen = [[SettledScreen alloc] initWithFrame:CGRectMake(0, 0, 402, 874)];
    screen.windowScene = scene;
    SGRArtworkField *field = [[SGRArtworkField alloc] initWithFrame:screen.bounds];
    sg_field = field;
    CGRect mini = CGRectMake(27, 781, 348, 2);
    __block CGRect published = CGRectNull;
    __block NSUInteger notifications = 0;
    [NSNotificationCenter.defaultCenter addObserverForName:SGRPlayerVisibilityDidChangeNotification object:nil queue:nil
                                               usingBlock:^(NSNotification *note) {
        published = SGRSettledPlayerRect((UIWindow *)screen);
        notifications++;
    }];
    NSObject *morph = [NSObject new], *replacement = [NSObject new];
    drawn = CGRectMake(21, 0, 360, 782.687);
    SGRPlayerFieldMorphChanged(morph, YES);
    sg_appeared = YES;
    visibilityChanged(); // didAppear; the coordinator finishes while the follower is still running
    HARNESS_CHECK(CGRectIsNull(SGRSettledPlayerRect((UIWindow *)screen)));
    drawn = screen.bounds;
    SGRPlayerFieldMorphChanged(morph, NO);
    HARNESS_CHECK(CGRectEqualToRect(published, screen.bounds) && CGRectContainsRect(published, mini));
    SGRPlayerFieldMorphChanged(morph, YES);
    HARNESS_CHECK(CGRectIsNull(published));
    sg_appeared = NO;
    visibilityChanged();
    SGRPlayerFieldMorphChanged(replacement, YES);
    sg_appeared = YES; // cancelled close
    visibilityChanged();
    NSUInteger before = notifications;
    SGRPlayerFieldMorphChanged(morph, NO);
    HARNESS_CHECK(notifications == before && CGRectIsNull(SGRSettledPlayerRect((UIWindow *)screen)));
    SGRPlayerFieldMorphChanged(replacement, NO);
    SGRPlayerFieldMorphChanged(replacement, NO);
    HARNESS_CHECK(notifications == before + 1 && CGRectEqualToRect(published, screen.bounds));
    SGRPlayerFieldMorphChanged(morph, YES);
    sg_appeared = NO;
    visibilityChanged();
    SGRPlayerFieldMorphChanged(morph, NO);
    HARNESS_CHECK(CGRectIsNull(published));
    SGRPlayerFieldMorphChanged(replacement, YES);
    SGRPlayerFieldMorphChanged(replacement, NO);
    HARNESS_CHECK(CGRectIsNull(SGRSettledPlayerRect((UIWindow *)screen)));
    sg_appeared = YES;
    visibilityChanged();
    HARNESS_CHECK(CGRectEqualToRect(published, screen.bounds));
    landscapeCovers = YES;
    visibilityChanged();
    HARNESS_CHECK(field.offscreen);
    landscapeCovers = NO;
    visibilityChanged();
    HARNESS_CHECK(!field.offscreen);
    field.artworkMoving = YES;
    visibilityChanged();
    HARNESS_CHECK(lastInkSource == field && lastInkMoving);
    SGRPlayerInkHidden(YES);
    visibilityChanged();
    HARNESS_CHECK(lastInkSource == nil && !lastInkMoving && !field.offscreen);
    SGRPlayerInkHidden(NO);
    HARNESS_CHECK(lastInkSource == field && lastInkMoving);
    scene.activationState = UISceneActivationStateBackground;
    visibilityChanged();
    HARNESS_CHECK(lastInkSource == nil && !lastInkMoving);
    scene.activationState = UISceneActivationStateForegroundActive;
    visibilityChanged();
    HARNESS_CHECK(lastInkSource == field && lastInkMoving);
    puts("settled field: covered mini notified after the late opening morph; scene-only background clears ink sampler");
    return 0;
} }
