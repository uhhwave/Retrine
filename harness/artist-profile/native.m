#import "../harness-wait.h"
#import <UIKit/UIKit.h>
@interface _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView : UIView @end
@implementation _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton : UIView @end
@implementation _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton @end
#import "Artist.m"

BOOL SGNativeUI(void) { return YES; }
static BOOL heartEnabled = YES, hideFollow;
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqual:SGKeyArtistFollowHeart]) return heartEnabled;
    return [key isEqual:SGKeyArtistPhotoFade] || fallback;
}
BOOL SGHidden(NSString *key) { return [key isEqual:SGHideArtistMore] || (hideFollow && [key isEqual:SGHideArtistFollow]); }
NSInteger SGAccentRGB(void) { return 0xFF00FF; }
UIColor *SGColorRGB(NSInteger rgb) {
    HARNESS_CHECK(rgb == 0xFF00FF);
    return UIColor.magentaColor;
}
void SGObserveNativePreferences(dispatch_block_t refresh) {}

@interface SPTCollectionPlatformState : NSObject
@end
@implementation SPTCollectionPlatformState
+ (instancetype)saved {
    static id saved;
    if (!saved) saved = [self new];
    return saved;
}
- (BOOL)contains:(id)value { return self == value; }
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
        collection.update(SPTCollectionPlatformState.saved, nil);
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
    collection.update([SPTCollectionPlatformState new], nil);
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
    collection.update([SPTCollectionPlatformState new], nil);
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

void nativeProfile(UIView *parent, UIImage *photo) {
    parent.accessibilityIdentifier = @"creator-page";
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
