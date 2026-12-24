CGFloat SGRAlbumPlaceLocalRow(UIView *row, UIView *title, UIView *artists) { HARNESS_FAIL(@"local row on an album"); }
BOOL SGRAlbumGlassImport(UICollectionViewCell *cell) { HARNESS_FAIL(@"import row on an album"); }
BOOL SGRAlbumLocalLineChanged(UIView *artists) { return NO; }
BOOL SGRShowDressRow(UICollectionViewCell *cell, UIView *row) { HARNESS_FAIL(@"episode on an album"); }
UICollectionViewLayoutAttributes *SGRShowFitRow(UICollectionViewCell *cell, UICollectionViewLayoutAttributes *result) {
    HARNESS_FAIL(@"episode sizing on an album");
}
void SGRShowRestoreRow(UICollectionViewCell *cell) {}
