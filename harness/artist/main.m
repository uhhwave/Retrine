// A mock of Spotify's artist page under its own class names and accessibility identifiers, built from
// trees/clean/artist/01.txt and 05.txt (recorded 2026-09-16), so Redesigned/Artist can be laid out and looked
// at on the Mac. `collapsed` on the launch line shows the header scrolled into its 100pt bar; `late` holds
// the Follow button's word and then the photo back, one after the other, the way a page opened for the first
// time gets them -- each has to reach the redesign on its own (issue #52), and the artwork view carries
// Encore's Swift class name so that it can only be watched the way the phone makes the Kit watch it.
// The follow state comes from a mock of Spotify's collection platform under its real class and selector
// names: `none` at once, or in `late` a second in; Following, as saved, after the tap made at 2.5 s.
#import <UIKit/UIKit.h>
#import "../harness-wait.h"
#import "../shared/bars-check.h"
#import "../shared/bars-player.h"
#import "../album/motion-visibility.h"
#import "../album/hero-veil-check.h"
#import "../album/detail-transition.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Artist/Artist.h"
#import "Core/SGDataRoot.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRStretchHero.h"
#import <objc/runtime.h>

#pragma mark - Spotify's classes, by name

@interface _TtC32CreativeWorkPlatform_TemplateKit12TemplateView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit12TemplateView @end

@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end

// TemplateKit's private HeaderContainer; the redesign finds it by the words in its name.
@interface MockTemplateKitHeaderContainer : UIView @end
@implementation MockTemplateKitHeaderContainer @end

@interface _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView : UIView @end
@implementation _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView @end

@interface MockHeaderForegroundView : UIView @end
@implementation MockHeaderForegroundView @end

@interface MockGradientView : UIView @end
@implementation MockGradientView @end

@interface _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView : UIView { BOOL isPlaying; } @end
@implementation _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView @end

@interface _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton : UIView @end
@implementation _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton @end

// The list's cell. Spotify's sizes itself from its element; the mock answers the height it was built for.
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell
@property (nonatomic) CGFloat natural;
@end
@implementation _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = [attributes copy];
    result.size = CGSizeMake(attributes.size.width, self.natural);
    return result;
}
@end

@interface MockArtistsDNAPageStructuredData : UIView @end
@implementation MockArtistsDNAPageStructuredData @end

@interface FlingOverlay : UIScrollView
@property BOOL flinging;
@property CGFloat measuredHeight;
@property CGFloat measuredOffset;
@end
@implementation FlingOverlay
- (BOOL)isDecelerating { return self.flinging; }
- (CGSize)contentSize { return _measuredHeight ? CGSizeMake(390, _measuredHeight) : super.contentSize; }
- (CGPoint)contentOffset { return _measuredHeight ? CGPointMake(0, _measuredOffset) : super.contentOffset; }
@end

static void checkPageIndicator(UIView *host) {
    FlingOverlay *scroll = [[FlingOverlay alloc] initWithFrame:CGRectMake(0, 0, 390, 800)];
    scroll.traitOverrides.displayScale = 3;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scroll.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    [host addSubview:scroll];
    scroll.contentSize = CGSizeMake(390, 3200);
    [scroll flashScrollIndicators];
    [scroll layoutIfNeeded];
    UIView *indicator = nil;
    for (UIView *view in scroll.subviews)
        if ([view isKindOfClass:NSClassFromString(@"_UIScrollViewScrollIndicator")] &&
            view.bounds.size.height > view.bounds.size.width) indicator = view;
    HARNESS_CHECK(indicator);
    indicator.hidden = NO;
    indicator.alpha = 1;
    SGRStretchHero *first = [SGRStretchHero new], *replacement = [SGRStretchHero new];
    [scroll addSubview:first];
    [scroll addSubview:replacement];
    [first removeFromSuperview];
    scroll.flinging = YES;
    scroll.measuredHeight = 3200;
    scroll.measuredOffset = 800;
    CGRect initial = CGRectMake(384, 200, 3, 200);
    indicator.frame = initial;
    scroll.measuredHeight = 4000;
    CGRect expanded = CGRectMake(384, 160, 3, 160);
    indicator.frame = expanded;
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, initial));
    scroll.flinging = NO;
    indicator.frame = expanded;
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, initial));
    scroll.flinging = YES;
    scroll.measuredOffset = 1200;
    indicator.frame = CGRectMake(384, 240, 3, 160);
    CGRect moved = indicator.frame;
    HARNESS_CHECK(moved.origin.y > initial.origin.y);
    scroll.measuredHeight = 2000;
    scroll.measuredOffset = 1000;
    indicator.frame = CGRectMake(384, 400, 3, 320);
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, moved));
    scroll.measuredHeight = 1280;
    scroll.measuredOffset = 400;
    CGRect shrunk = CGRectMake(384, 250, 3, 500);
    indicator.frame = shrunk;
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, moved));
    indicator.hidden = YES;
    indicator.frame = shrunk;
    indicator.hidden = NO;
    indicator.frame = shrunk;
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, shrunk));
    scroll.measuredHeight = 3200;
    indicator.frame = CGRectMake(384, 100, 3, 200);
    scroll.measuredOffset = 2400;
    CGRect end = CGRectMake(384, 600, 3, 200);
    HARNESS_CHECK(CGRectEqualToRect(SGRPageIndicatorFrame(indicator, end), end));
    scroll.measuredOffset = 800;
    indicator.frame = initial;
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, initial));
    [replacement removeFromSuperview];
    scroll.measuredHeight = 4000;
    indicator.frame = expanded;
    HARNESS_CHECK(CGRectEqualToRect(indicator.frame, expanded));
    [scroll removeFromSuperview];
}

@interface MockButton : UIControl @end
@implementation MockButton @end

// The collection platform as 9.1.78 has it: SPTCollectionPlatformState is an option set (saved 1, banned 2,
// none 4), and the provider answers subscribeCollectionStateForURL:completion: with a token to cancel.
@interface SPTCollectionPlatformState : NSObject
@property (nonatomic, readonly) NSInteger rawValue;
@end
@implementation SPTCollectionPlatformState
- (instancetype)initWithRawValue:(NSInteger)raw {
    if ((self = [super init])) _rawValue = raw;
    return self;
}
+ (instancetype)saved { return [[self alloc] initWithRawValue:1]; }
+ (instancetype)banned { return [[self alloc] initWithRawValue:2]; }
+ (instancetype)none { return [[self alloc] initWithRawValue:4]; }
@end

@interface MockRequestToken : NSObject
@property (nonatomic, copy) void (^onCancel)(void);
@end
@implementation MockRequestToken
- (void)cancel {
    NSLog(@"[harness] collection subscription canceled");
    if (self.onCancel) self.onCancel();
}
@end

@interface _TtC23Collection_PlatformImpl35CollectionPlatformStateProviderImpl : NSObject
@property (nonatomic) NSInteger raw;
@property (nonatomic, strong) NSMutableArray *subscribers;
- (void)push:(NSInteger)raw;
@end
@implementation _TtC23Collection_PlatformImpl35CollectionPlatformStateProviderImpl
- (id)subscribeCollectionStateForURL:(NSURL *)url completion:(void (^)(SPTCollectionPlatformState *, NSError *))completion {
    if (!self.subscribers) self.subscribers = [NSMutableArray array];
    void (^copied)(SPTCollectionPlatformState *, NSError *) = [completion copy];
    [self.subscribers addObject:copied];
    NSLog(@"[harness] subscribed for %@", url);
    if (self.raw) completion([[SPTCollectionPlatformState alloc] initWithRawValue:self.raw], nil);
    MockRequestToken *token = [MockRequestToken new];
    __weak typeof(self) weakSelf = self;
    token.onCancel = ^{ [weakSelf.subscribers removeObject:copied]; };
    return token;
}
// As the collection does it: off the main thread.
- (void)push:(NSInteger)raw {
    self.raw = raw;
    for (void (^completion)(SPTCollectionPlatformState *, NSError *) in [self.subscribers copy]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            completion([[SPTCollectionPlatformState alloc] initWithRawValue:raw], nil);
        });
    }
}
@end
typedef _TtC23Collection_PlatformImpl35CollectionPlatformStateProviderImpl MockStateProvider;

@interface SPTCollectionPlatformImplementation : NSObject
@property (nonatomic, strong) MockStateProvider *stateProvider;
@end
@implementation SPTCollectionPlatformImplementation @end

static SPTCollectionPlatformImplementation *sgh_platform;

// The page's controller, which Spotify's answer spt_pageURI with the artist's URI.
@interface MockArtistPageController : UIViewController
@property (nonatomic, copy) NSURL *fixtureURI;
@end
@implementation MockArtistPageController
- (NSURL *)spt_pageURI { return self.fixtureURI ?: [NSURL URLWithString:@"spotify:artist:7n2wHs1TKAczGzO7Dd2rGr"]; }
@end

// Encore's image view, the one every picture Spotify loads arrives in (01.txt:48). Its name is the point of
// the mock: a Swift one, which the Kit refuses to give an instance its own subclass of, so the harness
// watches the photo the way the phone has to -- through an override on the class.
@interface _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815EncoreImageView : UIImageView @end
@implementation _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815EncoreImageView @end

#pragma mark - building the tree

static UIView *box(UIView *parent, Class cls, CGRect frame, NSString *identifier) {
    UIView *view = [[cls alloc] initWithFrame:frame];
    view.accessibilityIdentifier = identifier;
    [parent addSubview:view];
    return view;
}

static UILabel *label(UIView *parent, CGRect frame, NSString *text, CGFloat size, UIColor *color, NSString *identifier) {
    UIView *encore = box(parent, UIView.class, frame, identifier);
    UILabel *inner = [[UILabel alloc] initWithFrame:encore.bounds];
    inner.text = text;
    inner.font = [UIFont boldSystemFontOfSize:size];
    inner.textColor = color;
    inner.accessibilityIdentifier = [identifier stringByAppendingString:@"-internal"];
    [encore addSubview:inner];
    return inner;
}

// A portrait: warm light from the top left over a dark ground, a head and shoulders.
static UIImage *photo(void) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(213, 213)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat components[] = {0.78, 0.52, 0.38, 1, 0.18, 0.12, 0.14, 1};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, NULL, 2);
        CGContextDrawLinearGradient(c, gradient, CGPointZero, CGPointMake(213, 213), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        [[UIColor colorWithRed:0.35 green:0.24 blue:0.22 alpha:1] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(72, 40, 70, 84)] fill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(36, 128, 142, 120) cornerRadius:50] fill];
    }];
}

static UIImageView *glyph(UIView *button, NSString *symbol, CGFloat inset) {
    UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectInset(button.bounds, inset, inset)];
    image.image = [UIImage systemImageNamed:symbol];
    image.tintColor = UIColor.whiteColor;
    [button addSubview:image];
    return image;
}

#pragma mark - the list

// What each cell of the Music list holds, top to bottom (05.txt): its identifier and its height.
static NSArray<NSArray *> *musicList(void) {
    NSMutableArray *items = [NSMutableArray array];
    void (^section)(NSString *, NSArray *) = ^(NSString *heading, NSArray *content) {
        [items addObject:@[@"", @16]];
        [items addObject:@[@"Components.UI.SectionHeadingHome", @36.67, heading]];
        [items addObjectsFromArray:content];
    };
    NSArray *tracks = @[@[@"Components.UI.RetrievalRowElementUI", @64, @"Stitches"], @[@"Components.UI.RetrievalRowElementUI", @64, @"Treat You Better"],
                        @[@"Components.UI.RetrievalRowElementUI", @64, @"Mercy"], @[@"Components.UI.RetrievalRowElementUI", @64, @"There's Nothing Holdin' Me Back"]];
    [items addObject:@[@"Components.UI.SectionHeadingHome", @36.67, @"Popular"]];
    [items addObjectsFromArray:tracks];
    section(@"Artist pick", @[@[@"Components.UI.PinnedItemUI", @120]]);
    section(@"Popular Releases", @[@[@"Components.UI.RetrievalRowElementUI", @104, @"Shawn"], @[@"Components.UI.RetrievalRowElementUI", @104, @"Wonder"]]);
    section(@"Music videos", @[@[@"Components.UI.MusicVideoShelfHeader", @224]]);
    section(@"Watch more from Shawn Mendes", @[@[@"WatchFeedCarouselEntryPointElement", @208]]);
    section(@"About", @[@[@"Components.UI.CreatorBiographyCard", @180]]);
    section(@"Fans Also Like", @[@[@"Components.UI.HomeCard", @178]]);
    return items;
}

@interface SGRListSource : NSObject <UICollectionViewDataSource>
@property (nonatomic, copy) NSArray<NSArray *> *items;
@end

#import "hidden-releases-check.h"
#import "discography-check.h"

@implementation SGRListSource
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return self.items.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    _TtC12Element_List18CollectionViewCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:path];
    NSArray *item = self.items[path.item];
    NSString *kind = item[0];
    CGFloat height = [item[1] doubleValue];
    cell.natural = height;
    // Left unpainted: on the phone the repaint hook clears the base surface, which the harness does not compile.
    cell.backgroundColor = UIColor.clearColor;
    if (configureReleaseFixture(item, cell, view.bounds.size.width)) return cell;
    // A cell a fixture row had gets a plain content view back, not that row's props.
    if (cell.contentConfiguration) {
        cell.contentConfiguration = nil;
        HARNESS_CHECK(![cell.contentView conformsToProtocol:@protocol(UIContentView)]);
    }
    for (UIView *old in cell.contentView.subviews) [old removeFromSuperview];
    if ([kind isEqual:@"Fixture.CoTrack"]) {
        box(cell.contentView, MockArtistsDNAPageStructuredData.class, cell.contentView.bounds, nil);
        return cell;
    }
    UIView *content;
    if ([kind isEqual:@"Components.UI.ListSectionFooter.Button"]) {
        NSInteger rank = item.count > 3 ? [item[3] integerValue] : 0;
        content = [SGRCreatorReleaseFixture popularFooter:rank in:cell].subviews.firstObject;
        content.frame = CGRectMake(0, 0, view.bounds.size.width, height);
        UIButton *button = (id)box(content, UIButton.class, CGRectMake(150, item.count > 3 ? 48 : 8, 90, 32), kind);
        [button setTitle:item[2] forState:UIControlStateNormal];
        if (item.count == 3) return cell;
        kind = @"Components.UI.RetrievalRowElementUI";
        item = @[kind, @64, item[3]];
        height = 64;
    } else content = box(cell.contentView, UIView.class, CGRectMake(0, 0, view.bounds.size.width, height), nil);
    if ([kind isEqual:@"Components.UI.NavigationButtonHome"]) {
        content.accessibilityIdentifier = kind;
        return cell;
    }
    if (!kind.length) return cell;
    UIView *element = box(content, UIView.class, content.bounds, kind);
    BOOL nested = [kind isEqual:@"Fixture.Carousel"];
    if (nested) {
        UICollectionView *carousel = [[UICollectionView alloc] initWithFrame:element.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
        [element addSubview:carousel];
        UICollectionViewCell *card = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:carousel.bounds];
        [carousel addSubview:card];
        if (item.count > 2) card.accessibilityIdentifier = item[2];
        element = box(card.contentView, UIView.class, card.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
    }
    if (nested || [kind isEqual:@"Components.UI.RetrievalRowElementUI_Loaded"]) {
        UIView *row = box(element, UIView.class, element.bounds, @"Encore.ListRow");
        box(row, UIImageView.class, CGRectMake(200,0,40,40), @"Swipe.Action");
        if (path.item == 0 || nested) {
            UIView *leading = box(row, UIView.class, CGRectMake(0,0,18,40), @"Rank.LeadingView");
            label(leading, leading.bounds, @"1", 14, UIColor.whiteColor, @"Rank");
        }
        box(row, UIImageView.class, CGRectMake(22,0,40,40), @"Encore.ImageView");
        box(row, UIControl.class, CGRectMake(270,0,40,40), @"Components.UI.ContextMenuButton-5673WA8EEUSPx1ir26lhGW");
        barsSignal(row, YES);
        return cell;
    }
    CGFloat W = view.bounds.size.width;
    if ([kind isEqualToString:@"Components.UI.SectionHeadingHome"]) {
        label(element, CGRectMake(16, 8, W - 32, 22), item[2], 19, UIColor.whiteColor, @"Encore.Label");
    } else if ([kind isEqualToString:@"Components.UI.RetrievalRowElementUI"]) {
        UIView *art = box(element, UIView.class, CGRectMake(16, 8, height - 16, height - 16), nil);
        art.backgroundColor = [UIColor colorWithRed:0.45 green:0.35 blue:0.30 alpha:1];
        art.layer.cornerRadius = 4;
        label(element, CGRectMake(height + 8, height / 2 - 18, W - height - 40, 18), item[2], 14, UIColor.whiteColor, @"EncoreConsumerMobile.View.Granular.Title");
        UILabel *sub = label(element, CGRectMake(height + 8, height / 2 + 2, W - height - 40, 16), @"Shawn Mendes", 12,
                             [UIColor colorWithWhite:1 alpha:0.6], @"EncoreConsumerMobile.View.Granular.Subtitle");
        sub.font = [UIFont systemFontOfSize:12];
    } else if ([kind isEqualToString:@"Components.UI.HomeCard"]) {
        // A carousel: its own collection painted the AMOLED black, and a page-wide fade, as on the phone.
        element.backgroundColor = UIColor.blackColor;
        UIView *fade = box(element, MockGradientView.class, element.bounds, nil);
        fade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.8];
        UICollectionViewCell *card = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(16, 4, 153, height - 8)];
        card.backgroundColor = UIColor.blackColor;
        [element addSubview:card];
    } else {
        UIView *card = box(element, UIView.class, CGRectMake(16, 4, W - 32, height - 8), nil);
        card.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1];
        card.layer.cornerRadius = 8;
        label(card, CGRectMake(12, 12, W - 60, 18), [kind componentsSeparatedByString:@"."].lastObject, 13,
              [UIColor colorWithWhite:1 alpha:0.7], @"Encore.Label");
    }
    return cell;
}
@end

#pragma mark - the row's Play

static void checkCoTrackAnchor(UIView *host) {
    Class blend = objc_allocateClassPair(UIViewController.class, "SongDNAPages_ArtistsDNAPageImpl.BlendViewController", 0);
    HARNESS_CHECK(blend);
    objc_registerClassPair(blend);
    UIViewController *controller = [blend new];
    controller.view.frame = CGRectMake(0, 0, 390, 206);
    controller.traitOverrides.displayScale = 3;
    [host addSubview:controller.view];
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                               heightDimension:[NSCollectionLayoutDimension estimatedDimension:120]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size
        subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:controller.view.bounds collectionViewLayout:layout];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [controller.view addSubview:list];
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"cell"];
    SGRListSource *source = [SGRListSource new];
    NSMutableArray *items = [NSMutableArray array];
    for (NSInteger i = 0; i < 30; i++) [items addObject:@[@"Fixture.CoTrack", @103]];
    source.items = items;
    list.dataSource = source;
    [list layoutIfNeeded];
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    HARNESS_AWAIT([list cellForItemAtIndexPath:first].bounds.size.height == 103);
    list.contentOffset = CGPointMake(0, 1800);
    [list layoutIfNeeded];
    HARNESS_CHECK(![list.indexPathsForVisibleItems containsObject:first]);
    [layout invalidateLayout];
    [list layoutIfNeeded];
    HARNESS_CHECK([layout layoutAttributesForItemAtIndexPath:first].size.height == 103);
    [controller.view removeFromSuperview];
}

#import "listeners-check.h"

static BOOL sameColor(UIColor *a, UIColor *b) {
    CGFloat ar, ag, ab, aa, br, bg, bb, ba;
    if (![a getRed:&ar green:&ag blue:&ab alpha:&aa] || ![b getRed:&br green:&bg blue:&bb alpha:&ba]) return NO;
    return fabs(ar - br) < 0.002 && fabs(ag - bg) < 0.002 && fabs(ab - bb) < 0.002 && fabs(aa - ba) < 0.002;
}

static UIImageView *buttonGlyph(UIView *button) {
    for (UIView *sub in button.subviews) if ([sub isKindOfClass:UIImageView.class]) return (id)sub;
    return nil;
}

#import "sections-check.h"

@interface ArtistNavigationDriver : NSObject <UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning>
@property(nonatomic, strong) UIPercentDrivenInteractiveTransition *interaction;
@end
@implementation ArtistNavigationDriver
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)nav
    animationControllerForOperation:(UINavigationControllerOperation)operation
    fromViewController:(UIViewController *)from toViewController:(UIViewController *)to { return self; }
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)nav
    interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)animator { return self.interaction; }
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context { return 0.25; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *to = [context viewForKey:UITransitionContextToViewKey];
    [context.containerView addSubview:to];
    to.alpha = 0;
    [UIView animateWithDuration:[self transitionDuration:context] animations:^{ to.alpha = 1; }
                    completion:^(BOOL finished) { to.alpha = 1; [context completeTransition:!context.transitionWasCancelled]; }];
}
@end

static void checkArtistTransitions(UINavigationController *nav, UILabel *compact, UILabel *local) {
    UIViewController *artist = nav.topViewController, *other = [UIViewController new];
    other.title = @"About";
    ArtistNavigationDriver *driver = [ArtistNavigationDriver new];
    nav.delegate = driver;
    UIFont *font = compact.font;
    for (NSUInteger step = 0; step < 3; step++) {
        BOOL push = step == 0, cancel = step == 1;
        driver.interaction = [UIPercentDrivenInteractiveTransition new];
        if (push) [nav pushViewController:other animated:YES];
        else [nav popViewControllerAnimated:YES];
        HARNESS_AWAIT(nav.transitionCoordinator.isInteractive && compact.window);
        [driver.interaction updateInteractiveTransition:0.5];
        // Mount a fresh UIKit title for each endpoint, independent of the OS's control reuse policy.
        for (NSString *name in @[artist.title, other.title]) {
            UINavigationBar *bar = [[UINavigationBar alloc] initWithFrame:nav.navigationBar.bounds];
            [bar pushNavigationItem:[[UINavigationItem alloc] initWithTitle:name] animated:NO];
            [nav.navigationBar addSubview:bar];
            [bar layoutIfNeeded];
            UIView *title = veilFind(bar, @"_UINavigationBarTitleControl");
            HARNESS_CHECK(title.window);
            if ([name isEqual:artist.title]) HARNESS_CHECK(title.layer.mask && title.accessibilityElementsHidden);
            else HARNESS_CHECK(!title.layer.mask && !title.accessibilityElementsHidden);
            [bar removeFromSuperview];
        }
        HARNESS_CHECK(compact.alpha == 1 && [compact.font isEqual:font] && local.alpha == 0);
        if (cancel) [driver.interaction cancelInteractiveTransition];
        else [driver.interaction finishInteractiveTransition];
        HARNESS_AWAIT(!nav.transitionCoordinator);
        HARNESS_CHECK(nav.topViewController == (push || cancel ? other : artist));
        [nav.navigationBar layoutIfNeeded];
        UIView *settled = veilFind(nav.navigationBar, @"_UINavigationBarTitleControl");
        HARNESS_CHECK(settled.window && (push || cancel ? !settled.layer.mask : settled.layer.mask != nil));
    }
    nav.delegate = nil;
}

@interface ArtistTitleProbe : UIView
@property BOOL traversed;
@end
@implementation ArtistTitleProbe
- (NSArray<UIView *> *)subviews {
    _traversed = YES;
    return super.subviews;
}
@end

static void checkConcealedTitle(UINavigationController *nav, UIView *control) {
    ArtistTitleProbe *probe = [ArtistTitleProbe new];
    [probe addSubview:[UILabel new]];
    [control insertSubview:probe atIndex:0];
    probe.traversed = NO;
    HARNESS_CHECK(SGRLayoutNavigationTitle(nav, control));
    HARNESS_CHECK(SGRLayoutNavigationTitle(nav, control));
    HARNESS_CHECK(!probe.traversed && control.layer.mask && control.accessibilityElementsHidden);
    [probe removeFromSuperview];
}

static void checkArtistNavigation(UIViewController *host, BOOL rtl) {
    UIViewController *artist = [UIViewController new];
    NSString *name = @"Taylor Swift";
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:artist];
    nav.traitOverrides.displayScale = 3;
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    artist.view.semanticContentAttribute = nav.navigationBar.semanticContentAttribute = direction;
    artist.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Return" style:UIBarButtonItemStylePlain target:nil action:nil];
    [host addChildViewController:nav];
    nav.view.frame = host.view.bounds;
    [host.view addSubview:nav.view];
    [nav didMoveToParentViewController:host];
    [nav.view layoutIfNeeded];
    UIView *page = artist.view;
    static char moreKey;
    UIButton *source = [UIButton new];
    SGRMirrorButton *more = SGRPinnedMore(page, &moreKey, source);
    SGRPinnedShare(page, @"Share", ^(UIView *anchor) {});
    CGPoint inner = CGPointMake(more.center.x + (rtl ? 44 : -44), more.center.y);
    UIView *share = [page hitTest:inner withEvent:nil];
    HARNESS_CHECK([share.accessibilityLabel isEqual:@"Share"]);
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:page.bounds];
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [page insertSubview:scroll atIndex:0];
    SGRHeaderInfo *info = [[SGRHeaderInfo alloc] initWithFrame:CGRectMake(0, 0, page.bounds.size.width, 480)];
    // Keep the collapsed offset in range when UIKit detaches the artist page during a push.
    scroll.contentSize = CGSizeMake(scroll.bounds.size.width, CGRectGetMaxY(info.frame) + scroll.bounds.size.height);
    [scroll addSubview:info];
    [info showTitle:name creator:nil length:nil about:nil];
    [info layoutIfNeeded];
    UIView *bar = box(page, MockHeaderForegroundView.class, CGRectMake(0, 0, 390, 128), nil);
    UIView *wrapper = box(bar, UIView.class, CGRectMake(80, -64, 230, 64), nil);
    UILabel *local = label(wrapper, wrapper.bounds, name, 17, UIColor.whiteColor, nil);
    SGRLayoutCompactTitle(page, info, name, bar);
    [info clipUnderTopBarFollowing:scroll onPage:page hero:nil];
    UILabel *compact = info.compactTitle;
    UILabel *hero = [info valueForKey:@"title"];
    HARNESS_CHECK(compact.superview == page && compact.alpha == 0 && local.alpha == 0);
    CGFloat distance = [hero convertPoint:CGPointZero toView:page].y - CGRectGetMaxY(compact.frame);
    scroll.contentOffset = CGPointMake(0, distance - 22);
    HARNESS_CHECK(fabs(hero.alpha - 0.5) < 0.001 && fabs(compact.alpha - 0.5) < 0.001 && local.alpha == 0);
    HARNESS_CHECK(fabs(CGRectGetMidX(compact.frame) - CGRectGetMidX(page.bounds)) < 0.5);
    artist.title = name;
    [nav.navigationBar layoutIfNeeded];
    UIView *control = veilFind(nav.navigationBar, @"_UINavigationBarTitleControl");
    HARNESS_CHECK(control.window && control.layer.mask && control.accessibilityElementsHidden && !control.userInteractionEnabled);
    checkConcealedTitle(nav, control);
    HARNESS_CHECK(info.compactTitle == compact && fabs(compact.alpha - 0.5) < 0.001);
    wrapper.frame = CGRectMake(80, 50, 230, 64);
    scroll.contentOffset = CGPointMake(0, distance + 20);
    HARNESS_CHECK(compact.alpha == 1 && !CGRectIsEmpty(SGRVisibleRectInWindow(compact)) && local.alpha == 0);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSNumber *old = [prefs objectForKey:SGRKeyPageTitleWhenScrolled];
    [prefs setBool:NO forKey:SGRKeyPageTitleWhenScrolled];
    HARNESS_AWAIT(compact.alpha == 0 && hero.alpha == 1);
    HARNESS_CHECK(control.layer.mask && local.alpha == 0);
    checkConcealedTitle(nav, control);
    if (old) [prefs setObject:old forKey:SGRKeyPageTitleWhenScrolled];
    else [prefs removeObjectForKey:SGRKeyPageTitleWhenScrolled];
    HARNESS_AWAIT(compact.alpha == 1 && hero.alpha == 0);
    HARNESS_CHECK(control.layer.mask && local.alpha == 0);
    if (rtl) compact.font = [UIFont fontWithName:@"Georgia" size:15];
    checkArtistTransitions(nav, compact, local);
    HARNESS_AWAIT(!CGRectIsEmpty(SGRVisibleRectInWindow(veilFind(nav.navigationBar, @"_UIButtonBarButton"))));
    control = veilFind(nav.navigationBar, @"_UINavigationBarTitleControl");
    NSString *longTitle = @"A very long artist name which must be fitted and truncated between the pinned controls";
    local.text = longTitle;
    SGRLayoutCompactTitle(page, info, longTitle, bar);
    UIView *back = veilFind(nav.navigationBar, @"_UIButtonBarButton");
    HARNESS_CHECK(back.window && compact.bounds.size.width > 0 && compact.lineBreakMode == NSLineBreakByTruncatingTail);
    CGRect leading = [back convertRect:back.bounds toView:page];
    HARNESS_CHECK(rtl ? CGRectGetMaxX(compact.frame) < CGRectGetMinX(leading) && CGRectGetMinX(compact.frame) > CGRectGetMaxX(share.frame)
                      : CGRectGetMinX(compact.frame) > CGRectGetMaxX(leading) && CGRectGetMaxX(compact.frame) < CGRectGetMinX(share.frame));
    SGRPinnedShare(page, @"Share", nil);
    SGRLayoutCompactTitle(page, info, longTitle, bar);
    HARNESS_CHECK(share.hidden && CGRectIntersectsRect(compact.frame, share.frame) && !CGRectIntersectsRect(compact.frame, more.frame));
    static char downloadKey;
    SGRMirrorButton *download = SGRPinnedDownload(page, &downloadKey, source);
    SGRLayoutCompactTitle(page, info, longTitle, nil);
    HARNESS_CHECK(!download.hidden && compact.bounds.size.width > 0);
    HARNESS_CHECK(rtl ? CGRectGetMinX(compact.frame) > CGRectGetMaxX(download.frame)
                      : CGRectGetMaxX(compact.frame) < CGRectGetMinX(download.frame));
    scroll.contentOffset = CGPointZero;
    HARNESS_CHECK(compact.alpha == 0 && hero.alpha == 1 && local.alpha == 0);
    SGRLayoutCompactTitle(page, info, nil, bar);
    [nav.navigationBar layoutIfNeeded];
    HARNESS_CHECK(!compact.superview && !control.layer.mask && !control.accessibilityElementsHidden);
    SGRSetPinnedTitleProgress(page, 1);
    [prefs setBool:NO forKey:SGRKeyPageTitleWhenScrolled];
    HARNESS_AWAIT(control.layer.mask && control.accessibilityElementsHidden);
    checkConcealedTitle(nav, control);
    if (old) [prefs setObject:old forKey:SGRKeyPageTitleWhenScrolled];
    else [prefs removeObjectForKey:SGRKeyPageTitleWhenScrolled];
    HARNESS_AWAIT(!control.layer.mask && !control.accessibilityElementsHidden && control.alpha == 1);
    [nav willMoveToParentViewController:nil];
    [nav.view removeFromSuperview];
    [nav removeFromParentViewController];
    NSLog(@"[harness] PASS artist navigation %@: absent and late native title, live toggle, clearance and release", rtl ? @"RTL" : @"LTR");
}

// `verify-play`: the row as the Music app sets an artist's, [Info] [Play] [Follow], as the two settings have Play, and
// the top bar's [Share] [⋯]. -spotifyglass.redesign.artist.roundPlay YES: a 72pt circle centered on the page with its
// glyph alone in its middle and its word what VoiceOver reads, Info and Follow 48pt either side of it, 20pt off and
// level with its middle. Unset: the capsule, 48pt tall and at least 148 wide, the buttons 48pt and 16pt off. Info is a
// 48pt muted circle named About, and opens the artist's About; Spotify's shuffle stays bound to
// Play's hold and its VoiceOver Shuffle action. Share takes half the pinned capsule and opens the share sheet anchored on
// itself. Play white either way; the glyph and the word in the page's color, or with
// -spotifyglass.redesign.playInPageColour NO in the accent -- Spotify's green #1ED760 here, the harness having no
// accent of its own -- three colors none of which is another. Round with -spotifyglass.redesign.artist.cutOutPlay YES
// too: the glyph unpainted, cut out of the circle by its mask, which is white, or with -spotifyglass.redesign.accentPlay
// YES the accent.
static void verifyPlay(UIView *root) {
    extern NSURL *artistHarnessRoute;
    UIView *artistPage = veilFind(root, @"_TtC32CreativeWorkPlatform_TemplateKit12TemplateView");
    UIControl *share = nil;
    UIView *pinned = nil;
    for (UIView *view in artistPage.subviews) {
        if ([view isKindOfClass:UIControl.class] && [view.accessibilityLabel isEqual:@"Share"]) share = (id)view;
        else if ([view isKindOfClass:SGRMirrorButton.class]) pinned = view;
        HARNESS_CHECK(!([view isKindOfClass:UIButton.class] && [view.accessibilityLabel isEqual:@"About"]));
    }
    HARNESS_CHECK(share && !share.hidden && pinned && CGRectContainsRect(artistPage.bounds, share.frame));
    HARNESS_CHECK(CGSizeEqualToSize(share.bounds.size, CGSizeMake(44, 44)) && CGSizeEqualToSize(pinned.bounds.size, CGSizeMake(44, 44)));
    HARNESS_CHECK(fabs(CGRectGetMidY(share.frame) - CGRectGetMidY(pinned.frame)) < 0.5 &&
                  fabs(CGRectGetMinX(pinned.frame) - CGRectGetMaxX(share.frame)) < 0.5);
    [share layoutIfNeeded];
    CGRect icon = buttonGlyph(share).frame;
    if (!buttonGlyph(share).image.isSymbolImage || icon.size.height < 18 || icon.size.height > 28 ||
        fabs(CGRectGetMidX(icon) - 22) > 1 || fabs(CGRectGetMidY(icon) - 22) > 1)
        HARNESS_FAIL(@"Share glyph %@ in %@", buttonGlyph(share).image, NSStringFromCGRect(icon));
    [share sendActionsForControlEvents:UIControlEventTouchUpInside];
    UIViewController *presenter = root.window.rootViewController;
    HARNESS_AWAIT(presenter.presentedViewController.viewIfLoaded.window);
    UIViewController *sheet = presenter.presentedViewController;
    HARNESS_CHECK([sheet isKindOfClass:UIActivityViewController.class] && sheet.popoverPresentationController.sourceView == share);
    [sheet dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!presenter.presentedViewController);
    // A pass of the header after the photo's color has landed, as the phone has once the page lays out again.
    UIView *header = veilFind(root, @"_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView");
    [header setNeedsLayout];
    [header layoutIfNeeded];
    UIView *info = veilFind(root, @"SGRHeaderInfo"), *hero = veilFind(root, @"SGRArtistHero");
    [info layoutIfNeeded];
    UIControl *play = [info valueForKey:@"play"];
    UIControl *about = [info valueForKey:@"shuffle"];
    UIControl *follow = [info valueForKey:@"trailing"], *shuffle = about;
    HARNESS_CHECK(!about.hidden && [about.accessibilityLabel isEqual:@"About"]);
    [about layoutIfNeeded];
    HARNESS_CHECK([buttonGlyph(about).tintColor isEqual:SGRSecondary()] &&
                  CGSizeEqualToSize(about.subviews.firstObject.bounds.size, CGSizeMake(48, 48)));
    UIImage *infoSymbol = [UIImage systemImageNamed:@"info" withConfiguration:
        [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightMedium]];
    HARNESS_CHECK([buttonGlyph(about).image isEqual:[infoSymbol imageWithAlignmentRectInsets:UIEdgeInsetsZero]]);
    HARNESS_AWAIT([buttonGlyph(follow).image isEqual:[UIImage systemImageNamed:@"star"]]);
    HARNESS_CHECK(!follow.hidden && follow.userInteractionEnabled && !buttonGlyph(follow).hidden);
    [follow sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([buttonGlyph(follow).image isEqual:[UIImage systemImageNamed:@"star.fill"]]);
    artistHarnessRoute = nil;
    [about sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:@"spotify:artist:7n2wHs1TKAczGzO7Dd2rGr:about"]);
    // Play's hold reads and fires Spotify's own shuffle, concealed in its row under the header.
    UIGestureRecognizer *hold = nil;
    for (UIGestureRecognizer *recognizer in play.gestureRecognizers)
        if ([NSStringFromClass(recognizer.class) isEqualToString:@"SGRArtistHold"]) hold = recognizer;
    UIView *spotifyShuffle = [hold valueForKey:@"shuffle"];
    HARNESS_CHECK(hold && [spotifyShuffle.accessibilityIdentifier isEqual:@"Components.UI.ShuffleButton"] && [spotifyShuffle isDescendantOfView:header]);
    HARNESS_CHECK([[hold valueForKey:@"play"] isEqual:[play valueForKey:@"source"]] &&
                  [[hold valueForKey:@"artist"] isEqual:@"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGr"]);
    HARNESS_CHECK([[play.accessibilityCustomActions valueForKey:@"name"] containsObject:@"Shuffle"]);
    UILabel *word = nil;
    UIImageView *glyph = nil;
    for (UIView *v in play.subviews) {
        if ([v isKindOfClass:UILabel.class]) word = (UILabel *)v;
        if ([v isKindOfClass:UIImageView.class]) glyph = (UIImageView *)v;
    }
    HARNESS_CHECK(play && shuffle && follow && word && glyph && glyph.image);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL round = [defaults boolForKey:@"spotifyglass.redesign.artist.roundPlay"];
    BOOL pageColor = ![defaults objectForKey:@"spotifyglass.redesign.playInPageColour"] || [defaults boolForKey:@"spotifyglass.redesign.playInPageColour"];
    BOOL cut = round && [defaults boolForKey:@"spotifyglass.redesign.artist.cutOutPlay"];
    BOOL accentFill = cut && [defaults boolForKey:@"spotifyglass.redesign.accentPlay"];
    CGFloat width = info.bounds.size.width, side = 48, gap = round ? 20 : 16;
    HARNESS_CHECK(fabs(CGRectGetMidX(play.frame) - width / 2) < 0.5);
    HARNESS_CHECK(CGSizeEqualToSize(shuffle.bounds.size, CGSizeMake(side, side)) && CGSizeEqualToSize(follow.bounds.size, CGSizeMake(side, side)));
    HARNESS_CHECK(fabs(CGRectGetMinX(play.frame) - CGRectGetMaxX(shuffle.frame) - gap) < 0.5);
    HARNESS_CHECK(fabs(CGRectGetMinX(follow.frame) - CGRectGetMaxX(play.frame) - gap) < 0.5);
    HARNESS_CHECK(fabs(CGRectGetMidY(shuffle.frame) - CGRectGetMidY(play.frame)) < 0.5);
    HARNESS_CHECK(fabs(CGRectGetMidY(follow.frame) - CGRectGetMidY(play.frame)) < 0.5);
    if (round) {
        HARNESS_CHECK(CGSizeEqualToSize(play.bounds.size, CGSizeMake(72, 72)) && fabs(play.layer.cornerRadius - 36) < 0.5);
        HARNESS_CHECK(word.hidden && !glyph.hidden && glyph.image.isSymbolImage && glyph.bounds.size.height >= 28);
        HARNESS_CHECK(fabs(CGRectGetMidX(glyph.frame) - 36) < 0.5 && fabs(CGRectGetMidY(glyph.frame) - 36) < 0.5);
    } else {
        HARNESS_CHECK(play.bounds.size.height == 48 && play.bounds.size.width >= 148 && !word.hidden);
    }
    // One accessibility element, a button named with Spotify's word.
    HARNESS_CHECK(play.isAccessibilityElement && (play.accessibilityTraits & UIAccessibilityTraitButton));
    HARNESS_CHECK([play.accessibilityLabel isEqualToString:@"Play"]);
    UIColor *white = UIColor.whiteColor, *accent = [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1];
    UIColor *page = [hero valueForKey:@"fieldColor"];
    HARNESS_CHECK(page && !sameColor(page, white) && !sameColor(page, accent) && !sameColor(white, accent));
    HARNESS_CHECK(sameColor(play.backgroundColor, accentFill ? accent : white));
    // Cut out: the glyph drawn by the hole in the capsule's own mask, not painted (cutout-check.sh reads the pixels).
    HARNESS_CHECK(cut == (play.layer.mask != nil) && glyph.alpha == (cut ? 0 : 1));
    if (cut) {
        NSLog(@"[harness] PASS artist play round cut out of %@: %@", accentFill ? @"the accent" : @"white", NSStringFromCGRect(play.frame));
        NSLog(@"[harness] SHOT artist-play-cutout-%@", accentFill ? @"accent" : @"white");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ exit(0); });
        return;
    }
    UIColor *content = pageColor ? page : accent;
    if (!sameColor(glyph.tintColor, content) || (!round && !sameColor(word.textColor, content)))
        HARNESS_FAIL(@"Play's glyph %@ and word %@, not %@", glyph.tintColor, word.textColor, content);
    NSLog(@"[harness] PASS artist play %@ in %@: %@, fill white, glyph %@", round ? @"round" : @"capsule",
          pageColor ? @"the page's color" : @"the accent", NSStringFromCGRect(play.frame), content);
    NSLog(@"[harness] SHOT artist-play-%@", round ? @"round-accent" : @"capsule-page");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ exit(0); });
}

#pragma mark - the name

static void verifyCentred(NSString *what, UIView *view, CGFloat width) {
    if (fabs(CGRectGetMidX(view.frame) - width / 2) > 0.5)
        HARNESS_FAIL(@"%@ at %@, not centred on the page %.0fpt across", what, NSStringFromCGRect(view.frame), width);
}

static void verifyCentredText(NSString *what, UILabel *label, CGFloat width) {
    if (label.textAlignment != NSTextAlignmentCenter) HARNESS_FAIL(@"%@ aligned %ld, not centred", what, (long)label.textAlignment);
    verifyCentred(what, label, width);
}

static void verifyArtistBadge(UIView *header, SGRHeaderInfo *info, UIView *title) {
    CGFloat width = info.bounds.size.width;
    CGFloat standard = [info contentHeightForWidth:width];
    UIView *marker = box(header, UIView.class, CGRectZero, @"ImageHeaderView.AIPersonaBadge");
    [header setNeedsLayout]; [header layoutIfNeeded]; [info layoutIfNeeded];
    UIView *badge = SGFirstView(info, ^BOOL(UIView *view) { return [view.accessibilityIdentifier isEqual:@"retrine.artist.aiBadge"]; });
    HARNESS_CHECK(badge && badge.bounds.size.height > 0 && !badge.hidden);
    verifyCentred(@"AI badge", badge, width);
    UIView *listeners = [info valueForKey:@"length"], *play = [info valueForKey:@"play"];
    HARNESS_CHECK(CGRectGetMinY(badge.frame) >= CGRectGetMaxY(title.frame) &&
                  CGRectGetMaxY(badge.frame) <= CGRectGetMinY(listeners.frame) &&
                  CGRectGetMaxY(listeners.frame) <= CGRectGetMinY(play.frame));
    [marker removeFromSuperview];
    [header setNeedsLayout]; [header layoutIfNeeded]; [info layoutIfNeeded];
    HARNESS_CHECK(!badge.superview && standard == [info contentHeightForWidth:width]);
}

// `verify-title`: the artist's name the Music app's way on iOS 26 -- Large Title bold (capped at Extra Large), centred on
// the page, the listeners line centred under it, both clear of the row under them; a name too long for a line wraps
// centred, in two lines at most; a logo standing for the name is centred in its place, the listeners line still centred
// under it. The same right to left (-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES on the launch line,
// which `rtl` asserts the page took). HARNESS_ARTIST names the artist. "[harness] SHOT artist-title" comes before the
// checks, 1.5 s ahead of them, for title-check.py's screenshot; then a PASS line and exit 0, or a FAIL and exit 1.
static void verifyTitle(UIView *root, BOOL rtl) {
    UIView *header = veilFind(root, @"_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView");
    header.traitOverrides.displayScale = 2;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    SGRHeaderInfo *info = (SGRHeaderInfo *)veilFind(root, @"SGRHeaderInfo");
    [info layoutIfNeeded];
    NSLog(@"[harness] SHOT artist-title");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [info layoutIfNeeded];
        UILabel *title = [info valueForKey:@"_title"], *listeners = [info valueForKey:@"_length"];
        UIView *play = [info valueForKey:@"play"], *shuffle = [info valueForKey:@"shuffle"], *follow = [info valueForKey:@"trailing"];
        NSString *name = NSProcessInfo.processInfo.environment[@"HARNESS_ARTIST"] ?: @"Shawn Mendes";
        CGFloat width = info.bounds.size.width;
        HARNESS_CHECK(info && play && shuffle && follow);
        HARNESS_CHECK([title.text isEqualToString:name] && !title.hidden && !listeners.hidden);
        HARNESS_CHECK((info.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) == rtl);

        UIContentSizeCategory now = UIApplication.sharedApplication.preferredContentSizeCategory;
        UIContentSizeCategory capped = UIContentSizeCategoryCompareToCategory(now, UIContentSizeCategoryExtraLarge) == NSOrderedDescending
            ? UIContentSizeCategoryExtraLarge : now;
        CGFloat large = [UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle
                            compatibleWithTraitCollection:[UITraitCollection traitCollectionWithPreferredContentSizeCategory:capped]].pointSize;
        CGFloat weight = [[title.font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute][UIFontWeightTrait] doubleValue];
        if (fabs(title.font.pointSize - large) > 0.01 || weight < UIFontWeightBold - 0.01)
            HARNESS_FAIL(@"the name is %.1fpt weight %.2f, not Large Title bold at %@ (%.1fpt)", title.font.pointSize, weight, capped, large);

        verifyCentredText(@"the name", title, width);
        verifyCentredText(@"the listeners line", listeners, width);
        // Wrapped, not cut, up to its two lines; a name one line can't hold takes more than one.
        CGFloat needed = ceil([title sizeThatFits:CGSizeMake(title.bounds.size.width, CGFLOAT_MAX)].height);
        if (title.bounds.size.height < needed - 0.5) HARNESS_FAIL(@"the name is %.1fpt high, its lines %.1fpt", title.bounds.size.height, needed);
        BOOL wraps = [title.text sizeWithAttributes:@{NSFontAttributeName: title.font}].width > title.bounds.size.width;
        HARNESS_CHECK(title.numberOfLines == 2 && wraps == (title.bounds.size.height > title.font.lineHeight * 1.5));
        CGFloat row = MIN(CGRectGetMinY(play.frame), MIN(CGRectGetMinY(shuffle.frame), CGRectGetMinY(follow.frame)));
        HARNESS_CHECK(CGRectGetMaxY(title.frame) <= CGRectGetMinY(listeners.frame) + 0.5);
        if (CGRectGetMaxY(listeners.frame) > row + 0.5)
            HARNESS_FAIL(@"the listeners line ends at %.1f, inside the row from %.1f", CGRectGetMaxY(listeners.frame), row);
        CGRect named = title.frame;

        // A logo arriving for the name: in the name's place, centred, the listeners line still centred under it.
        UIImage *logo = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(600, 200)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.whiteColor setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 600, 200) cornerRadius:40] fill];
        }];
        [info showTitleImage:logo];
        [info layoutIfNeeded];
        UIView *picture = [info valueForKey:@"_logo"];
        HARNESS_CHECK(!picture.hidden && picture.frame.size.width > 0 && picture.frame.size.width < width);
        verifyCentred(@"the logo", picture, width);
        verifyCentredText(@"the listeners line under the logo", listeners, width);
        HARNESS_CHECK(CGRectGetMaxY(picture.frame) <= CGRectGetMinY(listeners.frame) + 0.5);
        verifyArtistBadge(header, info, picture);
        NSLog(@"[harness] PASS artist title%@ \"%@\": %@ centred (%@), logo %@ centred, listeners %@ under it", rtl ? @" rtl" : @"", name,
              NSStringFromCGRect(named), wraps ? @"wrapped" : @"one line", NSStringFromCGRect(picture.frame),
              NSStringFromCGRect(listeners.frame));
        exit(0);
    });
}

#pragma mark - the page

#include "logo-check.h"

@interface SGRHarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) SGRListSource *source;
@property (nonatomic, strong) UICollectionViewDiffableDataSource *listenersSource;
@end

@implementation SGRHarnessDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"motion-visibility"]) {
        motionVisibilityCheck(self.window, YES);
        return YES;
    }
    CGFloat W = self.window.bounds.size.width, H = self.window.bounds.size.height;
    BOOL collapsed = [NSProcessInfo.processInfo.arguments containsObject:@"collapsed"];
    BOOL late = [NSProcessInfo.processInfo.arguments containsObject:@"late"];
    sgh_platform = [SPTCollectionPlatformImplementation new];
    sgh_platform.stateProvider = [MockStateProvider new];
    if (!late) sgh_platform.stateProvider.raw = 4;
    // Some part of Spotify reaches for the provider before the page does.
    (void)sgh_platform.stateProvider;

    UIViewController *root = [MockArtistPageController new];
    root.view.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.07 alpha:1];
    BOOL checkHiddenReleases = [NSProcessInfo.processInfo.arguments containsObject:@"verify-hidden-releases"];
    BOOL discography = [NSProcessInfo.processInfo.arguments containsObject:@"verify-discography"];
    BOOL full = fullReleasesFixture();
    if (discography) ((MockArtistPageController *)root).fixtureURI = [NSURL URLWithString:@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"];
    UINavigationController *navigation = nil;
    if (full) {
        missingCover = NO;
        installDiscCovers();
        navigation = [[UINavigationController alloc] initWithRootViewController:root];
        self.window.rootViewController = navigation;
    } else if (checkHiddenReleases) {
        // Wonder saved hidden from an earlier session, and the page opens before Spotify names its artist: neither
        // its controller nor its ⋯ carries it yet (verifyHiddenReleases gives the ⋯ the artist).
        [NSUserDefaults.standardUserDefaults setObject:@{kHiddenArtist: @{kAlbumWonder: @[@"Wonder", @"Shawn Mendes"]}}
                                                forKey:SGRKeyArtistHiddenReleases];
        ((MockArtistPageController *)root).fixtureURI = [NSURL URLWithString:@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"];
        navigation = [[UINavigationController alloc] initWithRootViewController:root];
        navigation.navigationBarHidden = YES;
        self.window.rootViewController = navigation;
    } else {
        self.window.rootViewController = root;
    }

    UIView *page = box(root.view, _TtC32CreativeWorkPlatform_TemplateKit12TemplateView.class, CGRectMake(0, 0, W, H), @"creator-page");
    page.traitOverrides.displayScale = 3;
    // The fixture combines PCFF's scrolling owner and its mirrored content host in one view.
    UIScrollView *scroll = (UIScrollView *)box(page, UIScrollView.class, page.bounds, @"PCFFTabLayoutViewController.overlayScrollView");
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    UIView *stack = box(scroll, UIView.class, CGRectMake(0, 0, W, 3000), nil);
    UICollectionViewCell *likedCell = [NSProcessInfo.processInfo.arguments containsObject:@"verify-sections"] ? earlyLikedRow(page) : nil;

    // the header, 568pt with the headline
    BOOL logoCheck = [NSProcessInfo.processInfo.arguments containsObject:@"verify-logos"];
    UIView *container = box(stack, MockTemplateKitHeaderContainer.class, CGRectMake(0, 0, W, logoCheck ? 90 : 568), nil);
    UIView *element = box(container, UIView.class, collapsed ? CGRectMake(0, 468, W, 100) : CGRectMake(0,0,W,568), nil);
    UIView *header = box(element, _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView.class, element.bounds, nil);

    UIView *clip = box(header, UIView.class, CGRectMake(0, 0, W, collapsed ? 0 : 424.67), nil);
    clip.clipsToBounds = YES;
    UIView *artwork = box(clip, UIView.class, CGRectMake(-11.33, 0, 424.67, 424.67), @"Components.Header.UI.ArtworkImage");
    UIImageView *picture = [[_TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815EncoreImageView alloc]
                            initWithFrame:artwork.bounds];
    BOOL edges = [NSProcessInfo.processInfo.arguments containsObject:@"veil-edges"];
    if (!late) picture.image = edges ? veilRedStill() : photo();
    picture.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage.ImageView";
    [artwork addSubview:picture];
    UIView *wash = box(clip, MockGradientView.class, CGRectMake(-11.33, 310.67, 424.67, 257.33), nil);
    wash.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];

    UIView *titleBox = box(header, UIView.class, CGRectMake(16, 334.67, 370, 54), nil);
    label(titleBox, CGRectMake(0, 0, 370, 54), NSProcessInfo.processInfo.environment[@"HARNESS_ARTIST"] ?: @"Shawn Mendes", 45, UIColor.whiteColor, @"Encore.AdaptiveTitle");
    UIView *badge = box(header, UIStackView.class, CGRectMake(16, 390.67, 114.67, 24), @"ImageHeaderView.VerifiedBadge");
    label(badge, CGRectMake(20, 4, 94, 15), @"Verified by Spotify", 11, UIColor.whiteColor, @"Encore.Label");
    UIView *meta = box(header, UIView.class, CGRectMake(16, 432.67, 370, 15.33), nil);
    label(meta, CGRectMake(0, 0, 314, 15.33), @"58,4M monthly listeners", 11, [UIColor colorWithWhite:1 alpha:0.7],
          @"Components.Header.UI.Metadata");

    UIView *row = box(header, UIStackView.class, CGRectMake(4, 456, 394, 48), nil);
    UIView *follow = box(row, MockButton.class, CGRectMake(70, 8, 66, 32), @"Curation.FollowButtonElementKit.FollowButton");
    follow.accessibilityLabel = @"Follow";
    follow.layer.borderColor = UIColor.grayColor.CGColor;
    follow.layer.borderWidth = 1;
    follow.layer.cornerRadius = 16;
    UILabel *followWord = label(follow, CGRectMake(16, 8, 40, 16), late ? @"" : @"Follow", 11, UIColor.whiteColor, @"Encore.Label");
    if (late) follow.accessibilityLabel = nil;
    [(UIControl *)follow addTarget:self action:@selector(toggleFollow:) forControlEvents:UIControlEventTouchUpInside];
    glyph(box(row, MockButton.class, CGRectMake(148, 0, 48, 48), checkHiddenReleases || discography ? @"Components.UI.ContextMenuButton" : @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGr"), @"ellipsis", 12);
    glyph(box(row, MockButton.class, CGRectMake(278, 0, 48, 48), @"Components.UI.ShuffleButton"), @"shuffle", 12);
    UIView *play = box(row, _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView.class, CGRectMake(334, 0, 48, 48), @"header-play-button");
    UIControl *condensed = (UIControl *)box(play, MockButton.class, play.bounds, nil);
    condensed.accessibilityLabel = @"Play";
    UIImageView *disc = glyph(condensed, @"play.fill", 0);
    disc.contentMode = UIViewContentModeCenter;
    disc.backgroundColor = [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1];
    disc.layer.cornerRadius = 24;
    disc.clipsToBounds = YES;

    UIView *headline = box(header, UIStackView.class, CGRectMake(0, 504, W, 64), nil);
    UIView *banner = box(headline, UIView.class, CGRectMake(16, 16, W - 32, 40), @"Components.UI.ArtistHeadline");
    banner.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    label(banner, CGRectMake(40, 12, 280, 16), @"Pre-save the upcoming album", 11, UIColor.whiteColor, @"Encore.Label");

    UIView *foreground = box(header, MockHeaderForegroundView.class, CGRectMake(0, 0, W, 0), nil);
    UIView *bar = box(foreground, UIView.class, CGRectMake(0, 0, W, 100), nil);
    bar.hidden = !collapsed;
    UIView *barGradient = box(bar, MockGradientView.class, bar.bounds, nil);
    barGradient.backgroundColor = [UIColor colorWithWhite:0.03 alpha:1];
    UILabel *barName = label(bar, CGRectMake(80, 62, 242, 20), @"Shawn Mendes", 13, UIColor.whiteColor, @"Encore.Label");
    barName.textAlignment = NSTextAlignmentCenter;

    // the tabs and, under them, the Music list
    UIView *tabs = box(stack, UIView.class, CGRectMake(0, 568, W, 2400), @"PCFFTabLayoutViewController.tabsViewAccessibilityID");
    UIView *strip = box(tabs, UIView.class, CGRectMake(0, 0, W, 44), @"Components.UI.TabsSectionHeading");
    for (int i = 0; i < 3; i++) {
        UIView *tab = box(strip, _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton.class,
                          CGRectMake(16 + i * 64, 6, 56, 32), nil);
        label(tab, tab.bounds, @[@"Music", @"Video", @"Merch"][i], 13, UIColor.whiteColor, @"Encore.Label");
    }
    UIScrollView *pages = (UIScrollView *)box(tabs, UIScrollView.class, CGRectMake(0, 44, W, 2356), nil);
    UIView *listView = box(pages, _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView.class, pages.bounds, nil);
    listView.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.07 alpha:1];
    UICollectionViewFlowLayout *flow = [UICollectionViewFlowLayout new];
    flow.minimumLineSpacing = 0;
    flow.estimatedItemSize = CGSizeMake(W, 60);
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:listView.bounds collectionViewLayout:flow];
    list.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.07 alpha:1];
    list.scrollEnabled = NO;
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"cell"];
    self.source = [SGRListSource new];
    BOOL checkListeners = [NSProcessInfo.processInfo.arguments containsObject:@"verify-listeners"];
    BOOL reloadSections = [NSProcessInfo.processInfo.arguments containsObject:@"reload-sections"];
    self.source.items = reloadSections ? @[
        @[@"", @16],
        @[@"Components.UI.SectionHeadingHome", @36, @"Videos"],
        @[@"Components.UI.MusicVideoShelfHeader", @224]
    ] : checkListeners ? listenersItems(NO) : checkHiddenReleases ? hiddenReleasesMusicList() : musicList();
    if (checkListeners) {
        CGRect frame = list.frame;
        frame.size.height = 180;
        list.frame = frame;
    }
    [listView addSubview:list];
    if (discography || full) {
        [list removeFromSuperview];
        list = scrollList(listView, 64);
        list.frame = listView.bounds;
        list.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        self.source.items = hiddenReleasesMusicList();
    }
    if (checkListeners) {
        // Match Element_List's real data-source boundary, including UIKit's
        // retained-cell reconfiguration (which does not call prepareForReuse).
        self.listenersSource = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:list
            cellProvider:^UICollectionViewCell *(UICollectionView *view, NSIndexPath *path, id item) {
                return [self.source collectionView:view cellForItemAtIndexPath:path];
            }];
        NSDiffableDataSourceSnapshot *snapshot = [NSDiffableDataSourceSnapshot new];
        [snapshot appendSectionsWithIdentifiers:@[@0]];
        NSMutableArray *items = [NSMutableArray array];
        for (NSUInteger item = 0; item < self.source.items.count; item++) [items addObject:@(item)];
        [snapshot appendItemsWithIdentifiers:items];
        [self.listenersSource applySnapshotUsingReloadData:snapshot completion:nil];
    } else {
        list.dataSource = self.source;
    }
    BOOL barsCase = [NSProcessInfo.processInfo.arguments containsObject:@"playing-bars"];
    if (barsCase) self.source.items = @[@[@"Components.UI.RetrievalRowElementUI_Loaded", @64],
                                        @[@"Components.UI.RetrievalRowElementUI_Loaded", @104], @[@"Fixture.Carousel", @64]];
    scroll.contentSize = CGSizeMake(W, 3000);
    if (collapsed) scroll.contentOffset = CGPointMake(0, 468);

    [self.window makeKeyAndVisible];

    if (barsCase) {
        checkPageIndicator(root.view);
        checkCoTrackAnchor(root.view);
        UIView *jam = barsSignal(root.view, YES);
        HarnessWhen(@"artist list materialized", ^BOOL { return list.visibleCells.count == 3; }, ^{
            UIView *track = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
            UIView *release = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]];
            UIView *carousel = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:2 inSection:0]];
            SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
            barsToggle(YES);
            UIView *art = SGRFindByIdentifier(track, @"Encore.ImageView", NULL);
            HARNESS_CHECK(barsIn(track) && CGRectEqualToRect(barsIn(track).frame, art.frame));
            HARNESS_CHECK(!barsIn(release) && jam.subviews.firstObject.alpha == .625);
            HARNESS_CHECK(!barsIn(carousel) && SGRFindByIdentifier(carousel, @"Components.UI.PlayIndicator", NULL).subviews.firstObject.alpha == .625);
            HARNESS_CHECK(SGRFindByIdentifier(release, @"Components.UI.PlayIndicator", NULL).subviews.firstObject.alpha == .625);
            SGRFixturePlayingTrack(@"spotify:track:0000000000000000000001");
            HARNESS_CHECK(!barsIn(track));
            SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
            UIView *duplicateRow = SGRFindByIdentifier(release, @"Encore.ListRow", NULL);
            UIView *rank = box(duplicateRow, UIView.class, CGRectMake(0,0,18,40), @"Rank.LeadingView");
            label(rank, rank.bounds, @"2", 14, UIColor.whiteColor, @"Rank");
            [release setNeedsLayout]; [release layoutIfNeeded];
            HARNESS_CHECK(!barsIn(track) && !barsIn(release));
            rank.alpha = 0;
            [CATransaction flush];
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!barsIn(release) && barsIn(track));
                HARNESS_CHECK(SGRFindByIdentifier(track, @"Rank", NULL).alpha == 1);
                // Let the outgoing watch's queued peer refresh finish before the rank returns.
                dispatch_async(dispatch_get_main_queue(), ^{
                    rank.alpha = 1;
                    [CATransaction flush];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (barsIn(track) || barsIn(release)) HARNESS_FAIL(@"a restored duplicate rank must withdraw both marks");
                        barsToggle(NO);
                        NSLog(@"[harness] PASS artist playing bars");
                        exit(0);
                    });
                });
            });
        });
        return YES;
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"verify-logos"]) {
        HarnessWhen(@"logo menu attached", ^BOOL { return [(SGRHeaderInfo *)veilFind(root.view, @"SGRHeaderInfo") chooseLogo] != nil; }, ^{
            verifyLogos((MockArtistPageController *)root, header, scroll);
        });
        return YES;
    }

    if (full) {
        verifyReleasesPage(navigation, list);
        return YES;
    }
    if (discography) {
        verifyDiscography(list, self.source, header);
        return YES;
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"verify-sections"]) {
        HarnessWhen(@"artist page ready", ^BOOL {
            return [veilFind(page, @"SGRArtistHero") valueForKey:@"fieldColor"] &&
                UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{
            bar.hidden = NO;
            HARNESS_CHECK([(SGRHeaderInfo *)veilFind(page, @"SGRHeaderInfo") compactTitle]);
            checkDetailTransition(page, (id)veilFind(page, @"SGRHeaderInfo"), barName, ^(CGFloat d) {
                scroll.contentOffset = CGPointMake(0, d);
            });
            checkPhotoDissolve(veilFind(page, @"SGRArtistHero"));
            checkArtistNavigation(root, NO);
            checkArtistNavigation(root, YES);
            verifyLikedRow(likedCell, page, header, (MockArtistPageController *)root);
            verifySections(page);
        });
        return YES;
    }
    if (checkHiddenReleases) {
        HarnessWhen(@"artist header and Music list ready", ^BOOL {
            return veilFind(root.view, @"SGRHeaderInfo").window != nil && list.visibleCells.count == self.source.items.count;
        }, ^{
            verifyHiddenReleases(navigation, header, list, self.source);
        });
        return YES;
    }

    if (checkListeners) {
        HarnessWhen(@"artist header ready for listener checks", ^BOOL { return veilFind(root.view, @"SGRHeaderInfo").window != nil; }, ^{
            verifyListeners(root, header, list, self.source);
        });
        return YES;
    }

    if (reloadSections) {
        HarnessWhen(@"artist collection visible", ^BOOL { return list.window != nil; }, ^{
            [list layoutIfNeeded];
            for (NSInteger item = 0; item < 3; item++) {
                UICollectionViewLayoutAttributes *a = [list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:0]];
                HARNESS_CHECK(a && a.size.height == 0);
            }
            self.source.items = @[
                @[@"", @16],
                @[@"Components.UI.SectionHeadingHome", @36, @"Popular"],
                @[@"Components.UI.RetrievalRowElementUI", @64, @"Kept song"]
            ];
            [list reloadData];
            [list layoutIfNeeded];
            NSArray<NSNumber *> *heights = @[@16, @36, @64];
            for (NSInteger item = 0; item < 3; item++) {
                UICollectionViewLayoutAttributes *a = [list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:0]];
                HARNESS_CHECK(a && a.size.height == heights[item].doubleValue);
            }
            NSLog(@"[harness] PASS reloaded artist content and its heading/spacer keep their natural heights");
            exit(0);
        });
        return YES;
    }

    // `logo`: an artist's logo arriving with the page on screen, at 2.5 s, and taken away again at 4.5 s (run
    // with `-spotifyglass.redesign.artist.logo NO` so Apple Music's own does not arrive too). The logo and the
    // name cross over while the block makes room, the logo starting from the name's place.
    if ([NSProcessInfo.processInfo.arguments containsObject:@"logo"]) {
        UIView *rootView = root.view;
        __block UIView *info = nil;
        UIImage *logo = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(600, 200)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.whiteColor setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 600, 200) cornerRadius:40] fill];
        }];
        void (^report)(NSString *) = ^(NSString *when) {
            UIView *picture = [info valueForKey:@"_logo"], *title = [info valueForKey:@"_title"];
            NSLog(@"[harness] logo %@: logo %@ alpha %.2f hidden %d at %@ (fading %@, moving %@), name alpha %.2f at %@", when,
                  [(UIImageView *)picture image] ? @"drawn" : @"empty", picture.alpha, picture.hidden, NSStringFromCGRect(picture.frame),
                  [picture.layer animationForKey:@"opacity"] ? @"yes" : @"no", [picture.layer animationForKey:@"position"] ? @"yes" : @"no",
                  title.alpha, NSStringFromCGRect(title.frame));
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:rootView];
            while (queue.count && !info) {
                UIView *v = queue.firstObject;
                [queue removeObjectAtIndex:0];
                if ([NSStringFromClass(v.class) isEqualToString:@"SGRHeaderInfo"]) info = v;
                [queue addObjectsFromArray:v.subviews];
            }
            report(@"before");
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [info performSelector:NSSelectorFromString(@"showTitleImage:") withObject:logo];
            report(@"arriving");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ report(@"arrived"); });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [info performSelector:NSSelectorFromString(@"showTitleImage:") withObject:nil];
                report(@"leaving");
            });
#pragma clang diagnostic pop
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ report(@"gone"); });
        });
    }

    // What the redesign's Follow draws: nothing before the state, then the glyph for it. A tap on it at
    // 2.5 s, which Spotify answers with Following.
    BOOL checkPlay = [NSProcessInfo.processInfo.arguments containsObject:@"verify-play"];
    for (NSNumber *when in @[@0.5, @1.5, @2.5, @3.0]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(when.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSMutableArray *lines = [NSMutableArray array];
            UIControl *tapped = nil;
            NSMutableArray *queue = [NSMutableArray arrayWithObject:container];
            while (queue.count) {
                UIView *v = queue.firstObject;
                [queue removeObjectAtIndex:0];
                [queue addObjectsFromArray:v.subviews];
                if (![NSStringFromClass(v.class) isEqualToString:@"SGRMirrorButton"] || v.frame.origin.x < 200) continue;
                tapped = (UIControl *)v;
                NSMutableArray *drawn = [NSMutableArray array];
                for (UIView *sub in v.subviews) {
                    if (sub.hidden || sub.alpha < 0.01) continue;
                    NSString *what = NSStringFromClass(sub.class);
                    if ([sub isKindOfClass:UILabel.class]) what = [NSString stringWithFormat:@"\"%@\"", ((UILabel *)sub).text];
                    else if ([sub isKindOfClass:UIImageView.class]) {
                        NSString *symbol = [((UIImageView *)sub).image.description componentsSeparatedByString:@"symbol(system: "].lastObject;
                        what = [NSString stringWithFormat:@"%@ in %@", [symbol componentsSeparatedByString:@")"].firstObject,
                                ((UIImageView *)sub).tintColor];
                    }
                    [drawn addObject:what];
                }
                [lines addObject:[NSString stringWithFormat:@"%@ touches %d a11y \"%@\" draws %@", NSStringFromCGRect(v.frame),
                                  v.userInteractionEnabled, v.accessibilityLabel, [drawn componentsJoinedByString:@", "]]];
            }
            NSLog(@"[harness] follow at %.1fs: %@", when.doubleValue, [lines componentsJoinedByString:@" | "]);
            if (!checkPlay && when.doubleValue == 2.5) [tapped sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
    }

    // The photo and the follow state land after the header has laid out, and neither lays it out again.
    if (late) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            followWord.text = @"Follow";
            follow.accessibilityLabel = @"Follow";
            [sgh_platform.stateProvider push:4];
            NSLog(@"[harness] late: the follow state is in Spotify's collection now");
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            picture.image = photo();
            NSLog(@"[harness] late: the photo is in Spotify's header now");
        });
    }

    // What the Music list came to once every cell answered for itself and the dropped headings were asked
    // again: each cell's kind and height, top to bottom.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSMutableArray *lines = [NSMutableArray array];
        for (NSUInteger i = 0; i < self.source.items.count; i++) {
            UICollectionViewLayoutAttributes *a = [list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]];
            NSArray *item = self.source.items[i];
            NSString *name = item.count > 2 ? item[2] : [item[0] length] ? [item[0] componentsSeparatedByString:@"."].lastObject : @"spacer";
            [lines addObject:[NSString stringWithFormat:@"%@ %.0f", name, a.size.height]];
        }
        NSLog(@"[harness] Music list: %@", [lines componentsJoinedByString:@" | "]);
        UICollectionViewCell *carousel = (UICollectionViewCell *)[list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:self.source.items.count - 1 inSection:0]];
        UIView *band = carousel.contentView.subviews.firstObject.subviews.firstObject;
        UIView *fade = band.subviews.firstObject;
        UIView *card = band.subviews.lastObject;
        NSLog(@"[harness] carousel bg %@, fade masked %d, card bg %@", band.backgroundColor, fade.layer.mask != nil, card.backgroundColor);
        NSLog(@"[harness] strip a=%.2f, pages moved %.0f, list bg %@", strip.alpha, pages.transform.ty, list.backgroundColor);
        // ⋯ is pinned to the page now, not to the header's container, so it holds its place as the page
        // scrolls and the header collapses (issue #57), and it is the back button's 44pt glass.
        UIView *pinned = nil;
        for (UIView *sub in page.subviews) {
            if ([NSStringFromClass(sub.class) isEqualToString:@"SGRMirrorButton"]) pinned = sub;
        }
        NSLog(@"[harness] pinned more: %@ on the page, a=%.2f",
              pinned ? NSStringFromCGRect(pinned.frame) : @"MISSING", pinned.alpha);
    });
    UIView *rootView = root.view;
    if (checkPlay)
        HarnessWhen(@"artist play and field colour", ^BOOL {
            return [veilFind(rootView, @"SGRHeaderInfo") valueForKey:@"play"] && [veilFind(rootView, @"SGRArtistHero") valueForKey:@"fieldColor"];
        }, ^{ verifyPlay(rootView); });
    if ([NSProcessInfo.processInfo.arguments containsObject:@"verify-title"]) {
        BOOL rtl = [NSProcessInfo.processInfo.arguments containsObject:@"rtl"];
        HarnessWhen(@"artist title mounted", ^BOOL { return veilFind(rootView, @"SGRHeaderInfo").window != nil; }, ^{ verifyTitle(rootView, rtl); });
    }
    // `veil` / `veil-off` (../album/hero-veil-check.h): the page scrolled by its own scroll view, the header's container
    // in it.
    NSString *veil = veilMode();
    if (edges) {
        stack.frame = CGRectOffset(stack.frame, 0, 180);
        container.backgroundColor = UIColor.blueColor;
        HarnessWhen(@"artist page visible", ^BOOL {
            return veilFind(rootView, @"SGRArtistHero").window && !veilFind(rootView, @"SGRFieldVeil") &&
                   UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{
            UIView *hero = veilFind(rootView, @"SGRArtistHero"), *motion = [hero valueForKey:@"motion"];
            NSURL *clip = [NSBundle.mainBundle URLForResource:@"veil" withExtension:@"mp4"];
            HARNESS_CHECK(clip);
            for (NSNumber *playing in @[@NO, @YES]) {
                if (playing.boolValue) {
                    [motion showFile:clip];
                    awaitPlaying(motion);
                    untilMotion(@"artist video presented and advancing", ^BOOL {
                        [CATransaction flush];
                        AVPlayerLayer *video = [motion valueForKeyPath:@"clip.video"];
                        return video.readyForDisplay && video.presentationLayer.opacity >= 0.999 &&
                               surface(motion).presentationLayer.opacity >= 0.999 &&
                               CMTimeGetSeconds(graph(motion).currentTime) >= 1;
                    });
                }
                for (NSNumber *d in @[@0, @90, @320]) {
                    scroll.contentOffset = CGPointMake(0, d.doubleValue);
                    [hero layoutIfNeeded];
                    if (playing.boolValue) HARNESS_CHECK(graph(motion).rate > 0);
                    veilCheckEdge(hero, d.integerValue, playing.boolValue);
                }
            }
            NSLog(@"[harness] PASS artist veil edges: still and playing at 0/90/320");
            exit(0);
        });
    }
    if (veil) veilRun(rootView, @"artist", veil, NO, YES, 3.5, ^UIView *(UIView *hero) { return veilPictureSurface(hero); },
                      ^(CGFloat d) { scroll.contentOffset = CGPointMake(0, d); });
    return YES;
}

// Spotify's Follow turns into Following, which the redesign's word has to follow.
- (void)toggleFollow:(UIControl *)follow {
    UILabel *word = nil;
    NSMutableArray *queue = [NSMutableArray arrayWithObject:follow];
    while (queue.count && !word) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([v isKindOfClass:UILabel.class]) word = (UILabel *)v;
        [queue addObjectsFromArray:v.subviews];
    }
    word.text = [word.text isEqualToString:@"Follow"] ? @"Following" : @"Follow";
    follow.accessibilityLabel = word.text;
    [sgh_platform.stateProvider push:[word.text isEqualToString:@"Following"] ? 1 : 4];
    NSLog(@"[harness] Spotify's Follow fired, now \"%@\"", word.text);
}

@end

// Before every %ctor, so the redesign's gate reads on.
__attribute__((constructor(101))) static void sgr_harnessDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGRHarnessDelegate.class));
    }
}
