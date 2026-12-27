#import "Shared/SongStats/Popular.h"
#import "Shared/SongStats/SongPage.h"
#import "Shared/SongStats/StreamLabel.h"
#import "Shared/TrackColors/TrackInk.h"

@interface CreativeWorkFixture : UIViewController
@property (nonatomic, copy) NSString *spt_pageURI;
@end
@implementation CreativeWorkFixture @end

@interface SGSongFixture : UIView
- (void)setDimmed:(BOOL)dimmed;
- (void)setPlaylistEnabled:(BOOL)enabled;
- (void)setRank:(NSInteger)rank preview:(BOOL)preview;
- (void)setFooter;
- (void)setSearch;
- (void)setSearchEntity;
@end

@interface SGMainSERPFixture : UIView
- (void)setAlbum;
- (void)setEpisode;
- (void)setVersions;
@end

@interface SGSwipeFixture : UIView
@property (nonatomic, readonly) UIView *contentView;
@end

@interface SGListRowFixture : UIView
@property (nonatomic, strong) UIView *subtitleView, *trailingSlotContainerView;
@end

static UILabel *streamLine(UIView *row, NSString *count) {
    return (id)SGFirstView(row, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text containsString:count];
    });
}

static void checkSearchStreams(void) {
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 64)];
    container.traitOverrides.displayScale = 2;
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:container.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    [container addSubview:list];
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:container.bounds];
    [list addSubview:cell];
    SGSwipeFixture *swipe = [[SGSwipeFixture alloc] initWithFrame:cell.bounds];
    swipe.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    [cell.contentView addSubview:swipe];
    UIView *host = swipe.contentView;
    host.frame = swipe.bounds;
    [swipe addSubview:host];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(76, 12, 160, 19)];
    title.text = @"Starboy";
    UILabel *credit = [[UILabel alloc] initWithFrame:CGRectMake(92, 32, 170, 16)];
    credit.font = [UIFont systemFontOfSize:13];
    credit.numberOfLines = 0;
    title.accessibilityIdentifier = credit.accessibilityIdentifier = @"Encore.Label-internal";
    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(76, 33, 12, 12)];
    badge.accessibilityIdentifier = @"Components.UI.19andOverIcon";
    badge.text = @"19";
    UIButton *menu = [[UIButton alloc] initWithFrame:CGRectMake(302, 10, 42, 44)];
    UIView *save = [[UIView alloc] initWithFrame:CGRectMake(344, 8, 44, 48)];
    save.accessibilityIdentifier = @"Components.TrackRowSearch.SaveButton";
    for (UIView *view in @[badge, credit, title, menu, save]) [host addSubview:view];
    container.accessibilityIdentifier = @"AutocompleteSERPViewController";
    credit.text = @"곡 · The Weeknd, Daft Punk";
    SGShowStreams(SGSearchStreamRow(cell), @"4,205,605,123");
    UILabel *line = streamLine(host, @"4,205,605,123");
    expect(line && [line.text hasSuffix:@"곡 · The Weeknd, Daft Punk"] && title.alpha && badge.alpha &&
           CGRectGetMinX(line.frame) > CGRectGetMaxX(badge.frame) && CGRectGetMaxX(line.frame) < CGRectGetMinX(menu.frame),
           @"autocomplete uses the unnamed credit in the swipe content, not the title or age icon");
    container.accessibilityIdentifier = @"FilterSERPViewController";
    credit.text = @"Taylor Swift";
    credit.frame = CGRectMake(76, 32, 70, 16);
    SGShowStreams(SGSearchStreamRow(cell), @"1,234,567,890");
    line = streamLine(host, @"1,234,567,890");
    expect([line.text hasSuffix:@"Taylor Swift"] && !CGRectIntersectsRect(line.frame, save.frame) &&
           !streamLine(host, @"4,205,605,123"), @"filtered song updates a reused Search row and keeps Save clear");
    UIView *column = [[UIView alloc] initWithFrame:host.bounds];
    [host addSubview:column];
    [column addSubview:title];
    [column addSubview:credit];
    column.alpha = 0;
    title.text = @"Vai no Trem";
    title.textColor = UIColor.greenColor;
    credit.text = @"Música · Michele Andrade, Banda Grafith";
    UILabel *largeTitle = [[UILabel alloc] initWithFrame:CGRectMake(92, 9, 200, 23)];
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(92, 32, 200, 19)];
    largeTitle.text = title.text;
    NSTextAttachment *explicitBadge = [NSTextAttachment textAttachmentWithImage:[UIImage systemImageNamed:@"e.square.fill"]];
    NSMutableAttributedString *rich = [[NSAttributedString attributedStringWithAttachment:explicitBadge] mutableCopy];
    [rich appendAttributedString:[[NSAttributedString alloc] initWithString:[@" " stringByAppendingString:credit.text]]];
    subtitle.attributedText = rich;
    subtitle.font = [UIFont systemFontOfSize:14];
    subtitle.textColor = UIColor.lightGrayColor;
    [host addSubview:largeTitle];
    [host addSubview:subtitle];
    SGShowStreams(SGSearchStreamRow(cell), @"948.316");
    subtitle.textColor = UIColor.grayColor;
    SGShowStreams(SGSearchStreamRow(cell), @"948.317");
    line = streamLine(host, @"948.317");
    NSRange badgeRange = [line.text rangeOfString:@"\uFFFC"];
    expect(badgeRange.location == @"▶︎ 948.317 · ".length &&
           [line.attributedText attribute:NSAttachmentAttributeName atIndex:badgeRange.location effectiveRange:NULL] == explicitBadge &&
           [line.text hasSuffix:@" Música · Michele Andrade, Banda Grafith"] &&
           [line.font isEqual:subtitle.font] && [line.textColor isEqual:UIColor.grayColor] &&
           line.textAlignment == NSTextAlignmentLeft && line.lineBreakMode == NSLineBreakByTruncatingTail,
           @"the explicit card badge follows the count and retains subtitle styling on refresh");
    subtitle.attributedText = [[NSAttributedString alloc] initWithString:credit.text];
    SGShowStreams(SGSearchStreamRow(cell), @"948.317");
    line = streamLine(host, @"948.317");
    expect([line.text isEqual:@"▶︎ 948.317 · Música · Michele Andrade, Banda Grafith"] &&
           ![line.attributedText attribute:NSAttachmentAttributeName atIndex:badgeRange.location effectiveRange:NULL] &&
           !CGRectIntersectsRect(line.frame, largeTitle.frame) && largeTitle.alpha && !subtitle.alpha,
           @"playing top result keeps the count on the visible card credit, clear of the title");
    [largeTitle removeFromSuperview];
    [subtitle removeFromSuperview];
    column.alpha = 1;
    SGShowStreams(swipe, @"948.317");
    line = streamLine(host, @"948.317");
    expect(line && !credit.alpha && subtitle.alpha && title.alpha && [title.textColor isEqual:UIColor.greenColor],
           @"releasing the top card returns the count to the native credit without changing playback ink");
    SGShowStreams(swipe, nil);
    expect(credit.alpha == 1 && !line.superview, @"Search detachment restores the original credit");

    UILabel *eyebrow = [[UILabel alloc] initWithFrame:CGRectMake(76, 0, 160, 14)];
    eyebrow.font = [UIFont systemFontOfSize:12];
    eyebrow.text = @"가사 일치";
    [host addSubview:eyebrow];
    title.frame = CGRectMake(76, 15, 200, 19);
    title.attributedText = [[NSAttributedString alloc] initWithString:@"Aquecimento"
        attributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:16]}];
    credit.text = @"곡 · Pop Andrade";
    credit.frame = CGRectMake(92, 35, 170, 16);
    badge.frame = CGRectMake(76, 37, 12, 12);
    SGShowStreams(SGSearchStreamRow(cell), @"4,607,185");
    line = streamLine(host, @"4,607,185");
    expect([line.text isEqual:@"▶︎ 4,607,185 · 곡 · Pop Andrade"] && eyebrow.alpha && title.alpha && !credit.alpha &&
           badge.alpha && CGRectGetMinX(line.frame) > CGRectGetMaxX(badge.frame) &&
           CGRectGetMinY(line.frame) == CGRectGetMinY(credit.frame) && CGRectGetMaxX(line.frame) < CGRectGetMinX(menu.frame) &&
           !CGRectIntersectsRect(line.frame, save.frame) && line.intrinsicContentSize.width <= line.bounds.size.width,
           @"lyrics match leaves the header and title visible and fits the credit between 19 and the actions");
    badge.hidden = YES;
    UIFont *smallFont = eyebrow.font;
    eyebrow.font = title.font;
    credit.frame = CGRectMake(76, 35, 170, 16);
    SGShowStreams(swipe, @"4,607,186");
    line = streamLine(host, @"4,607,186");
    expect([line.text isEqual:@"▶︎ 4,607,186 · 곡 · Pop Andrade"] && eyebrow.alpha && title.alpha && !credit.alpha &&
           CGRectGetMinY(line.frame) == CGRectGetMinY(credit.frame) &&
           CGRectGetMinX(line.frame) == CGRectGetMinX(credit.frame) && CGRectGetMaxX(line.frame) < CGRectGetMinX(menu.frame) &&
           !CGRectIntersectsRect(line.frame, title.frame) && !streamLine(host, @"4,607,185"),
           @"equal-sized lyrics eyebrow and title stay visible above the unbadged count");
    eyebrow.font = smallFont;
    UILabel *caption = [[UILabel alloc] initWithFrame:CGRectMake(76, 52, 200, 12)];
    caption.font = eyebrow.font;
    caption.text = @"Vai no Trem…";
    [host addSubview:caption];
    SGShowStreams(swipe, @"4,607,187");
    line = streamLine(host, @"4,607,187");
    expect([line.text hasSuffix:@"곡 · Pop Andrade"] && caption.alpha && !CGRectIntersectsRect(line.frame, caption.frame),
           @"a later caption does not take the credit's count");
    caption.hidden = eyebrow.hidden = YES;
    title.font = credit.font;
    SGShowStreams(swipe, @"4,607,188");
    line = streamLine(host, @"4,607,188");
    expect([line.text hasSuffix:@"곡 · Pop Andrade"] && title.alpha && !credit.alpha,
           @"two equal-sized lines still place the count on the second line");
    credit.hidden = YES;
    SGShowStreams(swipe, @"4,607,189");
    expect(!line.superview && credit.alpha && title.alpha && !streamLine(host, @"4,607,189"),
           @"reuse as a title-only result detaches the count and restores the credit");
    swipe.accessibilityIdentifier = @"Components.UI.TrackRowSearchOffline";
    expect(!SGSearchStreamRow(cell), @"offline rows do not match the online track identifier");

    SGMainSERPFixture *result = [SGMainSERPFixture new];
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton-3333333333333333333333";
    [result addSubview:menu];
    expect([[SGSongRow searchTrack:result] isEqual:@"spotify:track:2222222222222222222222"],
           @"main and filtered Search unwrap the ranked item’s track entity");
    [result setAlbum];
    expect(![SGSongRow searchTrack:result], @"album is not a Search track");
    [result setEpisode];
    expect(![SGSongRow searchTrack:result], @"episode is not a Search track");
    [result setVersions];
    expect(![SGSongRow searchTrack:result], @"grouped versions cannot supply a single track");
}

static CGRect songFrame(UIView *parent, BOOL rtl, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    return CGRectMake(rtl ? CGRectGetWidth(parent.bounds) - x - width : x, y, width, height);
}

static void checkShortCredit(BOOL rtl) {
    SGListRowFixture *row = [[SGListRowFixture alloc] initWithFrame:CGRectMake(0, 0, 390, 64)];
    row.traitOverrides.displayScale = 3;
    row.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    row.accessibilityIdentifier = @"Encore.ListRow";
    UIView *stack = [[UIView alloc] initWithFrame:songFrame(row, rtl, 16, 8, 374, 48)];
    stack.accessibilityIdentifier = @"Encore.StackView";
    [row addSubview:stack];
    UIView *content = [[UIView alloc] initWithFrame:songFrame(stack, rtl, 60, 0, 97.333, 48)];
    [stack addSubview:content];
    UILabel *credit = [[UILabel alloc] initWithFrame:songFrame(content, rtl, 0, 24, 75, 16)];
    credit.font = [UIFont systemFontOfSize:13];
    credit.text = @"The Weeknd";
    credit.accessibilityIdentifier = @"TrackRowElement.Subtitle";
    row.subtitleView = credit;
    [content addSubview:credit];
    UIView *trailing = [[UIView alloc] initWithFrame:songFrame(stack, rtl, 157.333, 0, 216.667, 48)];
    trailing.accessibilityIdentifier = @"TrackRowElement.Trailing";
    row.trailingSlotContainerView = trailing;
    [stack addSubview:trailing];
    UIView *spacer = [[UIView alloc] initWithFrame:songFrame(trailing, rtl, 0, 24, 164.667, 0)];
    UIView *primary = [[UIView alloc] initWithFrame:songFrame(trailing, rtl, 168.667, 0, 48, 48)];
    primary.accessibilityIdentifier = @"TrackRowElement.Trailing.PrimaryAction";
    UIButton *menu = [[UIButton alloc] initWithFrame:songFrame(primary, rtl, 8, 0, 40, 48)];
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
    [primary addSubview:menu];
    UIView *secondary = [[UIView alloc] initWithFrame:songFrame(trailing, rtl, 128.667, 0, 40, 48)];
    secondary.accessibilityIdentifier = @"TrackRowElement.Trailing.SecondaryAction";
    UIImageView *saved = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    saved.frame = CGRectMake(12, 16, 16, 16);
    [secondary addSubview:saved];
    secondary.hidden = YES;
    for (UIView *view in @[spacer, secondary, primary]) [trailing addSubview:view];
    SGShowStreams(row, @"5,729,067,795");
    UILabel *line = streamLine(row, @"5,729,067,795");
    expect([line.text hasSuffix:@"The Weeknd"] && CGRectGetWidth(line.frame) >= line.intrinsicContentSize.width &&
           fabs(CGRectGetWidth(line.frame) - 260) < 0.001 && !CGRectIntersectsRect(line.frame, SGFrameIn(primary, row)),
           @"the entire short credit fits through the trailing spacer up to the menu action");
    spacer.frame = songFrame(trailing, rtl, 0, 24, 124.667, 0);
    secondary.hidden = NO;
    SGShowStreams(row, @"5,729,067,795");
    expect(line.superview && fabs(CGRectGetWidth(line.frame) - 220) < 0.001 &&
           !CGRectIntersectsRect(line.frame, SGFrameIn(secondary, row)),
           @"revealing the saved action shortens the credit without overlapping the checkmark");
}

static void checkCreditObstacles(BOOL rtl) {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 64)];
    row.traitOverrides.displayScale = 2;
    row.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UILabel *title = [[UILabel alloc] initWithFrame:songFrame(row, rtl, 76, 10, 150, 19)];
    title.text = @"Passionfruit";
    UILabel *credit = [[UILabel alloc] initWithFrame:songFrame(row, rtl, 108, 32, 42, 16)];
    credit.font = [UIFont systemFontOfSize:13];
    credit.text = @"Drake";
    UILabel *age = [[UILabel alloc] initWithFrame:songFrame(row, rtl, 92, 32, 12, 16)];
    age.accessibilityIdentifier = @"Components.UI.19andOverIcon";
    age.text = @"19";
    UIImageView *download = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"]];
    download.frame = songFrame(row, rtl, 76, 32, 12, 16);
    UIImageView *placeholder = [[UIImageView alloc] initWithFrame:songFrame(row, rtl, 150, 32, 60, 16)];
    UIImageView *saved = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    saved.frame = songFrame(row, rtl, 300, 24, 18, 18);
    UIView *add = [[UIView alloc] initWithFrame:songFrame(row, rtl, 320, 8, 32, 48)];
    add.accessibilityIdentifier = @"Components.UI.AddToButton";
    UIButton *menu = [[UIButton alloc] initWithFrame:songFrame(row, rtl, 352, 8, 38, 48)];
    for (UIView *v in @[title, age, download, credit, placeholder, saved, add, menu]) [row addSubview:v];
    for (NSString *identifier in @[@"Track.Row", @"Components.UI.RetrievalRowElementUI_Loaded", @"Components.UI.TrackRowSearch"]) {
        row.accessibilityIdentifier = identifier;
        credit.accessibilityIdentifier = [identifier isEqual:@"Track.Row"] ? @"Track.Row.Content.Subtitle" :
            [identifier isEqual:@"Components.UI.TrackRowSearch"] ? @"Encore.Label-internal" : @"RetrievalRowElementUI.Subtitle.Label";
        SGShowStreams(row, @"2,123,456,789");
        UILabel *line = streamLine(row, @"2,123,456,789");
        expect([line.text hasSuffix:@"Drake"] && CGRectGetWidth(line.frame) == 186 &&
               !CGRectIntersectsRect(line.frame, age.frame) && !CGRectIntersectsRect(line.frame, download.frame) &&
               !CGRectIntersectsRect(line.frame, saved.frame) && !CGRectIntersectsRect(line.frame, add.frame) &&
               !CGRectIntersectsRect(line.frame, menu.frame), @"credit clears download, age, saved, add and menu but not an empty image");
        SGShowStreams(row, nil);
    }
    saved.image = nil;
    SGShowStreams(row, @"2,123,456,789");
    expect(CGRectGetWidth(streamLine(row, @"2,123,456,789").frame) == 206, @"Add remains protected after the checkmark disappears");
}

static NSData *creditPixels(UILabel *line) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 2;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:line.bounds.size format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [line drawTextInRect:line.bounds];
    }];
    return CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(image.CGImage)));
}

static void checkStreamInk(void) {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 360, 60)];
    row.traitOverrides.displayScale = 2;
    row.accessibilityIdentifier = @"Track.Row";
    UILabel *credit = [[UILabel alloc] initWithFrame:CGRectMake(16, 30, 230, 20)];
    credit.text = @"Artist";
    credit.accessibilityIdentifier = @"Track.Row.Content.Subtitle";
    credit.alpha = 0.75;
    credit.textColor = [UIColor.grayColor colorWithAlphaComponent:0.5];
    [row addSubview:credit];
    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(0, 30, 12, 20)];
    badge.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
    badge.text = @"E";
    [row addSubview:badge];
    NSData *badgePixels = creditPixels(badge);
    for (UIColor *ink in @[UIColor.redColor, UIColor.blueColor]) {
        SGSetTrackInk(row, nil, nil, credit, ink);
        SGShowStreams(row, @"123");
        UILabel *line = streamLine(row, @"123");
        expect(line && line.alpha == 0.75 && !credit.alpha, @"stream line retains the source opacity");
        UILabel *reference = [[UILabel alloc] initWithFrame:line.bounds];
        reference.textAlignment = NSTextAlignmentLeft;
        reference.font = credit.font;
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"▶︎ 123 · "
            attributes:@{NSForegroundColorAttributeName:credit.textColor}];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"Artist"
            attributes:@{NSForegroundColorAttributeName:ink}]];
        reference.attributedText = text;
        expect([creditPixels(line) isEqual:creditPixels(reference)] && [badgePixels isEqual:creditPixels(badge)],
               @"late and refreshed streams color the artist only, leaving count and badge untouched");
    }
    SGClearTrackInk(row);
    SGShowStreams(row, @"123");
    UILabel *line = streamLine(row, @"123");
    UILabel *plain = [[UILabel alloc] initWithFrame:line.bounds];
    plain.textAlignment = NSTextAlignmentLeft;
    plain.font = credit.font;
    plain.textColor = credit.textColor;
    plain.text = @"▶︎ 123 · Artist";
    expect([creditPixels(line) isEqual:creditPixels(plain)], @"clearing custom ink restores plain stream text");
    SGSetTrackInk(row, nil, nil, credit, UIColor.greenColor);
    credit.enabled = NO;
    SGShowStreams(row, @"123");
    expect([creditPixels(line) isEqual:creditPixels(plain)], @"disabled credits retain native ink even with a count");
    credit.enabled = YES;
    SGShowStreams(row, @"123");
    SGShowStreams(row, nil);
    SGClearTrackInk(row);
    expect(!line.superview && credit.alpha == 0.75 && [creditPixels(line) isEqual:creditPixels(plain)],
           @"reuse removes stream ink and restores the original artist");
}

static void checkSongStats(UIWindowScene *scene) {
    checkStreamInk();
    checkSearchStreams();
    for (int rtl = 0; rtl <= 1; rtl++) {
        checkShortCredit(rtl);
        checkCreditObstacles(rtl);
    }
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    CreativeWorkFixture *page = [CreativeWorkFixture new];
    window.rootViewController = page;
    [window makeKeyAndVisible];
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 390, 64)];
    [window.rootViewController.view addSubview:cell];
    page.view.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIView *retrieval = [[UIView alloc] initWithFrame:cell.bounds];
    retrieval.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    UIButton *options = [UIButton new];
    options.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789012345678901";
    [retrieval addSubview:options];
    [cell.contentView addSubview:retrieval];
    expect(!SGAlbumStreamRow(cell, NULL), @"unidentified creative work cannot supply a song");
    page.spt_pageURI = @"spotify:album:0123456789012345678901";
    NSString *album = nil;
    expect(SGAlbumStreamRow(cell, &album) == retrieval && [album isEqual:@"spotify:album:0123456789012345678901"], @"album admits the track row");
    page.spt_pageURI = @"spotify:show:0123456789012345678901";
    expect(!SGAlbumStreamRow(cell, NULL), @"show excludes the same retrieval row and menu ID");
    page.spt_pageURI = @"spotify:episode:0123456789012345678901";
    expect(!SGAlbumStreamRow(cell, NULL), @"episode excludes a reusable song row");
    [retrieval removeFromSuperview];
    SGSongFixture *fixture = [SGSongFixture new];
    expect(!SGPopularSongIn(fixture).rank, @"release is not a ranked song");
    [fixture setDimmed:YES];
    expect([SGSongRow albumTrackDisabled:fixture], @"a dimmed album item is unavailable");
    [fixture setDimmed:NO];
    expect(![SGSongRow albumTrackDisabled:fixture], @"a reused active album item can be colored");
    BOOL disabled = NO;
    [fixture setPlaylistEnabled:NO];
    expect([SGLikedTracks renderedTrackIn:fixture disabled:&disabled] && disabled, @"a disabled playlist item retains its identity without custom ink");
    [fixture setPlaylistEnabled:YES];
    expect([SGLikedTracks renderedTrackIn:fixture disabled:&disabled] && !disabled, @"a playable playlist item without play state is enabled");
    [fixture setSearch];
    expect([[SGSongRow searchTrack:fixture] isEqual:@"spotify:track:0123456789012345678901"], @"search model URI");
    [fixture setSearchEntity];
    expect([SGLikedValidTrack([SGSongRow searchTrack:fixture]) isEqual:@"spotify:track:1111111111111111111111"],
           @"autocomplete reads the first-step entity URI without query context");
    [fixture setRank:4 preview:NO];
    SGPopularSong track = SGPopularSongIn(fixture);
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(92, 32, 200, 20)];
    subtitle.font = [UIFont systemFontOfSize:12];
    subtitle.text = @"1,235,580";
    subtitle.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label";
    [cell.contentView addSubview:subtitle];
    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(72, 32, 16, 16)];
    [cell.contentView addSubview:badge];
    SGPopularLayout(cell, track, 0, YES);
    expect(subtitle.alpha == 0 && !subtitle.hidden && badge.alpha == 1, @"hide only the built-in count, preserving stack layout");
    SGPopularReset(cell);
    expect(subtitle.alpha == 1, @"reuse restores the count");
    UICollectionViewLayoutAttributes *attributes = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:row(3)];
    attributes.size = CGSizeMake(390, 64);
    SGPopularFit(cell, track, 3, attributes);
    expect(!attributes.size.height && cell.contentView.hidden && cell.contentView.bounds.size.height == 64 &&
           cell.accessibilityElementsHidden, @"row beyond requested limit keeps its natural constraints");
    attributes.size = CGSizeMake(390, 64);
    SGPopularFit(cell, track, 4, attributes);
    expect(attributes.size.height == 64 && !cell.contentView.hidden && !cell.accessibilityElementsHidden, @"limit is inclusive");
    [fixture setRank:6 preview:YES];
    SGPopularSong preview = SGPopularSongIn(fixture);
    UIButton *more = [[UIButton alloc] initWithFrame:CGRectMake(140, 40, 100, 24)];
    more.accessibilityIdentifier = @"Components.UI.ListSectionFooter.Button";
    __block BOOL expanded = NO;
    [more addAction:[UIAction actionWithHandler:^(UIAction *action) { expanded = YES; }]
        forControlEvents:UIControlEventPrimaryActionTriggered];
    [cell.contentView addSubview:more];
    SGPopularFit(cell, preview, 0, attributes);
    SGPopularLayout(cell, preview, 0, NO);
    expect(!expanded && !cell.contentView.hidden && attributes.size.height == 64, @"native footer preserved by default");
    SGPopularFit(cell, preview, 5, attributes);
    expect(!attributes.size.height, @"fixed five removes the faded preview and its button");
    SGPopularReset(cell);
    SGPopularLayout(cell, preview, 8, NO);
    waitFor(^BOOL { return expanded; }, @"native sixth-track button expanded");
    [fixture setFooter];
    attributes.size = CGSizeMake(390, 44);
    SGPopularFit(cell, SGPopularSongIn(fixture), 8, attributes);
    expect(!attributes.size.height, @"fixed expanded limit removes Show less");
    SGPopularReset(cell);
    [more removeFromSuperview];
    UIButton *menu = [[UIButton alloc] initWithFrame:CGRectMake(304, 8, 44, 48)];
    [cell.contentView addSubview:menu];
    subtitle.text = @"A long artist name with several featured artists";
    subtitle.accessibilityIdentifier = @"Track.Row.Content.Subtitle";
    SGShowStreams(cell.contentView, @"1,235,580");
    UILabel *combined = streamLine(cell.contentView, @"1,235,580");
    expect(combined && [combined.text containsString:@"A long artist"] &&
           CGRectGetMaxX(combined.frame) < CGRectGetMinX(menu.frame) && CGRectGetMinX(combined.frame) > CGRectGetMaxX(badge.frame) &&
           !combined.userInteractionEnabled && combined.lineBreakMode == NSLineBreakByTruncatingTail,
           @"formatted credit clears its badge and menu with a trailing ellipsis");
    SGShowStreams(cell.contentView, nil);
    expect(!combined.superview && subtitle.alpha == 1, @"stock credit restored on reuse");
    window.hidden = YES;
}
