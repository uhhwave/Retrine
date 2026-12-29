// Playlist redesign: no Sort chip in the row over the songs when the page's header has Sort already,
// and widens the closed curation row so the ⋯ sheet finds Mix and Select in any language (#708, #719, #729).
// Threading: main thread only.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Playlist.h"

static const CGFloat kGap = 8;
static char kSortKey, kMoveKey;

static BOOL sorts(UIView *cell) {
    for (UIView *content in cell.subviews) {
        if (strstr(class_getName(content.class), "PlaylistSortToolbar")) return YES;
    }
    return NO;
}

static void widen(UICollectionView *row, CGFloat width) {
    CGRect frame = row.frame;
    if (fabs(frame.size.width - width) <= 0.5) return;
    frame.size.width = width;
    row.frame = frame;
}

static BOOL closedCuration(UICollectionView *row) {
    if (!SGRPlaylistClosesCuration() || SGRPlaylistSelectHost(row)) return NO;
    // The free toolbar shares this class but stays visible even when curation is hidden.
    for (UIView *view = row.superview; view; view = view.superview) {
        if ([view isKindOfClass:UICollectionViewCell.class])
            return view.clipsToBounds && view.bounds.size.height == 0;
    }
    return NO;
}

static void leaveOutSort(UICollectionView *row) {
    UIView *page = row.window && row.superview ? SGRPlaylistPageOf(row) : nil;
    if (!page) return;
    if (closedCuration(row)) {
        widen(row, MAX(row.superview.bounds.size.width, row.contentSize.width));
        return;
    }
    if (row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) return;
    NSArray<NSNumber *> *sort = objc_getAssociatedObject(row, &kSortKey);
    BOOL inHeader = SGRPlaylistHeaderHasSort(page);
    if (sort && (!inHeader || fabs(sort[2].doubleValue - row.contentSize.width) > 0.5)) sort = nil;
    for (UICollectionViewCell *cell in row.visibleCells) {
        if (inHeader && sorts(cell)) sort = @[@(cell.center.x - cell.bounds.size.width / 2), @(cell.bounds.size.width + kGap), @(row.contentSize.width)];
    }
    objc_setAssociatedObject(row, &kSortKey, sort, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat from = sort ? sort[0].doubleValue : CGFLOAT_MAX, room = sort ? sort[1].doubleValue : 0;
    for (UICollectionViewCell *cell in row.visibleCells) {
        CGFloat x = cell.center.x - cell.bounds.size.width / 2;
        BOOL itself = inHeader && sorts(cell);
        BOOL moved = x > from + 0.5;
        CGAffineTransform move = CGAffineTransformMakeTranslation(moved ? -room : 0, 0);
        objc_setAssociatedObject(cell, &kMoveKey, moved ? @(-room) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!CGAffineTransformEqualToTransform(cell.transform, move)) cell.transform = move;
        if (cell.alpha != (itself ? 0 : 1)) cell.alpha = itself ? 0 : 1;
        cell.userInteractionEnabled = !itself;
    }
    widen(row, row.superview.bounds.size.width + room);
}

%group SGRSortChipCell
%hook ActionsBarChipCell
- (void)setTransform:(CGAffineTransform)transform {
    NSNumber *move = objc_getAssociatedObject(self, &kMoveKey);
    if (move && CGAffineTransformIsIdentity(transform)) transform = CGAffineTransformMakeTranslation(move.doubleValue, 0);
    %orig(transform);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class rowClass = SGRPlaylistSortRowClass();
    if (rowClass) SGRPassView(rowClass, ^(UIView *row) { leaveOutSort((UICollectionView *)row); });
    Class cell = NSClassFromString(@"_TtC21Reprise_ActionsBarKit18ActionsBarChipCell")
        ?: NSClassFromString(@"Reprise_ActionsBarKit.ActionsBarChipCell");
    if (cell) %init(SGRSortChipCell, ActionsBarChipCell = cell);
}
