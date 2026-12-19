#import <Foundation/Foundation.h>

static const NSTimeInterval SGLyricsMemoSeconds = 24 * 60 * 60;

// Access under the same owner as the answers. Validation and identity checks can
// peek in the dictionary without promoting an answer that won't be used.
typedef struct {
    NSUInteger limit;
    NSMutableOrderedSet *keys;
    NSTimeInterval ttl;
    NSMutableDictionary *saved;
} SGLyricsRecency;

static inline void SGLyricsCacheTouch(SGLyricsRecency *order, id key) {
    if ([order->keys.lastObject isEqual:key]) return;
    [order->keys removeObject:key];
    [order->keys addObject:[key copy]];
}

static inline void SGLyricsCacheRemove(NSMutableDictionary *answers, SGLyricsRecency *order, id key) {
    [answers removeObjectForKey:key];
    [order->keys removeObject:key];
    [order->saved removeObjectForKey:key];
}

static inline id SGLyricsCacheGet(NSMutableDictionary *answers, SGLyricsRecency *order, id key) {
    id answer = answers[key];
    if (answer && order->ttl && [NSDate.date timeIntervalSinceDate:order->saved[key]] >= order->ttl) {
        SGLyricsCacheRemove(answers, order, key);
        return nil;
    }
    if (answer) SGLyricsCacheTouch(order, key);
    return answer;
}

static inline void SGLyricsCacheClear(NSMutableDictionary *answers, SGLyricsRecency *order) {
    [answers removeAllObjects];
    [order->keys removeAllObjects];
    [order->saved removeAllObjects];
}

static inline id SGLyricsCacheAdmit(SGLyricsRecency *order, id key) {
    if (!order->keys) order->keys = [NSMutableOrderedSet orderedSet];
    if (order->ttl) {
        if (!order->saved) order->saved = [NSMutableDictionary dictionary];
        order->saved[key] = NSDate.date;
    }
    SGLyricsCacheTouch(order, key);
    if (order->keys.count <= order->limit) return nil;
    id oldest = order->keys.firstObject;
    [order->keys removeObjectAtIndex:0];
    [order->saved removeObjectForKey:oldest];
    return oldest;
}

static inline id SGLyricsCachePut(NSMutableDictionary *answers, SGLyricsRecency *order, id key, id answer) {
    answers[key] = answer;
    id oldest = SGLyricsCacheAdmit(order, key);
    if (oldest) [answers removeObjectForKey:oldest];
    return oldest;
}
