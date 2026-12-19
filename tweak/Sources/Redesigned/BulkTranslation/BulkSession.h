#import "BulkTracks.h"
#import "Redesigned/Lyrics/AutoTranslation.h"

typedef NS_ENUM(NSInteger, SGRBulkStage) {
    SGRBulkLoading, SGRBulkConfirm, SGRBulkRunning, SGRBulkFinished, SGRBulkCancelled
};
typedef void (^SGRBulkHTTPReply)(NSData *, NSInteger, NSError *);

BOOL SGRBulkPaid(SGRAutoTranslator provider);

@interface SGRBulkSession : NSObject
@property (nonatomic, readonly) NSString *language, *message;
@property (nonatomic, readonly) SGRAutoTranslator provider;
@property (nonatomic, readonly) SGRBulkStage stage;
@property (nonatomic, readonly) NSUInteger pages, total, remaining, current, translated, saved, skipped, failed;
@property (nonatomic, readonly) NSTimeInterval pause;
@property (nonatomic, readonly) SGRBulkTrack *track;
@property (nonatomic, readonly) NSMutableDictionary<NSString *, NSNumber *> *sourceRetryAt;
@property (nonatomic, copy) dispatch_block_t changed, cancelWork;
- (void)load:(NSString *)uri language:(NSString *)language;
- (void)confirm;
- (void)cancel;
- (BOOL)active;
- (BOOL)settingsCurrent;
- (void)settingsChanged;
- (void)stop:(NSString *)message;
- (void)wait:(NSTimeInterval)seconds then:(dispatch_block_t)next;
- (void)send:(NSURLRequest *)request translating:(BOOL)translating done:(SGRBulkHTTPReply)done;
@end

NSURLRequest *SGRBulkSpotifyRequest(NSURL *url);
NSUInteger SGRBulkCredentialGeneration(SGRAutoTranslator provider);
void SGRBulkLyrics(SGRBulkSession *session, void (^done)(NSArray<SGKaraokeLine *> *lines, BOOL failed));
void SGRBulkTranslate(SGRBulkSession *session, NSArray<SGKaraokeLine *> *lines, void (^done)(BOOL success));
