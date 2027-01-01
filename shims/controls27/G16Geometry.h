#pragma once
#include <math.h>
#include "G16Metrics.h"
#include "G16Material.h"

typedef struct {
    double x, y, width, height;
} G16Rect;
typedef struct {
    double x, y;
} G16Point;
static inline double G16Clamp(double value, double low, double high) { return fmax(low, fmin(high, value)); }

typedef struct {
    double edge, gap;
} G16Grid;
static inline G16Grid G16CenterGrid(double contentWidth, double scale) {
    if (!isfinite(contentWidth + scale) || scale < 1 || contentWidth < 200 || contentWidth > 500)
        return (G16Grid){0};
    double columns = G16_GRID_COLUMNS, gaps = columns - 1;
    double edge = round(contentWidth / (columns + gaps * G16_GRID_RATIO));
    double gap = floor((contentWidth - columns * edge) / gaps * scale) / scale;
    return (G16Grid){edge, gap};
}

// The 27 pod rounds each intermediate size to the display grid. The small
// buttons share the last slot only when there are more than four items.
static inline G16Rect G16PodItem(double width, double height, double scale, int count, int index, bool rtl) {
    if (!isfinite(width + height + scale) || scale <= 0 || count < 1 || count > 7 || index < 0 ||
        index >= count)
        return (G16Rect){0};
    double edge = fmin(width, height);
    double diameter = round((edge + edge * G16_POD_ADJUST - G16_POD_PADDING) * G16_POD_HALF * scale) / scale;
    if (diameter <= 0)
        return (G16Rect){0};
    double gap = round((edge - 2 * diameter) / G16_POD_GAPS * scale) / scale;
    double origin = gap, step = diameter + gap;
    if (count > 4 && index >= 3) {
        index -= 3;
        origin = round((diameter + 2 * gap) * scale) / scale;
        step = round(diameter * G16_POD_STRIDE * scale) / scale;
        diameter = round(diameter * G16_POD_MINI * scale) / scale;
    }
    double x = origin + (index % 2) * step;
    return (G16Rect){rtl ? width - (x + diameter) : x, origin + (index / 2) * step, diameter, diameter};
}

static inline G16Rect G16TabRect(double width, double height, double bottom, int count) {
    double available = fmax(0, width);
    double margin = G16Clamp((available - count * 48.) * 0.5, G16_TAB_MIN_EDGE, G16_TAB_MARGIN);
    double w = G16Clamp(available - 2 * margin, 0, 600);
    double gap = bottom >= 20 ? G16_PHONE_TAB_BOTTOM : (height >= 58 ? 4 : 0);
    double h = G16Clamp(height - gap, 0, G16_TAB_HEIGHT);
    return (G16Rect){(available - w) * 0.5, fmax(0, height - h - gap), w, h};
}

// Position the capsule and the native controls from the same slot centers.
// Four-item and five-item phone captures have different end insets.
static inline double G16TabPadding(double width, int count) {
    double requested = count == 4 ? G16_PHONE_FOUR_TAB_END_PADDING : G16_PHONE_TAB_END_PADDING;
    return fmin(requested, fmax(0, (width - count * 44) * 0.5));
}
static inline G16Rect G16TabLens(G16Rect content, int count, int index) {
    if (count < 1 || index < 0 || index >= count)
        return (G16Rect){0};
    double pad = G16TabPadding(content.width, count);
    double slot = (content.width - 2 * pad) / count;
    return (G16Rect){content.x + index * slot, content.y, slot + 2 * pad, content.height};
}
static inline double G16ElasticPosition(double x, double lo, double hi, double range) {
    double limit = G16Clamp(x, lo, hi), displacement = (x - limit) * G16_THUMB_RESISTANCE;
    return limit + (range > 0 ? displacement * range / (fabs(displacement) + range) : 0);
}

static inline G16Rect G16DockRect(double width, double height) {
    double m = G16_PHONE_DOCK_MARGIN, h = fmin(G16_PHONE_DOCK_HEIGHT, fmax(0, height - m));
    return (G16Rect){m, fmax(0, height - h - m), fmax(0, width - 2 * m), h};
}

// Inverse optical mapping. The samples near the rim bend toward the interior,
// and the middle stays undistorted. Source coordinates are normalized by the caller.
static inline G16Point G16Sample(double x, double y, double w, double h, double radius, double displacement,
                                 bool clear) {
    double halfWidth = w / 2, halfHeight = h / 2;
    double r = G16Clamp(radius, 0.5, fmin(halfWidth, halfHeight));
    double dx = x - halfWidth, dy = y - halfHeight;
    double qx = fabs(dx) - (halfWidth - r), qy = fabs(dy) - (halfHeight - r);
    double nx = fmax(qx, 0), ny = fmax(qy, 0);
    double length = hypot(nx, ny);
    double depth = r - length - fmin(0, fmax(qx, qy));
    G16Material material = G16Recipe(r, clear, false);
    double bevel = material.height;
    if (depth >= bevel || length < 1e-6)
        return (G16Point){x, y};
    double t = G16Clamp(1 - depth / bevel, 0, 1);
    // Approximate Snell refraction at a curved glass-air interface.
    double angle = asin(0.965 * t);
    double travel = fmin(-material.amount, displacement) * tan(angle - asin(sin(angle) / 1.5));
    double ratio = travel / length;
    return (G16Point){G16Clamp(x - copysign(nx * ratio, dx), 0, w),
                      G16Clamp(y - copysign(ny * ratio, dy), 0, h)};
}

// Vertical half-section through the blended end of a shrinking field and
// the circular cancel button. x runs from the field's end-cap center to
// the cancel center. Smooth union of two signed distances, clipped to the
// original bar height. At the target gap the neck reaches zero.
static inline double G16BridgeHeight(double x, double separation, double r, double gap) {
    if (r <= 0)
        return 0;
    if (x <= 0 || x >= separation)
        return r;
    double plane = separation / 2, d = fmin(x, separation - x);
    double k = 2 * fmax(0, gap);
    if (k <= 0 || separation >= 2 * r + gap)
        return sqrt(fmax(0, r * r - d * d));
    if (separation == 0 || fabs(x - plane) >= k / 2 + r)
        return sqrt(fmax(0, r * r - d * d));
    double lo = sqrt(fmax(0, r * r - d * d)), hi = r;
    for (int i = 0; i < 12; ++i) {
        double y = (hi + lo) / 2;
        double a = hypot(x, y) - r, b = hypot(separation - x, y) - r;
        double t = fmax(0, 1 - fabs(a - b) / k);
        double field = fmin(a, b) - k * t * t * 0.25;
        if (field < 0)
            lo = y;
        else
            hi = y;
    }
    return (hi + lo) * 0.5;
}
