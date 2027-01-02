#pragma once
#import "G16.h"

// sRGB on the neutral light and dark test surfaces of 24A94232.
// These are measured resting appearances, not the adaptive glass shader.
static inline UIColor *G16ControlColor(UIView *v, unsigned light, unsigned dark) {
    unsigned rgb = v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.
                           green:((rgb >> 8) & 255) / 255.
                            blue:(rgb & 255) / 255.
                           alpha:1];
}
static inline BOOL G16StandardContrast(UIView *v) {
    return !UIAccessibilityDarkerSystemColorsEnabled() &&
           v.traitCollection.accessibilityContrast != UIAccessibilityContrastHigh;
}
static inline UIColor *G16ControlAccent(UIView *v, UIColor *original) {
    if (!original || !G16StandardContrast(v))
        return original;
    UITraitCollection *traits = v.traitCollection;
    UIColor *blue = [UIColor.systemBlueColor resolvedColorWithTraitCollection:traits];
    UIColor *resolved = [original resolvedColorWithTraitCollection:traits];
    return [resolved isEqual:blue] ? G16ControlColor(v, 0x0088ff, 0x0091ff) : original;
}
// iOS 27 draws the wells and tracks of its controls with one translucent gray.
static inline UIColor *G16Well(CGFloat light, CGFloat dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
                   ? [UIColor colorWithRed:.922 green:.922 blue:.961 alpha:dark]
                   : [UIColor colorWithRed:.235 green:.235 blue:.263 alpha:light];
    }];
}
