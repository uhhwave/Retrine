// The loader hands every image to its caller here, after Spotify's caches, which keep the original.
// Home draws the returned image again with round corners, so loaded tiles are matched by their pixels.
#import "Core/SGCore.h"
#import "Redesigned/Library/SGRLikedArtwork.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "Playlist.h"

@interface SPTImageLoaderImplementation : NSObject
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)startTime context:(id)context;
@end

static NSHashTable<UIViewController *> *sStacks;

static BOOL isLikedSongsPicture(NSURL *url) {
    return [url isKindOfClass:NSURL.class] && [url.path hasPrefix:@"/liked-songs/"] && [url.host hasSuffix:@".scdn.co"];
}

enum { kSide = 10, kTolerance = 20 };
typedef struct { uint8_t bytes[kSide * kSide * 4]; } Thumb;

static BOOL thumbOf(UIImage *image, Thumb *thumb) {
    memset(thumb, 0, sizeof *thumb);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(thumb->bytes, kSide, kSide, 8, kSide * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return NO;
    CGContextSetInterpolationQuality(context, kCGInterpolationMedium);
    CGContextDrawImage(context, CGRectMake(0, 0, kSide, kSide), image.CGImage);
    CGContextRelease(context);
    return YES;
}

static BOOL alike(const Thumb *a, const Thumb *b) {
    for (int y = 1; y < kSide - 1; y++) for (int x = 1; x < kSide - 1; x++) for (int c = 0; c < 4; c++) {
        int at = (y * kSide + x) * 4 + c;
        if (abs(a->bytes[at] - b->bytes[at]) > kTolerance) return NO;
    }
    return YES;
}

static UIImage *shapedLike(UIImage *shown, UIImage *cover) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = shown.scale;
    format.opaque = NO;
    CGRect box = {CGPointZero, shown.size};
    return [[[UIGraphicsImageRenderer alloc] initWithSize:box.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [cover drawInRect:box];
        [shown drawInRect:box blendMode:kCGBlendModeDestinationIn alpha:1];
    }];
}

static NSUInteger exchangeIn(UIView *view, const Thumb *before, UIImage *cover, NSHashTable *seen) {
    if ([seen containsObject:view] || [view.nextResponder isKindOfClass:NSClassFromString(@"SGModPage")]) return 0;
    [seen addObject:view];
    NSUInteger count = 0;
    if ([view isKindOfClass:UIImageView.class]) {
        UIImageView *imageView = (UIImageView *)view;
        UIImage *shown = imageView.image;
        Thumb thumb;
        if (shown.CGImage && !shown.isSymbolImage && shown.size.width >= 20 && fabs(shown.size.width - shown.size.height) < 1
            && thumbOf(shown, &thumb) && alike(&thumb, before)) {
            imageView.image = shapedLike(shown, cover);
            count++;
        }
    }
    for (UIView *child in view.subviews) count += exchangeIn(child, before, cover, seen);
    return count;
}

// Pages under the one on screen are out of the window, and each tab has its own stack.
static NSUInteger exchangeUnder(UIViewController *controller, const Thumb *before, UIImage *cover, NSHashTable *seen) {
    NSUInteger count = controller.viewIfLoaded ? exchangeIn(controller.view, before, cover, seen) : 0;
    for (UIViewController *child in controller.childViewControllers) count += exchangeUnder(child, before, cover, seen);
    return count;
}

void SGRLikedCoversChanged(UIImage *before, UIImage *now) {
    Thumb thumb;
    if (!SGRedesignedUI() || !before.CGImage || !now || before == now || !thumbOf(before, &thumb)) return;
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSHashTableObjectPointerPersonality];
    NSUInteger count = 0;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) count += exchangeIn(window, &thumb, now, seen);
    }
    for (UIViewController *stack in sStacks.allObjects) count += exchangeUnder(stack, &thumb, now, seen);
    SGLog(@"redesign playlist: Liked Songs' colors changed, %lu covers exchanged", (unsigned long)count);
}

%group LikedStacks
%hook SPNavigationController
- (void)viewDidLoad {
    %orig;
    [sStacks addObject:(UIViewController *)self];
}
%end
%end

%group LikedLoader
%hook SPTImageLoaderImplementation
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)startTime context:(id)context {
    if (!isLikedSongsPicture(url) || !SGRLikedStyle() || ![image isKindOfClass:UIImage.class]) {
        %orig;
        return;
    }
    // Draw on main, without entering other hooks or a loader subclass a second time.
    dispatch_block_t deliver = ^{
        NSInteger style = SGRLikedStyle();
        UIImage *cover = style ? SGRLikedSongsCover(style) : nil;
        %orig(cover ? shapedLike(image, cover) : image, url, startTime, context);
    };
    if (NSThread.isMainThread) deliver();
    else dispatch_async(dispatch_get_main_queue(), deliver);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    Class stack = NSClassFromString(@"SPNavigationController");
    if ([stack isSubclassOfClass:UIViewController.class]) {
        sStacks = [NSHashTable weakObjectsHashTable];
        %init(LikedStacks);
    }
    Class loader = NSClassFromString(@"SPTImageLoaderImplementation");
    SEL delivery = @selector(dispatchSuccessCallbackWithImage:forURL:startTime:context:);
    if (SGWGMethodMatches(class_getInstanceMethod(loader, delivery), "v", @[@"@", @"@", @"@", @"@"])) {
        %init(LikedLoader);
    }
    SGRequireClasses(@[@"SPTImageLoaderImplementation", @"SPNavigationController"]);
}
