// What Retrine DJ learned, kept and at hand: the history file (SGDJNotebook.h), read once in the background when the DJ is first needed, and what is made of
// it (SGDJTaste.h). Stays on the phone unless the listener chooses a backup folder. Main queue.
//
// Each account of Spotify's has its own, under the part of its hash that SGDJAccount gives. While none is known nothing is learned or kept.
#import <UIKit/UIKit.h>
#import "SGDJTaste.h"

#define SGKeyVitrineDJLearns @"spotifyglass.vitrineDJ.learns"   // on until switched off

void SGDJLearningBegin(void (^ready)(void));   // `ready` may be nil, and runs at once when the account's file was read
void SGDJLearningTurns(void);                  // another account may be signed in, or none
SGDJTaste *SGDJTasteNow(void);                 // nil until the file was read
NSString *SGDJOutput(void);                    // where the sound goes, as AVAudioSession's port type
BOOL SGDJLearnsNow(void);                      // the switch is on, an account is known, and it is no night of "Not me tonight"
// May be captured on a player callback thread. Forget everything and a new account scope retire pending saves and feedback.
uint64_t SGDJLearningGeneration(void);
BOOL SGDJLearningCurrent(uint64_t generation);
typedef void (^SGDJCommitSave)(dispatch_block_t changes);
void SGDJLearnInTurn(uint64_t generation, void (^prepare)(SGDJCommitSave commit));
// Writes it down and learns from it, unless the switch is off. The song's `facts` go in the file of songs with some others, at one time.
void SGDJLearn(SGDJNote *note);

// What Spotify says of the listener's own songs is not at hand when they play, so many are asked for at once.
enum { SGDJSongsWait = 20, SGDJSongsAtOnce = 50 };
// The songs to ask for now, the newest first, and nil mostly: once SGDJSongsWait more were written down without it, and when a `set` is picked, once an hour at most. None while nothing is learned.
NSArray<NSString *> *SGDJSongsToAsk(BOOL set);
// Spotify answered for the songs `asked`, and these are what it knows, nil when a part of its answer was missing: then they are not asked for again in this launch. What they say of songs that the DJ played counts from the next launch.
void SGDJKeepSongs(NSArray<NSString *> *asked, NSDictionary<NSString *, SGDJSong *> *songs);
NSDictionary<NSString *, NSDictionary *> *SGDJTold(void);   // as SGDJToldAlso has it
void SGDJTell(NSString *subject, NSString *name, SGDJWord word);
@class SGDJFound;
typedef void (^SGDJArtistReply)(NSData *answer);
SGDJArtistReply SGDJArtistFeedback(SGDJWord word, void (^done)(BOOL answered, SGDJFound *artist));
void SGDJForget(NSString *subject);            // what was learned and what was said
// That the song was hidden or refused, with all that this taught. `done` runs when the DJ can pick it again.
void SGDJTakeBack(NSString *song, void (^done)(void));
void SGDJForgetAll(void);
extern NSNotificationName const SGDJForgotAll;   // so that what was thought of the songs that wait goes too
void SGDJLearningFlush(void);
extern NSNotificationName const SGDJLearningChanged;
void SGDJLearningSnapshot(void (^done)(NSDictionary *memory));
void SGDJLearningMerge(NSDictionary *memory, void (^done)(BOOL restored));

// The active account's learning and playback history, empty while none is known.
NSDictionary<NSString *, id> *SGDJOwn(void);
void SGDJKeepOwn(NSDictionary<NSString *, id> *changes);   // NSNull takes a key out
NSDictionary *SGDJRequestToResume(double now);

// Private preference storage (VitrineDJ.x).
NSDictionary *SGDJStored(void);
void SGDJStore(NSDictionary *memory, BOOL reconsider);

// The page of it (SGDJLearnedPage.m).
UIViewController *SGDJLearnedPage(void);
