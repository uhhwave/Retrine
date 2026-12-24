#import <objc/runtime.h>
#import "Core/SGViewTree.h"
#import "Core/SGLog.h"

typedef NS_ENUM(NSInteger, SGRDownloadState) {
    SGRDownloadNone,
    SGRDownloadWaiting,
    SGRDownloadDownloading,
    SGRDownloadDownloaded,
    SGRDownloadError,
};

static NSString *const SGGranularDownloadPrefix = @"DownloadButton.Granular.";
static NSString *const SGPlainDownloadPrefix = @"Components.UI.DownloadButton";

// The Encore object behind the button: the target of the button's own action (-performAction).
static inline id SGControlOwner(UIView *button, NSString *kind) {
    if (![button isKindOfClass:UIControl.class]) return nil;
    for (id target in ((UIControl *)button).allTargets) {
        if ([NSStringFromClass(object_getClass(target)) containsString:kind]) return target;
    }
    return nil;
}

static inline const uint8_t *SGControlPropertyBytes(id object, const char *name, size_t length) {
    if (!object) return NULL;
    Class cls = object_getClass(object);
    Ivar ivar = class_getInstanceVariable(cls, name);
    if (!ivar) return NULL;
    ptrdiff_t offset = ivar_getOffset(ivar);
    if (offset <= 0 || (size_t)offset + length > class_getInstanceSize(cls)) return NULL;
    return (const uint8_t *)(__bridge void *)object + offset;
}

static inline BOOL SGDownloadStateFromIdentifier(NSString *identifier, SGRDownloadState *state) {
    NSDictionary<NSString *, NSNumber *> *states = @{
        @"None": @(SGRDownloadNone), @"Waiting": @(SGRDownloadWaiting), @"Downloading": @(SGRDownloadDownloading),
        @"Downloaded": @(SGRDownloadDownloaded), @"Error": @(SGRDownloadError),
    };
    NSNumber *found = states[[identifier substringFromIndex:SGGranularDownloadPrefix.length]];
    if (!found) return NO;
    *state = found.integerValue;
    return YES;
}

// Main thread. Progress is 0...1, or -1 for an endless download or unreadable progress.
static inline BOOL SGRReadDownload(UIView *source, SGRDownloadState *state, CGFloat *progress) {
    __block BOOL plain = NO;
    UIView *button = SGFirstView(source, ^BOOL(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        if ([identifier hasPrefix:SGGranularDownloadPrefix]) return YES;
        plain = [identifier hasPrefix:SGPlainDownloadPrefix];
        return plain;
    });
    if (!button) return NO;
    SGRDownloadState said = SGRDownloadNone;
    BOOL named = !plain && SGDownloadStateFromIdentifier(button.accessibilityIdentifier, &said);

    // Swift enum without payloads, one byte; progress is an optional 8 byte number then a byte
    // that is 1 when absent. The plain button on an artist's liked songs has no progress.
    id owner = SGControlOwner(button, plain ? @"DownloadButton" : @"GranularDownloadButton");
    const uint8_t *current = SGControlPropertyBytes(owner, plain ? "currentStatus" : "currentState", 1);
    const uint8_t *stored = plain ? NULL : SGControlPropertyBytes(owner, "progress", 9);
    BOOL modelled = current && *current <= (plain ? 3 : 5);
    static const SGRDownloadState fromModel[] = {
        SGRDownloadNone, SGRDownloadWaiting, SGRDownloadDownloading, SGRDownloadWaiting, SGRDownloadDownloaded, SGRDownloadError,
    };
    static const SGRDownloadState fromPlainModel[] = {
        SGRDownloadNone, SGRDownloadWaiting, SGRDownloadDownloading, SGRDownloadDownloaded,
    };
    SGRDownloadState modelState = modelled ? (plain ? fromPlainModel : fromModel)[*current] : SGRDownloadNone;
    SGRDownloadState result = modelled ? modelState : said;
    if (!modelled && !named) return NO;

    CGFloat value = -1;
    if (result == SGRDownloadDownloading && stored && stored[8] == 0) {
        double raw;
        memcpy(&raw, stored, sizeof raw);
        if (isfinite(raw) && raw > 1.0001 && raw <= 100) raw /= 100;
        if (isfinite(raw) && raw >= 0 && raw <= 1.0001) value = MIN(1, raw);
    }
    if (result == SGRDownloadDownloading && value < 0) result = SGRDownloadWaiting;

    static NSMutableSet<NSString *> *logged;
    NSString *mark = [NSString stringWithFormat:@"%@ %d %d", button.accessibilityIdentifier, current ? *current : -1, stored != NULL];
    if (SGLogFirst(&logged, mark)) {
        SGLog(@"redesign kit: download %@, model %@ state %d progress %@, label \"%@\" value \"%@\"",
              button.accessibilityIdentifier, owner ? NSStringFromClass(object_getClass(owner)) : @"missing",
              current ? *current : -1, stored ? (stored[8] == 0 ? @"set" : @"none") : @"unreadable",
              button.accessibilityLabel, button.accessibilityValue);
    }
    if (modelled && named && modelState != said && !(modelState == SGRDownloadWaiting && said == SGRDownloadDownloading)) {
        static NSMutableSet<NSString *> *disagreed;
        if (SGLogFirst(&disagreed, mark)) {
            SGLog(@"redesign kit: download model says %d where the identifier says %@, the model wins", *current,
                  button.accessibilityIdentifier);
        }
    }
    if (state) *state = result;
    if (progress) *progress = value;
    return YES;
}
