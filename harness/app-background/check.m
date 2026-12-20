#import "Shared/AppBackground/SGAppBackgroundView.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "Shared/AppBackground/SGAppBackgroundPhoto.h"
#import "Shared/AppBackground/SGAppBackgroundSettings.m"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Album/Album.h"
#import "Core/SGBackdrop.h"
#import "../album-covers/automatic-stills.h"
#import "../harness-wait.h"
#import <sys/stat.h>

// Link the settings page's system picker without replacing PhotosUI classes.
__asm__(".linker_option \"-framework\", \"PhotosUI\"");

@implementation SGPage @end
@implementation SGModRow @end
@implementation SGModSection @end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}
- (void)loadView {
    [super loadView];
    self.tableView.frame = CGRectZero;
}
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections { _sections = sections; }
- (void)refreshVisibility {}
- (void)tick {}
- (void)revealRowTitled:(NSString *)title {}
@end
NSString *SGL(NSString *key, NSString *english) { return english; }
SGModRow *SGPageRow(NSString *name, UIViewController *(^makePage)(void)) {
    SGModRow *row = [SGModRow new]; row.page = makePage; return row;
}
SGModRow *SGActionRow(NSString *name, NSString *subtitle, dispatch_block_t action) {
    SGModRow *row = [SGModRow new]; row.action = action; return row;
}
SGModRow *SGStatActionRow(NSString *name, NSString *subtitle, NSString *(^value)(void), dispatch_block_t action) {
    return SGActionRow(name, subtitle, action);
}
SGModSection *SGSection(NSString *name, NSArray *rows) {
    SGModSection *section = [SGModSection new]; section.rows = rows; return section;
}
SGModSection *SGNotedSection(NSString *name, NSArray *rows, NSString *footer) { return SGSection(name, rows); }
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) { return row; }
SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords) { return row; }
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) { return row; }
void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"Unexpected presentation"); }
void SGPickColor(NSString *name, NSInteger initial, void (^picked)(NSInteger)) { HARNESS_FAIL(@"Unexpected picker"); }

id<SGPageTheme> SGPageColors;
BOOL SGNativeUI(void) { return YES; }
BOOL SGFlag(NSString *key, BOOL fallback) { return [key isEqual:SGKeyAmoled] || [key isEqual:SGKeyAlbumBackdrop] || fallback; }
BOOL SGHidden(NSString *key) { return NO; }
void SGObserveNativePreferences(dispatch_block_t refresh) { refresh(); }
void SGSetInt(NSString *key, NSInteger value) { [NSUserDefaults.standardUserDefaults setInteger:value forKey:key]; }
NSURL *SGDataRoot(NSSearchPathDirectory directory) {
    return [NSURL fileURLWithPath:NSProcessInfo.processInfo.arguments[1] isDirectory:YES];
}
UIColor *SGColorRGB(NSInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

@interface TestTrack : NSObject
@property (nonatomic, copy) NSString *URI;
@property (nonatomic, copy) NSDictionary *metadata;
@property (nonatomic, readonly) TestTrack *track;
@end
@implementation TestTrack
- (TestTrack *)track { return self; }
@end
static TestTrack *playing;
static __weak id<SGPlayerStateObserver> listener;
SPTPlayerState *SGPlayerState(void) { return (id)playing; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { listener = observer; }
NSString *SGURIString(id value) { return value; }
NSString *SGLocalFileCoverInURL(NSString *url) { return nil; }
static UIImage *systemCover;
UIImage *SGLocalFileFallbackCover(SPTPlayerTrack *track, BOOL *metadata) {
    if (metadata) *metadata = NO;
    return systemCover;
}
NSNotificationName const SGLocalFileFallbackCoverDidChangeNotification = @"local-fallback";
NSNotificationName const SGLocalFileEditsDidChangeNotification = @"local-edit";

@interface SGHomeGradientView : UIView @end
@implementation SGHomeGradientView @end
@interface _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView : UIView @end
@implementation _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface AlbumHeaderView : UIView @end
@implementation AlbumHeaderView @end
@interface _TtC22YourLibrary_FolderImpl10FolderView : UIView @end
@implementation _TtC22YourLibrary_FolderImpl10FolderView @end
@interface _TtC21NowPlaying_ScrollImpl23NPVScrollViewController : UIViewController @end
@implementation _TtC21NowPlaying_ScrollImpl23NPVScrollViewController @end

@interface PhotoProvider : NSItemProvider
@property (nonatomic, copy) void (^deliver)(NSURL *, NSError *);
@end
@implementation PhotoProvider
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)type completionHandler:(void (^)(NSURL *, NSError *))completion {
    self.deliver = completion;
    return [NSProgress progressWithTotalUnitCount:1];
}
@end

static NSURL *fixture(CGSize size, NSString *name) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *render = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    NSData *image = [render PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        UIRectFill((CGRect){CGPointZero, size});
    }];
    NSURL *url = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:name];
    HARNESS_CHECK([image writeToURL:url atomically:YES]);
    return url;
}

static SGModPage *checkPreview(UIWindow *window) {
    SGModPage *page = (id)SGAppBackgroundRow().page();
    page.traitOverrides.displayScale = 1;
    UITableView *table = page.tableView;
    HARNESS_CHECK(CGRectEqualToRect(table.bounds, CGRectZero));
    UIView *header = table.tableHeaderView;
    UIView *preview = header.subviews.firstObject;
    HARNESS_CHECK([preview isKindOfClass:SGAppBackgroundView.class] && !CGRectIsNull(preview.frame));
    [window addSubview:table];
    for (NSNumber *width in @[@390, @844]) {
        table.frame = CGRectMake(0, 0, width.doubleValue, 390);
        [table layoutIfNeeded];
        HARNESS_CHECK(header.bounds.size.width == width.doubleValue);
        HARNESS_CHECK(!CGRectIsNull(preview.frame) && !CGRectIsEmpty(preview.frame) && CGRectContainsRect(header.bounds, preview.frame));
        HARNESS_CHECK(CGRectEqualToRect(preview.frame, CGRectMake(20, 8, width.doubleValue - 40, 116)));
    }
    HARNESS_CHECK(preview.layer.cornerRadius > 0 && CGColorEqualToColor(preview.layer.backgroundColor, SGColorRGB(0x0E3B43).CGColor));
    puts("background: zero-width settings preview lays out at phone width and rotates with the table");
    return page;
}

static void photoTest(UIView *home, SGModPage *page) {
    NSURL *dir = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Background"];
    NSURL *file = [dir URLByAppendingPathComponent:@"background.jpg"];
    if ([NSProcessInfo.processInfo.arguments[2] isEqual:@"reopen"]) {
        SGBackgroundSelect(SGBackgroundPhoto);
        HarnessWhen(@"saved JPEG", ^BOOL{ return SGBackgroundEffectiveMode() == SGBackgroundPhoto; }, ^{
            HARNESS_CHECK(SGBackgroundPhotoImage().size.width == 80);
            HARNESS_CHECK(page.tableView.tableHeaderView.subviews.firstObject.layer.sublayers.firstObject.contents == (__bridge id)SGBackgroundPhotoImage().CGImage);
            HARNESS_CHECK(SGBackgroundRemovePhoto() && !SGBackgroundPhotoImage());
            HARNESS_CHECK(SGBackgroundEffectiveMode() == SGBackgroundDefault);
            HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:file.path]);
            puts("background: reopen, remove and fallback passed");
            exit(0);
        });
        return;
    }
    SGBackgroundSelect(SGBackgroundPhoto);
    HARNESS_CHECK(SGBackgroundEffectiveMode() == SGBackgroundDefault);
    NSURL *wide = fixture(CGSizeMake(4096, 128), @"wide.png");
    NSURL *small = fixture(CGSizeMake(80, 60), @"small.png");
    PhotoProvider *old = [PhotoProvider new], *first = [PhotoProvider new];
    SGBackgroundImportPhoto(SGBackgroundCancelImport(), old, ^(BOOL ok) { HARNESS_FAIL(@"stale delivery was published"); });
    SGBackgroundImportPhoto(SGBackgroundCancelImport(), first, ^(BOOL ok) {
        HARNESS_CHECK(ok && SGBackgroundEffectiveMode() == SGBackgroundPhoto);
        HARNESS_CHECK(SGBackgroundPhotoImage().size.width == 2048);
        struct stat folder, original;
        HARNESS_CHECK(!stat(dir.fileSystemRepresentation, &folder) && (folder.st_mode & ALLPERMS) == 0700);
        HARNESS_CHECK(!stat(file.fileSystemRepresentation, &original) && (original.st_mode & ALLPERMS) == 0600);
        NSNumber *excluded;
        HARNESS_CHECK([dir getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue);
        SGBackgroundSelect(SGBackgroundSolid);
        PhotoProvider *bad = [PhotoProvider new];
        SGBackgroundImportPhoto(SGBackgroundCancelImport(), bad, ^(BOOL success) {
            HARNESS_CHECK(!success && SGBackgroundEffectiveMode() == SGBackgroundSolid);
            HARNESS_CHECK(SGBackgroundPhotoImage().size.width == 2048);
            PhotoProvider *replacement = [PhotoProvider new];
            SGBackgroundImportPhoto(SGBackgroundCancelImport(), replacement, ^(BOOL replaced) {
                struct stat now;
                HARNESS_CHECK(replaced && !stat(file.fileSystemRepresentation, &now) && now.st_ino != original.st_ino);
                HARNESS_CHECK(SGBackgroundPhotoImage().size.width == 80);
                HARNESS_CHECK(home.subviews.firstObject.layer.sublayers.firstObject.contents == (__bridge id)SGBackgroundPhotoImage().CGImage);
                HARNESS_CHECK(page.tableView.tableHeaderView.subviews.firstObject.layer.sublayers.firstObject.contents == (__bridge id)SGBackgroundPhotoImage().CGImage);
                puts("background: stale provider, downscale, private permissions, failed import and atomic replace passed");
                exit(0);
            });
            replacement.deliver(small, nil);
        });
        bad.deliver(nil, nil);
    });
    old.deliver(small, nil);
    first.deliver(wide, nil);
}

static void checkFirstLayout(UIWindow *window) {
    SGBackgroundSelect(SGBackgroundSolid);
    UIView *search = [UIView new];
    search.accessibilityIdentifier = @"AutocompleteSERPViewController";
    for (UIView *page in @[search, [_TtC22YourLibrary_FolderImpl10FolderView new],
                           [_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView new]]) {
        UIView *wrapper = [UIView new], *rule = [UIView new];
        UIScrollView *list = [UIScrollView new];
        page.backgroundColor = wrapper.backgroundColor = rule.backgroundColor = UIColor.blackColor;
        [page addSubview:wrapper];
        [wrapper addSubview:rule];
        [window addSubview:page];
        [wrapper addSubview:list];
        list.layer.backgroundColor = UIColor.blackColor.CGColor;
        for (UIView *view in @[page, wrapper, list]) {
            view.translatesAutoresizingMaskIntoConstraints = NO;
            UIView *parent = view.superview;
            [NSLayoutConstraint activateConstraints:@[
                [view.leftAnchor constraintEqualToAnchor:parent.leftAnchor],
                [view.topAnchor constraintEqualToAnchor:parent.topAnchor],
                [view.widthAnchor constraintEqualToAnchor:parent.widthAnchor],
                [view.heightAnchor constraintEqualToAnchor:parent.heightAnchor]]];
        }
        [window layoutIfNeeded];
        rule.frame = CGRectMake(0, 5, 50, 1);
        UIView *host = page.subviews.firstObject;
        HARNESS_CHECK([host isKindOfClass:SGAppBackgroundView.class] && !CGRectIsEmpty(host.bounds));
        HARNESS_CHECK(CGRectEqualToRect(host.frame, page.bounds));
        HARNESS_CHECK(!page.layer.backgroundColor && !wrapper.layer.backgroundColor && !list.layer.backgroundColor);
        HARNESS_CHECK(rule.layer.backgroundColor);
        [page removeFromSuperview];
        HARNESS_CHECK(wrapper.layer.backgroundColor && list.layer.backgroundColor);
    }
    SGBackgroundSelect(SGBackgroundDefault);
    puts("background: first Auto Layout pass clears lazy Search, Folder and Detail surfaces, preserving hairlines");
}

static void checkNativeAlbum(UIWindow *window) {
    SGBackgroundSelect(SGBackgroundSolid);
    UIView *album = [[_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView alloc] initWithFrame:window.bounds];
    album.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIView *header = [[AlbumHeaderView alloc] initWithFrame:album.bounds];
    [header addSubview:[[UIView alloc] initWithFrame:header.bounds]];
    [album addSubview:header];
    UIImageView *art = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 248, 248)];
    art.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.ArtWorkElement.WithCoverArt";
    [album addSubview:art];
    [window addSubview:album];
    [album layoutIfNeeded];
    HARNESS_CHECK([album.subviews.firstObject isKindOfClass:SGAppBackgroundView.class] && header.subviews.count == 1);
    art.image = [UIImage imageWithContentsOfFile:fixture(CGSizeMake(16,16), @"album.png").path];
    HARNESS_CHECK(header.subviews.count == 2);
    UIView *backdrop = header.subviews.lastObject;
    HARNESS_CHECK(SGBackdropImageView(backdrop).image != nil);
    SGBackgroundSelect(SGBackgroundDefault);
    HARNESS_CHECK(album.subviews.firstObject == header && backdrop.superview == header && !backdrop.hidden);
    [album removeFromSuperview];
    puts("background: Native album installed late artwork above custom background and retained it on Default");
}

static void check(UIView *home) {
    home.accessibilityIdentifier = @"HomePageView";
    home.backgroundColor = UIColor.blackColor;
    UIView *list = [[UIScrollView alloc] initWithFrame:home.bounds];
    list.backgroundColor = UIColor.blackColor;
    [home addSubview:list];
    SGHomeGradientView *gradient = [[SGHomeGradientView alloc] initWithFrame:home.bounds];
    [list addSubview:gradient];
    UIViewController *player = [_TtC21NowPlaying_ScrollImpl23NPVScrollViewController new];
    UIView *sheet = [[UIView alloc] initWithFrame:home.bounds];
    sheet.accessibilityIdentifier = @"sheet-view";
    UIView *mini = [[UIView alloc] initWithFrame:home.bounds];
    mini.accessibilityIdentifier = @"SPTNowPlayingBar";
    UIView *button = [[UIControl alloc] initWithFrame:home.bounds];
    NSArray *isolated = @[player.view, sheet, mini, button];
    for (UIView *v in isolated) { v.backgroundColor = UIColor.blackColor; [home addSubview:v]; }
    HARNESS_CHECK(home.layer.backgroundColor && !listener);
    SGSetInt(SGKeyAppBackgroundRGB, 0x121212);
    SGBackgroundSelect(SGBackgroundSolid);
    UIView *back = home.subviews.firstObject;
    HARNESS_CHECK([back isKindOfClass:SGAppBackgroundView.class] && !back.userInteractionEnabled);
    HARNESS_CHECK(CGColorEqualToColor(back.layer.backgroundColor, SGColorRGB(0x121212).CGColor));
    HARNESS_CHECK(!list.layer.backgroundColor && gradient.hidden);
    for (UIView *v in isolated) HARNESS_CHECK(v.layer.backgroundColor);
    UIView *row = [[UIView alloc] initWithFrame:home.bounds];
    row.backgroundColor = UIColor.blackColor;
    [list addSubview:row];
    HARNESS_CHECK(!row.layer.backgroundColor);
    row.layer.backgroundColor = UIColor.redColor.CGColor;
    HARNESS_CHECK(CGColorEqualToColor(row.layer.backgroundColor, UIColor.redColor.CGColor));
    row.layer.backgroundColor = UIColor.blackColor.CGColor;
    HARNESS_CHECK(!row.layer.backgroundColor);
    [row removeFromSuperview];
    [sheet addSubview:row];
    HARNESS_CHECK(row.layer.backgroundColor);
    SGSetInt(SGKeyAppBackgroundRGB, 0x0E3B43);
    SGBackgroundReload();
    SGModPage *page = checkPreview(home.window);
    UIView *preview = page.tableView.tableHeaderView.subviews.firstObject;
    playing = [TestTrack new];
    playing.URI = @"track:a";
    SGBackgroundSelect(SGBackgroundArtwork);
    HARNESS_CHECK(listener);
    UIImage *image = [UIImage imageWithContentsOfFile:fixture(CGSizeMake(8,8), @"art.png").path];
    SGOfferPlayingArtwork(image, @"track:a", SGArtworkQualityHigh);
    CALayer *picture = back.layer.sublayers.firstObject;
    HARNESS_CHECK(picture.contents == (__bridge id)image.CGImage && picture.opacity < 1);
    HARNESS_CHECK(preview.layer.sublayers.firstObject.contents == (__bridge id)image.CGImage);
    playing.URI = @"track:b";
    [listener playerStateDidChange:SGPlayerState()];
    SGOfferPlayingArtwork(image, @"track:a", SGArtworkQualityHigh);
    HARNESS_CHECK(!picture.contents && SGDisplayedArtwork(NULL, NULL) == image);
    UIImage *next = [UIImage imageWithContentsOfFile:fixture(CGSizeMake(4,4), @"next.png").path];
    SGOfferPlayingArtwork(next, @"track:b", SGArtworkQualityHigh);
    HARNESS_CHECK(picture.contents == (__bridge id)next.CGImage);
    playing.URI = @"spotify:local:Artist:Album:Paused:60";
    [listener playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!picture.contents);
    systemCover = image;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLocalFileFallbackCoverDidChangeNotification object:playing.URI];
    HARNESS_CHECK(picture.contents == (__bridge id)image.CGImage);
    NSString *identity;
    HARNESS_CHECK(SGDisplayedArtwork(NULL, &identity) == image);
    systemCover = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLocalFileFallbackCoverDidChangeNotification object:playing.URI];
    HARNESS_CHECK(!picture.contents && !SGCurrentArtwork());
    NSString *retainedIdentity;
    HARNESS_CHECK(SGDisplayedArtwork(NULL, &retainedIdentity) == image && [identity isEqual:retainedIdentity]);
    puts("background: paused local delivery and withdrawal update browsing without retiring the last displayed artwork");
    playing = nil;
    [listener playerStateDidChange:nil];
    HARNESS_CHECK(!picture.contents);
    SGBackgroundSelect(SGBackgroundDefault);
    HARNESS_CHECK(!back.superview && !gradient.hidden && home.layer.backgroundColor && list.layer.backgroundColor);
    HARNESS_CHECK(!preview.layer.sublayers.firstObject.contents && CGColorEqualToColor(preview.layer.backgroundColor, UIColor.blackColor.CGColor));
    HARNESS_CHECK(!SGDisplayedArtwork(NULL, NULL));
    puts("background: live solid/AMOLED, isolation, reuse, current artwork and teardown passed");
    checkFirstLayout(home.window);
    checkNativeAlbum(home.window);
    photoTest(home, page);
}

@interface BackgroundScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation BackgroundScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.traitOverrides.displayScale = 1;
    [self.window makeKeyAndVisible];
    HarnessWhen(@"active app", ^BOOL{ return UIApplication.sharedApplication.applicationState == UIApplicationStateActive; }, ^{
        check(self.window.rootViewController.view);
    });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyAppBackgroundMode];
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
