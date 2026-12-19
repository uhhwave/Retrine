static NSString *cacheSong(NSUInteger index) {
    return [NSString stringWithFormat:@"cache-song-%03lu", (unsigned long)index];
}

static void checkWalkCacheLRU(void) {
    SGLyricsResult *original = madeUpLyrics(@"original", SGKaraokeTimingLine);
    SGLyricsResult *replacement = madeUpLyrics(@"updated", SGKaraokeTimingWords);
    SGLyricsResult *cold = madeUpLyrics(@"cold", SGKaraokeTimingLine);
    cold.provisional = cold.resumed = YES;
    for (NSUInteger i = 0; i < 40; i++) {
        SGLyricsUseOfflineAnswer(cacheSong(i), i == 2 ? cold : original);
        SGLyricsSetCredit(cacheSong(i), @"original");
    }
    CHECK(SGLyricsKeptAnswer(cacheSong(0)) == original);
    CHECK([SGLyricsCreditFor(cacheSong(0)) isEqual:@"original"]);
    SGLyricsUseOfflineAnswer(cacheSong(1), replacement);
    SGLyricsSetCredit(cacheSong(1), @"updated");
    CHECK(cold.resumed);
    SGLyricsUseOfflineAnswer(cacheSong(40), original);
    SGLyricsSetCredit(cacheSong(40), @"new");
    CHECK(!SGLyricsKeptAnswer(cacheSong(2)) && !cold.resumed);
    CHECK(!SGLyricsCreditFor(cacheSong(2)));
    for (NSUInteger i = 0; i <= 40; i++) {
        if (i == 2) continue;
        CHECK(SGLyricsKeptAnswer(cacheSong(i)) == (i == 1 ? replacement : original));
        CHECK([SGLyricsCreditFor(cacheSong(i)) isEqual:(i == 1 ? @"updated" : i == 40 ? @"new" : @"original")]);
    }
    SGLyricsForgetAnswer(cacheSong(0));
    SGLyricsUseOfflineAnswer(cacheSong(41), original);
    CHECK(!SGLyricsKeptAnswer(cacheSong(0)) && SGLyricsKeptAnswer(cacheSong(1)) == replacement);
}

static void checkCreditCacheLRU(void) {
    SGLyricsResult *credit = [SGLyricsResult new];
    credit.creditRequired = YES;
    SGLyricsLink *link = [SGLyricsLink new];
    link.title = @"source";
    credit.creditLinks = @[link];
    for (NSUInteger i = 0; i < 100; i++) {
        credit.provider = cacheSong(i);
        SGLyricsNoteCredit(credit);
    }
    CHECK(SGLyricsCreditLinks([@"by " stringByAppendingString:cacheSong(0)]).firstObject == link);
    credit.provider = cacheSong(1);
    credit.creditRequired = NO;
    SGLyricsNoteCredit(credit);
    credit.provider = cacheSong(100);
    SGLyricsNoteCredit(credit);
    CHECK(SGLyricsCreditRequired(cacheSong(0)));
    CHECK(!SGLyricsCreditRequired(cacheSong(1)) && SGLyricsCreditLinks(cacheSong(1)).firstObject == link);
    CHECK(!SGLyricsCreditLinks(cacheSong(2)) && SGLyricsCreditLinks(cacheSong(3)).firstObject == link);
    CHECK(SGLyricsCreditLinks(cacheSong(100)).firstObject == link);
}

static void checkPickCacheLRU(void) {
    for (NSUInteger i = 0; i < 200; i++) {
        SGLyricsRestoreSourceChoice(cacheSong(i), @"musixmatch");
        SGLyricsNoteSpotifyHas(cacheSong(i), NO);
    }
    CHECK([SGLyricsChosenSource(cacheSong(0)) isEqual:@"musixmatch"]);
    CHECK(SGLyricsSpotifyHas(cacheSong(0)) == 0);
    SGLyricsRestoreSourceChoice(cacheSong(1), @"netease");
    SGLyricsNoteSpotifyHas(cacheSong(1), YES);
    SGLyricsRestoreSourceChoice(cacheSong(200), @"musixmatch");
    SGLyricsNoteSpotifyHas(cacheSong(200), NO);
    CHECK(!SGLyricsChosenSource(cacheSong(2)) && SGLyricsSpotifyHas(cacheSong(2)) == -1);
    for (NSUInteger i = 0; i <= 200; i++) {
        if (i == 2) continue;
        NSString *source = i == 1 ? @"netease" : @"musixmatch";
        CHECK([SGLyricsChosenSource(cacheSong(i)) isEqual:source]);
        CHECK(SGLyricsSpotifyHas(cacheSong(i)) == (i == 1 ? 1 : 0));
        SGLyricsDropChoice(cacheSong(i), source);
    }

    NSArray *order = SGLyricsOrder();
    SGLyricsProvider *provider = SGLyricsProviderFor(@"musixmatch");
    SGLyricsAsk saved = provider.ask;
    provider.ask = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        done(madeUpLyrics(@"offered", SGKaraokeTimingLine));
    };
    SGLyricsSetOrder(@[@"musixmatch"]);
    for (NSUInteger i = 0; i < 10; i++) SGLyricsAskOffers(cacheSong(i));
    CHECK(SGLyricsOffersSoFar(cacheSong(0), NULL)[@"musixmatch"]);
    SGLyricsAskOffers(cacheSong(10));
    CHECK(SGLyricsOffersSoFar(cacheSong(0), NULL)[@"musixmatch"]);
    CHECK(!SGLyricsOffersSoFar(cacheSong(1), NULL).count);
    CHECK(SGLyricsOffersSoFar(cacheSong(2), NULL)[@"musixmatch"]);

    NSString *hot = @"lru-automatic";
    SGKaraokeKeepSpotifyLines(hot, SGKaraokeStaticLines(@[@"original"]));
    void (^pick)(NSString *) = ^(NSString *song) {
        SGLyricsAskOffers(song);
        SGLyricsChooseSource(song, @"musixmatch");
        CHECK([SGLyricsChosenSource(song) isEqual:@"musixmatch"]);
    };
    pick(hot);
    for (NSUInteger i = 0; i < 39; i++) pick(cacheSong(i));
    pick(hot);
    pick(cacheSong(39));
    SGLyricsChooseAutomatic(hot);
    CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(hot).firstObject) isEqual:@"original"]);
    provider.ask = saved;
    SGLyricsSetOrder(order);
}

static void checkSpicyMissLRU(void) {
    SGSpicyLyricsForgetKey();
    NSHTTPURLResponse *missing = [[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://fixture.invalid"]
        statusCode:404 HTTPVersion:nil headerFields:nil];
    void (^ask)(NSUInteger, BOOL) = ^(NSUInteger index, BOOL cached) {
        SGLyricsQuery *query = [SGLyricsQuery new];
        query.trackID = [NSString stringWithFormat:@"%022lu", (unsigned long)index];
        query.requestContext = [SGLyricsRequestContext new];
        __block BOOL completed = NO;
        SGSpicyLyricsAskWith(@"sl_pk_fixture", query, ^(SGLyricsResult *answer) { CHECK(!answer); completed = YES; });
        CHECK(completed == cached);
        if (!cached) {
            CHECK(sg_spicyReply);
            sg_spicyReply(nil, missing);
            sg_spicyReply = nil;
        }
        CHECK(completed && query.requestContext.definiteMiss);
    };
    for (NSUInteger i = 0; i < 100; i++) ask(i, NO);
    ask(0, YES);
    ask(100, NO);
    ask(0, YES);
    ask(2, YES);
    ask(1, NO);
    SGSpicyLyricsForgetKey();
    ask(0, NO);
    sg_spicyAuthorization = nil;
}

static void checkSourceCacheLRU(void) {
    checkWalkCacheLRU();
    checkCreditCacheLRU();
    checkPickCacheLRU();
    checkSpicyMissLRU();
    puts("source caches: hot lyrics, credits, choices, offers, metadata and negative replies survive pressure");
}
