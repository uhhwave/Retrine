#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"

static char kTileGlassKey;
static const CGFloat kTileRadius = 12;

static void dressTile(UIView *box) {
    if (![box.accessibilityIdentifier isEqualToString:@"QuickSettingsButton"] || !box.window || box.bounds.size.width < 1) return;
    CGRect bounds = box.layer.bounds;
    for (CALayer *layer in box.layer.sublayers) {
        if (![layer isKindOfClass:CAShapeLayer.class] || !CGRectEqualToRect(layer.frame, bounds)) continue;
        // Encore refills the full-size layer on layout. Leave its inset press highlight alone.
        if (!layer.hidden) layer.hidden = YES;
    }
    UIView *pane = SGRGlassCapsuleInside(box, &kTileGlassKey, bounds.size, NO);
    SGShapeGlass(pane, kTileRadius, NO);
    if ([box.superview isKindOfClass:UIControl.class]) SGRGlassBacks(pane, (UIControl *)box.superview);
}

%ctor {
    if (!SGRedesignedUI()) return;
    Class page = NSClassFromString(@"_TtC21Settings_PlatformImpl26SettingsListViewController");
    if (page) SGRPassController(page, ^(UIViewController *c) {
        if (c.viewIfLoaded.window) SGForEachView(c.view, ^(UIView *view) { dressTile(view); });
    });
    else SGLog(@"class Settings_PlatformImpl.SettingsListViewController not found, the settings tiles stay gray");
}
