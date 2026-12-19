// A dissolve as drawn, one value a row from the top (a channel's level, or alpha, out of 255), checked the way the eye
// sees one: it runs one way only, with no step between rows, and where it changes by kDissolveCreaseLevels or more its
// slope turns nowhere, its two ends included, by more than kDissolveCrease of its steepest. A straight ramp turns at its
// ends at once, by all of its slope, and the eye draws a line there (a Mach band).
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// A row may step by an eighth of the whole change (a hard edge steps by most of it; the Mac draws a gradient in stairs
// up to twice a smooth row's step), or by kDissolveStepLevels where the change is too small for 8-bit rows to share; and
// turn back by a level and a half, the rounding of the layers drawn over one another.
static const double kDissolveReverseLevels = 1.5, kDissolveStepShare = 0.125, kDissolveStepLevels = 3;
static const double kDissolveCreaseLevels = 96, kDissolveCrease = 0.5;
// The slope is taken over a tenth of the rows the middle 90% of the change spans, so 8-bit rounding stays under the turn.
static const double kDissolveSpanShare = 0.05, kDissolveWindowShare = 0.1;

typedef struct {
    double total, steepest, crease;   // levels; levels a row; the sharpest turn, as a share of the steepest slope
} DissolveProfile;

// nil when `v` (n rows, rowsPerPoint of them a point) dissolves smoothly, else what is wrong with it.
static NSString *dissolveDefect(const double *v, size_t n, CGFloat rowsPerPoint, DissolveProfile *out) {
    *out = (DissolveProfile){0};
    if (n < 3) return @"too few rows";
    double total = v[n - 1] - v[0], sign = total < 0 ? -1 : 1;
    out->total = total;
    for (size_t r = 1; r < n; r++) {
        double step = sign * (v[r] - v[r - 1]);
        if (step < -kDissolveReverseLevels) return [NSString stringWithFormat:@"turns back %.1f levels at row %zu", -step, r];
        out->steepest = MAX(out->steepest, fabs(step));
    }
    double limit = MAX(kDissolveStepShare * fabs(total), kDissolveStepLevels);
    if (out->steepest > limit) return [NSString stringWithFormat:@"steps %.1f levels between rows (limit %.1f)", out->steepest, limit];
    if (fabs(total) < kDissolveCreaseLevels) return nil;
    size_t first = 0, last = n - 1;
    while (first < n - 1 && fabs(v[first] - v[0]) < kDissolveSpanShare * fabs(total)) first++;
    while (last > 0 && fabs(v[n - 1] - v[last]) < kDissolveSpanShare * fabs(total)) last--;
    long w = MAX(2, lround((last > first ? last - first : 0) * kDissolveWindowShare));
    // Past either end the profile holds its end value: the cover above, the page below.
    double (^at)(long) = ^double(long i) { return v[MIN(MAX(i, 0L), (long)n - 1)]; };
    double (^slope)(long) = ^double(long k) { return (at(k) - at(k - w)) / w; };
    double peak = 0;
    for (long k = 0; k < (long)n + w; k++) peak = MAX(peak, fabs(slope(k)));
    long where = 0;
    for (long k = 0; k < (long)n; k++) {
        double turn = fabs(slope(k + w) - slope(k)) / peak;
        if (turn > out->crease) {
            out->crease = turn;
            where = k;
        }
    }
    if (out->crease > kDissolveCrease)
        return [NSString stringWithFormat:@"its slope turns by %.0f%% of its steepest within %.1fpt at row %ld: a crease",
                100 * out->crease, w / rowsPerPoint, where];
    return nil;
}
