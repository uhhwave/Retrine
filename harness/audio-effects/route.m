// Checks the corrections remembered per output (AutoEq.m) on the Mac, through the real settings: what a route
// change to each kind of output does to the Graphic EQ, with AVAudioSession's part played by direct calls.
//
//     ./build.sh route && build/route-check
//
// Every line prints ok or FAIL; the exit status is the number of failures. The settings live in the check's
// own defaults domain, cleared before and after.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "AudioEffects.h"
#import "AudioEffectsApply.h"
#import "AudioEffectsPresets.h"
#import "Shared/Player/SpeedPitchSongs.h"
#import "Shared/Player/SpeedPitch.h"
#import "Reverb.inc"
@class UIMenuElement;
#import "TrackObserver.inc"

@interface RouteTrack : NSObject
@property (nonatomic, copy) NSString *URI, *trackTitle, *artistName;
@property (nonatomic, copy) NSDictionary *metadata;
@end
@implementation RouteTrack
@end
@interface RouteReport : NSObject
@property (nonatomic, strong) RouteTrack *track;
@end
@implementation RouteReport
@end

NSNotificationName const UIApplicationDidEnterBackgroundNotification = @"HarnessBackground";
static RouteReport *report;
static NSString *cachedGenre;
NSString *SGDJCachedGenre(NSString *uri) { return cachedGenre; }
NSString *SGURIString(id uri) { return uri; }
SPTPlayerState *SGPlayerState(void) { return (id)report; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
double SGPlayerSpeed(void) { return 1; }
float SGPlayerPitch(void) { return 0; }
BOOL SGPlayerPitchFollowsSpeed(void) { return YES; }
BOOL SGTrySetPlayerSpeed(double value) { return YES; }
BOOL SGTrySetPlayerPitch(float value) { return YES; }
BOOL SGAcceptManualPlayerPitch(float value) { return YES; }
BOOL SGSetPlayerPitchFollowsSpeed(BOOL value) { return YES; }

static int failures;
static NSString *suite;
static NSString *dieAfterWritingKey;
static BOOL tracingWrites, tracingFactory, sawApplyValues, sawManualLoader;
static int writes, balanceWrites, masterWrites;

static void writeKey(NSString *key) {
    if (!tracingWrites) return;
    writes++;
    balanceWrites += [key isEqual:SGKeyAudioOutputBalance];
    masterWrites += [key isEqual:SGKeyDSP];
}

@interface RouteDefaults : NSUserDefaults
@end
@implementation RouteDefaults
- (void)setObject:(id)value forKey:(NSString *)key {
    writeKey(key);
    [super setObject:value forKey:key];
    if ([key isEqual:dieAfterWritingKey]) {
        [self synchronize];
        fflush(stdout);
        _exit(failures);
    }
}
- (void)removeObjectForKey:(NSString *)key { writeKey(key); [super removeObjectForKey:key]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { writeKey(key); [super setBool:value forKey:key]; }
- (void)setDouble:(double)value forKey:(NSString *)key { writeKey(key); [super setDouble:value forKey:key]; }
@end

static void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what.UTF8String);
    failures += !ok;
}

// The engine is not here; what it is handed is counted by whether the output baseline was stored by then.
// A process told to die at the Nth apply made with a baseline stored dies there, as a kill half-way through
// handing a preset to the engine would: what is stored by then stays.
static BOOL countApplies, requireAutomatic;
static int appliesWithBaseline, appliesWithoutBaseline;
static int dieAtApply, appliesToDeath;
void SGDSPApply(NSString *effect) {
    if (requireAutomatic && !SGDSPFollowingPreset()) check(NO, @"automatic change cannot retry a quarantined effect");
    if (!countApplies) return;
    if (tracingFactory) {
        NSString *stack = [NSThread.callStackSymbols componentsJoinedByString:@"\n"];
        sawApplyValues |= [stack containsString:@" SGDSPApplyValues +"];
        sawManualLoader |= [stack containsString:@" SGDSPLoadBuiltInPreset +"];
    }
    if ([NSUserDefaults.standardUserDefaults objectForKey:SGKeyDSPOutputBaseline] ||
        [NSUserDefaults.standardUserDefaults objectForKey:SGKeyDSPTrackBaseline]) appliesWithBaseline++;
    else appliesWithoutBaseline++;
    if (dieAtApply && appliesWithBaseline && ++appliesToDeath == dieAtApply) {
        [NSUserDefaults.standardUserDefaults synchronize];
        fflush(stdout);
        _exit(failures);
    }
}

static void clearDefaults(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    for (NSString *key in store.dictionaryRepresentation) {
        if ([key hasPrefix:@"spotifyglass."]) [store removeObjectForKey:key];
    }
}

static NSString *const kAirPods = @"AA-BB-tacl", *const kSony = @"CC-DD-tacl", *const kSpeaker = @"Speaker";
static NSString *const kLine = @"GraphicEQ: 20 -1.0; 1000 0.0; 20000 2.0";
static NSString *const kSonyLine = @"GraphicEQ: 20 3.0; 1000 0.0; 20000 -2.0";

// What the Graphic EQ plays: the headphone's folder, or "" for nothing; "off" when its switch is off.
static NSString *playing(void) {
    if (!SGDSPSwitch(SGKeyDSPGraphicEq)) return @"off";
    return SGDSPString(SGKeyDSPGraphicEqHeadphone);
}

static NSString *const kPlain = @"PLAIN-speaker", *const kMappedA = @"MAP-A-tacl", *const kMappedB = @"MAP-B-tacl";

// A route change to the output with the applies counted: how many came before and after the baseline existed.
static void route(NSString *uid, NSString *name) {
    appliesWithBaseline = appliesWithoutBaseline = 0;
    countApplies = YES;
    SGAutoEqOutputChanged(uid, name);
    countApplies = NO;
}

static NSDictionary *baseline(void) {
    return [NSUserDefaults.standardUserDefaults objectForKey:SGKeyDSPOutputBaseline];
}

// The user's own taste before any mapped output: the tube at 4 dB, a post gain of 1, the effects on.
static void userValues(void) {
    SGDSPResetAll();
    SGDSPSetSwitch(SGKeyDSPTube, YES);
    SGDSPSetNumber(SGKeyDSPTubeDrive, 4);
    SGDSPSetNumber(SGKeyDSPPostGain, 1);
    SGDSPSetSwitch(SGKeyDSP, YES);
}

static BOOL userValuesBack(void) {
    return SGDSPSwitch(SGKeyDSPTube) && SGDSPNumber(SGKeyDSPTubeDrive) == 4 && SGDSPNumber(SGKeyDSPPostGain) == 1 && !SGDSPSwitch(SGKeyDSPBass);
}

static BOOL nightApplied(void) {
    return SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 6 && SGDSPNumber(SGKeyDSPPostGain) == -2 && !SGDSPSwitch(SGKeyDSPTube);
}

static void savePresets(void) {
    SGDSPSaveUserPresetValues(@"Night", @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @6, SGKeyDSPPostGain: @-2});
    SGDSPSaveUserPresetValues(@"Wide", @{SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @80});
}

// A launch killed while audio played through a mapped output, in two processes: the first enters it and exits
// with the baseline stored; the second starts with only what was stored and is told the speaker.
static int killedOnMapped(BOOL first) {
    if (first) {
        clearDefaults();
        savePresets();
        userValues();
        SGAutoEqOutputChanged(kMappedA, @"Mapped A");
        SGAutoEqSetOutputPreset(@"Night");
        check(nightApplied() && baseline(), @"first launch: the preset is on and the baseline stored");
        [NSUserDefaults.standardUserDefaults synchronize];
        return failures;
    }
    check(nightApplied() && baseline(), @"relaunch: what the killed launch left is there");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    check(userValuesBack() && !baseline(), @"relaunch on an output without a preset: the user's values are back, the baseline gone");
    check(SGDSPSwitch(SGKeyDSP), @"relaunch: the master switch is as it was");
    clearDefaults();
    [NSUserDefaults.standardUserDefaults synchronize];
    return failures;
}

static void useLegacyBaseline(void) {
    NSMutableDictionary *legacy = [baseline() mutableCopy];
    [legacy removeObjectForKey:@"preset"];
    [NSUserDefaults.standardUserDefaults setObject:legacy forKey:SGKeyDSPOutputBaseline];
}

// The user edits on a mapped output, the launch is killed, and the next one starts on the same output: the edits
// and the baseline stay, nothing is applied; leaving then keeps the edits, which differ from the digest.
static int editedOnMapped(BOOL first) {
    if (first) {
        clearDefaults();
        savePresets();
        userValues();
        SGAutoEqOutputChanged(kMappedA, @"Mapped A");
        SGAutoEqSetOutputPreset(@"Night");
        useLegacyBaseline();
        SGDSPSetNumber(SGKeyDSPPostGain, 5);
        check(SGDSPNumber(SGKeyDSPPostGain) == 5 && baseline(), @"first launch: an edit made on the mapped output");
        [NSUserDefaults.standardUserDefaults synchronize];
        return failures;
    }
    NSDictionary *stored = baseline();
    check(stored != nil, @"relaunch on the same output: the baseline is stored");
    route(kMappedA, @"Mapped A");
    check(SGDSPNumber(SGKeyDSPPostGain) == 5 && SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 6,
          @"relaunch on the same output: the edit is kept, the preset not applied over it");
    check(appliesWithBaseline + appliesWithoutBaseline == 0, @"relaunch on the same output: nothing handed to the engine");
    check([baseline() isEqualToDictionary:stored], @"relaunch on the same output: the baseline and its digest are kept");
    route(kPlain, @"Speaker");
    check(SGDSPNumber(SGKeyDSPPostGain) == 5 && SGDSPSwitch(SGKeyDSPBass) && !SGDSPSwitch(SGKeyDSPTube),
          @"leaving after the relaunch: the edited values are kept, since they differ from the digest");
    check(!baseline(), @"leaving after the relaunch: the baseline is dropped");
    clearDefaults();
    [NSUserDefaults.standardUserDefaults synchronize];
    return failures;
}

// A launch killed half-way through the move from mapped output A to mapped output B (the baseline written for B,
// the settings part-way to B's preset), then started again, in two processes each. `after`: 0 on the speaker,
// 1 on B again.
static NSString *const kHalfWay = @"half-way through the move to B";
static int killedBetweenMapped(BOOL first, int after) {
    if (first) {
        clearDefaults();
        savePresets();
        userValues();
        SGAutoEqOutputChanged(kMappedA, @"Mapped A");
        SGAutoEqSetOutputPreset(@"Night");
        SGAutoEqOutputChanged(kMappedB, @"Mapped B");
        SGAutoEqSetOutputPreset(@"Wide");
        SGAutoEqOutputChanged(kMappedA, @"Mapped A");
        check(nightApplied(), @"first launch: A's preset is on");
        dieAtApply = 13;   // after the reset's 12 and one of B's two values
        route(kMappedB, @"Mapped B");
        check(NO, @"the launch was not killed half-way");
        return failures;
    }
    check(baseline()[@"pending"] != nil, @"relaunch: the baseline says the apply was cut short");
    if (after == 0) {
        route(kPlain, @"Speaker");
        check(userValuesBack() && !baseline(), @"killed half-way A to B, relaunch on the speaker: the original values are back");
        check(SGDSPSwitch(SGKeyDSP), @"killed half-way, relaunch on the speaker: the master switch is as it was");
    } else {
        route(kMappedB, @"Mapped B");
        check(SGDSPSwitch(SGKeyDSPStereoWide) && SGDSPNumber(SGKeyDSPStereoWideLevel) == 80 && !SGDSPSwitch(SGKeyDSPBass),
              @"killed half-way A to B, relaunch on B: B's preset is applied whole");
        check(baseline() && !baseline()[@"pending"], @"killed half-way, relaunch on B: the apply is done, nothing pending");
        route(kPlain, @"Speaker");
        check(userValuesBack() && !baseline(), @"killed half-way, relaunch on B, then out: the original values are back");
    }
    clearDefaults();
    [NSUserDefaults.standardUserDefaults synchronize];
    return failures;
}

// A launch killed part-way through putting the user's values back on leaving a mapped output for the speaker,
// then started on the speaker.
static int killedWhileLeaving(BOOL first) {
    if (first) {
        clearDefaults();
        savePresets();
        userValues();
        SGAutoEqOutputChanged(kMappedA, @"Mapped A");
        SGAutoEqSetOutputPreset(@"Night");
        check(nightApplied(), @"first launch: the preset is on");
        dieAtApply = 13;   // after the reset's 12 and one of the user's values
        route(kPlain, @"Speaker");
        check(NO, @"the launch was not killed half-way through the restore");
        return failures;
    }
    check(baseline() != nil && !nightApplied() && !userValuesBack(), @"relaunch: a restore left half done, the baseline still there");
    route(kPlain, @"Speaker");
    check(userValuesBack() && !baseline(), @"killed half-way through the restore, relaunch on the speaker: the original values are back");
    check(SGDSPSwitch(SGKeyDSP), @"killed half-way through the restore: the master switch is as it was");
    clearDefaults();
    [NSUserDefaults.standardUserDefaults synchronize];
    return failures;
}

// Runs this tool again for one half of the relaunch check; its output is shown, its failures counted.
static void relaunchPhase(NSString *phase) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:NSProcessInfo.processInfo.arguments[0]];
    task.arguments = @[phase, suite];
    [task launchAndReturnError:nil];
    [task waitUntilExit];
    failures += task.terminationStatus;
    [NSUserDefaults.standardUserDefaults synchronize];
}

static void checkPresetPerOutput(void) {
    clearDefaults();
    savePresets();
    userValues();
    SGAutoEqOutputChanged(kPlain, @"Speaker");

    // A mapped output is made from the output playing: the preset is on at once, the baseline first.
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    check(!baseline(), @"an output without a preset stores no baseline");
    SGAutoEqSetOutputPreset(@"Night");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    check(userValuesBack() && !baseline(), @"choosing the preset on the playing output applies it and leaving restores");

    // Enter: preset applied, baseline (the user's values and the applied digest) stored before anything is applied.
    route(kMappedA, @"Mapped A");
    check(nightApplied(), @"enter a mapped output: the preset is applied");
    check(appliesWithBaseline > 0 && appliesWithoutBaseline == 0, @"enter: the baseline was stored before the first apply");
    NSDictionary *saved = baseline();
    check([saved[@"values"][SGKeyDSPTube] boolValue] && [saved[@"values"][SGKeyDSPTubeDrive] doubleValue] == 4
          && [saved[@"applied"] isEqualToString:SGDSPValuesDigest(SGDSPCurrentValues())],
          @"enter: the baseline holds the user's values and the digest of what was applied");
    check(SGDSPSwitch(SGKeyDSP), @"enter: the master switch untouched");

    // Leave unchanged: the user's values back, the baseline removed only after the restore.
    route(kPlain, @"Speaker");
    check(userValuesBack(), @"leave unchanged: the baseline's values are back");
    check(appliesWithBaseline > 0 && appliesWithoutBaseline == 0 && !baseline(), @"leave unchanged: the baseline cleared after the restore, not before");
    check(SGDSPSwitch(SGKeyDSP), @"leave: the master switch untouched");

    // Leave after the user changed something: their values stay, the baseline goes.
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    SGDSPSetNumber(SGKeyDSPPostGain, 5);
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    check(SGDSPNumber(SGKeyDSPPostGain) == 5 && SGDSPSwitch(SGKeyDSPBass) && !SGDSPSwitch(SGKeyDSPTube), @"leave after a change: the user's values are kept");
    check(!baseline(), @"leave after a change: the baseline is dropped");

    // Mapped to mapped: the new preset, the first baseline.
    userValues();
    SGAutoEqOutputChanged(kMappedB, @"Mapped B");
    SGAutoEqSetOutputPreset(@"Wide");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    check(userValuesBack(), @"B set up");
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    NSDictionary *first = baseline();
    SGAutoEqOutputChanged(kMappedB, @"Mapped B");
    check(SGDSPSwitch(SGKeyDSPStereoWide) && SGDSPNumber(SGKeyDSPStereoWideLevel) == 80 && !SGDSPSwitch(SGKeyDSPBass), @"mapped to mapped: the new preset is applied");
    check([baseline()[@"values"] isEqualToDictionary:first[@"values"]] && [baseline()[@"applied"] isEqualToString:SGDSPValuesDigest(SGDSPCurrentValues())],
          @"mapped to mapped: the first baseline kept, the digest the new preset's");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    check(userValuesBack() && !baseline(), @"mapped to mapped, then out: the original values are back");

    // A preset since deleted is None.
    SGDSPDeleteUserPreset(@"Night");
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    check(userValuesBack() && !baseline(), @"a deleted preset: nothing applied, no baseline");
    SGAutoEqOutputChanged(kPlain, @"Speaker");

    // Deleting the preset the playing output uses settles it as leaving does; other outputs have None.
    savePresets();
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    SGAutoEqSetOutputPreset(@"Night");
    check(nightApplied(), @"A plays Night");
    SGDSPDeleteUserPreset(@"Night");
    check(userValuesBack() && !baseline(), @"deleting the preset the playing output uses: the values are back, the baseline gone");
    check(!SGAutoEqOutputPreset(kMappedA), @"deleting the preset: the output has None");
    savePresets();
    SGAutoEqSetOutputPreset(@"Night");
    SGDSPSetNumber(SGKeyDSPPostGain, 5);
    SGDSPDeleteUserPreset(@"Night");
    check(SGDSPNumber(SGKeyDSPPostGain) == 5 && SGDSPSwitch(SGKeyDSPBass) && !baseline(),
          @"deleting the preset after a change: the user's values are kept, the baseline gone");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    userValues();
    savePresets();
    SGAutoEqOutputChanged(kMappedB, @"Mapped B");
    SGAutoEqSetOutputPreset(@"Night");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    SGDSPDeleteUserPreset(@"Night");
    check(!SGAutoEqOutputPreset(kMappedB), @"deleting the preset: another output that had it has None");
    savePresets();
    route(kMappedB, @"Mapped B");
    check(userValuesBack() && !baseline(), @"a preset made again under the deleted name is not B's");
    SGAutoEqOutputChanged(kPlain, @"Speaker");

    // A sparse preset and the user setting its defaults by hand are no change.
    SGDSPSaveUserPresetValues(@"Sparse", @{SGKeyDSPCrossfeed: @YES});
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    SGAutoEqSetOutputPreset(@"Sparse");
    SGDSPSetNumber(SGKeyDSPCrossfeedMode, 2);
    SGDSPSetSwitch(SGKeyDSPTube, NO);
    SGDSPSetNumber(SGKeyDSPPostGain, 0);
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    check(userValuesBack() && !baseline(), @"a default set by hand on a sparse preset's output: leaving restores the baseline");
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    SGAutoEqSetOutputPreset(nil);
    SGAutoEqOutputChanged(kPlain, @"Speaker");

    // The master switch off stays off, and None picked on the playing output puts the values back.
    savePresets();
    SGDSPSetSwitch(SGKeyDSP, NO);
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    SGAutoEqSetOutputPreset(@"Night");
    check(nightApplied() && !SGDSPSwitch(SGKeyDSP), @"effects off: the preset is applied and they stay off");
    SGAutoEqSetOutputPreset(nil);
    check(userValuesBack() && !baseline() && !SGDSPSwitch(SGKeyDSP), @"None chosen on the playing output: the values are back, the baseline gone");
    check(!SGAutoEqOutputPreset(kMappedA), @"None is stored as no preset");
    SGAutoEqOutputChanged(kPlain, @"Speaker");

    // The output's remembered correction goes over the preset's Graphic EQ, and is still the output's own.
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    SGAutoEqSetOutputPreset(@"Wide");
    SGAutoEqApplyText(@"crinacle/AirPods%20Pro", kLine);
    check([SGAutoEqRememberedOutputs().firstObject[@"preset"] isEqualToString:@"Wide"], @"a pick on the output keeps its preset");
    SGAutoEqOutputChanged(kPlain, @"Speaker");
    SGAutoEqOutputChanged(kMappedA, @"Mapped A");
    check(SGDSPSwitch(SGKeyDSPStereoWide) && [playing() isEqualToString:@"crinacle/AirPods%20Pro"], @"the preset with the output's correction over it");
    SGAutoEqOutputChanged(kPlain, @"Speaker");

    relaunchPhase(@"killed-on-mapped");
    relaunchPhase(@"relaunch");
    relaunchPhase(@"edited-on-mapped");
    relaunchPhase(@"relaunch-same");
    relaunchPhase(@"killed-between");
    relaunchPhase(@"after-killed-speaker");
    relaunchPhase(@"killed-between");
    relaunchPhase(@"after-killed-target");
    relaunchPhase(@"killed-leaving");
    relaunchPhase(@"after-killed-leaving");
}

static NSString *const collision = @"Bass boost";
static NSDictionary *bass(void) { return @{@"factory": @"bass_boost"}; }

static void checkFactorySwitch(BOOL departingCorrection, BOOL destinationCorrection) {
    clearDefaults();
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *a = @{@"name": @"A", @"preset": collision, @"path": departingCorrection ? @"route/A" : @"",
                        @"nodes": departingCorrection ? kSonyLine : @""};
    NSDictionary *b = @{@"name": @"B", @"preset": bass(), @"path": destinationCorrection ? @"route/B" : @"",
                        @"nodes": destinationCorrection ? kLine : @""};
    [store setObject:@{kMappedA: a, kMappedB: b} forKey:SGKeyDSPOutputs];
    SGDSPSaveUserPresetValues(collision, @{SGKeyDSPTube: @YES, SGKeyDSPPostGain: @-4, SGKeyDSPGraphicEq: @YES,
                                          SGKeyDSPGraphicEqNodes: @"GraphicEQ: 70 -6", SGKeyDSPGraphicEqHeadphone: @"preset/EQ"});
    SGDSPSetOutputBalance(kMappedA, -30);
    SGDSPSetOutputBalance(kMappedB, 60);
    SGDSPSetString(SGKeyDSPGraphicEqNodes, @"GraphicEQ: 70 4");
    SGDSPSetString(SGKeyDSPGraphicEqHeadphone, @"");
    SGDSPSetSwitch(SGKeyDSPGraphicEq, !destinationCorrection);
    SGDSPSetSwitch(SGKeyDSP, NO);
    SGDSPSetSwitch(SGKeyDSPReverb, YES);
    SGDSPSetNumber(SGKeyDSPPostGain, 3);
    NSDictionary *original = SGDSPCurrentValues();
    balanceWrites = masterWrites = 0;
    tracingWrites = YES;
    route(kMappedA, @"A");
    check(SGDSPSwitch(SGKeyDSPTube) && [playing() isEqual:departingCorrection ? @"route/A" : @"preset/EQ"], @"G1: competing user preset or departing correction is active");
    sawApplyValues = sawManualLoader = NO;
    tracingFactory = YES;
    route(kMappedB, @"B");
    tracingFactory = tracingWrites = NO;
    check(SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 8 && !SGDSPSwitch(SGKeyDSPTube)
          && !SGDSPSwitch(SGKeyDSPReverb) && SGDSPNumber(SGKeyDSPPostGain) == 0, @"G1: factory Bass boost resets unrelated effects");
    check(SGDSPSwitch(SGKeyDSPGraphicEq) && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:destinationCorrection ? kLine : @"GraphicEQ: 70 4"]
          && [SGDSPString(SGKeyDSPGraphicEqHeadphone) isEqual:destinationCorrection ? @"route/B" : @""], @"G1: complete Graphic EQ belongs to destination or user");
    check(sawApplyValues && !sawManualLoader && !SGDSPSwitch(SGKeyDSP) && !masterWrites && !balanceWrites
          && SGDSPNumber(SGKeyAudioOutputBalance) == 60, @"G1: values apply path, no manual load, master or balance writes");
    check([baseline()[@"applied"] isEqual:SGDSPValuesDigest(SGDSPCurrentValues())] && [baseline()[@"values"] isEqual:original],
          @"G2: factory digest matches effective DSP, original baseline retained");
    if (!destinationCorrection) {
        route(kPlain, @"Speaker");
        check(!baseline() && [SGDSPCurrentValues() isEqual:original], @"G2: unmapped speaker restores first settings and clears baseline");
    } else {
        SGDSPSetNumber(SGKeyDSPPostGain, 5);
        SGAutoEqSetOutputPreset(nil);
        check(!baseline() && SGDSPNumber(SGKeyDSPPostGain) == 5 && SGDSPSwitch(SGKeyDSPBass), @"G2: None keeps edited factory sound and clears baseline");
        route(kPlain, @"Speaker");
    }
}

static void silentPick(id selection) {
    writes = appliesWithBaseline = appliesWithoutBaseline = 0;
    countApplies = tracingWrites = YES;
    SGAutoEqSetOutputPreset(selection);
    countApplies = tracingWrites = NO;
    check(!writes && !appliesWithBaseline && !appliesWithoutBaseline, @"G2: equal pick makes zero defaults writes and DSP applies");
}

static void checkEqualPicks(void) {
    clearDefaults();
    route(kPlain, @"Speaker");
    silentPick(nil);
    check(!SGAutoEqOutputRemembered(kPlain), @"G2: None does not create a UID");
    SGDSPSaveUserPresetValues(collision, @{SGKeyDSPReverb: @YES});
    for (id selection in @[bass(), collision]) {
        SGAutoEqSetOutputPreset(selection);
        SGDSPSetNumber(SGKeyDSPPostGain, -7);
        silentPick(selection);
        check(SGDSPNumber(SGKeyDSPPostGain) == -7, @"G2: picking the same preset preserves the edit");
    }
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *unresolved = @{kMappedA: @{@"preset": @{@"factory": collision}}, kMappedB: @{@"preset": @"bass_boost"}};
    [store setObject:unresolved forKey:SGKeyDSPOutputs];
    writes = 0;
    tracingWrites = YES;
    check(!SGAutoEqOutputPreset(kMappedA) && !SGAutoEqOutputPreset(kMappedB) && !writes
          && [[store objectForKey:SGKeyDSPOutputs] isEqual:unresolved], @"G2: unknown identities resolve to None without crossing kinds or repairing storage");
    tracingWrites = NO;
}

static void checkCorrectionOwnership(BOOL bindSource) {
    clearDefaults();
    userValues();
    [NSUserDefaults.standardUserDefaults setObject:@{kMappedB: @{@"name": @"B", @"preset": bass()}} forKey:SGKeyDSPOutputs];
    route(kMappedA, @"A");
    SGAutoEqApplyText(@"Headphone/A", kLine);
    NSDictionary *original = SGDSPCurrentValues();
    if (bindSource) {
        SGDSPSaveUserPresetValues(@"Wide", @{SGKeyDSPStereoWide: @YES});
        SGAutoEqSetOutputPreset(@"Wide");
        check(SGDSPSwitch(SGKeyDSPStereoWide) && [playing() isEqual:@"Headphone/A"], @"G1: implicit remember uses A's correction over its user preset");
    }
    route(kMappedB, @"B");
    check(SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 8, @"factory destination is active");
    if (bindSource) {
        check([playing() isEqual:@"off"] && !SGDSPString(SGKeyDSPGraphicEqHeadphone).length
              && ![SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:kLine], @"G1: implicitly remembered A's correction does not follow it onto factory-bound B");
    } else {
        check([playing() isEqual:@"Headphone/A"] && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:kLine],
              @"G2: B preserves the correction picked without remembering A");
        SGAutoEqSetOutputPreset(nil);
        check(!baseline() && [SGDSPCurrentValues() isEqual:original], @"G2: untouched None restores the user's entire correction and effects");
        route(kPlain, @"Speaker");
        check([SGDSPCurrentValues() isEqual:original], @"G2: leaving B does not take off the restored user's correction");
    }
}

static void arriveAtRememberedNoneAfterEdit(BOOL upgraded) {
    route(kMappedB, @"B");
    check(!baseline() && SGDSPNumber(SGKeyDSPPostGain) == 5 && SGDSPSwitch(SGKeyDSPStereoWide) &&
          !SGDSPSwitch(SGKeyDSPGraphicEq) && !SGDSPString(SGKeyDSPGraphicEqHeadphone).length,
          upgraded ? @"G2: upgrade onto B keeps edited gain and removes A's correction despite the legacy empty owner"
                   : @"G2: B remembers None; edited gain survives but A's owned correction is removed");
}

static void checkEditedExitToRememberedNone(BOOL upgrade) {
    clearDefaults();
    userValues();
    SGDSPSaveUserPresetValues(@"Wide", @{SGKeyDSPStereoWide: @YES});
    NSDictionary *map = @{kMappedA: @{@"name": @"A", @"path": @"Headphone/A", @"nodes": kLine, @"preset": @"Wide"},
                          kMappedB: @{@"name": @"B", @"path": @"", @"nodes": @""}};
    [NSUserDefaults.standardUserDefaults setObject:map forKey:SGKeyDSPOutputs];
    route(kMappedA, @"A");
    check(SGDSPSwitch(SGKeyDSPStereoWide) && [playing() isEqual:@"Headphone/A"], @"G2: A plays its preset with its remembered correction");
    SGDSPSetNumber(SGKeyDSPPostGain, 5);
    if (upgrade) {
        useLegacyBaseline();
        [NSUserDefaults.standardUserDefaults setObject:@"" forKey:SGKeyDSPOutputFollowed];
        [NSUserDefaults.standardUserDefaults synchronize];
        relaunchPhase(@"upgraded-on-B");
    } else arriveAtRememberedNoneAfterEdit(NO);
}

static int factoryRestart(BOOL first, BOOL interrupted, BOOL legacy) {
    if (first) {
        clearDefaults();
        userValues();
        SGDSPSaveUserPresetValues(collision, @{SGKeyDSPReverb: @YES});
        route(kMappedA, @"A");
        SGAutoEqSetOutputPreset(collision);
        if (legacy) useLegacyBaseline();
        if (interrupted) dieAfterWritingKey = SGKeyDSPOutputs;
        SGAutoEqSetOutputPreset(bass());
        check(!interrupted, @"G3: reached completed apply only for edit case");
        SGDSPSetNumber(SGKeyDSPPostGain, 5);
        [NSUserDefaults.standardUserDefaults synchronize];
    } else {
        check([SGAutoEqOutputPreset(kMappedA) isEqual:bass()] && !baseline()[@"pending"], @"G3: same UID has persisted factory selection and no pending apply");
        if (interrupted) check(SGDSPSwitch(SGKeyDSPReverb) && !SGDSPSwitch(SGKeyDSPBass), @"G3: kill landed before new selection reached DSP");
        route(kMappedA, @"A");
        check(SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 8 && !SGDSPSwitch(SGKeyDSPReverb), @"G3: factory sound after relaunch");
        if (interrupted) {
            check(appliesWithBaseline > 0 && SGDSPNumber(SGKeyDSPPostGain) == 0, @"G3: interrupted same-title switch completed on relaunch");
            route(kPlain, @"Speaker");
            check(userValuesBack() && !baseline(), @"G3: first baseline restorable after completing interrupted switch");
        } else {
            check(!appliesWithBaseline && !appliesWithoutBaseline && SGDSPNumber(SGKeyDSPPostGain) == 5, @"G3: completed factory apply followed by edit stays silent on relaunch");
        }
    }
    return failures;
}

static int checkDeletionCollision(BOOL first) {
    NSDictionary *mine = @{SGKeyDSPReverb: @YES};
    if (first) {
        clearDefaults();
        userValues();
        SGDSPSaveUserPresetValues(collision, mine);
        SGDSPSaveUserPresetValues(@"Before presets", @{SGKeyDSPStereoWide: @YES});
        NSDictionary *map = @{kMappedA: @{@"preset": collision}, kMappedB: @{@"preset": collision},
                              kSony: @{@"preset": bass()}, kAirPods: @{@"preset": @"Before presets"}};
        [NSUserDefaults.standardUserDefaults setObject:map forKey:SGKeyDSPOutputs];
        route(kMappedA, @"A");
        check(SGDSPSwitch(SGKeyDSPReverb), @"G4: playing the user preset with a factory title");
        dieAfterWritingKey = SGKeyDSPUserPresets;
        SGDSPDeleteUserPreset(collision);
        check(NO, @"G4: did not terminate at catalog deletion");
        return failures;
    }
    check(!SGDSPUserPresetExists(collision) && userValuesBack() && !baseline(),
          @"G4: the active route is settled when catalog deletion becomes visible");
    SGDSPSaveUserPresetValues(collision, mine);
    for (NSString *uid in @[kMappedB, kMappedA]) {
        route(uid, @"Headphones");
        check(!SGAutoEqOutputPreset(uid) && userValuesBack() && !baseline(), @"G4: recreated user preset does not revive either binding");
    }
    route(kSony, @"Sony");
    check([SGAutoEqOutputPreset(kSony) isEqual:bass()] && SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 8, @"G4: colliding factory binding still plays");
    route(kAirPods, @"AirPods");
    check([SGAutoEqOutputPreset(kAirPods) isEqual:@"Before presets"] && SGDSPSwitch(SGKeyDSPStereoWide), @"G4: legacy Before presets still plays");
    return failures;
}

static NSString *const trackA = @"spotify:track:abcdefghijklmnopqrstuv";
static NSString *const trackB = @"spotify:track:1234567890123456789012";

static void playA(void) {
    SGDSPTrackChanged(trackA, @"First", @"Player", @{@"artist_genres": @[@"Soul", @" Jazz "]}, nil);
}

static void playB(void) {
    SGDSPTrackChanged(trackB, @"Second", @"Duo", nil, nil);
}

static void consecutiveTracks(void) {
    clearDefaults();
    userValues();
    savePresets();
    SGDSPSetTrackPreset(@{@"uri": trackA, @"title": @"First", @"artist": @"Player"}, bass());
    SGDSPSetTrackPreset(@{@"uri": trackB, @"title": @"Second", @"artist": @"Duo"}, @"Wide");
    NSString *trackC = @"spotify:track:abcdefghijklmnopqrstuC";
    for (int edit = 0; edit <= 1; edit++) {
        playA();
        if (edit) SGDSPSetNumber(SGKeyDSPPostGain, -5);
        playB();
        check(SGDSPSwitch(SGKeyDSPStereoWide) && SGDSPNumber(SGKeyDSPPostGain) == 0, @"second track overrides first");
        SGDSPTrackChanged(trackC, @"Third", nil, nil, nil);
        if (edit) check(SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPPostGain) == -5, @"manual edit on A returns after mapped B");
        else check(userValuesBack(), @"untouched A and B restore pre-A settings");
    }
}

static void unrememberedHeadphone(void) {
    clearDefaults();
    userValues();
    SGDSPSaveUserPresetValues(@"Plain", @{SGKeyDSPBass: @YES, SGKeyDSPGraphicEq: @NO, SGKeyDSPGraphicEqNodes: @""});
    SGAutoEqApplyText(@"Plain pick", kLine);
    SGDSPSetTrackPreset(@{@"uri": trackA, @"title": @"First", @"artist": @"Player"}, @"Plain");
    playA();
    check(!SGAutoEqOutputRemembered(SGAutoEqOutputUID()) && SGDSPSwitch(SGKeyDSP) && SGDSPSwitch(SGKeyDSPBass) &&
          [playing() isEqual:@"Plain pick"] && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:kLine],
          @"user preset without Graphic EQ retains an unremembered headphone correction");
    SGDSPSaveUserPresetValues(@"Empty", @{SGKeyDSPGraphicEq: @YES, SGKeyDSPGraphicEqNodes: @""});
    SGDSPSetGenrePreset(@"Jazz", @"Empty");
    SGDSPSetTrackPreset(SGDSPPlayingTrack(), nil);
    check([playing() isEqual:@"Plain pick"] && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:kLine],
          @"an empty genre preset curve keeps the active correction");
    playB();
    check(userValuesBack() && [playing() isEqual:@"Plain pick"] && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:kLine],
          @"unremembered correction remains after leaving the track");
}

static void keptReverb(void) {
    clearDefaults();
    userValues();
    SGPlayerSetReverb(22);
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *kept = @{trackA: @{@"speed": @1, @"pitch": @0, @"follows": @YES, @"reverb": @0, @"timestamp": @1}};
    [store setObject:kept forKey:SGKeySpeedPitchSongs];
    SGDSPSetTrackPreset(@{@"uri": trackA, @"title": @"First", @"artist": @"Player"}, @{@"factory": @"concert_hall"});
    SGSpeedPitchSongs *songs = [[SGSpeedPitchSongs alloc] initWithDefaults:store];
    SGDSPTrackObserver *observer = [SGDSPTrackObserver new];
    report = [RouteReport new];
    report.track = [RouteTrack new];
    report.track.URI = trackA;
    [songs playerStateDidReport:SGPlayerState()];
    [observer playerStateDidChange:SGPlayerState()];
    check(SGPlayerReverb() == 40 && SGDSPSwitch(SGKeyDSPStereoWide), @"Concert hall overrides kept zero reverb");
    report.track.URI = trackB;
    [songs playerStateDidReport:SGPlayerState()];
    [observer playerStateDidChange:SGPlayerState()];
    check([[store dictionaryForKey:SGKeySpeedPitchSongs] isEqual:kept], @"kept reverb record unchanged by automatic DSP");
    check(userValuesBack() && SGPlayerReverb() == 22 && !SGDSPSwitch(SGKeyDSPStereoWide) &&
          ![store objectForKey:SGKeyDSPTrackBaseline], @"leaving kept song restores reverb and the original DSP baseline");

    for (NSNumber *clear in @[@NO, @YES]) {
        [store setObject:kept forKey:SGKeySpeedPitchSongs];
        songs = [[SGSpeedPitchSongs alloc] initWithDefaults:store];
        report.track.URI = trackA;
        [songs playerStateDidReport:SGPlayerState()];
        [observer playerStateDidChange:SGPlayerState()];
        [songs setKept:NO];
        check(!songs.kept && SGPlayerReverb() == 40, @"turning off Keep leaves Concert hall audible");
        if (clear.boolValue) {
            SGDSPSetTrackPreset(SGDSPPlayingTrack(), nil);
            check(SGPlayerReverb() == 22 && userValuesBack(), @"clearing the preset after unkeep restores 22% on the same track");
        } else {
            report.track.URI = trackB;
            [songs playerStateDidReport:SGPlayerState()];
            [observer playerStateDidChange:SGPlayerState()];
            check(SGPlayerReverb() == 22 && userValuesBack(), @"advancing after unkeep restores 22% on the unmapped track");
        }
    }
}

static void lateGenre(void) {
    clearDefaults();
    userValues();
    SGDSPSetGenrePreset(@"rock", bass());
    SGDSPSetGenrePreset(@"jazz", @{@"factory": @"concert_hall"});
    SGDSPTrackObserver *observer = [SGDSPTrackObserver new];
    report = [RouteReport new];
    report.track = [RouteTrack new];
    report.track.URI = trackA;
    [observer playerStateDidChange:SGPlayerState()];
    __block int changes = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:SGDSPTrackPresetsChangedNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { changes++; }];
    report.track.metadata = @{@"genre": @"Rock"};
    [observer playerStateDidReport:SGPlayerState()];
    check(changes == 1 && SGDSPSwitch(SGKeyDSPBass), @"late genre on a same-URI report applies and refreshes UI");
    SGDSPSetNumber(SGKeyDSPPostGain, 5);
    [observer playerStateDidReport:SGPlayerState()];
    check(changes == 1 && SGDSPNumber(SGKeyDSPPostGain) == 5, @"position-only report leaves edits and UI unchanged");
    report.track.URI = trackB;
    report.track.metadata = nil;
    [observer playerStateDidChange:SGPlayerState()];
    cachedGenre = @"Jazz";
    [NSNotificationCenter.defaultCenter postNotificationName:SGDJCachedGenreDidChange object:trackB];
    check(changes == 3 && SGPlayerReverb() == 40, @"cached genre arrival reevaluates the playing track without a report");
    [NSNotificationCenter.defaultCenter removeObserver:token];
    cachedGenre = nil;
}

static int trackRestart(NSString *phase) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if ([phase isEqual:@"track-apply"] || [phase isEqual:@"track-edit"]) {
        clearDefaults();
        userValues();
        route(kMappedA, @"Headphones");
        playA();
        if ([phase isEqual:@"track-apply"]) {
            countApplies = YES;
            dieAtApply = 2;
        }
        SGDSPSetTrackPreset(SGDSPPlayingTrack(), bass());
        check(!dieAtApply, @"interrupted track apply should exit in the setter");
        SGDSPSetNumber(SGKeyDSPPostGain, 5);
        [store synchronize];
        return failures;
    }
    BOOL edited = [phase isEqual:@"track-retain"];
    check([[store dictionaryForKey:SGKeyDSPTrackBaseline][@"pending"] boolValue] == !edited,
          @"interrupted writes persist the track's pending marker, completed writes do not");
    route(kMappedA, @"Headphones");
    if ([phase isEqual:@"track-recover"]) {
        playB();
        check(userValuesBack() && ![store objectForKey:SGKeyDSPTrackBaseline], @"restore interrupted in the setter finishes at relaunch");
    } else {
        playA();
        check(SGDSPSwitch(SGKeyDSPBass) && SGDSPNumber(SGKeyDSPBassGain) == 8, @"same track completes an interrupted apply");
        if (edited) {
            check(SGDSPNumber(SGKeyDSPPostGain) == 5, @"same track at relaunch retains manual edits");
            playB();
            check(SGDSPNumber(SGKeyDSPPostGain) == 5 && ![store objectForKey:SGKeyDSPTrackBaseline],
                  @"unmapped track keeps manual edits instead of restoring");
        } else {
            countApplies = YES;
            dieAtApply = 2;
            playB();
            check(NO, @"interrupted track restore should exit in the setter");
        }
    }
    return failures;
}

static void trackPresets(void) {
    clearDefaults();
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    userValues();
    savePresets();
    route(kAirPods, @"AirPods");
    SGAutoEqApplyText(@"Pods", kLine);
    SGAutoEqRememberOutput(YES);
    SGAutoEqSetOutputPreset(@"Wide");
    SGDSPSetSwitch(SGKeyDSP, NO);
    requireAutomatic = YES;
    SGDSPSetGenrePreset(@"  JAZZ", @"Night");
    playA();
    check(nightApplied() && [playing() isEqual:@"Pods"], @"normalized artist genre beats output while keeping its correction");
    SGDSPSetTrackPreset(SGDSPPlayingTrack(), bass());
    check(SGDSPNumber(SGKeyDSPBassGain) == 8 && [playing() isEqual:@"Pods"], @"track beats genre and factory keeps headphones");
    SGDSPSetAutoSwitch(NO);
    check(SGDSPSwitch(SGKeyDSPStereoWide) && [playing() isEqual:@"Pods"], @"turning off restores the output");
    SGDSPSetAutoSwitch(YES);
    check(SGDSPSwitch(SGKeyDSPBass) && !SGDSPSwitch(SGKeyDSP), @"turning on evaluates now without enabling master");
    route(kSpeaker, @"Speaker");
    check(SGDSPSwitch(SGKeyDSPBass) && [playing() isEqual:@"off"] && !baseline(), @"moving to plain output under track removes only route effects");
    route(kAirPods, @"Pods");
    check(SGDSPSwitch(SGKeyDSPBass) && [playing() isEqual:@"Pods"], @"moving back reapplies correction under track");
    SGDSPTrackChanged(trackB, @"Second", @"Duo", nil, @{@"genre": @"Jazz"});
    check(nightApplied(), @"context genre follows track preset");
    playB();
    check(SGDSPSwitch(SGKeyDSPStereoWide) && [playing() isEqual:@"Pods"], @"unmapped track restores original lower layer");
    route(kSpeaker, @"Speaker");
    check(userValuesBack() && !baseline(), @"leaving output restores original user values");
    playA();
    SGDSPSetTrackPreset(SGDSPPlayingTrack(), @"Night");
    SGDSPSetGenrePreset(@"podcast", @"Night");
    playB();
    SGDSPSetTrackPreset(SGDSPPlayingTrack(), @"Night");
    SGDSPDeleteUserPreset(@"Night");
    check(![store dictionaryForKey:SGKeyDSPTrackPresets].count && ![store dictionaryForKey:SGKeyDSPGenrePresets].count &&
          userValuesBack(), @"deleting active user preset settles playback and detaches all tracks and genres");
    SGDSPSetGenrePreset(@"podcast", bass());
    SGDSPTrackChanged(@"spotify:episode:abcdefghijklmnopqrstuv", @"Show", nil, nil, nil);
    check(SGDSPSwitch(SGKeyDSPBass), @"episode matches podcast rule");
    SGDSPTrackChanged(nil, nil, nil, nil, nil);
    check(userValuesBack() && !SGDSPSwitch(SGKeyDSP), @"empty playback restores user values without enabling master");
    requireAutomatic = NO;
}

int main(int argc, char **argv) {
    suite = argc > 2 ? @(argv[2]) : [@"dev.retrine.route." stringByAppendingString:NSUUID.UUID.UUIDString];
    RouteDefaults *defaults = [[RouteDefaults alloc] initWithSuiteName:suite];
    method_setImplementation(class_getClassMethod(NSUserDefaults.class, @selector(standardUserDefaults)),
                             imp_implementationWithBlock(^NSUserDefaults *(id cls) { return defaults; }));
    if (argc > 1 && [@(argv[1]) hasPrefix:@"track-"]) return trackRestart(@(argv[1]));
    if (argc > 1 && !strcmp(argv[1], "correction-relaunch")) {
        SGAutoEqOutputChanged(kAirPods, @"AirPods");
        check(!SGDSPSwitch(SGKeyDSPGraphicEq) && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:kLine],
              @"a launch on the same output preserves the disabled correction");
        SGAutoEqTakeOff();
        check([playing() isEqual:@""] && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:@"GraphicEQ: 100 6.0"],
              @"None restores the curve under a disabled correction");
        return failures;
    }
    if (argc > 1 && !strcmp(argv[1], "upgraded-on-B")) {
        arriveAtRememberedNoneAfterEdit(YES);
        return failures;
    }
    if (argc > 1 && !strcmp(argv[1], "factory-kill")) return factoryRestart(YES, YES, NO);
    if (argc > 1 && !strcmp(argv[1], "legacy-factory-kill")) return factoryRestart(YES, YES, YES);
    if (argc > 1 && !strcmp(argv[1], "factory-recover")) return factoryRestart(NO, YES, NO);
    if (argc > 1 && !strcmp(argv[1], "factory-edit")) return factoryRestart(YES, NO, NO);
    if (argc > 1 && !strcmp(argv[1], "factory-retain")) return factoryRestart(NO, NO, NO);
    if (argc > 1 && !strcmp(argv[1], "delete-catalog")) return checkDeletionCollision(YES);
    if (argc > 1 && !strcmp(argv[1], "recreate-deleted")) return checkDeletionCollision(NO);
    if (argc > 1 && !strcmp(argv[1], "killed-on-mapped")) return killedOnMapped(YES);
    if (argc > 1 && !strcmp(argv[1], "relaunch")) return killedOnMapped(NO);
    if (argc > 1 && !strcmp(argv[1], "edited-on-mapped")) return editedOnMapped(YES);
    if (argc > 1 && !strcmp(argv[1], "relaunch-same")) return editedOnMapped(NO);
    if (argc > 1 && !strcmp(argv[1], "killed-between")) return killedBetweenMapped(YES, 0);
    if (argc > 1 && !strcmp(argv[1], "after-killed-speaker")) return killedBetweenMapped(NO, 0);
    if (argc > 1 && !strcmp(argv[1], "killed-leaving")) return killedWhileLeaving(YES);
    if (argc > 1 && !strcmp(argv[1], "after-killed-leaving")) return killedWhileLeaving(NO);
    if (argc > 1 && !strcmp(argv[1], "after-killed-target")) return killedBetweenMapped(NO, 1);
    @autoreleasepool {
        clearDefaults();

        // Launch on the speaker: nothing remembered, nothing changes.
        SGAutoEqOutputChanged(kSpeaker, @"Speaker");
        check([playing() isEqualToString:@"off"], @"launch on the speaker: the Graphic EQ stays off");

        // AirPods connect, the user picks a correction and turns Use for AirPods on.
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        SGAutoEqApplyText(@"crinacle/AirPods%20Pro", kLine);
        check(!SGAutoEqOutputRemembered(kAirPods), @"a pick alone remembers nothing");
        SGAutoEqRememberOutput(YES);
        check(SGAutoEqOutputRemembered(kAirPods), @"Use for AirPods Pro remembers it");
        check(SGDSPSwitch(SGKeyDSP), @"the pick turned Audio effects on");

        // Back to the speaker: the AirPods' correction goes off.
        SGAutoEqOutputChanged(kSpeaker, @"Speaker");
        check([playing() isEqualToString:@"off"], [NSString stringWithFormat:@"speaker: the AirPods' correction is off (%@)", playing()]);
        check([SGDSPString(SGKeyDSPGraphicEqHeadphone) isEqualToString:@""], @"speaker: no headphone named");

        // AirPods again: their correction comes back, nodes and all, with no download.
        SGDSPSetString(SGKeyDSPGraphicEqNodes, @"GraphicEQ: 20 0.0");
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        check([playing() isEqualToString:@"crinacle/AirPods%20Pro"], [NSString stringWithFormat:@"AirPods again: their correction is on (%@)", playing()]);
        check([SGDSPString(SGKeyDSPGraphicEqNodes) isEqualToString:kLine], @"AirPods again: their own curve");

        // The same output again (a category change, not a new route): nothing happens.
        SGDSPSetSwitch(SGKeyDSPGraphicEq, NO);
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        check([playing() isEqualToString:@"off"], @"the same output again changes nothing");
        SGDSPSetSwitch(SGKeyDSPGraphicEq, YES);

        // Another pair, remembered with its own correction, then the AirPods: each gets its own.
        SGAutoEqOutputChanged(kSony, @"WH-1000XM5");
        check([playing() isEqualToString:@"off"], @"a new pair with nothing remembered: the AirPods' correction goes off");
        SGAutoEqRememberOutput(YES);
        SGAutoEqApplyText(@"oratory1990/Sony%20WH-1000XM5", kSonyLine);
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        check([playing() isEqualToString:@"crinacle/AirPods%20Pro"], @"AirPods: theirs");
        SGAutoEqOutputChanged(kSony, @"WH-1000XM5");
        check([playing() isEqualToString:@"oratory1990/Sony%20WH-1000XM5"] && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqualToString:kSonyLine],
              @"Sony: its own pick, not the AirPods'");

        // None remembered for the Sony: a pick of None on it sticks.
        SGAutoEqTakeOff();
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        SGAutoEqOutputChanged(kSony, @"WH-1000XM5");
        check([playing() isEqualToString:@"off"], @"None picked for the Sony stays None for it");

        // A correction picked on the speaker, with nothing remembered there, is the user's: it stays everywhere.
        SGAutoEqForgetOutput(kSony);
        SGAutoEqOutputChanged(kSpeaker, @"Speaker");
        SGAutoEqApplyText(@"someone/Speaker%20Fix", kLine);
        SGAutoEqOutputChanged(kSony, @"WH-1000XM5");
        check([playing() isEqualToString:@"someone/Speaker%20Fix"], @"a pick made with nothing remembered is not taken off");

        // A curve of the user's own is never taken off by a route change.
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        SGDSPSetString(SGKeyDSPGraphicEqNodes, @"GraphicEQ: 100 6.0");
        SGDSPSetString(SGKeyDSPGraphicEqHeadphone, @"");
        SGAutoEqOutputChanged(kSpeaker, @"Speaker");
        check(SGDSPSwitch(SGKeyDSPGraphicEq) && [SGDSPString(SGKeyDSPGraphicEqNodes) isEqualToString:@"GraphicEQ: 100 6.0"],
              @"a hand-made curve stays on the speaker");

        // A route change never turns the effects on.
        SGDSPSetSwitch(SGKeyDSP, NO);
        SGAutoEqOutputChanged(kAirPods, @"AirPods Pro");
        check(!SGDSPSwitch(SGKeyDSP) && [playing() isEqualToString:@"crinacle/AirPods%20Pro"], @"AirPods with Audio effects off: correction set, effects left off");

        // Forgetting the AirPods: listed no more, and their correction stays until the next change.
        NSUInteger before = SGAutoEqRememberedOutputs().count;
        SGAutoEqRememberOutput(NO);
        check(!SGAutoEqOutputRemembered(kAirPods) && SGAutoEqRememberedOutputs().count == before - 1, @"Use for AirPods Pro off forgets them");
        check([playing() isEqualToString:@"crinacle/AirPods%20Pro"], @"forgetting leaves what plays");
        SGAutoEqOutputChanged(kSpeaker, @"Speaker");
        check([playing() isEqualToString:@"crinacle/AirPods%20Pro"], @"once forgotten, the speaker keeps it: it is a plain pick now");

        // A renamed output keeps its pick under its new name.
        SGAutoEqOutputChanged(kSony, @"WH-1000XM5");
        SGAutoEqRememberOutput(YES);
        SGAutoEqOutputChanged(kSpeaker, @"Speaker");
        SGAutoEqOutputChanged(kSony, @"Sony at work");
        check([SGAutoEqRememberedOutputs().firstObject[@"name"] isEqualToString:@"Sony at work"], @"a renamed output is listed by its new name");

        checkPresetPerOutput();
        checkFactorySwitch(NO, NO);
        checkFactorySwitch(YES, NO);
        checkFactorySwitch(YES, YES);
        checkEqualPicks();
        checkCorrectionOwnership(YES);
        checkCorrectionOwnership(NO);
        checkEditedExitToRememberedNone(NO);
        checkEditedExitToRememberedNone(YES);
        relaunchPhase(@"delete-catalog");
        relaunchPhase(@"recreate-deleted");
        relaunchPhase(@"factory-kill");
        relaunchPhase(@"factory-recover");
        relaunchPhase(@"legacy-factory-kill");
        relaunchPhase(@"factory-recover");
        relaunchPhase(@"factory-edit");
        relaunchPhase(@"factory-retain");
        __block NSNumber *appliedBalance;
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGOutputBalanceDidChange object:nil queue:nil
            usingBlock:^(NSNotification *note) { appliedBalance = note.object; }];
        SGDSPSetSwitch(SGKeyDSP, YES);
        SGAutoEqOutputChanged(@"balance-phone", @"Phone");
        SGDSPSetOutputBalance(@"balance-phone", -50);
        SGAutoEqOutputChanged(@"balance-car", @"Car");
        check([appliedBalance isEqual:@0], @"an unset output applies center");
        SGDSPSetOutputBalance(@"balance-car", 100);
        SGAutoEqOutputChanged(@"balance-phone", @"Phone");
        check([appliedBalance isEqual:@-50] && !SGAutoEqOutputRemembered(@"balance-phone"), @"the phone restores its left balance without remembering a correction");
        SGDSPResetAll();
        SGAutoEqOutputChanged(@"balance-car", @"Car");
        check([appliedBalance isEqual:@100] && !SGAutoEqOutputRemembered(@"balance-car"), @"the car restores its right balance after reset all effects");
        SGDSPSetSwitch(SGKeyDSP, NO);
        SGAutoEqOutputChanged(@"balance-phone", @"Phone");
        SGDSPSetOutputBalance(@"balance-phone", -75);
        check(appliedBalance == nil, @"editing another route with master off leaves balance bypassed");
        SGDSPSetSwitch(SGKeyDSP, YES);
        check([appliedBalance isEqual:@-75], @"re-enabling uses the current output's edit from while off");
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        clearDefaults();
        [defaults setObject:@{kSony: @"wrong", kAirPods: @{@"name": @1, @"path": @[], @"nodes": @2}} forKey:SGKeyDSPOutputs];
        route(kSony, @"Sony");
        route(kAirPods, @"AirPods");
        check(!SGAutoEqOutputRemembered(kSony) && SGAutoEqRememberedOutputs().count == 1 && [playing() isEqual:@"off"],
              @"bad output entries cannot supply a correction");
        SGAutoEqApplyText(@"test/AirPods", kLine);
        route(kSpeaker, @"Speaker");
        SGDSPSetString(SGKeyDSPGraphicEqNodes, @"GraphicEQ: 100 6.0");
        SGDSPSetSwitch(SGKeyDSPGraphicEq, YES);
        route(kAirPods, @"AirPods");
        SGDSPSetSwitch(SGKeyDSPGraphicEq, NO);
        [defaults synchronize];
        relaunchPhase(@"correction-relaunch");
        trackPresets();
        consecutiveTracks();
        unrememberedHeadphone();
        keptReverb();
        lateGenre();
        relaunchPhase(@"track-apply");
        relaunchPhase(@"track-restore");
        relaunchPhase(@"track-recover");
        relaunchPhase(@"track-edit");
        relaunchPhase(@"track-retain");
        clearDefaults();
        [defaults removePersistentDomainForName:suite];
        printf("%d failed\n", failures);
    }
    return failures;
}
