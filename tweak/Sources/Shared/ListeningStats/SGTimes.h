#import "SGTopCharts.h"

SGSpan SGSpanOfPastDays(NSInteger days, int64_t now, NSCalendar *calendar);
SGSpan SGSpanOfDays(int64_t first, int64_t last, NSCalendar *calendar);
SGSpan SGSpanBefore(SGSpan span, int64_t now, NSCalendar *calendar);

@interface SGTimes : NSObject
@property (nonatomic) BOOL compared;
@property (nonatomic) NSUInteger playsBefore;
@property (nonatomic) int64_t msBefore;
@property (nonatomic, copy) NSArray<NSNumber *> *hours, *weekdays;
@property (nonatomic) NSCalendarUnit unit;
@property (nonatomic, copy) NSArray<SGStatBucket *> *parts;
@end

SGTimes *SGTimesOver(NSArray<SGPlay *> *plays, SGSpan span, int64_t now, NSCalendar *calendar);

@interface SGOneStats : SGStatEntry
@property (nonatomic) int64_t first, last, since;
@property (nonatomic) NSCalendarUnit unit;
@property (nonatomic, copy) NSArray<SGStatBucket *> *parts;
@property (nonatomic, copy) NSArray<SGStatEntry *> *tracks;
@end

SGOneStats *SGStatsOfOne(NSArray<SGPlay *> *plays, SGChartKind kind, NSString *uri, NSString *name,
                         NSString *artist, int64_t now, NSCalendar *calendar);
