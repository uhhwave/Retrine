#import "Shared/LockScreenLyrics/LockScreenLyrics.h"

// Actual automatic chain + actual OpenAI provider memo/parser; only HTTP and credentials are fixtures.
static id autoRetryReply(NSArray *values) {
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:values.count];
    for (NSUInteger i = 0; i < values.count; i++)
        [rows addObject:[NSString stringWithFormat:@"L%04lu\t%@", (unsigned long)i + 1, values[i]]];
    return chatReply([rows componentsJoinedByString:@"\n"]);
}
static NSArray *autoRetryProvider(NSString *track, NSArray *lines) {
    __block NSUInteger calls = 0; __block NSArray *result;
    SGLyricsTranslateWithOpenAI(track, lines, @"ko", ^(NSArray *answer, NSString *error) {
        CHECK(NSThread.isMainThread && ++calls == 1 && !error); result = answer;
    });
    waitFor(^BOOL { return calls == 1; }); return result;
}
static NSArray *autoRetryChain(NSString *track, NSArray *lines) {
    NSUInteger revision = SGRAutoTranslationClaim(track, @"ko", lines); CHECK(revision);
    NSUInteger token = SGLyricsBeginTranslation(track, @"ko"); CHECK(token);
    SGRAutoTranslationRegister(track, @"ko", token);
    __block NSUInteger calls = 0; __block NSArray *result;
    SGRAutoTranslateInOrder(lines, track, @"ko", revision, ^BOOL { return YES; }, ^(NSArray *answer, NSString *error) {
        CHECK(NSThread.isMainThread && !error && answer.count == lines.count);
        CHECK(![answer[0] length]); // Existing translation is never returned as a replacement.
    }, ^(NSArray *answer, NSString *error) {
        CHECK(NSThread.isMainThread && ++calls == 1 && !error); result = answer;
        SGRAutoTranslationFinish(track, @"ko", token);
        SGLyricsEndTranslation(track, @"ko", token);
    });
    waitFor(^BOOL { return calls == 1; }); return result;
}
static void checkHeadlessReplacement(void) {
    NSString *track = @"headless-replacement";
    NSArray *first = aiLines(@[@"Shared words", @"First version"]);
    NSArray *replacement = @[@"Shared words", @"Replacement version"];
    NSArray<SGKaraokeLine *> *second = aiLines(replacement);
    deviceAvailable = YES;
    [NSUserDefaults.standardUserDefaults setObject:@[@(SGRAutoTranslatorOnDevice)] forKey:SGRKeyLyricsAutoTranslationOrder];
    SGRAutoTranslationSettingsChanged();
    // A warm analysis makes the second delivery reach the busy job before the first reply is released.
    __block BOOL analyzed = NO;
    SGRAnalyzeLyricsLanguage(second, @"ko", ^(BOOL foreign, NSString *language) { CHECK(foreign); analyzed = YES; });
    waitFor(^BOOL { return analyzed; });
    heldDeviceReplies = [NSMutableArray array];
    __block NSArray *installed = first;
    SGRAutoTranslateWithoutView(track, first, ^BOOL { return installed == first; }, ^{});
    waitFor(^BOOL { return heldDeviceReplies.count == 1; });
    installed = second;
    __block BOOL loaded = NO;
    SGRAutoTranslateWithoutView(track, second, ^BOOL { return installed == second; }, ^{ loaded = YES; });
    waitFor(^BOOL { return loaded; });
    CHECK(heldDeviceReplies.count == 1);
    SGRAutoTranslated finishFirst = heldDeviceReplies[0];
    finishFirst(@[@"shared answer", @"old answer"], nil);
    waitFor(^BOOL { return heldDeviceReplies.count == 2; });
    SGRAutoTranslated finishSecond = heldDeviceReplies[1];
    finishSecond(@[@"replacement answer"], nil);
    waitFor(^BOOL { return !SGRTranslationJobRunning(track, @"ko"); });
    CHECK([second[0].translation isEqual:@"shared answer"] && [second[1].translation isEqual:@"replacement answer"]);
    CHECK(!SGRAutoTranslationClaim(track, @"ko", aiLines(replacement)));
    CHECK(heldDeviceReplies.count == 2);
    heldDeviceReplies = nil;
    __block BOOL deleted = NO;
    SGLyricsDeleteTranslationWithCompletion(track, @"ko", ^(NSError *error) { CHECK(!error); deleted = YES; });
    waitFor(^BOOL { return deleted; });
}

static void checkAutoRetry(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGKeyLyricsOpenAIBaseURL, SGKeyLyricsOpenAIModel, SGRKeyLyricsAutoTranslationOrder];
    NSMutableDictionary *saved = [NSMutableDictionary dictionary];
    for (NSString *key in keys) saved[key] = [defaults objectForKey:key] ?: NSNull.null;
    NSSet *savedKeys = testKeys; NSMutableDictionary *savedCredentials = openAIKeys;
    NSString *savedLanguage = testLanguage;
    BOOL savedBing = bingEnabled, savedDevice = deviceAvailable, savedAuto = autoRetryEnabled;
    CHECK(!beforeAIReply && !duplicateAIReply && !keyReadFailure && !keyWriteFailure && !keyDeleteFailure);
    testLanguage = @"ko"; bingEnabled = deviceAvailable = NO; autoRetryEnabled = YES;
    testKeys = [NSSet setWithObject:@"Vitrine.OpenAI"];
    openAIKeys = [@{@"api.openai.com": [@"offline-retry-fixture" dataUsingEncoding:NSUTF8StringEncoding]} mutableCopy];
    [defaults setObject:@"https://api.openai.com/v1" forKey:SGKeyLyricsOpenAIBaseURL];
    [defaults setObject:@"offline-retry-model" forKey:SGKeyLyricsOpenAIModel];
    [defaults setObject:@[@(SGRAutoTranslatorOpenAI)] forKey:SGRKeyLyricsAutoTranslationOrder];
    SGRAutoTranslationSettingsChanged();
    CHECK(SGRAutoTranslationEnabled() && SGRAutoTranslationAvailable(SGRAutoTranslatorOpenAI, @"ko"));
    for (NSInteger provider = 1; provider < SGRAutoTranslatorCount; provider++)
        if (provider != SGRAutoTranslatorOpenAI) CHECK(!SGRAutoTranslationAvailable(provider, @"ko"));
    for (NSNumber *partial in @[@YES, @NO]) {
        NSString *track = [@"retry-provider-regression-" stringByAppendingString:partial.boolValue ? @"partial" : @"empty"];
        NSString *other = [track stringByAppendingString:@"-other"];
        NSArray *texts = @[@"Already translated source", @"Blue robot", @"Green robot"];
        NSArray<SGKaraokeLine *> *lines = aiLines(texts); lines[0].translation = @"keep existing translation";
        NSArray *incomplete = @[@"must not replace existing", partial.boolValue ? @"first translation" : @"", @""];
        NSArray *emptyRepair = partial.boolValue ? @[@""] : @[@"", @""];
        aiReplies = [@[autoRetryReply(incomplete), autoRetryReply(emptyRepair)] mutableCopy];
        NSUInteger before = aiRequests;
        NSArray *first = autoRetryChain(track, lines);
        SGRAutoTranslationProgress *status = SGRAutoTranslationProgressFor(track, @"ko");
        CHECK(aiRequests == before + 2 && !aiReplies.count);
        CHECK(status.provider == SGRAutoTranslatorOpenAI && status.total == 2 && status.completed == partial.unsignedIntegerValue);
        CHECK(status.phase == (partial.boolValue ? SGRAutoTranslationPhasePartial : SGRAutoTranslationPhaseFailed));
        CHECK(partial.boolValue ? ([first[1] isEqual:@"first translation"] && ![first[2] length]) : !first);
        CHECK([lines[0].translation isEqual:@"keep existing translation"]);
        CHECK(!SGRAutoTranslationClaim(track, @"ko", lines));
        // A second identity already has a provider memo. Retry must not globally disable/clear it.
        NSArray<SGKaraokeLine *> *otherLines = aiLines(texts); otherLines[0].translation = @"other existing";
        aiReplies = [@[autoRetryReply(@[@"ignore", @"other first", @"other second"])] mutableCopy];
        CHECK(autoRetryProvider(other, otherLines).count == 3 && aiRequests == before + 3);
        NSUInteger atRetry = aiRequests;
        CHECK(SGRAutoTranslationRetry(track, @"ko") && !SGRAutoTranslationProgressFor(track, @"ko"));
        CHECK(aiRequests == atRetry); // Retry only clears/rearms this pair; it does not send on its own.
        CHECK([autoRetryChain(other, otherLines)[2] isEqual:@"other second"] && aiRequests == atRetry);
        CHECK(SGRAutoTranslationProgressFor(other, @"ko").phase == SGRAutoTranslationPhaseComplete);
        // Model the view retaining the first attempt's successful line before asking for its gaps.
        if (partial.boolValue) lines[1].translation = first[1];
        aiReplies = [@[autoRetryReply(@[@"overwrite attempt", @"fresh first", @"fresh second"])] mutableCopy];
        NSArray *retried = autoRetryChain(track, lines);
        CHECK(aiRequests == atRetry + 1 && !aiReplies.count); // Fails with the old cached-answer behavior.
        status = SGRAutoTranslationProgressFor(track, @"ko");
        CHECK(status.phase == SGRAutoTranslationPhaseComplete && status.provider == SGRAutoTranslatorOpenAI);
        CHECK(status.completed == status.total && status.total == (partial.boolValue ? 1 : 2));
        CHECK(![retried[0] length] && [lines[0].translation isEqual:@"keep existing translation"]);
        CHECK([retried[2] isEqual:@"fresh second"]);
        if (partial.boolValue) CHECK(![retried[1] length] && [lines[1].translation isEqual:@"first translation"]);
        else CHECK([retried[1] isEqual:@"fresh first"]);
        CHECK(!SGRAutoTranslationRetry(track, @"ko"));
        CHECK([autoRetryProvider(other, otherLines)[2] isEqual:@"other second"] && aiRequests == atRetry + 1);
        // A normal call cannot reuse either the failed partial result or a fresh retry's nil memo.
        aiReplies = [@[autoRetryReply(@[@"ignore", @"ordinary first", @"ordinary second"])] mutableCopy];
        SGRAutoTranslationSettingsChanged();
        NSArray<SGKaraokeLine *> *ordinary = aiLines(texts); ordinary[0].translation = @"keep existing translation";
        autoRetryChain(track, ordinary);
        CHECK(!aiReplies.count && SGRAutoTranslationProgressFor(track, @"ko").phase == SGRAutoTranslationPhaseComplete);
        CHECK(!SGRAutoTranslationClaim(track, @"ko", aiLines(texts)));
        NSArray *replacement = @[@"Already translated source", @"Blue robot", @"Updated words"];
        NSArray<SGKaraokeLine *> *newLines = aiLines(replacement);
        newLines[0].translation = @"keep existing translation";
        aiReplies = [@[autoRetryReply(@[@"ignore", @"first", @"new translation"])] mutableCopy];
        CHECK([autoRetryChain(track, newLines)[2] isEqual:@"new translation"]);
        CHECK(!SGRAutoTranslationClaim(track, @"ko", aiLines(replacement)));
        SGRAutoTranslationSettingsChanged();
    }
    checkHeadlessReplacement();
    for (NSString *key in keys) { if (saved[key] == NSNull.null) [defaults removeObjectForKey:key]; else [defaults setObject:saved[key] forKey:key]; }
    testKeys = savedKeys; openAIKeys = savedCredentials; testLanguage = savedLanguage;
    bingEnabled = savedBing; deviceAvailable = savedDevice; autoRetryEnabled = savedAuto; aiReplies = nil;
    SGRAutoTranslationSettingsChanged();
    puts("Auto Retry: exhausted partial/empty repair is retryable, never memoized, and preserves other-track cache and existing translations");
}
