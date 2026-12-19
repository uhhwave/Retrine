#import "SGWGCore.h"
#import "SGWGImage.h"
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <string.h>

SGWGImageMatch SGWGMatchImage(const char *path) {
    if (!path) return (SGWGImageMatch){0};
    static dispatch_once_t once;
    static NSData *ownedName;
    static const void *bytes;
    static size_t length;
    dispatch_once(&once, ^{
        NSString *name = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleExecutable"];
        if ([name isKindOfClass:NSString.class]) ownedName = [name dataUsingEncoding:NSUTF8StringEncoding];
        bytes = ownedName.bytes;
        length = ownedName.length;
    });
    const char *slash = strrchr(path, '/');
    const char *name = slash ? slash + 1 : path;
    return (SGWGImageMatch){
        .main = !strcmp(name, "Spotify") || (length && strlen(name) == length && !memcmp(name, bytes, length)),
        .shared = !strcmp(name, "SpotifyShared"),
    };
}

static BOOL MatchesMetadata(NSString *value, NSString *recorded) {
    return [value isKindOfClass:NSString.class] && value.length &&
        [recorded isKindOfClass:NSString.class] && [value isEqualToString:recorded];
}

static BOOL ValidUUIDHex(NSString *value) {
    if (![value isKindOfClass:NSString.class] || value.length != 32) return NO;
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
    return [value rangeOfCharacterFromSet:hex.invertedSet].location == NSNotFound;
}

static SGWGAdmissionStatus InspectTarget(NSDictionary **outTarget) {
    if (outTarget) *outTarget = nil;
    id raw = [NSBundle.mainBundle objectForInfoDictionaryKey:SGWGBuildTargetEntry];
    if (!raw) return SGWGAdmissionMissingRecord;
    if (![raw isKindOfClass:NSDictionary.class]) return SGWGAdmissionMissingRecord;
    NSDictionary *target = raw;
    if (!MatchesMetadata([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"], target[@"version"]) ||
        !MatchesMetadata([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"], target[@"build"]) ||
        !ValidUUIDHex(target[@"main"]) || !ValidUUIDHex(target[@"shared"])) return SGWGAdmissionVersionMismatch;
    if (outTarget) *outTarget = target;
    return SGWGAdmissionOK;
}

BOOL SGWGIsSupportedVersion(void) { return InspectTarget(NULL) == SGWGAdmissionOK; }

SGWGAdmissionStatus SGWGInspectAdmission(void) {
#ifdef SGWG_TESTING
    NSString *build = NSProcessInfo.processInfo.environment[@"SGWG_TEST_APP_BUILD"] ?: @"919002269";
    return ([SGWGAppVersion() isEqualToString:@"9.1.90"] && [build isEqualToString:@"919002269"])
        ? SGWGAdmissionOK : SGWGAdmissionVersionMismatch;
#else
    NSDictionary *target = nil;
    SGWGAdmissionStatus status = InspectTarget(&target);
    if (status != SGWGAdmissionOK) return status;
    NSString *expectedMain = target[@"main"], *expectedShared = target[@"shared"];
    BOOL mainSeen = NO, sharedSeen = NO;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        SGWGImageMatch match = SGWGMatchImage(_dyld_get_image_name(i));
        if (!match.main && !match.shared) continue;
        const struct mach_header_64 *header = (const void *)_dyld_get_image_header(i);
        if (!header || header->magic != MH_MAGIC_64) return SGWGAdmissionImageUUIDMismatch;
        const uint8_t *cursor = (const uint8_t *)(header + 1), *end = cursor + header->sizeofcmds;
        NSString *uuid = nil;
        for (uint32_t j = 0; j < header->ncmds; j++) {
            if ((size_t)(end - cursor) < sizeof(struct load_command)) return SGWGAdmissionImageUUIDMismatch;
            const struct load_command *command = (const void *)cursor;
            if (command->cmdsize < sizeof(*command) || command->cmdsize > (size_t)(end - cursor)) return SGWGAdmissionImageUUIDMismatch;
            if (command->cmd == LC_UUID && command->cmdsize >= sizeof(struct uuid_command)) {
                NSUUID *value = [[NSUUID alloc] initWithUUIDBytes:((const struct uuid_command *)command)->uuid];
                uuid = [[value.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString];
            }
            cursor += command->cmdsize;
        }
        if (![uuid isEqualToString:match.main ? expectedMain : expectedShared]) return SGWGAdmissionImageUUIDMismatch;
        mainSeen |= match.main;
        sharedSeen |= match.shared;
    }
    return (mainSeen && sharedSeen) ? SGWGAdmissionOK : SGWGAdmissionPendingImages;
#endif
}

BOOL SGWGCheckAdmission(BOOL *pendingImages) {
    SGWGAdmissionStatus status = SGWGInspectAdmission();
    if (pendingImages) *pendingImages = (status == SGWGAdmissionPendingImages);
    return status == SGWGAdmissionOK;
}

BOOL SGWGAdmissionReady(void) { return SGWGCheckAdmission(NULL); }
