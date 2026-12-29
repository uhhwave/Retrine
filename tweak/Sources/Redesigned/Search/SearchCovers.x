// Search's covers at the redesign's corners, continuous: a row's thumbnail at SGRRadiusThumb on recents,
// typed-into and results lists, and a card of the results page's carousels ("Jump in: ...") at SGRRadiusCover.
// An artist's circle is left alone.
// Threading: main thread only.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRModeFinish.h"

static const CGFloat kRowCover = 48;
static const double kSettleWaits[] = {0.05, 0.25, 0.6};
static char kCoverKey, kLookKey;
static Class sListClass;

static BOOL roundCover(UIView *cell, CGFloat side, CGFloat radius) {
    if (SGCurrentVisualMode()) return YES;
    UIView *cover = SGFindRemembered(cell, &kCoverKey, ^BOOL(UIView *v) {
        return v.clipsToBounds && fabs(v.bounds.size.width - side) < 0.5 && fabs(v.bounds.size.height - side) < 0.5;
    });
    if (!cover) return NO;
    if (!CGAffineTransformIsIdentity(cover.transform)) return YES;
    CALayer *layer = cover.layer;
    if (layer.cornerRadius >= side / 2 - 0.5) return YES;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    return YES;
}

static const CFTimeInterval kLookEvery = 1;
@interface SGRCoverLook : NSObject
@property (nonatomic) CGSize size;
@property (nonatomic) CFTimeInterval at;
@end
@implementation SGRCoverLook
@end

static void lookAgain(UIView *cell, SGRCoverLook *look, NSUInteger times, CGFloat side, CGFloat radius) {
    const NSUInteger count = sizeof(kSettleWaits) / sizeof(*kSettleWaits);
    if (times >= count) return;
    double wait = kSettleWaits[times] - (times ? kSettleWaits[times - 1] : 0);
    __weak UIView *weakCell = cell;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *strongCell = weakCell;
        if (!strongCell || objc_getAssociatedObject(strongCell, &kLookKey) != look) return;
        if (strongCell.window && roundCover(strongCell, side, radius)) objc_setAssociatedObject(strongCell, &kLookKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        else lookAgain(strongCell, look, times + 1, side, radius);
    });
}

%hook SGRSearchCoverCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    BOOL card = SGClassNamed(object_getClass(cell.contentView), @"RecommendationsCardElement");
    if (!card && ![cell.superview isKindOfClass:sListClass]) return;
    CGFloat side = card ? cell.bounds.size.width : kRowCover, radius = card ? SGRRadiusCover : SGRRadiusThumb;
    SGRCoverLook *look = objc_getAssociatedObject(cell, &kLookKey);
    CFTimeInterval now = CACurrentMediaTime();
    BOOL same = look && CGSizeEqualToSize(look.size, cell.bounds.size);
    if (same && now - look.at < kLookEvery) return;
    if (roundCover(cell, side, radius)) {
        if (look) objc_setAssociatedObject(cell, &kLookKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!same) {
        look = [SGRCoverLook new];
        look.size = cell.bounds.size;
        objc_setAssociatedObject(cell, &kLookKey, look, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    look.at = now;
    if (!same) lookAgain(cell, look, 0, side, radius);
}

- (void)prepareForReuse {
    %orig;
    if (objc_getAssociatedObject(self, &kLookKey)) objc_setAssociatedObject(self, &kLookKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class cell = NSClassFromString(@"_TtC12Element_List18CollectionViewCell");
    sListClass = NSClassFromString(@"_TtC18Search_FeatureImpl29TouchCancellingCollectionView");
    if (cell && sListClass) %init(SGRSearchCoverCell = cell);
    else SGLog(@"class Element_List CollectionViewCell or Search's list not found, the covers of Search keep Spotify's corners");
}
