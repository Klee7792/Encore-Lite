# Liquid Glass

Apps for iOS 26 and 27 get glass that bends, blurs and lights what is behind it, on iOS 15 to 17. Apple's own glass is a filter of the compositor, which those
systems lack, so this adds one. It comes from px86's Glass16.

| Part | Where it runs | Source |
|---|---|---|
| `EncoreGlass.dylib` | backboardd | [tweak/glass](../tweak/glass): the filter `encoreGlass` and its shader |
| `EncoreGlassPlate` | the app | [GlassView.m](../shims/mobile/GlassView.m): a layer with that filter, Apple's numbers ([GlassRecipe.h](../shims/mobile/GlassRecipe.h)), the press, pieces that flow together |
| UIKit | the app | [GlassEffects.m](../shims/mobile/GlassEffects.m): `UIGlassEffect`, `UIGlassContainerEffect`, the four glass configurations of buttons |
| Bars and controls | the app | [shims/controls27](../shims/controls27): what iOS 27 makes of the standard ones, see below |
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

## Bars and controls

An app that requires iOS 26 or later knows no other looks than these, so its tab, navigation, tool and search bars, sheets, alerts, menus, lists, switches, sliders,
steppers, segments and buttons get the ones of iOS 27. It is the code of Glass16, measured against iOS 27.3; [Controls27.m](../shims/controls27/Controls27.m) decides
where it runs. Left alone are:

- an app that also supports an older iOS, which lays itself out for the looks of that one, and an app with `UIDesignRequiresCompatibility`;
- the keyboard and the status bar, which are not the app's;
- every app while `/private/var/tmp/encore-no-controls` exists, or while Glass16 is installed, which does the same;
- an app that ended within six seconds of its start twice in a row, until it is updated (`Library/Caches/dev.px86.encore-lite.controls.plist` in its container).

A view that throws an exception in there keeps the looks of its iOS. What differs between systems:

- SwiftUI's items in a bar are views in a `_UITAMICAdaptorView` and no buttons. `hosted()` in G16Bars.m lays the glass under them, one capsule for all that stand
  together. `sharedBackgroundVisibility(.hidden)` leaves a marker view behind an item (`EncoreNoBarGlass`).
- A phone with a home button has bars of 49 and 44 points at its lower edge. They become 83, as everywhere else, so that the glass floats.
- On iOS 15 an alert is a `_UIAlertControllerView`, and its text field has a plain fill.
- The library for iOS 15 is compiled as if for iOS 16: `G16Since(16)` instead of `@available(iOS 16, *)`, which the compiler takes for granted there.
- iOS 17 was only checked on paper: all selectors and the classes that matter are in the shared cache of 17.2.1.

## What is not there

- The tab for searching stands with the others and not by itself, and a tab bar does not shrink while scrolling.
- `.bordered` and `.borderedProminent` of SwiftUI keep the corners of their iOS, and so do its section headers.
- `confirmationDialog` opens at the lower edge.
- Glass does not switch between light and dark by what is behind it, and text on it has no vibrancy of its own.
- Widgets have the blurred material: iOS makes pictures of them, which have no place for a layer of the compositor.
- At most four pieces flow into one shape. `glassEffectTransition` and `glassEffectID` do nothing: a piece comes and goes as its view does.
- An outline that is no rounded rectangle is cut out of a rectangle of glass and has no rim of its own.
