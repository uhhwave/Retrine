// Whether the user follows the page's artist, read from Spotify's collection state (following saves the
// artist to the collection) rather than the Follow button, whose only state is its localized title.
// The provider is the one Spotify's own code uses, kept weakly.
#import "Core/SGCore.h"
#import "Shared/ArtistProfile/SGArtistFollow.h"

@protocol SGRCollectionState <NSObject>
+ (id)saved;
- (NSInteger)rawValue;
@end

@protocol SGRCollectionStateProvider <NSObject>
- (id)subscribeCollectionStateForURL:(NSURL *)url completion:(void (^)(id state, NSError *error))completion;
@end

static __weak id sg_provider;

// Called from wherever Spotify reaches for its provider, any thread.
static void keepProvider(id provider) {
    if (!provider || ![provider respondsToSelector:@selector(subscribeCollectionStateForURL:completion:)]) return;
    static NSMutableSet<NSString *> *logged;
    @synchronized (NSObject.class) {
        if (provider == sg_provider) return;
        sg_provider = provider;
        if (!logged) logged = [NSMutableSet set];
        NSString *name = NSStringFromClass([provider class]);
        if ([logged containsObject:name]) return;
        [logged addObject:name];
    }
    SGLog(@"artist: collection state from %@", NSStringFromClass([provider class]));
}

static __weak id sg_platform;

static id currentProvider(void) {
    id provider;
    @synchronized (NSObject.class) {
        provider = sg_provider;
    }
    if (!provider && [sg_platform respondsToSelector:@selector(stateProvider)]) {
        provider = [sg_platform performSelector:@selector(stateProvider)];
        keepProvider(provider);
    }
    return provider;
}

%group LegacyPlatform
%hook SPTCollectionPlatformImplementation
- (id)initWithCosmosDataLoader:(id)loader isGatedEntityRelationsEnabled:(BOOL)gated {
    id platform = %orig;
    sg_platform = platform;
    return platform;
}
- (id)stateProvider {
    id provider = %orig;
    keepProvider(provider);
    return provider;
}
%end

%end

%hook _TtC23Collection_PlatformImpl22CollectionPlatformImpl
- (id)stateProvider {
    id provider = %orig;
    keepProvider(provider);
    return provider;
}
%end

%group MigrationPlatform
%hook _TtC23Collection_PlatformImpl27CollectionPlatformMigration
- (id)stateProvider {
    id provider = %orig;
    keepProvider(provider);
    return provider;
}
%end

%end

%hook _TtC26AlignedCuration_CommonImpl21ACUCollectionPlatform
- (id)stateProvider {
    id provider = %orig;
    keepProvider(provider);
    return provider;
}
%end

%hook _TtC23Collection_PlatformImpl35CollectionPlatformStateProviderImpl
- (id)subscribeCollectionStateForURL:(id)url completion:(id)completion {
    keepProvider(self);
    return %orig;
}
- (id)subscribeCollectionStateForURLs:(id)urls completion:(id)completion {
    keepProvider(self);
    return %orig;
}
- (id)subscribeCollectionStateForURL:(id)url inContextURL:(id)context completion:(id)completion {
    keepProvider(self);
    return %orig;
}
- (id)subscribeCollectionStateForURLs:(id)urls inContextURL:(id)context completion:(id)completion {
    keepProvider(self);
    return %orig;
}
%end

%hook _TtC26AlignedCuration_CommonImpl25ACUEsperantoStateProvider
- (id)subscribeCollectionStateForURL:(id)url completion:(id)completion {
    keepProvider(self);
    return %orig;
}
- (id)subscribeCollectionStateForURLs:(id)urls completion:(id)completion {
    keepProvider(self);
    return %orig;
}
- (id)subscribeCollectionStateForURL:(id)url inContextURL:(id)context completion:(id)completion {
    keepProvider(self);
    return %orig;
}
- (id)subscribeCollectionStateForURLs:(id)urls inContextURL:(id)context completion:(id)completion {
    keepProvider(self);
    return %orig;
}
%end

// The Follow element asks Curation's provider, which wraps the collection one.
%group CurationProvider
%hook _TtC21Curation_PlatformImpl30CUPStateProviderImplementation
- (id)subscribeCollectionStateForURL:(id)url inContext:(id)context completion:(id)completion {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), "collectionPlatformStateProvider");
    if (ivar) keepProvider(object_getIvar(self, ivar));
    return %orig;
}
%end

%end

#pragma mark - one subscription per page

// Held by the page, so the subscription ends with it.
@interface SGRFollowWatch : NSObject
@property (nonatomic, copy) NSURL *uri;
@property (nonatomic, strong) id token;
@property (nonatomic) BOOL subscribed;
@property (nonatomic) NSInteger following;   // -1 until the first state arrives
@property (nonatomic, copy) void (^changed)(void);
@end

@implementation SGRFollowWatch
- (void)dealloc {
    if ([_token respondsToSelector:@selector(cancel)]) [_token cancel];
}
@end

static char kWatchKey;

static void subscribe(SGRFollowWatch *watch, id provider) {
    Class stateClass = NSClassFromString(@"SPTCollectionPlatformState");
    if (![stateClass respondsToSelector:@selector(saved)]) return;
    id<SGRCollectionState> saved = [(Class<SGRCollectionState>)stateClass saved];
    if (![saved respondsToSelector:@selector(rawValue)]) return;
    NSInteger savedMask = saved.rawValue;
    if (!savedMask) return;
    __weak SGRFollowWatch *weakWatch = watch;
    NSURL *uri = watch.uri;
    watch.subscribed = YES;
    SGLog(@"artist: follow subscribes for %@ on %@", uri.absoluteString, NSStringFromClass([provider class]));
    watch.token = [(id<SGRCollectionStateProvider>)provider subscribeCollectionStateForURL:uri completion:^(id state, NSError *error) {
        if (error || ![state respondsToSelector:@selector(rawValue)]) {
            SGLog(@"artist: follow state for %@ unreadable: %@ %@", uri.absoluteString, [state class], SGErrorCode(error));
            return;
        }
        NSInteger raw = [(id<SGRCollectionState>)state rawValue];
        BOOL following = (raw & savedMask) == savedMask;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRFollowWatch *current = weakWatch;
            if (!current || current.following == following) return;
            SGLog(@"artist: follow state %ld for %@", (long)raw, uri.absoluteString);
            current.following = following;
            if (current.changed) current.changed();
        });
    }];
}

BOOL SGArtistFollowing(UIView *page, NSString *identity, BOOL *following, dispatch_block_t changed) {
    if (!page) return NO;
    SGRFollowWatch *watch = objc_getAssociatedObject(page, &kWatchKey);
    if (watch && ![watch.uri.absoluteString isEqual:identity]) {
        objc_setAssociatedObject(page, &kWatchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        watch = nil;
    }
    if (!identity) return NO;
    if (!watch) {
        watch = [SGRFollowWatch new];
        watch.uri = [NSURL URLWithString:identity];
        watch.following = -1;
        objc_setAssociatedObject(page, &kWatchKey, watch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    watch.changed = changed;
    id provider = watch.subscribed ? nil : currentProvider();
    if (provider) subscribe(watch, provider);
    if (watch.following < 0) return NO;
    if (following) *following = watch.following == 1;
    return YES;
}

%ctor {
    if (!SGRedesignedUI() && !SGFlag(SGKeyArtistFollowHeart, NO)) return;
    if (class_getInstanceMethod(objc_getClass("SPTCollectionPlatformImplementation"), @selector(stateProvider))) {
        %init(LegacyPlatform);
    }
    if (class_getInstanceMethod(objc_getClass("_TtC23Collection_PlatformImpl27CollectionPlatformMigration"), @selector(stateProvider))) {
        %init(MigrationPlatform);
    }
    if (class_getInstanceMethod(objc_getClass("_TtC21Curation_PlatformImpl30CUPStateProviderImplementation"), @selector(subscribeCollectionStateForURL:inContext:completion:))) {
        %init(CurationProvider);
    }
    %init;
    SGRequireClasses(@[@"SPTCollectionPlatformState", @"_TtC23Collection_PlatformImpl35CollectionPlatformStateProviderImpl"]);
}
