// Scenario 6 regression: real PlayerMenu.m + MenuLayout.m + ContextMenu.x + FireControl.m + PlayerLyricLine.x.
// Covers:
// - Saved menu layout predating "chapters" gains one "chapters" entry without reordering saved items.
// - Moving "chapters" to More submenu and rebuilding shows it ONLY in More and fires the current enabled
//   Chapters control once via SGRFireControl.
// - Replacing the episode with one without chapters while the menu is already open makes selecting the
//   already-built open UIAction fire NOTHING, and the next menu omits Chapters.
// - Verified English and Korean localized labels in Retrine.bundle en.lproj / ko.lproj.
// - The lit box behind a track whose menu is open in Default, Follow Accent and Custom, on plain rows, Encore cards and
//   wrapped rows, and its removal when the menu closes.
#import <UIKit/UIKit.h>
#import "../automix/editor-stubs.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Headers/SPTPlayer.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/Player/SongMenuSheet.h"
#import "Shared/Player/PlayerSettings.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Sing/Sing.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/ContextMenu/MenuSettings.h"
#import "Shared/ContextMenu/SheetMenu.h"
#import "Shared/TrackColors/TrackColors.h"
#import "Settings/SGPage.h"
#import "Shared/ContextMenu/SGRContextMenuRows.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerLyricLine.h"
#import "../player/progress-line-stub.inc"
#import "Redesigned/Lyrics/AutoTranslation.h"
#import "Redesigned/Lyrics/LyricsText.h"
#import "Redesigned/Album/Album.h"
#import "../harness-fail.h"
#import "../harness-wait.h"

@implementation SPTPlayerTrack @end
@implementation SPTPlayerState @end
@implementation SGPage @end

static int checked, failed;

static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

#import "track-releases-check.h"

// Stubs for external modules not linked into this focused menu+floating check.
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGNativeUI(void) { return NO; }
static BOOL disableJam;
BOOL SGJamDisabledAtLaunch(void) { return disableJam; }
static BOOL dropdown;
BOOL SGRedesignAvailable(void) { return !dropdown; }
SGPaneKind SGGlassPaneKind(void) { return SGPaneSystem; }
static BOOL starAdd = YES;
BOOL SGRStarAddOn(void) { return starAdd; }
BOOL SGRPlayerPageOpen(void) { return NO; }
BOOL SGRPlayerOverlayFaded(UIView *view) { return NO; }
BOOL SGRPlayerTwoColumns(void) { return NO; }
BOOL SGRPlayerMotionShowing(void) { return NO; }
UIAction *SGRPlayerSkinDeviceItem(void) { return nil; }
static __weak UIWindow *landscapeWindow;
static __weak UIView *playerView, *videoAnchor;
BOOL SGRIsLandscapePlayer(UIWindow *window) { return window && window == landscapeWindow; }
UIView *SGRPlayerSpotifyView(void) { return playerView; }
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *c in root.subviews) {
        UIView *f = SGRFindByIdentifier(c, identifier, cacheKey);
        if (f) return f;
    }
    return nil;
}
void SGRPlayerHoldMargin(UIView *view, CGFloat inset) {}
void SGRPlayerEmptyStripIn(UIView *host) {}
UIView *SGRPlayerShowingCover(void) { return nil; }
UIView *SGRPlayerCoverList(void) { return nil; }
CGRect SGRPlayerNormalCover(UIView *host, UIView *tilt, CGFloat maxSide) { return CGRectNull; }
void SGRPlayerReserveCover(UIView *tilt, CGFloat reserve, BOOL animated) {}
BOOL SGRPlayerReservingCover(void) { return NO; }
void SGRPlayerToggleLyrics(void) {}
void SGRPlayerLyricsChanged(void) {}
BOOL SGRPlayerTitleSetVideoSwitch(UIControl *control, BOOL videoActive, BOOL (^onTap)(void)) { return NO; }
void SGRPlayerTitleSetFloatingObserver(void (^observer)(void)) {}
void SGPresentDark(UIViewController *controller) {}
UIColor *SGRAccentColor(void) { return nil; }
// SGRAccent.x is not built (appearance-accent checks its literal colors): the color in effect, as Follow Accent reads
// it, and the color as asked for.
static NSInteger accentRGB = 0x1ED760;
NSInteger SGRAccentRGB(void) { return accentRGB; }
UIColor *SGRAccentLiteralColor(NSInteger rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:alpha];
}
void SGRBackdropInkObserve(UIView *view, void (^changed)(void)) {}
UIColor *SGRInkFor(UIView *view, CGFloat alpha, CGFloat lightAlpha, BOOL *plusL) {
    if (plusL) *plusL = NO;
    return [UIColor colorWithWhite:1 alpha:alpha];
}
UIColor *SGRInkPlainColor(UIView *view, CGFloat floorAlpha, CGFloat add) { return [UIColor colorWithWhite:1 alpha:floorAlpha]; }

@interface MockTrack : SPTPlayerTrack
@property (nonatomic, strong) id mockURI;
@property (nonatomic, copy) NSString *mockUID;
@end
@implementation MockTrack
- (id)URI { return self.mockURI; }
- (NSString *)UID { return self.mockUID; }
- (NSString *)artistName { return @"Artist"; }
- (NSString *)trackTitle { return @"Player title"; }
- (NSDictionary *)metadata { return @{@"album_title": @"Record", @"artist_name": @"Artist", @"artist_name:1": @"Guest"}; }
@end

@interface MockState : SPTPlayerState
@property (nonatomic, strong) MockTrack *mockTrack;
@end
@implementation MockState
- (SPTPlayerTrack *)track { return self.mockTrack; }
@end

static MockState *gState;
static MockTrack *gTrack;

@interface SGCustomVideo : NSObject
@end
@implementation SGCustomVideo
+ (instancetype)shared { return [self new]; }
- (UIMenu *)menuFrom:(UIView *)anchor sheet:(UIViewController *)sheet {
    videoAnchor = anchor;
    if (![gTrack.mockURI hasPrefix:@"spotify:track:"]) return nil;
    return [UIMenu menuWithTitle:@"Music Video" image:nil identifier:@"customVideo" options:0
        children:@[[UIAction actionWithTitle:@"Watch" image:nil identifier:nil handler:^(UIAction *action) {}]]];
}
@end

// PlayerMenu.m external dependencies.
SPTPlayerState *SGPlayerState(void) { return gState; }
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSString.class] ? uri : nil; }
double SGPlayerSpeed(void) { return 1.0; }
BOOL SGPlayerSpeedAllowed(void) { return YES; }
void SGSetPlayerSpeed(double speed) {}
void SGPlayerShowSpeedPitchPanel(UIView *from) {}
NSString *const SGDJMark = @"spotify:internal:vitrine-dj:";
id SGPlayer(void) { return nil; }
BOOL SGSingMenuOffered(void) { return NO; }
BOOL SGSingOn(void) { return NO; }
SGSingState SGSingCurrentState(void) { return SGSingStateOff; }
NSString *SGSingStatusText(void) { return @"Off"; }
UIViewController *SGKaraokePanelController(void) { return [UIViewController new]; }
float SGPlayerPitch(void) { return 0; }
void SGSetPlayerPitch(float semitones) {}
BOOL SGPlayerPitchAvailable(void) { return NO; }
BOOL SGPlayerPitchFollowsSpeed(void) { return YES; }
BOOL SGSetPlayerPitchFollowsSpeed(BOOL follows) { return YES; }
float SGPlayerReverb(void) { return 0; }
void SGPlayerSetReverb(float amount) {}
BOOL SGPlayerMenuOffersAnimatedArtwork(void) { return NO; }
BOOL SGSponsorBlockContributeAvailable(void) { return NO; }
void SGSponsorBlockShowContribute(void) {}
BOOL SGPlayerMenuAnimatedArtwork(void) { return NO; }
void SGPlayerMenuSetAnimatedArtwork(BOOL on) {}
void SGPlayerMenuMarkPlayers(void) {}
static BOOL playerSheet, classified;
BOOL SGPlayerMenuIsPlayers(UIViewController *menu) { classified = YES; return playerSheet; }
BOOL SGLocalFileIs(NSString *uri) { return NO; }
NSDictionary *SGLocalFileInfo(NSString *uri) { return nil; }
@implementation SGSongMenuModel
+ (id)model:(id)sheet { return [sheet respondsToSelector:@selector(uri)] ? sheet : nil; }
@end
BOOL SGLyricsEnabled(void) { return NO; }
NSString *SGKaraokePlayingTrack(void) { return nil; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) { return nil; }
NSInteger SGKaraokePositionMs(void) { return 0; }
NSInteger SGKaraokeDelayMs(void) { return 0; }
void SGLyricsLoadTranslation(NSString *track, NSString *language, NSArray<SGKaraokeLine *> *lines,
                             BOOL (^current)(void), void (^done)(void)) {}
BOOL SGRAutoTranslationShowsLine(NSString *trackID, NSArray<SGKaraokeLine *> *lines) { return NO; }
NSString *SGRLyricsDisplayText(SGKaraokeLine *line) { return @""; }
CGFloat SGRLyricsTranslationSizeFactor(void) { return 0.7; }
UIFontWeight SGRLyricsTranslationWeight(void) { return UIFontWeightMedium; }
CGFloat SGRLyricsTranslationBrightness(void) { return 0.8; }
NSNotificationName const SGKaraokeLinesKeptNotification = @"ch.karaoke";
NSNotificationName const SGLyricsTranslationSettingsDidChangeNotification = @"ch.trSettings";
NSNotificationName const SGLyricsTranslationDidChangeNotification = @"ch.trChanged";
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"ch.speed";
NSNotificationName const SGLyricsOffersDidChangeNotification = @"ch.offers";
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"ch.offsets";
NSNotificationName const SGLyricsTranslationSavedNotification = @"ch.trSaved";
NSNotificationName const SGLyricsTranslationsDidChangeNotification = @"ch.trsChanged";
NSNotificationName const SGRLyricsTextDidChangeNotification = @"ch.textChanged";
NSNotificationName const SGRQueueSheetPlacedNotification = @"ch.queuePlaced";
NSNotificationName const SGRTranslationNotification = @"ch.translation";
void SGAddPlayerStateObserver(id observer) {}
NSString *SGLyricsGeminiLanguage(void) { return @"en"; }
UIFontWeight SGRLyricsTextFontWeight(NSInteger weight) { return UIFontWeightSemibold; }
SGRLyricsTextLook SGRLyricsTextLookOf(SGRLyricsText text) { return (SGRLyricsTextLook){100, 1, 100}; }
void SGRPlayerMotionLineMoved(void) {}
void SGRPlayerOpenPreviewLyrics(UIView *preview) {}
void SGRShowLyricsSync(NSString *track) {}
NSArray<NSString *> *SGLyricsOrder(void) { return @[]; }
SGLyricsProvider *SGLyricsProviderFor(NSString *key) { return nil; }
NSString *SGLyricsCreditFor(NSString *trackID) { return nil; }
NSString *SGLyricsChosenSource(NSString *trackID) { return nil; }
NSDictionary<NSString *, SGLyricsResult *> *SGLyricsOffersSoFar(NSString *trackID, NSArray<NSString *> **asking) { return @{}; }
NSDictionary<NSString *, NSString *> *SGLyricsOffersUnanswered(NSString *trackID) { return @{}; }
BOOL SGLyricsIsAnotherSong(NSString *trackID, SGLyricsResult *result) { return NO; }
void SGLyricsChooseSource(NSString *trackID, NSString *key) {}
void SGLyricsChooseAutomatic(NSString *trackID) {}
void SGLyricsAskOffers(NSString *trackID) {}
NSInteger SGRPlayerBackground(void) { return 0; }
NSArray *SGRPlayerPrimaryBackgroundNames(void) { return @[@"Still"]; }
NSArray *SGRVisualiserStyleIDs(void) { return @[]; }
NSArray *SGRVisualiserStyleNames(void) { return @[]; }
NSString *SGRVisualiserStyle(void) { return @""; }
dispatch_block_t SGRPlayerBackgroundPresentation(UIView *anchor, BOOL (^current)(UIView *)) { return ^{}; }
BOOL SGSingOSSupported(void) { return NO; }
dispatch_block_t SGRPlayerSingStagePresentation(UIView *anchor, BOOL (^current)(UIView *)) { return ^{}; }
NSString *SGRPlayerSingStageMenuSubtitle(void) { return @"Off"; }
NSString *SGDSPSummary(void) { return nil; }
void SGDSPShowSettingsSheet(UIView *from) {}
UIAction *SGRLyricsSearchAction(NSString *trackID) { return nil; }
void SGRShareSongCard(UIView *source) {}
NSString *SGLyricsPiPMenuTitle(void) { return @"PiP"; }
void SGLyricsPiPToggle(UIView *from) {}
UIMenu *SGRLyricsStyleMenu(NSString *title) { return [UIMenu menuWithTitle:title ?: @"" children:@[]]; }
void SGRPlayerShowQueue(UIView *from, BOOL fromBar) {}
void SGAlbumQueueInstall(UIViewController *menu) {}
void SGArtistProfileInstall(UIViewController *menu) {}
void SGFolderMenuInstall(UIViewController *menu) {}
void SGStatsMenuInstall(UIViewController *menu) {}
UIView *SGFolderMenuSource(UIViewController *menu) { return nil; }
SGRMirrorButton *SGRPinnedMoreRecentButton(void) { return nil; }
void SGRPresentBulkTranslation(UIViewController *presenter, NSString *uri) {}
static NSString *shownColors;
void SGShowTrackColors(UIViewController *presenter, NSString *uri) { shownColors = uri; }
void SGRPinnedMoreTaken(void) {}
void SGRGlassGroupMenuOpened(UIView *source, id<UIContextMenuInteractionAnimating> animator) {}
void SGRGlassGroupDropdownOpened(UIView *source, void (*hold)(UIView *, BOOL)) {}
void SGRHideDropdownPeer(UIView *peer, BOOL hide) {}
void SGRGlassGroupMenuClosed(UIView *source) {}
static UIMenu *displayedMenu;
static __weak UIControl *dropdownSource;
static dispatch_block_t dropdownEnded;
UIControl *SGRDropdownSource(UIWindow *window) { return dropdownSource.window == window ? dropdownSource : nil; }
void SGRDropdownInterrupt(UIWindow *window) {
    if (!SGRDropdownSource(window)) return;
    dispatch_block_t ended = dropdownEnded;
    dropdownEnded = nil;
    dropdownSource = nil;
    displayedMenu = nil;
    ended();
}
BOOL SGRDropdownPresent(UIControl *anchor, UIView *trigger, UIMenu *menu, dispatch_block_t ended) {
    if (!dropdown) return NO;
    SGRDropdownInterrupt(anchor.window);
    dropdownSource = anchor;
    dropdownEnded = ended;
    displayedMenu = menu;
    return YES;
}
void SGRDropdownReturnFocus(UIView *trigger) {}
void SGRDropdownUpdate(UIControl *anchor, UIMenu *menu) { displayedMenu = menu; }
void SGRDropdownDismissFrom(UIView *anchor) { if (anchor == dropdownSource) SGRDropdownInterrupt(anchor.window); }
NSArray<UIMenuElement *> *SGRAlbumCoverMenuItems(UIViewController *sheet) { return @[]; }

@interface _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView : UIView @end
@implementation _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView @end
@interface _TtC19NowPlaying_ViewImpl24NowPlayingViewController : UIViewController @end
@implementation _TtC19NowPlaying_ViewImpl24NowPlayingViewController @end
@interface _TtC20NowPlaying_ModesImpl20FloatingElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl20FloatingElementsUnit @end

@interface SGRMenuSession : NSObject
@property (nonatomic, copy) NSString *song, *kind;
@property (nonatomic, copy) NSString *pageLayoutKey;
@property (nonatomic, copy) NSString *pageURI;
@property (nonatomic) BOOL direct;
@property (nonatomic) BOOL displayed;
@property (nonatomic, weak) UIControl *spotify;
@property (nonatomic, weak) UIViewController *presented;
- (void)present;
- (void)shown;
- (void)requestSheet;
- (UIDeferredMenuElement *)deferredRows;
- (void)menuEnded;
- (void)waitForRowsNamed:(NSString *)name requestSheet:(BOOL)request then:(dispatch_block_t)pick;
@property (nonatomic, copy) SGRMenuItems items;
@property (nonatomic, copy) dispatch_block_t pick;
- (UIMenu *)menu;
- (UIMenu *)menuWithRows:(NSArray<UIMenuElement *> *)rows;
- (NSArray *)modRows:(NSArray *)controls;
- (NSArray *)unavailable;
- (void)rowsChanged;
- (void)hide;
- (NSArray *)rowElements;
- (NSArray *)arrangeRows:(NSArray *)rows slots:(NSMutableDictionary *)slots;
- (UIMenu *)visibleMenu:(UIMenu *)visible withRows:(NSArray *)rows;
- (void)storeRows;
- (void)matchQuick;
- (void)completeRowWaiters;
@end
#import "deferred-provider.h"

@interface TestPlayerSession : SGRMenuSession
@property (nonatomic, strong) SGRSheetRow *fired;
@property (nonatomic) BOOL sheetShown;
@end
@implementation TestPlayerSession
- (void)requestSheet {}
- (void)fire:(SGRSheetRow *)row { self.fired = row; }
- (void)reveal { self.sheetShown = YES; }
@end

@interface SGRMenuAnchor : UIButton
@property (nonatomic, strong) SGRMenuSession *session;
- (void)beginSession;
- (BOOL)openDropdown;
@end

@interface ChaptersButton : UIButton
@property (nonatomic) NSUInteger fires;
@end
@implementation ChaptersButton
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.9];
    [self addTarget:self action:@selector(onFire) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)onFire { self.fires++; }
@end

@interface SGInjectedControl : UIControl @end
@implementation SGInjectedControl @end

static UIAction *findAction(NSArray<UIMenuElement *> *elements, NSString *identifier) {
    for (UIMenuElement *el in elements) {
        if ([el isKindOfClass:UIAction.class] && [((UIAction *)el).identifier isEqualToString:identifier]) return (UIAction *)el;
        if ([el isKindOfClass:UIMenu.class] && (((UIMenu *)el).options & UIMenuOptionsDisplayInline)) {
            UIAction *nested = findAction(((UIMenu *)el).children, identifier);
            if (nested) return nested;
        }
    }
    return nil;
}

static UIMenu *findSubmenu(NSArray<UIMenuElement *> *elements, NSString *title) {
    for (UIMenuElement *el in elements) {
        if ([el isKindOfClass:UIMenu.class]) {
            UIMenu *m = (UIMenu *)el;
            if (!((m.options & UIMenuOptionsDisplayInline)) && [m.title isEqualToString:title]) return m;
            if (m.options & UIMenuOptionsDisplayInline) {
                UIMenu *nested = findSubmenu(m.children, title);
                if (nested) return nested;
            }
        }
    }
    return nil;
}

static void invokeAction(UIAction *action) {
    // UIAction's performWithSender:target: invokes its real handler block on UIKit.
    SEL sel = NSSelectorFromString(@"performWithSender:target:");
    if ([action respondsToSelector:sel]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(action, sel, nil, nil);
    }
}

static UIMenu *buildMenuForMoreButton(UIButton *moreButton) {
    if (!moreButton) return nil;
    SGRMenuAnchor *anchor = (SGRMenuAnchor *)moreButton;
    [anchor beginSession];
    [anchor.session menu];
    return [anchor.session menuWithRows:@[]];
}

static UITableViewController *editor(void) {
    UITableViewController *page = (UITableViewController *)SGRMenuSettingsPage(SGRKeyPlayerMenuLayout, @"Player menu");
    [page loadViewIfNeeded];
    return page;
}

static NSArray *editorTitles(UITableViewController *page, NSInteger section) {
    UITableView *table = page.tableView;
    NSMutableArray *titles = [NSMutableArray array];
    for (NSInteger row = 0; row < [table.dataSource tableView:table numberOfRowsInSection:section]; row++) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
        UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
        [titles addObject:((UIListContentConfiguration *)cell.contentConfiguration).text ?: @""];
    }
    return titles;
}

static NSArray *actionTitles(NSArray *elements) {
    NSMutableArray *titles = [NSMutableArray array];
    for (UIMenuElement *item in elements) {
        if ([item isKindOfClass:UIAction.class]) [titles addObject:item.title];
        else if ([item isKindOfClass:UIMenu.class]) [titles addObjectsFromArray:actionTitles(((UIMenu *)item).children)];
    }
    return titles;
}

static SGRSheetRow *liveRow(NSString *title, NSString *identifier) {
    SGRSheetRow *row = [SGRSheetRow new];
    row.title = title;
    row.identifier = identifier;
    row.enabled = YES;
    return row;
}

static NSMutableArray<dispatch_block_t> *deadlines;
void menuAfter(dispatch_time_t time, dispatch_queue_t queue, dispatch_block_t block) {
    if (deadlines) [deadlines addObject:block];
    else dispatch_after(time, queue, block);
}

static void checkAbandonedPage(void) {
    SGRMenuSession *page = [SGRMenuSession new];
    __attribute__((objc_precise_lifetime)) UIViewController *sheet = [UIViewController new];
    page.presented = sheet;
    MenuProvider provider = deferredProvider(page);
    __block NSUInteger before = 0, after = 0;
    provider(^(NSArray *rows) { before++; });
    check(!before, @"page provider waits while presentation is still possible");
    [page present];
    check(before == 1, @"losing the page anchor releases the pending provider on reveal");
    provider(^(NSArray *rows) { after++; });
    check(after == 1, @"a provider requested after reveal completes immediately");
    [page setValue:@[@[liveRow(@"Credits", @"39")]] forKey:@"groups"];
    [page completeRowWaiters];
    [page menuEnded];
    check(before == 1 && after == 1, @"late page rows and dismissal cannot repeat either completion");
}

static void checkDeferredRows(dispatch_block_t done) {
    deadlines = [NSMutableArray array];
    UIControl *spotify = [UIControl new];
    UIView *host = [UIView new];
    SGRMenuAnchor *front = (id)SGRSystemMenuButtonIn(host, spotify, nil, nil, nil);
    [front beginSession];
    SGRMenuSession *first = front.session;
    __block NSUInteger replaced = 0, cancelled = 0, picks = 0;
    MenuProvider provider = deferredProvider(first);
    provider(^(NSArray *rows) { replaced++; });
    provider(^(NSArray *rows) { replaced++; });
    [front beginSession];
    check(replaced == 2, @"replacing the configuration releases both deferred elements");
    SGRMenuSession *second = front.session;
    deferredProvider(second)(^(NSArray *rows) { cancelled++; });
    [second waitForRowsNamed:@"Credits" requestSheet:NO then:^{ picks++; }];
    [second menuEnded];
    check(cancelled == 1 && !picks, @"dismissal completes the element without prematurely firing a pending pick");
    [second completeRowWaiters];
    [first completeRowWaiters];
    check(picks == 1 && cancelled == 1 && replaced == 2, @"late rows release only the pending pick");

    [deadlines removeAllObjects];
    [front beginSession];
    SGRMenuSession *sync = front.session;
    sync.displayed = YES;
    __block NSUInteger live = 0;
    [spotify addAction:[UIAction actionWithHandler:^(UIAction *action) {
        check(deadlines.count != 0, @"the sheet fallback is armed when Spotify handles the tap");
        [sync setValue:@[@[liveRow(@"Credits", @"39")]] forKey:@"groups"];
        [sync completeRowWaiters];
    }] forControlEvents:UIControlEventTouchUpInside];
    deferredProvider(sync)(^(NSArray *rows) {
        live++;
        check([actionTitles(rows) isEqual:@[@"Credits"]], @"the deferred element receives live Credits");
    });
    check(live == 1, @"synchronously delivered Spotify rows complete with live actions");
    for (dispatch_block_t block in deadlines.copy) block();
    check(live == 1, @"the request deadline does not repeat the synchronous completion");

    [front beginSession];
    [deadlines removeAllObjects];
    __block NSUInteger expired = 0;
    ChaptersButton *button = [ChaptersButton new];
    SGRMenuSession *late = front.session;
    late.spotify = button;
    deferredProvider(late)(^(NSArray *rows) {
        expired++;
        check([actionTitles(rows) isEqual:@[@"Spotify's options did not load"]], @"missing display supplies the unavailable action");
    });
    check(!expired && !button.fires, @"building the menu waits for display without firing Spotify");
    for (dispatch_block_t block in deadlines.copy) block();
    check(expired == 1 && !button.fires, @"missing willDisplay ends the loading row without opening a sheet");
    [late shown];
    check(!button.fires, @"late display still gives UIKit its first turn");
    dispatch_async(dispatch_get_main_queue(), ^{
        check(button.fires == 1, @"late display requests Spotify's sheet on the next turn");
        [late setValue:@[@[liveRow(@"Credits", @"39")]] forKey:@"groups"];
        [late completeRowWaiters];
        for (dispatch_block_t block in deadlines.copy) block();
        check(expired == 1, @"late display and live rows do not repeat the expired completion");
        deadlines = nil;
        // The sheet checks pump the run loop for metadata replies delivered on the main queue.
        [NSRunLoop.mainRunLoop performBlock:done];
    });
}

static void checkSpotifyOptions(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *track = @"spotifyglass.redesign.player.menuRows.track";
    for (NSString *key in @[track, SGRKeyPlayerMenuCatalog, SGRKeyPlayerMenuLayout]) [prefs removeObjectForKey:key];
    UITableViewController *page = editor();
    check([[page.tableView.dataSource tableView:page.tableView titleForFooterInSection:1] containsString:@"⋯"]
          && [editorTitles(page, 0) containsObject:@"Spotify options"], @"empty editor explains song menu discovery");
    NSArray *original = SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)[@"main"];
    NSArray *titles = editorTitles(page, 0);
    check([titles.lastObject isEqual:@"Lyrics Line"], @"the player editor lists Lyrics Line in its default trailing slot");
    NSIndexPath *firstMore = [NSIndexPath indexPathForRow:0 inSection:1];
    [page.tableView.dataSource tableView:page.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:titles.count - 1 inSection:0]
                             toIndexPath:firstMore];
    check([editorTitles(editor(), 1) isEqual:@[@"Lyrics Line"]], @"Lyrics Line reopens in More");
    [page.tableView.dataSource tableView:page.tableView moveRowAtIndexPath:firstMore toIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]];
    check([editorTitles(editor(), 2) isEqual:@[@"Lyrics Line"]] &&
          SGRMenuLayoutValid(SGRKeyPlayerMenuLayout, [prefs dictionaryForKey:SGRKeyPlayerMenuLayout]),
          @"hidden Lyrics Line persists as a valid player layout");
    [prefs setObject:@{@"main": original, @"more": @[@"spotify.id:99", @"spotify.title:Concerts"]}
              forKey:SGRKeyPlayerMenuLayout];
    check(!SGRMenuLayoutIsDefault(SGRKeyPlayerMenuLayout, SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)) &&
          [editorTitles(editor(), 1) isEqual:@[@"Spotify option (99)", @"Concerts"]], @"backup-only options have labels and count as customized");
    [prefs setObject:@{@"main": @[@"spotify.id:39", @"spotify.id:39", @42, @"spotify.id:0", @"spotify.id:7",
                                  @"spotify.id:Components.UI.ContextMenuRow", @"spotify.title: ", @"spotify.id:", @"other"],
                       @"more": @[@"spotify.id:39", @"spotify.title:Code"]} forKey:SGRKeyPlayerMenuLayout];
    check([SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)[@"main"] isEqual:[@[@"spotify.id:39"] arrayByAddingObjectsFromArray:original]]
          && [SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)[@"more"] isEqual:@[@"spotify.title:Code"]], @"main wins; malformed, reserved and unknown keys dropped");
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
    [prefs setObject:@[@[@{@"title": @"View song credits", @"identifier": @"39"},
                        @{@"title": @"Explore SongDNA", @"identifier": @"86"},
                        @{@"title": @"Show Spotify Code", @"identifier": @"Components.UI.ContextMenuRow"}]] forKey:track];
    check([editorTitles(editor(), 0) containsObject:@"Explore SongDNA"] && SGRMenuLayoutIsDefault(SGRKeyPlayerMenuLayout, SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout))
          && ![prefs objectForKey:SGRKeyPlayerMenuLayout], @"bootstrap from old track cache does not customize defaults");
    NSDictionary *legacy = @{@"more": @[@"spotify"]};
    [prefs setObject:legacy forKey:SGRKeyPlayerMenuLayout];
    page = editor();
    check([editorTitles(page, 1) isEqual:@[@"View song credits", @"Explore SongDNA", @"Show Spotify Code", @"Other Spotify options"]]
          && [[prefs dictionaryForKey:SGRKeyPlayerMenuLayout] isEqual:legacy], @"new options follow saved Spotify slot without rewriting it");
    for (NSInteger index = 0; index < 2; index++)
        [page.tableView.dataSource tableView:page.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]
                                 toIndexPath:[NSIndexPath indexPathForRow:index inSection:0]];
    check([SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)[@"more"] isEqual:@[@"spotify.title:Show Spotify Code", @"spotify"]], @"drag promotions retain title-only More placement");
    TestPlayerSession *session = [TestPlayerSession new];
    session.direct = YES;
    session.items = ^NSArray *(UIButton *button) {
        return @[[UIAction actionWithTitle:@"Sound" image:nil identifier:@"sound" handler:^(UIAction *action) {}]];
    };
    NSArray *cached = [prefs arrayForKey:track];
    [prefs setObject:[cached arrayByAddingObject:@[@{@"title": @"Lyrics • Off", @"identifier": @"28"},
                                                   @{@"title": @"Old", @"identifier": @"44"}]] forKey:track];
    UIMenu *menu = [session menu];
    UIMenu *more = findSubmenu(menu.children, @"More");
    check([actionTitles(more.children) isEqual:@[@"Show Spotify Code", @"Lyrics • Off", @"Old"]]
          && [findAction(menu.children, @"spotify.id:39").title isEqual:@"View song credits"]
          && [findAction(menu.children, @"spotify.id:86").title isEqual:@"Explore SongDNA"], @"cached promoted options outside More");
    UIAction *old = findAction(more.children, @"spotify.id:44");
    invokeAction(findAction(more.children, @"spotify.id:28"));
    if (session.pick) session.pick();
    SGRSheetRow *lyrics = liveRow(@"Lyrics • On", @"28");
    SGRSheetRow *dna = liveRow(@"Explore SongDNA", @"86");
    dna.enabled = NO;
    [session setValue:@[@[lyrics, liveRow(@"Show Spotify Code", nil), dna],
                        @[liveRow(@"View song credits", @"39"), liveRow(@"Go to album", @"36")]] forKey:@"groups"];
    [session completeRowWaiters];
    check(session.fired == lyrics, @"cached Lyrics Off waits and fires live Lyrics On by stable ID");
    session.fired = nil;
    invokeAction(old);
    if (session.pick) session.pick();
    check(!session.fired && session.sheetShown, @"missing cached option reveals sheet instead of firing another row");
    [session storeRows];
    NSArray *live = [session rowElements];
    UIMenu *updated = [session visibleMenu:menu withRows:live];
    check([actionTitles(updated.children) isEqual:@[@"View song credits", @"Explore SongDNA", @"Sound", @"Show Spotify Code", @"Lyrics • On", @"Go to album"]]
          && (findAction(updated.children, @"spotify.id:86").attributes & UIMenuElementAttributesDisabled),
          @"live promotions precede built-ins once and preserve disabled state");
    check([actionTitles([session visibleMenu:more withRows:live].children) isEqual:@[@"Show Spotify Code", @"Lyrics • On", @"Go to album"]],
          @"open More refresh keeps unplaced rows but drops stale rows");
    check([actionTitles([session arrangeRows:live slots:nil]) isEqual:@[@"Lyrics • On", @"Go to album"]], @"deferred catch-all omits all placed actions");
    [session setValue:@[@[lyrics]] forKey:@"groups"];
    check([actionTitles([session menu].children) isEqual:@[@"Sound", @"Lyrics • On"]], @"unavailable promotions disappear on another track");
    SGRRecordMenuRows(SGRKeyPlayerMenuLayout, @[@[@{@"title": @"Lyrics • Off", @"identifier": @"28"},
                                @{@"title": @"Concerts", @"identifier": @"0"}, @{@"title": @" A ", @"identifier": @"42"}],
                              @[@{@"title": @"B", @"identifier": @"42"}, @{@"title": @"Share", @"identifier": @"9"},
                                @{@"title": @"Queue", @"identifier": @"11"}, @{@"title": @"Playlist", @"identifier": @"19"},
                                @{@"title": @"Save", @"identifier": @"18"}, @{@"title": @"Hide", @"identifier": @"7"}]]);
    check([editorTitles(editor(), 1) isEqual:@[@"Show Spotify Code", @"Lyrics • Off", @"Old", @"Go to album", @"Concerts", @"A", @"B", @"Other Spotify options"]],
          @"live titles update in place; generic and duplicate IDs retain separate titles; quick and lead items excluded");
    UIBarButtonItem *reset = page.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:reset.action to:reset.target from:reset forEvent:nil];
    check(![prefs objectForKey:SGRKeyPlayerMenuLayout] && SGRMenuLayoutIsDefault(SGRKeyPlayerMenuLayout, SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout))
          && [editorTitles(page, 0) containsObject:@"Concerts"] && !editorTitles(page, 1).count, @"reset restores default while retaining catalog");
    [prefs removeObjectForKey:track];
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
}

static void checkSpotifyIDShift(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSDictionary *old = @{@"title": @"가사 • 꺼짐", @"identifier": @"28"};
    NSDictionary *current = @{@"title": @" 가사 • 꺼짐 ", @"identifier": @"114"};
    SGRRecordMenuRows(SGRKeyPlayerMenuLayout, @[@[@{@"title": @"SongDNA", @"identifier": @"86"}, old,
                                @{@"title": @"Credits", @"identifier": @"39"}]]);
    [prefs setObject:@{@"main": @[@"spotify"], @"more": @[@"sound", @"spotify.id:28", @"queue"]}
              forKey:SGRKeyPlayerMenuLayout];
    SGRRecordMenuRows(SGRKeyPlayerMenuLayout, @[@[current]]);
    check([[[prefs arrayForKey:SGRKeyPlayerMenuCatalog] valueForKey:@"key"]
           isEqual:@[@"spotify.id:86", @"spotify.id:114", @"spotify.id:39"]],
          @"Lyrics 28 to 114 replaces the stale catalog entry in place");
    check([[prefs dictionaryForKey:SGRKeyPlayerMenuLayout]
           isEqual:@{@"main": @[@"spotify"], @"more": @[@"sound", @"spotify.id:114", @"queue"]}],
          @"Lyrics keeps its saved More position without rewriting neighboring items");
    UITableViewController *page = editor();
    check(![editorTitles(page, 0) containsObject:@"가사 • 꺼짐"] &&
          [editorTitles(page, 1) isEqual:@[@"Speed, Pitch & Reverb", @"가사 • 꺼짐", @"Playing Next"]],
          @"editor lists the shifted Lyrics option only once");
    SGRRecordMenuRows(SGRKeyPlayerMenuLayout, @[@[old], @[current]]);
    check([[[prefs arrayForKey:SGRKeyPlayerMenuCatalog] valueForKey:@"key"]
           isEqual:@[@"spotify.id:86", @"spotify.id:114", @"spotify.id:39", @"spotify.id:28"]],
          @"same-title actions in separate groups of one sheet remain distinct");
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
}

static TestPlayerSession *playerSession(void) {
    TestPlayerSession *session = [TestPlayerSession new];
    session.direct = YES;
    session.items = ^NSArray *(UIButton *button) { return @[]; };
    return session;
}

static void checkJamCache(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *track = SGRKeyPlayerMenuRows @".track";
    [prefs setObject:@[@[@{@"title": @"Jam 시작하기"}]] forKey:track];
    check([actionTitles([playerSession() menu].children) containsObject:@"Jam 시작하기"], @"Jam available by default");
    disableJam = YES;
    TestPlayerSession *session = playerSession();
    check(![actionTitles([session menu].children) containsObject:@"Jam 시작하기"], @"no stale Jam action before Spotify supplies rows");
    SGRSheetRow *connect = liveRow(@"기기에 연결", @"42");
    [session setValue:@[@[connect]] forKey:@"groups"];
    [session storeRows];
    TestPlayerSession *next = playerSession();
    UIMenu *menu = [next menu];
    UIAction *action = findAction(menu.children, @"spotify.id:42");
    invokeAction(action);
    if (next.pick) next.pick();
    [next setValue:@[@[connect]] forKey:@"groups"];
    [next completeRowWaiters];
    check([action.title isEqual:@"기기에 연결"] && next.fired == connect && ![actionTitles(menu.children) containsObject:@"Jam 시작하기"],
          @"Connect still fires without Jam on the next menu");
    disableJam = NO;
    [prefs removeObjectForKey:track];
    [prefs removeObjectForKey:SGRKeyPlayerMenuRows @".withoutJam.track"];
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
}

static void checkCachedIdentity(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *track = SGRKeyPlayerMenuRows @".track";
    [prefs setObject:@[@[@{@"title": @"Same", @"identifier": @"39"}],
                       @[@{@"title": @"Same", @"identifier": @"86"}]] forKey:track];
    SGRSheetRow *first = liveRow(@"Same", @"39"), *second = liveRow(@"Same", @"86");
    for (SGRSheetRow *selected in @[first, second]) {
        TestPlayerSession *session = playerSession();
        NSString *key = [@"spotify.id:" stringByAppendingString:selected.identifier];
        invokeAction(findAction([session menu].children, key));
        if (session.pick) session.pick();
        [session setValue:@[@[first, second]] forKey:@"groups"];
        [session completeRowWaiters];
        check(session.fired == selected && !session.sheetShown,
              [NSString stringWithFormat:@"cached same-title pick fires only %@", key]);
        session = playerSession();
        invokeAction(findAction([session menu].children, key));
        if (session.pick) session.pick();
        [session setValue:@[@[selected == first ? second : first, liveRow(@"Unrelated", selected.identifier)]] forKey:@"groups"];
        [session completeRowWaiters];
        check(!session.fired && session.sheetShown,
              [NSString stringWithFormat:@"missing %@ rejects both same-title sibling and reused ID", key]);
    }
    [prefs removeObjectForKey:track];
}

static void checkOpenMigration(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *track = SGRKeyPlayerMenuRows @".track";
    [prefs setObject:@[@[@{@"title": @"Lyrics • Off", @"identifier": @"28"}]] forKey:track];
    [prefs setObject:@{@"main": @[@"spotify.id:28"], @"more": @[@"spotify"]} forKey:SGRKeyPlayerMenuLayout];
    TestPlayerSession *session = playerSession();
    UIMenu *cached = [session menu];
    check(findAction(cached.children, @"spotify.id:28") != nil, @"cached Lyrics starts promoted in Main");
    [session setValue:@[@[liveRow(@"Credits", @"39"), liveRow(@"Lyrics • Off", @"114")]] forKey:@"groups"];
    [session storeRows];
    NSArray *live = [session rowElements];
    UIMenu *visible = [session visibleMenu:cached withRows:live];
    for (UIMenu *menu in @[visible, [session menuWithRows:live]]) {
        check(findAction(menu.children, @"spotify.id:114") &&
              [actionTitles(menu.children) isEqual:@[@"Lyrics • Off", @"Credits"]] &&
              [actionTitles(findSubmenu(menu.children, @"More").children) isEqual:@[@"Credits"]],
              [NSString stringWithFormat:@"%@ refresh keeps migrated Lyrics once in Main and only Credits in More",
               menu == visible ? @"UIKit" : @"dropdown"]);
    }
    [prefs removeObjectForKey:track];
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
}

static void checkSharedIdentifier(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    SGRSheetRow *a = liveRow(@"A", @"42"), *b = liveRow(@"B", @"42");
    SGRRecordMenuRows(SGRKeyPlayerMenuLayout, @[@[@{@"title": @"A", @"identifier": @"42"}, @{@"title": @"B", @"identifier": @"42"}]]);
    [prefs setObject:@{@"main": @[@"spotify.title:A"], @"more": @[@"spotify.title:B", @"spotify"]}
              forKey:SGRKeyPlayerMenuLayout];
    for (NSArray *sheet in @[@[a, b], @[b], @[a]]) {
        TestPlayerSession *session = playerSession();
        [session menu];
        [session setValue:@[sheet] forKey:@"groups"];
        [session storeRows];
        UIMenu *live = [session menuWithRows:[session rowElements]];
        for (UIMenu *menu in @[live, [playerSession() menu]]) {
            NSArray *titles = actionTitles(menu.children);
            check((findAction(menu.children, @"spotify.title:A") != nil) == [sheet containsObject:a] &&
                  [[titles filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF IN %@", @[@"A", @"B"]]]
                   isEqual:[sheet valueForKey:@"title"]] &&
                  [actionTitles(findSubmenu(menu.children, @"More").children) isEqual:([sheet containsObject:b] ? @[@"B"] : @[])],
                  [NSString stringWithFormat:@"%@ shared-ID sheet %@ retains separate slots", menu == live ? @"live" : @"cached",
                   [[sheet valueForKey:@"title"] componentsJoinedByString:@","]]);
        }
        UITableViewController *page = editor();
        check([editorTitles(page, 0).firstObject isEqual:@"A"] &&
              [editorTitles(page, 1) isEqual:@[@"B", @"Other Spotify options"]],
              @"editor retains one A in Main and one B in More across track changes");
    }
    [prefs removeObjectForKey:SGRKeyPlayerMenuRows @".track"];
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
}

static void checkColdTitles(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
    [prefs removeObjectForKey:SGRKeyPlayerMenuRows @".track"];
    [prefs setObject:@{@"main":@[@"spotify.title:C", @"spotify"], @"more":@[], @"hidden":@[@"spotify.title:A"]}
              forKey:SGRKeyPlayerMenuLayout];
    SGRSheetRow *a = liveRow(@"A", @"42"), *b = liveRow(@"B", @"42"), *c = liveRow(@"C", @"44");
    for (NSArray *sheet in @[@[a, c], @[b, c], @[a, b, c]]) {
        TestPlayerSession *session = playerSession();
        [session setValue:@[sheet] forKey:@"groups"];
        [session storeRows];
        NSArray *visible = [sheet containsObject:b] ? @[@"C", @"B"] : @[@"C"];
        UIMenu *live = [session menu];
        for (UIMenu *menu in @[live, [playerSession() menu]]) {
            NSArray *titles = [actionTitles(menu.children) filteredArrayUsingPredicate:
                [NSPredicate predicateWithFormat:@"SELF IN %@", @[@"A", @"B", @"C"]]];
            check([titles isEqual:visible], [NSString stringWithFormat:
                @"cold restore keeps C first and hides only A in %@ menu (got %@)", menu == live ? @"live" : @"cached", titles]);
        }
        UITableViewController *page = editor();
        NSArray *titles = editorTitles(page, 0);
        check([editorTitles(page, 2) isEqual:@[@"A"]] && ![titles containsObject:@"A"] &&
              [titles.firstObject isEqual:@"C"] && [titles indexOfObject:@"C" inRange:NSMakeRange(1, titles.count - 1)] == NSNotFound,
              @"restored titles appear once in their saved editor sections");
    }
    [prefs removeObjectForKey:SGRKeyPlayerMenuRows @".track"];
    [prefs removeObjectForKey:SGRKeyPlayerMenuCatalog];
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
}

static void checkPageMenus(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGRKeyAlbumMenuCatalog, SGRKeyPlaylistMenuCatalog, SGRKeyAlbumMenuLayout, SGRKeyPlaylistMenuLayout];
    for (NSString *key in keys) [prefs removeObjectForKey:key];
    for (NSString *key in @[SGRKeyAlbumMenuLayout, SGRKeyPlaylistMenuLayout]) {
        BOOL album = [key isEqual:SGRKeyAlbumMenuLayout];
        UITableViewController *page = (UITableViewController *)SGRMenuSettingsPage(key, album ? @"Album menu" : @"Playlist menu");
        [page loadViewIfNeeded];
        check([[page.tableView.dataSource tableView:page.tableView titleForFooterInSection:1] containsString:album ? @"album" : @"playlist"],
              @"new page editor explains discovery for its own menu");
        TestPlayerSession *session = [TestPlayerSession new];
        session.pageLayoutKey = key;
        session.pageURI = album ? @"spotify:album:0000000000000000000001" : @"spotify:playlist:0000000000000000000002";
        UITableView *table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 390, 600) style:UITableViewStylePlain];
        [session setValue:table forKey:@"table"];
        SGInjectedControl *control = [[SGInjectedControl alloc] initWithFrame:CGRectMake(0, 0, 390, 56)];
        control.accessibilityLabel = album ? @"Add to Queue" : @"Sort";
        control.accessibilityIdentifier = album ? @"spotifyglass.albumQueue" : @"spotifyglass.playlistSort";
        SGRSheetRow *stock = liveRow(album ? @"Share" : @"Add to playlist", album ? @"9" : @"19");
        stock.path = [NSIndexPath indexPathForRow:0 inSection:0];
        [session setValue:@[@[], @[stock], @[]] forKey:@"groups"];
        [session storeRows];
        SGRMenuAnchor *anchor = [SGRMenuAnchor new];
        [session setValue:anchor forKey:@"anchor"];
        if (album) table.tableFooterView = control;
        else table.tableHeaderView = control;
        [session rowsChanged];
        [session rowsChanged];
        NSString *bulk = @"Translate Lyrics in Bulk";
        NSString *colors = @"Song text colors";
        check([actionTitles(anchor.menu.children) isEqual:album ? @[stock.title, control.accessibilityLabel, bulk, colors] : @[control.accessibilityLabel, stock.title, bulk]],
              @"late controls refresh the open menu once in their header or footer position");
        page = (UITableViewController *)SGRMenuSettingsPage(key, page.title);
        [page loadViewIfNeeded];
        NSArray *editorOrder = @[stock.title, control.accessibilityLabel, @"Other Spotify options", bulk];
        check([editorTitles(page, 0) isEqual:album ? [editorOrder arrayByAddingObject:colors] : editorOrder],
              @"each page discovers only its own native and injected actions");
        [page.tableView.delegate tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
        stock.identifier = @"114";
        NSArray *controls = [session modRows:@[control]];
        [session setValue:@[album ? @[] : controls, @[liveRow(@"New", nil), stock], album ? controls : @[]] forKey:@"groups"];
        [session storeRows];
        UIMenu *menu = [session menu];
        UIMenu *more = findSubmenu(menu.children, @"More");
        check([actionTitles(menu.children) isEqual:album ? @[stock.title, @"New", bulk, colors, control.accessibilityLabel] : @[stock.title, @"New", bulk, control.accessibilityLabel]] &&
              [actionTitles(more.children) isEqual:@[control.accessibilityLabel]], @"ID migration preserves main order, remainder and More");
        invokeAction(findAction(menu.children, @"spotify.id:114"));
        if (session.pick) session.pick();
        check(session.fired == stock, @"main picks the live Spotify row");
        invokeAction(findAction(more.children, [@"spotify.id:" stringByAppendingString:control.accessibilityIdentifier]));
        if (session.pick) session.pick();
        check(session.fired.control == control, @"More picks the live control");
        SGInjectedControl *replacement = [[SGInjectedControl alloc] initWithFrame:control.frame];
        replacement.accessibilityLabel = @"Updated";
        replacement.accessibilityIdentifier = control.accessibilityIdentifier;
        if (album) table.tableFooterView = replacement;
        else table.tableHeaderView = replacement;
        [session rowsChanged];
        UIMenu *updated = findSubmenu(anchor.menu.children, @"More");
        check([actionTitles(updated.children) isEqual:@[@"Updated"]], @"More replaces stale control labels");
        session.fired = nil;
        invokeAction((UIAction *)more.children.firstObject);
        if (session.pick) session.pick();
        check(!session.fired && session.sheetShown, @"a superseded action cannot fire a detached control");
        invokeAction((UIAction *)updated.children.firstObject);
        if (session.pick) session.pick();
        check(session.fired.control == replacement, @"updated action targets the replacement control");
        [prefs setObject:@{@"main":@[@"spotify"], @"more":@[@"bulkTranslate"]} forKey:key];
        [session storeRows];
        UIMenu *custom = [session menu];
        check([actionTitles(findSubmenu(custom.children, @"More").children) isEqual:@[bulk]],
              @"bulk translation can be the only action in More");
        NSArray *hidden = album ? @[@"bulkTranslate", @"spotify.id:114", @"trackColors"] : @[@"bulkTranslate", @"spotify.id:114"];
        [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":hidden} forKey:key];
        [session storeRows];
        check([actionTitles([session menu].children) isEqual:album ? @[@"New", @"Updated"] : @[@"Updated", @"New"]],
              @"hidden page actions stay out of Main and More without moving header or footer controls");
    }
    check(![prefs objectForKey:SGRKeyPlayerMenuCatalog] && ![prefs objectForKey:SGRKeyPlayerMenuRows @".track"],
          @"page discovery leaves the player catalog and row cache untouched");
    for (NSString *key in keys) [prefs removeObjectForKey:key];
}

static void checkUnavailablePage(void) {
    TestPlayerSession *session = [TestPlayerSession new];
    session.pageLayoutKey = SGRKeyAlbumMenuLayout;
    UIMenu *loading = [session menu];
    for (id layout in @[NSNull.null, @{@"main":@[], @"more":@[@"spotify"]}]) {
        if (layout != NSNull.null) [session setValue:layout forKey:@"layout"];
        UIMenu *visible = [session visibleMenu:loading withRows:[session unavailable]];
        UIMenuElement *item = visible.children.firstObject;
        check(visible.children.count == 1 && [item isKindOfClass:UIAction.class] &&
              [item.title isEqual:@"Spotify's options did not load"] && (((UIAction *)item).attributes & UIMenuElementAttributesDisabled),
              @"page load failure stays visible in Main before layout and with Spotify in More");
    }
}

@interface _TtCE24ContextMenu_InternalImplO23ContextMenu_InternalAPI15ContextMenuItem11TableBinder : NSObject <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSString *jamID, *picked;
@property (nonatomic, strong) NSIndexPath *displayed;
@property (nonatomic) BOOL loading;
@property (nonatomic) NSInteger listRows, built;
@property (nonatomic) CGFloat rowHeight, titleStart, iconStart, pointSize;
@end
@implementation _TtCE24ContextMenu_InternalImplO23ContextMenu_InternalAPI15ContextMenuItem11TableBinder
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == 2 ? (self.listRows ?: 2) : 1; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    self.built++;
    UITableViewCell *cell = [UITableViewCell new];
    NSString *title = path.section == 0 ? @"Share" : path.section == 1 ? @"Notice" : path.row ? @"Credits" : @"Jam";
    if (path.row >= 2) title = [NSString stringWithFormat:@"Action %ld", (long)path.row];
    cell.accessibilityIdentifier = path.section == 0 ? @"9" : path.row ? @"39" : self.jamID;
    cell.accessibilityLabel = title;
    if (self.rowHeight) {
        UIView *content = cell.contentView;
        UILabel *word = [UILabel new];
        word.font = [UIFont systemFontOfSize:self.pointSize weight:UIFontWeightMedium];
        word.textColor = UIColor.orangeColor;
        word.text = title;
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"square"]];
        word.translatesAutoresizingMaskIntoConstraints = icon.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:word];
        [content addSubview:icon];
        NSLayoutConstraint *height = [content.heightAnchor constraintEqualToConstant:self.rowHeight];
        height.priority = UILayoutPriorityRequired - 1;
        [NSLayoutConstraint activateConstraints:@[
            height, [word.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:self.titleStart],
            [word.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
            [icon.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:self.iconStart],
            [icon.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:24], [icon.heightAnchor constraintEqualToConstant:24]
        ]];
        return cell;
    }
    if (!self.loading) cell.textLabel.text = title;
    UIControl *control = [UIControl new];
    [control addAction:[UIAction actionWithHandler:^(UIAction *action) { self.picked = title; }] forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = control;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    self.displayed = path;
}
@end

@interface _TtC24ContextMenu_InternalImplP33_8435B466A27588C97AB8E35FE583992A20ContextMenuTableView : UITableView
@property (nonatomic) NSUInteger reloads;
@end
@implementation _TtC24ContextMenu_InternalImplP33_8435B466A27588C97AB8E35FE583992A20ContextMenuTableView
- (void)reloadData { self.reloads++; [super reloadData]; }
@end

@interface SheetRoot : UIView
@property (nonatomic) BOOL requested;
@end
@implementation SheetRoot
- (void)setNeedsLayout { self.requested = YES; [super setNeedsLayout]; }
@end

static void checkSheet(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:SGKeyTrackMenuLayout];
    [prefs removeObjectForKey:SGKeyTrackMenuCatalog];
    __auto_type binder = [_TtCE24ContextMenu_InternalImplO23ContextMenu_InternalAPI15ContextMenuItem11TableBinder new];
    [binder setJamID:@"76"];
    UITableView *table = [[_TtC24ContextMenu_InternalImplP33_8435B466A27588C97AB8E35FE583992A20ContextMenuTableView alloc]
        initWithFrame:CGRectMake(0, 0, 390, 500) style:UITableViewStylePlain];
    UIViewController *owner = [UIViewController new];
    SheetRoot *root = [SheetRoot new];
    owner.view = root;
    [root addSubview:table];
    table.dataSource = binder;
    table.delegate = binder;
    id previous = [prefs objectForKey:SGKeySongMenuAlbum];
    SGSetEnabled(SGKeySongMenuAlbum, NO);
    classified = root.requested = NO;
    [table reloadData];
    check(!classified && !root.requested, @"an off-window reload neither consumes the player tap nor schedules layout");
    __attribute__((objc_precise_lifetime)) UIWindow *window = [UIWindow new];
    [window addSubview:root];
    playerSheet = YES;
    root.requested = NO;
    [table reloadData];
    check(classified && !root.requested, @"a visible redesigned player sheet without an album has no layout work");
    SGSetEnabled(SGKeySongMenuAlbum, YES);
    root.requested = NO;
    [table reloadData];
    check(root.requested, @"a reload revisits the enabled album header even without discovery");
    playerSheet = NO;
    SGSetEnabled(SGKeySongMenuAlbum, NO);
    binder.loading = YES;
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, nil);
    binder.loading = NO;
    for (UITableViewCell *cell in table.visibleCells) cell.textLabel.text = cell.accessibilityLabel;
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, nil);
    UITableViewController *page = (UITableViewController *)SGRMenuSettingsPage(SGKeyTrackMenuLayout, @"Track menu");
    [page loadViewIfNeeded];
    UITableView *editor = page.tableView;
    NSArray *discovered = editorTitles(page, 0);
    if (![discovered isEqual:@[@"Share", @"Jam", @"Credits", @"Other Spotify options", @"Song text colors", @"View Track Releases", @"Block This Song"]])
        HARNESS_FAIL(@"Expected actions after placeholder cells gained titles, got %@", discovered);
    [editor.delegate tableView:editor didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    NSIndexPath *top = [NSIndexPath indexPathForRow:0 inSection:0];
    [editor.dataSource tableView:editor moveRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0] toIndexPath:top];
    [binder setJamID:@" 99\n"];
    root.requested = NO;
    [table reloadData];
    check(root.requested, @"new Spotify rows request discovery without the album header");
    SGSetEnabled(SGKeySongMenuAlbum, YES);
    root.requested = NO;
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, nil);
    check(!root.requested, @"installing the sheet order does not request another layout even with the header enabled");
    if (previous) [prefs setObject:previous forKey:SGKeySongMenuAlbum];
    else [prefs removeObjectForKey:SGKeySongMenuAlbum];
    SGPrefsChanged();
    check([table numberOfRowsInSection:2] == 1 && [table numberOfRowsInSection:1] == 1,
          @"trimmed ID migration hides the same native item; notice survives");
    UITableViewCell *first = [table.dataSource tableView:table cellForRowAtIndexPath:top];
    [table.delegate tableView:table willDisplayCell:first forRowAtIndexPath:top];
    [(UIControl *)first.accessoryView sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([first.textLabel.text isEqual:@"Credits"] && [[binder picked] isEqual:@"Credits"] &&
          [[binder displayed] isEqual:[NSIndexPath indexPathForRow:1 inSection:2]], @"promoted row displays and taps the same original action");
    SGSheetMenuDidDisappear(table);
    [prefs removeObjectForKey:SGKeyTrackMenuCatalog];
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"spotify.title:Share"]} forKey:SGKeyTrackMenuLayout];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, nil);
    check([[table.dataSource tableView:table cellForRowAtIndexPath:top].textLabel.text isEqual:@"Jam"] &&
          [table numberOfRowsInSection:2] == 1, @"reused native sheet reads a restored title rule instead of its previous paths");
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"spotify.id:39", @"spotify.title:Share", @"spotify.id:99"]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, nil);
    check([table numberOfRowsInSection:2] == 2, @"hiding every available action restores the sheet");
    __block int taps = 0;
    NSDictionary *open = @{@"trackColors": [UIAction actionWithTitle:@"Song text colors" image:[UIImage systemImageNamed:@"paintpalette"]
        identifier:@"trackColors" handler:^(UIAction *action) { taps++; }]};
    [prefs setObject:@{@"main":@[@"trackColors", @"spotify"], @"more":@[]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, open);
    UITableViewCell *color = [table.dataSource tableView:table cellForRowAtIndexPath:top];
    binder.displayed = nil;
    [table.delegate tableView:table willDisplayCell:color forRowAtIndexPath:top];
    UIButton *button = (id)SGFirstView(color, ^BOOL(UIView *view) { return [view.accessibilityIdentifier isEqual:@"trackColors"]; });
    [button sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(taps == 1 && !binder.displayed && [table numberOfRowsInSection:2] == 3, @"promoted color row owns selection and display");
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"trackColors"]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, open);
    [button sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(taps == 1 && [table numberOfRowsInSection:2] == 2, @"hidden color row is removed and stale taps are ignored");
    __block int releaseTaps = 0;
    NSDictionary *both = @{@"trackColors":open[@"trackColors"], @"trackReleases":[UIAction actionWithHandler:^(UIAction *action) { releaseTaps++; }]};
    [prefs setObject:@{@"main":@[@"trackReleases", @"trackColors", @"spotify"], @"more":@[]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, both);
    UITableViewCell *release = [table.dataSource tableView:table cellForRowAtIndexPath:top];
    NSIndexPath *list = [NSIndexPath indexPathForRow:0 inSection:2];
    UITableViewCell *second = [table.dataSource tableView:table cellForRowAtIndexPath:list];
    UIButton *releaseButton = (id)SGFirstView(release, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"trackReleases"]; });
    UIButton *colorButton = (id)SGFirstView(second, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"trackColors"]; });
    [releaseButton sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(releaseTaps == 1 && taps == 1, @"a promoted release action does not open colors");
    [colorButton sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(taps == 2 && releaseTaps == 1, @"the following color action still opens colors");
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"trackColors", @"trackReleases"]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, both);
    [releaseButton sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    [colorButton sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(taps == 2 && releaseTaps == 1 && [table numberOfRowsInSection:2] == 2,
          @"hiding both rows leaves native actions and rejects both stale buttons");
    table.rowHeight = UITableViewAutomaticDimension;
    table.traitOverrides.displayScale = 2;
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    [prefs removeObjectForKey:SGKeyTrackMenuLayout];
    for (NSArray *sample in @[@[SGKeyTrackMenuLayout, @56, @52, @16, @16],
                              @[SGKeyNativeAlbumMenuLayout, @53, @58, @22, @17],
                              @[SGKeyNativeAlbumMenuLayout, @72, @68, @24, @26]]) {
        binder.rowHeight = [sample[1] doubleValue];
        binder.titleStart = [sample[2] doubleValue];
        binder.iconStart = [sample[3] doubleValue];
        binder.pointSize = [sample[4] doubleValue];
        [table reloadData];
        [table layoutIfNeeded];
        SGSheetMenuUpdate(table, sample[0], open);
        [UIView animateWithDuration:0.5 animations:^{
            UITableViewCell *row = [table.dataSource tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:2]];
            UIImageView *glyph = (id)SGFirstView(row, ^BOOL(UIView *v) {
                return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image;
            });
            check([glyph.tintColor isEqual:UIColor.orangeColor] && ![glyph.layer animationForKey:@"contentsMultiplyColor"],
                  @"new song color symbol starts in the neighboring text ink without a tint transition");
        }];
        [table layoutIfNeeded];
        UITableViewCell *native = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:2]];
        UITableViewCell *extra = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:2]];
        UIButton *tap = (id)SGFirstView(extra, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"trackColors"]; });
        UILabel *word = (id)SGFirstView(tap, ^BOOL(UIView *v) {
            return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:@"Song text colors"];
        });
        UIImageView *icon = (id)SGFirstView(tap, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image;
        });
        check(native && extra && CGRectGetHeight(native.bounds) == binder.rowHeight &&
              CGRectGetHeight(extra.bounds) == binder.rowHeight &&
              CGRectGetMinX([word convertRect:word.bounds toView:extra]) == binder.titleStart &&
              CGRectGetMinX([icon convertRect:icon.bounds toView:extra]) == binder.iconStart &&
              word.font.pointSize == binder.pointSize && [word.textColor isEqual:UIColor.orangeColor] &&
              [extra hitTest:CGPointMake(100, 1) withEvent:nil] == tap &&
              [extra hitTest:CGPointMake(100, binder.rowHeight - 1) withEvent:nil] == tap,
              [NSString stringWithFormat:@"%@ color row matches %.0fpt neighbor, text and full touch area", sample[0], binder.rowHeight]);
    }
    table.frame = CGRectMake(0, 0, 390, 64);
    [prefs setObject:@{@"main":@[@"trackColors", @"spotify"], @"more":@[], @"hidden":@[@"spotify.title:Share"]}
              forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    [table layoutIfNeeded];
    HARNESS_CHECK([table.indexPathsForVisibleRows isEqual:@[top]]);
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, open);
    [table layoutIfNeeded];
    UITableViewCell *promoted = [table cellForRowAtIndexPath:top];
    UILabel *word = (id)SGFirstView(promoted, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:@"Song text colors"];
    });
    CGFloat start = CGRectGetMinX([word convertRect:word.bounds toView:promoted]);
    NSInteger surviving = [table numberOfRowsInSection:2];
    check(surviving == 2 && CGRectGetHeight(promoted.bounds) == 72 && start == 68 &&
          word.font.pointSize == 26 && [word.textColor isEqual:UIColor.orangeColor],
          [NSString stringWithFormat:@"hidden first action supplies sheet metrics: %ld surviving, %.1fpt row, title at %.1f, %.1fpt %@",
            (long)surviving, CGRectGetHeight(promoted.bounds), start, word.font.pointSize, word.textColor]);
    [prefs removeObjectForKey:SGKeyTrackMenuLayout];
    binder.listRows = 24;
    [table reloadData];
    [table layoutIfNeeded];
    binder.built = 0;
    uint64_t started = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, both);
    uint64_t elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - started;
    printf("Sheet menu: main CPU %.3f ms, %ld extra cells\n", elapsed / 1e6, (long)binder.built);
    check(elapsed < NSEC_PER_SEC / 60 && !binder.built && [table numberOfRowsInSection:2] == 26,
          @"default sheet appends actions within a frame without constructing offscreen rows");
    SGSheetMenuDidDisappear(table);
    binder.listRows = 23;
    [table reloadData];
    [table layoutIfNeeded];
    SGSheetMenuUpdate(table, SGKeyTrackMenuLayout, both);
    HARNESS_AWAIT([[[prefs arrayForKey:SGKeyTrackMenuCatalog] valueForKey:@"title"] containsObject:@"Action 22"]);
    check(![[[prefs arrayForKey:SGKeyTrackMenuCatalog] valueForKey:@"title"] containsObject:@"Action 23"],
          @"catalog finishes offscreen rows only for the current presentation");
    SGSheetMenuDidDisappear(table);
    [prefs removeObjectForKey:@"spotifyglass.native.album.menuCatalog"];
    [root removeFromSuperview];
    [prefs removeObjectForKey:SGKeyTrackMenuLayout];
    [prefs removeObjectForKey:SGKeyTrackMenuCatalog];
}

static void checkPlayerTimeout(SGRMenuAnchor *front, ChaptersButton *save, ChaptersButton *hide) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id previous = [prefs objectForKey:SGRKeyPlayerMenuLayout];
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
    for (NSNumber *custom in @[@NO, @YES]) {
        if (custom.boolValue)
            [prefs setObject:@{@"main":@[@"save", @"hide", @"blockSong", @"spotify.id:39"], @"more":@[@"spotify"]}
                      forKey:SGRKeyPlayerMenuLayout];
        [front beginSession];
        SGRMenuSession *session = front.session;
        UIMenu *opening = [session menu];
        UIAction *credits = findAction(opening.children, @"spotify.id:39");
        UIAction *queue = findAction(opening.children, @"add to queue");
        check(credits && queue && !(queue.attributes & UIMenuElementAttributesDisabled),
              @"a fresh session offers stored and quick options before expiry");
        deadlines = [NSMutableArray array];
        [session requestSheet];
        for (dispatch_block_t expiry in deadlines.copy) expiry();
        deadlines = nil;
        invokeAction(credits);
        invokeAction(queue);
        check(!session.pick, @"expired handlers cannot queue a stored or quick pick");
        UIMenu *updated = [session visibleMenu:opening withRows:[session unavailable]];
        for (UIMenu *menu in @[updated, [session menu]]) {
            UIMenu *section = custom.boolValue ? findSubmenu(menu.children, @"More") : menu;
            UIAction *notice = nil;
            for (UIMenuElement *group in section.children) {
                if (![group isKindOfClass:UIMenu.class]) continue;
                for (UIAction *item in ((UIMenu *)group).children)
                    if ([item.title isEqual:@"Spotify's options did not load"]) notice = item;
            }
            check((notice.attributes & UIMenuElementAttributesDisabled) &&
                  ![actionTitles(menu.children) containsObject:@"Credits"] && !findAction(menu.children, @"add to queue") &&
                  findAction(menu.children, @"blockSong"), @"timeout replaces Spotify options without losing mod actions");
        }
        invokeAction(findAction(updated.children, @"save"));
        invokeAction(findAction(updated.children, @"hide"));
        check(save.fires == 1 && hide.fires == 1, @"title controls still work after request failure");
        save.fires = hide.fires = 0;
        [session menuEnded];
    }
    if (previous) [prefs setObject:previous forKey:SGRKeyPlayerMenuLayout];
    else [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
}

static void checkPlayerRefresh(SGRMenuAnchor *front, UIView *title, UIControl *header) {
    starAdd = NO;
    ChaptersButton *save = [[ChaptersButton alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    save.accessibilityIdentifier = @"Components.UI.AddToButton";
    save.selected = YES;
    ChaptersButton *hide = [[ChaptersButton alloc] initWithFrame:save.frame];
    hide.accessibilityIdentifier = @"feedback_headunit_right_ban_button_accessibility_identifier";
    hide.accessibilityLabel = @"Hide";
    [title.superview addSubview:save];
    [title.superview addSubview:hide];
    gTrack.mockUID = @"one";
    [front beginSession];
    SGRMenuSession *session = front.session;
    UIMenu *opening = [session menu];
    UIAction *queue = findAction(opening.children, @"add to queue");
    queue.state = UIMenuElementStateOn;
    UIAction *saved = findAction(opening.children, @"save");
    UIAction *ban = findAction(opening.children, @"hide");
    UIAction *block = findAction(opening.children, @"blockSong");
    check(queue && saved && ban && block && [saved.title isEqual:@"Change Where It's Saved"], @"saved track offers title, block and quick actions");
    __block NSArray *delivered;
    deferredProvider(session)(^(NSArray *rows) { delivered = rows; });
    save.selected = NO;
    SGRPlayerMenuWatch(nil);
    SGRPlayerMenuInTitleRow(title);
    SGRSystemMenuButtonIn(title.superview, nil, nil, nil, nil);
    check(front.session == session && session.spotify == header && [findAction([session menu].children, @"save").title isEqual:@"Change Where It's Saved"],
          @"layout keeps the requested header and the saved snapshot");
    SGRPlayerMenuWatch(header);
    SGRSheetRow *credits = liveRow(@"Credits", @"39");
    SGRSheetRow *enqueue = liveRow(@"Add to queue", @"11");
    enqueue.path = [NSIndexPath indexPathForRow:0 inSection:0];
    enqueue.enabled = NO;
    [session setValue:@[@[credits, enqueue]] forKey:@"groups"];
    [session matchQuick];
    [session storeRows];
    [session completeRowWaiters];
    UIMenu *updated = [session visibleMenu:opening withRows:[session rowElements]];
    UIAction *liveQueue = findAction(updated.children, @"add to queue");
    check(findAction(delivered, @"spotify.id:39") && liveQueue.state == UIMenuElementStateOn &&
          (liveQueue.attributes & UIMenuElementAttributesDisabled) && [findAction(updated.children, @"save").title isEqual:@"Change Where It's Saved"],
          @"late rows keep the visible queue check and saved title while honoring live disabled state");
    [session menuEnded];
    check(!front.session, @"dismissal releases the active player session");

    enqueue.enabled = YES;
    checkPlayerTimeout(front, save, hide);
    enqueue.enabled = NO;
    save.selected = YES;
    [front beginSession];
    session = front.session;
    UIMenu *cached = [session menu];
    UIAction *cachedCredits = findAction(cached.children, @"spotify.id:39");
    UIAction *quick = findAction(cached.children, @"add to queue");
    check(cachedCredits && quick, @"same occurrence offers cached picks before live rows arrive");
    invokeAction(quick);
    check(!session.pick, @"a disabled quick item cannot queue a cached pick");
    invokeAction(cachedCredits);
    check(session.pick != nil, @"current occurrence accepts a pending cached pick");
    dispatch_block_t pending = session.pick;
    session.pick = nil;
    gTrack.mockUID = @"two";
    invokeAction(findAction(cached.children, @"save"));
    invokeAction(findAction(cached.children, @"hide"));
    invokeAction(findAction(cached.children, @"blockSong"));
    invokeAction(cachedCredits);
    invokeAction(quick);
    if (pending) pending();
    check(!save.fires && !hide.fires && !SGSongBlocked(gTrack.mockURI) && !session.pick,
          @"same URI with a new occurrence rejects save, hide, block, cached and quick picks");
    [session menuEnded];
    save.selected = NO;
    [front beginSession];
    session = front.session;
    UIMenu *fresh = [session menu];
    UIAction *add = findAction(fresh.children, @"save");
    invokeAction(add);
    check([add.title isEqual:@"Save to Your Library"] && save.fires == 1 && !findAction(fresh.children, @"spotify.id:39"),
          @"reopen reads the new occurrence without the previous sheet's rows");
    __block NSArray *late;
    deferredProvider(session)(^(NSArray *rows) { late = rows; });
    gTrack.mockURI = @"spotify:track:next";
    [session setValue:@[@[credits]] forKey:@"groups"];
    [session completeRowWaiters];
    invokeAction(add);
    check(late && !late.count && save.fires == 1 && [session visibleMenu:fresh withRows:[session rowElements]] == fresh,
          @"URI change discards deferred rows and the old title action");
    [session menuEnded];
    [save removeFromSuperview];
    [hide removeFromSuperview];
    starAdd = YES;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlayerMenuRows @".track"];
}

@interface _TtC24ContextMenu_InternalImpl25ContextMenuViewController : UITableViewController
@property (nonatomic) BOOL old, checked, disabled, expanded;
@property (nonatomic) BOOL reversed;
@property (nonatomic) NSInteger extendedCount, lastCellBuilds;
@property (nonatomic) BOOL tailDisabled, tailReplaced, placeholderFilled;
@property (nonatomic, strong) UIViewController *followUp;
@property (nonatomic, copy) NSString *picked, *uri, *album, *trackTitle, *artist;
@end

@implementation _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.uri) self.preferredContentSize = self.tableView.contentSize;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return self.extendedCount ?: (self.old ? 1 : self.expanded ? 3 : 2);
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [UITableViewCell new];
    if (path.row >= 3) {
        if (path.row == 3) {
            cell.accessibilityIdentifier = @"placeholder";
            if (!self.placeholderFilled) return cell;
        }
        if (path.row == 4) cell.accessibilityIdentifier = @"afterPlaceholder";
        if (path.row == self.extendedCount - 1) {
            self.lastCellBuilds++;
            cell.accessibilityIdentifier = self.tailReplaced ? @"replacement" : @"tail";
            cell.userInteractionEnabled = !self.tailDisabled;
            if (self.tailDisabled) cell.accessoryType = UITableViewCellAccessoryCheckmark;
        }
        cell.textLabel.text = [NSString stringWithFormat:@"Extra %ld", (long)path.row];
        return cell;
    }
    NSInteger item = self.reversed ? 2 - path.row : path.row;
    cell.textLabel.text = self.old ? @"Old action" : @[@"Credits", @"Add to queue", @"New action"][item];
    cell.accessibilityIdentifier = self.old ? @"86" : @[@"39", @"11", @"44"][item];
    if (path.row == 0 || path.row == 1) {
        cell.userInteractionEnabled = !self.disabled && path.row == 0;
        if (self.checked || path.row == 1) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    }
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    self.picked = [table cellForRowAtIndexPath:path].textLabel.text;
    if (self.followUp) [self presentViewController:self.followUp animated:NO completion:nil];
}
@end

static void checkTrackDropdown(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *cache = SGRKeyPlayerMenuRows @".row.search";
    NSArray *keys = @[SGKeyTrackMenuLayout, SGKeyTrackMenuCatalog, cache];
    for (NSString *key in keys) [prefs removeObjectForKey:key];
    SGRMenuSession *session = [SGRMenuSession new];
    session.direct = YES;
    session.song = @"Search result";
    session.kind = @"row.search";
    NSArray *rows = @[@[liveRow(@"Add to queue", @"11"), liveRow(@"Share", @"9")], @[liveRow(@"Credits", @"39")]];
    [session setValue:rows forKey:@"groups"];
    [session storeRows];
    UITableViewController *page = (id)SGRMenuSettingsPage(SGKeyTrackMenuLayout, @"Track menu");
    [page loadViewIfNeeded];
    check([editorTitles(page, 0).firstObject isEqual:@"Add to queue"], @"row menus discover even player quick actions in the track editor");
    [page.tableView.dataSource tableView:page.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]
                             toIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    [page.tableView.dataSource tableView:page.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]
                             toIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    [session setValue:nil forKey:@"groups"];
    [prefs setObject:@[@[@{@"title":@"Credits", @"identifier":@"39"}]] forKey:cache];
    check(![session menu], @"a prior Search cache cannot open a partial menu before this track's sheet");
    __auto_type sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    sheet.uri = @"spotify:track:0123456789012345678901";
    session.presented = sheet;
    [session setValue:@[rows[0], @[liveRow(@"Credits", @"39"), liveRow(@"New", nil)]] forKey:@"groups"];
    [session storeRows];
    UIMenu *live = [session menu];
    check([actionTitles(live.children) isEqual:@[@"Credits", @"Add to queue", @"New", @"Song text colors", @"View Track Releases", @"Block This Song"]],
          @"first track menu keeps drag and hide, new Spotify rows and track actions");
    SGRMenuSession *playlist = [SGRMenuSession new];
    playlist.direct = YES;
    playlist.song = @"Playlist track";
    playlist.presented = sheet;
    [playlist setValue:@[@[liveRow(@"Other", nil), liveRow(@"New", nil), liveRow(@"Share", @"9"),
                            liveRow(@"Add to queue", @"11"), liveRow(@"Credits", @"39")]] forKey:@"groups"];
    [playlist storeRows];
    check([actionTitles(playlist.menu.children) isEqual:@[@"Credits", @"Add to queue", @"New", @"Other",
           @"Song text colors", @"View Track Releases", @"Block This Song"]],
          @"playlist follows the track editor even when newly discovered options arrive in reverse order");
    SGRMenuSession *album = [SGRMenuSession new];
    album.presented = sheet;
    [sheet loadViewIfNeeded];
    [sheet.tableView reloadData];
    [album rowsChanged];
    check([actionTitles(album.menu.children) isEqual:@[@"Credits", @"Add to queue", @"Song text colors",
           @"View Track Releases", @"Block This Song"]], @"a track sheet taken over without a row front uses the track layout and actions");
    [prefs setObject:@{@"main":@[SGMenuTrackReleases, @"spotify"], @"more":@[],
                       @"hidden":@[@"spotify.id:11", @"spotify.id:9", @"spotify.id:39", @"spotify.title:New",
                                   SGMenuTrackColors, SGMenuBlockSong]} forKey:SGKeyTrackMenuLayout];
    SGRMenuSession *next = [SGRMenuSession new];
    next.direct = YES;
    next.song = @"Next search result";
    next.kind = session.kind;
    check([next menu] == nil, @"a fully hidden warm cache declines presentation until the live track actions arrive");
    next.presented = sheet;
    [next setValue:rows forKey:@"groups"];
    [next storeRows];
    check([actionTitles([next menu].children) isEqual:@[@"View Track Releases"]],
          @"the first live menu offers only the configured track action");
    [playlist setValue:@[@[liveRow(@"Share", @"9")], @[liveRow(@"Share", @"9"), liveRow(@"Credits", @"39")]] forKey:@"groups"];
    [playlist storeRows];
    check([actionTitles(playlist.menu.children) isEqual:@[@"View Track Releases"]],
          @"a hidden option repeated across Spotify sections stays hidden in both");
    for (NSString *key in keys) [prefs removeObjectForKey:key];
}

static void checkWrappedTrackHighlight(void) {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 600)];
    window.traitOverrides.displayScale = 3;
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 100, 390, 112)];
    [window addSubview:cell];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 28, 390, 56)];
    row.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    [cell.contentView addSubview:row];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, -20, 180, 56)];
    title.numberOfLines = 3;
    title.text = @"Apple featuring\nthe japanese\nhouse";
    UILabel *artist = [[UILabel alloc] initWithFrame:CGRectMake(16, 38, 180, 36)];
    artist.numberOfLines = 2;
    artist.text = @"Charli xcx, The\nJapanese House";
    [row addSubview:title];
    [row addSubview:artist];
    UIButton *button = [UIButton new];
    [row addSubview:button];
    SGRMenuAnchor *front = (id)SGRSystemMenuButtonIn(button, button, nil, nil, nil);
    [front setValue:@YES forKey:@"row"];
    [front beginSession];
    UIView *light = [front.session valueForKey:@"light"];
    CGRect selection = [light convertRect:light.bounds toView:cell];
    check(light && CGRectContainsRect(cell.bounds, selection) &&
          CGRectContainsRect(selection, [title convertRect:title.bounds toView:cell]) &&
          CGRectContainsRect(selection, [artist convertRect:artist.bounds toView:cell]),
          @"selection surrounds all wrapped title and artist lines without painting a neighbor");
    [front.session menuEnded];
}

static BOOL inkIs(CGColorRef color, NSInteger rgb, CGFloat alpha) {
    CGFloat r, g, b, a, tolerance = 0.002;
    if (!color || ![[UIColor colorWithCGColor:color] getRed:&r green:&g blue:&b alpha:&a]) return NO;
    return fabs(r - ((rgb >> 16) & 0xFF) / 255.0) < tolerance && fabs(g - ((rgb >> 8) & 0xFF) / 255.0) < tolerance &&
        fabs(b - (rgb & 0xFF) / 255.0) < tolerance && fabs(a - alpha) < tolerance;
}

// A one-line track row in its own cell of `window`, its menu opened; `fill` puts Encore's rounded card layer on it.
static SGRMenuAnchor *openTrack(UIWindow *window, CAShapeLayer *fill) {
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 390, 64)];
    [window addSubview:cell];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 4, 390, 56)];
    row.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    [cell.contentView addSubview:row];
    if (fill) {
        fill.frame = row.bounds;
        [row.layer addSublayer:fill];
    }
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, 200, 20)];
    title.text = @"Song";
    [row addSubview:title];
    UIButton *button = [UIButton new];
    [row addSubview:button];
    SGRMenuAnchor *front = (id)SGRSystemMenuButtonIn(button, button, nil, nil, nil);
    [front setValue:@YES forKey:@"row"];
    [front beginSession];
    return front;
}

static void checkTrackHighlightColors(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    check(SGRMenuHighlightFrom(nil, nil) == SGRMenuHighlightDefault && SGRMenuHighlightFrom(@0, @0x3366FF) == SGRMenuHighlightDefault &&
          SGRMenuHighlightFrom(@1, nil) == SGRMenuHighlightAccent && SGRMenuHighlightFrom(@2, @0x3366FF) == SGRMenuHighlightCustom &&
          SGRMenuHighlightFrom(@2, @0) == SGRMenuHighlightCustom && SGRMenuHighlightFrom(@2, @0xFFFFFF) == SGRMenuHighlightCustom,
          @"highlight modes resolve from stored mode and color");
    BOOL invalid = YES;
    for (id mode in @[@3, @(-1), @YES, @"1", @1.5]) invalid &= SGRMenuHighlightFrom(mode, @0x3366FF) == SGRMenuHighlightDefault;
    for (id rgb in @[[NSNull null], @(-1), @0x1000000, @YES, @"0x3366FF", @0.5])
        invalid &= SGRMenuHighlightFrom(@2, rgb == [NSNull null] ? nil : rgb) == SGRMenuHighlightDefault;
    check(invalid, @"an invalid mode, or Custom without a valid color, falls back to Default");

    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 600)];
    window.traitOverrides.displayScale = 3;
    UIView *(^light)(SGRMenuAnchor *) = ^UIView *(SGRMenuAnchor *front) { return [front.session valueForKey:@"light"]; };
    BOOL (^plain)(UIView *) = ^BOOL(UIView *lit) {
        return lit && inkIs(lit.backgroundColor.CGColor, 0xFFFFFF, 0.1) && lit.layer.borderWidth == 0 && !lit.layer.sublayers.count &&
            lit.layer.cornerRadius == 12 && CGRectEqualToRect(lit.frame, CGRectMake(8, 0, 374, 56));
    };
    BOOL (^tinted)(UIView *, NSInteger) = ^BOOL(UIView *lit, NSInteger rgb) {
        return lit && inkIs(lit.backgroundColor.CGColor, rgb, 0.18) && lit.layer.borderWidth == 1.5 &&
            inkIs(lit.layer.borderColor, rgb, 0.9) && [lit.layer.cornerCurve isEqual:kCACornerCurveContinuous] &&
            lit.layer.cornerRadius == 12 && !lit.layer.mask;
    };
    void (^close)(SGRMenuAnchor *) = ^(SGRMenuAnchor *front) {
        [front.session menuEnded];
        for (UIView *cell in window.subviews.copy) [cell removeFromSuperview];
    };

    for (NSString *key in @[SGRKeyMenuHighlight, SGRKeyMenuHighlightRGB]) [prefs removeObjectForKey:key];
    SGRMenuAnchor *front = openTrack(window, nil);
    check(plain(light(front)), @"Default keeps the white wash with no outline");
    close(front);
    [prefs setObject:@2 forKey:SGRKeyMenuHighlight];
    front = openTrack(window, nil);
    check(plain(light(front)), @"Custom without a stored color shows the default wash");
    close(front);
    [prefs setObject:@YES forKey:SGRKeyMenuHighlight];
    front = openTrack(window, nil);
    check(plain(light(front)), @"a mode stored as a switch shows the default wash");
    close(front);

    // Preferences keep a stored true in place of an equal 1.
    [prefs removeObjectForKey:SGRKeyMenuHighlight];
    [prefs setObject:@1 forKey:SGRKeyMenuHighlight];
    accentRGB = 0xFF2D55;
    front = openTrack(window, nil);
    check(tinted(light(front), 0xFF2D55), @"Follow Accent tints and outlines the row in the accent in effect");
    close(front);
    accentRGB = 0x00C7BE;
    front = openTrack(window, nil);
    check(tinted(light(front), 0x00C7BE), @"Follow Accent takes a changed accent on the next menu");
    close(front);

    [prefs setObject:@2 forKey:SGRKeyMenuHighlight];
    [prefs setObject:@0x3366FF forKey:SGRKeyMenuHighlightRGB];
    front = openTrack(window, nil);
    check(tinted(light(front), 0x3366FF), @"Custom tints and outlines the row in the chosen color");
    close(front);
    [prefs setObject:@0 forKey:SGRKeyMenuHighlight];
    front = openTrack(window, nil);
    check(plain(light(front)) && SGRMenuHighlightCustomRGB() == 0x3366FF, @"Default keeps the custom color stored");
    close(front);
    [prefs setObject:@2 forKey:SGRKeyMenuHighlight];
    front = openTrack(window, nil);
    check(tinted(light(front), 0x3366FF), @"Custom brings the stored color back");
    close(front);

    CAShapeLayer *fill = [CAShapeLayer layer];
    fill.name = @"com.spotify.encore.backgroundLayer";
    CGPathRef shape = CGPathCreateWithRoundedRect(CGRectMake(8, 0, 374, 56), 10, 10, NULL);
    fill.path = shape;
    CGPathRelease(shape);
    fill.fillColor = UIColor.darkGrayColor.CGColor;
    front = openTrack(window, fill);
    UIView *card = light(front);
    CAShapeLayer *mask = (CAShapeLayer *)card.layer.mask, *outline = (CAShapeLayer *)card.layer.sublayers.firstObject;
    check(card && card.layer.superlayer == fill.superlayer && inkIs(card.backgroundColor.CGColor, 0x3366FF, 0.18) &&
          card.layer.borderWidth == 0 && [mask isKindOfClass:CAShapeLayer.class] && CGPathEqualToPath(mask.path, fill.path) &&
          card.layer.sublayers.count == 1 && [outline isKindOfClass:CAShapeLayer.class] && CGPathEqualToPath(outline.path, fill.path) &&
          !outline.fillColor && outline.lineWidth == 3 && inkIs(outline.strokeColor, 0x3366FF, 0.9),
          @"an Encore card is tinted and outlined on its own masked shape");
    SGRMenuSession *session = front.session;
    [session menuEnded];
    check(![session valueForKey:@"light"] && card.alpha == 0, @"closing the menu lets go of the colored highlight and fades it");
    HARNESS_AWAIT(!card.superview && !card.layer.superlayer);
    check(fill.superlayer && !card.superview, @"the faded highlight and its outline leave the card");

    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 100, 390, 112)];
    [window addSubview:cell];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 28, 390, 56)];
    row.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    [cell.contentView addSubview:row];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, -20, 180, 56)];
    title.numberOfLines = 3;
    title.text = @"Apple featuring\nthe japanese\nhouse";
    [row addSubview:title];
    UIButton *button = [UIButton new];
    [row addSubview:button];
    front = (id)SGRSystemMenuButtonIn(button, button, nil, nil, nil);
    [front setValue:@YES forKey:@"row"];
    [front beginSession];
    UIView *wrapped = light(front);
    check(wrapped.superview == cell && tinted(wrapped, 0x3366FF) &&
          CGRectContainsRect([wrapped convertRect:wrapped.bounds toView:cell], [title convertRect:title.bounds toView:cell]),
          @"a wrapped track's grown highlight carries the outline around every line");
    [front.session menuEnded];
    for (NSString *key in @[SGRKeyMenuHighlight, SGRKeyMenuHighlightRGB]) [prefs removeObjectForKey:key];
    accentRGB = 0x1ED760;
}

static NSUInteger visibleActionRows(UITableView *table, NSString *identifier) {
    NSUInteger count = 0;
    for (UITableViewCell *cell in table.visibleCells) {
        if (SGFirstView(cell, ^BOOL(UIView *view) { return [view.accessibilityIdentifier isEqual:identifier]; })) count++;
    }
    return count;
}

static void checkExpandedTrackSheet(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"spotify.id:39"]} forKey:SGKeyTrackMenuLayout];
    __auto_type sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    sheet.uri = @"spotify:track:0123456789012345678901";
    SGSetSongBlocked(sheet.uri, nil, nil, NO);
    __auto_type binder = [_TtCE24ContextMenu_InternalImplO23ContextMenu_InternalAPI15ContextMenuItem11TableBinder new];
    binder.jamID = @"76";
    __auto_type table = [[_TtC24ContextMenu_InternalImplP33_8435B466A27588C97AB8E35FE583992A20ContextMenuTableView alloc]
        initWithFrame:CGRectMake(0, 0, 390, 500) style:UITableViewStylePlain];
    sheet.tableView = table;
    table.dataSource = binder;
    table.delegate = binder;
    table.rowHeight = 54;
    table.estimatedRowHeight = 0;
    __attribute__((objc_precise_lifetime)) UIWindow *window = [UIWindow new];
    window.traitOverrides.displayScale = 3;
    [window addSubview:sheet.view];
    [table reloadData];
    [sheet viewDidLayoutSubviews];
    table.frame = CGRectMake(0, 0, 390, 600);
    [sheet viewDidLayoutSubviews];
    CGFloat expanded = sheet.preferredContentSize.height;
    [table reloadData];
    check([table numberOfRowsInSection:2] == 4, @"Spotify sees Jam, colors, releases and block before post-reload layout");
    [table layoutIfNeeded];
    [sheet viewDidLayoutSubviews];
    check(expanded == 324 && sheet.preferredContentSize.height == expanded,
          @"an expanded track sheet never reports a hidden row's height when Spotify refreshes its actions");
    check(visibleActionRows(table, @"trackColors") == 1 && visibleActionRows(table, @"trackReleases") == 1 && visibleActionRows(table, @"blockSong") == 1,
          @"Spotify refresh appends each action once to a legacy layout");
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.rowHeight = table.estimatedRowHeight = UITableViewAutomaticDimension;
    binder.rowHeight = 72;
    binder.titleStart = 68;
    binder.iconStart = 24;
    binder.pointSize = 26;
    [table reloadData];
    [table layoutIfNeeded];
    NSIndexPath *extra = [NSIndexPath indexPathForRow:1 inSection:2];
    [table reloadData];
    NSUInteger reloads = table.reloads;
    check([table numberOfRowsInSection:2] == 4, @"the filtered list includes all actions before post-reload layout");
    [table layoutIfNeeded];
    [sheet viewDidLayoutSubviews];
    NSUInteger colors = visibleActionRows(table, @"trackColors");
    UITableViewCell *color = [table cellForRowAtIndexPath:extra];
    UILabel *word = (id)SGFirstView(color, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:@"Song text colors"];
    });
    UIImageView *icon = (id)SGFirstView(color.contentView, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image;
    });
    CGFloat start = CGRectGetMinX([word convertRect:word.bounds toView:color]);
    CGFloat glyph = CGRectGetMinX([icon convertRect:icon.bounds toView:color]);
    check(colors == 1 && CGRectGetHeight(color.bounds) == 72 && start == 68 && glyph == 24 &&
          word.font.pointSize == 26 && [word.textColor isEqual:UIColor.orangeColor],
          [NSString stringWithFormat:@"Spotify refresh keeps one matching color row: %lu rows, %.1fpt height, text %.1f, icon %.1f, font %.1f",
           (unsigned long)colors, CGRectGetHeight(color.bounds), start, glyph, word.font.pointSize]);
    UITableViewCell *release = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:2]];
    UILabel *releaseWord = (id)SGFirstView(release, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:@"View Track Releases"];
    });
    check(visibleActionRows(table, @"trackReleases") == 1 && CGRectGetHeight(release.bounds) == 72 &&
          CGRectGetMinX([releaseWord convertRect:releaseWord.bounds toView:release]) == 68 &&
          releaseWord.font.pointSize == 26 && [releaseWord.textColor isEqual:UIColor.orangeColor],
          @"release row uses the same measured style after external reload");
    [sheet viewDidLayoutSubviews];
    check(table.reloads == reloads, @"post-refresh layout does not restart sheet discovery");
    NSDictionary *promoted = @{@"main":@[@"trackReleases", @"spotify"], @"more":@[], @"hidden":@[@"spotify.id:39"]};
    check(SGRMenuLayoutValid(SGKeyTrackMenuLayout, promoted) && !SGRMenuLayoutValid(SGKeyNativeAlbumMenuLayout, promoted),
          @"a restored release slot belongs on tracks, not album sheets");
    [prefs setObject:promoted forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    UIButton *action = (id)SGFirstView(cell, ^BOOL(UIView *view) { return [view isKindOfClass:UIButton.class]; });
    check([action.accessibilityIdentifier isEqual:@"trackReleases"] && [action.accessibilityLabel isEqual:@"View Track Releases"],
          @"release action can move before Spotify actions");
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"trackReleases", @"spotify.id:39"]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    [table layoutIfNeeded];
    check([table numberOfRowsInSection:2] == 3 && visibleActionRows(table, @"trackColors") == 1 &&
          !visibleActionRows(table, @"trackReleases"), @"hiding releases preserves colors and other filters");
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"trackColors", @"spotify.id:39"]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    [table layoutIfNeeded];
    check([table numberOfRowsInSection:2] == 3 && visibleActionRows(table, @"trackReleases") == 1 &&
          !visibleActionRows(table, @"trackColors"), @"hiding colors preserves releases and other filters");
    [prefs setObject:@{@"main":@[@"blockSong", @"spotify"], @"more":@[]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    UIButton *block = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"blockSong"]; });
    check([block.accessibilityLabel isEqual:@"Block This Song"], @"block can move before Spotify actions");
    id previous = [prefs objectForKey:SGKeySongMenuAlbum];
    SGSetEnabled(SGKeySongMenuAlbum, YES);
    sheet.album = @"Record";
    UIView *header = [UIView new];
    header.accessibilityIdentifier = @"Components.UI.ContextMenuHeader";
    UILabel *title = [UILabel new], *artist = [UILabel new];
    title.accessibilityIdentifier = artist.accessibilityIdentifier = @"Encore.Label-internal";
    title.text = @"Title";
    artist.text = @"A • B";
    [header addSubview:title];
    [header addSubview:artist];
    [sheet.view addSubview:header];
    [sheet viewDidLayoutSubviews];
    [sheet viewDidLayoutSubviews];
    check([artist.text isEqual:@"A • B • Record"], @"album is visible before blocking");
    SGRMenuSession *session = [SGRMenuSession new];
    session.presented = sheet;
    sheet.artist = SGSongMenuArtists(@{@"artist_name":@"A • B"}, @[@"A • B", @{@"name":@"Guest"}]);
    check([session.menu.title isEqual:@"A • B, Guest • Record"] && [artist.text isEqual:session.menu.title],
          @"presenter credits enrich both the deferred system menu and the native label");
    NSString *originalURI = sheet.uri;
    sheet.uri = @"spotify:album:0123456789012345678901";
    check(!session.menu.title.length && [artist.text isEqual:@"A • B"], @"reused album sheet drops the track header");
    NSDictionary *savedCatalog = catalog;
    sheet.artist = @"Bladee";
    sheet.album = @"AvP";
    for (NSNumber *withAlbum in @[@NO, @YES]) {
        sheet.uri = withAlbum.boolValue ? @"spotify:track:0123456789012345678911" : @"spotify:track:0123456789012345678910";
        artist.text = @"Bladee";
        NSArray *credits = @[msg(4, @[SGPBString(2, @"Bladee")]), msg(4, @[SGPBString(2, @"Thaiboy Digital")])];
        NSArray *joint = @[SGPBString(2, @"Catalog album"), msg(3, @[SGPBString(2, @"Bladee")]),
                           msg(3, @[SGPBString(2, @"Thaiboy Digital")])];
        catalog = @{sheet.uri:withAlbum.boolValue ? @[msg(3, joint), credits.firstObject] : credits};
        NSUInteger before = releaseRequests;
        check([session.menu.title isEqual:@"Bladee • AvP"], @"known album displays while full credits load");
        [sheet viewDidLayoutSubviews];
        HARNESS_AWAIT([session.menu.title isEqual:@"Bladee, Thaiboy Digital • AvP"]);
        [sheet viewDidLayoutSubviews];
        check([artist.text isEqual:@"Bladee, Thaiboy Digital • AvP"], @"native sheet preserves presenter album with catalog credits");
        [sheet viewDidDisappear:NO];
        if (withAlbum.boolValue) {
            [sheet viewDidAppear:NO];
            check([artist.text isEqual:@"Bladee, Thaiboy Digital • AvP"] && [session.menu.title isEqual:artist.text],
                  @"cached credits enrich both menus immediately without replacing the known album");
            [sheet viewDidDisappear:NO];
        }
        check(releaseRequests == before + 1, @"repeated layouts and cache hits do not refetch track credits");
    }
    sheet.artist = artist.text = @"ROSÉ, Bruno Mars";
    sheet.album = @"rosie";
    NSArray *apt = @[SGPBString(2, @"APT."), msg(4, @[SGPBString(2, @"ROSÉ")]), msg(4, @[SGPBString(2, @"Bruno Mars")])];
    NSArray *solo = @[SGPBString(2, @"rosie"), msg(3, @[SGPBString(2, @"ROSÉ")])];
    for (NSNumber *embedded in @[@YES, @NO]) {
        sheet.uri = embedded.boolValue ? @"spotify:track:0123456789012345678912" : @"spotify:track:0123456789012345678913";
        NSArray *album = embedded.boolValue ? solo : @[gid(5), SGPBString(2, @"rosie"), msg(3, @[SGPBString(2, @" ")])];
        catalog = @{sheet.uri:[apt arrayByAddingObject:msg(3, album)], @"spotify:album:0000000000000000000005":solo};
        [sheet viewDidAppear:NO];
        HARNESS_AWAIT([session.menu.title isEqual:@"ROSÉ • rosie"]);
        [sheet viewDidLayoutSubviews];
        check([artist.text isEqual:@"ROSÉ • rosie"], @"native label and presenter cannot add track guests to album credits");
        check([SGSongMenuSheetArtist(sheet, sheet.uri, artist) isEqual:@"ROSÉ, Bruno Mars"], @"blocking retains the track credit");
        SGSetEnabled(SGKeySongMenuAlbum, NO);
        [sheet viewDidLayoutSubviews];
        check([artist.text isEqual:@"ROSÉ, Bruno Mars"] && !session.menu.title.length, @"disabling restores the native credit");
        SGSetEnabled(SGKeySongMenuAlbum, YES);
    }
    sheet.uri = @"spotify:track:0123456789012345678915";
    sheet.trackTitle = @"APT.";
    sheet.artist = artist.text = @"ROSÉ";
    sheet.album = nil;
    heldAlbumURI = @"spotify:album:0000000000000000000005";
    catalog = @{sheet.uri:[apt arrayByAddingObject:msg(3, @[gid(5), SGPBString(2, @"rosie")])], heldAlbumURI:solo};
    SGSetSongBlocked(sheet.uri, nil, nil, NO);
    [sheet viewDidAppear:NO];
    HARNESS_AWAIT(deliverAlbum != nil);
    check([session.menu.title isEqual:@"ROSÉ, Bruno Mars • rosie"], @"track credits and album arrive before album lookup finishes");
    invokeAction(SGSongMenuActions(sheet, sheet.uri)[SGMenuBlockSong]);
    check([SGBlockedSongs()[sheet.uri] isEqual:@[@"APT.", @"ROSÉ, Bruno Mars"]], @"blocking during album lookup keeps the guest");
    [sheet viewDidDisappear:NO];
    deliverAlbum();
    deliverAlbum = nil;
    [sheet viewDidAppear:NO];
    check(deliverAlbum && [session.menu.title isEqual:@"ROSÉ, Bruno Mars • rosie"], @"cached track credit is available during album retry");
    deliverAlbum();
    deliverAlbum = nil;
    heldAlbumURI = nil;
    HARNESS_AWAIT([session.menu.title isEqual:@"ROSÉ • rosie"]);
    check([SGBlockedSongs()[sheet.uri] isEqual:@[@"APT.", @"ROSÉ, Bruno Mars"]], @"dismissal and album upgrade preserve the blocked track");
    SGSetSongBlocked(sheet.uri, nil, nil, NO);
    sheet.trackTitle = nil;
    [sheet viewDidDisappear:NO];
    sheet.uri = @"spotify:track:0123456789012345678914";
    sheet.album = @"Compilation";
    catalog = @{sheet.uri:[apt arrayByAddingObject:msg(3, @[SGPBString(2, @"Compilation"), msg(3, @[SGPBString(2, @"Various Artists")])])]};
    sheet.artist = artist.text = @"ROSÉ";
    [sheet viewDidAppear:NO];
    HARNESS_AWAIT([session.menu.title isEqual:@"ROSÉ, Bruno Mars • Compilation"]);
    catalog = savedCatalog;
    sheet.uri = originalURI;
    sheet.album = @"Record";
    sheet.artist = nil;
    [sheet viewDidDisappear:NO];
    artist.text = @"A • B • Record";
    [sheet viewDidAppear:NO];
    [sheet viewDidLayoutSubviews];
    check([artist.text isEqual:@"A • B • Record"], @"a reused sheet shows the album only once");
    SGSetEnabled(SGKeySongMenuAlbum, NO);
    check(!session.menu.title.length, @"disabled sheet does not expose a song header");
    sheet.album = nil;
    catalog = @{sheet.uri:@[SGPBString(2, @"Catalog title"), msg(4, @[SGPBString(2, @"A • B")])]};
    cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    block = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"blockSong"]; });
    [block sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check([SGBlockedSongs()[sheet.uri] isEqual:@[@"Title", @""]], @"block is immediate without guessing an ambiguous credit");
    HARNESS_AWAIT([SGBlockedSongs()[sheet.uri] isEqual:@[@"Catalog title", @"A • B"]]);
    [table reloadData];
    cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    UIButton *unblock = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"blockSong"]; });
    check([unblock.accessibilityLabel isEqual:@"Unblock This Song"], @"reopening offers unblock in the same slot");
    [unblock sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(!SGSongBlocked(sheet.uri), @"sheet action unblocks the song");
    sheet.album = @"Record";
    artist.text = @"A • Record";
    sheet.uri = @"spotify:track:0123456789012345678902";
    NSString *removed = sheet.uri;
    catalog = @{removed:@[SGPBString(2, @"Removed"), msg(4, @[SGPBString(2, @"Artist")])]};
    [table reloadData];
    cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    block = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"blockSong"]; });
    [block sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(SGSongBlocked(removed), @"second block applies before metadata delivery");
    SGSetSongBlocked(removed, nil, nil, NO);
    sheet.uri = @"spotify:track:0123456789012345678903";
    catalog = @{sheet.uri:@[SGPBString(2, @"Title"), msg(3, @[SGPBString(2, @"Record")]), msg(4, @[SGPBString(2, @"A • Record")])]};
    [table reloadData];
    cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    block = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"blockSong"]; });
    [block sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    HARNESS_AWAIT([SGBlockedSongs()[sheet.uri] isEqual:@[@"Title", @"A • Record"]]);
    check(!SGSongBlocked(removed), @"a late reply does not resurrect a removed song");
    SGSetSongBlocked(sheet.uri, nil, nil, NO);
    catalog = savedCatalog;
    [header removeFromSuperview];
    if (previous) [prefs setObject:previous forKey:SGKeySongMenuAlbum];
    else [prefs removeObjectForKey:SGKeySongMenuAlbum];
    SGPrefsChanged();
    sheet.trackTitle = @"Song";
    sheet.artist = @"A • Record";
    [table reloadData];
    cell = [table.dataSource tableView:table cellForRowAtIndexPath:first];
    block = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"blockSong"]; });
    [block sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check([SGBlockedSongs()[sheet.uri] isEqual:@[@"Song", @"A • Record"]],
          @"track data needs no header, even for an artist ending in the album name");
    SGSetSongBlocked(sheet.uri, nil, nil, NO);
    [prefs setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"blockSong"]} forKey:SGKeyTrackMenuLayout];
    [table reloadData];
    [table layoutIfNeeded];
    check(!visibleActionRows(table, @"blockSong") && [table numberOfRowsInSection:2] == 4, @"block can be hidden independently");
    [prefs removeObjectForKey:SGKeyTrackMenuLayout];
    sheet.uri = @"spotify:local:Artist:Album:Track:200";
    [table reloadData];
    [table layoutIfNeeded];
    check([table numberOfRowsInSection:2] == 3 && visibleActionRows(table, @"trackColors") == 1 &&
          !visibleActionRows(table, @"trackReleases"), @"local files keep colors but have no release lookup");
    sheet.uri = @"spotify:track:0123456789012345678901";
    [table reloadData];
    check([table numberOfRowsInSection:2] == 5, @"reset restores all actions on Spotify tracks");
    [sheet viewDidDisappear:NO];
    UITableViewCell *restored = [table.dataSource tableView:table cellForRowAtIndexPath:extra];
    check([table numberOfRowsInSection:2] == 2 && [restored.accessibilityLabel isEqual:@"Credits"] &&
          !SGFirstView(restored, ^BOOL(UIView *view) { return [view.accessibilityIdentifier isEqual:@"trackColors"]; }),
          @"a disappearing sheet restores native actions without song colors even while attached");
    [sheet.view removeFromSuperview];
    [table layoutIfNeeded];
    check(!visibleActionRows(table, @"trackColors") && !visibleActionRows(table, @"trackReleases") && !visibleActionRows(table, @"blockSong"),
          @"the dismissed sheet contains no custom rows");
    [prefs removeObjectForKey:SGKeyTrackMenuLayout];
    [prefs removeObjectForKey:SGKeyTrackMenuCatalog];
}

__attribute__((objc_runtime_name("NavigationUI_SheetImpl.ContainerViewController")))
@interface LazyPlayerWrapper : UIViewController
@property (nonatomic, strong) UIViewController *sheet;
@property (nonatomic, copy) dispatch_block_t onAppearance;
@end
@implementation LazyPlayerWrapper
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self addChildViewController:self.sheet];
    self.sheet.view.frame = self.view.bounds;
    [self.view addSubview:self.sheet.view];
    [self.sheet didMoveToParentViewController:self];
    if (self.onAppearance) self.onAppearance();
}
@end

static void checkUnchangedLayouts(_TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet, dispatch_block_t done) {
    NSInteger builds = sheet.lastCellBuilds;
    [sheet viewDidLayoutSubviews];
    [sheet viewDidLayoutSubviews];
    dispatch_async(dispatch_get_main_queue(), ^{
        check(builds > 0 && sheet.lastCellBuilds == builds, @"unchanged relayouts never recreate the offscreen tail");
        done();
    });
}

static void checkOffscreenBatch(_TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet, NSIndexPath *tail,
                                dispatch_block_t done) {
    [sheet.tableView performBatchUpdates:^{
        sheet.tailReplaced = sheet.tailDisabled = YES;
        [sheet.tableView deleteRowsAtIndexPaths:@[tail] withRowAnimation:UITableViewRowAnimationNone];
        [sheet.tableView insertRowsAtIndexPaths:@[tail] withRowAnimation:UITableViewRowAnimationNone];
    } completion:^(BOOL finished) {
        HarnessWhen(@"same-count batch replaces the offscreen action and its state", ^BOOL{
            UIAction *replacement = findAction(displayedMenu.children, @"spotify.id:replacement");
            return !findAction(displayedMenu.children, @"spotify.id:tail") &&
                replacement.state == UIMenuElementStateOn && (replacement.attributes & UIMenuElementAttributesDisabled);
        }, ^{ checkUnchangedLayouts(sheet, done); });
    }];
}

static void checkOffscreenReload(_TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet, dispatch_block_t done) {
    NSIndexPath *tail = [NSIndexPath indexPathForRow:79 inSection:0];
    UIAction *first = findAction(displayedMenu.children, @"spotify.id:tail");
    check(first && !(first.attributes & UIMenuElementAttributesDisabled) && ![sheet.tableView cellForRowAtIndexPath:tail],
          @"the enabled last action comes from an offscreen row");
    sheet.tailDisabled = YES;
    sheet.placeholderFilled = YES;
    [sheet.tableView reloadData];
    [sheet.tableView layoutIfNeeded];
    HarnessWhen(@"same-size reload updates the offscreen check and enablement", ^BOOL{
        UIAction *action = findAction(displayedMenu.children, @"spotify.id:tail");
        return action.state == UIMenuElementStateOn && (action.attributes & UIMenuElementAttributesDisabled) &&
            findAction(displayedMenu.children, @"spotify.id:placeholder");
    }, ^{
        sheet.tailDisabled = NO;
        [sheet.tableView reloadRowsAtIndexPaths:@[tail] withRowAnimation:UITableViewRowAnimationNone];
        HarnessWhen(@"reloading one offscreen row restores the action", ^BOOL{
            UIAction *action = findAction(displayedMenu.children, @"spotify.id:tail");
            return action && action.state == UIMenuElementStateOff && !(action.attributes & UIMenuElementAttributesDisabled);
        }, ^{ checkOffscreenBatch(sheet, tail, done); });
    });
}

static void checkSparseLayout(_TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet, dispatch_block_t done) {
    check(!findAction(displayedMenu.children, @"spotify.id:placeholder"), @"an untitled placeholder has no action");
    checkUnchangedLayouts(sheet, ^{
        NSInteger builds = sheet.lastCellBuilds;
        UITableViewCell *cell = [sheet.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:4 inSection:0]];
        cell.userInteractionEnabled = NO;
        [sheet viewDidLayoutSubviews];
        HarnessWhen(@"visible row after an unreadable placeholder updates at its own path", ^BOOL{
            UIAction *action = findAction(displayedMenu.children, @"spotify.id:afterPlaceholder");
            return (action.attributes & UIMenuElementAttributesDisabled) != 0;
        }, ^{
            check(sheet.lastCellBuilds == builds, @"a sparse visible update does not recreate the tail");
            checkOffscreenReload(sheet, done);
        });
    });
}

static void checkDisabledLayout(SGRMenuAnchor *front, _TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet,
                                UIAction *initial, UIMenu *before) {
    UIMenu *native = [front.session visibleMenu:before withRows:[front.session rowElements]];
    for (UIMenu *menu in @[displayedMenu, native]) {
        UIAction *updated = findAction(menu.children, @"spotify.id:39");
        check(updated && updated.state == UIMenuElementStateOff && (updated.attributes & UIMenuElementAttributesDisabled),
              @"second populated layout clears the check and disables the same row");
        invokeAction(updated);
    }
    invokeAction(initial);
    check(!front.session.pick && !sheet.picked, @"neither old nor current actions fire a disabled live row");
    sheet.extendedCount = 80;
    sheet.disabled = NO;
    [sheet.tableView reloadData];
    [sheet.view setNeedsLayout];
    [sheet.view layoutIfNeeded];
    HarnessWhen(@"expanded live menu", ^BOOL{ return findAction(displayedMenu.children, @"spotify.id:44") != nil; }, ^{
        UIAction *current = findAction(displayedMenu.children, @"spotify.id:39");
        check(current && !(current.attributes & UIMenuElementAttributesDisabled),
              @"later populated layout adds a row and enables the original one");
        checkSparseLayout(sheet, ^{
            invokeAction(initial);
            check(!front.session.pick, @"an old checkmark cannot invert the newly unchecked option");
            invokeAction(current);
            check(front.session.pick != nil, @"the updated live action accepts a pick");
            [front.session menuEnded];
        });
    });
}

static void checkLiveLayouts(SGRMenuAnchor *front, _TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet) {
    UIAction *initial = findAction(displayedMenu.children, @"spotify.id:39");
    check(initial && initial.state == UIMenuElementStateOn && !(initial.attributes & UIMenuElementAttributesDisabled),
          @"first populated sheet shows an enabled checked row");
    UIMenu *before = displayedMenu;
    sheet.checked = NO;
    [sheet.tableView reloadData];
    [sheet.view setNeedsLayout];
    [sheet.view layoutIfNeeded];
    sheet.disabled = YES;
    [sheet.tableView reloadData];
    [sheet.view setNeedsLayout];
    [sheet.view layoutIfNeeded];
    check(displayedMenu == before, @"a layout burst does not publish an intermediate toggle state");
    HarnessWhen(@"coalesced live state", ^BOOL{ return displayedMenu != before; }, ^{
        checkDisabledLayout(front, sheet, initial, before);
    });
}

static void checkPageSelection(UIViewController *wrapper, _TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet) {
    for (NSString *change in @[@"reordered", @"missing", @"disabled"]) {
        sheet.expanded = YES;
        sheet.reversed = sheet.disabled = NO;
        [sheet.tableView reloadData];
        SGRMenuSession *session = [SGRMenuSession new];
        session.pageLayoutKey = SGRKeyAlbumMenuLayout;
        session.presented = wrapper;
        [session hide];
        [session rowsChanged];
        BOOL removing = [change isEqual:@"missing"];
        UIAction *action = findAction(session.menu.children, removing ? @"spotify.id:44" : @"spotify.id:39");
        if (removing) invokeAction(action);
        sheet.expanded = !removing;
        sheet.reversed = [change isEqual:@"reordered"];
        sheet.disabled = [change isEqual:@"disabled"];
        [sheet.tableView reloadData];
        [sheet.tableView layoutIfNeeded];
        if (!removing) invokeAction(action);
        if (session.pick) session.pick();
        UIView *container = wrapper.presentationController.containerView;
        check(action && !sheet.picked && container.userInteractionEnabled && container.alpha == 1,
              [NSString stringWithFormat:@"%@ page row reveals the native sheet instead of selecting", change]);
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyAlbumMenuCatalog];
}

static void checkLatePlayerChild(UIViewController *player, SGRMenuAnchor *front, BOOL expired, dispatch_block_t done) {
    [front beginSession];
    deadlines = [NSMutableArray array];
    check([front openDropdown], @"legacy dropdown opened");
    [front.session requestSheet];
    if (expired) for (dispatch_block_t expiry in deadlines.copy) expiry();
    deadlines = nil;
    UIWindow *window = player.view.window;
    UIViewController *wrapper = [UIViewController new];
    wrapper.modalPresentationStyle = UIModalPresentationOverFullScreen;
    dispatch_block_t attach = ^{
        check(SGRDropdownSource(window) == front, @"presentation did not interrupt the legacy player dropdown");
        __auto_type sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
        sheet.expanded = YES;
        [wrapper addChildViewController:sheet];
        sheet.view.frame = wrapper.view.bounds;
        [wrapper.view addSubview:sheet.view];
        [sheet didMoveToParentViewController:wrapper];
        [sheet.view setNeedsLayout];
        [sheet.view layoutIfNeeded];
        UIView *container = wrapper.presentationController.containerView;
        check(container && container.alpha == 0 && !container.userInteractionEnabled,
              expired ? @"late sheet hidden after the deadline" : @"late sheet hidden before the deadline");
        HarnessWhen(@"late player rows available", ^BOOL{
            return front.session.presented == wrapper && findAction(displayedMenu.children, @"spotify.id:44") != nil;
        }, ^{
            UIAction *credits = findAction(displayedMenu.children, @"spotify.id:39");
            check(SGRDropdownSource(window) == front && credits && !(credits.attributes & UIMenuElementAttributesDisabled),
                  @"the uninterrupted dropdown offers live Spotify actions");
            dispatch_block_t closed = ^{
                HarnessWhen(@"closing removes the hidden presentation", ^BOOL{
                    return !player.presentedViewController && !sheet.view.window && !SGRDropdownSource(window);
                }, ^{
                    if (!expired) { done(); return; }
                    [player presentViewController:wrapper animated:NO completion:^{
                        [sheet viewDidLayoutSubviews];
                        UIView *native = wrapper.presentationController.containerView;
                        check(!SGRSystemMenuHolds(wrapper) && native.alpha == 1 && native.userInteractionEnabled,
                              @"reusing a dismissed player wrapper without a takeover leaves its native sheet interactive");
                        checkPageSelection(wrapper, sheet);
                        [player dismissViewControllerAnimated:NO completion:done];
                    }];
                });
            };
            if (expired) {
                SGRDropdownInterrupt(window);
                closed();
                return;
            }
            UIViewController *panel = [UIViewController new];
            panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
            sheet.followUp = panel;
            deadlines = [NSMutableArray array];
            invokeAction(credits);
            SGRDropdownInterrupt(window);
            HarnessWhen(@"Spotify row opened its follow-up", ^BOOL{
                return panel.viewIfLoaded.window && !panel.isBeingPresented && deadlines.count;
            }, ^{
                for (dispatch_block_t settle in deadlines.copy) settle();
                deadlines = nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                    CGPoint center = [panel.view convertPoint:CGPointMake(CGRectGetMidX(panel.view.bounds), CGRectGetMidY(panel.view.bounds)) toView:window];
                    UIView *hit = [window hitTest:center withEvent:nil];
                    check(panel.presentingViewController && !panel.isBeingDismissed && panel.view.window == window &&
                          [hit isDescendantOfView:panel.view], @"the follow-up stays visible and takes touches past settlement");
                    [panel dismissViewControllerAnimated:NO completion:closed];
                });
            });
        });
    };
    [player presentViewController:wrapper animated:NO completion:^{
        dispatch_async(dispatch_get_main_queue(), attach);
    }];
}

static void checkUnrelatedModal(UIViewController *player, SGRMenuAnchor *front, dispatch_block_t done) {
    [front beginSession];
    check([front openDropdown], @"legacy dropdown opened before unrelated presentation");
    [front.session requestSheet];
    UIWindow *window = player.view.window;
    UIViewController *panel = [UIViewController new];
    panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [player presentViewController:panel animated:NO completion:^{
        HarnessWhen(@"non-context modal interrupts the player menu", ^BOOL{
            return !SGRDropdownSource(window) && !front.session;
        }, ^{
            check(panel.view.window == window && panel.presentationController.containerView.alpha == 1,
                  @"the unrelated modal remains visible");
            [panel dismissViewControllerAnimated:NO completion:done];
        });
    }];
}

static void checkHiddenBacking(UIViewController *backing, UIWindow *player) {
    UIWindow *host = backing.view.window;
    UIView *container = backing.presentationController.containerView;
    check(host && host != player && container.window == host && container.alpha == 0 && !container.userInteractionEnabled,
          [NSString stringWithFormat:@"backing is invisible and cannot take touches (host %@, container %@)",
                                     host, container]);
}

static void reopenAfterDeadline(UIViewController *player, SGRMenuAnchor *front, BOOL repeated) {
    gTrack.mockURI = @"spotify:track:0123456789012345678901";
    gTrack.mockUID = @"dropped";
    [front beginSession];
    ChaptersButton *header = (id)front.session.spotify;
    NSUInteger fires = header.fires;
    check([front openDropdown], @"the first dropdown opens before Spotify responds");
    deadlines = [NSMutableArray array];
    [front.session requestSheet];
    SGRDropdownInterrupt(player.view.window);
    NSArray<dispatch_block_t> *expiry = deadlines.copy;
    deadlines = nil;
    if (!repeated) gTrack.mockURI = @"spotify:track:0123456789012345678902";
    gTrack.mockUID = @"current";
    [front beginSession];
    check([front openDropdown], @"the next dropdown opens before the first request expires");
    [front.session requestSheet];
    check(header.fires == fires + 1, @"the reopen waits for the first request deadline");
    for (dispatch_block_t block in expiry) block();
    check(header.fires == fires + 2, @"the reopened menu dispatches after the first request expires");
}

static void checkPlayerSuccessor(UIViewController *player, _TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet,
                                 dispatch_block_t done) {
    // The dropdown has closed, but the selected row fires on the following turn.
    deadlines = [NSMutableArray array];
    HarnessWhen(@"the selected row fired before settlement", ^BOOL{
        return sheet.picked && deadlines.count;
    }, ^{
        NSArray<dispatch_block_t> *settlement = deadlines.copy;
        deadlines = nil;
        UIWindow *window = player.view.window;
        __auto_type options = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
        UINavigationController *panel = [[UINavigationController alloc] initWithRootViewController:options];
        panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
        [player presentViewController:panel animated:NO completion:^{
            check(options.view.window == window && player.presentedViewController == panel,
                  @"the row's context-menu options open from the player");
            __auto_type excess = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
            excess.uri = sheet.uri;
            excess.modalPresentationStyle = UIModalPresentationOverFullScreen;
            [player presentViewController:excess animated:NO completion:^{
                checkHiddenBacking(excess, window);
                for (dispatch_block_t settle in settlement) settle();
                HarnessWhen(@"settlement removes the backing and the excess track sheet", ^BOOL{
                    return !sheet.view.window && !excess.view.window && !excess.presentingViewController;
                }, ^{
                    CGPoint point = [options.view convertPoint:CGPointMake(CGRectGetMidX(options.view.bounds),
                                                                          CGRectGetMidY(options.view.bounds)) toView:window];
                    check(player.presentedViewController == panel && panel.presentationController.containerView.alpha == 1 &&
                          [[window hitTest:point withEvent:nil] isDescendantOfView:options.view],
                          @"the options stay visible and interactive after the backing settles");
                    [panel dismissViewControllerAnimated:NO completion:done];
                });
            }];
        }];
    });
}

static void checkDroppedRequest(UIViewController *player, SGRMenuAnchor *front, BOOL repeated, dispatch_block_t done) {
    reopenAfterDeadline(player, front, repeated);
    __auto_type sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    sheet.uri = gTrack.mockURI;
    sheet.checked = YES;
    LazyPlayerWrapper *wrapper = [LazyPlayerWrapper new];
    wrapper.sheet = sheet;
    UIViewController *backing = repeated ? (UIViewController *)wrapper : sheet;
    backing.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [player presentViewController:backing animated:NO completion:^{
        checkHiddenBacking(backing, player.view.window);
        HarnessWhen(@"a dropped request yields the live checked row to the reopen", ^BOOL{
            return front.session.presented == backing && findAction(displayedMenu.children, @"spotify.id:39").state == UIMenuElementStateOn;
        }, ^{
            invokeAction(findAction(displayedMenu.children, @"spotify.id:39"));
            SGRDropdownInterrupt(player.view.window);
            dispatch_block_t verify = ^{
                HarnessWhen(@"the backing closes after selection", ^BOOL{
                    return !sheet.view.window && !backing.presentingViewController;
                }, ^{
                    check([sheet.picked isEqual:@"Credits"], repeated ? @"repeat UID change fires B's row" : @"track change fires B's row");
                    done();
                });
            };
            if (repeated) checkPlayerSuccessor(player, sheet, verify);
            else verify();
        });
    }];
}

typedef NS_ENUM(NSUInteger, SecondArrival) {
    BeforeCompletion,
    WhileOpen,
    AfterClose,
    AfterCancel,
};

static void checkSameTrackArrivals(UIViewController *player, SGRMenuAnchor *front, SecondArrival timing, dispatch_block_t done) {
    reopenAfterDeadline(player, front, YES);
    UIWindow *window = player.view.window;
    __auto_type first = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    __auto_type second = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    first.uri = second.uri = gTrack.mockURI;
    if (timing == AfterCancel) second.uri = nil;
    first.checked = second.checked = YES;
    LazyPlayerWrapper *wrapper = [LazyPlayerWrapper new];
    wrapper.sheet = first;
    wrapper.modalPresentationStyle = second.modalPresentationStyle = UIModalPresentationOverFullScreen;
    __block BOOL completedFirst = NO, completedSecond = NO;
    __block __weak UIWindow *firstHost;
    __block __weak UIWindow *secondHost;
    dispatch_block_t deliverSecond = ^{
        check(completedFirst == (timing != BeforeCompletion), @"the second sheet arrived at the requested completion boundary");
        [player presentViewController:second animated:NO completion:^{
            checkHiddenBacking(second, window);
            secondHost = second.view.window;
            completedSecond = YES;
        }];
    };
    if (timing == BeforeCompletion) wrapper.onAppearance = deliverSecond;
    [player presentViewController:wrapper animated:NO completion:^{
        checkHiddenBacking(wrapper, window);
        firstHost = wrapper.view.window;
        completedFirst = YES;
    }];
    HarnessWhen(@"live rows after overlapping same-track requests", ^BOOL{
        return completedFirst && front.session.presented &&
            findAction(displayedMenu.children, @"spotify.id:39").state == UIMenuElementStateOn;
    }, ^{
        UIViewController *live = front.session.presented;
        __auto_type chosen = live == wrapper ? first : second;
        __auto_type excess = live == wrapper ? second : first;
        UIAction *credits = findAction(displayedMenu.children, @"spotify.id:39");
        dispatch_block_t select = ^{
            check(SGRDropdownSource(window) == front && live == front.session.presented &&
                  live.presentingViewController && chosen.view.window && !live.isBeingDismissed,
                  @"the same live backing remains usable on the open dropdown");
            if (timing != AfterCancel) invokeAction(credits);
            SGRDropdownInterrupt(window);
            if (timing == AfterClose || timing == AfterCancel) deliverSecond();
            HarnessWhen(@"both same-track presentations and the temporary host retired", ^BOOL{
                UIWindow *temporary = live == wrapper ? secondHost : firstHost;
                return completedSecond && !wrapper.presentingViewController && !second.presentingViewController &&
                    !first.view.window && !second.view.window && !temporary;
            }, ^{
                check((timing == AfterCancel ? !chosen.picked : [chosen.picked isEqual:@"Credits"]) &&
                      !excess.picked && !player.presentedViewController,
                      timing == AfterCancel ? @"a late response after cancellation fires no row" :
                      @"only the retained backing executed the selected action");
                done();
            });
        };
        if (timing == AfterClose || timing == AfterCancel) {
            select();
            return;
        }
        if (timing == WhileOpen) deliverSecond();
        HarnessWhen(@"excess presentation drained without closing the live one", ^BOOL{
            return completedSecond && !excess.view.window;
        }, select);
    });
}

static void checkReopenAndWrapperCases(UIViewController *player, SGRMenuAnchor *front, dispatch_block_t done) {
    dispatch_block_t wrappers = ^{
        checkLatePlayerChild(player, front, NO, ^{
            checkLatePlayerChild(player, front, YES, ^{
                checkUnrelatedModal(player, front, done);
            });
        });
    };
    checkDroppedRequest(player, front, NO, ^{
        checkDroppedRequest(player, front, YES, ^{
            checkSameTrackArrivals(player, front, WhileOpen, ^{
                checkSameTrackArrivals(player, front, BeforeCompletion, ^{
                    checkSameTrackArrivals(player, front, AfterClose, ^{
                        checkSameTrackArrivals(player, front, AfterCancel, wrappers);
                    });
                });
            });
        });
    });
}

static void checkDelayedSheet(UIWindowScene *scene, dispatch_block_t done) {
    dropdown = YES;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    UIViewController *player = [UIViewController new];
    window.rootViewController = player;
    window.hidden = NO;
    ChaptersButton *header = [[ChaptersButton alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    [player.view addSubview:header];
    SGRMenuItems items = ^NSArray *(UIButton *button) { return @[]; };
    SGRMenuKind kind = ^NSString *{ return @"track"; };
    SGRMenuAnchor *front = (id)SGRSystemMenuButtonIn(player.view, header, nil, items, kind);
    gTrack.mockUID = @"first";
    [front beginSession];
    [front.session menu];
    front.session.displayed = YES;
    deadlines = [NSMutableArray array];
    [front.session requestSheet];
    check(header.fires == 1, @"first occurrence asked for a sheet");
    [header removeFromSuperview];
    [front.session menuEnded];
    gTrack.mockUID = @"repeat";
    ChaptersButton *replacement = [[ChaptersButton alloc] initWithFrame:header.frame];
    [player.view addSubview:replacement];
    SGRSystemMenuButtonIn(player.view, replacement, nil, items, kind);
    [front beginSession];
    [front.session menu];
    front.session.displayed = YES;
    __block NSArray *delivered;
    deferredProvider(front.session)(^(NSArray *rows) { delivered = rows; });
    check(header.fires == 1 && !replacement.fires, @"same URI, different UID waits for the earlier outstanding presentation");
    NSArray<dispatch_block_t> *firstDeadlines = deadlines.copy;
    deadlines = nil;
    for (dispatch_block_t expiry in firstDeadlines) expiry();
    check(replacement.fires == 1, @"the original request deadline dispatches the reopened menu's request");
    LazyPlayerWrapper *wrapper = [LazyPlayerWrapper new];
    wrapper.modalPresentationStyle = UIModalPresentationOverFullScreen;
    __auto_type old = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    old.old = YES;
    wrapper.sheet = old;
    [player presentViewController:wrapper animated:NO completion:^{
        checkHiddenBacking(wrapper, window);
        check(!delivered && !front.session.presented && !old.picked,
              @"late unidentifiable wrapper cannot supply rows or actions to the repeated track");
        HarnessWhen(@"old wrapper drained and second header dispatched", ^BOOL{
            return !wrapper.presentingViewController && replacement.fires == 1;
        }, ^{
            __auto_type sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
            sheet.checked = YES;
            __auto_type table = [_TtC24ContextMenu_InternalImplP33_8435B466A27588C97AB8E35FE583992A20ContextMenuTableView new];
            sheet.tableView = table;
            table.delegate = sheet;
            table.dataSource = sheet;
            sheet.modalPresentationStyle = UIModalPresentationOverFullScreen;
            [player presentViewController:sheet animated:NO completion:^{
                HarnessWhen(@"current sheet supplies live rows", ^BOOL{ return delivered && displayedMenu; }, ^{
                    checkHiddenBacking(sheet, window);
                    check(front.session.presented == sheet && [actionTitles(delivered) isEqual:@[@"Credits"]] && !old.picked,
                          @"only the second presentation supplies the repeated track's actions");
                    checkLiveLayouts(front, sheet);
                    HarnessWhen(@"fresh selection on the updated sheet", ^BOOL{ return sheet.picked != nil; }, ^{
                        check([sheet.picked isEqual:@"Credits"] && !old.picked, @"updated row fires on the correct sheet");
                        [front beginSession];
                        UIAction *queue = findAction([front.session menu].children, @"add to queue");
                        invokeAction(queue);
                        check(queue && queue.state == UIMenuElementStateOn && (queue.attributes & UIMenuElementAttributesDisabled) &&
                              !front.session.pick, @"pending reopen preserves checked disabled queue and rejects a disabled pick");
                        [front.session menuEnded];
                        gTrack.mockUID = @"next";
                        [front beginSession];
                        queue = findAction([front.session menu].children, @"add to queue");
                        invokeAction(queue);
                        check(queue && queue.state == UIMenuElementStateOff && !(queue.attributes & UIMenuElementAttributesDisabled) &&
                              front.session.pick, @"new occurrence starts with a fresh available quick action");
                        front.session.pick = nil;
                        [front.session menuEnded];
                        HarnessWhen(@"both reopened player sheets are gone", ^BOOL{
                            return !wrapper.view.window && !sheet.view.window && !sheet.presentingViewController;
                        }, ^{
                            checkReopenAndWrapperCases(player, front, ^{
                                window.hidden = YES;
                                done();
                            });
                        });
                    });
                });
            }];
        });
    }];
}

static void runChecks(UIWindowScene *scene) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    checkSheet();
    checkExpandedTrackSheet();
    checkTrackDropdown();
    checkWrappedTrackHighlight();
    checkTrackHighlightColors();
    checkAbandonedPage();
    checkSpotifyOptions();
    checkSpotifyIDShift();
    checkJamCache();
    checkCachedIdentity();
    checkOpenMigration();
    checkSharedIdentifier();
    checkColdTitles();
    checkPageMenus();
    checkUnavailablePage();

    // 1. Saved menu layout predating "chapters" gains ONE "chapters" entry without reordering saved items.
    [defaults setObject:@{@"main": @[@"sound", @"save", @"background"], @"more": @[@"queue", @"spotify"]} forKey:SGRKeyPlayerMenuLayout];
    NSDictionary *migrated = SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout);
    NSArray<NSString *> *mainIDs = migrated[@"main"];
    NSArray<NSString *> *moreIDs = migrated[@"more"];
    check(mainIDs.count >= 4 && [[mainIDs subarrayWithRange:NSMakeRange(0, 4)] isEqual:@[@"sound", @"save", @"customVideo", @"background"]],
          [NSString stringWithFormat:@"saved main order preserved verbatim (%@)", mainIDs]);
    check([moreIDs isEqualToArray:@[@"queue", @"spotify"]],
          [NSString stringWithFormat:@"saved more order preserved verbatim (%@)", moreIDs]);
    NSUInteger chaptersCount = 0;
    for (NSString *i in mainIDs) if ([i isEqualToString:@"chapters"]) chaptersCount++;
    for (NSString *i in moreIDs) if ([i isEqualToString:@"chapters"]) chaptersCount++;
    check(chaptersCount == 1 && [mainIDs containsObject:@"chapters"],
          [NSString stringWithFormat:@"migrated layout gains exactly 1 chapters entry in main (count=%lu)", (unsigned long)chaptersCount]);

    gTrack = [MockTrack new];
    gTrack.mockURI = @"spotify:episode:ep-with-chapters";
    gState = [MockState new];
    gState.mockTrack = gTrack;

    // 2. Build real player + FloatingElementsUnit + PlayerMenu.m "..." button.
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    window.rootViewController = [UIViewController new];
    window.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    window.hidden = NO;

    _TtC19NowPlaying_ViewImpl24NowPlayingViewController *npv = [_TtC19NowPlaying_ViewImpl24NowPlayingViewController new];
    npv.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    npv.view.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    [window addSubview:npv.view];

    UIView *stack = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 393, 300)];
    stack.accessibilityIdentifier = @"npv.bottomStackView";
    [npv.view addSubview:stack];

    _TtC20NowPlaying_ModesImpl20FloatingElementsUnit *floating = [_TtC20NowPlaying_ModesImpl20FloatingElementsUnit new];
    floating.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 36)];
    [stack addSubview:floating.view];

    UIView *titleUnit = [[UIView alloc] initWithFrame:CGRectMake(0, 40, 393, 64)];
    UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(32, 8, 329, 48)];
    UIView *titleLabel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 200, 48)];
    titleLabel.accessibilityIdentifier = @"now-playing-title-label";
    [row addArrangedSubview:titleLabel];
    [titleUnit addSubview:row];
    [stack addSubview:titleUnit];

    UIControl *spotifyHeaderMore = [[UIControl alloc] initWithFrame:CGRectMake(340, 60, 44, 44)];
    [npv.view addSubview:spotifyHeaderMore];
    SGRPlayerMenuWatch(spotifyHeaderMore);
    SGRPlayerMenuInTitleRow(titleLabel);

    UIButton *moreBtn = nil;
    for (UIView *v in row.subviews) {
        if ([v isKindOfClass:UIButton.class]) { moreBtn = (UIButton *)v; break; }
    }
    check(moreBtn != nil && SGRPlayerMenuAvailableIn(window), @"PlayerMenu.m mounted live ... button in title row");

    // Mount live podcast Chapters control in FloatingElementsUnit.
    ChaptersButton *chaptersCtrl = [[ChaptersButton alloc] initWithFrame:CGRectMake(24, 2, 110, 32)];
    chaptersCtrl.accessibilityIdentifier = @"nowplaying-npv-entity-segments-navigation-button";
    chaptersCtrl.accessibilityLabel = @"Chapters (4)";
    [floating.view addSubview:chaptersCtrl];

    [npv viewDidLayoutSubviews];
    [floating viewDidLayoutSubviews];
    check(chaptersCtrl.superview == floating.view && chaptersCtrl.alpha == 1
          && chaptersCtrl.layer.mask != nil && CGRectIsEmpty(chaptersCtrl.layer.mask.bounds)
          && !chaptersCtrl.userInteractionEnabled && chaptersCtrl.accessibilityElementsHidden,
          @"Chapters pill reversibly suppressed via empty 0x0 mask (authentic alpha=1 preserved)");

    // 3. Moving "chapters" to More submenu shows it ONLY in More and fires the enabled Chapters control once.
    [defaults setObject:@{@"main": @[@"save", @"hide", @"sound"], @"more": @[@"chapters", @"queue"]} forKey:SGRKeyPlayerMenuLayout];
    UIMenu *menuInMore = buildMenuForMoreButton(moreBtn);
    check(menuInMore != nil, @"built real UIMenu via ContextMenu.x + PlayerMenu.m");
    UIAction *topChapters = findAction(menuInMore.children, @"chapters");
    UIMenu *moreSubmenu = findSubmenu(menuInMore.children, @"More");
    UIAction *moreChapters = moreSubmenu ? findAction(moreSubmenu.children, @"chapters") : nil;
    check(topChapters == nil && moreChapters != nil,
          [NSString stringWithFormat:@"chapters placed in More appears ONLY inside More submenu (top=%@, more=%@)", topChapters, moreChapters]);
    check([moreChapters.title isEqualToString:@"Chapters (4)"],
          [NSString stringWithFormat:@"chapters menu item uses live localized label (got %@)", moreChapters.title]);

    invokeAction(moreChapters);
    check(chaptersCtrl.fires == 1, [NSString stringWithFormat:@"selecting chapters in More fires control once (fires=%lu)", (unsigned long)chaptersCtrl.fires]);

    // 4. Scenario 6a (A -> chapterless B): already-open A action fires NOTHING on URI switch even before pill hides;
    // once Spotify hides/disables/removes B's pill, reopening "..." omits Chapters and restores suppressed state.
    UIMenu *openMenu = buildMenuForMoreButton(moreBtn);
    UIMenu *openMore = findSubmenu(openMenu.children, @"More");
    UIAction *openChaptersAction = openMore ? findAction(openMore.children, @"chapters") : nil;
    check(openChaptersAction != nil, @"open menu captured live chapters action before episode change");

    gTrack.mockURI = @"spotify:episode:ep-without-chapters";
    invokeAction(openChaptersAction);
    check(chaptersCtrl.fires == 1,
          [NSString stringWithFormat:@"6a: selecting already-open A action after URI switch to B fires NOTHING (fires=%lu)", (unsigned long)chaptersCtrl.fires]);

    // Spotify hides/disables B's pill; reopening "..." omits Chapters and restores the pill's suppressed state.
    chaptersCtrl.hidden = YES;
    chaptersCtrl.enabled = NO;
    [floating viewDidLayoutSubviews];
    UIMenu *reopenAfterHideB = buildMenuForMoreButton(moreBtn);
    UIMenu *reopenAfterHideBMore = findSubmenu(reopenAfterHideB.children, @"More");
    check(findAction(reopenAfterHideB.children, @"chapters") == nil && (!reopenAfterHideBMore || findAction(reopenAfterHideBMore.children, @"chapters") == nil),
          @"6a: reopening menu after B pill hides/disables omits chapters");
    check(chaptersCtrl.layer.mask == nil && chaptersCtrl.userInteractionEnabled && !chaptersCtrl.accessibilityElementsHidden,
          @"6a: hiding/disabling B pill restores suppressed mask, interaction, and accessibility");

    // 5. Scenario 6b (A -> consecutive chaptered C reusing EXACT same control instance & EXACT same "Chapters" label
    // with NO relayout or label change): already-open A action fires NOTHING, while reopening "..." on C offers
    // Chapters and fires C's control once.
    gTrack.mockURI = @"spotify:episode:ep-a-reused";
    chaptersCtrl.hidden = NO;
    chaptersCtrl.enabled = YES;
    chaptersCtrl.alpha = 1;
    chaptersCtrl.accessibilityLabel = @"Chapters";
    [floating viewDidLayoutSubviews];
    UIMenu *openMenuA = buildMenuForMoreButton(moreBtn);
    UIMenu *openMoreA = findSubmenu(openMenuA.children, @"More");
    UIAction *openActionA = openMoreA ? findAction(openMoreA.children, @"chapters") : nil;
    check(openActionA != nil && [openActionA.title isEqualToString:@"Chapters"],
          @"6b: episode A offers Chapters before switching to consecutive chaptered C");

    gTrack.mockURI = @"spotify:episode:ep-c-reused";
    // No relayout, no label change, exact same chaptersCtrl instance:
    invokeAction(openActionA);
    check(chaptersCtrl.fires == 1,
          [NSString stringWithFormat:@"6b: already-open A action fires NOTHING on consecutive episode C (fires=%lu)", (unsigned long)chaptersCtrl.fires]);
    UIMenu *reopenOnC = buildMenuForMoreButton(moreBtn);
    UIMenu *reopenOnCMore = findSubmenu(reopenOnC.children, @"More");
    UIAction *chaptersOnC = reopenOnCMore ? findAction(reopenOnCMore.children, @"chapters") : nil;
    check(chaptersOnC != nil && [chaptersOnC.title isEqualToString:@"Chapters"],
          [NSString stringWithFormat:@"6b: reopening menu on consecutive episode C with reused control & identical label offers Chapters (got %@)", chaptersOnC.title]);
    invokeAction(chaptersOnC);
    check(chaptersCtrl.fires == 2,
          [NSString stringWithFormat:@"6b: selecting reopened Chapters on C fires reused control once (fires=%lu)", (unsigned long)chaptersCtrl.fires]);

    // 6. Negative check: empty/nil current URI MUST NOT offer Chapters and MUST NOT suppress native pill.
    for (id emptyURI in @[NSNull.null, @""]) {
        gTrack.mockURI = emptyURI == NSNull.null ? nil : emptyURI;
        [floating viewDidLayoutSubviews];
        UIMenu *noURIMenu = buildMenuForMoreButton(moreBtn);
        UIMenu *noURIMore = findSubmenu(noURIMenu.children, @"More");
        check(findAction(noURIMenu.children, @"chapters") == nil && (!noURIMore || findAction(noURIMore.children, @"chapters") == nil),
              [NSString stringWithFormat:@"empty URI (%@) omits Chapters from menu", emptyURI == NSNull.null ? @"nil" : @"\"\""]);
        check(chaptersCtrl.layer.mask == nil && chaptersCtrl.alpha == 1 && chaptersCtrl.userInteractionEnabled && !chaptersCtrl.accessibilityElementsHidden,
              [NSString stringWithFormat:@"empty URI (%@) leaves native Chapters pill unsuppressed and interactive", emptyURI == NSNull.null ? @"nil" : @"\"\""]);
    }
    gTrack.mockURI = @"spotify:episode:ep-c-reused";
    [floating viewDidLayoutSubviews];

    // 7. Even if URI is unchanged, hiding/disabling the pill blocks stale open action.
    UIMenu *openMenuC = buildMenuForMoreButton(moreBtn);
    UIMenu *openMoreC = findSubmenu(openMenuC.children, @"More");
    UIAction *openActionC = openMoreC ? findAction(openMoreC.children, @"chapters") : nil;
    chaptersCtrl.hidden = YES;
    chaptersCtrl.enabled = NO;
    invokeAction(openActionC);
    check(chaptersCtrl.fires == 2, [NSString stringWithFormat:@"selecting stale open action after pill hides fires NOTHING (fires=%lu)", (unsigned long)chaptersCtrl.fires]);

    // Next menu build omits chapters completely.
    [floating viewDidLayoutSubviews];
    UIMenu *nextMenu = buildMenuForMoreButton(moreBtn);
    UIMenu *nextMore = findSubmenu(nextMenu.children, @"More");
    check(findAction(nextMenu.children, @"chapters") == nil && (!nextMore || findAction(nextMore.children, @"chapters") == nil),
          @"next menu after pill hides omits chapters");

    // 8. HR B-02: Spotify fading a suppressed Chapters pill to alpha=0 alone makes it non-live and preserves alpha=0 on restore.
    chaptersCtrl.hidden = NO;
    chaptersCtrl.enabled = YES;
    chaptersCtrl.alpha = 1;
    [floating viewDidLayoutSubviews];
    UIMenu *beforeAlphaFade = buildMenuForMoreButton(moreBtn);
    UIMenu *beforeAlphaMore = findSubmenu(beforeAlphaFade.children, @"More");
    UIAction *alphaOpenAction = beforeAlphaMore ? findAction(beforeAlphaMore.children, @"chapters") : nil;
    check(alphaOpenAction != nil, @"chapters live before alpha=0 fade");
    chaptersCtrl.alpha = 0;
    invokeAction(alphaOpenAction);
    check(chaptersCtrl.fires == 2,
          [NSString stringWithFormat:@"Spotify alpha=0 fade on Chapters pill blocks stale action (fires=%lu)", (unsigned long)chaptersCtrl.fires]);
    UIMenu *afterAlphaFade = buildMenuForMoreButton(moreBtn);
    UIMenu *afterAlphaMore = findSubmenu(afterAlphaFade.children, @"More");
    check(findAction(afterAlphaFade.children, @"chapters") == nil && (!afterAlphaMore || findAction(afterAlphaMore.children, @"chapters") == nil),
          @"reopened menu after alpha=0 fade omits chapters");
    check(chaptersCtrl.layer.mask == nil && chaptersCtrl.alpha == 0 && chaptersCtrl.userInteractionEnabled,
          @"restoration after alpha=0 fade removes mask and preserves Spotify alpha=0");

    // HR B-02: Natively userInteractionEnabled=NO Chapters pill is NOT treated as live or offered in menu.
    chaptersCtrl.alpha = 1;
    chaptersCtrl.userInteractionEnabled = NO;
    [floating viewDidLayoutSubviews];
    UIMenu *nonInteractiveMenu = buildMenuForMoreButton(moreBtn);
    UIMenu *nonInteractiveMore = findSubmenu(nonInteractiveMenu.children, @"More");
    check(chaptersCtrl.layer.mask == nil && findAction(nonInteractiveMenu.children, @"chapters") == nil
          && (!nonInteractiveMore || findAction(nonInteractiveMore.children, @"chapters") == nil),
          @"natively non-interactive Chapters pill is not suppressed or offered in menu");

    // Also test fallback title when control has no accessibilityLabel or button title.
    gTrack.mockURI = @"spotify:episode:ep-fallback";
    chaptersCtrl.userInteractionEnabled = YES;
    chaptersCtrl.accessibilityLabel = nil;
    [defaults removeObjectForKey:SGRKeyPlayerMenuLayout];
    [floating viewDidLayoutSubviews];
    UIMenu *fallbackMenu = buildMenuForMoreButton(moreBtn);
    UIAction *fallbackAction = findAction(fallbackMenu.children, @"chapters");
    check(fallbackAction && [fallbackAction.title isEqualToString:@"Chapters"],
          [NSString stringWithFormat:@"empty control label falls back to localized Chapters (got %@)", fallbackAction.title]);

    UIView *sheet = [UIView new], *header = [UIView new];
    header.accessibilityIdentifier = @"Components.UI.ContextMenuHeader";
    header.accessibilityLabel = @"한 숨, 최유리";
    [sheet addSubview:header];
    UILabel *song = [UILabel new], *artist = [UILabel new];
    song.accessibilityIdentifier = artist.accessibilityIdentifier = @"Encore.Label-internal";
    song.text = @"한 숨";
    artist.attributedText = [[NSAttributedString alloc] initWithString:@"최유리"];
    [header addSubview:song];
    [header addSubview:artist];
    UIView *root = nil;
    UILabel *heading = nil;
    UILabel *label = SGSongMenuArtistLabel(sheet, &root, &heading);
    check([heading.text isEqual:@"한 숨"], @"sheet exposes the song title for the blocked list");
    SGSongMenuSetSubtitle(root, label, SGSongMenuSubtitle(label.text, @"Record"));
    SGSongMenuSetSubtitle(root, label, SGSongMenuSubtitle(label.text, @"Record"));
    check([song.text isEqual:@"한 숨"] && [artist.text isEqual:@"최유리 • Record"] &&
          [header.accessibilityLabel isEqual:@"한 숨, 최유리 • Record"], @"Encore sheet updates the subtitle and VoiceOver exactly once");

    id previous = [defaults objectForKey:SGKeySongMenuAlbum];
    SGSetEnabled(SGKeySongMenuAlbum, YES);
    check(!buildMenuForMoreButton(moreBtn).title.length, @"episode keeps its untitled menu even with album metadata");
    check(!findAction(buildMenuForMoreButton(moreBtn).children, @"trackReleases"), @"episodes omit the release action");
    gTrack.mockURI = @"spotify:playlist:37i9dQZF1F5p3rmiWPIYgZ?track=spotify:track:0VjIjW4GlUZAMYd2vXMi3b";
    check(!buildMenuForMoreButton(moreBtn).title.length, @"track inside playlist query is not a song menu");
    gTrack.mockURI = @"spotify:track:0VjIjW4GlUZAMYd2vXMi3b?context=spotify:playlist:37i9dQZF1F5p3rmiWPIYgZ&rowId=abc";
    check([buildMenuForMoreButton(moreBtn).title isEqual:@"Artist, Guest • Record"], @"song menu shows all artists and album");
    UIWindow *wide = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 852, 393)];
    landscapeWindow = wide;
    playerView = npv.view;
    videoAnchor = nil;
    UIButton *wideMenu = SGRPlayerMenuIn(wide, ^{});
    buildMenuForMoreButton(wideMenu);
    check(wideMenu.window == wide && videoAnchor.window == window, @"landscape video opens in the portrait player window");
    landscapeWindow = nil;
    playerView = nil;
    invokeAction(findAction(buildMenuForMoreButton(moreBtn).children, @"blockSong"));
    check([SGBlockedSongs()[@"spotify:track:0VjIjW4GlUZAMYd2vXMi3b"] isEqual:@[@"Player title", @"Artist, Guest"]],
          @"player blocks the track, not its decorated menu title");
    SGSetSongBlocked(gTrack.mockURI, nil, nil, NO);
    check(findAction(buildMenuForMoreButton(moreBtn).children, @"trackReleases") != nil, @"player offers releases for a track with context");
    [defaults setObject:@{@"main":@[@"spotify"], @"more":@[], @"hidden":@[@"trackReleases"]} forKey:SGRKeyPlayerMenuLayout];
    check(!findAction(buildMenuForMoreButton(moreBtn).children, @"trackReleases"), @"hidden player release action is omitted");
    NSDictionary *legacyVideo = @{@"main": @[@"spotify"], @"more": @[@"background"]};
    [defaults setObject:legacyVideo forKey:SGRKeyPlayerMenuLayout];
    UITableViewController *videoEditor = editor();
    UIMenu *videoMenu = buildMenuForMoreButton(moreBtn);
    UIMenu *videoMore = findSubmenu(videoMenu.children, @"More");
    check([editorTitles(videoEditor, 1) isEqual:@[@"Music Video", @"Background"]] &&
          [[defaults dictionaryForKey:SGRKeyPlayerMenuLayout] isEqual:legacyVideo] &&
          !findSubmenu(videoMenu.children, @"Music Video") && findSubmenu(videoMore.children, @"Music Video"),
          @"old layouts keep Music Video in More without rewriting the preference");
    [videoEditor.tableView.dataSource tableView:videoEditor.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]
                                  toIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    videoMenu = buildMenuForMoreButton(moreBtn);
    videoMore = findSubmenu(videoMenu.children, @"More");
    check([editorTitles(videoEditor, 0).firstObject isEqual:@"Music Video"] &&
          findSubmenu(videoMenu.children, @"Music Video") && !findSubmenu(videoMore.children, @"Music Video") &&
          findAction(videoMore.children, @"background"), @"promoting Music Video leaves Background in More");
    SGSetEnabled(SGKeySongMenuAlbum, NO);
    check(!buildMenuForMoreButton(moreBtn).title.length, @"next song menu honors toggle off");
    checkPlayerRefresh((id)moreBtn, titleLabel, spotifyHeaderMore);
    if (previous) [defaults setObject:previous forKey:SGKeySongMenuAlbum];
    else [defaults removeObjectForKey:SGKeySongMenuAlbum];
    SGPrefsChanged();

    // 5. Verify English and Korean localized labels in shipped Retrine.bundle.
    const char *bundleEnv = getenv("RETRINE_BUNDLE");
    check(bundleEnv != NULL, @"RETRINE_BUNDLE path provided");
    NSString *bundlePath = bundleEnv ? [NSString stringWithUTF8String:bundleEnv] : @"";
    NSDictionary *en = [NSDictionary dictionaryWithContentsOfFile:[bundlePath stringByAppendingPathComponent:@"en.lproj/Localizable.strings"]];
    NSDictionary *ko = [NSDictionary dictionaryWithContentsOfFile:[bundlePath stringByAppendingPathComponent:@"ko.lproj/Localizable.strings"]];
    check([en[@"menu.chapters"] isEqualToString:@"Chapters"] && [en[@"player.video_switch.audio"] isEqualToString:@"Switch to audio"],
          [NSString stringWithFormat:@"English labels verified (chapters=%@, audio=%@)", en[@"menu.chapters"], en[@"player.video_switch.audio"]]);
    check([ko[@"menu.chapters"] isEqualToString:@"챕터"] && [ko[@"player.video_switch.audio"] isEqualToString:@"오디오로 전환"],
          [NSString stringWithFormat:@"Korean labels verified (chapters=%@, audio=%@)", ko[@"menu.chapters"], ko[@"player.video_switch.audio"]]);

    [defaults removeObjectForKey:SGRKeyPlayerMenuLayout];
    gTrack.mockURI = @"spotify:track:0VjIjW4GlUZAMYd2vXMi3b?context=spotify:playlist:37i9dQZF1F5p3rmiWPIYgZ";
    SGSetEnabled(SGKeyStock, YES);
    check(!findAction(buildMenuForMoreButton(moreBtn).children, @"trackColors"), @"stock does not inject song colors");
    [defaults setObject:@{@"main":@[@"spotify"], @"more":@[]} forKey:SGKeyNativeAlbumMenuLayout];
    check(!findAction(buildMenuForMoreButton(moreBtn).children, @"trackColors"), @"a legacy layout is not an opt-in");
    [defaults setObject:@{@"main":@[@"spotify", @"trackColors"], @"more":@[]} forKey:SGKeyNativeAlbumMenuLayout];
    check(findAction(buildMenuForMoreButton(moreBtn).children, @"trackColors") != nil, @"explicit native album layout enables the redesigned song entry");
    [defaults removeObjectForKey:SGKeyNativeAlbumMenuLayout];
    SGSetTrackColor(@"global", @"artist", @0);
    check(findAction(buildMenuForMoreButton(moreBtn).children, @"trackColors") != nil, @"explicit black in Appearance enables song colors on stock");
    SGSetEnabled(SGKeyStock, NO);
    SGSetTrackColor(@"global", @"artist", nil);
    UIAction *colorAction = findAction(buildMenuForMoreButton(moreBtn).children, @"trackColors");
    HARNESS_CHECK(colorAction != nil);
    invokeAction(colorAction);
    [((SGRMenuAnchor *)moreBtn).session menuEnded];
    HarnessWhen(@"player color page", ^BOOL{ return shownColors != nil; }, ^{
        check([shownColors isEqual:@"spotify:track:0VjIjW4GlUZAMYd2vXMi3b"], @"player opens song colors for the canonical subject");
        checkDelayedSheet(scene, ^{
            [defaults removeObjectForKey:SGRKeyPlayerMenuRows @".track"];
            printf("chapters-menu checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
            fflush(stdout);
            exit(failed ? 1 : 0);
        });
    });
}

@interface ChaptersCheckApp : UIResponder <UIWindowSceneDelegate>
@end
@implementation ChaptersCheckApp
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    HarnessWhen(@"active scene for sheet presentation", ^BOOL{
        return UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    }, ^{ checkReleases(^{ checkDeferredRows(^{ runChecks((UIWindowScene *)scene); }); }); });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
