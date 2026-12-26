// Mod Settings' search: a field over the page finds rows by their title, subtitle, the names of the pages they
// sit on and the words their owner adds (SGModRow.searchKeywords), on the page and on the pages its rows open, three
// pages deep, the way Settings' own search finds its rows. The pages are read a page at a time on the main run
// loop (SGSettingsIndex.h), so what the pages read so far hold shows at once and the rest joins it. Picking a row
// opens the page it is on, scrolled to it and lit for a moment; picking a row that opens a page opens that page. An
// empty field shows the settings opened from the results before (SGSearchRecents), never what was typed.
#import "SGModPage.h"

void SGSettingsSearchAttach(SGModPage *page);
@interface SGSettingsResults : UITableViewController
@property (nonatomic, readonly) UITextField *field;
@property (nonatomic) BOOL active;
- (void)showBar:(BOOL)shown;
- (void)layoutSearch;
@end
SGSettingsResults *SGSettingsSearchField(SGModPage *page);

// The places of the settings opened from the results before, newest first, at most six: each an array of the row
// titles from the searched page's row down to the row. Query text is never stored.
#define SGKeySearchRecents @"spotifyglass.search.recents"
NSArray<NSArray<NSString *> *> *SGSearchRecents(void);
void SGSearchForgetRecents(void);
