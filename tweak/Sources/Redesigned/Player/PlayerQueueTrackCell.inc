static UIImageView *guideImage(UIView *view, UILayoutGuide *guide);

static UIView *rowGrip(UIView *view) {
    if (queueGrip(view)) return view;
    for (UIView *child in view.subviews) {
        UIView *grip = rowGrip(child);
        if (grip) return grip;
    }
    return nil;
}

@interface SGRQueueTrackCell : UITableViewCell
@property(nonatomic, weak) SGRPlayerQueueController *swipeOwner;
@property(nonatomic, strong) UIButton *pill;
@property(nonatomic, weak) UIView *grip;
@property(nonatomic) CGFloat revealOffset;
@property(nonatomic) CGFloat swipeWidth;
- (void)showPill:(UIAction *)action owner:(SGRPlayerQueueController *)owner sign:(CGFloat)sign;
- (void)positionSwipe:(CGFloat)offset;
- (void)slideTo:(CGFloat)offset animated:(BOOL)animated;
@property(nonatomic, weak) UIImageView *modeImage;
@property(nonatomic, weak) SGRPlayerQueueController *motionSheet;
- (UILayoutGuide *)artGuide;
@property (nonatomic, strong) SPTPlayerTrack *currentOccurrence;
@property (nonatomic, copy) NSArray<UIAccessibilityCustomAction *> *(^accessibilityActionsProvider)(void);
- (void)updateBars;
@end
@implementation SGRQueueTrackCell
- (void)showPill:(UIAction *)action owner:(SGRPlayerQueueController *)owner sign:(CGFloat)sign {
    self.swipeOwner = owner;
    self.clipsToBounds = YES;
    self.grip = rowGrip(self);
    UIButtonConfiguration *style = UIButtonConfiguration.filledButtonConfiguration;
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.baseBackgroundColor = (action.attributes & UIMenuElementAttributesDestructive) ? UIColor.systemRedColor : UIColor.systemIndigoColor;
    style.baseForegroundColor = UIColor.whiteColor;
    style.image = action.image;
    style.imagePadding = 6;
    style.attributedTitle = [[NSAttributedString alloc] initWithString:action.title attributes:@{
        NSFontAttributeName: SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryLarge)
    }];
    self.pill = [UIButton buttonWithConfiguration:style primaryAction:nil];
    _pill.accessibilityElementsHidden = YES;
    _pill.titleLabel.adjustsFontSizeToFitWidth = YES;
    _pill.titleLabel.numberOfLines = 1;
    [_pill addTarget:owner action:@selector(commitRowSwipe) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_pill];
    _swipeWidth = CGRectGetWidth(self.bounds);
    CGFloat width = MIN(_pill.intrinsicContentSize.width, _swipeWidth * 0.46);
    _revealOffset = sign * (width + SGRPlayerSideMargin);
    [self positionSwipe:0];
}
- (void)positionSwipe:(CGFloat)offset {
    self.contentView.transform = CGAffineTransformMakeTranslation(offset, 0);
    _grip.transform = self.contentView.transform;
    CGFloat height = 44;
    CGFloat width = MAX(fabs(offset), fabs(_revealOffset)) - SGRPlayerSideMargin;
    CGFloat x = _revealOffset > 0 ? offset - width : CGRectGetWidth(self.bounds) + offset;
    _pill.frame = CGRectMake(x, CGRectGetMidY(self.bounds) - height / 2, width, height);
}
- (void)slideTo:(CGFloat)offset animated:(BOOL)animated {
    UIButton *pill = _pill;
    if (!pill) return;
    if (animated && !SGRReduceMotion()) {
        if (!offset) pill.userInteractionEnabled = NO;
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ [self positionSwipe:offset]; } completion:^(BOOL finished) {
            if (!offset && self.pill == pill) [self slideTo:0 animated:NO];
        }];
    } else {
        [self positionSwipe:offset];
        if (!offset) {
            [self.contentView.layer removeAnimationForKey:@"transform"];
            [_grip.layer removeAnimationForKey:@"transform"];
            [pill removeFromSuperview];
            _pill = nil;
            _grip = nil;
            _swipeOwner = nil;
        }
    }
}
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions {
    return self.accessibilityActionsProvider ? self.accessibilityActionsProvider() : nil;
}
- (UILayoutGuide *)artGuide {
    UIView *parent = self.contentView;
    if ([parent isKindOfClass:UIListContentView.class]) return ((UIListContentView *)parent).imageLayoutGuide;
    for (UIView *v in parent.subviews) if ([v isKindOfClass:UIListContentView.class]) return ((UIListContentView *)v).imageLayoutGuide;
    return nil;
}
- (void)updateBars {
    SPTPlayerTrack *row = self.currentOccurrence;
    if (!row || !SGRPlayingBarsEnabled()) { SGRWithdrawBars(self); return; }
    SPTPlayerTrack *playing = SGPlayerState().track;
    NSString *uid = queueValue(row, @"UID"), *playingUID = queueValue(playing, @"UID");
    NSString *uri = SGURIString(row.URI);
    BOOL hasUID = [uid isKindOfClass:NSString.class] && uid.length;
    BOOL playingHasUID = [playingUID isKindOfClass:NSString.class] && playingUID.length;
    if (!uri.length || ![uri isEqualToString:SGURIString(playing.URI)] ||
        hasUID != playingHasUID || (hasUID && ![uid isEqualToString:playingUID])) {
        SGRWithdrawBars(self);
        return;
    }
    UIView *parent = self.contentView;
    UILayoutGuide *guide = self.artGuide;
    SGRMountBars(self, guide.owningView ? parent : nil, [guide.owningView convertRect:guide.layoutFrame toView:parent],
                 SGCurrentVisualMode() ? SGRModeCoverRadius(guide.layoutFrame.size.width) : SGRRadiusThumb,
                 kCACornerCurveContinuous, NO, nil, nil);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (_pill && _swipeWidth != CGRectGetWidth(self.bounds)) [self.swipeOwner forgetSwipeCell:self];
    if (SGCurrentVisualMode()) {
        UILayoutGuide *guide = self.artGuide;
        UIView *owner = guide.owningView;
        UIImageView *image = self.modeImage;
        if (!image || !owner || ![image isDescendantOfView:owner] ||
            !CGRectEqualToRect([image convertRect:image.bounds toView:owner], guide.layoutFrame)) {
            UIImageView *next = owner && !CGRectIsEmpty(guide.layoutFrame) ? guideImage(owner, guide) : nil;
            if (image != next) {
                SGRModeRemoveReflection(image);
                self.modeImage = next;
                image = next;
            }
        }
        SGRModeFinishCover(image);
    }
    [self updateBars];
    if (self.motionSheet && [SGRExtraCovers() watch:self]) [self.motionSheet bindMotionCell:self];
}
- (void)prepareForReuse {
    [self.swipeOwner forgetSwipeCell:self];
    [self slideTo:0 animated:NO];
    self.motionSheet = nil;
    [SGRExtraCovers() forget:self];
    SGRForgetBarsRow(self, SGRBarsQueue);
    self.currentOccurrence = nil;
    self.accessibilityActionsProvider = nil;
    [super prepareForReuse];
}
@end
