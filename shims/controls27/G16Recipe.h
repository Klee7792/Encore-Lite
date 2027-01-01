// The inputs iOS 27.3 gives its glass filter, for every kind of surface, as functions of `half`:
// half the length of the shape's shorter side. Tests/test_recipe.py checks them against the live
// layers recorded from an iOS 27.3 machine.
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, G16Kind) {
    G16KindRegular, // bars, buttons, search fields, alerts, menus
    G16KindSheet,   // partial height sheets
    G16KindLens,    // a lifted tab or segment
    G16KindThumb,   // a lifted slider or switch knob
    G16KindDock,    // dock and Home Screen search pill
    G16KindPod,     // App Library pods, Spotlight and Library search fields
    G16KindPlatter, // folders, Control Center round buttons, page and power controls
    G16KindHandle,  // resize handles and delete badges
    G16KindModule,  // Control Center modules
    G16KindQuick,   // Lock Screen quick actions
    G16KindClock,   // Lock Screen time
    G16KindVolume,  // volume HUD
    G16KindWidget   // clear widgets
};

static inline double g16Unit(double x) { return x < 0 ? 0 : (x > 1 ? 1 : x); }

static inline NSDictionary<NSString *, NSNumber *> *G16GlassInputs(G16Kind kind, BOOL dark, double half) {
    const double pi = M_PI;
    double h = kind == G16KindModule ? half * 14 / 15 : half;
    NSMutableDictionary *v = [@{
        @"inputInnerRefractionAmount" : @(-MIN(60, 1.3 * h)),
        @"inputInnerRefractionHeight" : @(MIN(20, 0.72 * h)),
        @"inputOuterRefractionAmount" : @0,
        @"inputOuterRefractionHeight" : @0,
        @"inputRefractionDistance0" : @-1,
        @"inputRefractionDistance1" : @0,
        @"inputRefractionOpacity" : @0,
        @"inputBlurRadius" : @0.75,
        @"inputBlurOpacity0" : @1,
        @"inputBlurOpacity1" : @0.5,
        @"inputBlurOpacity2" : @0.5,
        @"inputBlurOpacity3" : @1,
        @"inputBlurDistance0" : @(-h),
        @"inputBlurDistance1" : @-1,
        @"inputBlurDistance2" : @0,
        @"inputBlurDistance3" : @0,
        @"inputFaceOpacity" : @1,
        @"inputFaceColorMatrixWhite" : @0.97,
        @"inputFaceColorMatrixBlack" : @0.12,
        @"inputFaceColorMatrixSaturation" : @1.06,
        @"inputFaceColorMatrixMaxLumaSDR" : @1,
        @"inputKeyFillHighlightHeight" : @(8. / 15),
        @"inputKeyFillHighlightEffectOffset" : @(-8. / 15),
        @"inputKeyFillHighlightAngle" : @(pi / 2),
        @"inputKeyFillHighlightAmount" : @0.4,
        @"inputKeyFillHighlightSpreadSDR" : @(5 * pi / 12),
        @"inputKeyFillHighlightColorBias" : @-0.3,
        @"inputBleedOpacity" : @0,
        @"inputShadowOpacity" : @0,
        @"inputClamp" : @1,
        @"inputEncoreCaptured" : @0.5, // the backdrop layer's scale
        // The highlight layer above the glass.
        @"inputEncoreRimAmount" : @0.5,
        @"inputEncoreRimHeight" : @1,
        @"inputEncoreRimCurvature" : @0.75,
        @"inputEncoreRimSpread" : @(pi * (4. / 9 + g16Unit((half - 48) / 48) / 18)),
        @"inputEncoreRimWhite" : @1.2,
        @"inputEncoreRimBlack" : @0.2,
        @"inputEncoreRimSaturation" : @(4. / 3),
    } mutableCopy];
    void (^set)(NSDictionary *) = ^(NSDictionary *more) { [v addEntriesFromDictionary:more]; };
    switch (kind) {
    case G16KindRegular:
    case G16KindSheet: {
        BOOL sheet = kind == G16KindSheet;
        double t = g16Unit((h - 32) / 48), luma = 0.6 - 0.25 * g16Unit((h - 32) / 20);
        double blur = sheet ? 1 : 0.8 * t;
        set(@{
            @"inputInnerRefractionAmount" : @(-MIN(60, h)),
            @"inputInnerRefractionHeight" : @(MIN(20, h / 2)),
            @"inputOuterRefractionAmount" : @(sheet ? 0 : MAX(16, h / 2)),
            @"inputOuterRefractionHeight" : @(sheet ? 0 : MAX(16, 0.4 * h)),
            @"inputRefractionOpacity" : @0.6,
            @"inputBlurRadius" : sheet ? @4 : @5,
            @"inputBlurOpacity0" : @(blur),
            @"inputBlurOpacity1" : @(blur / 2),
            @"inputBlurFillBlurRadius" : @8,
            @"inputBlurFillLightenOpacity" : dark ? @0 : @0.9,
            @"inputBlurFillDarkenOpacity" : dark ? @0.9 : @0,
            @"inputBlurFillNormalOpacity" : @0.5,
            @"inputFaceColorMatrixWhite" : dark ? @1.125 : @1.03,
            @"inputFaceColorMatrixBlack" : dark ? @0.125 : @0.4,
            @"inputFaceColorMatrixSaturation" : dark ? @1.3 : @1.2,
            @"inputFaceColorMatrixMaxLumaSDR" : dark ? @(luma) : @0.94,
            @"inputEncoreFaceFill" : dark ? @0 : @0.2,
            @"inputEncoreCaptured" : sheet || t > 0 ? @0.25 : @0.5,
            @"inputKeyFillHighlightSpreadSDR" : @(dark ? 5 * pi / 12 : 1.85),
            @"inputBleedAmount" : @(sheet ? 0 : 0.7 * h),
            @"inputBleedHeight" : @(sheet ? 0 : 0.7 * h),
            @"inputBleedBlurRadius" : @(t > 0 && !sheet ? 0.7 * h : 0),
            @"inputBleedOpacity" : @(sheet ? 0 : (dark ? 0.8 : 0.5) * t),
            @"inputBleedColorMatrixWhite" : dark ? @0.5 : @1,
            @"inputBleedColorMatrixBlack" : dark ? @0.125 : @0.9,
            @"inputBleedColorMatrixSaturation" : dark ? @1 : @1.2,
            @"inputBleedDarkenBlend" : @(!dark),
            @"inputBleedDistance0" : @1,
            @"inputBleedDistance1" : @0,
            @"inputRingShadowOpacity" : @0.06,
            @"inputRingShadowBlurRadius" : @5,
            @"inputRingShadowMask" : @1,
            @"inputRingShadowOffset" : @8,
            @"inputRingShadowStrokeWidth" : @4,
            @"inputShadowOpacity" : @(0.04 + (dark ? 0.56 : 0.36) * t),
            @"inputShadowRadius" : @(4 + 20 * t),
            @"inputEncoreShadowY" : @8,
            @"inputEncoreShadowAlpha" : @0.3,
            @"inputEncoreRimWhite" : @(18. / 17),
            @"inputEncoreRimBlack" : @(2.5 / 17),
            @"inputEncoreRimSaturation" : @(20. / 17),
        });
        break;
    }
    case G16KindLens:
    case G16KindThumb: {
        BOOL thumb = kind == G16KindThumb;
        set(@{
            @"inputInnerRefractionAmount" : @(-(thumb ? 0.6 : 0.3) * h),
            @"inputInnerRefractionHeight" : @((thumb ? 0.36 : 0.2) * h),
            @"inputBlurRadius" : @0,
            @"inputBlurOpacity1" : @0,
            @"inputBlurOpacity2" : @0,
            @"inputBlurOpacity3" : @0,
            @"inputBlurOpacity0" : @0,
            @"inputBlurDistance0" : @-10,
            @"inputBlurDistance1" : @0,
            @"inputFaceColorMatrixWhite" : @1,
            @"inputFaceColorMatrixBlack" : thumb ? @0.1 : @0,
            @"inputFaceColorMatrixSaturation" : @1,
            @"inputKeyFillHighlightAmount" : @0.5,
            @"inputKeyFillHighlightHeight" : @1,
            @"inputKeyFillHighlightEffectOffset" : @(-2. / 3),
            @"inputKeyFillHighlightSpreadSDR" : @(2 * pi / 3),
            @"inputRingShadowOpacity" : thumb ? (dark ? @0.4 : @0.15) : @0.1,
            @"inputRingShadowBlurRadius" : @3,
            @"inputRingShadowMask" : @0,
            @"inputRingShadowOffset" : @8,
            @"inputRingShadowStrokeWidth" : @4,
            @"inputEncoreRimAmount" : @0.5,
            @"inputEncoreRimSpread" : @(pi * 4 / 9),
            @"inputEncoreRimWhite" : @(18. / 17),
            @"inputEncoreRimBlack" : @(2.5 / 17),
            @"inputEncoreRimSaturation" : @(20. / 17),
            @"inputEncoreCaptured" : @1,
        });
        break;
    }
    case G16KindDock:
        set(@{
            @"inputInnerRefractionAmount" : @(-MIN(60, (dark ? 0.88 : 0.8) * h)),
            @"inputInnerRefractionHeight" : @(MIN(20, 0.4 * h)),
            @"inputRefractionOpacity" : @0.2,
            @"inputFaceColorMatrixWhite" : dark ? @1 : @1.03,
            @"inputFaceColorMatrixBlack" : dark ? @0.075 : @0.125,
            @"inputFaceColorMatrixSaturation" : dark ? @1.06 : @1.05,
            @"inputEncoreFaceFill" : dark ? @-0.1 : @0, // negative is black
            @"inputEncoreRimWhite" : dark ? @0.95 : @1.2,
            @"inputEncoreRimBlack" : dark ? @0.25 : @0.2,
            @"inputEncoreRimSaturation" : dark ? @1.2 : @(4. / 3),
        });
        break;
    case G16KindPod:
        break;
    case G16KindPlatter:
        set(@{
            @"inputOuterRefractionAmount" : @(0.4 * h),
            @"inputOuterRefractionHeight" : @(0.25 * h),
            @"inputFaceColorMatrixWhite" : @1.08,
            @"inputFaceColorMatrixBlack" : @0.125,
            @"inputEncoreRimWhite" : @(22. / 15),
        });
        break;
    case G16KindHandle:
        set(@{
            @"inputOuterRefractionAmount" : @(0.4 * h),
            @"inputOuterRefractionHeight" : @(0.25 * h),
            @"inputBlurOpacity1" : @1,
            @"inputBlurOpacity2" : @1,
            @"inputFaceColorMatrixWhite" : @0.96,
            @"inputFaceColorMatrixBlack" : @0.15,
        });
        break;
    case G16KindModule:
        set(@{
            @"inputInnerRefractionAmount" : @-60,
            @"inputInnerRefractionHeight" : @(MIN(20, h / 4)),
            @"inputOuterRefractionAmount" : @(0.26 * h * 10 / 7),
            @"inputOuterRefractionHeight" : @(h / 4),
            @"inputRefractionOpacity" : @0.3,
            @"inputBlurRadius" : @0.5,
            @"inputFaceColorMatrixWhite" : @1.1,
            @"inputFaceColorMatrixBlack" : @0.2,
            @"inputFaceColorMatrixSaturation" : @1.6,
            @"inputKeyFillHighlightColorBias" : @-0.35,
            @"inputEncoreRimWhite" : @(22. / 15),
        });
        break;
    case G16KindQuick:
        set(@{
            @"inputEncoreCaptured" : @0.25,
            @"inputInnerRefractionAmount" : @-24,
            @"inputInnerRefractionHeight" : @8.64,
            @"inputOuterRefractionAmount" : @9.6,
            @"inputOuterRefractionHeight" : @6,
            @"inputBlurRadius" : @2,
            @"inputBlurDistance0" : @-44,
            @"inputBlurDistance1" : @3,
            @"inputFaceColorMatrixWhite" : @1.15,
            @"inputFaceColorMatrixBlack" : @0.075,
            @"inputEncoreRimWhite" : @(22. / 15),
        });
        break;
    case G16KindClock:
        set(@{
            @"inputEncoreCaptured" : @0.25,
            @"inputInnerRefractionAmount" : @-71.633,
            @"inputInnerRefractionHeight" : @6,
            @"inputRefractionDistance1" : @10,
            @"inputBlurRadius" : @7.75,
            @"inputBlurDistance0" : @-24,
            @"inputBlurOpacity0" : @0.375,
            @"inputBlurOpacity1" : @0.875,
            @"inputFaceOpacity" : @0,
            @"inputFaceColorMatrixWhite" : @1,
            @"inputFaceColorMatrixBlack" : @0.425,
            @"inputFaceColorMatrixSaturation" : @1,
            @"inputKeyFillHighlightAmount" : @0.5,
            @"inputKeyFillHighlightColorBias" : @-0.2,
            @"inputKeyFillHighlightHeight" : @1,
            @"inputKeyFillHighlightEffectOffset" : @(-2. / 3),
            @"inputKeyFillHighlightSpreadSDR" : @(2 * pi / 3),
            @"inputEncoreRimHeight" : @0.813,
            @"inputEncoreRimCurvature" : @0.7,
            @"inputEncoreRimSpread" : @1.004,
            @"inputEncoreRimWhite" : @(4. / 3),
            @"inputEncoreRimBlack" : @(8. / 15),
            @"inputEncoreRimSaturation" : @(22. / 15),
        });
        break;
    case G16KindVolume:
        set(@{
            @"inputOuterRefractionAmount" : @(0.4 * h),
            @"inputOuterRefractionHeight" : @(0.25 * h),
            @"inputFaceColorMatrixWhite" : @0.7,
            @"inputFaceColorMatrixBlack" : @0.15,
            @"inputFaceColorMatrixSaturation" : @1.4,
            @"inputFaceColorMatrixMaxLumaSDR" : @0.8,
            @"inputEncoreFaceFill" : @0.04,
            @"inputEncoreRimWhite" : @(22. / 15),
        });
        break;
    case G16KindWidget:
        set(@{
            @"inputBlurRadius" : @1,
            @"inputFaceColorMatrixWhite" : @0.8,
            @"inputFaceColorMatrixSaturation" : @1.2,
        });
        break;
    }
    return v;
}
