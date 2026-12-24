#import <Foundation/Foundation.h>

@class UITableView;

NSString *SGLikedNormalized(NSString *text);
NSComparisonResult SGCompareSongNames(NSString *left, NSString *right);

typedef NS_ENUM(NSInteger, SGArtistOrder) {
    SGArtistRecent, SGArtistTitle, SGArtistName, SGArtistAlbum
};

#define SGKeyArtistOrder @"spotifyglass.likedSongs.artistOrder"
#define SGKeyArtistSearchPinned @"spotifyglass.likedSongs.artistSearchPinned"

static inline BOOL SGArtistOrderValid(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
        [@[@(SGArtistRecent), @(SGArtistTitle), @(SGArtistName), @(SGArtistAlbum)] containsObject:value];
}

@protocol SGArtistTrack <NSObject>
@property (nonatomic, readonly) NSURL *URL;
@property (nonatomic, readonly) NSURL *albumURL;
@property (nonatomic, readonly) BOOL isPlayStatePlayable;
@property (nonatomic, readonly) NSArray<id<SGArtistTrack>> *artists;
@optional
@property (nonatomic, readonly) NSString *name, *title, *albumName;
@end

@class SGLikedMarks;
SGLikedMarks *SGArtistSelection(UITableView *table);

@class SPTPlayerState;
typedef NS_ENUM(NSInteger, SGArtistCommand) { SGArtistPlay, SGArtistPause, SGArtistResume };

@interface SGArtistQueue : NSObject
- (instancetype)initWithContext:(NSURL *)context items:(NSArray<id<SGArtistTrack>> *)items;
- (SGArtistCommand)headerCommandFor:(id)player state:(SPTPlayerState *)state;
- (void)submittedTo:(id)player;
- (void)rejectedBy:(id)player;
@end

@interface SGArtistList : NSObject
@property (nonatomic, copy) NSArray<id<SGArtistTrack>> *source;
@property (nonatomic) SGArtistOrder order;
- (BOOL)reloadOrder;
@property (nonatomic, copy) NSString *query;
+ (NSArray<id<SGArtistTrack>> *)displayedFrom:(NSArray<id<SGArtistTrack>> *)source query:(NSString *)query order:(SGArtistOrder)order;
- (NSArray<id<SGArtistTrack>> *)displayed;
@end
