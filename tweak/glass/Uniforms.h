// Turns filter inputs and geometry into the shader's uniforms. Shared with the comparison tool.
#pragma once
#include <math.h>
#include <simd/simd.h>
#include <stdbool.h>
#include <string.h>

typedef struct {
    simd_float4 toLayer;
    simd_float2 origin, halfSize;
    simd_float4 toTexture;
    simd_float2 pixel;
    float radius, ovalization;
    float innerAmount, innerRate, outerAmount, outerRate;
    float refraction0, refraction1, refractionOpacity, blurRadius;
    simd_float4 blurOpacity, blurDistance;
    float bleedAmount, bleedRate, bleedRadius, bleedOpacity, bleed0, bleed1;
    simd_float2 bleedDarken;
    float shadowAmount, shadowRate, shadowBlur, shadowSoftness;
    simd_float2 shadowOffset;
    float shadowDistance, shadowOpacity, shadowVibrancy, shadowAlpha, ringOpacity, ringMask;
    simd_float2 ringOffset;
    float ringWidth, ringSoftness;
    simd_float2 lightDirection;
    float lightHeight, lightSpread, lightAmount, lightOffset, lightBias, faceOpacity;
    float fillRadius, fillLighten, fillDarken, fillNormal;
    float aberration, aberrationRate, aberrationOffset, peakLuma;
    simd_float2 aberrationDirection;
    float toneOpacity, tone0, toneRate, toneWhite, clampLimit, opacity;
    simd_float4 face[3], bleed[3], shadow[3];
    uint32_t flags;
    float deepest;
    float rimHeight, rimSpread;
    simd_float4 rim[3];
    float rimAmount, rimCurvature, rimAngle, rimClamp;
    simd_float2 glowCenter;
    float glowRadius, glowAmount, glowWhole, halved; // levels that stand in for iOS 27's smaller capture
    float captured, base, shapePad, shapeRange;
    float radiusLow, spare;
    simd_float4 member[4];
    simd_float4 memberRadius;
    float members, smoothness;
    simd_float2 spare2;
    simd_float4 warp;
    simd_float4 tint[3]; // over the glass and under its rim
    float tintOpacity, spare3[3];
} Uniforms;
_Static_assert(sizeof(Uniforms) == 768, "matches Glass.metal");
enum { PreserveHue = 1, FillEnabled = 2, StrokeLight = 4, ExtendLight = 8, CorrectLight = 16, BlurVaries = 32, Shaped = 64 };

typedef struct {
    double x, y, w, h;
} LayerRect;

typedef struct {
    const char *name;
    double fallback;
    unsigned key;
} Input;
enum {
    InnerAmount, InnerHeight, OuterAmount, OuterHeight, Distance0, Distance1, RefractionOpacity, BlurRadius,
    Blur0, Blur1, Blur2, Blur3, BlurAt0, BlurAt1, BlurAt2, BlurAt3,
    BleedAmount, BleedHeight, BleedRadius, BleedOpacity, BleedAt0, BleedAt1, BleedDarkenBlend,
    BleedWhite, BleedBlack, BleedSaturation,
    ShadowAmount, ShadowHeight, ShadowBlur, ShadowRadius, ShadowX, ShadowY, ShadowDistance, ShadowOpacity,
    ShadowVibrancy, ShadowWhite, ShadowBlack, ShadowSaturation,
    RingOpacity, RingMask, RingOffset, RingWidth, RingBlur,
    LightHeight, LightAngle, LightSpread, LightAmount, LightOffset, LightBias,
    FaceOpacity, FaceWhite, FaceBlack, FaceSaturation, FaceLuma,
    FillRadius, FillLighten, FillDarken, FillNormal,
    Aberration, AberrationHeight, AberrationOffset, AberrationAngle,
    ToneEnabled, ToneWhite, ToneAt0, ToneAt1, Clamp, ClampHue,
    RimAmount, RimHeight, RimSpread, RimCurvature, RimAngle, RimWhite, RimBlack, RimSaturation, RimClamp,
    GlowX, GlowY, GlowRadius, GlowAmount, GlowWhole, FaceFill, ShadowAlpha, Captured, Shape,
    Radius, RadiusLow, Ovalization, InsetX, InsetY,
    Warp1, WarpHeight1, Warp2, WarpHeight2,
    TintOpacity, Tint0, TintLast = Tint0 + 11, // three rows: red, green and blue of what is below, and a constant
    Smoothness, Members, MemberX0, MemberLast = MemberX0 + 19, // x, y, half width, half height, radius of four
    InputCount
};
static Input inputs[InputCount] = {
    [InnerAmount] = {"inputInnerRefractionAmount", -150},
    [InnerHeight] = {"inputInnerRefractionHeight", 60},
    [OuterAmount] = {"inputOuterRefractionAmount", 100},
    [OuterHeight] = {"inputOuterRefractionHeight", 50},
    [Distance0] = {"inputRefractionDistance0", -11},
    [Distance1] = {"inputRefractionDistance1", -3},
    [RefractionOpacity] = {"inputRefractionOpacity", 0},
    [BlurRadius] = {"inputBlurRadius", 30},
    [Blur0] = {"inputBlurOpacity0", 1},
    [Blur1] = {"inputBlurOpacity1", 1},
    [Blur2] = {"inputBlurOpacity2", 1},
    [Blur3] = {"inputBlurOpacity3", 1},
    [BlurAt0] = {"inputBlurDistance0", 0},
    [BlurAt1] = {"inputBlurDistance1", 0},
    [BlurAt2] = {"inputBlurDistance2", 0},
    [BlurAt3] = {"inputBlurDistance3", 0},
    [BleedAmount] = {"inputBleedAmount", 0},
    [BleedHeight] = {"inputBleedHeight", 1},
    [BleedRadius] = {"inputBleedBlurRadius", 0},
    [BleedOpacity] = {"inputBleedOpacity", 0},
    [BleedAt0] = {"inputBleedDistance0", 0},
    [BleedAt1] = {"inputBleedDistance1", 0},
    [BleedDarkenBlend] = {"inputBleedDarkenBlend", 0},
    [BleedWhite] = {"inputBleedColorMatrixWhite", 1},
    [BleedBlack] = {"inputBleedColorMatrixBlack", 0},
    [BleedSaturation] = {"inputBleedColorMatrixSaturation", 1},
    [ShadowAmount] = {"inputShadowAmount", 0},
    [ShadowHeight] = {"inputShadowHeight", 0},
    [ShadowBlur] = {"inputShadowBlurRadius", 0},
    [ShadowRadius] = {"inputShadowRadius", 25},
    [ShadowX] = {"inputEncoreShadowX", 0},
    [ShadowY] = {"inputEncoreShadowY", 0},
    [ShadowDistance] = {"inputShadowDistanceOffset", 0},
    [ShadowOpacity] = {"inputShadowOpacity", 0},
    [ShadowVibrancy] = {"inputShadowVibrancyContribution", 0},
    [ShadowWhite] = {"inputShadowColorMatrixWhite", 1},
    [ShadowBlack] = {"inputShadowColorMatrixBlack", 0},
    [ShadowSaturation] = {"inputShadowColorMatrixSaturation", 1},
    [RingOpacity] = {"inputRingShadowOpacity", 0},
    [RingMask] = {"inputRingShadowMask", 1},
    [RingOffset] = {"inputRingShadowOffset", 0},
    [RingWidth] = {"inputRingShadowStrokeWidth", 0},
    [RingBlur] = {"inputRingShadowBlurRadius", 0},
    [LightHeight] = {"inputKeyFillHighlightHeight", 0},
    [LightAngle] = {"inputKeyFillHighlightAngle", 0},
    [LightSpread] = {"inputKeyFillHighlightSpreadSDR", 0},
    [LightAmount] = {"inputKeyFillHighlightAmount", 0},
    [LightOffset] = {"inputKeyFillHighlightEffectOffset", 0},
    [LightBias] = {"inputKeyFillHighlightColorBias", 0},
    [FaceOpacity] = {"inputFaceOpacity", 0},
    [FaceWhite] = {"inputFaceColorMatrixWhite", 1},
    [FaceBlack] = {"inputFaceColorMatrixBlack", 0},
    [FaceSaturation] = {"inputFaceColorMatrixSaturation", 1},
    [FaceLuma] = {"inputFaceColorMatrixMaxLumaSDR", 1},
    [FillRadius] = {"inputBlurFillBlurRadius", 0},
    [FillLighten] = {"inputBlurFillLightenOpacity", 0},
    [FillDarken] = {"inputBlurFillDarkenOpacity", 0},
    [FillNormal] = {"inputBlurFillNormalOpacity", 0},
    [Aberration] = {"inputAberrationAmount", 0},
    [AberrationHeight] = {"inputAberrationHeight", 20},
    [AberrationOffset] = {"inputAberrationOffset", 0},
    [AberrationAngle] = {"inputAberrationAngle", 0},
    [ToneEnabled] = {"inputSDRHoldingToneEnabled", 0},
    [ToneWhite] = {"inputSDRHoldingToneWhite", 1},
    [ToneAt0] = {"inputSDRGradientDistance0", 0},
    [ToneAt1] = {"inputSDRGradientDistance1", 0},
    [Clamp] = {"inputClamp", 1},
    [ClampHue] = {"inputClampPreserveHue", 0},
    [RimAmount] = {"inputEncoreRimAmount", 0},
    [RimHeight] = {"inputEncoreRimHeight", 1},
    [RimSpread] = {"inputEncoreRimSpread", 1.5708},
    [RimCurvature] = {"inputEncoreRimCurvature", .75},
    [RimAngle] = {"inputEncoreRimAngle", 0},
    [RimWhite] = {"inputEncoreRimWhite", 1.2},
    [RimBlack] = {"inputEncoreRimBlack", .2},
    [RimSaturation] = {"inputEncoreRimSaturation", 1.3333333},
    [RimClamp] = {"inputEncoreRimClamp", 1.2},
    [GlowX] = {"inputEncoreGlowX", 0},
    [GlowY] = {"inputEncoreGlowY", 0},
    [GlowRadius] = {"inputEncoreGlowRadius", 80},
    [GlowAmount] = {"inputEncoreGlowAmount", 0},
    [GlowWhole] = {"inputEncoreGlowWhole", 0},
    [FaceFill] = {"inputEncoreFaceFill", 0},
    [ShadowAlpha] = {"inputEncoreShadowAlpha", 0},
    [Shape] = {"inputEncoreShape", 0},
    [Captured] = {"inputEncoreCaptured", 1},
    [Radius] = {"inputEncoreRadius", 0},
    [RadiusLow] = {"inputEncoreRadiusLow", 0}, // 0: like the others
    [Ovalization] = {"inputEncoreOvalization", 0},
    [InsetX] = {"inputEncoreInsetX", 0},
    [InsetY] = {"inputEncoreInsetY", 0},
    [Warp1] = {"inputEncoreWarp1", 0},
    [WarpHeight1] = {"inputEncoreWarpHeight1", 0},
    [Warp2] = {"inputEncoreWarp2", 0},
    [WarpHeight2] = {"inputEncoreWarpHeight2", 0},
    [TintOpacity] = {"inputEncoreTintOpacity", 0},
    [Tint0 + 0] = {"inputEncoreTint0", 0},
    [Tint0 + 1] = {"inputEncoreTint1", 0},
    [Tint0 + 2] = {"inputEncoreTint2", 0},
    [Tint0 + 3] = {"inputEncoreTint3", 0},
    [Tint0 + 4] = {"inputEncoreTint4", 0},
    [Tint0 + 5] = {"inputEncoreTint5", 0},
    [Tint0 + 6] = {"inputEncoreTint6", 0},
    [Tint0 + 7] = {"inputEncoreTint7", 0},
    [Tint0 + 8] = {"inputEncoreTint8", 0},
    [Tint0 + 9] = {"inputEncoreTint9", 0},
    [Tint0 + 10] = {"inputEncoreTint10", 0},
    [Tint0 + 11] = {"inputEncoreTint11", 0},
    [Smoothness] = {"inputEncoreSmoothness", 12},
    [Members] = {"inputEncoreMembers", 0},
    [MemberX0 + 0] = {"inputEncoreM0X", 0},
    [MemberX0 + 1] = {"inputEncoreM0Y", 0},
    [MemberX0 + 2] = {"inputEncoreM0W", 0},
    [MemberX0 + 3] = {"inputEncoreM0H", 0},
    [MemberX0 + 4] = {"inputEncoreM0R", 0},
    [MemberX0 + 5] = {"inputEncoreM1X", 0},
    [MemberX0 + 6] = {"inputEncoreM1Y", 0},
    [MemberX0 + 7] = {"inputEncoreM1W", 0},
    [MemberX0 + 8] = {"inputEncoreM1H", 0},
    [MemberX0 + 9] = {"inputEncoreM1R", 0},
    [MemberX0 + 10] = {"inputEncoreM2X", 0},
    [MemberX0 + 11] = {"inputEncoreM2Y", 0},
    [MemberX0 + 12] = {"inputEncoreM2W", 0},
    [MemberX0 + 13] = {"inputEncoreM2H", 0},
    [MemberX0 + 14] = {"inputEncoreM2R", 0},
    [MemberX0 + 15] = {"inputEncoreM3X", 0},
    [MemberX0 + 16] = {"inputEncoreM3Y", 0},
    [MemberX0 + 17] = {"inputEncoreM3W", 0},
    [MemberX0 + 18] = {"inputEncoreM3H", 0},
    [MemberX0 + 19] = {"inputEncoreM3R", 0},
};
// White, black and saturation in Rec. 709 YCbCr, then a fill composited on top.
static void colors(simd_float4 rows[3], float white, float black, float saturation, const float fill[4]) {
    const float r = .2126f, g = .7152f, b = .0722f;
    const simd_float3 luma = {r, g, b};
    float keep = 1 - fill[3];
    for (int i = 0; i < 3; i++) {
        simd_float3 unit = {i == 0, i == 1, i == 2};
        simd_float3 row = saturation * (unit - luma) + (white - black) * luma;
        rows[i] = simd_make_float4(row * keep, black * keep + fill[i]);
    }
}
static float clamp01(float x) { return fminf(1, fmaxf(0, x)); }

// `m` maps layer points to device points (row vectors). `scale` is the surface's pixels per device
// unit and `origin` its first pixel.
static bool uniforms(Uniforms *u, const float *v, const float colorFills[3][4], LayerRect bounds, const double *m,
                     const int *origin, float scale, simd_float2 size) {
    // White over the face and black under it have their own inputs, so callers need no color objects.
    float fills[3][4];
    memcpy(fills, colorFills, sizeof(fills));
    if (v[FaceFill])
        for (int i = 0; i < 4; i++)
            fills[0][i] = i == 3 ? fabsf(v[FaceFill]) : fmaxf(v[FaceFill], 0);
    if (v[ShadowAlpha])
        fills[2][3] = v[ShadowAlpha];
    bounds.x += v[InsetX];
    bounds.y += v[InsetY];
    bounds.w -= 2 * v[InsetX];
    bounds.h -= 2 * v[InsetY];
    double a = m[0], b = m[1], c = m[4], d = m[5], tx = m[12], ty = m[13], det = a * d - b * c;
    if (bounds.w <= 0 || bounds.h <= 0 || fabs(det) < 1e-9 || scale <= 0)
        return false;
    double cx = bounds.x + bounds.w / 2, cy = bounds.y + bounds.h / 2;
    double dx = origin[0] / scale - tx, dy = origin[1] / scale - ty;
    float s = (float)sqrt(fabs(det)) * scale;

    memset(u, 0, sizeof(*u));
    u->toLayer = (simd_float4){d / det / scale, -b / det / scale, -c / det / scale, a / det / scale};
    u->origin = (simd_float2){(d * dx - c * dy) / det - cx, (a * dy - b * dx) / det - cy};
    u->halfSize = (simd_float2){bounds.w / 2, bounds.h / 2};
    u->toTexture = (simd_float4){a * scale / size.x, b * scale / size.y, c * scale / size.x, d * scale / size.y};
    u->pixel = 1 / size;
    u->radius = fminf(v[Radius], (float)fmin(bounds.w, bounds.h) / 2);
    u->radiusLow = v[RadiusLow] > 0 ? fminf(v[RadiusLow], (float)fmin(bounds.w, bounds.h) / 2) : u->radius;
    u->ovalization = v[Ovalization];
    u->warp = (simd_float4){v[Warp1], v[WarpHeight1] > 0 ? 1 / v[WarpHeight1] : 1e6f, v[Warp2], v[WarpHeight2] > 0 ? 1 / v[WarpHeight2] : 1e6f};
    u->members = fminf(v[Members], 4);
    u->smoothness = v[Smoothness];
    for (int i = 0; i < 4; i++) {
        const float *m = v + MemberX0 + 5 * i;
        u->member[i] = (simd_float4){m[0], m[1], m[2], m[3]};
        u->memberRadius[i] = m[4] < 0 ? -1 : fminf(m[4], fminf(m[2], m[3]));
    }

    u->innerAmount = v[InnerAmount];
    u->innerRate = v[InnerHeight] ? 1 / v[InnerHeight] : 1e6f;
    u->outerAmount = v[OuterAmount];
    u->outerRate = v[OuterHeight] ? 1 / v[OuterHeight] : 1e6f;
    u->refraction0 = v[Distance0];
    u->refraction1 = v[Distance1];
    u->refractionOpacity = clamp01(v[RefractionOpacity]);
    u->blurRadius = 1.6f * s * v[BlurRadius];
    u->blurOpacity = (simd_float4){v[Blur0], v[Blur0] - v[Blur1], v[Blur1] - v[Blur2], v[Blur2] - v[Blur3]};
    u->blurDistance = (simd_float4){v[BlurAt0], v[BlurAt1], v[BlurAt2], v[BlurAt3]};
    if (v[BlurRadius] && simd_any(u->blurOpacity.yzw != 0))
        u->flags |= BlurVaries;

    u->bleedAmount = v[BleedAmount];
    u->bleedRate = v[BleedHeight] ? 1 / v[BleedHeight] : 1e6f;
    u->bleedRadius = 1.6f * s * v[BleedRadius];
    u->bleedOpacity = clamp01(v[BleedOpacity]);
    u->bleed0 = v[BleedAt0];
    u->bleed1 = v[BleedAt1];
    u->bleedDarken = v[BleedDarkenBlend] ? (simd_float2){1, 0} : (simd_float2){-1, 1};

    u->shadowAmount = v[ShadowAmount];
    u->shadowRate = v[ShadowHeight] ? 1 / v[ShadowHeight] : 1e6f;
    u->shadowBlur = 1.6f * s * v[ShadowBlur];
    u->shadowSoftness = v[ShadowRadius] ? 1 / v[ShadowRadius] : 1e4f;
    u->shadowOffset = (simd_float2){v[ShadowX], v[ShadowY]};
    u->shadowDistance = v[ShadowDistance];
    u->shadowOpacity = clamp01(v[ShadowOpacity]);
    u->shadowVibrancy = v[ShadowVibrancy];
    u->shadowAlpha = fills[2][3];
    u->ringOpacity = clamp01(v[RingOpacity]);
    u->ringMask = v[RingMask];
    u->ringOffset = (simd_float2){0, v[RingOffset]};
    u->ringWidth = v[RingWidth];
    u->ringSoftness = v[RingBlur];

    u->lightHeight = v[LightHeight];
    u->lightDirection = (simd_float2){sinf(v[LightAngle]), -cosf(v[LightAngle])};
    u->lightSpread = cosf(v[LightSpread]);
    u->lightAmount = v[LightAmount] ? 1 / v[LightAmount] - 2 : 1e4f;
    if (!v[LightAmount])
        u->lightHeight = 0;
    u->lightOffset = v[LightOffset];
    u->lightBias = v[LightBias];
    if (v[LightOffset] < 0)
        u->flags |= ExtendLight;
    if (v[LightOffset] < 0 && fabsf(v[LightHeight] + v[LightOffset]) < 1e-3f)
        u->flags |= StrokeLight;
    if (v[LightBias])
        u->flags |= CorrectLight;

    u->tintOpacity = clamp01(v[TintOpacity]);
    for (int i = 0; i < 3; i++)
        u->tint[i] = (simd_float4){v[Tint0 + 4 * i], v[Tint0 + 4 * i + 1], v[Tint0 + 4 * i + 2], v[Tint0 + 4 * i + 3]};
    u->faceOpacity = v[FaceOpacity];
    u->peakLuma = 1 - clamp01(v[FaceLuma]);
    float lighten = clamp01(v[FillLighten]), darken = clamp01(v[FillDarken]), total = lighten + darken;
    if (total > 1) {
        lighten /= total;
        darken /= total;
    }
    u->fillRadius = 1.6f * s * v[FillRadius];
    u->fillLighten = lighten;
    u->fillDarken = darken;
    u->fillNormal = clamp01(v[FillNormal]);
    if (lighten > 0 || darken > 0 || u->fillNormal > 0)
        u->flags |= FillEnabled;

    u->aberration = v[Aberration];
    u->aberrationRate = v[AberrationHeight] ? 1 / v[AberrationHeight] : 1e6f;
    u->aberrationOffset = v[AberrationOffset];
    u->aberrationDirection = (simd_float2){cosf(v[AberrationAngle]), sinf(v[AberrationAngle])};
    u->toneOpacity = v[ToneEnabled] ? 1 : 0;
    u->tone0 = v[ToneAt0];
    float span = v[ToneAt1] - v[ToneAt0];
    u->toneRate = fabsf(span) < 1e-4f ? 1e4f : 1 / span;
    u->toneWhite = v[ToneWhite];
    u->clampLimit = v[Clamp] ? fminf(v[Clamp], 1) : 1;
    if (v[ClampHue])
        u->flags |= PreserveHue;
    u->opacity = 1;
    // The pyramid is sized from the widest radius and never has more than 7 levels. macOS 27.0 stops one
    // level earlier than iOS 27.3, so a comparison on a Mac differs for surfaces with a wide fill
    // and no bleed: sheets and small bar buttons. Those were checked against the iOS machine.
    float widest = fmaxf(fmaxf(v[BlurRadius], u->flags & FillEnabled ? v[FillRadius] : 0),
                         fmaxf(u->bleedOpacity > 0 ? v[BleedRadius] : 0, u->shadowOpacity > 0 ? v[ShadowBlur] : 0));
    float captured = fminf(1, fmaxf(.125f, v[Captured])), shift = log2f(1 / captured);
    float levels = widest > 0 ? fmaxf(1, ceilf(log2f(widest * s * captured / 2))) : 0;
    u->halved = roundf(shift);
    // A full scale capture is halved before anything else happens. `captured` then includes that.
    if (widest > 0 && shift < .5f) {
        captured /= 2;
        shift++;
    }
    u->captured = captured;
    u->base = shift;
    u->deepest = fminf(fminf(levels + 1, 6) + shift - (v[Captured] >= 1 && widest > 0), floorf(log2f(fmaxf(size.x, size.y))));
    colors(u->face, v[FaceWhite], v[FaceBlack], v[FaceSaturation], fills[0]);
    colors(u->bleed, v[BleedWhite], v[BleedBlack], v[BleedSaturation], fills[1]);
    colors(u->shadow, v[ShadowWhite], v[ShadowBlack], v[ShadowSaturation], fills[2]);
    static const float none[4] = {0};
    u->rimAmount = v[RimHeight] > 0 ? clamp01(v[RimAmount]) : 0;
    u->rimHeight = v[RimHeight];
    u->rimSpread = v[RimSpread];
    u->rimCurvature = v[RimCurvature];
    u->rimAngle = v[RimAngle];
    u->rimClamp = v[RimClamp];
    u->glowCenter = (simd_float2){v[GlowX], v[GlowY]};
    u->glowRadius = v[GlowRadius];
    u->glowAmount = fmin(fmax(v[GlowAmount], 0), 4); // a button in a tile is lit by both
    u->glowWhole = clamp01(v[GlowWhole]);
    // iOS 27.3 draws the rim brighter than its colour matrix says: 16% on small glass, 5.5% on
    // glass large enough for the widest spread. Measured on the Dock, bars, menus and alerts.
    float wide = clamp01((v[RimSpread] - 1.3963f) / .1745f), gain = 1.16f - .105f * wide;
    colors(u->rim, v[RimWhite] * gain, v[RimBlack] * gain, v[RimSaturation] * gain, none);
    return true;
}
