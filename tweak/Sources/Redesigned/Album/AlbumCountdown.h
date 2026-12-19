#import <Foundation/Foundation.h>

// The Spotify track index also builds in Foundation-only clients. A date without
// a time denotes the listener's local release day, not midnight UTC.
static inline NSDate *SGRAlbumReleaseDate(id date) {
    if ([date isKindOfClass:NSString.class]) {
        NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
        if ([date containsString:@"."]) iso.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
        return [iso dateFromString:date];
    }
    if (![date isKindOfClass:NSDictionary.class]) return nil;
    NSDateComponents *parts = [NSDateComponents new];
    if ((!date[@"hour"] && date[@"minute"]) || (!date[@"minute"] && date[@"second"])) return nil;
    NSArray *keys = @[@"year", @"month", @"day", @"hour", @"minute", @"second"];
    const NSCalendarUnit units[] = {NSCalendarUnitYear, NSCalendarUnitMonth, NSCalendarUnitDay,
                                    NSCalendarUnitHour, NSCalendarUnitMinute, NSCalendarUnitSecond};
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSString *key = keys[i];
        NSNumber *value = date[key];
        if (!value && i >= 3) break;
        if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
            value.doubleValue != value.integerValue || value.integerValue < 0 || value.integerValue > 9999) return nil;
        [parts setValue:value.integerValue forComponent:units[i]];
    }
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    return parts.year > 0 && [parts isValidDateInCalendar:calendar] ? [calendar dateFromComponents:parts] : nil;
}

@class UIView;
void SGRAlbumCountdownUpdate(UIView *page, UIView *headerItem, NSString *uri, NSArray<NSString *> *metadata, NSDate *release);
void SGRAlbumPrereleaseUpdate(UIView *header, UIView *row);
