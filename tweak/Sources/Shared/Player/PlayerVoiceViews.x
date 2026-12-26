#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGViewTree.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/VitrineDJ/VitrineDJ.h"
#import "NowPlayingExtras.h"
#import "PlayerVoice.h"

// Spotify resolves some titles and covers by the original URI, not the projected metadata.
static NSHashTable<UIView *> *sMarquees, *sPages;
static NSHashTable<UIImageView *> *sCovers;
static __weak UIView *sBar;
static char kOriginalKey;

static NSString *voiceText(UIView *marquee) {
    NSString *name = marquee.accessibilityIdentifier;
    if ([name isEqualToString:@"now-playing-title-label"]) return SGL(@"settings.dj.section", @"DJ");
    return [name isEqualToString:@"now-playing-subtitle-label"] ? @"" : nil;
}

static void rewrite(UIView *marquee) {
    NSString *text = voiceText(marquee);
    if (!text) return;
    UILabel *label = nil;
    for (UIView *view in marquee.subviews) {
        if ([view isKindOfClass:UILabel.class]) {
            label = (UILabel *)view;
            break;
        }
    }
    if (!label) return;
    NSAttributedString *original = objc_getAssociatedObject(label, &kOriginalKey);
    BOOL ours = original && [label.text ?: @"" isEqualToString:text];
    if (!SGPlayerVoice()) {
        if (ours) label.attributedText = original;
        objc_setAssociatedObject(label, &kOriginalKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSAttributedString *now = label.attributedText;
    if (ours || !now.length) return;
    objc_setAssociatedObject(label, &kOriginalKey, now, OBJC_ASSOCIATION_COPY_NONATOMIC);
    label.attributedText = [[NSAttributedString alloc] initWithString:text attributes:[now attributesAtIndex:0 effectiveRange:NULL]];
}

%hook _TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel
- (CGSize)intrinsicContentSize {
    CGSize size = %orig;
    if (SGPlayerVoice()) rewrite((UIView *)self);
    return size;
}
- (void)layoutSubviews {
    UIView *marquee = (UIView *)self;
    if (voiceText(marquee)) {
        [sMarquees addObject:marquee];
        if (SGPlayerVoice()) [marquee intrinsicContentSize];
    }
    %orig;
}
%end

@interface SGPlayerVoiceCover : UIImageView <SGAlbumCoverPresentation>
@end
@implementation SGPlayerVoiceCover
@end

static void coverIn(UIView *place, const void *key) {
    UIView *holder = SGFindIdentifier(place, @"Encore.ImageView", key);
    if (!holder) return;
    for (UIImageView *cover in sCovers) if (cover.superview == holder) {
        if (holder.subviews.lastObject != cover) [holder bringSubviewToFront:cover];
        return;
    }
    UIImageView *cover = [[SGPlayerVoiceCover alloc] initWithImage:SGPlayerVoiceArtwork()];
    SGAlbumCoverMarkOwnedImageView(cover);
    cover.frame = holder.bounds;
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.contentMode = UIViewContentModeScaleAspectFill;
    cover.clipsToBounds = YES;
    [holder addSubview:cover];
    [sCovers addObject:cover];
}

static void coverBar(void) {
    static char kCardKey, kImageKey;
    coverIn(SGFindIdentifier(sBar, @"SPTNowPlayingBar", &kCardKey), &kImageKey);
}

static void coverPages(void) {
    // The current cell can be replaced during Spotify's layout pass.
    dispatch_async(dispatch_get_main_queue(), ^{
        static char kImageKey;
        if (!SGPlayerVoice()) return;
        for (UIView *page in sPages.allObjects) {
            UIView *list = page.superview;
            if (list && !page.hidden && CGRectContainsPoint(page.frame, CGPointMake(CGRectGetMidX(list.bounds), CGRectGetMidY(list.bounds)))) {
                coverIn(page, &kImageKey);
            }
        }
    });
}

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    sBar = ((UIViewController *)self).viewIfLoaded;
    if (SGPlayerVoice()) coverBar();
}
%end

%hook _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl
- (void)layoutSubviews {
    %orig;
    [sPages addObject:(UIView *)self];
    if (SGPlayerVoice()) coverPages();
}
- (void)prepareForReuse {
    %orig;
    if (!SGPlayerVoice()) return;
    for (UIImageView *cover in sCovers.allObjects) if ([cover isDescendantOfView:(UIView *)self]) [cover removeFromSuperview];
    coverPages();
}
%end

%ctor {
    if (!SGVitrineDJOn()) return;
    sMarquees = [NSHashTable weakObjectsHashTable];
    sPages = [NSHashTable weakObjectsHashTable];
    sCovers = [NSHashTable weakObjectsHashTable];
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerVoiceDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        for (UIView *marquee in sMarquees.allObjects) {
            rewrite(marquee);
            [marquee invalidateIntrinsicContentSize];
            [marquee setNeedsLayout];
        }
        if (SGPlayerVoice()) {
            coverBar();
            coverPages();
        } else {
            for (UIImageView *cover in sCovers.allObjects) [cover removeFromSuperview];
        }
        UIImage *image = SGPlayerVoice() ? SGPlayerVoiceArtwork() : nil;
        NSDictionary *extras = image ? @{MPMediaItemPropertyArtwork: [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^(CGSize size) { return image; }]} : nil;
        SGNowPlayingSetExtras(@"voice", extras, image ? @"DJ" : nil);
    }];
}
