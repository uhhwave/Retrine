#import "../harness-wait.h"
#import "App/About/Backup.m"
#import "Shared/ArtworkManager/SGArtworkItems.h"
#import "Shared/ArtworkManager/SGFolderCovers.h"
#import <sys/stat.h>
#import "Redesigned/ArtworkStudio/SGRArtworkStudio.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import <unistd.h>

static NSURL *home;
static NSString *const album = @"spotify:album:0000000000000000000001";
static NSString *const artist = @"spotify:artist:0000000000000000000002";
static NSString *const unrelated = @"spotify:artist:0000000000000000000003";
static NSString *const revision = @"AAAAAAAA-1111-2222-3333-000000000000";
static BOOL interruptAdjustment, interruptDeletion;
int fixtureRenameat(int fromFD, const char *from, int toFD, const char *to) {
    if (interruptAdjustment) _exit(77);
    int result = renameat(fromFD, from, toFD, to);
    if (interruptDeletion && !result) _exit(78);
    return result;
}
@implementation SGPage
@end
void SGInsetForBars(UITableView *table) {}
UIColor *SGRAccent(void) { return UIColor.greenColor; }
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return home; }
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
CGFloat SGMotionPixels(void) { return 640; }
BOOL SGMotionValidEdition(id store, id identifier) { return NO; }
SGMotionTicket *SGMotionExactEdition(NSString *store, NSString *identifier, CGFloat pixels, void (^done)(NSURL *)) {
    HARNESS_FAIL(@"unexpected edition request");
}
void SGListCoverPublish(NSDictionary *snapshot) {}
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected metadata request");
}
void SGRestartSpotify(void) { HARNESS_FAIL(@"unexpected restart"); }
void SGPresentDark(UIViewController *controller) {}
void SGPresentInformation(UIViewController *owner, NSString *title, NSString *message) { HARNESS_FAIL(@"%@", message); }
void SGREditSavedArtistLogo(UIViewController *owner, NSString *uri, NSString *title) { HARNESS_FAIL(@"unexpected editor"); }
void SGROpenAlbumStudio(UIViewController *owner, NSString *uri, NSString *title, NSString *name, SGArtworkKind kind) {
    HARNESS_CHECK([uri isEqual:album] && [title isEqual:@"Sun"] && [name isEqual:@"North"] && kind == SGArtworkAlbumLogo);
}
UIViewController *SGTopController(void) { return nil; }
SGFlagCatalog SGGetFlagCatalog(void) { return (SGFlagCatalog){}; }
NSString *const SGFlagOverridePrefix = @"spotifyglass.flag.";
BOOL SGPrivatePreferenceKey(NSString *key) { return NO; }
BOOL SGIsMenuLayoutKey(NSString *key) { return NO; }
BOOL SGRMenuLayoutValid(NSString *key, NSDictionary *layout) { HARNESS_FAIL(@"unexpected menu key"); }
BOOL SGRMenuHighlightValueValid(NSString *key, NSObject *value) { HARNESS_FAIL(@"unexpected menu highlight key"); }
NSDictionary *SGDSPBackupPresets(id presets, BOOL importing) { HARNESS_FAIL(@"unexpected preset key"); }
BOOL SGDSPValidPresetMap(NSDictionary *map, BOOL tracks, NSDictionary *catalog) { HARNESS_FAIL(@"unexpected preset mappings"); }
NSString *SGDSPValuesDigest(NSDictionary *values) { HARNESS_FAIL(@"unexpected track override"); }
void SGDSPLeaveTrackPreset(void) {}
void SGDSPReloadTrackPresets(void) {}

static NSURL *file(NSString *path) { return [home URLByAppendingPathComponent:path]; }
static void directory(NSString *path) {
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:file(path) withIntermediateDirectories:YES attributes:nil error:nil]);
}
static NSArray *files(NSString *path) {
    return [NSFileManager.defaultManager contentsOfDirectoryAtPath:file(path).path error:nil];
}
static void seed(void) {
    directory(@"Covers");
    directory(@"ArtistLogos");
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2400,800) format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        UIRectFill(CGRectMake(120,80,1900,620));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(image) writeToURL:file(@"input.png") atomically:YES]);
    __block NSData *png;
    SGArtistLogoNormalize(file(@"input.png"), nil, ^(NSData *result, CGRect ink, NSError *error) {
        HARNESS_CHECK(result && !error && CGRectGetMinX(ink) > 0 && CGRectGetMaxX(ink) < 1);
        dispatch_async(dispatch_get_main_queue(), ^{ png = result; });
    });
    HARNESS_AWAIT(png != nil);
    NSString *base = [@"Covers/" stringByAppendingString:revision];
    HARNESS_CHECK([UIImageJPEGRepresentation(image, 0.9) writeToURL:file([base stringByAppendingString:@".still.jpg"]) atomically:YES]);
    HARNESS_CHECK([[@"master" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:file([base stringByAppendingString:@".mp4"]) atomically:YES]);
    NSDictionary *cover = @{album:@{@"kind":@"photo", @"revision":revision}};
    HARNESS_CHECK([cover writeToURL:file(@"Covers/choices.plist") error:nil]);
    NSDictionary *logo = @{@"generation":@2, @"artists":@{artist:@{@"revision":revision, @"rect":@[@0,@0,@1,@1],
        @"trim":@YES, @"offsetY":@2, @"scale":@1.5, @"tint":@1}}};
    HARNESS_CHECK([logo writeToURL:file(@"ArtistLogos/choices.plist") error:nil]);
    HARNESS_CHECK([png writeToURL:file([NSString stringWithFormat:@"ArtistLogos/%@.png", revision]) atomically:YES]);
    HARNESS_CHECK([png writeToURL:file(@"ArtistLogos/AAAAAAAA-1111-2222-3333-111111111111.png") atomically:YES]);
    HARNESS_CHECK(SGArtworkDesigns(nil) != nil);
    directory(@"ArtworkStudio/choices.plist");
    NSError *error = nil;
    HARNESS_CHECK(!SGArtworkSave(SGArtworkAlbumLogo, album, @"Sun", @"North", SGArtworkDefault, png, &error));
    HARNESS_CHECK(error && files(@"ArtworkStudio").count == 1 && !SGAlbumLogoRevisions(nil).count);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file(@"ArtworkStudio/choices.plist") error:nil]);
    SGArtworkDesign design = {0.25,0.75,1.25,SGArtworkGlow};
    HARNESS_CHECK(SGArtworkSave(SGArtworkAlbumLogo, album, @"Sun", @"North", design, png, nil));
    NSString *old = SGAlbumLogoRevisions(nil)[album];
    HARNESS_CHECK(SGArtworkSave(SGArtworkAlbumLogo, album, @"Sun", @"North", design, png, nil));
    HARNESS_CHECK(files(@"ArtworkStudio").count == 2 && ![files(@"ArtworkStudio") containsObject:[old stringByAppendingPathExtension:@"png"]]);
    HARNESS_CHECK([png writeToURL:file([NSString stringWithFormat:@"ArtworkStudio/%@.png", revision]) atomically:YES]);
}
static void directorySwap(BOOL symlink) {
    HARNESS_CHECK(SGAlbumLogoRevisions(nil)[album]);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *root = file(@"ArtworkStudio"), *original = file(@"original");
    HARNESS_CHECK([fm moveItemAtURL:root toURL:original error:nil]);
    NSString *target = symlink ? @"outside" : @"ArtworkStudio";
    directory(target);
    NSURL *manifest = [file(target) URLByAppendingPathComponent:@"choices.plist"];
    HARNESS_CHECK([fm linkItemAtURL:file(@"original/choices.plist") toURL:manifest error:nil]);
    if (symlink) HARNESS_CHECK([fm createSymbolicLinkAtURL:root withDestinationURL:file(target) error:nil]);
    NSData *before = [NSData dataWithContentsOfURL:manifest];
    NSError *error = nil;
    HARNESS_CHECK(!SGArtworkDesigns(&error) && error && !SGAlbumLogoRevisions(nil));
    __block BOOL read = NO;
    SGAlbumLogoRead(album, ^(UIImage *image) { HARNESS_CHECK(!image); read = YES; });
    HARNESS_AWAIT(read);
    HARNESS_CHECK(!SGArtworkForget(SGArtworkAlbumLogo, @[album], nil));
    HARNESS_CHECK(!SGArtworkSave(SGArtworkAlbumLogo, album, @"New", @"Owner", SGArtworkDefault,
        [NSData dataWithContentsOfURL:file(@"input.png")], nil));
    HARNESS_CHECK(files(target).count == 1 && [before isEqual:[NSData dataWithContentsOfURL:manifest]]);
    HARNESS_CHECK([fm removeItemAtURL:root error:nil]);
    HARNESS_CHECK([fm moveItemAtURL:original toURL:root error:nil]);
}
static void artistFailure(void) {
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:artist error:nil];
    SGArtworkDesign design = SGArtworkDefault;
    design.effect = SGArtworkGlow;
    HARNESS_CHECK(SGArtworkSave(SGArtworkArtistLogo, artist, @"Old", @"Old", design, nil, nil));
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *manifest = file(@"ArtworkStudio/choices.plist"), *old = file(@"saved.plist");
    HARNESS_CHECK([fm moveItemAtURL:manifest toURL:old error:nil]);
    directory(@"ArtworkStudio/choices.plist");
    NSSet *priorFiles = [NSSet setWithArray:files(@"ArtworkStudio")];
    __block BOOL finished = NO;
    SGArtworkSaveArtist(edit, @"New", file(@"input.png"), nil,
        (SGArtistLogoAdjustments){NO,1,0,SGArtistLogoTintOriginal}, SGArtworkDefault, ^(NSError *error) {
            HARNESS_CHECK([error.domain isEqual:NSPOSIXErrorDomain]);
            finished = YES;
        });
    HARNESS_AWAIT(finished);
    HARNESS_CHECK(!edit.superseded && [priorFiles isEqual:[NSSet setWithArray:files(@"ArtworkStudio")]]);
    HARNESS_CHECK([fm removeItemAtURL:manifest error:nil]);
    HARNESS_CHECK([fm moveItemAtURL:old toURL:manifest error:nil]);
}
static void interruptedFinalization(void) {
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:artist error:nil];
    HARNESS_CHECK([edit.revisionID isEqual:revision] && edit.adjustments.scale == 1.5 && SGArtistLogoChoiceGeneration(nil) == 2);
    HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:file(@"ArtistLogos/AAAAAAAA-1111-2222-3333-000000000000.png").path]);
    HARNESS_CHECK(SGArtworkReadDesign(SGArtworkRecord(SGArtworkArtistLogo, artist)).effect == SGArtworkGlow);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *manifest = file(@"ArtworkStudio/choices.plist"), *staged = file(@"staged.plist");
    SGArtworkDesign design = SGArtworkDefault;
    design.effect = SGArtworkMonochrome;
    __block BOOL finished = NO;
    SGArtworkSaveArtist(edit, @"Legacy", file(@"input.png"), nil,
        (SGArtistLogoAdjustments){YES,1,0,SGArtistLogoTintWhite}, design, ^(NSError *error) {
            HARNESS_CHECK(!error);
            finished = YES;
        });
    // Block only the final compaction. The pre-commit journal must already be sufficient.
    HARNESS_CHECK([fm moveItemAtURL:manifest toURL:staged error:nil]);
    directory(@"ArtworkStudio/choices.plist");
    HARNESS_AWAIT(finished);
    HARNESS_CHECK([fm removeItemAtURL:manifest error:nil]);
    HARNESS_CHECK([fm moveItemAtURL:staged toURL:manifest error:nil]);
}
static NSData *rgba(UIImage *image) {
    HARNESS_CHECK(image.CGImage);
    size_t w = CGImageGetWidth(image.CGImage), h = CGImageGetHeight(image.CGImage);
    NSMutableData *bytes = [NSMutableData dataWithLength:w*h*4];
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(bytes.mutableBytes, w, h, 8, w*4, rgb,
        kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    HARNESS_CHECK(ctx);
    CGContextDrawImage(ctx, CGRectMake(0,0,w,h), image.CGImage);
    CGContextRelease(ctx);
    return bytes;
}
static UIImage *offCentreLogo(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,100) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        UIRectFill(CGRectMake(150,5,40,40));
    }];
}
static void artistEffects(void) {
    UIImage *image = offCentreLogo();
    for (SGArtistLogoTint tint = SGArtistLogoTintWhite; tint <= SGArtistLogoTintAccent; tint++) {
        NSMutableSet *effects = [NSMutableSet set];
        for (SGArtworkEffect effect = SGArtworkShadow; effect <= SGArtworkMonochrome; effect++) {
            SGArtistLogoAdjustments a = {YES,1,0,tint};
            CGRect ink = CGRectMake(0.75,0.05,0.2,0.4);
            UIImage *paint = SGArtworkRenderLogo(image, (SGArtworkDesign){0,1,1,effect}, &ink, &a, SGRAccent(), 0);
            HARNESS_CHECK(a.tint == SGArtistLogoTintOriginal && !a.trim);
            NSData *pixels = rgba(paint);
            const uint8_t *p = pixels.bytes;
            NSUInteger opaque = 0, halo = 0;
            for (NSUInteger i = 0; i < pixels.length; i += 4) {
                if (p[i+3] == 255) {
                    opaque++;
                    if (tint == SGArtistLogoTintAccent) HARNESS_CHECK(p[i+1] > p[i]);
                    else HARNESS_CHECK(p[i] > 0);
                } else if (p[i+3]) halo++;
            }
            HARNESS_CHECK(opaque == 1600);
            if (effect == SGArtworkGlow || effect == SGArtworkShadow) {
                HARNESS_CHECK(halo && CGRectGetMaxX(ink) < 1 && CGRectGetMinY(ink) > 0);
            }
            HARNESS_CHECK(![effects containsObject:pixels]);
            [effects addObject:pixels];
        }
    }
}
static void rendering(UIImage *image) {
    SGArtworkDesign a = SGArtworkClamp((SGArtworkDesign){NAN, INFINITY, -INFINITY, 91});
    HARNESS_CHECK(a.x == 0.5 && a.y == 0.5 && a.scale == 1 && a.effect == SGArtworkOriginal);
    SGArtworkDesign b = SGArtworkClamp((SGArtworkDesign){-1, 8, 3, 0});
    HARNESS_CHECK(b.x == 0 && b.y == 1 && b.scale == 2);
    HARNESS_CHECK(SGArtworkClamp((SGArtworkDesign){0,0,-2,0}).scale == 0.5);
    NSMutableSet *outputs = [NSMutableSet set];
    for (SGArtworkEffect effect = SGArtworkOriginal; effect <= SGArtworkMonochrome; effect++) {
        SGArtworkDesign design = {0.5,0.5,1,effect};
        NSData *first = rgba(SGArtworkRender(image, design, 144, NO));
        HARNESS_CHECK([first isEqual:rgba(SGArtworkRender(image, design, 144, NO))]);
        if (effect == SGArtworkMonochrome) {
            const uint8_t *pixel = (const uint8_t *)first.bytes + (24 * 144 + 72) * 4;
            HARNESS_CHECK(pixel[0] == pixel[1] && pixel[1] == pixel[2] && pixel[3] == 255);
        }
        HARNESS_CHECK(![outputs containsObject:first]);
        [outputs addObject:first];
    }
    HARNESS_CHECK(outputs.count == 6);
    NSData *white = rgba(SGArtworkRender(image, (SGArtworkDesign){0.5,0.5,1,SGArtworkWhiteLogo}, 144, NO));
    const uint8_t *ink = (const uint8_t *)white.bytes + (24 * 144 + 72) * 4;
    HARNESS_CHECK(ink[0] == 255 && ink[1] == 255 && ink[2] == 255 && ink[3] == 255);
    artistEffects();
}
static void backup(void) {
    NSDictionary *expected = @{@"albumLogo/spotify:album:0000000000000000000001":
        @{@"title":@"Sun", @"artist":@"North", @"x":@0.25, @"y":@0.75, @"scale":@1.25, @"effect":@2},
        @"artistLogo/spotify:artist:0000000000000000000002":
        @{@"title":@"Legacy", @"artist":@"Legacy", @"x":@0.5, @"y":@0.5, @"scale":@1, @"effect":@5}};
    NSDictionary *exported = exportSettings(@{SGKeyArtworkDesigns:SGArtworkDesigns(nil)});
    HARNESS_CHECK([exported[SGKeyArtworkDesigns] isEqual:expected]);
    NSData *json = [NSJSONSerialization dataWithJSONObject:exported options:0 error:nil];
    HARNESS_CHECK(SGArtworkRestore(@{}, nil));
    NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
    HARNESS_CHECK(!importSettings([NSJSONSerialization JSONObjectWithData:json options:0 error:nil], store, @{}));
    HARNESS_CHECK([SGArtworkDesigns(nil) isEqual:expected]);
    NSMutableDictionary *white = [expected[@"albumLogo/spotify:album:0000000000000000000001"] mutableCopy];
    white[@"effect"] = @6;
    HARNESS_CHECK(SGArtworkValidDesigns(@{@"albumLogo/spotify:album:0000000000000000000001":white}));
    HARNESS_CHECK(!SGArtworkValidDesigns(@{@"artistLogo/spotify:artist:0000000000000000000002":white}));
    for (NSDictionary *change in @[@{@"scale":@YES}, @{@"y":@1.1}, @{@"effect":@1.3}, @{@"effect":@7}, @{@"file":@"logo.png"}, @{@"x":NSNull.null}]) {
        NSMutableDictionary *invalid = [expected.allValues.firstObject mutableCopy];
        [invalid addEntriesFromDictionary:change];
        NSDictionary *payload = @{SGKeyArtworkDesigns:@{expected.allKeys.firstObject:invalid}};
        HARNESS_CHECK(!exportSettings(payload).count && importSettings(payload, store, @{}) != nil);
        HARNESS_CHECK([SGArtworkDesigns(nil) isEqual:expected]);
    }
}
static void verify(void) {
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:artist error:nil];
    HARNESS_CHECK(edit.revisionID && ![edit.revisionID isEqual:revision] && SGArtistLogoChoiceGeneration(nil) == 3);
    HARNESS_CHECK(SGArtworkReadDesign(SGArtworkRecord(SGArtworkArtistLogo, artist)).effect == SGArtworkMonochrome);
    NSNumber *excluded = nil;
    HARNESS_CHECK(SGAlbumLogoRevisions(nil).count == 1 && files(@"ArtworkStudio").count == 2);
    HARNESS_CHECK([file(@"ArtworkStudio") getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue);
    __block UIImage *logo;
    SGAlbumLogoRead(album, ^(UIImage *image) { HARNESS_CHECK(image); logo = image; });
    HARNESS_AWAIT(logo != nil);
    HARNESS_CHECK(logo.size.width == 1200 && logo.size.height == 400);
    rendering(logo);
    backup();
    NSArray *items = SGArtworkItems(nil);
    HARNESS_CHECK(items.count == 3 && [SGArtworkCount() isEqual:@"3"]);
    UITableViewController *manager = (id)SGRArtworkManager();
    [manager loadViewIfNeeded];
    HARNESS_CHECK([manager tableView:manager.tableView numberOfRowsInSection:0] == 3);
    UISearchBar *search = (id)manager.tableView.tableHeaderView;
    HARNESS_CHECK([search isKindOfClass:UISearchBar.class] && search.bounds.size.height > 0);
    search.text = @"glow";
    [search.delegate searchBar:search textDidChange:search.text];
    HARNESS_CHECK([manager tableView:manager.tableView numberOfRowsInSection:0] == 1);
    [manager tableView:manager.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    NSMutableArray *rest = [NSMutableArray array];
    for (SGArtworkItem *item in items) {
        if ([item matches:@"north" filter:SGArtworkAlbumLogo]) {
            HARNESS_CHECK([item matches:@"sun" filter:SGArtworkAll] && [item matches:@"glow" filter:SGArtworkAll]);
            HARNESS_CHECK(![item matches:@"north" filter:SGArtworkCover]);
            HARNESS_CHECK(SGArtworkDelete(@[item], nil));
        } else {
            HARNESS_CHECK([item matches:item.kind == SGArtworkCover ? album : artist filter:item.kind]);
            __block UIImage *thumb;
            [item thumbnailWithAccent:SGRAccent() done:^(UIImage *image) { HARNESS_CHECK(image); thumb = image; }];
            HARNESS_AWAIT(thumb != nil);
            if (item.kind == SGArtworkCover) HARNESS_CHECK(SGAlbumCoverPassiveStillURL(album));
            [rest addObject:item];
        }
    }
    HARNESS_CHECK([SGArtworkCount() isEqual:@"2"] && !SGArtworkRecord(SGArtworkAlbumLogo, album) && files(@"ArtworkStudio").count == 1);
    HARNESS_CHECK(SGArtworkSave(SGArtworkArtistLogo, @"spotify:artist:0000000000000000000003", @"Gone", nil, SGArtworkDefault, nil, nil));
    HARNESS_CHECK(SGArtworkSave(SGArtworkCover, @"spotify:album:0000000000000000000004", @"Gone", nil, SGArtworkDefault, nil, nil));
    HARNESS_CHECK(SGArtworkDelete(rest, nil));
    HARNESS_CHECK([SGArtworkCount() isEqual:@"0"] && files(@"ArtistLogos").count == 1);
}
static void seedArtists(void) {
    directory(@"ArtistLogos");
    NSURL *png = file(@"logo.png");
    HARNESS_CHECK([UIImagePNGRepresentation(offCentreLogo()) writeToURL:png atomically:YES]);
    __block BOOL saved = NO;
    SGArtistLogoEdit *first = [SGArtistLogoEdit beginForArtist:artist error:nil];
    SGArtworkSaveArtist(first, @"Keep", png, nil, (SGArtistLogoAdjustments){NO,1,0,SGArtistLogoTintOriginal},
        (SGArtworkDesign){0.5,0.5,1,SGArtworkGlow}, ^(NSError *error) { HARNESS_CHECK(!error); saved = YES; });
    HARNESS_AWAIT(saved);
    saved = NO;
    [[SGArtistLogoEdit beginForArtist:unrelated error:nil] importFile:png progress:nil done:^(NSError *error) {
        HARNESS_CHECK(!error);
        saved = YES;
    }];
    HARNESS_AWAIT(saved);
}
static void beforeAdjustmentRename(void) {
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:artist error:nil];
    HARNESS_CHECK(edit.revisionID);
    interruptAdjustment = YES;
    __block BOOL completed = NO;
    SGArtworkSaveArtist(edit, @"Rejected", nil, nil, (SGArtistLogoAdjustments){YES,2,12,SGArtistLogoTintWhite},
        (SGArtworkDesign){0,1,2,SGArtworkGlass}, ^(NSError *error) { completed = YES; });
    HARNESS_AWAIT(completed);
    HARNESS_FAIL(@"missed adjustment interruption");
}
static void removeUnrelated(void) {
    HARNESS_CHECK(SGArtworkReadDesign(SGArtworkRecord(SGArtworkArtistLogo, artist)).effect == SGArtworkGlow);
    SGArtistLogoEdit *other = [SGArtistLogoEdit beginForArtist:unrelated error:nil];
    HARNESS_CHECK(other.revisionID && !SGArtworkRecord(SGArtworkArtistLogo, unrelated));
    HARNESS_CHECK([other remove:nil]);
}
static void afterDeletionRename(void) {
    NSArray<SGArtworkItem *> *items = SGArtworkItems(nil);
    HARNESS_CHECK(items.count == 1 && [items.firstObject.uri isEqual:artist]);
    HARNESS_CHECK([items.firstObject.title isEqual:@"Keep"] && items.firstObject.design.effect == SGArtworkGlow);
    SGArtistLogoAdjustments current = [SGArtistLogoEdit beginForArtist:artist error:nil].adjustments;
    HARNESS_CHECK(!current.trim && current.scale == 1 && current.offsetY == 0 && current.tint == SGArtistLogoTintOriginal);
    interruptDeletion = YES;
    NSError *error = nil;
    SGArtworkDelete(items, &error);
    HARNESS_FAIL(@"missed deletion interruption: %@", error);
}
static void recoverDeletion(void) {
    HARNESS_CHECK([files(@"ArtistLogos") filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF ENDSWITH '.png'"]].count == 1);
    HARNESS_CHECK([SGArtworkItems(nil) isEqual:@[]]);
    HARNESS_CHECK([files(@"ArtistLogos") isEqual:@[@"choices.plist"]]);
    HARNESS_CHECK([SGArtworkDesigns(nil) isEqual:@{}]);
    NSDictionary *disk = [NSDictionary dictionaryWithContentsOfURL:file(@"ArtworkStudio/choices.plist") error:nil];
    HARNESS_CHECK([disk[@"designs"] isEqual:@{}]);
    puts("Artwork studio: rejected adjustment stayed rejected after unrelated deletion; interrupted final deletion reclaimed PNG and design on reopen.");
}
static BOOL painted(UIImage *image) {
    NSData *pixels = rgba(image);
    for (NSUInteger i = 3; i < pixels.length; i += 4) if (((const uint8_t *)pixels.bytes)[i]) return YES;
    return NO;
}
static void albumThumbnail(void) {
    SGArtworkDesign design = {0,0.5,1,SGArtworkOriginal};
    HARNESS_CHECK(SGArtworkSave(SGArtworkAlbumLogo, album, @"Edge", nil, design, UIImagePNGRepresentation(offCentreLogo()), nil));
    NSArray<SGArtworkItem *> *items = SGArtworkItems(nil);
    HARNESS_CHECK(items.count == 1 && items.firstObject.kind == SGArtworkAlbumLogo);
    __block UIImage *preview, *thumbnail;
    SGAlbumLogoRead(album, ^(UIImage *image) {
        CGRect ink = CGRectMake(0,0,1,1);
        SGArtistLogoAdjustments adjustments = {NO,1,0,SGArtistLogoTintOriginal};
        preview = SGArtworkRenderLogo(image, design, &ink, &adjustments, nil, 0);
        HARNESS_CHECK(painted(preview));
    });
    [items.firstObject thumbnailWithAccent:SGRAccent() done:^(UIImage *image) {
        HARNESS_CHECK(painted(image));
        thumbnail = image;
    }];
    HARNESS_AWAIT(preview && thumbnail);
    puts("Artwork studio: right-quarter album logo with focus X=0 retained ink in the manager thumbnail and editor/header renderer.");
}
static NSString *const folder = @"spotify:user:one.9-x_:folder:0123456789abcdef";
static NSString *const other = @"spotify:user:two:folder:0123456789abcdef";
static NSString *const choicesPath = @"FolderCovers/choices.plist";
static NSString *const orphan = @"FolderCovers/AAAAAAAA-1111-2222-3333-000000000000.jpg";

static void folderSave(void) {
    directory(@"FolderCovers");
    HARNESS_AWAIT([SGFolderCovers knownEmpty]);
    NSURL *input = file(@"photo.png");
    HARNESS_CHECK([UIImagePNGRepresentation(offCentreLogo()) writeToURL:input atomically:YES]);
    for (NSString *bad in @[@"", album, @"Music", @"0123456789abcdef", @"https://example.org/image.jpg",
        @"spotify:folder:0123456789abcdef", @"spotify:user::folder:0123456789abcdef",
        @"spotify:user:a:b:folder:0123456789abcdef", @"spotify:user:a/b:folder:0123456789abcdef",
        @"spotify:user:a b:folder:0123456789abcdef", @"spotify:user:a\tb:folder:0123456789abcdef",
        @"spotify:user:a%20b:folder:0123456789abcdef", @"spotify:user:a:folder:0123456789ABCDEF",
        @"spotify:user:a:folder:0123456789abcde", @"spotify:user:a:folder:0123456789abcdef0",
        @"spotify:user:a:folder:0123456789abcdef\n", @"spotify:user:a:folder:0123456789abcdef?x"]) {
        HARNESS_CHECK(!SGValidFolderURI(bad) && ![SGFolderEdit begin:bad]);
        HARNESS_CHECK(![SGFolderCovers revisionForURI:bad] && ![SGFolderCovers remove:[NSSet setWithObject:bad] error:nil]);
    }
    HARNESS_CHECK([[SGFolderEdit begin:folder] save:input title:@"First"] == SGFolderEditCommitted);
    HARNESS_CHECK(![SGFolderCovers knownEmpty]);
    NSString *initial = [SGFolderCovers revisionForURI:folder];
    HARNESS_CHECK(initial && ![SGFolderCovers revisionForURI:other]);
    NSData *before = [NSData dataWithContentsOfURL:file(choicesPath)];
    HARNESS_CHECK(before.length > 8 && !memcmp(before.bytes, "bplist00", 8));
    directory(@"FolderCovers/choices.plist.partial");
    HARNESS_CHECK([[SGFolderEdit begin:folder] save:input title:@"Failed"] == SGFolderEditFailed);
    HARNESS_CHECK([before isEqual:[NSData dataWithContentsOfURL:file(choicesPath)]] && files(@"FolderCovers").count == 3);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file(@"FolderCovers/choices.plist.partial") error:nil]);
    HARNESS_CHECK([[SGFolderEdit begin:folder] save:file(choicesPath) title:@"Invalid"] == SGFolderEditFailed);
    HARNESS_CHECK([[SGFolderCovers revisionForURI:folder] isEqual:initial]);
    SGFolderEdit *pending = [SGFolderEdit begin:folder];
    HARNESS_CHECK([[SGFolderEdit begin:folder] save:input title:@"Updated"] == SGFolderEditCommitted);
    NSString *replacement = [SGFolderCovers revisionForURI:folder];
    HARNESS_CHECK(replacement && ![replacement isEqual:initial] && files(@"FolderCovers").count == 2);
    NSData *published = [NSData dataWithContentsOfURL:file(choicesPath)];
    HARNESS_CHECK([pending save:input title:@"Late"] == SGFolderEditSuperseded);
    HARNESS_CHECK([replacement isEqual:[SGFolderCovers revisionForURI:folder]]);
    HARNESS_CHECK([published isEqual:[NSData dataWithContentsOfURL:file(choicesPath)]]);
    struct stat st;
    HARNESS_CHECK(!lstat(file(@"FolderCovers").fileSystemRepresentation, &st) && (st.st_mode & ALLPERMS) == 0700);
    for (NSString *entry in files(@"FolderCovers")) {
        NSURL *url = [file(@"FolderCovers") URLByAppendingPathComponent:entry];
        HARNESS_CHECK(!lstat(url.fileSystemRepresentation, &st) && (st.st_mode & ALLPERMS) == 0600);
    }
    HARNESS_CHECK([NSFileManager.defaultManager copyItemAtURL:file(choicesPath) toURL:file(orphan) error:nil]);
    puts("PASS canonical folder keys, isolated users, modes, atomic failure preservation and replacement");
}
static void folderReopen(void) {
    HARNESS_CHECK(![SGFolderCovers knownEmpty]);
    HARNESS_CHECK([[SGFolderCovers titles][folder] isEqual:@"Updated"] && files(@"FolderCovers").count == 2);
    HARNESS_CHECK(![SGFolderCovers knownEmpty]);
    HARNESS_CHECK([[SGFolderEdit begin:other] save:file(@"photo.png") title:@"Second"] == SGFolderEditCommitted);
    NSArray<SGArtworkItem *> *items = SGArtworkItems(nil);
    HARNESS_CHECK(items.count == 2 && [items.firstObject.uri isEqual:other]);
    HARNESS_CHECK([items.lastObject matches:@"updated" filter:SGArtworkFolder]);
    HARNESS_CHECK(![items.lastObject matches:@"updated" filter:SGArtworkCover]);
    UITableViewController *manager = (id)SGRFolderCoverManager();
    [manager loadViewIfNeeded];
    HARNESS_CHECK([manager tableView:manager.tableView numberOfRowsInSection:0] == 2);
    __block UIImage *preview;
    [items.lastObject thumbnailWithAccent:nil done:^(UIImage *image) { preview = image; }];
    HARNESS_AWAIT(preview);
    puts("PASS newer folder replacement and its photo survived a delayed import and restart");
    HARNESS_CHECK([SGArtworkDesigns(nil) isEqual:@{}]);
    HARNESS_CHECK([NSFileManager.defaultManager copyItemAtURL:file(choicesPath) toURL:file(orphan) error:nil]);
    SGFolderEdit *pending = [SGFolderEdit begin:other];
    HARNESS_CHECK(SGArtworkDelete(@[items.firstObject], nil));
    NSData *removed = [NSData dataWithContentsOfURL:file(choicesPath)];
    HARNESS_CHECK([pending save:file(@"photo.png") title:@"Late"] == SGFolderEditSuperseded);
    HARNESS_CHECK([removed isEqual:[NSData dataWithContentsOfURL:file(choicesPath)]]);
    HARNESS_CHECK(![SGFolderCovers revisionForURI:other] && [SGFolderCovers revisionForURI:folder]);
    HARNESS_CHECK(files(@"FolderCovers").count == 2);
    HARNESS_AWAIT([manager tableView:manager.tableView numberOfRowsInSection:0] == 1);
}
static void folderAfterRemoval(void) {
    HARNESS_CHECK(([[SGFolderCovers titles] isEqual:@{folder:@"Updated"}]));
    HARNESS_CHECK([SGFolderCovers revisionForURI:folder] && ![SGFolderCovers revisionForURI:other]);
    puts("PASS folder removal survived a delayed import and restart");
    __block UIImage *loaded;
    [SGFolderCovers load:folder done:^(UIImage *image) { loaded = image; }];
    HARNESS_AWAIT(loaded);
    NSData *saved = [NSData dataWithContentsOfURL:file(choicesPath)];
    HARNESS_CHECK([saved writeToURL:file(@"saved.plist") atomically:YES]);
    HARNESS_CHECK([@"broken" writeToURL:file(choicesPath) atomically:NO encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK(![SGFolderCovers revisionForURI:folder]);
    HARNESS_CHECK(![SGFolderCovers knownEmpty]);
    __block BOOL rejected = NO;
    [SGFolderCovers load:folder done:^(UIImage *image) {
        HARNESS_CHECK(!image);
        rejected = YES;
    }];
    HARNESS_AWAIT(rejected);
    puts("PASS orphan cleanup, portable isolation, manager filter, thumbnail, live removal and corrupt manifest");
}
static void folderCorrupt(void) {
    HARNESS_CHECK(![SGFolderCovers titles] && [[SGFolderEdit begin:folder] save:file(@"photo.png") title:nil] == SGFolderEditFailed);
    HARNESS_CHECK(![SGFolderCovers remove:[NSSet setWithObject:folder] error:nil] && files(@"FolderCovers").count == 2);
    HARNESS_CHECK(![SGFolderCovers knownEmpty]);
    HARNESS_CHECK([[NSData dataWithContentsOfURL:file(@"saved.plist")] writeToURL:file(choicesPath) atomically:NO]);
    HARNESS_CHECK([SGFolderCovers revisionForURI:folder] && ![SGFolderCovers knownEmpty]);
    HARNESS_CHECK([[SGFolderEdit begin:folder] remove] == SGFolderEditCommitted);
    HARNESS_CHECK([SGFolderCovers knownEmpty]);
    NSData *empty = [NSData dataWithContentsOfURL:file(choicesPath)];
    HARNESS_CHECK([@"invalid" writeToURL:file(choicesPath) atomically:NO encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK(![SGFolderCovers titles] && ![SGFolderCovers knownEmpty]);
    HARNESS_CHECK([empty writeToURL:file(choicesPath) atomically:NO]);
    HARNESS_CHECK([SGFolderCovers titles] && [SGFolderCovers knownEmpty]);
    puts("PASS corrupt manifest on restart preserved media and rejected writes");
}
int main(int argc, char **argv) {
    @autoreleasepool {
        home = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        if (!strcmp(argv[2], "folder-save")) { folderSave(); return 0; }
        if (!strcmp(argv[2], "folder-reopen")) { folderReopen(); return 0; }
        if (!strcmp(argv[2], "folder-after-removal")) { folderAfterRemoval(); return 0; }
        if (!strcmp(argv[2], "folder-corrupt")) { folderCorrupt(); return 0; }
        if (!strcmp(argv[2], "seed-artists")) { seedArtists(); return 0; }
        if (!strcmp(argv[2], "interrupt-adjustment")) { beforeAdjustmentRename(); return 0; }
        if (!strcmp(argv[2], "remove-unrelated")) { removeUnrelated(); return 0; }
        if (!strcmp(argv[2], "interrupt-deletion")) { afterDeletionRename(); return 0; }
        if (!strcmp(argv[2], "recover-deletion")) { recoverDeletion(); return 0; }
        if (!strcmp(argv[2], "album-thumbnail")) { albumThumbnail(); return 0; }
        if (!strcmp(argv[2], "seed")) { seed(); return 0; }
        if (!strcmp(argv[2], "directory")) { directorySwap(NO); return 0; }
        if (!strcmp(argv[2], "symlink")) { directorySwap(YES); return 0; }
        if (!strcmp(argv[2], "artist-failure")) { artistFailure(); return 0; }
        if (!strcmp(argv[2], "artist-cleanup")) { interruptedFinalization(); return 0; }
        if (!strcmp(argv[2], "reopened")) {
            HARNESS_CHECK(files(@"Covers").count == 1 && files(@"ArtistLogos").count == 1 && files(@"ArtworkStudio").count == 1);
            HARNESS_CHECK([SGArtworkDesigns(nil) isEqual:@{}] && [SGArtworkItems(nil) isEqual:@[]]);
            puts("Artwork studio: directory swaps rejected, failed artist replacement preserved, offline thumbnails and six effects verified, zero orphan media or designs on reopen.");
            return 0;
        }
        @autoreleasepool { verify(); }
        HARNESS_AWAIT(files(@"Covers").count == 1);
        puts("Artwork studio: legacy choices, logo publication and recovery, rendering, backup, search, filters and deletion passed.");
    }
    return 0;
}
