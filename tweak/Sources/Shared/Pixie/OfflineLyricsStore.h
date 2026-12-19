#import <Foundation/Foundation.h>

BOOL SGPixieLyricsPatched(void);
typedef void (^SGProjectionRollback)(void (^done)(NSString *error));
@interface SGOfflineLyricsStore : NSObject
+ (void)save:(NSString *)trackID texts:(NSArray<NSString *> *)texts starts:(NSArray<NSNumber *> *)starts synced:(BOOL)synced
    provider:(NSString *)provider done:(void (^)(NSString *error, SGProjectionRollback rollback))done;
+ (void)remove:(NSArray<NSString *> *)trackIDs done:(void (^)(NSString *error))done;
+ (void)lines:(NSString *)trackID done:(void (^)(NSArray<NSString *> *texts, NSArray<NSNumber *> *starts, BOOL synced,
                                                 NSString *provider))done;
+ (void)statistics:(void (^)(NSArray<NSString *> *trackIDs, int64_t bytes))done;
@end
