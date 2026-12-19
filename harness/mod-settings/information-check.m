// Real settings actions, with only UIKit presentation and icon-changing replaced.
#import <objc/runtime.h>
#import "Core/SGPrefs.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AppIcon/AppIcon.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "../harness-fail.h"

static UIAlertController *shown;
static UIViewController *expectedPresenter;

static void checkAlert(NSString *title, NSString *message) {
    if (![shown.title isEqualToString:title]) HARNESS_FAIL(@"alert title: expected %@, got %@", title, shown.title);
    HARNESS_CHECK([shown.message isEqualToString:message]);
    HARNESS_CHECK(shown.preferredStyle == UIAlertControllerStyleAlert);
    HARNESS_CHECK(shown.actions.count == 1 && [shown.actions.firstObject.title isEqualToString:@"OK"] &&
                  shown.actions.firstObject.style == UIAlertActionStyleCancel);
    shown = nil;
}

static void checkIcons(UITableView *table, NSArray<NSString *> *labels, NSString *selected) {
    [table layoutIfNeeded];
    HARNESS_CHECK([table numberOfRowsInSection:0] == (NSInteger)labels.count);
    [labels enumerateObjectsUsingBlock:^(NSString *label, NSUInteger index, BOOL *stop) {
        UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:0]];
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        if (![content.text isEqualToString:label]) HARNESS_FAIL(@"icon %lu: expected %@, got %@", (unsigned long)index, label, content.text);
        HARNESS_CHECK(content.image && [cell.accessibilityLabel isEqualToString:label]);
        BOOL active = [label isEqualToString:selected];
        HARNESS_CHECK((cell.accessoryView != nil) == active);
        HARNESS_CHECK(cell.accessibilityTraits == (UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0)));
    }];
}

static void searchIcons(UISearchBar *bar, NSString *query) {
    bar.text = query;
    [bar.delegate searchBar:bar textDidChange:query];
}

static void selectIcon(UITableViewController *page, NSInteger row) {
    [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
}

static void checkInformationAlerts(void) {
    Method presentation = class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:));
    IMP originalPresentation = method_setImplementation(presentation, imp_implementationWithBlock(
        ^(UIViewController *presenter, UIViewController *controller, BOOL animated, void (^completion)(void)) {
            HARNESS_CHECK(NSThread.isMainThread && presenter == expectedPresenter && animated && !completion);
            HARNESS_CHECK([controller isKindOfClass:UIAlertController.class]);
            shown = (UIAlertController *)controller;
        }));

    UITableViewController *artists = (UITableViewController *)SGArtistBlockSettingsPage();
    expectedPresenter = artists;
    NSIndexPath *add = [NSIndexPath indexPathForRow:0 inSection:2];
    SGSetEnabled(SGKeyArtistBlock, NO);
    [artists tableView:artists.tableView didSelectRowAtIndexPath:add];
    HARNESS_CHECK(!shown && ![artists tableView:artists.tableView cellForRowAtIndexPath:add].userInteractionEnabled);
    SGSetEnabled(SGKeyArtistBlock, YES);
    [artists tableView:artists.tableView didSelectRowAtIndexPath:add];
    checkAlert(@"Nothing playing", @"Play a track by the artist first, then come back here.");

    expectedPresenter = SGTopController();
    HARNESS_CHECK(expectedPresenter != nil);
    SGLockScreenArtworkNeedsRow().action();
    checkAlert(@"Needs iOS 26", [NSString stringWithFormat:
        @"This iPhone has iOS %@. The lock screen takes moving artwork from apps from iOS 26 on, so the Canvas and Apple Music's animated covers can show there once the iPhone is updated.",
        UIDevice.currentDevice.systemVersion]);

    Method supports = class_getInstanceMethod(UIApplication.class, @selector(supportsAlternateIcons));
    IMP originalSupports = method_setImplementation(supports, imp_implementationWithBlock(^BOOL(id application) { return YES; }));
    Method change = class_getInstanceMethod(UIApplication.class, @selector(setAlternateIconName:completionHandler:));
    IMP originalChange = method_getImplementation(change);
    __block NSString *active = @"Moon_Café";
    __block BOOL refuse = NO;
    Method current = class_getInstanceMethod(UIApplication.class, @selector(alternateIconName));
    IMP originalCurrent = method_setImplementation(current, imp_implementationWithBlock(^NSString *(id application) { return active; }));
    method_setImplementation(change, imp_implementationWithBlock(^(id application, NSString *name, void (^completion)(NSError *)) {
        if (!refuse) {
            active = name;
            completion(nil);
            return;
        }
        HARNESS_CHECK([name isEqualToString:@"Fixture"]);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            completion([NSError errorWithDomain:@"Harness" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Icon change refused"}]);
            // The product queues presentation on main before this assertion is queued.
            dispatch_async(dispatch_get_main_queue(), ^{
                checkAlert(@"The icon did not change", @"Icon change refused");
                method_setImplementation(current, originalCurrent);
                method_setImplementation(change, originalChange);
                method_setImplementation(supports, originalSupports);
                method_setImplementation(presentation, originalPresentation);
                NSLog(@"[harness] information alerts PASS");
                exit(0);
            });
        });
    }));
    SGModRow *row = SGAppIconRow();
    HARNESS_CHECK(row.page != nil);
    UITableViewController *icons = (UITableViewController *)row.page();
    UITableView *table = icons.tableView;
    table.frame = UIScreen.mainScreen.bounds;
    UISearchBar *bar = (UISearchBar *)table.tableHeaderView;
    HARNESS_CHECK([bar isKindOfClass:UISearchBar.class] && bar.delegate);
    NSArray *all = @[@"Default", @"Fixture", @"Moon Café", @"Night Café"];
    checkIcons(table, all, @"Moon Café");
    selectIcon(icons, 0);
    HARNESS_CHECK(!active);
    dispatch_async(dispatch_get_main_queue(), ^{
        checkIcons(table, all, @"Default");
        searchIcons(bar, @"  CaF  ");
        checkIcons(table, @[@"Moon Café", @"Night Café"], nil);
        searchIcons(bar, @"HT cafe");
        checkIcons(table, @[@"Night Café"], nil);
        selectIcon(icons, 0);
        HARNESS_CHECK([active isEqualToString:@"Night_Café"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            checkIcons(table, @[@"Night Café"], @"Night Café");
            searchIcons(bar, @" \t ");
            checkIcons(table, all, @"Night Café");
            [expectedPresenter.view addSubview:table];
            HARNESS_CHECK([bar.searchTextField becomeFirstResponder]);
            searchIcons(bar, @"no such icon");
            HARNESS_CHECK(table.tableFooterView.bounds.size.height > 0);
            checkIcons(table, @[], nil);
            UILabel *empty = table.tableFooterView.subviews.firstObject;
            HARNESS_CHECK([empty isKindOfClass:UILabel.class] && [empty.text isEqualToString:@"No Results"]);
            searchIcons(bar, @"");
            HARNESS_CHECK(bar.searchTextField.isFirstResponder);
            checkIcons(table, all, @"Night Café");
            HARNESS_CHECK(!table.tableFooterView);
            searchIcons(bar, @"def");
            checkIcons(table, @[@"Default"], nil);
            selectIcon(icons, 0);
            HARNESS_CHECK(!active);
            dispatch_async(dispatch_get_main_queue(), ^{
                checkIcons(table, @[@"Default"], @"Default");
                [bar.delegate searchBarCancelButtonClicked:bar];
                HARNESS_CHECK(!bar.text.length && !bar.searchTextField.isFirstResponder);
                checkIcons(table, all, @"Default");
                [table removeFromSuperview];
                refuse = YES;
                selectIcon(icons, 1);
            });
        });
    });
}

void SGCheckInformationAlerts(void) {
    // A cold launch can reach the main queue before the scene attaches the presenter's window.
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        checkInformationAlerts();
        return;
    }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __weak __block id observer = [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        checkInformationAlerts();
    }];
}
