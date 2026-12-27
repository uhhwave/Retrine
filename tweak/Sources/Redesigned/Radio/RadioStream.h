#import "RadioPlayer.h"

@interface SGRRadioStream : NSObject
- (void)start:(NSURL *)url station:(SGRStation *)station;
- (void)pause;
- (void)closeRestoringAudioCategory:(BOOL)restore;
@end

@interface SGRRadioPlayer (StreamEvents)
- (void)stream:(SGRRadioStream *)stream changed:(SGRRadioState)state;
- (void)stream:(SGRRadioStream *)stream metadata:(NSString *)track;
- (void)stream:(SGRRadioStream *)stream request:(SGRRadioState)state;
@end
