#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGRRadioFilter) {
    SGRRadioAll,
    SGRRadioChill, SGRRadioFocus, SGRRadioEnergy, SGRRadioSleep,
    SGRRadioElectronic, SGRRadioIndie, SGRRadioJazz, SGRRadioClassical,
    SGRRadioHipHop, SGRRadioLoFi, SGRRadioRock, SGRRadioPop, SGRRadioWorld, SGRRadioAmbient,
    SGRRadioFilterCount
};

@interface SGRStation : NSObject
@property (nonatomic, readonly) NSString *stationID, *name, *countryCode, *region, *languageCode;
@property (nonatomic, readonly) NSURL *artworkURL;
@property (nonatomic, readonly) NSString *symbol;
@property (nonatomic, readonly) CGFloat hue;
@property (nonatomic, readonly) SGRRadioFilter genre, mood;
@property (nonatomic, readonly) NSArray<NSURL *> *streams;
- (instancetype)initWithID:(NSString *)stationID name:(NSString *)name country:(NSString *)country
                    region:(NSString *)region language:(NSString *)language genre:(SGRRadioFilter)genre
                      mood:(SGRRadioFilter)mood streams:(NSArray<NSURL *> *)streams artwork:(NSURL *)artwork;
@end

@interface SGRRadioQuery : NSObject
@property (nonatomic, copy) NSString *country, *region, *language, *search;
@property (nonatomic) BOOL local;
@property (nonatomic) SGRRadioFilter filter;
@property (nonatomic, readonly) NSString *localCountry;
- (instancetype)initWithLocale:(NSLocale *)locale preferredLanguage:(NSString *)language;
- (NSArray<SGRStation *> *)matches:(NSArray<SGRStation *> *)stations;
@end

NSArray<SGRStation *> *SGRStations(SGRRadioFilter filter);
