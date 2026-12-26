#import "Core/SGCore.h"

%hook _TtC20AppRating_RateMeImpl30SPTRateMeServiceImplementation
- (void)load {
    SGLog(@"rating prompt: Spotify's controller not started");
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC20AppRating_RateMeImpl30SPTRateMeServiceImplementation"]);
}
