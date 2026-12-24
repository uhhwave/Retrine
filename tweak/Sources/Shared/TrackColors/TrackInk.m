#import "TrackInk.h"
#import <objc/runtime.h>

static char playingKey, customKey, labelsKey, prefixKey;

static BOOL allowsCustomInk(UILabel *label) {
    if (!label.enabled || label.highlighted) return NO;
    for (UIView *view = label; view; view = view.superview) {
        if (view.accessibilityTraits & UIAccessibilityTraitNotEnabled) return NO;
        if ([view isKindOfClass:UIControl.class] && (!((UIControl *)view).enabled || ((UIControl *)view).highlighted)) return NO;
        if ([view isKindOfClass:UICollectionViewCell.class]) return !((UICollectionViewCell *)view).highlighted;
        if ([view isKindOfClass:UITableViewCell.class]) return !((UITableViewCell *)view).highlighted;
    }
    return YES;
}

static void installTrackDraw(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL draw = @selector(drawTextInRect:);
        Method method = class_getInstanceMethod(UILabel.class, draw);
        void (*previous)(UILabel *, SEL, CGRect) = (void *)method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^(UILabel *label, CGRect rect) {
            UIColor *custom = objc_getAssociatedObject(label, &customKey);
            UIColor *bright = custom ?: objc_getAssociatedObject(label, &playingKey);
            if (!bright || (custom && !allowsCustomInk(label))) {
                previous(label, draw, rect);
                return;
            }
            NSAttributedString *source = label.attributedText;
            if (!(source ? source.length : label.text.length)) return;
            NSUInteger prefix = [objc_getAssociatedObject(label, &prefixKey) unsignedIntegerValue];
            if (prefix && !source) source = [[NSAttributedString alloc] initWithString:label.text
                attributes:@{NSForegroundColorAttributeName:label.textColor}];
            if (prefix && prefix >= source.length) { previous(label, draw, rect); return; }
            [label.traitCollection performAsCurrentTraitCollection:^{
                UILabel *renderer = [[UILabel alloc] initWithFrame:label.bounds];
                renderer.bounds = label.bounds;
                renderer.semanticContentAttribute = label.semanticContentAttribute;
                if (renderer.effectiveUserInterfaceLayoutDirection != label.effectiveUserInterfaceLayoutDirection)
                    renderer.semanticContentAttribute = label.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
                        ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
                renderer.font = label.font;
                renderer.textAlignment = label.textAlignment;
                renderer.lineBreakMode = label.lineBreakMode;
                renderer.lineBreakStrategy = label.lineBreakStrategy;
                renderer.numberOfLines = label.numberOfLines;
                renderer.adjustsFontSizeToFitWidth = label.adjustsFontSizeToFitWidth;
                renderer.minimumScaleFactor = label.minimumScaleFactor;
                renderer.baselineAdjustment = label.baselineAdjustment;
                renderer.allowsDefaultTighteningForTruncation = label.allowsDefaultTighteningForTruncation;
                renderer.shadowColor = [label.shadowColor resolvedColorWithTraitCollection:label.traitCollection];
                renderer.shadowOffset = label.shadowOffset;
                renderer.enabled = label.enabled;
                renderer.highlightedTextColor = bright;
                renderer.highlighted = label.highlighted;
                if (source) {
                    NSMutableAttributedString *text = [source mutableCopy];
                    NSRange inkRange = NSMakeRange(prefix, text.length - prefix);
                    if (custom) {
                        [source enumerateAttributesInRange:inkRange options:0 usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
                            if (attributes[NSAttachmentAttributeName]) return;
                            [text addAttribute:NSForegroundColorAttributeName value:custom range:range];
                        }];
                    } else [text addAttribute:NSForegroundColorAttributeName value:bright range:inkRange];
                    renderer.attributedText = text;
                } else {
                    renderer.text = label.text;
                    renderer.textColor = bright;
                }
                [renderer drawTextInRect:rect];
            }];
        }));
    });
}

static void setInk(UILabel *label, const void *key, UIColor *color) {
    if (!label) return;
    UIColor *old = objc_getAssociatedObject(label, key);
    if (old == color || [old isEqual:color]) return;
    if (color) installTrackDraw();
    objc_setAssociatedObject(label, key, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [label setNeedsDisplay];
}

void SGSetPlayingInk(UILabel *title, UIColor *color) {
    setInk(title, &playingKey, color);
}

void SGSetStreamArtistInk(UILabel *line, UILabel *artist, NSUInteger prefixLength) {
    UIColor *custom = objc_getAssociatedObject(artist, &customKey);
    if (custom && !allowsCustomInk(artist)) custom = nil;
    NSUInteger prefix = custom ? prefixLength : 0;
    if ([objc_getAssociatedObject(line, &prefixKey) unsignedIntegerValue] != prefix) {
        objc_setAssociatedObject(line, &prefixKey, prefix ? @(prefix) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [line setNeedsDisplay];
    }
    setInk(line, &customKey, custom);
}

@interface SGTrackLabels : NSObject
@property (nonatomic, weak) UILabel *title, *artist;
- (void)clear;
@end

@implementation SGTrackLabels
- (void)clear {
    setInk(_title, &customKey, nil);
    setInk(_artist, &customKey, nil);
    _title = nil;
    _artist = nil;
}
- (void)dealloc { [self clear]; }
@end

void SGClearTrackInk(UIView *cell) {
    SGTrackLabels *labels = objc_getAssociatedObject(cell, &labelsKey);
    if (!labels) return;
    [labels clear];
    objc_setAssociatedObject(cell, &labelsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGSetTrackInk(UIView *cell, UILabel *title, UIColor *titleInk, UILabel *artist, UIColor *artistInk) {
    if (!(title && titleInk) && !(artist && artistInk)) { SGClearTrackInk(cell); return; }
    SGTrackLabels *labels = objc_getAssociatedObject(cell, &labelsKey);
    if (!labels) {
        labels = [SGTrackLabels new];
        objc_setAssociatedObject(cell, &labelsKey, labels, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (labels.title != title) setInk(labels.title, &customKey, nil);
    if (labels.artist != artist) setInk(labels.artist, &customKey, nil);
    labels.title = title;
    labels.artist = artist;
    setInk(title, &customKey, titleInk);
    setInk(artist, &customKey, artistInk);
}
