#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "toolbar.inc"
#import "Core/SGPrefs.h"
#import "Shared/LikedSongs/LikedSearch.h"

NSString *const SGRPlaylistListIdentifier = @"Playlist.List";
BOOL SGRedesignedUI(void) { return YES; }
UIView *SGRPlaylistPageOf(UIView *view) { return view.superview; }
CGFloat SGRPlaylistRestingOffset(UIScrollView *list) {
    if (list.contentInset.top == 640) return -506;
    if (list.contentInset.top == 303) return -231;
    if (list.contentInset.top == 572) return -445;
    return -list.adjustedContentInset.top;
}
BOOL SGRActivate(UIView *source) { return [source accessibilityActivate]; }

@interface FindButton : UIView
@property(nonatomic) BOOL opened;
@end
@implementation FindButton
- (BOOL)accessibilityActivate { self.opened = YES; return YES; }
@end

@interface EncoreFindField : UITextField
@property(nonatomic) NSUInteger editingRequests;
@end
@implementation EncoreFindField
- (BOOL)accessibilityActivate { HARNESS_FAIL(@"Encore editing must not be followed by fallback activation"); }
- (BOOL)becomeFirstResponder {
    self.editingRequests++;
    return NO;
}
@end

@interface Drag : UIPanGestureRecognizer
@property(nonatomic, weak) id listener;
@property(nonatomic) SEL callback;
@property(nonatomic) UIGestureRecognizerState phase;
@end
@implementation Drag
- (void)addTarget:(id)target action:(SEL)action { self.listener = target; self.callback = action; }
- (UIGestureRecognizerState)state { return self.phase; }
- (void)send:(UIGestureRecognizerState)phase {
    self.phase = phase;
    [UIApplication.sharedApplication sendAction:self.callback to:self.listener from:self forEvent:nil];
}
@end

@interface MarkedField : UITextField @end
@implementation MarkedField
- (UITextRange *)markedTextRange { return (id)self; }
@end

@interface HeaderContent : UIViewController @end
@implementation HeaderContent
- (CGPoint)snapOffset { return CGPointMake(0, -506); }
@end

@interface PlaylistHeader : UIViewController
@property(nonatomic) CGFloat minimumHeight;
@property(nonatomic, strong) HeaderContent *contentViewController;
@end
@implementation PlaylistHeader
- (instancetype)init {
    if ((self = [super init])) {
        _minimumHeight = 103;
        _contentViewController = [HeaderContent new];
        [self addChildViewController:_contentViewController];
        self.view.accessibilityIdentifier = @"PL.Header";
        [self.view addSubview:_contentViewController.view];
    }
    return self;
}
@end

@interface InsetList : UIScrollView
@property(nonatomic, strong) Drag *drag;
@end
@implementation InsetList
- (UIPanGestureRecognizer *)panGestureRecognizer { return self.drag ?: super.panGestureRecognizer; }
- (UIEdgeInsets)adjustedContentInset {
    return self.contentInset.top == 640 ? UIEdgeInsetsMake(687, 0, 0, 0) : self.contentInset;
}
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    [super setContentOffset:offset animated:NO];
}
@end

__attribute__((objc_runtime_name("_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController")))
@interface PlaylistController : UIViewController <UIScrollViewDelegate> @end
@implementation PlaylistController
- (void)scrollViewWillEndDragging:(UIScrollView *)scroll withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)target {
    if (target->y < -506) target->y = target->y <= -573 ? -640 : -506;
}
@end

static void checkFindRelease(UIView *page, dispatch_block_t done) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGKeyLikedPullSearch];
    SGSetEnabled(SGKeyLikedPullSearch, YES);
    PlaylistController *controller = [PlaylistController new];
    [page addSubview:controller.view];
    InsetList *list = [InsetList new];
    [controller.view addSubview:list];
    PlaylistHeader *header = [PlaylistHeader new];
    [controller addChildViewController:header];
    [controller.view addSubview:header.view];
    list.accessibilityIdentifier = SGRPlaylistListIdentifier;
    list.contentInset = UIEdgeInsetsMake(640, 0, 0, 0);
    Drag *drag = [Drag new];
    [controller.view addGestureRecognizer:drag];
    list.drag = drag;
    FindButton *field = [FindButton new];
    [header.view addSubview:field];
    SGRPlaylistBindFind(list, field);
    void (^release)(CGFloat, CGFloat, CGFloat, UIGestureRecognizerState) =
    ^(CGFloat start, CGFloat peak, CGFloat stop, UIGestureRecognizerState state) {
        list.contentOffset = CGPointMake(0, start);
        [drag send:UIGestureRecognizerStateBegan];
        list.contentOffset = CGPointMake(0, peak);
        [drag send:UIGestureRecognizerStateChanged];
        list.contentOffset = CGPointMake(0, stop);
        [drag send:state];
        HARNESS_CHECK(fabs(list.contentOffset.y - stop) < 0.5);
    };
    release(-506, -585, -570, UIGestureRecognizerStateEnded);
    release(-470, -630, -630, UIGestureRecognizerStateEnded);
    release(-506, -600, -600, UIGestureRecognizerStateCancelled);
    release(-506, -600, -600, UIGestureRecognizerStateFailed);
    UIView *search = [UIView new];
    search.accessibilityIdentifier = @"PL.SearchViewController.SearchBar";
    [page addSubview:search];
    release(-506, -630, -630, UIGestureRecognizerStateEnded);
    [search removeFromSuperview];
    MarkedField *marked = [MarkedField new];
    marked.text = @"한";
    [page addSubview:marked];
    release(-506, -630, -630, UIGestureRecognizerStateEnded);
    HARNESS_CHECK([marked.text isEqual:@"한"]);
    [marked removeFromSuperview];
    const struct { CGFloat proposed, stop; } steps[] = {{-604, -604}, {-544, -544}, {-650, -640}};
    for (size_t i = 0; i < sizeof steps / sizeof steps[0]; i++) {
        CGPoint target = CGPointMake(0, steps[i].proposed);
        [controller scrollViewWillEndDragging:list withVelocity:CGPointZero targetContentOffset:&target];
        HARNESS_CHECK(target.y == steps[i].stop);
    }
    release(-506, -630, -540, UIGestureRecognizerStateEnded);
    SGSetEnabled(SGKeyLikedPullSearch, NO);
    release(-506, -630, -540, UIGestureRecognizerStateEnded);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!field.opened);
        SGSetEnabled(SGKeyLikedPullSearch, YES);
        release(-506, -520, -586, UIGestureRecognizerStateEnded);
        HARNESS_CHECK(!field.opened);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(field.opened && list.contentOffset.y == -586);
            field.opened = NO;
            release(-506, -630, -540, UIGestureRecognizerStateEnded);
            EncoreFindField *native = [[EncoreFindField alloc] initWithFrame:CGRectMake(0,0,275,36)];
            native.accessibilityIdentifier = @"Components.Header.UI.Toolbar.SearchField";
            [header.view addSubview:native];
            SGRPlaylistBindFind(list, native);
            list.contentInset = UIEdgeInsetsMake(303, 0, 0, 0);
            release(-231, -343.3, -285, UIGestureRecognizerStateEnded);
            [drag send:UIGestureRecognizerStateEnded];
            HARNESS_CHECK(!native.editingRequests);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!field.opened && native.editingRequests == 1 && list.contentOffset.y == -285);
                list.contentInset = UIEdgeInsetsMake(572, 0, 0, 0);
                release(-445, -603.3, -572, UIGestureRecognizerStateEnded);
                [page addSubview:marked];
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(native.editingRequests == 1 && [marked.text isEqual:@"한"]);
                    [marked removeFromSuperview];
                    release(-445, -603.3, -572, UIGestureRecognizerStateEnded);
                    native.enabled = NO;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        HARNESS_CHECK(native.editingRequests == 1);
                        [defaults setObject:saved forKey:SGKeyLikedPullSearch];
                        [controller.view removeFromSuperview];
                        puts("PASS Find: deferred editing, rebound, cancellation, IME, rebinding and native snap");
                        done();
                    });
                });
            });
        });
    });
}

static void checkNestedToolbar(UIView *page) {
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.accessibilityIdentifier = SGRPlaylistListIdentifier;
    [page addSubview:list];
    list.contentSize = CGSizeMake(320, 800);
    CGFloat edge = page.safeAreaInsets.top + 44;
    Class bar = objc_allocateClassPair(UIView.class, LEGACY_LIST ? "Toolbar_Core.ToolbarBarView" : "Reprise_ActionsBarKit.ActionsBarView", 0);
    objc_registerClassPair(bar);
    UIView *toolbar = [[bar alloc] initWithFrame:CGRectMake(0, edge+32, 320, 32)];
    [list addSubview:toolbar];
    Class chips = objc_allocateClassPair(UIView.class, LEGACY_LIST ? "Toolbar_Core.ToolbarChipCollectionView" :
                                         "Reprise_ActionsBarKit.ActionsBarChipCollectionView", 0);
    objc_registerClassPair(chips);
    UIView *row = [[chips alloc] initWithFrame:toolbar.bounds];
    [toolbar addSubview:row];
    toolbarPass(row.superview);
    list.contentOffset = CGPointMake(0, 48);
    HARNESS_CHECK(fabs(row.layer.opacity-0.5) < 0.001 && row.userInteractionEnabled);
    toolbar.frame = CGRectOffset(toolbar.frame, 0, 32);
    list.contentOffset = CGPointMake(0, 64);
    HARNESS_CHECK(row.layer.opacity == 0 && !row.userInteractionEnabled);
    list.contentOffset = CGPointZero;
    HARNESS_CHECK(row.layer.opacity == 1 && row.userInteractionEnabled);
}

@interface MockDefaultToolbarElement : UIView @end
@implementation MockDefaultToolbarElement @end

__attribute__((objc_runtime_name("_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPCollectionViewDelegate")))
@interface PlaylistDelegate : NSObject <UICollectionViewDelegate>
@property(nonatomic, weak) UIView *toolbar;
@end
@implementation PlaylistDelegate
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    self.toolbar.frame = CGRectMake(0, MAX(60, 8 - scroll.contentOffset.y), 320, 32);
}
@end

@interface TestList : UICollectionView
@property(nonatomic, strong) PlaylistDelegate *playlistDelegate;
@property(nonatomic, strong) PlaylistHeader *header;
@end
@implementation TestList
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (!self.superview) return;
    self.accessibilityIdentifier = SGRPlaylistListIdentifier;
    self.playlistDelegate = [PlaylistDelegate new];
    self.delegate = self.playlistDelegate;
    self.header = [PlaylistHeader new];
    [self.superview addSubview:self.header.view];
}
@end

static void checkFreeToolbar(Class listClass) {
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 844)];
    TestList *list = [[listClass alloc] initWithFrame:page.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    list.contentInset = UIEdgeInsetsMake(640, 0, 0, 0);
    UIView *row = [[MockDefaultToolbarElement alloc] initWithFrame:CGRectMake(0, 640, 320, 32)];
    [page addSubview:row];
    UIScrollView *chips = [[UIScrollView alloc] initWithFrame:row.bounds];
    chips.contentSize = CGSizeMake(527, 32);
    [row addSubview:chips];
    list.contentOffset = CGPointMake(0, -640);
    list.contentOffset = CGPointMake(0, -639.75);
    HARNESS_CHECK([page hitTest:CGPointMake(120, 656) withEvent:nil] == chips);
    // Offset arrives before Spotify's next sibling layout.
    list.contentOffset = CGPointMake(0, -628);
    HARNESS_CHECK(row.alpha == 1);
}

@interface MixPage : UIView @end
@implementation MixPage
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(47, 0, 34, 0); }
@end

static void checkMix(Class listClass, Class pageClass, BOOL delayed) {
    UIView *page = [[pageClass alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    TestList *list = [[listClass alloc] initWithFrame:page.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentInset = UIEdgeInsetsMake(500.3, 0, 0, 0);
    list.contentSize = CGSizeMake(390, 2000);
    UIView *row = [MockDefaultToolbarElement new];
    [page addSubview:row];
    const struct { CGFloat offset, y, alpha; } steps[] = {
        {-500.3, 508 + 1./3, 1}, {-499.7, 507 + 2./3, 1},
        {-270.3, 278 + 1./3, 1}, {-105.3, 113 + 1./3, 1},
        {-70.3, 107, 0}, {99.7, 107, 0}, {-105.3, 113 + 1./3, 1}, {-500.3, 508 + 1./3, 1},
        {-99, 107, 1}, {-87, 107, 0.5}, {149.7, 107, 0}, {-99, 107, 1}
    };
    for (size_t i = 0; i < sizeof steps / sizeof steps[0]; i++) {
        CGRect frame = CGRectMake(0, steps[i].y, 390, 52);
        if (!delayed || !i) row.frame = frame;
        [list setContentOffset:CGPointMake(0, steps[i].offset) animated:NO];
        if (delayed) row.frame = frame;
        if (row.alpha != steps[i].alpha || row.userInteractionEnabled != (steps[i].alpha == 1))
            HARNESS_FAIL(@"Mix at %.1f: alpha %.3f, touches %d", steps[i].offset, row.alpha, row.userInteractionEnabled);
    }
}

__attribute__((objc_runtime_name("_TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView")))
@interface LegacyList : TestList @end
@implementation LegacyList @end
#if !LEGACY_LIST
__attribute__((objc_runtime_name("_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPPlaylistCollectionView")))
@interface PlaylistList : TestList @end
@implementation PlaylistList @end
#endif

__attribute__((objc_runtime_name("_TtC24ListUXPlatform_LayoutKit10ListLayout")))
@interface ListLayout : UICollectionViewCompositionalLayout @end
@implementation ListLayout @end

@interface PlaylistFixture : NSObject
+ (NSObject *)populate:(UICollectionView *)list tracks:(NSInteger)tracks prompts:(BOOL)prompts;
@end

static void checkRecommendations(UIView *host, NSInteger tracks, BOOL prompts, CGFloat end, CGFloat withEstimates) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGRKeyPlaylistHideRecommendations];
    SGSetEnabled(SGRKeyPlaylistHideRecommendations, YES);
    PlaylistController *controller = [PlaylistController new];
    [host addSubview:controller.view];
    ListLayout *layout = [[ListLayout alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
            NSCollectionLayoutSize *size = [NSCollectionLayoutSize
                sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                heightDimension:section ? [NSCollectionLayoutDimension estimatedDimension:64] :
                                          [NSCollectionLayoutDimension absoluteDimension:60]];
            return [NSCollectionLayoutSection sectionWithGroup:
                [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]]];
        }];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 390, 844) collectionViewLayout:layout];
    list.traitOverrides.displayScale = 3;
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentInset = UIEdgeInsetsMake(583, 0, 205, 0);
    list.accessibilityIdentifier = SGRPlaylistListIdentifier;
    [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"row"];
    [controller.view addSubview:list];
    __attribute__((objc_precise_lifetime)) NSObject *source = [PlaylistFixture populate:list tracks:tracks prompts:prompts];
    CGFloat bottom = end + list.contentInset.bottom - list.bounds.size.height;
    void (^scrollHidden)(void) = ^{
        [controller viewWillAppear:NO];
        for (NSNumber *offset in @[@(-list.contentInset.top), @(-307), @(bottom - 107), @(bottom)]) {
            list.contentOffset = CGPointMake(0, offset.doubleValue);
            [list layoutIfNeeded];
            HARNESS_CHECK(list.contentSize.height == end && list.contentOffset.y == offset.doubleValue);
            for (NSIndexPath *path in list.indexPathsForVisibleItems) HARNESS_CHECK(path.section <= 1);
        }
        HARNESS_CHECK([list.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForItem:tracks-1 inSection:1]]);
    };
    scrollHidden();
    SGSetEnabled(SGRKeyPlaylistHideRecommendations, NO);
    [controller viewWillAppear:NO];
    list.contentOffset = CGPointMake(0, -list.contentInset.top);
    [list layoutIfNeeded];
    HARNESS_CHECK(list.contentSize.height == withEstimates);
    list.contentOffset = CGPointMake(0, withEstimates + list.contentInset.bottom - list.bounds.size.height);
    [list layoutIfNeeded];
    for (NSInteger section = 2; section < list.numberOfSections; section++)
        for (NSInteger item = 0; item < [list numberOfItemsInSection:section]; item++)
            HARNESS_CHECK([list.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForItem:item inSection:section]]);
    SGSetEnabled(SGRKeyPlaylistHideRecommendations, YES);
    scrollHidden();
    [controller.view removeFromSuperview];
    [defaults setObject:saved forKey:SGRKeyPlaylistHideRecommendations];
    SGPrefsChanged();
}

static void check(Class listClass, Class rowClass) {
    UIView *page = [UIView new];
    TestList *list = [[listClass alloc] initWithFrame:CGRectMake(0, 0, 320, 400)
                                collectionViewLayout:[UICollectionViewFlowLayout new]];
    UIView *row = [rowClass new];
    [page addSubview:list];
    [page addSubview:row];
    list.playlistDelegate.toolbar = row;
    list.header.minimumHeight = 56;
    list.contentInset = UIEdgeInsetsMake(92, 0, 0, 0);
    list.contentSize = CGSizeMake(320, 800);
    BOOL isChip = rowClass == MockDefaultToolbarElement.class;
    if (!isChip) row.alpha = 0.75;
    const struct { CGFloat offset, alpha; } steps[] = {
        {-92, 1}, {-72, 1}, {-52, 1}, {-40, 0.5}, {-28, 0}, {-12, 0},
        {-40, 0.5}, {-51, 23./24}, {-52, 1}, {-53, 1}, {-92, 1},
        {-72, 1}, {-28, 0}, {-40, 0.5}, {-72, 1}
    };
    for (size_t i = 0; i < sizeof steps / sizeof steps[0]; i++) {
        list.contentOffset = CGPointMake(0, steps[i].offset);
        CGFloat alpha = isChip ? steps[i].alpha : 0.75;
        BOOL touches = !isChip || steps[i].alpha == 1;
        if (fabs(row.alpha - alpha) > 0.002 || row.userInteractionEnabled != touches)
            HARNESS_FAIL(@"%@ at %.0f: alpha %.3f (wanted %.3f), touches %d (wanted %d)",
                         rowClass, steps[i].offset, row.alpha, alpha, row.userInteractionEnabled, touches);
        HARNESS_CHECK(list.contentOffset.y == steps[i].offset && list.alpha == 1 && list.userInteractionEnabled);
    }
}

@interface ChipPage : UIViewController @end
@implementation ChipPage
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.traitOverrides.displayScale = 3;
    checkRecommendations(self.view, 11, NO, 764, 1276);
    checkRecommendations(self.view, 1000, YES, 64060, 64636);
    checkMix(LegacyList.class, MixPage.class, YES);
    checkFreeToolbar(LegacyList.class);
    check(LegacyList.class, MockDefaultToolbarElement.class);
    check(LegacyList.class, UIView.class);
#if !LEGACY_LIST
    checkMix(PlaylistList.class, MixPage.class, NO);
    checkMix(PlaylistList.class, MixPage.class, YES);
    checkMix(PlaylistList.class, UIView.class, YES);
    checkFreeToolbar(PlaylistList.class);
    check(PlaylistList.class, MockDefaultToolbarElement.class);
    check(PlaylistList.class, UIView.class);
#endif
    checkNestedToolbar(self.view);
    checkFindRelease(self.view, ^{
        puts("Playlist chip row: passed");
        exit(0);
    });
}
@end

@interface ChipApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation ChipApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    self.window.rootViewController = [ChipPage new];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(ChipApp.class)); }
}
