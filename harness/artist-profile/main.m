#define SG_PROFILE_HARNESS 1
#undef fsync
#import <fcntl.h>
#import <unistd.h>
#import "../artist-artwork/header-check.m"
#import "../harness-wait.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <sys/stat.h>
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

@interface SPTAuthSessionImplementation : NSObject
+ (void)setFixtureUser:(NSString *)name;
- (id)initWithSession:(void *)s accesspointHandler:(void *)a credentialsStorage:(void *)c coreThreadScheduler:(id)t;
- (NSString *)canonicalUsername;
- (void)logout;
@end
@interface SPTUserDirectoryManager : NSObject
- (id)initWithCanonicalUsername:(id)name cachePath:(id)cache settingsPath:(id)settings;
- (void)invalidate;
@end
@interface ProfileHeader : UIView
- (void)selectArtist:(NSString *)value;
@end
@interface ProfilePage : UIViewController
@property (nonatomic, strong) NSURL *URI, *spt_pageURI;
@end
@implementation ProfilePage
@end
static NSMutableArray *notices;
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    HARNESS_CHECK(notices && NSThread.isMainThread);
    [notices addObject:symbol];
}
@end
void SGPresentDark(UIViewController *controller) {}
@interface SheetPresenter : UIViewController
@property (nonatomic, strong) UIAlertController *sheet;
@property (nonatomic, strong) UIViewController *picker;
@property (nonatomic) BOOL dismissing, presenting;
@end
@implementation SheetPresenter
- (BOOL)isBeingDismissed { return _dismissing; }
- (BOOL)isBeingPresented { return _presenting; }
- (UIViewController *)presentedViewController { return _sheet ?: _picker; }
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    if (completion) completion();
}
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(dispatch_block_t)completion {
    if ([vc isKindOfClass:PHPickerViewController.class] || [vc isKindOfClass:UIDocumentPickerViewController.class]) {
        self.picker = vc;
        return;
    }
    HARNESS_CHECK([vc isKindOfClass:UIAlertController.class]);
    self.sheet = (UIAlertController *)vc;
}
@end
static SheetPresenter *presenter;
UIViewController *SGTopController(void) {
    UIViewController *top = presenter;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

@interface PhotoTouch : NSObject
@property (nonatomic, strong) UIView *view, *page;
@property (nonatomic) CGPoint point;
@end
@implementation PhotoTouch
- (CGPoint)locationInView:(UIView *)view { return [_page convertPoint:_point toView:view]; }
@end

@interface ArtistInfoHitPlane : UIView
@end
@implementation ArtistInfoHitPlane
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

static UILongPressGestureRecognizer *photoHold(UIView *page, UIView *area, CGPoint point, UIView *expected) {
    PhotoTouch *touch = [PhotoTouch new];
    touch.page = page;
    touch.point = point;
    touch.view = [page hitTest:point withEvent:nil];
    if (touch.view != expected) HARNESS_FAIL(@"%@ hit %@ instead of %@", NSStringFromCGPoint(point), touch.view, expected);
    id binding = area.accessibilityCustomActions.firstObject.target;
    HARNESS_CHECK(binding);
    for (UIView *view = touch.view; view; view = view.superview) {
        for (UILongPressGestureRecognizer *hold in view.gestureRecognizers) {
            if (![hold isKindOfClass:UILongPressGestureRecognizer.class] || hold.delegate != binding || !hold.enabled) continue;
            if ([hold.delegate gestureRecognizer:hold shouldReceiveTouch:(id)touch]) return hold;
        }
    }
    return nil;
}

void checkPhotoHold(UIView *page, UIView *area, UIView *hit, UIScrollView *scroll) {
    UILongPressGestureRecognizer *hold = photoHold(page, area, CGPointMake(113, 174), hit);
    HARNESS_CHECK(hold && !hold.cancelsTouchesInView);
    HARNESS_CHECK([hold.delegate gestureRecognizer:hold shouldRecognizeSimultaneouslyWithGestureRecognizer:scroll.panGestureRecognizer]);
    HARNESS_CHECK(photoHold(page, area, CGPointMake(195, 135), hit) == hold);
    presenter = [SheetPresenter new];
    hold.state = UIGestureRecognizerStateBegan;
    HARNESS_AWAIT(presenter.sheet);
    HARNESS_CHECK(presenter.sheet.preferredStyle == UIAlertControllerStyleActionSheet && presenter.sheet.actions.count == 4);
    hold.state = UIGestureRecognizerStateEnded;
    presenter = nil;
}

void rejectPhotoHold(UIView *page, UIView *area, UIView *control) {
    CGPoint point = [control convertPoint:CGPointMake(CGRectGetMidX(control.bounds), CGRectGetMidY(control.bounds)) toView:page];
    HARNESS_CHECK(!photoHold(page, area, point, control));
}
@interface ProfileMenu : UIViewController
@property (nonatomic) BOOL presented;
@end
@implementation ProfileMenu
- (UIViewController *)presentingViewController { return _presented ? presenter : nil; }
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    HARNESS_CHECK(_presented && !presenter.sheet);
    _presented = NO;
    if (completion) completion();
}
@end
NSString *SGL(NSString *key, NSString *english) { return english; }
static NSURL *root;
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return [root URLByAppendingPathComponent:@"support"]; }
void nativeProfile(UIView *header, UIImage *photo);
void checkPlayback(SGArtistProfileClip *clip, UIView *ancestor);
void makeMovie(NSURL *url);

static NSString *const uri = @"spotify:artist:0123456789abcdefghijkl";
static NSString *const other = @"spotify:artist:0000000000000000000002";
static void redesignHold(UIView *rootView) {
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 600)];
    [rootView addSubview:page];
    UIScrollView *overlay = [[UIScrollView alloc] initWithFrame:page.bounds];
    overlay.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    [page addSubview:overlay];
    UIScrollView *content = [[UIScrollView alloc] initWithFrame:page.bounds];
    content.accessibilityIdentifier = @"PCFFTabLayoutViewController.containerScrollView";
    [page addSubview:content];
    UIStackView *stack = [[UIStackView alloc] initWithFrame:page.bounds];
    [content addSubview:stack];
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 432)];
    container.userInteractionEnabled = NO;
    [stack addSubview:container];
    ProfileHeader *header = [[ProfileHeader alloc] initWithFrame:container.bounds];
    [header selectArtist:uri];
    [container addSubview:header];
    SGRArtistHero *hero = [[SGRArtistHero alloc] initWithFrame:CGRectMake(0, -36, 390, 426)];
    hero.userInteractionEnabled = NO;
    hero.clipsToBounds = YES;
    [container addSubview:hero];
    ArtistInfoHitPlane *info = [[ArtistInfoHitPlane alloc] initWithFrame:stack.bounds];
    [stack addSubview:info];
    UIView *logo = [[UIView alloc] initWithFrame:CGRectMake(100, 320, 190, 50)];
    [logo addGestureRecognizer:[UILongPressGestureRecognizer new]];
    [info addSubview:logo];
    UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake(160, 420, 70, 48)];
    [info addSubview:play];
    UIView *tabs = [[UIView alloc] initWithFrame:CGRectMake(0, 480, 390, 44)];
    [stack addSubview:tabs];
    SGArtistProfileBind(header, hero, page, info, ^{});
    HARNESS_CHECK(![stack isDescendantOfView:overlay]);
    rejectPhotoHold(page, hero, logo);
    rejectPhotoHold(page, hero, play);
    rejectPhotoHold(page, hero, tabs);
    checkPhotoHold(page, hero, stack, content);
    SGArtistProfileBind(header, nil, nil, nil, nil);
    [page removeFromSuperview];
    puts("PASS Redesign stack hits open edit sheet; logo, controls, tabs and scroll pan preserved");
}
static SGArtistProfileEdit *begin(void) { return [SGArtistProfileEdit begin:uri account:SGAccountScope.current]; }
static SPTUserDirectoryManager *login(NSString *name) {
    return [[SPTUserDirectoryManager alloc] initWithCanonicalUsername:name cachePath:nil settingsPath:nil];
}
static SPTAuthSessionImplementation *authenticate(NSString *name) {
    [SPTAuthSessionImplementation setFixtureUser:name];
    return [[SPTAuthSessionImplementation alloc] initWithSession:NULL accesspointHandler:NULL credentialsStorage:NULL coreThreadScheduler:nil];
}
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"
static void checkOwners(void) {
    SPTUserDirectoryManager *directory = login(@"fixture-A");
    HARNESS_CHECK(!SGAccountScope.current && !begin());
    [directory invalidate];
    SPTAuthSessionImplementation *auth = authenticate(@"");
    HARNESS_CHECK(!SGAccountScope.current);
    [auth logout];
    @autoreleasepool {
        auth = authenticate(@"fixture-A");
        HARNESS_CHECK(SGAccountScope.current);
        auth = nil;
    }
    HARNESS_CHECK(!SGAccountScope.current && !begin());
    auth = authenticate(@"fixture-A");
    @autoreleasepool {
        directory = login(@"fixture-A");
        HARNESS_CHECK(SGAccountScope.current);
        SGAccountScope *scope = SGAccountScope.current;
        NSArray *page = SGPBParse([scope artistPageRequestAfter:@"cursor" limit:7]);
        HARNESS_CHECK([SGPBText(SGPBFirst(page, 1)) isEqual:@"fixture-A"] && [SGPBText(SGPBFirst(page, 2)) isEqual:@"artist"]);
        HARNESS_CHECK([SGPBText(SGPBFirst(page, 3)) isEqual:@"cursor"] && SGPBFirst(page, 4).varint == 7);
        directory = nil;
        HARNESS_CHECK(![scope artistPageRequestAfter:nil limit:7]);
    }
    [auth canonicalUsername];
    HARNESS_CHECK(!SGAccountScope.current);
    [auth logout];
    puts("PASS directory-only, empty authentication and owner deallocation fail closed");
}
static NSURL *fixture(NSString *name) {
    NSURL *url = [root URLByAppendingPathComponent:name];
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CGContextRef context = CGBitmapContextCreate(NULL, 1600, 800, 8, 0, rgb, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGContextSetRGBFillColor(context, 0.25, 0.5, 0.75, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 1600, 800));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, (__bridge CFStringRef)UTTypeJPEG.identifier, 1, NULL);
    CGImageDestinationAddImage(dest, image, (__bridge CFDictionaryRef)@{(id)kCGImagePropertyOrientation:@6});
    HARNESS_CHECK(CGImageDestinationFinalize(dest));
    CFRelease(dest);
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(rgb);
    return url;
}
static void identity(ProfilePage *page, ProfileHeader *header, UIView *more) {
    UIView *track = [UIView new];
    track.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
    [page.view addSubview:track];
    HARNESS_CHECK(!SGArtistIdentity(header));
    page.URI = [NSURL URLWithString:uri];
    HARNESS_CHECK([SGArtistIdentity(header) isEqual:uri]);
    page.spt_pageURI = [NSURL URLWithString:other];
    HARNESS_CHECK(!SGArtistIdentity(header));
    page.URI = page.spt_pageURI = nil;
    [header selectArtist:uri];
    HARNESS_CHECK([SGArtistIdentity(header) isEqual:uri]);
    more.accessibilityIdentifier = track.accessibilityIdentifier;
    HARNESS_CHECK(!SGArtistIdentity(header));
    [header selectArtist:nil];
    more.hidden = YES;
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijkl";
    HARNESS_CHECK([SGArtistIdentity(header) isEqual:uri]);
    page.spt_pageURI = [NSURL URLWithString:uri];
    [header selectArtist:other];
    HARNESS_CHECK(!SGArtistIdentity(header));
    [header selectArtist:uri];
}
static void files(NSURL *folder) {
    struct stat st;
    for (NSURL *url in @[folder.URLByDeletingLastPathComponent, folder]) {
        NSNumber *excluded;
        HARNESS_CHECK(!lstat(url.fileSystemRepresentation, &st) && (st.st_mode & ALLPERMS) == 0700);
        HARNESS_CHECK([url getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue);
    }
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil]) {
        HARNESS_CHECK(![name containsString:@"private-name"] && ![name hasSuffix:@"partial"]);
        HARNESS_CHECK(!lstat([folder URLByAppendingPathComponent:name].fileSystemRepresentation, &st) && (st.st_mode & ALLPERMS) == 0600);
    }
    NSData *manifest = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"choices.plist"]];
    HARNESS_CHECK(manifest.length > 8 && !memcmp(manifest.bytes, "bplist00", 8));
    for (NSString *value in @[@"fixture-A", @"private-name"]) {
        HARNESS_CHECK([manifest rangeOfData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, manifest.length)].location == NSNotFound);
    }
}
@interface ProfileSelection : NSObject
@property (nonatomic, copy) NSArray *registeredTypeIdentifiers;
@property (nonatomic, strong) NSURL *source;
@end
@implementation ProfileSelection
- (id)itemProvider { return self; }
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)identifier completionHandler:(void (^)(NSURL *, NSError *))completion {
    HARNESS_CHECK([identifier isEqual:_registeredTypeIdentifiers.lastObject]);
    completion(_source, nil);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:_source error:nil]);
    return nil;
}
@end

static void selectSource(UIAlertController *sheet, NSUInteger index) {
    HARNESS_CHECK(sheet.actions.count > index);
    UIAlertAction *action = sheet.actions[index];
    void (^handler)(UIAlertAction *) = [action valueForKey:@"handler"];
    HARNESS_CHECK(handler);
    handler(action);
}

static void rejectOverlap(UIControl *footer, UIAlertController *sheet) {
    // UIKit can silently drop a presentation from a detached leaf.
    Method present = class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:));
    IMP reject = imp_implementationWithBlock(^(UIViewController *leaf, UIViewController *vc, BOOL animated, dispatch_block_t completion) {
        HARNESS_FAIL(@"unexpected presentation of %@ over %@", vc, leaf);
    });
    IMP original = method_setImplementation(present, reject);
    UIViewController *active = SGTopController();
    [footer sendActionsForControlEvents:UIControlEventTouchUpInside];
    selectSource(sheet, 0);
    method_setImplementation(present, original);
    imp_removeBlock(reject);
    HARNESS_CHECK(SGTopController() == active);
}

static void pickerChecks(UIControl *footer) {
    UIAlertController *sheet = presenter.sheet;
    rejectOverlap(footer, sheet);
    presenter.sheet = nil;
    presenter.dismissing = YES;
    rejectOverlap(footer, sheet);
    presenter.dismissing = NO;
    presenter.presenting = YES;
    rejectOverlap(footer, sheet);
    presenter.presenting = NO;

    selectSource(sheet, 1);
    UIDocumentPickerViewController *documents = (id)presenter.picker;
    HARNESS_CHECK([documents isKindOfClass:UIDocumentPickerViewController.class]);
    rejectOverlap(footer, sheet);
    presenter.picker = nil;
    notices = [NSMutableArray array];
    NSURL *image = fixture(@"document.jpg");
    Method resource = class_getInstanceMethod(NSURL.class, @selector(getResourceValue:forKey:error:));
    IMP read = method_getImplementation(resource);
    __block BOOL missing = NO;
    IMP withoutType = imp_implementationWithBlock(^BOOL(NSURL *url, id __autoreleasing *value, NSString *key, NSError **error) {
        if ([key isEqual:NSURLContentTypeKey] && [url.lastPathComponent isEqual:image.lastPathComponent]) {
            missing = YES;
            *value = nil;
            return NO;
        }
        return ((BOOL (*)(id, SEL, id __autoreleasing *, NSString *, NSError **))read)(url, method_getName(resource), value, key, error);
    });
    method_setImplementation(resource, withoutType);
    SGArtistProfile *before = [SGArtistProfile forArtist:uri];
    [documents.delegate documentPicker:documents didPickDocumentsAtURLs:@[image]];
    HARNESS_AWAIT([SGArtistProfile forArtist:uri] != before || notices.count > 1);
    method_setImplementation(resource, read);
    imp_removeBlock(withoutType);
    HARNESS_CHECK(missing && [SGArtistProfile forArtist:uri].poster && notices.count == 1);
    [notices removeAllObjects];

    selectSource(sheet, 0);
    PHPickerViewController *photos = (id)presenter.picker;
    HARNESS_CHECK([photos isKindOfClass:PHPickerViewController.class]);
    rejectOverlap(footer, sheet);
    presenter.picker = nil;
    HARNESS_CHECK(photos.configuration.preferredAssetRepresentationMode == PHPickerConfigurationAssetRepresentationModeCurrent);
    id<PHPickerViewControllerDelegate> delegate = photos.delegate;
    [delegate picker:(id)presenter didFinishPicking:@[]];
    HARNESS_CHECK(!notices.count);
    ProfileSelection *selection = [ProfileSelection new];
    selection.registeredTypeIdentifiers = @[@"public.text"];
    [delegate picker:(id)presenter didFinishPicking:(id)@[selection]];
    HARNESS_CHECK([notices.lastObject isEqual:@"exclamationmark.circle"]);

    Method import = class_getInstanceMethod(SGArtistProfileEdit.class, @selector(importFile:type:));
    IMP encode = method_getImplementation(import);
    __block NSURL *staged;
    __block SPTAuthSessionImplementation *next;
    __block BOOL succeeded;
    __block BOOL finished;
    IMP observe = imp_implementationWithBlock(^BOOL(SGArtistProfileEdit *edit, NSURL *file, UTType *type) {
        HARNESS_CHECK(!NSThread.isMainThread);
        // Hold the real encoder until Photos has returned and discarded its file.
        dispatch_sync(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:selection.source.path]);
            HARNESS_CHECK([type.identifier isEqual:selection.registeredTypeIdentifiers.lastObject]);
            HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:file.path]);
            staged = file;
            if ([type.identifier isEqual:@"public.heic"]) next = authenticate(@"fixture-picker");
        });
        BOOL ok = ((BOOL (*)(id, SEL, NSURL *, UTType *))encode)(edit, method_getName(import), file, type);
        dispatch_async(dispatch_get_main_queue(), ^{ succeeded = ok; finished = YES; });
        return ok;
    });
    method_setImplementation(import, observe);
    for (NSString *identifier in @[@"public.jpeg", @"com.apple.quicktime-movie", @"public.mpeg-4", @"public.heic"]) {
        [notices removeAllObjects];
        finished = NO;
        staged = nil;
        selection.registeredTypeIdentifiers = @[@"public.text", identifier];
        selection.source = [root URLByAppendingPathComponent:@"provider.jpg"];
        HARNESS_CHECK([NSFileManager.defaultManager copyItemAtURL:image toURL:selection.source error:nil]);
        [delegate picker:(id)presenter didFinishPicking:(id)@[selection]];
        HARNESS_AWAIT(finished && staged && ![NSFileManager.defaultManager fileExistsAtPath:staged.path]);
        if ([identifier isEqual:@"public.jpeg"]) {
            HARNESS_CHECK(succeeded && [SGArtistProfile forArtist:uri].poster && notices.count == 1);
        } else if (next) {
            HARNESS_CHECK(!succeeded && SGAccountScope.current && ![SGArtistProfile forArtist:uri]);
            [delegate picker:(id)presenter didFinishPicking:(id)@[selection]];
            selectSource(sheet, 1);
            HARNESS_CHECK(!presenter.picker && notices.count == 1);
        } else {
            HARNESS_AWAIT(notices.count > 1);
            HARNESS_CHECK(!succeeded && [notices.lastObject isEqual:@"exclamationmark.circle"]);
        }
    }
    method_setImplementation(import, encode);
    imp_removeBlock(observe);
    [next logout];
    notices = nil;
    puts("PASS artist picker guards, Files fallback, Photos types, staging, cleanup and account switch");
}

static void menuActions(UIView *header, UIView *more, BOOL checkPicker) {
    presenter = [SheetPresenter new];
    UIControl *footer;
    __weak ProfileMenu *released;
    @autoreleasepool {
        ProfileMenu *menu = [ProfileMenu new];
        released = menu;
        UITableView *table = [[UITableView alloc] initWithFrame:header.bounds style:UITableViewStylePlain];
        menu.view = table;
        menu.presented = YES;
        SGArtistProfileMarkSource(more);
        SGArtistProfileInstall(menu);
        footer = (UIControl *)table.tableFooterView;
        HARNESS_CHECK([footer isKindOfClass:UIControl.class]);
        [footer sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(!menu.presented && presenter.sheet.actions.count == 4);
        presenter.sheet = nil;
        [footer sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(presenter.sheet.actions.count == 4);
        presenter.sheet = nil;
        table.tableFooterView = nil;
    }
    HARNESS_CHECK(!released);
    [footer sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(presenter.sheet.actions.count == 4);
    if (checkPicker) pickerChecks(footer);
    presenter = nil;
    puts("PASS footer presentation from presented, dismissed and released menus");
}

static void replaceHeader(ProfileHeader *header, SGArtistProfile *video) {
    UIView *parent = header.superview;
    SGRArtistHero *hero = [[SGRArtistHero alloc] initWithFrame:header.bounds];
    hero->_picture = [[UIImageView alloc] initWithFrame:hero.bounds];
    [hero addSubview:hero->_picture];
    [parent addSubview:hero];
    [hero updateAppleArtwork:header name:@"Artist"];
    SGArtistProfileBind(header, hero, parent, nil, ^{});
    HARNESS_CHECK(hero.accessibilityCustomActions.count == 1);
    ProfileHeader *next = [[ProfileHeader alloc] initWithFrame:header.bounds];
    [next selectArtist:uri];
    [parent addSubview:next];
    UIView *more = [UIView new];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijkl";
    [next addSubview:more];
    [hero updateAppleArtwork:next name:@"Artist"];
    SGArtistProfileBind(next, hero, parent, nil, ^{});
    detachProfile(header);
    [header removeFromSuperview];
    HARNESS_CHECK(hero->_picture.image == video.poster && hero->_localClip.profile == video);
    HARNESS_CHECK(hero.isAccessibilityElement && hero.accessibilityCustomActions.count == 1);
    menuActions(next, more, NO);
    checkPlayback(hero->_localClip, hero);
    detachProfile(next);
    [hero removeFromSuperview];
    [next removeFromSuperview];
    puts("PASS replacement kept video, poster and editing after predecessor detached");
}

static void redesign(ProfileHeader *header, UIImage *poster) {
    SGRArtistHero *hero = [SGRArtistHero new];
    hero->_request = [SGRArtistArtworkRequest new];
    hero->_picture = [UIImageView new];
    hero->_artwork = [UIImageView new];
    hero->_artwork.image = picture(UIColor.greenColor);
    hero->_motion = [HeaderMotionBoundary new];
    pending = [NSMutableArray array];
    requestedTitles = [NSMutableArray array];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setVolatileDomain:@{SGKeyArtistPhotoSources:@[@"spotify"]} forName:NSArgumentDomain];
    motionOn = NO;
    [hero updateAppleArtwork:header name:@"Artist"];
    HARNESS_CHECK(hero->_picture.image == poster);
    [defaults setVolatileDomain:@{SGKeyArtistPhotoSources:@[@"applemusic", @"spotify"]} forName:NSArgumentDomain];
    motionOn = YES;
    row(header.superview, @"After Hours", nil);
    row(header.superview, @"Starboy", nil);
    [hero updateAppleArtwork:header name:@"Artist"];
    HARNESS_CHECK(!pending.count);
    HARNESS_CHECK([begin() remove]);
    [hero updateAppleArtwork:header name:@"Artist"];
    HARNESS_CHECK(hero->_picture.image == hero->_artwork.image && pending.count == 1);
    detachProfile(header);
    UIImage *remote = picture(UIColor.blueColor);
    ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending.firstObject)(remote, nil, SGMotionArtistArtworkFinished);
    HARNESS_CHECK(hero->_picture.image == hero->_artwork.image);
    [hero updateAppleArtwork:header name:@"Artist"];
    HARNESS_CHECK(hero->_picture.image == remote);
    puts("PASS detached remote result delivered on reattachment");
    [defaults setVolatileDomain:@{SGKeyArtistPhotoSources:@[@"spotify"]} forName:NSArgumentDomain];
    motionOn = NO;
    [hero updateAppleArtwork:header name:@"Artist"];
    [defaults setVolatileDomain:@{SGKeyArtistPhotoSources:@[@"applemusic", @"spotify"]} forName:NSArgumentDomain];
    motionOn = YES;
    [hero updateAppleArtwork:header name:@"Artist"];
    HARNESS_CHECK(pending.count == 2);
    HARNESS_CHECK([begin() importFile:fixture(@"redesign.jpg") type:UTTypeJPEG]);
    [hero updateAppleArtwork:header name:@"Artist"];
    ((void (^)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome))pending.lastObject)(picture(UIColor.redColor), nil, SGMotionArtistArtworkFinished);
    HARNESS_CHECK(hero->_picture.image == [SGArtistProfile forArtist:uri].poster);
    [header selectArtist:other];
    [hero updateAppleArtwork:header name:@"Artist"];
    HARNESS_CHECK(hero->_picture.image == hero->_artwork.image);
    [header selectArtist:uri];
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    detachProfile(header);
}
UIImageView *avatarRow(UIView *parent);
void checkAvatars(UIImageView *liked, NSString *artist, NSURL *file);
int profileSync(int fd) {
    dispatch_block_t gate = NSThread.currentThread.threadDictionary[@"mediaGate"];
    if (gate) {
        char path[PATH_MAX];
        HARNESS_CHECK(!fcntl(fd, F_GETPATH, path));
        if ([[NSString stringWithUTF8String:path] hasSuffix:NSThread.currentThread.threadDictionary[@"mediaSuffix"]]) gate();
    }
    return fsync(fd);
}

static NSArray *partials(NSURL *folder) {
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil];
    HARNESS_CHECK(names);
    return [names filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF ENDSWITH '.partial'"]];
}

static BOOL gatedImport(NSURL *folder, NSURL *input, UTType *type, dispatch_block_t during) {
    SGArtistProfileEdit *edit = begin();
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    __block BOOL blocked = NO, done = NO, result = NO;
    BOOL video = [type conformsToType:UTTypeMovie];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
        thread[@"mediaSuffix"] = video ? @".mp4.partial" : @".still.jpg.partial";
        thread[@"mediaGate"] = ^{
            dispatch_async(dispatch_get_main_queue(), ^{ blocked = YES; });
            HARNESS_CHECK(!dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        };
        BOOL ok = [edit importFile:input type:type];
        [thread removeObjectsForKeys:@[@"mediaGate", @"mediaSuffix"]];
        dispatch_async(dispatch_get_main_queue(), ^{ result = ok; done = YES; });
    });
    HARNESS_AWAIT(blocked || done);
    HARNESS_CHECK(blocked && partials(folder).count == (video ? 2 : 1));
    NSArray *active = partials(folder);
    during();
    HARNESS_CHECK([active isEqual:partials(folder)]);
    dispatch_semaphore_signal(resume);
    HARNESS_AWAIT(done);
    HARNESS_CHECK(!partials(folder).count);
    return result;
}

static void runChecks(UIWindow *window) {
    @autoreleasepool {
        HARNESS_CHECK(!SGAccountScope.current && !begin());
        checkOwners();
        SPTUserDirectoryManager *directory;
        SPTAuthSessionImplementation *auth = authenticate(@"fixture-A");
        HARNESS_CHECK([SGAccountScope.current.key isEqual:@"2460a0280ea3ab345d0fa03348d53f6d4b5e5e9c8c69259cbbfc06e3cee6ba47"]);
        ProfilePage *page = [ProfilePage new];
        window.rootViewController = page;
        window.hidden = NO;
        ProfileHeader *header = [[ProfileHeader alloc] initWithFrame:CGRectMake(0, 0, 320, 400)];
        [page.view addSubview:header];
        UIView *more = [UIView new];
        [header addSubview:more];
        identity(page, header, more);
        NSURL *image = fixture(@"private-name.jpg");
        UIImageView *liked = avatarRow(page.view);
        SGArtistProfileEdit *older = begin();
        __block BOOL published = NO;
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGArtistProfileDidChange object:SGAccountScope.current queue:nil usingBlock:^(NSNotification *note) {
            published = [note.userInfo[@"artist"] isEqual:uri];
        }];
        HARNESS_CHECK([begin() importFile:image type:UTTypeJPEG]);
        HARNESS_AWAIT(published);
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        HARNESS_CHECK(![older importFile:image type:UTTypeJPEG]);
        checkAvatars(liked, uri, image);
        SGArtistProfile *photo = [SGArtistProfile forArtist:uri];
        HARNESS_CHECK(CGSizeEqualToSize(photo.poster.size, CGSizeMake(640, 1280)));
        HARNESS_CHECK(CFEqual(CGColorSpaceGetName(CGImageGetColorSpace(photo.poster.CGImage)), kCGColorSpaceSRGB));
        NSURL *folder = [[SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"ArtistProfiles"] URLByAppendingPathComponent:SGAccountScope.current.key];
        files(folder);
        SGArtistProfileBind(header, header, page.view, nil, ^{});
        menuActions(header, more, YES);
        SGArtistProfileBind(header, nil, nil, nil, nil);
        auth = authenticate(@"fixture-A");
        photo = [SGArtistProfile forArtist:uri];
        NSURL *orphan = [folder URLByAppendingPathComponent:@"00000000-0000-4000-A000-000000000000.mp4"];
        HARNESS_CHECK(!symlink(image.fileSystemRepresentation, [folder URLByAppendingPathComponent:@"choices.plist.partial"].fileSystemRepresentation));
        HARNESS_CHECK([NSFileManager.defaultManager isReadableFileAtPath:image.path]);
        HARNESS_CHECK(![begin() importFile:image type:UTTypeJPEG]);
        HARNESS_CHECK([SGArtistProfile forArtist:uri] == photo);
        HARNESS_CHECK(!unlink([folder URLByAppendingPathComponent:@"choices.plist.partial"].fileSystemRepresentation));
        redesignHold(page.view);
        page.spt_pageURI = nil;
        UIView *nativePage = [[UIView alloc] initWithFrame:header.bounds];
        [page.view addSubview:nativePage];
        nativeProfile(nativePage, photo.poster);
        page.spt_pageURI = [NSURL URLWithString:uri];
        SGArtistProfileEdit *conflicted = begin();
        HARNESS_AWAIT(liked.subviews.count);
        directory = login(@"fixture-B");
        HARNESS_CHECK(!liked.subviews.count);
        HARNESS_CHECK(!SGAccountScope.current && !begin() && ![SGArtistProfile forArtist:uri] && ![conflicted remove]);
        [auth canonicalUsername];
        HARNESS_CHECK(!SGAccountScope.current);
        [auth logout];
        [auth canonicalUsername];
        HARNESS_CHECK(!SGAccountScope.current && ![SGArtistProfile forArtist:uri]);
        HARNESS_CHECK(!SGFirstView(page.view, ^BOOL(UIView *v) { return [v isKindOfClass:SGArtistProfileClip.class]; }));
        puts("PASS session/directory conflict blocks media and edits through logout");
        for (UIView *child in page.view.subviews) if (child != header) [child removeFromSuperview];
        auth = authenticate(@"fixture-B");
        HARNESS_CHECK(SGAccountScope.current && ![SGArtistProfile forArtist:uri]);
        SGArtistProfileEdit *stale = begin();
        HARNESS_CHECK([NSFileManager.defaultManager createFileAtPath:orphan.path contents:NSData.data attributes:@{NSFilePosixPermissions:@0600}]);
        [auth logout];
        [directory invalidate];
        directory = login(@"fixture-A");
        auth = authenticate(@"fixture-A");
        HARNESS_CHECK([NSFileManager.defaultManager isReadableFileAtPath:image.path]);
        HARNESS_CHECK(![stale importFile:image type:UTTypeJPEG]);
        HARNESS_CHECK([SGArtistProfile forArtist:uri] && access(orphan.fileSystemRepresentation, F_OK));
        redesign(header, [SGArtistProfile forArtist:uri].poster);
        [directory invalidate];
        [auth canonicalUsername];
        HARNESS_CHECK(!SGAccountScope.current);
        directory = login(@"fixture-A");
        auth = authenticate(@"fixture-A");
        NSURL *video = [root URLByAppendingPathComponent:@"rotated.mp4"];
        liked = avatarRow(page.view);
        HARNESS_AWAIT(liked.subviews.count);
        UIImage *previous = [(UIImageView *)liked.subviews.firstObject image];
        makeMovie(video);
        SGArtistProfile *existing = [SGArtistProfile forArtist:uri];
        HARNESS_CHECK(gatedImport(folder, video, UTTypeMPEG4Movie, ^{
            HARNESS_CHECK([SGArtistProfile forArtist:uri] == existing);
            HARNESS_CHECK([[SGArtistProfileEdit begin:other account:SGAccountScope.current] importFile:image type:UTTypeJPEG]);
        }));
        HARNESS_CHECK([SGArtistProfile forArtist:other].poster);
        HARNESS_CHECK([[SGArtistProfileEdit begin:other account:SGAccountScope.current] remove]);
        HARNESS_AWAIT(liked.subviews.count && [(UIImageView *)liked.subviews.firstObject image] != previous);
        NSURL *path;
        @autoreleasepool {
            SGArtistProfile *lease = [SGArtistProfile forArtist:uri];
            HARNESS_CHECK(CGSizeEqualToSize(lease.poster.size, CGSizeMake(90, 160)));
            HARNESS_CHECK(CFEqual(CGColorSpaceGetName(CGImageGetColorSpace(lease.poster.CGImage)), kCGColorSpaceSRGB));
            replaceHeader(header, lease);
            path = lease.video;
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:path options:nil];
            HARNESS_CHECK(![asset tracksWithMediaType:AVMediaTypeAudio].count && CMTimeGetSeconds(asset.duration) == 30);
            AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
            HARNESS_CHECK(CMFormatDescriptionGetMediaSubType((__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject) == kCMVideoCodecType_H264);
            NSUInteger count;
            uint64_t bytes;
            HARNESS_CHECK(SGArtistProfileUsage(SGAccountScope.current, &count, &bytes) && count == 1 && bytes);
            files(folder);
            HARNESS_CHECK([NSFileManager.defaultManager createFileAtPath:orphan.path contents:NSData.data attributes:@{NSFilePosixPermissions:@0600}]);
            HARNESS_CHECK(SGArtistProfilesClear(SGAccountScope.current) == SGProfileClearComplete);
            HARNESS_CHECK(!access(lease.video.fileSystemRepresentation, F_OK) && access(orphan.fileSystemRepresentation, F_OK));
        }
        HARNESS_AWAIT(access(path.fileSystemRepresentation, F_OK) && ![SGArtistProfile forArtist:uri]);
        HARNESS_AWAIT(!liked.subviews.count);
        HARNESS_CHECK(!gatedImport(folder, image, UTTypeJPEG, ^{
            HARNESS_CHECK([begin() importFile:image type:UTTypeJPEG]);
        }));
        HARNESS_CHECK([SGArtistProfile forArtist:uri].poster);
        HARNESS_CHECK(!gatedImport(folder, image, UTTypeJPEG, ^{
            HARNESS_CHECK(SGArtistProfilesClear(SGAccountScope.current) == SGProfileClearComplete);
        }));
        HARNESS_CHECK(![SGArtistProfile forArtist:uri]);
        [directory invalidate];
        [auth logout];
        __block SPTAuthSessionImplementation *session = authenticate(@"fixture-A");
        HARNESS_CHECK(!gatedImport(folder, image, UTTypeJPEG, ^{
            NSURL *abandoned = [orphan URLByAppendingPathExtension:@"partial"];
            HARNESS_CHECK([NSFileManager.defaultManager createFileAtPath:abandoned.path contents:NSData.data attributes:@{NSFilePosixPermissions:@0600}]);
            [session logout];
            session = authenticate(@"fixture-B");
            HARNESS_CHECK(![SGArtistProfile forArtist:uri]);
            [session logout];
            session = authenticate(@"fixture-A");
            HARNESS_CHECK(![SGArtistProfile forArtist:uri] && access(abandoned.fileSystemRepresentation, F_OK));
        }));
        HARNESS_CHECK(![SGArtistProfile forArtist:uri]);
        [session logout];
        puts("PASS artist profiles: account hooks, identity, storage, still/video, leases, native fade and redesigned precedence");
    }
}
@interface ProfileScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation ProfileScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.traitOverrides.displayScale = 2;
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
        runChecks(window);
        exit(0);
    }];
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        root = [NSURL fileURLWithPath:@(argv[1])];
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
