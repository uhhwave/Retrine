// Offline dependencies only. The controller, notification subscriptions, timer, controls,
// title/artist labels and animation helpers are compiled from production sources.
#import "title-notification-stubs.h"
#import "../harness-fail.h"
#import "../album-covers/automatic-stills.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Redesigned/Player/Player.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Lyrics/Lyrics.h"
#include "awake.inc"

@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
@end
@implementation SPTPlayerOptions
@end
@implementation SPTPlayerOptionOverrides
@end
@interface LandscapeState : SPTPlayerState
@property(nonatomic, strong) id restrictions;
@end
@implementation LandscapeState
@end

static SPTPlayerState *state;
static NSHashTable *observers;
static NSMutableDictionary *answers;
static BOOL translations, simplify;

void SGTitleHarnessState(id uri, NSString *title, NSString *artist, BOOL paused) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [track setValue:uri forKey:@"URI"];
    [track setValue:title forKey:@"trackTitle"];
    [track setValue:artist forKey:@"artistName"];
    state = [LandscapeState new];
    [state setValue:[SPTPlayerOptions new] forKey:@"options"];
    [state setValue:track forKey:@"track"];
    [state setValue:@(paused) forKey:@"isPaused"];
    [state setValue:@(!paused) forKey:@"isPlaying"];
    [state setValue:@180 forKey:@"duration"];
    [state setValue:@30 forKey:@"positionAsOfTimestamp"];
    [state setValue:@30 forKey:@"position"];
    [state setValue:@2 forKey:@"playbackSpeed"];
    for (id<SGPlayerStateObserver> observer in observers.allObjects) [observer playerStateDidChange:state];
}
void SGTitleHarnessClearState(void) {
    state = nil;
    for (id<SGPlayerStateObserver> observer in observers.allObjects) [observer playerStateDidChange:nil];
}
SPTPlayerState *SGPlayerState(void) { return state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!observers) observers = [NSHashTable weakObjectsHashTable];
    [observers addObject:observer];
}
NSUInteger SGTitleHarnessObserverCount(void) { return observers.allObjects.count; }
NSString *SGURIString(id uri) {
    return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] :
        ([uri isKindOfClass:NSString.class] ? uri : nil);
}
void SGTitleHarnessAnswer(NSString *track, NSString *title, NSString *artist) {
    if (!answers) answers = [NSMutableDictionary dictionary];
    answers[track] = @[title, artist];
}
void SGTitleHarnessUseTranslations(BOOL enabled) { translations = enabled; }
void SGTitleHarnessSimplify(BOOL enabled) { simplify = enabled; }
NSString *SGLyricsSimplifiedTitle(NSString *title) { return [title componentsSeparatedByString:@" - "].firstObject; }
NSString *SGLyricsTranslatedTitle(NSString *track, NSString *title, NSString *artist, NSString **shownArtist) {
    NSArray *answer = translations && track ? answers[track] : nil;
    if (shownArtist) *shownArtist = answer ? answer[1] : artist;
    return answer.firstObject;
}
SGAppFont SGAppFontDrawn(void) { return SGAppFontSystem; }
BOOL SGRPlayerTwoColumns(void) { return NO; }
BOOL SGRStarAddOn(void) { return NO; }
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return SGFindIdentifier(root, identifier, key); }
NSNotificationName const SGSimplifyTitlesDidChangeNotification = @"harness.simplify";
// The names are test-local; every subscriber/poster uses the production extern symbols.
NSNotificationName const SGTranslatedTitleDidChangeNotification = @"harness.translatedTitleDidChange";
NSNotificationName const SGTitleTranslationSettingsDidChangeNotification = @"harness.titleSettingsDidChange";
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"harness.artworkDidChange";

BOOL SGRedesignedUI(void) { return YES; }
NSInteger SGInt(NSString *key, NSInteger fallback) {
    return [NSUserDefaults.standardUserDefaults objectForKey:key] ? [NSUserDefaults.standardUserDefaults integerForKey:key] : fallback;
}
void SGPresentDark(UIViewController *controller) {}
void SGPrefsChanged(void) {}
BOOL SGEnabled(NSString *key) {
    if ([key isEqual:SGRKeyLyricsLandscape]) return [NSUserDefaults.standardUserDefaults boolForKey:key];
    return [key isEqualToString:SGRKeyLyricsAutoHide];
}
SGRLyricsHide SGRLyricsHideMode(void) { return SGRLyricsHideAll; }
BOOL SGTitleHarnessMissingLines, SGTitleHarnessLoading, SGTitleHarnessLyricsClosed;
BOOL SGRPlayerLyricsAvailable(void) { return !SGTitleHarnessMissingLines && !SGTitleHarnessLoading; }
BOOL SGRPlayerLyricsNone(void) { return SGTitleHarnessMissingLines; }
NSString *SGKaraokePlayingTrack(void) { return SGURIString(state.track.URI); }
NSArray *SGKaraokeLinesForTrack(NSString *trackID) { return trackID && SGRPlayerLyricsAvailable() ? @[(id)@"Verse"] : nil; }
// The lyrics turned sideways: with them closed the screen is the player's, laid out without lines.
BOOL SGRPlayerLyricsOpen(void) { return !SGTitleHarnessLyricsClosed; }
BOOL SGRPlayerPageOpen(void) { return SGRPlayerLyricsOpen(); }
void SGRBackdropInkObserve(UIView *view, void (^changed)(void)) {}
UIColor *SGRInkFor(UIView *view, CGFloat alpha, CGFloat lightAlpha, BOOL *plusL) {
    if (plusL) *plusL = NO;
    return [UIColor.whiteColor colorWithAlphaComponent:alpha];
}
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key hasPrefix:SGRKeyPlayerLandscape]) return [NSUserDefaults.standardUserDefaults boolForKey:key];
    if ([key isEqual:SGRKeyPlayerCoverCD]) return YES;
    if ([key isEqual:SGKeyLyricsSimplifyTitles]) return simplify;
    if ([key isEqual:SGKeyLyricsTranslateTitles]) return translations;
    return fallback;
}
BOOL landscapeTransitioning;
BOOL SGRPlayerIsTransitioning(void) { return landscapeTransitioning; }
void SGRPlayerPreparePortraitLyricsForReveal(void) {}
NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"harness.visibility";
NSString *const SGPlayerTransitionEndedNotification = @"harness.playerTransitionEnded";
void SGRequireClasses(NSArray<NSString *> *names) {}
double landscapeSeek = -1;
@interface LandscapePlayer : NSObject
@end
@implementation LandscapePlayer
- (id)pause:(id)options { return nil; }
- (void)seekTo:(double)seconds { landscapeSeek = seconds; }
- (id)setOptions:(SPTPlayerOptionOverrides *)options loggingParams:(id)params {
    [state.options setValue:options.repeatingContext forKey:@"repeatingContext"];
    [state.options setValue:options.repeatingTrack forKey:@"repeatingTrack"];
    return nil;
}
@end
id SGKaraokePlayer(void) { return [LandscapePlayer new]; }
id SGPlayer(void) { return SGKaraokePlayer(); }
BOOL SGRPlayerCanShuffle(SPTPlayerState *current) { return current.track != nil; }
void SGRPlayerToggleShuffle(void) { [state.options setValue:@YES forKey:@"shufflingContext"]; }
#include "repeat.inc"
UIImage *SGTitleHarnessArtwork;
NSString *SGTitleHarnessArtworkOwner;
NSString *SGRTrackArtworkSource(SPTPlayerTrack *track, NSURL **url) {
    NSString *uri = SGURIString(track.URI);
    return [uri isEqual:@"spotify:track:no-source"] ? nil : uri;
}
UIImage *SGRNowPlayingArtwork(NSString **uri, NSString **identity) {
    if (uri) *uri = SGTitleHarnessArtwork ? (SGTitleHarnessArtworkOwner ?: SGURIString(state.track.URI)) : nil;
    return SGTitleHarnessArtwork;
}
UIColor *SGRAccentColor(void) { return nil; }

SGRPlayerBackgroundKind SGRPlayerBackground(void) {
    return [NSUserDefaults.standardUserDefaults integerForKey:SGRKeyPlayerBackground];
}
BOOL SGRPlayerTrackHasNoClip(void) { return [SGURIString(state.track.URI) isEqual:@"spotify:track:no-clip"]; }
BOOL SGRPlayerNoClipHoldEnabled(void) { return NO; }
void SGRPlayerConfigureField(SGRArtworkField *field, BOOL withoutClip) {
    SGRPlayerBackgroundKind kind = SGRPlayerBackground();
    field.flows = kind == SGRPlayerBackgroundColours || (kind == SGRPlayerBackgroundAnimated && withoutClip);
    field.fluid = !field.flows && kind != SGRPlayerBackgroundStill;
}
UIView *SGRPlayerBackdropPreview(void) {
    SGRPlayerBackgroundKind kind = SGRPlayerBackground();
    if (SGRPlayerBackgroundFromArtwork(kind)) return nil;
    UIView *preview = [UIView new];
    preview.tag = kind;
    return preview;
}
void SGRPlayerBackdropLaidOut(SGRArtworkField *field) { HARNESS_FAIL(@"landscape replaced portrait backdrop"); }

@implementation SGRArtworkField
- (void)clearArtwork { self.layer.contents = nil; }
- (void)setArtwork:(UIImage *)image identity:(NSString *)identity animated:(BOOL)animated { if (image) self.layer.contents = (__bridge id)image.CGImage; }
- (void)setProvisionalColor:(UIColor *)color {}
- (void)holdPage:(UIView *)page {}
- (void)showPage {}
@end
@implementation SGRKaraokeView
- (instancetype)initWithSampleLines:(NSArray *)lines length:(NSInteger)length { return [self initWithFrame:CGRectZero]; }
- (void)syncSiblings {}
@end
