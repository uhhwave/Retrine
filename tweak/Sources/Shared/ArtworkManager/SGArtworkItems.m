#import "SGArtworkItems.h"
#import "SGFolderCovers.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGArtistLogos.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"

@implementation SGArtworkItem
- (instancetype)initWithKind:(SGArtworkKind)kind uri:(NSString *)uri folderTitle:(NSString *)title {
    if (!(self = [super init])) return nil;
    _kind = kind;
    _uri = uri.copy;
    if (kind == SGArtworkFolder) {
        _title = title.length ? title.copy : _uri;
        return self;
    }
    NSDictionary *row = SGArtworkRecord(kind, uri);
    _title = [row[@"title"] length] ? row[@"title"] : uri;
    _artist = row[@"artist"];
    _design = SGArtworkReadDesign(row);
    return self;
}
- (BOOL)matches:(NSString *)query filter:(SGArtworkKind)kind {
    return (!kind || kind == _kind) && (!query.length || [_title localizedStandardContainsString:query] ||
        [_artist localizedStandardContainsString:query] || [_uri localizedStandardContainsString:query] ||
        (_kind != SGArtworkFolder && [SGArtworkEffectName(_design.effect) localizedStandardContainsString:query]));
}
- (void)thumbnailWithAccent:(UIColor *)accent done:(void (^)(UIImage *))done {
    if (_kind == SGArtworkFolder) {
        [SGFolderCovers load:_uri done:done];
        return;
    }
    static const CGFloat thumbnailPixels = 144;
    void (^deliver)(UIImage *) = ^(UIImage *thumb) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(thumb); });
    };
    if (_kind == SGArtworkCover) {
        NSURL *file = SGAlbumCoverPassiveStillURL(_uri);
        SGArtistLogoPerformMedia(^{
            UIImage *image = file ? [UIImage imageWithContentsOfFile:file.path] : nil;
            deliver(SGArtworkRender(image, self.design, thumbnailPixels, YES));
        });
        return;
    }
    void (^drawLogo)(UIImage *, CGRect, SGArtistLogoAdjustments) = ^(UIImage *image, CGRect rect, SGArtistLogoAdjustments draft) {
        SGArtistLogoPerformMedia(^{
            CGRect ink = rect;
            SGArtistLogoAdjustments adjustments = draft;
            deliver(SGArtworkRenderLogo(image, self.design, &ink, &adjustments, accent, thumbnailPixels));
        });
    };
    if (_kind == SGArtworkAlbumLogo) {
        SGAlbumLogoRead(_uri, ^(UIImage *image) {
            drawLogo(image, CGRectMake(0,0,1,1), (SGArtistLogoAdjustments){NO, self.design.scale, 0, SGArtistLogoTintOriginal});
        });
    } else {
        BOOL legacy = !SGArtworkRecord(_kind, _uri);
        SGArtistLogoPerformMedia(^{
            SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:self.uri error:nil];
            SGArtistLogoRead(edit, ^(UIImage *image, NSError *error) {
                SGArtistLogoAdjustments adjustments = edit.adjustments;
                if (!legacy) adjustments.scale = self.design.scale;
                drawLogo(image, edit.trimRect, adjustments);
            });
        });
    }
}
@end

NSArray *SGArtworkItems(NSError **error) {
    NSArray *covers = SGAlbumCoverURIs(error);
    if (!covers) return nil;
    NSArray *logos = SGAlbumLogoRevisions(error).allKeys;
    if (!logos) return nil;
    NSArray *artists = SGArtistLogoURIs(error);
    if (!artists) return nil;
    NSMutableArray *items = [NSMutableArray array];
    SGArtworkKind kind = SGArtworkCover;
    NSDictionary *folders = [SGFolderCovers titles];
    for (NSArray *uris in @[covers, logos, artists, folders.allKeys ?: @[]]) {
        for (NSString *uri in uris) [items addObject:[[SGArtworkItem alloc] initWithKind:kind uri:uri folderTitle:folders[uri]]];
        kind++;
    }
    [items sortUsingComparator:^NSComparisonResult(SGArtworkItem *a, SGArtworkItem *b) {
        NSComparisonResult result = [a.title localizedStandardCompare:b.title];
        return result ?: [a.uri compare:b.uri];
    }];
    return items;
}
BOOL SGArtworkDelete(NSArray<SGArtworkItem *> *items, NSError **error) {
    if (!items.count) return YES;
    NSArray *saved = SGArtworkItems(error);
    if (!saved) return NO;
    NSMutableDictionary<NSNumber *, NSMutableSet *> *selected = [NSMutableDictionary dictionary];
    for (SGArtworkItem *item in items) {
        if (!selected[@(item.kind)]) selected[@(item.kind)] = [NSMutableSet set];
        [selected[@(item.kind)] addObject:item.uri];
    }
    NSMutableIndexSet *remaining = [NSMutableIndexSet indexSet];
    for (SGArtworkItem *item in saved)
        if (![selected[@(item.kind)] containsObject:item.uri]) [remaining addIndex:item.kind];
    NSSet *folders = selected[@(SGArtworkFolder)];
    if (folders.count && ![SGFolderCovers remove:folders error:error]) return NO;
    if (folders.count && selected.count == 1) return YES;
    for (SGArtworkKind kind = SGArtworkCover; kind <= SGArtworkArtistLogo; kind++) {
        NSSet *uris = selected[@(kind)];
        if (!uris.count && remaining.count) continue;
        BOOL all = ![remaining containsIndex:kind];
        if (kind == SGArtworkCover) {
            if (all) {
                if (!SGAlbumCoverRemoveAll(error)) return NO;
            } else for (NSString *uri in uris) if (!SGAlbumCoverRemove(uri, error)) return NO;
        } else if (kind == SGArtworkArtistLogo) {
            if (!SGArtworkDeleteArtists(uris, all, error)) return NO;
            continue;
        }
        if (!SGArtworkForget(kind, all ? nil : uris.allObjects, error)) return NO;
    }
    return YES;
}
static NSString *countText;
NSString *SGArtworkCount(void) {
    if (!countText) {
        NSArray *items = SGArtworkItems(nil);
        if (items) countText = @(items.count).stringValue;
    }
    return countText;
}
__attribute__((constructor)) static void followChoices(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:SGFolderCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        countText = nil;
    }];
    [center addObserverForName:SGArtworkStudioChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        countText = nil;
    }];
    [center addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        countText = nil;
        if (!SGAlbumCoverMotionChanged(note)) return;
        for (NSString *uri in note.userInfo[SGAlbumCoverChangedURIsKey]) {
            NSError *error = nil;
            if (!SGAlbumCoverPeekRecord(uri) && !SGArtworkForget(SGArtworkCover, @[uri], &error))
                NSLog(@"[Retrine] cover design: %@", error);
        }
    }];
    [center addObserverForName:SGArtistLogosDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        countText = nil;
        NSError *error = nil;
        if (note.object && ![SGArtistLogoEdit beginForArtist:note.object error:&error].revisionID && !error)
            SGArtworkForget(SGArtworkArtistLogo, @[note.object], &error);
        if (!note.object) SGArtworkForget(SGArtworkArtistLogo, nil, &error);
        if (error) NSLog(@"[Retrine] artist design: %@", error);
    }];
}
