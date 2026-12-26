#import "SGPlayLog.h"

// Rows in recents are stamped when another item took over, not when playback began.
typedef NSDictionary<NSString *, NSNumber *> SGRecentTimes;
typedef NSDictionary<NSString *, NSArray *> SGRecentSongs;
SGRecentTimes *SGListedPlaysIn(NSData *reply, int64_t now);
SGRecentSongs *SGSongNamesIn(NSData *reply, NSArray<NSString *> *wanted);

@interface SGOtherPlays : NSObject
- (instancetype)initWithURL:(NSURL *)file;
- (BOOL)take:(SGRecentTimes *)items account:(NSString *)key;
- (NSArray<NSString *> *)unnamed:(NSString *)key;
- (BOOL)name:(SGRecentSongs *)songs account:(NSString *)key;
- (void)leftAt:(int64_t)at;
- (void)recording:(BOOL)on at:(int64_t)at;
- (void)eraseAt:(int64_t)at;
- (NSArray<SGPlay *> *)playsBeside:(NSArray<SGPlay *> *)own account:(NSString *)key;
@end
