#import "SGRLyricLine.h"

static const NSInteger kTailMs = 600;
static const CGFloat kSungAt = 0.45;
static const double kEven = 0.45, kStep = 0.1;

NSArray<SGKaraokeLine *> *SGRLyricRowLines(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<SGKaraokeLine *> *shown = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) {
        if (line.timing != SGKaraokeTimingNone &&
            [SGKaraokeLineText(line) rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location != NSNotFound)
            [shown addObject:line];
    }
    return shown.count ? SGKaraokeInTimeOrder(shown) : nil;
}

SGRLyricMoment SGRLyricMomentAt(NSArray<SGKaraokeLine *> *lines, NSInteger ms) {
    SGRLyricMoment moment = {-1, 0, -1, -1};
    NSInteger change = NSIntegerMax, sungTo = 0, next = -1;
    for (SGKaraokeLine *line in lines) {
        if (line.start > ms) {
            next = line.start;
            change = MIN(change, next);
            break;
        }
        NSInteger end = SGKaraokeSungEnd(line);
        sungTo = MAX(sungTo, end);
        if (end > ms) change = MIN(change, end);
        else if (end + kTailMs > ms) change = MIN(change, end + kTailMs);
    }
    if (change != NSIntegerMax) moment.change = change;
    NSInteger lead = SGKaraokeLeadLine(lines, ms);
    if (lead < 0 || (ms >= sungTo + kTailMs && (next < 0 || next - sungTo >= SGLyricsPageBreakMs))) {
        moment.restFrom = sungTo;
        moment.restTo = next;
    } else moment.line = lead;
    return moment;
}

static NSValue *at(double seconds, CGFloat distance) {
    return [NSValue valueWithCGPoint:CGPointMake(seconds, distance)];
}

NSArray<NSValue *> *SGRLyricSweep(SGKaraokeLine *line, NSArray<NSNumber *> *ends) {
    NSMutableArray<NSValue *> *points = [NSMutableArray array];
    double t = 0;
    CGFloat x = 0;
    for (NSUInteger i = 0; i < line.words.count; i++) {
        SGKaraokeWord *word = line.words[i];
        t = MAX(t, (word.start - line.start) / 1000.0);
        x = MAX(x, ends[2 * i].doubleValue);
        [points addObject:at(t, x)];
        t = MAX(t, (word.end - line.start) / 1000.0);
        x = MAX(x, ends[2 * i + 1].doubleValue);
        [points addObject:at(t, x)];
    }
    return points;
}

CGFloat SGRLyricSweepAt(NSArray<NSValue *> *sweep, double t) {
    CGPoint before = sweep.firstObject.CGPointValue;
    if (t <= before.x) return before.y;
    for (NSValue *value in sweep) {
        CGPoint point = value.CGPointValue;
        if (point.x > t) return before.y + (point.y - before.y) * (t - before.x) / (point.x - before.x);
        before = point;
    }
    return before.y;
}

NSArray<NSValue *> *SGRLyricGlide(NSArray<NSValue *> *sweep, CGFloat width, CGFloat room) {
    CGFloat most = width - room;
    if (most <= 0 || !sweep.count) return @[at(0, 0)];
    double length = sweep.lastObject.CGPointValue.x + kEven;
    NSInteger steps = (NSInteger)ceil(length / kStep), reach = (NSInteger)round(kEven / kStep);
    NSMutableArray<NSNumber *> *wanted = [NSMutableArray arrayWithCapacity:(NSUInteger)steps + 1];
    for (NSInteger i = 0; i <= steps; i++) [wanted addObject:@(MIN(most, MAX(0, SGRLyricSweepAt(sweep, i * kStep) - room * kSungAt)))];
    NSMutableArray<NSValue *> *points = [NSMutableArray arrayWithCapacity:wanted.count];
    for (NSInteger i = 0; i <= steps; i++) {
        double sum = 0;
        for (NSInteger j = i - reach; j <= i + reach; j++) sum += wanted[(NSUInteger)MIN(steps, MAX(0, j))].doubleValue;
        [points addObject:at(i * kStep, sum / (2 * reach + 1))];
    }
    return points;
}

NSArray<NSValue *> *SGRLyricParts(SGKaraokeLine *line, NSArray<NSNumber *> *ends, CGFloat width, CGFloat room) {
    NSMutableArray<NSValue *> *parts = [NSMutableArray arrayWithObject:at(0, 0)];
    CGFloat from = 0;
    for (NSUInteger i = 0; i < line.words.count && width - from > room; i++) {
        CGFloat start = ends[2 * i].doubleValue, end = ends[2 * i + 1].doubleValue;
        if (end - from <= room) continue;
        double begin = MAX(0, (line.words[i].start - line.start) / 1000.0), length = MAX(0, (line.words[i].end - line.words[i].start) / 1000.0);
        if (start > from) {
            from = start;
            [parts addObject:at(begin, from)];
        }
        while (end - from > room) {
            from += room;
            [parts addObject:at(begin + length * (from - start) / (end - start), from)];
        }
    }
    return parts;
}
