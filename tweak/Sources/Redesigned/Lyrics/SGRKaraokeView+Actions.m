#import "SGRKaraokeViewPrivate.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "WordStudy.h"
#import "MeaningSheet.h"
#import "LyricCardPicker.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Haptics/Haptics.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRTokens.h"

// A tapped line flashes a plate behind it, the Music app's line highlight (ink at 0.08, corners of 16, the
// plate 16 pt out from the line): it comes
// up at once and fades as the line glides to the anchor. It is the line's own box grown by the margin, as the
// Music app's is, so in a song for two voices it is as narrow as the line is.
static const CGFloat kTapPlateAlpha = 0.08, kTapPlateRadius = 16, kTapPlateOut = 16, kTapPlateOutY = 8;
static const NSTimeInterval kTapPlateHold = 0.12, kTapPlateFade = 0.45;

@implementation SGRLyricTap
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    self.press(self.state == UIGestureRecognizerStatePossible && self.numberOfTouches == 1);
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.press(NO);
    [super touchesMoved:touches withEvent:event];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.press(NO);
    [super touchesEnded:touches withEvent:event];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.press(NO);
    [super touchesCancelled:touches withEvent:event];
}
- (void)reset {
    if (self.press) self.press(NO);
    [super reset];
}
@end

@implementation SGRKaraokeView (Actions)

- (SGRKaraokeLineView *)seekRowForTap:(UITapGestureRecognizer *)tap performOtherActions:(BOOL)perform {
    if ([self gestureOverControls:tap]) return nil;
    if (_creditLinks.count && !_credit.hidden
        && CGRectContainsPoint(CGRectInset(_credit.frame, -kCreditSlop, -MAX(kCreditSlop, (44 - _credit.frame.size.height) / 2)),
                               [tap locationInView:_scroll])) {
        if (perform) SGLyricsOpenCreditLinks(_creditLinks, _credit);
        return nil;
    }
    CGPoint point = [self displayedScrollPoint:tap];
    for (SGRKaraokeLineView *view in _shown.allValues) {
        CGRect target = view.bubbleTarget;
        if (!view.alpha || CGRectIsNull(target)) continue;
        CALayer *layer = view.layer.presentationLayer ?: view.layer;
        if (!CGRectContainsPoint(target, [layer convertPoint:point fromLayer:layer.superlayer])) continue;
        if (perform) [self explainLine:view];
        return nil;
    }
    return _plain || _sample ? nil : [self lineUnder:point];
}

- (void)showPress:(BOOL)down {
    [_pressPlate removeFromSuperlayer];
    _pressPlate = nil;
    if (!down || _scroll.dragging) return;
    SGRKaraokeLineView *row = [self seekRowForTap:_tap performOtherActions:NO];
    if (timedVerse(row.line)) _pressPlate = [self plateBehind:row];
}

- (void)clearTapHighlights {
    [self showPress:NO];
    for (CALayer *plate in _flashPlates) [plate removeFromSuperlayer];
    _flashPlates = nil;
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    [self stir];
    SGRKaraokeLineView *view = [self seekRowForTap:tap performOtherActions:YES];
    if (view.activate && view.activate()) [self flashPlateBehind:view];
}

- (void)applyPlateInk:(CALayer *)plate {
    UIColor *ink = playerLyricsPalette(self).primary ?: UIColor.whiteColor;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    plate.backgroundColor = [ink colorWithAlphaComponent:kTapPlateAlpha].CGColor;
    [CATransaction commit];
}

// The plate is the line's own sublayer, under its words, so it rides the glide to the anchor with it.
- (CALayer *)plateBehind:(SGRKaraokeLineView *)view {
    if (!SGFlag(SGRKeyLyricsTapHighlight, YES)) return nil;
    CALayer *plate = [CALayer layer];
    plate.frame = CGRectInset(view.bounds, -kTapPlateOut, -kTapPlateOutY);
    plate.cornerRadius = kTapPlateRadius;
    plate.cornerCurve = kCACornerCurveContinuous;
    [self applyPlateInk:plate];
    [view.layer insertSublayer:plate atIndex:0];
    return plate;
}

- (void)flashPlateBehind:(SGRKaraokeLineView *)view {
    CALayer *plate = [self plateBehind:view];
    if (!plate) return;
    if (!_flashPlates) _flashPlates = [NSHashTable weakObjectsHashTable];
    [_flashPlates addObject:plate];
    plate.opacity = 0;
    CAKeyframeAnimation *flash = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    NSTimeInterval total = kTapPlateHold + kTapPlateFade;
    flash.values = @[@1, @1, @0];
    flash.keyTimes = @[@0, @(kTapPlateHold / total), @1];
    flash.duration = total;
    flash.timingFunctions = @[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
                              [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ [plate removeFromSuperlayer]; }];
    [plate addAnimation:flash forKey:@"flash"];
    [CATransaction commit];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if ([touch.view isDescendantOfView:_empty]) return NO;
    if (recognizer == _tap && self.tapYieldsToHost && self.tapYieldsToHost(touch)) {
        [self showPress:NO];
        return NO;
    }
    return YES;
}

// A tap on a line, or VoiceOver activating it.
- (void)seekToLine:(SGKaraokeLine *)line {
    // The line shows Delay later than the song, so its sound is that much past its start.
    NSInteger delay = SGKaraokeDelayMs();
    SGLog(@"lyrics: tapped the line at %ld-%ld ms, the clock at %.0f ms, read %.1f s ago with the link %@, %ld ms of delay",
          (long)line.start, (long)line.end, _clock, MAX(0, CACurrentMediaTime() - _clockTime), _link ? @"up" : @"down", (long)delay);
    SGKaraokeSeek(line.start + delay);
    SGPlayFeedback(SGFeedbackSkip);
    [self glideTo:line.start];
}

- (void)held:(UILongPressGestureRecognizer *)hold {
    [self stir];
    // Changed and Ended carry on with the line the press opened the menu on: the menu keeps its anchor until it is
    // dismissed, not until the finger moves.
    if (hold.state != UIGestureRecognizerStateBegan || _sample) return;   // a preview is a picture of the page
    [self showPress:NO];
    // The page's own controls take their own touches; a press behind them gets no menu of a line's.
    SGRKaraokeLineView *view = nil;
    if (![self gestureOverControls:hold]) view = [self lineUnder:[self displayedScrollPoint:hold]];
    if (!view || !heldLineText(view.line).length) {
        // A press that offers nothing of its own takes the last menu away rather than leaving it on that line.
        [self letGoOfHeldLine];
        return;
    }
    if (_style.study && SGFlag(SGRKeyLyricsStudy, NO)) {
        NSUInteger offset = _study && CGRectContainsPoint(_study.frame, [self displayedScrollPoint:hold])
            ? [_study sourceOffsetAt:[hold locationInView:_study]] : [view sourceOffsetAt:[hold locationInView:view]];
        if ([self studyLine:view offset:offset]) return;
    }
    [self offerLine:view at:[self convertPoint:[hold locationInView:_scroll] fromView:_scroll]];
}

- (BOOL)studyLine:(SGRKaraokeLineView *)row offset:(NSUInteger)offset {
    UIViewController *top = SGTopController();
    if (!top || !row || ![_shown.allValues containsObject:row] || !SGFlag(SGRKeyLyricsStudy, NO)) return NO;
    UINavigationController *sheet = SGRStudySheet(row, _style, offset);
    if (!sheet) return NO;
    sheet.topViewController.navigationItem.leftBarButtonItem.menu = [self lineMenu:row dismissing:sheet];
    if (row.corrected) SGViewSetRedactsDiagnosticText(sheet.view, YES);
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:!SGRReduceMotion() completion:nil];
    return YES;
}

- (void)offerLine:(SGRKaraokeLineView *)view at:(CGPoint)point {
    // The line is held under this menu's own identifier: a press while this menu is up presents another one, which
    // UIKit does after telling the delegate this one is gone, and that dismissal is not the new line's to answer.
    NSString *key = [[NSUUID UUID] UUIDString];
    _heldLine = view;
    _heldKey = key;
    SGPlayFeedback(SGFeedbackGrab);
    UIEditMenuConfiguration *configuration = [UIEditMenuConfiguration configurationWithIdentifier:key sourcePoint:point];
    configuration.preferredArrowDirection = UIEditMenuArrowDirectionAutomatic;
    [_editMenu presentEditMenuWithConfiguration:configuration];
}

- (CGPoint)displayedScrollPoint:(UIGestureRecognizer *)gesture {
    CGPoint point = [gesture locationInView:_scroll];
    // UIKit converts to the model bounds even while the scroll is springing home.
    CALayer *shown = _scroll.layer.presentationLayer;
    if (shown) point.y += shown.bounds.origin.y - _scroll.bounds.origin.y;
    return point;
}

// The line whose room a touch in the scroll is in: of the lines whose room holds it, the one it is nearest, so a
// line with nothing to say (an empty one) is the one held and not the line beside it.
- (SGRKaraokeLineView *)lineUnder:(CGPoint)point {
    if (_study && CGRectContainsPoint(_study.frame, point)) return _shown[@(_study.index)];
    SGRKaraokeLineView *nearest = nil;
    CGFloat distance = CGFLOAT_MAX;
    for (SGRKaraokeLineView *view in _shown.allValues) {
        if (!view.alpha) continue;
        CALayer *layer = view.layer.presentationLayer ?: view.layer;
        CGRect frame = layer.frame;
        if (!CGRectContainsPoint(CGRectInset(frame, -_margin, -_topsGap / 2), point)) continue;
        CGFloat away = fabs(CGRectGetMidY(frame) - point.y);
        if (away >= distance) continue;
        nearest = view;
        distance = away;
    }
    return nearest;
}

// The meanings of a line, nil for one Genius has not explained.
- (NSArray<SGLyricsMeaning *> *)meaningsOf:(SGRKaraokeLineView *)view {
    NSNumber *index = [_shown allKeysForObject:view].firstObject;
    return index ? _meanings[index] : nil;
}

- (void)explainLine:(SGRKaraokeLineView *)view {
    NSArray<SGLyricsMeaning *> *meanings = [self meaningsOf:view];
    if (!meanings.count) return;
    SGPlayFeedback(SGFeedbackSkip);
    SGRShowMeaningsRedactingQuote(SGKaraokeLineText(view.line), meanings, view.corrected);
}

#pragma mark - the held line's menu

NSString *SGRLyricsShareText(NSString *line, NSString *title, NSString *artist, NSString *trackID, BOOL playing) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (line.length) [lines addObject:line];
    if (title.length) [lines addObject:artist.length ? [NSString stringWithFormat:@"\u2014 %@ \u00B7 %@", title, artist]
                                                     : [NSString stringWithFormat:@"\u2014 %@", title]];
    // The link goes with the song it names: an episode's, a podcast's or a local file's has none of its own here.
    if (playing && [trackID hasPrefix:@"spotify:track:"]) {
        [lines addObject:[@"https://open.spotify.com/track/" stringByAppendingString:[trackID substringFromIndex:@"spotify:track:".length]]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

// Copy, Share, Share as Card, Edit and, where the line has one already, Meaning: the system's edit menu on the held
// line, and the same as VoiceOver's actions on the line (markMeaning:). Nothing here asks any source for anything.
- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction menuForConfiguration:(UIEditMenuConfiguration *)configuration
                suggestedActions:(NSArray<UIMenuElement *> *)suggestedActions {
    return [self lineMenu:[self lineOfConfiguration:configuration] dismissing:nil];
}

- (UIMenu *)lineMenu:(SGRKaraokeLineView *)view dismissing:(UIViewController *)sheet {
    NSString *text = view ? heldLineText(view.line) : nil;
    if (!text.length) return [UIMenu menuWithChildren:@[]];
    __weak UIViewController *weakSheet = sheet;
    void (^perform)(dispatch_block_t) = ^(dispatch_block_t action) {
        UIViewController *controller = weakSheet;
        if (controller) [controller dismissViewControllerAnimated:!SGRReduceMotion() completion:action];
        else action();
    };
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    NSArray<SGLyricsMeaning *> *meanings = [self meaningsOf:view];
    if (meanings.count) {
        BOOL redact = view.corrected;
        [items addObject:[UIAction actionWithTitle:SGL(@"settings.lyrics.hold.meaning", @"Meaning") image:nil identifier:nil
                                           handler:^(UIAction *action) { perform(^{ SGRShowMeaningsRedactingQuote(text, meanings, redact); }); }]];
    }
    [items addObject:[UIAction actionWithTitle:SGL(@"settings.lyrics.hold.copy", @"Copy") image:nil identifier:nil
                                       handler:^(UIAction *action) { perform(^{ [self copyLine:text]; }); }]];
    __weak SGRKaraokeView *weakSelf = self;
    [items addObject:[UIAction actionWithTitle:SGL(@"settings.lyrics.hold.share", @"Share") image:nil identifier:nil
                                       handler:^(UIAction *action) { perform(^{ [weakSelf shareLine:text from:view]; }); }]];
    [items addObject:[UIAction actionWithTitle:SGL(@"settings.lyrics.hold.card", @"Share as Card") image:nil identifier:nil
                                       handler:^(UIAction *action) { perform(^{ [weakSelf shareCardFrom:view]; }); }]];
    [items addObject:[UIAction actionWithTitle:SGL(@"settings.lyrics.hold.edit", @"Edit") image:nil identifier:nil
                                       handler:^(UIAction *action) { perform(^{ [weakSelf editLine:view]; }); }]];
    return [UIMenu menuWithChildren:items];
}

- (CGRect)editMenuInteraction:(UIEditMenuInteraction *)interaction targetRectForConfiguration:(UIEditMenuConfiguration *)configuration {
    SGRKaraokeLineView *view = [self lineOfConfiguration:configuration];
    if (!view || view.superview != _scroll) return CGRectNull;
    return [view convertRect:view.bounds toView:self];
}

// The line a configuration is for: the held line, while the configuration is the held line's own menu's. Anything
// else has no line here, so a menu left over from before cannot answer for the one that replaced it.
- (SGRKaraokeLineView *)lineOfConfiguration:(UIEditMenuConfiguration *)configuration {
    return [self configurationIsHeld:configuration] ? _heldLine : nil;
}

// Whether a configuration is the held line's own menu's: its dismissal is the one that lets the line go, and it is
// the only one that offers the line's items and anchor.
- (BOOL)configurationIsHeld:(UIEditMenuConfiguration *)configuration {
    id key = configuration.identifier;
    return _heldKey != nil && (key == _heldKey || [(NSObject *)key isEqual:_heldKey]);
}

// The line is held for as long as its menu is up, its Changed and Ended included; it is let go with that menu, and
// with its own view when that goes (letGoOfLineView:). A menu replaced by another one goes too, and says so here
// before the new one is presented: only the menu that is the held line's own can let it go.
- (void)editMenuInteraction:(UIEditMenuInteraction *)interaction willDismissMenuForConfiguration:(UIEditMenuConfiguration *)configuration
                   animator:(id<UIEditMenuInteractionAnimating>)animator {
    if ([self configurationIsHeld:configuration]) {
        _heldLine = nil;
        _heldKey = nil;
    }
}

- (void)letGoOfHeldLine {
    _heldLine = nil;
    _heldKey = nil;
    [_editMenu dismissMenu];
}

// The line's own words, and nothing else: no translation, pronunciation, title or artist.
- (void)copyLine:(NSString *)text {
    if (!text.length) return;
    UIPasteboard.generalPasteboard.string = text;
    SGLog(@"lyrics: copied the held line");
}

// What a shared line says: the line, then the song on the line after it, and the song's public link under that
// while the lines shown are the playing track's own and it is not a local file's.
- (void)shareLine:(NSString *)text from:(UIView *)view {
    if (!text.length) return;
    NSString *track = [view isKindOfClass:SGRKaraokeLineView.class] ? ((SGRKaraokeLineView *)view).sourceTrack : _track;
    SPTPlayerTrack *song = SGKaraokeTrackFor(track);
    NSString *body = SGRLyricsShareText(text, song.trackTitle, song.artistName, track,
                                       [SGKaraokePlayingTrack() isEqualToString:track]);
    UIViewController *top = SGTopController();
    if (!top) return;
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[body] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = self;
    sheet.popoverPresentationController.sourceRect = view && view.superview ? [view convertRect:view.bounds toView:self]
                                                                          : CGRectMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds), 1, 1);
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
    SGLog(@"lyrics: shared the held line");
}

// A lyric card, the held line picked already: every line with something to say goes to the picker
// (LyricCardPicker.h) with the side it reads from and its pronunciation, the source's or else the reading in the
// alphabet the Lyrics page chose, whether or not the page shows it now. Readings are made off the main thread, as
// the layout's are; the card starts with them shown while the page shows them.
- (void)shareCardFrom:(SGRKaraokeLineView *)view {
    if (!view.correctionKey || ![view.sourceTrack isEqual:_track] || !heldLineText(view.line).length) return;
    NSUInteger heldIndex = [[self correctionKeys] indexOfObject:view.correctionKey];
    if (!_lines.count || heldIndex == NSNotFound) return;
    NSDictionary<NSNumber *, NSString *> *corrections = [[self corrections] copy];
    NSArray<SGKaraokeLine *> *lines = SGRKaraokeLayoutSnapshots([self shownLines]);
    NSString *track = _track;
    BOOL japanese = [[self songLanguage] isEqual:@"ja"];
    BOOL hangul = SGFlag(SGKeyLyricsPronunciationHangul, NO), hiragana = SGFlag(SGKeyLyricsJapaneseKana, NO);
    BOOL shown = _style.pronunciation != nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<SGRLyricCardLine *> *cards = [NSMutableArray array];
        NSUInteger picked = NSNotFound;
        for (NSUInteger i = 0; i < lines.count; i++) {
            SGKaraokeLine *line = lines[i];
            NSString *text = heldLineText(line);
            if (!text.length) continue;
            if (i == heldIndex) picked = cards.count;
            SGKaraokeLine *spoken = line.pronunciation ?: SGLyricsPrepareExtras(line, japanese, hangul, hiragana, YES, NO).pronunciation;
            NSString *reading = spoken ? SGKaraokeLineText(spoken) : nil;
            SGRLyricCardLine *card = [SGRLyricCardLine new];
            card.text = text;
            card.pronunciation = reading.length && ![SGLyricsBareText(reading) isEqualToString:SGLyricsBareText(text)] ? reading : nil;
            card.rightToLeft = SGRKaraokeReadsRightToLeft(text);
            card.redactsDiagnosticText = corrections[@(i)] != nil;
            if (line.timing != SGKaraokeTimingNone) {
                NSInteger startMs = MAX(0, line.start);
                NSInteger endMs = line.end;
                if (endMs <= startMs) {
                    for (NSUInteger next = i + 1; next < lines.count; next++) {
                        if (lines[next].timing != SGKaraokeTimingNone && lines[next].start > startMs) {
                            endMs = lines[next].start;
                            break;
                        }
                    }
                    if (endMs <= startMs) endMs = startMs + 3000;
                }
                card.startMs = startMs;
                card.endMs = endMs;
                if (line.words.count) {
                    NSMutableArray<SGRLyricCardWord *> *cardWords = [NSMutableArray arrayWithCapacity:line.words.count];
                    for (SGKaraokeWord *word in line.words) {
                        if (!word.text.length) continue;
                        SGRLyricCardWord *cardWord = [SGRLyricCardWord new];
                        cardWord.text = word.text;
                        cardWord.startMs = MAX(0, word.start);
                        cardWord.endMs = MAX(cardWord.startMs, word.end);
                        cardWord.joined = word.joined;
                        [cardWords addObject:cardWord];
                    }
                    if (cardWords.count) card.words = cardWords;
                }
            }
            [cards addObject:card];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"lyrics: a lyric card of %lu lines to pick from", (unsigned long)cards.count);
            SGRPresentLyricCardPicker(cards, picked, shown, track);
        });
    });
}

#pragma mark - lines corrected by hand

// Which line of a song a correction is for: its start, its words as the source has them, and how many lines before it
// share both, so a line repeated in lyrics with no timing, where every start is 0, is told apart from its repeats.
static NSArray<NSString *> *correctionKeys(NSArray<SGKaraokeLine *> *lines) {
    NSCountedSet<NSString *> *seen = [NSCountedSet set];
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) {
        NSString *said = [NSString stringWithFormat:@"%ld|%@", (long)line.start, SGKaraokeSourceText(line) ?: @""];
        [keys addObject:[NSString stringWithFormat:@"%@|%lu", said, (unsigned long)[seen countForObject:said]]];
        [seen addObject:said];
    }
    return keys;
}

static NSDictionary<NSString *, NSString *> *storedCorrections(NSString *track) {
    if (!track.length) return nil;
    id stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyLyricsLineCorrections][track];
    return [stored isKindOfClass:NSDictionary.class] ? stored : nil;
}

// What a typed correction keeps: the text without the space around it; nil where nothing in it could be held, as an
// empty line or a break's mark cannot, since a line showing that would offer no Edit to take it back.
static NSString *correctionText(NSString *typed) {
    return holdableText([typed stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
}

// Shows `text` in place of the words of the line `key` names in `track`'s lyrics; nil, or the line's own words, takes
// the correction away.
static void storeCorrection(NSString *track, NSString *key, NSString *original, NSString *text) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *all = [[defaults dictionaryForKey:SGRKeyLyricsLineCorrections] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *song = [storedCorrections(track) mutableCopy] ?: [NSMutableDictionary dictionary];
    if (text && ![text isEqualToString:original]) song[key] = text;
    else [song removeObjectForKey:key];
    if (song.count) all[track] = song;
    else [all removeObjectForKey:track];
    if (all.count) [defaults setObject:all forKey:SGRKeyLyricsLineCorrections];
    else [defaults removeObjectForKey:SGRKeyLyricsLineCorrections];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLineCorrectionsDidChangeNotification object:track];
}

// A correction's words at the line's own times: estimated across the line where it is timed, as a line timed only by
// its start is (KaraokeTiming.m), and untimed where it is not.
static SGKaraokeLine *correctedRun(SGKaraokeLine *line, NSString *text) {
    if (line.timing == SGKaraokeTimingNone) return SGKaraokeStaticLines(@[text]).firstObject;
    return SGKaraokeEstimatedLines(@[@(line.start), @(MAX(line.end, line.start))], @[text, @""]).firstObject;
}

// The stored corrections of the song's lines, by line; nil without any, and for a preview.
- (NSDictionary<NSNumber *, NSString *> *)corrections {
    return [self correctionsForLines:_lines];
}
- (NSDictionary<NSNumber *, NSString *> *)correctionsForLines:(NSArray<SGKaraokeLine *> *)lines {
    if (_sample || !lines) return nil;
    if (_correctionsOf != lines || !(_correctionsTrack == _track || [_correctionsTrack isEqualToString:_track])) {
        _correctionsOf = lines;
        _correctionsTrack = _track;
        _correctionKeys = nil;
        NSDictionary<NSString *, NSString *> *stored = storedCorrections(_track);
        NSMutableDictionary<NSNumber *, NSString *> *byLine = stored.count ? [NSMutableDictionary dictionary] : nil;
        NSMutableArray<NSString *> *keys = stored.count ? [correctionKeys(lines) mutableCopy] : nil;
        // Keep editing and undoing a pre-fold correction under its original defaults key.
        for (NSString *old in stored) {
            NSString *folded = SGKaraokeOrdinaryKanji(old);
            if (folded == old || stored[folded]) continue;
            NSUInteger index = [keys indexOfObject:folded];
            if (index != NSNotFound) keys[index] = old;
        }
        _correctionKeys = keys;
        for (NSUInteger i = 0; i < keys.count; i++) {
            NSString *text = stored[keys[i]];
            if ([text isKindOfClass:NSString.class] && correctionText(text)) byLine[@(i)] = text;
        }
        _corrections = byLine;
    }
    return _corrections;
}

- (NSArray<NSString *> *)correctionKeys {
    if (_sample || !_lines) return nil;
    [self corrections];
    if (!_correctionKeys) _correctionKeys = correctionKeys(_lines);
    return _correctionKeys;
}

// A line as the page shows it: a copy in its correction's words at its own start and end, without the pronunciation
// the source gave its own words; its translation, note and backing stay. A new copy each time, so a translation set
// on the line since is in it, sharing the words made for the correction the first time.
- (SGKaraokeLine *)line:(SGKaraokeLine *)line correctedTo:(NSString *)text {
    SGKaraokeLine *run = [_correctedRuns objectForKey:line][text];
    if (!run) {
        run = correctedRun(line, text);
        if (!run) return line;
        [_correctedRuns setObject:@{text: run} forKey:line];
    }
    SGKaraokeLine *copy = [line copy];
    copy.words = run.words;
    copy.timing = run.timing;
    copy.pronunciation = nil;
    copy.pronunciationMade = NO;
    return copy;
}

- (SGKaraokeLine *)shownLine:(NSUInteger)index {
    NSString *text = [self corrections][@(index)];
    return text ? [self line:_lines[index] correctedTo:text] : _lines[index];
}

// _lines as the page lays them out and shows them, each corrected line in its correction's words. Everything that
// leaves the page (translators, Genius, the lyrics kept) is given _lines.
- (NSArray<SGKaraokeLine *> *)shownLines {
    return [self shownLinesFor:_lines];
}
- (NSArray<SGKaraokeLine *> *)shownLinesFor:(NSArray<SGKaraokeLine *> *)lines {
    NSDictionary<NSNumber *, NSString *> *corrections = [self correctionsForLines:lines];
    if (!corrections.count) return lines;
    NSMutableArray<SGKaraokeLine *> *shown = [lines mutableCopy];
    for (NSNumber *index in corrections) {
        NSUInteger i = index.unsignedIntegerValue;
        shown[i] = [self line:lines[i] correctedTo:corrections[index]];
    }
    return shown;
}

// The held line's words to correct, as the page shows them. The song and the line are settled as the editor opens, so
// a save after the page has moved on still corrects that line of that song and no other.
- (BOOL)editLine:(SGRKaraokeLineView *)view {
    UIViewController *top = SGTopController();
    if (_sample || !view || !view.sourceTrack.length ||
        !view.correctionKey.length || !heldLineText(view.line).length || !top) return NO;
    NSString *track = view.sourceTrack, *key = view.correctionKey, *original = view.sourceText;
    NSString *shown = SGKaraokeLineText(view.line);
    BOOL corrected = view.corrected;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.lyrics.hold.edit.title", @"Edit Line")
        message:SGL(@"settings.lyrics.hold.edit.message", @"Changes how this line shows here, for this song only. The lyrics and their files stay as they came.")
        preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = shown;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        SGViewSetRedactsDiagnosticText(field, YES);
    }];
    __weak UITextField *field = alert.textFields.firstObject;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = correctionText(field.text);
        if (text) storeCorrection(track, key, original, text);
    }];
    __weak UIAlertAction *weakSave = save;
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) { weakSave.enabled = correctionText(field.text) != nil; }]
    forControlEvents:UIControlEventEditingChanged];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:save];
    if (corrected) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.lyrics.hold.edit.restore", @"Restore Original")
                                                  style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            storeCorrection(track, key, original, nil);
        }]];
    }
    alert.preferredAction = save;
    [top presentViewController:alert animated:YES completion:nil];
    return YES;
}

- (void)correctionsChanged:(NSNotification *)note {
    if (_sample || ![note.object isEqual:_track]) return;
    _correctionsOf = nil;
    if (_lines) [self restyle];
}

#pragma mark - Genius's meanings

// Genius is asked once the song's lines are in; lines that change under it are matched again.
- (void)askMeanings {
    _meanings = nil;
    if (_sample) return;
    NSUInteger asked = ++_meaningsAsked;
    NSArray<SGKaraokeLine *> *lines = _lines;
    NSString *track = _track, *language = [self songLanguage] ?: @"";
    __weak SGRKaraokeView *weakSelf = self;
    SGLyricsMeaningsFor(_track, lines, ^(NSDictionary<NSNumber *, NSArray<SGLyricsMeaning *> *> *byLine) {
        SGRKaraokeView *page = weakSelf;
        if (!page || asked != page->_meaningsAsked || lines != page->_lines || ![track isEqual:page->_track] ||
            ![language isEqual:([page songLanguage] ?: @"")]) return;
        page->_meanings = byLine;
        for (NSNumber *key in page->_shown) [page->_shown[key] markMeaning:byLine[key]];
    });
}

@end
