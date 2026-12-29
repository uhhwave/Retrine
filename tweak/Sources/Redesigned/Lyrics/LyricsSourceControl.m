#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/LocalFiles/LocalLyrics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "LyricsSourceControl.h"
#import "LyricsTools.h"

extern BOOL SGKaraokeLookupEnded(NSString *trackID);

@interface SGRLyricsImport : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, copy) NSString *track;
@end

@implementation SGRLyricsImport

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    NSString *track = self.track;
    SGImportLRC(url, track, ^(NSString *name, NSError *error) {
        if (!name) {
            NSString *reason;
            switch (error.code) {
                case SGLyricsImportErrorTooLarge: reason = SGL(@"settings.locallyrics.error.toolarge", @"The file is over 1 MB, too large for lyrics. Pick a smaller one."); break;
                case SGLyricsImportErrorStorage: reason = SGL(@"settings.locallyrics.error.storage", @"The file could not be saved. Free some space on this device and try again."); break;
                case SGLyricsImportErrorUnreadableFile: reason = SGL(@"settings.locallyrics.error.unreadablefile", @"The file could not be read. Download it to this iPhone, then pick it again."); break;
                default: reason = SGL(@"settings.locallyrics.error.unreadable", @"The file is not UTF-8 or UTF-16 text. Save it as UTF-8, then pick it again."); break;
            }
            SGPresentInformation(SGTopController(), SGL(@"settings.locallyrics.error.importfailed", @"Could Not Import the File"), reason);
            return;
        }
        // The keeper refreshes automatic playback on import, but honors an explicit choice or pin.
        if (!SGLyricsPinnedID(track) && !SGLyricsChosenSource(track)) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.locallyrics.linked.title", @"Lyrics linked")
            message:SGL(@"settings.lyricstools.import.replace", @"Use the imported file instead of this song’s selected lyrics?")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGLyricsChooseAutomatic(track);
            if (SGLyricsPinnedID(track)) SGLyricsUnpin(track);
        }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
}

@end

@implementation SGRLyricsSourceControl {
    NSString *_track;
    UIButton *_source, *_retry;
    SGLyricsResult *_imported;
}

+ (SGLyricsRequestContext *)previewRecord:(NSDictionary *)record alsong:(BOOL)alsong done:(void (^)(SGLyricsResult *))done {
    if (!alsong) {
        SGLyricsTransform(^id { return SGLrcLibRecordResult(record[@"record"]); }, done);
        return nil;
    }
    SGLyricsRequestContext *request = [SGLyricsRequestContext new];
    request.userInitiated = YES;
    SGAlsongSheetIn(request, [record[@"id"] description], ^(SGLyricsResult *result) {
        [request finishRequests];
        if (!request.cancelled) done(result);
    });
    return request;
}

+ (BOOL)missing:(NSString *)track {
    // A direct Spotify miss is announced by the keeper, not by the provider walk.
    return track.length && !SGKaraokeLooking(track) && !SGKaraokeReadingOffline(track) &&
        !SGKaraokeLinesForTrack(track) && (!SGLyricsMayHave(track) || SGKaraokeLookupEnded(track));
}

+ (void)importForTrack:(NSString *)track {
    if (!track.length) return;
    UTType *lrc = [UTType typeWithFilenameExtension:@"lrc" conformingToType:UTTypeData];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[lrc] asCopy:YES];
    SGRLyricsImport *link = [SGRLyricsImport new];
    link.track = track;
    picker.delegate = link;
    objc_setAssociatedObject(picker, @selector(importForTrack:), link, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGPresentDark(picker);
    [SGTopController() presentViewController:picker animated:YES completion:nil];
}

static UIButton *toolButton(NSString *title, NSString *symbol, UIActionHandler handler) {
    UIButtonConfiguration *config = [UIButtonConfiguration grayButtonConfiguration];
    config.title = title;
    config.image = [UIImage systemImageNamed:symbol];
    config.imagePadding = 6;
    config.baseForegroundColor = UIColor.whiteColor;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:handler ? [UIAction actionWithHandler:handler] : nil];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return button;
}

- (instancetype)initWithTrack:(NSString *)track {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _track = [track copy];
    self.axis = UILayoutConstraintAxisVertical;
    self.spacing = 8;
    _source = toolButton(SGL(@"settings.lyricssources.pick.menu", @"Lyrics Source"), @"chevron.up.chevron.down", nil);
    _source.showsMenuAsPrimaryAction = YES;
    [self addArrangedSubview:_source];
    __weak typeof(self) weakSelf = self;
    _retry = toolButton(SGL(@"settings.lyricstools.menu.reload", @"Reload Lyrics"), @"arrow.clockwise", ^(UIAction *action) {
        if (![track isEqual:SGKaraokePlayingTrack()]) return;
        if (SGKaraokeLinesForTrack(track)) SGLyricsReload(track);
        else SGLyricsRetry(track);
        SGLyricsAskOffers(track);
        [weakSelf refresh];
    });
    UIButton *search = toolButton(SGL(@"settings.lyricstools.player.search", @"Search Lyrics"), @"magnifyingglass", ^(UIAction *action) {
        SGRShowLyricsSearch(track);
    });
    UIButton *file = toolButton(SGL(@"settings.lyricstools.import", @"Import LRC…"), @"doc.badge.plus", ^(UIAction *action) {
        [SGRLyricsSourceControl importForTrack:track];
    });
    UIStackView *tools = [[UIStackView alloc] initWithArrangedSubviews:@[search, file]];
    tools.distribution = UIStackViewDistributionFillEqually;
    tools.spacing = self.spacing;
    [self addArrangedSubview:tools];
    [self addArrangedSubview:_retry];
    for (NSString *name in @[SGLyricsOffersDidChangeNotification, SGLyricsSourceChosenNotification,
                             SGKaraokeLinesKeptNotification, SGLyricsPinDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshImport) name:SGImportedLRCDidChangeNotification object:nil];
    SGLyricsAskOffers(track);
    [self refreshImport];
    return self;
}

- (void)changed:(NSNotification *)note {
    if ([note.object isEqual:_track]) [self refresh];
}

- (void)refreshImport {
    _imported = nil;
    [self refresh];
    __weak typeof(self) weakSelf = self;
    SGImportedLRCFetch(_track, nil, nil, ^(SGLyricsResult *result) {
        SGRLyricsSourceControl *control = weakSelf;
        if (!control || !result.karaokeLines.count) return;
        control->_imported = result;
        [control refresh];
    });
}

- (void)chooseImport {
    if (!_imported) return;
    NSString *track = _track;
    SGLyricsRestoreSourceChoice(track, SGImportedLRCKey);
    SGLyricsInvalidateDelivery(track);
    SGLyricsKeepChosen(track, _imported);
    // KeepChosen publishes a picked snapshot and can synchronously settle other consumers.
    SGLyricsResult *picked = SGLyricsKeptAnswer(track);
    if (![picked isKindOfClass:SGLyricsResult.class] || ![picked.sourceChoice isEqual:SGImportedLRCKey]) return;
    if (SGKaraokeKeepSourceLines(track, picked.karaokeLines, picked))
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsSourceChosenNotification object:track];
}

- (void)refresh {
    NSString *track = _track;
    NSArray *pending;
    NSMutableDictionary *offers = [SGLyricsOffersSoFar(track, &pending) mutableCopy];
    offers[SGImportedLRCKey] = _imported;
    NSMutableArray *asking = [pending mutableCopy];
    [asking removeObject:SGImportedLRCKey];
    NSString *choice = SGLyricsChosenSource(track);
    NSString *automatic = SGL(@"settings.lyricssources.pick.automatic", @"Automatic");
    UIAction *reset = [UIAction actionWithTitle:automatic image:nil identifier:nil handler:^(UIAction *action) {
        SGLyricsChooseAutomatic(track);
    }];
    reset.state = choice ? UIMenuElementStateOff : UIMenuElementStateOn;
    reset.subtitle = choice ? SGL(@"settings.lyricssources.pick.order", @"As the order chooses") : SGLyricsCreditFor(track);
    NSMutableArray *items = [NSMutableArray arrayWithObject:reset];
    __weak typeof(self) weakSelf = self;
    for (NSString *key in SGLyricsOrder()) {
        BOOL imported = [key isEqual:SGImportedLRCKey];
        if (!offers[key] && ![asking containsObject:key] && (imported || ![key isEqual:choice])) continue;
        UIAction *pick = [UIAction actionWithTitle:SGLyricsProviderFor(key).name image:nil identifier:key handler:^(UIAction *action) {
            if (imported) [weakSelf chooseImport];
            else SGLyricsChooseSource(track, key);
        }];
        if (imported) pick.subtitle = SGImportedLRCLinkedTo(track);
        if ([key isEqual:choice]) pick.state = UIMenuElementStateOn;
        if (!offers[key]) {
            pick.attributes = UIMenuElementAttributesDisabled;
            if ([asking containsObject:key]) pick.subtitle = SGL(@"settings.lyricssources.offers.loading", @"Asking…");
        }
        [items addObject:pick];
    }
    NSString *current = choice ? SGLyricsProviderFor(choice).name : automatic;
    NSString *detail = asking.count ? SGL(@"settings.lyricssources.offers.loading", @"Asking…") :
        !offers.count && !SGKaraokeLinesForTrack(track).count ? SGL(@"settings.lyricssources.offers.empty", @"No Source Has Lyrics") : SGLyricsCreditFor(track);
    UIButtonConfiguration *config = _source.configuration;
    config.subtitle = detail.length && ![detail isEqual:current] ? [NSString stringWithFormat:@"%@ · %@", current, detail] : current;
    _source.configuration = config;
    UIMenu *menu = [UIMenu menuWithChildren:items];
    _source.menu = menu;
    [_source.contextMenuInteraction updateVisibleMenuWithBlock:^UIMenu *(UIMenu *old) { return menu; }];
    BOOL loading = SGKaraokeLooking(track);
    _retry.enabled = !loading && [track isEqual:SGKaraokePlayingTrack()];
    config = _retry.configuration;
    config.showsActivityIndicator = loading;
    _retry.configuration = config;
}
@end
