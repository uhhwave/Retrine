#import "SGRKaraokeViewPrivate.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRGlass.h"
#import <objc/runtime.h>

static const NSTimeInterval kBrowseFade = 0.18;
static const NSTimeInterval kBrowseHold = 3;   // after scrolling by hand, how long until it follows the song again

@implementation SGRKaraokeView (Browsing)

#pragma mark - scrolling by hand

// Lines are placed for a content offset of 0, so following the song means scrolling back to 0.
// While the user browses, placement stands still and every line is sharp.
- (void)updateBrowseTime {
    static char glassKey;
    if (!_browsing && !_browseTime.alpha) return;
    CGFloat y;
    NSNumber *key = _timestampStyle != SGRPlayerElementHidden && !_plain && !_sample && !_renderingSuspended ? [self browseAnchorAt:&y] : nil;
    SGKaraokeLine *line = key ? _shown[key].line : nil;
    if (line && line == _browseTimeLine) return;
    _browseTimeLine = line;
    BOOL visible = timedVerse(line);
    if (visible) {
        if (!_browseTime) {
            _browseTime = [UILabel new];
            _browseTime.alpha = 0;
            _browseTime.textAlignment = NSTextAlignmentCenter;
            _browseTime.backgroundColor = UIColor.clearColor;
            _browseTime.textColor = playerLyricsPalette(self).primary ?: UIColor.whiteColor;
            _browseTime.clipsToBounds = YES;
            _browseTime.isAccessibilityElement = NO;
            _browseTime.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
            [self addSubview:_browseTime];
        }
        NSInteger seconds = line.start / 1000;
        _browseTime.text = seconds >= 3600
            ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(seconds / 3600), (long)(seconds / 60 % 60), (long)(seconds % 60)]
            : [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
        _browseTime.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1]
            scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold]
            compatibleWithTraitCollection:self.traitCollection];
        CGRect safe = self.safeAreaLayoutGuide.layoutFrame;
        CGFloat left = MAX(_margin, CGRectGetMinX(safe)), right = MIN(self.bounds.size.width - _margin, CGRectGetMaxX(safe));
        CGFloat top = CGRectGetMinY(safe) + 8, bottom = [self bottomAboveControls:CGRectGetMaxY(safe)];
        CGSize size = _browseTime.intrinsicContentSize;
        CGFloat width = ceil(size.width) + 20, height = ceil(size.height) + 10;
        visible = width <= right - left && top + height <= bottom;
        if (visible) {
            BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            _browseTime.frame = CGRectMake(rtl ? left : right - width, top, width, height);
            if (_timestampStyle == SGRPlayerElementGlass) {
                if (!_browsePlate) {
                    _browsePlate = [UIView new];
                    _browsePlate.userInteractionEnabled = NO;
                    _browsePlate.accessibilityElementsHidden = YES;
                    [self insertSubview:_browsePlate belowSubview:_browseTime];
                }
                _browsePlate.frame = _browseTime.frame;
                UIView *shape = SGRGlassCapsuleInside(_browsePlate, &glassKey, _browsePlate.bounds.size, NO);
                SGRShowGlass(shape, _browseTime.alpha > 0);
            }
        }
    }
    if (!_browseTime || _browseTime.alpha == visible) return;
    [UIView animateWithDuration:SGRReduceMotion() ? 0 : kBrowseFade delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_browseTime.alpha = visible;
        if (self->_browsePlate) SGRShowGlass(objc_getAssociatedObject(self->_browsePlate, &glassKey), visible);
    } completion:nil];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [self showPress:NO];
    if ([_scroll.layer animationForKey:kReturnMotion]) {
        CGPoint offset = (_scroll.layer.presentationLayer ?: _scroll.layer).bounds.origin;
        [_scroll.layer removeAnimationForKey:kReturnMotion];
        [_fade removeAnimationForKey:kReturnMotion];
        _rebasedOffset = @(offset.y);
        _scroll.contentOffset = offset;
        [self alignFade];
        [self showLinesInSight];
        _rebasedOffset = nil;
    }
    [self stir];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(followSong) object:nil];
    if (!_browsing) {
        _browseAnchor = [self restingAnchor];
        _browseBreak = _openBreak;
        _browseRevealed = _revealedBackings;
    }
    _browsing = YES;
    if (_studyTrim) [self placeLinesWithBudget:0];
    if (self.browsingBegan) self.browsingBegan();
    for (SGRKaraokeLineView *view in _shown.allValues) {
        [view finishRestyle];
        [view.layer removeAnimationForKey:@"position"];
        [view.layer removeAnimationForKey:@"transform"];
        view.blur = 0;
    }
    [UIView animateWithDuration:SGRReduceMotion() ? 0 : 0.2 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ for (SGRKaraokeLineView *view in self->_shown.allValues) view.alpha = 1; } completion:nil];
    [self updateBrowseTime];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (_restoringRows) return;
    if (_pinnedVerse && scrollView.contentOffset.y != _pinnedOffset) _pinnedVerse = nil;
    [self alignFade];
    [self stir];    // follow the presentation-layer offset and finish any budgeted rows
    [self showLinesInSight];
    [self updateBrowseTime];
#if SG_CLOVER
    [self sg_syncShaderGeometry];
#endif
}

// The Music app decides on its controls here, by the flick the finger leaves: toward the lines to come hides them, back toward the ones sung brings them back.
- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)target {
    if (_browsing && self.browsingFlicked) self.browsingFlicked(velocity.y);
}

// Plain text has no song to follow back to: it stays where it was scrolled to, as a page of text does.
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (_browsing && !decelerate && !_plain) [self performSelector:@selector(followSong) withObject:nil afterDelay:kBrowseHold];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if (_browsing && !_plain) [self performSelector:@selector(followSong) withObject:nil afterDelay:kBrowseHold];
}

- (void)followSong {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(followSong) object:nil];
    if (!_browsing || _renderingSuspended) return;
    [self returnFromBrowse];
}

// Both coordinate changes can put still-visible rows beyond the new virtualization band.
- (void)keepRowsThroughTransaction:(NSArray<SGRKaraokeLineView *> *)rows {
    NSSet *moving = [NSSet setWithArray:rows];
    _movingRows = moving;
    BOOL returning = [_scroll.layer animationForKey:kReturnMotion] != nil;
    __weak SGRKaraokeView *weakPage = self;
    [CATransaction setCompletionBlock:^{
        SGRKaraokeView *page = weakPage;
        if (!page || page->_movingRows != moving) return;
        page->_movingRows = nil;
        page->_sightOffset = -CGFLOAT_MAX;
        if (returning && !page->_browsing && !page->_renderingSuspended && SGViewForegroundActive(page))
            [page placeLinesWithBudget:INFINITY];
        else [page stir];
    }];
}

- (void)returnFromBrowse {
    CGFloat y;
    NSNumber *anchor = [self browseAnchorAt:&y];
    // The additive reflow stays on the row, so only the model displacement belongs in the bounds spring.
    if (anchor) y = [self baselineOfLine:_shown[anchor] at:anchor.unsignedIntegerValue] - _scroll.contentOffset.y;
    double now = [self clockMs];
    _syncingSung = YES;
    if (_tops.count) [self arrangeAt:now glide:NO];
    _browsing = NO;
    _pinnedVerse = nil;
    _browseRevealed = nil;
    [self updateBrowseTime];
    _sightArrangement = NSUIntegerMax;
    // Rebase the browsed viewport onto the current stack before moving just the scroll bounds.
    [self updateFocusTop];
    CGFloat offset = _scroll.contentOffset.y;
    if (anchor) {
        NSInteger index = anchor.integerValue;
        SGRKaraokeLineView *row = [self viewForLine:index];
        [self placeLine:row at:index budget:0];
        offset = [self baselineOfLine:row at:index] - y;
    }
    BOOL animate = offset && !SGRReduceMotion() && UIView.areAnimationsEnabled;
    _rebasedOffset = @(animate ? offset : 0);
    if (animate) {
        [CATransaction begin];
        CASpringAnimation *motion = [CASpringAnimation animationWithKeyPath:@"bounds.origin.y"];
        motion.fromValue = @(offset);
        motion.toValue = @0;
        motion.stiffness = 100;
        motion.damping = 18;
        motion.duration = motion.settlingDuration;
        [_scroll.layer addAnimation:motion forKey:kReturnMotion];
        [self keepRowsThroughTransaction:_shown.allValues];
        motion.keyPath = @"position.y";
        motion.additive = YES;
        [_fade addAnimation:motion forKey:kReturnMotion];
        [CATransaction commit];
    }
    _scroll.contentOffset = CGPointZero;
    [self alignFade];
    [self placeLinesWithBudget:0];
    _rebasedOffset = nil;
    [self syncSungRowsAt:now];
    _syncingSung = NO;
    if (self.browsingEnded) self.browsingEnded();
}

// A tapped line glides to the anchor at once, and the stack with it: the clock is held at the line until
// the player reports the seek, which takes a few frames. Read before then, the position still on the line
// being sung put the stack back on it, and the seek's arrival then jumped it over to the tapped one.
- (void)glideTo:(NSInteger)ms {
    [self stir];
    _seekTo = ms;
    _seekAt = CACurrentMediaTime();
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(followSong) object:nil];
    if (_browsing) {
        [self returnFromBrowse];
        return;
    }
    if (!_tops) return;
    NSUInteger arrangement = _arrangement;
    double now = [self clockMs];
    _syncingSung = YES;
    [self arrangeAt:now glide:YES];
    // The line sung tapped again, off a page scrolled by hand: nothing moved on, so the stack is put back.
    if (_arrangement == arrangement) [self placeLinesWithBudget:INFINITY];
    [self syncSungRowsAt:now];
    _syncingSung = NO;
}

- (void)resumeBrowseReturn {
    if (!_browsing || _plain || _renderingSuspended || !SGViewForegroundActive(self) || _scroll.isTracking || _scroll.isDecelerating) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(followSong) object:nil];
    [self performSelector:@selector(followSong) withObject:nil afterDelay:kBrowseHold];
}

- (CGFloat)baselineOfLine:(UIView *)line at:(NSUInteger)index {
    CGPoint baseline = CGPointMake(0, _style.lyricBaselines[index].doubleValue);
    return [line convertPoint:baseline toView:_scroll].y;
}

- (NSNumber *)browseAnchorAt:(CGFloat *)viewportY {
    NSNumber *anchor = nil;
    *viewportY = CGFLOAT_MAX;
    if (_browsing) {
        if (_pinnedVerse && _shown[_pinnedVerse]) {
            *viewportY = _pinnedBaselineY;
            return _pinnedVerse;
        }
        CGRect viewport = _scroll.bounds;
        CGFloat scale = _scroll.traitCollection.displayScale;
        CGFloat first = CGFLOAT_MAX;
        for (NSNumber *key in _shown) {
            SGRKaraokeLineView *row = _shown[key];
            CGRect frame;
            CGFloat baseline = [row displayedBaseline:_style.lyricBaselines[key.unsignedIntegerValue].doubleValue
                                           projecting:row.lyricBounds frame:&frame];
            // A scaled row's fractional bottom can cross the pixel-aligned scroll edge without a visible pixel.
            if (CGRectGetHeight(CGRectIntersection(frame, viewport)) * scale >= 1 && CGRectGetMinY(frame) < first) {
                first = CGRectGetMinY(frame);
                anchor = key;
                *viewportY = baseline - CGRectGetMinY(viewport);
            }
        }
    }
    return anchor;
}

- (void)restoreAnchor:(NSUInteger)index viewportY:(CGFloat)y {
    UIView *line = [self viewForLine:index];
    if (!line) return;
    _pinnedVerse = @(index);
    CGFloat baseline = [self baselineOfLine:line at:index];
    _pinnedOffset = baseline - y;
    [self updateScrollExtent];
    _scroll.contentOffset = CGPointMake(_scroll.contentOffset.x, _pinnedOffset);
    _pinnedOffset = _scroll.contentOffset.y;
    _pinnedBaselineY = baseline - _pinnedOffset;
    [self alignFade];
}

@end
