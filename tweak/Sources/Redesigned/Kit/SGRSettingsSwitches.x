#import "Core/SGCore.h"
#import "Core/SGGlassThumb.h"
#import "Settings/SGPage.h"

static Class equalizer;
static BOOL isRowSwitch(UIControl *toggle) {
    return [toggle.accessibilityIdentifier isEqualToString:@"PreferenceRowSwitch.Switch"];
}

static BOOL eligible(UIControl *toggle) {
    if (!toggle.window || !SGUseLegacyGlass()) return NO;
    if (isRowSwitch(toggle)) return YES;
    for (UIResponder *owner = toggle.nextResponder; owner; owner = owner.nextResponder) {
        if (equalizer && [owner isKindOfClass:equalizer]) return YES;
        if ([owner isKindOfClass:UIViewController.class]) return SGIsPage(owner);
    }
    return NO;
}

static char kSettingsSlider;
static void updateSlider(UISlider *slider) {
    if (eligible(slider)) {
        objc_setAssociatedObject(slider, &kSettingsSlider, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGGlassThumbAttach(slider, CGSizeMake(34, 22));
    } else if (objc_getAssociatedObject(slider, &kSettingsSlider)) {
        objc_setAssociatedObject(slider, &kSettingsSlider, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGGlassThumbDetach(slider);
    }
}

%group LegacySliders
%hook UISlider
- (void)didMoveToWindow {
    %orig;
    updateSlider(self);
}
- (void)layoutSubviews {
    %orig;
    updateSlider(self);
}
%end
%end

static UIControl *rowOf(UISwitch *toggle, BOOL *enabled) {
    *enabled = YES;
    for (UIView *view = toggle.superview; view; view = view.superview) {
        if (![view isKindOfClass:UIControl.class]) continue;
        UIControl *control = (UIControl *)view;
        if (!control.enabled) *enabled = NO;
        if ([control.accessibilityIdentifier isEqualToString:@"PreferenceRowSwitch.ListRowButton"]) return control;
    }
    return nil;
}

// Spotify's row flips the switch itself before rendering the setting's actual value.
static __unsafe_unretained UISwitch *sTurning;
static NSUInteger sSets;
static BOOL sLastSet;

@interface SGRSettingsSwitchTarget : NSObject
@end

@implementation SGRSettingsSwitchTarget
- (void)turned:(UISwitch *)toggle {
    BOOL enabled;
    UIControl *row = rowOf(toggle, &enabled);
    if (!row || !enabled) {
        [toggle setOn:!toggle.isOn animated:YES];
        return;
    }
    sTurning = toggle;
    sSets = 0;
    [row sendActionsForControlEvents:UIControlEventTouchUpInside];
    sTurning = nil;
    if (sSets > 1 && sLastSet != toggle.isOn) [toggle setOn:sLastSet animated:YES];
}
@end

static void updateSwitch(UISwitch *toggle) {
    if (eligible(toggle)) SGGlassSwitchAttach(toggle); else SGGlassSwitchDetach(toggle);
    if (toggle.userInteractionEnabled || !toggle.window || !isRowSwitch(toggle)) return;
    BOOL enabled;
    if (!rowOf(toggle, &enabled)) return;
    static SGRSettingsSwitchTarget *target;
    if (!target) target = [SGRSettingsSwitchTarget new];
    [toggle addTarget:target action:@selector(turned:) forControlEvents:UIControlEventValueChanged];
    toggle.userInteractionEnabled = YES;
}

%hook UISwitch
- (void)didMoveToWindow {
    %orig;
    updateSwitch(self);
}
- (void)layoutSubviews {
    %orig;
    updateSwitch(self);
}
- (void)setOn:(BOOL)on animated:(BOOL)animated {
    if (self == sTurning) {
        sSets++;
        sLastSet = on;
        return;
    }
    if (on == self.isOn && self.window && isRowSwitch(self)) return;
    %orig;
    if (eligible(self)) SGGlassSwitchAttach(self);
}
- (void)setAccessibilityIdentifier:(NSString *)identifier {
    %orig;
    updateSwitch(self);
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    BOOL inside = %orig;
    return inside || SGGlassSwitchContains(self, point);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    if (!SGBelowiOS26() || !SGFlag(SGKeyLegacyGlass, NO)) return;
    equalizer = NSClassFromString(@"SPTEqualizerSwitchTableViewCell");
    %init(LegacySliders);
}
