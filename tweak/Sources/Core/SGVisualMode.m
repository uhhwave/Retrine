#import "SGVisualMode.h"
#import "SGUIMode.h"

// Match the layout hooks' launch snapshot. A pending restart must never give
// newly mounted cells a different palette from the bars already on screen.
static SGVisualMode sg_modeAtLaunch;

__attribute__((constructor)) static void sg_captureVisualMode(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyVisualMode];
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return;
    NSInteger index = [value integerValue];
    if (index > SGModeNormal && index < SGModeCount && [value doubleValue] == index && SGRedesignedUI())
        sg_modeAtLaunch = (SGVisualMode)index;
}

SGVisualMode SGCurrentVisualMode(void) { return sg_modeAtLaunch; }

// Pair by stable mode ID, never by the current order of the shader library.
// Three existing styles keep their original controls and saved strength keys.
const SGCinemaStyle *SGModeCinema(SGVisualMode mode) {
    static const SGCinemaStyle styles[SGModeCount] = {
        [SGModeAfterHours] = {@"After Hours", @"After Hours", @"CinemaCards/midnight.jpg", 0x0C2D31, 0x9A3044, 0x71F9E3, SGModeBubbles},
        [SGModeLastRide] = {@"Fallen Angels", @"Last Ride", @"CinemaCards/ride.jpg", 0x052623, 0x17684A, 0xADFFD1, SGModeSundown},
        [SGModeNightWatch] = {@"Heat", @"Night Watch", @"CinemaCards/watch.jpg", 0x101F32, 0x214880, 0xA8D9FF, SGModePeriapsis},
        [SGModeTwistContest] = {@"Pulp Fiction", @"Twist Contest", @"CinemaCards/case.jpg", 0x390E22, 0x873042, 0xFFE49A, SGModeTokyoStereo},
        [SGModeTheSignal] = {@"The Batman", @"The Signal", @"CinemaCards/knight.jpg", 0x1E1615, 0x872C0D, 0xFFB060, SGModeDigitalRain},
        [SGModeBlueSession] = {@"Cowboy Bebop", @"Blue Session", @"CinemaCards/blue.jpg", 0x20152F, 0x48448D, 0xFFCB83, SGModeAurora},
        [SGModeBlackout] = {@"Neon Genesis Evangelion", @"After the Blackout", @"CinemaCards/tide.jpg", 0x130F29, 0x453767, 0xFF9B65, SGModeNightCity},
        [SGModeOctoberFlight] = {@"Snoopy", @"Snoopy - October Flight", @"CinemaCards/flying.jpg", 0x132545, 0x285181, 0xFFCD70, SGModeAurora},
        [SGModeSixthStation] = {@"Spirited Away", @"Sixth Station", @"CinemaCards/crossing.jpg", 0x142D37, 0x276279, 0xFFEDBC, SGModeNightCity},
        [SGModeJellyfishJam] = {@"SpongeBob SquarePants", @"Jellyfish Jam", @"CinemaCards/jellyjam.jpg", 0x04294D, 0x085880, 0x72FFE4, SGModeBubbles},
        [SGModeWingsOfLight] = {@"The End of Evangelion", @"Wings of Light", @"CinemaCards/wings.jpg", 0x1B143B, 0x503775, 0xE5C6FF, SGModePeriapsis},
        [SGModeWildfire] = {@"Portrait of a Lady on Fire", @"Wildfire", @"CinemaCards/ember.jpg", 0x2A1513, 0x814626, 0xFFD08F, SGModeAurora},
        [SGModeLastFloor] = {@"The Shining", @"Last Floor", @"CinemaCards/floor.jpg", 0x36100B, 0x8C2C14, 0xFFBC6E, SGModeLunaXP},
        [SGModeCaravan] = {@"Whiplash", @"Caravan", @"CinemaCards/rim.jpg", 0x211510, 0x59402C, 0xFFCC75, SGModeDigitalRain},
        [SGModeTimeSignal] = {@"Back to the Future", @"Time Signal", @"CinemaCards/circuit.jpg", 0x191818, 0x672713, 0x70FF99, SGModePixelCity},
        [SGModeArrakis] = {@"Dune Part Two", @"Arrakis", @"CinemaCards/whisper.jpg", 0x301C17, 0x855027, 0xFFD58C, SGModeSundown},
        [SGModeTotem] = {@"Inception", @"Totem", @"CinemaCards/pin.jpg", 0x1A2527, 0x33474E, 0xEDC3A1, SGModePeriapsis},
        [SGModeNightCity] = {@"Blade Runner 2049", @"Joi · The Bridge", @"Modes/NightCityBridge.png", 0, 0, 0, SGModeNightCity},
        [SGModePeriapsis] = {@"Interstellar", @"Periapsis", @"CinemaCards/orbit.jpg", 0, 0, 0, SGModePeriapsis},
        [SGModeDigitalRain] = {@"The Matrix", @"Bullet Time", @"CinemaCards/glass.jpg", 0x010906, 0x09291D, 0x62FF91, SGModeDigitalRain},
    };
    if ((NSUInteger)mode >= SGModeCount || !styles[mode].poster) return NULL;
    return &styles[mode];
}

static CGRect photoFrame(SGVisualMode mode, CGFloat width, CGFloat height, CGFloat aspect) {
    CGFloat center = mode == SGModeSundown ? .43 : .5; // Keep the motel sign in frame.
    CGFloat span = MIN(width, MAX(1, round(height * aspect)));
    CGFloat left = MAX(0, MIN(width - span, round(width * center - span / 2)));
    return CGRectMake(left, 0, span, height);
}

NSInteger SGModePhotoStrength(SGVisualMode mode) {
    NSString *key = SGModePhotoKey(mode);
    if (!key) return 100;
    id value = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyModeStrengths][key];
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return 100;
    NSInteger percent = [value integerValue];
    return percent >= 0 && percent <= 100 && [value doubleValue] == percent ? percent : 100;
}

// Home uses a different shot from the player. Keep the subject at the same
// center in the picker, drawer and sheet. Height and top are fractions of
// the wallpaper height. Gain lifts dark midtones before the contrast cap.
typedef struct {
    CGFloat center, height, top, gain;
} SGCinemaFraming;

static SGCinemaFraming cinemaFraming(SGVisualMode mode) {
    static const SGCinemaFraming shots[SGModeCount] = {
        [SGModeNightCity] = {0.694, 0.942, 0.000, 0.120},
        [SGModePeriapsis] = {0.577, 0.950, 0.000, 0.400},
        [SGModeDigitalRain] = {0.501, 0.980, 0.000, 0.020},
        [SGModeArrakis] = {0.495, 0.960, 0.000, 0.400},
        [SGModeTimeSignal] = {0.509, 0.790, 0.040, 0.460},
        [SGModeTotem] = {0.490, 0.890, 0.000, 0.100},
        [SGModeAfterHours] = {0.413, 0.910, 0.000, 0.800},
        [SGModeLastRide] = {0.380, 0.770, 0.050, 0.710},
        [SGModeNightWatch] = {0.510, 0.920, 0.010, 0.280},
        [SGModeTwistContest] = {0.457, 0.841, 0.036, 0.120},
        [SGModeTheSignal] = {0.553, 0.805, 0.040, 0.310},
        [SGModeWildfire] = {0.650, 0.870, 0.025, 0.700},
        [SGModeLastFloor] = {0.493, 0.951, 0.000, 0.100},
        [SGModeCaravan] = {0.502, 0.839, 0.017, 0.480},
        [SGModeSixthStation] = {0.496, 0.720, 0.056, 0.350},
        [SGModeWingsOfLight] = {0.493, 0.840, 0.010, 0.250},
        [SGModeBlueSession] = {0.577, 0.800, 0.102, 0.780},
        [SGModeBlackout] = {0.484, 0.800, 0.025, 0.580},
        [SGModeJellyfishJam] = {0.500, 0.851, 0.020, 0.120},
        [SGModeOctoberFlight] = {0.728, 0.940, 0.000, 0.150},
    };
    return shots[mode];
}

// Allow an off-center subject close to the edge of a widescreen frame.
// Keep extra image on both sides for wider layouts where it exists.
static CGRect stillFrame(SGCinemaFraming shot, CGFloat aspect, CGSize source, CGFloat maxHeight, CGSize *canvas) {
    CGFloat height = round(source.height / shot.height);
    if (maxHeight > 0) height = MIN(maxHeight, height);
    CGFloat span = height * shot.height * source.width / source.height;
    CGFloat focus = span * shot.center;
    CGFloat room = MAX(height * .6, 2 * MIN(focus, span - focus));
    CGFloat width = MAX(1, floor(MIN(MIN(room, span), height * aspect)));
    *canvas = CGSizeMake(width, height);
    CGFloat origin = MAX(width - span, MIN(0, width * .5 - focus));
    return CGRectMake(origin, shot.top * height, span, height * shot.height);
}

// The TV frame is only 720 lines tall. Restore fine ink before scaling
// it to a phone, with a bounded five-tap filter to avoid halos in the sky.
// Only runs on a cache miss, never on thumbnails or while scrolling.
static UIImage *sessionDetail(UIImage *photo) {
    size_t w = CGImageGetWidth(photo.CGImage), h = CGImageGetHeight(photo.CGImage);
    if (w < 3 || h < 3 || w > 1920 || h > 1080) return photo;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    size_t stride = w * 4;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, stride, space,
                                            kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return photo;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), photo.CGImage);
    uint8_t *dst = CGBitmapContextGetData(ctx);
    // Preserve neighbouring rows while writing the sharpened values in place.
    uint8_t *rows = malloc(3 * stride);
    if (rows) {
        memcpy(rows, dst, 2 * stride);
        for (size_t y = 1; y + 1 < h; y++) {
            uint8_t *before = rows + ((y - 1) % 3) * stride;
            uint8_t *line = rows + (y % 3) * stride;
            uint8_t *after = rows + ((y + 1) % 3) * stride;
            memcpy(after, dst + (y + 1) * stride, stride);
            for (size_t x = 4; x < stride - 4; x++) {
                int v = line[x], edge = 4 * v - line[x - 4] - line[x + 4] - before[x] - after[x];
                dst[y * stride + x] = MIN(255, MAX(0, v + MIN(15, MAX(-15, edge / 5))));
            }
        }
        free(rows);
    }
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!image) return photo;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result ?: photo;
}

// Keep the film's own color. Only the edges dissolve into the dark canvas.
// Both draws happen once per cached size, never in the sheet's progress loop.
static UIImage *cinemaStill(UIImage *photo, SGVisualMode mode, CGFloat maxHeight, CGFloat aspect) {
    SGCinemaFraming shot = cinemaFraming(mode);
    if (!shot.height) return photo;
    CGSize size;
    CGRect frame = stillFrame(shot, aspect, photo.size, maxHeight, &size);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        CGContextRef ctx = drawing.CGContext;
        [photo drawInRect:frame];
        if (shot.gain > 0) [photo drawInRect:frame blendMode:kCGBlendModeScreen alpha:shot.gain];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat colors[] = {
            .02,.02,.035,1, .02,.02,.035,0, .02,.02,.035,0, .02,.02,.035,.33, .02,.02,.035,1
        };
        CGFloat stops[] = {0,.176,.54,.76,1};
        CGGradientRef fade = CGGradientCreateWithColorComponents(space, colors, stops, 5);
        CGContextDrawLinearGradient(ctx, fade, CGPointMake(0,CGRectGetMinY(frame)), CGPointMake(0,CGRectGetMaxY(frame)),
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(fade);
        CGColorSpaceRelease(space);
    }];
}

static UIImage *modePhoto(NSBundle *bundle, SGVisualMode mode, CGFloat maxHeight, CGFloat aspect) {
    NSString *name = SGModeWallpaperName(mode);
    if (!bundle || !name) return nil;
    UIImage *photo = [UIImage imageWithContentsOfFile:[bundle.resourcePath stringByAppendingPathComponent:name]];
    if (!photo.CGImage) return nil;
    // Subsample before drawing. Never decode a large still at full resolution
    // for a thumbnail or keep a 4K source in the launch cache.
    BOOL movie = SGModeCinema(mode) != NULL;
    CGFloat limit = maxHeight ?: (movie ? 1800 : 0);
    CGFloat ratio = photo.size.width / photo.size.height;
    if (limit && photo.size.height > limit) {
        photo = [photo imageByPreparingThumbnailOfSize:CGSizeMake(ceil(ratio * limit), limit)];
        if (!photo.CGImage) return nil;
    }
    if (mode == SGModeBlueSession && limit >= 720) photo = sessionDetail(photo);
    if (movie) return cinemaStill(photo, mode, maxHeight, aspect);

    CGImageRef source = photo.CGImage;
    CGFloat width = CGImageGetWidth(source);
    CGRect frame = photoFrame(mode, width, CGImageGetHeight(source), aspect);
    if (frame.size.width == width) return photo;
    CGImageRef view = CGImageCreateWithImageInRect(source, frame);
    if (!view) return photo;
    photo = [UIImage imageWithCGImage:view scale:photo.scale orientation:photo.imageOrientation];
    CGImageRelease(view);
    return photo;
}

UIImage *SGModePhotoPreview(NSBundle *bundle, SGVisualMode mode) {
    return modePhoto(bundle, mode, 186, 0.6);
}

UIImage *SGModePickerPhoto(NSBundle *bundle, SGVisualMode mode) {
    return modePhoto(bundle, mode, 850, 1.0);
}

UIImage *SGModeActivePhoto(NSBundle *bundle) {
    if (!bundle || !sg_modeAtLaunch) return nil;
    // Share one frame and let iOS evict it under memory pressure when no view needs it.
    static dispatch_once_t once;
    static NSCache<NSString *, UIImage *> *cache;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    NSString *name = SGModeWallpaperName(sg_modeAtLaunch);
    UIImage *photo = [cache objectForKey:name];
    if (!photo) {
        photo = modePhoto(bundle, sg_modeAtLaunch, 0, 1.0);
        if (photo) [cache setObject:photo forKey:name];
    }
    return photo;
}

NSDictionary<NSString *, NSString *> *SGModePhotoCredit(NSBundle *bundle, SGVisualMode mode) {
    NSString *key = SGModePhotoKey(mode);
    if (!bundle || !key) return nil;
    static NSDictionary *credits;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [bundle URLForResource:@"ModePhotos" withExtension:@"plist"];
        if (url) credits = [NSDictionary dictionaryWithContentsOfURL:url error:NULL];
    });
    return credits[key];
}