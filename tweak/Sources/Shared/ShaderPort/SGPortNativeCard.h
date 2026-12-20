// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import <UIKit/UIKit.h>
#import "SGPortCardDrawing.h"

// MediaPlayer can ask for the same still for both preview and video. Each invocation
// completes on a worker with the image, or nil if cancelled or unable to draw.
typedef void (^SGPortCardImageRequest)(BOOL (^current)(void), void (^reply)(UIImage *));

@interface SGPortNativeCard : NSObject
@property(nonatomic,readonly) UIImage *cover;
@property(nonatomic,readonly) BOOL coverOnly, dimArtwork;
- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover dimArtwork:(BOOL)dimArtwork
                        title:(NSString *)title artist:(NSString *)artist album:(NSString *)album;
- (SGPortCardImageRequest)requestForIdentifier:(NSString *)identifier cue:(SGPortCardCueText *)cue;
@end
