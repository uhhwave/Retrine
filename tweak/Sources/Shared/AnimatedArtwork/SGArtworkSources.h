#import <Foundation/Foundation.h>

#define SGKeyMotionSources @"spotifyglass.motion.sources"
#define SGKeyArtistPhotoSources @"spotifyglass.motion.artistSources"
#define SGRKeyArtistMotion @"spotifyglass.redesign.artist.motion"
#define SGRKeyArtistApplePhoto @"spotifyglass.redesign.artist.applePhoto"

static NSString *const SGArtworkSpotify = @"spotify";
static NSString *const SGArtworkApple = @"applemusic";
static NSString *const SGArtworkCanvas = @"canvas";

static inline NSArray<NSString *> *SGArtworkOrder(NSArray *keys, NSString *spotify) {
    NSMutableArray *order = [NSMutableArray array];
    for (id key in keys)
        if (([key isEqual:spotify] || [key isEqual:SGArtworkApple]) && ![order containsObject:key]) [order addObject:key];
    return order;
}

// Before the split, the photo switch could opt in even with Apple clips off.
static inline NSDictionary *SGArtistLegacyChoices(NSArray *clips, BOOL applePhoto) {
    NSArray *order = applePhoto ? @[SGArtworkApple, SGArtworkSpotify] : @[SGArtworkSpotify];
    if (clips && ![clips containsObject:SGArtworkApple])
        return @{SGKeyArtistPhotoSources:order, SGRKeyArtistMotion:@NO};
    return @{SGKeyArtistPhotoSources:order};
}

static inline NSArray<NSString *> *SGMigrateArtistSources(NSUserDefaults *store, NSArray *clips) {
    NSDictionary *legacy = SGArtistLegacyChoices(clips, [store boolForKey:SGRKeyArtistApplePhoto]);
    if (legacy[SGRKeyArtistMotion]) [store setBool:NO forKey:SGRKeyArtistMotion];
    [store setObject:legacy[SGKeyArtistPhotoSources] forKey:SGKeyArtistPhotoSources];
    return legacy[SGKeyArtistPhotoSources];
}

static inline NSArray<NSString *> *SGArtistSourceOrder(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray *order = [store arrayForKey:SGKeyArtistPhotoSources];
    if (order) return SGArtworkOrder(order, SGArtworkSpotify);
    NSArray *clips = [store arrayForKey:SGKeyMotionSources];
    if (clips) return SGMigrateArtistSources(store, clips);
    return SGArtistLegacyChoices(nil, [store boolForKey:SGRKeyArtistApplePhoto])[SGKeyArtistPhotoSources];
}
