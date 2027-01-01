// A distance field that replaces the rounded rectangle of a glass surface. SpringBoard writes it,
// the filter in backboardd reads it once and keeps the texture.
#pragma once
#include <stdint.h>

#define G16_SHAPE_PATH "/var/tmp/dev.px86.encore-lite.controls.shape-%u"
#define G16_SHAPE_MAGIC 0x53363147u
enum { G16ShapeLimit = 2048 };
typedef struct {
    uint32_t magic, width, height;
    float pad;   // points the image extends past the surface on each side
    float range; // points of distance at the largest value
} G16ShapeHeader; // int16_t pixels follow, negative inside
