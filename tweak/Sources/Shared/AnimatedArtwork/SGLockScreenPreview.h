// The top of the Lock screen page (Shared/Player/PlayerSettings.m): a phone showing the lock screen as the page's
// settings make it, with a made-up song, and under it the local presets (SGLockScreenLook.h). The screen behind the
// clock and the widget is drawn off the main queue through SGLyricsClip.m and kept per look, so scrolling never waits
// on it; a new look crossfades in. It follows every change to the settings as it is stored. Main thread only.
#import <UIKit/UIKit.h>
#import "SGLockScreenLook.h"

// The lock screen's date over its clock, with a shadow for legibility over artwork.
@interface SGLockClockView : UIView
@property (nonatomic, readonly) UILabel *dateLabel, *timeLabel;
// Reads `date` in the current locale; the clock leaves AM and PM out, as the lock screen does.
- (void)showDate:(NSDate *)date;
// Type sized for a screen `width` points wide.
- (void)fitScreenWidth:(CGFloat)width;
@end

// The now playing widget at the foot of the lock screen: the cover (or the full-screen artwork's still), the title
// and the artist or line, the progress bar, and the controls with the star or like and dislike beside them.
@interface SGLockPlatterView : UIView
@property (nonatomic, readonly) UIImageView *thumbnail;
@property (nonatomic, readonly) UILabel *titleLabel, *subtitleLabel;
@property (nonatomic, readonly) UIImageView *leadingButton, *trailingButton;   // hidden when the widget has none
- (void)showState:(SGLockScreenState)state words:(SGLockScreenWords)words cover:(UIImage *)cover artwork:(UIImage *)artwork;
// Laid out for a screen `width` points wide; the height it takes.
- (CGFloat)heightForScreenWidth:(CGFloat)width;
@end

@interface SGLockScreenPreview : UIView
// `likeDislikeFlag`: the Spotify flag of the widget's like and dislike buttons, as the page's row stores it.
- (instancetype)initWithLikeDislikeFlag:(NSString *)likeDislikeFlag;
@property (nonatomic, readonly) SGLockClockView *clock;
@property (nonatomic, readonly) SGLockPlatterView *platter;
// After a preset is stored: the page shows the rows the new settings call for.
@property (nonatomic, copy) void (^presetApplied)(void);
// Reads the settings again, crossfading to what changed.
- (void)reload;
// Stores the preset's settings as the page's rows would, then reloads and runs presetApplied.
- (void)applyPreset:(SGLockScreenPreset)preset;
- (CGSize)sizeThatFits:(CGSize)size;
@end

// The Lock screen page with the preview leading it: it reads the settings again as the page appears, and a preset
// stored from it reloads the rows and shows the ones the new settings call for. `likeDislikeFlag` as above.
@class SGModPage, SGModSection;
SGModPage *SGLockScreenPreviewPage(NSString *title, NSString *intro, NSArray<SGModSection *> *sections, NSString *likeDislikeFlag);
