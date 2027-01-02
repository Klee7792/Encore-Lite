#pragma once
#include <stdbool.h>
#include <math.h>

typedef struct {
    double blur, saturation, white, black, rim, spread, amount, height;
    double fillBlur, lighten, darken, maxLumaSDR, highlightHeight, highlightBias, highlightAngle, blurOpacity;
} G16Material;
// Numeric inputs read from UIGlassEffect on the iPhone Simulator (24A94232).
// The regular fill uses separate Float and CGFloat rounding operations.
// The 16 compositor consumes this recipe through the approximations below.
static inline G16Material G16Recipe(double radius, bool clear, bool dark) {
    float blurT = (float)fmin(1, fmax(0, (radius - 32) / 48));
    float luminanceT = (float)(1 - fmin(1, fmax(0, (radius - 32) / 20)));
    volatile float increment = luminanceT * (0.6f - 0.35f);
    float luma = dark ? 0.35f + increment : 0.94f;
    return (G16Material){clear ? 0.75 : 5,
                         clear  ? 1.06f
                         : dark ? 1.3f
                                : 1.2f,
                         clear  ? 1.08f
                         : dark ? 1.125f
                                : 1.03f,
                         clear || dark ? 0.125f : 0.4f,
                         0.4,
                         clear || dark ? 5 * M_PI / 12 : 1.6755160819145565,
                         -fmin(60, clear ? 1.3 * radius : radius),
                         fmin(20, clear ? 0.72 * radius : radius / 2),
                         clear ? 0 : 8,
                         clear || dark ? 0 : 0.9f,
                         !clear && dark ? 0.9f : 0,
                         clear ? 1 : luma,
                         8.0 / 15.0,
                         -0.3,
                         M_PI / 2,
                         clear ? 1 : (float)(0.8 * blurT)};
}

// Approximate the two blur passes by matching their combined variance. The
// legacy compositor can do the affine part of the face transform directly.
static inline double G16EffectiveBlur(G16Material m) {
    return hypot(m.blur * sqrt(m.blurOpacity), m.fillBlur * sqrt(m.lighten + m.darken));
}
typedef struct CAColorMatrix {
    float v[20];
} G16Matrix;
static inline G16Matrix G16FaceMatrix(G16Material m, double strength) {
    double bias = m.black * strength;
    double slope = 1 + (m.white - m.black - 1) * strength;
    // Blend down peaks while preserving neutral shadows in the dark recipe.
    if (m.darken > 0)
        slope -= (m.white - m.maxLumaSDR) * m.darken * strength;
    float k = (float)slope, b = (float)bias;
    return (G16Matrix){{k, 0, 0, 0, b, 0, k, 0, 0, b, 0, 0, k, 0, b, 0, 0, 0, 1, 0}};
}
