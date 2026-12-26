UIColor *SGRPageSecondary(void) { return UIColor.lightGrayColor; }
#ifndef SGR_TRACK_LINKS_RESTYLE
UIView *SGRListRowIn(UIView *cell) { return nil; }
BOOL SGRSetRowPadding(UIView *row, CGFloat padding) { HARNESS_FAIL(@"unexpected Encore row"); }
BOOL SGRRowPadded(UIView *row) { return NO; }
#endif
CGFloat SGRAlbumPlaceLocalRow(UIView *row, UIView *title, UIView *artists) { HARNESS_FAIL(@"local row on an album"); }
BOOL SGRAlbumGlassImport(UICollectionViewCell *cell) { HARNESS_FAIL(@"import row on an album"); }
BOOL SGRAlbumLocalLineChanged(UIView *artists) { return NO; }
BOOL SGRShowDressRow(UICollectionViewCell *cell, UIView *row) { HARNESS_FAIL(@"episode on an album"); }
UICollectionViewLayoutAttributes *SGRShowFitRow(UICollectionViewCell *cell, UICollectionViewLayoutAttributes *result) {
    HARNESS_FAIL(@"episode sizing on an album");
}
void SGRShowRestoreRow(UICollectionViewCell *cell) {}
