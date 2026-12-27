static const CGFloat kEdgeFade = 0.1;
static const CGFloat kTopFadePoints = 36;
static const CGFloat kHeaderClearance = 12, kControlClearance = 8;

static CAGradientLayer *karaokeFade(void) {
    CAGradientLayer *fade = [CAGradientLayer layer];
    fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.whiteColor.CGColor,
                    (id)UIColor.whiteColor.CGColor, (id)UIColor.clearColor.CGColor, (id)UIColor.clearColor.CGColor];
    fade.locations = @[@0, @(kEdgeFade), @(1 - kEdgeFade), @1, @1];
    return fade;
}

static BOOL cornerControlShown(UIView *view) {
    return view.superview && !view.hidden && view.userInteractionEnabled;
}

- (void)clearBottomRow {
    CGFloat height = self.bounds.size.height;
    if (height <= 0) return;
    CGFloat floor = height;
    BOOL mic = cornerControlShown(_sing), extras = cornerControlShown(_extrasBox);
    BOOL player = _sizePlace == SGRLyricsPlacePlayer || _landscapePlayerColumn;
    BOOL behindMic = player && _extrasHidden && mic && !extras &&
        !cornerControlShown(_statusBox) && !_style.study && SGHidden(SGRKeyLyricsBehindMic);
    CGFloat clearance = behindMic ? height - CGRectGetMinY(_sing.frame) + kControlClearance : 0;
    BOOL clearanceChanged = clearance != _micScrollClearance;
    _micScrollClearance = clearance;
    if (mic && !behindMic) floor = MIN(floor, CGRectGetMinY(_sing.frame));
    if (extras) floor = MIN(floor, CGRectGetMinY(_extrasBox.frame));
    if (cornerControlShown(_rotateBox)) floor = MIN(floor, CGRectGetMinY(_rotateBox.frame));
    // Study fits the sung word and paged gloss right up to the controls; don't fade the gloss.
    BOOL study = player && _style.study && floor < height;
    if (floor < height && (!study || _landscapePlayerColumn)) floor -= kControlClearance;
    CGFloat bottom = MAX(0, floor / height);
    CGFloat edge = MIN(kEdgeFade, bottom / 2);
    // Only the one-column player anchors below a header. Keep that space inside the mask, not the sung offset.
    CGFloat top = _sizePlace == SGRLyricsPlacePlayer ? MIN(kHeaderClearance, _anchorTop) / height : 0;
    CGFloat fade = study ? 0 : edge;
    CGFloat upper = MIN(edge, kTopFadePoints / height);
    NSArray *locations = @[@(MIN(top, upper)), @(upper), @(bottom - fade), @(bottom), @1];
    if ([_fade.locations isEqualToArray:locations]) {
        if (clearanceChanged) [self updateScrollExtent];
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.locations = locations;
    [CATransaction commit];
#if SG_CLOVER
    SGPortLyricsChanged(self);
#endif
    if (_study) [self placeLinesWithBudget:0];
    [self updateScrollExtent];
}
