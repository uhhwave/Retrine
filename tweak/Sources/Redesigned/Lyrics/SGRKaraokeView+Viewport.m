#import "SGRKaraokeViewPrivate.h"
#import "LyricsText.h"
#import "WordStudy.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Redesigned/Kit/SGRTokens.h"

static const CGFloat kDimScale = 0.98;
static const NSTimeInterval kPlacementSeconds = 0.9, kCascadeStepSeconds = 0.05, kCascadeMaxSeconds = 0.3;
static const NSTimeInterval kReturnAdjustmentSeconds = 0.3;
// Lines get views this far outside the visible part, in screen heights: half a screen above it
// and below, and a quarter more before a view is let go. Every view held is one more for the window
// to take in and let go when the lyrics come up; a line comes into view about once in three seconds,
// and a page flung by hand fills in at a few lines a frame.
static const CGFloat kSightBehind = 0.5, kSightAhead = 0.5, kSightSlack = 0.25;
// How many line views are made in one frame: the rest follow on the next, nearest the sung line first.
static const NSUInteger kLinesPerFrame = 4;

@implementation SGRKaraokeView (Viewport)

- (BOOL)isSung:(NSInteger)index {
    for (NSUInteger i = 0; i < _sungCount; i++) {
        if (_sung[i] == index) return YES;
    }
    return NO;
}

// How many lines away from what is sung a line is, which is what dims, shrinks and blurs it: from the
// nearest line being sung, from an open break as if it were a line of its own, and before the first
// line from the line before it, as ever.
- (NSInteger)distanceOf:(NSInteger)index {
    if (_plain) return 0;   // nothing is sung, so every line reads as clearly as the rest
    if (_openBreak >= 0) return index >= _openBreak ? index - _openBreak + 1 : _openBreak - index;
    if (!_sungCount) return labs(index - _focus);
    NSInteger nearest = NSIntegerMax;
    for (NSUInteger i = 0; i < _sungCount; i++) nearest = MIN(nearest, labs(index - _sung[i]));
    return nearest;
}

// The view of a line, made the first time it is asked for and placed where the stack has it.
- (SGRKaraokeLineView *)viewForLine:(NSInteger)index {
    __block SGRKaraokeLineView *view = _shown[@(index)];
    if (view || _detached || !_tops || index < 0 || index >= (NSInteger)_tops.count) return view;
    // Made where it belongs even inside an animation of the page's (a new height), not flown in from the corner.
    [UIView performWithoutAnimation:^{
        BOOL corrected = !self->_sample && [self corrections][@(index)] != nil;
        view = [[SGRKaraokeLineView alloc] initWithLine:[self shownLine:(NSUInteger)index] width:[self lineWidth] style:self->_style under:nil
                                                blurred:self->_maxBlur > 0 && !self->_plain sweepsEstimates:self->_sweepsEstimates];
        __weak SGRKaraokeView *page = self;
        __weak SGRKaraokeLineView *weakView = view;
        SGKaraokeLine *line = view.line, *source = self->_lines[index];
        if (!self->_sample) {
            view.sourceTrack = self->_track;
            view.correctionKey = [self correctionKeys][(NSUInteger)index];
            view.sourceText = SGKaraokeSourceText(source);
            view.corrected = corrected;
            if (corrected) SGViewSetRedactsDiagnosticText(view, YES);
        }
        view.activate = ^BOOL {
            SGRKaraokeView *owner = page;
            SGRKaraokeLineView *row = weakView;
            if (!owner || owner->_plain || !timedVerse(line) || owner->_shown[@(index)] != row ||
                index >= (NSInteger)owner->_lines.count || owner->_lines[index] != source ||
                ![row.sourceTrack isEqual:owner->_track] || ![row.sourceTrack isEqual:SGKaraokePlayingTrack()]) return NO;
            [owner seekToLine:line];
            return YES;
        };
        // A preview is a picture of the page: nothing on it is held for a menu or a share.
        if (!self->_sample) {
            view.copyText = ^BOOL {
                SGRKaraokeView *owner = page;
                NSString *text = heldLineText(line);
                if (!owner || !text.length) return NO;
                [owner copyLine:text];
                return YES;
            };
            view.shareText = ^BOOL {
                SGRKaraokeView *owner = page;
                NSString *text = heldLineText(line);
                if (!owner || !text.length) return NO;
                [owner shareLine:text from:owner->_shown[@(index)]];
                return YES;
            };
            view.shareCard = ^BOOL {
                SGRKaraokeView *owner = page;
                if (!owner || !heldLineText(line).length) return NO;
                [owner shareCardFrom:weakView];
                return YES;
            };
            view.editText = ^BOOL {
                return [page editLine:weakView];
            };
            if (self->_style.study) view.studyText = ^BOOL {
                return [page studyLine:weakView offset:NSNotFound];
            };
        }
        if (self->_plain) [view showPlain];
        else {
            view.active = [self isSung:index];
            if (self->_style.drawingStyle == SGRLyricsDrawingOutline)
                [view setOutlineCompleted:!view.active && index <= self->_boundaries[self->_cursor].last];
        }
        [view markMeaning:self->_meanings[@(index)]];
        [self->_scroll addSubview:view];
        self->_shown[@(index)] = view;
        [self placeLine:view at:index budget:0];
        if (!self->_plain && [self isSung:index] && !self->_syncingSung) {
            if ([self sungRowInPresentedViewport:view index:index]) {
                [self->_staleSung removeIndex:(NSUInteger)index];
                [view showTime:[self clockMs]];
            } else {
                [self->_staleSung addIndex:(NSUInteger)index];
            }
        }
    }];
    return view;
}

- (BOOL)sungRowInPresentedViewport:(SGRKaraokeLineView *)row index:(NSInteger)index {
    if (!_browsing || _restoringRows || !row || row.superview != _scroll) return YES;
    CALayer *scrollLayer = _scroll.layer;
    CALayer *scrollShown = (CALayer *)scrollLayer.presentationLayer;
    if (!scrollShown) {
        if (scrollLayer.animationKeys.count) return YES;
        scrollShown = scrollLayer;
    }
    CGRect viewport = scrollShown.bounds;
    if (CGRectIsEmpty(viewport)) return YES;
    CALayer *rowLayer = row.layer;
    CALayer *rowShown = (CALayer *)rowLayer.presentationLayer;
    if (!rowShown) {
        if (rowLayer.animationKeys.count) return YES;
        rowShown = rowLayer;
    }
    CGFloat reach = kGlowReach * MAX(1, _style.look.haloReach);
    CGFloat marginY = reach + ceil(_font.lineHeight) + kLift * _style.look.rise + 16;
    if (_backingRooms && index >= 0 && index < (NSInteger)_backingRooms.count) {
        marginY += _backingRooms[(NSUInteger)index].doubleValue;
    }
    CGRect paddedViewport = CGRectInset(viewport, -reach, -marginY);
    return CGRectIntersectsRect(paddedViewport, rowShown.frame) || CGRectIntersectsRect(paddedViewport, row.frame);
}

- (void)syncSungRowsAt:(double)now {
    if (_plain) return;
    if (_study && (_sweepsEstimates || _lines[_study.index].timing == SGKaraokeTimingWords)) {
        [_study showTime:now];
        if (_studyTrim) [_shown[@(_study.index)] showStudyRowAt:now];
    }
    for (NSUInteger i = 0; i < _sungCount; i++) {
        NSInteger index = _sung[i];
        SGRKaraokeLineView *row = _shown[@(index)];
        if (!row) continue;
        if ([self sungRowInPresentedViewport:row index:index]) {
            [_staleSung removeIndex:(NSUInteger)index];
            [row showTime:now];
        } else {
            [_staleSung addIndex:(NSUInteger)index];
        }
    }
}

- (void)syncReenteredSungRows {
    if (_plain || _syncingSung || !_staleSung.count) return;
    double now = NAN;
    for (NSUInteger i = 0; i < _sungCount; i++) {
        NSInteger index = _sung[i];
        if (![_staleSung containsIndex:(NSUInteger)index]) continue;
        SGRKaraokeLineView *row = _shown[@(index)];
        if (!row) {
            [_staleSung removeIndex:(NSUInteger)index];
            continue;
        }
        if (![self sungRowInPresentedViewport:row index:index]) continue;
        if (isnan(now)) now = [self clockMs];
        [_staleSung removeIndex:(NSUInteger)index];
        [row showTime:now];
    }
}

// Views for the lines just outside the visible part as well as in it, wherever that is: around the
// sung line while following the song, around wherever the page has been scrolled to while browsing.
// The ones further off are let go, so a long song costs a couple of dozen line views rather than
// one for every line, and the lines in sight are the only ones the compositor has to draw.
- (CFTimeInterval)lineCreationClock {
    return CACurrentMediaTime();
}

- (void)showLinesInSight {
    if (_detached || !_tops.count) return;
    [self syncReenteredSungRows];
    if (_browsing && !_pinnedVerse && _movingRows) [self updateBrowseTime];
    BOOL returning = [_scroll.layer animationForKey:kReturnMotion] != nil;
    CGFloat offset = _scroll.contentOffset.y;
    if (_rebasedOffset) offset = _rebasedOffset.doubleValue;
    else if (returning) offset = (_scroll.layer.presentationLayer ?: _scroll.layer).bounds.origin.y;
    if (offset == _sightOffset && _focusTop == _sightFocus && _arrangement == _sightArrangement) return;
    _sightOffset = offset;
    _sightFocus = _focusTop;
    _sightArrangement = _arrangement;
    CGFloat height = self.bounds.size.height;
    CGFloat from = offset - kSightBehind * height, to = offset + (1 + kSightAhead) * height, slack = kSightSlack * height;
    if (_restoringRows) { from = offset; to = offset + height; }
    NSMutableArray<NSNumber *> *gone = nil;
    id focusedElement = UIAccessibilityIsVoiceOverRunning() ? UIAccessibilityFocusedElement(UIAccessibilityNotificationVoiceOverIdentifier) : nil;
    for (NSNumber *key in _shown) {
        NSInteger index = key.integerValue;
        CGFloat top = [self topOfLine:index], bottom = top + [self heightOfLine:index];
        // Keep the element VoiceOver is reading even when playback moves it out of sight.
        BOOL focused = focusedElement == _shown[key];
        if (returning && bottom >= 0 && top <= height) continue;
        if (!focused && ![self isSung:index] && ![_movingRows containsObject:_shown[key]] &&
            (bottom < from - slack || top > to + slack)) {
            if (!gone) gone = [NSMutableArray array];
            [gone addObject:key];
        }
    }
    for (NSNumber *key in gone) {
        [self letGoOfLineView:_shown[key]];
        [_shown removeObjectForKey:key];
    }
    // A compositor-driven return can cross more rows in one display interval than the creation budget.
    BOOL immediate = _restoringRows || returning || _rebasedOffset != nil;
    [self fillLinesFrom:from to:to immediate:immediate];
    if (returning && (from > 0 || to < height)) [self fillLinesFrom:0 to:height immediate:YES];
}

- (void)fillLinesFrom:(CGFloat)from to:(CGFloat)to immediate:(BOOL)immediate {
    CFTimeInterval started = [self lineCreationClock];
    const CFTimeInterval creationBudgetSeconds = 0.001;
    NSInteger count = (NSInteger)_tops.count;
    CGFloat middle = (from + to) / 2;
    NSInteger lo = 0, hi = count;
    while (lo < hi) {
        NSInteger mid = lo + (hi - lo) / 2;
        if ([self topOfLine:mid] < middle) lo = mid + 1;
        else hi = mid;
    }
    NSInteger left = lo - 1, right = lo;
    NSUInteger made = 0;
    while (left >= 0 || right < count) {
        CGFloat l = left >= 0 ? [self topOfLine:left] : -INFINITY;
        CGFloat r = right < count ? [self topOfLine:right] : INFINITY;
        if (left >= 0 && l + [self heightOfLine:left] < from) {
            left = -1;
            l = -INFINITY;
        }
        if (r > to) { right = count; r = INFINITY; }
        if (left < 0 && right >= count) break;
        NSInteger index = middle - l <= r - middle ? left-- : right++;
        if (_shown[@(index)]) continue;
        if (!immediate && (made == kLinesPerFrame || (made && [self lineCreationClock] - started >= creationBudgetSeconds))) {
            _sightOffset = -CGFLOAT_MAX;
            break;
        }
        [self viewForLine:index];
        made++;
    }
    if (_browsing && made) [self updateBrowseTime];
}

// One line's place in the stack: the anchor sits on the edge its text is aligned to, so it scales
// toward its own text, and it dims and blurs with its distance from what is sung.
- (void)placeLine:(SGRKaraokeLineView *)view at:(NSInteger)index budget:(NSTimeInterval)budget {
    CGFloat height = self.bounds.size.height;
    NSInteger distance = [self distanceOf:index], below = index - _focus;
    CGFloat left = view.right ? _builtWidth - _margin - view.bounds.size.width : _margin;
    CGFloat room = _backingRooms[index].doubleValue;
    BOOL revealed = [[self activeBackings] containsIndex:index];
    CGFloat rowHeight = view.bounds.size.height + [view backingShiftForReveal:revealed room:room];
    CGRect frame = CGRectMake(left, [self topOfLine:index], view.bounds.size.width, rowHeight);
    CGPoint center = CGPointMake(view.right ? CGRectGetMaxX(frame) : _margin, CGRectGetMidY(frame));
    CGFloat scale = distance == 0 ? 1 : kDimScale;
    CGAffineTransform transform = CGAffineTransformMakeScale(scale, scale);
    CGFloat steps = distance == 0 ? 0 : distance + (below < 0 ? kBlurBehind : kBlurAhead);
    view.blur = _browsing ? 0 : MIN(_maxBlur, steps * _blurScale);
    // Hide the entire earlier line if more than its top leading would be cut off.
    BOOL departed = !_plain && !_browsing && below < 0 && CGRectGetMinY(frame) < -_font.lineHeight / 4 &&
        ![_scroll.layer animationForKey:kReturnMotion] && !UIAccessibilityIsVoiceOverRunning();
    BOOL near = CGRectIntersectsRect(CGRectInset(self.bounds, 0, -height / 2), frame)
             || CGRectIntersectsRect(CGRectInset(self.bounds, 0, -height / 2), view.frame);
    void (^place)(void) = ^{
        if (room) [view setBackingRevealed:revealed room:room];
        view.center = center;
        view.transform = transform;
        view.alpha = departed ? 0 : self->_browsing || distance <= self->_contextRadius ? 1 : 0.16;
    };
    NSTimeInterval delay = below > 0 ? MIN(kCascadeMaxSeconds, below * kCascadeStepSeconds) : 0;
    placeInCascade(near ? budget : 0, delay, _style.look.lineTrail, place);
}

static void placeInCascade(NSTimeInterval budget, NSTimeInterval delay, CGFloat trail, void (^place)(void)) {
    if (!budget) {
        place();
        return;
    }
    // Compress the whole wave together so the last row settles before the next lead.
    double scale = MIN(1, budget / (kPlacementSeconds + kCascadeMaxSeconds * trail));
    [UIView animateWithDuration:kPlacementSeconds * scale delay:delay * trail * scale usingSpringWithDamping:0.9 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:place completion:nil];
}

static void shortenCascade(CALayer *layer, CFTimeInterval time, NSTimeInterval budget) {
    for (NSString *key in layer.animationKeys) {
        CASpringAnimation *spring = (id)[layer animationForKey:key];
        if (![spring isKindOfClass:CASpringAnimation.class] ||
            !([spring.keyPath isEqual:@"position"] || [spring.keyPath isEqual:@"transform"] ||
              [spring.keyPath isEqual:@"bounds"] || [spring.keyPath isEqual:@"opacity"])) continue;
        CFTimeInterval begin = spring.beginTime ?: time;
        double remaining = begin - time + (spring.duration - spring.timeOffset) / spring.speed;
        if (remaining <= budget) continue;
        // Scale about the current instant: preserve the spring's phase, including a pending delay.
        CASpringAnimation *faster = [spring copy];
        faster.speed *= remaining / budget;
        faster.beginTime = time + (begin - time) * budget / remaining;
        [layer addAnimation:faster forKey:key];
    }
}

- (void)updateFocusTop {
    if (!_tops.count) return;
    NSUInteger focus = (NSUInteger)MAX(_focus, 0);
    _focusTop = [self effectiveTopOfLine:focus];
    if (!_plain && _openBreak < 0 && focus < _tops.count)
        _focusTop += _style.lyricBaselines[focus].doubleValue - _font.ascender;
}

- (void)expandStudyLine {
    if (!_studyTrim) return;
    [_shown[@(_study.index)] restoreStudyRows:_studyTrim];
    _studyTrim = 0;
}

- (void)removeStudy {
    [self expandStudyLine];
    [_study removeFromSuperview];
    _study = nil;
}

// The sung line rests at the anchor and the rest stack around it; lines below it follow a beat
// later, the further down the later, as Apple Music's do. A line sung over it stays where it is
// below, lit; the stack moves on to it once the line at the anchor is sung out.
- (void)placeLinesWithBudget:(NSTimeInterval)budget {
    [self stir];
    if (!_tops.count) return;
    if (_style.study) {
        if (_study && (!_sungCount || _study.index != _focus)) [self removeStudy];
        if (!_browsing) [self updateFocusTop];
        [self placeStudy];
        budget = 0;
        if (_browsing) {
            for (NSNumber *key in _shown) [self placeLine:_shown[key] at:key.integerValue budget:0];
        }
    }
    if (_browsing) {
        [self placeCreditWithBudget:0];
        [self updateScrollExtent];
        [self syncReenteredSungRows];
        return;
    }
    if (!_style.study) [self updateFocusTop];
    if (budget && SGRReduceMotion()) budget = 0;
    BOOL returning = budget && [_scroll.layer animationForKey:kReturnMotion];
    [self showLinesInSight];
    void (^place)(void) = ^{
        for (NSNumber *key in self->_shown)
            [self placeLine:self->_shown[key] at:key.integerValue budget:returning ? 0 : budget];
        [self placeBreak];
        [self placeCreditWithBudget:returning ? 0 : budget];
    };
    if (returning) {
        // Playback can advance while bounds are springing. Ease only that layout delta, in phase across rows.
        [UIView animateWithDuration:MIN(kReturnAdjustmentSeconds, budget) delay:0 options:UIViewAnimationOptionBeginFromCurrentState |
            UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut animations:place completion:nil];
    } else place();
    [self updateScrollExtent];
}

- (void)updateScrollExtent {
    if (!_tops.count) return;
    CGFloat height = self.bounds.size.height;
    CGFloat anchor = _browsing ? _browseAnchor : [self restingAnchor];
    NSInteger openBreak = _browsing ? _browseBreak : _openBreak;
    CGFloat bottom = anchor + [self effectiveTopOfLine:_tops.count] - _focusTop + (openBreak >= 0 ? [self breakRoom] : 0);
    if (_credit.text.length) bottom = MAX(bottom, CGRectGetMaxY(_credit.frame));
    // A retained mic can overlap the opaque region, but never the last line or credit at full scroll.
    CGFloat visibleBottom = MIN(height * [_fade.locations[2] doubleValue], height - _micScrollClearance);
    CGFloat lastTop = [self effectiveTopOfLine:_tops.count - 1] + (openBreak >= 0 ? [self breakRoom] : 0);
    CGFloat topInset = _focusTop, bottomInset = MAX(MAX(0, lastTop - _focusTop), bottom - visibleBottom);
    if (_pinnedVerse) {
        // Shrinking an edge verse must not let UIKit clamp away the baseline we just restored.
        topInset = MAX(topInset, -_pinnedOffset);
        bottomInset = MAX(bottomInset, _pinnedOffset + _scroll.bounds.size.height - _scroll.contentSize.height);
    }
    _scroll.contentInset = UIEdgeInsetsMake(topInset, 0, bottomInset, 0);
}

// The credit, under the last line as Spotify's and Apple Music's are: it moves with the stack, so it is seen at the
// song's end or scrolled to, rather than over every line.
- (void)placeCreditWithBudget:(NSTimeInterval)budget {
    if (!_tops.count || !_credit.text.length) return;
    CGFloat anchor = _browsing ? _browseAnchor : [self restingAnchor];
    NSInteger openBreak = _browsing ? _browseBreak : _openBreak;
    CGFloat width = MAX(self.bounds.size.width - 2 * _margin, 0);
    CGSize size = [_credit sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    CGFloat top = anchor + [self effectiveTopOfLine:_tops.count] - _focusTop + (openBreak >= 0 ? [self breakRoom] : 0) + kCreditGap;
    CGRect frame = CGRectMake(_margin, top, MIN(ceil(size.width), width), ceil(size.height));
    if (CGRectEqualToRect(_credit.frame, frame)) return;
    placeInCascade(_credit.hidden ? 0 : budget, kCascadeMaxSeconds, _style.look.lineTrail, ^{ self->_credit.frame = frame; });
}

// What a break is called: before the first line the intro; before a last line with no words, which some
// sources end a song with to mark where the singing stops, the outro; anywhere else an interlude.
static NSString *breakName(NSInteger line, NSArray<SGKaraokeLine *> *lines) {
    if (line <= 0) return SGL(@"settings.lyrics.break.intro", @"Intro");
    BOOL last = line == (NSInteger)lines.count - 1;
    if (last && !SGRLyricsHasWords(lines[(NSUInteger)line])) return SGL(@"settings.lyrics.break.outro", @"Outro");
    return SGL(@"settings.lyrics.break.interlude", @"Interlude");
}

// The dots, at the anchor for as long as a break is open, against the edge the line after it is on.
// They are only ever where they belong: they come and go by their own timeline, not by moving.
- (void)placeBreak {
    if (_openBreak < 0) {
        [_dots removeFromSuperview];
        return;
    }
    if (!_dots) {
        _dots = [[SGRKaraokeBreakView alloc] initWithFont:_font];
        [_dots setInk:playerLyricsPalette(self).primary ?: UIColor.whiteColor];
        _dotsLine = -1;
    }
    if (_dotsLine != _openBreak) {
        _dots.rightToLeft = SGRKaraokeReadsRightToLeft(SGKaraokeLineText(_lines[(NSUInteger)_openBreak]));
        _dots.label = SGFlag(SGRKeyLyricsBreakLabels, NO) ? breakName(_openBreak, _lines) : nil;
        [_dots playFrom:_breaks[_openBreak].start to:_breaks[_openBreak].end];
        _dotsLine = _openBreak;
    }
    if (_dots.superview != _scroll) [_scroll addSubview:_dots];
    _dots.right = alignsRight(_lines[(NSUInteger)_openBreak]);
    CGFloat top = [self topOfLine:_openBreak] - [self breakRoom];
    _dots.frame = CGRectMake(_margin, top, _builtWidth - 2 * _margin, _dots.bounds.size.height);
}

// A credit the source's terms require shows whatever Show source says (Shared/LyricsSources/SpicyLyrics.m).
- (void)creditTo:(NSString *)source {
    _creditSource = source;
    BOOL shown = source.length && (_crediting || SGLyricsCreditRequired(source));
    NSString *text = shown ? [NSString stringWithFormat:SGL(@"settings.lyrics.credit.from", @"Lyrics from %@"), source] : nil;
    _creditLinks = shown ? SGLyricsCreditLinks(source) : nil;
    _credit.accessibilityTraits = _creditLinks.count ? UIAccessibilityTraitLink : UIAccessibilityTraitStaticText;
    if (text == _credit.text || [text isEqualToString:_credit.text]) return;
    _credit.text = text;
    _credit.hidden = !_showing || !text.length;
    [self placeCreditWithBudget:0];
    [self updateScrollExtent];
}

// What is sung at `now` lit and the stack arranged around it; a jump of more than a couple of lines is
// placed at once, unless it is a tapped line gliding over.
- (void)arrangeAt:(double)now glide:(BOOL)glide {
    NSInteger sung[kMostSung], focus, openBreak;
    NSUInteger previous = _cursor;
    NSUInteger count = [self sungAt:now into:sung focus:&focus openBreak:&openBreak];
    BOOL tap = glide && !_sample;
    if (tap || focus != _focus || openBreak != _openBreak) _tapGlide = tap;
    else if (!_tapGlide && _clockRate > _cascadeRate && !_browsing && !SGRReduceMotion()) {
        NSTimeInterval budget = [self placementBudgetAt:now];
        if (budget < kPlacementSeconds + kCascadeMaxSeconds * _style.look.lineTrail) {
            CFTimeInterval time = [_scroll.layer convertTime:CACurrentMediaTime() fromLayer:nil];
            for (SGRKaraokeLineView *row in _shown.allValues) shortenCascade(row.layer, time, budget);
            shortenCascade(_credit.layer, time, budget);
        }
    }
    _cascadeRate = _clockRate;
    NSIndexSet *revealed = [self revealedBackingsAt:now];
    BOOL backingChanged = revealed != _revealedBackings && ![revealed isEqualToIndexSet:_revealedBackings];
    _revealedBackings = revealed;
    if (backingChanged || focus != _focus || openBreak != _openBreak || count != _sungCount || memcmp(sung, _sung, count * sizeof(NSInteger))) {
        // Lines sung out go back to dim, lines coming in light up, the ones sung throughout carry on.
        for (NSUInteger i = 0; i < _sungCount; i++) {
            BOOL still = NO;
            for (NSUInteger j = 0; j < count; j++) still = still || sung[j] == _sung[i];
            if (!still) {
                _shown[@(_sung[i])].active = NO;
                [_staleSung removeIndex:(NSUInteger)_sung[i]];
            }
        }
        for (NSUInteger j = 0; j < count; j++) {
            if (![self isSung:sung[j]]) [self viewForLine:sung[j]].active = YES;
        }
        BOOL jump = labs(focus - _focus) > 2 && _cursor != previous + 1;
        memcpy(_sung, sung, count * sizeof(NSInteger));
        _sungCount = count;
        if (_style.drawingStyle == SGRLyricsDrawingOutline) {
            for (NSNumber *key in _shown) {
                SGRKaraokeLineView *row = _shown[key];
                [row setOutlineCompleted:!row.active && key.integerValue <= _boundaries[_cursor].last];
            }
        }
        _focus = focus;
        _openBreak = openBreak;
        _arrangement++;
        if (openBreak < 0) [_dots removeFromSuperview];
        NSTimeInterval budget = INFINITY;
        if (jump && !glide) budget = 0;
        else if (!tap) budget = [self placementBudgetAt:now];
        [self placeLinesWithBudget:budget];
    } else {
        [self showLinesInSight];   // the page may be scrolling by hand, or springing back
    }
}

@end
