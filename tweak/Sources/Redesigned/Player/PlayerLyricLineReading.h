#import <Foundation/Foundation.h>

@class SGKaraokeLine;
@interface SGRPlayerReadings : NSObject
+ (void)observe:(id)observer selector:(SEL)selector;
+ (SGKaraokeLine *)readingIn:(NSArray *)lines index:(NSInteger)index;
@end
