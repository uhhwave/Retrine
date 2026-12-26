#import <UIKit/UIKit.h>
#import "Shared/LyricsSources/LyricsWordMatch.h"
#import "../harness-fail.h"
#import "corrections.inc"
#define CHECK HARNESS_CHECK

static NSArray *sheet(NSString *text) { return SGKaraokeStaticLines(@[text]); }

static NSArray *match(NSArray *lines, NSArray *donor, NSArray *texts, dispatch_block_t during) {
    __block NSArray *answer;
    SGLyricsMatchWords(lines, donor, texts, @[@0, @500, @1000], ^(NSArray *full, NSArray *page) {
        CHECK(NSThread.isMainThread);
        answer = texts ? page : full;
    });
    if (during) during();
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!answer && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    CHECK(answer);
    return answer;
}

static NSArray *filledLines(NSArray *lines, NSArray *donor) {
    return match(lines, donor, nil, nil);
}

static void fills(NSString *masked, NSString *from, NSString *expected) {
    NSArray *result = filledLines(sheet(masked), sheet(from));
    CHECK([SGKaraokeLineText(result.firstObject) isEqual:expected ?: masked]);
}

static void checkWords(void) {
    CHECK(SGLyricsMaskedWords(@[@"a gr**n lamp in the ****", @"a l*mp", @"a la**, a lam*", @"＊＊＊＊ lamp"]) == 5);
    CHECK(!SGLyricsMaskedWords(@[@"lamp*", @"* a footnote", @"*hums*", @"**hums**", @"5 * 5", @"5*5", @"♪", @""]));
    for (NSString *mask in @[@"gr**n", @"gre*n", @"g****", @"*****", @"****", @"gr＊＊n"])
        fills([NSString stringWithFormat:@"keep a %@ lamp", mask], @"keep a green lamp", @"keep a green lamp");
    fills(@"a c**d**sti*k here", @"a candlestick here", @"a candlestick here");
    fills(@"the ****'s lamp", @"the captain’s lamp", @"the captain's lamp");
    fills(@"a lamp, (gr**n), by the door", @"a lamp GREEN by the door", @"a lamp, (green), by the door");
    fills(@"a lamp-gr**n door", @"a lamp green door", @"a lamp-green door");
    fills(@"KEEP THE GR**N LAMP", @"keep the green lamp", @"KEEP THE GREEN LAMP");
    fills(@"**** lamp by the door", @"purple lamp by the door", @"Purple lamp by the door");
    fills(@"a gr**n **** lamp", @"a green copper lamp", @"a green copper lamp");
    fills(@"a gr**n lamp and a bl** door", @"a green lamp and a white door", @"a green lamp and a bl** door");
    fills(@"a gr**n lamp", @"a brown lamp", nil);
    fills(@"a g**n lamp", @"a green lamp", nil);
    fills(@"a ****** lamp", @"a green lamp", nil);
    fills(@"a ***** lamp", @"a purple lamp", nil);
    fills(@"the ****'s lamp", @"the captain lamp", nil);
    fills(@"a gr**n lamp", @"a **** lamp", nil);
    fills(@"a gr**n lamp", @"a lamp", nil);
    fills(@"a **** lamp", @"a 12 lamp", nil);
    fills(@"a **** lamp by the door", @"a purple candle by the door", nil);
    fills(@"a gr**n lamp", @"green hills", nil);
    fills(@"we go stra*e to the sea", @"we go straße to the sea", @"we go straße to the sea");
    fills(@"WE GO STRA*E TO THE SEA", @"we go straße to the sea", nil);
    fills(@"we go ﬁ*** to the sea", @"we go final to the sea", nil);
    fills(@"we go ｇｒ**ｎ to the sea", @"we go green to the sea", @"we go ｇｒeeｎ to the sea");
    fills(@"we go a*b*c to the sea", @"we go ae\u0301be\u0301c to the sea", @"we go ae\u0301be\u0301c to the sea");
    fills(@"we go **'** to the sea", @"we go bad to the sea", nil);
    fills(@"we go b*\u0301* to the sea", @"we go béd to the sea", nil);
    NSArray *near = SGKaraokeEstimatedLines(@[@1000], @[@"raise the **** lantern high"]);
    NSArray *far = SGKaraokeEstimatedLines(@[@9001], @[@"raise the purple lantern high"]);
    CHECK([SGKaraokeLineText(filledLines(near, far).firstObject) isEqual:@"raise the **** lantern high"]);
    NSArray *broken = SGKaraokeStaticLines(@[@"raise the", @"purple lantern high"]);
    CHECK([SGKaraokeLineText(filledLines(near, broken).firstObject) isEqual:@"raise the purple lantern high"]);
}

static void checkDashes(void) {
    CHECK(SGLyricsMaskedWords(@[@"the –s, the -s", @"we were –in' and the –'s lamp"]) == 4);
    NSArray *pauses = @[@"I keep a lamp – by the door", @"I– I keep it", @"uh-huh, a well-lit door",
        @"- who is there?", @"wait -", @"the lamp —, the door", @"a lamp --, a door",
        @"now –and then", @"–in the end", @"a lamp-, a door", @"so (I said –)", @"5 - 4"];
    CHECK(!SGLyricsMaskedWords(pauses));
    fills(@"I keep a lamp – by the door", @"I keep a lamp right by the door", nil);
    fills(@"I –ed the lamp", @"I painted the lamp", @"I painted the lamp");
    fills(@"the –'s lamp", @"the captain’s lamp", @"the captain's lamp");
    fills(@"–, keep the lamp", @"captain, keep the lamp", @"Captain, keep the lamp");
    fills(@"keep the lamp -, by the door", @"keep the lamp captain by the door", @"keep the lamp captain, by the door");
    fills(@"KEEP THE –S BY THE DOOR", @"keep the lanterns by the door", @"KEEP THE LANTERNS BY THE DOOR");
    fills(@"I –ed the lamp", @"I paint the lamp", nil);
    fills(@"I –ed the lamp", @"I painted a candle", nil);
    fills(@"I –ed the lamp", @"I ****ed the lamp", nil);
    NSArray *masked = @[@"I keep a - lamp", @"(– yes)", @"we –ed along"];
    NSArray *whole = @[@"I keep a purple lamp", @"(Captain yes)", @"we walked along"];
    CHECK(SGLyricsMaskedWords(masked) == 3);
    CHECK([match(SGKaraokeStaticLines(masked), SGKaraokeStaticLines(whole), masked, nil) isEqual:whole]);
    SGKaraokeLine *pieces = SGKaraokeLine.new;
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *part in @[@"we", @"–", @"ed,", @"here"]) {
        SGKaraokeWord *word = SGKaraokeWord.new;
        word.text = part; word.joined = words.count == 2;
        word.start = words.count * 100; word.end = word.start + 100;
        [words addObject:word];
    }
    pieces.words = words; pieces.end = 400;
    SGKaraokeLine *line = filledLines(@[pieces], sheet(@"we painted here")).firstObject;
    CHECK(line.words.count == 4 && [line.words[1].text isEqual:@"paint"] && [line.words[2].text isEqual:@"ed,"] && line.words[2].start == 200);
    CHECK([SGKaraokeSourceText(line) isEqual:@"we –ed, here"]);
}

static void checkBeats(void) {
    SGKaraokeLine *line = SGKaraokeLine.new;
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *part in @[@"a", @"c**", @"d**", @"sti*k", @"here"]) {
        SGKaraokeWord *beat = SGKaraokeWord.new;
        beat.joined = words.count == 2 || words.count == 3;
        beat.text = part; beat.start = words.count * 100; beat.end = beat.start + 100;
        [words addObject:beat];
    }
    line.words = words; line.end = 500; line.timing = SGKaraokeTimingWords;
    line.voice = @"v2"; line.align = SGKaraokeAlignTrailing;
    line.translation = @"촛대"; line.pronunciation = sheet(@"a reading").firstObject;
    line.backing = sheet(@"(oh the **** lamp)").firstObject;
    NSArray *donor = sheet(@"a candlestick here (oh the copper lamp)");
    SGKaraokeLine *full = filledLines(@[line], donor).firstObject;
    CHECK([SGKaraokeLineText(full) isEqual:@"a candlestick here"] && [SGKaraokeLineText(full.backing) isEqual:@"(oh the copper lamp)"]);
    CHECK([full.words[2].text isEqual:@"dle"] && full.words[2].joined && full.words[3].start == 300 && full.words[3].end == 400);
    CHECK(full.timing == SGKaraokeTimingWords && full.align == SGKaraokeAlignTrailing && [full.voice isEqual:@"v2"]);
    CHECK([full.translation isEqual:@"촛대"] && full.pronunciation == line.pronunciation);
    CHECK([SGKaraokeLineText(line) isEqual:@"a c**d**sti*k here"] && [SGKaraokeLineText(line.backing) isEqual:@"(oh the **** lamp)"]);
    NSArray *page = match(@[line], donor, @[@"a c**d**sti*k here (oh the **** lamp)", @"♪", @""], nil);
    CHECK([page isEqual:(@[@"a candlestick here (oh the copper lamp)", @"♪", @""])]);
    line.fileOwned = YES;
    CHECK([SGKaraokeLineText(filledLines(@[line], donor).firstObject) isEqual:@"a c**d**sti*k here"]);
}

@interface MainLine : SGKaraokeLine
@end
@implementation MainLine
- (NSArray *)words { CHECK(NSThread.isMainThread); return super.words; }
- (SGKaraokeLine *)backing { CHECK(NSThread.isMainThread); return super.backing; }
- (id)copyWithZone:(NSZone *)zone { CHECK(NSThread.isMainThread); return [super copyWithZone:zone]; }
@end

static void checkLiveAnnotations(void) {
    SGKaraokeLine *line = MainLine.new, *from = MainLine.new;
    line.words = [sheet(@"a gr**n lamp").firstObject words];
    from.words = [sheet(@"a green lamp").firstObject words];
    line.backing = MainLine.new;
    from.backing = MainLine.new;
    line.backing.words = [sheet(@"a bl** door").firstObject words];
    from.backing.words = [sheet(@"a blue door").firstObject words];
    line.note = @"old";
    line.translation = @"old";
    line.backing.pronunciation = sheet(@"old").firstObject;
    SGKaraokeLine *latest = sheet(@"new reading").firstObject;
    SGKaraokeLine *full = match(@[line], @[from], nil, ^{
        line.translation = @"new";
        line.pronunciation = latest;
        line.note = nil;
        line.backing.pronunciation = nil;
        line.backing.note = @"new backing note";
        from.translation = @"donor";
    }).firstObject;
    CHECK([SGKaraokeLineText(full) isEqual:@"a green lamp"] && [SGKaraokeLineText(full.backing) isEqual:@"a blue door"]);
    CHECK([full.translation isEqual:@"new"] && full.pronunciation == latest && !full.note);
    CHECK(!full.backing.pronunciation && [full.backing.note isEqual:@"new backing note"]);
}

static void checkCorrections(void) {
    NSArray *given = SGKaraokeStaticLines(@[@"a gr**n lamp", @"a green lamp", @"a gr**n lamp"]);
    NSArray *full = filledLines(given, SGKaraokeStaticLines(@[@"a green lamp", @"a green lamp", @"a green lamp"]));
    NSArray *keys = @[@"0|a gr**n lamp|0", @"0|a green lamp|0", @"0|a gr**n lamp|1"];
    CHECK([correctionKeys(given) isEqual:keys] && [correctionKeys(full) isEqual:keys]);
    NSArray *half = filledLines(sheet(@"a gr**n lamp and a bl** door"), sheet(@"a green lamp and a white door"));
    NSArray *both = filledLines(half, sheet(@"a green lamp and a blue door"));
    CHECK([SGKaraokeSourceText(both.firstObject) isEqual:@"a gr**n lamp and a bl** door"]);
}

int main(void) {
    @autoreleasepool {
        checkWords();
        checkDashes();
        checkBeats();
        checkLiveAnnotations();
        checkCorrections();
        puts("Lyrics words: masks, refusals, alignment, graphemes, clocks, backing, file ownership and correction keys passed");
    }
    return 0;
}
