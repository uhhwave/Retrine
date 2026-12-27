// Share cards (ShareCards.m): the song playing, or a few lines of its lyrics, drawn as an image over its cover
// blurred and handed to the system's share sheet, as the Music app shares lyrics. The player's ⋯ menu shares the
// song's (PlayerMenu.m), and holding a line of the lyrics opens the lines' picker (Redesigned/Lyrics/LyricCardPicker.h).
// Main thread; the drawing itself runs off it, from what the player already holds, with nothing asked of the network.
#import <UIKit/UIKit.h>

// A lyric card has room for this many lines with their pronunciation at a size that still reads.
enum { SGRLyricCardMostLines = 6 };

typedef NS_ENUM(NSInteger, SGRLyricCardFormat) {
    SGRLyricCardFormatImage = 0,
    SGRLyricCardFormatVideo = 1,
};

// One timed word or syllable within a lyric card line, times in milliseconds from track start.
@interface SGRLyricCardWord : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger startMs, endMs;
@property (nonatomic) BOOL joined;
@end

// A line on a lyric card: its words, its pronunciation (nil where it has none), and whether it reads right to left,
// which sets the side the line and its pronunciation keep to.
@interface SGRLyricCardLine : NSObject
@property (nonatomic, copy) NSString *text, *pronunciation;
@property (nonatomic) BOOL rightToLeft;
@property (nonatomic) BOOL redactsDiagnosticText;
@property (nonatomic) NSInteger startMs, endMs;
@property (nonatomic, copy) NSArray<SGRLyricCardWord *> *words;
@property (nonatomic, readonly) BOOL hasTiming;
@end

// The playing song's card (its cover, title and artist) through the share sheet, anchored on `source` on iPad.
void SGRShareSongCard(UIView *source);
// A card of `lines` of `trackID`'s lyrics (as SGKaraokePlayingTrack names a track), each with its pronunciation
// under it when `pronunciation` is set, through the share sheet presented on `host` from `item`. `done` runs on the
// main thread with whether the image was shared.
void SGRShareLyricCard(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, NSString *trackID, UIViewController *host,
                       UIBarButtonItem *item, void (^done)(BOOL shared));
// Renders an animated 4:5 MP4 lyric card video to `destinationURL` off the main thread. `cancelled` is polled before
// each frame; `done` runs on the main thread with success status and any error.
void SGRWriteLyricCardVideo(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, BOOL showMark, NSString *title,
                            NSString *artist, UIImage *cover, BOOL rightToLeft, NSURL *destinationURL,
                            BOOL (^cancelled)(void), void (^done)(BOOL ok, NSError *error));
// Exports an animated lyric card video to a temporary MP4 and presents the share sheet on `host` from `item`,
// cleaning up the temporary file once sharing finishes or is cancelled.
void SGRShareLyricCardVideo(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, BOOL showMark, NSString *trackID,
                            UIViewController *host, UIBarButtonItem *item, BOOL (^cancelled)(void),
                            void (^done)(BOOL shared));
