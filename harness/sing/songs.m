#include "build/settings/Sing.m"
#import "Shared/ModelDownload/SGModelStore.h"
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
id SGPlayerState(void) { return sg_state; }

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

static void keep(NSString *name, double to) {
    __block BOOL done = NO;
    SGSingCacheOpen(name, SGSingModelIdentity(SGSingModelURLs()), 1, ^(SGSingSong *song) {
        static uint8_t prints[kSGSingMostRecordFrames * kSGSingPrintBytes], masks[kSGSingMostRecordFrames * kSGSingMaskBands * 2];
        int segment = [song addSegmentAt:0], frames = (int)(to * kSGSingRate / kSGSingMaskHop);
        for (int at = 0; at < frames; at += kSGSingMostRecordFrames)
            [song addFrames:MIN(kSGSingMostRecordFrames, frames - at) from:at to:segment prints:prints masks:masks];
        [song flush];
        done = YES;
    });
    waitUntil(^BOOL { return done; });
}

static void standInModel(void) {
    NSURL *folder = [SGSingModels().folder URLByAppendingPathComponent:@"separator-light.mlmodelc"];
    NSDictionary *sizes = @{@"metadata.json": @2383, @"coremldata.bin": @484, @"analytics/coremldata.bin": @243, @"model.mil": @715945, @"weights/weight.bin": @30040968};
    for (NSString *name in sizes) {
        NSURL *file = [folder URLByAppendingPathComponent:name];
        [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        HARNESS_CHECK([NSData.data writeToURL:file atomically:YES]);
        HARNESS_CHECK(!truncate(file.fileSystemRepresentation, [sizes[name] longLongValue]));
    }
}

int main(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        standInModel();
        [defaults setObject:@(SGSingModelLight) forKey:SGKeySingModel];
        SGPrefsChanged();
        HARNESS_CHECK(SGSingModelCurrentState() == SGSingModelReady && SGSingModelIdentity(SGSingModelURLs()).length == 5 * 16);
        NSString *whole = @"spotify:track:whole", *other = @"spotify:track:other", *part = @"spotify:track:part", *fresh = @"spotify:track:new";
        keep(whole, 179);
        keep(other, 179);
        keep(part, 100);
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
        puts("PASS saved Karaoke: load demand, repeat, skip, model change, deletion and restart flush");
        fflush(stdout);
        _exit(0);
    }
}
