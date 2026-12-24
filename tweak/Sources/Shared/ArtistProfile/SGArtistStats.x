#import "Shared/ArtistProfile/SGArtistAvatar.h"
#import "Core/SGViewTree.h"

@interface SGStatsArtist : NSObject
+ (NSString *)uri:(UIView *)content;
@end

static BOOL statsArtist(Class cls) {
    return SGClassNamed(cls, @"StatsDetails") &&
        (SGClassNamed(cls, @"StatsDetailsArtistElement") || SGClassNamed(cls, @"StatsDetailsV2TopArtistElement") ||
         SGClassNamed(cls, @"StatsDetailsTopArtistElement") || SGClassNamed(cls, @"StatsDetailsSocialTopArtistElement"));
}

%hook UICollectionViewCell
- (void)didMoveToWindow {
    %orig;
    UIView *content = self.contentView;
    if (!statsArtist(content.class)) return;
    if (self.window) [self setNeedsLayout];
    else SGBindStatsArtist(content, nil);
}
- (void)layoutSubviews {
    %orig;
    UIView *content = self.contentView;
    if (statsArtist(content.class))
        SGBindStatsArtist(content, [SGStatsArtist uri:content]);
}
- (void)prepareForReuse {
    UIView *content = self.contentView;
    if (statsArtist(content.class))
        SGBindStatsArtist(content, nil);
    %orig;
}
%end
