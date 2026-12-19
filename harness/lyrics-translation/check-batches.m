#import "Redesigned/BulkTranslation/BulkSession.h"

static id batchReply(SGRAutoTranslator provider, NSArray *rows) {
    if (provider == SGRAutoTranslatorDeepL) {
        NSMutableArray *translations = [NSMutableArray array];
        for (NSString *row in rows) [translations addObject:@{@"text":row}];
        return @{@"translations":translations};
    }
    NSString *text = [rows componentsJoinedByString:@"\r\n"];
    return provider == SGRAutoTranslatorBing ? bingReply(text) : @[@[@[text]]];
}

// Each step names the exact submitted source group, then the reply rows, invalid body or status.
static SGTranslationTransport batchTransport(SGRAutoTranslator provider, NSMutableArray *steps) {
    return ^(NSURLRequest *request, BOOL (^allowed)(void), SGTranslationReply receive) {
        CHECK(allowed() && NSThread.isMainThread);
        if ([request.HTTPMethod isEqual:@"GET"]) {
            CHECK(provider == SGRAutoTranslatorBing);
            receive([bingHTML dataUsingEncoding:NSUTF8StringEncoding], 200, nil);
            return;
        }
        CHECK([request.HTTPMethod isEqual:@"POST"] && steps.count);
        NSArray *step = steps.firstObject;
        [steps removeObjectAtIndex:0];
        if (provider == SGRAutoTranslatorDeepL) {
            NSDictionary *body = [NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:nil];
            CHECK([body[@"text"] isEqual:step[0]]);
        } else {
            NSURLComponents *parts = [NSURLComponents new];
            parts.percentEncodedQuery = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
            NSString *text = nil;
            for (NSURLQueryItem *item in parts.queryItems)
                if ([item.name isEqual:provider == SGRAutoTranslatorGoogle ? @"q" : @"text"]) text = item.value;
            CHECK([text isEqual:[step[0] componentsJoinedByString:@"\n"]]);
        }
        id reply = step[1];
        if (reply == NSNull.null) {
            if (provider == SGRAutoTranslatorDeepL) CHECK(SGDeepLForgetKey());
            else if (provider == SGRAutoTranslatorGoogle) googleEnabled = NO;
            else bingEnabled = NO;
            CHECK(!allowed());
            reply = @[@"stale"];
        }
        if ([reply isKindOfClass:NSNumber.class]) {
            NSInteger status = [reply integerValue];
            receive(nil, status, status ? nil : [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]);
            return;
        }
        if ([reply isKindOfClass:NSArray.class]) reply = batchReply(provider, reply);
        receive([NSJSONSerialization dataWithJSONObject:reply options:0 error:nil], 200, nil);
    };
}

static void checkBatchResult(SGRAutoTranslator provider, NSString *track, NSArray *source, NSArray *script,
                             NSArray *expected, SGRAutoTranslationFailure failure) {
    NSMutableArray *steps = [script mutableCopy];
    SGTranslationTransport transport = batchTransport(provider, steps);
    __block BOOL finished = NO;
    SGLyricsTranslated done = ^(NSArray *rows, NSString *problem) {
        CHECK(!finished && NSThread.isMainThread && !steps.count);
        CHECK(expected ? [rows isEqual:expected] : !rows);
        CHECK(failure ? problem.length && SGRTranslationFailureOf(problem) == failure : !problem);
        finished = YES;
    };
    NSArray *lines = aiLines(source);
    if (provider == SGRAutoTranslatorGoogle) SGGoogleTranslateLyrics(track, lines, @"ko", transport, done);
    else if (provider == SGRAutoTranslatorBing) SGBingTranslateLyrics(track, lines, @"ko", transport, done);
    else SGDeepLTranslateLyrics(track, lines, @"ko", transport, done);
    waitFor(^BOOL { return finished; });
}

@interface SGBatchSessionFixture : NSObject
@property (nonatomic) SGRAutoTranslator provider;
@property (nonatomic, strong) SGRBulkTrack *track;
@property (nonatomic, copy) SGTranslationTransport transport;
@property (nonatomic, copy) NSString *message;
@end
@implementation SGBatchSessionFixture
- (BOOL)active { return !self.message; }
- (BOOL)settingsCurrent { return self.active; }
- (NSString *)language { return @"ko"; }
- (void)stop:(NSString *)message { self.message = message; }
- (void)send:(NSURLRequest *)request translating:(BOOL)translating done:(SGRBulkHTTPReply)done {
    CHECK(translating);
    self.transport(request, ^BOOL { return YES; }, done);
}
@end

static void checkBulkRows(SGRAutoTranslator provider, NSArray *script, NSArray *expected, BOOL success, BOOL fatal) {
    SGBatchSessionFixture *session = [SGBatchSessionFixture new];
    session.provider = provider;
    session.track = [SGRBulkTrack new];
    NSString *track = session.track.trackID = NSUUID.UUID.UUIDString;
    NSMutableArray *steps = [script mutableCopy];
    session.transport = batchTransport(provider, steps);
    NSArray *source = @[@"a", @"b", @"c", @"d"];
    NSArray<SGKaraokeLine *> *prior = aiLines(source);
    prior[3].translation = @"previous";
    prior[3].translationMade = YES;
    __block BOOL seeded = NO;
    SGLyricsSaveTranslationWithCompletion(track, @"ko", prior, ^(BOOL durable, NSError *error) {
        CHECK(durable && !error);
        seeded = YES;
    });
    waitFor(^BOOL { return seeded; });
    __block BOOL finished = NO;
    SGRBulkTranslate((id)session, aiLines(source), ^(BOOL translated) {
        CHECK(!finished && !fatal && translated == success);
        finished = YES;
    });
    waitFor(^BOOL { return finished || session.message.length; });
    CHECK(!steps.count && !!session.message.length == fatal);
    NSArray *restored = aiLines(source);
    SGLyricsSyncSavedTranslation(track, @"ko", restored);
    CHECK([[restored valueForKey:@"translation"] isEqual:expected]);
    SGLyricsDeleteTranslation(track, @"ko");
}

static void checkBatches(void) {
    BOOL savedGoogle = googleEnabled, savedBing = bingEnabled;
    NSSet *savedKeys = testKeys;
    testKeys = [NSSet setWithObject:@"Vitrine.DeepL"];
    NSArray *source = @[@"a", @"", @"b", @"c", @"d", @"a", @"f", @" ", @"g", @"h"];
    NSArray *all = @[@"a", @"b", @"c", @"d", @"a", @"f", @"g", @"h"];
    NSArray *left = @[@"a", @"b", @"c", @"d"], *right = @[@"a", @"f", @"g", @"h"];
    NSArray *first = @[@"A", @"B", @"C", @"D"];
    NSArray *merged = @[all, @[@"merged"]];
    NSArray *split = @[
        merged, @[left, first], @[right, @[@"a", @"b", @"c", @"d", @"extra"]],
        @[@[@"a", @"f"], @[@"again", @"F"]], @[@[@"g", @"h"], @[@"G", @"H"]]];
    NSArray *full = @[@"A", @"", @"B", @"C", @"D", @"again", @"F", @"", @"G", @"H"];
    NSArray *partial = @[@"A", @"", @"B", @"C", @"D", @"", @"", @"", @"", @""];
    NSArray *bulkPartial = @[@[left, @[@"merged"]], @[@[@"a", @"b"], @[@"A", @"B"]], @[@[@"c", @"d"], @0]];
    NSArray *savedRows = @[@"A", @"B", NSNull.null, @"previous"];
    SGRAutoTranslationFailure unreadable = SGRAutoTranslationFailureResponse;
    for (NSNumber *value in @[@(SGRAutoTranslatorGoogle), @(SGRAutoTranslatorBing), @(SGRAutoTranslatorDeepL)]) {
        SGRAutoTranslator provider = value.integerValue;
        googleEnabled = bingEnabled = YES;
        BOOL deepL = provider == SGRAutoTranslatorDeepL;
        NSString *track = NSUUID.UUID.UUIDString;
        for (NSNumber *status in @[@429, @401, @403, @503, @0]) {
            SGRAutoTranslationFailure failure = SGRAutoTranslationFailureResponse;
            if (!status.integerValue) failure = SGRAutoTranslationFailureConnection;
            else if (status.integerValue == 429 || (!deepL && status.integerValue == 503)) failure = SGRAutoTranslationFailureBusy;
            else if (deepL && (status.integerValue == 401 || status.integerValue == 403)) failure = SGRAutoTranslationFailureAuthentication;
            checkBatchResult(provider, track, source, @[@[all, status]], nil, failure);
            checkBatchResult(provider, track, source, @[merged, @[left, first], @[right, status]], partial, failure);
        }
        NSDictionary *malformed = @{@"translations":@[@{@"text":@1}]};
        checkBatchResult(provider, track, source, @[@[all, malformed]], nil, unreadable);
        checkBatchResult(provider, track, source, @[merged, @[left, first], @[right, malformed]], partial, unreadable);
        checkBatchResult(provider, track, source, split, full, SGRAutoTranslationFailureNone);
        checkBatchResult(provider, track, source, @[], full, SGRAutoTranslationFailureNone);
        checkBatchResult(provider, nil, left, @[@[left, @[@"A", @"  ", @"C", @""]]], @[@"A", @"", @"C", @""], unreadable);
        checkBatchResult(provider, nil, left, @[@[left, @[@"", @"", @"", @""]]], nil, unreadable);
        checkBatchResult(provider, nil, left, @[@[left, @[@"merged"]], @[@[@"a", @"b"], @[@"merged"]],
            @[@[@"a"], deepL ? @[] : @[@""]], @[@[@"b"], @[@"B"]], @[@[@"c", @"d"], @[@"C", @"D"]]],
            @[@"", @"B", @"C", @"D"], unreadable);
        if (!deepL) {
            checkBatchResult(provider, nil, @[@"a", @"♪", @"b", @"c\nd", @"[tag]", @"e", @"f"],
                @[@[@[@"a", @"b"], @[@"A", @"B"]], @[@[@"c\nd"], @[@"C\nD"]], @[@[@"e", @"f"], @[@"E", @"F"]]],
                @[@"A", @"♪", @"B", @"C\nD", @"[tag]", @"E", @"F"], SGRAutoTranslationFailureNone);
            checkBatchResult(provider, nil, @[@"♪", @"a", @"b"], @[@[@[@"a", @"b"], @429]], nil, SGRAutoTranslationFailureBusy);
        }
        NSUInteger limit = deepL ? 16000 : provider == SGRAutoTranslatorGoogle ? 3500 : 2800;
        NSString *longRow = [@"" stringByPaddingToLength:limit withString:@"x" startingAtIndex:0];
        checkBatchResult(provider, nil, @[longRow, @"a", @"b", @"c", @"d", longRow], @[
            @[@[longRow], @[@"before"]], @[left, @[@"bad"]], @[@[@"a", @"b"], @[@"A", @"B"]],
            @[@[@"c", @"d"], @[@"C", @"D"]], @[@[longRow], @[@"after"]]],
            @[@"before", @"A", @"B", @"C", @"D", @"after"], SGRAutoTranslationFailureNone);
        checkBatchResult(provider, nil, @[longRow, @"a", @"b", @"c", @"d", longRow], @[
            @[@[longRow], @[@"before"]], @[left, @[@"bad"]], @[@[@"a", @"b"], @429]],
            @[@"before", @"", @"", @"", @"", @""], SGRAutoTranslationFailureBusy);
        checkBulkRows(provider, bulkPartial, savedRows, NO, NO);
        checkBulkRows(provider, @[@[left, first]], first, YES, NO);
        if (deepL) checkBulkRows(provider, @[@[left, @[@"merged"]], @[@[@"a", @"b"], @[@"A", @"B"]],
            @[@[@"c", @"d"], @403]], savedRows, NO, YES);
        checkBatchResult(provider, nil, source, @[merged, @[left, first], @[right, NSNull.null]], nil, unreadable);
    }
    intelligenceProgress = @[@[@"A", @"", @"", @""], @[@"wrong count"], @[@"", @"B", @"", @""]];
    checkBulkRows(SGRAutoTranslatorAppleIntelligence, @[], savedRows, NO, NO);
    intelligenceProgress = nil;
    testKeys = savedKeys;
    googleEnabled = savedGoogle;
    bingEnabled = savedBing;
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    CHECK([NSFileManager.defaultManager removeItemAtURL:SGLyricsTestCacheRoot() error:nil]);
    puts("Batch recovery: sparse bisection, terminal errors, stale answers, memo eligibility, bulk storage and interrupted progress");
}
