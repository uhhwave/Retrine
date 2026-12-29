#import "Shared/WebRemote/SGRemoteServer.m"
#import <Network/Network.h>
#import "Shared/WebRemote/SGRemoteHTTP.h"
#import "Shared/WebRemote/SGRemotePlayback.h"
#import <libproc.h>
#import <sys/proc_info.h>

static void require(BOOL ok, int line) {
    if (!ok) { fprintf(stderr, "Web remote fixture failed at line %d\n", line); exit(1); }
}
#define CHECK(...) require((__VA_ARGS__), __LINE__)

@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
@end
@implementation SGKaraokeLine
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SGKaraokeWord
@end
NSString *SGKaraokeLineText(SGKaraokeLine *line) { return line.givenText; }
NSString *SGLyricsShownTranslation(SGKaraokeLine *line) { return line.translation; }
SGKaraokeTiming SGKaraokeLinesTiming(NSArray<SGKaraokeLine *> *lines) { return lines.firstObject.timing; }

static NSString *lastCommand;
static SPTPlayerTrack *track;
static SPTPlayerState *state;
static SGKaraokeLine *line;
static char mainKey;

@interface Player : NSObject
@end
@implementation Player
- (id)pause:(id)options { lastCommand = @"pause"; return nil; }
- (id)resume:(id)options { lastCommand = @"play"; return nil; }
- (void)skipToNextTrack { lastCommand = @"next"; }
- (id)skipToPreviousTrackWithOptions:(id)options { lastCommand = @"previous"; return nil; }
- (void)seekTo:(double)seconds { lastCommand = [NSString stringWithFormat:@"seek %.2f", seconds]; }
- (id)skipToNextTrackWithOptions:(id)options track:(SPTPlayerTrack *)next {
    CHECK(next == track && options == nil);
    lastCommand = @"playQueue";
    return nil;
}
@end

static Player *player;
static BOOL perform(NSDictionary *command) {
    CHECK(dispatch_get_specific(&mainKey));
    return SGRemotePerform(command, (id)player, state, @[track], ^BOOL(NSNumber *level, BOOL up) {
        lastCommand = level ? [NSString stringWithFormat:@"volume %.2f", level.doubleValue] : up ? @"up" : @"down";
        return YES;
    });
}

@protocol SGPlayerStateObserver <NSObject>
@end
static __weak id observer, reader;
static NSUInteger transitions, requests;
static BOOL permanentReader, importDeleted, missing;
static void SGAddPlayerStateObserver(id object) { observer = object; }
static SPTPlayerState *SGPlayerState(void) { CHECK(dispatch_get_specific(&mainKey)); return state; }
static NSArray *SGPlayerUpcomingTracks(SPTPlayerState *current, NSUInteger limit) { return @[track]; }
static NSString *SGURIString(id uri) { return uri; }
static NSString *SGTrackUID(SPTPlayerTrack *item) { return item.UID; }
static NSURL *SGTrackPicture(NSDictionary *metadata, BOOL small) { return [NSURL URLWithString:@"https://i.scdn.co/image/test"]; }
BOOL SGKaraokeRuns(void) { return permanentReader; }
id SGKaraokeAcquireReader(void) {
    if (!reader && !permanentReader) missing = importDeleted;
    id token = [NSObject new];
    reader = token;
    return token;
}
NSString *SGKaraokePlayingTrack(void) { return @"trackID"; }
NSString *SGKaraokeLinesTrack(NSString *key) { return key; }
NSArray *SGKaraokeLinesForTrack(NSString *key) { return missing ? nil : @[line]; }
NSArray *SGKaraokeInTimeOrder(NSArray *lines) { return lines; }
NSInteger SGKaraokePositionMs(void) { return 1200; }
NSInteger SGKaraokeDelayMs(void) { return -30; }
void SGKaraokeRequestLyrics(NSString *key) { requests++; }
static NSString *SGLyricsGeminiLanguage(void) { return @"en"; }
static void SGLyricsLoadTranslation(NSString *key, NSString *language, NSArray *lines, BOOL (^current)(void), void (^done)(void)) {}

#define NOTICE(name) NSNotificationName const name = @#name
NOTICE(SGKaraokeLinesKeptNotification);
NOTICE(SGRAutoTranslationDidChangeNotification);
NOTICE(SGLyricsTranslationSavedNotification);
NOTICE(SGLyricsTranslationRemovedNotification);
NOTICE(SGLyricsTranslationsDidChangeNotification);
NOTICE(SGLyricsOffsetsDidChangeNotification);
NOTICE(SGLyricsWordTimingDidChangeNotification);
NOTICE(SGLyricsReadingsDidChangeNotification);
NOTICE(SGLyricsRomanisedDidChangeNotification);
NOTICE(SGKaraokeLookupReadyNotification);
NOTICE(SGLyricsDidReloadNotification);
NOTICE(UIApplicationDidEnterBackgroundNotification);
NOTICE(UIApplicationWillTerminateNotification);
NOTICE(SGWillRestartNotification);
NOTICE(UIApplicationWillEnterForegroundNotification);
NOTICE(UIApplicationDidBecomeActiveNotification);

@interface AVAudioSession : NSObject
+ (instancetype)sharedInstance;
- (float)outputVolume;
@end
@implementation AVAudioSession
+ (instancetype)sharedInstance {
    static AVAudioSession *session;
    if (!session) session = [self new];
    return session;
}
- (float)outputVolume { return 0.5; }
@end

#import "remote.inc"

@interface FixtureRemote : SGWebRemote
@end
@implementation FixtureRemote
- (void)start:(NSNotification *)note {}
- (void)viewersChanged:(BOOL)present {
    CHECK(dispatch_get_specific(&mainKey));
    CHECK(present == (self.feed == nil));
    transitions++;
    [super viewersChanged:present];
}
@end
static FixtureRemote *remote;

@implementation SGRemoteServer (HeartbeatCheck)
- (void)inspectHeartbeat:(BOOL)fire {
    SGRemoteRun *run = _run;
    __block NSUInteger count;
    __block BOOL armed;
    dispatch_sync(io, ^{
        count = run.streams.count;
        armed = run.timer && !dispatch_source_testcancel(run.timer);
        if (fire && armed) dispatch_source_set_timer(run.timer, DISPATCH_TIME_NOW, heartbeat, 0);
    });
    printf("%lu %d %lu %d %d %lu\n", (unsigned long)count, armed, (unsigned long)transitions,
           observer != nil, reader != nil, (unsigned long)requests);
}
@end

static void setup(NSString *path) {
    dispatch_queue_set_specific(dispatch_get_main_queue(), &mainKey, &mainKey, NULL);
    track = [SPTPlayerTrack new];
    [track setValuesForKeysWithDictionary:@{@"trackTitle":@"title\r\n\nevent: forged", @"URI":@"spotify:track:test",
        @"artistName":@"Test Artist", @"metadata":@{@"album_title":@"Test Album"}, @"UID":@"occurrence"}];
    state = [SPTPlayerState new];
    [state setValuesForKeysWithDictionary:@{@"track":track, @"duration":@121, @"isPlaying":@YES, @"playbackSpeed":@1.25}];
    line = [SGKaraokeLine new];
    SGKaraokeWord *word = [SGKaraokeWord new];
    word.start = line.start = 1100;
    word.end = line.end = 1800;
    word.text = line.givenText = @"word\n\ndata: forged";
    line.align = SGKaraokeAlignTrailing;
    line.words = @[word];
    line.translation = @"Translation";
    line.backing = [SGKaraokeLine new];
    line.backing.givenText = @"Backing";
    line.pronunciation = [SGKaraokeLine new];
    line.pronunciation.givenText = @"Reading";
    player = [Player new];
    remote = [FixtureRemote new];
    remote.server = [remote serverWithResources:[NSURL fileURLWithPath:path]];
}

static void boundaries(void) {
    for (NSString *private in @[@"10.0.0.4", @"172.16.0.2", @"172.31.255.1", @"192.168.1.1"]) {
        CHECK(SGRemoteInterface(@"en0", private) && SGRemotePeer(@"10.0.0.1", private));
        CHECK(!SGRemotePeer(@"127.0.0.1", private));
    }
    for (NSString *address in @[@"0.0.0.0", @"127.0.0.1", @"172.15.1.1", @"172.32.0.1", @"169.254.0.1", @"8.8.8.8", @"::1"]) {
        CHECK(!SGRemoteInterface(@"en1", address) && !SGRemotePeer(@"192.168.1.1", address));
    }
    for (NSString *name in @[@"pdp_ip0", @"utun1", @"ipsec0", @"ppp1", @"lo0"]) CHECK(!SGRemoteInterface(name, @"10.0.0.2"));
    CHECK(SGRemotePeer(@"127.0.0.1", @"127.0.0.1"));
    NSString *value = NSUUID.UUID.UUIDString;
    CHECK(SGRemoteEqual(value, value));
    CHECK(!SGRemoteEqual([value stringByAppendingString:[@"" stringByPaddingToLength:256 withString:@"x" startingAtIndex:0]], value));
    CHECK(!SGRemoteEqual([value substringFromIndex:1], value));
    for (NSString *url in @[@"javascript:alert(1)", @"https://i.scdn.co.invalid/image", @"file:///etc/hosts", @"http://i.scdn.co/image"])
        CHECK(!SGRemoteArtwork([NSURL URLWithString:url]).length);
}

static int sockets(void) {
    struct proc_fdinfo entries[1024];
    int size = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, entries, sizeof(entries));
    CHECK(size > 0 && size < sizeof(entries));
    int count = 0;
    for (size_t i = 0; i < size / sizeof(entries[0]); i++) if (entries[i].proc_fdtype == PROX_FDTYPE_SOCKET) count++;
    return count;
}

static void command(NSDictionary *input) {
    NSString *cmd = input[@"cmd"];
    SGRemoteServer *server = remote.server;
    if ([cmd isEqual:@"start"]) {
        [server start:[input[@"port"] intValue] passcode:input[@"code"] status:^(NSString *url, int error) {
            if (error) printf("error %d\n", error);
            else puts(url.UTF8String);
        }];
        return;
    }
    if ([cmd isEqual:@"stop"]) [server stop];
    if ([cmd isEqual:@"release"]) remote.server = nil;
    if ([cmd isEqual:@"viewers"]) { [server inspectHeartbeat:[input[@"fire"] boolValue]]; return; }
    if ([cmd isEqual:@"permanentReader"]) permanentReader = [input[@"value"] boolValue];
    if ([cmd isEqual:@"deleteImport"]) {
        CHECK(!reader && !permanentReader && !missing);
        importDeleted = YES;
    }
    if ([cmd isEqual:@"title"]) { [track setValue:@"updated" forKey:@"trackTitle"]; [server stateChanged]; }
    if ([cmd isEqual:@"lyrics"]) {
        line.translation = @"changed";
        [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:nil];
    }
    if ([cmd isEqual:@"last"]) { puts(lastCommand.UTF8String); return; }
    if ([cmd isEqual:@"sockets"]) { printf("%d\n", sockets()); return; }
    puts("ok");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        boundaries();
        setup(@(argv[1]));
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            char bytes[1024];
            while (fgets(bytes, sizeof(bytes), stdin)) @autoreleasepool {
                NSDictionary *input = [NSJSONSerialization JSONObjectWithData:[@(bytes) dataUsingEncoding:NSUTF8StringEncoding]
                    options:0 error:nil];
                dispatch_sync(dispatch_get_main_queue(), ^{ @autoreleasepool { command(input); } });
            }
            exit(0);
        });
    }
    dispatch_main();
}
