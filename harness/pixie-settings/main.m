#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGSettingsSearch.h"
#import "../../NativeDownloads/src/UI/RetrineLook.h"
#import "../harness-wait.h"

#define SAME_FUNCTION(result, name, arguments) _Static_assert(__builtin_types_compatible_p(__typeof__(name), result arguments), #name);
#define SAME_NUMBER(name) _Static_assert(__builtin_types_compatible_p(__typeof__(name), const CGFloat), #name);
SAP_RETRINE_FUNCTIONS(SAME_FUNCTION)
SAP_RETRINE_NUMBERS(SAME_NUMBER)

void SGLoadPixie(void) {
    NSString *path = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"pixie.dylib"];
    void *image = dlopen(path.fileSystemRepresentation, RTLD_NOW);
    if (!image) HARNESS_FAIL(@"pixie.dylib: %s", dlerror());
    void (*install)(void) = dlsym(image, "SAPInstallDownloadSettings");
    HARNESS_CHECK(install);
    install();
}

static SGModPage *referencePage(void) {
    SGModRow *(^link)(NSString *, NSString *, NSString *, UIColor *) = ^(NSString *title, NSString *subtitle, NSString *symbol, UIColor *tint) {
        SGModRow *row = SGPageRow(title, ^UIViewController *{ return nil; });
        row.subtitle = subtitle;
        return SGWithTile(row, symbol, tint);
    };
    SGModPage *page = [[SGModPage alloc] initWithTitle:@"Reference" intro:nil sections:@[
        SGSection(nil, @[SGWithTile(SGOptionRow(@"Use Ogg format", nil, @"fixture.ogg"), @"waveform", UIColor.systemBlueColor),
                         link(@"Downloaded tracks", @"Browse Spotify offline music", @"music.note.list", UIColor.systemGreenColor)]),
        SGSection(nil, @[link(@"Lyrics downloads", nil, @"text.quote", UIColor.systemPurpleColor)]),
        SGSection(nil, @[link(@"Troubleshooting", @"Quotas, offline devices and logs", @"wrench.and.screwdriver.fill", UIColor.systemGrayColor)])
    ] footer:nil];
    page.tiles = YES;
    return page;
}

static UITableViewCell *visibleRow(UITableView *table, NSIndexPath *path) {
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    HARNESS_CHECK(cell.window);
    return cell;
}

static NSArray *appearance(UITableViewCell *cell) {
    UIListContentConfiguration *content = (id)cell.contentConfiguration;
    UIView *end = cell.accessoryView;
    UIColor *tint = [end isKindOfClass:UISwitch.class] ? ((UISwitch *)end).onTintColor : end.tintColor;
    HARNESS_CHECK(content.image && end && tint);
    return @[content.textProperties.font, content.secondaryTextProperties.font, content.textProperties.color,
             content.secondaryTextProperties.color, NSStringFromDirectionalEdgeInsets(content.directionalLayoutMargins),
             NSStringFromCGSize(content.image.size), cell.backgroundColor, NSStringFromUIEdgeInsets(cell.separatorInset),
             NSStringFromClass(end.class), tint];
}

static void checkSearch(SGModPage *root, Class manager, BOOL recent) {
    UINavigationController *nav = root.navigationController;
    [nav popToViewController:root animated:NO];
    HarnessWhen(@"return to Mod Settings", ^BOOL {
        return nav.topViewController == root && root.tableView.window && !nav.transitionCoordinator;
    }, ^{
        SGSettingsResults *search = SGSettingsSearchField(root);
        HARNESS_CHECK(search && !search.active);
        if (!recent) SGSearchForgetRecents();
        search.active = YES;
        HARNESS_CHECK(!search.field.text.length);
        if (!recent) {
            search.field.text = @"Pixie";
            [search.field sendActionsForControlEvents:UIControlEventEditingChanged];
        }
        UITableView *results = search.tableView;
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:recent ? 0 : 1];
        HarnessWhen(recent ? @"Pixie recent" : @"Pixie search result", ^BOOL {
            UITableViewCell *cell = [results cellForRowAtIndexPath:path];
            return cell.window && [((UIListContentConfiguration *)cell.contentConfiguration).text isEqual:@"Pixie downloads"];
        }, ^{
            [results.delegate tableView:results didSelectRowAtIndexPath:path];
            HarnessWhen(recent ? @"manager from recent" : @"manager from query", ^BOOL {
                UIViewController *page = nav.topViewController;
                return page.class == manager && [page.title isEqual:@"Pixie Download Manager"] &&
                       page.viewIfLoaded.window && !nav.transitionCoordinator;
            }, ^{
                HARNESS_CHECK(!search.active && !results.window);
                HARNESS_CHECK([SGSearchRecents().firstObject isEqual:@[@"page.pixie"]]);
                if (!recent) {
                    checkSearch(root, manager, YES);
                    return;
                }
                SGSearchForgetRecents();
                NSLog(@"[harness] Pixie settings PASS");
                exit(0);
            });
        });
    });
}

static void checkRows(UINavigationController *nav, SGModPage *root, UITableViewController *pixie) {
    UITableView *table = pixie.tableView;
    HARNESS_CHECK(SGIsPage(pixie));
    NSMutableDictionary *actual = [NSMutableDictionary dictionary];
    for (NSInteger section = 1; section <= 3; section++) {
        for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
            UITableViewCell *cell = visibleRow(table, [NSIndexPath indexPathForRow:row inSection:section]);
            NSString *title = ((UIListContentConfiguration *)cell.contentConfiguration).text;
            HARNESS_CHECK([cell.accessibilityLabel isEqual:title]);
            if (![cell.accessoryView isKindOfClass:UISwitch.class]) HARNESS_CHECK(cell.accessibilityTraits & UIAccessibilityTraitButton);
            actual[title] = appearance(cell);
        }
    }
    SGModPage *reference = referencePage();
    [nav pushViewController:reference animated:NO];
    HarnessWhen(@"reference rows", ^BOOL { return reference.tableView.visibleCells.count && !nav.transitionCoordinator; }, ^{
        UITableView *expected = reference.tableView;
        HARNESS_CHECK([table.backgroundColor isEqual:expected.backgroundColor]);
        HARNESS_CHECK([table.separatorColor isEqual:expected.separatorColor]);
        HARNESS_CHECK(table.sectionHeaderTopPadding == expected.sectionHeaderTopPadding);
        for (NSInteger section = 0; section < expected.numberOfSections; section++) {
            for (NSInteger row = 0; row < [expected numberOfRowsInSection:section]; row++) {
                UITableViewCell *cell = visibleRow(expected, [NSIndexPath indexPathForRow:row inSection:section]);
                NSString *title = ((UIListContentConfiguration *)cell.contentConfiguration).text;
                NSArray *wanted = appearance(cell);
                if (![actual[title] isEqual:wanted]) HARNESS_FAIL(@"%@ differs: Pixie %@ vs Retrine %@", title, actual[title], wanted);
            }
        }
        checkSearch(root, pixie.class, NO);
    });
}

void SGCheckPixie(UINavigationController *nav) {
    SGModPage *root = (id)nav.topViewController;
    SGModSection *more = root.sections.lastObject;
    HARNESS_CHECK([more.title isEqual:@"More"]);
    NSUInteger clover = 0, pixie = 0;
    for (SGModSection *section in root.sections) for (SGModRow *row in section.rows) {
        if ([row.searchIdentifier isEqual:@"page.clover"]) clover++;
        if ([row.searchIdentifier isEqual:@"page.pixie"]) pixie++;
    }
    HARNESS_CHECK(clover == 1 && pixie == 1);
    SGModRow *row = more.rows.lastObject;
    HARNESS_CHECK([row.searchIdentifier isEqual:@"page.pixie"]);
    UITableView *table = root.tableView;
    NSInteger section = table.numberOfSections - 1;
    NSIndexPath *path = [NSIndexPath indexPathForRow:[table numberOfRowsInSection:section] - 1 inSection:section];
    UITableViewCell *cell = visibleRow(table, path);
    HARNESS_CHECK([((UIListContentConfiguration *)cell.contentConfiguration).text isEqual:@"Pixie downloads"]);
    [table.delegate tableView:table didSelectRowAtIndexPath:path];
    HarnessWhen(@"Pixie download manager", ^BOOL {
        return [nav.topViewController.title isEqual:@"Pixie Download Manager"] && nav.topViewController.view.window && !nav.transitionCoordinator;
    }, ^{
        checkRows(nav, root, (id)nav.topViewController);
    });
}
