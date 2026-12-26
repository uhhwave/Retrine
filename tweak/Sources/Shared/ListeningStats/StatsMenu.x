#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/SongMenuHeader.h"
#import "ListeningStats.h"
#import "ListeningStatsStyle.h"

@interface SGSongMenuModel : NSObject
@property(nonatomic, readonly) NSString *uri, *trackTitle, *artist;
+ (instancetype)model:(UIViewController *)sheet;
@end

@interface SGStatsMenuRow : UIButton
@property(nonatomic, weak) UIViewController *statsSheet;
@property(nonatomic, weak) UIView *slot;
@property(nonatomic, strong) UIView *original;
@property(nonatomic) BOOL inHeader;
@property(nonatomic, copy) NSString *uri, *name, *artist;
@property(nonatomic) SGChartKind kind;
@end

@implementation SGStatsMenuRow
- (void)open {
    UIViewController *menu = self.statsSheet;
    if (!SGHidden(SGKeyStatsMenu) || ![self.uri isEqual:[SGSongMenuModel model:menu].uri]) return;
    UIViewController *page = SGStatsOnePage(self.kind, self.uri, self.name, self.artist);
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    __weak UINavigationController *weakNav = nav;
    page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakNav dismissViewControllerAnimated:YES completion:nil]; }]];
    dispatch_block_t show = ^{
        SGPresentDark(nav);
        [SGTopController() presentViewController:nav animated:YES completion:nil];
    };
    if (menu.presentingViewController) [menu dismissViewControllerAnimated:YES completion:show];
    else show();
}
@end

static char rowKey;
static void detach(SGStatsMenuRow *row, UITableView *table) {
    if (!row.slot) return;
    if (row.inHeader && table.tableHeaderView == row.slot) table.tableHeaderView = row.original;
    if (!row.inHeader && table.tableFooterView == row.slot) table.tableFooterView = row.original;
    [row removeFromSuperview];
    row.original = row.slot = nil;
    [table invalidateIntrinsicContentSize];
}

void SGStatsMenuInstall(UIViewController *menu) {
    SGStatsMenuRow *row = objc_getAssociatedObject(menu, &rowKey);
    if (!row && !SGHidden(SGKeyStatsMenu)) return;
    UITableView *table = SGTableIn(menu.viewIfLoaded, 6);
    CGFloat width = table.bounds.size.width;
    if (width <= 0) return;
    SGSongMenuModel *subject = [SGSongMenuModel model:menu];
    NSString *uri = subject.uri;
    BOOL album = SGSpotifyValidURI(uri, @"album"), artist = SGSpotifyValidURI(uri, @"artist");
    if (row && ![row.uri isEqual:uri]) detach(row, table);
    BOOL eligible = SGHidden(SGKeyStatsMenu) && (album || artist || SGSongMenuTrack(uri));
    if (!eligible) { detach(row, table); return; }
    UIView *root = nil;
    UILabel *title = nil;
    UILabel *subtitle = SGSongMenuArtistLabel(menu.viewIfLoaded, &root, &title);
    NSString *name = SGSongMenuText(subject.trackTitle) ?: SGSongMenuText(title.text);
    if (!name.length) { detach(row, table); return; }
    if (!row) {
        row = [SGStatsMenuRow new];
        row.statsSheet = menu;
        row.accessibilityIdentifier = @"spotifyglass.statsMenu";
        row.accessibilityLabel = SGL(@"settings.stats.one", @"Your plays");
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.title = row.accessibilityLabel;
        config.image = [UIImage systemImageNamed:@"chart.bar"];
        config.imagePadding = 14;
        config.contentInsets = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
        config.baseForegroundColor = UIColor.whiteColor;
        row.configuration = config;
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [row addTarget:row action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(menu, &rowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    row.uri = uri;
    row.name = name;
    row.kind = album ? SGChartKindAlbums : artist ? SGChartKindArtists : SGChartKindSongs;
    row.artist = SGSongMenuText(subject.artist) ?: (album ? subtitle.text : [subtitle.text componentsSeparatedByString:@" • "].firstObject);
    // Queue and artist-profile actions already own these sheets' footers.
    row.inHeader = album || artist;
    UIView *slot = row.inHeader ? table.tableHeaderView : table.tableFooterView;
    if (slot != row.slot && [row isDescendantOfView:slot]) return;
    if (slot != row.slot) row.original = slot;
    UIView *original = row.original;
    CGFloat above = original.bounds.size.height;
    CGFloat height = MAX(56, [row sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    CGSize size = CGSizeMake(width, above + height);
    if (slot == row.slot && CGSizeEqualToSize(slot.bounds.size, size)) return;
    UIView *stack = slot && slot == row.slot ? slot : [UIView new];
    row.slot = stack;
    stack.frame = (CGRect){CGPointZero, size};
    row.frame = CGRectMake(0, above, width, height);
    [stack addSubview:row];
    if (row.inHeader) table.tableHeaderView = stack;
    else table.tableFooterView = stack;
    if (original) {
        original.frame = CGRectMake(0, 0, width, above);
        [stack insertSubview:original atIndex:0];
    }
    [table invalidateIntrinsicContentSize];
}

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewDidLayoutSubviews {
    %orig;
    SGStatsMenuInstall((UIViewController *)self);
}
%end
