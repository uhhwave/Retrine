#import "Core/SGCore.h"
#import "Shared/AdBlock/AdBlock.h"
#import "AlbumQueue.h"
#import "Shared/GlassNotice/SGGlassNotice.h"

#import "AlbumPage.h"
#import "Shared/ArtistProfile/SGArtistProfileMenu.h"
#import "Shared/SpotifyControls/SGControlActivation.h"
#import "Shared/SpotifyControls/SGDownloadState.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/ContextMenu/SGRContextMenuRows.h"

@interface SGAlbumMenuSource : NSObject
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIView *page, *header, *download;
@end
@implementation SGAlbumMenuSource
@end

static char kSourceKey, kFooterKey, kNativeKey, kSeenKey, kUnavailableKey;
static SGAlbumMenuSource *sg_pending;
static CFTimeInterval sg_markedAt;
static NSString *const kPageClass = @"_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView";
static NSString *const kDownloadID = @"spotifyglass.albumDownload";

static SGAlbumMenuSource *albumSource(UIView *view) {
    // The page model is the authority; a track's own ⋯ shares the page but has another identifier.
    static Class pageClass;
    if (!pageClass) pageClass = NSClassFromString(kPageClass);
    UIView *page = view;
    while (page && ![page isKindOfClass:pageClass]) page = page.superview;
    if (!page) return nil;
    NSString *uri = SGAlbumPageURI(page);
    if (!SGAlbumQueueIsAlbumURI(uri)) return nil;
    NSString *identifier = [SGAlbumQueueButtonPrefix stringByAppendingString:[uri substringFromIndex:@"spotify:album:".length]];
    if (![view.accessibilityIdentifier isEqualToString:identifier]) return nil;
    UIView *header = nil;
    for (UIView *v = view; v != page; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:@"CreativeWorkPlatform.Header"]) { header = v; break; }
    }
    // A pinned button lives outside the header. Find the original inside the header only.
    if (!header) header = SGFirstView(page, ^BOOL(UIView *candidate) {
        return [candidate.accessibilityIdentifier isEqualToString:@"CreativeWorkPlatform.Header"] &&
            SGFirstView(candidate, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:identifier]; });
    });
    if (!header) return nil;
    SGAlbumMenuSource *source = [SGAlbumMenuSource new];
    source.uri = uri;
    source.page = page;
    source.header = header;
    return source;
}

BOOL SGAlbumDownloadMoves(UIView *more, UIView *download) {
    if (!download || !SGFlag(SGKeyAlbumDownloadMenu, NO) || !SGRSourceEnabled(more) || more.hidden) return NO;
    SGAlbumMenuSource *source = albumSource(more);
    return source && ![objc_getAssociatedObject(download, &kUnavailableKey) isEqual:source.uri] &&
        [download isDescendantOfView:source.header] && SGRReadDownload(download, NULL, NULL);
}

static void offerInHeader(SGAlbumMenuSource *source, BOOL fallback) {
    UIView *download = source.download;
    if (!download || fallback == [objc_getAssociatedObject(download, &kUnavailableKey) isEqual:source.uri]) return;
    objc_setAssociatedObject(download, &kUnavailableKey, fallback ? source.uri : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    for (UIView *v = download; v; v = v.superview) {
        [v setNeedsLayout];
        if (v == source.page) break;
    }
}

void SGAlbumQueueMarkSource(UIView *view) {
    SGArtistProfileMarkSource(view);
    BOOL move = SGFlag(SGKeyAlbumDownloadMenu, NO);
    sg_pending = move || SGHidden(SGKeyFakePremium) ? albumSource(view) : nil;
    if (move && sg_pending) {
        sg_pending.download = SGFirstView(sg_pending.header, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier hasPrefix:SGGranularDownloadPrefix];
        });
    }
    sg_markedAt = CACurrentMediaTime();
}

// Spotify's item number "11" first, so another language still matches, then the English title, as
// Redesigned/ContextMenu's quickItems() does for a sheet without the number.
static BOOL isNativeQueueView(UIView *view) {
    if ([view.accessibilityIdentifier isEqualToString:@"11"]) return YES;
    if (![view isKindOfClass:UILabel.class]) return NO;
    NSString *title = [((UILabel *)view).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [title.lowercaseString isEqualToString:@"add to queue"];
}

static NSString *downloadTitle(SGRDownloadState state) {
    switch (state) {
        case SGRDownloadNone: return SGL(@"settings.album.hide.download.title", @"Download");
        case SGRDownloadWaiting:
        case SGRDownloadDownloading: return SGL(@"settings.pixie.action.cancel_download", @"Cancel download");
        case SGRDownloadDownloaded: return SGL(@"album.download.remove", @"Remove download");
        case SGRDownloadError: return SGL(@"album.download.retry", @"Retry download");
    }
}

static BOOL isNativeDownloadView(UIView *view, UIView *download) {
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier hasPrefix:SGGranularDownloadPrefix] || [identifier hasPrefix:SGPlainDownloadPrefix]) return YES;
    NSString *label = [view isKindOfClass:UILabel.class] ? ((UILabel *)view).text : view.accessibilityLabel;
    NSString *title = [label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    if (!title.length) return NO;
    if ([title isEqual:download.accessibilityLabel.lowercaseString]) return YES;
    return [@[@"download", @"remove download", @"cancel download", @"retry download",
              downloadTitle(SGRDownloadNone).lowercaseString, downloadTitle(SGRDownloadWaiting).lowercaseString,
              downloadTitle(SGRDownloadDownloaded).lowercaseString, downloadTitle(SGRDownloadError).lowercaseString] containsObject:title];
}

typedef NS_OPTIONS(NSUInteger, SGAlbumRows) { SGQueueRow = 1, SGDownloadRow = 2, SGDownloadHidden = 4 };

static BOOL hiddenInLayout(NSString *title, NSString *identifier) {
    NSString *layout = SGRedesignedUI() ? SGRKeyAlbumMenuLayout : SGKeyNativeAlbumMenuLayout;
    NSArray *hidden = SGRMenuLayoutForKey(layout)[@"hidden"];
    if (!hidden.count) return NO;
    NSCountedSet *identifiers = SGRMenuIdentifiers(layout);
    if (identifier.length) [identifiers addObject:identifier];
    NSString *key = SGRSpotifyMenuKey(layout, title, identifier, identifiers);
    return key && [hidden containsObject:key];
}

static BOOL canUseDownloadRow(UITableViewCell *cell, SGRSheetRow *row) {
    if (!cell.userInteractionEnabled || (cell.accessibilityTraits & UIAccessibilityTraitNotEnabled)) return NO;
    UIControl *action = SGFirstControlIn(cell);
    if (action) {
        if (!action.userInteractionEnabled || !SGRSourceEnabled(action) || !SGShownUnder(action, cell)) return NO;
        // A dim Premium title isn't a disabled control. Only the dropdown uses the title's ink to gate taps.
        if (SGNativeUI()) return YES;
    }
    return row.enabled;
}

static SGAlbumRows nativeRows(UITableView *table, UIView *download) {
    __block SGAlbumRows found = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger index = 0; index < [table numberOfRowsInSection:section]; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
            UITableViewCell *cell = [table cellForRowAtIndexPath:path];
            cell = cell ?: [table.dataSource tableView:table cellForRowAtIndexPath:path];
            BOOL checkDownload = download && !(found & SGDownloadRow);
            SGForEachView(cell, ^(UIView *v) {
                if (isNativeQueueView(v)) found |= SGQueueRow;
                if (checkDownload && isNativeDownloadView(v, download)) found |= SGDownloadRow;
            });
            if (checkDownload && (found & SGDownloadRow)) {
                SGRSheetRow *row = SGRContextMenuReadRow(table, path, YES);
                if (!canUseDownloadRow(cell, row) || hiddenInLayout(row.title, row.identifier)) found |= SGDownloadHidden;
            }
            if ((found & SGQueueRow) && (!download || (found & SGDownloadRow))) return found;
        }
    }
    return found;
}

static BOOL sameDownloadAction(UIView *download, SGRDownloadState shown) {
    SGRDownloadState current;
    if (!SGRReadDownload(download, &current, NULL)) return NO;
    return [downloadTitle(shown) isEqual:downloadTitle(current)];
}

@interface SGAlbumQueueRow : UIControl
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIViewController *menu;
@property (nonatomic, strong) SGAlbumMenuSource *source;
- (void)showDownload:(SGRDownloadState)state;
@end
@implementation SGAlbumQueueRow {
    UILabel *_title;
    UIImageView *_icon;
    NSTimer *_downloadTimer;
    SGRDownloadState _shown;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _title = [UILabel new];
    _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _title.adjustsFontForContentSizeCategory = YES;
    _title.textColor = UIColor.whiteColor;
    _icon = [UIImageView new];
    _icon.tintColor = [UIColor colorWithWhite:1 alpha:0.65];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    for (UIView *v in @[_title, _icon]) { v.userInteractionEnabled = NO; [self addSubview:v]; }
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(activate) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_downloadTimer invalidate];
    _downloadTimer = nil;
    if (!self.window || !self.source || !self.enabled) return;
    // Spotify doesn't lay out the sheet as progress changes. Match the pinned button's active cadence.
    __weak SGAlbumQueueRow *weakRow = self;
    _downloadTimer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        SGAlbumQueueRow *row = weakRow;
        SGRDownloadState state;
        if (SGRReadDownload(row.source.download, &state, NULL)) [row showDownload:state];
    }];
    [NSRunLoop.mainRunLoop addTimer:_downloadTimer forMode:NSRunLoopCommonModes];
}
- (void)dealloc {
    [_downloadTimer invalidate];
}
- (void)showDownload:(SGRDownloadState)state {
    if (self.tracking || !self.enabled) return;
    NSString *title = self.source ? downloadTitle(state) : SGL(@"settings.album.queue.add", @"Add to Queue");
    if ([_title.text isEqual:title]) return;
    if (_title.text && SGRedesignedUI()) [self.menu.viewIfLoaded setNeedsLayout];
    _shown = state;
    self.accessibilityLabel = _title.text = title;
    self.accessibilityIdentifier = self.source ? kDownloadID : @"spotifyglass.albumQueue";
    NSString *symbol = @"text.line.last.and.arrowtriangle.forward";
    if (self.source) {
        switch (state) {
            case SGRDownloadNone: symbol = @"arrow.down.circle"; break;
            case SGRDownloadWaiting:
            case SGRDownloadDownloading: symbol = @"stop.circle"; break;
            case SGRDownloadDownloaded: symbol = @"minus.circle"; break;
            case SGRDownloadError: symbol = @"arrow.clockwise"; break;
        }
    }
    _icon.image = [UIImage systemImageNamed:symbol];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    _icon.frame = CGRectMake(16, (h - 24) / 2, 24, 24);
    _title.frame = CGRectMake(56, 0, MAX(0, w - 72), h);
    if (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) {
        for (UIView *view in @[_icon, _title])
            view.frame = CGRectOffset(view.frame, w - CGRectGetMinX(view.frame) - CGRectGetMaxX(view.frame), 0);
    }
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:highlighted ? 0.08 : 0];
}
- (void)activate {
    if (!self.enabled) return;
    UIViewController *menu = self.menu;
    SGAlbumMenuSource *source = self.source;
    SGRDownloadState promised = _shown;
    if (source && !sameDownloadAction(source.download, promised)) return;
    self.enabled = NO;
    if (source) {
        [_downloadTimer invalidate];
        [menu dismissViewControllerAnimated:YES completion:^{
            UIView *download = source.download, *header = source.header, *page = source.page;
            if (!page.window || ![header isDescendantOfView:page] || ![download isDescendantOfView:header] ||
                ![SGAlbumPageURI(page) isEqual:source.uri] || !sameDownloadAction(download, promised)) return;
            SGRActivate(download);
        }];
        return;
    }
    // The app's own window: the redesign presents the menu from a window of the mod's that drops under the app's
    // once the menu is gone, which would hide the notice.
    UIWindow *window;
    for (UIWindow *w in menu.viewIfLoaded.window.windowScene.windows) {
        if (!w.hidden && w.windowLevel == UIWindowLevelNormal) { window = w; break; }
    }
    NSString *uri = self.uri;
    [menu dismissViewControllerAnimated:YES completion:nil];
    SGAlbumQueueAdd(uri, ^(NSUInteger count, NSString *error) {
        if (error) {
            [SGGlassNotice showIn:window title:error detail:nil symbol:@"exclamationmark.circle"];
        } else {
            NSString *songs = count == 1 ? SGL(@"settings.album.queue.one_song", @"1 song") : [NSString stringWithFormat:SGL(@"settings.album.queue.songs_format", @"%lu songs"), (unsigned long)count];
            SGShowQueueConfirmation(window, songs);
        }
    });
}
@end

void SGAlbumQueueInstall(UIViewController *menu) {
    SGAlbumMenuSource *source = objc_getAssociatedObject(menu, &kSourceKey);
    if (!source) return;
    UITableView *table = SGTableIn(menu.viewIfLoaded, 6);
    if (table.bounds.size.width <= 0) return;
    NSInteger rows = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) rows += [table numberOfRowsInSection:section];
    // Wait for Spotify's rows, so its own queue row wins whenever it is present. Decided once per menu,
    // because the scan asks the data source for cells it never shows.
    if (!rows) return;
    NSNumber *native = objc_getAssociatedObject(menu, &kNativeKey);
    if (!native) {
        native = @(nativeRows(table, source.download));
        objc_setAssociatedObject(menu, &kNativeKey, native, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (native.unsignedIntegerValue & SGDownloadRow) offerInHeader(source, (native.unsignedIntegerValue & SGDownloadHidden) != 0);
    }
    UIView *footer = objc_getAssociatedObject(menu, &kFooterKey);
    BOOL queue = SGHidden(SGKeyFakePremium) && !(native.unsignedIntegerValue & SGQueueRow);
    BOOL download = source.download && !(native.unsignedIntegerValue & SGDownloadRow);
    if (!queue && !download) return;
    UIView *other = table.tableFooterView;
    if (other && other != footer && (other.bounds.size.height > 0 || other.subviews.count || [other isKindOfClass:UIControl.class])) {
        if (download) offerInHeader(source, YES);
        return;
    }
    SGRDownloadState state = SGRDownloadNone;
    if (download) {
        BOOL readable = SGRReadDownload(source.download, &state, NULL);
        BOOL hidden = SGRedesignedUI() && hiddenInLayout(downloadTitle(state), kDownloadID);
        offerInHeader(source, hidden || !readable);
        if (!readable) download = NO;
    }
    if (!footer) {
        if (!queue && !download) return;
        footer = [UIView new];
        for (NSUInteger i = 0; i < queue + download; i++) {
            SGAlbumQueueRow *row = [[SGAlbumQueueRow alloc] initWithFrame:CGRectZero];
            row.menu = menu;
            row.uri = source.uri;
            if (download && i == 0) row.source = source;
            [footer addSubview:row];
        }
        objc_setAssociatedObject(menu, &kFooterKey, footer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat height = MAX(56, [UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight + 24);
    CGSize size = CGSizeMake(table.bounds.size.width, height * footer.subviews.count);
    CGFloat y = 0;
    for (SGAlbumQueueRow *row in footer.subviews) {
        [row showDownload:state];
        row.frame = CGRectMake(0, y, size.width, height);
        y += height;
    }
    // The table moves its footer to the end of the content, so only the size says whether it changed.
    if (table.tableFooterView != footer || !CGSizeEqualToSize(footer.bounds.size, size)) {
        // Outside the sheet's rise, or the row slides down over Spotify's rows from the table's top.
        [UIView performWithoutAnimation:^{
            footer.frame = (CGRect){CGPointZero, size};
            table.tableFooterView = footer;
            [table invalidateIntrinsicContentSize];
            [table layoutIfNeeded];
        }];
    }
}

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    // Only the first appearance takes the marker; coming back from a page pushed in the sheet keeps the row.
    if (!objc_getAssociatedObject(self, &kSeenKey)) {
        objc_setAssociatedObject(self, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGAlbumMenuSource *source = CACurrentMediaTime() - sg_markedAt <= 1.5 ? sg_pending : nil;
        sg_pending = nil;
        if (source) {
            objc_setAssociatedObject(self, &kSourceKey, source, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGAlbumQueueInstall((UIViewController *)self);
        }
    }
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGAlbumQueueInstall((UIViewController *)self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    SGAlbumMenuSource *source = objc_getAssociatedObject(self, &kSourceKey);
    if (source.download && !objc_getAssociatedObject(self, &kNativeKey)) offerInHeader(source, YES);
}
%end
%ctor {
    %init;
    SGRequireClasses(@[@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController", kPageClass]);
    if (SGHidden(SGKeyFakePremium)) SGRequireClasses(@[@"SPTPlayerQueueWrapperImpl", @"SPTPlayerTrack"]);
}
