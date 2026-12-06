#import "SGRAlertScreen.h"
#import "SGRSurface.h"
#import "Core/SGCore.h"
#import <objc/message.h>

typedef void (^SGAlertActionHandler)(UIAlertAction *);
static void *kActionEnabled = &kActionEnabled;

@implementation SGRAlertScreen {
    __weak UIAlertController *_alert;
    Ivar _handler;
    UIScrollView *_card;
    UIStackView *_content;
    NSMutableArray<UIButton *> *_buttons;
    NSArray<UIAlertAction *> *_actions;
    NSMutableArray<UIView *> *_fieldParents;
    CGFloat _originalAlpha;
    BOOL _originalAccessibilityHidden;
    BOOL _picked;
}

static char kNativeContent;
+ (void)rememberNativeContent:(UIAlertController *)alert {
    NSHashTable *native = [NSHashTable weakObjectsHashTable];
    for (UIView *view in alert.view.subviews) [native addObject:view];
    objc_setAssociatedObject(alert, &kNativeContent, native, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL hasCustomSubview(UIAlertController *alert) {
    NSHashTable *native = objc_getAssociatedObject(alert, &kNativeContent);
    for (UIView *view in alert.viewIfLoaded.subviews)
        if (![native containsObject:view]) return YES;
    return NO;
}

+ (instancetype)screenForAlert:(UIAlertController *)alert {
    if (![alert isMemberOfClass:UIAlertController.class] || !alert.actions.count) return nil;
    if (alert.preferredStyle == UIAlertControllerStyleActionSheet && (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ||
        alert.popoverPresentationController.sourceView || alert.popoverPresentationController.barButtonItem)) return nil;
    SEL custom = NSSelectorFromString(@"contentViewController");
    if (![alert respondsToSelector:custom] || ((id (*)(id, SEL))objc_msgSend)(alert, custom)) return nil;
    if (hasCustomSubview(alert)) return nil;
    Ivar handler = class_getInstanceVariable(UIAlertAction.class, "_handler");
    if (!handler || strcmp(ivar_getTypeEncoding(handler), "@?") != 0) return nil;
    for (UIAlertAction *action in alert.actions) if (![action isMemberOfClass:UIAlertAction.class]) return nil;
    SGRAlertScreen *screen = [self new];
    screen->_alert = alert;
    screen->_handler = handler;
    screen.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    return screen;
}

- (BOOL)show {
    if (hasCustomSubview(_alert)) {
        [self detach];
        return NO;
    }
    UIView *native = _alert.viewIfLoaded;
    UIView *host = _alert.presentationController.containerView;
    if (!host || ![native isDescendantOfView:host]) return YES;
    if (self.superview) {
        if (native.alpha != 0) native.alpha = 0;
        return YES;
    }
    _originalAlpha = native.alpha;
    _originalAccessibilityHidden = native.accessibilityElementsHidden;
    self.frame = host.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.accessibilityViewIsModal = YES;
    self.isAccessibilityElement = NO;
    [host addSubview:self];
    native.alpha = 0;
    native.accessibilityElementsHidden = YES;
    // UIKit's original presentation already dims the presenting page.
    if (_alert.preferredStyle == UIAlertControllerStyleActionSheet)
        [self addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    _card = [UIScrollView new];
    [self addSubview:_card];
    _content = [UIStackView new];
    _content.axis = UILayoutConstraintAxisVertical;
    _content.spacing = 8;
    [_card addSubview:_content];
    for (NSString *text in @[_alert.title ?: @"", _alert.message ?: @""]) {
        if (!text.length) continue;
        UILabel *label = [UILabel new];
        label.text = text;
        label.textColor = UIColor.whiteColor;
        label.font = [UIFont preferredFontForTextStyle:_content.arrangedSubviews.count ? UIFontTextStyleBody : UIFontTextStyleHeadline];
        label.adjustsFontForContentSizeCategory = YES;
        label.numberOfLines = 0;
        label.textAlignment = NSTextAlignmentCenter;
        [_content addArrangedSubview:label];
    }
    _fieldParents = [NSMutableArray array];
    for (UITextField *field in _alert.textFields) {
        [_fieldParents addObject:field.superview ?: (id)NSNull.null];
        [_content addArrangedSubview:field];
    }
    _buttons = [NSMutableArray array];
    _actions = _alert.actions.copy;
    for (UIAlertAction *action in _actions) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *config = UIButtonConfiguration.tintedButtonConfiguration;
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.title = action.title;
        config.baseForegroundColor = action.style == UIAlertActionStyleDestructive ? UIColor.systemRedColor : UIColor.whiteColor;
        button.configuration = config;
        button.enabled = action.enabled;
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
        [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [_content addArrangedSubview:button];
        [_buttons addObject:button];
        [action addObserver:self forKeyPath:@"enabled" options:0 context:kActionEnabled];
    }
    return YES;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
    if (@available(iOS 15, *)) {
        CGRect keyboard = self.keyboardLayoutGuide.layoutFrame;
        if (!CGRectIsEmpty(keyboard)) area.size.height = MIN(CGRectGetHeight(area), CGRectGetMinY(keyboard) - CGRectGetMinY(area));
    }
    BOOL sheet = _alert.preferredStyle == UIAlertControllerStyleActionSheet;
    CGFloat width = MIN(sheet ? 420 : 300, CGRectGetWidth(area) - 16);
    CGFloat inner = width - 32;
    CGFloat content = [_content systemLayoutSizeFittingSize:CGSizeMake(inner, UIViewNoIntrinsicMetric)
        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
    CGFloat height = MIN(content + 40, CGRectGetHeight(area));
    _card.frame = CGRectMake(CGRectGetMidX(area) - width / 2, sheet ? CGRectGetMaxY(area) - height : CGRectGetMidY(area) - height / 2, width, height);
    _content.frame = CGRectMake(16, 20, inner, content);
    _card.contentSize = CGSizeMake(width, content + 40);
    SGRSurfaceIn(_card, 35);
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kActionEnabled) { [super observeValueForKeyPath:path ofObject:object change:change context:context]; return; }
    NSUInteger index = [_actions indexOfObjectIdenticalTo:object];
    if (index < _buttons.count) _buttons[index].enabled = ((UIAlertAction *)object).enabled;
}
- (void)choose:(UIButton *)button {
    NSUInteger index = [_buttons indexOfObjectIdenticalTo:button];
    if (_picked || index == NSNotFound) return;
    UIAlertAction *action = _actions[index];
    if (!action.enabled) return;
    _picked = YES;
    SGAlertActionHandler handler = object_getIvar(action, _handler);
    UIAlertController *original = _alert;
    [original dismissViewControllerAnimated:YES completion:^{ if (handler) handler(original.actions[index]); }];
}
- (BOOL)cancel {
    for (UIAlertAction *action in _actions) if (action.enabled && action.style == UIAlertActionStyleCancel) {
        [self choose:_buttons[[_actions indexOfObjectIdenticalTo:action]]];
        return YES;
    }
    return NO;
}
- (BOOL)accessibilityPerformEscape { return [self cancel]; }
- (void)detach {
    if (!self.superview) return;
    _alert.viewIfLoaded.alpha = _originalAlpha;
    _alert.viewIfLoaded.accessibilityElementsHidden = _originalAccessibilityHidden;
    [_alert.textFields enumerateObjectsUsingBlock:^(UITextField *field, NSUInteger index, BOOL *stop) {
        UIView *parent = self->_fieldParents[index];
        if (parent != (id)NSNull.null) [parent addSubview:field];
    }];
    [self removeFromSuperview];
}
- (void)dealloc {
    for (NSUInteger i = 0; i < _buttons.count; i++)
        [_actions[i] removeObserver:self forKeyPath:@"enabled" context:kActionEnabled];
}
@end
