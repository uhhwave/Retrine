#import "AIServicesInternal.h"

@interface SGTranslationBatchJob : NSObject
@property (nonatomic, copy) SGTranslationTransport transport;
@property (nonatomic, copy) NSString *target;
@property (nonatomic, copy) NSArray<NSString *> *texts;
@property (nonatomic, strong) NSMutableArray<NSArray<NSNumber *> *> *batches;
@property (nonatomic, strong) NSMutableArray<NSString *> *out;
@property (nonatomic, copy) SGLyricsTranslated done;
- (NSArray<NSNumber *> *)nextBatchJoiningLines:(BOOL)joined;
- (BOOL)take:(NSArray<NSString *> *)rows indices:(NSArray<NSNumber *> *)indices unreadable:(NSString *)problem;
- (void)fail:(NSString *)problem;
- (void)finish:(NSArray *)translated error:(NSString *)problem;
@end
