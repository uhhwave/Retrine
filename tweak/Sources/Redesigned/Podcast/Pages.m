#import "Podcast.h"
#import "Episode.h"
#import "Core/SGCore.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/ContextMenu/PageURI.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRSurface.h"

static NSString *podcastURI(UIView *page) {
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *uri = SGRPageURI(r, @"spt_pageURI") ?: SGRPageURI(r, @"URI");
        if ([uri hasPrefix:@"spotify:"]) return SGSpotifyValidURI(uri, @"episode") || SGSpotifyValidURI(uri, @"show") ? uri : nil;
    }
    return nil;
}

static NSString *podcastPage(UICollectionViewCell *cell) {
    UIView *page = SGRAlbumPageOf(cell);
    if (!page) return nil;
    for (UIView *view = cell.superview; view != page; view = view.superview)
        if (!view || [view isKindOfClass:UICollectionViewCell.class]) return nil;
    return podcastURI(page);
}

// PCFF scrolls the header and list in mirrored views. Clip their fixed parent, never a reusable row.
@interface SGRShowViewport : NSObject
@property (nonatomic, weak) UIView *tab;
@property (nonatomic, weak) UIScrollView *scroll;
- (void)update;
@end

@implementation SGRShowViewport {
    CALayer *_clip, *_original;
}
- (void)restore {
    if (_clip && _tab.layer.mask == _clip) _tab.layer.mask = _original;
    _original = nil;
}

- (void)dealloc {
    [_scroll removeObserver:self forKeyPath:@"contentOffset" context:&_scroll];
    [self restore];
}

- (void)setScroll:(UIScrollView *)scroll {
    if (_scroll == scroll) return;
    [_scroll removeObserver:self forKeyPath:@"contentOffset" context:&_scroll];
    _scroll = scroll;
    [scroll addObserver:self forKeyPath:@"contentOffset" options:0 context:&_scroll];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &_scroll) [self update];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}

- (void)update {
    UIView *tab = _tab, *page = tab.superview;
    UIScrollView *scroll = _scroll;
    if (!tab.window || ![scroll isDescendantOfView:tab] || scroll.contentOffset.y <= -scroll.adjustedContentInset.top) {
        [self restore];
        return;
    }
    UIView *bar = nil;
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UINavigationController *nav = ((UIViewController *)r).navigationController;
        if (!nav) continue;
        if (!nav.navigationBarHidden && nav.navigationBar.window == tab.window) bar = nav.navigationBar;
        break;
    }
    if (!bar) {
        for (UIView *v in page.subviews)
            if ([v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.HeaderNavigationBar"]) { bar = v; break; }
    }
    CGRect bounds = tab.bounds;
    CGFloat bottom = bar ? CGRectGetMaxY([bar convertRect:bar.bounds toView:tab]) : CGRectGetMinY(bounds);
    if (bar.hidden || CGRectIsEmpty(bar.bounds) || bottom <= CGRectGetMinY(bounds)) {
        [self restore];
        return;
    }
    CGRect visible = CGRectMake(CGRectGetMinX(bounds), bottom, bounds.size.width, MAX(0, CGRectGetMaxY(bounds) - bottom));
    if (!_clip) {
        _clip = [CALayer layer];
        _clip.backgroundColor = UIColor.blackColor.CGColor;
    }
    if (tab.layer.mask == _clip && CGRectEqualToRect(_clip.frame, visible)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clip.frame = visible;
    if (tab.layer.mask != _clip) {
        _original = tab.layer.mask;
        tab.layer.mask = _clip;
    }
    [CATransaction commit];
}
@end

void SGRPodcastLayoutPage(UIView *page) {
    static char key, scrollKey;
    SGRShowViewport *viewport = objc_getAssociatedObject(page, &key);
    UIView *tab = nil;
    if (page.window && [podcastURI(page) hasPrefix:@"spotify:show:"]) {
        for (UIView *v in page.subviews)
            if ([v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.Tab"]) { tab = v; break; }
    }
    UIScrollView *scroll = (id)SGFindIdentifier(tab, @"PCFFTabLayoutViewController.overlayScrollView", &scrollKey);
    if (![scroll isKindOfClass:UIScrollView.class]) tab = nil;
    if (!tab && !viewport) return;
    if (viewport.tab != tab || !tab) {
        if (viewport) {
            viewport.scroll = nil;
            [viewport restore];
        }
        viewport = tab ? [SGRShowViewport new] : nil;
        viewport.tab = tab;
        objc_setAssociatedObject(page, &key, viewport, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    viewport.scroll = scroll;
    [viewport update];
}

static NSString *episodeIn(UIView *row) {
    NSString *prefix = @"Components.UI.ContextMenuButton-";
    UIView *button = SGFirstView(row, ^BOOL(UIView *view) { return [view.accessibilityIdentifier hasPrefix:prefix]; });
    if (!button) return nil;
    NSString *uri = [@"spotify:episode:" stringByAppendingString:[button.accessibilityIdentifier substringFromIndex:prefix.length]];
    return SGSpotifyValidURI(uri, @"episode") ? uri : nil;
}

// Only the underlay clips. The cell keeps Spotify's measurement, expansion, links and selection.
@interface SGRPodcastCard : UIView <SGPlayerStateObserver>
@property (nonatomic, weak) UIView *content;
@property (nonatomic, weak) UIProgressView *nativeProgress;
@property (nonatomic, copy) NSString *episode;
- (void)backExpansion:(UIView *)button;
@end

@implementation SGRPodcastCard {
    UIView *_pill;
    UIProgressView *_progress;
    UILabel *_status;
}
- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityIdentifier = @"podcast.card";
    _progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _progress.progressTintColor = UIColor.whiteColor;
    _progress.isAccessibilityElement = NO;
    [self addSubview:_progress];
    _status = [UILabel new];
    _status.textColor = UIColor.secondaryLabelColor;
    _status.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    [self addSubview:_status];
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)backExpansion:(UIView *)button {
    if (!button || CGRectIsEmpty(button.bounds)) {
        _pill.hidden = YES;
        return;
    }
    if (!_pill) {
        _pill = [UIView new];
        [self addSubview:_pill];
    }
    _pill.hidden = NO;
    _pill.frame = CGRectInset(SGFrameIn(button, self), -6, 0);
    static char key;
    SGRGlassCapsuleInside(_pill, &key, _pill.bounds.size, NO);
}

- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!self.window) return;
    if (!_episode && !_nativeProgress) {
        _progress.hidden = _status.hidden = YES;
        return;
    }
    BOOL current = [_episode isEqual:SGURIString(state.track.URI)];
    double position = current ? state.position : 0, duration = current ? state.duration : 0;
    double fraction = isfinite(position) && isfinite(duration) && duration > 0 ?
        MIN(1, MAX(0, position / duration)) : _nativeProgress.progress;
    _progress.hidden = fraction <= 0;
    _progress.progress = fraction;
    _progress.frame = CGRectMake(16, self.bounds.size.height - 5, MAX(0, self.bounds.size.width - 32), 2);
    NSString *text = fraction >= 1 ? SGL(@"podcast.played", @"Played") : SGREpisodeStatus(position, duration);
    _status.hidden = YES;
    if (!text.length) return;
    _status.text = text;
    [_status sizeToFit];
    CGRect slot = _status.bounds;
    slot.origin = CGPointMake(16, CGRectGetMinY(_progress.frame) - 4 - slot.size.height);
    if (!CGRectContainsRect(self.bounds, slot)) return;
    UIView *occupied = SGFirstView(_content, ^BOOL(UIView *v) {
        return ([v isKindOfClass:UILabel.class] || [v isKindOfClass:UIImageView.class] ||
                [v isKindOfClass:UIControl.class] || [v isKindOfClass:UITextView.class] ||
                [v isKindOfClass:UIProgressView.class]) && SGShownUnder(v, self.content) &&
               CGRectIntersectsRect(slot, SGFrameIn(v, self));
    });
    if (occupied) return;
    _status.frame = slot;
    _status.hidden = NO;
}
@end

void SGRPodcastStyleCell(UICollectionViewCell *cell) {
    static char key;
    SGRPodcastCard *card = objc_getAssociatedObject(cell, &key);
    NSString *page = cell.window ? podcastPage(cell) : nil;
    UIView *content = page ? cell.contentView.subviews.firstObject : nil;
    BOOL show = [page hasPrefix:@"spotify:show:"];
    BOOL row = show && SGClassNamed(content.class, @"RetrievalListStructuredData");
    BOOL episode = !show && SGClassNamed(content.class, @"EpisodePage_ModernEpisodePageImpl");
    UIView *description = SGFirstView(content, ^BOOL(UIView *view) {
        return SGClassNamed(view.class, @"ExpandableTextView") || SGClassNamed(view.class, @"DescriptionStructuredData");
    });
    UIView *play = SGFirstView(content, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:@"header-play-button"];
    });
    if (!page || (!row && !episode && !description && !play) || CGRectIsEmpty(cell.contentView.bounds)) {
        if (card) {
            [card removeFromSuperview];
            objc_setAssociatedObject(cell, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!card) {
        card = [SGRPodcastCard new];
        objc_setAssociatedObject(cell, &key, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (card.superview != cell) [cell insertSubview:card belowSubview:cell.contentView];
    CGRect frame = CGRectInset(cell.contentView.frame, 6, 2);
    card.hidden = CGRectIsEmpty(frame);
    if (card.hidden) return;
    if (!CGRectEqualToRect(frame, card.frame)) card.frame = frame;
    SGRSurfaceIn(card, 16);
    card.content = content;
    card.nativeProgress = (UIProgressView *)SGFirstView(content, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIProgressView.class] && SGShownUnder(view, content);
    });
    card.episode = show ? episodeIn(content) : (play || card.nativeProgress ? page : nil);
    [card backExpansion:SGFirstView(description, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIButton.class] && SGShownUnder(view, description);
    })];
    [card playerStateDidReport:SGPlayerState()];
}
