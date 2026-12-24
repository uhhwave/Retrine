#import "TrackColorSettings.h"
#import "Settings/SGPageStyle.h"

@implementation SGTrackColorPage
- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(colorsChanged:) name:SGTrackColorsChanged object:nil];
}
- (void)colorsChanged:(NSNotification *)note {
    [self tick];
}
@end

static void showLimit(void) {
    SGPresentInformation(SGTopController(), SGTrackColorsTitle(),
        [NSString stringWithFormat:SGL(@"trackcolors.limit", @"You can customize up to %lu songs and albums. Reset another song or album first."), (unsigned long)SGTrackColorsLimit]);
}

static SGModRow *colorRow(NSString *subject, NSString *field, NSString *title, NSString *symbol) {
    NSArray *choices = @[SGL(@"menu.default", @"Default"), SGL(@"menu.custom", @"Custom")];
    SGModRow *row = SGMenuRow(title, choices, ^NSString *{
        return choices[SGTrackColors()[subject][field] != nil];
    }, ^(NSInteger index) {
        if (!index) SGSetTrackColor(subject, field, nil);
        else if (SGTrackColorsFullFor(subject)) showLimit();
        else {
            NSNumber *current = SGTrackColorRGB(field, subject, nil);
            SGPickColor(title, current ? current.integerValue : SGSpotifyGreen, ^(NSInteger rgb) {
                if (!SGSetTrackColor(subject, field, @(rgb))) showLimit();
            });
        }
    });
    if ([subject isEqual:SGTrackColorsGlobal])
        SGSearchIdentified(row, [SGKeyTrackColors @"." stringByAppendingString:field]);
    else {
        NSNumber *global = SGTrackColorRGB(field, nil, nil);
        if (global) row.subtitle = [NSString stringWithFormat:SGL(@"trackcolors.global", @"Global: #%06lX"), global.unsignedLongValue];
    }
    return SGWithSymbol(row, symbol);
}

static NSArray *colorRows(NSString *subject) {
    return @[
        colorRow(subject, SGTrackColorTitle, SGL(@"trackcolors.title", @"Song title color"), @"music.note"),
        colorRow(subject, SGTrackColorArtist, SGL(@"trackcolors.artist", @"Artist name color"), @"person")
    ];
}

SGModSection *SGTrackColorSection(void) {
    return SGSection(SGTrackColorsTitle(), colorRows(SGTrackColorsGlobal));
}

void SGShowTrackColors(UIViewController *presenter, NSString *subject) {
    BOOL album = [subject hasPrefix:@"spotify:album:"];
    NSString *intro = album ? SGL(@"trackcolors.album_hint", @"On this album page, song colors take priority over album colors. Default uses the global setting.")
                            : SGL(@"trackcolors.song_hint", @"For this song in lists, Default uses the album color on its album page, then the global setting.");
    SGModRow *reset = SGActionRow(SGL(@"trackcolors.reset", @"Reset both"), nil, ^{
        SGSetTrackColor(subject, nil, nil);
    });
    SGShowPage(presenter, [[SGTrackColorPage alloc] initWithTitle:SGTrackColorsTitle() intro:intro
        sections:@[SGSection(nil, colorRows(subject)), SGSection(nil, @[reset])] footer:nil]);
}
