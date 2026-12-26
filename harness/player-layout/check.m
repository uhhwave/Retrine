#import <objc/runtime.h>
#import "Diagnostics/SGPlayerLayout.h"
#import "App/About/SGDiagnosticRedaction.h"
#import "../harness-fail.h"
#define SGLog(...) ((void)0)
#import "margins.inc"

extern NSURL *layoutHome;
extern uint64_t layoutTime;
extern unsigned layoutRootReads;

static SGLayoutLook look;
static SGLayoutLook readLook(void) { return look; }

static void checkLiveLook(UIStackView *row, UILabel *title) {
    SGLayoutSetLookProvider(readLook);
    SGLayoutWatch(row, title, nil);
    look.page = YES;
    look.theme = YES;
    SGLayoutRecord(SGLayoutPlaceRow, (SGLayoutDetail){.row = row});
    look.page = NO;
    look.theme = NO;
    SGLayoutRecord(SGLayoutWiden, (SGLayoutDetail){.row = row});
    NSArray<NSString *> *lines = [SGPlayerLayoutDiagnostics() componentsSeparatedByString:@"\n"];
    HARNESS_CHECK(lines.count >= 3);
    NSString *opened = lines[lines.count - 3], *closed = lines[lines.count - 2];
    HARNESS_CHECK([opened containsString:@"placeRow"] && [opened containsString:@"page=1"] && [opened containsString:@"theme=1"]);
    HARNESS_CHECK([closed containsString:@"widenRow"] && [closed containsString:@"page=0"] && [closed containsString:@"theme=0"]);
}

static void checkConvergence(void) {
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 60)];
    UIView *row = [[UIView alloc] initWithFrame:host.bounds];
    [host addSubview:row];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *left = [row.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:12];
    NSLayoutConstraint *right = [row.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-12];
    [NSLayoutConstraint activateConstraints:@[left, right]];
    for (int i = 0; i < 2; ++i) {
        SGLayoutScope(SGLayoutInformation, host);
        SGRPlayerHoldMargin(row, 12);
        HARNESS_CHECK(left.constant == 20 && right.constant == -20);
    }
    NSString *text = SGPlayerLayoutDiagnostics();
    HARNESS_CHECK([text containsString:@"before=12 after=20 inset=8 changed=1"]);
    HARNESS_CHECK([text containsString:@"before=-20 after=-20 inset=-8 changed=0"]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        layoutHome = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *file = [layoutHome URLByAppendingPathComponent:@"Diagnostics/player-layout-churn.bin"];
        UILabel *button = [UILabel new];
        button.text = @"private title";
        button.accessibilityLabel = @"private artist";
        button.accessibilityIdentifier = @"spotify:track:private";
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[button]];
        SGLayoutDetail detail = {.row = row, .more = button, .moved = YES, .posted = YES};
        BOOL relaunched = argc == 3;
        if (relaunched) {
            HARNESS_CHECK([SGPlayerLayoutDiagnostics() isEqual:@"(none)\n"]);
            HARNESS_CHECK([SGPlayerLayoutLastChurn() containsString:@"menuInTitleRow depth=0 rapid=128"]);
        }
        unsigned reads = layoutRootReads;
        for (unsigned i = 0; i < 100; ++i) {
            layoutTime += 16 * NSEC_PER_MSEC;
            SGLayoutRecord(SGLayoutMenu, detail);
        }
        NSArray<NSString *> *lines = [SGPlayerLayoutDiagnostics() componentsSeparatedByString:@"\n"];
        HARNESS_CHECK(lines.count == 97);
        for (unsigned i = 0; i < 96; ++i)
            HARNESS_CHECK(([lines[i] hasPrefix:[NSString stringWithFormat:@"#%u ", i + 5]]));
        checkConvergence();
        checkLiveLook(row, button);
        layoutTime += NSEC_PER_SEC;
        SGLayoutSource source = relaunched ? SGLayoutWiden : SGLayoutMenu;
        for (unsigned i = 0; i < 127; ++i) SGLayoutRecord(source, detail);
        HARNESS_CHECK(layoutRootReads == reads);
        SGLayoutRecord(source, detail);
        NSData *first = [NSData dataWithContentsOfURL:file];
        HARNESS_CHECK(first.length > 0 && first.length < 128 * 1024);
        NSString *trace = SGPlayerLayoutLastChurn();
        HARNESS_CHECK([trace containsString:relaunched ? @"widenRow depth=0 rapid=128" : @"menuInTitleRow depth=0 rapid=128"]);
        HARNESS_CHECK([trace containsString:@"z=0 arranged=0 hidden=0 alpha=1"]);
        HARNESS_CHECK(![trace containsString:@"private"] && ![trace containsString:@"spotify:"] && ![trace containsString:@"0x"]);
        HARNESS_CHECK([SGRedactDiagnostics(trace, @{}) isEqual:trace]);
        layoutTime += NSEC_PER_SEC;
        for (unsigned i = 0; i < 512; ++i) SGLayoutRecord(SGLayoutFooter, detail);
        HARNESS_CHECK([[NSData dataWithContentsOfURL:file] isEqual:first]);
        HARNESS_CHECK([NSFileManager.defaultManager contentsOfDirectoryAtURL:file.URLByDeletingLastPathComponent
            includingPropertiesForKeys:nil options:0 error:nil].count == 1);
        puts(relaunched ? "layout snapshot relaunch and rotation: PASS" : "layout ring, convergence, privacy and one-shot: PASS");
    }
    return 0;
}
