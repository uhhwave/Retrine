#import <Foundation/Foundation.h>
#import "RadioLayout.h"

// Previous and next stand this share of the column's width out from play; Stop and AirPlay this share out from its middle.
static const CGFloat kSkipSpread = 0.3, kFooterSpread = 0.18;
// Wide, the cover takes at most this share of the content's width. Tall, the volume row gives way before the cover
// would be narrower than this share of the column.
static const CGFloat kCoverShare = 0.5;
// Wide, the stack's gaps grow to at most this many times their own to span the cover's height, and the volume row
// gives way before they would shrink under the least.
static const CGFloat kGapsMost = 2, kGapsLeast = 0.5;
// Each side of the LIVE rail stays at least this many grid steps long, however long LIVE is in the language shown.
static const CGFloat kRailLeastGrids = 3;
// The Redesigned player's paused cover: shrunk, or dimmed in place of the shrink under Reduce Motion (PlayerArtwork.x).
static const CGFloat kPausedScale = 0.73, kPausedDim = 0.75;

enum { kTitle, kTrack, kRail, kRegion, kTransport, kVolume, kFooter, kRows };

// Each row's height and the gap over it.
typedef struct { CGFloat height[kRows], gap[kRows], heights, gaps; } Stack;

static Stack stackFor(SGRRadioLayoutInput in, BOOL volume) {
    CGFloat g = in.grid, hit = in.hit;
    Stack s = {
        .height = {in.title, in.track, MAX(in.live, in.bar), in.region + g / 2, 2 * hit, volume ? in.volume : 0, hit},
        // With the volume row, the footer stands the Music app's distance under its middle.
        .gap = {0, 0, 2 * g, g / 2, 2 * g, volume ? 3 * g : 0, volume ? MAX(0, in.volumeToRow - in.volume / 2 - hit / 2) : 3 * g},
    };
    for (int i = 0; i < kRows; i++) {
        s.heights += s.height[i];
        s.gaps += s.gap[i];
    }
    return s;
}

// The gaps' scale that makes the stack `span` tall, between `least` and `most`.
static CGFloat scaleFor(Stack s, CGFloat span, CGFloat least, CGFloat most) {
    if (s.gaps <= 0) return 0;
    return MIN(most, MAX(least, (span - s.heights) / s.gaps));
}

// Lays the stack out down from `top`, its gaps scaled, in the column from `x`, `width` wide.
static void place(SGRRadioLayout *out, SGRRadioLayoutInput in, Stack s, CGFloat scale, CGFloat x, CGFloat width, CGFloat top) {
    CGRect row[kRows];
    for (int i = 0; i < kRows; i++) {
        top += s.gap[i] * scale;
        row[i] = CGRectMake(x, top, width, s.height[i]);
        top += s.height[i];
    }
    CGFloat mid = x + width / 2, g = in.grid, hit = in.hit;
    out->title = row[kTitle];
    out->track = row[kTrack];
    CGFloat live = MIN(in.liveWidth, MAX(0, width - 2 * (kRailLeastGrids + 1) * g)), rail = CGRectGetMidY(row[kRail]);
    out->live = CGRectMake(mid - live / 2, rail - in.live / 2, live, in.live);
    CGFloat bar = rail - in.bar / 2, leading = CGRectGetMinX(out->live) - g, trailing = CGRectGetMaxX(out->live) + g;
    out->railLeading = CGRectMake(x, bar, MAX(0, leading - x), in.bar);
    out->railTrailing = CGRectMake(trailing, bar, MAX(0, x + width - trailing), in.bar);
    CGFloat pill = in.regionWidth > 0 ? MIN(width, in.regionWidth + 2 * g) : 0;
    out->region = CGRectMake(mid - pill / 2, CGRectGetMinY(row[kRegion]), pill, CGRectGetHeight(row[kRegion]));
    CGFloat transport = CGRectGetMinY(row[kTransport]);
    CGFloat skip = MAX(1.5 * hit, MIN(width * kSkipSpread, (width - hit) / 2));
    out->toggle = CGRectMake(mid - hit, transport, 2 * hit, 2 * hit);
    out->previous = CGRectMake(mid - skip - hit / 2, transport + hit / 2, hit, hit);
    out->next = CGRectMake(mid + skip - hit / 2, transport + hit / 2, hit, hit);
    out->volumeRow = out->volume ? row[kVolume] : CGRectZero;
    CGFloat footer = MAX(hit, width * kFooterSpread), foot = CGRectGetMinY(row[kFooter]);
    out->stop = CGRectMake(mid - footer - hit / 2, foot, hit, hit);
    out->route = CGRectMake(mid + footer - hit / 2, foot, hit, hit);
}

SGRRadioLayout SGRRadioLayoutMake(SGRRadioLayoutInput in) {
    SGRRadioLayout out = {0};
    CGRect safe = in.safe;
    CGFloat g = in.grid, hit = in.hit;
    out.close = CGRectMake(CGRectGetMidX(safe) - hit, CGRectGetMinY(safe), 2 * hit, hit);
    CGFloat left = MAX(CGRectGetMinX(safe), CGRectGetMinX(in.bounds) + in.margin);
    CGFloat right = MIN(CGRectGetMaxX(safe), CGRectGetMaxX(in.bounds) - in.margin);
    CGFloat width = MAX(0, right - left), top = CGRectGetMaxY(out.close), bottom = CGRectGetMaxY(safe) - 2 * g;
    CGFloat room = MAX(0, bottom - top);
    out.wide = CGRectGetWidth(in.bounds) > CGRectGetHeight(in.bounds);
    out.volume = in.volume > 0;
    Stack s = stackFor(in, out.volume);
    if (!out.wide) {
        if (out.volume && room - s.heights - s.gaps - 2 * g < width * kCoverShare) s = stackFor(in, out.volume = NO);
        CGFloat scale = scaleFor(s, room, 0, 1);
        place(&out, in, s, scale, left, width, bottom - s.heights - s.gaps * scale);
        CGFloat band = MAX(0, CGRectGetMinY(out.title) - 2 * g - top), side = MIN(width, band);
        out.cover = CGRectMake(left + (width - side) / 2, top + (band - side) / 2, side, side);
        return out;
    }
    CGFloat side = MAX(0, MIN(room, width * kCoverShare));
    out.cover = CGRectMake(left, top + (room - side) / 2, side, side);
    CGFloat x = CGRectGetMaxX(out.cover) + in.margin, column = MAX(0, right - x);
    CGFloat spanTop = CGRectGetMinY(out.cover), span = side;
    if (out.volume && s.heights + s.gaps * kGapsLeast > span) s = stackFor(in, out.volume = NO);
    // Beside a cover too short for the stack, it takes the whole height.
    if (s.heights > span) {
        spanTop = top;
        span = room;
    }
    CGFloat scale = scaleFor(s, span, 0, kGapsMost), used = s.heights + s.gaps * scale;
    place(&out, in, s, scale, x, column, spanTop + (span - used) / 2);
    return out;
}

SGRRadioCoverLook SGRRadioCoverLookFor(CGFloat sizePercent, BOOL paused, BOOL reduceMotion) {
    return (SGRRadioCoverLook){
        .scale = sizePercent / 100 * (paused && !reduceMotion ? kPausedScale : 1),
        .alpha = paused && reduceMotion ? kPausedDim : 1,
    };
}
