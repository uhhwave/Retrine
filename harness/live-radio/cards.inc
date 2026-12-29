@interface SGRStationCard : NSObject
@property (nonatomic) SGRStation *station;
@property (nonatomic) NSArray *stations;
@property (nonatomic) BOOL attached;
@end

@implementation SGRStationCard
- (void)configure:(SGRStation *)station stations:(NSArray *)stations {
    self.station = station;
    self.stations = stations;
}
- (instancetype)initWithStation:(SGRStation *)station stations:(NSArray *)stations {
    if ((self = [super init])) [self configure:station stations:stations];
    return self;
}
- (void)removeFromSuperview { self.attached = NO; }
@end

@interface SGRRadioBrowser : NSObject
@end

@implementation SGRRadioBrowser {
    NSArray<SGRStationCard *> *_cards;
    __weak SGRRadioBrowser *_grid;
}
- (void)addSubview:(SGRStationCard *)card { card.attached = YES; }
#include "show-stations.inc"

- (void)checkSearch {
    _grid = self;
    SGRRadioQuery *query = [SGRRadioQuery new];
    NSArray *stations = SGRStations(SGRRadioAmbient);
    query.search = @"Ambient";
    [self showStations:[query matches:stations]];
    HARNESS_CHECK(_cards.count == 2);
    SGRStationCard *modern = [_cards.firstObject.station.name isEqual:@"Ambient Modern"] ? _cards.firstObject : _cards.lastObject;
    SGRStationCard *other = modern == _cards.firstObject ? _cards.lastObject : _cards.firstObject;
    for (NSString *text in @[@"Ambient M", @"Ambient Mo"]) {
        query.search = text;
        [self showStations:[query matches:stations]];
        HARNESS_CHECK(_cards.count == 1 && _cards.firstObject == modern && modern.attached && !other.attached);
        HARNESS_CHECK(modern.stations.count == 1 && modern.stations.firstObject == modern.station);
    }
    SGRStation *updated = [[SGRStation alloc] initWithID:modern.station.stationID name:@"Ambient Modern HD"
        country:@"US" region:@"" language:@"en" genre:SGRRadioAmbient mood:SGRRadioSleep streams:modern.station.streams artwork:nil];
    [self showStations:@[updated]];
    HARNESS_CHECK(_cards.firstObject == modern && modern.station == updated);
}
@end
