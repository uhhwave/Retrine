#import "../album-notes/catalog-boundary.h"
#import "motion-view-stubs.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Artist/Artist.h"
#import "Redesigned/Artist/ArtistArtwork.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/ArtistProfile/SGArtistProfileClip.h"
#ifndef SG_PROFILE_HARNESS
#import "../shared/no-artist-profile.h"
#endif

static BOOL motionOn = YES;
static BOOL requestedPhoto, requestedMotion;
#ifndef SG_PROFILE_HARNESS
static NSUInteger scanVisits, siblingVisits;
static UIView *sibling;
@interface LateShelf : UIView <SGRArtistReleaseTitles>
@end
@implementation LateShelf
- (NSArray<NSString *> *)sgr_releaseTitles { return @[@"Dawn FM"]; }
@end
#endif
static NSMutableArray *pending, *requestedTitles;
static char kMoreKey;
BOOL SGEnabled(NSString *key) { return motionOn; }
NSString *SGRArtistURI(UIView *page, NSString *identifier) { return identifier; }
#ifndef SG_PROFILE_HARNESS
BOOL SGFlag(NSString *key, BOOL fallback) { return [key isEqual:@"spotifyglass.artistPhotoFade"] || fallback; }
#endif
CGFloat SGMotionPixels(void) { return 720; }
BOOL SGRReduceMotion(void) { return NO; }
void SGRArtistSetArtwork(UIView *view, UIImage *image) {}
const NSTimeInterval SGRCrossfade = 0.35;
SGRArtworkField *SGRArtistField(UIView *view) { return nil; }
UIView *SGRArtistPageOf(UIView *view) {
    while (view.superview) view = view.superview;
    return view;
}
#ifndef SG_PROFILE_HARNESS
void SGForEachView(UIView *view, void (^visit)(UIView *)) {
    if (!view) return;
    scanVisits++;
    if (view == sibling) siblingVisits++;
    visit(view);
    for (UIView *child in view.subviews) SGForEachView(child, visit);
}
#endif
UIView *SGRFindByIdentifier(UIView *view, NSString *identifier, const void *key) {
    BOOL match = [identifier hasSuffix:@"*"] ?
        [view.accessibilityIdentifier hasPrefix:[identifier substringToIndex:identifier.length - 1]] :
        [view.accessibilityIdentifier isEqual:identifier];
    if (match) return view;
    for (UIView *child in view.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, NULL);
        if (found) return found;
    }
    return nil;
}
NSString *SGRFirstLabelText(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    for (UIView *child in view.subviews) {
        NSString *text = SGRFirstLabelText(child);
        if (text.length) return text;
    }
    return nil;
}
BOOL SGMotionArtistHasMatch(NSString *pageID, NSString *artist) {
    return [pageID isEqual:@"Components.UI.ContextMenuButton-cached"];
}
void SGMotionArtistArtwork(NSString *pageID, NSString *name, NSArray *titles, BOOL tracks, CGFloat pixels, BOOL photo, BOOL motion,
                          void (^done)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome)) {
    if (tracks) CHECK(([titles containsObject:@"Billie Jean"] && [titles containsObject:@"Beat It"]));
    requestedPhoto = photo;
    requestedMotion = motion;
    [pending addObject:[done copy]];
    [requestedTitles addObject:[titles copy]];
}
@interface HeaderMotionBoundary : NSObject
@property (nonatomic, strong) UIImage *visiblePoster;
@property (nonatomic, strong) NSURL *file;
- (void)showFile:(NSURL *)file;
@end
@implementation HeaderMotionBoundary
- (void)showFile:(NSURL *)file { self.file = file; }
@end
static const CGFloat kBar = 100;
@interface SGRArtistHero : UIView {
@public
    UIImageView *_picture, *_artwork;
    UIImage *_applePhoto;
    NSArray *_artistSources;
    BOOL _artistMotion;
    NSString *_artistIdentity;
    SGRArtistArtworkRequest *_request;
    HeaderMotionBoundary *_motion;
    SGArtistProfile *_profile;
    SGArtistProfileClip *_localClip;
    __weak UIView *_profileHeader;
}
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name;
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name cell:(UICollectionViewCell *)cell;
- (void)takeArtwork:(UIImageView *)source late:(BOOL)late;
@end
@interface SGRArtistHero (ImageBoundary)
- (void)sgr_showPhoto:(UIImage *)image;
@end

// Compile the production orchestration method, not a second implementation of
// its identity/settings/request gates. Only image rendering is a test boundary.
#define SG_ARTIST_HEADER_ARTWORK_TEST 1
#import "../../tweak/Sources/Redesigned/Artist/ArtistHeader.x"

@implementation SGRArtistHero (ImageBoundary)
- (void)sgr_showPhoto:(UIImage *)image { _picture.image = image; }
@end

static void row(UIView *page, NSString *title, NSString *plays) {
    UIView *row = [UIView new];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    [page addSubview:row];
    UILabel *name = [UILabel new], *subtitle = [UILabel new];
    name.accessibilityIdentifier = @"EncoreConsumerMobile.View.Granular.Title";
    name.text = title;
    subtitle.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label";
    subtitle.text = plays ?: @"앨범 • 2020";
    if (plays) {
        UIView *indicator = [UIView new];
        indicator.accessibilityIdentifier = @"Components.UI.PlayIndicator";
        [row addSubview:indicator];
    }
    [row addSubview:name];
    [row addSubview:subtitle];
}
static UIImage *picture(UIColor *color) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)]
        imageWithActions:^(UIGraphicsImageRendererContext *context) { [color setFill]; UIRectFill(CGRectMake(0, 0, 1, 1)); }];
}
#ifndef SG_PROFILE_HARNESS
int main(void) {
    @autoreleasepool {
        pending = [NSMutableArray array];
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSDictionary *artistFirst = @{SGKeyArtistPhotoSources:@[@"applemusic", @"spotify"], SGKeyMotionSources:@[@"canvas"]};
        [defaults setVolatileDomain:artistFirst forName:NSArgumentDomain];
        requestedTitles = [NSMutableArray array];
        UIView *page = [UIView new], *header = [UIView new], *more = [UIView new];
        [page addSubview:header]; [header addSubview:more];
        NSString *identity = @"Components.UI.ContextMenuButton-first";
        more.accessibilityIdentifier = identity;
        SGRArtistHero *hero = [SGRArtistHero new];
        hero->_request = [SGRArtistArtworkRequest new];
        hero->_picture = [UIImageView new];
        hero->_artwork = [UIImageView new];
        hero->_artwork.image = picture(UIColor.greenColor);
        hero->_motion = [HeaderMotionBoundary new];
        UICollectionViewCell *first = [UICollectionViewCell new], *second = [UICollectionViewCell new];
        sibling = [UIView new];
        [page addSubview:sibling];
        [page addSubview:first];
        [page addSubview:second];
        [hero updateAppleArtwork:header name:@"Michael Jackson" cell:first];
        CHECK(siblingVisits == 1 && pending.count == 0);
        row(first.contentView, @"Billie Jean", @"3,433,745,138");
        [hero updateAppleArtwork:header name:@"Michael Jackson" cell:first];
        CHECK(pending.count == 0);
        row(second.contentView, @"Beat It", @"1,000,000");
        UIView *otherPage = [UIView new];
        [otherPage addSubview:second];
        scanVisits = 0;
        [hero updateAppleArtwork:header name:@"Michael Jackson" cell:second];
        CHECK(scanVisits == 0 && pending.count == 0);
        [page addSubview:second];
        [hero updateAppleArtwork:header name:@"Michael Jackson" cell:second];
        CHECK(siblingVisits == 1 && pending.count == 1);
        scanVisits = 0;
        UIImage *apple = picture(UIColor.redColor);
        NSURL *clip = [NSURL fileURLWithPath:@"/fixture/header.mp4"];
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
        [hero updateAppleArtwork:header name:@"Michael Jackson"];
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[0])(apple, clip, SGMotionArtistArtworkFinished);
        CHECK(hero->_picture.image == hero->_artwork.image && hero->_motion.file == nil);
        more.accessibilityIdentifier = identity;
        [hero updateAppleArtwork:header name:@"Michael Jackson"];
        CHECK(hero->_picture.image == apple && [hero->_motion.file isEqual:clip]);
        for (NSUInteger layout = 0; layout < 100; layout++) [hero updateAppleArtwork:header name:@"Michael Jackson"];
        CHECK(scanVisits == 0 && pending.count == 1);

        [defaults setVolatileDomain:@{SGKeyArtistPhotoSources:@[@"spotify"], SGKeyMotionSources:@[@"applemusic"]} forName:NSArgumentDomain];
        motionOn = NO;
        [first removeFromSuperview];
        [second removeFromSuperview];
        UICollectionViewCell *host = [UICollectionViewCell new];
        [page addSubview:host];
        row(sibling, @"After Hours", nil);
        row(sibling, @"Starboy", nil);
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-second";
        for (NSUInteger layout = 0; layout < 100; layout++) [hero updateAppleArtwork:header name:@"Another Artist"];
        CHECK(scanVisits == 0 && pending.count == 1);
        [defaults setVolatileDomain:artistFirst forName:NSArgumentDomain];
        motionOn = YES;
        [hero updateAppleArtwork:header name:@"Another Artist" cell:host];
        CHECK(siblingVisits == 2 && pending.count == 2);
        CHECK(hero->_picture.image == hero->_artwork.image && hero->_motion.file == nil);
        [host addSubview:[LateShelf new]];
        [hero updateAppleArtwork:header name:@"Another Artist" cell:host];
        CHECK(siblingVisits == 2 && pending.count == 2);
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[1])(nil, nil, SGMotionArtistArtworkNeedsEvidence);
        // No further layout: NeedsEvidence must immediately use the rows which
        // arrived in flight, rather than waiting for another scroll.
        CHECK(pending.count == 3);
        CHECK([requestedTitles[2] containsObject:@"Dawn FM"]);
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[2])(nil, nil, SGMotionArtistArtworkNeedsEvidence);
        [hero updateAppleArtwork:header name:@"Another Artist" cell:host];
        CHECK(siblingVisits == 2 && pending.count == 3);
        [hero updateAppleArtwork:header name:@"Another Artist"];
        CHECK(siblingVisits == 3 && pending.count == 3);
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-third";
        [hero updateAppleArtwork:header name:@"Third Artist" cell:host];
        CHECK(siblingVisits == 4 && pending.count == 4);
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[3])(apple, clip, SGMotionArtistArtworkFinished);
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-fourth";
        [hero updateAppleArtwork:header name:@"Fourth Artist"];
        CHECK(hero->_picture.image == hero->_artwork.image && hero->_motion.file == nil);
        CHECK(pending.count == 5); // retained third-artist art must not land on the fourth page
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-cached";
        scanVisits = 0;
        [hero updateAppleArtwork:header name:@"Cached Artist"];
        CHECK(scanVisits == 0 && pending.count == 6);
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[5])(apple, clip, SGMotionArtistArtworkFinished);
        CHECK(hero->_picture.image == apple && [hero->_motion.file isEqual:clip]);
        [defaults setVolatileDomain:@{SGRKeyArtistApplePhoto:@NO, SGKeyMotionSources:@[@"applemusic"]} forName:NSArgumentDomain];
        id savedOrder = [defaults objectForKey:SGKeyArtistPhotoSources];
        [defaults removeObjectForKey:SGKeyArtistPhotoSources];
        hero->_artwork.image = nil;
        motionOn = NO;
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-cold";
        [hero updateAppleArtwork:header name:@"Cold artist"];
        CHECK(pending.count == 6 && !hero->_picture.image);
        motionOn = YES;
        [hero updateAppleArtwork:header name:@"Cold artist"];
        CHECK(pending.count == 7 && !requestedPhoto && requestedMotion);
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[6])(nil, clip, SGMotionArtistArtworkFinished);
        CHECK(!hero->_picture.image && [hero->_motion.file isEqual:clip]);
        motionOn = NO;
        [defaults setVolatileDomain:@{SGKeyArtistPhotoSources:@[@"spotify", @"applemusic"], SGKeyMotionSources:@[]} forName:NSArgumentDomain];
        [hero updateAppleArtwork:header name:@"Cold artist"];
        CHECK(pending.count == 8 && requestedPhoto && !requestedMotion);
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[7])(apple, nil, SGMotionArtistArtworkFinished);
        CHECK(hero->_picture.image == apple);
        UIImage *spotify = picture(UIColor.blueColor);
        hero->_artwork.image = spotify;
        [hero takeArtwork:hero->_artwork late:YES];
        CHECK(hero->_picture.image == spotify);
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-ready";
        [hero updateAppleArtwork:header name:@"Ready artist"];
        CHECK(pending.count == 8 && hero->_picture.image == spotify);
        [defaults setVolatileDomain:artistFirst forName:NSArgumentDomain];
        [hero updateAppleArtwork:header name:@"Ready artist" cell:host];
        CHECK(pending.count == 9 && requestedPhoto && !requestedMotion && hero->_picture.image == spotify);
        ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending[8])(apple, nil, SGMotionArtistArtworkFinished);
        [hero takeArtwork:hero->_artwork late:YES];
        CHECK(hero->_picture.image == apple);
        [defaults removeVolatileDomainForName:NSArgumentDomain];
        if (savedOrder) [defaults setObject:savedOrder forKey:SGKeyArtistPhotoSources];
        else [defaults removeObjectForKey:SGKeyArtistPhotoSources];
        puts("artist header: cold legacy opt-out, motion only, Apple fallback, late Spotify precedence and Apple first passed");
        puts("artist header: zero release rows, two Popular tracks; result delivered on identity restore without another scan");
        puts("artist header: cell scans skip siblings, reject stale pages, include late shelves and reseed on identity/settings changes");
        puts("artist header: rows collected in flight trigger NeedsEvidence retry without another layout; off and finished do zero release traversal");
    }
    return 0;
}
#endif
