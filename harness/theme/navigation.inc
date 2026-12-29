#import "Shared/AppBackground/SGAppBackground.h"

id FixturePaint(UIView *view);

static int textWrites, buttonWrites, fillWrites, steps;

@interface _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController : UIViewController @end
@implementation _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController @end
@interface SPTEncoreLabel : UILabel @end
@implementation SPTEncoreLabel @end

static int wrapperIdentifiers, wrapperScans;
@interface PageWrapper : UIView @end
@implementation PageWrapper
- (UIView *)superview { steps++; return super.superview; }
- (NSString *)accessibilityIdentifier { wrapperIdentifiers++; return super.accessibilityIdentifier; }
- (NSArray<UIView *> *)subviews { wrapperScans++; return super.subviews; }
@end

@interface RowLabel : SPTEncoreLabel @end
@implementation RowLabel
- (void)setTextColor:(UIColor *)color { textWrites++; [super setTextColor:color]; }
- (void)setAttributedText:(NSAttributedString *)text { textWrites++; [super setAttributedText:text]; }
@end

@interface RowAction : UIButton @end
@implementation RowAction
- (void)setConfiguration:(UIButtonConfiguration *)config { buttonWrites++; [super setConfiguration:config]; }
- (void)setTitleColor:(UIColor *)color forState:(UIControlState)state {
    buttonWrites++;
    [super setTitleColor:color forState:state];
}
@end

@interface RowLayer : CALayer @end
@implementation RowLayer
- (void)setBackgroundColor:(CGColorRef)color { fillWrites++; [super setBackgroundColor:color]; }
@end
@interface RowCell : UICollectionViewCell @end
@implementation RowCell
+ (Class)layerClass { return RowLayer.class; }
@end

static UIView *populatePage(UIViewController *owner, UIView *root) {
    owner.view = root;
    root.frame = CGRectMake(0, 0, 390, 844);
    root.traitOverrides.displayScale = 1;
    root.backgroundColor = UIColor.blackColor;
    UIView *parent = root;
    for (int depth = 0; depth < 24; depth++) {
        UIView *wrapper = [[PageWrapper alloc] initWithFrame:root.bounds];
        [parent addSubview:wrapper];
        parent = wrapper;
    }
    UIImage *image = [UIImage systemImageNamed:@"music.note"];
    for (int i = 0; i < 100; i++) {
        RowCell *cell = [[RowCell alloc] initWithFrame:CGRectMake(0, i * 64, 390, 64)];
        cell.backgroundColor = UIColor.blackColor;
        UILabel *title = [RowLabel new], *subtitle = [RowLabel new];
        title.textColor = UIColor.whiteColor;
        title.text = @"Song";
        subtitle.attributedText = colored(@"Artist · Album", UIColor.lightGrayColor);
        UIButton *button = [RowAction new];
        if (i % 2) {
            UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
            config.attributedTitle = colored(@"Play", UIColor.whiteColor);
            button.configuration = config;
        } else {
            [button setTitle:@"More" forState:UIControlStateNormal];
            [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        }
        [cell.contentView addSubview:title];
        [cell.contentView addSubview:subtitle];
        [cell.contentView addSubview:button];
        [cell.contentView addSubview:[[UIImageView alloc] initWithImage:image]];
        [parent addSubview:cell];
    }
    return parent;
}

static int measure(const char *mode, const char *action, int count, void (^operation)(void)) {
    textWrites = buttonWrites = fillWrites = steps = 0;
    CFTimeInterval start = CACurrentMediaTime();
    uint64_t cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID);
    for (int i = 0; i < count; i++) @autoreleasepool { operation(); }
    double elapsed = (clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu) / 1e6;
    printf("navigation %s %s x%d %.3f ms CPU, %.2f ms wall, text/button/fill %d/%d/%d, wrapper steps %d\n",
           mode, action, count, elapsed, (CACurrentMediaTime() - start) * 1000, textWrites, buttonWrites, fillWrites, steps);
    return textWrites + buttonWrites + fillWrites;
}

static int navigate(UIWindow *window, const char *mode) {
    UIViewController *home = [_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController new], *library = [UIViewController new];
    UIViewController *detail = [_TtC33Navigation_PageAPIIntegrationImpl35IdentifiedPageHostingViewController new];
    UIView *rows = populatePage(home, [UIView new]);
    home.view.accessibilityIdentifier = @"HomePageView";
    UICollectionView *feed = [[UICollectionView alloc] initWithFrame:home.view.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    [home.view addSubview:feed];
    UIView *libraryRows = populatePage(library, [_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView new]);
    UICollectionViewCell *item = [[_TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer alloc]
        initWithFrame:CGRectMake(0, 0, 390, 64)];
    [libraryRows addSubview:item];
    populatePage(detail, [_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView new]);
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:home];
    nav.navigationBarHidden = YES;
    nav.view.frame = CGRectMake(0,0,390,844);
    [window addSubview:nav.view];
    [nav.view layoutIfNeeded];
    void (^swap)(void) = ^{
        [nav.view removeFromSuperview];
        [window addSubview:library.view];
        [library.view layoutIfNeeded];
        [library.view removeFromSuperview];
        [window addSubview:nav.view];
    };
    void (^pushPop)(void) = ^{
        [nav pushViewController:detail animated:NO];
        [nav.view layoutIfNeeded];
        HARNESS_CHECK(detail.view.window && !home.view.window);
        [nav popViewControllerAnimated:NO];
        [nav.view layoutIfNeeded];
        HARNESS_CHECK(home.view.window && !detail.view.window);
    };
    measure(mode, "first swap", 1, swap);
    measure(mode, "first push/pop", 1, pushPop);
    UICollectionViewCell *row = (id)rows.subviews.firstObject;
    UILabel *title = (id)row.contentView.subviews.firstObject;
    UILabel *subtitle = (id)row.contentView.subviews[1];
    NSInteger expectedTitle = SGRThemeEnabled() && !lookLaunch() ? 0xFFF1FE : 0xFFFFFF;
    if (lookLaunch()) {
        HARNESS_CHECK(SGFirstView(home.view, ^BOOL(UIView *v) { return SGClassIs(v.class, @"SGRLookBackdrop"); }));
        HARNESS_CHECK(SGFirstView(library.view, ^BOOL(UIView *v) { return SGClassIs(v.class, @"SGRLookBackdrop"); }));
        HARNESS_CHECK(runColor(subtitle.attributedText, 0) == 0xF0F9FF);
    }
    HARNESS_CHECK(rgb(title.textColor) == expectedTitle);
    HARNESS_CHECK((row.layer.backgroundColor == NULL) == (SGBackgroundEffectiveMode() == SGBackgroundSolid));
    int writes = measure(mode, "tabs", 3, swap);
    writes += measure(mode, "push/pop", 3, pushPop);
    measure(mode, "offset", 100, ^{ feed.contentOffset = CGPointMake(0, feed.contentOffset.y + 1); });
    measure(mode, "library", 100, ^{ [item setNeedsLayout]; [item layoutIfNeeded]; });
    writes += measure(mode, "cell", 100, ^{
        UIView *cell = rows.subviews.firstObject;
        [cell removeFromSuperview];
        [rows addSubview:cell];
    });
    HARNESS_CHECK(rgb(title.textColor) == expectedTitle);
    if (lookLaunch()) HARNESS_CHECK(runColor(subtitle.attributedText, 0) == 0xF0F9FF);
    HARNESS_CHECK((row.layer.backgroundColor == NULL) == (SGBackgroundEffectiveMode() == SGBackgroundSolid));
    [nav pushViewController:detail animated:NO];
    [nav.view layoutIfNeeded];
    measure(mode, "status", 20, ^{ (void)detail.preferredStatusBarStyle; });
    measure(mode, "accent", 20, ^{ SGRAccentRefreshContext(); });
    [nav.view removeFromSuperview];
    return writes;
}

static void checkPaintLifetime(UIWindow *window) {
    __weak UIView *pageRef;
    __weak UIView *cellRef;
    __weak id pagePaint, cellPaint, fill;
    @autoreleasepool {
        UIView *page = [[UIView alloc] initWithFrame:window.bounds];
        page.accessibilityIdentifier = @"HomePageView";
        UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 390, 64)];
        [page addSubview:cell];
        [window addSubview:page];
        CGColorRef color = CGColorCreateGenericGray(0.005, 0.973);
        cell.layer.backgroundColor = color;
        HARNESS_CHECK(!cell.layer.backgroundColor && SGBackgroundUnderlyingFill(cell) == color);
        fill = (__bridge id)SGBackgroundUnderlyingFill(cell);
        CGColorRelease(color);
        pageRef = page;
        cellRef = cell;
        pagePaint = FixturePaint(page);
        cellPaint = FixturePaint(cell);
        [page removeFromSuperview];
        HARNESS_CHECK(pagePaint && cellPaint && fill);
    }
    HARNESS_CHECK(!pageRef && !cellRef);
    if (pagePaint || cellPaint || fill)
        HARNESS_FAIL(@"detached values survived: page paint=%d cell paint=%d fill=%d", !!pagePaint, !!cellPaint, !!fill);
}

static int detailReturnScans(UIWindow *window, Class pageClass) {
    _TtC33Navigation_PageAPIIntegrationImpl35IdentifiedPageHostingViewController *host =
        [_TtC33Navigation_PageAPIIntegrationImpl35IdentifiedPageHostingViewController new];
    host.URI = [NSURL URLWithString:@"spotify:album:0000000000000000000001"];
    host.view.frame = window.bounds;
    host.view.traitOverrides.displayScale = 1;
    UIView *page = [[pageClass alloc] initWithFrame:host.view.bounds];
    [host.view addSubview:page];
    UIView *parent = page;
    for (NSUInteger i = 0; i < 24; i++) {
        PageWrapper *wrapper = [[PageWrapper alloc] initWithFrame:page.bounds];
        [parent addSubview:wrapper];
        parent = wrapper;
    }
    wrapperIdentifiers = 0;
    for (NSUInteger i = 0; i < 100; i++) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, i * 64, 390, 64)];
        [parent addSubview:row];
        row.layer.backgroundColor = UIColor.blackColor.CGColor;
    }
    HARNESS_CHECK(!wrapperIdentifiers);
    [window addSubview:host.view];
    HARNESS_CHECK(!parent.subviews.firstObject.layer.backgroundColor);
    [host.view removeFromSuperview];
    wrapperScans = 0;
    [window addSubview:host.view];
    int scans = wrapperScans;
    HARNESS_CHECK(!parent.subviews.firstObject.layer.backgroundColor);
    [host.view removeFromSuperview];
    return scans;
}

static void checkNavigation(UIWindow *window) {
    HARNESS_CHECK((SGRLookNow() != nil) == lookLaunch());
    int writes = navigate(window, lookLaunch() ? "look" : "default");
    SGSetInt(SGKeyAppBackgroundRGB, 0x123D96);
    SGBackgroundSelect(SGBackgroundSolid);
    if (!lookLaunch()) {
        int plain = detailReturnScans(window, UIView.class);
        int nested = detailReturnScans(window, _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView.class);
        printf("navigation background: 100 rows, 24 wrappers: 0 detached identifier reads, return scans plain %d, nested %d\n", plain, nested);
        HARNESS_CHECK(nested == plain);
        writes += navigate(window, "background");
    }
    __weak UIView *released;
    @autoreleasepool {
        UIView *page = [[UIView alloc] initWithFrame:window.bounds];
        page.accessibilityIdentifier = @"HomePageView";
        UIView *sheet = [[UIView alloc] initWithFrame:page.bounds];
        sheet.accessibilityIdentifier = @"sheet-view";
        UIView *surface = [[UIView alloc] initWithFrame:page.bounds];
        surface.backgroundColor = UIColor.blackColor;
        [page addSubview:surface];
        [window addSubview:page];
        HARNESS_CHECK(!surface.layer.backgroundColor);
        released = page.subviews.firstObject;
        [page removeFromSuperview];
        [sheet addSubview:surface];
        [window addSubview:sheet];
        HARNESS_CHECK(surface.layer.backgroundColor);
        [sheet removeFromSuperview];
    }
    HARNESS_CHECK(!released);
    NSString *key = SGRThemeDuplicate(@"dark", @"Blue");
    HARNESS_CHECK(SGRThemeSetColor(key, nil, @"canvas", @0x123D96));
    HARNESS_CHECK(SGRThemeSetColor(key, nil, @"accent", @0xFF4488));
    HARNESS_CHECK(SGRThemeSetColor(key, nil, @"primary", @0xFFF1FE));
    writes += navigate(window, lookLaunch() ? "look+both" : "both");
    checkPaintLifetime(window);
    SGBackgroundSelect(SGBackgroundDefault);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyAppBackgroundRGB];
    if (!lookLaunch()) writes += navigate(window, "theme");
    HARNESS_CHECK(!writes);
    UIView *home = [UIView new], *library = [_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView new];
    home.accessibilityIdentifier = @"HomePageView";
    UICollectionViewCell *cell = [UICollectionViewCell new];
    UILabel *label = [UILabel new];
    label.attributedText = colored(@"Before", UIColor.whiteColor);
    [cell.contentView addSubview:label];
    [home addSubview:cell];
    [window addSubview:home];
    [home removeFromSuperview];
    HARNESS_CHECK(SGRThemeSetColor(key, @"home", @"primary", @0xFFEEDD));
    [window addSubview:home];
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0xFFEEDD);
    [home removeFromSuperview];
    [cell removeFromSuperview];
    SGRThemeStyle(home, nil, nil);
    home.accessibilityIdentifier = @"SearchUIContainerViewController";
    [window addSubview:home];
    [home addSubview:cell];
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0xFFF1FE);
    [home removeFromSuperview];
    [cell prepareForReuse];
    label.attributedText = colored(@"After", UIColor.whiteColor);
    UILabel *plain = [UILabel new];
    plain.text = @"Plain";
    plain.textColor = UIColor.whiteColor;
    [cell.contentView addSubview:plain];
    [library addSubview:cell];
    [window addSubview:library];
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0xFFF1FE);
    HARNESS_CHECK(rgb(plain.textColor) == 0xFFF1FE);
    library.frame = window.bounds;
    library.traitOverrides.displayScale = 1;
    [library layoutIfNeeded];
    if (lookLaunch()) HARNESS_CHECK(SGFirstView(library, ^BOOL(UIView *v) { return SGClassIs(v.class, @"SGRLookBackdrop"); }));
    void (^checkArtwork)(UIView *, NSInteger) = ^(UIView *page, NSInteger surface) {
        [page removeFromSuperview];
        UIImageView *art = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
        [art addSubview:cell];
        [page addSubview:art];
        [window addSubview:page];
        HARNESS_CHECK(runColor(label.attributedText, 0) == 0xFFFFFF);
        HARNESS_CHECK(rgb(plain.textColor) == 0xFFFFFF);
        [cell removeFromSuperview];
        [page addSubview:cell];
        HARNESS_CHECK(runColor(label.attributedText, 0) == surface);
        HARNESS_CHECK(rgb(plain.textColor) == surface);
    };
    NSInteger custom = rgb(plain.textColor);
    HARNESS_CHECK(custom != 0xFFFFFF && runColor(label.attributedText, 0) == custom);
    checkArtwork(library, custom);
    [library removeFromSuperview];
    HARNESS_CHECK(SGRThemeSelect(@"light"));
    [window addSubview:library];
    [library layoutIfNeeded];
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0x15171A);
    plain.textColor = UIColor.whiteColor;
    label.attributedText = colored(@"Updated", UIColor.whiteColor);
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0x15171A);
    HARNESS_CHECK(rgb(plain.textColor) == 0x15171A);
    checkArtwork(library, 0x15171A);
    [library removeFromSuperview];
    HARNESS_CHECK(SGRThemeSelect(@"dark"));
    [window addSubview:library];
    NSInteger stock = lookLaunch() ? 0x08233F : 0xFFFFFF;
    HARNESS_CHECK([label.attributedText.string isEqual:@"Updated"] && runColor(label.attributedText, 0) == stock);
    HARNESS_CHECK(rgb(plain.textColor) == stock);
    HARNESS_CHECK(SGRThemeSelect(@"light"));
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0x15171A);
    HARNESS_CHECK(rgb(plain.textColor) == 0x15171A);
    checkArtwork(library, 0x15171A);
    [library removeFromSuperview];
    UIViewController *feed = [_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController new];
    feed.view.frame = window.bounds;
    feed.view.traitOverrides.displayScale = 1;
    feed.view.accessibilityIdentifier = @"HomePageView";
    [feed.view addSubview:cell];
    [window addSubview:feed.view];
    [feed.view layoutIfNeeded];
    if (lookLaunch()) HARNESS_CHECK(SGFirstView(feed.view, ^BOOL(UIView *v) { return SGClassIs(v.class, @"SGRLookBackdrop"); }));
    HARNESS_CHECK(runColor(label.attributedText, 0) == 0x15171A);
    HARNESS_CHECK(rgb(plain.textColor) == 0x15171A);
    checkArtwork(feed.view, 0x15171A);
    [feed.view removeFromSuperview];
    HARNESS_CHECK(SGRThemeDelete(key));
}

static void checkLookAccent(UIView *home, UIView *library) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGRKeyAccent];
    [defaults setInteger:0x330000 forKey:SGRKeyAccent];
    SGRAccentPreferencesChanged();
    UILabel *playing = [UILabel new];
    [library addSubview:playing];
    playing.textColor = UIColor.orangeColor;
    UIView *tile = [UIView new];
    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    UIProgressView *progress = [UIProgressView new];
    [tile addSubview:progress];
    [home addSubview:tile];
    HARNESS_CHECK(rgb(playing.textColor) == 0x330000);
    [defaults setInteger:0x000033 forKey:SGRKeyAccent];
    SGRAccentPreferencesChanged();
    HARNESS_CHECK(rgb(playing.textColor) == 0x000033 && rgb(progress.progressTintColor) == 0x000033);
    [tile removeFromSuperview];
    [playing removeFromSuperview];
    [defaults setObject:saved forKey:SGRKeyAccent];
    SGRAccentPreferencesChanged();
}

static void startNavigation(UIWindow *window) {
    void (^run)(void) = ^{
        checkNavigation(window);
        puts("theme: retained pages and cell reuse passed");
        exit(0);
    };
    if (!lookLaunch()) {
        run();
        return;
    }
    // Process CPU includes the background texture renderer, so wait for both pictures before timing.
    UIViewController *home = [_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController new];
    home.view.accessibilityIdentifier = @"HomePageView";
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:home];
    nav.navigationBarHidden = YES;
    nav.view.frame = CGRectMake(0,0,390,844);
    [window addSubview:nav.view];
    [nav.view layoutIfNeeded];
    UIView *library = [[_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView alloc] initWithFrame:CGRectMake(0,0,390,844)];
    [window addSubview:library];
    [library layoutIfNeeded];
    HarnessWhen(@"Home and Library look pictures", ^BOOL {
        for (UIView *page in @[home.view, library]) {
            UIView *backdrop = SGFirstView(page, ^BOOL(UIView *v) { return SGClassIs(v.class, @"SGRLookBackdrop"); });
            if (![(UIImageView *)backdrop.subviews.firstObject image]) return NO;
        }
        return YES;
    }, ^{
        checkLookAccent(home.view, library);
        [nav.view removeFromSuperview];
        [library removeFromSuperview];
        run();
    });
}
