// Radio Now Playing's geometry (RadioNowPlaying.m), apart from UIKit so harness/radio-layout checks it on the host.
// Taller than wide, the station stacks up from the bottom as the Music app's live radio does -- footer, volume row,
// transport, the station's region and genre under the split LIVE rail, track and title -- and the cover is centered
// in what is left above. Wider than tall, the cover takes the leading column and the same stack fills the column
// beside it over the cover's height.
#import <CoreGraphics/CoreGraphics.h>
#import <objc/objc.h>

typedef struct {
    CGRect bounds, safe;                // the screen's bounds and its safe area, in its own coordinates
    CGFloat grid, hit, margin;          // SGRGrid, SGRGlassCircleSize, SGRPlayerSideMargin
    CGFloat bar, volumeToRow;           // SGRPlayerBarHeight, SGRPlayerVolumeToRow
    CGFloat volume;                     // the volume row's height, 0 without one
    CGFloat title, track, live, region; // the labels' line heights
    CGFloat liveWidth, regionWidth;     // the LIVE label's and the region's text widths
} SGRRadioLayoutInput;

typedef struct {
    BOOL wide, volume;                  // two columns; the volume row has room
    CGRect close, cover, title, track, live, railLeading, railTrailing, region;
    CGRect previous, toggle, next, volumeRow, stop, route;
} SGRRadioLayout;

SGRRadioLayout SGRRadioLayoutMake(SGRRadioLayoutInput input);

// How the cover is drawn in its slot, as the Redesigned player draws its own (PlayerArtwork.x): scaled to the cover size
// chosen on the Player page (`sizePercent`), shrunk further while `paused` (paused with Shrink cover when paused on), or
// dimmed in place of that shrink under Reduce Motion.
typedef struct { CGFloat scale, alpha; } SGRRadioCoverLook;
SGRRadioCoverLook SGRRadioCoverLookFor(CGFloat sizePercent, BOOL paused, BOOL reduceMotion);
