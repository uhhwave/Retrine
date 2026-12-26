#import "SGRLyricLine.h"
#import "../harness-fail.h"

static SGKaraokeLine *line(NSInteger start, NSInteger count, NSInteger each) {
    NSMutableArray *words = [NSMutableArray array];
    for (NSInteger i = 0; i < count; i++) {
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = @"word";
        word.start = start + i * each;
        word.end = word.start + each;
        [words addObject:word];
    }
    SGKaraokeLine *made = [SGKaraokeLine new];
    made.words = words;
    made.start = start;
    made.end = start + count * each;
    made.timing = SGKaraokeTimingWords;
    return made;
}

static NSArray<NSNumber *> *ends(SGKaraokeLine *line) {
    NSMutableArray *ends = [NSMutableArray array];
    for (NSUInteger i = 0; i < line.words.count; i++) [ends addObjectsFromArray:@[@(i * 50), @(i * 50 + 40)]];
    return ends;
}

static void checkMoments(void) {
    NSArray *lines = @[line(10000, 4, 500), line(14000, 4, 500), line(30000, 4, 500)];
    SGRLyricMoment m = SGRLyricMomentAt(lines, 0);
    HARNESS_CHECK(m.line == -1 && m.restFrom == 0 && m.restTo == 10000 && m.change == 10000);
    m = SGRLyricMomentAt(lines, 10000);
    HARNESS_CHECK(m.line == 0 && m.change == 12000);
    HARNESS_CHECK(SGRLyricMomentAt(lines, 13900).line == 0);
    HARNESS_CHECK(SGRLyricMomentAt(lines, 14000).line == 1);
    m = SGRLyricMomentAt(lines, 16100);
    HARNESS_CHECK(m.line == 1 && m.change == 16600);
    m = SGRLyricMomentAt(lines, 16600);
    HARNESS_CHECK(m.line == -1 && m.restFrom == 16000 && m.restTo == 30000 && m.change == 30000);
    m = SGRLyricMomentAt(lines, 40000);
    HARNESS_CHECK(m.line == -1 && m.restTo == -1 && m.change == -1);
    NSArray *both = @[line(1000, 8, 500), line(3000, 2, 500), line(20000, 2, 500)];
    HARNESS_CHECK(SGRLyricMomentAt(both, 4500).line == 0);
    HARNESS_CHECK(SGRLyricMomentAt(both, 5700).line == -1);
}

static void checkLines(void) {
    SGKaraokeLine *note = line(0, 1, 500);
    note.words.firstObject.text = @"♪";
    SGKaraokeLine *untimed = line(0, 3, 0);
    untimed.timing = SGKaraokeTimingNone;
    HARNESS_CHECK(SGRLyricRowLines((@[note, untimed])) == nil);
    SGKaraokeLine *first = line(1000, 2, 500), *last = line(3000, 1, 500);
    NSArray *selected = SGRLyricRowLines(@[last, note, first, untimed]);
    HARNESS_CHECK([selected isEqual:(@[first, last])]);
}

static void checkSweep(void) {
    SGKaraokeLine *sung = line(5000, 4, 500);
    sung.words[2].start = 6300;
    NSArray *sweep = SGRLyricSweep(sung, ends(sung));
    HARNESS_CHECK(SGRLyricSweepAt(sweep, 0) == 0);
    HARNESS_CHECK(SGRLyricSweepAt(sweep, 0.25) == 20);
    HARNESS_CHECK(SGRLyricSweepAt(sweep, 99) == 190);
    sung.words[1].start = 4000;
    sung.words[1].end = 4100;
    CGPoint last = CGPointZero;
    for (NSValue *value in SGRLyricSweep(sung, ends(sung))) {
        CGPoint p = value.CGPointValue;
        HARNESS_CHECK(p.x >= last.x && p.y >= last.y);
        last = p;
    }
}

static void checkLongLines(void) {
    SGKaraokeLine *sung = line(0, 16, 300);
    NSArray<NSNumber *> *at = ends(sung);
    NSArray *sweep = SGRLyricSweep(sung, at);
    NSArray<NSValue *> *glide = SGRLyricGlide(sweep, 790, 300);
    HARNESS_CHECK(glide.firstObject.CGPointValue.y == 0 && glide.lastObject.CGPointValue.y == 490);
    CGFloat before = 0;
    for (NSValue *value in glide) {
        CGPoint p = value.CGPointValue;
        HARNESS_CHECK(p.y >= before && p.y - before < 20);
        before = p.y;
        CGFloat edge = SGRLyricSweepAt(sweep, p.x) - p.y;
        HARNESS_CHECK(edge >= 0 && edge <= 300);
    }
    NSArray<NSValue *> *parts = SGRLyricParts(sung, at, 790, 300);
    HARNESS_CHECK(parts.count == 3 && parts[1].CGPointValue.y == 300 && parts[2].CGPointValue.y == 600);
    parts = SGRLyricParts(line(0, 1, 3000), @[@0, @1000], 1000, 300);
    HARNESS_CHECK(parts.count == 4 && parts.lastObject.CGPointValue.y == 900);
    HARNESS_CHECK(SGRLyricParts(sung, at, 200, 300).count == 1);
}

int main(void) {
    @autoreleasepool {
        checkMoments();
        checkLines();
        checkSweep();
        checkLongLines();
        puts("lyric line: passed");
    }
    return 0;
}
