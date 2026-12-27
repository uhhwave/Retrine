static void checkUnsizedPlatter(void) {
    UITabBar *bar = [UITabBar new];
    bar.items = @[[[UITabBarItem alloc] initWithTitle:@"Home" image:[UIImage systemImageNamed:@"house"] tag:0]];
    SGRLegacyPlatterView *platter = [SGRLegacyPlatterView new];
    [bar addSubview:platter];
    for (NSNumber *width in @[@0,@8,@320]) {
        bar.bounds = CGRectMake(0,0,width.doubleValue,62);
        [platter layoutForBar:bar];
        if (width.intValue <= 8) HARNESS_CHECK(platter.hidden);
        else {
            HARNESS_CHECK(!platter.hidden);
            UIView *hit = [platter hitTest:CGPointMake(CGRectGetMidX(platter.bounds),31) withEvent:nil];
            HARNESS_CHECK([hit isKindOfClass:UIButton.class] || [hit.superview isKindOfClass:UIButton.class]);
        }
    }
}

static CGFloat splitDiameter(UIView *circle) {
    CGRect frame = shownFrame(circle, circle.window);
    HARNESS_CHECK(fabs(frame.size.height-frame.size.width)<.5);
    HARNESS_CHECK(fabs(CGRectGetMaxX(frame)-(circle.window.bounds.size.width-21))<.5);
    return frame.size.width;
}

static void checkRoll(UIView *host, UIView *circle, BOOL minimize) {
    SGRSetTabBarMinimized(minimize,YES);
    HARNESS_AWAIT(SGRTabBarMinimized()==minimize);
    UIView *ink = nil;
    for (UIView *view in host.subviews) if (view.maskView) ink=view;
    HARNESS_CHECK(ink && ink.subviews.count>1);
    HARNESS_AWAIT((^BOOL{
        BOOL fading = NO, flying = NO;
        for (UIView *part in ink.subviews) {
            CALayer *shown = part.layer.presentationLayer;
            if (!shown || ![part isKindOfClass:UIImageView.class]) continue;
            fading |= shown.opacity>.03 && shown.opacity<.97;
            flying |= shown.opacity>.99 && part.alpha==1 &&
                hypot(shown.position.x-part.center.x,shown.position.y-part.center.y)>.25;
        }
        if (!ink.superview) HARNESS_FAIL(@"roll completed without moving and fading the row's ink");
        CALayer *clip=ink.maskView.layer.presentationLayer;
        return fading && flying && clip.bounds.size.width>62 && fabs(clip.bounds.size.width-ink.maskView.bounds.size.width)>.1;
    })());
    if ([NSProcessInfo.processInfo.arguments containsObject:@"rail"]) {
        UIView *platter = viewsNamed(host,@"SGRLegacyPlatterView").firstObject;
        CALayer *pane = platter.subviews.firstObject.layer.presentationLayer;
        HARNESS_CHECK(pane && fabs(pane.bounds.size.width-platter.bounds.size.width)>.1);
        NSUInteger count = 0;
        for (UIView *plate in platter.subviews) if ([plate conformsToProtocol:@protocol(SGPortRailHost)]) {
            CALayer *drawn = plate.layer.presentationLayer;
            HARNESS_CHECK(plate.clipsToBounds && drawn && fabs(drawn.frame.origin.x-pane.frame.origin.x)<.5 &&
                          fabs(drawn.bounds.size.width-pane.bounds.size.width)<.5 &&
                          fabs(plate.subviews.firstObject.layer.presentationLayer.bounds.size.width-pane.bounds.size.width)<.5);
            count++;
        }
        HARNESS_CHECK(count == 2);
    }
    HARNESS_AWAIT((^BOOL{
        CGFloat diameter = splitDiameter(circle);
        if (diameter > 48.5 && diameter < 61.5) return YES;
        if (!ink.superview) HARNESS_FAIL(@"split circle snapped to %.1f pt", diameter);
        return NO;
    })());
    HARNESS_AWAIT(!ink.superview && !hasSpring(circle.superview.layer));
    HARNESS_CHECK(fabs(splitDiameter(circle)-(minimize ? 48 : 62))<.5);
}

static void checkSplitReversal(UIView *circle) {
    SGRSetTabBarMinimized(YES,YES);
    __block CGFloat turn;
    HARNESS_AWAIT((^BOOL{
        turn = splitDiameter(circle);
        HARNESS_CHECK(turn > 48.5);
        return turn < 57;
    })());
    SGRSetTabBarMinimized(NO,YES);
    [CATransaction flush];
    HARNESS_AWAIT((^BOOL{
        CGFloat diameter = splitDiameter(circle);
        HARNESS_CHECK(diameter >= turn-.5 && diameter < 61.5);
        return diameter > turn+.5;
    })());
    HARNESS_AWAIT(!hasSpring(circle.superview.layer) && fabs(splitDiameter(circle)-62)<.5);
}

static UIView *raisedArtwork(UIView *platter, UIView *normal) {
    UIView *artwork = nil;
    for (UIView *group in platter.subviews) if (group.layer.mask && group != normal) artwork=group.subviews.firstObject;
    HARNESS_CHECK(artwork && artwork.layer.shouldRasterize && [artwork.layer valueForKey:@"meshTransform"]);
    return artwork;
}

static void checkLegacyScrub(SGHarnessChrome *chrome, UIView *platter, BOOL cancel) {
    UIWindow *window = platter.window;
    UITabBar *main = (id)platter.superview;
    HARNESS_CHECK(main.items.count == 2 && main.selectedItem == main.items.firstObject && stockLit(chrome, @"Home"));
    HARNESS_CHECK([main.items.lastObject.accessibilityLabel isEqual:@"Search"]);
    CGPoint start = [platter convertPoint:CGPointMake(30,31) toView:window];
    CGPoint target = [platter convertPoint:CGPointMake(CGRectGetWidth(platter.bounds)-30,31) toView:window];
    UIView *button = [window hitTest:start withEvent:nil];
    HARNESS_CHECK([button isKindOfClass:UIButton.class] && [button isDescendantOfView:platter]);
    UIView *normal = button.superview;
    UIGestureRecognizer *drag = platter.gestureRecognizers.firstObject;
    HARNESS_CHECK([drag isKindOfClass:NSClassFromString(@"SGRLegacyTabDrag")] && !normal.layer.mask);
    NSUInteger before = navigationTaps;
    UITouch *touch = SGHarnessTouchDown(window,start);
    SGHarnessTouchMove(touch,target);
    HARNESS_AWAIT(normal.layer.mask);
    UIView *artwork = raisedArtwork(platter,normal);
    if (cancel) {
        target.y -= 200;
        SGHarnessTouchMove(touch,target);
    }
    SGHarnessTouchUp(touch,target);
    HARNESS_AWAIT(!normal.layer.mask);
    HARNESS_CHECK(drag.state == UIGestureRecognizerStateEnded || drag.state == UIGestureRecognizerStatePossible);
    HARNESS_CHECK(!artwork.layer.shouldRasterize && ![artwork.layer valueForKey:@"meshTransform"]);
    HARNESS_CHECK(navigationTaps == before + (cancel ? 0 : 1));
    HARNESS_CHECK(main.selectedItem == (cancel ? main.items.firstObject : main.items.lastObject));
    HARNESS_CHECK(stockLit(chrome, cancel ? @"Home" : @"Search"));
}

extern void SGHarnessCheckRail(UIView *root, BOOL minimized);
extern void SGHarnessInstallRail(void);
static void checkQuietRail(UIView *host) {
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "struct Frame {float4 railPress, railRect;};"
        "vertex float4 port_vertex(uint i [[vertex_id]]) {return float4(float2((i<<1)&2u,i&2u)*2-1,0,1);}"
        "fragment float4 port_fragment(constant Frame& f [[buffer(0)]]) {return float4(f.railRect.z>0?1.f:0.f);}";
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"shader":@{@"id":@"quiet",@"msl":source,
        @"manifest":@{@"kind":@"tabbar",@"layers":@[@"behind"]}}} options:0 error:nil];
    NSString *file = [SGShaderPortImportDir() stringByAppendingPathComponent:@"quiet.json"];
    HARNESS_CHECK([data writeToFile:file atomically:YES]);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(SGShaderPortSpotTabBar,@"workshop:quiet");
    [host.window layoutIfNeeded];
    HARNESS_AWAIT(!viewsNamed(host,@"SGRRailPlate").count);
    for (UIGestureRecognizer *observer in host.gestureRecognizers) HARNESS_CHECK(![observer isKindOfClass:SGPortObserver.class]);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtPath:file error:nil]);
}

static void runLegacy(UIWindow *window) {
    checkUnsizedPlatter();
    NSArray *args = NSProcessInfo.processInfo.arguments;
    BOOL one = [args containsObject:@"single"], three = [args containsObject:@"trio"];
    BOOL regular = [args containsObject:@"regular"];
    BOOL rail = [args containsObject:@"rail"];
    if (rail) SGHarnessInstallRail();
    SGShaderPortSetPick(SGShaderPortSpotTabBar, rail ? @"workshop:layers" : nil);
    NSArray *split = one ? @[] : @[@{@"id":@"Search"},@{@"id":@"Create"}];
    SGSetEnabled(SGRKeyNavbar,YES);
    SGSetEnabled(SGRKeyBarCompact,YES);
    SGSetEnabled(SGRKeyNavbarSymbols,YES);
    SGSetEnabled(SGRKeyNavbarHideLabels,NO);
    SGRSetNavbarLayout(one ? @[@{@"id":@"Search",@"hidden":@YES},@{@"id":@"Create",@"hidden":@YES},@{@"id":@"Your Library",@"hidden":@YES}]
                           : three ? @[@{@"id":@"Your Library",@"hidden":@YES}] : @[]);
    SGRSetNavbarSplit(split);
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    SGHarnessChrome *chrome = [SGHarnessChrome new];
    window.rootViewController = chrome;
    [window makeKeyAndVisible];
    barReady(chrome, ^{
    [chrome.view layoutIfNeeded];
    NSArray *platters = viewsNamed(chrome.tabs.bar,@"SGRLegacyPlatterView");
    HARNESS_CHECK(platters.count == (one ? 1 : 2));
    UITabBar *main = (UITabBar *)[platters.firstObject superview], *apart = (UITabBar *)[platters.lastObject superview];
    HARNESS_CHECK(main.items.count == (one ? 1 : three ? 2 : 4));
    HARNESS_CHECK([SGRNavbarSplit() isEqual:split]);
    if (rail) for (UIView *platter in platters) SGHarnessCheckRail(platter,NO);
    if (rail) {
        checkRoll(main.superview,platters.lastObject,YES);
        checkRoll(main.superview,platters.lastObject,NO);
        checkSplitReversal(platters.lastObject);
        checkQuietRail(main.superview);
    }
    for (UIView *platter in platters) {
        HARNESS_CHECK(platter.window == window && platter.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        HARNESS_CHECK(CGRectGetHeight(platter.bounds) == 62);
        BOOL live = NO;
        if ([args containsObject:@"opaque"]) {
            UIView *pane=platter.subviews.firstObject;
            HARNESS_CHECK(pane.window && !pane.hidden && CGColorGetAlpha(pane.backgroundColor.CGColor)==1);
            HARNESS_CHECK(CGRectEqualToRect(pane.frame,platter.bounds));
            continue;
        }
        for (UIView *pane in platter.subviews) if (SGIsGlassSurface(pane)) {
            HARNESS_CHECK(!pane.hidden && pane.window == window && CGRectEqualToRect(pane.frame,platter.bounds));
            HARNESS_CHECK([args containsObject:@"material"] == [pane conformsToProtocol:@protocol(SGAdaptiveGlass)]);
            live = YES;
        }
        HARNESS_CHECK(live);
    }
    if ([args containsObject:@"scrub"]) {
        checkLegacyScrub(chrome, platters.firstObject, [args containsObject:@"cancel"]);
        puts("[harness] PASS forced Legacy scrub");
        exit(0);
    }
    if (!one) {
        HARNESS_CHECK(apart.items.count == 1 && [apart.items.firstObject.accessibilityLabel isEqual:@"Create"]);
        UIView *source = stockItem(chrome,@"Create");
        UITapGestureRecognizer *navigation = (id)source.gestureRecognizers.firstObject;
        [source removeGestureRecognizer:navigation];
        [source addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:UnrelatedTabGesture.class action:@selector(handleTap)]];
        [source addGestureRecognizer:navigation];
        UIView *circle = platters.lastObject;
        CGPoint p = [circle convertPoint:CGPointMake(2,31) toView:window];
        UIView *hit = [window hitTest:p withEvent:nil];
        HARNESS_CHECK([hit isKindOfClass:UIButton.class] && [hit isDescendantOfView:circle]);
        UITouch *edgeTouch = SGHarnessTouchDown(window,p);
        SGHarnessTouchUp(edgeTouch,p);
        HARNESS_AWAIT(navigationTaps || unrelatedTaps);
        HARNESS_CHECK(navigationTaps == 1 && unrelatedTaps == 0);
        if (rail) {
            NSArray *plates = viewsNamed(chrome.tabs.bar,@"SGRRailPlate");
            HARNESS_CHECK(plates.count == 2);
            HARNESS_AWAIT((^BOOL{
                for (UIView<SGPortRailHost> *plate in plates) {
                    SGPortRail state = [plate railAt:CACurrentMediaTime()];
                    CGRect rect = [plate convertRect:circle.bounds fromView:circle];
                    if (plate.plate == SGPlateBehind && state.selection.w == .5 &&
                        fabs(state.rect.x-rect.origin.x)<.5 && fabs(state.rect.z-rect.size.width)<.5 &&
                        SGShaderPortFieldCoverage(plate)) return YES;
                }
                return NO;
            })());
            SGShaderPortSetPick(SGShaderPortSpotTabBar,@"workshop:layers");
            [chrome.view layoutIfNeeded];
        }
        UIView *mainLens = viewsNamed(main, @"SGRLegacyLens").firstObject;
        UIView *apartLens = viewsNamed(apart, @"SGRLegacyLens").firstObject;
        HARNESS_CHECK(mainLens && apartLens);
        NSUInteger ticks = sgHarnessSelections;
        [main setValue:@YES forKey:@"holding"];
        UIView *homeButton = [platters.firstObject hitTest:CGPointMake(30,31) withEvent:nil];
        HARNESS_CHECK([homeButton accessibilityActivate]);
        HARNESS_CHECK(!main.selectedItem && apart.selectedItem == apart.items.firstObject);
        HARNESS_CHECK(mainLens.hidden && !apartLens.hidden);
        [main setValue:@NO forKey:@"holding"];
        [chrome.view layoutIfNeeded];
        HARNESS_CHECK(!main.selectedItem && apart.selectedItem == apart.items.firstObject);
        HARNESS_CHECK(mainLens.hidden && !apartLens.hidden && stockLit(chrome, @"Create"));
        HARNESS_CHECK(navigationTaps == 1 && sgHarnessSelections == ticks);
        if ([args containsObject:@"five"] && !regular && ![args containsObject:@"opaque"]) {
            checkHomeHold(chrome, main, apart, @"Create");
            checkHomeHold(chrome, main, apart, @"Search");
        }
        if ([args containsObject:@"material"] && ![args containsObject:@"opaque"] && !regular) {
            UIView *platter = platters.firstObject;
            CGPoint at = [platter convertPoint:CGPointMake(30,31) toView:window];
            UIButton *button = (id)[window hitTest:at withEvent:nil];
            HARNESS_CHECK([button isKindOfClass:UIButton.class]);
            UITouch *touch = SGHarnessTouchDown(window,at);
            at.x += 27;
            SGHarnessTouchMove(touch,at);
            CALayer *normal = button.superview.layer;
            HARNESS_AWAIT(normal.mask);
            CAShapeLayer *cutout = (id)normal.mask;
            HARNESS_CHECK([cutout isKindOfClass:CAShapeLayer.class] && [cutout.fillRule isEqual:kCAFillRuleEvenOdd]);
            HARNESS_CHECK(!CGPathContainsPoint(cutout.path,NULL,[platter convertPoint:at fromView:window],YES));
            UIView *artwork = raisedArtwork(platter,button.superview);
            CGPoint other = [platter convertPoint:CGPointMake(CGRectGetWidth(platter.bounds)-30,31) toView:window];
            NSUInteger before = navigationTaps;
            UITabBarItem *selection = main.selectedItem;
            UITouch *second = SGHarnessTouchDown(window,other);
            SGHarnessTouchUp(second,other);
            HARNESS_CHECK(navigationTaps == before && main.selectedItem == selection && normal.mask == cutout);
            SGHarnessTouchUp(touch,at);
            HARNESS_AWAIT(!normal.mask);
            HARNESS_CHECK(navigationTaps == before+1 && main.selectedItem == main.items.firstObject);
            HARNESS_CHECK(!artwork.layer.shouldRasterize && ![artwork.layer valueForKey:@"meshTransform"]);
            checkRoll(main.superview,circle,YES);
            checkRoll(main.superview,circle,NO);
            checkSplitReversal(circle);
            UIView *pane = platter.subviews.firstObject;
            CGRect expanded = pane.frame;
            SGRSetTabBarMinimized(YES,YES);
            HARNESS_AWAIT([pane.layer animationForKey:@"roll"] != nil);
            SGRSetTabBarMinimized(NO,NO);
            HARNESS_CHECK(![pane.layer animationForKey:@"roll"] && !SGRTabBarMinimized());
            [CATransaction flush];
            HARNESS_CHECK(!hasSpring(apart.layer) && fabs(splitDiameter(circle)-62)<.5);
            HARNESS_AWAIT(CGRectEqualToRect(pane.layer.presentationLayer.frame,expanded) &&
                          CGRectEqualToRect(normal.presentationLayer.frame,expanded) && normal.presentationLayer.opacity==1);
        }
    }
    SGRSetTabBarMinimized(YES,NO);
    BOOL minimized = !regular && !one;
    HARNESS_CHECK(SGRTabBarMinimized() == minimized);
    if (rail) SGHarnessCheckRail(main,YES);
    if (minimized) {
        CGRect slot = SGRTabBarInlineSlot(window,56);
        HARNESS_CHECK(!CGRectIsNull(slot));
        HARNESS_AWAIT(fabs(CGRectGetMidY(SGRNowPlayingCardFrameIn(window,NULL)) - CGRectGetMidY(slot)) < .5);
        checkCompactSwitch(chrome);
        CGPoint p = CGPointMake(CGRectGetMidX(slot),CGRectGetMidY(slot));
        HARNESS_CHECK([[window hitTest:p withEvent:nil] isDescendantOfView:chrome.npb]);
        transitionEvent(1, YES, NO);
        transitionEvent(1, YES, YES);
        chrome.tabs.bar.hidden = YES;
        HARNESS_CHECK(CGRectEqualToRect(slot, SGRTabBarInlineSlot(window, 56)));
        chrome.primaryWidth.constant = -40;
        [chrome.view layoutIfNeeded];
        transitionEvent(2, NO, NO);
        HARNESS_CHECK(!SGRTabBarMinimized() && main.items.count == (three ? 2 : 4));
        HARNESS_CHECK(CGRectIsNull(SGRTabBarInlineSlot(window, 56)));
        CGRect landing = SGRNowPlayingCardFrameIn(window, NULL);
        HARNESS_CHECK(CGRectContainsRect(window.bounds, landing) && CGRectGetMaxY(landing) < CGRectGetMinY(slot));
        chrome.tabs.bar.hidden = NO;
        transitionEvent(2, NO, YES);
        HARNESS_CHECK(CGRectEqualToRect(landing, SGRNowPlayingCardFrameIn(window, NULL)));
        puts("PASS resized covered row resolved before dismissal");
    }
    HARNESS_CHECK([SGRNavbarSplit() isEqual:split]);
    puts("[harness] PASS forced Legacy");
    exit(0);
    });
}
