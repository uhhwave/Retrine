#import "Shared/LocalFiles/LocalLyrics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlayerVoice.h"
#import "Redesigned/Lyrics/LyricsSourceControl.h"

NSString *SGURIString(id uri) { return uri; }
#include "lyrics-available.inc"

BOOL SGHarnessMissing, SGHarnessOffer;
NSString *SGHarnessImported, *SGHarnessOfferTrack;
NSString *SGHarnessCompletedLookup;
BOOL SGHarnessOfflineRead;
static NSString *choice, *song;
static NSInteger songOffset, routeOffset;
static NSString *linked;
static SGLyricsResult *currentImport, *cachedImport, *kept;

@implementation SGLyricsProvider
@end
@implementation SGLyricsResult
@end

BOOL SGLyricsMayHave(NSString *track) { return !SGHarnessMissing; }
BOOL SGKaraokeLookupEnded(NSString *track) {
    return !SGKaraokeLooking(track) && (SGKaraokeLinesForTrack(track) || [track isEqual:SGHarnessCompletedLookup]);
}
BOOL SGKaraokeReadingOffline(NSString *track) { return SGHarnessOfflineRead; }
NSDictionary *SGLocalFileInfo(NSString *track) { return @{@"title": @"Fixture"}; }
NSString *const SGImportedLRCKey = @"importedLRC";
NSNotificationName const SGImportedLRCDidChangeNotification = @"test.import";
NSString *SGImportedLRCLinkedTo(NSString *track) { return [track isEqual:SGHarnessImported] ? linked : nil; }
void SGImportedLRCFetch(NSString *track, NSString *title, NSString *artist, void (^done)(SGLyricsResult *)) {
    done(SGImportedLRCLinkedTo(track) ? currentImport : nil);
}
void SGImportLRC(NSURL *url, NSString *uri, void (^completion)(NSString *, NSError *)) {
    SGHarnessImported = uri;
    linked = url.lastPathComponent;
    currentImport = [SGLyricsResult new];
    currentImport.karaokeLines = SGKaraokeEstimatedLines(@[@0], @[linked]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGImportedLRCDidChangeNotification
                                                      object:@[[@"spotify:track:" stringByAppendingString:uri]]];
    completion(linked, nil);
}
void SGLyricsUnpin(NSString *track) {}
NSString *SGHarnessPicked;
SGLyricsRequestContext *SGHarnessPreviewRequest;
void (^SGHarnessPreviewReply)(SGLyricsResult *);
BOOL SGLyricsPinIsAlsong(NSString *track) { return NO; }
void SGLrcLibSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *)) {
    done(@[@{@"id": @41, @"title": @"Plain", @"record": @{@"id": @41, @"plainLyrics": @"First verse"}}]);
}
SGLyricsResult *SGLrcLibRecordResult(NSDictionary *record) {
    SGLyricsResult *sheet = [SGLyricsResult new];
    if (record[@"plainLyrics"]) sheet.karaokeLines = SGKaraokeStaticLines(@[record[@"plainLyrics"]]);
    return sheet;
}
SGLyricsRequestContext *SGAlsongSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *)) {
    done(@[@{@"id": @"42", @"title": @"Timed"}]);
    return nil;
}
void SGAlsongSheetIn(SGLyricsRequestContext *request, NSString *identifier, void (^done)(SGLyricsResult *)) {
    SGHarnessPreviewRequest = request;
    SGHarnessPreviewReply = [done copy];
}
void SGLyricsPickRecord(NSString *track, NSDictionary *record, BOOL (^current)(void), void (^done)(BOOL)) {
    if (current()) SGHarnessPicked = [record[@"id"] description];
    done(SGHarnessPicked != nil);
}
void SGLyricsPickAlsong(NSString *track, NSString *identifier, BOOL (^current)(void), void (^done)(BOOL)) {
    if (current()) SGHarnessPicked = identifier;
    done(SGHarnessPicked != nil);
}
NSNotificationName const SGLyricsOffersDidChangeNotification = @"test.offers";
NSArray *SGLyricsOrder(void) { return @[SGImportedLRCKey, @"studio"]; }
SGLyricsProvider *SGLyricsProviderFor(NSString *key) {
    SGLyricsProvider *provider = [SGLyricsProvider new];
    provider.name = [key isEqual:SGImportedLRCKey] ? @"Imported lyrics" : @"Studio";
    return provider;
}
void SGLyricsAskOffers(NSString *track) {
    SGHarnessOfferTrack = track;
    cachedImport = currentImport;
}
NSDictionary *SGLyricsOffersSoFar(NSString *track, NSArray **asking) {
    *asking = SGHarnessOffer ? @[] : @[@"studio"];
    NSMutableDictionary *offers = [NSMutableDictionary dictionary];
    if (SGHarnessOffer) offers[@"studio"] = [SGLyricsResult new];
    offers[SGImportedLRCKey] = cachedImport;
    return offers;
}
NSString *SGLyricsChosenSource(NSString *track) { return choice; }
void SGLyricsRestoreSourceChoice(NSString *track, NSString *key) { choice = key; }
void SGLyricsInvalidateDelivery(NSString *track) {}
void SGLyricsKeepChosen(NSString *track, SGLyricsResult *result) {
    kept = [SGLyricsResult new];
    kept.sourceChoice = choice;
    kept.karaokeLines = result.karaokeLines;
}
id SGLyricsKeptAnswer(NSString *track) { return kept; }
BOOL SGKaraokeKeepSourceLines(NSString *track, NSArray *lines, SGLyricsResult *answer) {
    if (answer != kept) return NO;
    SGKaraokeKeepLines(track, lines);
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
    return YES;
}
void SGLyricsChooseSource(NSString *track, NSString *key) {
    choice = key;
    if ([key isEqual:SGImportedLRCKey]) SGKaraokeKeepLines(track, cachedImport.karaokeLines);
    else if (key) SGKaraokeKeepLines(track, SGKaraokeEstimatedLines(@[@0], @[@"Studio verse"]));
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsSourceChosenNotification object:track];
}
void SGLyricsChooseAutomatic(NSString *track) { SGLyricsChooseSource(track, nil); }
NSInteger SGLyricsTrackOffsetMs(NSString *track) { return [song isEqual:track] ? songOffset : 0; }
NSString *SGLyricsRouteName(void) { return @"Headphones"; }
NSInteger SGLyricsRouteOffsetMs(void) { return routeOffset; }
void SGLyricsSetTrackOffsetMs(NSString *track, NSInteger ms) {
    song = track;
    songOffset = ms;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsOffsetsDidChangeNotification object:nil];
}
void SGLyricsSetRouteOffsetMs(NSInteger ms) {
    routeOffset = ms;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsOffsetsDidChangeNotification object:nil];
}
