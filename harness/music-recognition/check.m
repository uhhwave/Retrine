#import "Shared/MusicRecognition/AudD.h"
#import "Shared/MusicRecognition/MusicResults.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/MusicRecognition/MusicLookup.m"
#import "../harness-fail.h"

@interface Input : NSObject <SGRecognitionSource>
@property (nonatomic) BOOL active, released, keep, fail;
@property (nonatomic) SGMusicEngine asked;
@end
@implementation Input
- (void)prepare:(SGRecognitionSession *)session generation:(NSUInteger)generation {}
- (BOOL)listen:(SGMusicEngine)engine keepAudio:(BOOL)keep {
    _active = YES;
    _keep = keep;
    return !_fail;
}
- (void)stopAudio { _active = NO; }
- (void)identify:(SGMusicEngine)engine { HARNESS_CHECK(!_active); _asked = engine; }
- (void)cancel { [self stopAudio]; _released = YES; }
@end

static void promptLifecycle(void) {
    SGRecognitionSession *session = [SGRecognitionSession new];
    Input *input = [Input new];
    [session start:input engine:SGMusicAutomatic authorizedAudD:NO];
    NSUInteger generation = session.generation;
    [session requestingPermission:generation];
    [session activity:SGMusicInactive generation:generation];
    [session permission:YES active:NO generation:generation];
    HARNESS_CHECK(session.state == SGMusicPreparing && !input.active);
    [session activity:SGMusicActive generation:generation];
    HARNESS_CHECK(session.state == SGMusicListening && input.active);
    [session activity:SGMusicInactive generation:generation];
    HARNESS_CHECK(input.released && !input.active && session.state == SGMusicReady);

    input = [Input new];
    [session start:input engine:SGMusicAutomatic authorizedAudD:NO];
    generation = session.generation;
    [session requestingPermission:generation];
    [session activity:SGMusicInactive generation:generation];
    [session activity:SGMusicActive generation:generation];
    HARNESS_CHECK(!input.active);
    [session permission:YES active:YES generation:generation];
    HARNESS_CHECK(input.active);
    [session captured:generation startedAt:20];
    [session activity:SGMusicInactive generation:generation];
    HARNESS_CHECK(input.released && session.state == SGMusicReady);

    input = [Input new];
    [session start:input engine:SGMusicAutomatic authorizedAudD:NO];
    generation = session.generation;
    [session requestingPermission:generation];
    [session permission:YES active:NO generation:generation];
    [session activity:SGMusicBackground generation:generation];
    [session activity:SGMusicActive generation:generation];
    [session permission:YES active:YES generation:generation];
    HARNESS_CHECK(session.state == SGMusicReady && input.released && !input.active);
}

static void auddClock(void) {
    for (NSNumber *engine in @[@(SGMusicAudD), @(SGMusicAutomatic)]) {
        SGRecognitionSession *session = [SGRecognitionSession new];
        Input *input = [Input new];
        [session start:input engine:engine.integerValue authorizedAudD:YES];
        NSUInteger generation = session.generation;
        [session permission:YES active:YES generation:generation];
        [session captured:generation startedAt:100];
        if (engine.integerValue == SGMusicAutomatic)
            [session finish:SGMusicUnavailable match:nil generation:generation];
        SGMusicMatch *song = [SGMusicMatch new];
        song.offset = 32;
        [session finish:SGMusicMatched match:song generation:generation];
        SGMusicClock *clock = [[SGMusicClock alloc] initWithMatch:song];
        HARNESS_CHECK(input.asked == SGMusicAudD && [clock secondsAt:110] == 42);
    }
}

static void lifecycle(void) {
    SGRecognitionSession *session = [SGRecognitionSession new];
    for (NSNumber *terminal in @[@(SGMusicOffline), @(SGMusicMiss), @(SGMusicError), @(SGMusicReady), @(SGMusicMatched)]) {
        Input *input = [Input new];
        session.changed = ^(SGMusicState state, SGMusicMatch *song) {
            if (state == terminal.integerValue) HARNESS_CHECK(!input.active && input.released);
        };
        [session start:input engine:SGMusicAutomatic authorizedAudD:NO];
        NSUInteger g = session.generation;
        HARNESS_CHECK(!input.active);
        [session permission:YES active:YES generation:g];
        HARNESS_CHECK(input.active && !input.keep);
        if (terminal.integerValue == SGMusicMatched) {
            [session captured:g startedAt:10];
            HARNESS_CHECK(!input.active && input.asked == SGMusicShazam);
        }
        [session finish:terminal.integerValue match:terminal.integerValue == SGMusicMatched ? [SGMusicMatch new] : nil generation:g];
        HARNESS_CHECK(session.state == terminal.integerValue && !input.active && input.released);
        [session permission:YES active:YES generation:g];
        [session finish:SGMusicDenied match:nil generation:g];
        HARNESS_CHECK(session.state == terminal.integerValue && !input.active);
    }
    session.changed = nil;
    Input *first = [Input new], *second = [Input new];
    [session start:first engine:SGMusicAutomatic authorizedAudD:YES];
    NSUInteger old = session.generation;
    [session permission:YES active:YES generation:old];
    [session start:second engine:SGMusicAudD authorizedAudD:YES];
    [session permission:YES active:YES generation:old];
    HARNESS_CHECK(!first.active && !second.active && session.state == SGMusicPreparing);
    [session permission:YES active:YES generation:session.generation];
    [session captured:old startedAt:10];
    [session finish:SGMusicOffline match:nil generation:old];
    HARNESS_CHECK(second.active && second.keep);
    [session captured:session.generation startedAt:20];
    HARNESS_CHECK(second.asked == SGMusicAudD);
    [session cancel];
    HARNESS_CHECK(second.released && session.state == SGMusicReady);
    Input *missing = [Input new];
    [session start:missing engine:SGMusicAudD authorizedAudD:NO];
    HARNESS_CHECK(session.state == SGMusicUnavailable && !missing.active);
    Input *denied = [Input new];
    [session start:denied engine:SGMusicShazam authorizedAudD:NO];
    [session permission:NO active:YES generation:session.generation];
    HARNESS_CHECK(session.state == SGMusicDenied && !denied.active);
    Input *failure = [Input new];
    failure.fail = YES;
    [session start:failure engine:SGMusicShazam authorizedAudD:YES];
    [session permission:YES active:YES generation:session.generation];
    HARNESS_CHECK(session.state == SGMusicError && !failure.active);
    for (NSArray *scenario in @[@[@(SGMusicAutomatic), @YES, @(SGMusicUnavailable), @(SGMusicAudD)],
                                @[@(SGMusicAutomatic), @NO, @(SGMusicUnavailable), @(SGMusicShazam)],
                                @[@(SGMusicShazam), @YES, @(SGMusicUnavailable), @(SGMusicShazam)],
                                @[@(SGMusicAutomatic), @YES, @(SGMusicMiss), @(SGMusicShazam)],
                                @[@(SGMusicAutomatic), @YES, @(SGMusicOffline), @(SGMusicShazam)]]) {
        Input *input = [Input new];
        [session start:input engine:[scenario[0] integerValue] authorizedAudD:[scenario[1] boolValue]];
        [session permission:YES active:YES generation:session.generation];
        [session captured:session.generation startedAt:20];
        [session finish:[scenario[2] integerValue] match:nil generation:session.generation];
        HARNESS_CHECK(input.asked == [scenario[3] integerValue]);
        if (input.asked == SGMusicAudD) {
            HARNESS_CHECK(input.keep && session.state == SGMusicMatching && !input.active);
            [session finish:SGMusicUnavailable match:nil generation:session.generation];
        }
        HARNESS_CHECK(input.released && session.state == [scenario[2] integerValue]);
    }
    Input *abandoned = [Input new];
    [session start:abandoned engine:SGMusicAutomatic authorizedAudD:NO];
    [session permission:YES active:YES generation:session.generation];
    session = nil;
    HARNESS_CHECK(!abandoned.active && abandoned.released);
    NSError *offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    HARNESS_CHECK(SGMusicOfflineError([NSError errorWithDomain:@"service" code:1 userInfo:@{NSUnderlyingErrorKey:offline}]));
}

static NSData *utf8(NSString *text) { return [text dataUsingEncoding:NSUTF8StringEncoding]; }
static void audio(void) {
    float samples[] = {-0.5, 0.5};
    HARNESS_CHECK(SGMusicRMS(samples, 2) == 0.5 && SGMusicRMS(NULL, 0) == 0);
    NSMutableData *wav = SGMusicWAV(samples, 2);
    SGMusicErasePCM(samples, 2);
    HARNESS_CHECK(samples[0] == 0 && samples[1] == 0);
    const uint8_t expected[] = "RIFF\x28\0\0\0WAVEfmt \x10\0\0\0\1\0\1\0\x80\x3e\0\0\0\x7d\0\0\2\0\x10\0data\4\0\0\0\0\xc0\0\x40";
    HARNESS_CHECK(wav.length == sizeof expected - 1 && !memcmp(wav.bytes, expected, wav.length));
    NSMutableData *longest = [NSMutableData dataWithLength:192001 * sizeof(float)];
    HARNESS_CHECK(SGMusicWAV(longest.bytes, 192000).length == 384044 && !SGMusicWAV(longest.bytes, 192001));
    HARNESS_CHECK(!SGAudDForm(nil, wav, @"boundary") && !SGAudDForm(@"invalid\r\n", wav, @"boundary"));
    NSString *token = NSUUID.UUID.UUIDString;
    NSMutableData *body = SGAudDForm(token, wav, @"part");
    NSString *prefix = [NSString stringWithFormat:@"--part\r\nContent-Disposition: form-data; name=\"api_token\"\r\n\r\n%@\r\n--part\r\n"
        @"Content-Disposition: form-data; name=\"return\"\r\n\r\nspotify\r\n--part\r\n"
        @"Content-Disposition: form-data; name=\"file\"; filename=\"sample.wav\"\r\nContent-Type: audio/wav\r\n\r\n", token];
    NSMutableData *frame = [utf8(prefix) mutableCopy];
    [frame appendData:wav];
    [frame appendData:utf8(@"\r\n--part--\r\n")];
    HARNESS_CHECK([frame isEqual:body]);
    SGMusicErase(body);
    HARNESS_CHECK(!body.length);
    SGMusicMatch *match;
    HARNESS_CHECK(SGAudDParse(utf8(@"{\"status\":\"success\",\"result\":null}"), &match) == SGMusicMiss);
    NSString *failure = [NSString stringWithFormat:@"{\"status\":\"error\",\"error\":{\"error_message\":\"%@\"}}", token];
    HARNESS_CHECK(SGAudDParse(utf8(failure), &match) == SGMusicUnavailable && !match);
    HARNESS_CHECK(SGAudDParse([NSMutableData dataWithLength:524289], &match) == SGMusicError);
    for (NSString *bad in @[@"[]", @"{}", @"{\"status\":\"success\",\"result\":[]}",
        @"{\"status\":\"success\",\"result\":{\"artist\":5,\"title\":\"A\",\"timecode\":\"0:01\"}}",
        @"{\"status\":\"success\",\"result\":{\"artist\":\"B\",\"title\":\"A\",\"timecode\":\"1:99\"}}",
        @"{\"status\":\"success\",\"result\":{\"artist\":\"B\",\"title\":\"A\",\"timecode\":\"0:01\",\"spotify\":{\"album\":true}}}"])
        HARNESS_CHECK(SGAudDParse(utf8(bad), &match) == SGMusicError && !match);
    NSData *reply = utf8(@"{\"status\":\"success\",\"result\":{\"artist\":\"B\",\"title\":\"A\",\"timecode\":\"1:02\","
        @"\"spotify\":{\"uri\":\"spotify:track:1234567890abcdefABCDEF\",\"external_ids\":{\"isrc\":\"GBABC1234567\"}}}}");
    HARNESS_CHECK(SGAudDParse(reply, &match) == SGMusicMatched && match.offset == 62 && [match.title isEqual:@"A"] &&
                  [match.trackURI isEqual:@"spotify:track:1234567890abcdefABCDEF"] && [match.isrc isEqual:@"GBABC1234567"]);
}

static SGPBField *track(NSString *uri, NSString *artist) {
    NSData *names = SGPBSerialize(@[SGPBBytes(4, SGPBSerialize(@[SGPBString(2, artist)]))]);
    return SGPBBytes(1, SGPBSerialize(@[SGPBString(1, uri), SGPBString(2, @"A/B?"), SGPBBytes(5, names)]));
}
static void results(void) {
    SGMusicMatch *song = [SGMusicMatch new];
    song.artist = @"C+D";
    song.title = @"A/B?";
    HARNESS_CHECK([SGMusicSearchURI(song).absoluteString isEqual:@"spotify:search:A%2FB%3F%20C%2BD"]);
    HARNESS_CHECK(SGIsMusicURI(@"retrine:music-recognition") && SGIsMusicURI(@"spotify:retrine:music-recognition") &&
                  !SGIsMusicURI(@"retrine:music-recognition?start=1"));
    NSData *reply = SGPBSerialize(@[track(@"spotify:track:1234567890123456789012", @"Wrong"), track(@"spotify:track:x", song.artist),
                                  track(@"spotify:track:ab34567890123456789012", song.artist)]);
    HARNESS_CHECK([SGMusicTrackURI(reply, song) isEqual:@"spotify:track:ab34567890123456789012"]);
    HARNESS_CHECK(!SGMusicTrackURI(utf8(@"truncated"), song));
    song.offset = 3;
    song.matchedAt = 100;
    SGMusicClock *clock = [[SGMusicClock alloc] initWithMatch:song];
    NSArray *starts = @[@4000, @5000, @5500];
    HARNESS_CHECK([clock lineAt:100 startsMS:starts] == -1 && [clock lineAt:102 startsMS:starts] == 1);
    [clock toggleAt:102];
    clock.delta -= 0.5;
    HARNESS_CHECK([clock lineAt:110 startsMS:starts] == 0);
    clock.delta += 0.5;
    [clock toggleAt:111];
    HARNESS_CHECK([clock secondsAt:112] == 6 && [clock lineAt:112 startsMS:starts] == 2);
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:suite];
    for (NSInteger i = 0; i < 32; i++) {
        song.title = @(i).stringValue;
        SGMusicRemember(store, song);
    }
    NSArray *history = SGMusicHistory(store);
    HARNESS_CHECK(history.count == 30 && [history.firstObject[@"title"] isEqual:@"31"] && [history.lastObject[@"title"] isEqual:@"2"]);
    SGMusicClear(store);
    HARNESS_CHECK(!SGMusicHistory(store).count);
    [store removePersistentDomainForName:suite];
}
static NSArray *names, *providerOrder;
static BOOL sourcesEnabled, queriedLRCLIB;
BOOL SGLyricsEnabled(void) { return sourcesEnabled; }
NSArray<NSString *> *SGLyricsOrder(void) { return providerOrder; }
BOOL SGLyricsRemotePathBlocked(void) { return NO; }
void SGLyricsNoteTrackNames(NSString *trackID, NSString *title, NSString *artist) {
    HARNESS_CHECK(NSThread.isMainThread);
    names = @[trackID, title, artist];
}
void SGLyricsFetch(NSString *trackID, void (^done)(SGLyricsResult *)) {
    HARNESS_CHECK([trackID isEqual:@"0123456789abcdefghijAB"]);
    HARNESS_CHECK(([names isEqual:@[@"0123456789abcdefghijAB", @"Song", @"Artist"]]));
    done(nil);
}
void SGLrcLibSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *)) {
    queriedLRCLIB = YES;
    done(@[]);
}
SGLyricsResult *SGLyricsSnapshot(SGLyricsResult *result) { HARNESS_FAIL(@"Unexpected snapshot"); }
void SGLyricsPageLines(NSArray *lines, NSArray **starts, NSArray **texts) { HARNESS_FAIL(@"Unexpected lines"); }
SGLyricsResult *SGLrcLibRecordResult(NSDictionary *record) { HARNESS_FAIL(@"Unexpected record"); }
NSInteger SGLyricsSongRank(NSString *title, NSString *artist, NSString *other, NSArray *artists) { HARNESS_FAIL(@"Unexpected ranking"); }

static void lyrics(void) {
    SGMusicMatch *song = [SGMusicMatch new];
    song.title = @"Song";
    song.artist = @"Artist";
    song.trackURI = @"spotify:track:0123456789abcdefghijAB";
    __block BOOL settled = NO;
    void (^done)(SGLyricsResult *, BOOL) = ^(SGLyricsResult *result, BOOL offline) { settled = YES; };
    sourcesEnabled = YES;
    providerOrder = @[@"lrclib"];
    SGMusicLyrics(song, done);
    HARNESS_CHECK(settled && names && !queriedLRCLIB);
    song.trackURI = nil;
    for (NSArray *scenario in @[@[@NO, @[@"lrclib"], @NO], @[@NO, @[], @NO],
                                @[@YES, @[@"genius"], @NO], @[@YES, @[@"genius", @"lrclib"], @YES]]) {
        sourcesEnabled = [scenario[0] boolValue];
        providerOrder = scenario[1];
        settled = queriedLRCLIB = NO;
        SGMusicLyrics(song, done);
        HARNESS_CHECK(settled && queriedLRCLIB == [scenario[2] boolValue]);
    }
}

int main(void) {
    @autoreleasepool {
        promptLifecycle();
        auddClock();
        lyrics();
        lifecycle();
        audio();
        results();
        puts("Music recognition: ok");
    }
    return 0;
}
