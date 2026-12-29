#import "SGRKaraokeViewPrivate.h"
#import "LyricsText.h"
#import "WordStudy.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/LyricsSources/LyricsSources.h"

// A song for two voices sets each line in this share of the width, against its voice's side, as the Music
// app's are, so the two sides stand apart and a line's plate stops short of the far edge.
static const CGFloat kVocalGroupShare = 0.85;
static const NSInteger kBackingRevealLead = 300, kBackingCollapseHold = 500, kBackingFallbackDuration = 1000; // ms
// Furigana at a third of the words' size, as print sets them over kanji; a cultural note at the size of a third line.
static const CGFloat kFuriganaShare = 0.36, kNoteShare = 0.48;

static CGFloat backingSpaceBefore(NSUInteger index, NSIndexSet *active, NSArray<NSNumber *> *rooms) {
    CGFloat space = 0;
    if (active.count) {
        for (NSUInteger i = active.firstIndex; i < index; i = [active indexGreaterThanIndex:i])
            space += rooms[i].doubleValue;
    }
    return space;
}

@implementation SGRKaraokeView (Layout)

// A line's view going away takes the menu with it: the menu's arrow points at a view that is gone otherwise, and
// its Copy and Share would offer a line the page no longer shows. Every removal path goes through here or through
// dropLineViews, which goes through it.
- (void)letGoOfLineView:(SGRKaraokeLineView *)view {
    if (_pressPlate.superlayer == view.layer) [self showPress:NO];
    [view finishRestyle];
    if (view == _heldLine) [self letGoOfHeldLine];
    [view removeFromSuperview];
}

- (void)dropLineViews {
    if (_study) [self removeStudy];
    _pinnedVerse = nil;
    _movingRows = nil;
    [_scroll.layer removeAnimationForKey:kReturnMotion];
    [_fade removeAnimationForKey:kReturnMotion];
    for (UIView *view in _shown.allValues) [self letGoOfLineView:(SGRKaraokeLineView *)view];
    [self letGoOfHeldLine];
    [_shown removeAllObjects];
    [self updateBrowseTime];
    [_staleSung removeAllIndexes];
    _sightArrangement = NSUIntegerMax;
}

- (void)dropMeasuredLines {
    BOOL ended = _browsing;
    if (ended) {
        _browsing = NO;
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(followSong) object:nil];
        UIPanGestureRecognizer *pan = _scroll.panGestureRecognizer;
        if (pan.enabled && (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged)) {
            pan.enabled = NO;
            pan.enabled = YES;
        }
    }
    [self cancelAwakeDeadline];
    [self holdAwake:NO];
    [self dropLineViews];
    _detachedAnchor = nil;
    _tops = nil;
    _backingRooms = nil;
    _revealedBackings = _browseRevealed = nil;
    _coming = nil;
    _build++;
    [self forgetSung];
    [_scroll setContentOffset:CGPointZero animated:NO];
    if (ended && self.browsingEnded) self.browsingEnded();
}

// Nothing sung, no break open: the state a song starts from, before the clock places it. The dots
// are made again for the next, in case it is laid out in another font.
- (void)forgetSung {
    _sungCount = 0;
    [_staleSung removeAllIndexes];
    _focus = _openBreak = -1;
    _arrangement++;
    [_dots removeFromSuperview];
    _dots = nil;
}

// Measures the song for the width and, once that is in, places it; Spotify's own lines stay in view
// until then, since the page shows nothing of its own before it has lines to show.
- (void)rebuild {
    if (!_languageReady) return;
    if (!SGViewForegroundActive(self)) {
        _pendingLayout = YES;
        return;
    }
    [self dropMeasuredLines];
    _builtWidth = self.bounds.size.width;
    CGFloat width = [self lineWidth];
    if (width <= 0) return;
    _font = [UIFont systemFontOfSize:_fontSize weight:UIFontWeightBold];
    SGRKaraokeStyle *style = _style = [self styleNow];
    NSArray<SGKaraokeLine *> *lines = SGRKaraokeLayoutSnapshots([self shownLines]);
    CGFloat gap = _lineGap;
    NSUInteger build = _build;
    BOOL progressive = _progressiveBacking && !_plain;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        NSArray<NSNumber *> *rooms;
        NSArray<NSNumber *> *tops = SGRKaraokeLineTops(lines, width, style, gap, progressive, &rooms);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (build != self->_build) return;   // the song or the width moved on meanwhile
            if (!SGViewForegroundActive(self)) {
                self->_builtWidth = 0;
                self->_pendingLayout = YES;
                return;
            }
            [self takeTops:tops rooms:rooms gap:gap];
            [self placeLinesWithBudget:0];
        });
    });
}

#pragma mark - the pronunciation and the translation

// What a line shows besides its words: what the song has, of what the lyrics menu has switched on.
- (SGRKaraokeStyle *)styleNow {
    return [self styleForSpoken:_hasSpoken translated:_hasTranslation notes:_hasNotes];
}

- (SGRKaraokeStyle *)styleForSpoken:(BOOL)spoken translated:(BOOL)translated notes:(BOOL)notes {
    BOOL romanised = SGFlag(SGKeyLyricsRomanised, NO);
    // A preview shows whatever its sample lines have, the menu's switches being for songs.
    SGRKaraokeStyle *style = [[SGRKaraokeStyle alloc] initWithSize:_fontSize order:SGRLyricsTextOrder()
                                                     pronunciation:spoken && (_sample || SGFlag(SGRKeyLyricsPronunciation, NO))
                                                       translation:translated && (_sample || SGFlag(SGRKeyLyricsTranslation, NO))
                                                         romanised:romanised];
    style.drawingStyle = SGRLyricsDrawingStyleForID(_sampleStyleIdentifier ?: SGRLyricsStyleNow());
    style.playerPalette = playerLyricsPalette(self);
    style.study = SGFlag(SGRKeyLyricsStudy, NO);
    NSString *language = [self songLanguage];
    style.highlightRhymes = SGFlag(SGRKeyLyricsRhymes, NO);
    BOOL japanese = [language isEqual:@"ja"];
    style.japanese = japanese;
    style.hangul = SGFlag(SGKeyLyricsPronunciationHangul, NO);
    style.hiragana = SGFlag(SGKeyLyricsJapaneseKana, NO);
    if (japanese && SGFlag(SGKeyLyricsFurigana, NO)) style.furigana = [style furiganaAt:round(_fontSize * kFuriganaShare)];
    if (notes && SGFlag(SGKeyLyricsCulturalNotes, NO)) style.note = [style noteAt:round(_fontSize * kNoteShare)];
    return style;
}

// Keep the current rows until the new layout has been measured off the main thread.
- (void)restyle {
    if (!SGViewForegroundActive(self)) {
        _pendingRestyle = YES;
        return;
    }
    _pendingRestyle = NO;
    _progressiveBacking = SGFlag(SGRKeyLyricsProgressiveBacking, NO);
    [self queueAutomaticTranslation];
    [self offerExtras];
    if (!_languageReady || !_lines || _builtWidth <= 0) return;
    if (!_tops || self.bounds.size.width != _builtWidth) {
        [self rebuild];   // invalidate the pending measurement, which captured the previous style or width
        return;
    }
    SGRKaraokeStyle *style = [self styleNow];
    NSArray<SGKaraokeLine *> *lines = SGRKaraokeLayoutSnapshots([self shownLines]);
    CGFloat width = [self lineWidth], gap = _lineGap;
    CGFloat builtWidth = self.bounds.size.width;
    NSUInteger build = ++_build;
    BOOL progressive = _progressiveBacking && !_plain;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        NSArray<NSNumber *> *rooms;
        NSArray<NSNumber *> *tops = SGRKaraokeLineTops(lines, width, style, gap, progressive, &rooms);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (build != self->_build) return;
            if (!SGViewForegroundActive(self)) {
                self->_pendingRestyle = YES;
                return;
            }
            self->_builtWidth = builtWidth;
            [self showStyle:style tops:tops rooms:rooms gap:gap];
        });
    });
}
// What is seen of the lines fades into what they are set to next. Their views go.
- (void)crossfade {
    if (!SGRReduceMotion() && UIView.areAnimationsEnabled && !_detached) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = kRestyleFade;
        [_scroll.layer addAnimation:fade forKey:@"restyle"];
    }
    [self dropLineViews];
}

// Better lines of the song, with other words, line breaks or times than the ones up. They are measured while those stay,
// and then crossfade over them with the line being sung at the anchor, where the other one was.
- (void)replaceWith:(NSArray<SGKaraokeLine *> *)lines {
    if (!SGViewForegroundActive(self)) {
        _waiting = lines;
        return;
    }
    BOOL spoken = NO, translated = NO, notes = NO, twoVoices = NO;
    for (SGKaraokeLine *line in lines) {
        spoken = spoken || line.pronunciation || line.backing.pronunciation;
        translated = translated || line.translation.length;
        notes = notes || line.note.length;
        twoVoices = twoVoices || line.align == SGKaraokeAlignTrailing;
    }
    CGFloat builtWidth = self.bounds.size.width;
    CGFloat width = builtWidth - 2 * _margin;
    if (twoVoices) width = floor(width * kVocalGroupShare);
    if (width <= 0) return;
    SGRKaraokeStyle *style = [self styleForSpoken:spoken translated:translated notes:notes];
    NSArray<SGKaraokeLine *> *snapshot = SGRKaraokeLayoutSnapshots([self shownLinesFor:lines]);
    CGFloat gap = _lineGap;
    BOOL plain = lines.count && SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone;
    BOOL progressive = _progressiveBacking && !plain;
    _coming = lines;
    NSUInteger build = _comingBuild = ++_build;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        NSArray<NSNumber *> *rooms;
        NSArray<NSNumber *> *tops = SGRKaraokeLineTops(snapshot, width, style, gap, progressive, &rooms);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (build != self->_build) return;
            self->_coming = nil;
            // Taken by hand since, being translated, backgrounded, or other lines are kept: the next tick looks again.
            if (!SGViewForegroundActive(self) || [self isHeld] || [self isTranslating] || [self linesFor:self->_track] != lines) return;
            [self crossfade];
            self->_builtWidth = builtWidth;
            self->_lines = lines;
            [self timeLines];
            [self forgetSung];
            self->_dotsLine = -1;
            self->_style = style;
            [self takeTops:tops rooms:rooms gap:gap];
            self->_focus = -10;   // far from any line, so the first arrangement places and does not move
            [self creditTo:SGLyricsCreditFor(self->_track)];
            if (self->_plain) [self placeLinesWithBudget:0];
            else [self arrangeAt:[self clockMs] glide:NO];
            [self showLinesInSight];
            for (SGRKaraokeLineView *view in self->_shown.allValues) [view.layer removeAnimationForKey:@"blur"];
            // A saved translation, pronunciation or note arrived while lines were measured without it.
            if (self->_hasTranslation != translated || self->_hasSpoken != spoken || self->_hasNotes != notes) [self restyle];
        });
    });
}

// SGRKaraokeLineTops's answer: the lines' tops, and the stack's end apart from them.
- (void)takeTops:(NSArray<NSNumber *> *)tops rooms:(NSArray<NSNumber *> *)rooms gap:(CGFloat)gap {
    [self clearBottomRow];
    _topsGap = gap;
    _stackEnd = tops.lastObject.doubleValue;
    _tops = tops.count ? [tops subarrayWithRange:NSMakeRange(0, tops.count - 1)] : tops;
    BOOL keepBrowse = _browsing && rooms && _backingRooms;
    _backingRooms = rooms;
    _backingUntil = -INFINITY;
    double now = _plain ? 0 : [self clockMs];
    _revealedBackings = rooms ? [self revealedBackingsAt:now] : nil;
    if (!keepBrowse) _browseRevealed = _browsing ? _revealedBackings : nil;
    if (!_sample && !_plain) {
        if (now >= 0) {
            _sungCount = [self sungAt:now into:_sung focus:&_focus openBreak:&_openBreak];
            _arrangement++;
            if (_openBreak < 0) [_dots removeFromSuperview];
        }
    }
}

- (void)showStyle:(SGRKaraokeStyle *)style tops:(NSArray<NSNumber *> *)tops rooms:(NSArray<NSNumber *> *)rooms gap:(CGFloat)gap {
    CGFloat viewportY;
    NSNumber *anchor = [self browseAnchorAt:&viewportY];
    BOOL animate = !_detached && !_scroll.dragging && !SGRReduceMotion() && UIView.areAnimationsEnabled && !style.study && !_study;
    NSDictionary<NSNumber *, SGRKaraokeLineView *> *old = [_shown copy];
    NSArray<NSNumber *> *baselines = _style.lyricBaselines;
    NSArray<NSNumber *> *oldTops = _tops, *oldRooms = _backingRooms;
    NSIndexSet *backings = [self activeBackings];
    NSInteger oldBreak = _browsing ? _browseBreak : _openBreak;
    CGFloat breakRoom = [self breakRoom];
    CGFloat origin = (_browsing ? _browseAnchor : [self restingAnchor]) - _focusTop - _scroll.contentOffset.y;
    NSMutableDictionary *starts = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *visible = [NSMutableArray array];
    if (animate) {
        for (NSNumber *key in old) {
            CGRect frame;
            CGFloat baseline = [old[key] displayedBaseline:baselines[key.unsignedIntegerValue].doubleValue
                                                projecting:old[key].bounds frame:&frame];
            if (CGRectIntersectsRect(frame, _scroll.bounds)) [visible addObject:key];
            starts[key] = @(baseline - _scroll.contentOffset.y);
        }
    }
    [_shown removeAllObjects];
    [_staleSung removeAllIndexes];
    if (_study) [self removeStudy];
    _style = style;
    [self takeTops:tops rooms:rooms gap:gap];
    _sightArrangement = NSUIntegerMax;
    // Publish the entire visible band together; the normal creation budget can leave holes for several frames.
    _restoringRows = YES;
    [UIView performWithoutAnimation:^{
        [self placeLinesWithBudget:0];
        if (anchor) [self restoreAnchor:anchor.unsignedIntegerValue viewportY:viewportY];
    }];
    [self showLinesInSight];
    for (NSNumber *key in visible) [self viewForLine:key.integerValue];
    _restoringRows = NO;
    _sightOffset = -CGFLOAT_MAX;
    [CATransaction begin];
    if (animate) [self keepRowsThroughTransaction:_shown.allValues];
    for (NSNumber *key in _shown) {
        SGRKaraokeLineView *row = _shown[key];
        [row.layer removeAnimationForKey:@"blur"];
        if (!animate) continue;
        NSUInteger i = key.unsignedIntegerValue;
        CGFloat start = [starts[key] doubleValue];
        if (!old[key]) {
            start = origin + oldTops[i].doubleValue + backingSpaceBefore(i, backings, oldRooms) + baselines[i].doubleValue;
            if (oldBreak >= 0 && i >= (NSUInteger)oldBreak) start += breakRoom;
        }
        CGFloat dy = [key isEqual:anchor] ? 0 : start + _scroll.contentOffset.y - [self baselineOfLine:row at:i];
        [row transitionFromRow:old[key] displacement:dy baselineChange:style.lyricBaselines[i].doubleValue - baselines[i].doubleValue];
    }
    [CATransaction commit];
    for (SGRKaraokeLineView *row in old.allValues) [self letGoOfLineView:row];
    [self updateBrowseTime];
}

- (NSIndexSet *)revealedBackingsAt:(double)ms {
    if (!_backingRooms || (ms >= _backingFrom && ms < _backingUntil)) return _revealedBackings;
    _backingFrom = -INFINITY;
    _backingUntil = INFINITY;
    NSMutableIndexSet *revealed = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < _backingRooms.count; ++i) {
        if (!_backingRooms[i].doubleValue) continue;
        SGKaraokeLine *line = _lines[i], *child = line.backing;
        NSInteger start = child.start - kBackingRevealLead;
        NSInteger end = (child.end > child.start ? child.end : MAX(line.end, child.start + kBackingFallbackDuration)) + kBackingCollapseHold;
        if (ms < start) _backingUntil = MIN(_backingUntil, start);
        else if (ms < end) {
            [revealed addIndex:i];
            _backingFrom = MAX(_backingFrom, start);
            _backingUntil = MIN(_backingUntil, end);
        } else _backingFrom = MAX(_backingFrom, end);
    }
    return revealed;
}

- (NSIndexSet *)activeBackings {
    return _browsing ? _browseRevealed : _revealedBackings;
}

// The sentinel after the last row is the credit's top before its gap.
- (CGFloat)effectiveTopOfLine:(NSUInteger)index {
    CGFloat top = index == _tops.count ? _stackEnd : _tops[index].doubleValue;
    if (_study && index > (NSUInteger)_study.index) top += _study.bounds.size.height - _studyTrim;
    return top + backingSpaceBefore(index, [self activeBackings], _backingRooms);
}

- (CGFloat)heightOfLine:(NSUInteger)index {
    CGFloat next = index + 1 == _tops.count ? _stackEnd : _tops[index + 1].doubleValue;
    return next - _tops[index].doubleValue - _topsGap + ([[self activeBackings] containsIndex:index] ? _backingRooms[index].doubleValue : 0);
}

// Where a line starts on the page, for the stack as it is arranged now: an open break holds the room
// of one row at the anchor, and the lines from the one after it on are moved down by it.
//
// While the page is scrolled by hand the stack stands still, and so does what places it: the room can
// change meanwhile (the player's controls go as a scroll starts, and the anchor moves with the height)
// and a break can open or close, and a line made for the view then went by the new anchor while the
// lines beside it kept the old one, the two running into each other.
- (CGFloat)topOfLine:(NSInteger)index {
    CGFloat anchor = _browsing ? _browseAnchor : [self restingAnchor];
    NSInteger openBreak = _browsing ? _browseBreak : _openBreak;
    CGFloat top = anchor + [self effectiveTopOfLine:index] - _focusTop;
    return openBreak >= 0 && index >= openBreak ? top + [self breakRoom] : top;
}

- (CGFloat)breakRoom {
    return ceil(_font.lineHeight) + _topsGap;
}

// The width a line is set in: the page's, less its margins, or kVocalGroupShare of that in a song where a second voice
// keeps to the far side.
- (CGFloat)lineWidth {
    CGFloat width = _builtWidth - 2 * _margin;
    if (_voicesOf != _lines) {
        _voicesOf = _lines;
        _twoVoices = NO;
        for (SGKaraokeLine *line in _lines) {
            if (line.align != SGKaraokeAlignTrailing) continue;
            _twoVoices = YES;
            break;
        }
    }
    return _twoVoices ? floor(width * kVocalGroupShare) : width;
}

@end
