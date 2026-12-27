// A Spotify-unit fixture, driven through the same hooked layout callbacks as the phone scenarios.
static UIButton *lyricsMenuIn(UIView *stage) {
    __block UIButton *menu = nil;
    SGForEachView(stage, ^(UIView *view) {
        if ([view isKindOfClass:UIButton.class] && ((UIButton *)view).showsMenuAsPrimaryAction && !view.hidden) menu = (UIButton *)view;
    });
    return menu;
}

- (void)runOpeningChecks {
    HARNESS_CHECK(self.window.bounds.size.width > self.window.bounds.size.height);
    HARNESS_CHECK(SGRPlayerIPadRegular(_host) && SGPlayerState().isPlaying);
    UIView *bottom = SGRFindByIdentifier(_host, @"npv.bottomStackView", NULL);
    CGFloat fullHeight = self.window.rootViewController.view.bounds.size.height;
    NSArray<NSNumber *> *heights = getenv("HARNESS_SHORT") ? @[@200, @320, @480] :
                                                             @[@200, @320, @480, @720, @(fullHeight)];
    __block NSUInteger step = 0;
    [NSTimer scheduledTimerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *timer) {
        CGFloat height = heights[step++].doubleValue;
        self->_host.frame = CGRectMake(0, 0, self->_host.bounds.size.width, height);
        self->_openingSingleFrame = CGRectMake(0, height - bottom.bounds.size.height - 61.33,
                                               self->_host.bounds.size.width, bottom.bounds.size.height);
        bottom.frame = self->_openingSingleFrame;
        [self layOut];
        if (step != heights.count) return;
        [timer invalidate];
        [self checkOpeningSettles];
    }];
}

- (void)checkOpeningSettles {
    __block unsigned lastPasses = atomic_load(&openingLayoutPasses);
    // Compare completed layout frames, not elapsed time while the VM may be descheduled.
    __block NSUInteger idleFrames = 0;
    SGRHarnessFrameCheck *frame = [SGRHarnessFrameCheck new];
    frame.check = ^BOOL {
        [self->_host layoutIfNeeded];
        unsigned passes = atomic_load(&openingLayoutPasses);
        if (passes != lastPasses) {
            lastPasses = passes;
            idleFrames = 0;
            return NO;
        }
        if (++idleFrames < 2) return NO;
        if (!getenv("HARNESS_SHORT") && !getenv("HARNESS_NO_ARTWORK") && !SGRPlayerTwoColumns()) return NO;
        NSLog(@"[harness] opening settled: %u host layout passes", passes);
        if (getenv("HARNESS_NO_ARTWORK")) HARNESS_CHECK(SGRNowPlayingArtwork(NULL, NULL) == nil);
        if (getenv("HARNESS_NO_ARTWORK") || getenv("HARNESS_SHORT")) {
            HARNESS_CHECK(!SGRPlayerTwoColumns());
            // An unchanged Spotify layout notification must not start another layout transaction.
            [self->_units.lastObject viewDidLayoutSubviews];
            [self->_host layoutIfNeeded];
            unsigned extra = atomic_load(&openingLayoutPasses) - passes;
            if (extra) HARNESS_FAIL(@"unchanged fallback caused %u extra host layouts", extra);
        } else {
            HARNESS_CHECK(SGRPlayerTwoColumns());
            UIView *bottom = SGRFindByIdentifier(self->_host, @"npv.bottomStackView", NULL);
            CGRect moved = bottom.frame;
            moved.origin.y -= 12;
            moved.size.height += 8;
            bottom.frame = moved;
            [self layOut];
            CGRect expected = self->_openingSingleFrame;
            expected.origin.y -= 12;
            expected.size.height += 8;
            self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
            [self layOut];
            if (!CGRectEqualToRect(bottom.frame, expected)) {
                HARNESS_FAIL(@"vertical-change restoration %@, expected %@", NSStringFromCGRect(bottom.frame), NSStringFromCGRect(expected));
            }
        }
        dispatch_semaphore_signal(openingFinished);
        NSLog(@"[harness] adaptive checks: PASS (opening)");
        fflush(stdout);
        return YES;
    };
    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:frame selector:@selector(frame:)];
    [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void checkMicFade(SGRKaraokeView *lyrics) {
    UIView *mic = [lyrics valueForKey:@"sing"];
    UIScrollView *scroll = [lyrics valueForKey:@"scroll"];
    UILabel *credit = [lyrics valueForKey:@"credit"];
    CAGradientLayer *fade = (id)scroll.layer.mask;
    BOOL hidden = mic.hidden;
    NSString *text = credit.text;
    CGRect frame = credit.frame;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id previous = [store objectForKey:SGRKeyLyricsBehindMic];
    [store removeObjectForKey:SGRKeyLyricsBehindMic];
    SGPrefsChanged();
    mic.hidden = NO;
    lyrics.extrasHidden = YES;
    CGFloat height = lyrics.bounds.size.height;
    HARNESS_CHECK(fade.locations.count == 5 && [fade.locations[3] doubleValue] * height < CGRectGetMinY(mic.frame));
    credit.text = @"Lyrics from fixture";
    credit.frame = CGRectMake(0, scroll.contentInset.bottom + height, 100, 24);
    SGModRow *row = SGRLyricsBehindMicRow();
    SGSetEnabled(row.key, YES);
    row.changed(YES);
    HARNESS_CHECK(fade.locations.count == 5 && [fade.locations[2] doubleValue] == .9 && [fade.locations[3] doubleValue] == 1);
    CGFloat end = scroll.contentSize.height - scroll.bounds.size.height + scroll.contentInset.bottom;
    HARNESS_CHECK(CGRectGetMaxY(credit.frame) - end < CGRectGetMinY(mic.frame));
    credit.frame = frame;
    credit.text = text;
    mic.hidden = hidden;
    lyrics.extrasHidden = NO;
    [store setObject:previous forKey:row.key];
    SGPrefsChanged();
}

static void checkPadPanelBitmap(UIImageView *bitmap) {
    UIView *holder = bitmap.superview, *proxy = holder.superview, *slot = proxy.superview;
    CGRect full = CGRectMake(0, 0, 275, 275), small = CGRectMake(0, 0, 183, 183);
    [slot.superview setNeedsLayout];
    [slot.superview layoutIfNeeded];
    HARNESS_CHECK(bitmap.window && bitmap.image && SGShownUnder(bitmap, nil) && CGRectEqualToRect(slot.bounds, full));
    HARNESS_CHECK(CGRectEqualToRect([bitmap convertRect:bitmap.bounds toView:slot], full));
    UIImage *original = bitmap.image;
    bitmap.image = solid(UIColor.redColor);
    holder.translatesAutoresizingMaskIntoConstraints = NO;
    NSArray<NSLayoutConstraint *> *pins = @[
        [holder.leftAnchor constraintEqualToAnchor:proxy.leftAnchor],
        [holder.topAnchor constraintEqualToAnchor:proxy.topAnchor],
        [holder.widthAnchor constraintEqualToConstant:183],
        [holder.heightAnchor constraintEqualToConstant:183],
    ];
    [NSLayoutConstraint activateConstraints:pins];
    [proxy layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(holder.frame, full) && CGRectEqualToRect(bitmap.frame, full));
    for (UIView *part in @[holder, bitmap]) {
        part.bounds = small;
        part.center = CGPointMake(91.5, 91.5);
        HARNESS_CHECK(CGRectEqualToRect(part.frame, full));
        part.frame = small;
        HARNESS_CHECK(CGRectEqualToRect([bitmap convertRect:bitmap.bounds toView:slot], full));
    }
    checkCoverPixel(slot.layer, CGPointMake(259, 137), 255, 0, 0, @"iPad right edge after Encore resets");
    checkCoverPixel(slot.layer, CGPointMake(137, 259), 255, 0, 0, @"iPad bottom edge after Encore resets");
    for (NSLayoutConstraint *pin in pins) HARNESS_CHECK(pin.active);
    [NSLayoutConstraint deactivateConstraints:pins];
    holder.translatesAutoresizingMaskIntoConstraints = YES;
    bitmap.image = original;

    UIView *otherProxy = [[proxy.class alloc] initWithFrame:full];
    UIView *otherHolder = box(otherProxy, holder.class, full, @"Encore.ImageView");
    UIView *otherBitmap = box(otherHolder, UIImageView.class, full, nil);
    otherHolder.frame = small;
    otherBitmap.frame = small;
    HARNESS_CHECK(CGRectEqualToRect(otherHolder.frame, small) && CGRectEqualToRect(otherBitmap.frame, small));
}

static void checkQueueColumnCover(UIView *overlay, UIView *host) {
    extern void SGRHarnessReport(SPTPlayerState *state);
    UIImageView *image = [overlay valueForKey:@"cover"];
    UIView *sleeve = image.superview;
    HARNESS_CHECK(image.window && image.image && SGShownUnder(image, nil));
    CGRect full = [image convertRect:image.bounds toView:host];
    HARNESS_CHECK(full.size.width == sleeve.bounds.size.width && image.layer.cornerRadius == 12);
    SGModRow *size = nil, *shape = nil;
    for (SGModSection *section in SGRPlayerSheetSections(^SGModPage *{ return nil; })) {
        for (SGModRow *row in section.rows) {
            if ([row.searchIdentifier isEqual:SGRKeyPlayerCoverSize]) size = row;
            if ([row.searchIdentifier isEqual:SGRKeyPlayerCoverShape]) shape = row;
        }
    }
    HARNESS_CHECK(size && shape && size.visible() && shape.visible());
    void (^checkSleeve)(CGFloat, CGFloat, CGFloat) = ^(CGFloat share, CGFloat alpha, CGFloat radius) {
        [CATransaction flush];
        HARNESS_AWAIT(!sleeve.layer.animationKeys.count && !image.layer.animationKeys.count &&
                      image.layer.presentationLayer && image.layer.presentationLayer.cornerRadius == radius &&
                      fabs(sleeve.layer.presentationLayer.frame.size.width - full.size.width * share) < 0.1 &&
                      fabs(sleeve.layer.presentationLayer.opacity - alpha) < 0.01);
        CALayer *drawn = image.layer.presentationLayer;
        HARNESS_CHECK(image.layer.cornerRadius == radius && drawn && drawn.cornerRadius == radius);
        CGRect frame = [drawn convertRect:drawn.bounds toLayer:host.layer.presentationLayer];
        HARNESS_CHECK(SGRPlayerQueueSideShown() && image.image && SGShownUnder(image, nil));
        HARNESS_CHECK(fabs(frame.size.width - full.size.width * share) < 0.1 && fabs(frame.size.height - full.size.height * share) < 0.1);
        HARNESS_CHECK(fabs(CGRectGetMidX(frame) - CGRectGetMidX(full)) < 0.1 &&
                      fabs(CGRectGetMidY(frame) - CGRectGetMidY(full)) < 0.1);
    };
    void (^pause)(BOOL) = ^(BOOL paused) {
        SPTPlayerState *state = SGPlayerState();
        [state setValue:@(paused) forKey:@"isPaused"];
        [state setValue:@(!paused) forKey:@"isPlaying"];
        SGRHarnessReport(state);
    };
    size.setNumber(80);
    shape.setSegmentIndex(1);
    checkSleeve(0.8, 1, 0);
    pause(YES);
    checkSleeve(0.584, 1, 0);
    SGRHarnessSetReduceMotion(YES);
    checkSleeve(0.8, 0.75, 0);
    SGRHarnessSetReduceMotion(NO);
    checkSleeve(0.584, 1, 0);
    pause(NO);
    checkSleeve(0.8, 1, 0);
    size.setNumber(100);
    shape.setSegmentIndex(0);
    checkSleeve(1, 1, 12);
}

- (void)runAdaptiveChecks {
    extern BOOL HarnessLyricsMoving(void);
    BOOL checkCompactHeader = !getenv("HARNESS_NO_LYRICS");
    BOOL checkLandscapeBadge = getenv("HARNESS_LANDSCAPE") != NULL;
    __block CGRect originalHost, originalBand;
    __block UIUserInterfaceSizeClass originalWidthClass;
    __block UIView *compactOverlay;
    __block id previousHide;
    __block UIView *expandHolder;
    runScript(@[
        @[^BOOL {
            return SGRNowPlayingArtwork(NULL, NULL) != nil;
        }, ^{
            [self layOut];
            [self layOut];
            BOOL wide = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad && !getenv("HARNESS_COMPACT");
            UIView *bottom = SGRFindByIdentifier(self->_host, @"npv.bottomStackView", NULL);
            if (!wide) {
                HARNESS_CHECK(!SGRPlayerTwoColumns());
                HARNESS_CHECK(fabs(bottom.frame.size.width - self->_host.bounds.size.width) < 1);
                HARNESS_CHECK(!SGRPlayerLyricsOpen());
                if (getenv("HARNESS_COMPACT") && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad)
                    checkPadPanelBitmap(self->_cover);
            } else {
                HARNESS_CHECK(SGRPlayerTwoColumns());
                HARNESS_CHECK(getenv("HARNESS_NO_LYRICS") ? SGRPlayerQueueSideShown() : SGRPlayerLyricsOpen());
                UIView *overlay = firstOfClass(self->_host, @"SGRPlayerLyricsOverlay");
                UIView *stage = [overlay valueForKey:@"stage"], *cover = [overlay valueForKey:@"thumb"];
                CGRect art = [cover convertRect:cover.bounds toView:self->_host];
                CGRect side = [stage convertRect:stage.bounds toView:self->_host];
                CGRect controls = [bottom convertRect:bottom.bounds toView:self->_host];
                BOOL rtl = getenv("HARNESS_RTL") != NULL;
                HARNESS_CHECK(art.size.width >= 72 && fabs(art.size.width - art.size.height) < 1);
                HARNESS_CHECK(CGRectGetMaxY(art) <= CGRectGetMinY(controls));
                HARNESS_CHECK(rtl ? CGRectGetMaxX(side) <= CGRectGetMinX(controls) :
                                   CGRectGetMaxX(controls) <= CGRectGetMinX(side));
                HARNESS_CHECK(CGRectContainsRect(self->_host.bounds, side));
                HARNESS_CHECK(CGRectContainsRect(self->_host.bounds, art));
                HARNESS_CHECK(CGRectContainsRect(self.window.rootViewController.view.bounds, self->_host.frame));
                HARNESS_CHECK([self->_host.accessibilityElements indexOfObject:bottom] <
                              [self->_host.accessibilityElements indexOfObject:overlay]);
                SGRGlyphButton *queue = (id)SGRFindByIdentifier(self->_host, @"retrine.player.queue", NULL);
                HARNESS_CHECK(queue && queue.accessibilityLabel.length && queue.bounds.size.width >= 44);
                queue.onTap();
                HARNESS_CHECK(SGRPlayerQueueSideShown());
                UITableView *list = (id)SGRFindByIdentifier(stage, @"retrine.queue", NULL);
                HARNESS_CHECK(list && list.window && list.bounds.size.height > 100);
                HARNESS_CHECK([list numberOfSections] > 0);
                if (getenv("HARNESS_NO_LYRICS")) checkQueueColumnCover(overlay, self->_host);
                SGRPlayerToggleLyrics();
                HARNESS_CHECK(getenv("HARNESS_NO_LYRICS") ? SGRPlayerQueueSideShown() : SGRPlayerLyricsOpen());
                if (!getenv("HARNESS_NO_LYRICS")) {
                    SGModRow *background = SGRLyricsBackgroundRow();
                    background.chosen(2);
                    HARNESS_CHECK(SGRPlayerTwoColumns() && SGRPlayerField().fullBleedBackdrop);
                    queue.onTap();
                    HARNESS_CHECK(!SGRPlayerField().fullBleedBackdrop);
                    SGRPlayerToggleLyrics();
                    HARNESS_CHECK(SGRPlayerField().fullBleedBackdrop);
                    background.chosen(0);
                    HARNESS_AWAIT(stage.subviews.count == 1 && !list.window && stage.subviews.firstObject.alpha == 1);
                    HARNESS_CHECK(!(queue.accessibilityTraits & UIAccessibilityTraitSelected) && stage.userInteractionEnabled);
                }
                // Spotify hides the outgoing cover cell while rebuilding a resized page.
                // Restoration must not depend on finding that hidden page again.
                self->_tilt.hidden = YES;
                self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
                [self layOut];
                HARNESS_CHECK(!SGRPlayerTwoColumns() && !overlay.superview);
                HARNESS_CHECK(self->_covers.alpha == 1);
                HARNESS_CHECK(fabs(bottom.frame.size.width - self->_host.bounds.size.width) < 1);
                self->_tilt.hidden = NO;
                [self layOut];
                CGRect fullHost = self->_host.frame;
                CGRect resizedHost = fullHost;
                resizedHost.size.width += 40;
                self->_host.frame = resizedHost;
                CGRect band = SGRPlayerArtworkAreaIn(self->_host);
                CGRect header = [self->_units[0].view convertRect:self->_units[0].view.bounds toView:self->_host];
                HARNESS_CHECK(!CGRectIsNull(band) && CGRectGetMinY(band) >= CGRectGetMaxY(header));
                HARNESS_CHECK(SGRFindByIdentifier(self->_units[0].view, @"now-playing-minimize-button", NULL).alpha == 0);
                HARNESS_CHECK(SGRFindByIdentifier(self->_units[0].view, @"Context menu", NULL).alpha == 0);
                self->_host.frame = fullHost;
                CGRect singleControls = bottom.frame;
                self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassRegular;
                [self layOut];
                [self layOut];
                HARNESS_CHECK(SGRPlayerTwoColumns());
                if (getenv("HARNESS_SHRINK")) {
                    CGRect fullHost = self->_host.frame;
                    // A short, regular-width window leaves no artwork band over Spotify's control units.
                    CGRect shortHost = fullHost;
                    shortHost.size.height = 480;
                    self->_host.frame = shortHost;
                    CGRect singleColumn = CGRectMake(0, 140, fullHost.size.width, 280);
                    bottom.frame = singleColumn;
                    [self layOut];
                    HARNESS_CHECK(self.window.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular);
                    HARNESS_CHECK(!SGRPlayerTwoColumns() && !overlay.superview && !SGRPlayerLyricsOpen());
                    if (!CGRectEqualToRect(bottom.frame, singleColumn)) {
                        HARNESS_FAIL(@"shrunken controls %@, expected %@", NSStringFromCGRect(bottom.frame), NSStringFromCGRect(singleColumn));
                    }
                    HARNESS_CHECK(self->_covers.alpha == 1);
                    [self layOut];
                    HARNESS_CHECK(CGRectEqualToRect(bottom.frame, singleColumn) && !overlay.superview);
                    self->_host.frame = fullHost;
                    bottom.frame = singleControls;
                    [self layOut];
                    HARNESS_CHECK(SGRPlayerTwoColumns());
                    NSLog(@"[harness] regular-width shrink restores single-column frames: PASS");
                    UIView *host = self->_host;
                    NSString *identifier = bottom.accessibilityIdentifier;
                    bottom.accessibilityIdentifier = nil;
                    UIView *pinned = box(host, UIStackView.class, singleControls, identifier);
                    pinned.translatesAutoresizingMaskIntoConstraints = NO;
                    NSLayoutConstraint *left = [pinned.leftAnchor constraintEqualToAnchor:host.leftAnchor];
                    NSLayoutConstraint *right = [pinned.rightAnchor constraintEqualToAnchor:host.rightAnchor];
                    [NSLayoutConstraint activateConstraints:@[
                        left, right, [pinned.topAnchor constraintEqualToAnchor:host.topAnchor constant:singleControls.origin.y],
                        [pinned.heightAnchor constraintEqualToConstant:singleControls.size.height]
                    ]];
                    [self layOut];
                    HARNESS_CHECK(!left.active && !right.active && pinned.bounds.size.width < singleControls.size.width);
                    self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
                    [self layOut];
                    HARNESS_CHECK(left.active && right.active && fabs(pinned.bounds.size.width - singleControls.size.width) < 1);
                    self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassRegular;
                    [self layOut];
                    HARNESS_CHECK(!left.active && !right.active);
                    NSLayoutConstraint *width = nil;
                    for (NSLayoutConstraint *constraint in pinned.constraints)
                        if (constraint.firstAttribute == NSLayoutAttributeWidth) width = constraint;
                    HARNESS_CHECK(width.active);
                    [pinned removeFromSuperview];
                    __weak UIView *missing;
                    __weak NSLayoutConstraint *saved;
                    @autoreleasepool {
                        UIView *replacement = box(host, UIStackView.class, singleControls, identifier);
                        missing = replacement;
                        replacement.translatesAutoresizingMaskIntoConstraints = NO;
                        NSLayoutConstraint *original = [replacement.widthAnchor constraintEqualToAnchor:host.widthAnchor];
                        saved = original;
                        [NSLayoutConstraint activateConstraints:@[
                            original, [replacement.leftAnchor constraintEqualToAnchor:host.leftAnchor],
                            [replacement.topAnchor constraintEqualToAnchor:host.topAnchor constant:singleControls.origin.y],
                            [replacement.heightAnchor constraintEqualToConstant:singleControls.size.height]
                        ]];
                        [self layOut];
                        HARNESS_CHECK(!left.active && !right.active && !width.active);
                        HARNESS_CHECK(replacement.bounds.size.width < singleControls.size.width);
                        host.accessibilityElements = nil;
                        [replacement removeFromSuperview];
                    }
                    HARNESS_CHECK(!missing && saved);
                    self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
                    [self layOut];
                    HARNESS_CHECK(!SGRPlayerTwoColumns() && !saved);
                    bottom.accessibilityIdentifier = identifier;
                    self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassRegular;
                    [self layOut];
                    HARNESS_CHECK(SGRPlayerTwoColumns() && bottom.bounds.size.width < singleControls.size.width);
                }
                NSLog(@"[harness] adaptive frames: artwork %@ controls %@ side %@", NSStringFromCGRect(art),
                      NSStringFromCGRect(controls), NSStringFromCGRect(side));
            }
        }],
        // Issue #24: turned to landscape, the iPad player keeps its time row, and the audio quality badge for a song
        // Spotify reports High shows between the times, apart from the tap to seek, and opens its details.
        @[@0, ^{
            if (!checkLandscapeBadge) return;
            HARNESS_CHECK(UIInterfaceOrientationIsLandscape(self.window.windowScene.interfaceOrientation));
            UIViewController *durationUnit = self->_units[2];
            UIView *unit = durationUnit.view;
            NSArray<UILabel *> *labels;
            UISlider *slider = spotifyBar(unit, &labels);
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyPlayerAudioQuality];
            SGAudioQualitySettingChanged();
            SPTPlayerState *state = SGPlayerState();
            SGRHarnessQuality *quality = [SGRHarnessQuality new];
            quality.bitrateLevel = 3;
            quality.strategy = 1;
            [state setValue:quality forKey:@"playbackQuality"];
            extern void SGRHarnessReport(SPTPlayerState *state);
            SGRHarnessReport(state);
            [durationUnit viewDidLayoutSubviews];
            UIView *badge = SGAudioQualityShownBadge(unit);
            if (!badge) HARNESS_FAIL(@"no audio quality badge in the landscape %.0fpt time row", unit.bounds.size.width);
            CGRect take = labels.firstObject.superview.frame, remaining = labels.lastObject.superview.frame;
            HARNESS_CHECK(CGRectGetMinX(badge.frame) - CGRectGetMaxX(take) >= 7.5 && CGRectGetMinX(remaining) - CGRectGetMaxX(badge.frame) >= 7.5);
            // The badge reaches below the unit, over the controls' unit: its tap is on the view holding both, which a
            // touch on the badge reaches, and the top of the badge, inside the unit, does not seek while beside it does.
            UIGestureRecognizer *tap = [badge valueForKey:@"tap"];
            CGPoint onBadge = [self.window convertPoint:badge.center fromView:unit];
            HARNESS_CHECK(tap.view == unit.superview && [[self.window hitTest:onBadge withEvent:nil] isDescendantOfView:tap.view]);
            CGFloat top = CGRectGetMinY(badge.frame) + 2;
            HARNESS_CHECK(top < CGRectGetMaxY(unit.bounds));
            HARNESS_CHECK(!SGRSeekTapLands(unit, slider, CGPointMake(badge.center.x, top)));
            HARNESS_CHECK(SGRSeekTapLands(unit, slider, CGPointMake(CGRectGetMinX(badge.frame) - 6, top)));
            NSLog(@"[harness] landscape badge %@ (%@) between times %@ and %@", NSStringFromCGRect(badge.frame), badge.accessibilityLabel,
                  NSStringFromCGRect(take), NSStringFromCGRect(remaining));
            HARNESS_CHECK([badge accessibilityActivate]);
        }],
        @[^BOOL {
            return !checkLandscapeBadge
                || [self.window.rootViewController.presentedViewController isKindOfClass:NSClassFromString(@"SGAudioQualityPanel")];
        }, ^{
            if (!checkLandscapeBadge) return;
            [self.window.rootViewController dismissViewControllerAnimated:NO completion:nil];
            [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlayerAudioQuality];
            SGAudioQualitySettingChanged();
        }],
        @[@0, ^{
            if (!checkCompactHeader) return;
            originalHost = self->_host.frame;
            UIView *band = self->_tilt.superview.superview;
            originalBand = band.frame;
            originalWidthClass = self.window.traitCollection.horizontalSizeClass;
            self.window.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
            CGRect compact = originalHost;
            compact.size.width = MIN(compact.size.width, 375);
            self->_host.frame = compact;
            if (getenv("HARNESS_COMPACT")) {
                // The settled side panel keeps its expand button even after close and more go.
                UIViewController *unit = self->_units[0];
                expandHolder = box(unit.view, UIView.class, CGRectMake(12, 0, 48, 48), nil);
                box(expandHolder, UIButton.class, expandHolder.bounds, nil);
                expandHolder.alpha = 0;
                [unit viewDidLayoutSubviews];
                HARNESS_CHECK(SGRPlayerLiveRowBottomIn(self->_host) == -CGFLOAT_MAX);
                expandHolder.alpha = 1;
                [unit viewDidLayoutSubviews];
                CGRect row = [unit.view convertRect:unit.view.bounds toView:self->_host];
                HARNESS_CHECK(SGRPlayerLiveRowBottomIn(self->_host) == CGRectGetMaxY(row));
            } else {
                // During resizing the artwork band can still begin above the stationary header.
                CGRect staleBand = originalBand;
                staleBand.origin.y = 0;
                band.frame = staleBand;
            }
            [self layOut];
            HARNESS_CHECK(!SGRPlayerTwoColumns() && !SGRPlayerLyricsOpen());
            // A slow first frame can outlast the idle fade; measure the header with controls visible.
            previousHide = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLyricsAutoHide];
            SGSetInt(SGRKeyLyricsAutoHide, SGRLyricsHideOff);
            SGRPlayerToggleLyrics();
            compactOverlay = firstOfClass(self->_host, @"SGRPlayerLyricsOverlay");
            HARNESS_CHECK(SGRPlayerLyricsOpen() && compactOverlay.superview == self->_host);
        }],
        @[^BOOL {
            if (!checkCompactHeader) return YES;
            UIView *thumb = [compactOverlay valueForKey:@"thumb"], *stage = [compactOverlay valueForKey:@"stage"];
            // The last drawn frame can precede the completion that hands scrolling back to the queue.
            return !HarnessLyricsMoving() && thumb.layer.presentationLayer && !thumb.layer.animationKeys.count &&
                   stage.layer.presentationLayer.opacity > 0.99;
        }, ^{
            if (!checkCompactHeader) return;
            UIView *thumb = [compactOverlay valueForKey:@"thumb"];
            CALayer *drawn = thumb.layer.presentationLayer, *host = self->_host.layer.presentationLayer;
            HARNESS_CHECK(drawn && host && drawn.opacity > 0.99);
            CGRect thumbnail = [drawn convertRect:drawn.bounds toLayer:host];
            UIView *header = self->_units[0].view;
            CGRect headerFrame = [header convertRect:header.bounds toView:self->_host];
            if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
                // A phone's header row is put away for the grabber: the thumbnail stands 22 pt under the grabber, as
                // the Music app's collapsed artwork does (issue #95), over the band behind the row. Drawn, it is within
                // the half point the thumbnail's transform rounds its move to.
                UIView *pill = [firstOfClass(self->_host, @"SGRPlayerGrabber") valueForKey:@"pill"];
                HARNESS_CHECK(pill.window);
                CGRect grabber = [pill convertRect:pill.bounds toView:self->_host];
                if (fabs(CGRectGetMinY(thumbnail) - CGRectGetMaxY(grabber) - 22) > 0.5)
                    HARNESS_FAIL(@"compact lyrics thumbnail %@ is %.1f pt under the grabber %@, expected 22", NSStringFromCGRect(thumbnail),
                                 CGRectGetMinY(thumbnail) - CGRectGetMaxY(grabber), NSStringFromCGRect(grabber));
                NSLog(@"[harness] rendered compact lyrics thumbnail %@ 22 pt under the grabber %@", NSStringFromCGRect(thumbnail),
                      NSStringFromCGRect(grabber));
                checkMicFade([compactOverlay valueForKey:@"madeLyrics"]);
            } else {
                if (CGRectGetMinY(thumbnail) < CGRectGetMaxY(headerFrame))
                    HARNESS_FAIL(@"compact lyrics thumbnail %@ overlaps header %@", NSStringFromCGRect(thumbnail), NSStringFromCGRect(headerFrame));
                NSLog(@"[harness] rendered compact lyrics thumbnail %@ below header %@", NSStringFromCGRect(thumbnail), NSStringFromCGRect(headerFrame));
            }
            if (expandHolder) {
                SGRPlayerToggleQueuePage();
            } else {
                SGRPlayerToggleLyrics();
            }
        }],
        @[^BOOL {
            if (!expandHolder) return YES;
            // The queue enters the window before the outgoing lyrics fade and the thumbnail can ride the list.
            UIView *stage = [compactOverlay valueForKey:@"stage"];
            UIView *page = stage.subviews.firstObject;
            return stage.subviews.count == 1 && !stage.layer.animationKeys.count &&
                   !page.layer.animationKeys.count && page.layer.presentationLayer.opacity > 0.99;
        }, ^{
            if (!expandHolder) return;
            UITableView *list = (id)SGRFindByIdentifier(compactOverlay, @"retrine.queue", NULL);
            HARNESS_CHECK(SGRPlayerQueueShown() && list.window);
            [list layoutIfNeeded];
            UIView *thumb = [compactOverlay valueForKey:@"thumb"], *header = self->_units[0].view;
            CGRect rest = [thumb convertRect:thumb.bounds toView:self->_host];
            CGRect headerFrame = [header convertRect:header.bounds toView:self->_host];
            CGFloat clearance = CGRectGetMinY(rest) - CGRectGetMaxY(headerFrame);
            HARNESS_CHECK(clearance >= 0 && thumb.alpha == 1);
            list.contentOffset = CGPointMake(0, list.contentOffset.y + clearance + 1);
            HARNESS_CHECK(thumb.alpha == 0);
            SGRPlayerToggleQueuePage();
        }],
        @[^BOOL {
            return !checkCompactHeader || !compactOverlay.superview;
        }, ^{
            if (!checkCompactHeader) return;
            [NSUserDefaults.standardUserDefaults setObject:previousHide forKey:SGRKeyLyricsAutoHide];
            SGPrefsChanged();
            [expandHolder removeFromSuperview];
            self->_host.frame = originalHost;
            self->_tilt.superview.superview.frame = originalBand;
            self.window.traitOverrides.horizontalSizeClass = originalWidthClass;
            [self layOut];
            [self layOut];
        }],
        @[^BOOL {
            if (!SGRPlayerTwoColumns() || SGRPlayerQueueSideShown()) return YES;
            UIView *overlay = firstOfClass(self->_host, @"SGRPlayerLyricsOverlay");
            UIView *lyrics = [overlay valueForKey:@"madeLyrics"];
            CALayer *drawn = lyrics.layer.presentationLayer;
            return drawn && drawn.opacity > 0.99 && lyricsMenuIn([overlay valueForKey:@"stage"]) != nil;
        }, ^{
            if (SGRPlayerTwoColumns()) {
                CGRect safe = self.window.safeAreaLayoutGuide.layoutFrame;
                UIView *footer = self->_units[5].view;
                CGRect row = [footer convertRect:footer.bounds toView:self.window];
                if (!CGRectContainsRect(safe, row)) HARNESS_FAIL(@"footer %@ outside window safe area %@", NSStringFromCGRect(row), NSStringFromCGRect(safe));
                UIView *overlay = firstOfClass(self->_host, @"SGRPlayerLyricsOverlay");
                UIView *stage = [overlay valueForKey:@"stage"];
                CGRect side = [stage convertRect:stage.bounds toView:self.window];
                HARNESS_CHECK(CGRectContainsRect(safe, side));
                if (SGRPlayerLyricsOpen()) {
                    UIButton *options = lyricsMenuIn(stage);
                    HARNESS_CHECK(options != nil && options.accessibilityLabel.length > 0);
                    CGRect frame = [options convertRect:options.bounds toView:self.window];
                    HARNESS_CHECK(CGRectContainsRect(side, frame) && CGRectContainsRect(safe, frame));
                    HARNESS_CHECK(!CGRectIntersectsRect(row, frame));
                }
                NSLog(@"[harness] safe footer %@ lyrics column %@", NSStringFromCGRect(row), NSStringFromCGRect(side));
            }
            NSLog(@"[harness] adaptive checks: PASS");
            fflush(stdout);
        }]
    ], 0);
}
