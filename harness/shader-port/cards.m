// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
// Same parser, document and isolated-world script as iOS, with a synthetic song.
#import <WebKit/WebKit.h>
#import "Shared/ShaderPort/SGShaderPortStore.m"
#import "Shared/ShaderPort/SGPortCard.h"

static void waitFor(BOOL *done) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!*done && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    CHECK(*done);
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 2) return 2;
    [NSApplication sharedApplication];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.defaultWebpagePreferences.allowsContentJavaScript = NO;
    WKWebView *web = [[WKWebView alloc] initWithFrame:NSMakeRect(0,0,480,640) configuration:config];
    [web loadHTMLString:SGCardDocument baseURL:nil];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while (web.loading && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    NSMutableDictionary *library = [NSMutableDictionary dictionary];
    collect([NSURL fileURLWithPath:@(argv[1])], NO, library);
    CHECK(library.count);
    NSImage *art = [NSImage imageWithSize:NSMakeSize(64,64) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.orangeColor setFill]; NSRectFill(rect);
        [NSColor.blueColor setFill]; NSRectFill(NSMakeRect(0,0,32,32));
        return YES;
    }];
    NSData *jpeg = [[NSBitmapImageRep imageRepWithData:art.TIFFRepresentation] representationUsingType:NSBitmapImageFileTypeJPEG properties:@{}];
    NSMutableSet *unique = [NSMutableSet set];
    for (SGPortShader *shader in library.allValues) @autoreleasepool {
        NSDictionary *s = shader.lockStyle;
        CHECK(s && !shader.problem && shader.spot == SGShaderPortSpotLockScreen);
        NSDictionary *setup = @{@"css":s[@"css"],@"cover":[jpeg base64EncodedStringWithOptions:0],
            @"template":[s[@"template"] isKindOfClass:NSString.class] ? s[@"template"] : SGCardTemplate};
        for (NSString *kind in @[@"line",@"intro"]) {
            BOOL line = [kind isEqual:@"line"];
            NSDictionary *d = @{@"kind":kind,@"index":line ? @4 : @0,@"count":@15,@"lang":@"en",@"dir":@"auto",
                @"artist":@"Test & Co.",@"title":@"Song <title>",@"album":@"Record", @"line":line ? @"You & <I> sing" : @"",
                @"translation":line ? @"Translation" : @"",@"time":@"1:05",@"prev":line ? @"Before" : @"",@"next":@"After",
                @"prevTime":@"1:01",@"nextTime":@"1:09"};
            __block BOOL done = NO;
            [web callAsyncJavaScript:SGCardDraw arguments:@{@"setup":line ? setup : NSNull.null,@"d":d}
                inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id height,NSError *error) {
                if (error) NSLog(@"%@ %@",shader.name,error);
                CHECK(!error && [height integerValue] == 640);
                WKSnapshotConfiguration *snapshot = [WKSnapshotConfiguration new];
                snapshot.snapshotWidth = @480;
                [web takeSnapshotWithConfiguration:snapshot completionHandler:^(NSImage *image,NSError *failure) {
                    CHECK(!failure && image.size.width == 480);
                    if (line) [unique addObject:image.TIFFRepresentation];
                    done = YES;
                }];
            }];
            waitFor(&done);
        }
    }
    NSLog(@"%lu styles, %lu distinct line snapshots",library.count,unique.count);
    return library.count == unique.count ? 0 : 1;
} }
