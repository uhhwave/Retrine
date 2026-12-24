#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGRRadioFilter) {
    SGRRadioAll,
    SGRRadioChill, SGRRadioFocus, SGRRadioEnergy, SGRRadioSleep,
    SGRRadioElectronic, SGRRadioIndie, SGRRadioJazz, SGRRadioClassical,
    SGRRadioHipHop, SGRRadioLoFi, SGRRadioRock, SGRRadioPop, SGRRadioWorld, SGRRadioAmbient,
    SGRRadioFilterCount
};

@interface SGRStation : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) SGRRadioFilter genre, mood;
@property (nonatomic, readonly) NSArray<NSURL *> *streams;
@end

NSArray<SGRStation *> *SGRStations(SGRRadioFilter filter);
