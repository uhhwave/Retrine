#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "App/About/About.h"
#import "Settings/SGPageStyle.h"

// Launches share only this temporary preferences file, not the observer or the pending sheet.
static NSString *prefsPath;
@interface TestDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (NSString *)stringForKey:(NSString *)key;
- (void)setObject:(id)value forKey:(NSString *)key;
@end
@implementation TestDefaults
+ (instancetype)standardUserDefaults { return [self new]; }
- (NSString *)stringForKey:(NSString *)key { return [NSDictionary dictionaryWithContentsOfFile:prefsPath][key]; }
- (void)setObject:(id)value forKey:(NSString *)key {
    HARNESS_CHECK(([@{key: value} writeToFile:prefsPath atomically:YES]));
}
@end

static dispatch_semaphore_t profileLookup;
static NSString *profilePath;
@interface FixtureBundle : NSBundle
@end
@implementation FixtureBundle
+ (NSBundle *)mainBundle { return profileLookup ? [self new] : NSBundle.mainBundle; }
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext {
    HARNESS_CHECK(!NSThread.isMainThread);
    HARNESS_CHECK([name isEqual:@"embedded"] && [ext isEqual:@"mobileprovision"]);
    dispatch_semaphore_signal(profileLookup);
    return profilePath;
}
@end

#define SG_SIGNING_HARNESS 1
#define NSUserDefaults TestDefaults
#define NSBundle FixtureBundle
#define dispatch_after(when, queue, block) (block)()
#import "App/About/Signing.m"

static BOOL tour, presented;
@interface Presenter : UIViewController
@end
@implementation Presenter
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    HARNESS_CHECK([vc isKindOfClass:UIAlertController.class]);
    presented = YES;
    if (completion) completion();
}
@end
UIViewController *SGTopController(void) { return [Presenter new]; }
NSString *SGSigningAppIdentifier(void) { return @"paid.profile.id"; }
BOOL SGOnboardingShowing(void) { return tour; }
NSString *SGL(NSString *key, NSString *english) { return english; }
NSString *const SGRepoURL = nil;
void SGOpenURL(NSString *url) {}
SGModRow *SGWarningRow(NSString *title, NSString *subtitle, void (^action)(void)) { return nil; }
@implementation SGModRow
@end
SGModRow *SGStatRow(NSString *title, NSString *(^value)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.value = value;
    return row;
}

static void checkRefreshed(SGModRow *row) {
    HARNESS_CHECK([row.title isEqual:@"Signed until"] && row.value);
    HARNESS_CHECK([row.value() isEqual:@"Refreshed"]);
    HARNESS_CHECK([row.subtitle containsString:@"before the refresh"]);
    HARNESS_CHECK([row.subtitle containsString:@"SideStore or AltStore"]);
}

static void checkExpiry(void) {
    const NSTimeInterval day = 86400;
    NSDate *end = [NSDate dateWithTimeIntervalSinceReferenceDate:365 * day];
    NSDate *week = [end dateByAddingTimeInterval:-7 * day];
    NSDate *year = [end dateByAddingTimeInterval:-365 * day];
    NSDate *before = [end dateByAddingTimeInterval:-1];
    NSDate *after = [end dateByAddingTimeInterval:1];
    HARNESS_CHECK(!signingExpiryRow(nil, nil, before));
    SGModRow *row = signingExpiryRow(week, end, before);
    NSDateFormatter *weekday = [NSDateFormatter new];
    [weekday setLocalizedDateFormatFromTemplate:@"EEEMMMd"];
    NSString *time = [NSDateFormatter localizedStringFromDate:end dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
    HARNESS_CHECK(row.value && [row.value() isEqual:[weekday stringFromDate:end]]);
    HARNESS_CHECK([row.subtitle containsString:time]);
    HARNESS_CHECK([row.subtitle containsString:@"SideStore or AltStore may not update this date"]);

    NSString *medium = [NSDateFormatter localizedStringFromDate:end dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle];
    for (NSDate *created in @[week, year]) {
        checkRefreshed(signingExpiryRow(created, end, end));
        checkRefreshed(signingExpiryRow(created, end, after));
    }
    checkRefreshed(signingExpiryRow(nil, end, after));
    row = signingExpiryRow(year, end, before);
    HARNESS_CHECK(row.value && [row.value() isEqual:medium] && !row.subtitle);
    row = signingExpiryRow(nil, end, before);
    HARNESS_CHECK(row.value && [row.value() isEqual:medium] && !row.subtitle);
}

static void checkWidths(void) {
    NSString *bundle = [@(__FILE__).stringByDeletingLastPathComponent stringByAppendingPathComponent:
                        @"../../tweak/layout/Library/Application Support/Retrine.bundle"];
    NSDictionary *attributes = @{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleBody]};
    const CGFloat compactWidth = 320, margin = 32, gap = 12, valueLimit = 170;
    NSUInteger locales = 0;
    for (NSString *dir in [NSFileManager.defaultManager contentsOfDirectoryAtPath:bundle error:NULL]) {
        if (![dir.pathExtension isEqual:@"lproj"]) continue;
        NSString *path = [[bundle stringByAppendingPathComponent:dir] stringByAppendingPathComponent:@"Localizable.strings"];
        NSDictionary *strings = [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] propertyListFromStringsFileFormat];
        NSString *title = strings[@"settings.signing.signed_until.title"];
        NSString *value = strings[@"settings.signing.signed_until.refreshed"];
        HARNESS_CHECK(title.length && value.length);
        CGFloat left = ceil([title sizeWithAttributes:attributes].width);
        CGFloat right = ceil([value sizeWithAttributes:attributes].width);
        if (right >= valueLimit || left + gap + right > compactWidth - 2 * margin)
            HARNESS_FAIL(@"%@: title %.0f pt, value %.0f pt", dir, left, right);
        locales++;
    }
    HARNESS_CHECK(locales == 11);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 3);
        NSString *launch = @(argv[1]);
        if ([launch isEqual:@"warm"]) {
            profilePath = @(argv[2]);
            NSDate *end = [NSDate dateWithTimeIntervalSince1970:7 * 86400];
            HARNESS_CHECK(([@{@"CreationDate": [NSDate dateWithTimeIntervalSince1970:0], @"ExpirationDate": end}
                writeToFile:profilePath atomically:YES]));
            profileLookup = dispatch_semaphore_create(0);
            SGWarmSigningProfile();
            HARNESS_CHECK(dispatch_semaphore_wait(profileLookup, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
            HARNESS_CHECK(SGSigningWeekLong());
            HARNESS_CHECK([NSFileManager.defaultManager removeItemAtPath:profilePath error:NULL]);
            checkRefreshed(SGSigningExpiryRow());
            checkExpiry();
            checkWidths();
            return 0;
        }
        prefsPath = @(argv[2]);
        tour = [launch isEqualToString:@"tour"];
        SGCheckSigningOnce();
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        if (presented != [launch isEqualToString:@"after-restart"])
            HARNESS_FAIL(@"%@: signing sheet %@", launch, presented ? @"unexpected" : @"missing");
        // Restart exits without the tour dismissal callback.
    }
    return 0;
}
