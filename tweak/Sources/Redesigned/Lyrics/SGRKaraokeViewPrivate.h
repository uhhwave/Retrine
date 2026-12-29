#import "SGRKaraokeView.h"
#import "Redesigned/Player/PlayerElements.h"
#import "SGRKaraokeInternal.h"
#import "AutoTranslation.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Theme/SGRTheme.h"

static inline SGRThemePalette *playerLyricsPalette(SGRKaraokeView *view) {
    if (view.sizePlace != SGRLyricsPlacePlayer) return nil;
    SGRThemePalette *palette = SGRThemeForPage(@"player");
    return palette.style == UIUserInterfaceStyleLight ? palette : nil;
}

@class SGRShaderLyricsState, SGRWordStudy, SGRSingButton, SGRTranslationStatusView, SGLyricsLink;

// The Music app's, scaled by the Lyrics page's blur: no line next to what is sung is sharp. A line coming up is
// blurred by one more than its distance and a line gone by by two more, up to kMaxBlur, the radius its lyrics view
// holds every line under; the steps were measured off its
// player (2026-11-25).
static const CGFloat kBlurAhead = 1, kBlurBehind = 2, kMaxBlur = 4;
// The line naming the source, under the lyrics, which fade out above it and the buttons beside it. It
// wraps onto a second line rather than run under the buttons beside it, and a tap this far around it
// opens the pages it links to.
static const CGFloat kCreditSize = 12, kCreditGap = 12, kCreditSlop = 8;
// The button for the pronunciation and the translation, in the bottom leading corner as Apple Music
// has it, and the gap between it and the credit beside it. The translate glyph is half again as wide as the
// mic's across from it, so it is drawn smaller to weigh the same: 14 pt is about the mic's 17 pt in area.
static const CGFloat kExtrasSide = 44, kExtrasBottom = 12, kExtrasGlyph = 14;
static NSString *const kReturnMotion = @"lyricsReturn";
static const NSTimeInterval kRestyleFade = 0.25;

// Two voices can sing at once, rarely more; past this many, the latest ones wait their turn.
enum { kMostSung = 6 };

// Posted on main, with the track, as a song's line corrections change: every page showing that song shows them.
static NSNotificationName const SGRLineCorrectionsDidChangeNotification = @"SGRLineCorrectionsDidChange";

typedef struct {
    double ms;
    NSInteger last, sung[kMostSung];
    NSUInteger count;
} SGRVoiceBoundary;

// A pause long enough for the dots, and the line after it.
typedef struct {
    NSInteger start, end;
} SGRKaraokeBreak;

@interface SGRCreditLabel : UILabel
@property (nonatomic, copy) BOOL (^activate)(void);
@end

@interface SGRLyricTap : UITapGestureRecognizer
@property (nonatomic, copy) void (^press)(BOOL down);
@end

// A way to translate a song: the lines, the track and the language in, one translation per line out, or a
// message to show. Main queue.
typedef SGRAutoTranslated SGRTranslated;

static inline BOOL timedVerse(SGKaraokeLine *line) {
    return line && line.timing != SGKaraokeTimingNone && line.start >= 0 && heldLineText(line).length;
}

@interface SGRKaraokeView () {
#if SG_CLOVER
    SGRShaderLyricsState *_shaderState;
#endif
    UIScrollView *_scroll;
    SGRLyricTap *_tap;
    CALayer *_pressPlate;
    NSHashTable<CALayer *> *_flashPlates;
    UILabel *_browseTime;
    UIView *_browsePlate;
    SGRPlayerElementStyle _timestampStyle;
    __weak SGKaraokeLine *_browseTimeLine;
    NSNumber *_pinnedVerse;
    CGFloat _pinnedBaselineY, _pinnedOffset;
    BOOL _browsing;
    // The anchor and the open break as they were when the page was taken by hand, which the stack keeps to
    // until it follows the song again (topOfLine:).
    CGFloat _browseAnchor;
    NSInteger _browseBreak;
    NSIndexSet *_browseRevealed, *_revealedBackings;
    double _backingFrom, _backingUntil;
    BOOL _progressiveBacking;
    CADisplayLink *_link;
    NSString *_linkState;
    CFTimeInterval _displayTarget;
    NSTimer *_boundaryWake;      // instead of polling when an advancing clock has a known static interval
    NSTimer *_plainRelease;      // the one screen-awake deadline of a stationary sheet
    BOOL _holdingAwake;
    BOOL _pendingLayout, _pendingRestyle, _pendingLook, _pendingTranslations, _pendingExtras, _pendingCreditStyle;
    CFTimeInterval _stirredAt;   // when something last set the page moving
    NSString *_track;
    CFTimeInterval _trackAt;   // when it became the one shown
    NSArray<SGKaraokeLine *> *_lines;
    // The keeper's last snapshot found equivalent to _lines, so tick compares a snapshot once, not every frame.
    NSArray<SGKaraokeLine *> *_reconciled;
    NSArray<SGKaraokeLine *> *_waiting;      // better ones that go up once the page is no longer held (isHeld)
    NSArray<SGKaraokeLine *> *_coming;       // the ones being measured to go up, as long as _build is still _comingBuild
    NSUInteger _comingBuild;
    // The song is placed from its lines' heights alone; views exist for the lines in and near sight.
    NSArray<NSNumber *> *_tops;   // where each line starts in the stack
    NSArray<NSNumber *> *_backingRooms;
    CGFloat _topsGap;
    CGFloat _stackEnd;            // where the last line's gap ends: the credit's place
    NSMutableDictionary<NSNumber *, SGRKaraokeLineView *> *_shown;   // the views there are, by line
    CGFloat _focusTop;            // the original lyric baseline less the resting font's ascent
    CGFloat _sightOffset, _sightFocus;   // what the views in sight were last chosen for
    NSNumber *_rebasedOffset;
    NSSet<SGRKaraokeLineView *> *_movingRows;
    NSUInteger _sightArrangement;
    NSUInteger _build;   // counts the songs and widths measured, so a measurement that is late is dropped
    UIFont *_font;
    // What is sung now. Most of the time one line, the one at the anchor; where voices overlap, every
    // line being sung, the stack arranged around the one that began first; through a break, none,
    // and the dots at the anchor with the line after them just below.
    SGRVoiceBoundary *_boundaries;
    NSUInteger _boundaryCount, _cursor;
    SGRKaraokeBreak *_breaks;
    NSInteger _sung[kMostSung];
    NSUInteger _sungCount;
    NSMutableIndexSet *_staleSung;
    BOOL _syncingSung;
    NSInteger _focus;       // the line the stack is arranged around, -1 before the first
    NSInteger _openBreak;   // the line the open break comes before, -1 while no break is open
    NSUInteger _arrangement;   // counts the changes to the three above, for the views in sight
    double _cascadeRate;
    BOOL _tapGlide;
    SGRKaraokeBreakView *_dots;
    NSInteger _dotsLine;   // the line the break the dots are timed for comes before
    CFTimeInterval _stillSince;   // when the position stopped moving, 0 while it moves
    SGRKaraokeStyle *_style;   // how the lines were laid out
    SGRWordStudy *_study;
    CGFloat _studyTrim;
    BOOL _hasSpoken, _hasTranslation;   // whether the song has any line with either
    BOOL _hasNotes;   // whether any line has a cultural note
    BOOL _untranslated;   // whether a line with words has no translation, which a translator can fill in
    BOOL _autoQueued;
    BOOL _madeTranslation;   // whether a line shows a translation made here, which the menu can make again or remove
    BOOL _foreign;        // whether the song is in a language other than the one translations are asked in
    BOOL _languageReady;
    NSUInteger _languageRequest;
    NSString *_detectedLanguage;
    UIView *_extrasBox;   // the Kit's glass and _extras over it, which holds none, so its alpha can fade
    UIButton *_extras;
    NSString *_extrasGlyph;   // the glyph _extras shows: translate while it has languages to offer, else ellipsis
    NSArray<SGKaraokeLine *> *_asking;        // the lines an AI service is writing pronunciations or notes for
    SGRSingButton *_sing;   // across from _extras
    UIView *_rotateBox;
    UIButton *_rotate;
    UIView *_statusBox;     // between the two: automatic translation's note, faded with the extras
    SGRTranslationStatusView *_status;
    UIButton *_loadFailure;
    UIScrollView *_empty;
    UIStackView *_emptyActions;
    UILabel *_emptyMessage;
    CGFloat _builtWidth, _placedHeight;
    NSArray<SGKaraokeLine *> *_voicesOf;   // the lines _twoVoices was settled for
    BOOL _twoVoices;
    BOOL _showing;
    NSMapTable<UIView *, NSNumber *> *_siblingAlphas;
    BOOL _detached, _restoringRows;
    SGKaraokeLine *_detachedAnchor;
    CGFloat _detachedAnchorY;
    CAGradientLayer *_fade;
    CGFloat _micScrollClearance;
    SGRCreditLabel *_credit;
    NSString *_creditSource;   // the source the credit was settled on, nil until the lyrics name one
    NSArray<SGLyricsLink *> *_creditLinks;
    CGFloat _fontSize, _margin, _lineGap, _blurScale, _maxBlur;
    SGRLyricsAnchor _anchor;
    NSInteger _contextRadius;
    BOOL _crediting;   // Show source, read once: the page asks for the source on every frame until it has one
    double _clock, _clockRate;
    NSInteger _reported;
    CFTimeInterval _clockTime;
    NSInteger _seekTo;      // the line a tap seeked to, held by the clock until the player reports it
    CFTimeInterval _seekAt;   // when, 0 while no seek is waiting
    BOOL _sweepsEstimates;   // the Lyrics page's "Simulate word-by-word timing", read again as it changes
    BOOL _plain;             // the song has no timing at all: every line lit, nothing follows the clock
    NSArray<SGKaraokeLine *> *_sample;   // the preview's lines, nil for the player's
    NSInteger _sampleLength;
    CFTimeInterval _sampleEpoch;
    NSDictionary<NSNumber *, NSArray<SGLyricsMeaning *> *> *_meanings;   // Genius's, by line
    NSUInteger _meaningsAsked;
    UIEditMenuInteraction *_editMenu;   // a held line's Copy, Share and Meaning
    NSUInteger _translationPage;
    UIAlertController *_translationAlert;
    __weak UIView *_alertCover;
    NSString *_coverKey;
    SGRKaraokeLineView *_heldLine;   // the line the menu that is up was opened on
    id<NSCopying> _heldKey;   // that menu's configuration's identifier: its dismissal is the one that lets the line go
    // The stored corrections of _correctionsTrack's lines, by line, read for _correctionsOf (corrections).
    NSArray<SGKaraokeLine *> *_correctionsOf;
    NSString *_correctionsTrack;
    NSArray<NSString *> *_correctionKeys;
    NSDictionary<NSNumber *, NSString *> *_corrections;
    // The words made for each corrected line, by line and correction, so every copy of it shares the words the
    // layout's extras are kept under (line:correctedTo:).
    NSMapTable<SGKaraokeLine *, NSDictionary<NSString *, SGKaraokeLine *> *> *_correctedRuns;
    BOOL _renderingSuspended, _extrasHidden;
    NSString *_sampleStyleIdentifier;
}
- (void)alignFade;
- (void)clearBottomRow;
- (BOOL)gestureOverControls:(UIGestureRecognizer *)gesture;
- (CGFloat)bottomAboveControls:(CGFloat)bottom;
- (CGFloat)restingAnchor;
- (void)placeStudy;
- (void)reconcilePresentation;
- (void)setShowing:(BOOL)showing;
- (void)dropLines;
- (void)updateRecoveryFor:(NSString *)track kept:(NSArray *)kept;
- (BOOL)visibleForTranslationOf:(NSString *)track;
- (void)leaveTranslationPage;
- (void)presentPendingTranslationAlert;
#if SG_CLOVER
- (void)sg_syncShaderGeometry;
#endif
@end

@interface SGRKaraokeView (Actions) <UIEditMenuInteractionDelegate, UIGestureRecognizerDelegate>
- (void)showPress:(BOOL)down;
- (void)clearTapHighlights;
- (void)applyPlateInk:(CALayer *)plate;
- (void)tapped:(UITapGestureRecognizer *)tap;
- (void)held:(UILongPressGestureRecognizer *)hold;
- (void)seekToLine:(SGKaraokeLine *)line;
- (void)letGoOfHeldLine;
- (BOOL)studyLine:(SGRKaraokeLineView *)row offset:(NSUInteger)offset;
- (void)copyLine:(NSString *)text;
- (void)shareLine:(NSString *)text from:(UIView *)view;
- (void)shareCardFrom:(SGRKaraokeLineView *)view;
- (BOOL)editLine:(SGRKaraokeLineView *)view;
- (void)correctionsChanged:(NSNotification *)note;
- (NSDictionary<NSNumber *, NSString *> *)corrections;
- (NSArray<NSString *> *)correctionKeys;
- (SGKaraokeLine *)shownLine:(NSUInteger)index;
- (NSArray<SGKaraokeLine *> *)shownLines;
- (NSArray<SGKaraokeLine *> *)shownLinesFor:(NSArray<SGKaraokeLine *> *)lines;
- (void)askMeanings;
@end

@interface SGRKaraokeView (Browsing) <UIScrollViewDelegate>
- (void)updateBrowseTime;
- (void)followSong;
- (void)resumeBrowseReturn;
- (void)glideTo:(NSInteger)ms;
- (CGFloat)baselineOfLine:(UIView *)line at:(NSUInteger)index;
- (NSNumber *)browseAnchorAt:(CGFloat *)viewportY;
- (void)restoreAnchor:(NSUInteger)index viewportY:(CGFloat)y;
- (void)keepRowsThroughTransaction:(NSArray<SGRKaraokeLineView *> *)rows;
@end

@interface SGRKaraokeView (Playback) <SGPlayerStateObserver>
- (void)scheduleLink;
- (void)frameRateChanged;
- (void)sceneActivityChanged:(NSNotification *)note;
- (void)playerTransitionChanged:(NSNotification *)note;
- (void)playbackClockChanged:(NSNotification *)note;
- (void)sheetChanged:(NSNotification *)note;
- (void)awakeSettingChanged;
- (void)holdAwake:(BOOL)wanted;
- (void)cancelAwakeDeadline;
- (void)stir;
- (void)tick;
- (NSArray<SGKaraokeLine *> *)linesFor:(NSString *)track;
- (BOOL)isHeld;
- (BOOL)isTranslating;
- (double)clockMs;
- (void)timeLines;
- (NSUInteger)sungAt:(double)now into:(NSInteger *)sung focus:(NSInteger *)focus openBreak:(NSInteger *)openBreak;
- (NSTimeInterval)placementBudgetAt:(double)now;
@end

@interface SGRKaraokeView (Layout)
- (void)rebuild;
- (void)restyle;
- (void)replaceWith:(NSArray<SGKaraokeLine *> *)lines;
- (void)crossfade;
- (void)forgetSung;
- (void)letGoOfLineView:(SGRKaraokeLineView *)view;
- (void)dropLineViews;
- (void)dropMeasuredLines;
- (NSIndexSet *)revealedBackingsAt:(double)ms;
- (NSIndexSet *)activeBackings;
- (CGFloat)effectiveTopOfLine:(NSUInteger)index;
- (CGFloat)heightOfLine:(NSUInteger)index;
- (CGFloat)topOfLine:(NSInteger)index;
- (CGFloat)breakRoom;
- (CGFloat)lineWidth;
@end

@interface SGRKaraokeView (Viewport)
- (void)arrangeAt:(double)now glide:(BOOL)glide;
- (SGRKaraokeLineView *)viewForLine:(NSInteger)index;
- (void)showLinesInSight;
- (void)syncSungRowsAt:(double)now;
- (void)placeLine:(SGRKaraokeLineView *)view at:(NSInteger)index budget:(NSTimeInterval)budget;
- (void)placeLinesWithBudget:(NSTimeInterval)budget;
- (void)placeBreak;
- (void)creditTo:(NSString *)source;
- (void)updateFocusTop;
- (void)updateScrollExtent;
- (void)removeStudy;
- (void)expandStudyLine;
@end

@interface SGRKaraokeView (Menu)
- (void)offerExtras;
- (void)wordTimingChanged;
@end

@interface SGRKaraokeView (Translations)
- (void)loadSavedTranslationThen:(void (^)(void))done;
- (void)countTranslations;
- (void)refreshTranslationStatus;
- (void)updateStatusInteraction;
- (void)translationProgressChanged:(NSNotification *)note;
- (void)retryTranslationOf:(NSString *)track language:(NSString *)language;
- (void)queueAutomaticTranslation;
- (void)autoTranslationSettingsChanged;
- (void)translateWith:(SGRTranslator)translator again:(BOOL)again track:(NSString *)asked language:(NSString *)askedIn;
- (void)removeTranslationOf:(NSString *)track language:(NSString *)language;
- (void)translationDidChange:(NSNotification *)note;
- (void)translationsChanged;
- (NSString *)songLanguage;
- (void)analyzeLanguage;
- (void)takeSavedAI;
- (void)aiResultsChanged:(NSNotification *)note;
- (void)askAI:(SGLyricsAI)service notes:(BOOL)notes track:(NSString *)asked language:(NSString *)askedIn;
@end
