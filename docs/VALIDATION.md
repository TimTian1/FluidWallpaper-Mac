# Validation of Fluid Wallpaper

Local testing used an Apple M5 Max MacBook Pro with 128 GB unified memory, macOS 27.2, Swift 6.4.2 in Swift 5 mode, and one built-in Retina screen. The Apple Silicon executable declares macOS 13.0 as its deployment target. Runtime compatibility on macOS 13 through 26 was not measured locally.

## 0.3.1 desktop widget input

On macOS 27.2, the installed large Fluid Wallpaper widget and other desktop widgets used windows owned by `com.apple.notificationcenterui` at two levels above Finder's desktop icons. The foreground notification panel used a separate layer. Automated regression checks exercise both owners and layers, including an ordinary application at the widget layer. The hit test still queries the frontmost input receiver and leaves event delivery to macOS.

## 0.3.0 native-resolution comparison

On the M5 Max, `python3 scripts/compare-renderer.py --baseline v0.2.0` builds both renderers locally and renders the same deterministic input to a 3024 × 1964 BGRA target. The 84 full-frame SHA-256 hashes matched byte for byte across three quality presets, all four Bloom/Sunrays combinations and seven points in the timeline. The sequence includes absent, stationary, moving and disabled mouse input, a colored background, and a palette change.

| Preset | GPU ms/frame, old → new | GPU time reduction | CPU frame encoding time reduction | GPU texture allocation saved per screen |
| --- | ---: | ---: | ---: | ---: |
| Eco | 0.0734 → 0.0682 | 5.30% | 3.51% | 160 KiB |
| Balanced | 0.0847 → 0.0801 | 5.56% | 6.01% | 160 KiB |
| High | 0.1010 → 0.0950 | 5.79% | 8.01% | 320 KiB |

Timing on AC used six alternating paired rounds per preset with 40 warm-up frames and 1,160 timed frames per round. Each time column is the median of per-round medians. Percentages use the median paired change. Each preset improved in all six rounds. GPU timestamps cover the wallpaper’s offscreen rendering commands, and CPU time covers preparing and encoding each frame. WindowServer composition, whole-device power and battery life require separate measurements. The allocation delta was measured with Metal’s device allocation counter across grid release.

A separate Metal API Validation run completed 54,000 offscreen frames at 960 × 540 and checked mouse, Bloom and Sunrays output. It advanced 30 simulated minutes in 15.92 wall seconds. Six matched Balanced samples held 8.09 MiB of Metal allocations. After releasing the final High grid the test process retained 3.27 MiB of Metal allocations for the remaining test objects.

## 0.3.0 widget controls

The host state tests cover rapid changes, custom RGB swatches, deduplicated refreshes, saved settings and recovery from an unreadable snapshot. A separately signed sandboxed reader on the M5 Max observed consecutive host writes through the dedicated read-only preference entitlement. Offscreen SwiftUI renders of the small and large widget views exercised light and dark appearances, mixed switches and the absence of a settings snapshot. The selected track, thumb, label and checkmark were inspected in these fixtures.

The Xcode-built extension packaged its extracted AppIntent metadata. After installing from the CI-built ZIP, WidgetKit reported one existing large widget. Apple's WidgetKit Simulator loaded the installed small and large layouts, showed the selected values and visibly moved the Bloom switch between On and Off. A separately signed test helper with the widget's sandbox permissions invoked the same intent implementation against the installed host. In both directions the host changed its actual saved setting, republished it and the reloaded widget displayed that value. The original settings were restored. A second isolated, installed test host and embedded sandboxed helper also confirmed both writes. The configured desktop widget was on another Space, so a direct click on that particular desktop instance was not verified.

Before installation, the live 0.2.0 process on this Mac accumulated 0 ms of additional Metal GPU time in 10.399 seconds. The device utilization counter averaged 30.09% across eleven samples. The host submitted no new work during that interval. Shared composition and other processes are outside that per-process clock.

## 0.2.0 controls and pointer interaction

On the M5 Max, the revised hit test accepted the real Dock and top menu bar, as well as an exposed Finder desktop position. A test application covering the same desktop position blocked interaction; removing it restored eligibility. No mouse clicks or drags were injected. Widget command tests cover allowed values, rejection of unsupported URLs, repeat delivery and preferences persistence.

The bundled WidgetKit app extension targets macOS 14 and registers with PluginKit when the host opens from Applications. It uses two square system families and sends local commands to the host. macOS loaded the small and large widget placeholders. A Launch Services link delivered to the existing installed process changed the stored palette to Tide; the original Neon setting was restored after testing. The extension and host carry ad-hoc signatures.

Before the update, the live 0.1.1 process was sampled using its Metal driver's accumulated per-process GPU time on AC power. A 4.197 s stretch with continuing submissions advanced that clock by 128.214 ms (3.05% of wall time). The full 10.510 s sample included idle intervals and averaged 1.33%. Three other approximately ten-second live samples showed no submissions and no GPU-time increase. In one such sample the device utilization counter still averaged 10.45%. Two temporarily suspended control phases also showed zero wallpaper GPU time. These intervals do not account for shared WindowServer composition, nor do they provide a fixed fraction of other applications' GPU use.

## 0.1.1 desktop-only pointer interaction

On macOS 27.2 the native hit test accepted a verified exposed point, rejected that same point after a test app window covered it, and accepted it again when uncovered. The menu bar was rejected. A separate probe identified the real Dock at layer 20. Pointer regression tests exercised stale position after re-entry, a window appearing under a stationary cursor, movement across a narrow window, negative display origins, display changes, cursor warps and frame stalls. The settings, power and 450-frame Metal regression suites were rerun.

Only points inside the display’s usable desktop area are eligible. AppKit identifies the window that would receive a click at that location. A pass-through overlay follows its underlying input target. Resolving a newly encountered receiver reads window metadata without reading its title or capturing pixels. Stationary and disabled pointers skip hit queries. To repeat the native test, expose some desktop background and compile `Sources/Desktop/DesktopHitTest.swift` with `Tests/DesktopHitTests.swift` using `xcrun swiftc -swift-version 5`, then run the resulting executable in an interactive login session.

The frame, memory and power-state measurements below were collected on the original 0.1.0 release. The 0.1.1 change affects pointer input eligibility and leaves the GPU solver and default frame rate unchanged.

## Desktop measurements

The diagnostics launched the app’s own real desktop window on the built-in screen, covering 1512 × 982 points with a 3024 × 1964 drawable. Tests verified the desktop level between wallpaper and icons, frame equality with the screen, refusal of key/main status and click-through configuration. Window state and placement checks do not exercise Finder’s drag handling or a physical Dock click.

| Observed state | Wall seconds | Completed frames | Actual FPS | App CPU (% of one core) | GPU ms per frame¹ | Resident MiB² |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Visible at 15 FPS | 5.15 | 77 | 14.96 | 1.29 | 0.755 | 75.1 |
| Visible at 30 FPS | 5.25 | 157 | 29.91 | 1.58 | 0.335 | 75.3 |
| Visible at 60 FPS | 4.07 | 244 | 60.00 | 2.60 | 0.367 | 79.7 |
| Returned to 30 FPS | 4.20 | 126 | 30.00 | 2.24 | 0.364 | 79.8 |
| Manually paused | 5.25 | 0 | 0.00 | 0.07 | — | 75.4 |
| Entire desktop covered | 5.25 | 0 | 0.00 | 0.01 | — | 75.3 |

These samples come from two separate runs in the working desktop session. Other intervals in those runs lost desktop visibility and failed the visible-frame test. The real app paused then. Neither complete run passed every requested **visible** phase uninterrupted. A second mode, `--diagnostics-preview`, verifies the native desktop window’s initial placement and then moves it to a 480 × 300 point click-through test window. An uninterrupted five-phase run there measured 15.25, 29.92, 0, 59.78 and 30.00 FPS. Covering the preview with an opaque test window stopped completions. Removing the cover resumed them.

A separate AppKit process entered native full screen for nine seconds. Across 0.4-second samples the wallpaper stayed at a target of zero and its completed count stayed at 32. On exiting full screen it resumed a target of 30 and reached 73 completed frames within 1.36 seconds. The system-wide presentation flag remained false in this configuration. Per-window occlusion and Space membership supplied the necessary signal.

The measured rates count completed Metal command buffers. They do not independently measure panel presentation.

¹ Smoothed command-buffer GPU duration at the end of the interval. This excludes WindowServer composition. CPU values are process CPU time divided by elapsed wall time. No systemwide GPU percentage, hardware wattage, battery life or Energy Impact score was measured.

² Resident memory measured at the end of each interval. It is distinct from Metal's tracked allocation size.

The app extracted from the local release ZIP also ran normally in the menu bar during a three-minute observation on AC power, with the desktop alternately visible and covered. Nineteen `ps` samples spaced ten seconds apart ranged from 73.47 to 75.66 MiB RSS. The last sample was 75.59 MiB. These are short-term resident-memory observations, not a multi-hour leak test.

## Rendering, controls and packaging

- The app compiled with the standalone Apple Command Line Tools on this Mac. The source bundle contains a shared Xcode scheme. The workflow records the runner’s Xcode version and preserves its build log.
- Settings tests checked factory defaults, presets, custom palettes, save/reload, recovery of missing keys, and invalid data. A separate AppKit test invoked the actual menu actions for pause/resume, mouse interaction and Energy Saver, reopened the saved settings, then opened and closed the SwiftUI window.
- Render-policy tests exercised AC/battery switching, battery pause, full-screen detection, complete coverage, inactive display and manual pause priority with controlled inputs.
- The GPU test rendered 450 frames at 960 × 540, checked spatial/color variation and advancing output, switched resolutions and checked the white background override. Pixel comparisons exercised pointer movement, Bloom and Sunrays. The test also ran under Metal API Validation.
- An accelerated offscreen run advanced 54,000 frames in 11.35 wall seconds, equivalent to 30 simulated minutes. The first 15 simulated minutes used Balanced continuously, followed by repeated changes in grid size. Six matched Balanced samples used 8.25 MiB of Metal resources each. Test-process RSS settled near 22.4 MiB, including retained comparison images. Releasing the final High grid reduced tracked Metal allocation from 14.02 to 3.27 MiB. This run does not establish multi-day stability.
- A private GitHub-hosted macOS 15 runner built the shared Xcode project with Xcode 16.4, ran the settings and policy suites, executed all 450 GPU frames and the pixel comparisons, and verified the disk image. [Build log](https://github.com/TimTian1/FluidWallpaper-Mac/actions/runs/44873024367)
- The distribution was built as an actual arm64 Mach-O application. Both the local build and its staged package passed strict ad-hoc signature checks. The DMG passed disk-image verification. The local ZIP was expanded and launched through Launch Services. The DMG was mounted read-only and the executable compared byte-for-byte against the ZIP copy. Both project and upstream license notices are inside the app.

## Reproduce and extend

```sh
scripts/build.sh
scripts/test.sh --require-gpu
MTL_DEBUG_LAYER=1 build/tests/renderer --require-gpu
build/tests/renderer --require-gpu --soak
xcrun swiftc -swift-version 5 Sources/Controls/*.swift Tests/MenuTests.swift -o build/tests/menu
build/tests/menu
build/FluidWallpaper.app/Contents/MacOS/FluidWallpaper --diagnostics --sample-seconds 10
```

The menu test opens a real Settings window briefly. For desktop measurements, quit other copies, connect AC, keep part of the desktop exposed, and avoid opening a full-screen app during collection.

For a longer desktop run, use `--sample-seconds 600` for five ten-minute phases. Compare the process in Activity Monitor’s CPU, Memory and Energy tabs with the wallpaper visible, covered and manually paused. Fix display brightness and refresh rate, use the same applications, and record power source and visibility. Energy Impact is a relative score. Use Instruments or an appropriate external power meter if total-device watts are needed.

Remaining hardware checks include several hours or days of real-time use, hot-plug and unplug of an external display, changing Retina scale while running, real battery disconnection, lid close/wake and lock/unlock, switching Spaces and Stage Manager, and exclusive full-screen games. Check Finder selection, dragging and the Dock on those configurations. Validate Open at Login across a real login after moving the app to Applications. Registration was deliberately left at the user's existing setting. A clean Mac with a quarantined download is needed to qualify the full first-launch Gatekeeper experience.

