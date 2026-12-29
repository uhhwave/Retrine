#include <sys/stat.h>
#import "Shared/Sing/SGSingEngine.h"
// What the engine was told last: the parts kept of the first song, and the rest's level.
static int sg_toldParts, sg_toldNone;   // `sg_toldNone`: how often it was of none
static float sg_toldOther = 1;
static void tellSongs(SGSingEngine *engine, const SGSingPlace *songs, int count) {
    sg_toldParts = count ? songs[0].song.stems : 0;
    if (!sg_toldParts) sg_toldNone++;
    SGSingEngineSetSongs(engine, songs, count);
}
static void tellInstruments(SGSingEngine *engine, float drums, float bass, float guitar, float piano, float other) {
    sg_toldOther = other;
    SGSingEngineSetSixStems(engine, drums, bass, guitar, piano, other);
}
#define SGSingEngineSetSongs tellSongs
#define SGSingEngineSetSixStems tellInstruments
#include "build/settings/Sing.m"
#import "Shared/ModelDownload/SGModelStore.h"
#import "bands.h"
#import "../harness-fail.h"
@interface SPTPlayerTrack ()
@property (nonatomic, copy) id URI;
@end
@implementation SPTPlayerTrack
@synthesize URI;
@dynamic artistURI, artistName, trackTitle, metadata, provider, UID;
@end

@interface SongOptions : NSObject
@property (nonatomic) BOOL repeatingTrack, repeatingContext;
@end
@implementation SongOptions
@end

@interface SongState : NSObject
@property (nonatomic, strong) NSArray *future;
@property (nonatomic, strong) SongOptions *options;
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic) double position, duration, playbackSpeed;
@property (nonatomic, strong) NSDate *timestamp;
@property (nonatomic) BOOL isPaused, isPlaying, isLoading;
@end
@implementation SongState
- (double)positionAsOfTimestamp { return self.position; }
@end

static SongState *sg_state;
SPTPlayerState *SGPlayerState(void) { return (id)sg_state; }

// The lyrics of the song named here: sung to 58 s and from 77 s on, by one singer.
@implementation SGKaraokeLine
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
static NSString *sg_lyricsOf;
static NSInteger sg_lyricsOffset;
static SGKaraokeLine *line(NSInteger start, NSInteger end) {
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.start = start, line.end = end, line.timing = SGKaraokeTimingLine;
    return line;
}
NSString *SGKaraokePlayingTrack(void) { return [sg_state.track.URI substringFromIndex:@"spotify:track:".length]; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) {
    static NSArray<SGKaraokeLine *> *lines;
    if (!lines) lines = @[line(150, 57750), line(77150, 170000)];
    return [trackID isEqualToString:sg_lyricsOf] ? lines : nil;
}
BOOL SGKaraokeRuns(void) { return YES; }
NSInteger SGKaraokePositionMs(void) { return (NSInteger)(sg_state.positionAsOfTimestamp * 1000); }
NSInteger SGLyricsTrackOffsetMs(NSString *trackID) { return sg_lyricsOffset; }
SGKaraokeTiming SGKaraokeLinesTiming(NSArray<SGKaraokeLine *> *lines) { return SGKaraokeTimingLine; }

static SPTPlayerTrack *trackNamed(NSString *name) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    track.URI = name;
    return track;
}

static void plays(NSString *name, double at, NSString *next) {
    sg_state = [SongState new];
    sg_state.track = trackNamed(name);
    sg_state.future = next ? @[trackNamed(next)] : @[];
    sg_state.options = [SongOptions new];
    sg_state.duration = 180;
    sg_state.isPaused = YES;
    sg_state.playbackSpeed = 1;
    sg_state.position = at;
    sg_state.timestamp = NSDate.date;
}

static void waitUntil(BOOL (^done)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done() && deadline.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
    HARNESS_CHECK(done());
}

static BOOL needs(void) {
    updateSongs();
    waitUntil(^BOOL { return !sg_opening.count; });
    updateSongs();
    return modelNeeded();
}

static void turn(double seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

static void keepOf(NSArray<NSURL *> *urls, int stems, NSString *name, double from, double to) {
    __block BOOL done = NO;
    SGSingCacheOpen(name, SGSingModelIdentity(urls), stems, nil, ^(SGSingSong *song) {
        static uint8_t prints[kSGSingMostRecordFrames * kSGSingPrintBytes], masks[kSGSingMostRecordFrames * kSGSingMaskBands * 2 * kSGSingMostStems];
        int segment = [song addSegmentAt:from], frames = (int)((to - from) * kSGSingRate / kSGSingMaskHop);
        for (int at = 0; at < frames; at += kSGSingMostRecordFrames)
            [song addFrames:MIN(kSGSingMostRecordFrames, frames - at) from:at to:segment prints:prints masks:masks];
        [song flush];
        done = YES;
    });
    waitUntil(^BOOL { return done; });
    SGSingCacheWait();
}

static void keep(NSString *name, double from, double to) {
    keepOf(SGSingModelURLs(), 1, name, from, to);
}

// The models' files, empty but of their sizes.
static void standInFiles(NSString *folderName, NSDictionary<NSString *, NSNumber *> *sizes) {
    NSURL *folder = [SGSingModels().folder URLByAppendingPathComponent:folderName];
    for (NSString *name in sizes) {
        NSURL *file = [folder URLByAppendingPathComponent:name];
        [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        HARNESS_CHECK([NSData.data writeToURL:file atomically:YES]);
        HARNESS_CHECK(!truncate(file.fileSystemRepresentation, [sizes[name] longLongValue]));
    }
}

#pragma mark - Combined

// The Karaoke page on screen for that long: its card reads the lines thirty times a second.
static void pageShows(double seconds) {
    CFAbsoluteTime until = CFAbsoluteTimeGetCurrent() + seconds;
    float vocals[8], rest[8];
    while (CFAbsoluteTimeGetCurrent() < until) {
        SGSingReadLevels(vocals, rest, 8);
        turn(0.03);
    }
}

static BOOL becomes(double seconds, BOOL (^is)(void)) {
    CFAbsoluteTime until = CFAbsoluteTimeGetCurrent() + seconds;
    while (!is() && CFAbsoluteTimeGetCurrent() < until) turn(0.02);
    return is();
}

static int stemsNow(void) { return SGSingLoaderSeparator().stems; }

// What the engine is told of, once the song's file is open.
static int toldStems(void) {
    becomes(1, ^{ return (BOOL)(sg_toldParts > 0); });
    return sg_toldParts;
}

static OSStatus hiss(void *context, UInt32 frames, float *left, float *right, UInt32 *sounding) {
    for (UInt32 i = 0; i < frames; i++) left[i] = right[i] = (float)(0.2 * (drand48() - 0.5));
    if (sounding) *sounding = frames;
    return noErr;
}

static void combined(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    standInFiles(@"separator-ane.mlmodelc", @{@"metadata.json": @2333, @"coremldata.bin": @388, @"analytics/coremldata.bin": @243, @"model.mil": @1346642, @"weights/weight.bin": @209077208});
    standInFiles(@"separator-stems.mlmodelc", @{@"metadata.json": @2482, @"coremldata.bin": @493, @"analytics/coremldata.bin": @243, @"model.mil": @541661, @"weights/weight.bin": @21359424});
    standInModels(0.2);
    SGSingLoaderPurge(nil);
    becomes(5, ^{ return (BOOL)(SGSingLoaderOutstanding() == 0); });
    atomic_store(&sg_stemsLoads, 0);
    SGSingLoaderSetChanged(^{ loaderChanged(); });
    SGSingLoaderSetForeground(YES);
    SGSingLoaderKeepSeconds = 2.5;
    [defaults setObject:@(SGSingModelCombined) forKey:SGKeySingModel];
    SGPrefsChanged();
    NSArray<NSURL *> *both = SGSingModelURLs(), *alone = firstOf(both);
    HARNESS_CHECK(both.count == 2 && SGSingModelIdentity(both).length > SGSingModelIdentity(alone).length);
    keepOf(alone, 1, @"spotify:track:sung", 0, 179);
    keepOf(both, 3, @"spotify:track:mixed", 0, 179);

    plays(@"spotify:track:fresh", 10, nil);
    apply();
    HARNESS_CHECK(becomes(5, ^{ return (BOOL)(stemsNow() == 1); }) && !becomes(1, ^{ return (BOOL)(atomic_load(&sg_stemsLoads) > 0); }));
    HARNESS_CHECK([separatorNow().identity isEqualToString:SGSingModelIdentity(alone)] && toldStems() == 1 && [sg_songs[@"spotify:track:fresh"].model isEqualToString:separatorNow().identity]);
    SGSingSeparator *voice = separatorNow();
    pageShows(1.5);
    HARNESS_CHECK(stemsNow() == 3 && toldStems() == 3 && [separatorNow().identity isEqualToString:SGSingModelIdentity(both)] && [sg_fulls[@"spotify:track:fresh"].model isEqualToString:separatorNow().identity]);
    int loads = atomic_load(&sg_stemsLoads);
    HARNESS_CHECK(becomes(3, ^{ return (BOOL)(stemsNow() == 1); }) && separatorNow() == voice && toldStems() == 1);
    pageShows(0.3);
    HARNESS_CHECK(stemsNow() == 3 && atomic_load(&sg_stemsLoads) == loads);
    becomes(3, ^{ return (BOOL)(stemsNow() == 1); });
    SGSetSingInstrument(SGKeySingDrums, 0.5);
    BOOL (^apart)(void) = ^{ return (BOOL)(stemsNow() == 3); };
    BOOL in = becomes(0.5, apart) && SGSingLoaderPartsFastState() == SGSingFastReady;
    HARNESS_CHECK(in && atomic_load(&sg_stemsLoads) == loads && !becomes(2.5, ^{ return (BOOL)(stemsNow() == 1); }));
    SGSetSingInstrument(SGKeySingDrums, 1);
    HARNESS_CHECK(stemsNow() == 1);
    HARNESS_CHECK(becomes(4, ^{ return (BOOL)(SGSingLoaderPartsFastState() == SGSingFastNone); }) && SGSingLoaderSeparator() == voice);
    [defaults setDouble:0.3 forKey:SGKeySingBass];
    HARNESS_CHECK(becomes(4, ^{ return (BOOL)(stemsNow() == 3); }));
    [defaults removeObjectForKey:SGKeySingBass];
    HARNESS_CHECK(becomes(2, ^{ return (BOOL)(stemsNow() == 1); }));

    SGSetStageOn(YES);
    HARNESS_CHECK(stemsNow() == 1);
    SGStageShown(YES);
    HARNESS_CHECK(becomes(4, ^{ return (BOOL)(stemsNow() == 3); }));
    SGStageShown(NO);
    HARNESS_CHECK(stemsNow() == 1);
    SGSetStageSpot(SGStageBass, (SGStageSpot){40, 3});
    HARNESS_CHECK(becomes(0.5, apart));
    SGStageResetSpots();
    HARNESS_CHECK(stemsNow() == 1);
    SGSetStageOn(NO);

    // The iPhone locked with the page open.
    pageShows(1.5);
    sg_active = NO;
    SGSingLoaderSetForeground(NO);
    HARNESS_CHECK(stemsNow() == 3 && becomes(3, ^{ return (BOOL)(stemsNow() == 1); }));
    sg_active = YES;
    SGSingLoaderSetForeground(YES);

    // Songs kept.
    plays(@"spotify:track:sung", 20, nil);
    HARNESS_CHECK(!needs());
    sg_linesReadAt = CFAbsoluteTimeGetCurrent();
    apply();
    HARNESS_CHECK(needs() && becomes(4, ^{ pageShows(0.1); return (BOOL)(stemsNow() == 3); }) && toldStems() == 3);
    HARNESS_CHECK(sg_fulls[@"spotify:track:sung"].savedSeconds == 0 && sg_songs[@"spotify:track:sung"].savedSeconds > 170);
    becomes(3, ^{ return (BOOL)!sg_apart; });
    HARNESS_CHECK(!needs() && toldStems() == 1);
    // Sung with the page open, and the page gone: its vocals count for the voice model alone.
    plays(@"spotify:track:both", 20, nil);
    pageShows(0.5);
    SGSingSong *song = sg_fulls[@"spotify:track:both"];
    static uint8_t prints[kSGSingMostRecordFrames * kSGSingPrintBytes], masks[kSGSingMostRecordFrames * kSGSingMaskBands * 2 * kSGSingMostStems];
    int stretch = [song addSegmentAt:0];
    for (int at = 0; at < 60 * 43; at += kSGSingMostRecordFrames) [song addFrames:kSGSingMostRecordFrames from:at to:stretch prints:prints masks:masks];
    song = nil;
    becomes(3, ^{ return (BOOL)!sg_apart; });
    HARNESS_CHECK(becomes(1, ^{ return (BOOL)(sg_songs[@"spotify:track:both"].savedSeconds > 55); }) && !sg_fulls.count);
    plays(@"spotify:track:mixed", 20, nil);
    HARNESS_CHECK(!needs() && sg_songs[@"spotify:track:mixed"].savedSeconds > 170);
    SGSingLoaderPurge(@"the harness");
    sg_linesReadAt = CFAbsoluteTimeGetCurrent();
    apply();
    pageShows(0.4);
    HARNESS_CHECK(!modelNeeded() && toldStems() == 3 && !SGSingLoaderSeparator());
    sg_toldNone = 0;
    becomes(3, ^{ return (BOOL)!sg_apart; });
    turn(0.3);
    HARNESS_CHECK(!sg_apart && !sg_toldNone && sg_toldParts == 1 && !sg_fulls.count);
    plays(@"spotify:track:sung", 20, nil);
    needs();
    SGSingLoaderSetForeground(NO);
    sg_linesReadAt = CFAbsoluteTimeGetCurrent();
    apply();
    pageShows(0.4);
    HARNESS_CHECK(modelNeeded() && toldStems() == 1);
    SGSingLoaderSetForeground(YES);
    becomes(3, ^{ return (BOOL)!sg_apart; });

    // What the page says, with the sound running.
    plays(@"spotify:track:fresh", 10, nil);
    sg_state.isPaused = NO;
    sg_state.isPlaying = YES;
    SGSingLoaderPurge(@"the harness");
    apply();
    becomes(5, ^{ return (BOOL)(stemsNow() == 1); });
    SGSingEngine *engine = atomic_load(&sg_engine);
    SGSingEngineSetPlaybackPaused(engine, false);
    __block atomic_bool running = true;
    dispatch_semaphore_t ended = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        float left[1024], right[1024];
        while (atomic_load(&running)) {
            SGSingEngineRender(engine, 1024, left, right, hiss, NULL);
            atomic_store(&sg_rendered, true);
            usleep(1024 * 1000000 / 44100);
        }
        dispatch_semaphore_signal(ended);
    });
    becomes(8, ^{ return (BOOL)(SGSingEngineReadStats(engine).ready > 2); });
    NSString *before = textOf(SGSingStateSinging);
    CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    while (CFAbsoluteTimeGetCurrent() - began < 4) {
        pageShows(0.05);
        NSString *text = textOf(SGSingStateSinging);
        if (![text isEqualToString:words.lastObject]) [words addObject:text];
        if (!partsLate()) break;
    }
    HARNESS_CHECK([before hasPrefix:@"On, "] && words.count >= 2 && [words[0] isEqualToString:@"Loading the voice model"] && [words.lastObject hasPrefix:@"On, "]);
    // The rest at 0 while the voice model is alone: the drums and the bass are in what it would take.
    becomes(3, ^{ return (BOOL)!sg_apart; });
    SGSingLoaderPurge(@"the harness");
    SGSingEngineFlush(engine);
    apply();
    becomes(8, ^{ return (BOOL)(stemsNow() == 1 && SGSingEngineReadStats(engine).ready > 2); });
    SGSetSingInstrument(SGKeySingOther, 0);
    float early = sg_toldOther;
    BOOL late = partsLate() || stemsNow() == 1;
    HARNESS_CHECK(late && early == 1 && becomes(5, ^{ return (BOOL)(sg_toldOther == 0); }) && !partsLate() && stemsNow() == 3);
    SGSetSingInstrument(SGKeySingOther, 1);
    sg_stemsFail = true;
    becomes(3, ^{ return (BOOL)!sg_apart; });
    SGSingLoaderPurge(@"the harness");
    apply();
    becomes(3, ^{ return (BOOL)(stemsNow() == 1); });
    BOOL told = becomes(4, ^{ pageShows(0.05); return (BOOL)(SGSingLoaderPartsError() && partsLate()); });
    HARNESS_CHECK(told && [detailOf(SGSingStateSinging, NO) containsString:@"The vocals work without it"]);
    sg_stemsFail = false;
    atomic_store(&running, false);
    dispatch_semaphore_wait(ended, DISPATCH_TIME_FOREVER);
}

int main(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSString *key in defaults.dictionaryRepresentation.allKeys)
            if ([key hasPrefix:@"spotifyglass.sing"] || [key hasPrefix:@"retrine.sing"] || [key hasPrefix:@"spotifyglass.stage"]) [defaults removeObjectForKey:key];
        SGPrefsChanged();
        standInFiles(@"separator-light.mlmodelc", @{@"metadata.json": @2383, @"coremldata.bin": @484, @"analytics/coremldata.bin": @243, @"model.mil": @715945, @"weights/weight.bin": @30040968});
        [defaults setObject:@(SGSingModelLight) forKey:SGKeySingModel];
        SGPrefsChanged();
        HARNESS_CHECK(SGSingModelCurrentState() == SGSingModelReady && SGSingModelIdentity(SGSingModelURLs()).length == 5 * 16);
        NSString *whole = @"spotify:track:whole", *other = @"spotify:track:other", *part = @"spotify:track:part", *fresh = @"spotify:track:new";
        keep(whole, 0, 179);
        keep(other, 0, 179);
        keep(part, 0, 100);
        atomic_store(&sg_engine, SGSingEngineCreate());
        SGSetEnabled(SGKeySing, YES);
        sg_active = YES;

        plays(whole, 10, nil);
        updateSongs();
        HARNESS_CHECK(!modelNeeded() && !needs());
        plays(part, 10, nil);
        HARNESS_CHECK(!needs());
        plays(part, 80, nil);
        HARNESS_CHECK(needs());
        plays(part, 120, nil);
        HARNESS_CHECK(needs());
        plays(fresh, 0, nil);
        HARNESS_CHECK(needs());
        plays(whole, 100, fresh);
        HARNESS_CHECK(!needs());
        plays(whole, 130, fresh);
        HARNESS_CHECK(!needs());
        plays(whole, 160, fresh);
        HARNESS_CHECK(needs());
        plays(whole, 130, fresh);
        HARNESS_CHECK(needs());
        plays(whole, 160, other);
        HARNESS_CHECK(!needs());
        plays(whole, 20, fresh);
        needs();
        sg_leaving = YES;
        HARNESS_CHECK(modelNeeded());
        plays(whole, 20, nil);
        HARNESS_CHECK(!needs());
        sg_leaving = NO;

        plays(whole, 170, other);
        needs();
        unsigned was = sg_playing.serial, next = sg_following.serial;
        plays(other, 0, fresh);
        needs();
        HARNESS_CHECK(sg_playing.serial == next && sg_before.serial == was && [sg_before.track isEqualToString:whole]);
        plays(other, 60, fresh);
        needs();
        HARNESS_CHECK(sg_playing.serial != next && !sg_before.track);
        was = sg_playing.serial;
        plays(other, 60.8, fresh);
        needs();
        HARNESS_CHECK(sg_playing.serial == was);
        plays(whole, 170, nil);
        sg_state.options.repeatingTrack = YES;
        needs();
        was = sg_playing.serial;
        next = sg_following.serial;
        plays(whole, 0, nil);
        sg_state.options.repeatingTrack = YES;
        HARNESS_CHECK(!needs() && sg_playing.serial == next && sg_before.serial == was && sg_songs.count == 1);

        // Kept but for 60.5 to 75 s, about where the model rests between the lines: from 60 to 76 s (SingParts.m).
        keep(@"spotify:track:rested", 0, 60.5);
        keep(@"spotify:track:rested", 75, 179);
        BOOL (^wanted)(void) = ^BOOL {
            updateSongs();
            updatePart();
            return needs();
        };
        SGSetEnabled(SGKeySingBreaks, YES);
        plays(@"spotify:track:rested", 50, nil);
        HARNESS_CHECK(wanted());
        sg_lyricsOf = @"rested";
        HARNESS_CHECK(!wanted());
        SGSetEnabled(SGKeySingBreaks, NO);
        HARNESS_CHECK(wanted());
        SGSetEnabled(SGKeySingBreaks, YES);
        HARNESS_CHECK(!wanted());
        sg_linesReadAt = CFAbsoluteTimeGetCurrent();
        HARNESS_CHECK(wanted());
        sg_linesReadAt = 0;
        HARNESS_CHECK(!wanted());
        SGSetEnabled(SGKeyStage, YES);
        HARNESS_CHECK(wanted());
        SGSetEnabled(SGKeyStage, NO);
        sg_lyricsOffset = -1500;
        HARNESS_CHECK(wanted());
        sg_lyricsOffset = 1500;
        HARNESS_CHECK(wanted());
        sg_lyricsOffset = 300;
        HARNESS_CHECK(!wanted());
        sg_lyricsOffset = 0;
        SGSetEnabled(SGKeySingBreaks, NO);
        sg_lyricsOf = nil;
        plays(@"spotify:track:whole", 20, nil);
        needs();
        SGSingCommandBegin(NULL, whole, 0, CFAbsoluteTimeGetCurrent());
        plays(part, 150, nil);
        updateSongs();
        HARNESS_CHECK(!modelNeeded() && [sg_playing.track isEqualToString:whole]);
        SGSingCommandFinish(SGSingCommandRead());
        HARNESS_CHECK(needs());
        plays(whole, 20, nil);
        needs();
        [defaults setObject:@(SGSingModelFull) forKey:SGKeySingModel];
        SGPrefsChanged();
        updateSongs();
        HARNESS_CHECK(!sg_songsModel && !sg_songs.count && modelNeeded());
        [defaults setObject:@(SGSingModelLight) forKey:SGKeySingModel];
        SGPrefsChanged();
        HARNESS_CHECK(!needs());
        was = sg_playing.serial;
        SGSingForgetSongs();
        HARNESS_CHECK(sg_playing.serial != was && [sg_playing.track isEqualToString:whole]);
        HARNESS_CHECK(needs() && !SGSingCacheSummary());
        SGSingSong *current = sg_songs[whole];
        uint8_t print[kSGSingPrintBytes] = {0}, mask[kSGSingMaskBands * 2 * kSGSingMostStems] = {0};
        [current addFrames:1 from:0 to:[current addSegmentAt:0] prints:print masks:mask];
        SGRestartPrepareExit();
        HARNESS_CHECK(SGSingCacheSummary().length);
        // Manifest persistence, metadata, reconciliation, single-entry delete, Save/Use toggles, storage limit.
        SGSingForgetSongs();
        SGSingCacheWait();
        HARNESS_CHECK(SGSingCacheEntries().count == 0);
        __block BOOL openedMeta = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:meta1", @"Song One", @"Artist A", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, nil, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[kSGSingMostRecordFrames * kSGSingPrintBytes], m[kSGSingMostRecordFrames * kSGSingMaskBands * 2];
            int seg = [song addSegmentAt:0];
            [song addFrames:64 from:0 to:seg prints:p masks:m];
            [song flush];
            openedMeta = YES;
        });
        waitUntil(^BOOL { return openedMeta; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *entries = SGSingCacheEntries();
        HARNESS_CHECK(entries.count == 1 && [entries[0].title isEqualToString:@"Song One"] && [entries[0].artist isEqualToString:@"Artist A"] && entries[0].bytes > 0);
        NSString *firstFile = entries[0].filename;
        // Single-entry delete removes only that entry.
        __block BOOL deletedOne = NO;
        SGSingForgetSong(firstFile, ^{ deletedOne = YES; });
        waitUntil(^BOOL { return deletedOne; });
        HARNESS_CHECK(SGSingCacheEntries().count == 0);

        // Save/Use toggles.
        keep(whole, 0, 179);
        SGSingCacheWait();
        SGSetEnabled(SGKeySingMasksUse, NO);
        SGSingMasksSettingsChanged();
        plays(whole, 10, nil);
        HARNESS_CHECK(needs());
        SGSetEnabled(SGKeySingMasksUse, YES);
        SGSetEnabled(SGKeySingMasksSave, NO);
        SGSingMasksSettingsChanged();
        plays(whole, 10, nil);
        HARNESS_CHECK(!needs());
        SGSetEnabled(SGKeySingMasksSave, YES);
        SGSingMasksSettingsChanged();

        // 6-stem Mute/Solo/Reset & Stage Spread/Seat presets.
        SGSetSingStemMuted(SGSingStemGuitar, YES);
        HARNESS_CHECK(SGSingStemMuted(SGSingStemGuitar));
        SGSetSingSoloStem(SGSingStemPiano);
        HARNESS_CHECK(SGSingSoloStem() == SGSingStemPiano);
        SGSingResetMixer();
        HARNESS_CHECK(!SGSingStemMuted(SGSingStemGuitar) && SGSingSoloStem() == -1 && fabsf(SGSingLevel() - 1.0f) < 0.001f);

        SGSetStageSpread(SGStageVoice, 1.5f);
        HARNESS_CHECK(fabsf(SGStageSpreadOf(SGStageVoice) - 1.5f) < 0.001f && SGStageSeatNow() == SGStageSeatCustom);
        SGApplyStageSeat(SGStageSeatFrontRow);
        HARNESS_CHECK(SGStageSeatNow() == SGStageSeatFrontRow && SGStageVenueNow() == SGStageVenueClub);
        SGStageResetAll();
        HARNESS_CHECK(SGStageSeatNow() == SGStageSeatCustom && SGStageVenueNow() == SGStageVenueOff && fabsf(SGStageSpreadOf(SGStageVoice) - 1.0f) < 0.001f);

        // B4: Atomic replacement write (failed replacement preserves prior file & manifest; successful updates both).
        NSURL *atomicDir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        SGSingCacheUse(atomicDir, 500LL * 1000 * 1000);
        __block BOOL wroteOrig = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic1", @"Original Title", @"Artist 1", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, nil, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[64 * kSGSingPrintBytes], m[64 * kSGSingMaskBands * 2];
            memset(p, 0x11, sizeof p);
            memset(m, 0x22, sizeof m);
            [song addFrames:64 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            wroteOrig = YES;
        });
        waitUntil(^BOOL { return wroteOrig; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *origEntries = SGSingCacheEntries();
        HARNESS_CHECK(origEntries.count == 1 && [origEntries[0].title isEqualToString:@"Original Title"] && origEntries[0].bytes > 0);
        long long origBytes = origEntries[0].bytes;
        // Make cache dir read-only so sibling temp file creation fails; prior .sing & manifest must survive intact.
        HARNESS_CHECK(chmod(atomicDir.fileSystemRepresentation, 0500) == 0);
        __block SGSingSong *replaceSong = nil;
        __block BOOL triedReplace = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic1", @"Failed Replace", @"Artist 1", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, nil, NO, YES, ^(SGSingSong *song) {
            static uint8_t p[16 * kSGSingPrintBytes], m[16 * kSGSingMaskBands * 2];
            replaceSong = song;
            [song addFrames:16 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            triedReplace = YES;
        });
        waitUntil(^BOOL { return triedReplace; });
        SGSingCacheWait();
        // Second flush on the same SGSingSong while still read-only must ALSO fail atomically without appending.
        {
            static uint8_t p2[8 * kSGSingPrintBytes], m2[8 * kSGSingMaskBands * 2];
            [replaceSong addFrames:8 from:16 to:0 prints:p2 masks:m2];
            [replaceSong flush];
        }
        SGSingCacheWait();
        HARNESS_CHECK(chmod(atomicDir.fileSystemRepresentation, 0700) == 0);
        SGSingCacheUse(atomicDir, 500LL * 1000 * 1000);
        NSArray<SGSingMaskManifestEntry *> *afterFail = SGSingCacheEntries();
        HARNESS_CHECK(afterFail.count == 1 && [afterFail[0].title isEqualToString:@"Original Title"] && afterFail[0].bytes == origBytes);
        // Once writable again, a subsequent flush on the SAME SGSingSong must still atomically replace (not append).
        {
            static uint8_t p3[8 * kSGSingPrintBytes], m3[8 * kSGSingMaskBands * 2];
            [replaceSong addFrames:8 from:24 to:0 prints:p3 masks:m3];
            [replaceSong flush];
        }
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *afterSameSong = SGSingCacheEntries();
        HARNESS_CHECK(afterSameSong.count == 1 && [afterSameSong[0].title isEqualToString:@"Failed Replace"]
                      && afterSameSong[0].bytes > 0 && afterSameSong[0].bytes < origBytes);
        replaceSong = nil;
        // Now succeed replacement on a fresh open when writable.
        __block BOOL okReplace = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic1", @"Updated Title", @"Artist 1", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, nil, NO, YES, ^(SGSingSong *song) {
            static uint8_t p[32 * kSGSingPrintBytes], m[32 * kSGSingMaskBands * 2];
            [song addFrames:32 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            okReplace = YES;
        });
        waitUntil(^BOOL { return okReplace; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *afterOk = SGSingCacheEntries();
        HARNESS_CHECK(afterOk.count == 1 && [afterOk[0].title isEqualToString:@"Updated Title"] && afterOk[0].bytes > 0);

        // B5: Corrupt manifest.json ("bytes": null, mismatched embedded "filename") reconciles safely and deletes only true disk key.
        __block BOOL wroteSecond = NO;
        SGSingCacheOpenWithMetadata(@"spotify:track:atomic2", @"Second Track", @"Artist 2", SGSingModelIdentity(SGSingModelURLs()), @"Light", 1, nil, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[32 * kSGSingPrintBytes], m[32 * kSGSingMaskBands * 2];
            [song addFrames:32 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            wroteSecond = YES;
        });
        waitUntil(^BOOL { return wroteSecond; });
        SGSingCacheWait();
        NSArray<SGSingMaskManifestEntry *> *both = SGSingCacheEntries();
        HARNESS_CHECK(both.count == 2);
        NSString *fileA = both[0].filename, *fileB = both[1].filename;
        NSDictionary *corrupt = @{
            @"version": @1,
            @"entries": @{
                fileA: @{@"filename": fileB, @"bytes": NSNull.null, @"stems": @"bad", @"savedSeconds": NSNull.null, @"title": @123},
                fileB: @{@"filename": fileB, @"bytes": @(both[1].bytes), @"title": @"Second Track"},
            },
        };
        NSData *corruptJSON = [NSJSONSerialization dataWithJSONObject:corrupt options:0 error:nil];
        HARNESS_CHECK([corruptJSON writeToURL:[atomicDir URLByAppendingPathComponent:@"manifest.json"] atomically:YES]);
        SGSingCacheUse(atomicDir, 500LL * 1000 * 1000);
        NSArray<SGSingMaskManifestEntry *> *reconciled = SGSingCacheEntries();
        HARNESS_CHECK(reconciled.count == 2);
        SGSingMaskManifestEntry *entryA = nil, *entryB = nil;
        for (SGSingMaskManifestEntry *e in reconciled) {
            if ([e.filename isEqualToString:fileA]) entryA = e;
            if ([e.filename isEqualToString:fileB]) entryB = e;
        }
        HARNESS_CHECK(entryA && entryB && entryA.bytes > 0 && entryA.stems >= 1 && entryA.title == nil);
        __block BOOL deletedA = NO;
        SGSingForgetSong(entryA.filename, ^{ deletedA = YES; });
        waitUntil(^BOOL { return deletedA; });
        NSArray<SGSingMaskManifestEntry *> *remaining = SGSingCacheEntries();
        HARNESS_CHECK(remaining.count == 1 && [remaining[0].filename isEqualToString:fileB]);
        [NSFileManager.defaultManager removeItemAtURL:atomicDir error:nil];

        SGSingCacheUse(nil, 500LL * 1000 * 1000);
        SGSetSingLevel(kDefaultLevel);
        combined();
        puts("PASS saved Karaoke: load demand, repeat, skip, model change, deletion, restart flush, manifest, toggles, mixer mute/solo, stage spread/seat, atomic replace, corrupt manifest and Combined");
        fflush(stdout);
        _exit(0);
    }
}
