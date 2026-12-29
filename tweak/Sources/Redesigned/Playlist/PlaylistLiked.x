// Spotify counts headerHeight before the page's model says "liked-songs". Adding the cover there gives
// the list the same inset as the header and lets Spotify collapse it as it does a regular playlist's.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDrawnCover.h"
#import "Redesigned/Library/SGRLikedArtwork.h"
#import "Shared/ContextMenu/SGMenuPageURI.h"
#import "Shared/ArtistProfile/SGArtistProfileStore.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Playlist.h"
#import <substrate.h>

BOOL SGRPlaylistModelIsLiked(id model) {
    return [SGRPageURI(model, @"formatListType") isEqual:@"liked-songs"];
}

BOOL SGRPlaylistModelIsLocalFiles(id model) {
    return [SGRPageURI(model, @"formatListType") isEqual:@"local-list"];
}

#pragma mark - the artwork

static NSString *const kArtworkURL = @"https://misc.scdn.co/liked-songs/liked-songs-640.png";
static UIImage *sArtwork;
static NSDate *sAsked;
static NSHashTable<UIView *> *sWaiting;
static const NSTimeInterval kRetrySeconds = 60;

static void waitForPicture(UIView *layout) {
    if (!sWaiting) sWaiting = [NSHashTable weakObjectsHashTable];
    [sWaiting addObject:layout];
}

static void coverChanged(void) {
    NSArray<UIView *> *waiting = sWaiting.allObjects;
    sWaiting = nil;
    for (UIView *layout in waiting) [layout setNeedsLayout];
}

static NSString *cachePath(NSString *name) {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:name];
}

static void download(NSURL *url, void (^done)(UIImage *image, NSData *data)) {
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length && data.length < 8 * 1024 * 1024 ? [UIImage imageWithData:data] : nil;
        if (!image) SGLog(@"redesign playlist: no cover (%ld)", (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{ done(image, data); });
    }] resume];
}

static void store(NSData *data, NSString *path, dispatch_block_t then) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
        if ([data writeToFile:path atomically:YES] && then) then();
    });
}

UIImage *SGRLikedSongsCover(NSInteger style) {
    return style ? SGRLikedArtworkForStyle(style) : sArtwork ?: SGRLikedGradient(SGRLikedDefault);
}

static UIImage *likedArtwork(UIView *layout) {
    waitForPicture(layout);
    NSInteger choice = SGRLikedStyle();
    if (choice || sArtwork) return SGRLikedSongsCover(choice);
    NSString *path = cachePath(@"SGR-liked-songs-640.png");
    if (!sAsked) sArtwork = [UIImage imageWithContentsOfFile:path];
    if (sArtwork) return sArtwork;
    if (sAsked && -sAsked.timeIntervalSinceNow < kRetrySeconds) return SGRLikedSongsCover(choice);
    sAsked = [NSDate date];
    download([NSURL URLWithString:kArtworkURL], ^(UIImage *image, NSData *data) {
        if (!image) return;
        sArtwork = image;
        store(data, path, nil);
        coverChanged();
    });
    return SGRLikedSongsCover(choice);
}

UIImage *SGRPlaylistDrawnCover(id model, UIView *layout) {
    return SGRPlaylistModelIsLocalFiles(model) ? SGRLocalFilesCover() : likedArtwork(layout);
}

#pragma mark - an artist's photo

static NSCache<NSString *, UIImage *> *sPhotos;
static NSHashTable<UIView *> *sArtistLayouts;
static NSMutableSet<NSString *> *sPhotosAsked;
static NSMutableDictionary<NSString *, NSDate *> *sPhotosFailed;
static const NSTimeInterval kPhotoAge = 7 * 24 * 60 * 60;
static const unsigned long long kPhotoBytes = 20 * 1000 * 1000;

static NSDate *lastUsed(NSURL *file) {
    NSDate *written = nil, *read = nil;
    [file getResourceValue:&written forKey:NSURLContentModificationDateKey error:NULL];
    [file getResourceValue:&read forKey:NSURLContentAccessDateKey error:NULL];
    return [written ?: NSDate.distantPast laterDate:read ?: NSDate.distantPast];
}

static void trimPhotos(NSURL *folder) {
    NSArray<NSURLResourceKey> *keys = @[NSURLFileSizeKey, NSURLContentModificationDateKey, NSURLContentAccessDateKey];
    NSArray<NSURL *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:keys
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL];
    unsigned long long total = 0;
    NSMutableDictionary<NSURL *, NSNumber *> *sizes = [NSMutableDictionary dictionary];
    for (NSURL *file in files) {
        NSNumber *size = nil;
        [file getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
        sizes[file] = size;
        total += size.unsignedLongLongValue;
    }
    if (total <= kPhotoBytes) return;
    NSMutableDictionary<NSURL *, NSDate *> *used = [NSMutableDictionary dictionary];
    for (NSURL *file in files) used[file] = lastUsed(file);
    for (NSURL *file in [used keysSortedByValueUsingSelector:@selector(compare:)]) {
        if (total <= kPhotoBytes) return;
        if (![lastUsed([NSURL fileURLWithPath:file.path]) isEqualToDate:used[file]]) continue;
        if ([NSFileManager.defaultManager removeItemAtURL:file error:NULL]) total -= sizes[file].unsignedLongLongValue;
    }
}

static NSString *artistIDOf(UIView *root) {
    static NSString *const kMark = @":collection:artist:";
    for (UIResponder *r = root; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *link = SGRPageURI(r, @"URI");
        NSRange mark = [link rangeOfString:kMark];
        if (!link || mark.location == NSNotFound) continue;
        NSString *artist = [link substringFromIndex:NSMaxRange(mark)];
        if (!SGSpotifyValidURI([@"spotify:artist:" stringByAppendingString:artist], @"artist")) continue;
        return artist;
    }
    return nil;
}

// The 640px photo differs from oEmbed's 320px one only by the size part of its name.
static NSURL *photoURL(NSData *json) {
    NSDictionary *answer = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL] : nil;
    NSString *address = [answer isKindOfClass:NSDictionary.class] ? answer[@"thumbnail_url"] : nil;
    if (![address isKindOfClass:NSString.class]) return nil;
    NSURL *url = [NSURL URLWithString:[address stringByReplacingOccurrencesOfString:@"ab67616100005174" withString:@"ab6761610000e5eb"]];
    BOOL spotifys = [url.host hasSuffix:@".spotifycdn.com"] || [url.host hasSuffix:@".scdn.co"];
    return [url.scheme isEqualToString:@"https"] && spotifys ? url : nil;
}

static void askForPhoto(NSString *artist, NSString *path) {
    void (^done)(UIImage *, NSData *) = ^(UIImage *image, NSData *data) {
        [sPhotosAsked removeObject:artist];
        sPhotosFailed[artist] = image ? nil : [NSDate date];
        if (image) {
            [sPhotos setObject:image forKey:artist];
            store(data, path, ^{ trimPhotos([NSURL fileURLWithPath:path.stringByDeletingLastPathComponent]); });
        }
        coverChanged();
    };
    NSURL *url = [NSURL URLWithString:[@"https://open.spotify.com/oembed?url=spotify:artist:" stringByAppendingString:artist]];
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *json, NSURLResponse *response, NSError *error) {
        NSURL *photo = photoURL(json);
        if (photo) {
            download(photo, done);
            return;
        }
        SGLog(@"redesign playlist: no photo for an artist (%ld)", (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, nil); });
    }] resume];
}

static void readPhoto(NSString *artist) {
    [sPhotosAsked addObject:artist];
    NSString *path = cachePath([NSString stringWithFormat:@"SGR-artists/%@.jpg", artist]);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *photo = [[UIImage imageWithContentsOfFile:path] imageByPreparingForDisplay];
        NSDate *written = photo ? [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL].fileModificationDate : nil;
        if (photo) [[NSURL fileURLWithPath:path] setResourceValue:NSDate.date forKey:NSURLContentAccessDateKey error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (photo) {
                [sPhotos setObject:photo forKey:artist];
                coverChanged();
            }
            if (photo && -written.timeIntervalSinceNow <= kPhotoAge) [sPhotosAsked removeObject:artist];
            else askForPhoto(artist, path);
        });
    });
}

UIImage *SGRPlaylistArtistPhoto(UIView *root, UIView *layout) {
    NSString *artist = artistIDOf(root);
    if (!artist) return likedArtwork(layout);
    if (!sArtistLayouts) sArtistLayouts = [NSHashTable weakObjectsHashTable];
    [sArtistLayouts addObject:layout];
    UIImage *poster = [SGArtistProfile forArtist:[@"spotify:artist:" stringByAppendingString:artist]].poster;
    if (poster) return poster;
    waitForPicture(layout);
    if (!sPhotos) {
        sPhotos = [NSCache new];
        sPhotos.countLimit = 8;
        sPhotosAsked = [NSMutableSet set];
        sPhotosFailed = [NSMutableDictionary dictionary];
    }
    UIImage *photo = [sPhotos objectForKey:artist];
    if (photo) return photo;
    NSDate *failed = sPhotosFailed[artist];
    if (![sPhotosAsked containsObject:artist] && (!failed || -failed.timeIntervalSinceNow > kRetrySeconds)) readPhoto(artist);
    return failed ? likedArtwork(layout) : nil;
}

#pragma mark - the header's height

// These Swift generics only exist once instantiated, and each has its own headerHeight implementation.
static CGFloat (*sOrigLikedHeight)(id, SEL), (*sOrigLocalHeight)(id, SEL), (*sOrigEpisodesHeight)(id, SEL);
static char kBaseHeight;
static const char *const kLikedImpl = "CollectionSongs_PlaylistImpl", *const kLocalImpl = "LocalFiles_LocalFilesHeaderImpl";
static const char *const kEpisodesImpl = "CollectionEpisodes_PlaylistImpl";

static BOOL isImpl(Class cls, const char *impl) {
    return strstr(class_getName(cls), impl) != NULL;
}

// On a 402pt screen the titles start at 344pt and 129pt. The artist's starts another 8pt higher
// and needs an extra 18pt for the count.
static const CGFloat kCoverRoom = 215, kCoverRoomWidth = 402, kArtistRoom = 26;

static CGFloat coverRoom(void) {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat width = MIN(screen.width, screen.height), room = kCoverRoom - SGRSpotifyCoverSide(kCoverRoomWidth);
    if (SGRPageFullCover(SGRKeyPlaylistFullCover)) return room + SGRSpotifyCoverSide(width);
    return room + SGRSquareCoverSide(width) + SGRSquareCoverTop(width) - 68;
}

static CGFloat roomierHeight(id controller, CGFloat height) {
    objc_setAssociatedObject(controller, &kBaseHeight, @(height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return height + coverRoom();
}

static CGFloat likedHeaderHeight(id self, SEL _cmd) {
    CGFloat height = sOrigLikedHeight(self, _cmd);
    return isImpl(object_getClass(self), kLikedImpl) ? roomierHeight(self, height) : height;
}

static CGFloat localHeaderHeight(id self, SEL _cmd) {
    CGFloat height = sOrigLocalHeight(self, _cmd);
    return isImpl(object_getClass(self), kLocalImpl) ? roomierHeight(self, height) : height;
}

static CGFloat episodesHeaderHeight(id self, SEL _cmd) {
    CGFloat height = sOrigEpisodesHeight(self, _cmd);
    return isImpl(object_getClass(self), kEpisodesImpl) ? roomierHeight(self, height) : height;
}

BOOL SGRPlaylistIsYourEpisodes(id controller) {
    return sOrigEpisodesHeight && controller && isImpl(object_getClass(controller), kEpisodesImpl);
}

// Fixed constraints can survive a fresh header count when the description arrives or disappears.
static void addRoom(UIView *view, CGFloat height, CGFloat bar, CGFloat room, BOOL sideways) {
    static char kAccessory, kApplied;
    for (NSLayoutConstraint *c in view.constraints) {
        if (c.firstAttribute != NSLayoutAttributeHeight || c.secondItem) continue;
        CGFloat upright = c.constant;
        NSNumber *applied = objc_getAssociatedObject(c, &kApplied);
        if (applied && fabs(c.constant - applied.doubleValue) < 0.5)
            upright = height + room + [objc_getAssociatedObject(c, &kAccessory) doubleValue];
        else if (fabs(upright - height) < 0.5 || fabs(upright - (height + bar)) < 0.5) upright += room;
        else if (!sideways || (fabs(upright - height - room) >= 0.5 && fabs(upright - height - room - bar) >= 0.5)) continue;
        CGFloat accessory = upright - height - room;
        CGFloat target = sideways ? SGRSidewaysHeaderHeight() + accessory : upright;
        if (fabs(c.constant - target) < 0.5) continue;
        objc_setAssociatedObject(c, &kAccessory, @(accessory), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(c, &kApplied, @(target), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        c.constant = target;
    }
}

void SGRPlaylistRaiseFixed(UIView *layout, CGFloat height, CGFloat bar, CGFloat room) {
    BOOL sideways = SGRSideways(layout);
    addRoom(layout, height, bar, room, sideways);
    for (UIView *v = layout.superview; v; v = v.superview) {
        if (!SGClassNamed(v.class, @"HeaderLayout")) continue;
        addRoom(v, height, bar, room, sideways);
        break;
    }
}

BOOL SGRPlaylistLikedFit(id controller, UIView *layout, CGFloat bar) {
    NSNumber *base = objc_getAssociatedObject(controller, &kBaseHeight);
    if (!base) return NO;
    SGRPlaylistRaiseFixed(layout, base.doubleValue, bar, coverRoom());
    return YES;
}

#pragma mark - the songs liked by one artist

static char kListedHeaderKey;

void SGRPlaylistArtistTighten(UITableView *list, UIView *layout) {
    if (![list isKindOfClass:UITableView.class]) return;
    NSHashTable *header = objc_getAssociatedObject(list, &kListedHeaderKey);
    if (header.anyObject != layout) {
        header = [NSHashTable weakObjectsHashTable];
        [header addObject:layout];
        objc_setAssociatedObject(list, &kListedHeaderKey, header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (list.tableHeaderView) return;
    // A table header replaces the grouped table's 35pt gap before the first song.
    static const CGFloat kArtistListTop = 9;
    UIView *strip = [[UIView alloc] initWithFrame:CGRectMake(0, 0, list.bounds.size.width, kArtistListTop)];
    strip.userInteractionEnabled = NO;
    list.tableHeaderView = strip;
}

NSString *SGRPlaylistArtistCount(UITableView *list) {
    if (![list isKindOfClass:UITableView.class]) return nil;
    static const CGFloat kHeading = 40;
    NSUInteger songs = 0, releases = 0;
    for (NSInteger i = 0; i < list.numberOfSections; i++) {
        NSUInteger rows = (NSUInteger)[list numberOfRowsInSection:i];
        if ([list rectForHeaderInSection:i].size.height < kHeading) songs += rows;
        else releases += rows;
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (songs) [parts addObject:[NSString stringWithFormat:songs == 1 ? SGL(@"playlist.liked.song", @"%lu song") : SGL(@"playlist.liked.songs", @"%lu songs"), (unsigned long)songs]];
    if (releases) [parts addObject:[NSString stringWithFormat:releases == 1 ? SGL(@"playlist.liked.release", @"%lu release") : SGL(@"playlist.liked.releases", @"%lu releases"), (unsigned long)releases]];
    return parts.count ? [parts componentsJoinedByString:@" • "] : nil;
}

void SGRPlaylistArtistListed(UITableView *list) {
    static char kRowsKey;
    Class release = NSClassFromString(@"SPTEncoreTableViewCell");
    for (UITableViewCell *cell in list.visibleCells) {
        if (cell.class == release) SGRClearCellPaint(cell);
    }
    UIView *layout = ((NSHashTable *)objc_getAssociatedObject(list, &kListedHeaderKey)).anyObject;
    if (!layout) return;
    NSUInteger rows = 0;
    for (NSInteger i = 0; i < list.numberOfSections; i++) rows = rows * 10007 + [list numberOfRowsInSection:i];
    if ([objc_getAssociatedObject(list, &kRowsKey) unsignedIntegerValue] == rows) return;
    objc_setAssociatedObject(list, &kRowsKey, @(rows), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [layout setNeedsLayout];
}

static char kSpotifysKey, kRaisedKey, kRaisedAtKey;

BOOL SGRPlaylistArtistFit(UIView *root, UIView *layout, UIScrollView *list) {
    NSLayoutConstraint *height = nil;
    for (NSLayoutConstraint *c in root.constraints) {
        if (c.firstAttribute != NSLayoutAttributeHeight || c.secondItem || c.relation != NSLayoutRelationEqual) continue;
        if ([c.firstItem isKindOfClass:UILayoutGuide.class]) height = c;
    }
    CGFloat was = height.constant;
    if (was < 1) return NO;
    BOOL ours = fabs([objc_getAssociatedObject(root, &kRaisedKey) doubleValue] - was) < 0.5;
    CGFloat base = ours ? [objc_getAssociatedObject(root, &kSpotifysKey) doubleValue] : was;
    CGFloat raised = SGRSideways(root) ? SGRSidewaysHeaderHeight() : base + coverRoom() + kArtistRoom;
    if (ours && fabs(raised - was) < 0.5) return YES;
    UIViewController *entity = nil;
    for (UIResponder *r = root; r && !entity; r = r.nextResponder) {
        if (SGClassNamed(r.class, @"SPTEntityHeaderViewController")) entity = (UIViewController *)r;
    }
    SEL update = NSSelectorFromString(@"forceLayoutUpdate");
    if (!SGWGMethodMatches(class_getInstanceMethod(entity.class, update), "v", @[])) return NO;
    objc_setAssociatedObject(root, &kSpotifysKey, @(base), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(root, &kRaisedKey, @(raised), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ((ours && list.contentOffset.y <= 1 - was) || !objc_getAssociatedObject(root, &kRaisedAtKey))
        objc_setAssociatedObject(root, &kRaisedAtKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *v = layout.superview; v && v != root; v = v.superview) {
        if (!SGClassNamed(v.class, @"HeaderLayout")) continue;
        for (NSLayoutConstraint *c in v.constraints) {
            if (c.firstAttribute == NSLayoutAttributeHeight && !c.secondItem && fabs(c.constant - was) < 0.5) c.constant = raised;
        }
    }
    height.constant = raised;
    // forceLayoutUpdate lays this header out again, so not inside its own pass.
    __weak UIViewController *weakEntity = entity;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (weakEntity) ((void (*)(id, SEL))objc_msgSend)(weakEntity, update);
    });
    return YES;
}

void SGRPlaylistArtistSettle(UIScrollView *list, UIView *root) {
    static const CFTimeInterval kOpening = 2;
    CFTimeInterval raisedAt = [objc_getAssociatedObject(root, &kRaisedAtKey) doubleValue];
    if (!list || raisedAt <= 0) return;
    if (CACurrentMediaTime() - raisedAt > kOpening || list.tracking || list.decelerating) {
        objc_setAssociatedObject(root, &kRaisedAtKey, @(-1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CGFloat rest = -list.adjustedContentInset.top;
    if (-rest < [objc_getAssociatedObject(root, &kRaisedKey) doubleValue] - 0.5 || list.contentOffset.y < rest + 0.5) return;
    list.contentOffset = CGPointMake(list.contentOffset.x, rest);
}

%hook SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation
- (id)initWithRootUIElements:(id)elements imageLoader:(id)loader contentComponent:(long long)component
               hasCreatorRow:(BOOL)creator shouldSnapToGrid:(BOOL)snap useEditIconPlaceholder:(BOOL)placeholder {
    Class cls = object_getClass(self);
    SEL sel = NSSelectorFromString(@"headerHeight");
    if (SGWGMethodMatches(class_getInstanceMethod(cls, sel), @encode(CGFloat), @[])) {
        if (!sOrigLikedHeight && isImpl(cls, kLikedImpl))
            MSHookMessageEx(cls, sel, (IMP)likedHeaderHeight, (IMP *)&sOrigLikedHeight);
        if (!sOrigLocalHeight && isImpl(cls, kLocalImpl))
            MSHookMessageEx(cls, sel, (IMP)localHeaderHeight, (IMP *)&sOrigLocalHeight);
        if (!sOrigEpisodesHeight && isImpl(cls, kEpisodesImpl))
            MSHookMessageEx(cls, sel, (IMP)episodesHeaderHeight, (IMP *)&sOrigEpisodesHeight);
    }
    return %orig;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class base = NSClassFromString(@"SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation");
    SEL init = NSSelectorFromString(@"initWithRootUIElements:imageLoader:contentComponent:hasCreatorRow:shouldSnapToGrid:useEditIconPlaceholder:");
    if (SGWGMethodMatches(class_getInstanceMethod(base, init), "@", @[@"@", @"@", @"q", @"B", @"B", @"B"])) {
        %init;
    }
    SGRequireClasses(@[@"SPTFreeTierPlaylistEncoreBaseHeaderControllerImplementation"]);
    for (NSString *name in @[SGArtistProfileDidChange, SGAccountDidChange])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (UIView *layout in sArtistLayouts.allObjects) [layout setNeedsLayout];
        }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRLikedStyleChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        coverChanged();
        UIImage *before = [note.object isKindOfClass:NSNumber.class] ? SGRLikedSongsCover([note.object integerValue]) : note.object;
        if (before) SGRLikedCoversChanged(before, SGRLikedSongsCover(SGRLikedStyle()));
    }];
}
