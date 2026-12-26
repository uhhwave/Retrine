// Adapted from upstream Vitrine's SGRStretchHero (21d46863), GPL-3.0.
// Rest-sized artwork is zoomed as one surface, so pulling never changes a bitmap renderer's inputs.
#import <UIKit/UIKit.h>

#import "SGRHeroVeil.h"
// PCFF's container mirrors the overlay's offsets without using its own adjusted top inset.
// Follow the scrolling owner, not that mirrored container.
UIScrollView *SGRStretchHeroScrollAbove(UIView *view);
CGRect SGRPageIndicatorFrame(UIView *indicator, CGRect frame);
void SGRLayoutFeedIndicator(UIScrollView *feed);

@class SGRHeaderInfo;
@interface SGRStretchHero : UIView
@property (nonatomic, weak) SGRHeaderInfo *statusInfo;
@property (nonatomic, readonly) UIView *content;
@property (nonatomic, readonly) CAGradientLayer *scrim;
// The page's color for the scrim. The artist's hero gives none: its photo and scrim stay free of the page's color.
@property (nonatomic, copy) UIColor *scrimColor;
@property (nonatomic) CGFloat restHeight;
// How far above its host's top the hero starts at rest; part of restHeight, not of the dissolve.
@property (nonatomic) CGFloat topOverhang;
@property (nonatomic, readonly) CGRect restBounds;
@property (nonatomic, readonly) CGFloat pull;
@property (nonatomic, readonly) CGFloat stretch;
@property (nonatomic) CGRect sidewaysFrame;
@property (nonatomic, readonly) BOOL sideways;
// A square cover stays in its rest placement until a full-bleed animated cover takes over.
@property (nonatomic) BOOL stretchesContent;
@property (nonatomic) BOOL dissolves;
@property (nonatomic) CGFloat dissolveHeight;
- (void)sgr_place;
@end
