// Keep the original digits for Apple's filter (a real leading zero can be significant there).
// Only equality between the two services ignores padding.
static NSString *barcodeKey(id digits) {
    if (![digits isKindOfClass:NSString.class]) return nil;
    NSUInteger start = NSNotFound;
    for (NSUInteger i = 0; i < [digits length]; i++) {
        unichar c = [digits characterAtIndex:i];
        if (c < '0' || c > '9') return nil;
        if (start == NSNotFound && c != '0') start = i;
    }
    return start == NSNotFound ? nil : [digits substringFromIndex:start];
}

static NSString *albumUPC(id json) {
    id ids = dig(json, @"external_id");
    if ([ids isKindOfClass:NSArray.class]) for (id entry in ids) {
        if ([dig(entry, @"type") isEqual:@"upc"] && barcodeKey(dig(entry, @"id"))) return entry[@"id"];
    }
    return nil;
}

static NSString *firstTrackURI(id album) {
    id discs = dig(album, @"disc");
    if (![discs isKindOfClass:NSArray.class]) return nil;
    for (id disc in discs) {
        id tracks = dig(disc, @"track");
        if ([tracks isKindOfClass:NSArray.class] && [tracks count])
            return SGSpotifyTrackURIFromGID(dig([tracks firstObject], @"gid"));
    }
    return nil;
}

typedef void (^CoverAnswer)(id result, BOOL keep);

@interface SGMotionSelection : NSObject
@property(nonatomic, copy) NSString *video;
@property(nonatomic, copy) NSDictionary *detail;
@property(nonatomic) BOOL uniqueRelease;
@end
@implementation SGMotionSelection
@end

static NSArray *distinctAlbums(NSArray *records) {
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    for (NSDictionary *record in records) {
        NSString *identifier = record[@"id"];
        if (!byID[identifier] || !videoOf(dig(byID[identifier], @"attributes/editorialVideo"))) byID[identifier] = record;
    }
    return byID.allValues;
}

static NSString *factsKey(NSString *uri) { return [@"album-facts\n" stringByAppendingString:uri]; }

static id albumFact(NSString *uri, NSString *name) {
    return [uri isKindOfClass:NSString.class] ? dig(sg_kept[factsKey(uri)], name) : nil;
}

static NSString *studioYearKey(NSString *uri, NSString *album, NSString *artist) {
    return [NSString stringWithFormat:@"studio-year\n%@\n%@\n%@", uri, wordsKey(album), artist];
}

static NSString *kindKey(NSString *uri) { return [@"album-kind\n" stringByAppendingString:uri]; }

static SGReleaseKind albumKind(NSString *uri) {
    id value = uri ? sg_kept[kindKey(uri)] : nil;
    return [value isKindOfClass:NSNumber.class] ? [value integerValue] : SGReleaseUnknown;
}

static void answerStill(id record, NSString *uri, CoverAnswer answer) {
    SGReleaseKind kind = appleKind(record);
    if (isShortKind(kind)) keepValue(kindKey(uri), @(kind));
    NSString *album = coverKey(dig(record, @"attributes/name")), *artist = coverKey(dig(record, @"attributes/artistName"));
    NSNumber *original = originalStudioYear(@[record], album, artist, albumFact(uri, @"tracks"), albumFact(uri, @"year"));
    if (original) keepValue(studioYearKey(uri, album, artist), original);
    // A persisted @NO cannot carry a short-release restriction or Apple's original year.
    answer(@NO, !original && !isShortKind(albumKind(uri)));
}

// A complete, nonempty set of identifier matches can agree on the picture without proving the release.
static void selectIdentifierCover(NSArray *records, NSString *uri, BOOL allowUnique, CoverAnswer answer) {
    BOOL unique = allowUnique && records.count == 1;
    NSString *video = videoOf(dig(records.firstObject, @"attributes/editorialVideo"));
    for (id record in records) {
        if (![video isEqual:videoOf(dig(record, @"attributes/editorialVideo"))]) {
            if (unique) answerStill(record, uri, answer);
            else answer(@(SGMotionIdentifierAmbiguous), YES);
            return;
        }
    }
    SGMotionSelection *selection = [SGMotionSelection new];
    selection.video = video;
    selection.uniqueRelease = unique;
    if (unique) {
        NSDictionary *detail = dig(records.firstObject, @"attributes/editorialVideo/motionDetailTall");
        id url = dig(detail, @"video");
        if ([url isKindOfClass:NSString.class] && [url length] && detailBackground(dig(detail, @"previewFrame")))
            selection.detail = detail;
    }
    answer(selection, NO); // Only a verified, downloaded clip is kept for the release.
}

static NSNumber *yearIn(id json) {
    id year = dig(json, @"date/year");
    return [year isKindOfClass:NSNumber.class] && [year integerValue] > 0 ? year : nil;
}

static NSNumber *albumRating(NSString *uri) {
    return uri ? sg_kept[[@"album-rating\n" stringByAppendingString:uri]] : nil;
}

static void keepAlbumFacts(NSString *uri, id json) {
    NSMutableArray *artists = [NSMutableArray array];
    id list = dig(json, @"artist");
    if ([list isKindOfClass:NSArray.class]) for (id artist in list) {
        id name = dig(artist, @"name");
        if ([name isKindOfClass:NSString.class] && [name length]) [artists addObject:name];
    }
    NSUInteger tracks = 0;
    id discs = dig(json, @"disc");
    if ([discs isKindOfClass:NSArray.class]) for (id disc in discs) {
        id list = dig(disc, @"track");
        if ([list isKindOfClass:NSArray.class]) tracks += [list count];
    }
    keepValue(factsKey(uri), @{@"artists": artists, @"tracks": @(tracks), @"year": yearIn(json) ?: @0});
    NSString *type = coverKey(json[@"type"]);
    SGReleaseKind kind = SGReleaseUnknown;
    if ([type isEqual:@"single"] || (!json[@"type"] && tracks == 1)) kind = SGReleaseSingle;
    else if ([type isEqual:@"ep"]) kind = SGReleaseEP;
    else if ([type isEqual:@"album"]) kind = SGReleaseAlbum;
    if (kind && !isShortKind(albumKind(uri))) keepValue(kindKey(uri), @(kind));
    if (isBoolean(json[@"explicit"])) keepValue([@"album-rating\n" stringByAppendingString:uri], json[@"explicit"]);
}

// Apple's credit "A, B & C" names only artists Spotify credits the album to.
static BOOL creditedTo(id record, NSArray<NSString *> *artists) {
    id credit = dig(record, @"attributes/artistName");
    if (![credit isKindOfClass:NSString.class] || ![artists isKindOfClass:NSArray.class] || !artists.count) return NO;
    NSMutableSet *spotify = [NSMutableSet set];
    for (NSString *artist in artists) {
        NSString *key = artistNameKey(artist);
        if (key.length) [spotify addObject:key];
    }
    if (!spotify.count) return NO;
    NSString *whole = artistNameKey(credit);
    if (whole.length && [spotify containsObject:whole]) return YES;
    static NSRegularExpression *ampersand;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ampersand = [NSRegularExpression regularExpressionWithPattern:@"\\s*&\\s*" options:0 error:nil];
    });
    NSString *joined = [ampersand stringByReplacingMatchesInString:credit options:0 range:NSMakeRange(0, [credit length]) withTemplate:@","];
    NSUInteger count = 0;
    for (NSString *part in [joined componentsSeparatedByString:@","]) {
        NSString *key = artistNameKey(part);
        if (!key.length || ![spotify containsObject:key]) return NO;
        count++;
    }
    return count > 0;
}

// A recording can be on several editions that share the edition-stripped name: the 2016 Moana soundtrack's ISRCs are on
// its standard and deluxe editions (moving) and on its Japanese, Korean and Maori editions (still).
// Prefer Spotify's whole title, then its album artists. A borrowed studio cover isn't identifier proof.
static NSArray *closestEditions(NSArray *records, NSString *album, NSString *uri, BOOL allowStudio, BOOL *displayOnly) {
    NSArray *artists = albumFact(uri, @"artists");
    NSNumber *tracks = albumFact(uri, @"tracks");
    if (displayOnly) *displayOnly = NO;
    NSMutableArray *named = [NSMutableArray array], *credited = [NSMutableArray array];
    for (id record in records) if (sameRelease(record, coverKey(album))) [named addObject:record];
    if (named.count) records = named;
    for (id record in records) if (creditedTo(record, artists)) [credited addObject:record];
    if (credited.count) records = credited;
    NSArray *distinct = distinctAlbums(records);
    if (!named.count) {
        NSString *base = studioBase(coverKey(album));
        if (!base.length) return @[];
        if (distinct.count == 1) {
            id record = distinct.firstObject;
            NSString *name = coverKey(dig(record, @"attributes/name"));
            NSNumber *year = albumFact(uri, @"year"), *date = releaseDateYear(dig(record, @"attributes/releaseDate"));
            if (year.integerValue && date && ![year isEqual:date]) return @[];
            if ([studioBase(name) isEqual:base] && (!artists.count || credited.count) &&
                [recordingEdition(name) isEqual:recordingEdition(album)]) return distinct;
        }
        if (artists.count != 1 || !allowStudio) return @[];
        id sibling = studioCover(distinct, coverKey(album), coverKey(artists.firstObject), albumFact(uri, @"year"), nil, YES, albumRating(uri));
        if (displayOnly) *displayOnly = YES;
        return sibling ? @[sibling] : @[];
    }
    NSArray *eligible = tracks.integerValue > 0 ? editionsWithCount(distinct, tracks) : distinct;
    id winner = explicitCleanPair(eligible, albumRating(uri), displayOnly);
    return winner ? @[winner] : distinct;
}

static BOOL matchesLocalizedAlbumMetadata(NSArray *records, NSString *uri) {
    NSArray *artists = albumFact(uri, @"artists");
    NSNumber *tracks = albumFact(uri, @"tracks");
    NSNumber *year = albumFact(uri, @"year");
    if (![artists isKindOfClass:NSArray.class] || !artists.count ||
        ![tracks isKindOfClass:NSNumber.class] || tracks.integerValue <= 0 ||
        ![year isKindOfClass:NSNumber.class] || year.integerValue <= 0) return NO;
    for (id record in records) {
        if (!creditedTo(record, artists)) continue;
        if (positiveIntegerCount(dig(record, @"attributes/trackCount")) != tracks.integerValue) continue;
        NSNumber *appleYear = releaseDateYear(dig(record, @"attributes/releaseDate"));
        if (!appleYear || labs(appleYear.integerValue - year.integerValue) > kYearSlack) continue;
        return YES;
    }
    return NO;
}

static void askRecordingInStorefront(NSString *storefront, NSString *track, NSString *isrc, NSString *album,
                                     NSString *uri, NSUInteger generation, CoverAnswer answer) {
    SGReleaseKind kind = albumKind(uri);
    NSNumber *tracks = albumFact(uri, @"tracks");
    NSString *url = [NSString stringWithFormat:@"https://amp-api.music.apple.com/v1/catalog/%@/songs?filter%%5Bisrc%%5D=%@&include=albums&extend%%5Balbums%%5D=editorialVideo", storefront, escaped(isrc)];
    askCatalogJSON(url, YES, ^(NSDictionary *json, NSInteger status) {
        if (generation != sg_generation || !SGMotionAppleMusicOn()) { answer(nil, NO); return; }
        NSString *wanted = SGMotionNameKey(album);
        NSMutableArray *albums = [NSMutableArray array], *singles = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSMutableArray *> *nonSinglesByID = [NSMutableDictionary dictionary];
        NSArray *songs = json[@"data"];
        BOOL complete = status == 200 && [songs isKindOfClass:NSArray.class] && !json[@"next"];
        if (complete) for (id song in songs) {
            if (![dig(song, @"attributes/isrc") isEqual:isrc]) continue;
            id related = dig(song, @"relationships/albums/data");
            if (![related isKindOfClass:NSArray.class] || dig(song, @"relationships/albums/next")) { complete = NO; break; }
            for (id record in related) {
                NSString *name = dig(record, @"attributes/name");
                // The edition-stripped key would join "Rich Man - Single" to "Rich Man - The 6th Mini Album":
                // a single needs the whole name.
                SGReleaseKind candidate = appleKind(record);
                BOOL single = candidate == SGReleaseSingle && [coverKey(name) hasSuffix:@" - single"] &&
                              [releaseKey(name) isEqual:releaseKey(album)];
                BOOL isNonSingle = candidate == SGReleaseEP || candidate == SGReleaseAlbum;
                if (!single && !isNonSingle) continue;
                NSString *identifier = dig(record, @"id");
                if (![identifier isKindOfClass:NSString.class] || !identifier.length) { complete = NO; break; }
                if (isNonSingle && eligibleKind(kind, candidate, tracks)) {
                    NSMutableArray *bucket = nonSinglesByID[identifier];
                    if (!bucket) nonSinglesByID[identifier] = bucket = [NSMutableArray array];
                    [bucket addObject:record];
                }
                NSString *key = SGMotionNameKey(name);
                if (!single && (wanted.length && key.length ? ![key isEqual:wanted] : ![coverKey(name) isEqual:coverKey(album)])) continue;
                [(single ? singles : albums) addObject:record];
            }
            if (!complete) break;
        }
        if (!complete) { answer(nil, NO); return; }
        BOOL allowStudio = permitsStudioCover(kind, coverKey(album), [albums arrayByAddingObjectsFromArray:singles]);
        NSArray *eligible = eligibleRecords(albums, kind, tracks);
        BOOL matchedAlbums = eligible.count > 0;
        if (!matchedAlbums && eligibleKind(kind, SGReleaseSingle, tracks)) eligible = singles;
        if (!eligible.count && kind == SGReleaseUnknown && singles.count) {
            NSArray *distinct = distinctAlbums(singles);
            if (distinct.count == 1 && !videoOf(dig(distinct.firstObject, @"attributes/editorialVideo")))
                answerStill(distinct.firstObject, uri, answer);
            else answer(@(SGMotionIdentifierAmbiguous), YES);
            return;
        }
        SGLog(@"motion: %@ ISRC %@ (%@): %lu matching records (%@)", track, isrc, storefront, (unsigned long)albums.count,
              complete ? @"complete" : @"incomplete catalog reply");
        if (eligible.count) {
            BOOL pairDisplayOnly = NO;
            NSArray *chosen = closestEditions(eligible, album, uri, allowStudio, &pairDisplayOnly);
            if (!chosen.count) {
                NSArray *distinct = distinctAlbums(eligible);
                BOOL still = distinct.count == 1 && !videoOf(dig(distinct.firstObject, @"attributes/editorialVideo"));
                if (still) answerStill(distinct.firstObject, uri, answer);
                else answer(@(SGMotionIdentifierAmbiguous), YES);
                return;
            }
            BOOL usedAlternateTitle = NO;
            if (matchedAlbums) {
                NSMutableArray *resolved = [NSMutableArray arrayWithCapacity:chosen.count];
                for (id record in chosen) {
                    if (videoOf(dig(record, @"attributes/editorialVideo")).length) {
                        [resolved addObject:record];
                        continue;
                    }
                    id alternate = nil;
                    for (id sibling in nonSinglesByID[record[@"id"]]) {
                        if (videoOf(dig(sibling, @"attributes/editorialVideo")).length) { alternate = sibling; break; }
                    }
                    if (alternate) {
                        [resolved addObject:alternate];
                        usedAlternateTitle = YES;
                    } else {
                        [resolved addObject:record];
                    }
                }
                chosen = resolved;
                id exact = chosen.firstObject;
                NSArray *artists = albumFact(uri, @"artists");
                if (allowStudio && chosen.count == 1 && artists.count == 1 && !videoOf(dig(exact, @"attributes/editorialVideo")) &&
                    [coverKey(dig(exact, @"attributes/artistName")) isEqual:coverKey(artists.firstObject)]) {
                    NSNumber *year = albumFact(uri, @"year"), *date = releaseDateYear(dig(exact, @"attributes/releaseDate"));
                    year = originalStudioYear(@[exact], coverKey(album), coverKey(artists.firstObject), tracks, year) ?: year;
                    if (!year.integerValue || !date || [year isEqual:date]) {
                        id sibling = studioCover(distinctAlbums(eligible), coverKey(album), coverKey(artists.firstObject),
                                                 year.integerValue ? year : date, nil, YES, albumRating(uri));
                        if (sibling) { selectIdentifierCover(@[sibling], uri, NO, answer); return; }
                    }
                }
            }
            selectIdentifierCover(chosen, uri, !pairDisplayOnly && !usedAlternateTitle, answer);
            return;
        }
        if (nonSinglesByID.count == 1) {
            NSArray *uniqueRecords = nonSinglesByID.allValues.firstObject;
            BOOL hasVideo = NO;
            for (id record in uniqueRecords) {
                if (videoOf(dig(record, @"attributes/editorialVideo")).length) { hasVideo = YES; break; }
            }
            if (hasVideo && matchesLocalizedAlbumMetadata(uniqueRecords, uri)) {
                selectIdentifierCover(distinctAlbums(uniqueRecords), uri, NO, answer);
                return;
            }
        }
        if (![storefront isEqualToString:@"us"]) {
            askRecordingInStorefront(@"us", track, isrc, album, uri, generation, answer);
            return;
        }
        answer(nil, YES);
    });
}

static void recordingCover(NSString *storefront, NSString *track, NSString *album, NSString *uri, NSUInteger generation, CoverAnswer answer) {
    if (!SGSpotifyValidURI(track, @"track")) {
        SGLog(@"motion: ISRC not read for %@: no track URI", SGLogName(track, album));
        answer(@(SGMotionIdentifierMetadataUnavailable), NO);
        return;
    }
    SGSpotifyISRCAllowConstrained(track, 1, SGFlag(SGKeyMotionLowData, NO), ^(NSString *isrc, BOOL answered) {
        if (generation != sg_generation || !SGMotionAppleMusicOn()) { answer(nil, NO); return; }
        if (!isrc.length) {
            SGLog(@"motion: no ISRC for %@ (%@)", track, answered ? @"none found" : @"metadata unavailable");
            answer(answered ? nil : @(SGMotionIdentifierMetadataUnavailable), answered);
            return;
        }
        askRecordingInStorefront(storefront, track, isrc, album, uri, generation, answer);
    });
}

// The album's release year, for the title search that follows a still edition (inYear), from Spotify's metadata (the one the barcode was read from, else asked for); nil when it
// has none or cannot be read. Main queue.
static void albumYear(NSString *uri, void (^done)(NSNumber *year)) {
    NSUInteger generation = sg_generation;
    NSNumber *known = albumFact(uri, @"year");
    if (known) { done(known.integerValue ? known : nil); return; }
    NSString *path = SGSpotifyAlbumMetadataPath(uri);
    if (!path) { done(nil); return; }
    SGSpotifyMetadataRequestAllowConstrained(path, nil, SGFlag(SGKeyMotionLowData, NO), ^(NSData *data, NSInteger status, NSError *error) {
        id json = status == 200 && !error && data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSNumber *year = yearIn(json);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != sg_generation) { done(nil); return; }
            if ([json isKindOfClass:NSDictionary.class]) keepAlbumFacts(uri, json);
            done(year);
        });
    });
}

// The title search after a still edition takes a release by its year or not at all. An ordinary title search
// can use undated results but not a known different-year namesake. Two catalogs' dates for one release can
// fall either side of a new year, never ten years apart (the 2016 and 2026 "Moana (Original Motion Picture
// Soundtrack)").
static NSArray *inYear(NSArray *records, NSNumber *year, BOOL requireDate) {
    if (!year.integerValue || ![records isKindOfClass:NSArray.class]) return records;
    NSMutableArray *kept = [NSMutableArray array];
    for (id record in records) {
        id raw = dig(record, @"attributes/releaseDate");
        NSNumber *date = releaseDateYear(raw);
        if ((!raw && !requireDate) || (date && labs(date.integerValue - year.integerValue) <= kYearSlack)) [kept addObject:record];
    }
    return kept;
}

static NSString *identifierKey(NSString *uri) { return [@"album\nverified4\n" stringByAppendingString:uri]; }

static NSURL *cachedAddress(NSString *key) {
    id kept = sg_kept[key];
    if ([kept isKindOfClass:NSURL.class]) return kept;
    NSString *url = sg_albumAnswers[key][@"url"];
    return url.length ? [NSURL URLWithString:url] : nil;
}
static NSURL *verifiedClip(NSString *uri) {
    return SGSpotifyValidURI(uri, @"album") ? cachedAddress(identifierKey(uri)) : nil;
}
NSURL *SGMotionCachedAlbumAddress(NSString *uri, NSDictionary *edition, CGFloat pixels) {
    if (!edition && !SGMotionAppleMusicOn()) return nil;
    setUp();
    return edition ? cachedAddress(editionKey(edition[@"storefront"], edition[@"id"], pixels)) : verifiedClip(uri);
}

static void askUPCInStorefront(NSString *storefront, NSString *upc, NSString *firstTrack, NSString *uri, NSUInteger generation, CoverAnswer answer) {
    NSString *address = [NSString stringWithFormat:@"https://amp-api.music.apple.com/v1/catalog/%@/albums?filter%%5Bupc%%5D=%@&extend=editorialVideo", storefront, upc];
    askCatalogJSON(address, YES, ^(NSDictionary *reply, NSInteger status) {
        if (generation != sg_generation || !SGMotionAppleMusicOn()) { answer(nil, NO); return; }
        NSArray *records = reply[@"data"];
        if (status != 200 || ![records isKindOfClass:NSArray.class] || reply[@"next"]) { answer(nil, NO); return; }
        NSString *wanted = barcodeKey(upc);
        NSMutableArray *matches = [NSMutableArray array];
        for (id record in records) {
            if (![barcodeKey(dig(record, @"attributes/upc")) isEqual:wanted]) continue;
            NSString *candidate = dig(record, @"id");
            if (![candidate isKindOfClass:NSString.class] || !candidate.length) { answer(nil, NO); return; }
            [matches addObject:record];
        }
        if (matches.count) {
            NSArray *distinct = distinctAlbums(matches);
            id pair = explicitCleanPair(distinct, albumRating(uri), NULL);
            selectIdentifierCover(pair ? @[pair] : distinct, uri, distinct.count == 1, answer);
        }
        else if (![storefront isEqualToString:@"us"]) askUPCInStorefront(@"us", upc, firstTrack, uri, generation, answer);
        else answer(firstTrack, YES);
    });
}

static NSString *upcKey(NSString *storefront, NSString *uri) {
    return [NSString stringWithFormat:@"release-upc\n%@\n%@", storefront, uri];
}

static NSString *recordingKey(NSString *storefront, NSString *uri, NSString *recording, NSString *album) {
    return [NSString stringWithFormat:@"album\nrecording3\n%@\n%@\n%@\n%@", storefront, uri, recording, coverKey(album)];
}

static void identifierCover(NSString *uri, NSString *album, NSString *track, CGFloat pixels, void (^done)(NSURL *, SGMotionIdentifierOutcome)) {
    NSString *path = SGSpotifyAlbumMetadataPath(uri);
    if (!path || !SGMotionAppleMusicOn()) { done(nil, SGMotionIdentifierUnavailable); return; }
    setUp();
    NSUInteger generation = sg_generation;
    NSString *storefront = deviceStorefront();
    // The album lookup is shared even when the player and page will ask about different recordings.
    // A string means no UPC match; it carries the first track for a page without a playing track.
    void (^deliver)(id, BOOL) = ^(id result, BOOL miss) {
        if (generation != sg_generation || !SGMotionAppleMusicOn()) done(nil, SGMotionIdentifierUnavailable);
        else if ([result isKindOfClass:SGMotionSelection.class]) {
            SGMotionSelection *selection = result;
            masterFile(selection.video, pixels, ^(NSURL *file) {
                if (generation != sg_generation || !file) done(nil, SGMotionIdentifierUnavailable);
                else {
                    if (!track && selection.detail)
                        keepValue([@"identified-" stringByAppendingString:pageDetailKey(album, file, pixels)], selection.detail);
                    done(file, selection.uniqueRelease ? SGMotionIdentifierClip : SGMotionIdentifierAmbiguous);
                }
            });
        }
        else if ([result isKindOfClass:NSURL.class]) done(result, SGMotionIdentifierKnownTitle);
        else if (isStillAnswer(result)) done(nil, SGMotionIdentifierStill);
        else if ([result isEqual:@(SGMotionIdentifierMetadataUnavailable)]) done(nil, SGMotionIdentifierMetadataUnavailable);
        else if ([result isEqual:@(SGMotionIdentifierAmbiguous)]) done(nil, SGMotionIdentifierAmbiguous);
        else done(nil, miss ? SGMotionIdentifierMiss : SGMotionIdentifierUnavailable);
    };
    lookUp(upcKey(storefront, uri), ^(id result) {
        if (generation != sg_generation || ![result isKindOfClass:NSString.class]) { deliver(result, NO); return; }
        NSString *recording = track ?: result;
        NSString *key = recordingKey(storefront, uri, recording, album);
        lookUp(key, ^(id record) { deliver(record, sg_kept[key] == NSNull.null); }, ^(CoverAnswer resolve) {
            recordingCover(storefront, recording, album, uri, generation, resolve);
        });
    }, ^(CoverAnswer answer) {
        SGSpotifyMetadataRequestAllowConstrained(path, nil, SGFlag(SGKeyMotionLowData, NO), ^(NSData *data, NSInteger status, NSError *error) {
            id json = status == 200 && !error && data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSString *upc = albumUPC(json);
            NSString *firstTrack = firstTrackURI(json) ?: @"";
            SGLog(@"motion: Spotify album %@ UPC: %@", uri, upc ?: @"none found");
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != sg_generation || !SGMotionAppleMusicOn()) { answer(nil, NO); return; }
                if (![json isKindOfClass:NSDictionary.class]) { answer(@(SGMotionIdentifierMetadataUnavailable), NO); return; }
                keepAlbumFacts(uri, json);
                if (!upc) { answer(firstTrack, YES); return; }
                askUPCInStorefront(storefront, upc, firstTrack, uri, generation, answer);
            });
        });
    });
}

static void keepDownloadedRelease(NSString *uri, NSURL *remote) {
    NSString *key = identifierKey(uri);
    if (![sg_kept[key] isEqual:remote]) {
        keepValue(key, remote);
        keepAlbumAnswer(key, remote, nil);
        [NSNotificationCenter.defaultCenter postNotificationName:SGMotionLocalAvailabilityChanged object:uri];
    }
}
