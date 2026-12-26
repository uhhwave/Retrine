#import "Shared/Account/SGAccountScope.h"

static NSString *lastTrackAccountKey = @"fixture-account";

@implementation SGAccountScope
+ (instancetype)current {
    static SGAccountScope *scope;
    if (!lastTrackAccountKey) return nil;
    if (![scope.key isEqual:lastTrackAccountKey]) {
        scope = [self new];
        scope->_key = lastTrackAccountKey;
    }
    return scope;
}
@end
