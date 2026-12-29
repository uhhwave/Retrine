#import <Foundation/Foundation.h>

static inline NSURL *SGUpdaterWorkRoot(void) {
    return [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"RetrineUpdater" isDirectory:YES];
}

// On successful staging, independent of support for Retrine's own extensions.
#define SGUpdaterSpotifyWidgetKey @"spotifyglass.updater.spotifyWidget"
#define SGUpdaterOmittedPluginsKey @"spotifyglass.updater.omittedPlugins"
#define SGUpdaterRejectedDigestsKey @"spotifyglass.updater.rejectedDigests"

// Synchronous, off main. The caller owns the private work directory and localIPA access.
// On failure, progress.localizedAdditionalDescription identifies the rejected step.
NSURL *SGUpdaterStage(NSString *version, NSURL *localIPA, NSString *expectedSpotifyVersion,
                      NSString *bundleID, BOOL keepExtensions, BOOL keepWidgets,
                      NSURL *work, NSProgress *progress);
NSURL *SGUpdaterPackage(NSURL *app, NSURL *work, NSProgress *progress);
NSString *SGUpdaterIPAVersion(NSURL *ipa, NSProgress *progress);
