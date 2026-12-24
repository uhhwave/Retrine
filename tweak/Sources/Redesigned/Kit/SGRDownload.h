#import "Shared/SpotifyControls/SGDownloadState.h"

// YES when `source`, or something under it, is Spotify's add-to button (Components.UI.AddToButton, saving an
// album or a playlist), with whether it is saved. Lottie draws that one too, so the state is read off its
// Encore owner's `currentStatus` (AddToButtonState: notAdded, added); NO when that cannot be read.
BOOL SGRReadAddTo(UIView *source, BOOL *added);

// The glyph, 24pt square, drawn in the middle of a round action row button. A change of state is animated
// (symbol replaced in place, or the old shape shrinking away as the new one grows in), so the moment the
// download starts or ends reads as a moment; progress eases along between the reads.
@interface SGRDownloadGlyph : UIView
@property (nonatomic, readonly) SGRDownloadState state;
@property (nonatomic, readonly) BOOL showsState;   // NO until the first -showState:
// Invoked synchronously on first reveal after inactivity so an owner can reread Spotify before spinning resumes;
// returning NO keeps rotation stopped until the owner later confirms the current state via -showState:.
@property (nonatomic, copy) BOOL (^beforeReveal)(void);
- (void)showState:(SGRDownloadState)state progress:(CGFloat)progress animated:(BOOL)animated;
@end
