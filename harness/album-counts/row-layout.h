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

@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView : UIView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView @end
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView : UIView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView @end
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView : UIView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView @end

@interface SPTEncoreLabel : AlbumTextBox @end
@implementation SPTEncoreLabel
- (void)layoutSubviews { [super layoutSubviews]; }
@end

@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, 56); }
- (void)layoutSubviews { [super layoutSubviews]; }
@end

BOOL SGRObserveImageForKey(UIImageView *view, const void *key, void (^changed)(UIImageView *)) { return NO; }

BOOL SGRObserveLayout(UIView *view, void (^laidOut)(UIView *)) {
    if (![view isKindOfClass:AlbumTextBox.class]) return NO;
    if ([NSStringFromClass(object_getClass(view)) hasPrefix:@"NSKVONotifying_"]) return NO;
    ((AlbumTextBox *)view).afterLayout = laidOut;
    return YES;
}

@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end

static void checkRowLayout(UIView *page, BOOL rtl) {
    BOOL numbered = SGFlag(SGRKeyAlbumTrackNumbers, NO);
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 390, 56)];
    cell.traitOverrides.displayScale = 2;
    cell.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [page addSubview:cell];
    UIView *content = [[UIView alloc] initWithFrame:cell.bounds];
    content.accessibilityIdentifier = kTrackID;
    [cell.contentView addSubview:content];
    UIView *row = [[_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow alloc] initWithFrame:content.bounds];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI";
    row.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    [content addSubview:row];
    UILabel *title = [UILabel new], *artist = [UILabel new];
    for (UILabel *label in @[title, artist]) {
        AlbumTextBox *box = [[AlbumTextBox alloc] initWithFrame:CGRectMake(rtl ? 116 : 16, label == title ? 8 : 28, 258, 19)];
        box.accessibilityIdentifier = label == title ? @"EncoreConsumerMobile.View.Granular.Title" : @"EncoreConsumerMobile.View.Granular.Subtitle";
        label.font = [UIFont systemFontOfSize:label == title ? 16 : 13];
        label.text = label == title ? @"FYBR (First Year Being Rich) (feat. A$AP Twelvyy, A$AP Rocky, A$AP Ant, A$AP Ferg, KEY! & Playboi Carti)"
                                   : @"A$AP Mob, A$AP Twelvyy, A$AP Rocky, A$AP Ant, A$AP Ferg, KEY!, Playboi Carti";
        label.lineBreakMode = NSLineBreakByClipping;
        label.semanticContentAttribute = row.semanticContentAttribute;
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
    void (^settleRow)(void) = ^{
        [row setNeedsLayout];
        [row layoutIfNeeded];
        [cell layoutIfNeeded];
    };
    UIView *host = [_TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView new];
    [page addSubview:host];
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                heightDimension:[NSCollectionLayoutDimension estimatedDimension:56]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    UICollectionViewLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:page.bounds collectionViewLayout:layout];
    [host addSubview:list];
    [list addSubview:cell];
    UICollectionViewLayoutAttributes *natural = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    natural.size = cell.bounds.size;
    NSString *longTitle = title.text, *longArtist = artist.text;
    if (SGInt(@"spotifyglass.language", 0) == 3) {
        title.text = @"Talk";
        artist.text = @"Charli xcx, Addison Rae, A. G. Cook";
        stack.hidden = YES;
        SGRAlbumSetTitle(page, @"After Hours");
        __block UILabel *count = nil, *number = nil;
        waitFor(^BOOL{
            [cell layoutIfNeeded];
            for (UILabel *label in row.subviews)
                if ([label isKindOfClass:UILabel.class] && [label.text isEqual:@"14"]) number = label;
            return number.superview && sg_pendingMetadataReply;
        });
        CGFloat height = [cell preferredLayoutAttributesFittingAttributes:natural].size.height;
        cell.bounds = CGRectMake(0, 0, 390, height);
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        CGRect credits = [artist convertRect:artist.bounds toView:cell];
        NSInteger lines = artist.numberOfLines;
        BOOL (^stable)(void) = ^BOOL{
            return artist.numberOfLines == lines && CGRectEqualToRect(credits, [artist convertRect:artist.bounds toView:cell]) &&
                   [cell preferredLayoutAttributesFittingAttributes:natural].size.height == height;
        };
        expect(!showsSpotifyCount(row) && credits.size.width >= 220 && CGRectContainsRect(cell.bounds, credits),
               @"Spanish pending row keeps full-width credits with hidden controls");
        stack.hidden = NO;
        settleRow();
        expect(!showsSpotifyCount(row) && stable(), @"menu reveal preserves pending Spanish credit geometry and height");
        deliverSpotifyCount();
        waitFor(^BOOL{
            [cell layoutIfNeeded];
            for (UILabel *label in row.subviews)
                if ([label isKindOfClass:UILabel.class] && [label.text isEqual:spotifyLine()]) count = label;
            return count.superview != nil;
        });
        UILabel *full = [UILabel new];
        full.font = count.font;
        full.numberOfLines = 0;
        full.text = @"Reproducciones de Spotify: 5,729,067,795";
        CGSize needed = [full sizeThatFits:CGSizeMake(count.bounds.size.width, CGFLOAT_MAX)];
        CGRect plays = [count convertRect:count.bounds toView:cell];
        expect(stable() && CGRectGetMinY(plays) >= CGRectGetMaxY(credits) && CGRectContainsRect(cell.bounds, plays) &&
               !CGRectIntersectsRect(stack.frame, count.frame) && needed.height <= plays.size.height && needed.width <= plays.size.width,
               @"complete Spanish count fits below long credits without moving or rewrapping them");
        artist.text = @"Rae";
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        needed = [full sizeThatFits:CGSizeMake(count.bounds.size.width, CGFLOAT_MAX)];
        expect(count.superview == row && needed.height <= count.bounds.size.height && needed.width <= count.bounds.size.width &&
               CGRectContainsRect(row.bounds, count.frame) && !CGRectIntersectsRect(count.frame, stack.frame),
               @"Spanish count fits in full before the saved and menu controls");
        for (UILabel *label in @[title, artist]) {
            CGRect text = [label convertRect:label.bounds toView:row];
            expect(text.size.width >= label.intrinsicContentSize.width && CGRectContainsRect(row.bounds, text) &&
                   !CGRectIntersectsRect(text, number.frame) && !CGRectIntersectsRect(text, count.frame),
                   @"two-digit ordinal and Spanish count leave readable metadata in either direction");
        }
        [cell prepareForReuse];
        [host removeFromSuperview];
        return;
    }
    title.text = @"30th Floor";
    artist.text = @"Thaiboy Digital, Bladee";
    saved.hidden = YES;
    stack.hidden = !rtl;
    CGRect placed = more.frame;
    if (rtl) more.frame = CGRectZero;
    [cell setNeedsLayout];
    CGFloat first = [cell preferredLayoutAttributesFittingAttributes:natural].size.height;
    CGSize creditSize = artist.bounds.size;
    expect(first > 56 && artist.numberOfLines == 0 && creditSize.height >= 2 * artist.font.lineHeight,
           @"first fit expands the artist before saved state arrives");
    expect(!showsSpotifyCount(row), @"hidden or unplaced menu reserves space without painting a count");
    stack.hidden = NO;
    CGRect stackFrame = stack.frame;
    stack.frame = CGRectZero;
    more.frame = placed;
    settleRow();
    expect(!showsSpotifyCount(row) && CGSizeEqualToSize(creditSize, artist.bounds.size),
           @"button bounds alone do not place the trailing stack");
    stack.frame = stackFrame;
    settleRow();
    expect(CGSizeEqualToSize(creditSize, artist.bounds.size) &&
           [cell preferredLayoutAttributesFittingAttributes:natural].size.height == first,
           @"late menu preserves first-fit multiline credits before and after count delivery");
    if (!rtl) {
        expect(!showsSpotifyCount(row), @"pending count reserves space without painting a value");
        deliverSpotifyCount();
        waitFor(^BOOL{ [cell layoutIfNeeded]; return showsSpotifyCount(row); });
    }
    UIView *initial = nil;
    for (UIView *v in row.subviews) if (showsSpotifyCount(v)) initial = v;
    CGRect playsFrame = initial.frame;
    saved.hidden = NO;
    settleRow();
    expect(showsSpotifyCount(row) && CGRectEqualToRect(playsFrame, initial.frame) && !CGRectIntersectsRect(playsFrame, stack.frame)
           && CGSizeEqualToSize(creditSize, artist.bounds.size) && [cell preferredLayoutAttributesFittingAttributes:natural].size.height == first,
           @"count and saved state leave the first artist wrap and menu slot intact");
    [cell prepareForReuse];
    [page addSubview:cell];
    title.text = longTitle;
    artist.text = longArtist;
    stack.hidden = YES;
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    expect(!showsSpotifyCount(row), @"unplaced controls do not anchor a count");
    stack.hidden = NO;
    saved.hidden = YES;
    settleRow();
    expect(showsSpotifyCount(row), @"late menu anchors the cold row count");
    if (numbered && !rtl) {
        CGFloat cold = CGRectGetMinX([title convertRect:title.bounds toView:row]);
        SGRAlbumSetTitle(page, @"After Hours");
        waitFor(^BOOL{
            [cell layoutIfNeeded];
            return CGRectGetMinX([title convertRect:title.bounds toView:row]) > cold;
        });
        expect(showsSpotifyCount(row), @"count survives the two-digit ordinal gutter");
    }
    saved.hidden = NO;
    settleRow();
    UILabel *count = nil, *number = nil;
    UIImageView *picture = nil;
    for (UIView *v in row.subviews) {
        if (showsSpotifyCount(v)) count = (id)v;
        if ([v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:@"1"]) number = (id)v;
        if ([v isKindOfClass:UIImageView.class]) picture = (id)v;
    }
    expect(count && count.bounds.size.width >= count.intrinsicContentSize.width && !CGRectIntersectsRect(stack.frame, count.frame),
           @"long localized count fits before saved and menu controls");
    expect(count.numberOfLines == 2 && CGRectContainsRect(row.bounds, count.frame),
           [NSString stringWithFormat:@"saved count uses available lines (rtl=%d, count %@, title %@, lines %ld)",
            rtl, NSStringFromCGRect(count.frame), NSStringFromCGRect(title.frame), (long)count.numberOfLines]);
    BOOL (^fitsCount)(void) = ^BOOL{
        UILabel *full = [UILabel new];
        full.font = count.font;
        full.text = spotifyLine();
        full.numberOfLines = 0;
        full.lineBreakMode = NSLineBreakByWordWrapping;
        CGSize needed = [full sizeThatFits:CGSizeMake(count.bounds.size.width, CGFLOAT_MAX)];
        return needed.height <= count.bounds.size.height && needed.width <= count.bounds.size.width;
    };
    expect(count.textAlignment == (rtl ? NSTextAlignmentLeft : NSTextAlignmentRight) && fitsCount() &&
           title.bounds.size.width > count.bounds.size.width && artist.bounds.size.width > count.bounds.size.width,
           @"two trailing lines fit every digit without taking most of the metadata column");
    if (numbered) expect(number && picture.image && badge.alpha == 0 && !CGRectIntersectsRect(picture.frame, count.frame),
                         @"long title moves the badge clear of count");
    for (UILabel *label in @[title, artist]) {
        UIView *owner = label.superview;
        expect(label.bounds.size.width < owner.bounds.size.width, @"initial layout narrows text");
        [owner setNeedsLayout];
        [owner layoutIfNeeded];
        CGRect text = [label convertRect:label.bounds toView:row];
        expect(rtl ? CGRectGetMinX(text) >= CGRectGetMaxX(count.frame) + 8 : CGRectGetMaxX(text) <= CGRectGetMinX(count.frame) - 8,
               [NSString stringWithFormat:@"independent child pass keeps %@ %@ clear of count %@ (rtl=%d)",
                label.text, NSStringFromCGRect(text), NSStringFromCGRect(count.frame), rtl]);
        expect(text.size.width > 0 && text.size.width < label.intrinsicContentSize.width && label.lineBreakMode == NSLineBreakByTruncatingTail,
               @"text truncates at tail");
        if (numbered && label == title) {
            CGFloat gap = rtl ? CGRectGetMinX(text) - CGRectGetMaxX(picture.frame) : CGRectGetMinX(picture.frame) - CGRectGetMaxX(text);
            expect(!CGRectIntersectsRect(text, number.frame) && gap == 4 && CGRectGetMidY(text) == CGRectGetMidY(picture.frame),
                   @"truncated title clears the ordinal and ends beside the badge");
        }
    }
    [cell prepareForReuse];
    expect(count.numberOfLines == 1 && count.textAlignment == NSTextAlignmentNatural, @"reuse releases count wrapping and alignment");
    expect(!count.superview && !picture.superview && !number.superview && CGRectEqualToRect(title.frame, title.superview.bounds)
           && CGRectEqualToRect(artist.frame, artist.superview.bounds) && CGAffineTransformIsIdentity(artist.superview.transform),
           @"reuse restores both text frames and removes decorations");
    UIView *download = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 64 : 180, 0, 14, 14)];
    download.accessibilityIdentifier = @"Components.UI.DownloadIcon";
    [artist.superview addSubview:download];
    [cell layoutIfNeeded];
    CGRect arrow = [download convertRect:download.bounds toView:row];
    CGRect song = [title convertRect:title.bounds toView:row];
    expect(showsSpotifyCount(row) && fitsCount() && count.numberOfLines == 2 &&
           fabs(CGRectGetMidX(arrow) - CGRectGetMidX([saved convertRect:saved.bounds toView:row])) == 24 &&
           (rtl ? CGRectGetMinX(count.frame) >= CGRectGetMaxX(arrow) + 8 : CGRectGetMaxX(count.frame) <= CGRectGetMinX(arrow) - 8),
           @"wrapped count fits before the download, saved check and menu");
    expect(!CGRectIntersectsRect(song, arrow) && !CGRectIntersectsRect(song, count.frame) &&
           title.bounds.size.width < title.intrinsicContentSize.width && title.lineBreakMode == NSLineBreakByTruncatingTail,
           @"long title truncates before the trailing count and download");
    [download removeFromSuperview];
    settleRow();
    expect(showsSpotifyCount(row), @"reused row recovers when the download badge leaves");
    expect(count.numberOfLines == 2 && fitsCount(), @"reused saved row fits the full count");
    saved.hidden = YES;
    settleRow();
    CGFloat (^headingWidth)(void) = ^CGFloat{
        CGRect text = [title convertRect:title.bounds toView:row];
        if (!numbered) return text.size.width;
        UIImageView *mark = nil;
        for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) mark = (id)v;
        CGFloat gap = rtl ? CGRectGetMinX(text) - CGRectGetMaxX(mark.frame) : CGRectGetMinX(mark.frame) - CGRectGetMaxX(text);
        BOOL beside = title.numberOfLines == 1 ? gap == 4 : gap <= 4 && gap > -CGRectGetWidth(text);
        expect(mark.image && badge.alpha == 0 && beside && CGRectGetWidth(mark.frame) == 12 &&
               !CGRectIntersectsRect(mark.frame, count.frame), @"reused heading keeps its explicit mark beside the title");
        return CGRectGetWidth(text) + 4 + CGRectGetWidth(mark.frame);
    };
    expect(showsSpotifyCount(row) && fitsCount() && headingWidth() >= 180 && artist.bounds.size.width >= 180,
           [NSString stringWithFormat:@"unsaved long credits keep a readable column beside the count (%@ %@ %@)",
            NSStringFromCGRect(title.frame), NSStringFromCGRect(artist.frame), NSStringFromCGRect(count.frame)]);
    [list addSubview:cell];
    for (int liked = 0; liked <= 1; liked++) {
        saved.hidden = !liked;
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        CGFloat height = [cell preferredLayoutAttributesFittingAttributes:natural].size.height;
        cell.bounds = CGRectMake(0, 0, 390, height);
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        CGRect name = [title convertRect:title.bounds toView:cell], credits = [artist convertRect:artist.bounds toView:cell];
        CGRect plays = [count convertRect:count.bounds toView:cell];
        CGFloat titleLines = round(name.size.height / title.font.lineHeight), artistLines = round(credits.size.height / artist.font.lineHeight);
        printf("FYBR saved=%d numbered=%d rtl=%d widths=%.1f/%.1f lines=%.0f/%.0f height=%.1f\n",
               liked, numbered, rtl, name.size.width, credits.size.width, titleLines, artistLines, height);
        expect(title.numberOfLines == 0 && artist.numberOfLines == 0 && titleLines <= 4 && artistLines <= 4 &&
               headingWidth() >= 220 && credits.size.width >= 220, @"FYBR fits full credits without narrow wrapping");
        expect(showsSpotifyCount(row) && fitsCount() && CGRectContainsRect(cell.bounds, plays) &&
               CGRectGetMaxY(name) <= CGRectGetMinY(credits) && CGRectGetMaxY(credits) <= CGRectGetMinY(plays) &&
               [cell preferredLayoutAttributesFittingAttributes:natural].size.height == height,
               @"FYBR count and full credits fit the settled height");
    }
    content.autoresizingMask = row.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    NSArray *edges = @[
        [row.topAnchor constraintEqualToAnchor:content.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
    ];
    UICollectionViewLayoutAttributes *returning = [natural copy];
    returning.size = cell.bounds.size;
    CGFloat settled = 0;
    for (int pass = 0; pass < 3; pass++) {
        [cell prepareForReuse];
        if (pass == 1) {
            row.translatesAutoresizingMaskIntoConstraints = NO;
            [NSLayoutConstraint activateConstraints:edges];
        }
        title.text = @"LUCKY LUKE (feat. Thaiboy Digital & Yung Lean)";
        artist.text = @"Bladee";
        cell.bounds = (CGRect){CGPointZero, returning.size};
        content.frame = cell.bounds;
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        returning = [cell preferredLayoutAttributesFittingAttributes:returning];
        cell.bounds = (CGRect){CGPointZero, returning.size};
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        CGRect heading = [title convertRect:title.bounds toView:cell];
        CGRect credit = [artist convertRect:artist.bounds toView:cell];
        CGRect plays = [count convertRect:count.bounds toView:cell];
        expect(title.numberOfLines == 0 && returning.size.height <= 140 && (!pass || returning.size.height == settled),
               [NSString stringWithFormat:@"returning wrapped title stays compact (pass %d height %.1f previous %.1f heading %@ row %@)",
                pass, returning.size.height, settled, NSStringFromCGRect(heading), NSStringFromCGRect(row.frame)]);
        expect(showsSpotifyCount(row) && CGRectContainsRect(cell.bounds, plays) &&
               CGRectGetMinY(credit) >= CGRectGetMaxY(heading) && CGRectGetMinY(credit) - CGRectGetMaxY(heading) <= 4 &&
               CGRectGetMinY(plays) - CGRectGetMaxY(credit) == 9 && CGRectGetMaxY(plays) == returning.size.height - 8 &&
               fabs(CGRectGetMidY([stack convertRect:stack.bounds toView:cell]) - returning.size.height / 2) <= .5,
               [NSString stringWithFormat:@"wrapped title, artist and count stay together with controls centered (%@ %@ %@ height %.1f)",
                NSStringFromCGRect(heading), NSStringFromCGRect(credit), NSStringFromCGRect(plays), returning.size.height]);
        settled = returning.size.height;
    }
    [cell prepareForReuse];
    [NSLayoutConstraint deactivateConstraints:edges];
    row.translatesAutoresizingMaskIntoConstraints = YES;
    content.autoresizingMask = row.autoresizingMask = UIViewAutoresizingNone;
    content.frame = row.frame = (CGRect){CGPointZero, natural.size};
    [page addSubview:cell];
    [host removeFromSuperview];
    cell.bounds = (CGRect){CGPointZero, natural.size};
    saved.hidden = YES;
    title.text = @"Blinding Lights";
    artist.text = @"The Weeknd";
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    expect(showsSpotifyCount(row) && count.numberOfLines == 1 && count.textAlignment == NSTextAlignmentNatural,
           @"short text restores the single-line count");
    saved.hidden = NO;
    [cell prepareForReuse];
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
    [cell prepareForReuse];
    cell.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [cell updateTraitsIfNeeded];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    row.frame = CGRectMake(0, 0, 390, 64);
    stack.frame = CGRectMake(rtl ? 8 : 286, 8, 96, 48);
    title.font = [UIFont systemFontOfSize:16];
    title.text = @"Talk";
    UIView *titleBox = [[_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView alloc]
                        initWithFrame:CGRectMake(rtl ? 116 : 16, 13, 258, 19)];
    [row addSubview:titleBox];
    [titleBox addSubview:title.superview];
    title.superview.accessibilityIdentifier = @"Encore.Label";
    title.superview.frame = titleBox.bounds;
    UIView *sub = [[_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView alloc]
                   initWithFrame:CGRectMake(rtl ? 116 : 16, 36, 258, 16)];
    [row addSubview:sub];
    UIView *inner = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 26 : 0, 0, 232, 16)];
    inner.accessibilityIdentifier = @"Encore.StackView";
    [sub addSubview:inner];
    UIView *badges = [[_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView alloc]
                      initWithFrame:CGRectMake(rtl ? 219 : 0, 0, 13, 16)];
    [inner addSubview:badges];
    [badge removeFromSuperview];
    badge.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
    [artist.superview removeFromSuperview];
    UIView *wrapper = [SPTEncoreLabel new];
    [inner addSubview:wrapper];
    [wrapper addSubview:artist];
    [wrapper addObserver:inner forKeyPath:@"hidden" options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld context:NULL];
    wrapper.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label";
    artist.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label-internal";
    artist.text = @"Charli xcx, Addison Rae, A. G. Cook";
    title.superview.frame = CGRectMake(rtl ? 258 : 0, 0, 0, 19);
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    expect(title.bounds.size.width == 0 && showsSpotifyCount(row) && count.numberOfLines == 1,
           @"populated title awaits its independent loaded layout");
    title.superview.frame = titleBox.bounds;
    [title.superview layoutIfNeeded];
    [titleBox setNeedsLayout];
    [titleBox layoutIfNeeded];
    [cell layoutIfNeeded];
    CGRect expanded = [title convertRect:title.bounds toView:row];
    BOOL wraps = numbered && SGInt(@"spotifyglass.language", 0) == 2;
    expect(showsSpotifyCount(row) && count.numberOfLines == (wraps ? 2 : 1) && fitsCount() &&
           expanded.size.width >= 3 * title.font.lineHeight &&
           (rtl ? CGRectGetMinX(expanded) >= CGRectGetMaxX(count.frame) + 8 : CGRectGetMaxX(expanded) <= CGRectGetMinX(count.frame) - 8),
           [NSString stringWithFormat:@"independent title expansion resolves the saved row without overlap or lost digits (rtl=%d, title %@, count %@, lines %ld, fits %d)", rtl,
            NSStringFromCGRect(expanded), NSStringFromCGRect(count.frame), (long)count.numberOfLines, fitsCount()]);
    [cell prepareForReuse];
    void (^checkLoaded)(UIView *) = ^(UIView *icon) {
        badges.hidden = !icon;
        if (icon) {
            icon.frame = CGRectMake(0, 1, 13, 13);
            [badges addSubview:icon];
        }
        CGRect natural = CGRectMake(rtl == (icon != nil) ? 0 : 17, 0, 215, 16);
        wrapper.frame = natural;
        artist.lineBreakMode = NSLineBreakByClipping;
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        [wrapper setNeedsLayout];
        [wrapper layoutIfNeeded];
        CGRect credit = [artist convertRect:artist.bounds toView:row];
        CGRect heading = [title convertRect:title.bounds toView:row];
        CGFloat gap = rtl ? CGRectGetMinX(credit) - CGRectGetMaxX(count.frame) : CGRectGetMinX(count.frame) - CGRectGetMaxX(credit);
        expect(count.superview == row && gap >= 8 && credit.size.width > 0 && credit.size.width < artist.intrinsicContentSize.width
               && artist.lineBreakMode == NSLineBreakByTruncatingTail, @"loaded artist truncates clear of count after independent Encore layout");
        CGFloat indent = rtl ? CGRectGetMaxX(heading) - CGRectGetMaxX(credit) : CGRectGetMinX(credit) - CGRectGetMinX(heading);
        expect(indent == 0,
               [NSString stringWithFormat:@"artist uses vacated badge slot (rtl=%d, icon=%@, title %@, artist %@)",
                rtl, icon.accessibilityIdentifier, NSStringFromCGRect(heading), NSStringFromCGRect(credit)]);
        if (icon == download) {
            CGRect offline = [download convertRect:download.bounds toView:row];
            expect(rtl ? CGRectGetMinX(count.frame) >= CGRectGetMaxX(offline) + 4 : CGRectGetMaxX(count.frame) <= CGRectGetMinX(offline) - 4,
                   @"loaded count clears download");
        }
        if (!icon) {
            SGRAlbumSetArtist(page, artist.text);
            [cell layoutIfNeeded];
            CGRect before = count.frame;
            wrapper.frame = CGRectMake(rtl ? 0 : 180, 0, 35, 16);
            [cell setNeedsLayout];
            [cell layoutIfNeeded];
            expect(wrapper.alpha == 0 && showsSpotifyCount(row) && CGRectEqualToRect(count.frame, before),
                   [NSString stringWithFormat:@"a hidden repeated artist in the count slot does not affect the count (alpha %.1f, count %@, before %@, artist %@)",
                    wrapper.alpha, NSStringFromCGRect(count.frame), NSStringFromCGRect(before), NSStringFromCGRect(artist.frame)]);
            wrapper.frame = natural;
            SGRAlbumSetArtist(page, nil);
            [cell layoutIfNeeded];
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
            settleRow();
            expect(!showsSpotifyCount(row), @"deferred track change drops the previous count");
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000001";
            [sub setNeedsLayout];
            [sub layoutIfNeeded];
            [cell layoutIfNeeded];
            expect(showsSpotifyCount(row), @"loaded subtitle pass recovers the current track's count");
        }
        [cell prepareForReuse];
        expect(CGRectEqualToRect(wrapper.frame, natural) && CGRectEqualToRect(artist.frame, wrapper.bounds) && !count.superview,
               [NSString stringWithFormat:@"reuse releases loaded label geometry and badge translation (rtl=%d, icon=%@, wrapper %@ expected %@, artist %@, count %@)",
                rtl, icon.accessibilityIdentifier, NSStringFromCGRect(wrapper.frame), NSStringFromCGRect(natural), NSStringFromCGRect(artist.frame), count.superview]);
        [icon removeFromSuperview];
    };
    checkLoaded(nil);
    checkLoaded(badge);
    checkLoaded(download);
    [wrapper removeObserver:inner forKeyPath:@"hidden"];
    [cell removeFromSuperview];
}
