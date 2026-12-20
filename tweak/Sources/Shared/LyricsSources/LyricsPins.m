#import "LyricsSourceState.h"
#import <errno.h>

static const NSUInteger kPinLimit = 500;
static NSMutableDictionary<NSString *, NSNumber *> *sg_pins;
// ALSong pins stored separately from LRCLIB's sg_pins, sharing sg_pins' lock and combined cap.
static NSMutableDictionary<NSString *, NSNumber *> *sg_alsongPins;
// A request, walk or pending callback owns its stamp and the stamp owns the
// canonical track key. With no reader there is no generation to remember.
static NSMapTable<NSString *, SGLyricsPinStamp *> *sg_pinGenerations;
// Main-owned, only outstanding preparations. Tokens distinguish overlapping choices for one track.
static NSMutableDictionary<NSString *, NSObject *> *sg_pinSelections;
NSNotificationName const SGLyricsPinDidChangeNotification = @"spotifyglass.lyrics.pinDidChange";

static NSNumber *positivePinNumber(id value) {
    if ([value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return nil;
    NSString *decimal = SGLyricsDecimalID(value);
    if (!decimal.length) return nil;
    errno = 0;
    char *end = NULL;
    long long parsed = strtoll(decimal.UTF8String, &end, 10);
    if (errno == ERANGE || !end || *end != '\0' || parsed <= 0) return nil;
    return @(parsed);
}

// Under sg_pins' lock: both pin stores as they stand.
static void savePins(void) {
    [NSUserDefaults.standardUserDefaults setObject:[sg_pins copy] forKey:SGKeyLyricsPins];
    [NSUserDefaults.standardUserDefaults setObject:[sg_alsongPins copy] forKey:SGKeyLyricsAlsongPins];
}

static void loadPins(void) {
    @synchronized (sg_pins) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [sg_pins removeAllObjects];
        [sg_alsongPins removeAllObjects];
        id stored = [defaults objectForKey:SGKeyLyricsPins];
        if ([stored isKindOfClass:NSDictionary.class]) {
            for (id track in stored) {
                if (sg_pins.count >= kPinLimit) break;
                NSNumber *pin = [stored[track] isKindOfClass:NSNumber.class] ? positivePinNumber(stored[track]) : nil;
                if ([track isKindOfClass:NSString.class] && [track length] && pin) sg_pins[track] = pin;
            }
        }
        id alsong = [defaults objectForKey:SGKeyLyricsAlsongPins];
        if ([alsong isKindOfClass:NSArray.class]) {
            // Migrate legacy array of ALSong track IDs out of SGKeyLyricsPins into its own dictionary.
            for (id track in alsong) {
                if ([track isKindOfClass:NSString.class] && sg_pins[track]) {
                    sg_alsongPins[track] = sg_pins[track];
                    [sg_pins removeObjectForKey:track];
                }
            }
            savePins();
        } else if ([alsong isKindOfClass:NSDictionary.class]) {
            BOOL splitChanged = NO;
            for (id track in alsong) {
                NSNumber *pin = [alsong[track] isKindOfClass:NSNumber.class] ? positivePinNumber(alsong[track]) : nil;
                if (![track isKindOfClass:NSString.class] || ![track length] || !pin) continue;
                if (sg_pins[track]) {
                    [sg_pins removeObjectForKey:track];
                    splitChanged = YES;
                } else if (sg_pins.count + sg_alsongPins.count >= kPinLimit) {
                    continue;
                }
                sg_alsongPins[track] = pin;
            }
            if (splitChanged) savePins();
        }
    }
}

void SGLyricsInitializePins(void) {
    sg_pins = [NSMutableDictionary dictionary];
    sg_alsongPins = [NSMutableDictionary dictionary];
    sg_pinGenerations = [NSMapTable weakToWeakObjectsMapTable];
    sg_pinSelections = [NSMutableDictionary dictionary];
    loadPins();
}

NSNumber *SGLyricsPinForTrack(NSString *trackID, BOOL *alsong) {
    if (!trackID) { if (alsong) *alsong = NO; return nil; }
    SGLyricsSourcesSetUp();
    @synchronized (sg_pins) {
        NSNumber *alsongPin = sg_alsongPins[trackID];
        if (alsong) *alsong = alsongPin != nil;
        return alsongPin ?: sg_pins[trackID];
    }
}

BOOL SGLyricsPinIsAlsong(NSString *trackID) {
    BOOL alsong;
    SGLyricsPinForTrack(trackID, &alsong);
    return alsong;
}

NSNumber *SGLyricsPinnedID(NSString *trackID) {
    return SGLyricsPinForTrack(trackID, NULL);
}

SGLyricsPinStamp *SGLyricsPinGeneration(NSString *trackID) {
    if (!trackID) return nil;
    SGLyricsSourcesSetUp();
    @synchronized (sg_pins) {
        SGLyricsPinStamp *stamp = [sg_pinGenerations objectForKey:trackID];
        if (!stamp) {
            stamp = @[[trackID copy], NSUUID.UUID.UUIDString];
            [sg_pinGenerations removeObjectForKey:trackID];
            [sg_pinGenerations setObject:stamp forKey:stamp.firstObject];
        }
        return stamp;
    }
}

void SGLyricsInvalidateDelivery(NSString *trackID) {
    if (!trackID.length) return;
    SGLyricsSourcesSetUp();
    SGLyricsRetire(trackID);
    @synchronized (sg_pins) {
        [sg_pinGenerations removeObjectForKey:trackID];
    }
}

void SGLyricsRemovePin(NSString *trackID) {
    @synchronized (sg_pins) {
        [sg_pins removeObjectForKey:trackID];
        [sg_alsongPins removeObjectForKey:trackID];
        savePins();
    }
}

static BOOL pinResult(NSString *trackID, NSDictionary *record, SGLyricsResult *result, BOOL alsong) {
    if (!trackID.length || ![record isKindOfClass:NSDictionary.class]) return NO;
    // The menu may hand back its shaped entry or the raw record it carries.
    if ([record[@"record"] isKindOfClass:NSDictionary.class]) record = record[@"record"];
    id rawID = record[@"id"];
    NSNumber *identifier = [rawID isKindOfClass:NSNumber.class] ? positivePinNumber(rawID) : nil;
    if (!identifier) return NO;
    if (!result.instrumental && !result.karaokeLines.count) return NO;
    SGLyricsSourcesSetUp();
    SGLyricsRetire(trackID);
    SGLyricsDropChoice(trackID, SGLyricsChosenSource(trackID));
    @synchronized (sg_pins) {
        if (alsong) {
            [sg_pins removeObjectForKey:trackID];
            sg_alsongPins[trackID] = identifier;
        } else {
            [sg_alsongPins removeObjectForKey:trackID];
            sg_pins[trackID] = identifier;
        }
        while (sg_pins.count + sg_alsongPins.count > kPinLimit) {
            NSString *evict = nil;
            NSMutableDictionary *from = nil;
            for (NSString *other in sg_pins) {
                if (![other isEqualToString:trackID]) { evict = other; from = sg_pins; break; }
            }
            if (!evict) {
                for (NSString *other in sg_alsongPins) {
                    if (![other isEqualToString:trackID]) { evict = other; from = sg_alsongPins; break; }
                }
            }
            if (!evict) break;
            [from removeObjectForKey:evict];
        }
        savePins();
    }
    SGLyricsInstallPinnedAnswer(trackID, identifier, result);
    return YES;
}

void SGLyricsPickRecord(NSString *trackID, NSDictionary *record, BOOL (^current)(void), void (^done)(BOOL)) {
    if (!trackID.length || ![record isKindOfClass:NSDictionary.class]) { done(NO); return; }
    SGLyricsSourcesSetUp();
    trackID = [trackID copy];
    record = [record[@"record"] isKindOfClass:NSDictionary.class] ? record[@"record"] : record;
    record = [record copy];
    NSObject *selection = [NSObject new];
    sg_pinSelections[trackID] = selection;
    SGLyricsPinStamp *generation = SGLyricsPinGeneration(trackID);
    SGLyricsTransform(^id { return SGLrcLibRecordResult(record); }, ^(SGLyricsResult *result) {
        BOOL latest = sg_pinSelections[trackID] == selection;
        if (latest) [sg_pinSelections removeObjectForKey:trackID];
        BOOL valid = latest && [generation isEqual:SGLyricsPinGeneration(trackID)] && (!current || current());
        done(valid && pinResult(trackID, record, result, NO));
    });
}

void SGLyricsPickAlsong(NSString *trackID, NSString *identifier, BOOL (^current)(void), void (^done)(BOOL)) {
    NSString *decimal = [identifier isKindOfClass:NSString.class] ? SGLyricsDecimalID(identifier) : nil;
    NSNumber *pin = decimal ? positivePinNumber(decimal) : nil;
    if (!trackID.length || !pin) { done(NO); return; }
    SGLyricsSourcesSetUp();
    trackID = [trackID copy];
    NSObject *selection = [NSObject new];
    sg_pinSelections[trackID] = selection;
    SGLyricsPinStamp *generation = SGLyricsPinGeneration(trackID);
    SGAlsongGetID(decimal, ^(SGLyricsResult *result) {
        BOOL latest = sg_pinSelections[trackID] == selection;
        if (latest) [sg_pinSelections removeObjectForKey:trackID];
        BOOL valid = latest && [generation isEqual:SGLyricsPinGeneration(trackID)] && (!current || current());
        done(valid && pinResult(trackID, @{@"id": pin}, result, YES));
    });
}
