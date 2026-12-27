#pragma mark - artist logos

static void artistRecords(NSString *artist, void (^done)(NSArray *records)) {
    lookUpWithStatus([@"artist-records\n" stringByAppendingString:artistNameKey(artist)],
        ^(NSArray *records, BOOL definitive) { done(records); }, ^(void (^answer)(id, BOOL)) {
        NSString *url = [NSString stringWithFormat:@"%@?term=%@&types=artists&limit=10&extend=editorialArtwork,editorialVideo"
            "&include=albums&fields%%5Balbums%%5D=name", searchURLForStorefront(@"us"), escaped(artist)];
        askCatalog(url, @"results/artists/data", YES, ^(NSArray *found, BOOL answered) { answer(found, answered); });
    });
}

static NSString *artworkAddress(id logo, CGFloat pixels) {
    id url = dig(logo, @"url"), width = dig(logo, @"width"), height = dig(logo, @"height");
    if (![url isKindOfClass:NSString.class] || ![width isKindOfClass:NSNumber.class] || ![height isKindOfClass:NSNumber.class]) return nil;
    if ([width doubleValue] <= 0 || [height doubleValue] <= 0) return nil;
    long w = MAX(1, lround(pixels)), h = MAX(1, lround(pixels * [height doubleValue] / [width doubleValue]));
    return [[url stringByReplacingOccurrencesOfString:@"{w}" withString:@(w).stringValue]
                        stringByReplacingOccurrencesOfString:@"{h}" withString:@(h).stringValue];
}

// The URL is a template ending in {w}x{h}bb.jpg; the same image comes as a PNG with its transparency.
static NSURL *logoURL(id logo, CGFloat pixels) {
    NSString *filled = artworkAddress(logo, pixels);
    if (!filled) return nil;
    if ([filled hasSuffix:@".jpg"]) filled = [[filled substringToIndex:filled.length - 4] stringByAppendingString:@".png"];
    return [NSURL URLWithString:filled];
}

void SGMotionArtistLogo(NSString *artist, CGFloat pixels, void (^done)(UIImage *logo)) {
    SGMotionArtistLogoLookup(artist, pixels, nil, ^(UIImage *logo, BOOL definitive) { done(logo); });
}

void SGMotionArtistLogoLookup(NSString *artist, CGFloat pixels, void (^uncached)(void), void (^done)(UIImage *logo, BOOL definitive)) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGMotionArtistLogoLookup(artist, pixels, uncached, done); });
        return;
    }
    NSString *artistKey = SGMotionNameKey(artist);
    if (!artistKey.length) {
        done(nil, YES);
        return;
    }
    NSString *key = [NSString stringWithFormat:@"logo\n%ld\n%@", lround(pixels), artistKey];
    NSUInteger generation = sg_generation;
    void (^ask)(void (^)(id, BOOL)) = ^(void (^answer)(id, BOOL)) {
        artistRecords(artist, ^(NSArray *found) {
            if (!found) {
                answer(nil, NO);
                return;
            }
            NSURL *url = nil;
            for (id result in found) {
                id attributes = dig(result, @"attributes");
                id name = dig(attributes, @"name");
                if (![name isKindOfClass:NSString.class]) { answer(nil, NO); return; }
                if (![SGMotionNameKey(name) isEqualToString:artistKey]) continue;
                id artwork = dig(attributes, @"editorialArtwork/musicContentColorLogoTrimmed");
                url = logoURL(artwork, pixels);
                if (artwork && !url) { answer(nil, NO); return; }
                break;
            }
            SGLog(@"motion: %@ has %@", artist, url ? @"a logo" : @"no logo");
            if (!url) {
                if (generation == sg_generation) SGCatalogSave(key, nil);
                answer(nil, YES);
                return;
            }
            __block NSData *encoded;
            fetch(requestFor(url), ^id(NSData *data) {
                encoded = data;
                return [UIImage imageWithData:data];
            }, ^(UIImage *logo, NSInteger status) {
                if (logo && generation == sg_generation) SGCatalogSave(key, encoded);
                answer(logo, logo != nil && status == 200);
            });
        });
    };
    void (^lookup)(void) = ^{
        if (!sg_kept[key] && uncached) uncached();
        lookUpWithStatus(key, done, ask);
    };
    if (sg_kept[key] || sg_waiting[key]) { lookup(); return; }
    // Coalesce disk reads separately so each waiting header learns about a miss.
    lookUpWithStatus([@"disk\n" stringByAppendingString:key], ^(id saved, BOOL kept) {
        if (generation != sg_generation) { done(nil, NO); return; }
        if (saved) done(saved == NSNull.null ? nil : saved, YES);
        else lookup();
    }, ^(void (^answer)(id, BOOL)) {
        SGCatalogRead(key, 30 * 24 * 3600, ^id(id saved) {
            return [saved isKindOfClass:NSData.class] ? [UIImage imageWithData:saved] : nil;
        }, ^(UIImage *logo, BOOL found) {
            if (found && generation == sg_generation) keepValue(key, logo);
            answer(found ? logo ?: (id)NSNull.null : nil, NO);
        });
    });
}

static const NSUInteger kArtistLookupLimit = 3, kArtistAlbumPages = 3;

static NSString *artistVideo(id record) {
    for (NSString *path in @[@"attributes/editorialVideo/motionArtistSquare1x1/video", @"attributes/editorialVideo/motionSquareVideo1x1/video"]) {
        id video = dig(record, path);
        if ([video isKindOfClass:NSString.class] && [video length]) return video;
    }
    return nil;
}

// Search relationships may only contain the first 25 releases. Follow the
// relationship endpoint's actual cursor, never infer completeness from count.
static void artistAlbumPage(NSString *identifier, NSURL *url, NSUInteger page,
                            NSMutableArray *albums, void (^done)(NSArray *, BOOL)) {
    SGLog(@"catalog artist id=%@: albums request page=%lu/%lu", identifier, (unsigned long)page, (unsigned long)kArtistAlbumPages);
    askCatalogJSON(url.absoluteString, YES, ^(NSDictionary *json, NSInteger status) {
        SGLog(@"catalog artist id=%@: albums page=%lu HTTP=%ld%@", identifier, (unsigned long)page, (long)status,
            status ? @"" : @" (network/unavailable)");
        if (status == 404 && page == 1) {
            SGLog(@"catalog artist id=%@: albums complete pages=1 releases=0 (HTTP 404)", identifier);
            done(@[], YES);
            return;
        }
        id data = json[@"data"], next = json[@"next"];
        if (status != 200 || ![data isKindOfClass:NSArray.class]) { done(nil, NO); return; }
        for (id record in data) {
            id title = dig(record, @"attributes/name");
            if ([title isKindOfClass:NSString.class] && [title length]) [albums addObject:@{@"attributes":@{@"name":title}}];
        }
        if (![data count] || !next || next == NSNull.null || [next isEqual:@""]) {
            SGLog(@"catalog artist id=%@: albums complete pages=%lu releases=%lu", identifier, (unsigned long)page, (unsigned long)albums.count);
            done(albums, YES);
            return;
        }
        if (page == kArtistAlbumPages) {
            SGLog(@"catalog artist id=%@: refuse: album page budget exhausted", identifier);
            done(nil, NO);
            return;
        }
        NSURL *following = [next isKindOfClass:NSString.class] ? [NSURL URLWithString:next relativeToURL:url].absoluteURL : nil;
        if (![following.scheme isEqual:@"https"] || ![following.host isEqual:url.host] ||
            following.port || ![following.path isEqual:url.path] || following.user || following.password) {
            SGLog(@"catalog artist id=%@: refuse: invalid album cursor", identifier);
            done(nil, NO);
            return;
        }
        artistAlbumPage(identifier, following, page + 1, albums, done);
    });
}

// One view request for all exact namesakes in the bounded search. A missing
// artist is not an empty chart: without it we cannot exclude a tie.
static void artistTopSongs(NSArray *records, void (^done)(NSDictionary *songsByID)) {
    NSMutableArray *identifiers = [NSMutableArray array];
    for (NSDictionary *record in records) [identifiers addObject:escaped(record[@"id"])];
    NSString *ids = [[identifiers sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","];
    lookUp([@"artist-top-songs\n" stringByAppendingString:ids], done, ^(void (^answer)(id, BOOL)) {
        NSString *url = [NSString stringWithFormat:@"https://amp-api.music.apple.com/v1/catalog/us/artists?ids=%@"
            "&views=top-songs&fields%%5Bartists%%5D=name&fields%%5Bsongs%%5D=name&limit%%5Btop-songs%%5D=50", ids];
        askCatalog(url, @"data", YES, ^(NSArray *found, BOOL answered) {
            NSMutableDictionary *songs = [NSMutableDictionary dictionary];
            for (id item in found) {
                id identifier = dig(item, @"id"), data = dig(item, @"views/top-songs/data");
                if (![identifier isKindOfClass:NSString.class] || ![data isKindOfClass:NSArray.class]) continue;
                for (id song in data) {
                    id title = dig(song, @"attributes/name");
                    if (![title isKindOfClass:NSString.class] || ![title length]) { answer(nil, NO); return; }
                }
                songs[identifier] = data;
            }
            for (id record in records) if (!songs[record[@"id"]]) { answer(nil, NO); return; }
            answer(songs, answered);
        });
    });
}

static NSString *artistMatchKey(NSString *pageID, NSString *artist) {
    return [NSString stringWithFormat:@"matched-artist\n%@\n%@", pageID, artist];
}

BOOL SGMotionArtistHasMatch(NSString *pageID, NSString *artist) {
    return pageID.length && artist.length && sg_kept[artistMatchKey(pageID, artist)] != nil;
}

static void resolveArtist(NSString *pageID, NSString *artist, NSArray<NSString *> *titles, BOOL tracks,
                          NSUInteger generation, void (^matched)(NSDictionary *, SGMotionArtistArtworkOutcome)) {
    NSString *key = artistMatchKey(pageID, artist);
    NSDictionary *cached = pageID.length ? sg_kept[key] : nil;
    if (cached) { matched(cached, SGMotionArtistArtworkFinished); return; }
    if (titles.count < 2) { matched(nil, SGMotionArtistArtworkNeedsEvidence); return; }
    artistRecords(artist, ^(NSArray *records) {
        if (generation != sg_generation) { matched(nil, SGMotionArtistArtworkMetadataFailed); return; }
        NSString *identity = [@"artist " stringByAppendingString:artist];
        catalogDiagnostic(identity, @"records", [NSString stringWithFormat:@"artist search records=%lu extend=editorialArtwork,editorialVideo", (unsigned long)records.count]);
        if (!records) {
            catalogDiagnostic(identity, @"selection", @"no Apple artist chosen: catalog unavailable/error");
            matched(nil, SGMotionArtistArtworkMetadataFailed); return;
        }
        NSMutableArray *candidates = [NSMutableArray array], *unresolved = [NSMutableArray array];
        for (id record in records) {
            if (![artistNameKey(dig(record, @"attributes/name")) isEqual:artistNameKey(artist)]) continue;
            id identifier = dig(record, @"id");
            if (![identifier isKindOfClass:NSString.class] || ![identifier length]) {
                matched(nil, SGMotionArtistArtworkMetadataFailed);
                return;
            }
            if (tracks) { [candidates addObject:record]; continue; }
            // More pages cannot undo two matches, but they can turn a miss into a tie.
            id albums = dig(record, @"relationships/albums/data");
            BOOL usable = [albums isKindOfClass:NSArray.class];
            if (usable) for (id album in albums) {
                id title = dig(album, @"attributes/name");
                if (![title isKindOfClass:NSString.class] || ![title length]) { usable = NO; break; }
            }
            if (usable && (!dig(record, @"relationships/albums/next") || SGMotionArtistMatch(@[record], artist, titles)))
                [candidates addObject:record];
            else [unresolved addObject:record];
        }
        if (unresolved.count > kArtistLookupLimit) {
            catalogDiagnostic(identity, @"candidate-budget", @"refuse: unresolved namesake budget exceeded");
            matched(nil, SGMotionArtistArtworkMetadataFailed);
            return;
        }
        catalogDiagnostic(identity, @"request-budget", [NSString stringWithFormat:@"request budget search=1 top-songs<=1 albums<=%lu (%lu per namesake) resource<=1; cached results reused",
            (unsigned long)(kArtistLookupLimit * kArtistAlbumPages), (unsigned long)kArtistAlbumPages]);
        dispatch_group_t group = dispatch_group_create();
        __block BOOL failed = NO;
        __block NSDictionary *songsByID;
        if (tracks && candidates.count) {
            dispatch_group_enter(group);
            artistTopSongs(candidates, ^(NSDictionary *songs) {
                songsByID = songs;
                failed = !songs;
                dispatch_group_leave(group);
            });
        }
        for (id record in unresolved) {
            id name = dig(record, @"attributes/name"), identifier = dig(record, @"id");
            catalogDiagnostic(identity, [NSString stringWithFormat:@"search-fields-%@", identifier],
                [NSString stringWithFormat:@"search candidate id=%@ name=%@ editorialArtwork=%d editorialVideo=%d motionArtistSquare1x1=%d",
                    identifier, name, dig(record, @"attributes/editorialArtwork") != nil,
                    dig(record, @"attributes/editorialVideo") != nil,
                    dig(record, @"attributes/editorialVideo/motionArtistSquare1x1/video") != nil]);
            dispatch_group_enter(group);
            lookUp([@"artist-albums\n" stringByAppendingString:identifier], ^(NSArray *albums) {
                if (!albums) failed = YES;
                else {
                    NSMutableDictionary *candidate = [record mutableCopy];
                    candidate[@"relationships"] = @{@"albums": @{@"data": albums}};
                    [candidates addObject:candidate];
                }
                dispatch_group_leave(group);
            }, ^(void (^answer)(id, BOOL)) {
                NSString *url = [NSString stringWithFormat:@"https://amp-api.music.apple.com/v1/catalog/us/artists/%@/albums?limit=100", escaped(identifier)];
                artistAlbumPage(identifier, [NSURL URLWithString:url], 1, [NSMutableArray array],
                    ^(NSArray *albums, BOOL answered) { answer(albums, answered); });
            });
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            if (generation != sg_generation) { matched(nil, SGMotionArtistArtworkMetadataFailed); return; }
            NSDictionary *match = failed ? nil : artistMatch(candidates, artist, titles, songsByID);
            SGLog(@"catalog %@: %@", identity, match ?
                [NSString stringWithFormat:@"chosen Apple artist id=%@", dig(match, @"id")] :
                [NSString stringWithFormat:@"no Apple artist chosen: %@", failed ? @"lookup failed/incomplete" : @"wait: no unique namesake with two matches"]);
            if (!match) {
                matched(nil, failed ? SGMotionArtistArtworkMetadataFailed : SGMotionArtistArtworkNeedsEvidence);
                return;
            }
            matched(match, SGMotionArtistArtworkFinished);
        });
    });
}

void SGMotionArtistArtwork(NSString *pageID, NSString *artist, NSArray<NSString *> *titles, BOOL tracks, CGFloat pixels,
                          BOOL photo, BOOL motion, void (^done)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome)) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGMotionArtistArtwork(pageID, artist, titles, tracks, pixels, photo, motion, done); });
        return;
    }
    if ((!photo && !motion) || !artist.length) {
        done(nil, nil, SGMotionArtistArtworkFinished); return;
    }
    NSUInteger generation = sg_generation;
    resolveArtist(pageID, artist, titles, tracks, generation, ^(NSDictionary *match, SGMotionArtistArtworkOutcome result) {
            if (!match) { done(nil, nil, result); return; }
            NSString *identity = [@"artist " stringByAppendingString:artist];
            NSString *address = photo ? artworkAddress(dig(match, @"attributes/artwork"), pixels) : nil;
            NSURL *imageURL = address ? [NSURL URLWithString:address] : nil;
            __block UIImage *image = nil;
            __block NSURL *file = nil;
            __block NSURL *master = nil;
            __block NSDictionary *resource = nil;
            __block BOOL photoPending = imageURL != nil, motionPending = motion;
            __block SGMotionArtistArtworkOutcome outcome = SGMotionArtistArtworkFinished;
            void (^publish)(void) = ^{
                if (photoPending || motionPending) {
                    if ((image || file) && generation == sg_generation) done(image, file, SGMotionArtistArtworkPartial);
                    return;
                }
                catalogDiagnostic(identity, @"fields", [NSString stringWithFormat:@"artwork=%d editorialArtwork=%d editorialVideo=%d motionArtistSquare1x1=%d squareVideo=%d",
                    dig(match, @"attributes/artwork") != nil, dig(match, @"attributes/editorialArtwork") != nil,
                    dig(resource, @"attributes/editorialVideo") != nil,
                    dig(resource, @"attributes/editorialVideo/motionArtistSquare1x1/video") != nil,
                    dig(resource, @"attributes/editorialVideo/motionSquareVideo1x1/video") != nil]);
                catalogDiagnostic(identity, @"assets", [NSString stringWithFormat:@"assets photo=%@ motion=%@ LowDataDownloads=%@",
                    !photo ? @"off" : image ? @"ready" : imageURL ? @"failed" : @"absent",
                    !motion ? @"off" : file ? @"ready (download/cache)" : master ? @"failed (playlist/download)" : @"absent",
                    SGFlag(SGKeyMotionLowData, NO) ? @"allowed" : @"blocked on constrained networks"]);
                done(image, file, outcome);
            };
            if (imageURL) {
                lookUp([@"artist-photo\n" stringByAppendingString:imageURL.absoluteString], ^(UIImage *value) {
                    image = value;
                    photoPending = NO;
                    publish();
                }, ^(void (^answer)(id, BOOL)) {
                    fetch(requestFor(imageURL), ^id(NSData *data) { return [UIImage imageWithData:data]; },
                          ^(UIImage *value, NSInteger status) { answer(value, status == 200 && value != nil); });
                });
            }
            if (!motion) { if (!imageURL) publish(); return; }
            void (^assetsForResource)(NSDictionary *) = ^(NSDictionary *value) {
                resource = value;
                if (generation != sg_generation || !resource) {
                    outcome = SGMotionArtistArtworkMetadataFailed;
                    motionPending = NO;
                    publish();
                    return;
                }
                NSString *video = artistVideo(resource);
                master = video ? [NSURL URLWithString:video] : nil;
                if (!master) { motionPending = NO; publish(); return; }
                NSString *key = [NSString stringWithFormat:@"artist-motion\n%@\n%.0f", master.absoluteString, pixels];
                lookUp(key, ^(NSURL *remote) {
                    if (generation != sg_generation) { motionPending = NO; publish(); return; }
                    SGMotionFile(remote, ^(NSURL *local) {
                        // Retain only a proven match, never its release lists or a local movie lease.
                        if (local && pageID.length && generation == sg_generation)
                            keepValue(artistMatchKey(pageID, artist), @{@"id": match[@"id"], @"attributes": match[@"attributes"]});
                        file = local;
                        motionPending = NO;
                        publish();
                    });
                }, ^(void (^answer)(id, BOOL)) { wholeFileOf(master, pixels, answer); });
            };
            if (generation != sg_generation) { assetsForResource(nil); return; }
            if (artistVideo(match)) { assetsForResource(match); return; }
            NSString *identifier = dig(match, @"id");
            lookUp([@"artist-resource\n" stringByAppendingString:identifier], assetsForResource, ^(void (^answer)(id, BOOL)) {
                SGLog(@"catalog artist %@: resource request id=%@ extend=editorialVideo", artist, identifier);
                NSString *url = [NSString stringWithFormat:@"https://amp-api.music.apple.com/v1/catalog/us/artists/%@?extend=editorialVideo", escaped(identifier)];
                askCatalog(url, @"data", YES, ^(NSArray *found, BOOL answered) {
                    NSDictionary *resource = nil;
                    for (id item in found) if ([dig(item, @"id") isEqual:identifier]) { resource = item; break; }
                    SGLog(@"catalog artist %@: resource id=%@ answered=%d editorialVideo=%d motionArtistSquare1x1=%d",
                        artist, identifier, answered, dig(resource, @"attributes/editorialVideo") != nil,
                        dig(resource, @"attributes/editorialVideo/motionArtistSquare1x1/video") != nil);
                    answer(resource, answered && resource != nil);
                });
            });
    });
}
