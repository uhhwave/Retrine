#import <AudioToolbox/AudioToolbox.h>
#import <stdbool.h>

typedef struct SGTrimSilence SGTrimSilence;
typedef OSStatus (*SGTrimSource)(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding);

SGTrimSilence *SGTrimSilenceCreate(double rate, UInt32 channels);
void SGTrimSilenceFree(SGTrimSilence *trim);
double SGTrimSilenceRate(const SGTrimSilence *trim);
UInt32 SGTrimSilenceChannels(const SGTrimSilence *trim);
void SGTrimSilenceSetOn(SGTrimSilence *trim, bool on);
void SGTrimSilenceSetPullRatio(SGTrimSilence *trim, double ratio);
void SGTrimSilenceReset(SGTrimSilence *trim);
bool SGTrimSilenceNeeded(const SGTrimSilence *trim);
double SGTrimSilenceHeld(const SGTrimSilence *trim);
double SGTrimSilenceCut(const SGTrimSilence *trim);
unsigned SGTrimSilenceCuts(const SGTrimSilence *trim);
unsigned SGTrimSilenceShortPulls(const SGTrimSilence *trim);

// One admitted render at a time. Turning off drains held samples, resetting discards them.
OSStatus SGTrimSilencePull(SGTrimSilence *trim, UInt32 frames, AudioBufferList *data, UInt32 *sounding,
                           SGTrimSource source, void *context);
