// AutoEq's headphone corrections, read straight from its public repository: github.com/jaakkopasanen/AutoEq,
// MIT License, Copyright (c) 2018-2022 Jaakko Pasanen. Nothing of it ships in the mod; results/INDEX.md and
// the chosen headphone's GraphicEQ file are downloaded when asked for.
//
// INDEX.md, as of October 2026, is a heading and a note, then one line per result:
//     - [1MORE Quad Driver](./crinacle/711%20in-ear/1MORE%20Quad%20Driver) by crinacle on 711
// and the folder holds "<folder's last part> GraphicEQ.txt", one "GraphicEQ: 20 -0.2; 21 -0.2; ..." line.
// The file is named after the folder, not the name in brackets: the name can carry a target the folder
// does not.
#import "Core/SGLocalize.h"
#import "Core/SGLog.h"
#import "Core/SGDataRoot.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "AudioEffects.h"
#import "AudioEffectsApply.h"
#import "AudioEffectsPresets.h"

static NSString *const kResults = @"https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/";
static const NSTimeInterval kIndexLife = 30 * 24 * 3600;

@implementation SGAutoEqHeadphone
@end

NSArray<SGAutoEqHeadphone *> *SGAutoEqParseIndex(NSString *markdown) {
    NSMutableArray<SGAutoEqHeadphone *> *headphones = [NSMutableArray array];
    [markdown enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        if (![line hasPrefix:@"- ["]) return;
        // The last "](./" and the last ") by ": names hold brackets and folders parentheses.
        NSRange link = [line rangeOfString:@"](./" options:NSBackwardsSearch];
        NSRange by = [line rangeOfString:@") by " options:NSBackwardsSearch];
        if (link.location == NSNotFound || by.location == NSNotFound || by.location <= NSMaxRange(link)) return;
        SGAutoEqHeadphone *headphone = [SGAutoEqHeadphone new];
        headphone.name = [line substringWithRange:NSMakeRange(3, link.location - 3)];
        headphone.path = [line substringWithRange:NSMakeRange(NSMaxRange(link), by.location - NSMaxRange(link))];
        headphone.source = [line substringFromIndex:NSMaxRange(by)];
        if (headphone.name.length && headphone.path.length) [headphones addObject:headphone];
    }];
    return headphones;
}

// Decoded and encoded again: INDEX.md leaves some characters raw ("$", "&", parentheses) that a URL may not.
NSURL *SGAutoEqGraphicEqURL(NSString *path) {
    NSString *folder = path.stringByRemovingPercentEncoding ?: path;
    NSString *file = [NSString stringWithFormat:@"%@/%@ GraphicEQ.txt", folder, folder.lastPathComponent];
    NSString *encoded = [file stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    return encoded ? [NSURL URLWithString:[kResults stringByAppendingString:encoded]] : nil;
}

NSString *SGAutoEqNameOf(NSString *path) {
    NSString *folder = path.stringByRemovingPercentEncoding ?: path;
    return folder.lastPathComponent;
}

NSArray<SGAutoEqHeadphone *> *SGAutoEqSearch(NSArray<SGAutoEqHeadphone *> *all, NSString *query) {
    NSStringCompareOptions loose = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    NSArray<NSString *> *words = [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    words = [words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    if (!words.count) return all;
    NSMutableArray<SGAutoEqHeadphone *> *found = [NSMutableArray array];
    for (SGAutoEqHeadphone *headphone in all) {
        NSString *text = [NSString stringWithFormat:@"%@ %@", headphone.name, headphone.source];
        BOOL match = YES;
        for (NSString *word in words) match = match && [text rangeOfString:word options:loose].location != NSNotFound;
        if (match) [found addObject:headphone];
    }
    return found;
}

NSArray<SGAutoEqHeadphone *> *SGAutoEqFilterByForm(NSArray<SGAutoEqHeadphone *> *all, SGAutoEqForm form) {
    static NSString *const words[] = {nil, @"in-ear", @"over-ear", @"earbud"};
    if (form == SGAutoEqFormAll) return all;
    NSMutableArray<SGAutoEqHeadphone *> *found = [NSMutableArray array];
    for (SGAutoEqHeadphone *headphone in all) {
        NSString *folder = headphone.path.stringByRemovingPercentEncoding ?: headphone.path;
        if ([folder rangeOfString:words[form] options:NSCaseInsensitiveSearch].location != NSNotFound) [found addObject:headphone];
    }
    return found;
}

#pragma mark - downloads

static NSURL *cachedIndex(void) {
    NSURL *folder = [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"AutoEq" isDirectory:YES];
    if (!folder) return nil;
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    return [folder URLByAppendingPathComponent:@"INDEX.md"];
}

// The body of a 200 answer as text, or nil and why not. `done` on URLSession's queue, not the main one.
static void fetchText(NSURL *url, void (^done)(NSString *text, NSString *error)) {
    NSURLRequest *request = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSString *text = status == 200 && data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSString *why = text ? nil : error ? error.localizedDescription : [NSString stringWithFormat:SGL(@"settings.audioeffects.autoeq.error.github_status", @"GitHub answered %ld"), (long)status];
        if (why) SGLog(@"autoeq: %@ failed (HTTP %ld, %@)", [url.pathExtension isEqualToString:@"md"] ? @"list" : @"correction", (long)status, SGErrorCode(error));
        done(text, why);
    }] resume];
}

void SGAutoEqLoadIndex(BOOL refresh, void (^done)(NSArray<SGAutoEqHeadphone *> *, NSString *)) {
    NSURL *cache = cachedIndex();
    NSDate *saved = [NSFileManager.defaultManager attributesOfItemAtPath:cache.path error:nil].fileModificationDate;
    void (^fromCache)(NSString *) = ^(NSString *why) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *text = [NSString stringWithContentsOfURL:cache encoding:NSUTF8StringEncoding error:nil];
            NSArray<SGAutoEqHeadphone *> *headphones = text ? SGAutoEqParseIndex(text) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                // A failed refresh still says so over the saved list.
                done(headphones.count ? headphones : nil, why ?: (headphones.count ? nil : SGL(@"settings.audioeffects.autoeq.error.cache_read", @"The saved list could not be read")));
            });
        });
    };
    if (saved && !refresh && -saved.timeIntervalSinceNow < kIndexLife) {
        fromCache(nil);
        return;
    }
    // Its 8850 lines are read and saved off the main thread, which has only the answer.
    fetchText([NSURL URLWithString:[kResults stringByAppendingString:@"INDEX.md"]], ^(NSString *text, NSString *error) {
        // A page that answers but holds no headphones is not kept over a good copy.
        NSArray<SGAutoEqHeadphone *> *headphones = text ? SGAutoEqParseIndex(text) : nil;
        if (!headphones.count) {
            fromCache(error ?: SGL(@"settings.audioeffects.autoeq.error.empty_list", @"AutoEq's list has no headphones in it"));
            return;
        }
        [text writeToURL:cache atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done(headphones, nil); });
    });
}

#pragma mark - a correction per output

static NSString *sg_outputUID, *sg_outputName;
static NSUInteger sg_pickGeneration, sg_pickRevision;

static NSDictionary<NSString *, NSDictionary *> *outputs(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyDSPOutputs];
    if (![value isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *valid;
    for (NSString *uid in value) {
        NSDictionary *entry = value[uid];
        if (![entry isKindOfClass:NSDictionary.class]) {
            if (!valid) valid = [value mutableCopy];
            [valid removeObjectForKey:uid];
            continue;
        }
        NSMutableDictionary *filtered;
        for (NSString *field in @[@"name", @"path", @"nodes"]) {
            if (!entry[field] || [entry[field] isKindOfClass:NSString.class]) continue;
            if (!filtered) filtered = [entry mutableCopy];
            [filtered removeObjectForKey:field];
        }
        if (filtered) {
            if (!valid) valid = [value mutableCopy];
            valid[uid] = filtered;
        }
    }
    return valid ?: value;
}

static void setOutput(NSString *uid, NSDictionary *entry) {
    NSMutableDictionary *all = [outputs() mutableCopy];
    all[uid] = entry;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyDSPOutputs];
}

static NSString *followed(void) {
    return [NSUserDefaults.standardUserDefaults stringForKey:SGKeyDSPOutputFollowed] ?: @"";
}

static void setFollowed(NSString *uid) {
    [NSUserDefaults.standardUserDefaults setObject:uid ?: @"" forKey:SGKeyDSPOutputFollowed];
}

static void changed(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoEqOutputsChangedNotification object:nil];
}

// A headphone's correction is what the Graphic EQ plays, rather than nothing or the user's own curve.
BOOL SGAutoEqCorrectionInUse(void) {
    return SGDSPSwitch(SGKeyDSPGraphicEq) && SGDSPString(SGKeyDSPGraphicEqHeadphone).length;
}

static void takeOff(void) {
    if (!SGAutoEqCorrectionInUse()) return;
    SGDSPSetString(SGKeyDSPGraphicEqHeadphone, @"");
    SGDSPSetSwitch(SGKeyDSPGraphicEq, NO);
}

static NSDictionary *graphicEq(void) {
    return @{@"nodes": SGDSPString(SGKeyDSPGraphicEqNodes), @"headphone": SGDSPString(SGKeyDSPGraphicEqHeadphone),
             @"on": @(SGDSPSwitch(SGKeyDSPGraphicEq))};
}

static void setGraphicEq(NSDictionary *curve) {
    SGDSPSetString(SGKeyDSPGraphicEqNodes, curve[@"nodes"]);
    SGDSPSetString(SGKeyDSPGraphicEqHeadphone, curve[@"headphone"]);
    SGDSPSetSwitch(SGKeyDSPGraphicEq, [curve[@"on"] boolValue]);
}

static void keepOwn(NSDictionary *curve) {
    NSMutableDictionary *saved = [curve mutableCopy];
    saved[@"left"] = graphicEq();
    [NSUserDefaults.standardUserDefaults setObject:saved forKey:SGKeyDSPOutputOwn];
}

static NSDictionary *keptOwn(void) {
    NSMutableDictionary *saved = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyDSPOutputOwn] mutableCopy];
    NSDictionary *left = saved[@"left"];
    if (![left isKindOfClass:NSDictionary.class] || ![saved[@"nodes"] isKindOfClass:NSString.class] ||
        ![saved[@"headphone"] isKindOfClass:NSString.class] || ![saved[@"on"] isKindOfClass:NSNumber.class] ||
        ![SGDSPString(SGKeyDSPGraphicEqNodes) isEqual:left[@"nodes"]] ||
        ![SGDSPString(SGKeyDSPGraphicEqHeadphone) isEqual:left[@"headphone"]]) return nil;
    [saved removeObjectForKey:@"left"];
    return saved;
}

static NSDictionary *ownCurve(BOOL forOutput) {
    NSDictionary *kept = keptOwn();
    if (followed().length || !forOutput) {
        if (kept) return kept;
        if (SGAutoEqCorrectionInUse()) return @{@"nodes": SGDSPString(SGKeyDSPGraphicEqNodes), @"headphone": @"", @"on": @NO};
    }
    NSMutableDictionary *curve = [graphicEq() mutableCopy];
    curve[@"under"] = kept;
    return curve;
}

static NSMutableDictionary *rememberCurrentCorrection(void) {
    BOOL on = SGAutoEqCorrectionInUse();
    NSMutableDictionary *entry = [outputs()[sg_outputUID] mutableCopy] ?: [NSMutableDictionary dictionary];
    entry[@"name"] = sg_outputName ?: sg_outputUID;
    entry[@"path"] = on ? SGDSPString(SGKeyDSPGraphicEqHeadphone) : @"";
    entry[@"nodes"] = on ? SGDSPString(SGKeyDSPGraphicEqNodes) : @"";
    setOutput(sg_outputUID, entry);
    setFollowed(on || keptOwn() ? sg_outputUID : @"");
    return entry;
}

// The output playing now remembers what the Graphic EQ plays, when it is remembered.
static void rememberPick(void) {
    if (!sg_outputUID.length || !outputs()[sg_outputUID]) return;
    SGAutoEqRememberOutput(YES);
}

BOOL SGAutoEqApplyText(NSString *path, NSString *text) {
    NSString *line = SGDSPGraphicEqLine(text);
    if (!line || !path.length) return NO;
    ++sg_pickGeneration;
    NSDictionary *own = ownCurve(SGAutoEqOutputRemembered(sg_outputUID));
    SGDSPSetString(SGKeyDSPGraphicEqNodes, line);
    SGDSPSetString(SGKeyDSPGraphicEqHeadphone, path);
    SGDSPSetSwitch(SGKeyDSPGraphicEq, YES);
    keepOwn(own);
    // The correction is meant to be heard: the master switch, off until asked for, comes on with it.
    if (!SGDSPSwitch(SGKeyDSP)) SGDSPSetSwitch(SGKeyDSP, YES);
    rememberPick();
    return YES;
}

void SGAutoEqTakeOff(void) {
    ++sg_pickGeneration;
    NSDictionary *own = keptOwn();
    if (own && SGDSPString(SGKeyDSPGraphicEqHeadphone).length) setGraphicEq(own);
    BOOL keepPlain = SGAutoEqOutputRemembered(sg_outputUID) && [own[@"headphone"] length];
    takeOff();
    keepOwn(keepPlain ? own : nil);
    rememberPick();
}

#pragma mark - a preset per output

static NSDictionary *storedBaseline(NSString *key) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return [value isKindOfClass:NSDictionary.class] && [value[@"values"] isKindOfClass:NSDictionary.class]
           && [value[@"applied"] isKindOfClass:NSString.class] ? value : nil;
}

static id resolvedPreset(id selection) {
    if ([selection isKindOfClass:NSString.class])
        return SGDSPUserPresetValues(selection) ? selection : nil;
    if ([selection isKindOfClass:NSDictionary.class] && [selection count] == 1 && SGDSPFactoryPresetWithID(selection[@"factory"]))
        return selection;
    return nil;
}

BOOL SGAutoEqSamePreset(id left, id right) {
    return left == right || [left isEqual:right];
}

static NSDictionary *baselineValues(void) {
    NSMutableDictionary *before = [SGDSPCurrentValues() mutableCopy];
    if (followed().length && SGAutoEqCorrectionInUse()) {
        NSDictionary *own = keptOwn();
        before[SGKeyDSPGraphicEq] = own[@"on"];
        before[SGKeyDSPGraphicEqNodes] = own[@"nodes"];
        before[SGKeyDSPGraphicEqHeadphone] = own[@"headphone"];
    }
    return before;
}

static NSDictionary *rememberedCorrection(NSDictionary *entry) {
    return [entry[@"path"] length] && [entry[@"nodes"] length] ? entry : nil;
}

static BOOL playsCorrectionFrom(NSString *uid) {
    if (!uid || !SGAutoEqCorrectionInUse()) return NO;
    NSDictionary *entry = rememberedCorrection(outputs()[uid]);
    return [entry[@"path"] isEqual:SGDSPString(SGKeyDSPGraphicEqHeadphone)]
        && [entry[@"nodes"] isEqual:SGDSPString(SGKeyDSPGraphicEqNodes)];
}

static NSDictionary *presetValuesFor(id selection, NSDictionary *correction, NSDictionary *before, BOOL track) {
    NSDictionary *preset = [selection isKindOfClass:NSString.class] ? SGDSPUserPresetValues(selection)
        : [SGDSPFactoryPresetWithID(selection[@"factory"]) valuesKeepingGraphicEQFrom:before];
    NSMutableDictionary<NSString *, id> *values = [preset mutableCopy];
    if (correction) {
        values[SGKeyDSPGraphicEq] = @YES;
        values[SGKeyDSPGraphicEqNodes] = correction[@"nodes"];
        values[SGKeyDSPGraphicEqHeadphone] = correction[@"path"];
    } else if (track && [before[SGKeyDSPGraphicEq] boolValue] && [before[SGKeyDSPGraphicEqHeadphone] length] &&
               (![preset[SGKeyDSPGraphicEq] boolValue] || ![preset[SGKeyDSPGraphicEqNodes] length])) {
        for (NSString *key in @[SGKeyDSPGraphicEq, SGKeyDSPGraphicEqNodes, SGKeyDSPGraphicEqHeadphone])
            values[key] = before[key];
    }
    return values;
}

// The baseline is stored, with the digest of what is about to be applied, before anything is: a launch killed
// in between finds both. Moving between outputs with a preset keeps the first baseline. The baseline names the
// output the preset was applied for, so a relaunch on that output can tell it was never left, and is pending
// until the apply is done, so a launch can tell values the apply left half-way from the user's own edits.
static void applyPreset(NSString *key, NSDictionary *done, NSDictionary *values, NSDictionary *correction) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *pending = [done mutableCopy];
    pending[@"pending"] = @YES;
    [store setObject:pending forKey:key];
    SGDSPApplyValues(values);
    if ([key isEqual:SGKeyDSPOutputBaseline]) setFollowed(correction ? sg_outputUID : @"");
    [store setObject:done forKey:key];
}

static BOOL unchangedPreset(NSDictionary *saved, NSDictionary *current) {
    return [saved[@"pending"] boolValue] || [SGDSPValuesDigest(current) isEqualToString:saved[@"applied"]];
}

// The user's values come back when they are what the preset left (or an apply or an earlier restore was cut
// short); otherwise they changed something and keep it. Either way the baseline goes, after the restore is
// done. It is pending while the restore runs, so a launch that finds it half-done puts the values back again:
// applying them is the same each time.
static void leavePreset(NSString *key, NSDictionary *saved) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    BOOL output = [key isEqual:SGKeyDSPOutputBaseline];
    BOOL untouched = unchangedPreset(saved, SGDSPCurrentValues());
    if (untouched) {
        NSMutableDictionary *restoring = [saved mutableCopy];
        restoring[@"pending"] = @YES;
        [store setObject:restoring forKey:key];
        SGDSPApplyValues(saved[@"values"]);
        if (output) setFollowed(@"");
    } else if (output && !followed().length && playsCorrectionFrom(saved[@"output"])) {
        // Older releases applied the remembered correction without recording its owner.
        setFollowed(saved[@"output"]);
    }
    SGLog(@"autoeq: left a preset, %@", untouched ? @"the earlier values are back" : @"the values changed meanwhile, kept");
    [store removeObjectForKey:key];
}

#pragma mark - track and genre over the current output

static NSDictionary *sg_track;
static BOOL sg_followingPreset;

BOOL SGDSPFollowingPreset(void) {
    return sg_followingPreset;
}

NSDictionary *SGDSPPlayingTrack(void) {
    return sg_track;
}

BOOL SGDSPAutoSwitch(void) {
    NSNumber *enabled = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyDSPAutoSwitch];
    return !enabled || enabled.boolValue;
}

static id trackSelection(void) {
    if (!sg_track || !SGDSPAutoSwitch()) return nil;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSString *uri = sg_track[@"uri"];
    id selection = resolvedPreset([store dictionaryForKey:SGKeyDSPTrackPresets][uri][@"preset"]);
    if (selection) return selection;
    NSDictionary *rules = [store dictionaryForKey:SGKeyDSPGenrePresets];
    for (NSString *genre in sg_track[@"genres"]) {
        selection = resolvedPreset(rules[genre]);
        if (selection) return selection;
    }
    return nil;
}

static void followTrack(void) {
    NSDictionary *saved = storedBaseline(SGKeyDSPTrackBaseline);
    id preset = trackSelection();
    if (!preset) {
        if (saved) leavePreset(SGKeyDSPTrackBaseline, saved);
        return;
    }
    NSString *uri = sg_track[@"uri"];
    if ([saved[@"uri"] isEqual:uri] && [saved[@"preset"] isEqual:preset] && ![saved[@"pending"] boolValue]) return;
    NSDictionary *current = SGDSPCurrentValues();
    NSDictionary *before = saved && unchangedPreset(saved, current) ? saved[@"values"] : current;
    NSString *uid = sg_outputUID ?: saved[@"output"] ?: @"";
    NSDictionary *correction = rememberedCorrection(outputs()[uid]);
    NSDictionary *values = presetValuesFor(preset, correction, before, YES);
    NSDictionary *done = @{@"values": before, @"applied": SGDSPValuesDigest(values), @"output": uid,
                           @"uri": uri, @"preset": preset};
    applyPreset(SGKeyDSPTrackBaseline, done, values, correction);
}

void SGDSPReloadTrackPresets(void) {
    sg_followingPreset = YES;
    followTrack();
    sg_followingPreset = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:SGDSPTrackPresetsChangedNotification object:nil];
}

void SGDSPLeaveTrackPreset(void) {
    NSDictionary *saved = storedBaseline(SGKeyDSPTrackBaseline);
    if (!saved) return;
    sg_followingPreset = YES;
    leavePreset(SGKeyDSPTrackBaseline, saved);
    sg_followingPreset = NO;
}

// Releasing a kept song changes what the track preset covers, not its audible settings or digest.
void SGDSPRestoreUnderlyingReverb(NSNumber *amount) {
    NSMutableDictionary *baseline = [storedBaseline(SGKeyDSPTrackBaseline) mutableCopy];
    NSMutableDictionary *values = [baseline[@"values"] mutableCopy];
    values[SGKeyDSPReverb] = @(amount.floatValue > 0);
    if (amount.floatValue > 0) values[SGKeyDSPReverbAmount] = amount;
    baseline[@"values"] = values;
    [NSUserDefaults.standardUserDefaults setObject:baseline forKey:SGKeyDSPTrackBaseline];
}

void SGDSPSetAutoSwitch(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:SGKeyDSPAutoSwitch];
    SGDSPReloadTrackPresets();
}

static BOOL setAssignment(NSString *key, NSString *identifier, id entry) {
    if (!identifier) return NO;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *map = [[store dictionaryForKey:key] mutableCopy] ?: [NSMutableDictionary dictionary];
    map[identifier] = entry;
    if (!SGDSPValidPresetMap(map, [key isEqual:SGKeyDSPTrackPresets], nil)) return NO;
    [store setObject:map forKey:key];
    SGDSPReloadTrackPresets();
    return YES;
}

BOOL SGDSPSetTrackPreset(NSDictionary *track, id selection) {
    if (selection && !resolvedPreset(selection)) return NO;
    return setAssignment(SGKeyDSPTrackPresets, track[@"uri"], selection ?
        @{@"title": track[@"title"], @"artist": track[@"artist"], @"preset": selection} : nil);
}

BOOL SGDSPSetGenrePreset(NSString *genre, id selection) {
    if (selection && !resolvedPreset(selection)) return NO;
    return setAssignment(SGKeyDSPGenrePresets, SGDSPGenreTag(genre), selection);
}

static void addGenres(NSMutableOrderedSet *tags, NSDictionary *metadata) {
    if (![metadata isKindOfClass:NSDictionary.class]) return;
    for (NSString *key in @[@"genre", @"genres", @"album_genre", @"album_genres", @"artist_genre", @"artist_genres"]) {
        id raw = metadata[key];
        if ([raw isKindOfClass:NSString.class])
            raw = [raw componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",;"]];
        if (![raw isKindOfClass:NSArray.class]) continue;
        for (id item in raw) {
            NSString *tag = SGDSPGenreTag(item);
            if (tag) [tags addObject:tag];
        }
    }
}

void SGDSPTrackChanged(NSString *uri, NSString *title, NSString *artist, NSDictionary *metadata, NSDictionary *context) {
    NSDictionary *next = nil;
    BOOL episode = SGSpotifyValidURI(uri, @"episode");
    if (episode || SGSpotifyValidURI(uri, @"track")) {
        NSMutableOrderedSet *genres = [NSMutableOrderedSet orderedSet];
        if (episode) [genres addObject:@"podcast"];
        addGenres(genres, metadata);
        addGenres(genres, context);
        next = @{@"uri": uri, @"title": title.length ? title : uri, @"artist": artist ?: @"", @"genres": genres.array};
    }
    if ([sg_track isEqual:next]) return;
    sg_track = next;
    SGDSPReloadTrackPresets();
}

#pragma mark - route changes

// `launch`: the first output this process hears of, which may be the one the last launch was killed on.
static void arriveAtOutput(BOOL launch) {
    NSString *uid = sg_outputUID;
    NSDictionary *entry = outputs()[uid];
    if (entry && ![entry[@"name"] isEqual:sg_outputName]) {
        NSMutableDictionary *renamed = [entry mutableCopy];
        renamed[@"name"] = sg_outputName;
        setOutput(uid, renamed);
        entry = renamed;
    }
    id preset = resolvedPreset(entry[@"preset"]);
    NSDictionary *saved = storedBaseline(SGKeyDSPOutputBaseline);
    if (preset) {
        // Still on the output the preset was applied for: entered already, so the user's edits since stay, and
        // the baseline with its digest, which they will differ from when this output is left.
        if (launch && [saved[@"output"] isEqual:uid] && ![saved[@"pending"] boolValue]
            && (saved[@"preset"] ? SGAutoEqSamePreset(saved[@"preset"], preset) : [preset isKindOfClass:NSString.class])) {
            SGLog(@"autoeq: same output at launch, preset stays as it is");
            return;
        }
        NSDictionary *before = saved[@"values"] ?: baselineValues();
        NSDictionary *correction = rememberedCorrection(entry);
        NSDictionary *values = presetValuesFor(preset, correction, before, NO);
        NSDictionary *done = @{@"values": before, @"applied": SGDSPValuesDigest(values), @"output": uid, @"preset": preset};
        applyPreset(SGKeyDSPOutputBaseline, done, values, correction);
        SGLog(@"autoeq: remembered output connected, preset applied");
        return;
    }
    if (saved) leavePreset(SGKeyDSPOutputBaseline, saved);
    else if (launch && [followed() isEqual:uid] && rememberedCorrection(entry)) {
        return;
    }
    if (rememberedCorrection(entry)) {
        NSDictionary *own = ownCurve(YES);
        NSString *path = entry[@"path"];
        SGDSPSetString(SGKeyDSPGraphicEqNodes, entry[@"nodes"]);
        SGDSPSetString(SGKeyDSPGraphicEqHeadphone, path);
        SGDSPSetSwitch(SGKeyDSPGraphicEq, YES);
        keepOwn(own);
        setFollowed(uid);
        SGLog(@"autoeq: remembered output connected, correction on%@", SGDSPSwitch(SGKeyDSP) ? @"" : @" (Audio effects are off)");
    } else if (followed().length) {
        // The correction came on for another output; this one has none.
        NSDictionary *own = keptOwn();
        if (own || playsCorrectionFrom(followed())) {
            if (own) setGraphicEq(own);
            else takeOff();
            keepOwn(own[@"under"]);
        }
        setFollowed(@"");
    }
}

// Uncover the old output first. Never let a route snapshot the track's values as its own.
static void followOutput(BOOL launch) {
    NSDictionary *track = storedBaseline(SGKeyDSPTrackBaseline);
    if (!(launch && [track[@"output"] isEqual:sg_outputUID] && ![track[@"pending"] boolValue] && SGDSPAutoSwitch() &&
          SGAutoEqSamePreset(storedBaseline(SGKeyDSPOutputBaseline)[@"preset"], SGAutoEqOutputPreset(sg_outputUID)))) {
        sg_followingPreset = YES;
        if (track) leavePreset(SGKeyDSPTrackBaseline, track);
        arriveAtOutput(launch);
        if (sg_track) followTrack();
        sg_followingPreset = NO;
    }
    changed();
}

void SGAutoEqOutputChanged(NSString *uid, NSString *name) {
    if (!uid.length || [uid isEqualToString:sg_outputUID]) return;
    BOOL launch = !sg_outputUID;
    sg_outputUID = [uid copy];
    sg_outputName = name.length ? [name copy] : sg_outputUID;
    SGDSPUseOutputBalance(sg_outputUID);
    BOOL unchanged = sg_pickRevision == SGDSPGraphicEqRevision();
    NSUInteger pick = sg_pickGeneration;
    followOutput(launch);
    if (unchanged && pick == sg_pickGeneration) sg_pickRevision = SGDSPGraphicEqRevision();
}

void SGAutoEqDetachUserPreset(NSString *name) {
    NSMutableDictionary<NSString *, NSDictionary *> *all = [outputs() mutableCopy];
    BOOL playing = NO, any = NO;
    for (NSString *uid in all.allKeys) {
        if (![all[uid][@"preset"] isEqual:name]) continue;
        NSMutableDictionary *entry = [all[uid] mutableCopy];
        [entry removeObjectForKey:@"preset"];
        all[uid] = entry;
        any = YES;
        playing = playing || [uid isEqualToString:sg_outputUID];
    }
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    BOOL detached = NO;
    for (NSString *key in @[SGKeyDSPTrackPresets, SGKeyDSPGenrePresets]) {
        NSMutableDictionary *map = [[store dictionaryForKey:key] mutableCopy];
        NSUInteger count = map.count;
        for (NSString *identifier in map.allKeys) {
            id selection = [key isEqual:SGKeyDSPTrackPresets] ? map[identifier][@"preset"] : map[identifier];
            if ([selection isEqual:name]) [map removeObjectForKey:identifier];
        }
        if (map.count == count) continue;
        [store setObject:map forKey:key];
        detached = YES;
    }
    if (any) [store setObject:all forKey:SGKeyDSPOutputs];
    if (playing) {
        ++sg_pickGeneration;
        followOutput(NO);
    }
    else if (any) changed();
    if (detached) SGDSPReloadTrackPresets();
}

void SGAutoEqSetOutputPreset(id selection) {
    selection = resolvedPreset(selection);
    if (!sg_outputUID.length || SGAutoEqSamePreset(selection, SGAutoEqOutputPreset(sg_outputUID))) return;
    NSMutableDictionary *entry = [outputs()[sg_outputUID] mutableCopy] ?: rememberCurrentCorrection();
    entry[@"preset"] = selection;
    setOutput(sg_outputUID, entry);
    ++sg_pickGeneration;
    followOutput(NO);
}

id SGAutoEqOutputPreset(NSString *uid) {
    return uid.length ? resolvedPreset(outputs()[uid][@"preset"]) : nil;
}

NSString *SGAutoEqOutputUID(void) {
    return sg_outputUID;
}

NSString *SGAutoEqOutputName(void) {
    return sg_outputName;
}

void SGAutoEqRememberOutput(BOOL remember) {
    if (!sg_outputUID.length) return;
    if (!remember) {
        SGAutoEqForgetOutput(sg_outputUID);
        return;
    }
    rememberCurrentCorrection();
    changed();
}

BOOL SGAutoEqOutputRemembered(NSString *uid) {
    return uid.length && outputs()[uid] != nil;
}

// What plays stays: forgetting an output does not take its correction off now.
void SGAutoEqForgetOutput(NSString *uid) {
    if (!uid.length) return;
    NSMutableDictionary *all = [outputs() mutableCopy];
    [all removeObjectForKey:uid];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyDSPOutputs];
    if ([followed() isEqualToString:uid]) setFollowed(@"");
    changed();
}

NSArray<NSDictionary<NSString *, id> *> *SGAutoEqRememberedOutputs(void) {
    NSMutableArray *list = [NSMutableArray array];
    [outputs() enumerateKeysAndObjectsUsingBlock:^(NSString *uid, NSDictionary *entry, BOOL *stop) {
        NSMutableDictionary *item = [@{@"uid": uid, @"name": entry[@"name"] ?: uid, @"path": entry[@"path"] ?: @""} mutableCopy];
        item[@"preset"] = resolvedPreset(entry[@"preset"]);
        [list addObject:item];
    }];
    [list sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(localizedCaseInsensitiveCompare:)]]];
    return list;
}

static BOOL applyPick(NSString *path, NSString *text, NSString *uid) {
    if (!uid || [uid isEqual:sg_outputUID]) return SGAutoEqApplyText(path, text);
    NSMutableDictionary *picked = [outputs()[uid] mutableCopy];
    if (!picked && !SGAutoEqOutputRemembered(sg_outputUID)) return SGAutoEqApplyText(path, text);
    NSString *line = SGDSPGraphicEqLine(text);
    if (!line || !path.length) return NO;
    if (picked) {
        picked[@"path"] = path;
        picked[@"nodes"] = line;
        setOutput(uid, picked);
    } else {
        // A plain pick belongs under the destination's correction or preset, not over it.
        NSString *key = storedBaseline(SGKeyDSPOutputBaseline) ? SGKeyDSPOutputBaseline : SGKeyDSPTrackBaseline;
        NSMutableDictionary *baseline = [storedBaseline(key) mutableCopy];
        if (baseline) {
            NSMutableDictionary *values = [baseline[@"values"] mutableCopy];
            values[SGKeyDSPGraphicEq] = @YES;
            values[SGKeyDSPGraphicEqNodes] = line;
            values[SGKeyDSPGraphicEqHeadphone] = path;
            baseline[@"values"] = values;
            [NSUserDefaults.standardUserDefaults setObject:baseline forKey:key];
        } else {
            NSDictionary *own = ownCurve(YES);
            keepOwn(@{@"nodes": line, @"headphone": path, @"on": @YES, @"under": own[@"under"] ?: own});
            setFollowed(sg_outputUID);
        }
    }
    if (!SGDSPSwitch(SGKeyDSP)) SGDSPSetSwitch(SGKeyDSP, YES);
    changed();
    return YES;
}

void SGAutoEqApply(SGAutoEqHeadphone *headphone, void (^done)(NSString *)) {
    NSURL *url = SGAutoEqGraphicEqURL(headphone.path);
    if (!url) {
        done(SGL(@"settings.audioeffects.autoeq.error.invalid_url", @"Its address could not be made"));
        return;
    }
    NSString *outputUID = [sg_outputUID copy];
    BOOL remembered = SGAutoEqOutputRemembered(outputUID);
    NSUInteger generation = ++sg_pickGeneration;
    sg_pickRevision = SGDSPGraphicEqRevision();
    fetchText(url, ^(NSString *text, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != sg_pickGeneration || sg_pickRevision != SGDSPGraphicEqRevision() ||
                (remembered && !SGAutoEqOutputRemembered(outputUID))) {
                done(nil);
                return;
            }
            if (error) done(error);
            else done(applyPick(headphone.path, text, outputUID) ? nil : SGL(@"settings.audioeffects.autoeq.error.invalid_format", @"The file is not a GraphicEQ line"));
        });
    });
}
