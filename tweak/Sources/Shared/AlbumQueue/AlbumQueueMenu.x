#import "Core/SGCore.h"
#import "Shared/AdBlock/AdBlock.h"
#import "AlbumQueue.h"
#import "Shared/GlassNotice/SGGlassNotice.h"

#import "AlbumPage.h"
#import "Shared/ArtistProfile/SGArtistProfileMenu.h"

static char kURIKey, kRowKey, kNativeKey, kSeenKey;
static NSString *sg_pending;
static CFTimeInterval sg_markedAt;
static NSString *const kPageClass = @"_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView";

static NSString *SGAlbumQueueURIForView(UIView *view) {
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
    for (UIView *v = view; v != page; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:@"CreativeWorkPlatform.Header"]) return uri;
    }
    // A pinned button lives outside the header. Find the original inside the header only.
    __block BOOL matches = NO;
    SGForEachView(page, ^(UIView *header) {
        if (![header.accessibilityIdentifier isEqualToString:@"CreativeWorkPlatform.Header"]) return;
        SGForEachView(header, ^(UIView *v) { if ([v.accessibilityIdentifier isEqualToString:identifier]) matches = YES; });
    });
    return matches ? uri : nil;
}

void SGAlbumQueueMarkSource(UIView *view) {
    SGArtistProfileMarkSource(view);
    if (!SGHidden(SGKeyFakePremium)) return;
    sg_pending = SGAlbumQueueURIForView(view);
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

static BOOL hasNativeQueueRow(UITableView *table) {
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger index = 0; index < [table numberOfRowsInSection:section]; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
            UITableViewCell *cell = [table cellForRowAtIndexPath:path];
            cell = cell ?: [table.dataSource tableView:table cellForRowAtIndexPath:path];
            __block BOOL found = NO;
            SGForEachView(cell, ^(UIView *v) { if (isNativeQueueView(v)) found = YES; });
            if (found) return YES;
        }
    }
    return NO;
}

@interface SGAlbumQueueRow : UIControl
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIViewController *menu;
@end
@implementation SGAlbumQueueRow {
    UILabel *_title;
    UIImageView *_icon;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _title = [UILabel new];
    _title.text = SGL(@"settings.album.queue.add", @"Add to Queue");
    _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _title.adjustsFontForContentSizeCategory = YES;
    _title.textColor = UIColor.whiteColor;
    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"]];
    _icon.tintColor = [UIColor colorWithWhite:1 alpha:0.65];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    for (UIView *v in @[_title, _icon]) { v.userInteractionEnabled = NO; [self addSubview:v]; }
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"settings.album.queue.add", @"Add to Queue");
    self.accessibilityIdentifier = @"spotifyglass.albumQueue";
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(addAlbum) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    _icon.frame = CGRectMake(16, (h - 24) / 2, 24, 24);
    _title.frame = CGRectMake(56, 0, MAX(0, w - 72), h);
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:highlighted ? 0.08 : 0];
}
- (void)addAlbum {
    self.enabled = NO;
    UIViewController *menu = self.menu;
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
    NSString *uri = objc_getAssociatedObject(menu, &kURIKey);
    if (!uri) return;
    UITableView *table = SGTableIn(menu.viewIfLoaded, 6);
    if (table.bounds.size.width <= 0) return;
    NSInteger rows = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) rows += [table numberOfRowsInSection:section];
    // Wait for Spotify's rows, so its own queue row wins whenever it is present. Decided once per menu,
    // because the scan asks the data source for cells it never shows.
    if (!rows) return;
    NSNumber *native = objc_getAssociatedObject(menu, &kNativeKey);
    if (!native) {
        native = @(hasNativeQueueRow(table));
        objc_setAssociatedObject(menu, &kNativeKey, native, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (native.boolValue) return;
    SGAlbumQueueRow *row = objc_getAssociatedObject(menu, &kRowKey);
    if (table.tableFooterView && table.tableFooterView != row && table.tableFooterView.bounds.size.height > 0) return;
    if (!row) {
        row = [[SGAlbumQueueRow alloc] initWithFrame:CGRectZero];
        row.menu = menu;
        objc_setAssociatedObject(menu, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"album queue: row offered for %@", uri);
    }
    row.uri = uri;
    CGFloat height = MAX(56, [UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight + 24);
    CGSize size = CGSizeMake(table.bounds.size.width, height);
    // The table moves its footer to the end of the content, so only the size says whether it changed.
    if (table.tableFooterView != row || !CGSizeEqualToSize(row.bounds.size, size)) {
        // Outside the sheet's rise, or the row slides down over Spotify's rows from the table's top.
        [UIView performWithoutAnimation:^{
            row.frame = (CGRect){CGPointZero, size};
            table.tableFooterView = row;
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
        NSString *uri = CACurrentMediaTime() - sg_markedAt <= 1.5 ? sg_pending : nil;
        sg_pending = nil;
        if (uri) {
            objc_setAssociatedObject(self, &kURIKey, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
            SGAlbumQueueInstall((UIViewController *)self);
        }
    }
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGAlbumQueueInstall((UIViewController *)self);
}
%end
%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;
    %init;
    SGRequireClasses(@[@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController",
                       kPageClass,
                       @"SPTPlayerQueueWrapperImpl", @"SPTPlayerTrack"]);
}
