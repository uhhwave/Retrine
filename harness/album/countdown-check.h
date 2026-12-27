#import "Redesigned/Album/AlbumCountdown.h"
#import "Redesigned/Album/AlbumSpotifyCounts.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "prerelease-check.h"

@interface FixtureDeadline : NSDate
@property (nonatomic) NSTimeInterval remaining;
@end
@implementation FixtureDeadline
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)seconds { return self; }
- (NSTimeInterval)timeIntervalSinceReferenceDate { return 3000000000; }
- (NSTimeInterval)timeIntervalSinceNow { return _remaining; }
@end

extern NSData *countdownAlbumFixture;
static void checkReleaseMetadata(UIWindow *window) {
    setAlbumLaunchFlag(SGRKeyAlbumGenre, NO, NO);
    HARNESS_CHECK(SGRAlbumNotesWhere() == SGRAlbumNotesOff);
    AlbumPageFixture f = makeAlbumPageFixture(bottomBandedStaticCover());
    __attribute__((objc_precise_lifetime)) FixtureAlbumController *owner = [FixtureAlbumController new];
    owner.view = f.page;
    owner.restorationIdentifier = fixtureURI;
    f.page.traitOverrides.displayScale = 2;
    static char key;
    UIView *metadata = SGRFindByIdentifier(f.header, @"Components.UI.MetadataRow", &key);
    UILabel *label = (id)metadata.subviews.firstObject;
    label.text = @"2096";
    // Only the track number lookup has a response. The transport rejects a second request.
    countdownAlbumFixture = [@"{\"date\":{\"year\":2096,\"month\":2,\"day\":29,\"hour\":17,\"minute\":5},"
                     "\"disc\":[{\"track\":[{\"uri\":\"spotify:track:5673WA8EEUSPx1ir26lhGW\"}]}]}"
                     dataUsingEncoding:NSUTF8StringEncoding];
    [window addSubview:f.page];
    layoutAlbumFixture(f);
    UIStackView *stack = (id)f.element.superview;
    HARNESS_CHECK(stack.arrangedSubviews.count == 2);
    HARNESS_AWAIT(stack.arrangedSubviews.count == 3);
    UIView *badge = stack.arrangedSubviews[1];
    NSDate *release = [badge valueForKey:@"releaseDate"];
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    HARNESS_CHECK([release isEqual:[calendar dateWithEra:1 year:2096 month:2 day:29 hour:17 minute:5 second:0 nanosecond:0]]);
    NSTimer *timer = [badge valueForKey:@"timer"];
    layoutAlbumFixture(f);
    HARNESS_CHECK(timer.valid && stack.arrangedSubviews[1] == badge);
    setAlbumLaunchFlag(SGRKeyAlbumCountdown, NO, NO);
    layoutAlbumFixture(f);
    HARNESS_CHECK(!timer.valid && stack.arrangedSubviews.count == 2);
    setAlbumLaunchFlag(SGRKeyAlbumCountdown, YES, NO);
    layoutAlbumFixture(f);
    HARNESS_CHECK(stack.arrangedSubviews.count == 3);
    [f.page removeFromSuperview];
    NSLog(@"[harness] PASS year-only header, track metadata, notes and genre off, countdown off/on without another request");
    HARNESS_CHECK([SGRAlbumReleaseDate(@"2030-01-01T09:00:00+09:00") timeIntervalSince1970] == 1893456000);
    HARNESS_CHECK(!SGRAlbumReleaseDate(@{@"year":@2099, @"month":@2, @"day":@29}));
    HARNESS_CHECK(!SGRAlbumReleaseDate(@{@"year":@2099}));
}

static void checkCountdownLayout(UIWindow *window, BOOL full, BOOL beside) {
    setAlbumLaunchFlag(SGRKeyAlbumFullCover, full, NO);
    setAlbumLaunchFlag(SGRKeyCoverBeside, beside, NO);
    AlbumPageFixture f = makeAlbumPageFixture(bottomBandedStaticCover());
    __attribute__((objc_precise_lifetime)) FixtureAlbumController *owner = [FixtureAlbumController new];
    owner.view = f.page;
    f.page.traitOverrides.displayScale = 2;
    f.header.regularPad = beside;
    if (beside) f.page.frame = CGRectMake(0, 0, 820, 1000);
    [window addSubview:f.page];
    UIStackView *stack = (id)f.element.superview;
    static char key;
    UIView *metadata = SGRFindByIdentifier(f.header, @"Components.UI.MetadataRow", &key);
    UILabel *label = (id)metadata.subviews.firstObject;
    label.text = @"2007-02-01";
    layoutAlbumFixture(f); layoutAlbumFixture(f);
    HARNESS_CHECK(stack.arrangedSubviews.count == 2);
    CGRect original = f.element.frame, tracks = f.firstRow.frame;
    SGRHeaderInfo *info = nil;
    SGRStretchHero *hero = nil;
    findHeaderOverlays(f.header, &info, &hero);
    HARNESS_CHECK(info.sgr_coverBeside == beside);
    UIView *play = [info valueForKey:@"play"];
    UIButton *preSave = [[UIButton alloc] initWithFrame:CGRectMake(16, CGRectGetHeight(original) - 44, 100, 44)];
    [f.element addSubview:preSave];
    label.text = full ? @"Album · February 29, 2096" : @"2096-02-29";
    layoutAlbumFixture(f); layoutAlbumFixture(f);
    HARNESS_CHECK(stack.arrangedSubviews.count == 3);
    UIView *badge = stack.arrangedSubviews[1];
    HARNESS_CHECK([badge isKindOfClass:NSClassFromString(@"SGRAlbumCountdown")] && badge.bounds.size.height > 0);
    UIView *note = [SGRAlbumNoteView new];
    [note.heightAnchor constraintEqualToConstant:90].active = YES;
    [stack insertArrangedSubview:note atIndex:1];
    layoutAlbumFixture(f); layoutAlbumFixture(f);
    HARNESS_CHECK(CGRectGetMaxY([play convertRect:play.bounds toView:stack]) <= CGRectGetMinY(badge.frame));
    HARNESS_CHECK(CGRectGetMaxY([preSave convertRect:preSave.bounds toView:stack]) <= CGRectGetMinY(badge.frame));
    HARNESS_CHECK(CGRectGetMaxY(badge.frame) <= CGRectGetMinY(note.frame) && CGRectGetMaxY(note.frame) <= CGRectGetMinY(f.firstRow.frame));
    [note removeFromSuperview];
    setAlbumLaunchFlag(SGRKeyAlbumCountdown, NO, NO);
    layoutAlbumFixture(f);
    HARNESS_CHECK(!badge.superview);
    label.text = @"2007-02-01";
    setAlbumLaunchFlag(SGRKeyAlbumCountdown, YES, NO);
    layoutAlbumFixture(f); layoutAlbumFixture(f);
    HARNESS_CHECK(stack.arrangedSubviews.count == 2 && CGRectEqualToRect(original, f.element.frame) && CGRectEqualToRect(tracks, f.firstRow.frame));
    [f.page removeFromSuperview];
}

static void checkCountdown(UIWindow *window) {
    pinHeroDisplayScale(NSClassFromString(@"SGRAlbumHero"));
    HARNESS_CHECK(SGEnabled(SGRKeyAlbumCountdown));
    checkPrerelease(window);
    checkCountdownLayout(window, NO, NO);
    checkCountdownLayout(window, YES, NO);
    checkCountdownLayout(window, YES, YES);
    checkReleaseMetadata(window);
    __weak UIView *retired;
    NSTimer *timer;
    @autoreleasepool {
        FixtureAlbumController *owner = [FixtureAlbumController new];
        UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 360, 480)];
        scroll.traitOverrides.displayScale = 2;
        scroll.contentSize = CGSizeMake(360, 1200);
        owner.view = scroll;
        [window addSubview:scroll];
        UIView *item = [UIView new];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[item]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.frame = CGRectMake(0, 100, 360, 140);
        [scroll addSubview:stack];
        FixtureDeadline *deadline = [FixtureDeadline new];
        deadline.remaining = 183845;
        SGRAlbumCountdownUpdate(scroll, item, fixtureURI, nil, deadline);
        [stack layoutIfNeeded];
        UIView *badge = stack.arrangedSubviews.lastObject;
        UILabel *label = [badge valueForKey:@"label"];
        timer = [badge valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid && timer.timeInterval == 1 && [label.text isEqual:@"2d · 03h · 04m · 05s"]);
        deadline.remaining = 86399;
        [timer fire];
        HARNESS_CHECK([label.text isEqual:@"0d · 23h · 59m · 59s"]);
        scroll.contentOffset = CGPointMake(0, 300);
        HARNESS_CHECK(!timer.valid);
        deadline.remaining = 3599;
        scroll.contentOffset = CGPointZero;
        timer = [badge valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid && [label.text isEqual:@"0d · 00h · 59m · 59s"]);
        SGRHeaderPageWillDisappear(owner);
        SGRHeaderPageDidAppear(owner, NO);
        HARNESS_AWAIT(!timer.valid);
        SGRHeaderPageDidAppear(owner, YES);
        HARNESS_AWAIT([[badge valueForKey:@"timer"] isValid]);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
            timer = [badge valueForKey:@"timer"];
            [center postNotificationName:event object:UIApplication.sharedApplication];
            HARNESS_CHECK(!timer.valid);
            [center postNotificationName:UIApplicationDidBecomeActiveNotification object:UIApplication.sharedApplication];
            HARNESS_CHECK([[badge valueForKey:@"timer"] isValid]);
        }
        timer = [badge valueForKey:@"timer"];
        deadline.remaining = 0;
        [timer fire];
        HARNESS_CHECK(!timer.valid && [label.text isEqual:@"Released"]);
        SGRAlbumCountdownUpdate(scroll, item, fixtureURI, nil, NSDate.distantPast);
        HARNESS_CHECK(stack.arrangedSubviews.count == 1);
        deadline.remaining = 10;
        SGRAlbumCountdownUpdate(scroll, item, fixtureURI, nil, deadline);
        [stack layoutIfNeeded];
        retired = stack.arrangedSubviews.lastObject;
        timer = [retired valueForKey:@"timer"];
        HARNESS_CHECK(timer.valid);
        [scroll removeFromSuperview];
        HARNESS_CHECK(!timer.valid);
    }
    HARNESS_AWAIT(!retired);
    NSLog(@"[harness] PASS album countdown metadata, timer, lifecycle, card/full/beside and released geometry");
}
