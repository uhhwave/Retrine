#import <UIKit/UIKit.h>

static const CGFloat SGNativeCoverMinWidth = 200;

BOOL SGNativeIsCoverCell(UIView *view);
UIView *SGNativeFrontCell(UIScrollView *list);
UIImageView *SGNativeCoverImage(UIView *root);
UIImage *SGNativeArtwork(UIView *cell, BOOL *missing);
UIView *SGNativeCoverTilt(UIView *cell);
void SGNativeForgetCover(UIView *cell);
