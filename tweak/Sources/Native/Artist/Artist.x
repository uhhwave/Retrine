// Artist: hides parts of the artist page, one switch each in Mod Settings > Home & Library > Artist.
//
// Trees (trees/continuous/*.txt): the page is a CreativeWorkPlatform TemplateView with the
// identifier creator-page. Its header is an ImageHeaderView whose badge, listeners and buttons carry
// accessibility identifiers. Below the Music/Video tabs every row is an Element_List cell: a titled
// section is one cell for its heading (SectionHeadingHome), then its tracks, carousel or card, then
// a 16pt spacer, each a cell of its own.
//
// Only the heading names the section, so the list remembers the heading above every cell it sizes
// and a hidden section's cells all answer height 0, down to the next heading. The headings are
// told apart by their localized titles.
#import <objc/runtime.h>
#import "Core/SGImageContext.h"
#import "Core/SGCore.h"
#import "Artist.h"
#import "Native/Declutter/Declutter.h"
#import "Native/Appearance/NativePreferences.h"
#import "Native/Appearance/Appearance.h"
#import "Settings/SGModPage.h"
#import "Shared/ArtistProfile/SGArtistFollow.h"
#import "Shared/ArtistProfile/SGArtistIdentity.h"
#import "Shared/ArtistProfile/SGArtistProfileClip.h"
#import "Shared/ArtistProfile/SGArtistProfileMenu.h"

static UIView *artistPageOf(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:SGNativeArtistIdentifier]) return v;
    }
    return nil;
}

#pragma mark - header

static const struct { __unsafe_unretained NSString *ident, *key; } buttons[] = {
    {@"Components.UI.WatchFeedEntityExplorerButton", SGHideArtistExplore},
    {@"Curation.FollowButtonElementKit.FollowButton", SGHideArtistFollow},
    {@"Components.UI.ContextMenuButton", SGHideArtistMore},
    {@"Components.UI.ShuffleButton", SGHideArtistShuffle},
};
enum { kButtons = sizeof(buttons) / sizeof(buttons[0]) };

// The header's parts, each remembered on the header once found (Core/SGViewTree.h).
static char kBadgeKey, kMetadataKey, kTitleKey, kArtworkKey, kButtonKeys[kButtons];
static NSString *const kBadge = @"ImageHeaderView.VerifiedBadge", *const kMetadata = @"Components.Header.UI.Metadata";

// The identifier sits on the button; the action is the view the button row arranges around it.
static UIView *actionHolding(UIView *button, UIView *header) {
    for (UIView *v = button; v.superview && v.superview != header; v = v.superview) {
        if (v.superview.superview == header) return v;
        if (SGClassNamed(v.superview.class, @"OverflowStackView")) return v;
    }
    return nil;
}

@interface SGArtistHeart : UIImageView
@property (nonatomic, weak) UIView *button;
@property (nonatomic, strong) CALayer *originalMask;
@end

@implementation SGArtistHeart
@end

static void applyHeart(UIView *header, UIView *button) {
    static char heartKey;
    SGArtistHeart *heart = objc_getAssociatedObject(header, &heartKey);
    BOOL following;
    __weak UIView *weakHeader = header;
    NSString *identity = button ? SGArtistIdentity(header) : nil;
    BOOL known = SGArtistFollowing(header, identity, &following, ^{
        [weakHeader setNeedsLayout];
    });
    if (heart && (!known || heart.button != button || heart.superview != button.superview)) {
        heart.button.layer.mask = heart.originalMask;
        [heart removeFromSuperview];
        objc_setAssociatedObject(header, &heartKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        heart = nil;
    }
    if (!known) return;
    if (!heart) {
        // Mask only the drawing: the original control keeps its size, action and localized VoiceOver label.
        heart = [SGArtistHeart new];
        heart.button = button;
        heart.originalMask = button.layer.mask;
        button.layer.mask = [CALayer layer];
        heart.accessibilityElementsHidden = YES;
        heart.translatesAutoresizingMaskIntoConstraints = NO;
        heart.contentMode = UIViewContentModeCenter;
        heart.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold];
        [button.superview addSubview:heart];
        [NSLayoutConstraint activateConstraints:@[
            [heart.centerXAnchor constraintEqualToAnchor:button.centerXAnchor],
            [heart.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
            [heart.widthAnchor constraintEqualToAnchor:button.widthAnchor],
            [heart.heightAnchor constraintEqualToAnchor:button.heightAnchor],
        ]];
        objc_setAssociatedObject(header, &heartKey, heart, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIImage *icon = [[UIImage systemImageNamed:SGArtistFollowSymbol(YES, following)] imageWithAlignmentRectInsets:UIEdgeInsetsZero];
    if (![heart.image isEqual:icon]) heart.image = icon;
    heart.tintColor = following ? SGColorRGB(SGAccentRGB()) : UIColor.secondaryLabelColor;
}

static void applyHeader(UIView *header) {
    if (SGHidden(SGHideArtistVerified)) SGFindIdentifier(header, kBadge, &kBadgeKey).hidden = YES;
    // Its AutoLayoutStackView traps like OverflowStackView below once the label goes hidden.
    if (SGHidden(SGHideArtistListeners)) SGFindIdentifier(header, kMetadata, &kMetadataKey).alpha = 0;

    for (size_t i = 0; i < kButtons; i++) {
        BOOL hide = SGHidden(buttons[i].key);
        BOOL follow = [buttons[i].key isEqual:SGHideArtistFollow];
        if (!hide && !follow) continue;
        BOOL showHeart = follow && !hide && SGFlag(SGKeyArtistFollowHeart, NO) && artistPageOf(header);
        UIView *button = hide || showHeart ? SGFindIdentifier(header, buttons[i].ident, &kButtonKeys[i]) : nil;
        if (follow) applyHeart(header, showHeart ? button : nil);
        if (!hide) continue;
        UIView *action = actionHolding(button, header);
        if (!action) continue;
        // OverflowStackView traps in updateConstraints once its views go hidden (crash 2026-09-15),
        // so those only turn invisible and keep their place.
        if (SGClassNamed(action.superview.class, @"OverflowStackView")) {
            action.alpha = 0;
            action.userInteractionEnabled = NO;
        } else {
            action.hidden = YES;
        }
    }
}

static CGFloat bottomOf(UIView *v) {
    return v.center.y + CGRectGetHeight(v.bounds) / 2;
}

static UIView *childOfHeader(UIView *view, UIView *header) {
    for (UIView *v = view; v; v = v.superview) {
        if (v.superview == header) return v;
    }
    return nil;
}

// The header keeps Spotify's height, so the room the hidden badge and listeners leave is given to
// the photo: the title block slides down to sit where the lowest of them sat. Transforms, because
// the header's stack views crash on anything that changes their layout.
static void closeUpTitle(UIView *header) {
    // The badge first: an artist without one is left alone before anything else is looked for.
    UIView *badge = nil;
    for (UIView *child in header.subviews) {
        if ([child.accessibilityIdentifier hasPrefix:kBadge]) {
            badge = child;
            break;
        }
    }
    if (!badge) return;
    UIView *title = childOfHeader(SGFindIdentifier(header, @"Encore.AdaptiveTitle", &kTitleKey), header);
    UIView *listeners = SGFindIdentifier(header, kMetadata, &kMetadataKey);
    UIView *metadata = childOfHeader(listeners, header);
    if (!title || !metadata) return;

    // Walks up from the listeners' line: each shown line lands on the bottom edge the line under it
    // left free, keeping its own gap to the line above.
    CGFloat edge = listeners.alpha > 0 ? bottomOf(badge) : bottomOf(metadata);
    CGFloat move = 0;
    if (!badge.hidden) {
        move = edge - bottomOf(badge);
        badge.transform = CGAffineTransformMakeTranslation(0, move);
        edge = bottomOf(title) + move;
    }
    title.transform = CGAffineTransformMakeTranslation(0, MAX(0, edge - bottomOf(title)));
}

#pragma mark - photo fade

// The photo sits in a clipping view shorter than the header, and Spotify's gradient over it is cut by
// the same clip, so the picture ends in a straight line well above the buttons. With the switch on,
// the photo's lower part dissolves into a blurred copy of itself that reaches the header's bottom
// and fades out there.
//
// The blur's sigma is a share of the photo's width, so all the copy keeps is a few samples per sigma: the photo
// is drawn down to kBlurSamplesPerSigma of them before blurring. Spotify's 640 px photo is blurred at 288 px,
// and shown at the header's size it differs from the whole photo blurred by at most 2 of 255 away from the
// edges and 5 at them.
static const CGFloat kBlurSigmaPerWidth = 1.0 / 18, kBlurLeastSigmaPixels = 6, kBlurSamplesPerSigma = 16;

static dispatch_queue_t artistBlurQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0);
        queue = dispatch_queue_create("com.retrine.artist.blur", attr);
    });
    return queue;
}

static UIImage *blurredCGImage(CGImageRef source) {
    if (!source) return nil;
    size_t width = CGImageGetWidth(source), height = CGImageGetHeight(source);
    if (!width || !height) return nil;
    CGFloat sigma = MAX(width * kBlurSigmaPerWidth, kBlurLeastSigmaPixels), scale = MIN(1, kBlurSamplesPerSigma / sigma);
    size_t smallWidth = MAX(1, (size_t)lround(width * scale)), smallHeight = MAX(1, (size_t)lround(height * scale));
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(NULL, smallWidth, smallHeight, 8, 0, space,
                                                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (!bitmap) return nil;
    CGContextSetInterpolationQuality(bitmap, kCGInterpolationHigh);
    CGContextDrawImage(bitmap, CGRectMake(0, 0, smallWidth, smallHeight), source);
    CGImageRef small = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    CIImage *input = small ? [CIImage imageWithCGImage:small] : nil;
    CGImageRelease(small);
    if (!input) return nil;
    CIImage *output = [[input imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:sigma * smallWidth / width];
    CGImageRef cg = [SGOneOffImageContext() createCGImage:[output imageByCroppingToRect:input.extent] fromRect:input.extent];
    UIImage *result = cg ? [UIImage imageWithCGImage:cg] : nil;
    CGImageRelease(cg);
    return result;
}

static CAGradientLayer *fadeMask(CALayer *host, NSArray<NSNumber *> *locations) {
    CAGradientLayer *mask = [host.mask isKindOfClass:CAGradientLayer.class] ? (CAGradientLayer *)host.mask : nil;
    if (!mask) {
        mask = [CAGradientLayer layer];
        mask.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        host.mask = mask;
    }
    if (![mask.locations isEqualToArray:locations]) mask.locations = locations;
    CGRect bounds = host.bounds;
    if (!CGRectEqualToRect(mask.frame, bounds)) mask.frame = bounds;
    return mask;
}

static char profileKey, backdropKey, appliedSourceKey, pendingSourceKey, requestGenKey;

static UIImageView *artworkSourceIn(UIView *artwork) {
    UIImageView *local = (UIImageView *)SGFirstView(artwork, ^BOOL(UIView *v) {
        return [v isKindOfClass:SGArtistProfileClip.class];
    });
    if (local.image) return local;
    UIImageView *source = (UIImageView *)SGFirstView(artwork, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image;
    });
    return source;
}

static void applyPhotoFade(UIView *header) {
    if (!SGFlag(SGKeyArtistPhotoFade, NO)) return;
    UIView *artwork = SGFindIdentifier(header, @"Components.Header.UI.ArtworkImage", &kArtworkKey);
    UIView *clip = childOfHeader(artwork, header);
    if (!artwork || !clip || clip == artwork) return;
    UIImage *sourceImage = artworkSourceIn(artwork).image;

    UIImageView *backdrop = objc_getAssociatedObject(header, &backdropKey);
    if (!backdrop) {
        backdrop = [[UIImageView alloc] init];
        backdrop.contentMode = UIViewContentModeScaleAspectFill;
        backdrop.clipsToBounds = YES;
        backdrop.userInteractionEnabled = NO;
        UIView *shade = [[UIView alloc] init];
        shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.3];
        shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [backdrop addSubview:shade];
        objc_setAssociatedObject(header, &backdropKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (header.subviews.firstObject != backdrop) [header insertSubview:backdrop atIndex:0];
    if (sourceImage) {
        UIImage *applied = objc_getAssociatedObject(header, &appliedSourceKey);
        UIImage *pending = objc_getAssociatedObject(header, &pendingSourceKey);
        if (applied == sourceImage) {
            if (pending) {
                NSUInteger nextGen = [objc_getAssociatedObject(header, &requestGenKey) unsignedIntegerValue] + 1;
                objc_setAssociatedObject(header, &requestGenKey, @(nextGen), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(header, &pendingSourceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        } else if (pending != sourceImage) {
            CGImageRef cgSource = sourceImage.CGImage;
            if (cgSource) {
                NSUInteger generation = [objc_getAssociatedObject(header, &requestGenKey) unsignedIntegerValue] + 1;
                objc_setAssociatedObject(header, &requestGenKey, @(generation), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(header, &pendingSourceKey, sourceImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                CGImageRetain(cgSource);
                __weak UIView *weakHeader = header;
                __weak UIView *weakArtwork = artwork;
                __weak UIImageView *weakBackdrop = backdrop;
                dispatch_async(artistBlurQueue(), ^{
                    UIImage *soft = blurredCGImage(cgSource);
                    CGImageRelease(cgSource);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        UIView *strongHeader = weakHeader;
                        if (!strongHeader) return;
                        if ([objc_getAssociatedObject(strongHeader, &requestGenKey) unsignedIntegerValue] != generation) return;
                        objc_setAssociatedObject(strongHeader, &pendingSourceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        if (!soft || !SGFlag(SGKeyArtistPhotoFade, NO)) return;
                        UIView *strongArtwork = weakArtwork;
                        UIImageView *strongBackdrop = weakBackdrop;
                        if (!strongArtwork || !strongBackdrop || objc_getAssociatedObject(strongHeader, &backdropKey) != strongBackdrop) return;
                        UIView *currentArtwork = SGFindIdentifier(strongHeader, @"Components.Header.UI.ArtworkImage", &kArtworkKey);
                        UIView *currentClip = childOfHeader(currentArtwork, strongHeader);
                        if (currentArtwork != strongArtwork || !currentClip || currentClip == currentArtwork) return;
                        SGArtistProfile *live = [SGArtistProfile forArtist:SGArtistIdentity(strongHeader)];
                        SGArtistProfileClip *local = objc_getAssociatedObject(strongHeader, &profileKey);
                        if (local.profile != live || artworkSourceIn(currentArtwork).image != sourceImage) return;
                        objc_setAssociatedObject(strongHeader, &appliedSourceKey, sourceImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        strongBackdrop.image = soft;
                    });
                });
            }
        }
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGRect photo = [artwork convertRect:artwork.bounds toView:header];
    CGFloat side = MAX(CGRectGetWidth(photo), CGRectGetHeight(header.bounds));
    CGRect backdropFrame = CGRectMake(CGRectGetMidX(photo) - side / 2, 0, side, CGRectGetHeight(header.bounds));
    if (!CGRectEqualToRect(backdrop.frame, backdropFrame)) backdrop.frame = backdropFrame;
    UIView *shade = backdrop.subviews.firstObject;
    if (!CGRectEqualToRect(shade.frame, backdrop.bounds)) shade.frame = backdrop.bounds;
    CGFloat alpha = MIN(1, MAX(0, artwork.alpha));
    if (backdrop.alpha != alpha) backdrop.alpha = alpha;
    fadeMask(backdrop.layer, @[@0, @0.7, @1]);
    fadeMask(clip.layer, @[@0, @0.55, @1]);
    [CATransaction commit];
}

static void applyProfile(UIView *header) {
    UIView *page = artistPageOf(header);
    UIView *artwork = SGFindIdentifier(header, @"Components.Header.UI.ArtworkImage", &kArtworkKey);
    static char holderKey, imageKey;
    UIView *holder = SGFindIdentifier(artwork, @"Components.Header.UI.ArtworkImage.ImageView", &holderKey);
    UIView *stock = SGFindRemembered(holder, &imageKey, ^BOOL(UIView *view) {
        return SGClassNamed(view.class, @"EncoreImageView") && view.superview == holder;
    });
    SGArtistProfileClip *local = objc_getAssociatedObject(header, &profileKey);
    SGArtistProfile *profile = stock && header.window && page ?
        [SGArtistProfile forArtist:SGArtistIdentity(header)] : nil;
    if (local.profile != profile || (local && local.superview != holder)) {
        [local removeFromSuperview];
        UIImageView *backdrop = objc_getAssociatedObject(header, &backdropKey);
        backdrop.image = nil;
        objc_setAssociatedObject(header, &appliedSourceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        local = profile ? [[SGArtistProfileClip alloc] initWithFrame:holder.bounds] : nil;
        objc_setAssociatedObject(header, &profileKey, local, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (local) {
        if (local.superview != holder || [holder.subviews indexOfObject:local] != [holder.subviews indexOfObject:stock] + 1)
            [holder insertSubview:local aboveSubview:stock];
        local.frame = holder.bounds;
        UIView *clip = childOfHeader(artwork, header);
        [local show:profile header:header collapsed:CGRectIsEmpty(clip.bounds)];
    }
    __weak UIView *weakHeader = header;
    SGArtistProfileBind(header, artwork, page, nil, ^{
        UIView *live = weakHeader;
        if (live) applyProfile(live);
    });
    applyPhotoFade(header);
}

static void layoutArtistHeader(UIView *header) {
    applyHeader(header);
    closeUpTitle(header);
    applyProfile(header);
}

%hook _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView
- (void)didMoveToWindow {
    %orig;
    applyProfile((UIView *)self);
}
- (void)didMoveToSuperview {
    %orig;
    applyProfile((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    layoutArtistHeader((UIView *)self);
}
%end

// The buttons arrive after the header has laid out, and a row that keeps its size never lays the
// header out again.
%hook UIStackView
- (void)layoutSubviews {
    %orig;
    UIView *header = self.superview;
    if (!SGClassNamed(header.class, @"ImageHeaderKit")) return;
    layoutArtistHeader(header);
}
%end

#pragma mark - tab bar

// Trees (trees/continuous/1.txt): the strip (Components.UI.TabsSectionHeading) sits above a paging
// scroll view holding one list per tab. The strip lives in a LegacyUI AutoLayoutStackView, so it
// goes invisible rather than hidden; the pages move up into its place and stop swiping, which
// leaves the Music list.
static void hideTabBar(UIView *strip) {
    strip.alpha = 0;
    strip.userInteractionEnabled = NO;
    for (UIView *v in strip.superview.subviews) {
        if (![v isKindOfClass:UIScrollView.class]) continue;
        ((UIScrollView *)v).scrollEnabled = NO;
        v.transform = CGAffineTransformMakeTranslation(0, -CGRectGetHeight(strip.bounds));
    }
}

%hook _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton
- (void)layoutSubviews {
    %orig;
    if (!SGHidden(SGHideArtistTabBar)) return;
    for (UIView *v = ((UIView *)self).superview; v; v = v.superview) {
        if (![v.accessibilityIdentifier isEqualToString:@"Components.UI.TabsSectionHeading"]) continue;
        if (artistPageOf(v)) hideTabBar(v);
        return;
    }
}
%end

#pragma mark - sections

// Creator_CreatorPageImpl titles (en, ko, es, ja, zh-Hans, ru, vi, cs) exceed the shared 32-rule mask.
static NSSet<NSString *> *hiddenTitles;
static BOOL hideFeaturing, hideVideos, hideLiked;

static void refreshSections(void) {
    hideLiked = SGHidden(SGHideArtistLikedSongs);
    hideFeaturing = SGHidden(SGHideArtistFeaturing);
    hideVideos = SGHidden(SGHideArtistVideos);
    NSMutableSet *titles = [NSMutableSet set];
    void (^add)(NSArray<NSString *> *) = ^(NSArray<NSString *> *names) {
        for (NSString *name in names) [titles addObject:name.lowercaseString];
    };
    if (SGHidden(SGHideArtistPopular))
        add(@[@"Popular", @"인기", @"Populares", @"人気の曲", @"热门", @"Популярное", @"Phổ biến", @"Oblíbené"]);
    if (SGHidden(SGHideArtistPick))
        add(@[@"Artist pick", @"아티스트 추천", @"Selección del artista", @"アーティストからのおすすめ",
              @"艺人之选", @"Выбор исполнителя", @"Lựa chọn của nghệ sĩ", @"Výběr umělce"]);
    if (SGHidden(SGHideArtistReleases))
        add(@[@"Popular Releases", @"인기 발매 음악", @"Lanzamientos populares", @"ディスコグラフィ",
              @"热门新歌", @"Популярные релизы", @"Bản phát hành nổi tiếng", @"Populární vydání"]);
    if (hideVideos)
        add(@[@"Music videos", @"뮤직비디오", @"Vídeos musicales", @"ミュージックビデオ",
              @"MV", @"Клипы", @"Video nhạc", @"Videoklipy"]);
    if (SGHidden(SGHideArtistAbout))
        add(@[@"About", @"상세정보", @"Información", @"詳細情報", @"关于", @"Инфо", @"Giới thiệu", @"O\u00a0umělci"]);
    if (SGHidden(SGHideArtistPlaylists))
        add(@[@"Artist Playlists", @"아티스트 플레이리스트", @"Listas del artista", @"アーティストプレイリスト",
              @"艺人歌单", @"Плейлисты исполнителя", @"Danh sách phát của nghệ sĩ", @"Playlisty umělce"]);
    if (SGHidden(SGHideArtistFansAlsoLike))
        add(@[@"Fans Also Like", @"팬들이 좋아하는 다른 음악", @"Sus fans también escuchan", @"ファンの間で人気",
              @"粉丝也喜欢", @"Поклонникам также нравится", @"Người hâm mộ cũng thích", @"Fanouškům se dál líbí"]);
    if (SGHidden(SGHideArtistAppearsOn))
        add(@[@"Appears On", @"참여 앨범", @"Aparece en", @"参加作品", @"参与的专辑",
              @"Еще с этим исполнителем", @"Xuất hiện trên", @"Také na těchto albech"]);
    if (SGHidden(SGHideArtistDiscoveredOn)) add(@[@"Discovered on"]);
    hiddenTitles = titles;
}

static BOOL namedHeading(NSString *title, NSString *prefix, NSString *suffix) {
    return title.length > prefix.length + suffix.length &&
        (!prefix.length || [title hasPrefix:prefix]) && (!suffix.length || [title hasSuffix:suffix]);
}

static BOOL sectionHidden(NSString *section) {
    NSString *title = section.lowercaseString;
    if ([hiddenTitles containsObject:title]) return YES;
    // Russian Featuring is just the artist name, with no identifying text.
    if (hideFeaturing && (namedHeading(title, @"featuring ", @"") || namedHeading(title, @"", @" 피처링") ||
        namedHeading(title, @"con ", @"") || namedHeading(title, @"", @"をフィーチャー") ||
        namedHeading(title, @"", @" 精选内容") || namedHeading(title, @"có sự xuất hiện của ", @"") ||
        namedHeading(title, @"obsahuje: ", @""))) return YES;
    return hideVideos && (namedHeading(title, @"watch more from ", @"") || namedHeading(title, @"", @"의 동영상 더 보기") ||
        namedHeading(title, @"ver más de ", @"") || namedHeading(title, @"", @"をもっと見る") ||
        namedHeading(title, @"观看 ", @" 发布的更多作品") || namedHeading(title, @"больше видео: ", @"") ||
        namedHeading(title, @"xem thêm từ ", @"") || namedHeading(title, @"podívej se na další obsah od: ", @""));
}

// The heading's title, or @"" for a cell that is not a heading.
static NSString *headingIn(UIView *cell) {
    __block NSString *title = nil;
    SGFirstView(cell, ^BOOL(UIView *v) {
        if (SGClassNamed(v.class, @"SectionHeadingHome") && v.accessibilityLabel.length) title = v.accessibilityLabel;
        return title != nil;
    });
    return title ?: @"";
}

static BOOL collapsed(UICollectionViewCell *cell, NSIndexPath *path) {
    BOOL hideSections = hiddenTitles.count || hideFeaturing;
    if (!hideLiked && !hideSections) return NO;
    SGNativeListPage page;
    BOOL nested;
    UICollectionView *list = SGNativeOuterList(cell, &nested, &page);
    if (nested || (list ? page != SGNativeArtist : !artistPageOf(cell))) return NO;
    static char likedKey;
    if (hideLiked && SGFindIdentifier(cell, @"Components.UI.LikedSongs.Row", &likedKey)) return YES;
    if (!hideSections || !path || !list) return NO;
    NSString *section = SGNativeRecordHeading(list, page, path, headingIn(cell));
    return section && sectionHidden(section);
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    if (!collapsed((UICollectionViewCell *)self, attributes.indexPath)) return result;
    result.size = CGSizeMake(result.size.width, 0);
    ((UIView *)self).clipsToBounds = YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"artist page: collapsed the first row"); });
    return result;
}
%end

%ctor {
    if (!SGNativeUI()) return;
    SGObserveNativePreferences(^{ refreshSections(); });
    %init;
    SGRequireClasses(@[
        @"_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView",
        @"_TtC12Element_List18CollectionViewCell",
        @"_TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton",
    ]);
}
