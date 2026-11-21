# Changelog

## 0.2.0

Add square desktop controls with WidgetKit, including direct palette and performance commands. Extend pointer stirring to the Dock and top menu bar. Keep ordinary application windows excluded. The widget requires macOS 14 or later.

## 0.1.1

Limit mouse stirring to exposed desktop space. A pointer moving over an application, Dock or menu leaves the simulation’s autonomous motion alone. Re-entering the desktop starts a new stroke.

## 0.1.0

First Apple Silicon preview. Includes a real-time Metal fluid solver, Retina desktop windows, menu-bar controls, SwiftUI preferences, battery-aware frame scheduling, mouse stirring and offline effects. Ships with local tests, diagnostic sampling and application packaging. See the [validation report](docs/VALIDATION.md) for measured behavior and remaining compatibility checks.

