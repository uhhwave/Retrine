#import <Foundation/Foundation.h>

enum { SGUpdaterKitBytes = 256 << 20, SGUpdaterPlistBytes = 1 << 20 };
extern NSString *const SGUpdaterSharedPath;
extern NSString *const SGUpdaterTweakPath;
extern NSString *const SGUpdaterGroupPath;
extern NSString *const SGUpdaterSubstratePath;

NSDictionary *SGUpdaterExtractKit(NSURL *compressed, NSString *version, NSURL *kit, NSProgress *progress);
BOOL SGUpdaterExtractIPA(NSURL *ipa, NSURL *app, BOOL inspecting, NSProgress *progress);
BOOL SGUpdaterClone(NSURL *source, NSURL *app, NSProgress *progress);
BOOL SGUpdaterSpotifyImages(NSURL *app, BOOL local, BOOL stage);
BOOL SGUpdaterLibrary(NSURL *url, BOOL *needsSubstrate);
BOOL SGUpdaterExtension(NSURL *url, BOOL spotifyWidget);
