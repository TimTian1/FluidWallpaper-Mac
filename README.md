# Fluid Wallpaper for Mac

A native menu-bar wallpaper for Apple Silicon. Three moving sources feed dye into a two-dimensional Metal fluid simulation. Move your pointer over exposed desktop space, desktop widgets, the Dock or the top menu bar to stir the dye. Working inside an app leaves the wallpaper’s motion undisturbed. The wallpaper draws underneath Finder’s icons on each display, and quitting reveals the system wallpaper immediately.

[简体中文](README.zh-CN.md) · [Quality report](docs/VALIDATION.md) · [Releases](https://github.com/TimTian1/FluidWallpaper-Mac/releases)

![Neon dye in a frame produced by the Metal renderer](docs/fluid-frame.png)

*960 × 540 offscreen capture from the included Metal renderer test, using the Neon palette.*

## Install and use

1. Sign in to GitHub with access to this private repository. Download the **arm64 DMG** from Releases, open it and drag **FluidWallpaper** to **Applications**. Alternatively, expand the application ZIP and move the app to Applications.
2. Open the app. Its wave icon appears in the menu bar. Show part of the desktop to see the animation. Open the app again from Finder to bring up Settings if the menu bar is crowded.
3. Open **Settings… → Motion** to choose 15, 30 or 60 FPS, change the simulation grid, speed and dye diffusion, or adjust pointer strength, radius and color. **Colors & Light** offers Neon, Tide, Ember and a four-color Custom palette. Bloom and Sunrays each have their own intensity.
4. In **Power & Startup**, choose **Energy Saver**, **Balanced** or **High Quality**. These presets change grid size and effects. The selected frame rate is independent. On battery, choose a 15 FPS cap or pause. Open at Login is opt-in and uses macOS Login Items. Install the application in its permanent location first.

v0.3.1 targets macOS 13 or later on Apple Silicon and carries an **ad-hoc signature**. It has no Developer ID signature or Apple notarization. To verify a download, place the ZIP and DMG alongside the release’s checksum file and run `shasum -a 256 -c SHA256SUMS.txt`. If Gatekeeper prompts, check the source and checksum first. For a build you trust, use the app-specific **Open Anyway** option in **System Settings → Privacy & Security** after the first launch attempt, or build from source. [Apple’s guidance](https://support.apple.com/en-us/102445)

To uninstall, turn off Open at Login, quit from the menu and move the app to Trash. To reset the app as well, quit first. Remove its preferences with `defaults delete io.github.TimTian1.FluidWallpaper` and the last widget snapshot with `defaults delete io.github.TimTian1.FluidWallpaper.WidgetState`.

## Square desktop controls

On macOS 14 or later, open the app from Applications. Control-click a clear area of the desktop, choose **Edit Widgets**, search for **Fluid Wallpaper**, and drag either square onto the desktop. Existing widgets update in place. The small square has the four palettes, Playback and Settings. The large square adds all the controls below.

| Control | What clicking it does |
| --- | --- |
| Neon / Tide / Ember / Custom | Select blue-purple-pink, ocean blue-green, warm red-orange, or your four saved colors. Edit Custom under **Colors & Light**. |
| Playback | **Off** pauses the animation. **On** allows playback whenever the desktop and power policies allow it. |
| Mouse | Enable or disable stirring on exposed desktop space, desktop widgets, the Dock and the top menu bar. |
| Bloom / Sunrays | Bloom adds a glow around bright dye. Sunrays adds streaks of light. Adjust their strength in **Colors & Light**. |
| FPS | Set the requested frame rate to 15, 30 or 60. A battery cap can lower the actual rate. |
| Quality | Eco selects a 96-cell grid and switches off both effects. Balanced selects 128 and High selects 192, with both effects on. The frame rate is a separate setting. |
| Sliders at the top right | Open all wallpaper settings, including custom colors, strength, battery behavior and login options. |

A lit track with the thumb on the right means On. A gray track with the thumb on the left means Off. The chosen palette, FPS and quality have a checkmark. The host publishes changes from the widget, menu bar and Settings. WidgetKit schedules the visual update. If the initial settings are unavailable, the widget offers to open the app.

## Power and desktop behavior

The default is Balanced at 30 FPS. The velocity/pressure grid uses 128 cells along the short edge on a typical display. Dye uses a finer grid and the final image is composited at the drawable’s Retina size. The renderer reuses private textures and limits outstanding GPU work. Pausing stops the view’s frame loop. Pointer location is sampled during active frames only. There is no global event tap, input hook, network dependency or Accessibility prompt.

The top menu row shows the measured and requested rates on an active screen, or the pause reason. Display sleep, system sleep, session changes, battery transitions and window coverage feed the scheduler. Windows join desktop Spaces. Full-screen detection depends on information macOS makes available. On multiple monitors, each window’s visibility controls its own renderer. Disabling full-screen detection still lets an entirely hidden desktop sleep.

**Wallpaper seems frozen.** Check the menu’s status, the manual pause setting and the battery policy. Return to a desktop Space and expose a portion of the wallpaper. Stage Manager, virtual displays and some desktop managers may report visibility differently. Reopen the app to recreate its windows after a display problem.

**Missing after reboot.** Confirm the app is in Applications and Open at Login is enabled. macOS can require approval in System Settings → General → Login Items. Review the status in Power & Startup.

## Build, test and release

Install Apple’s Command Line Tools (`xcode-select --install`) or a current Xcode with Swift 5.9 or later. No package manager or third-party runtime is required.

```sh
git clone https://github.com/TimTian1/FluidWallpaper-Mac.git
cd FluidWallpaper-Mac
scripts/build.sh
scripts/test.sh --require-gpu
open build/FluidWallpaper.app
scripts/package.sh
```

Open `FluidWallpaper.xcodeproj` in Xcode, select the **FluidWallpaper** scheme and **My Mac**, then Run. For a Release build use `xcodebuild -project FluidWallpaper.xcodeproj -scheme FluidWallpaper -configuration Release -derivedDataPath build/Xcode build`. The shared scheme builds the application and its interactive WidgetKit extension. The release uses this Xcode build. The standalone build script uses local links for controls and reflects changes when WidgetKit refreshes the snapshot. Script-driven tests cover saved preferences, scheduling and Metal output.

Packaging writes an application ZIP, a disk image and SHA-256 values to `dist/`. To reproduce an interactive measurement, quit any running copy and run `build/FluidWallpaper.app/Contents/MacOS/FluidWallpaper --diagnostics --sample-seconds 10` while the desktop is visible and AC power is connected. The command uses temporary preferences and quits after the test.

CI builds the Xcode project on a GitHub-hosted Mac, runs tests and uploads logs and packages. On a runner without Metal the pixel test reports a skip. Pushing a version tag matching the bundle version (e.g. `v0.3.1`) also requests publication of the packages as a prerelease. Update the version and release notes before tagging the next build.

## Implementation

| Path | Responsibility |
| --- | --- |
| `Sources/Desktop` | Desktop-level AppKit windows, screen topology, battery notifications, scheduling, diagnostics |
| `Sources/Renderer`, `Resources/Fluid.metal` | Velocity advection, vorticity confinement, pressure projection, dye transport, Bloom, Sunrays and final composite |
| `Sources/Controls` | SwiftUI settings, menu bar, login registration and validated persisted preferences |
| `Tests`, `scripts` | Repeatable tests and distribution tools |

See the [architecture comparison](docs/ARCHITECTURE.md) and [changelog](CHANGELOG.md). The fluid solver adapts Pavel Dobryakov’s MIT-licensed [WebGL Fluid Simulation](https://github.com/PavelDoGreat/WebGL-Fluid-Simulation). Both [the project license](LICENSE) and [the upstream notice](Resources/Upstream-LICENSE.txt) ship inside the application.

