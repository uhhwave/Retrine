#import "SGFileHash.h"

static inline BOOL SGIsFileName(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return NO;
    if ([value isEqualToString:@"."] || [value isEqualToString:@".."]) return NO;
    return [value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\0"]].location == NSNotFound;
}

static const NSUInteger SGFileNameBytes = 255;

static inline NSString *SGFileNameFor(NSString *address, NSString *ending, NSUInteger most) {
    NSString *name = [address stringByAppendingString:ending];
    if ([name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= most) return name;
    NSString *hash = SGDataSHA256([address dataUsingEncoding:NSUTF8StringEncoding]);
    return [hash stringByAppendingString:ending];
}
