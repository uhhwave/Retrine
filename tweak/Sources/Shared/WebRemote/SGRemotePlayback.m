#import "SGRemotePlayback.h"
#import "SGRemoteHTTP.h"
#import "Shared/Player/PlayerRestrictions.h"

static NSString *string(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

NSDictionary *SGRemoteTrack(SPTPlayerTrack *track, NSString *uri, NSString *uid, NSURL *artwork) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    return @{@"title":string(track.trackTitle), @"artist":string(track.artistName), @"uri":string(uri),
             @"uid":string(uid), @"artwork":SGRemoteArtwork(artwork),
             @"album":string([metadata isKindOfClass:NSDictionary.class] ? metadata[@"album_title"] : nil)};
}

static NSString *timingName(SGKaraokeTiming timing) {
    return timing == SGKaraokeTimingWords ? @"words" : timing == SGKaraokeTimingLine ? @"line" : @"none";
}

static NSDictionary *lyricLine(SGKaraokeLine *line, BOOL backing) {
    NSMutableArray *words = [NSMutableArray array];
    for (SGKaraokeWord *word in line.words) {
        [words addObject:@{@"text":string(word.text), @"start":@(word.start), @"end":@(word.end), @"joined":@(word.joined)}];
    }
    return @{@"start":@(line.start), @"end":@(line.end), @"text":SGKaraokeLineText(line) ?: @"",
             @"align":line.align == SGKaraokeAlignTrailing ? @"trailing" : @"leading",
             @"timing":timingName(line.timing), @"words":words,
             @"backing":!backing && line.backing ? lyricLine(line.backing, YES) : NSNull.null,
             @"pronunciation":line.pronunciation ? (SGKaraokeLineText(line.pronunciation) ?: @"") : @"",
             @"translation":SGLyricsShownTranslation(line) ?: @""};
}

NSDictionary *SGRemoteLyrics(NSArray<SGKaraokeLine *> *lines, NSInteger delay) {
    NSMutableArray *rows = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [rows addObject:lyricLine(line, NO)];
    return @{@"timing":timingName(SGKaraokeLinesTiming(lines)), @"delayMs":@(delay), @"lines":rows};
}

static NSDictionary *restrictions(SPTPlayerState *state) {
    return @{@"next":@(SGPlayerRestricted(state, @"disallowSkippingToNextTrack")),
             @"previous":@(SGPlayerRestricted(state, @"disallowSkippingToPreviousTrack")),
             @"seek":@(SGPlayerRestricted(state, @"disallowSeeking")),
             @"pause":@(SGPlayerRestricted(state, @"disallowPausing")),
             @"play":@(SGPlayerRestricted(state, @"disallowResuming")),
             @"playQueue":@(SGPlayerRestricted(state, @"disallowSetQueue") || SGPlayerRestricted(state, @"disallowSkippingToNextTrack"))};
}

NSDictionary *SGRemotePlayback(SPTPlayerState *state, NSDictionary *track, NSString *trackID, NSInteger position,
                               float volume, NSArray *queue, NSDictionary *lyrics) {
    SPTPlayerOptions *options = state.options;
    NSMutableDictionary *current = [track mutableCopy];
    current[@"trackID"] = string(trackID);
    return @{@"track":current, @"queue":queue, @"lyrics":lyrics, @"volume":@(volume),
             @"durationMs":@(isfinite(state.duration) ? MAX(0, state.duration) * 1000 : 0),
             @"positionMs":@(MAX(0, position)), @"reportedAtMs":@(NSDate.date.timeIntervalSince1970 * 1000),
             @"playbackSpeed":@(isfinite(state.playbackSpeed) ? state.playbackSpeed : 0),
             @"isPlaying":@(state.isPlaying), @"isPaused":@(state.isPaused), @"isLoading":@(state.isLoading),
             @"shuffle":@(options.shufflingContext), @"restrictions":restrictions(state),
             @"repeat":options.repeatingTrack ? @"track" : options.repeatingContext ? @"context" : @"off"};
}

static BOOL number(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()
        && isfinite([value doubleValue]);
}

BOOL SGRemotePerform(NSDictionary *command, id<SPTPlayer> player, SPTPlayerState *state,
                     NSArray<SPTPlayerTrack *> *queue, BOOL (^volume)(NSNumber *level, BOOL up)) {
    NSString *action = string(command[@"action"]);
    if ([action isEqual:@"volume"]) {
        NSNumber *level = command[@"level"];
        NSString *step = command[@"step"];
        if (number(level) && !step) return volume(@(MIN(1, MAX(0, level.doubleValue))), NO);
        if (!level && ([step isEqual:@"up"] || [step isEqual:@"down"])) return volume(nil, [step isEqual:@"up"]);
        return NO;
    }
    if (!player || !state) return NO;
    if ([action isEqual:@"toggle"]) action = state.isPaused || !state.isPlaying ? @"play" : @"pause";
    if ([restrictions(state)[action] boolValue]) return NO;
    if ([action isEqual:@"play"] && [player respondsToSelector:@selector(resume:)]) [player resume:nil];
    else if ([action isEqual:@"pause"] && [player respondsToSelector:@selector(pause:)]) [player pause:nil];
    else if ([action isEqual:@"next"] && [player respondsToSelector:@selector(skipToNextTrack)]) [player skipToNextTrack];
    else if ([action isEqual:@"previous"] && [player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)])
        [player skipToPreviousTrackWithOptions:nil];
    else if ([action isEqual:@"seek"] && [player respondsToSelector:@selector(seekTo:)]) {
        NSNumber *position = command[@"positionMs"];
        if (!number(position) || !isfinite(state.duration) || state.duration <= 0) return NO;
        [player seekTo:MIN(state.duration, MAX(0, position.doubleValue / 1000))];
    } else if ([action isEqual:@"playQueue"] && [player respondsToSelector:@selector(skipToNextTrackWithOptions:track:)]) {
        NSNumber *index = command[@"index"];
        if (!number(index) || index.doubleValue != index.unsignedIntegerValue || index.unsignedIntegerValue >= queue.count) return NO;
        SPTPlayerTrack *track = queue[index.unsignedIntegerValue];
        NSString *uri = [track.URI isKindOfClass:NSURL.class] ? [track.URI absoluteString] : string(track.URI);
        NSString *uid = [track respondsToSelector:@selector(UID)] ? string(track.UID) : @"";
        if (!uri.length || ![command[@"uri"] isEqual:uri] || ![string(command[@"uid"]) isEqual:uid]) return NO;
        [player skipToNextTrackWithOptions:nil track:track];
    } else return NO;
    return YES;
}
