#import "StreamLabel.h"
#import "Shared/TrackColors/TrackInk.h"
#import "SongRow.h"
#import "Core/SGViewTree.h"
#import <objc/runtime.h>

@interface SGStreamLabel : UILabel
@property (nonatomic, weak) UILabel *source;
@property (nonatomic) CGFloat opacity;
@end
@implementation SGStreamLabel @end

static BOOL isText(UIView *view, UIView *row) {
    if (![view isKindOfClass:UILabel.class] || [view isKindOfClass:SGStreamLabel.class]) return NO;
    for (UIView *v = view; v && v != row; v = v.superview) {
        NSString *identifier = v.accessibilityIdentifier;
        if (v.hidden || [v isKindOfClass:UIButton.class] || [identifier isEqual:@"Components.UI.ExplicitIcon"] ||
            [identifier isEqual:@"Components.UI.19andOverIcon"] || [identifier isEqual:@"Components.UI.PlayIndicator"] ||
            [identifier hasPrefix:@"Components.UI.ContextMenuButton"] ||
            [identifier isEqual:@"Components.TrackRowSearch.SaveButton"]) return NO;
    }
    return YES;
}

static UILabel *searchCredit(UIView *content, UILabel *replaced) {
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(content, ^(UIView *v) {
        if (!isText(v, content) || !((UILabel *)v).text.length || CGRectIsEmpty(v.bounds)) return;
        // Only the credit we replaced may be transparent, never its enclosing column.
        for (UIView *part = v; part && part != content; part = part.superview)
            if (!part.alpha && part != replaced) return;
        [labels addObject:(id)v];
    });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat y = CGRectGetMidY(SGFrameIn(a, content)), other = CGRectGetMidY(SGFrameIn(b, content));
        return y < other ? NSOrderedAscending : y > other ? NSOrderedDescending : NSOrderedSame;
    }];
    UILabel *first = labels.firstObject, *second = nil;
    for (UILabel *label in labels) {
        if (CGRectGetMidY(SGFrameIn(label, content)) <= CGRectGetMaxY(SGFrameIn(second ?: first, content))) continue;
        // An eyebrow can share the title's font. Only advance past it if a third line exists.
        if (second) return first.font.pointSize > second.font.pointSize ? second : label;
        second = label;
    }
    return second;
}

UILabel *SGSongTitleLabel(UIView *row) {
    static char key;
    return (id)SGFindRemembered(row, &key, ^BOOL(UIView *view) {
        if (!isText(view, row)) return NO;
        for (UIView *v = view; v && v != row; v = v.superview) {
            NSString *identifier = v.accessibilityIdentifier;
            if ([identifier isEqual:@"Track.Row.Content.Title"] || [identifier isEqual:@"TrackRowElement.Title"] ||
                [identifier isEqual:@"EncoreConsumerMobile.View.Granular.Title"] ||
                SGClassIs(v.class, @"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView")) return YES;
        }
        return NO;
    });
}

UILabel *SGSongArtistLabel(UIView *row) {
    UIView *subtitle = [SGSongRow subtitleIn:row];
    static char key;
    return (id)SGFindRemembered(subtitle ?: row, &key, ^BOOL(UIView *view) {
        if (!isText(view, row)) return NO;
        if (subtitle) return YES;
        for (UIView *v = view; v && v != row; v = v.superview) {
            NSString *identifier = v.accessibilityIdentifier;
            if ([identifier isEqual:@"RetrievalRowElementUI.Subtitle.Label"] ||
                [identifier isEqual:@"EncoreConsumerMobile.View.Granular.Subtitle"] ||
                [identifier isEqual:@"Track.Row.Content.Subtitle"] || [identifier isEqual:@"TrackRowElement.Subtitle"]) return YES;
        }
        return NO;
    });
}

// TrackRowElement.Trailing starts at the end of the text and includes a flexible spacer before its actions.
static BOOL reservesCreditSpace(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier isEqual:@"TrackRowElement.Trailing"]) return NO;
    if ([view isKindOfClass:UIControl.class] || SGClassEndsWith(view.class, @"SPTEncoreIconView") ||
        [identifier isEqual:@"Encore.IconView"] || [identifier hasPrefix:@"Components.UI.ContextMenuButton"] ||
        [identifier isEqual:@"Components.TrackRowSearch.SaveButton"] || [identifier isEqual:@"Components.UI.AddToButton"] ||
        [identifier isEqual:@"TrackRowElement.Trailing.PrimaryAction"] ||
        [identifier isEqual:@"TrackRowElement.Trailing.SecondaryAction"] ||
        [identifier isEqual:@"TrackRowElement.Trailing.TertiaryAction"]) return YES;
    if (![view isKindOfClass:UIImageView.class]) return NO;
    UIImageView *image = (id)view;
    return image.image || (image.highlighted && image.highlightedImage) || image.layer.contents;
}

static CGRect creditFrame(UILabel *source, UIView *row, BOOL rtl) {
    CGRect box = SGFrameIn(source, row);
    const CGFloat gap = 6;
    __block CGFloat edge = rtl ? gap : CGRectGetWidth(row.bounds) - gap;
    SGForEachView(row, ^(UIView *v) {
        if (CGRectIsEmpty(v.bounds) || !reservesCreditSpace(v) || [source isDescendantOfView:v]) return;
        for (UIView *p = v; p && p != row; p = p.superview)
            if (p.hidden || !p.alpha) return;
        CGRect part = SGFrameIn(v, row);
        if (CGRectGetMaxY(part) <= CGRectGetMinY(box) || CGRectGetMinY(part) >= CGRectGetMaxY(box)) return;
        if (rtl && CGRectGetMaxX(part) < CGRectGetMaxX(box)) edge = MAX(edge, CGRectGetMaxX(part) + gap);
        if (!rtl && CGRectGetMinX(part) > CGRectGetMinX(box)) edge = MIN(edge, CGRectGetMinX(part) - gap);
    });
    if (rtl) {
        box.size.width = CGRectGetMaxX(box) - edge;
        box.origin.x = edge;
    } else box.size.width = edge - CGRectGetMinX(box);
    return box;
}

void SGShowStreams(UIView *row, NSString *number) {
    static char labelKey;
    SGStreamLabel *label = objc_getAssociatedObject(row, &labelKey);
    BOOL search = [row.accessibilityIdentifier isEqual:SGSearchTrackRowIdentifier];
    UIView *host = search ? [SGSongRow searchContent:row] ?: row : row;
    UILabel *source = !number ? nil : search ? searchCredit(host, label.source) : SGSongArtistLabel(row);
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect frame = CGRectZero;
    NSString *prefix = nil;
    if (source && !CGRectIsEmpty(source.bounds)) {
        frame = creditFrame(source, host, rtl);
        prefix = [NSString stringWithFormat:@"▶︎ %@%@", number, source.text.length ? @" · " : @""];
        NSString *minimum = source.text.length ? [prefix stringByAppendingString:@"…"] : prefix;
        if ([minimum sizeWithAttributes:@{NSFontAttributeName:source.font}].width > frame.size.width)
            source = nil;
    } else source = nil;
    if (label && (!source || label.source != source)) {
        SGSetStreamArtistInk(label, nil, 0);
        if (label.source.alpha == 0) label.source.alpha = label.opacity;
        [label removeFromSuperview];
        objc_setAssociatedObject(row, &labelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        label = nil;
    }
    if (!source) return;
    if (!label) {
        if (!source.alpha) return;
        label = [SGStreamLabel new];
        label.source = source;
        label.opacity = source.alpha;
        label.userInteractionEnabled = NO;
        objc_setAssociatedObject(row, &labelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (label.superview != host) [host addSubview:label];
    if (source.alpha) source.alpha = 0;
    label.alpha = label.opacity;
    if (![label.font isEqual:source.font]) label.font = source.font;
    if (![label.textColor isEqual:source.textColor]) label.textColor = source.textColor;
    NSAttributedString *credit = search ? source.attributedText : nil;
    if (credit) {
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:prefix
            attributes:@{NSFontAttributeName:source.font, NSForegroundColorAttributeName:source.textColor}];
        [text appendAttributedString:credit];
        if (![label.attributedText isEqualToAttributedString:text]) label.attributedText = text;
    } else {
        NSString *text = [prefix stringByAppendingString:source.text ?: @""];
        if (![label.text isEqual:text] || (search && label.attributedText)) label.text = text;
    }
    label.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    if (label.lineBreakMode != NSLineBreakByTruncatingTail) label.lineBreakMode = NSLineBreakByTruncatingTail;
    if (!search) SGSetStreamArtistInk(label, source, prefix.length);
    if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;
}
