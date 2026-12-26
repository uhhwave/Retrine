// What the Logos files hold for the page: the accent colors as Accent.x and SGRAccent.x read them, and the
// font choice as Fonts.x reads it. And the tokens the glass rows' SGRGlass.m links against, as SGRTokens.m has them.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/ListeningStats/ListeningStats.h"

@implementation SGShownTrack
- (NSString *)title { return @"Preview song"; }
- (NSString *)artist { return @"Preview artist"; }
- (NSString *)uri { return @"spotify:track:preview"; }
@end
void (^harnessCover)(UIImage *);
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
SPTPlayerState *SGPlayerState(void) { return nil; }
SGPlayLog *SGListeningLog(void) { return nil; }
SGShownTrack *SGShownTrackNow(void) { return [SGShownTrack new]; }
void SGShownTrackArtwork(SGShownTrack *track, void (^done)(UIImage *)) { harnessCover = done; }
UIImage *SGPlaceholderArtwork(UIColor *tint) { return [UIImage systemImageNamed:@"music.note"]; }

BOOL harnessSolidGlass;
BOOL SGRPageFullCover(NSString *key) { return SGHidden(key); }
#define SGRReduceTransparency systemReduceTransparency
#define SGRAccent tokenAccent
#import "Redesigned/Kit/SGRTokens.m"
UIViewController *SGRThemeSettingsPage(void) { return nil; }
#undef SGRAccent
#undef SGRReduceTransparency
BOOL SGRReduceTransparency(void) { return harnessSolidGlass || systemReduceTransparency(); }
UIView *SGRAlbumPageOf(UIView *view) { return nil; }
UIView *SGRArtistPageOf(UIView *view) { return nil; }
UIView *SGRPlaylistPageOf(UIView *view) { return nil; }
void SGRLayoutPinnedTitle(UIView *page, UIView *title, UILabel *text) {}

static NSInteger valid(NSInteger rgb) {
    return rgb >= 0 && rgb <= 0xFFFFFF ? rgb : -1;
}

NSInteger SGAccentRGB(void) { NSInteger rgb = valid(SGInt(SGKeyAccent, -1)); return rgb < 0 ? SGSpotifyGreen : rgb; }
UIColor *SGRAccentColor(void) { NSInteger rgb = valid(SGInt(SGRKeyAccent, SGRDefaultAccent)); return rgb < 0 ? nil : SGColorRGB(rgb); }
NSInteger SGRAccentRGB(void) { NSInteger rgb = valid(SGInt(SGRKeyAccent, SGRDefaultAccent)); return rgb < 0 ? SGSpotifyGreen : rgb; }
NSInteger SGRPickedAccentRGB(void) { return SGRAccentRGB(); }
UIColor *SGRAccent(void) { return SGColorRGB(SGRAccentRGB()); }
void SGRAccentPreferencesChanged(void) {}
void SGRefreshExplicitBadges(void) {}
void SGRRefreshExplicitBadges(void) {}

SGAppFont SGAppFontChosen(void) {
    NSInteger font = SGInt(SGKeyAppFont, SGRedesignedUIStored() ? SGAppFontSystem : SGAppFontSpotify);
    return font >= SGAppFontSpotify && font <= SGAppFontLibrary ? font : SGAppFontSpotify;
}

NSArray<NSString *> *SGAppFontNames(void) {
    return @[SGRedesignedUIStored() ? @"Spotify Mix" : @"Default", @"San Francisco", @"SF Rounded", @"New York", @"SF Mono"];
}

NSArray<NSString *> *SGAppFontFamilies(void) {
    return @[@"Avenir Next", @"Georgia"];
}

// Theme/LookPictures.m: the App look row, whose pictures the harness does not draw.
SGModRow *SGRLookRow(void) { return [SGModRow new]; }
