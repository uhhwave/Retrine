// The redesign's search page: the white search field becomes a glass capsule with primary ink.
//
// Tree (trees/search.txt): SearchHeaderFind.SearchBar, a 370x48 Encore tertiary button painted
// white, r=6, holding SearchHeaderFind.SearchBarIcon and the placeholder label. The button class is
// shared app-wide, so the identifier names the one instance the page owns, with a wide light button
// as the fallback for a build that stops setting it.
//
// Two things about the colors. The glyph is an SPTEncoreIconView, which bakes its color into what
// it draws, so tintColor never reaches it and setForegroundColor: is the way in. And coming back
// from the full screen search (trees/search opened.txt, a page of its own that this leaves alone)
// Spotify configures the field for a white background again, black glyph and black text, after the
// layout pass that styled it: both are then invisible on the glass until the next pass, a second or
// so later. So the two setters are refused for as long as the field is a capsule.
#import "Core/SGCore.h"
#import "Diagnostics/Diagnostics.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Settings/SGPageTheme.h"
#import "Shared/WireGuard/SGWGABI.h"

// Spotify's glyph view, resolved at runtime; declared on UIView so the call and the hook below
// share one declaration.
@interface UIView (SGEncoreIcon)
- (void)setForegroundColor:(UIColor *)color;
@end

static char kStyledKey, kListenerGlassKey;
static __weak UIView *sg_searchField;

static BOOL isSearchField(UIView *button) {
    if ([button.accessibilityIdentifier isEqualToString:@"SearchHeaderFind.SearchBar"]) return YES;
    return SGIsLightColor(button.layer.backgroundColor);
}

static void fieldInk(UIView *view, UIColor *color) {
    if ([view isKindOfClass:UILabel.class]) {
        ((UILabel *)view).textColor = color;
    } else if (SGClassNamed(view.class, @"IconView")) {
        if ([view respondsToSelector:@selector(setForegroundColor:)]) [view setForegroundColor:color];
        else view.tintColor = color;
    }
}

// Debug builds only. The second the field stays invisible after the full screen search closes is
// too short to catch in a tree, so every pass over the field says what it looked like, and the
// silence before the first line says the field did not exist yet.
static void traceField(UIView *button, NSString *when) {
    if (!SGIsDebugBuild()) return;
    UIView *pane = nil, *dim = nil;
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UIVisualEffectView.class]) pane = sub;
    }
    for (UIView *v = button; v && !dim; v = v.superview) {
        if (v.hidden || v.alpha < 0.99) dim = v;
    }
    SGLog(@"search field %@: window %d, %@, pane %@, hidden by %@", when, button.window != nil,
          NSStringFromCGSize(button.bounds.size), pane ? @"attached" : @"missing",
          dim ? NSStringFromClass(dim.class) : @"nothing");
}

// traceField only says what the field looked like at a layout pass, and the second it is invisible
// for holds no layout pass at all: coming back from the full screen search the last pass before it
// lands is 1077ms earlier (a log of three trips in and out). So the field is put on a clock of its
// own as well, sampled every 50ms for the two seconds after it comes back into a window, which is
// the window the glitch lives in. Debug builds only, like the rest of the tracing.
static void sampleField(__weak UIView *weakButton, int step) {
    UIView *button = weakButton;
    if (!button || step > 40) return;
    UIWindow *window = button.window;
    UIView *dim = nil;
    for (UIView *v = button; v && !dim; v = v.superview) {
        if (v.hidden || v.alpha < 0.99) dim = v;
    }
    UIView *pane = nil;
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UIVisualEffectView.class]) pane = sub;
    }
    CGColorRef fill = button.layer.backgroundColor;
    SGLog(@"search field +%4dms: window %d, in window %@, alpha %.2f hidden %d, dimmed by %@, pane %@ alpha %.2f, fill alpha %.2f, radius %.1f",
          step * 50, window != nil,
          NSStringFromCGRect([button convertRect:button.bounds toView:window]),
          button.alpha, button.hidden, dim ? NSStringFromClass(dim.class) : @"nothing",
          pane ? @"attached" : @"missing", pane ? pane.alpha : -1,
          fill ? CGColorGetAlpha(fill) : -1, button.layer.cornerRadius);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        sampleField(weakButton, step + 1);
    });
}

// One burst per arrival, so three trips in and out read as three bursts rather than three overlaid.
static void traceFieldArriving(UIView *button) {
    if (!SGIsDebugBuild() || !button.window) return;
    static NSTimeInterval last;
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    if (now - last < 2.5) return;
    last = now;
    sampleField(button, 0);
}

static const CGFloat kSearchCornerLimit = 26;

static UIView *fieldGlass(UIView *host) {
    UIView *glass = SGGlassAt(host, 0);
    // The listener's material, tint and touch response (Appearance), once per pane: a pass hands back the same one.
    if ([glass isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)glass).effect && !objc_getAssociatedObject(glass, &kListenerGlassKey) && !SGBelowiOS26()) {
        ((UIVisualEffectView *)glass).effect = SGRGlassEffect();
        objc_setAssociatedObject(glass, &kListenerGlassKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIUserInterfaceStyle style = SGPageColors ? SGPageColors.style : UIUserInterfaceStyleDark;
    if (glass.overrideUserInterfaceStyle != style) glass.overrideUserInterfaceStyle = style;
    glass.frame = host.bounds;
    CGFloat radius = host.bounds.size.height / 2;
    SGShapeGlass(glass, MIN(radius, kSearchCornerLimit), radius <= kSearchCornerLimit);
    return glass;
}

static void styleSearchField(UIView *button) {
    CGSize size = button.bounds.size;
    if (size.width < 200 || size.height < 40) return;
    if (size.height > 60 && ![button.accessibilityIdentifier isEqual:@"SearchHeaderFind.SearchBar"]) return;
    BOOL styled = [objc_getAssociatedObject(button, &kStyledKey) boolValue];
    if (!styled && !isSearchField(button)) return;
    if (!styled) objc_setAssociatedObject(button, &kStyledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (sg_searchField != button) sg_searchField = button;

    button.layer.backgroundColor = NULL;
    button.layer.cornerRadius = MIN(size.height / 2, kSearchCornerLimit);
    button.layer.cornerCurve = kCACornerCurveContinuous;
    SGGlassInteractive(button, fieldGlass(button));

    UIColor *color = SGRPrimary();
    SGForEachView(button, ^(UIView *v) { fieldInk(v, color); });
    traceField(button, @"styled");
}

void SGRRefreshSearchField(void) {
    UIView *button = sg_searchField;
    if (button.window) styleSearchField(button);
}

// The pop animator adds its tap proxy after assembling the stand-ins, before starting the animation.
%group SGRSearchTransition
%hook SGRSearchProxy
- (void)didMoveToSuperview {
    %orig;
    UIView *proxy = (UIView *)self, *container = proxy.superview, *field = sg_searchField;
    if (!container || ![field.accessibilityIdentifier isEqual:@"SearchHeaderFind.SearchBar"]) return;

    UIView *page = field;
    while (page && page.superview != container) page = page.superview;
    if (!page) return;
    NSArray<UIView *> *parts = page.subviews.lastObject.subviews;
    // SearchToBrowseBarPopAnimator: page bitmap, Browse field bitmap, outgoing field.
    // The bitmap has the ink but not the live backdrop. Draw the ink above its glass.
    if (parts.count == 3 && [parts[0] isKindOfClass:UIImageView.class] &&
        [parts[1] isKindOfClass:UIImageView.class] && parts[1].clipsToBounds &&
        [parts[2] isMemberOfClass:UIView.class]) {
        UIImageView *image = (UIImageView *)parts[1];
        if (!image.image || image.subviews.count) return;
        UIImageView *ink = [[UIImageView alloc] initWithImage:image.image];
        ink.frame = image.bounds;
        ink.contentMode = image.contentMode;
        image.image = nil;
        fieldGlass(image).autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        ink.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [image addSubview:ink];
    }
}
%end
%end

// Push only installs a proxy for SearchBarSearch.BackButton, not the CancelButton layout.
static void stylePushBacking(UIView *container) {
    NSArray<UIView *> *siblings = container.subviews;
    for (NSUInteger i = 1; i < siblings.count; i++) {
        UIView *backing = siblings[i - 1], *snapshot = siblings[i];
        if (![backing isMemberOfClass:UIView.class] || ![backing.backgroundColor isEqual:UIColor.whiteColor] ||
            backing.userInteractionEnabled || !backing.clipsToBounds || !snapshot.clipsToBounds ||
            !CGRectEqualToRect(backing.frame, snapshot.frame)) continue;
        backing.backgroundColor = UIColor.clearColor;
        fieldGlass(backing).autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        return;
    }
}

%group SGRSearchPushTransition
%hook SGRSearchPush
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    // Spotify starts its cached animator inside %orig. Without a destination the builder
    // completes the transition immediately instead of caching it, so leave that path alone.
    if ([context viewControllerForKey:UITransitionContextToViewControllerKey])
        [(id<UIViewControllerAnimatedTransitioning>)self interruptibleAnimatorForTransition:context];
    %orig;
}
- (id)interruptibleAnimatorForTransition:(id<UIViewControllerContextTransitioning>)context {
    id animator = %orig;
    stylePushBacking(context.containerView);
    return animator;
}
%end
%end

%hook _TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button8Tertiary
- (void)layoutSubviews {
    %orig;
    styleSearchField((UIView *)self);
}
// Back from the full screen search the field is styled before it draws, not a layout pass later.
- (void)didMoveToWindow {
    %orig;
    if (isSearchField((UIView *)self)) {
        traceField((UIView *)self, @"moved");
        traceFieldArriving((UIView *)self);
    }
    styleSearchField((UIView *)self);
}
// Spotify builds the field's content again when the page comes back, which can take the pane out
// with it; waiting for the next layout pass to put it back would leave the capsule blank.
- (void)didAddSubview:(UIView *)subview {
    %orig;
    if (![subview isKindOfClass:UIVisualEffectView.class]) styleSearchField((UIView *)self);
}
%end

%hook UILabel
- (void)setTextColor:(UIColor *)color {
    if (!sg_searchField.window) {
        %orig;
        return;
    }
    %orig(SGIsInside((UIView *)self, sg_searchField) ? SGRPrimary() : color);
}
%end

%hook SPTEncoreIconView
- (void)setForegroundColor:(UIColor *)color {
    if (!sg_searchField.window) {
        %orig;
        return;
    }
    %orig(SGIsInside((UIView *)self, sg_searchField) ? SGRPrimary() : color);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    NSString *proxyName = @"_TtC18Search_FeatureImplP33_559EC12468D116245D704246CB34AE0722TransitionProxyControl";
    Class proxy = NSClassFromString(proxyName);
    if ([proxy isSubclassOfClass:UIControl.class]) %init(SGRSearchTransition, SGRSearchProxy = proxy);
    NSString *pushName = @"_TtC18Search_FeatureImplP33_559EC12468D116245D704246CB34AE0729BrowseToSearchBarPushAnimator";
    Class push = NSClassFromString(pushName);
    if (SGWGMethodMatches(class_getInstanceMethod(push, @selector(animateTransition:)), "v", @[@"@"]) &&
        SGWGMethodMatches(class_getInstanceMethod(push, @selector(interruptibleAnimatorForTransition:)), "@", @[@"@"])) {
        %init(SGRSearchPushTransition, SGRSearchPush = push);
    }
    SGRequireClasses(@[@"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button8Tertiary", @"SPTEncoreIconView", proxyName, pushName]);
}
