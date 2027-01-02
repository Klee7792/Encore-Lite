// Fills the mip levels of a backdrop copy, the first `halved` ones by plain reduction. Shared with the comparison tool.
#pragma once
#import <Metal/Metal.h>
#import <simd/simd.h>

static inline NSArray<id<MTLTexture>> *pyramidLevels(id<MTLTexture> texture) {
    NSMutableArray *levels = [NSMutableArray array];
    for (NSUInteger i = 0; i < texture.mipmapLevelCount; i++)
        [levels addObject:[texture newTextureViewWithPixelFormat:texture.pixelFormat
                                                     textureType:MTLTextureType2D
                                                          levels:NSMakeRange(i, 1)
                                                          slices:NSMakeRange(0, 1)]];
    return levels;
}
typedef struct {
    __unsafe_unretained id<MTLComputePipelineState> copy, half, down;
} Reductions;

static inline void reduce(id<MTLComputeCommandEncoder> encoder, id<MTLComputePipelineState> state, id<MTLTexture> from, id<MTLTexture> to) {
    [encoder setComputePipelineState:state];
    [encoder setTexture:from atIndex:0];
    [encoder setTexture:to atIndex:1];
    // Whole groups, as an A9 or A10 knows no others. The shaders leave out what lies past the edge.
    const NSUInteger wide = state.threadExecutionWidth, high = MAX(1, state.maxTotalThreadsPerThreadgroup / wide);
    [encoder dispatchThreadgroups:MTLSizeMake((to.width + wide - 1) / wide, (to.height + high - 1) / high, 1) threadsPerThreadgroup:MTLSizeMake(wide, high, 1)];
}
static inline void pyramid(id<MTLCommandBuffer> buffer, id<MTLTexture> source, NSArray<id<MTLTexture>> *levels, NSUInteger deepest,
                           NSUInteger halved, Reductions with) {
    id<MTLComputeCommandEncoder> encoder = [buffer computeCommandEncoder]; // serial: each level waits for the last
    encoder.label = @"EncoreGlass";
    reduce(encoder, with.copy, source, levels[0]);
    for (NSUInteger i = 1; i <= deepest && i < levels.count; i++)
        reduce(encoder, i <= halved ? with.half : with.down, levels[i - 1], levels[i]);
    [encoder endEncoding];
}
