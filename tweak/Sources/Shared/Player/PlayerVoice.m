#import "PlayerVoice.h"
#import <stdatomic.h>

NSNotificationName const SGPlayerVoiceDidChangeNotification = @"SGPlayerVoiceDidChange";
static atomic_bool sSpeaks;

BOOL SGPlayerVoice(void) { return atomic_load(&sSpeaks); }

UIImage *SGPlayerVoiceArtwork(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGRect bounds = CGRectMake(0, 0, 400, 400);
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.scale = 2;
        image = [[[UIGraphicsImageRenderer alloc] initWithBounds:bounds format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithRed:0x0A / 255.0 green:0x59 / 255.0 blue:0xB8 / 255.0 alpha:1] setFill];
            [context fillRect:bounds];
            UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(bounds, 90, 90)];
            path.lineWidth = 28;
            [[UIColor colorWithRed:0x19 / 255.0 green:0xE6 / 255.0 blue:0x8C / 255.0 alpha:1] setStroke];
            [path stroke];
        }];
    });
    return image;
}

void SGPlayerSetVoice(BOOL speaks) {
    if (atomic_exchange(&sSpeaks, speaks) == speaks) return;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerVoiceDidChangeNotification object:nil];
}

SPTPlayerState *SGPlayerVoiceShown(SPTPlayerState *state) {
    if (!SGPlayerVoice() || ![state isKindOfClass:NSClassFromString(@"SPTPlayerState")] || !state.track) return state;
    static NSDictionary *metadata;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *cover = @"https://lexicon-assets.spotifycdn.com/Your-DJ-Cover-Art-300.png";
        metadata = @{@"is_narration": @"true", @"title": @"DJ", @"artist_name": @"", @"album_title": @"",
                     @"image_small_url": cover, @"image_url": cover, @"image_large_url": cover, @"image_xlarge_url": cover};
    });
    id track = [(id<NSCopying>)state.track copyWithZone:NULL], shown = [(id<NSCopying>)state copyWithZone:NULL];
    [track setValue:metadata forKey:@"metadata"];
    [shown setValue:track forKey:@"track"];
    for (NSString *key in @[@"positionAsOfTimestamp", @"playbackSpeed", @"duration"]) [shown setValue:@0 forKey:key];
    return shown;
}
