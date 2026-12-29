// Uses the same real keeper, walk, store and URLSession delegate decisions as state-check.m.
static NSString *const maskedLine = @"I keep a gr**n lamp and a bl** door";
static NSString *const completeLine = @"I keep a green lamp and a blue door";

static SGLyricsResult *wordSheet(NSString *text) {
    SGLyricsResult *sheet = madeUpLyrics(text, SGKaraokeTimingWords);
    sheet.provider = nil;
    sheet.karaokeLines.firstObject.translation = @"기존 번역";
    return sheet;
}

static void checkFillWalk(NSInteger mode) {
    RefinementFixture *f = RefinementFixture.new;
    [f launch:mode keys:@[@"amll", @"unison", @"lrclib", @"genius"] retireOnDelivery:NO];
    [f reply:@"amll" track:f.track result:wordSheet(maskedLine) failed:NO];
    SGLyricsResult *kept = SGLyricsKeptAnswer(f.track);
    CHECK(f.deliveries == 1 && [kept.provider isEqual:@"AMLL"] && [kept.texts.firstObject isEqual:maskedLine]);
    CHECK(f.held.count == (mode == 2 ? 2 : 1));
    [f reply:@"unison" track:f.track result:wordSheet(@"I keep a green lamp and a white door") failed:NO];
    pumpUntil(^BOOL { return [kept.texts.firstObject isEqual:@"I keep a green lamp and a bl** door"]; });
    CHECK(f.held.count == 1);
    [f reply:@"lrclib" track:f.track result:wordSheet(completeLine) failed:NO];
    pumpUntil(^BOOL { return kept.starsAskAgain != nil; });
    CHECK([kept.texts.firstObject isEqual:completeLine] && f.starts.count == 3);
    SGKaraokeLine *shown = SGKaraokeLinesForTrack(f.track).firstObject;
    CHECK([SGKaraokeLineText(shown) isEqual:completeLine] && [shown.translation isEqual:@"기존 번역"]);
    CHECK([SGLyricsCreditFor(f.track) isEqual:@"AMLL"] && shown.start == 1000);
    SGSetEnabled(SGKeyLyricsFillWords, NO);
    SGLyricsFillWordsChanged();
    CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(f.track).firstObject) isEqual:maskedLine]);
    SGSetEnabled(SGKeyLyricsFillWords, YES);
    SGLyricsFillWordsChanged();
    CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(f.track).firstObject) isEqual:completeLine] && f.starts.count == 3);
    CHECK([recoveryDisk(f.track)[@"text"] isEqual:maskedLine]);
    __block BOOL read = NO;
    SGLyricsStoreLoad(f.track, ^(NSArray *lines, NSString *credit, SGLyricsResult *metadata) {
        CHECK([credit isEqual:@"AMLL"] && metadata.starsAskAgain.timeIntervalSinceNow > 0);
        CHECK([SGKaraokeLineText(SGLyricsSelectWords(lines, YES).firstObject) isEqual:completeLine]);
        read = YES;
    });
    pumpUntil(^BOOL { return read; });
    [f restore];
}

static void checkReplyKind(SGLyricsTaskKind kind, BOOL expired) {
    RefinementFixture *f = RefinementFixture.new;
    f.track = fixtureTrackID();
    [f launch:0 keys:@[@"amll", @"lrclib"] retireOnDelivery:NO];
    [f reply:@"amll" track:f.track result:wordSheet(maskedLine) failed:NO];
    HarnessDelegate *delegate = HarnessDelegate.new;
    __block NSUInteger ends = 0;
    SGForwardEnd end = ^(NSError *error) { CHECK(!error); ends++; };
    HarnessTask *task = HarnessTask.new;
    NSURL *url = [NSURL URLWithString:[@"https://spclient.wg.spotify.com/color-lyrics/v2/track/" stringByAppendingString:f.track]];
    task.currentRequest = task.originalRequest = [NSURLRequest requestWithURL:url];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:kind == SGLyricsTaskMissing ? 404 : 200
        HTTPVersion:@"HTTP/2" headerFields:nil];
    SGLyricsTaskState *state = classify((id)task, response);
    if (expired) state.receivedAt -= 3;
    if (kind == SGLyricsTaskMissing) {
        receivedResponse(delegate, nil, (id)task, response, ^(NSURLSessionResponseDisposition disposition) {
            CHECK(disposition == NSURLSessionResponseAllow); ends++;
        }, ^(NSURLResponse *given, SGDisposition handler) {
            CHECK([(NSHTTPURLResponse *)given statusCode] == 200);
            handler(NSURLSessionResponseAllow);
        });
    } else if (kind == SGLyricsTaskDonor) {
        state.kind = kind;
        state.chain = SGLyricsKeptAnswer(f.track);
        finishDonor(delegate, nil, (id)task, state, nil, nil, end);
    } else {
        finishSpotify(delegate, nil, (id)task, state, pageBody(madeUpLyrics(@"native", SGKaraokeTimingLine), nil), nil, end);
    }
    drainReplies();
    CHECK(ends == expired && delegate.deliveries == expired);
    [f reply:@"lrclib" track:f.track result:wordSheet(completeLine) failed:NO];
    pumpUntil(^BOOL { return ends && [SGKaraokeLineText(SGKaraokeLinesForTrack(f.track).firstObject) isEqual:completeLine]; });
    CHECK(delegate.deliveries == 1 && ends == 1);
    CHECK([SGKaraokeLineText(SGKaraokeLinesFromBody(delegate.lastBody).firstObject) isEqual:expired ? maskedLine : completeLine]);
    [f restore];
}

static void checkPreviewPage(SGLyricsTypes allowed, BOOL foundWords) {
    SGLyricsTypes previous = SGLyricsSourceTypes(@"lrclib");
    SGLyricsSetSourceTypes(@"lrclib", allowed);
    RefinementFixture *f = RefinementFixture.new;
    f.track = fixtureTrackID();
    f.preferWords = YES;
    SGLyricsProvider *provider = SGLyricsProviderFor(@"lrclib");
    SGLyricsAsk hold = provider.ask;
    __block void (^preview)(SGLyricsResult *);
    provider.ask = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        preview = query.soFar;
        hold(query, done);
    };
    [f launch:1 keys:@[@"lrclib"] retireOnDelivery:NO];
    HarnessDelegate *delegate = HarnessDelegate.new;
    HarnessTask *task = HarnessTask.new;
    NSURL *url = [NSURL URLWithString:[@"https://spclient.wg.spotify.com/color-lyrics/v2/track/" stringByAppendingString:f.track]];
    task.currentRequest = task.originalRequest = [NSURLRequest requestWithURL:url];
    SGLyricsTaskState *state = classify((id)task, [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/2" headerFields:nil]);
    __block NSUInteger ends = 0;
    finishSpotify(delegate, nil, (id)task, state, pageBody(madeUpLyrics(@"Native", SGKaraokeTimingNone), nil), nil,
                  ^(NSError *error) { CHECK(!error); ends++; });
    drainReplies();
    CHECK(preview);
    SGLyricsResult *exact = madeUpLyrics(@"Exact", SGKaraokeTimingLine);
    preview(exact);
    if (allowed == SGLyricsTypesWords) {
        drainReplies();
        CHECK(!SGKaraokeInstalledLines(f.track).count);
    } else pumpUntil(^BOOL { return [firstText(f.track) isEqual:@"Exact"]; });
    CHECK(!ends && !delegate.deliveries && !f.deliveries);
    [f reply:@"lrclib" track:f.track result:foundWords ? wordSheet(@"Finer") : exact failed:NO];
    pumpUntil(^BOOL { return ends && (!foundWords || [firstText(f.track) isEqual:@"Finer"]); });
    CHECK(ends == 1 && delegate.deliveries == 1 && f.deliveries == 1);
    CHECK([SGKaraokeLineText(SGKaraokeLinesFromBody(delegate.lastBody).firstObject) isEqual:foundWords ? @"Finer" : @"Native"]);
    if (!foundWords) {
        NSArray *display = nil;
        SGLyricsResolveAnswer(f.track, &display, NULL);
        CHECK(!f.delivery && ![firstText(f.track) isEqual:@"Exact"]);
        CHECK(![SGKaraokeLineText(display.firstObject) isEqual:@"Exact"]);
    }
    [f restore];
    SGLyricsSetSourceTypes(@"lrclib", previous);
}

static void checkSlowPage(BOOL synced) {
    RefinementFixture *f = RefinementFixture.new;
    f.track = fixtureTrackID();
    [f launch:0 keys:@[@"amll"] retireOnDelivery:NO];
    HarnessDelegate *delegate = HarnessDelegate.new;
    HarnessTask *task = HarnessTask.new;
    NSURL *url = [NSURL URLWithString:[@"https://spclient.wg.spotify.com/color-lyrics/v2/track/" stringByAppendingString:f.track]];
    task.currentRequest = task.originalRequest = [NSURLRequest requestWithURL:url];
    SGLyricsTaskState *state = classify((id)task, [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/2" headerFields:nil]);
    NSData *body = pageBody(madeUpLyrics(@"Native", synced ? SGKaraokeTimingLine : SGKaraokeTimingNone), nil);
    __block NSUInteger ends = 0;
    if (synced) {
        // Before the 3 s page hold elapses, our own views get Spotify's timed lines at once while the page waits.
        finishSpotify(delegate, nil, (id)task, state, body, nil, ^(NSError *error) { CHECK(!error); ends++; });
        drainReplies();
        CHECK(!ends && [firstText(f.track) isEqual:@"Native"] && [SGLyricsCreditFor(f.track) isEqual:@"Spotify"]);
        [f reply:@"amll" track:f.track result:wordSheet(@"Finer") failed:NO];
        pumpUntil(^BOOL { return ends && [firstText(f.track) isEqual:@"Finer"]; });
        CHECK(ends == 1 && delegate.deliveries == 1);
        CHECK([SGKaraokeLineText(SGKaraokeLinesFromBody(delegate.lastBody).firstObject) isEqual:@"Finer"]);
        [f restore];
        f = RefinementFixture.new;
        f.track = fixtureTrackID();
        [f launch:0 keys:@[@"amll"] retireOnDelivery:NO];
        delegate = HarnessDelegate.new;
        task = HarnessTask.new;
        url = [NSURL URLWithString:[@"https://spclient.wg.spotify.com/color-lyrics/v2/track/" stringByAppendingString:f.track]];
        task.currentRequest = task.originalRequest = [NSURLRequest requestWithURL:url];
        state = classify((id)task, [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/2" headerFields:nil]);
        ends = 0;
    }
    state.receivedAt -= 4;
    finishSpotify(delegate, nil, (id)task, state, body, nil, ^(NSError *error) { CHECK(!error); ends++; });
    if (synced) pumpUntil(^BOOL { return ends != 0; });
    else drainReplies();
    CHECK(ends == synced);
    [f reply:@"amll" track:f.track result:wordSheet(@"Finer") failed:NO];
    pumpUntil(^BOOL { return ends && [firstText(f.track) isEqual:@"Finer"]; });
    CHECK(ends == 1 && delegate.deliveries == 1);
    CHECK([SGKaraokeLineText(SGKaraokeLinesFromBody(delegate.lastBody).firstObject) isEqual:synced ? @"Native" : @"Finer"]);
    [f restore];
}

static void checkAlternateCopy(void) {
    RefinementFixture *f = RefinementFixture.new;
    SGLyricsAsk saved = SGLrcLibCopiesAsk;
    SGLrcLibCopiesAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        done(wordSheet(@"I painted the lamp"));
    };
    [f launch:0 keys:@[@"lrclib"] retireOnDelivery:NO];
    [f reply:@"lrclib" track:f.track result:wordSheet(@"I –ed the lamp") failed:NO];
    pumpUntil(^BOOL { return [firstText(f.track) isEqual:@"I painted the lamp"]; });
    CHECK([SGLyricsCreditFor(f.track) isEqual:@"LRCLIB"] && f.deliveries == 1);
    SGLrcLibCopiesAsk = saved;
    [f restore];
}

static void checkWordReplies(void) {
    checkPreviewPage(SGLyricsTypesAny, YES);
    checkPreviewPage(SGLyricsTypesWords, NO);
    checkPreviewPage(SGLyricsTypesWords, YES);
    checkAlternateCopy();
    checkSlowPage(YES);
    checkSlowPage(NO);
    RefinementFixture *typed = RefinementFixture.new;
    typed.unnamed = YES;
    SGLyricsSetSourceTypes(@"amll", SGLyricsTypesWords);
    [typed launch:0 keys:@[@"amll", @"musixmatch"] retireOnDelivery:NO];
    [typed reply:@"amll" track:typed.track result:madeUpLyrics(@"Line only", SGKaraokeTimingLine) failed:NO];
    CHECK(!typed.deliveries);
    [typed reply:@"musixmatch" track:typed.track result:madeUpLyrics(@"Next", SGKaraokeTimingWords) failed:NO];
    CHECK([typed.delivery.provider isEqual:@"Next"]);
    SGLyricsSetSourceTypes(@"amll", SGLyricsTypesAny);
    [typed restore];
    for (NSInteger mode = 0; mode <= 2; mode++) checkFillWalk(mode);
    for (NSString *scenario in @[@"off", @"literal", @"file", @"retired", @"picked", @"offline", @"changed", @"disabled", @"miss"]) {
        RefinementFixture *f = RefinementFixture.new;
        f.track = fixtureTrackID();
        SGLyricsPlaybackChanged(f.track);
        SGSetEnabled(SGKeyLyricsFillWords, ![scenario isEqual:@"off"]);
        if ([scenario isEqual:@"picked"]) f.picked = @"amll";
        [f launch:0 keys:@[@"amll", @"lrclib"] retireOnDelivery:NO];
        SGLyricsResult *answer = wordSheet([scenario isEqual:@"literal"] ? @"Look here* *hums*" : maskedLine);
        answer.karaokeLines.firstObject.fileOwned = [scenario isEqual:@"file"];
        [f reply:@"amll" track:f.track result:answer failed:NO];
        if ([scenario isEqual:@"retired"]) {
            SGLyricsKeepChosen(f.track, madeUpLyrics(@"New answer", SGKaraokeTimingLine));
            [f reply:@"lrclib" track:f.track result:wordSheet(completeLine) failed:NO];
            CHECK([[[SGLyricsKeptAnswer(f.track) texts] firstObject] isEqual:@"New answer"]);
        } else if ([scenario isEqual:@"picked"]) {
            [f reply:@"lrclib" track:f.track result:wordSheet(completeLine) failed:NO];
            pumpUntil(^BOOL { return [SGKaraokeLineText(SGKaraokeLinesForTrack(f.track).firstObject) isEqual:completeLine]; });
            CHECK([SGLyricsChosenSource(f.track) isEqual:@"amll"]);
        } else if ([scenario isEqual:@"offline"]) {
            SGLyricsResult *stored = SGLyricsKeptAnswer(f.track);
            stored.offlineCopy = YES;
            __block BOOL ready = NO;
            SGLyricsWaitForWords(f.track, stored, 2, ^{ ready = YES; });
            CHECK(ready);
        } else if ([scenario isEqual:@"changed"] || [scenario isEqual:@"disabled"]) {
            NSString *next = fixtureTrackID();
            if ([scenario isEqual:@"changed"]) SGLyricsPlaybackChanged(next);
            else SGLyricsSetOrder(@[]);
            [f reply:@"lrclib" track:f.track result:wordSheet(completeLine) failed:NO];
            CHECK(!SGKaraokeLinesForTrack(next).count);
            CHECK([SGKaraokeLineText(SGKaraokeLinesForTrack(f.track).firstObject) isEqual:maskedLine]);
        } else if ([scenario isEqual:@"miss"]) {
            [f reply:@"lrclib" track:f.track result:nil failed:YES];
            SGLyricsResult *kept = SGLyricsKeptAnswer(f.track);
            CHECK(kept.starsAskAgain.timeIntervalSinceNow > 0 && kept.starsAskAgain.timeIntervalSinceNow <= 86400);
            CHECK([kept.texts.firstObject isEqual:maskedLine]);
        } else CHECK(f.starts.count == 1 && !f.held.count);
        [f restore];
    }
    checkReplyKind(SGLyricsTaskSpotify, NO);
    checkReplyKind(SGLyricsTaskSpotify, YES);
    checkReplyKind(SGLyricsTaskDonor, NO);
    checkReplyKind(SGLyricsTaskMissing, NO);
    puts("Lyrics reply: three request modes, reuse, sequential fill, switch, offline, picks, files, replacement, 200/404/donor and deadline passed");
}
