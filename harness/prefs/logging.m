// Observe the real logging sink through the driver's existing in-memory log.
#import <Foundation/Foundation.h>
#import "Core/SGLog.h"
#import "../harness-fail.h"

int main(void) {
    @autoreleasepool {
        NSMutableSet<NSString *> *cards = nil, *sections = nil;
        __block NSUInteger keyReads = 0;
        NSString *(^key)(void) = ^{ keyReads++; return @"same key"; };
        uint64_t start = SGLogLastSeq();
        SGLogOnce(&cards, key(), @"redesign search: %@");
        HARNESS_CHECK([[SGLogRecent(start) valueForKey:@"text"] isEqual:@[@"redesign search: same key"]]);

        uint64_t afterFirst = SGLogLastSeq();
        SGLogOnce(&cards, key(), @"must not log: %@");
        HARNESS_CHECK(SGLogRecent(afterFirst).count == 0);
        HARNESS_CHECK(keyReads == 2);

        SGLogOnce(&sections, @"same key", @"redesign search: %@");
        HARNESS_CHECK([[SGLogRecent(afterFirst) valueForKey:@"text"] isEqual:@[@"redesign search: same key"]]);
        puts("PASS once-per-message logging: repeated key suppressed; separate sets independent");
        uint64_t beforeLocal = SGLogLastSeq();
        NSString *local = @"spotify:local:Artist:Album:Title:180";
        SGLog(@"%@ %@ %@", local, SGLogName(local, @"Title"), SGLogName(@"spotify:track:abc", @"Ordinary"));
        SGLog(@"%@", @"spotify%3Alocalfileimage%3a/private/cover.jpg spotify%253alocal%253AArtist");
        NSError *under = [NSError errorWithDomain:@"Disk" code:28 userInfo:nil];
        NSError *error = [NSError errorWithDomain:@"Export" code:-1 userInfo:@{
            NSUnderlyingErrorKey:under, NSLocalizedDescriptionKey:@"A private file"}];
        SGLog(@"write: %@", SGErrorCode(error));
        HARNESS_CHECK(([[SGLogRecent(beforeLocal) valueForKey:@"text"] isEqual:@[
            @"spotify:local:(file) (file) Ordinary",
            @"spotify:local:(file) spotify:local:(file)",
            @"write: Export -1 (Disk 28)"]]));
        uint64_t beforeTab = SGLogLastSeq();
        NSString *invite = @"spotify:playlist:example?pt=TAB_QUERY_MARKER&si=copy";
        SGLog(@"navbar: open %@ -> %@", invite, @"PlaylistHandler");
        SGLog(@"navbar: cannot open %@, dispatcher %@", invite, @"missing");
        HARNESS_CHECK(([[SGLogRecent(beforeTab) valueForKey:@"text"] isEqual:@[
            @"navbar: open (link) -> PlaylistHandler",
            @"navbar: cannot open (link), dispatcher missing"]]));
    }
    return 0;
}
