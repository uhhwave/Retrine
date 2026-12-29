#import "../harness-wait.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
@interface _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView : UIView @end
@implementation _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell
+ (void)load {
    // Redesign's internal Logos hooks save inherited IMPs before the shared hooks install.
    SEL callbacks[] = { @selector(didMoveToWindow), @selector(layoutSubviews) };
    for (NSUInteger i = 0; i < sizeof(callbacks) / sizeof(*callbacks); i++) {
        Method method = class_getInstanceMethod(self, callbacks[i]);
        HARNESS_CHECK(class_addMethod(self, callbacks[i], method_getImplementation(method), method_getTypeEncoding(method)));
    }
}
@end
@interface _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton : UIView @end
@implementation _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton @end
#import "Artist.m"

BOOL SGNativeUI(void) { return YES; }
static BOOL heartEnabled = YES, hideFollow, hideBadge;
static NSString *hiddenSection;
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqual:SGKeyArtistFollowHeart]) return heartEnabled;
    return [key isEqual:SGKeyArtistPhotoFade] || fallback;
}
BOOL SGHidden(NSString *key) {
    return [key isEqual:hiddenSection] || [key isEqual:SGHideArtistMore] || (hideFollow && [key isEqual:SGHideArtistFollow]) ||
           (hideBadge && [key isEqual:SGHideArtistVerified]);
}
NSInteger SGAccentRGB(void) { return 0xFF00FF; }
UIColor *SGColorRGB(NSInteger rgb) {
    HARNESS_CHECK(rgb == 0xFF00FF);
    return UIColor.magentaColor;
}
static dispatch_block_t refreshPreferences;
void SGObserveNativePreferences(dispatch_block_t refresh) { refreshPreferences = [refresh copy]; }

@interface FixtureSectionHeadingHome : UIView @end
@implementation FixtureSectionHeadingHome @end

static void checkSections(UIView *parent) {
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:parent.bounds
        collectionViewLayout:[UICollectionViewFlowLayout new]];
    [parent addSubview:list];
    UICollectionViewCell *cell = [_TtC12Element_List18CollectionViewCell new];
    [list addSubview:cell];
    UIView *heading = [FixtureSectionHeadingHome new];
    [cell.contentView addSubview:heading];
    __block NSInteger item = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *title, BOOL hidden) {
        for (NSString *label in @[title, @""]) {
            heading.accessibilityLabel = label;
            NSIndexPath *path = [NSIndexPath indexPathForItem:item++ inSection:0];
            UICollectionViewLayoutAttributes *attrs = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:path];
            attrs.size = CGSizeMake(320, 44);
            HARNESS_CHECK(([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 0) == hidden);
        }
    };
    NSDictionary *examples = @{
        SGHideArtistPopular: @[@"Popular", @"인기"],
        SGHideArtistReleases: @[@"Popular releases", @"인기 발매 음악"],
        SGHideArtistPick: @[@"Artist pick", @"아티스트 추천"],
        SGHideArtistFeaturing: @[@"FEATURING Luna", @"Luna 피처링", @"Con Luna", @"Lunaをフィーチャー"],
        SGHideArtistVideos: @[@"Music videos", @"뮤직비디오", @"Watch more from Luna", @"Luna의 동영상 더 보기",
                              @"观看 Luna 发布的更多作品", @"Больше видео: Luna"],
        SGHideArtistAbout: @[@"About", @"상세정보", @"Giới thiệu", @"O\u00a0umělci"],
        SGHideArtistPlaylists: @[@"Artist playlists", @"아티스트 플레이리스트"],
        SGHideArtistFansAlsoLike: @[@"Fans also like", @"팬들이 좋아하는 다른 음악"],
        SGHideArtistAppearsOn: @[@"Appears on", @"참여 앨범"],
        SGHideArtistDiscoveredOn: @[@"Discovered on"],
    };
    for (NSString *key in examples) {
        hiddenSection = key;
        refreshPreferences();
        for (NSString *title in examples[key]) check(title, YES);
        if ([key isEqual:SGHideArtistPopular]) {
            check(@"Popular releases", NO);
            check(@"인기 발매 음악", NO);
        } else if ([key isEqual:SGHideArtistFeaturing]) {
            check(@"Featuring ", NO);
            check(@"Luna피처링", NO);
            check(@"Luna", NO);
        } else if ([key isEqual:SGHideArtistVideos]) {
            check(@"Luna의 동영상 더 보기 목록", NO);
            check(@"观看 Luna", NO);
            check(@"Luna 피처링", NO);
        }
    }
    hiddenSection = nil;
    refreshPreferences();
    check(@"인기", NO);
    [list removeFromSuperview];
}

@interface SPTCollectionPlatformState : NSObject
@property (nonatomic) NSInteger rawValue;
@end
@implementation SPTCollectionPlatformState
+ (instancetype)saved {
    SPTCollectionPlatformState *saved = [self new];
    saved.rawValue = 1;
    return saved;
}
@end

@interface FixtureCollection : NSObject
@property (nonatomic, copy) void (^update)(id, NSError *);
@end
@implementation FixtureCollection
- (id)subscribeCollectionStateForURL:(NSURL *)url completion:(void (^)(id, NSError *))completion {
    HARNESS_CHECK([url.absoluteString isEqual:@"spotify:artist:0123456789abcdefghijkl"]);
    self.update = completion;
    return [NSObject new];
}
@end

@interface _TtC23Collection_PlatformImpl22CollectionPlatformImpl : NSObject
@property (nonatomic, strong) FixtureCollection *stateProvider;
@end
@implementation _TtC23Collection_PlatformImpl22CollectionPlatformImpl
@end

@interface FixtureOverflowStackView : UIStackView
@end
@implementation FixtureOverflowStackView
- (void)updateConstraints {
    for (UIView *action in self.arrangedSubviews) HARNESS_CHECK(!action.hidden);
    [super updateConstraints];
}
@end

static void checkFollow(UIView *header) {
    _TtC23Collection_PlatformImpl22CollectionPlatformImpl *platform = [_TtC23Collection_PlatformImpl22CollectionPlatformImpl new];
    platform.stateProvider = [FixtureCollection new];
    FixtureCollection *collection = platform.stateProvider;
    FixtureOverflowStackView *stack = [[FixtureOverflowStackView alloc] initWithFrame:CGRectMake(0, 200, 96, 44)];
    [header addSubview:stack];
    UIButton *follow = [UIButton buttonWithType:UIButtonTypeCustom];
    follow.accessibilityIdentifier = @"Curation.FollowButtonElementKit.FollowButton";
    follow.accessibilityLabel = @"아티스트 팔로우";
    [follow setTitle:@"팔로우" forState:UIControlStateNormal];
    [follow addAction:[UIAction actionWithHandler:^(UIAction *action) {
        SPTCollectionPlatformState *combined = SPTCollectionPlatformState.saved;
        combined.rawValue |= 2;
        collection.update(combined, nil);
    }] forControlEvents:UIControlEventTouchUpInside];
    heartEnabled = NO;
    [stack addArrangedSubview:follow];
    [stack layoutIfNeeded];
    HARNESS_CHECK(!follow.layer.mask && stack.subviews.count == 1 && !collection.update);
    CGRect original = follow.frame;
    heartEnabled = YES;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(collection.update && !follow.layer.mask);
    SPTCollectionPlatformState *none = [SPTCollectionPlatformState new];
    none.rawValue = 4;
    collection.update(none, nil);
    HARNESS_AWAIT(follow.layer.mask);
    [stack layoutIfNeeded];
    UIImageView *icon = (UIImageView *)stack.subviews.lastObject;
    UIImage *empty = [[UIImage systemImageNamed:@"heart"] imageWithAlignmentRectInsets:UIEdgeInsetsZero];
    UIImage *filled = [[UIImage systemImageNamed:@"heart.fill"] imageWithAlignmentRectInsets:UIEdgeInsetsZero];
    HARNESS_CHECK([icon isKindOfClass:UIImageView.class] && [icon.image isEqual:empty]);
    HARNESS_CHECK([icon.tintColor isEqual:UIColor.secondaryLabelColor]);
    if (!CGPointEqualToPoint(icon.center, follow.center))
        HARNESS_FAIL(@"heart %@ vs button %@", NSStringFromCGRect(icon.frame), NSStringFromCGRect(follow.frame));
    HARNESS_CHECK([stack hitTest:icon.center withEvent:nil] == follow);
    HARNESS_CHECK([follow.accessibilityLabel isEqual:@"아티스트 팔로우"]);
    [follow sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT([icon.image isEqual:filled]);
    HARNESS_CHECK([icon.tintColor isEqual:UIColor.magentaColor]);
    collection.update(none, nil);
    HARNESS_AWAIT([icon.image isEqual:empty]);
    HARNESS_CHECK([icon.tintColor isEqual:UIColor.secondaryLabelColor] && CGRectEqualToRect(original, follow.frame));
    heartEnabled = NO;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!follow.layer.mask && !icon.superview && [follow.currentTitle isEqual:@"팔로우"]);
    heartEnabled = hideFollow = YES;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!follow.hidden && !follow.alpha && !follow.userInteractionEnabled && stack.subviews.count == 1);
    [stack removeFromSuperview];
    hideFollow = NO;
    puts("PASS Native artist follow: stock, Korean button, collection, tap, accent, overflow layout and hide");
}

@interface FixtureEncoreImageView : UIImageView
@end
@implementation FixtureEncoreImageView
@end

void checkPhotoHold(UIView *page, UIView *area, UIView *hit, UIScrollView *scroll);
void rejectPhotoHold(UIView *page, UIView *area, UIView *control);

@interface BadgeProbe : UIView
@property NSUInteger reads;
@end
@implementation BadgeProbe
- (NSString *)accessibilityIdentifier {
    self.reads++;
    return super.accessibilityIdentifier;
}
@end

static void checkBadges(void) {
    UIView *header = [_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView new];
    UIView *wrapper = [UIView new];
    BadgeProbe *nested = [BadgeProbe new];
    [wrapper addSubview:nested];
    [header addSubview:wrapper];
    nested.reads = 0;
    for (int i = 0; i < 10; ++i) closeUpTitle(header);
    HARNESS_CHECK(nested.reads == 0);
    nested.accessibilityIdentifier = @"ImageHeaderView.VerifiedBadge.nested";
    hideBadge = YES;
    applyHeader(header);
    HARNESS_CHECK(nested.hidden);
    [wrapper removeFromSuperview];
    UIView *title = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 20)];
    title.accessibilityIdentifier = @"Encore.AdaptiveTitle";
    UIView *metadata = [[UIView alloc] initWithFrame:CGRectMake(0, 80, 100, 20)];
    metadata.accessibilityIdentifier = @"Components.Header.UI.Metadata";
    UIStackView *stack = [UIStackView new];
    [header addSubview:title];
    [header addSubview:metadata];
    [header addSubview:stack];
    for (NSNumber *y in @[@30, @50]) {
        UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(0, y.doubleValue, 100, 20)];
        badge.accessibilityIdentifier = @"ImageHeaderView.VerifiedBadge.direct";
        [header addSubview:badge];
        [stack layoutSubviews];
        HARNESS_CHECK(badge.hidden && title.transform.ty == y.doubleValue);
        [badge removeFromSuperview];
    }
    hideBadge = NO;
}

void nativeProfile(UIView *parent, UIImage *photo) {
    checkBadges();
    parent.accessibilityIdentifier = @"creator-page";
    checkSections(parent);
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:parent.bounds];
    [parent addSubview:scroll];
    UIView *header = [[_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView alloc] initWithFrame:parent.bounds];
    [scroll addSubview:header];
    UIView *clip = [[UIView alloc] initWithFrame:header.bounds];
    [header addSubview:clip];
    UIView *art = [[UIView alloc] initWithFrame:clip.bounds];
    art.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    [clip addSubview:art];
    UIView *holder = [[UIView alloc] initWithFrame:art.bounds];
    holder.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage.ImageView";
    [art addSubview:holder];
    UIImageView *source = [[FixtureEncoreImageView alloc] initWithFrame:holder.bounds];
    source.image = [UIImage systemImageNamed:@"star"];
    [holder addSubview:source];
    UIView *gradient = [[UIView alloc] initWithFrame:holder.bounds];
    [holder addSubview:gradient];
    UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(0, 300, 300, 50)];
    [header addSubview:row];
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(holder.subviews.count == 2);
    UIView *more = [UIView new];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijkl";
    [row addArrangedSubview:more];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(holder.subviews.count == 3 && holder.subviews.lastObject == gradient);
    UIView *overlay = holder.subviews[1];
    HARNESS_CHECK(!overlay.userInteractionEnabled && overlay.accessibilityElementsHidden && overlay.clipsToBounds);
    HARNESS_CHECK(artworkSourceIn(art).image == photo);
    UIImageView *backdrop = (UIImageView *)header.subviews.firstObject;
    HARNESS_AWAIT(backdrop.image);
    HARNESS_CHECK([UIImagePNGRepresentation(backdrop.image) isEqual:UIImagePNGRepresentation(blurredCGImage(photo.CGImage))]);
    UIView *conflict = [UIView new];
    conflict.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
    [row addArrangedSubview:conflict];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(!overlay.superview && artworkSourceIn(art) == source);
    [conflict removeFromSuperview];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(artworkSourceIn(art).image == photo);
    puts("PASS native late button activation, conflict removal and restoration on row-only layout");
    checkFollow(header);
    UIControl *follow = [[UIControl alloc] initWithFrame:CGRectMake(16, 245, 80, 44)];
    [header addSubview:follow];
    rejectPhotoHold(parent, art, follow);
    checkPhotoHold(parent, art, gradient, scroll);
    puts("PASS Native photo hits open edit sheet; controls and scroll pan preserved");
}
