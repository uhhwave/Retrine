#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "Playlist.h"
#import "Core/SGUIMode.h"
#import "Core/SGPrefs.h"
#import "Shared/LikedSongs/LikedSearch.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRWide.h"
#import "Redesigned/Library/SGRLikedArtwork.h"
#import "../album/hero-edges.h"
#import "../harness-wait.h"

#if LEGACY_LIST
__attribute__((objc_runtime_name("Toolbar_Core.ToolbarBarView")))
#else
__attribute__((objc_runtime_name("Reprise_ActionsBarKit.ActionsBarView")))
#endif
@interface Toolbar : UIView @end
@implementation Toolbar @end

#if LEGACY_LIST
__attribute__((objc_runtime_name("Toolbar_Core.ToolbarChipCollectionView")))
#else
__attribute__((objc_runtime_name("Reprise_ActionsBarKit.ActionsBarChipCollectionView")))
#endif
@interface ToolbarRow : UICollectionView <UICollectionViewDataSource> @end
@implementation ToolbarRow
- (NSInteger)collectionView:(UICollectionView *)row numberOfItemsInSection:(NSInteger)section { return 6; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)row cellForItemAtIndexPath:(NSIndexPath *)path {
    return [row dequeueReusableCellWithReuseIdentifier:@"chip" forIndexPath:path];
}
@end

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
        _contentViewController.view.accessibilityIdentifier = @"_headerContentContainer";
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

@interface SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation : NSObject
@property(nonatomic, copy) NSString *formatListType;
@end
@implementation SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation
- (id)initWithRootUIElements:(id)elements imageLoader:(id)loader contentComponent:(long long)component
               hasCreatorRow:(BOOL)creator shouldSnapToGrid:(BOOL)snap useEditIconPlaceholder:(BOOL)placeholder {
    return [super init];
}
- (id)defaultHeaderViewModel { return self; }
- (NSString *)playlistName { return @"Liked Songs"; }
- (CGFloat)headerHeight { return 238; }
@end

@interface CollectionSongs_PlaylistImplFixture : SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation @end
@implementation CollectionSongs_PlaylistImplFixture @end
@interface LocalFiles_LocalFilesHeaderImplFixture : SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation @end
@implementation LocalFiles_LocalFilesHeaderImplFixture @end
@interface _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout @end
#if LEGACY_LIST
static IMP scalarDelivery;
@interface SPTImageLoaderImplementation : NSObject @end
@implementation SPTImageLoaderImplementation
+ (void)load {
    scalarDelivery = class_getMethodImplementation(self, @selector(dispatchSuccessCallbackWithImage:forURL:startTime:context:));
}
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(NSTimeInterval)time context:(id)context {}
@end
#else
@interface SPTImageLoaderImplementation : NSObject
@property(nonatomic, strong) UIImage *delivered;
@property(nonatomic, strong) NSURL *url;
@property(nonatomic, strong) id startTime, context;
@property(nonatomic) NSUInteger deliveries;
@end
@implementation SPTImageLoaderImplementation
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)time context:(id)context {
    self.deliveries++;
    self.delivered = image;
    self.url = url;
    self.startTime = time;
    self.context = context;
}
@end
@interface CountingLoader : SPTImageLoaderImplementation
@property(nonatomic) NSUInteger entries;
@end
@implementation CountingLoader
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)time context:(id)context {
    self.entries++;
    [super dispatchSuccessCallbackWithImage:image forURL:url startTime:time context:context];
}
@end
#endif
@interface ArtistList : UITableView @end
@implementation ArtistList
- (NSInteger)numberOfSections { return 2; }
- (NSInteger)numberOfRowsInSection:(NSInteger)section { return section ? 1 : 7; }
- (CGRect)rectForHeaderInSection:(NSInteger)section { return CGRectMake(0, 0, 390, section ? 48 : 0); }
@end

__attribute__((objc_runtime_name("_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController")))
@interface PlaylistController : UIViewController <UIScrollViewDelegate>
@property(nonatomic, strong) SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation *headerController;
@end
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
    UIView *content = [UIView new];
    content.accessibilityIdentifier = @"_contentViewContainer";
    [header.contentViewController.view addSubview:content];
    void (^layoutHeader)(CGFloat, CGFloat) = ^(CGFloat full, CGFloat reserved) {
        header.view.frame = CGRectMake(0, -reserved, 390, full);
        header.contentViewController.view.frame = header.view.bounds;
        content.frame = CGRectMake(0, reserved, 390, full-reserved);
    };
    layoutHeader(687, 181);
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
            layoutHeader(303, 72);
            release(-231, -343.3, -285, UIGestureRecognizerStateEnded);
            [drag send:UIGestureRecognizerStateEnded];
            HARNESS_CHECK(!native.editingRequests);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!field.opened && native.editingRequests == 1 && list.contentOffset.y == -285);
                list.contentInset = UIEdgeInsetsMake(572, 0, 0, 0);
                layoutHeader(572, 127);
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

static void checkNestedToolbar(UIView *host, BOOL enabled) {
    PlaylistController *controller = [PlaylistController new];
    UIView *page = controller.view;
    page.frame = host.bounds;
    [host addSubview:page];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.accessibilityIdentifier = SGRPlaylistListIdentifier;
    [page addSubview:list];
    list.contentSize = CGSizeMake(320, 800);
    CGFloat edge = page.safeAreaInsets.top + 44;
    UIView *toolbar = [[Toolbar alloc] initWithFrame:CGRectMake(0, edge+32, 320, 32)];
    [list addSubview:toolbar];
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    layout.itemSize = CGSizeMake(80, 32);
    layout.minimumLineSpacing = 8;
    ToolbarRow *row = [[ToolbarRow alloc] initWithFrame:toolbar.bounds collectionViewLayout:layout];
    row.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [row registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"chip"];
    row.dataSource = row;
    [toolbar addSubview:row];
    [row layoutIfNeeded];
    HARNESS_CHECK(row.contentSize.width - row.bounds.size.width == 200);
    row.contentOffset = CGPointMake(200, 0);
    [row layoutIfNeeded];
    UICollectionViewCell *last = [row cellForItemAtIndexPath:[NSIndexPath indexPathForItem:5 inSection:0]];
    HARNESS_CHECK(row.contentOffset.x == 200 && last && CGRectContainsRect(toolbar.bounds, [last convertRect:last.bounds toView:toolbar]));
    list.contentOffset = CGPointMake(0, 48);
    HARNESS_CHECK(fabs(row.layer.opacity-(enabled ? 0.5 : 1)) < 0.001 && row.userInteractionEnabled);
    toolbar.frame = CGRectOffset(toolbar.frame, 0, 32);
    list.contentOffset = CGPointMake(0, 64);
    HARNESS_CHECK(row.layer.opacity == (enabled ? 0 : 1) && row.userInteractionEnabled == !enabled);
    list.contentOffset = CGPointZero;
    HARNESS_CHECK(row.layer.opacity == 1 && row.userInteractionEnabled);
#if !LEGACY_LIST
    if (enabled) {
        UICollectionViewCell *closed = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 320, 0)];
        closed.clipsToBounds = YES;
        toolbar.accessibilityIdentifier = SGRPlaylistCurationIdentifier;
        [page addSubview:closed];
        [closed addSubview:toolbar];
        [row setNeedsLayout];
        [row layoutIfNeeded];
        HARNESS_CHECK(row.bounds.size.width == 520);
    }
#endif
    [page removeFromSuperview];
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

@interface ReadableToolbar : UIView
@property(nonatomic) CGFloat maskInset;
@property(nonatomic, strong) UIView *sort, *select;
@end
@implementation ReadableToolbar
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _sort = [UIView new];
        _select = [UIView new];
        [self addSubview:_sort];
        [self addSubview:_select];
        CAGradientLayer *mask = [CAGradientLayer layer];
        mask.startPoint = CGPointMake(0, 0.5);
        mask.endPoint = CGPointMake(1, 0.5);
        id clear = (id)UIColor.clearColor.CGColor, solid = (id)UIColor.blackColor.CGColor;
        mask.colors = @[clear, solid, solid, clear];
        self.layer.mask = mask;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (!width) return;
    _maskInset = MAX(0, (width - 672) / 2);
    CAGradientLayer *mask = (id)self.layer.mask;
    mask.frame = self.bounds;
    CGFloat edge = _maskInset / width, opaque = (_maskInset + 16) / width;
    mask.locations = @[@(edge), @(opaque), @(1 - opaque), @(1 - edge)];
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _sort.frame = CGRectMake(rtl ? width - 88 : 16, 0, 72, 32);
    _select.frame = CGRectOffset(_sort.frame, rtl ? -80 : 80, 0);
}
@end

@interface PlaylistPane : UIView <UICollectionViewDataSource>
@property(nonatomic) UIEdgeInsets safe;
@end
@implementation PlaylistPane
- (UIEdgeInsets)safeAreaInsets { return self.safe; }
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 3; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [list dequeueReusableCellWithReuseIdentifier:path.item ? @"track" : @"toolbar" forIndexPath:path];
    UIView *content = cell.contentView;
    if (!content.subviews.count) {
        if (!path.item) {
            ReadableToolbar *toolbar = [[ReadableToolbar alloc] initWithFrame:content.bounds];
            toolbar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [content addSubview:toolbar];
        } else {
            for (NSNumber *offset in @[@16, @60]) {
                UIView *icon = [UIView new];
                icon.translatesAutoresizingMaskIntoConstraints = NO;
                [content addSubview:icon];
                [NSLayoutConstraint activateConstraints:@[
                    [icon.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-offset.doubleValue],
                    [icon.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
                    [icon.widthAnchor constraintEqualToConstant:20], [icon.heightAnchor constraintEqualToConstant:20]
                ]];
            }
        }
    }
    return cell;
}
@end

static void checkTabletColumn(UIView *host, Class listClass, BOOL rtl) {
    PlaylistController *controller = [PlaylistController new];
    UIView *screen = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1194, 834)];
    [host addSubview:screen];
    PlaylistPane *page = [PlaylistPane new];
    controller.view = page;
    page.traitOverrides.displayScale = 2;
    page.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPad;
    page.traitOverrides.layoutDirection = rtl ? UITraitEnvironmentLayoutDirectionRightToLeft : UITraitEnvironmentLayoutDirectionLeftToRight;
    page.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    page.translatesAutoresizingMaskIntoConstraints = NO;
    [screen addSubview:page];
    NSLayoutConstraint *width = [page.widthAnchor constraintEqualToConstant:1178];
    NSLayoutConstraint *height = [page.heightAnchor constraintEqualToConstant:797];
    [NSLayoutConstraint activateConstraints:@[
        width, height, [page.leftAnchor constraintEqualToAnchor:screen.leftAnchor constant:8],
        [page.topAnchor constraintEqualToAnchor:screen.topAnchor constant:37]
    ]];
    [screen layoutIfNeeded];
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
            NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                heightDimension:[NSCollectionLayoutDimension absoluteDimension:56]];
            NSCollectionLayoutSection *rows = [NSCollectionLayoutSection sectionWithGroup:
                [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]]];
            rows.contentInsetsReference = environment.container.contentSize.width > 672 ?
                UIContentInsetsReferenceLayoutMargins : UIContentInsetsReferenceNone;
            return rows;
        }];
    TestList *list = [[listClass alloc] initWithFrame:page.bounds collectionViewLayout:layout];
    list.semanticContentAttribute = page.semanticContentAttribute;
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    for (NSString *name in @[@"toolbar", @"track"]) [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:name];
    list.dataSource = page;
    list.translatesAutoresizingMaskIntoConstraints = NO;
    [page addSubview:list];
    NSLayoutConstraint *end = [list.trailingAnchor constraintEqualToAnchor:page.trailingAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [list.leadingAnchor constraintEqualToAnchor:page.leadingAnchor], end,
        [list.topAnchor constraintEqualToAnchor:page.topAnchor], [list.bottomAnchor constraintEqualToAnchor:page.bottomAnchor]
    ]];
    void (^fit)(CGFloat, CGFloat) = ^(CGFloat w, CGFloat h) {
        width.constant = w;
        height.constant = h;
        [screen layoutIfNeeded];
        CGFloat inset = MAX(0, (w - page.safe.left - page.safe.right - 672) / 2);
        // Leave wide mode without a fresh FTP write so the last directional margins must survive.
        if (w > h || ![SGRWidePane on:page])
            list.layoutMargins = UIEdgeInsetsMake(12, page.safe.left + inset, 20, page.safe.right + inset);
        SGRWidePane *pane = [SGRWidePane fit:page songs:@[list] list:list];
        SGRPlaylistWideMargins(list);
        [pane layOut:nil];
        [page layoutIfNeeded];
        [list layoutIfNeeded];
    };
    void (^check)(CGFloat, CGFloat) = ^(CGFloat x, CGFloat span) {
        CGFloat left = rtl ? page.bounds.size.width - x - span : x;
        for (NSInteger i = 0; i < 3; ++i) {
            UICollectionViewCell *cell = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]];
            HARNESS_CHECK(cell && cell.window);
            [cell layoutIfNeeded];
            CGRect frame = [cell convertRect:cell.bounds toView:page];
            if (frame.origin.x != left || frame.size.width != span)
                HARNESS_FAIL(@"RTL %d page %@ list %@ margins %@ cell %ld %@ wanted %.1f + %.1f", rtl,
                             NSStringFromCGRect(page.bounds), NSStringFromCGRect(list.frame), NSStringFromUIEdgeInsets(list.layoutMargins),
                             (long)i, NSStringFromCGRect(frame), left, span);
            if (i) {
                HARNESS_CHECK(cell.contentView.subviews.count == 2);
                for (UIView *icon in cell.contentView.subviews) {
                    CGRect box = [icon convertRect:icon.bounds toView:page];
                    HARNESS_CHECK(!CGRectIsEmpty(box) && CGRectContainsRect(page.bounds, box) && CGRectContainsRect(frame, box));
                }
            } else {
                ReadableToolbar *bar = (id)cell.contentView.subviews.firstObject;
                HARNESS_CHECK(bar && bar.maskInset == 0 && bar.bounds.size.width == span);
                CGRect chips = CGRectUnion(bar.sort.frame, bar.select.frame);
                HARNESS_CHECK(CGRectContainsRect(CGRectInset(bar.bounds, 16, 0), chips));
                HARNESS_CHECK([list hitTest:[bar convertPoint:bar.sort.center toView:list] withEvent:nil] == bar.sort);
            }
        }
    };
    fit(1178, 797);
    HARNESS_CHECK(list.bounds.size.width == 766);
    check(459, 672);
    page.safe = rtl ? UIEdgeInsetsMake(0, 84, 0, 0) : UIEdgeInsetsMake(0, 0, 0, 84);
    fit(1178, 797);
    check(417, 672);
    page.safe = UIEdgeInsetsZero;
    [list setNeedsLayout];
    [list layoutIfNeeded];
    check(459, 672);
    fit(1366, 1024);
    check(553, 672);
    for (NSNumber *landscape in @[@YES, @NO]) {
        BOOL wide = landscape.boolValue;
        CGFloat w = wide ? 775 : 432, h = wide ? 769 : 1150;
        fit(w, h);
        HARNESS_CHECK(([SGRWidePane on:page] != nil) == wide);
        HARNESS_CHECK(list.layoutMargins.top == (wide ? 12 : 17) && list.layoutMargins.bottom == (wide ? 20 : 25));
        check(wide ? 392 : 0, wide ? 383 : 432);
        UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:1 curve:UIViewAnimationCurveLinear animations:^{
            fit(wide ? 1178 : 818, wide ? 797 : 1150);
        }];
        [animator startAnimation];
        [animator pauseAnimation];
        animator.fractionComplete = 0.4;
        check(wide ? 459 : 73, 672);
        animator.reversed = YES;
        animator.fractionComplete = 0.1;
        [animator stopAnimation:NO];
        [animator finishAnimationAtPosition:UIViewAnimatingPositionStart];
        width.constant = w;
        height.constant = h;
        [screen layoutIfNeeded];
        [[SGRWidePane on:page] layOut:nil];
        [page layoutIfNeeded];
        HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(list.layoutMargins, UIEdgeInsetsMake(12, 0, 20, 0)));
        check(wide ? 392 : 0, wide ? 383 : 432);
        if (wide) {
            end.constant = 403;
            [page layoutIfNeeded];
            check(392, 383);
            end.constant = 0;
            [page layoutIfNeeded];
            check(392, 383);
            list.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(17, 51.5, 25, 51.5);
            HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(list.layoutMargins, UIEdgeInsetsMake(17, 0, 25, 0)));
        }
    }
    HARNESS_CHECK(list.panGestureRecognizer.view == list);
    fit(1178, 797);
    check(459, 672);
    [screen removeFromSuperview];
}

__attribute__((objc_runtime_name("_TtC24ListUXPlatform_LayoutKit10ListLayout")))
@interface ListLayout : UICollectionViewCompositionalLayout @end
@implementation ListLayout @end

@interface PlaylistFixture : NSObject
+ (NSObject *)populate:(UICollectionView *)list tracks:(NSInteger)tracks prompts:(BOOL)prompts;
@end

static void checkRecommendations(UIView *host, UIContentSizeCategory category, NSInteger tracks, BOOL prompts, CGFloat end, CGFloat withEstimates) {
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
    list.traitOverrides.preferredContentSizeCategory = category;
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
            if (list.contentSize.height != end || list.contentOffset.y != offset.doubleValue)
                HARNESS_FAIL(@"%@ hidden: height %.1f expected %.1f, offset %.1f expected %@", category, list.contentSize.height, end, list.contentOffset.y, offset);
            for (NSIndexPath *path in list.indexPathsForVisibleItems) HARNESS_CHECK(path.section <= 1);
        }
        HARNESS_CHECK([list.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForItem:tracks-1 inSection:1]]);
    };
    scrollHidden();
    SGSetEnabled(SGRKeyPlaylistHideRecommendations, NO);
    [controller viewWillAppear:NO];
    list.contentOffset = CGPointMake(0, -list.contentInset.top);
    [list layoutIfNeeded];
    if (list.contentSize.height != withEstimates)
        HARNESS_FAIL(@"%@ visible: height %.1f expected %.1f", category, list.contentSize.height, withEstimates);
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

@interface SGRPlaylistHero : UIView
@property(nonatomic, readonly) UIImageView *picture;
@property(nonatomic) CGFloat restHeight;
@property(nonatomic, copy) UIColor *fieldColor;
@property(nonatomic, weak) UIScrollView *list;
- (void)followCover:(UIImageView *)source;
@end

// The hero of a phone's playlist on a real page: the cover is read by the page's field, whose color comes back to it.
// The header that carries it moves up beside the list as the list scrolls.
static void checkEdges(UIView *host) {
    CGRect frame = CGRectMake(0, 0, 393, 336);
    [edgeCovers() enumerateKeysAndObjectsUsingBlock:^(NSString *name, UIColor *color, BOOL *stop) {
        PlaylistController *controller = [PlaylistController new];
        UIView *page = controller.view;
        page.traitOverrides.displayScale = kEdgeScale;
        page.frame = CGRectMake(0, 0, 393, 852);
        [host addSubview:page];
        [page layoutIfNeeded];
        SGRPlaylistHero *hero = [[NSClassFromString(@"SGRPlaylistHero") alloc] initWithFrame:frame];
        hero.restHeight = frame.size.height;
        [page addSubview:hero];
        UIImageView *source = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 243, 243)];
        source.image = edgeCover(color);
        [hero followCover:source];
        HARNESS_AWAIT(SGRPlaylistResolvedColor(hero) != nil);
        HARNESS_CHECK([hero.fieldColor isEqual:SGRPlaylistFieldColor(hero)]);
        [hero layoutIfNeeded];
        InsetList *list = [[InsetList alloc] initWithFrame:page.bounds];
        list.contentSize = CGSizeMake(393, 1704);
        [page addSubview:list];
        hero.list = list;
        for (size_t i = 0; i < sizeof kEdgeScrolls / sizeof *kEdgeScrolls; i++) {
            hero.frame = CGRectOffset(frame, 0, -kEdgeScrolls[i]);
            list.contentOffset = CGPointMake(0, kEdgeScrolls[i]);
            checkHeroEdges([@"playlist " stringByAppendingString:name], hero, color, SGRPlaylistFieldColor(hero), kEdgeScrolls[i]);
        }
        [page removeFromSuperview];
    }];
}

#if !LEGACY_LIST
static BOOL blueCover(UIImage *image) {
    uint8_t rgb[4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(rgb, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(context);
    return rgb[2] > rgb[0];
}

static void checkDrawnCovers(UIView *host) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id saved = [prefs objectForKey:SGRKeyLikedStyle];
    SGRChooseLikedStyle(4);
    PlaylistController *page = [PlaylistController new];
    page.view.traitOverrides.displayScale = 2;
    page.view.frame = CGRectMake(0, 0, 402, 860);
    [host addSubview:page.view];
    [page viewDidLayoutSubviews];
    UIView *background = [[UIView alloc] initWithFrame:page.view.bounds];
    background.accessibilityIdentifier = @"_backgroundViewContainer";
    [page.view addSubview:background];
    UIView *plane = [[UIView alloc] initWithFrame:background.bounds];
    [background addSubview:plane];
    UIView *layout = [[_TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout alloc] initWithFrame:CGRectMake(0, 0, 402, 453)];
    [page.view addSubview:layout];
    UIView *block = [[UIView alloc] initWithFrame:CGRectMake(0, 344, 386, 109)];
    [layout addSubview:block];
    SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation *(^makeHeader)(Class) = ^(Class cls) {
        return [[cls alloc] initWithRootUIElements:nil imageLoader:nil contentComponent:0
                                    hasCreatorRow:NO shouldSnapToGrid:NO useEditIconPlaceholder:NO];
    };
    page.headerController = makeHeader(CollectionSongs_PlaylistImplFixture.class);
    page.headerController.formatListType = @"liked-songs";
    HARNESS_CHECK(page.headerController.headerHeight > 238);
    [layout setNeedsLayout];
    [layout layoutIfNeeded];
    SGRPlaylistHero *hero = (id)plane.subviews.firstObject;
    HARNESS_CHECK([hero isKindOfClass:SGRPlaylistHero.class] && !hero.hidden && hero.picture.image && !blueCover(hero.picture.image));
    HARNESS_AWAIT(SGRPlaylistResolvedColor(hero) != nil);
    UIColor *sunset = SGRPlaylistResolvedColor(hero);
    UIImage *source = edgeCover(UIColor.greenColor);
    CountingLoader *loader = [CountingLoader new];
    [loader dispatchSuccessCallbackWithImage:source forURL:[NSURL URLWithString:@"https://i.scdn.co/image/other"] startTime:nil context:nil];
    HARNESS_CHECK(loader.delivered == source);
    NSURL *url = [NSURL URLWithString:@"https://misc.scdn.co/liked-songs/liked-songs-300.png"];
    NSObject *time = [NSObject new], *context = [NSObject new];
    [loader dispatchSuccessCallbackWithImage:source forURL:url startTime:time context:context];
    HARNESS_CHECK(loader.deliveries == 2 && loader.entries == 2 && loader.url == url &&
                  loader.startTime == time && loader.context == context);
    HARNESS_CHECK(loader.delivered != source && CGSizeEqualToSize(loader.delivered.size, source.size) && !blueCover(loader.delivered));
    UIImageView *tile = [[UIImageView alloc] initWithImage:loader.delivered];
    [host addSubview:tile];
    SGRChooseLikedStyle(5);
    [layout layoutIfNeeded];
    HARNESS_CHECK(blueCover(hero.picture.image) && blueCover(tile.image));
    HARNESS_AWAIT(SGRPlaylistResolvedColor(hero) && ![sunset isEqual:SGRPlaylistResolvedColor(hero)]);
    NSObject *later = [NSObject new], *other = [NSObject new];
    NSURL *large = [NSURL URLWithString:@"https://misc.scdn.co/liked-songs/liked-songs-640.png"];
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [loader dispatchSuccessCallbackWithImage:source forURL:large startTime:later context:other];
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    });
    HARNESS_AWAIT(drained);
    HARNESS_CHECK(loader.deliveries == 3 && loader.entries == 3 && loader.url == large &&
                  loader.startTime == later && loader.context == other);
    HARNESS_CHECK(blueCover(loader.delivered));
    [tile removeFromSuperview];
    UIImage *ocean = hero.picture.image;
    NSDictionary *arguments = [prefs volatileDomainForName:NSArgumentDomain];
    void (^style)(NSInteger) = ^(NSInteger value) {
        NSMutableDictionary *domain = [arguments mutableCopy];
        domain[SGRKeyPlaylistHeaderStyle] = @(value);
        [prefs setVolatileDomain:domain forName:NSArgumentDomain];
        SGPrefsChanged();
        [layout setNeedsLayout];
        [layout layoutIfNeeded];
        [hero layoutIfNeeded];
    };
    page.headerController = makeHeader(LocalFiles_LocalFilesHeaderImplFixture.class);
    page.headerController.formatListType = @"local-list";
    HARNESS_CHECK(page.headerController.headerHeight > 238 && makeHeader(SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation.class).headerHeight == 238);
    style(0);
    HARNESS_CHECK(!hero.hidden && hero.picture.image && hero.picture.image != ocean);
    UIView *info = block.subviews.lastObject;
    HARNESS_CHECK([info isKindOfClass:SGRHeaderInfo.class]);
    CGRect art = hero.frame, text = info.frame;
    CALayer *mask = hero.layer.mask;
    CGFloat radius = hero.picture.superview.layer.cornerRadius;
    for (NSInteger choice = 1; choice <= 2; choice++) {
        style(choice);
        HARNESS_CHECK(info.superview == block && CGRectEqualToRect(info.frame, text));
        HARNESS_CHECK(!hero.hidden && CGRectEqualToRect(hero.frame, art) && hero.layer.mask == mask &&
                      hero.picture.superview.layer.cornerRadius == radius);
    }
    [prefs setVolatileDomain:arguments forName:NSArgumentDomain];
    SGPrefsChanged();
    HARNESS_CHECK([SGRPlaylistArtistCount([ArtistList new]) isEqual:@"7 songs • 1 release"]);
    [page.view removeFromSuperview];
    [prefs setObject:saved forKey:SGRKeyLikedStyle];
}
#endif

__attribute__((objc_runtime_name("Toolbar_ChipKit.ToolbarChipControl")))
@interface ToolbarChip : UIView @end
@implementation ToolbarChip @end
@interface _TtC28CollectionSongs_PlaylistImpl24HorizontalEdgeFadingView : UIView @end
@implementation _TtC28CollectionSongs_PlaylistImpl24HorizontalEdgeFadingView @end
__attribute__((objc_runtime_name("_TtC28CollectionSongs_PlaylistImplP33_894BD2856A50CDA1F47031F23BF98EB226ReadableChipsContainerView")))
@interface ReadableChips : UIView @end
@implementation ReadableChips @end
@interface _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView : UIView @end
@implementation _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView @end
@interface _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore14NestedChipView : UIView @end
@implementation _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore14NestedChipView @end
@interface _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView : UIView @end
@implementation _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView @end
@interface _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8PillView : UIView @end
@implementation _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8PillView @end
@interface _TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button9Secondary : UIView @end
@implementation _TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button9Secondary @end

static void checkGlass(UIView *host) {
    PlaylistController *page = [PlaylistController new];
    page.view.frame = host.bounds;
    [host addSubview:page.view];
    UIView *toolbar = [[ToolbarChip alloc] initWithFrame:CGRectMake(0, 80, 80, 32)];
    [page.view addSubview:toolbar];
    UIView *row = [[_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView alloc] initWithFrame:CGRectMake(0, 120, 300, 32)];
    UIView *container = [[ReadableChips alloc] initWithFrame:row.frame];
    [page.view addSubview:container];
    row.frame = container.bounds;
    [container addSubview:row];
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:row.bounds];
    [row addSubview:scroll];
    UIView *item = [[_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore14NestedChipView alloc] initWithFrame:toolbar.bounds];
    [scroll addSubview:item];
    UIView *chip = [[_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView alloc] initWithFrame:item.bounds];
    [item addSubview:chip];
    UIView *pill = [[_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8PillView alloc] initWithFrame:chip.bounds];
    pill.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1];
    [chip addSubview:pill];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:SGRKeyPlaylistGlassChips];
    UIView *legacy = [_TtC28CollectionSongs_PlaylistImpl24HorizontalEdgeFadingView new];
    [page.view addSubview:legacy];
    CALayer *cutouts = [CALayer layer];
    row.layer.mask = cutouts;
    for (UIView *wrapper in @[legacy, container]) {
        wrapper.layer.mask = [CAGradientLayer layer];
        [wrapper layoutSubviews];
        HARNESS_CHECK((wrapper.layer.mask == nil) == enabled);
    }
    HARNESS_CHECK(row.layer.mask == cutouts);
    HARNESS_CHECK(SGRIsGlassShape(toolbar.subviews.firstObject) == (enabled && !SGEnabled(SGRKeyPlaylistHideCuration)));
    HARNESS_CHECK(SGRIsGlassShape(chip.subviews.firstObject) == enabled);
    pill.backgroundColor = UIColor.greenColor;
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK([pill.backgroundColor isEqual:UIColor.greenColor] && (!enabled || chip.subviews.firstObject.hidden));
    [page.view removeFromSuperview];
}

@interface ChipPage : UIViewController @end
@implementation ChipPage
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.traitOverrides.displayScale = 3;
    BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:SGKeyRedesign];
    HARNESS_CHECK(SGRedesignedUI() == enabled);
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"harness.tabletRTL"]) {
        HARNESS_CHECK(UIApplication.sharedApplication.userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
        checkTabletColumn(self.view, SGRPlaylistListClass() ?: SGRPlaylistLegacyListClass(), YES);
        puts("Playlist tablet RTL: passed");
        exit(0);
    }
#if LEGACY_LIST
    SEL delivery = @selector(dispatchSuccessCallbackWithImage:forURL:startTime:context:);
    HARNESS_CHECK(scalarDelivery && class_getMethodImplementation(SPTImageLoaderImplementation.class, delivery) == scalarDelivery);
#else
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"harness.glass"]) {
        checkGlass(self.view);
        if (!SGHidden(SGRKeyPlaylistGlassChips)) checkDrawnCovers(self.view);
        puts("Playlist chip row: passed");
        exit(0);
    }
#endif
    checkNestedToolbar(self.view, enabled);
    if (!enabled) {
        PlaylistController *controller = [PlaylistController new];
        UIScrollView *list = [UIScrollView new];
        list.accessibilityIdentifier = SGRPlaylistListIdentifier;
        list.contentInset = UIEdgeInsetsMake(640, 0, 0, 0);
        [controller.view addSubview:list];
        PlaylistHeader *header = [PlaylistHeader new];
        [controller.view addSubview:header.view];
        CGPoint stop = CGPointMake(0, -604);
        [controller scrollViewWillEndDragging:list withVelocity:CGPointZero targetContentOffset:&stop];
        HARNESS_CHECK(stop.y == -640);
        puts("Playlist chip row: passed");
        exit(0);
    }
    checkTabletColumn(self.view, SGRPlaylistListClass() ?: SGRPlaylistLegacyListClass(), NO);
    checkEdges(self.view);
    checkRecommendations(self.view, UIContentSizeCategoryLarge, 11, NO, 676, 1188);
    checkRecommendations(self.view, UIContentSizeCategoryLarge, 1000, YES, 56060, 56636);
    checkRecommendations(self.view, UIContentSizeCategoryAccessibilityMedium, 11, NO, 764, 1276);
    checkRecommendations(self.view, UIContentSizeCategoryAccessibilityMedium, 1000, YES, 64060, 64636);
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
    checkFindRelease(self.view, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGWillRestartNotification object:nil];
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
