#import "Shared/Player/PodcastChapters.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "../sleep-timer/clock.h"
#import "../harness-fail.h"

static NSString *const episode = @"spotify:episode:one";
static SPTPlayerState *state;
static NSUInteger requests;
static SGSpotifyMetadataReply done;
@implementation SPTPlayerTrack @end
@implementation SPTPlayerState @end
SPTPlayerState *SGPlayerState(void) { return state; }
NSString *SGURIString(id uri) { return uri; }

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply reply) {
    HARNESS_CHECK([path isEqual:@"/extended-metadata/v0/extended-metadata"]);
    NSArray *entity = SGPBParse(SGPBFirst(SGPBParse(body), 2).payload);
    HARNESS_CHECK([SGPBText(SGPBFirst(entity, 1)) isEqual:episode]);
    NSMutableArray *kinds = [NSMutableArray array];
    for (SGPBField *field in entity) if (field.number == 2) [kinds addObject:@(SGPBFirst(SGPBParse(field.payload), 1).varint)];
    HARNESS_CHECK(([kinds isEqual:@[@38, @4, @12, @13]]));
    requests++;
    done = [reply copy];
    return ^{};
}

static SGPBField *extension(uint64_t kind, uint64_t status, NSString *type, NSData *value) {
    NSMutableArray *data = [NSMutableArray arrayWithObjects:SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, status)])), SGPBString(2, episode), nil];
    if (value) [data addObject:SGPBBytes(3, SGPBSerialize(@[SGPBString(1, [@"type.googleapis.com/" stringByAppendingString:type]), SGPBBytes(2, value)]))];
    return SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, kind), SGPBBytes(3, SGPBSerialize(data))]));
}
static SGPBField *segment(NSString *title, uint64_t start, uint64_t end) {
    return SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, 3), SGPBVarint(4, start), SGPBVarint(5, end), SGPBString(6, title)]));
}
static SGPBField *display(NSArray *segments, uint64_t duration) {
    return extension(38, 200, @"spotify.displaysegments.v1.DisplaySegmentsExtension", SGPBSerialize([segments arrayByAddingObject:SGPBVarint(3, duration)]));
}

static void parse(void) {
    BOOL answered;
    NSData *bytes = SGPBSerialize(@[display(@[segment(@"B", 60000, 120000), segment(@"A", 0, 90000)], 120000)]);
    NSArray<SGPodcastChapter *> *chapters = SGPodcastChaptersInReply(bytes, episode, &answered);
    HARNESS_CHECK(answered && chapters.count == 2 && [chapters.firstObject.title isEqual:@"A"] && chapters.firstObject.endMs == 60000);
    HARNESS_CHECK(!SGPodcastChaptersInReply(bytes, @"spotify:episode:other", &answered) && !answered);
    bytes = SGPBSerialize(@[display(@[segment(@"All", 0, 120000)], 120000)]);
    HARNESS_CHECK(!SGPodcastChaptersInReply(bytes, episode, &answered).count && answered);
    bytes = SGPBSerialize(@[extension(38, 404, nil, nil), extension(4, 404, nil, nil)]);
    HARNESS_CHECK(!SGPodcastChaptersInReply(bytes, episode, &answered).count && answered);
    HARNESS_CHECK(!SGPodcastChaptersInReply(SGPBSerialize(@[extension(38, 503, nil, nil)]), episode, &answered) && !answered);
    HARNESS_CHECK(!SGPodcastChaptersInReply([NSData dataWithBytes:"\xff\xff" length:2], episode, &answered) && !answered);
    HARNESS_CHECK(!SGPodcastChaptersInDescription(@"00:00 Intro\n01:00 Outro", 120000).count);
    HARNESS_CHECK(!SGPodcastChaptersInDescription(@"Out at 10:00 today\nAgain at 11:00\nand 12:00 too", 0).count);
    chapters = SGPodcastChaptersInDescription(@"<p>[00:00] A<br>01:00 — B<br>00:45 typo<br>00:65 bad<br>1:02:03 End</p>", 0);
    HARNESS_CHECK(chapters.count == 3 && chapters.lastObject.startMs == 3723000);
}

int main(void) { @autoreleasepool {
    parse();
    HarnessClockStart();
    state = [SPTPlayerState new];
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [state setValue:track forKey:@"track"];
    [track setValue:episode forKey:@"URI"];
    [state setValue:@1200 forKey:@"duration"];
    [track setValue:@{@"chapter.start_position_in_milliseconds":@"0", @"chapter.end_position_in_milliseconds":@30000} forKey:@"metadata"];
    HARNESS_CHECK(SGPodcastChapterAt(state, 1000).endMs == 30000);
    __block NSUInteger told = 0;
    [NSNotificationCenter.defaultCenter addObserverForName:SGPodcastChaptersDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) { told++; }];
    SGPodcastChaptersPrefetch(episode);
    SGPodcastChaptersPrefetch(episode);
    SGPodcastChaptersPrefetch(@"spotify:track:one");
    HARNESS_CHECK(requests == 1);
    done(nil, 0, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]);
    dispatch_async(dispatch_get_main_queue(), ^{
        SGPodcastChaptersPrefetch(episode);
        HARNESS_CHECK(told == 1 && requests == 1 && SGPodcastChaptersFailedForURI(episode) && !SGPodcastChaptersForURI(episode));
        HarnessClockAdvance(11);
        SGPodcastChaptersPrefetch(episode);
        HARNESS_CHECK(requests == 2);
        NSString *text = @"00:00 Intro\n(01:00) Secret &amp; more\n10:00 - Outro";
        done(SGPBSerialize(@[display(@[], 1200000), extension(12, 200, @"spotify.metadata.Episode", SGPBSerialize(@[SGPBString(64, text)]))]), 200, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(told == 2 && SGPodcastChaptersForURI(episode).count == 3);
            HARNESS_CHECK([SGPodcastChapterAt(state, 60000).title isEqual:@"Secret & more"]);
            HARNESS_CHECK(SGPodcastChapterAt(state, 70000).endMs == 600000 && SGPodcastChapterAt(state, 610000).endMs == 1200000);
            dispatch_async(dispatch_get_global_queue(0, 0), ^{
                NSString *report = SGPodcastChaptersDiagnosticsText();
                HARNESS_CHECK([report containsString:@"cached=3"] && [report containsString:episode] && ![report containsString:@"Secret"]);
                dispatch_async(dispatch_get_main_queue(), ^{
                    [track setValue:@"spotify:local:Someone:Something:Song:180" forKey:@"URI"];
                    HARNESS_CHECK(![SGPodcastChaptersDiagnosticsText() containsString:@"Someone"]);
                    puts("PASS: chapter metadata, fallback, cooldown and diagnostics");
                    exit(0);
                });
            });
        });
    });
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 10, false);
    HARNESS_FAIL(@"chapter callbacks did not finish");
} }
