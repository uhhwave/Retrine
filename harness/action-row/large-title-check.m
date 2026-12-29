#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Album/Album.h"
#import "Shared/AlbumQueue/AlbumPage.h"
#import "pages.inc"

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #expr); exit(1); } } while (0)

static BOOL modern = YES, pinned;
BOOL SGRedesignAvailable(void) { return modern; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRLayoutNavigationTitle(UINavigationController *navigation, UIView *control) { return pinned; }
void SGRRefreshPinnedTitles(void) {}
void SGRedesignForceFlags(NSString *owner, NSDictionary *flags) {}
__weak UIView *sgr_albumRoot;
__weak UIView *sgr_artistRoot;
NSNotificationName const SGRFieldColorDidChangeNotification = @"field";
SGRArtworkField *SGRPageFieldIn(UIView *page, const void *key, NSString *name) { return nil; }
SGRArtworkField *SGRPageFieldOn(UIView *view, const void *key) { return nil; }
UIColor *SGRNeutralField(void) { return nil; }
BOOL SGRPageFullCover(NSString *key) { return NO; }
void SGRFollowOffset(UIScrollView *scroll, const void *key, void (^follow)(UIScrollView *scroll)) { CHECK(NO); }
void SGRClearCellPaint(UIView *view) {}
BOOL SGRIsTrackContent(UIView *content) { CHECK(NO); return NO; }
void SGRLiftGrays(UIView *view) { CHECK(NO); }
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) { return nil; }

@implementation SGAlbumQueuePage
+ (NSString *)albumURI:(UIViewController *)page { return page.restorationIdentifier; }
@end
@interface _TtC18Profile_CommonImpl11ProfileView : UIView @end
@implementation _TtC18Profile_CommonImpl11ProfileView @end
@interface Placeholder : UIView
@property BOOL inspected;
@end
@implementation Placeholder
- (NSArray<UIView *> *)subviews {
    self.inspected = YES;
    return super.subviews;
}
@end
@interface _TtC32CreativeWorkPlatform_TemplateKit12TemplateView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit12TemplateView @end
@interface FTPViewController : UIViewController @end
@implementation FTPViewController @end
@interface CollectionArtistViewController : UIViewController @end
@implementation CollectionArtistViewController @end

@interface Item : UINavigationItem
@property (nonatomic) NSUInteger writes;
@end
@implementation Item
- (void)setStandardAppearance:(UINavigationBarAppearance *)appearance {
    self.writes++;
    [super setStandardAppearance:appearance];
}
@end

@interface Page : UIViewController
@property (nonatomic, strong) UINavigationItem *replacement;
@end
@implementation Page
- (UINavigationItem *)navigationItem { return self.replacement ?: super.navigationItem; }
@end

@interface Swipe : NSObject
@property (nonatomic, strong) UIViewController *from, *to;
@property (nonatomic) BOOL isCancelled;
@property (nonatomic) BOOL refuses;
@property (nonatomic) NSUInteger registrations;
@property (nonatomic, copy) void (^finish)(id);
@end
@implementation Swipe
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqual:UITransitionContextFromViewControllerKey] ? self.from : self.to;
}
- (BOOL)animateAlongsideTransition:(id)animation completion:(void (^)(id))completion {
    self.registrations++;
    if (self.refuses) return NO;
    self.finish = completion;
    return YES;
}
@end

@interface Navigation : UINavigationController
@property (nonatomic, strong) Swipe *swipe;
@end
@implementation Navigation
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator {
    return self.swipe ? (id)self.swipe : super.transitionCoordinator;
}
@end

static void checkMask(UIView *title, BOOL hidden) {
    if ((title.layer.mask != nil) != hidden)
        NSLog(@"expected hidden=%d: %@, children=%@", hidden, title, title.subviews);
    CHECK((title.layer.mask != nil) == hidden);
    CHECK(title.accessibilityElementsHidden == hidden);
    CHECK(title.userInteractionEnabled != hidden);
}

static void swipe(Navigation *nav, UIView *title, UILabel *label, UIViewController *from, UIViewController *to,
                  BOOL cancel, BOOL finalHidden) {
    Swipe *swipe = [Swipe new];
    swipe.from = from;
    swipe.to = to;
    swipe.isCancelled = cancel;
    nav.swipe = swipe;
    for (UIViewController *endpoint in @[from, to]) {
        label.text = endpoint.navigationItem.title;
        [title layoutSubviews];
        checkMask(title, ![label.text isEqual:@"Home"]);
        if ([endpoint isKindOfClass:Page.class])
            CHECK(endpoint.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
    }
    nav.swipe = nil;
    CHECK(swipe.finish);
    swipe.finish(swipe);
    checkMask(title, finalHidden);
}

static void artistBarTransitions(void) {
    UIViewController *search = [UIViewController new];
    Navigation *nav = [[Navigation alloc] initWithRootViewController:search];
    nav.traitOverrides.displayScale = 2;
    UIViewController *album = [UIViewController new];
    album.navigationItem.leftItemsSupplementBackButton = YES;
    album.navigationItem.leftBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSearch target:nil action:nil],
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle"]
                                         style:UIBarButtonItemStylePlain target:nil action:nil]
    ];
    Page *artist = [Page new];
    artist.replacement = [[Item alloc] initWithTitle:@"Artist"];
    [nav setViewControllers:@[search, album, artist] animated:NO];
    Swipe *push = [Swipe new];
    push.from = album;
    push.to = artist;
    nav.swipe = push;
    SGRClearPageNavigationBar(artist.view);
    CHECK(!artist.navigationItem.standardAppearance);
    nav.swipe = nil;
    CHECK(push.finish);
    push.finish(push);
    CHECK(artist.navigationItem.standardAppearance);
    SGRClearPageNavigationBar(album.view);
    CHECK(!album.navigationItem.standardAppearance);

    [nav setViewControllers:@[search, artist] animated:NO];
    UINavigationBarAppearance *opaque = [UINavigationBarAppearance new];
    opaque.backgroundColor = UIColor.blackColor;
    for (NSNumber *cancel in @[@YES, @NO]) {
        artist.navigationItem.standardAppearance = opaque;
        Swipe *pop = [Swipe new];
        pop.from = artist;
        pop.to = search;
        pop.isCancelled = cancel.boolValue;
        nav.swipe = pop;
        SGRClearPageNavigationBar(artist.view);
        CHECK([artist.navigationItem.standardAppearance.backgroundColor isEqual:UIColor.blackColor]);
        nav.swipe = nil;
        if (!pop.isCancelled) [nav popViewControllerAnimated:NO];
        CHECK(pop.finish);
        pop.finish(pop);
        CHECK([artist.navigationItem.standardAppearance.backgroundColor isEqual:UIColor.blackColor] == !pop.isCancelled);
    }
    puts("PASS glass bar appearance ownership during Album to Artist and cancelled/completed Artist to Search");
}

static void toggle(BOOL show) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:@{SGRKeyPageTitleWhenScrolled: @(show)} forName:NSArgumentDomain];
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    while (!drained) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:NSDate.distantFuture];
}

static void compactSwipes(Navigation *nav, UIView *title) {
    modern = YES;
    pinned = YES;
    Swipe *refused = [Swipe new];
    refused.refuses = YES;
    nav.swipe = refused;
    [title layoutSubviews];
    checkMask(title, YES);
    pinned = NO;
    [title layoutSubviews];
    [title layoutSubviews];
    CHECK(refused.registrations == 1 && !refused.finish);
    checkMask(title, NO);

    Swipe *old = [Swipe new], *cancelled = [Swipe new];
    nav.swipe = old;
    [title layoutSubviews];
    CHECK(old.finish);
    pinned = YES;
    nav.swipe = cancelled;
    [title layoutSubviews];
    CHECK(cancelled.finish);
    old.finish(old);
    [title layoutSubviews];
    CHECK(cancelled.registrations == 1);
    cancelled.isCancelled = YES;
    nav.swipe = nil;
    cancelled.finish(cancelled);
    [title layoutSubviews];
    checkMask(title, YES);

    Swipe *pop = [Swipe new];
    nav.swipe = pop;
    [title layoutSubviews];
    CHECK(pop.finish);
    nav.swipe = nil;
    pinned = NO;
    [nav popViewControllerAnimated:NO];
    pop.finish(pop);
    [title layoutSubviews];
    checkMask(title, NO);

    Swipe *late = [Swipe new];
    __weak UIView *released;
    @autoreleasepool {
        UIView *temporary = [NSClassFromString(@"_UINavigationBarTitleControl") new];
        released = temporary;
        nav.swipe = late;
        [nav.view addSubview:temporary];
        [temporary layoutSubviews];
        CHECK(late.finish);
        [temporary removeFromSuperview];
        nav.swipe = nil;
    }
    CHECK(!released);
    late.finish(late);
    puts("PASS compact refusal, overlapping completion, cancellation, pop and released title");
}

int main(void) {
    @autoreleasepool {
        UIViewController *home = [UIViewController new];
        home.title = @"Home";
        home.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
        Navigation *nav = [[Navigation alloc] initWithRootViewController:home];
        nav.navigationBar.prefersLargeTitles = YES;
        nav.traitOverrides.displayScale = 2;
        [nav.view layoutIfNeeded];
        UIView *large = [NSClassFromString(@"_UINavigationBarLargeTitleView") new];
        UIView *small = [NSClassFromString(@"_UINavigationBarTitleControl") new];
        CHECK(large && small);
        UILabel *label = [UILabel new];
        [large insertSubview:label atIndex:0];
        for (UIView *title in @[large, small]) {
            title.userInteractionEnabled = YES;
            [nav.view addSubview:title];
            [title didMoveToWindow];
            checkMask(title, NO);
        }
        Placeholder *placeholder = [Placeholder new];
        [home.view addSubview:placeholder];
        [large layoutSubviews];
        CHECK(placeholder.inspected);
        placeholder.inspected = NO;
        [large layoutSubviews];
        CHECK(!placeholder.inspected);
        UIView *detail = [_TtC18Profile_CommonImpl11ProfileView new];
        [placeholder addSubview:detail];
        [small layoutSubviews];
        checkMask(small, NO);
        [large layoutSubviews];
        checkMask(large, YES);
        [detail removeFromSuperview];
        [large layoutSubviews];
        checkMask(large, NO);
        [placeholder removeFromSuperview];
        home.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
        Page *album = [Page new];
        album.restorationIdentifier = @"spotify:album:fixture";
        album.view.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
        Page *artist = [Page new];
        artist.view = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
        artist.view.accessibilityIdentifier = @"creator-page";
        Page *profile = [Page new];
        [profile.view addSubview:[_TtC18Profile_CommonImpl11ProfileView new]];
        for (UIViewController *page in @[album, [FTPViewController new], [CollectionArtistViewController new], artist, profile]) {
            page.title = NSStringFromClass(page.class);
            page.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
            [nav pushViewController:page animated:NO];
            [page loadViewIfNeeded];
            [page viewWillAppear:NO];
            if (page == artist) {
                [artist.view layoutIfNeeded];
                UINavigationItem *loading = artist.navigationItem;
                CHECK(loading.standardAppearance && loading.scrollEdgeAppearance && !loading.hidesBackButton);
                UIColor *fill = loading.scrollEdgeAppearance.backgroundColor;
                CHECK(!loading.scrollEdgeAppearance.backgroundEffect && (!fill || CGColorGetAlpha(fill.CGColor) == 0));
                UINavigationBarAppearance *initial = loading.standardAppearance;
                [artist.view setNeedsLayout];
                [artist.view layoutIfNeeded];
                CHECK(loading.standardAppearance == initial);
                puts("PASS artist uses stable transparent navigation before the image header arrives");
            }
            CHECK(page.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
            [large layoutSubviews];
            checkMask(large, YES);
            page.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAutomatic;
            [large layoutSubviews];
            CHECK(page.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
            [nav popViewControllerAnimated:NO];
            [large layoutSubviews];
            checkMask(large, NO);
            CHECK(nav.navigationBar.prefersLargeTitles && home.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeAlways);
        }
        puts("PASS album, playlist, collection artist, artist, profile and Home");
        [nav pushViewController:album animated:NO];
        Item *item = [[Item alloc] initWithTitle:@"Album"];
        album.replacement = item;
        [large layoutSubviews];
        CHECK(album.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
        SGRClearPageNavigationBar(album.view);
        CHECK(item.standardAppearance);
        item.writes = 0;
        album.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
        SGRClearPageNavigationBar(album.view);
        CHECK(album.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
        CHECK(!item.writes);
        UINavigationBarAppearance *opaque = [UINavigationBarAppearance new];
        [opaque configureWithOpaqueBackground];
        opaque.backgroundColor = UIColor.blackColor;
        item.scrollEdgeAppearance = opaque;
        SGRClearPageNavigationBar(album.view);
        CHECK(item.writes && ![item.scrollEdgeAppearance.backgroundColor isEqual:UIColor.blackColor]);
        puts("PASS replacement item, mode reset and appearance idempotency");
        artistBarTransitions();
        artist.title = @"Artist";
        swipe(nav, large, label, home, album, NO, YES);
        swipe(nav, large, label, album, artist, NO, YES);
        swipe(nav, large, label, album, home, YES, YES);
        swipe(nav, large, label, album, home, NO, NO);
        item.title = @"Home";
        swipe(nav, large, label, home, album, NO, YES);
        swipe(nav, large, label, album, home, YES, YES);
        swipe(nav, large, label, album, home, NO, NO);
        item.title = @"Album";
        puts("PASS matching-name Home title during completed and cancelled mixed swipes");
        UIViewController *settings = [UIViewController new];
        settings.title = @"Settings";
        CHECK(settings.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeAutomatic);
        item.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAutomatic;
        [large layoutSubviews];
        [nav pushViewController:settings animated:NO];
        [settings loadViewIfNeeded];
        [settings viewWillAppear:NO];
        [large layoutSubviews];
        CHECK(settings.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeAlways);
        checkMask(large, NO);
        [nav popViewControllerAnimated:NO];
        [large layoutSubviews];
        CHECK(settings.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeAutomatic);
        CHECK(item.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
        checkMask(large, YES);
        settings.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
        [nav pushViewController:settings animated:NO];
        [settings viewWillAppear:NO];
        CHECK(settings.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever);
        [nav popViewControllerAnimated:NO];
        puts("PASS Automatic inherits Home across detail, resets on pop and respects explicit Never");
        settings.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
        [nav pushViewController:settings animated:NO];
        [large layoutSubviews];
        checkMask(large, NO);
        CHECK(settings.navigationItem.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeAlways);
        [nav popViewControllerAnimated:NO];
        [large layoutSubviews];
        checkMask(large, YES);
        puts("PASS mixed and detail transitions, interactive completion and cancellation");
        for (NSNumber *available in @[@YES, @NO]) {
            modern = available.boolValue;
            toggle(NO);
            checkMask(small, YES);
            toggle(YES);
            checkMask(small, NO);
            pinned = YES;
            [small layoutSubviews];
            checkMask(small, modern);
            pinned = NO;
            [small layoutSubviews];
            checkMask(large, YES);
        }
        puts("PASS compact title preference and pinned ownership on modern and legacy paths");
        compactSwipes(nav, small);
    }
    return 0;
}
