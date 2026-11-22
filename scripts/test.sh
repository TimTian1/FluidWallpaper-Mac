#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tests
xcrun swiftc -swift-version 5 -D SETTINGS_TESTS Sources/Controls/WallpaperSettings.swift Tests/SettingsTests.swift -o build/tests/settings
build/tests/settings
xcrun swiftc -swift-version 5 Sources/Controls/WallpaperSettings.swift Sources/Desktop/WidgetCommand.swift Tests/WidgetCommandTests.swift -o build/tests/widget-commands
build/tests/widget-commands
xcrun swiftc -swift-version 5 Shared/WidgetControlState.swift Sources/Controls/WallpaperSettings.swift Sources/Desktop/WidgetStatePublisher.swift Tests/WidgetStateTests.swift -o build/tests/widget-state
build/tests/widget-state
xcrun swiftc -swift-version 5 Sources/Controls/WallpaperSettings.swift Sources/Desktop/RenderPolicy.swift Tests/RenderPolicyTests.swift -o build/tests/policy
build/tests/policy
xcrun swiftc -swift-version 5 Sources/Desktop/DesktopHitTest.swift Tests/DesktopReceiverTests.swift -o build/tests/desktop-receivers
build/tests/desktop-receivers
xcrun swiftc -swift-version 5 Sources/Renderer/PointerMotion.swift Tests/PointerMotionTests.swift -o build/tests/pointer
build/tests/pointer
xcrun swiftc -swift-version 5 -O Sources/Controls/WallpaperSettings.swift Sources/Renderer/{FluidFrame,FluidSolver}.swift Tests/RendererTests.swift -o build/tests/renderer
build/tests/renderer "$@"

