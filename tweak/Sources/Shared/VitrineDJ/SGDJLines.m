#import "SGDJLines.h"
#import "SGDJSeason.h"
#import "Core/SGLocalize.h"
#import <NaturalLanguage/NaturalLanguage.h>
#import "Shared/ListeningStats/SGPlayLog.h"

typedef struct { SGDJFacts needs; NSString *(^text)(void); } Line;
// Each says what the set is, and ends there: it goes with every line of kFirst. Those that need nothing are for a set of which
// nothing is known. Written to be heard: a host who knows the listener, in few words. They say nothing of how the listener feels.
static const Line kSet[] = {
    {0, ^{ return SGL(@"settings.dj.voice.set_1", @"Let's get some music going."); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_2", @"Got a fresh set for you."); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_3", @"Here are a few I picked for you."); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_4", @"New set, coming right up."); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_5", @"I've got a set lined up for you."); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_6", @"Time for some music."); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_7", @"How about a few songs?"); }},
    {0, ^{ return SGL(@"settings.dj.voice.set_8", @"Ready for some music?"); }},
    {SGDJFactAsked, ^{ return SGL(@"settings.dj.voice.asked_1", @"You asked for {request}, you got it."); }},
    {SGDJFactAsked, ^{ return SGL(@"settings.dj.voice.asked_2", @"{request}, coming right up."); }},
    {SGDJFactAsked, ^{ return SGL(@"settings.dj.voice.asked_3", @"Here's what I found for {request}."); }},
    {SGDJFactAsked, ^{ return SGL(@"settings.dj.voice.asked_4", @"You wanted {request}, so here we go."); }},
    {SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.known_1", @"Here are a few you already know."); }},
    {SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.known_2", @"Here are some of your favorites."); }},
    {SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.known_3", @"Time for some songs you know."); }},
    {SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.known_4", @"Let's go with a few you know."); }},
    {SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.known_5", @"You'll know these ones."); }},
    {SGDJFactMostPlayed, ^{ return SGL(@"settings.dj.voice.most_played_1", @"Here are some of your most played songs."); }},
    {SGDJFactMostPlayed, ^{ return SGL(@"settings.dj.voice.most_played_2", @"These are the ones you keep coming back to."); }},
    {SGDJFactMostPlayed, ^{ return SGL(@"settings.dj.voice.most_played_3", @"You've had these on a lot lately."); }},
    {SGDJFactMostPlayed, ^{ return SGL(@"settings.dj.voice.most_played_4", @"Let's hear the songs you play the most."); }},
    {SGDJFactBefore, ^{ return SGL(@"settings.dj.retrine.here_are_some_songs_you_used_to_play_a_lot", @"Here are some songs you used to play a lot."); }},
    {SGDJFactBefore, ^{ return SGL(@"settings.dj.retrine.let_s_go_back_to_songs_you_played_a_lot_before", @"Let's go back to songs you played a lot before."); }},
    {SGDJFactBefore, ^{ return SGL(@"settings.dj.retrine.do_you_remember_these", @"Do you remember these?"); }},
    {SGDJFactSaved, ^{ return SGL(@"settings.dj.retrine.here_are_some_of_your_liked_songs", @"Here are some of your Liked Songs."); }},
    {SGDJFactSaved, ^{ return SGL(@"settings.dj.retrine.you_liked_all_of_these", @"You liked all of these."); }},
    {SGDJFactSaved, ^{ return SGL(@"settings.dj.retrine.let_s_play_some_songs_you_liked", @"Let's play some songs you liked."); }},
    {SGDJFactFind, ^{ return SGL(@"settings.dj.retrine.let_s_start_with_one_i_played_you_before", @"Let's start with one I played you before."); }},
    {SGDJFactFind, ^{ return SGL(@"settings.dj.retrine.i_played_you_this_first_one_before_after_it_songs_you_know", @"I played you this first one before. After it, songs you know."); }},
    {SGDJFactFind, ^{ return SGL(@"settings.dj.retrine.one_from_an_earlier_set_first_then_songs_you_know", @"One from an earlier set first, then songs you know."); }},
    {SGDJFactFind, ^{ return SGL(@"settings.dj.retrine.you_heard_this_first_one_from_me_before_the_rest_you_know", @"You heard this first one from me before. The rest you know."); }},
    {SGDJFactNew, ^{ return SGL(@"settings.dj.voice.new_1", @"Time for something new."); }},
    {SGDJFactNew, ^{ return SGL(@"settings.dj.voice.new_2", @"Here are some you may not have heard yet."); }},
    {SGDJFactNew, ^{ return SGL(@"settings.dj.voice.new_3", @"Let's find you something new."); }},
    {SGDJFactNew, ^{ return SGL(@"settings.dj.voice.new_4", @"I've got a few new ones for you."); }},
    {SGDJFactNew, ^{ return SGL(@"settings.dj.voice.new_5", @"Let's see if there's a new favorite in here."); }},
    {SGDJFactPopular, ^{ return SGL(@"settings.dj.voice.popular_1", @"Here's what a lot of people are playing."); }},
    {SGDJFactPopular, ^{ return SGL(@"settings.dj.voice.popular_2", @"Let's check in on the hits."); }},
    {SGDJFactPopular, ^{ return SGL(@"settings.dj.voice.popular_3", @"Time for some of the big hits."); }},
    {SGDJFactPopular, ^{ return SGL(@"settings.dj.voice.popular_4", @"Here are a few crowd favorites."); }},
    {SGDJFactListed, ^{ return SGL(@"settings.dj.voice.listed_1", @"Let's dip into {playlist}."); }},
    {SGDJFactListed, ^{ return SGL(@"settings.dj.voice.listed_2", @"Here are a few from {playlist}."); }},
    {SGDJFactListed, ^{ return SGL(@"settings.dj.voice.listed_3", @"These come straight from {playlist}."); }},
    {SGDJFactListed, ^{ return SGL(@"settings.dj.voice.listed_4", @"Let's see what's in {playlist}."); }},
    {SGDJFactDecade, ^{ return SGL(@"settings.dj.voice.decade_1", @"Here's some music from the {decade}s."); }},
    {SGDJFactDecade, ^{ return SGL(@"settings.dj.voice.decade_2", @"How about something from the {decade}s?"); }},
    {SGDJFactDecade, ^{ return SGL(@"settings.dj.voice.decade_3", @"Let's hear a few from the {decade}s."); }},
    {SGDJFactPast, ^{ return SGL(@"settings.dj.voice.past_1", @"Let's go back to the {decade}s."); }},
    {SGDJFactPast, ^{ return SGL(@"settings.dj.voice.past_2", @"Taking it back to the {decade}s."); }},
    {SGDJFactGenre, ^{ return SGL(@"settings.dj.voice.genre_1", @"How about some {genre}?"); }},
    {SGDJFactGenre, ^{ return SGL(@"settings.dj.voice.genre_2", @"Time for some {genre}."); }},
    {SGDJFactGenre, ^{ return SGL(@"settings.dj.voice.genre_3", @"Let's put on some {genre}."); }},
    {SGDJFactGenre, ^{ return SGL(@"settings.dj.voice.genre_4", @"Here's some {genre} for you."); }},
    {SGDJFactMood, ^{ return SGL(@"settings.dj.voice.mood_1", @"Here's some {mood} music."); }},
    {SGDJFactMood, ^{ return SGL(@"settings.dj.voice.mood_2", @"Let's put on some {mood} music."); }},
    {SGDJFactMood, ^{ return SGL(@"settings.dj.voice.mood_3", @"I've got a theme for this one: {mood}."); }},
    {SGDJFactMood, ^{ return SGL(@"settings.dj.voice.mood_4", @"The theme this time: {mood}."); }},
    {SGDJFactMoment, ^{ return SGL(@"settings.dj.retrine.this_one_fits_the_moment", @"This one fits the moment."); }},
    {SGDJFactMoment, ^{ return SGL(@"settings.dj.retrine.here_s_something_for_right_now", @"Here's something for right now."); }},
    {SGDJFactUsual, ^{ return SGL(@"settings.dj.voice.usual_1", @"Here's something close to what you usually play."); }},
    {SGDJFactUsual, ^{ return SGL(@"settings.dj.voice.usual_2", @"This one should sound like you."); }},
    {SGDJFactUsual, ^{ return SGL(@"settings.dj.voice.usual_3", @"Let's go with your kind of music."); }},
    {SGDJFactUsual, ^{ return SGL(@"settings.dj.voice.usual_4", @"This one's right up your alley."); }},
    {SGDJFactLike, ^{ return SGL(@"settings.dj.voice.like_1", @"Here's more like {seed}."); }},
    {SGDJFactLike, ^{ return SGL(@"settings.dj.voice.like_2", @"If you like {seed}, this one's for you."); }},
    {SGDJFactLike, ^{ return SGL(@"settings.dj.voice.like_3", @"Here are a few in the style of {seed}."); }},
    {SGDJFactLike, ^{ return SGL(@"settings.dj.voice.like_4", @"How about some music like {seed}?"); }},
    {SGDJFactLike, ^{ return SGL(@"settings.dj.voice.like_5", @"Let's hear what goes well with {seed}."); }},
    {SGDJFactListening, ^{ return SGL(@"settings.dj.voice.listening_1", @"I see you've been listening to {seed}. Here's more like that."); }},
    {SGDJFactListening, ^{ return SGL(@"settings.dj.voice.listening_2", @"You've had {seed} on lately, so here's more like it."); }},
    {SGDJFactListening, ^{ return SGL(@"settings.dj.voice.listening_3", @"Been listening to {seed}, I see. Here's more of that sound."); }},
    {SGDJFactQueued, ^{ return SGL(@"settings.dj.retrine.you_put_on_seed_so_here_s_more_like_it", @"You put on {seed}, so here's more like it."); }},
    {SGDJFactQueued, ^{ return SGL(@"settings.dj.retrine.good_pick_seed_let_s_stay_with_that", @"Good pick, {seed}. Let's stay with that."); }},
    {SGDJFactQueued, ^{ return SGL(@"settings.dj.retrine.you_chose_seed_and_these_go_well_with_it", @"You chose {seed}, and these go well with it."); }},
    {SGDJFactLiked, ^{ return SGL(@"settings.dj.retrine.you_liked_seed_so_here_s_more_like_it", @"You liked {seed}, so here's more like it."); }},
    {SGDJFactLiked, ^{ return SGL(@"settings.dj.retrine.since_you_liked_seed_try_these", @"Since you liked {seed}, try these."); }},
    {SGDJFactLiked, ^{ return SGL(@"settings.dj.retrine.i_saw_you_liked_seed_here_s_more_of_that", @"I saw you liked {seed}. Here's more of that."); }},
    {SGDJFactEnded, ^{ return SGL(@"settings.dj.retrine.that_was_seed_here_s_more_like_it", @"That was {seed}. Here's more like it."); }},
    {SGDJFactEnded, ^{ return SGL(@"settings.dj.retrine.that_was_seed_and_these_go_well_with_it", @"That was {seed}, and these go well with it."); }},
    {SGDJFactEnded, ^{ return SGL(@"settings.dj.retrine.you_just_heard_seed_let_s_stay_with_that_sound", @"You just heard {seed}. Let's stay with that sound."); }},
    {SGDJFactBest, ^{ return SGL(@"settings.dj.retrine.here_are_some_of_the_best_genre_songs_of_year", @"Here are some of the best {genre} songs of {year}."); }},
    {SGDJFactBest, ^{ return SGL(@"settings.dj.retrine.let_s_look_back_at_the_genre_songs_of_year", @"Let's look back at the {genre} songs of {year}."); }},
    {SGDJFactBest, ^{ return SGL(@"settings.dj.retrine.these_genre_songs_stood_out_in_year", @"These {genre} songs stood out in {year}."); }},
    {SGDJFactBest, ^{ return SGL(@"settings.dj.retrine.did_you_hear_these_genre_songs_in_year", @"Did you hear these {genre} songs in {year}?"); }},
    {SGDJFactChristmas, ^{ return SGL(@"settings.dj.retrine.it_s_december_so_here_s_some_christmas_music", @"It's December, so here's some Christmas music."); }},
    {SGDJFactChristmas, ^{ return SGL(@"settings.dj.retrine.how_about_some_christmas_songs", @"How about some Christmas songs?"); }},
    {SGDJFactChristmas, ^{ return SGL(@"settings.dj.retrine.let_s_put_on_some_christmas_music", @"Let's put on some Christmas music."); }},
    {SGDJFactChristmas, ^{ return SGL(@"settings.dj.retrine.time_for_a_few_christmas_songs", @"Time for a few Christmas songs."); }},
    {SGDJFactHalloween, ^{ return SGL(@"settings.dj.retrine.halloween_is_close_so_here_are_some_songs_for_it", @"Halloween is close, so here are some songs for it."); }},
    {SGDJFactHalloween, ^{ return SGL(@"settings.dj.retrine.how_about_some_halloween_music", @"How about some Halloween music?"); }},
    {SGDJFactHalloween, ^{ return SGL(@"settings.dj.retrine.let_s_put_on_some_halloween_music", @"Let's put on some Halloween music."); }},
    {SGDJFactHalloween, ^{ return SGL(@"settings.dj.retrine.time_for_a_few_halloween_songs", @"Time for a few Halloween songs."); }},
    {SGDJFactAround, ^{ return SGL(@"settings.dj.voice.around_1", @"Let's build a set around one song."); }},
    {SGDJFactAround, ^{ return SGL(@"settings.dj.voice.around_2", @"Here's one song, and then more like it."); }},
    {SGDJFactAround, ^{ return SGL(@"settings.dj.voice.around_3", @"This one starts with a song and goes from there."); }},
    {SGDJFactAround, ^{ return SGL(@"settings.dj.voice.around_4", @"One song first, then a few that go with it."); }},
    {SGDJFactGoesOn, ^{ return SGL(@"settings.dj.voice.goes_on_1", @"Here's some more of what you like."); }},
    {SGDJFactGoesOn, ^{ return SGL(@"settings.dj.voice.goes_on_2", @"A few more like that."); }},
    {SGDJFactGoesOn, ^{ return SGL(@"settings.dj.voice.goes_on_3", @"Let's keep this going."); }},
    {SGDJFactGoesOn, ^{ return SGL(@"settings.dj.voice.goes_on_4", @"More where that came from."); }},
    {SGDJFactGoesOn, ^{ return SGL(@"settings.dj.voice.goes_on_5", @"And on we go with a few more."); }},
    {SGDJFactGoesOn | SGDJFactAsked, ^{ return SGL(@"settings.dj.voice.goes_on_asked_1", @"Still going with {request}."); }},
    {SGDJFactGoesOn | SGDJFactAsked, ^{ return SGL(@"settings.dj.voice.goes_on_asked_2", @"Sticking with {request}."); }},
    {SGDJFactGoesOn | SGDJFactNear, ^{ return SGL(@"settings.dj.retrine.more_songs_close_to_what_you_asked_for", @"More songs close to what you asked for."); }},
    {SGDJFactGoesOn | SGDJFactNear, ^{ return SGL(@"settings.dj.retrine.these_go_well_with_what_you_asked_for", @"These go well with what you asked for."); }},
    {SGDJFactGoesOn | SGDJFactNear | SGDJFactAsked, ^{ return SGL(@"settings.dj.retrine.staying_close_to_request", @"Staying close to {request}."); }},
    {SGDJFactGoesOn | SGDJFactNear | SGDJFactAsked, ^{ return SGL(@"settings.dj.retrine.here_s_more_that_goes_with_request", @"Here's more that goes with {request}."); }},
    {SGDJFactGoesOn | SGDJFactNew, ^{ return SGL(@"settings.dj.voice.goes_on_new_1", @"A few more new ones."); }},
    {SGDJFactGoesOn | SGDJFactNew, ^{ return SGL(@"settings.dj.voice.goes_on_new_2", @"Here are some more you may not know."); }},
    {SGDJFactGoesOn | SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.goes_on_known_1", @"A few more you know."); }},
    {SGDJFactGoesOn | SGDJFactKnown, ^{ return SGL(@"settings.dj.voice.goes_on_known_2", @"And some more of your favorites."); }},
    {SGDJFactGoesOn | SGDJFactPopular, ^{ return SGL(@"settings.dj.voice.goes_on_popular_1", @"A few more of the hits."); }},
    {SGDJFactGoesOn | SGDJFactPopular, ^{ return SGL(@"settings.dj.voice.goes_on_popular_2", @"And some more that a lot of people are playing."); }},
};
enum { kSetCount = sizeof kSet / sizeof kSet[0] };

NSArray<NSString *> *SGDJSetLines(void) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < kSetCount; i++) [all addObject:kSet[i].text()];
    return all;
}
NSArray<NSString *> *SGDJFirstSongLines(void) {
    return @[
        SGL(@"settings.dj.voice.first_1", @"First up, {song} by {artist}."),
        SGL(@"settings.dj.voice.first_2", @"Kicking off with {song} by {artist}."),
        SGL(@"settings.dj.voice.first_3", @"Starting with {song} by {artist}."),
        SGL(@"settings.dj.voice.first_4", @"Here's {artist} with {song}."),
        SGL(@"settings.dj.voice.first_5", @"This is {song} by {artist}."),
        SGL(@"settings.dj.voice.first_6", @"Let's start with {song} by {artist}."),
        SGL(@"settings.dj.voice.first_7", @"We open with {song} by {artist}."),
        SGL(@"settings.dj.voice.first_8", @"The first one is {song} by {artist}."),
        SGL(@"settings.dj.voice.first_9", @"Up first, {artist} with {song}."),
        SGL(@"settings.dj.voice.first_10", @"And now, {song} by {artist}."),
        SGL(@"settings.dj.voice.first_11", @"Next, {song} by {artist}."),
        SGL(@"settings.dj.voice.first_12", @"Coming up, {song} by {artist}."),
    ];
}

// "Here" of "Here's" and of "Here are".
static NSString *firstWord(NSString *sentence) {
    return [sentence componentsSeparatedByCharactersInSet:NSCharacterSet.letterCharacterSet.invertedSet].firstObject;
}

// One of `lines` that is not in `said`, nil when all are. It starts with another word than the last sentence of `before` if it can: "Here's some
// Rock for you. Here's Queen with ..." sounds read out.
static NSString *lineAfter(NSString *before, NSArray<NSString *> *lines, NSArray<NSString *> *said, double (^random)(void)) {
    NSString *word = firstWord([before componentsSeparatedByString:@". "].lastObject);
    NSMutableArray<NSString *> *able = [NSMutableArray array], *alike = [NSMutableArray array];
    for (NSString *line in lines) if (![said containsObject:line]) [word.length && [firstWord(line) isEqualToString:word] ? alike : able addObject:line];
    if (!able.count) able = alike;
    return able.count ? able[MIN((NSUInteger)(random() * able.count), able.count - 1)] : nil;
}

NSArray<NSString *> *SGDJIntroduction(SGDJFacts facts, NSArray<NSString *> *said, double (^random)(void)) {
    NSMutableArray<NSString *> *able = [NSMutableArray array], *any = [NSMutableArray array];
    for (NSUInteger i = 0; i < kSetCount; i++) {
        SGDJFacts needs = kSet[i].needs;
        if (!needs) [any addObject:kSet[i].text()];
        if ((facts ^ needs) & (SGDJFactGoesOn | SGDJFactNear)) continue;
        if (facts & SGDJFactGoesOn ? (needs & facts) == needs : facts & SGDJFactAsked ? needs == SGDJFactAsked : needs ? (needs & facts) != 0 : !facts) [able addObject:kSet[i].text()];
    }
    NSString *set = lineAfter(nil, able, said, random);
    if (!set && !(facts & SGDJFactGoesOn)) set = lineAfter(nil, any, said, random);
    if (set && facts & SGDJFactGoesOn && random() < 0.5) return @[set];
    // There are more of these than sets whose lines are kept, so one is always left.
    NSString *song = lineAfter(set, SGDJFirstSongLines(), said, random);
    return set ? @[set, song] : @[song];
}

#pragma mark - What is true of a set

static BOOL matches(NSString *text, NSString *pattern) { return [text rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound; }

NSString *SGDJTopic(SGDJAbout about, NSString *name) {
    if (about == SGDJAboutNothing || about == SGDJAboutDaily || !matches(name ?: @"", @"^\\S.* Mix$")) return nil;
    NSString *topic = [name substringToIndex:name.length - 4];
    if (matches(topic, @"\\bmix\\b")) return nil;
    // Of two digits only those of the last century: the 20s can be either.
    if (about == SGDJAboutDecade) return matches(topic, @"^([3-9]0|(19|20)[0-9]0)s$") ? [topic substringToIndex:topic.length - 1] : nil;
    // A longer one is a title, "Songs to Sing in the Car", that no line has a place for.
    if (about == SGDJAboutMood && [topic componentsSeparatedByString:@" "].count > 2) return nil;
    return topic;
}

NSArray<SGPlay *> *SGDJOwnPlays(NSArray<SGPlay *> *plays, NSArray<SGPlay *> *chosen) {
    NSMutableDictionary<NSString *, NSMutableArray<SGPlay *> *> *byAddress = [NSMutableDictionary dictionary];
    for (SGPlay *one in chosen) {
        if (!byAddress[one.uri]) byAddress[one.uri] = [NSMutableArray array];
        [byAddress[one.uri] addObject:one];
    }
    return [plays filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGPlay *play, NSDictionary *bindings) {
        // Both times are in whole seconds, and taken one after the other.
        for (SGPlay *one in byAddress[play.uri]) if (play.end >= one.end - one.ms / 1000 - 2 && play.end <= one.end + 2) return NO;
        return YES;
    }]];
}

static NSArray<NSString *> *mostOf(NSCountedSet<NSString *> *counted, NSUInteger least) {
    NSSet *enough = [counted objectsPassingTest:^BOOL(NSString *uri, BOOL *stop) { return [counted countForObject:uri] >= least; }];
    return [enough.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [@([counted countForObject:b]) compare:@([counted countForObject:a])];
    }];
}

NSArray<NSString *> *SGDJTopSongs(NSArray<SGPlay *> *plays, int64_t now, NSUInteger most) {
    NSCountedSet<NSString *> *counted = [NSCountedSet set];
    for (SGPlay *play in plays) if (play.end >= now - 30 * 86400 && [play.uri hasPrefix:@"spotify:track:"]) [counted addObject:play.uri];
    NSArray<NSString *> *uris = mostOf(counted, 1);
    return [uris subarrayWithRange:NSMakeRange(0, MIN(uris.count, most))];
}

NSArray<NSString *> *SGDJThrowbacks(NSArray<SGPlay *> *own, NSArray<SGPlay *> *all, int64_t now, NSUInteger most) {
    enum { kPlays = 5, kDays = 180 };
    NSCountedSet<NSString *> *counted = [NSCountedSet set];
    NSMutableDictionary<NSString *, SGPlay *> *any = [NSMutableDictionary dictionary];
    for (SGPlay *play in own) if ([play.uri hasPrefix:@"spotify:track:"]) {
        [counted addObject:play.uri];
        any[play.uri] = play;
    }
    // A play from the short history has no address, and a single and its album are two addresses.
    NSString *(^name)(SGPlay *) = ^(SGPlay *play) { return [NSString stringWithFormat:@"%@\n%@", play.title, play.artist].lowercaseString; };
    NSMutableSet<NSString *> *lately = [NSMutableSet set];
    for (SGPlay *play in all) if (play.end >= now - kDays * 86400) [lately addObjectsFromArray:@[play.uri, name(play)]];
    NSMutableArray<NSString *> *songs = [NSMutableArray array];
    for (NSString *song in mostOf(counted, kPlays)) {
        if (songs.count == most) break;
        if (![lately containsObject:song] && ![lately containsObject:name(any[song])]) [songs addObject:song];
    }
    return songs;
}

NSSet<NSString *> *SGDJListened(NSArray<SGPlay *> *plays, int64_t now) {
    NSCountedSet<NSString *> *counted = [NSCountedSet set];
    for (SGPlay *play in plays) if (play.end >= now - 7 * 86400) {
        [counted addObject:play.uri];
        [counted addObject:play.artist];
    }
    return [counted objectsPassingTest:^BOOL(NSString *one, BOOL *stop) { return one.length && [counted countForObject:one] >= 3; }];
}

SGDJFacts SGDJFactsOf(SGDJSource *source, BOOL asked, NSString *song, NSSet<NSString *> *listened, NSInteger year, NSMutableDictionary<NSString *, NSString *> *names) {
    if (asked && source.name) {
        names[@"request"] = source.name;
        return SGDJFactAsked;
    }
    if (source.cause && source.seedName) {
        names[@"seed"] = source.seedName;
        return source.cause == SGDJCauseLiked ? SGDJFactLiked : source.cause == SGDJCauseEnded ? SGDJFactEnded : SGDJFactQueued;
    }
    NSString *topic = SGDJTopic(source.about, source.name), *seed = source.seedName;
    SGDJFacts facts = 0;
    if (source.kind == SGDJKindMix) switch (topic ? source.about : SGDJAboutNothing) {
        case SGDJAboutDecade:
            names[@"decade"] = topic;
            facts = SGDJFactDecade | (topic.length == 2 || topic.integerValue < year / 10 * 10 ? SGDJFactPast : 0);
            break;
        case SGDJAboutGenre: names[@"genre"] = topic; facts = SGDJFactGenre; break;
        case SGDJAboutMood: names[@"mood"] = topic; facts = SGDJFactMood; break;
        case SGDJAboutArtist: seed = topic; break;
        default: facts = SGDJFactUsual;
    }
    if (source.kind == SGDJKindMix && source.fits) facts = (facts & ~SGDJFactUsual) | SGDJFactMoment;
    if (source.kind == SGDJKindYear) {
        NSArray<NSString *> *best = SGDJBestOf(source.name);
        names[@"genre"] = best.firstObject;
        names[@"year"] = best.lastObject;
        return best ? SGDJFactBest : 0;
    }
    if (source.kind == SGDJKindHoliday) return source.about == SGDJAboutHalloween ? SGDJFactHalloween : SGDJFactChristmas;
    if (source.kind == SGDJKindFamiliar) facts |= SGDJFactKnown;
    if ([source.uri isEqualToString:SGDJMostPlayed]) facts |= SGDJFactMostPlayed;
    if ([source.uri isEqualToString:SGDJThrowback]) facts |= SGDJFactBefore;
    if ([source.uri isEqualToString:SGDJLiked]) facts |= SGDJFactSaved;
    if (source.kind == SGDJKindNew) facts |= SGDJFactNew;
    if (source.kind == SGDJKindPopular) facts |= SGDJFactPopular;
    if (source.kind != SGDJKindMix && [source.uri hasPrefix:@"spotify:playlist:"] && source.name && !matches(source.name, @"\\bmix\\b")) {
        names[@"playlist"] = source.name;
        facts |= SGDJFactListed;
    }
    if ([source.seed isEqualToString:song]) return facts | SGDJFactAround;
    if (!seed) return facts;
    names[@"seed"] = seed;
    // A song is known by its address, and an artist by the name, as Listening stats has no more.
    BOOL lately = [listened containsObject:[source.seed hasPrefix:@"spotify:track:"] ? source.seed : seed];
    return facts | SGDJFactLike | (lately ? SGDJFactListening : 0);
}

SGDJFacts SGDJFactsOfMore(SGDJSource *source, BOOL request, NSMutableDictionary<NSString *, NSString *> *names) {
    if (request) {
        names[@"request"] = source.name;
        return SGDJFactGoesOn | (source.near ? SGDJFactNear : 0) | (source.name ? SGDJFactAsked : 0);
    }
    return SGDJFactGoesOn | (source.kind == SGDJKindNew ? SGDJFactNew : source.kind == SGDJKindFamiliar ? SGDJFactKnown : source.kind == SGDJKindPopular ? SGDJFactPopular : 0);
}

NSString *SGDJReason(SGDJSource *source, BOOL asked, NSMutableDictionary<NSString *, NSString *> *names) {
    names[@"seed"] = source.seedName;
    if ([source.uri isEqualToString:SGDJRequested]) {
        names[@"request"] = source.name;
        if (source.near) return source.name ? @"Close to {request}" : @"Close to what you asked for";
        return source.seedName ? @"You asked for more like {seed}" : source.name ? @"You asked for {request}" : @"What you asked for";
    }
    if (asked && source.kind == SGDJKindNew) return @"You asked for something new";
    if (asked && source.kind == SGDJKindFamiliar) return @"You asked for songs you know";
    if (asked && source.kind == SGDJKindPopular) return @"You asked for what is popular";
    if (source.cause && source.cause != SGDJCauseEnded && source.seedName) return source.cause == SGDJCauseLiked ? @"Because you liked {seed}" : @"Because you queued {seed}";
    if ([source.uri isEqualToString:SGDJTasters]) return @"Finding out what you're in the mood for";
    if ([source.uri isEqualToString:SGDJMostPlayed]) return @"Songs you played the most lately";
    if ([source.uri isEqualToString:SGDJThrowback]) return @"Songs you used to play a lot";
    if ([source.uri isEqualToString:SGDJLiked]) return @"From your Liked Songs";
    if (source.name && !matches(source.name, @"\\bmix\\b")) names[@"playlist"] = source.name;
    BOOL listed = names[@"playlist"] != nil;
    NSString *topic = SGDJTopic(source.about, source.name);
    switch (source.kind) {
        case SGDJKindNow: return @"From your daylist";
        case SGDJKindFamiliar: return listed ? @"Songs you know, from {playlist}" : @"Songs you know";
        case SGDJKindNew: return listed ? @"New picks for you, from {playlist}" : @"New picks for you";
        case SGDJKindPopular: return listed ? @"Popular songs, from {playlist}" : @"Popular songs";
        case SGDJKindRadio: return source.seedName ? @"More like {seed}" : @"More like a song you know";
        case SGDJKindHoliday: return source.about == SGDJAboutHalloween ? @"Halloween music" : @"Christmas music";
        case SGDJKindYear: {
            NSArray<NSString *> *best = SGDJBestOf(source.name);
            names[@"genre"] = best.firstObject;
            names[@"year"] = best.lastObject;
            return best ? @"The best {genre} songs of {year}" : @"Popular songs";
        }
        case SGDJKindMix: break;
    }
    if (!topic && source.fits) return @"Picked for right now";
    if (!topic) return @"Close to what you usually play";
    switch (source.about) {
        case SGDJAboutDecade: names[@"decade"] = topic; return @"The {decade}s, made for you";
        case SGDJAboutGenre: names[@"genre"] = topic; return @"{genre}, made for you";
        case SGDJAboutMood: names[@"mood"] = topic; return @"{mood}, made for you";
        default: names[@"seed"] = topic; return @"More like {seed}";   // an artist's
    }
}

// Reasons are saved in English so a language change also applies to a restored set.
NSString *SGDJLocalizedReason(NSString *reason) {
    if ([reason isEqualToString:@"Close to {request}"]) return SGL(@"settings.dj.retrine.close_to_request", @"Close to {request}");
    if ([reason isEqualToString:@"Close to what you asked for"]) return SGL(@"settings.dj.retrine.close_to_what_you_asked_for", @"Close to what you asked for");
    if ([reason isEqualToString:@"Because you liked {seed}"]) return SGL(@"settings.dj.retrine.because_you_liked_seed", @"Because you liked {seed}");
    if ([reason isEqualToString:@"Because you queued {seed}"]) return SGL(@"settings.dj.retrine.because_you_queued_seed", @"Because you queued {seed}");
    if ([reason isEqualToString:@"Finding out what you're in the mood for"]) return SGL(@"settings.dj.retrine.finding_out_what_you_re_in_the_mood_for", @"Finding out what you're in the mood for");
    if ([reason isEqualToString:@"Songs you used to play a lot"]) return SGL(@"settings.dj.retrine.songs_you_used_to_play_a_lot", @"Songs you used to play a lot");
    if ([reason isEqualToString:@"From your Liked Songs"]) return SGL(@"settings.dj.retrine.from_your_liked_songs", @"From your Liked Songs");
    if ([reason isEqualToString:@"Halloween music"]) return SGL(@"settings.dj.retrine.halloween_music", @"Halloween music");
    if ([reason isEqualToString:@"Christmas music"]) return SGL(@"settings.dj.retrine.christmas_music", @"Christmas music");
    if ([reason isEqualToString:@"The best {genre} songs of {year}"]) return SGL(@"settings.dj.retrine.the_best_genre_songs_of_year", @"The best {genre} songs of {year}");
    if ([reason isEqualToString:@"Picked for right now"]) return SGL(@"settings.dj.retrine.picked_for_right_now", @"Picked for right now");
    if ([reason isEqualToString:@"Songs you've heard before"]) return SGL(@"settings.dj.retrine.songs_you_ve_heard_before", @"Songs you've heard before");
    if ([reason isEqualToString:@"You asked for more like {seed}"]) return SGL(@"settings.dj.reason.asked_like", @"You asked for more like {seed}");
    if ([reason isEqualToString:@"You asked for {request}"]) return SGL(@"settings.dj.reason.asked", @"You asked for {request}");
    if ([reason isEqualToString:@"What you asked for"]) return SGL(@"settings.dj.reason.asked_any", @"What you asked for");
    if ([reason isEqualToString:@"You asked for something new"]) return SGL(@"settings.dj.reason.asked_new", @"You asked for something new");
    if ([reason isEqualToString:@"You asked for songs you know"]) return SGL(@"settings.dj.reason.asked_known", @"You asked for songs you know");
    if ([reason isEqualToString:@"You asked for what is popular"]) return SGL(@"settings.dj.reason.asked_popular", @"You asked for what is popular");
    if ([reason isEqualToString:@"Songs you played the most lately"]) return SGL(@"settings.dj.reason.most_played", @"Songs you played the most lately");
    if ([reason isEqualToString:@"From your daylist"]) return SGL(@"settings.dj.reason.daylist", @"From your daylist");
    if ([reason isEqualToString:@"Songs you know, from {playlist}"]) return SGL(@"settings.dj.reason.known_list", @"Songs you know, from {playlist}");
    if ([reason isEqualToString:@"Songs you know"]) return SGL(@"settings.dj.reason.known", @"Songs you know");
    if ([reason isEqualToString:@"New picks for you, from {playlist}"]) return SGL(@"settings.dj.reason.new_list", @"New picks for you, from {playlist}");
    if ([reason isEqualToString:@"New picks for you"]) return SGL(@"settings.dj.reason.new", @"New picks for you");
    if ([reason isEqualToString:@"Popular songs, from {playlist}"]) return SGL(@"settings.dj.reason.popular_list", @"Popular songs, from {playlist}");
    if ([reason isEqualToString:@"Popular songs"]) return SGL(@"settings.dj.reason.popular", @"Popular songs");
    if ([reason isEqualToString:@"More like {seed}"]) return SGL(@"settings.dj.reason.like", @"More like {seed}");
    if ([reason isEqualToString:@"More like a song you know"]) return SGL(@"settings.dj.reason.like_known", @"More like a song you know");
    if ([reason isEqualToString:@"Close to what you usually play"]) return SGL(@"settings.dj.reason.usual", @"Close to what you usually play");
    if ([reason isEqualToString:@"The {decade}s, made for you"]) return SGL(@"settings.dj.reason.decade", @"The {decade}s, made for you");
    if ([reason isEqualToString:@"{genre}, made for you"]) return SGL(@"settings.dj.reason.genre", @"{genre}, made for you");
    if ([reason isEqualToString:@"{mood}, made for you"]) return SGL(@"settings.dj.reason.mood", @"{mood}, made for you");
    return reason;
}

// Each goes before every line of kSet: none starts with a word that one of those starts with.
NSArray<NSString *> *SGDJLeadLines(SGDJLead lead) {
    return @[@[
        SGL(@"settings.dj.voice.greet_1", @"Hey, it's Retrine, your DJ. Good to have you here."),
        SGL(@"settings.dj.voice.greet_2", @"Hi, I'm Retrine, your DJ. Glad you're here."),
        SGL(@"settings.dj.voice.greet_3", @"Hey, I'm your DJ, Retrine. Sit back and enjoy."),
        SGL(@"settings.dj.voice.greet_4", @"Hello, this is Retrine, your DJ. Nice of you to stop by."),
        SGL(@"settings.dj.voice.greet_5", @"Retrine here, your DJ. Great to have you along."),
        SGL(@"settings.dj.voice.greet_6", @"Hello there, it's Retrine, your DJ. Music is on its way."),
    ], @[
        SGL(@"settings.dj.voice.change_1", @"Okay, switching it up."),
        SGL(@"settings.dj.voice.change_2", @"Alright, changing up the beat."),
        SGL(@"settings.dj.voice.change_3", @"No worries, here's something different."),
        SGL(@"settings.dj.voice.change_4", @"Not the mood? No problem."),
        SGL(@"settings.dj.voice.change_5", @"Okay, new direction."),
        SGL(@"settings.dj.voice.change_6", @"Fair enough, moving on."),
    ], @[
        SGL(@"settings.dj.voice.search_1", @"Let me see what I can find."),
        SGL(@"settings.dj.voice.search_2", @"Okay, let me look for that."),
        SGL(@"settings.dj.voice.search_3", @"Hang on, I'll find you something."),
        SGL(@"settings.dj.voice.search_4", @"Sure, give me a second."),
        SGL(@"settings.dj.voice.search_5", @"On it, just a moment."),
        SGL(@"settings.dj.voice.search_6", @"Alright, I'm looking for that."),
    ]][lead];
}

NSArray<NSString *> *SGDJNamedLines(void) {
    return @[
        SGL(@"settings.dj.retrine.hey_name_it_s_retrine_your_dj_good_to_have_you_here", @"Hey {name}, it's Retrine, your DJ. Good to have you here."),
        SGL(@"settings.dj.retrine.hi_name_i_m_retrine_your_dj_glad_you_re_here", @"Hi {name}, I'm Retrine, your DJ. Glad you're here."),
        SGL(@"settings.dj.retrine.hello_name_this_is_retrine_your_dj_nice_of_you_to_stop_by", @"Hello {name}, this is Retrine, your DJ. Nice of you to stop by."),
        SGL(@"settings.dj.retrine.retrine_here_your_dj_great_to_have_you_along_name", @"Retrine here, your DJ. Great to have you along, {name}."),
    ];
}

NSString *SGDJLeadLine(SGDJLead lead, BOOL named, NSArray<NSString *> *said, double (^random)(void)) {
    NSString *line = named && lead == SGDJLeadGreeting && random() < 0.5 ? lineAfter(nil, SGDJNamedLines(), said, random) : nil;
    return line ?: lineAfter(nil, SGDJLeadLines(lead), said, random);
}

NSString *SGDJNameOf(id stored) {
    if (![stored isKindOfClass:NSString.class]) return nil;
    NSArray<NSString *> *words = [stored componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *name = [[words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@" "];
    enum { kLongest = 40 };
    if (name.length > kLongest) name = [name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:kLongest].location];
    return name.length ? name : nil;
}

NSString *SGDJWritingAsked(NSString *text, NSString *language) {
    return [NSString stringWithFormat:@"You are a warm radio DJ who speaks to one listener. Say this introduction in your own fresh words, in %@, as natural spoken text. "
        @"Keep its meaning, and every name of a song, artist, genre or playlist exactly as written. Add no facts, no opinions about the music and no other names. "
        @"Never call it a mix. One or two short sentences, at most 30 words. Answer with the introduction only.\n\nThe introduction: %@", language, text];
}

NSString *SGDJWritten(NSString *answer, NSString *line, NSDictionary<NSString *, NSString *> *names, NSString *language) {
    NSString *plain = [answer stringByReplacingOccurrencesOfString:@"*" withString:@""];
    plain = [plain stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, plain.length)];
    NSMutableString *text = [[plain stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \"“”„«»"]] mutableCopy];
    if (!text.length || [text containsString:@"{"]) return nil;
    NSMutableArray<NSString *> *places = [NSMutableArray array];
    for (NSString *key in names) if (names[key].length && [line containsString:[NSString stringWithFormat:@"{%@}", key]]) [places addObject:key];
    // The longest first: a title can hold the artist's name.
    [places sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [@(names[b].length) compare:@(names[a].length)]; }];
    BOOL unspaced = [@[@"ja", @"zh", @"ko"] containsObject:SGDJBaseOf(language)];
    unichar mark = 0xE000;
    for (NSString *key in places) {
        NSString *pattern = [NSRegularExpression escapedPatternForString:names[key]];
        if (!unspaced) {
            pattern = [NSString stringWithFormat:@"(?<![\\p{L}\\p{N}])%@(?!%@)", pattern, [key isEqualToString:@"decade"] ? @"\\p{N}" : @"[\\p{L}\\p{N}]"];
            pattern = [NSString stringWithFormat:@"(?<![\\p{L}\\p{N}])['‘’]%@['’](?!\\p{L})|(?:«\\s|[\"“”„«»])?%@(?:\\s»|[\"“”«»])?", pattern, pattern];
        }
        NSRange found = [text rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
        if (found.location == NSNotFound) return nil;
        [text replaceCharactersInRange:found withString:[NSString stringWithCharacters:&mark length:1]];
        mark++;
    }
    NSString *left = [[NSRegularExpression regularExpressionWithPattern:@"\\{\\w+\\}" options:0 error:NULL] stringByReplacingMatchesInString:line options:0 range:NSMakeRange(0, line.length) withTemplate:@""];
    if (text.length > 60 + 2 * left.length || matches(text, @"\\bmix(es)?\\b|\\d|[\"“”„«»]|https?:")) return nil;
    if (![language hasPrefix:@"de"]) {
        NSRegularExpression *capital = [NSRegularExpression regularExpressionWithPattern:@"(?<![.!?…:—–-])(?<=\\s)\\p{Lu}\\p{L}+" options:0 error:NULL];
        for (NSTextCheckingResult *one in [capital matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
            NSString *before = [[text substringToIndex:one.range.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (matches(before, @"[.!?…:—–-]$")) continue;
            if (![left containsString:[text substringWithRange:one.range]]) return nil;
        }
    }
    mark = 0xE000;
    for (NSString *key in places) {
        [text replaceOccurrencesOfString:[NSString stringWithCharacters:&mark length:1] withString:[NSString stringWithFormat:@"{%@}", key] options:0 range:NSMakeRange(0, text.length)];
        mark++;
    }
    return text;
}

#pragma mark - How it is said

NSString *SGDJFilled(NSString *line, NSDictionary<NSString *, NSString *> *names) {
    // One pass: a title can hold what looks like the place of another name.
    NSMutableString *text = [NSMutableString string];
    NSUInteger from = 0;
    for (NSTextCheckingResult *place in [[NSRegularExpression regularExpressionWithPattern:@"\\{(\\w+)\\}" options:0 error:NULL] matchesInString:line options:0 range:NSMakeRange(0, line.length)]) {
        [text appendString:[line substringWithRange:NSMakeRange(from, place.range.location - from)]];
        [text appendString:names[[line substringWithRange:[place rangeAtIndex:1]]] ?: @""];
        from = NSMaxRange(place.range);
    }
    [text appendString:[line substringFromIndex:from]];
    return text;
}

NSString *SGDJBaseOf(NSString *language) { return [language componentsSeparatedByString:@"-"].firstObject; }

// The language of a name in a script of its own, nil for one in Latin letters, which every voice reads.
static NSString *scriptOf(NSString *name) {
    static NSCharacterSet *other;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *letters = [NSCharacterSet.letterCharacterSet mutableCopy];
        [letters removeCharactersInRange:NSMakeRange(0, 0x370)];          // Latin
        [letters removeCharactersInRange:NSMakeRange(0x1E00, 0x100)];     // Latin with two accents, as in Vietnamese
        [letters removeCharactersInRange:NSMakeRange(0xFF21, 0x3A)];      // full-width Latin
        other = letters;
    });
    return [name rangeOfCharacterFromSet:other].location == NSNotFound ? nil : [NLLanguageRecognizer dominantLanguageForString:name];
}

NSArray<NSArray<NSString *> *> *SGDJPieces(NSString *line, NSDictionary<NSString *, NSString *> *names, NSString *voice) {
    NSMutableArray<NSArray<NSString *> *> *pieces = [NSMutableArray array];
    NSMutableString *text = [NSMutableString string];
    void (^end)(void) = ^{
        // Punctuation alone, left between two names, is not said.
        if ([text rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location != NSNotFound) [pieces addObject:@[[text copy]]];
        [text setString:@""];
    };
    NSScanner *scanner = [NSScanner scannerWithString:line];
    scanner.charactersToBeSkipped = nil;
    while (!scanner.atEnd) {
        NSString *plain, *key;
        if ([scanner scanUpToString:@"{" intoString:&plain]) [text appendString:plain];
        if (![scanner scanString:@"{" intoString:NULL]) break;
        [scanner scanUpToString:@"}" intoString:&key];
        [scanner scanString:@"}" intoString:NULL];
        NSString *name = names[key] ?: @"", *language = scriptOf(name);
        if (!language || [SGDJBaseOf(language) isEqualToString:SGDJBaseOf(voice)]) { [text appendString:name]; continue; }
        end();
        [pieces addObject:@[name, language]];
    }
    end();
    return pieces;
}

NSString *SGDJSpokenTitle(NSString *title) {
    static NSRegularExpression *extra;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *words = @"(feat\\.?|ft\\.?|with|remaster(ed)?|live|version|edit|mix|remix|mono|stereo|deluxe|from|bonus|acoustic)";
        extra = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\s+([(\\[][^)\\]]*\\b%@\\b[^)\\]]*[)\\]]|-\\s[^-]*\\b%@\\b.*$)", words, words]
                                                          options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return !title ? nil : [extra stringByReplacingMatchesInString:title options:0 range:NSMakeRange(0, title.length) withTemplate:@""];
}

double SGDJSingingStart(id json) {
    NSDictionary *lyrics = [json isKindOfClass:NSDictionary.class] ? json[@"lyrics"] : nil;
    if (![lyrics isKindOfClass:NSDictionary.class] || ![lyrics[@"lines"] isKindOfClass:NSArray.class] || [lyrics[@"syncType"] isEqual:@"UNSYNCED"]) return -1;
    for (NSDictionary *line in lyrics[@"lines"]) {
        if (![line isKindOfClass:NSDictionary.class] || ![line[@"words"] isKindOfClass:NSString.class]) return -1;
        if ([line[@"words"] rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound)
            return [line[@"startTimeMs"] respondsToSelector:@selector(doubleValue)] ? [line[@"startTimeMs"] doubleValue] / 1000 : -1;
    }
    return -1;
}
