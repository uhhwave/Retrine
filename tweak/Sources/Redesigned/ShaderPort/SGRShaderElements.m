#import "SGRShaderElements.h"
#import "Redesigned/Player/PlayerTheme.h"

@implementation SGRShaderCoverMask
@end

@implementation SGRShaderLayout {
    __weak UIView *_views[SGPortElements];
}
- (void)bind:(UIView *)view slot:(NSUInteger)slot {
    _views[slot] = view;
}
- (void)collect:(UIView *)player {
    static NSDictionary *slots;
    if (!slots) slots = @{
        SGRPlayerTitleID:@1, @"now-playing-subtitle-label":@2, @"now-playing-navigation-unit-title-label":@3,
        @"now-playing-minimize-button":@4, @"mobile-nowplaying-close-button":@4, @"Context menu":@5,
        @"SPTNowPlayingSliderV2":@6, @"ProgressBar.AudioScrubberView.Slider":@6,
        @"now-playing-time-take-label":@8, @"now-playing-time-remaning-label":@9,
        SGRPlayerPlayID:@10, SGRPlayerPreviousID:@11, SGRPlayerNextID:@12, SGRPlayerShuffleID:@13, SGRPlayerRepeatID:@14,
        @"Components.UI.AddToButton":@15, @"retrine.player.queue":@17,
        @"QueueButtonNowPlaying":@17, @"Components.ConnectButtonOutputSwitcher":@18, @"ShareButtonNowPlayingView":@19
    };
    SGForEachView(player, ^(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        NSNumber *slot = identifier ? slots[identifier] : nil;
        if (slot) {
            NSInteger i = slot.integerValue;
            if (!self->_views[i] || !CGRectIsNull(SGRShaderVisibleRect(v,player))) self->_views[i] = v;
        }
        if (SGClassNamed(v.class, @"SGRLyricsFooterButton")) self->_views[16] = v;
        if (SGClassNamed(v.class, @"LyricsElementWrapperView") || SGClassNamed(v.class, @"LyricsContainerView"))
            self->_views[21] = v;
    });
    UIView *play = _views[10];
    for (UIView *row = play.superview; row && row != player; row = row.superview) {
        if ([_views[11] isDescendantOfView:row] && [_views[12] isDescendantOfView:row]) {
            _views[20] = row;
            break;
        }
    }
    if ([_views[2] isKindOfClass:UIImageView.class]) self.logo = (UIImageView *)_views[2];
}
static simd_float4 normalized(CGRect r, CGSize size) {
    return (simd_float4){r.origin.x/size.width,1-CGRectGetMaxY(r)/size.height,r.size.width/size.width,r.size.height/size.height};
}
- (void)sample:(UIView *)host frame:(SGPortFrame *)frame {
    for (int i=0; i<SGPortElements; i++) {
        UIView *v = _views[i];
        CGRect r = SGRShaderVisibleRect(v,host);
        if (CGRectIsNull(r)) continue;
        UIControl *control = [v isKindOfClass:UIControl.class] ? (UIControl *)v : nil;
        float value = control.selected || (v.accessibilityTraits & UIAccessibilityTraitSelected);
        if (i == 0 || i == 10) value = frame->playing;
        if (i == 6) value = frame->duration > 0 ? frame->position/frame->duration : 0;
        frame->rects[i] = normalized(r,frame->size);
        frame->states[i] = (simd_float4){1,control.highlighted,value,10000};
        if (i == 0) {
            frame->focusX = CGRectGetMidX(r)/frame->size.width;
            frame->focusY = 1-CGRectGetMidY(r)/frame->size.height;
            frame->focusRadius = r.size.width/MIN(frame->size.width,frame->size.height);
        }
        if (i == 6 && [v isKindOfClass:UISlider.class]) {
            UISlider *slider = (UISlider *)v;
            CGRect track = [slider trackRectForBounds:v.bounds];
            CGRect knob = [slider thumbRectForBounds:v.bounds trackRect:track value:slider.value];
            if (!CGRectIsEmpty(track)) frame->rects[i] = normalized([host convertRect:track fromView:v],frame->size);
            if (!CGRectIsEmpty(knob)) {
                frame->rects[7] = normalized([host convertRect:knob fromView:v],frame->size);
                frame->states[7] = (simd_float4){1,slider.highlighted,slider.tracking,10000};
            }
        }
    }
}
@end
