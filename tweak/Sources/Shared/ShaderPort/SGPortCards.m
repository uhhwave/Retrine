// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGPortCards.h"
#import "SGPortPerformance.h"
#import "SGPortCard.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Core/SGCore.h"
#import <WebKit/WebKit.h>

// WebKit can be suspended while locked. Prepare the playing track in the foreground,
// current cue first, keeping only compressed images and a single reusable document.
@interface SGPortCards : NSObject <WKNavigationDelegate>
@property SGPortShader *pick;
@property NSArray<SGKaraokeLine *> *lines;
@property UIImage *cover;
@property WKWebView *web;
@property NSDictionary *setup, *meta;
@property NSMutableDictionary<NSNumber *, NSData *> *images;
@property NSMutableOrderedSet<NSNumber *> *pending;
@property (copy) void (^refresh)(BOOL);
@property NSInteger current;
@property NSUInteger bytes;
@property BOOL ready, busy, exhausted;
- (void)draw;
@end

static SGPortCards *cards;
static const NSUInteger cardBudget = 24 * 1024 * 1024;

BOOL SGPortHasCachedCards(void) { return cards.images.count > 0; }

static BOOL canPrepare(SGPortShader *pick) {
    return SGPortUsesWebLayout(pick) && !SGCloverPaused() &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

void SGPortCardsReset(void) {
    cards.pick.clipStatus = nil;
    cards.web.navigationDelegate = nil;
    [cards.web stopLoading];
    cards = nil;
}

static NSDictionary *setupFor(NSDictionary *style, UIImage *image) {
    NSMutableString *css = [NSMutableString string];
    NSArray *fonts = style[@"fonts"];
    if ([fonts isKindOfClass:NSArray.class] && fonts.count) {
        for (NSURL *url in SGShaderPortFontFiles()) {
            NSString *file = url.lastPathComponent.stringByDeletingPathExtension.lowercaseString;
            for (NSString *family in fonts) {
                if (![family isKindOfClass:NSString.class] || !family.length ||
                    ![[file componentsSeparatedByString:@"-"].firstObject isEqual:[family.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""]]) continue;
                NSData *font = [NSData dataWithContentsOfURL:url];
                if (!font.length) continue;
                [css appendFormat:@"@font-face{font-family:'%@';font-weight:%@;font-style:%@;src:url(data:font/ttf;base64,%@)}",
                    family, [file containsString:@"bold"] ? @"700" : [file containsString:@"regular"] ? @"400" : @"100 900",
                    [file containsString:@"italic"] ? @"italic" : @"normal", [font base64EncodedStringWithOptions:0]];
                break;
            }
        }
    }
    [css appendString:style[@"css"]];
    NSString *markup = [style[@"template"] isKindOfClass:NSString.class] ? style[@"template"] : nil;
    return @{@"css":css, @"template":markup.length ? markup : SGCardTemplate,
             @"cover":image ? [UIImageJPEGRepresentation(image,.87) base64EncodedStringWithOptions:0] ?: @"" : @""};
}

static NSString *stamp(SGKaraokeLine *line) {
    if (!line) return @"";
    long seconds = MAX(0,line.start/1000);
    return [NSString stringWithFormat:@"%ld:%02ld",seconds/60,seconds%60];
}

@implementation SGPortCards
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    self.ready = YES;
    [self draw];
}

- (void)failed:(NSError *)error {
    if (cards != self) return;
    _busy = NO;
    SGPortCardsReset();
    _pick.clipStatus = SGL(@"clover.lock.unavailable", @"Card unavailable");
    SGLog(@"shader port: card %@ failed: %@", _pick.name, error.localizedDescription);
    _web = nil;
    _ready = NO;
    if (!_images[@(_current)]) _refresh(NO);
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web { [self failed:nil]; }
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }

- (void)draw {
    if (cards != self || !_ready || _busy || !canPrepare(_pick)) return;
    if (!_pending.count || _exhausted) {
        _pick.clipStatus = _exhausted ? SGL(@"clover.lock.partial", @"Partial cache") : SGL(@"clover.lock.cards", @"Cards ready");
        _web = nil;
        _ready = NO;
        if (!_images[@(_current)]) _refresh(NO);
        return;
    }
    if (_pending.firstObject.integerValue != _current && (SGPlayerState().isPaused || !SGPlayerState().isPlaying ||
        NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateFair)) return;
    _busy = YES;
    NSNumber *key = _pending.firstObject;
    [_pending removeObjectAtIndex:0];
    NSInteger n = key.integerValue, i = n < 0 ? -n-2 : n;
    SGKaraokeLine *line = n >= 0 ? _lines[i] : nil;
    SGKaraokeLine *prev = i > 0 || (n < 0 && i == 0) ? _lines[line ? i-1 : i] : nil;
    SGKaraokeLine *next = i+1 < (NSInteger)_lines.count ? _lines[i+1] : nil;
    NSMutableDictionary *d = _meta.mutableCopy;
    [d addEntriesFromDictionary:@{@"index":@(i+1),@"count":@(_lines.count),
        @"kind":line ? @"line" : i < 0 ? @"intro" : next ? @"gap" : @"outro",
        @"line":line ? SGKaraokeLineText(line) ?: @"" : @"",
        @"prev":prev ? SGKaraokeLineText(prev) ?: @"" : @"", @"next":next ? SGKaraokeLineText(next) ?: @"" : @"",
        @"translation":line.translation ?: @"", @"time":stamp(line),@"prevTime":stamp(prev),@"nextTime":stamp(next)}];
    __weak SGPortCards *weak = self;
    [_web callAsyncJavaScript:SGCardDraw arguments:@{@"setup":_setup ?: NSNull.null,@"d":d}
        inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id height,NSError *error) {
        SGPortCards *job = weak;
        if (!job || job != cards) return;
        if (error || [height integerValue] <= 0) { [job failed:error]; return; }
        job.setup = nil;
        if (!canPrepare(job.pick)) {
            job.busy = NO;
            [job.pending insertObject:key atIndex:0];
            return;
        }
        WKSnapshotConfiguration *config = [WKSnapshotConfiguration new];
        config.snapshotWidth = @(480 / MAX(1,job.web.traitCollection.displayScale));
        [job.web takeSnapshotWithConfiguration:config completionHandler:^(UIImage *image,NSError *failure) {
            if (job != cards) return;
            if (!image) { [job failed:failure]; return; }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
                NSData *jpeg = UIImageJPEGRepresentation(image,.9);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (job != cards) return;
                    if (!jpeg) { [job failed:nil]; return; }
                    job.busy = NO;
                    if (jpeg.length > cardBudget - job.bytes) job.exhausted = YES;
                    else {
                        job.images[key] = jpeg;
                        job.bytes += jpeg.length;
                        if (job.bytes == cardBudget && job.pending.count) job.exhausted = YES;
                        if (job.current == n) job.refresh(YES);
                    }
                    [job draw];
                });
            });
        }];
    }];
}
@end

NSData *SGPortCardFor(SGPortShader *pick, NSArray<SGKaraokeLine *> *lines, UIImage *cover,
                      NSInteger index, BOOL resting, void (^refresh)(BOOL)) {
    if (!SGPortUsesWebLayout(pick) || !lines.count) { SGPortCardsReset(); return nil; }
    NSInteger key = resting ? -index-2 : index;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
        return cards.pick == pick && cards.lines == lines ? cards.images[@(key)] : nil;
    if (cards.pick != pick || cards.lines != lines || cards.cover != cover) {
        SGPortCardsReset();
        SGPortCards *job = cards = [SGPortCards new];
        job.pick = pick;
        job.lines = lines;
        job.cover = cover;
        job.refresh = refresh;
        job.images = [NSMutableDictionary dictionary];
        job.pending = [NSMutableOrderedSet orderedSetWithObject:@(key)];
        SPTPlayerTrack *track = SGPlayerState().track;
        job.meta = @{@"title":track.trackTitle ?: @"", @"artist":track.artistName ?: @"",
                     @"album":[track.metadata[@"album_title"] description] ?: @"", @"dir":@"auto",
                     @"lang":NSLocale.preferredLanguages.firstObject ?: @"en"};
        for (NSInteger j=0; j<(NSInteger)lines.count; j++) {
            NSInteger i = (MAX(0,index)+j)%lines.count;
            [job.pending addObject:@(i)];
            if (i+1 == lines.count || lines[i+1].start > SGKaraokeSungEnd(lines[i])+2*SGKaraokeBreakMs)
                [job.pending addObject:@(-i-2)];
        }
        [job.pending addObject:@(-1)];
        pick.clipStatus = SGL(@"clover.lock.preparing_cards", @"Preparing cards");
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            NSDictionary *setup = setupFor(pick.lockStyle,cover);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (job != cards) return;
                if (!canPrepare(pick)) { SGPortCardsReset(); return; }
                job.setup = setup;
                WKWebViewConfiguration *config = [WKWebViewConfiguration new];
                config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
                config.defaultWebpagePreferences.allowsContentJavaScript = NO;
                job.web = [[WKWebView alloc] initWithFrame:CGRectMake(0,0,480,640) configuration:config];
                job.web.navigationDelegate = job;
                [job.web loadHTMLString:SGCardDocument baseURL:nil];
            });
        });
    }
    cards.current = key;
    if (cards.exhausted && !cards.images[@(key)]) { refresh(NO); return nil; }
    NSUInteger position = [cards.pending indexOfObject:@(key)];
    if (position != NSNotFound && position) [cards.pending moveObjectsAtIndexes:[NSIndexSet indexSetWithIndex:position] toIndex:0];
    [cards draw];
    return cards.images[@(key)];
}
