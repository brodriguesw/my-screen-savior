#import "../Sources/CodeRain.h"

enum { Width = 1440, Height = 810, FramesPerSecond = 12, PreviewSeconds = 12 };
static const uint32_t PreviewSeed = 83195;

// Keep the opening frame black and the brighter heads below the glare threshold.
static BOOL checkFrame(const uint8_t *pixels, double time) {
    int peak = 0, lit = 0;
    long sum = 0;
    for (int i = 0; i < Width * Height; i++) {
        const uint8_t *bgra = pixels + 4 * i;
        int green = bgra[1];
        if (bgra[0] > green || bgra[2] > green) {
            fprintf(stderr, "Expected green to dominate at pixel %d.\n", i);
            return NO;
        }
        peak = MAX(peak, green);
        sum += green;
        lit += green > 10;
    }
    printf("%5.2fs   peak %3d/255   mean green %5.2f   lit pixels %5.2f%%\n", time, peak,
           (double)sum / (Width * Height), 100.0 * lit / (Width * Height));
    if (time == 0 && peak != 0) {
        return NO;
    }
    if (peak > 155) {
        return NO;
    }
    if (time >= 3.5 && (peak < 70 || lit < Width * Height / 100)) {
        return NO;
    }
    return YES;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        BOOL video = argc == 2 && strcmp(argv[1], "--video") == 0;
        if (argc > 1 && !video) {
            fprintf(stderr, "Usage: %s [--video]\n", argv[0]);
            return 1;
        }

        [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSError *error = nil;
        NSURL *shader = [NSURL fileURLWithPath:@"Sources/CodeRain.metal"];
        CodeRain *rain = [[CodeRain alloc] initWithShaderURL:shader error:&error];
        if (!rain) {
            fprintf(stderr, "Cannot initialize CodeRain: %s\n",
                    error.localizedDescription.UTF8String ?: "unknown error");
            return 1;
        }

        MTLTextureDescriptor *descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                               width:Width
                                                              height:Height
                                                           mipmapped:NO];
        descriptor.usage = MTLTextureUsageRenderTarget;
        descriptor.storageMode = MTLStorageModeShared;
        id<MTLTexture> target = [rain.device newTextureWithDescriptor:descriptor];
        NSMutableData *frame = [NSMutableData dataWithLength:Width * Height * 4];
        uint8_t *pixels = frame.mutableBytes;
        int frameCount = video ? FramesPerSecond * PreviewSeconds : 4;

        for (int i = 0; i < frameCount; i++) {
            @autoreleasepool {
                double time = video ? (double)i / FramesPerSecond : i * 1.75;
                if (![rain drawToTexture:target
                             logicalSize:CGSizeMake(Width, Height)
                                    seed:PreviewSeed
                                    time:time
                                drawable:nil]) {
                    fprintf(stderr, "Render failed at %.2fs.\n", time);
                    return 2;
                }
                [target getBytes:pixels
                     bytesPerRow:Width * 4
                      fromRegion:MTLRegionMake2D(0, 0, Width, Height)
                     mipmapLevel:0];
                if (video) {
                    if (fwrite(pixels, 1, frame.length, stdout) != frame.length) {
                        perror("Cannot write frame");
                        return 3;
                    }
                } else if (!checkFrame(pixels, time)) {
                    fprintf(stderr, "Frame check failed at %.2fs.\n", time);
                    return 4;
                }
            }
        }
    }
    return 0;
}
