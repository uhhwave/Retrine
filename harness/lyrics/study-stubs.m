#import "Shared/LyricsTranslation/LyricsTranslation.h"

NSUInteger SGHarnessStudyRequests;
void (^SGHarnessStudyResponse)(BOOL retry, SGLyricsStudyReply done);
void SGLyricsStudy(NSString *line, NSArray<NSString *> *tokens, BOOL retry, SGLyricsStudyReply done) {
    SGHarnessStudyRequests++;
    if (SGHarnessStudyResponse) SGHarnessStudyResponse(retry, done);
    else done(nil, NO);
}
