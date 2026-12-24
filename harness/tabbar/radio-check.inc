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
        SGSetInt(SGRKeyRadioPlacement, SGRRadioDisabled);
        HarnessWhen(@"disabling stops radio and dismisses its sheet", ^BOOL {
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
        HarnessWhen(@"Radio sheet", ^BOOL {
            return owner.presentedViewController.viewIfLoaded.window && !owner.presentedViewController.isBeingPresented;
        }, ^{
            UIView *browser = owner.presentedViewController.view;
            HARNESS_CHECK([browser.accessibilityIdentifier isEqual:@"radio.browser"]);
            HARNESS_CHECK(viewsNamed(browser, @"SGRStationCard").count > 2);
            radioTap(browser, @"Focus");
            HARNESS_CHECK(viewsNamed(browser, @"SGRStationCard").count == 2);
            radioTap(browser, @"Jazz");
            HARNESS_CHECK(viewsNamed(browser, @"SGRStationCard").count == 1);
            radioTap(browser, @"WWOZ New Orleans");
            HARNESS_CHECK(SGRRadioPlayer.shared.state == SGRRadioBuffering);
            HarnessWhen(@"now playing metadata", ^BOOL {
                return SGFirstView(browser, ^BOOL(UIView *child) {
                    return [child isKindOfClass:UILabel.class] && [((UILabel *)child).text isEqual:@"Live · Quartet"];
                }) != nil;
            }, ^{
                radioTap(browser, @"Pause");
                HARNESS_CHECK(SGRRadioPlayer.shared.state == SGRRadioPaused);
                radioTap(browser, @"Play");
                HARNESS_CHECK(SGRRadioPlayer.shared.active);
                radioTap(browser, @"Stop");
                HARNESS_CHECK(SGRRadioPlayer.shared.state == SGRRadioStopped);
                radioTap(browser, @"Done");
                HarnessWhen(@"browser closed", ^BOOL { return !owner.presentedViewController; }, ^{
                    radioHome(owner, row, saved, split);
                });
            });
        });
    });
}

static void runRadio(UIWindow *window) {
    withNowPlayingCard(window, ^(UIViewController *owner) { checkRadio(owner); });
}
