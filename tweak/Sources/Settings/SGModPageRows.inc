@implementation SGModRow {
    NSMutableDictionary<NSString *, UIImage *> *_drawn;
}
- (NSMutableDictionary<NSString *, UIImage *> *)drawn { return _drawn ?: (_drawn = [NSMutableDictionary dictionary]); }
@end

@implementation SGModSection
@end

SGModRow *SGSwitchRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.key = key;
    row.defaultOn = YES;
    return row;
}

SGModRow *SGHideRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = SGSwitchRow(title, subtitle, key);
    row.defaultOn = NO;
    return row;
}

SGModRow *SGShownRow(NSString *title, NSString *subtitle, NSString *hideKey) {
    SGModRow *row = SGHideRow(title, subtitle, hideKey);
    row.inverted = YES;
    row.searchKeywords = SGL(@"common.hide", @"Hide");
    return row;
}

SGModRow *SGHiddenAtFirstRow(NSString *title, NSString *subtitle, NSString *hideKey) {
    SGModRow *row = SGShownRow(title, subtitle, hideKey);
    row.defaultOn = YES;
    return row;
}

SGModRow *SGFormerly(SGModRow *row, NSString *name) {
    row.searchKeywords = row.searchKeywords.length ? [row.searchKeywords stringByAppendingFormat:@"\n%@", name] : name;
    return row;
}

// A switch for something the mod adds rather than takes away: off until it is asked for.
SGModRow *SGOptionRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = SGSwitchRow(title, subtitle, key);
    row.defaultOn = NO;
    return row;
}

SGModRow *SGBlockSwitchRow(NSString *title, NSString *subtitle, BOOL (^get)(void), void (^set)(BOOL on)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.readSwitch = get;
    row.storeSwitch = set;
    return row;
}

SGModRow *SGFlagRow(NSString *title, NSString *key) {
    SGModRow *row = SGHideRow(title, nil, key);
    row.flag = YES;
    return row;
}

// A flag Spotify ships on: the switch forces it off.
SGModRow *SGKillRow(NSString *title, NSString *key) {
    SGModRow *row = SGFlagRow(title, key);
    row.forceOff = YES;
    return row;
}

SGModRow *SGShownFlagRow(NSString *title, NSString *key) {
    SGModRow *row = SGKillRow(title, key);
    row.inverted = YES;
    return SGFormerly(row, SGL(@"common.hide", @"Hide"));
}

SGModRow *SGStatRow(NSString *title, NSString *(^value)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.value = value;
    return row;
}

SGModRow *SGActionRow(NSString *title, NSString *subtitle, void (^action)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.action = action;
    return row;
}

SGModRow *SGWithStyle(SGModRow *row, SGActionStyle style) {
    row.actionStyle = style;
    return row;
}

SGModRow *SGEraseRow(NSString *title, NSString *subtitle, void (^action)(void)) {
    return SGWithStyle(SGActionRow(title, subtitle, action), SGActionStyleErase);
}

// Red, with a warning symbol. SGFillCell tints the title and the symbol; the cell below takes the
// color down to the subtitle too, so the whole row reads as the warning it is.
SGModRow *SGWarningRow(NSString *title, NSString *subtitle, void (^action)(void)) {
    SGModRow *row = SGActionRow(title, subtitle, action);
    row.color = SGRed();
    row.symbol = @"exclamationmark.triangle.fill";
    return row;
}

SGModRow *SGExplainRow(SGModRow *row, NSString *title, NSString *(^text)(void)) {
    row.explanationTitle = title;
    row.explanation = text;
    if (!row.action) row.action = ^{};   // what makes it look and read as a row to tap
    return row;
}

// No subtitle: a list of pages reads as a list, not as a wall of explanations.
SGModRow *SGPageRow(NSString *title, UIViewController *(^page)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.page = page;
    return row;
}

SGModRow *SGNeedsRestart(SGModRow *row) {
    row.needsRestart = YES;
    return row;
}

SGModRow *SGAppliesAtOnce(SGModRow *row) {
    row.appliesAtOnce = YES;
    return row;
}

SGModRow *SGMotionRow(SGModRow *row) {
    row.changed = ^(BOOL on) { [NSNotificationCenter.defaultCenter postNotificationName:SGMotionChangedNotification object:nil]; };
    return SGAppliesAtOnce(row);
}

SGModRow *SGSliderRow(NSString *title, NSString *subtitle, double minimum, double maximum, double step,
                      double (^get)(void), void (^set)(double value), NSString *(^format)(double value)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.minimum = minimum;
    row.maximum = maximum;
    row.step = step;
    row.number = get;
    row.setNumber = set;
    row.format = format;
    return row;
}

SGModRow *SGLinkRow(NSString *title, NSString *subtitle, NSString *url) {
    return SGWithStyle(SGActionRow(title, subtitle, ^{ SGOpenURL(url); }), SGActionStyleLeave);
}

// A value on the right and a tap: the Updates row reads its status out of About/Update.m every tick,
// and a tap asks the site again instead of waiting for the six hour cache to lapse.
SGModRow *SGStatActionRow(NSString *title, NSString *subtitle, NSString *(^value)(void), void (^action)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.value = value;
    row.action = action;
    return row;
}

SGModSection *SGSection(NSString *title, NSArray<SGModRow *> *rows) {
    SGModSection *s = [SGModSection new];
    s.title = title;
    s.rows = rows;
    return s;
}

SGModSection *SGNotedSection(NSString *title, NSArray<SGModRow *> *rows, NSString *footer) {
    SGModSection *s = SGSection(title, rows);
    s.footer = footer;
    return s;
}

SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) {
    row.symbol = symbol;
    return row;
}

SGModRow *SGWithPartSymbol(SGModRow *row, NSString *symbol) {
    row.showsSymbol = YES;
    return SGWithSymbol(row, symbol);
}

SGModRow *SGWithTile(SGModRow *row, NSString *symbol, UIColor *color) {
    row.tint = color;
    return SGWithSymbol(row, symbol);
}

static char kPageNewIdentifier;

SGModRow *SGWithNew(SGModRow *row, NSString *identifier) {
    row.markedNewAs = identifier;
    UIViewController *(^build)(void) = row.page;
    if (build && !row.choice) row.page = ^UIViewController *{
        UIViewController *page = build();
        if (page) objc_setAssociatedObject(page, &kPageNewIdentifier, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return page;
    };
    return row;
}

SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords) {
    return SGFormerly(row, keywords);
}

SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) {
    row.searchIdentifier = identifier;
    return row;
}
