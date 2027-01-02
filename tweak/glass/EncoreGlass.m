// Liquid Glass for iOS 15 to 17: adds a filter called "encoreGlass" to the compositor, which is in backboardd. From px86's Glass16.
//
// A patched app puts the filter on a CABackdropLayer, with the same inputs iOS 26 and 27 give their own glass (shims/glass/EncoreGlass.m). Core Animation captures
// what is behind the layer as it does for a blur. This filter then draws the captured surface anew with Glass.metal and gives it back.
//
// Core Animation is C++ without a promise about its insides. Functions are found by their names in the symbols of the shared cache, places in objects are read from the
// first instructions of those functions (layout()), and anything unexpected leaves the filter out: apps then draw glass themselves, without bending.
// If backboardd ends while it draws glass for the first time, the filter stays out until the next version (attempt()).
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <notify.h>
#import <mach/mach.h>
#import <sys/stat.h>
#import <ptrauth.h>
#import "Pyramid.h"
#import "Symbols.h"
#import "Uniforms.h"

// MARK: - Private Core Animation

// The same on iOS 15.0, 15.8, 16.6, 16.7 and 17.2, as read from their caches.
enum {
    FilterInputs = 0x28,
    FilterClass = 0x30,
    ContextState = 0x10,
    GraphicsTransform = 0x18,
    GraphicsClip = 0x8,
    LayerNode = 0x18,
    LayerBounds = 0x40,
    SurfaceOrigin = 0x20,
    SurfaceSize = 0x28,
    Slots = 20
};
// Not the same: read from the code by layout().
static unsigned ContextGraphics, ContextCommandBuffer, SurfaceTexture, SurfaceImage;
#define FIELD(object, offset, type) (*(type *)((uint8_t *)(object) + (offset)))

static const char *const symbolNames[] = {
    "__ZN2CA6Render10add_filterEjPKNS0_14FilterSubclassE",
    "__ZN2CA6Render6FilterC2EjPNS0_6StringEPNS0_13KeyValueArrayE",
    "__ZN2CA3OGL12MetalContext13stop_encodersEv",
    "__ZN2CA3OGL12MetalContext20start_command_bufferEyPKc",
    "__ZN2CA3OGLL19bind_filter_surfaceERNS0_7ContextEPNS0_7SurfaceEf",
    "__ZN2CA3OGLL23emit_filter_quads_colorERNS0_7ContextEPNS0_7SurfaceEfNS0_13ExtendedColorE",
    "__ZN2CA3OGL12MetalContext12delete_imageEPNS0_5ImageE",
    "__ZNK2CA6Render13KeyValueArray13get_float_keyEjd",
    "__ZNK2CA6Render13KeyValueArray19get_float_color_keyEjPf",
    "__ZNK2CA5Shape10get_boundsERNS_6BoundsE",
    "__ZN2CA3OGL12MetalContext17bind_surface_implEPNS0_7SurfaceEijNS0_13TextureFilterES4_f",
    // What the new class replaces of the blur's. Their places in its table differ: iOS 15 has fewer of them.
    "__ZNK2CA3OGL10BlurFilter8identityEPKNS_6Render6FilterE",
    "__ZNK2CA3OGL18GaussianBlurFilter12opaque_shapeEPKNS_6Render6FilterEPKNS2_5LayerERNS_4RectE",
    // One of each pair is there.
    "__ZN2CA3OGL7Context14unbind_surfaceEPNS0_7SurfaceEij",
    "__ZN2CA3OGL7Context12unbind_imageEPNS0_5ImageEj",              // iOS 15, where the other is part of its callers
    "__ZNK2CA3OGL18GaussianBlurFilter6renderEPKNS_6Render6FilterEPKNS0_5LayerERNS0_7ContextEfPNS0_7SurfaceEfbPKNS_11ColorMatrixEPKNS_5ShapeEPf",
    "__ZNK2CA3OGL18GaussianBlurFilter6renderEPKNS_6Render6FilterEPKNS0_5LayerERNS0_7ContextEfPNS0_7SurfaceEfNS_4Vec2IfEEPKNS_11ColorMatrixEPKNS_5ShapeEPf",
    "__ZNK2CA3OGL18GaussianBlurFilter23can_append_color_matrixERNS0_7ContextE",
    "__ZNK2CA3OGL18GaussianBlurFilter23can_append_color_matrixEPKNS_6Render6FilterERNS0_7ContextE",    // iOS 17.7
    "__ZNK2CA3OGL10BlurFilter22is_opacity_commutativeEPKNS_6Render6FilterE",         // not on iOS 15.0
};
enum { AddFilter, MakeFilter, StopEncoders, StartBuffer, BindSurface, EmitQuads, DeleteImage, FloatKey, ColorKey, ShapeBounds, BindTexture,
       BlurIdentity, BlurOpaqueShape, Required, Unbind = Required, UnbindImage, BlurRender, BlurRender15, BlurAppendMatrix, BlurAppendMatrix17, BlurCommutes, SymbolCount };
static void *symbols[SymbolCount];
#define PRIVATE(index, result, ...) ((result(*)(__VA_ARGS__))symbols[index])

static unsigned atom(const char *name) {
    static unsigned (*intern)(CFStringRef, bool);
    if (!intern)
        intern = dlsym(RTLD_DEFAULT, "CAInternAtom");
    CFStringRef string = CFStringCreateWithCString(NULL, name, kCFStringEncodingASCII);
    unsigned value = intern ? intern(string, true) : 0;
    CFRelease(string);
    return value;
}

static void note(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void note(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSLog(@"[EncoreGlass] %@", line);
    FILE *file = fopen("/private/var/tmp/encore-glass.log", "a");
    if (file) {
        fprintf(file, "%s\n", line.UTF8String);
        fclose(file);
    }
}

// MARK: - Where things are

// The offset of an instruction that loads from [base, #offset], or 0. before: also those that move the base (ldr x8, [x9, #offset]!).
static unsigned loadOffset(uint32_t code, int base, bool before) {
    if ((code & 0xffc00000) == 0xf9400000 && (base < 0 || (int)(code >> 5 & 31) == base)) return (code >> 10 & 0xfff) * 8;
    if (before && (code & 0xffe00c00) == 0xf8400c00) return code >> 12 & 0x1ff;
    return 0;
}
static bool layout(void) {
    const uint32_t *start = ptrauth_strip(symbols[StartBuffer], ptrauth_key_function_pointer), *emit = ptrauth_strip(symbols[EmitQuads], ptrauth_key_function_pointer),
                   *bind = ptrauth_strip(symbols[BindTexture], ptrauth_key_function_pointer);
    // start_command_buffer(this, ...) first looks whether there is one: ldr x21, [x0, #0xb38].
    for (int i = 0; i < 24 && !ContextCommandBuffer; i++) ContextCommandBuffer = loadOffset(start[i], 0, false);
    // emit_filter_quads_color(context, ...) goes by the clip: ldr x8, [x0, #0x100]; ldr x8, [x8, #8].
    for (int i = 0; i < 40 && !ContextGraphics; i++) {
        const unsigned offset = loadOffset(emit[i], 0, false);
        if (offset && loadOffset(emit[i + 1], emit[i] & 31, false) == GraphicsClip) ContextGraphics = offset;
    }
    // bind_surface_impl(this, surface, plane, ...) takes one of the textures, and makes an image for it if there is none: add x26, x1, #0x58 and add x25, x1, #0x98,
    // or on iOS 17 ldr x8, [x26, #0x60]! and ldr x1, [x24, #0xa0]!.
    for (int i = 0; i < 40 && !SurfaceImage; i++) {
        const uint32_t code = bind[i];
        unsigned offset = (code & 0xffc003e0) == 0x91000020 ? code >> 10 & 0xfff : (code & 0xffe00c00) == 0xf8400c00 ? code >> 12 & 0x1ff : 0;
        if (!offset) continue;
        if (!SurfaceTexture) SurfaceTexture = offset; else SurfaceImage = offset;
    }
    note(@"layout: buffer %#x, graphics %#x, texture %#x, image %#x", ContextCommandBuffer, ContextGraphics, SurfaceTexture, SurfaceImage);
    return ContextCommandBuffer > 0x900 && ContextCommandBuffer < 0xd00 && ContextGraphics >= 0xc0 && ContextGraphics < 0x180 &&
           SurfaceTexture >= 0x48 && SurfaceTexture < 0x80 && SurfaceImage == SurfaceTexture + 0x40;
}

// MARK: - One attempt

// A file that is there only while glass is drawn for the first time. If it is there at the start, backboardd ended in between, and the phone must not do that again.
static const char *const attemptFile = "/private/var/mobile/Library/Caches/dev.px86.encore-lite.glass";
static NSString *attemptName(int times) { return [NSString stringWithFormat:@"%s %@ %d", ENCORE_VERSION, NSProcessInfo.processInfo.operatingSystemVersionString, times]; }
static int failures; // twice: once can be a respring that came at the wrong moment
static bool failedBefore(void) {
    NSString *left = [NSString stringWithContentsOfFile:@(attemptFile) encoding:NSUTF8StringEncoding error:NULL];
    failures = [left isEqual:attemptName(2)] ? 2 : [left isEqual:attemptName(1)] ? 1 : 0;
    return failures == 2;
}
static void attempt(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [attemptName(failures + 1) writeToFile:@(attemptFile) atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            unlink(attemptFile);
            note(@"glass is drawn");
        });
    });
}

// MARK: - Inputs

static unsigned faceFill, bleedFill, shadowFill;

static bool describe(Uniforms *u, const void *filter, const void *layer, const void *context, const void *surface,
                     float scale, simd_float2 size) {
    const void *values = FIELD(filter, FilterInputs, const void *);
    float v[InputCount];
    for (int i = 0; i < InputCount; i++)
        v[i] = (float)(values ? PRIVATE(FloatKey, double, const void *, unsigned, double)(values, inputs[i].key,
                                                                                        inputs[i].fallback)
                              : inputs[i].fallback);
    float fills[3][4] = {{0}};
    if (values) {
        unsigned keys[3] = {faceFill, bleedFill, shadowFill};
        for (int i = 0; i < 3; i++)
            PRIVATE(ColorKey, bool, const void *, unsigned, float *)(values, keys[i], fills[i]);
    }
    const void *graphics = FIELD(context, ContextGraphics, const void *);
    const double *m = graphics ? FIELD(graphics, GraphicsTransform, const double *) : NULL;
    const void *node = FIELD(layer, LayerNode, const void *);
    return m && node && uniforms(u, v, fills, FIELD(node, LayerBounds, LayerRect), m,
                                 &FIELD(surface, SurfaceOrigin, int), scale, size);
}

// MARK: - Drawing

extern const char EncoreGlassShader[];

@interface EncoreGlassRenderer : NSObject
@end
@implementation EncoreGlassRenderer {
    id<MTLLibrary> _library;
    NSMutableDictionary<NSString *, id> *_pipelines;
    NSMutableDictionary<NSString *, NSArray<id<MTLTexture>> *> *_copies; // the glass, a copy of the backdrop, then the levels of that copy
    NSMutableArray<NSString *> *_recent;
    BOOL _compiling;
    unsigned _attempts;
    NSMutableDictionary<NSString *, NSNumber *> *_failed; // when something could not be made, to try again later
    NSUInteger _bytes;                                    // in _copies
}
+ (instancetype)shared {
    static EncoreGlassRenderer *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _pipelines = [NSMutableDictionary dictionary];
        _failed = [NSMutableDictionary dictionary];
        _copies = [NSMutableDictionary dictionary];
        _recent = [NSMutableArray array];
    }
    return self;
}
// Compiling in the render loop would drop frames, so the plain backdrop shows until it is done.
- (void)compile:(id<MTLDevice>)device {
    @synchronized(self) {
        if (_library || _compiling)
            return;
        _compiling = YES;
    }
    MTLCompileOptions *options = [MTLCompileOptions new];
    options.languageVersion = MTLLanguageVersion2_4;
    [device newLibraryWithSource:@(EncoreGlassShader)
                         options:options
               completionHandler:^(id<MTLLibrary> library, NSError *error) {
                   unsigned attempt;
                   @synchronized(self) {
                       self->_library = library;
                       attempt = ++self->_attempts;
                   }
                   // The compiler is a process of its own and can be gone for a moment. Without glass until then.
                   if (!library && attempt < 30)
                       dispatch_after(dispatch_time(DISPATCH_TIME_NOW, MIN(attempt, 10) * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                           @synchronized(self) {
                               self->_compiling = NO;
                           }
                           [self compile:device];
                       });
                   note(@"shader library: %@", library ? @"ready" : error.localizedDescription);
               }];
}
- (BOOL)resting:(NSString *)key { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9 - (_failed[key] ?: @(-10)).doubleValue < 2; }
- (id<MTLRenderPipelineState>)pipeline:(NSString *)name format:(MTLPixelFormat)format device:(id<MTLDevice>)device {
    @synchronized(self) {
        NSString *key = [NSString stringWithFormat:@"%@.%lu", name, (unsigned long)format];
        id cached = _pipelines[key];
        if (cached || !_library || [self resting:key])
            return cached;
        MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
        descriptor.label = @"EncoreGlass";
        descriptor.vertexFunction = [_library newFunctionWithName:@"glass_vertex"];
        descriptor.fragmentFunction = [_library newFunctionWithName:name];
        descriptor.colorAttachments[0].pixelFormat = format;
        NSError *error;
        id state = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];
        note(@"pipeline %@: %@", key, state ? @"ready" : error.localizedDescription);
        _pipelines[key] = state;
        _failed[key] = state ? nil : @(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9);
        return state;
    }
}
- (id<MTLComputePipelineState>)kernel:(NSString *)name device:(id<MTLDevice>)device {
    @synchronized(self) {
        id cached = _pipelines[name];
        if (cached || !_library || [self resting:name])
            return cached;
        NSError *error;
        id<MTLFunction> function = [_library newFunctionWithName:name];
        id state = function ? [device newComputePipelineStateWithFunction:function error:&error] : nil;
        note(@"kernel %@: %@", name, state ? @"ready" : error.localizedDescription);
        _pipelines[name] = state;
        _failed[name] = state ? nil : @(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9);
        return state;
    }
}
- (NSArray<id<MTLTexture>> *)copyLike:(id<MTLTexture>)source {
    NSString *key = [NSString stringWithFormat:@"%lu.%lu.%lu", (unsigned long)source.width,
                                               (unsigned long)source.height, (unsigned long)source.pixelFormat];
    NSArray<id<MTLTexture>> *copy = _copies[key];
    [_recent removeObject:key];
    [_recent addObject:key];
    if (copy)
        return copy;
    [_recent removeLastObject];
    // A surface that changes its size needs new textures with every frame, so old ones have to go in time.
    NSUInteger size = source.width * source.height * 15; // both, with the smaller levels, at their largest
    while (_recent.count && (_recent.count > 24 || _bytes + size > MIN((NSUInteger)160 << 20, NSProcessInfo.processInfo.physicalMemory / 24)))
        [self forget];
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:source.pixelFormat
                                                                                          width:source.width
                                                                                         height:source.height
                                                                                      mipmapped:YES];
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    // Not every format of a wide color display can be written by a compute shader.
    if (source.pixelFormat != MTLPixelFormatBGRA8Unorm)
        descriptor.pixelFormat = MTLPixelFormatRGBA16Float;
    id<MTLTexture> texture = [source.device newTextureWithDescriptor:descriptor];
    descriptor.pixelFormat = source.pixelFormat;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    descriptor.mipmapLevelCount = 1;
    id<MTLTexture> glass = [source.device newTextureWithDescriptor:descriptor];
    if (!texture || !glass) {
        static unsigned told;
        if (told++ < 20)
            note(@"no texture of %lu x %lu, %lu bytes in use", (unsigned long)source.width, (unsigned long)source.height, (unsigned long)_bytes);
        while (_recent.count) // room for the next frame
            [self forget];
        return nil;
    }
    _copies[key] = copy = [@[ glass, texture ] arrayByAddingObjectsFromArray:pyramidLevels(texture)];
    [_recent addObject:key];
    _bytes += size;
    return copy;
}
- (void)forget {
    id<MTLTexture> old = _copies[_recent[0]][0];
    _bytes -= MIN(_bytes, old.width * old.height * 15);
    [_copies removeObjectForKey:_recent[0]];
    [_recent removeObjectAtIndex:0];
}
- (id<MTLTexture>)draw:(Uniforms *)values damage:(MTLScissorRect)damage over:(id<MTLTexture>)target buffer:(id<MTLCommandBuffer>)buffer {
    [self compile:target.device];
    id<MTLRenderPipelineState> pipeline = [self pipeline:@"glass_fragment" format:target.pixelFormat device:target.device];
    Reductions with = {[self kernel:@"glass_copy" device:target.device], [self kernel:@"glass_half" device:target.device],
                          [self kernel:@"glass_down" device:target.device]};
    NSArray<id<MTLTexture>> *copies = pipeline && with.copy && with.half && with.down ? [self copyLike:target] : nil;
    if (!copies)
        return nil;
    id<MTLTexture> glass = copies[0], copy = copies[1];
    // Core Animation's command buffers need not keep what they use alive.
    [buffer addCompletedHandler:^(id<MTLCommandBuffer> done) { (void)[copies firstObject]; }];
#ifdef ENCORE_GLASS_TIMES
    static __weak id<MTLCommandBuffer> last;
    if (last != buffer) {
        last = buffer;
        [buffer addCompletedHandler:^(id<MTLCommandBuffer> done) {
            static double sum, most, from; static int count;
            const double took = (done.GPUEndTime - done.GPUStartTime) * 1e3;
            if (!count) from = done.GPUStartTime;
            sum += took; most = MAX(most, took);
            if (++count == 120) { note(@"120 frames in %.2f s: GPU %.2f ms each, %.2f at most; textures %lu KB", done.GPUEndTime - from, sum / count, most, (unsigned long)self->_bytes >> 10); count = 0; sum = most = 0; }
        }];
    }
#endif
    pyramid(buffer, target, [copies subarrayWithRange:NSMakeRange(2, copies.count - 2)], (NSUInteger)ceilf(values->deepest),
            (NSUInteger)values->halved, with);

    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = glass;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
    encoder.label = @"EncoreGlass";
    [encoder setScissorRect:damage];
    [encoder setRenderPipelineState:pipeline];
    [encoder setFragmentTexture:copy atIndex:0];
    [encoder setFragmentTexture:copy atIndex:1];
    [encoder setFragmentBytes:values length:sizeof(*values) atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    return glass;
}
@end

// MARK: - The filter

static bool never(const void *self, const void *filter) { return false; }
static void nothingOpaque(const void *self, const void *filter, const void *layer, LayerRect *rect) {
    *rect = (LayerRect){0, 0, 0, 0};
}

static bool damaged(const void *context, const void *surface, float scale, id<MTLTexture> target, MTLScissorRect *rect) {
    *rect = (MTLScissorRect){0, 0, target.width, target.height};
    const void *clip = FIELD(FIELD(context, ContextGraphics, const void *), GraphicsClip, const void *);
    if (!clip)
        return true;
    int bounds[4] = {0};
    PRIVATE(ShapeBounds, void, const void *, int *)(clip, bounds);
    if (bounds[2] <= 0 || bounds[3] <= 0)
        return false;
    const int *origin = &FIELD(surface, SurfaceOrigin, int);
    // An unlimited clip has huge sides, so the arithmetic is in doubles.
    double x0 = fmax(0, floor((double)bounds[0] * scale) - origin[0]), y0 = fmax(0, floor((double)bounds[1] * scale) - origin[1]);
    double x1 = fmin(target.width, ceil(((double)bounds[0] + bounds[2]) * scale) - origin[0]);
    double y1 = fmin(target.height, ceil(((double)bounds[1] + bounds[3]) * scale) - origin[1]);
    if (x1 <= x0 || y1 <= y0)
        return false;
    *rect = (MTLScissorRect){x0, y0, x1 - x0, y1 - y0};
    return true;
}
static void draw(const void *filter, const void *layer, void *context, float opacity, void *surface, float scale) {
    if (!surface || !context)
        return;
    @autoreleasepool {
        id<MTLTexture> backdrop = (__bridge id)FIELD(surface, SurfaceTexture, void *), glass;
        Uniforms values;
        attempt();
        if (backdrop && [backdrop conformsToProtocol:@protocol(MTLTexture)] && describe(&values, filter, layer, context, surface, scale,
                                 (simd_float2){backdrop.width, backdrop.height})) {
            PRIVATE(StopEncoders, void, void *)(context);
            if (!FIELD(context, ContextCommandBuffer, void *))
                PRIVATE(StartBuffer, void, void *, uint64_t, const char *)(context, 0, "EncoreGlass");
            id<MTLCommandBuffer> buffer = (__bridge id)FIELD(context, ContextCommandBuffer, void *);
            // Only the damaged part may be drawn. Core Animation sets that as a scissor on an encoder
            // that is gone by now, so the glass itself stays empty everywhere else.
            MTLScissorRect damage;
            if (buffer && damaged(context, surface, scale, backdrop, &damage))
                glass = [EncoreGlassRenderer.shared draw:&values damage:damage over:backdrop buffer:buffer];
            else if (buffer)
                return;
        }
        // Neighbors can share the captured surface, so the glass takes its place only while Core
        // Animation draws this layer. The surface wraps its texture in an image when it is bound.
        void *image = FIELD(surface, SurfaceImage, void *);
        if (glass) {
            FIELD(surface, SurfaceTexture, void *) = (__bridge void *)glass;
            FIELD(surface, SurfaceImage, void *) = NULL;
        }
        float ratio = opacity / scale;
        PRIVATE(BindSurface, void, void *, void *, float)(context, surface, ratio);
        // The surface times the current color, which carries the layer's opacity. The vertices need
        // that color too: whatever was drawn before leaves its own behind.
        uint64_t color = *(uint64_t *)(FIELD(context, ContextState, uint8_t *) + 8);
        FIELD(context, ContextState, uint8_t *)[0x10] = color == 0x3c003c003c003c00 ? 1 : 3;
        PRIVATE(EmitQuads, void, void *, void *, float, const uint64_t *)(context, surface, ratio, &color);
        // Unbinding draws the quads. Flushing them here as well would draw them twice.
        if (symbols[Unbind]) PRIVATE(Unbind, void, void *, void *, int, unsigned)(context, surface, 0, 0);
        else PRIVATE(UnbindImage, void, void *, void *, unsigned)(context, NULL, 0);
        uint8_t *state = FIELD(context, ContextState, uint8_t *);
        state[0x10] = 0;
        state[0x13] = 0;
        if (glass) {
            void *drawn = FIELD(surface, SurfaceImage, void *);
            FIELD(surface, SurfaceTexture, void *) = (__bridge void *)backdrop;
            FIELD(surface, SurfaceImage, void *) = image;
            if (drawn)
                PRIVATE(DeleteImage, void, void *, void *)(context, drawn);
        }
    }
}

static void render(const void *self, const void *filter, const void *layer, void *context, float opacity,
                   void *surface, float scale, bool final, const void *matrix, const void *shape, float *factor) {
    draw(filter, layer, context, opacity, surface, scale);
}
typedef struct { float x, y; } Pair;
static void render15(const void *self, const void *filter, const void *layer, void *context, float opacity,
                     void *surface, float scale, Pair stretch, const void *matrix, const void *shape, float *factor) {
    draw(filter, layer, context, opacity, surface, scale);
}

// The new class is a copy of the blur's table of virtual functions with some of them replaced. The blur's own functions for geometry already grow the
// captured region by inputRadius.
//
// On arm64e each entry is signed with its own address and a hash of the function's name in the class that first declared it. Each has to be known by one of
// these names before anything is installed.
#if __has_feature(ptrauth_calls)
#define TYPES(method) ptrauth_string_discriminator("_ZNK2CA6Render14FilterSubclass" method), ptrauth_string_discriminator("_ZNK2CA3OGL14FilterSubclass" method), \
                      ptrauth_string_discriminator("_ZNK2CA3OGL10BlurFilter" method)
static const uint16_t slotTypes[] = {
    TYPES("8identityEPKNS0_6FilterE"),
    TYPES("12identity_DODEPKNS0_6FilterEPKNS0_5LayerE"),
    TYPES("12identity_ROIEPKNS0_6FilterEPKNS0_5LayerE"),
    TYPES("18empty_opaque_shapeEPKNS0_6FilterEPKNS0_5LayerE"),
    TYPES("21identity_opaque_shapeEPKNS0_6FilterEPKNS0_5LayerE"),
    TYPES("22is_opacity_commutativeEPKNS0_6FilterE"),
    TYPES("3DODEPKNS0_6FilterEPKNS0_5LayerERNS_4RectE"),
    TYPES("12opaque_shapeEPKNS0_6FilterEPKNS0_5LayerERNS_4RectE"),
    TYPES("3ROIEPKNS0_6FilterEPKNS0_5LayerERNS_4RectE"),
    TYPES("13is_ogl_filterEv"),
    TYPES("23can_append_color_matrixERNS0_7ContextE"),
    TYPES("10can_renderEPKNS_6Render6FilterEPKNS2_5LayerERNS0_7ContextERKNS0_6GstateE"),
    TYPES("6renderEPKNS_6Render6FilterEPKNS0_5LayerERNS0_7ContextEfPNS0_7SurfaceEfPKNS_11ColorMatrixE"),
    TYPES("6renderEPKNS_6Render6FilterEPKNS0_5LayerERNS0_7ContextEfPNS0_7SurfaceEfbPKNS_11ColorMatrixEPKNS_5ShapeEPf"),
    TYPES("12filter_flagsEPKNS_6Render6FilterEPKNS0_5LayerE"),
    TYPES("16filter_alignmentERNS0_8RendererEPKNS_6Render6FilterEPKNS0_5LayerE"),
    TYPES("18source_requirementEPKNS_6Render6FilterE"),
    TYPES("13get_edge_infoEPKNS_6Render6FilterEPKNS2_5LayerERNS0_7ContextEPNS_4RectEPNS_4Vec2IfEEPb"),
    TYPES("10get_boundsEPKNS_6Render6FilterEPKNS2_5LayerERNS_4RectE"),
    TYPES("18dirty_scale_factorEv"),
    // iOS 17.7
    TYPES("23can_append_color_matrixEPKNS_6Render6FilterERNS0_7ContextE"),
    // iOS 15
    TYPES("6renderEPKNS_6Render6FilterEPKNS0_5LayerERNS0_7ContextEfPNS0_7SurfaceEfNS_4Vec2IfEEPKNS_11ColorMatrixEPKNS_5ShapeEPf"),
};
#endif

static const void *filterClass(const void *const *base) {
    static void *table[Slots];
    static const void *object[4];
    void *const *original = (void *const *)ptrauth_strip((void *)*base, ptrauth_key_cxx_vtable_pointer);
    const struct { int symbol; void *function; bool needed; } ours[] = {
        {BlurIdentity, (void *)never, true},
        // Glass has to be faded after it is drawn. A blur may just as well start from something faded.
        {BlurCommutes, (void *)never, symbols[BlurCommutes] != NULL},
        {BlurOpaqueShape, (void *)nothingOpaque, true},
        {symbols[BlurAppendMatrix] ? BlurAppendMatrix : BlurAppendMatrix17, (void *)never, true},
        {symbols[BlurRender] ? BlurRender : BlurRender15, symbols[BlurRender] ? (void *)render : (void *)render15, true},
    };
    enum { Ours = sizeof ours / sizeof *ours };
    bool found[Ours] = {false};
    // The table ends where the next one begins, with two words that are zero; it has 17 entries on iOS 15.0 and 20 on iOS 17.
    int count = 0;
    while (count < Slots && original[count]) count++;
    for (int i = 0; i < count; i++) {
        void *plain = ptrauth_strip(original[i], ptrauth_key_function_pointer);
        const void *const was = plain;
        for (int j = 0; j < Ours; j++)
            if (symbols[ours[j].symbol] && was == ptrauth_strip(symbols[ours[j].symbol], ptrauth_key_function_pointer)) {
                plain = ptrauth_strip(ours[j].function, ptrauth_key_function_pointer);
                found[j] = true;
            }
#if __has_feature(ptrauth_calls)
        int type = -1;
        for (size_t j = 0; j < sizeof slotTypes / sizeof *slotTypes && type < 0; j++)
            if (ptrauth_sign_unauthenticated((void *)was, ptrauth_key_function_pointer, ptrauth_blend_discriminator(&original[i], slotTypes[j])) == original[i])
                type = slotTypes[j];
        if (type < 0) {
            note(@"entry %d is not a function it should be", i);
            // One that is not replaced may be left out: nobody calls it, or it ends here.
            if (was != plain) return NULL;
            continue;
        }
        table[i] = ptrauth_sign_unauthenticated(plain, ptrauth_key_function_pointer, ptrauth_blend_discriminator(&table[i], type));
#else
        table[i] = plain;
#endif
    }
    for (int j = 0; j < Ours; j++)
        if (ours[j].needed && !found[j]) {
            note(@"the blur has no function %s", symbolNames[ours[j].symbol]);
            return NULL;
        }
#if __has_feature(ptrauth_calls)
    const uint16_t types[] = {0, ptrauth_string_discriminator("_ZTVN2CA6Render14FilterSubclassE"),
                              ptrauth_string_discriminator("_ZTVN2CA3OGL14FilterSubclassE")};
    for (size_t i = 0; i < sizeof(types) / sizeof(*types) && !object[0]; i++) {
        if (ptrauth_sign_unauthenticated((void *)original, ptrauth_key_cxx_vtable_pointer, types[i]) == *base)
            object[0] = ptrauth_sign_unauthenticated((void *)table, ptrauth_key_cxx_vtable_pointer, types[i]);
        else if (ptrauth_sign_unauthenticated((void *)original, ptrauth_key_cxx_vtable_pointer,
                                              ptrauth_blend_discriminator(base, types[i])) == *base)
            object[0] = ptrauth_sign_unauthenticated((void *)table, ptrauth_key_cxx_vtable_pointer,
                                                     ptrauth_blend_discriminator(&object[0], types[i]));
    }
    if (!object[0]) {
        note(@"the class pointer is signed in an unknown way");
        return NULL;
    }
#else
    object[0] = table;
#endif
    return object;
}

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        const NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
        if (major < 15 || major > 17 || ![NSProcessInfo.processInfo.processName isEqual:@"backboardd"])
            return;
        unlink("/private/var/tmp/encore-glass.log");
        if (!access("/private/var/tmp/encore-no-glass", F_OK))
            return note(@"switched off");
        if (failedBefore())
            return note(@"left out: backboardd ended the last time glass was drawn");
        Dl_info image;
        void *core = dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW);
        void *anchor = core ? dlsym(core, "CACurrentMediaTime") : NULL;
        if (!anchor || !dladdr(ptrauth_strip(anchor, ptrauth_key_function_pointer), &image))
            return note(@"QuartzCore was not found");
        encoreFindSymbols(image.dli_fbase, symbolNames, symbols, SymbolCount);
        bool complete = (symbols[Unbind] || symbols[UnbindImage]) && (symbols[BlurRender] || symbols[BlurRender15]);
        for (int i = 0; i < Required; i++)
            if (!symbols[i]) {
                note(@"missing %s", symbolNames[i]);
                complete = false;
            }
        if (!complete || !layout())
            return note(@"this iOS is not as expected");
        for (int i = 0; i < InputCount; i++)
            inputs[i].key = atom(inputs[i].name);
        faceFill = atom("inputFaceColorMatrixFillColor");
        bleedFill = atom("inputBleedColorMatrixFillColor");
        shadowFill = atom("inputShadowColorMatrixFillColor");
        // The first filter makes Core Animation register its own classes. This one stays alive.
        static uint64_t blur[32];
        PRIVATE(MakeFilter, void, void *, unsigned, void *, void *)(blur, atom("gaussianBlur"), NULL, NULL);
        const void *base = FIELD(blur, FilterClass, const void *);
        const void *glass = base ? filterClass(base) : NULL;
        if (!glass)
            return note(@"the blur filter could not be extended");
        PRIVATE(AddFilter, void, unsigned, const void *)(atom("encoreGlass"), glass);
        note(@"glass filter registered in pid %d", getpid());
        // Clients ask for this before they use the filter. An unknown filter would draw nothing.
        int token;
        if (notify_register_check("dev.px86.encore-lite.glass", &token) == NOTIFY_STATUS_OK) {
            notify_set_state(token, 1);
            notify_post("dev.px86.encore-lite.glass");
        }
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        note(@"Metal device: %@", device.name);
        if (device)
            [EncoreGlassRenderer.shared compile:device];
    }
}
