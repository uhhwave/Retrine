#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Playlist.h"

static char kBoxGlassKey;

// The row, and the + tile in it, get their frames from layouts below the cell's, after its pass has returned: on a
// first display that pass sees a row with no width and a tile that is not 48pt yet, so each is styled again from its
// own layout, which runs once its frame is set.
static void glassAddBoxes(UIView *holder) {
    if (SGRIsGlassShape(holder)) return;
    BOOL circle = CGSizeEqualToSize(holder.bounds.size, CGSizeMake(48, 48));
    for (UIView *box in holder.subviews) {
        if (SGRIsGlassShape(box)) continue;
        glassAddBoxes(box);
        if (![box isMemberOfClass:UIView.class] || (!SGIsVisibleColor(box.layer.backgroundColor) && !objc_getAssociatedObject(box, &kBoxGlassKey))) continue;
        if (circle && CGSizeEqualToSize(box.bounds.size, holder.bounds.size)) {
            if (SGBelowiOS26()) SGRGlassFlatBox(box, NO);
            else SGRGlassAddBox(box, &kBoxGlassKey, SGRRadiusThumb);
        }
        else SGRObserveLayout(box, ^(UIView *laidOut) { glassAddBoxes(laidOut.superview); });
    }
}

static UICollectionViewCell *cellOf(UIView *row) {
    UIView *view = row.superview;
    while (view && ![view isKindOfClass:UICollectionViewCell.class]) view = view.superview;
    return (UICollectionViewCell *)view;
}

static void styleRow(UICollectionViewCell *cell, UIView *row) {
    if (!cell.window) return;
    UIBackgroundConfiguration *background = cell.backgroundConfiguration;
    if (background && ![background isEqual:UIBackgroundConfiguration.clearConfiguration])
        cell.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    SGRClearCellPaint(cell);
    glassAddBoxes(row);
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26() && !SGEnabled(SGRKeyGlassAddButtons)) return;
    SGRPassView(NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell"), ^(UIView *cell) {
        if (!cell.window) return;
        static char key;
        UIView *row = SGFindRemembered(cell, &key, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier isEqual:@"PlaylistCuration.AddButton"] || [v.accessibilityIdentifier isEqual:@"Components.UI.AddMediaRow"];
        });
        if (!row) return;
        SGRObserveLayout(row, ^(UIView *laidOut) { styleRow(cellOf(laidOut), laidOut); });
        styleRow((UICollectionViewCell *)cell, row);
    });
}
