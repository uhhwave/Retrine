#import <Foundation/Foundation.h>

#define SGMusicURI @"retrine:music-recognition"
#define SGKeyMusicEngine @"spotifyglass.musicRecognition.engine"
#define SGKeyMusicLyrics @"spotifyglass.musicRecognition.lyrics"
#define SGKeyMusicPause @"spotifyglass.musicRecognition.pause"
#define SGKeyMusicHistory @"spotifyglass.musicRecognition.history"

static inline BOOL SGIsMusicURI(NSString *uri) {
    return [uri isEqual:SGMusicURI] || [uri isEqual:@"spotify:" SGMusicURI];
}

@class SGModPage;
SGModPage *SGMusicRecognitionPage(void);
BOOL SGMusicForgetToken(void);
NSString *SGMusicToken(void);
void SGPresentMusicRecognition(BOOL identifyNow);
