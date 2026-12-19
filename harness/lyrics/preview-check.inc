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

static void vocalChecks(UIWindow *window) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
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
    [view removeFromSuperview];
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
    SGRKaraokeStyle *style = [[SGRKaraokeStyle alloc] initWithSize:30 order:@[@(SGRLyricsTextLyrics)] pronunciation:NO translation:NO romanised:NO];
    style.highlightRhymes = YES;
    NSArray *rooms;
    SGRKaraokeLineTops(lines, 360, style, 16, NO, &rooms);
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
    for (NSInteger mode = 0; mode < 3; mode++) {
        SGHarnessContrast = @(mode == 1);
        SGHarnessTransparency = @(mode == 2);
        SGRKaraokeLineView *a = render(lead), *b = render(other), *echo = [a valueForKey:@"backing"];
        for (NSString *role in @[@"dim", @"lit"]) {
            BOOL sung = [role isEqual:@"lit"];
            if (sung) {
                a.active = b.active = YES;
                [a showTime:350];
                [b showTime:3500];
            }
            UIColor *first = ink(a, role), *second = ink(b, role), *background = ink(echo, role);
            BOOL distinct = first && second && background && ![first isEqual:second] &&
                ![second isEqual:background] && ![first isEqual:background];
            for (SGRKaraokeLineView *row in @[a, b, echo]) {
                CGFloat alpha = CGColorGetAlpha(ink(row, role).CGColor) * row.alpha;
                distinct &= alpha >= (sung ? 0.79 : mode ? 0.65 : 0.35) && (sung || alpha < 0.8);
                if (sung) distinct &= ![[firstMotionWord(row) valueForKey:@"lit"] isHidden];
            }
            check(distinct, [NSString stringWithFormat:@"%@ lead, reply and backing inks stay distinct (%@)", role,
                             @[@"standard", @"Increase Contrast", @"Reduce Transparency"][mode]]);
        }
    }
    SGHarnessContrast = SGHarnessTransparency = nil;
    for (NSString *identifier in SGRLyricsStyleIDs()) {
        style.drawingStyle = SGRLyricsDrawingStyleForID(identifier);
        SGRKaraokeLineView *row = render(other);
        row.active = YES;
        [row showTime:2100];
        UIView *lit = [firstMotionWord(row) valueForKey:@"lit"];
        check(!lit.hidden && lit.layer.mask && underlined([[row valueForKey:@"words"] lastObject]),
              [NSString stringWithFormat:@"%@ preserves sweep and rhyme mark", identifier]);
    }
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
