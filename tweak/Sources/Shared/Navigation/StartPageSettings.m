// Start page uses tab identities, not titles: two custom tabs can have the same name.
#import "Core/SGCore.h"
#import "BarTabs.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "StartPage.h"

// nil when nothing is picked, and when the tab picked is not among them any more: Spotify then starts on its own.
static NSString *pickedAmong(NSArray<NSDictionary *> *tabs) {
    NSString *picked = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyStartPage];
    for (NSDictionary *tab in tabs) if ([tab[SGBarTabKeyID] isEqual:picked]) return picked;
    return nil;
}

SGModRow *SGStartPageRow(NSArray<NSDictionary *> *shown) {
    SGModRow *row = [SGModRow new];
    row.title = SGL(@"settings.startpage.title", @"Start page");
    row.searchKeywords = [[SGBarTabsWithPage(shown) valueForKey:SGBarTabKeyTitle] componentsJoinedByString:@" "];
    return SGSearchIdentified(row, @"page.startpage");
}

void SGFillStartPageCell(UITableViewCell *cell, NSArray<NSDictionary *> *(*shown)(void)) {
    NSArray *tabs = SGBarTabsWithPage(shown());
    NSString *title = SGL(@"settings.startpage.title", @"Start page");
    NSString *picked = pickedAmong(tabs), *name = SGL(@"menu.default", @"Default");
    NSMutableArray *items = [NSMutableArray array];
    __weak UITableViewCell *weakCell = cell;
    for (NSDictionary *tab in [@[@{SGBarTabKeyTitle: name}] arrayByAddingObjectsFromArray:tabs]) {
        NSString *ident = tab[SGBarTabKeyID];
        UIAction *item = [UIAction actionWithTitle:tab[SGBarTabKeyTitle] image:nil identifier:nil handler:^(UIAction *action) {
            SGRestartWillChange(SGKeyStartPage, ^id { return pickedAmong(SGBarTabsWithPage(shown())); });
            [NSUserDefaults.standardUserDefaults setObject:ident forKey:SGKeyStartPage];
            SGPrefsChanged();
            if (weakCell) SGFillStartPageCell(weakCell, shown);
        }];
        if (ident ? [ident isEqual:picked] : !picked) {
            item.state = UIMenuElementStateOn;
            name = item.title;
        }
        [items addObject:item];
    }
    SGFillCell(cell, title, nil, nil, nil);
    SGEndWithMenu(cell, SGWithInfo(SGMenuButton(title, name, items), ^{
        SGPresentInformation(SGTopController(), title, SGL(@"settings.startpage.footer", @"The tab Spotify opens on the next time it starts. A link, a notification, a widget or a shortcut still opens its own page. If you hide or remove the tab, Spotify starts where it normally does."));
    }), name);
}
