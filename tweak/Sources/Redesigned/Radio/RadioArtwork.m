#import "RadioArtwork.h"
#import "RadioDirectory.h"
#import <ImageIO/ImageIO.h>

NSArray *SGRRadioPalette(SGRStation *station) {
    UIColor *bright = [UIColor colorWithHue:station.hue saturation:.75 brightness:.86 alpha:1];
    UIColor *deep = [UIColor colorWithHue:fmod(station.hue + .12, 1) saturation:.89 brightness:.21 alpha:1];
    return @[(id)bright.CGColor, (id)deep.CGColor];
}

static const CGFloat coverPixels = 1024;

static UIImage *cover(SGRStation *station, CGFloat side) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)SGRRadioPalette(station), NULL);
        CGContextDrawLinearGradient(context.CGContext, gradient, CGPointMake(side, 0), CGPointMake(0, side), 0);
        CGGradientRelease(gradient);
        UIImage *symbol = [[UIImage systemImageNamed:station.symbol] imageWithTintColor:UIColor.whiteColor];
        CGFloat scale = side * .5 / MAX(symbol.size.width, symbol.size.height);
        CGSize size = CGSizeMake(symbol.size.width * scale, symbol.size.height * scale);
        [symbol drawInRect:CGRectMake((side-size.width)/2, (side-size.height)/2, size.width, size.height)];
    }];
}

static UIImage *decode(NSData *data) {
    CGImageSourceRef source = data.length ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (id)kCGImageSourceThumbnailMaxPixelSize:@(coverPixels), (id)kCGImageSourceCreateThumbnailWithTransform:@YES};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result;
}

void SGRRadioArtwork(SGRStation *station, BOOL thumbnail, void (^display)(UIImage *)) {
    static NSCache *cache;
    static NSMutableDictionary<NSURL *, NSMutableArray *> *pending;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.totalCostLimit = 32 * 1024 * 1024;
        pending = [NSMutableDictionary dictionary];
    });
    NSURL *url = station.artworkURL;
    UIImage *logo = url ? [cache objectForKey:url] : nil;
    if (logo) { display(logo); return; }
    CGFloat side = thumbnail ? 192 : coverPixels;
    NSString *key = [NSString stringWithFormat:@"%@-%@-%g", station.stationID, station.symbol, side];
    UIImage *fallback = [cache objectForKey:key];
    if (!fallback) {
        fallback = cover(station, side);
        [cache setObject:fallback forKey:key cost:side * side * 4];
    }
    display(fallback);
    if (!url) return;
    if (pending[url]) { [pending[url] addObject:display]; return; }
    pending[url] = [NSMutableArray arrayWithObject:[display copy]];
    SGRRadioDownload(url, ^(NSData *data) {
        UIImage *image = decode(data);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *callbacks = pending[url];
            [pending removeObjectForKey:url];
            if (!image) return;
            [cache setObject:image forKey:url cost:image.size.width * image.size.height * 4];
            for (void (^callback)(UIImage *) in callbacks) callback(image);
        });
    });
}
