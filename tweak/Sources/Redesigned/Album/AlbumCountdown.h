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

static inline NSDate *SGRReleaseDay(NSString *iso) {
    if (iso.length != 10 || [iso rangeOfString:@"^[0-9]{4}-[0-9]{2}-[0-9]{2}$" options:NSRegularExpressionSearch].location == NSNotFound) return nil;
    return SGRAlbumReleaseDate(@{@"year":@([iso substringToIndex:4].integerValue),
                                 @"month":@([iso substringWithRange:NSMakeRange(5, 2)].integerValue),
                                 @"day":@([iso substringFromIndex:8].integerValue)});
}

static inline NSInteger SGRReleaseDaysUntil(NSString *iso, NSDate *now) {
    NSDate *date = SGRReleaseDay(iso);
    if (!date || [date compare:now] != NSOrderedDescending) return 0;
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    return [calendar components:NSCalendarUnitDay fromDate:[calendar startOfDayForDate:now] toDate:date options:0].day;
}

static inline NSDate *SGRAlbumLabelDate(NSString *text, NSDate *after) {
    static NSRegularExpression *dates;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dates = [NSRegularExpression regularExpressionWithPattern:
            @"(?<!\\d)\\d{4}(?:년\\s*\\d{1,2}월\\s*\\d{1,2}일|年\\s*\\d{1,2}月\\s*\\d{1,2}日)(?!\\d)"
             "|(?<![\\p{L}\\d])(?:\\d{4}-\\d{2}-\\d{2}(?:T\\d{2}:\\d{2}:\\d{2}(?:\\.\\d+)?(?:Z|[+-]\\d{2}:?\\d{2}))?"
             "|\\d{4}\\.\\s*\\d{1,2}\\.\\s*\\d{1,2}\\.?|\\d{1,2}\\.\\s*\\d{1,2}\\.\\s*\\d{4}"
             "|\\p{L}+ \\d{1,2}, \\d{4}|\\d{1,2}\\.?\\s+(?:de\\s+)?[\\p{L}\\p{M}]+\\.?\\s+(?:de\\s+)?\\d{4})(?![\\p{L}\\d])"
            options:0 error:nil];
    });
    for (NSTextCheckingResult *match in [dates matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSString *part = [text substringWithRange:match.range];
        NSDate *date;
        if (part.length > 10 && [part characterAtIndex:10] == 'T' && [part characterAtIndex:4] == '-') date = SGRAlbumReleaseDate(part);
        else if ([part containsString:@"-"]) date = SGRReleaseDay(part);
        else if ([part rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location == NSNotFound ||
                 [part containsString:@"年"] || [part containsString:@"년"]) {
            NSArray *numbers = [[part componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet]
                filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
            BOOL first = [numbers.firstObject length] == 4;
            date = SGRAlbumReleaseDate(@{@"year":@([numbers[first ? 0 : 2] integerValue]),
                                         @"month":@([numbers[1] integerValue]), @"day":@([numbers[first ? 2 : 0] integerValue])});
        } else {
            NSDateFormatter *reader = [NSDateFormatter new];
            NSString *format = [part containsString:@","] ? @"MMMM d, yyyy" :
                [part containsString:@" de "] ? @"d 'de' MMMM 'de' yyyy" :
                [part rangeOfString:@"^\\d+\\." options:NSRegularExpressionSearch].location == 0 ? @"d. MMMM yyyy" : @"d MMMM yyyy";
            for (NSString *locale in @[NSLocale.currentLocale.localeIdentifier, @"en_US_POSIX", @"es", @"fr", @"it", @"cs", @"ru", @"uk"]) {
                reader.locale = [NSLocale localeWithLocaleIdentifier:locale];
                reader.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
                reader.dateFormat = format;
                NSDate *candidate = [reader dateFromString:part];
                if (!candidate) continue;
                if ([[reader stringFromDate:candidate] caseInsensitiveCompare:part] != NSOrderedSame) {
                    reader.dateFormat = [format stringByReplacingOccurrencesOfString:@"MMMM" withString:@"MMM"];
                    if ([[reader stringFromDate:candidate] caseInsensitiveCompare:part] != NSOrderedSame) continue;
                }
                date = candidate;
                break;
            }
        }
        if ([date compare:after] == NSOrderedDescending) return date;
    }
    // Keep the full localized date round-trip for Spotify's other locales.
    NSDateFormatter *reader = [NSDateFormatter new];
    reader.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    for (NSString *format in @[@"yMd", @"yMMMd", @"yMMMMd"]) {
        [reader setLocalizedDateFormatFromTemplate:format];
        NSDate *date = [reader dateFromString:text];
        if ([date compare:after] == NSOrderedDescending && [[reader stringFromDate:date] isEqual:text]) return date;
    }
    return nil;
}

@class UIView;
void SGRAlbumCountdownUpdate(UIView *page, UIView *headerItem, NSString *uri, NSArray<NSString *> *metadata, NSDate *release);
void SGRAlbumPrereleaseUpdate(UIView *header, UIView *row);
