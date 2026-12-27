static UIControl *radioControl(UIView *view, NSString *title) {
    [view layoutIfNeeded];
    NSString *stationPrefix = [title stringByAppendingString:@", "];
    UIControl *control = (id)SGFirstView(view, ^BOOL(UIView *child) {
        if ([child isKindOfClass:UIButton.class]) return [child.accessibilityLabel isEqual:title];
        return [child isKindOfClass:UIControl.class] && [child.accessibilityLabel hasPrefix:stationPrefix];
    });
    if (!control.window || !SGShownUnder(control, view) || !control.enabled || CGRectIsEmpty(control.bounds))
        HARNESS_FAIL(@"Radio control '%@' in %@: control=%@ attached=%d hidden=%d enabled=%d bounds=%@",
                     title, view.accessibilityIdentifier, control, control.window != nil, !SGShownUnder(control, view),
                     control.enabled, NSStringFromCGRect(control.bounds));
    if ([control.superview isKindOfClass:UIScrollView.class]) {
        UIScrollView *rail = (UIScrollView *)control.superview;
        [rail scrollRectToVisible:control.frame animated:NO];
        if (!CGRectIntersectsRect(rail.bounds, control.frame))
            HARNESS_FAIL(@"Radio control '%@' is outside the visible scroll area", title);
    }
    return control;
}

static void radioTap(UIView *view, NSString *title) {
    UIControl *control = radioControl(view, title);
    [control sendActionsForControlEvents:UIControlEventTouchUpInside];
    [view layoutIfNeeded];
}

static UIView *radioView(UIView *root, NSString *identifier) {
    return SGFirstView(root, ^BOOL(UIView *child) { return [child.accessibilityIdentifier isEqual:identifier]; });
}

static UIView *radioLabel(UIView *root, NSString *text) {
    return SGFirstView(root, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:text] && SGShownUnder(v, root);
    });
}

static BOOL radioText(UIView *root, NSString *text) {
    return radioLabel(root, text) != nil;
}

static CGRect radioPart(UIView *screen, UIView *part, NSString *name) {
    if (!part || !SGShownUnder(part, screen) || CGRectIsEmpty(part.bounds))
        HARNESS_FAIL(@"Radio Now Playing %@ missing or empty: %@", name, part);
    return [screen convertRect:part.bounds fromView:part];
}

static UIImageView *radioCover(UIView *screen) {
    return (UIImageView *)SGFirstView(screen, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image.size.width >= 1024 &&
            !CGRectIsEmpty(v.bounds) && !CGSizeEqualToSize(v.bounds.size, screen.bounds.size);
    });
}

// The screen's parts inside its safe area, apart, in the Music app's order: cover over (or beside) the title and track,
// the split LIVE rail, the region, the transport, the volume row and the footer.
static void checkRadioLayout(UIView *screen) {
    [screen layoutIfNeeded];
    BOOL wide = screen.bounds.size.width > screen.bounds.size.height;
    CGRect safe = CGRectInset(UIEdgeInsetsInsetRect(screen.bounds, screen.safeAreaInsets), -.5, -.5);
    NSArray<UIView *> *rails = viewsNamed(screen, @"SGRRadioRail");
    HARNESS_CHECK(rails.count == 2);
    CGRect first = radioPart(screen, rails[0], @"rail"), second = radioPart(screen, rails[1], @"rail");
    CGRect leading = CGRectGetMinX(first) < CGRectGetMinX(second) ? first : second;
    CGRect trailing = CGRectEqualToRect(leading, first) ? second : first;
    UIView *volume = radioView(screen, @"radio.volume");
    BOOL withVolume = volume && SGShownUnder(volume, screen);
    CGRect cover = radioPart(screen, radioCover(screen), @"cover"), title = radioPart(screen, radioLabel(screen, @"WWOZ New Orleans"), @"title");
    CGRect track = radioPart(screen, radioLabel(screen, @"Quartet"), @"track"), live = radioPart(screen, radioLabel(screen, @"LIVE"), @"LIVE");
    CGRect region = radioPart(screen, radioView(screen, @"radio.region"), @"region");
    CGRect toggle = radioPart(screen, radioControl(screen, @"Pause"), @"toggle");
    CGRect stop = radioPart(screen, radioControl(screen, @"Stop"), @"stop");
    CGRect route = radioPart(screen, viewsNamed(screen, @"AVRoutePickerView").firstObject, @"AirPlay");
    CGRect parts[] = {radioPart(screen, radioControl(screen, @"Minimize player"), @"close"), cover, title, track, live, leading,
        trailing, region, radioPart(screen, radioControl(screen, @"Previous station"), @"previous"), toggle,
        radioPart(screen, radioControl(screen, @"Next station"), @"next"), stop, route,
        withVolume ? radioPart(screen, volume, @"volume") : CGRectNull};
    size_t count = sizeof(parts) / sizeof(*parts) - (withVolume ? 0 : 1);
    for (size_t i = 0; i < count; i++) {
        if (!CGRectContainsRect(safe, parts[i]))
            HARNESS_FAIL(@"Radio Now Playing part %zu %@ outside the safe area %@", i, NSStringFromCGRect(parts[i]), NSStringFromCGRect(safe));
        for (size_t j = i + 1; j < count; j++) {
            CGRect common = CGRectIntersection(parts[i], parts[j]);
            if (!CGRectIsNull(common) && common.size.width > .5 && common.size.height > .5)
                HARNESS_FAIL(@"Radio Now Playing parts %zu %@ and %zu %@ overlap", i, NSStringFromCGRect(parts[i]), j, NSStringFromCGRect(parts[j]));
        }
    }
    CGRect after = withVolume ? parts[count - 1] : stop;
    HARNESS_CHECK(CGRectGetMaxY(title) <= CGRectGetMinY(track) && CGRectGetMaxY(track) <= CGRectGetMinY(live));
    HARNESS_CHECK(CGRectGetMaxY(live) <= CGRectGetMinY(region) && CGRectGetMaxY(region) <= CGRectGetMinY(toggle));
    HARNESS_CHECK(CGRectGetMaxY(toggle) <= CGRectGetMinY(after) && (!withVolume || CGRectGetMaxY(after) <= CGRectGetMinY(stop)));
    HARNESS_CHECK(fabs(CGRectGetMidY(stop) - CGRectGetMidY(route)) < .5);
    HARNESS_CHECK(fabs(leading.size.width - trailing.size.width) < 1 && fabs(CGRectGetMidX(live) - CGRectGetMidX(title)) < 1);
    HARNESS_CHECK(fabs(CGRectGetMinX(leading) - CGRectGetMinX(title)) < 1 && fabs(CGRectGetMaxX(trailing) - CGRectGetMaxX(title)) < 1);
    if (wide) HARNESS_CHECK(CGRectGetMaxX(cover) <= CGRectGetMinX(title));
    else HARNESS_CHECK(CGRectGetMaxY(cover) <= CGRectGetMinY(title) && fabs(CGRectGetMidX(cover) - CGRectGetMidX(title)) < 1);
}

// LIVE fits its slot, at its own size or shrunk no further than the label lets it, with both sides of the rail left.
static void checkRadioLive(UIView *screen, UILabel *live) {
    [screen layoutIfNeeded];
    CGFloat need = live.intrinsicContentSize.width, room = live.bounds.size.width;
    HARNESS_CHECK(need <= room + .5 || (live.adjustsFontSizeToFitWidth && need * live.minimumScaleFactor <= room + .5));
    for (UIView *rail in viewsNamed(screen, @"SGRRadioRail")) HARNESS_CHECK(rail.bounds.size.width >= 3 * 8 - .5);
}

// Turned sideways on the same screen, two columns, with a long LIVE fitting; turned back, one again.
static void checkRadioTurn(UIView *screen) {
    CGRect bounds = screen.bounds;
    CGAffineTransform transform = screen.transform;
    UILabel *live = (UILabel *)radioLabel(screen, @"LIVE");
    checkRadioLayout(screen);
    checkRadioLive(screen, live);
    screen.bounds = CGRectMake(0, 0, bounds.size.height, bounds.size.width);
    screen.transform = CGAffineTransformRotate(transform, M_PI_2);
    checkRadioLayout(screen);
    live.text = @"У ПРЯМОМУ ЕФІРІ";
    [screen setNeedsLayout];
    checkRadioLive(screen, live);
    live.text = @"LIVE";
    screen.bounds = bounds;
    screen.transform = transform;
    checkRadioLayout(screen);
}

// The cover drawn at the Player page's size, 70% and 100%, shrunk further while paused (PlayerArtwork.x), its shadow with it.
static void checkRadioCover(UIView *screen, BOOL paused) {
    extern NSInteger sgHarnessCoverSize;
    extern BOOL SGRReduceMotion(void);
    const NSInteger sizes[] = {70, 100};
    for (int i = 0; i < 2; i++) {
        sgHarnessCoverSize = sizes[i];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRRadioDidChange object:nil];
        [screen layoutIfNeeded];
        CGFloat scale = sizes[i] / 100.0 * (paused && !SGRReduceMotion() ? 0.73 : 1);
        UIView *cover = radioCover(screen), *shadow = viewsNamed(screen, @"SGRShadowPlate").firstObject;
        HARNESS_CHECK(fabs(cover.transform.a - scale) < .001 && CGAffineTransformEqualToTransform(shadow.transform, cover.transform));
    }
}

static void checkRadioOverlay(UIViewController *owner) {
    extern __weak UIView *sgHarnessRadioField;
    extern NSNotificationName const SGRPlayerVisibilityDidChangeNotification;
    UIViewController *player = [_TtC19NowPlaying_ViewImpl24NowPlayingViewController new];
    [owner addChildViewController:player];
    player.view.frame = owner.view.bounds;
    [owner.view addSubview:player.view];
    [player didMoveToParentViewController:owner];
    UIView *field = [[UIView alloc] initWithFrame:player.view.bounds];
    [player.view addSubview:field];
    sgHarnessRadioField = field;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    UIView *overlay = radioView(owner.view, @"radio.nowPlaying");
    UIView *lyrics = [UIView new];
    [player.view insertSubview:lyrics atIndex:0];
    [player.view bringSubviewToFront:lyrics];
    player.view.frame = CGRectInset(owner.view.bounds, 0, 24);
    lyrics.frame = player.view.bounds;
    [player.view setNeedsLayout];
    [owner.view layoutIfNeeded];
    HARNESS_CHECK(overlay.window && radioText(overlay, @"Quartet") && CGRectEqualToRect(overlay.frame, player.view.frame));
    CGPoint point = CGPointMake(CGRectGetMidX(overlay.frame), CGRectGetMidY(overlay.frame));
    HARNESS_CHECK([[owner.view hitTest:point withEvent:nil] isDescendantOfView:overlay]);
    SGRStation *station = SGRRadioPlayer.shared.station;
    [SGRRadioPlayer.shared stop];
    HARNESS_CHECK(!overlay.superview && [owner.view hitTest:point withEvent:nil] == lyrics);
    [SGRRadioPlayer.shared play:station inStations:SGRStations(SGRRadioJazz)];
    overlay = radioView(owner.view, @"radio.nowPlaying");
    HARNESS_CHECK(overlay.window);
    sgHarnessRadioField = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(!overlay.superview);
    [player willMoveToParentViewController:nil];
    [player.view removeFromSuperview];
    [player removeFromParentViewController];
}

static void radioPick(UIView *browser, NSString *title, NSString *value) {
    UIButton *button = (id)radioControl(browser, title);
    for (UIAction *action in button.menu.children) {
        if ([action.identifier isEqual:value]) {
            [button sendAction:action];
            [browser layoutIfNeeded];
            return;
        }
    }
    HARNESS_FAIL(@"Missing radio menu item %@ in %@", value, title);
}

static void checkRadioClearance(UIView *browser, UIView *mini, CGFloat expectedGap) {
    UIScrollView *grid = (id)radioView(browser, @"radio.grid");
    CGFloat top = CGRectGetMinY([browser convertRect:mini.bounds fromView:mini]);
    CGFloat end = CGRectGetMaxY(grid.frame) - grid.contentInset.bottom;
    HARNESS_CHECK(mini.window && !CGRectIsEmpty(mini.bounds) && fabs(top - end - expectedGap) < .5);
}

static void checkRadioHost(UIView *root, UIView *browser) {
    extern void SGHarnessVisibilityChanged(UIView *view);
    UIView *mini = radioView(root, @"radio.mini");
    HARNESS_CHECK(viewsNamed(root, @"SGRRadioMini").count == 1 && !radioView(browser, @"radio.mini"));
    checkRadioClearance(browser, mini, 16);
    UIView *host = mini.superview;
    host.hidden = YES;
    SGHarnessVisibilityChanged(mini);
    [browser layoutIfNeeded];
    UIView *fallback = radioView(browser, @"radio.mini");
    checkRadioClearance(browser, fallback, 8);
    radioControl(fallback, @"Pause");
    host.hidden = NO;
    SGHarnessVisibilityChanged(mini);
    [browser layoutIfNeeded];
    HARNESS_CHECK(!fallback.superview && radioView(root, @"radio.mini") == mini);
    checkRadioClearance(browser, mini, 16);
}

static void radioHome(UIViewController *owner, UIStackView *row, NSArray *saved, NSArray *split) {
    SGSetInt(SGRKeyRadioPlacement, SGRRadioHome);
    [row.arrangedSubviews.firstObject layoutSubviews];
    HARNESS_CHECK(SGRComposedTabItems(row.superview).count == 4);
    UIView *shelf = SGRRadioHomeShelf();
    HARNESS_CHECK(shelf.bounds.size.height > 0);
    shelf.frame = CGRectMake(0, 80, owner.view.bounds.size.width, shelf.bounds.size.height);
    [owner.view addSubview:shelf];
    [shelf layoutIfNeeded];
    radioTap(shelf, @"KEXP");
    HARNESS_CHECK([SGRRadioPlayer.shared.station.name isEqual:@"KEXP"]);
    radioTap(shelf, @"Radio");
    HarnessWhen(@"Home opens the full radio browser", ^BOOL {
        return owner.presentedViewController.viewIfLoaded.window && !owner.presentedViewController.isBeingPresented;
    }, ^{
        UIView *browser = owner.presentedViewController.view;
        HARNESS_CHECK([browser.accessibilityIdentifier isEqual:@"radio.browser"]);
        [browser layoutIfNeeded];
        UIView *fallback = radioView(browser, @"radio.mini");
        checkRadioClearance(browser, fallback, 8);
        radioTap(fallback, @"Pause");
        HARNESS_CHECK(SGRRadioPlayer.shared.state == SGRRadioPaused);
        [SGRRadioPlayer.shared stop];
        [browser layoutIfNeeded];
        UIScrollView *grid = (id)radioView(browser, @"radio.grid");
        HARNESS_CHECK(!fallback.superview && grid.contentInset.bottom == 16);
        radioTap(browser, @"WWOZ New Orleans");
        checkRadioClearance(browser, radioView(browser, @"radio.mini"), 8);
        SGSetInt(SGRKeyRadioPlacement, SGRRadioDisabled);
        HarnessWhen(@"disabling stops radio and closes Home radio", ^BOOL {
            return !owner.presentedViewController && SGRRadioPlayer.shared.state == SGRRadioStopped;
        }, ^{
            [row.arrangedSubviews.firstObject layoutSubviews];
            HARNESS_CHECK(!SGRRadioHomeShelf() && SGRComposedTabItems(row.superview).count == 4);
            HARNESS_CHECK([SGRNavbarSplit() isEqual:split] && [SGRNavbarLayout() isEqual:saved]);
            puts("[harness] PASS Redesign radio tab, filters, metadata, controls, Home and disabled");
            exit(0);
        });
    });
}

static void checkRadioPlayer(UIViewController *owner, UIStackView *row, NSArray *saved, NSArray *split) {
    HarnessWhen(@"radio player presented", ^BOOL {
        return owner.presentedViewController.viewIfLoaded.window && !owner.presentedViewController.isBeingPresented;
    }, ^{
        UIView *screen = owner.presentedViewController.view;
        HARNESS_CHECK([screen.accessibilityIdentifier isEqual:@"radio.nowPlaying"]);
        HARNESS_CHECK(radioText(screen, @"WWOZ New Orleans") && radioText(screen, @"Quartet") && radioText(screen, @"LIVE"));
        HARNESS_CHECK(!viewsNamed(screen, @"UISlider").count);
        HARNESS_CHECK(radioCover(screen));
        checkRadioTurn(screen);
        checkRadioCover(screen, NO);
        radioTap(screen, @"Pause");
        HARNESS_CHECK(SGRRadioPlayer.shared.state == SGRRadioPaused && radioText(screen, @"Paused"));
        checkRadioCover(screen, YES);
        radioTap(screen, @"Play");
        HARNESS_CHECK(SGRRadioPlayer.shared.active);
        radioTap(screen, @"Next station");
        HARNESS_CHECK(radioText(screen, @"ABC Jazz"));
        radioTap(screen, @"Previous station");
        HARNESS_CHECK(radioText(screen, @"WWOZ New Orleans"));
        radioTap(screen, @"Stop");
        HarnessWhen(@"stop restores native player", ^BOOL {
            return !owner.presentedViewController && SGRRadioPlayer.shared.state == SGRRadioStopped && !radioView(owner.view, @"radio.mini");
        }, ^{
            radioHome(owner, row, saved, split);
        });
    });
}

static void revisitRadio(UITabBar *bar, NSUInteger index, UIView *browser, NSString *title, dispatch_block_t then) {
    UIView *root = browser.superview;
    UIView *source = SGRNavbarConfirmedTab();
    selectItem(bar, 0);
    HarnessWhen(@"Home selected and Radio detached", ^BOOL {
        return bar.selectedItem == bar.items.firstObject && !browser.window && !SGRNavbarLitTab();
    }, ^{
        extern SGRStation *sgHarnessDiscoveredStation;
        if (title) sgHarnessDiscoveredStation = [[SGRStation alloc] initWithID:@"remote" name:title country:@"FR" region:@"Paris"
            language:@"fr" genre:SGRRadioIndie mood:SGRRadioChill streams:@[[NSURL URLWithString:@"https://radio.example.org/"]] artwork:nil];
        selectItem(bar, index);
        HarnessWhen(@"Radio reattached and selected", ^BOOL {
            return bar.selectedItem == bar.items[index] && SGRNavbarConfirmedTab() == source && radioView(root, @"radio.browser").window;
        }, ^{
            HARNESS_CHECK(radioView(root, @"radio.browser") == browser);
            if (!title) { then(); return; }
            HarnessWhen([@"Radio discovery: " stringByAppendingString:title], ^BOOL {
                return radioText(browser, title);
            }, ^{
                HARNESS_CHECK(radioView(root, @"radio.browser") == browser && radioText(browser, title));
                sgHarnessDiscoveredStation = nil;
                then();
            });
        });
    });
}

static void checkRadioFilters(UIViewController *owner, UIStackView *row, UITabBar *bar, NSUInteger index,
                              UIView *browser, NSArray *saved, NSArray *split) {
    radioPick(browser, @"Country", @"KR");
    radioPick(browser, @"Language", @"ko");
    radioPick(browser, @"Region", @"서울");
    radioTap(browser, @"Focus");
    HARNESS_CHECK(viewsNamed(browser, @"SGRStationCard").count == 1);
    UISearchTextField *search = (id)SGFirstView(browser, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchTextField.class]; });
    search.text = @"CBS";
    [search sendActionsForControlEvents:UIControlEventEditingChanged];
    radioTap(browser, @"CBS 표준FM");
    revisitRadio(bar, index, browser, nil, ^{
        HARNESS_CHECK(browser.window && [search.text isEqual:@"CBS"] && [SGRRadioPlayer.shared.station.name isEqual:@"CBS 표준FM"]);
        HARNESS_CHECK([radioControl(browser, @"Region").accessibilityValue isEqual:@"서울"]);
        HARNESS_CHECK(radioControl(browser, @"Focus").accessibilityTraits & UIAccessibilityTraitSelected);
        search.text = @"";
        [search sendActionsForControlEvents:UIControlEventEditingChanged];
        radioPick(browser, @"Language", @"all");
        radioPick(browser, @"Country", @"all");
        radioTap(browser, @"All");
        UIScrollView *grid = (id)radioView(browser, @"radio.grid");
        grid.contentOffset = CGPointMake(0, 100);
        revisitRadio(bar, index, browser, nil, ^{
            HARNESS_CHECK(browser.window && grid.contentOffset.y == 100);
            selectItem(bar, index);
            HarnessWhen(@"retap scrolls to top", ^BOOL { return grid.contentOffset.y == 0; }, ^{
                radioTap(browser, @"Jazz");
                HARNESS_CHECK(viewsNamed(browser, @"SGRStationCard").count == 2);
                radioTap(browser, @"WWOZ New Orleans");
                HARNESS_CHECK(SGRRadioPlayer.shared.state == SGRRadioBuffering);
                HarnessWhen(@"now playing metadata", ^BOOL {
                    return radioText(radioView(owner.view, @"radio.mini"), @"Quartet");
                }, ^{
                    checkRadioHost(owner.view, browser);
                    selectItem(bar, 0);
                    UIView *mini = radioView(owner.view, @"radio.mini");
                    HARNESS_CHECK(!browser.window && mini.window && radioText(mini, @"WWOZ New Orleans") && radioText(mini, @"Quartet"));
                    checkRadioOverlay(owner);
                    HarnessWhen(@"radio resumes after overlay stop", ^BOOL {
                        return radioText(radioView(owner.view, @"radio.mini"), @"Quartet");
                    }, ^{
                        radioTap(radioView(owner.view, @"radio.mini"), @"Now playing");
                        checkRadioPlayer(owner, row, saved, split);
                    });
                });
            });
        });
    });
}

static void checkRadio(UIViewController *owner) {
    NSArray *saved = @[@{@"id":@"Home"}, @{@"id":@"Your Library"}, @{@"id":@"Create", @"hidden":@YES},
                       @{@"id":@"queue", @"title":@"Queue", @"uri":@"spotify:queue", @"icon":@"list.bullet", @"iconSet":@"symbols"}];
    NSArray *split = @[@{@"id":@"Search"}];
    SGRSetNavbarLayout(saved);
    SGRSetNavbarSplit(split);
    SGSetInt(SGRKeyRadioPlacement, SGRRadioTab);
    UIStackView *row = makeLaunchRow(owner);
    [row.arrangedSubviews.firstObject layoutSubviews];
    HarnessWhen(@"Radio in glass tab bar", ^BOOL {
        return SGRComposedTabItems(row.superview).count == 5;
    }, ^{
        NSArray *items = SGRComposedTabItems(row.superview);
        HARNESS_CHECK(SGRTabIsApart(items.lastObject) && !SGRTabIsApart(items[3]) && !SGRRadioHomeShelf());
        UITabBar *bar = nil;
        for (UITabBar *candidate in (NSArray *)viewsNamed(row.superview, @"SGRSystemTabBar"))
            if ([[candidate.items valueForKey:@"title"] containsObject:@"Radio"]) bar = candidate;
        HARNESS_CHECK(bar);
        SGRSetTabBarMinimized(YES, NO);
        UITabBar *partner = [bar valueForKey:@"partner"];
        HARNESS_CHECK(SGRTabBarMinimized() && [partner.items.firstObject.accessibilityLabel isEqual:@"Search"]);
        SGRSetTabBarMinimized(NO, NO);
        NSUInteger index = [[bar.items valueForKey:@"title"] indexOfObject:@"Radio"];
        HARNESS_CHECK(index != NSNotFound && bar.items[index].image);
        selectItem(bar, index);
        HarnessWhen(@"Radio tab page", ^BOOL {
            return radioView(owner.view, @"radio.browser").window && SGRNavbarLitTab() == items[3];
        }, ^{
            UIView *browser = radioView(owner.view, @"radio.browser");
            HARNESS_CHECK(!owner.presentedViewController && bar.selectedItem == bar.items[index]);
            HARNESS_CHECK(viewsNamed(browser, @"SGRStationCard").count > 2);
            revisitRadio(bar, index, browser, @"Online FM", ^{
                revisitRadio(bar, index, browser, @"Refreshed FM", ^{
                    checkRadioFilters(owner, row, bar, index, browser, saved, split);
                });
            });
        });
    });
}

static void runRadio(UIWindow *window) {
    withNowPlayingCard(window, ^(UIViewController *owner) { checkRadio(owner); });
}
