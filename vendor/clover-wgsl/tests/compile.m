#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            fprintf(stderr, "Metal device unavailable\n");
            return EXIT_FAILURE;
        }
        NSError *error = nil;
        NSString *source = [NSString stringWithContentsOfFile:@(argv[1]) encoding:NSUTF8StringEncoding error:&error];
        MTLCompileOptions *options = [MTLCompileOptions new];
        options.languageVersion = MTLLanguageVersion2_4;
        if (!source || ![device newLibraryWithSource:source options:options error:&error]) {
            NSLog(@"Metal compilation failed: %@", error);
            return EXIT_FAILURE;
        }
        puts("Metal 2.4 compile passed");
    }
    return EXIT_SUCCESS;
}
