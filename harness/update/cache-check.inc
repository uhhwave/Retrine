// A deterministic GitHub reply through the real update session, without a network connection.
#import <objc/runtime.h>

static NSString *fixtureDigest(void) {
    return [@"a" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
}

static NSDictionary *entry(NSString *version, NSString *note) {
    return @{@"version":version, @"notes":[@"* " stringByAppendingString:note], @"date":@"2026-09-18T12:00:00Z",
             @"url":[@"https://github.com/oneulddu/Retrine/releases/tag/v" stringByAppendingString:version],
             @"kitDigests":@{SGUpdateKitArchive:fixtureDigest(), SGUpdateKitChecksum:fixtureDigest()}};
}

@interface CacheReply : NSURLProtocol
@end
@implementation CacheReply
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    HARNESS_CHECK([self.request.URL.absoluteString isEqualToString:SGUpdateURL]);
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200
                                                            HTTPVersion:nil headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    NSArray *args = NSProcessInfo.processInfo.arguments;
    NSArray *reply = @[@{@"tag_name":@"v1.0.0-beta.34"}];
    if ([args containsObject:@"notice-cache-check"] || [args containsObject:@"installer"]) {
        NSString *version = [args containsObject:@"installer"] ? @(SG_VERSION) : @"1.0.0-beta.37";
        NSString *hash = [@"sha256:" stringByAppendingString:fixtureDigest()];
        reply = @[@{@"tag_name":[@"v" stringByAppendingString:version],
                    @"html_url":entry(version, @"")[@"url"],
                    @"assets":@[@{@"name":SGUpdateKitArchive, @"digest":hash}, @{@"name":SGUpdateKitChecksum, @"digest":hash}],
                    @"body":@"* **album:** new fix (#450)\n* Second\n* Third\n* Fourth\n* Fifth"}];
    }
    [self.client URLProtocol:self didLoadData:[NSJSONSerialization dataWithJSONObject:reply options:0 error:nil]];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

static void interceptChecks(void) {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.protocolClasses = @[CacheReply.class];
    method_setImplementation(class_getClassMethod(NSURLSessionConfiguration.class, @selector(ephemeralSessionConfiguration)),
                             imp_implementationWithBlock(^id(id receiver) { return config; }));
}

static UILabel *visibleNote(UIView *view, NSString *text);

static void checkPage(NSArray *entries, NSString *status) {
    [NSUserDefaults.standardUserDefaults setObject:entries forKey:@"spotifyglass.update.releases"];
    // The data source is weak; keep its controller alive through the assertions.
    __attribute__((objc_precise_lifetime)) UITableViewController *page = (UITableViewController *)SGUpdatePage();
    UITableView *table = page.tableView;
    UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    HARNESS_CHECK(visibleNote(cell, status));
    HARNESS_CHECK(visibleNote(cell, [@"Retrine " stringByAppendingString:entries.firstObject[@"version"] ?: @(SG_VERSION)]));
}

static void checkCache(BOOL legacy) {
    interceptChecks();
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    [store setDouble:NSDate.date.timeIntervalSince1970 forKey:@"spotifyglass.update.checked"];
    [store setBool:YES forKey:SGKeyUpdateBetas];
    if (legacy) [store removeObjectForKey:@"spotifyglass.update.checkedBuild"];
    else [store setObject:@"1.0.0-beta.34" forKey:@"spotifyglass.update.checkedBuild"];
    NSDictionary *old = entry(@"1.0.0-beta.34", @"Old fix");
    __block NSUInteger landed = 0;
    [NSNotificationCenter.defaultCenter addObserverForName:SGUpdateCheckedNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { landed++; }];
    checkPage(@[old], @"checking…");
    HARNESS_CHECK([SGUpdateStatus() isEqualToString:@"checking…"]);
    HARNESS_AWAIT(landed == 1);
    HARNESS_CHECK(landed == 1 && [SGUpdateStatus() isEqualToString:@"Up to date"]);
    SGCheckForUpdate(NO);
    HARNESS_CHECK([SGUpdateStatus() isEqualToString:@"Up to date"]);
    NSDictionary *equal = entry(@"1.0-beta.35", @"Build fix");
    checkPage(@[old], @"Older version · Spotify 1.0");
    checkPage(@[equal, old], @"Installed · Running on Spotify 1.0");
    checkPage(@[entry(@"1.0.0-beta.36", @"New fix"), equal, old], @"Update available · Spotify 1.0");
    checkPage(@[], @"Check for releases first");
    checkPage(@[@{@"version":@"1.0.0-beta.34", @"kitDigests":@{SGUpdateKitArchive:@"bad"}}], @"checking…");
    HARNESS_AWAIT(landed == 2);
    checkPage([store arrayForKey:@"spotifyglass.update.releases"], @"Older version · Spotify 1.0");
    HARNESS_CHECK(!SGCheckForUpdate(NO));
    [store setDouble:NSDate.distantFuture.timeIntervalSince1970 forKey:@"spotifyglass.update.checked"];
    HARNESS_CHECK(SGCheckForUpdate(NO));
    HARNESS_AWAIT(landed == 3);
    HARNESS_CHECK([SGUpdateStatus() isEqualToString:@"Up to date"]);
    puts("PASS cached page and one build-change request; clock rollback refreshes the cache");
}
