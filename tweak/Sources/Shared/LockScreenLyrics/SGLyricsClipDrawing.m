#import <CoreText/CoreText.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>   // Vinyl's serif design, which Core Text does not name
#else
#import <AppKit/AppKit.h>
#endif
#import "SGLyricsClipDrawing.h"
#import "SGLyricsWrapping.h"

static const CGFloat kSafeScreenTop = 0.17, kSafeScreenBottom = 0.65;
#define kTop ((kSafeScreenTop - kFrameScreenTop) / kFrameScreenHeight)
#define kLowest ((kSafeScreenBottom - kFrameScreenTop) / kFrameScreenHeight)
static const CGFloat kMargin = 0.08, kColumn = 0.84;
// Poster sets the line kPosterScale of the size in a heavy weight (UIFontWeightHeavy's trait), alone; its
// translation keeps the size it has under the other layouts.
static const CGFloat kPosterScale = 1.32, kPosterWeight = 0.56;
// The words' size as a share of the width, made smaller down to kSmallest of it while they run taller
// than kTallest of the height.
static const CGFloat kSmallest = 0.6;
static const CGFloat kTallest = 0.4;
// The lines either side of the line (the next, and over moving artwork the one sung last) in the regular weight
// at this share of its size, kNextAlpha white, kNextGap of the line's size from it.
static const CGFloat kNextScale = 0.62, kNextGap = 0.5;
// A translation sits close under its line, in the regular weight at this share of the line's size and this white.
static const CGFloat kTranslationScale = 0.68, kTranslationAlpha = 0.8, kTranslationGap = 0.15;
// OverArtwork: a continuous side-anchored Gaussian, without a rectangular core or cutoff.
// Reaches are in frame widths; the vertical reach grows with the text block.
static const CGFloat kArtworkScrimAlpha = 0.94, kArtworkSideReach = 1.8, kArtworkVerticalReach = 0.6;
static const CGFloat kArtworkShadowAlpha = 0.45;
static const CGFloat kShadowAlpha = 0.9, kShadowBlur = 0.15, kMotionNextAlpha = 0.55;

// The system font at `size` in kPosterWeight; Korean and Japanese fall back to their fonts' nearest weight.
static CTFontRef newHeavyFont(CGFloat size) CF_RETURNS_RETAINED {
    CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, size, NULL);
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(system);
    NSDictionary *heavy = @{(id)kCTFontTraitsAttribute: @{(id)kCTFontWeightTrait: @(kPosterWeight)}};
    CTFontDescriptorRef weighted = CTFontDescriptorCreateCopyWithAttributes(descriptor, (__bridge CFDictionaryRef)heavy);
    CTFontRef font = CTFontCreateWithFontDescriptor(weighted, size, NULL);
    CFRelease(weighted);
    CFRelease(descriptor);
    CFRelease(system);
    return font;
}

// Start from Core Text's system face so the app's UIFont hooks cannot change the fallback.
static CTFontRef newClipFont(SGLyricsClipFont face, CGFloat size, CGFloat weight, BOOL italic) CF_RETURNS_RETAINED {
    CTFontRef system = weight == kPosterWeight ? newHeavyFont(size) :
        CTFontCreateUIFontForLanguage(weight > 0 ? kCTFontUIFontEmphasizedSystem : kCTFontUIFontSystem, size, NULL);
    if (face.kind == SGLyricsClipFontSystem) return system;
    CTFontRef chosen = NULL;
    if (face.kind == SGLyricsClipFontFamily && face.familyName.length) {
        NSDictionary *attributes = @{(id)kCTFontFamilyNameAttribute: face.familyName,
            (id)kCTFontTraitsAttribute: @{(id)kCTFontWeightTrait: @(weight), (id)kCTFontSlantTrait: @0}};
        CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attributes);
        chosen = CTFontCreateWithFontDescriptor(descriptor, size, NULL);
        CFRelease(descriptor);
        if (chosen && (![CFBridgingRelease(CTFontCopyFamilyName(chosen)) isEqual:face.familyName]
                       || (!italic && (CTFontGetSymbolicTraits(chosen) & kCTFontItalicTrait)))) {
            CFRelease(chosen);
            chosen = NULL;
        }
    } else if (face.kind >= SGLyricsClipFontRounded && face.kind <= SGLyricsClipFontMono) {
#if TARGET_OS_IPHONE
        NSArray *designs = @[UIFontDescriptorSystemDesignRounded, UIFontDescriptorSystemDesignSerif, UIFontDescriptorSystemDesignMonospaced];
        UIFontDescriptor *descriptor = [((__bridge UIFont *)system).fontDescriptor fontDescriptorWithDesign:designs[face.kind - SGLyricsClipFontRounded]];
#else
        NSArray *designs = @[NSFontDescriptorSystemDesignRounded, NSFontDescriptorSystemDesignSerif, NSFontDescriptorSystemDesignMonospaced];
        NSFontDescriptor *descriptor = [((__bridge NSFont *)system).fontDescriptor fontDescriptorWithDesign:designs[face.kind - SGLyricsClipFontRounded]];
#endif
        if (descriptor) chosen = CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)descriptor, size, NULL);
    }
    if (chosen) { CFRelease(system); system = chosen; }
    if (italic) {
        CTFontRef slanted = CTFontCreateCopyWithSymbolicTraits(system, size, NULL, kCTFontItalicTrait, kCTFontItalicTrait);
        if (slanted) { CFRelease(system); return slanted; }
    }
    return system;
}

// The line sung last (dimmed, smaller), the line, its translation, and the next line (dimmed, smaller), each its
// own paragraph. The translation goes only with the line it belongs to. In the Poster layout the line is larger and
// heavy, and a next line (which then shows alone) has its font.
static NSAttributedString *wordsAt(NSString *previous, NSString *line, NSString *translation, NSString *next,
                                   CGFloat fontSize, CGFloat dimAlpha, SGLyricsClipLayout layout, SGLyricsClipFont face) {
    if (!line.length) translation = nil;
    BOOL poster = layout == SGLyricsClipPoster, centred = layout == SGLyricsClipCentered;
    CGFloat lineSize = poster ? fontSize * kPosterScale : fontSize;
    CTFontRef font = newClipFont(face, lineSize, poster ? kPosterWeight : 0.4, NO);
    CTFontRef small = newClipFont(face, fontSize * kTranslationScale, 0, NO);
    CTFontRef aside = poster ? (CTFontRef)CFRetain(font) : newClipFont(face, fontSize * kNextScale, 0, NO);
    CGFloat spacing = fontSize * kNextGap, gap = lineSize * kTranslationGap, tall = round(fontSize * kTranslationScale * 1.3);
    CTTextAlignment centre = kCTTextAlignmentCenter;
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof(spacing), &spacing},
        {kCTParagraphStyleSpecifierAlignment, sizeof(centre), &centre},
    };
    // A fallback font for its script (Korean's, Japanese's) sets the lines further apart than the line's own: held
    // to the line's spacing.
    CTParagraphStyleSetting under[] = {
        {kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof(gap), &gap},
        {kCTParagraphStyleSpecifierMaximumLineHeight, sizeof(tall), &tall},
        {kCTParagraphStyleSpecifierMinimumLineHeight, sizeof(tall), &tall},
        {kCTParagraphStyleSpecifierAlignment, sizeof(centre), &centre},
    };
    // The alignment, last, is set only when centred; the others keep the natural one.
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, centred ? 2 : 1), close = CTParagraphStyleCreate(under, centred ? 4 : 3);
    translation = SGLyricsKeptWhole(translation);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat white[] = {1, 1, 1, 1}, dim[] = {1, 1, 1, dimAlpha}, soft[] = {1, 1, 1, kTranslationAlpha};
    CGColorRef lit = CGColorCreate(space, white), unlit = CGColorCreate(space, dim), told = CGColorCreate(space, soft);
    NSMutableAttributedString *words = [NSMutableAttributedString new];
    NSString *texts[] = {previous, line, translation, next};
    for (int i = 0; i < 4; i++) {
        if (!texts[i].length) continue;
        BOOL isTranslation = i == 2;
        NSMutableDictionary *attributes = [@{
            (id)kCTFontAttributeName: (__bridge id)(i == 1 ? font : isTranslation ? small : aside),
            (id)kCTParagraphStyleAttributeName: (__bridge id)(isTranslation ? close : paragraph),
            (id)kCTForegroundColorAttributeName: (__bridge id)(i == 1 ? lit : isTranslation ? told : unlit),
        } mutableCopy];
        NSString *text = words.length ? [@"\n" stringByAppendingString:texts[i]] : texts[i];
        [words appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:attributes]];
    }
    CFRelease(font);
    CFRelease(small);
    CFRelease(aside);
    CFRelease(paragraph);
    CFRelease(close);
    CGColorRelease(lit);
    CGColorRelease(unlit);
    CGColorRelease(told);
    CGColorSpaceRelease(space);
    return words;
}

// The lines of `frame`, which holds as many whole lines of `words` as fit `box`, the last set again from where it
// starts to the end of the words and cut to the box's width with an ellipsis, placed `flush` of the way across.
static void drawCut(CTFrameRef frame, NSAttributedString *words, CGContextRef context, CGRect box, CGFloat flush) {
    CFArrayRef lines = CTFrameGetLines(frame);
    CFIndex count = CFArrayGetCount(lines);
    if (!count) return;
    CGPoint origins[count];
    CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), origins);
    for (CFIndex i = 0; i < count; i++) {
        CTLineRef line = CFArrayGetValueAtIndex(lines, i), cut = NULL;
        CGFloat x = origins[i].x;
        if (i == count - 1) {
            NSUInteger start = (NSUInteger)CTLineGetStringRange(line).location;
            NSAttributedString *rest = [words attributedSubstringFromRange:NSMakeRange(start, words.length - start)];
            NSAttributedString *mark = [[NSAttributedString alloc] initWithString:@"\u2026" attributes:[words attributesAtIndex:start effectiveRange:NULL]];
            CTLineRef whole = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)rest);
            CTLineRef ellipsis = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)mark);
            cut = CTLineCreateTruncatedLine(whole, box.size.width, kCTLineTruncationEnd, ellipsis);
            CFRelease(whole);
            CFRelease(ellipsis);
            if (cut) x = CTLineGetPenOffsetForFlush(cut, flush, box.size.width);
        }
        CGContextSetTextPosition(context, box.origin.x + x, box.origin.y + origins[i].y);
        CTLineDraw(cut ?: line, context);
        if (cut) CFRelease(cut);
    }
}

// The words alone on a clear image the size of the clip, nil when there are none. Over moving artwork they
// carry a shadow, the dimmed lines are less dim, and the image is only the words' box, which `drawn` gets
// the place of in the clip. With `scrim` (Over the artwork on its cover kept sharp) the image carries the
// gradient behind them.
BOOL SGLyricsClipNewWords(NSString *previous, NSString *line, NSString *translation, NSString *next, CGSize size,
                          SGLyricsClipLayout layout, SGLyricsClipFont face, CGFloat fontScale, BOOL scrim, CGRect *drawn, CGImageRef *result) {
    *result = NULL;
    // Over the artwork keeps the line sung last above the line instead of the next, which shows only at a rest.
    if (layout == SGLyricsClipOverArtwork && line.length) next = nil;
    if (!previous.length && !line.length && !next.length) return YES;
    CGContextRef context = SGLyricsClipNewContext(size, NULL, 0);
    if (!context) return NO;
    if (!line.length) translation = nil;
    if (layout == SGLyricsClipPoster) {
        // The line alone; at a rest the next one takes its place.
        previous = nil;
        if (line.length) next = nil;
    }
    CGFloat screen = size.width, width = round(screen * kColumn);
    CGFloat fontSize = size.width * kFont * fontScale, lineSize = layout == SGLyricsClipPoster ? fontSize * kPosterScale : fontSize;
    CTFramesetterRef setter = NULL;
    NSAttributedString *words = nil;
    CGFloat height = 0, top = 0;
    // A long line is set smaller until the lines fit; past the smallest size they run taller, down to kLowest. Past
    // that the line sung last goes, then the next (unless it is all there is), then the translation, each time set
    // again from the full size.
    for (int step = 0; step < 4; step++) {
        if (step == 1) {
            if (!previous.length) continue;
            previous = nil;
        } else if (step == 2) {
            if (!line.length || !next.length) continue;
            next = nil;
        } else if (step == 3) {
            if (!translation.length) continue;
            translation = nil;
        }
        CGSize fits = CGSizeZero;
        for (CGFloat scale = 1; scale >= kSmallest - 0.01; scale -= 0.1) {
            if (setter) CFRelease(setter);
            words = wordsAt(previous, line, translation, next, fontSize * scale, drawn ? kMotionNextAlpha : kNextAlpha, layout, face);
            setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)words);
            fits = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(width, CGFLOAT_MAX), NULL);
            if (fits.height <= size.height * kTallest) break;
        }
        height = ceil(fits.height) + 1;
        top = MAX(size.height * kCentreY - height / 2, size.height * kTop);
        if (top + height <= size.height * kLowest) break;
    }
    // Still too tall, the line alone keeps the whole lines that fit from kTop to kLowest, the last ending in an ellipsis.
    BOOL overflows = top + height > size.height * kLowest;
    if (overflows) {
        top = size.height * kTop;
        height = floor(size.height * (kLowest - kTop));
    }
    // Core Graphics counts up from the bottom.
    CGRect box = CGRectMake(round((size.width - screen) / 2 + screen * kMargin), round(size.height - top - height), width, height);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    if (scrim) {
        CGFloat reachX = size.width * kArtworkSideReach, reachY = height / 2 + size.width * kArtworkVerticalReach;
        uint8_t *pixels = CGBitmapContextGetData(context);
        size_t stride = CGBitmapContextGetBytesPerRow(context);
        for (size_t y = 0; y < (size_t)size.height; y++) {
            CGFloat dy = (y - (top + height / 2)) / reachY;
            for (size_t x = 0; x < (size_t)size.width; x++) {
                CGFloat dx = (x - box.origin.x) / reachX;
                CGFloat fade = exp(-(dx * dx + dy * dy));
                pixels[y * stride + x * 4 + 3] = (uint8_t)round(255 * kArtworkScrimAlpha * fade);
            }
        }
    }
    if (drawn || layout == SGLyricsClipOverArtwork) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat shade[] = {0, 0, 0, layout == SGLyricsClipOverArtwork ? kArtworkShadowAlpha : kShadowAlpha};
        CGColorRef color = CGColorCreate(space, shade);
        CGContextSetShadowWithColor(context, CGSizeZero, lineSize * kShadowBlur, color);
        CGColorRelease(color);
        CGColorSpaceRelease(space);
    }
    if (overflows) drawCut(frame, words, context, box, layout == SGLyricsClipCentered ? 0.5 : 0);
    else CTFrameDraw(frame, context);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (image && drawn) {
        // Out to the shadow's reach, inside the clip; an image is cut from the top, Core Graphics counts from the bottom.
        *drawn = CGRectIntersection(CGRectIntegral(CGRectInset(box, -lineSize, -lineSize)), (CGRect){CGPointZero, size});
        CGImageRef cut = CGImageCreateWithImageInRect(image, CGRectMake(drawn->origin.x, size.height - CGRectGetMaxY(*drawn),
                                                                        drawn->size.width, drawn->size.height));
        CGImageRelease(image);
        image = cut;
    }
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    *result = image;
    return image != NULL;
}

// Messages and Vinyl paint the whole clip. Their sizes are shares of the card, the strip of the clip the lock screen
// shows: its full width W and its height H. All they draw stays between kTop and
// kLowest of the height, where the other layouts keep their words, clear of the clock and the media controls.
// Messages on black, of W: the bubbles kMessagesSide in from each side, the stack ending at kLowest. A bubble is at
// most kBubbleWidth of the stack's width, its corners kBubbleRadius round, its words kBubbleFont tall and
// kBubbleLineHeight of that apart, at most kMineLines lines of the line and kTheirsLines of the line sung last,
// kBubblePadX by kBubblePadY in, kBubbleGap from the next bubble. The typing bubble is a pill, its three dots in
// kSecondary kDot of the font size across and kDotGap of it apart.
static const uint32_t kMessagesBackground = 0x000000, kTheirs = 0x262629, kMine = 0x0A84FF, kSecondary = 0x8E8E93;
static const CGFloat kMessagesSide = 0.05;
static const CGFloat kBubbleWidth = 0.74, kBubbleRadius = 0.045, kBubbleFont = 0.05, kBubbleLineHeight = 1.3;
static const CFIndex kMineLines = 4, kTheirsLines = 2;
static const CGFloat kBubblePadX = 0.03, kBubblePadY = 0.02, kBubbleGap = 0.015, kDot = 0.3, kDotGap = 0.22;
// Vinyl on kVinylBackground, of W: a kDisc record kRecordMost across, less down to kRecordLeast when the words need
// the room, in a glow of kGlowAlpha white kGlow wide; its rim kRimAlpha white, grooves kGroove apart at kGrooveAlpha
// white from kGroovesFrom of the label out to kGroovesTo of the record, and a sheen of two wedges at kSheenAlpha
// white; the cover as its label, a circle kLabel of the record across (kLabelPlain without one), round a spindle hole
// kSpindle of it across. The words kRecordGap under it, centred in the shared kColumn: the line in italic
// serif kVinylFont tall, kVinylLineHeight of that apart (kVinylCJKLineHeight with Chinese, Japanese or Korean in it);
// the next line kVinylNextGap under it in the system font kVinylNextFont tall, kVinylNextLineHeight of that apart,
// kVinylNextAlpha white. The record and the words are centred together between kTop and kLowest, the glow inside.
static const uint32_t kVinylBackground = 0x0E0E0E, kDisc = 0x050505, kLabelPlain = 0x2A2A2C;
static const CGFloat kRecordMost = 0.6, kRecordLeast = 0.45, kRecordGap = 0.04, kLabel = 0.38, kSpindle = 0.028;
static const CGFloat kGlow = 0.04, kGlowAlpha = 0.12;
static const CGFloat kRimAlpha = 0.25, kGroove = 0.005, kGrooveAlpha = 0.05, kGroovesFrom = 1.15, kGroovesTo = 0.96, kSheenAlpha = 0.09;
static const CGFloat kVinylFont = 0.08, kVinylLineHeight = 1.2, kVinylCJKLineHeight = 1.35;
static const CGFloat kVinylNextFont = 0.046, kVinylNextLineHeight = 1.25, kVinylNextAlpha = 0.55, kVinylNextGap = 0.02;

static CGColorRef newColor(uint32_t rgb, CGFloat alpha) CF_RETURNS_RETAINED {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat parts[] = {(rgb >> 16 & 0xFF) / 255.0, (rgb >> 8 & 0xFF) / 255.0, (rgb & 0xFF) / 255.0, alpha};
    CGColorRef color = CGColorCreate(space, parts);
    CGColorSpaceRelease(space);
    return color;
}

static void setFill(CGContextRef context, uint32_t rgb, CGFloat alpha) {
    CGColorRef color = newColor(rgb, alpha);
    CGContextSetFillColorWithColor(context, color);
    CGColorRelease(color);
}

// `text` in `font`, white at `alpha`, its lines `lineHeight` apart, `before` under what comes before it.
static NSAttributedString *styled(NSString *text, CTFontRef font, CGFloat alpha, CGFloat lineHeight, CGFloat before,
                                  CTTextAlignment alignment) {
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierMinimumLineHeight, sizeof(lineHeight), &lineHeight},
        {kCTParagraphStyleSpecifierMaximumLineHeight, sizeof(lineHeight), &lineHeight},
        {kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof(before), &before},
        {kCTParagraphStyleSpecifierAlignment, sizeof(alignment), &alignment},
    };
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, sizeof(settings) / sizeof(settings[0]));
    CGColorRef color = newColor(0xFFFFFF, alpha);
    NSAttributedString *words = [[NSAttributedString alloc] initWithString:SGLyricsKeptWhole(text) attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTParagraphStyleAttributeName: (__bridge id)paragraph,
        (id)kCTForegroundColorAttributeName: (__bridge id)color,
    }];
    CFRelease(paragraph);
    CGColorRelease(color);
    return words;
}

// The size `words` take wrapped at `width`, in whole pixels.
static CGSize sizeOf(NSAttributedString *words, CGFloat width) {
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)words);
    CGSize fits = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(width, CGFLOAT_MAX), NULL);
    CFRelease(setter);
    return CGSizeMake(ceil(fits.width), ceil(fits.height));
}

// `words` in `box` (Core Graphics counts up from the bottom), from its top; words running past it end in an ellipsis
// after the whole lines that fit, placed `flush` of the way across.
static void drawIn(CGContextRef context, NSAttributedString *words, CGRect box, CGFloat flush) {
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)words);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    if (CTFrameGetVisibleStringRange(frame).length < (CFIndex)words.length) drawCut(frame, words, context, box, flush);
    else CTFrameDraw(frame, context);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
}

// Whether `text` is written right to left, by the language it reads as.
static BOOL rightToLeft(NSString *text) {
    if (!text.length) return NO;
    NSString *language = CFBridgingRelease(CFStringTokenizerCopyBestStringLanguage((__bridge CFStringRef)text, CFRangeMake(0, (CFIndex)text.length)));
    return language && [NSLocale characterDirectionForLanguage:language] == NSLocaleLanguageDirectionRightToLeft;
}

// Messages: from the top, the line sung last (theirs, on the left), the line (mine, on the right) and while a next
// line is coming the typing dots (theirs), never its words; sides swapped for words written right to left. The stack
// ends at kLowest and grows up; held to their lines the bubbles stay far below kTop at any size.
static void drawMessages(CGContextRef context, NSString *previous, NSString *line, NSString *next, CGSize size, SGLyricsClipFont face, CGFloat fontScale) {
    CGFloat W = size.width, H = size.height, stack = W * (1 - 2 * kMessagesSide);
    CGFloat left = (size.width - W) / 2 + W * kMessagesSide;
    CGFloat padX = W * kBubblePadX, padY = W * kBubblePadY, gap = W * kBubbleGap, inside = stack * kBubbleWidth - 2 * padX;
    setFill(context, kMessagesBackground, 1);
    CGContextFillRect(context, (CGRect){CGPointZero, size});
    BOOL flipped = rightToLeft(line.length ? line : previous.length ? previous : next);
    // 0 the line sung last, 1 the line, 2 the typing dots (no words). As Left does, the words are set smaller until
    // each bubble holds them in its lines; past the smallest size they end in an ellipsis after those.
    BOOL shown[3] = {previous.length > 0, line.length > 0, next.length > 0};
    NSString *texts[2] = {previous, line};
    const CFIndex most[2] = {kTheirsLines, kMineLines};
    NSAttributedString *words[2] = {nil, nil};
    CGSize content[3] = {CGSizeZero, CGSizeZero, CGSizeZero};
    CGFloat fontSize = 0, lineHeight = 0;
    for (CGFloat scale = 1; scale >= kSmallest - 0.01; scale -= 0.1) {
        fontSize = W * kBubbleFont * fontScale * scale;
        lineHeight = fontSize * kBubbleLineHeight;
        CTFontRef font = newClipFont(face, fontSize, 0, NO);
        BOOL held = YES;
        for (int i = 0; i < 2; i++) {
            if (!shown[i]) continue;
            words[i] = styled(texts[i], font, 1, lineHeight, 0, kCTTextAlignmentNatural);
            CGSize wrapped = sizeOf(words[i], inside);
            CGFloat lines = ceil(most[i] * lineHeight);
            held = held && wrapped.height <= lines;
            content[i] = CGSizeMake(MIN(wrapped.width + 1, inside), MIN(wrapped.height, lines));
        }
        CFRelease(font);
        if (held) break;
    }
    content[2] = CGSizeMake(fontSize * (3 * kDot + 2 * kDotGap), ceil(lineHeight));
    CGSize bubbles[3];
    CGFloat tall = 0;
    for (int i = 0, count = 0; i < 3; i++) {
        if (!shown[i]) continue;
        bubbles[i] = CGSizeMake(ceil(content[i].width + 2 * padX), ceil(content[i].height + 2 * padY));
        tall += bubbles[i].height + (count++ ? gap : 0);
    }
    CGFloat y = H * kLowest - tall;   // from the top
    for (int i = 0; i < 3; i++) {
        if (!shown[i]) continue;
        BOOL onLeft = (i != 1) != flipped;
        CGRect box = CGRectMake(round(onLeft ? left : left + stack - bubbles[i].width), round(H - y - bubbles[i].height),
                                bubbles[i].width, bubbles[i].height);
        CGFloat radius = MIN(MIN(i == 2 ? box.size.height / 2 : W * kBubbleRadius, box.size.height / 2), box.size.width / 2);
        CGPathRef path = CGPathCreateWithRoundedRect(box, radius, radius, NULL);
        setFill(context, i == 1 ? kMine : kTheirs, 1);
        CGContextAddPath(context, path);
        CGContextFillPath(context);
        CGPathRelease(path);
        CGRect inner = CGRectInset(box, padX, padY);
        if (i < 2) {
            drawIn(context, words[i], inner, flipped ? 1 : 0);
        } else {
            CGFloat dot = fontSize * kDot, step = dot + fontSize * kDotGap;
            setFill(context, kSecondary, 1);
            for (int d = 0; d < 3; d++)
                CGContextFillEllipseInRect(context, CGRectMake(inner.origin.x + d * step, CGRectGetMidY(inner) - dot / 2, dot, dot));
        }
        y += bubbles[i].height + gap;
    }
}

// New York italic, the system's serif design; Georgia Italic where there is none.
static CTFontRef newSerifItalic(CGFloat size) CF_RETURNS_RETAINED {
#if TARGET_OS_IPHONE
    UIFontDescriptor *serif = [[UIFont systemFontOfSize:size].fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignSerif];
    serif = [serif fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic];
    id font = serif ? [UIFont fontWithDescriptor:serif size:size] : nil;
#else
    NSFontDescriptor *serif = [[NSFont systemFontOfSize:size].fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignSerif];
    serif = [serif fontDescriptorWithSymbolicTraits:NSFontDescriptorTraitItalic];
    id font = serif ? [NSFont fontWithDescriptor:serif size:size] : nil;
#endif
    return font ? (CTFontRef)CFBridgingRetain(font) : CTFontCreateWithName(CFSTR("Georgia-Italic"), size, NULL);
}

// Whether `text` has Chinese, Japanese or Korean letters in it.
static BOOL hasCJK(NSString *text) {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (isHangul(c) || (c >= 0x3040 && c <= 0x30FF) || (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x4E00 && c <= 0x9FFF)) return YES;
    }
    return NO;
}

// Vinyl's words at `scale` of their size: the line, and the next one under it.
static NSAttributedString *vinylWords(NSString *line, NSString *next, CGFloat W, SGLyricsClipFont face, CGFloat scale) {
    NSMutableAttributedString *words = [NSMutableAttributedString new];
    if (line.length) {
        CGFloat size = W * kVinylFont * scale, lineHeight = size * (hasCJK(line) ? kVinylCJKLineHeight : kVinylLineHeight);
        CTFontRef font = face.kind == SGLyricsClipFontSystem ? newSerifItalic(size) : newClipFont(face, size, 0, YES);
        [words appendAttributedString:styled(line, font, 1, lineHeight, 0, kCTTextAlignmentCenter)];
        CFRelease(font);
    }
    if (next.length) {
        CGFloat size = W * kVinylNextFont * scale;
        CTFontRef font = newClipFont(face, size, 0, NO);
        NSString *text = words.length ? [@"\n" stringByAppendingString:next] : next;
        [words appendAttributedString:styled(text, font, kVinylNextAlpha, size * kVinylNextLineHeight, words.length ? W * kVinylNextGap : 0,
                                             kCTTextAlignmentCenter)];
        CFRelease(font);
    }
    return words;
}

// Vinyl: the record, and under it the line and the next one.
static void drawVinyl(CGContextRef context, CGImageRef cover, NSString *line, NSString *next, CGSize size, SGLyricsClipFont face, CGFloat fontScale) {
    CGFloat W = size.width, H = size.height, middle = size.width / 2;
    CGFloat glow = round(W * kGlow), gap = round(W * kRecordGap), width = round(W * kColumn);
    // The band less the glow's reach above and below, so what is centred in it is centred in the band.
    CGFloat room = floor(H * (kLowest - kTop)) - 2 * glow;
    setFill(context, kVinylBackground, 1);
    CGContextFillRect(context, (CGRect){CGPointZero, size});
    // The record as large as it may be with the words at their full size under it. In what is left the words, as
    // Left does, are set smaller until they fit; past the smallest size the next line goes, and last the line ends in
    // an ellipsis after the whole lines that fit.
    NSAttributedString *words = vinylWords(line, next, W, face, fontScale);
    CGFloat full = words.length ? sizeOf(words, width).height + 1 + gap : 0;
    CGFloat diameter = round(MIN(MAX(room - full, W * kRecordLeast), W * kRecordMost)), wordsRoom = room - diameter - gap, tall = 0;
    for (int step = 0; step < 2 && words.length; step++) {
        if (step == 1) {
            if (!line.length || !next.length) continue;
            next = nil;
        }
        for (CGFloat scale = 1; scale >= kSmallest - 0.01; scale -= 0.1) {
            words = vinylWords(line, next, W, face, fontScale * scale);
            tall = sizeOf(words, width).height + 1;
            if (tall <= wordsRoom) break;
        }
        if (tall <= wordsRoom) break;
    }
    tall = MIN(tall, wordsRoom);
    CGFloat block = diameter + (words.length ? gap + tall : 0), top = round(H * kTop + glow + (room - block) / 2);   // from the top
    CGFloat radius = diameter / 2, label = diameter * kLabel / 2;
    CGRect disc = CGRectMake(round(middle - radius), H - top - diameter, diameter, diameter);
    CGPoint centre = CGPointMake(CGRectGetMidX(disc), CGRectGetMidY(disc));
    CGContextSaveGState(context);
    CGColorRef halo = newColor(0xFFFFFF, kGlowAlpha);
    CGContextSetShadowWithColor(context, CGSizeZero, glow, halo);
    CGColorRelease(halo);
    setFill(context, kDisc, 1);
    CGContextFillEllipseInRect(context, disc);
    CGContextRestoreGState(context);
    CGContextSaveGState(context);
    CGContextAddEllipseInRect(context, disc);
    CGContextClip(context);
    CGColorRef groove = newColor(0xFFFFFF, kGrooveAlpha), rim = newColor(0xFFFFFF, kRimAlpha);
    CGContextSetStrokeColorWithColor(context, groove);
    CGContextSetLineWidth(context, 1);
    for (CGFloat r = label * kGroovesFrom; r < radius * kGroovesTo; r += W * kGroove)
        CGContextStrokeEllipseInRect(context, CGRectMake(centre.x - r, centre.y - r, 2 * r, 2 * r));
    CGContextSetStrokeColorWithColor(context, rim);
    CGContextSetLineWidth(context, 2);
    CGContextStrokeEllipseInRect(context, CGRectInset(disc, 1, 1));
    CGColorRelease(groove);
    CGColorRelease(rim);
    // Two soft bands of light across it, corner to corner (a linear gradient: the conic one needs iOS 17).
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat sheen[] = {1, 1, 1, 0,  1, 1, 1, kSheenAlpha,  1, 1, 1, 0,  1, 1, 1, kSheenAlpha,  1, 1, 1, 0};
    CGFloat stops[] = {0.15, 0.3, 0.5, 0.7, 0.85};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, sheen, stops, sizeof(stops) / sizeof(stops[0]));
    CGContextDrawLinearGradient(context, gradient, CGPointMake(CGRectGetMinX(disc), CGRectGetMaxY(disc)),
                                CGPointMake(CGRectGetMaxX(disc), CGRectGetMinY(disc)), 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(context);
    // The label: the cover cropped to its circle, about the middle.
    CGRect labelBox = CGRectMake(centre.x - label, centre.y - label, 2 * label, 2 * label);
    CGContextSaveGState(context);
    CGContextAddEllipseInRect(context, labelBox);
    CGContextClip(context);
    if (cover) {
        CGFloat w = CGImageGetWidth(cover), h = CGImageGetHeight(cover), fill = 2 * label / MIN(w, h);
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        CGContextDrawImage(context, CGRectMake(centre.x - w * fill / 2, centre.y - h * fill / 2, w * fill, h * fill), cover);
    } else {
        setFill(context, kLabelPlain, 1);
        CGContextFillRect(context, labelBox);
    }
    CGContextRestoreGState(context);
    CGFloat hole = diameter * kSpindle / 2;
    setFill(context, kVinylBackground, 1);
    CGContextFillEllipseInRect(context, CGRectMake(centre.x - hole, centre.y - hole, 2 * hole, 2 * hole));
    if (words.length) drawIn(context, words, CGRectMake(round(middle - width / 2), H - top - block, width, tall), 0.5);
}

// A scene's whole picture, the size of the clip.
static CGImageRef newScene(CGImageRef cover, NSString *previous, NSString *line, NSString *next, CGSize size,
                           SGLyricsClipLayout layout, SGLyricsClipFont face, CGFloat fontScale) CF_RETURNS_RETAINED {
    CGContextRef context = SGLyricsClipNewContext(size, NULL, 0);
    if (!context) return NULL;
    if (layout == SGLyricsClipMessages) drawMessages(context, previous, line, next, size, face, fontScale);
    else drawVinyl(context, cover, line, next, size, face, fontScale);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static const CGFloat kDiscWidth = 0.4, kDiscTop = 0.21, kRecordWordsTop = 0.545;

// Averaging all hues can give a color nowhere on the cover. Average the heaviest hue bucket and its neighbors.
static void tintOf(CGImageRef cover, CGFloat out[3]) {
    if (!cover) {
        out[0] = 0.25, out[1] = 0.22, out[2] = 0.36;
        return;
    }
    CGContextRef context = SGLyricsClipNewContext(CGSizeMake(16, 16), NULL, 0);
    if (!context) return tintOf(NULL, out);
    CGContextDrawImage(context, CGRectMake(0, 0, 16, 16), cover);
    const uint8_t *data = CGBitmapContextGetData(context);
    double sums[12][3] = {{0}}, weights[12] = {0};
    size_t colorful = 0;
    for (size_t y = 0; y < 16; y++) {
        const uint8_t *p = data + y * CGBitmapContextGetBytesPerRow(context);
        for (size_t x = 0; x < 16; x++, p += 4) {
            double r = p[2] / 255.0, g = p[1] / 255.0, b = p[0] / 255.0;
            double most = MAX(r, MAX(g, b)), spread = most - MIN(r, MIN(g, b));
            if (spread < 0.06 || spread < 0.25 * most) continue;
            double sixth = most == r ? fmod((g - b) / spread + 6, 6) : most == g ? (b - r) / spread + 2 : (r - g) / spread + 4;
            int bucket = (int)(sixth * 2) % 12;
            sums[bucket][0] += pow(r, 2.2) * spread;
            sums[bucket][1] += pow(g, 2.2) * spread;
            sums[bucket][2] += pow(b, 2.2) * spread;
            weights[bucket] += spread;
            colorful++;
        }
    }
    CGContextRelease(context);
    double sum[3] = {1, 1, 1}, weight = 1;
    // Fewer than 8 of the 256 is a speck, not the cover's color.
    if (colorful >= 8) {
        int heaviest = 0;
        for (int i = 1; i < 12; i++) if (weights[i] > weights[heaviest]) heaviest = i;
        sum[0] = sum[1] = sum[2] = weight = 0;
        for (int near = 11; near <= 13; near++) {
            int bucket = (heaviest + near) % 12;
            for (int i = 0; i < 3; i++) sum[i] += sums[bucket][i];
            weight += weights[bucket];
        }
    }
    for (int i = 0; i < 3; i++) sum[i] = sum[i] / weight + 0.002;
    double scale = 0.13 / (0.2126 * sum[0] + 0.7152 * sum[1] + 0.0722 * sum[2]);
    for (int i = 0; i < 3; i++) out[i] = pow(MIN(sum[i] * scale, 1), 1 / 2.2);
}

static CGRect circle(CGPoint centre, CGFloat radius) {
    return CGRectMake(centre.x - radius, centre.y - radius, 2 * radius, 2 * radius);
}

static void drawRecord(CGContextRef context, CGImageRef cover, CGSize size) {
    CGFloat radius = size.width * kDiscWidth / 2;
    CGPoint centre = CGPointMake(size.width / 2, size.height * (1 - kDiscTop) - radius);
    CGContextSetRGBFillColor(context, 0.09, 0.09, 0.1, 1);
    CGContextFillEllipseInRect(context, circle(centre, radius));
    CGContextSetLineWidth(context, MAX(radius * 0.008, 1));
    CGContextSetRGBStrokeColor(context, 1, 1, 1, 0.16);
    CGContextStrokeEllipseInRect(context, circle(centre, radius));
    CGContextSetRGBStrokeColor(context, 1, 1, 1, 0.06);
    for (CGFloat groove = 0.95; groove > 0.68; groove -= 0.045) CGContextStrokeEllipseInRect(context, circle(centre, radius * groove));
    CGRect label = circle(centre, radius * 0.62);
    CGContextSaveGState(context);
    CGContextAddEllipseInRect(context, label);
    CGContextClip(context);
    if (cover) {
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        CGFloat scale = MAX(label.size.width / CGImageGetWidth(cover), label.size.height / CGImageGetHeight(cover));
        CGSize drawn = CGSizeMake(CGImageGetWidth(cover) * scale, CGImageGetHeight(cover) * scale);
        CGContextDrawImage(context, CGRectMake(centre.x - drawn.width / 2, centre.y - drawn.height / 2, drawn.width, drawn.height), cover);
    } else {
        CGFloat tint[3];
        tintOf(NULL, tint);
        CGContextSetRGBFillColor(context, tint[0], tint[1], tint[2], 1);
        CGContextFillRect(context, label);
    }
    CGContextRestoreGState(context);
    CGContextSetRGBFillColor(context, 0.045, 0.045, 0.055, 1);
    CGContextFillEllipseInRect(context, circle(centre, radius * 0.05));
}

static NSDictionary *attributesFor(SGLyricsClipStyle style, SGLyricsClipFont face, BOOL lit, CGFloat size, CGFloat alpha) {
    CTFontRef font = style == SGLyricsClipRecord && face.kind == SGLyricsClipFontSystem
        ? CTFontCreateWithName(lit ? CFSTR("Georgia-Bold") : CFSTR("Georgia"), size, NULL)
        : newClipFont(face, size, style == SGLyricsClipStylePoster ? kPosterWeight : 0.4, NO);
    CGFloat spacing = size * 0.6;
    CTTextAlignment alignment = style == SGLyricsClipRecord ? kCTTextAlignmentCenter : kCTTextAlignmentNatural;
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof(spacing), &spacing},
        {kCTParagraphStyleSpecifierAlignment, sizeof(alignment), &alignment},
    };
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, 2);
    CGColorRef color = CGColorCreateSRGB(1, 1, 1, alpha);
    NSDictionary *attributes = @{(id)kCTFontAttributeName: (__bridge id)font, (id)kCTParagraphStyleAttributeName: (__bridge id)paragraph,
                                 (id)kCTForegroundColorAttributeName: (__bridge id)color};
    CFRelease(font);
    CFRelease(paragraph);
    CGColorRelease(color);
    return attributes;
}

static BOOL breaksAWord(NSString *text, NSDictionary *attributes, CGFloat width) {
    __block BOOL breaks = NO;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByWords
                          usingBlock:^(NSString *word, NSRange range, NSRange enclosing, BOOL *stop) {
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)
            [[NSAttributedString alloc] initWithString:word attributes:attributes]);
        breaks = *stop = CTLineGetTypographicBounds(line, NULL, NULL, NULL) > width;
        CFRelease(line);
    }];
    return breaks;
}

static void fillBubble(CGContextRef context, CGRect box, CGFloat radius, BOOL sent) {
    CGFloat tail = radius * 0.25, left = sent ? radius : tail, right = sent ? tail : radius;
    CGFloat minX = CGRectGetMinX(box), maxX = CGRectGetMaxX(box), minY = CGRectGetMinY(box), maxY = CGRectGetMaxY(box);
    CGContextMoveToPoint(context, CGRectGetMidX(box), minY);
    CGContextAddArcToPoint(context, maxX, minY, maxX, maxY, right);
    CGContextAddArcToPoint(context, maxX, maxY, minX, maxY, radius);
    CGContextAddArcToPoint(context, minX, maxY, minX, minY, radius);
    CGContextAddArcToPoint(context, minX, minY, maxX, minY, left);
    CGContextFillPath(context);
}

static void drawChat(CGContextRef context, NSString *line, NSString *next, CGSize size, SGLyricsClipFont face, CGFloat fontScale) {
    CGFloat fontSize = size.width * 0.048 * fontScale, column = round(size.width * 0.54);
    CGFloat padX = size.width * 0.032, padY = size.width * 0.022, gap = size.width * 0.03;
    NSString *texts[] = {line, next};
    NSAttributedString *words[2] = {nil, nil};
    CGSize fits[2];
    CGFloat total = 0;
    for (CGFloat scale = 1; scale >= 0.45; scale -= 0.1) {
        total = 0;
        for (int i = 0; i < 2; i++) {
            if (!texts[i].length) continue;
            NSDictionary *attributes = attributesFor(SGLyricsClipChat, face, i == 0, fontSize * scale, i == 0 ? 1 : 0.6);
            words[i] = [[NSAttributedString alloc] initWithString:texts[i] attributes:attributes];
            CGSize text = sizeOf(words[i], column * 0.9 - 2 * padX);
            fits[i] = CGSizeMake(text.width + 1, text.height + 1);
            total += fits[i].height + 2 * padY + (total ? gap : 0);
        }
        if (total <= size.height * kTallest) break;
    }
    if (total > size.height * kTallest) {
        for (int i = 0; i < 2; i++) if (words[i]) fits[i].height = MIN(fits[i].height, size.height * (i ? 0.08 : 0.24));
        total = size.height * kTallest;
    }
    CGFloat left = (size.width - column) / 2, right = left + column, top = round((size.height + total) / 2);
    if (!words[0] && !words[1]) {
        CGFloat dot = fontSize * 0.2;
        CGRect box = CGRectMake(left, size.height / 2 - fontSize, fontSize * 4, fontSize * 2);
        CGContextSetRGBFillColor(context, 0.15, 0.15, 0.17, 1);
        fillBubble(context, box, fontSize, NO);
        CGContextSetRGBFillColor(context, 1, 1, 1, 0.4);
        for (int i = -1; i <= 1; i++) CGContextFillEllipseInRect(context, circle(CGPointMake(CGRectGetMidX(box) + i * fontSize * 0.75, CGRectGetMidY(box)), dot));
    }
    for (int i = 0; i < 2; i++) {
        if (!words[i]) continue;
        CGFloat width = fits[i].width + 2 * padX, height = fits[i].height + 2 * padY;
        CGRect box = CGRectMake(i == 0 ? right - width : left, top - height, width, height);
        if (i == 0) CGContextSetRGBFillColor(context, 0.33, 0.32, 0.78, 1);
        else CGContextSetRGBFillColor(context, 0.15, 0.15, 0.17, 1);
        fillBubble(context, box, MIN(height / 2, fontSize * 1.1), i == 0);
        drawIn(context, words[i], CGRectInset(box, padX, padY), rightToLeft(texts[i]) ? 1 : 0);
        top -= height + gap;
    }
}

static void drawDesign(CGContextRef context, CGImageRef cover, NSString *line, NSString *next, CGSize size,
                       SGLyricsClipStyle style, SGLyricsClipFont face, CGFloat fontScale) {
    BOOL poster = style == SGLyricsClipStylePoster;
    CGFloat tint[] = {0.045, 0.045, 0.055};
    if (poster) tintOf(cover, tint);
    CGContextSetRGBFillColor(context, tint[0], tint[1], tint[2], 1);
    CGContextFillRect(context, (CGRect){CGPointZero, size});
    if (style == SGLyricsClipChat) {
        drawChat(context, line, next, size, face, fontScale);
        return;
    }
    if (style == SGLyricsClipRecord) drawRecord(context, cover, size);
    if (!line.length && !next.length) return;
    typedef struct { CGFloat font, column, tallest, smallest, nextSize, nextAlpha; } Layout;
    Layout layout = poster ? (Layout){0.085, 0.52, 0.42, 0.35, 0.5, 0.7} : (Layout){0.052, 0.52, 0.2, 0.45, 0.8, 0.5};
    CGFloat width = round(size.width * layout.column), fontSize = size.width * layout.font * fontScale;
    CGSize fits = CGSizeZero;
    NSMutableAttributedString *words = nil;
    for (CGFloat scale = 1; scale >= layout.smallest - 0.01; scale -= 0.1) {
        words = [NSMutableAttributedString new];
        NSDictionary *lit = attributesFor(style, face, YES, fontSize * scale, 1);
        if (line.length) [words appendAttributedString:[[NSAttributedString alloc] initWithString:line attributes:lit]];
        if (next.length) {
            NSDictionary *attributes = attributesFor(style, face, NO, fontSize * scale * layout.nextSize, layout.nextAlpha);
            NSString *text = words.length ? [@"\n" stringByAppendingString:next] : next;
            [words appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:attributes]];
        }
        fits = sizeOf(words, width);
        if (fits.height <= size.height * layout.tallest && !(poster && scale > 0.65 && breaksAWord(line, lit, width))) break;
    }
    CGFloat height = ceil(MIN(fits.height, size.height * layout.tallest)) + 1;
    CGFloat bottom = poster ? (size.height - height) / 2 : size.height * (1 - kRecordWordsTop) - height;
    CGRect box = CGRectMake(round((size.width - width) / 2), round(bottom), width, height);
    drawIn(context, words, box, poster ? (rightToLeft(line ?: next) ? 1 : 0) : 0.5);
}

// What goes over the backdrop: a scene's picture, or the words; Over the artwork's under their scrim when it has no
// backdrop, as the cover then shows sharp.
BOOL SGLyricsClipNewPicture(CGImageRef backdrop, CGImageRef cover, NSString *previous, NSString *line, NSString *translation,
                            NSString *next, CGSize size, SGLyricsClipStyle style, SGLyricsClipLayout layout, SGLyricsClipFont face, CGFloat fontScale, CGImageRef *picture) {
    if (SGLyricsClipHasDesign(style)) {
        CGContextRef context = SGLyricsClipNewContext(size, NULL, 0);
        if (!context) return NO;
        drawDesign(context, cover, line, line.length && translation.length ? translation : next, size, style, face, fontScale);
        *picture = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        return *picture != NULL;
    }
    if (SGLyricsClipIsScene(layout)) {
        *picture = newScene(cover, previous, line, next, size, layout, face, fontScale);
        return *picture != NULL;
    }
    BOOL over = layout == SGLyricsClipOverArtwork;
    return SGLyricsClipNewWords(over ? previous : nil, line, translation, next, size, layout, face, fontScale, over && !backdrop, NULL, picture);
}
