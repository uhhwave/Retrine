static BOOL betweenPoses(CGFloat value, CGFloat a, CGFloat b) {
    return value > MIN(a, b) && value < MAX(a, b);
}

static void commitLyricsToggle(void) {
    SGRPlayerToggleLyrics();
    [CATransaction flush];
}

static void resumeLyricsClock(CALayer *clock) {
    CFTimeInterval sample = clock.timeOffset;
    clock.speed = 1;
    clock.timeOffset = 0;
    clock.beginTime = 0;
    clock.beginTime = [clock convertTime:CACurrentMediaTime() fromLayer:nil] - sample;
    [CATransaction flush];
}

static void checkLyricsSpring(UIView *thumb, UIView *info, CGFloat fromScale, CGFloat fromY, UIView *openingStage) {
    CALayer *clock = thumb.window.layer;
    const CFTimeInterval lyricsDelay = 0.120;
    CAAnimation *flying = [thumb.layer animationForKey:@"transform"], *lifting = [info.layer animationForKey:@"transform"];
    if (!flying || !lifting)
        HARNESS_FAIL(@"lyrics spring: thumb transform %@, title transform %@", thumb.layer.animationKeys, info.layer.animationKeys);
    CAAnimation *fade = [openingStage.layer animationForKey:@"opacity"];
    CFTimeInterval now = [clock convertTime:CACurrentMediaTime() fromLayer:nil];
    // The delayed animation needs a running parent at commit. Sample from the spring's committed start, not wall time.
    clock.speed = 0;
    clock.timeOffset = now;
    CFTimeInterval start = MAX(flying.beginTime, lifting.beginTime);
    clock.timeOffset = start + lyricsDelay / 2;
    [CATransaction flush];
    HARNESS_AWAIT(({
        CALayer *cover = thumb.layer.presentationLayer, *row = info.layer.presentationLayer;
        cover && row && betweenPoses(cover.transform.m11, fromScale, thumb.transform.a) &&
            betweenPoses(row.transform.m42, fromY, info.transform.ty);
    }));
    if (openingStage) {
        if (!fade || fade.beginTime <= clock.timeOffset || !openingStage.layer.presentationLayer ||
            openingStage.layer.presentationLayer.opacity != 0)
            HARNESS_FAIL(@"lyrics not held before fade: opacity %g at %.4f, fade %@ begins %.4f (offset %.4f, duration %.4f), spring start %.4f, freeze %.4f",
                         openingStage.layer.presentationLayer.opacity, clock.timeOffset - start, fade.class,
                         fade.beginTime - start, fade.timeOffset, fade.duration, start, now - start);
        clock.timeOffset = start + 2 * lyricsDelay;
        [CATransaction flush];
        HARNESS_AWAIT(betweenPoses(openingStage.layer.presentationLayer.opacity, 0, 1));
    }
}

static BOOL lyricsRelayout(UIViewController *info, BOOL open) {
    UIView *row = info.viewIfLoaded;
    row.transform = CGAffineTransformMakeTranslation(0, 12);
    [info viewDidLayoutSubviews];
    return open ? row.transform.ty < 0 : CGAffineTransformIsIdentity(row.transform);
}

static BOOL selectedLine(UIView *view, NSString *text) {
    if ((view.accessibilityTraits & UIAccessibilityTraitSelected) && [view.accessibilityLabel isEqual:text]) return YES;
    for (UIView *child in view.subviews) if (selectedLine(child, text)) return YES;
    return NO;
}

- (void)checkPlaceholder:(UIView *)preview title:(UIView *)title band:(UIView *)band {
    UIView *host = _host, *pager = _covers, *sleeve = _cover.superview.superview.superview;
    HARNESS_AWAIT(preview.layer.mask && preview.accessibilityElementsHidden);
    CGRect cover = SGRPlayerCoverFrameIn(host);
    HARNESS_CHECK(SGRPlayerCoverList() == pager && SGRPlayerShowingCover() == sleeve);
    HARNESS_CHECK(CGRectEqualToRect(SGRPlayerArtworkAreaIn(host), [host convertRect:band.bounds fromView:band]));
    HARNESS_CHECK(CGRectEqualToRect(cover, [host convertRect:_cover.bounds fromView:_cover]));
    UIView *slot = SGRFindByIdentifier(title.superview, @"Components.UI.AddToButton", NULL);
    CGPoint top = [slot convertPoint:CGPointMake(24, 2) toView:host.window];
    HARNESS_CHECK(CGRectContainsPoint([preview convertRect:preview.bounds toView:host.window], top));
    HARNESS_CHECK([host.window hitTest:top withEvent:nil] == slot);
    if ([scenario() isEqual:@"lyrics-placeholder-line"]) {
        CGRect line = SGRPlayerLyricLineIn(host);
        HARNESS_CHECK(!CGRectIsEmpty(line) && cover.size.width > 267 && cover.size.width < 345);
        HARNESS_CHECK(CGRectGetMaxY(cover) <= CGRectGetMinY(line) - 8);
        HARNESS_CHECK(CGRectGetMaxY(line) <= CGRectGetMinY([host convertRect:title.bounds fromView:title]) - 8);
        SGKaraokeKeepLines(SGKaraokePlayingTrack(), SGKaraokeStaticLines(@[@"First line", @"Second line"]));
        [self layOut];
        HARNESS_AWAIT(!preview.layer.mask && !preview.accessibilityElementsHidden && sleeve.bounds.size.width == 267);
        SGRPlayerOpenPreviewLyrics(preview);
        HARNESS_AWAIT(SGRPlayerLyricsOpen() && pager.alpha == 0);
    } else {
        HARNESS_CHECK(CGRectIsNull(SGRPlayerLyricLineIn(host)) && cover.size.width == 345);
        SGRPlayerSetCoverHidden(YES);
        [_tilt setNeedsLayout];
        [_tilt layoutIfNeeded];
        HARNESS_CHECK(sleeve.alpha == 0);
        SGRPlayerSetCoverHidden(NO);
        HARNESS_CHECK(sleeve.alpha == 1 && !SGRNowPlayingArtwork(NULL, NULL));
        [NSUserDefaults.standardUserDefaults registerDefaults:@{SGKeySingButton: @YES}];
        SGRPlayerToggleLyrics();
        HARNESS_AWAIT(SGRPlayerLyricsOpen() && !SGRPlayerIsTransitioning());
        UIView *overlay = lyricsOverlay(host);
        UIImageView *thumb = [overlay valueForKey:@"cover"];
        UIView *lyrics = [overlay valueForKey:@"madeLyrics"];
        HARNESS_CHECK(pager.alpha == 0 && thumb.window && thumb.image && thumb.image == _cover.image);
        UIView *mic = firstOfClass(lyrics, @"SGRSingButton");
        HARNESS_CHECK(lyrics.window && !CGRectIsEmpty(lyrics.bounds) && mic.window && !mic.hidden && !CGRectIsEmpty(mic.bounds));
        SGRPlayerToggleLyrics();
        HARNESS_AWAIT(!overlay.superview && pager.alpha == 1 && !SGRPlayerPageOpen());
        SGRPlayerToggleQueuePage();
        HARNESS_AWAIT(SGRPlayerQueueShown() && pager.alpha == 0 && !SGRPlayerIsTransitioning());
        SGRPlayerToggleQueuePage();
        HARNESS_AWAIT(!SGRPlayerPageOpen() && pager.alpha == 1);
        UIView *cell = band.superview.superview;
        cell.frame = CGRectMake(0, 0, 852, 393);
        [_tilt setNeedsLayout];
        [_tilt layoutIfNeeded];
        [self layOut];
        HARNESS_CHECK(!SGRPlayerShowingCover() && !preview.layer.mask && sleeve.bounds.size.width == 267);
    }
    NSLog(@"[harness] %@ checks: 1 of 1 right -- PASS", scenario());
    exit(0);
}

- (void)checkLyricsOpen:(_TtC19NowPlaying_ViewImpl24NowPlayingViewController *)player info:(UIViewController *)info {
    extern dispatch_block_t SGRHarnessTitleRestyle;
    harnessMotion = allowMotion;
    UIView *host = player.viewIfLoaded, *row = info.viewIfLoaded;
    CALayer *clock = host.window.layer;
    __block BOOL restyled = NO, laidOutLines = NO;
    SGRHarnessTitleRestyle = ^{
        [info viewDidLayoutSubviews];
        restyled = YES;
    };
    Method layout = class_getInstanceMethod(SGRKaraokeView.class, @selector(layoutSubviews));
    void (*original)(id, SEL) = (void *)method_getImplementation(layout);
    IMP duringFill = imp_implementationWithBlock(^(UIView *lines) {
        original(lines, @selector(layoutSubviews));
        if (!laidOutLines && lines.window && [lines isDescendantOfView:lyricsOverlay(host)]) {
            laidOutLines = YES;
            [player viewDidLayoutSubviews];
        }
    });
    method_setImplementation(layout, duringFill);
    commitLyricsToggle();
    method_setImplementation(layout, (IMP)original);
    imp_removeBlock(duringFill);
    HARNESS_CHECK(restyled && laidOutLines);

    UIView *overlay = lyricsOverlay(host), *thumb = [overlay valueForKey:@"thumb"], *stage = [overlay valueForKey:@"stage"];
    for (int cycle = 0; cycle < 2; ++cycle) {
        if (cycle) commitLyricsToggle();
        HARNESS_CHECK(SGRPlayerLyricsOpen() && thumb.window && stage.window);
        checkLyricsSpring(thumb, row, 1, 0, stage);
        resumeLyricsClock(clock);
        HARNESS_AWAIT(!thumb.layer.animationKeys.count && !row.layer.animationKeys.count && stage.layer.presentationLayer.opacity == 1);
        HARNESS_AWAIT(lyricsRelayout(info, YES));
        CGFloat scale = thumb.transform.a, y = row.transform.ty;
        HARNESS_CHECK(scale < 1 && y < 0);
        commitLyricsToggle();
        checkLyricsSpring(thumb, row, scale, y, nil);
        resumeLyricsClock(clock);
        HARNESS_AWAIT(!overlay.superview);
        HARNESS_CHECK(!SGRPlayerLyricsOpen() && row.transform.ty == 0);
        HARNESS_CHECK(lyricsRelayout(info, NO));
    }

    SGRPlayerToggleLyrics();
    [CATransaction flush];
    HARNESS_AWAIT(stage.layer.presentationLayer.opacity == 1 && !row.layer.animationKeys.count);
    CGFloat scale = thumb.transform.a, y = row.transform.ty;
    commitLyricsToggle();
    checkLyricsSpring(thumb, row, scale, y, nil);
    resumeLyricsClock(clock);
    commitLyricsToggle();
    HARNESS_CHECK([row.layer animationForKey:@"transform"]);
    // A stale close completion must not reposition the title for a changed native row during the new spring.
    CGPoint center = row.center;
    CGFloat reopeningY = row.transform.ty;
    row.center = CGPointMake(center.x, center.y + 12);
    HARNESS_AWAIT(({
        BOOL moving = [row.layer animationForKey:@"transform"] != nil;
        if (moving) {
            [info viewDidLayoutSubviews];
            HARNESS_CHECK(overlay.window && row.transform.ty == reopeningY);
        }
        !moving;
    }));
    row.center = center;
    [info viewDidLayoutSubviews];
    HarnessDismissal *dismissal = [HarnessDismissal new];
    dismissal.cancelled = YES;
    player.dismissal = dismissal;
    [player viewWillDisappear:YES];
    SGRKaraokeView *lines = [overlay valueForKey:@"madeLyrics"];
    HARNESS_CHECK(([lines valueForKey:@"rotate"] != nil) == (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone));
    HARNESS_CHECK(SGRPlayerLyricsOpen() && lines.window && !lines.renderingSuspended && !overlay.hidden);
    HARNESS_CHECK(lyricsRelayout(info, YES));
    SGRHarnessDrag(YES);
    NSArray<SGKaraokeLine *> *verses = SGKaraokeLinesForTrack(SGKaraokePlayingTrack());
    SGRHarnessPlayFrom(verses.firstObject.start);
    HARNESS_AWAIT(selectedLine(lines, SGKaraokeLineText(verses.firstObject)));
    SGRHarnessPlayFrom(verses.lastObject.start);
    HARNESS_AWAIT(selectedLine(lines, SGKaraokeLineText(verses.lastObject)));
    HARNESS_CHECK(dismissal.finish);
    dismissal.finish((id)dismissal);
    SGRHarnessDrag(NO);
    HARNESS_CHECK(SGRPlayerLyricsOpen() && thumb.window && !overlay.hidden && row.transform.ty < 0);
    HARNESS_CHECK(lyricsRelayout(info, YES));
    dismissal.cancelled = NO;
    [player viewWillDisappear:YES];
    dismissal.finish((id)dismissal);
    HARNESS_CHECK(!SGRPlayerLyricsOpen() && !lines.window && lyricsRelayout(info, NO));
    player.dismissal = nil;
    [player viewWillAppear:YES];
    for (NSNumber *reduced in @[@NO, @YES]) {
        harnessMotion = reduced.boolValue ? reduceMotion : allowMotion;
        commitLyricsToggle();
        SGRPlayerToggleQueuePage();
        HARNESS_CHECK(SGRPlayerQueueShown() && !SGRPlayerLyricsOpen());
        SGRPlayerToggleQueuePage();
        commitLyricsToggle();
        HARNESS_AWAIT(stage.subviews.count == 1 && lines.window && lines.alpha == 1 &&
                      !thumb.layer.animationKeys.count && !stage.layer.animationKeys.count);
        HARNESS_CHECK(SGRPlayerLyricsOpen() && !SGRPlayerQueueShown() && overlay.userInteractionEnabled);
        SGRPlayerToggleQueuePage();
        SGRPlayerToggleQueuePage();
        HARNESS_AWAIT(!overlay.superview && self->_covers.alpha == 1);
        HARNESS_CHECK(!SGRPlayerPageOpen() && !stage.subviews.count && row.alpha == 1 && row.userInteractionEnabled &&
                      CGAffineTransformIsIdentity(row.transform) && CGAffineTransformIsIdentity(thumb.transform));
    }
    NSString *track = SGKaraokePlayingTrack();
    SGKaraokeKeepLines(track, nil);
    SGRHarnessLooking(YES);
    // A same-track reload invalidates the verses the detached karaoke view keeps.
    SGLyricsReload(track);
    HARNESS_CHECK(SGRPlayerLyricsComing() && !SGRPlayerLyricsAvailable());
    SGRPlayerShowLyricsOnOpen();
    [player viewDidLayoutSubviews];
    for (int cycle = 0; cycle < 2; ++cycle) {
        if (cycle) SGRPlayerToggleLyrics();
        HARNESS_AWAIT(SGRPlayerLyricsOpen() && overlay.window);
        UILabel *waiting = [overlay valueForKey:@"wait"];
        HARNESS_AWAIT(waiting.window && [waiting isDescendantOfView:stage] && waiting.superview.alpha == 1 &&
                      waiting.layer.presentationLayer.opacity > 0.95);
        if (!cycle) {
            UIViewController *incoming = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
            incoming.view = [UIView new];
            [host addSubview:incoming.view];
            HARNESS_CHECK(incoming.view.alpha == 0);
            [incoming.view removeFromSuperview];
            HARNESS_AWAIT(incoming.view.alpha == 1);
        }
        SGRPlayerToggleLyrics();
        HARNESS_AWAIT(!overlay.superview && !stage.subviews.count);
    }
    SGRHarnessLooking(NO);
    SGKaraokeKeepLines(track, verses);
    NSLog(@"[harness] lyrics-open checks: 1 of 1 right -- PASS");
    exit(0);
}
