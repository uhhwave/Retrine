// Share cards (ShareCards.h): a 4:5 picture, the size a social post takes whole, of the song or of lines of its
// lyrics over its cover blurred and darkened, so white reads over any cover. What goes on it (the cover, the title
// and the artist as the player shows them) is read on the main thread; the drawing runs on a worker, and the share
// sheet comes up once it is done.
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import "Core/SGImageContext.h"
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Headers/SPTPlayer.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Player.h"
#import "ShareCards.h"

@implementation SGRLyricCardWord
@end

@implementation SGRLyricCardLine
- (BOOL)hasTiming {
    if (self.endMs > self.startMs) return YES;
    for (SGRLyricCardWord *word in self.words) {
        if (word.endMs > word.startMs) return YES;
    }
    return NO;
}
@end

static const CGSize kCardPixels = {1080, 1350};
static const CGFloat kMarginPixels = 96;
// The blurred cover overfills the card so its soft edges fall outside it. It is blurred this many pixels across,
// which loses nothing the blur keeps, by a radius of this share of that.
static const CGFloat kBackdropOverfill = 1.15, kBlurPixels = 256, kBlurRadiusShare = 1.0 / 12;
static const CGFloat kLyricShade = 0.38, kSongShade = 0.32;   // black over the blurred cover
static const CGFloat kDimText = 0.72;   // the artist's and the pronunciation's white

// The lyric card: the cover small at the top with the title and the artist beside it, the lines under them.
static const CGFloat kThumbPixels = 132, kThumbRadius = 18, kThumbGap = 32, kHeaderLineGap = 6;
static const CGFloat kHeaderTitlePoints = 42, kHeaderArtistPoints = 34;
static const CGFloat kLinesTopGap = 72;
// The lines are set as large as the room lets them be, from the first size down to the last.
static const CGFloat kLinesLargestPoints = 76, kLinesSmallestPoints = 30, kLinesStepPoints = 4;
static const CGFloat kPronunciationShare = 0.62, kLineSpacingShare = 0.12, kParagraphSpacingShare = 0.45;

// The song card: the cover large and rounded over its shadow, the title and the artist centred under it.
static const CGFloat kArtPixels = 720, kArtTop = 170, kArtRadius = 40, kArtShadowDrop = 30, kArtShadowBlur = 60, kArtShadow = 0.55;
static const CGFloat kPlaceholderWhite = 0.12;   // where a track has no cover in yet
static const CGFloat kSongTitlePoints = 64, kSongArtistPoints = 42, kSongTextTop = 70, kSongTextGap = 12, kSongSideMargin = 80;
static const NSUInteger kSongTitleLines = 2;

// The playing track's cover as the redesign has it, nil until that track's own picture is in.
static UIImage *playingCover(void) {
    NSString *uri = nil;
    UIImage *cover = SGRNowPlayingArtwork(&uri, NULL);
    NSString *playing = SGURIString(SGPlayerState().track.URI);
    return playing.length && [uri isEqualToString:playing] ? cover : nil;
}

// The title and the artist as the player shows them, simplified or translated as the Lyrics page sets.
static void songText(SPTPlayerTrack *track, NSString *trackID, NSString **title, NSString **artist) {
    *title = SGRShownTitle(trackID, track.trackTitle, track.artistName, artist);
}

// Snapshot the display-dependent range on main. The worker draws strings and
// images into private bitmap contexts; it never needs a view or a screen.
static UIGraphicsImageRendererFormat *cardFormat(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    return format;
}

static UIImage *blurred(UIImage *cover, UIGraphicsImageRendererFormat *format) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kBlurPixels, kBlurPixels) format:format];
    UIImage *small = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [cover drawInRect:CGRectMake(0, 0, kBlurPixels, kBlurPixels)];
    }];
    CIImage *input = [CIImage imageWithCGImage:small.CGImage];
    CIFilter *blur = [CIFilter filterWithName:@"CIGaussianBlur"];
    [blur setValue:input.imageByClampingToExtent forKey:kCIInputImageKey];
    [blur setValue:@(kBlurPixels * kBlurRadiusShare) forKey:kCIInputRadiusKey];
    CIImage *output = [blur.outputImage imageByCroppingToRect:input.extent];
    CGImageRef image = output ? [SGOneOffImageContext() createCGImage:output fromRect:input.extent] : NULL;
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result;
}

// Black, then the cover blurred over the whole card and darkened by `shade`.
static void drawBackdrop(UIImage *cover, CGFloat shade, UIGraphicsImageRendererFormat *format) {
    CGRect bounds = {CGPointZero, kCardPixels};
    [UIColor.blackColor setFill];
    UIRectFill(bounds);
    UIImage *back = cover ? blurred(cover, format) : nil;
    if (!back) return;
    CGFloat side = MAX(kCardPixels.width, kCardPixels.height) * kBackdropOverfill;
    [back drawInRect:CGRectMake((kCardPixels.width - side) / 2, (kCardPixels.height - side) / 2, side, side)];
    [[UIColor colorWithWhite:0 alpha:shade] setFill];
    UIRectFillUsingBlendMode(bounds, kCGBlendModeNormal);
}

static void drawRounded(UIImage *cover, CGRect rect, CGFloat radius, CGContextRef context) {
    CGContextSaveGState(context);
    [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] addClip];
    if (cover) {
        [cover drawInRect:rect];
    } else {
        [[UIColor colorWithWhite:1 alpha:kPlaceholderWhite] setFill];
        UIRectFill(rect);
    }
    CGContextRestoreGState(context);
}

// Each line a paragraph against its own side, its pronunciation on a line of the same paragraph (U+2028) so the two
// keep to one side and the room between lines falls after the pair.
static NSAttributedString *linesText(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, CGFloat points) {
    NSMutableAttributedString *text = [NSMutableAttributedString new];
    UIFont *words = [UIFont systemFontOfSize:points weight:UIFontWeightHeavy];
    UIFont *spoken = [UIFont systemFontOfSize:round(points * kPronunciationShare) weight:UIFontWeightSemibold];
    for (NSUInteger i = 0; i < lines.count; i++) {
        SGRLyricCardLine *line = lines[i];
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.alignment = line.rightToLeft ? NSTextAlignmentRight : NSTextAlignmentLeft;
        style.baseWritingDirection = line.rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
        style.lineSpacing = points * kLineSpacingShare;
        style.paragraphSpacing = points * kParagraphSpacingShare;
        NSString *reading = pronunciation ? line.pronunciation : nil;
        NSUInteger start = text.length;
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:line.text attributes:@{
            NSFontAttributeName: words, NSForegroundColorAttributeName: UIColor.whiteColor}]];
        if (reading.length) {
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\u2028" stringByAppendingString:reading] attributes:@{
                NSFontAttributeName: spoken, NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:kDimText]}]];
        }
        if (i + 1 < lines.count) [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{NSFontAttributeName: words}]];
        [text addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(start, text.length - start)];
    }
    return text;
}

static NSDictionary *oneLine(UIFont *font, UIColor *color, NSTextAlignment alignment) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = alignment;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    return @{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: style};
}

// `rightToLeft`: the phone's language reads right to left, so the cover leads from the right.
static UIImage *lyricCardImage(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, NSString *title, NSString *artist,
                               UIImage *cover, BOOL rightToLeft, UIGraphicsImageRendererFormat *format) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:kCardPixels format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        drawBackdrop(cover, kLyricShade, format);
        CGFloat width = kCardPixels.width;
        CGRect thumb = CGRectMake(rightToLeft ? width - kMarginPixels - kThumbPixels : kMarginPixels, kMarginPixels, kThumbPixels, kThumbPixels);
        drawRounded(cover, thumb, kThumbRadius, context.CGContext);
        CGFloat textWidth = width - 2 * kMarginPixels - kThumbPixels - kThumbGap;
        CGFloat textLeft = rightToLeft ? kMarginPixels : CGRectGetMaxX(thumb) + kThumbGap;
        UIFont *titleFont = [UIFont systemFontOfSize:kHeaderTitlePoints weight:UIFontWeightBold];
        UIFont *artistFont = [UIFont systemFontOfSize:kHeaderArtistPoints weight:UIFontWeightMedium];
        CGFloat titleHeight = ceil(titleFont.lineHeight), artistHeight = ceil(artistFont.lineHeight);
        CGFloat titleTop = CGRectGetMinY(thumb) + (kThumbPixels - titleHeight - kHeaderLineGap - artistHeight) / 2;
        NSTextAlignment side = rightToLeft ? NSTextAlignmentRight : NSTextAlignmentLeft;
        [(title ?: @"") drawInRect:CGRectMake(textLeft, titleTop, textWidth, titleHeight) withAttributes:oneLine(titleFont, UIColor.whiteColor, side)];
        [(artist ?: @"") drawInRect:CGRectMake(textLeft, titleTop + titleHeight + kHeaderLineGap, textWidth, artistHeight)
                     withAttributes:oneLine(artistFont, [UIColor colorWithWhite:1 alpha:kDimText], side)];

        // The lines centred in the room under the header, as large as it lets them be.
        CGFloat top = CGRectGetMaxY(thumb) + kLinesTopGap;
        CGRect room = CGRectMake(kMarginPixels, top, width - 2 * kMarginPixels, kCardPixels.height - kMarginPixels - top);
        NSAttributedString *text = nil;
        CGFloat used = 0;
        for (CGFloat points = kLinesLargestPoints; points >= kLinesSmallestPoints; points -= kLinesStepPoints) {
            text = linesText(lines, pronunciation, points);
            used = ceil([text boundingRectWithSize:CGSizeMake(room.size.width, CGFLOAT_MAX)
                                           options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height);
            if (used <= room.size.height) break;
        }
        CGFloat y = top + MAX(0, (room.size.height - used) / 2);
        [text drawWithRect:CGRectMake(room.origin.x, y, room.size.width, CGRectGetMaxY(room) - y)
                   options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine context:nil];
    }];
}

static UIImage *songCardImage(UIImage *cover, NSString *title, NSString *artist, UIGraphicsImageRendererFormat *format) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:kCardPixels format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        drawBackdrop(cover, kSongShade, format);
        CGContextRef cg = context.CGContext;
        CGRect art = CGRectMake((kCardPixels.width - kArtPixels) / 2, kArtTop, kArtPixels, kArtPixels);
        CGContextSaveGState(cg);
        CGContextSetShadowWithColor(cg, CGSizeMake(0, kArtShadowDrop), kArtShadowBlur, [UIColor colorWithWhite:0 alpha:kArtShadow].CGColor);
        [UIColor.blackColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:art cornerRadius:kArtRadius] fill];
        CGContextRestoreGState(cg);
        drawRounded(cover, art, kArtRadius, cg);

        NSMutableParagraphStyle *centred = [NSMutableParagraphStyle new];
        centred.alignment = NSTextAlignmentCenter;
        UIFont *titleFont = [UIFont systemFontOfSize:kSongTitlePoints weight:UIFontWeightHeavy];
        NSAttributedString *shownTitle = [[NSAttributedString alloc] initWithString:title ?: @"" attributes:@{
            NSFontAttributeName: titleFont, NSForegroundColorAttributeName: UIColor.whiteColor, NSParagraphStyleAttributeName: centred}];
        CGFloat textWidth = kCardPixels.width - 2 * kSongSideMargin, textTop = CGRectGetMaxY(art) + kSongTextTop;
        CGRect titleRoom = CGRectMake(kSongSideMargin, textTop, textWidth, ceil(titleFont.lineHeight * kSongTitleLines));
        NSStringDrawingOptions options = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine;
        CGFloat titleHeight = MIN(titleRoom.size.height, ceil([shownTitle boundingRectWithSize:CGSizeMake(textWidth, CGFLOAT_MAX)
                                                                                      options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height));
        [shownTitle drawWithRect:titleRoom options:options context:nil];
        UIFont *artistFont = [UIFont systemFontOfSize:kSongArtistPoints weight:UIFontWeightSemibold];
        [(artist ?: @"") drawInRect:CGRectMake(kSongSideMargin, textTop + titleHeight + kSongTextGap, textWidth, ceil(artistFont.lineHeight))
                     withAttributes:oneLine(artistFont, [UIColor colorWithWhite:1 alpha:kDimText], NSTextAlignmentCenter)];
    }];
}

// The share sheet with the card, on `host` (the top controller when nil), from `item` or else `source`.
static void presentCard(UIImage *card, UIViewController *host, UIView *source, UIBarButtonItem *item, void (^done)(BOOL shared)) {
    UIViewController *presenter = host ?: SGTopController();
    if (!presenter) {
        SGLog(@"share card: no controller to present the share sheet on");
        if (done) done(NO);
        return;
    }
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[card] applicationActivities:nil];
    if (item) {
        sheet.popoverPresentationController.barButtonItem = item;
    } else {
        UIView *anchor = source.window ? source : presenter.view;
        sheet.popoverPresentationController.sourceView = anchor;
        sheet.popoverPresentationController.sourceRect = anchor.bounds;
    }
    sheet.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        if (done) done(completed);
    };
    SGPresentDark(sheet);
    [presenter presentViewController:sheet animated:YES completion:nil];
}

void SGRShareSongCard(UIView *source) {
    SPTPlayerTrack *track = SGPlayerState().track;
    if (!track) return;
    NSString *title = nil, *artist = nil;
    songText(track, SGKaraokePlayingTrack(), &title, &artist);
    UIImage *cover = playingCover();
    __weak UIView *anchor = source;
    UIGraphicsImageRendererFormat *format = cardFormat();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
        UIImage *card = songCardImage(cover, title, artist, format);
        CFAbsoluteTime took = CFAbsoluteTimeGetCurrent() - began;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"share card: the song's, %@ cover, drawn in %.0f ms", cover ? @"with its" : @"without a", took * 1000);
            presentCard(card, nil, anchor, nil, nil);
        });
    });
}

void SGRShareLyricCard(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, NSString *trackID, UIViewController *host,
                       UIBarButtonItem *item, void (^done)(BOOL shared)) {
    NSString *title = nil, *artist = nil;
    songText(SGKaraokeTrackFor(trackID), trackID, &title, &artist);
    UIImage *cover = [trackID isEqualToString:SGKaraokePlayingTrack()] ? playingCover() : nil;
    BOOL rightToLeft = UIApplication.sharedApplication.userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSArray<SGRLyricCardLine *> *shown = [lines copy];
    __weak UIViewController *presenter = host;
    UIGraphicsImageRendererFormat *format = cardFormat();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
        UIImage *card = lyricCardImage(shown, pronunciation, title, artist, cover, rightToLeft, format);
        CFAbsoluteTime took = CFAbsoluteTimeGetCurrent() - began;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIViewController *on = presenter;
            if (!on.view.window) {
                if (done) done(NO);
                return;
            }
            SGLog(@"share card: %lu lines of the lyrics, pronunciation %@, drawn in %.0f ms", (unsigned long)shown.count,
                  pronunciation ? @"on" : @"off", took * 1000);
            presentCard(card, on, nil, item, done);
        });
    });
}

#pragma mark - Lyric Card Video Export

static const NSInteger kVideoWidth = 720, kVideoHeight = 900, kVideoFPS = 30;
static const CGFloat kVideoScale = 720.0 / 1080.0;
static const double kVideoLeadInSeconds = 0.4, kVideoHoldOutSeconds = 0.6;
static const double kVideoMinDurationSeconds = 2.0, kVideoMaxDurationSeconds = 18.0;
static const double kVideoMaxGapMs = 1200.0, kVideoDefaultLineMs = 2400.0;
static const CGFloat kVideoLinesLargestPoints = 52, kVideoLinesSmallestPoints = 20, kVideoLinesStepPoints = 2;
static const CGFloat kVideoMarkHeight = 44, kVideoMarkFontPoints = 20;
static const CGFloat kVideoUpcomingAlpha = 0.36, kVideoPastAlpha = 0.84, kVideoActiveWordIdleAlpha = 0.46;
static const CGFloat kVideoPronUpcomingAlpha = 0.28, kVideoPronActiveAlpha = 0.78, kVideoPronPastAlpha = 0.58;
static const CGFloat kVideoActiveScaleBoost = 0.028, kVideoGlowBlur = 10, kVideoGlowAlpha = 0.34;
static const double kVideoEaseWindowMs = 180.0;
static const NSInteger kVideoBitRate = 3500000;

@interface _SGRVideoWord : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) double startMs, endMs;
@property (nonatomic) BOOL joined;
@end

@implementation _SGRVideoWord
@end

@interface _SGRVideoLine : NSObject
@property (nonatomic, strong) SGRLyricCardLine *source;
@property (nonatomic) double startMs, endMs;
@property (nonatomic, copy) NSArray<_SGRVideoWord *> *words;
@property (nonatomic) BOOL hasWordTiming;
@property (nonatomic) CGRect frame;
@end

@implementation _SGRVideoLine
@end

static double clamp01(double v) {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

static double smoothstep01(double v) {
    double t = clamp01(v);
    return t * t * (3.0 - 2.0 * t);
}

static UIImage *blurredOffMain(UIImage *cover) {
    if (!cover.CGImage) return nil;
    size_t side = (size_t)kBlurPixels;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, side, side, 8, side * 4, cs,
                                             (CGBitmapInfo)(kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst));
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, side, side), cover.CGImage);
    CGImageRef smallCG = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!smallCG) return nil;
    CIImage *input = [CIImage imageWithCGImage:smallCG];
    CGImageRelease(smallCG);
    CIFilter *blur = [CIFilter filterWithName:@"CIGaussianBlur"];
    [blur setValue:input.imageByClampingToExtent forKey:kCIInputImageKey];
    [blur setValue:@(kBlurPixels * kBlurRadiusShare) forKey:kCIInputRadiusKey];
    CIImage *output = [blur.outputImage imageByCroppingToRect:input.extent];
    CGImageRef image = output ? [SGOneOffImageContext() createCGImage:output fromRect:input.extent] : NULL;
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result;
}

static NSArray<_SGRVideoLine *> *buildVideoTimeline(NSArray<SGRLyricCardLine *> *lines, double *outSpanSeconds) {
    NSMutableArray<_SGRVideoLine *> *timeline = [NSMutableArray arrayWithCapacity:lines.count];
    double cursorMs = 0;
    BOOL hasAnchor = NO;
    double prevRawEnd = 0;
    for (SGRLyricCardLine *line in lines) {
        double rawStart = (double)line.startMs;
        double rawEnd = (double)line.endMs;
        BOOL timed = rawEnd > rawStart;
        if (!timed && line.words.count) {
            double minW = DBL_MAX, maxW = -DBL_MAX;
            for (SGRLyricCardWord *w in line.words) {
                if (w.endMs > w.startMs) {
                    if (w.startMs < minW) minW = w.startMs;
                    if (w.endMs > maxW) maxW = w.endMs;
                }
            }
            if (maxW > minW) {
                rawStart = minW;
                rawEnd = maxW;
                timed = YES;
            }
        }
        double normStart = 0, normEnd = 0, shift = 0;
        if (timed) {
            if (!hasAnchor) {
                normStart = 0;
                hasAnchor = YES;
            } else {
                double gap = rawStart - prevRawEnd;
                if (gap < 0) gap = 0;
                else if (gap > kVideoMaxGapMs) gap = kVideoMaxGapMs;
                normStart = cursorMs + gap;
            }
            double dur = MAX(300.0, rawEnd - rawStart);
            normEnd = normStart + dur;
            shift = normStart - rawStart;
            prevRawEnd = rawEnd;
        } else {
            normStart = cursorMs;
            normEnd = normStart + kVideoDefaultLineMs;
            shift = normStart;
            prevRawEnd = normEnd;
        }
        cursorMs = normEnd;
        _SGRVideoLine *item = [_SGRVideoLine new];
        item.source = line;
        item.startMs = normStart;
        item.endMs = normEnd;
        if (line.words.count) {
            NSMutableArray<_SGRVideoWord *> *ws = [NSMutableArray arrayWithCapacity:line.words.count];
            BOOL anyWordTimed = NO;
            for (SGRLyricCardWord *w in line.words) {
                if (!w.text.length) continue;
                _SGRVideoWord *vw = [_SGRVideoWord new];
                vw.text = w.text;
                vw.joined = w.joined;
                if (w.endMs > w.startMs) {
                    vw.startMs = w.startMs + shift;
                    vw.endMs = w.endMs + shift;
                    anyWordTimed = YES;
                } else {
                    vw.startMs = normStart;
                    vw.endMs = normEnd;
                }
                [ws addObject:vw];
            }
            item.words = ws;
            item.hasWordTiming = anyWordTimed;
        }
        [timeline addObject:item];
    }
    if (outSpanSeconds) *outSpanSeconds = cursorMs / 1000.0;
    return timeline;
}

static NSMutableParagraphStyle *videoLineParagraphStyle(SGRLyricCardLine *line, CGFloat points) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = line.rightToLeft ? NSTextAlignmentRight : NSTextAlignmentLeft;
    style.baseWritingDirection = line.rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
    style.lineSpacing = points * kLineSpacingShare;
    return style;
}

static NSAttributedString *measureVideoLineText(_SGRVideoLine *item, BOOL pronunciation, UIFont *wordsFont, UIFont *spokenFont) {
    NSMutableAttributedString *text = [NSMutableAttributedString new];
    SGRLyricCardLine *line = item.source;
    NSString *body = line.text ?: @"";
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:body attributes:@{
        NSFontAttributeName: wordsFont, NSForegroundColorAttributeName: UIColor.whiteColor}]];
    NSString *reading = pronunciation ? line.pronunciation : nil;
    if (reading.length) {
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\u2028" stringByAppendingString:reading] attributes:@{
            NSFontAttributeName: spokenFont, NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:kDimText]}]];
    }
    [text addAttribute:NSParagraphStyleAttributeName value:videoLineParagraphStyle(line, wordsFont.pointSize)
                 range:NSMakeRange(0, text.length)];
    return text;
}

static CGFloat layoutVideoLines(NSArray<_SGRVideoLine *> *timeline, BOOL pronunciation, CGRect room) {
    CGFloat chosenPoints = kVideoLinesSmallestPoints;
    CGFloat totalUsed = 0;
    for (CGFloat points = kVideoLinesLargestPoints; points >= kVideoLinesSmallestPoints; points -= kVideoLinesStepPoints) {
        UIFont *wordsFont = [UIFont systemFontOfSize:points weight:UIFontWeightHeavy];
        UIFont *spokenFont = [UIFont systemFontOfSize:round(points * kPronunciationShare) weight:UIFontWeightSemibold];
        CGFloat gap = points * kParagraphSpacingShare;
        CGFloat used = 0;
        for (NSUInteger i = 0; i < timeline.count; i++) {
            NSAttributedString *measured = measureVideoLineText(timeline[i], pronunciation, wordsFont, spokenFont);
            CGFloat h = ceil([measured boundingRectWithSize:CGSizeMake(room.size.width, CGFLOAT_MAX)
                                                    options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height);
            used += h;
            if (i + 1 < timeline.count) used += gap;
        }
        chosenPoints = points;
        totalUsed = used;
        if (used <= room.size.height) break;
    }
    UIFont *wordsFont = [UIFont systemFontOfSize:chosenPoints weight:UIFontWeightHeavy];
    UIFont *spokenFont = [UIFont systemFontOfSize:round(chosenPoints * kPronunciationShare) weight:UIFontWeightSemibold];
    CGFloat gap = chosenPoints * kParagraphSpacingShare;
    CGFloat y = room.origin.y + MAX(0, (room.size.height - totalUsed) / 2.0);
    for (NSUInteger i = 0; i < timeline.count; i++) {
        NSAttributedString *measured = measureVideoLineText(timeline[i], pronunciation, wordsFont, spokenFont);
        CGFloat h = ceil([measured boundingRectWithSize:CGSizeMake(room.size.width, CGFLOAT_MAX)
                                                options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height);
        timeline[i].frame = CGRectMake(room.origin.x, y, room.size.width, h);
        y += h + gap;
    }
    return chosenPoints;
}

static NSAttributedString *styledVideoLineText(_SGRVideoLine *item, double lyricMs, BOOL pronunciation,
                                               UIFont *wordsFont, UIFont *spokenFont, CGFloat *outScale) {
    SGRLyricCardLine *line = item.source;
    BOOL upcoming = lyricMs < item.startMs;
    BOOL past = lyricMs > item.endMs;
    BOOL active = !upcoming && !past;

    CGFloat lift = 0;
    if (active) {
        double inP = smoothstep01((lyricMs - item.startMs) / kVideoEaseWindowMs);
        double outP = smoothstep01((item.endMs - lyricMs) / kVideoEaseWindowMs);
        lift = (CGFloat)(MIN(inP, outP) * kVideoActiveScaleBoost);
    }
    if (outScale) *outScale = 1.0 + lift;

    NSMutableAttributedString *attr = [NSMutableAttributedString new];
    if (active && item.hasWordTiming && item.words.count) {
        for (NSUInteger i = 0; i < item.words.count; i++) {
            _SGRVideoWord *w = item.words[i];
            NSString *piece = (i > 0 && !w.joined) ? [@" " stringByAppendingString:w.text] : w.text;
            double dur = MAX(60.0, w.endMs - w.startMs);
            double progress = smoothstep01((lyricMs - w.startMs) / dur);
            CGFloat alpha = kVideoActiveWordIdleAlpha + (1.0 - kVideoActiveWordIdleAlpha) * (CGFloat)progress;
            NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                          wordsFont, NSFontAttributeName,
                                          [UIColor colorWithWhite:1 alpha:alpha], NSForegroundColorAttributeName, nil];
            if (progress > 0.05) {
                NSShadow *glow = [NSShadow new];
                glow.shadowColor = [UIColor colorWithWhite:1 alpha:kVideoGlowAlpha * (CGFloat)progress];
                glow.shadowBlurRadius = kVideoGlowBlur;
                glow.shadowOffset = CGSizeZero;
                attrs[NSShadowAttributeName] = glow;
            }
            [attr appendAttributedString:[[NSAttributedString alloc] initWithString:piece attributes:attrs]];
        }
    } else {
        CGFloat alpha = upcoming ? kVideoUpcomingAlpha : (past ? kVideoPastAlpha : 1.0);
        CGFloat glowFactor = 0;
        if (active) {
            double p = smoothstep01((lyricMs - item.startMs) / kVideoEaseWindowMs);
            alpha = kVideoActiveWordIdleAlpha + (1.0 - kVideoActiveWordIdleAlpha) * (CGFloat)p;
            glowFactor = (CGFloat)p;
        }
        NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                      wordsFont, NSFontAttributeName,
                                      [UIColor colorWithWhite:1 alpha:alpha], NSForegroundColorAttributeName, nil];
        if (glowFactor > 0.05) {
            NSShadow *glow = [NSShadow new];
            glow.shadowColor = [UIColor colorWithWhite:1 alpha:kVideoGlowAlpha * glowFactor];
            glow.shadowBlurRadius = kVideoGlowBlur;
            glow.shadowOffset = CGSizeZero;
            attrs[NSShadowAttributeName] = glow;
        }
        [attr appendAttributedString:[[NSAttributedString alloc] initWithString:line.text ?: @"" attributes:attrs]];
    }

    NSString *reading = pronunciation ? line.pronunciation : nil;
    if (reading.length) {
        CGFloat pronAlpha = upcoming ? kVideoPronUpcomingAlpha : (active ? kVideoPronActiveAlpha : kVideoPronPastAlpha);
        [attr appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\u2028" stringByAppendingString:reading] attributes:@{
            NSFontAttributeName: spokenFont,
            NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:pronAlpha]}]];
    }
    [attr addAttribute:NSParagraphStyleAttributeName value:videoLineParagraphStyle(line, wordsFont.pointSize)
                 range:NSMakeRange(0, attr.length)];
    return attr;
}

static void drawVideoFrame(CVPixelBufferRef pixelBuffer, CGColorSpaceRef colorSpace,
                           UIImage *blurredCover, UIImage *cover, NSString *title, NSString *artist,
                           BOOL rightToLeft, BOOL pronunciation, BOOL showMark,
                           NSArray<_SGRVideoLine *> *timeline, CGFloat linePoints,
                           double elapsedSeconds, double totalDuration, double lyricMs) {
    CVPixelBufferLockBaseAddress(pixelBuffer, 0);
    CGContextRef ctx = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pixelBuffer),
                                             kVideoWidth, kVideoHeight, 8,
                                             CVPixelBufferGetBytesPerRow(pixelBuffer), colorSpace,
                                             (CGBitmapInfo)(kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst));
    if (ctx) {
        CGContextTranslateCTM(ctx, 0, kVideoHeight);
        CGContextScaleCTM(ctx, 1, -1);
        UIGraphicsPushContext(ctx);

        CGRect bounds = CGRectMake(0, 0, kVideoWidth, kVideoHeight);
        [UIColor.blackColor setFill];
        UIRectFill(bounds);

        if (blurredCover) {
            double phase = totalDuration > 0 ? (2.0 * M_PI * elapsedSeconds / totalDuration) : 0;
            CGFloat overfill = kBackdropOverfill + 0.05 + 0.035 * (CGFloat)sin(phase);
            CGFloat driftX = 14.0 * (CGFloat)sin(phase);
            CGFloat driftY = 12.0 * (CGFloat)cos(phase * 0.5);
            CGFloat side = MAX(kVideoWidth, kVideoHeight) * overfill;
            CGRect backRect = CGRectMake((kVideoWidth - side) / 2.0 + driftX, (kVideoHeight - side) / 2.0 + driftY, side, side);
            [blurredCover drawInRect:backRect];
            [[UIColor colorWithWhite:0 alpha:kLyricShade] setFill];
            UIRectFillUsingBlendMode(bounds, kCGBlendModeNormal);
        }

        CGFloat margin = round(kMarginPixels * kVideoScale);
        CGFloat thumbSize = round(kThumbPixels * kVideoScale);
        CGFloat thumbRadius = round(kThumbRadius * kVideoScale);
        CGFloat thumbGap = round(kThumbGap * kVideoScale);
        CGFloat headerGap = round(kHeaderLineGap * kVideoScale);
        CGRect thumb = CGRectMake(rightToLeft ? kVideoWidth - margin - thumbSize : margin, margin, thumbSize, thumbSize);
        drawRounded(cover, thumb, thumbRadius, ctx);

        CGFloat textWidth = kVideoWidth - 2 * margin - thumbSize - thumbGap;
        CGFloat textLeft = rightToLeft ? margin : CGRectGetMaxX(thumb) + thumbGap;
        UIFont *titleFont = [UIFont systemFontOfSize:round(kHeaderTitlePoints * kVideoScale) weight:UIFontWeightBold];
        UIFont *artistFont = [UIFont systemFontOfSize:round(kHeaderArtistPoints * kVideoScale) weight:UIFontWeightMedium];
        CGFloat titleHeight = ceil(titleFont.lineHeight), artistHeight = ceil(artistFont.lineHeight);
        CGFloat titleTop = CGRectGetMinY(thumb) + (thumbSize - titleHeight - headerGap - artistHeight) / 2.0;
        NSTextAlignment side = rightToLeft ? NSTextAlignmentRight : NSTextAlignmentLeft;
        [(title ?: @"") drawInRect:CGRectMake(textLeft, titleTop, textWidth, titleHeight)
                    withAttributes:oneLine(titleFont, UIColor.whiteColor, side)];
        [(artist ?: @"") drawInRect:CGRectMake(textLeft, titleTop + titleHeight + headerGap, textWidth, artistHeight)
                     withAttributes:oneLine(artistFont, [UIColor colorWithWhite:1 alpha:kDimText], side)];

        UIFont *wordsFont = [UIFont systemFontOfSize:linePoints weight:UIFontWeightHeavy];
        UIFont *spokenFont = [UIFont systemFontOfSize:round(linePoints * kPronunciationShare) weight:UIFontWeightSemibold];
        for (_SGRVideoLine *item in timeline) {
            CGFloat scale = 1.0;
            NSAttributedString *attr = styledVideoLineText(item, lyricMs, pronunciation, wordsFont, spokenFont, &scale);
            CGContextSaveGState(ctx);
            if (scale > 1.0005) {
                CGFloat anchorX = item.source.rightToLeft ? CGRectGetMaxX(item.frame) : CGRectGetMinX(item.frame);
                CGFloat anchorY = CGRectGetMidY(item.frame);
                CGContextTranslateCTM(ctx, anchorX, anchorY);
                CGContextScaleCTM(ctx, scale, scale);
                CGContextTranslateCTM(ctx, -anchorX, -anchorY);
            }
            [attr drawWithRect:item.frame
                       options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine context:nil];
            CGContextRestoreGState(ctx);
        }

        if (showMark) {
            UIFont *markFont = [UIFont systemFontOfSize:kVideoMarkFontPoints weight:UIFontWeightSemibold];
            CGFloat markH = ceil(markFont.lineHeight);
            CGRect markRect = CGRectMake(margin, kVideoHeight - margin - markH + 10, kVideoWidth - 2 * margin, markH);
            [@"Retrine" drawInRect:markRect
                    withAttributes:oneLine(markFont, [UIColor colorWithWhite:1 alpha:0.52], NSTextAlignmentCenter)];
        }

        UIGraphicsPopContext();
        CGContextRelease(ctx);
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, 0);
}

void SGRWriteLyricCardVideo(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, BOOL showMark, NSString *title,
                            NSString *artist, UIImage *cover, BOOL rightToLeft, NSURL *destinationURL,
                            BOOL (^cancelled)(void), void (^done)(BOOL ok, NSError *error)) {
    NSArray<SGRLyricCardLine *> *shown = [lines copy];
    NSString *titleCopy = [title copy];
    NSString *artistCopy = [artist copy];
    NSURL *dest = [destinationURL copy];
    BOOL (^isCancelled)(void) = [cancelled copy];
    void (^completion)(BOOL, NSError *) = [done copy];

    dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0);
    dispatch_queue_t queue = dispatch_queue_create("app.retrine.sharecard.video", attr);
    dispatch_async(queue, ^{
        void (^finish)(BOOL, NSError *) = ^(BOOL ok, NSError *err) {
            if (!ok && dest) [NSFileManager.defaultManager removeItemAtURL:dest error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(ok, err);
            });
        };
        if (!shown.count || !dest) {
            finish(NO, [NSError errorWithDomain:@"SGRShareCards" code:1
                                       userInfo:@{NSLocalizedDescriptionKey: @"No lyric lines or destination URL."}]);
            return;
        }
        if (isCancelled && isCancelled()) {
            finish(NO, [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]);
            return;
        }

        [NSFileManager.defaultManager removeItemAtURL:dest error:nil];
        NSError *writerError = nil;
        AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:dest fileType:AVFileTypeMPEG4 error:&writerError];
        if (!writer || writerError) {
            finish(NO, writerError ?: [NSError errorWithDomain:@"SGRShareCards" code:2
                                                      userInfo:@{NSLocalizedDescriptionKey: @"Could not create video writer."}]);
            return;
        }

        NSDictionary *videoSettings = @{
            AVVideoCodecKey: AVVideoCodecTypeH264,
            AVVideoWidthKey: @(kVideoWidth),
            AVVideoHeightKey: @(kVideoHeight),
            AVVideoCompressionPropertiesKey: @{
                AVVideoAverageBitRateKey: @(kVideoBitRate),
                AVVideoExpectedSourceFrameRateKey: @(kVideoFPS),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            },
        };
        AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];
        input.expectsMediaDataInRealTime = NO;
        NSDictionary *pixelAttrs = @{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(kVideoWidth),
            (id)kCVPixelBufferHeightKey: @(kVideoHeight),
            (id)kCVPixelBufferCGImageCompatibilityKey: @YES,
            (id)kCVPixelBufferCGBitmapContextCompatibilityKey: @YES,
        };
        AVAssetWriterInputPixelBufferAdaptor *adaptor =
            [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
                                                                             sourcePixelBufferAttributes:pixelAttrs];
        if (![writer canAddInput:input]) {
            finish(NO, [NSError errorWithDomain:@"SGRShareCards" code:3
                                       userInfo:@{NSLocalizedDescriptionKey: @"Video writer rejected input."}]);
            return;
        }
        [writer addInput:input];
        if (![writer startWriting]) {
            finish(NO, writer.error ?: [NSError errorWithDomain:@"SGRShareCards" code:4
                                                       userInfo:@{NSLocalizedDescriptionKey: @"Video writer failed to start."}]);
            return;
        }
        [writer startSessionAtSourceTime:kCMTimeZero];

        UIImage *blurredCover = cover ? blurredOffMain(cover) : nil;
        double spanSeconds = 0;
        NSArray<_SGRVideoLine *> *timeline = buildVideoTimeline(shown, &spanSeconds);
        double rawDuration = kVideoLeadInSeconds + spanSeconds + kVideoHoldOutSeconds;
        double duration = MIN(kVideoMaxDurationSeconds, MAX(kVideoMinDurationSeconds, rawDuration));
        double timeScale = rawDuration > 0 ? (duration / rawDuration) : 1.0;
        NSInteger totalFrames = MAX(1, (NSInteger)llround(duration * kVideoFPS));

        CGFloat margin = round(kMarginPixels * kVideoScale);
        CGFloat thumbSize = round(kThumbPixels * kVideoScale);
        CGFloat linesTop = margin + thumbSize + round(kLinesTopGap * kVideoScale);
        CGFloat bottomReserve = margin + (showMark ? kVideoMarkHeight : 0);
        CGRect room = CGRectMake(margin, linesTop, kVideoWidth - 2 * margin, kVideoHeight - bottomReserve - linesTop);
        CGFloat linePoints = layoutVideoLines(timeline, pronunciation, room);

        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        __block NSInteger frameIndex = 0;
        __block BOOL finished = NO;
        [input requestMediaDataWhenReadyOnQueue:queue usingBlock:^{
            while (input.readyForMoreMediaData) {
                if (finished) return;
                if (isCancelled && isCancelled()) {
                    finished = YES;
                    CGColorSpaceRelease(colorSpace);
                    [writer cancelWriting];
                    finish(NO, [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]);
                    return;
                }
                if (frameIndex >= totalFrames) {
                    finished = YES;
                    CGColorSpaceRelease(colorSpace);
                    [input markAsFinished];
                    [writer finishWritingWithCompletionHandler:^{
                        BOOL ok = writer.status == AVAssetWriterStatusCompleted;
                        NSError *err = ok ? nil : (writer.error ?: [NSError errorWithDomain:@"SGRShareCards" code:5
                                                                                   userInfo:@{NSLocalizedDescriptionKey: @"Video export did not complete."}]);
                        finish(ok, err);
                    }];
                    return;
                }
                @autoreleasepool {
                    CVPixelBufferRef pixelBuffer = NULL;
                    CVReturn cvStatus = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool, &pixelBuffer);
                    if (cvStatus != kCVReturnSuccess || !pixelBuffer) {
                        finished = YES;
                        CGColorSpaceRelease(colorSpace);
                        [writer cancelWriting];
                        finish(NO, [NSError errorWithDomain:@"SGRShareCards" code:6
                                                   userInfo:@{NSLocalizedDescriptionKey: @"Could not allocate video pixel buffer."}]);
                        return;
                    }
                    double elapsed = (double)frameIndex / (double)kVideoFPS;
                    double mapped = elapsed / timeScale;
                    double lyricMs = (mapped - kVideoLeadInSeconds) * 1000.0;
                    drawVideoFrame(pixelBuffer, colorSpace, blurredCover, cover, titleCopy, artistCopy,
                                   rightToLeft, pronunciation, showMark, timeline, linePoints,
                                   elapsed, duration, lyricMs);
                    CMTime pts = CMTimeMake(frameIndex, kVideoFPS);
                    BOOL appended = [adaptor appendPixelBuffer:pixelBuffer withPresentationTime:pts];
                    CVPixelBufferRelease(pixelBuffer);
                    if (!appended) {
                        finished = YES;
                        CGColorSpaceRelease(colorSpace);
                        NSError *err = writer.error ?: [NSError errorWithDomain:@"SGRShareCards" code:7
                                                                       userInfo:@{NSLocalizedDescriptionKey: @"Failed to append video frame."}];
                        [writer cancelWriting];
                        finish(NO, err);
                        return;
                    }
                    frameIndex++;
                }
            }
        }];
    });
}

void SGRShareLyricCardVideo(NSArray<SGRLyricCardLine *> *lines, BOOL pronunciation, BOOL showMark, NSString *trackID,
                            UIViewController *host, UIBarButtonItem *item, BOOL (^cancelled)(void),
                            void (^done)(BOOL shared)) {
    NSString *title = nil, *artist = nil;
    songText(SGKaraokeTrackFor(trackID), trackID, &title, &artist);
    UIImage *cover = [trackID isEqualToString:SGKaraokePlayingTrack()] ? playingCover() : nil;
    BOOL rightToLeft = UIApplication.sharedApplication.userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSString *fileName = [NSString stringWithFormat:@"retrine-lyric-%@.mp4", NSUUID.UUID.UUIDString];
    NSURL *videoURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:fileName]];
    __weak UIViewController *presenter = host;
    BOOL (^isCancelled)(void) = [cancelled copy];
    CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
    SGRWriteLyricCardVideo(lines, pronunciation, showMark, title, artist, cover, rightToLeft, videoURL, isCancelled,
                           ^(BOOL ok, NSError *error) {
        UIViewController *on = presenter;
        if (!ok || !on.view.window || (isCancelled && isCancelled())) {
            [NSFileManager.defaultManager removeItemAtURL:videoURL error:nil];
            if (!ok && error && !([error.domain isEqualToString:NSCocoaErrorDomain] && error.code == NSUserCancelledError)) {
                SGLog(@"share card video: failed (%@)", error.localizedDescription);
            }
            if (done) done(NO);
            return;
        }
        SGLog(@"share card video: %lu lines rendered in %.0f ms", (unsigned long)lines.count,
              (CFAbsoluteTimeGetCurrent() - began) * 1000);
        UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[videoURL] applicationActivities:nil];
        if (item) {
            BOOL attached = [on.navigationItem.rightBarButtonItems containsObject:item]
                         || [on.navigationItem.leftBarButtonItems containsObject:item]
                         || [on.toolbarItems containsObject:item];
            if (!attached) {
                on.navigationItem.rightBarButtonItem = item;
                [on.navigationController.navigationBar layoutIfNeeded];
            }
            sheet.popoverPresentationController.barButtonItem = item;
        } else {
            sheet.popoverPresentationController.sourceView = on.view;
            sheet.popoverPresentationController.sourceRect = on.view.bounds;
        }
        sheet.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *shareError) {
            [NSFileManager.defaultManager removeItemAtURL:videoURL error:nil];
            if (done) done(completed);
        };
        SGPresentDark(sheet);
        [on presentViewController:sheet animated:YES completion:nil];
    });
}
