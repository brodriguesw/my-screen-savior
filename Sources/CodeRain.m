#import "CodeRain.h"
#import <simd/simd.h>

enum { GlyphWidth = 36, GlyphHeight = 48, AtlasWidth = 16 * GlyphWidth, AtlasHeight = 8 * GlyphHeight };
static NSString *const Glyphs = @"ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝｦｯｬｭｮ･ｰ"
                                @"0123456789:<>*+|=-/\"ﾊﾐﾋﾓﾆｻﾜｷﾂｱｺｳｼﾅﾃﾇﾘﾗﾈﾄ";

// Rasterize the mirrored glyphs once. The red channel holds the ink and green holds the glow.
static id<MTLTexture> makeGlyphAtlas(id<MTLDevice> device) {
    if (Glyphs.length > 128) {
        return nil;
    }
    NSFont *kana = [NSFont fontWithName:@"HiraginoSans-W6" size:36];
    NSFont *latin = [NSFont fontWithName:@"Menlo-Bold" size:33];
    if (!kana || !latin) {
        return nil;
    }
    NSMutableData *mask = [NSMutableData dataWithLength:AtlasWidth * AtlasHeight];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(mask.mutableBytes, AtlasWidth, AtlasHeight, 8,
                                                 AtlasWidth, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!context) {
        return nil;
    }
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context
                                                                               flipped:NO];
    CGContextSetShouldSmoothFonts(context, false);
    for (NSUInteger i = 0; i < Glyphs.length; i++) {
        NSString *glyph = [Glyphs substringWithRange:NSMakeRange(i, 1)];
        BOOL isKana = [glyph characterAtIndex:0] > 255;
        NSDictionary *attributes = @{
            NSFontAttributeName : isKana ? kana : latin,
            NSForegroundColorAttributeName : NSColor.whiteColor
        };
        NSSize size = [glyph sizeWithAttributes:attributes];
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, (i % 16 + .5) * GlyphWidth,
                              AtlasHeight - (i / 16 + .5) * GlyphHeight);
        CGContextScaleCTM(context, isKana ? -1.27 : -1.05, 1);
        [glyph drawAtPoint:NSMakePoint(-size.width / 2, -size.height / 2) withAttributes:attributes];
        CGContextRestoreGState(context);
    }
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(context);

    // Clamp both blur passes to each tile so adjacent glyphs never bleed into it.
    const uint8_t *source = mask.bytes;
    NSMutableData *channels = [NSMutableData dataWithLength:2 * AtlasWidth * AtlasHeight];
    uint8_t *pixels = channels.mutableBytes;
    float weights[13] = {0}, weightSum = 0;
    for (int offset = -6; offset <= 6; offset++) {
        weights[offset + 6] = expf(-offset * offset / 17.f);
        weightSum += weights[offset + 6];
    }
    for (int i = 0; i < AtlasWidth * AtlasHeight; i++) {
        float total = 0;
        int x = i % GlyphWidth;
        for (int k = MAX(-x, -6); k <= MIN(GlyphWidth - 1 - x, 6); k++) {
            total += weights[k + 6] * source[i + k];
        }
        pixels[2 * i] = source[i];
        pixels[2 * i + 1] = total / weightSum;
    }

    uint8_t *halo = mask.mutableBytes;
    for (int i = 0; i < AtlasWidth * AtlasHeight; i++) {
        float total = 0;
        int y = (i / AtlasWidth) % GlyphHeight;
        for (int k = MAX(-y, -6); k <= MIN(GlyphHeight - 1 - y, 6); k++) {
            total += weights[k + 6] * pixels[2 * (i + k * AtlasWidth) + 1];
        }
        halo[i] = total / weightSum;
    }
    for (int i = 0; i < AtlasWidth * AtlasHeight; i++) {
        pixels[2 * i + 1] = halo[i];
    }

    MTLTextureDescriptor *descriptor =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG8Unorm
                                                           width:AtlasWidth
                                                          height:AtlasHeight
                                                       mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> atlas = [device newTextureWithDescriptor:descriptor];
    [atlas replaceRegion:MTLRegionMake2D(0, 0, AtlasWidth, AtlasHeight)
             mipmapLevel:0
               withBytes:pixels
             bytesPerRow:2 * AtlasWidth];
    return atlas;
}

static uint32_t hash32(uint32_t x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    return x ^ (x >> 16);
}

static float unitFloat(uint32_t x) {
    return (hash32(x) >> 8) * (1.f / 16777216.f);
}

static float smoothFade(float a) {
    a = fminf(1, fmaxf(0, a));
    return a * a * (3 - 2 * a);
}

// Each column has its own clock. A glyph stays in its cell as the bright tip passes.
// Each cell stores two bytes: a glyph index followed by its brightness.
static void fillGrid(uint8_t *grid, int columns, int rows, uint32_t seed, double seconds) {
    uint32_t glyphCount = (uint32_t)Glyphs.length;
    for (int column = 0; column < columns; column++) {
        uint32_t columnSeed = hash32(seed + 197u * column);
        float speed = 4.f + 9 * unitFloat(columnSeed + 1);
        int period = 27 + unitFloat(columnSeed + 2) * 60;
        int trailLength = period * (.24f + .57f * unitFloat(columnSeed + 3));
        float intensity = .33f + .67f * unitFloat(columnSeed + 4);
        double distance = seconds * speed + unitFloat(columnSeed + 5) * period;
        int head = (int)floor(distance);

        for (int tip = head % period; tip < rows + trailLength; tip += period) {
            uint32_t pulse = hash32(columnSeed + (uint32_t)((head - tip) / period));
            float level = intensity * (.79f + .21f * unitFloat(pulse));
            float startTime = .72f + unitFloat(columnSeed + 6) * 1.55f;

            for (int row = MAX(0, tip - trailLength + 1); row <= MIN(tip, rows - 1); row++) {
                uint32_t cellSeed = hash32(pulse + 31u * row);
                int age = tip - row;
                float fadeIn = smoothFade((seconds - startTime - .84f * row / rows) / 1.18f);
                float remaining = 1.f - (float)age / trailLength;
                float energy =
                    (.55f + .45f * unitFloat(cellSeed + 1)) * remaining * (.74f + .26f * remaining);
                if (age == 0) {
                    energy = (.92f + .08f * unitFloat(cellSeed + 3)) / sqrtf(level);
                } else {
                    energy *= age <= 2 ? .83f : .71f;
                }
                if (age > 2 && unitFloat(cellSeed + 2) < .085f) {
                    energy *= .13f;
                }

                uint32_t step = (uint32_t)((distance - row) * (0.017f + unitFloat(cellSeed + 4) * .09f) +
                                           unitFloat(cellSeed + 5) * 10);
                int brightness = (int)lrintf(255 * level * energy * fadeIn);
                int offset = 2 * (row * columns + column);
                grid[offset] = hash32(cellSeed + step) % glyphCount;
                grid[offset + 1] = brightness;
            }
        }
    }
}

@implementation CodeRain {
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipeline;
    id<MTLTexture> _atlas;
}

- (instancetype)initWithShaderURL:(NSURL *)url error:(NSError **)error {
    self = [super init];
    if (!self || !url) {
        return nil;
    }
    _device = MTLCreateSystemDefaultDevice();
    _queue = [_device newCommandQueue];
    NSString *source = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:error];
    if (!source) {
        return nil;
    }
    if (!_queue) {
        if (error) {
            NSString *reason = @"A Metal device and command queue are required.";
            *error = [NSError errorWithDomain:@"CodeRain" code:1
                                    userInfo:@{NSLocalizedDescriptionKey : reason}];
        }
        return nil;
    }

    id<MTLLibrary> library = [_device newLibraryWithSource:source options:nil error:error];
    if (!library) {
        return nil;
    }
    MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
    descriptor.vertexFunction = [library newFunctionWithName:@"fullscreenVertex"];
    descriptor.fragmentFunction = [library newFunctionWithName:@"phosphor"];
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    _pipeline = [_device newRenderPipelineStateWithDescriptor:descriptor error:error];
    if (!_pipeline) {
        return nil;
    }
    _atlas = makeGlyphAtlas(_device);
    if (!_atlas) {
        if (error) {
            NSString *reason = @"Could not create the glyph atlas. Check Hiragino Sans W6 and Menlo Bold.";
            *error = [NSError errorWithDomain:@"CodeRain" code:2
                                    userInfo:@{NSLocalizedDescriptionKey : reason}];
        }
        return nil;
    }
    return self;
}

- (BOOL)drawToTexture:(id<MTLTexture>)texture
          logicalSize:(CGSize)size
                 seed:(uint32_t)seed
                 time:(double)seconds
             drawable:(id<CAMetalDrawable>)drawable {
    // The fastest columns travel 13 cells per second, plus their initial offset.
    if (!texture || !texture.width || !texture.height ||
        texture.pixelFormat != MTLPixelFormatBGRA8Unorm || !isfinite(size.width) ||
        !isfinite(size.height) || size.width <= 0 || size.height <= 0 || !isfinite(seconds) ||
        seconds < 0 || seconds > (INT32_MAX - 100) / 13.0) {
        return NO;
    }

    double cellHeight = fmax(21, fmin(39, hypot(size.width, size.height) / 100));
    double gridWidth = ceil(size.width / (.73 * cellHeight));
    double gridHeight = ceil(size.height / cellHeight);
    if (gridWidth < 1 || gridHeight < 1 || gridWidth > 1024 || gridHeight > 1024) {
        return NO;
    }
    int columns = (int)gridWidth;
    int rows = (int)gridHeight;

    id<MTLBuffer> grid = [_device newBufferWithLength:2 * columns * rows
                                              options:MTLResourceStorageModeShared];
    if (!grid) {
        return NO;
    }
    memset(grid.contents, 0, grid.length);
    fillGrid(grid.contents, columns, rows, seed, seconds);

    vector_float4 layout = {(float)columns / texture.width, (float)rows / texture.height, columns, 1};
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;

    id<MTLCommandBuffer> commandBuffer = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!encoder) {
        return NO;
    }
    [encoder setRenderPipelineState:_pipeline];
    [encoder setFragmentBytes:&layout length:sizeof(layout) atIndex:1];
    [encoder setFragmentBuffer:grid offset:0 atIndex:0];
    [encoder setFragmentTexture:_atlas atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];

    if (drawable) {
        [commandBuffer presentDrawable:drawable];
    }
    [commandBuffer commit];
    if (drawable) {
        return YES;
    }
    [commandBuffer waitUntilCompleted];
    return commandBuffer.status == MTLCommandBufferStatusCompleted;
}
@end
