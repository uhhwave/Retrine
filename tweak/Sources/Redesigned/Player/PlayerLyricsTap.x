// Lyrics as a tap action (Shared/Gestures/TapActions.h): the player opens on its lyrics, the way the mini player's own
// lyrics button opens it. A podcast episode opens its transcript, as the player's button does.
#import "Core/SGCore.h"
#import "Player.h"
#import "Shared/Gestures/TapActions.h"
#import "Shared/Navigation/Links.h"

%ctor {
    if (!SGRedesignedUI()) return;
    SGTapSetLyricsOpener(^{
        if (SGRPlayerOpenTranscript()) return;
        SGRPlayerShowLyricsOnOpen();
        if (!SGOpenSpotifyURI([NSURL URLWithString:@"spotify:now-playing"])) SGLog(@"taps: the player could not be opened for its lyrics");
    });
}
