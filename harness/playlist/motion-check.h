#import <AVFoundation/AVFoundation.h>
#import "Playlist.h"
#import "PlaylistCover.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Kit/SGRHeroVeil.h"
#import "Redesigned/Kit/SGRMotionPolicy.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Player/Player.h"
#import "Settings/SGPageStyle.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const motionURI = @"spotify:playlist:0123456789abcdefghijkl";
extern void (^pendingPlaylistPoster)(UIImage *);

@interface SGRPlaylistHero : UIView <UIGestureRecognizerDelegate>
@property(nonatomic, copy) NSString *playlistURI;
- (void)bindContainer:(UIView *)container requestedCard:(BOOL)card playlistURI:(NSString *)uri;
@property(nonatomic, readonly) UIImageView *picture;
@property(nonatomic, readonly) SGRHeroVeil *veil;
- (void)followCover:(UIImageView *)source;
- (void)openFrom:(UIView *)layout;
@end

@interface CoverTouch : NSObject
@property(nonatomic, weak) UIView *view;
@end
@implementation CoverTouch
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(60, 60); }
@end

@interface PendingPlaylistProvider : NSItemProvider
@property(nonatomic, strong) NSProgress *transfer;
@property(nonatomic, copy) void (^reply)(NSURL *, NSError *);
@end
@implementation PendingPlaylistProvider
- (NSArray<NSString *> *)registeredTypeIdentifiers { return @[UTTypeJPEG.identifier]; }
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)type completionHandler:(void (^)(NSURL *, NSError *))reply {
    self.reply = reply;
    self.transfer = [NSProgress discreteProgressWithTotalUnitCount:1];
    return self.transfer;
}
@end

static void checkCancellation(NSURL *source, dispatch_block_t finish) {
    NSString *uri = @"spotify:playlist:abcdefghijkl0123456789";
    PendingPlaylistProvider *first = [PendingPlaylistProvider new], *second = [PendingPlaylistProvider new];
    __block NSUInteger replies = 0;
    void (^done)(NSError *) = ^(NSError *error) {
        HARNESS_CHECK([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSUserCancelledError);
        replies++;
    };
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRPlaylistCoverChanged object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            if ([note.object isEqual:uri]) HARNESS_FAIL(@"cancelled playlist cover published");
        }];
    SGRPlaylistImportCover(uri, first, done);
    SGRPlaylistImportCover(uri, second, done);
    HARNESS_CHECK(first.transfer.cancelled && !second.transfer.cancelled);
    HARNESS_CHECK(SGRPlaylistRemoveCover(uri, NULL) && second.transfer.cancelled);
    first.reply(source, nil);
    second.reply(source, nil);
    HarnessWhen(@"both stale provider completions", ^BOOL { return replies == 2; }, ^{
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        HARNESS_CHECK(!SGRPlaylistCoverFile(uri));
        NSLog(@"[harness] PASS provider replacement and reset cancel transfers; stale replies ignored");
        finish();
    });
}

static BOOL green(UIColor *color) {
    CGFloat r, g, b;
    return [color getRed:&r green:&g blue:&b alpha:NULL] && g > r && g > b;
}

static UIImage *greenCover(void) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 2;
    CGRect bounds = CGRectMake(0, 0, 160, 90);
    return [[[UIGraphicsImageRenderer alloc] initWithBounds:bounds format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.greenColor setFill];
        [ctx fillRect:bounds];
        [UIColor.redColor setFill];
        [ctx fillRect:CGRectMake(20, 0, 12, 90)];
        [UIColor.blueColor setFill];
        [ctx fillRect:CGRectMake(128, 0, 12, 90)];
    }];
}

static void checkOpening(SGRPlaylistHero *hero) {
    SGRHeaderClip *clip = [hero valueForKey:@"clip"];
    HARNESS_CHECK(clip.layer.opacity == 1 && clip.layer.contents);
    uint8_t rgba[4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), (__bridge CGImageRef)clip.layer.contents);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(rgba[1] > rgba[0] && rgba[1] > rgba[2]);
}

static void checkStaticCard(SGRPlaylistHero *hero, UIView *container, CALayer *mask) {
    [hero layoutIfNeeded];
    HARNESS_CHECK(!container.layer.hidden && container.layer.mask == mask &&
        container.userInteractionEnabled && !container.accessibilityElementsHidden);
    HARNESS_CHECK(hero.picture.hidden && hero.veil.art.count == 0 && hero.veil.surface == SGRHeaderArtworkIn(container));
    HARNESS_CHECK(hero.picture.superview.superview == hero && ![hero.picture isDescendantOfView:container]);
    SGRHeaderClip *clip = [hero valueForKey:@"clip"];
    HARNESS_CHECK(!clip || (clip.layer.opacity == 0 && !CGRectIsEmpty(clip.layer.bounds)));
}

static void checkAnimatedCard(SGRPlaylistHero *hero, UIView *container) {
    [hero layoutIfNeeded];
    SGRHeaderClip *clip = [hero valueForKey:@"clip"];
    UIView *surface = hero.picture.superview;
    HARNESS_CHECK(container.layer.hidden && !container.userInteractionEnabled && container.accessibilityElementsHidden);
    HARNESS_CHECK(!hero.picture.hidden && surface.superview == hero && hero.subviews.count == 1);
    HARNESS_CHECK(clip.layer.opacity == 1 && clip.layer.superlayer == surface.layer &&
        CGRectEqualToRect(clip.layer.frame, hero.bounds));
    NSArray *layers = surface.layer.sublayers;
    HARNESS_CHECK([layers indexOfObject:hero.picture.layer] < [layers indexOfObject:clip.layer]);
    HARNESS_CHECK(hero.veil.surface == surface && hero.veil.art.count == 2 &&
        hero.veil.art.firstObject == hero.picture.layer && hero.veil.art.lastObject == clip.layer);
    CALayer *scrim = [hero valueForKey:@"scrim"], *shade = [hero valueForKey:@"titleShade"];
    HARNESS_CHECK(!scrim.hidden && !shade.hidden && hero.layer.mask == [hero valueForKey:@"dissolve"]);
}

static void checkCard(SGRPlaylistHero *hero, UIView *container, UIView *layout, SGRHeaderInfo *info) {
    UIImageView *native = SGRHeaderArtworkIn(container);
    SGRHeaderClip *clip = [hero valueForKey:@"clip"];
    UIImage *original = native.image;
    for (NSNumber *side in @[@182, @104, @182]) {
        native.image = side.integerValue == 104 ? nil : original;
        container.bounds = native.bounds = CGRectMake(0, 0, side.doubleValue, side.doubleValue);
        [layout setNeedsLayout];
        [layout layoutIfNeeded];
        HARNESS_CHECK(SGRHeaderArtworkIn(container) == native && ![hero.picture isDescendantOfView:container]);
        HARNESS_CHECK(clip == [hero valueForKey:@"clip"]);
        checkAnimatedCard(hero, container);
    }
    [info layoutIfNeeded];
    UILabel *title = [info valueForKey:@"title"];
    CGFloat titleTop = [title convertPoint:CGPointZero toView:hero].y;
    CGFloat reach = CGRectGetHeight(hero.bounds) - titleTop;
    if (fabs(reach - 56) > 0.5) HARNESS_FAIL(@"animated Card reach %.2f from title at %.2f", reach, titleTop);
    NSLog(@"[harness] PASS animated Card: mounted import, native 182/104/182, title reach %.2f", reach);
}

static void checkSymlink(SGRPlaylistHero *hero, UIImage *original, UIView *container, CALayer *mask) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *movie = SGRPlaylistCoverFile(motionURI);
    NSURL *still = SGRPlaylistCoverStill(movie);
    NSURL *target = [still URLByAppendingPathExtension:@"target"];
    hero.playlistURI = nil;
    HARNESS_CHECK([fm moveItemAtURL:still toURL:target error:nil]);
    HARNESS_CHECK([fm createSymbolicLinkAtURL:still withDestinationURL:target error:nil]);
    HARNESS_CHECK([SGRPlaylistCoverFile(motionURI) isEqual:movie] && !SGRPlaylistCoverStill(movie));
    hero.playlistURI = motionURI;
    SGRHeaderClip *clip = [hero valueForKey:@"clip"];
    HARNESS_CHECK(pendingPlaylistPoster && !clip.layer.contents && hero.picture.image == original);
    checkStaticCard(hero, container, mask);
    pendingPlaylistPoster(greenCover());
    pendingPlaylistPoster = nil;
    checkOpening(hero);
    checkAnimatedCard(hero, container);
    HARNESS_CHECK([fm removeItemAtURL:still error:nil] && [fm moveItemAtURL:target toURL:still error:nil]);
    NSLog(@"[harness] PASS symlink still rejected; delayed movie poster recovered");
}

static unsigned stripe(const uint8_t *pixel) {
    if (pixel[0] > MAX(pixel[1], pixel[2])) return 0;
    if (pixel[2] > MAX(pixel[0], pixel[1])) return 2;
    return 1;
}

static void checkFraming(SGRPlaylistHero *hero) {
    SGRHeaderClip *clip = [hero valueForKey:@"clip"];
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:clip.file options:nil];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
    HARNESS_CHECK(CGSizeEqualToSize(size, CGSizeMake(320, 180)));
    CGImageRef poster = (__bridge CGImageRef)clip.layer.contents;
    HARNESS_CHECK(CGImageGetWidth(poster) == size.width && CGImageGetHeight(poster) == size.height);
    HARNESS_CHECK(CGRectEqualToRect(clip.layer.frame, CGRectMake(0, 0, 280, 180)));
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    CGImageRef frame = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
    HARNESS_CHECK(frame);
    // At 1x the hero crops 20 pixels per side. Both stripes fall outside the old square crop.
    uint8_t pixels[2][280][4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    for (NSUInteger i = 0; i < 2; i++) {
        CGContextRef context = CGBitmapContextCreate(pixels[i], 280, 1, 8, sizeof(pixels[i]), space,
            (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGContextTranslateCTM(context, 0, -90);
        if (i == 0) [clip.layer renderInContext:context];
        else CGContextDrawImage(context, CGRectMake(-20, 0, 320, 180), frame);
        CGContextRelease(context);
        HARNESS_CHECK(stripe(pixels[i][32]) == 0 && stripe(pixels[i][248]) == 2 && stripe(pixels[i][140]) == 1);
    }
    CGColorSpaceRelease(space);
    CGImageRelease(frame);
    for (NSUInteger x = 0; x < 280; x++) {
        if (stripe(pixels[0][x]) != stripe(pixels[1][x])) HARNESS_FAIL(@"opening stripe mismatch at x=%lu", (unsigned long)x);
    }
    NSLog(@"[harness] PASS 320x180 poster and movie: identical stripe positions across 280x180 hero");
}

static void checkOfflineReset(SGRPlaylistHero *offline, UIImage *original, dispatch_block_t finish) {
    HARNESS_CHECK(!offline.picture.image && offline.window && green(SGRPlaylistResolvedColor(offline)));
    HARNESS_CHECK(SGRPlaylistRemoveCover(motionURI, NULL) && ![offline valueForKey:@"clip"]);
    UIColor *neutral = SGRFieldShownColor(SGRPageColorFor(nil));
    HARNESS_CHECK(!SGRPlaylistResolvedColor(offline) && [SGRPlaylistFieldColor(offline) isEqual:neutral]);
    HARNESS_CHECK([offline.veil.color isEqual:neutral]);
    UIImageView *native = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 182, 182)];
    [offline followCover:native];
    native.image = original;
    HarnessWhen(@"native palette replaces neutral", ^BOOL {
        UIColor *resolved = SGRPlaylistResolvedColor(offline), *shown = SGRPlaylistFieldColor(offline);
        return offline.picture.image == original && resolved && !green(resolved) &&
            ![shown isEqual:neutral] && [offline.veil.color isEqual:shown];
    }, ^{
        NSLog(@"[harness] PASS mounted offline reset: neutral field and veil, then native palette");
        finish();
    });
}

static void checkReentry(UIView *plane, UIImage *original, dispatch_block_t finish) {
    SGRPlaylistHero *hero = [[SGRPlaylistHero alloc] initWithFrame:CGRectMake(0, 0, 280, 180)];
    hero.traitOverrides.displayScale = 3;
    [plane addSubview:hero];
    UIImageView *native = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 182, 182)];
    [plane addSubview:native];
    native.userInteractionEnabled = YES;
    native.image = original;
    [hero followCover:native];
    [hero bindContainer:native requestedCard:YES playlistURI:motionURI];
    checkOpening(hero);
    [hero layoutIfNeeded];
    checkFraming(hero);
    checkAnimatedCard(hero, native);
    SGSetInt(SGRKeyMotionMode, SGRMotionReduced);
    checkSymlink(hero, original, native, nil);
    hero.playlistURI = nil;
    hero.playlistURI = motionURI;
    checkOpening(hero);
    [hero layoutIfNeeded];
    SGRHeaderClip *reduced = [hero valueForKey:@"clip"];
    HARNESS_CHECK(!reduced.layer.sublayers.count);
    checkAnimatedCard(hero, native);
    [hero removeFromSuperview];
    [native removeFromSuperview];
    // A second page must not share the online page's field when both receive the same reset.
    UIViewController *offlinePage = [SGRPlaylistPageOf(plane).nextResponder.class new];
    offlinePage.traitOverrides.displayScale = 3;
    offlinePage.view.frame = CGRectMake(0, 0, 320, 480);
    [plane addSubview:offlinePage.view];
    [offlinePage.view setNeedsLayout];
    [offlinePage.view layoutIfNeeded];
    SGRPlaylistHero *offline = [[SGRPlaylistHero alloc] initWithFrame:hero.frame];
    offline.traitOverrides.displayScale = 3;
    [offlinePage.view addSubview:offline];
    offline.playlistURI = motionURI;
    [offline openFrom:plane];
    [offline layoutIfNeeded];
    checkOpening(offline);
    HARNESS_CHECK(!offline.picture.image && offline.isAccessibilityElement && offline.accessibilityCustomActions.count);
    CoverTouch *touch = [CoverTouch new];
    touch.view = plane;
    for (NSString *key in @[@"tap", @"hold"]) {
        UIGestureRecognizer *gesture = [offline valueForKey:key];
        HARNESS_CHECK(gesture.view == plane && [gesture.delegate gestureRecognizer:gesture shouldReceiveTouch:(id)touch]);
    }
    HarnessWhen(@"custom green playlist palette", ^BOOL {
        return green(SGRPlaylistResolvedColor(offline)) && green(offline.veil.color);
    }, ^{
        NSLog(@"[harness] PASS immediate custom opening, normal and reduced motion, field and veil green");
        HARNESS_CHECK([offline accessibilityActivate]);
        HarnessWhen(@"offline viewer", ^BOOL {
            UIViewController *viewer = SGTopController();
            return [viewer isKindOfClass:NSClassFromString(@"SGRCoverViewer")] && !viewer.isBeingPresented;
        }, ^{
            UIViewController *viewer = SGTopController();
            HARNESS_CHECK([viewer valueForKey:@"image"] == [offline valueForKey:@"poster"]);
            [viewer dismissViewControllerAnimated:NO completion:^{
                UIAccessibilityCustomAction *action = offline.accessibilityCustomActions.firstObject;
                BOOL (*invoke)(id, SEL) = (void *)[action.target methodForSelector:action.selector];
                HARNESS_CHECK(invoke(action.target, action.selector));
                HarnessWhen(@"offline cover menu", ^BOOL {
                    UIViewController *menu = SGTopController();
                    return [menu isKindOfClass:UIAlertController.class] && !menu.isBeingPresented;
                }, ^{
                    UIAlertController *menu = (id)SGTopController();
                    HARNESS_CHECK(menu.actions.count == 4);
                    [menu dismissViewControllerAnimated:NO completion:^{
                        NSLog(@"[harness] PASS offline tap, hold, VoiceOver, viewer and menu");
                        checkOfflineReset(offline, original, ^{
                            [offlinePage.view removeFromSuperview];
                            SGSetInt(SGRKeyMotionMode, SGRMotionStandard);
                            finish();
                        });
                    }];
                });
            }];
        });
    });
}

static void checkHit(UIView *header, UIView *control) {
    HARNESS_CHECK(control && control.window);
    CGPoint center = CGPointMake(CGRectGetMidX(control.bounds), CGRectGetMidY(control.bounds));
    UIView *hit = [header hitTest:[control convertPoint:center toView:header] withEvent:nil];
    if (![hit isDescendantOfView:control]) HARNESS_FAIL(@"%@ hit %@ instead", control, hit);
}

static void awaitPlayback(SGRHeaderClip *clip, dispatch_block_t test) {
    HarnessWhen(@"playlist movie playing", ^BOOL {
        AVPlayerLayer *video = (id)clip.layer.sublayers.firstObject;
        return video.readyForDisplay && video.player.rate > 0 && CMTimeGetSeconds(video.player.currentTime) > 0;
    }, test);
}

static void checkFrozen(SGRHeaderClip *clip) {
    HARNESS_CHECK(!clip.layer.sublayers.count && clip.layer.contents && clip.layer.opacity == 1);
}

static void checkMotion(UIViewController *owner, UIView *plane, UIView *layout, UIView *container, SGRHeaderInfo *info, UIView *find,
                        UIScrollView *list, void (^state)(NSString *), dispatch_block_t finish) {
    SGRPlaylistHero *hero = (id)veilFind(plane, @"SGRPlaylistHero");
    HARNESS_CHECK(hero && hero.accessibilityCustomActions.count && ![hero valueForKey:@"clip"]);
    BOOL card = !SGRPageFullCover(SGRKeyPlaylistFullCover);
    CALayer *mask = nil;
    if (card) {
        mask = [CALayer layer];
        mask.frame = container.bounds;
        mask.backgroundColor = UIColor.whiteColor.CGColor;
        container.layer.mask = mask;
        checkStaticCard(hero, container, mask);
    }
    UIImageView *picture = [hero valueForKey:@"picture"];
    UIImage *original = picture.image;
    HARNESS_CHECK(!green(SGRPlaylistResolvedColor(hero)));
    NSItemProvider *provider = [[NSItemProvider alloc] initWithObject:greenCover()];
    SGRPlaylistImportCover(motionURI, provider, ^(NSError *error) {
        if (error) HARNESS_FAIL(@"playlist import: %@", error);
        SGRHeaderClip *clip = [hero valueForKey:@"clip"];
        HARNESS_CHECK(clip && [clip.file isEqual:SGRPlaylistCoverFile(motionURI)]);
        if (card) checkCard(hero, container, layout, info);
        CGRect rest = hero.frame;
        for (NSNumber *pull in @[@57.5, @0]) {
            hero.frame = CGRectMake(rest.origin.x, rest.origin.y, rest.size.width, rest.size.height + pull.doubleValue);
            [hero layoutIfNeeded];
            if (!CGRectEqualToRect(clip.layer.frame, picture.frame) || clip.layer.animationKeys.count)
                HARNESS_FAIL(@"clip %@ vs picture %@, animations %@", NSStringFromCGRect(clip.layer.frame),
                    NSStringFromCGRect(picture.frame), clip.layer.animationKeys);
        }
        awaitPlayback(clip, ^{
            AVPlayerLayer *video = (id)clip.layer.sublayers.firstObject;
            HARNESS_CHECK([video.videoGravity isEqual:AVLayerVideoGravityResizeAspectFill] &&
                CGRectEqualToRect(video.frame, clip.layer.bounds));
            CALayer *surface = picture.layer.superlayer;
            HARNESS_CHECK(plane.subviews.firstObject == hero && !hero.userInteractionEnabled);
            HARNESS_CHECK(surface.superlayer == hero.layer && clip.layer.superlayer == surface &&
                [surface.sublayers indexOfObject:picture.layer] < [surface.sublayers indexOfObject:clip.layer]);
            CALayer *scrim = [hero valueForKey:@"scrim"], *shade = [hero valueForKey:@"titleShade"];
            HARNESS_CHECK(surface.zPosition < scrim.zPosition && scrim.zPosition < shade.zPosition &&
                scrim.superlayer == hero.layer && shade.superlayer == hero.layer && hero.layer.mask == [hero valueForKey:@"dissolve"]);
            SGRHeroVeil *veil = [hero valueForKey:@"veil"];
            HARNESS_CHECK([veil.art containsObject:picture.layer] && [veil.art containsObject:clip.layer]);
            checkHit(owner.view, [info valueForKey:@"play"]);
            checkHit(owner.view, veilFind(info, @"SGRPlaylistDescription"));
            checkHit(owner.view, find);
            CoverTouch *touch = [CoverTouch new];
            for (UIView *target in @[[info valueForKey:@"play"], [info valueForKey:@"title"],
                                    veilFind(info, @"SGRPlaylistDescription"), find]) {
                touch.view = target;
                for (NSString *key in @[@"tap", @"hold"]) {
                    UIGestureRecognizer *gesture = [hero valueForKey:key];
                    HARNESS_CHECK(![gesture.delegate gestureRecognizer:gesture shouldReceiveTouch:(id)touch]);
                }
            }
            state(@"collapsed");
            checkFrozen(clip);
            state(@"rest");
            awaitPlayback(clip, ^{
                list.contentOffset = CGPointMake(0, CGRectGetHeight(hero.bounds) - list.adjustedContentInset.top);
                checkFrozen(clip);
                list.contentOffset = CGPointMake(0, -list.adjustedContentInset.top);
                awaitPlayback(clip, ^{
                    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
                    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
                    checkFrozen(clip);
                    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
                    awaitPlayback(clip, ^{
                        SGRHeaderPageWillDisappear(owner);
                        SGRHeaderPageDidAppear(owner, NO);
                        HarnessWhen(@"dismissed playlist released decoder", ^BOOL { return !clip.layer.sublayers.count; }, ^{
                            checkFrozen(clip);
                            id held = clip.layer.contents;
                            SGRHeaderPageDidAppear(owner, YES);
                            awaitPlayback(clip, ^{
                                HARNESS_CHECK(clip.layer.contents == held);
                                SGSetInt(SGRKeyMotionMode, SGRMotionReduced);
                                [center postNotificationName:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
                                checkFrozen(clip);
                                if (card) checkAnimatedCard(hero, container);
                                SGSetInt(SGRKeyMotionMode, SGRMotionStandard);
                                [center postNotificationName:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
                                awaitPlayback(clip, ^{
                                    Method method = class_getInstanceMethod(NSProcessInfo.processInfo.class, @selector(isLowPowerModeEnabled));
                                    IMP low = imp_implementationWithBlock(^BOOL(id info) { return YES; });
                                    IMP saved = method_setImplementation(method, low);
                                    [center postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
                                    checkFrozen(clip);
                                    method_setImplementation(method, saved);
                                    imp_removeBlock(low);
                                    SGSetEnabled(SGRKeyPlaylistMotion, NO);
                                    [layout setNeedsLayout];
                                    [layout layoutIfNeeded];
                                    HARNESS_CHECK(!clip.layer.superlayer && ![hero valueForKey:@"clip"] && picture.image == original);
                                    if (card) checkStaticCard(hero, container, mask);
                                    SGSetEnabled(SGRKeyPlaylistMotion, YES);
                                    [layout setNeedsLayout];
                                    [layout layoutIfNeeded];
                                    HARNESS_CHECK([hero valueForKey:@"clip"]);
                                    if (card) checkAnimatedCard(hero, container);
                                    checkCancellation(SGRPlaylistCoverStill(clip.file), ^{
                                        checkReentry(plane, original, ^{
                                            HARNESS_CHECK(![hero valueForKey:@"clip"]);
                                            if (card) {
                                                checkStaticCard(hero, container, mask);
                                                NSLog(@"[harness] PASS Card frozen, setting off, pre-assigned reopen, exact reset");
                                            }
                                            HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:clip.file.path]);
                                            NSLog(@"[harness] PASS playlist motion: layering, hits, freeze, visibility, power, accessibility, reset");
                                            finish();
                                        });
                                    });
                                });
                            });
                        });
                    });
                });
            });
        });
    });
}
