static const CGFloat kEdgeFade = 0.1;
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

// The lines fade out above the bottom row (the mic and the extras button) and stay clear under
// it, so none is read through the credit; with nothing there they fade out at the bottom edge.
- (void)clearBottomRow {
    CGFloat height = self.bounds.size.height;
    if (height <= 0) return;
    CGFloat floor = height;
    if (cornerControlShown(_sing)) floor = MIN(floor, CGRectGetMinY(_sing.frame));
    if (cornerControlShown(_extrasBox)) floor = MIN(floor, CGRectGetMinY(_extrasBox.frame));
    // Study fits the sung word and paged gloss right up to the controls; don't fade the gloss.
    BOOL study = _sizePlace == SGRLyricsPlacePlayer && _style.study && floor < height;
    if (floor < height && !study) floor -= kControlClearance;
    CGFloat bottom = MAX(0, floor / height);
    CGFloat edge = MIN(kEdgeFade, bottom / 2);
    // Only the one-column player anchors below a header. Keep that space inside the mask, not the sung offset.
    CGFloat top = _sizePlace == SGRLyricsPlacePlayer ? MIN(kHeaderClearance, _anchorTop) / height : 0;
    CGFloat fade = study ? 0 : edge;
    NSArray *locations = @[@(MIN(top, edge)), @(edge), @(bottom - fade), @(bottom), @1];
    if ([_fade.locations isEqualToArray:locations]) return;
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
