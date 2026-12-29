// The lyrics engine: timed lines and the player's clock, for the redesign's Apple Music style lyrics
// (Redesigned/Lyrics/SGRKaraokeView.h) and the lock screen (Shared/LockScreenLyrics). Spotify times
// whole lines or syllables; every line says how finely it was really timed
// (SGKaraokeTiming), so a line timed by the line lights up whole unless the user asks for the words
// inside it to be estimated (KaraokeTiming.m) and swept. The lines are read from the color-lyrics
// response as it arrives, or handed over by Shared/LyricsSources, and the position from the player's
// state (KaraokeSource.x).
#import <Foundation/Foundation.h>

@class SGModRow, SGModSection;
// LyricsSettings.m: the Lyrics page's parts (App/Pages.m puts the page together): where lyrics come
// from, naming the source (read by the redesign's lyrics view only), the lock screen, which
// language a line's translation is taken in, of those the lyrics come with, and the one Musixmatch's
// community translations are asked in (the redesign's lyrics being where translations show), whether lines timed only by the line are swept word by word, whether lines in other alphabets show again in Latin letters, and how much later than the song every line shows.
NSArray<SGModSection *> *SGLyricsSourcesSections(BOOL namingSource);
SGModRow *SGDeleteSavedLyricsRow(dispatch_block_t openOfflineSettings);
SGModRow *SGLockScreenLyricsRow(void);
SGModRow *SGLyricsTranslationLanguageRow(void);
SGModRow *SGLyricsWordTimingRow(void);
SGModRow *SGLyricsRomanisedRow(void);
// Inline choices beneath the pronunciation switch.
SGModRow *SGLyricsJapaneseReadingRow(void);
SGModRow *SGLyricsAlphabetRow(void);
NSArray<SGModRow *> *SGLyricsDelayRows(void);

// Shows a line written in another alphabet (Japanese, Korean, Chinese, Cyrillic, Greek, Thai, Arabic,
// Hebrew, Devanagari...) again under itself in Latin letters, before its translation. Off by default.
// Only the redesign's lyrics view draws it, and it applies at once: the switch posts the notification.
#define SGKeyLyricsRomanised @"spotifyglass.lyricsRomanised"
// A Japanese song reads in hiragana instead of romaji; kana and Latin stay as written. Off by default.
#define SGKeyLyricsJapaneseKana @"spotifyglass.lyricsJapaneseKana"
// Off: existing Latin/hiragana readings. On: Japanese and Chinese readings in Hangul.
#define SGKeyLyricsPronunciationHangul @"spotifyglass.lyricsPronunciationHangul"
extern NSNotificationName const SGLyricsRomanisedDidChangeNotification;
// Romanise.m: the selected alphabet, offline; nil where it has no letter of another script, or
// reads the same. With Japanese reading set to Hiragana, only tokens holding kanji change. `japanese` reads kanji the Japanese way, for a song SGLyricsLooksJapanese says is
// (a line of kanji alone would read as Chinese). Safe off the main thread, and kept per text.
NSString *SGLyricsRomanised(NSString *text, BOOL japanese);
// Always Latin romaji/pinyin regardless of the Hangul/hiragana display preferences, for cross-script title matching.
NSString *SGLyricsRomanisedLatin(NSString *text, BOOL japanese);
// Whether any of the lines has kana in it.
@class SGKaraokeLine;
BOOL SGLyricsLooksJapanese(NSArray<SGKaraokeLine *> *lines);

// Readings sit over the kanji, leaving shared kana at either end outside the run. Ranges use
// UTF-16 offsets into the original text. Safe off the main thread, and kept per text.
@interface SGLyricsRuby : NSObject
@property (nonatomic) NSRange range;
@property (nonatomic, copy) NSString *reading;
@end
NSArray<SGLyricsRuby *> *SGLyricsFurigana(NSString *text);
// Worker-only preparation, shared by lyric views. Explicit reading choices are a snapshot of the
// settings, never reread during a job. Results are bounded and reused by source text AND word clocks.
// Treat the returned models as immutable. Provider/AI pronunciation remains the caller's first choice.
@interface SGLyricsPreparedExtras : NSObject
@property (nonatomic, readonly) SGKaraokeLine *pronunciation;
@property (nonatomic, readonly) NSArray<NSValue *> *sourceRanges;
// Original lyric-word spans in the same UTF-16 coordinate space as sourceRanges.
@property (nonatomic, readonly) NSArray<NSValue *> *wordRanges;
@property (nonatomic, readonly) NSArray<SGLyricsRuby *> *ruby;
@end
SGLyricsPreparedExtras *SGLyricsPrepareExtras(SGKaraokeLine *line, BOOL japanese, BOOL hangul,
                                             BOOL hiragana, BOOL pronunciation, BOOL ruby);
// Main-thread entry/completion; snapshots the source lines before worker-only preparation.
void SGLyricsPrepareReadingsAsync(NSArray<SGKaraokeLine *> *lines, BOOL japanese, BOOL hangul, BOOL hiragana,
                                 void (^completion)(NSArray<SGLyricsPreparedExtras *> *extras));
// Completed readings published on main; object is the track whose surfaces should refresh.
extern NSNotificationName const SGLyricsReadingsDidChangeNotification;
#define SGKeyLyricsFurigana @"spotifyglass.lyricsFurigana"
SGModRow *SGLyricsFuriganaRow(void);

// The song's main language, as a base code, or nil when the distinct lines give no clear answer.
// Main thread; kept by the array's identity. Kana anywhere makes the song Japanese.
NSString *SGLyricsDetectedLanguage(NSArray<SGKaraokeLine *> *lines);
#define SGKeyLyricsTrackLanguages @"spotifyglass.lyrics.trackLanguages"
NSString *SGLyricsTrackLanguage(NSString *trackID);
// A nil tag removes the choice. At most 500 tracks; announces the track on the main queue.
void SGLyricsSetTrackLanguage(NSString *trackID, NSString *tag);
extern NSNotificationName const SGLyricsLanguageDidChangeNotification;
NSString *SGLyricsSongLanguage(NSString *trackID, NSArray<SGKaraokeLine *> *lines);
// A language's translation and pronunciation choices, applied together when the song changes.
#define SGKeyLyricsLanguageRules @"spotifyglass.lyrics.languageRules"
BOOL SGLyricsLanguageRule(NSString *language, BOOL *translation, BOOL *pronunciation);
void SGLyricsSetLanguageRule(NSString *language, BOOL translation, BOOL pronunciation);
SGModRow *SGLyricsLanguageRulesRow(void);

// Removes trailing bracketed extras and named versions, keeping the input if nothing remains.
NSString *SGLyricsSimplifiedTitle(NSString *title);
#define SGKeyLyricsSimplifyTitles @"spotifyglass.simplifyTitles"
SGModRow *SGSimplifyTitlesRow(void);
extern NSNotificationName const SGSimplifyTitlesDidChangeNotification;
// Main queue: drops kept lyrics and requests, announces the track, then asks again, keeping its pin.
void SGLyricsReload(NSString *trackID);
extern NSNotificationName const SGLyricsDidReloadNotification;

// Sweeps a line timed only by the line word by word, on the estimate of when each word is sung, as if
// the source had timed them. Off, such a line lights up whole as it starts. Off by default: the
// estimate is a guess dressed up as timing.
#define SGKeyLyricsSimulateWords @"spotifyglass.lyricsSimulateWords"
// Posted on main after the switch above changes, from the Lyrics page or the lyrics menu: it applies at once.
extern NSNotificationName const SGLyricsWordTimingDidChangeNotification;

// How finely a line was timed by where it came from. The words of a line timed by the line are still
// there, each with an estimated time, for a page that wants to sweep them anyway; a line with no time
// at all has start and end 0. Ordered finest first, so a line built from timed words is the default.
typedef NS_ENUM(NSUInteger, SGKaraokeTiming) {
    SGKaraokeTimingWords = 0,   // every word or syllable timed by the source
    SGKaraokeTimingLine,        // the line's start (and maybe its end); the words estimated
    SGKaraokeTimingNone,        // plain text, nothing timed
};

// Which edge a line is laid against. Apple Music puts a duet's second voice against the far one, so
// the two sides of the song read apart; a track sung by one voice stays leading throughout.
typedef NS_ENUM(NSUInteger, SGKaraokeAlign) {
    SGKaraokeAlignLeading = 0,
    SGKaraokeAlignTrailing,
};

@class SGKaraokePiece;
// Times in milliseconds from the start of the track.
// Provider clocks beyond a day are not usable song timing.
static const NSInteger SGKaraokeMaxTimeMs = 86400000;
@interface SGKaraokeWord : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger start, end;
// Set when nothing separates the word from the one before it, as between Japanese, Chinese or Korean
// syllables: the line lays it flush instead of leaving a space for a word break that is not there.
@property (nonatomic) BOOL joined;
// The source's timed pieces run together into the word (SGKaraokePieceLine), nil for a word that came whole. Not saved.
@property (nonatomic, copy) NSArray<SGKaraokePiece *> *pieces;
@end

// A copy shares the words, the backing and the pronunciation, which nothing changes once a line is
// built; a translation set on the copy leaves the original as it was.
@interface SGKaraokeLine : NSObject <NSCopying>
// File-owned words must never replace the ordinary offline sheet, including through
// provider walks, copies for translation, and deferred store writes.
@property (nonatomic) BOOL fileOwned;
// Original words remain the key for corrections and saved translations, whichever version is shown.
@property (nonatomic, copy) NSArray<SGKaraokeWord *> *sourceWords, *filledWords;
@property (nonatomic, copy) NSArray<SGKaraokeWord *> *words;
@property (nonatomic) NSInteger start, end;
// The voice singing the line, named as the source names it ("v1", "v2"), nil when it names none.
// SGKaraokeAlignVoices turns these into alignments, and Karaoke tells a duet's singers by them (SingParts.m).
@property (nonatomic, copy) NSString *voice;
// First appearance, independent of the side. Group numbers start at one; zero means a soloist.
@property (nonatomic) NSUInteger voiceIndex, groupNumber;
@property (nonatomic) SGKaraokeAlign align;
// How finely the source timed it; the words of a line built here from timed words are timed.
@property (nonatomic) SGKaraokeTiming timing;
// The (oh, aye) sung under the line, smaller and dimmer, nil for nearly every line. Its words are
// timed like any other and it is lit by the same sweep, a beat behind the line it hangs off.
@property (nonatomic, strong) SGKaraokeLine *backing;
// How the line sounds, written in the Latin alphabet (Apple Music's pronunciation): its words sung
// at the times of the line's own, each starting with the word it spells, and the backing's under the
// backing. nil where the source has none, or where it reads the same as the line.
@property (nonatomic, strong) SGKaraokeLine *pronunciation;
// The line in another language, the backing's words with it; nil where the source has none.
@property (nonatomic, copy) NSString *translation;
// The provider's language tag, or the selected filter if the provider gave no tag.
@property (nonatomic, copy) NSString *translationLanguage;
// A short explanation of a cultural reference, nil for nearly every line.
@property (nonatomic, copy) NSString *note;
// The translation came from a translator of the lyrics' menu (LyricsTranslation), not from the lyrics' source.
@property (nonatomic) BOOL translationMade;
// The pronunciation was written by an AI service asked from the lyrics' menu, not given by the lyrics' source.
@property (nonatomic) BOOL pronunciationMade;
// The line as its source gave it, where a word was swapped for a clean track or a lost space put back; nil for every other.
// A translation saved for either text is the line's.
@property (nonatomic, copy) NSString *givenText;
@end

// The line as one string, a space between the words that are not joined.
NSString *SGKaraokeLineText(SGKaraokeLine *line);
NSString *SGKaraokeSourceText(SGKaraokeLine *line);
// The letters and digits of a text alone, lowercased: a pronunciation or a translation that reads the
// same as its line is the line again, as an English line of a Japanese song is spelled out as itself.
NSString *SGLyricsBareText(NSString *text);
// The translation a drawing site shows under the line: its own, or nil when it only repeats the line
// (a translator can hand back a line already in the language as it was). The line still counts as
// translated, so the translation stays on it and is not asked for again.
NSString *SGLyricsShownTranslation(SGKaraokeLine *line);
BOOL SGLyricsTranslationMatches(NSString *language, NSString *wanted);
// Any top-level line has a nonempty stored translation, even whitespace or repeated original text.
BOOL SGLyricsHasTranslations(NSArray<SGKaraokeLine *> *lines);
// "en" of "en-GB". Cantonese (yue) is written as Chinese is, zh.
NSString *SGLanguageBase(NSString *tag);
// Takes the lines' translations away when they read as a language the iPhone is not set to. For those that name none: what
// was saved before, and Spicy Lyrics'. One the listener had made stays, as does what is too short to tell.
void SGKaraokeDropForeignTranslations(NSArray<SGKaraokeLine *> *lines);
// When the singing of a line is over: its own end, or its backing's when that runs on past it.
NSInteger SGKaraokeSungEnd(SGKaraokeLine *line);
// The one line a place with room for one names as the one being sung at `ms`. Two voices can sing
// over each other, and a line another voice comes in over keeps its place until it is sung out, so
// this is the earliest line still being sung; between lines, the last one begun; -1 before the first.
// The lock screen and the Live Activity show this one.
NSInteger SGKaraokeLeadLine(NSArray<SGKaraokeLine *> *lines, NSInteger ms);
// Past a line's end by this much, with the next line at least this far off, the lock screen lets the line go.
static const NSInteger SGKaraokeBreakMs = 4000;
static const NSInteger SGLyricsPageBreakMs = 3000;
// The ms after `position` at which the lock screen's line can next change, -1 for never: where SGKaraokeLeadLine
// or a break turns over (each line's start, SGKaraokeBreakMs before it, its sung end, and a ms past
// SGKaraokeBreakMs after its end and its sung end), and the word starts of line `wordsOf`, -1 for none. Some are
// only a wake that finds the same line.
NSInteger SGKaraokeMsToChange(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger wordsOf);
// Whether the text is written in a script that does not space its words, so the pieces of a line
// are words in their own right rather than halves of one.
BOOL SGKaraokeUnspacedScript(NSString *text);
BOOL SGKaraokeWrapsBetweenPieces(NSString *text);
BOOL SGKaraokeNeedsSpace(NSString *left, NSString *right);
// Only for newly parsed clocks, before publication.
BOOL SGKaraokeRepairClocks(NSArray<SGKaraokeLine *> *lines, NSInteger limitMs);
// Named voices alternate sides in first-heard order; unnamed providers keep explicit alignment.
void SGKaraokeAlignVoices(NSArray<SGKaraokeLine *> *lines);
BOOL SGKaraokeIsBreak(NSString *text);

// A color-lyrics body, protobuf or JSON, as lines: timed by the line where Spotify synced it, plain
// (SGKaraokeTimingNone) where it did not; nil for a body with no lines.
NSArray<SGKaraokeLine *> *SGKaraokeLinesFromBody(NSData *body);
// One timed piece of a line as a source sends it, before the pieces are run together into words: its
// text without the spaces around it, when it is sung, and whether a space stood before or after it. A
// piece with no text is a space.
@interface SGKaraokePiece : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger start, end;
@property (nonatomic) BOOL spaceBefore, spaceAfter;
@end
void SGKaraokeRestoreSpaces(NSArray<SGKaraokePiece *> *pieces, NSString *original);
// A line timed by the word from its pieces. A piece with no space between it and the one before runs
// on into that one's word ("wan", "ted" is "wanted"), sung until the later of the two ends; a piece of
// an unspaced script is a word of its own, joined to the one before. The line ends at `end`, or at its
// last word when that is later. nil when no piece has text.
SGKaraokeLine *SGKaraokePieceLine(NSArray<SGKaraokePiece *> *pieces, NSInteger start, NSInteger end);
// The lines with the spaces that their source left out between two words, where one of `texts` has the same letters and a space there;
// nil when none is missing. A word is parted where one of its pieces ends, and keeps their times. `whole`: the pieces are not known, as
// in saved lyrics, so a word that came whole is parted too and its time shared by the letters. Scripts written without spaces stay.
NSArray<SGKaraokeLine *> *SGKaraokeSpacedLines(NSArray<SGKaraokeLine *> *lines, NSArray<NSString *> *texts, BOOL whole);
// Lines timed only by their starts, the words inside them estimated; a ♪ or empty text is a break.
NSArray<SGKaraokeLine *> *SGKaraokeEstimatedLines(NSArray<NSNumber *> *starts, NSArray<NSString *> *texts);
// Lines with no time at all, for lyrics that come as plain text; a ♪ or empty text is dropped.
NSArray<SGKaraokeLine *> *SGKaraokeStaticLines(NSArray<NSString *> *texts);
NSArray<SGKaraokeLine *> *SGKaraokeLinesUntimed(NSArray<SGKaraokeLine *> *lines);
static inline BOOL SGKaraokeVideoKeepsTimes(NSInteger video, NSInteger recording) {
    const NSInteger toleranceMs = 2000;
    return video > 0 && recording > 0 && labs(video - recording) <= toleranceMs;
}
// The finest timing any of the lines has; SGKaraokeTimingNone for none at all.
SGKaraokeTiming SGKaraokeLinesTiming(NSArray<SGKaraokeLine *> *lines);
// Diagnostic text for the finest timing, including "untimed" for no lines.
NSString *SGKaraokeTimingName(NSArray<SGKaraokeLine *> *lines);
// The lines in the order they start, lines starting together kept as they came; the array itself when
// it is in order already, which it nearly always is.
NSArray<SGKaraokeLine *> *SGKaraokeInTimeOrder(NSArray<SGKaraokeLine *> *lines);

NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID);   // nil until the lyrics came
// The video's song when its words stand in for the video's, otherwise the track itself.
NSString *SGKaraokeLinesTrack(NSString *trackID);
void SGKaraokeKeepLines(NSString *trackID, NSArray<SGKaraokeLine *> *lines);
// Shared/Pixie/OfflineLyrics.x: the lines Pixie saved for a downloaded track, after a Retrine disk miss.
// YES when it looks, and then `done` comes on the main queue, with nil lines for none; NO at once, and
// `done` never comes, in a build without Pixie's offline lyrics.
BOOL SGPixieSavedLines(NSString *trackID, void (^done)(NSArray<SGKaraokeLine *> *lines, NSString *provider));
// Main queue: the track's kept lines, request marks and losses dropped.
void SGKaraokeForgetLyrics(NSString *trackID);
// Posted on the main queue, object the track's id as SGKaraokePlayingTrack names it, when lines are kept
// for it, and when a look for its lyrics (SGKaraokeLooking) ends with none, so a reader waiting on one
// learns the look is over.
extern NSNotificationName const SGKaraokeLinesKeptNotification;
// Whether the track's lyrics are being asked for at this moment, of the sources or of spclient after
// them: the ask in flight, not the pause before a lost one is asked again. A local file's walk can take
// tens of seconds. A walk LyricsSources runs for Spotify's own request is not seen here. Main queue.
BOOL SGKaraokeLooking(NSString *trackID);
// The headers spclient needs to answer a request as the signed-in app, read off Spotify's own requests:
// `use` runs at once when one has been seen, else with the first. Never logged or stored. Main queue.
void SGSpclientHeaders(void (^use)(NSDictionary<NSString *, NSString *> *headers));
NSDictionary<NSString *, NSString *> *SGSpclientCurrentHeaders(void);
// Asks spclient for a track's lyrics once, with the headers of Spotify's own requests, for when no
// page of Spotify's has asked for them, e.g. with the app in the background.
void SGKaraokeRequestLyrics(NSString *trackID);
// Main queue. Retain the shared keeper while a live reader needs it.
id SGKaraokeAcquireReader(void);
// Whether a launch or lock-screen reader keeps lyrics independently of temporary readers.
BOOL SGKaraokeRuns(void);
// Asks Spotify's JSON lyrics for the track once, and keeps its lines only if they are more finely
// timed than the ones kept: the lyrics view was left with plain text, and Spotify may have it timed.
void SGKaraokeAskSpotifyForTiming(NSString *trackID);
// Forgets the track's lines and, for the track playing, asks for them again as on a first play: the sources'
// order walked, then Spotify's own weighed against the answer. Main queue.
void SGKaraokeAskAgain(NSString *trackID);
// Whether EeveeSpotify is injected alongside the mod.
BOOL SGEeveeSpotifyInjected(void);
// EeveeSpotify is injected and answers Spotify's lyrics, by its own settings (lyricsSource, and
// patchType in its Reincarnated fork). Both answering the same request froze Spotify after launch, so
// then the mod's sources and its own requests for Spotify's lyrics stand aside (LyricsSources'
// SGLyricsEnabled, SGKaraokeRequestLyrics). Its settings are read once, as it reads them at launch.
BOOL SGEeveeLyricsOn(void);
// The Lyrics page's "Use these sources anyway", for an EeveeSpotify whose settings read wrong.
#define SGKeyLyricsBesideEevee @"spotifyglass.lyrics.besideEevee"
void SGKaraokeReaderWillChange(void);
// Keep received lyrics on disk; absent means on. Read at every request/write.
#define SGKeyLyricsOffline @"spotifyglass.lyrics.offline"
// SGEeveeLyricsOn, unless the user asked for the mod's sources beside it.
BOOL SGLyricsStandAsideForEevee(void);
// The base62 id, a local file's lyrics key (Shared/LocalFiles), nil before the player reported.
NSString *SGKaraokePlayingTrack(void);
NSInteger SGKaraokePositionMs(void);     // negative when unknown
// The output's custom delay (otherwise General delay) plus track and route offsets. Positive shows
// lines later, negative earlier: compare with position less this, and seek to a line's start plus
// this. Kept in memory and safe on any thread; no defaults read on the frame's clock.
#define SGKeyLyricsDelay @"spotifyglass.lyricsDelay"
#define SGKeyLyricsTrackOffsets @"spotifyglass.lyrics.trackOffsets"
#define SGKeyLyricsRouteOffsets @"spotifyglass.lyrics.routeOffsets"
NSInteger SGKaraokeDelayMs(void);
NSString *SGLyricsOutputName(void);
NSInteger SGLyricsDelayMs(void);
// A negative value means the output uses General delay; zero is a valid custom delay.
NSInteger SGLyricsOutputDelayMs(void);
void SGLyricsSetOutputDelayMs(NSInteger ms);
// Main queue, after an offset is set or the output changes.
extern NSNotificationName const SGLyricsOffsetsDidChangeNotification;
NSInteger SGLyricsTrackOffsetMs(NSString *trackID);
// Clamped to -5000...5000; zero removes it. At most 500 tracks, always keeping the one just set.
void SGLyricsSetTrackOffsetMs(NSString *trackID, NSInteger ms);
// The output's portName, nil for the built-in speaker or receiver; offsets use its port UID.
NSString *SGLyricsRouteName(void);
NSInteger SGLyricsRouteOffsetMs(void);
// The same clamp; zero removes it, and the built-in speaker and receiver are left alone.
void SGLyricsSetRouteOffsetMs(NSInteger ms);
void SGKaraokeSeek(NSInteger ms);
id SGKaraokePlayer(void);                // SPTEsperantoPlayer, nil before the app asked it for its state
// A track the player has reported, by its base62 id; nil for one it has not played this session.
@class SPTPlayerTrack;
SPTPlayerTrack *SGKaraokeTrackFor(NSString *trackID);
// Keeps a track seen elsewhere, by its base62 id, so a source can name it before the player has reported it.
void SGKaraokeRememberTrack(SPTPlayerTrack *track, NSString *trackID);
