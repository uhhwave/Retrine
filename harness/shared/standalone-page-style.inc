#import "Settings/SGPageStyle.h"

id<SGPageTheme> SGPageColors;
UIColor *SGPageBackground(void) { return UIColor.blackColor; }
void SGDressTable(UITableView *table) {
    table.backgroundColor = SGPageBackground();
    table.sectionHeaderTopPadding = 0;
}
BOOL SGOnGlassSheet(UIViewController *page) { return NO; }
void SGFitPageColumn(UITableViewController *page) {}
