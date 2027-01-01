// Apple's numbers for Liquid Glass, read from UIKit 27 in a Mac Catalyst app (regular and clear glass of 24 to 200 points, 286 tints) and from an iOS 27.3 machine.
// Everything is a function of `half`: half the length of the shape's shorter side.
#pragma once
#import <Foundation/Foundation.h>

static inline double encoreUnit(double x) { return x < 0 ? 0 : x > 1 ? 1 : x; }

static inline NSMutableDictionary<NSString *, NSNumber *> *encoreGlassInputs(BOOL clear, BOOL dark, double half) {
    const double pi = M_PI;
    // The rim is a layer of its own in iOS 27 and part of our filter.
    NSMutableDictionary *v = [@{
        @"inputRefractionDistance0" : @-1, @"inputRefractionDistance1" : @0, @"inputBlurDistance0" : @(-half), @"inputBlurDistance1" : @-1,
        @"inputFaceOpacity" : @1, @"inputKeyFillHighlightHeight" : @1, @"inputKeyFillHighlightEffectOffset" : @-1, @"inputKeyFillHighlightAngle" : @(pi / 2),
        @"inputKeyFillHighlightAmount" : @0.4, @"inputKeyFillHighlightColorBias" : @-0.25, @"inputClamp" : @1,
        @"inputEncoreRimAmount" : @0.5, @"inputEncoreRimHeight" : @1, @"inputEncoreRimCurvature" : @0.75,
        @"inputEncoreRimSpread" : @(pi * (4. / 9 + encoreUnit((half - 48) / 48) / 18)),
        @"inputEncoreRimWhite" : @(18. / 17), @"inputEncoreRimBlack" : @(2.5 / 17), @"inputEncoreRimSaturation" : @(20. / 17),
    } mutableCopy];
    if (clear) {
        [v addEntriesFromDictionary:@{
            @"inputInnerRefractionAmount" : @(-MIN(60, 1.3 * half)), @"inputInnerRefractionHeight" : @(MIN(20, 0.72 * half)),
            @"inputFaceColorMatrixWhite" : @1.08, @"inputFaceColorMatrixBlack" : @0.125, @"inputFaceColorMatrixSaturation" : @1.06,
            @"inputKeyFillHighlightSpreadSDR" : @(5 * pi / 12), @"inputEncoreCaptured" : @1, @"inputBlurRadius" : @0,       // the filter's own default is 30
        }];
        return v;
    }
    const double t = encoreUnit((half - 32) / 48), luma = 0.6 - 0.25 * encoreUnit((half - 32) / 20), blur = 0.8 * t;
    [v addEntriesFromDictionary:@{
        @"inputInnerRefractionAmount" : @(-MIN(60, half)), @"inputInnerRefractionHeight" : @(MIN(20, half / 2)),
        @"inputOuterRefractionAmount" : @(MAX(16, half / 2)), @"inputOuterRefractionHeight" : @(MAX(16, 0.4 * half)), @"inputRefractionOpacity" : @0.6,
        @"inputBlurRadius" : @5, @"inputBlurOpacity0" : @(blur), @"inputBlurOpacity1" : @(blur / 2), @"inputBlurOpacity2" : @0.5, @"inputBlurOpacity3" : @1,
        @"inputBlurFillBlurRadius" : @8, @"inputBlurFillLightenOpacity" : dark ? @0 : @0.9, @"inputBlurFillDarkenOpacity" : dark ? @0.9 : @0, @"inputBlurFillNormalOpacity" : @0.5,
        @"inputFaceColorMatrixWhite" : dark ? @1.125 : @1.03, @"inputFaceColorMatrixBlack" : dark ? @0.125 : @0.4, @"inputFaceColorMatrixSaturation" : dark ? @1.3 : @1.2,
        @"inputFaceColorMatrixMaxLumaSDR" : dark ? @(luma) : @0.94, @"inputEncoreFaceFill" : dark ? @0 : @0.2, @"inputEncoreCaptured" : t > 0 ? @0.25 : @0.5,
        @"inputKeyFillHighlightHeight" : @(8. / 15), @"inputKeyFillHighlightEffectOffset" : @(-8. / 15), @"inputKeyFillHighlightColorBias" : @-0.3,
        @"inputKeyFillHighlightSpreadSDR" : @(dark ? 5 * pi / 12 : 1.85),
        @"inputBleedAmount" : @(0.7 * half), @"inputBleedHeight" : @(0.7 * half), @"inputBleedBlurRadius" : @(t > 0 ? 0.7 * half : 0), @"inputBleedOpacity" : @((dark ? 0.8 : 0.5) * t),
        @"inputBleedColorMatrixWhite" : dark ? @0.5 : @1, @"inputBleedColorMatrixBlack" : dark ? @0.125 : @0.9, @"inputBleedColorMatrixSaturation" : dark ? @1 : @1.2,
        @"inputBleedDarkenBlend" : @(!dark), @"inputBleedDistance0" : @1, @"inputBleedDistance1" : @0,
        @"inputRingShadowOpacity" : @0.06, @"inputRingShadowBlurRadius" : @5, @"inputRingShadowMask" : @1, @"inputRingShadowOffset" : @8, @"inputRingShadowStrokeWidth" : @4,
        @"inputShadowOpacity" : @(0.04 + (dark ? 0.56 : 0.36) * t), @"inputShadowRadius" : @(4 + 20 * t), @"inputEncoreShadowY" : @8, @"inputEncoreShadowAlpha" : @0.3,
    }];
    return v;
}

// A tint is a colour matrix over the finished glass. Over white below it gives the tint itself in light mode; over black a darker one of the same hue. What happens
// to lightness and chroma (of HSL) is the same for every hue and straight between twelfths of the lightness. A gray tint treats each channel by itself.
static inline double encoreCurve(const double *at, double lightness) {
    const double x = encoreUnit(lightness) * 12; const int i = x >= 12 ? 11 : (int)x;
    return at[i] + (at[i + 1] - at[i]) * (x - i);
}
// `rows`: for red, green and blue of the result, the shares of red, green and blue below and a constant.
static inline void encoreTintMatrix(const double rgb[3], BOOL dark, BOOL clear, float rows[12]) {
    static const double black[13] = {0, 0.0441, 0.0882, 0.1324, 0.1765, 0.2206, 0.2647, 0.3088, 0.3529, 0.3971, 0.4412, 0.4853, 0.5294}, blackVivid[13] = {0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.4412, 0.4324, 0.4235}, blackChroma[13] = {0, 0.1118, 0.2235, 0.3353, 0.4471, 0.5588, 0.6706, 0.8412, 1.0118, 1.1824, 1.3529, 1.2412, 1.1294},
        blackChromaVivid[13] = {0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7588, 0.9176, 1.0765, 1.1177, 1.1353, 1.1529}, darkBlack[13] = {0, 0.0813, 0.1625, 0.2437, 0.325, 0.4062, 0.4875, 0.5687, 0.65, 0.7312, 0.8125, 0.8958, 0.9792}, darkBlackChroma[13] = {0, 0.1648, 0.3296, 0.4944, 0.6592, 0.824, 1.0362, 0.8714, 0.7067, 0.5419, 0.3771, 0.2083, 0.0396},
        darkWhite[13] = {0, 0.0951, 0.1903, 0.2854, 0.3805, 0.4757, 0.5708, 0.666, 0.7611, 0.8563, 0.9514, 1.0347, 1.1181}, darkWhiteChroma[13] = {0, 0.1773, 0.3546, 0.5318, 0.7092, 0.8865, 0.7946, 0.6173, 0.44, 0.2627, 0.0854, -0.0694, -0.2243};
    const double luma[3] = {.2126, .7152, .0722};
    double most = -1, least = 2;
    for (int i = 0; i < 3; i++) { most = MAX(most, encoreUnit(rgb[i])); least = MIN(least, encoreUnit(rgb[i])); }
    const double chroma = most - least, lightness = (most + least) / 2;
    if (chroma < .004) {
        const double slope = .3086 + .0156 * (lightness - .5) * (lightness - .5);
        for (int i = 0; i < 12; i++) rows[i] = i % 4 == 3 ? -.25 + 1.1875 * lightness - .0172 * 4 * lightness * (1 - lightness) : i / 4 == i % 4 ? slope : 0;
        return;
    }
    const double saturation = encoreUnit(chroma / MAX(1e-6, 1 - fabs(2 * lightness - 1)));
    double l0, c0, l1 = lightness, c1 = chroma;
    if (dark && !clear) {
        l0 = encoreCurve(darkBlack, lightness); c0 = saturation * encoreCurve(darkBlackChroma, lightness);
        l1 = encoreCurve(darkWhite, lightness); c1 = saturation * encoreCurve(darkWhiteChroma, lightness);
    } else {
        const double vivid = encoreUnit(6 * saturation - 5);
        l0 = encoreCurve(black, lightness); l0 += vivid * (encoreCurve(blackVivid, lightness) - l0);
        c0 = encoreCurve(blackChroma, lightness); c0 = saturation * (c0 + vivid * (encoreCurve(blackChromaVivid, lightness) - c0));
    }
    for (int i = 0; i < 3; i++) {
        const double place = (encoreUnit(rgb[i]) - least) / chroma - .5, below = l0 + c0 * place, above = l1 + c1 * place;     // -.5 for the smallest, .5 for the largest
        for (int j = 0; j < 3; j++) rows[4 * i + j] = (above - below) * luma[j];
        rows[4 * i + 3] = below;
    }
}
