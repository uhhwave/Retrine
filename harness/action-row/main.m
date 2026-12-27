// The redesign's action row (Kit/SGRHeaderInfo.m, Kit/SGRActionRow.m) on Spotify's play, shuffle and add-to buttons
// mocked under their own class names (../download-mock.h), checked in the simulator against Spotify's own words for
// Play and Pause, read from the SPTStrings.bundle build.sh copies out of a clean Spotify IPA. Each check logs
// "[harness] PASS ..." or exits through HARNESS_FAIL; with HARNESS_SHOTS naming a folder, each state is drawn there.
//
// - the first placement inside a running animation joins none of it (the row cannot slide in from the corner), and the
//   row moves with the header it is in, in the same pass;
// - Play keeps one width as Spotify's button turns from Play to Pause (its isPlaying ivar and its label both change), the
//   words the label carries being the harness's own for each language (fixtureWord), not the lookup's;
// - a row too narrow for the capsule with the usual gap puts a round Play in the capsule's place: swept a point at a
//   time, the capsule shows both words whole down to where its buttons reach the page's sides, round from there on;
// - add-to and shuffle use symbols, white while off and accent while on;
// - the artist page's hold reads playing from the ivar, not the label.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#import "../tabbar/touch.h"
#import "../download-mock.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Artist/ArtistShuffleHold.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

// Spotify's PlayButtonView, its Swift stored property isPlaying an ivar of the same name to the runtime.
@interface _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView : UIView {
@public
    BOOL isPlaying;
}
@end
@implementation _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView @end
typedef _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView MockPlayButton;

// Encore's control inside it, which registers no action.
@interface MockCondensedButton : UIControl @end
@implementation MockCondensedButton @end

// stubs.m: the accent SGRAccent() resolves to, nil for Spotify's green.
extern UIColor *harnessAccent;

static const char *sg_shots;
static NSString *sg_language;

static void shoot(UIWindow *window, NSString *name) {
    if (!sg_shots) return;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithBounds:window.bounds] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
    }];
    NSString *file = [NSString stringWithFormat:@"%@-%@.png", sg_language, name];
    NSString *path = [@(sg_shots) stringByAppendingPathComponent:file];
    if (![UIImagePNGRepresentation(image) writeToFile:path atomically:YES]) HARNESS_FAIL(@"could not write %@", path);
}

static UIImage *glyphImage(NSString *symbol) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightBold];
    return [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithTintColor:UIColor.blackColor
                                                                            renderingMode:UIImageRenderingModeAlwaysOriginal];
}

static MockCondensedButton *sg_condensed;
static UIImageView *sg_playGlyph;

static MockPlayButton *mockPlayButton(UIView *host, NSString *label) {
    MockPlayButton *play = [[MockPlayButton alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    play.accessibilityIdentifier = @"header-play-button";
    [host addSubview:play];
    sg_condensed = [[MockCondensedButton alloc] initWithFrame:play.bounds];
    sg_condensed.accessibilityLabel = label;
    [play addSubview:sg_condensed];
    sg_playGlyph = [[UIImageView alloc] initWithFrame:sg_condensed.bounds];
    sg_playGlyph.contentMode = UIViewContentModeCenter;
    sg_playGlyph.image = glyphImage(@"play.fill");
    [sg_condensed addSubview:sg_playGlyph];
    return play;
}

// As Spotify turns its button: the flag, the label, then the glyph, which is what the capsule hears.
static void setPlaying(MockPlayButton *play, BOOL playing, NSString *label) {
    play->isPlaying = playing;
    sg_condensed.accessibilityLabel = label;
    sg_playGlyph.image = glyphImage(playing ? @"pause.fill" : @"play.fill");
}

static SGRPlayCapsule *capsuleIn(SGRHeaderInfo *info) {
    for (UIView *v in info.subviews) if ([v isKindOfClass:SGRPlayCapsule.class]) return (SGRPlayCapsule *)v;
    return nil;
}

static NSArray<SGRMirrorButton *> *mirrorsIn(SGRHeaderInfo *info) {
    NSMutableArray *found = [NSMutableArray array];
    for (UIView *v in info.subviews) if ([v isKindOfClass:SGRMirrorButton.class]) [found addObject:v];
    return [found sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(a.frame.origin.x) compare:@(b.frame.origin.x)];
    }];
}

// The animations that move or size `layer` or a sublayer (UIKit's "position" and "bounds..." keys); glass runs
// animations of its own on its filters, which place nothing.
static NSUInteger animationsUnder(CALayer *layer, NSMutableArray<NSString *> *seen) {
    NSUInteger count = 0;
    for (NSString *key in layer.animationKeys) {
        if (![key hasPrefix:@"position"] && ![key hasPrefix:@"bounds"]) continue;
        count++;
        if (seen.count < 6) [seen addObject:[NSString stringWithFormat:@"%@ on %@", key, (id)layer.delegate ?: layer]];
    }
    for (CALayer *sub in layer.sublayers) count += animationsUnder(sub, seen);
    return count;
}

// Spotify's words for Play and Pause in each language the harness runs in, as SPTStrings.bundle has them in 9.1.90 and
// 9.2.0 (encore:sEncoreAccessibilityPlay and ...Pause): what the mocked button's label carries, set apart from the lookup
// the capsule sizes itself by.
static NSString *fixtureWord(BOOL pause) {
    NSDictionary<NSString *, NSArray<NSString *> *> *words = @{
        @"en": @[@"Play", @"Pause"], @"ko": @[@"재생하기", @"일시 정지하기"], @"ru": @[@"Слушать", @"Пауза"],
    };
    NSArray<NSString *> *pair = words[sg_language];
    if (!pair) HARNESS_FAIL(@"no Play and Pause words for the language %@", sg_language);
    return pair[pause];
}

@interface ActionRowApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static SGRHeaderInfo *sg_info;
static UIView *sg_header, *sg_shuffleHost, *sg_addHost;
static MockPlayButton *sg_play;
static UIButton *sg_shuffle, *sg_add;

static void feed(void) {
    [sg_info showShuffle:sg_shuffle play:sg_play trailing:sg_add trailingFallback:[UIImage systemImageNamed:@"plus"] playColor:nil];
    [sg_header layoutIfNeeded];
}

static void checkFirstPlacement(UIWindow *window) {
    // A page opening inside an animation: the info made, put in the header and placed, the whole laid out, all in the
    // animation's block.
    CGRect target = sg_header.bounds;
    [UIView animateWithDuration:2 animations:^{
        sg_info = [[SGRHeaderInfo alloc] initWithFrame:CGRectZero];
        [sg_header addSubview:sg_info];
        [sg_info showTitle:@"Album" creator:@"Artist" length:@"2026" about:nil];
        feed();
        sg_info.frame = target;
        [sg_header layoutIfNeeded];
    }];
    NSMutableArray<NSString *> *seen = [NSMutableArray array];
    NSUInteger moving = animationsUnder(sg_info.layer, seen);
    if (moving) HARNESS_FAIL(@"first placement: %lu moves animated on the row and what is in it, wanted none (it slides in from the corner): %@",
                             (unsigned long)moving, [seen componentsJoinedByString:@"; "]);
    SGRPlayCapsule *capsule = capsuleIn(sg_info);
    if (!CGRectEqualToRect(sg_info.frame, target) || capsule.bounds.size.width < 48)
        HARNESS_FAIL(@"first placement: the row at %@ with Play %@, wanted %@", NSStringFromCGRect(sg_info.frame), NSStringFromCGRect(capsule.frame), NSStringFromCGRect(target));
    NSLog(@"[harness] PASS first placement inside an animation: no animation on the row, Play at %@", NSStringFromCGRect(capsule.frame));

    // The header moves while the page opens: the row is in it, so it is where the header puts it in the same pass.
    CGRect before = [capsule convertRect:capsule.bounds toView:sg_header];
    sg_header.frame = CGRectOffset(sg_header.frame, 0, 40);
    CGRect after = [capsule convertRect:capsule.bounds toView:sg_header];
    CGRect inWindow = [capsule convertRect:capsule.bounds toView:nil];
    if (!CGRectEqualToRect(before, after) || CGRectGetMinY(inWindow) != CGRectGetMinY([sg_header convertRect:after toView:nil]))
        HARNESS_FAIL(@"anchor: Play at %@ in the header before the move, %@ after", NSStringFromCGRect(before), NSStringFromCGRect(after));
    sg_header.frame = CGRectOffset(sg_header.frame, 0, -40);
    NSLog(@"[harness] PASS the row moves with its header in the same pass");
}

// The capsule's word, when it shows one: the whole of `word`, not cut short.
static void checkWordShown(SGRPlayCapsule *capsule, NSString *word, NSString *shot) {
    UILabel *title = nil;
    for (UIView *v in capsule.subviews) if ([v isKindOfClass:UILabel.class]) title = (UILabel *)v;
    CGFloat needed = ceil([title sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width);
    if (!title || title.hidden || ![title.text isEqualToString:word] || title.bounds.size.width < needed ||
        CGRectGetMinX(title.frame) < 0 || CGRectGetMaxX(title.frame) > capsule.bounds.size.width)
        HARNESS_FAIL(@"%@: the capsule %@ shows \"%@\" in %@ (hidden %d), wanted all of \"%@\" (%.0fpt) inside it", shot,
                     NSStringFromCGRect(capsule.frame), title.text, NSStringFromCGRect(title.frame), title.hidden, word, needed);
}

static void checkPlayPause(UIWindow *window, NSString *shot) {
    SGRPlayCapsule *capsule = capsuleIn(sg_info);
    NSString *playWord = fixtureWord(NO), *pauseWord = fixtureWord(YES);
    setPlaying(sg_play, NO, playWord);
    feed();
    BOOL playing = YES;
    if (!SGRPlayButtonPlaying(sg_play, &playing) || playing) HARNESS_FAIL(@"play state: paused button read as %d", playing);
    CGRect paused = capsule.frame;
    BOOL round = capsule.round;
    if (!round) checkWordShown(capsule, playWord, shot);
    if (shot) shoot(window, [shot stringByAppendingString:@"-paused"]);
    setPlaying(sg_play, YES, pauseWord);
    // Nothing is laid out by Spotify's turn; the capsule hears the glyph, and the header's next pass is the page's.
    feed();
    if (!round) checkWordShown(capsule, pauseWord, shot);
    if (!SGRPlayButtonPlaying(sg_play, &playing) || !playing) HARNESS_FAIL(@"play state: playing button read as %d", playing);
    if (!CGRectEqualToRect(capsule.frame, paused) || capsule.round != round || ![capsule.accessibilityLabel isEqualToString:pauseWord])
        HARNESS_FAIL(@"%@: Play %@ round %d paused (\"%@\"), %@ round %d playing (\"%@\"): wanted one frame", shot,
                     NSStringFromCGRect(paused), round, playWord, NSStringFromCGRect(capsule.frame), capsule.round, capsule.accessibilityLabel);
    if (shot) shoot(window, [shot stringByAppendingString:@"-playing"]);
    setPlaying(sg_play, NO, playWord);
    feed();
    if (shot) NSLog(@"[harness] PASS %@: Play %@ (round %d) for both \"%@\" and \"%@\"", shot, NSStringFromCGRect(paused), round, playWord, pauseWord);
}

static void checkPlayInk(SGRPlayCapsule *play) {
    UILabel *title = [play valueForKey:@"title"];
    UIImageView *glyph = [play valueForKey:@"glyph"];
    HARNESS_CHECK(play.layer.cornerRadius == play.bounds.size.height / 2 && title.hidden == play.round);
    HARNESS_CHECK(play.isAccessibilityElement && [play.accessibilityLabel isEqual:fixtureWord(NO)]);
    UIColor *bright = [UIColor colorWithWhite:.95 alpha:1];
    [sg_info showShuffle:sg_shuffle play:sg_play trailing:sg_add trailingFallback:nil playColor:bright];
    HARNESS_CHECK([play.contentColor isEqual:bright] && [title.textColor isEqual:glyph.tintColor]);
    CGFloat r, g, b;
    HARNESS_CHECK([title.textColor getRed:&r green:&g blue:&b alpha:NULL]);
    NSInteger rgb = (lround(r*255)<<16) | (lround(g*255)<<8) | lround(b*255);
    HARNESS_CHECK(1.05 / (.05 + SGLuminanceRGB(rgb)) >= (SGRIncreaseContrast() ? 7 : 4.5));
    harnessAccent = UIColor.blackColor;
    sg_condensed.enabled = NO;
    feed();
    HARNESS_CHECK(!play.contentColor && [title.textColor isEqual:glyph.tintColor]);
    HARNESS_CHECK([title.textColor getRed:&r green:&g blue:&b alpha:NULL] && !r && !g && !b);
    HARNESS_CHECK((play.accessibilityTraits & UIAccessibilityTraitNotEnabled) && fabs(glyph.alpha-.4) < .001 && fabs(title.alpha-.4) < .001);
    sg_condensed.enabled = YES;
    harnessAccent = nil;
    feed();
    HARNESS_CHECK(!(play.accessibilityTraits & UIAccessibilityTraitNotEnabled) && glyph.alpha == 1 && title.alpha == 1);
    HARNESS_CHECK([title.textColor isEqual:glyph.tintColor] && [title.textColor getRed:&r green:&g blue:&b alpha:NULL] && g > r);
}

// The page's side and the gap beside Play (SGRHeaderInfo.m's layout rules).
static const CGFloat kPageSide = 20, kRowGap = 16, kRowHeight = 48;

// The row laid out `width` wide; the leading button's distance from the page's side.
static CGFloat layoutAt(UIWindow *window, CGFloat width, NSString *shot) {
    sg_header.frame = CGRectMake((window.bounds.size.width - width) / 2, 120, width, 300);
    sg_info.frame = sg_header.bounds;
    feed();
    SGRPlayCapsule *capsule = capsuleIn(sg_info);
    NSArray<SGRMirrorButton *> *mirrors = mirrorsIn(sg_info);
    CGRect play = capsule.frame;
    // Both shapes: the buttons the usual gap either side of Play, in the middle, and inside the page's sides; round,
    // Play is a circle the row's height.
    if (mirrors.count != 2 || CGRectGetMinX(play) - CGRectGetMaxX(mirrors[0].frame) != kRowGap ||
        CGRectGetMinX(mirrors[1].frame) - CGRectGetMaxX(play) != kRowGap || fabs(CGRectGetMidX(play) - width / 2) > 1 ||
        (capsule.round && !CGSizeEqualToSize(play.size, CGSizeMake(kRowHeight, kRowHeight))) ||
        (!capsule.round && (CGRectGetMinX(mirrors[0].frame) < kPageSide - 1 || CGRectGetMaxX(mirrors[1].frame) > width - kPageSide + 1)))
        HARNESS_FAIL(@"%@ at %.0f: Play %@ round %d, buttons %@ %@", shot ?: @"sweep", width, NSStringFromCGRect(play), capsule.round,
                     NSStringFromCGRect(mirrors.firstObject.frame), NSStringFromCGRect(mirrors.lastObject.frame));
    return CGRectGetMinX(mirrors[0].frame) - kPageSide;
}

static void checkWidth(UIWindow *window, CGFloat width, NSString *shot) {
    layoutAt(window, width, shot);
    SGRPlayCapsule *capsule = capsuleIn(sg_info);
    NSLog(@"[harness] PASS %@ at %.0fpt: Play %@, %@", shot, width, NSStringFromCGRect(capsule.frame), capsule.round ? @"round" : @"capsule");
    checkPlayPause(window, shot);
    checkPlayInk(capsule);
}

// From the window's width down, a point at a time: a capsule with both words whole while one fits between the buttons at
// the page's sides, then round from the first width it would not, and round on down. At the last capsule the buttons are
// at the sides: the capsule went round no sooner than it had to. Each width also turns Play to Pause in place.
static void checkFitBoundary(UIWindow *window) {
    CGFloat lastCapsule = 0, firstRound = 0, slack = 0;
    for (CGFloat width = window.bounds.size.width; width >= 260; width--) {
        CGFloat side = layoutAt(window, width, nil);
        checkPlayPause(window, nil);
        BOOL round = capsuleIn(sg_info).round;
        if (round && !firstRound) firstRound = width;
        if (!round && firstRound) HARNESS_FAIL(@"fit: a capsule again at %.0f, below the round Play from %.0f", width, firstRound);
        if (!round) {
            lastCapsule = width;
            slack = side;
        }
    }
    if (!firstRound || !lastCapsule || slack > 1)
        HARNESS_FAIL(@"fit: last capsule at %.0f with its buttons %.1fpt in from the sides, round from %.0f", lastCapsule, slack, firstRound);
    NSLog(@"[harness] PASS fit: \"%@\" and \"%@\" whole in a capsule down to %.0fpt (buttons %.1fpt in from the sides), round from %.0fpt",
          fixtureWord(NO), fixtureWord(YES), lastCapsule, slack, firstRound);
}

static void checkSymbol(SGRMirrorButton *button, UIColor *color) {
    UIImageView *glyph = nil;
    for (UIView *v in button.subviews) if ([v isKindOfClass:UIImageView.class] && !v.hidden) glyph = (UIImageView *)v;
    HARNESS_CHECK(glyph.image.isSymbolImage && [glyph.tintColor isEqual:color]);
}

static void checkSaved(UIWindow *window) {
    SGRMirrorButton *add = mirrorsIn(sg_info).lastObject;
    SGRMirrorButton *shuffle = mirrorsIn(sg_info).firstObject;
    harnessAccent = nil;
    setShuffle(YES);
    setAddTo(1);
    feed();
    checkSymbol(shuffle, SGRAccent());
    checkSymbol(add, SGRAccent());
    shoot(window, @"saved");
    setShuffle(NO);
    harnessAccent = [UIColor colorWithRed:0xE9 / 255.0 green:0x1E / 255.0 blue:0x63 / 255.0 alpha:1];
    feed();
    checkSymbol(shuffle, UIColor.whiteColor);
    checkSymbol(add, harnessAccent);
    shoot(window, @"saved-accent");
    harnessAccent = nil;
    setAddTo(0);
    feed();
    checkSymbol(add, UIColor.whiteColor);
}

// The artist page's hold reads whether Spotify is playing: from the button's own state, whatever its label says.
static void checkHold(UIWindow *window) {
    SGRPlayCapsule *capsule = capsuleIn(sg_info);
    SGRArtistHold *hold = [SGRArtistHold new];
    [capsule addGestureRecognizer:hold];
    hold.header = sg_header;
    hold.play = sg_play;
    hold.shuffle = sg_shuffle;
    hold.artist = @"Artist";
    sg_shuffle.accessibilityValue = [SGRSpotifyControlWords()[@"ShuffleButtonOff"] anyObject];
    sg_play->isPlaying = YES;
    // A label in no language Spotify's strings carry, as one the app shows in a language it was not read in.
    sg_condensed.accessibilityLabel = @"—";
    sg_play.accessibilityLabel = @"—";
    BOOL on = YES, playing = NO;
    if (![hold readShuffleOn:&on playing:&playing] || on || !playing)
        HARNESS_FAIL(@"hold: read shuffle on %d playing %d, wanted off and playing from the button's state", on, playing);
    sg_play->isPlaying = NO;
    if (![hold readShuffleOn:&on playing:&playing] || playing) HARNESS_FAIL(@"hold: paused button read as playing");
    // Another view than Spotify's play button has no such state.
    UIView *other = [UIView new];
    BOOL unknown = NO;
    if (SGRPlayButtonPlaying(other, &unknown)) HARNESS_FAIL(@"play state: a plain view was read as a play button");
    [capsule removeGestureRecognizer:hold];
    sg_play.accessibilityLabel = nil;
    NSLog(@"[harness] PASS the artist hold reads playing from isPlaying, not the label");
}

static void checkArtistFollow(UIWindow *window) {
    window.traitOverrides.displayScale = 3;
    SGRHeaderInfo *info = [[SGRHeaderInfo alloc] initWithFrame:sg_header.bounds];
    [sg_header addSubview:info];
    __block BOOL following = NO;
    info.trailingState = ^BOOL(BOOL *on) { *on = following; return YES; };
    info.trailingOffSymbol = @"star";
    info.trailingOnSymbol = @"star.fill";
    info.artistControls = YES;
    UIControl *source = [UIControl new];
    [sg_shuffleHost addSubview:source];
    source.accessibilityLabel = @"Follow";
    [source addAction:[UIAction actionWithHandler:^(UIAction *action) {
        following = !following;
        [info trailingStateChanged];
    }] forControlEvents:UIControlEventTouchUpInside];
    [info showShuffle:sg_shuffle play:sg_play trailing:source trailingFallback:nil playColor:nil];
    [info layoutIfNeeded];
    SGRMirrorButton *follow = mirrorsIn(info).lastObject;
    CGPoint point = [follow convertPoint:CGPointMake(CGRectGetMidX(follow.bounds), CGRectGetMidY(follow.bounds)) toView:window];
    for (NSNumber *expected in @[@YES, @NO]) {
        UITouch *touch = SGHarnessTouchDown(window, point);
        SGHarnessTouchUp(touch, point);
        HARNESS_CHECK(following == expected.boolValue);
        checkSymbol(follow, following ? SGRAccent() : SGRSecondary());
        source.accessibilityLabel = following ? @"Following" : @"Follow";
        HARNESS_CHECK([follow.accessibilityLabel isEqual:source.accessibilityLabel]);
        HARNESS_CHECK(!!(follow.accessibilityTraits & UIAccessibilityTraitSelected) == following);
    }
    following = YES;
    [info trailingStateChanged];
    source.accessibilityLabel = @"Following";
    HARNESS_CHECK([follow.accessibilityLabel isEqual:@"Following"] && (follow.accessibilityTraits & UIAccessibilityTraitSelected));
    NSLog(@"[harness] PASS artist Follow taps and late title after an external change");
}

static void checkPinnedTitle(BOOL rtl) {
    static char moreKey, downloadKey;
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 428, 900)];
    page.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 428, 80)];
    [page addSubview:bar];
    CGRect native = CGRectMake(56, 0, 316, 44);
    UIView *title = [[UIView alloc] initWithFrame:native];
    [bar addSubview:title];
    UILabel *text = [[UILabel alloc] initWithFrame:title.bounds];
    text.textAlignment = NSTextAlignmentCenter;
    text.lineBreakMode = NSLineBreakByClipping;
    text.font = [UIFont boldSystemFontOfSize:22];
    text.text = @"Heaven Adores You Soundtrack";
    [title addSubview:text];
    UIButton *source = [UIButton new];
    SGRMirrorButton *more = SGRPinnedMore(page, &moreKey, source);
    SGRMirrorButton *download = SGRPinnedDownload(page, &downloadKey, source);
    SGRLayoutPinnedTitle(page, title, text);
    CGRect pair = SGFrameIn(text, page);
    HARNESS_CHECK(CGRectGetWidth(pair) > 0 && CGRectContainsRect(native, pair));
    HARNESS_CHECK(rtl ? CGRectGetMinX(pair) > CGRectGetMaxX(download.frame) : CGRectGetMaxX(pair) < CGRectGetMinX(download.frame));
    HARNESS_CHECK(text.lineBreakMode == NSLineBreakByTruncatingTail && text.intrinsicContentSize.width > pair.size.width);
    SGRPinnedDownload(page, &downloadKey, nil);
    SGRLayoutPinnedTitle(page, title, text);
    CGRect single = SGFrameIn(text, page);
    HARNESS_CHECK(single.size.width > pair.size.width);
    HARNESS_CHECK(rtl ? CGRectGetMinX(single) > CGRectGetMaxX(more.frame) : CGRectGetMaxX(single) < CGRectGetMinX(more.frame));
    text.text = @"Home";
    SGRLayoutPinnedTitle(page, title, text);
    HARNESS_CHECK(CGRectGetMidX(SGFrameIn(text, page)) == CGRectGetMidX(native));
    SGRPinnedMore(page, &moreKey, nil);
    SGRLayoutPinnedTitle(page, title, text);
    HARNESS_CHECK(CGRectEqualToRect(SGFrameIn(text, page), native));
}

static void checkNavigationTitle(UIViewController *host, BOOL rtl) {
    UIViewController *album = [UIViewController new];
    album.navigationItem.title = @"Heaven Adores You Soundtrack (Original Motion Picture Soundtrack)";
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:album];
    [host addChildViewController:navigation];
    navigation.view.frame = CGRectMake(0, 0, 390, host.view.bounds.size.height);
    album.view.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    [host.view addSubview:navigation.view];
    [navigation didMoveToParentViewController:host];
    [navigation.view layoutIfNeeded];
    UINavigationBar *bar = navigation.navigationBar;
    UILabel *label = (id)SGFirstView(bar, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:album.navigationItem.title];
    });
    HARNESS_CHECK(label.window && !CGRectIsEmpty(label.bounds));
    CGRect original = SGFrameIn(label, album.view);
    static char moreKey, downloadKey;
    UIButton *source = [UIButton new];
    SGRMirrorButton *more = SGRPinnedMore(album.view, &moreKey, source);
    SGRMirrorButton *download = SGRPinnedDownload(album.view, &downloadKey, source);
    HARNESS_CHECK(CGRectIntersectsRect(original, download.frame));
    [bar layoutIfNeeded];
    CGRect pair = SGFrameIn(label, album.view);
    HARNESS_CHECK(!CGRectIsEmpty(pair) && label.lineBreakMode == NSLineBreakByTruncatingTail);
    HARNESS_CHECK(rtl ? CGRectGetMinX(pair) > CGRectGetMaxX(download.frame) : CGRectGetMaxX(pair) < CGRectGetMinX(download.frame));
    [label.superview setNeedsLayout];
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(pair, SGFrameIn(label, album.view)));
    SGRPinnedDownload(album.view, &downloadKey, nil);
    [bar layoutIfNeeded];
    CGRect single = SGFrameIn(label, album.view);
    HARNESS_CHECK(single.size.width > pair.size.width);
    HARNESS_CHECK(rtl ? CGRectGetMinX(single) > CGRectGetMaxX(more.frame) : CGRectGetMaxX(single) < CGRectGetMinX(more.frame));
    SGRPinnedMore(album.view, &moreKey, nil);
    [bar layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(original, SGFrameIn(label, album.view)));
    [navigation willMoveToParentViewController:nil];
    [navigation.view removeFromSuperview];
    [navigation removeFromParentViewController];
}

@implementation ActionRowApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.backgroundColor = UIColor.blackColor;
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    sg_shots = getenv("HARNESS_SHOTS");
    if (sg_shots && !*sg_shots) sg_shots = NULL;
    sg_language = NSBundle.mainBundle.preferredLocalizations.firstObject;
    __block id key = [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification
        object:self.window queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:key];
        [self run];
    }];
    return YES;
}

- (void)run {
    UIWindow *window = self.window;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"pinnedGlassCheck"]) {
        UIView *page = window.rootViewController.view;
        UIButton *source = [UIButton new];
        SGRMirrorButton *more = SGRPinnedMore(page, @selector(run), source);
        [more layoutIfNeeded];
        CGPoint point = [more convertPoint:CGPointMake(CGRectGetMidX(more.bounds), CGRectGetMidY(more.bounds)) toView:window];
        HARNESS_CHECK([window hitTest:point withEvent:nil] == more);
        UITouch *finger = SGHarnessTouchDown(window, point);
        HARNESS_CHECK(!CATransform3DIsIdentity(more.layer.sublayerTransform));
        SGHarnessTouchUp(finger, point);
        UIView *circle = more.subviews.firstObject;
        circle.hidden = YES;
        finger = SGHarnessTouchDown(window, point);
        HARNESS_CHECK(CATransform3DIsIdentity(more.layer.sublayerTransform));
        SGHarnessTouchUp(finger, point);
        circle.hidden = NO;
        SGRPinnedDownload(page, @selector(download), source);
        [more layoutIfNeeded];
        UIImageView *glyph = nil;
        for (UIView *view in more.subviews)
            if ([view isKindOfClass:UIImageView.class] && !view.hidden) glyph = (UIImageView *)view;
        CGFloat restingWidth = CGRectGetWidth(glyph.frame);
        HARNESS_CHECK(glyph.image && restingWidth > 0);
        finger = SGHarnessTouchDown(window, point);
        HARNESS_CHECK(CGAffineTransformIsIdentity(more.transform) && CATransform3DIsIdentity(more.layer.sublayerTransform));
        HARNESS_CHECK(CGRectGetWidth(glyph.frame) < restingWidth);
        SGHarnessTouchUp(finger, point);
        HARNESS_CHECK(CGRectGetWidth(glyph.frame) == restingWidth);
        puts("PASS pinned-glass");
        exit(0);
    }
    checkPinnedTitle(NO);
    checkPinnedTitle(YES);
    checkNavigationTitle(window.rootViewController, NO);
    checkNavigationTitle(window.rootViewController, YES);
    if (!SGRSpotifyControlWords()[@"AccessibilityPause"].count) HARNESS_FAIL(@"Spotify's words: none read from SPTStrings.bundle");
    NSLog(@"[harness] language %@: Play %@, Pause %@", sg_language, SGRSpotifyControlWords()[@"AccessibilityPlay"], SGRSpotifyControlWords()[@"AccessibilityPause"]);
    sg_header = [[UIView alloc] initWithFrame:CGRectMake(0, 120, window.bounds.size.width, 300)];
    sg_header.backgroundColor = UIColor.blackColor;
    [window addSubview:sg_header];
    // Spotify's own buttons, in the header and concealed, as the pages leave them.
    UIView *sources = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 200, 48)];
    sources.hidden = YES;
    [sg_header addSubview:sources];
    sg_play = mockPlayButton(sources, fixtureWord(NO));
    sg_shuffleHost = [[UIView alloc] initWithFrame:CGRectMake(60, 0, 48, 48)];
    [sources addSubview:sg_shuffleHost];
    sg_shuffle = [[UIButton alloc] initWithFrame:sg_shuffleHost.bounds];
    sg_shuffle.accessibilityIdentifier = @"Components.UI.ShuffleButton";
    [sg_shuffleHost addSubview:sg_shuffle];
    mockShuffleGlyph(sg_shuffle);
    sg_addHost = [[UIView alloc] initWithFrame:CGRectMake(120, 0, 48, 48)];
    [sources addSubview:sg_addHost];
    sg_add = mockAddToButton(sg_addHost);

    checkFirstPlacement(window);
    // The settled pass after the animation, then the states, each drawn.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        shoot(window, @"first-placement");
        checkWidth(window, window.bounds.size.width, @"wide");
        // 316pt leaves Play 148pt: Korean's longer Pause does not fit, English's and Russian's do. 300pt fits none.
        checkWidth(window, 316, @"narrow");
        checkWidth(window, 300, @"narrower");
        checkWidth(window, window.bounds.size.width, @"wide-again");
        checkFitBoundary(window);
        checkWidth(window, window.bounds.size.width, @"wide-last");
        checkSaved(window);
        checkHold(window);
        checkArtistFollow(window);
        printf("[harness] action-row %s: all checks passed\n", sg_language.UTF8String);
        fflush(stdout);
        exit(0);
    });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(ActionRowApp.class));
    }
}
