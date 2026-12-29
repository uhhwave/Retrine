#import "RecognitionSession.h"

enum { SGMusicSampleRateHz = 16000, SGMusicMaxSeconds = 12, SGMusicResponseBytes = 512 * 1024 };
float SGMusicRMS(const float *samples, NSUInteger count);
void SGMusicErasePCM(float *samples, NSUInteger capacity);
void SGMusicErase(NSMutableData *data);
NSMutableData *SGMusicWAV(const float *samples, NSUInteger count);
BOOL SGAudDValidToken(NSString *token);
NSMutableData *SGAudDForm(NSString *token, NSData *wav, NSString *boundary);
SGMusicState SGAudDParse(NSData *response, SGMusicMatch **match);

@interface SGAudDTransfer : NSObject
- (void)send:(NSMutableData *)wav token:(NSString *)token completion:(void (^)(SGMusicState, SGMusicMatch *))completion;
- (void)cancel;
@end
