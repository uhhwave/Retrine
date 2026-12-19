// The catalog and still-photo checks do not attach a playing header to a window.
#import "../album/motion-player-double.h"
void SGRObserveVisibility(UIView *view, dispatch_block_t changed) {}
void (^ArtistPosterReply)(UIImage *);
UIImage *ArtistOpeningPoster;
void SGMotionOpeningPoster(NSURL *file, void (^done)(UIImage *)) { done(ArtistOpeningPoster); }
void SGMotionPoster(NSURL *file, void (^done)(UIImage *)) { ArtistPosterReply = done; }
NSString *SGRArtistURI(UIView *page, NSString *identifier) { return identifier; }
