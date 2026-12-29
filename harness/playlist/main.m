// A mock of Spotify's playlist page under its own class names and accessibility identifiers, built from
// trees/clean/playlist/01.txt, so Redesigned/Playlist can be laid out and looked at on the Mac.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../download-mock.h"
#import "Core/SGPrefs.h"
#import "Shared/ArtistProfile/SGArtistProfileStore.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRWide.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "../harness-wait.h"
#import "Redesigned/Kit/SGRField.h"
#import "../album/hero-veil-check.h"
#import "../album/detail-transition.h"
#import "../album/beside-check.h"
#import "../album/playing-ink-check.h"
#import "motion-check.h"

// A button's glass is first in its subviews; its glyph is first when it has never made one.
static UIView *glassOf(UIView *button) {
    UIView *glass = button.subviews.firstObject;
    return [glass isKindOfClass:UIImageView.class] ? nil : glass;
}

// The pinned pair on `page`: download by its identifier, ⋯ the other mirror button the page holds.
static void pinnedOn(UIView *page, SGRMirrorButton **download, SGRMirrorButton **more) {
    *download = nil;
    *more = nil;
    for (UIView *v in page.subviews) {
        if (![v isKindOfClass:SGRMirrorButton.class]) continue;
        if ([v.accessibilityIdentifier isEqualToString:@"Retrine.Album.Download"]) *download = (id)v;
        else *more = (id)v;
    }
}

static void checkCorner(UIView *page) {
    SGRMirrorButton *download, *more;
    pinnedOn(page, &download, &more);
    HARNESS_CHECK(more && !more.hidden && !download);
    HARNESS_CHECK(CGRectGetMaxX(more.frame) == page.bounds.size.width - 16 && more.frame.origin.y == page.window.safeAreaInsets.top);
    HARNESS_CHECK(glassOf(more) && !glassOf(more).hidden);
}

// The page's first frames, while the field holds it under its veil (SGRFieldHoldLimit) and a beat past: on every
// frame drawn the pinned ⋯ is never its glyph alone. Either its own glass shows, or download's capsule is under it
// and covers it, download right under ⋯ in the page so that nothing -- the veil -- is between the two. Read after
// each Core Animation commit. `freeze` stops the main thread for 4 s on the first frame under the veil, so that a
// screenshot catches it. The verdict is logged and kept for verifyMixActions.
static BOOL sg_holdChecked, sg_holdPassed;
static void watchPinnedHold(UIView *page, BOOL freeze) {
    __block NSUInteger frames = 0, veiled = 0, onCapsule = 0;
    __block BOOL failed = NO, frozen = !freeze, done = NO;
    __block CFTimeInterval start = 0;
    __block SGRArtworkField *heldField;
    CFRunLoopObserverRef observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopExit, true, 2000001,
                                                                       ^(CFRunLoopObserverRef obs, CFRunLoopActivity activity) {
        if (done) return;
        SGRMirrorButton *download, *more;
        pinnedOn(page, &download, &more);
        if (!more || more.hidden || !more.window) return;
        if (!start) start = CACurrentMediaTime();
        UIView *veil = nil;
        for (UIView *v in page.subviews) if ([NSStringFromClass(v.class) isEqualToString:@"SGRFieldVeil"]) veil = v;
        if (!veil && !veiled && !heldField) {
            heldField = [SGRArtworkField new];
            [heldField holdPage:page];
            veil = veilFind(page, @"SGRFieldVeil");
        }
        if (!veil && veiled) {
            done = YES;
            sg_holdChecked = YES;
            sg_holdPassed = !failed && veiled > 0;
            NSString *success = [NSProcessInfo.processInfo.arguments containsObject:@"tablet-entry"] ? @"OK" : @"PASS";
            NSLog(@"[harness] %@ pinned hold: %lu frames, %lu under the veil, %lu with ⋯ on download's capsule; ⋯ %@",
                  sg_holdPassed ? success : @"FAIL", (unsigned long)frames, (unsigned long)veiled, (unsigned long)onCapsule,
                  failed ? @"was drawn without glass" : @"never without glass");
            return;
        }
        frames++;
        if (veil) veiled++;
        // The veil itself: right under the pinned run (download, when the page has it, then ⋯), over everything else.
        if (veil && !failed) {
            NSUInteger v = [page.subviews indexOfObjectIdenticalTo:veil], lowest = [page.subviews indexOfObjectIdenticalTo:more];
            if (download) lowest = MIN(lowest, [page.subviews indexOfObjectIdenticalTo:download]);
            if (v + 1 != lowest) {
                failed = YES;
                NSLog(@"[harness] FAIL pinned hold: frame %lu, the veil at %lu is not right under the pinned buttons (lowest at %lu)",
                      (unsigned long)frames, (unsigned long)v, (unsigned long)lowest);
            }
        }
        UIView *own = glassOf(more);
        BOOL covered = own && !own.hidden;
        if (!covered && download && !download.hidden) {
            UIView *capsule = glassOf(download);
            NSUInteger d = [page.subviews indexOfObjectIdenticalTo:download], m = [page.subviews indexOfObjectIdenticalTo:more];
            CGRect shape = capsule ? [download convertRect:capsule.frame toView:page] : CGRectNull;
            covered = capsule && !capsule.hidden && d + 1 == m && CGRectContainsRect(CGRectInset(shape, -0.5, -0.5), more.frame);
            if (covered) onCapsule++;
        }
        if (!covered && !failed) {
            failed = YES;
            NSMutableArray *order = [NSMutableArray array];
            for (UIView *v in page.subviews) [order addObject:v == more ? @"more" : v == download ? @"download" : NSStringFromClass(v.class)];
            NSUInteger n = MIN(order.count, (NSUInteger)4);
            NSLog(@"[harness] FAIL pinned hold: frame %lu at %.0f ms, ⋯ drawn without glass; the page's top subviews %@", (unsigned long)frames,
                  (CACurrentMediaTime() - start) * 1000, [[order subarrayWithRange:NSMakeRange(order.count - n, n)] componentsJoinedByString:@" < "]);
        }
        if (!frozen && veil) {
            frozen = YES;
            // The veil's fade, already running in the harness, which reads its cover before the window shows, is
            // paused where it is, so the frame stays the one a held page draws while the main thread waits.
            CALayer *layer = veil.layer;
            layer.timeOffset = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
            layer.speed = 0;
            [CATransaction flush];
            layer.speed = 1;
            layer.timeOffset = 0;
        }
        if (veil && heldField && veiled == 1) [heldField showPage];
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    CFRelease(observer);
}

static void verifyDisabledDownload(SGRMirrorButton *mirror, UIControl *source, NSUInteger *fired);
static void verifyDisabledPlay(SGRPlayCapsule *play);

@interface _TtGC13Element_UIKit11ElementViewT_P_P__ : UIView @end
@implementation _TtGC13Element_UIKit11ElementViewT_P_P__ @end

@interface _TtC35NavigationUI_PlayButtonAnchoringKitP33_40EB37F091A87E4BD2B6ABB8A1ED66A520BarButtonContentView : UIView @end
@implementation _TtC35NavigationUI_PlayButtonAnchoringKitP33_40EB37F091A87E4BD2B6ABB8A1ED66A520BarButtonContentView @end

@interface _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView @end

@interface SilentPlaylistItem : UINavigationItem @end
@implementation SilentPlaylistItem
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    return ![key isEqualToString:@"rightBarButtonItems"] && [super automaticallyNotifiesObserversForKey:key];
}
@end

static UIView *barPlayContent(CGRect bounds) {
    return [[_TtC35NavigationUI_PlayButtonAnchoringKitP33_40EB37F091A87E4BD2B6ABB8A1ED66A520BarButtonContentView alloc] initWithFrame:bounds];
}

static void verifyBarPlay(UIViewController *page, SGRMirrorButton *more,
                          SGRPlayCapsule *play, UIView *headerPlay, void (^setState)(NSString *)) {
    UIWindow *window = page.view.window;
    void (^checkButtons)(void) = ^{
        HARNESS_CHECK(play.source == headerPlay && headerPlay.layer.mask);
        CGPoint center = [page.view convertPoint:more.center toView:window];
        HARNESS_CHECK(!more.hidden && [window hitTest:center withEvent:nil] == more);
    };
    checkButtons();
    setState(@"collapsed");
    UIView *element = [[_TtGC13Element_UIKit11ElementViewT_P_P__ alloc] initWithFrame:[page.view convertRect:more.frame toView:window]];
    UIView *content = barPlayContent(element.bounds);
    [element addSubview:content];
    UIView *disc = [[_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView alloc] initWithFrame:content.bounds];
    disc.accessibilityIdentifier = @"header-play-button";
    [content addSubview:disc];
    UIButton *target = [[UIButton alloc] initWithFrame:disc.bounds];
    [disc addSubview:target];
    UIBarButtonItem *anchored = [[UIBarButtonItem alloc] initWithCustomView:element];
    UIBarButtonItem *other = [[UIBarButtonItem alloc] initWithCustomView:[UIButton new]];
    UINavigationBar *bar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, window.bounds.size.width, 54)];
    UINavigationItem *album = [UINavigationItem new];
    [bar setItems:@[album] animated:NO];
    [album setRightBarButtonItems:@[anchored] animated:NO];
    [bar layoutIfNeeded];
    [disc setNeedsLayout];
    [disc layoutIfNeeded];
    HARNESS_CHECK(!anchored.hidden && element.userInteractionEnabled && !element.layer.mask);
    [album setRightBarButtonItems:nil animated:NO];
    [bar setItems:nil animated:NO];
    // Mount above the page to exercise hit testing even while UIKit is removing a hidden item's view.
    [window addSubview:element];
    element.frame = [page.view convertRect:more.frame toView:window];
    HARNESS_CHECK([window hitTest:element.center withEvent:nil] == target);
    NSArray *items = @[anchored, other];
    [page.navigationItem setRightBarButtonItems:items animated:YES];
    HARNESS_CHECK(anchored.hidden && [page.navigationItem.rightBarButtonItems containsObject:other] &&
                  !other.hidden && other.customView.userInteractionEnabled);
    checkButtons();
    [page.navigationItem setRightBarButtonItems:@[other] animated:NO];
    [element removeFromSuperview];
    setState(@"rest");
    checkButtons();
    setState(@"collapsed");
    anchored.hidden = NO;
    element.userInteractionEnabled = YES;
    [page.navigationItem setRightBarButtonItems:items animated:NO];
    HARNESS_CHECK(anchored.hidden && !element.userInteractionEnabled);
    [page.navigationItem setRightBarButtonItems:nil animated:NO];

    // Spotify can also fill Element after UIKit has installed the item.
    [content removeFromSuperview];
    UIView *empty = [[UIView alloc] initWithFrame:more.bounds];
    UIBarButtonItem *late = [[UIBarButtonItem alloc] initWithCustomView:empty];
    [bar setItems:@[page.navigationItem] animated:NO];
    [page.navigationItem setRightBarButtonItems:@[late] animated:NO];
    [bar layoutIfNeeded];
    HARNESS_CHECK(!late.hidden && [empty isDescendantOfView:bar]);
    [empty addSubview:content];
    [disc setNeedsLayout];
    [disc layoutIfNeeded];
    HARNESS_CHECK(late.hidden && !empty.userInteractionEnabled);
    page.navigationItem.rightBarButtonItems = nil;
    [bar setItems:nil animated:NO];
    setState(@"rest");
}

static void verifyMixActions(UIViewController *controller, BOOL independent, UIView *headerPlay, void (^setState)(NSString *)) {
    UIView *root = controller.view;
    NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
    SGRHeaderInfo *info = nil;
    while (pending.count) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if ([view isKindOfClass:SGRHeaderInfo.class]) { info = (id)view; break; }
        [pending addObjectsFromArray:view.subviews];
    }
    HARNESS_CHECK(info);
    SGRPlayCapsule *play = [info valueForKey:@"play"];
    SGRMirrorButton *trailing = [info valueForKey:@"trailing"];
    HARNESS_CHECK(play.superview == info);
    SGRMirrorButton *download = nil, *more = nil;
    [pending setArray:@[root]];
    while (pending.count) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if ([view.accessibilityIdentifier isEqualToString:@"Retrine.Header.Download"]) download = (id)view;
        else if ([view isKindOfClass:SGRMirrorButton.class] && view.superview.subviews.lastObject == view
                 && ![view isDescendantOfView:info]) more = (id)view;
        [pending addObjectsFromArray:view.subviews];
    }
    HARNESS_CHECK(more && !more.hidden);
    [more.superview layoutIfNeeded];
    // `rtl`: the page laid out right to left, where the pair is mirrored.
    BOOL rtl = [NSProcessInfo.processInfo.arguments containsObject:@"rtl"];
    UIView *page = more.superview;
    CGFloat W = page.bounds.size.width;
    HARNESS_CHECK((page.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) == rtl);
    HARNESS_CHECK(sg_holdChecked && sg_holdPassed);
    // ⋯ 16pt in from the page's right edge, or from its left one right to left.
    HARNESS_CHECK(rtl ? fabs(CGRectGetMinX(more.frame) - 16) < 0.5 : fabs(CGRectGetMaxX(more.frame) - (W - 16)) < 0.5);
    UIView *circle = glassOf(more);
    HARNESS_CHECK(circle && !circle.hidden && CGSizeEqualToSize(circle.bounds.size, CGSizeMake(44, 44)));
    HARNESS_CHECK(CGPointEqualToPoint(circle.center, CGPointMake(CGRectGetMidX(more.bounds), CGRectGetMidY(more.bounds))));
    SGRMirrorButton *shuffle = [info valueForKey:@"shuffle"];
    UIView *end = download ?: trailing;
    HARNESS_CHECK(fabs(CGRectGetMidX(CGRectUnion(shuffle.frame, end.frame)) - info.bounds.size.width / 2) < 1);
    if (independent) {
        HARNESS_CHECK(trailing.source && !trailing.hidden && download.source && !download.hidden && download.source != trailing.source);
        HARNESS_CHECK(download.superview == info && download.center.y == play.center.y);
        HARNESS_CHECK((rtl ? CGRectGetMinX(trailing.frame)-CGRectGetMaxX(download.frame) :
            CGRectGetMinX(download.frame)-CGRectGetMaxX(trailing.frame)) == 12);
        CGPoint hit = [info convertPoint:download.center toView:page.window];
        HARNESS_CHECK([page.window hitTest:hit withEvent:nil] == download);
        UIControl *source = (id)download.source;
        __block NSUInteger fired = 0;
        [source addAction:[UIAction actionWithHandler:^(UIAction *action) { fired++; }]
            forControlEvents:UIControlEventTouchUpInside];
        [download sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(fired == 1);
        verifyDisabledDownload(download, source, &fired);
        verifyBarPlay(controller, more, play, headerPlay, setState);
    } else {
        HARNESS_CHECK(!download || (download.superview == info && !download.hidden && trailing.hidden));
        HARNESS_CHECK(fabs(CGRectGetMidX(play.frame) - info.bounds.size.width / 2) < 1);
    }
    verifyDisabledPlay(play);
    NSDictionary *result = @{@"passed": @YES, @"independent_actions": @(independent), @"native_action_and_layout_verified": @YES};
    NSString *path = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
        stringByAppendingPathComponent:@"playlist-actions-verification.json"];
    [[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:nil]
        writeToFile:path atomically:YES];
    NSLog(@"[harness] PASS %@ action row", independent ? @"independent" : @"centered");
}

#pragma mark - Spotify's classes, by name

extern void SetPlaylistArtistPoster(UIImage *poster);

@interface _TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController : UIViewController
@property (nonatomic, copy) NSString *URI;
@end
@implementation _TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController @end

@interface MockCollectionArtistHeaderViewController : UIViewController @end
@implementation MockCollectionArtistHeaderViewController @end

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController : UIViewController
@property (nonatomic, strong) SilentPlaylistItem *playlistItem;
- (void)sgr_creatorFired;
- (void)sgr_pillFired:(UIView *)pill;
@end
static NSInteger sg_selectFired;
static BOOL sg_selectUnderSheet;
static void check(BOOL ok, NSString *what) { NSLog(@"[harness] %@ %@", ok ? @"PASS" : @"FAIL", what); }

@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (UINavigationItem *)navigationItem {
    if (!_playlistItem) _playlistItem = [SilentPlaylistItem new];
    return _playlistItem;
}
- (void)sgr_creatorFired { NSLog(@"[harness] the creator line opened the playlist's owner"); }
- (void)sgr_pillFired:(UIView *)pill {
    NSLog(@"[harness] the sheet fired Spotify's %@ pill", pill.accessibilityLabel);
    if (![pill.accessibilityIdentifier isEqualToString:@"PlaylistCuration.SelectButton"]) return;
    sg_selectFired++;
    ((UIControl *)pill).selected = !((UIControl *)pill).selected;
    sg_selectUnderSheet = self.presentedViewController != nil;
}
@end

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView : UIScrollView @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView @end

@interface _TtC42ListUXPlatformConsumers_DefaultToolbarImpl23DefaultToolbarElementUI : UIView @end
@implementation _TtC42ListUXPlatformConsumers_DefaultToolbarImpl23DefaultToolbarElementUI @end
// Encore's glyph view and the icon it is built from, which answers its own name: how the curation row tells
// Sort from Edit without reading the word on it.
@interface MockEncoreIcon : NSObject
@property (nonatomic, copy) NSString *name;
@end
@implementation MockEncoreIcon @end

@interface SPTEncoreIconView : UIView {
@public
    id icon;
}
@end
@implementation SPTEncoreIconView @end
@interface _TtC21Reprise_ActionsBarKit28ActionsBarChipCollectionView : UICollectionView <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *chips;
@property (nonatomic, weak) id target;
@end
@implementation _TtC21Reprise_ActionsBarKit28ActionsBarChipCollectionView
- (NSInteger)collectionView:(UICollectionView *)row numberOfItemsInSection:(NSInteger)section { return self.chips.count; }
- (CGSize)collectionView:(UICollectionView *)row layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    return CGSizeMake(90, 32);
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)row cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [row dequeueReusableCellWithReuseIdentifier:@"chip" forIndexPath:path];
    NSArray<NSString *> *chip = self.chips[path.item];
    UIButton *button = [[UIButton alloc] initWithFrame:cell.bounds];
    button.accessibilityIdentifier = chip[1];
    button.accessibilityLabel = [chip[0] stringByAppendingString:@" items"];
    [button addTarget:self.target action:@selector(sgr_pillFired:) forControlEvents:UIControlEventTouchUpInside];
    SPTEncoreIconView *icon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(12, 8, 16, 16)];
    MockEncoreIcon *glyph = [MockEncoreIcon new];
    glyph.name = chip[2];
    icon->icon = glyph;
    [button addSubview:icon];
    UILabel *word = [[UILabel alloc] initWithFrame:CGRectMake(36, 8, 50, 16)];
    word.text = chip[0];
    [button addSubview:word];
    [cell.contentView addSubview:button];
    return cell;
}
@end

static UIView *chipRow(UIView *cell, id target) {
    UIView *toolbar = [[_TtC42ListUXPlatformConsumers_DefaultToolbarImpl23DefaultToolbarElementUI alloc] initWithFrame:cell.bounds];
    [cell addSubview:toolbar];
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    layout.minimumLineSpacing = 8;
    _TtC21Reprise_ActionsBarKit28ActionsBarChipCollectionView *row = [[_TtC21Reprise_ActionsBarKit28ActionsBarChipCollectionView alloc]
        initWithFrame:CGRectMake(0, 8, cell.bounds.size.width, 32) collectionViewLayout:layout];
    row.target = target;
    row.chips = @[@[@"Add", @"PlaylistCuration.AddButton", @"plus"], @[@"Video", @"", @"video"], @[@"Edit", @"", @"edit"],
                  @[@"Sort", @"", @"sortDown"], @[@"Mix", @"ListPlatform.ToolbarActions.MixButton", @"mix"],
                  @[@"Select", @"PlaylistCuration.SelectButton", @"select"]];
    row.dataSource = row;
    row.delegate = row;
    [row registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"chip"];
    [toolbar addSubview:row];
    return toolbar;
}

// The page's view model, as the device showed it (2026-09-18): the header controller's defaultHeaderViewModel.
// `other` on the launch line makes it someone else's playlist, `liked` Liked Songs.
@interface MockViewModel : NSObject
@property (nonatomic, copy) NSString *playlistURI;
@property (nonatomic, copy) NSString *playlistName, *playlistDescription, *formatListType;
@property (nonatomic) BOOL isOwnedBySelf;
@end
@implementation MockViewModel @end

@interface MockHeaderController : NSObject
@property (nonatomic, strong) MockViewModel *defaultHeaderViewModel;
@end
@implementation MockHeaderController @end

@interface SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation : MockHeaderController
@end
@implementation SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation
- (id)initWithRootUIElements:(id)elements imageLoader:(id)loader contentComponent:(long long)component
               hasCreatorRow:(BOOL)creator shouldSnapToGrid:(BOOL)snap useEditIconPlaceholder:(BOOL)placeholder {
    return [super init];
}
- (CGFloat)headerHeight { return 238; }
- (double)minimumHeaderHeight { return 72; }
- (void)headerHeightDidChange:(double)minimum {}
@end
@interface CollectionSongs_PlaylistImplFixture : SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation @end
@implementation CollectionSongs_PlaylistImplFixture @end

@interface SPTFreeTierPlaylistEncoreHeaderViewController : UIViewController
@property (nonatomic, strong) MockHeaderController *headerController;
@property (nonatomic, copy) dispatch_block_t recount;
- (void)update;
- (void)entityHeaderViewController:(id)controller didUpdateVisibleRect:(CGRect)rect;
@end
@implementation SPTFreeTierPlaylistEncoreHeaderViewController
- (MockHeaderController *)headerController {
    if (!_headerController) {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        MockViewModel *model = [MockViewModel new];
        if ([args containsObject:@"liked"]) {
            model.playlistName = @"Liked Songs";
            model.formatListType = @"liked-songs";
        } else if ([args containsObject:@"mix"]) {
            model.playlistName = @"Indie Rock Mix";
        } else if ([args containsObject:@"other"]) {
            model.playlistName = @"Barre Beats";
            model.playlistDescription = @"All music for beat-driven barre classes. Some cool-downs too! I&#x27;m always adding to the list";
            if ([args containsObject:@"verify-detail"]) model.playlistURI = motionURI;
            if ([args containsObject:@"cover-beside"] || model.playlistURI)
                model.playlistDescription = @"All music for beat-driven barre classes, with gentle warm-ups and slow cool-downs. "
                    @"A collection of favourite songs for moving together, finding your rhythm and taking a little time for yourself.";
        } else {
            model.playlistName = @"crap.";
            model.isOwnedBySelf = YES;
        }
        _headerController = [MockHeaderController new];
        _headerController.defaultHeaderViewModel = model;
    }
    return _headerController;
}
// Spotify's own is what reports a scroll to the header; here it only gives the hook something to run after.
- (void)entityHeaderViewController:(id)controller didUpdateVisibleRect:(CGRect)rect {}
- (void)update { if (self.recount) self.recount(); }
@end

@interface _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout @end

// What a mix Spotify makes gets instead of the cover square (trees/continuous/4.txt:1066).
@interface _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView @end

@interface _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView : UIView @end
@implementation _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView @end

@interface _TtC19LegacyUI_ECMCoreKit13GradientView : UIView @end
@implementation _TtC19LegacyUI_ECMCoreKit13GradientView @end

@interface _TtC44PlaylistCuration_ExpandableTextElementKit18ExpandableTextView : UITextView @end
@implementation _TtC44PlaylistCuration_ExpandableTextElementKit18ExpandableTextView @end

@interface _TtCE13Encore_FaceKitO16EncoreFoundation6Encore12FacepileView : UIView @end
@implementation _TtCE13Encore_FaceKitO16EncoreFoundation6Encore12FacepileView @end

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell : UICollectionViewCell @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell @end

// What the element framework wraps a cell's content in, and what the device's tree shows between the
// playlist's Refresh cell and the black it paints (trees/continuous/1.txt:1919). It is a cell of its own,
// the full width of the one around it, so a clear that stops at the first nested cell stops before the paint.
@interface MockElementContentView : UICollectionViewCell @end
@implementation MockElementContentView @end

// A card inside a carousel: a cell too, but its own width, and its own color to keep.
@interface MockCardCell : UICollectionViewCell @end
@implementation MockCardCell @end

@interface _TtC19LegacyUI_ECMCoreKit10ScrollView : UIScrollView @end
@implementation _TtC19LegacyUI_ECMCoreKit10ScrollView @end

// The header view the find-on-page toolbar sits in, which PlaylistHeader.x conceals whole.
@interface _TtCO19LegacyUI_ECMCoreKit5Views10HeaderView : UIView @end
@implementation _TtCO19LegacyUI_ECMCoreKit5Views10HeaderView @end

// Spotify's ⋯ sheet: a table of rows the mod cannot read, whose header is what PlaylistMenu.x sets.
@interface _TtC24ContextMenu_InternalImpl25ContextMenuViewController : UIViewController
@property (nonatomic, strong) UITableView *table;
@end
@implementation _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.1 alpha:1];
    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 200, self.view.bounds.size.width, 400)];
    _table.backgroundColor = UIColor.clearColor;
    [self.view addSubview:_table];
}
@end

// The plain UIView Liked Songs' shuffle stack sits in: its own pass puts the stack back where Spotify's
// constraints want it, on the right of the row, which is what made the shuffle flash there on the phone.
@interface MockRightHost : UIView @end
@implementation MockRightHost
- (void)layoutSubviews {
    [super layoutSubviews];
    // As Auto Layout does it: center and bounds, never the frame or the transform.
    self.subviews.firstObject.bounds = CGRectMake(0, 0, 48, 48);
    self.subviews.firstObject.center = CGPointMake(76, 24);
}
@end

// Registers no action, as Spotify's Encore controls do: a tap on the redesign's Play reaches it only through accessibility.
static NSUInteger sg_condensedActivated;
@interface MockCondensedButton : UIControl @end
@implementation MockCondensedButton
- (BOOL)accessibilityActivate {
    sg_condensedActivated++;
    return YES;
}
@end

// Spotify enables and disables a button with no layout pass the redesign hears, so a mirror is never disabled as a
// control (it could not hear the source come back): it dims, carries the not-enabled trait, and every tap reads its
// source first. Disabled, the source must not be reached; enabled again with no feed in between, the next tap must
// reach it and clear the dim.
static BOOL dimmedMirror(UIControl *mirror) {
    BOOL trait = mirror.accessibilityTraits & UIAccessibilityTraitNotEnabled;
    return trait && ((UIView *)[mirror valueForKey:@"_glyph"]).alpha < 1 && mirror.enabled;
}
static BOOL undimmedMirror(UIControl *mirror) {
    BOOL trait = mirror.accessibilityTraits & UIAccessibilityTraitNotEnabled;
    return !trait && ((UIView *)[mirror valueForKey:@"_glyph"]).alpha == 1 && mirror.enabled;
}

static void verifyDisabledSource(UIControl *mirror, void (^setSourceEnabled)(BOOL), NSUInteger (^reached)(void), NSString *name) {
    NSUInteger before = reached();
    UIView *source = [mirror valueForKey:@"source"];
    setSourceEnabled(NO);
    [(id)mirror feedFrom:source];
    HARNESS_CHECK(dimmedMirror(mirror));
    [mirror sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(reached() == before && dimmedMirror(mirror));
    // Back on, with no feed: the tap reads the source, fires it and clears the dim.
    setSourceEnabled(YES);
    HARNESS_CHECK(dimmedMirror(mirror));
    [mirror sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(reached() == before + 1 && undimmedMirror(mirror));
    // Off again with no feed: the tap is refused and the mirror dims.
    setSourceEnabled(NO);
    [mirror sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(reached() == before + 1 && dimmedMirror(mirror));
    setSourceEnabled(YES);
    [mirror sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(reached() == before + 2 && undimmedMirror(mirror));
    NSLog(@"[harness] PASS %@ follows its source's enabled state", name);
}

static void verifyDisabledDownload(SGRMirrorButton *mirror, UIControl *source, NSUInteger *fired) {
    verifyDisabledSource(mirror, ^(BOOL on) { source.enabled = on; }, ^NSUInteger { return *fired; }, @"download mirror");
}

static void verifyDisabledPlay(SGRPlayCapsule *play) {
    UIControl *control = nil;
    NSMutableArray *pending = [NSMutableArray arrayWithObject:play.source];
    while (pending.count && !control) {
        UIView *view = pending.firstObject;
        [pending removeObjectAtIndex:0];
        if ([view isKindOfClass:MockCondensedButton.class]) control = (id)view;
        [pending addObjectsFromArray:view.subviews];
    }
    HARNESS_CHECK(control && undimmedMirror(play));
    verifyDisabledSource(play, ^(BOOL on) { control.enabled = on; }, ^NSUInteger { return sg_condensedActivated; }, @"play capsule");
    // Disabled only as the accessibility trait on the wrapping view.
    NSUInteger before = sg_condensedActivated;
    play.source.accessibilityTraits |= UIAccessibilityTraitNotEnabled;
    [play sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(sg_condensedActivated == before && dimmedMirror(play));
    play.source.accessibilityTraits &= ~UIAccessibilityTraitNotEnabled;
    [play sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(sg_condensedActivated == before + 1 && undimmedMirror(play));
}

#pragma mark - building the tree

static UIView *box(UIView *parent, Class cls, CGRect frame, NSString *identifier) {
    UIView *view = [[cls alloc] initWithFrame:frame];
    view.accessibilityIdentifier = identifier;
    [parent addSubview:view];
    return view;
}

static UILabel *label(UIView *parent, CGRect frame, NSString *text, CGFloat size, UIColor *color, NSString *identifier) {
    UIView *encore = box(parent, UIView.class, frame, identifier);
    UILabel *inner = [[UILabel alloc] initWithFrame:encore.bounds];
    inner.text = text;
    inner.font = [UIFont systemFontOfSize:size];
    inner.textColor = color;
    inner.accessibilityIdentifier = [identifier stringByAppendingString:@"-internal"];
    [encore addSubview:inner];
    return inner;
}

static UIImage *artwork(void) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(300, 300)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat components[] = {0.93, 0.30, 0.47, 1, 0.28, 0.12, 0.42, 1};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, NULL, 2);
        CGContextDrawLinearGradient(c, gradient, CGPointZero, CGPointMake(300, 300), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        [[UIColor colorWithWhite:1 alpha:0.35] setFill];
        for (int i = 0; i < 5; i++) {
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(30 + i * 50, 40 + (i % 3) * 60, 70, 70)] fill];
        }
    }];
}

static UIImage *playGlyph(void) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48, 48)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *path = [UIBezierPath bezierPath];
        [path moveToPoint:CGPointMake(19, 15)];
        [path addLineToPoint:CGPointMake(33, 24)];
        [path addLineToPoint:CGPointMake(19, 33)];
        [path closePath];
        [UIColor.blackColor setFill];
        [path fill];
    }];
}

static UIView *actionButton(UIView *row, CGRect frame, NSString *identifier, NSString *a11y) {
    UIView *action = box(row, UIView.class, frame, nil);
    UIView *element = box(action, UIView.class, action.bounds, nil);
    UIView *button = box(element, UIButton.class, element.bounds, identifier);
    button.accessibilityLabel = a11y;
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectInset(button.bounds, 12, 12)];
    NSDictionary *glyphs = @{@"Components.UI.AddToButton": @"plus", @"Components.UI.ContextMenuButton": @"ellipsis",
                             @"DownloadButton.Granular.None": @"arrow.down.circle", @"Components.UI.WatchFeedEntityExplorerButton": @"play.rectangle"};
    // Encore bakes the color into what it draws, and ⋯ sits in a Tertiary button, which draws it gray
    // (device 2026-09-20): drawn as an image of that color, not as a template to be tinted.
    BOOL tertiary = [identifier isEqualToString:@"Components.UI.ContextMenuButton"];
    UIImage *symbol = [UIImage systemImageNamed:glyphs[identifier] ?: @"circle"];
    if (tertiary) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:symbol.size];
        symbol = [[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor colorWithWhite:0.70 alpha:1] set];
            [symbol drawInRect:(CGRect){CGPointZero, symbol.size}];
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    glyph.image = symbol;
    glyph.tintColor = UIColor.whiteColor;
    [button addSubview:glyph];
    return action;
}

static NSString *trailingLabel(UIView *root) {
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:SGRHeaderInfo.class]) {
            UIView *trailing = [v valueForKey:@"trailing"];
            return trailing && !trailing.hidden ? trailing.accessibilityLabel : @"nothing";
        }
        [stack addObjectsFromArray:v.subviews];
    }
    return @"no header";
}

// Where the redesign's header drew the creator's picture and name, or that it drew none.
static NSString *creatorPictureState(UIView *root) {
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:SGRHeaderInfo.class]) {
            UIImageView *picture = nil;
            UILabel *name = nil;
            for (UIView *sub in v.subviews) {
                if ([sub isKindOfClass:UIImageView.class] && !sub.hidden && ((UIImageView *)sub).image) picture = (UIImageView *)sub;
                if ([sub isKindOfClass:UILabel.class] && [((UILabel *)sub).text isEqualToString:@"The Weeknd"]) name = (UILabel *)sub;
            }
            if (!picture) return [NSString stringWithFormat:@"none, name at %@", NSStringFromCGRect(name.frame)];
            return [NSString stringWithFormat:@"drawn at %@ radius %.0f, name at %@", NSStringFromCGRect(picture.frame),
                    picture.layer.cornerRadius, NSStringFromCGRect(name.frame)];
        }
        [stack addObjectsFromArray:v.subviews];
    }
    return @"no header";
}

// Liked Songs (trees/continuous/1.txt, 2026-09-18): the same page with no cover, a 238pt header, a column of
// only the title and the count (the count in a stack of its own, 314pt of label and a 56pt spacer), no add or
// more in the row, the play button 80x48 with its 48pt disc at x=16, and LiquidGlass.gradientContainer, the
// scrim Spotify fades in as the page scrolls. `liked` on the launch line builds it; at 3 s it is scrolled.
static void checkLikedActions(SGRHeaderInfo *info) {
    UIWindow *window = info.window;
    for (NSString *key in @[@"shuffle", @"play", @"download"]) {
        UIView *button = [info valueForKey:key];
        CGRect bounds = [button convertRect:button.bounds toView:window];
        HARNESS_CHECK(!CGRectIsEmpty(bounds) && CGRectContainsRect(SGRVisibleRectInWindow(button), bounds));
        UIView *hit = [window hitTest:CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)) withEvent:nil];
        HARNESS_CHECK([hit isDescendantOfView:button]);
    }
}

static void buildLikedSongs(UIViewController *page, UIScrollView *list, CGFloat W) {
    BOOL artistPage = [page isKindOfClass:_TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController.class];
    BOOL checkClip = [NSProcessInfo.processInfo.arguments containsObject:@"check-clip"];
    // With Footnote metadata the native 238pt layout leaves 9pt of travel. Half of that is 13½ pixels at 3x.
    CGFloat contentHeight = checkClip ? 239 : 238, findHeight = 72;
    UIViewController *headerVC = artistPage ? [MockCollectionArtistHeaderViewController new] : [SPTFreeTierPlaylistEncoreHeaderViewController new];
    [page addChildViewController:headerVC];
    UIView *header = headerVC.view;
    header.frame = CGRectMake(0, -findHeight, W, contentHeight + findHeight);
    header.accessibilityIdentifier = @"PL.Header";
    header.backgroundColor = UIColor.clearColor;
    [page.view addSubview:header];
    [headerVC didMoveToParentViewController:page];

    UIView *headerLayout = box(header, UIView.class, CGRectMake(0, findHeight, W, contentHeight), nil);
    UIView *clipping = box(headerLayout, UIView.class, headerLayout.bounds, @"_clippingView");
    UIView *background = box(clipping, UIView.class, clipping.bounds, @"_backgroundViewContainer");
    UIView *wash = box(background, UIView.class, background.bounds, nil);
    UIView *gradient = box(wash, _TtC19LegacyUI_ECMCoreKit13GradientView.class, wash.bounds, nil);
    gradient.backgroundColor = [UIColor colorWithRed:0.25 green:0.2 blue:0.7 alpha:1];
    UIView *safeArea = box(clipping, UIView.class, clipping.bounds, @"_safeAreaView");
    UIView *contentContainer = box(safeArea, UIView.class, header.frame, @"_headerContentContainer");
    UIView *contentView = box(contentContainer, UIView.class, headerLayout.frame, @"_contentViewContainer");
    UIView *layout = box(contentView, _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout.class, contentView.bounds, nil);

    UIView *slot = box(layout, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, CGRectMake(178.33, 68, 45.33, 45.33), nil);
    box(slot, UIView.class, slot.bounds, nil);

    // Loading, the block sits above the icon's slot (so the slot is the lowest child) and moves down after.
    UIView *block = box(layout, UIView.class, CGRectMake(0, 20, 386, 108.67), nil);
    if (!artistPage) block.clipsToBounds = YES;
    CGFloat loadedTop = contentHeight - block.bounds.size.height;
    if (checkClip) loadedTop = floor(loadedTop);
    dispatch_block_t finishLoading = ^{
        CGFloat restingOffset = 0;
        CGRect openingBadge = CGRectZero;
        CGFloat openingTitle = 0;
        if (checkClip) {
            if (!list.superview) {
                [layout layoutIfNeeded];
                UIView *info = veilFind(layout, @"SGRHeaderInfo");
                HARNESS_CHECK(info.window && !info.layer.mask);
                [page.view insertSubview:list belowSubview:header];
                [layout setNeedsLayout];
            }
            if (!artistPage) {
                list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
                list.contentInset = UIEdgeInsetsMake(header.bounds.size.height, 0, 0, 0);
            }
            restingOffset = artistPage ? -list.adjustedContentInset.top : -contentHeight;
            list.contentOffset = CGPointMake(0, restingOffset);
            [layout layoutIfNeeded];
            if (!artistPage) {
                SGRHeaderInfo *opening = (id)veilFind(layout, @"SGRHeaderInfo");
                [opening layoutIfNeeded];
                openingTitle = [veilTitle(opening) convertPoint:CGPointZero toView:layout].y;
                CALayer *art = layout.layer.sublayers.lastObject;
                openingBadge = art.frame;
                HARNESS_CHECK(art.contents && CGRectEqualToRect(art.bounds, CGRectMake(0, 0, 44, 44)));
                HARNESS_CHECK(CGRectGetMaxY(openingBadge) + 8 <= openingTitle && !opening.layer.mask);
                checkLikedActions(opening);
            }
        }
        block.frame = (CGRect){CGPointMake(0, loadedTop), block.bounds.size};
        [layout setNeedsLayout];
        [layout layoutIfNeeded];
        __block NSUInteger infos = 0;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:page.view];
        while (stack.count) {
            UIView *v = stack.lastObject; [stack removeLastObject];
            if ([v isKindOfClass:SGRHeaderInfo.class]) infos++;
            [stack addObjectsFromArray:v.subviews];
        }
        NSLog(@"[harness] liked: after loading, %lu redesign blocks on the page", (unsigned long)infos);
        if (checkClip) {
            SGRHeaderInfo *info = (id)veilFind(layout, @"SGRHeaderInfo");
            HARNESS_CHECK(info.window && !veilFind(header, @"SGRPlaylistHero"));
            BOOL collection = [page isKindOfClass:_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController.class];
            CALayer *badge = layout.layer.sublayers.lastObject;
            HARNESS_CHECK((badge.contents != nil) == collection);
            UIView *backdrop = veilFind(page.view, @"SGRLikedBackdrop");
            HARNESS_CHECK((backdrop != nil) == collection);
            if (collection) {
                SGRArtworkField *field = (id)page.view.subviews.firstObject;
                HARNESS_CHECK([field isKindOfClass:SGRArtworkField.class] && !field.resolvedColor);
                HARNESS_CHECK(page.view.subviews[1] == backdrop && CGRectEqualToRect(backdrop.frame, page.view.bounds));
                CAGradientLayer *gradient = (id)backdrop.layer;
                HARNESS_CHECK([gradient isKindOfClass:CAGradientLayer.class] && gradient.colors.count >= 2 &&
                              !CGColorEqualToColor((__bridge CGColorRef)gradient.colors.firstObject,
                                                   (__bridge CGColorRef)gradient.colors.lastObject));
                MockViewModel *model = ((SPTFreeTierPlaylistEncoreHeaderViewController *)headerVC).headerController.defaultHeaderViewModel;
                model.formatListType = nil;
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                HARNESS_CHECK(!badge.superlayer);
                HARNESS_CHECK(!backdrop.superview && !veilFind(page.view, @"SGRLikedBackdrop") && !field.resolvedColor);
                model.formatListType = @"liked-songs";
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                HARNESS_CHECK(badge.superlayer == layout.layer);
                HARNESS_CHECK(veilFind(page.view, @"SGRLikedBackdrop").window);
            }
            [info layoutIfNeeded];
            HARNESS_CHECK(!info.layer.mask);
            if (collection) checkLikedActions(info);
            CGRect rest = header.frame;
            void (^place)(CGFloat) = ^(CGFloat d) {
                header.frame = CGRectOffset(rest, 0, -d);
                list.contentOffset = CGPointMake(0, restingOffset + d);
            };
            UILabel *title = veilTitle(info), *compact = info.compactTitle;
            dispatch_block_t checkHandoff = ^{
                if (!collection || compact.alpha == 0 || badge.hidden || badge.opacity == 0 || !badge.superlayer) return;
                CGRect heart = [badge convertRect:badge.bounds toLayer:page.view.layer];
                HARNESS_CHECK(!CGRectIntersectsRect(heart, compact.frame));
            };
            HARNESS_CHECK(compact.superview == page.view && [compact.text isEqual:title.text]);
            CGFloat travel = [title convertPoint:CGPointZero toView:nil].y - veilBarLine(info);
            HARNESS_CHECK(travel > 0 && travel < 44 && title.alpha == 1 && compact.alpha == 0);
            CGFloat previous = 0;
            for (int i = 1; i <= 10; i++) {
                place(travel * i / 10);
                checkHandoff();
                if (i == 5) HARNESS_CHECK(list.contentOffset.y - restingOffset == travel / 2);
                HARNESS_CHECK(fabs(title.alpha + compact.alpha - 1) < 0.001);
                HARNESS_CHECK(compact.alpha >= previous && compact.alpha - previous < 0.25);
                if (i == 5 && fabs(compact.alpha - 0.5) >= 0.01)
                    HARNESS_FAIL(@"coverless midpoint: alpha %.5f, travel %.3f, offset %.3f from %.3f, inset %.3f reserved %.3f, title %.3f bar %.3f",
                                 compact.alpha, travel, list.contentOffset.y, restingOffset, list.adjustedContentInset.top,
                                 info.reservedTopInset, [title convertPoint:CGPointZero toView:nil].y,
                                 [compact convertPoint:CGPointMake(0, CGRectGetMaxY(compact.bounds)) toView:nil].y);
                previous = compact.alpha;
            }
            CGFloat mid = veilMidDistance(layout, place);
            HARNESS_CHECK(mid > 0 && !info.layer.mask);
            place(mid);
            veilCheckBarClip(info);
            HARNESS_CHECK(title.alpha == 0 && compact.alpha == 1);
            checkHandoff();
            if (artistPage) {
                UIBarButtonItem *select = [[UIBarButtonItem alloc] initWithCustomView:[UIButton new]];
                page.navigationItem.leftBarButtonItem = select;
                UIView *element = [_TtGC13Element_UIKit11ElementViewT_P_P__ new];
                [element addSubview:barPlayContent(element.bounds)];
                UIBarButtonItem *playItem = [[UIBarButtonItem alloc] initWithCustomView:element];
                [page.navigationItem setRightBarButtonItems:@[playItem] animated:YES];
                HARNESS_CHECK(playItem.hidden && element.layer.mask && !element.userInteractionEnabled);
                HARNESS_CHECK(page.navigationItem.leftBarButtonItem == select && !select.hidden);
                SGRPlayCapsule *play = [info valueForKey:@"play"];
                HARNESS_CHECK(play.source && play.source.layer.mask);
            }
            slot.bounds = CGRectMake(0, 0, 238, 238);
            slot.transform = CGAffineTransformMakeScale(0.19, 0.19);
            [layout setNeedsLayout];
            [layout layoutIfNeeded];
            place(-40);
            HARNESS_CHECK(title.alpha == 1 && compact.alpha == 0 && !info.layer.mask);
            place(0);
            slot.transform = CGAffineTransformIdentity;
            [layout setNeedsLayout];
            [layout layoutIfNeeded];
            if (collection) {
                HARNESS_CHECK(fabs(openingTitle - [title convertPoint:CGPointZero toView:layout].y) < 1 &&
                              fabs(CGRectGetMinY(openingBadge) - CGRectGetMinY(badge.frame)) < 1);
                HARNESS_CHECK(title && badge.superlayer == layout.layer && badge.contents);
                HARNESS_CHECK(CGRectEqualToRect(badge.bounds, CGRectMake(0, 0, 44, 44)));
                HARNESS_CHECK(CGRectGetMidX(badge.frame) == CGRectGetMidX(layout.bounds));
                HARNESS_CHECK(CGRectGetMaxY(badge.frame) < CGRectGetMinY([title convertRect:title.bounds toView:layout]));
                CGRect restingBadge = badge.frame;
                UIView *toolbar = box(contentView, UIView.class,
                    CGRectMake(0, CGRectGetMinY(badge.frame) - 44, W, 36), @"Components.Header.UI.Toolbar.Content");
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                HARNESS_CHECK(badge.superlayer && badge.bounds.size.height > 0 &&
                              CGRectGetMinY(badge.frame) >= CGRectGetMaxY(toolbar.frame) + 8);
                UIView *accessory = box(headerLayout, UIView.class, headerLayout.bounds, @"_topAccessoryViewContainer");
                [accessory addSubview:toolbar];
                accessory.alpha = 0;
                toolbar.frame = CGRectMake(16, [title convertPoint:CGPointZero toView:layout].y - 54, W - 32, 36);
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                HARNESS_CHECK(badge.superlayer == layout.layer && CGRectEqualToRect(badge.frame, restingBadge));
                CGRect titleFrame = title.frame;
                accessory.alpha = 1;
                for (NSNumber *distance in @[@16, @40, @16, @72, @136, @72, @0, @(-40), @0]) {
                    CGFloat pull = distance.doubleValue;
                    CGFloat stretch = MAX(0, pull - findHeight);
                    place(stretch - pull);
                    list.contentOffset = CGPointMake(0, restingOffset - pull);
                    accessory.hidden = pull <= 0;
                    wash.frame = CGRectMake(0, 0, W, contentHeight + stretch);
                    layout.frame = wash.frame;
                    block.frame = (CGRect){CGPointMake(0, loadedTop + stretch), block.bounds.size};
                    toolbar.frame = CGRectMake(16, openingTitle - 54, W - 32, 36);
                    [layout setNeedsLayout];
                    [layout layoutIfNeeded];
                    [info layoutIfNeeded];
                    HARNESS_CHECK(CGRectGetWidth(title.frame) == CGRectGetWidth(titleFrame) &&
                                  CGRectGetMidX(title.frame) == CGRectGetMidX(titleFrame));
                    if (!accessory.hidden) {
                        HARNESS_CHECK(!badge.superlayer);
                    } else if (pull == 0) {
                        HARNESS_CHECK(badge.superlayer == layout.layer && !badge.hidden && badge.opacity == 1 &&
                                      CGRectEqualToRect(badge.frame, restingBadge));
                    }
                }
            }
            HARNESS_CHECK(title.alpha == 1 && compact.alpha == 0 && !info.layer.mask);
            NSLog(@"[harness] PASS %@ coverless handoff over %.2fpt, rest and bounce", artistPage ? @"CollectionArtist" : @"Liked Songs", travel);
            if (!artistPage) {
                UIWindow *window = page.view.window;
                UIViewController *artist = [_TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController new];
                artist.traitOverrides.displayScale = 3;
                window.rootViewController = artist;
                UITableView *table = [[UITableView alloc] initWithFrame:window.bounds];
                table.accessibilityIdentifier = @"CollectionArtistView.tableView";
                buildLikedSongs(artist, table, W);
                return;
            }
            _TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController *artist = (id)page;
            artist.URI = @"spotify:user:_:collection:artist:1Xyo4u8uXC1ZmMpatF05PJ";
            UIImage *custom = veilRedStill();
            SetPlaylistArtistPoster(custom);
            HARNESS_CHECK(SGRPlaylistArtistPhoto(header, layout) == custom);
            [layout setNeedsLayout];
            [layout layoutIfNeeded];
            HARNESS_CHECK(SGRPlaylistArtistPhoto(header, layout) == custom);
            artist.URI = @"spotify:user:_:collection:artist:7n2wHs1TKAczGzO7Dd2rGr";
            HARNESS_CHECK(SGRPlaylistArtistPhoto(header, layout) != custom);
            artist.URI = @"spotify:user:_:collection:artist:1Xyo4u8uXC1ZmMpatF05PJ";
            SetPlaylistArtistPoster(nil);
            [NSNotificationCenter.defaultCenter postNotificationName:SGArtistProfileDidChange object:nil];
            HARNESS_CHECK(SGRPlaylistArtistPhoto(header, layout) != custom);
            NSLog(@"[harness] PASS coverless playlist clips under the bar and clears at rest on FTP and CollectionArtist");
            exit(0);
        }
    };
    if (checkClip) {
        HarnessWhen(@"coverless header mounted", ^BOOL {
            return veilFind(layout, @"SGRHeaderInfo").window && page.view.window.safeAreaInsets.top > 0;
        }, finishLoading);
    } else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), finishLoading);
    UIView *blockInner = box(box(block, UIView.class, block.bounds, nil), UIView.class, CGRectMake(0, 0, 386, 100.67), nil);
    UIView *columnStack = box(blockInner, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, CGRectMake(16, 0, 370, 100.67), nil);
    UIView *columnAndRow = box(columnStack, UIView.class, columnStack.bounds, nil);
    UIView *columnHost = box(columnAndRow, UIView.class, CGRectMake(0, 0, 370, 44.67), nil);
    UIView *titleStack = box(columnHost, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, columnHost.bounds, nil);
    UIView *column = box(titleStack, UIView.class, titleStack.bounds, nil);
    label(column, CGRectMake(0, 0, 370, 25.33), artistPage ? @"The Weeknd" : @"Liked Songs", 21, UIColor.whiteColor, @"Encore.Label");
    UIView *countStack = box(column, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, CGRectMake(0, 29.33, 370, 15.33), nil);
    UIView *countRow = box(countStack, UIView.class, countStack.bounds, nil);
    label(countRow, CGRectMake(0, 0, 314, 15.33), @"1 016 songs", 11, [UIColor colorWithWhite:1 alpha:0.4],
          @"Components.Header.UI.Metadata").textAlignment = NSTextAlignmentLeft;
    box(countRow, UIView.class, CGRectMake(314, 7.67, 56, 0), nil);

    UIView *rowHost = box(columnAndRow, UIView.class, CGRectMake(0, 52.67, 370, 48), nil);
    UIView *rowStack = box(rowHost, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, rowHost.bounds, nil);
    UIView *container = box(rowStack, UIView.class, rowStack.bounds, nil);
    UIView *left = box(container, UIView.class, CGRectMake(0, 0, 96, 48), nil);
    UIView *leftStack = box(left, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, CGRectMake(-10, 0, 106, 48), nil);
    UIView *element = box(box(leftStack, UIView.class, leftStack.bounds, nil), _TtGC13Element_UIKit11ElementViewT_P_P__.class, CGRectMake(0, 0, 106, 48), nil);
    UIStackView *actions = (UIStackView *)box(element, UIStackView.class, element.bounds, @"HeaderActionsRow");
    actionButton(actions, CGRectMake(0, 4, 58, 40), @"Components.UI.WatchFeedEntityExplorerButton", @"Explore Liked Songs");
    actionButton(actions, CGRectMake(58, 0, 48, 48), @"DownloadButton.Granular.None", @"Download");
    box(container, UIView.class, CGRectMake(96, 23.67, 174, 1), nil);
    UIView *right = box(container, MockRightHost.class, CGRectMake(270, 0, 100, 48), nil);
    UIView *rightStack = box(right, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, CGRectMake(-184, 0, 48, 48), nil);
    UIView *shuffleHost = box(box(rightStack, UIView.class, rightStack.bounds, nil), UIView.class, CGRectMake(0, 0, 48, 48), nil);
    UIView *shuffle = box(shuffleHost, UIButton.class, shuffleHost.bounds, @"Components.UI.ShuffleButton");
    shuffle.accessibilityLabel = @"Shuffle tracks";
    UIImageView *shuffleGlyph = [[UIImageView alloc] initWithFrame:CGRectInset(shuffle.bounds, 12, 12)];
    shuffleGlyph.image = [UIImage systemImageNamed:@"shuffle"];
    shuffleGlyph.tintColor = [UIColor colorWithRed:0.02 green:0.97 blue:0 alpha:1];
    [shuffle addSubview:shuffleGlyph];

    UIView *scrim = box(headerLayout, UIView.class, CGRectMake(0, 0, W, 124), @"LiquidGlass.gradientContainer");
    scrim.alpha = 0;
    box(scrim, UIView.class, scrim.bounds, @"LiquidGlass.GradientView").backgroundColor = [UIColor colorWithRed:0.25 green:0.3 blue:0.9 alpha:1];

    UIView *foreground = box(headerLayout, UIView.class, headerLayout.bounds, @"_foregroundViewContainer");
    foreground.userInteractionEnabled = NO;
    UIView *playButton = box(foreground, _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView.class, CGRectMake(322, 182, 80, 48), @"header-play-button");
    UIControl *condensed = (UIControl *)box(playButton, MockCondensedButton.class, CGRectMake(16, 0, 48, 48), nil);
    condensed.accessibilityLabel = @"Shuffle Play";
    UIImageView *disc = [[UIImageView alloc] initWithFrame:condensed.bounds];
    disc.image = [[UIImage systemImageNamed:@"shuffle"] imageByApplyingSymbolConfiguration:
                  [UIImageSymbolConfiguration configurationWithPointSize:18]];
    disc.contentMode = UIViewContentModeCenter;
    disc.backgroundColor = [UIColor colorWithRed:0.02 green:0.97 blue:0 alpha:1];
    [condensed addSubview:disc];

    if (checkClip) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        scrim.alpha = 1;
        [layout setNeedsLayout];
        [layout layoutIfNeeded];
        // Spotify's parent laying the shuffle out again, after every pass of the header's.
        [right setNeedsLayout];
        [right layoutIfNeeded];
        CGRect shuffleInRow = [container convertRect:shuffle.bounds fromView:shuffle];
        UIView *capsule = container.subviews.lastObject;
        NSLog(@"[harness] liked: after the shuffle's parent laid out: shuffle %@, capsule %@ (%@), screen middle %.1f",
              NSStringFromCGRect([container convertRect:shuffleInRow toView:nil]),
              NSStringFromCGRect([container convertRect:capsule.frame toView:nil]), capsule.class,
              CGRectGetMidX(page.view.bounds));
        NSLog(@"[harness] liked: scrolled, scrim a=%.2f hidden=%d masked=%d; column rows %@ / %@",
              scrim.alpha, scrim.layer.hidden, scrim.layer.mask != nil,
              NSStringFromCGRect(column.subviews[0].frame), NSStringFromCGRect(column.subviews[1].frame));
    });
}

@interface TabletPlaylistPage : UIView @end
@implementation TabletPlaylistPage
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(64, 0, 20, 0); }
@end

@interface TabletTracksLayout : UICollectionViewLayout
@property(nonatomic) BOOL shiftAfterInvalidation, shifted;
@end
@implementation TabletTracksLayout
- (CGSize)collectionViewContentSize { return CGSizeMake(self.collectionView.bounds.size.width, 2400); }
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect { return @[]; }
- (void)invalidateLayout {
    [super invalidateLayout];
    if (!self.shiftAfterInvalidation) return;
    self.shiftAfterInvalidation = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.collectionView.contentOffset = CGPointMake(0, 920);
        self.shifted = YES;
    });
}
@end

@interface TabletFreeTierPlaylistHeader : SPTFreeTierPlaylistEncoreHeaderViewController
@property(nonatomic, weak) UIScrollView *parentScrollView;
@property(nonatomic) double fullHeaderHeight, topAccessoryViewHeight;
@property(nonatomic, strong) NSLayoutConstraint *layoutGuideHeightConstraint;
@end
@implementation TabletFreeTierPlaylistHeader
- (void)setFullHeaderHeight:(double)height {
    BOOL collapsed = height < _fullHeaderHeight;
    _fullHeaderHeight = height;
    self.parentScrollView.contentInset = UIEdgeInsetsMake(height, 0, 0, 0);
    if (collapsed && [self.parentScrollView isKindOfClass:UICollectionView.class]) {
        self.parentScrollView.contentOffset = CGPointMake(0, 280);
        TabletTracksLayout *layout = (id)((UICollectionView *)self.parentScrollView).collectionViewLayout;
        layout.shiftAfterInvalidation = YES;
    }
}
@end

static void tabletShot(UIView *page, NSString *name) {
    [page layoutIfNeeded];
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 2;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:page.bounds.size format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [page.layer renderInContext:context.CGContext];
    }];
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"Documents/playlist-%@.png", name]];
    HARNESS_CHECK([UIImagePNGRepresentation(image) writeToFile:path atomically:YES]);
    NSLog(@"[harness] SHOT %@", path);
}

static void tabletPlaylist(UIWindow *window, UIViewController *page, BOOL liked, BOOL portrait) {
    CGSize size = portrait ? CGSizeMake(834, 1194) : CGSizeMake(1194, 834);
    CGFloat width = size.width, accessory = 72, height = 580;
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [root addChildViewController:page];
    page.view = [[TabletPlaylistPage alloc] initWithFrame:(CGRect){CGPointZero, size}];
    page.traitOverrides.displayScale = 2;
    page.view.backgroundColor = UIColor.darkGrayColor;
    [root.view addSubview:page.view];
    [page didMoveToParentViewController:root];
    if (!liked) {
        [page viewDidLayoutSubviews];
        [SGRPlaylistField(page.view) sgr_revealImmediately];
        HARNESS_CHECK(SGRPlaylistField(page.view).sgr_readyForPageZoom);
    }
    TabletTracksLayout *tracks = nil;
    UIScrollView *list;
    if (liked) {
        list = (id)box(page.view, _TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView.class,
                       page.view.bounds, @"SPTFreeTierPlaylistTableView");
    } else {
        tracks = [TabletTracksLayout new];
        list = [[UICollectionView alloc] initWithFrame:page.view.bounds collectionViewLayout:tracks];
        list.accessibilityIdentifier = @"SPTFreeTierPlaylistTableView";
        [page.view addSubview:list];
    }
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [list.leadingAnchor constraintEqualToAnchor:page.view.leadingAnchor],
        [list.trailingAnchor constraintEqualToAnchor:page.view.trailingAnchor],
        [list.topAnchor constraintEqualToAnchor:page.view.topAnchor],
        [list.bottomAnchor constraintEqualToAnchor:page.view.bottomAnchor]]];
    list.contentSize = CGSizeMake(0, 2400);
    TabletFreeTierPlaylistHeader *header = [TabletFreeTierPlaylistHeader new];
    header.parentScrollView = list;
    header.topAccessoryViewHeight = accessory;
    header.fullHeaderHeight = height + accessory;
    list.contentOffset = CGPointMake(0, liked ? -height : 180);
    Class cls = liked ? CollectionSongs_PlaylistImplFixture.class : SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation.class;
    SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation *controller =
        [[cls alloc] initWithRootUIElements:nil imageLoader:nil contentComponent:0 hasCreatorRow:NO
                            shouldSnapToGrid:NO useEditIconPlaceholder:NO];
    MockViewModel *model = [MockViewModel new];
    model.formatListType = liked ? (portrait ? @"liked-songs" : nil) : @"playlist";
    model.playlistName = liked ? @"Liked Songs" : @"Evening playlist";
    controller.defaultHeaderViewModel = model;
    header.headerController = controller;
    if (liked) HARNESS_CHECK(controller.headerHeight > 238);
    [page addChildViewController:header];
    header.view.frame = CGRectMake(0, -accessory, width, height + accessory);
    header.view.accessibilityIdentifier = @"PL.Header";
    header.view.backgroundColor = UIColor.clearColor;
    [page.view addSubview:header.view];
    [header didMoveToParentViewController:page];
    UIView *clip = box(header.view, UIView.class, CGRectMake(0, accessory, width, height), @"_clippingView");
    UIView *background = box(clip, UIView.class, clip.bounds, @"_backgroundViewContainer");
    UIView *plane = box(background, UIView.class, background.bounds, nil);
    box(plane, _TtC19LegacyUI_ECMCoreKit13GradientView.class, plane.bounds, nil);
    UIView *safe = box(clip, UIView.class, clip.bounds, @"_safeAreaView");
    UIView *container = box(safe, UIView.class, header.view.frame, @"_headerContentContainer");
    UIView *content = box(container, UIView.class, clip.frame, @"_contentViewContainer");
    UIView *layout = box(content, _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout.class, content.bounds, nil);
    box(container, UIView.class, CGRectMake(0, 0, width, accessory), @"_topAccessoryViewContainer");
    if (!liked) {
        UIView *cover = box(layout, UIView.class, CGRectMake(20, 64, 320, 320), @"Components.Header.UI.ArtworkImage");
        UIView *image = box(cover, UIView.class, cover.bounds, @"Encore.ImageView");
        ((UIImageView *)box(image, UIImageView.class, image.bounds, nil)).image = artwork();
    }
    UIView *block = box(layout, UIView.class, CGRectMake(0, 400, width, 180), nil);
    UIView *actions = box(block, UIView.class, CGRectMake(0, 110, 370, 48), @"HeaderActionsRow");
    actionButton(actions, CGRectMake(0, 0, 48, 48), @"DownloadButton.Granular.None", @"Download");
    [window makeKeyAndVisible];
    [page.view layoutIfNeeded];
    [layout setNeedsLayout];
    [layout layoutIfNeeded];
    [header viewDidLayoutSubviews];
    if (tracks) HARNESS_CHECK(list.contentOffset.y == -56);
    HarnessWhen(@"playlist header and list settled", ^BOOL{
        return !veilFind(page.view, @"SGRFieldVeil") && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
            (portrait || [SGRWidePane on:page.view].width > 0) && (!tracks || tracks.shifted);
    }, ^{
        [page.view layoutIfNeeded];
        if (liked && !portrait) {
            HARNESS_CHECK(list.contentOffset.y == -56 && list.layoutMargins.left == 55);
            model.formatListType = @"liked-songs";
            [header update];
            HARNESS_CHECK(header.fullHeaderHeight == 136 && list.contentOffset.y == -64 && list.layoutMargins.left == 55);
        }
        if (tracks) {
            HARNESS_CHECK(list.contentOffset.y == -56);
            __weak TabletFreeTierPlaylistHeader *weakHeader = header;
            header.recount = ^{ weakHeader.fullHeaderHeight = height + accessory; };
            [header update];
            header.recount = nil;
            HARNESS_CHECK(list.contentOffset.y == -56);
        }
        UIView *hero = besideFind(page.view, @"SGRPlaylistHero");
        SGRHeaderInfo *info = (id)besideFind(page.view, @"SGRHeaderInfo");
        HARNESS_CHECK(hero && !hero.hidden && info && page.view.traitCollection.displayScale == 2);
        CGFloat readable = (list.bounds.size.width - 672) / 2 + 16;
        UIView *chip = nil, *add = nil;
        if (liked) {
            chip = label(list, CGRectMake(readable, 8, 96, 32), @"  Relaxed", 14, UIColor.whiteColor, @"Genre").superview;
            chip.backgroundColor = [UIColor colorWithWhite:1 alpha:0.2];
            chip.layer.cornerRadius = 16;
            add = label(list, CGRectMake(readable, 56, 170, 48), @"+   Add songs", 17, UIColor.whiteColor, @"Components.UI.AddMediaRow").superview;
        }
        CGFloat x = portrait ? readable : list.layoutMargins.left + 16;
        CGFloat y = liked ? 116 : 16;
        UIView *track = box(list, UIView.class, CGRectMake(x, y, 48, 48), @"Playlist.ItemCell");
        track.backgroundColor = UIColor.systemTealColor;
        label(list, CGRectMake(x + 60, y, 320, 48), @"First track", 17, UIColor.whiteColor, @"Track");
        if (portrait) {
            HARNESS_CHECK(info.sgr_coverBeside);
            tabletShot(page.view, @"liked-rest");
            CGFloat original = [hero convertPoint:CGPointZero toView:page.view].y;
            header.view.frame = CGRectOffset(header.view.frame, 0, -140);
            list.contentOffset = CGPointMake(0, -height + 400);
            [layout setNeedsLayout];
            [layout layoutIfNeeded];
            CGRect art = [hero convertRect:hero.bounds toView:page.view];
            HARNESS_CHECK(fabs(art.origin.y - original + 400) < 0.5);
            HARNESS_CHECK(CGRectGetMaxY(art) <= [chip convertPoint:CGPointZero toView:page.view].y);
            HARNESS_CHECK(fabs(CGRectGetMidY(art) - [info.superview convertPoint:info.center toView:page.view].y) < 0.5);
            tabletShot(page.view, @"liked-scroll");
            page.view.frame = CGRectMake(0, 0, 1194, 834);
            [header viewDidLayoutSubviews];
            [page.view layoutIfNeeded];
            HARNESS_CHECK([SGRWidePane on:page.view] == hero.superview);
            list.contentOffset = CGPointMake(0, 336);
            page.view.frame = (CGRect){CGPointZero, size};
            header.fullHeaderHeight = height + accessory;
            list.contentOffset = CGPointMake(0, -height + 400);
            [header viewDidLayoutSubviews];
            [page.view layoutIfNeeded];
            HARNESS_CHECK(info.sgr_coverBeside && ![SGRWidePane on:page.view]);
            for (NSNumber *distance in @[@400, @200, @0]) {
                CGFloat depth = distance.doubleValue;
                header.view.frame = CGRectMake(0, -accessory - MIN(depth, 140), width, height + accessory);
                list.contentOffset = CGPointMake(0, -height + depth);
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                CGRect returned = [hero convertRect:hero.bounds toView:page.view];
                HARNESS_CHECK(fabs(returned.origin.y - original + depth) < 0.5);
                HARNESS_CHECK(CGRectGetMaxY(returned) <= [chip convertPoint:CGPointZero toView:page.view].y);
                HARNESS_CHECK(fabs(CGRectGetMidY(returned) - [info.superview convertPoint:info.center toView:page.view].y) < 0.5);
            }
        } else {
            HARNESS_CHECK([SGRWidePane on:page.view] == hero.superview);
            CGFloat top = [hero convertPoint:CGPointZero toView:page.view].y;
            HARNESS_CHECK(top == 72 && [list convertPoint:CGPointZero toView:page.view].x == 412);
            HARNESS_CHECK([(chip ?: track) convertPoint:CGPointZero toView:page.view].y == top);
            if (liked) HARNESS_CHECK(chip.frame.origin.x == x && add.frame.origin.x == x && x == 71);
            tabletShot(page.view, liked ? @"liked-wide" : @"wide-entry");
        }
        BOOL (^settled)(void) = ^BOOL{
            return !page.view.layer.needsLayout && !list.layer.needsLayout;
        };
        HarnessWhen(@"split layout committed", settled, ^{
            if (!portrait) {
                HARNESS_CHECK(list.contentOffset.y == (liked ? -64 : -56));
                list.contentOffset = CGPointMake(0, 320);
                [header update];
            }
            HarnessWhen(@"playlist model update committed", settled, ^{
                HARNESS_CHECK(list.contentOffset.y == (portrait ? -height : 320));
                NSLog(@"[harness] PASS iPad playlist %@", model.playlistName);
                exit(0);
            });
        });
    });
}

@interface SGRHarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SGRHarnessDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    if ([NSProcessInfo.processInfo.arguments containsObject:@"cover-beside"])
        [NSUserDefaults.standardUserDefaults setBool:![NSProcessInfo.processInfo.arguments containsObject:@"card-cover"]
                                            forKey:SGRKeyCoverBeside];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    CGFloat W = self.window.bounds.size.width, H = self.window.bounds.size.height;
    CGFloat fixtureWidth = [NSUserDefaults.standardUserDefaults doubleForKey:@"header-width"];
    if (fixtureWidth > 0) W = fixtureWidth;

    UIViewController *page = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    NSArray *arguments = NSProcessInfo.processInfo.arguments;
    if ([arguments containsObject:@"tablet-playlist"]) {
        tabletPlaylist(self.window, page, [arguments containsObject:@"liked"], [arguments containsObject:@"portrait"]);
        return YES;
    }
    page.traitOverrides.displayScale = 3;
    page.view.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
    BOOL detail = [NSProcessInfo.processInfo.arguments containsObject:@"verify-detail"];
    BOOL rtl = [NSProcessInfo.processInfo.arguments containsObject:@"rtl"];
    if (detail) {
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
        navigation.navigationBar.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Return" style:UIBarButtonItemStylePlain target:nil action:nil];
        self.window.rootViewController = navigation;
    } else self.window.rootViewController = page;
    // `rtl`: the page laid out right to left, as in Arabic or Hebrew; `freeze`: its first frame under the veil held.
    if (rtl)
        page.view.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    watchPinnedHold(page.view, [NSProcessInfo.processInfo.arguments containsObject:@"freeze"]);
    // The device's page counts the navigation bar into its own safe area -- 116 against the window's 62 --
    // which is what put the pinned ⋯ a bar's height below the back button (trees/continuous/1.txt 2026-09-20).
    page.additionalSafeAreaInsets = UIEdgeInsetsMake(54, 0, 0, 0);

    // the list
    UIScrollView *list = (UIScrollView *)box(page.view, _TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView.class,
                                             CGRectMake(0, 0, W, H), @"SPTFreeTierPlaylistTableView");
    list.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
    NSArray<NSArray<NSString *> *> *tracks = @[@[@"Cry For Me", @"The Weeknd"], @[@"I Can't Fucking Sing", @"The Weeknd"],
                                              @[@"São Paulo", @"The Weeknd, Anitta"], @[@"Until We're Skin & Bones", @"The Weeknd"],
                                              @[@"Baptized In Fear", @"The Weeknd"]];
    // The curation row stands over the first track, where Spotify's list has it, and the tracks start under it.
    CGFloat tracksTop = 564;
    BOOL checkBars = [NSProcessInfo.processInfo.arguments containsObject:@"playing-bars"];
    extern void playlistBarsCold(void), playlistBarsCheck(UIView *, UIView *, UIView *, UIImageView *);
    if (checkBars) playlistBarsCold();
    NSMutableArray *barsCells = [NSMutableArray array];
    UIView *barsArt = nil;
    UIImageView *barsHost = nil;
    for (NSUInteger i = 0; i < tracks.count; i++) {
        UIView *cell = box(list, _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell.class,
                           CGRectMake(0, tracksTop + i * 64, W, 64), @"Playlist.ItemCell");
        cell.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
        UIView *row = box(cell, UIView.class, cell.bounds, @"Encore.ListRow");
        row.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
        UIView *art = box(row, UIView.class, CGRectMake(16, 8, 48, 48), @"Encore.ImageView");
        UIImageView *picture = [[UIImageView alloc] initWithFrame:art.bounds];
        picture.image = artwork();
        [art addSubview:picture];
        if (checkBars) {
            [barsCells addObject:cell];
            if (!i) { barsArt = art; barsHost = picture; }
        }
        UILabel *title = label(row, CGRectMake(76, 12, W - 130, 20), tracks[i][0], 16, UIColor.whiteColor, @"Track.Row.Content.Title");
        if (!i && [NSProcessInfo.processInfo.arguments containsObject:@"verify-ink"])
            verifyPageInk((id)cell, row, title);
        label(row, CGRectMake(76, 32, W - 130, 18), tracks[i][1], 14, [UIColor colorWithWhite:1 alpha:0.7], @"Track.Row.Content.Subtitle");
    }

    // The extender under the tracks (device, trees/continuous/2.txt 2026-09-20): Recommended songs, its
    // rows and Refresh, each cell painting the black the AMOLED made of Spotify's base surface over the
    // field. Only the paint is mocked -- what the clear has to take off and what it has to leave.
    CGFloat extenderTop = tracksTop + tracks.count * 64;
    UIView *heading = box(list, _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell.class,
                          CGRectMake(0, extenderTop, W, 68), nil);
    UIView *headingPaint = box(heading, UIView.class, heading.bounds, @"PlaylistExtender.Heading");
    headingPaint.backgroundColor = UIColor.blackColor;
    label(headingPaint, CGRectMake(16, 16, W - 32, 21), @"Recommended songs", 17, UIColor.whiteColor, @"title");
    label(headingPaint, CGRectMake(16, 37, W - 32, 16), @"Based on the songs of this playlist", 11,
          [UIColor colorWithWhite:0.7 alpha:1], @"subtitle");

    // Spotify mounts the recommendations heading of some playlists (This Is ...) as a plain UICollectionViewCell
    // straight into the list, outside visibleCells.
    UIView *plainHeading = box(list, UICollectionViewCell.class, CGRectMake(0, extenderTop + 180, W, 52), nil);
    UIView *plainHeadingPaint = box(plainHeading, UIView.class, plainHeading.bounds, nil);
    plainHeadingPaint.backgroundColor = UIColor.blackColor;
    label(plainHeadingPaint, CGRectMake(16, 16, W - 32, 21), @"Recommended", 17, UIColor.whiteColor, @"title");

    UIView *extenderRow = box(list, _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell.class,
                              CGRectMake(0, extenderTop + 68, W, 64), nil);
    UIView *extenderPaint = box(extenderRow, UIView.class, extenderRow.bounds, @"PlaylistExtender.Row");
    label(extenderPaint, CGRectMake(76, 22, W - 130, 20), @"Airplanes", 16, UIColor.whiteColor, nil);
    // A badge's disc is its own black and is not as wide as the cell: it stays.
    UIView *badge = box(extenderPaint, UIView.class, CGRectMake(W - 72, 19, 26, 26), @"PlaylistExtender.Badge");
    badge.backgroundColor = UIColor.blackColor;
    badge.layer.cornerRadius = 13;

    // A card in a carousel: a cell of its own inside the row, narrower than the page, whose color is its own
    // and stays.
    UIView *card = box(extenderRow, MockCardCell.class, CGRectMake(16, 8, 140, 48), @"PlaylistExtender.Card");
    card.layer.backgroundColor = UIColor.blackColor.CGColor;

    // Refresh, nested the way the device has it: the cell, the element framework's own content cell the full
    // width of it, the element view, and the black on the layer rather than through the view
    // (trees/continuous/1.txt:1919-1922). Both of those are what the first clear walked past.
    UIView *refresh = box(list, _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell.class,
                          CGRectMake(0, extenderTop + 132, W, 48), nil);
    UIView *refreshContent = box(refresh, MockElementContentView.class, refresh.bounds, nil);
    UIView *refreshElement = box(refreshContent, _TtGC13Element_UIKit11ElementViewT_P_P__.class, refresh.bounds, nil);
    UIView *refreshPaint = box(refreshElement, UIView.class, refresh.bounds, @"PlaylistExtender.Refresh");
    refreshPaint.layer.backgroundColor = UIColor.blackColor.CGColor;
    UIView *button = box(refreshPaint, UIView.class, CGRectMake(W / 2 - 36, 8, 72, 32), @"section-header-button");
    button.backgroundColor = UIColor.whiteColor;
    button.layer.cornerRadius = 16;

    // The curation row over the first track (own-playlist/01.txt:33): Add, Mix, Notes, Video, Edit, Sort and
    // Name & details in a scroll view, of which the redesign keeps Sort and Mix.
    // `nohandover` builds the row in a cell the redesign's hook never sees, the way the device has it when
    // the collection has not laid the closed-up cell out yet: the sheet then has to find the row itself.
    BOOL handover = ![NSProcessInfo.processInfo.arguments containsObject:@"nohandover"];
    UIView *curation = box(list, handover ? _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell.class
                                          : UICollectionViewCell.class,
                           CGRectMake(0, tracksTop - 52, W, 52), nil);
    UIView *toolbar = box(curation, UIView.class, curation.bounds, @"PlaylistCuration.Row.CurationActionsToolbar");
    toolbar.layer.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1].CGColor;
    UIScrollView *pillScroll = (UIScrollView *)box(box(toolbar, UIView.class, toolbar.bounds, nil),
                                                   _TtC19LegacyUI_ECMCoreKit10ScrollView.class,
                                                   CGRectMake(0, 10, W, 32), nil);
    UIView *pillContent = box(pillScroll, UIView.class, CGRectMake(0, 0, 527, 32), nil);
    UIView *pillStack = box(pillContent, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, pillContent.bounds, nil);
    UIView *pillRow = box(pillStack, UIView.class, pillStack.bounds, nil);
    pillScroll.contentSize = pillContent.bounds.size;
    NSArray<NSArray<NSString *> *> *pills = @[@[@"Add", @"PlaylistCuration.AddButton", @"plus"],
                                              @[@"Mix", @"ListPlatform.ToolbarActions.MixButton", @"mix"],
                                              @[@"Video", @"Encore.Button.Primary", @"video"],
                                              @[@"Edit", @"Encore.Button.Primary", @"edit"],
                                              @[@"Sort", @"Encore.Button.Primary", @"sortDown"],
                                              @[@"Name & details", @"Encore.Button.Primary", @"playlist"]];
    CGFloat pillX = 0;
    NSMutableArray<UIView *> *pillViews = [NSMutableArray array];
    for (NSArray<NSString *> *pill in pills) {
        CGFloat width = 40 + pill[0].length * 6;
        UIView *wrapper = box(pillRow, _TtGC13Element_UIKit11ElementViewT_P_P__.class, CGRectMake(pillX, 0, width, 32), nil);
        UIButton *pillButton = (UIButton *)box(wrapper, UIButton.class, wrapper.bounds, pill[1]);
        pillButton.accessibilityLabel = pill[0];
        [pillButton addTarget:page action:@selector(sgr_pillFired:) forControlEvents:UIControlEventTouchUpInside];
        pillButton.layer.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
        pillButton.layer.cornerRadius = 16;
        SPTEncoreIconView *icon = (SPTEncoreIconView *)box(pillButton, SPTEncoreIconView.class, CGRectMake(10, 10, 12, 12), @"Encore.IconView");
        MockEncoreIcon *glyph = [MockEncoreIcon new];
        glyph.name = pill[2];
        icon->icon = glyph;
        label(pillButton, CGRectMake(26, 8, width - 32, 16), pill[0], 11, UIColor.whiteColor, @"Encore.Label");
        [pillViews addObject:wrapper];
        pillX += width + 8;
    }

    BOOL chipsRow = [NSProcessInfo.processInfo.arguments containsObject:@"select"];
    if (chipsRow) {
        [toolbar removeFromSuperview];
        chipRow(curation, page);
    }

    // `rebuilt` on the launch line: Spotify rebuilds the header's cells before the sheet opens. The row the
    // page was handed leaves the window and a new one takes its place in a cell the redesign's hook never
    // sees, so the sheet has to read Mix off the new row: the log has to say "Mix (rebuilt)".
    if ([NSProcessInfo.processInfo.arguments containsObject:@"rebuilt"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            CGRect frame = curation.frame;
            [curation removeFromSuperview];
            UIView *cell = box(list, UICollectionViewCell.class, frame, nil);
            UIView *row = box(cell, UIView.class, cell.bounds, @"PlaylistCuration.Row.CurationActionsToolbar");
            UIButton *mix = (UIButton *)box(row, UIButton.class, CGRectMake(0, 10, 60, 32), @"ListPlatform.ToolbarActions.MixButton");
            mix.accessibilityLabel = @"Mix (rebuilt)";
            [mix addTarget:page action:@selector(sgr_pillFired:) forControlEvents:UIControlEventTouchUpInside];
            label(mix, CGRectMake(8, 8, 44, 16), @"Mix (rebuilt)", 11, UIColor.whiteColor, @"Encore.Label");
            NSLog(@"[harness] the curation row rebuilt");
        });
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // Cleared means an alpha of 0, whether the color was taken off the layer or the view: the clear
        // color lands on both and reads back with no alpha at all.
        CGFloat (^alpha)(UIView *) = ^(UIView *v) {
            return v.layer.backgroundColor ? CGColorGetAlpha(v.layer.backgroundColor) : 0;
        };
        NSLog(@"[harness] extender paint: heading a=%.0f row-badge a=%.0f card a=%.0f refresh a=%.0f plain heading a=%.0f",
              alpha(headingPaint), alpha(badge), alpha(card), alpha(refreshPaint), alpha(plainHeadingPaint));
    });

    // The page comes in whole (Kit/SGRField.h): a veil over it until the cover has been read, or, with no cover,
    // until it has its title. Just after launch it is there or already fading; by 3 s, past the field's limit, it is gone.
    for (NSNumber *when in @[@0.01, @3]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(when.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *veil = nil;
            for (UIView *sub in page.view.subviews) {
                if ([NSStringFromClass(sub.class) isEqualToString:@"SGRFieldVeil"]) veil = sub;
            }
            NSLog(@"[harness] whole page at %.2f s: %@", when.doubleValue,
                  veil ? [NSString stringWithFormat:@"veil a=%.2f, %@ the pinned more", veil.layer.presentationLayer.opacity,
                          page.view.subviews.lastObject == veil ? @"over" : @"under"] : @"no veil");
        });
    }

    if ([NSProcessInfo.processInfo.arguments containsObject:@"liked"]) {
        buildLikedSongs(page, list, W);
        [self.window makeKeyAndVisible];
        return YES;
    }

    // the header
    UIViewController *headerVC = [SPTFreeTierPlaylistEncoreHeaderViewController new];
    MockViewModel *lateModel = nil;
    NSString *initialDescription = nil;
    if ([NSProcessInfo.processInfo.arguments containsObject:@"tablet-entry"]) {
        page.traitOverrides.displayScale = 2;
        list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        lateModel = ((SPTFreeTierPlaylistEncoreHeaderViewController *)headerVC).headerController.defaultHeaderViewModel;
        initialDescription = lateModel.playlistDescription;
        lateModel.playlistDescription = nil;
    }
    [page addChildViewController:headerVC];
    UIView *header = headerVC.view;
    header.frame = CGRectMake(0, -134, W, 639.33);
    header.accessibilityIdentifier = @"PL.Header";
    header.backgroundColor = UIColor.clearColor;
    [page.view addSubview:header];
    [headerVC didMoveToParentViewController:page];

    UIView *headerLayout = box(header, UIView.class, CGRectMake(0, 134, W, 505.33), nil);
    UIView *clipping = box(headerLayout, UIView.class, headerLayout.bounds, @"_clippingView");
    UIView *background = box(clipping, UIView.class, clipping.bounds, @"_backgroundViewContainer");
    UIView *wash = box(background, UIView.class, background.bounds, nil);
    wash.clipsToBounds = YES;
    UIView *gradient = box(wash, _TtC19LegacyUI_ECMCoreKit13GradientView.class, wash.bounds, nil);
    gradient.backgroundColor = [UIColor colorWithRed:0.5 green:0.1 blue:0.3 alpha:1];
    // The second wash of the plane: a plain view painted the base surface with a gradient of its own in it,
    // drawn after the hero. Spotify keeps it at alpha 0 on an ordinary playlist and raises it with the Mix
    // feature on, where its black covered the picture whole (trees/continuous/1.txt 2026-09-20).
    UIView *mixWash = box(wash, UIView.class, wash.bounds, nil);
    mixWash.backgroundColor = UIColor.blackColor;
    mixWash.alpha = [NSProcessInfo.processInfo.arguments containsObject:@"mixon"] ? 1 : 0;
    UIView *mixGradient = box(mixWash, _TtC19LegacyUI_ECMCoreKit13GradientView.class, CGRectMake(0, 8, 560, 560), nil);
    mixGradient.backgroundColor = [UIColor colorWithRed:0.1 green:0.4 blue:0.2 alpha:1];

    UIView *safeArea = box(clipping, UIView.class, clipping.bounds, @"_safeAreaView");
    UIView *contentContainer = box(safeArea, UIView.class, CGRectMake(0, -134, W, 639.33), @"_headerContentContainer");
    UIView *contentView = box(contentContainer, UIView.class, CGRectMake(0, 134, W, 505.33), @"_contentViewContainer");
    UIView *layout = box(contentView, _TtC28EncoreConsumerMobile_BaseKit19HeaderContentLayout.class, contentView.bounds, nil);

    // The cover: a mix's full bleed picture, or a playlist's square. `mix` on the launch line builds the
    // header a playlist Spotify makes gets (trees/continuous/4.txt:1066): no Components.Header.UI.ArtworkImage
    // anywhere, and in its place a HeaderFullbleedCentralView holding the picture, the fade under it and
    // Spotify's own big title. It is the layout's first child and as wide as the page, which is what the
    // block used to be taken for.
    BOOL mix = [NSProcessInfo.processInfo.arguments containsObject:@"mix"];
    BOOL edges = [NSProcessInfo.processInfo.arguments containsObject:@"veil-edges"];
    UIView *cover = nil, *fullbleed = nil;
    if (mix) {
        fullbleed = box(layout, _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView.class,
                        CGRectMake(0, 0, W, 311), nil);
        fullbleed.clipsToBounds = YES;
        UIView *slot = box(fullbleed, UIView.class, CGRectMake(-10, 0, W + 20, W + 20), nil);
        UIView *slotImage = box(slot, UIView.class, slot.bounds, @"Encore.ImageView");
        UIImageView *slotPicture = [[UIImageView alloc] initWithFrame:slotImage.bounds];
        slotPicture.image = edges ? veilRedStill() : artwork();
        slotPicture.contentMode = UIViewContentModeScaleAspectFill;
        [slotImage addSubview:slotPicture];
        UIView *fade = box(fullbleed, _TtC19LegacyUI_ECMCoreKit13GradientView.class, CGRectMake(0, 225, W, 86), nil);
        fade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
        UIView *titleStack = box(fullbleed, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class,
                                 CGRectMake(16, 249, W - 32, 54), nil);
        label(titleStack, titleStack.bounds, @"Indie Rock Mix", 45, UIColor.whiteColor, @"Encore.Label");
    } else {
        cover = box(layout, UIView.class, CGRectMake(round((W - 182) / 2), 68, 182, 182), @"Components.Header.UI.ArtworkImage");
        UIView *coverImage = box(cover, UIView.class, cover.bounds, @"Encore.ImageView");
        UIImageView *coverPicture = [[UIImageView alloc] initWithFrame:coverImage.bounds];
        coverPicture.image = edges ? veilRedStill() : artwork();
        coverPicture.contentMode = UIViewContentModeScaleAspectFill;
        [coverImage addSubview:coverPicture];
    }

    // the block: the column, then the action row
    UIView *block = box(layout, UIView.class, CGRectMake(0, 266.67, W - 16, 178.33), nil);
    UIView *blockStack = box(block, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class, block.bounds, nil);
    UIView *blockInner = box(blockStack, UIView.class, blockStack.bounds, nil);

    UIView *columnHost = box(blockInner, UIView.class, CGRectMake(0, 0, block.bounds.size.width, 122.33), nil);
    UIView *columnStack = box(columnHost, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class,
                              CGRectMake(16, 0, columnHost.bounds.size.width - 16, 122.33), nil);
    UIView *column = box(columnStack, UIView.class, columnStack.bounds, nil);
    CGFloat columnWidth = column.bounds.size.width;

    label(column, CGRectMake(0, 0, columnWidth, 29.67), @"Hurry Up Tomorrow", 21, UIColor.whiteColor, @"Encore.Label");

    UIView *descriptionRow = box(column, UIView.class, CGRectMake(0, 33.67, columnWidth, 31.33), nil);
    UITextView *description = (UITextView *)box(descriptionRow, _TtC44PlaylistCuration_ExpandableTextElementKit18ExpandableTextView.class,
                                                descriptionRow.bounds, nil);
    description.text = @"On what was meant to be the last date of his 2022 tour, The Weeknd took the stage.";
    description.font = [UIFont systemFontOfSize:14];
    description.textColor = UIColor.whiteColor;
    description.backgroundColor = UIColor.clearColor;
    description.textContainerInset = UIEdgeInsetsZero;
    description.textContainer.lineFragmentPadding = 0;

    UIView *creatorRow = box(column, UIView.class, CGRectMake(0, 69, columnWidth, 34), nil);
    UIButton *creator = (UIButton *)box(creatorRow, UIButton.class, CGRectMake(0, 0, 109.67, 34),
                                        @"Components.PlaylistHeader.collaboratorsButton");
    creator.accessibilityLabel = @"Playlist created by The Weeknd";
    [creator addTarget:page action:@selector(sgr_creatorFired) forControlEvents:UIControlEventTouchUpInside];
    UIView *face = box(creator, _TtCE13Encore_FaceKitO16EncoreFoundation6Encore12FacepileView.class, CGRectMake(0, 5, 24, 24), nil);
    face.backgroundColor = [UIColor colorWithWhite:0.8 alpha:1];
    face.layer.cornerRadius = 12;
    // The phone frame references were captured before the late owner picture.
    // Keep that input state for both measurements, independent of the redraw rate.
    BOOL phoneFrames = [NSProcessInfo.processInfo.arguments containsObject:@"cover-beside"] &&
                       [NSProcessInfo.processInfo.arguments containsObject:@"-header-width"];
    UIImageView *facePicture = [[UIImageView alloc] initWithFrame:face.bounds];
    [face addSubview:facePicture];
    label(creator, CGRectMake(32, 9, 77, 16), @"The Weeknd", 13, UIColor.whiteColor, @"Encore.Label");
    if (!phoneFrames) HarnessWhen(@"creator header laid out before its picture arrives", ^BOOL {
        return veilFind(page.view, @"SGRHeaderInfo").window != nil;
    }, ^{
        facePicture.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48, 48)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [UIColor.orangeColor setFill];
            UIRectFill(CGRectMake(0, 0, 48, 48));
        }];
    });
    if (!phoneFrames) HarnessWhen(@"owner image delivered and creator header ready", ^BOOL {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        BOOL picture = [args containsObject:@"verify-details"] && ![args containsObject:@"no-line"] && ![args containsObject:@"no-picture"];
        return facePicture.image && (!picture || [creatorPictureState(page.view) hasPrefix:@"drawn"]);
    }, ^{
        NSLog(@"[harness] owner picture: %@", creatorPictureState(page.view));
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if ([args containsObject:@"verify-details"]) {
            BOOL line = ![args containsObject:@"no-line"], picture = line && ![args containsObject:@"no-picture"];
            NSMutableSet *visible = [NSMutableSet set];
            SGForEachView(page.view, ^(UIView *view) {
                if (![view.superview isKindOfClass:SGRHeaderInfo.class] ||
                    ![view isKindOfClass:UILabel.class] || view.hidden) return;
                UILabel *label = (UILabel *)view;
                [visible addObject:label.text ?: @""];
                if ([args containsObject:@"verify-card-gap"] && [label.text isEqual:@"Barre Beats"]) {
                    CGFloat coverBottom = CGRectGetMaxY([cover convertRect:cover.bounds toView:layout]);
                    CGFloat gap = CGRectGetMinY([label convertRect:label.bounds toView:layout]) - coverBottom;
                    CGFloat expected = CGRectGetMinY(block.frame) - coverBottom;
                    if (fabs(gap - expected) > 0.5)
                        HARNESS_FAIL(@"Compact Card cover-to-title gap %.2f, expected %.2f", gap, expected);
                    NSLog(@"[harness] PASS compact Card cover-to-title gap %.2f", gap);
                }
                if ([label.text isEqual:@"The Weeknd"] && (!label.userInteractionEnabled ||
                    !(label.accessibilityTraits & UIAccessibilityTraitButton))) HARNESS_FAIL(@"Creator lost its link");
            });
            NSMutableSet *want = [NSMutableSet setWithObject:@"Barre Beats"];
            if (line) [want addObjectsFromArray:@[@"The Weeknd", @"4 637 saves • 20h 28m"]];
            if (![args containsObject:@"no-description"])
                [want addObject:@"All music for beat-driven barre classes. Some cool-downs too! I'm always adding to the list"];
            if (![visible isEqual:want] || [creatorPictureState(page.view) hasPrefix:@"drawn"] != picture)
                HARNESS_FAIL(@"Playlist metadata: visible %@, expected %@, picture %@", visible, want, creatorPictureState(page.view));
            fprintf(stderr, "PASS playlist metadata\n");
            if ([args containsObject:@"check-gap-only"]) exit(0);
        }
    });
    box(creatorRow, UIView.class, CGRectMake(109.67, 0, columnWidth - 109.67, 34), nil);

    UIView *lengthRow = box(column, UIView.class, CGRectMake(0, 107, columnWidth, 15.33), nil);
    UIView *length = box(lengthRow, UIView.class, CGRectMake(0, 0, 126.33, 15.33), nil);
    label(length, CGRectMake(0, 0, 126.33, 15.33), @"4 637 saves • 20h 28m", 11, [UIColor colorWithWhite:1 alpha:0.7],
          @"Components.Header.UI.Metadata");
    box(lengthRow, UIView.class, CGRectMake(126.33, 0, columnWidth - 126.33, 15.33), nil);

    UIView *actionHost = box(blockInner, UIView.class, CGRectMake(0, 130.33, block.bounds.size.width, 48), nil);
    UIView *actionStack = box(actionHost, _TtC19LegacyUI_ECMCoreKit19AutoLayoutStackView.class,
                              CGRectMake(4, 0, actionHost.bounds.size.width - 4, 48), nil);
    UIView *container = box(actionStack, UIView.class, actionStack.bounds, nil);
    UIView *rowElement = box(container, _TtGC13Element_UIKit11ElementViewT_P_P__.class, CGRectMake(0, 0, 198, 48), nil);
    UIStackView *actions = (UIStackView *)box(rowElement, UIStackView.class, rowElement.bounds, @"HeaderActionsRow");
    actionButton(actions, CGRectMake(0, 4, 58, 40), @"Components.UI.WatchFeedEntityExplorerButton", @"Explore");
    // `late` on the launch line: save is not in the row yet, the way a playlist opened for the first time has it,
    // and arrives at 2.5 s as an arranged subview of the row, which lays out the row and nothing above it.
    BOOL late = [NSProcessInfo.processInfo.arguments containsObject:@"late"];
    if (late) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [actions insertArrangedSubview:actionButton(actions, CGRectMake(58, 0, 48, 48), @"Components.UI.AddToButton", @"Like")
                                   atIndex:0];
            NSLog(@"[harness] late: save arrived in the row");
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSLog(@"[harness] late: Play's right shows \"%@\"", trailingLabel(page.view));
        });
    } else if ([NSProcessInfo.processInfo.arguments containsObject:@"saved"]) {
        // Save with the Encore object behind it (download-mock.h), so the redesign can read whether it is saved.
        mockAddToButton(box(actions, UIView.class, CGRectMake(58, 0, 48, 48), nil));
    } else {
        actionButton(actions, CGRectMake(58, 0, 48, 48), @"Components.UI.AddToButton", @"Like");
    }
    // Drawn by Lottie, its state in its identifier and in the Encore object behind it (issue #65).
    UIView *downloadAction = box(actions, UIView.class, CGRectMake(106, 0, 48, 48), nil);
    if (![NSProcessInfo.processInfo.arguments containsObject:@"no-download"])
        mockDownloadButton(box(downloadAction, UIView.class, downloadAction.bounds, nil));
    actionButton(actions, CGRectMake(154, 2, 44, 44), @"Components.UI.ContextMenuButton", @"More options");

    UIView *mixShuffle = box(container, UIView.class, CGRectMake(container.bounds.size.width - 124, 0, 124, 48), nil);
    UIView *mixShuffleStack = box(mixShuffle, UIStackView.class, CGRectMake(0, 0, 68, 48), nil);
    box(mixShuffleStack, UIView.class, CGRectMake(0, 0, 20, 48), @"MixAndShuffleComposedUI.mixView");
    UIView *shuffleView = box(mixShuffleStack, UIView.class, CGRectMake(20, 0, 48, 48), @"MixAndShuffleComposedUI.shuffleView");
    UIView *shuffleElement = box(shuffleView, UIView.class, shuffleView.bounds, nil);
    UIView *shuffle = box(shuffleElement, UIButton.class, shuffleElement.bounds, @"Components.UI.ShuffleButton");
    shuffle.accessibilityLabel = @"Shuffle tracks";
    mockShuffleGlyph(shuffle);

    // The find-on-page toolbar the header conceals, whose Sort button is what the ⋯ sheet fires: one
    // identifier, in the header rather than in a cell the list reuses (trees/continuous/1.txt:1000).
    UIView *topAccessory = box(headerLayout, UIView.class, CGRectMake(0, 16, W, 134), @"_topAccessoryViewContainer");
    UIView *toolbarHeader = box(topAccessory, _TtCO19LegacyUI_ECMCoreKit5Views10HeaderView.class, CGRectMake(0, 0, W, 134), nil);
    UIView *toolbarContent = box(toolbarHeader, UIView.class, CGRectMake(16, 98, W - 32, 36), @"Components.Header.UI.Toolbar.Content");
    UIButton *find = detail ? (id)box(toolbarContent, UIButton.class, CGRectMake(0, 0, W - 96, 36),
        @"Components.Header.UI.Toolbar.SearchField") : nil;
    UIView *sortContainer = box(toolbarContent, UIView.class, CGRectMake(W - 94, 0, 62, 36), @"Components.Header.UI.Toolbar.ButtonContainer");
    sortContainer.hidden = YES;
    UIButton *headerSort = (UIButton *)box(sortContainer, UIButton.class, CGRectMake(16, 0, 30, 36), @"Components.Header.UI.Toolbar.Button");
    [headerSort setTitle:@"Sort" forState:UIControlStateNormal];
    [headerSort addTarget:page action:@selector(sgr_pillFired:) forControlEvents:UIControlEventTouchUpInside];
    headerSort.accessibilityLabel = @"Sort";

    // the play button, in the header's foreground plane
    UIView *foreground = box(headerLayout, UIView.class, headerLayout.bounds, @"_foregroundViewContainer");
    if (detail) foreground.userInteractionEnabled = NO;
    UIView *playHost = box(foreground, UIView.class, CGRectMake(W - 64, 457.33, 64, 48), nil);
    UIView *playButton = box(playHost, _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView.class, CGRectMake(0, 0, 48, 48), @"header-play-button");
    UIControl *condensed = (UIControl *)box(playButton, MockCondensedButton.class, playButton.bounds, nil);
    condensed.accessibilityLabel = @"Play";
    UIImageView *disc = [[UIImageView alloc] initWithFrame:condensed.bounds];
    disc.image = playGlyph();
    disc.backgroundColor = [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1];
    disc.layer.cornerRadius = 24;
    disc.clipsToBounds = YES;
    [condensed addSubview:disc];

    // The pass that used to lose the picture: while Spotify is still measuring, the block has no width of
    // its own, and the full bleed view is then the only child of the layout wide enough to be taken for it.
    // Taken for the block, everything it holds -- the picture with it -- was concealed, and concealing does
    // not come undone, so the hero stayed black for as long as the page was open (trees/continuous/3.txt
    // against 4.txt, 2026-09-20). The mix runs that pass before any other, so a regression shows here too.
    if (mix) {
        CGRect settled = block.frame;
        block.frame = CGRectMake(0, 266.67, 0, 0);
        [layout setNeedsLayout];
        [layout layoutIfNeeded];
        block.frame = settled;
        NSLog(@"[harness] the measuring pass is done: the full bleed view is %@",
              fullbleed.layer.hidden ? @"concealed" : @"still drawn");
    }

    if ([NSProcessInfo.processInfo.arguments containsObject:@"tablet-entry"]) {
        // Don't mount a portrait header before the first landscape pass. The readable
        // column, content layout and clipped background have different coordinate spaces.
        [header removeFromSuperview];
        [self.window makeKeyAndVisible];
        dispatch_async(dispatch_get_main_queue(), ^{
            CGSize landscapeSize = CGSizeMake(1194, 834), portraitSize = CGSizeMake(834, 1194);
            CGFloat landscapeHeight = 316, portraitHeight = 505;
            CGRect landscapeBlock = CGRectMake(360, 70, 620, 234);
            CGRect portraitBlock = CGRectMake(0, 267, portraitSize.width - 16, 238);
            for (NSNumber *wide in @[@YES, @NO, @YES]) {
                BOOL landscape = wide.boolValue;
                CGSize size = landscape ? landscapeSize : portraitSize;
                CGFloat width = size.width, height = landscape ? landscapeHeight : portraitHeight;
                page.view.frame = (CGRect){CGPointZero, size};
                list.frame = page.view.bounds;
                header.frame = CGRectMake(0, 0, width, height);
                for (UIView *v in @[headerLayout, clipping, background, wash, safeArea, contentContainer, contentView])
                    v.frame = header.bounds;
                layout.frame = CGRectOffset(header.bounds, landscape ? 90 : 0, 0);
                cover.frame = CGRectMake(20, 64, 182, 182);
                block.frame = landscape ? landscapeBlock : portraitBlock;
                UIView *track = SGFindIdentifier(list, @"Playlist.ItemCell", NULL);
                HARNESS_CHECK(track);
                track.frame = CGRectMake(0, height, width, 64);
                BOOL entry = !header.superview;
                if (entry) [page.view addSubview:header];
                list.contentOffset = CGPointMake(0, -list.adjustedContentInset.top);
                if (entry) {
                    wash.frame = CGRectMake(0, 0, width, 0);
                    [layout setNeedsLayout];
                    [layout layoutIfNeeded];
                    wash.frame = background.bounds;
                }
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                SGRHeaderInfo *info = (id)besideFind(header, @"SGRHeaderInfo");
                UIView *hero = besideFind(header, @"SGRPlaylistHero");
                HARNESS_CHECK(info.sgr_coverBeside && hero);
                if (entry) {
                    UIView *veil = veilFind(page.view, @"SGRFieldVeil");
                    if (veil) HARNESS_CHECK(page.view.subviews.lastObject == veil);
                }
                [info layoutIfNeeded];
                if (entry) {
                    HARNESS_CHECK(!lateModel.playlistDescription);
                    NSString *fits = [@"Playlist " stringByPaddingToLength:260 withString:@"editorial " startingAtIndex:0];
                    NSString *overflow = [fits stringByPaddingToLength:1200 withString:@"longer text " startingAtIndex:0];
                    for (NSString *body in @[fits, overflow, initialDescription]) {
                        lateModel.playlistDescription = body;
                        [layout setNeedsLayout];
                        [layout layoutIfNeeded];
                        [info layoutIfNeeded];
                        HARNESS_CHECK(info.sgr_coverBeside);
                        UILabel *label = besideDescription(info);
                        HARNESS_CHECK([label isKindOfClass:UILabel.class] && label.numberOfLines == 0);
                        NSAttributedString *text = label.attributedText;
                        NSParagraphStyle *style = [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
                        HARNESS_CHECK(style.lineSpacing > 0 && [text attribute:NSShadowAttributeName atIndex:0 effectiveRange:NULL]);
                        if (body == fits) {
                            HARNESS_CHECK([label.text isEqual:fits] && label.bounds.size.height > 2 * label.font.lineHeight);
                            HARNESS_CHECK(label.isAccessibilityElement && !label.userInteractionEnabled);
                        } else if (body == overflow) {
                            HARNESS_CHECK([label.text containsString:@"…"] && !label.userInteractionEnabled && !label.isAccessibilityElement);
                            UIView *more = info.accessibilityElements.lastObject;
                            HARNESS_CHECK([more isKindOfClass:NSClassFromString(@"SGRPlaylistDescription")] &&
                                          more.isAccessibilityElement && (more.accessibilityTraits & UIAccessibilityTraitButton));
                            HARNESS_CHECK(more.superview == info && more.bounds.size.height >= 44 &&
                                          CGRectContainsRect(more.frame, label.frame) && CGRectContainsRect(info.bounds, more.frame));
                            CGPoint corner = CGPointMake(CGRectGetMaxX(label.frame)-1, CGRectGetMaxY(label.frame)-1);
                            HARNESS_CHECK([info hitTest:corner withEvent:nil] == more);
                        }
                    }
                }
                CGRect art = [hero convertRect:hero.bounds toView:header];
                CGRect text = [info convertRect:info.bounds toView:header];
                HARNESS_CHECK(((UIImageView *)[hero valueForKey:@"picture"]).image && !CGRectIsEmpty(art));
                HARNESS_CHECK(CGRectContainsRect(header.bounds, art) && fabs(art.size.width - art.size.height) < 1);
                HARNESS_CHECK(CGRectContainsRect(header.bounds, text) && !CGRectIntersectsRect(art, text));
                for (UIView *v in info.subviews) {
                    if (v.hidden || !([v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class])) continue;
                    CGRect visible = [v convertRect:v.bounds toView:header];
                    HARNESS_CHECK(CGRectContainsRect(text, visible));
                    HARNESS_CHECK(CGRectGetMaxY(visible) <= [track convertPoint:CGPointZero toView:header].y);
                }
                // FTP keeps the content origin at page zero during collapse (as in setState below).
                CGFloat findHeight = CGRectGetHeight(topAccessory.bounds);
                void (^scroll)(BOOL, CGFloat) = ^(BOOL landscape, CGFloat d) {
                    CGSize size = landscape ? landscapeSize : portraitSize;
                    CGFloat width = size.width, height = landscape ? landscapeHeight : portraitHeight;
                    CGFloat collapse = height - 110;
                    page.view.frame = (CGRect){CGPointZero, size};
                    list.frame = page.view.bounds;
                    list.contentInset = UIEdgeInsetsMake(height + findHeight, 0, 0, 0);
                    track.frame = CGRectMake(0, 0, width, 64);
                    list.contentOffset = CGPointMake(0, d - height);
                    header.frame = CGRectMake(0, -findHeight - d, width, height + findHeight);
                    headerLayout.frame = CGRectMake(0, findHeight + d, width, height - d);
                    clipping.frame = background.frame = safeArea.frame = headerLayout.bounds;
                    background.alpha = d == collapse ? 0 : 1;
                    wash.frame = CGRectMake(0, -d, width, height);
                    contentContainer.frame = CGRectMake(0, -findHeight, width, height + findHeight - d);
                    contentView.frame = CGRectMake(0, findHeight, width, height - d);
                    layout.frame = CGRectOffset(contentView.bounds, landscape ? 90 : 0, 0);
                    block.frame = CGRectOffset(landscape ? landscapeBlock : portraitBlock, 0, -d);
                    [layout setNeedsLayout];
                    [layout layoutIfNeeded];
                    [info layoutIfNeeded];
                    HARNESS_CHECK(info.sgr_coverBeside);
                    HARNESS_CHECK(info.alpha == (d == collapse ? 0 : 1));
                    for (UIView *column in @[hero, info]) {
                        CGRect frame = [column convertRect:column.bounds toView:page.view];
                        HARNESS_CHECK(CGRectGetMaxY(frame) < [track convertPoint:CGPointZero toView:page.view].y);
                    }
                };
                scroll(landscape, 0);
                scroll(landscape, 120);
                scroll(!landscape, 120);
                scroll(!landscape, 180);
                scroll(!landscape, 120);
                scroll(!landscape, 0);
                scroll(!landscape, 120);
                for (NSNumber *distance in @[@120, @(height - 110), @120, @0]) {
                    CGFloat d = distance.doubleValue;
                    scroll(landscape, d);
                    for (UIView *column in @[hero, info]) {
                        CGRect frame = [column convertRect:column.bounds toView:page.view];
                        HARNESS_CHECK(fabs(CGRectGetMinY(frame) - (CGRectGetMinY(text) - d)) < 0.5);
                        HARNESS_CHECK(fabs(frame.size.height - text.size.height) < 0.5);
                    }
                }
                list.contentInset = UIEdgeInsetsZero;
                list.contentOffset = CGPointZero;
                track.frame = CGRectMake(0, height, width, 64);
                header.frame = CGRectMake(0, 0, width, height);
                headerLayout.frame = contentContainer.frame = contentView.frame = header.bounds;
                if (entry) {
                    UIView *play = besideFind(info, @"SGRPlayCapsule");
                    HARNESS_CHECK(play && !play.hidden);
                    CGFloat restPlayY = [play convertPoint:CGPointZero toView:layout].y;
                    CGRect restHeader = header.frame;
                    CGRect restLayout = layout.frame, restBackground = background.frame, restBlock = block.frame;
                    for (NSNumber *offset in @[@-60, @0, @120, @240]) {
                        CGFloat d = offset.doubleValue;
                        header.frame = CGRectOffset(restHeader, 0, -d);
                        CGRect content = restLayout, container = restBackground;
                        if (d == 240) {
                            content.size.height -= d;
                            container.size.height -= d;
                            block.frame = CGRectOffset(restBlock, 0, -d);
                        }
                        layout.frame = content;
                        background.frame = container;
                        wash.frame = CGRectMake(0, 0, width, height - MIN(0, d));
                        list.contentOffset = CGPointMake(0, d - list.adjustedContentInset.top);
                        [layout setNeedsLayout];
                        [layout layoutIfNeeded];
                        [info layoutIfNeeded];
                        HARNESS_CHECK(info.sgr_coverBeside);
                        HARNESS_CHECK(fabs([play convertPoint:CGPointZero toView:layout].y - restPlayY) < 0.5);
                    }
                    CGRect restPage = page.view.bounds;
                    void (^resize)(CGFloat, CGFloat) = ^(CGFloat w, CGFloat d) {
                        list.contentOffset = CGPointMake(0, d - list.adjustedContentInset.top);
                        page.view.bounds = CGRectMake(0, 0, w, restPage.size.height);
                        header.frame = CGRectMake(0, -d, w, height);
                        for (UIView *v in @[headerLayout, clipping, safeArea, contentContainer, contentView])
                            v.frame = header.bounds;
                        layout.frame = CGRectMake(0, 0, w, height - d);
                        block.frame = CGRectOffset(restBlock, 0, -d);
                        // The container stays at the top of the page; the plane leaves with the header.
                        background.frame = CGRectMake(0, d, w, height - 32 - d);
                        wash.frame = CGRectMake(0, -d, w, height);
                        [layout setNeedsLayout];
                        [layout layoutIfNeeded];
                        [info layoutIfNeeded];
                    };
                    for (NSNumber *offset in @[@240, @250]) {
                        resize(920, offset.doubleValue);
                        HARNESS_CHECK(info.sgr_coverBeside);
                        HARNESS_CHECK(fabs([play convertPoint:CGPointZero toView:layout].y - restPlayY) < 0.5);
                    }
                    resize(920, 0);
                    HARNESS_CHECK(info.sgr_coverBeside);
                    HARNESS_CHECK(CGRectContainsRect(background.bounds, [hero convertRect:hero.bounds toView:background]));
                    CGFloat resizedPlayY = [play convertPoint:CGPointZero toView:layout].y;
                    resize(920, 240);
                    HARNESS_CHECK(info.sgr_coverBeside);
                    HARNESS_CHECK(fabs([play convertPoint:CGPointZero toView:layout].y - resizedPlayY) < 0.5);
                    resize(390, 240);
                    HARNESS_CHECK(!info.sgr_coverBeside);
                    checkCorner(page.view);
                    resize(width, 0);
                    page.view.bounds = restPage;
                    HARNESS_CHECK(info.sgr_coverBeside);
                    UIImageView *picture = [hero valueForKey:@"picture"];
                    CALayer *scrim = [hero valueForKey:@"scrim"];
                    [hero layoutIfNeeded];
                    HARNESS_CHECK(!hero.layer.mask && scrim.hidden);
                    HARNESS_CHECK(cover.layer.hidden && !picture.hidden);
                    SGSetEnabled(SGRKeyCoverBeside, NO);
                    [layout setNeedsLayout];
                    [layout layoutIfNeeded];
                    checkCorner(page.view);
                    [hero layoutIfNeeded];
                    HARNESS_CHECK(!info.sgr_coverBeside && hero.layer.mask);
                    if ([NSUserDefaults.standardUserDefaults boolForKey:SGRKeyPlaylistFullCover]) {
                        // The landscape row is still beside the artwork at y=70. Supply the stacked
                        // measurement before expecting the full-screen hero to take over the square.
                        HARNESS_CHECK(!cover.layer.hidden && !cover.layer.mask);
                        block.frame = CGRectMake(0, CGRectGetMaxY(cover.frame), width - 16, restBlock.size.height);
                        [layout setNeedsLayout];
                        [layout layoutIfNeeded];
                        [hero layoutIfNeeded];
                        HARNESS_CHECK(cover.layer.hidden && !picture.hidden && !scrim.hidden);
                    } else {
                        HARNESS_CHECK(!cover.layer.hidden && !cover.layer.mask && picture.hidden && scrim.hidden);
                    }
                    SGSetEnabled(SGRKeyCoverBeside, YES);
                } else if (!landscape) {
                    UILabel *label = besideDescription(info);
                    layout.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryExtraExtraExtraLarge;
                    [layout updateTraitsIfNeeded];
                    SGSetEnabled(SGRKeyCoverBeside, NO);
                    [layout setNeedsLayout];
                    [layout layoutIfNeeded];
                    [info layoutIfNeeded];
                    HARNESS_CHECK(!info.sgr_coverBeside && label.bounds.size.width > 0);
                    // Fill the second line at the actual stacked width, leaving word breaks for XXXL.
                    CGFloat textWidth = label.bounds.size.width;
                    NSString *word = @"Mix ";
                    NSDictionary *stackedFont = @{NSFontAttributeName:label.font};
                    NSUInteger words = floor(textWidth / [word sizeWithAttributes:stackedFont].width);
                    NSString *line = [word stringByPaddingToLength:words * word.length withString:word startingAtIndex:0];
                    line = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                    HARNESS_CHECK([line sizeWithAttributes:stackedFont].width <= textWidth);
                    NSString *body = [@"Mix\n" stringByAppendingString:line];
                    lateModel.playlistDescription = body;
                    SGSetEnabled(SGRKeyCoverBeside, YES);
                    [layout setNeedsLayout];
                    [layout layoutIfNeeded];
                    [info layoutIfNeeded];
                    HARNESS_CHECK(info.sgr_coverBeside);
                    HARNESS_CHECK([layout.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryExtraExtraExtraLarge]);
                    HARNESS_CHECK([line sizeWithAttributes:@{NSFontAttributeName:label.font}].width > textWidth);
                    UIView *target = besideFind(info, @"SGRPlaylistDescription");
                    CGFloat largeSize = label.font.pointSize;
                    HARNESS_CHECK(target && !target.hidden && [label.text containsString:@"…"]);
                    SGSetEnabled(SGRKeyCoverBeside, NO);
                    // Invoke the hooked pass alone: a follow-up block layout would mask a stale preview.
                    [layout layoutSubviews];
                    HARNESS_CHECK(!info.sgr_coverBeside && label.font.pointSize < largeSize && label.numberOfLines == 2);
                    HARNESS_CHECK([label.text isEqual:body] && label.isAccessibilityElement);
                    HARNESS_CHECK(target.hidden && !target.isAccessibilityElement);
                    lateModel.playlistDescription = initialDescription;
                    [layout.traitOverrides removeTrait:UITraitPreferredContentSizeCategory.class];
                    [layout updateTraitsIfNeeded];
                    SGSetEnabled(SGRKeyCoverBeside, YES);
                }
            }
            if (SGRPageFullCover(SGRKeyPlaylistFullCover)) {
                NSLog(@"[harness] PASS playlist landscape entry, portrait and rotation back to landscape; late Cover Beside description, multiline, overflow and More");
                exit(0);
            }
            SGRPlaylistHero *hero = (id)besideFind(header, @"SGRPlaylistHero");
            CGRect besideBlock = block.frame;
            void (^present)(BOOL) = ^(BOOL beside) {
                SGSetEnabled(SGRKeyCoverBeside, beside);
                block.frame = beside ? besideBlock : CGRectMake(0, CGRectGetMaxY(cover.frame), layout.bounds.size.width - 16, besideBlock.size.height);
                [layout setNeedsLayout];
                [layout layoutIfNeeded];
                [hero layoutIfNeeded];
            };
            present(NO);
            checkStaticCard(hero, cover, nil);
            SGRPlaylistImportCover(motionURI, [[NSItemProvider alloc] initWithObject:greenCover()], ^(NSError *error) {
                if (error) HARNESS_FAIL(@"tablet motion import: %@", error);
                lateModel.playlistURI = motionURI;
                present(NO);
                checkAnimatedCard(hero, cover);
                SGRHeaderClip *clip = [hero valueForKey:@"clip"];
                present(YES);
                CALayer *scrim = [hero valueForKey:@"scrim"], *shade = [hero valueForKey:@"titleShade"];
                HARNESS_CHECK(cover.layer.hidden && !hero.layer.mask && scrim.hidden && shade.hidden);
                HARNESS_CHECK(fabs(hero.bounds.size.width - hero.bounds.size.height) < 1 &&
                    CGRectEqualToRect(clip.layer.frame, hero.bounds));
                present(NO);
                checkAnimatedCard(hero, cover);
                HARNESS_CHECK(clip == [hero valueForKey:@"clip"] && SGRPlaylistRemoveCover(motionURI, NULL));
                checkStaticCard(hero, cover, nil);
                NSLog(@"[harness] PASS pre-assigned animated Card to Cover Beside to stacked to native reset");
                exit(0);
            });
        });
        return YES;
    }
    [self.window makeKeyAndVisible];

    if ([NSProcessInfo.processInfo.arguments containsObject:@"cover-beside"]) {
        besideRun(self.window, page, page.view, @"Playlist", ^{
            [layout setNeedsLayout];
            [layout layoutIfNeeded];
        }, ^(NSString *text) {
            ((SPTFreeTierPlaylistEncoreHeaderViewController *)headerVC).headerController.defaultHeaderViewModel.playlistName = text;
        });
        return YES;
    }
    if (checkBars) {
        HarnessWhen(@"foreground playlist rows displayed", ^BOOL {
            UIWindow *window = veilFind(page.view, @"SGRHeaderInfo").window;
            return window.isKeyWindow && window.windowScene.activationState == UISceneActivationStateForegroundActive &&
                   UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{
            [list scrollRectToVisible:[barsArt convertRect:barsArt.bounds toView:list] animated:NO];
            playlistBarsCheck(barsCells[0], barsCells[1], barsArt, barsHost);
        });
        return YES;
    }

    // The header collapsing, and the page pulled down past the top, with the frames Spotify sets in each
    // (trees/continuous/2.txt and 4.txt). The hero has to slide up out of the clipping view with the plane
    // the wash is on, not be resized into a strip at the top of the screen.
    void (^setState)(NSString *) = ^(NSString *state) {
        BOOL collapsed = [state isEqualToString:@"collapsed"];
        BOOL pulled = [state isEqualToString:@"pulled"];
        CGFloat layoutHeight = collapsed ? 110 : (pulled ? 608 : 474);
        header.frame = CGRectMake(0, collapsed ? -498 : (pulled ? 0 : -134), W, 608);
        headerLayout.frame = CGRectMake(0, collapsed ? 498 : (pulled ? 0 : 134), W, layoutHeight);
        clipping.frame = CGRectMake(0, 0, W, layoutHeight);
        background.frame = CGRectMake(0, 0, W, layoutHeight);
        background.alpha = collapsed ? 0 : 1;
        wash.frame = collapsed ? CGRectMake(0, -364, W, 474) : CGRectMake(0, 0, W, layoutHeight);
        safeArea.frame = CGRectMake(0, 0, W, layoutHeight);
        contentContainer.frame = CGRectMake(0, pulled ? 0 : -134, W, collapsed ? 244 : 608);
        contentView.frame = CGRectMake(0, 134, W, collapsed ? 110 : 474);
        layout.frame = CGRectMake(0, 0, W, collapsed ? 110 : 474);
        cover.frame = collapsed ? CGRectMake(148.67, 68, 104.67, 104.67) : CGRectMake(round((W - 243) / 2), 68, 243, 243);
        // The full bleed picture is clipped away rather than shrunk: collapsed it is the width of the page
        // and no height at all, with the picture inside it still at its own size (trees/continuous/3.txt:1066).
        fullbleed.frame = collapsed ? CGRectMake(0, 0, W, 0) : CGRectMake(0, 0, W, 311);
        block.frame = collapsed ? CGRectMake(0, -26.33, W - 16, 136.33) : CGRectMake(0, pulled ? 461 : 327, W - 16, pulled ? 220 : 178.33);
        [layout setNeedsLayout];
        [layout layoutIfNeeded];
        UIView *hero = wash.subviews.firstObject;
        UIImageView *picture = [hero valueForKey:@"picture"];
        NSLog(@"[harness] state %@: hero %@ in the plane, %@ in the window, picture %@", state,
              NSStringFromCGRect(hero.frame), NSStringFromCGRect([wash convertRect:hero.frame toView:nil]),
              [picture isKindOfClass:UIImageView.class] && picture.image ? @"drawn" : @"EMPTY");
    };
    // `download` plays the download button's states instead of the header's (download-mock.h), with the page
    // left at rest and no sheet over it, for screenshots.
    BOOL downloads = [NSProcessInfo.processInfo.arguments containsObject:@"download"];
    if (downloads) {
        downloadScript();
        return YES;
    }
    // `other saved`: save becomes a checkmark when the playlist is saved, and save again once it is removed, each
    // change heard through the header controller's -update as on the phone (nothing is laid out).
    if ([NSProcessInfo.processInfo.arguments containsObject:@"saved"]) {
        at(2, ^{ NSLog(@"[harness] saved: before, Play's right shows \"%@\"", trailingLabel(page.view)); });
        at(2.5, ^{
            setAddTo(1);
            [(id)headerVC update];
            UIView *download = SGRFindByIdentifier(page.view, @"Retrine.Header.Download", NULL);
            HARNESS_CHECK(download && !download.hidden && [trailingLabel(page.view) isEqual:@"Remove from Your Library"]);
        });
        at(3.2, ^{ NSLog(@"[harness] saved: saved, Play's right shows \"%@\"", trailingLabel(page.view)); });
        at(4.5, ^{
            setAddTo(0);
            [(id)headerVC update];
        });
        at(5.2, ^{ NSLog(@"[harness] saved: removed, Play's right shows \"%@\"", trailingLabel(page.view)); });
        at(6, ^{
            ((UIButton *)sgh_downloadButton).enabled = NO;
            setAddTo(1);
            [(id)headerVC update];
            UIView *download = SGRFindByIdentifier(page.view, @"Retrine.Header.Download", NULL);
            HARNESS_CHECK(download.hidden && [trailingLabel(page.view) isEqual:@"Remove from Your Library"]);
        });
        at(6.7, ^{ NSLog(@"[harness] saved: saved, download disabled, Play's right shows \"%@\"", trailingLabel(page.view)); });
        return YES;
    }
    // `veil` / `veil-off` (../album/hero-veil-check.h), instead of the scripted states: the list scrolls and the header
    // goes up with it, as at the start of a scroll on the phone; at rest the list is at its adjusted top inset.
    // `veil-card`: the veil is drawn on the picture in Spotify's own square, which only Spotify moves.
    NSString *veil = veilMode();
    if (veil || edges || detail) {
        if (edges) {
            header.frame = CGRectOffset(header.frame, 0, 220);
            wash.backgroundColor = UIColor.blueColor;
        }
        CGRect rest = header.frame;
        BOOL card = [veil isEqualToString:@"veil-card"];
        UIView *root = page.view;
        void (^place)(CGFloat) = ^(CGFloat d) {
            header.frame = CGRectOffset(rest, 0, -MAX(0, d));
            list.contentOffset = CGPointMake(0, d - list.adjustedContentInset.top);
        };
        if (detail) {
            HarnessWhen(@"playlist hero and title ready", ^BOOL {
                return sg_holdChecked && veilFind(root, @"SGRPlaylistHero").window && veilTitle(veilFind(root, @"SGRHeaderInfo")).window;
            }, ^{
                SGRHeaderInfo *info = (id)veilFind(root, @"SGRHeaderInfo");
                UILabel *compact = info.compactTitle;
                HARNESS_CHECK(compact.superview == root && compact.layer.zPosition > header.layer.zPosition &&
                              compact.layer.zPosition > list.layer.zPosition);
                SGRMirrorButton *download, *more;
                pinnedOn(root, &download, &more);
                HARNESS_CHECK(more && !more.hidden && !download);
                UINavigationBar *bar = page.navigationController.navigationBar;
                UILabel *name = [info valueForKey:@"title"];
                CGFloat distance = [name convertPoint:CGPointZero toView:root].y - CGRectGetMaxY(compact.frame);
                CGFloat reserved = info.reservedTopInset;
                place(-96);
                HARNESS_CHECK(name.alpha == 1 && compact.alpha == 0 && !info.layer.mask);
                place(0);
                HARNESS_CHECK(info.reservedTopInset == reserved && compact == info.compactTitle && !info.layer.mask);
                place(distance - 22);
                HARNESS_CHECK(fabs(compact.alpha - 0.5) < 0.01 && fabs(name.alpha - 0.5) < 0.01);
                page.navigationItem.title = name.text;
                [bar layoutIfNeeded];
                UIView *native = veilFind(bar, @"_UINavigationBarTitleControl");
                UIView *back = veilFind(bar, @"_UIButtonBarButton");
                HARNESS_CHECK(native.window && native.layer.mask && native.accessibilityElementsHidden && back.window);
                CGRect leading = [back convertRect:back.bounds toView:root];
                HARNESS_CHECK(rtl ? CGRectGetMaxX(compact.frame) < CGRectGetMinX(leading) && CGRectGetMinX(compact.frame) > CGRectGetMaxX(more.frame)
                                  : CGRectGetMinX(compact.frame) > CGRectGetMaxX(leading) && CGRectGetMaxX(compact.frame) < CGRectGetMinX(more.frame));
                checkDetailTransition(root, info, nil, ^(CGFloat d) {
                    place(d);
                    HARNESS_CHECK(native.layer.mask && compact == info.compactTitle);
                });
                if (SGRPageFullCover(SGRKeyPlaylistFullCover)) checkPhotoDissolve(veilFind(root, @"SGRPlaylistHero"));
                dispatch_block_t finish = ^{
                    [header removeFromSuperview];
                    [bar layoutIfNeeded];
                    HARNESS_CHECK(!compact.superview && !native.layer.mask && !native.accessibilityElementsHidden);
                    NSLog(@"[harness] PASS playlist detail %@: compact above header, native concealed until detach", rtl ? @"RTL" : @"LTR");
                    exit(0);
                };
                if (rtl) finish();
                place(0);
                checkMotion(headerVC, wash, layout, cover, info, find, list, setState, finish);
            });
            return YES;
        }
        if (edges) {
            HarnessWhen(@"playlist page visible", ^BOOL {
                return sg_holdChecked && veilFind(root, @"SGRPlaylistHero").window && !veilFind(root, @"SGRFieldVeil") &&
                       UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
            }, ^{
                UIView *hero = veilFind(root, @"SGRPlaylistHero");
                for (NSNumber *d in @[@0, @90, @320]) {
                    place(d.doubleValue);
                    [hero layoutIfNeeded];
                    veilCheckEdge(hero, d.integerValue, NO);
                }
                NSLog(@"[harness] PASS playlist veil edges: %@ at 0/90/320", mix ? @"Mix" : @"full cover");
                exit(0);
            });
            return YES;
        }
        veilRun(root, @"playlist", veil, NO, !card, 2.5, card ? ^UIView *(UIView *hero) {
            NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
            while (queue.count) {
                UIView *v = queue.firstObject;
                [queue removeObjectAtIndex:0];
                if ([v.accessibilityIdentifier isEqualToString:@"Components.Header.UI.ArtworkImage"]) return veilFind(v, @"UIImageView");
                [queue addObjectsFromArray:v.subviews];
            }
            return nil;
        } : ^UIView *(UIView *hero) { return veilPictureSurface(hero); }, place);
        return YES;
    }
    for (NSUInteger i = 0; i < 3; i++) {
        NSString *state = @[@"rest", @"collapsed", @"pulled"][i];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((4 + i * 4) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            setState(state);
        });
    }

    // Spotify fading its cover square and its color wash back in as the header opens, which it does on the
    // scroll itself with nothing laid out: only the hook on that scroll sees it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(16 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        setState(@"rest");
        cover.alpha = 1;
        gradient.alpha = 1;
        NSLog(@"[harness] Spotify's cover and wash faded back in");
        [(SPTFreeTierPlaylistEncoreHeaderViewController *)headerVC entityHeaderViewController:nil didUpdateVisibleRect:CGRectZero];
        NSLog(@"[harness] after Spotify's fade back in: cover a=%.2f layer.hidden=%d, wash a=%.2f layer.hidden=%d",
              cover.alpha, cover.layer.hidden, gradient.alpha, gradient.layer.hidden);
    });

    // The ⋯ the redesign pins over the page: outside the list and the header both, so it holds its place
    // while the header collapses and the list scrolls (issue #57). Tapped, it fires Spotify's own.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *pinned = nil;
        for (UIView *sub in page.view.subviews) {
            if ([NSStringFromClass(sub.class) isEqualToString:@"SGRMirrorButton"]) pinned = sub;
        }
        UIImageView *pinnedGlyph = nil;
        for (UIView *sub in pinned.subviews) {
            if ([sub isKindOfClass:UIImageView.class]) pinnedGlyph = (UIImageView *)sub;
        }
        NSLog(@"[harness] pinned more: %@ on the page, hidden=%d, glyph %@ tinted %@",
              pinned ? NSStringFromCGRect(pinned.frame) : @"MISSING", pinned.hidden,
              pinnedGlyph.image.renderingMode == UIImageRenderingModeAlwaysTemplate ? @"template" : @"as Spotify drew it",
              pinnedGlyph.tintColor);
        UIView *hit = [page.view hitTest:CGPointMake(CGRectGetMidX(pinned.frame), CGRectGetMidY(pinned.frame)) withEvent:nil];
        NSLog(@"[harness] pinned more takes the touch: %@", NSStringFromClass(hit.class));
        // The wash over the hero: its gradient concealed and its own black taken off, so the picture shows
        // through whether the Mix feature raised its alpha or not.
        NSLog(@"[harness] the plane's second wash: a=%.2f, paint a=%.0f, gradient %@", mixWash.alpha,
              mixWash.layer.backgroundColor ? CGColorGetAlpha(mixWash.layer.backgroundColor) : 0,
              mixGradient.layer.mask ? @"masked" : @"DRAWN");
        // The creator line: a tap on the name, nowhere else.
        UIView *info = nil;
        for (UIView *v = block; v; v = nil) {
            for (UIView *sub in v.subviews) if ([sub isKindOfClass:SGRHeaderInfo.class]) info = sub;
        }
        UIView *name = nil;
        for (UIView *sub in info.subviews) {
            if ([sub isKindOfClass:UILabel.class] && [((UILabel *)sub).text isEqualToString:@"The Weeknd"]) name = sub;
        }
        UIView *onName = [info hitTest:CGPointMake(CGRectGetMidX(name.bounds) + name.frame.origin.x, CGRectGetMidY(name.frame)) withEvent:nil];
        UIView *besideName = [info hitTest:CGPointMake(24, CGRectGetMidY(name.frame)) withEvent:nil];
        NSLog(@"[harness] creator line: on the name %@, beside it %@", onName ? NSStringFromClass(onName.class) : @"through",
              besideName ? NSStringFromClass(besideName.class) : @"through");
        for (UIGestureRecognizer *tap in name.gestureRecognizers) {
            [tap.view.superview performSelector:NSSelectorFromString(@"sgr_creatorTapped")];
        }
        // The list asks every cell how tall it wants to be, which is where the curation row answers 0 and
        // closes up: the harness's list is a plain scroll view, so it asks the way ListLayout does.
        if (handover) {
            UICollectionViewLayoutAttributes *wanted = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:
                                                        [NSIndexPath indexPathForItem:0 inSection:0]];
            wanted.frame = curation.frame;
            CGSize answered = [(UICollectionViewCell *)curation preferredLayoutAttributesFittingAttributes:wanted].size;
            curation.frame = CGRectMake(0, curation.frame.origin.y, answered.width, answered.height);
            NSLog(@"[harness] the curation row answered %.0fpt tall", answered.height);
        }
    });

    // The ⋯ sheet: tapping the pinned button records the page, and the menu that opens a moment later takes
    // Sort and Mix into its table's header (issue #53). Then Sort is tapped, which has to fire Spotify's own
    // pill even though its cell is closed up to nothing.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIControl *pinnedMore = nil;
        for (UIView *sub in page.view.subviews) {
            if ([NSStringFromClass(sub.class) isEqualToString:@"SGRMirrorButton"]) pinnedMore = (UIControl *)sub;
        }
        [pinnedMore sendActionsForControlEvents:UIControlEventTouchDown];
        [pinnedMore sendActionsForControlEvents:UIControlEventTouchUpInside];
        _TtC24ContextMenu_InternalImpl25ContextMenuViewController *menu =
            [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
        [page presentViewController:menu animated:NO completion:^{
            [menu.view setNeedsLayout];
            [menu.view layoutIfNeeded];
            [menu.table layoutIfNeeded];
            UIView *block = menu.table.tableHeaderView;
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            for (UIView *row in block.subviews) {
                if (!row.hidden) [rows addObject:[NSString stringWithFormat:@"%@ %@", row.accessibilityLabel,
                                                  NSStringFromCGRect(row.frame)]];
            }
            NSLog(@"[harness] the sheet's header is %@ %.0fpt: %@ (handover %d)",
                  block ? NSStringFromClass(block.class) : @"MISSING", block.bounds.size.height,
                  [rows componentsJoinedByString:@", "], handover);
            UIControl *select = nil;
            for (UIView *row in block.subviews) {
                if (!row.hidden && [row.accessibilityLabel isEqualToString:@"Select"]) select = (UIControl *)row;
            }
            BOOL shown = [NSUserDefaults.standardUserDefaults boolForKey:@"spotifyglass.redesign.playlist.glassChips"];
            check((select != nil) == (chipsRow && !shown), select ? @"Select is on the sheet" : @"Select is not on the sheet");
            if (chipsRow) {
                check(!select.selected, @"Select is not checked while the mode is off");
                [select sendActionsForControlEvents:UIControlEventTouchUpInside];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    check(sg_selectFired == (shown ? 0 : 1), [NSString stringWithFormat:@"Spotify's Select fired %ld times", (long)sg_selectFired]);
                    if (!select) return;
                    check(!sg_selectUnderSheet, @"it fired once the sheet had gone");
                    [pinnedMore sendActionsForControlEvents:UIControlEventTouchDown];
                    [pinnedMore sendActionsForControlEvents:UIControlEventTouchUpInside];
                    _TtC24ContextMenu_InternalImpl25ContextMenuViewController *again =
                        [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
                    [page presentViewController:again animated:NO completion:^{
                        [again.view setNeedsLayout];
                        [again.view layoutIfNeeded];
                        UIControl *on = nil;
                        for (UIView *row in again.table.tableHeaderView.subviews) {
                            if (!row.hidden && [row.accessibilityLabel isEqualToString:@"Select"]) on = (UIControl *)row;
                        }
                        check(on.selected, @"Select is checked while the mode is on");
                    }];
                });
                return;
            }
            for (UIView *row in block.subviews) {
                if (!row.hidden) [(UIControl *)row sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
        }];
    });

    // Spotify lays the column and the action row out again after the header's pass: their children go back
    // where its own layout put them, and the redesign has to take them again from its own watch on each.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSArray<NSValue *> *columnFrames = @[[NSValue valueWithCGRect:CGRectMake(0, 0, columnWidth, 29.67)],
                                             [NSValue valueWithCGRect:CGRectMake(0, 33.67, columnWidth, 31.33)],
                                             [NSValue valueWithCGRect:CGRectMake(0, 69, columnWidth, 34)],
                                             [NSValue valueWithCGRect:CGRectMake(0, 107, columnWidth, 15.33)]];
        for (NSUInteger i = 0; i < columnFrames.count && i < column.subviews.count; i++) {
            column.subviews[i].frame = columnFrames[i].CGRectValue;
        }
        shuffleView.frame = CGRectMake(20, 0, 48, 48);
        for (NSUInteger i = 0; i < actions.subviews.count; i++) {
            actions.subviews[i].frame = CGRectMake(i * 48, i == 0 ? 4 : 0, i == 0 ? 58 : 48, i == 0 ? 40 : 48);
        }
        [column setNeedsLayout];
        [actions setNeedsLayout];
        NSLog(@"[harness] Spotify's own frames put back");
    });

    // Pressing Play: Spotify reconfigures the header and shows the wash and the play disc again with
    // -setHidden:NO (trees/continuous/1.txt, 2026-09-18). They must stay drawn by nothing.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(17 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gradient.hidden = NO;
        playButton.hidden = NO;
        cover.hidden = NO;
        NSLog(@"[harness] Pressing Play: wash hidden=%d masked=%d, disc hidden=%d masked=%d, cover hidden=%d masked=%d",
              gradient.hidden, gradient.layer.mask != nil, playButton.hidden, playButton.layer.mask != nil,
              cover.hidden, cover.layer.mask != nil);
    });
    if ([NSProcessInfo.processInfo.arguments containsObject:@"verify-actions"])
        HarnessWhen(@"pinned hold observed and released", ^BOOL { return sg_holdChecked; }, ^{
            BOOL independent = (mix || [NSProcessInfo.processInfo.arguments containsObject:@"other"]) &&
                ![NSProcessInfo.processInfo.arguments containsObject:@"no-download"];
            verifyMixActions(page, independent, playButton, setState);
        });
    return YES;
}

@end

// Before every %ctor, so the redesign's gate reads on.
__attribute__((constructor(101))) static void sgr_harnessDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"verify-detail"] ||
        [NSProcessInfo.processInfo.arguments containsObject:@"tablet-entry"])
        [NSUserDefaults.standardUserDefaults registerDefaults:@{SGRKeyHeroScrollVeil:@YES}];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGRHarnessDelegate.class));
    }
}
