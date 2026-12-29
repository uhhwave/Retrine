#import "../harness-wait.h"
#import "title-notification-stubs.h"
#import "Redesigned/Theme/SkinStyles.h"
#import "Redesigned/Theme/SkinTextures.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Shared/Player/PlayerVoice.h"
#import <objc/runtime.h>

static UIUserInterfaceIdiom skinIdiom = UIUserInterfaceIdiomPhone;
BOOL SGRPlayerStylesFitDevice(void) { return skinIdiom == UIUserInterfaceIdiomPhone; }
@interface SkinDevice : NSObject
@end
@implementation SkinDevice
+ (UITraitCollection *)currentDevice { return [UITraitCollection traitCollectionWithUserInterfaceIdiom:skinIdiom]; }
@end

#define UIDevice SkinDevice
#include "skin-placement.inc"
#undef UIDevice

extern __weak UIWindow *queueWindow;
extern BOOL SGTitleHarnessVideo;
extern double landscapeSeek;
extern UIImage *SGTitleHarnessArtwork;
extern NSString *SGTitleHarnessArtworkOwner;

@interface SGRSkinProgress (Harness)
- (void)holding:(UILongPressGestureRecognizer *)hold;
@end
@interface SkinHold : UILongPressGestureRecognizer
@property(nonatomic) UIGestureRecognizerState phase;
@end
@implementation SkinHold
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(view.bounds.size.width * 0.75, CGRectGetMidY(view.bounds)); }
@end

static UIImage *picture(UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 2;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32) format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        UIRectFill(CGRectMake(0, 0, 32, 32));
    }];
}

static void publish(UIImage *image) {
    if (image) SGTitleHarnessArtwork = image;
    SGTitleHarnessArtworkOwner = image ? SGURIString(SGPlayerState().track.URI) : nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
}

static void checkSkinQueues(UIView *host) {
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [host addSubview:list];
    SGTitleHarnessLyricsClosed = YES;
    UIControl *native = [UIControl new];
    native.accessibilityIdentifier = @"QueueButtonNowPlaying";
    [native addAction:[UIAction actionWithHandler:^(UIAction *action) {
        ((UIControl *)action.sender).selected = YES;
    }] forControlEvents:UIControlEventPrimaryActionTriggered];
    SGRGlyphButton *footer = [SGRGlyphButton buttonWithSymbol:@"list.bullet" pointSize:20 title:@"Queue"];
    footer.accessibilityIdentifier = @"retrine.player.queue";
    __block BOOL opened;
    footer.onTap = ^{ opened = YES; };
    for (Class style in @[SGRSkinPrint.class, SGRSkinRecord.class, SGRSkinHandheld.class, SGRSkinWater.class,
                          SGRSkinAmp.class, SGRSkinMedia9.class, SGRSkinMedia11.class]) {
        sg_style++;
        place(list);
        SGRSkinView *skin = (id)list.subviews.lastObject;
        HARNESS_CHECK([skin isKindOfClass:style] && skin.showing && !skin.hidden && skin.alpha == 1);
        [skin layoutIfNeeded];
        HARNESS_CHECK(CGSizeEqualToSize(skin.bounds.size, list.bounds.size) && !CGRectIsEmpty(skin.title.frame));
        HARNESS_CHECK(!CGRectIsEmpty(skin.queue.frame) && CGRectContainsRect(skin.bounds, skin.queue.frame) &&
                      [skin hitTest:skin.queue.center withEvent:nil] == skin.queue);
        NSMutableArray<UIControl *> *queues = [NSMutableArray arrayWithObject:skin.queue];
        if ([skin isKindOfClass:SGRSkinMedia9.class]) {
            [queues addObject:[skin valueForKey:@"_list"]];
            [queues addObject:[skin valueForKey:@"_tabQueue"]];
        }
        for (UIControl *trigger in queues) {
            queueWindow = nil;
            [trigger sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(queueWindow == host.window);
            queueWindow = nil;
            [list addSubview:footer];
            opened = NO;
            [trigger sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(opened && !queueWindow);
            [list addSubview:native];
            opened = native.selected = NO;
            [trigger sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(native.selected && !opened && !queueWindow);
            [native removeFromSuperview];
            [footer removeFromSuperview];
        }
    }
    SPTPlayerState *state = SGPlayerState();
    [state setValue:SGDJContextURI forKey:@"contextURI"];
    SGRPlayerSkinUpdate();
    HARNESS_CHECK(!SGRPlayerSkinShowing());
    [state setValue:@"spotify:playlist:other" forKey:@"contextURI"];
    [state.track setValue:@{@"segment": @"intro"} forKey:@"metadata"];
    HARNESS_CHECK(!wanted(list));
    [state setValue:@"spotify:internal:vitrine-dj:session" forKey:@"contextURI"];
    HARNESS_CHECK(!wanted(list));
    SGTitleHarnessState(@"spotify:episode:test", @"Episode", @"Host", YES);
    HARNESS_CHECK(!wanted(list));
    SGTitleHarnessState(@"spotify:local:artist:album:song:180", @"Local", @"Artist", YES);
    SGRPlayerSkinUpdate();
    HARNESS_CHECK(SGRPlayerSkinShowing());
    SGTitleHarnessLyricsClosed = NO;
    HARNESS_CHECK(!wanted(list));
    SGTitleHarnessLyricsClosed = YES;
    SGTitleHarnessVideo = YES;
    HARNESS_CHECK(!wanted(list));
    SGTitleHarnessVideo = NO;
    skinIdiom = UIUserInterfaceIdiomPad;
    HARNESS_CHECK(!wanted(list));
    skinIdiom = UIUserInterfaceIdiomPhone;
    list.bounds = CGRectMake(0, 0, 390, 320);
    HARNESS_CHECK(!wanted(list));
    sg_style = SGRPlayerStyleStandard;
    place(list);
    [list removeFromSuperview];
    SGTitleHarnessLyricsClosed = NO;
    puts("PASS four player styles without native queue, footer and native actions, and eligibility");
}

void checkSkins(UIWindowScene *scene) {
    static UIWindow *window;
    if (window) return;
    window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    window.rootViewController = [UIViewController new];
    [window makeKeyAndVisible];
    UIView *host = window.rootViewController.view;
    SGTitleHarnessState(@"spotify:track:free", @"Free", @"Artist", YES);
    checkSkinQueues(host);
    UIPanGestureRecognizer *pan = [UIPanGestureRecognizer new];
    [host addGestureRecognizer:pan];
    SGTitleHarnessState(@"spotify:track:covered", @"First", @"Artist", YES);
    publish(picture(UIColor.redColor));
    NSArray<SGRSkinView *> *skins = @[[SGRSkinPrint new], [SGRSkinRecord new], [SGRSkinHandheld new], [SGRSkinWater new]];
    for (SGRSkinView *skin in skins) {
        skin.traitOverrides.displayScale = 2;
        skin.frame = CGRectMake(0, 0, 390, 844);
        [host addSubview:skin];
        skin.showing = YES;
        [skin layoutIfNeeded];
        HARNESS_CHECK(skin.cover.CGImage && skin.traitCollection.displayScale == 2);
    }
    SGRSkinView *water = skins.lastObject;
    Method system = class_getClassMethod(UIFont.class, @selector(systemFontOfSize:weight:));
    IMP custom = imp_implementationWithBlock(^UIFont *(Class cls, CGFloat size, UIFontWeight weight) {
        return [UIFont fontWithName:@"Georgia-Bold" size:size];
    });
    IMP original = method_setImplementation(system, custom);
    @try {
        [water setNeedsLayout];
        [water layoutIfNeeded];
    } @finally {
        method_setImplementation(system, original);
        imp_removeBlock(custom);
    }
    UIFont *title = [water.title.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    HARNESS_CHECK([title.familyName isEqual:@"Georgia"] && [water.artist.font.familyName isEqual:@"Georgia"]);
    puts("PASS Deep water keeps a custom family without a rounded design");
    NSArray<UIImageView *> *pictures = @[[skins[0] valueForKey:@"_print"], [skins[1] valueForKey:@"_label"],
        object_getIvar(skins[2], class_getInstanceVariable(SGRSkinHandheld.class, "_screen")), [skins[3] valueForKey:@"_sunk"]];
    HarnessWhen(@"four actual cover textures", ^BOOL {
        for (UIImageView *view in pictures) if (!view.image) return NO;
        return YES;
    }, ^{
        SGRSkinView *skin = skins.firstObject;
        SkinHold *hold = [SkinHold new];
        hold.phase = UIGestureRecognizerStateBegan;
        [skin.progress holding:hold];
        HARNESS_CHECK(skin.progress.tracking && !pan.enabled && ![skin.elapsed.text isEqual:@"0:30"]);
        SGTitleHarnessState(@"spotify:local:artist:album:song:180", @"Local", @"Artist", YES);
        HARNESS_CHECK(pan.enabled && !skin.progress.tracking);
        hold.phase = UIGestureRecognizerStateEnded;
        [skin.progress holding:hold];
        HARNESS_CHECK(landscapeSeek == -1 && [skin.elapsed.text isEqual:@"0:30"] && skin.progress.share == 30.0 / 180);
        for (UIImageView *view in pictures) HARNESS_CHECK(!view.image);
        HARNESS_CHECK([skins[1].backgroundColor isEqual:SGRTextureGround(nil)]);
        puts("PASS held seek cancelled, pan restored and four coverless local styles cleared");
        publish(picture(UIColor.blueColor));
        for (SGRSkinView *item in skins) HARNESS_CHECK(item.cover == SGTitleHarnessArtwork);
        SGPlayerSetVoice(YES);
        for (SGRSkinView *item in skins) {
            HARNESS_CHECK([item.title.accessibilityLabel isEqual:@"DJ"] && !item.artist.text.length &&
                          item.cover && item.cover != SGTitleHarnessArtwork && item.progress.share == 0 &&
                          !item.progress.userInteractionEnabled && [item.elapsed.text isEqual:@"0:00"]);
        }
        SGPlayerSetVoice(NO);
        for (SGRSkinView *item in skins) {
            HARNESS_CHECK([item.title.accessibilityLabel isEqual:@"Local"] && [item.artist.text isEqual:@"Artist"] &&
                          item.cover == SGTitleHarnessArtwork && item.progress.userInteractionEnabled &&
                          [item.elapsed.text isEqual:@"0:30"]);
        }
        publish(nil);
        // A final draw on the renderer's serial queue delivers after every outstanding cover completion.
        static char marker;
        SGRSkinDraw(host, &marker, @"after withdrawal", ^UIImage *{ return picture(UIColor.grayColor); }, ^(UIImage *image) {
            for (UIImageView *view in pictures) HARNESS_CHECK(!view.image);
            for (SGRSkinView *item in skins) HARNESS_CHECK(!item.cover && !item.coverKey);
            puts("PASS style scrubbing and cover ownership");
            exit(0);
        });
    });
}
