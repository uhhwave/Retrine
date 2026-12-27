#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, SGReleaseKind) { SGAlbums = 5, SGSingles, SGCompilations, SGAppearsOn };
static const NSUInteger SGReleaseShelfLimit = 12;

@interface SGSpotifyCredit : NSObject
@property (nonatomic, copy) NSString *uri, *title, *artists;
@property (nonatomic, copy) NSSet<NSString *> *artistIDs;
- (void)readArtists:(NSArray *)fields;
@end

@interface SGSpotifyRelease : SGSpotifyCredit
@property (nonatomic, copy) NSString *date, *artist;
@property (nonatomic, copy) NSArray<NSString *> *tracks;
@property (nonatomic) BOOL hydrated;
@property (nonatomic, copy) NSSet<NSString *> *editions;
@property (nonatomic, copy) NSString *upc;
@property (nonatomic, strong) NSURL *image;
@property (nonatomic) SGReleaseKind kind;
@property (nonatomic) BOOL ep;
@property (nonatomic) BOOL featured;
- (BOOL)hiddenBy:(NSSet<NSString *> *)hidden;
- (void)mergeAlbum:(SGSpotifyRelease *)details creditsOnly:(BOOL)creditsOnly;
@end

NSMutableArray *SGSpotifyReleaseBatches(NSArray *uris, NSUInteger size);
BOOL SGSpotifySplitReleaseBatch(NSMutableArray *pending, NSArray *batch, NSError *error);
NSDictionary *SGSpotifyReleaseAlbums(NSData *data, NSSet *wanted, BOOL includeTracks);

// A partial primary date wins overlaps; a featured release must be provably newer.
NSArray<SGSpotifyRelease *> *SGSpotifyLatestReleases(NSArray<SGSpotifyRelease *> *records);
NSArray<SGSpotifyRelease *> *SGSpotifyFollowingReleases(NSArray<SGSpotifyRelease *> *records, NSString *today);
NSArray<SGSpotifyRelease *> *SGSpotifyVisibleFollowing(NSArray<SGSpotifyRelease *> *items, BOOL releasesOnly,
    NSDictionary *hidden, NSDictionary<NSString *, NSDictionary *> *artistHidden);
static inline BOOL SGSpotifyReleaseDayValid(NSUInteger year, NSUInteger month, NSUInteger day) {
    BOOL leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    NSUInteger days[] = {31, 28 + leap, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    return year && year <= 9999 && month >= 1 && month <= 12 && day >= 1 && day <= days[month - 1];
}

// Main queue. Only Following overlaps independent artist batches.
@interface SGSpotifyReleaseLoad : NSObject
@property (nonatomic, readonly) BOOL limited;
@property (nonatomic, readonly) NSSet<NSString *> *albums;
- (void)profile:(NSString *)artist rows:(NSArray<NSString *> *)rows includeFeatured:(BOOL)include
       finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished;
- (void)discography:(NSString *)artist rows:(NSArray<NSString *> *)rows
           finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished;
- (void)following:(NSArray<NSString *> *)artists finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished;
@end
