#import "SGPictureCell.h"
#import "SGPageStyle.h"
#import "Core/SGCore.h"

SGModRow *SGPictureRow(NSString *title, NSArray<NSString *> *choices, NSInteger (^get)(void), void (^set)(NSInteger index),
                       UIImage *(^picture)(NSInteger index, CGSize size)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.segments = choices;
    row.segmentIndex = get;
    row.setSegmentIndex = set;
    row.picture = picture;
    return row;
}

static const CGFloat kTop = 11, kSide = 16, kSubtitleGap = 3, kGap = 10, kCardGap = 8, kNameGap = 4, kNoteGap = 8, kBottom = 11;
static const CGFloat kRing = 5;                          // from a picture's edge to the ring's outer edge
static const CGFloat kWidest = 96, kScrolledWidth = 72;  // a picture's width: the most, and in a row of five or more
static const CGFloat kIcon = 64;                         // an app icon's side

static const CGFloat kPreviewSide = 12, kValueGap = 8;

static CGSize pictureSize(SGModRow *row, CGFloat width) {
    if (row.iconPictures) return CGSizeMake(kIcon, kIcon);
    if (row.pictureSize.width > 0) return row.pictureSize;
    NSUInteger count = row.segments.count;
    CGFloat side = kScrolledWidth;
    if (count <= 4) side = MIN(kWidest, floor((width - 2 * kSide - (count - 1) * kCardGap) / count) - 2 * kRing);
    return CGSizeMake(side, round(side * 4 / 3));
}

// As wide as its card and ring, or as the longest word of its name where large text makes that wider: a name wraps
// between words and is never cut, and the strip scrolls where the columns no longer fit across.
static CGFloat columnWidth(NSString *name, UIFont *font, CGSize picture) {
    CGFloat width = picture.width + 2 * kRing;
    for (NSString *word in [name componentsSeparatedByString:@" "]) {
        width = MAX(width, ceil([word sizeWithAttributes:@{NSFontAttributeName: font}].width) + 2);
    }
    return width;
}

static CGFloat previewHeight(SGModRow *row, CGFloat width) {
    return row.preview ? [row.preview sizeThatFits:CGSizeMake(width - 2 * kPreviewSide, 0)].height : 0;
}

// The title over the subtitle; no height without text.
static CGFloat headFrames(NSString *name, NSString *note, NSString *value, CGFloat width, CGRect *title, CGRect *subtitle) {
    CGFloat across = width - 2 * kSide, height = SGTextHeight(note, SGSubtitleFont(), across);
    CGFloat taken = value.length ? MIN(ceil([value sizeWithAttributes:@{NSFontAttributeName: SGTitleFont()}].width), floor(across * 0.65)) : 0;
    CGFloat titleWidth = across - (taken ? taken + kValueGap : 0);
    *title = CGRectMake(kSide, kTop, titleWidth, SGTextHeight(name, SGTitleFont(), titleWidth));
    *subtitle = CGRectMake(kSide, CGRectGetMaxY(*title) + (height ? kSubtitleGap : 0), across, height);
    return taken;
}

static CGFloat namesHeight(SGModRow *row, CGSize picture) {
    CGFloat height = 0;
    for (NSString *choice in row.segments) {
        height = MAX(height, SGTextHeight(choice, SGTitleFont(), columnWidth(choice, SGTitleFont(), picture)));
    }
    return height;
}

// The longest note's, with the gap over it; nothing without notes.
static CGFloat noteRoom(SGModRow *row, CGFloat width) {
    CGFloat height = 0;
    for (NSString *note in row.choiceNotes) height = MAX(height, SGTextHeight(note, SGSubtitleFont(), width - 2 * kSide));
    return height ? kNoteGap + height : 0;
}

#pragma mark - a card

@interface SGPictureRequest : NSObject
@property (nonatomic, copy) NSString *cacheKey;
@end

@implementation SGPictureRequest
@end

@interface SGPictureCard : UIControl
@property (nonatomic, readonly) UIImageView *picture;
@property (nonatomic, readonly) UIView *ring;
@property (nonatomic, readonly) UILabel *name;
@property (nonatomic) CGFloat corner;   // of the picture, as a part of its width
@property (nonatomic, strong) SGPictureRequest *drawing;
@property (nonatomic, copy) void (^remove)(void);
@end

@implementation SGPictureCard

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _picture = [UIImageView new];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _picture.layer.masksToBounds = YES;
    _picture.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];   // until a slow picture is drawn
    _picture.layer.cornerCurve = kCACornerCurveContinuous;
    _ring = [UIView new];
    _ring.layer.borderWidth = 2.5;
    _ring.layer.cornerCurve = kCACornerCurveContinuous;
    _ring.alpha = 0;
    _name = [UILabel new];
    _name.numberOfLines = 0;
    _name.textAlignment = NSTextAlignmentCenter;
    _name.textColor = SGGrey();
    for (UIView *view in @[_ring, _picture, _name]) {
        view.userInteractionEnabled = NO;
        [self addSubview:view];
    }
    self.isAccessibilityElement = YES;
    return self;
}

- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction configurationForMenuAtLocation:(CGPoint)location {
    void (^remove)(void) = self.remove;
    if (!remove) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        UIAction *erase = [UIAction actionWithTitle:SGL(@"common.delete", @"Delete") image:[UIImage systemImageNamed:@"trash"] identifier:nil
            handler:^(UIAction *action) { remove(); }];
        erase.attributes = UIMenuElementAttributesDestructive;
        return [UIMenu menuWithChildren:@[erase]];
    }];
}

- (void)setHighlighted:(BOOL)highlighted {
    if (highlighted == self.highlighted) return;
    [super setHighlighted:highlighted];
    BOOL dips = highlighted && !UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:0.2 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.alpha = highlighted ? 0.75 : 1;
        self.transform = dips ? CGAffineTransformMakeScale(0.95, 0.95) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = _picture.bounds.size, card = self.bounds.size;
    _picture.frame = CGRectMake((card.width - size.width) / 2, kRing, size.width, size.height);
    _ring.frame = CGRectInset(_picture.frame, -kRing, -kRing);
    _picture.layer.cornerRadius = size.width * _corner;
    _ring.layer.cornerRadius = _picture.layer.cornerRadius + kRing;
    CGFloat y = CGRectGetMaxY(_ring.frame) + kNameGap;
    _name.frame = CGRectMake(0, y, card.width, SGTextHeight(_name.text, _name.font, card.width));
}

@end

// A table's own scroll view leaves a touch with a control under it; a strip of cards has to scroll from a card.
@interface SGPictureStrip : UIScrollView
@end

@implementation SGPictureStrip
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return YES; }
@end

#pragma mark - the cell

@implementation SGPictureCell {
    SGModRow *_row;
    UILabel *_title, *_value, *_subtitle, *_note;
    UIView *_preview;
    SGPictureStrip *_strip;
    NSMutableArray<SGPictureCard *> *_cards;
    NSString *_state;   // the row's pictureState the cards are drawn for
    BOOL _reveal;   // bring the chosen card into view on the next layout
}

+ (CGFloat)widthFor:(SGModRow *)row {
    CGFloat width = 2 * kSide + (row.segments.count - 1) * kCardGap;
    for (NSString *choice in row.segments) width += columnWidth(choice, SGTitleFont(), CGSizeMake(row.iconPictures ? kIcon : kWidest, 0));
    return width;
}

+ (CGFloat)heightFor:(SGModRow *)row width:(CGFloat)width {
    CGSize picture = pictureSize(row, width);
    CGRect title, subtitle;
    NSString *value = row.value ? row.value() : nil;
    BOOL stacked = row.value && SGAccessibilityTextSize();
    headFrames(row.title, stacked ? value : row.subtitle, stacked ? nil : value, width, &title, &subtitle);
    CGFloat preview = previewHeight(row, width);
    return CGRectGetMaxY(subtitle) + (preview ? kGap + preview : 0) + kGap + picture.height + 2 * kRing + kNameGap + namesHeight(row, picture) + noteRoom(row, width) + kBottom;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    SGSeparatorFrom(self, kSide);
    _value = [UILabel new];
    _title = [UILabel new];
    _title.textColor = SGPagePrimary();
    _title.numberOfLines = 0;
    _subtitle = [UILabel new];
    _subtitle.textColor = SGGrey();
    _subtitle.numberOfLines = 0;
    _note = [UILabel new];
    _note.textColor = SGGrey();
    _note.numberOfLines = 0;
    _strip = [SGPictureStrip new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.scrollsToTop = NO;
    _cards = [NSMutableArray array];
    for (UIView *view in @[_title, _value, _subtitle, _strip, _note]) [self.contentView addSubview:view];
    return self;
}

- (void)discardCards {
    for (SGPictureCard *card in _cards) {
        card.drawing = nil;
        [card removeFromSuperview];
    }
    [_cards removeAllObjects];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self discardCards];
    _row = nil;
    self.picked = nil;
}

- (void)showRow:(SGModRow *)row waiting:(BOOL)waiting {
    [self discardCards];
    _row = row;
    _title.font = SGTitleFont();
    _title.text = row.title;
    _subtitle.font = SGSubtitleFont();
    _subtitle.text = row.subtitle;
    _value.font = SGTitleFont();
    _value.textColor = SGGrey();
    _value.text = nil;
    if (_preview != row.preview && _preview.superview == self.contentView) [_preview removeFromSuperview];
    _preview = row.preview;
    if (_preview) [self.contentView addSubview:_preview];
    _note.font = SGSubtitleFont();
    _strip.userInteractionEnabled = !waiting;
    _state = nil;
    [row.segments enumerateObjectsUsingBlock:^(NSString *choice, NSUInteger i, BOOL *stop) {
        SGPictureCard *card = [SGPictureCard new];
        card.tag = (NSInteger)i;
        card.enabled = !waiting;
        card.corner = row.iconPictures ? 0.225 : 0.12;
        card.name.font = SGTitleFont();
        card.name.text = choice;
        card.accessibilityLabel = row.title ? [NSString stringWithFormat:@"%@, %@", row.title, choice] : choice;
        card.accessibilityTraits = UIAccessibilityTraitButton | (waiting ? UIAccessibilityTraitNotEnabled : 0);
        [card addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        if (!waiting && row.canDelete && row.canDelete((NSInteger)i)) {
            void (^remove)(void) = ^{ row.deleteChoice((NSInteger)i); };
            card.remove = remove;
            card.contextMenuInteractionEnabled = YES;
            card.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:SGL(@"common.delete", @"Delete")
                actionHandler:^BOOL(UIAccessibilityCustomAction *action) { remove(); return YES; }]];
        }
        [self->_strip addSubview:card];
        [self->_cards addObject:card];
    }];
    [UIView performWithoutAnimation:^{ [self readSegment]; }];
    _strip.contentOffset = CGPointZero;
    _reveal = YES;
    [self setNeedsLayout];
}

// showWaiting (SGModPage.m) says on the cell why a row waits; the cards are what VoiceOver reads.
- (void)setAccessibilityHint:(NSString *)hint {
    [super setAccessibilityHint:hint];
    for (SGPictureCard *card in _cards) {
        NSUInteger index = (NSUInteger)card.tag;
        card.accessibilityHint = hint ?: index < _row.choiceNotes.count ? _row.choiceNotes[index] : _subtitle.text;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_row) return;
    CGFloat width = self.contentView.bounds.size.width;
    CGRect title, subtitle;
    CGFloat taken = headFrames(_title.text, _subtitle.text, _value.text, width, &title, &subtitle);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _title.frame = rtl ? CGRectOffset(title, width - 2 * kSide - title.size.width, 0) : title;
    _value.frame = CGRectMake(rtl ? kSide : width - kSide - taken, kTop, taken, title.size.height);
    _subtitle.frame = subtitle;
    CGFloat top = CGRectGetMaxY(subtitle) + kGap, preview = previewHeight(_row, width);
    if (preview) {
        _preview.frame = CGRectMake(kPreviewSide, top, width - 2 * kPreviewSide, preview);
        top += preview + kGap;
    }

    CGSize picture = pictureSize(_row, width);
    CGFloat cardHeight = picture.height + 2 * kRing + kNameGap + namesHeight(_row, picture);
    _strip.frame = CGRectMake(0, top, width, cardHeight);
    CGFloat total = (_cards.count - 1) * kCardGap;
    for (SGPictureCard *card in _cards) total += columnWidth(card.name.text, card.name.font, picture);
    // Centered while they fit; from the leading edge, to scroll, where they do not.
    CGFloat x = MAX(kSide, floor((width - total) / 2));
    if (_row.picturesLead && total + 2 * kSide <= width) {
        x = kSide - (columnWidth(_cards.firstObject.name.text, _cards.firstObject.name.font, picture) - picture.width) / 2;
    }
    CGFloat stripWidth = MAX(width, total + 2 * kSide);
    for (SGPictureCard *card in _cards) {
        CGFloat column = columnWidth(card.name.text, card.name.font, picture);
        [self drawCard:card size:picture];
        card.picture.bounds = (CGRect){CGPointZero, picture};
        // Not its frame: a pick lays the cell out while the card is still scaled by the press, and a frame set then leaves
        // it larger, its picture and ring jumping, until the next layout.
        card.bounds = CGRectMake(0, 0, column, cardHeight);
        card.center = CGPointMake(rtl ? stripWidth - x - column / 2 : x + column / 2, cardHeight / 2);
        [card setNeedsLayout];
        x += column + kCardGap;
    }
    [self placeNote];
    _strip.contentSize = CGSizeMake(stripWidth, cardHeight);
    if (!_reveal) return;
    _reveal = NO;
    for (SGPictureCard *card in _cards) if (card.selected) [_strip scrollRectToVisible:CGRectInset(card.frame, -kSide, 0) animated:NO];
}

- (void)placeNote {
    CGFloat across = self.contentView.bounds.size.width - 2 * kSide;
    _note.frame = CGRectMake(kSide, CGRectGetMaxY(_strip.frame) + kNoteGap, across, SGTextHeight(_note.text, _note.font, across));
}

- (void)drawCard:(SGPictureCard *)card size:(CGSize)size {
    SGModRow *row = _row;
    NSInteger index = card.tag;
    NSString *key = [NSString stringWithFormat:@"%ld/%a/%a/%d/%@", (long)index, size.width, size.height, _state != nil, _state ?: @""];
    NSMutableDictionary *cache = row.drawn;
    UIImage *drawn = cache[key];
    if (!drawn && [card.drawing.cacheKey isEqualToString:key]) return;
    card.drawing = nil;
    UIImage *(^picture)(NSInteger, CGSize) = row.picture;
    if (!drawn && !row.slowPicture) {
        drawn = picture(index, size);
        if (drawn) cache[key] = drawn;
    }
    card.picture.image = drawn;
    if (drawn || !row.slowPicture) return;
    SGPictureRequest *request = [SGPictureRequest new];
    request.cacheKey = key;
    card.drawing = request;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *image = picture(index, size);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (card.drawing != request) return;
            card.drawing = nil;
            if (!image) return;
            cache[key] = image;
            [UIView transitionWithView:card.picture duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ card.picture.image = image; } completion:nil];
        });
    });
}

- (void)readSegment {
    if (_row.value) {
        NSString *value = _row.value();
        UILabel *shown = SGAccessibilityTextSize() ? _subtitle : _value;
        if (![value isEqualToString:shown.text]) {
            shown.text = value;
            [self setNeedsLayout];
        }
    }
    NSInteger selected = _row.segmentIndex();
    NSArray<NSString *> *notes = _row.choiceNotes;
    NSString *note = selected >= 0 && selected < (NSInteger)notes.count ? notes[(NSUInteger)selected] : nil;
    if (note != _note.text && ![note isEqualToString:_note.text]) {
        _note.text = note;
        [self placeNote];
    }
    NSString *state = _row.pictureState ? _row.pictureState() : nil;
    if (state != _state && ![state isEqualToString:_state]) {
        _state = [state copy];
        for (SGPictureCard *card in _cards) {
            card.drawing = nil;
            CGSize size = card.picture.bounds.size;
            if (size.width <= 0) continue;   // drawn by the first layout
            [UIView transitionWithView:card.picture duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ [self drawCard:card size:size]; } completion:nil];
        }
    }
    for (SGPictureCard *card in _cards) {
        BOOL on = card.tag == selected;
        if (card.selected == on) continue;   // asked again every second
        card.selected = on;
        card.accessibilityTraits ^= UIAccessibilityTraitSelected;
        card.ring.layer.borderColor = SGAccentMark().CGColor;
        // A crossfade, which Reduce Motion keeps: nothing moves.
        [UIView animateWithDuration:0.2 animations:^{ card.ring.alpha = on; }];
        card.name.textColor = on ? SGPagePrimary() : SGGrey();
    }
}

- (void)tapped:(SGPictureCard *)card {
    NSInteger (^get)(void) = _row.segmentIndex;
    NSInteger index = card.tag;
    [_strip scrollRectToVisible:CGRectInset(card.frame, -kSide, 0) animated:YES];
    if (index != get()) {
        // The row has no key, so it is counted under its title and choices.
        if (_row.needsRestart) {
            SGRestartWillChange([NSString stringWithFormat:@"picture.%@.%@", _row.title, [_row.segments componentsJoinedByString:@"."]],
                                ^id { return @(get()); });
        }
        _row.setSegmentIndex(index);
        [[UISelectionFeedbackGenerator new] selectionChanged];
        [self readSegment];
    }
    if (self.picked) self.picked();
}

@end
