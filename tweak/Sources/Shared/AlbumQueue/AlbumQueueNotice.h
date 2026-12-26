#import "Shared/GlassNotice/SGGlassNotice.h"
@compatibility_alias SGAlbumQueueNotice SGGlassNotice;

@interface SGGlassNotice (PlaybackOffers)
+ (void)offerIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail label:(NSString *)label
         symbol:(NSString *)symbol action:(dispatch_block_t)action;
+ (BOOL)whenOfferLeaves:(void (^)(NSString *lastTitle))block;
+ (BOOL)shows:(NSString *)title;
+ (BOOL)showsWork;
@end
