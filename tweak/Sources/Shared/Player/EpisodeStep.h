#import <Foundation/Foundation.h>
@class SPTPlayerState;

#define SGKeyEpisodeStep @"spotifyglass.episodeStep"
#define SGKeyEpisodePause @"spotifyglass.episodePause"

double SGEpisodeStep(double pause);
void SGEpisodeTimerSet(SPTPlayerState *state);
void SGEpisodeTimerEnded(void);
void SGEpisodeSeeked(void);
void SGEpisodeTimerKept(NSDictionary *place);
void SGOfferTimerPlace(NSDictionary *place);
