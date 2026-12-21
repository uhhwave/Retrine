#import "Shared/ArtistProfile/SGArtistAvatar.h"
#import "Core/SGViewTree.h"

@interface SGStatsArtist : NSObject
+ (NSString *)uri:(UIView *)content;
@end

%hook UICollectionViewCell
- (void)didMoveToWindow {
    %orig;
    UIView *content = self.contentView;
    if (!SGClassNamed(content.class, @"StatsDetailsArtistElement")) return;
    if (self.window) [self setNeedsLayout];
    else SGBindStatsArtist(content, nil);
}
- (void)layoutSubviews {
    %orig;
    UIView *content = self.contentView;
    if (SGClassNamed(content.class, @"StatsDetailsArtistElement"))
        SGBindStatsArtist(content, [SGStatsArtist uri:content]);
}
- (void)prepareForReuse {
    UIView *content = self.contentView;
    if (SGClassNamed(content.class, @"StatsDetailsArtistElement"))
        SGBindStatsArtist(content, nil);
    %orig;
}
%end
