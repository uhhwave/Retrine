#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "EpisodeStep.h"
#import "SGAlbumPlaces.h"
#import "SGFollowing.h"

static const double kWaitSeconds = 600;
static NSDictionary *sWaiting;
static CFAbsoluteTime sWaitsUntil;
static NSString *sTitle;

static void goTo(NSDictionary *place) {
    if (![place[@"account"] isEqual:SGAccountScope.current.key] || SGPlayerPlaybackIsRemote()) return;
    double seconds = [place[@"seconds"] doubleValue];
    if ([SGURIString(SGPlayerState().track.URI) isEqual:place[@"episode"]]) [(id<SPTPlayer>)SGPlayer() seekTo:seconds];
    else {
        SGPlace *to = [SGPlace placeInContext:place[@"context"] track:place[@"episode"] title:nil seconds:seconds];
        to.shuffled = SGPlayerState().options.shufflingContext;
        SGGoToPlace(to);
    }
}

void SGOfferTimerPlace(NSDictionary *place) {
    if (![place[@"account"] isEqual:SGAccountScope.current.key]) return;
    if (![SGURIString(SGPlayerState().track.URI) hasPrefix:@"spotify:episode:"]) {
        SGEpisodeTimerKept(place);
        return;
    }
    UIWindow *window = SGTopController().view.window;
    if (!window || window.windowScene.activationState != UISceneActivationStateForegroundActive) {
        sWaiting = place;
        sWaitsUntil = CFAbsoluteTimeGetCurrent() + kWaitSeconds;
        return;
    }
    if ([SGAlbumQueueNotice whenOfferLeaves:^(NSString *last) { SGOfferTimerPlace(place); }]) return;
    double seconds = [place[@"seconds"] doubleValue];
    NSString *format = SGL(@"playback.resume.timer.title", @"Go back to %@");
    NSString *title = [NSString stringWithFormat:format, SGPlaceTime(seconds)];
    NSString *detail = SGL(@"playback.resume.timer.detail", @"Where you set the timer");
    NSString *label = [NSString stringWithFormat:@"%@, %@", [NSString stringWithFormat:format, SGSpokenTime(seconds)], detail];
    sTitle = title;
    [SGAlbumQueueNotice offerIn:window title:title detail:detail label:label symbol:@"arrow.uturn.backward" action:^{ goTo(place); }];
    [SGAlbumQueueNotice whenOfferLeaves:^(NSString *last) {
        if (sTitle == title) sTitle = nil;
        if (![last isEqual:title]) SGOfferTimerPlace(place);
    }];
}

%hook SPTEsperantoPlayer
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator {
    if (NSThread.isMainThread) SGEpisodeSeeked();
    else dispatch_async(dispatch_get_main_queue(), ^{ SGEpisodeSeeked(); });
    return %orig;
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTEsperantoPlayer"]);
    [NSNotificationCenter.defaultCenter addObserverForName:SGAccountDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        sWaiting = nil;
        if (sTitle) [SGAlbumQueueNotice hideTitled:sTitle];
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (!sWaiting || ![note.object isKindOfClass:UIWindowScene.class]) return;
        NSDictionary *place = sWaiting;
        sWaiting = nil;
        if (CFAbsoluteTimeGetCurrent() < sWaitsUntil) SGOfferTimerPlace(place);
    }];
}
