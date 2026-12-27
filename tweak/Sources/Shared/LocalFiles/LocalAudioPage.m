// The Local files page under Playback & local files: Import audio files, which opens Files and copies what is picked
// into Documents (LocalAudioImport.h), and the Imported files page listing those copies, a swipe deleting one
// after asking.
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "LocalAudioImport.h"
#import "LocalMusicPages.h"
#import "LocalMusicStore.h"

@interface SGAudioListing : NSObject
@property (nonatomic, copy) void (^publish)(NSArray<NSString *> *);
@property (nonatomic, readonly) BOOL visible;
- (void)appear;
- (void)disappear;
- (void)invalidate;
@end

@implementation SGAudioListing {
    NSUInteger _generation;
}

- (void)refresh {
    NSUInteger generation = ++_generation;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSArray *names = SGLocalAudioScanImportedNames(SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGAudioListing *listing = weakSelf;
            if (names && listing && generation == listing->_generation) listing.publish(names);
        });
    });
}

- (void)appear {
    _visible = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(refresh) name:SGLocalMusicFilesDidChangeNotification object:nil];
    [self refresh];
}

- (void)invalidate { _generation++; }

- (void)disappear {
    _visible = NO;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self invalidate];
}
@end

#pragma mark - the Imported files page

@interface SGImportedAudioPage : SGPage
@end

@implementation SGImportedAudioPage {
    SGAudioListing *_listing;
    NSArray<NSString *> *_names;
    UIView *_footer;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.localfiles.imported.title", @"Imported files");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _footer = SGNote(SGL(@"settings.localfiles.imported.footer", @"Only files imported here are listed. Swipe left on a file to delete it."));
    self.tableView.tableFooterView = _footer;
    _listing = [SGAudioListing new];
    __weak typeof(self) weakSelf = self;
    _listing.publish = ^(NSArray *names) {
        SGImportedAudioPage *page = weakSelf;
        if (!page) return;
        page->_names = names;
        [page.tableView reloadData];
    };
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    SGFitNote(self.tableView, _footer, 16, 24);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_listing appear];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_listing disappear];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _names ? MAX((NSInteger)_names.count, 1) : 0;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"audio");
    if (!_names.count) SGFillCell(cell, SGL(@"settings.localfiles.imported.empty", @"No imported files"), nil, SGGrey(), nil);
    else SGFillCell(cell, _names[(NSUInteger)path.row], nil, nil, @"music.note");
    return cell;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if ((NSUInteger)path.row >= _names.count) return nil;
    NSString *name = _names[(NSUInteger)path.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:SGL(@"common.delete", @"Delete")
        handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
            SGImportedAudioPage *page = weakSelf;
            if (!page) { done(NO); return; }
            [page confirmDelete:name done:done];
        }];
    delete.image = [UIImage systemImageNamed:@"trash"];
    UISwipeActionsConfiguration *configuration = [UISwipeActionsConfiguration configurationWithActions:@[delete]];
    configuration.performsFirstActionWithFullSwipe = NO;   // a full swipe must not skip the question
    return configuration;
}

- (void)confirmDelete:(NSString *)name done:(void (^)(BOOL))done {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.localfiles.delete.title", @"Delete this file?")
        message:[NSString stringWithFormat:SGL(@"settings.localfiles.delete.message", @"%@ is deleted from this iPhone and leaves Spotify's Local Files."), name]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) { done(NO); }]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGImportedAudioPage *page = weakSelf;
        if (!page || !page->_listing.visible) { done(NO); return; }
        [page->_listing invalidate];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL deleted = SGLocalAudioDelete(name, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults);
            dispatch_async(dispatch_get_main_queue(), ^{
                done(deleted);
                [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
                SGImportedAudioPage *current = weakSelf;
                if (!deleted && current && current->_listing.visible)
                    SGPresentInformation(current, SGL(@"settings.localfiles.delete.failed", @"Could not delete the file"), name);
            });
        });
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - the picker

// One answer for the whole pick: the count imported, and the names that could not be.
NSString *SGLocalAudioImportTitle(NSUInteger imported) {
    return imported == 1 ? SGL(@"settings.localfiles.import.done.one", @"Imported 1 file")
        : imported ? [NSString stringWithFormat:SGL(@"settings.localfiles.import.done.many", @"Imported %lu files"), (unsigned long)imported]
        : SGL(@"settings.localfiles.import.failed.title", @"Could not import");
}

NSString *SGLocalAudioImportMessage(NSArray<NSString *> *failed) {
    return failed.count
        ? [NSString stringWithFormat:SGL(@"settings.localfiles.import.failed.message", @"These files could not be copied:\n%@"), [failed componentsJoinedByString:@"\n"]] : nil;
}

@interface SGAudioPicker : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *presenter;   // the page that opened Files
@end

@implementation SGAudioPicker

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    __weak UIViewController *presenter = self.presenter;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<NSString *> *failed = nil;
        NSUInteger imported = SGLocalAudioImport(urls, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults, &failed).count;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
            UIViewController *page = presenter;
            if (page.viewIfLoaded.window) SGPresentInformation(page, SGLocalAudioImportTitle(imported), SGLocalAudioImportMessage(failed));
        });
    });
}

@end

void SGLocalAudioPresentPicker(UIViewController *top) {
    static SGAudioPicker *delegate;
    if (!delegate) delegate = [SGAudioPicker new];
    delegate.presenter = top;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = delegate;
    SGPresentDark(picker);
    [top presentViewController:picker animated:YES completion:nil];
}

@interface SGLocalAudioSettingsPage : SGModPage
@property (nonatomic, copy) NSString *importCount;
@end

@implementation SGLocalAudioSettingsPage {
    SGAudioListing *_listing;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _listing = [SGAudioListing new];
    __weak typeof(self) weakSelf = self;
    _listing.publish = ^(NSArray *names) {
        SGLocalAudioSettingsPage *page = weakSelf;
        page.importCount = names.count ? @(names.count).stringValue : SGL(@"settings.localfiles.imported.value.none", @"None");
        [page tick];
    };
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_listing appear];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_listing disappear];
}
@end

UIViewController *SGLocalFilesSettingsPage(void) {
    SGModRow *import = SGWithSymbol(SGActionRow(SGL(@"settings.localfiles.import.title", @"Import audio files"),
        SGL(@"settings.localfiles.import.subtitle", @"Copied from Files, never moved"), ^{ SGLocalAudioPresentPicker(SGTopController()); }), @"square.and.arrow.down");
    SGModRow *imported = SGWithSymbol(SGPageRow(SGL(@"settings.localfiles.imported.title", @"Imported files"), ^UIViewController *{ return [SGImportedAudioPage new]; }), @"music.note.list");
    __block __weak SGLocalAudioSettingsPage *weakPage;
    imported.value = ^NSString *{ return weakPage.importCount; };
    SGLocalAudioSettingsPage *page = [[SGLocalAudioSettingsPage alloc] initWithTitle:SGL(@"settings.localfiles.title", @"Local files") intro:nil sections:@[
        SGNotedSection(nil, @[import], SGL(@"settings.localfiles.import.footer", @"Imported files show in Spotify's Local Files once its setting for showing audio files from this device is on, in Spotify's settings. A file with a name already in use gets a number after it.")),
        SGSection(nil, @[imported, SGWithSymbol(SGPageRow(SGL(@"settings.localmusic.library", @"Local Library"),
            ^UIViewController *{ return SGLocalMusicLibraryPage(); }), @"square.stack")]),
    ] footer:nil];
    weakPage = page;
    return page;
}
