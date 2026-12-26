// How the artist header sets the photo: across the top of the page, or as a tall card or a circle in the middle of it
// over a blur of itself. The shape holds the header's own photo views (ArtistHeader.x), so the photo, a picture of the
// listener's own and the animated artwork show in it as they do full bleed, from the one player.
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

// Stored by index under SGRKeyArtistPhotoStyle: append, never reorder.
typedef NS_ENUM(NSInteger, SGRArtistPhotoStyle) {
    SGRArtistPhotoClassic,
    SGRArtistPhotoPortrait,
    SGRArtistPhotoCircle,
    SGRArtistPhotoStyleCount,
};
// The style picked in Mod Settings; Classic for an index this version does not know.
SGRArtistPhotoStyle SGRArtistPhotoStyleNow(void);

// The shape's size on a page this wide and high, in at most `room` points of height. Classic has none.
CGSize SGRArtistPhotoShapeSize(SGRArtistPhotoStyle style, CGFloat width, CGFloat pageHeight, CGFloat room);

// Its width over its height, and its corner radius as a share of its width.
CGFloat SGRArtistPhotoAspect(SGRArtistPhotoStyle style);
CGFloat SGRArtistPhotoRounding(SGRArtistPhotoStyle style);

@interface SGRArtistPhotoShape : UIView
@property (nonatomic) SGRArtistPhotoStyle style;
// Cut to the shape; what is put in it covers the placeholder that shows while an artist has no photo.
@property (nonatomic, readonly) UIView *media;
@property (nonatomic, copy) UIColor *fieldColor;
// The shape `size` with its foot at `foot` (the middle of its lower edge). `whole` is the share of its height there is
// room for under the page's bar: it shrinks toward its foot with it, and is gone before it would be a scrap.
- (void)standAt:(CGPoint)foot size:(CGSize)size whole:(CGFloat)whole;
@end

// `photo` as the soft field of color behind the shape, on the main thread; nil when it cannot be read.
void SGRArtistPhotoBackdrop(UIImage *photo, void (^done)(UIImage *backdrop));
