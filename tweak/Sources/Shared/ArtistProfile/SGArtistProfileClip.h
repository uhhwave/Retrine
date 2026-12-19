#import "SGArtistProfileStore.h"

@interface SGArtistProfileClip : UIImageView
@property (nonatomic, readonly) SGArtistProfile *profile;
- (void)observePlayer:(NSNotificationName)notification coverage:(CGRect (^)(UIWindow *))coverage;
- (void)show:(SGArtistProfile *)profile header:(UIView *)header collapsed:(BOOL)collapsed;
+ (void)controller:(UIViewController *)owner visible:(BOOL)visible;
@end
