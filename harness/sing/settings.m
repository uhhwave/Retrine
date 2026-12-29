// The stage's settings, checked on the Mac with Sing.x itself (settings.sh builds it for Mac Catalyst; no window, no
// sound, no model): what a user of Spatial voice finds after the update, when the engine is wanted, and when nothing
// on the stage changes the song, so the voice model may rest.
//     THEOS=$HOME/theos ./settings.sh
// sim/main.m, its main renamed, gives the player and the rest of Spotify that Sing.x asks for.
#include "build/settings/Sing.m"

static int sg_wrong;
#define SAY(ok, ...) do { BOOL good = (ok); if (!good) sg_wrong++; printf("%s %s\n", good ? "  ok  " : "FAILED", [NSString stringWithFormat:__VA_ARGS__].UTF8String); } while (0)

static void start(NSDictionary *stored) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in defaults.dictionaryRepresentation.allKeys)
        if ([key hasPrefix:@"spotifyglass.sing"] || [key hasPrefix:@"retrine.sing.stage."]) [defaults removeObjectForKey:key];
    for (NSString *key in stored) [defaults setObject:stored[key] forKey:key];
    SGPrefsChanged();
    takeOverSpatialVoice();
}

static void checkStageMix(void) {
    SGSingEngine *engine = SGSingEngineCreate();
    SGSingStage *stage = SGSingEngineStage(engine);
    SGToggleStageSolo(SGStageBass);
    SGSetStageGain(SGStageDrums, .3f);
    applyStage(engine);
    SAY(!stageActs() && !SGSingStageActs(stage), @"hidden stem mix does not change Voice-only");
    SGSetStageGain(SGStageBand, 1.5f);
    applyStage(engine);
    SAY(stageActs() && needsInstruments() && !canRest() && SGSingChangesSound() &&
        SGSingStageMixLevel(stage, SGStageOther) == 1.5f, @"standalone Band level wakes AI and uses Other");
    SGSetStageGain(SGStageBand, 1);
    SGToggleStageMute(SGStageBand);
    applyStage(engine);
    SAY(stageActs() && needsInstruments() && !canRest() && SGSingStageMixLevel(stage, SGStageOther) == 0, @"Band mute alone needs separation");
    SGToggleStageSolo(SGStageBand);
    applyStage(engine);
    SAY(!SGStageMuted(SGStageBand) && SGStageSoloed(SGStageBand) && stageActs() && needsInstruments() && !canRest() &&
        SGSingStageMixLevel(stage, SGStageVoice) == 0 && SGSingStageMixLevel(stage, SGStageOther) == 1, @"Band solo clears its mute");
    SGToggleStageMute(SGStageBand);
    SAY(!SGStageSoloed(SGStageBand) && SGStageMuted(SGStageBand), @"mute clears same-part solo");
    SGSetEnabled(SGKeyStageBands, YES);
    applyStage(engine);
    SAY(SGSingStageBands(stage) && SGSingChangesSound() && SGSingStageMixLevel(stage, SGStageBass) == 1 &&
        SGSingStageMixLevel(stage, SGStageVoice) == 0, @"bands restore the visible bass solo");
    SGToggleStageSolo(SGStageDrums);
    applyStage(engine);
    SAY(SGSingStageMixLevel(stage, SGStageDrums) == .3f && SGSingStageMixLevel(stage, SGStageBass) == 1 &&
        levelNow() == 1 && instrumentNow(SGKeySingDrums) == 1, @"two solos with independent Stage levels, no Karaoke leakage");
    SGSetEnabled(SGKeyStage, NO);
    applyStage(engine);
    SAY(!SGSingStageActs(stage) && !stageActs(), @"Stage off delivers neutral targets");
    SGSetEnabled(SGKeyStage, YES);
    SGSetEnabled(SGKeyStageBands, NO);
    SGStageResetAll();
    applyStage(engine);
    SAY(!stageActs() && !SGSingStageActs(stage) && !SGStageMuted(SGStageBand) && !SGStageSoloed(SGStageBass) &&
        SGStageGainOf(SGStageDrums) == 1, @"reset clears visible and hidden mix state");
    SGSetInt(SGKeySingModel, SGSingModelCombined);
    for (SGStagePlace part = SGStageDrums; part <= SGStageBass; ++part) {
        SGSetStageGain(part, .5f);
        SGToggleStageSolo(part);
        sg_bandWhole = YES;
        applyStage(engine);
        SAY(needsInstruments() && !SGSingStageActs(stage) && SGSingStageMixLevel(stage, SGStageVoice) == 1 &&
            SGSingStageMixLevel(stage, SGStageOther) == 1, @"Combined: waiting for solo %d keeps vocals and backing audible", part);
        sg_bandWhole = NO;
        applyStage(engine);
        SAY(SGSingStageMixLevel(stage, part) == .5f && SGSingStageMixLevel(stage, SGStageVoice) == 0 &&
            SGSingStageMixLevel(stage, SGStageOther) == 0, @"Combined: solo %d and its gain resume with instruments", part);
        SGToggleStageMute(part);
        sg_bandWhole = YES;
        applyStage(engine);
        SAY(!SGSingStageActs(stage), @"Combined: unavailable part %d sends neither mute nor gain", part);
        sg_bandWhole = NO;
        SGStageResetAll();
    }
    SGSetInt(SGKeySingModel, SGSingModelFull);
    SGSingEngineDestroy(engine);
}

static void checkPresets(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    SGApplyStageSeat(SGStageSeatFrontRow);
    SGSetStageSpot(SGStageBand, (SGStageSpot){-27, 4});
    SGSetStageSpread(SGStageBass, 1.5);
    SGSetStageGain(SGStageVoice, 1.25);
    SGSaveStagePreset(2, @"  Desk ");
    SGStageResetAll();
    SAY(SGStageActivePreset() == -1 && SGStageHasPreset(2) && [SGStagePresetName(2) isEqual:@"Desk"], @"reset retains named saved slots");
    SGApplyStagePreset(2);
    SAY(SGStageSeatNow() == SGStageSeatCustom && SGStageActivePreset() == 2 &&
        SGStageSpotOf(SGStageBand).degrees == -27 && SGStageSpotOf(SGStageBand).meters == 4 &&
        SGStageSpreadOf(SGStageBass) == 1.5f && SGStageGainOf(SGStageVoice) == 1.25f &&
        SGStageNumber(SGKeyStageWidth) == 120 && SGStageNumber(SGKeyStageRoom) == 35 &&
        SGStageNumber(SGKeyStageReverb) == 25 && SGStageVenueNow() == SGStageVenueClub, @"saved layout restores all fields");
    SGSetStageGain(SGStageVoice, 8);
    SAY(SGStageActivePreset() == -1 && SGStageGainOf(SGStageVoice) == 2, @"manual gain invalidates the slot and clamps");
    SGApplyStagePreset(2);
    SGApplyStageSeat(SGStageSeatCenter);
    SAY(SGStageActivePreset() == -1 && SGStageSeatNow() == SGStageSeatCenter, @"built-in seat replaces active slot");
    SGApplyStagePreset(2);
    SGDeleteStagePreset(2);
    SAY(!SGStageHasPreset(2) && SGStageActivePreset() == -1 && SGStageGainOf(SGStageVoice) == 1.25f, @"delete leaves current sound intact");
    SGSaveStagePreset(0, nil);
    SGStageResetAll();
    NSString *key = @"retrine.sing.stage.preset.0";
    NSMutableDictionary *layout = [[defaults dictionaryForKey:key] mutableCopy];
    for (id bad in @[@"loud", @(NAN), @3, @YES]) {
        layout[@"retrine.sing.stage.voice.gain"] = bad;
        [defaults setObject:layout forKey:key];
        SGApplyStagePreset(0);
        SAY(!SGStageHasPreset(0) && SGStageActivePreset() == -1 && SGStageVenueNow() == SGStageVenueOff &&
            SGStageGainOf(SGStageVoice) == 1, @"corrupt slot (%@) never partially applied", bad);
    }
    [defaults setObject:@(INFINITY) forKey:@"retrine.sing.stage.voice.gain"];
    SAY(SGStageGainOf(SGStageVoice) == 1, @"nonfinite stored gain is neutral");
    SGStageResetAll();
}

static BOOL sounds(double meters, double room, double width, SGStageVenue venue, BOOL head) {
    return fabs(SGStageSpotOf(SGStageVoice).meters - meters) < 0.001 && SGStageNumber(SGKeyStageRoom) == room && SGStageNumber(SGKeyStageWidth) == width
           && SGStageVenueNow() == venue && SGHidden(SGKeyStageHead) == head;
}

int main(void) {
    @autoreleasepool {
        start(@{});
        SAY(!SGStageOn() && !SGSingRuns(), @"a new user: Stage is off and the engine not wanted");
        SAY(sounds(1, 50, 100, SGStageVenueOff, NO), @"and has nothing set");
        SGSetEnabled(SGKeyStage, YES);
        SAY(SGSingRuns() && !stageActs() && onlyTheVocals(), @"switched on, the engine is wanted, nothing changes the song and the model may rest");
        SAY(!SGSingMenuOffered(), @"with no voice model the player's menu has no Karaoke");

        start(@{SGKeyStage: @YES, SGKeySing: @YES});
        SAY(SGStageOn() && sounds(1.5, 25, 110, SGStageVenueVoice, YES), @"Spatial voice on with Karaoke, nothing else stored: on, with the sound it had by default");
        start(@{SGKeyStage: @YES, SGKeySing: @YES, SGKeyStageVoiceDistance: @4, SGKeyStageRoom: @80, SGKeyStageWidth: @60, SGKeyStageFront: @20});
        SAY(sounds(4, 80, 60, SGStageVenueVoice, YES) && SGStageNumber(SGKeyStageFront) == 20, @"with a sound of the user's own: kept");
        SGSetEnabled(SGKeyStageHead, NO);
        SGSetInt(SGKeyStageVenue, SGStageVenueOff);
        takeOverSpatialVoice();
        SAY(sounds(4, 80, 60, SGStageVenueOff, NO), @"the next launch changes nothing of what the user chose since");
        start(@{SGKeyStage: @YES});
        SAY(!SGStageOn() && !SGSingRuns() && sounds(1.5, 25, 110, SGStageVenueVoice, YES), @"on without Karaoke, where it was not heard: off, its sound kept");
        start(@{SGKeyStageRoom: @80});
        SAY(sounds(1, 80, 100, SGStageVenueOff, NO), @"Spatial voice off: nothing taken over");

        start(@{SGKeyStage: @YES, SGKeyStageVenue: @(SGStageVenueOff), SGKeySingModel: @(SGSingModelFull), SGKeySingDrums: @0, SGKeySingLevel: @0});
        SAY(levelNow() == 1 && instrumentNow(SGKeySingDrums) == 1, @"with Karaoke off, its levels are not heard");
        checkStageMix();
        checkPresets();
        SGStageSpot aside = {40, 3};
        SGSetStageSpot(SGStageDrums, aside);
        SAY(!stageActs(), @"the drums moved with a model that cannot tell them apart: nothing to do");
        SGSetStageSpot(SGStageBand, aside);
        SAY(stageActs(), @"the band moved: something to do");
        [NSUserDefaults.standardUserDefaults setObject:@(SGSingModelStems) forKey:SGKeySingModel];
        SGPrefsChanged();
        SGSetStageSpot(SGStageDrums, SGStageHome(SGStageDrums));
        SAY(!stageActs(), @"the band moved, with the Instruments model, whose drums are home: nothing to do");
        SGSetStageSpot(SGStageDrums, aside);
        SAY(stageActs() && SGStageSpotOf(SGStageDrums).degrees == 40 && SGStageSpotOf(SGStageDrums).meters == 3, @"the drums moved: something to do");
        SGStageResetSpots();
        SAY(!stageActs(), @"every part put back: nothing to do");
        SGSetInt(SGKeyStageVenue, SGStageVenueHall);
        SAY(stageActs(), @"a venue: something to do");
        [NSUserDefaults.standardUserDefaults setObject:@0 forKey:SGKeyStageRoom];
        SAY(!stageActs(), @"a venue at Room 0: nothing to do");
        for (id odd in @[@"text", @(NAN), @99, @-3]) {
            [NSUserDefaults.standardUserDefaults setObject:odd forKey:SGKeyStageVoiceDistance];
            float meters = SGStageSpotOf(SGStageVoice).meters;
            SAY(meters >= SGStageNearest && meters <= SGStageFarthest, @"a stored distance of %@ is read as %.1f m", odd, meters);
        }
        start(@{});
        puts(sg_wrong ? "FAILED" : "all passed");
        // Without the harness's and Sing.x's own atexit work.
        fflush(stdout);
        _exit(sg_wrong != 0);
    }
}
