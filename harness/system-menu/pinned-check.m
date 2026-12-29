// The pinned ⋯'s claim (Kit/SGRActionRow.m, SGRPinnedMoreRecentButton and SGRPinnedMoreRecentPage): what tells the system
// menu (Redesigned/ContextMenu/ContextMenu.x) and the playlist's rows on Spotify's sheet (Redesigned/Playlist/PlaylistMenu.x)
// that the sheet coming up is the page's. The real SGRPinnedMore over a page holding a stand-in for Spotify's ⋯, in a Mac
// Catalyst window: a press let go off the button claims nothing, and a tap claims the button and its page before Spotify's
// ⋯ runs, so a sheet Spotify presents from that call finds the claim. Last, the ⋯ drawn in the header info beside the
// cover: its tap still claims the playlist's page, so once the system menu has taken the sheet over (the real
// SGRPinnedMoreTaken, which ContextMenu.x's takeOver calls) the real PlaylistMenu.x puts the page's Sort and Mix rows on
// it. pinned-check.sh builds and runs it; exits nonzero on the first failure (../harness-fail.h).
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "../album/motion-player-double.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Playlist/Playlist.h"

// Spotify's context menu sheet as PlaylistMenu.x finds it: its class, a table as its view.
@interface _TtC24ContextMenu_InternalImpl25ContextMenuViewController : UIViewController
@end
@implementation _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)loadView {
    self.view = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 390, 600) style:UITableViewStylePlain];
}
@end

// PlaylistMenu.x as the tweak builds it (pinned-check.sh runs Logos on it), the redesign on.
#define SGRedesignedUI() YES
#include "PlaylistMenu.gen.m"
#undef SGRedesignedUI

#pragma mark - what the check does not build

// PlaylistRows.x: the curation row's page; this check hands PlaylistMenu.x none through a cell.
UIView *SGRPlaylistPageOf(UIView *view) { return nil; }
BOOL SGRPlaylistPageEditInfo(UIView *page, NSString **uri, NSString **spotifyName, NSString **spotifyDescription, UIView **anchor) { return NO; }
BOOL SGRPlaylistClosesCuration(void) { return NO; }
BOOL SGRPlaylistSelecting(UIView *chip) { return NO; }

// The accent hook (SGRAccent.x): Spotify's green.
#import "../shared/plain-check-stubs.h"
UIColor *SGRAccentColor(void) { return nil; }
BOOL SGMotionAppleMusicOn(void) { return YES; }
// Shared/AlbumQueue: the album's ⋯ records its album; no album here.
void SGAlbumQueueMarkSource(UIView *view) {}
// Shared/Player/SGLastTrack.m: no card here.
UIImage *SGPlaceholderArtwork(UIColor *tint) { return nil; }

#pragma mark - the check

// Spotify's ⋯: how often it ran, and the claim a sheet it presented from that call would have read. With sg_presents it
// presents its context menu sheet, which the system menu takes over as it comes (SGRPinnedMoreTaken).
static NSUInteger sg_spotifyTaps;
static UIView *sg_claimedButton, *sg_claimedPage;
static BOOL sg_presents;
static UIViewController *sg_sheet, *sg_root;

@interface PinnedCheckSpotify : NSObject
@end
@implementation PinnedCheckSpotify
+ (void)more {
    sg_spotifyTaps++;
    sg_claimedButton = SGRPinnedMoreRecentButton();
    sg_claimedPage = SGRPinnedMoreRecentPage();
    if (!sg_presents) return;
    sg_sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    SGRPinnedMoreTaken();
    [sg_root presentViewController:sg_sheet animated:NO completion:nil];
}
@end

// The words on the rows PlaylistMenu.x put in the sheet's table header, in order.
static NSArray<NSString *> *sheetRows(UIViewController *sheet, BOOL rtl) {
    [sheet.view setNeedsLayout];
    [sheet.view layoutIfNeeded];
    UIView *header = ((UITableView *)sheet.view).tableHeaderView;
    BOOL large = [sheet.view.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
    CGFloat height = header.bounds.size.height / 2;
    HARNESS_CHECK(large ? height > 56 : height == 56);
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (UIView *row in header.subviews) {
        if (row.hidden || !row.accessibilityLabel) continue;
        UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        if (row.semanticContentAttribute != direction) row.semanticContentAttribute = direction;
        [row layoutIfNeeded];
        CGFloat width = header.bounds.size.width;
        HARNESS_CHECK(width > 72 && CGRectEqualToRect(row.frame, CGRectMake(0, words.count * height, width, height)));
        UIImageView *glyph = nil;
        UILabel *word = nil;
        for (UIView *child in row.subviews) {
            if ([child isKindOfClass:UIImageView.class]) glyph = (id)child;
            if ([child isKindOfClass:UILabel.class]) word = (id)child;
        }
        HARNESS_CHECK(CGRectEqualToRect(glyph.frame, CGRectMake(rtl ? width - 40 : 16, round(height / 2 - 12), 24, 24)));
        HARNESS_CHECK(CGRectContainsRect(row.bounds, word.frame) && word.bounds.size.height >= floor(word.font.lineHeight));
        HARNESS_CHECK(word.font.pointSize == [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:sheet.view.traitCollection].pointSize);
        HARNESS_CHECK(CGRectGetMinX(word.frame) == (rtl ? 16 : 56) && CGRectGetMaxX(word.frame) == width - (rtl ? 56 : 16));
        HARNESS_CHECK(word.textAlignment == (rtl ? NSTextAlignmentRight : NSTextAlignmentLeft));
        HARNESS_CHECK([word.text isEqual:row.accessibilityLabel]);
        [words addObject:row.accessibilityLabel];
    }
    return words;
}

@interface PinnedFooterTable : UITableView
@property (nonatomic) NSUInteger footerAssignments;
@property (nonatomic) NSUInteger invalidations;
@end

@implementation PinnedFooterTable {
    UIView *_footer;
}
// Keep the simulated row offset instead of letting an empty table reposition the footer.
- (UIView *)tableFooterView { return _footer; }
- (void)setTableFooterView:(UIView *)footer {
    _footer = footer;
    self.footerAssignments++;
}
- (void)invalidateIntrinsicContentSize {
    self.invalidations++;
    [super invalidateIntrinsicContentSize];
}
@end

static void checkFooterLayout(void) {
    UIViewController *sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    PinnedFooterTable *table = [[PinnedFooterTable alloc] initWithFrame:CGRectMake(0, 0, 390, 600) style:UITableViewStylePlain];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 44)];
    table.tableHeaderView = header;
    sheet.view = table;
    [sheet viewDidLayoutSubviews];
    UIView *footer = table.tableFooterView;
    HARNESS_CHECK(table.tableHeaderView == header && CGSizeEqualToSize(footer.bounds.size, CGSizeMake(390, 112)));
    CGRect positioned = CGRectMake(0, 220, 390, 112);
    footer.frame = positioned;
    table.footerAssignments = table.invalidations = 0;
    [sheet viewDidLayoutSubviews];
    [sheet viewDidLayoutSubviews];
    HARNESS_CHECK(table.footerAssignments == 0 && table.invalidations == 0);
    HARNESS_CHECK(CGRectEqualToRect(footer.frame, positioned));

    table.frame = CGRectMake(0, 0, 430, 600);
    table.invalidations = 0;
    [sheet viewDidLayoutSubviews];
    HARNESS_CHECK(table.footerAssignments == 1 && table.invalidations == 1);
    HARNESS_CHECK(table.tableFooterView == footer && CGRectEqualToRect(footer.frame, CGRectMake(0, 220, 430, 112)));
}

static void runCheck(UIWindow *window) {
    window.traitOverrides.displayScale = 3;
    window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    sg_root = window.rootViewController;
    UIView *page = [[UIView alloc] initWithFrame:window.bounds];
    [window.rootViewController.view addSubview:page];
    UIButton *spotify = [UIButton systemButtonWithImage:[UIImage systemImageNamed:@"ellipsis"] target:PinnedCheckSpotify.class action:@selector(more)];
    spotify.frame = CGRectMake(300, 400, 44, 44);
    [page addSubview:spotify];
    static char key;
    SGRMirrorButton *more = SGRPinnedMore(page, &key, spotify);
    if (!more.window || more.hidden) HARNESS_FAIL(@"the pinned ⋯ is not on the page");

    SGRMirrorButton *state = [[SGRMirrorButton alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    __block NSUInteger reads = 0;
    state.readState = ^BOOL(BOOL *on) { reads++; *on = NO; return YES; };
    state.stateOffSymbol = @"plus";
    state.stateOnSymbol = @"checkmark";
    [page addSubview:state];
    [state feedFrom:spotify];
    NSTimer *timer = [state valueForKey:@"downloadTimer"];
    HARNESS_CHECK(timer.valid && timer.timeInterval == 2);
    harnessSettledPlayerField = page;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(!timer.valid && ![state valueForKey:@"downloadTimer"]);
    NSUInteger before = reads;
    harnessSettledPlayerField = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(reads == before + 1 && [[state valueForKey:@"downloadTimer"] isValid]);
    [state removeFromSuperview];

    __block UIView *anchor;
    for (NSNumber *rtl in @[@YES, @NO]) {
        page.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        SGRPinnedMore(page, &key, spotify);
        SGRPinnedShare(page, @"Share", ^(UIView *sender) { anchor = sender; });
        [page layoutIfNeeded];
        CGPoint center = CGPointMake(more.center.x + (rtl.boolValue ? 44 : -44), more.center.y);
        UIControl *share = (id)[page hitTest:center withEvent:nil];
        HARNESS_CHECK([share.accessibilityLabel isEqual:@"Share"] && [page hitTest:more.center withEvent:nil] == more);
        UIView *glass = share.subviews.firstObject;
        HARNESS_CHECK(CGRectEqualToRect([glass convertRect:glass.bounds toView:page], CGRectUnion(share.frame, more.frame)));
        anchor = nil;
        if (rtl.boolValue) HARNESS_CHECK([share accessibilityActivate]);
        else [share sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(anchor == share && !SGRPinnedMoreRecentButton() && !SGRPinnedMoreRecentPage());
        SGRPinnedShare(page, @"Share", nil);
        [page layoutIfNeeded];
        HARNESS_CHECK(share.hidden && !more.subviews.firstObject.hidden && more.subviews.firstObject.bounds.size.width == 44);
    }
    NSLog(@"[harness] PASS paired Share hit, anchor, independent menu claim and unpair in both directions");

    // A finger pressed on the ⋯, dragged off it and lifted: UIKit sends the touch down, then a touch up outside.
    [more sendActionsForControlEvents:UIControlEventTouchDown];
    [more sendActionsForControlEvents:UIControlEventTouchUpOutside];
    if (sg_spotifyTaps || SGRPinnedMoreRecentButton() || SGRPinnedMoreRecentPage()) {
        HARNESS_FAIL(@"a press let go off the pinned ⋯ claims the next sheet: Spotify's ⋯ ran %lu times, claim button %@, page %@",
                     (unsigned long)sg_spotifyTaps, SGRPinnedMoreRecentButton(), SGRPinnedMoreRecentPage());
    }
    NSLog(@"[harness] PASS a press let go off the pinned ⋯ claims nothing");

    // A tap.
    [more sendActionsForControlEvents:UIControlEventTouchDown];
    [more sendActionsForControlEvents:UIControlEventTouchUpInside];
    if (sg_spotifyTaps != 1 || sg_claimedButton != more || sg_claimedPage != page) {
        HARNESS_FAIL(@"a tap on the pinned ⋯: Spotify's ⋯ ran %lu times and read the claim of button %@ and page %@",
                     (unsigned long)sg_spotifyTaps, sg_claimedButton, sg_claimedPage);
    }
    NSLog(@"[harness] PASS a tap on the pinned ⋯ claims it and its page before Spotify's ⋯ runs");

    // The playlist's page: Spotify's Sort in its header (SGRPlaylistTakeSort) and the curation row with Mix on it. In a
    // regular width with the cover beside the title, SGRHeaderInfo draws the ⋯ in itself (SGRHeaderInfo.m), and the
    // page lays out again without taking it back.
    UIButton *sort = [UIButton buttonWithType:UIButtonTypeSystem];
    sort.accessibilityLabel = @"Sort";
    [page addSubview:sort];
    SGRPlaylistTakeSort(page, sort);
    UIView *curation = [[UIView alloc] initWithFrame:CGRectMake(0, 500, 390, 44)];
    curation.accessibilityIdentifier = SGRPlaylistCurationIdentifier;
    UIButton *mix = [UIButton buttonWithType:UIButtonTypeSystem];
    mix.accessibilityIdentifier = @"ListPlatform.ToolbarActions.MixButton";
    mix.accessibilityLabel = @"Mix";
    [curation addSubview:mix];
    [page addSubview:curation];
    SGRHeaderInfo *info = [[SGRHeaderInfo alloc] initWithFrame:CGRectMake(0, 100, 390, 300)];
    [page addSubview:info];
    [info addSubview:more];
    if (SGRPinnedMore(page, &key, spotify) != more || more.superview != info) HARNESS_FAIL(@"the pinned ⋯ left the header info");
    sg_presents = YES;
    [more sendActionsForControlEvents:UIControlEventTouchDown];
    [more sendActionsForControlEvents:UIControlEventTouchUpInside];
    if (sg_spotifyTaps != 2 || !sg_sheet) {
        HARNESS_FAIL(@"a tap on the ⋯ in the header info: Spotify's ⋯ ran %lu times, sheet %@", (unsigned long)sg_spotifyTaps, sg_sheet);
    }
    if (SGRPinnedMoreRecentButton()) HARNESS_FAIL(@"the sheet taken over, the pinned ⋯ still claims the next one");
    for (UIContentSizeCategory category in @[UIContentSizeCategoryLarge, UIContentSizeCategoryAccessibilityMedium,
                                             UIContentSizeCategoryAccessibilityExtraExtraExtraLarge, UIContentSizeCategoryLarge]) {
        sg_sheet.view.traitOverrides.preferredContentSizeCategory = category;
        NSArray<NSString *> *rows = sheetRows(sg_sheet, [category isEqual:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge]);
        if (![rows isEqualToArray:(@[@"Sort", @"Mix"])]) {
            HARNESS_FAIL(@"the ⋯ in the header info: the taken sheet has rows %@, wanted the playlist's Sort and Mix", rows);
        }
    }
    sg_presents = NO;
    [more sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkFooterLayout();
    NSLog(@"[harness] PASS the ⋯ in the header info claims the playlist's page, whose Sort and Mix rows are on the taken sheet");
    printf("[harness] PASS pinned ⋯ claim\n");
    fflush(stdout);
    exit(0);
}

@interface PinnedCheckApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation PinnedCheckApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    self.window.rootViewController = [UIViewController new];
    // A key window during launch is not yet active for page polling.
    __block id key = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:nil usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:key];
        dispatch_async(dispatch_get_main_queue(), ^{ runCheck(self.window); });
    }];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ HARNESS_FAIL(@"timed out"); });
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(PinnedCheckApp.class));
    }
}
