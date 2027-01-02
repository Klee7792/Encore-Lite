#pragma once
#include "G16Geometry.h"

// Closed-form damped oscillator. Keeping velocity across retargets lets a
// drag reverse or resume during release, including on a missed display tick.
typedef struct {
    double x, v;
} G16Spring;
// A change of equilibrium contributes an instantaneous velocity, in
// addition to the velocity retained from the previous animation. Apply
// this once per change, never once per frame. The impulse is in seconds.
static inline void G16Retarget(G16Spring *s, double destination, double response, double impulse) {
    if (!isfinite(destination + response + impulse) || response <= 0 || impulse <= 0)
        return;
    double omega = 2 * M_PI / response;
    s->v += (destination - s->x) * omega * omega * impulse;
}

static inline void G16Step(G16Spring *s, double destination, double seconds, double response,
                           double damping) {
    if (!(seconds > 0) || !isfinite(seconds + destination + response + damping) || response <= 0)
        return;
    double w = 2 * M_PI / response, k = G16Clamp(damping, 0, 1) * w;
    double f = sqrt(fmax(0, w * w - k * k)), fade = exp(-k * seconds);
    double a = fade * cos(f * seconds), b = fade * (f > 1e-6 ? sin(f * seconds) / f : seconds);
    double y = s->x - destination, v = s->v;
    s->x = destination + (a + b * k) * y + b * v;
    s->v = (a - b * k) * v - w * w * b * y;
}

typedef enum {
    G16SwitchMotion,
    G16SliderMotion,
    G16SegmentMotion,
    G16TabMotion,
    G16ButtonMotion
} G16MotionKind;
// UIInteractionSpec scaleSpring and movement settings on 24C64.
#define G16_SMALL_TRACK_PERIOD 0.262
#define G16_SMALL_TRACK_DAMPING 0.625
#define G16_SMALL_RETURN_PERIOD 0.4
#define G16_SMALL_RETURN_DAMPING 0.375
#define G16_BIG_TRACK_PERIOD 0.314
#define G16_BIG_TRACK_DAMPING 0.625
#define G16_BIG_RETURN_PERIOD 0.36
#define G16_BIG_RETURN_DAMPING 0.6
#define G16_SMALL_GROWTH 16.0
#define G16_BIG_GROWTH 4.0
#define G16_LOUPE_PERIOD 0.444
#define G16_LOUPE_DAMPING 0.56
#define G16_FOLLOW_PERIOD 0.15
#define G16_FOLLOW_DAMPING 0.86
// During a drag the native slider consumes the first ten points and
// normalizes the remaining translation by its full width. Its visual
// center travels over the shorter interval between the two end stops.
#define G16_SLIDER_SLOP 10.0
static inline double G16SliderTravel(double dx, double width, double thumb) {
    if (!isfinite(dx + width + thumb) || width <= thumb || thumb <= 0)
        return 0;
    return copysign(fmax(0, fabs(dx) - G16_SLIDER_SLOP), dx) * (width - thumb) / width;
}
static inline double G16ControlFraction(double dimension) { return G16Clamp((dimension - 96) / 64., 0, 1); }
static inline double G16Blend(double a, double b, double t) { return a + (b - a) * t; }
typedef struct {
    double width, height;
} G16Extent;
static inline G16Extent G16LiftSize(G16MotionKind kind, double width, double height) {
    // Settled sizes of the lifted lens layers on iOS 27.3.
    switch (kind) {
    case G16SliderMotion:
        return (G16Extent){width * 1.55, height * 1.55};
    case G16SwitchMotion:
        return (G16Extent){width * G16_THUMB_LIFT_WIDTH / G16_THUMB_WIDTH,
                           height * G16_THUMB_LIFT_HEIGHT / G16_THUMB_HEIGHT};
    case G16SegmentMotion:
        return (G16Extent){width + 25, height + 16};
    case G16TabMotion:
        return (G16Extent){width + 16, height + 16};
    case G16ButtonMotion: {
        double d = fmax(width, height);
        double extra = G16Blend(G16_SMALL_GROWTH, G16_BIG_GROWTH, G16ControlFraction(d));
        double factor = d > 0 ? 1 + extra / d : 1;
        return (G16Extent){width * factor, height * factor};
    }
    }
    return (G16Extent){width, height};
}
