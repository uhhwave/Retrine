#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/AnimatedArtwork/SGMotionClip.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Player/Player.h"
#import "ArtistArtwork.h"
#import "Artist.h"

void SGRArtistCollectTitles(UIView *root, NSMutableArray<NSString *> *releases, NSMutableArray<NSString *> *tracks) {
    static NSRegularExpression *year, *plays;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        year = [NSRegularExpression regularExpressionWithPattern:@"(?<![0-9])[0-9]{4}(?![0-9])" options:0 error:nil];
        plays = [NSRegularExpression regularExpressionWithPattern:@"^\\s*\\p{Nd}+(?:[,.٫٬’'\\p{Zs}]\\p{Nd}+)*\\s*$" options:0 error:nil];
    });
    SGForEachView(root, ^(UIView *row) {
        if ([row conformsToProtocol:@protocol(SGRArtistReleaseTitles)])
            [releases addObjectsFromArray:[(id<SGRArtistReleaseTitles>)row sgr_releaseTitles]];
        if (![row.accessibilityIdentifier isEqual:@"Components.UI.RetrievalRowElementUI_Loaded"]) return;
        NSString *subtitle = SGRFirstLabelText(SGRFindByIdentifier(row, @"RetrievalRowElementUI.Subtitle.Label", NULL));
        if (!subtitle.length) return;
        NSRange range = NSMakeRange(0, subtitle.length);
        BOOL trackControl = SGRFindByIdentifier(row, @"Components.UI.AddToButton", NULL) ||
                            SGRFindByIdentifier(row, @"Components.UI.HiddenUndoButton", NULL);
        BOOL track = [plays firstMatchInString:subtitle options:0 range:range] &&
                     (trackControl || SGRFindByIdentifier(row, @"Components.UI.PlayIndicator", NULL));
        if (!track && (trackControl || ![year firstMatchInString:subtitle options:0 range:range])) return;
        NSString *title = SGRArtistRowTitle(row);
        if (title.length) [(track ? tracks : releases) addObject:title];
    });
}

NSString *SGRArtistRowTitle(UIView *row) {
    UIView *titleView = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title", NULL);
    if (!titleView) {
        __block UIView *found = nil;
        SGForEachView(row, ^(UIView *view) {
            if (!found && [NSStringFromClass(view.class) containsString:@"TitleView"]) found = view;
        });
        titleView = found;
    }
    return SGRFirstLabelText(titleView);
}

@implementation SGRArtistArtworkRequest {
    NSString *_identity;
    NSMutableSet<NSString *> *_releases, *_tracks;
    BOOL _attempted, _finished, _deliveryPending;
    UIImage *_photo;
    NSURL *_file;
    NSUInteger _generation;
    NSUInteger _attemptedReleaseCount, _attemptedTrackCount;
    NSMutableSet<NSString *> *_diagnostics;
}
- (BOOL)needsEvidenceForIdentity:(NSString *)identity {
    return identity.length && (![_identity isEqual:identity] || !_finished);
}
- (void)applyPendingResultForIdentity:(NSString *)identity apply:(void (^)(UIImage *, NSURL *))apply {
    if (!_deliveryPending || ![_identity isEqual:identity]) return;
    _deliveryPending = NO;
    apply(_photo, _file);
}
- (void)updateIdentity:(NSString *)identity name:(NSString *)name titles:(NSArray<NSString *> *)titles tracks:(NSArray<NSString *> *)tracks
                 photo:(BOOL)photo motion:(BOOL)motion currentIdentity:(NSString *(^)(void))currentIdentity
                 apply:(void (^)(UIImage *, NSURL *))apply {
    if (![_identity isEqual:identity]) {
        _identity = [identity copy];
        _releases = [NSMutableSet set];
        _tracks = [NSMutableSet set];
        _attempted = _finished = _deliveryPending = NO;
        _photo = nil;
        _file = nil;
        _generation++;
        _attemptedReleaseCount = _attemptedTrackCount = 0;
        _diagnostics = nil;
    }
    [self applyPendingResultForIdentity:identity apply:apply];
    [_releases addObjectsFromArray:titles];
    [_tracks addObjectsFromArray:tracks];
    // Metadata may be re-matched when evidence grows. Once assets were attempted
    // (including failures), scrolling cannot retry them.
    if (_attempted) return;
    BOOL matched = SGMotionArtistHasMatch(identity, name);
    BOOL releasesReady = _releases.count >= 2 && _releases.count > _attemptedReleaseCount;
    BOOL tracksReady = _tracks.count >= 2 && _tracks.count > _attemptedTrackCount;
    NSString *evidenceStage = [NSString stringWithFormat:@"releases=%lu tracks=%lu", (unsigned long)_releases.count, (unsigned long)_tracks.count];
    if (SGLogFirst(&_diagnostics, evidenceStage))
        SGLog(@"artist artwork: %@: %@; %@", name, evidenceStage, matched ? @"matched page" : releasesReady ? @"check releases" : tracksReady ? @"check top songs" : @"wait for more evidence");
    NSUInteger generation = _generation;
    if (!identity.length || !name.length || (!matched && !releasesReady && !tracksReady) || (!photo && !motion)) return;
    _attempted = YES;
    if (releasesReady) _attemptedReleaseCount = _releases.count;
    else _attemptedTrackCount = _tracks.count;
    NSArray *evidence = (releasesReady ? _releases : _tracks).allObjects;
    __weak SGRArtistArtworkRequest *weakSelf = self;
    BOOL byTrack = !matched && !releasesReady;
    SGMotionArtistArtwork(identity, name, evidence, byTrack, SGMotionPixels(), photo, motion, ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
        SGRArtistArtworkRequest *owner = weakSelf;
        if (!owner || owner->_finished || owner->_generation != generation) return;
        NSString *liveIdentity = currentIdentity();
        if (liveIdentity.length && ![liveIdentity isEqual:identity]) return;
        BOOL tracksFailed = byTrack && outcome == SGMotionArtistArtworkMetadataFailed && !image && !file;
        if (outcome == SGMotionArtistArtworkNeedsEvidence || tracksFailed) {
            owner->_attempted = NO;
            if (tracksFailed) owner->_attemptedTrackCount = NSUIntegerMax;
            SGLog(@"artist artwork: %@: %@", name, tracksFailed ? @"top songs unavailable; wait for releases" : @"wait for more evidence");
            // Rows may have arrived while metadata was in flight. The count guard
            // ensures unchanged evidence does not schedule another match.
            if (liveIdentity.length)
                [owner updateIdentity:identity name:name titles:@[] tracks:@[] photo:photo motion:motion currentIdentity:currentIdentity apply:apply];
            return;
        }
        owner->_finished = outcome != SGMotionArtistArtworkPartial;
        owner->_photo = image;
        owner->_file = file;
        owner->_deliveryPending = outcome == SGMotionArtistArtworkFinished || image || file;
        if (outcome == SGMotionArtistArtworkMetadataFailed) {
            SGLog(@"artist artwork: %@: metadata failed; retry on next page open", name);
        } else if (owner->_finished) {
            SGLog(@"artist artwork: %@: page result photo=%@ motion=%@ (attempt latched)", name,
                image ? @"ready" : @"none", file ? @"ready" : @"none");
        }
        if (liveIdentity.length) [owner applyPendingResultForIdentity:liveIdentity apply:apply];
        else SGLog(@"artist artwork: %@: result retained until identity returns", name);
    });
}
@end

static char kScrollContext;
@implementation SGRArtistMotionView {
    SGRHeaderClip *_clip;
    UIImage *_poster;
    BOOL _shown;
    SGRHeaderPage *_clipPage;
    NSHashTable *_motionScrolls;
    BOOL _resigning, _background;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updatePlayback)
        name:SGRPlayerVisibilityDidChangeNotification object:nil];
    __weak SGRArtistMotionView *weakView = self;
    _clipPage = [[SGRHeaderPage alloc] initWithRefresh:^{ [weakView updatePlayback]; }];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updatePlayback)
        name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    SGRObserveSceneChanges(self, @selector(updatePlayback));
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
        UIApplicationDidEnterBackgroundNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appState:) name:name object:nil];
    for (NSNotificationName name in @[NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
        UIAccessibilityReduceMotionStatusDidChangeNotification,
        UIAccessibilityVideoAutoplayStatusDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateSoon) name:name object:nil];
    return self;
}
- (void)dealloc {
    [_clip invalidate];
    SGRBindViewportScrolls(nil, _motionScrolls, self, &kScrollContext);
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (UIImage *)visiblePoster { return _shown ? _poster : nil; }
- (void)showFile:(NSURL *)file {
    if ([_clip.file isEqual:file]) { [self updatePlayback]; return; }
    [_clip invalidate];
    _clip = nil;
    BOOL withdrewPoster = self.visiblePoster != nil;
    _poster = nil;
    _shown = NO;
    if (withdrewPoster && _posterChanged) _posterChanged();
    if (!file) {
        SGRObserveVisibility(self, nil);
        SGRBindViewportScrolls(nil, _motionScrolls, self, &kScrollContext);
        _motionScrolls = nil;
        return;
    }
    __weak SGRArtistMotionView *weakSelf = self;
    _clip = [[SGRHeaderClip alloc] initWithFile:file appearance:^(BOOL shown, BOOL entrance) {
        SGRArtistMotionView *view = weakSelf;
        if (!view) return;
        view->_shown = shown;
        if (view->_poster && view.posterChanged) view.posterChanged();
        if (!entrance || !view.window || SGRReduceMotion() || SGRArtistField(view).awaitingArtwork) return;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0;
        fade.toValue = @1;
        fade.duration = SGRCrossfade;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [view->_clip.layer addAnimation:fade forKey:@"fade"];
    }];
    [_clip setFrame:self.bounds];
    [self.layer addSublayer:_clip.layer];
    __weak SGRHeaderClip *clip = _clip;
    void (^receive)(UIImage *) = ^(UIImage *poster) {
        SGRArtistMotionView *view = weakSelf;
        if (!view || !clip || view->_clip != clip || !poster) return;
        view->_poster = poster;
        if (view->_shown && view.posterChanged) view.posterChanged();
        else [clip showOpeningFrame:poster];
    };
    if (_posterChanged) SGMotionOpeningPoster(file, ^(UIImage *poster) {
        if (poster) receive(poster);
        else if (clip) SGMotionPoster(file, receive);
    });
    if (!_motionScrolls) {
        _motionScrolls = [NSHashTable weakObjectsHashTable];
        SGRObserveVisibility(self, ^{ [weakSelf motionHierarchyChanged]; });
    }
    [self motionHierarchyChanged];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kScrollContext) { [self updatePlayback]; return; }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)appState:(NSNotification *)note {
    _resigning = ![note.name isEqual:UIApplicationDidBecomeActiveNotification];
    _background = [note.name isEqual:UIApplicationDidEnterBackgroundNotification];
    [self updatePlayback];
}
- (void)updateSoon {
    dispatch_async(dispatch_get_main_queue(), ^{ [self updatePlayback]; });
}
- (void)updatePlayback {
    [_clipPage bindHeader:self];
    if (!_clip) return;
    UIApplicationState state = UIApplication.sharedApplication.applicationState;
    BOOL background = _background || state == UIApplicationStateBackground || SGRSceneBackgrounded(self.window);
    BOOL front = !background && !_resigning && state == UIApplicationStateActive;
    BOOL visible = !background &&
                   [_clipPage visibleInViewport:SGRViewInViewport(self, SGRSettledPlayerRect(self.window))];
    BOOL may = SGMotionHeaderMayPlay(visible, front,
        SGRReduceMotion(), SGRMotionHeldForPowerOrHeat(), UIAccessibilityIsVideoAutoplayEnabled());
    [_clip updateVisible:visible active:front mayPlay:may];
}
- (void)motionHierarchyChanged {
    SGRBindViewportScrolls(self, _motionScrolls, self, &kScrollContext);
    [self updatePlayback];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_clip setFrame:self.bounds];
    [CATransaction commit];
    [self updatePlayback];
}
@end
