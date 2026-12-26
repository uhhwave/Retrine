#import "SGSingModelPicker.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/ModelDownload/SGModelPicker.h"
#import "Sing.h"
#import <Metal/Metal.h>

static NSString *chip(void) {
    static NSString *name;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *gpu = MTLCreateSystemDefaultDevice().name;
        if (!gpu.length) return;
        NSRange match = [gpu rangeOfString:@"[AM][0-9]+[A-Z]?( (Pro|Max|Ultra))?(?= GPU)" options:NSRegularExpressionSearch];
        if (match.location != NSNotFound) name = [gpu substringWithRange:match];
    });
    return name;
}

static BOOL untestedChip(void) {
    return [chip() hasPrefix:@"A"] && [chip() substringFromIndex:1].integerValue < 14;
}

@interface SGSingModelPicker : SGModelPicker
@property (nonatomic, copy) NSString *instrumentsLine;
@end

SGModRow *SGSingModelRow(NSString *instrumentsLine, dispatch_block_t changed) {
    NSString *title = SGL(@"settings.karaoke.model.row.title", @"Voice model");
    NSArray *titles = @[SGL(@"settings.karaoke.model.name.full", @"Best quality"), SGL(@"settings.karaoke.model.name.light", @"Light"),
                        SGL(@"settings.karaoke.model.instruments", @"Instruments"), SGL(@"settings.karaoke.model.combined", @"Combined")];
    SGModRow *row = SGStatRow(title, nil);
    row.searchIdentifier = SGKeySingModel;
    row.searchKeywords = [[titles arrayByAddingObjectsFromArray:@[SGL(@"settings.karaoke.model.action.remove", @"Remove voice model"),
                                                                SGL(@"settings.karaoke.model.others", @"Remove the other models")]] componentsJoinedByString:@" "];
    __block SGSingModelPicker *picker;
    row.cell = ^UITableViewCell *(UITableView *table) {
        if (!picker) {
            picker = [[SGSingModelPicker alloc] initWithStore:SGSingModels() titles:titles name:title changed:changed];
            picker.instrumentsLine = instrumentsLine;
        }
        [picker refresh];
        return picker;
    };
    return row;
}

@implementation SGSingModelPicker

// With the old model, its update reads as the model's download, worded as an update.
- (BOOL)update { return SGSingModelUpdateAvailable(); }
- (NSString *)missing { return SGSingOSSupported() ? nil : SGSingMissing(); }

- (NSString *)summaryOf:(NSInteger)model {
    if (chip() && model == SGSingModelFull) {
        return [NSString stringWithFormat:untestedChip() ? SGL(@"settings.karaoke.model.chip.slow", @"The full model. Your %@ chip may not keep up with it")
            : SGL(@"settings.karaoke.model.chip.full", @"The full model, recommended for your %@ chip"), chip()];
    }
    if (model == SGSingModelLight && untestedChip())
        return [NSString stringWithFormat:SGL(@"settings.karaoke.model.chip.light", @"A small model, recommended for your %@ chip. The music dips under the voice"), chip()];
    return (model == SGSingModelFull ? SGL(@"settings.karaoke.model.full_note", @"The full model, for recent iPhones")
               : model == SGSingModelCombined ? SGL(@"settings.karaoke.model.combined_note", @"Best quality takes the voice out, then Instruments splits the rest. Uses the most battery")
               : model == SGSingModelStems ? _instrumentsLine ?: SGL(@"settings.karaoke.model.instruments_note", @"Also separates the drums and the bass, each with its own slider")
               : SGL(@"settings.karaoke.model.light_note", @"A small model for older iPhones. The music dips under the voice"));
}

// The vocals on the same 50 songs: 11.62 dB for the full model, whose vocals Combined's are, 9.15 for Instruments
// (harness/sing/README.md); the light one scored under the full one on speech and was heard to be well under. A rank,
// not a measure, so three steps. No speed: none of them is timed on an iPhone but Light, which was no faster than the full one.
- (NSString *)meterTitle { return (SGL(@"settings.karaoke.model.removal", @"Voice removal")); }
- (NSInteger)stepsOf:(NSInteger)model { return model == SGSingModelFull || model == SGSingModelCombined ? 3 : model == SGSingModelStems ? 2 : 1; }
- (NSString *)wordOf:(NSInteger)model {
    return ([self stepsOf:model] == 3 ? SGL(@"settings.karaoke.model.cleanest", @"Cleanest") : model == SGSingModelStems ? SGL(@"settings.karaoke.model.clean", @"Clean") : SGL(@"settings.karaoke.model.least_clean", @"Least clean"));
}

// Combined with one of its two models on the iPhone: the one it waits for.
- (NSString *)partly {
    NSArray<NSNumber *> *missing = self.store.missing;
    if (self.store.chosen != SGSingModelCombined || missing.count != 1) return nil;
    BOOL full = missing.firstObject.integerValue == SGSingModelFull;
    return [NSString stringWithFormat:SGL(@"settings.karaoke.model.missing", @"Still needs %@ · %@"), full ? SGL(@"settings.karaoke.model.name.full", @"Best quality") : SGL(@"settings.karaoke.model.instruments", @"Instruments"), self.store.downloadText];
}

- (NSString *)downloadTitle {
    BOOL update = self.update;
    return (self.store.pausedBytes ? (update ? SGL(@"settings.karaoke.model.resume.update.title", @"Carry on with the update?") : SGL(@"settings.karaoke.model.resume.download.title", @"Carry on with the download?"))
                                      : (update ? SGL(@"settings.karaoke.model.start.update.title", @"Download the update?") : SGL(@"settings.karaoke.model.start.download.title", @"Download the voice model?")));
}

- (NSString *)downloadMessageAfter:(NSString *)failure {
    NSString *message = [NSString stringWithFormat:SGL(@"settings.karaoke.model.download.message", @"%@%@%@ from Hugging Face. It waits for Wi-Fi unless you let it use cellular. It stays on this iPhone, and no audio leaves it."),
                         failure, self.update ? SGL(@"settings.karaoke.model.download.updatenote", @"The new voice model runs on the Neural Engine, faster and cooler, and Karaoke keeps the one it has until it is in. ") : @"",
                         self.store.downloadText];
    if (!untestedChip()) return message;
    return [message stringByAppendingFormat:[self stepsOf:self.store.chosen] < 3
        ? SGL(@"settings.karaoke.model.chip.warning_small", @"\n\nKaraoke is tested on the iPhone 15 Pro. Your %@ chip may not keep up, even with a small model.")
        : SGL(@"settings.karaoke.model.chip.warning_full", @"\n\nKaraoke is tested on the iPhone 15 Pro. Your %@ chip may not keep up; the light model has a better chance."), chip()];
}

- (NSString *)switchMessage { return (SGL(@"settings.karaoke.model.switch.stop.message", @"The voice model coming in stops, and what has come in is kept for when you choose it again.")); }
- (NSString *)removeName { return (SGL(@"settings.karaoke.model.action.remove", @"Remove voice model")); }
- (NSString *)removeTitle { return (SGL(@"settings.karaoke.model.remove.alert.title", @"Remove the voice model?")); }
- (NSString *)removeMessage {
    if (self.store.chosen == SGSingModelCombined) {
        return [NSString stringWithFormat:SGL(@"settings.karaoke.model.remove_combined", @"It removes both Best quality and Instruments and frees %@. Karaoke needs them again for Combined."), SGSingModelInUseSizeText()];
    }
    return [NSString stringWithFormat:SGL(@"settings.karaoke.model.remove.alert.message", @"It frees %@. Karaoke needs it again to turn the vocals down."), SGSingModelInUseSizeText()];
}
- (NSString *)othersName { return (SGL(@"settings.karaoke.model.others", @"Remove the other models")); }
- (NSString *)othersTitle { return (SGL(@"settings.karaoke.model.others_title", @"Remove the other models?")); }
- (NSString *)othersMessage {
    return [NSString stringWithFormat:SGL(@"settings.karaoke.model.others_note", @"Karaoke uses only the chosen model. Removing the others frees %@, and choosing one again downloads it again."),
            SGModelBytes(self.store.otherBytes)];
}

- (void)willRemove {
    SGSetSingOn(NO);
    SGSetStageOn(NO);
}

@end
