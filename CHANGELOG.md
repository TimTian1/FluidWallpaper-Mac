# Changelog

## 0.3.1

Moving the pointer across a desktop widget now stirs the wallpaper while widget clicks continue to go to macOS.

## 0.3.0

Square widgets show and update the actual playback, mouse and lighting switches, four palettes, frame rate and quality. Switches animate their thumb and track, and selections have visible checkmarks. Both square sizes reflect changes in the app and retain their existing identity.

The Metal solver uses hardware-clamped sampling, reuses pressure parameters and scratch textures, and specializes compositing for the default black background. Native-resolution GPU time per frame improved 5.3–5.8% on the M5 Max. All 84 reference frames matched v0.2.0 exactly. See the [validation report](docs/VALIDATION.md).

## 0.2.0

Add square desktop controls with WidgetKit, including direct palette and performance commands. Extend pointer stirring to the Dock and top menu bar. Keep ordinary application windows excluded. The widget requires macOS 14 or later.

## 0.1.1

Limit mouse stirring to exposed desktop space. A pointer moving over an application, Dock or menu leaves the simulation’s autonomous motion alone. Re-entering the desktop starts a new stroke.

## 0.1.0

First Apple Silicon preview. Includes a real-time Metal fluid solver, Retina desktop windows, menu-bar controls, SwiftUI preferences, battery-aware frame scheduling, mouse stirring and offline effects. Ships with local tests, diagnostic sampling and application packaging. See the [validation report](docs/VALIDATION.md) for measured behavior and remaining compatibility checks.

