// Liquid Glass background for the compositor of iOS 15 to 17.
//
// One pass over the captured backdrop. The mip chain of a copy of the backdrop supplies every
// blur. The shape is an analytic distance field in layer points, so refraction, highlights and
// coverage stay sharp under any transform. Uniforms.h lists the inputs.
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 toLayer;       // columns of the pixel -> layer matrix
    float2 origin;        // layer position of pixel (0, 0), relative to the layer's center
    float2 halfSize;      // points
    float4 toTexture;     // columns of the layer -> texture coordinate matrix
    float2 pixel;         // 1 / texture size
    float radius, ovalization;

    float innerAmount, innerRate, outerAmount, outerRate;
    float refraction0, refraction1, refractionOpacity, blurRadius;
    float4 blurOpacity;   // opacity 0, then the three successive drops
    float4 blurDistance;

    float bleedAmount, bleedRate, bleedRadius, bleedOpacity;
    float bleed0, bleed1;
    float2 bleedDarken;

    float shadowAmount, shadowRate, shadowBlur, shadowSoftness;
    float2 shadowOffset;
    float shadowDistance, shadowOpacity;
    float shadowVibrancy, shadowAlpha, ringOpacity, ringMask;
    float2 ringOffset;
    float ringWidth, ringSoftness;

    float2 lightDirection;
    float lightHeight, lightSpread;
    float lightAmount, lightOffset, lightBias, faceOpacity;

    float fillRadius, fillLighten, fillDarken, fillNormal;
    float aberration, aberrationRate, aberrationOffset, peakLuma;
    float2 aberrationDirection;
    float toneOpacity, tone0;
    float toneRate, toneWhite, clampLimit, opacity;
    float4 face[3], bleed[3], shadow[3];
    uint flags;
    float deepest;        // last level of the blur pyramid
    float rimHeight, rimSpread;
    float4 rim[3];        // colour matrix of the highlight layer above the glass
    float rimAmount, rimCurvature, rimAngle, rimClamp;
    float2 glowCenter;    // points from the layer's center
    float glowRadius, glowAmount;
    float glowWhole, halved;
    float captured, base; // scale of iOS 27's capture, first level it can show
    float shapePad, shapeRange;
    float radiusLow, spare;
    float4 member[4];     // center and half size of shapes that share this layer
    float4 memberRadius;
    float members, smoothness;
    float2 spare2;
    float4 warp;          // a second and third bevel: amount, 1 / height, twice
    float4 tint[3];       // colour matrix of a tint, over the glass and under its rim
    float tintOpacity, spare3, spare4, spare5;
};
enum : uint {
    PreserveHue = 1,
    FillEnabled = 2,
    StrokeLight = 4,
    ExtendLight = 8,
    CorrectLight = 16,
    BlurVaries = 32,
    Shaped = 64
};

struct Varying {
    float4 position [[position]];
    float2 texture;
};

vertex Varying glass_vertex(uint id [[vertex_id]]) {
    float2 corner = float2(id == 1 ? 2 : 0, id == 2 ? 2 : 0);
    Varying out;
    out.position = float4(corner.x * 2 - 1, 1 - corner.y * 2, 0, 1);
    out.texture = corner;
    return out;
}

constexpr sampler bilinear(filter::linear, address::clamp_to_edge);

// The levels of a backdrop copy, all made in one compute pass. First the copy itself.
kernel void glass_copy(texture2d<float> source [[texture(0)]], texture2d<float, access::write> target [[texture(1)]],
                     uint2 at [[thread_position_in_grid]]) {
    if (at.x >= target.get_width() || at.y >= target.get_height()) return;
    target.write(source.read(at), at);
}
// The compositor's own reduction for a backdrop captured at a lower scale.
kernel void glass_half(texture2d<float> source [[texture(0)]], texture2d<float, access::write> target [[texture(1)]],
                     uint2 at [[thread_position_in_grid]]) {
    if (at.x >= target.get_width() || at.y >= target.get_height()) return;
    float2 pixel = 1 / float2(target.get_width(), target.get_height());
    target.write(source.sample(bilinear, (float2(at) + 0.5) * pixel), at);
}
// One level of the blur: 13 bilinear taps in a diamond, two target pixels wide.
kernel void glass_down(texture2d<float> source [[texture(0)]], texture2d<float, access::write> target [[texture(1)]],
                     uint2 at [[thread_position_in_grid]]) {
    if (at.x >= target.get_width() || at.y >= target.get_height()) return;
    float2 pixel = 1 / float2(target.get_width(), target.get_height()), p = (float2(at) + 0.5) * pixel;
    float4 near = 0, corner = 0, far = 0;
    for (int i = -1; i <= 1; i += 2) {
        near += source.sample(bilinear, p + float2(i, 0) * pixel);
        near += source.sample(bilinear, p + float2(0, i) * pixel);
        corner += source.sample(bilinear, p + float2(i, i) * pixel);
        corner += source.sample(bilinear, p + float2(i, -i) * pixel);
        far += source.sample(bilinear, p + float2(2 * i, 0) * pixel);
        far += source.sample(bilinear, p + float2(0, 2 * i) * pixel);
    }
    target.write(source.sample(bilinear, p) * 0.105469 + near * 0.0902099 + corner * 0.0770874 + far * 0.0563354, at);
}

constexpr sampler trilinear(filter::linear, mip_filter::linear, address::clamp_to_edge);

constant float tiny = 1e-4;

// Core Animation's continuous corner covers 1.528665 radii. Each axis turns circular on its own
// when the straight run along it gets too short. Returns the distance, then the direction that
// refraction and light follow: away from the center of the corner.
constant float extent = 1.528665;
static float3 box(float2 p, float2 halfSize, float top, float low, float oval) {
    float2 side = select(float2(-1), float2(1), p >= 0), edge = abs(p) - halfSize;
    float radius = max(p.y > 0 ? low : top, tiny), reach = radius * extent;
    float2 round = saturate((extent - halfSize / radius) / (extent - 1));
    float2 corner = edge + mix(reach, radius, max(round.x, round.y));
    float2 uv = max(0.0, (edge + reach) / reach);
    float run = length(uv), widest = max(uv.x, uv.y);
    float t = widest > 0 ? saturate(min(uv.x, uv.y) / widest) : 0;
    float curve = (((3.15601 - t * 0.926054) * t - 3.64122) * t + 1.26803) * t + 0.268531;
    float continuous = run + 1 - 1 / (1 - t * t * saturate(run) * curve);
    float circle = length(max(0.0, uv * extent - (extent - 1))) / extent + (1 - 1 / extent);
    float share = saturate(uv.y > uv.x ? t - 0.5 : 1.5 - t);
    float shape = mix(mix(continuous, circle, round.x), mix(continuous, circle, round.y), share);
    float distance = min(max(corner.x, corner.y), 0.0) + reach * (shape - 1);

    float2 away = max(0.0, corner);
    away = away.x + away.y > 0 ? normalize(away) : (corner.x > corner.y ? float2(1, 0) : float2(0, 1));
    away *= side;
    if (oval > 0) {
        float2 egg = float2(p.x, p.y * halfSize.x / halfSize.y);
        away = mix(away, length_squared(egg) > 0 ? normalize(egg) : float2(0), oval);
        away = length_squared(away) > 0 ? normalize(away) : float2(0);
    }
    return float3(distance, away);
}
static float3 field(float2 p, constant Uniforms &u, texture2d<float> outline) {
    if (u.flags & Shaped) {
        // A drawn distance field, such as the digits of the clock. Its slope is the direction.
        float2 size = 2 * (u.halfSize + u.shapePad), at = p / size + 0.5, step = 0.5 / size;
        float x = outline.sample(bilinear, at + float2(step.x, 0)).x - outline.sample(bilinear, at - float2(step.x, 0)).x;
        float y = outline.sample(bilinear, at + float2(0, step.y)).x - outline.sample(bilinear, at - float2(0, step.y)).x;
        float2 slope = float2(x, y);
        return float3(outline.sample(bilinear, at).x * u.shapeRange, length_squared(slope) > 1e-10 ? normalize(slope) : 0);
    }
    if (u.members < 1)
        return box(p, u.halfSize, u.radius, u.radiusLow, u.ovalization);
    // Neighbors flow into each other where their edges face one another and are closer than the smoothness.
    float3 all = box(p - u.member[0].xy, u.member[0].zw, u.memberRadius[0], u.memberRadius[0], 0);
    for (int i = 1; i < int(u.members); i++) {
        float3 next = box(p - u.member[i].xy, u.member[i].zw, u.memberRadius[i], u.memberRadius[i], 0);
        float reach = saturate(0.5 - 0.5 * dot(all.yz, next.yz)) * u.smoothness;
        float share = saturate((next.x - all.x) * 0.5 / max(reach, tiny) + 0.5);
        all = float3(mix(next.x, all.x, share) - reach * share * (1 - share), mix(next.yz, all.yz, share));
    }
    return all;
}

// Height of a circular bevel at a normalized depth, as the share of displacement left.
static float bevel(float depth, float rate) {
    float x = saturate(depth * rate);
    return 1 - saturate(sqrt((2 - x) * x));
}
// iOS 27 captures most backdrops at a half or a quarter of the resolution and starts its pyramid at
// half of that, so nothing samples a finer level. Without any blur it reads the capture itself.
static float blurLevel(float radius, constant Uniforms &u) {
    float r = radius * u.captured;
    return min(u.base + max(log2(r < 2 ? r * 0.5 + 1 : r), 0.0), u.deepest);
}
static float4 opaque(float4 c) {
    float3 rgb = select(c.rgb, float3(0), abs(c.rgb) < tiny);
    return float4(rgb / max(c.a, tiny), c.a);
}
static float2 across(float4 m, float2 v) { return m.xy * v.x + m.zw * v.y; }
static float3 recolor(constant float4 *m, float3 c) {
    return float3(dot(c, m[0].xyz), dot(c, m[1].xyz), dot(c, m[2].xyz)) + float3(m[0].w, m[1].w, m[2].w);
}
static float falloff(float distance) {
    float x = saturate(distance * 0.25 + 0.5) * 4 - 2, x2 = x * x;
    return fma(fma(fma(fma(0.00295448, x2, -0.0344543), x2, 0.168213), x2, -0.560546), x, 0.5);
}

// Red follows the positive offsets, blue the negative ones and green stays in the middle.
static float3 disperse(texture2d<float> source, float2 at, float2 offset, float radius, constant Uniforms &u) {
    float lod = blurLevel(radius, u);
    float2 spread = 0.5 * u.pixel * (lod - 1);
    float3 sum = 0;
    for (int i = -3; i <= 3; i++) {
        float2 p = at - offset * (i / 3.0);
        float4 c = 0.25 * (source.sample(trilinear, p + spread, level(lod)) +
                           source.sample(trilinear, p + float2(spread.x, -spread.y), level(lod)) +
                           source.sample(trilinear, p + float2(-spread.x, spread.y), level(lod)) +
                           source.sample(trilinear, p - spread, level(lod)));
        float side = i / 3.0;
        sum += opaque(c).rgb * float3(max(-side, 0.0), 1 - abs(side), max(side, 0.0));
    }
    return sum * float3(0.5, 1.0 / 3, 0.5);
}

static float3 toned(float3 c, constant Uniforms &u) {
    if (u.peakLuma > 0) {
        float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
        float keep = saturate(1 - luma * u.peakLuma);
        c = mix(float3(keep * luma), keep * c, (1 - keep) * 0.3 + 1);
    }
    return recolor(u.face, c);
}

// The highlight layer above iOS 27's glass: a hairline key light at the top, its fill at the bottom
// and a wide, faint diffuse part of both. Returns how much of the vibrant colour shows.
static float highlight(float d, float width, float2 normal, constant Uniforms &u) {
    float x = -d, edge = saturate(x / width + 0.5), sum = 0;
    float2 toward = float2(sin(u.rimAngle), -cos(u.rimAngle));
    float facing = dot(toward, normal), a = 1 / u.rimAmount - 2;
    float height = u.rimHeight, t = saturate(x / height);
    float line = edge * mix(t < 1 ? 1.0 : 0.0, 1 - t, u.rimCurvature) * saturate((height - x) / width + 0.5);
    float tall = height * 8, wide = edge * (1 - saturate(x / tall)), spread = cos(u.rimSpread * 0.65);
    float narrow = cos(u.rimSpread), low = u.rimAmount * 0.15, b = 1 / low - 2;
    for (int i = -1; i <= 1; i += 2) {
        float k = line * saturate((facing * i - narrow) / max(1 - narrow, tiny));
        float m = wide * saturate((facing * i - spread) / max(1 - spread, tiny));
        sum += k / (a * (1 - k) + 1) + m / (b * (1 - m) + 1);
    }
    return sum;
}

// Digits change through a soft edge that rises over them. member[0] holds the changing columns and the
// edge's position and softness in heights of the digits, member[1] their top and bottom. The new time shows
// its other columns, the old one only the changing ones.
static float wipe(float2 p, constant Uniforms &u) {
    if (!(u.flags & Shaped) || u.members < 1)
        return 1;
    bool inside = p.x >= u.member[0].x && p.x < u.member[0].y, leaving = u.memberRadius[0] < 0;
    float height = (u.member[1].y - p.y) / max(u.member[1].y - u.member[1].x, tiny);
    float shown = saturate((u.member[0].z - height) / max(u.member[0].w, tiny));
    return inside ? (leaving ? 1 - shown : shown) : (leaving ? 0 : 1);
}

fragment float4 glass_fragment(Varying in [[stage_in]], texture2d<float> source [[texture(0)]],
                             texture2d<float> outline [[texture(1)]], constant Uniforms &u [[buffer(0)]]) {
    float2 at = in.texture;
    float2 p = across(u.toLayer, in.position.xy) + u.origin;
    float3 shape = field(p, u, outline);
    float d = shape.x;
    float width = max(fwidth(d), tiny);
    float coverage = saturate(0.5 - d / width);
    float depth = -d;
    float2 normal = shape.yz;
    float2 slope = across(u.toTexture, normal);

    // Directional light on the rim: a key light and its reflection on the far side.
    float light = 0;
    bool stroke = u.flags & StrokeLight;
    if (u.lightHeight > 0) {
        float e = d + u.lightOffset, inside = -e;
        if (e < width * 0.5 && (stroke ? coverage < 1 : u.lightHeight + width * 0.5 > inside)) {
            float run = 1 - saturate(inside / u.lightHeight);
            float fall = stroke ? 1 : mix(run > 0 ? 1.0 : 0.0, run, 0.75);
            float inner = stroke ? 1 - coverage : saturate((e + u.lightHeight) / width + 0.5);
            float band = fall * inner * saturate(inside / width + 0.5);
            float facing = dot(u.lightDirection, normal);
            float2 lit = saturate((float2(facing, -facing) - u.lightSpread) / max(1 - u.lightSpread, tiny)) * band;
            lit /= max(u.lightAmount * (1 - lit) + 1, tiny);
            light = lit.x + lit.y;
        }
    }

    float ring = 0;
    if (u.ringOpacity > 0 && (coverage > 0 || u.ringMask < 1)) {
        float rate = 1 / max(u.ringSoftness, tiny);
        float r = field(p - u.ringOffset, u, outline).x;
        ring = u.ringOpacity * saturate(falloff(r * rate * 0.707031) - falloff((r + u.ringWidth) * rate * 0.707031)) *
               mix(1.0, coverage, u.ringMask);
    }

    float4 below = 0;
    if (coverage < 1 && u.shadowOpacity > 0) {
        float amount = falloff(field(p - u.shadowOffset, u, outline).x * u.shadowSoftness) * u.shadowOpacity;
        float4 shade = float4(u.shadow[0].w, u.shadow[1].w, u.shadow[2].w, u.shadowAlpha);
        if (u.shadowVibrancy > 0) {
            float2 offset = u.shadowAmount * bevel(-(d + u.shadowDistance), u.shadowRate) * slope;
            float3 c = opaque(source.sample(trilinear, at + offset, level(blurLevel(u.shadowBlur, u)))).rgb;
            shade.rgb += (recolor(u.shadow, c) - float3(u.shadow[0].w, u.shadow[1].w, u.shadow[2].w)) * u.shadowVibrancy;
            shade.a = mix(u.shadowAlpha, 1.0, u.shadowVibrancy);
        }
        below = shade * amount;
    }

    float4 glass = 0;
    if (coverage > 0) {
        float3 rate = 1 / (u.blurDistance.yzw - u.blurDistance.xyz);
        rate = select(rate, float3(0), isinf(rate));
        bool varies = u.flags & BlurVaries;
        // Symbols inside of a lens are bent first, then the lens bends the result.
        float offset = u.innerAmount * bevel(depth, u.innerRate);
        offset += u.warp.x * bevel(depth - offset, u.warp.y);
        float share = u.blurOpacity.x;
        if (varies)
            share -= dot(u.blurOpacity.yzw, saturate((offset + d - u.blurDistance.xyz) * rate));
        float radius = u.blurRadius * share;
        float2 seen = at + offset * slope;
        float3 c;
        if (u.aberration != 0) {
            float2 a = u.aberrationDirection;
            float4 m = float4(u.toTexture.x, u.toTexture.z, u.toTexture.y, u.toTexture.w);
            float2 split = float2(dot(float2(dot(m.zw, a), a.x * m.w - a.y * m.z), normal),
                                  dot(float2(dot(m.xy, a), a.x * m.y - a.y * m.x), normal));
            float amount = u.aberration * bevel(depth - u.aberrationOffset, u.aberrationRate);
            c = disperse(source, seen, amount * split, radius, u);
        } else
            c = opaque(source.sample(trilinear, seen, level(blurLevel(radius, u)))).rgb;

        // A wide, unrefracted blur lifts or darkens the face toward its surroundings.
        if (u.flags & FillEnabled) {
            float lod = blurLevel(u.fillRadius, u);
            float2 spread = 0.5 * u.pixel * (lod - 1);
            float3 wide = opaque(0.5 * (source.sample(trilinear, at + spread, level(lod)) +
                                        source.sample(trilinear, at - spread, level(lod)))).rgb;
            float3 mixed = u.fillLighten * max(c, wide) + u.fillDarken * min(c, wide) +
                           (1 - u.fillLighten - u.fillDarken) * c;
            c = mix(mixed, wide, u.fillNormal);
        }
        if (u.refractionOpacity > 0) {
            float far = u.outerAmount * bevel(depth, u.outerRate);
            float other = u.blurOpacity.x;
            if (varies)
                other -= dot(u.blurOpacity.yzw, saturate((far + d - u.blurDistance.xyz) * rate));
            float3 o = opaque(source.sample(trilinear, at + far * slope, level(blurLevel(u.blurRadius * other, u)))).rgb;
            float span = u.refraction1 - u.refraction0;
            c = mix(c, o, u.refractionOpacity * saturate((d - u.refraction0) / (span == 0 ? tiny : span)));
        }
        if (u.faceOpacity > 0)
            c = mix(c, toned(c, u), u.faceOpacity);
        if (u.bleedOpacity > 0) {
            float2 shift = u.bleedAmount * bevel(depth, u.bleedRate) * slope;
            float3 b = recolor(u.bleed, opaque(source.sample(trilinear, at + shift, level(blurLevel(u.bleedRadius, u)))).rgb);
            float weight = u.bleedDarken.x * saturate(dot(c, float3(0.2126, 0.7152, 0.0722))) + u.bleedDarken.y;
            float span = u.bleed1 - u.bleed0;
            weight *= weight * saturate((d - u.bleed0) / (span == 0 ? tiny : span));
            c = mix(c, b, weight * weight * u.bleedOpacity);
        }
        glass = float4(c, 1);
    }

    float4 out = mix(below, glass, coverage) * (1 - ring) + float4(0, 0, 0, ring);
    if (light > tiny) {
        float3 behind = 0, c = out.rgb;
        if (out.a < 1) {
            behind = opaque(source.sample(trilinear, at, level(blurLevel(0, u)))).rgb;
            float3 lifted = behind;
            if (u.faceOpacity > 0) {
                float3 face = toned(behind, u);
                if (u.flags & CorrectLight)
                    face = u.lightBias < 0 ? min(face, behind) : max(face, behind);
                lifted = mix(behind, face, u.faceOpacity * light);
            }
            c = lifted * (1 - out.a) + out.rgb;
        }
        float alpha = out.a + (1 - out.a) * (u.flags & ExtendLight ? light : 0);
        c *= 1 + u.lightBias * light * (3 - 2 * c);
        out = float4(c - (1 - alpha) * behind, alpha);
    }
    if (u.toneOpacity > 0) {
        float a = saturate(out.a);
        float4 tone = float4(u.toneWhite * out.rgb * a / max(out.a, tiny), a);
        out = mix(out, tone, (1 - saturate((d - u.tone0) * u.toneRate)) * u.toneOpacity);
    }
    if (u.clampLimit > 0) {
        float3 c = out.rgb / max(out.a, tiny);
        if (u.flags & PreserveHue) {
            float peak = max3(c.r, c.g, c.b);
            c *= peak > u.clampLimit ? u.clampLimit / peak : 1;
        } else
            c = clamp(c, -0.75, u.clampLimit);
        out.rgb = c * out.a;
    }
    if (u.tintOpacity > 0 && coverage > 0) {
        float3 c = out.rgb / max(out.a, tiny);
        out.rgb = mix(out.rgb, clamp(recolor(u.tint, c), 0.0, 1.2) * out.a, u.tintOpacity * coverage);
    }
    if (u.rimAmount > 0 && coverage > 0) {
        float share = highlight(d, width, normal, u);
        if (share > 0) {
            float3 behind = out.a < 1 ? opaque(source.sample(trilinear, at, level(0))).rgb : float3(0);
            float3 seen = out.rgb + (1 - out.a) * behind;
            out.rgb += share * (clamp(recolor(u.rim, seen), 0.0, u.rimClamp) - seen);
        }
    }
    // Touch light: a soft disc under the finger and a faint lift of the whole surface.
    if (coverage > 0 && (u.glowAmount > 0 || u.glowWhole > 0)) {
        const float3 luma = float3(0.2126, 0.7152, 0.0722);
        float3 c = out.rgb / max(out.a, tiny);
        float level = dot(c, luma);
        c = mix(c, clamp(1.2 * c - 0.2 * level + 0.05, 0.0, 1.0), u.glowWhole);
        level = dot(c, luma);
        float2 q = (p - u.glowCenter) / max(u.glowRadius, tiny);
        float x = dot(q, q);
        c = clamp(mix(c, 2.5 * c - 0.8333 * level, u.glowAmount * 0.6278 * exp(-(0.5869 + 0.0143 * x) * x)), 0.0, max(1.0, max3(c.r, c.g, c.b)));
        out.rgb = c * out.a;
    }
    return out * u.opacity * wipe(p, u);
}
