#import <Foundation/Foundation.h>

static inline NSTimeInterval SGRetryAfterSeconds(NSHTTPURLResponse *response, NSTimeInterval fallback) {
    NSString *value = [response valueForHTTPHeaderField:@"Retry-After"];
    if (!value.length) return fallback;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    long long seconds;
    if ([scanner scanLongLong:&seconds] && scanner.isAtEnd && seconds >= 0) return seconds;
    NSDateFormatter *format = NSDateFormatter.new;
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.dateFormat = @"EEE, dd MMM yyyy HH:mm:ss zzz";
    NSDate *date = [format dateFromString:value];
    return date ? date.timeIntervalSinceNow : fallback;
}
