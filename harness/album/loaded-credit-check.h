#import "Redesigned/Kit/SGRAccent.h"

#define CREDIT_VIEW(name) @interface name : UIView @end @implementation name @end
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView)
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView)
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView : UIStackView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView @end
@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIStackView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow @end
CREDIT_VIEW(_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge)
CREDIT_VIEW(_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge)
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView)
#undef CREDIT_VIEW

// The outer stack has resized the artist slot while the inner stack still has stale frames.
@interface AlbumBadgeStack : UIView
@property (nonatomic, copy) void (^pendingLayout)(void);
@end
@implementation AlbumBadgeStack
- (void)layoutIfNeeded {
    [super layoutIfNeeded];
    void (^layout)(void) = self.pendingLayout;
    self.pendingLayout = nil;
    if (layout) layout();
}
@end

static void checkTruncatedBadge(UICollectionViewCell *cell, UIView *row, UILabel *title, UIView *badge) {
    title.text = @"Sympathy is a knife featuring a very long list of guest artists";
    title.lineBreakMode = NSLineBreakByClipping;
    UIView *owner = title.superview;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.duration = 1;
    [title.layer addAnimation:fade forKey:@"fade"];
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    [title.layer removeAnimationForKey:@"fade"];
    UIImageView *picture = nil;
    for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) picture = (id)v;
    CGRect heading = [title convertRect:title.bounds toView:row];
    HARNESS_CHECK(picture.image && badge.alpha == 0 && CGRectGetMinX(picture.frame) == CGRectGetMaxX(heading) + 4);
    HARNESS_CHECK(CGRectGetMidY(picture.frame) == CGRectGetMidY(heading));
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail);
    HARNESS_CHECK(CGColorEqualToColor(hairlineIn(row).backgroundColor, SGRHairline().CGColor));
    title.bounds = owner.bounds;
    title.center = CGPointMake(CGRectGetMidX(owner.bounds), CGRectGetMidY(owner.bounds));
    [owner setNeedsLayout];
    [owner layoutIfNeeded];
    HARNESS_CHECK(title.intrinsicContentSize.width > title.bounds.size.width);
    title.text = @"Talk";
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) picture = (id)v;
    HARNESS_CHECK(picture.image && badge.alpha == 0);
    CGFloat width = title.bounds.size.width;
    CGRect text = [title convertRect:[title textRectForBounds:title.bounds limitedToNumberOfLines:1] toView:row];
    HARNESS_CHECK(fabs(CGRectGetMinX(picture.frame) - CGRectGetMaxX(text) - 4) < 1);
    HARNESS_CHECK(fabs(CGRectGetMidY(picture.frame) - CGRectGetMidY([title convertRect:title.bounds toView:row])) < 1);
    badge.alpha = .6;
    HARNESS_CHECK(badge.alpha == 0);
    [cell layoutIfNeeded];
    HARNESS_CHECK(badge.alpha == 0 && title.bounds.size.width == width);
    [cell prepareForReuse];
    HARNESS_CHECK(fabs(badge.alpha - .6) < .001 && CGRectEqualToRect(title.frame, owner.bounds));
    badge.hidden = YES;
    [cell layoutIfNeeded];
    for (UIView *v in row.subviews) HARNESS_CHECK(![v isKindOfClass:UIImageView.class]);
    HARNESS_CHECK(title.bounds.size.width > width);
}

#import "detail-style-check.h"
static void checkDetailStyle(UIWindow *window) {
    SGRHeaderInfo *info = [[SGRHeaderInfo alloc] initWithFrame:CGRectMake(0, 0, 390, 300)];
    info.traitOverrides.displayScale = 3;
    checkActions(info);
    SGRAlbumNoteView *note = [SGRAlbumNoteView new];
    note.traitOverrides.displayScale = 3;
    note.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [window addSubview:note];
    [note updateTraitsIfNeeded];
    note.notes = @{@"short":@"An editorial paragraph.\nA second line.", @"standard":@"Full note"};
    checkEditorial(note.subviews.firstObject);
    HARNESS_CHECK(note.userInteractionEnabled && note.accessibilityHint.length && (note.accessibilityTraits & UIAccessibilityTraitButton));
    CGFloat original = [note heightForWidth:200];
    note.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    [note updateTraitsIfNeeded];
    HARNESS_CHECK([note.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge]);
    HARNESS_CHECK([note heightForWidth:200] > original);
    [note removeFromSuperview];
}

static void verifyLoadedCredit(UICollectionViewCell *cell) {
    checkDetailStyle(cell.window);
    UIView *row = cell.contentView.subviews.firstObject.subviews.firstObject;
    cell.traitOverrides.displayScale = 3;
    [cell layoutIfNeeded];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title") removeFromSuperview];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle") removeFromSuperview];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    UIView *top = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 200, 18), nil);
    UILabel *title = label(top, top.bounds, @"Cry For Me", 13, UIColor.whiteColor, nil);
    CGRect original = title.frame;
    UIView *leading = box(row, UIView.class, CGRectMake(0, 4, 16, 42), nil);
    BOOL (^onTitle)(UIView *) = ^BOOL(UIView *visual) {
        return fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) -
                    CGRectGetMidY([visual convertRect:visual.bounds toView:row])) <= 1;
    };
    UIView *sub = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 30, 200, 16), nil);
    UIStackView *badges = (id)box(sub, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView.class, CGRectMake(0, 0, 32, 16), nil);
    badges.distribution = UIStackViewDistributionFillEqually;
    UILabel *artist = label(sub, CGRectMake(32, 0, 168, 16), @"The Weeknd", 11, UIColor.whiteColor, @"RetrievalRowElementUI.Subtitle.Label");
    UIView *wrapper = artist.superview;
    UIImageView *(^settle)(void) = ^UIImageView *{
        [row layoutIfNeeded];
        [cell.superview layoutIfNeeded];
        for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) return (id)v;
        return nil;
    };
    UIImageView *(^layout)(void) = ^UIImageView *{
        [cell setNeedsLayout];
        return settle();
    };
    BOOL (^centered)(void) = ^BOOL{
        return fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) - CGRectGetMidY(row.bounds)) < .5;
    };
    HARNESS_CHECK(!layout() && wrapper.alpha == 0 && centered());
    HARNESS_CHECK(!SGFlag(SGRKeyAlbumTrackNumbers, NO) && !SGRPlayingBarsEnabled());
    [cell layoutIfNeeded];
    UIView *indicator = box(leading, UIView.class, CGRectMake(0, 7, 12, 12), @"Components.UI.PlayIndicator");
    [cell layoutIfNeeded];
    HARNESS_CHECK(onTitle(indicator));
    SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
    barsToggle(YES);
    HARNESS_CHECK(centered() && onTitle(barsIn(row)));
    barsToggle(NO);
    CGRect slot = CGRectMake(0, 0, 14, 14);
    UIView *age = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge.class, slot, nil);
    label(age, age.bounds, @"19", 9, UIColor.whiteColor, nil);
    badges.alpha = .3;
    UIImageView *drawn = layout();
    HARNESS_CHECK(drawn.image && fabs(drawn.alpha - .3) < .001 && age.alpha == 0 && wrapper.alpha == 0 && centered());
    HARNESS_CHECK(fabs(drawn.center.y - CGRectGetMidY(row.bounds)) < .5 && title.frame.size.width < original.size.width);
    [age removeFromSuperview];
    UIView *e = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge.class, slot, nil);
    badges.alpha = 1;
    [badges addArrangedSubview:e];
    HARNESS_CHECK(layout().image && e.alpha == 0 && age.alpha == 1);
    UIImageView *download = (id)box(badges, UIImageView.class, slot, @"Components.UI.DownloadIcon");
    UIView *menu = byIdentifier(row, @"Components.UI.ContextMenuButton-5673WA8EEUSPx1ir26lhGW");
    UIView *menuSlot = menu.superview;
    CGRect nativeMenu = menuSlot.frame;
    CGRect nativeTitle = top.frame;
    void (^trailing)(UIView *) = ^(UIView *icon) {
        CGRect box = [icon convertRect:icon.bounds toView:row];
        CGRect button = [menu convertRect:menu.bounds toView:row];
        CGRect song = [title convertRect:title.bounds toView:row];
        BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat gap = rtl ? CGRectGetMinX(box) - CGRectGetMaxX(button) : CGRectGetMinX(button) - CGRectGetMaxX(box);
        HARNESS_CHECK(CGRectContainsRect(row.bounds, box) && CGRectContainsRect(row.bounds, button));
        HARNESS_CHECK(menu.userInteractionEnabled && !CGRectIsEmpty(box) && fabs(gap - 4) < 1);
        HARNESS_CHECK(fabs(CGRectGetMidY(box) - CGRectGetMidY(row.bounds)) < 1 && !CGRectIntersectsRect(song, box));
    };
    [badges addArrangedSubview:download];
    HARNESS_CHECK(settle().image && centered());
    download.image = [UIImage systemImageNamed:@"arrow.down.circle"];
    HARNESS_CHECK(settle().image && wrapper.alpha == 0 && sub.alpha == 1 && download.alpha == 1 && e.alpha == 0 && centered() && onTitle(indicator));
    trailing(download);
    download.alpha = 0;
    HARNESS_CHECK(settle().image && centered() && CGAffineTransformIsIdentity(download.transform));
    download.alpha = .7;
    settle();
    trailing(download);
    download.hidden = YES;
    HARNESS_CHECK(settle().image && centered() && CGAffineTransformIsIdentity(download.transform));
    download.hidden = NO;
    HARNESS_CHECK(settle().image && e.alpha == 0 && centered() && title.frame.size.width < original.size.width);
    trailing(download);
    [cell prepareForReuse];
    HARNESS_CHECK(fabs(download.alpha - .7) < .001 && CGAffineTransformIsIdentity(download.transform));
    download.hidden = YES;
    HARNESS_CHECK(settle().image && centered());
    e.hidden = YES;
    HARNESS_CHECK(!settle() && centered() && title.frame.size.width == original.size.width);
    e.hidden = NO;
    HARNESS_CHECK(settle().image && centered());
    UIView *strip = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView.class, sub.frame, nil);
    [(UIStackView *)row addArrangedSubview:strip];
    UILabel *metadata = label(strip, strip.bounds, @"Lossless", 10, UIColor.whiteColor, nil);
    HARNESS_CHECK(settle().image && wrapper.alpha == 0 && e.alpha == 0 && !centered() && title.frame.size.width < original.size.width);
    strip.hidden = YES;
    HARNESS_CHECK(settle().image && centered());
    metadata.text = @"  ";
    strip.hidden = NO;
    HARNESS_CHECK(settle().image && centered());
    artist.text = @"The Weeknd, Justice";
    drawn = layout();
    HARNESS_CHECK(drawn.image && wrapper.alpha == 1 && e.alpha == 0 && !centered() && title.frame.size.width < original.size.width);
    HARNESS_CHECK(fabs(CGRectGetMidY(drawn.frame) - CGRectGetMidY([title convertRect:title.bounds toView:row])) < 1);
    HARNESS_CHECK(fabs(CGRectGetMinX([artist convertRect:artist.bounds toView:row]) - CGRectGetMinX([title convertRect:title.bounds toView:row])) < 1);
    HARNESS_CHECK(CGAffineTransformIsIdentity(indicator.transform) && onTitle(indicator));
    HARNESS_CHECK([artist.textColor isEqual:[UIColor colorWithWhite:1 alpha:.70]]);
    [cell prepareForReuse];
    [badges removeFromSuperview];
    UIView *group = box(sub, UIView.class, CGRectMake(0, 0, 13, 13), nil);
    AlbumBadgeStack *inner = (id)box(group, AlbumBadgeStack.class, group.bounds, @"Encore.StackView");
    UIView *icon = box(inner, UIView.class, CGRectZero, @"Components.UI.DownloadIcon");
    UIView *explicitBadge = box(inner, e.class, inner.bounds, @"Components.UI.ExplicitIcon");
    for (int downloaded = 1; downloaded >= 0; downloaded--) {
        icon.hidden = !downloaded;
        group.frame = inner.frame = CGRectMake(0, 0, downloaded ? 29 : 13, 13);
        wrapper.frame = CGRectMake(downloaded ? 33 : 17, 0, 120, 13);
        inner.pendingLayout = ^{
            icon.frame = downloaded ? CGRectMake(0, 0, 12, 13) : CGRectZero;
            explicitBadge.frame = CGRectMake(downloaded ? 16 : 0, 0, 13, 13);
        };
        for (int pass = 0; pass < 2; pass++) {
            HARNESS_CHECK(layout().image && explicitBadge.alpha == 0);
            [inner layoutIfNeeded];
            CGRect name = [artist convertRect:artist.bounds toView:row];
            CGRect song = [title convertRect:title.bounds toView:row];
            HARNESS_CHECK(fabs(CGRectGetMinX(name) - CGRectGetMinX(song)) < 1);
            if (downloaded) trailing(icon);
        }
        [cell prepareForReuse];
    }
    [group removeFromSuperview];
    [sub addSubview:badges];
    [badges removeArrangedSubview:download];
    [badges insertArrangedSubview:download atIndex:0];
    [(UIStackView *)row removeArrangedSubview:strip];
    strip.translatesAutoresizingMaskIntoConstraints = YES;
    metadata.text = @"Lossless";
    metadata.superview.frame = CGRectMake(0, 0, 40, 16);
    for (int rtl = 0; rtl <= 1; rtl++) {
        for (UIView *view in @[row, sub, badges, artist, title])
            view.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        CGRect (^mirror)(CGRect) = ^CGRect(CGRect frame) {
            if (rtl) frame.origin.x = CGRectGetWidth(row.bounds) - CGRectGetMaxX(frame);
            return frame;
        };
        menuSlot.frame = mirror(nativeMenu);
        top.frame = mirror(nativeTitle);
        sub.frame = CGRectMake(top.frame.origin.x, 30, 200, 16);
        strip.frame = mirror(CGRectMake(176, 30, 40, 16));
        download.hidden = YES;
        e.hidden = YES;
        badges.frame = CGRectMake(rtl ? 184 : 0, 0, 16, 16);
        wrapper.frame = CGRectMake(rtl ? 60 : 20, 0, 120, 16);
        HARNESS_CHECK(!layout());
        download.hidden = NO;
        HARNESS_CHECK(!settle());
        trailing(download);
        CGRect plainName = [artist convertRect:artist.bounds toView:row];
        [cell prepareForReuse];
        e.hidden = NO;
        badges.frame = CGRectMake(rtl ? 168 : 0, 0, 32, 16);
        wrapper.frame = CGRectMake(rtl ? 44 : 36, 0, 120, 16);
        for (int downloaded = 1; downloaded >= 0; downloaded--) {
            download.hidden = !downloaded;
            for (int hidden = 0; hidden <= 1; hidden++) {
                e.layer.mask = hidden ? [CALayer layer] : nil;
                SGSetInt(SGRKeyExplicitBadgeStyle, hidden ? SGRExplicitBadgeHidden : SGRExplicitBadgeSpotify);
                drawn = layout();
                HARNESS_CHECK(hidden ? !drawn && title.frame.size.width == original.size.width : drawn.image != nil);
                HARNESS_CHECK(wrapper.alpha == 1 && e.alpha == 0 && !centered());
                CGRect name = [artist convertRect:artist.bounds toView:row];
                CGRect info = [metadata convertRect:metadata.bounds toView:row];
                HARNESS_CHECK(!strip.hidden && (rtl ? CGRectGetMaxX(info) <= CGRectGetMinX(name) : CGRectGetMinX(info) >= CGRectGetMaxX(name)));
                CGRect song = [title convertRect:title.bounds toView:row];
                CGFloat delta = rtl ? CGRectGetMaxX(name) - CGRectGetMaxX(song) : CGRectGetMinX(name) - CGRectGetMinX(song);
                HARNESS_CHECK(fabs(delta) < 1);
                if (downloaded) {
                    HARNESS_CHECK(CGRectEqualToRect(name, plainName));
                    trailing(download);
                }
                [cell prepareForReuse];
                HARNESS_CHECK(CGAffineTransformIsIdentity(download.transform) && CGAffineTransformIsIdentity(wrapper.transform));
            }
        }
    }
    strip.hidden = YES;
    menuSlot.frame = nativeMenu;
    top.frame = nativeTitle;
    sub.frame = CGRectMake(16, 30, 200, 16);
    badges.frame = CGRectMake(0, 0, 32, 16);
    wrapper.frame = CGRectMake(32, 0, 168, 16);
    row.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    sub.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    badges.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    artist.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    title.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = nil;
    artist.text = @"The Weeknd";
    [badges addSubview:age];
    download.hidden = NO;
    e.layer.mask = [CALayer layer];
    age.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    HARNESS_CHECK(!layout() && wrapper.alpha == 0 && centered() && title.frame.size.width == original.size.width);
    trailing(download);
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = age.layer.mask = nil;
    drawn = layout();
    HARNESS_CHECK(drawn.image && e.alpha == 0 && age.alpha == 0);
    trailing(download);
    e.hidden = YES;
    artist.text = @"The Weeknd, Justice";
    HARNESS_CHECK(layout().image && age.alpha == 0 && wrapper.alpha == 1);
    trailing(download);
    HARNESS_CHECK(fabs(CGRectGetMinX([artist convertRect:artist.bounds toView:row]) - CGRectGetMinX([title convertRect:title.bounds toView:row])) < 1);
    [cell prepareForReuse];
    download.hidden = YES;
    e.hidden = NO;
    HARNESS_CHECK(CGAffineTransformIsIdentity(indicator.transform));
    HARNESS_CHECK(!drawn.superview && wrapper.alpha == 1 && e.alpha == 1 && age.alpha == 1 && CGRectEqualToRect(title.frame, original));
    [age removeFromSuperview];
    artist.text = @"The Weeknd, Justice";
    checkTruncatedBadge(cell, row, title, e);
    NSLog(@"[harness] PASS loaded album credit");
    exit(0);
}

@interface AlbumDensityRows : NSObject <UICollectionViewDataSource>
@property (nonatomic) UIViewAutoresizing originalMask;
@property (nonatomic) BOOL originalClip;
@end

@implementation AlbumDensityRows
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 5; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    _TtC12Element_List18CollectionViewCell *cell = [list dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:path];
    cell.rowHeight = 64;
    if (!path.item) {
        self.originalMask = cell.contentView.autoresizingMask;
        self.originalClip = cell.clipsToBounds;
    }
    for (UIView *old in cell.contentView.subviews) [old removeFromSuperview];
    UIView *content = box(cell.contentView, MockRetrievalListStructuredDataView.class, CGRectMake(0, 0, 390, 64), nil);
    UIView *row = box(content, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class, content.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor],
        [content.heightAnchor constraintEqualToConstant:64],
    ]];
    UIView *top = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 10, 230, 18), nil);
    UILabel *title = label(top, top.bounds, @"After Hours", 13, UIColor.whiteColor, @"density.title");
    if (path.item == 3) {
        title.numberOfLines = 2;
        title.text = @"A title\non two lines";
    }
    UIView *sub = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 34, 240, 16), nil);
    label(sub, CGRectMake(18, 0, 220, 16), path.item == 1 ? @"Artist, Guest" : @"Artist", 11, UIColor.whiteColor, @"RetrievalRowElementUI.Subtitle.Label");
    if (!path.item) box(sub, UIView.class, CGRectMake(0, 0, 14, 14), @"Components.UI.ExplicitIcon");
    if (path.item == 2) box(sub, UIView.class, CGRectMake(0, 0, 14, 14), @"Components.UI.DownloadIcon");
    if (path.item == 4) {
        UIView *metadata = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView.class,
                               CGRectMake(16, 34, 16, 16), nil);
        label(metadata, metadata.bounds, @"HD", 11, UIColor.whiteColor, nil);
    }
    box(row, UIControl.class, CGRectMake(326, 8, 48, 48), @"Components.UI.ContextMenuButton-5673WA8EEUSPx1ir26lhGW");
    return cell;
}
@end

static void checkTrackDensity(UIWindow *window) {
    UIView *page = box(window.rootViewController.view, UIView.class, CGRectMake(0, 0, 390, 400), @"CreativeWorkPlatform.CreativeWorkTemplateView");
    page.traitOverrides.displayScale = 3;
    page.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    UIView *wrapper = box(page, _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView.class, page.bounds, nil);
    UICollectionView *list = scrollList(wrapper, 64);
    AlbumDensityRows *source = [AlbumDensityRows new];
    list.dataSource = source;
    [list layoutIfNeeded];
    scrollExpect(list, 0, @[@64, @64, @64, @64, @64], YES);
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    _TtC12Element_List18CollectionViewCell *cell = (id)[list cellForItemAtIndexPath:path];
    UIView *row = cell.contentView.subviews.firstObject.subviews.firstObject;
    UILabel *title = (id)byIdentifier(row, @"density.title-internal");
    UIView *artist = byIdentifier(row, @"RetrievalRowElementUI.Subtitle.Label");
    HARNESS_CHECK(artist.alpha == 1);
    SGRAlbumSetTitle(page, @"After Hours");
    SGRAlbumSetArtist(page, @"Artist");
    layoutWhen(@"album metadata ordinal", ^BOOL {
        [list layoutIfNeeded];
        return numberShown(row) != nil;
    }, ^{
        scrollExpect(list, 0, @[@52, @64, @52, @64, @64], YES);
        UICollectionViewCell *solo = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:2 inSection:0]];
        UIView *download = byIdentifier(solo, @"Components.UI.DownloadIcon");
        CGRect icon = [download convertRect:download.bounds toView:solo];
        HARNESS_CHECK(fabs(CGRectGetMidY(icon) - 26) < 1 && fabs(CGRectGetMaxX(icon) - 322) < 1);
        HARNESS_CHECK(artist.alpha == 0 && cell.contentView.bounds.size.height == 64);
        UIView *menu = byIdentifier(row, @"Components.UI.ContextMenuButton-5673WA8EEUSPx1ir26lhGW");
        UIImageView *(^mountedBadge)(void) = ^UIImageView *{
            UIImageView *badge = nil;
            for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) {
                HARNESS_CHECK(!badge);
                badge = (UIImageView *)v;
            }
            HARNESS_CHECK(badge.image && badge.superview == row && !badge.hidden && badge.alpha > 0);
            return badge;
        };
        HARNESS_CHECK(menu && title);
        void (^centered)(UIView *) = ^(UIView *v) {
            CGRect frame = [v convertRect:v.bounds toView:cell];
            HARNESS_CHECK(CGRectContainsRect(cell.bounds, frame) && fabs(CGRectGetMidY(frame) - 26) < .5);
        };
        for (UIView *v in @[title, mountedBadge(), menu, numberShown(row)]) centered(v);
        HARNESS_CHECK(CGRectGetMaxY([row convertRect:hairlineIn(row).frame toView:cell]) == 52);
        barsSignal(row, YES);
        SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
        barsToggle(YES);
        [cell setNeedsLayout];
        [list layoutIfNeeded];
        HARNESS_CHECK(barsIn(cell));
        centered(barsIn(cell));
        barsToggle(NO);
        [list layoutIfNeeded];
        UICollectionViewLayoutAttributes *attrs = [[list layoutAttributesForItemAtIndexPath:path] copy];
        HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 52);
        HARNESS_CHECK(!cell.layer.needsLayout);
        // A changed source tint invalidates the compact row's snapshot before wrapping.
        UIView *explicitIcon = byIdentifier(row, @"Components.UI.ExplicitIcon");
        HARNESS_CHECK(explicitIcon);
        explicitIcon.tintColor = UIColor.magentaColor;
        title.text = @"Like That (feat. InternationalSuperstars and additional guest vocals)";
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        CGFloat wrappedHeight = [cell preferredLayoutAttributesFittingAttributes:attrs].size.height;
        NSLog(@"[harness] wrapped title: %@, requested height %.2f", NSStringFromCGRect(title.bounds), wrappedHeight);
        HARNESS_CHECK(wrappedHeight > 64 && title.bounds.size.height > 18);
        layoutWhen(@"wrapped album title", ^BOOL {
            [list layoutIfNeeded];
            return cell.bounds.size.height == wrappedHeight;
        }, ^{
            CGRect text = [title convertRect:title.bounds toView:cell];
            HARNESS_CHECK(artist.alpha == 0 && text.size.height > 18 && CGRectContainsRect(cell.bounds, text));
            UIImageView *badge = mountedBadge();
            CGRect mark = [badge convertRect:badge.bounds toView:cell];
            HARNESS_CHECK(explicitIcon.alpha == 0);
            HARNESS_CHECK(CGRectContainsRect(cell.bounds, mark));
            CGFloat first = [@"Like That (feat." sizeWithAttributes:@{NSFontAttributeName:title.font}].width;
            HARNESS_CHECK(fabs(CGRectGetMinX(mark) - CGRectGetMinX(text) - first - 4) < 1 &&
                          fabs(CGRectGetMidY(mark) - CGRectGetMinY(text) - 9) <= .5);
            HARNESS_CHECK(CGRectGetMaxY([row convertRect:hairlineIn(row).frame toView:cell]) == cell.bounds.size.height);
            HARNESS_CHECK(CGRectGetMinY([list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]].frame) == cell.bounds.size.height);
            // On the way back up, UIKit asks a reused cell before its first layout.
            [cell prepareForReuse];
            UICollectionViewLayoutAttributes *returning = [list layoutAttributesForItemAtIndexPath:path];
            HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:returning].size.height == wrappedHeight);
            [cell setNeedsLayout];
            [cell layoutIfNeeded];
            HARNESS_CHECK(title.bounds.size.height == text.size.height && cell.contentView.bounds.size.height == 64);
            HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:returning].size.height == wrappedHeight);
            title.numberOfLines = 2;
            title.text = @"A title\non two lines";
            [cell setNeedsLayout];
        });
        layoutWhen(@"restored two-line height", ^BOOL {
            [list layoutIfNeeded];
            return title.numberOfLines == 2 && cell.bounds.size.height == 64;
        }, ^{
            HARNESS_CHECK(cell.contentView.autoresizingMask == source.originalMask && cell.clipsToBounds == source.originalClip);
            title.numberOfLines = 1;
            title.text = @"After Hours";
            [cell setNeedsLayout];
            layoutWhen(@"compact again", ^BOOL {
                [list layoutIfNeeded];
                HARNESS_CHECK([list cellForItemAtIndexPath:path] == cell);
                return cell.bounds.size.height == 52;
            }, ^{
                UICollectionViewLayoutAttributes *narrow = [attrs copy];
                narrow.size = CGSizeMake(320, 52);
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:narrow].size.height == 64);
                HARNESS_CHECK(cell.contentView.autoresizingMask == source.originalMask && cell.clipsToBounds == source.originalClip);
                cell.frame = CGRectMake(0, 0, 390, 64);
                [cell setNeedsLayout];
                [cell layoutIfNeeded];
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 52);
                [cell sg_setTextSize:UIContentSizeCategoryAccessibilityLarge];
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 64);
                [cell sg_setTextSize:nil];
                [cell setNeedsLayout];
                [cell layoutIfNeeded];
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 52);
                [cell prepareForReuse];
                HARNESS_CHECK(cell.contentView.autoresizingMask == source.originalMask && cell.clipsToBounds == source.originalClip);
                HARNESS_CHECK(artist.alpha == 1 && CGAffineTransformIsIdentity(title.transform));
                [cell.contentView.subviews.firstObject removeFromSuperview];
                cell.rowHeight = 47;
                UIView *footer = box(cell.contentView, MockAlbum_PageImpl20FooterStructuredDataView.class, cell.bounds, nil);
                box(footer, UIView.class, footer.bounds, @"Album.Copyright");
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 63);
                [cell prepareForReuse];
                [footer removeFromSuperview];
                box(cell.contentView, UIView.class, cell.bounds, nil);
                attrs.size = CGSizeMake(320, 52);
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:attrs].size.height == 47);
                HARNESS_CHECK(!cell.contentView.hidden && !cell.clipsToBounds);
                NSLog(@"[harness] PASS loaded album credit hidden ordinals, late credit, compact pitch and reuse");
                exit(0);
            });
        });
    });
}

// B5: with track numbers enabled at launch, Hidden badges, and repeated album artist,
// settling the row must leave unchanged child layouts from re-dirtying cell layout.
static void verifyLoadedCreditHiddenOrdinals(UICollectionViewCell *cell) {
    HARNESS_CHECK(SGFlag(SGRKeyAlbumTrackNumbers, NO));
    cell.traitOverrides.displayScale = 3;
    UIView *row = cell.contentView.subviews.firstObject.subviews.firstObject;
    [cell layoutIfNeeded];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title") removeFromSuperview];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle") removeFromSuperview];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    UIView *top = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 200, 18), nil);
    UILabel *title = label(top, top.bounds, @"Cry For Me", 13, UIColor.whiteColor, nil);
    UIView *sub = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 30, 200, 16), nil);
    UIStackView *badges = (id)box(sub, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView.class, CGRectMake(0, 0, 32, 16), nil);
    badges.distribution = UIStackViewDistributionFillEqually;
    UILabel *artist = label(sub, CGRectMake(32, 0, 168, 16), @"The Weeknd", 11, UIColor.whiteColor, @"RetrievalRowElementUI.Subtitle.Label");
    UIView *wrapper = artist.superview;
    CGRect slot = CGRectMake(0, 0, 14, 14);
    UIView *e = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge.class, slot, nil);
    UIView *age = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge.class, slot, nil);
    [badges addArrangedSubview:e];
    [badges addArrangedSubview:age];
    e.layer.mask = [CALayer layer];
    age.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    Class ordinalClass = NSClassFromString(@"SGROrdinal");
    UILabel *(^mountedOrdinal)(void) = ^UILabel *{
        for (UIView *v in row.subviews) if (ordinalClass && [v isKindOfClass:ordinalClass]) return (UILabel *)v;
        return nil;
    };
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while ((!mountedOrdinal() || !mountedOrdinal().text.length) && deadline.timeIntervalSinceNow > 0) {
        [cell setNeedsLayout];
        [row layoutIfNeeded];
        [cell.superview layoutIfNeeded];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    [cell setNeedsLayout];
    [row layoutIfNeeded];
    [cell.superview layoutIfNeeded];
    UILabel *ordinal = mountedOrdinal();
    HARNESS_CHECK(ordinal && ordinal.text.length > 0 && wrapper.alpha == 0);
    HARNESS_CHECK(fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) - CGRectGetMidY(row.bounds)) < .5);
    HARNESS_CHECK(![cell.layer needsLayout]);
    [row setNeedsLayout];
    [row layoutIfNeeded];
    [sub setNeedsLayout];
    [sub layoutIfNeeded];
    [badges setNeedsLayout];
    [badges layoutIfNeeded];
    HARNESS_CHECK(![cell.layer needsLayout]);
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = age.layer.mask = nil;
    [e removeFromSuperview];
    checkTruncatedBadge(cell, row, title, age);
    checkTrackDensity(cell.window);
}
