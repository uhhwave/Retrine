#import "Core/SGCore.h"
#import "AdBlock.h"
#import "Protobuf.h"

// Collapsing many previews to zero height makes Spotify build cells before their data is ready.
static BOOL hidesPreviews(void) {
    return SGHomeHidesPreviews() || SGRHomeHidesPreviews();
}

BOOL SGHomeHidesFeedSections(NSURL *url) {
    NSString *path = url.path.lowercaseString;
    return [path containsString:@"/casita/v1/home/"] && ![path hasSuffix:@"/music-following-chip"] && hidesPreviews();
}

BOOL SGHomeCheckSavedFeeds(void) {
    NSString *key = @"spotifyglass.home.savedWithoutPreviews";
    SGMigrateKey(@"spotifyglass.redesign.home.savedWithoutPreviews", key);
    BOOL without = hidesPreviews();
    if (SGHidden(key) == without) return without;
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *caches = [manager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    if (!caches) return without;
    NSError *error = nil;
    if ([manager removeItemAtURL:[caches URLByAppendingPathComponent:@"home-response-cache"] error:&error]
        || ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileNoSuchFileError))
        SGSetEnabled(key, without);
    else SGLog(@"home: saved feed removal failed (%ld)", (long)error.code);
    return without;
}

BOOL SGHomeHidesFeedSection(NSData *section) {
    const uint32_t kPreview = 4, kMusicPreview = 6;
    for (SGPBField *field in SGPBParse(section)) {
        if (field.wire != 2 || (field.number != kPreview && field.number != kMusicPreview)) continue;
        return [field.payload rangeOfData:[@"37i9dQZF1EYkqdzj48dyYq" dataUsingEncoding:NSUTF8StringEncoding]
                                  options:0 range:NSMakeRange(0, field.payload.length)].location == NSNotFound;
    }
    return NO;
}
