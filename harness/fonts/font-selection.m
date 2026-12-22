// The actual picker/import and font-page selection, with a controlled pause at the worker copy.
#import <CoreText/CoreText.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Fonts/FontLibrary.h"
#import "font-library-source.h"
#import "../harness-fail.h"

static NSURL *fixture;
static IMP originalCopy, blockedCopy;
static Method copyMethod;
typedef NS_ENUM(NSUInteger, FontCheck) {
    PickNewYork, RemovePreference, RestorePreference, SwitchFamily, SwitchLibrary,
    KeepPreference, KeepUnsetPreference, DeleteDisplayedImport, FailReplacement, RestartUnsetPreference,
    ImportRegular, FailUpgrade, Upgrade, PinRegular, ReimportRegular, UpgradeActive, FontCheckCount
};
static FontCheck scenario;
static UITableViewController *page;
static NSUInteger moves;
static NSURL *activeRegular;

static NSURL *installedFolder(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"Retrine/Font"];
}

static void checkMono(BOOL bold) {
    NSArray *available = CFBridgingRelease(CTFontManagerCopyAvailablePostScriptNames());
    HARNESS_CHECK([available containsObject:@"SpaceMono-Regular"]);
    HARNESS_CHECK([available containsObject:@"SpaceMono-Bold"] == bold);
    HARNESS_CHECK([[[UIFont fontWithName:@"SpaceMono-Regular" size:17] fontName] isEqual:@"SpaceMono-Regular"]);
    if (bold) HARNESS_CHECK([[[UIFont fontWithName:@"SpaceMono-Bold" size:17] fontName] isEqual:@"SpaceMono-Bold"]);
    if (activeRegular) {
        CFErrorRef error = NULL;
        HARNESS_CHECK(!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)activeRegular, kCTFontManagerScopeProcess, &error));
        NSError *failure = CFBridgingRelease(error);
        HARNESS_CHECK(failure.code == kCTFontManagerErrorAlreadyRegistered);
    }
}

static void checkLibraryDownloads(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    for (NSUInteger check = 0; check < 3; check++) {
        SGHarnessHoldFontDownloads(@[@"nanummyeongjo", @"lato"]);
        SGSetInt(SGKeyAppFont, check == 1 ? SGAppFontLibrary : SGAppFontSpotify);
        [store setObject:@"lato" forKey:SGKeyAppFontLibrary];
        UITableViewController *library = (UITableViewController *)SGFontLibraryPage();
        // The catalog's first two Korean rows: download A (Nanum Gothic), B is already installed.
        [library tableView:library.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        HARNESS_CHECK([SGFontLibraryDownloading() isEqual:@"nanumgothic"]);
        if (check == 0) {
            UITableViewController *fonts = [NSClassFromString(@"SGFontPage") new];
            [fonts tableView:fonts.tableView didSelectRowAtIndexPath:
                [NSIndexPath indexPathForRow:SGAppFontSystem inSection:0]];
            library = nil; // Completion must not overwrite the choice even after leaving the page.
        } else if (check == 1) {
            [library tableView:library.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
        }
        SGHarnessFinishFontDownload();
        HARNESS_CHECK(SGFontLibraryInstalled(@"nanumgothic"));
        HARNESS_CHECK([SGFontLibraryRegister(@"nanumgothic") isEqual:@"Chalkduster"]);
        if (check == 0) HARNESS_CHECK(SGAppFontChosen() == SGAppFontSystem);
        else {
            HARNESS_CHECK(SGAppFontChosen() == SGAppFontLibrary);
            HARNESS_CHECK([[store stringForKey:SGKeyAppFontLibrary]
                isEqual:check == 1 ? @"nanummyeongjo" : @"nanumgothic"]);
        }
    }
    SGHarnessHoldFontDownloads(nil);
    NSLog(@"[harness] PASS library selection: pending A preserves San Francisco/B; unchanged selects A; A remains available");
}

static void runImport(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[SGKeyAppFont, SGKeyAppFontFamily, SGKeyAppFontLibrary]) [store removeObjectForKey:key];
    if (scenario != KeepUnsetPreference && scenario != RestartUnsetPreference) SGSetInt(SGKeyAppFont, SGAppFontSpotify);
    if (scenario == DeleteDisplayedImport || scenario == FailReplacement || scenario == FailUpgrade) SGSetInt(SGKeyAppFont, SGAppFontCustom);
    if (scenario == SwitchFamily) {
        SGSetInt(SGKeyAppFont, SGAppFontFamily);
        [store setObject:@"Avenir Next" forKey:SGKeyAppFontFamily];
    } else if (scenario == SwitchLibrary) {
        SGSetInt(SGKeyAppFont, SGAppFontLibrary);
        [store setObject:@"fixture-library-a" forKey:SGKeyAppFontLibrary];
    }
    NSString *previousRevision = [store stringForKey:SGKeyAppFontFilesRevision];
    NSArray *previousFiles = [store arrayForKey:SGKeyAppFontFiles];
    BOOL pair = scenario == FailReplacement || scenario == FailUpgrade || scenario == Upgrade || scenario == UpgradeActive;
    moves = 0;
    page = [NSClassFromString(@"SGFontPage") new];
    id<UIDocumentPickerDelegate> picker = [NSClassFromString(@"SGFontPicker") new];
    [(id)picker setValue:[^{
        HARNESS_CHECK(NSThread.isMainThread);
        switch (scenario) {
            case DeleteDisplayedImport: return; // the swipe completes after this picker
            case FailUpgrade:
            case FailReplacement: {
                HARNESS_CHECK(moves == 2 && SGAppFontChosen() == SGAppFontCustom);
                HARNESS_CHECK([[store stringForKey:SGKeyAppFontFilesRevision] isEqual:previousRevision]);
                HARNESS_CHECK([[store arrayForKey:SGKeyAppFontFiles] isEqual:previousFiles]);
                NSString *original = scenario == FailUpgrade ? @"Space Mono" : @"Chalkduster";
                HARNESS_CHECK([SGRegisteredCustomFont() isEqual:original]);
                if (scenario == FailUpgrade) checkMono(NO);
                HARNESS_CHECK([[NSFileManager.defaultManager contentsOfDirectoryAtPath:installedFolder().path error:nil] isEqual:previousFiles]);
                UITableViewCell *cell = [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:3]];
                HARNESS_CHECK([((UIListContentConfiguration *)cell.contentConfiguration).text isEqual:original]);
                ++scenario;
                runImport();
                return;
            }
            case ImportRegular:
            case Upgrade:
            case PinRegular:
            case ReimportRegular:
            case UpgradeActive:
                HARNESS_CHECK(SGAppFontChosen() == SGAppFontSpotify);
                HARNESS_CHECK([SGRegisteredCustomFont() isEqual:@"Space Mono"]);
                checkMono(pair);
                break;
            case PickNewYork: HARNESS_CHECK(SGAppFontChosen() == SGAppFontSerif); break;
            case RemovePreference: HARNESS_CHECK([store objectForKey:SGKeyAppFont] == nil); break;
            case RestorePreference: HARNESS_CHECK(SGAppFontChosen() == SGAppFontRounded); break;
            case SwitchFamily:
                HARNESS_CHECK(SGAppFontChosen() == SGAppFontFamily);
                HARNESS_CHECK([[store objectForKey:SGKeyAppFontFamily] isEqual:@"Georgia"]);
                break;
            case SwitchLibrary:
                HARNESS_CHECK([[store objectForKey:SGKeyAppFont] isEqual:@(SGAppFontLibrary)]);
                HARNESS_CHECK([[store objectForKey:SGKeyAppFontLibrary] isEqual:@"fixture-library-b"]);
                break;
            case KeepPreference:
            case KeepUnsetPreference: HARNESS_CHECK(SGAppFontChosen() == SGAppFontCustom); break;
            case RestartUnsetPreference:
                HARNESS_CHECK(SGRestartPending());
                HARNESS_CHECK([store objectForKey:SGKeyAppFont] == nil);
                break;
            case FontCheckCount: HARNESS_FAIL(@"unexpected scenario");
        }
        NSString *installedRevision = [store stringForKey:SGKeyAppFontFilesRevision];
        HARNESS_CHECK(installedRevision.length && ![installedRevision isEqual:previousRevision]);
        NSString *family = scenario >= ImportRegular ? @"Space Mono" : @"Chalkduster";
        HARNESS_CHECK([SGRegisterCustomFont() isEqualToString:family]);
        HARNESS_CHECK([UIFont fontNamesForFamilyName:family].count > 0);
        NSArray *leaves = [store arrayForKey:SGKeyAppFontFiles];
        HARNESS_CHECK(leaves.count == (pair ? 2 : 1));
        for (NSString *leaf in leaves) {
            HARNESS_CHECK([leaf isEqual:leaf.lastPathComponent] && [leaf hasPrefix:installedRevision]);
            HARNESS_CHECK(![previousFiles containsObject:leaf]);
            HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:[installedFolder() URLByAppendingPathComponent:leaf].path]);
        }
        if (scenario == PinRegular) {
            SGFontPinLaunchFiles(leaves, nil);
            activeRegular = [installedFolder() URLByAppendingPathComponent:leaves.firstObject];
            page = [NSClassFromString(@"SGFontPage") new];
            [page loadViewIfNeeded];
            NSIndexPath *row = [NSIndexPath indexPathForRow:0 inSection:3];
            UIContextualAction *swipe = [page tableView:page.tableView trailingSwipeActionsConfigurationForRowAtIndexPath:row].actions.firstObject;
            HARNESS_CHECK(swipe);
            swipe.handler(swipe, page.tableView, ^(BOOL finished) {
                HARNESS_CHECK(finished && !SGRegisteredCustomFont() && ![store arrayForKey:SGKeyAppFontFiles]);
                checkMono(NO);
                ++scenario;
                runImport();
            });
            return;
        }
        if (++scenario < FontCheckCount) {
            runImport();
            return;
        }
        method_setImplementation(copyMethod, originalCopy);
        imp_removeBlock(blockedCopy);
        extern void SGCheckFontWeights(void);
        SGCheckFontWeights();
        puts("PASS real Core Text: Space Mono upgrade, failed registration rollback, launch-active deletion, reimport and upgrade");
        NSLog(@"[harness] PASS font selection: enum/family/library changes and unset-start restart preserved; untouched choices select Custom; imported family available in all cases");
        fflush(NULL);
        exit(0);
    } copy] forKey:@"done"];
    UIDocumentPickerViewController *controller = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeFont] asCopy:YES];
    NSURL *mono = [NSURL fileURLWithPath:NSProcessInfo.processInfo.environment[@"SPACE_MONO"]];
    NSArray *batch = @[[mono URLByAppendingPathComponent:@"SpaceMono-Regular.ttf"], [mono URLByAppendingPathComponent:@"SpaceMono-Bold.ttf"]];
    [picker documentPicker:controller didPickDocumentsAtURLs:pair ? batch : @[scenario >= ImportRegular ? batch.firstObject : fixture]];
}

void SGCheckFontSelection(void) {
    checkLibraryDownloads();
    CTFontRef font = CTFontCreateWithName(CFSTR("Chalkduster"), 14, NULL);
    NSString *family = CFBridgingRelease(CTFontCopyFamilyName(font));
    fixture = CFBridgingRelease(CTFontCopyAttribute(font, kCTFontURLAttribute));
    CFRelease(font);
    HARNESS_CHECK([family isEqualToString:@"Chalkduster"] && fixture.isFileURL);
    copyMethod = class_getInstanceMethod(NSFileManager.class, @selector(moveItemAtURL:toURL:error:));
    originalCopy = method_getImplementation(copyMethod);
    blockedCopy = imp_implementationWithBlock(^BOOL(NSFileManager *files, NSURL *source, NSURL *destination, NSError **error) {
        if ([destination.URLByDeletingLastPathComponent.path isEqual:installedFolder().path]) {
            HARNESS_CHECK(!NSThread.isMainThread);
            moves++;
            if (scenario == FailReplacement && moves == 2) return NO;
            dispatch_semaphore_t chosen = dispatch_semaphore_create(0);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (scenario == DeleteDisplayedImport) {
                    NSIndexPath *row = [NSIndexPath indexPathForRow:0 inSection:3];
                    HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:3] == 2);
                    [page tableView:page.tableView cellForRowAtIndexPath:row];
                    UIContextualAction *swipe = [page tableView:page.tableView trailingSwipeActionsConfigurationForRowAtIndexPath:row].actions.firstObject;
                    HARNESS_CHECK(swipe);
                    swipe.handler(swipe, page.tableView, ^(BOOL finished) {
                        HARNESS_CHECK([SGRegisteredCustomFont() isEqual:@"Chalkduster"] && SGAppFontChosen() == SGAppFontCustom);
                        NSString *leaf = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAppFontFiles].firstObject;
                        NSURL *file = [installedFolder() URLByAppendingPathComponent:leaf];
                        HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:file.path]);
                        ++scenario;
                        runImport();
                    });
                } else if (scenario == PickNewYork) {
                    // Real, still-enabled built-in row action while the import's copy is pending.
                    [page tableView:page.tableView didSelectRowAtIndexPath:
                        [NSIndexPath indexPathForRow:SGAppFontSerif inSection:0]];
                    HARNESS_CHECK(SGAppFontChosen() == SGAppFontSerif);
                } else if (scenario == RemovePreference) {
                    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyAppFont];
                } else if (scenario == RestorePreference) {
                    [NSUserDefaults.standardUserDefaults setObject:@(SGAppFontRounded) forKey:SGKeyAppFont];
                } else if (scenario == SwitchFamily) {
                    [page tableView:page.tableView didSelectRowAtIndexPath:
                        [NSIndexPath indexPathForRow:[SGAppFontFamilies() indexOfObject:@"Georgia"] inSection:1]];
                } else if (scenario == SwitchLibrary) {
                    [NSUserDefaults.standardUserDefaults setObject:@"fixture-library-b" forKey:SGKeyAppFontLibrary];
                } else if (scenario == RestartUnsetPreference) {
                    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyAppFont];
                    SGRestartSpotify();
                }
                dispatch_semaphore_signal(chosen);
            });
            HARNESS_CHECK(dispatch_semaphore_wait(chosen, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)) == 0);
        }
        BOOL moved = ((BOOL (*)(id, SEL, id, id, NSError **))originalCopy)(files, @selector(moveItemAtURL:toURL:error:), source, destination, error);
        if (moved && scenario == FailUpgrade && moves == 2 && [destination.URLByDeletingLastPathComponent.path isEqual:installedFolder().path]) {
            HARNESS_CHECK([NSData.data writeToURL:destination atomically:YES]);
        }
        return moved;
    });
    method_setImplementation(copyMethod, blockedCopy);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_FAIL(@"font import did not complete");
    });
    runImport();
}
