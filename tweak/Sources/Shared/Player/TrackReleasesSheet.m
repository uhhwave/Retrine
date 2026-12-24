#import "TrackReleasesSheet.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGTrackReleases.h"

static NSString *releaseType(NSUInteger type) {
    switch (type) {
        case 1: return SGL(@"settings.pixie.category.album", @"Album");
        case 2: return SGL(@"settings.pixie.category.single", @"Single");
        case 3: return SGL(@"settings.pixie.category.compilation", @"Compilation");
        case 4: return SGL(@"settings.artist.disc.ep", @"EP");
        default: return nil;
    }
}

@interface SGTrackReleaseCell : UITableViewCell
@end
@implementation SGTrackReleaseCell {
    NSURLSessionDataTask *_art;
    SGTrackRelease *_item;
}
- (void)dealloc {
    [_art cancel];
}
- (void)show:(SGTrackRelease *)item {
    [_art cancel];
    _item = item;
    NSMutableArray *details = [NSMutableArray array];
    if (item.current) [details addObject:SGL(@"menu.releases.current", @"Current release")];
    NSString *type = releaseType(item.type);
    if (type) [details addObject:type];
    if (item.year) [details addObject:item.year];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = item.title;
    content.secondaryText = [details componentsJoinedByString:@" · "];
    content.textProperties.numberOfLines = 0;
    content.textProperties.lineBreakMode = NSLineBreakByWordWrapping;
    content.secondaryTextProperties.numberOfLines = 0;
    content.secondaryTextProperties.lineBreakMode = NSLineBreakByWordWrapping;
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.image = [UIImage systemImageNamed:@"opticaldisc"];
    content.imageProperties.reservedLayoutSize = CGSizeMake(48, 48);
    content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize;
    content.imageProperties.cornerRadius = 6;
    content.imageProperties.tintColor = UIColor.secondaryLabelColor;
    self.contentConfiguration = content;
    self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (!item.cover) return;
    __weak typeof(self) weak = self;
    _art = [NSURLSession.sharedSession dataTaskWithURL:item.cover completionHandler:^(NSData *data, NSURLResponse *reply, NSError *error) {
        UIImage *image = !error && data.length ? [UIImage imageWithData:data] : nil;
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGTrackReleaseCell *cell = weak;
            if (!cell || cell->_item != item) return;
            content.image = image;
            cell.contentConfiguration = content;
        });
    }];
    [_art resume];
}
@end

@implementation SGTrackReleasesSheet {
    NSString *_track;
    NSArray<SGTrackRelease *> *_rows;
    SGTrackReleases *_lookup;
    BOOL _failed, _truncated;
}

- (instancetype)initWithTrack:(NSString *)track {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _track = [track copy];
    self.title = SGL(@"settings.artist.releases.header", @"Releases");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.sectionHeaderHeight = UITableViewAutomaticDimension;
    self.tableView.sectionFooterHeight = UITableViewAutomaticDimension;
    [self.tableView registerClass:SGTrackReleaseCell.class forCellReuseIdentifier:@"release"];
    if (SGRedesignedUI()) self.tableView.backgroundColor = UIColor.clearColor;
    [self search];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _lookup = nil;
}

- (void)search {
    self.navigationItem.rightBarButtonItem = nil;
    _failed = _truncated = NO;
    __weak typeof(self) weak = self;
    _lookup = [[SGTrackReleases alloc] initWithTrack:_track completion:^(NSArray *rows, BOOL failed, BOOL truncated) {
        SGTrackReleasesSheet *live = weak;
        if (!live) return;
        live->_lookup = nil;
        live->_failed = failed;
        live->_truncated = truncated;
        live->_rows = rows;
        if (failed) live.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
            initWithTitle:SGL(@"settings.lyrics.retry", @"Retry") style:UIBarButtonItemStylePlain target:live action:@selector(search)];
        [live.tableView reloadData];
    }];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _rows.count;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (_lookup) return SGL(@"liked.search.loading", @"Searching…");
    if (_failed) return SGL(@"menu.releases.failed", @"Couldn’t finish checking releases.");
    if (!_rows.count) return SGL(@"menu.releases.empty", @"No matching releases found.");
    if (_rows.count == 1 && _rows.firstObject.current) {
        if (_truncated) return SGL(@"menu.releases.partial", @"No other matches found. Only part of the catalog was checked.");
        return SGL(@"menu.releases.only", @"No other releases found.");
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return SGL(@"menu.releases.scope", @"Checks part of Spotify’s catalog, including singles by the track’s artists. If a recording code is missing, matches are based on title and artist.");
}

- (UIView *)sectionNote:(NSString *)text style:(UIFontTextStyle)style {
    if (!text.length) return nil;
    UITableViewHeaderFooterView *note = [[UITableViewHeaderFooterView alloc] initWithReuseIdentifier:nil];
    note.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:self.tableView.traitCollection];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.secondaryLabelColor;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [note.contentView addSubview:label];
    UILayoutGuide *margins = note.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [label.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [label.topAnchor constraintEqualToAnchor:note.contentView.topAnchor constant:8],
        [label.bottomAnchor constraintEqualToAnchor:note.contentView.bottomAnchor constant:-8],
    ]];
    return note;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    return [self sectionNote:[self tableView:table titleForHeaderInSection:section] style:UIFontTextStyleHeadline];
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return [self sectionNote:[self tableView:table titleForFooterInSection:section] style:UIFontTextStyleFootnote];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGTrackReleaseCell *cell = [table dequeueReusableCellWithIdentifier:@"release" forIndexPath:path];
    [cell show:_rows[path.row]];
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSURL *album = [NSURL URLWithString:_rows[path.row].uri];
    [self dismissViewControllerAnimated:YES completion:^{ SGOpenSpotifyURI(album); }];
}
@end

void SGShowTrackReleases(NSString *track, UIViewController *menu) {
    UIViewController *host = menu.presentingViewController;
    dispatch_block_t show = ^{
        SGTrackReleasesSheet *sheet = [[SGTrackReleasesSheet alloc] initWithTrack:track];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        nav.sheetPresentationController.prefersGrabberVisible = YES;
        nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
        SGPresentDark(nav);
        [host ?: SGTopController() presentViewController:nav animated:YES completion:nil];
    };
    if (host) [menu dismissViewControllerAnimated:YES completion:show];
    else dispatch_async(dispatch_get_main_queue(), ^{
        if (![SGTopController().transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            if (!context.isCancelled) show();
        }]) show();
    });
}
