#import "Core/SGCore.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "ArtistControls.h"
#import "LikedMarks.h"

@protocol SGArtistFetchOptions <NSObject>
@property (nonatomic) NSTimeInterval minimumUpdateInterval;
@end

@protocol SGArtistResponse <NSObject>
@property (nonatomic, copy) NSArray<id<SGArtistTrack>> *items;
@property (nonatomic) NSUInteger unfilteredLength, unrangedLength, length, availableOfflineStatus;
@end

@protocol SGArtistMetadata <NSObject>
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSURL *URL, *collectionURL;
@property (nonatomic, copy) NSDate *addTime;
@property (nonatomic, copy) NSDictionary *artistPortraits;
@property (nonatomic) BOOL isFollowed, isBanned;
@property (nonatomic) NSUInteger artistTracksCount, availableOfflineStatus;
@end

typedef void (^SGTracksUpdate)(id<SGArtistResponse>);
typedef void (^SGMetadataUpdate)(id<SGArtistMetadata>, id<SGArtistResponse>);
typedef void (^SGArtistError)(NSError *);

@protocol SGArtistCancellation <NSObject>
- (void)cancel;
@end
typedef id<SGArtistCancellation> (^SGArtistSubscription)(SGTracksUpdate, SGArtistError);
@protocol SGArtistLoader <NSObject>
- (id)subscribeArtistTracksForArtistURL:(NSURL *)artist withPolicyProtocols:(NSArray *)fields
    options:(id<SGArtistFetchOptions>)options completion:(SGTracksUpdate)update onError:(SGArtistError)error;
- (id)subscribeArtistAlbumsMetadataForArtistURL:(NSURL *)artist withPolicyProtocols:(NSArray *)fields
    options:(id)options completion:(id)completion onError:(id)error;
- (id)subscribeArtistViewForArtistURL:(NSURL *)artist withMetadataProtocols:(NSArray *)fields
    andTracksProtocols:(NSArray *)tracks options:(id)options completion:(SGMetadataUpdate)update onError:(SGArtistError)error;
@optional
- (id<SGArtistCancellation>)subscribeAllTracksWithPolicyProtocols:(NSArray *)fields
    options:(id<SGArtistFetchOptions>)options completion:(SGTracksUpdate)update onError:(SGArtistError)error;
- (void)fetchAllTracksWithPolicyProtocols:(NSArray *)fields options:(id<SGArtistFetchOptions>)options
    replyOnMainThread:(BOOL)main completion:(SGTracksUpdate)update onError:(SGArtistError)error;
@end

static Class responseClass, metadataClass;
static Protocol *albumFields, *pageFields, *urlField, *artistsField, *offlineField, *nameField, *albumNameField;
static char profileKey, pendingPagesKey, feedsKey;
static NSHashTable *activePages;
static enum { ArtistOnly, LibraryStream, LibraryFetch } libraryMode;

static BOOL configureArtistLoader(Class loader, Protocol *requestToken) {
    if (!responseClass || !metadataClass || !albumFields || !pageFields || !urlField || !artistsField ||
        !offlineField || !nameField || !albumNameField || !requestToken ||
        ![loader instancesRespondToSelector:@selector(subscribeArtistTracksForArtistURL:withPolicyProtocols:options:completion:onError:)] ||
        ![loader instancesRespondToSelector:@selector(subscribeArtistAlbumsMetadataForArtistURL:withPolicyProtocols:options:completion:onError:)] ||
        ![loader instancesRespondToSelector:@selector(subscribeArtistViewForArtistURL:withMetadataProtocols:andTracksProtocols:options:completion:onError:)])
        return NO;
    if ([loader instancesRespondToSelector:@selector(subscribeAllTracksWithPolicyProtocols:options:completion:onError:)])
        libraryMode = LibraryStream;
    else if ([loader instancesRespondToSelector:@selector(fetchAllTracksWithPolicyProtocols:options:replyOnMainThread:completion:onError:)])
        libraryMode = LibraryFetch;
    else libraryMode = ArtistOnly;
    activePages = [NSHashTable weakObjectsHashTable];
    return YES;
}

// The all-tracks policy builder looks up individual protocol names, not their inheritance.
static void appendField(NSMutableOrderedSet<Protocol *> *policy, Protocol *field) {
    if (protocol_isEqual(field, @protocol(NSObject)) || [policy containsObject:field]) return;
    [policy addObject:field];
    unsigned int count = 0;
    Protocol *__unsafe_unretained *parents = protocol_copyProtocolList(field, &count);
    for (unsigned int i = 0; i < count; i++) appendField(policy, parents[i]);
    free(parents);
}

static NSArray<Protocol *> *trackPolicy(NSArray<Protocol *> *fields) {
    NSMutableOrderedSet<Protocol *> *policy = [NSMutableOrderedSet orderedSet];
    for (Protocol *field in fields) appendField(policy, field);
    appendField(policy, urlField);
    appendField(policy, artistsField);
    if ([fields containsObject:pageFields]) {
        appendField(policy, nameField);
        appendField(policy, albumNameField);
    }
    return policy.array;
}

@interface NSURL (SGLikedArtist)
- (NSURL *)spt_freeTierCollectionArtistRedirectURI;
@end

static NSString *artistURI(NSURL *url) {
    // The collection page passes its user-scoped logging URI; track credits use the public artist URI.
    if ([url respondsToSelector:@selector(spt_freeTierCollectionArtistRedirectURI)])
        url = [url spt_freeTierCollectionArtistRedirectURI] ?: url;
    NSString *uri = SGSongMenuCanonicalURI(url.absoluteString);
    return SGSpotifyValidURI(uri, @"artist") ? uri : nil;
}

@interface SGArtistToken : NSObject <SGArtistCancellation>
@property (atomic, copy) dispatch_block_t cleanup;
@end

@implementation SGArtistToken
- (void)cancel {
    dispatch_block_t cleanup;
    @synchronized (self) {
        cleanup = self.cleanup;
        self.cleanup = nil;
    }
    if (!cleanup) return;
    if (NSThread.isMainThread) cleanup();
    else dispatch_async(dispatch_get_main_queue(), cleanup);
}
- (void)dealloc { [self cancel]; }
@end

static NSSet *availableTracks(NSArray<id<SGArtistTrack>> *tracks, NSArray *previous) {
    if ([tracks isEqualToArray:previous]) return nil;
    NSMutableSet *available = [NSMutableSet set];
    for (id<SGArtistTrack> track in tracks) {
        NSString *uri = SGLikedValidTrack(track.URL.absoluteString);
        if (uri) [available addObject:uri];
    }
    return available;
}

@interface SGArtistScope : NSObject
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, weak) SGArtistToken *tracksToken;
@property (nonatomic, weak) SGArtistToken *metadataToken;
@property (nonatomic, copy) SGTracksUpdate update;
@property (nonatomic, copy) SGArtistError error;
@property (nonatomic, copy) SGMetadataUpdate metadataUpdate;
@property (nonatomic, strong) id<SGArtistMetadata> metadata;
@property (nonatomic, strong) id<SGArtistResponse> metadataTracks;
@property (nonatomic, strong) NSNumber *count;
@property (nonatomic, strong) NSURL *context;
@property (nonatomic, copy) NSArray<id<SGArtistTrack>> *pageTracks;
@property (nonatomic, strong) SGArtistList *list;
@property (nonatomic) NSUInteger offlineStatus;
@property (nonatomic, weak) UITableView *table;
- (void)publishTracks:(NSArray *)displayed available:(NSSet *)available;
- (void)publishList;
- (void)publishMetadata;
@end

@implementation SGArtistScope
- (void)publishList {
    NSArray *displayed = self.list.displayed;
    [self publishTracks:displayed available:SGArtistSelection(self.table) ? availableTracks(displayed, self.pageTracks) : nil];
}
- (void)publishTracks:(NSArray *)displayed available:(NSSet *)available {
    if (!self.tracksToken.cleanup || !self.list.source) return;
    if (available) [SGArtistSelection(self.table) restrictTo:available];
    self.pageTracks = displayed;
    id<SGArtistResponse> result = [responseClass new];
    result.items = displayed;
    result.unfilteredLength = self.list.source.count;
    result.unrangedLength = result.length = displayed.count;
    result.availableOfflineStatus = self.offlineStatus;
    self.update(result);
}
- (void)publishMetadata {
    id<SGArtistMetadata> source = self.metadata;
    if (!source || !self.count || !self.metadataToken.cleanup || !self.tracksToken.cleanup) return;
    id<SGArtistMetadata> result = [metadataClass new];
    result.name = source.name;
    result.URL = source.URL;
    result.collectionURL = source.collectionURL;
    result.addTime = source.addTime;
    result.artistPortraits = source.artistPortraits;
    result.isFollowed = source.isFollowed;
    result.isBanned = source.isBanned;
    result.availableOfflineStatus = source.availableOfflineStatus;
    result.artistTracksCount = self.count.unsignedIntegerValue;
    self.metadataUpdate(result, self.metadataTracks);
}
@end

// Page requests get separate options. Pair outstanding requests in order within each loader and artist.
static NSMutableArray<SGArtistScope *> *pendingPages(id loader) {
    @synchronized (loader) {
        NSMutableArray *pages = objc_getAssociatedObject(loader, &pendingPagesKey);
        if (!pages) {
            pages = [NSMutableArray array];
            objc_setAssociatedObject(loader, &pendingPagesKey, pages, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return pages;
    }
}

static SGArtistScope *takePage(id loader, NSString *uri) {
    NSMutableArray<SGArtistScope *> *pages = pendingPages(loader);
    @synchronized (pages) {
        for (NSUInteger i = 0; i < pages.count; i++) {
            SGArtistScope *scope = pages[i];
            if (![scope.artist isEqualToString:uri] || !scope.tracksToken.cleanup) continue;
            [pages removeObjectAtIndex:i];
            return scope;
        }
    }
    return nil;
}

// CollectionObserver requires MainActor even though the all-tracks loader emits
// on its parsing queue. Keep the full snapshot on filterQueue so replacing it
// doesn't tear down the entire previous library on the UI thread.
@interface SGArtistFeed : NSObject
@property (nonatomic, strong) NSMutableSet<SGArtistScope *> *listeners;
@property (nonatomic, strong) id<SGArtistCancellation> upstream;
@property (nonatomic, copy) NSString *watchedArtist;
@property (nonatomic, copy) NSArray *policy;
@property (nonatomic) NSTimeInterval interval;
@property (nonatomic, strong) id<SGArtistResponse> latest;
@property (nonatomic, strong) dispatch_queue_t filterQueue;
@property (atomic) NSUInteger generation;
@end

@implementation SGArtistFeed
{
    NSDictionary<NSString *, NSArray *> *_byArtist;
}
- (void)setLatest:(id<SGArtistResponse>)snapshot {
    _latest = snapshot;
    _byArtist = nil;
}

- (NSArray *)tracksForArtist:(NSString *)artist {
    if (!_byArtist) {
        NSMutableDictionary<NSString *, NSMutableArray *> *index = [NSMutableDictionary dictionary];
        NSMutableSet *seen = [NSMutableSet set];
        for (id<SGArtistTrack> track in self.latest.items) {
            NSArray *credits = track.artists;
            if (credits.count > 1) [seen removeAllObjects];
            for (id<SGArtistTrack> credit in credits) {
                NSString *uri = SGSongMenuCanonicalURI(credit.URL.absoluteString);
                if (!uri) continue;
                if (credits.count > 1) {
                    if ([seen containsObject:uri]) continue;
                    [seen addObject:uri];
                }
                NSMutableArray *tracks = index[uri];
                if (!tracks) index[uri] = tracks = [NSMutableArray array];
                [tracks addObject:track];
            }
        }
        _byArtist = index;
    }
    return [_byArtist[artist] copy] ?: @[];
}

- (void)filterGeneration:(NSUInteger)generation for:(SGArtistScope *)scope {
    NSString *artist = scope.artist;
    if (scope.context && !scope.list) scope.list = [SGArtistList new];
    NSString *query = scope.list.query;
    SGArtistOrder order = scope.list.order;
    BOOL page = scope.context != nil;
    BOOL selecting = page && SGArtistSelection(scope.table);
    NSArray *previous = selecting ? scope.pageTracks : nil;
    dispatch_async(self.filterQueue, ^{
        if (generation != self.generation || !scope.tracksToken.cleanup) return;
        id<SGArtistResponse> snapshot = self.latest;
        if (!snapshot) return;
        NSArray *source = [self tracksForArtist:artist];
        NSUInteger status = snapshot.availableOfflineStatus;
        NSArray *displayed = page ? [[SGArtistList displayedFrom:source query:query order:order] copy] : nil;
        NSSet *available = selecting ? availableTracks(displayed, previous) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.generation || !scope.tracksToken.cleanup) return;
            if (page && (order != scope.list.order || (query != scope.list.query && ![query isEqual:scope.list.query]) ||
                         (SGArtistSelection(scope.table) && (!selecting || previous != scope.pageTracks)))) {
                [self filterGeneration:generation for:scope];
                return;
            }
            BOOL changed = !scope.count || scope.count.unsignedIntegerValue != source.count;
            scope.count = @(source.count);
            if (page) {
                scope.list.source = source;
                scope.offlineStatus = status;
                [scope publishTracks:displayed available:available];
            } else {
                id<SGArtistResponse> result = [responseClass new];
                result.items = source;
                result.unfilteredLength = result.unrangedLength = result.length = source.count;
                result.availableOfflineStatus = status;
                scope.update(result);
            }
            if (changed) [scope publishMetadata];
        });
    });
}

- (void)disconnect {
    id<SGArtistCancellation> upstream = self.upstream;
    self.upstream = nil;
    dispatch_async(self.filterQueue, ^{ self.latest = nil; });
    [upstream cancel];
}

- (void)receiveUpdate:(BOOL)hasSnapshot error:(NSError *)error {
    if (!self.upstream) return;
    NSUInteger generation = ++self.generation;
    if (!hasSnapshot) [self disconnect];
    for (SGArtistScope *scope in self.listeners.allObjects) {
        if (generation != self.generation || !scope.tracksToken.cleanup) continue;
        if (hasSnapshot) [self filterGeneration:generation for:scope];
        else {
            scope.count = nil;
            scope.list.source = nil;
            scope.pageTracks = nil;
            if (scope.error) scope.error(error);
        }
    }
}

- (void)remove:(SGArtistScope *)scope {
    [self.listeners removeObject:scope];
    if (self.listeners.count) return;
    self.generation++;
    [self disconnect];
}

+ (SGArtistFeed *)feedFor:(id<SGArtistLoader>)loader policy:(NSArray *)policy interval:(NSTimeInterval)interval
            watchedArtist:(NSString *)artist {
    NSHashTable<SGArtistFeed *> *feeds = objc_getAssociatedObject(loader, &feedsKey);
    if (!feeds) {
        feeds = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(loader, &feedsKey, feeds, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (SGArtistFeed *candidate in feeds) {
        if (candidate.watchedArtist != artist && ![candidate.watchedArtist isEqual:artist]) continue;
        if (candidate.upstream && candidate.interval == interval && [candidate.policy isEqualToArray:policy]) return candidate;
    }
    SGArtistFeed *feed = [SGArtistFeed new];
    feed.listeners = [NSMutableSet set];
    feed.policy = policy;
    feed.watchedArtist = artist;
    feed.interval = interval;
    feed.filterQueue = dispatch_queue_create("spotifyglass.liked.artist", DISPATCH_QUEUE_SERIAL);
    [feeds addObject:feed];
    return feed;
}

+ (SGArtistToken *)subscribe:(SGArtistScope *)scope loader:(id<SGArtistLoader>)loader
                      policy:(NSArray *)policy options:(id<SGArtistFetchOptions>)options
                       watch:(SGArtistSubscription)watch {
    id<SGArtistFetchOptions> fresh = [[options class] new];
    fresh.minimumUpdateInterval = options.minimumUpdateInterval;
    __block SGArtistFeed *feed;
    SGArtistToken *token = [SGArtistToken new];
    NSMutableArray *pages = scope.context ? pendingPages(loader) : nil;
    token.cleanup = ^{
        if (pages) @synchronized (pages) { [pages removeObjectIdenticalTo:scope]; }
        [feed remove:scope];
    };
    scope.tracksToken = token;
    if (pages) @synchronized (pages) { [pages addObject:scope]; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!scope.tracksToken.cleanup) return;
        if (scope.context) [activePages addObject:scope];
        feed = [self feedFor:loader policy:policy interval:fresh.minimumUpdateInterval watchedArtist:watch ? scope.artist : nil];
        [feed.listeners addObject:scope];
        if (feed.upstream) {
            [feed filterGeneration:feed.generation for:scope];
            return;
        }
        __weak SGArtistFeed *weakFeed = feed;
        dispatch_queue_t filterQueue = feed.filterQueue;
        void (^deliver)(id<SGArtistResponse>, NSError *, NSUInteger) = ^(id<SGArtistResponse> response, NSError *error, NSUInteger request) {
            BOOL hasSnapshot = response != nil;
            // Empty the shared capture on filterQueue even if the feed vanished before delivery.
            __block id<SGArtistResponse> pending = response;
            dispatch_async(dispatch_get_main_queue(), ^{
                SGArtistFeed *active = weakFeed;
                if (!active.upstream || (request && request != active.generation)) active = nil;
                dispatch_async(filterQueue, ^{
                    active.latest = pending;
                    pending = nil;
                });
                [active receiveUpdate:hasSnapshot error:error];
            });
        };
        SGArtistError failed = ^(NSError *error) { deliver(nil, error, 0); };
        if (!watch) {
            feed.upstream = [loader subscribeAllTracksWithPolicyProtocols:policy options:fresh
                completion:^(id<SGArtistResponse> response) { deliver(response, nil, 0); } onError:failed];
            return;
        }
        // The one-shot fetch has no cancellation token. Native artist updates invalidate
        // earlier requests, but never decide which credits belong in the list.
        feed.upstream = watch(^(id<SGArtistResponse> ignored) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGArtistFeed *active = weakFeed;
                if (!active.upstream) return;
                NSUInteger request = ++active.generation;
                [loader fetchAllTracksWithPolicyProtocols:policy options:fresh replyOnMainThread:NO
                    completion:^(id<SGArtistResponse> response) { deliver(response, nil, request); }
                    onError:^(NSError *error) { deliver(nil, error, request); }];
            });
        }, failed);
    });
    return token;
}
@end

static id<SGArtistCancellation> subscribeArtistTracks(id<SGArtistLoader> loader, NSURL *artist, NSArray *fields,
        id<SGArtistFetchOptions> options, SGTracksUpdate completion, SGArtistError error,
        SGArtistSubscription subscribe) {
    BOOL page = fields.count == 1 && fields.firstObject == pageFields;
    BOOL profile = libraryMode != ArtistOnly && fields.count == 2 && [fields containsObject:urlField] && [fields containsObject:offlineField];
    if (!artist || (!page && !profile)) return subscribe(completion, error);
    SGArtistScope *scope = [SGArtistScope new];
    scope.update = completion;
    if (page) scope.context = artist;
    if (libraryMode != ArtistOnly) {
        NSString *uri = options ? artistURI(artist) : nil;
        if (!uri || (profile && ![uri isEqual:objc_getAssociatedObject(options, &profileKey)])) return subscribe(completion, error);
        if (profile) objc_setAssociatedObject(options, &profileKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        scope.artist = uri;
        scope.error = error;
        return [SGArtistFeed subscribe:scope loader:loader policy:trackPolicy(fields) options:options
                                 watch:libraryMode == LibraryFetch ? subscribe : NULL];
    }
    // The native artist policy already includes title, album, credits and playback fields.
    // Its membership and counts belong to the host, not the library-wide credit filter.
    SGArtistToken *token = [SGArtistToken new];
    scope.tracksToken = token;
    __block id<SGArtistCancellation> native;
    token.cleanup = ^{ [native cancel]; };
    native = subscribe(^(id<SGArtistResponse> response) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!scope.tracksToken.cleanup) return;
            if (!scope.list) {
                scope.list = [SGArtistList new];
                [activePages addObject:scope];
            }
            scope.list.source = response.items;
            scope.offlineStatus = response.availableOfflineStatus;
            [scope publishList];
        });
    }, ^(NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!scope.tracksToken.cleanup) return;
            scope.list.source = nil;
            scope.pageTracks = nil;
            if (error) error(failure);
        });
    });
    return token;
}

// Only the profile needs the preceding album request to distinguish its track
// policy from the offline provider. The page has its own CosmosItem policy.
%hook _TtC25Collection_DataLoaderImpl29CollectionEsperantoDataLoader
- (id)subscribeArtistAlbumsMetadataForArtistURL:(NSURL *)artist withPolicyProtocols:(NSArray *)fields
                                      options:(id)options completion:(id)completion onError:(id)error {
    if (libraryMode == ArtistOnly) return %orig;
    NSString *uri = fields.count == 1 && fields.firstObject == albumFields ? artistURI(artist) : nil;
    if (options) objc_setAssociatedObject(options, &profileKey, uri, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return %orig;
}

- (id)subscribeArtistTracksForArtistURL:(NSURL *)artist withPolicyProtocols:(NSArray *)fields
                               options:(id<SGArtistFetchOptions>)options completion:(SGTracksUpdate)completion onError:(SGArtistError)error {
    return subscribeArtistTracks((id)self, artist, fields, options, completion, error,
        ^id<SGArtistCancellation>(SGTracksUpdate update, SGArtistError failed) {
            return %orig(artist, fields, options, update, failed);
        });
}

- (id)subscribeArtistViewForArtistURL:(NSURL *)artist withMetadataProtocols:(NSArray *)fields
                    andTracksProtocols:(NSArray *)tracks options:(id)options completion:(SGMetadataUpdate)completion onError:(SGArtistError)error {
    if (libraryMode == ArtistOnly || tracks.count != 1 || tracks.firstObject != pageFields) return %orig;
    SGArtistScope *scope = takePage(self, artistURI(artist));
    if (!scope) return %orig;
    SGArtistToken *token = [SGArtistToken new];
    __block id<SGArtistCancellation> native;
    token.cleanup = ^{ [native cancel]; };
    scope.metadataUpdate = completion;
    scope.metadataToken = token;
    SGMetadataUpdate update = ^(id<SGArtistMetadata> metadata, id<SGArtistResponse> response) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!scope.metadataToken.cleanup || !scope.tracksToken.cleanup) return;
            scope.metadata = metadata;
            scope.metadataTracks = response;
            [scope publishMetadata];
        });
    };
    SGArtistError failed = ^(NSError *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!scope.metadataToken.cleanup || !scope.tracksToken.cleanup) return;
            scope.metadata = nil;
            scope.metadataTracks = nil;
            if (error) error(failure);
        });
    };
    native = %orig(artist, fields, tracks, options, update, failed);
    return token;
}
%end

@interface SGLikedTracks : NSObject
+ (NSURL *)artistTrackIn:(id)binder row:(NSInteger)row disabled:(BOOL *)disabled;
+ (NSURL *)artistContextIn:(id)binder;
+ (NSURL *)playbackContextIn:(id)binder shuffling:(BOOL *)shuffle;
@end

static SGArtistScope *artistScope(UITableView *table, NSURL *page) {
    SGArtistScope *available;
    for (SGArtistScope *scope in activePages) {
        if (!scope.tracksToken.cleanup) continue;
        if (scope.table == table && (!page || [scope.context isEqual:page])) return scope;
        if (!scope.table && [scope.context isEqual:page]) available = scope;
    }
    available.table = table;
    return available;
}

static SGArtistScope *searchScope(UITableView *table) {
    if (!activePages.count) return nil;
    SGArtistScope *scope = artistScope(table, nil);
    if (!scope && table.dataSource) scope = artistScope(table, [SGLikedTracks artistContextIn:table.dataSource]);
    return scope;
}

BOOL SGArtistSearchBound(UITableView *table, SGArtistControls *controls) {
    if (![controls matchesTable:table]) return NO;
    SGArtistScope *scope = searchScope(table);
    return !scope || scope.list == controls.list;
}

SGArtistControls *SGArtistSearch(UITableView *table, SGArtistControls *existing) {
    if (!activePages) return nil;
    SGArtistScope *scope = searchScope(table);
    // The first track identifies the subscription, but the page owns the controls even before it arrives.
    SGArtistList *list = existing.list ?: scope.list ?: [SGArtistList new];
    BOOL reordered = [list reloadOrder];
    BOOL publish = reordered;
    if (scope && scope.list != list) {
        publish |= scope.list.order != list.order || list.query.length;
        list.source = scope.list.source;
        scope.list = list;
    }
    if (publish) [scope publishList];
    if (!reordered && [existing matchesTable:table]) return existing;
    __weak UITableView *weakTable = table;
    return [[SGArtistControls alloc] initWithList:list changed:^{
        UITableView *table = weakTable;
        if (!table) return;
        SGArtistScope *current = artistScope(table, nil);
        [current publishList];
    }];
}

static void observeArtistCommand(id<SGPlaybackCommand> task, NSString *command, id player, SGArtistQueue *queue) {
    if (task) [queue submittedTo:player];
    if (![task respondsToSelector:@selector(addErrorCallback:on:)]) {
        SGLog(@"liked songs: artist %@ returned no observable task", command);
        return;
    }
    __weak id weakPlayer = player;
    [task addErrorCallback:^(NSError *error) {
        [queue rejectedBy:weakPlayer];
        SGLog(@"liked songs: artist %@ rejected (%@ %ld)", command, error.domain, (long)error.code);
    } on:dispatch_get_main_queue()];
}

// CollectionArtistTrack.contextURL is the page request URL. The list endpoint's
// URI describes different membership and must not identify these explicit tracks.
static BOOL playArtist(UITableView *table, NSURL *selected) {
    BOOL shuffle = NO;
    NSURL *page = [SGLikedTracks playbackContextIn:table.dataSource shuffling:&shuffle];
    SGArtistScope *scope = artistScope(table, page);
    if (scope.pageTracks && !scope.pageTracks.count) return YES;
    if (!page) {
        SGLog(@"liked songs: no unlocked artist playback context");
        return NO;
    }
    if (scope) {
        NSArray<id<SGArtistTrack>> *items = scope.pageTracks;
        if (!items.count) return items != nil;
        id<SGContextPlayer> player = SGPlayer();
        if (![player respondsToSelector:@selector(playContext:options:)]) return NO;
        SGArtistQueue *queue = [[SGArtistQueue alloc] initWithContext:page items:items];
        SGArtistCommand command = selected ? SGArtistPlay : [queue headerCommandFor:player state:SGPlayerState()];
        if (command != SGArtistPlay) {
            if (command == SGArtistResume) observeArtistCommand([player resume:nil], @"resume", player, nil);
            else observeArtistCommand([player pause:nil], @"pause", player, nil);
            return YES;
        }
        NSMutableArray<SPTPlayerTrack *> *tracks = [NSMutableArray array];
        BOOL found = NO;
        for (id<SGArtistTrack> item in items) {
            if (!item.isPlayStatePlayable || !item.URL) continue;
            NSURL *url = item.URL;
            SPTPlayerTrack *track = [[NSClassFromString(@"SPTPlayerTrack") alloc]
                initWithURI:url albumURI:item.albumURL artistURI:item.artists.firstObject.URL andUID:nil];
            if (!track) return NO;
            [tracks addObject:track];
            if ([url isEqual:selected]) found = YES;
        }
        if (!tracks.count || (selected && !found)) {
            SGLog(@"liked songs: artist selection unavailable (%lu playable of %lu)",
                (unsigned long)tracks.count, (unsigned long)items.count);
            return YES;
        }
        if (!selected) selected = tracks[shuffle ? arc4random_uniform((uint32_t)tracks.count) : 0].URI;
        SPTPlayerContext *context = SGTrackContext(tracks, page);
        SPTPlayOptions *options = SGTrackPlayOptions(selected, nil, shuffle);
        if (!context || !options) return NO;
        SGLog(@"liked songs: artist play %lu tracks, shuffle %d", (unsigned long)tracks.count, shuffle);
        observeArtistCommand([player playContext:context options:options], @"play", player, queue);
        return YES;
    }
    SGLog(@"liked songs: no active scope for artist playback context");
    return NO;
}

%hook _TtC27CollectionArtist_ArtistImpl31CollectionArtistTableViewBinder
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        NSURL *url = [SGLikedTracks artistTrackIn:self row:indexPath.row disabled:NULL];
        if (url && playArtist(table, url)) {
            [table deselectRowAtIndexPath:indexPath animated:YES];
            return;
        }
    }
    %orig;
}
%end

%hook _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView
- (void)uiButtonTapped {
    UIView *button = (id)self;
    if (activePages.count && [button.accessibilityIdentifier isEqualToString:@"header-play-button"]) {
        for (UIResponder *owner = button.nextResponder; owner; owner = owner.nextResponder) {
            UIResponder *page = owner;
            if ([owner isKindOfClass:UINavigationController.class]) {
                UINavigationController *navigation = (id)owner;
                if (![button isDescendantOfView:navigation.navigationBar]) break;
                page = navigation.topViewController;
            }
            if (!SGClassEndsWith(page.class, @"CollectionArtistViewController")) continue;
            static char tableKey;
            UITableView *table = (id)SGFindIdentifier([(UIViewController *)page viewIfLoaded], @"CollectionArtistView.tableView", &tableKey);
            if (table.dataSource && playArtist(table, nil)) return;
            break;
        }
    }
    %orig;
}
%end

%ctor {
    responseClass = NSClassFromString(@"_TtC25Collection_DataLoaderImpl28CollectionDataLoaderResponse");
    metadataClass = NSClassFromString(@"_TtC25Collection_DataLoaderImpl42CollectionDataLoaderArtistMetadataResponse");
    albumFields = objc_getProtocol("_TtP24Collection_DataLoaderAPI40SPTCollectionPlatformAlbumMetadataFields_");
    pageFields = objc_getProtocol("_TtP27CollectionArtist_ArtistImpl26CollectionArtistCosmosItem_");
    urlField = objc_getProtocol("_TtP24Collection_DataLoaderAPI29SPTCollectionPlatformFieldURL_");
    artistsField = objc_getProtocol("_TtP24Collection_DataLoaderAPI33SPTCollectionPlatformTrackArtists_");
    offlineField = objc_getProtocol("_TtP24Collection_DataLoaderAPI38SPTCollectionPlatformTrackOfflineState_");
    nameField = objc_getProtocol("_TtP24Collection_DataLoaderAPI30SPTCollectionPlatformFieldName_");
    albumNameField = objc_getProtocol("_TtP24Collection_DataLoaderAPI35SPTCollectionPlatformTrackAlbumName_");
    Class loader = NSClassFromString(@"_TtC25Collection_DataLoaderImpl29CollectionEsperantoDataLoader");
    Protocol *requestToken = objc_getProtocol("SPTCollectionPlatformDataLoaderRequestToken");
    if (!configureArtistLoader(loader, requestToken)) {
        SGLog(@"liked songs: artist collection loader unavailable");
        return;
    }
    class_addProtocol(SGArtistToken.class, requestToken);
    %init;
}
