// A track's ISRC from Spotify's own metadata (Haptics.h, SGSpotifyISRC). Music Haptics, lyrics sources,
// animated artwork and the block list can each want the same song's as it starts: a request already out
// answers everyone who asks meanwhile.
#import <os/lock.h>
#import "Core/SGLog.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Haptics.h"
#import "SGHapticTrack.h"

static const NSTimeInterval kRetryAfter = 4;
static const NSUInteger kKeptISRCs = 100;

typedef void (^SGISRCReply)(NSString *isrc, BOOL answered, BOOL failed);

// Someone waiting for an answer, and how many unanswered requests they still sit through.
@interface SGISRCAsker : NSObject {
@public
    NSUInteger triesLeft;
    BOOL failed;
    BOOL cancelled;
    SGISRCReply done;
}
@end
@implementation SGISRCAsker
@end

// A track asked about: who waits, whether a request is out now (else the next try is due), and how many have been sent.
@interface SGISRCLook : NSObject {
@public
    NSMutableArray<SGISRCAsker *> *askers;
    BOOL out;
    NSUInteger sent;
    dispatch_block_t cancelChild;
}
@end
@implementation SGISRCLook
@end

// Callers may ask from any thread.
static os_unfair_lock sg_lock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, SGISRCLook *> *sg_looks;   // under the lock, by lookKey(uri, allowConstrained)

// By track URI; NSNull for a track Spotify answered for with no ISRC.
static NSCache<NSString *, id> *isrcs(void) {
    static NSCache<NSString *, id> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kept = [NSCache new];
        kept.countLimit = kKeptISRCs;
    });
    return kept;
}

static NSString *lookKey(NSString *uri, BOOL allowConstrained) {
    return allowConstrained ? uri : [@"0:" stringByAppendingString:uri ?: @""];
}

static void send(NSString *uri, BOOL allowConstrained, SGISRCLook *look);

// Main queue. No answer: whoever has no try left is told nil, and the rest have it asked again.
static void unanswered(NSString *uri, BOOL allowConstrained, SGISRCLook *look, NSInteger status, NSError *error) {
    NSString *key = lookKey(uri, allowConstrained);
    BOOL attemptFailed = error != nil || status == 429 || status >= 500;
    NSMutableArray<SGISRCAsker *> *gone = [NSMutableArray array];
    os_unfair_lock_lock(&sg_lock);
    if (sg_looks[key] != look) {
        os_unfair_lock_unlock(&sg_lock);
        return;
    }
    look->out = NO;
    look->cancelChild = nil;
    for (SGISRCAsker *asker in look->askers) {
        if (attemptFailed) asker->failed = YES;
        if (--asker->triesLeft == 0) [gone addObject:asker];
    }
    [look->askers removeObjectsInArray:gone];
    NSUInteger waiting = look->askers.count, sent = look->sent;
    if (!waiting) [sg_looks removeObjectForKey:key];
    os_unfair_lock_unlock(&sg_lock);
    SGLog(@"isrc: Spotify's metadata for %@ not answered (%ld, %@), %lu still wait for it", uri, (long)status, SGErrorCode(error),
          (unsigned long)waiting);
    for (SGISRCAsker *asker in gone) {
        if (!asker->cancelled) asker->done(nil, NO, asker->failed);
    }
    if (!waiting) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRetryAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        os_unfair_lock_lock(&sg_lock);
        // Not when someone who asked during the pause had it sent already, or all askers cancelled.
        BOOL due = sg_looks[key] == look && !look->out && look->sent == sent && look->askers.count > 0;
        if (due) {
            look->out = YES;
            look->sent++;
        }
        os_unfair_lock_unlock(&sg_lock);
        if (due) send(uri, allowConstrained, look);
    });
}

// The headers are read again for every try: a refused one may have expired, and Spotify's next request of its own brings a
// fresh one. They are never logged.
static void send(NSString *uri, BOOL allowConstrained, SGISRCLook *look) {
    NSString *key = lookKey(uri, allowConstrained);
    dispatch_block_t cancelChild = SGSpotifyMetadataRequestAllowConstrained(SGSpotifyExtendedMetadataPath, SGHapticTrackRequest(uri), allowConstrained, ^(NSData *data, NSInteger status, NSError *error) {
        BOOL answered = NO;
        NSString *isrc = status == 200 ? SGHapticISRCInReply(data, uri, &answered) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!answered) {
                unanswered(uri, allowConstrained, look, status, error);
                return;
            }
            [isrcs() setObject:isrc ?: (id)NSNull.null forKey:uri];
            os_unfair_lock_lock(&sg_lock);
            NSArray<SGISRCAsker *> *askers = nil;
            if (sg_looks[key] == look) {
                askers = [look->askers copy];
                look->cancelChild = nil;
                [sg_looks removeObjectForKey:key];
            }
            os_unfair_lock_unlock(&sg_lock);
            for (SGISRCAsker *asker in askers) {
                if (!asker->cancelled) asker->done(isrc, YES, asker->failed);
            }
        });
    });
    BOOL cancelledAlready = NO;
    os_unfair_lock_lock(&sg_lock);
    if (sg_looks[key] == look && look->out) look->cancelChild = [cancelChild copy];
    else cancelledAlready = YES;
    os_unfair_lock_unlock(&sg_lock);
    if (cancelledAlready && cancelChild) cancelChild();
}

static dispatch_block_t readISRC(NSString *uri, NSUInteger tries, BOOL allowConstrained, SGISRCReply done) {
    if (!uri.length) {
        done(nil, NO, NO);
        return ^{};
    }
    id kept = [isrcs() objectForKey:uri];
    if (kept) {
        done(kept == NSNull.null ? nil : kept, YES, NO);
        return ^{};
    }
    SGISRCAsker *asker = [SGISRCAsker new];
    asker->triesLeft = MAX(tries, 1);
    asker->done = [done copy];
    NSString *key = lookKey(uri, allowConstrained);
    os_unfair_lock_lock(&sg_lock);
    if (!sg_looks) sg_looks = [NSMutableDictionary dictionary];
    SGISRCLook *look = sg_looks[key];
    if (!look) {
        look = sg_looks[key] = [SGISRCLook new];
        look->askers = [NSMutableArray array];
    }
    [look->askers addObject:asker];
    BOOL first = !look->out;
    if (first) {
        look->out = YES;
        look->sent++;
    }
    os_unfair_lock_unlock(&sg_lock);
    if (first) send(uri, allowConstrained, look);
    return ^{
        dispatch_block_t cancelChild = nil;
        os_unfair_lock_lock(&sg_lock);
        if (!asker->cancelled) {
            asker->cancelled = YES;
            if (sg_looks[key] == look) {
                [look->askers removeObjectIdenticalTo:asker];
                if (!look->askers.count) {
                    cancelChild = look->cancelChild;
                    look->cancelChild = nil;
                    look->out = NO;
                    [sg_looks removeObjectForKey:key];
                }
            }
        }
        os_unfair_lock_unlock(&sg_lock);
        if (cancelChild) cancelChild();
    };
}

void SGSpotifyISRC(NSString *uri, NSUInteger tries, void (^done)(NSString *isrc)) {
    SGSpotifyISRCWithOutcome(uri, tries, ^(NSString *isrc, BOOL failed) { done(isrc); });
}

dispatch_block_t SGSpotifyISRCWithOutcome(NSString *uri, NSUInteger tries, void (^done)(NSString *isrc, BOOL failed)) {
    return readISRC(uri, tries, YES, ^(NSString *isrc, BOOL answered, BOOL failed) { done(isrc, failed); });
}

dispatch_block_t SGSpotifyISRCAllowConstrained(NSString *uri, NSUInteger tries, BOOL allowConstrained, void (^done)(NSString *isrc, BOOL answered)) {
    return readISRC(uri, tries, allowConstrained, ^(NSString *isrc, BOOL answered, BOOL failed) { done(isrc, answered); });
}

NSString *SGKnownISRC(NSString *uri) {
    id kept = [isrcs() objectForKey:uri];
    return kept == NSNull.null ? nil : kept;
}
