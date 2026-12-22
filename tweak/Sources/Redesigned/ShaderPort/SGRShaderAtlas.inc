// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
@interface SGRShaderAtlas : NSObject
@property (nonatomic, strong) SGPortLine *texture;
@property (nonatomic, weak) SGKaraokeLine *line;
@property (nonatomic, copy) NSArray<SGPortWord *> *words;
@property (nonatomic) CGSize size;
@property (nonatomic) CGRect presentedRect;
@property (nonatomic) CGFloat em, scale;
@property (nonatomic) BOOL estimate, failed;
@property (nonatomic) NSUInteger layout;
@end
@implementation SGRShaderAtlas
@end

@interface SGRShaderLyricsState : NSObject
@property (nonatomic, strong) SGPortShader *shader;
@property (nonatomic, weak) UIView *page;
@property (nonatomic, strong) NSMapTable<UIView *, SGRShaderAtlas *> *atlases;
@property (nonatomic) NSUInteger layout;
@property (nonatomic, strong) NSMapTable<UIView *, CALayer *> *hidden;
@property (nonatomic) BOOL paused, browsing;
@property (nonatomic) NSUInteger shownCount;
@end
@implementation SGRShaderLyricsState
@end

static CGRect wordBox(UIView *view) {
    CGSize size = view.bounds.size;
    return CGRectMake(view.center.x - size.width / 2, view.center.y - size.height / 2, size.width, size.height);
}

@interface NSObject (SGRShaderWordModel)
- (SGKaraokeWord *)word;
@end

static SGKaraokeWord *wordModelFor(UIView *view, NSArray<SGKaraokeWord *> *fallback, NSUInteger index) {
    if ([view respondsToSelector:@selector(word)]) {
        id value = [(id)view word];
        if ([value isKindOfClass:SGKaraokeWord.class]) return value;
    }
    return index < fallback.count ? fallback[index] : nil;
}

static BOOL matchesLayout(SGRShaderAtlas *entry, NSArray<UIView *> *views, SGKaraokeLine *line) {
    BOOL hasModels = [views.firstObject respondsToSelector:@selector(word)];
    if (entry.words.count != views.count || (!hasModels && views.count != line.words.count)) return NO;
    for (NSUInteger i = 0; i < views.count; i++) {
        SGKaraokeWord *source = wordModelFor(views[i], line.words, i);
        if (!source || !CGRectEqualToRect(entry.words[i].bounds, wordBox(views[i])) ||
            ![entry.words[i].text isEqual:source.text]) return NO;
    }
    return YES;
}

static void prepareAtlas(SGRShaderLyricsState *state, UIView *row, NSArray<UIView *> *views,
                         SGKaraokeLine *line, id<MTLDevice> device, CGFloat em, CGFloat scale, BOOL estimate) {
    SGRShaderAtlas *entry = [SGRShaderAtlas new];
    entry.line = line;
    entry.size = row.bounds.size;
    entry.em = em;
    entry.scale = scale;
    entry.estimate = estimate;
    entry.layout = state.layout;
    entry.failed = YES;
    [state.atlases setObject:entry forKey:row];
    BOOL hasModels = [views.firstObject respondsToSelector:@selector(word)];
    if (CGRectIsEmpty(row.bounds) || em <= 0 || !views.count || (!hasModels && views.count != line.words.count) || views.count > 255) return;
    BOOL rtl = SGRKaraokeReadsRightToLeft(SGKaraokeLineText(line));
    BOOL timed = line.timing == SGKaraokeTimingWords || (line.timing == SGKaraokeTimingLine && estimate);
    NSMutableArray<SGPortWord *> *words = [NSMutableArray arrayWithCapacity:views.count];
    for (NSUInteger index = 0; index < views.count; index++) {
        UIView *view = views[index];
        SGKaraokeWord *source = wordModelFor(view, line.words, index);
        if (!source) return;
        SGPortWord *word = [SGPortWord new];
        word.text = source.text;
        word.bounds = wordBox(view);
        if (CGRectIsEmpty(word.bounds) && source.text.length) return;
        word.start = timed ? (source.start - line.start) * .001 : 0;
        word.end = timed ? (source.end - line.start) * .001 : 0;
        word.flags = (source.joined ? 1 : 0) | (line.timing == SGKaraokeTimingLine ? 2 : 0) |
                     (rtl ? 4 : 0) | (line.timing == SGKaraokeTimingNone ? 8 : 0);
        [words addObject:word];
    }
    CGSize size = row.bounds.size;
    entry.failed = NO;
    entry.words = words;
    NSDictionary *manifest = state.shader.manifest;
    __weak UIView *owner = row;
    __weak SGRShaderLyricsState *cache = state;
    __weak SGRShaderAtlas *request = entry;
    static NSOperationQueue *atlasQueue;
    if (!atlasQueue) {
        atlasQueue = [NSOperationQueue new];
        atlasQueue.maxConcurrentOperationCount = 2;
        atlasQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    }
    [atlasQueue addOperationWithBlock:^{
        if (!owner || !cache || !request) return;
        SGPortLine *atlas = [[SGPortLine alloc] initWithDevice:device words:words size:size em:em scale:scale manifest:manifest];
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *view = owner;
            SGRShaderAtlas *current = request;
            // A newer layout or pick may have replaced this request in flight.
            if (!view || !current || [cache.atlases objectForKey:view] != current) return;
            current.failed = !atlas;
            current.texture = atlas;
            if (atlas) SGPortLyricsChanged(cache.page);
        });
    }];
}
