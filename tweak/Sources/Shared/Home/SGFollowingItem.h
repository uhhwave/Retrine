#import <Foundation/Foundation.h>

// Match structural markers, never free-form song titles or descriptions.
static inline BOOL SGFollowingNonRelease(NSString *identifier) {
    if (!identifier.length) return NO;
    static NSRegularExpression *nonMusic;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        nonMusic = [NSRegularExpression regularExpressionWithPattern:
            @"(?:^|[^a-zA-Z]|(?<=[a-z])(?=[A-Z]))(?i:episodes?|podcasts?|audiobooks?|concerts?|live[._-]?events?|merch(?:andise)?|playlists?|editorial|promos?|promotions?|compilations?)(?=$|[^a-zA-Z]|[A-Z])|^spotify:(?:show|chapter|book|event):"
            options:0 error:nil];
    });
    return [nonMusic firstMatchInString:identifier options:0 range:NSMakeRange(0, identifier.length)] != nil;
}
