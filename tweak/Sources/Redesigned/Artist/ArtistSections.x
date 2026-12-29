// Artist redesign: the Music list without the artist's videos (and, each on its own switch, without the Artist pick,
// the Release Countdown and About), and nothing of it painted over the field.
//
// Tree (trees/clean/artist/05.txt, the Music list top to bottom): Popular, Artist pick, Popular releases and
// its Show all, Featuring, Release Countdown, Music videos, Watch more from…, About, Artist playlists, Fans
// also like, Appears on. Every section is three Element_List cells in a row -- a 16pt spacer, a heading
// (Components.UI.SectionHeadingHome) and what the section holds -- and every kind of content carries an
// identifier of its own, in any language: Components.UI.RetrievalRowElementUI (tracks), PinnedItemUI (the
// pick), HomeCard (a carousel), UpcomingReleaseRow, CreatorBiographyCard (About),
// Components.UI.MusicVideoShelfHeader and WatchFeedCarouselEntryPointElement (videos).
//
// So the rule is by kind, never by the heading's words, which are the app's language: a hidden section's content
// reports no height, and so do the heading and the spacer in the two cells before it. They were sized before it, so
// the list is asked to lay out again once they are known. Every carousel is the same kind whatever it holds,
// so the carousels all stay; merch has a tab of its own, which ArtistField.x takes away. With a section's switch
// off (Artist.h) its content is any other cell and stays. The pick's, the countdown's and About's identifiers are
// strings of the 9.1.78 and 9.1.90 binaries (About's as its two labels', so it matches by prefix).
//
// A dropped cell is 0 tall but what it holds keeps the height it measured at, hidden and cut off by the
// cell: content squeezed to 0 breaks Spotify's required constraints on every pass (Album/AlbumSections.x).
//
// A release the user hid from an artist (ArtistHiddenReleases.h) drops with its section if it's the last one in the
// Music list and from the Show all page opened from it. Which release a cell is comes from the model it renders
// (ArtistReleaseRow.swift), read again on every pass, so a reused or reloaded cell answers for what it shows now.
// Holding a release row offers to hide or edit it (SGRArtistAddReleaseHold).
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefit.h"
#import "Artist.h"
#import "ArtistArtwork.h"
#import "ArtistReleasesPass.h"
#import "ArtistHiddenReleases.h"
#import "ArtistReleaseOverrides.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SongStats/Popular.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static char kSettledKey, kKindsKey, kDroppedKey, kInvalidateKey, kMoreMovedKey;
static char kLikedRowOwnerKey, kLikedCardKey, kLikedTapKey, kLikedCoversKey, kPopularChipKey, kHeadingKindKey;
static UIView *itemView(UIView *view, BOOL (^matches)(UIView *));
static UIView *itemIdentifier(UIView *view, NSString *identifier);
static UICollectionView *listOf(UIView *cell);
static NSIndexPath *neighbor(UICollectionView *list, NSIndexPath *path, NSInteger step);

static void openLikedForPage(UIView *page) {
    if (!page) return;
    NSString *uri = SGRArtistPageArtist(page, NULL);
    if ([uri hasPrefix:@"spotify:artist:"]) {
        NSString *artistID = [uri substringFromIndex:@"spotify:artist:".length];
        NSURL *likedURL = [NSURL URLWithString:[@"spotify:user:_:collection:artist:" stringByAppendingString:artistID]];
        if (likedURL) SGOpenSpotifyURI(likedURL);
    }
}

static void activateLikedRow(UICollectionViewCell *cell, UIView *page) {
    UIView *row = itemIdentifier(cell, @"Components.UI.LikedSongs.Row");
    if (row) {
        if (SGFirstView(row, ^BOOL(UIView *view) {
            return [view isKindOfClass:UIControl.class] && ((UIControl *)view).enabled && SGRFire((UIControl *)view);
        })) return;
        if ([row accessibilityActivate]) return;
        UICollectionView *list = listOf(cell);
        NSIndexPath *path = [list indexPathForCell:cell];
        id<UICollectionViewDelegate> delegate = list.delegate;
        if (path && [delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
            [delegate collectionView:list didSelectItemAtIndexPath:path];
            return;
        }
    }
    openLikedForPage(page);
}

@implementation SGRArtistLikedSnapshot
+ (void)openFromTap:(UITapGestureRecognizer *)gesture {
    UIView *page = SGRArtistPageOf(gesture.view);
    UICollectionViewCell *cell = page ? SGRArtistLikedForPage(page).cell : nil;
    if (cell && objc_getAssociatedObject(cell, &kLikedTapKey) == gesture.view) activateLikedRow(cell, page);
}
@end

static NSArray<UIImage *> *collectPopularCovers(UICollectionView *list, UIView *likedRow) {
    NSMutableArray<UIImage *> *images = [NSMutableArray arrayWithCapacity:3];
    for (UICollectionViewCell *visible in list.visibleCells) {
        if (images.count >= 3) break;
        UIView *loaded = itemIdentifier(visible, @"Components.UI.RetrievalRowElementUI_Loaded");
        if (!loaded) continue;
        UIImageView *art = (UIImageView *)itemView(loaded, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image &&
                !((UIImageView *)v).image.isSymbolImage && v.bounds.size.width >= 36;
        });
        if (art.image && ![images containsObject:art.image]) [images addObject:art.image];
    }
    if (images.count < 3 && likedRow) {
        SGForEachView(likedRow, ^(UIView *v) {
            if (images.count >= 3 || ![v isKindOfClass:UIImageView.class]) return;
            UIImage *img = ((UIImageView *)v).image;
            if (img && !img.isSymbolImage && v.bounds.size.width >= 24 && ![images containsObject:img]) [images addObject:img];
        });
    }
    return images;
}

static SGRArtistLikedSnapshot *captureLikedSnapshot(UICollectionViewCell *cell, UIView *likedRow) {
    UIView *page = SGRArtistPageOf(cell);
    if (!page || !likedRow) return nil;
    NSString *artist = SGRArtistPageArtist(page, NULL);
    SGRArtistLikedSnapshot *snap = objc_getAssociatedObject(page, SGRArtistLikedSnapshotKey());
    if (snap.artist && ![snap.artist isEqual:artist]) return nil;
    SGRArtistLikedSnapshot *owner = objc_getAssociatedObject(cell, &kLikedRowOwnerKey);
    if (owner.row == likedRow && owner.artist && ![owner.artist isEqual:artist]) return nil;
    if (!snap) {
        snap = [SGRArtistLikedSnapshot new];
        objc_setAssociatedObject(page, SGRArtistLikedSnapshotKey(), snap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (snap.cell != cell) {
        if (snap.cell) objc_setAssociatedObject(snap.cell, &kLikedRowOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        snap.cell = cell;
        objc_setAssociatedObject(cell, &kLikedRowOwnerKey, snap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!artist) {
        // A zero-height row may never lay out again after the first header pass.
        snap.row = likedRow;
        return nil;
    }
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    SGForEachView(likedRow, ^(UIView *v) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [texts addObject:((UILabel *)v).text];
    });
    NSString *title = texts.count > 0 ? texts[0] : likedRow.accessibilityLabel;
    NSString *subtitle = texts.count > 1 ? texts[1] : nil;
    NSString *compact = SGRArtistLikedCompactLabel(title, subtitle);
    BOOL changed = !snap.artist || (compact != snap.label && ![compact isEqualToString:snap.label]) || snap.row != likedRow;
    if (changed || SGHidden(SGRKeyArtistHideLikedPill) || SGRArtistLikedStyleNow() != SGRArtistLikedStyleCovers)
        snap.covers = nil;
    if (changed) {
        snap.artist = artist;
        snap.label = compact;
        snap.row = likedRow;
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLikedRowDidUpdate object:page];
    }
    return snap;
}

@interface SGRArtistLikedCoversStack : UIView
- (void)showImages:(NSArray<UIImage *> *)images;
@end

@implementation SGRArtistLikedCoversStack {
    NSArray<UIImageView *> *_thumbs;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    NSMutableArray<UIImageView *> *thumbs = [NSMutableArray arrayWithCapacity:3];
    for (NSUInteger i = 0; i < 3; i++) {
        UIImageView *iv = [UIImageView new];
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.clipsToBounds = YES;
        iv.layer.cornerRadius = 6;
        iv.layer.cornerCurve = kCACornerCurveContinuous;
        iv.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        iv.layer.borderWidth = 1;
        [self addSubview:iv];
        [thumbs addObject:iv];
    }
    _thumbs = thumbs;
    return self;
}
- (void)showImages:(NSArray<UIImage *> *)images {
    static const CGFloat kAngles[3] = {-0.10, 0.0, 0.10};
    NSUInteger count = MIN(images.count, _thumbs.count);
    for (NSUInteger i = 0; i < _thumbs.count; i++) {
        UIImageView *iv = _thumbs[i];
        iv.hidden = i >= count;
        if (i < count) {
            iv.image = images[i];
            iv.transform = CGAffineTransformMakeRotation(kAngles[i]);
        }
    }
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = MIN(28, self.bounds.size.height);
    CGFloat step = 14;
    NSUInteger shown = 0;
    for (UIImageView *iv in _thumbs) if (!iv.hidden) shown++;
    CGFloat totalW = shown ? side + (shown - 1) * step : 0;
    CGFloat startX = MAX(0, self.bounds.size.width - totalW);
    CGFloat y = round((self.bounds.size.height - side) / 2);
    NSUInteger idx = 0;
    for (UIImageView *iv in _thumbs) {
        if (iv.hidden) continue;
        iv.bounds = CGRectMake(0, 0, side, side);
        iv.center = CGPointMake(startX + idx * step + side / 2, y + side / 2);
        idx++;
    }
}
@end

@interface SGRArtistLikedPopularChip : UIControl
@property (nonatomic, weak) UIView *page;
- (void)showLabel:(NSString *)text;
@end

@implementation SGRArtistLikedPopularChip {
    UIImageView *_heart;
    UILabel *_title;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _heart = [UIImageView new];
    _heart.contentMode = UIViewContentModeScaleAspectFit;
    _heart.image = [UIImage systemImageNamed:@"heart.fill"
                           withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold]];
    _heart.tintColor = SGRAccent();
    _heart.userInteractionEnabled = NO;
    [self addSubview:_heart];
    _title = [UILabel new];
    _title.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityMedium);
    _title.textColor = SGRPrimary();
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.userInteractionEnabled = NO;
    [self addSubview:_title];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)showLabel:(NSString *)text {
    if (![_title.text isEqualToString:text]) {
        _title.text = text;
        self.accessibilityLabel = text;
        [self setNeedsLayout];
    }
    _heart.tintColor = SGRAccent();
    _title.textColor = SGRPrimary();
}
- (CGSize)sizeThatFits:(CGSize)size {
    CGSize t = [_title sizeThatFits:CGSizeMake(MAX(0, size.width - 36), 28)];
    return CGSizeMake(MIN(size.width, ceil(t.width) + 34), 28);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    static char kGlassKey;
    SGRGlassCapsuleInside(self, &kGlassKey, self.bounds.size, self.highlighted);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    CGFloat iconSide = 12, pad = 10, gap = 5;
    _heart.frame = CGRectMake(rtl ? w - pad - iconSide : pad, round((h - iconSide) / 2), iconSide, iconSide);
    CGFloat textW = MAX(0, w - pad * 2 - iconSide - gap);
    CGFloat textH = ceil(_title.font.lineHeight);
    _title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.frame = CGRectMake(rtl ? pad : pad + iconSide + gap, round((h - textH) / 2), textW, textH);
}
- (void)sgr_tapped {
    UIView *page = self.page;
    activateLikedRow(SGRArtistLikedForPage(page).cell, page);
}
@end

static void removeLikedRow(UICollectionViewCell *cell) {
    UIView *tap = objc_getAssociatedObject(cell, &kLikedTapKey);
    if (tap) {
        [tap removeFromSuperview];
        objc_setAssociatedObject(cell, &kLikedTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *card = objc_getAssociatedObject(cell, &kLikedCardKey);
    if (card) {
        [card removeFromSuperview];
        objc_setAssociatedObject(cell, &kLikedCardKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *covers = objc_getAssociatedObject(cell, &kLikedCoversKey);
    if (covers) {
        [covers removeFromSuperview];
        objc_setAssociatedObject(cell, &kLikedCoversKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void removeLikedDecorations(UICollectionViewCell *cell) {
    removeLikedRow(cell);
    UIView *chip = objc_getAssociatedObject(cell, &kPopularChipKey);
    if (chip) {
        [chip removeFromSuperview];
        objc_setAssociatedObject(cell, &kPopularChipKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// The "You liked" row's heart sits on a 24pt black disc at the avatar's corner, a ring on any field but black
// (device 2026-10-08). The disc goes; a soft shadow keeps the heart readable on the photo.
static void clearLikedBadge(UICollectionViewCell *cell) {
    UIView *row = itemIdentifier(cell, @"Components.UI.LikedSongs.Row");
    SGRArtistLikedSnapshot *snap = row ? captureLikedSnapshot(cell, row) : nil;
    SGRArtistLikedStyle style = SGRArtistLikedStyleNow();
    if (!row || SGRArtistShouldHideLikedListRow(SGHidden(SGRKeyArtistHideLikedPill), style)) {
        removeLikedRow(cell);
        return;
    }
    SGForEachView(row, ^(UIView *disc) {
        CGSize size = disc.bounds.size;
        if (size.width > 30 || size.width != size.height || !SGIsBaseSurface(disc.layer.backgroundColor)) return;
        disc.backgroundColor = UIColor.clearColor;
        disc.clipsToBounds = NO;
        disc.layer.shadowColor = UIColor.blackColor.CGColor;
        disc.layer.shadowOpacity = 0.5;
        disc.layer.shadowRadius = 2;
        disc.layer.shadowOffset = CGSizeZero;
    });
    UIView *card = objc_getAssociatedObject(cell, &kLikedCardKey);
    if (!card) {
        card = [[UIVisualEffectView alloc] initWithEffect:SGRReduceTransparency() ? nil : SGRGlassEffect()];
        card.userInteractionEnabled = NO;
        card.accessibilityElementsHidden = YES;
        card.clipsToBounds = YES;
        card.layer.cornerRadius = SGRRadiusCard;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(cell, &kLikedCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    card.backgroundColor = SGRReduceTransparency() ? SGRElevated(SGRArtistFieldColor(cell)) : [SGRElevated(SGRArtistFieldColor(cell)) colorWithAlphaComponent:0.42];
    if (card.superview != row) [row insertSubview:card atIndex:0];
    CGRect cardFrame = CGRectInset(row.bounds, SGRGrid / 2, 2);
    if (!CGRectEqualToRect(card.frame, cardFrame)) card.frame = cardFrame;

    // Keep the native accessibility element, but give avatar and text one touch target.
    UIView *tap = objc_getAssociatedObject(cell, &kLikedTapKey);
    if (!snap) {
        [tap removeFromSuperview];
        objc_setAssociatedObject(cell, &kLikedTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        if (!tap) {
            tap = [UIView new];
            tap.isAccessibilityElement = NO;
            tap.accessibilityElementsHidden = YES;
            [tap addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:SGRArtistLikedSnapshot.class
                                                                               action:@selector(openFromTap:)]];
            objc_setAssociatedObject(cell, &kLikedTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (tap.superview != cell.contentView) [cell.contentView addSubview:tap];
        tap.frame = [row convertRect:row.bounds toView:cell.contentView];
    }
    if (snap && style == SGRArtistLikedStyleCovers) {
        if (!snap.covers.count) snap.covers = collectPopularCovers(listOf(cell), row);
        SGRArtistLikedCoversStack *covers = objc_getAssociatedObject(cell, &kLikedCoversKey);
        if (snap.covers.count) {
            if (!covers) {
                covers = [SGRArtistLikedCoversStack new];
                objc_setAssociatedObject(cell, &kLikedCoversKey, covers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (covers.superview != row) [row addSubview:covers];
            [covers showImages:snap.covers];
            BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            CGFloat stackW = 60, stackH = 30;
            CGFloat x = rtl ? SGRSideMargin + 24 : row.bounds.size.width - SGRSideMargin - 28 - stackW;
            covers.frame = CGRectMake(x, round((row.bounds.size.height - stackH) / 2), stackW, stackH);
        } else if (covers) {
            [covers removeFromSuperview];
            objc_setAssociatedObject(cell, &kLikedCoversKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else {
        UIView *covers = objc_getAssociatedObject(cell, &kLikedCoversKey);
        if (covers) { [covers removeFromSuperview]; objc_setAssociatedObject(cell, &kLikedCoversKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    }
}

static void updatePopularLikedChip(UICollectionViewCell *cell) {
    UIView *page = SGRArtistPageOf(cell);
    BOOL want = !SGHidden(SGRKeyArtistHideLikedPill) && SGRArtistLikedStyleNow() == SGRArtistLikedStylePopular;
    SGRArtistLikedSnapshot *snap = want ? SGRArtistLikedForPage(page) : nil;
    NSString *label = snap.label;
    UIView *heading = label.length ? itemIdentifier(cell.contentView, @"Components.UI.SectionHeadingHome") : nil;
    BOOL isPopular = heading && SGRArtistClassifyHeading(SGRFirstLabelText(heading)) == SGRArtistSectionPopular;
    SGRArtistLikedPopularChip *chip = objc_getAssociatedObject(cell, &kPopularChipKey);
    if (!isPopular) {
        if (chip) {
            [chip removeFromSuperview];
            objc_setAssociatedObject(cell, &kPopularChipKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!chip) {
        chip = [SGRArtistLikedPopularChip new];
        objc_setAssociatedObject(cell, &kPopularChipKey, chip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    snap.popularCell = cell;
    chip.page = page;
    [chip showLabel:label];
    if (chip.superview != cell.contentView) [cell.contentView addSubview:chip];
    CGSize fit = [chip sizeThatFits:CGSizeMake(MAX(0, cell.contentView.bounds.size.width * 0.45), 28)];
    BOOL rtl = cell.contentView.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = rtl ? SGRSideMargin : cell.contentView.bounds.size.width - SGRSideMargin - fit.width;
    CGFloat y = round((cell.contentView.bounds.size.height - fit.height) / 2);
    CGRect frame = CGRectMake(x, y, fit.width, fit.height);
    if (!CGRectEqualToRect(chip.frame, frame)) chip.frame = frame;
}
static void placeMore(UICollectionViewCell *cell) {
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(cell.traitCollection.preferredContentSizeCategory);
    if (!large && !objc_getAssociatedObject(cell, &kMoreMovedKey)) return;
    UIView *title = itemView(cell, ^BOOL(UIView *v) { return SGClassEndsWith(v.class, @"RetrievalRowElementUI9TitleView"); });
    if (!title) return;
    objc_setAssociatedObject(cell, &kMoreMovedKey, large ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [cell.contentView layoutIfNeeded];
    SGRRowPlaceMore(cell.contentView, title);
}

typedef NS_ENUM(NSInteger, SGRArtistCell) {
    SGRArtistCellOther,
    SGRArtistCellSpacer,
    SGRArtistCellHeading,
    SGRArtistCellLatest,
    SGRArtistCellNavigation,
    SGRArtistCellLiked,
    // The sections with a switch, from here on: dropped with their heading and spacer while it is on.
    SGRArtistCellVideos,
    SGRArtistCellPick,
    SGRArtistCellCountdown,
    SGRArtistCellAbout,
    SGRArtistCellHiddenHeading,
};
static BOOL hidden[SGRArtistCellHiddenHeading + 1];   // by kind, read at launch
static __unsafe_unretained NSString *const dropped[] = {nil, nil, nil, nil, nil, nil, @"the videos", @"the Artist pick", @"the Release Countdown", @"About", @"a hidden section"};

static BOOL sectionHeadingHidden(SGRArtistSectionKind kind) {
    switch (kind) {
        case SGRArtistSectionPopular: return SGHidden(SGRKeyArtistHidePopular);
        case SGRArtistSectionLatest: return SGHidden(SGRKeyArtistHideLatest);
        case SGRArtistSectionAlbums: return SGHidden(SGRKeyArtistHideAlbums);
        case SGRArtistSectionSingles: return SGHidden(SGRKeyArtistHideSingles);
        case SGRArtistSectionCompilations: return SGHidden(SGRKeyArtistHideCompilations);
        case SGRArtistSectionAppearsOn: return SGHidden(SGRKeyArtistHideAppears);
        default: return NO;
    }
}

// SGRArtistDiscography filters these categories itself once it owns the run under their heading.
static BOOL discographyCategory(SGRArtistSectionKind kind) {
    return kind == SGRArtistSectionAlbums || kind == SGRArtistSectionSingles ||
        kind == SGRArtistSectionCompilations || kind == SGRArtistSectionAppearsOn;
}

static NSMutableDictionary<NSIndexPath *, NSNumber *> *headingKindsOf(UICollectionView *list) {
    NSMutableDictionary *map = objc_getAssociatedObject(list, &kHeadingKindKey);
    if (!map) {
        map = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, &kHeadingKindKey, map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return map;
}

static BOOL underHiddenHeading(UICollectionView *list, NSIndexPath *path, NSIndexPath *discographyHeading) {
    NSDictionary *kinds = objc_getAssociatedObject(list, &kKindsKey);
    NSDictionary *headings = objc_getAssociatedObject(list, &kHeadingKindKey);
    if (!headings.count) return NO;
    for (NSIndexPath *cursor = neighbor(list, path, -1); cursor; cursor = neighbor(list, cursor, -1)) {
        SGRArtistCell k = [kinds[cursor] integerValue];
        if (k == SGRArtistCellHeading || k == SGRArtistCellHiddenHeading) {
            if ([cursor isEqual:discographyHeading]) return NO;
            return sectionHeadingHidden([headings[cursor] integerValue]);
        }
        if (k == SGRArtistCellSpacer) return NO;
    }
    return NO;
}

static BOOL listenersInAbout;
static NSInteger popularLimit;

BOOL SGRArtistListenersInAbout(void) {
    return listenersInAbout && !hidden[SGRArtistCellAbout];
}

static NSString *const pickID = @"Components.UI.PinnedItemUI";
static NSString *const countdownID = @"Components.UI.UpcomingReleaseRow";
static NSString *const headingID = @"Components.UI.SectionHeadingHome";
static NSString *const loadedRowID = @"Components.UI.RetrievalRowElementUI_Loaded";
static NSString *const navigationID = @"Components.UI.NavigationButtonHome";
static BOOL latestElement(UIView *view);

static SGRArtistCell kindOf(UIView *content, CGFloat height) {
    __block SGRArtistCell kind = SGRArtistCellOther;
    __block BOOL empty = YES;
    itemView(content, ^BOOL(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        if (!identifier.length) return NO;
        empty = NO;
        if ([identifier isEqualToString:@"Components.UI.MusicVideoShelfHeader"] ||
            [identifier isEqualToString:@"Music-Videos.Video-Card-Carousel"] ||
            [identifier isEqualToString:@"WatchFeedCarouselEntryPointElement"]) kind = SGRArtistCellVideos;
        else if ([identifier isEqualToString:pickID]) kind = SGRArtistCellPick;
        else if ([identifier isEqualToString:countdownID]) kind = SGRArtistCellCountdown;
        else if ([identifier hasPrefix:@"Components.UI.CreatorBiographyCard"]) kind = SGRArtistCellAbout;
        else if ([identifier isEqualToString:@"Components.UI.LikedSongs.Row"]) kind = SGRArtistCellLiked;
        else if ([identifier isEqualToString:headingID]) kind = SGRArtistCellHeading;
        else if (latestElement(v)) kind = SGRArtistCellLatest;
        else if (v == content && [identifier isEqual:navigationID]) kind = SGRArtistCellNavigation;
        return kind != SGRArtistCellOther;
    });
    if (empty && height <= 16.5 && content.subviews.count <= 1) kind = SGRArtistCellSpacer;
    return kind;
}

static NSMutableDictionary<NSIndexPath *, NSNumber *> *kindsOf(UICollectionView *list) {
    NSMutableDictionary *kinds = objc_getAssociatedObject(list, &kKindsKey);
    if (!kinds) {
        kinds = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, &kKindsKey, kinds, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return kinds;
}

static NSMutableSet<NSIndexPath *> *droppedOf(UICollectionView *list) {
    NSMutableSet *dropped = objc_getAssociatedObject(list, &kDroppedKey);
    if (!dropped) {
        dropped = [NSMutableSet set];
        objc_setAssociatedObject(list, &kDroppedKey, dropped, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return dropped;
}

static UICollectionView *listOf(UIView *cell) {
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) return (UICollectionView *)v;
    }
    return nil;
}

static char kPageListKey;

// Bumped each time a different page is found. A cell measured before Spotify names its page keeps a NO only until then.
static NSInteger pagesFound;
static __weak UIView *lastPage;

static UIView *listPage(UICollectionViewCell *cell) {
    UICollectionView *list = listOf(cell);
    return list && !listOf(list) ? SGRArtistPageOf(cell) : nil;
}

// Whether the cell is a row of the page's own list: a card inside a carousel is a cell of the same class, and its row
// decides. Worked out once the cell is in a window and kept on it, since a cell never leaves its list nor the list its
// page; every cell of the class asks on every pass, Home's and Search's included. Kept as -1 for YES, or as
// pagesFound when it said NO.
static BOOL onPageList(UICollectionViewCell *cell) {
    NSNumber *known = objc_getAssociatedObject(cell, &kPageListKey);
    if (known.integerValue == -1) return YES;
    if (known && known.integerValue == pagesFound) return NO;
    UIView *page = listPage(cell);
    if (page && page != lastPage) {
        lastPage = page;
        pagesFound++;
    }
    if (cell.window) objc_setAssociatedObject(cell, &kPageListKey, @(page ? -1 : pagesFound), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return page != nil;
}

static NSIndexPath *neighbor(UICollectionView *list, NSIndexPath *path, NSInteger step) {
    NSInteger section = path.section, item = path.item + step;
    if (step < 0) {
        while (item < 0 && section > 0) item += [list numberOfItemsInSection:--section];
        if (item < 0) return nil;
    } else {
        while (section < list.numberOfSections && item >= [list numberOfItemsInSection:section]) {
            section++;
            item = 0;
        }
        if (section >= list.numberOfSections) return nil;
    }
    return [NSIndexPath indexPathForItem:item inSection:section];
}

// A heading follows its content's suppression, and a spacer follows its heading's.
static void updateSuppression(UICollectionView *list, NSIndexPath *path) {
    NSDictionary *kinds = kindsOf(list);
    NSMutableSet *dropped = droppedOf(list);
    NSMutableSet *pending = objc_getAssociatedObject(list, &kInvalidateKey);
    BOOL scheduled = pending != nil;
    [pending removeObject:path];
    NSIndexPath *next = nil;
    for (NSIndexPath *item = path; item; item = neighbor(list, item, -1)) {
        SGRArtistCell kind = [kinds[item] integerValue];
        BOOL heading = kind == SGRArtistCellHeading, spacer = kind == SGRArtistCellSpacer;
        if (next && !heading && !spacer) break;
        BOOL hide = kind >= SGRArtistCellVideos;
        if (heading || spacer) {
            if (!next) next = neighbor(list, item, 1);
            NSInteger following = next ? [kinds[next] integerValue] : SGRArtistCellOther;
            hide = heading ? following >= SGRArtistCellVideos :
                (following == SGRArtistCellHeading || following == SGRArtistCellHiddenHeading) && [dropped containsObject:next];
        }
        if ([dropped containsObject:item] != hide) {
            if (hide) [dropped addObject:item];
            else [dropped removeObject:item];
            if (item != path) {
                if (!pending) pending = [NSMutableSet set];
                [pending addObject:item];
            }
        } else if (item != path) break;
        if (item != path && spacer) break;
        next = item;
    }
    if (scheduled || !pending.count) return;
    objc_setAssociatedObject(list, &kInvalidateKey, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionView *current = weakList;
        if (objc_getAssociatedObject(current, &kInvalidateKey) != pending) return;
        objc_setAssociatedObject(current, &kInvalidateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([current.collectionViewLayout isKindOfClass:UICollectionViewCompositionalLayout.class]) {
            for (NSIndexPath *item in pending.allObjects) {
                if (![droppedOf(current) containsObject:item]) continue;
                SGRFitHeight(current.collectionViewLayout, item, 0);
                [pending removeObject:item];
            }
        }
        SGRRefitItems(current, pending.allObjects);
    });
}

@interface SGRReleaseSizes : NSObject
@property (nonatomic) CGFloat height;
@property (nonatomic) CGFloat headingHeight;
@property (nonatomic) CGFloat width;
@property (nonatomic, copy) NSString *category;
@property (nonatomic) BOOL scheduled;
@property (nonatomic) BOOL filtering;
@property (nonatomic, strong) NSDictionary<NSIndexPath *, id> *rows;
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, id> *measured;
@property (nonatomic, strong) SGRArtistDiscography *shelves;
@property (nonatomic, strong) NSIndexPath *host, *previousHost, *nativeHeading, *nativeLatest, *footer;
@property (nonatomic, copy) NSString *hostAlbum, *scan;
@property (nonatomic, strong) NSDictionary<NSIndexPath *, NSString *> *slots;
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, NSNumber *> *natural;
@property (nonatomic, strong) NSMutableSet<NSIndexPath *> *emptySectionItems;
@property (nonatomic, strong) NSMutableSet<NSArray *> *failures;
@property (nonatomic) BOOL loggedMount;
@property (nonatomic, strong) NSMutableSet<NSIndexPath *> *cards;
@property (nonatomic, strong) NSIndexPath *previewPath, *lessPath;
@property (nonatomic, strong) UIView *previewSnapshot;
@property (nonatomic, copy) NSString *previewArtist, *previewCategory;
@property (nonatomic) CGFloat previewHeight, previewWidth;
@property (nonatomic) NSUInteger previewGeneration;
@property (nonatomic, weak) UICollectionView *pendingList;
@property (nonatomic, weak) UIPanGestureRecognizer *previewPan;
- (void)previewScrolled:(UIPanGestureRecognizer *)pan;
@end

static char kReleaseSizesKey;
static UIViewController *showAllController(UICollectionView *list);
static void scheduleReleaseFit(UICollectionView *list, SGRReleaseSizes *sizes);
static void mountShelves(UICollectionViewCell *cell, SGRReleaseSizes *sizes, CGFloat natural);

static CGFloat previewInset(SGRReleaseSizes *sizes, NSIndexPath *path) {
    return sizes.pendingList && [sizes.nativeHeading isEqual:path] ? sizes.previewHeight : 0;
}

static CGFloat releaseHeight(SGRReleaseSizes *sizes, NSIndexPath *path) {
    return previewInset(sizes, path) + ([path isEqual:sizes.host] ? sizes.shelves.height : 0);
}

static BOOL previewMatches(UICollectionView *list, SGRReleaseSizes *sizes) {
    return sizes.previewPath && sizes.previewHeight > 0 && sizes.previewWidth == list.bounds.size.width &&
        [sizes.previewCategory isEqual:list.traitCollection.preferredContentSizeCategory] &&
        [sizes.previewArtist isEqual:SGRArtistPageArtist(SGRArtistPageOf(list), NULL)];
}

typedef NS_ENUM(NSInteger, SGRPreviewEnd) { SGRPreviewCancel, SGRPreviewTransfer, SGRPreviewDiscard };

static void finishPreview(SGRReleaseSizes *sizes, SGRPreviewEnd end) {
    UICollectionView *list = sizes.pendingList;
    [sizes.previewSnapshot removeFromSuperview];
    sizes.previewSnapshot = nil;
    if (!list) return;
    sizes.pendingList = nil;
    sizes.previewGeneration++;
    [sizes.previewPan removeTarget:sizes action:@selector(previewScrolled:)];
    sizes.previewPan = nil;
    NSIndexPath *heading = sizes.nativeHeading;
    if (!heading || objc_getAssociatedObject(list, &kReleaseSizesKey) != sizes) return;
    if ([heading isEqual:sizes.host]) {
        sizes.shelves.frame = CGRectMake(0, 0, sizes.shelves.bounds.size.width, sizes.shelves.height);
        [sizes.shelves.superview setNeedsLayout];
    }
    CGFloat height = releaseHeight(sizes, heading);
    if (end == SGRPreviewTransfer) {
        SGRPageMeasurements(list.collectionViewLayout).sgr_pageRowHeights[heading] = @(height);
    } else if (end == SGRPreviewCancel) {
        SGRFitHeight(list.collectionViewLayout, heading, height);
        [list setNeedsLayout];
    }
    sizes.previewPath = nil;
#if SG_DRIVER
    SGLog(@"artist disc: preview %@ heading=%@ height=%.1f", end == SGRPreviewTransfer ? @"transfer" : @"cancel", heading, height);
#endif
}

@implementation SGRReleaseSizes
- (void)previewScrolled:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged)
        finishPreview(self, SGRPreviewCancel);
}
@end

// Spotify deletes the expanded run before it inserts the combined sixth track and More.
// Until that second snapshot, the release heading owns the missing preview's space.
static void reservePreview(UICollectionView *list, SGRReleaseSizes *sizes) {
    sizes.pendingList = list;
    if (sizes.previewSnapshot) [list addSubview:sizes.previewSnapshot];
    NSUInteger generation = ++sizes.previewGeneration;
    UIScrollView *overlay = (id)SGRFindByIdentifier(SGRArtistPageOf(list), @"PCFFTabLayoutViewController.overlayScrollView", NULL);
    sizes.previewPan = [overlay isKindOfClass:UIScrollView.class] ? overlay.panGestureRecognizer : list.panGestureRecognizer;
    [sizes.previewPan addTarget:sizes action:@selector(previewScrolled:)];
    __weak SGRReleaseSizes *weakSizes = sizes;
    // A cancelled Spotify request may never deliver the preview.
    const NSTimeInterval previewExpirySeconds = 0.45;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, previewExpirySeconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        SGRReleaseSizes *current = weakSizes;
        if (current.previewGeneration == generation) finishPreview(current, SGRPreviewCancel);
    });
#if SG_DRIVER
    SGLog(@"artist disc: preview reserve heading=%@ height=%.1f", sizes.nativeHeading, sizes.previewHeight);
#endif
}

static void recordKind(UICollectionView *list, NSIndexPath *path, SGRArtistCell kind) {
    NSMutableDictionary *kinds = kindsOf(list);
    SGRArtistCell previous = [kinds[path] integerValue];
    if (kinds[path] && previous == kind) return;
    kinds[path] = @(kind);
    updateSuppression(list, path);
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    if ((!sizes.rows && (kind != SGRArtistCellOther || previous != SGRArtistCellOther)) ||
        kind == SGRArtistCellHeading || previous == SGRArtistCellHeading ||
        kind == SGRArtistCellLatest || previous == SGRArtistCellLatest ||
        kind == SGRArtistCellNavigation || previous == SGRArtistCellNavigation ||
        kind == SGRArtistCellSpacer || previous == SGRArtistCellSpacer)
        scheduleReleaseFit(list, sizes);
}

static void forgetKinds(UICollectionView *list, NSIndexPath *first) {
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    // A discarded heading no longer owns its path in the new snapshot.
    finishPreview(sizes, first && [sizes.nativeHeading compare:first] == NSOrderedAscending ? SGRPreviewCancel : SGRPreviewDiscard);
    sizes.previewPath = sizes.lessPath = nil;
    if (sizes.shelves.superview && (!first || [sizes.host compare:first] != NSOrderedAscending))
        mountShelves((id)sizes.shelves.superview, nil, 0);
    if (sizes && !first) {
        [sizes.shelves invalidate];
        objc_setAssociatedObject(list, &kReleaseSizesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (sizes) {
        sizes.rows = nil;
        [sizes.emptySectionItems removeAllObjects];
        for (NSIndexPath *path in sizes.measured.allKeys) {
            if ([path compare:first] == NSOrderedAscending) continue;
            [sizes.measured removeObjectForKey:path];
            [sizes.cards removeObject:path];
        }
        for (NSIndexPath *path in sizes.natural.allKeys)
            if ([path compare:first] != NSOrderedAscending) [sizes.natural removeObjectForKey:path];
        // An offscreen Show all update may not fit another cell to trigger a new snapshot.
        scheduleReleaseFit(list, sizes);
    }
    if (!objc_getAssociatedObject(list, &kKindsKey)) return;
    if (first) {
        NSMutableDictionary *kinds = kindsOf(list);
        NSMutableDictionary *headings = objc_getAssociatedObject(list, &kHeadingKindKey);
        for (NSIndexPath *path in kinds.allKeys) {
            if ([path compare:first] == NSOrderedAscending) continue;
            [kinds removeObjectForKey:path];
            [headings removeObjectForKey:path];
            [droppedOf(list) removeObject:path];
            [objc_getAssociatedObject(list, &kInvalidateKey) removeObject:path];
        }
        updateSuppression(list, first);
        return;
    }
    objc_setAssociatedObject(list, &kKindsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kHeadingKindKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kDroppedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kInvalidateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL SGRArtistHasPopularToggle(UICollectionView *list) {
    if (!objc_getAssociatedObject(list, &kKindsKey) || !SGRArtistPageOf(list)) return NO;
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    if (sizes.pendingList) {
        if (previewMatches(list, sizes)) return YES;
        finishPreview(sizes, SGRPreviewCancel);
    }
    sizes.lessPath = nil;
    for (UICollectionViewCell *cell in list.visibleCells) {
        if (cell.contentView.hidden || !SGPopularButton(cell)) continue;
        if (sizes && !popularLimit) {
            SGPopularSong song = SGPopularSongIn(cell.contentView);
            NSIndexPath *path = [list indexPathForCell:cell];
            if (song.more && song.rank == SGPopularCollapsed + 1 && cell.bounds.size.height > 0) {
                sizes.previewPath = path;
                sizes.previewHeight = cell.bounds.size.height;
                sizes.previewWidth = list.bounds.size.width;
                sizes.previewCategory = list.traitCollection.preferredContentSizeCategory;
                sizes.previewArtist = SGRArtistPageArtist(SGRArtistPageOf(list), NULL);
                // Keep only the rendered preview, never the reusable cell or its actions.
                UIView *snapshot = [cell snapshotViewAfterScreenUpdates:NO];
                snapshot.userInteractionEnabled = NO;
                snapshot.accessibilityElementsHidden = YES;
                sizes.previewSnapshot = snapshot;
            } else if (song.less) {
                sizes.lessPath = path;
                if (sizes.previewSnapshot && previewMatches(list, sizes) && path.section == sizes.previewPath.section &&
                    path.item > sizes.previewPath.item) {
                    UICollectionViewLayoutAttributes *sixth = [list layoutAttributesForItemAtIndexPath:sizes.previewPath];
                    if (sixth) {
                        CGRect frame = sixth.frame;
                        frame.size.height = sizes.previewHeight;
                        sizes.previewSnapshot.frame = frame;
                    } else sizes.previewSnapshot = nil;
                }
            }
        }
        return YES;
    }
    return NO;
}

// Popular edits precede the release run. UIKit moves surviving cells without necessarily
// fitting them again, so move their measurements and ownership together, including zeroes.
static BOOL updateArtistRows(UICollectionView *list, NSArray<UICollectionViewUpdateItem *> *updates) {
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    NSIndexPath *heading = sizes.nativeHeading;
    NSIndexPath *first = SGRFirstChangedItem(updates);
#if SG_DRIVER
    for (UICollectionViewUpdateItem *update in updates)
        SGLog(@"artist disc: batch animated=%d heading=%@ action=%ld %@ -> %@", UIView.areAnimationsEnabled, heading,
              (long)update.updateAction, update.indexPathBeforeUpdate, update.indexPathAfterUpdate);
#endif
    if (!heading || !first || first.section > heading.section) {
        forgetKinds(list, first);
        return NO;
    }
    BOOL deletesOnly = YES;
    NSMutableIndexSet *removed = [NSMutableIndexSet indexSet], *inserted = [NSMutableIndexSet indexSet];
    for (UICollectionViewUpdateItem *update in updates) {
        if (update.updateAction != UICollectionUpdateActionDelete) deletesOnly = NO;
        NSIndexPath *before = update.indexPathBeforeUpdate, *after = update.indexPathAfterUpdate;
        if ((before && (before.item == NSNotFound || before.section != first.section || [before compare:heading] != NSOrderedAscending)) ||
            (after && (after.item == NSNotFound || after.section != first.section))) {
            forgetKinds(list, first);
            return NO;
        }
        if (before) [removed addIndex:before.item];
        if (after) [inserted addIndex:after.item];
    }
    NSInteger delta = (NSInteger)inserted.count - (NSInteger)removed.count;
    if (heading.section == first.section && inserted.count && (NSInteger)inserted.lastIndex >= heading.item + delta) {
        forgetKinds(list, first);
        return NO;
    }
    BOOL transfer = sizes.pendingList && updates.count == 1 && updates.firstObject.updateAction == UICollectionUpdateActionInsert &&
        [updates.firstObject.indexPathAfterUpdate isEqual:sizes.previewPath] && previewMatches(list, sizes);
    BOOL reserve = !popularLimit && sizes.lessPath && deletesOnly &&
        heading.section == first.section && [first isEqual:sizes.previewPath] &&
        sizes.lessPath.section == first.section && [removed containsIndex:sizes.lessPath.item] &&
        removed.lastIndex + 1 == (NSUInteger)heading.item && removed.count == (NSUInteger)(heading.item - first.item) &&
        sizes.host && sizes.shelves.albums.count && [sizes.shelves.artist isEqual:sizes.previewArtist] && previewMatches(list, sizes);
    if (sizes.lessPath && !reserve && [removed containsIndex:sizes.lessPath.item]) sizes.previewSnapshot = nil;
    sizes.lessPath = nil;
    NSIndexPath *(^move)(NSIndexPath *) = ^NSIndexPath *(NSIndexPath *path) {
        if (!path || path.section != first.section || path.item < first.item) return path;
        if ([removed containsIndex:path.item]) return nil;
        NSInteger item = path.item - [removed countOfIndexesInRange:NSMakeRange(0, path.item)];
        for (NSUInteger index = inserted.firstIndex; index != NSNotFound && index <= (NSUInteger)item;
             index = [inserted indexGreaterThanIndex:index]) item++;
        return [NSIndexPath indexPathForItem:item inSection:path.section];
    };
    NSMutableDictionary *(^remap)(NSDictionary *) = ^NSMutableDictionary *(NSDictionary *values) {
        NSMutableDictionary *next = [NSMutableDictionary dictionary];
        for (NSIndexPath *path in values) {
            NSIndexPath *target = move(path);
            if (target) next[target] = values[path];
        }
        return next;
    };
    void (^moveSet)(NSMutableSet *) = ^(NSMutableSet *paths) {
        NSArray *previous = paths.allObjects;
        [paths removeAllObjects];
        for (NSIndexPath *path in previous) {
            NSIndexPath *target = move(path);
            if (target) [paths addObject:target];
        }
    };
    NSMutableDictionary *kinds = kindsOf(list), *headings = headingKindsOf(list);
    [kinds setDictionary:remap(kinds)];
    [headings setDictionary:remap(headings)];
    moveSet(droppedOf(list));
    moveSet(objc_getAssociatedObject(list, &kInvalidateKey));
    moveSet(sizes.cards);
    moveSet(sizes.emptySectionItems);
    sizes.rows = nil;
    sizes.measured = remap(sizes.measured);
    sizes.natural = remap(sizes.natural);
    sizes.slots = remap(sizes.slots);
    sizes.previousHost = sizes.host;
    sizes.host = move(sizes.host);
#if SG_DRIVER
    SGLog(@"artist disc: remapped host %@ -> %@", sizes.previousHost, sizes.host);
#endif
    sizes.nativeHeading = move(heading);
    sizes.nativeLatest = move(sizes.nativeLatest);
    sizes.footer = move(sizes.footer);
    SGRPageRowSizes *rows = SGRPageMeasurements(list.collectionViewLayout);
    rows.sgr_pageRowHeights = remap(rows.sgr_pageRowHeights);
    if (sizes.pendingList) {
        finishPreview(sizes, transfer ? SGRPreviewTransfer : SGRPreviewCancel);
        if (transfer) rows.sgr_pageRowHeights[first] = @(sizes.previewHeight);
    } else if (reserve) {
        reservePreview(list, sizes);
        rows.sgr_pageRowHeights[sizes.nativeHeading] = @(releaseHeight(sizes, sizes.nativeHeading));
        if ([sizes.host isEqual:sizes.nativeHeading]) [sizes.shelves.superview setNeedsLayout];
    }
    scheduleReleaseFit(list, sizes);
    return YES;
}

%hook UICollectionView
- (void)didMoveToWindow {
    %orig;
    UICollectionView *list = (UICollectionView *)self;
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    if (!sizes) return;
    if (list.window) scheduleReleaseFit(list, sizes);
    else {
        finishPreview(sizes, SGRPreviewCancel);
        sizes.previewPath = sizes.lessPath = nil;
        [sizes.shelves invalidate];
        if (!sizes.shelves.albums) sizes.shelves = nil;
    }
}
- (void)reloadData {
    forgetKinds((UICollectionView *)self, nil);
    %orig;
}
%end

%hook UICollectionViewLayout
- (void)prepareForCollectionViewUpdates:(NSArray<UICollectionViewUpdateItem *> *)updates {
    UICollectionView *list = ((UICollectionViewLayout *)self).collectionView;
    if (updates.count && !SGRPageMeasurements((id)self).updateRows &&
        (objc_getAssociatedObject(list, &kKindsKey) || objc_getAssociatedObject(list, &kReleaseSizesKey)))
        forgetKinds(list, SGRFirstChangedItem(updates));
    %orig;
}
%end

static NSMutableSet<NSString *> *sg_loggedMessages;
static UIView *itemView(UIView *view, BOOL (^matches)(UIView *)) {
    if (!view) return nil;
    if (matches(view)) return view;
    if ([view isKindOfClass:UIScrollView.class]) return nil;
    for (UIView *child in view.subviews) {
        UIView *found = itemView(child, matches);
        if (found) return found;
    }
    return nil;
}

static UIView *itemIdentifier(UIView *view, NSString *identifier) {
    return itemView(view, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:identifier]; });
}

#import "ArtistSectionStyle.h"

static NSString *visiblePopularURI(UIView *cell, UIView **listRow, UIView **art, UIView **wrapper, UIView **rank) {
    UIView *loaded = itemIdentifier(cell, loadedRowID);
    UIView *row = itemView(loaded, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"Encore.ListRow"] || [NSStringFromClass(v.class) hasSuffix:@"ListRow"];
    });
    UIView *leading = itemView(row, ^BOOL(UIView *v) {
        return [NSStringFromClass(v.class) containsString:@"LeadingView"] || [v.accessibilityIdentifier hasSuffix:@".LeadingView"];
    });
    if (!itemView(leading, ^BOOL(UIView *sub) {
        return [sub isKindOfClass:UILabel.class] && ((UILabel *)sub).text.integerValue > 0;
    })) return nil;
    *art = itemIdentifier(row, @"Encore.ImageView");
    if (!*art) return nil;
    NSString *prefix = @"Components.UI.ContextMenuButton-";
    NSString *menu = itemView(row, ^BOOL(UIView *v) { return [v.accessibilityIdentifier hasPrefix:prefix]; }).accessibilityIdentifier;
    if (!menu) return nil;
    NSString *uri = [@"spotify:track:" stringByAppendingString:[menu substringFromIndex:prefix.length]];
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    *wrapper = itemIdentifier(row, @"Components.UI.PlayIndicator");
    if (!*wrapper) return nil;
    *listRow = row;
    if (rank) *rank = leading;
    // A faded rank still needs its watch: it can reappear without a cell layout.
    return SGRVisibleThroughRow(leading, row) ? uri : nil;
}

static void popularBars(UICollectionViewCell *cell) {
    BOOL covers = [SGRExtraCovers() watch:cell], bars = SGRPlayingBarsEnabled();
    UIView *row = nil, *art = nil, *wrapper = nil, *leading = nil;
    NSString *uri = covers || bars ? visiblePopularURI(cell, &row, &art, &wrapper, &leading) : nil;
    if (covers) {
        __weak UIView *weakCell = cell, *weakArt = art;
        [SGRExtraCovers() trackRow:cell artwork:uri ? art : nil track:uri valid:^BOOL {
            UIView *liveRow, *liveArt, *liveWrapper;
            NSString *live = visiblePopularURI(weakCell, &liveRow, &liveArt, &liveWrapper, NULL);
            return [uri isEqual:live] && liveArt == weakArt;
        }];
    }
    SGRWatchBarsRow(cell, SGRBarsArtist);
    if (bars) {
        UICollectionView *list = listOf(cell);
        SGRObserveIndicator(cell, wrapper, row, leading, list, uri);
        if ([uri isEqual:SGURIString(SGPlayerState().track.URI)] && SGRVisibleThroughRow(wrapper, row)) {
            for (UICollectionViewCell *other in list.visibleCells) {
                if (other == cell) continue;
                UIView *otherRow, *otherArt, *otherWrapper;
                if ([uri isEqual:visiblePopularURI(other, &otherRow, &otherArt, &otherWrapper, NULL)] && SGRVisibleThroughRow(otherWrapper, otherRow)) {
                    SGRWithdrawBars(other);
                    SGRWithdrawBars(cell);
                    return;
                }
            }
            SGRArtworkBars(cell, row, art, wrapper);
            return;
        }
    }
    SGRWithdrawBars(cell);
}
#define kLogFormat @"redesign artist: %@"

#pragma mark - releases the user hid

static Class releasesController;   // CreatorPages_ReleasesPageImpl.ReleasesViewController, Show all's (9.2.2, 9.2.4)
static NSHashTable<UICollectionView *> *releaseLists;   // lists asked for an artist's releases, asked again on a change
static char kHoldKey;

static UIViewController *showAllController(UICollectionView *list) {
    if (!releasesController || ![list.accessibilityIdentifier isEqualToString:@"Releases.Page.CollectionView"]) return nil;
    UIResponder *responder = list.nextResponder;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    return [responder isKindOfClass:releasesController] ? (UIViewController *)responder : nil;
}

static UIView *showAllOrigin(UICollectionView *list) {
    return SGRArtistReleasesOrigin(showAllController(list));
}

// The cell's content view is the ElementContentView its content configuration made (9.2.2: CollectionViewCell >
// ElementContentView > ElementView).
static id releaseRow(UICollectionViewCell *cell) {
    id row = [NSClassFromString(@"SGRArtistReleaseRow") rowOf:cell.contentView];
    return row == NSNull.null || SGSpotifyValidURI(row, @"album") ? row : nil;
}

// The artist page whose releases the list `cell` is in lists: the page of its own Music list, or the one a Show all
// was opened from.
static UIView *releasesPage(UICollectionViewCell *cell, BOOL onPage) {
    return onPage ? SGRArtistPageOf(cell) : showAllOrigin(listOf(cell));
}

static char kShelvesKey;

static void mountShelves(UICollectionViewCell *cell, SGRReleaseSizes *sizes, CGFloat natural) {
    SGRArtistDiscography *shelves = sizes.shelves;
    SGRArtistDiscography *previous = objc_getAssociatedObject(cell, &kShelvesKey);
    if (previous && previous != shelves) {
        if (previous.superview == cell) [previous removeFromSuperview];
        SGRRestoreCell(cell, &kSettledKey);
        objc_setAssociatedObject(cell, &kShelvesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!shelves) return;
    SGRCollapseCell(cell, natural, &kSettledKey);
    cell.accessibilityElementsHidden = NO;
    shelves.semanticContentAttribute = listOf(cell).semanticContentAttribute;
    BOOL mounting = shelves.superview != cell;
    if (mounting) [cell addSubview:shelves];
    CGFloat inset = previewInset(sizes, sizes.host);
    shelves.frame = inset ? CGRectMake(0, inset, cell.bounds.size.width, shelves.height) : cell.bounds;
    objc_setAssociatedObject(cell, &kShelvesKey, shelves, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (mounting) SGRArtistSupplyCellEvidence(cell);
}

// UIKit fits a retained host at its destination while indexPathForCell still reports its source.
static NSIndexPath *hostPath(UICollectionViewCell *cell, UICollectionView *list, SGRReleaseSizes *sizes) {
    NSIndexPath *live = [list indexPathForCell:cell];
    if (sizes.shelves.superview == cell && [sizes.previousHost isEqual:live]) return sizes.host;
    return live;
}

static BOOL matchesHost(UICollectionViewCell *cell, UICollectionView *list, SGRReleaseSizes *sizes, NSIndexPath *path) {
    if (!cell || !sizes.host || ![sizes.host isEqual:path] || listOf(cell) != list ||
        objc_getAssociatedObject(list, &kReleaseSizesKey) != sizes || !sizes.shelves.albums.count ||
        ![sizes.shelves.artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(list), NULL)]) return NO;
    NSIndexPath *live = hostPath(cell, list, sizes);
    if (live && ![live isEqual:path]) return NO;
    if (sizes.hostAlbum) return [sizes.hostAlbum isEqual:releaseRow(cell)] && !sectionCard(cell);
    return itemIdentifier(cell.contentView, headingID) != nil;
}

static BOOL applyHost(UICollectionViewCell *cell, UICollectionView *list, SGRReleaseSizes *sizes, NSIndexPath *path) {
    if (!matchesHost(cell, list, sizes, path)) {
        mountShelves(cell, nil, 0);
        return NO;
    }
    mountShelves(cell, sizes, [sizes.natural[path] doubleValue]);
    if (!sizes.loggedMount && cell.window && !CGRectIsEmpty(sizes.shelves.frame) && sizes.shelves.height > 0) {
        sizes.loggedMount = YES;
        NSUInteger collapsed = sizes.slots.count + (sizes.hostAlbum != nil) + (sizes.footer != nil);
        SGLog(@"artist disc: mounted host=%@ height=%.0f collapsed=%lu", path, sizes.shelves.height, (unsigned long)collapsed);
    }
    return YES;
}

static BOOL ordinarySlot(NSDictionary *rows, NSDictionary *kinds, SGRReleaseSizes *sizes, NSIndexPath *path) {
    return path && [kinds[path] integerValue] == SGRArtistCellOther &&
        ![sizes.cards containsObject:path] && SGSpotifyValidURI(rows[path], @"album");
}

static BOOL activateDiscography(UICollectionView *list, SGRReleaseSizes *sizes) {
    if (!list || !sizes.host || objc_getAssociatedObject(list, &kReleaseSizesKey) != sizes) return NO;
    for (NSIndexPath *path in @[sizes.nativeHeading, sizes.footer ?: (id)NSNull.null]) {
        if ((id)path == NSNull.null) continue;
        UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
        UIView *button = itemIdentifier(cell.contentView, navigationID);
        if (button && !button.hidden && button.bounds.size.width > 0 && SGRActivate(button)) return YES;
    }
    return NO;
}

// Snapshot gaps are non-release items. Without a snapshot a gap could still be a visible album.
static BOOL hiddenRun(UICollectionView *list, SGRReleaseSizes *sizes, NSIndexPath *heading,
                      NSDictionary *rows, NSDictionary *hiddenAlbums, NSDictionary *kinds) {
    BOOL found = NO;
    for (NSIndexPath *p = neighbor(list, heading, 1); p; p = neighbor(list, p, 1)) {
        id row = rows[p];
        if (row == NSNull.null) break;
        if (kinds && !row) {
            NSInteger kind = [kinds[p] integerValue];
            return found && (kind == SGRArtistCellNavigation || kind == SGRArtistCellSpacer || kind == SGRArtistCellHeading);
        }
        if (!row && sizes.rows) continue;
        if (!row || !hiddenAlbums[row]) return NO;
        found = YES;
    }
    return found;
}

static NSArray<NSIndexPath *> *discographyRows(UICollectionView *list, SGRReleaseSizes *sizes, NSDictionary *rows,
                                             NSIndexPath **heading, NSIndexPath **latest, NSIndexPath **footer) {
    NSDictionary *kinds = kindsOf(list);
    for (NSIndexPath *path in [rows.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (!ordinarySlot(rows, kinds, sizes, path)) continue;
        NSIndexPath *before = neighbor(list, path, -1);
        BOOL hasLatest = before && [kinds[before] integerValue] == SGRArtistCellLatest;
        NSIndexPath *title = hasLatest ? neighbor(list, before, -1) : before;
        SGRArtistCell titleKind = title ? [kinds[title] integerValue] : SGRArtistCellOther;
        NSDictionary *headings = objc_getAssociatedObject(list, &kHeadingKindKey);
        if (titleKind != SGRArtistCellHeading &&
            !(titleKind == SGRArtistCellHiddenHeading && discographyCategory([headings[title] integerValue]))) continue;
        *heading = title;
        *latest = hasLatest ? before : nil;
        NSMutableArray *paths = [NSMutableArray array];
        NSIndexPath *p = path;
        while (ordinarySlot(rows, kinds, sizes, p)) {
            [paths addObject:p];
            p = neighbor(list, p, 1);
        }
        if (p && [kinds[p] integerValue] == SGRArtistCellNavigation) *footer = p;
        return paths;
    }
    return nil;
}

static NSOrderedSet *discographyAlbums(NSArray *paths, NSDictionary *rows, NSIndexPath *latest) {
    NSMutableOrderedSet *albums = [NSMutableOrderedSet orderedSet];
    for (NSIndexPath *path in paths) [albums addObject:rows[path]];
    if (latest && SGSpotifyValidURI(rows[latest], @"album")) [albums addObject:rows[latest]];
    return albums;
}

static NSArray *discographyKey(NSString *artist, NSSet *required, BOOL featured) {
    return artist && required.count ? @[artist, required, @(featured)] : nil;
}

static BOOL matchesRequest(SGRArtistDiscography *shelves, NSArray *key) {
    return [discographyKey(shelves.artist, shelves.required, shelves.includesFeatured) isEqual:key];
}

// UIKit can paint this pass before the queued snapshot fit. Keep the measured heights
// until that fit takes ownership or restores cells that aren't in the snapshot's run.
static void concealFirstRun(UICollectionView *list, SGRReleaseSizes *sizes, UICollectionViewCell *cell,
                            UICollectionViewLayoutAttributes *result) {
    NSString *artist = sizes ? SGRArtistPageArtist(SGRArtistPageOf(list), NULL) : nil;
    if (!artist) return;
    NSDictionary *rows = sizes.rows ?: sizes.measured;
    NSIndexPath *heading = nil, *latest = nil, *footer = nil;
    NSMutableArray *paths = [discographyRows(list, sizes, rows, &heading, &latest, &footer) mutableCopy];
    if (!paths.count) return;
    BOOL featured = SGFlag(SGRKeyFeaturedReleases, NO);
    NSSet *required = discographyAlbums(paths, rows, latest).set;
    NSArray *key = discographyKey(artist, required, featured);
    if ([sizes.failures containsObject:key]) return;
    BOOL ready = sizes.host && matchesRequest(sizes.shelves, key);
    [paths addObject:heading];
    if (footer) [paths addObject:footer];
    if (latest && (ready ? sizes.shelves.showsLatest : featured) && [required containsObject:rows[latest]])
        [paths addObject:latest];
    for (NSIndexPath *path in paths) {
        if (ready && [sizes.host isEqual:path]) continue;
        BOOL fitting = [path isEqual:result.indexPath];
        UICollectionViewCell *native = fitting ? cell : [list cellForItemAtIndexPath:path];
        if (!native || objc_getAssociatedObject(native, &kSettledKey)) continue;
        CGFloat height = fitting ? result.size.height : native.bounds.size.height;
        sizes.natural[path] = @(height);
        SGRCollapseCell(native, height, &kSettledKey);
    }
}

static void updateLatest(UIView *card, UICollectionViewCell *cell, SGRArtistDiscography *shelves) {
    if (!latestElement(card)) return;
    NSString *uri = releaseRow(cell);
    if (!SGSpotifyValidURI(uri, @"album")) return;
    UIView *subtitle = itemIdentifier(card, @"EncoreConsumerMobile.View.Granular.Subtitle");
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(subtitle ?: card, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length && !view.hidden) [labels addObject:(id)view];
    });
    if (!subtitle) {
        if (labels.count < 3) return;
        [labels removeObjectsInRange:NSMakeRange(0, 2)]; // Latest pretitle and release title
    }
    NSDictionary *edit;
    if (shelves) edit = [shelves editForAlbum:uri];
    else {
        NSString *artist = SGRArtistPageArtist(SGRArtistPageOf(cell), NULL);
        edit = artist ? SGRArtistReleaseOverrides(artist)[@"releases"][uri] : nil;
    }
    static char key;
    NSMutableArray *parts = [NSMutableArray array];
    for (UILabel *label in labels) {
        NSArray *saved = objc_getAssociatedObject(label, &key);
        if (saved && ![label.attributedText isEqual:saved[1]]) saved = nil;
        [parts addObject:saved ? [saved[0] string] : label.text];
    }
    NSArray *values = SGRReleaseMetadata(parts, edit);
    for (NSUInteger i = 0; i < labels.count; i++) {
        UILabel *label = labels[i];
        NSArray *saved = objc_getAssociatedObject(label, &key);
        NSAttributedString *original = [label.attributedText isEqual:saved[1]] ? saved[0] : label.attributedText;
        if ([values[i] isEqual:parts[i]]) {
            if (original != label.attributedText) label.attributedText = original;
            objc_setAssociatedObject(label, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (![values[i] isEqual:label.text]) {
            NSMutableAttributedString *text = [original mutableCopy];
            [text replaceCharactersInRange:NSMakeRange(0, text.length) withString:values[i]];
            label.attributedText = text;
            objc_setAssociatedObject(label, &key, @[original, text], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static void fitDiscography(UICollectionView *list, SGRReleaseSizes *sizes, NSDictionary *rows, NSString *artist, NSDictionary *hiddenAlbums) {
    sizes.previousHost = nil;
    NSDictionary *kinds = kindsOf(list);
    NSIndexPath *heading = nil, *latest = nil, *footer = nil;
    NSArray *paths = discographyRows(list, sizes, rows, &heading, &latest, &footer);
    NSIndexPath *host = latest ? paths.firstObject : heading;
    NSMutableDictionary *slots = [NSMutableDictionary dictionary];
    for (NSIndexPath *path in paths) slots[path] = rows[path];
    BOOL featured = SGFlag(SGRKeyFeaturedReleases, NO);
    NSOrderedSet *albums = discographyAlbums(paths, rows, latest);
    NSSet *required = albums.set;
    NSArray *key = discographyKey(artist, required, featured);
    if (sizes.pendingList && (!previewMatches(list, sizes) || ![sizes.nativeHeading isEqual:heading] ||
                              ![sizes.host isEqual:host] || !matchesRequest(sizes.shelves, key)))
        finishPreview(sizes, SGRPreviewCancel);
    if (sizes.shelves && !matchesRequest(sizes.shelves, key)) {
        [sizes.shelves invalidate];
        mountShelves((id)sizes.shelves.superview, nil, 0);
        sizes.shelves = nil;
        sizes.loggedMount = NO;
    }
    if (key && !sizes.shelves && ![sizes.failures containsObject:key]) {
        __weak SGRReleaseSizes *weakSizes = sizes;
        __weak UICollectionView *weakList = list;
        sizes.shelves = [[SGRArtistDiscography alloc] initWithArtist:artist rows:albums.array finished:^{
            SGRReleaseSizes *current = weakSizes;
            if (!current.shelves.albums.count) [current.failures addObject:key];
            scheduleReleaseFit(weakList, current);
        }];
        sizes.shelves.activateNative = ^BOOL { return activateDiscography(weakList, weakSizes); };
        sizes.shelves.heightChanged = ^{ scheduleReleaseFit(weakList, weakSizes); };
    }
    BOOL ready = key && sizes.shelves.albums && [required isSubsetOfSet:sizes.shelves.albums];
    NSString *reason = !artist ? @"no-artist" : !host ? @"no-run" : ready ? @"ready" :
        [sizes.failures containsObject:key] ? @"failed" : @"hydrating";
    NSString *scan = [NSString stringWithFormat:@"artist disc: scan artist=%@ source=%@ rows=%lu heading=%@ latest=%@ host=%@ reason=%@",
        artist, sizes.rows ? @"snapshot" : @"measured", (unsigned long)rows.count, heading, latest, host, reason];
    if (![sizes.scan isEqual:scan]) {
        SGLog(@"%@", scan);
        sizes.scan = scan;
    }
    if (sizes.host && (!ready || ![sizes.host isEqual:host])) {
        mountShelves((id)sizes.shelves.superview, nil, 0);
        sizes.loggedMount = NO;
    }
    sizes.host = ready ? host : nil;
    sizes.hostAlbum = ready && latest ? rows[host] : nil;
    UICollectionViewCell *cell = ready ? [list cellForItemAtIndexPath:host] : nil;
    if (cell && !matchesHost(cell, list, sizes, host)) {
        finishPreview(sizes, SGRPreviewCancel);
        mountShelves(cell, nil, 0);
        sizes.host = nil;
        sizes.hostAlbum = nil;
        ready = NO;
    }
    BOOL pending = key && sizes.shelves && !sizes.shelves.albums;
    BOOL replacing = pending || ready;
    if (ready) [slots removeObjectForKey:host];
    sizes.nativeHeading = replacing ? heading : nil;
    SGRPageMeasurements(list.collectionViewLayout).updateRows = replacing ? updateArtistRows : NULL;
    if (replacing && [kinds[heading] integerValue] == SGRArtistCellHiddenHeading) recordKind(list, heading, SGRArtistCellHeading);
    sizes.nativeLatest = nil;
    sizes.footer = replacing ? footer : nil;
    sizes.slots = replacing ? slots : nil;
    NSMutableSet *owned = [NSMutableSet setWithArray:sizes.slots.allKeys ?: @[]];
    if (replacing) {
        [owned addObject:heading];
        [owned addObject:host];
        if (footer) [owned addObject:footer];
        if (ready) [sizes.shelves filterHidden:hiddenAlbums ?: @{}];
        if (latest && [required containsObject:rows[latest]] &&
            (pending ? featured : sizes.shelves.showsLatest || [sizes.shelves albumHidden:rows[latest]])) {
            sizes.nativeLatest = latest;
            [owned addObject:latest];
        }
        sizes.shelves.belowNativeLatest = latest && !sizes.nativeLatest &&
            !(rows[latest] && hiddenAlbums[rows[latest]]) && ![droppedOf(list) containsObject:latest];
    }
    for (NSIndexPath *title in kinds) {
        if ([kinds[title] integerValue] != SGRArtistCellHeading) continue;
        BOOL replaced = ready && [title isEqual:heading];
        if (replaced && sizes.shelves.height > 0) continue;
        if (!hiddenRun(list, sizes, title, rows, hiddenAlbums, kinds)) continue;
        if (!replaced) {
            [sizes.emptySectionItems addObject:title];
            if ([title isEqual:heading] && footer) [sizes.emptySectionItems addObject:footer];
        }
        NSIndexPath *spacer = neighbor(list, title, -1);
        if (spacer && [kinds[spacer] integerValue] == SGRArtistCellSpacer)
            [sizes.emptySectionItems addObject:spacer];
    }
    [owned unionSet:sizes.emptySectionItems];
    for (NSIndexPath *card in sizes.cards) {
        UICollectionViewCell *native = [list cellForItemAtIndexPath:card];
        if (native) updateLatest(sectionCard(native), native, sizes.shelves);
        if (rows[card] && hiddenAlbums[rows[card]]) [owned addObject:card];
    }
    UICollectionViewLayout *layout = list.collectionViewLayout;
    BOOL compositional = [layout isKindOfClass:UICollectionViewCompositionalLayout.class];
    for (NSIndexPath *path in sizes.natural.allKeys) {
        if ([owned containsObject:path]) continue;
        CGFloat natural = [sizes.natural[path] doubleValue];
        [sizes.natural removeObjectForKey:path];
        if (path.section >= list.numberOfSections || path.item >= [list numberOfItemsInSection:path.section]) continue;
        UICollectionViewCell *old = [list cellForItemAtIndexPath:path];
        BOOL hidden = [droppedOf(list) containsObject:path] || (rows[path] && hiddenAlbums[rows[path]]);
        if (!hidden && objc_getAssociatedObject(old, &kSettledKey)) SGRRestoreCell(old, &kSettledKey);
        if (compositional) SGRFitHeight(layout, path, hidden ? 0 : natural);
    }
    for (NSIndexPath *path in owned) {
        if (!sizes.natural[path]) {
            CGFloat natural = ordinarySlot(rows, kinds, sizes, path) ? sizes.height : [layout layoutAttributesForItemAtIndexPath:path].size.height;
            sizes.natural[path] = @(natural);
        }
        if ([path isEqual:sizes.host]) {
            if (cell) applyHost(cell, list, sizes, path);
            if (compositional) SGRFitHeight(layout, path, releaseHeight(sizes, path));
        } else if (!sizes.slots[path]) {
            UICollectionViewCell *native = [list cellForItemAtIndexPath:path];
            if (native) SGRCollapseCell(native, [sizes.natural[path] doubleValue], &kSettledKey);
            if (compositional) SGRFitHeight(layout, path, previewInset(sizes, path));
        }
    }
}

// Offscreen release slots stay estimated until UIKit has a preferred size. Submit the snapshot's
// slots after the current fitting pass, without materializing cells or resetting the rest of the page.
static void scheduleReleaseFit(UICollectionView *list, SGRReleaseSizes *sizes) {
    if (!sizes || sizes.scheduled) return;
    sizes.scheduled = YES;
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        sizes.scheduled = NO;
        UICollectionView *current = weakList;
        if (!current.window || objc_getAssociatedObject(current, &kReleaseSizesKey) != sizes) return;
        UIView *page = SGRArtistPageOf(current);
        UIView *owner = page ?: showAllOrigin(current);
        if (!owner) return;
        NSString *artist = SGRArtistPageArtist(owner, NULL);
        NSDictionary *hiddenAlbums = artist ? SGRArtistHiddenReleases()[artist] : nil;
        // Show all needs offscreen sizes only for hiding releases and restoring the last hidden row.
        if (!page && !hiddenAlbums.count && !sizes.filtering) return;
        sizes.filtering = hiddenAlbums.count != 0;
        UICollectionViewLayout *layout = current.collectionViewLayout;
        if (!sizes.rows) {
            NSDictionary *rows = [NSClassFromString(@"SGRArtistReleaseRow") rowsIn:current controller:showAllController(current)];
            for (NSIndexPath *path in sizes.measured) {
                if (![rows[path] isEqual:sizes.measured[path]]) {
                    rows = nil;
                    break;
                }
            }
            sizes.rows = rows;
        }
        NSDictionary *rows = sizes.rows ?: sizes.measured;
        [sizes.emptySectionItems removeAllObjects];
        if (page) fitDiscography(current, sizes, rows, artist, hiddenAlbums);
        else if (hiddenAlbums.count) {
            for (NSIndexPath *path in rows)
                if (rows[path] == NSNull.null && hiddenRun(current, sizes, path, rows, hiddenAlbums, nil))
                    [sizes.emptySectionItems addObject:path];
        }
        if (![layout isKindOfClass:UICollectionViewCompositionalLayout.class]) {
            SGRRefitItems(current, sizes.measured.allKeys);
            return;
        }
        for (NSIndexPath *path in rows) {
            if ([sizes.host isEqual:path] || [kindsOf(current)[path] integerValue] == SGRArtistCellLatest) continue;
            id album = rows[path];
            BOOL title = album == NSNull.null;
            CGFloat height = title ? sizes.headingHeight : sizes.height;
            if (!page && sizes.natural[path]) height = sizes.natural[path].doubleValue;
            if (!height || (!title && !ordinarySlot(rows, kindsOf(current), sizes, path))) continue;
            BOOL collapse = title ? [sizes.emptySectionItems containsObject:path] :
                hiddenAlbums[album] || [sizes.slots[path] isEqual:album];
            UICollectionViewCell *cell = [current cellForItemAtIndexPath:path];
            if (cell && [album isEqual:releaseRow(cell)]) {
                if (collapse) SGRCollapseCell(cell, height, &kSettledKey);
                else if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
            }
            SGRFitHeight(layout, path, collapse ? 0 : height);
        }
    });
}

static BOOL recordCard(SGRReleaseSizes *sizes, NSIndexPath *path, BOOL card) {
    if (card == [sizes.cards containsObject:path]) return NO;
    if (card) [sizes.cards addObject:path];
    else [sizes.cards removeObject:path];
    return YES;
}

static void measureRelease(UICollectionView *list, UICollectionViewCell *cell, id row, UICollectionViewLayoutAttributes *result) {
    NSIndexPath *path = result.indexPath;
    CGFloat height = result.size.height;
    if (!path || height <= 0) return;
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    NSString *category = cell.traitCollection.preferredContentSizeCategory;
    BOOL page = onPageList(cell);
    if (!sizes) {
        sizes = [SGRReleaseSizes new];
        sizes.measured = [NSMutableDictionary dictionary];
        sizes.cards = [NSMutableSet set];
        sizes.natural = [NSMutableDictionary dictionary];
        sizes.emptySectionItems = [NSMutableSet set];
        sizes.failures = [NSMutableSet set];
        objc_setAssociatedObject(list, &kReleaseSizesKey, sizes, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [releaseLists addObject:list];
    }
    if (sizes.width != result.size.width || ![sizes.category isEqual:category]) {
        sizes.width = result.size.width;
        sizes.category = category;
        sizes.height = sizes.headingHeight = 0;
        if (!page) [sizes.natural removeAllObjects];
    }
    BOOL first = !sizes.measured.count;
    BOOL newRow = ![sizes.measured[path] isEqual:row];
    BOOL changed = sizes.rows && ![sizes.rows[path] isEqual:row];
    if (changed) sizes.rows = nil;
    sizes.measured[path] = row;
    if (changed || (newRow && !sizes.rows)) scheduleReleaseFit(list, sizes);
    if (page) {
        BOOL card = sectionCard(cell) != nil;
        if (recordCard(sizes, path, card) || newRow) scheduleReleaseFit(list, sizes);
        if (card) return;
    }
    if (![list.collectionViewLayout isKindOfClass:UICollectionViewCompositionalLayout.class]) return;
    BOOL heading = row == NSNull.null;
    CGFloat slot = heading ? sizes.headingHeight : sizes.height;
    // The loading row has a smaller thumbnail than its replacement. It shares the loaded row's slot.
    // Use one line box for all of Show all's headings, including when the script changes.
    BOOL loaded = !heading && (!page || height < slot) && SGRArtistRowTitle(cell.contentView).length;
    if (!page) sizes.natural[path] = loaded ? @(height) : nil;
    if (height < slot && !loaded)
        result.size = CGSizeMake(result.size.width, slot);
    if (height > slot || first || changed) {
        if (heading) sizes.headingHeight = MAX(slot, height);
        else sizes.height = MAX(slot, height);
        scheduleReleaseFit(list, sizes);
    }
}

static void refitReleaseLists(UIView *page) {
    for (UICollectionView *list in releaseLists) {
        BOOL artistChanged = page && SGRArtistPageOf(list) == page;
        if (page && !artistChanged && showAllOrigin(list) != page) continue;
        SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
        if (artistChanged) {
            finishPreview(sizes, SGRPreviewCancel);
            sizes.previewPath = sizes.lessPath = nil;
            concealFirstRun(list, sizes, nil, nil);
        }
        scheduleReleaseFit(list, sizes);
    }
}

// What a hold on `cell` would hide, read as it is held (SGRHeldRelease).
static NSString *heldRelease(UICollectionViewCell *cell, NSString **artist, NSString **title, NSString **name) {
    if (objc_getAssociatedObject(cell, &kShelvesKey)) return nil;
    UIView *page = releasesPage(cell, onPageList(cell));
    NSString *owner = page ? SGRArtistPageArtist(page, name) : nil;
    id album = owner ? releaseRow(cell) : nil;
    if (!album || album == NSNull.null) return nil;
    *artist = owner;
    if (title) *title = SGRArtistRowTitle(cell.contentView) ?: SGRFirstLabelText(cell.contentView);
    return album;
}

static void watchReleaseHold(UICollectionViewCell *cell, BOOL onPage) {
    if (objc_getAssociatedObject(cell, &kHoldKey)) return;
    UICollectionView *list = listOf(cell);
    if (!onPage && !showAllOrigin(list)) return;
    __weak UICollectionViewCell *weakCell = cell;
    SGRArtistAddReleaseHold(cell, ^NSString *(UICollectionViewCell *held, NSString **artist, NSString **title, NSString **name) {
        return heldRelease(held, artist, title, name);
    }, nil, ^(NSString *artist, NSString *album) {
        UICollectionViewCell *held = weakCell;
        NSString *owner, *title;
        if (!held.window || ![heldRelease(held, &owner, &title, NULL) isEqual:album] || ![owner isEqual:artist]) return;
        BOOL music = onPageList(held);
        [SGRArtistDiscography editNativeRelease:album title:title artist:artist
                                        onPage:releasesPage(held, music) allowMoves:music anchor:held];
    });
    objc_setAssociatedObject(cell, &kHoldKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UICollectionViewLayoutAttributes *dropCell(UICollectionViewCell *cell, UICollectionViewLayoutAttributes *result) {
    SGRCollapseCell(cell, MAX(1, result.size.height), &kSettledKey);
    result.size = CGSizeMake(result.size.width, 0);
    return result;
}

// Element can finish loading a mounted ListRow without laying out or fitting its cell again.
%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    %orig;
    UIView *row = (UIView *)self;
    if (![row.accessibilityIdentifier isEqual:loadedRowID] &&
        ![row.accessibilityIdentifier isEqual:@"Components.UI.RetrievalRowElementUI"]) return;
    UIView *parent = row.superview;
    while (parent && ![parent isKindOfClass:UICollectionViewCell.class]) parent = parent.superview;
    UICollectionViewCell *cell = (UICollectionViewCell *)parent;
    if (![cell isKindOfClass:%c(_TtC12Element_List18CollectionViewCell)] || !onPageList(cell)) return;
    SGRThemeArtistPopularRow(row);
    UIView *card = sectionCard(cell);
    if (card && card != row) return;
    UICollectionView *list = listOf(cell);
    NSIndexPath *path = [list indexPathForCell:cell];
    if (path && (card || [kindsOf(list)[path] integerValue] == SGRArtistCellLatest)) {
        SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
        if (sizes.measured[path] && recordCard(sizes, path, card != nil)) scheduleReleaseFit(list, sizes);
        recordKind(list, path, card ? SGRArtistCellLatest : SGRArtistCellOther);
    }
    styleSection(cell, objc_getAssociatedObject(cell, &kSettledKey) ? nil : card);
    if (card) updateLatest(card, cell, ((SGRReleaseSizes *)objc_getAssociatedObject(list, &kReleaseSizesKey)).shelves);
}
%end

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    // Only the page's own list: a card inside a carousel is a cell of the same class, and its row decides.
    BOOL page = onPageList(cell) && attributes.indexPath;
    UICollectionView *list = listOf(cell);
    UIView *owner = !attributes.indexPath ? nil : page ? SGRArtistPageOf(cell) : showAllOrigin(list);
    id row = owner ? releaseRow(cell) : nil;
    NSIndexPath *path = attributes.indexPath;
    SGRReleaseSizes *sizes = owner ? objc_getAssociatedObject(list, &kReleaseSizesKey) : nil;
    if (!row && sizes.measured[path]) {
        [sizes.measured removeObjectForKey:path];
        if (!page) [sizes.natural removeObjectForKey:path];
        [sizes.cards removeObject:path];
        sizes.rows = nil;
        scheduleReleaseFit(list, sizes);
    }
    BOOL release = row && row != NSNull.null && SGRArtistReleaseHidden(SGRArtistPageArtist(owner, NULL), row);
    if (!page) {
        BOOL empty = row == NSNull.null && [sizes.emptySectionItems containsObject:path];
        if (!release && !empty && objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
        UICollectionViewLayoutAttributes *result = %orig;
        if (row) measureRelease(list, cell, row, result);
        if (empty) return dropCell(cell, result);
        if (release) {
            ((SGRReleaseSizes *)objc_getAssociatedObject(list, &kReleaseSizesKey)).filtering = YES;
            SGLogOnce(&sg_loggedMessages, @"a hidden release dropped from Show all", kLogFormat);
            return dropCell(cell, result);
        }
        return result;
    }
    UICollectionViewLayoutAttributes *result = %orig;
    static BOOL recognized;
    static NSMutableSet<NSString *> *shapes;
    if (!recognized) {
        NSString *shape = [NSClassFromString(@"SGRArtistReleaseRow") shapeOf:cell.contentView];
        if (shape && SGLogFirst(&shapes, shape)) SGLog(@"artist disc: props=%@", shape);
        recognized = row != nil;
    }
    if (row) measureRelease(list, cell, row, result);
    UIView *content = cell.contentView.subviews.firstObject ?: cell.contentView;
    SGRArtistCell kind = kindOf(content, result.size.height);
    if (kind == SGRArtistCellAbout && owner) {
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        SGForEachView(content, ^(UIView *part) {
            if ([part isKindOfClass:UILabel.class] && ((UILabel *)part).text.length) [lines addObject:((UILabel *)part).text];
            else if ([part isKindOfClass:UITextView.class] && ((UITextView *)part).text.length) [lines addObject:((UITextView *)part).text];
        });
        if (lines.count) SGRArtistSupplyBiography(owner, [lines componentsJoinedByString:@"\n"]);
    }
    if (kind == SGRArtistCellLiked) {
        UIView *likedRow = itemIdentifier(content, @"Components.UI.LikedSongs.Row");
        if (likedRow) captureLikedSnapshot(cell, likedRow);
    }
    if (kind == SGRArtistCellHeading) {
        SGRArtistSectionKind secKind = SGRArtistClassifyHeading(SGRFirstLabelText(content));
        if (secKind != SGRArtistSectionUnknown) headingKindsOf(list)[path] = @(secKind);
        else [objc_getAssociatedObject(list, &kHeadingKindKey) removeObjectForKey:path];
        if (secKind != SGRArtistSectionUnknown && sectionHeadingHidden(secKind) &&
            !(discographyCategory(secKind) && [sizes.nativeHeading isEqual:path])) {
            kind = SGRArtistCellHiddenHeading;
        }
    }
    BOOL hideLikedRow = kind == SGRArtistCellLiked && SGRArtistShouldHideLikedListRow(SGHidden(SGRKeyArtistHideLikedPill), SGRArtistLikedStyleNow());
    BOOL hideLatestRow = kind == SGRArtistCellLatest && SGHidden(SGRKeyArtistHideLatest);
    BOOL hideUnderHeading = kind != SGRArtistCellHeading && kind != SGRArtistCellSpacer && kind != SGRArtistCellHiddenHeading &&
        underHiddenHeading(list, path, sizes.nativeHeading);
    BOOL hide = (kind >= SGRArtistCellVideos && (kind == SGRArtistCellHiddenHeading || hidden[kind])) || hideLikedRow || hideLatestRow || hideUnderHeading;
    if (kind >= SGRArtistCellVideos && !hide) kind = SGRArtistCellOther;
    recordKind(list, path, kind);

    if (!sizes) sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    if (sizes.pendingList && !previewMatches(list, sizes)) finishPreview(sizes, SGRPreviewCancel);
    if ((sizes.natural[path] || (release && [sizes.cards containsObject:path])) && result.size.height > 0)
        sizes.natural[path] = @(result.size.height);
    if (applyHost(cell, list, sizes, path)) {
        result.size = CGSizeMake(result.size.width, releaseHeight(sizes, path));
        return result;
    }
    BOOL live = sizes.nativeHeading && [sizes.shelves.artist isEqual:SGRArtistPageArtist(owner, NULL)];
    if (live && (([sizes.nativeHeading isEqual:path] && kind == SGRArtistCellHeading && ![sizes.host isEqual:path]) ||
                 ([sizes.nativeLatest isEqual:path] && kind == SGRArtistCellLatest && [sizes.shelves.required containsObject:row]) ||
                 ([sizes.footer isEqual:path] && kind == SGRArtistCellNavigation) ||
                 ([sizes.slots[path] isEqual:row] && kind == SGRArtistCellOther && ![sizes.cards containsObject:path]))) {
        dropCell(cell, result);
        result.size = CGSizeMake(result.size.width, previewInset(sizes, path));
        return result;
    }

    if (hide && kind >= SGRArtistCellVideos && dropped[kind]) {
        SGLogOnce(&sg_loggedMessages, [dropped[kind] stringByAppendingString:@" dropped from the Music list"], kLogFormat);
    }
    if (release) SGLogOnce(&sg_loggedMessages, @"a hidden release dropped from the Music list", kLogFormat);
    // SGRPageLayout must record the collapsed height, not the natural height of a later hook.
    if (popularLimit && SGPopularShouldCollapse(cell, SGPopularSongIn(cell.contentView), popularLimit))
        return dropCell(cell, result);
    if (!hide && !release && ![droppedOf(list) containsObject:path] && ![sizes.emptySectionItems containsObject:path]) {
        if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
        if (sizes.scheduled && (row || kind == SGRArtistCellHeading || kind == SGRArtistCellNavigation))
            concealFirstRun(list, sizes, cell, result);
        return result;
    }
    return dropCell(cell, result);
}

// The cell's own passes size the content to the cell again.
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    NSNumber *settled = objc_getAssociatedObject(self, &kSettledKey);
    SGRArtistDiscography *shelves = objc_getAssociatedObject(self, &kShelvesKey);
    BOOL onPage = onPageList(cell);
    UICollectionView *list = onPage ? listOf(cell) : nil;
    SGRReleaseSizes *sizes = objc_getAssociatedObject(list, &kReleaseSizesKey);
    if (sizes.pendingList && !previewMatches(list, sizes)) finishPreview(sizes, SGRPreviewCancel);
    if (shelves || sizes.host) {
        applyHost(cell, list, sizes, hostPath(cell, list, sizes));
        settled = objc_getAssociatedObject(self, &kSettledKey);
    }
    if (settled && !objc_getAssociatedObject(cell, &kShelvesKey)) SGRCollapseCell(cell, settled.doubleValue, &kSettledKey);
    watchReleaseHold(cell, onPage);
    if (onPage) {
        if (SGRThemeStyle || SGCurrentVisualMode()) {
            UIView *loaded = itemIdentifier(cell, loadedRowID);
            if (SGRThemeStyle) SGRThemeArtistPopularRow(loaded);
            if (SGCurrentVisualMode() && loaded) SGRModeFinishCover(itemIdentifier(loaded, @"Encore.ImageView"));
        }
        popularBars(cell);
        // What the cell paints over the field -- the "You liked" row, every carousel's collection and the
        // fade Popular's "See more" draws over its last track (device, trees/continuous/3.txt 2026-09-18).
        SGRClearCellPaint(cell);
        SGRLiftGrays(cell);
        clearLikedBadge(cell);
        updatePopularLikedChip(cell);
        placeMore(cell);
    } else {
        removeLikedDecorations(cell);
        SGRForgetBarsRow(cell, SGRBarsArtist);
    }
    UIView *card = onPage && !settled ? sectionCard(cell) : nil;
    styleSection(cell, card);
    if (card) updateLatest(card, cell, sizes.shelves);
}

- (void)didMoveToWindow {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    SGRBarsRowMoved(cell);
    // A cell laid out before attachment had no page ancestor and no bars watch.
    if (!cell.window) objc_setAssociatedObject(cell, &kPageListKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    else if (listPage(cell)) [cell setNeedsLayout];
}
- (void)prepareForReuse {
    SGRArtistLikedSnapshot *snap = objc_getAssociatedObject(self, &kLikedRowOwnerKey);
    if (snap) {
        snap.covers = nil;
        snap.row = nil;
        snap.cell = nil;
        objc_setAssociatedObject(self, &kLikedRowOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    mountShelves((UICollectionViewCell *)self, nil, 0);
    styleSection((UICollectionViewCell *)self, nil);
    removeLikedDecorations((UICollectionViewCell *)self);
    [SGRExtraCovers() forget:(UIView *)self];
    SGRForgetBarsRow((UIView *)self, SGRBarsArtist);
    %orig;
    if (objc_getAssociatedObject(self, &kSettledKey)) SGRRestoreCell((UICollectionViewCell *)self, &kSettledKey);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    hidden[SGRArtistCellVideos] = SGEnabled(SGRKeyArtistHideVideos);
    hidden[SGRArtistCellPick] = SGHidden(SGRKeyArtistHidePick);
    hidden[SGRArtistCellCountdown] = SGHidden(SGRKeyArtistHideCountdown);
    hidden[SGRArtistCellAbout] = SGHidden(SGRKeyArtistHideAbout);
    listenersInAbout = SGFlag(SGRKeyArtistListenersInAbout, NO);
    popularLimit = SGPopularLimit();
    releasesController = NSClassFromString(@"CreatorPages_ReleasesPageImpl.ReleasesViewController");
    releaseLists = [NSHashTable weakObjectsHashTable];
    observeSectionColors();
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistReleaseOverridesDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        refitReleaseLists(nil);
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistHiddenReleasesDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        refitReleaseLists(nil);
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistPageArtistDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        UIView *page = note.object;
        SGRArtistLikedSnapshot *snap = objc_getAssociatedObject(page, SGRArtistLikedSnapshotKey());
        UICollectionViewCell *cell = snap.cell;
        UIView *row = snap.row;
        snap.covers = nil;
        snap.label = nil;
        SGRArtistClearLikedForPage(page);
        removeLikedDecorations(cell);
        removeLikedDecorations(snap.popularCell);
        refitReleaseLists(page);
        if (row && (!snap.artist || [snap.artist isEqual:SGRArtistPageArtist(page, NULL)]) &&
            SGRArtistPageOf(cell) == page && [row isDescendantOfView:cell]) {
            captureLikedSnapshot(cell, row);
            [cell setNeedsLayout];
        }
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistLookDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (UICollectionView *list in releaseLists.allObjects) {
                if (SGHidden(SGRKeyArtistHideLikedPill) || SGRArtistLikedStyleNow() != SGRArtistLikedStyleCovers)
                    SGRArtistLikedForPage(SGRArtistPageOf(list)).covers = nil;
                for (UICollectionViewCell *cell in list.visibleCells) {
                    clearLikedBadge(cell);
                    updatePopularLikedChip(cell);
                }
                // A collapsed cell is 0pt tall, so the visible items leave it out.
                NSMutableSet<NSIndexPath *> *paths = [NSMutableSet setWithArray:list.indexPathsForVisibleItems];
                [SGRPageMeasurements(list.collectionViewLayout).sgr_pageRowHeights enumerateKeysAndObjectsUsingBlock:^(NSIndexPath *path, NSNumber *height, BOOL *stop) {
                    if (height.doubleValue <= 0 && path.section < list.numberOfSections &&
                        path.item < [list numberOfItemsInSection:path.section]) [paths addObject:path];
                }];
                SGRRefitItems(list, paths.allObjects);
            }
        });
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistLikedRowDidUpdate object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *page = note.object;
            for (UICollectionView *list in releaseLists.allObjects) {
                if (page && SGRArtistPageOf(list) != page) continue;
                for (UICollectionViewCell *cell in list.visibleCells) updatePopularLikedChip(cell);
            }
        });
    }];
    %init;
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell", @"_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow"]);
}
