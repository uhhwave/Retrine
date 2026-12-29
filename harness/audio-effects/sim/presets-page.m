// The Presets page's Save dialog (Shared/AudioEffects/AudioEffectsPresetsPage.m, askForName) in the simulator:
// a dialog presented and cancelled, and one saved, must both be freed with the page once it is popped. The page
// is the real SGDSPPresetList behind the real SGPage; the dialog is opened through the row's own method.
//
//     THEOS=$HOME/theos ./build-presets-page.sh
//     xcrun simctl install <udid> build/presets-page/PresetsPageHarness.app
//     xcrun simctl launch --console-pty <udid> com.vojta.presetspageharness
//
// Failures are logged and exit nonzero; "all passed" exits 0.
#import <UIKit/UIKit.h>
#import "Core/SGDataRoot.h"
#import "Core/SGViewTree.h"
#import "Shared/AudioEffects/AudioEffects.h"
#import "Shared/AudioEffects/AudioEffectsPage.h"
#import "Shared/AudioEffects/AudioEffectsPresets.h"
#import "../../harness-wait.h"

@interface UIViewController (PresetsPageHarness)
- (void)askForName;
@end

typedef NS_ENUM(NSInteger, ImportCase) { InvalidExtension, InvalidScript, InvalidPreset, KeepBoth, Replace };

@interface PresetsPageHarness : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end

@implementation PresetsPageHarness

// Pushes a fresh page and opens the Save dialog on it; after the dialog is up, either cancels it or types `name`
// and taps Save, pops the page, and calls `done` once the run loop has had time to free them. Only weak
// references outlive each step, so what is still alive at the end is held by the objects themselves.
- (void)round:(NSString *)name done:(void (^)(BOOL pageFreed, BOOL alertFreed))done {
    __weak UIViewController *weakPage = nil;
    __block __weak UIAlertController *weakAlert = nil;
    @autoreleasepool {
        UIViewController *presets = SGDSPPresetsPage();
        weakPage = presets;
        [self.nav pushViewController:presets animated:NO];
        [presets loadViewIfNeeded];
        [presets askForName];
    }
    HarnessWhen(@"attached Save dialog", ^BOOL { return weakPage.presentedViewController.view.window != nil; }, ^{
        UIAlertController *dialog = (UIAlertController *)weakPage.presentedViewController;
        HARNESS_CHECK([dialog isKindOfClass:UIAlertController.class]);
        HARNESS_CHECK(dialog.view.window != nil);
        if (name) {
            dialog.textFields.firstObject.text = name;
            void (^handler)(UIAlertAction *) = [dialog.actions.lastObject valueForKey:@"handler"];
            HARNESS_CHECK(handler != nil);
            handler(dialog.actions.lastObject);
        }
        [weakPage dismissViewControllerAnimated:NO completion:^{
            [self.nav popViewControllerAnimated:NO];
            HarnessWhen(@"release of popped presets page and Save dialog", ^BOOL {
                return !weakPage && !weakAlert;
            }, ^{ done(weakPage == nil, weakAlert == nil); });
        }];
        weakAlert = dialog;
    });
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.nav = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    [store removeObjectForKey:SGKeyDSPUserPresets];
    for (NSString *key in @[SGKeyDSPTrackPresets, SGKeyDSPGenrePresets, SGKeyDSPTrackBaseline, SGKeyDSPAutoSwitch])
        [store removeObjectForKey:key];
    for (NSString *key in store.dictionaryRepresentation.allKeys) {
        if ([key hasPrefix:@"spotifyglass.dsp"]) [store removeObjectForKey:key];
    }
    HarnessWhen(@"visible presets navigation controller", ^BOOL { return self.nav.view.window != nil; }, ^{ [self run]; });
    return YES;
}

static void checkOutputPicker(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSString *uid = @"picker", *name = @"Bass boost";
    SGDSPSaveUserPresetValues(name, @{SGKeyDSPTube: @YES});
    SGAutoEqOutputChanged(uid, @"Headphones");
    id<UITableViewDataSource> page = (id<UITableViewDataSource>)SGDSPHeadphonesPage();
    UITableView *table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    for (id selection in @[name, @{@"factory": @"bass_boost"}, @{@"factory": name}, @"Missing user"]) {
        [store setObject:@{uid: @{@"name": @"Headphones", @"preset": selection}} forKey:SGKeyDSPOutputs];
        UITableViewCell *cell = [page tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
        UIButton *picker = (UIButton *)cell.accessoryView;
        BOOL user = [selection isEqual:name], factory = [selection isEqual:@{@"factory": @"bass_boost"}];
        HARNESS_CHECK([picker.configuration.title isEqual:user || factory ? name : @"None"]);
        NSUInteger checked = 0, colliding = 0;
        for (UIMenuElement *item in picker.menu.children) {
            if ([item isKindOfClass:UIAction.class]) {
                HARNESS_CHECK([item.title isEqual:@"None"] && (((UIAction *)item).state == UIMenuElementStateOn) == (!user && !factory));
                checked += ((UIAction *)item).state == UIMenuElementStateOn;
                continue;
            }
            UIMenu *section = (UIMenu *)item;
            HARNESS_CHECK(section.options & UIMenuOptionsDisplayInline);
            for (UIAction *action in section.children) {
                checked += action.state == UIMenuElementStateOn;
                if (![action.title isEqual:name]) continue;
                colliding++;
                HARNESS_CHECK([section.title isEqual:@"Factory"] || [section.title isEqual:@"Your presets"]);
                HARNESS_CHECK((action.state == UIMenuElementStateOn) == ([section.title isEqual:@"Factory"] ? factory : user));
            }
        }
        HARNESS_CHECK(checked == 1 && colliding == 2);
    }
    NSLog(@"[harness] ok   G2/G4: only the selected section checks Bass boost; unresolved presets show None");
}

- (void)checkImport:(ImportCase)scenario {
    BOOL preset = scenario >= InvalidPreset;
    BOOL duplicate = scenario >= KeepBoth;
    NSString *extension = preset ? @"json" : scenario == InvalidExtension ? @"txt" : @"eel";
    NSURL *url = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:
                  [NSUUID.UUID.UUIDString stringByAppendingPathExtension:extension]];
    NSString *name = scenario == Replace ? @"Replace me" : @"Keep me";
    NSData *data = [@"invalid" dataUsingEncoding:NSUTF8StringEncoding];
    if (duplicate) {
        SGDSPSaveUserPresetValues(name, @{SGKeyDSPBass: @YES});
        data = [NSJSONSerialization dataWithJSONObject:@{@"format": @"retrine.audio-preset", @"version": @1,
                @"name": name, @"values": @{SGKeyDSPTube: @YES}} options:0 error:nil];
    }
    HARNESS_CHECK([data writeToURL:url atomically:YES]);
    UITableViewController *page = (id)(preset ? SGDSPPresetsPage() : SGDSPLibraryPage(SGDSPFileLiveprog));
    [self.nav pushViewController:page animated:NO];
    HarnessWhen(@"visible audio import page", ^BOOL { return page.view.window && !self.nav.transitionCoordinator; }, ^{
        [page.tableView.delegate tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:preset ? 1 : 0 inSection:2]];
        HarnessWhen(@"attached document picker", ^BOOL {
            UIViewController *dialog = self.nav.presentedViewController;
            return [dialog isKindOfClass:UIDocumentPickerViewController.class] && dialog.view.window && !dialog.transitionCoordinator;
        }, ^{
            UIDocumentPickerViewController *picker = (id)self.nav.presentedViewController;
            id<UIDocumentPickerDelegate> delegate = picker.delegate;
            HARNESS_CHECK((id)delegate == page);
            if (scenario == InvalidExtension || scenario == Replace) [picker dismissViewControllerAnimated:YES completion:nil];
            [delegate documentPicker:picker didPickDocumentsAtURLs:@[url]];
            HarnessWhen(@"dark result after document picker dismissal", ^BOOL {
                UIViewController *dialog = self.nav.presentedViewController;
                return !picker.viewIfLoaded.window && [dialog isKindOfClass:UIAlertController.class] && dialog.view.window && !dialog.transitionCoordinator;
            }, ^{
                HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:url error:nil]);
                UIAlertController *alert = (id)self.nav.presentedViewController;
                HARNESS_CHECK(alert.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
                void (^next)(void) = ^{
                    [self.nav popViewControllerAnimated:NO];
                    NSLog(@"[harness] ok   picker import %ld", (long)scenario);
                    if (scenario == Replace) {
                        NSLog(@"[harness] all passed");
                        exit(0);
                    }
                    [self checkImport:scenario + 1];
                };
                if (!duplicate) {
                    NSString *expected = scenario == InvalidExtension ? @"Not a File This Effect Takes" :
                                         scenario == InvalidScript ? @"Could Not Import the File" : @"Preset not imported";
                    HARNESS_CHECK([alert.title isEqual:expected] && alert.actions.count == 1);
                    [alert dismissViewControllerAnimated:NO completion:next];
                    return;
                }
                HARNESS_CHECK(alert.actions.count == 3 && [alert.title containsString:name]);
                HARNESS_CHECK([SGDSPUserPresetValues(name)[SGKeyDSPBass] boolValue]);
                UIAlertAction *action = alert.actions[scenario == Replace ? 2 : 1];
                HARNESS_CHECK([action.title isEqual:scenario == Replace ? @"Replace" : @"Keep both"]);
                void (^handler)(UIAlertAction *) = [action valueForKey:@"handler"];
                HARNESS_CHECK(handler && action.enabled);
                [alert dismissViewControllerAnimated:YES completion:nil];
                handler(action);
                HarnessWhen(@"preset saved and confirmation replaced with success notice", ^BOOL {
                    UIViewController *notice = self.nav.presentedViewController;
                    return notice != alert && [notice.title isEqual:@"Preset imported"] && notice.view.window && !notice.transitionCoordinator;
                }, ^{
                    if (scenario == KeepBoth) {
                        HARNESS_CHECK([SGDSPUserPresetValues(@"Keep me")[SGKeyDSPBass] boolValue]);
                        HARNESS_CHECK([SGDSPUserPresetValues(@"Keep me 2")[SGKeyDSPTube] boolValue]);
                    } else {
                        HARNESS_CHECK([SGDSPUserPresetValues(@"Replace me")[SGKeyDSPTube] boolValue]);
                        HARNESS_CHECK(!SGDSPUserPresetExists(@"Replace me 2"));
                    }
                    [self.nav dismissViewControllerAnimated:NO completion:next];
                });
            });
        });
    });
}

enum { Output, Remembered, Search, NoneRow, Message, Results };

static UISearchBar *checkSearchSpacing(UITableView *table, CGRect above, NSInteger below) {
    UISearchBar *bar = (id)SGFirstView(table, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchBar.class]; });
    UIView *form = SGFirstView(table, ^BOOL(UIView *v) { return [v isKindOfClass:UISegmentedControl.class]; });
    UIView *row = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:below]];
    HARNESS_CHECK(bar.searchTextField.window && form.window && row.window);
    CGRect field = SGFrameIn(bar.searchTextField, table);
    HARNESS_CHECK(!CGRectIsEmpty(field) && !CGRectIsEmpty(above) && !CGRectIsEmpty(form.bounds));
    CGRect search = CGRectUnion(field, SGFrameIn(bar, table));
    CGRect filter = SGFrameIn(form, table);
    CGFloat top = CGRectGetMinY(search) - CGRectGetMaxY(above);
    CGFloat middle = CGRectGetMinY(filter) - CGRectGetMaxY(search);
    CGFloat bottom = CGRectGetMinY(SGFrameIn(row, table)) - CGRectGetMaxY(filter);
    NSLog(@"[harness] headphone gaps (pt): above %.1f, between %.1f, below %.1f", top, middle, bottom);
    HARNESS_CHECK(top >= 12 && middle >= 8 && bottom >= 12);
    return bar;
}

static UITableViewCell *assignment(UITableView *table, NSInteger section, NSInteger row) {
    NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    HARNESS_CHECK(cell.window && cell.accessoryView.window);
    CGRect accessory = SGFrameIn(cell.accessoryView, cell);
    HARNESS_CHECK(CGRectGetMaxX(accessory) <= CGRectGetWidth(cell.bounds) && CGRectGetMinX(accessory) >= CGRectGetMaxX(cell.contentView.frame));
    return cell;
}

static void chooseFactory(UITableViewCell *cell, NSUInteger index) {
    UIButton *button = (UIButton *)cell.accessoryView;
    UIMenu *factory = (UIMenu *)button.menu.children[1];
    [button sendAction:(UIAction *)factory.children[index]];
}

- (void)run {
    NSString *uri = @"spotify:track:abcdefghijklmnopqrstuv";
    SGDSPTrackChanged(uri, @"A long title that wraps on a narrow phone", @"Artist", @{@"genre": @"Jazz"}, nil);
    UITableViewController *tracks = (id)SGDSPTrackPresetsPage();
    [self.nav pushViewController:tracks animated:NO];
    UITableView *table = tracks.tableView;
    HarnessWhen(@"track and genre menus visible", ^BOOL {
        return table.window && !self.nav.transitionCoordinator && [table numberOfRowsInSection:1] == 2;
    }, ^{
        HARNESS_CHECK([(UISwitch *)assignment(table, 0, 0).accessoryView isOn]);
        chooseFactory(assignment(table, 1, 1), 0);
        HARNESS_CHECK([table numberOfRowsInSection:2] == 2 && SGDSPSwitch(SGKeyDSPBass));
        chooseFactory(assignment(table, 1, 0), 3);
        UITableViewCell *saved = assignment(table, 3, 0);
        UIListContentConfiguration *content = (id)saved.contentConfiguration;
        HARNESS_CHECK([content.text isEqual:@"A long title that wraps on a narrow phone"] &&
                      [content.secondaryText isEqual:@"Artist · playing now"] && SGDSPSwitch(SGKeyDSPReverb));
        UIButton *button = (UIButton *)saved.accessoryView;
        HARNESS_CHECK([button.accessibilityValue isEqual:@"Concert hall"] && button.titleLabel.intrinsicContentSize.width <= button.bounds.size.width);
        for (NSNumber *section in @[@3, @2]) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:section.integerValue];
            UIContextualAction *remove = [table.delegate tableView:table trailingSwipeActionsConfigurationForRowAtIndexPath:path].actions.firstObject;
            HARNESS_CHECK(remove);
            remove.handler(remove, table, ^(BOOL done) { HARNESS_CHECK(done); });
            HARNESS_CHECK(SGDSPSwitch(SGKeyDSPBass) == (section.integerValue == 3));
        }
        HARNESS_CHECK([table numberOfRowsInSection:2] == 1);
        SGDSPTrackChanged(nil, nil, nil, nil, nil);
        HARNESS_CHECK(![table numberOfRowsInSection:1]);
        [self.nav popViewControllerAnimated:NO];
        [self checkHeadphones];
    });
}

- (void)checkHeadphones {
    checkOutputPicker();
    NSURL *folder = [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"AutoEq" isDirectory:YES];
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
    NSURL *index = [folder URLByAppendingPathComponent:@"INDEX.md"];
    HARNESS_CHECK([@"- [Test](./Test) by Harness" writeToURL:index atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    UITableViewController *page = (id)SGDSPHeadphonesPage();
    [self.nav pushViewController:page animated:NO];
    UITableView *table = page.tableView;
    HarnessWhen(@"loaded headphone list", ^BOOL {
        return table.window && ![table numberOfRowsInSection:Message] && [table numberOfRowsInSection:Results] == 1;
    }, ^{
        HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:index error:nil]);
        NSIndexPath *remembered = [NSIndexPath indexPathForRow:0 inSection:Remembered];
        HARNESS_CHECK([table numberOfRowsInSection:Remembered] == 1);
        [table scrollToRowAtIndexPath:remembered atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [table layoutIfNeeded];
        UIView *card = [table cellForRowAtIndexPath:remembered];
        HARNESS_CHECK(card.window);
        checkSearchSpacing(table, SGFrameIn(card, table), NoneRow);

        SGAutoEqForgetOutput(SGAutoEqOutputUID());
        [table layoutIfNeeded];
        HARNESS_CHECK(![table numberOfRowsInSection:Remembered]);
        UISearchBar *bar = checkSearchSpacing(table, [table rectForFooterInSection:Output], NoneRow);
        bar.text = @"Test";
        [bar.delegate searchBar:bar textDidChange:bar.text];
        HarnessWhen(@"headphone search results", ^BOOL {
            return ![table numberOfRowsInSection:NoneRow] && ![table numberOfRowsInSection:Output];
        }, ^{
            [table layoutIfNeeded];
            checkSearchSpacing(table, SGFrameIn(table.tableHeaderView, table), Results);
            [self.nav popViewControllerAnimated:NO];
            [self checkSave];
        });
    });
}

- (void)checkSave {
    [self round:nil done:^(BOOL pageFreed, BOOL alertFreed) {
        HARNESS_CHECK(alertFreed);
        HARNESS_CHECK(pageFreed);
        NSLog(@"[harness] ok   a cancelled Save dialog and its popped page are freed");
        [self round:@"Harness name" done:^(BOOL pageFreed, BOOL alertFreed) {
            HARNESS_CHECK([SGDSPUserPresetNames() containsObject:@"Harness name"]);
            NSLog(@"[harness] ok   Save still stores the typed name");
            HARNESS_CHECK(alertFreed);
            HARNESS_CHECK(pageFreed);
            NSLog(@"[harness] ok   a saved dialog and its popped page are freed");
            [self checkImport:InvalidExtension];
        }];
    }];
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(PresetsPageHarness.class));
    }
}
