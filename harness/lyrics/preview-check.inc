#import "Redesigned/Kit/SGRTokens.h"

extern NSNumber *SGHarnessContrast, *SGHarnessTransparency;
extern NSString *SGHarnessPicked;
extern SGLyricsRequestContext *SGHarnessPreviewRequest;
extern void (^SGHarnessPreviewReply)(SGLyricsResult *);

@interface SGRLyricsSearchController : UITableViewController
- (instancetype)initWithTrack:(NSString *)track;
@end

static BOOL underlined(UIView *word) {
    for (CALayer *mark in word.layer.sublayers) {
        if (mark.backgroundColor && CGColorGetAlpha(mark.backgroundColor) > 0 &&
            CGRectGetMaxY(mark.frame) == CGRectGetHeight(word.bounds) && mark.bounds.size.height < word.bounds.size.height / 4 &&
            mark.bounds.size.width > 0) return YES;
    }
    return NO;
}

static BOOL lyricInk(UIColor *color, NSInteger rgb, CGFloat alpha) {
    CGFloat r, g, b, a;
    return [color getRed:&r green:&g blue:&b alpha:&a] && fabs(a - alpha) < 0.001 &&
        ((lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255)) == rgb;
}

static void vocalChecks(UIWindow *window) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id palette = [defaults objectForKey:SGRKeyLyricsColors];
    [defaults removeObjectForKey:SGRKeyLyricsColors];
    id saved = [defaults objectForKey:SGRKeyLyricsRhymes];
    [defaults removeObjectForKey:SGRKeyLyricsRhymes];
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    HARNESS_AWAIT(window.windowScene && SGViewForegroundActive(root.view));
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithSampleLines:SGRLyricsSampleLines() length:SGRLyricsSampleLength()];
    view.frame = CGRectMake(0, 0, 360, 600);
    view.traitOverrides.displayScale = 2;
    [root.view addSubview:view];
    [view tick];
    UIView *(^lastWord)(void) = ^UIView *{
        return [[[view valueForKey:@"shown"][@1] valueForKey:@"words"] lastObject];
    };
    HARNESS_AWAIT(lastWord());
    check(!underlined(lastWord()), @"English rhymes are off by default");
    [defaults setBool:YES forKey:SGRKeyLyricsRhymes];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    check(extrasWait(^BOOL { return underlined(lastWord()); }), @"enabling rhymes live underlines the held night in the duet preview");
    SGRSetLyricsColorMode(SGRLyricsColorWhite);
    check(extrasWait(^BOOL {
        UILabel *word = [firstMotionWord([view valueForKey:@"shown"][@1]) valueForKey:@"lit"];
        return lyricInk(word.textColor, 0xFFFFFF, 1) && underlined(lastWord());
    }), @"All white recolors the live duet preview without losing rhymes");
    SGRSetLyricsColorMode(SGRLyricsColorCover);
    check([[[defaults dictionaryForKey:SGRKeyLyricsColors] objectForKey:@"mode"] isEqual:@3],
          @"Follow the cover persists after the three existing modes");
    for (UIColor *cover in @[UIColor.cyanColor, UIColor.yellowColor, UIColor.grayColor]) {
        SGRSetLyricsCoverColor(cover);
        check(extrasWait(^BOOL {
            UILabel *word = [firstMotionWord([view valueForKey:@"shown"][@1]) valueForKey:@"lit"];
            return lyricInk(word.textColor, cover == UIColor.cyanColor ? 0x27FFFF :
                cover == UIColor.yellowColor ? 0xFFFF00 : 0xFFFFFF, 1);
        }), @"live preview follows artwork and falls back to white for gray");
    }
    [view removeFromSuperview];
    SGRSetLyricsColorMode(SGRLyricsColorDefault);
    NSIndexSet *(^marks)(NSArray<NSString *> *) = ^NSIndexSet *(NSArray<NSString *> *texts) {
        NSArray *sheet = SGKaraokeStaticLines(texts);
        SGRKaraokeView *page = [[SGRKaraokeView alloc] initWithSampleLines:sheet length:12000];
        page.frame = CGRectMake(0, 0, 420, 700);
        page.traitOverrides.displayScale = 2;
        [root.view addSubview:page];
        autoTick(page);
        HARNESS_AWAIT([[page valueForKey:@"shown"] count] == texts.count);
        NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < texts.count; i++) {
            NSArray *words = [[page valueForKey:@"shown"][@(i)] valueForKey:@"words"];
            if (underlined(words.lastObject)) [indexes addIndex:i];
        }
        [page removeFromSuperview];
        return indexes;
    };
    NSIndexSet *mixed = marks(@[@"I watch the stars above the city every night",
                                @"You keep the window open for the morning light",
                                @"Me haces cantar", @"Me haces bailar"]);
    check([mixed isEqualToIndexSet:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]],
          @"English night/light rhyme, but Spanish cantar/bailar in the same sheet stay unmarked");
    check(!marks(@[@"Rue", @"Vue"]).count, @"inconclusive French lines do not inherit an English rhyme");
    if (saved) [defaults setObject:saved forKey:SGRKeyLyricsRhymes];
    else [defaults removeObjectForKey:SGRKeyLyricsRhymes];

    SGKaraokeLine *lead = sungLine(0, @"I wait in the rain");
    lead.backing = sungLine(0, @"Echo");
    SGKaraokeLine *other = sungLine(2000, @"Take the plane!");
    other.align = SGKaraokeAlignTrailing;
    NSArray *lines = @[lead, sungLine(1000, @"I look away"), other, sungLine(3000, @"나의 chain"),
                       sungLine(4000, @"I hear you"), sungLine(5000, @"We hear you"), sungLine(6000, @"the rain")];
    SGRKaraokeStyle *(^measure)(NSArray *) = ^SGRKaraokeStyle *(NSArray *song) {
        SGRKaraokeStyle *style = [[SGRKaraokeStyle alloc] initWithSize:30 order:@[@(SGRLyricsTextLyrics)] pronunciation:NO translation:NO romanised:NO];
        style.highlightRhymes = YES;
        NSArray *rooms;
        SGRKaraokeLineTops(song, 360, style, 16, NO, &rooms);
        return style;
    };
    SGRKaraokeStyle *style = measure(lines);
    SGRKaraokeLineView *(^render)(SGKaraokeLine *) = ^SGRKaraokeLineView *(SGKaraokeLine *line) {
        SGRKaraokeLineView *row = [[SGRKaraokeLineView alloc] initWithLine:line width:360 style:style under:nil blurred:NO sweepsEstimates:YES];
        row.traitOverrides.displayScale = 2;
        return row;
    };
    NSMutableIndexSet *marked = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < lines.count; i++) {
        NSArray *words = [render(lines[i]) valueForKey:@"words"];
        if (underlined(words.lastObject)) [marked addIndex:i];
        check(!underlined(words.firstObject), @"only the end word can be highlighted");
    }
    check(marked.count == 2 && [marked containsIndex:0] && [marked containsIndex:2],
          @"rain and plane rhyme across a line; foreign script, noise, repeats and distant words do not");
    UIColor *(^ink)(SGRKaraokeLineView *, NSString *) = ^UIColor *(SGRKaraokeLineView *row, NSString *role) {
        UILabel *glyph = [firstMotionWord(row) valueForKey:role];
        return glyph.textColor;
    };
    BOOL (^defaultSwatches)(void) = ^BOOL {
        return SGRLyricsVoiceRGB(SGRLyricsSolo) == 0xFFFFFF && SGRLyricsVoiceRGB(SGRLyricsLead) == 0xFFFFFF &&
               SGRLyricsVoiceRGB(SGRLyricsSecond) == 0xA8CCFF && SGRLyricsVoiceRGB(SGRLyricsBacking) == 0xFFFFFF;
    };
    check(defaultSwatches(), @"only the second voice has a tinted default swatch");
    SGRKaraokeStyle *soloStyle = measure(@[lead, lines[1]]);
    check(!soloStyle.duet, @"backing vocals alone do not make a duet");
    BOOL (^matches)(SGRKaraokeLineView *, NSInteger, CGFloat) = ^BOOL(SGRKaraokeLineView *row, NSInteger rgb, CGFloat dim) {
        return lyricInk(ink(row, @"lit"), rgb, 1) && lyricInk(ink(row, @"dim"), rgb, dim);
    };
    void (^checkPalette)(NSInteger, NSInteger, NSInteger, NSInteger, CGFloat, CGFloat) =
        ^(NSInteger solo, NSInteger main, NSInteger reply, NSInteger backing, CGFloat whiteDim, CGFloat tintDim) {
            CGFloat (^dim)(NSInteger) = ^CGFloat(NSInteger rgb) { return rgb == 0xFFFFFF ? whiteDim : tintDim; };
            SGRKaraokeLineView *single = [[SGRKaraokeLineView alloc] initWithLine:lead width:360 style:soloStyle under:nil blurred:NO sweepsEstimates:YES];
            single.traitOverrides.displayScale = 2;
            SGRKaraokeLineView *soloEcho = [single valueForKey:@"backing"];
            check(matches(single, solo, dim(solo)) && matches(soloEcho, backing, dim(backing)),
                  [NSString stringWithFormat:@"solo and backing ink in mode %ld", (long)SGRLyricsColorModeNow()]);
            SGRKaraokeLineView *a = render(lead), *b = render(other), *echo = [a valueForKey:@"backing"];
            a.active = b.active = YES;
            [a showTime:350];
            [b showTime:3500];
            check(matches(a, main, dim(main)) && matches(b, reply, dim(reply)) && matches(echo, backing, dim(backing)),
                  [NSString stringWithFormat:@"duet and backing ink in mode %ld", (long)SGRLyricsColorModeNow()]);
            for (SGRKaraokeLineView *row in @[a, b, echo])
                check(![[firstMotionWord(row) valueForKey:@"lit"] isHidden], @"sung ink is visible");
        };
    SGKaraokeLine *third = sungLine(3000, @"Third voice"), *chorus = sungLine(4000, @"Sing together");
    third.voice = @"v3"; third.voiceIndex = 2;
    chorus.voice = @"all"; chorus.voiceIndex = 3; chorus.groupNumber = 1; chorus.align = SGKaraokeAlignTrailing;
    check(style.duet, @"a trailing voice enables the duet layout");
    check(!SGRKaraokeSamePresentedLines(@[third], @[sungLine(3000, @"Third voice")]),
          @"a change of speaker color invalidates a leading row");
    NSArray<NSNumber *> *speakerColors = @[@0xA8CCFF, @0xFFB8C7, @0xE4D8FF, @0x9AE8D4, @0xFFD6B3,
                                    @0xD6E4FF, @0xBFE8FF, @0xF6C8FF, @0xFFDDF2, @0xA8CCFF];
    SGKaraokeLine *part = [third copy];
    for (NSUInteger i = 0; i < speakerColors.count; i++) {
        part.voiceIndex = i + 1;
        check(matches(render(part), speakerColors[i].integerValue, 0.49), @"each singer keeps a tinted waiting color through wraparound");
    }
    for (NSNumber *rgb in @[@0xE4D8FF, @0xD6E4FF, @0xFFDDF2, @0xE4D8FF]) {
        part.groupNumber++;
        check(matches(render(part), rgb.integerValue, 0.49), @"groups cycle independently of solo slots");
    }
    part.voiceIndex = 0; part.groupNumber = 1;
    check(matches(render(part), 0xFFFFFF, kExpectedWhiteWaitingAlpha), @"a group singing first retains lead ink");
    for (NSInteger mode = 0; mode < 3; mode++) {
        SGHarnessContrast = @(mode == 1);
        SGHarnessTransparency = @(mode == 2);
        checkPalette(0xFFFFFF, 0xFFFFFF, 0xA8CCFF, 0xFFFFFF, mode ? 0.7 : kExpectedWhiteWaitingAlpha, mode ? 0.7 : 0.49);
        check(matches(render(third), 0xFFB8C7, mode ? 0.7 : 0.49) && matches(render(chorus), 0xE4D8FF, mode ? 0.7 : 0.49),
              @"third and group ink stay readable with both accessibility options");
        SGRKaraokeLineView *a = render(lead), *echo = [a valueForKey:@"backing"];
        UILabel *main = [firstMotionWord(a) valueForKey:@"dim"], *back = [firstMotionWord(echo) valueForKey:@"dim"];
        check(back.font.pointSize < main.font.pointSize && CGRectGetMinY(echo.frame) > 0 &&
              fabs(echo.alpha - (mode ? 1 : 0.8)) < 0.001,
              [NSString stringWithFormat:@"white backing stays smaller below lead (%@)",
               @[@"standard", @"Increase Contrast", @"Reduce Transparency"][mode]]);
    }
    SGHarnessContrast = SGHarnessTransparency = @NO;
    for (NSString *identifier in SGRLyricsStyleIDs()) {
        style.drawingStyle = SGRLyricsDrawingStyleForID(identifier);
        for (SGKaraokeLine *line in @[lead, other]) {
            UIView *lit = [firstMotionWord(render(line)) valueForKey:@"lit"];
            UIColor *color;
            if ([lit isKindOfClass:UILabel.class]) {
                color = ((UILabel *)lit).textColor;
            } else {
                CAGradientLayer *gradient = (id)lit.layer.sublayers.firstObject;
                color = [UIColor colorWithCGColor:(__bridge CGColorRef)gradient.colors.firstObject];
            }
            BOOL plain = style.drawingStyle == SGRLyricsDrawingAppleMusic || style.drawingStyle == SGRLyricsDrawingOutline;
            check(line == other ? lyricInk(color, 0xA8CCFF, 1) : plain ? lyricInk(color, 0xFFFFFF, 1) : [color isEqual:SGRAccent()],
                  [NSString stringWithFormat:@"%@ automatic %@", identifier, line == other ? @"reply" : @"lead"]);
        }
    }
    style.drawingStyle = SGRLyricsDrawingAppleMusic;
    SGRSetLyricsColorMode(SGRLyricsColorWhite);
    checkPalette(0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, kExpectedWhiteWaitingAlpha, 0.49);
    id savedLook = [defaults objectForKey:SGRKeyLyricsLook];
    [defaults setObject:@{@"waitingInk":@1.8, @"harmonyInk":@0.6} forKey:SGRKeyLyricsLook];
    SGRKaraokeStyle *bright = measure(lines);
    [defaults setObject:savedLook forKey:SGRKeyLyricsLook];
    SGHarnessContrast = @YES;
    bright.drawingStyle = SGRLyricsDrawingShimmer;
    SGRKaraokeLineView *shimmer = [[SGRKaraokeLineView alloc] initWithLine:lead width:360 style:bright under:nil blurred:NO sweepsEstimates:YES];
    for (SGRKaraokeLineView *row in @[shimmer, [shimmer valueForKey:@"backing"]]) {
        UIView *lit = [firstMotionWord(row) valueForKey:@"lit"];
        CAGradientLayer *gradient = (id)lit.layer.sublayers.firstObject;
        CGFloat edge = 0, dim = CGColorGetAlpha(ink(row, @"dim").CGColor);
        BOOL white = [[UIColor colorWithCGColor:(__bridge CGColorRef)gradient.colors.firstObject] getWhite:&edge alpha:NULL];
        check(white && dim > 0.7 && dim < edge && fabs(edge - 0.9) < 0.001,
              @"maximum waiting ink stays below the white shimmer outside the highlight");
    }
    SGHarnessContrast = @NO;
    check(matches(render(third), 0xFFFFFF, kExpectedWhiteWaitingAlpha) &&
          matches(render(chorus), 0xFFFFFF, kExpectedWhiteWaitingAlpha), @"white overrides all singers");
    for (NSString *identifier in SGRLyricsStyleIDs()) {
        style.drawingStyle = SGRLyricsDrawingStyleForID(identifier);
        UIView *lit = [firstMotionWord(render(other)) valueForKey:@"lit"];
        if ([lit isKindOfClass:UILabel.class]) {
            check(lyricInk(((UILabel *)lit).textColor, 0xFFFFFF, 1), @"solid styles stay white");
        } else {
            CAGradientLayer *gradient = (id)lit.layer.sublayers.firstObject;
            BOOL neutral = gradient.colors.count > 0;
            for (id stop in gradient.colors) {
                CGFloat white;
                neutral &= [[UIColor colorWithCGColor:(__bridge CGColorRef)stop] getWhite:&white alpha:NULL] && white > 0.8;
            }
            check(neutral, @"All white gradients never introduce another hue");
        }
    }
    style.drawingStyle = SGRLyricsDrawingAppleMusic;
    SGRSetLyricsColorMode(SGRLyricsColorCover);
    SGRSetLyricsCoverColor([UIColor colorWithRed:0 green:0 blue:0.2 alpha:1]);
    checkPalette(0xCECEFF, 0xCECEFF, 0xCECEFF, 0xCECEFF, kExpectedWhiteWaitingAlpha, 0.78);
    check(matches(render(chorus), 0xCECEFF, 0.78), @"cover overrides group ink");
    SGHarnessContrast = @YES;
    check(matches(render(lead), 0xE1E1FF, 0.88), @"Increase Contrast brightens sung and waiting blue");
    SGHarnessContrast = @NO;
    SGHarnessTransparency = @YES;
    check(matches(render(other), 0xE1E1FF, 0.88), @"Reduce Transparency brightens sung and waiting blue");
    SGHarnessTransparency = @NO;
    SGRSetLyricsCoverColor([UIColor colorWithRed:0.5 green:0.35 blue:0.2 alpha:1]);
    check(matches(render(lead), 0xFFCA94, 0.78), @"dark tan becomes luminous gold over a warm backdrop");
    SGRSetLyricsCoverColor(UIColor.redColor);
    check(matches(render(lead), 0xFFC5C5, 0.78), @"saturated red stays bright and distinct from white");
    SGRSetLyricsCoverColor([UIColor colorWithRed:0.5 green:0.45 blue:0.45 alpha:1]);
    check(matches(render(lead), 0xFFFFFF, kExpectedWhiteWaitingAlpha), @"muted artwork falls back to white");
    SGRSetLyricsCoverColor(UIColor.blueColor);
    SGRSetLyricsCoverColor(nil);
    check(matches(render(other), 0xFFFFFF, kExpectedWhiteWaitingAlpha), @"missing artwork clears the previous hue");
    SGRSetLyricsColorMode(SGRLyricsColorCustom);
    SGRSetLyricsVoiceRGB(SGRLyricsSolo, 0x00FF00);
    SGRSetLyricsVoiceRGB(SGRLyricsLead, 0xFFFF00);
    SGRSetLyricsVoiceRGB(SGRLyricsSecond, 0x00FFFF);
    SGRSetLyricsVoiceRGB(SGRLyricsBacking, 0xFF99FF);
    checkPalette(0x00FF00, 0xFFFF00, 0x00FFFF, 0xFF99FF, kExpectedWhiteWaitingAlpha, 0.49);
    check(matches(render(third), 0xFFB8C7, 0.49) && matches(render(chorus), 0xE4D8FF, 0.49),
          @"custom duet picks leave extra singers and groups distinct");
    // The Catalyst harness doesn't install the global accent hook.
    SEL factory = @selector(colorWithRed:green:blue:alpha:);
    Method method = class_getClassMethod(UIColor.class, factory);
    IMP original = method_getImplementation(method);
    UIColor *accent = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return UIColor.purpleColor;
    }];
    IMP substitute = imp_implementationWithBlock(^UIColor *(Class cls, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
        if ((g > r && g > b) || (r < g && g < b)) return accent;
        return ((UIColor *(*)(Class, SEL, CGFloat, CGFloat, CGFloat, CGFloat))original)(cls, factory, r, g, b, a);
    });
    UIColor *greenCover = [UIColor colorWithRed:30./255 green:215./255 blue:96./255 alpha:1];
    method_setImplementation(method, substitute);
    @try {
        SGRSetLyricsColorMode(SGRLyricsColorDefault);
        SGHarnessContrast = @YES;
        bright.drawingStyle = SGRLyricsDrawingNeon;
        SGRKaraokeLineView *neon = [[SGRKaraokeLineView alloc] initWithLine:lead width:360 style:bright under:nil blurred:NO sweepsEstimates:YES];
        for (SGRKaraokeLineView *row in @[neon, [neon valueForKey:@"backing"]]) {
            CGFloat r, g, b, dim = CGColorGetAlpha(ink(row, @"dim").CGColor);
            BOOL rgb = [ink(row, @"lit") getRed:&r green:&g blue:&b alpha:NULL];
            check(rgb && r > g && b > g && dim > 0.2 && dim < 0.2126 * r + 0.7152 * g + 0.0722 * b,
                  @"maximum waiting white stays legible below a dark purple Neon accent");
        }
        SGHarnessContrast = @NO;
        SGRSetLyricsColorMode(SGRLyricsColorCover);
        SGRSetLyricsCoverColor(greenCover);
        check(matches(render(other), 0x4EFF8D, 0.78), @"bright green cover ink survives the global accent factory hook");
        SGRSetLyricsCoverColor(nil);
        SGRSetLyricsColorMode(SGRLyricsColorCustom);
        check(lyricInk(SGRLyricsVoiceColor(SGRLyricsSecond, SGRLyricsColorDefault, NO), 0xA8CCFF, 1),
              @"automatic sky blue survives the accent factory hook");
        for (NSNumber *green in @[@0x1ED760, @0x1DB954, @0x1FD661]) {
            NSInteger rgb = green.integerValue;
            SGRSetLyricsVoiceRGB(SGRLyricsSecond, rgb);
            UIColor *voice = SGRLyricsVoiceColor(SGRLyricsSecond, SGRLyricsColorCustom, NO);
            SGRKaraokeLineView *row = render(other);
            check(voice != accent && lyricInk(voice, rgb, 1) && lyricInk(ink(row, @"dim"), rgb, 0.49) &&
                  lyricInk(ink(row, @"lit"), rgb, 1),
                  [NSString stringWithFormat:@"custom #%06lX stays green under a purple accent", (long)rgb]);
        }
    } @finally {
        method_setImplementation(method, original);
        imp_removeBlock(substitute);
    }
    SGHarnessContrast = @YES;
    SGRSetLyricsVoiceRGB(SGRLyricsLead, 0);
    check(lyricInk(ink(render(lead), @"dim"), 0xB3B3B3, 0.7) && SGRLyricsVoiceRGB(SGRLyricsLead) == 0,
          @"Increase Contrast lifts black without rewriting the pick");
    SGHarnessContrast = @NO;
    for (NSString *identifier in SGRLyricsStyleIDs()) {
        style.drawingStyle = SGRLyricsDrawingStyleForID(identifier);
        SGRKaraokeLineView *row = render(other);
        row.active = YES;
        [row showTime:2100];
        UIView *lit = [firstMotionWord(row) valueForKey:@"lit"];
        check(!lit.hidden && lit.layer.mask && underlined([[row valueForKey:@"words"] lastObject]),
              [NSString stringWithFormat:@"%@ preserves sweep and rhyme mark", identifier]);
    }
    SGRResetLyricsColors();
    check(SGRLyricsColorModeNow() == SGRLyricsColorCustom && defaultSwatches(),
          @"reset restores the palette without leaving Custom");
    style.drawingStyle = SGRLyricsDrawingAppleMusic;
    checkPalette(0xFFFFFF, 0xFFFFFF, 0xA8CCFF, 0xFFFFFF, kExpectedWhiteWaitingAlpha, 0.49);
    SGHarnessContrast = SGHarnessTransparency = nil;
    for (id bad in @[@42, @{@"mode":@YES}, @{@"mode":@4}, @{@"mode":@2, @"second":@(-1)}]) {
        [defaults setObject:bad forKey:SGRKeyLyricsColors];
        check(SGRLyricsColorModeNow() == SGRLyricsColorDefault && defaultSwatches(),
              @"invalid palettes revert to automatic colors");
    }
    if (palette) [defaults setObject:palette forKey:SGRKeyLyricsColors];
    else [defaults removeObjectForKey:SGRKeyLyricsColors];
}

static void previewChecks(UIWindow *window) {
    vocalChecks(window);
    NSString *track = @"preview";
    SGRLyricsSearchController *search = [[SGRLyricsSearchController alloc] initWithTrack:track];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:search];
    nav.traitOverrides.displayScale = 2;
    window.rootViewController = nav;
    [window makeKeyAndVisible];
    HARNESS_AWAIT(search.view.window);
    UIView *(^preview)(void) = ^UIView *{
        NSIndexPath *row = [NSIndexPath indexPathForRow:0 inSection:search.tableView.numberOfSections - 1];
        [search.tableView.delegate tableView:search.tableView didSelectRowAtIndexPath:row];
        HARNESS_AWAIT(nav.topViewController != search && nav.topViewController.view.window && !nav.transitionCoordinator);
        return nav.topViewController.view;
    };
    UIView *plain = preview();
    HARNESS_AWAIT(extrasLabel(plain, @"First verse"));
    check(!SGHarnessPicked, @"LRCLIB plain sample is shown before any selection");
    [toolNamed(plain, @"+100") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    [toolNamed(plain, @"−10") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(SGLyricsTrackOffsetMs(track) == 90 && extrasLabel(plain, @"+90 ms") && !SGHarnessPicked,
          @"preview nudges only the current song without pinning");
    [toolNamed(plain, @"Reset") sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(!SGLyricsTrackOffsetMs(track), @"preview resets the offset");
    [toolNamed(plain, @"Use these lyrics") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([SGHarnessPicked isEqual:@"41"], @"Apply pins the previewed LRCLIB record");
    SGHarnessPicked = nil;
    [nav popViewControllerAnimated:NO];
    UISegmentedControl *catalog = (id)search.navigationItem.titleView;
    catalog.selectedSegmentIndex = 1;
    [catalog sendActionsForControlEvents:UIControlEventValueChanged];
    UIView *loading = preview();
    check(!toolNamed(loading, @"Use these lyrics").enabled, @"pending ALSong sheet cannot be pinned");
    [nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(!loading.window);
    check(SGHarnessPreviewRequest.cancelled, @"Back cancels the ALSong sheet request");
    UIView *timed = preview();
    SGLyricsResult *result = [SGLyricsResult new];
    result.karaokeLines = SGKaraokeEstimatedLines(@[@12000], @[@"Timed verse"]);
    SGHarnessPreviewReply(result);
    check(extrasLabel(timed, @"0:12   Timed verse") && !SGHarnessPicked, @"ALSong time and words appear before selection");
    [toolNamed(timed, @"Use these lyrics") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([SGHarnessPicked isEqual:@"42"], @"Apply pins the ALSong identifier");
    SGHarnessPreviewReply = nil;
    SGHarnessPreviewRequest = nil;
    SGHarnessPicked = nil;
}
