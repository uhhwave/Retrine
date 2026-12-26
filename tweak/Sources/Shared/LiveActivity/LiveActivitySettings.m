// The Live Activity page (App/ModSettings.x links it from the root, under either look): the preview at its top
// (SGLiveActivityPreview.m), then the switch, the view and the card's options, which the tick reads, so they
// apply at once to a card that is showing.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "LiveActivity.h"
#import "SGLiveActivityPreview.h"

static NSArray<NSString *> *viewNames(void) {
    return @[SGL(@"settings.liveactivity.shows.choice.lyrics", @"Lyrics"), SGL(@"settings.liveactivity.shows.choice.queue", @"Queue"), SGL(@"settings.liveactivity.shows.choice.controlmenu", @"Control menu")];
}

NSString *SGLiveActivitySummary(void) {
    if (!SGFlag(SGKeyLiveActivity, NO) || !SGLiveActivityAllowedByInstall()) return SGL(@"common.off", @"Off");
    NSArray *names = viewNames();
    NSUInteger index = (NSUInteger)SGInt(SGKeyLiveActivityView, SGLiveActivityLyrics);
    return index < names.count ? names[index] : names.firstObject;
}

@interface SGLiveActivityPage : SGModPage
@property (nonatomic, strong) SGLiveActivityPreview *preview;
@end

@implementation SGLiveActivityPage

- (void)viewDidLoad {
    [super viewDidLoad];
    [self leadWithPreview:self.preview below:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(returnedFromSettings:) name:UIApplicationDidBecomeActiveNotification object:nil];
}

- (void)returnedFromSettings:(NSNotification *)note {
    [self refreshVisibility];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.preview reload];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.preview.running = YES;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.preview.running = NO;
}

@end

// A menu row of `names` stored under `key`, which shows the preview the new choice.
static SGModRow *menuRow(NSString *title, NSString *key, NSArray<NSString *> *names, NSInteger fallback, void (^refresh)(NSString *)) {
    SGModRow *row = SGPickRow(title, nil, key, names, fallback);
    row.chosen = ^(NSInteger index) { refresh(key); };
    return row;
}

static BOOL hasActivityExtension(void) {
    static BOOL present;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle.builtInPlugInsPath stringByAppendingPathComponent:@"SpotifyGlassLiveActivity.appex"];
        BOOL directory = NO;
        present = path && [NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] && directory;
    });
    return present;
}

BOOL SGLiveActivityAllowedByInstall(void) {
    return hasActivityExtension() && [[NSBundle.mainBundle objectForInfoDictionaryKey:@"NSSupportsLiveActivities"] boolValue];
}

// At the top while the install lacks the declaration or extension.
static SGModRow *missingRow(void) {
    SGModRow *row = SGWarningRow(SGL(@"settings.liveactivity.missing.title", @"Missing from this install"), SGL(@"settings.liveactivity.missing.subtitle", @"Tap for why"), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.liveactivity.missing.alert.title", @"Live Activity is missing")
            message:!hasActivityExtension()
                ? SGL(@"settings.liveactivity.missing.extension.message", @"The lock screen Live Activity is unavailable in this install. App extensions may have been removed during signing or left out of the IPA; LiveContainer also cannot register them. To use Live Activity, keep app extensions when signing and install an IPA that includes them directly, outside LiveContainer. The rest of Retrine still works.")
                : SGL(@"settings.liveactivity.missing.alert.message", @"iOS shows a Live Activity only for an app that says it has one, and only Retrine's IPA build writes that into Spotify. This Spotify was put together another way, such as with Retrine's .deb injected by hand, so iOS turns the card down. Build the IPA with Retrine to get it.")
            preferredStyle:UIAlertControllerStyleAlert];
        SGPresentDark(alert);
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
    row.visible = ^BOOL { return !SGLiveActivityAllowedByInstall(); };
    return row;
}

static SGModRow *offRow(void) {
    SGModRow *row = SGWarningRow(SGL(@"settings.liveactivity.system_off.title", @"Turned off in iOS Settings"),
                                SGL(@"settings.vibrations.system_off.subtitle", @"Tap to turn it on in Settings"), ^{
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
    });
    row.visible = ^BOOL { return SGLiveActivityAllowedByInstall() && SGLiveActivityOffInSettings(); };
    return row;
}

UIViewController *SGLiveActivitySettingsPage(void) {
    SGLiveActivityPreview *preview = [SGLiveActivityPreview new];
    __block __weak SGLiveActivityPage *weakPage;
    void (^refresh)(NSString *) = ^(NSString *key) {
        [preview reload];
        [weakPage ringInPreview:^UIView *{ return [preview partFor:key]; }];
    };

    SGModRow *on = SGOptionRow(SGL(@"settings.liveactivity.title", @"Live Activity"), nil, SGKeyLiveActivity);
    on.changed = ^(BOOL value) { SGSetLiveActivityEnabled(value); };
    on.visible = ^BOOL { return SGLiveActivityAllowedByInstall(); };
    SGModRow *view = menuRow(SGL(@"settings.liveactivity.shows.title", @"Shows"), SGKeyLiveActivityView, viewNames(), SGLiveActivityLyrics, refresh);
    // The lyrics view's own rows, shown while it is picked.
    SGModRow *without = menuRow(SGL(@"settings.liveactivity.withoutlyrics.title", @"Without lyrics"), SGKeyLiveActivityWithoutLyrics, @[SGL(@"settings.liveactivity.withoutlyrics.choice.note", @"Note"), SGL(@"settings.liveactivity.withoutlyrics.choice.track", @"Track")], SGLiveActivityWithoutLyricsNote, refresh);
    SGModRow *alignment = menuRow(SGL(@"settings.liveactivity.alignment.title", @"Alignment"), SGKeyLiveActivityAlignment, @[SGL(@"settings.liveactivity.alignment.choice.left", @"Left"), SGL(@"settings.liveactivity.alignment.choice.center", @"Center")], SGLiveActivityAlignCenter, refresh);
    SGModRow *translation = SGOptionRow(SGL(@"settings.liveactivity.translations.title", @"Translations"), SGL(@"settings.liveactivity.translations.subtitle", @"Under the line, when the lyrics have one"), SGKeyLiveActivityTranslation);
    translation.changed = ^(BOOL on) { refresh(SGKeyLiveActivityTranslation); };
    SGModRow *size = menuRow(SGL(@"settings.liveactivity.textsize.title", @"Live Activity text size"), SGKeyLiveActivityTextSize, @[SGL(@"settings.liveactivity.textsize.choice.small", @"Small"), SGL(@"settings.liveactivity.textsize.choice.medium", @"Medium"), SGL(@"settings.liveactivity.textsize.choice.large", @"Large")], SGLiveActivityTextMedium, refresh);
    for (SGModRow *row in @[without, alignment, translation, size]) row.visible = ^BOOL { return SGInt(SGKeyLiveActivityView, SGLiveActivityLyrics) == SGLiveActivityLyrics; };
    // Every view's.
    SGModRow *artwork = SGSwitchRow(SGL(@"settings.liveactivity.artwork.title", @"Artwork"), SGL(@"settings.liveactivity.artwork.subtitle", @"The cover beside the track's name and in the Dynamic Island"), SGKeyLiveActivityArtwork);
    artwork.changed = ^(BOOL on) { refresh(SGKeyLiveActivityArtwork); };
    SGModRow *colors = menuRow(SGL(@"settings.liveactivity.colors.title", @"Colors"), SGKeyLiveActivityColors, @[SGL(@"settings.liveactivity.colors.choice.spotify", @"Spotify"), SGL(@"settings.liveactivity.colors.choice.artwork", @"Artwork"), SGL(@"settings.liveactivity.colors.choice.plain", @"Plain")], SGLiveActivityColorsSpotify, refresh);
    SGModRow *progress = SGSwitchRow(SGL(@"settings.liveactivity.progressbar.title", @"Progress bar"), nil, SGKeyLiveActivityProgressBar);
    progress.changed = ^(BOOL on) { refresh(SGKeyLiveActivityProgressBar); };
    SGModRow *explicitBadge = SGOptionRow(SGL(@"settings.liveactivity.explicit_badge.title", @"Explicit badge"),
        SGL(@"settings.liveactivity.explicit_badge.subtitle", @"Show E next to explicit track titles on the Live Activity"),
        SGKeyLiveActivityExplicitBadge);
    explicitBadge.changed = ^(BOOL on) { [preview reload]; };
    // What a card on the lock screen, in the Dynamic Island, on a Watch or in CarPlay is looked for by.
    for (SGModRow *row in @[on, view, without, alignment, translation, size, artwork, colors, progress, explicitBadge])
        SGSearchKeywords(row, SGL(@"settings.search.live_activity.keywords", @"dynamic island lock screen apple watch carplay card activity"));
    colors.info = SGL(@"settings.liveactivity.colors.info", @"Spotify puts the cover’s color behind Spotify’s green. Artwork takes the accent from the cover too. Plain uses white on the lock screen’s background.");
    for (SGModRow *row in @[view, without, alignment, translation, size, artwork, colors, progress, explicitBadge]) row.waitsOn = SGKeyLiveActivity;
    SGLiveActivityPage *page = [[SGLiveActivityPage alloc] initWithTitle:SGL(@"settings.liveactivity.title", @"Live Activity") intro:nil sections:@[
        SGSection(nil, @[missingRow(), offRow(), on, view, without, alignment, translation, size]),
        SGNotedSection(SGL(@"settings.liveactivity.card.header", @"Card"), @[artwork, colors, progress, explicitBadge],
                       SGL(@"settings.liveactivity.card.platforms", @"Also shows on Apple Watch (iOS 18) and in CarPlay (iOS 26). Tap the card to open Spotify on your iPhone.")),
    ] footer:nil];
    weakPage = page;
    page.preview = preview;
    return page;
}
