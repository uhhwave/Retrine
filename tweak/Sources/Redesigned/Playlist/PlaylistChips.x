#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Playlist.h"

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    Class chip = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView");
    SGRPassView(chip, ^(UIView *v) {
        if (v.window && SGRPlaylistHeaderOf(v)) SGRGlassEncoreChip(v);
    });
    SGRPassView(NSClassFromString(@"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button7Primary"), ^(UIView *v) {
        for (UIView *row = v.superview; row; row = row.superview) {
            if ([row.accessibilityIdentifier isEqual:SGRPlaylistCurationIdentifier] && SGRPlaylistHeaderOf(row)) {
                SGRGlassFlatBox(v, NO);
                return;
            }
            if ([row isKindOfClass:UICollectionView.class]) break;
        }
    });
}
