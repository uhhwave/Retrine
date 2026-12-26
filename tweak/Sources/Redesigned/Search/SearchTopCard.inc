static const CGFloat kCover = 48, kCardCover = 64, kCardInset = 12, kCardGap = 4;
static const CGFloat kTallestRow = 70;
// Spotify lists up to five suggestions above the first result.
static const NSInteger kLastRowLookedAt = 10;
static char kSuggestionsKey, kTopKey;

@interface SGRSearchResultAlbum : NSObject
+ (NSArray<NSString *> *)albumIn:(UIView *)element;
@end

static SGRRestingCover *albumOf(UICollectionViewCell *cell) {
    UIView *element = SGFirstView(cell.contentView, ^BOOL(UIView *view) { return SGClassNamed(view.class, @"11ElementView"); });
    NSArray<NSString *> *album = element ? [SGRSearchResultAlbum albumIn:element] : nil;
    if (!album) return nil;
    SGRRestingCover *cover = [SGRRestingCover new];
    cover.movesOnNextPage = YES;
    cover.link = album[0];
    cover.title = album[1];
    cover.artist = album[2];
    return cover;
}

static CGRect cardColumn(CGRect bounds) {
    CGFloat width = MIN(bounds.size.width, SGRHeaderColumn);
    bounds.origin.x += round((bounds.size.width - width) / 2);
    bounds.size.width = width;
    return bounds;
}

static BOOL isTopResult(UICollectionView *list, NSIndexPath *path, BOOL suggestion) {
    if (!path || path.section != 0 || path.item > kLastRowLookedAt) return NO;
    if (!autocomplete(list)) return [list.accessibilityIdentifier isEqual:@"search.results"] && path.item == 0;
    NSMutableIndexSet *rows = objc_getAssociatedObject(list, &kSuggestionsKey);
    if (!rows) {
        rows = [NSMutableIndexSet indexSet];
        objc_setAssociatedObject(list, &kSuggestionsKey, rows, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if ([rows containsIndex:path.item] != suggestion) {
        if (suggestion) [rows addIndex:path.item];
        else [rows removeIndex:path.item];
        NSIndexPath *next = [NSIndexPath indexPathForItem:path.item + 1 inSection:0];
        UICollectionViewCell *after = [list cellForItemAtIndexPath:next];
        if (after && !queryRow(after)) [after invalidateIntrinsicContentSize];
    }
    return !suggestion && (!path.item || [rows containsIndex:path.item - 1]);
}

static void restoreParts(SGRSearchCard *card) {
    [card.largeTitle removeFromSuperview];
    [card.subtitle removeFromSuperview];
    card.largeCover.transform = card.originalCoverTransform;
    card.column.alpha = 1;
    card.largeCover = card.column = nil;
    card.read = nil;
}

static NSString *textOf(UIView *view) {
    if (![view.accessibilityIdentifier isEqualToString:@"Encore.Label"]) return nil;
    for (UIView *sub in view.subviews)
        if ([sub isKindOfClass:UILabel.class] && ((UILabel *)sub).text.length) return ((UILabel *)sub).text;
    return nil;
}

static BOOL findParts(SGRSearchCard *card, UIView *content) {
    // roundCover clips the image too. Scale the outer clip so it cannot crop the enlarged image.
    UIView *cover = nil;
    for (UIView *v = card.cover; v && v != content; v = v.superview) {
        if (v.clipsToBounds && fabs(v.bounds.size.width - kCover) < kCircleSlack &&
            fabs(v.bounds.size.height - kCover) < kCircleSlack) cover = v;
    }
    if (cover && cover == card.largeCover && [card.column isDescendantOfView:content]) return YES;
    restoreParts(card);
    if (!cover) return NO;
    UIView *column = SGFirstView(content, ^BOOL(UIView *v) { return textOf(v) != nil; });
    while (column && ![cover isDescendantOfView:column.superview]) column = column.superview;
    if (!column) return NO;
    card.largeCover = cover;
    card.originalCoverTransform = cover.transform;
    card.column = column;
    return YES;
}

static BOOL readText(SGRSearchCard *card) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    __block BOOL explicitMark = NO;
    SGForEachView(card.column, ^(UIView *v) {
        NSString *text = textOf(v);
        BOOL mark = !text && [v.accessibilityIdentifier isEqualToString:@"Components.UI.ExplicitIcon"];
        if ((!text && !mark) || !SGShownUnder(v, card.column)) return;
        if (mark) explicitMark = YES;
        else [lines addObject:text];
    });
    if (!lines.count) return NO;
    NSString *title = lines.firstObject, *under = lines.count > 1 ? lines[1] : @"";
    NSArray *read = @[title, under, @(explicitMark)];
    if ([read isEqualToArray:card.read]) return YES;
    SGRRestingCoversMoved();
    card.read = read;
    card.largeTitle.text = title;
    NSMutableAttributedString *subtitle = [[NSMutableAttributedString alloc] initWithString:under];
    if (explicitMark) {
        NSTextAttachment *e = [NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:@"e.square.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        [subtitle insertAttributedString:[[NSAttributedString alloc] initWithString:@" "] atIndex:0];
        [subtitle insertAttributedString:[NSAttributedString attributedStringWithAttachment:e] atIndex:0];
    }
    card.subtitle.attributedText = subtitle;
    return YES;
}

static UIFont *searchFont(UIFontTextStyle style, UIFontWeight weight) {
    UIFont *font = [UIFont preferredFontForTextStyle:style];
    UITraitCollection *limit = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryExtraExtraLarge];
    CGFloat maximum = [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:limit].pointSize;
    return [UIFont systemFontOfSize:MIN(font.pointSize, maximum) weight:weight];
}

static BOOL layoutCard(UICollectionViewCell *cell, SGRSearchCard *card, CGFloat natural) {
    UIView *content = cell.contentView;
    CGSize size = cell.bounds.size;
    CGRect columnBounds = cardColumn(cell.bounds);
    CGRect held = CGRectMake(columnBounds.origin.x + kCardInset, round((size.height - natural) / 2), columnBounds.size.width - 2 * kCardInset, natural);
    if (!card.holding || !CGRectEqualToRect(content.frame, held)) {
        if (!card.holding) card.resizing = content.autoresizingMask;
        card.holding = YES;
        SGRHoldContent(cell, held);
        [content layoutIfNeeded];
    }
    if (!findParts(card, content)) return NO;
    if (!card.largeTitle) {
        card.largeTitle = [UILabel new];
        card.subtitle = [UILabel new];
        card.largeTitle.isAccessibilityElement = card.subtitle.isAccessibilityElement = NO;
    }
    if (!readText(card)) {
        restoreParts(card);
        return NO;
    }
    BOOL rtl = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat grow = (kCardCover - kCover) / 2;
    CGAffineTransform larger = CGAffineTransformConcat(CGAffineTransformMakeScale(kCardCover / kCover, kCardCover / kCover),
                                                       CGAffineTransformMakeTranslation(rtl ? -grow : grow, 0));
    if (!CGAffineTransformEqualToTransform(card.largeCover.transform, larger)) card.largeCover.transform = larger;
    if (card.column.alpha != 0) card.column.alpha = 0;
    UIFont *titleFont = searchFont(UIFontTextStyleTitle3, UIFontWeightSemibold);
    UIFont *subtitleFont = searchFont(UIFontTextStyleSubheadline, UIFontWeightRegular);
    if (![card.largeTitle.font isEqual:titleFont]) card.largeTitle.font = titleFont;
    if (![card.subtitle.font isEqual:subtitleFont]) card.subtitle.font = subtitleFont;
    card.largeTitle.textColor = SGRPrimary();
    card.subtitle.textColor = SGRSecondary();
    // Beside Spotify's own text so the labels move with the swipe to queue.
    UIView *host = card.column.superview;
    for (UILabel *label in @[card.largeTitle, card.subtitle]) if (label.superview != host) [host addSubview:label];
    CGRect column = card.column.frame, cover = SGFrameIn(card.largeCover, host);
    CGFloat left = rtl ? CGRectGetMinX(column) : CGRectGetMaxX(cover) + kCardInset;
    CGFloat right = rtl ? CGRectGetMinX(cover) - kCardInset : CGRectGetMaxX(column);
    CGFloat titleHeight = ceil(titleFont.lineHeight), subtitleHeight = card.subtitle.text.length ? ceil(subtitleFont.lineHeight) : 0;
    CGFloat top = round((host.bounds.size.height - titleHeight - subtitleHeight) / 2), wide = MAX(0, right - left);
    CGRect title = CGRectMake(left, top, wide, titleHeight), subtitle = CGRectMake(left, top + titleHeight, wide, subtitleHeight);
    if (!CGRectEqualToRect(card.largeTitle.frame, title)) card.largeTitle.frame = title;
    if (!CGRectEqualToRect(card.subtitle.frame, subtitle)) card.subtitle.frame = subtitle;
    return YES;
}

static void releaseCard(SGRSearchCard *card) {
    if (!card.holding) return;
    restoreParts(card);
    SGRReleaseContent((UICollectionViewCell *)card.superview, card.resizing);
    card.holding = NO;
}
