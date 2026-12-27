#import "Shared/ArtistProfile/SGArtistIdentity.h"
#import "Shared/ArtistProfile/SGArtistProfileClip.h"
#import "Shared/ArtistProfile/SGArtistProfileMenu.h"

#ifndef HARNESS_ARTIST_IDENTITY
NSString *SGArtistIdentity(UIView *header) { return nil; }
#endif
@implementation SGArtistProfile
+ (NSArray *)artistsForAccount:(SGAccountScope *)scope { return nil; }
+ (UIImage *)avatarForArtist:(NSString *)uri account:(SGAccountScope *)scope { return nil; }
+ (instancetype)forArtist:(NSString *)uri { return nil; }
@end
@implementation SGArtistProfileClip
- (void)observePlayer:(NSNotificationName)notification coverage:(CGRect (^)(UIWindow *))coverage {}
- (void)show:(SGArtistProfile *)profile header:(UIView *)header collapsed:(BOOL)collapsed {}
+ (void)controller:(UIViewController *)owner visible:(BOOL)visible {}
@end
__weak UIView *HarnessArtistGestureHost;
void SGArtistProfileBind(UIView *header, UIView *area, UIView *host, UIView *exclude, dispatch_block_t refresh) {
    HarnessArtistGestureHost = host;
}
