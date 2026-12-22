#import <AudioToolbox/AudioToolbox.h>

static inline BOOL SGLosslessSupportsFormat(AudioStreamBasicDescription source) {
    return source.mChannelsPerFrame == 2 &&
           (source.mFormatID == kAudioFormatFLAC || source.mFormatID == kAudioFormatAppleLossless);
}
