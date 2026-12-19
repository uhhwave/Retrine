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
BOOL SGHidden(NSString *key) { return [key isEqual:SGHideArtistMore]; }
void SGObserveNativePreferences(dispatch_block_t refresh) {}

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
    UIControl *follow = [[UIControl alloc] initWithFrame:CGRectMake(16, 245, 80, 44)];
    [header addSubview:follow];
    rejectPhotoHold(parent, art, follow);
    checkPhotoHold(parent, art, gradient, scroll);
    puts("PASS Native photo hits open edit sheet; controls and scroll pan preserved");
}
