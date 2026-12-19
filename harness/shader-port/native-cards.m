// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGPortCardDrawing.h"
#import <ImageIO/ImageIO.h>

static void check(BOOL condition, NSString *message) {
    if (condition) return;
    NSLog(@"FAIL: %@", message);
    exit(1);
}

static CGContextRef bitmap(size_t w, size_t h) {
    // Device-independent: one bitmap pixel per point, no screen or backing scale.
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef g = CGBitmapContextCreate(NULL,w,h,8,0,space,kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return g;
}

static id sampleCover(void) {
    CGContextRef g = bitmap(512,512);
    CGContextSetRGBFillColor(g,.98,.15,.32,1);
    CGContextFillRect(g,CGRectMake(0,256,512,256));
    CGContextSetRGBFillColor(g,.095,.58,.82,1);
    CGContextFillRect(g,CGRectMake(0,0,512,256));
    CGContextSetRGBFillColor(g,1,.75,.22,1);
    CGContextFillEllipseInRect(g,CGRectMake(58,149,366,244));
    CGContextSetRGBFillColor(g,.14,.20,.27,1);
    CGContextFillEllipseInRect(g,CGRectMake(173,184,147,165));
    id image = CFBridgingRelease(CGBitmapContextCreateImage(g));
    CGContextRelease(g);
    return image;
}

static void waitFor(dispatch_semaphore_t done) {
    check(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)) == 0,@"request completed");
}

static id render(SGPortCardDrawing *drawing, NSString *key, SGPortCardCueText *cue, BOOL (^current)(void)) {
    __block id result;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [drawing requestCue:cue identifier:key current:current reply:^(CGImageRef image) {
        result = (__bridge id)image;
        dispatch_semaphore_signal(done);
    }];
    waitFor(done);
    return result;
}

static NSData *pixels(id image) {
    CGImageRef ref = (__bridge CGImageRef)image;
    check(ref && CGImageGetWidth(ref) == 480 && CGImageGetHeight(ref) == 640,@"native card is 480×640");
    check(CGImageGetBytesPerRow(ref) == 480*4,@"RGBA card stride");
    return CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(ref)));
}

static NSUInteger pixel(NSData *bytes, NSUInteger x, NSUInteger y) {
    const unsigned char *p = (const unsigned char *)bytes.bytes + (y*480+x)*4;
    check(p[3] == 255,@"opaque artwork");
    return (p[0] << 16) | (p[1] << 8) | p[2];
}

static SGPortCardCueText *cue(NSString *line, NSString *translation, NSString *next) {
    return [[SGPortCardCueText alloc] initWithLine:line translation:translation next:next
                                       previous:@"Before we started" index:4 count:15 timeMs:65000 nextTimeMs:69000];
}

static void cacheTests(SGPortCardDrawing *drawing, SGPortCardCueText *text) {
    // Queue two requests before either has completed. They must return the
    // same image object, not simply two rasterizations with identical pixels.
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block id first, second;
    [drawing requestCue:text identifier:@"shared" current:nil reply:^(CGImageRef image) {
        first = (__bridge id)image;
        dispatch_semaphore_signal(done);
    }];
    [drawing requestCue:text identifier:@"shared" current:nil reply:^(CGImageRef image) {
        second = (__bridge id)image;
        dispatch_semaphore_signal(done);
    }];
    waitFor(done);
    waitFor(done);
    check(first && first == second, @"simultaneous consumers share the raster");
    check(!render(drawing,@"shared",text,^BOOL { return NO; }),@"stale requests do not receive cached images");
    render(drawing,@"other",text,nil);
    check(render(drawing,@"shared",text,nil) == first,@"previous cue still hits the cache");
    render(drawing,@"third",text,nil);
    render(drawing,@"fourth",text,nil);
    check(render(drawing,@"shared",text,nil) != first,@"two-image bound evicts old cues");
    __block BOOL current = YES;
    SGPortCardDrawing *interrupted = [[SGPortCardDrawing alloc] initWithStyleID:@"unknown"
        cover:^CGImageRef { current = NO; return NULL; } title:@"Stopped" artist:nil album:nil fontsURL:nil];
    check(!render(interrupted,@"interrupted",text,^BOOL { return current; }),
          @"a cue invalidated before completion returns no image");
    check(render(interrupted,@"interrupted",text,nil) != nil,@"stale work does not poison retry");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2 || argc > 3) {
            fprintf(stderr,"usage: native-cards.sh LOCK_SCREEN_FIXTURES [contact-sheet.png]\n");
            return 2;
        }
        NSURL *root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *fonts = [root.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Fonts" isDirectory:YES];
        NSArray *files = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:nil]
                           sortedArrayUsingSelector:@selector(compare:)];
        NSMutableSet *distinct = [NSMutableSet set];
        NSMutableSet *distinctNoCover = [NSMutableSet set];
        id cover = sampleCover();
        NSString *line = @"When the lights go down";
        NSString *translation = @"Quand les lumières s’éteignent";
        NSString *next = @"We keep singing";
        SGPortCardCueText *standard = cue(line,translation,next);
        SGPortCardCueText *changedTranslation = cue(line,@"明かりが消えるとき",next);
        SGPortCardCueText *changedNext = cue(line,translation,@"الأغنية التالية");
        SGPortCardCueText *rest = cue(nil,nil,next);
        SGPortCardCueText *empty = cue(nil,nil,nil);
        NSMutableString *longLine = [NSMutableString string];
        for (NSUInteger i = 0; i < 80; i++) [longLine appendString:@"🎙️The sound goes on — مرحبا — こんにちは — "];
        SGPortCardCueText *longCue = cue(longLine,translation,next);
        check(longCue.line.length <= 384 && [longCue.line hasSuffix:@"…"],@"bounded Unicode cue");
        CGContextRef sheet = argc == 3 ? bitmap(6*144,5*192) : NULL;
        double coldTime = 0, warmTime = 0, cacheTime = 0;
        NSUInteger count = 0, coverOnly = 0;
        for (NSString *file in files) @autoreleasepool {
            if (![file.pathExtension isEqual:@"json"]) continue;
            NSData *data = [NSData dataWithContentsOfURL:[root URLByAppendingPathComponent:file]];
            NSDictionary *style = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil][@"style"];
            NSString *name = style[@"name"];
            __block NSUInteger coverLoads = 0;
            SGPortCardDrawing *drawing = [[SGPortCardDrawing alloc] initWithStyleID:style[@"id"]
                cover:^CGImageRef{ coverLoads++; return CGImageRetain((__bridge CGImageRef)cover); }
                title:@"After Hours" artist:@"Test & Co." album:@"Volume One" fontsURL:fonts];
            check(drawing.hasNativeStyle, [@"mapped fixture: " stringByAppendingString:name]);
            check(coverLoads == 0,@"no artwork decode before the first request");
            double start = NSProcessInfo.processInfo.systemUptime;
            id image = render(drawing,@"line",standard,nil);
            coldTime += NSProcessInfo.processInfo.systemUptime-start;
            NSData *base = pixels(image);
            [distinct addObject:base];
            if (sheet)
                CGContextDrawImage(sheet,CGRectMake((count%6)*144,(4-count/6)*192,144,192),(__bridge CGImageRef)image);
            count++;

            if (drawing.coverOnly) {
                coverOnly++;
                check([name isEqual:@"Fullscreen Cover"] && image == render(drawing,@"rest",rest,nil),
                      @"Fullscreen Cover ignores lyric cues");
                check(pixel(base,10,10) == 0xfa2652 && pixel(base,10,630) == 0x1894d1,
                      @"Fullscreen Cover is upright and not dimmed");
            } else {
                start = NSProcessInfo.processInfo.systemUptime;
                id other = render(drawing,@"translation",changedTranslation,nil);
                warmTime += NSProcessInfo.processInfo.systemUptime-start;
                check(![base isEqual:pixels(other)], [name stringByAppendingString:@" renders changed translations"]);
                check(![base isEqual:pixels(render(drawing,@"next",changedNext,nil))], [name stringByAppendingString:@" renders changed next lines"]);
                check(![pixels(render(drawing,@"rest",rest,nil)) isEqual:pixels(render(drawing,@"empty",empty,nil))],
                      [name stringByAppendingString:@" renders next line during a rest"]);
                check(![base isEqual:pixels(render(drawing,@"long",longCue,nil))], [name stringByAppendingString:@" fits long multilingual lines"]);
            }
            id repeat = render(drawing,@"line",standard,nil);
            start = NSProcessInfo.processInfo.systemUptime;
            for (NSUInteger i = 0; i < 40; i++)
                check(render(drawing,@"line",standard,nil) == repeat,@"cache-hit identity");
            cacheTime += NSProcessInfo.processInfo.systemUptime-start;
            check(coverLoads == 1,@"artwork prepared once despite several cues");

            SGPortCardDrawing *noCover = [[SGPortCardDrawing alloc] initWithStyleID:style[@"id"] cover:nil
                title:@"After Hours" artist:@"Test & Co." album:@"Volume One" fontsURL:fonts];
            [distinctNoCover addObject:pixels(render(noCover,@"no-cover",standard,nil))];
            // Fixtures with recognizable chrome must preserve it independently
            // of text. Coordinates are well inside the flat portions.
            if ([name isEqual:@"Receipt"]) check(pixel(base,61,154) == 0xf3efe6,@"Receipt paper");
            if ([name isEqual:@"Subtitles"]) check(pixel(base,50,100) == 0 && pixel(base,50,585) == 0,@"letterbox bars");
            if ([name isEqual:@"Tiles"]) check(pixel(base,134,151) == 0x0b0b0d && pixel(base,60,151) != 0x0b0b0d,@"Tiles crop and gutters");
            if ([name isEqual:@"Polaroid"]) check(pixel(base,100,488) == 0xf6f3ec,@"Polaroid border");
            if ([name isEqual:@"Window"]) check(pixel(base,127,116) == 0xefe7da && pixel(base,234,116) != 0xefe7da,@"Window arch artwork");
            if ([name isEqual:@"Cover in letters"])
                check(pixel(base,40,315) != 0xffffff && ![base isEqual:pixels(render(drawing,@"no-line",cue(nil,translation,next),nil))],
                      @"art-filled lettering changes with the cue");
        }
        check(count == 27 && distinct.count == count && distinctNoCover.count == count && coverOnly == 1,
              @"27 distinct native fixtures, with and without artwork");
        SGPortCardDrawing *fallback = [[SGPortCardDrawing alloc] initWithStyleID:@"unknown" cover:nil
            title:@"Unknown import" artist:nil album:nil fontsURL:nil];
        check(!fallback.hasNativeStyle && !fallback.coverOnly,@"unknown fixture uses the plain fallback");
        check(![pixels(render(fallback,@"with-text",standard,nil)) isEqual:pixels(render(fallback,@"without-text",empty,nil))],@"fallback draws lyrics");
        cacheTests(fallback,standard);
        if (sheet) {
            CGImageRef sheetImage = CGBitmapContextCreateImage(sheet);
            CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:@(argv[2])],
                                                                         CFSTR("public.png"),1,NULL);
            check(dest != NULL,@"contact sheet output");
            CGImageDestinationAddImage(dest,sheetImage,NULL);
            check(CGImageDestinationFinalize(dest),@"contact sheet saved");
            CFRelease(dest);
            CGImageRelease(sheetImage);
            CGContextRelease(sheet);
        }
        printf("%lu styles; distinct with/without cover; lyric/rest/Unicode, fallback, cancellation and cache checks passed\n",
               (unsigned long)count);
        printf("Mac, 480×640: %.2f ms first render, %.2f ms new cue with cached artwork, %.3f ms cache hit (means)\n",
               1000*coldTime/count,1000*warmTime/(count-coverOnly),1000*cacheTime/(count*40));
    }
}
