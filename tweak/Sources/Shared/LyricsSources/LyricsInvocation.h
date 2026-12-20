#import "LyricsModels.h"

typedef void (^SGLyricsProviderReply)(SGLyricsResult *result, BOOL failed, BOOL confirmed);
SGLyricsRequestContext *SGLyricsInvokeWalk(SGLyricsProvider *provider, SGLyricsQuery *query,
                                          BOOL (^current)(void), SGLyricsProviderReply done);
SGLyricsRequestContext *SGLyricsInvokePin(NSNumber *pin, BOOL alsong, SGLyricsQuery *query,
                                         BOOL (^current)(void), SGLyricsProviderReply done);
SGLyricsResult *SGLyricsWithinRecording(SGLyricsResult *result, NSInteger seconds);
