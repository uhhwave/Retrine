#import <Foundation/Foundation.h>

static inline BOOL isHangul(unichar c) {
    return (c >= 0xAC00 && c <= 0xD7A3) || (c >= 0x1100 && c <= 0x11FF) || (c >= 0x3130 && c <= 0x318F);
}

// Prefer breaks between Korean words; Core Text can still break an oversized word.
static inline NSString *SGLyricsKeptWhole(NSString *text) {
    if (![text containsString:@" "]) return text;
    NSMutableString *kept = nil;
    for (NSUInteger i = text.length - 1; i > 0; i--) {
        if (!isHangul([text characterAtIndex:i]) || !isHangul([text characterAtIndex:i - 1])) continue;
        if (!kept) kept = [text mutableCopy];
        [kept insertString:@"\u2060" atIndex:i];
    }
    return kept ?: text;
}
