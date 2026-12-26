#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "SGAlbumPlaces.h"
#import "SGFollowing.h"

static const double kAnswerSeconds = 15;
static SPTPlayerState *sLast, *sBefore;
static SGFollowing *sFollowing;
static SGPlace *sCutOff, *sOffered;
static BOOL sCutOffInOrder;
static SGMoment *sAtLaunch;
static NSData *sCommand;
static CFTimeInterval sTapped;
static NSString *sContinues, *sOurs;
static SGAccountScope *sAccount;

static BOOL listed(SPTPlayerTrack *track, NSString *context) {
    NSString *album = SGTrackAlbumURI(track);
    return [track.provider isEqual:@"context"] && !(album && [context hasPrefix:@"spotify:album:"] && ![album isEqual:context]);
}

static SPTPlayerTrack *nextOf(SPTPlayerState *state) {
    NSString *context = SGURIString(state.contextURI);
    for (SPTPlayerTrack *next in state.future) {
        if (![next respondsToSelector:@selector(URI)]) continue;
        if ([SGURIString(next.URI) isEqual:@"spotify:delimiter"]) break;
        if (listed(next, context)) return next;
    }
    return nil;
}

static SGMoment *momentOf(SPTPlayerState *state) {
    if (!state) return nil;
    SGMoment *moment = [SGMoment new];
    moment.context = SGURIString(state.contextURI);
    moment.track = SGURIString(state.track.URI);
    moment.title = state.track.trackTitle;
    moment.position = SGReportedSeconds(state);
    moment.duration = state.duration;
    moment.playing = state.isPlaying && !state.isPaused;
    moment.shuffled = state.options.shufflingContext;
    moment.fromContext = listed(state.track, moment.context);
    SPTPlayerTrack *next = nextOf(state);
    moment.nextTrack = SGURIString(next.URI);
    moment.nextTitle = next.trackTitle;
    return moment;
}

static NSDictionary *places(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyAlbumPlaces];
}

static BOOL inJam(void) {
    NSString *jam = SGPlayerState().options.modes[@"jam"];
    return jam && ![jam isEqual:@"off"];
}

static void keep(SGMoment *moment) {
    if (!sAccount || sAccount != SGAccountScope.current || inJam()) return;
    double now = NSDate.date.timeIntervalSince1970;
    NSDictionary *before = places();
    if (sAtLaunch && [SGAlbumPlaceIn(before, sAccount.key, sAtLaunch.context, now)[@"track"] isEqual:sAtLaunch.track])
        sFollowing.inOrder = YES;
    if (!sFollowing.inOrder) return;
    NSDictionary *after = SGAlbumPlacesLeft(before, sAccount.key, moment, now);
    if (after != before && ![after isEqual:before])
        CFPreferencesSetAppValue((__bridge CFStringRef)SGKeyAlbumPlaces, (__bridge CFDictionaryRef)after, kCFPreferencesCurrentApplication);
}

SGPlace *SGAlbumPlace(NSString *album) {
    if (!album || [SGURIString(SGPlayerState().contextURI) isEqual:album]) return nil;
    NSDictionary *kept = SGAlbumPlaceIn(places(), SGAccountScope.current.key, album, NSDate.date.timeIntervalSince1970);
    return kept ? [SGPlace placeInContext:album track:kept[@"track"] title:kept[@"title"] seconds:[kept[@"seconds"] doubleValue]] : nil;
}

static void goTo(SGPlace *place, BOOL inOrder) {
    if (![place play]) return;
    sOurs = place.context;
    sContinues = inOrder ? place.context : nil;
}
void SGContinueAlbum(SGPlace *place) { goTo(place, YES); }
void SGGoToPlace(SGPlace *place) { goTo(place, NO); }

NSString *SGPlaceLine(SGPlace *place) {
    return [NSString stringWithFormat:@"%@, %@", place.title, SGPlaceTime(place.seconds)];
}
NSString *SGSpokenTime(double seconds) {
    NSDateComponentsFormatter *formatter = [NSDateComponentsFormatter new];
    formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleFull;
    formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    return [formatter stringFromTimeInterval:floor(seconds)];
}
NSString *SGPlaceSpoken(SGPlace *place) {
    return [NSString stringWithFormat:@"%@, %@", place.title, SGSpokenTime(place.seconds)];
}
NSString *SGPlaceTitle(SGPlace *place) {
    if ([place.track hasPrefix:@"spotify:episode:"]) return SGL(@"playback.resume.episode", @"Go back to episode");
    if ([place.context hasPrefix:@"spotify:album:"]) return SGL(@"playback.resume.album", @"Go back to album");
    if ([place.context hasPrefix:@"spotify:playlist:"]) return SGL(@"playback.resume.playlist", @"Go back to playlist");
    return SGL(@"playback.resume.song", @"Go back to song");
}

static BOOL holds(NSData *command, NSString *text) {
    return command && text.length && [command rangeOfData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, command.length)].location != NSNotFound;
}
static BOOL names(SPTPlayerTrack *track) {
    return holds(sCommand, SGURIString(track.URI)) || holds(sCommand, SGTrackUID(track));
}
static void offer(SGPlace *place) {
    sOffered = place;
    NSString *title = SGPlaceTitle(place);
    [SGAlbumQueueNotice offerIn:SGTopController().view.window title:title detail:SGPlaceLine(place)
        label:[NSString stringWithFormat:@"%@, %@", title, SGPlaceSpoken(place)] symbol:@"arrow.uturn.backward" action:^{
            if (place != sOffered || SGPlayerPlaybackIsRemote() || inJam()) return;
            sOffered = nil;
            goTo(place, sCutOffInOrder);
        }];
}
BOOL SGOffersGoBack(void) { return sOffered && [SGAlbumQueueNotice shows:SGPlaceTitle(sOffered)]; }

static void withdraw(void) {
    if (SGOffersGoBack()) [SGAlbumQueueNotice hideTitled:SGPlaceTitle(sOffered)];
    sOffered = nil;
}

static void commanded(NSData *command) {
    BOOL ours = sOurs && holds(command, sOurs);
    sOurs = nil;
    sCutOff = nil;
    sCommand = nil;
    if (ours) return;
    sContinues = nil;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || SGPlayerPlaybackIsRemote() || inJam()) return;
    sTapped = CACurrentMediaTime();
    SPTPlayerState *state = SGPlayerState();
    if (SGOffersGoBack()) sCutOff = sOffered;
    else {
        SGMoment *now = momentOf(state);
        if (now.fromContext && SGWasSettled(now, [sFollowing settledAt:sTapped])) {
            sCutOff = [SGPlace placeIn:state];
            sCutOffInOrder = sFollowing.inOrder;
        }
    }
    if (sCutOff) sCommand = command;
}

static void answered(SPTPlayerState *state, SGMoment *after, CFTimeInterval now, BOOL moved) {
    if (sCutOff && [after.track hasPrefix:@"spotify:ad:"]) sTapped = now + after.duration;
    BOOL named = names(state.track);
    if (sCutOff && named && now - sTapped < kAnswerSeconds && ![sCutOff.context isEqual:after.context]
        && SGIsStrayTap(after, !names(nextOf(state)), state.playOrigin.featureIdentifier) && !SGPlayerPlaybackIsRemote() && !inJam()) {
        offer(sCutOff);
    } else if (moved) withdraw();
    if (named || now - sTapped >= kAnswerSeconds) {
        sCommand = nil;
        sCutOff = nil;
    }
}

@interface SGPlaceKeeper : NSObject <SGPlayerStateObserver>
@end
@implementation SGPlaceKeeper
- (void)playerStateDidReport:(SPTPlayerState *)state {
    sBefore = sLast;
    sLast = state;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    CFTimeInterval now = CACurrentMediaTime();
    SGMoment *before = momentOf(sBefore), *after = momentOf(state);
    BOOL moved = ![before.context isEqual:after.context];
    if (moved || (before.playing && !after.playing && [before.track isEqual:after.track])) keep(before);
    [sFollowing went:before to:after at:now];
    if (moved) sAtLaunch = before.context ? nil : after;
    if ([after.context isEqual:sContinues]) {
        sFollowing.inOrder = YES;
        sContinues = nil;
    }
    BOOL next = moved || ![before.track isEqual:after.track];
    if (next && !moved) keep(after);
    if (next) answered(state, after, now, moved);
}
- (void)leavesFront {
    if (sLast) keep(momentOf(sLast));
}
- (void)accountChanged {
    SGAccountScope *old = sAccount;
    sAccount = SGAccountScope.current;
    if (!old || old == sAccount) return;
    withdraw();
    sLast = sBefore = nil;
    sContinues = sOurs = nil;
    sCutOff = nil;
    sCommand = nil;
    sAtLaunch = nil;
    sFollowing = [SGFollowing new];
}
@end

// Playlist play commands bypass SPTEsperantoPlayer and arrive here alongside ContextPlayer's.
%hook SPTEsperantoCosmosTransport
- (id)callSingle:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(id)response {
    if ([method isEqual:@"Play"]) dispatch_async(dispatch_get_main_queue(), ^{ commanded(payload); });
    return %orig;
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTEsperantoCosmosTransport"]);
    static SGPlaceKeeper *keeper;
    sFollowing = [SGFollowing new];
    keeper = [SGPlaceKeeper new];
    [keeper accountChanged];
    SGAddPlayerStateObserver(keeper);
    [NSNotificationCenter.defaultCenter addObserver:keeper selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, SGWillRestartNotification])
        [NSNotificationCenter.defaultCenter addObserver:keeper selector:@selector(leavesFront) name:name object:nil];
}
