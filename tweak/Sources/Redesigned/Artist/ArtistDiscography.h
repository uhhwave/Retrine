#import <UIKit/UIKit.h>

#define SGRKeyFeaturedReleases @"spotifyglass.redesign.artist.featuredReleases"
#define SGRKeyReleaseLayout @"spotifyglass.redesign.artist.releaseLayout"
#define SGRKeyReleaseDetails @"spotifyglass.redesign.artist.releaseDetails"
#define SGRReleasePresentationDidChange @"app.retrine.artist.releasePresentation"

typedef NS_ENUM(NSInteger, SGRReleaseLayout) {
    SGRReleaseStandard, SGRReleaseCompactSelecting, SGRReleaseCompact
};
typedef NS_ENUM(NSInteger, SGRReleaseDetails) {
    SGRReleaseDate, SGRReleaseType, SGRReleaseDateAndType
};
#define SGRReleaseChipsID @"Components.UI.FilterChips"
#define SGRReleaseChipClass @"EncoreConsumerMobile_BaseKit.FilterChipView"

UIView *SGRArtistReleasesOrigin(UIViewController *controller);
NSNumber *SGRArtistReleaseFilter(UIView *chips);

@interface SGRArtistReleaseRow : NSObject
+ (id)rowOf:(UIView *)content;
+ (NSString *)shapeOf:(UIView *)content;
+ (NSDictionary<NSIndexPath *, id> *)rowsIn:(UICollectionView *)list controller:(UIViewController *)controller;
@end

@interface SGRArtistDiscography : UIView
@property (nonatomic, readonly) NSString *artist;
@property (nonatomic, readonly) NSSet<NSString *> *required;
@property (nonatomic, readonly) NSSet<NSString *> *albums;
@property (nonatomic, copy) BOOL (^activateNative)(void);
@property (nonatomic, copy) dispatch_block_t heightChanged;
@property (nonatomic, readonly) CGFloat height;
@property (nonatomic, readonly) BOOL includesFeatured;
@property (nonatomic, readonly) BOOL showsLatest;
@property (nonatomic) BOOL belowNativeLatest;
+ (void)editNativeRelease:(NSString *)uri title:(NSString *)title artist:(NSString *)artist
                   onPage:(UIView *)page allowMoves:(BOOL)allowMoves anchor:(UIView *)anchor;
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished;
+ (void)layoutReleases:(UICollectionView *)list controller:(UIViewController *)controller;
- (void)filterHidden:(NSDictionary *)hidden;
- (NSDictionary *)editForAlbum:(NSString *)uri;
- (BOOL)albumHidden:(NSString *)uri;
- (void)invalidate;
@end
