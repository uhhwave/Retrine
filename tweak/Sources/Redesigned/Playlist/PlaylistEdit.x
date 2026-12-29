#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Playlist.h"

static char kToolbarGlassKey;

static BOOL inToolbar(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        if (SGClassEndsWith(v.class, @"ToolbarContainerView")) return YES;
    }
    return NO;
}

static void glassToolbarButton(UIView *button) {
    if (button.bounds.size.width < 1 || button.bounds.size.height < 1 || !inToolbar(button)) return;
    button.backgroundColor = UIColor.clearColor;
    UIView *fill = button.subviews.lastObject;
    if (fill.layer.backgroundColor) fill.layer.backgroundColor = NULL;
    SGRGlassCapsuleInside(button, &kToolbarGlassKey, button.bounds.size, NO);
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) {
        if (SGHidden(SGRKeyPlaylistGlassChips)) {
            Class primary = NSClassFromString(@"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button7Primary");
            if (primary) SGRPassView(primary, ^(UIView *v) { glassToolbarButton(v); });
        }
        return;
    }
    for (NSString *name in @[@"_TtC27PlaylistEditing_ElementsKitP33_9302ABB944D0C54680A2FE2D6926E6C820ToolbarContainerView",
                              @"_TtC27PlaylistEditing_ElementsKitP33_7FBA20123D4700488C697171FEE3067013PillStackView"])
        SGRPassView(NSClassFromString(name), ^(UIView *row) {
            SGRGlassIdentifiedControls(row, @[@"Encore.Button.Primary", @"Encore.Button.Secondary"]);
        });
}
