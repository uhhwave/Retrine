#import "SongMenuHeader.h"
#import "SongMenuArtists.h"

@interface SGSongMenuModel : NSObject
@property(nonatomic, readonly) NSString *uri, *album, *trackTitle, *artist;
+ (instancetype)model:(id)sheet;
@end

NSString *SGSongMenuSheetSubtitle(UIViewController *sheet, SGSongMenuModel *model, SPTPlayerTrack *player);
BOOL SGSongMenuSheetLoading(UIViewController *sheet);
void SGSongMenuDetach(UIViewController *sheet);
NSString *SGSongMenuSheetArtist(UIViewController *sheet, NSString *uri, UILabel *label);

static inline NSString *SGSongMenuArtists(NSDictionary *metadata, id artists) {
    NSString *credit = SGSongMenuText(artists);
    if ([artists isKindOfClass:NSArray.class]) {
        NSMutableArray *names = [NSMutableArray array];
        for (id artist in artists) {
            NSString *name = SGSongMenuText(artist);
            if ([artist isKindOfClass:NSDictionary.class]) name = SGSongMenuText(artist[@"name"]);
            else if ([artist respondsToSelector:@selector(name)]) name = SGSongMenuText([artist name]);
            if (name) [names addObject:name];
        }
        credit = [names componentsJoinedByString:@", "];
    }
    return SGSongMenuCredit(SGSongMenuText(SGSongMenuMetadataArtists(metadata)), SGSongMenuText(credit));
}
