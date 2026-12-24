#import "RadioCatalog.h"

@implementation SGRStation
- (instancetype)initWithName:(NSString *)name genre:(SGRRadioFilter)genre mood:(SGRRadioFilter)mood
                     primary:(NSString *)primary alternate:(NSString *)alternate {
    if (!(self = [super init])) return nil;
    _name = name;
    _genre = genre;
    _mood = mood;
    NSURL *url = [NSURL URLWithString:primary];
    _streams = alternate ? @[url, [NSURL URLWithString:alternate]] : @[url];
    return self;
}
@end

static SGRStation *station(NSString *name, SGRRadioFilter genre, SGRRadioFilter mood, NSString *primary, NSString *alternate) {
    return [[SGRStation alloc] initWithName:name genre:genre mood:mood primary:primary alternate:alternate];
}

NSArray<SGRStation *> *SGRStations(SGRRadioFilter filter) {
    static NSArray<SGRStation *> *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        catalog = @[
            station(@"KEXP", SGRRadioIndie, SGRRadioEnergy,
                    @"https://kexp.streamguys1.com/kexp160.aac", @"https://kexp.streamguys1.com/kexp64.aac"),
            station(@"Ambient Modern", SGRRadioAmbient, SGRRadioChill,
                    @"https://radio.stereoscenic.com/mod-h", @"https://radio.stereoscenic.com/mod-s"),
            station(@"WWOZ New Orleans", SGRRadioJazz, SGRRadioChill,
                    @"https://wwoz-sc.streamguys1.com/wwoz-hi.mp3", @"https://wwoz-sc.streamguys1.com/wwoz-lo.mp3"),
            station(@"laut.fm · Lofi", SGRRadioLoFi, SGRRadioFocus, @"https://stream.laut.fm/lofi", nil),
            station(@"Radio Paradise · Rock", SGRRadioRock, SGRRadioEnergy,
                    @"https://stream.radioparadise.com/rock-128", @"https://stream.radioparadise.com/rock-320"),
            station(@"WQXR", SGRRadioClassical, SGRRadioFocus,
                    @"https://stream.wqxr.org/wqxr", @"https://stream.wqxr.org/wqxr.aac"),
            station(@"laut.fm · House", SGRRadioElectronic, SGRRadioEnergy, @"https://stream.laut.fm/house", nil),
            station(@"Radio Paradise · Global", SGRRadioWorld, SGRRadioChill,
                    @"https://stream.radioparadise.com/world-128", @"https://stream.radioparadise.com/world-320"),
            station(@"laut.fm · Hiphop", SGRRadioHipHop, SGRRadioEnergy, @"https://stream.laut.fm/hiphop", nil),
            station(@"Ambient Sleeping Pill", SGRRadioAmbient, SGRRadioSleep,
                    @"https://radio.stereoscenic.com/asp-h", @"https://radio.stereoscenic.com/asp-s"),
            station(@"laut.fm · Electropop", SGRRadioPop, SGRRadioEnergy, @"https://stream.laut.fm/electropop", nil),
            station(@"Radio Paradise · Mellow", SGRRadioRock, SGRRadioChill,
                    @"https://stream.radioparadise.com/mellow-128", @"https://stream.radioparadise.com/mellow-320"),
        ];
    });
    if (filter == SGRRadioAll) return catalog;
    NSMutableArray *matches = [NSMutableArray array];
    for (SGRStation *entry in catalog)
        if (entry.genre == filter || entry.mood == filter) [matches addObject:entry];
    return matches;
}
