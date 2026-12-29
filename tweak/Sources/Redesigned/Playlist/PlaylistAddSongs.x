#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Playlist.h"

static char kBoxGlassKey;
static const CGFloat kTileSide = 48;

static BOOL isAddRow(UIView *view) {
    return [view.accessibilityIdentifier isEqual:@"PlaylistCuration.AddButton"] ||
           [view.accessibilityIdentifier isEqual:@"Components.UI.AddMediaRow"];
}

// A replacement tile can still be waiting for its holder to size it during a row-only update.
static void glassAddBoxes(UIView *holder) {
    if (SGRIsGlassShape(holder)) return;
    BOOL circle = CGSizeEqualToSize(holder.bounds.size, CGSizeMake(kTileSide, kTileSide));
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

static void mountRow(UICollectionViewCell *cell, UIView *row) {
    SGRObserveLayout(row, ^(UIView *laidOut) {
        if (isAddRow(laidOut)) styleRow(cellOf(laidOut), laidOut);
    });
    styleRow(cell, row);
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26() && !SGEnabled(SGRKeyGlassAddButtons)) return;
    Class elementCell = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell");
    if (!elementCell) return;
    SGRPassView(elementCell, ^(UIView *cell) {
        if (!cell.window) return;
        static char key;
        UIView *row = SGFindRemembered(cell, &key, ^BOOL(UIView *v) { return isAddRow(v); });
        if (row) mountRow((UICollectionViewCell *)cell, row);
    });
    // Element content can mount after the cell pass, and KVO-owned rows cannot be subclassed.
    // The holder gets its own attachment and layout even when the cell never lays out again.
    Class imageHolder = SGFileprivateViewClass("_TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder", UIView.class);
    SGRPassView(imageHolder, ^(UIView *holder) {
        if (!holder.window || !CGSizeEqualToSize(holder.bounds.size, CGSizeMake(kTileSide, kTileSide))) return;
        UICollectionViewCell *cell = cellOf(holder);
        if (![cell isKindOfClass:elementCell]) return;
        for (UIView *view = holder; view != cell; view = view.superview) {
            if (!isAddRow(view)) continue;
            mountRow(cell, view);
            break;
        }
    });
}
