#import "Redesigned/Kit/SGRMovingCover.h"
#import "Redesigned/Kit/SGRRestingCovers.h"
#import "Redesigned/Home/Home.h"
#import "Shared/AnimatedArtwork/SGMotionTicket.h"
#import "Shared/Player/PlayerEvents.h"

void CoverFixtureMini(UIView *card);
void CoverFixtureWifi(BOOL active);
BOOL CoverFixtureHomeEnabled;
static BOOL appleEnabled;
static NSString *requested;
static dispatch_block_t pendingSmall;
static BOOL unavailable;
static void deliverSmall(void) {
    __attribute__((objc_precise_lifetime)) dispatch_block_t delivery = pendingSmall;
    HARNESS_CHECK(delivery);
    pendingSmall = nil;
    requested = nil;
    delivery();
}
NSString *const SGPlayerTransitionNotification = @"fixture.player.transition";
BOOL SGPlayerIsOpen(void) { return NO; }
CFTimeInterval SGPlayerTransitionEnds(void) { return 0; }
BOOL SGRPlayerIsTransitioning(void) { return NO; }
void SGRObservePlayerTransition(id owner, void (^changed)(id owner)) {}
BOOL SGMotionAppleMusicOn(void) { return appleEnabled; }
SGMotionTicket *SGMotionSmallCover(NSString *artist, NSString *album, void (^done)(NSURL *, BOOL)) {
    HARNESS_CHECK(!pendingSmall && appleEnabled && [artist isEqual:@"Artist"]);
    SGMotionTicket *ticket = [SGMotionTicket new];
    requested = album;
    pendingSmall = ^{
        if (!ticket.cancelled) done(unavailable ? nil : clip(), !unavailable);
    };
    return ticket;
}

@interface CoverFixtureFunkisViewController : UIViewController @end
@implementation CoverFixtureFunkisViewController @end
@interface CoverFixtureSimpleCard : UIView
- (instancetype)initWithAlbum:(NSURL *)url title:(NSString *)title;
@end
UIImageView *SGRHomeLargeCardCover(UIView *card) { return nil; }

static UIImageView *homeCard(UIView *host, NSString *uri, NSString *title, CGFloat y, CGFloat side) {
    UIView *element = [[CoverFixtureSimpleCard alloc] initWithAlbum:[NSURL URLWithString:uri] title:title];
    element.frame = CGRectMake(10, y, side, side + 20);
    [host addSubview:element];
    UIView *card = [[UIView alloc] initWithFrame:element.bounds];
    card.accessibilityIdentifier = @"Components.UI.HomeCard";
    [element addSubview:card];
    UIView *picture = [[UIView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    picture.accessibilityIdentifier = @"Encore.ImageView";
    [card addSubview:picture];
    UIImageView *image = [[UIImageView alloc] initWithFrame:picture.bounds];
    [picture addSubview:image];
    UIView *caption = [[UIView alloc] initWithFrame:CGRectMake(0, side, side, 20)];
    caption.accessibilityIdentifier = @"Encore.Label";
    [card addSubview:caption];
    UILabel *artist = [[UILabel alloc] initWithFrame:caption.bounds];
    artist.text = @"Album • Artist";
    [caption addSubview:artist];
    SGRHomeNoteMovingCard(card, YES);
    return image;
}

static void checkMovingCovers(void) {
    appleEnabled = YES;
    CoverFixtureHomeEnabled = YES;
    UIViewController *page = [CoverFixtureFunkisViewController new];
    [window.rootViewController addChildViewController:page];
    page.view.frame = window.bounds;
    page.view.traitOverrides.displayScale = 2;
    [window.rootViewController.view addSubview:page.view];
    [page didMoveToParentViewController:window.rootViewController];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 80, 260, 320)];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentSize = CGSizeMake(260, 600);
    [page.view addSubview:list];
    UIImageView *small = homeCard(list, albumA, @"Small", 0, 80);
    UIImageView *large = homeCard(list, albumB, @"Large", 110, 100);
    homeCard(list, @"spotify:album:0000000000000000000003", @"Clipped", 250, 140);
    CoverFixtureWifi(YES);
    HARNESS_AWAIT(requested != nil);
    HARNESS_CHECK([requested isEqual:@"Large"]);
    deliverSmall();
    HARNESS_AWAIT(video(large).readyForDisplay && video(large).player.rate > 0);
    HARNESS_CHECK(video(large).player.muted && !video(small));
    HARNESS_AWAIT(SGRMovingCover.playing.played > 0);
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTransitionNotification object:nil];
    HARNESS_AWAIT(requested != nil);
    HARNESS_CHECK([requested isEqual:@"Large"] && !video(large));
    deliverSmall();
    HARNESS_AWAIT(requested != nil);
    HARNESS_CHECK([requested isEqual:@"Small"] && !video(large));
    deliverSmall();
    HARNESS_AWAIT(video(small).readyForDisplay);
    list.contentOffset = CGPointMake(0, 30);
    HARNESS_CHECK(!SGRMovingCover.playing);
    CoverFixtureWifi(NO);
    HARNESS_AWAIT(!video(small));
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    UIScrollView *retired = list;
    list = [[UIScrollView alloc] initWithFrame:retired.frame];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentSize = retired.contentSize;
    [page.view addSubview:list];
    for (UIView *child in retired.subviews)
        if ([child isKindOfClass:CoverFixtureSimpleCard.class]) [list addSubview:child];
    CoverFixtureWifi(YES);
    HARNESS_AWAIT([requested isEqual:@"Large"]);
    retired.contentOffset = CGPointZero;
    unavailable = YES;
    deliverSmall();
    HARNESS_AWAIT([requested isEqual:@"Small"]);
    deliverSmall();
    unavailable = NO;
    HARNESS_CHECK(!requested);
    list.contentOffset = CGPointMake(0, 1);
    HARNESS_AWAIT([requested isEqual:@"Large"]);
    CoverFixtureWifi(NO);
    deliverSmall();
    [page willMoveToParentViewController:nil];
    [page.view removeFromSuperview];
    [page removeFromParentViewController];
    CoverFixtureHomeEnabled = NO;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 120, 280, 56)];
    card.traitOverrides.displayScale = 2;
    [window.rootViewController.view addSubview:card];
    UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(8, 8, 40, 40)];
    image.layer.cornerRadius = 4;
    [card addSubview:image];
    CoverFixtureMini(card);
    reduceMotion = YES;
    HARNESS_CHECK(![SGRMovingCover mayPlayIn:image]);
    reduceMotion = NO;
    state = [QueueState new];
    QueueTrack *track = song(@"mini", @"Track");
    [state setValue:track forKey:@"track"];
    [track setValue:@"Artist" forKey:@"artistName"];
    for (NSString *uri in @[albumA, albumB]) {
        [track setValue:@{@"album_uri":uri, @"album_title":@"Same name"} forKey:@"metadata"];
        for (id<SGPlayerStateObserver> observer in observers.allObjects) [observer playerStateDidChange:state];
        HARNESS_AWAIT(requested != nil);
        HARNESS_CHECK([requested isEqual:@"Same name"]);
        deliverSmall();
        HARNESS_AWAIT(video(image).readyForDisplay && video(image).player.rate > 0);
        if ([uri isEqual:albumA]) [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTransitionNotification object:nil];
        else setting(YES);
        HARNESS_CHECK(!video(image) && !SGRMovingCover.playing);
    }
    appleEnabled = NO;
    setting(NO);
    [card removeFromSuperview];
    puts("PASS Home rest arbitration, clipping, scroll, mini album identity, player and local-only handoff");
}
