#import "../harness-wait.h"
#import <AVFoundation/AVFoundation.h>

static void addAudio(AVAssetWriterInput *audio) {
    AudioStreamBasicDescription pcm = {
        .mSampleRate = 44100, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        .mBytesPerPacket = 2, .mFramesPerPacket = 1, .mBytesPerFrame = 2,
        .mChannelsPerFrame = 1, .mBitsPerChannel = 16
    };
    CMAudioFormatDescriptionRef format = NULL;
    HARNESS_CHECK(!CMAudioFormatDescriptionCreate(NULL, &pcm, 0, NULL, 0, NULL, NULL, &format));
    CMBlockBufferRef block = NULL;
    const size_t samples = 4410, bytes = samples * pcm.mBytesPerFrame;
    HARNESS_CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, 0, &block));
    HARNESS_CHECK(!CMBlockBufferFillDataBytes(0, block, 0, bytes));
    CMSampleBufferRef sample = NULL;
    HARNESS_CHECK(!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, format, samples, kCMTimeZero, NULL, &sample));
    HARNESS_AWAIT(audio.readyForMoreMediaData);
    HARNESS_CHECK([audio appendSampleBuffer:sample]);
    [audio markAsFinished];
    CFRelease(sample);
    CFRelease(block);
    CFRelease(format);
}

void makeMovie(NSURL *url) {
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:nil];
    AVAssetWriterInput *video = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey:AVVideoCodecTypeH264, AVVideoWidthKey:@160, AVVideoHeightKey:@90}];
    video.transform = CGAffineTransformMake(0, 1, -1, 0, 90, 0);
    AVAssetWriterInputPixelBufferAdaptor *frames = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:video sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey:@160, (id)kCVPixelBufferHeightKey:@90}];
    AVAssetWriterInput *audio = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:@{
        AVFormatIDKey:@(kAudioFormatMPEG4AAC), AVSampleRateKey:@44100, AVNumberOfChannelsKey:@1}];
    [writer addInput:video];
    [writer addInput:audio];
    HARNESS_CHECK([writer startWriting]);
    [writer startSessionAtSourceTime:kCMTimeZero];
    addAudio(audio);
    for (int i = 0; i < 2; i++) {
        HARNESS_AWAIT(video.readyForMoreMediaData);
        CVPixelBufferRef pixel = NULL;
        HARNESS_CHECK(!CVPixelBufferPoolCreatePixelBuffer(NULL, frames.pixelBufferPool, &pixel));
        CVPixelBufferLockBaseAddress(pixel, 0);
        memset(CVPixelBufferGetBaseAddress(pixel), i ? 0 : 255, CVPixelBufferGetDataSize(pixel));
        CVPixelBufferUnlockBaseAddress(pixel, 0);
        HARNESS_CHECK([frames appendPixelBuffer:pixel withPresentationTime:CMTimeMake(i * 31, 1)]);
        CVPixelBufferRelease(pixel);
    }
    [video markAsFinished];
    [writer finishWritingWithCompletionHandler:^{}];
    HARNESS_AWAIT(writer.status != AVAssetWriterStatusWriting);
    HARNESS_CHECK(writer.status == AVAssetWriterStatusCompleted);
    AVURLAsset *source = [AVURLAsset URLAssetWithURL:url options:nil];
    HARNESS_CHECK(CMTimeGetSeconds(source.duration) > 30 && [source tracksWithMediaType:AVMediaTypeAudio].count == 1);
}
