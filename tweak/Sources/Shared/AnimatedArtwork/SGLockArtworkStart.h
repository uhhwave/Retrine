#import "Core/SGPrefs.h"
#import "AnimatedArtwork.h"

static inline NSArray *SGLockArtworkObserve(void (^changed)(NSNotification *)) {
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSString *name in @[NSUserDefaultsDidChangeNotification,
#if SG_CLOVER
                             SGLockArtworkOverrideChanged,
#endif
    ]) {
        [tokens addObject:[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:changed]];
    }
    return tokens;
}

// A lock-screen mode can be selected by the star while playback is paused. On the
// first live enable, set up the owner on main and let it replay the current track.
static inline void SGLockArtworkStartWhen(BOOL (^wanted)(void), void (^start)(BOOL replay)) {
    // The first read can migrate the legacy switch and synchronously notify defaults
    // observers. Finish it before an observer can reenter the migration's dispatch_once.
    if (wanted()) {
        start(NO);
        return;
    }
    __block NSArray *tokens;
    void (^activate)(BOOL) = ^(BOOL replay) {
        if (!tokens || !wanted()) return;
        for (id token in tokens) [NSNotificationCenter.defaultCenter removeObserver:token];
        tokens = nil;
        start(replay);
    };
    tokens = SGLockArtworkObserve(^(NSNotification *note) {
        SGPrefsChanged();
        if (wanted()) dispatch_async(dispatch_get_main_queue(), ^{ activate(YES); });
    });
    activate(NO);
}
