#import "Core/SGCore.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "SGPlayingArtwork.h"
#import "PlayerVoice.h"
#include <stdatomic.h>

#pragma mark - now playing artwork

NSNotificationName const SGPlayingArtworkDidChange = @"spotifyglass.redesign.nowPlayingArtworkDidChange";
NSNotificationName const SGCurrentArtworkDidChange = @"SGCurrentArtworkDidChange";

@interface SGRWantedArtwork : NSObject
@property(nonatomic, copy) NSString *track, *album, *source, *revision;
@property(nonatomic, copy) NSSet<NSString *> *metadataKeys;
@property(nonatomic) unsigned long generation;
@end
@implementation SGRWantedArtwork
@end

typedef NS_ENUM(NSInteger, SGArtworkAvailability) {
    SGArtworkDelivered, SGArtworkSystemFallback, SGArtworkWithdrawn,
};

@interface SGRDisplayedArtwork : NSObject
@property(nonatomic, copy) NSString *track, *album, *source, *revision, *identity;
@property(nonatomic) SGArtworkQuality quality;
@property(nonatomic) SGArtworkAvailability availability;
@property(nonatomic, strong) UIImage *image;
@end
@implementation SGRDisplayedArtwork
@end

static SGRWantedArtwork *wanted;
static SGRDisplayedArtwork *displayed;
static BOOL (^canPrepare)(void);
static void (^bindHost)(NSString *, NSString *, NSSet *);
static void (^resumeHost)(BOOL);
static NSURLSessionDataTask *sg_fetch;
static atomic_ulong sg_fetchGeneration;
static BOOL sg_wasBackgrounded;
static id<SGPlayerStateObserver> follower;
static BOOL resigned, enteringForeground;

BOOL SGPlayingArtworkActive(void) {
    UIApplication *app = UIApplication.sharedApplication;
    BOOL active = enteringForeground || (!resigned && (!app || app.applicationState == UIApplicationStateActive));
    return follower && active && (!canPrepare || canPrepare());
}

static void cancelFetch(void) {
    atomic_fetch_add(&sg_fetchGeneration, 1);
    [sg_fetch cancel];
    sg_fetch = nil;
}

static BOOL canPublishFetch(unsigned long generation) {
    return wanted && generation == wanted.generation && generation == atomic_load(&sg_fetchGeneration) && SGPlayingArtworkActive();
}

// Retries of a fetch that failed, and how long before each.
static const NSTimeInterval kFetchRetry = 2;
static const NSUInteger kFetchAttempts = 2;

static void artworkLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void artworkLog(NSString *format, ...) {
    static NSUInteger logged;
    if (logged++ >= 40) return;
    va_list args;
    va_start(args, format);
    SGLog(@"playing artwork %@", [[NSString alloc] initWithFormat:format arguments:args]);
    va_end(args);
}

// The image id in a metadata value: spotify:image:<id>, or an https URL ending in it.
static NSString *imageIDIn(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return nil;
    NSString *string = value;
    if ([string hasPrefix:@"spotify:image:"]) return [string substringFromIndex:@"spotify:image:".length];
    if ([string hasPrefix:@"https://"]) return string.lastPathComponent;
    return nil;
}

static NSString *choiceKey(NSString *album, NSString *token) {
    return token ? [NSString stringWithFormat:@"choice:%@:%@", album, token] : nil;
}

// The picture a track names, largest first, and where it can be fetched from. A local file's cover the
// user picked (Shared/LocalFiles) is a file of its own, named afresh for every new one, so its name is
// the picture.
NSString *SGPlayingArtworkSource(SPTPlayerTrack *track, NSURL **url) {
    NSString *album = SGTrackAlbumURI(track);
    NSURL *custom = SGAlbumCoverStillURL(album);
    if (custom) {
        if (url) *url = custom;
        return choiceKey(album, custom.lastPathComponent);
    }
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if (![metadata isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *field in @[@"image_xlarge_url", @"image_large_url", @"image_url", @"image_small_url"]) {
        NSString *stored = SGLocalFileCoverInURL(metadata[field]);
        if (stored) {
            if (url) *url = [NSURL fileURLWithPath:stored];
            return [@"local:" stringByAppendingString:stored];
        }
        NSString *value = metadata[field], *identifier = imageIDIn(value);
        if (!identifier) continue;
        NSURL *remote = [value hasPrefix:@"https://"] ? [NSURL URLWithString:value]
            : [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:identifier]];
        if (url) *url = remote;
        return remote.absoluteString;
    }
    return nil;
}

// A DJ introduction masks the picture, not the backing track's fetch or quality decisions.
static UIImage *currentSongArtwork(void) {
    if (displayed.availability == SGArtworkWithdrawn) return nil;
    if (![displayed.track isEqual:wanted.track] || ![displayed.source isEqual:wanted.source]) return nil;
    return displayed.image;
}

UIImage *SGCurrentArtwork(void) {
    return follower && SGPlayerVoice() ? SGPlayerVoiceArtwork() : currentSongArtwork();
}

static void currentChanged(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
}

static void display(SGRDisplayedArtwork *next) {
    displayed = next;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayingArtworkDidChange object:nil];
    currentChanged();
}
static void publish(UIImage *image, NSString *key, SGArtworkQuality quality, SGArtworkAvailability availability) {
    if (![wanted.source isEqual:key]) return;
    if (currentSongArtwork() &&
        (quality < displayed.quality || (quality == displayed.quality && image == displayed.image))) return;
    SGRDisplayedArtwork *next = [SGRDisplayedArtwork new];
    next.track = wanted.track;
    next.album = wanted.album;
    next.source = key;
    next.revision = wanted.revision;
    next.image = image;
    next.quality = quality;
    next.availability = availability;
    next.identity = quality == SGArtworkQualityExact ? [key stringByAppendingString:@"#exact"] : NSUUID.UUID.UUIDString;
    display(next);
}

static NSURLSession *artworkSession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
        // An image id is the picture's own digest, so a stored answer never goes stale.
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        configuration.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:24 * 1024 * 1024
                                                               directoryURL:[caches URLByAppendingPathComponent:@"spotifyglass-artwork"]];
        configuration.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
        configuration.timeoutIntervalForRequest = 20;
        session = [NSURLSession sessionWithConfiguration:configuration];
    });
    return session;
}

// A stored cover is read and decoded off the main thread; there is nothing to try again.
static void followPlayer(BOOL force);
static void finishPicture(unsigned long generation, NSString *key, UIImage *image) {
    if (!canPublishFetch(generation)) return;
    followPlayer(NO);
    if (canPublishFetch(generation)) publish(image, key, SGArtworkQualityExact, SGArtworkDelivered);
}
static void loadStoredPicture(NSString *key, NSURL *url) {
    unsigned long generation = atomic_load(&sg_fetchGeneration);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (generation != atomic_load(&sg_fetchGeneration)) return;
        UIImage *image = [UIImage imageWithContentsOfFile:url.path];
        if (generation != atomic_load(&sg_fetchGeneration)) return;
        image = image.imageByPreparingForDisplay ?: image;
        if (generation != atomic_load(&sg_fetchGeneration)) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!canPublishFetch(generation)) return;
            if (!image) artworkLog(@"stored image not read, the screens stand in");
            else finishPicture(generation, key, image);
        });
    });
}

static void fetchPicture(NSString *key, NSURL *url, NSUInteger attempt) {
    if (url.isFileURL) {
        loadStoredPicture(key, url);
        return;
    }
    unsigned long generation = atomic_load(&sg_fetchGeneration);
    CFTimeInterval started = CACurrentMediaTime();
    sg_fetch = [artworkSession() dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error.code == NSURLErrorCancelled || generation != atomic_load(&sg_fetchGeneration)) return;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        UIImage *image = data.length && status == 200 ? [UIImage imageWithData:data] : nil;
        if (generation != atomic_load(&sg_fetchGeneration)) return;
        // Decoded here, off the main thread, rather than on the first frame that draws it.
        image = image.imageByPreparingForDisplay ?: image;
        if (generation != atomic_load(&sg_fetchGeneration)) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!canPublishFetch(generation)) return;
            sg_fetch = nil;
            if (!image) {
                artworkLog(@"not fetched (%ld, %@), attempt %lu", (long)status, SGErrorCode(error), (unsigned long)attempt + 1);
                if (attempt + 1 >= kFetchAttempts) return;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kFetchRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (canPublishFetch(generation) && !([displayed.track isEqual:wanted.track] && [displayed.source isEqual:key] && displayed.quality == SGArtworkQualityExact)) {
                        fetchPicture(key, url, attempt + 1);
                    }
                });
                return;
            }
            artworkLog(@"fetched %.0fx%.0f in %.0f ms", image.size.width, image.size.height, (CACurrentMediaTime() - started) * 1000);
            finishPicture(generation, key, image);
        });
    }];
    [sg_fetch resume];
}

// A local file whose metadata names no picture: its own cover, found where Spotify shows it elsewhere
// (Shared/LocalFiles/LocalCover.m), as the picture the track names, so a screen's placeholder never
// replaces it. A cover picked in Edit info is named by the metadata and never gets here.
static void publishLocalCover(void) {
    if (![wanted.source hasPrefix:@"track:"]) return;
    BOOL isMetadata = NO;
    UIImage *cover = SGLocalFileFallbackCover(SGPlayerState().track, &isMetadata);
    if (cover) {
        publish(cover, wanted.source, isMetadata ? SGArtworkQualityExact : SGArtworkQualityLow,
                isMetadata ? SGArtworkDelivered : SGArtworkSystemFallback);
    } else if (displayed.availability == SGArtworkSystemFallback && currentSongArtwork()) {
        // The Kit still owns its last displayed frame, but it is no longer current.
        displayed.availability = SGArtworkWithdrawn;
        currentChanged();
    }
}

// Brings the playing track's picture up to date with the player's state, and fetches a picture newly
// wanted. Called on active state reports and before any view read is believed, whichever comes first.
static void followPlayer(BOOL force) {
    if (!follower) return;
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    if (displayed.revision && ![displayed.revision isEqual:SGAlbumCoverStillToken(displayed.album)]) display(nil);
    if (!uri) {
        if (bindHost) bindHost(nil, nil, nil);
        BOOL clear = currentSongArtwork() != nil;
        if (wanted) cancelFetch();
        wanted = nil;
        if (clear) currentChanged();
        return;
    }
    NSString *album = SGTrackAlbumURI(track);
    NSURL *url = nil;
    NSString *key = SGPlayingArtworkSource(track, &url) ?: [@"track:" stringByAppendingString:uri];
    NSSet *keys = [NSSet setWithArray:SGAlbumCoverMetadataKeys(track.metadata)];
    if (bindHost) {
        if (SGPlayerVoice()) bindHost(nil, nil, nil);
        else bindHost(uri, album, keys);
    }
    if (!force && [wanted.track isEqual:uri] && (wanted.album == album || [wanted.album isEqual:album]) &&
        [wanted.source isEqual:key] && [wanted.metadataKeys isEqual:keys]) {
        if (sg_wasBackgrounded && displayed && ![displayed.source isEqual:wanted.source]) display(nil);
        if (SGPlayingArtworkActive()) publishLocalCover();
        return;
    }
    UIImage *previous = currentSongArtwork();
    cancelFetch();
    wanted = [SGRWantedArtwork new];
    wanted.track = uri; wanted.album = album; wanted.source = key; wanted.metadataKeys = keys;
    wanted.revision = [key hasPrefix:@"choice:"] ? url.lastPathComponent : nil;
    wanted.generation = atomic_load(&sg_fetchGeneration);
    if (sg_wasBackgrounded && displayed && ![displayed.source isEqual:wanted.source]) display(nil);
    UIImage *loaded = SGPlayingArtworkActive() && keys.count && url && !url.isFileURL && !currentSongArtwork()
        ? SGAlbumCoverLoadedImage(keys) : nil;
    if (!loaded && previous != currentSongArtwork()) currentChanged();
    if (!SGPlayingArtworkActive()) return;
    if ([key isEqual:displayed.source] && displayed.quality == SGArtworkQualityExact) {
        publish(displayed.image, key, SGArtworkQualityExact, SGArtworkDelivered);
        return;
    }
    if (url) fetchPicture(key, url, 0);
    else publishLocalCover();
    if (loaded) publish(loaded, key, SGArtworkQualityLow, SGArtworkDelivered);
}

void SGOfferPlayingArtwork(UIImage *image, NSString *trackURI, SGArtworkQuality quality) {
    if (!image || !SGPlayingArtworkActive() || SGPlayerVoice()) return;
    followPlayer(NO);
    if (!wanted || wanted.revision || (trackURI && ![trackURI isEqual:wanted.track])) return;
    NSString *digest = SGAlbumCoverDigest(image);
    if (!(digest && [wanted.metadataKeys containsObject:digest]) &&
        !(trackURI && [wanted.source hasPrefix:@"track:"])) return;
    publish(image, wanted.source, MIN(quality, SGArtworkQualityHigh), SGArtworkDelivered);
}

void SGOfferVerifiedArtwork(UIImage *image, NSString *trackURI, NSURL *sourceURL, SGArtworkQuality quality) {
    if (!image || !trackURI || !sourceURL || !SGPlayingArtworkActive()) return;
    followPlayer(NO);
    if (!wanted || wanted.revision || ![trackURI isEqual:wanted.track]) return;
    if ([wanted.source hasPrefix:@"local:"] || [wanted.source hasPrefix:@"track:"]) return;
    NSString *digest = SGAlbumCoverImageKey(sourceURL);
    if (!((digest && [wanted.metadataKeys containsObject:digest]) ||
          [sourceURL.absoluteString isEqualToString:wanted.source])) return;
    publish(image, wanted.source, MIN(quality, SGArtworkQualityHigh), SGArtworkDelivered);
}

UIImage *SGDisplayedArtwork(NSString **trackURI, NSString **identity) {
    if (follower && SGPlayerVoice()) {
        if (trackURI) *trackURI = nil;
        if (identity) *identity = SGPlayerVoiceArtworkIdentity;
        return SGPlayerVoiceArtwork();
    }
    if (trackURI) *trackURI = displayed.track;
    if (identity) *identity = displayed.identity;
    return displayed.image;
}

// The player's reports, in the order they come.
@interface SGRArtworkFollower : NSObject <SGPlayerStateObserver>
@end

@implementation SGRArtworkFollower
- (void)playerStateDidReport:(SPTPlayerState *)state {
    SGRefreshPlayingArtwork();
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    SGRefreshPlayingArtwork();
}
@end

void SGRefreshPlayingArtwork(void) {
    if (SGPlayingArtworkActive()) followPlayer(NO);
}

void SGSuspendPlayingArtwork(BOOL background) {
    sg_wasBackgrounded |= background;
    cancelFetch();
}

void SGResumePlayingArtwork(void) {
    if (!SGPlayingArtworkActive()) return;
    followPlayer(!sg_fetch);
    if (resumeHost) resumeHost(sg_wasBackgrounded);
    if (!resigned) sg_wasBackgrounded = NO;
}

static void observeChanges(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:SGPlayerVoiceDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (!follower) return;
        SGRefreshPlayingArtwork();
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayingArtworkDidChange object:nil];
        currentChanged();
    }];
    [center addObserverForName:SGLocalFileFallbackCoverDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if ([note.object isEqual:wanted.track]) SGRefreshPlayingArtwork();
    }];
    [center addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        if ([note.userInfo[SGAlbumCoverChangeKindKey] isEqual:SGAlbumCoverChangeKeys]) return;
        if (NSThread.isMainThread) followPlayer(NO);
        else dispatch_async(dispatch_get_main_queue(), ^{ followPlayer(NO); });
    }];
    for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            resigned = YES;
            enteringForeground = NO;
            if (follower) SGSuspendPlayingArtwork([note.name isEqualToString:UIApplicationDidEnterBackgroundNotification]);
        }];
    }
    [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (!sg_wasBackgrounded || enteringForeground) return;
        enteringForeground = YES;
        SGResumePlayingArtwork();
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        resigned = NO;
        enteringForeground = NO;
        SGResumePlayingArtwork();
    }];
    // A cover picked or removed for the local file playing changes the picture with no new track, so the
    // track is looked at again. Posted on the main thread.
    [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        if ([note.object isEqual:wanted.track]) followPlayer(YES);
    }];
}

void SGEnablePlayingArtwork(BOOL enabled) {
    if (!!follower == enabled) return;
    if (!enabled) {
        cancelFetch();
        follower = nil;
        wanted = nil;
        displayed = nil;
        sg_wasBackgrounded = NO;
        return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{ observeChanges(); });
    follower = [SGRArtworkFollower new];
    SGAddPlayerStateObserver(follower);
    SGRefreshPlayingArtwork();
}

void SGInstallPlayingArtworkHosts(BOOL (^active)(void), void (^bind)(NSString *, NSString *, NSSet *),
                                  void (^resume)(BOOL)) {
    canPrepare = [active copy];
    bindHost = [bind copy];
    resumeHost = [resume copy];
    SGEnablePlayingArtwork(YES);
}
