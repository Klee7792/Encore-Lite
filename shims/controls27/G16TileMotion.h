#pragma once
#include "G16Flex.h"

// Fitted to a 24C64 phone recording. The edit outline follows the grid,
// while the inner plate and its grip follow the drag independently.
typedef struct {
    G16Spring width, height, grab;
} G16TileState;

static inline G16TileState G16TileAtRest(double w, double h) {
    return (G16TileState){{w, 0}, {h, 0}, {0, 0}};
}

static inline double G16TileAxis(double size, double cell, double stride, bool expandable) {
    double end = cell + (expandable ? stride : 0);
    double stop = G16Clamp(size, cell, end);
    double excess = size - stop;
    // At two extra pitches of travel, the largest plate stretches about
    // 27 points and remains anchored at its upper leading corner.
    double limit = .5 * stride;
    double pull = limit * (1 - 1 / (1 + .55 * fabs(excess) / limit));
    // The measured hold spans about 59 pt across one cell and 132–133
    // pt across two. Preserve that proportion at other grid pitches.
    return .936 * stop + copysign(pull, excess);
}

static inline G16Extent G16TileTarget(double width, double height, double cell, double stride, bool tall) {
    if (!isfinite(width + height + cell + stride) || cell < 1 || stride < 1)
        return (G16Extent){0};
    // There is no single-column, two-row variant.
    if (tall && height > cell + stride / 2)
        width = fmax(width, fmin(cell + stride, height));
    double minimum = cell * .68;
    return (G16Extent){fmax(minimum, G16TileAxis(width, cell, stride, true)),
                       fmax(minimum, G16TileAxis(height, cell, stride, tall))};
}

static inline bool G16TileAdvance(G16TileState *s, G16Extent target, bool held, double dt) {
    // Preserve velocity when the grip reverses, the projected size changes
    // or a new gesture catches a tile during release.
    double period = held ? .135 : .329;
    G16Step(&s->width, target.width, dt, period, .96);
    G16Step(&s->height, target.height, dt, period, .96);
    G16Step(&s->grab, held, dt, .20, .84);
    if (fabs(s->width.x - target.width) + fabs(s->height.x - target.height) < .01 &&
        fabs(s->grab.x - held) < .001 && fabs(s->width.v) + fabs(s->height.v) < .12 &&
        fabs(s->grab.v) < .01) {
        *s = G16TileAtRest(target.width, target.height);
        s->grab.x = held;
        return true;
    }
    return false;
}
