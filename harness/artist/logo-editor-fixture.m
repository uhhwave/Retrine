#import "Shared/AnimatedArtwork/SGArtistLogos.h"
#import "../harness-fail.h"
#import <objc/runtime.h>

typedef void (^LogoTransitionBlock)(id<UIViewControllerTransitionCoordinatorContext>);

@interface LogoSwipe : NSObject <UIViewControllerTransitionCoordinator>
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, getter=isCancelled) BOOL cancelled;
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic, readonly) NSMutableArray<LogoTransitionBlock> *interactions;
@property (nonatomic, readonly) NSMutableArray<LogoTransitionBlock> *completions;
@end
@implementation LogoSwipe
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _interactive = YES;
    _interactions = [NSMutableArray array];
    _completions = [NSMutableArray array];
    return self;
}
- (BOOL)isAnimated { return YES; }
- (BOOL)initiallyInteractive { return YES; }
- (BOOL)isInterruptible { return YES; }
- (UIModalPresentationStyle)presentationStyle { return self.navigation.modalPresentationStyle; }
- (NSTimeInterval)transitionDuration { return 0; }
- (CGFloat)percentComplete { return self.interactive ? 0.5 : (self.cancelled ? 0 : 1); }
- (CGFloat)completionVelocity { return 1; }
- (UIViewAnimationCurve)completionCurve { return UIViewAnimationCurveEaseInOut; }
- (CGAffineTransform)targetTransform { return CGAffineTransformIdentity; }
- (UIView *)containerView { return self.navigation.presentationController.containerView; }
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    if ([key isEqual:UITransitionContextFromViewControllerKey]) return self.navigation;
    if ([key isEqual:UITransitionContextToViewControllerKey]) return self.navigation.presentingViewController;
    return nil;
}
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    if ([key isEqual:UITransitionContextFromViewKey]) return self.navigation.viewIfLoaded;
    if ([key isEqual:UITransitionContextToViewKey]) return self.navigation.presentingViewController.viewIfLoaded;
    return nil;
}
- (BOOL)animateAlongsideTransition:(LogoTransitionBlock)animation completion:(LogoTransitionBlock)completion {
    if (animation) animation(self);
    if (completion) [_completions addObject:[completion copy]];
    return animation != nil;
}
- (BOOL)animateAlongsideTransitionInView:(UIView *)view animation:(LogoTransitionBlock)animation completion:(LogoTransitionBlock)completion {
    return [self animateAlongsideTransition:animation completion:completion];
}
- (void)notifyWhenInteractionChangesUsingBlock:(LogoTransitionBlock)handler {
    [_interactions addObject:[handler copy]];
}
- (void)notifyWhenInteractionEndsUsingBlock:(LogoTransitionBlock)handler {
    [self notifyWhenInteractionChangesUsingBlock:handler];
}
@end

static LogoSwipe *swipe, *editorSwipe;
@interface UINavigationController (LogoEditorFixture)
@property (nonatomic, readonly) id<UIViewControllerTransitionCoordinator> logoEditorTransitionCoordinator;
@end
@implementation UINavigationController (LogoEditorFixture)
- (id<UIViewControllerTransitionCoordinator>)logoEditorTransitionCoordinator {
    return self == editorSwipe.navigation ? editorSwipe : self.transitionCoordinator;
}
@end
@interface LogoSwipeNavigation : UINavigationController
@end
@implementation LogoSwipeNavigation
- (BOOL)isBeingDismissed { return YES; }
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return swipe; }
@end

void beginLogoDismissal(UINavigationController *nav, BOOL coordinated) {
    HARNESS_CHECK(object_getClass(nav) == UINavigationController.class);
    swipe = coordinated ? [LogoSwipe new] : nil;
    swipe.navigation = nav;
    editorSwipe = coordinated ? [LogoSwipe new] : nil;
    editorSwipe.navigation = nav;
    object_setClass(nav, LogoSwipeNavigation.class);
}
BOOL logoSwipePending(void) { return editorSwipe.completions.count > 0; }
void finishLogoDismissal(UINavigationController *nav, BOOL cancel) {
    object_setClass(nav, UINavigationController.class);
    if (!swipe) return;
    NSArray<LogoSwipe *> *coordinators = @[swipe, editorSwipe];
    swipe = editorSwipe = nil;
    for (LogoSwipe *transition in coordinators) {
        transition.cancelled = cancel;
        transition.interactive = NO;
        for (LogoTransitionBlock handler in transition.interactions) handler(transition);
        for (LogoTransitionBlock completion in transition.completions) completion(transition);
    }
}

dispatch_block_t artistEditReadAdmitted;
static void readForEditor(SGArtistLogoEdit *edit, void (^done)(UIImage *, CGRect, NSError *)) {
    SGArtistLogoReadOriginal(edit, ^(UIImage *image, CGRect originalInkRect, NSError *error) {
        dispatch_block_t admitted = artistEditReadAdmitted;
        artistEditReadAdmitted = nil;
        if (image && admitted) admitted();
        done(image, originalInkRect, error);
    });
}

#define SGArtistLogoReadOriginal readForEditor
@implementation SGArtistLogoEdit (EditorWriteFixture)
- (BOOL)workerRemove:(NSError **)error {
    HARNESS_CHECK(!NSThread.isMainThread);
    return [self remove:error];
}
- (BOOL)workerSaveAdjustments:(SGArtistLogoAdjustments)a error:(NSError **)error {
    HARNESS_CHECK(!NSThread.isMainThread);
    return [self saveAdjustments:a error:error];
}
@end
#define remove workerRemove
#define saveAdjustments workerSaveAdjustments
// Only the editor's coordinator may signal readiness; navigation layout registers independently.
#define transitionCoordinator logoEditorTransitionCoordinator
#ifdef HARNESS_EDITOR_SOURCE
#import HARNESS_EDITOR_SOURCE
#else
#import "Redesigned/Artist/ArtistLogoEditor.m"
#endif
#undef transitionCoordinator

NSProgress *importLogoDraft(UIViewController *controller, NSURL *file) {
    SGRArtistLogoSheet *sheet = (id)controller;
    [sheet loading];
    NSProgress *work = [sheet valueForKey:@"work"];
    [sheet copied:file error:nil progress:work];
    return work;
}
