#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "ListeningStats.h"
#import "ListeningStatsStyle.h"
#import "OtherDevices.h"
#import "SGTimes.h"

static NSString *timeText(int64_t ms, NSUInteger plays) {
    return !ms && plays ? SGL(@"settings.stats.no_time", @"No listening time available") : SGStatsDuration(ms);
}

static NSDateFormatter *cachedFormatter(NSCalendar *calendar, NSString *format) {
    static NSMutableDictionary<NSString *, NSDateFormatter *> *formatters;
    if (!formatters) formatters = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%@\t%@\t%@", format, calendar.calendarIdentifier, calendar.timeZone.name];
    NSDateFormatter *formatter = formatters[key];
    if (!formatter) {
        formatter = SGStatsDateFormatter(calendar, format);
        formatters[key] = formatter;
    }
    return formatter;
}

static NSString *dateText(int64_t at, NSCalendar *calendar, NSString *format) {
    return [cachedFormatter(calendar, format) stringFromDate:[NSDate dateWithTimeIntervalSince1970:at]];
}

static BOOL halfDays(void) {
    return [[NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:SGLanguageLocale()] containsString:@"a"];
}

NSString *SGStatsTime(int64_t at, NSCalendar *calendar) {
    return dateText(at, calendar, halfDays() ? @"hmma" : @"Hmm");
}

NSString *SGStatsDay(int64_t at, NSCalendar *calendar) {
    NSDate *day = [NSDate dateWithTimeIntervalSince1970:at];
    if ([calendar isDateInToday:day] || [calendar isDateInYesterday:day]) {
        static NSMutableDictionary<NSString *, NSDateFormatter *> *relatives;
        if (!relatives) relatives = [NSMutableDictionary dictionary];
        NSString *key = [NSString stringWithFormat:@"%@\t%@", calendar.calendarIdentifier, calendar.timeZone.name];
        NSDateFormatter *relative = relatives[key];
        if (!relative) {
            relative = [NSDateFormatter new];
            relative.locale = SGLanguageLocale();
            relative.calendar = calendar;
            relative.timeZone = calendar.timeZone;
            relative.dateStyle = NSDateFormatterMediumStyle;
            relative.doesRelativeDateFormatting = YES;
            relative.formattingContext = NSFormattingContextBeginningOfSentence;
            relatives[key] = relative;
        }
        return [relative stringFromDate:day];
    }
    BOOL thisYear = [calendar isDate:day equalToDate:NSDate.date toUnitGranularity:NSCalendarUnitYear];
    return dateText(at, calendar, thisYear ? @"EEEEdMMMM" : @"EEEEdMMMMy");
}

static NSArray *seriesColors(void) {
    return @[SGAccentMark(), UIColor.systemOrangeColor, UIColor.systemBlueColor, UIColor.systemPinkColor, UIColor.systemPurpleColor];
}

@interface SGStatsPlot : UIControl
@property(nonatomic, copy) NSArray<NSString *> *labels;
@property(nonatomic, copy) NSArray<NSNumber *> *bars;
@property(nonatomic, copy) NSArray<SGStatEntry *> *leaders;
@property(nonatomic, strong) UILabel *readout;
@property(nonatomic) BOOL byTime;
@property(nonatomic) NSUInteger index;
@end

@implementation SGStatsPlot
- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    _readout = SGStatsLabel(SGPagePrimary());
    _readout.font = SGSubtitleFont();
    _readout.textAlignment = NSTextAlignmentCenter;
    _readout.isAccessibilityElement = NO;
    return self;
}
- (void)showPointAtIndex:(NSUInteger)index {
    if (index >= self.labels.count) return;
    self.index = index;
    NSMutableAttributedString *value = [[NSMutableAttributedString alloc] initWithString:self.labels[index]];
    for (NSUInteger i = 0; i < self.leaders.count; i++) {
        SGStatEntry *entry = self.leaders[i];
        NSUInteger rank = entry.places[index].unsignedIntegerValue;
        NSNumber *then = entry.valuesThen[index];
        NSString *count = self.byTime ? SGStatsDuration(then.longLongValue) : SGStatsPlays(then.unsignedIntegerValue);
        NSString *line = [NSString stringWithFormat:@"\n● %@  %@  %@", rank ? [@"#" stringByAppendingString:SGStatsCount(rank)] : @"—",
                          entry.name, rank ? count : @""];
        [value appendAttributedString:[[NSAttributedString alloc] initWithString:line attributes:@{NSForegroundColorAttributeName:seriesColors()[i]}]];
    }
    self.readout.attributedText = value;
    self.accessibilityValue = value.string;
    [self setNeedsDisplay];
}
- (void)accessibilityIncrement { if (_index + 1 < _labels.count) [self showPointAtIndex:_index + 1]; }
- (void)accessibilityDecrement { if (_index) [self showPointAtIndex:_index - 1]; }
- (void)pick:(UITouch *)touch {
    CGFloat x = [touch locationInView:self].x;
    if (x >= 0 && x < self.bounds.size.width) [self showPointAtIndex:(NSUInteger)(x * self.labels.count / self.bounds.size.width)];
}
- (BOOL)beginTracking:(UITouch *)touch withEvent:(UIEvent *)event { [self pick:touch]; return YES; }
- (BOOL)continueTracking:(UITouch *)touch withEvent:(UIEvent *)event { [self pick:touch]; return YES; }
- (void)drawRect:(CGRect)rect {
    CGFloat slot = self.bounds.size.width / self.labels.count, height = self.bounds.size.height - 10;
    if (self.bars.count) {
        double maximum = MAX(1, [[self.bars valueForKeyPath:@"@max.self"] doubleValue]);
        for (NSUInteger i = 0; i < self.bars.count; i++) {
            CGFloat h = MAX(2, height * self.bars[i].doubleValue / maximum);
            [(i == self.index ? SGPagePrimary() : SGAccentMark()) setFill];
            UIRectFill(CGRectMake((i + .15) * slot, height - h + 5, .7 * slot, h));
        }
        return;
    }
    NSUInteger worst = 2;
    for (SGStatEntry *entry in self.leaders)
        for (NSNumber *rank in entry.places) worst = MAX(worst, rank.unsignedIntegerValue);
    [SGGrey() setFill];
    UIRectFill(CGRectMake((self.index + .5) * slot, 0, 1, self.bounds.size.height));
    [self.leaders enumerateObjectsUsingBlock:^(SGStatEntry *entry, NSUInteger i, BOOL *stop) {
        UIColor *color = seriesColors()[i];
        [color setStroke];
        [color setFill];
        UIBezierPath *path = [UIBezierPath bezierPath];
        path.lineWidth = 2;
        BOOL connected = NO;
        for (NSUInteger j = 0; j < entry.places.count; j++) {
            NSUInteger rank = entry.places[j].unsignedIntegerValue;
            if (!rank) { connected = NO; continue; }
            CGPoint point = CGPointMake((j + .5) * slot, 5 + height * (rank - 1) / (worst - 1));
            if (connected) [path addLineToPoint:point]; else [path moveToPoint:point];
            connected = YES;
            CGFloat radius = j == self.index ? 4 : 2;
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(point.x-radius, point.y-radius, 2*radius, 2*radius)] fill];
        }
        [path stroke];
    }];
}
@end

@interface SGStatsDetailPage : SGModPage
@property(nonatomic) NSInteger days;
@property(nonatomic) SGChartKind kind;
@property(nonatomic, copy) NSString *uri, *name, *artist;
@property(nonatomic) BOOL byTime;
@property(nonatomic) NSUInteger generation;
@property(nonatomic, strong) UIDatePicker *from, *through;
@property(nonatomic, strong) NSCalendar *calendar;
@property(nonatomic, strong) SGStats *stats;
@property(nonatomic, strong) SGTimes *times;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, UITableViewCell *> *cards;
@end

static SGModRow *total(NSString *name, NSString *value, NSString *before) {
    SGModRow *row = SGStatRow(name, ^NSString *{ return value; });
    if (before) row.subtitle = [NSString stringWithFormat:SGL(@"settings.stats.previous", @"Previous period: %@"), before];
    return row;
}

static SGModRow *entryRow(SGStatEntry *entry, NSUInteger i, SGChartKind kind, BOOL byTime) {
    NSString *title = [NSString stringWithFormat:SGL(@"settings.stats.rank_format", @"%lu. %@"), (unsigned long)i + 1, entry.name];
    SGModRow *row = SGPageRow(title, ^UIViewController *{ return SGStatsOnePage(kind, nil, entry.name, entry.detail); });
    NSString *value = byTime ? timeText(entry.ms, entry.plays) : SGStatsPlays(entry.plays);
    row.value = ^NSString *{ return value; };
    NSMutableArray *details = [NSMutableArray array];
    if (entry.detail.length) [details addObject:entry.detail];
    if (entry.places.count) {
        NSInteger previous = entry.places.firstObject.integerValue, change = previous - (NSInteger)i - 1;
        NSString *delta = !previous ? SGL(@"settings.stats.chart.new", @"NEW") :
            change ? [NSString stringWithFormat:@"%@ %ld", change > 0 ? @"↑" : @"↓", (long)labs(change)] : @"–";
        [details addObject:delta];
    }
    row.subtitle = [details componentsJoinedByString:@" · "];
    return row;
}

@implementation SGStatsDetailPage
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(loadStats) name:SGPlayLogDidChangeNotification object:SGListeningLog()];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(loadStats) name:SGOtherPlaysChanged object:nil];
    [self loadStats];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGPlayLogDidChangeNotification object:SGListeningLog()];
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGOtherPlaysChanged object:nil];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    return self.cards[@(path.section)] ?: [super tableView:table cellForRowAtIndexPath:path];
}
- (BOOL)tableView:(UITableView *)table shouldHighlightRowAtIndexPath:(NSIndexPath *)path {
    return !self.cards[@(path.section)];
}
- (void)card:(NSArray<UIView *> *)views title:(NSString *)title sections:(NSMutableArray *)sections {
    UITableViewCell *cell = [UITableViewCell new];
    SGStatsPrepareCard(cell);
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    SGStatsPinToCard(stack, cell, 12);
    self.cards[@(sections.count)] = cell;
    [sections addObject:SGSection(title, @[[SGModRow new]])];
}
- (UIDatePicker *)picker:(NSString *)title date:(NSDate *)date {
    UIDatePicker *picker = [UIDatePicker new];
    picker.datePickerMode = UIDatePickerModeDate;
    picker.preferredDatePickerStyle = UIDatePickerStyleCompact;
    picker.maximumDate = NSDate.date;
    picker.date = date;
    picker.accessibilityLabel = title;
    [picker addTarget:self action:@selector(dateChanged:) forControlEvents:UIControlEventValueChanged];
    return picker;
}
- (void)dateChanged:(UIDatePicker *)picker {
    if ([self.from.date compare:self.through.date] == NSOrderedDescending) {
        if (picker == self.from) self.through.date = picker.date;
        else self.from.date = picker.date;
    }
    [self loadStats];
}
- (void)plot:(NSString *)title labels:(NSArray *)labels bars:(NSArray *)bars leaders:(NSArray *)leaders sections:(NSMutableArray *)sections {
    if (!labels.count) return;
    SGStatsPlot *plot = [SGStatsPlot new];
    plot.labels = labels;
    plot.bars = bars;
    plot.leaders = leaders;
    plot.byTime = self.byTime;
    plot.accessibilityLabel = title;
    [plot.heightAnchor constraintEqualToConstant:leaders.count ? 144 : 90].active = YES;
    [plot showPointAtIndex:labels.count - 1];
    [self card:@[plot, plot.readout] title:title sections:sections];
}
- (void)parts:(NSArray<SGStatBucket *> *)parts unit:(NSCalendarUnit)unit plays:(BOOL)plays sections:(NSMutableArray *)sections {
    NSString *format = unit == NSCalendarUnitDay ? @"yMMMd" : unit == NSCalendarUnitMonth ? @"yMMM" : @"y";
    NSMutableArray *labels = [NSMutableArray array];
    NSMutableArray *bars = [NSMutableArray array];
    for (SGStatBucket *part in parts) {
        NSString *value = plays ? SGStatsPlays(part.plays) : SGStatsDuration(part.ms);
        [labels addObject:[NSString stringWithFormat:@"%@ · %@", dateText(part.start, self.calendar, format), value]];
        [bars addObject:plays ? @(part.plays) : @(part.ms)];
    }
    NSString *title = plays ? SGL(@"settings.stats.plays_over_time", @"Plays over time") :
        unit == NSCalendarUnitDay ? SGL(@"settings.stats.chart.by_day", @"Listening time by day") :
        unit == NSCalendarUnitMonth ? SGL(@"settings.stats.chart.by_month", @"Listening time by month") :
        SGL(@"settings.stats.chart.by_year", @"Listening time by year");
    [self plot:title labels:labels bars:bars leaders:nil sections:sections];
}
- (void)showOne:(SGOneStats *)one {
    self.cards = [NSMutableDictionary dictionary];
    NSMutableArray *rows = [NSMutableArray arrayWithObjects:
        total(SGL(@"settings.stats.row.plays", @"Plays"), SGStatsCount(one.plays), nil),
        total(SGL(@"settings.stats.row.listening_time", @"Listening time"), timeText(one.ms, one.plays), nil), nil];
    if (one.plays) {
        [rows addObject:total(SGL(@"settings.stats.first", @"First play"), dateText(one.first, self.calendar, @"yMMMdjm"), nil)];
        [rows addObject:total(SGL(@"settings.stats.last", @"Last play"), dateText(one.last, self.calendar, @"yMMMdjm"), nil)];
    }
    NSString *since = one.since ? [NSString stringWithFormat:SGL(@"settings.stats.since", @"History starts on %@."), dateText(one.since, self.calendar, @"yMMMd")] : nil;
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGNotedSection(one.detail, rows, since)];
    [self parts:one.parts unit:one.unit plays:YES sections:sections];
    if (one.tracks.count) {
        NSMutableArray *tracks = [NSMutableArray array];
        [one.tracks enumerateObjectsUsingBlock:^(SGStatEntry *entry, NSUInteger i, BOOL *stop) {
            [tracks addObject:entryRow(entry, i, SGChartKindSongs, NO)];
        }];
        [sections addObject:SGSection(SGL(@"settings.stats.section.top_tracks", @"Top tracks"), tracks)];
    }
    [self updateIntro:one.name sections:sections];
}
- (void)showPeriod {
    self.cards = [NSMutableDictionary dictionary];
    NSMutableArray *sections = [NSMutableArray array];
    if (self.from) {
        UILabel *first = SGStatsLabel(SGPagePrimary()), *last = SGStatsLabel(SGPagePrimary());
        first.text = self.from.accessibilityLabel;
        last.text = self.through.accessibilityLabel;
        [self card:@[first, self.from, last, self.through] title:nil sections:sections];
    }
    SGStats *stats = self.stats;
    SGTimes *times = self.times;
    [sections addObject:SGSection(nil, @[
        total(SGL(@"settings.stats.row.listening_time", @"Listening time"), timeText(stats.ms, stats.plays),
              times.compared ? timeText(times.msBefore, times.playsBefore) : nil),
        total(SGL(@"settings.stats.row.plays", @"Plays"), SGStatsCount(stats.plays), times.compared ? SGStatsPlays(times.playsBefore) : nil)])];
    if (stats.ms) {
        [self parts:times.parts unit:times.unit plays:NO sections:sections];
        NSMutableArray *hours = [NSMutableArray array], *weekdays = [NSMutableArray array], *bars = [NSMutableArray array];
        NSDateFormatter *clock = SGStatsDateFormatter(self.calendar, @"j");
        clock.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        for (NSUInteger i = 0; i < times.hours.count; i++) {
            NSString *hour = [clock stringFromDate:[NSDate dateWithTimeIntervalSince1970:i * 3600]];
            [hours addObject:[NSString stringWithFormat:@"%@ · %@", hour, SGStatsDuration(times.hours[i].longLongValue)]];
        }
        for (NSUInteger i = 0; i < times.weekdays.count; i++) {
            NSUInteger j = (i + self.calendar.firstWeekday - 1) % 7;
            [bars addObject:times.weekdays[j]];
            [weekdays addObject:[NSString stringWithFormat:@"%@ · %@", clock.weekdaySymbols[j], SGStatsDuration(times.weekdays[j].longLongValue)]];
        }
        [self plot:SGL(@"settings.stats.row.by_hour", @"By hour of day") labels:hours bars:times.hours leaders:nil sections:sections];
        [self plot:SGL(@"settings.stats.weekdays", @"Average listening time by weekday") labels:weekdays bars:bars leaders:nil sections:sections];
    }
    if (stats.plays) {
        __weak SGStatsDetailPage *weak = self;
        NSArray *lists = @[SGL(@"settings.stats.section.top_tracks", @"Top tracks"), SGL(@"settings.stats.section.top_artists", @"Top artists"),
                           SGL(@"settings.stats.section.top_albums", @"Top albums")];
        NSArray *orders = @[SGL(@"settings.stats.row.plays", @"Plays"), SGL(@"settings.stats.row.listening_time", @"Listening time")];
        SGModRow *list = SGMenuRow(SGL(@"settings.stats.list", @"Top list"), lists, ^NSString *{ return lists[weak.kind]; }, ^(NSInteger index) {
            weak.kind = (SGChartKind)index;
            [weak showPeriod];
        });
        SGModRow *sort = SGMenuRow(SGL(@"settings.stats.sort", @"Sort by"), orders, ^NSString *{ return orders[weak.byTime]; }, ^(NSInteger index) {
            weak.byTime = index != 0;
            [weak loadStats];
        });
        [sections addObject:SGSection(nil, @[list, sort])];
        NSArray *entries = @[stats.tracks, stats.artists, stats.albums][self.kind];
        if (stats.days.count && entries.count) {
            NSMutableArray *labels = [NSMutableArray array];
            for (NSNumber *day in stats.days) [labels addObject:dateText(day.longLongValue, self.calendar, @"yMMMd")];
            [self plot:SGL(@"settings.stats.ranks", @"Rank changes") labels:labels bars:nil
               leaders:[entries subarrayWithRange:NSMakeRange(0, MIN(entries.count, seriesColors().count))] sections:sections];
        } else if (stats.daysFrom) {
            NSString *date = dateText(stats.daysFrom, self.calendar, @"yMMMd");
            [sections addObject:SGSection(SGL(@"settings.stats.ranks", @"Rank changes"),
                @[SGStatRow([NSString stringWithFormat:SGL(@"settings.stats.ranks.from", @"Available from %@."), date], nil)])];
        }
        NSMutableArray *rows = [NSMutableArray array];
        [entries enumerateObjectsUsingBlock:^(SGStatEntry *entry, NSUInteger i, BOOL *stop) {
            [rows addObject:entryRow(entry, i, self.kind, self.byTime)];
        }];
        if (!rows.count) [rows addObject:SGStatRow(SGL(@"settings.stats.empty", @"Nothing yet"), nil)];
        [sections addObject:SGSection(lists[self.kind], rows)];
    }
    [self updateIntro:nil sections:sections];
}
- (void)loadStats {
    NSUInteger generation = ++self.generation;
    NSCalendar *calendar = self.calendar = [NSCalendar.currentCalendar copy];
    int64_t now = (int64_t)NSDate.date.timeIntervalSince1970;
    NSInteger days = self.days;
    if (days < 0 && !self.from) {
        self.from = [self picker:SGL(@"settings.stats.from", @"From") date:[NSDate dateWithTimeIntervalSince1970:SGSpanOfPastDays(7, now, calendar).from]];
        self.through = [self picker:SGL(@"settings.stats.through", @"Through") date:NSDate.date];
    }
    SGSpan span = days < 0 ? SGSpanOfDays((int64_t)self.from.date.timeIntervalSince1970, (int64_t)self.through.date.timeIntervalSince1970, calendar)
                          : SGSpanOfPastDays(days, now, calendar);
    NSString *name = self.name, *artist = self.artist, *uri = self.uri;
    BOOL byTime = self.byTime;
    SGChartKind kind = self.kind;
    __weak SGStatsDetailPage *weak = self;
    SGListeningRead(^(NSArray<SGPlay *> *plays) {
        if (weak.generation != generation) return;
        if (!plays) {
            weak.cards = nil;
            [weak updateIntro:nil sections:@[SGSection(nil, @[SGStatRow(SGL(@"settings.stats.error.load", @"Could not load history"), nil)])]];
            return;
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            SGOneStats *one = name ? SGStatsOfOne(plays, kind, uri, name, artist, now, calendar) : nil;
            SGStats *stats = name ? nil : SGStatsOver(plays, days, span, now, 25, byTime);
            SGTimes *times = name ? nil : SGTimesOver(plays, span, now, calendar);
            dispatch_async(dispatch_get_main_queue(), ^{
                SGStatsDetailPage *page = weak;
                if (page.generation != generation) return;
                if (one) [page showOne:one];
                else {
                    page.stats = stats;
                    page.times = times;
                    [page showPeriod];
                }
            });
        });
    });
}
@end

static SGStatsDetailPage *detailPage(NSString *title) {
    return [[SGStatsDetailPage alloc] initWithTitle:title intro:nil
        sections:@[SGSection(nil, @[SGStatRow(SGL(@"settings.stats.status.loading", @"Loading…"), nil)])] footer:nil];
}

UIViewController *SGStatsPeriodPage(NSString *title, NSInteger days) {
    SGStatsDetailPage *page = detailPage(title);
    page.days = days;
    return page;
}

UIViewController *SGStatsOnePage(SGChartKind kind, NSString *uri, NSString *name, NSString *artist) {
    SGStatsDetailPage *page = detailPage(SGL(@"settings.stats.one", @"Your plays"));
    page.kind = kind;
    page.uri = uri;
    page.name = name;
    page.artist = artist;
    return page;
}
