// The Stage page (Mod Settings > Sound > Stage, and Karaoke's page), under either look: the stage drawn at its top, each
// part dragged to its place (SGStageView.m), its switch and what it is doing, the venue, Head tracking, and the voice
// model it shares with Karaoke (SGSingModelPicker.m). Everything is heard at once.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SGStageLayout.h"
#import "SGSingModelPicker.h"
#import "SGStageArt.h"

@interface SGStagePage : SGModPage
@property (nonatomic, readonly) SGStageView *stage;
@end

@implementation SGStagePage

- (void)viewDidLoad {
    [super viewDidLoad];
    _stage = [[SGStageView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 0)];
    [self leadWithPreview:_stage below:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stageStatusChanged) name:SGSingChangedNotification object:nil];
}

- (void)stageStatusChanged {
    [self refreshVisibility];
    [self tick];
}

- (void)editPreset:(NSInteger)slot {
    NSString *title = [NSString stringWithFormat:SGL(@"settings.stage.slot", @"Slot %ld"), (long)slot + 1];
    BOOL saved = SGStageHasPreset(slot);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = title;
        if (saved && ![SGStagePresetName(slot) isEqual:title]) field.text = SGStagePresetName(slot);
    }];
    __weak UITextField *name = alert.textFields.firstObject;
    if (saved) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.stage.preset.apply", @"Apply") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGApplyStagePreset(slot);
            [self.tableView reloadData];
        }]];
    }
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"settings.stage.preset.save", @"Save current layout") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGSaveStagePreset(slot, name.text ?: @"");
        [self.tableView reloadData];
    }];
    [name addAction:[UIAction actionWithHandler:^(UIAction *action) {
        save.enabled = name.text.length <= kSGStageNameLimit;
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:save];
    if (saved) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            SGDeleteStagePreset(slot);
            [self.tableView reloadData];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

@end

static NSString *percent(double value) {
    return [NSString stringWithFormat:SGL(@"settings.karaoke.status.download_percent", @"%.0f%%"), value];
}

static SGModRow *numberRow(NSString *title, NSString *key, double low, double high, double step, NSString *(^format)(double)) {
    SGModRow *row = SGSliderRow(title, nil, low, high, step, ^double { return SGStageNumber(key); }, ^(double value) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if ([key isEqual:SGKeyStageRoom] && ![defaults objectForKey:SGKeyStageReverb])
            [defaults setDouble:SGStageNumber(SGKeyStageRoom) forKey:SGKeyStageReverb];
        [defaults setDouble:value forKey:key];
        SGStageChanged();
    }, format);
    row.waitsOn = SGKeyStage;
    row.searchIdentifier = key;
    return row;
}

UIViewController *SGStageSettingsPage(BOOL linksToKaraoke) {
    __block __weak SGStagePage *page;
    SGModRow *on = SGOptionRow(SGL(@"settings.stage.title", @"Stage"), nil, SGKeyStage);
    on.changed = ^(BOOL value) {
        SGSetStageOn(value);
        [page.stage refresh];
    };
    NSArray *sources = @[SGL(@"settings.stage.stems", @"AI stems"), SGL(@"settings.stage.bands", @"Frequency bands")];
    SGModRow *source = SGMenuRow(SGL(@"settings.stage.source", @"Separation"), sources, ^NSString *{
        return sources[SGHidden(SGKeyStageBands) ? 1 : 0];
    }, ^(NSInteger index) {
        SGSetEnabled(SGKeyStageBands, index == 1);
        SGSetStageOn(SGStageOn());
        [page.stage refresh];
        [page refreshVisibility];
    });
    source.searchIdentifier = SGKeyStageBands;
    // What is wrong, or what it waits for: a stage that plays needs no words.
    SGModRow *status = SGStatActionRow(SGL(@"settings.stage.status", @"Status"), nil, ^NSString *{ return SGStageStatusText(); }, nil);
    SGExplainRow(status, SGL(@"settings.stage.title", @"Stage"), ^NSString *{ return SGStageStatusDetail() ?: SGStageStatusText(); });
    SGWithStyle(status, SGActionStylePlain);
    status.visible = ^BOOL {
        SGSingState state = SGStageCurrentState();
        return state != SGSingStateOff && state != SGSingStateSinging;
    };
    // By SGStageVenue's numbers.
    NSString *title = SGL(@"settings.stage.venue", @"Venue");
    NSArray *choices = @[SGL(@"common.off", @"Off"), SGL(@"settings.stage.voice_only", @"Voice only"), SGL(@"settings.stage.studio", @"Studio"), SGL(@"settings.stage.club", @"Club"), SGL(@"settings.stage.hall", @"Concert hall"), SGL(@"settings.stage.open_air", @"Open air")];
    SGModRow *venue = SGPictureRow(title, choices, ^NSInteger { return SGStageVenueNow(); }, ^(NSInteger index) {
        SGSetInt(SGKeyStageVenue, index);
        SGStageChanged();
        [page.stage refresh];
    }, ^UIImage *(NSInteger index, CGSize size) { return SGStageVenuePicture((SGStageVenue)index, size); });
    venue.searchIdentifier = SGKeyStageVenue;
    venue.waitsOn = SGKeyStage;
    NSArray *seats = @[
        SGL(@"settings.stage.seat.custom", @"Custom"),
        SGL(@"settings.stage.seat.center", @"Center"),
        SGL(@"settings.stage.seat.front_row", @"Front Row"),
        SGL(@"settings.stage.seat.balcony", @"Balcony"),
        SGL(@"settings.stage.seat.on_stage", @"On Stage"),
    ];
    SGModRow *seat = SGMenuRow(SGL(@"settings.stage.seat.title", @"Seat"), seats, ^NSString *{
        return seats[SGStageSeatNow()];
    }, ^(NSInteger index) {
        SGApplyStageSeat((SGStageSeat)index);
        [page.stage refresh];
        [page.tableView reloadData];
    });
    seat.searchIdentifier = SGKeyStageSeat;
    seat.waitsOn = SGKeyStage;
    NSMutableArray *slots = [NSMutableArray array];
    for (NSInteger slot = 0; slot < kSGStageUserPresetCount; ++slot) {
        NSString *label = [NSString stringWithFormat:SGL(@"settings.stage.slot", @"Slot %ld"), (long)slot + 1];
        SGModRow *row = SGStatActionRow(label, nil, ^NSString *{
            if (!SGStageHasPreset(slot)) return SGL(@"settings.stage.preset.empty", @"Empty");
            NSString *name = SGStagePresetName(slot);
            return SGStageActivePreset() == slot ? [@"✓ " stringByAppendingString:name] : name;
        }, ^{ [page editPreset:slot]; });
        row.searchIdentifier = SGStagePresetKey(slot);
        row.waitsOn = SGKeyStage;
        [slots addObject:row];
    }
    SGModRow *head = SGOptionRow(SGL(@"settings.stage.tracking", @"Head tracking"), SGL(@"settings.stage.tracking_note", @"With AirPods, the stage stays in place as you turn your head"), SGKeyStageHead);
    head.changed = ^(BOOL value) {
        SGSetStageHead(value);
        [page.stage refresh];
    };
    head.waitsOn = SGKeyStage;
    SGModRow *front = numberRow(SGL(@"settings.stage.recenter", @"Recenter"), SGKeyStageFront, 5, 60, 1, ^NSString *(double value) { return [NSString stringWithFormat:SGL(@"settings.spatial.front.format", @"After %.0f s"), value]; });
    front.waitsOn = SGKeyStageHead;
    head.visible = front.visible = ^BOOL { return SGStageHeadAvailable(); };
    SGModRow *model = SGSingModelRow(SGL(@"settings.stage.instruments", @"Separates voice, drums, bass and other"), ^{
        [page.tableView reloadData];
        [page.stage refresh];
    });
    model.searchExcluded = YES;
    model.visible = ^BOOL { return !SGHidden(SGKeyStageBands); };
    SGModRow *width = numberRow(SGL(@"settings.stage.width", @"Stereo width"), SGKeyStageWidth, 0, 200, 5, ^NSString *(double value) { return percent(value); });
    width.neutral = @100;
    SGModRow *echo = numberRow(SGL(@"settings.stage.echo", @"Echo"), SGKeyStageRoom, 0, 100, 5, ^NSString *(double value) { return percent(value); });
    echo.neutral = @50;
    SGModRow *reverb = numberRow(SGL(@"settings.audioeffects.reverb.title", @"Reverb"), SGKeyStageReverb, 0, 100, 5, ^NSString *(double value) { return percent(value); });
    reverb.neutral = @50;
    NSArray *parts = @[SGL(@"settings.stage.voice", @"Voice"), SGL(@"settings.karaoke.drums", @"Drums"),
                       SGL(@"settings.karaoke.bass", @"Bass"), SGL(@"settings.karaoke.other", @"Other"), SGL(@"settings.stage.band", @"Band")];
    NSMutableArray *levels = [NSMutableArray array];
    for (SGStagePlace place = SGStageVoice; place < SGStagePlaces; ++place) {
        SGModRow *level = SGSliderRow(parts[place], nil, 0, 200, 1, ^double { return SGStageGainOf(place) * 100; }, ^(double value) {
            SGSetStageGain(place, value / 100);
            [page.stage refresh];
        }, ^NSString *(double value) { return percent(value); });
        level.neutral = @100;
        level.waitsOn = SGKeyStage;
        level.searchIdentifier = gainKey(place);
        level.visible = ^BOOL {
            BOOL apart = SGHidden(SGKeyStageBands) || SGStagePartsApart();
            return place == SGStageVoice || (place == SGStageBand) != apart;
        };
        [levels addObject:level];
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithObjects:
        SGNotedSection(nil, @[on, status, source, seat, venue, echo, reverb, width], SGL(@"settings.stage.battery", @"Best with headphones. Uses more battery and can warm the iPhone.")),
        SGSection(SGL(@"settings.audioeffects.ambient.level", @"Level"), levels),
        SGSection(SGL(@"settings.audioeffects.curve.presets", @"Presets"), slots),
        SGNotedSection(nil, @[head, front],
                       SGL(@"settings.stage.headphones", @"Needs AirPods Pro, AirPods Max, or AirPods 3 or later. If you stay turned away this long, the stage moves in front of you again.")),
        SGNotedSection(model.title, @[model], SGL(@"settings.stage.shared", @"Karaoke uses this model too.")),
        nil];
    if (linksToKaraoke) {
        SGModRow *karaoke = SGPageRow(SGL(@"settings.karaoke.title", @"Karaoke"), ^UIViewController *{ return SGSingSettingsPage(); });
        SGSearchIdentified(karaoke, @"page.sing");
        karaoke.searchLinkOnly = YES;
        karaoke.subtitle = SGL(@"settings.stage.karaoke", @"The levels of the vocals and the instruments");
        karaoke.value = ^NSString *{ return SGSingSummary(); };
        [sections addObject:SGSection(nil, @[karaoke])];
    }
    SGStagePage *made = [[SGStagePage alloc] initWithTitle:SGL(@"settings.stage.title", @"Stage") intro:nil sections:sections footer:nil];
    page = made;
    return made;
}
