#import <AVFoundation/AVFoundation.h>

static inline BOOL SGPlayableVideo(NSURL *file) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
    if (!asset.playable || !(CMTimeGetSeconds(asset.duration) > 0) ||
        ![asset tracksWithMediaType:AVMediaTypeVideo].firstObject.decodable) return NO;
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    generator.maximumSize = CGSizeMake(160, 320);
    CGImageRef first = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
    if (!first) return NO;
    CGImageRelease(first);
    return YES;
}
