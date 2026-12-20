#import <Foundation/Foundation.h>

@class SPTPlayerState;

// Main-thread consumers also check the latest intent before accepting an in-flight report.
uint64_t SGTransitionLatestCommand(void);
BOOL SGTransitionCommandConfirmed(uint64_t serial, SPTPlayerState *state, double before);
void SGTransitionObserveActivityClock(SPTPlayerState *state);
void SGTransitionWatchCommands(dispatch_block_t handler);

// Artwork consumes its own restart authorization independently of the activity indicator.
void SGTransitionWatchArtworkCommands(void (*handler)(uint64_t epoch, uint64_t serial));
uint64_t SGTransitionUpdateCommandClock(SPTPlayerState *state, BOOL changedOccurrence, BOOL report,
                                        double rate, double position, BOOL *distinct);
void SGTransitionSetRestartBoundary(double position);
BOOL SGTransitionConsumeRestart(uint64_t epoch, uint64_t serial, double outStart);
