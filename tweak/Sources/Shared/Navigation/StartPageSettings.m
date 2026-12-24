// The Start page list on the Tab bar page: the tabs the bar shows, a checkmark against the one Spotify starts on.
#import "Core/SGCore.h"
#import "BarTabs.h"
#import "Settings/SGModPage.h"
#import "StartPage.h"

// nil when nothing is picked, and when the tab picked is not among them any more: Spotify then starts on its own.
static NSString *pickedAmong(NSArray<NSDictionary *> *tabs) {
    NSString *picked = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyStartPage];
    for (NSDictionary *tab in tabs) if ([tab[SGBarTabKeyID] isEqual:picked]) return picked;
    return nil;
}

NSString *SGStartPageName(NSArray<NSDictionary *> *shown) {
    NSArray<NSDictionary *> *tabs = SGBarTabsWithPage(shown);
    NSString *picked = pickedAmong(tabs);
    for (NSDictionary *tab in tabs) if ([tab[SGBarTabKeyID] isEqual:picked]) return tab[SGBarTabKeyTitle];
    return SGL(@"menu.default", @"Default");
}

UIViewController *SGStartPageSettingsPage(NSArray<NSDictionary *> *shown) {
    NSArray<NSDictionary *> *tabs = SGBarTabsWithPage(shown);
    __block __weak SGModPage *page;
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (NSDictionary *tab in [@[@{SGBarTabKeyTitle: SGL(@"menu.default", @"Default")}] arrayByAddingObjectsFromArray:tabs]) {
        NSString *ident = tab[SGBarTabKeyID];
        SGModRow *row = SGActionRow(tab[SGBarTabKeyTitle], nil, ^{
            [NSUserDefaults.standardUserDefaults setObject:ident forKey:SGKeyStartPage];
            SGPrefsChanged();
            [page.tableView reloadData];
        });
        row.checked = ^BOOL {
            NSString *picked = pickedAmong(tabs);
            return ident ? [picked isEqualToString:ident] : !picked;
        };
        [rows addObject:SGSearchIdentified(row, [@"startpage." stringByAppendingString:ident ?: @"default"])];
    }
    SGModPage *made = [[SGModPage alloc] initWithTitle:SGL(@"settings.startpage.title", @"Start page") intro:nil sections:@[
        SGNotedSection(nil, rows, SGL(@"settings.startpage.footer", @"The tab Spotify opens on the next time it starts. A link, a notification, a widget or a shortcut still opens its own page. If you hide or remove the tab, Spotify starts where it normally does.")),
    ] footer:nil];
    page = made;
    return made;
}
