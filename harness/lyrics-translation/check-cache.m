static NSString *memoSong(NSUInteger index) {
    return [NSString stringWithFormat:@"lru-%lu", (unsigned long)index];
}

static void checkProviderLRU(void (^ask)(NSString *, NSString *, NSString *, BOOL)) {
    for (NSUInteger i = 0; i < 32; i++) ask(memoSong(i), @"Blue", @"파랑", NO);
    ask(memoSong(0), @"Blue", @"파랑", YES);
    ask(memoSong(1), @"Green", @"초록", NO);
    ask(memoSong(32), @"Red", @"빨강", NO);
    ask(memoSong(0), @"Blue", @"파랑", YES);
    ask(memoSong(1), @"Green", @"초록", YES);
    ask(memoSong(3), @"Blue", @"파랑", YES);
    ask(memoSong(32), @"Red", @"빨강", YES);
    ask(memoSong(2), @"Blue", @"새 파랑", NO);
}

static void checkTranslatorLRU(void) {
    BOOL oldGoogle = googleEnabled, oldBing = bingEnabled;
    googleEnabled = bingEnabled = YES;
    testKeys = [NSSet setWithObject:@"Vitrine.DeepL"];
    for (NSNumber *value in @[@(SGRAutoTranslatorGoogle), @(SGRAutoTranslatorBing), @(SGRAutoTranslatorDeepL)]) {
        SGRAutoTranslator provider = value.integerValue;
        checkProviderLRU(^(NSString *track, NSString *source, NSString *expected, BOOL hit) {
            NSArray *script = hit ? @[] : @[@[@[source], @[expected]]];
            checkBatchResult(provider, track, @[source], script, @[expected], SGRAutoTranslationFailureNone);
        });
    }
    googleEnabled = oldGoogle;
    bingEnabled = oldBing;

    CHECK([NSURLProtocol registerClass:SGGeminiTitleProtocol.class]);
    for (NSNumber *value in @[@(SGLyricsAIGemini), @(SGLyricsAIClaude), @(SGLyricsAIOpenAI)]) {
        SGLyricsAI service = value.integerValue;
        giveProviderKey(service);
        checkProviderLRU(^(NSString *track, NSString *source, NSString *expected, BOOL hit) {
            gapReplies(service, hit ? @[] : @[[@"L0001\t" stringByAppendingString:expected]]);
            NSString *problem = nil;
            NSArray *rows = askLyrics(service, track, aiLines(@[source]), SGLyricsReplyIndexed, &problem);
            CHECK(!problem && [rows isEqual:@[expected]]);
        });
    }
    [NSURLProtocol unregisterClass:SGGeminiTitleProtocol.class];
    geminiTitleReplies = nil;
    aiReplies = nil;
}

static void checkModelListLRU(void) {
    giveProviderKey(SGLyricsAIOpenAI);
    modelPagesReset();
    void (^fetch)(NSUInteger, BOOL, NSString *, BOOL) = ^(NSUInteger index, BOOL fresh, NSString *expected, BOOL hit) {
        NSString *base = [@"https://api.openai.com/" stringByAppendingString:memoSong(index)];
        [NSUserDefaults.standardUserDefaults setObject:base forKey:SGKeyLyricsOpenAIBaseURL];
        __block NSArray *models;
        NSUInteger page = modelPageRequests.count;
        SGLyricsAIModelLoad *load = SGLyricsAIFetchModels(SGLyricsAIOpenAI, fresh, ^(NSArray *list, NSString *problem) {
            CHECK(NSThread.isMainThread && !problem && list);
            models = list;
        });
        if (hit) CHECK(!load);
        else {
            CHECK(load);
            modelPageDeliver(page, @{@"data": @[@{@"id": expected}]}, 200, nil);
            waitFor(^BOOL { return models != nil; });
        }
        CHECK([[models valueForKey:@"id"] isEqual:@[expected]]);
    };
    for (NSUInteger i = 0; i < 16; i++) fetch(i, NO, @"initial", NO);
    fetch(0, NO, @"initial", YES);
    fetch(1, YES, @"updated", NO);
    fetch(16, NO, @"new", NO);
    fetch(0, NO, @"initial", YES);
    fetch(1, NO, @"updated", YES);
    fetch(3, NO, @"initial", YES);
    fetch(2, NO, @"refetched", NO);
    modelPagesDone();
}

static void checkAIValueLRU(void) {
    SGLyricsAIForgotten();
    NSDictionary *(^notes)(NSUInteger) = ^NSDictionary *(NSUInteger index) {
        return SGLyricsAIValues(@"notes", memoSong(index), @"ko");
    };
    for (NSUInteger i = 0; i < 32; i++) {
        CHECK(!notes(i));
        waitFor(^BOOL { return notes(i) != nil; });
    }
    CHECK(notes(0) != nil);
    testKeys = [NSSet setWithObject:@"Vitrine.Claude"];
    aiReplies = [NSMutableArray arrayWithObject:claudeReply(@"[\"A reference.\"]")];
    NSString *problem = nil;
    CHECK([askAI(SGLyricsAIClaude, memoSong(1), @[@"Blue"], YES, &problem) isEqual:@[@"A reference."]] && !problem);
    CHECK(!notes(32));
    waitFor(^BOOL { return notes(32) != nil; });
    CHECK(notes(0) != nil && [notes(1)[@"Blue"] isEqual:@"A reference."] && notes(3) != nil);
    CHECK(!notes(2));
    waitFor(^BOOL { return notes(2) != nil; });
    aiReplies = nil;
    SGLyricsAIForgotten();
}

static void checkTranslationCacheLRU(void) {
    NSSet *savedKeys = testKeys;
    NSMutableDictionary *savedHosts = openAIKeys;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id base = [defaults objectForKey:SGKeyLyricsOpenAIBaseURL];
    [defaults removeObjectForKey:SGKeyLyricsOpenAIBaseURL];
    checkTranslatorLRU();
    checkModelListLRU();
    checkAIValueLRU();
    if (base) [defaults setObject:base forKey:SGKeyLyricsOpenAIBaseURL];
    else [defaults removeObjectForKey:SGKeyLyricsOpenAIBaseURL];
    testKeys = savedKeys;
    openAIKeys = savedHosts;
    puts("translation caches: all six translators, model lists and AI answers keep hot reads and replacements");
}
