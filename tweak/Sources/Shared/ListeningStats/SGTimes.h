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

// The plays of one day, the last one heard first.
@interface SGPlayDay : NSObject
@property (nonatomic) int64_t start;   // the first second of the day
@property (nonatomic, copy) NSArray<SGPlay *> *plays;
@end

// Every play by the day it ended, the newest day first. The log is in the order plays came into it, an import's after those recorded.
NSArray<SGPlayDay *> *SGPlaysByDay(NSArray<SGPlay *> *plays, NSCalendar *calendar);
// The address of each song that has one in the log, by SGSongKey: the basic export's plays have none of their own.
NSDictionary<NSString *, NSString *> *SGSongAddresses(NSArray<SGPlay *> *plays);
NSString *SGSongKey(SGPlay *play);   // its title and artist, whatever the case
