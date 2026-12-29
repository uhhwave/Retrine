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

static void updateStatsArtist(UICollectionViewCell *cell, BOOL configurationChanged) {
    UIView *content = cell.contentView;
    BOOL stats = statsArtist(content.class);
    if (stats || configurationChanged)
        SGBindStatsArtist(cell, stats && cell.window ? [SGStatsArtist uri:content] : nil);
}

// Earlier Redesign hooks on Element_List capture inherited UIKit IMPs, bypassing later superclass hooks.
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
%hook _TtC12Element_List18CollectionViewCell
- (void)setContentConfiguration:(id<UIContentConfiguration>)configuration {
    %orig;
    if (self.window) updateStatsArtist(self, YES);
}
- (void)didMoveToWindow {
    %orig;
    updateStatsArtist(self, NO);
}
- (void)layoutSubviews {
    %orig;
    updateStatsArtist(self, NO);
}
- (void)prepareForReuse {
    if (statsArtist(self.contentView.class)) SGBindStatsArtist(self, nil);
    %orig;
}
%end
