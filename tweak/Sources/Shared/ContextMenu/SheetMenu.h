#import <UIKit/UIKit.h>

NSDictionary<NSString *, UIAction *> *SGSongMenuActions(UIViewController *sheet, NSString *uri);
void SGSheetMenuUpdate(UITableView *table, NSString *layoutKey, NSDictionary<NSString *, UIAction *> *actions);
// NO when installing or removing our own row order.
BOOL SGSheetMenuWillReload(UITableView *table);
void SGSheetMenuDidDisappear(UITableView *table);
BOOL SGSheetMenuRead(UITableView *table);
