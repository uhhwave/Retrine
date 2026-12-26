// Retrine Settings' search field on the root as each look opens it, driven by touches made the way a finger's arrive
// (harness/tabbar/touch.m). The redesign's root opens with the field scrolled up out of sight and the first row at
// the top; a drag down brings the field out without opening the keyboard, and a tap on it then opens the search.
// The native root shows the field at once. Launch with `search-pull`, with `redesign` for the redesign's root.
// The floating field stays within reach in both looks, also while the page moves.
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsSearch.h"
#import "Settings/SGSettingsIndex.h"
#import "Settings/SGRestartBar.h"
#import "../tabbar/touch.h"
#import "../harness-wait.h"

// The element the last layout change told VoiceOver to move to. Defined here, the binary's own calls come here first.
static id sgLayoutFocus;
static BOOL sgDismissedAtFocus;
static __weak SGSettingsResults *sgSearch;
void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, id argument) {
    static void (*post)(UIAccessibilityNotifications, id);
    if (!post) post = (void (*)(UIAccessibilityNotifications, id))dlsym(RTLD_NEXT, "UIAccessibilityPostNotification");
    if (notification == UIAccessibilityLayoutChangedNotification) {
        sgLayoutFocus = argument;
        sgDismissedAtFocus = !sgSearch.active && !sgSearch.tableView.window;
    }
    post(notification, argument);
}

// UIKit's accessibility, which VoiceOver reads through, loads at launch only for an assistive technology or for UI
// automation: turned on here before UIApplicationMain, as XCTest does, and back off as the check exits.
static void (*sgSetAutomation)(int);
static int sgAutomationWas;
static void restoreAutomation(void) { sgSetAutomation(sgAutomationWas); }
__attribute__((constructor)) static void enableAccessibility(void) {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"search-pull"]) return;
    void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
    int (*automation)(void) = (int (*)(void))dlsym(ax, "_AXSAutomationEnabled");
    sgSetAutomation = (void (*)(int))dlsym(ax, "_AXSSetAutomationEnabled");
    HARNESS_CHECK(automation && sgSetAutomation);
    sgAutomationWas = automation();
    sgSetAutomation(1);
    atexit(restoreAutomation);
}

static UINavigationController *sgNav;
static UIWindow *sgWindow;

static SGSettingsResults *searchOf(SGModPage *page) { return SGSettingsSearchField(page); }
static UITextField *fieldOf(SGModPage *page) { return searchOf(page).field; }
static UITableView *resultsOf(SGModPage *page) { return ((UITableViewController *)searchOf(page)).tableView; }

// The part of the table no bar covers, in the table's content coordinates.
static CGRect viewport(UITableView *table) { return UIEdgeInsetsInsetRect(table.bounds, table.adjustedContentInset); }
static CGRect fieldInTable(SGModPage *page) { UIView *field = fieldOf(page); return [field convertRect:field.bounds toView:page.tableView]; }
static CGRect inWindow(UIView *view) { return [view convertRect:view.bounds toView:nil]; }
static BOOL inside(CGRect outer, CGRect inner) { return CGRectContainsRect(CGRectInset(outer, -0.5, -0.5), inner); }

static void logPlace(NSString *what, SGModPage *page) {
    UITableView *table = page.tableView;
    NSLog(@"[harness] %@: offset %.1f inset top %.1f header %.1f field %@ viewport %@", what, table.contentOffset.y,
          table.adjustedContentInset.top, CGRectGetHeight(table.tableHeaderView.frame), NSStringFromCGRect(fieldInTable(page)),
          NSStringFromCGRect(viewport(table)));
}

// The window as drawn, into the app's Documents; the keyboard's window is not in it.
static void shot(NSString *name) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 2;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:sgWindow.bounds format:format];
    NSData *data = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [sgWindow drawViewHierarchyInRect:sgWindow.bounds afterScreenUpdates:YES];
    }];
    NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    HARNESS_CHECK([data writeToURL:[directory URLByAppendingPathComponent:name] atomically:YES]);
}

static BOOL settled(SGModPage *page) {
    UITableView *table = page.tableView;
    return sgNav.topViewController == page && !sgNav.transitionCoordinator && !sgNav.presentedViewController && page.view.window
        && !table.isTracking && !table.isDragging && !table.isDecelerating;
}

// The page at rest for 30 polls running, its offset unchanged through them.
static void whenStill(NSString *what, SGModPage *page, dispatch_block_t then) {
    __block NSUInteger still = 0;
    __block CGFloat last = NAN;
    HarnessWhen(what, ^BOOL {
        CGFloat y = page.tableView.contentOffset.y;
        still = settled(page) && y == last ? still + 1 : 0;
        last = y;
        return still >= 30;
    }, then);
}


static void checkShown(NSString *what, SGModPage *page) {
    logPlace(what, page);
    HARNESS_CHECK(inside(sgWindow.bounds, inWindow(fieldOf(page))));
    HARNESS_CHECK(CGRectGetMinY(fieldInTable(page)) >= CGRectGetMaxY(viewport(page.tableView)) - 0.5);
}

static NSIndexPath *pathTitled(UITableView *table, NSString *title) {
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
            UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
            if ([((UIListContentConfiguration *)cell.contentConfiguration).text isEqualToString:title]) return path;
        }
    }
    return nil;
}

static UIControl *switchIn(UIView *view) {
    if ([view isKindOfClass:UIControl.class] && [view respondsToSelector:@selector(setOn:animated:)]) return (UIControl *)view;
    for (UIView *sub in view.subviews) {
        UIControl *found = switchIn(sub);
        if (found) return found;
    }
    return nil;
}

static void flipLook(SGModPage *page, dispatch_block_t then) {
    NSString *title = SGL(@"settings.redesign.title", @"Redesigned UI");
    NSIndexPath *path = pathTitled(page.tableView, title);
    HARNESS_CHECK(path);
    UIControl *toggle = switchIn([page.tableView cellForRowAtIndexPath:path].accessoryView);
    HARNESS_CHECK(toggle);
    CGFloat before = page.tableView.contentOffset.y;
    BOOL stored = SGRedesignedUIStored();
    [(id)toggle setOn:![(id)toggle isOn] animated:YES];
    [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(SGRedesignedUIStored() != stored);
    whenStill(@"the page after flipping", page, ^{
            HARNESS_CHECK(!sgNav.presentedViewController);
            HARNESS_CHECK(SGRestartCount() == (SGRedesignedUI() != SGRedesignedUIStored()));
            NSLog(@"[harness] look flipped to %@: offset %.1f, was %.1f", SGRedesignedUIStored() ? @"redesigned" : @"native",
                  page.tableView.contentOffset.y, before);
            HARNESS_CHECK(fabs(page.tableView.contentOffset.y - before) <= 0.5);
            checkShown(@"after the flip", page);
            then();
    });
}

// The table's own pan recognizer, as the drag's touches drive it.
@interface SGPanSeen : NSObject
@property (nonatomic) NSUInteger moves;
@property (nonatomic) BOOL ended;
@end
@implementation SGPanSeen
- (void)panned:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateChanged) self.moves++;
    if (pan.state == UIGestureRecognizerStateEnded) self.ended = YES;
}
@end

static SGModPage *childPage(void) {
    return [[SGModPage alloc] initWithTitle:@"Child" intro:nil sections:@[SGSection(nil, @[SGStatRow(@"Child row", ^NSString *{ return @"-"; })])] footer:nil];
}

// A page pushed over the root and popped again leaves the root where it was.
static void pushAndPop(SGModPage *page, dispatch_block_t then) {
    CGFloat before = page.tableView.contentOffset.y;
    SGModPage *child = childPage();
    [sgNav pushViewController:child animated:YES];
    whenStill(@"the child page", child, ^{
        [sgNav popToViewController:page animated:YES];
        whenStill(@"the root after the pop", page, ^{
            NSLog(@"[harness] after push and pop: offset %.1f, was %.1f", page.tableView.contentOffset.y, before);
            HARNESS_CHECK(fabs(page.tableView.contentOffset.y - before) <= 0.5);
            then();
        });
    });
}

static void typeText(UITextField *field, NSString *text) {
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) { [field insertText:character]; }];
}

static BOOL resultsShow(SGModPage *page, NSString *title) {
    UITableView *results = resultsOf(page);
    if (!searchOf(page).active || !results.window || [results numberOfRowsInSection:1] == 0) return NO;
    UITableViewCell *cell = [results.dataSource tableView:results cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    return [((UIListContentConfiguration *)cell.contentConfiguration).text isEqualToString:title];
}

// Each indexing pass reloads the table, even when it added no match for this query.
static void whenResults(SGModPage *page, NSString *title, dispatch_block_t then) {
    HarnessWhen([@"results for " stringByAppendingString:title], ^BOOL {
        SGSettingsIndex *index = [searchOf(page) valueForKey:@"index"];
        return index && !index.running && resultsShow(page, title);
    }, then);
}

// The first result, tapped where it shows.
static void tapFirstResult(SGModPage *page) {
    UITableView *results = resultsOf(page);
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:1];
    [results layoutIfNeeded];
    UITableViewCell *cell = [results cellForRowAtIndexPath:first];
    HARNESS_CHECK(cell);
    CGRect frame = inWindow(cell);
    CGPoint tap = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    UIView *target = [sgWindow hitTest:tap withEvent:nil];
    if (![target isDescendantOfView:cell]) HARNESS_FAIL(@"first result %@ hit %@ at %@", NSStringFromCGRect(frame), target.class, NSStringFromCGPoint(tap));
    SGHarnessTap(sgWindow, tap);
}

static void checkEditing(NSString *what, SGModPage *page) {
    UITextField *field = fieldOf(page);
    UITableView *results = resultsOf(page);
    [results layoutIfNeeded];
    UITableViewCell *cell = [results cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    NSLog(@"[harness] %@: window %@ field %@ first result %@", what, NSStringFromCGRect(sgWindow.frame),
          NSStringFromCGRect(inWindow(field)), cell ? NSStringFromCGRect(inWindow(cell)) : @"none");
    HARNESS_CHECK(searchOf(page).active && field.isFirstResponder);
    HARNESS_CHECK(cell && CGRectGetMaxY(inWindow(cell)) <= CGRectGetMinY(inWindow(field)) + 0.5);
    HARNESS_CHECK(CGRectGetMinY(inWindow(cell)) >= CGRectGetMaxY(inWindow(sgNav.navigationBar)) - 0.5);
}

static void resize(CGRect frame, SGModPage *page, NSString *what, dispatch_block_t then) {
    sgWindow.frame = frame;
    [sgWindow layoutIfNeeded];
    __block NSUInteger still = 0;
    __block CGRect last = CGRectNull;
    HarnessWhen(what, ^BOOL {
        UITableView *results = resultsOf(page);
        CGRect now = results.window ? inWindow(results) : CGRectNull;
        still = CGRectEqualToRect(now, last) && CGRectEqualToRect(sgWindow.bounds, (CGRect){CGPointZero, frame.size}) ? still + 1 : 0;
        last = now;
        return still >= 30;
    }, ^{
        checkEditing(what, page);
        then();
    });
}

#pragma mark - the run

static void finish(void) {
    SGSearchForgetRecents();
    NSLog(@"[harness] search pull PASS");
    exit(0);
}

static void accessibilityAndSelection(void) {
    UIViewController *previous = sgNav.topViewController;
    SGOpenModSettings(previous.view);
    __block SGModPage *page = nil;
    HarnessWhen(@"a fresh root", ^BOOL {
        UIViewController *top = sgNav.topViewController;
        page = top != previous && [top isKindOfClass:SGModPage.class] && ((SGModPage *)top).searchable ? (SGModPage *)top : nil;
        return page != nil;
    }, ^{
        whenStill(@"the fresh root", page, ^{
            checkShown(@"root for accessibility component check", page);
            UITextField *field = fieldOf(page);
            UITableViewCell *first = [page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
            NSString *search = SGL(@"settings.search.accessibility", @"Search Retrine settings");
            HARNESS_CHECK(field.isAccessibilityElement && first);
            for (UIView *view = field; view; view = view.superview)
                HARNESS_CHECK(!view.hidden && view.alpha > 0 && !view.accessibilityElementsHidden);
            HARNESS_CHECK(CGRectGetMinY(field.accessibilityFrame) >= CGRectGetMaxY(first.accessibilityFrame));
            HARNESS_CHECK([field.accessibilityLabel isEqualToString:search]);
            sgSearch = searchOf(page);
            BOOL activated = [field accessibilityActivate];
            NSLog(@"[harness] accessibility component: accessibilityActivate returned %@; VoiceOver navigation not driven",
                  activated ? @"YES" : @"NO");
            if (!activated) HARNESS_CHECK(CGRectContainsPoint(field.accessibilityFrame, field.accessibilityActivationPoint));

            // Most root rows open pages. Give the real root an offscreen row that belongs to the root itself.
            NSString *title = @"Offscreen root setting";
            SGModSection *section = page.sections.lastObject;
            section.rows = [section.rows arrayByAddingObject:SGStatRow(title, ^NSString *{ return @"-"; })];
            [page tick];
            NSIndexPath *path = pathTitled(page.tableView, title);
            HARNESS_CHECK(path && CGRectGetMinY([page.tableView rectForRowAtIndexPath:path]) > CGRectGetMaxY(viewport(page.tableView)));
            if (!activated) [field becomeFirstResponder];
            HarnessWhen(@"editing for same-page selection", ^BOOL { return searchOf(page).active && field.isFirstResponder; }, ^{
                typeText(field, title);
                whenResults(page, title, ^{
                    sgDismissedAtFocus = NO;
                    sgLayoutFocus = nil;
                    UITableView *results = resultsOf(page);
                    [results.delegate tableView:results didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
                    HarnessWhen(@"same-page dismissal", ^BOOL { return !results.window && !searchOf(page).active; }, ^{
                        whenStill(@"the root after the result", page, ^{
                            HARNESS_CHECK(sgDismissedAtFocus);
                            HARNESS_CHECK(sgLayoutFocus && sgLayoutFocus == [page.tableView cellForRowAtIndexPath:path]);
                            HARNESS_CHECK(inside(viewport(page.tableView), [page.tableView rectForRowAtIndexPath:path]));
                            finish();
                        });
                    });
                });
            });
        });
    });
}

@interface SGAppearanceFixture : SGModPage
@property (nonatomic, copy) void (^beforeAppearance)(SGModPage *);
@property (nonatomic, copy) void (^afterAppearance)(SGModPage *);
@property (nonatomic) BOOL holdAppearance;
- (void)deliverAppearance:(BOOL)animated;
@end
@implementation SGAppearanceFixture
- (void)viewIsAppearing:(BOOL)animated {
    if (!self.holdAppearance) [self deliverAppearance:animated];
}
- (void)deliverAppearance:(BOOL)animated {
    if (self.beforeAppearance) self.beforeAppearance(self);
    [super viewIsAppearing:animated];
    if (self.afterAppearance) self.afterAppearance(self);
}
@end

static SGAppearanceFixture *fixturePage(void) {
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (int i = 1; i <= 40; i++) [rows addObject:SGStatRow([NSString stringWithFormat:@"Row %d", i], ^NSString *{ return @"-"; })];
    SGAppearanceFixture *page = [[SGAppearanceFixture alloc] initWithTitle:@"Fixture" intro:nil sections:@[SGSection(@"Rows", rows)] footer:nil];
    page.searchable = YES;
    return page;
}

static void firstAppearanceFixtures(void) {
    SGAppearanceFixture *pending = fixturePage();
    pending.beforeAppearance = ^(SGModPage *page) { [page revealRowTitled:@"Row 1"]; };
    pending.afterAppearance = ^(SGModPage *page) {
        logPlace(@"pending reveal at first appearance", page);
        HARNESS_CHECK(fabs(CGRectGetMinY(viewport(page.tableView))) <= 0.5);
    };
    [sgNav pushViewController:pending animated:NO];
    whenStill(@"the pending reveal fixture", pending, ^{
        SGAppearanceFixture *editing = fixturePage();
        editing.holdAppearance = YES;
        [sgNav pushViewController:editing animated:NO];
        whenStill(@"the editing fixture", editing, ^{
            [searchOf(editing) showBar:YES];
            searchOf(editing).active = YES;
            HarnessWhen(@"the editing fixture presented", ^BOOL { return resultsOf(editing).window && !searchOf(editing).transitionCoordinator; }, ^{
                HARNESS_CHECK([fieldOf(editing) becomeFirstResponder]);
                CGPoint before = editing.tableView.contentOffset;
                editing.holdAppearance = NO;
                [editing deliverAppearance:NO];
                HARNESS_CHECK(CGPointEqualToPoint(editing.tableView.contentOffset, before));
                HARNESS_CHECK(searchOf(editing).active && fieldOf(editing).isFirstResponder);
                HARNESS_CHECK(inside(sgWindow.bounds, inWindow(fieldOf(editing))));
                searchOf(editing).active = NO;
                whenStill(@"the editing fixture dismissed", editing, ^{ accessibilityAndSelection(); });
            });
        });
    });
}

static void fixtures(SGModPage *root, dispatch_block_t then) {
    SGModPage *fresh = fixturePage();
    SGModSection *warnings = fresh.sections.firstObject;
    warnings.title = nil;
    warnings.rows = [@[SGWarningRow(@"Warning", @"Signing fixture", ^{})] arrayByAddingObjectsFromArray:warnings.rows];
    [sgNav pushViewController:fresh animated:YES];
    whenStill(@"the fixture", fresh, ^{
        logPlace(@"warning-first fixture", fresh);
        CGRect warning = [fresh.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        NSLog(@"[harness] first warning row starts at %.1f", CGRectGetMinY(warning));
        HARNESS_CHECK(inside(viewport(fresh.tableView), warning));
        SGModPage *scrolled = fixturePage();
        [scrolled loadViewIfNeeded];
        scrolled.tableView.contentOffset = CGPointMake(0, 300);
        [sgNav pushViewController:scrolled animated:YES];
        whenStill(@"the scrolled fixture", scrolled, ^{
            logPlace(@"scrolled fixture", scrolled);
            // Set before the bars' inset was known: UIKit keeps the same content under the bars as the inset arrives.
            HARNESS_CHECK(fabs(CGRectGetMinY(viewport(scrolled.tableView)) - 300) <= 0.5);
            SGModPage *revealing = fixturePage();
            [revealing revealRowTitled:@"Row 1"];
            [sgNav pushViewController:revealing animated:YES];
            whenStill(@"the revealing fixture", revealing, ^{
                checkShown(@"revealing fixture", revealing);
                HARNESS_CHECK(fabs(revealing.tableView.contentOffset.y + revealing.tableView.adjustedContentInset.top) <= 0.5);
                [sgNav popToViewController:root animated:YES];
                whenStill(@"the root after the fixtures", root, then);
            });
        });
    });
}

static void redesignedRoot(SGModPage *page) {
    UITableView *table = page.tableView;
    checkShown(@"fresh root", page);
    shot(@"search-hidden.png");
    CGFloat tucked = table.contentOffset.y;
    [table setNeedsLayout];
    [page.view setNeedsLayout];
    [sgWindow layoutIfNeeded];
    [table reloadData];
    [table layoutIfNeeded];
    HARNESS_CHECK(fabs(table.contentOffset.y - tucked) <= 0.5);
    flipLook(page, ^{ flipLook(page, ^{
        // A drag down from the first row, released, as a finger would.
        CGRect row = inWindow([table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]]);
        CGPoint from = CGPointMake(CGRectGetMidX(row), CGRectGetMidY(row));
        SGPanSeen *pan = [SGPanSeen new];
        [table.panGestureRecognizer addTarget:pan action:@selector(panned:)];
        SGHarnessDrag(sgWindow, from, CGPointMake(from.x, from.y + 240), 0.4);
        HarnessWhen(@"the drag", ^BOOL { return pan.ended && settled(page); }, ^{
            [table.panGestureRecognizer removeTarget:pan action:@selector(panned:)];
            NSLog(@"[harness] the table's pan moved %lu times", (unsigned long)pan.moves);
            HARNESS_CHECK(pan.moves > 0);
            whenStill(@"the root after the drag", page, ^{
                UITextField *field = fieldOf(page);
                checkShown(@"after the drag", page);
                shot(@"search-pulled.png");
                HARNESS_CHECK(!searchOf(page).active && !field.isFirstResponder);
                CGRect frame = inWindow(field);
                CGPoint middle = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
                HARNESS_CHECK([[sgWindow hitTest:middle withEvent:nil] isDescendantOfView:field]);
                pushAndPop(page, ^{
                    checkShown(@"revealed field after push and pop", page);
                    [table setNeedsLayout];
                    [table layoutIfNeeded];
                    checkShown(@"revealed field after relayout", page);
                    SGHarnessTap(sgWindow, middle);
                    HarnessWhen(@"the field tapped open", ^BOOL { return searchOf(page).active && field.isFirstResponder; }, ^{
                        NSString *flags = SGL(@"settings.main.all_flags.title", @"All flags");
                        typeText(field, flags);
                        HarnessWhen(@"All flags in the results", ^BOOL { return resultsShow(page, flags); }, ^{
                            CGRect full = sgWindow.frame;
                            resize(CGRectMake(0, 0, round(full.size.width * 0.6), round(full.size.height * 0.75)), page, @"narrowed while editing", ^{
                                resize(full, page, @"restored while editing", ^{
                                    shot(@"search-editing.png");
                                    while (field.text.length) [field deleteBackward];
                                    HarnessWhen(@"the recents on the cleared field", ^BOOL {
                                        return searchOf(page).active && [resultsOf(page) numberOfRowsInSection:0] > 0;
                                    }, ^{
                                        typeText(field, flags);
                                        whenResults(page, flags, ^{
                                            tapFirstResult(page);
                                            HarnessWhen(@"All flags opened", ^BOOL {
                                                return [sgNav.topViewController.title isEqualToString:@"All flags"] && !sgNav.transitionCoordinator;
                                            }, ^{
                                                HARNESS_CHECK(!searchOf(page).active);
                                                [sgNav popToViewController:page animated:YES];
                                                whenStill(@"the root after All flags", page, ^{
                                                    // Well short of the end, which self-sized rows move as they are measured.
                                                    CGFloat scrolledTo = 200 - table.adjustedContentInset.top;
                                                    table.contentOffset = CGPointMake(0, scrolledTo);
                                                    [table layoutIfNeeded];
                                                    HARNESS_CHECK(table.contentOffset.y == scrolledTo);
                                                    pushAndPop(page, ^{
                                                        [table setNeedsLayout];
                                                        [table layoutIfNeeded];
                                                        HARNESS_CHECK(fabs(table.contentOffset.y - scrolledTo) <= 0.5);
                                                        fixtures(page, ^{ firstAppearanceFixtures(); });
                                                    });
                                                });
                                            });
                                        });
                                    });
                                });
                            });
                        });
                    });
                });
            });
        });
    }); });
}

static void nativeRoot(SGModPage *page) {
    checkShown(@"native root", page);
    HARNESS_CHECK(fabs(page.tableView.contentOffset.y + page.tableView.adjustedContentInset.top) <= 0.5);
    // Flipped to the redesign and left so: the page shows again over a pushed page with the field where it was.
    flipLook(page, ^{
        pushAndPop(page, ^{
            checkShown(@"native root after push and pop", page);
            flipLook(page, ^{ finish(); });
        });
    });
}

static CGFloat bottomOffset(UITableView *table) {
    return table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom;
}

static void checkOffset(SGModPage *page, NSString *what, CGFloat expected) {
    UITableView *table = page.tableView;
    HARNESS_AWAIT(settled(page) && !table.hasUncommittedUpdates);
    [table layoutIfNeeded];
    NSLog(@"[harness] %@, restart %lu: %.1f -> %.1f, end %.1f inset %.1f", what, (unsigned long)SGRestartCount(),
          expected, table.contentOffset.y, bottomOffset(table), table.adjustedContentInset.bottom);
    HARNESS_CHECK(fabs(table.contentOffset.y - expected) <= 0.5);
    checkShown(what, page);
}

static void openFlags(SGModPage *page) {
    UITableView *table = page.tableView;
    NSIndexPath *path = pathTitled(table, SGL(@"settings.main.all_flags.title", @"All flags"));
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    HARNESS_CHECK(cell);
    CGRect frame = inWindow(cell);
    CGPoint tap = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    HARNESS_CHECK([[sgWindow hitTest:tap withEvent:nil] isDescendantOfView:cell]);
    SGHarnessTap(sgWindow, tap);
    HARNESS_AWAIT([sgNav.topViewController.title isEqual:@"All flags"] && !sgNav.transitionCoordinator);
    HARNESS_CHECK(!table.window);
    [table setNeedsLayout];
    [table layoutIfNeeded];
}

static void swipeBack(BOOL cancel) {
    CGRect bounds = sgWindow.bounds;
    CGPoint from = CGPointMake(2, CGRectGetMidY(bounds));
    CGPoint to = CGPointMake(CGRectGetWidth(bounds) * (cancel ? 0.2 : 0.85), from.y);
    SGHarnessDrag(sgWindow, from, to, 0.4);
    HARNESS_AWAIT(sgNav.transitionCoordinator.isInteractive);
    HARNESS_AWAIT(!sgNav.transitionCoordinator);
}

void SGCheckScrollReturn(UINavigationController *nav, UIView *player) {
    sgNav = nav;
    sgWindow = nav.view.window;
    SGModPage *page = (SGModPage *)nav.topViewController;
    UITableView *table = page.tableView;
    HARNESS_CHECK(page.searchable && player.window);
    __block BOOL pending = NO;
    for (NSNumber *bar in @[@NO, @YES]) {
        if (bar.boolValue) {
            SGRestartWillChange(@"harness.return", ^id { return @(pending); });
            pending = YES;
        }
        HARNESS_AWAIT(settled(page) && (SGRestartBarRoom(table) > 0) == pending);
        [table layoutIfNeeded];
        for (NSNumber *fraction in @[@0, @0.5]) {
            CGFloat top = -table.adjustedContentInset.top;
            table.contentOffset = CGPointMake(0, top + fraction.doubleValue * (bottomOffset(table) - top));
            [table layoutIfNeeded];
            CGFloat before = table.contentOffset.y;
            SGModPage *child = childPage();
            [nav pushViewController:child animated:YES];
            HARNESS_AWAIT(settled(child));
            [nav popViewControllerAnimated:YES];
            checkOffset(page, fraction.boolValue ? @"middle" : @"top", before);
        }
        // Passing through the list measures the self-sizing rows above the last screen.
        NSInteger last = table.numberOfSections - 1;
        NSIndexPath *end = [NSIndexPath indexPathForRow:[table numberOfRowsInSection:last] - 1 inSection:last];
        [table scrollToRowAtIndexPath:end atScrollPosition:UITableViewScrollPositionBottom animated:NO];
        [table layoutIfNeeded];
        table.contentOffset = CGPointMake(0, bottomOffset(table));
        HARNESS_AWAIT(fabs(table.contentOffset.y - bottomOffset(table)) <= 0.5 && !table.hasUncommittedUpdates);
        CGFloat bottom = table.contentOffset.y, inset = table.adjustedContentInset.bottom;
        openFlags(page);
        [nav popViewControllerAnimated:YES];
        checkOffset(page, @"bottom", bottom);
        openFlags(page);
        swipeBack(YES);
        HARNESS_CHECK([nav.topViewController.title isEqual:@"All flags"] && !fieldOf(page).window);
        swipeBack(NO);
        checkOffset(page, @"bottom after cancelled and completed swipes", bottom);
        openFlags(page);
        player.hidden = YES;
        [nav popViewControllerAnimated:YES];
        CGFloat smaller = inset - player.bounds.size.height;
        checkOffset(page, @"player removed", bottom - player.bounds.size.height);
        HARNESS_CHECK(fabs(table.adjustedContentInset.bottom - smaller) <= 0.5);
        openFlags(page);
        player.hidden = NO;
        [nav popViewControllerAnimated:YES];
        checkOffset(page, @"player returned", bottom - player.bounds.size.height);
        HARNESS_CHECK(fabs(table.adjustedContentInset.bottom - inset) <= 0.5);
        openFlags(page);
        sgWindow.traitOverrides.verticalSizeClass = UIUserInterfaceSizeClassCompact;
        [nav popViewControllerAnimated:YES];
        checkOffset(page, @"compact player row", bottom - player.bounds.size.height);
        HARNESS_CHECK(fabs(table.adjustedContentInset.bottom - smaller) <= 0.5);
        openFlags(page);
        [sgWindow.traitOverrides removeTrait:UITraitVerticalSizeClass.class];
        [nav popViewControllerAnimated:YES];
        checkOffset(page, @"portrait player row", bottom - player.bounds.size.height);
        HARNESS_CHECK(fabs(table.adjustedContentInset.bottom - inset) <= 0.5);
    }
    NSLog(@"[harness] scroll return PASS");
    exit(0);
}

void SGCheckSearchPull(UINavigationController *nav) {
    sgNav = nav;
    sgWindow = nav.view.window;
    SGSearchForgetRecents();
    [[SGSettingsIndex new] rememberPlace:@[@"page.allflags"]];
    BOOL redesigned = SGRedesignedUIStored();
    __block SGModPage *page = nil;
    HarnessWhen(@"Retrine Settings", ^BOOL {
        page = [nav.topViewController isKindOfClass:SGModPage.class] ? (SGModPage *)nav.topViewController : nil;
        return page.searchable;
    }, ^{
        whenStill(@"Retrine Settings at rest", page, ^{
            if (redesigned) redesignedRoot(page);
            else nativeRoot(page);
        });
    });
}
