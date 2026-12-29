static const CGFloat kCover = 48, kCardCover = 120;
static const CGFloat kCoverTop = 4, kCoverBottom = 16, kAfterLine = 8;
static const CGFloat kLargeCardHeight = kCoverTop + kCardCover + kCoverBottom + kAfterLine;
static const CGFloat kColumnGap = 12, kButtonSide = 40, kButtonGap = 8, kDots = 18;
static const CGFloat kPlayWidth = 112, kPlayInset = 14, kTextGap = 8;
static const CGFloat kTallestRow = 70, kRowMargin = 16;
static const NSTimeInterval kTypingRest = 0.4;
static char kGlassKey;

@interface SGRSearchResultAlbum : NSObject
+ (NSArray<NSString *> *)albumIn:(UIView *)element;
+ (NSArray<NSString *> *)resultIn:(UIView *)element;
@end

static BOOL activateView(UIView *view) {
    if (!view) return NO;
    if ([view isKindOfClass:UIControl.class]) {
        [(UIControl *)view sendActionsForControlEvents:UIControlEventTouchUpInside];
        return YES;
    }
    return [view accessibilityActivate];
}

static SGRRestingCover *albumOf(UICollectionViewCell *cell) {
    UIView *element = partsIn(cell).element;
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

static BOOL isSongURI(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:episode:"];
}

static BOOL canPlayURI(NSString *uri) {
    NSArray<NSString *> *parts = [uri componentsSeparatedByString:@":"];
    return parts.count > 2 && [@[@"track", @"album", @"artist", @"playlist", @"show", @"episode"] containsObject:parts[parts.count - 2]];
}

static UIFont *searchFont(UIFontTextStyle style, UIFontWeight weight) {
    UIFont *font = [UIFont preferredFontForTextStyle:style];
    UITraitCollection *limit = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryExtraExtraLarge];
    CGFloat maximum = [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:limit].pointSize;
    return [UIFont systemFontOfSize:MIN(font.pointSize, maximum) weight:weight];
}

static UIFont *playFont(void) {
    return searchFont(UIFontTextStyleHeadline, UIFontWeightSemibold);
}

@interface SGRSearchPlay : UIButton <SGPlayerStateObserver>
@property (nonatomic, copy) NSString *uri;
@property (nonatomic) BOOL compact;
- (void)draw;
- (CGFloat)wordWidth;
- (BOOL)isCurrent:(SPTPlayerState *)state;
@end

@implementation SGRSearchPlay {
    BOOL _playing, _drawn, _drawnCompact;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    SGAddPlayerStateObserver(self);
    return self;
}

- (BOOL)isCurrent:(SPTPlayerState *)state {
    NSString *uri = self.uri, *artist = @"spotify:artist:";
    NSString *now = SGURIString(isSongURI(uri) ? state.track.URI : state.contextURI);
    if (!now || !uri) return NO;
    return [now isEqualToString:uri] || ([uri hasPrefix:artist] && [now hasSuffix:[@"artist_" stringByAppendingString:[uri substringFromIndex:artist.length]]]);
}

- (void)draw {
    SPTPlayerState *state = SGPlayerState();
    BOOL playing = !state.isPaused && [self isCurrent:state];
    if (_drawn && playing == _playing && _compact == _drawnCompact) return;
    _drawn = YES;
    _playing = playing;
    _drawnCompact = _compact;
    NSString *word = playing ? SGL(@"search.top_card.pause", @"Pause") : SGL(@"search.top_card.play", @"Play");
    UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.baseBackgroundColor = UIColor.whiteColor;
    look.baseForegroundColor = UIColor.blackColor;
    look.contentInsets = _compact ? NSDirectionalEdgeInsetsZero : NSDirectionalEdgeInsetsMake(0, kPlayInset, 0, kPlayInset);
    look.image = [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"];
    look.imagePadding = _compact ? 0 : 8;
    look.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold];
    look.title = _compact ? nil : word;
    UIFont *font = playFont();
    look.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attributes) {
        NSMutableDictionary *own = [attributes mutableCopy];
        own[NSFontAttributeName] = font;
        return own;
    };
    self.configuration = look;
    self.accessibilityLabel = word;
}

- (CGFloat)wordWidth {
    NSDictionary *font = @{NSFontAttributeName: playFont()};
    CGFloat word = MAX([SGL(@"search.top_card.play", @"Play") sizeWithAttributes:font].width,
                       [SGL(@"search.top_card.pause", @"Pause") sizeWithAttributes:font].width);
    return ceil(word) + 2 * kPlayInset + 8 + 18;
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self draw]; }

@end

@interface SGRSearchResultElement : UIAccessibilityElement
@property (nonatomic, weak) UIView *row;
@property (nonatomic, copy) void (^open)(void);
@end

@implementation SGRSearchResultElement
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityLabel { return self.row.accessibilityLabel; }
- (NSString *)accessibilityValue { return self.row.accessibilityValue; }
- (NSString *)accessibilityHint { return self.row.accessibilityHint; }
- (UIAccessibilityTraits)accessibilityTraits { return self.row.accessibilityTraits; }
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions { return self.row.accessibilityCustomActions; }
- (BOOL)accessibilityActivate {
    if (self.open) self.open();
    return YES;
}
@end

static void readResult(SGRSearchCard *card, UICollectionViewCell *cell);

@implementation SGRSearchCard

- (void)nameAdd {
    UIButton *add = _add;
    if (!add || (add.accessibilityLabel && ![add.accessibilityLabel isEqualToString:_addName])) return;
    _addName = add.isSelected ? SGL(@"search.top_card.saved", @"Saved") : SGL(@"search.top_card.add", @"Add");
    if (![add.accessibilityLabel isEqualToString:_addName]) add.accessibilityLabel = _addName;
}

- (void)unnameAdd {
    if (_addName && [_add.accessibilityLabel isEqualToString:_addName]) _add.accessibilityLabel = nil;
    _addName = nil;
}

- (NSArray *)elements {
    UICollectionViewCell *cell = [self.superview isKindOfClass:UICollectionViewCell.class] ? (UICollectionViewCell *)self.superview : nil;
    UIView *row = SGFirstView(cell.contentView, ^BOOL(UIView *v) { return v.isAccessibilityElement; });
    if (!row || !_play.superview) return nil;
    if (!_element) {
        _element = [[SGRSearchResultElement alloc] initWithAccessibilityContainer:cell];
        __weak SGRSearchCard *weakSelf = self;
        _element.open = ^{ [weakSelf tapped]; };
    }
    _element.row = row;
    _element.accessibilityFrameInContainerSpace = CGRectMake(0, 0, cell.bounds.size.width, kCoverTop + kCardCover - kButtonSide - kTextGap / 2);
    [self nameAdd];
    NSMutableArray *elements = [NSMutableArray arrayWithObject:_element];
    UIView *follow = _followHolder.superview ? _followCircle : _plainFollow;
    for (UIView *button in @[_play, follow ?: NSNull.null, _add ?: NSNull.null, _more ?: NSNull.null]) {
        if ([button isKindOfClass:UIView.class] && SGShownUnder(button, cell)) [elements addObject:button];
    }
    return elements;
}

- (UIControl *)rowControl {
    UICollectionViewCell *cell = [self.superview isKindOfClass:UICollectionViewCell.class] ? (UICollectionViewCell *)self.superview : nil;
    return (UIControl *)SGFirstView(cell.contentView, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; });
}

- (void)tapped {
    UICollectionViewCell *cell = [self.superview isKindOfClass:UICollectionViewCell.class] ? (UICollectionViewCell *)self.superview : nil;
    UIView *row = partsIn(cell).row;
    if (row && [row accessibilityActivate]) return;
    activateView([self rowControl]);
}

- (void)held:(UILongPressGestureRecognizer *)hold {
    UIView *more = _more;
    if (hold.state != UIGestureRecognizerStateBegan) return;
    [self rowControl].highlighted = NO;
    if (!more) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    UIButton *front = (UIButton *)SGFirstView(more, ^BOOL(UIView *v) {
        return v != more && [v isKindOfClass:UIButton.class] && ((UIButton *)v).showsMenuAsPrimaryAction;
    });
    if (@available(iOS 17.4, *)) {
        if (front) {
            [front performPrimaryAction];
            return;
        }
    }
    activateView(more);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    UICollectionViewCell *cell = [self.superview isKindOfClass:UICollectionViewCell.class] ? (UICollectionViewCell *)self.superview : nil;
    UIView *content = cell.contentView, *row = [self rowControl];
    for (UIView *v = touch.view; v && v != cell; v = v.superview) {
        if (v != row && [v isKindOfClass:UIControl.class]) return NO;
    }
    return ![touch.view isDescendantOfView:content] || (recognizer == _hold && isSongURI(_play.uri));
}

- (void)makeFollowFor:(NSString *)uri {
    if ([uri isEqualToString:_followed]) return;
    _followed = [uri copy];
    [_followHolder removeFromSuperview];
    _followHolder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, SGRActionHeight, SGRActionHeight)];
    _followHolder.transform = CGAffineTransformMakeScale(kButtonSide / SGRActionHeight, kButtonSide / SGRActionHeight);
    _followCircle = [[SGRMirrorButton alloc] initWithFrame:_followHolder.bounds];
    [_followCircle setFlat:YES];
    _followCircle.stateOffSymbol = @"person.badge.plus";
    _followCircle.stateOnSymbol = @"person.fill.checkmark";
    __weak SGRSearchCard *weakSelf = self;
    _followCircle.readState = ^BOOL(BOOL *on) { return [weakSelf readFollowing:on]; };
    [_followHolder addSubview:_followCircle];
}

- (BOOL)readFollowing:(BOOL *)on {
    __weak SGRSearchCard *weakSelf = self;
    return SGArtistFollowing(_followCircle, _followed, on, ^{ [weakSelf feedFollow]; });
}

- (void)feedFollow {
    if (_followCircle.source) [_followCircle feedFrom:_followCircle.source];
}

- (NSArray<NSString *> *)resultInCell:(UICollectionViewCell *)cell {
    UIView *element = partsIn(cell).element;
    return element ? [SGRSearchResultAlbum resultIn:element] : nil;
}

- (void)playTapped {
    UICollectionViewCell *cell = [self.superview isKindOfClass:UICollectionViewCell.class] ? (UICollectionViewCell *)self.superview : nil;
    readResult(self, cell);
    NSString *uri = _play.uri;
    SPTPlayerState *state = SGPlayerState();
    id<SPTPlayer> player = SGPlayer();
    if ([_play isCurrent:state]) {
        if (state.isPaused) [player resume:nil];
        else [player pause:nil];
    } else if (!uri || isSongURI(uri) || !SGPlayContext(uri)) {
        [self tapped];
    }
}

@end

static NSString *textOf(UIView *view) {
    if (![view.accessibilityIdentifier isEqualToString:@"Encore.Label"]) return nil;
    for (UIView *sub in view.subviews) {
        NSString *text = [sub isKindOfClass:UILabel.class] ? ((UILabel *)sub).text : nil;
        text = [[text stringByReplacingOccurrencesOfString:@"\uFFFC " withString:@""] stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@""];
        if (text.length) return text;
    }
    return nil;
}

static NSString *largeAddress(NSString *picture) {
    if ([picture hasPrefix:@"spotify:image:"]) picture = [@"https://i.scdn.co/image/" stringByAppendingString:[picture substringFromIndex:14]];
    if (![picture hasPrefix:@"https://"]) return nil;
    NSString *name = picture.lastPathComponent;
    NSString *size = name.length != 40 ? nil : [name hasPrefix:@"ab67616d"] ? @"ab67616d0000b273" : [name hasPrefix:@"ab676161"] ? @"ab6761610000e5eb" : nil;
    if (!size) return picture;
    return [NSString stringWithFormat:@"%@%@%@", [picture substringToIndex:picture.length - name.length], size, [name substringFromIndex:16]];
}

static NSCache<NSString *, UIImage *> *largePictures(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 8; });
    return cache;
}

static void invalidateResult(SGRSearchCard *card) {
    ++card.wanted;
    card.address = nil;
    card.large.image = nil;
    card.play.uri = nil;
}

static void fetchLarge(SGRSearchCard *card, NSString *address, NSURL *url) {
    NSUInteger wanted = card.wanted;
    __weak SGRSearchCard *weakCard = card;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:20];
    request.allowsConstrainedNetworkAccess = NO;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        UIImage *image = data.length && status == 200 ? [UIImage imageWithData:data] : nil;
        image = image.imageByPreparingForDisplay ?: image;
        if (!image) {
            SGLog(@"search: the top result's large cover did not load (%ld, %@)", (long)status, SGErrorCode(error));
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRSearchCard *strongCard = weakCard;
            if (strongCard.wanted != wanted || ![strongCard.address isEqualToString:address]) return;
            [largePictures() setObject:image forKey:address];
            strongCard.large.image = image;
        });
    }] resume];
}

static void readResult(SGRSearchCard *card, UICollectionViewCell *cell) {
    NSArray<NSString *> *result = [card resultInCell:cell];
    NSString *address = result ? largeAddress(result[1]) : nil;
    if (result && [card.play.uri isEqual:result[0]] && [card.address isEqual:(address ?: @"")]) return;
    if (card.address || card.play.uri) invalidateResult(card);
    if (!result) return;
    card.play.uri = result[0];
    card.address = address ?: @"";
    card.large.image = address ? [largePictures() objectForKey:address] : nil;
    NSURL *url = address && !card.large.image ? [NSURL URLWithString:address] : nil;
    if (!url) return;
    NSUInteger wanted = ++card.wanted;
    UICollectionView *list = (id)cell.superview;
    if (![list isKindOfClass:UICollectionView.class] || !autocomplete(list)) {
        fetchLarge(card, address, url);
        return;
    }
    __weak SGRSearchCard *weakCard = card;
    __weak UICollectionViewCell *weakCell = cell;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTypingRest * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRSearchCard *strongCard = weakCard;
        UICollectionViewCell *strongCell = weakCell;
        if (!strongCard || strongCard.wanted != wanted || ![strongCard.address isEqualToString:address]) return;
        if (strongCell.window && !strongCell.hidden) fetchLarge(strongCard, address, url);
        else strongCard.address = nil;
    });
}

static CGPoint laidMiddle(UIView *view, UIView *root) {
    CGPoint p = view.center;
    for (UIView *s = view.superview; s && s != root; s = s.superview) {
        p.x += s.center.x - s.bounds.size.width / 2 - s.bounds.origin.x;
        p.y += s.center.y - s.bounds.size.height / 2 - s.bounds.origin.y;
    }
    return p;
}

static void placeMoved(SGRSearchCard *card, NSMutableSet<UIView *> *moving, UIView *view, CGAffineTransform to) {
    [moving addObject:view];
    [card.moved addObject:view];
    if (!CGAffineTransformEqualToTransform(view.transform, to)) view.transform = to;
}

static UIView *holderOf(UIView *button, UIView *column) {
    UIView *view = button;
    while (view.superview && ![column isDescendantOfView:view.superview]) view = view.superview;
    return view;
}

static void whiteDots(SGRSearchCard *card, UIView *more) {
    UIImageView *icon = [more isKindOfClass:UIButton.class] ? ((UIButton *)more).imageView : nil;
    if (card.icon && card.icon != icon) card.icon.alpha = 1;
    card.icon = icon;
    if (!icon) {
        [card.dots removeFromSuperview];
        return;
    }
    if (!card.dots) {
        UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:kDots weight:UIImageSymbolWeightBold];
        card.dots = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:size]];
        card.dots.contentMode = UIViewContentModeCenter;
        card.dots.tintColor = SGRPrimary();
        card.dots.isAccessibilityElement = NO;
    }
    if (card.dots.superview != more) [more addSubview:card.dots];
    if (!CGRectEqualToRect(card.dots.frame, more.bounds)) card.dots.frame = more.bounds;
    if (icon.alpha != 0) icon.alpha = 0;
}

static void glassCircle(SGRSearchCard *card, UIView *button) {
    if (!button) return;
    SGRGlassInside(button, &kGlassKey, kButtonSide);
    button.clipsToBounds = NO;
    [card.glassed addObject:button];
}

static void restoreParts(SGRSearchCard *card) {
    UICollectionViewCell *cell = (id)card.superview;
    for (UIView *own in @[card.rule ?: NSNull.null, card.largeTitle ?: NSNull.null, card.subtitle ?: NSNull.null, card.play ?: NSNull.null, card.large ?: NSNull.null]) {
        if ([own isKindOfClass:UIView.class]) [own removeFromSuperview];
    }
    if (card.tap) [cell removeGestureRecognizer:card.tap];
    if (card.hold) [cell removeGestureRecognizer:card.hold];
    for (UIGestureRecognizer *pan in card.stilled.allObjects) pan.enabled = YES;
    [card.stilled removeAllObjects];
    [card.dots removeFromSuperview];
    card.icon.alpha = 1;
    card.icon = nil;
    if (card.add) SGRPlainCheckOnGlass(card.add, NO);
    [card unnameAdd];
    card.add = nil;
    card.more = nil;
    [card.followHolder removeFromSuperview];
    card.follow.alpha = 1;
    card.follow = nil;
    card.plainFollow = nil;
    for (UIView *view in card.moved.allObjects) view.transform = CGAffineTransformIdentity;
    [card.moved removeAllObjects];
    for (UIView *view in card.glassed.allObjects) [(UIView *)objc_getAssociatedObject(view, &kGlassKey) removeFromSuperview];
    [card.glassed removeAllObjects];
    if (card.largeCover) {
        card.largeCover.transform = card.originalCoverTransform;
        card.largeCover.layer.cornerRadius = card.coverRadius;
        if (card.coverCurve) card.largeCover.layer.cornerCurve = card.coverCurve;
    }
    card.column.alpha = 1;
    cell.contentView.alpha = 1;
    card.largeCover = card.column = nil;
    card.read = nil;
    invalidateResult(card);
    card.rowY = -1;
}

static BOOL findParts(SGRSearchCard *card, UIView *content, NSArray<UIView *> *textViews) {
    UIView *cover = nil;
    for (UIView *v = card.cover; v && v != content; v = v.superview) {
        if (v.clipsToBounds && fabs(v.bounds.size.width - kCover) < kCircleSlack &&
            fabs(v.bounds.size.height - kCover) < kCircleSlack) cover = v;
    }
    if (cover && cover == card.largeCover && [card.column isDescendantOfView:content]) return YES;
    restoreParts(card);
    if (!cover) return NO;
    UIView *column = nil;
    for (UIView *v in textViews) {
        if (textOf(v)) { column = v; break; }
    }
    while (column && ![cover isDescendantOfView:column.superview]) column = column.superview;
    if (!column) return NO;
    card.largeCover = cover;
    card.originalCoverTransform = cover.transform;
    card.coverRadius = cover.layer.cornerRadius;
    card.coverCurve = cover.layer.cornerCurve;
    card.column = column;
    return YES;
}

static BOOL readText(SGRSearchCard *card, NSArray<UIView *> *textViews) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    BOOL explicitMark = NO;
    for (UIView *v in textViews) {
        if (![v isDescendantOfView:card.column] || !SGShownUnder(v, card.column)) continue;
        NSString *text = textOf(v);
        if ([v.accessibilityIdentifier isEqualToString:@"Components.UI.ExplicitIcon"]) explicitMark = YES;
        else if (text) [lines addObject:text];
    }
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

static void ensureLargeCardViews(SGRSearchCard *card) {
    if (card.play) return;
    card.rowY = -1;
    card.stilled = [NSHashTable weakObjectsHashTable];
    card.moved = [NSHashTable weakObjectsHashTable];
    card.glassed = [NSHashTable weakObjectsHashTable];
    card.rule = [UIView new];
    card.rule.userInteractionEnabled = NO;
    card.hairline = [CALayer layer];
    [card.rule.layer addSublayer:card.hairline];
    card.largeTitle = [UILabel new];
    card.largeTitle.numberOfLines = 2;
    card.largeTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    card.subtitle = [UILabel new];
    card.largeTitle.isAccessibilityElement = card.subtitle.isAccessibilityElement = NO;
    card.play = [SGRSearchPlay new];
    [card.play addTarget:card action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
    card.large = [UIImageView new];
    card.large.contentMode = UIViewContentModeScaleAspectFill;
    card.large.clipsToBounds = YES;
    card.large.accessibilityElementsHidden = YES;
    card.tap = [[UITapGestureRecognizer alloc] initWithTarget:card action:@selector(tapped)];
    card.tap.delegate = card;
    card.hold = [[UILongPressGestureRecognizer alloc] initWithTarget:card action:@selector(held:)];
    card.hold.minimumPressDuration = 0.45;
    card.hold.delegate = card;
}

static BOOL layoutCard(UICollectionViewCell *cell, SGRSearchCard *card, CGFloat natural) {
    ensureLargeCardViews(card);
    UIView *content = cell.contentView;
    CGSize size = cell.bounds.size;
    CGRect columnBounds = cardColumn(cell.bounds);
    CGFloat start = columnBounds.origin.x, wide = columnBounds.size.width;

    if (card.tap.view != cell) [cell addGestureRecognizer:card.tap];
    if (card.hold.view != cell) [cell addGestureRecognizer:card.hold];
    if (card.rule.superview != cell) [cell insertSubview:card.rule atIndex:0];
    CGRect over = CGRectMake(0, 0, size.width, size.height - kAfterLine);
    if (!CGRectEqualToRect(card.rule.frame, over)) card.rule.frame = over;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat thickness = 1 / MAX(1, cell.traitCollection.displayScale);
    card.hairline.backgroundColor = SGRHairline().CGColor;
    card.hairline.frame = CGRectMake(0, over.size.height - thickness, size.width, thickness);
    [CATransaction commit];

    CGFloat rowY = card.rowY >= 0 ? card.rowY : round((size.height - natural) / 2);
    CGRect heldRect = CGRectMake(start, rowY, wide, natural);
    if (!card.holding || !CGRectEqualToRect(content.frame, heldRect)) {
        if (!card.holding) card.resizing = content.autoresizingMask;
        card.holding = YES;
        SGRHoldContent(cell, heldRect);
        [content layoutIfNeeded];
    }
    SGRSearchRowParts *parts = partsIn(cell);
    if (!findParts(card, content, parts.textViews)) return NO;
    if (!readText(card, parts.textViews)) {
        restoreParts(card);
        return NO;
    }
    if (content.alpha != 1) content.alpha = 1;
    UIView *row = parts.row;
    for (UIGestureRecognizer *pan in row.gestureRecognizers) {
        if (!pan.enabled || ![pan isKindOfClass:UIPanGestureRecognizer.class]) continue;
        pan.enabled = NO;
        [card.stilled addObject:pan];
    }
    readResult(card, cell);

    UIFont *titleFont = searchFont(UIFontTextStyleTitle2, UIFontWeightBold);
    UIFont *subtitleFont = searchFont(UIFontTextStyleSubheadline, UIFontWeightRegular);
    if (![card.largeTitle.font isEqual:titleFont]) card.largeTitle.font = titleFont;
    if (![card.subtitle.font isEqual:subtitleFont]) card.subtitle.font = subtitleFont;
    card.largeTitle.textColor = SGRPrimary();
    card.subtitle.textColor = SGRSecondary();

    UIView *more = nil, *add = nil, *follow = nil;
    for (UIView *button in parts.buttons) {
        if (!SGShownUnder(holderOf(button, card.column), content)) continue;
        NSString *ident = button.accessibilityIdentifier;
        if (!more && [ident isEqual:@"Components.UI.ContextMenuButton"]) more = button;
        if (!add && [ident isEqual:@"Components.UI.AddToButton"]) add = button;
        if (!follow && [ident isEqual:@"Components.UI.StateButton"]) follow = button;
    }
    BOOL playable = !card.play.uri || canPlayURI(card.play.uri);
    BOOL buttons = playable || more || add || follow;
    if (card.play.hidden == playable) card.play.hidden = !playable;

    CGFloat columnX = start + kRowMargin + kCardCover + kColumnGap;
    CGFloat columnWidth = MAX(0, start + wide - kRowMargin - columnX);
    CGFloat subtitleHeight = card.subtitle.text.length ? ceil(subtitleFont.lineHeight) : 0;
    CGFloat under = subtitleHeight + (buttons ? kTextGap + kButtonSide : 0);
    NSInteger lines = ceil(2 * titleFont.lineHeight) + under <= kCardCover + 6 ? 2 : 1;
    if (card.largeTitle.numberOfLines != lines) card.largeTitle.numberOfLines = lines;
    CGFloat titleHeight = ceil([card.largeTitle sizeThatFits:CGSizeMake(columnWidth, CGFLOAT_MAX)].height);
    CGFloat above = kCardCover - (buttons ? kButtonSide + kTextGap : 0);
    CGFloat top = MAX(0, kCoverTop + round((above - titleHeight - subtitleHeight) / 2));
    CGFloat buttonsY = buttons ? kCoverTop + kCardCover - kButtonSide / 2 : kCoverTop + kCardCover / 2;

    CGFloat heldY = round(buttonsY - natural / 2);
    if (heldY != card.rowY) {
        card.rowY = heldY;
        SGRHoldContent(cell, CGRectMake(start, heldY, wide, natural));
    }

    BOOL rtl = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGPoint held = content.frame.origin;
    CGPoint (^point)(CGFloat, CGFloat) = ^CGPoint(CGFloat x, CGFloat y) {
        return CGPointMake((rtl ? size.width - x : x) - held.x, y - held.y);
    };
    NSMutableSet<UIView *> *moving = [NSMutableSet set];

    CGPoint coverTo = point(start + kRowMargin + kCardCover / 2, kCoverTop + kCardCover / 2);
    CGPoint coverAt = laidMiddle(card.largeCover, content);
    CGFloat scale = kCardCover / kCover;
    placeMoved(card, moving, card.largeCover, CGAffineTransformConcat(CGAffineTransformMakeScale(scale, scale),
                                                                      CGAffineTransformMakeTranslation(coverTo.x - coverAt.x, coverTo.y - coverAt.y)));
    CGFloat radius = card.coverRadius >= kCover / 2 - 0.5 ? card.coverRadius : SGRRadiusHeaderCover / scale;
    if (card.largeCover.layer.cornerRadius != radius) card.largeCover.layer.cornerRadius = radius;
    if (card.largeCover.layer.cornerCurve != kCACornerCurveContinuous) card.largeCover.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageView *picture = [card.cover isKindOfClass:UIImageView.class] ? (UIImageView *)card.cover : nil;
    if (picture) {
        if (card.large.superview != picture) [picture insertSubview:card.large atIndex:0];
        if (!CGRectEqualToRect(card.large.frame, picture.bounds)) card.large.frame = picture.bounds;
    }
    if (card.column.alpha != 0) card.column.alpha = 0;

    UIView *host = card.column.superview;
    for (UIView *v = host.superview; v && v != content && fabs(v.bounds.size.height - host.bounds.size.height) < 0.5; v = v.superview) {
        if (!SGClassNamed(v.class, @"StackView")) host = v;
    }
    for (UIView *own in @[card.largeTitle, card.subtitle, card.play]) if (own.superview != host) [host addSubview:own];
    CGPoint hostAt = laidMiddle(host, content);
    hostAt = CGPointMake(hostAt.x - host.bounds.size.width / 2, hostAt.y - host.bounds.size.height / 2);
    void (^lay)(UIView *, CGFloat, CGFloat, CGFloat, CGFloat) = ^(UIView *view, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
        CGPoint middle = point(x + width / 2, y + height / 2);
        CGRect frame = CGRectMake(middle.x - hostAt.x - width / 2, middle.y - hostAt.y - height / 2, width, height);
        if (!CGRectEqualToRect(view.frame, frame)) view.frame = frame;
    };
    lay(card.largeTitle, columnX, top, columnWidth, titleHeight);
    lay(card.subtitle, columnX, top + titleHeight, columnWidth, subtitleHeight);

    BOOL followIcon = follow && [card.play.uri hasPrefix:@"spotify:artist:"];
    UIView *spotifyFollow = followIcon ? holderOf(follow, card.column) : nil;
    if (card.follow && card.follow != spotifyFollow) card.follow.alpha = 1;
    card.follow = spotifyFollow;
    card.plainFollow = followIcon ? nil : follow;
    CGFloat circle = kButtonSide + kButtonGap;
    CGFloat followWidth = followIcon ? kButtonSide : follow ? follow.bounds.size.width : 0;
    CGFloat room = columnWidth - (more ? circle : 0) - (add ? circle : 0) - (follow ? followWidth + kButtonGap : 0);
    CGFloat word = [card.play wordWidth];
    card.play.compact = word > room;
    [card.play draw];
    CGFloat playWidth = card.play.compact ? kButtonSide : MIN(MAX(kPlayWidth, word), room);
    lay(card.play, columnX, buttonsY - kButtonSide / 2, playWidth, kButtonSide);
    CGFloat x = columnX + (playable ? playWidth + kButtonGap : 0);

    if (followIcon) {
        if (spotifyFollow.alpha != 0) spotifyFollow.alpha = 0;
        [card makeFollowFor:card.play.uri];
        if (card.followHolder.superview != host) [host addSubview:card.followHolder];
        CGPoint middle = point(x + kButtonSide / 2, buttonsY), at = CGPointMake(middle.x - hostAt.x, middle.y - hostAt.y);
        if (!CGPointEqualToPoint(card.followHolder.center, at)) card.followHolder.center = at;
        [card.followCircle feedFrom:follow];
    } else {
        [card.followHolder removeFromSuperview];
        if (follow) {
            CGPoint to = point(x + followWidth / 2, buttonsY), at = laidMiddle(follow, content);
            placeMoved(card, moving, holderOf(follow, card.column), CGAffineTransformMakeTranslation(to.x - at.x, to.y - at.y));
        }
    }
    if (follow) x += followWidth + kButtonGap;
    UIView *first = more ?: add;
    if (first) {
        UIView *stack = holderOf(first, card.column);
        CGPoint to = point(x + kButtonSide / 2, buttonsY), at = laidMiddle(first, content);
        CGAffineTransform by = CGAffineTransformMakeTranslation(to.x - at.x, to.y - at.y);
        placeMoved(card, moving, stack, by);
        if (more && add && add.superview != stack) {
            CGPoint addTo = point(x + circle + kButtonSide / 2, buttonsY), addAt = laidMiddle(add, content);
            placeMoved(card, moving, add.superview, CGAffineTransformMakeTranslation(addTo.x - addAt.x - by.tx, addTo.y - addAt.y - by.ty));
        }
    }
    glassCircle(card, more);
    glassCircle(card, add);
    whiteDots(card, more);
    card.more = more;
    UIButton *plus = [add isKindOfClass:UIButton.class] ? (UIButton *)add : nil;
    if (card.add != plus) [card unnameAdd];
    if (card.add && card.add != plus) SGRPlainCheckOnGlass(card.add, NO);
    card.add = plus;
    if (plus) SGRPlainCheckOnGlass(plus, YES);
    [card nameAdd];
    for (UIView *view in card.moved.allObjects) if (![moving containsObject:view]) view.transform = CGAffineTransformIdentity;
    return YES;
}

static void releaseCard(SGRSearchCard *card) {
    if (!card.holding) return;
    restoreParts(card);
    SGRReleaseContent((UICollectionViewCell *)card.superview, card.resizing);
    card.holding = NO;
}
