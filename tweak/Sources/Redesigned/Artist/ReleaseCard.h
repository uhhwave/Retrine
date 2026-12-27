#import <UIKit/UIKit.h>
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"

static const CGFloat SGRReleaseCoverSide = 156, SGRReleaseCaptionHeight = 56, SGRReleaseHeadingHeight = 48;

@interface SGRReleaseCard : UICollectionViewCell
@property (nonatomic, readonly) UIImageView *art;
@property (nonatomic) BOOL listRow;
- (void)display:(SGSpotifyRelease *)item detail:(NSString *)detail;
@end

@interface SGRDiscFlow : UICollectionViewFlowLayout @end
