#import "Redesigned/Kit/SGRGlass.h"
#import "Core/SGViewTree.h"

@interface FixtureCountdownUnitView : UIView @end
@implementation FixtureCountdownUnitView @end

static UIView *prereleaseChild(UIView *parent, NSString *identifier) {
    UIView *child = [[UIView alloc] initWithFrame:parent.bounds];
    child.accessibilityIdentifier = identifier;
    [parent addSubview:child];
    return child;
}

static void checkPrerelease(UIWindow *window) {
    __weak UIView *retired;
    NSTimer *lastTimer;
    @autoreleasepool {
        UIViewController *owner = [UIViewController new];
        UIView *wrapper = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
        wrapper.traitOverrides.displayScale = 3;
        owner.view = wrapper;
        [window addSubview:wrapper];
        UICollectionView *list = [[UICollectionView alloc] initWithFrame:wrapper.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
        list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [wrapper addSubview:list];
        UIView *metadata = prereleaseChild(list, @"Components.UI.MetadataRowPrerelease");
        metadata.frame = CGRectMake(0, 0, 390, 173);
        UIButton *save = [[UIButton alloc] initWithFrame:CGRectMake(16, 115, 358, 44)];
        save.accessibilityIdentifier = @"Components.UI.PrereleaseButtonPreSave";
        [metadata addSubview:save];
        UIView *plane = prereleaseChild(wrapper, nil);
        UIView *header = [[NSClassFromString(@"_TtC19LegacyUI_ECMCoreKit12HeaderLayout") alloc] initWithFrame:plane.bounds];
        [plane addSubview:header];
        UIView *clip = prereleaseChild(header, @"_clippingView");
        clip.clipsToBounds = YES;
        UIView *content = prereleaseChild(prereleaseChild(clip, @"_headerContentContainer"), @"_contentViewContainer");
        UIView *stack = prereleaseChild(content, nil);
        UIView *row = prereleaseChild(stack, @"Components.UI.PrereleaseRowImageCountdown");
        row.accessibilityLabel = @"발매까지 남은 시간은 2027년 2월 19일 오후 2:00입니다";
        row.clipsToBounds = YES;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        [row addSubview:blur];
        UIView *native = prereleaseChild(row, nil);
        native.layer.opacity = 0.75;
        UIView *thumbnail = [UIImageView new];
        UIStackView *units = [UIStackView new];
        UIStackView *layout = [[UIStackView alloc] initWithArrangedSubviews:@[thumbnail, units]];
        [native addSubview:layout];
        UILabel *seconds = nil;
        NSArray *values = @[@"63", @"5", @"8", @"50"];
        NSArray *names = @[@"일", @"시간", @"분", @"초"];
        for (NSUInteger i = 0; i < values.count; i++) {
            if (i) [units addArrangedSubview:[UIView new]];
            UIView *unit = [FixtureCountdownUnitView new];
            [units addArrangedSubview:unit];
            for (NSString *text in @[values[i], names[i]]) {
                UILabel *label = [UILabel new];
                label.text = text;
                [prereleaseChild(unit, nil) addSubview:label];
                if ([text isEqual:@"50"]) seconds = label;
            }
        }
        void (^collapse)(CGFloat) = ^(CGFloat height) {
            list.contentOffset = CGPointMake(0, -height);
            header.frame = CGRectMake(0, 0, 390, height);
            clip.frame = header.bounds;
            stack.frame = CGRectMake(16, height - 88, 358, 72);
            row.frame = stack.bounds;
            [header setNeedsLayout];
            [header layoutIfNeeded];
        };
        header.accessibilityIdentifier = @"Components.UI.VideoHeaderPlaylist";
        collapse(636.3);
        HARNESS_CHECK(row.subviews.count == 2 && blur.layer.opacity == 1 && native.layer.opacity == 0.75);
        header.accessibilityIdentifier = @"Components.UI.VideoHeaderPrerelease";
        NSTimeInterval start = NSDate.timeIntervalSinceReferenceDate;
        collapse(636.3);
        UIView *badge = row.subviews.lastObject;
        HARNESS_CHECK([badge isKindOfClass:NSClassFromString(@"SGRAlbumCountdown")]);
        NSDate *deadline = [badge valueForKey:@"releaseDate"];
        HARNESS_CHECK(deadline.timeIntervalSinceReferenceDate >= start + 5461730 &&
                      deadline.timeIntervalSinceReferenceDate <= NSDate.timeIntervalSinceReferenceDate + 5461730);
        HARNESS_CHECK(SGFirstView(badge, ^BOOL(UIView *v) { return SGRIsGlassShape(v); }));
        HARNESS_CHECK(!blur.layer.opacity && !native.layer.opacity);
        NSTimer *timer = [badge valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid);
        seconds.text = @"49";
        for (NSNumber *height in @[@636.3, @434.3, @261.3]) {
            collapse(height.doubleValue);
            HARNESS_CHECK([badge valueForKey:@"releaseDate"] == deadline && timer.valid);
            HARNESS_CHECK(CGRectContainsRect(row.bounds, badge.frame) && !CGRectIsEmpty(badge.frame));
            CGRect capsule = [badge convertRect:badge.bounds toView:wrapper];
            HARNESS_CHECK(CGRectGetMaxY(capsule) <= CGRectGetMinY([metadata convertRect:metadata.bounds toView:wrapper]));
            HARNESS_CHECK(!CGRectIntersectsRect(capsule, [save convertRect:save.bounds toView:wrapper]) && save.enabled && !save.hidden);
        }
        collapse(0);
        HARNESS_CHECK(!timer.valid);
        collapse(261.3);
        timer = [badge valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid);
        stack.hidden = YES;
        HARNESS_CHECK(!timer.valid);
        stack.hidden = NO;
        timer = [badge valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:UIApplication.sharedApplication];
        HARNESS_CHECK(!timer.valid);
        [center postNotificationName:UIApplicationDidBecomeActiveNotification object:UIApplication.sharedApplication];
        timer = [badge valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid);
        setAlbumLaunchFlag(SGRKeyAlbumCountdown, NO, YES);
        HARNESS_AWAIT(!badge.superview);
        HARNESS_CHECK(!timer.valid && row.subviews.count == 2 && blur.layer.opacity == 1 && native.layer.opacity == 0.75);
        setAlbumLaunchFlag(SGRKeyAlbumCountdown, YES, YES);
        HARNESS_AWAIT(row.subviews.count == 3);
        retired = row.subviews.lastObject;
        lastTimer = [retired valueForKey:@"timer"];
        HARNESS_CHECK(lastTimer.valid && !native.layer.opacity && !blur.layer.opacity);
        [wrapper removeFromSuperview];
        HARNESS_CHECK(!lastTimer.valid);
    }
    HARNESS_AWAIT(!retired);
    NSLog(@"[harness] PASS prerelease numeric units, stable deadline, glass, sibling controls, collapse, lifecycle, live restoration and isolation");
}
