// Host check for Core/SGPrefs.m's memo: a write applies to the next read, through the accessors or straight
// to NSUserDefaults, from this thread or another, and an unset key reads as its fallback.
#import <Foundation/Foundation.h>
#import <pthread.h>
#import "Core/SGPrefs.h"
#import "Core/SGFileName.h"
#import "../harness-fail.h"

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); exit(1); } } while (0)

static NSUInteger asked;
static BOOL anyOn(void) {
    asked++;
    return SGHidden(@"spotifyglass.test.flag") || SGHidden(@"spotifyglass.test.other");
}

static void runOnOtherThread(dispatch_block_t block) {
    pthread_t caller = pthread_self();
    __block BOOL offThread = NO;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        offThread = !pthread_equal(pthread_self(), caller);
        block();
        dispatch_semaphore_signal(done);
    });
    HARNESS_CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
    HARNESS_CHECK(offThread);
}

int main(void) {
    @autoreleasepool {
        for (NSString *key in @[@"spotifyglass.driver.token", @"spotifyglass.driver.token.rotated",
                                @"vitrine.private.driver.token.rotated",
                                @"spotifyglass.musixmatch.token", @"spotifyglass.motion.token",
                                @"spotifyglass.vitrineDJ.memory", @"spotifyglass.vitrineDJ.queues",
                                @"spotifyglass.pixieOfflineLyricsSources", @"spotifyglass.pixieOfflineLyricsRefresh",
                                @"spotifyglass.redesign.lyrics.lineCorrections"])
            HARNESS_CHECK(SGPrivatePreferenceKey(key));
        HARNESS_CHECK(!SGPrivatePreferenceKey(@"spotifyglass.redesign"));
        HARNESS_CHECK(!SGPrivatePreferenceKey(@"spotifyglass.motion.sources"));
        HARNESS_CHECK(SGIsFileName(@"a..b.jpg") && SGIsFileName(@".hidden"));
        for (id name in @[@"", @"..", @".", @"../a", @"/a", @"a/", @"a/b", @"a\0b", @1])
            HARNESS_CHECK(!SGIsFileName(name));

        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        NSString *flag = @"spotifyglass.test.flag", *choice = @"spotifyglass.test.int";
        for (NSString *key in @[flag, choice, SGKeyStock]) [store removeObjectForKey:key];

        CHECK(SGEnabled(flag) && !SGHidden(flag));
        CHECK(SGInt(choice, 7) == 7);
        SGSetEnabled(flag, NO);
        CHECK(!SGEnabled(flag));
        SGSetInt(choice, 3);
        CHECK(SGInt(choice, 7) == 3);

        [store setBool:YES forKey:flag];
        CHECK(SGHidden(flag));
        [store removeObjectForKey:flag];
        CHECK(SGEnabled(flag));
        [store setBool:YES forKey:SGKeyStock];
        CHECK(!SGEnabled(flag) && !SGFlag(flag, YES));
        [store removeObjectForKey:SGKeyStock];
        CHECK(SGEnabled(flag));

        // Warm unset key caches absence, never the caller's fallback or effective boolean.
        SGPrefsChanged();
        HARNESS_CHECK(!SGFlag(flag, NO));
        HARNESS_CHECK(SGFlag(flag, YES));
        SGPrefsChanged();
        HARNESS_CHECK(SGFlag(flag, YES));
        HARNESS_CHECK(!SGFlag(flag, NO));
        [store setBool:YES forKey:SGKeyStock];
        HARNESS_CHECK(!SGFlag(flag, NO));
        HARNESS_CHECK(!SGFlag(flag, YES));
        [store removeObjectForKey:SGKeyStock];
        HARNESS_CHECK(SGFlag(flag, YES));

        // Migration and cross-thread writes/removals are visible on the very first read after warm cache.
        NSString *fromKey = @"spotifyglass.test.migrate.from", *toKey = @"spotifyglass.test.migrate.to";
        [store removeObjectForKey:fromKey];
        [store removeObjectForKey:toKey];
        HARNESS_CHECK(SGFlag(toKey, YES));
        [store setBool:NO forKey:fromKey];
        SGMigrateKey(fromKey, toKey);
        HARNESS_CHECK(!SGFlag(toKey, YES));
        [store removeObjectForKey:fromKey];
        [store removeObjectForKey:toKey];

        HARNESS_CHECK(SGFlag(flag, YES));
        runOnOtherThread(^{ [store setBool:NO forKey:flag]; });
        HARNESS_CHECK(!SGFlag(flag, YES));
        runOnOtherThread(^{ [store removeObjectForKey:flag]; });
        HARNESS_CHECK(SGFlag(flag, YES));
        runOnOtherThread(^{ [store setBool:YES forKey:SGKeyStock]; });
        HARNESS_CHECK(!SGFlag(flag, YES));
        runOnOtherThread(^{ [store removeObjectForKey:SGKeyStock]; });
        HARNESS_CHECK(SGFlag(flag, YES));

        runOnOtherThread(^{ [store setInteger:9 forKey:choice]; });
        CHECK(SGInt(choice, 7) == 9);
        [store removeObjectForKey:choice];
        CHECK(SGInt(choice, 7) == 7);

        // Imported property-list containers and other nonscalar values read as unset, even for
        // the stock marker. Catch an old reader's exception so a regression exits without a crash.
        @try {
            for (id invalid in @[@[], @{}, [NSData data], [NSDate dateWithTimeIntervalSince1970:0]]) {
                [store setObject:invalid forKey:flag];
                HARNESS_CHECK(SGFlag(flag, YES));
                HARNESS_CHECK(!SGFlag(flag, NO));
                [store setObject:invalid forKey:choice];
                HARNESS_CHECK(SGInt(choice, 7) == 7);
                [store setObject:invalid forKey:@"spotifyglass.flag.test.flag"];
                HARNESS_CHECK(!SGFlagOverride(@"test.flag"));
            }
            [store removeObjectForKey:@"spotifyglass.flag.test.flag"];
            [store setObject:@{} forKey:SGKeyStock];
            HARNESS_CHECK(SGEnabled(flag));
            [store setBool:YES forKey:SGKeyStock];
            HARNESS_CHECK(!SGEnabled(flag));
            [store setObject:@"1" forKey:SGKeyStock];
            HARNESS_CHECK(!SGEnabled(flag));
            [store setObject:@"0" forKey:SGKeyStock];
            HARNESS_CHECK(SGEnabled(flag));
            [store setObject:@"YES" forKey:flag];
            HARNESS_CHECK(SGHidden(flag));
            [store setObject:@"0" forKey:flag];
            HARNESS_CHECK(!SGEnabled(flag));
            [store setObject:@"12" forKey:choice];
            HARNESS_CHECK(SGInt(choice, 7) == 12);
        } @catch (NSException *exception) {
            HARNESS_FAIL(@"Malformed preference raised %@", exception.reason);
        }
        [store removeObjectForKey:SGKeyStock];

        // An answer over several switches is worked out once, and again after any change: through the accessors,
        // straight to the store or from another thread. A tagged unmemoized write leaves it alone.
        NSString *other = @"spotifyglass.test.other", *counter = @"spotifyglass.test.counter";
        [store removeObjectForKey:flag];
        [store removeObjectForKey:other];
        [store removeObjectForKey:counter];
        asked = 0;
        SGPrefsAnswer any = {0};
        CHECK(!SGPrefsAnswered(&any, anyOn) && !SGPrefsAnswered(&any, anyOn) && asked == 1);
        SGSetEnabled(other, YES);
        CHECK(SGPrefsAnswered(&any, anyOn) && SGPrefsAnswered(&any, anyOn) && asked == 2);
        [store setBool:NO forKey:other];
        CHECK(!SGPrefsAnswered(&any, anyOn) && asked == 3);
        runOnOtherThread(^{ [store setBool:YES forKey:flag]; });
        CHECK(SGPrefsAnswered(&any, anyOn) && asked == 4);
        SGPrefsWriteUnmemoized(^{ [store setInteger:5 forKey:counter]; });
        CHECK(SGPrefsAnswered(&any, anyOn) && asked == 4);
        [store removeObjectForKey:flag];
        [store removeObjectForKey:other];
        CHECK(!SGPrefsAnswered(&any, anyOn));

        // SGObservePrefs: told of every write with the new value readable, on the writing thread, and what is kept
        // is dropped once however many ask; an unmemoized write keeps it.
        __block int told = 0, first = 0;
        __block NSThread *where = nil;
        __block NSInteger seen = 0;
        SGObservePrefs(^{ first++; });
        SGObservePrefs(^{ told++; where = NSThread.currentThread; seen = SGInt(choice, 0); });
        [store setInteger:42 forKey:choice];
        CHECK(told == 1 && first == 1 && where == NSThread.currentThread && seen == 42);
        asked = 0;
        SGPrefsAnswer kept = {0};
        SGPrefsAnswered(&kept, anyOn);
        SGPrefsWriteUnmemoized(^{ [store setInteger:6 forKey:counter]; });
        SGPrefsAnswered(&kept, anyOn);
        CHECK(told == 2 && asked == 1);
        __block NSThread *setter = nil;
        runOnOtherThread(^{
            setter = NSThread.currentThread;
            [store setInteger:99 forKey:choice];
        });
        CHECK(told == 3 && where == setter && seen == 99);
        [store removeObjectForKey:counter];
        [store removeObjectForKey:choice];

        NSString *text = @"spotifyglass.harness.restart";
        // The restart count: settings that read otherwise than they did before their first write, one put back no longer.
        CHECK(SGRestartCount() == 0);
        [store removeObjectForKey:text];
        id (^now)(void) = ^id { return [store stringForKey:text]; };
        void (^pick)(NSString *) = ^(NSString *name) {
            SGRestartWillChange(text, now);
            [store setObject:name forKey:text];
        };
        SGRestartWillChange(text, now);
        CHECK(SGRestartCount() == 0);   // nothing written yet
        pick(@"Serif");
        CHECK(SGRestartCount() == 1);
        pick(@"Mono");                  // a second change of one setting is still one
        CHECK(SGRestartCount() == 1);
        // A flag's override, whichever page writes it, and unset is a value of its own.
        SGSetFlagOverride(@"test.flag", @YES);
        CHECK(SGRestartCount() == 2);
        SGSetFlagOverride(@"test.flag", @NO);
        CHECK(SGRestartCount() == 2);
        SGSetFlagOverride(@"test.flag", nil);
        CHECK(SGRestartCount() == 1);
        SGRestartWillChange(text, now);
        [store removeObjectForKey:text];
        CHECK(SGRestartCount() == 0);

        NSString *like = @"test.like";
        SGRegisterFlagRestartValue(like, ^id { return SGFlagOverride(like) ?: @NO; });
        SGSetFlagOverride(like, @YES);
        CHECK(SGRestartCount() == 1);
        SGSetFlagOverride(like, @NO);
        CHECK(SGRestartCount() == 0 && [SGFlagOverride(like) isEqual:@NO]);
        SGSetFlagOverride(like, nil);

        NSString *look = @"spotifyglass.test.look", *glass = @"spotifyglass.test.glass";
        [store removeObjectForKey:glass];
        SGSetEnabled(look, YES);
        SGRestartWillChange(look, ^id { return @(SGEnabled(look)); });
        SGRestartWillChange(glass, ^id { return @(SGFlag(glass, SGEnabled(look))); });
        SGSetEnabled(look, NO);
        SGSetEnabled(glass, YES);
        CHECK(SGRestartCount() == 1);
        SGSetEnabled(look, YES);
        CHECK(SGRestartCount() == 0);
        [store removeObjectForKey:look];
        [store removeObjectForKey:glass];

        for (NSString *key in @[flag, choice]) [store removeObjectForKey:key];
        CHECK(!SGRestartPending());
        __block BOOL saved = NO, reset = NO;
        [NSNotificationCenter.defaultCenter addObserverForName:SGWillRestartNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            CHECK(NSThread.isMainThread && !reset);
            saved = YES;
        }];
        atexit_b(^{
            if (!reset) {
                fputs("FAIL restart did not finish the reset\n", stderr);
                _Exit(1);
            }
            puts("prefs: ok");
        });
        SGRestartSpotifyAfter(^{
            CHECK(saved && NSThread.isMainThread);
            reset = YES;
        });
        dispatch_sync(dispatch_get_global_queue(0, 0), ^{ CHECK(SGRestartPending()); });
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:5]];
        HARNESS_FAIL(@"Restart did not exit");
    }
    return 0;
}
