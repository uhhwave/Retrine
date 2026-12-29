#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "LyricsSourceState.h"
#import "LyricsCache.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Settings/SGPageStyle.h"
#import "Headers/SPTPlayer.h"

static NSMutableDictionary<NSString *, NSString *> *sg_credits;
static SGLyricsRecency sg_creditOrder;
// Spotify's own has_lyrics per track, as its metadata said. The player's metadata is read many
// times a second while a list scrolls, so a value already noted costs one lookup and no write.
static NSMutableDictionary<NSString *, NSNumber *> *sg_spotifyHas;
static SGLyricsRecency sg_spotifyHasOrder = {.limit = 200, .ttl = SGLyricsMemoSeconds};

void SGLyricsInitializeMetadata(NSUInteger keptTracks) {
    sg_credits = [NSMutableDictionary dictionary];
    sg_creditOrder.limit = keptTracks;
    sg_spotifyHas = [NSMutableDictionary dictionary];
}

NSInteger SGLyricsSpotifyHas(NSString *trackID) {
    SGLyricsSourcesSetUp();
    if (!trackID) return -1;
    @synchronized (sg_spotifyHas) {
        NSNumber *has = SGLyricsCacheGet(sg_spotifyHas, &sg_spotifyHasOrder, trackID);
        return has ? has.integerValue : -1;
    }
}

void SGLyricsNoteSpotifyHas(NSString *trackID, BOOL has) {
    SGLyricsSourcesSetUp();
    if (!trackID.length) return;
    @synchronized (sg_spotifyHas) {
        NSNumber *noted = sg_spotifyHas[trackID];
        if (noted && noted.boolValue == has && [NSDate.date timeIntervalSinceDate:sg_spotifyHasOrder.saved[trackID]] < SGLyricsMemoSeconds) return;
        SGLyricsCachePut(sg_spotifyHas, &sg_spotifyHasOrder, trackID, @(has));
    }
}

// The player knows every track it has played by name, which is what every source but Musixmatch
// searches by. The track is looked up by id rather than compared with the one playing now: a lyrics
// request often lands a beat before the player moves on to its track, and comparing then left the
// query nameless. A track the player has not reported starts with nothing, and the first source
// that matches by id fills the rest in.
// Main queue. Small: a name is only needed until the track's walk has started.
static NSMutableDictionary<NSString *, NSArray<NSString *> *> *sg_names;
static SGLyricsRecency sg_nameOrder = {.limit = 64};

void SGLyricsNoteTrackNames(NSString *trackID, NSString *title, NSString *artist) {
    if (!trackID.length || !title.length || !artist.length) return;
    if (!sg_names) sg_names = NSMutableDictionary.dictionary;
    SGLyricsCachePut(sg_names, &sg_nameOrder, trackID, @[title, artist]);
}

SGLyricsQuery *SGLyricsQueryFor(NSString *trackID) {
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.trackID = trackID;
    // A local file is named by its own key: its tags, and the names the user gave it over them.
    NSDictionary *local = SGLocalFileInfo(trackID);
    if (local) {
        query.title = local[@"title"];
        query.artist = local[@"artist"];
        query.album = local[@"album"];
        query.seconds = [local[@"seconds"] integerValue];
        return query;
    }
    SPTPlayerTrack *track = SGKaraokeTrackFor(trackID);
    if (!track) {
        NSArray<NSString *> *names = SGLyricsCacheGet(sg_names, &sg_nameOrder, trackID);
        query.title = names.firstObject;
        query.artist = names.lastObject;
        return query;
    }
    query.title = track.trackTitle;
    query.artist = track.artistName;
    NSDictionary<NSString *, NSString *> *metadata = track.metadata;
    query.video = [metadata[@"media.type"] isEqual:@"video"];
    // With "every track" on, the metadata hook has just noted Spotify's own verdict and forced has_lyrics on;
    // off, nothing notes it and has_lyrics is Spotify's own.
    id has = metadata[@"has_lyrics"];
    if (has && SGLyricsSpotifyHas(trackID) < 0) SGLyricsNoteSpotifyHas(trackID, [@"true" isEqual:has]);
    id album = metadata[@"album_title"];
    id length = metadata[@"duration"];
    if ([album isKindOfClass:NSString.class]) query.album = album;
    if ([length respondsToSelector:@selector(integerValue)]) query.seconds = [length integerValue] / 1000;
    // Read as Spotify's own -[NSDictionary spt_metadata_isExplicit] does. A track the player has only the id of has no length either.
    id explicit = metadata[@"is_explicit"];
    query.clean = length && !([explicit respondsToSelector:@selector(boolValue)] && [explicit boolValue]);
    if (metadata) query.mark = [NSString stringWithFormat:@"%@, %@ length", explicit ?: @"not there", length ? @"with a" : @"no"];
    return query;
}

NSString *SGLyricsRawCreditFor(NSString *trackID) {
    SGLyricsSourcesSetUp();
    @synchronized (sg_credits) { return trackID ? SGLyricsCacheGet(sg_credits, &sg_creditOrder, trackID) : nil; }
}

NSString *SGLyricsCreditFor(NSString *trackID) {
    return SGLyricsRawCreditFor(NSThread.isMainThread ? SGKaraokeLinesTrack(trackID) : trackID);
}

void SGLyricsSetCredit(NSString *trackID, NSString *name) {
    SGLyricsSourcesSetUp();
    if (!trackID.length) return;
    @synchronized (sg_credits) {
        SGLyricsCachePut(sg_credits, &sg_creditOrder, trackID, name ?: @"Spotify");
    }
}

void SGLyricsForgetCredit(NSString *trackID) {
    @synchronized (sg_credits) { SGLyricsCacheRemove(sg_credits, &sg_creditOrder, trackID); }
}

// The links of a credit as a menu at the credit itself. An edit menu, as a tap elsewhere cannot open a button's menu
// below iOS 17.4.
@interface SGLyricsCreditMenu : NSObject <UIEditMenuInteractionDelegate>
@property (nonatomic, copy) NSArray<SGLyricsLink *> *links;
@property (nonatomic) CGRect target;
@property (nonatomic) UIUserInterfaceStyle style;   // the host's own, given back after
@end

@implementation SGLyricsCreditMenu

- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction menuForConfiguration:(UIEditMenuConfiguration *)configuration
               suggestedActions:(NSArray<UIMenuElement *> *)suggested {
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    for (SGLyricsLink *link in self.links) {
        NSURL *url = link.url;
        [actions addObject:[UIAction actionWithTitle:link.title image:nil identifier:nil handler:^(UIAction *action) {
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        }]];
    }
    return [UIMenu menuWithChildren:actions];
}

- (CGRect)editMenuInteraction:(UIEditMenuInteraction *)interaction targetRectForConfiguration:(UIEditMenuConfiguration *)configuration {
    return self.target;
}

- (void)editMenuInteraction:(UIEditMenuInteraction *)interaction willDismissMenuForConfiguration:(UIEditMenuConfiguration *)configuration
                   animator:(id<UIEditMenuInteractionAnimating>)animator {
    UIUserInterfaceStyle style = self.style;
    [animator addCompletion:^{
        interaction.view.overrideUserInterfaceStyle = style;
        [interaction.view removeInteraction:interaction];
    }];
}

@end

void SGLyricsOpenCreditLinks(NSArray<SGLyricsLink *> *links, UIView *from) {
    if (!links.count) return;
    if (links.count == 1) {
        [UIApplication.sharedApplication openURL:links.firstObject.url options:@{} completionHandler:nil];
        return;
    }
    // A label takes no touches, and its menu neither: the menu hangs from the first view over it that does.
    UIView *host = from;
    while (!host.userInteractionEnabled && host.superview) host = host.superview;
    if (!host.window) return;
    static char kCreditMenuKey;
    SGLyricsCreditMenu *menu = [SGLyricsCreditMenu new];
    menu.links = links;
    menu.target = [from convertRect:from.bounds toView:host];
    UIEditMenuInteraction *interaction = [[UIEditMenuInteraction alloc] initWithDelegate:menu];
    objc_setAssociatedObject(interaction, &kCreditMenuKey, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);   // the delegate is weak
    // The menu takes its host's appearance, which outside Spotify's pages is the system's, over lyrics that are dark.
    menu.style = host.overrideUserInterfaceStyle;
    host.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [host addInteraction:interaction];
    CGPoint source = CGPointMake(CGRectGetMidX(menu.target), CGRectGetMinY(menu.target));
    [interaction presentEditMenuWithConfiguration:[UIEditMenuConfiguration configurationWithIdentifier:nil sourcePoint:source]];
}
