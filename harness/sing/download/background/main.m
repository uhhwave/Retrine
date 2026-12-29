#import "store.h"

@interface NSObject (Harness)
- (id)sessionOverCellular:(BOOL)cellular;
- (NSURLSession *)session;
@end

#define CHECK(ok) do { if (!(ok)) { fprintf(stderr, "FAIL %s: %s\n", #ok, store().error.UTF8String ?: "no error"); exit(1); } } while (0)

static void waitUntil(BOOL (^done)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:90];
    while (!done() && deadline.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    CHECK(done());
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *mode = @(argv[1]);
        sg_repo = @(argv[2]);
        double number = argc > 3 ? atof(argv[3]) : 0;
        SGModelInBackground = YES;
        SGModelRegister(@"Background", store);
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *identifier = [NSString stringWithFormat:@"%@.retrine.models.Background.any", NSBundle.mainBundle.bundleIdentifier];
        if ([mode isEqualToString:@"empty"]) {
            __block BOOL finished = NO;
            NSURLSession *session = [[store() sessionOverCellular:YES] session];
            [session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
                for (NSURLSessionTask *task in tasks) [task cancel];
                dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
            }];
            waitUntil(^BOOL { return finished; });
            [NSFileManager.defaultManager removeItemAtURL:store().folder error:nil];
            for (NSString *key in @[@"harness.model", @"harness.one.paused", @"harness.two.paused"]) [defaults removeObjectForKey:key];
        } else if ([mode isEqualToString:@"leave"]) {
            store().chosen = argc > 4 ? atoi(argv[4]) : 2;
            [store() downloadOverCellular];
            waitUntil(^BOOL { return store().progress >= number || !store().downloading; });
            CHECK(store().downloading && exists(@"downloading.plist"));
            [defaults synchronize];
            _exit(0);
        } else if ([mode isEqualToString:@"open"]) {
            __block double first = -1;
            [NSNotificationCenter.defaultCenter addObserverForName:@"harness" object:nil queue:nil usingBlock:^(NSNotification *note) {
                if (first < 0 && store().progress > 0.01) first = store().progress;
            }];
            SGModelCarryOn();
            CHECK(store().downloading && store().overCellular);
            waitUntil(^BOOL { return !store().downloading; });
            CHECK(first >= number && store().url && !store().error);
            CHECK(!exists(@"downloading.plist") && !store().overCellular);
        } else if ([mode isEqualToString:@"events"]) {
            CHECK(!SGModelBackgroundEvents(@"com.spotify.something", ^{}));
            __block int told = 0;
            __block BOOL bothIn = NO;
            CHECK(SGModelBackgroundEvents(identifier, ^{
                told++;
                bothIn = exists(@"one/weights/big") && exists(@"two/big") && !store().downloading;
            }));
            waitUntil(^BOOL { return !store().downloading; });
            NSURLSession *session = [[store() sessionOverCellular:YES] session];
            [(id<NSURLSessionDelegate>)session.delegate URLSessionDidFinishEventsForBackgroundURLSession:session];
            waitUntil(^BOOL { return told > 0; });
            CHECK(told == 1 && !store().downloading);
            if (number) CHECK(bothIn && store().urls.count == 2);
        } else if ([mode isEqualToString:@"stop"]) {
            SGModelCarryOn();
            waitUntil(^BOOL { return store().progress >= number || !store().downloading; });
            CHECK(store().downloading);
            [store() cancel];
            waitUntil(^BOOL { return exists(@"download-one-1.resume"); });
            CHECK(store().pausedBytes > 0 && !exists(@"downloading.plist"));
        } else if ([mode isEqualToString:@"paused"]) {
            SGModelCarryOn();
            CHECK(!store().downloading && store().pausedBytes > 0);
            [store() downloadOverCellular];
            waitUntil(^BOOL { return !store().downloading; });
            CHECK(store().url && !store().error);
        } else if ([mode isEqualToString:@"between"]) {
            NSFileManager *files = NSFileManager.defaultManager;
            NSURL *one = [store().folder URLByAppendingPathComponent:@"one"];
            [files createDirectoryAtURL:[one URLByAppendingPathComponent:@"weights"] withIntermediateDirectories:YES attributes:nil error:nil];
            for (NSArray *file in @[@[@"small", @2000], @[@"weights/big", @24000000]]) {
                NSString *path = [one URLByAppendingPathComponent:file[0]].path;
                NSData *body = fixtureBody([@"one/" stringByAppendingString:file[0]], [file[1] longLongValue]);
                CHECK([body writeToFile:path atomically:YES]);
            }
            NSDictionary *note = @{@"models": @[@"one", @"two"], @"cellular": @YES, @"run": NSUUID.UUID.UUIDString};
            CHECK([note writeToURL:[store().folder URLByAppendingPathComponent:@"downloading.plist"] error:nil]);
            store().chosen = 2;
            SGModelCarryOn();
            waitUntil(^BOOL { return !store().downloading; });
            CHECK(store().urls.count == 2 && !store().error);
        } else if ([mode isEqualToString:@"other"]) {
            [defaults setInteger:1 forKey:@"harness.model"];
            SGModelCarryOn();
            CHECK(!store().downloading && !exists(@"downloading.plist"));
            __block BOOL empty = NO;
            NSURLSession *session = [[store() sessionOverCellular:YES] session];
            [session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
                dispatch_async(dispatch_get_main_queue(), ^{ empty = YES; });
            }];
            waitUntil(^BOOL { return empty; });
        } else return 2;
        [defaults synchronize];
        return 0;
    }
}
