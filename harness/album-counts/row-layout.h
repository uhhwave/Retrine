// UIKit fixture in the Catalyst album menu harness, with its live Spotify count page.
@interface AlbumTextBox : UIView
@property (nonatomic, copy) void (^afterLayout)(UIView *);
@end
@implementation AlbumTextBox
- (void)layoutSubviews {
    [super layoutSubviews];
    self.subviews.firstObject.frame = self.bounds;
    if (self.afterLayout) self.afterLayout(self);
}
@end

BOOL SGRObserveLayout(UIView *view, void (^laidOut)(UIView *)) {
    if (![view isKindOfClass:AlbumTextBox.class]) return NO;
    ((AlbumTextBox *)view).afterLayout = laidOut;
    return YES;
}

static void checkRowLayout(UIView *page, BOOL rtl) {
    BOOL numbered = SGFlag(SGRKeyAlbumTrackNumbers, NO);
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 390, 56)];
    cell.traitOverrides.displayScale = 2;
    cell.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [page addSubview:cell];
    UIView *content = [[UIView alloc] initWithFrame:cell.bounds];
    content.accessibilityIdentifier = kTrackID;
    [cell.contentView addSubview:content];
    UIView *row = [[UIView alloc] initWithFrame:content.bounds];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI";
    row.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    [content addSubview:row];
    UILabel *title = [UILabel new], *artist = [UILabel new];
    for (UILabel *label in @[title, artist]) {
        AlbumTextBox *box = [[AlbumTextBox alloc] initWithFrame:CGRectMake(rtl ? 116 : 16, label == title ? 8 : 28, 258, 19)];
        box.accessibilityIdentifier = label == title ? @"EncoreConsumerMobile.View.Granular.Title" : @"EncoreConsumerMobile.View.Granular.Subtitle";
        label.font = [UIFont systemFontOfSize:label == title ? 16 : 13];
        label.text = label == title ? @"Blinding Lights (Extended Version)" : @"The Weeknd featuring a long list of artists";
        label.lineBreakMode = NSLineBreakByClipping;
        label.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
        label.frame = box.bounds;
        [box addSubview:label];
        [row addSubview:box];
    }
    UIView *stack = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 8 : 286, 4, 96, 48)];
    stack.accessibilityIdentifier = @"Encore.StackView";
    [row addSubview:stack];
    UIControl *more = [[UIControl alloc] initWithFrame:CGRectMake(rtl ? 0 : 48, 0, 48, 48)];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000001";
    [stack addSubview:more];
    UIControl *saved = [[UIControl alloc] initWithFrame:CGRectMake(rtl ? 48 : 0, 0, 48, 48)];
    saved.accessibilityIdentifier = @"Components.UI.AddToButton";
    [stack addSubview:saved];
    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 362 : 16, 30, 12, 12)];
    if (numbered) {
        badge.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
        [row addSubview:badge];
    }
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    UILabel *count = nil, *number = nil;
    UIImageView *picture = nil;
    for (UIView *v in row.subviews) {
        if (showsSpotifyCount(v)) count = (id)v;
        if ([v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:@"1"]) number = (id)v;
        if ([v isKindOfClass:UIImageView.class]) picture = (id)v;
    }
    expect(count && count.bounds.size.width >= count.intrinsicContentSize.width && !CGRectIntersectsRect(stack.frame, count.frame),
           @"long localized count fits before saved and menu controls");
    if (numbered) expect(number && picture.image && !CGRectIntersectsRect(picture.frame, count.frame), @"number and explicit badge fit beside count");
    for (UILabel *label in @[title, artist]) {
        UIView *owner = label.superview;
        expect(label.bounds.size.width < owner.bounds.size.width, @"initial layout narrows text");
        [owner setNeedsLayout];
        [owner layoutIfNeeded];
        CGRect text = [label convertRect:label.bounds toView:row];
        expect(rtl ? CGRectGetMinX(text) > CGRectGetMaxX(count.frame) : CGRectGetMaxX(text) < CGRectGetMinX(count.frame),
               [NSString stringWithFormat:@"independent child pass keeps %@ %@ clear of count %@ (rtl=%d)",
                label.text, NSStringFromCGRect(text), NSStringFromCGRect(count.frame), rtl]);
        expect(text.size.width > 0 && text.size.width < label.intrinsicContentSize.width && label.lineBreakMode == NSLineBreakByTruncatingTail,
               @"text truncates at tail");
        if (numbered && label == title) expect(!CGRectIntersectsRect(text, number.frame) && !CGRectIntersectsRect(text, picture.frame),
                                              @"truncated title clears both decorations");
    }
    [cell prepareForReuse];
    expect(!count.superview && !picture.superview && !number.superview && CGRectEqualToRect(title.frame, title.superview.bounds)
           && CGRectEqualToRect(artist.frame, artist.superview.bounds) && CGAffineTransformIsIdentity(artist.superview.transform),
           @"reuse restores both text frames and removes decorations");
    UIView *download = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 64 : 180, 0, 14, 14)];
    download.accessibilityIdentifier = @"Components.UI.DownloadIcon";
    [artist.superview addSubview:download];
    [cell layoutIfNeeded];
    expect(!showsSpotifyCount(row), @"count yields to a download badge in its slot");
    [cell prepareForReuse];
    [download removeFromSuperview];
    cell.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    [cell updateTraitsIfNeeded];
    // Catalyst keeps its preferred body font at the desktop size.
    title.font = [UIFont systemFontOfSize:28];
    row.frame = CGRectMake(0, 0, 318, 56);
    stack.frame = CGRectMake(rtl ? 8 : 214, 4, 96, 48);
    title.superview.frame = CGRectMake(rtl ? 116 : 16, 8, 186, 19);
    artist.superview.frame = CGRectMake(rtl ? 116 : 16, 28, 186, 19);
    badge.frame = CGRectMake(rtl ? 290 : 16, 30, 12, 12);
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    expect(!showsSpotifyCount(row) && title.bounds.size.width > 0 && CGRectContainsRect(title.superview.bounds, title.frame),
           [NSString stringWithFormat:@"narrow accessibility row omits the count (rtl=%d, title %@, count %@, %.1f pt)", rtl,
            NSStringFromCGRect([title convertRect:title.bounds toView:row]), NSStringFromCGRect(count.frame), title.font.pointSize]);
    [cell removeFromSuperview];
}
