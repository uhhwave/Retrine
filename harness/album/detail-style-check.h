#import "Core/SGPrefs.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRTokens.h"

static void checkEditorial(UILabel *preview) {
    NSAttributedString *text = preview.attributedText;
    HARNESS_CHECK(text.length > 0);
    NSParagraphStyle *style = [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    HARNESS_CHECK(style.lineSpacing > 0 && style.paragraphSpacing > style.lineSpacing);
    HARNESS_CHECK([text attribute:NSShadowAttributeName atIndex:0 effectiveRange:NULL]);
    HARNESS_CHECK([[text attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:SGRSecondary()]);
    HARNESS_CHECK([[text attribute:NSForegroundColorAttributeName atIndex:text.length - 1 effectiveRange:NULL] isEqual:SGRPrimary()]);
}

static void setMaterial(BOOL flat) {
    SGSetEnabled(SGRKeyFlatHeaderButtons, flat);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHeaderButtonsDidChangeNotification object:nil];
}

static void checkActions(SGRHeaderInfo *info) {
    UIButton *play = [UIButton new], *shuffle = [UIButton new], *add = [UIButton new];
    play.accessibilityLabel = @"Play";
    [info showShuffle:shuffle play:play trailing:add trailingFallback:nil playColor:UIColor.blackColor];
    [info layoutIfNeeded];
    NSMutableArray<UIView *> *sides = [NSMutableArray array];
    UIView *center = nil;
    for (UIView *v in info.subviews) {
        if ([v isKindOfClass:SGRPlayCapsule.class]) center = v;
        if ([v isKindOfClass:SGRMirrorButton.class]) [sides addObject:v];
    }
    HARNESS_CHECK(center.bounds.size.height == 48 && sides.count == 2);
    HARNESS_CHECK(CGRectGetMinX(center.frame) - CGRectGetMaxX(sides.firstObject.frame) == 16);
    HARNESS_CHECK(CGRectGetMinX(sides.lastObject.frame) - CGRectGetMaxX(center.frame) == 16);
    for (NSNumber *flat in @[@NO, @YES, @NO]) {
        setMaterial(flat.boolValue);
        for (UIView *side in sides) {
            [side layoutIfNeeded];
            HARNESS_CHECK(CGSizeEqualToSize(side.bounds.size, CGSizeMake(48,48)));
            UIView *back = side.subviews.firstObject;
            HARNESS_CHECK(CGRectEqualToRect(back.frame, side.bounds));
            if (flat.boolValue) HARNESS_CHECK([back.backgroundColor isEqual:SGRFlatControlFill()]);
        }
    }
}
