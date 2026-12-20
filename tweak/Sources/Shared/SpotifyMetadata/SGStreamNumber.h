#import <Foundation/Foundation.h>

static inline NSString *SGStreamNumber(NSNumber *plays) {
    if (!plays) return nil;
    static NSNumberFormatter *formatter;
    if (!formatter) {
        formatter = [NSNumberFormatter new];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
        formatter.locale = NSLocale.autoupdatingCurrentLocale;
    }
    return [formatter stringFromNumber:plays];
}
