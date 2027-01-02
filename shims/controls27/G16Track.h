#pragma once
#include "G16Flex.h"

// Geometry of the fluid slider at the current presentation value.
// x and y are center offsets, width and height are the new track bounds.
// Measure in points before converting to the legacy layer's scale factors.
static inline G16Rect G16TrackBounds(double length, double width, double stretch, double displacement,
                                     bool vertical, bool rtl) {
#ifdef __clang__
#pragma clang fp contract(off)
#endif
    G16Rect base = {0, 0, vertical ? width : length, vertical ? length : width};
    if (!isfinite(length + width + stretch + displacement) || stretch < 1 || length < 1 ||
        width <= G16_TRACK_MIN_SQUISH)
        return base;
    // A normalized endpoint converted back to points can be a few ulps
    // outside its range. Only limit actual overshoot from a retarget.
    double distance = fabs(displacement) > stretch + 1e-10 ? copysign(stretch, displacement) : displacement;
    double narrow = fmin(width * G16_TRACK_SQUISH, width - G16_TRACK_MIN_SQUISH);
    double fraction = fabs(distance / stretch);
    double along = length + fabs(distance) * (1 - G16_TRACK_DRIFT);
    double across = width * (1 - fraction) + narrow * fraction;
    double shift = distance * (.5 + G16_TRACK_DRIFT);
    return vertical ? (G16Rect){0, -shift, across, along} : (G16Rect){rtl ? -shift : shift, 0, along, across};
}

// Normalize the excess travel before compressing it. The two input
// drivers on 24B156 share the same 0.55 resistance coefficient.
static inline double G16TrackExcursion(double value, double length, double stretch) {
    if (!isfinite(value + length + stretch) || length <= 0 || stretch < 1)
        return 0;
    double stop = G16Clamp(value, 0, 1);
    if (value == stop)
        return 0;
    double limit = copysign(stretch / length, value - stop);
    double normalized = (value - stop) / limit;
    return length * limit * (1 - 1 / (1 + G16_TRACK_RESISTANCE * normalized));
}

static inline double G16TrackRange(double length, double width, double scale, bool hud) {
    if (!isfinite(length + width + scale) || length <= 0 || width <= G16_TRACK_MIN_SQUISH || scale < 1)
        return 0;
    if (hud) {
        bool compact = width <= fmax(G16_HUD_P2_WIDTH, G16_HUD_L2_HEIGHT);
        return round(length * (compact ? G16_HUD_COMPACT_STRETCH : G16_HUD_INTERACTING_STRETCH) * scale) /
               scale;
    }
    double limit = fmin(G16_TRACK_STRETCH, floor(length * G16_TRACK_LENGTH_LIMIT * scale) / scale);
    // A tile in the grid is two cells and the gap between them long. It stretches over three quarters of the gap
    // to its neighbor and never touches it. An expanded slider stands alone.
    double gap = length - 2 * width;
    if (gap > 0 && gap < width / 2)
        limit = fmin(limit, floor(gap * G16_TRACK_GRID_LIMIT * scale) / scale);
    return limit;
}

// The discrete driver has a minimum visual press duration. Keep the time
// of release on the same clock as the animation so rapid reversals do not
// leave a queued callback that could release a newer press.
typedef struct {
    G16Spring offset;
    double target, stamp, earliest, release;
    int direction;
} G16KeySpring;

static inline G16Spring G16KeySample(G16KeySpring key, double time) {
    double until = key.release > 0 ? fmin(time, key.release) : time;
    G16Step(&key.offset, key.target, until - key.stamp, G16_TRACK_KEY_RESPONSE, G16_TRACK_KEY_DAMPING);
    if (key.release > 0)
        G16Step(&key.offset, 0, time - until, G16_TRACK_KEY_SETTLE_RESPONSE, G16_TRACK_KEY_SETTLE_DAMPING);
    return key.offset;
}

static inline bool G16KeyChange(G16KeySpring *key, double time, bool vertical, int direction, bool down) {
    if (!isfinite(time) || time < key->stamp || (direction != -1 && direction != 1))
        return false;
    if (!down) {
        if (key->direction != direction)
            return false;
        key->direction = 0;
        key->release = fmax(time, key->earliest);
        return true;
    }
    if (key->direction == direction)
        return false;
    key->offset = G16KeySample(*key, time);
    key->stamp = time;
    key->direction = direction;
    key->release = 0;
    key->earliest = time + G16_TRACK_KEY_MIN_DURATION;
    double up = vertical ? G16_TRACK_KEY_UP_VERTICAL : G16_TRACK_KEY_UP_HORIZONTAL;
    double low = vertical ? G16_TRACK_KEY_DOWN_VERTICAL : G16_TRACK_KEY_DOWN_HORIZONTAL;
    key->target = (direction > 0 ? up : low) - 1;
    return true;
}
