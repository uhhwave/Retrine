#pragma once
#import <Foundation/Foundation.h>

// Copying a lazy immutable NSArray can materialize every URL on the calling thread.
static inline NSArray *SAPOfflineTrackURLsSnapshot(NSArray *urls) {
    if (![urls isKindOfClass:NSArray.class]) return nil;
    return [urls isKindOfClass:NSMutableArray.class] ? [urls copy] : urls;
}
