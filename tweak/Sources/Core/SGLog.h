#import <Foundation/Foundation.h>
#import <os/log.h>

// Nested URLs can encode each colon more than once.
static inline NSString *SGLogLine(NSString *line) {
    if ([line containsString:@"?"]) {
        line = [line stringByReplacingOccurrencesOfString:@"\\b(?:spotify|retrine|vitrine|https?):[^\\s?]*\\?\\S*[^\\s,]"
                                                withString:@"(link)"
                                                   options:NSRegularExpressionSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, line.length)];
    }
    if (![line containsString:@"local"]) return line;
    return [line stringByReplacingOccurrencesOfString:@"spotify(:|%(25)*3[Aa])local(fileimage)?(:|%(25)*3[Aa])\\S+"
                                          withString:@"spotify:local:(file)"
                                             options:NSRegularExpressionSearch range:NSMakeRange(0, line.length)];
}

static inline NSString *SGLogName(NSString *uri, NSString *name) {
    return [uri hasPrefix:@"spotify:local:"] ? @"(file)" : name;
}

static inline NSString *SGErrorCode(NSError *error) {
    if (!error) return nil;
    NSError *under = error.userInfo[NSUnderlyingErrorKey];
    NSString *code = [NSString stringWithFormat:@"%@ %ld", error.domain, (long)error.code];
    return [under isKindOfClass:NSError.class] ? [code stringByAppendingFormat:@" (%@ %ld)", under.domain, (long)under.code] : code;
}

// %{public}s so idevicesyslog on the Mac sees the text instead of <private>.
#if SG_DRIVER
// A build with the phone driver (FLEX builds, SG_DRIVER in tweak/Makefile) also keeps the last lines in
// memory, for the driver's log and wait commands (Diagnostics/Driver.m).
#define SGLog(fmt, ...) do { \
    NSString *sg_log_line_ = SGLogLine([NSString stringWithFormat:(fmt), ##__VA_ARGS__]); \
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotifyglass] %{public}s", sg_log_line_.UTF8String); \
    SGLogRemember(sg_log_line_); \
} while (0)
void SGLogRemember(NSString *line);
// The remembered lines numbered after `after`, oldest first, each {seq, t (seconds since 1970), text}.
NSArray<NSDictionary *> *SGLogRecent(uint64_t after);
uint64_t SGLogLastSeq(void);
#else
#define SGLog(fmt, ...) os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotifyglass] %{public}s", SGLogLine([NSString stringWithFormat:(fmt), ##__VA_ARGS__]).UTF8String)
#endif

// Long dumps, split into numbered parts under the unified log's size cap.
void SGLogLong(NSString *tag, NSString *text);
// Main-thread only. Lazily creates the caller-owned set; inserts key and returns YES only the first time.
// Keep a separate set for each independent once-per-message domain.
BOOL SGLogFirst(NSMutableSet<NSString *> *__strong *logged, NSString *key);
// Keep fmt literal at the call site for compiler format checking; evaluate key exactly once.
#define SGLogOnce(logged, key, fmt) do { \
    NSString *sg_once_key_ = (key); \
    if (SGLogFirst((logged), sg_once_key_)) SGLog(fmt, sg_once_key_); \
} while (0)
// NSClassFromString that asks once for a name Spotify does not have: Swift looks through every type for one, about 2 ms
// each time. Used for a class that only some versions have and that is looked up more than once at launch. Main thread.
Class SGFindClass(NSString *name);
// Logs every class of the list that this Spotify does not have; a feature calls it from its %ctor. Main thread.
void SGRequireClasses(NSArray<NSString *> *names);
