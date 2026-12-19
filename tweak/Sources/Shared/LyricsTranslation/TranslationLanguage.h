#import <Foundation/Foundation.h>

@interface SGTranslationLanguage : NSObject
+ (void)analyze:(NSArray<NSString *> *)texts target:(NSString *)target foreign:(BOOL)foreign
       detected:(NSString *)detected done:(void (^)(BOOL foreign, NSString *detected))done;
@end
