#import <UIKit/UIKit.h>

#define SGSearchTrackRowIdentifier @"Components.UI.TrackRowSearch"

@interface SGSongRow : NSObject
+ (NSString *)searchTrack:(UIView *)content;
+ (UIView *)searchContent:(UIView *)row;
+ (UIView *)subtitleIn:(UIView *)row;
+ (NSInteger)popularRank:(UIView *)content more:(BOOL *)more less:(BOOL *)less;
@end
