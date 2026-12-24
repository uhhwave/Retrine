// The Sing page (Sing on Mod Settings' main page, and Lyrics > Karaoke), under either look: the card at its top
// (SGSingCard.m: the song, what Sing is doing, the vocals and the rest traced live, play and pause, the vocals'
// level and its three stops), Sing's switch, which turns the mic on and off at once, Ignore heat warnings, the voice
// model (SGSingModelPicker.m: Best quality, Light, Instruments or Combined, its download and its removal), the
// drums', the bass's and the rest's levels with Instruments or Combined, a link to Stage (StageSettings.m), and Runs on under
// Advanced. While the page is on screen with Spotify in front, the card's reads of its lines keep Sing separating
// the playing song even at As sung, where it otherwise rests (SGSingReadLevels), so what the card shows and what
// its slider sets are heard at once; popped, covered or in the background, the page no longer counts.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Sing.h"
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

@implementation SGSingPage {
    UIView *_card;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _card = SGSingCardView();
    self.tableView.tableHeaderView = _card;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    UITableView *table = self.tableView;
    CGSize size = [_card sizeThatFits:CGSizeMake(table.bounds.size.width, 0)];
    if (CGSizeEqualToSize(_card.bounds.size, size)) return;
    _card.frame = (CGRect){_card.frame.origin, size};
    table.tableHeaderView = _card;
}

@end

NSNotificationName const SGSingButtonDidChangeNotification = @"SGSingButtonDidChangeNotification";

BOOL SGSingButtonShown(void) {
    return SGFlag(SGKeySingButton, SGSingOSSupported());
}

UIViewController *SGSingSettingsPage(void) {
    SGModRow *sing = SGOptionRow(SGL(@"settings.karaoke.title", @"Karaoke"), nil, SGKeySing);
    sing.changed = ^(BOOL on) { SGSetSingOn(on); };
    // Only the redesign's lyrics have the mic.
    SGModRow *button = SGSwitchRow(SGL(@"settings.karaoke.togglebutton.title", @"Toggle from lyrics"), SGL(@"settings.karaoke.togglebutton.subtitle", @"The mic in the corner of the lyrics"), SGKeySingButton);
    button.defaultOn = SGSingOSSupported();
    button.changed = ^(BOOL on) { [NSNotificationCenter.defaultCenter postNotificationName:SGSingButtonDidChangeNotification object:nil]; };
    button.visible = ^BOOL { return SGRedesignedUIStored(); };
    SGModRow *heat = SGOptionRow(SGL(@"settings.karaoke.ignoreheat.title", @"Ignore heat warnings"), SGL(@"settings.karaoke.ignoreheat.subtitle", @"Keeps Karaoke going on a hot iPhone, which then gets hotter"), SGKeySingIgnoreHeat);
    SGModRow *memory = SGOptionRow(SGL(@"settings.karaoke.ignorememory.title", @"Ignore memory warnings"), SGL(@"settings.karaoke.ignorememory.subtitle", @"Keeps Karaoke going when iOS is low on memory, which may then close Spotify"),
                                   SGKeySingIgnoreMemory);
    heat.changed = ^(BOOL on) { SGSetSingIgnoresHeat(on); };
    SGModRow *model = SGStatRow(SGL(@"settings.karaoke.model.row.title", @"Voice model"), nil);
    __block __weak SGSingPage *page = nil;
    __block SGSingModelPicker *picker = nil;
    model.cell = ^UITableViewCell *(UITableView *table) {
        if (!picker) picker = [[SGSingModelPicker alloc] initWithChange:^{
            // Sing's switch goes off with a removed model, and the instruments' sliders follow the chosen one.
            [page.tableView reloadData];
            [page refreshVisibility];
        }];
        [picker refresh];
        return picker;
    };
    SGSearchKeywords(model, [@[SGL(@"settings.karaoke.model.name.full", @"Best quality"), SGL(@"settings.karaoke.model.name.light", @"Light"),
                               SGL(@"settings.karaoke.model.instruments", @"Instruments"), SGL(@"settings.karaoke.model.combined", @"Combined"),
                               SGL(@"settings.karaoke.model.action.remove", @"Remove voice model"), SGL(@"settings.karaoke.model.others", @"Remove the other models")] componentsJoinedByString:@" "]);
    SGModRow *(^instrument)(NSString *, NSString *) = ^SGModRow *(NSString *title, NSString *key) {
        SGModRow *row = SGSliderRow(title, nil, 0, 100, 5, ^double { return SGSingInstrument(key) * 100; },
                                    ^(double value) { SGSetSingInstrument(key, value / 100); },
                                    ^NSString *(double value) { return [NSString stringWithFormat:SGL(@"settings.karaoke.status.download_percent", @"%.0f%%"), value]; });
        row.visible = ^BOOL { return SGStagePartsApart(); };
        return row;
    };
    SGModRow *part = SGChoiceRow(SGL(@"settings.karaoke.part.title", @"Your part"), nil, SGKeySingPart, @[SGL(@"settings.karaoke.part.all", @"All vocals"), SGL(@"settings.karaoke.part.first", @"First singer"), SGL(@"settings.karaoke.part.second", @"Second singer")], 0);
    part.choiceNotes = @[SGL(@"settings.karaoke.part.all_note", @"The vocals go down for the whole song"), SGL(@"settings.karaoke.part.first_note", @"The singer heard first goes down for you, and the other stays"),
                         SGL(@"settings.karaoke.part.second_note", @"The singer heard second goes down for you, and the other stays")];
    part.choiceFooter = SGL(@"settings.karaoke.part.footer", @"For duets whose lyrics say who sings each line. Lines everyone sings count as yours, and any other song plays as with All vocals.");
    part.chosen = ^(NSInteger index) { SGSingPartChanged(); };
    SGModRow *backing = SGOptionRow(SGL(@"settings.karaoke.backing.title", @"Keep backing vocals"), SGL(@"settings.karaoke.backing.subtitle", @"They come back between the lines you sing"), SGKeySingKeepBacking);
    SGModRow *breaks = SGOptionRow(SGL(@"settings.karaoke.breaks.title", @"Rest in long breaks"), SGL(@"settings.karaoke.breaks.subtitle", @"Less heat and battery, but singing the lyrics leave out is heard there"), SGKeySingBreaks);
    backing.changed = breaks.changed = ^(BOOL on) { SGSingPartChanged(); };
    // In the native look with nothing else reading the lyrics, they come in from the next launch.
    if (!SGKaraokeRuns()) part.subtitle = SGRestartNote;
    // Settings search has it from Mod Settings' main page.
    SGModRow *stage = SGPageRow(SGL(@"settings.stage.title", @"Stage"), ^UIViewController *{ return SGStageSettingsPage(NO); });
    SGSearchIdentified(stage, @"page.stage");
    stage.subtitle = SGL(@"settings.stage.subtitle", @"Places the voice and the instruments around you");
    stage.value = ^NSString *{ return SGStageOn() ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off"); };
    // A fact about the iPhone, which does not change while the page shows.
    stage.visible = ^BOOL { return SGSingOSSupported(); };
    SGModRow *units = SGChoiceRow(SGL(@"settings.karaoke.computeunits.title", @"Runs on"), nil, SGKeySingComputeUnits, SGSingComputeUnitNames(), 0);
    units.choiceNotes = @[SGL(@"settings.karaoke.computeunits.note.auto", @"The Neural Engine, the fastest, with the CPU while it loads"), SGL(@"settings.karaoke.computeunits.note.cpu", @"Slower and warmer, and a little less memory")];
    units.choiceFooter = SGL(@"settings.karaoke.computeunits.footer", @"Karaoke loads the voice model on the CPU first and starts with it. On Automatic a second copy then loads on "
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
        SGNotedSection(SGL(@"settings.karaoke.model.row.title", @"Voice model"), @[model],
                       SGL(@"settings.karaoke.model.footer", @"Each model is downloaded and kept on its own, and Karaoke needs only the chosen one. Combined runs both Best quality and Instruments. A switch takes effect "
                       @"without restarting Spotify: the model loads in a few seconds, and the song plays as it is until it is in.")),
        SGNotedSection(SGL(@"settings.karaoke.model.instruments", @"Instruments"), @[instrument(SGL(@"settings.karaoke.drums", @"Drums"), SGKeySingDrums), instrument(SGL(@"settings.karaoke.bass", @"Bass"), SGKeySingBass), instrument(SGL(@"settings.karaoke.other", @"Other"), SGKeySingOther)],
                       SGL(@"settings.karaoke.levels.footer", @"How loud each part plays while Karaoke is on: 0% takes it out, 100% leaves it as recorded. Other is "
                       @"everything but the vocals, the drums and the bass.")),
        SGSection(nil, @[stage]),
        SGNotedSection(SGL(@"settings.karaoke.advanced.header", @"Advanced"), @[units, prepare],
                       SGL(@"settings.karaoke.advanced.footer", @"Karaoke turns a song's vocals down to sing over, or the rest down to hear the vocals alone, with a voice model that "
                       @"runs only on this iPhone: no audio leaves it. It listens a few seconds ahead of what plays, so the vocals change a "
                       @"few seconds after a song starts or after a seek.")),
    ] footer:nil];
    page = made;
    return made;
}
