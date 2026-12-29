#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Redesigned/Radio/RadioStream.h"
#import "Redesigned/Radio/RadioDirectory.h"
#import "Redesigned/Radio/RadioTransport.h"
#import "Redesigned/Radio/RadioPlacement.h"
#import "Shared/Player/PlayerState.h"
#import <MediaPlayer/MediaPlayer.h>
#include "radio-info.inc"
#include "network.inc"
#include "cards.inc"

static NSNumber *placement;
BOOL SGRedesignedUI(void) { return YES; }
NSString *SGL(NSString *key, NSString *english) { return english; }
NSInteger SGInt(NSString *key, NSInteger fallback) {
    return placement && [key isEqual:@"spotifyglass.redesign.radio.placement"] ? placement.integerValue : fallback;
}

static SGRRadioStream *live;
static NSURL *url;
static BOOL paused, playbackCategory;
@implementation SGRRadioStream
{
    BOOL _previousCategory;
}
- (void)start:(NSURL *)source station:(SGRStation *)station {
    HARNESS_CHECK(!live && !SGPlayerState().isPlaying);
    _previousCategory = playbackCategory;
    playbackCategory = YES;
    live = self;
    url = source;
    paused = NO;
}
- (void)pause { paused = YES; }
- (void)closeRestoringAudioCategory:(BOOL)restore {
    if (restore) playbackCategory = _previousCategory;
    if (live == self) live = nil;
}
@end

@interface Spotify : NSObject
@property BOOL isPlaying, isPaused, isLoading;
@property BOOL pauseRequested;
@end
@implementation Spotify
- (id)pause:(id)options { self.pauseRequested = YES; return nil; }
- (id)state { return self; }
@end

static Spotify *spotify;
static id<SGPlayerStateObserver> observer;
id<SPTPlayer> SGPublishedPlayer(void) { return (id)spotify; }
id SGPlayerInstance(void) { return spotify; }
SPTPlayerState *SGPlayerState(void) { return (id)spotify; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> recipient) { observer = recipient; }

static void report(BOOL playing) {
    spotify.isPlaying = playing;
    spotify.isPaused = !playing;
    [observer playerStateDidReport:SGPlayerState()];
}

static void catalog(void) {
    NSArray<SGRStation *> *all = SGRStations(SGRRadioAll);
    NSMutableSet *urls = [NSMutableSet set];
    NSMutableSet *ids = [NSMutableSet set];
    for (SGRStation *station in all) {
        HARNESS_CHECK(station.name.length && station.streams.count);
        HARNESS_CHECK(station.stationID.length && ![ids containsObject:station.stationID]);
        [ids addObject:station.stationID];
        HARNESS_CHECK(station.region.length && station.symbol.length && station.hue >= 0 && station.hue < 1);
        HARNESS_CHECK([NSLocale.ISOCountryCodes containsObject:station.countryCode]);
        HARNESS_CHECK(station.languageCode.length == 2 && [NSLocale.ISOLanguageCodes containsObject:station.languageCode]);
        for (NSURL *source in station.streams) {
            HARNESS_CHECK([source.scheme isEqual:@"https"] && source.host.length && ![urls containsObject:source]);
            [urls addObject:source];
        }
    }
    for (NSInteger filter = SGRRadioChill; filter < SGRRadioFilterCount; filter++)
        HARNESS_CHECK(SGRStations(filter).count);
    HARNESS_CHECK(([[[SGRStations(SGRRadioFocus) valueForKey:@"name"] subarrayWithRange:NSMakeRange(0, 2)] isEqual:@[@"laut.fm · Lofi", @"WQXR"]]));
    HARNESS_CHECK(([[SGRStations(SGRRadioAmbient) valueForKey:@"name"] isEqual:@[@"Ambient Modern", @"Ambient Sleeping Pill"]]));
    NSSet *countries = [NSSet setWithArray:[all valueForKey:@"countryCode"]];
    HARNESS_CHECK(([[NSSet setWithArray:@[@"US", @"KR", @"GB", @"JP", @"DE", @"FR", @"CA", @"AU", @"ES",
                                         @"IT", @"PL", @"CZ", @"VN", @"CN", @"UA"]] isSubsetOfSet:countries]));
    SGRRadioQuery *query = [[SGRRadioQuery alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:@"en_KR"] preferredLanguage:@"cs-CZ"];
    NSArray<SGRStation *> *sorted = [query matches:all];
    HARNESS_CHECK([sorted.firstObject.countryCode isEqual:@"KR"]);
    query.local = YES;
    NSArray *local = [query matches:all];
    HARNESS_CHECK(local.count > 1 && [sorted[local.count].languageCode isEqual:@"cs"]);
    for (SGRStation *station in local) HARNESS_CHECK([station.countryCode isEqual:@"KR"]);
    query.local = NO;
    query.country = @"ES";
    query.language = @"ca";
    HARNESS_CHECK(([[[query matches:all] valueForKey:@"name"] isEqual:@[@"RAC1 +1"]]));
    query.country = @"DE";
    query.language = nil;
    query.region = @"Konstanz";
    query.filter = SGRRadioEnergy;
    query.search = @"HOUSE";
    HARNESS_CHECK(([[[query matches:all] valueForKey:@"name"] isEqual:@[@"laut.fm · House"]]));
    query.region = @"Baden-Baden";
    HARNESS_CHECK(![query matches:all].count);
    query.region = nil;
    query.filter = SGRRadioChill;
    HARNESS_CHECK(![query matches:all].count);
}

static void directory(void) {
    NSArray *offline = SGRStations(SGRRadioAll);
    HARNESS_CHECK([SGRRadioCatalogWithDirectory(nil) isEqual:offline]);
    HARNESS_CHECK([SGRRadioCatalogWithDirectory([@"{" dataUsingEncoding:NSUTF8StringEncoding]) isEqual:offline]);
    NSDictionary *valid = @{@"stationuuid":@"seoul-fm", @"name":@" Seoul FM ", @"countrycode":@"kr", @"state":@"서울",
        @"languagecodes":@"kor,ko", @"url_resolved":@"https://radio.example.org/music", @"tags":@"jazz,chill",
        @"favicon":@"https://radio.example.org/art.png", @"lastcheckok":@1};
    NSMutableArray *rows = [NSMutableArray arrayWithObjects:valid, valid, NSNull.null, @{}, nil];
    for (NSString *unsafe in @[@"http://radio.example.org/live", @"https://localhost/live", @"https://intranet.local/",
          @"https://127.0.0.1/", @"https://[::1]/", @"https://[fd00::1]/", @"https://10.0.0.9/", @"https://192.168.1.1/",
          @"https://172.16.0.1/", @"https://169.254.169.254/", @"https://2130706433/", @"https://127.1/",
          @"https://user@radio.example.org/", @"https://bad..host/", @"https://radio.example.org:99999/", @"not a URL"]) {
        NSMutableDictionary *bad = [valid mutableCopy];
        bad[@"stationuuid"] = unsafe;
        bad[@"url_resolved"] = unsafe;
        [rows addObject:bad];
    }
    NSMutableDictionary *withoutIcon = [valid mutableCopy];
    withoutIcon[@"stationuuid"] = @"second";
    withoutIcon[@"favicon"] = @"https://router.local/logo.png";
    withoutIcon[@"url_resolved"] = @"https://radio.example.org/second";
    [rows addObject:withoutIcon];
    NSArray<SGRStation *> *mixed = SGRRadioCatalogWithDirectory([NSJSONSerialization dataWithJSONObject:rows options:0 error:nil]);
    HARNESS_CHECK(mixed.count == offline.count + 2);
    SGRStation *station = mixed[offline.count];
    HARNESS_CHECK([station.name isEqual:@"Seoul FM"] && [station.countryCode isEqual:@"KR"] && [station.languageCode isEqual:@"ko"]);
    HARNESS_CHECK(station.genre == SGRRadioJazz && station.mood == SGRRadioChill);
    HARNESS_CHECK([station.artworkURL.absoluteString isEqual:@"https://radio.example.org/art.png"]);
    HARNESS_CHECK(!mixed.lastObject.artworkURL && mixed.lastObject.symbol.length);
}

int main(void) {
    @autoreleasepool {
        catalog();
        directory();
        [[SGRRadioBrowser new] checkSearch];
        playbackDestinations();
        discoveryFreshness();
        continuousPlayback();
        playlistRelay();
        closeFixture();
        spotify = [Spotify new];
        SGRStation *station = SGRStations(SGRRadioClassical).firstObject;
        SGRRadioPlayer *player = SGRRadioPlayer.shared;
        [player play:station];
        HARNESS_CHECK(!live && player.state == SGRRadioStopped && SGRRadioLocation() == SGRRadioDisabled);
        placement = @1;
        HARNESS_CHECK(SGRRadioLocation() == SGRRadioTab);
        report(YES);
        [player play:station];
        HARNESS_CHECK(spotify.pauseRequested && !live && player.state == SGRRadioWaitingForSpotify);
        report(NO);
        HARNESS_CHECK(live && player.state == SGRRadioBuffering);
        SGRRadioStream *first = live;
        [player stream:first changed:SGRRadioFailed];
        HARNESS_CHECK(live && live != first && [url.absoluteString isEqual:@"https://stream.wqxr.org/wqxr.aac"]);
        [player stream:live changed:SGRRadioPlaying];
        [player stream:live metadata:@"Symphony"];
        [player stream:first metadata:@"Stale"];
        [player stream:first changed:SGRRadioFailed];
        HARNESS_CHECK([player.track isEqual:@"Symphony"] && player.state == SGRRadioPlaying);
        HARNESS_CHECK([player.subtitle isEqual:@"Symphony"] && [player.actionTitle isEqual:@"Pause"]);
        MPMediaItemArtwork *logo = [[MPMediaItemArtwork alloc] initWithBoundsSize:CGSizeMake(32, 32)
            requestHandler:^UIImage *(CGSize size) { return nil; }];
        NSDictionary *info = radioInfo(player.station.name, player.track, logo);
        HARNESS_CHECK([info[MPMediaItemPropertyTitle] isEqual:@"Symphony"] && [info[MPMediaItemPropertyArtist] isEqual:@"WQXR"]);
        HARNESS_CHECK(info[MPMediaItemPropertyArtwork] == logo && [info[MPNowPlayingInfoPropertyIsLiveStream] isEqual:@YES]);
        [player toggle];
        HARNESS_CHECK(paused && player.state == SGRRadioPaused);
        HARNESS_CHECK([player.subtitle isEqual:@"Paused"] && [player.actionTitle isEqual:@"Play"]);
        [player stream:live request:SGRRadioPlaying];
        HARNESS_CHECK(live && !paused && [url.absoluteString isEqual:@"https://stream.wqxr.org/wqxr"]);
        [player stream:live changed:SGRRadioPlaying];
        report(YES);
        HARNESS_CHECK(!live && !player.station && player.state == SGRRadioStopped);
        HARNESS_CHECK(playbackCategory);
        [player play:station];
        [player stop];
        report(NO);
        HARNESS_CHECK(!live && player.state == SGRRadioStopped);
        playbackCategory = NO;
        [player play:station];
        spotify.isLoading = YES;
        spotify.isPaused = NO;
        [observer playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(!live && playbackCategory);
        spotify.isLoading = NO;
        report(NO);
        playbackCategory = NO;
        placement = @2;
        HARNESS_CHECK(SGRRadioLocation() == SGRRadioHome);
        [player play:station inStations:SGRStations(SGRRadioClassical)];
        [player previous];
        HARNESS_CHECK([player.station.name isEqual:@"Radio Classique"]);
        [player toggle];
        [player toggle];
        [player next];
        HARNESS_CHECK([player.station.name isEqual:@"WQXR"]);
        [player play:SGRStations(SGRRadioLoFi).firstObject];
        [player stream:live changed:SGRRadioFailed];
        HARNESS_CHECK(!live && player.state == SGRRadioFailed);
        HARNESS_CHECK([player.actionTitle isEqual:@"Retry"]);
        [player toggle];
        HARNESS_CHECK(live && player.state == SGRRadioBuffering);
        placement = @0;
        [NSNotificationCenter.defaultCenter postNotificationName:SGRRadioPlacementChanged object:nil];
        HARNESS_CHECK(!live && !player.station && !player.active && !playbackCategory);
        placement = @3;
        HARNESS_CHECK(SGRRadioLocation() == SGRRadioDisabled);
        puts("PASS live radio catalog, filters, placement, handoff, fallback, controls and retry");
    }
}
