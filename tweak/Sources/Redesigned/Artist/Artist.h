// The artist redesign: Spotify's artist page kept, with its list and its controls, decluttered and given the
// header the playlist and album pages have, so the three read as one app.
//
// The page is TemplateKit's TemplateView, id=creator-page (trees/clean/artist/01.txt:26, recorded
// 2026-09-16), not the album's CreativeWorkTemplateView: its header is an ImageHeaderView, the photo, the
// name, the listeners and a row of explore, follow, more, shuffle and play, which Spotify shrinks to a 100pt
// bar pinned at the top as the page scrolls; under it a strip of Music / Video / Merch tabs, each a list.
//
//     ArtistField.x     the photo's field behind the whole page, the page kept clear on it, the tab strip
//                       gone (the Music list is the page), the flags the screen forces
//     ArtistHeader.x    the header: the photo full bleed dissolving into the field, and the Kit's
//                       SGRHeaderInfo over it -- the name, the listeners, Info, Play and Follow
//     ArtistPhotoShape  the photo as a tall card or a circle over a blur of itself, in the full bleed photo's place
//     ArtistLogoEffect  the Metal effects on the artist's logo; ArtistLogoEffectHost.m puts one on the header's
//     ArtistSections.x  the sections the Music list carries that are not the artist's music: its videos, and
//                       the Artist pick, the Release Countdown and About when asked
//     ArtistSettings.m  the Artists page of Mod Settings: the switches below, and round Play's cut-out and its
//                       accent fill (SGRKeyArtistCutOutPlay, SGRKeyAccentPlay in Kit/SGRHeaderInfo.h)
//
// Every hook installs only while Redesigned UI is on (SGRedesignedUI); the native look's do not then.
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/AnimatedArtwork/SGArtworkSources.h"
#import "Shared/ArtistProfile/SGArtistFollow.h"
#import "Core/SGViewTree.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "ArtistSectionRules.h"

static inline void SGRThemeArtistPopularRow(UIView *row) {
    if (!SGRThemeStyle || !row.window) return;
    SGRThemePalette *palette = SGRThemeForPage(@"detail");
    if (palette.style != UIUserInterfaceStyleLight) return;
    UIView *leading = SGFirstView(row, ^BOOL(UIView *view) {
        return SGClassNamed(view.class, @"LeadingView") || [view.accessibilityIdentifier hasSuffix:@".LeadingView"];
    });
    UILabel *rank = (id)SGFirstView(leading, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && ((UILabel *)view).text.integerValue > 0;
    });
    if (!rank) return;
    SGRThemeStyle(rank, palette.primary, nil);
    UIView *title = SGFirstView(row, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:@"EncoreConsumerMobile.View.Granular.Title"] ||
               SGClassIs(view.class, @"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView");
    });
    SGForEachView(title, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class]) return;
        UIColor *color = ((UILabel *)view).textColor;
        SGRThemeStyle(view, SGRAccentIsToken(color) || color == palette.accent ? palette.accent : palette.primary, nil);
    });
}

// Apple Music's logo in place of the artist's name (ArtistHeader.x); on until switched off.
#define SGRKeyArtistLogo @"spotifyglass.redesign.artist.logo"
// What the redesign takes off the page, on until switched off: the videos in the Music list (ArtistSections.x)
// and the Music / Video / Merch strip (ArtistField.x).
#define SGRKeyArtistHideVideos @"spotifyglass.redesign.artist.hide.videos"
#define SGRKeyArtistHideTabs @"spotifyglass.redesign.artist.hide.tabs"
// And off until switched on, as the native look's hides are: the Artist pick, the Release Countdown and About
// sections of the Music list (ArtistSections.x).
#define SGRKeyArtistHidePick @"spotifyglass.redesign.artist.hide.pick"
#define SGRKeyArtistHideCountdown @"spotifyglass.redesign.artist.hide.countdown"
#define SGRKeyArtistHideAbout @"spotifyglass.redesign.artist.hide.about"
// Off by default. Spotify's About shows the count; keep it under the name if the user hides About.
#define SGRKeyArtistListenersInAbout @"spotifyglass.redesign.artist.listenersInAbout"
BOOL SGRArtistListenersInAbout(void);
// Liked songs presentation on the artist page (0 Card, 1 Under the name, 2 Card with covers, 3 Beside Popular).
#define SGRKeyArtistLikedStyle @"spotifyglass.redesign.artist.likedStyle"
static inline SGRArtistLikedStyle SGRArtistLikedStyleNow(void) {
    return SGRArtistLikedStyleFromInteger(SGInt(SGRKeyArtistLikedStyle, SGRArtistLikedStylePill));
}

// Granular Artist page show/hide toggles (all default shown / SGShownRow).
#define SGRKeyArtistHideLikedPill @"spotifyglass.redesign.artist.hide.likedPill"
#define SGRKeyArtistHideListeners @"spotifyglass.redesign.artist.hide.listeners"
#define SGRKeyArtistHideLatest @"spotifyglass.redesign.artist.hide.latest"
#define SGRKeyArtistHidePopular @"spotifyglass.redesign.artist.hide.popular"
#define SGRKeyArtistHideAlbums @"spotifyglass.redesign.artist.hide.albums"
#define SGRKeyArtistHideSingles @"spotifyglass.redesign.artist.hide.singles"
#define SGRKeyArtistHideCompilations @"spotifyglass.redesign.artist.hide.compilations"
#define SGRKeyArtistHideAppears @"spotifyglass.redesign.artist.hide.appears"

// ArtistSections.x -> ArtistHeader.x coordination for the Liked Songs header pill (zero cross-TU link dependency).
#define SGRArtistLikedRowDidUpdate @"SGRArtistLikedRowDidUpdate"
// ArtistHeader.x. Nil until the header has laid out on this page.
NSString *SGRArtistPageArtist(UIView *page, NSString **name);
@interface SGRArtistLikedSnapshot : NSObject
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, weak) UIView *row;
@property (nonatomic, weak) UICollectionViewCell *cell;
@property (nonatomic, weak) UICollectionViewCell *popularCell;
@property (nonatomic, copy) NSArray<UIImage *> *covers;
@end
static inline const void *SGRArtistLikedSnapshotKey(void) { return sel_registerName("sgr_artistLikedSnapshot"); }
static inline void SGRArtistClearLikedForPage(UIView *page) {
    if (page) objc_setAssociatedObject(page, SGRArtistLikedSnapshotKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static inline SGRArtistLikedSnapshot *SGRArtistLikedForPage(UIView *page) {
    SGRArtistLikedSnapshot *snap = objc_getAssociatedObject(page, SGRArtistLikedSnapshotKey());
    return snap.artist && [snap.artist isEqual:SGRArtistPageArtist(page, NULL)] ? snap : nil;
}
static inline NSString *SGRArtistLikedLabelForPage(UIView *page) {
    return SGRArtistLikedForPage(page).label;
}
static inline UIView *SGRArtistLikedRowForPage(UIView *page) {
    return SGRArtistLikedForPage(page).row;
}
// The logo's effect, an SGRLogoEffect (ArtistLogoEffect.h), off until picked, and whether the device's tilt moves its
// light, on until switched off. Read as the header lays out, so both apply to the pages open.
#define SGRKeyArtistLogoEffect @"spotifyglass.redesign.artist.logoEffect"
#define SGRKeyArtistLogoTilt @"spotifyglass.redesign.artist.logoTilt"
// How the header sets the photo, an SGRArtistPhotoStyle (ArtistPhotoShape.h): full bleed until picked. Read as the
// header lays out too.
#define SGRKeyArtistPhotoStyle @"spotifyglass.redesign.artist.photoStyle"
// Posted by the Artists page when one of the three changed, for the headers of the pages open.
#define SGRArtistLookDidChange @"SGRArtistLookDidChange"
// Off until switched on: the picture-aware photo, the page's colour picked from the photo's foot with its faces left
// out; the photo itself drawn as it is without it (ArtistHeader.x, Kit/SGRCoverRead.h).
#define SGRKeyArtistAdaptivePhoto @"spotifyglass.redesign.artist.adaptivePhoto"
UIViewController *SGRArtistSettingsPage(void);

// The artist page `view` is on, or nil: the TemplateView with the identifier creator-page.
UIView *SGRArtistPageOf(UIView *view);

// ArtistField.x. The field belongs to the page `view` is on.
@class SGRArtworkField;
SGRArtworkField *SGRArtistField(UIView *view);
//
// The color the page's field is showing, SGRNeutralField() before one has been read.
UIColor *SGRArtistFieldColor(UIView *view);
// The artist's photo, for the page's field to take its color from. The same image again is a no-op.
void SGRArtistSetArtwork(UIView *view, UIImage *image);

NSString *SGRArtistURI(UIView *page, NSString *moreIdentifier);
void SGRArtistSupplyBiography(UIView *page, NSString *biography);
// Posted, with the page as the object, when the header's pass finds SGRArtistPageArtist's answer changed, from nil too.
#define SGRArtistPageArtistDidChange @"SGRArtistPageArtistDidChange"
