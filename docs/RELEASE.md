Version 0.3.0 adds stateful switches to the square desktop widgets. Playback, Mouse, Bloom and Sunrays now show a label, a moving thumb and a colored track. A checkmark identifies the selected palette, FPS and quality. The Custom tile shows the four saved colors. Changes made in the app also update the widget. Existing small and large widgets use the same identity as in 0.2.0.

At 3024 × 1964 on an M5 Max, GPU rendering time per frame fell 5.3–5.8% across Eco, Balanced and High. All 84 full-frame comparisons matched v0.2.0 byte for byte. The renderer also saves 160–320 KiB of GPU texture allocations per screen. Test procedure and results are in docs/VALIDATION.md.

The desktop widgets require macOS 14 or later. The wallpaper continues to accept mouse movement on exposed desktop space, the Dock and the top menu bar.

Native interactive fluid wallpaper for Apple Silicon, targeting macOS 13 and later. This preview includes the Metal solver, desktop windows, Neon/Tide/Ember/custom palettes, pointer interaction, 15/30/60 FPS settings, power policies and native menu-bar controls.

Download the arm64 DMG and drag FluidWallpaper to Applications, or expand the application ZIP. Compare your download against SHA256SUMS.txt. Launch the app and use the wave icon in the menu bar. The app is ad-hoc signed and has no Apple notarization. Source build instructions and app-specific Gatekeeper guidance are in the README.

Full-screen, lock and desktop visibility signals vary by macOS release and desktop configuration. See docs/VALIDATION.md for hardware measurements and outstanding tests. The minimum deployment target does not imply qualification on every supported OS release.

