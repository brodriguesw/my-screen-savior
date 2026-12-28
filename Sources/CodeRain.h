#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>

/// A seeded code rain renderer for BGRA8Unorm textures.
@interface CodeRain : NSObject

@property (nonatomic, readonly) id<MTLDevice> device;

- (instancetype)initWithShaderURL:(NSURL *)url error:(NSError **)error;

/// Pass a drawable to present asynchronously, or nil to wait for an offscreen frame.
/// The logical size controls glyph density independently of the texture's pixel size.
- (BOOL)drawToTexture:(id<MTLTexture>)texture
          logicalSize:(CGSize)size
                 seed:(uint32_t)seed
                 time:(double)seconds
             drawable:(id<CAMetalDrawable>)drawable;

@end
