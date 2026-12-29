// What ListeningStats.x takes from Shared/Player/PlayerState.x and Spotify: the observer is kept so main.m can
// report states to it, and the player's classes are plain objects main.m fills through KVC.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "../../harness-fail.h"

BOOL SGPlayerPlaybackIsRemote(void) { return NO; }
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"SGPlayerPlaybackLocationDidChangeNotification";
NSNotificationName const SGAccountDidChange = @"Harness.account";
@implementation SGAccountScope
+ (instancetype)current { return nil; }
@end
void SGSpotifyRecentPlays(SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected recents request without an account");
}
void SGSpotifyDJMetadata(NSData *body, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected track metadata request without an account");
}

// Songs whose address ends in "bare" have no cover, and with -fails YES every request fails.
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    NSMutableArray<SGPBField *> *entries = [NSMutableArray arrayWithObject:SGPBVarint(2, SGSpotifyTrackV4)];
    for (SGPBField *entity in SGPBParse(body)) {
        NSString *uri = SGPBText(SGPBFirst(SGPBParse(entity.payload), 1));
        if (!uri.length) continue;
        uint8_t file[20] = {0};
        NSUInteger hash = uri.hash;
        memcpy(file, &hash, sizeof hash);
        NSData *covers = SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBBytes(1, [NSData dataWithBytes:file length:20])]))]);
        NSData *track = [uri hasSuffix:@"bare"] ? SGPBSerialize(@[SGPBString(2, @"Song")]) : SGPBSerialize(@[SGPBBytes(3, SGPBSerialize(@[SGPBBytes(17, covers)]))]);
        NSData *any = SGPBSerialize(@[SGPBString(1, @"type.googleapis.com/spotify.metadata.Track"), SGPBBytes(2, track)]);
        [entries addObject:SGPBBytes(3, SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])), SGPBString(2, uri), SGPBBytes(3, any)]))];
    }
    BOOL fails = [NSUserDefaults.standardUserDefaults boolForKey:@"fails"];
    NSLog(@"[harness] asked for the covers of %lu songs%s", (unsigned long)entries.count - 1, fails ? ", and fails" : "");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        done(fails ? nil : SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(entries))]), fails ? 500 : 200, nil);
    });
    return ^{};
}

// i.scdn.co, answered here: two colors made up from the picture's id.
@interface SGHarnessPictures : NSURLProtocol
@end
@implementation SGHarnessPictures
+ (void)load { [NSURLProtocol registerClass:self]; }
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqualToString:@"i.scdn.co"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    unsigned hue = 0;
    [[NSScanner scannerWithString:[self.request.URL.lastPathComponent substringToIndex:6]] scanHexInt:&hue];
    NSData *png = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(100, 100)] PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithHue:hue % 360 / 360.0 saturation:0.55 brightness:0.75 alpha:1] setFill];
        [context fillRect:CGRectMake(0, 0, 100, 100)];
        [[UIColor colorWithHue:(hue / 360) % 360 / 360.0 saturation:0.5 brightness:0.4 alpha:1] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(hue % 40, hue % 30, 70, 70)] fill];
    }];
    [self.client URLProtocol:self didReceiveResponse:[[NSURLResponse alloc] initWithURL:self.request.URL MIMEType:@"image/png" expectedContentLength:(NSInteger)png.length textEncodingName:nil] cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:png];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

@implementation SPTPlayerTrack
+ (instancetype)trackWithURI:(NSURL *)uri andUID:(NSString *)uid {
    SPTPlayerTrack *track = [self new];
    [track setValue:uri forKey:@"URI"];
    return track;
}
@end

// What SGPlace.m makes to play something, and the player that is told: it says what it would play.
@interface SPTPlayerContextPage : NSObject
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *tracks;
@end
@implementation SPTPlayerContextPage
@end
@interface SPTPlayerContext : NSObject
@property (nonatomic, copy) NSURL *URI;
@property (nonatomic, copy) NSArray<SPTPlayerContextPage *> *pages;
@end
@implementation SPTPlayerContext
@end
@interface SPTPlayOptions : NSObject
@end
@implementation SPTPlayOptions
@end
@interface SGHarnessPlayer : NSObject
@end
@implementation SGHarnessPlayer
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options {
    NSMutableArray<NSString *> *songs = [NSMutableArray array];
    for (SPTPlayerContextPage *page in context.pages) for (SPTPlayerTrack *track in page.tracks) [songs addObject:[track.URI absoluteString]];
    NSLog(@"[harness] told to play %@ with %@", context.URI.absoluteString, [songs componentsJoinedByString:@", "]);
    return nil;
}
@end
id SGPlayer(void) {
    static SGHarnessPlayer *player;
    return player ?: (player = [SGHarnessPlayer new]);
}

@implementation SPTPlayerState
@end

@implementation SPTPlayerOptions
@end

id<SGPlayerStateObserver> SGHarnessObserver;

void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    SGHarnessObserver = observer;
}

NSString *SGURIString(id uri) {
    return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : [uri isKindOfClass:NSString.class] ? uri : nil;
}

NSLocale *SGLanguageLocale(void) { return [NSLocale localeWithLocaleIdentifier:@"en_US"]; }
