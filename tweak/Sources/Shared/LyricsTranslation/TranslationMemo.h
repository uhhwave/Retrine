#import "Shared/LyricsSources/LyricsCache.h"

enum { SGTranslationMemoLimit = 32 };
static NSString *const SGTranslationPolicy = @"source-lines-prompt-readings";
static const NSTimeInterval SGTranslationSavedSeconds = 90 * 24 * 60 * 60;

typedef struct {
    NSMutableDictionary<NSString *, NSDictionary *> *answers;
    SGLyricsRecency order;
} SGTranslationMemo;

static inline void SGTranslationMemoSave(SGTranslationMemo *memo, NSString *key, NSDictionary *answer) {
    if (!memo->answers) {
        memo->answers = [NSMutableDictionary dictionary];
        memo->order.limit = SGTranslationMemoLimit;
        memo->order.ttl = SGLyricsMemoSeconds;
    }
    SGLyricsCachePut(memo->answers, &memo->order, key, answer);
}

static inline void SGTranslationMemoClear(SGTranslationMemo *memo) {
    SGLyricsCacheClear(memo->answers, &memo->order);
}

static inline NSArray *SGTranslationMemoRead(SGTranslationMemo *memo, NSString *key, NSArray *texts,
                                             NSString *model, NSString *base) {
    NSDictionary *cached = key ? memo->answers[key] : nil;
    if (![cached[@"texts"] isEqual:texts] || (model && ![cached[@"model"] isEqual:model]) ||
        (base && ![cached[@"base"] isEqual:base])) return nil;
    return SGLyricsCacheGet(memo->answers, &memo->order, key)[@"translations"];
}
