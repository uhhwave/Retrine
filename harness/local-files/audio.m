// Checks LocalAudioImport.m as the tweak compiles it: a taken name gets a number and is never overwritten,
// a copy leaves the original, only what Retrine imported is listed, and a delete touches only a listed file.
// Runs in a folder and a defaults suite of its own under the home it is given.
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalAudioOpen.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdatomic.h>
#include <dlfcn.h>
#include <sys/stat.h>

static atomic_bool refuseNextStat;
int fstatat(int fd, const char *path, struct stat *info, int flags) {
    if ((!strcmp(path, "song 2.mp3") || !strcmp(path, "song.mp3")) && atomic_exchange(&refuseNextStat, false)) {
        errno = EIO;
        return -1;
    }
    int (*realStat)(int, const char *, struct stat *, int) = dlsym(RTLD_NEXT, "fstatat");
    HARNESS_CHECK(realStat);
    return realStat(fd, path, info, flags);
}

static NSFileManager *files;

static NSURL *pageFolder;
static NSUserDefaults *pageStore;
static atomic_uint scans;
static BOOL holdNext;
static dispatch_block_t held;

static NSURL *workerFolder(void) {
    HARNESS_CHECK(!NSThread.isMainThread);
    return pageFolder;
}
static NSArray *scan(NSURL *folder, NSUserDefaults *store) {
    HARNESS_CHECK(!NSThread.isMainThread);
    scans++;
    return SGLocalAudioScanImportedNames(folder, pageStore);
}
static BOOL deleteName(NSString *name, NSURL *folder, NSUserDefaults *store) {
    HARNESS_CHECK(!NSThread.isMainThread);
    return SGLocalAudioDelete(name, folder, pageStore);
}
static NSArray *importFiles(NSArray *urls, NSURL *folder, NSUserDefaults *store, NSArray **failed) {
    HARNESS_CHECK(!NSThread.isMainThread);
    return SGLocalAudioImport(urls, folder, pageStore, failed);
}
static void schedule(dispatch_queue_t queue, dispatch_block_t block) {
    if (queue != dispatch_get_main_queue()) { dispatch_async(queue, block); return; }
    dispatch_async(queue, ^{
        if (holdNext) { held = block; holdNext = NO; }
        else block();
    });
}

#define dispatch_async schedule
#define SGLocalAudioFolder workerFolder
#define SGLocalAudioScanImportedNames scan
#define SGLocalAudioImport importFiles
#define SGLocalAudioDelete deleteName
#import "Shared/LocalFiles/LocalAudioPage.m"
#undef SGLocalAudioDelete
#undef SGLocalAudioImport
#undef SGLocalAudioScanImportedNames
#undef SGLocalAudioFolder
#undef dispatch_async

static NSString *rendered, *failureMessage;
static NSUInteger ticks;
NSNotificationName const SGLocalMusicFilesDidChangeNotification = @"imports-changed";
@implementation SGPage
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    HARNESS_CHECK([controller isKindOfClass:UIAlertController.class]);
}
@end
@implementation SGModSection @end
@implementation SGModRow @end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) _sections = sections;
    return self;
}
- (void)tick { HARNESS_CHECK(NSThread.isMainThread); ticks++; }
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections {}
- (void)refreshVisibility {}
- (void)revealRowTitled:(NSString *)title {}
- (void)revealRowTitled:(NSString *)title identifier:(NSString *)identifier {}
- (void)leadWithPreview:(UIView *)preview below:(NSArray<UIView *> *)below {}
- (BOOL)previewStays { return NO; }
- (void)ringInPreview:(UIView *(^)(void))part {}
- (CGFloat)layOutHeaderForWidth:(CGFloat)width { return 0; }
@end
SGModRow *SGActionRow(NSString *title, NSString *subtitle, dispatch_block_t action) { return [SGModRow new]; }
SGModRow *SGPageRow(NSString *title, UIViewController *(^page)(void)) {
    SGModRow *row = [SGModRow new]; row.page = page; return row;
}
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) { return row; }
SGModSection *SGSection(NSString *title, NSArray *rows) {
    SGModSection *section = [SGModSection new]; section.rows = rows; return section;
}
SGModSection *SGNotedSection(NSString *title, NSArray *rows, NSString *footer) { return SGSection(title, rows); }
UIViewController *SGLocalMusicLibraryPage(void) { return nil; }
UIViewController *SGTopController(void) { return nil; }
void SGPresentDark(UIViewController *page) {}
void SGPresentAfterMenu(UIViewController *page) {}
BOOL SGOpenSpotifyURI(NSURL *uri) { return NO; }
NSString *SGL(NSString *key, NSString *english) { return [english isEqual:@"None"] ? @"없음" : english; }
UIView *SGNote(NSString *text) { return nil; }
void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom) {}
void SGInsetForBars(UITableView *table) {}
UIColor *SGGrey(void) { return nil; }
UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) { return [UITableViewCell new]; }
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbol) {
    HARNESS_CHECK(NSThread.isMainThread);
    rendered = title;
}
void SGPresentInformation(UIViewController *page, NSString *title, NSString *message) {
    HARNESS_CHECK(NSThread.isMainThread);
    failureMessage = message;
}

static void put(NSURL *url, NSString *text) {
    HARNESS_CHECK([text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
}

static NSString *text(NSURL *url) {
    return [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil];
}

static NSURL *makeDirectory(NSURL *parent, NSString *name) {
    NSURL *url = [parent URLByAppendingPathComponent:name isDirectory:YES];
    HARNESS_CHECK([files createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil]);
    return url;
}

#define EXPECT_EQ(actual, expected) do { id a = (actual), e = (expected); \
    if (!(a == e || [a isEqual:e])) HARNESS_FAIL(@"%s = %@, expected %@", #actual, a, e); } while (0)

static NSString *rowTitle(SGImportedAudioPage *page, NSIndexPath *path) {
    rendered = nil;
    [page tableView:page.tableView cellForRowAtIndexPath:path];
    return rendered;
}

static dispatch_block_t swipe(SGImportedAudioPage *page, NSIndexPath *path, BOOL expected, NSUInteger *answers) {
    UIContextualAction *action = [page tableView:page.tableView trailingSwipeActionsConfigurationForRowAtIndexPath:path].actions.firstObject;
    HARNESS_CHECK(action);
    __block void (^confirm)(UIAlertAction *);
    Method factory = class_getClassMethod(UIAlertAction.class, @selector(actionWithTitle:style:handler:));
    IMP original = method_getImplementation(factory);
    IMP intercept = imp_implementationWithBlock(^id(id cls, NSString *title, UIAlertActionStyle style, void (^handler)(UIAlertAction *)) {
        if (style == UIAlertActionStyleDestructive) confirm = handler;
        return ((id (*)(id, SEL, NSString *, UIAlertActionStyle, id))original)(cls, method_getName(factory), title, style, handler);
    });
    method_setImplementation(factory, intercept);
    action.handler(action, page.view, ^(BOOL done) {
        HARNESS_CHECK(NSThread.isMainThread && done == expected);
        (*answers)++;
    });
    method_setImplementation(factory, original);
    imp_removeBlock(intercept);
    HARNESS_CHECK(confirm);
    return ^{ confirm(nil); };
}

static void pageChecks(NSURL *root, NSURL *picked, NSUserDefaults *store) {
    pageStore = store;
    pageFolder = makeDirectory(root, @"page");
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    SGModPage *settings = (id)SGLocalFilesSettingsPage();
    SGModRow *row = settings.sections[1].rows.firstObject;
    [settings loadViewIfNeeded];
    NSURL *offline = [root URLByAppendingPathComponent:@"page-offline"];
    HARNESS_CHECK([files moveItemAtURL:pageFolder toURL:offline error:nil]);
    holdNext = YES;
    [settings viewDidAppear:NO];
    HARNESS_AWAIT(held != nil);
    held(); held = nil;
    HARNESS_CHECK(!row.value());
    HARNESS_CHECK([files moveItemAtURL:offline toURL:pageFolder error:nil]);
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    HARNESS_CHECK(!row.value());
    SGAudioPicker *picker = [SGAudioPicker new];
    UIDocumentPickerViewController *sender = (id)[NSObject new];
    NSURL *a = [picked URLByAppendingPathComponent:@"song.mp3"], *b = [picked URLByAppendingPathComponent:@"fresh.m4a"];
    [picker documentPicker:sender didPickDocumentsAtURLs:@[a, b]];
    HARNESS_AWAIT([row.value() isEqual:@"2"]);
    held(); held = nil;
    unsigned before = scans;
    for (int i = 0; i < 20; i++) EXPECT_EQ(row.value(), @"2");
    HARNESS_CHECK(scans == before);
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    [settings viewDidDisappear:NO];
    NSUInteger visibleTicks = ticks;
    held(); held = nil;
    HARNESS_CHECK(ticks == visibleTicks);

    SGImportedAudioPage *page = (id)row.page();
    [page loadViewIfNeeded];
    [page viewDidAppear:NO];
    HARNESS_CHECK(![page tableView:page.tableView numberOfRowsInSection:0]);
    HARNESS_AWAIT([page tableView:page.tableView numberOfRowsInSection:0] == 2);
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    before = scans;
    for (int i = 0; i < 10; i++) EXPECT_EQ(rowTitle(page, first), @"song.mp3");
    HARNESS_CHECK(scans == before);
    static NSUInteger answers;
    dispatch_block_t confirm = swipe(page, [NSIndexPath indexPathForRow:1 inSection:0], YES, &answers);
    HARNESS_CHECK(SGLocalAudioDelete(@"song.mp3", pageFolder, store));
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT([rowTitle(page, first) isEqual:@"fresh.m4a"]);
    confirm();
    HARNESS_AWAIT(answers && [rowTitle(page, first) isEqual:@"No imported files"]);
    HARNESS_CHECK(answers == 1 && ![files fileExistsAtPath:[pageFolder URLByAppendingPathComponent:@"fresh.m4a"].path]);
    [picker documentPicker:sender didPickDocumentsAtURLs:@[a]];
    HARNESS_AWAIT([rowTitle(page, first) isEqual:@"song.mp3"]);
    refuseNextStat = YES;
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    held(); held = nil;
    HARNESS_CHECK(!refuseNextStat);
    EXPECT_EQ(rowTitle(page, first), @"song.mp3");
    [picker documentPicker:sender didPickDocumentsAtURLs:@[b]];
    HARNESS_AWAIT([page tableView:page.tableView numberOfRowsInSection:0] == 2);
    EXPECT_EQ(rowTitle(page, first), @"song.mp3");
    HARNESS_CHECK(SGLocalAudioDelete(@"fresh.m4a", pageFolder, store));
    puts("audio pages: failed open stays unknown; EIO preserves the verified row and the next scan recovers");
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    NSURL *replacement = [pageFolder URLByAppendingPathComponent:@"song.mp3"];
    put(replacement, @"Someone else's file");
    swipe(page, first, NO, &answers)();
    HARNESS_AWAIT(answers == 2 && [rowTitle(page, first) isEqual:@"No imported files"]);
    held(); held = nil;
    EXPECT_EQ(rowTitle(page, first), @"No imported files");
    EXPECT_EQ(failureMessage, @"song.mp3");
    EXPECT_EQ(text(replacement), @"Someone else's file");
    [page viewDidDisappear:NO];
    [settings viewDidAppear:NO];
    HARNESS_AWAIT([row.value() isEqual:@"없음"]);
    [settings viewDidDisappear:NO];
    HARNESS_CHECK(answers == 2);
    puts("audio pages: worker-only scan/import/delete, snapshot rendering, stale and hidden completions, swipe identity and failure passed");
}

static void externalChecks(NSURL *documents, NSURL *picked, NSUserDefaults *store) {
    NSURL *inbox = makeDirectory(documents, @"Inbox");
    NSURL *audio = [inbox URLByAppendingPathComponent:@"share.MP3"];
    NSURL *other = [picked URLByAppendingPathComponent:@"share.MP3"];
    NSURL *note = [inbox URLByAppendingPathComponent:@"note.txt"];
    NSURL *link = [inbox URLByAppendingPathComponent:@"escape.flac"];
    put(audio, @"INBOX");
    put(other, @"ORIGINAL");
    put(note, @"NOTE");
    HARNESS_CHECK([files createSymbolicLinkAtURL:link withDestinationURL:other error:nil]);
    HARNESS_CHECK(SGLocalAudioCanOpenURL(audio));
    HARNESS_CHECK(SGLocalAudioCanOpenURL([inbox URLByAppendingPathComponent:@"compressed.aifc"]));
    HARNESS_CHECK(SGLocalAudioCanOpenURL([inbox URLByAppendingPathComponent:@"sequence.mid"]));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL(note));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL([inbox URLByAppendingPathComponent:@"cover.jpg"]));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL([inbox URLByAppendingPathComponent:@"score.pdf"]));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL([NSURL URLWithString:@"https://example.org/song.wav"]));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL([NSURL URLWithString:@"file:///"]));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL([NSURL URLWithString:@"file:///dir/../song.wav"]));
    HARNESS_CHECK(!SGLocalAudioCanOpenURL(makeDirectory(inbox, @"folder.m4a")));
    HARNESS_CHECK(SGLocalAudioIsInboxURL(audio, documents));
    HARNESS_CHECK(!SGLocalAudioIsInboxURL(other, documents));
    HARNESS_CHECK(!SGLocalAudioIsInboxURL(inbox, documents));
    HARNESS_CHECK(!SGLocalAudioIsInboxURL(link, documents));

    NSArray *failed;
    HARNESS_CHECK(chmod(documents.fileSystemRepresentation, 0555) == 0);
    NSArray *names = SGLocalAudioImportExternalURLs(@[audio], documents, store, &failed);
    HARNESS_CHECK(chmod(documents.fileSystemRepresentation, 0755) == 0);
    EXPECT_EQ(names, @[]);
    EXPECT_EQ(failed, @[@"share.MP3"]);
    EXPECT_EQ(text(audio), @"INBOX");

    names = SGLocalAudioImportExternalURLs(@[other, audio, note], documents, store, &failed);
    EXPECT_EQ(names, (@[@"share.MP3", @"share 2.MP3"]));
    EXPECT_EQ(failed, @[]);
    EXPECT_EQ(text([documents URLByAppendingPathComponent:@"share 2.MP3"]), @"INBOX");
    HARNESS_CHECK(![files fileExistsAtPath:audio.path]);
    EXPECT_EQ(text(other), @"ORIGINAL");
    EXPECT_EQ(text(note), @"NOTE");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        files = NSFileManager.defaultManager;
        NSURL *root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        [files removeItemAtURL:root error:nil];
        NSURL *documents = makeDirectory(root, @"Documents");
        NSURL *picked = makeDirectory(root, @"picked");
        NSURL *other = makeDirectory(root, @"other");
        NSString *suite = @"retrine.local-audio-check";
        [NSUserDefaults.standardUserDefaults removePersistentDomainForName:suite];
        NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:suite];

        // Name numbering.
        EXPECT_EQ(SGLocalAudioNumberedName(@"a.mp3", 1), @"a.mp3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"a.mp3", 2), @"a 2.mp3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"a.mp3", 10), @"a 10.mp3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"a", 3), @"a 3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"x.tar.gz", 2), @"x.tar 2.gz");

        // A file the user put there is never overwritten: the import takes the next number.
        put([documents URLByAppendingPathComponent:@"song.mp3"], @"USER");
        put([documents URLByAppendingPathComponent:@"keep.mp3"], @"USER KEEP");
        put([picked URLByAppendingPathComponent:@"song.mp3"], @"NEW ONE");
        put([picked URLByAppendingPathComponent:@"fresh.m4a"], @"FRESH");
        NSArray<NSString *> *failed = nil;
        NSArray<NSString *> *imported = SGLocalAudioImport(@[[picked URLByAppendingPathComponent:@"song.mp3"]], documents, store, &failed);
        EXPECT_EQ(imported, (@[@"song 2.mp3"]));
        EXPECT_EQ(failed, @[]);
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song.mp3"]), @"USER");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 2.mp3"]), @"NEW ONE");
        // Copy, never move.
        EXPECT_EQ(text([picked URLByAppendingPathComponent:@"song.mp3"]), @"NEW ONE");

        // The same file again, and two of one name in one pick, each get the next free number.
        put([other URLByAppendingPathComponent:@"song.mp3"], @"OTHER");
        imported = SGLocalAudioImport(@[[picked URLByAppendingPathComponent:@"song.mp3"], [other URLByAppendingPathComponent:@"song.mp3"],
                                        [picked URLByAppendingPathComponent:@"fresh.m4a"]], documents, store, &failed);
        EXPECT_EQ(imported, (@[@"song 3.mp3", @"song 4.mp3", @"fresh.m4a"]));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 3.mp3"]), @"NEW ONE");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 4.mp3"]), @"OTHER");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song.mp3"]), @"USER");

        // A file that cannot be copied is named, and the rest of the pick still comes in.
        imported = SGLocalAudioImport(@[[picked URLByAppendingPathComponent:@"missing.mp3"], [other URLByAppendingPathComponent:@"song.mp3"]],
                                      documents, store, &failed);
        EXPECT_EQ(failed, (@[@"missing.mp3"]));
        EXPECT_EQ(imported, (@[@"song 5.mp3"]));
        HARNESS_CHECK(![files fileExistsAtPath:[documents URLByAppendingPathComponent:@"missing.mp3"].path]);

        // Only what was imported is listed, never the user's own files.
        NSArray<NSString *> *expected = @[@"song 2.mp3", @"song 3.mp3", @"song 4.mp3", @"fresh.m4a", @"song 5.mp3"];
        NSArray *registry = [store arrayForKey:SGKeyLocalAudioImported];
        NSURL *moved = [root URLByAppendingPathComponent:@"offline"];
        HARNESS_CHECK([files moveItemAtURL:documents toURL:moved error:nil]);
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), @[]);
        EXPECT_EQ([store arrayForKey:SGKeyLocalAudioImported], registry);
        HARNESS_CHECK([files moveItemAtURL:moved toURL:documents error:nil]);
        for (NSString *field in @[@"device", @"size"]) {
            NSMutableDictionary *invalid = [registry.firstObject mutableCopy];
            invalid[field] = @[];
            [store setObject:[[store arrayForKey:SGKeyLocalAudioImported] arrayByAddingObject:invalid] forKey:SGKeyLocalAudioImported];
        }
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);

        // A file the user removed leaves the list, in the defaults too.
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"song 3.mp3"] error:nil]);
        expected = @[@"song 2.mp3", @"song 4.mp3", @"fresh.m4a", @"song 5.mp3"];
        refuseNextStat = YES;
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[@"song 4.mp3", @"fresh.m4a", @"song 5.mp3"]));
        EXPECT_EQ([[store arrayForKey:SGKeyLocalAudioImported] valueForKey:@"name"], expected);
        refuseNextStat = YES;
        HARNESS_CHECK(!SGLocalAudioDelete(@"song 2.mp3", documents, store));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 2.mp3"]), @"NEW ONE");
        EXPECT_EQ([[store arrayForKey:SGKeyLocalAudioImported] valueForKey:@"name"], expected);
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);
        // A folder or a link under a listed name is not the imported file.
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"song 5.mp3"] error:nil]);
        makeDirectory(documents, @"song 5.mp3");
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"fresh.m4a"] error:nil]);
        HARNESS_CHECK([files createSymbolicLinkAtURL:[documents URLByAppendingPathComponent:@"fresh.m4a"] withDestinationURL:[documents URLByAppendingPathComponent:@"keep.mp3"] error:nil]);
        expected = @[@"song 2.mp3", @"song 4.mp3"];
        NSURL *album = makeDirectory(documents, @"Live");
        put([album URLByAppendingPathComponent:@"song.M4A"], @"DIRECT");
        put([album URLByAppendingPathComponent:@"notes.txt"], @"notes");
        put([album URLByAppendingPathComponent:@".skip.wav"], @"hidden");
        put([makeDirectory(documents, @".hidden") URLByAppendingPathComponent:@"song.mp3"], @"hidden");
        put([makeDirectory(documents, @"Retrine") URLByAppendingPathComponent:@"effect.wav"], @"effect");
        HARNESS_CHECK([files createSymbolicLinkAtURL:[documents URLByAppendingPathComponent:@"alias"] withDestinationURL:album error:nil]);
        NSSet *libraryNames = [NSSet setWithArray:@[@"song.mp3", @"keep.mp3", @"song 2.mp3", @"song 4.mp3", @"Live/song.M4A"]];
        EXPECT_EQ([NSSet setWithArray:SGLocalMusicFileNames(documents)], libraryNames);
        NSURL *parentAlias = [root URLByAppendingPathComponent:@"container-alias"];
        HARNESS_CHECK([files createSymbolicLinkAtURL:parentAlias withDestinationURL:root error:nil]);
        NSURL *aliasDocuments = [parentAlias URLByAppendingPathComponent:@"Documents" isDirectory:YES];
        HARNESS_CHECK([aliasDocuments.absoluteString hasSuffix:@"/container-alias/Documents/"]);
        EXPECT_EQ([NSSet setWithArray:SGLocalMusicFileNames(aliasDocuments)], libraryNames);
        HARNESS_CHECK(!SGLocalAudioDelete(@"Live/song.M4A", documents, store));
        EXPECT_EQ(text([album URLByAppendingPathComponent:@"song.M4A"]), @"DIRECT");
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);

        // Delete: only a listed file, and the user's own files stay.
        HARNESS_CHECK(!SGLocalAudioDelete(@"song.mp3", documents, store));
        HARNESS_CHECK(!SGLocalAudioDelete(@"keep.mp3", documents, store));
        HARNESS_CHECK(!SGLocalAudioDelete(@"../picked/song.mp3", documents, store));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song.mp3"]), @"USER");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"keep.mp3"]), @"USER KEEP");
        EXPECT_EQ(text([picked URLByAppendingPathComponent:@"song.mp3"]), @"NEW ONE");
        HARNESS_CHECK(SGLocalAudioDelete(@"song 2.mp3", documents, store));
        HARNESS_CHECK(![files fileExistsAtPath:[documents URLByAppendingPathComponent:@"song 2.mp3"].path]);
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[@"song 4.mp3"]));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 4.mp3"]), @"OTHER");
        // Deleting it twice finds it unlisted.
        HARNESS_CHECK(!SGLocalAudioDelete(@"song 2.mp3", documents, store));

        // A file already gone: nothing to delete, and the entry goes.
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"song 4.mp3"] error:nil]);
        HARNESS_CHECK(SGLocalAudioDelete(@"song 4.mp3", documents, store));
        EXPECT_EQ([store arrayForKey:SGKeyLocalAudioImported] ?: @[], (@[]));

        // The name taken by another thing after the import. Each import is listed, then the file at its name is
        // swapped; the swapped thing must never be listed, deleted or changed.
        NSURL *swapSource = [picked URLByAppendingPathComponent:@"swap.mp3"];
        put(swapSource, @"IMPORTED");
        for (NSString *kind in @[@"regular file", @"regular file during the confirmation", @"folder with contents", @"folder during the confirmation", @"link"]) {
            BOOL during = [kind containsString:@"during"];
            NSString *name = SGLocalAudioNumberedName(@"swap.mp3", 1);
            [files removeItemAtURL:[documents URLByAppendingPathComponent:name] error:nil];
            imported = SGLocalAudioImport(@[swapSource], documents, store, &failed);
            EXPECT_EQ(imported, (@[name]));
            if (during) EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[name]));   // listed, the page is showing it
            NSURL *url = [documents URLByAppendingPathComponent:name];
            HARNESS_CHECK([files removeItemAtURL:url error:nil]);
            if ([kind hasPrefix:@"regular"]) {
                put(url, @"USER REPLACEMENT");
            } else if ([kind hasPrefix:@"folder"]) {
                makeDirectory(documents, name);
                put([url URLByAppendingPathComponent:@"inside.mp3"], @"INSIDE");
            } else {
                HARNESS_CHECK([files createSymbolicLinkAtURL:url withDestinationURL:[documents URLByAppendingPathComponent:@"keep.mp3"] error:nil]);
            }
            if (!during) EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[]));
            HARNESS_CHECK(!SGLocalAudioDelete(name, documents, store));
            EXPECT_EQ([store arrayForKey:SGKeyLocalAudioImported] ?: @[], (@[]));
            if ([kind hasPrefix:@"regular"]) EXPECT_EQ(text(url), @"USER REPLACEMENT");
            if ([kind hasPrefix:@"folder"]) EXPECT_EQ(text([url URLByAppendingPathComponent:@"inside.mp3"]), @"INSIDE");
            if ([kind isEqualToString:@"link"]) HARNESS_CHECK([files destinationOfSymbolicLinkAtPath:url.path error:nil] != nil);
            EXPECT_EQ(text([documents URLByAppendingPathComponent:@"keep.mp3"]), @"USER KEEP");
            [files removeItemAtURL:url error:nil];
        }
        // The import itself, unchanged, still deletes.
        imported = SGLocalAudioImport(@[swapSource], documents, store, &failed);
        HARNESS_CHECK(SGLocalAudioDelete(imported.firstObject, documents, store));
        HARNESS_CHECK(![files fileExistsAtPath:[documents URLByAppendingPathComponent:imported.firstObject].path]);

        pageChecks(root, picked, store);
        externalChecks(documents, picked, store);
        [store removePersistentDomainForName:suite];
        [files removeItemAtURL:root error:nil];
        printf("local audio import: ok\n");
    }
    return 0;
}
