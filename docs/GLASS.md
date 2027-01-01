# Liquid Glass

Apps for iOS 26 and 27 get glass that bends, blurs and lights what is behind it, on iOS 15 to 17. Apple's own glass is a filter of the compositor, which those
systems lack, so this adds one. It comes from px86's Glass16.

| Part | Where it runs | Source |
|---|---|---|
| `EncoreGlass.dylib` | backboardd | [tweak/glass](../tweak/glass): the filter `encoreGlass` and its shader |
| `EncoreGlassPlate` | the app | [GlassView.m](../shims/mobile/GlassView.m): a layer with that filter, Apple's numbers ([GlassRecipe.h](../shims/mobile/GlassRecipe.h)), the press, pieces that flow together |
| UIKit | the app | [GlassEffects.m](../shims/mobile/GlassEffects.m): `UIGlassEffect`, `UIGlassContainerEffect`, the four glass configurations of buttons |
| SwiftUI | the app | [Glass17.swift](../tweak/ios17/compat/Glass17.swift): `glassEffect`, `GlassEffectContainer`, `glassEffectUnion`, `.glass` and `.glassProminent` |

## The compositor

Core Animation is C++ without a promise about its insides, and a mistake there ends backboardd and with it the Home Screen. So:

- Functions are found by name in the symbols of the shared cache. The blur's functions that are replaced are found in its table by their address: iOS 15 has fewer
  entries, in other places, than 16 and 17.
- Four offsets differ between systems (command buffer, clip, and a surface's texture and image). They are read from the first instructions of the functions that use
  them (`layout()`). Checked on paper for 15.0, 15.8, 16.6, 16.7, 17.2.1 and 17.7.12, and on phones with 15.8.8 and 16.7.
- Anything unexpected leaves the filter out. If backboardd ends twice while glass is drawn for the first time, it stays out until the next version of the package
  (`/private/var/mobile/Library/Caches/dev.px86.encore-lite.glass`).
- `touch /private/var/tmp/encore-no-glass` and a restart of backboardd switch it off. `/private/var/tmp/encore-glass.log` says what it found.

Apps ask for the state of the notification `dev.px86.encore-lite.glass` before they use the filter: an unknown filter draws nothing. Without it, as in an exported app on
a phone without the package, or before backboardd was restarted after the install, a blurred material with the same tint and outline takes its place.

## Apple's numbers

Regular and clear glass of 24 to 200 points and 286 tints were read from UIKit 27 in a Mac Catalyst app; what differs on a phone is from iOS 27.3 (Glass16). A tint is not a
translucent color but a color matrix over the finished glass, below its rim. `spacing` of a container is the distance at which pieces join. `tweak/tests/glass.py` compares.

## What is not there

- Navigation bars, toolbars, tab bars, sheets and menus keep the looks of their iOS.
- Glass does not switch between light and dark by what is behind it, and text on it has no vibrancy of its own.
- Widgets have the blurred material: iOS makes pictures of them, which have no place for a layer of the compositor.
- At most four pieces flow into one shape. `glassEffectTransition` and `glassEffectID` do nothing: a piece comes and goes as its view does.
- An outline that is no rounded rectangle is cut out of a rectangle of glass and has no rim of its own.
