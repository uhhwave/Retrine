#import "SongStats.h"

static SGModSection *SGPopularSettings(void) {
    NSMutableArray *choices = [NSMutableArray arrayWithObject:SGL(@"settings.artist.popular.default", @"Spotify default")];
    for (NSInteger i = 1; i <= SGPopularExpanded; i++) [choices addObject:@(i).stringValue];
    return SGNotedSection(SGL(@"settings.artist.hide.popular.title", @"Popular"), @[
        SGChoiceRow(SGL(@"settings.artist.popular.limit", @"Number of top songs"),
                    SGL(@"settings.artist.popular.hint", @"Choose a fixed maximum or keep Spotify’s Show more button."),
                    SGKeyPopularLimit, choices, 0),
        SGHideRow(SGL(@"settings.artist.popular.hide", @"Hide stream counts"), nil, SGKeyHidePopularStreams),
    ], SGRestartNote);
}
