// What photo-hero-check does not compile: the rest of the artist header's pass (the Kit's header info and lookups,
// Follow, Info, Share, the logo), which the harness never runs, and the hooks the field leans on elsewhere.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "motion-view-stubs.h"
#import "../shared/no-artist-profile.h"
#import "../shared/no-music-spectrum.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
void SGRObserveVisibilityForKey(UIView *view, const void *key, dispatch_block_t changed) {}
#if __has_include("ArtistLogoBinding.h")
#import "ArtistLogoBinding.h"
@implementation SGRArtistLogoBinding
+ (void)preloadChoices:(dispatch_block_t)completion { if (completion) completion(); }
- (instancetype)initWithInfo:(SGRHeaderInfo *)info current:(BOOL (^)(NSString *, NSString *))current
                      choose:(SGRLogoChoose)choose { return [super init]; }
- (BOOL)ownsInfo:(SGRHeaderInfo *)info { return NO; }
- (void)detach {}
- (void)retire {}
- (void)bindURI:(NSString *)uri name:(NSString *)name {}
@end
void SGRChooseArtistLogo(UIView *anchor, SGArtistLogoEdit *edit, NSString *name, UIColor *field, BOOL (^current)(void)) {}
#endif
BOOL SGOpenSpotifyURI(NSURL *uri) { return NO; }
void SGRPinnedShare(UIView *page, NSString *label, void (^action)(UIView *anchor)) {}
// The top bar's Share, never tapped here.
UIViewController *SGTopController(void) { return nil; }
void SGPresentDark(UIViewController *controller) {}

const CGFloat SGRHeaderInfoBottom = 14;
const CGFloat SGRHeaderColumn = 672;
CGFloat SGRHeaderTextWidth(CGFloat width) { HARNESS_FAIL(@"Unexpected liked songs pill measurement in photo fixture"); }
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    HARNESS_FAIL(@"Unexpected liked songs pill font in photo fixture");
}
UIView *SGRGlassCapsuleInside(UIView *control, const void *key, CGSize size, BOOL prominent) {
    HARNESS_FAIL(@"Unexpected liked songs pill glass in photo fixture");
}
Class SGRPrivateSwiftClass(NSString *module, NSString *suffix) { return Nil; }
const CGFloat SGRHeaderInfoTitleRise = 56;
@implementation SGRHeaderInfo {
    UIView *_playHit;
    UIView *_titleMark;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _playHit = [UIView new];
    _playHit.accessibilityIdentifier = @"stub-play-hit";
    [self addSubview:_playHit];
    _titleMark = [UIView new];
    _titleMark.accessibilityIdentifier = @"stub-title-mark";
    _titleMark.backgroundColor = UIColor.whiteColor;
    [self addSubview:_titleMark];
    return self;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat contentH = [self contentHeightForWidth:width];
    CGFloat titleTop = round(height - SGRHeaderInfoBottom - contentH);
    CGFloat titleH = contentH >= 145 ? 64 : 41;
    _titleMark.frame = CGRectMake(round((width - 200) / 2), MAX(0, titleTop), 200, titleH);
    CGFloat playH = 48;
    _playHit.frame = CGRectMake(round((width - 148) / 2), MAX(0, height - SGRHeaderInfoBottom - playH), 148, playH);
}
- (BOOL)showTitle:(NSString *)title creator:(NSString *)creator length:(NSString *)length about:(NSString *)about { return NO; }
- (void)showShuffle:(UIView *)shuffle play:(UIView *)play trailing:(UIView *)trailing
   trailingFallback:(UIImage *)trailingFallback playColor:(UIColor *)playColor {}
- (void)showLeadingSymbol:(NSString *)symbol label:(NSString *)label action:(dispatch_block_t)action {}
- (CGFloat)contentHeightForWidth:(CGFloat)width {
    return self.tag > 0 ? (CGFloat)self.tag : 132;
}
- (void)clipUnderTopBarFollowing:(UIScrollView *)scroll onPage:(UIView *)page hero:(UIView *)hero {}
@end

// Play's hold to shuffle (ArtistShuffleHold.h): never pressed here.
#import "Redesigned/Kit/SGRActionRow.h"
#import "Shared/Haptics/Haptics.h"
@implementation SGRPlayCapsule
@end
void SGPlayFeedback(SGFeedback feedback) {}
UIView *SGFirstView(UIView *source, BOOL (^match)(UIView *)) {
    if (match(source)) return source;
    for (UIView *child in source.subviews) {
        UIView *found = SGFirstView(child, match);
        if (found) return found;
    }
    return nil;
}
BOOL SGRPlayButtonPlaying(UIView *button, BOOL *playing) { return NO; }
NSDictionary<NSString *, NSSet<NSString *> *> *SGRSpotifyControlWords(void) { return @{}; }

// Core/SGLocalize.m: English.
NSString *SGL(NSString *key, NSString *english) { return english; }

// Redesigned/Kit/SGRRepaint.x and SGRAccent.x.
__weak UIView *sgr_artistRoot = nil;
UIColor *SGRAccentColor(void) { return nil; }
BOOL SGIsBaseSurface(CGColorRef color) { return NO; }

// Redesigned/Kit/SGRBridges.x: the field asks whether the player is opening or closing.
BOOL SGRPlayerIsTransitioning(void) { return NO; }
CFTimeInterval SGPlayerRenderHoldEnds(void) { return 0; }
void SGRObservePlayerTransition(id owner, void (^changed)(id owner)) {}
// Redesigned/Kit/SGRRestyle.m: the field tells the player's ink a new cover is crossfading in.
void SGRBackdropInkFollow(CFTimeInterval duration) {}

// Core/SGUIMode.m: the redesign is on, every hook installs.
BOOL SGRedesignedUI(void) { return YES; }

// Shared/AnimatedArtwork: Apple Music on, as it is by default; no logo.
BOOL SGMotionAppleMusicOn(void) { return YES; }
CGFloat SGMotionPixels(void) { return 720; }
void SGMotionArtistLogo(NSString *name, CGFloat pixels, void (^done)(UIImage *logo)) {}

// Redesigned/Kit/SGRRestyle.m and SGRActionRow.m: the lookups, as the header check has them.
BOOL SGClassNamed(Class cls, NSString *marker) { return [NSStringFromClass(cls) containsString:marker]; }
void SGForEachView(UIView *view, void (^visit)(UIView *)) {
    if (!view) return;
    visit(view);
    for (UIView *child in view.subviews) SGForEachView(child, visit);
}
UIView *SGRFindByIdentifier(UIView *view, NSString *identifier, const void *key) {
    BOOL match = [identifier hasSuffix:@"*"] ? [view.accessibilityIdentifier hasPrefix:[identifier substringToIndex:identifier.length - 1]]
                                             : [view.accessibilityIdentifier isEqual:identifier];
    if (match) return view;
    for (UIView *child in view.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, NULL);
        if (found) return found;
    }
    return nil;
}
NSString *SGRFirstLabelText(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    for (UIView *child in view.subviews) {
        NSString *text = SGRFirstLabelText(child);
        if (text.length) return text;
    }
    return nil;
}
UIImageView *SGRHeaderArtworkIn(UIView *root) {
    if ([root isKindOfClass:UIImageView.class]) return (UIImageView *)root;
    for (UIView *child in root.subviews) {
        UIImageView *found = SGRHeaderArtworkIn(child);
        if (found) return found;
    }
    return nil;
}
BOOL SGRObserveLayout(UIView *view, void (^laidOut)(UIView *view)) { return NO; }
void SGRBlankView(UIView *view) {}
SGRMirrorButton *SGRPinnedMore(UIView *page, const void *key, UIView *more) { return nil; }
void SGRLayoutCompactTitle(UIView *page, SGRHeaderInfo *info, NSString *name, UIView *bar) {}
// Album/AlbumField.x: the page is in no navigation controller here.
void SGRClearPageNavigationBar(UIView *view) {}

// Shared/ArtistProfile/SGArtistFollow.x and ArtistSections.x.
#if __has_include("Shared/ArtistProfile/SGArtistFollow.h")
BOOL SGArtistFollowing(UIView *page, NSString *identity, BOOL *following, void (^changed)(void)) { return NO; }
#else
// BASELINE builds without the shared collection watch.
NSString *SGRArtistURI(UIView *page, NSString *identifier) { return identifier; }
BOOL SGRArtistFollowing(UIView *page, NSString *moreIdentifier, BOOL *following, void (^changed)(void)) { return NO; }
#endif
BOOL SGRArtistListenersInAbout(void) { return NO; }
