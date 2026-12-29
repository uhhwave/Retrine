// The default look of every page of the mod's: cards of #1C1C1E on black, 13pt titles over 11pt
// gray subtitles in Spotify's typeface, 11pt section headers and notes, a white symbol on a colored
// rounded square leading a row, gray chevrons, switches in the look's accent color. The text follows Dynamic
// Type through the accessibility sizes, and the app font of Shared/Fonts.
#import <UIKit/UIKit.h>
#import "SGPageTheme.h"

static inline UIColor *SGPagePrimary(void) { return SGPageColors.primary ?: UIColor.whiteColor; }
static inline UIColor *SGPageTrack(void) { return SGPageColors.hairline ?: [UIColor colorWithWhite:1 alpha:0.16]; }
static inline UIKeyboardAppearance SGPageKeyboard(void) {
    return SGPageColors.style == UIUserInterfaceStyleLight ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark;
}

UIColor *SGGrey(void);   // the secondary label's gray
UIColor *SGGreen(void);
UIColor *SGOnAccent(void); // black or white text on the accent
UIColor *SGAccentMark(void); // a visible accent mark on a dark card
UIColor *SGAccentFill(void);
UIColor *SGRed(void);
UIColor *SGPageBackground(void);
UIColor *SGCardBackground(void);
extern const CGFloat SGCardRadius;
void SGDressTable(UITableView *table);
UIFont *SGBoldTitleFont(void);
UIFont *SGSearchFont(void);
UIFont *SGPageFont(CGFloat size, BOOL bold);
UIFont *SGTitleFont(void);      // a row's title and value, 13pt
UIFont *SGSubtitleFont(void);   // subtitles, section headers, footers and notes, 11pt
// Both grow through the accessibility sizes with no cap. A control beside a row's title, or text inside a
// drawing of fixed size, caps its copy so the title keeps its room.
UIFont *SGCappedFont(UIFont *font, CGFloat largest);
// System type at the current Dynamic Type category, capped by category rather than point size.
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest);
// Preserve the chosen face and size, replacing its feature settings with tabular digits; nil stays nil.
UIFont *SGMonospacedDigitsFont(UIFont *font);
BOOL SGAccessibilityTextSize(void);   // an accessibility size, where a row's value goes under its title
// Wider than the end of a row holds, which is less beside an ⓘ: a page's or a menu's value then goes under its title too.
BOOL SGValueTooWide(NSString *value, BOOL besideInfo);
// sizes the title wrapped across the row with the value under it, then the subtitle when it has one. The
// layout returns the y under the text; the height is the same text measured at the same width.
CGFloat SGTextHeight(NSString *text, UIFont *font, CGFloat width);   // wrapped at `width`, 0 for no text
CGFloat SGSliderTextHeight(NSString *title, NSString *subtitle, CGFloat width);
CGFloat SGLayOutSliderText(UILabel *title, UILabel *value, UILabel *subtitle, CGFloat x, CGFloat y, CGFloat width);
// Takes the 13pt title font off Spotify's own settings list, once, for the Mod Settings row the mod adds to it
// (App/ModSettings.x), which reads as one of Spotify's rows; SGSpotifyListFont hands it out.
void SGAdoptFonts(UIView *list, UIView *exclude);
UIFont *SGSpotifyListFont(void);

UIImageView *SGSymbolView(NSString *name, CGFloat size, UIImageSymbolWeight weight, CGFloat box);
// A white symbol on a rounded square of `color`, the leading icon of a row; SGTileImage's square is gray.
UIImage *SGTileImageTinted(NSString *symbol, UIColor *color);
UIImage *SGTileImage(NSString *symbol);
// The chevron of a row that opens a page, in the tertiary label's gray.
UIImageView *SGChevronView(void);
UIImageView *SGOutsideArrow(void);
UILabel *SGValueLabel(NSString *value);
UIView *SGValueAndChevron(NSString *value);
UIView *SGLabelAndChevron(UILabel *label);
UIView *SGReadingPair(UIView *first, UIView *second, CGFloat gap);
void SGEndWithValue(UITableViewCell *cell, NSString *value);
UIButton *SGMenuButton(NSString *title, NSString *value, BOOL besideInfo, NSArray<UIMenuElement *> *items);
void SGEndWithMenu(UITableViewCell *cell, UIView *end, NSString *value);
UIView *SGWithInfo(UIView *end, void (^tapped)(void));
UIView *SGEndWithoutInfo(UIView *end);
void SGGlassSheet(UINavigationController *sheet);
BOOL SGOnGlassSheet(UIViewController *page);
static const CGFloat SGWaitingAlpha = 0.4;
void SGSetEndAlpha(UITableViewCell *cell, CGFloat alpha);
void SGSeparatorFrom(UITableViewCell *cell, CGFloat start);
CGFloat SGFitSegments(UISegmentedControl *control, CGFloat width);
CGFloat SGSegmentsHeight(NSArray<NSString *> *titles, CGFloat width);
void SGDressSearchBar(UISearchBar *bar);
CGFloat SGSearchBarHeight(void);
// The separator inset of a row led by a tile, so the hairline starts under the title as in Settings.
extern const CGFloat SGTileRowInset;
// A gray note in a wrapper view, for a table header or footer; SGFitNote sizes it to its text.
UIView *SGNote(NSString *text);
void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom);
// The now playing bar and the tab bar float over the content, so a page insets itself under them.
void SGInsetForBars(UITableView *table);
void SGFitPageColumn(UITableViewController *page);
UIEdgeInsets SGPageColumnSides(UIView *view);
BOOL SGPageBarSpan(UIView *host, UITableView *table, CGFloat widest, CGFloat *x, CGFloat *width);
CGFloat SGBarBottomInsetForView(UIView *view, CGFloat *floating);
extern CGFloat (^SGPlayerBarDrop)(void);
extern CGRect (^SGPlayerBarRow)(UIView *host);
extern CGRect (^SGPageAccessoryRow)(UIView *host);
extern NSNotificationName const SGPlayerBarMovedNotification;
void SGPlayerBarMoved(void);
// Keep a preview above the scrolling rows, preserving an offset already at the top.
void SGPositionPinnedPreview(UITableView *table, UIView *header, CGFloat height);

CGFloat SGSectionHeaderHeight(void);   // grows with the header's text
extern const CGFloat SGSectionGap;   // above a section with no header, so its card does not touch the one before
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName);
void SGFillActionCell(UITableViewCell *cell, NSString *title, NSString *subtitle, BOOL erases);
UIView *SGSectionHeader(UITableView *table, NSString *title);
UIView *SGSectionFooter(UITableView *table, NSString *text);
CGFloat SGSectionFooterHeight(UITableView *table, NSString *text);
UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier);

void SGOpenURL(NSString *url);
void SGOfferRestart(NSString *message);
void SGAskToErase(NSString *title, NSString *message, NSString *button, void (^then)(void));
// Informational alert on the supplied presenter, with one localized cancel-style OK action.
void SGPresentInformation(UIViewController *presenter, NSString *title, NSString *message);
void SGPresentAfterMenu(UIViewController *controller);
extern NSString *const SGRepoURL;
// The controller on top of the key window, through whatever is presented over it.
UIViewController *SGTopController(void);
// `panel` as a dark popover from `from` (beside it on a phone on its side, where `from` leaves room there), at its
// preferredContentSize, a popover on iPhone too, after the menu it was picked from.
void SGPresentPopover(UIViewController *panel, UIView *from);
// Words that only inform, so no alert (the HIG's rule): `title` over `message` in a popover from `from`, gone at a tap
// outside it, scrolling where the text is taller than the room. Both strings are shown as given, so localize them first.
void SGShowInfo(NSString *title, NSString *message, UIView *from);
// SGWithInfo whose ⓘ opens SGShowInfo.
UIView *SGWithInfoText(UIView *end, NSString *title, NSString *message);
// What a tap came to when there is nothing to answer (nothing to do, or done): a note at the top of the screen that
// blocks nothing, read out by VoiceOver, gone by itself after long enough to read it or at a tap on it. Asked for as a
// file picker hands over its pick, it waits for the picker. Both strings are shown as given; `message` may be nil.
void SGShowToast(NSString *title, NSString *message);
