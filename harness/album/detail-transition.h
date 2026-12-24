#import "Core/SGPrefs.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "dissolve-profile.h"
#import "hero-edges.h"
#import "../harness-fail.h"

static void checkDetailTransition(UIView *page, SGRHeaderInfo *info, UILabel *artistTitle, void (^scroll)(CGFloat)) {
    scroll(0);
    [info layoutIfNeeded];
    UILabel *name = [info valueForKey:@"title"];
    UILabel *compact = info.compactTitle;
    HARNESS_CHECK(compact.superview == page && [compact.text isEqual:name.text] && !compact.userInteractionEnabled);
    HARNESS_CHECK(!compact.isAccessibilityElement && compact.accessibilityElementsHidden);
    CGFloat line = [compact convertPoint:CGPointMake(0, CGRectGetMaxY(compact.bounds)) toView:nil].y;
    CGFloat distance = [name convertPoint:CGPointZero toView:nil].y - line;
    HARNESS_CHECK(distance > 44 && name.alpha == 1 && info.window);
    HARNESS_CHECK(compact.alpha == 0);
    CGFloat forward[25];
    for (int i = 0; i <= 24; i++) {
        scroll(distance - 46 + 2 * i);
        forward[i] = compact.alpha;
        HARNESS_CHECK(fabs(compact.alpha + info.alpha * name.alpha - 1) < 0.001);
        if (artistTitle) HARNESS_CHECK(artistTitle.alpha == 0 && artistTitle.accessibilityElementsHidden);
        if (i) HARNESS_CHECK(forward[i] >= forward[i-1] && forward[i] - forward[i-1] < 0.1);
    }
    if (fabs(forward[12] - 0.5) >= 0.01 || compact.alpha != 1 || name.alpha != 0)
        HARNESS_FAIL(@"handoff distance %.3f: mid %.4f end %.4f/%.4f title top %.4f bar %.4f", distance,
                     forward[12], compact.alpha, name.alpha, [name convertPoint:CGPointZero toView:nil].y, line);
    CGRect frame = [compact convertRect:compact.bounds toView:page];
    for (UIView *button in page.subviews) {
        if (button.hidden || !([button isKindOfClass:SGRMirrorButton.class] || [button.accessibilityLabel isEqual:@"Share"])) continue;
        HARNESS_CHECK(CGRectGetMaxX(frame) <= CGRectGetMinX(button.frame) || CGRectGetMinX(frame) >= CGRectGetMaxX(button.frame));
    }
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSNumber *old = [prefs objectForKey:SGRKeyPageTitleWhenScrolled];
    HARNESS_CHECK(compact.isAccessibilityElement && !compact.accessibilityElementsHidden);
    scroll(distance - 22);
    [prefs setBool:NO forKey:SGRKeyPageTitleWhenScrolled];
    SGPrefsChanged();
    SGRRefreshPinnedTitles();
    HARNESS_CHECK(compact.alpha == 0 && name.alpha == 1 && !info.layer.mask);
    scroll(distance - 7);
    HARNESS_CHECK(info.layer.mask && name.alpha == 1 && compact.alpha == 0);
    scroll(distance + 20);
    HARNESS_CHECK(info.layer.mask && compact.alpha == 0 && name.alpha == 1);
    scroll(distance - 22);
    if (old) [prefs setObject:old forKey:SGRKeyPageTitleWhenScrolled];
    else [prefs removeObjectForKey:SGRKeyPageTitleWhenScrolled];
    SGPrefsChanged();
    SGRRefreshPinnedTitles();
    HARNESS_CHECK(fabs(compact.alpha - 0.5) < 0.01 && fabs(name.alpha - 0.5) < 0.01);
    for (int i = 24; i >= 0; i--) {
        scroll(distance - 46 + 2 * i);
        HARNESS_CHECK(fabs(compact.alpha - forward[i]) < 0.001);
    }
    scroll(-60);
    scroll(0);
    HARNESS_CHECK(!info.layer.mask && name.alpha == 1 && compact.alpha == 0);
    NSLog(@"[harness] PASS detail handoff, pinned clearance, title off, reverse and pull");
}

static void checkPhotoDissolve(UIView *hero) {
    UIImageView *picture = [hero valueForKey:@"picture"];
    UIImage *image = picture.image;
    UIColor *background = picture.backgroundColor;
    CGRect rest = hero.frame;
    picture.image = nil;
    for (UIColor *color in @[UIColor.whiteColor, UIColor.blackColor, UIColor.magentaColor]) {
        picture.backgroundColor = color;
        NSData *original = nil;
        for (NSNumber *pull in @[@0, @57.5, @0]) {
            CGFloat height = rest.size.height + pull.doubleValue;
            hero.frame = CGRectMake(rest.origin.x, rest.origin.y - pull.doubleValue, rest.size.width, height);
            [hero layoutIfNeeded];
            const CGFloat scale = 2;
            size_t rows = lround(height * scale);
            HARNESS_CHECK(rows > 360);
            NSMutableData *pixels = [NSMutableData dataWithLength:rows * 4];
            CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef c = CGBitmapContextCreate(pixels.mutableBytes, 1, rows, 8, 4, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            CGColorSpaceRelease(rgb);
            CGContextTranslateCTM(c, 0, rows);
            CGContextScaleCTM(c, scale, -scale);
            CGContextTranslateCTM(c, -CGRectGetMidX(hero.bounds), 0);
            [hero.layer renderInContext:c];
            CGContextRelease(c);
            const uint8_t *bytes = pixels.bytes;
            NSMutableData *levels = [NSMutableData dataWithLength:rows * sizeof(double)];
            double *alpha = levels.mutableBytes;
            for (size_t i = 0; i < rows; i++) alpha[i] = bytes[4*i + 3];
            DissolveProfile profile;
            NSString *defect = dissolveDefect(alpha, rows, scale, &profile);
            if (defect) HARNESS_FAIL(@"%@ pull %@: %@", hero.class, pull, defect);
            HARNESS_CHECK(alpha[0] == 255 && alpha[rows-1] < 2);
            NSData *shown = edgeRows(hero, [hero valueForKey:@"fieldColor"], scale);
            // A pull here moves the hero above the window, and a scrim that stays behind the status bar down it.
            CGFloat top = CGRectGetMinY([[hero valueForKey:@"scrim"] frame]);
            for (NSNumber *row in @[@((size_t)((top + 40) * scale)), @(rows - 56 * scale)])
                HARNESS_CHECK(edgeWhiteContrast((const double *)shown.bytes + row.unsignedIntegerValue * 3) >= 3);
            if (original && !pull.doubleValue) HARNESS_CHECK([pixels isEqual:original]);
            if (!original) original = pixels;
        }
    }
    picture.image = image;
    picture.backgroundColor = background;
    NSLog(@"[harness] PASS %@ dissolve, pull, title and status contrast", hero.class);
}
