#import <Foundation/Foundation.h>
#import "Redesigned/Radio/RadioLayout.h"
#import "../harness-fail.h"

typedef struct { CGFloat top, left, bottom, right; } Insets;
typedef struct { CGFloat title, track, live, region; } Lines;

static const Lines kRegular = {27, 21, 18, 16}, kLarge = {30, 24, 20, 18};

static SGRRadioLayout make(CGFloat width, CGFloat height, Insets safe, Lines lines, BOOL volume, CGFloat liveWidth, CGFloat regionWidth) {
    CGRect bounds = CGRectMake(0, 0, width, height);
    return SGRRadioLayoutMake((SGRRadioLayoutInput){
        .bounds = bounds,
        .safe = CGRectMake(safe.left, safe.top, width - safe.left - safe.right, height - safe.top - safe.bottom),
        .grid = 8, .hit = 44, .margin = 32, .bar = 7, .volumeToRow = 50, .volume = volume ? 34 : 0,
        .title = lines.title, .track = lines.track, .live = lines.live, .region = lines.region,
        .liveWidth = liveWidth, .regionWidth = regionWidth,
    });
}

static BOOL near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.5; }

static BOOL overlaps(CGRect a, CGRect b) {
    CGRect common = CGRectIntersection(a, b);
    return !CGRectIsNull(common) && common.size.width > 0.5 && common.size.height > 0.5;
}

static void checkInvariants(NSString *name, CGFloat width, CGFloat height, Insets inset, CGFloat liveWidth, SGRRadioLayout l) {
    CGRect safe = CGRectMake(inset.left, inset.top, width - inset.left - inset.right, height - inset.top - inset.bottom);
    CGRect rail = CGRectUnion(CGRectUnion(l.railLeading, l.railTrailing), l.live);
    CGRect transport = CGRectUnion(CGRectUnion(l.previous, l.next), l.toggle);
    CGRect footer = CGRectUnion(l.stop, l.route);
    CGRect parts[] = {l.close, l.cover, l.title, l.track, l.live, l.railLeading, l.railTrailing, l.region,
                      l.previous, l.toggle, l.next, l.stop, l.route, l.volume ? l.volumeRow : CGRectNull};
    size_t count = sizeof(parts) / sizeof(*parts) - (l.volume ? 0 : 1);
    for (size_t i = 0; i < count; i++) {
        CGRect r = parts[i];
        if (r.size.width < 1 || r.size.height < 1 || !CGRectContainsRect(CGRectInset(safe, -0.5, -0.5), r))
            HARNESS_FAIL(@"%@: part %zu %@ is empty or outside the safe area %@", name, i, NSStringFromRect(r), NSStringFromRect(safe));
        for (size_t j = i + 1; j < count; j++)
            if (overlaps(r, parts[j]))
                HARNESS_FAIL(@"%@: parts %zu %@ and %zu %@ overlap", name, i, NSStringFromRect(r), j, NSStringFromRect(parts[j]));
    }
    if (!l.volume) HARNESS_CHECK(CGRectIsEmpty(l.volumeRow));
    CGRect order[] = {l.title, l.track, rail, l.region, transport, l.volume ? l.volumeRow : footer, footer};
    for (size_t i = 0; i + 1 < sizeof(order) / sizeof(*order); i++)
        if (!CGRectEqualToRect(order[i], order[i + 1]) && CGRectGetMaxY(order[i]) > CGRectGetMinY(order[i + 1]) + 0.5)
            HARNESS_FAIL(@"%@: row %zu %@ does not stand over row %zu %@", name, i, NSStringFromRect(order[i]), i + 1, NSStringFromRect(order[i + 1]));
    CGFloat left = CGRectGetMinX(l.title), right = CGRectGetMaxX(l.title), mid = CGRectGetMidX(l.title);
    HARNESS_CHECK(near(CGRectGetMinX(l.railLeading), left) && near(CGRectGetMaxX(l.railTrailing), right));
    HARNESS_CHECK(near(l.railLeading.size.width, l.railTrailing.size.width) && near(CGRectGetMidX(l.live), mid));
    HARNESS_CHECK(near(CGRectGetMidY(l.railLeading), CGRectGetMidY(l.live)) && near(CGRectGetMidY(l.railTrailing), CGRectGetMidY(l.live)));
    // LIVE fits at the label's least scale (0.75), and each side of the rail keeps three grid steps.
    HARNESS_CHECK(CGRectGetWidth(l.live) >= 0.75 * liveWidth - 0.5 && CGRectGetWidth(l.railLeading) >= 24 - 0.5);
    HARNESS_CHECK(near(CGRectGetMidX(l.region), mid) && CGRectGetWidth(l.region) <= CGRectGetWidth(l.title) + 0.5);
    HARNESS_CHECK(near(CGRectGetMidX(l.toggle), mid) && near(CGRectGetMidY(l.previous), CGRectGetMidY(l.toggle)));
    HARNESS_CHECK(near(CGRectGetMidY(l.next), CGRectGetMidY(l.toggle)) && near(mid - CGRectGetMidX(l.previous), CGRectGetMidX(l.next) - mid));
    HARNESS_CHECK(near(CGRectGetMidY(l.stop), CGRectGetMidY(l.route)) && near(mid - CGRectGetMidX(l.stop), CGRectGetMidX(l.route) - mid));
    HARNESS_CHECK(near(CGRectGetMidX(l.close), CGRectGetMidX(safe)) && near(CGRectGetMinY(l.close), CGRectGetMinY(safe)));
    HARNESS_CHECK(near(l.cover.size.width, l.cover.size.height));
    if (l.wide) {
        HARNESS_CHECK(CGRectGetMaxX(l.cover) < left && CGRectGetWidth(l.cover) >= 0.4 * CGRectGetHeight(safe));
        HARNESS_CHECK(CGRectGetMinY(l.title) >= CGRectGetMinY(l.cover) - 0.5);
        HARNESS_CHECK(CGRectGetMaxY(footer) <= CGRectGetMaxY(l.cover) + 0.5);
    } else {
        HARNESS_CHECK(near(CGRectGetMidX(l.cover), mid) && CGRectGetMaxY(l.cover) <= CGRectGetMinY(l.title));
        HARNESS_CHECK(CGRectGetWidth(l.cover) >= 0.5 * CGRectGetWidth(l.title));
    }
}

typedef struct { const char *name; CGFloat width, height; Insets safe; BOOL wide; } Screen;

int main(void) {
    @autoreleasepool {
        const Screen screens[] = {
            {"iPhone portrait", 393, 852, {59, 0, 34, 0}, NO},
            {"iPhone Pro portrait", 402, 874, {62, 0, 34, 0}, NO},
            {"iPhone SE portrait", 375, 667, {20, 0, 0, 0}, NO},
            {"iPhone SE (1st) portrait", 320, 568, {20, 0, 0, 0}, NO},
            {"iPhone landscape", 852, 393, {0, 59, 21, 59}, YES},
            {"iPhone SE landscape", 667, 375, {0, 0, 0, 0}, YES},
            {"iPhone SE (1st) landscape", 568, 320, {0, 0, 0, 0}, YES},
            {"iPad portrait", 820, 1180, {24, 0, 20, 0}, NO},
            {"iPad landscape", 1180, 820, {24, 0, 20, 0}, YES},
        };
        const Lines fonts[] = {kRegular, kLarge};
        const CGFloat lives[] = {33, 90, 160}, regions[] = {120, 2000, 2000};
        for (size_t s = 0; s < sizeof(screens) / sizeof(*screens); s++)
            for (size_t f = 0; f < 2; f++)
                for (int volume = 0; volume < 2; volume++)
                    for (size_t t = 0; t < 3; t++) {
                        Screen screen = screens[s];
                        SGRRadioLayout l = make(screen.width, screen.height, screen.safe, fonts[f], volume, lives[t], regions[t]);
                        NSString *name = [NSString stringWithFormat:@"%s fonts=%zu volume=%d long=%zu", screen.name, f, volume, t];
                        HARNESS_CHECK(l.wide == screen.wide);
                        if (!volume) HARNESS_CHECK(!l.volume);
                        checkInvariants(name, screen.width, screen.height, screen.safe, lives[t], l);
                    }

        // The Music app's portrait: the cover the column's width between the grabber and the title, the volume row,
        // and the footer two grid steps over the safe area's foot.
        SGRRadioLayout portrait = make(393, 852, (Insets){59, 0, 34, 0}, kRegular, YES, 33, 120);
        HARNESS_CHECK(portrait.volume && CGRectEqualToRect(portrait.cover, CGRectMake(32, 118.5, 329, 329)));
        HARNESS_CHECK(CGRectGetMinY(portrait.title) == 479 && CGRectGetMaxY(portrait.stop) == 802);
        HARNESS_CHECK(CGRectEqualToRect(portrait.volumeRow, CGRectMake(32, 713, 329, 34)));
        HARNESS_CHECK(CGRectEqualToRect(portrait.railLeading, CGRectMake(32, 548.5, 140, 7)));
        HARNESS_CHECK(CGRectEqualToRect(portrait.region, CGRectMake(128.5, 565, 136, 20)));
        // Wider than tall: the cover the leading column, the stack beside it over the cover's height.
        SGRRadioLayout landscape = make(852, 393, (Insets){0, 59, 21, 59}, kRegular, YES, 33, 120);
        HARNESS_CHECK(landscape.volume && CGRectEqualToRect(landscape.cover, CGRectMake(59, 44, 312, 312)));
        HARNESS_CHECK(CGRectGetMinX(landscape.title) == 403 && CGRectGetWidth(landscape.title) == 390);
        HARNESS_CHECK(CGRectEqualToRect(landscape.close, CGRectMake(382, 0, 88, 44)));
        // A screen too short for the volume row beside the cover leaves it out.
        SGRRadioLayout cramped = make(568, 320, (Insets){0, 0, 0, 0}, kLarge, YES, 33, 120);
        HARNESS_CHECK(!cramped.volume && CGRectIsEmpty(cramped.volumeRow));
        // A long localized LIVE (Ukrainian, about 160 pt) beside the narrowest column keeps three grid steps of rail a side.
        SGRRadioLayout longLive = make(568, 320, (Insets){0, 0, 0, 0}, kRegular, YES, 160, 120);
        HARNESS_CHECK(CGRectGetWidth(longLive.title) == 220 && CGRectGetWidth(longLive.live) == 156);
        HARNESS_CHECK(CGRectGetWidth(longLive.railLeading) == 24 && CGRectGetWidth(longLive.railTrailing) == 24);
        SGRRadioLayout seLive = make(667, 375, (Insets){0, 0, 0, 0}, kRegular, YES, 140, 120);
        HARNESS_CHECK(CGRectGetWidth(seLive.live) == 140 && CGRectGetWidth(seLive.railLeading) == 56.75);
        // The cover drawn at the Player page's size, shrunk further while paused, or dimmed instead under Reduce Motion.
        const struct { CGFloat size; BOOL paused, still; CGFloat scale, alpha; } looks[] = {
            {100, NO, NO, 1, 1}, {100, YES, NO, 0.73, 1}, {70, NO, NO, 0.7, 1}, {70, YES, NO, 0.511, 1},
            {100, YES, YES, 1, 0.75}, {70, YES, YES, 0.7, 0.75},
        };
        for (size_t i = 0; i < sizeof(looks) / sizeof(*looks); i++) {
            SGRRadioCoverLook look = SGRRadioCoverLookFor(looks[i].size, looks[i].paused, looks[i].still);
            HARNESS_CHECK(fabs(look.scale - looks[i].scale) < 1e-9 && look.alpha == looks[i].alpha);
            for (int wide = 0; wide < 2; wide++) {
                SGRRadioLayout l = wide ? landscape : portrait;
                CGFloat side = l.cover.size.width * look.scale;
                CGRect drawn = CGRectMake(CGRectGetMidX(l.cover) - side / 2, CGRectGetMidY(l.cover) - side / 2, side, side);
                HARNESS_CHECK(CGRectContainsRect(l.cover, drawn) && side >= 0.5 * l.cover.size.width);
            }
        }
        puts("[harness] PASS Radio Now Playing layout");
    }
    return 0;
}
