// The selected button is drawn under UIKit's selection bubble. The other
// buttons draw in the ordinary content view. Read their actual image views.
static NSArray<NSNumber *> *launchGlyphs(UITabBar *bar) {
    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    SGForEachView(bar, ^(UIView *v) {
        if (![v isKindOfClass:UIControl.class] || v == bar) return;
        BOOL lit = NO;
        for (UIView *up = v.superview; up && up != bar; up = up.superview) {
            if ([NSStringFromClass(up.class) containsString:@"SelectedContent"]) lit = YES;
        }
        if (lit == ((UIControl *)v).selected) [buttons addObject:v];
    });
    [buttons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(SGFrameIn(a, bar).origin.x) compare:@(SGFrameIn(b, bar).origin.x)];
    }];
    NSMutableArray *images = [NSMutableArray array];
    for (UIView *button in buttons) {
        __block BOOL found = NO;
        SGForEachView(button, ^(UIView *v) {
            if (![v isKindOfClass:UIImageView.class] || !((UIImageView *)v).image || CGRectIsEmpty(v.bounds)) return;
            for (UIView *up = v; up; up = up.superview) if (up.hidden || up.alpha < .01) return;
            if (v.window) found = YES;
        });
        [images addObject:@(found)];
    }
    return images;
}

static UIStackView *makeLaunchRow(UIViewController *owner) {
    CGRect frame = CGRectMake(0, 420, owner.view.bounds.size.width, 80);
    UIView *stock = [[_TtC23NavigationUI_TabBarImpl10TabBarView alloc] initWithFrame:frame];
    [owner.view addSubview:stock];
    UIStackView *row = [[UIStackView alloc] initWithFrame:stock.bounds];
    row.distribution = UIStackViewDistributionFillEqually;
    [stock addSubview:row];
    NSArray *stockTitles = @[@"Home", @"Search", @"Your Library", @"Create"];
    for (NSUInteger i = 0; i < stockTitles.count; i++) {
        UIImageView *icon = [UIImageView new];
        if (i == 2) icon.image = [UIImage systemImageNamed:@"books.vertical"];
        UIView *source = tab(_TtC23NavigationUI_TabBarImpl21TabBarItemElementView.class, stockTitles[i], icon, i == 0);
        source.frame = CGRectMake(i * 80, 0, 80, 49);
        [row addArrangedSubview:source];
    }
    return row;
}

extern void SGHarnessKoreanSearch(UIView *stock, UIView *source);
extern void SGHarnessOrganizerHold(UITabBar *bar, NSUInteger customIndex, NSUInteger homeIndex);
extern void SGHarnessToggleEditorRow(UITableView *table, NSIndexPath *path);

static NSIndexPath *editableTab(UITableView *table, NSString *title) {
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
            if (![table.dataSource tableView:table canMoveRowAtIndexPath:path]) continue;
            UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
            if ([cell.accessibilityLabel isEqual:title]) return path;
        }
    }
    return nil;
}

static void runStockObservation(UIWindow *window) {
    UIView *swiftBar = [[HarnessStockBar alloc] initWithFrame:CGRectMake(0, 0, 320, 49)];
    UIStackView *swiftRow = [[UIStackView alloc] initWithFrame:swiftBar.bounds];
    [swiftBar addSubview:swiftRow];
    for (NSString *name in @[@"Start", @"Lookup"])
        [swiftRow addArrangedSubview:item(_TtC23NavigationUI_TabBarImpl21TabBarItemElementView.class, name, @"circle", NO)];
    SGRComposeTabBar(swiftBar, [NSMapTable strongToStrongObjectsMapTable]);
    HARNESS_CHECK([SGBarTabID(swiftRow.arrangedSubviews[1]) isEqual:@"tab:search"]);
    HARNESS_CHECK([SGRNavbarStockURIs()[@"Start"] isEqual:@"spotify:home"]);
    SGSetEnabled(SGRKeyNavbar, YES);
    SGSetEnabled(SGRKeyNavbarHideLabels, NO);
    NSArray *mixed = @[@{@"id":@"Home"}, @{@"id":@"Bad", @"icon":@5}, @{@"id":@"Bad", @"uri":@{}},
                       @{@"id":@"Bad", @"hidden":@[]}, @{@"id":@7}, @{@"title":@"No ID"}];
    SGRSetNavbarLayout(mixed);
    SGRSetNavbarSplit(mixed);
    HARNESS_CHECK([SGRNavbarLayout() isEqual:@[@{@"id":@"Home"}]]);
    HARNESS_CHECK([SGRNavbarSplit() isEqual:@[@{@"id":@"Home"}]]);
    SGRSetNavbarLayout(@[@{@"id":@"Home", @"hidden":@YES}, @{@"id":@"Search", @"title":@"Lookup"}]);
    SGRSetNavbarSplit(@[]);
    UIViewController *owner = [UIViewController new];
    window.rootViewController = owner;
    [window makeKeyAndVisible];
    UIStackView *row = makeLaunchRow(owner);
    UIView *home = row.arrangedSubviews[0], *search = row.arrangedSubviews[1];
    UILabel *raw = (id)search.subviews.lastObject;
    [home layoutSubviews];
    UITabBar *live = (id)viewsNamed(row.superview, @"SGRSystemTabBar").firstObject;
    HARNESS_CHECK([live.items.firstObject.title isEqual:@"Lookup"]);
    raw.text = @"검색하기";
    SGRSetNavbarStockURIs(@{@"검색하기":@"spotify:collection"});
    [home layoutSubviews];
    HARNESS_CHECK([live.items.firstObject.title isEqual:@"검색하기"]);
    [[_TtC28NavigationUI_TabBarItemsImpl29TabBarItemsNavigationListImpl new] items];
    HARNESS_CHECK([SGRNavbarStockURIs() isEqual:@{@"검색하기":@"spotify:find"}]);
    [home layoutSubviews];
    HARNESS_CHECK([live.items.firstObject.title isEqual:@"Lookup"]);
    checkStockDiscovery(search);
    NSArray *stock = @[@"Home", @"검색하기", @"Your Library", @"Create"];
    HARNESS_CHECK([SGRNavbarStock() isEqual:stock]);
    raw.text = nil;
    [row.arrangedSubviews.lastObject removeFromSuperview];
    [row.arrangedSubviews.lastObject removeFromSuperview];
    [home layoutSubviews];
    UITableViewController *page = (id)SGRNavbarSettingsPage();
    [owner addChildViewController:page];
    [page beginAppearanceTransition:YES animated:NO];
    page.view.frame = owner.view.bounds;
    [owner.view addSubview:page.view];
    [page endAppearanceTransition];
    [page didMoveToParentViewController:owner];
    UITabBar *preview = systemBarIn(page.tableView.tableHeaderView);
    HARNESS_CHECK([SGRNavbarStock() isEqual:stock] && !editableTab(page.tableView, @"검색"));
    HARNESS_CHECK([live.items.firstObject.title isEqual:@"Lookup"] && [preview.items.firstObject.title isEqual:@"Lookup"]);
    UITableView *table = page.tableView;
    SGHarnessToggleEditorRow(table, editableTab(table, @"Lookup"));
    [home layoutSubviews];
    HARNESS_CHECK([SGRNavbarLayout().lastObject[@"hidden"] boolValue] && [SGRNavbarLayout().lastObject[@"id"] isEqual:@"검색하기"]);
    BOOL fallback = NO;
    NSArray *slots = SGRCurrentNavbarStock(YES);
    SGRVisibleNavbarGroups(SGRReadNavbarGroups(NSUserDefaults.standardUserDefaults, slots), slots, YES, &fallback);
    NSArray *expected = @[@"Home", @"검색"], *liveNames = [live.items valueForKey:@"title"], *previewNames = [preview.items valueForKey:@"title"];
    if (!fallback || ![liveNames isEqual:expected] || ![previewNames isEqual:expected])
        HARNESS_FAIL(@"hidden unlabelled Search: fallback=%d; live=%@; preview=%@", fallback, liveNames, previewNames);
    HARNESS_CHECK([SGRNavbarStock() isEqual:stock]);
    SGHarnessToggleEditorRow(table, editableTab(table, @"Lookup"));
    [home layoutSubviews];
    HARNESS_CHECK(([[live.items valueForKey:@"title"] isEqual:@[@"Lookup"]] && [[preview.items valueForKey:@"title"] isEqual:@[@"Lookup"]]));
    UISwitch *custom = (id)[table.dataSource tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].accessoryView;
    HARNESS_CHECK(custom.isOn);
    custom.on = NO;
    [custom sendActionsForControlEvents:UIControlEventValueChanged];
    [home layoutSubviews];
    if (![live.items[1].title isEqual:@"검색"] || ![preview.items[1].title isEqual:@"검색"])
        HARNESS_FAIL(@"Custom off with no stock label: live %@, preview %@; expected 검색", live.items[1].title, preview.items[1].title);
    HARNESS_CHECK([SGRNavbarStock() isEqual:stock]);
    SGRSetNavbarLayout(@[]);
    raw.text = @"검색하기";
    [home layoutSubviews];
    stock = @[@"Home", @"검색하기"];
    HARNESS_CHECK([SGRNavbarStock() isEqual:stock]);

    UIView *replacement = tab(search.class, nil, [UIImageView new], NO);
    [search removeFromSuperview];
    [row insertArrangedSubview:replacement atIndex:1];
    [home layoutSubviews];
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!live.items[1].title.length && !preview.items[1].title.length && [SGRNavbarStock() isEqual:stock]);
        ((UILabel *)replacement.subviews.lastObject).text = @"검색하기";
        [home layoutSubviews];
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK([preview.items[1].title isEqual:@"검색"] && editableTab(page.tableView, @"검색"));
            NSIndexPath *from = editableTab(page.tableView, @"Home");
            HARNESS_CHECK(from);
            [page tableView:page.tableView willBeginReorderingRowAtIndexPath:from];
            ((UILabel *)replacement.subviews.lastObject).text = @"Browse";
            [home layoutSubviews];
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(editableTab(page.tableView, @"검색") && !editableTab(page.tableView, @"Browse"));
                [page tableView:page.tableView didCancelReorderingRowAtIndexPath:from];
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(!editableTab(page.tableView, @"검색") && editableTab(page.tableView, @"Browse"));
                    HARNESS_CHECK([preview.items[1].title isEqual:@"Browse"] && [live.items[1].title isEqual:@"Browse"]);
                    [page tableView:page.tableView willBeginReorderingRowAtIndexPath:from];
                    ((UILabel *)replacement.subviews.lastObject).text = @"Discover";
                    [home layoutSubviews];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        HARNESS_CHECK(!editableTab(page.tableView, @"Discover"));
                        [page beginAppearanceTransition:NO animated:NO];
                        [page endAppearanceTransition];
                        [page beginAppearanceTransition:YES animated:NO];
                        [page endAppearanceTransition];
                        HARNESS_CHECK(editableTab(page.tableView, @"Discover"));
                        puts("[harness] PASS live titles and editor observation");
                        exit(0);
                    });
                });
            });
        });
    });
}

static void checkCustomSearch(UIStackView *row, UITabBar *main, SPNavigationController *nav, BOOL split) {
    UIView *home = row.arrangedSubviews.firstObject;
    NSDictionary *preset = @{@"id":@"preset", @"uri":@"spotify:search", @"title":@"Discover", @"icon":@"magnifyingglass", @"iconSet":@"symbols"};
    UILabel *raw = (UILabel *)row.arrangedSubviews[1].subviews.lastObject;
    if (!split) {
        raw.text = @"搜索";
        SGRSetNavbarStockURIs(@{});
        SGRSetNavbarLayout(@[@{@"id":@"Home"}, preset, @{@"id":@"搜索", @"title":@"Lookup"}]);
        SGRSetNavbarSplit(@[@{@"id":@"Create"}]);
        [home layoutSubviews];
        SGRSetTabBarMinimized(YES, NO);
        UITabBar *trail = [main valueForKey:@"partner"];
        HARNESS_CHECK(!trail.hidden && [trail.items.firstObject.accessibilityLabel isEqual:@"Create"]);
        SGRSetNavbarSplit(@[]);
        [home layoutSubviews];
        HARNESS_CHECK(!trail.hidden && [trail.items.firstObject.accessibilityLabel isEqual:@"Lookup"]);
        SGRSetNavbarStockURIs(@{@"搜索":@"spotify:collection"});
        [home layoutSubviews];
        HARNESS_CHECK([trail.items.firstObject.accessibilityLabel isEqual:@"Discover"]);
        SGRSetTabBarMinimized(NO, NO);
    }
    SGRSetNavbarLayout(@[@{@"id":@"Home"}, preset, @{@"id":raw.text, @"hidden":@YES}]);
    SGRSetNavbarSplit(split ? @[preset] : @[]);
    SGSetEnabled(SGRKeyNavbarKeyboard, YES);
    [home layoutSubviews];
    UITabBar *bar = split ? [main valueForKey:@"partner"] : main;
    NSUInteger index = split ? 0 : 1;
    HARNESS_CHECK(!bar.hidden && [bar.items[index].title isEqual:@"Discover"] && row.arrangedSubviews[1].hidden);
    if (!split) {
        HARNESS_CHECK(((UITabBar *)[main valueForKey:@"partner"]).hidden);
        SGRSetTabBarMinimized(YES, NO);
        UITabBar *trail = [main valueForKey:@"partner"];
        HARNESS_CHECK(!trail.hidden && trail.items.count == 1 && [trail.items.firstObject.accessibilityLabel isEqual:@"Discover"]);
        selectItem(trail, 0);
        [home layoutSubviews];
        HARNESS_CHECK(main.items.count == 1 && [main.items.firstObject.accessibilityLabel isEqual:@"Home"]);
        HARNESS_CHECK(!main.selectedItem && trail.selectedItem == trail.items.firstObject);
        SGRSetTabBarMinimized(NO, NO);
        HARNESS_CHECK(trail.hidden && main.selectedItem == main.items[1]);
    } else selectItem(bar, index);
    UIViewController *page = nav.topViewController;
    if (split) HARNESS_CHECK(nav.viewControllers.count == 1 && sgHarnessSelections == 0);
    else HARNESS_CHECK([page.title isEqual:@"spotify:search"] && sgHarnessSelections == 1);
    UIButton *field = [[UIButton alloc] initWithFrame:CGRectMake(20, 120, 250, 48)];
    field.accessibilityIdentifier = @"SearchHeaderFind.SearchBar";
    __block NSUInteger openings = 0;
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
        openings++;
        ((UIView *)action.sender).hidden = YES;
    }] forControlEvents:UIControlEventPrimaryActionTriggered];
    [page.view addSubview:field];
    if (split) {
        [nav.view layoutIfNeeded];
        HARNESS_CHECK(field.window && field.window == main.window);
        [[_TtC23NavigationUI_TabBarImpl19TabBarContainerImpl new] setSelectedViewController:page];
    }
    HarnessWhen(@"custom Search activated", ^BOOL { return openings > 0; }, ^{
        field.hidden = NO;
        [home layoutSubviews];
        selectItem(bar, index);
        [home layoutSubviews];
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(openings == 1 && sgHarnessSelections == 1 && nav.topViewController == page);
            [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyNavbarKeyboard];
            puts("[harness] PASS custom Search");
            exit(0);
        });
    });
}

static void checkOrganizer(UIViewController *owner) {
    UIStackView *row = makeLaunchRow(owner);
    UIView *home = row.arrangedSubviews[0], *search = row.arrangedSubviews[1];
    UILabel *raw = (UILabel *)search.subviews.lastObject;
    raw.text = @"검색하기";
    SGRSetNavbarStockURIs(@{@"Home":@"spotify:home", @"검색하기":[NSProcessInfo.processInfo.arguments containsObject:@"find"] ? @"spotify:find" : @"spotify:search"});
    NSDictionary *own = @{@"id":@"custom", @"uri":@"spotify:queue", @"title":@"Start", @"icon":@"house", @"iconSet":@"symbols"};
    NSMutableDictionary *homeEntry = [@{@"id":@"Home", @"title":@"Start"} mutableCopy];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"hold"]) {
        homeEntry[@"icon"] = @"house";
        homeEntry[@"iconSet"] = @"symbols";
    }
    NSDictionary *searchEntry = @{@"id":@"Search", @"title":@"Lookup", @"icon":@"sparkles", @"iconSet":@"symbols"};
    NSArray *original = row.arrangedSubviews;
    NSArray *main = @[own, homeEntry, searchEntry, @{@"id":@"Create"}];
    SGRSetNavbarLayout(main);
    SGRSetNavbarSplit(@[@{@"id":@"Create", @"hidden":@YES}]);
    [home layoutSubviews];
    UITabBar *bar = (id)viewsNamed(row.superview, @"SGRSystemTabBar").firstObject;
    HARNESS_CHECK(([[bar.items valueForKey:@"title"] isEqual:@[@"Start", @"Start", @"Lookup", @"Your Library"]]));
    HARNESS_CHECK(bar.selectedItem == bar.items[1] && [[row.arrangedSubviews subarrayWithRange:NSMakeRange(0, 4)] isEqual:original]);
    HARNESS_CHECK([raw.text isEqual:@"검색하기"]);
    if ([NSProcessInfo.processInfo.arguments containsObject:@"hold"]) {
        HARNESS_CHECK([UIImagePNGRepresentation(bar.items[0].image) isEqual:UIImagePNGRepresentation(bar.items[1].image)]);
        SGHarnessOrganizerHold(bar, 0, 1);
        return;
    }
    if (sgSwiftIcons) {
        UIView *library = row.arrangedSubviews[2];
        ((UILabel *)library.subviews.lastObject).text = @"My shelves";
        SGHarnessGlyphView *glyph = [[NSClassFromString(@"SPTEncoreIconView") alloc] initWithIcon:[SPTEncoreIcon collection]->icon];
        glyph.frame = library.subviews.firstObject.frame;
        [library.subviews.firstObject removeFromSuperview];
        [library addSubview:glyph];
        [library layoutSubviews];
        UITabBarItem *item = bar.items.lastObject;
        HARNESS_CHECK([item.title isEqual:@"My shelves"] && item.image.isSymbolImage);
        HARNESS_CHECK([UIImagePNGRepresentation(item.image) isEqual:UIImagePNGRepresentation([UIImage systemImageNamed:@"books.vertical"])]);
        selectItem(bar, bar.items.count - 1);
        [glyph show:[SPTEncoreIcon collectionActive]->icon];
        [library layoutSubviews];
        HARNESS_CHECK(bar.selectedItem == bar.items.lastObject && bar.selectedItem.selectedImage.isSymbolImage);
        NSData *filled = UIImagePNGRepresentation([UIImage systemImageNamed:@"books.vertical.fill"]);
        HARNESS_CHECK([UIImagePNGRepresentation(bar.selectedItem.selectedImage) isEqual:filled]);
        UIImage *preview = SGRNavbarGlyph(@{SGRNavbarID:@"My shelves"}, YES);
        HARNESS_CHECK([UIImagePNGRepresentation(preview) isEqual:filled]);
        puts("[harness] PASS Swift stock symbol stays filled");
        exit(0);
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"korean"]) {
        SGHarnessKoreanSearch(row.superview, search);
        return;
    }
    UITabBarItem *same = bar.items[1];
    NSData *automatic = UIImagePNGRepresentation(same.image);
    homeEntry[@"icon"] = @"house";
    homeEntry[@"iconSet"] = @"symbols";
    SGRSetNavbarLayout(main);
    [home layoutSubviews];
    HARNESS_CHECK(same == bar.items[1] && same.image.isSymbolImage && same.selectedImage.isSymbolImage);
    HARNESS_CHECK([UIImagePNGRepresentation(same.image) isEqual:UIImagePNGRepresentation([UIImage systemImageNamed:@"house"])]);
    HARNESS_CHECK([UIImagePNGRepresentation(same.selectedImage) isEqual:UIImagePNGRepresentation([UIImage systemImageNamed:@"house.fill"])]);
    homeEntry[@"iconSet"] = nil;
    SGRSetNavbarLayout(main);
    [home layoutSubviews];
    HARNESS_CHECK(same == bar.items[1] && !same.image.isSymbolImage && same.selectedImage && ![UIImagePNGRepresentation(same.image) isEqual:automatic]);
    homeEntry[@"icon"] = nil;
    SGRSetNavbarLayout(main);
    [home layoutSubviews];
    HARNESS_CHECK(same == bar.items[1] && [UIImagePNGRepresentation(same.image) isEqual:automatic]);
    UIControl *custom = (id)row.arrangedSubviews.lastObject;
    SGRSetTabBarMinimized(YES, NO);
    HARNESS_CHECK([[bar valueForKey:@"sources"] firstObject] == home);
    homeEntry[@"hidden"] = @YES;
    SGRSetNavbarLayout(main);
    [home layoutSubviews];
    HARNESS_CHECK([[bar valueForKey:@"sources"] firstObject] == custom);
    homeEntry[@"hidden"] = nil;
    SGRSetNavbarLayout(main);
    SGRSetTabBarMinimized(NO, NO);
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:[UIViewController new]];
    [owner addChildViewController:nav];
    nav.view.frame = owner.view.bounds;
    [owner.view insertSubview:nav.view atIndex:0];
    [nav didMoveToParentViewController:owner];
    __attribute__((objc_precise_lifetime)) SPTLinkDispatcherImplementation *dispatcher = [SPTLinkDispatcherImplementation new];
    [dispatcher setMainUILoaded:YES];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"preset"]) {
        BOOL split = [NSProcessInfo.processInfo.arguments containsObject:@"split"];
        if (!split) dispatcher.navigation = nav;
        checkCustomSearch(row, bar, nav, split);
        return;
    }
    selectItem(bar, 0);
    [home layoutSubviews];
    HARNESS_CHECK(nav.viewControllers.count == 1 && sgHarnessSelections == 0);
    selectItem(bar, 1);
    [home layoutSubviews];
    HARNESS_CHECK(bar.selectedItem == bar.items[1] && sgHarnessSelections == 0);
    dispatcher.navigation = nav;
    selectItem(bar, 0);
    [home layoutSubviews];
    UIViewController *oldPage = nav.topViewController;
    HARNESS_CHECK([oldPage.title isEqual:@"spotify:queue"] && SGRNavbarLitTab() == custom);
    HARNESS_CHECK(sgHarnessSelections == 1);
    selectItem(bar, 0);
    HARNESS_CHECK(nav.topViewController == oldPage && sgHarnessSelections == 1);
    NSMutableDictionary *changed = [own mutableCopy];
    changed[@"title"] = @"Listen";
    changed[@"uri"] = @"spotify:playlists";
    SGRSetNavbarSplit(@[changed, searchEntry, @{@"id":@"Create", @"hidden":@YES}]);
    [home layoutSubviews];
    NSArray *order = SGRComposedTabItems(row.superview);
    HARNESS_CHECK(([order isEqual:@[home, original[2], custom, search]] && SGRTabIsApart(custom) && SGRTabIsApart(search)));
    [custom sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(nav.topViewController != oldPage && [nav.topViewController.title isEqual:@"spotify:playlists"]);
    SGSetEnabled(SGRKeyNavbar, NO);
    [home layoutSubviews];
    HARNESS_CHECK(([SGRComposedTabItems(row.superview) isEqual:original] && [[bar.items valueForKey:@"title"] isEqual:@[@"Home", @"검색", @"Your Library", @"Create"]]));
    UITabBarItem *forming = bar.items[1];
    raw.text = nil;
    [home layoutSubviews];
    HARNESS_CHECK(bar.items[1] == forming && [forming.title isEqual:@"검색"]);
    raw.text = @"검색하기";
    SGSetEnabled(SGRKeyNavbar, YES);
    [home layoutSubviews];
    HARNESS_CHECK(SGRTabIsApart(search) && [SGRComposedTabItems(row.superview) count] == 4 && [bar.items.firstObject.title isEqual:@"Start"]);
    SGRSetNavbarLayout(@[@{@"id":@"Your Library", @"hidden":@YES}, @{@"id":@"Home", @"title":@"Start", @"hidden":@YES}]);
    SGRSetNavbarSplit(@[@{@"id":@"Create", @"hidden":@YES}, @{@"id":@"검색하기", @"hidden":@YES}, changed]);
    [home layoutSubviews];
    HARNESS_CHECK(([[bar.items valueForKey:@"title"] isEqual:@[@"Listen"]]));
    changed[@"title"] = @"Queue";
    SGRSetNavbarSplit(@[@{@"id":@"Create", @"hidden":@YES}, @{@"id":@"검색하기"}, changed]);
    [home layoutSubviews];
    UITabBar *partner = [bar valueForKey:@"partner"];
    HARNESS_CHECK((partner.hidden && [[bar.items valueForKey:@"title"] isEqual:@[@"검색", @"Queue"]]));
    SGRSetTabBarMinimized(YES, NO);
    HARNESS_CHECK((!partner.hidden && [[partner.items valueForKey:@"accessibilityLabel"] isEqual:@[@"Queue"]] &&
                   [[bar.items valueForKey:@"accessibilityLabel"] isEqual:@[@"검색"]]));
    SGRSetTabBarMinimized(NO, NO);
    // Regression: 1 tab in main, 2 in apart, unlinked collapsed trailing set to the main tab while it is active.
    SGRSetNavbarLayout(@[@{@"id":@"Your Library", @"hidden":@YES}, @{@"id":@"Home", @"title":@"Start"}]);
    SGRSetNavbarSplit(@[@{@"id":@"Create", @"hidden":@YES}, @{@"id":@"검색하기"}, changed]);
    SGSetEnabled(SGRKeyNavbarCollapsedLink, NO);
    [NSUserDefaults.standardUserDefaults setObject:@"tab:home" forKey:SGRKeyNavbarCollapsedTrailing];
    [home layoutSubviews];
    HARNESS_CHECK((!partner.hidden && [[bar.items valueForKey:@"title"] isEqual:@[@"Start"]] &&
                   [[partner.items valueForKey:@"title"] isEqual:@[@"검색", @"Queue"]]));
    SGRSetTabBarMinimized(YES, NO);
    HARNESS_CHECK((SGRTabBarMinimized() && !partner.hidden && bar.items.count == 1 && partner.items.count == 1 &&
                   [[partner.items valueForKey:@"accessibilityLabel"] isEqual:@[@"Start"]] &&
                   [[bar.items valueForKey:@"accessibilityLabel"] isEqual:@[@"검색"]]));
    SGRSetTabBarMinimized(NO, NO);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyNavbarCollapsedLink];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyNavbarCollapsedTrailing];
    SGRSetNavbarLayout(@[@{@"id":@"Your Library", @"hidden":@YES}, @{@"id":@"Home", @"title":@"Start", @"hidden":@YES}]);
    changed[@"hidden"] = @YES;
    SGRSetNavbarSplit(@[@{@"id":@"Create", @"hidden":@YES}, @{@"id":@"검색하기", @"hidden":@YES}, changed]);
    [home layoutSubviews];
    HARNESS_CHECK(([SGRComposedTabItems(row.superview) isEqual:original] && [[bar.items valueForKey:@"title"] isEqual:@[@"Home", @"검색", @"Your Library", @"Create"]]));
    HARNESS_CHECK([UIImagePNGRepresentation(bar.items.firstObject.image) isEqual:automatic] && [SGRNavbarSplit().lastObject[@"hidden"] boolValue]);
    puts("[harness] PASS composed organizer");
    exit(0);
}

static void withNowPlayingCard(UIWindow *window, void (^ready)(UIViewController *)) {
    SGSetEnabled(SGRKeyNavbar, YES);
    SGSetEnabled(SGRKeyNavbarSymbols, YES);
    SGSetEnabled(SGRKeyNavbarHideLabels, NO);
    UIViewController *owner = [UIViewController new];
    window.rootViewController = owner;
    [window makeKeyAndVisible];
    UIViewController *content = [_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController new];
    [owner addChildViewController:content];
    content.view.frame = CGRectMake(0, 350, owner.view.bounds.size.width, 56);
    [owner.view addSubview:content.view];
    [content didMoveToParentViewController:owner];
    HarnessWhen(@"window active with card ready", ^BOOL {
        return window.isKeyWindow && window.windowScene.activationState == UISceneActivationStateForegroundActive &&
               SGRNowPlayingInlineHeight(window) > 0;
    }, ^{ ready(owner); });
}

static void runStartPage(UIWindow *window) {
    withNowPlayingCard(window, ^(UIViewController *owner) {
        BOOL added = [[NSUserDefaults.standardUserDefaults stringForKey:SGKeyStartPage] isEqual:@"custom"];
        NSDictionary *queue = @{@"id":@"custom", @"uri":@"spotify:queue", @"title":@"Queue", @"icon":@"house", @"iconSet":@"symbols"};
        SGRSetNavbarStockURIs(@{@"Home":@"spotify:home", @"Search":@"spotify:search"});
        SGRSetNavbarLayout(@[@{@"id":@"Home"}, @{@"id":@"Search"}]);
        SGRSetNavbarSplit(added ? @[queue] : @[]);
        SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:[UIViewController new]];
        [owner addChildViewController:nav];
        [owner.view insertSubview:nav.view atIndex:0];
        [nav didMoveToParentViewController:owner];
        SPTLinkDispatcherImplementation *dispatcher = [SPTLinkDispatcherImplementation new];
        dispatcher.navigation = nav;
        [dispatcher setMainUILoaded:YES];
        UIStackView *row = makeLaunchRow(owner);
        [row.arrangedSubviews.firstObject layoutSubviews];
        UITabBar *bar = (id)viewsNamed(row.superview, @"SGRSystemTabBar").firstObject;
        HARNESS_CHECK([bar.selectedItem.title isEqual:@"Home"]);
        HarnessWhen(@"start page routed", ^BOOL {
            return added ? [dispatcher.navigation.topViewController.title isEqual:@"spotify:queue"] : navigationTaps > 0;
        }, ^{
            [row.superview setNeedsLayout];
            [owner.view layoutIfNeeded];
            HARNESS_AWAIT(!hasSpring(row.superview.layer));
            HARNESS_CHECK(!SGStartPagePending && !sgHarnessSelections && navigationTaps == (added ? 0 : 1));
            if (added) {
                UITabBar *apart = [bar valueForKey:@"partner"];
                HARNESS_CHECK(nav.viewControllers.count == 2 && [apart.items.firstObject.title isEqual:@"Queue"]);
                checkBarSelection(bar, nil);
                checkBarSelection(apart, apart.items.firstObject);
            } else {
                HARNESS_CHECK([((UILabel *)row.arrangedSubviews[0].subviews.lastObject).textColor isEqual:UIColor.whiteColor]);
                HARNESS_CHECK([bar.items[1].title isEqual:@"Search"]);
                checkBarSelection(bar, bar.items[1]);
                SGRSetTabBarMinimized(YES, NO);
                HARNESS_CHECK(SGRTabBarMinimized() && bar.items.count == 1);
                selectItem(bar, 0);
                HARNESS_AWAIT(!SGRTabBarMinimized() && !hasSpring(row.superview.layer));
                HARNESS_CHECK(navigationTaps == 1 && !sgHarnessSelections);
                checkBarSelection(bar, bar.items[1]);
                selectItem(bar, 1);
                [owner.view layoutIfNeeded];
                checkBarSelection(bar, bar.items[1]);
                selectItem(bar, 0);
                [owner.view layoutIfNeeded];
                HARNESS_CHECK(navigationTaps == 3 && sgHarnessSelections == 1);
                checkBarSelection(bar, bar.items.firstObject);
            }
            puts("[harness] PASS start page");
            exit(0);
        });
    });
}

static void runOrganizer(UIWindow *window) {
    withNowPlayingCard(window, ^(UIViewController *owner) { checkOrganizer(owner); });
}

// Unrecognized stock labels need Spotify's live URIs or painted glyphs even with Apple symbols on.
static NSString *const launchHome = @"Home Feed", *const launchSearch = @"Search Music";

static UIStackView *makeRetryRow(UIViewController *owner, BOOL unlabeled) {
    UIStackView *row = makeLaunchRow(owner);
    ((UILabel *)row.arrangedSubviews[0].subviews.lastObject).text = unlabeled ? @"" : launchHome;
    ((UILabel *)row.arrangedSubviews[1].subviews.lastObject).text = unlabeled ? @"" : launchSearch;
    return row;
}

static void checkReentrantLayout(UIStackView *row, UITabBar *bar) {
    UIView *home = row.arrangedSubviews[0], *oldSearch = row.arrangedSubviews[1];
    oldSearch.subviews.firstObject.layer.backgroundColor = UIColor.whiteColor.CGColor;
    UIView *newSearch = tab(oldSearch.class, launchSearch, [UIImageView new], YES);
    UILabel *homeLabel = (id)home.subviews.lastObject;
    SGHarnessGlyphView *glyph = [[NSClassFromString(@"SPTEncoreIconView") alloc]
                                 initWithIcon:[SGHarnessEncoreIcon outlineNamed:@"home" square:NO]];
    glyph.frame = home.subviews.firstObject.frame;
    [home.subviews.firstObject removeFromSuperview];
    [home addSubview:glyph];
    __block NSTimer *innerTimer = nil;
    glyph.onActiveLayout = ^{
        // drawLive temporarily selected Home's glyph and called layoutIfNeeded.
        homeLabel.textColor = UIColor.grayColor;
        [oldSearch removeFromSuperview];
        [row insertArrangedSubview:newSearch atIndex:1];
        [newSearch layoutSubviews];
        innerTimer = [bar valueForKey:@"glyphTimer"];
        HARNESS_CHECK(innerTimer.valid && bar.selectedItem == bar.items[1] && !bar.items[1].image);
    };
    [home layoutSubviews];
    HARNESS_CHECK(innerTimer.valid && [bar valueForKey:@"glyphTimer"] == innerTimer);
    HARNESS_CHECK(bar.selectedItem == bar.items[1]);
    newSearch.subviews.firstObject.layer.backgroundColor = UIColor.whiteColor.CGColor;
    after(.6, ^{
        HARNESS_CHECK(bar.items[1].image && bar.items[1].selectedImage && bar.selectedItem == bar.items[1]);
        HARNESS_CHECK(([launchGlyphs(bar) isEqualToArray:@[@YES, @YES, @YES, @YES]]));
        HARNESS_CHECK(![bar valueForKey:@"glyphTimer"]);
        puts("[harness] PASS Search replaced during glyph drawing keeps its selection and retry");
        exit(0);
    });
}

static void checkReplacedBar(UIViewController *owner, UIView *stock, UITabBar *bar) {
    UIView *home = SGRowIn(stock).arrangedSubviews.firstObject;
    NSNumber *attempts = [bar valueForKey:@"glyphRetries"];
    [stock removeFromSuperview];
    [[bar valueForKey:@"glyphTimer"] fire];
    HARNESS_CHECK(![bar valueForKey:@"glyphTimer"] && [[bar valueForKey:@"glyphRetries"] isEqual:attempts]);

    [owner.view addSubview:stock];
    [home layoutSubviews];
    NSTimer *pending = [bar valueForKey:@"glyphTimer"];
    HARNESS_CHECK(pending.valid);
    [stock removeFromSuperview];
    UIStackView *replacement = makeRetryRow(owner, NO);
    [replacement.arrangedSubviews.firstObject layoutSubviews];
    HARNESS_CHECK(!pending.valid && ![bar valueForKey:@"glyphTimer"]);
    after(.6, ^{
        HARNESS_CHECK(stock && !stock.window && replacement.window);
        HARNESS_CHECK(!CGRectIsNull(SGRTabBarGlassRow(replacement.window)));
        puts("[harness] PASS detached and replaced stock bars leave the visible bar active");
        exit(0);
    });
}

// Launch as itemDidLayOut sees it, before the stack has placed Queue. UIKit owns
// the glass bar, its item views and every layout after the initial burst.
static void runLaunch(UIWindow *window) {
    SGSetEnabled(SGRKeyNavbar, YES);
    SGSetEnabled(SGRKeyNavbarSymbols, YES);
    SGSetEnabled(SGRKeyNavbarHideLabels, NO);
    NSArray *titles = @[launchHome, launchSearch, @"Your Library", @"Queue"];
    SGRSetNavbarSplit(@[]);
    SGRSetNavbarLayout(@[@{SGRNavbarID: launchHome}, @{SGRNavbarID: launchSearch}, @{SGRNavbarID: @"Your Library"},
                         @{SGRNavbarID: @"Create", SGRNavbarHidden: @YES},
                         @{SGRNavbarID: @"queue", SGRNavbarTitle: @"Queue", SGRNavbarURI: @"spotify:queue",
                           SGRNavbarIconSet: SGTabIconSetSymbols, SGRNavbarIcon: @"list.bullet"}]);

    UIViewController *owner = [UIViewController new];
    window.rootViewController = owner;
    [window makeKeyAndVisible];
    NSArray *args = NSProcessInfo.processInfo.arguments;
    BOOL unlabeled = [args containsObject:@"unlabeled"];
    UIStackView *row = makeRetryRow(owner, unlabeled);
    UIView *stock = row.superview;
    UIView *home = row.arrangedSubviews.firstObject;
    UIView *search = row.arrangedSubviews[1];
    if (unlabeled) SGRSetNavbarStock(@[@"Previous launch"]);
    SGRComposeTabBar(stock, nil);
    CGFloat initialWidth = row.arrangedSubviews.lastObject.bounds.size.width;
    [home layoutSubviews];
    UITabBar *bar = (id)viewsNamed(stock, @"SGRSystemTabBar").firstObject;
    if (unlabeled) {
        NSArray *order = SGRComposedTabItems(stock);
        HARNESS_CHECK(order.count == 4 && [order containsObject:home] && [order containsObject:search]);
        HARNESS_CHECK([order isEqualToArray:[bar valueForKey:@"sources"]] && bar.items.count == 4);
        HARNESS_CHECK(([SGRNavbarStock() isEqual:@[@"Previous launch"]]));
        UITableViewController *page = (id)SGRNavbarSettingsPage();
        [page beginAppearanceTransition:YES animated:NO];
        [page endAppearanceTransition];
        UITabBar *preview = systemBarIn(page.tableView.tableHeaderView);
        NSArray *partial = @[@"Your Library", @"Queue", NSNull.null, NSNull.null];
        HARNESS_CHECK(([[bar.items valueForKey:@"title"] isEqual:partial] && [[preview.items valueForKey:@"title"] isEqual:partial]));
        ((UILabel *)home.subviews.lastObject).text = launchHome;
        ((UILabel *)search.subviews.lastObject).text = launchSearch;
        [home layoutSubviews];
        HARNESS_CHECK(([SGRNavbarStock() isEqualToArray:@[launchHome, launchSearch, @"Your Library", @"Create"]]));
        puts("[harness] PASS both unlabeled stock tabs kept until named");
    }
    NSArray *first = [bar.items valueForKey:@"title"];
    NSLog(@"[harness] first pass: Queue width %.0f, glass items %@", initialWidth, first);
    HARNESS_CHECK(initialWidth == 0);
    HARNESS_CHECK([first isEqualToArray:titles] && bar.selectedItem == bar.items.firstObject);
    HARNESS_CHECK(!bar.items[0].image && !bar.items[1].image && bar.items[2].image && bar.items[3].image);
    NSTimer *pending = [bar valueForKey:@"glyphTimer"];
    HARNESS_CHECK(pending.valid);
    for (NSUInteger i = 0; i < 60; i++) {
        [home layoutSubviews];
        HARNESS_CHECK([bar valueForKey:@"glyphTimer"] == pending);
    }
    HARNESS_CHECK([[bar valueForKey:@"glyphRetries"] unsignedIntegerValue] == 0);
    after(.40, ^{
        NSArray *initial = launchGlyphs(bar);
        HARNESS_CHECK(([initial isEqualToArray:@[@NO, @NO, @YES, @YES]]));
        HARNESS_CHECK([[bar valueForKey:@"glyphRetries"] unsignedIntegerValue] > 0);
        NSLog(@"[harness] PASS Queue at zero width, Home selected, one pending retry for 60 layouts");
        if ([args containsObject:@"reentrant"]) {
            checkReentrantLayout(row, bar);
            return;
        }
        if ([args containsObject:@"replace-bar"]) {
            checkReplacedBar(owner, stock, bar);
            return;
        }
        if ([args containsObject:@"replace-search"]) {
            NSTimer *oldTimer = [bar valueForKey:@"glyphTimer"];
            UIView *replacement = tab(_TtC23NavigationUI_TabBarImpl21TabBarItemElementView.class, launchSearch, [UIImageView new], NO);
            [row.arrangedSubviews[1] removeFromSuperview];
            [row insertArrangedSubview:replacement atIndex:1];
            [replacement layoutSubviews];
            HARNESS_CHECK(!oldTimer.valid && [[bar valueForKey:@"glyphTimer"] isValid]);
            HARNESS_CHECK([[bar valueForKey:@"glyphRetries"] unsignedIntegerValue] == 0);
        }
        if ([args containsObject:@"late-ink"]) {
            for (UIView *source in @[home, row.arrangedSubviews[1]]) {
                source.subviews.firstObject.layer.backgroundColor = UIColor.whiteColor.CGColor;
            }
        } else SGRSetNavbarStockURIs(@{launchHome: @"spotify:home", launchSearch: @"spotify:find", @"Your Library": @"spotify:collection"});
        after(.6, ^{
            HARNESS_CHECK(([launchGlyphs(bar) isEqualToArray:@[@YES, @YES, @YES, @YES]]));
            HARNESS_CHECK(![bar valueForKey:@"glyphTimer"] && [[bar valueForKey:@"glyphRetries"] unsignedIntegerValue] == 0);
            HARNESS_CHECK([[bar.items valueForKey:@"title"] isEqualToArray:titles] && bar.selectedItem == bar.items.firstObject);
            for (UITabBarItem *item in bar.items) HARNESS_CHECK(item.image && item.selectedImage);
            puts("[harness] PASS launch with four visible glyphs");
            exit(0);
        });
    });
}
