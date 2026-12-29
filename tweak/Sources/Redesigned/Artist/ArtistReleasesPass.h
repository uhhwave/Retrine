#import "ArtistDiscography.h"

BOOL SGRArtistHasPopularToggle(UICollectionView *list);

@interface SGRArtistDiscography (SGRReleasesPass)
+ (void)snapshotChanged:(UIViewController *)controller;
+ (void)chipsChanged:(UIView *)chips controller:(UIViewController *)controller;
+ (void)insetsChanged:(UICollectionView *)list controller:(UIViewController *)controller;
@end
