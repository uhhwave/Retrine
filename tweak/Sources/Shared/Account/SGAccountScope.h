#import <Foundation/Foundation.h>

extern NSNotificationName const SGAccountDidChange;

@interface SGAccountScope : NSObject
@property (nonatomic, readonly) NSString *key;
+ (instancetype)current;
@end
