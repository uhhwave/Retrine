#import "Sing.h"

static inline NSString *stagePartName(SGStagePlace place) {
    return @[@"voice", @"drums", @"bass", @"other", @"band"][place];
}

static inline NSString *spotKey(SGStagePlace place, BOOL angle) {
    if (place == SGStageVoice && !angle) return SGKeyStageVoiceDistance;
    return [NSString stringWithFormat:@"spotifyglass.sing.stage.%@.%@", stagePartName(place), angle ? @"angle" : @"distance"];
}

static inline NSString *spreadKey(SGStagePlace place) {
    return [NSString stringWithFormat:@"retrine.sing.stage.%@.spread", stagePartName(place)];
}

static inline NSString *gainKey(SGStagePlace place) {
    return [NSString stringWithFormat:@"retrine.sing.stage.%@.gain", stagePartName(place)];
}

static inline NSString *SGStagePresetKey(NSInteger slot) {
    return [NSString stringWithFormat:@"retrine.sing.stage.preset.%ld", (long)slot];
}

// A slot is a complete snapshot of these preferences, never an arbitrary defaults overlay.
static inline NSDictionary<NSString *, NSArray<NSNumber *> *> *SGStageLayoutRanges(void) {
    static NSDictionary *ranges;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *fields = [@{
            SGKeyStageVenue: @[@0, @(SGStageVenueCount - 1)], SGKeyStageWidth: @[@0, @200],
            SGKeyStageRoom: @[@0, @100], SGKeyStageReverb: @[@0, @100],
        } mutableCopy];
        for (int place = 0; place < SGStagePlaces; ++place) {
            fields[spotKey(place, YES)] = @[@-90, @90];
            fields[spotKey(place, NO)] = @[@(SGStageNearest), @(SGStageFarthest)];
            fields[spreadKey(place)] = fields[gainKey(place)] = @[@0, @2];
        }
        ranges = fields.copy;
    });
    return ranges;
}

static inline BOOL SGStageValidNumber(id value, double low, double high, BOOL integer) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double n = [value doubleValue];
    return isfinite(n) && n >= low && n <= high && (!integer || n == floor(n));
}

static inline BOOL SGStageValidField(NSString *key, id value) {
    NSArray<NSNumber *> *range = SGStageLayoutRanges()[key];
    return range && SGStageValidNumber(value, range.firstObject.doubleValue, range.lastObject.doubleValue, [key isEqual:SGKeyStageVenue]);
}

enum { kSGStageNameLimit = 48 };

static inline BOOL SGStageValidPreset(NSDictionary *preset) {
    if (![preset isKindOfClass:NSDictionary.class]) return NO;
    NSString *name = preset[@"name"];
    NSDictionary *fields = SGStageLayoutRanges();
    if (preset.count != fields.count + (name != nil)) return NO;
    if (name && (![name isKindOfClass:NSString.class] || !name.length || name.length > kSGStageNameLimit)) return NO;
    for (NSString *key in fields) if (!SGStageValidField(key, preset[key])) return NO;
    return YES;
}
