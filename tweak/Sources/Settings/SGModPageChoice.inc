static NSUInteger selectedChoiceIndex(NSString *key, NSUInteger count, NSInteger fallback) {
    if (!count) return NSNotFound;
    NSInteger index = SGInt(key, fallback);
    if (index >= 0 && (NSUInteger)index < count) return (NSUInteger)index;
    return fallback >= 0 && (NSUInteger)fallback < count ? (NSUInteger)fallback : 0;
}

static void storeChoice(NSString *key, NSInteger fallback, BOOL needsRestart, NSInteger index,
                        void (^willChange)(void), void (^chosen)(NSInteger)) {
    if (key && needsRestart) SGRestartWillChange(key, ^id { return @(SGInt(key, fallback)); });
    if (willChange) willChange();
    if (key) SGSetInt(key, index);
    if (chosen) chosen(index);
}

// The list a choice row opens: the names it was given, each over its note where it has one, a green
// checkmark against the one set. Picking one writes the index, tells the row, and goes back, where the row
// it came from reads the new name out and the page it sits on rebuilds around it.
@interface SGChoicePage : SGPage
- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key choices:(NSArray<NSString *> *)choices notes:(NSArray<NSString *> *)notes
                       footer:(NSString *)footer fallback:(NSInteger)fallback chosen:(void (^)(NSInteger index))chosen;
@property (nonatomic) BOOL needsRestart;
@property (nonatomic, copy) void (^willChange)(void);
@property (nonatomic, copy) UIImage *(^thumbnail)(NSUInteger index);
@end

@implementation SGChoicePage {
    NSString *_key;
    NSArray<NSString *> *_choices, *_notes;
    NSInteger _fallback;
    void (^_chosen)(NSInteger index);
    UIView *_footer;
}

- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key choices:(NSArray<NSString *> *)choices notes:(NSArray<NSString *> *)notes
                       footer:(NSString *)footer fallback:(NSInteger)fallback chosen:(void (^)(NSInteger index))chosen {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = title;
    _key = key;
    _choices = choices;
    _notes = notes;
    _fallback = fallback;
    _chosen = chosen;
    _footer = footer ? SGNote(footer) : nil;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.tableFooterView = _footer;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (_footer) SGFitNote(self.tableView, _footer, 8, 24);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_choices.count;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"choice");
    NSUInteger index = (NSUInteger)path.row;
    SGFillCell(cell, _choices[index], index < _notes.count ? _notes[index] : nil, nil, nil);
    if (_thumbnail) {
        UIListContentConfiguration *content = (id)cell.contentConfiguration;
        content.image = _thumbnail(index);
        content.imageProperties.maximumSize = CGSizeMake(36, 60);
        content.imageProperties.reservedLayoutSize = CGSizeMake(36, 60);
        content.imageProperties.cornerRadius = 6;
        content.imageProperties.tintColor = SGGrey();
        cell.contentConfiguration = content;
    }
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    if (index == selectedChoiceIndex(_key, _choices.count, _fallback)) {
        UIImageView *tick = SGSymbolView(@"checkmark", 13, UIImageSymbolWeightSemibold, 16);
        tick.tintColor = SGGreen();
        cell.accessoryView = tick;
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    storeChoice(_key, _fallback, self.needsRestart, path.row, self.willChange, _chosen);
    [table reloadData];
    [self.navigationController popViewControllerAnimated:YES];
}

@end

// No key on the row: the key lives in the blocks, so the page draws the row as the link it is
// rather than as a switch. The notes and the callback are read off the row when its list opens, so they
// can be set after this returns.
SGModRow *SGChoiceRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.choice = YES;
    row.searchIdentifier = key;
    row.value = ^NSString *{
        NSUInteger index = selectedChoiceIndex(key, choices.count, fallback);
        return index == NSNotFound ? nil : choices[index];
    };
    __weak SGModRow *weakRow = row;
    row.page = ^UIViewController *{
        SGChoicePage *page = [[SGChoicePage alloc] initWithTitle:title key:key choices:choices notes:weakRow.choiceNotes footer:weakRow.choiceFooter fallback:fallback chosen:weakRow.chosen];
        page.needsRestart = weakRow.needsRestart;
        page.thumbnail = weakRow.choiceThumbnail;
        page.willChange = weakRow.willChange;
        return page;
    };
    return row;
}

SGModRow *SGMenuRow(NSString *title, NSArray<NSString *> *choices, NSString *(^value)(void), void (^chosen)(NSInteger index)) {
    SGModRow *row = SGStatRow(title, value);
    row.menu = choices;
    row.chosen = chosen;
    return row;
}

SGModRow *SGPickRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback) {
    SGModRow *row = SGMenuRow(title, choices, ^NSString *{
        NSUInteger index = selectedChoiceIndex(key, choices.count, fallback);
        return index == NSNotFound ? nil : choices[index];
    }, nil);
    row.subtitle = subtitle;
    row.menuKey = row.searchIdentifier = key;
    row.menuFallback = fallback;
    return row;
}
