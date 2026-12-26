#import "SGPlayerLayout.h"
#import "Core/SGDataRoot.h"
#import <objc/runtime.h>
#import <pthread.h>
#import <time.h>

enum { capacity = 96, churnPasses = 128, snapshotVersion = 1 };
static const uint64_t burstNS = 125 * NSEC_PER_MSEC;
static NSString *const names[SGLayoutSourceCount] = {
    @"playerLayout", @"informationUnitLayout", @"titleContainerLayout", @"titleKVO", @"boundsKVO",
    @"positionKVO", @"titleSwap", @"placeRow", @"widenRow", @"menuInTitleRow",
    @"menuNotification", @"lyricLineMenuObserver", @"footerLayout", @"holdMargin",
    @"sidePin", @"spacing", @"holdTrailing", @"trackSwap", @"floatingKVO"
};

// The snapshot contains only numeric values. No object references, selectors or view descriptions.
typedef struct {
    CGRect frame;
    CGFloat alpha;
    unsigned tag, parent;
    int z, arranged, hidden;
} Button;

typedef struct {
    uint64_t sequence, uptimeNS;
    unsigned source, depth, passes, row, container, title, artist, rows, labels, arranged;
    CGRect bounds, containerBounds;
    UIEdgeInsets margins, containerMargins, safe;
    CGSize window;
    SGLayoutLook look;
    CGFloat before, after, inset;
    BOOL changed, created, moved, posted;
    Button more, add, ban, video, dj, next;
} Event;

typedef struct {
    uint64_t version, sequence;
    Event events[capacity];
} Snapshot;

static Snapshot ring = {.version = snapshotVersion};
static struct { uint64_t start; unsigned passes; } bursts[SGLayoutSourceCount];
static unsigned depth, nextTag, titleTag, artistTag;
static NSHashTable<UIView *> *watchedRows, *watchedLabels;
static SGLayoutLook (*currentLook)(void);
static BOOL attempted;
static NSInteger writeFailure;

static unsigned tagFor(UIView *view) {
    if (!view) return 0;
    static char key;
    NSNumber *tag = objc_getAssociatedObject(view, &key);
    if (!tag) objc_setAssociatedObject(view, &key, tag = @(++nextTag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return tag.unsignedIntValue;
}

static unsigned attached(NSHashTable<UIView *> *views) {
    unsigned count = 0;
    for (UIView *view in views) count += view.window != nil;
    return count;
}

void SGLayoutSetLookProvider(SGLayoutLook (*provider)(void)) {
    if (!pthread_main_np()) return;
    currentLook = provider;
}

void SGLayoutWatch(UIView *row, UILabel *title, UILabel *artist) {
    if (!pthread_main_np()) return;
    if (!watchedRows) {
        watchedRows = NSHashTable.weakObjectsHashTable;
        watchedLabels = NSHashTable.weakObjectsHashTable;
    }
    if (row) [watchedRows addObject:row];
    if (title) [watchedLabels addObject:title];
    if (artist) [watchedLabels addObject:artist];
    unsigned t = tagFor(title), a = tagFor(artist);
    if (t == titleTag && a == artistTag) return;
    titleTag = t;
    artistTag = a;
    SGLayoutRecord(SGLayoutTitleSwap, (SGLayoutDetail){.row = row, .container = title.superview});
}

static void capture(Button *button, UIView *view) {
    if (!view) return;
    UIView *parent = view.superview;
    button->tag = tagFor(view);
    button->parent = tagFor(parent);
    button->frame = view.frame;
    button->hidden = view.hidden;
    button->alpha = view.alpha;
    button->z = parent ? (int)[parent.subviews indexOfObjectIdenticalTo:view] : -1;
    button->arranged = [parent isKindOfClass:UIStackView.class] ?
        (int)[((UIStackView *)parent).arrangedSubviews indexOfObjectIdenticalTo:view] : -1;
}

static NSURL *snapshotURL(void) {
    return [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Diagnostics/player-layout-churn.bin"];
}

// One synchronous atomic replacement: a main-queue callback may never run during a layout loop.
static void persist(void) {
    attempted = YES;
    NSURL *url = snapshotURL();
    NSError *error = nil;
    if (!url || ![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:&error] ||
        ![[NSData dataWithBytes:&ring length:sizeof ring] writeToURL:url options:NSDataWritingAtomic error:&error])
        writeFailure = error.code ?: -1;
}

void SGLayoutRecord(SGLayoutSource source, SGLayoutDetail d) {
    if (!pthread_main_np()) return;
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (now - bursts[source].start >= burstNS) {
        bursts[source].start = now;
        bursts[source].passes = 0;
    }
    Event *e = &ring.events[ring.sequence % capacity];
    memset(e, 0, sizeof *e);
    e->sequence = ++ring.sequence;
    e->uptimeNS = now;
    e->source = source;
    e->depth = depth;
    e->passes = ++bursts[source].passes;
    if (currentLook) e->look = currentLook();
    e->title = titleTag;
    e->artist = artistTag;
    e->rows = attached(watchedRows);
    e->labels = attached(watchedLabels);
    UIView *row = d.row, *container = d.container;
    e->row = tagFor(row);
    e->container = tagFor(container);
    e->bounds = row.bounds;
    e->containerBounds = container.bounds;
    e->margins = row.layoutMargins;
    e->containerMargins = container.layoutMargins;
    if ([row isKindOfClass:UIStackView.class]) e->arranged = (unsigned)((UIStackView *)row).arrangedSubviews.count;
    UIWindow *window = row.window;
    e->window = window.bounds.size;
    e->safe = window.safeAreaInsets;
    e->before = d.before;
    e->after = d.after;
    e->inset = d.inset;
    e->changed = d.changed;
    e->created = d.created;
    e->moved = d.moved;
    e->posted = d.posted;
    capture(&e->more, d.more);
    capture(&e->add, d.add);
    capture(&e->ban, d.ban);
    capture(&e->video, d.video);
    capture(&e->dj, d.dj);
    capture(&e->next, d.next);
    if (!attempted && source != SGLayoutPin && source != SGLayoutSpacing && e->passes >= churnPasses) persist();
}

BOOL SGLayoutEnter(SGLayoutSource source, UIView *view) {
    if (!pthread_main_np()) return NO;
    depth++;
    SGLayoutRecord(source, (SGLayoutDetail){.row = view, .container = view.superview});
    return YES;
}

void SGLayoutLeave(BOOL *entered) {
    if (*entered) depth--;
}

static void appendButton(NSMutableString *text, NSString *name, Button b) {
    if (!b.tag) return;
    [text appendFormat:@" %@=%u parent=%u z=%d arranged=%d hidden=%d alpha=%.3g frame=%@",
        name, b.tag, b.parent, b.z, b.arranged, b.hidden, b.alpha, NSStringFromCGRect(b.frame)];
}

static NSString *render(const Snapshot *snapshot) {
    NSMutableString *text = [NSMutableString string];
    uint64_t end = snapshot->sequence;
    for (uint64_t i = end - MIN(end, (uint64_t)capacity); i < end; i++) {
        const Event *e = &snapshot->events[i % capacity];
        if (e->source >= SGLayoutSourceCount || e->sequence != i + 1) return @"(invalid snapshot)\n";
        [text appendFormat:@"#%llu ns=%llu %@ depth=%u rapid=%u row=%u %@ margins=%@ container=%u %@ margins=%@ "
            @"title=%u artist=%u rows=%u labels=%u arranged=%u window=%@ safe=%@ ",
            e->sequence, e->uptimeNS, names[e->source], e->depth, e->passes, e->row,
            NSStringFromCGRect(e->bounds), NSStringFromUIEdgeInsets(e->margins), e->container,
            NSStringFromCGRect(e->containerBounds), NSStringFromUIEdgeInsets(e->containerMargins),
            e->title, e->artist, e->rows, e->labels, e->arranged, NSStringFromCGSize(e->window), NSStringFromUIEdgeInsets(e->safe)];
        SGLayoutLook l = e->look;
        [text appendFormat:@"redesign=%d style=%d background=%d theme=%d font=%d line=%d star=%d columns=%d page=%d contrast=%d simplified=%d",
            l.redesign, l.style, l.background, l.theme, l.font, l.line, l.star, l.columns, l.page, l.contrast, l.simplified];
        if ((e->source >= SGLayoutMargin && e->source <= SGLayoutTrailing) || e->source == SGLayoutWiden)
            [text appendFormat:@" before=%.6g after=%.6g inset=%.6g changed=%d", e->before, e->after, e->inset, e->changed];
        if (e->source == SGLayoutMenu)
            [text appendFormat:@" created=%d moved=%d posted=%d", e->created, e->moved, e->posted];
        appendButton(text, @"more", e->more);
        appendButton(text, @"add", e->add);
        appendButton(text, @"ban", e->ban);
        appendButton(text, @"video", e->video);
        appendButton(text, @"dj", e->dj);
        appendButton(text, @"next", e->next);
        [text appendString:@"\n"];
    }
    return end ? text : @"(none)\n";
}

NSString *SGPlayerLayoutDiagnostics(void) {
    NSString *text = render(&ring);
    return writeFailure ? [text stringByAppendingFormat:@"snapshot error=%ld\n", (long)writeFailure] : text;
}

NSString *SGPlayerLayoutLastChurn(void) {
    NSURL *url = snapshotURL();
    NSFileHandle *file = url ? [NSFileHandle fileHandleForReadingFromURL:url error:nil] : nil;
    if (!file) return @"(none)\n";
    NSData *data = [file readDataUpToLength:sizeof(Snapshot) + 1 error:nil];
    [file closeAndReturnError:nil];
    const Snapshot *snapshot = data.bytes;
    return data.length == sizeof(Snapshot) && snapshot->version == snapshotVersion ?
        render(snapshot) : @"(invalid snapshot)\n";
}
