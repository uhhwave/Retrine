static Audio melody(double seconds, double rate, long seed) {
    Audio audio = makeAudio((size_t)(seconds * rate));
    srand48(seed);
    for (double at = 0; at < seconds;) {
        double length = 0.09 + 0.1 * drand48(), level = 0.02 + 0.14 * drand48() * drand48(), hiss = 0.05 * drand48(), side = 0.3 + 0.7 * drand48();
        double tones[4] = {60 + 200 * drand48(), 320 + 260 * drand48(), 1300 + 1500 * drand48(), 4000 + 3000 * drand48()};
        for (size_t i = (size_t)(at * rate); i < audio.frames && i < (size_t)((at + length + 0.2) * rate); i++) {
            double t = i / rate - at, shape = fmin(1, t * 200) * exp(-6 * t), x = 0;
            if (t < 0) continue;
            for (int k = 0; k < 4; k++) x += sin(2 * M_PI * tones[k] * t);
            x = level * shape * (x + hiss * 8 * sin(6283 * t * t * 40));
            audio.left[i] += (float)x;
            audio.right[i] += (float)(x * side);
        }
        at += length;
    }
    return audio;
}

static void discard(Audio audio) {
    free(audio.left);
    free(audio.right);
}

static NSURL *cacheFolder(void) {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    SGSingCacheUse(url, 1LL << 40);
    return url;
}

static SGSingSong *openSong(NSString *track, int stems) {
    __block SGSingSong *song;
    SGSingCacheOpen(track, @"model", stems, nil, ^(SGSingSong *opened) { song = opened; });
    HARNESS_CHECK(waitFor(5, ^bool { return song != nil; }));
    return song;
}

// Combined's two files of a song: from the voice model alone, and with the drums and the bass.
static SGSingSong *openAlone(NSString *track) {
    __block SGSingSong *song;
    SGSingCacheOpen(track, @"voice", 1, @"model", ^(SGSingSong *opened) { song = opened; });
    HARNESS_CHECK(waitFor(5, ^bool { return song != nil; }));
    return song;
}

static bool vocalsReadBack(SGSingSong *song, SGSingSong *full, int segment, int fullSegment, int count) {
    for (int k = 0; k < count; k++) {
        const uint8_t *bytes = [song masksOf:segment frame:k];
        if (!bytes) return false;
        uint8_t held[kSGSingMaskBands * 2];
        memcpy(held, bytes, sizeof held);
        const uint8_t *whole = [full masksOf:fullSegment frame:k];
        if (!whole || memcmp(held, whole, sizeof held)) return false;
    }
    return true;
}

static void fillSong(SGSingSong *song, int segment, int first, int count) {
    size_t bytes = (size_t)song.stems * kSGSingMaskBands * 2;
    uint8_t prints[kSGSingMostRecordFrames * kSGSingPrintBytes], *masks = malloc(kSGSingMostRecordFrames * bytes);
    for (int at = first; at < first + count; at += 75) {
        int n = MIN(75, first + count - at);
        for (int i = 0; i < n; i++) {
            memset(prints + i * kSGSingPrintBytes, (at + i) % 200, kSGSingPrintBytes);
            for (size_t b = 0; b < bytes; b++) masks[i * bytes + b] = (uint8_t)((at + i) * 7 + b * 31 % 97);
        }
        [song addFrames:n from:at to:segment prints:prints masks:masks];
    }
    free(masks);
}

static bool readsBack(SGSingSong *song, int segment, int first, int count) {
    size_t bytes = (size_t)song.stems * kSGSingMaskBands * 2;
    if (segment >= song.segmentCount) return false;
    for (int k = first; k < first + count; k++) {
        const uint8_t *masks = [song masksOf:segment frame:k];
        if (!masks || [song printsOf:segment][k * kSGSingPrintBytes + 3] != k % 200) return false;
        for (size_t b = 0; b < bytes; b += 13) if (masks[b] != (uint8_t)(k * 7 + b * 31 % 97)) return false;
    }
    return true;
}

static NSArray<NSURL *> *cacheFiles(NSURL *folder) {
    NSArray<NSURL *> *all = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil];
    return [all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSURL *file, NSDictionary *b) {
        return [file.pathExtension isEqualToString:@"sing"];
    }]];
}

static void checkStore(void) {
    NSURL *folder = cacheFolder();
    static const double second = (double)kSGSingRate / kSGSingMaskHop;
    @autoreleasepool {
        SGSingSong *song = openSong(@"spotify:track:one", 3);
        CHECK(!song.segmentCount && ![song gapAfter:0] && !song.savedSeconds, "empty before the first play");
        fillSong(song, [song addSegmentAt:10], 0, 1000);
        fillSong(song, 0, 1300, 700);
        fillSong(song, [song addSegmentAt:56], 0, 500);
        CHECK(openSong(@"spotify:track:one", 3) == song && readsBack(song, 0, 0, 1000) && readsBack(song, 1, 0, 500), "the current song is readable before flush");
    }
    SGSingCacheWait();
    NSURL *file = cacheFiles(folder).firstObject;
    HARNESS_CHECK(cacheFiles(folder).count == 1 && ![file.lastPathComponent containsString:@"track"]);
    @autoreleasepool {
        SGSingSong *song = openSong(@"spotify:track:one", 3);
        CHECK(readsBack(song, 0, 0, 1000) && readsBack(song, 0, 1300, 700) && readsBack(song, 1, 0, 500) && ![song masksOf:0 frame:1100], "disk round trip preserves a gap");
        CHECK([song gapAfter:2] == 2 && fabs([song gapAfter:11] - (10 + 1000 / second)) < 0.01 && fabs([song gapAfter:41] - (56 + 500 / second)) < 0.01,
              "coverage across stretches");
        CHECK(fabs(song.savedSeconds - 2200 / second) < 0.1, "saved seconds exclude gaps");
    }
    NSMutableData *whole = [NSMutableData dataWithContentsOfURL:file];
    HARNESS_CHECK([[whole subdataWithRange:NSMakeRange(0, whole.length - 100)] writeToURL:file atomically:YES]);
    @autoreleasepool {
        SGSingSong *song = openSong(@"spotify:track:one", 3);
        CHECK(readsBack(song, 1, 0, 450) && ![song masksOf:1 frame:450], "truncated final record preserves earlier records");
        fillSong(song, 1, 450, 50);
    }
    SGSingCacheWait();
    @autoreleasepool { CHECK(readsBack(openSong(@"spotify:track:one", 3), 1, 0, 500), "new results append after a truncated record"); }
    srand48(3);
    int wrong = 0;
    for (int i = 0; i < 300; i++) @autoreleasepool {
        NSMutableData *bad = [whole mutableCopy];
        size_t at = i < 60 ? (size_t)i + 44 : (size_t)(drand48() * whole.length);
        ((uint8_t *)bad.mutableBytes)[at] ^= (uint8_t)(1 + drand48() * 254);
        HARNESS_CHECK([bad writeToURL:file atomically:YES]);
        SGSingSong *song = openSong(@"spotify:track:one", 3);
        for (int s = 0; s < song.segmentCount; s++) for (int k = 0; k < [song framesOf:s]; k++) if ([song has:k of:s] && !readsBack(song, s, k, 1)) wrong++;
    }
    CHECK(!wrong, "corruption in 300 positions never returns a wrong frame");
    [whole replaceBytesInRange:NSMakeRange(4, 1) withBytes:"\x63"];
    HARNESS_CHECK([whole writeToURL:file atomically:YES]);
    @autoreleasepool { CHECK(!openSong(@"spotify:track:one", 3).segmentCount && !cacheFiles(folder).count, "obsolete version discarded"); }
    @autoreleasepool {
        SGSingSong *held = openSong(@"0", 1);
        fillSong(held, [held addSegmentAt:0], 0, 2000);
        [held flush];
        SGSingCacheWait();
    }
    long long size = (long long)[NSData dataWithContentsOfURL:cacheFiles(folder).firstObject].length;
    SGSingCacheUse(folder, size * 7 / 2);
    @autoreleasepool {
        SGSingSong *held = openSong(@"0", 1);
        for (NSString *name in @[@"1", @"2"]) @autoreleasepool {
            SGSingSong *song = openSong(name, 1);
            fillSong(song, [song addSegmentAt:0], 0, 2000);
        }
        SGSingCacheWait();
        for (NSURL *entry in cacheFiles(folder)) [entry setResourceValue:[NSDate dateWithTimeIntervalSince1970:10] forKey:NSURLContentAccessDateKey error:nil];
        @autoreleasepool { openSong(@"1", 1); }
        @autoreleasepool {
            SGSingSong *song = openSong(@"3", 1);
            fillSong(song, [song addSegmentAt:0], 0, 2000);
        }
        SGSingCacheWait();
        CHECK(held && cacheFiles(folder).count == 3 && openSong(@"1", 1).segmentCount && !openSong(@"2", 1).segmentCount && openSong(@"3", 1).segmentCount,
              "the open song and the more recently played songs survive eviction");
    }
    CHECK([SGSingCacheSummary() hasPrefix:@"3 · "], "three saved items");
    SGSingCacheDelete();
    SGSingCacheWait();
    CHECK(waitFor(5, ^bool { return !SGSingCacheSummary(); }), "delete clears the summary");
}

static void checkStoreParts(void) {
    NSURL *folder = cacheFolder();
    static const double second = (double)kSGSingRate / kSGSingMaskHop;
    // As every version so far kept Combined's songs.
    @autoreleasepool { SGSingSong *full = openSong(@"a", 3); fillSong(full, [full addSegmentAt:10], 0, 1000); [full flush]; }
    SGSingCacheWait();
    NSURL *file = cacheFiles(folder).firstObject;
    NSData *was = [NSData dataWithContentsOfURL:file];
    @autoreleasepool {
        SGSingSong *song = openAlone(@"a"), *full = openSong(@"a", 3);
        CHECK(song.stems == 1 && fabs(song.savedSeconds - 1000 / second) < 0.1 && fabs([song gapAfter:11] - (10 + 1000 / second)) < 0.01, "a song kept with the drums and the bass is kept for the voice alone too, %.1f s", song.savedSeconds);
        CHECK(vocalsReadBack(song, full, song.segmentCount - 1, 0, 1000), "its vocals read as they are there");
        CHECK(![song takes:song.segmentCount - 1], "and that stretch takes nothing more");
        int own = [song addSegmentAt:50];
        fillSong(song, own, 0, 500);
        CHECK([song takes:own] && readsBack(song, own, 0, 500), "a new one does");
        [song flush];
    }
    SGSingCacheWait();
    CHECK(cacheFiles(folder).count == 2 && [[NSData dataWithContentsOfURL:file] isEqualToData:was], "in a file of its own, the other as it was");
    @autoreleasepool {
        SGSingSong *song = openAlone(@"a"), *full = openSong(@"a", 3);
        CHECK(readsBack(song, 0, 0, 500) && vocalsReadBack(song, full, song.segmentCount - 1, 0, 1000), "both read back from disk");
        CHECK(fabs(full.savedSeconds - 1000 / second) < 0.1 && [full gapAfter:51] == 51, "with the drums and the bass wanted, only what has them counts");
    }
    NSMutableData *bad = [was mutableCopy];
    ((uint8_t *)bad.mutableBytes)[bad.length / 2] ^= 0x55;
    [bad writeToURL:file atomically:YES];
    @autoreleasepool { CHECK(openAlone(@"a").savedSeconds > 1, "a damaged one gives what is before the damage"); }
    SGSingCacheWait();
    CHECK([[NSData dataWithContentsOfURL:file] isEqualToData:bad], "and is not touched for the voice alone");
    SGSingCacheDelete();
    SGSingCacheWait();
}

typedef struct { SGSingSong *song; double begins, off; } Part;
static size_t frame(double seconds) { return (size_t)(seconds * kSGSingRate); }

static SGSingSeparator *bandSeparator(bool stems) {
    SGSingSeparator *separator = [[SGSingSeparator alloc] initWithModel:stems ? stemBands(0.15) : voiceBands(0.15)];
    separator.identity = @"model";
    return separator;
}

typedef struct { Audio audio; SGSingEngineStats stats; double first; bool wanted; } Playback;

static Playback sing(Audio source, double from, double seconds, SGSingSeparator *separator, double rate, const Part *parts, int count,
                     void (^script)(SGSingEngine *engine, Source *source, double at)) {
    SGSingEngine *engine = SGSingEngineCreate();
    SGSingEngineChangeOutput(engine, rate);
    SGSingEngineSetSeparator(engine, separator);
    SGSingEngineSetLevel(engine, 0);
    SGSingEngineSetInstruments(engine, 0.3, 0.6, 1);
    Source pulled = {source, (size_t)(from * rate)}, *reader = &pulled;
    atomic_store(&sg_renderAllocations, 0);
    SGSingEngineSetOn(engine, true);
    __block int told = -1;
    __block double first = -1;
    __block bool wanted = false;
    malloc_logger_t *prior = malloc_logger;
    Audio out = play(engine, source, &pulled, 1024, seconds, ^(double at) {
        malloc_logger = prior;
        if (script) script(engine, reader, at);
        if ((int)(at * 5) != told) {
            told = (int)(at * 5);
            SGSingPlace places[kSGSingMostPlaces];
            double heard = reader->pulled / rate - SGSingEngineLead(engine);
            for (int i = 0; i < count; i++) places[i] = (SGSingPlace){parts[i].song, heard - parts[i].begins + parts[i].off, (unsigned)i + 1};
            SGSingEngineSetSongs(engine, places, count);
        }
        if (first < 0 && SGSingEngineReadStats(engine).mixing) first = at;
        wanted |= SGSingEngineWantsModel(engine);
        malloc_logger = countAllocation;
    });
    malloc_logger = prior;
    Playback result = {out, SGSingEngineReadStats(engine), first, wanted};
    CHECK(!atomic_load(&sg_renderAllocations), "no render allocation");
    SGSingEngineDestroy(engine);
    return result;
}

static Playback one(Audio song, double from, double seconds, SGSingSeparator *separator, Part part) {
    return sing(song, from, seconds, separator, kSGSingRate, &part, 1, nil);
}

static void checkKept(void) {
    for (int stems = 1; stems <= 3; stems += 2) {
        cacheFolder();
        Audio song = melody(40, kSGSingRate, 11), other = melody(30, kSGSingRate, 12);
        Playback first;
        @autoreleasepool {
            first = one(song, 0, 18, bandSeparator(stems > 1), (Part){openSong(@"a", stems), 0, 0.2});
            CHECK(!first.stats.fromCache && first.stats.fromModel > 18, "%d stems on first play", stems);
        }
        SGSingCacheWait();
        SGSingSong *kept = openSong(@"a", stems);
        CHECK(kept.segmentCount == 1 && [kept gapAfter:0] > 18, "one continuous saved stretch");
        size_t offset = 30000;
        Audio soft = makeAudio(song.frames);
        for (size_t i = 0; i < song.frames; i++) soft.left[i] = 0.6f * song.left[i], soft.right[i] = 0.6f * song.right[i];
        Playback again = one(soft, (double)offset / kSGSingRate, 15, nil, (Part){kept, 0, -0.6});
        for (size_t i = 0; i < again.audio.frames; i++) again.audio.left[i] /= 0.6f, again.audio.right[i] /= 0.6f;
        Audio later = {first.audio.left + offset, first.audio.right + offset, first.audio.frames - offset};
        double close = snr(later, again.audio, frame(5), frame(14.9));
        CHECK(!again.wanted && !again.stats.windows && again.stats.fromCache > 15 && again.first > 0 && again.first < 2,
              "softer replay without model, first mix %.2f s, cache %.2f s", again.first, again.stats.fromCache);
        CHECK(close > 22, "replay matches model at %.1f dB", close);
        discard(soft); discard(first.audio); discard(again.audio);
        Playback gap = one(song, 14, 9, nil, (Part){kept});
        CHECK(gap.wanted && gap.stats.fromCache > 4 && gap.stats.fromCache < 7, "uncached gap requests model");
        discard(gap.audio);
        Playback more = one(song, 10, 18, bandSeparator(stems > 1), (Part){kept, 0, 0.5});
        CHECK(kept.segmentCount == 1 && [kept gapAfter:0] > 27 && more.stats.fromCache > 7.5 && more.stats.fromModel < 15, "new frames extend the saved stretch");
        discard(more.audio);
        double before = kept.savedSeconds;
        Playback dry = one(other, 0, 8, nil, (Part){kept});
        CHECK(!dry.stats.fromCache && dry.first < 0 && snr(other, dry.audio, frame(6.2), frame(7.9)) > 100,
              "different recording rejects cached masks and returns to full volume after the bounded quiet start");
        discard(dry.audio);
        Playback alternative = one(other, 0, 8, bandSeparator(stems > 1), (Part){kept});
        CHECK(!alternative.stats.fromCache && alternative.stats.fromModel > 8 && kept.savedSeconds > before + 7, "another recording gets its own stretch");
        discard(alternative.audio);
        Playback known = one(other, 0, 8, nil, (Part){kept});
        CHECK(known.stats.fromCache > 8, "new recording recognized next time");
        discard(known.audio); discard(song); discard(other);
        SGSingCacheDelete();
        SGSingCacheWait();
    }
}

// A song with a break in it, rested through as it is separated, then sung again without the model: from another place, so that
// the windows fall elsewhere, and with the position told a little wrong.
static void checkKeptBreak(void) {
    cacheFolder();
    const double from = 5, to = 12;
    double plays[2][2] = {{0.7, -0.3}, {0.9, 0.2}};
    const char *own = getenv("SING_BREAK");
    double rate = kSGSingRate;
    int count = own && sscanf(own, "%lf %lf %lf", &plays[0][0], &plays[0][1], &rate) >= 2 ? 1 : 2;
    Audio song = melody(24, rate, 31);
    size_t (^frameAt)(double) = ^(double seconds) { return (size_t)(seconds * rate); };
    void (^tell)(SGSingEngine *, Source *, double) = ^(SGSingEngine *engine, Source *source, double off) {
        double heard = (double)source->pulled / rate - SGSingEngineLead(engine) + off;
        SGSingEngineSetBreak(engine, from - heard, to - heard);
    };
    @autoreleasepool {
        SGSingSong *kept = openSong(@"a", 1);
        Playback first = sing(song, 0, 17, bandSeparator(false), rate, (Part[]){{kept, 0, 0}}, 1, ^(SGSingEngine *engine, Source *source, double at) { tell(engine, source, 0); });
        double gap = [kept gapAfter:0];
        CHECK(first.stats.rested >= 3 && gap > from && gap < from + 2, "a break of %.0f s: %llu windows rested, %llu separated, and what is kept ends at %.1f s", to - from, first.stats.rested, first.stats.windows, gap);
        for (int i = 0; i < count; i++) {
            double offset = plays[i][0], off = plays[i][1];
            Playback again = sing(song, offset, 16 - offset, nil, rate, (Part[]){{kept, 0, off}}, 1, ^(SGSingEngine *engine, Source *source, double at) {
                tell(engine, source, off);
            });
            Audio same = {first.audio.left + frameAt(offset), first.audio.right + frameAt(offset), first.audio.frames - frameAt(offset)};
            Audio dry = {song.left + frameAt(offset), song.right + frameAt(offset), song.frames - frameAt(offset)};
            double before = snr(same, again.audio, frameAt(fmax(3 - offset, 1.5)), frameAt(from - 0.1 - offset));
            double within = snr(dry, again.audio, frameAt(8 - offset), frameAt(9.5 - offset));
            double after = snr(same, again.audio, frameAt(to + 0.6 - offset), frameAt(15.9 - offset));
            CHECK(!again.wanted && !again.stats.windows && again.stats.rested >= 3, "again from %.1f s, told %+.1f s wrong, without the model: it is not asked for, and %llu windows rest", offset, off, again.stats.rested);
            CHECK(before > 22 && after > 22 && within > 60, "what plays is what played the first time before the break (%.1f dB) and after it (%.1f dB), and the song in it (%.0f dB)", before, after, within);
            discard(again.audio);
        }
        Playback revoked = sing(song, 1, 9, nil, rate, (Part[]){{kept, 0, 0}}, 1, ^(SGSingEngine *engine, Source *source, double at) {
            if (at < 4) tell(engine, source, 0);
            else SGSingEngineSetBreak(engine, 0, 0);
        });
        CHECK(revoked.wanted, "the break taken back while it nears: the model is asked for");
        discard(revoked.audio);
        discard(first.audio);
    }
    discard(song);
    SGSingCacheDelete();
    SGSingCacheWait();
}

// A song kept both ways, played with no model: the vocals alone, then the page opens (the full song told), then it goes.
static void checkKeptPartsAt(double rate) {
    cacheFolder();
    Audio source = melody(26, rate, 11);
    SGSingSong *full = openSong(@"b", 3);
    Part part = {full, 0, 0};
    discard(sing(source, 0, 20, bandSeparator(true), rate, &part, 1, nil).audio);
    double kept = full.savedSeconds;
    [full flush];
    SGSingCacheWait();
    CHECK(kept > 15, "%.1f s kept with the drums and the bass", kept);
    SGSingSong *alone = openAlone(@"b");
    SGSingEngine *engine = SGSingEngineCreate();
    SGSingEngineChangeOutput(engine, rate);
    SGSingEngineSetLevel(engine, 0);
    SGSingEngineSetOn(engine, true);
    Source pulled = {source, 0};
    Source *reader = &pulled;
    __block int told = -1;
    __block double apart = -1;
    __block unsigned long long dry = 0;
    __block bool aloneBefore = false, wants = false;
    discard(play(engine, source, &pulled, 1024, 14, ^(double played) {
        double at = played, heard = reader->pulled / rate - SGSingEngineLead(engine);
        bool page = at >= 6;
        if ((int)(at * 5) != told) {
            told = (int)(at * 5);
            SGSingPlace place = {page ? full : alone, heard, page ? 3 : 2};
            SGSingEngineSetSongs(engine, &place, 1);
        }
        if (at >= 4 && at < 6) aloneBefore = SGSingEngineVocalsAlone(engine), dry = SGSingEngineReadStats(engine).dryFrames;
        if (page && apart < 0 && !SGSingEngineVocalsAlone(engine)) apart = at - 6;
        wants |= SGSingEngineWantsModel(engine);
    }));
    SGSingEngineStats stats = SGSingEngineReadStats(engine);
    CHECK(aloneBefore && apart >= 0 && apart < 1.5, "at %.0f Hz with no model the vocals play, and with the full song told the drums and the bass come from it %.2f s on", rate, apart);
    CHECK(!stats.windows && !wants && stats.dryFrames == dry, "no model asked for, none of it dry");
    SGSingEngineDestroy(engine);

    // The vocals alone of one kept only so, the full song told, a voice model there: it goes on, and tries for the rest once a window.
    engine = SGSingEngineCreate();
    SGSingEngineChangeOutput(engine, rate);
    SGSingEngineSetLevel(engine, 0);
    SGSingEngineSetSeparator(engine, bandSeparator(false));
    SGSingEngineSetOn(engine, true);
    Source again = {source, 0};
    SGSingSong *empty = openSong(@"c", 3);
    discard(play(engine, source, &again, 1024, 8, ^(double played) {
        SGSingPlace place = {empty, played, 5};
        SGSingEngineSetSongs(engine, &place, 1);
    }));
    stats = SGSingEngineReadStats(engine);
    CHECK(stats.windows >= 3 && stats.windows < 9 && SGSingEngineVocalsAlone(engine) && empty.savedSeconds == 0, "the voice model alone on a song told in full: %llu windows, and nothing kept there without the drums and the bass", stats.windows);
    SGSingEngineDestroy(engine);

    // A break rested through with the full song told: each window of it once, though it could have the drums and the bass.
    engine = SGSingEngineCreate();
    SGSingEngineChangeOutput(engine, rate);
    SGSingEngineSetLevel(engine, 0);
    SGSingEngineSetSeparator(engine, bandSeparator(false));
    SGSingEngineSetOn(engine, true);
    Source rest = {source, 0};
    discard(play(engine, source, &rest, 1024, 14, ^(double played) {
        double at = played;
        SGSingPlace place = {full, at, 7};
        SGSingEngineSetSongs(engine, &place, 1);
        SGSingEngineSetBreak(engine, 2 - at, 18 - at);
    }));
    stats = SGSingEngineReadStats(engine);
    CHECK(stats.rested >= 4 && stats.rested < 16, "a break in it: %llu windows rest", stats.rested);
    SGSingEngineDestroy(engine);

    // As Instruments comes in the full song is told first, with nothing kept yet, and the separator a moment later.
    engine = SGSingEngineCreate();
    SGSingEngineChangeOutput(engine, rate);
    SGSingEngineSetLevel(engine, 0);
    SGSingSeparator *voice = bandSeparator(false), *both = bandSeparator(true);
    SGSingEngineSetSeparator(engine, voice);
    SGSingEngineSetOn(engine, true);
    Source last = {source, 0};
    __block double in = -1;
    discard(play(engine, source, &last, 1024, 14, ^(double played) {
        double at = played;
        SGSingPlace place = {at < 8 ? alone : empty, at, at < 8 ? 8 : 9};
        SGSingEngineSetSongs(engine, &place, 1);
        if (at >= 8.1) SGSingEngineSetSeparator(engine, both);
        if (at >= 8.1 && in < 0 && !SGSingEngineVocalsAlone(engine)) in = at - 8.1;
    }));
    // A break with both models in, taken back as it is held.
    SGSingEngineFlush(engine);
    Source broken = {source, 0};
    __block double base = -1, whole = -1;
    __block bool rested = false;
    discard(play(engine, source, &broken, 1024, 14, ^(double played) {
        if (base < 0) base = played;
        double at = played - base;
        SGSingEngineSetSongs(engine, NULL, 0);
        SGSingEngineSetBreak(engine, at < 8 ? 2 - at : 0, at < 8 ? 18 - at : 0);
        if (at > 7 && at < 8) rested = SGSingEngineVocalsAlone(engine);
        if (at > 8 && whole < 0 && !SGSingEngineVocalsAlone(engine)) whole = at - 8;
    }));
    CHECK(rested && whole >= 0 && whole < 1.5, "a break taken back with both models in: apart %.2f s after", whole);
    CHECK(in >= 0 && in < 1.5, "the song told before the separator is there: apart %.2f s after it is", in);
    SGSingEngineDestroy(engine);
    discard(source);
    SGSingCacheDelete();
    SGSingCacheWait();
}
static void checkKeptParts(void) {
    checkKeptPartsAt(kSGSingRate);
    checkKeptPartsAt(48000);
}

static void checkKeptSeek(void) {
    cacheFolder();
    Audio song = melody(50, kSGSingRate, 21);
    SGSingSong *kept = openSong(@"a", 1);
    discard(one(song, 20, 14, bandSeparator(false), (Part){kept, 0, 0.4}).audio);
    Playback start = one(song, 0, 24, bandSeparator(false), (Part){kept, 0, -0.4});
    CHECK(kept.segmentCount == 2 && start.stats.fromCache > 1 && [kept gapAfter:0] > 34, "disjoint plays cover a continuous interval");
    discard(start.audio);
    __block int sought = 0;
    Part part = {kept};
    Playback replay = sing(song, 2, 20, nil, kSGSingRate, &part, 1, ^(SGSingEngine *engine, Source *source, double at) {
        double to = at > 7 && sought == 0 ? 15 : at > 14 && sought == 1 ? 3.3 : -1;
        if (to < 0) return;
        sought++;
        SGSingEngineFlush(engine);
        source->pulled = frame(to);
    });
    CHECK(sought == 2 && !replay.wanted && !replay.stats.windows && replay.stats.fromCache > 12 && replay.stats.mixing, "seek across two stretches and back without the model");
    discard(replay.audio); discard(song);
    SGSingCacheDelete();
    SGSingCacheWait();
}

static void checkKeptNext(void) {
    cacheFolder();
    Audio a = melody(12, kSGSingRate, 31), b = melody(14, kSGSingRate, 32), both = makeAudio(a.frames + b.frames);
    memcpy(both.left, a.left, a.frames * 4); memcpy(both.right, a.right, a.frames * 4);
    memcpy(both.left + a.frames, b.left, b.frames * 4); memcpy(both.right + a.frames, b.right, b.frames * 4);
    Part parts[2] = {{openSong(@"a", 1), 0, 0.2}, {openSong(@"b", 1), 12, 0.2}};
    discard(sing(both, 0, 18, bandSeparator(false), kSGSingRate, parts, 2, nil).audio);
    CHECK(parts[0].song.savedSeconds > 10 && parts[0].song.savedSeconds < 13 && parts[1].song.savedSeconds > 6, "two tracks stored separately");
    parts[0].off = parts[1].off = -0.3;
    Playback replay = sing(both, 0, 16, nil, kSGSingRate, parts, 2, nil);
    CHECK(!replay.wanted && replay.stats.fromCache > 16, "replay spans the change of track");
    Playback second = one(b, 0, 5, nil, (Part){parts[1].song});
    CHECK(second.stats.fromCache > 5, "second song replays alone");
    discard(replay.audio); discard(second.audio); discard(a); discard(b); discard(both);
    SGSingCacheDelete();
    SGSingCacheWait();
}

static void checkKeptQuiet(void) {
    cacheFolder();
    Audio song = melody(16, kSGSingRate, 43);
    memset(song.left, 0, frame(3.2) * sizeof(float));
    memset(song.right, 0, frame(3.2) * sizeof(float));
    for (size_t i = frame(3.2); i < frame(4.6); i++) song.left[i] = song.right[i] = 0.05f * sinf(2 * (float)M_PI * 220 * i / kSGSingRate);
    Part part = {openSong(@"a", 1)};
    discard(one(song, 0, 12, bandSeparator(false), part).audio);
    Playback again = one(song, 0, 9, nil, part);
    CHECK(!again.wanted && again.stats.fromCache > 6 && part.song.segmentCount <= 2, "silence then an even tone do not request a model");
    discard(again.audio); discard(song);
    SGSingCacheDelete();
    SGSingCacheWait();
}

static void checkSilence(void) {
    cacheFolder();
    Audio song = melody(26, kSGSingRate, 44);
    memset(song.left + frame(8), 0, frame(8) * sizeof(float));
    memset(song.right + frame(8), 0, frame(8) * sizeof(float));
    Part part = {openSong(@"a", 1)};
    Playback first = one(song, 0, 22, bandSeparator(false), part);
    CHECK(first.stats.rested >= 3 && first.stats.windows + first.stats.rested >= 12, "silent windows bypass inference");
    double most = 0;
    for (size_t i = frame(8.1); i < frame(15.9); i++) most = fmax(most, fabsf(first.audio.left[i]));
    CHECK(most < 1e-4 && [part.song gapAfter:0] > 22, "silent interval is silent and saved");
    Playback again = one(song, 0, 20, nil, part);
    CHECK(!again.wanted && snr(first.audio, again.audio, frame(17), frame(19.9)) > 20, "replay continues past silence");
    memset(song.left, 0, frame(1.3) * sizeof(float));
    memset(song.right, 0, frame(1.3) * sizeof(float));
    Part quiet = {openSong(@"b", 1)};
    for (int i = 0; i < 3; i++) discard(one(song, 0, 6, bandSeparator(false), quiet).audio);
    CHECK(quiet.song.segmentCount == 1, "a short silent start stays in one stretch");
    discard(first.audio); discard(again.audio); discard(song);
    SGSingCacheDelete();
    SGSingCacheWait();
}

static void checkKept48(void) {
    Audio song = melody(20, kSGSingRate, 41), fast = melody(20, 48000, 41);
    for (int way = 0; way < 2; way++) {
        cacheFolder();
        Part part = {openSong(@"a", 1)};
        unsigned rate = way ? 48000 : kSGSingRate, next = way ? kSGSingRate : 48000;
        Playback once = sing(way ? fast : song, 0, 15, bandSeparator(false), rate, &part, 1, nil);
        Playback out = sing(way ? song : fast, 0, 11, nil, next, &part, 1, nil);
        double was = energy(once.audio.left, 5 * rate, 9 * rate) / rate;
        double is = energy(out.audio.left, 5 * next, 9 * next) / next;
        CHECK(!out.wanted && out.stats.fromCache > 11 && fabs(10 * log10(is / was)) < 0.2, "cross-rate replay %u to %u, %.2f dB", rate, next, 10 * log10(is / was));
        discard(once.audio); discard(out.audio);
        SGSingCacheDelete();
        SGSingCacheWait();
    }
    discard(song); discard(fast);
}

static void checkKeptRaces(void) {
    NSURL *folder = cacheFolder();
    Audio song = melody(14, kSGSingRate, 47);
    Part part = {openSong(@"a", 1)};
    discard(one(song, 0, 10, bandSeparator(false), part).audio);
    __block int seeks = 0;
    __block double before = 0;
    Playback again = sing(song, 0, 12, nil, kSGSingRate, &part, 1, ^(SGSingEngine *engine, Source *source, double at) {
        if (at < 6 && !(seeks++ % 30)) {
            SGSingEngineFlush(engine);
            source->pulled = 0;
            before = SGSingEngineReadStats(engine).fromCache;
        }
    });
    CHECK(again.stats.fromCache - before > 4, "replay recovers after successive seeks");
    discard(again.audio); discard(song);
    int back = 0;
    for (int i = 0; i < 1000; i++) @autoreleasepool {
        dispatch_group_t writers = dispatch_group_create();
        dispatch_semaphore_t ready = dispatch_semaphore_create(0);
        dispatch_semaphore_t resume = dispatch_semaphore_create(0);
        for (int w = 0; w < 8; w++) {
            SGSingSong *one = openSong([NSString stringWithFormat:@"b%d", w], 1);
            dispatch_group_async(writers, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                int segment = [one addSegmentAt:0];
                fillSong(one, segment, 0, 1);
                [one flush];
                dispatch_semaphore_signal(ready);
                dispatch_semaphore_wait(resume, DISPATCH_TIME_FOREVER);
                fillSong(one, segment, 1, 1);
                [one flush];
            });
        }
        HARNESS_CHECK(!dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)));
        SGSingCacheDelete();
        for (int w = 0; w < 8; w++) dispatch_semaphore_signal(resume);
        HARNESS_CHECK(!dispatch_group_wait(writers, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)));
        SGSingCacheWait();
        back += cacheFiles(folder).count > 0;
    }
    CHECK(!back, "1000 deletes racing eight writers never resurrect saved results");
}

static int runReplay(NSString *modelPath, NSString *songPath, NSString *dir) {
    Audio song = readAudio(songPath);
    HARNESS_CHECK(song.frames >= frame(40));
    sg_outDir = dir;
    NSURL *folder = [NSURL fileURLWithPath:dir isDirectory:YES];
    if (modelPath) HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil]);
    SGSingCacheUse([folder URLByAppendingPathComponent:@"cache"], 1LL << 40);
    Part part = {openSong(@"song", 1), 0, modelPath ? 0.2 : -0.3};
    if (modelPath) {
        MLModelConfiguration *configuration = [MLModelConfiguration new];
        configuration.computeUnits = MLComputeUnitsCPUAndNeuralEngine;
        MLModel *model = [MLModel modelWithContentsOfURL:[NSURL fileURLWithPath:modelPath] configuration:configuration error:nil];
        HARNESS_CHECK(model && [SGSingSeparator warmUp:model error:nil] >= 0);
        SGSingSeparator *separator = [[SGSingSeparator alloc] initWithModel:model];
        separator.identity = @"model";
        Playback first = one(song, 0, 16, separator, part), then = one(song, 12, 22, separator, part);
        writeWAV(@"first.wav", first.audio);
        writeWAV(@"then.wav", then.audio);
        CHECK(then.stats.fromCache > 3 && then.stats.fromModel > 12, "partly cached replay: %.1f s saved, %.1f s model", then.stats.fromCache, then.stats.fromModel);
        [part.song flush];
        SGSingCacheWait();
        return sg_failures ? 1 : 0;
    }
    Audio first = readAudio([dir stringByAppendingPathComponent:@"first.wav"]), then = readAudio([dir stringByAppendingPathComponent:@"then.wav"]);
    HARNESS_CHECK(first.frames >= frame(15) && then.frames >= frame(22) && part.song.savedSeconds > 30);
    Audio model = makeAudio(frame(34));
    for (size_t i = 0; i < model.frames; i++) {
        bool early = i < frame(15);
        size_t at = early ? i : i - frame(12);
        model.left[i] = (early ? first : then).left[at];
        model.right[i] = (early ? first : then).right[at];
    }
    Playback replay = one(song, 0, 32, nil, part);
    CHECK(!replay.wanted && !replay.stats.windows && replay.stats.fromCache > 30, "new process needs no model");
    double whole = snr(model, replay.audio, frame(4), frame(31)), worst = INFINITY;
    int far = 0;
    for (int second = 4; second < 31; second++) {
        size_t from = frame(second), to = frame(second + 1);
        worst = fmin(worst, snr(model, replay.audio, from, to));
        double best = -INFINITY;
        int lag = 0;
        for (int d = -200; d <= 200; d++) {
            double sum = 0;
            for (size_t i = from; i < to; i++) sum += (song.left[i] - model.left[i]) * (song.left[i + d] - replay.audio.left[i + d]);
            if (sum > best) best = sum, lag = d;
        }
        far = MAX(far, abs(lag));
    }
    CHECK(whole > 25 && worst > 18 && far <= 4, "replay %.1f dB, worst second %.1f dB, lag %d frames", whole, worst, far);
    return sg_failures ? 1 : 0;
}

static int runSkipped(NSString *path) {
    NSArray *urls = @[[NSURL fileURLWithPath:path]];
    SGSingLoaderSetForeground(YES);
    SGSingLoaderWant(urls, YES);
    SGSingLoaderMemoryLeft = 100000000;
    HARNESS_CHECK(waitFor(300, ^bool { return SGSingLoaderCurrentState() != SGSingLoaderLoading; }));
    HARNESS_CHECK(SGSingLoaderFastState() == SGSingFastSkipped && SGSingLoaderSeparator());
    SGSingLoaderMemoryLeft = 0;
    SGSingLoaderSetForeground(NO);
    SGSingLoaderSetForeground(YES);
    HARNESS_CHECK(waitFor(600, ^bool { return SGSingLoaderFastState() != SGSingFastLoading; }));
    CHECK(SGSingLoaderFastState() == SGSingFastReady, "the skipped model loaded on foreground return");
    SGSingLoaderPurge(nil);
    return sg_failures ? 1 : 0;
}

static int runMemory(int count, char **paths) {
    NSMutableArray<NSArray<NSURL *> *> *picks = [NSMutableArray array];
    for (int i = 0; i < count; i++) [picks addObject:@[[NSURL fileURLWithPath:@(paths[i])]]];
    if (count > 1) [picks addObject:@[picks[0][0], picks[1][0]]];
    SGSingLoaderSetForeground(YES);
    __block unsigned peak = 0;
    bool (^settled)(void) = ^bool {
        peak = MAX(peak, SGSingLoaderOutstanding());
        return !SGSingLoaderOutstanding() && SGSingLoaderCurrentState() != SGSingLoaderLoading && SGSingLoaderFastState() != SGSingFastLoading;
    };
    for (int round = 1; round <= 10; round++) {
        for (NSArray *pick in picks) @autoreleasepool {
            SGSingLoaderWant(pick, YES);
            HARNESS_CHECK(waitFor(600, settled) && SGSingLoaderSeparator());
        }
        printf("round %d, %s\n", round, SGSingMemoryText().UTF8String);
    }
    for (int neural = 0; neural < 2; neural++) {
        for (int i = 0; i < 10; i++) @autoreleasepool {
            SGSingLoaderWant(picks[i % picks.count], YES);
            if (neural) HARNESS_CHECK(waitFor(300, ^bool { return SGSingLoaderFastState() != SGSingFastNone || SGSingLoaderError(); }));
            settled();
        }
        HARNESS_CHECK(waitFor(600, settled) && SGSingLoaderSeparator());
        printf("ten switches while %s loads, peak %u outstanding, %s\n", neural ? "ANE" : "CPU", peak, SGSingMemoryText().UTF8String);
    }
    SGSingLoaderKeepSeconds = 2;
    SGSingLoaderRelease();
    CHECK(waitFor(10, ^bool { return !SGSingLoaderSeparator() && !SGSingLoaderOutstanding(); }), "copies released after mic off");
    return sg_failures ? 1 : 0;
}

static int checkWakes(void) {
    Audio song = melody(30, kSGSingRate, 7);
    double switches[2];
    unsigned long long windows = 0;
    for (int enabled = 0; enabled < 2; enabled++) {
        SGSingEngine *engine = SGSingEngineCreate();
        if (enabled) SGSingEngineSetSeparator(engine, bandSeparator(false));
        SGSingEngineSetOn(engine, enabled);
        Source source = {song, 0};
        discard(play(engine, song, &source, 1024, 8, ^(double at) {}));
        struct proc_taskinfo before, after;
        HARNESS_CHECK(proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &before, sizeof before) == sizeof before);
        unsigned long long baseline = SGSingEngineReadStats(engine).windows;
        discard(play(engine, song, &source, 1024, 7, ^(double at) {}));
        HARNESS_CHECK(proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &after, sizeof after) == sizeof after);
        switches[enabled] = (after.pti_csw - before.pti_csw) / 7.0;
        windows = SGSingEngineReadStats(engine).windows - baseline;
        SGSingEngineDestroy(engine);
    }
    discard(song);
    CHECK(windows * 60.0 / 7 > 25 && switches[1] - switches[0] < 60, "%llu windows in 7 s, %.1f extra thread switches/s", windows, switches[1] - switches[0]);
    return sg_failures ? 1 : 0;
}
