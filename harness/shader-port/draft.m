// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import "Shared/ShaderPort/Draft.h"
#import "Shared/ShaderPort/SGShaderPortStore.m"
#import "Shared/ShaderPort/SGPortRenderer.m"
#import <Metal/Metal.h>
#import "../harness-fail.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        NSString *problem = nil;
        HARNESS_CHECK(!CloverDraftPackage(NSData.data, &problem) && problem.length);
        NSData *data = CloverDraftPackage([NSData dataWithContentsOfFile:@(argv[1])], &problem);
        if (!data) { NSLog(@"%@", problem); return 1; }
        NSURL *package = [[NSURL fileURLWithPath:@(argv[1])] URLByAppendingPathExtension:@"json"];
        HARNESS_CHECK([data writeToURL:package atomically:YES]);
        SGPortShader *shader = SGShaderPortRead(package, SGShaderPortSpotPlayer);
        HARNESS_CHECK([shader.name isEqual:@"Gradient"] && !shader.problem);
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
        if (renderer.problem) HARNESS_FAIL(@"Draft compilation failed: %@", renderer.problem);
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
            width:80 height:40 mipmapped:NO];
        descriptor.storageMode = MTLStorageModeShared;
        descriptor.usage = MTLTextureUsageRenderTarget;
        id<MTLTexture> target = [renderer.device newTextureWithDescriptor:descriptor];
        SGPortFrame frame = {.size={40,20}, .scale=2, .safeArea={2,3,4,5}, .isTablet=YES};
        id<MTLCommandBuffer> cmd = [renderer draw:frame into:target opaque:YES];
        [cmd commit]; [cmd waitUntilCompleted];
        HARNESS_CHECK(cmd.status == MTLCommandBufferStatusCompleted);
        uint8_t pixels[40][80][4];
        [target getBytes:pixels bytesPerRow:sizeof(pixels[0]) fromRegion:MTLRegionMake2D(0,0,80,40) mipmapLevel:0];
        for (int y=0; y<40; y++) for (int x=0; x<80; x++) {
            BOOL inside = x>=10 && x<74 && y>=4 && y<32;
            HARNESS_CHECK(pixels[y][x][2] == (inside ? 255 : 0) && pixels[y][x][1] == 255 && pixels[y][x][0] == 128);
        }
        NSData *unsupported = [NSData dataWithContentsOfFile:[@(argv[1]) stringByAppendingString:@".unsupported"]];
        HARNESS_CHECK(!CloverDraftPackage(unsupported, &problem) && [problem containsString:@"cloverKey"]);
        NSData *bar = CloverDraftPackage([NSData dataWithContentsOfFile:[@(argv[1]) stringByAppendingString:@".bar"]], &problem);
        if (!bar) HARNESS_FAIL(@"Bar draft: %@",problem);
        HARNESS_CHECK([bar writeToURL:package atomically:YES]);
        SGPortShader *rail = SGShaderPortRead(package, SGShaderPortSpotPlayer);
        HARNESS_CHECK(rail.spot == SGShaderPortSpotTabBar && rail.plates == (SGPlateGlass | SGPlateFront) && rail.usesPress && !rail.problem);
        SGPortRenderer *barRenderer = [[SGPortRenderer alloc] initWithShader:rail];
        if (barRenderer.problem) HARNESS_FAIL(@"Bar draft pipeline: %@",barRenderer.problem);
        NSData *quiet = CloverDraftPackage([NSData dataWithContentsOfFile:[@(argv[1]) stringByAppendingString:@".quiet"]], &problem);
        HARNESS_CHECK([quiet writeToURL:package atomically:YES]);
        SGPortShader *passive = SGShaderPortRead(package, SGShaderPortSpotPlayer);
        HARNESS_CHECK(passive && !passive.problem && !passive.usesPress);
    }
    return 0;
}
