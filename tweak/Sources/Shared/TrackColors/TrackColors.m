#import "TrackColors.h"

NSNotificationName const SGTrackColorsChanged = @"spotifyglass.trackColors.changed";
const NSUInteger SGTrackColorsLimit = 500;
static NSDictionary *colors;

static NSUInteger recordCount(NSDictionary *snapshot) {
    return snapshot.count - (snapshot[SGTrackColorsGlobal] != nil);
}

BOOL SGTrackColorsValid(id snapshot) {
    if (![snapshot isKindOfClass:NSDictionary.class] || ![snapshot count] || recordCount(snapshot) > SGTrackColorsLimit) return NO;
    for (NSString *subject in snapshot) {
        if (![subject isEqual:SGTrackColorsGlobal] && ![SGTrackColorSubject(subject) isEqual:subject]) return NO;
        NSDictionary *record = snapshot[subject];
        if (![record isKindOfClass:NSDictionary.class] || !record.count) return NO;
        for (NSString *field in record) {
            if (![field isEqual:SGTrackColorTitle] && ![field isEqual:SGTrackColorArtist]) return NO;
            NSNumber *value = record[field];
            if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
                CFNumberIsFloatType((__bridge CFNumberRef)value) || value.doubleValue < 0 || value.doubleValue > 0xFFFFFF) return NO;
        }
    }
    return YES;
}

static void publish(NSDictionary *next) {
    if ([colors isEqual:next]) return;
    BOOL loaded = colors != nil;
    colors = [next copy];
    if (loaded) [NSNotificationCenter.defaultCenter postNotificationName:SGTrackColorsChanged object:nil];
}

void SGReloadTrackColors(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyTrackColors];
    if (!stored || SGTrackColorsValid(stored)) publish(stored ?: @{});
    else if (!colors) colors = @{};
}

NSDictionary *SGTrackColors(void) {
    if (!colors) SGReloadTrackColors();
    return colors;
}

NSNumber *SGTrackColorRGB(NSString *field, NSString *track, NSString *album) {
    NSDictionary *snapshot = SGTrackColors();
    return (track ? snapshot[track][field] : nil) ?: (album ? snapshot[album][field] : nil) ?: snapshot[SGTrackColorsGlobal][field];
}

BOOL SGTrackColorsFullFor(NSString *subject) {
    NSDictionary *snapshot = SGTrackColors();
    return ![subject isEqual:SGTrackColorsGlobal] && !snapshot[subject] && recordCount(snapshot) >= SGTrackColorsLimit;
}

BOOL SGSetTrackColor(NSString *subject, NSString *field, NSNumber *rgb) {
    NSMutableDictionary *next = [SGTrackColors() mutableCopy];
    NSMutableDictionary *record = [next[subject] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (field) record[field] = rgb;
    else [record removeAllObjects];
    next[subject] = record.count ? [record copy] : nil;
    if ([next isEqual:colors]) return YES;
    if (next.count && !SGTrackColorsValid(next)) return NO;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if (next.count) [store setObject:next forKey:SGKeyTrackColors];
    else [store removeObjectForKey:SGKeyTrackColors];
    publish(next);
    return YES;
}
