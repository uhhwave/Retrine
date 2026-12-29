// The Sing page (Sing on Mod Settings' main page, and Lyrics > Karaoke), under either look: the card at its top
// (SGSingCard.m: the song, what Sing is doing, the vocals and the rest traced live, play and pause, the vocals'
// level and its three stops), Sing's switch, which turns the mic on and off at once, Ignore heat warnings, the voice
// model (SGSingModelPicker.m: Best quality, Light, Instruments or Combined, its download and its removal), the
// drums', the bass's and the rest's levels with Instruments or Combined (whose second model runs while the page is open or one
// of them is off 100%), a link to Stage (StageSettings.m), and Runs on under
// Advanced. While the page is on screen with Spotify in front, the card's reads of its lines keep Sing separating
// the playing song even at As sung, where it otherwise rests (SGSingReadLevels), so what the card shows and what
// its slider sets are heard at once; popped, covered or in the background, the page no longer counts.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Sing.h"
#import "SGSingCache.h"
#import "Shared/ModelDownload/SGModelPicker.h"
#import "SGSingModelPicker.h"

UIView *SGSingCardView(void);   // SGSingCard.m

NSString *SGSingLevelText(double level) {
    if (level <= 0.001) return SGL(@"settings.karaoke.level.gone", @"Gone");
    if (level < 0.999) return [NSString stringWithFormat:SGL(@"settings.karaoke.status.download_percent", @"%.0f%%"), level * 100];
    if (level <= 1.001) return SGL(@"settings.karaoke.status.as_sung", @"As sung");
    if (level >= 1.999) return SGL(@"settings.karaoke.level.vocalsonly", @"Vocals only");
    return [NSString stringWithFormat:SGL(@"settings.karaoke.level.backing", @"Backing %.0f%%"), (2 - level) * 100];
}

// The Sing page: the card (SGSingCard.m), sized to Dynamic Type, over its rows.
@interface SGSingPage : SGModPage
@end

@implementation SGSingPage

- (void)viewDidLoad {
    [super viewDidLoad];
    [self leadWithPreview:SGSingCardView() below:nil];
}

@end

NSNotificationName const SGSingButtonDidChangeNotification = @"SGSingButtonDidChangeNotification";

BOOL SGSingButtonShown(void) {
    return SGFlag(SGKeySingButton, SGSingOSSupported());
}

static NSString *formatDuration(double seconds) {
    NSInteger total = MAX(0, (NSInteger)llround(seconds));
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

static NSString *formatLimitMB(NSInteger mb) {
    if (mb >= 1024 && (mb % 1024) == 0) {
        return [NSString stringWithFormat:SGL(@"settings.karaoke.saved.limit_gb", @"%ld GB"), (long)(mb / 1024)];
    }
    return [NSString stringWithFormat:SGL(@"settings.karaoke.saved.limit_mb", @"%ld MB"), (long)mb];
}

@interface SGSingSavedPage : SGModPage
@end

@implementation SGSingSavedPage {
    NSArray<SGSingMaskManifestEntry *> *_entries;
}

- (void)reloadEntries {
    _entries = SGSingCacheEntries();
    [self updateIntro:nil sections:[self buildSections]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadEntries];
}

- (NSArray<SGModSection *> *)buildSections {
    __weak typeof(self) weakSelf = self;
    SGModRow *save = SGSwitchRow(SGL(@"settings.karaoke.saved.save.title", @"Save karaoke masks"),
                                 SGL(@"settings.karaoke.saved.save.subtitle", @"Stores separated masks locally on this iPhone. Audio is never saved."),
                                 SGKeySingMasksSave);
    save.defaultOn = YES;
    save.changed = ^(BOOL on) { SGSingMasksSettingsChanged(); };

    SGModRow *use = SGSwitchRow(SGL(@"settings.karaoke.saved.use.title", @"Use saved masks"),
                                SGL(@"settings.karaoke.saved.use.subtitle", @"Reuses saved masks so songs you've sung before prepare faster."),
                                SGKeySingMasksUse);
    use.defaultOn = YES;
    use.changed = ^(BOOL on) { SGSingMasksSettingsChanged(); };

    NSArray<NSNumber *> *limits = @[@250, @500, @1024, @2048];
    NSMutableArray<NSString *> *limitLabels = [NSMutableArray arrayWithCapacity:limits.count];
    for (NSNumber *mb in limits) [limitLabels addObject:formatLimitMB(mb.integerValue)];
    SGModRow *limit = SGMenuRow(SGL(@"settings.karaoke.saved.limit.title", @"Storage limit"), limitLabels, ^NSString *{
        return formatLimitMB(SGSingMasksLimitMB());
    }, ^(NSInteger index) {
        if (index < 0 || index >= (NSInteger)limits.count) return;
        SGSetInt(SGKeySingMasksLimitMB, limits[index].integerValue);
        SGSingMasksSettingsChanged();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(150 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            [weakSelf reloadEntries];
        });
    });
    limit.searchIdentifier = SGKeySingMasksLimitMB;

    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    [sections addObject:SGNotedSection(nil, @[save, use, limit],
        [NSString stringWithFormat:SGL(@"settings.karaoke.saved.limit_footer", @"Saves the voice model's masks, not audio. Above %@, songs you haven't sung in the longest time are removed first."),
         formatLimitMB(SGSingMasksLimitMB())])];

    NSMutableArray<SGModRow *> *trackRows = [NSMutableArray array];
    for (SGSingMaskManifestEntry *entry in _entries) {
        NSString *title = entry.title.length ? entry.title : (entry.track.length ? entry.track : entry.filename);
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        if (entry.artist.length) [parts addObject:entry.artist];
        if (entry.savedSeconds > 0.5) [parts addObject:formatDuration(entry.savedSeconds)];
        NSString *sizeText = [NSByteCountFormatter stringFromByteCount:entry.bytes countStyle:NSByteCountFormatterCountStyleFile];
        if (sizeText.length) [parts addObject:sizeText];
        NSString *subtitle = [parts componentsJoinedByString:@" · "];
        NSString *filename = entry.filename;
        SGModRow *row = SGActionRow(title, subtitle, ^{
            SGModelAsk(SGL(@"settings.karaoke.saved.delete_one.title", @"Delete saved song?"),
                       SGL(@"settings.karaoke.saved.delete_one.message", @"The voice model will process this song again the next time you sing it."),
                       SGL(@"common.delete", @"Delete"), YES, ^{
                SGSingForgetSong(filename, ^{ [weakSelf reloadEntries]; });
            });
        });
        SGWithStyle(row, SGActionStylePlain);
        [trackRows addObject:row];
    }
    if (trackRows.count) {
        [sections addObject:SGSection(SGL(@"settings.karaoke.saved.tracks.header", @"Saved Songs"), trackRows)];
    }

    SGModRow *clear = SGStatActionRow(SGL(@"settings.karaoke.saved.clear", @"Clear Saved Karaoke"), nil, ^NSString *{
        return SGSingCacheSummary() ?: SGL(@"settings.karaoke.saved.none", @"None");
    }, ^{
        if (!SGSingCacheSummary()) return;
        SGModelAsk(SGL(@"settings.karaoke.saved.delete", @"Delete Saved Karaoke?"),
                   SGL(@"settings.karaoke.saved.message", @"The voice model will process each song again the next time you sing it. Your songs in Spotify will stay."),
                   SGL(@"common.delete", @"Delete"), YES, ^{
            SGSingForgetSongs();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(150 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                [weakSelf reloadEntries];
            });
        });
    });
    SGWithStyle(clear, _entries.count ? SGActionStyleErase : SGActionStylePlain);
    [sections addObject:SGSection(nil, @[clear])];
    return sections;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return _entries.count > 0 && indexPath.section == 1 && indexPath.row < (NSInteger)_entries.count;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    if (indexPath.section != 1 || indexPath.row < 0 || indexPath.row >= (NSInteger)_entries.count) return;
    NSString *filename = _entries[indexPath.row].filename;
    __weak typeof(self) weakSelf = self;
    SGSingForgetSong(filename, ^{ [weakSelf reloadEntries]; });
}

@end

static UIViewController *savedPage(void) {
    SGSingSavedPage *page = [[SGSingSavedPage alloc] initWithTitle:SGL(@"settings.karaoke.saved.title", @"Saved Karaoke")
                                                             intro:nil sections:@[] footer:nil];
    [page reloadEntries];
    return page;
}

static SGModRow *savedRow(void) {
    SGModRow *row = SGPageRow(SGL(@"settings.karaoke.saved.title", @"Saved Karaoke"), ^UIViewController *{ return savedPage(); });
    row.subtitle = SGL(@"settings.karaoke.saved.subtitle", @"Songs you've sung before start sooner and use less battery.");
    row.value = ^NSString *{ return SGSingCacheSummary() ?: SGL(@"settings.karaoke.saved.none", @"None"); };
    return row;
}

UIViewController *SGSingSettingsPage(void) {
    SGModRow *sing = SGOptionRow(SGL(@"settings.karaoke.title", @"Karaoke"), nil, SGKeySing);
    sing.changed = ^(BOOL on) { SGSetSingOn(on); };
    // Only the redesign's lyrics have the mic.
    SGModRow *button = SGSwitchRow(SGL(@"settings.karaoke.lyrics_button", @"Karaoke button in the lyrics"), SGL(@"settings.karaoke.togglebutton.subtitle", @"The mic in the corner of the lyrics"), SGKeySingButton);
    SGSearchKeywords(button, SGL(@"settings.karaoke.togglebutton.title", @"Toggle from lyrics"));
    button.defaultOn = SGSingOSSupported();
    button.changed = ^(BOOL on) { [NSNotificationCenter.defaultCenter postNotificationName:SGSingButtonDidChangeNotification object:nil]; };
    button.visible = ^BOOL { return SGRedesignedUIStored(); };
    SGModRow *heat = SGOptionRow(SGL(@"settings.karaoke.ignoreheat.title", @"Ignore heat warnings"), SGL(@"settings.karaoke.ignoreheat.subtitle", @"Keeps Karaoke going on a hot iPhone, which then gets hotter"), SGKeySingIgnoreHeat);
    SGModRow *memory = SGOptionRow(SGL(@"settings.karaoke.ignorememory.title", @"Ignore memory warnings"), SGL(@"settings.karaoke.ignorememory.subtitle", @"Keeps Karaoke going when iOS is low on memory, which may then close Spotify"),
                                   SGKeySingIgnoreMemory);
    heat.changed = ^(BOOL on) { SGSetSingIgnoresHeat(on); };
    __block __weak SGSingPage *page = nil;
    SGModRow *model = SGSingModelRow(nil, ^{
        [page.tableView reloadData];
        [page refreshVisibility];
    });
    SGModRow *(^instrument)(NSString *, NSString *) = ^SGModRow *(NSString *title, NSString *key) {
        SGModRow *row = SGSliderRow(title, nil, 0, 100, 5, ^double { return SGSingInstrument(key) * 100; },
                                    ^(double value) { SGSetSingInstrument(key, value / 100); },
                                    ^NSString *(double value) { return [NSString stringWithFormat:SGL(@"settings.karaoke.status.download_percent", @"%.0f%%"), value]; });
        row.visible = ^BOOL { return SGStagePartsApart(); };
        row.searchIdentifier = key;
        return row;
    };
    NSArray *parts = @[SGL(@"settings.karaoke.part.all", @"All vocals"), SGL(@"settings.karaoke.part.first", @"First singer"), SGL(@"settings.karaoke.part.second", @"Second singer")];
    SGModRow *part = SGPickRow(SGL(@"settings.karaoke.part.title", @"Your part"), nil, SGKeySingPart, parts, 0);
    part.searchKeywords = [parts componentsJoinedByString:@" "];
    part.choiceNotes = @[SGL(@"settings.karaoke.part.all_note", @"The vocals go down for the whole song"), SGL(@"settings.karaoke.part.first_note", @"The singer heard first goes down for you, and the other stays"),
                         SGL(@"settings.karaoke.part.second_note", @"The singer heard second goes down for you, and the other stays")];
    part.info = SGL(@"settings.karaoke.part.footer", @"For duets whose lyrics say who sings each line. Lines everyone sings count as yours, and any other song plays as with All vocals.");
    part.chosen = ^(NSInteger index) { SGSingPartChanged(); };
    SGModRow *backing = SGOptionRow(SGL(@"settings.karaoke.backing.title", @"Keep backing vocals"), SGL(@"settings.karaoke.backing.subtitle", @"They come back between the lines you sing"), SGKeySingKeepBacking);
    SGModRow *breaks = SGOptionRow(SGL(@"settings.karaoke.breaks.title", @"Rest in long breaks"), SGL(@"settings.karaoke.breaks.subtitle", @"Less heat and battery, but singing the lyrics leave out is heard there"), SGKeySingBreaks);
    backing.changed = breaks.changed = ^(BOOL on) { SGSingPartChanged(); };
    part.willChange = backing.willChange = breaks.willChange = ^{ SGKaraokeReaderWillChange(); };
    // Settings search has it from Mod Settings' main page.
    SGModRow *stage = SGPageRow(SGL(@"settings.stage.title", @"Stage"), ^UIViewController *{ return SGStageSettingsPage(NO); });
    SGSearchIdentified(stage, @"page.stage");
    stage.searchLinkOnly = YES;
    stage.subtitle = SGL(@"settings.stage.subtitle", @"Places the voice and the instruments around you");
    stage.value = ^NSString *{ return SGStageOn() ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off"); };
    // A fact about the iPhone, which does not change while the page shows.
    stage.visible = ^BOOL { return SGSingOSSupported(); };
    NSArray *unitNames = SGSingComputeUnitNames();
    SGModRow *units = SGPickRow(SGL(@"settings.karaoke.computeunits.title", @"Runs on"), nil, SGKeySingComputeUnits, unitNames, 0);
    units.searchKeywords = [unitNames componentsJoinedByString:@" "];
    units.choiceNotes = @[SGL(@"settings.karaoke.computeunits.note.auto", @"The Neural Engine, the fastest, with the CPU while it loads"), SGL(@"settings.karaoke.computeunits.note.cpu", @"Slower and warmer, and a little less memory")];
    units.info = SGL(@"settings.karaoke.computeunits.footer", @"Karaoke loads the voice model on the CPU first and starts with it. On Automatic a second copy then loads on "
                         @"the Neural Engine and takes over, in the background too. The iPhone prepares it the first time after Retrine "
                         @"is installed or updated, for a minute or so, and Karaoke runs on the CPU until then, unless Prepare after "
                         @"updates did it already. If it does not load, "
                         @"Karaoke stays on the CPU until Spotify is opened again.");
    units.chosen = ^(NSInteger index) { SGSingComputeUnitsChanged(); };
    SGModRow *prepare = SGSwitchRow(SGL(@"settings.karaoke.prepareahead.title", @"Prepare after updates"),
                                    SGL(@"settings.karaoke.prepareahead.subtitle", @"Readies the Neural Engine in the background after Retrine or iOS updates, so Karaoke starts at full speed"), SGKeySingPrepareAhead);
    SGSingPage *made = [[SGSingPage alloc] initWithTitle:SGL(@"settings.karaoke.title", @"Karaoke") intro:nil sections:@[
        SGSection(nil, @[sing, button, heat, memory]),
        SGNotedSection(SGL(@"settings.karaoke.lyrics.header", @"With the lyrics"), @[part, backing, breaks],
                       SGL(@"settings.karaoke.lyrics.footer", @"These follow the song's lyrics, so they need lyrics with times. The first two also need them to mark the singers or the "
                       @"backing vocals. Two people singing at the same moment cannot be told apart.")),
        SGNotedSection(model.title, @[model],
                       SGL(@"settings.karaoke.model.footer", @"Each model is downloaded and kept on its own, and Karaoke needs only the chosen one. Combined runs both Best quality and Instruments. A switch takes effect "
                       @"without restarting Spotify: the model loads in a few seconds, and the song plays as it is until it is in.")),
        SGNotedSection(SGL(@"settings.karaoke.model.instruments", @"Instruments"), @[
            instrument(SGL(@"settings.karaoke.drums", @"Drums"), SGKeySingDrums),
            instrument(SGL(@"settings.karaoke.bass", @"Bass"), SGKeySingBass),
            instrument(SGL(@"settings.karaoke.guitar", @"Guitar"), SGKeySingGuitar),
            instrument(SGL(@"settings.karaoke.piano", @"Piano"), SGKeySingPiano),
            instrument(SGL(@"settings.karaoke.other", @"Other"), SGKeySingOther),
        ],
                       SGL(@"settings.karaoke.levels.footer", @"How loud each part plays while Karaoke is on: 0% takes it out, 100% leaves it as recorded. Other is "
                       @"everything but the vocals, the drums and the bass.")),
        SGNotedSection(nil, @[savedRow()], SGL(@"settings.karaoke.saved.footer", @"Saves the voice model's results, not audio. Above 500 MB, songs you haven't sung in the longest time are removed first.")),
        SGSection(nil, @[stage]),
        SGNotedSection(SGL(@"settings.karaoke.advanced.header", @"Advanced"), @[units, prepare],
                       SGL(@"settings.karaoke.advanced.footer", @"Karaoke turns a song's vocals down to sing over, or the rest down to hear the vocals alone, with a voice model that "
                       @"runs only on this iPhone: no audio leaves it. It listens a few seconds ahead of what plays, so the vocals change a "
                       @"few seconds after a song starts or after a seek.")),
    ] footer:nil];
    page = made;
    return made;
}
