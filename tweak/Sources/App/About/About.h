// About: where the build points its user, and whether GitHub has a newer release (Update.m,
// UpdatePage.m). The status is a string for the Updates row; the page's ticker reads it, so the
// check needs no callback, and a check that lands posts SGUpdateCheckedNotification for the page
// that is open at the time. SGCheckForUpdate(NO) respects a six hour cache for the same build, SGCheckForUpdate(YES)
// always asks.
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

extern NSString *const SGUpdateURL;   // nil turns the check off; the repo is in Settings/SGPageStyle.h
extern NSString *const SGUpdateCheckedNotification;   // on the main thread, after a check ends either way

// Where the mod's users talk: the Mod page, the Updates page and the What's New sheet all link to them.
#define SGDiscordURL @"https://discord.gg/mWHvvFhBrz"
#define SGTelegramURL @"https://t.me/RetrineChat"

// One line of a release's changelog: what changed, under the heading Release Please put it under,
// and the commit it came from.
@interface SGUpdateChange : NSObject
@property (nonatomic, copy) NSString *kind;   // "Features", "Fixes", ... as the release names it
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *url;    // the commit, nil for a line written by hand
@property (nonatomic, readonly) NSString *highlight;
@end

#define SGUpdateKitArchive @"retrine-prebuilt-kit.tar.gz"
#define SGUpdateKitChecksum SGUpdateKitArchive @".sha256"

// One GitHub release, as the last check stored it.
@interface SGUpdateRelease : NSObject
@property (nonatomic, copy) NSString *version;   // without the tag's v
@property (nonatomic, copy) NSString *date;      // ISO 8601, as GitHub publishes it
@property (nonatomic, copy) NSString *url;       // the release page
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *kitDigests; // SHA-256 by asset name; nil on older checks
@property (nonatomic, copy) NSString *notes;     // the release's body, in GitHub's markdown
@property (nonatomic, readonly) NSArray<SGUpdateChange *> *changes;   // read out of the notes the first time it is asked for
@property (nonatomic) BOOL prerelease;   // a beta, by GitHub's mark or the "-" in its version
@end

// Mod > Include betas: whether the check counts pre-releases. Unset, it is on for a beta build (a "-"
// in SG_VERSION) and off for a release; the row rechecks when it is flipped.
#define SGKeyUpdateBetas @"spotifyglass.update.betas"
BOOL SGBuildIsBeta(void);
BOOL SGUpdateIncludesBetas(void);

NSArray<SGUpdateRelease *> *SGUpdateReleases(void);   // newest first that count for this build, empty until a check lands
// GitHub's reply as the check stores it: the newest twenty that count for this build, newest first,
// empty when none does, nil when the reply is not a list of releases.
NSArray<NSDictionary *> *SGUpdateReleasesFrom(NSData *data);
BOOL SGUpdateChecked(void);   // a check has landed at least once
// The lines of a release body as Release Please writes it, also what the What's new sheet reads: its English
// notes, when it has them, on screens in any language but Korean.
NSArray<SGUpdateChange *> *SGUpdateChangesIn(NSString *body);
SGUpdateRelease *SGUpdateNewestRelease(void);
NSString *SGUpdateVersion(void);  // nil unless GitHub has a release newer than this build
BOOL SGUpdateIsNewer(NSString *version);   // whether that release is newer than the build running
BOOL SGVersionIsNewer(NSString *candidate, NSString *current);   // semantic versions, pre-releases included
NSString *SGUpdateStatus(void);
NSString *SGUpdateCheckIssue(void); // checking or a failure, nil after success
BOOL SGCheckForUpdate(BOOL force); // YES if a check is now in flight, including one already running
UIViewController *SGUpdatePage(void);   // UpdatePage.m: the state and the changelog
UIViewController *SGLicensesPage(void); // Licenses.m: the mod's license and the third-party ones it ships

// UpdateNotice.m: the sheet a release newer than this build brings on its own, a few seconds after
// Spotify comes up, once per release. Watched from the settings %ctor; the switch is on the Updates
// page and takes effect at once.
#define SGKeyUpdateNotice @"spotifyglass.update.notice"
void SGWatchForUpdates(void);


// Whether the now playing card on the lock screen can open this build. It depends on the signature,
// not on the mod: iOS launches by the App ID of the application-identifier entitlement, so a build
// whose bundle id is not that App ID cannot be opened from the card. Signing.m says so once.
NSString *SGSigningAppIdentifier(void);      // App ID without the team prefix, nil if unreadable
BOOL SGSigningOpensFromLockScreen(void);     // YES when unreadable, so a build that works stays quiet
SGModRow *SGSigningWarningRow(void);          // nil while the signature is sound
void SGCheckSigningOnce(void);
void SGShowSigningFixIfPending(void);   // the sheet the tour held back, if any
// When the provisioning profile the build is signed with runs out, read from embedded.mobileprovision:
// nil without one. A free Apple ID's lasts a week, after which Spotify no longer opens.
void SGWarmSigningProfile(void);
BOOL SGSigningWeekLong(void);
SGModRow *SGSigningExpiryRow(void);   // "Signed until …", nil without a profile

// Backup.m: the settings out to a JSON file through the share sheet, and back in from one, replacing
// what is set and restarting.
void SGExportSettings(void);
void SGImportSettings(UIViewController *presenter);
// Share sheet bug report: versions, switches, ad counts, recent anonymous playback state transitions
// (relative times, flags and speed only), this launch's process log and the last server config.
// No account details or settings values beyond the switches named; the log can name songs played.
// The initiating page, not whatever page happens to be on top when the export finishes.
void SGShareDiagnostics(UIViewController *presenter);
// Main thread: the page is visible and neither it nor its containers are presenting or transitioning.
BOOL SGDiagnosticsCanPresentFrom(UIViewController *presenter);
// Pixie's synchronous export ABI; call off main. It snapshots UI metadata on main, then generates
// the file on the background writer queue.
NSURL *SGWriteDiagnosticsFile(void);
// Called on main: snapshots the metadata, then generates `url` off main. Completion is on main;
// nil completion logs a write failure without presenting anything.
void SGExportDiagnosticsToURL(NSURL *url, void (^completion)(NSError *error));

UIViewController *SGAboutPage(void);   // the Mod page
SGModPage *SGStoragePage(void);

// Report.m: "Report a problem". A report is kept in Application Support/Retrine/Reports/<uuid>/ —
// report.json (created and shared dates, the text, the versions), diagnostics.txt (SGWriteDiagnosticsFile's
// copy, refreshed each time the report is opened and before each send), and a .mov for each screen
// recording. Send hands the text, the diagnostics and the recordings to the share sheet; the report
// counts as shared only when that completes. The page lists every report on the phone and opens each one
// to add more text or a recording, refresh the diagnostics, send again or delete it. The screen is
// recorded with ReplayKit in the app, microphone off, and a red Stop floats over Spotify until it ends.
UIViewController *SGReportListPage(void);            // the page, opening a new report at its top

#define SGKeyCaptureReport @"spotifyglass.captureReport"
void SGRefreshCaptureReport(void);
BOOL SGReportRecordingActive(void);
