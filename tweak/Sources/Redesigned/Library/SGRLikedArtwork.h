#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#define SGRKeyLikedStyle @"spotifyglass.redesign.library.likedStyle"
#define SGRLikedStyleChanged @"SGRLikedStyleChanged"

typedef NS_ENUM(NSInteger, SGRLikedCoverStyle) {
    SGRLikedDefault, SGRLikedLightBlue, SGRLikedCobalt, SGRLikedNavy,
    SGRLikedSunset, SGRLikedOcean, SGRLikedForest, SGRLikedBerry, SGRLikedGraphite, SGRLikedAccent
};

static inline NSInteger SGRLikedStyle(void) {
    NSInteger style = [NSUserDefaults.standardUserDefaults integerForKey:SGRKeyLikedStyle];
    return style >= 0 && style <= SGRLikedAccent ? style : SGRLikedDefault;
}

static inline void SGRChooseLikedStyle(NSInteger index) {
    NSInteger before = SGRLikedStyle();
    if (index == before) return;
    [NSUserDefaults.standardUserDefaults setInteger:index forKey:SGRKeyLikedStyle];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLikedStyleChanged object:@(before)];
}

static const CGFloat SGRLikedStops[][12] = {
    {0.16, 0.67, 1.00, 1,  0.25, 0.35, 0.94, 1,  0.58, 0.20, 0.83, 1},
    {0.46, 0.90, 1.00, 1,  0.04, 0.42, 0.71, 1,  0.04, 0.24, 0.52, 1},
    {0.22, 0.64, 1.00, 1,  0.06, 0.22, 0.83, 1,  0.11, 0.05, 0.53, 1},
    {0.19, 0.45, 0.71, 1,  0.04, 0.15, 0.35, 1,  0.01, 0.04, 0.15, 1},
};

UIImage *SGRLikedGradient(NSInteger style);
NSArray<UIColor *> *SGRLikedGradientColors(NSInteger style);

static inline UIImage *SGRLikedArtworkForStyle(NSInteger style) {
    static UIImage *images[SGRLikedSunset];
    if (style >= SGRLikedSunset) return SGRLikedGradient(style);
    if (!images[style]) {
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 4;
        format.opaque = YES;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(100, 100) format:format];
        images[style] = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGGradientRef gradient = CGGradientCreateWithColorComponents(space, SGRLikedStops[style], NULL, 3);
            CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(100, 100), 0);
            CGGradientRelease(gradient);
            if (style) {
                CGContextRef ctx = context.CGContext;
                const CGFloat depth[] = {0.02,0.07,0.22,0.38, 0.02,0.07,0.22,0.14, 0.36,0.93,1,0.30};
                gradient = CGGradientCreateWithColorComponents(space, depth, NULL, 3);
                CGContextDrawLinearGradient(ctx, gradient, CGPointMake(50, 34), CGPointMake(50, 100), kCGGradientDrawsBeforeStartLocation);
                CGGradientRelease(gradient);
                CGContextSaveGState(ctx);
                CGContextAddEllipseInRect(ctx, CGRectMake(-55, -53, 190, 88));
                CGContextClip(ctx);
                const CGFloat sheen[] = {1,1,1,0.65, 0.78,0.95,1,0.08};
                gradient = CGGradientCreateWithColorComponents(space, sheen, NULL, 2);
                CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(0, 35), 0);
                CGGradientRelease(gradient);
                CGContextRestoreGState(ctx);
                CGContextSetShadowWithColor(ctx, CGSizeMake(0, 2), 5, [UIColor colorWithWhite:0 alpha:0.45].CGColor);
            }
            CGColorSpaceRelease(space);

            UIBezierPath *heart = [UIBezierPath bezierPath];
            [heart moveToPoint:CGPointMake(50, 75)];
            [heart addCurveToPoint:CGPointMake(22, 42) controlPoint1:CGPointMake(46, 73) controlPoint2:CGPointMake(22, 57)];
            [heart addCurveToPoint:CGPointMake(50, 34) controlPoint1:CGPointMake(22, 25) controlPoint2:CGPointMake(41, 21)];
            [heart addCurveToPoint:CGPointMake(78, 42) controlPoint1:CGPointMake(59, 21) controlPoint2:CGPointMake(78, 25)];
            [heart addCurveToPoint:CGPointMake(50, 75) controlPoint1:CGPointMake(78, 57) controlPoint2:CGPointMake(54, 73)];
            [UIColor.whiteColor setFill];
            [heart fill];
        }];
    }
    return images[style];
}

static inline UIImage *SGRLikedArtwork(void) {
    return SGRLikedArtworkForStyle(SGRLikedStyle());
}

static inline void SGRPaintLikedTarget(id target) {
    NSInteger style = SGRLikedStyle();
    if ([target isKindOfClass:CAGradientLayer.class]) {
        CAGradientLayer *wash = target;
        static char originalKey;
        NSArray *original = objc_getAssociatedObject(wash, &originalKey);
        if (!original) {
            original = wash.colors;
            objc_setAssociatedObject(wash, &originalKey, original, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!style) {
            wash.colors = original;
            return;
        }
        if (style >= SGRLikedSunset) {
            NSArray<UIColor *> *colors = SGRLikedGradientColors(style);
            wash.colors = @[(id)colors.firstObject.CGColor, (id)colors.lastObject.CGColor, (id)UIColor.blackColor.CGColor];
            return;
        }
        const CGFloat *c = SGRLikedStops[style];
        wash.colors = @[(id)[UIColor colorWithRed:c[0]*0.55 green:c[1]*0.55 blue:c[2]*0.55 alpha:1].CGColor,
                        (id)[UIColor colorWithRed:c[4]*0.45 green:c[5]*0.45 blue:c[6]*0.45 alpha:1].CGColor,
                        (id)UIColor.blackColor.CGColor];
        return;
    }
    UIImageView *view = [target isKindOfClass:UIImageView.class] ? target : nil;
    CALayer *badge = view ? view.layer : target;
    if (view) view.image = SGRLikedArtwork();
    else badge.contents = (__bridge id)SGRLikedArtwork().CGImage;
    badge.borderWidth = style ? 1 : 0;
    badge.borderColor = style ? [UIColor colorWithWhite:1 alpha:0.54].CGColor : NULL;
}

static inline void SGRFollowLikedStyle(id target) {
    static NSHashTable *targets;
    if (!targets) {
        targets = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:SGRLikedStyleChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            for (id item in targets.allObjects) SGRPaintLikedTarget(item);
            [CATransaction commit];
        }];
    }
    if ([targets containsObject:target]) return;
    [targets addObject:target];
    SGRPaintLikedTarget(target);
}

UIView *SGRPlaylistPageOf(UIView *view);

static inline CALayer *SGRPlaceLikedArtwork(UIView *owner, UIView *slot, CGRect frame, CGFloat radius) {
    static char key;
    CALayer *badge = objc_getAssociatedObject(owner, &key);
    Class backdrop = NSClassFromString(@"SGRLikedBackdrop");
    for (UIView *child in SGRPlaylistPageOf(owner).subviews) {
        if (![child isKindOfClass:backdrop]) continue;
        SGRFollowLikedStyle(child.layer);
        break;
    }
    if (!slot || CGRectIsEmpty(frame)) {
        [badge removeFromSuperlayer];
        return nil;
    }
    if (!badge) {
        badge = [CALayer layer];
        SGRFollowLikedStyle(badge);
        badge.cornerCurve = kCACornerCurveContinuous;
        badge.masksToBounds = YES;
        objc_setAssociatedObject(owner, &key, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (badge.superlayer != slot.layer) [slot.layer addSublayer:badge];
    badge.frame = frame;
    badge.cornerRadius = radius;
    [CATransaction commit];
    return badge;
}
