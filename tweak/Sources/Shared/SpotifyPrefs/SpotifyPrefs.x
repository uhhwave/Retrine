// Spotify's preferences object: made on Spotify's core thread at launch, and read only when Settings > Playback
// opens, so its getters are too late to capture it. Captured in every launch, since AutoMix's switch takes effect
// without a restart.
#import "Core/SGCore.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/Lossless/LosslessQuality.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/VitrineDJ/VitrineDJ.h"
#import "SpotifyPrefs.h"
#import "Shared/WireGuard/SGWGABI.h"

static __weak SPTPreferences *sg_preferences, *sg_loaded;
static __weak SPTPreferences *sg_blendSource;
static SGSpotifyBlends sg_blends;
static NSUInteger sg_blendRequest;

SGSpotifyBlends SGSpotifyKeptBlends(void) {
    return sg_blendSource && sg_blendSource == sg_preferences ? sg_blends : (SGSpotifyBlends){0};
}

void SGSpotifyReadBlends(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGSpotifyReadBlends(); });
        return;
    }
    SPTPreferences *preferences = sg_loaded;
    if (!preferences || preferences != sg_preferences) return;
    NSUInteger request = ++sg_blendRequest;
    // AutoMix publishes its account-scoped snapshot on main after reading Spotify off-thread.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (preferences != sg_preferences || request != sg_blendRequest) return;
        SGTransitionSettings settings;
        if (!SGTransitionSettingsRead(&settings)) return;
        sg_blendSource = preferences;
        sg_blends = (SGSpotifyBlends){YES, settings.automix, settings.crossfade, settings.milliseconds};
    });
}

SPTPreferences *SGSpotifyPreferences(void) {
    SPTPreferences *preferences = sg_preferences;
    // The playback speed is the user's one setting that is never 0, so it tells the settings loaded from not yet.
    if (preferences && preferences != sg_loaded && NSThread.isMainThread && preferences.playbackSpeed > 0) sg_loaded = preferences;
    return preferences == sg_loaded ? preferences : nil;
}

dispatch_queue_t SGSpotifyPreferencesQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotifyglass.preferences",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return queue;
}

static const NSTimeInterval kFirstCheck = 0.5, kLastCheck = 8;
static __weak SPTPreferences *sg_reconciled;
static BOOL sg_checkPending;

static void reconcileWhenLoaded(NSTimeInterval delay) {
    SPTPreferences *preferences = sg_preferences;
    if (!preferences || preferences == sg_reconciled || sg_checkPending) return;
    sg_checkPending = YES;
    // A getter waits for Spotify's core thread, which can itself be starting audio at launch.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL loaded = preferences.playbackSpeed > 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_checkPending = NO;
            if (preferences != sg_preferences) {
                reconcileWhenLoaded(kFirstCheck);
                return;
            }
            if (!loaded && preferences != sg_loaded) {
                if (delay > kLastCheck) return;
                sg_checkPending = YES;
                __weak SPTPreferences *pending = preferences;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    sg_checkPending = NO;
                    reconcileWhenLoaded(pending == sg_preferences ? delay * 2 : kFirstCheck);
                });
                return;
            }
            sg_loaded = sg_reconciled = preferences;
            SGLog(@"spotify prefs: the user's settings are in");
            if (!SGHidden(SGKeyLossless)) SGLosslessLowerQuality(NO);
            else SGLosslessPreferencesReady();
            SGAutoMixReconcile();
            if (SGHidden(SGKeyVitrineDJ)) SGSpotifyReadBlends();
        });
    });
}

%hook _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation
- (id)initWithScheduler:(id)scheduler {
    id made = %orig;
    if (![made isKindOfClass:NSClassFromString(@"_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation")]) return made;
    sg_preferences = made;
    dispatch_async(dispatch_get_main_queue(), ^{ reconcileWhenLoaded(kFirstCheck); });
    return made;
}
%end

%ctor {
    Class cls = NSClassFromString(@"_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation");
    if (!SGWGMethodMatches(class_getInstanceMethod(cls, @selector(initWithScheduler:)), "@", @[@"@"]) ||
        !SGWGMethodMatches(class_getInstanceMethod(cls, @selector(playbackSpeed)), @encode(NSInteger), @[])) {
        SGLog(@"spotify prefs: readiness API unavailable");
        return;
    }
    %init;
    if (SGHidden(SGKeyVitrineDJ)) {
        [NSNotificationCenter.defaultCenter addObserverForName:SGTransitionSettingsDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                sg_blendSource = nil;
                SGSpotifyReadBlends();
            }];
    }
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { reconcileWhenLoaded(kFirstCheck); }];
    SGRequireClasses(@[@"_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation"]);
}
