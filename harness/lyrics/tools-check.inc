#import "Redesigned/Player/PlayerLyricLine.h"

extern BOOL SGHarnessLooking, SGHarnessMissing, SGHarnessOffer;
extern NSString *SGHarnessImported, *SGHarnessOfferTrack;
extern NSString *SGHarnessCompletedLookup;
extern BOOL SGHarnessOfflineRead;
extern BOOL SGRPlayerLyricsAvailable(void);
extern NSNotificationName const SGRKaraokeLoadingDidChange;
extern void (^SGHarnessRetryLyrics)(NSString *);

static UIButton *toolNamed(UIView *view, NSString *title) {
    if (view.hidden) return nil;
    if ([view isKindOfClass:UIButton.class]) {
        UIButton *button = (UIButton *)view;
        if ([button.configuration.title isEqual:title] || [button.currentTitle isEqual:title]) return button;
    }
    for (UIView *child in view.subviews) {
        UIButton *button = toolNamed(child, title);
        if (button) return button;
    }
    return nil;
}

static void subtitleChecks(void) {
    SGKaraokeLine *line = sungLine(0, @"별");
    SGKaraokeLine *generated = sungLine(0, @"byeol");
    check(!SGRPlayerLineReading(line, nil, YES) && !SGRPlayerLineReading(line, generated, NO),
          @"cover line omits unavailable or disabled pronunciation");
    check([SGRPlayerLineReading(line, generated, YES) isEqual:@"byeol"], @"cover line accepts the prepared reading");
    line.pronunciation = sungLine(0, @"  byul  ");
    NSString *reading = SGRPlayerLineReading(line, generated, YES);
    UIFont *font = [UIFont systemFontOfSize:15];
    check([SGRPlayerLineSubtitle(@"star", reading, 300, font) isEqual:@"star · byul"],
          @"cover line fits translation and trimmed source reading on one row");
    check([SGRPlayerLineSubtitle(@"star", reading, 35, font) isEqual:@"star"],
          @"a narrow slot keeps the translation rather than cutting it off for pronunciation");
    CGFloat secondary = 18;
    check(SGRPlayerCompactRows(60, 22, &secondary) == 2 && secondary == 0,
          @"cover floor and two lyric rows take precedence over the reading");
    line.pronunciation = sungLine(0, @"별!");
    check(!SGRPlayerLineReading(line, nil, YES), @"a reading repeating the lyric is not drawn");
}

static void translationStyleChecks(void) {
    SGRLyricsTextLook saved = SGRLyricsTextLookOf(SGRLyricsTextTranslation);
    SGRSetLyricsTextLook(SGRLyricsTextTranslation, SGRLyricsTextLookDefault(SGRLyricsTextTranslation));
    SGRKaraokeStyle *(^style)(BOOL) = ^SGRKaraokeStyle *(BOOL spoken) {
        return [[SGRKaraokeStyle alloc] initWithSize:34 order:@[@0,@1,@2] pronunciation:spoken translation:YES romanised:NO];
    };
    SGRKaraokeStyle *solo = style(NO), *both = style(YES);
    check([solo.translation isEqual:[UIFont systemFontOfSize:21 weight:UIFontWeightSemibold]] &&
          solo.translationDim == 0.4 && solo.translationLit == 0.7,
          @"a sole translation is semibold 21 under 34 pt lyrics and brighter waiting and sung");
    check(both.pronunciation.pointSize == 23 && both.translation.pointSize == 18 &&
          both.translationDim == 0.35 && both.translationLit == 0.6,
          @"pronunciation keeps the translation in the third tier");
    SGRSetLyricsTextLook(SGRLyricsTextTranslation, (SGRLyricsTextLook){115, 0, 80});
    solo = style(NO);
    check([solo.translation isEqual:[UIFont systemFontOfSize:24 weight:UIFontWeightRegular]] &&
          fabs(solo.translationDim - 0.32) < 0.001 && fabs(solo.translationLit - 0.56) < 0.001,
          @"the sole translation follows size, weight and brightness choices");
    SGRSetLyricsTextLook(SGRLyricsTextTranslation, saved);
}

static void toolsChecks(UIWindow *window) {
    subtitleChecks();
    translationStyleChecks();
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = [defaults dictionaryWithValuesForKeys:@[SGRKeyLyricsLook, SGKeyLyricsDelay,
        SGRKeyLyricsTranslation, SGKeyLyricsRomanised, SGRKeyLyricsTextOrder]];
    [defaults removeObjectForKey:SGRKeyLyricsTextOrder];
    [defaults setBool:NO forKey:SGRKeyLyricsTranslation];
    [defaults setBool:NO forKey:SGKeyLyricsRomanised];
    [defaults removeObjectForKey:SGRKeyLyricsLook];
    [defaults setInteger:0 forKey:SGKeyLyricsDelay];
    NSString *track = @"tools";
    SGHarnessPlayingTrack = track;
    SGHarnessStartClock(2050, 0, -1, 0);
    SGKaraokeKeepLines(track, nil);
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 360, 600)];
    view.traitOverrides.displayScale = 2;
    view.sizePlace = SGRLyricsPlacePlayer;
    UIView *loadingWrapper = [UIView new];
    [root.view addSubview:loadingWrapper];
    [root.view addSubview:view];
    [view tick];
    check(view.hidden && !SGRPlayerLyricsAvailable(), @"an unknown lookup is not a confirmed miss");
    __block BOOL loadingChanged = NO;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRKaraokeLoadingDidChange object:view queue:nil
                                                              usingBlock:^(NSNotification *note) { loadingChanged = YES; }];
    SGHarnessLooking = YES;
    [view tick];
    check(!SGRPlayerLyricsAvailable() && loadingChanged && view.hidden && !toolNamed(view, @"Retry"),
          @"pending Spotify lookup does not enable a missing-lyrics action");
    SGHarnessLooking = NO;
    SGHarnessCompletedLookup = track;
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
    check(SGRPlayerLyricsAvailable() && extrasWait(^BOOL {
        return toolNamed(view, @"Retry").enabled && toolNamed(view, @"Import LRC…").enabled;
    }), @"Spotify-only miss enables player recovery without a provider miss or load failure");
    SGHarnessPlayingTrack = @"unresolved";
    [view tick];
    check(!SGRPlayerLyricsAvailable() && view.hidden, @"a completed Spotify miss does not follow a track switch");
    SGHarnessPlayingTrack = track;
    SGHarnessOfflineRead = YES;
    [view tick];
    check(!SGRPlayerLyricsAvailable() && !toolNamed(view, @"Retry"), @"reload suppresses the previous miss during the disk lookup");
    SGHarnessOfflineRead = NO;
    SGHarnessCompletedLookup = nil;
    SGHarnessMissing = YES;
    [view tick];
    UIButton *retry = toolNamed(view, @"Retry");
    check(!view.hidden && retry.enabled, @"confirmed miss offers retry");
    __block NSString *retried;
    SGHarnessRetryLyrics = ^(NSString *key) { retried = key; SGHarnessLooking = YES; };
    loadingChanged = NO;
    [retry sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([retried isEqual:track] && loadingChanged && view.hidden && !toolNamed(view, @"Retry"),
          @"retry requests this song and signals the player's loading overlay without a second retry");
    SGHarnessLooking = SGHarnessMissing = NO;
    SGHarnessRetryLyrics = nil;
    SGKaraokeKeepLines(track, @[sungLine(1000, @"Imported verse")]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
    UIView *(^row)(NSInteger) = ^UIView *(NSInteger i) { return [view valueForKey:@"shown"][@(i)]; };
    check(extrasWait(^BOOL { return [row(0).accessibilityLabel isEqual:@"Imported verse"] && loadingWrapper.alpha == 0; }),
          @"measured imported lyrics cover the player's loading wrapper");
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    UIView *browsed = row(0);
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDidReloadNotification object:@"other"];
    [view tick];
    check([[view valueForKey:@"browsing"] boolValue] && row(0) == browsed && loadingWrapper.alpha == 0,
          @"a different song's reload leaves the browsed import on screen");
    SGKaraokeKeepLines(track, nil);
    SGHarnessLooking = YES;
    loadingChanged = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDidReloadNotification object:track];
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
    check(extrasWait(^BOOL {
        return loadingChanged && view.hidden && loadingWrapper.alpha == 1 &&
               ![view valueForKey:@"tops"] && ![[view valueForKey:@"shown"] count] && ![[view valueForKey:@"browsing"] boolValue];
    }), @"deleting the import clears measured rows and reveals the loading wrapper on the same song");
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    SGHarnessLooking = NO;
    SGKaraokeKeepLines(track, @[sungLine(1000, @"Replacement verse")]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
    check(extrasWait(^BOOL { return [row(0).accessibilityLabel isEqual:@"Replacement verse"] && !view.hidden && loadingWrapper.alpha == 0; }),
          @"replacement lyrics render and cover the loading wrapper again");
    SGKaraokeKeepLines(track, @[]);
    [view tick];
    [toolNamed(view, @"Import LRC…") sendActionsForControlEvents:UIControlEventTouchUpInside];
    UIDocumentPickerViewController *picker = [sg_sheet isKindOfClass:UIDocumentPickerViewController.class] ? (id)sg_sheet : nil;
    SGHarnessPlayingTrack = @"next";
    [picker.delegate documentPicker:picker didPickDocumentsAtURLs:@[[NSURL fileURLWithPath:@"/fixture.lrc"]]];
    check([SGHarnessImported isEqual:track], @"instrumental import links to the song that opened Files even after a skip");
    sg_sheet = nil;
    SGHarnessPlayingTrack = track;
    [toolNamed(view, @"Lyrics source & sync") sendActionsForControlEvents:UIControlEventTouchUpInside];
    sg_sheet.view.traitOverrides.displayScale = 2;
    UIButton *source = toolNamed(sg_sheet.view, @"Lyrics Source");
    check([itemIn(source.menu, @"Imported lyrics").subtitle isEqual:@"fixture.lrc"],
          @"the source panel names the currently linked file");
    UIViewController *panel = sg_sheet;
    [toolNamed(panel.view, @"Import LRC…") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    picker = [sg_sheet isKindOfClass:UIDocumentPickerViewController.class] ? (id)sg_sheet : nil;
    [picker.delegate documentPicker:picker didPickDocumentsAtURLs:@[[NSURL fileURLWithPath:@"/replacement.lrc"]]];
    sg_sheet = panel;
    check([itemIn(source.menu, @"Imported lyrics").subtitle isEqual:@"replacement.lrc"],
          @"the open panel updates the file before another provider answers");
    UIAction *pending = (id)itemIn(source.menu, @"Studio");
    check([SGHarnessOfferTrack isEqual:track] && (pending.attributes & UIMenuElementAttributesDisabled),
          @"sheet asks for live offers and pending sources are unavailable");
    SGHarnessOffer = YES;
    extern NSNotificationName const SGLyricsOffersDidChangeNotification;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsOffersDidChangeNotification object:track];
    UIAction *offer = (id)itemIn(source.menu, @"Studio");
    check(!offer.attributes && tap(offer) && [(UIAction *)itemIn(source.menu, @"Studio") state] == UIMenuElementStateOn,
          @"a live offer becomes selectable and displays its selection");
    check(extrasWait(^BOOL { return [row(0).accessibilityLabel isEqual:@"Studio verse"]; }),
          @"switching away from the linked file displays the other provider");
    UIAction *file = (id)itemIn(source.menu, @"Imported lyrics");
    check([file.subtitle isEqual:@"replacement.lrc"] && !file.attributes && tap(file) &&
          [(UIAction *)itemIn(source.menu, @"Imported lyrics") state] == UIMenuElementStateOn &&
          extrasWait(^BOOL { return [row(0).accessibilityLabel isEqual:@"replacement.lrc"]; }),
          @"selecting Imported after switching providers renders the replacement, not the cached original");
    check(tap(itemIn(source.menu, @"Automatic")) && [(UIAction *)itemIn(source.menu, @"Automatic") state] == UIMenuElementStateOn,
          @"automatic source selection clears the pick");
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    for (NSInteger i = 0; i < 8; i++) [lines addObject:sungLine(i * 1000, @"Verse")];
    lines[2].translation = @"노래 가사";
    SGKaraokeKeepLines(track, lines);
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
    check(extrasWait(^BOOL { return row(2) && row(4) && !view.hidden && !toolNamed(view, @"Retry"); }),
          @"incoming lyrics replace the recovery actions");
    check(CGRectGetMinY(row(2).frame) == 90 && row(4).alpha == 1, @"a tall viewport caps the default anchor at 90 pt and keeps full context");
    HARNESS_AWAIT(row(0) && row(1));
    check(row(0).alpha == 0 && row(1).alpha == 1 && ![view lineUnder:row(0).center],
          @"a clipped earlier verse leaves as a whole and is not a seek target");
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    check(row(0).alpha == 1, @"hand browsing restores earlier verses");
    [view followSong];
    view.anchorTop = 100;
    [view layoutIfNeeded];
    check(CGRectGetMinY(row(2).frame) == 100, @"untouched player honors the host anchor");
    CAGradientLayer *mask = (id)scroll.layer.mask;
    CGFloat height = view.bounds.size.height;
    check(fabs(mask.locations[0].doubleValue * height - 12) < 0.01 && fabs(mask.locations[1].doubleValue * height - 36) < 0.01,
          @"player lyrics start fading in 12 points below the collapsed cover and finish at 36");
    UIView *extras = [view valueForKey:@"extrasBox"];
    check(!extras.hidden && fabs(mask.locations[3].doubleValue * height - CGRectGetMinY(extras.frame) + 8) < 0.01,
          @"lyrics are fully clear eight points above the player controls");
    view.extrasHidden = YES;
    check(mask.locations[3].doubleValue == 1 && CGRectGetMinY(row(2).frame) == 100,
          @"tucking the player controls frees their strip without moving the active lyric");
    view.extrasHidden = NO;
    CGFloat (^baseline)(void) = ^CGFloat {
        UILabel *label = extrasLabel(row(2), @"Verse");
        return [label convertPoint:CGPointMake(0, label.font.ascender) toView:view].y;
    };
    CGFloat resting = baseline();
    SGRSetLyricsTextShown(SGRLyricsTextTranslation, YES);
    check(extrasWait(^BOOL { return extrasLabel(row(2), @"노래 가사") != nil; }) && resting > 0 && baseline() == resting,
          @"adding a sole translation leaves the active lyric baseline unchanged");
    SGRSetLyricsTextShown(SGRLyricsTextTranslation, NO);
    check(extrasWait(^BOOL { return row(2) && !extrasLabel(row(2), @"노래 가사"); }) && baseline() == resting,
          @"removing a sole translation preserves the same baseline");
    SGRLyricsLook look = SGRLyricsLookNow();
    look.anchor = SGRLyricsAnchorCenter;
    look.context = SGRLyricsContextCompact;
    SGRSetLyricsLook(look, nil);
    check(extrasWait(^BOOL {
        return row(4) && fabs(CGRectGetMidY(row(2).frame) - 300) < 2 && row(3).alpha == 1 && row(4).alpha < 1;
    }), @"center and one neighboring line apply live");
    look.anchor = SGRLyricsAnchorTop;
    look.context = SGRLyricsContextBalanced;
    SGRSetLyricsLook(look, nil);
    check(extrasWait(^BOOL {
        return CGRectGetMinY(row(2).frame) == 60 && row(5).alpha == 1 && row(6) && row(6).alpha < 1;
    }), @"top and three neighboring lines apply live");
    [toolNamed(sg_sheet.view, @"+100") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(extrasLabel(sg_sheet.view, @"+100 ms") && extrasWait(^BOOL {
        return (row(1).accessibilityTraits & UIAccessibilityTraitSelected) != 0;
    }), @"song offset moves the displayed line back immediately");
    [toolNamed(sg_sheet.view, @"Reset") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(!SGRLyricsSyncSummary(track) && extrasWait(^BOOL {
        return (row(2).accessibilityTraits & UIAccessibilityTraitSelected) != 0;
    }), @"reset restores the playback line");
    [view removeFromSuperview];
    SGKaraokeKeepLines(track, @[]);
    UIView *native = [UIView new];
    [root.view addSubview:native];
    SGRKaraokeView *page = [[SGRKaraokeView alloc] initWithFrame:view.frame];
    page.nativeLyricsFallback = YES;
    page.traitOverrides.displayScale = 2;
    [root.view addSubview:page];
    [page tick];
    check(page.hidden && native.alpha == 1, @"native full screen keeps its own lyrics when the keeper has none");
    [page removeFromSuperview];
    [native removeFromSuperview];
    sg_sheet = nil;
    SGHarnessPlayingTrack = nil;
    for (NSString *key in saved)
        if (saved[key] == NSNull.null) [defaults removeObjectForKey:key];
        else [defaults setObject:saved[key] forKey:key];
}
