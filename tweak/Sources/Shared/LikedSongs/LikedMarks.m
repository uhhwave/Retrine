#import "LikedMarks.h"
#import "Settings/SGLikedColor.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

@interface SGLikedTracks : NSObject
+ (NSArray *)playlistRowsIn:(id)controller source:(id)source filtered:(BOOL)filtered;
@end

NSString *SGLikedValidTrack(NSString *uri) {
    uri = SGSongMenuCanonicalURI(uri);
    return SGSpotifyValidURI(uri, @"track") ? uri : nil;
}

NSArray<NSString *> *SGLikedPlaylistURIs(UICollectionView *list, id controller, NSArray<NSString *> *visible) {
    BOOL filtered = [list.accessibilityIdentifier isEqual:SGLikedSearchListID];
    NSArray *urls = [SGLikedTracks playlistRowsIn:controller source:list.dataSource filtered:filtered];
    NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
    for (id url in urls) {
        if (![url isKindOfClass:NSURL.class]) continue;
        NSString *uri = SGLikedValidTrack([url absoluteString]);
        if (uri) [tracks addObject:uri];
    }
    // Headers and recommendations occupy presentation slots, not playlist track indices.
    NSUInteger slots = 0;
    for (NSInteger section = 0; section < list.numberOfSections; section++)
        slots += [list numberOfItemsInSection:section];
    if (!tracks.count || tracks.count > slots) return nil;
    for (NSString *uri in visible) if (![tracks containsObject:uri]) return nil;
    return tracks.array;
}

@interface SGLikedMark () <SGEffectiveAccentConsumer>
@end

@implementation SGLikedMark {
    SGAccentReader _effective;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.isAccessibilityElement = YES;
    _indicator = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"circle"]
                                  highlightedImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    _indicator.clipsToBounds = YES;
    [self addSubview:_indicator];
    [NSNotificationCenter.defaultCenter postNotificationName:SGEffectiveAccentRequested object:self];
    return self;
}
- (void)observeAccent:(SGAccentReader)reader notification:(NSNotificationName)notification {
    _effective = reader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accentChanged:) name:notification object:nil];
}
- (void)accentChanged:(NSNotification *)note {
    if (self.selected && SGLikedCustomRGB() < 0) [self bind:self.uri selected:YES];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = 26, margin = 16;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _indicator.frame = CGRectMake(rtl ? margin : self.bounds.size.width - side - margin,
                                  (self.bounds.size.height - side) / 2, side, side);
    _indicator.layer.cornerRadius = side / 2;
}
- (void)bind:(NSString *)uri selected:(BOOL)selected {
    _uri = [uri copy];
    self.hidden = !uri;
    self.selected = selected && uri;
    _indicator.highlighted = self.selected;
    UIColor *color = self.selected ? SGLikedColor(_effective) : UIColor.whiteColor;
    _indicator.tintColor = color;
    CGFloat red = 0, green = 0, blue = 0;
    [color getRed:&red green:&green blue:&blue alpha:nil];
    BOOL dark = 0.299 * red + 0.587 * green + 0.114 * blue < 0.45;
    _indicator.backgroundColor = dark ? UIColor.whiteColor : UIColor.blackColor;
    UIColor *highlight = dark ? [UIColor colorWithRed:(1 + red) / 2 green:(1 + green) / 2 blue:(1 + blue) / 2 alpha:1] : color;
    self.backgroundColor = self.selected ? [highlight colorWithAlphaComponent:0.18] : UIColor.clearColor;
    self.accessibilityTraits = UIAccessibilityTraitButton | (self.selected ? UIAccessibilityTraitSelected : 0);
    if (!uri) self.accessibilityLabel = nil;
}
@end

@implementation SGLikedMarks {
    UILongPressGestureRecognizer *_press;
    NSIndexPath *_anchor, *_last;
    NSOrderedSet<NSString *> *_original;
    SGLikedRows *_rangeRows;
    NSArray<NSIndexPath *> *_paths;
}
- (instancetype)initWithList:(UIScrollView *)list {
    if (!(self = [super init])) return nil;
    _selected = [NSMutableOrderedSet orderedSet];
    _press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    _press.delegate = self;
    [list addGestureRecognizer:_press];
    return self;
}
- (void)detach {
    [_press.view removeGestureRecognizer:_press];
}
- (void)restrictTo:(NSSet<NSString *> *)available {
    if (_anchor) {
        _press.enabled = NO;
        _press.enabled = YES;
    }
    [_selected intersectSet:available];
    self.changed();
}
- (BOOL)allSelected:(NSArray<NSString *> *)uris {
    for (NSString *uri in uris) if (![_selected containsObject:uri]) return NO;
    return uris.count > 0;
}
- (void)selectAll:(NSArray<NSString *> *)uris {
    [_selected addObjectsFromArray:uris];
    self.changed();
}
- (void)deselectAll {
    [_selected removeAllObjects];
    self.changed();
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    return [touch.view isKindOfClass:SGLikedMark.class];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:UILongPressGestureRecognizer.class];
}
- (void)drag:(UILongPressGestureRecognizer *)press {
    UIScrollView *list = (id)press.view;
    CGPoint point = [press locationInView:list];
    NSIndexPath *path = [list isKindOfClass:UITableView.class] ? [(UITableView *)list indexPathForRowAtPoint:point]
                                                             : [(UICollectionView *)list indexPathForItemAtPoint:point];
    if (press.state == UIGestureRecognizerStateBegan) {
        _rangeRows = self.rows();
        if (path && _rangeRows[path]) {
            _anchor = path;
            _paths = [_rangeRows.allKeys sortedArrayUsingSelector:@selector(compare:)];
            _original = [_selected copy];
        }
    }
    if (_anchor && path && _rangeRows[path] && ![_last isEqual:path] &&
        (press.state == UIGestureRecognizerStateBegan || press.state == UIGestureRecognizerStateChanged ||
         press.state == UIGestureRecognizerStateEnded)) {
        _last = path;
        BOOL forward = [_anchor compare:path] != NSOrderedDescending;
        NSIndexPath *start = forward ? _anchor : path, *end = forward ? path : _anchor;
        BOOL remove = [_original containsObject:_rangeRows[_anchor]];
        _selected = [_original mutableCopy];
        for (NSIndexPath *row in _paths) {
            if ([row compare:start] == NSOrderedAscending || [row compare:end] == NSOrderedDescending) continue;
            if (remove) [_selected removeObject:_rangeRows[row]];
            else [_selected addObject:_rangeRows[row]];
        }
        self.changed();
    }
    if (press.state == UIGestureRecognizerStateCancelled && _original) {
        _selected = [_original mutableCopy];
        self.changed();
    }
    if (press.state == UIGestureRecognizerStateEnded || press.state == UIGestureRecognizerStateCancelled) {
        _original = nil;
        _anchor = _last = nil;
        _rangeRows = nil;
        _paths = nil;
    }
}
@end
