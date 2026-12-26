#import "SGGlassNotice.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Shared/Player/QueueToast.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"

NSString *const SGNoticeWorking = @"waveform";
static __weak SGGlassNotice *sg_progress;
static __weak SGGlassNotice *sg_offer;

@implementation SGGlassNotice {
    UIVisualEffectView *_glass;
    UIStackView *_content;
    NSString *_symbol;
    NSString *_title;
    BOOL _leaving;
    BOOL _compact;
    dispatch_block_t _action, _waiting;
    NSString *_waitingTitle;
    NSMutableArray<void (^)(NSString *)> *_whenLeft;
    NSString *_replacement;
}

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    [self showIn:window title:title detail:detail symbol:symbol compact:NO swipe:NO seconds:0 persistent:NO];
}

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol
       compact:(BOOL)compact swipe:(BOOL)swipe seconds:(NSInteger)seconds persistent:(BOOL)persistent {
    if (!window) return;
    SGGlassNotice *offer = sg_offer;
    if (persistent && offer && offer.window == window) {
        __weak UIWindow *weakWindow = window;
        offer->_waitingTitle = title;
        offer->_waiting = ^{ [self showIn:weakWindow title:title detail:detail symbol:symbol persistent:YES]; };
        return;
    }
    NSString *message = detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title;
    SGGlassNotice *notice;
    for (UIView *view in window.subviews) {
        if ([view isKindOfClass:self]) {
            notice = (SGGlassNotice *)view;
            break;
        }
    }
    if (notice) [NSObject cancelPreviousPerformRequestsWithTarget:notice selector:@selector(dismiss) object:nil];
    if (!notice || notice->_leaving || notice->_compact != compact || notice.userInteractionEnabled != swipe ||
        ![notice.accessibilityLabel isEqual:message] || ![notice->_symbol isEqual:symbol]) {
        if (notice) notice->_replacement = title;
        [notice removeFromSuperview];
        notice = [self new];
        notice->_compact = compact;
        notice.userInteractionEnabled = swipe;
        if (swipe) {
            UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:notice action:@selector(dismiss)];
            down.direction = UISwipeGestureRecognizerDirectionDown;
            [notice addGestureRecognizer:down];
        }
        notice.accessibilityLabel = message;
        [notice presentIn:window title:title detail:detail symbol:symbol];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
    }
    if (persistent) {
        sg_progress = notice;
        return;
    }
    NSTimeInterval readingTime = seconds ?: (detail.length ? 2.5 : 4);
    [notice performSelector:@selector(dismiss) withObject:nil afterDelay:readingTime inModes:@[NSRunLoopCommonModes]];
}

- (void)presentIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    self.isAccessibilityElement = YES;
    self.accessibilityHint = SGL(@"settings.album.queue.notice.hint", @"Double-tap to dismiss.");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [window addSubview:self];

    _glass = [[UIVisualEffectView alloc] initWithEffect:nil];
    _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_glass];
    _symbol = [symbol copy];
    _title = [title copy];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
    icon.tintColor = UIColor.whiteColor;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    if (@available(iOS 17.0, *)) {
        if (symbol == SGNoticeWorking && !UIAccessibilityIsReduceMotionEnabled())
            [icon addSymbolEffect:[NSSymbolVariableColorEffect effect].effectWithIterative options:[NSSymbolEffectOptions optionsWithRepeating] animated:YES];
    }

    BOOL contrast = self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    UIStackView *words = [UIStackView new];
    words.axis = UILayoutConstraintAxisVertical;
    words.spacing = 2;
    UILabel *heading = [UILabel new];
    heading.text = title;
    heading.numberOfLines = 0;
    heading.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
    heading.textColor = UIColor.whiteColor;
    [words addArrangedSubview:heading];
    if (detail.length) {
        UILabel *caption = [UILabel new];
        caption.text = detail;
        caption.numberOfLines = 0;
        caption.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        caption.textColor = [UIColor colorWithWhite:1 alpha:contrast ? 1 : 0.82];
        [words addArrangedSubview:caption];
    }
    _content = [[UIStackView alloc] initWithArrangedSubviews:@[icon, words]];
    _content.alignment = UIStackViewAlignmentCenter;
    _content.spacing = 11;
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_content];
    UILayoutGuide *safe = window.safeAreaLayoutGuide;
    CGFloat horizontal = _compact ? 12 : 20;
    CGFloat vertical = _compact ? 6 : 13;
    [NSLayoutConstraint activateConstraints:@[
        [self.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        _action ? [self.topAnchor constraintEqualToAnchor:safe.topAnchor constant:48] :
                  [self.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [self.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-32],
        [self.widthAnchor constraintLessThanOrEqualToConstant:380],
        [self.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor],
        [_content.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:horizontal],
        [_content.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-horizontal],
        [_content.topAnchor constraintEqualToAnchor:self.topAnchor constant:vertical],
        [_content.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-vertical],
        [icon.widthAnchor constraintEqualToConstant:24],
        [icon.heightAnchor constraintEqualToConstant:24],
    ]];
    [window layoutIfNeeded];
    UIVisualEffect *effect = nil;
    UIColor *fill = UIColor.clearColor;
    if (UIAccessibilityIsReduceTransparencyEnabled() || contrast) {
        fill = contrast ? UIColor.blackColor : [UIColor colorWithWhite:0.14 alpha:1];
    } else {
        effect = SGGlassEffect();
        // Keep white type readable even over light artwork.
        if ([effect respondsToSelector:@selector(setTintColor:)]) [(id)effect setTintColor:[UIColor colorWithWhite:0 alpha:0.48]];
    }
    _content.alpha = 0;
    [self animateShown:YES effect:effect fill:fill];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _glass.frame = self.bounds;
    SGShapeGlass(_glass, 26, self.bounds.size.height <= 68);
}

- (void)animateShown:(BOOL)shown effect:(UIVisualEffect *)effect fill:(UIColor *)fill {
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    CGAffineTransform tucked = CGAffineTransformMakeScale(0.92, 0.92);
    if (shown && !still) self.transform = tucked;
    void (^changes)(void) = ^{
        self.transform = shown || still ? CGAffineTransformIdentity : tucked;
        self->_glass.effect = effect;
        self->_glass.backgroundColor = fill;
        self->_content.alpha = shown ? 1 : 0;
    };
    void (^finish)(BOOL) = ^(BOOL finished) {
        if (!shown) [self removeFromSuperview];
    };
    UIViewAnimationOptions options = UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction;
    if (still) {
        [UIView animateWithDuration:0.2 delay:0 options:options animations:changes completion:finish];
    } else {
        [UIView animateWithDuration:shown ? 0.42 : 0.28 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0
                            options:options animations:changes completion:finish];
    }
}

- (void)dismiss {
    if (_leaving) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dismiss) object:nil];
    _leaving = YES;
    [self animateShown:NO effect:nil fill:UIColor.clearColor];
}

- (BOOL)accessibilityActivate {
    if (_leaving) return NO;
    if (_action) _action();
    [self dismiss];
    return YES;
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.superview || !_action) return;
    if (sg_offer == self) sg_offer = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dismiss) object:nil];
    _action = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        for (void (^block)(NSString *) in self->_whenLeft) block(self->_replacement ?: self->_title);
        if (self->_waiting && !self->_replacement) self->_waiting();
    });
}

- (void)accessibilityElementDidBecomeFocused {
    if (_action) [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dismiss) object:nil];
}
- (void)accessibilityElementDidLoseFocus {
    if (_action && !_leaving) [self scheduleOfferDismissal];
}
- (void)scheduleOfferDismissal {
    NSTimeInterval stay = UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsSwitchControlRunning() ? 20 : 6;
    [self performSelector:@selector(dismiss) withObject:nil afterDelay:stay inModes:@[NSRunLoopCommonModes]];
}
- (void)takeOffer {
    [self accessibilityActivate];
}
@end

@implementation SGGlassNotice (PlaybackOffers)
+ (void)offerIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail label:(NSString *)label
         symbol:(NSString *)symbol action:(dispatch_block_t)action {
    if (!window) return;
    SGGlassNotice *notice = [self new];
    notice->_action = [action copy];
    notice->_whenLeft = [NSMutableArray array];
    SGGlassNotice *prior = sg_offer;
    if (prior) {
        prior->_replacement = title;
        notice->_waitingTitle = prior->_waitingTitle;
        notice->_waiting = prior->_waiting;
        [prior removeFromSuperview];
    }
    sg_offer = notice;
    [notice presentIn:window title:title detail:detail symbol:symbol];
    notice.accessibilityTraits = UIAccessibilityTraitButton;
    notice.accessibilityHint = SGL(@"playback.resume.hint", @"Plays from where you stopped.");
    notice.accessibilityLabel = label;
    [notice addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:notice action:@selector(takeOffer)]];
    UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:notice action:@selector(dismiss)];
    up.direction = UISwipeGestureRecognizerDirectionUp;
    [notice addGestureRecognizer:up];
    [notice scheduleOfferDismissal];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, label);
}
+ (BOOL)whenOfferLeaves:(void (^)(NSString *))block {
    SGGlassNotice *notice = sg_offer;
    if (notice) [notice->_whenLeft addObject:[block copy]];
    return notice != nil;
}
+ (BOOL)shows:(NSString *)title {
    SGGlassNotice *notice = sg_offer;
    return notice && !notice->_leaving && [notice->_title isEqual:title];
}
+ (BOOL)showsWork {
    SGGlassNotice *notice = sg_progress;
    return notice && !notice->_leaving && notice.superview;
}
@end

@implementation SGGlassNotice (Progress)
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent {
    [self showIn:window title:title detail:detail symbol:symbol compact:NO swipe:NO
          seconds:[symbol hasPrefix:@"exclamationmark"] ? 4 : 0 persistent:persistent];
}
+ (void)hideTitled:(NSString *)title {
    SGGlassNotice *offer = sg_offer;
    if (offer && [offer->_waitingTitle isEqual:title]) offer->_waiting = nil;
    if ([self shows:title]) [offer dismiss];
    SGGlassNotice *notice = sg_progress;
    if (notice && [notice->_title isEqualToString:title]) [notice dismiss];
}
@end

void SGShowQueueConfirmation(UIWindow *window, NSString *detail) {
    SGQueueToastStyle style = SGInt(SGKeyQueueToastStyle, SGQueueToastDefault);
    if (style == SGQueueToastHidden) return;
    [SGGlassNotice showIn:window title:SGL(@"settings.album.queue.added", @"Added to Queue")
                   detail:detail symbol:@"text.line.last.and.arrowtriangle.forward"
                  compact:style == SGQueueToastCompact swipe:SGFlag(SGKeyQueueToastSwipe, NO) seconds:SGQueueToastSeconds() persistent:NO];
}
