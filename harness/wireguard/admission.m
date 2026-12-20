#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import "../../tweak/Sources/Shared/WireGuard/SGWGCore.h"

static id version, build;
static id recorded;
static const char *mainName = "Spotify", *sharedName = "SpotifyShared";
static struct {
    struct mach_header_64 header;
    struct uuid_command uuid;
} images[2];

@interface AdmissionBundle : NSObject
+ (instancetype)mainBundle;
- (id)objectForInfoDictionaryKey:(NSString *)key;
@end
@implementation AdmissionBundle
+ (instancetype)mainBundle { return [self new]; }
- (id)objectForInfoDictionaryKey:(NSString *)key {
    NSMutableDictionary *plist = [@{@"CFBundleExecutable": @"RenamedSpotify"} mutableCopy];
    plist[@"CFBundleShortVersionString"] = version;
    plist[@"CFBundleVersion"] = build;
    plist[SGWGBuildTargetEntry] = recorded;
    return plist[key];
}
@end

static uint32_t fixtureImageCount = 2;
static uint32_t imageCount(void) { return fixtureImageCount; }
static const char *imageName(uint32_t index) { return index ? sharedName : mainName; }
static const struct mach_header *imageHeader(uint32_t index) { return (void *)&images[index]; }

// Exercise production admission, not its SGWG_TESTING shortcut; only bundle/dyld inputs are fixtures.
#define NSBundle AdmissionBundle
#define _dyld_image_count imageCount
#define _dyld_get_image_name imageName
#define _dyld_get_image_header imageHeader
#include "../../tweak/Sources/Shared/WireGuard/SGWGAdmission.m"
#undef NSBundle
#undef _dyld_image_count
#undef _dyld_get_image_name
#undef _dyld_get_image_header

static void imageUUID(NSUInteger index, NSString *uuid) {
    images[index].header = (struct mach_header_64){
        .magic = MH_MAGIC_64, .ncmds = 1, .sizeofcmds = sizeof(struct uuid_command)
    };
    images[index].uuid.cmd = LC_UUID;
    images[index].uuid.cmdsize = sizeof(struct uuid_command);
    [[[NSUUID alloc] initWithUUIDString:uuid] getUUIDBytes:images[index].uuid.uuid];
}

static BOOL expectImages(BOOL admitted, NSString *label) {
    if (SGWGAdmissionReady() == admitted) return YES;
    fprintf(stderr, "FAIL: %s should be %s\n", label.UTF8String, admitted ? "admitted" : "rejected");
    return NO;
}

static BOOL expect(BOOL admitted, NSString *label) {
    BOOL result = expectImages(admitted, label);
    if (SGWGIsSupportedVersion() == admitted) return result;
    fprintf(stderr, "FAIL: UI record validation: %s\n", label.UTF8String);
    return NO;
}

static BOOL expectStatus(SGWGAdmissionStatus expected, NSString *label) {
    SGWGAdmissionStatus actual = SGWGInspectAdmission();
    if (actual == expected) return YES;
    fprintf(stderr, "FAIL: %s expected status %ld, got %ld\n", label.UTF8String, (long)expected, (long)actual);
    return NO;
}

int main(void) {
    @autoreleasepool {
        BOOL passed = YES;
        // Builds with no hand-kept entry are admitted by the identity their IPA build recorded.
        for (NSArray<NSString *> *target in @[
            @[@"9.2.2", @"920202587", @"BEDF0071-845D-39BB-B2D0-96F9A8095E66", @"527CCB30-A88F-3DAD-B1B9-85336D3BCAD6"],
            @[@"9.2.6", @"920602785", @"E6A02AC3-6848-3798-9354-259CB0F381E9", @"FD45C813-211D-3E86-A880-C9DF77CE0D28"],
            @[@"9.2.10", @"921003040", @"822DE92A-98B6-334D-9B6B-32553FAA105B", @"FDEE4EC0-E10E-32A0-AA1C-B91303433175"]
        ]) {
            version = target[0]; build = target[1];
            imageUUID(0, target[2]); imageUUID(1, target[3]);
            NSString *(^hex)(NSString *) = ^(NSString *uuid) {
                return [[uuid stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString];
            };
            NSDictionary *identity = @{@"version": version, @"build": build, @"main": hex(target[2]), @"shared": hex(target[3])};
            recorded = nil;
            passed &= expect(NO, [version stringByAppendingString:@" without a recorded identity"]);
            passed &= expectStatus(SGWGAdmissionMissingRecord, @"nil record status");
            recorded = @[identity];
            passed &= expect(NO, [version stringByAppendingString:@" malformed recorded identity"]);
            passed &= expectStatus(SGWGAdmissionMissingRecord, @"malformed record status");
            recorded = identity;
            passed &= expect(YES, version);
            passed &= expectStatus(SGWGAdmissionOK, @"valid record status");
            for (NSString *field in identity) {
                NSMutableDictionary *other = [identity mutableCopy];
                other[field] = [identity[field] stringByAppendingString:@"0"];
                recorded = other;
                passed &= expect(NO, [NSString stringWithFormat:@"%@ recorded %@ differs", version, field]);
                other[field] = nil;
                passed &= expect(NO, [@"missing " stringByAppendingString:field]);
                for (id invalid in @[@"", @42, @"0123456789abcdef0123456789abcdeg",
                                     @"0123456789abcdef0123456789abcdeF"]) {
                    other[field] = invalid;
                    passed &= expect(NO, [NSString stringWithFormat:@"invalid %@: %@", field, invalid]);
                }
            }
            NSMutableDictionary *other = [identity mutableCopy];
            recorded = other;
            version = nil;
            other[@"version"] = @"?";
            passed &= expect(NO, @"missing version must not match diagnostic fallback");
            for (id invalid in @[@"", @42]) {
                version = other[@"version"] = invalid;
                passed &= expect(NO, @"invalid matching versions");
            }
            version = other[@"version"] = target[0];
            build = nil;
            passed &= expect(NO, @"missing bundle build");
            for (id invalid in @[@"", @42]) {
                build = other[@"build"] = invalid;
                passed &= expect(NO, @"invalid matching builds");
            }
            recorded = identity;
            build = [target[1] stringByAppendingString:@"0"];
            passed &= expect(NO, [version stringByAppendingString:@" wrong build"]);
            passed &= expectStatus(SGWGAdmissionVersionMismatch, @"wrong build status");
            build = target[1];
            images[0].uuid.uuid[0] ^= 1;
            passed &= expectImages(NO, [version stringByAppendingString:@" wrong main UUID"]);
            passed &= expectStatus(SGWGAdmissionImageUUIDMismatch, @"wrong main UUID status");
            images[0].uuid.uuid[0] ^= 1;
            images[1].uuid.uuid[0] ^= 1;
            passed &= expectImages(NO, [version stringByAppendingString:@" wrong shared UUID"]);
            passed &= expectStatus(SGWGAdmissionImageUUIDMismatch, @"wrong shared UUID status");
        }
        images[1].uuid.uuid[0] ^= 1; // restore the final admitted fixture
        fixtureImageCount = 1;
        passed &= expectStatus(SGWGAdmissionPendingImages, @"pending shared image status");
        fixtureImageCount = 2;
        mainName = "/Applications/Test.app/RenamedSpotify";
        sharedName = "/Frameworks/SpotifyShared.framework/SpotifyShared";
        passed &= expect(YES, @"bundle executable alias and shared basename");
        mainName = "/RenamedSpotify/notSpotify";
        passed &= expectImages(NO, @"non-target basename");
        mainName = NULL;
        passed &= expectImages(NO, @"missing dyld name");
        if (!passed) return 1;
        puts("PASS: build-recorded Spotify transport admission and wrong-build/main/shared UUID rejection");
        return 0;
    }
}
