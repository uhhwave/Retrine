#import <Network/Network.h>
#import "Core/SGPrefs.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "SGRBridges.h"
#import "SGRMovingCover.h"
#import "SGRRestingCovers.h"
#import "SGRRestyle.h"

static const NSTimeInterval kRestSeconds = 1, kSeenSeconds = 3, kScrollFadeSeconds = 0.2;
static const NSUInteger kCoversPerRest = 2;
static char kOffset, kPicture;

@interface SGRRestingCover ()
@property (nonatomic, strong) UIView *view;
@property (nonatomic, strong) UIImageView *picture;
@property (nonatomic) CGRect frame;
@end
@implementation SGRRestingCover
@end

@interface SGRRestingReader : NSObject
@property (nonatomic, copy) SGRRestingPicture picture;
@property (nonatomic, copy) SGRRestingAlbum album;
@end
@implementation SGRRestingReader
@end

@interface SGRRest : NSObject
@end

@implementation SGRRest {
    NSMapTable<UIView *, SGRRestingReader *> *_views;
    NSHashTable<UIScrollView *> *_scrolls;
    nw_path_monitor_t _monitor;
    BOOL _wifi, _waiting, _lost;
    SGMotionTicket *_ticket;
    CFTimeInterval _moved;
    NSUInteger _shown;
    NSMutableSet<NSString *> *_done;
    NSMutableOrderedSet<NSString *> *_unanswered;
    NSString *_link;
    BOOL _movesOnNextPage;
    __weak SGRMovingCover *_cover;
    __weak UIView *_view;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _views = [NSMapTable weakToStrongObjectsMapTable];
    _done = [NSMutableSet set];
    _unanswered = [NSMutableOrderedSet orderedSet];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(leftApp) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(rested) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(ended:) name:SGRMovingCoverDidEndNotification object:nil];
    [center addObserver:self selector:@selector(checkAlbum) name:SGAlbumCoverChanged object:nil];
    [center addObserver:self selector:@selector(moved) name:UITextViewTextDidChangeNotification object:nil];
    [center addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                   usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self enabled]) [self stop];
            else [self rested];
        });
    }];
    SGRObservePlayerTransition(self, ^(id rest) { [(SGRRest *)rest moved]; });
    _monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(_monitor, dispatch_get_main_queue());
    __weak typeof(self) weak = self;
    nw_path_monitor_set_update_handler(_monitor, ^(nw_path_t path) {
        [weak setWifi:nw_path_get_status(path) == nw_path_status_satisfied && !nw_path_is_expensive(path)
                       && nw_path_uses_interface_type(path, nw_interface_type_wifi)
                       && !nw_path_uses_interface_type(path, nw_interface_type_cellular)];
    });
    nw_path_monitor_start(_monitor);
    return self;
}

- (BOOL)enabled {
    return SGFlag(SGRKeyRestingCovers, NO) && SGMotionAppleMusicOn();
}

- (void)setWifi:(BOOL)wifi {
    _wifi = wifi;
    _lost = NO;
    if (wifi) [self rested];
    else [self stop];
}

- (void)bindScrolls:(NSHashTable<UIScrollView *> *)wanted {
    for (UIScrollView *list in _scrolls) if (![wanted containsObject:list])
        [list removeObserver:self forKeyPath:@"contentOffset" context:&kOffset];
    for (UIScrollView *list in wanted) if (![_scrolls containsObject:list])
        [list addObserver:self forKeyPath:@"contentOffset" options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context:&kOffset];
    _scrolls = wanted;
}

- (void)stop {
    [self bindScrolls:nil];
    _shown = 0;
    [_ticket cancel];
    _ticket = nil;
    [_cover leaveOver:0];
}

- (void)leftApp {
    [self stop];
    [_done removeAllObjects];
    [_unanswered removeAllObjects];
    _lost = NO;
}

- (void)noteView:(UIView *)view reader:(SGRRestingReader *)reader entered:(BOOL)entered {
    [_views setObject:reader forKey:view];
    if (view == _view) [self checkAlbum];
    if (entered) {
        _shown = 0;
        _lost = NO;
    }
    [self rested];
}

- (SGRRestingCover *)coverIn:(UIView *)view scrolls:(NSHashTable<UIScrollView *> *)scrolls {
    SGRRestingReader *reader = view.window ? [_views objectForKey:view] : nil;
    UIImageView *picture = reader ? reader.picture(view) : nil;
    UIWindow *window = picture.window;
    if (!window) return nil;
    CGRect page = SGRVisibleRectInWindow(picture);
    CGRect frame = [picture convertRect:picture.bounds toView:window];
    for (UIView *v = picture.superview; v; v = v.superview) {
        if (![v isKindOfClass:UIScrollView.class]) continue;
        UIScrollView *list = (id)v;
        if (list.tracking || list.decelerating) _moved = CACurrentMediaTime();
        page = CGRectIntersection(page, [list convertRect:UIEdgeInsetsInsetRect(list.bounds, list.adjustedContentInset) toView:window]);
        [scrolls addObject:list];
    }
    if (CGRectIsEmpty(page) || !CGRectContainsRect(CGRectInset(page, -0.5, -0.5), frame)) return nil;
    SGRRestingCover *cover = reader.album(view);
    if (!cover.link.length || !cover.artist.length || !cover.title.length || SGAlbumCoverPeekRecord(cover.link)) return nil;
    cover.view = view;
    cover.picture = picture;
    cover.frame = frame;
    return cover;
}

- (void)checkAlbum {
    SGRMovingCover *cover = _cover;
    if (!cover) return;
    SGRRestingCover *now = [self coverIn:_view scrolls:nil];
    if (now.picture != cover.superview || ![now.link isEqual:_link]) [cover leaveOver:0];
}

- (void)ended:(NSNotification *)note {
    SGRMovingCover *cover = _cover;
    if (cover && note.object == cover) {
        SGRObserveImageForKey((id)cover.superview, &kPicture, nil);
        if (!cover.ranOut && (cover.window || _movesOnNextPage) && cover.played > 0 && cover.played < kSeenSeconds) {
            [_done removeObject:_link];
            if (_shown) _shown--;
        }
        _cover = nil;
        _view = nil;
    }
    [self rested];
}

- (void)rested {
    if (_waiting || _ticket || !_wifi || _shown >= kCoversPerRest || ![self enabled]) return;
    _waiting = YES;
    [self lookAfter:kRestSeconds];
}

- (void)lookAfter:(NSTimeInterval)delay {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSTimeInterval left = self->_moved + kRestSeconds - CACurrentMediaTime();
        if (left > 0) { [self lookAfter:left]; return; }
        self->_waiting = NO;
        [self look];
    });
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &kOffset) {
        [super observeValueForKeyPath:key ofObject:object change:change context:context];
        return;
    }
    if (![change[NSKeyValueChangeOldKey] isEqual:change[NSKeyValueChangeNewKey]]) [self moved];
}

- (void)moved {
    _moved = CACurrentMediaTime();
    _shown = 0;
    _lost = NO;
    [_ticket cancel];
    _ticket = nil;
    if (_cover && _cover.played < kSeenSeconds) [_done removeObject:_link];
    [_cover leaveOver:kScrollFadeSeconds];
    [self rested];
}

- (void)look {
    if (_ticket || SGRMovingCover.playing || !_wifi || _shown >= kCoversPerRest || ![self enabled]) return;
    NSMutableArray<SGRRestingCover *> *covers = [NSMutableArray array];
    NSHashTable *scrolls = [NSHashTable weakObjectsHashTable];
    for (UIView *view in _views.keyEnumerator.allObjects) {
        if (![SGRMovingCover mayPlayIn:view]) continue;
        SGRRestingCover *cover = [self coverIn:view scrolls:scrolls];
        if (cover && ![_done containsObject:cover.link]) [covers addObject:cover];
    }
    [self bindScrolls:scrolls];
    if (CACurrentMediaTime() - _moved < kRestSeconds) { [self rested]; return; }
    NSOrderedSet<NSString *> *unanswered = _unanswered;
    [covers sortUsingComparator:^NSComparisonResult(SGRRestingCover *a, SGRRestingCover *b) {
        NSInteger turnA = [unanswered containsObject:a.link] ? (NSInteger)[unanswered indexOfObject:a.link] : -1;
        NSInteger turnB = [unanswered containsObject:b.link] ? (NSInteger)[unanswered indexOfObject:b.link] : -1;
        if (turnA != turnB) return turnA < turnB ? NSOrderedAscending : NSOrderedDescending;
        if (a.frame.size.width != b.frame.size.width) return a.frame.size.width > b.frame.size.width ? NSOrderedAscending : NSOrderedDescending;
        if (a.frame.origin.y != b.frame.origin.y) return a.frame.origin.y < b.frame.origin.y ? NSOrderedAscending : NSOrderedDescending;
        if (a.frame.origin.x == b.frame.origin.x) return NSOrderedSame;
        BOOL rtl = a.picture.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        return (a.frame.origin.x < b.frame.origin.x) != rtl ? NSOrderedAscending : NSOrderedDescending;
    }];
    SGRRestingCover *next = covers.firstObject;
    if (!next || (_lost && [_unanswered containsObject:next.link])) return;
    NSString *link = next.link;
    __weak UIView *view = next.view;
    _ticket = SGMotionSmallCover(next.artist, next.title, ^(NSURL *file, BOOL answered) {
        self->_ticket = nil;
        [self->_unanswered removeObject:link];
        if (!file) {
            if (answered) [self->_done addObject:link];
            else {
                self->_lost = YES;
                [self->_unanswered addObject:link];
            }
            [self look];
            return;
        }
        if (!self->_wifi || ![self enabled] || SGRMovingCover.playing) return;
        SGRRestingCover *now = [self coverIn:view scrolls:nil];
        if (![now.link isEqual:link] || CACurrentMediaTime() - self->_moved < kRestSeconds) { [self rested]; return; }
        self->_cover = [SGRMovingCover play:file over:now.picture];
        if (!self->_cover) return;
        [self->_done addObject:link];
        self->_shown++;
        self->_link = link;
        self->_movesOnNextPage = now.movesOnNextPage;
        self->_view = view;
        SGRObserveImageForKey(now.picture, &kPicture, ^(UIImageView *changed) { [self checkAlbum]; });
    });
}
@end

static SGRRest *sg_rest;

void SGRRestingCoverNote(UIView *view, BOOL entered, SGRRestingPicture picture, SGRRestingAlbum album) {
    if (!SGFlag(SGRKeyRestingCovers, NO)) return;
    if (!sg_rest) sg_rest = [SGRRest new];
    SGRRestingReader *reader = [SGRRestingReader new];
    reader.picture = picture;
    reader.album = album;
    [sg_rest noteView:view reader:reader entered:entered];
}

void SGRRestingCoversMoved(void) { [sg_rest moved]; }
