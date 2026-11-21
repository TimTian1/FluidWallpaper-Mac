# Desktop and rendering design

The reference is Pavel Dobryakov’s simulation, revision `a2d2929`. Its entry point loads a canvas, the bundled dat.gui library, JavaScript shader strings and optional web analytics. Its solver computes curl and confinement, divergence, iterated pressure, gradient subtraction and advection before display processing. This port retains those numerical stages. It combines injection and transport, adjusts solver iterations by grid size and computes light spread on small textures. Web controls, analytics, promotional links and web assets are omitted. [Original source and license](https://github.com/PavelDoGreat/WebGL-Fluid-Simulation/tree/a2d292931f19d9b3b9f564e23e6c32729d2121c3)

| Option considered | Implementation and maintenance | Performance and compatibility considerations |
| --- | --- | --- |
| Swift + WKWebView/WebGL | Fastest reuse of the JS/GLSL solver. Requires a native bridge for cursor, power policy, settings and lifecycle. WebKit owns additional process and scheduling behavior. | Available on the target OS. Browser scheduling and context loss add variables for an always-on desktop surface. |
| Swift + native Metal | Port the existing passes to Metal Shading Language, maintain texture layouts and verify each pass on hardware. Swift owns scheduling and all GPU resources. | Provides control over drawable size, frame limits, command timing and pause behavior. The present release targets Apple Silicon. |
| Native OpenGL | Retain much of the shader structure while replacing the browser context and input. | Apple deprecated OpenGL on macOS. It adds a long-term maintenance dependency for a new Apple Silicon application. |

Metal was selected for control over power state and presentation. The alternatives were assessed architecturally. No side-by-side power or speed benchmark was performed.

The standard wallpaper setter accepts an image URL. The app uses a live borderless window on each display at one level above the desktop background and below desktop icons. The windows reject clicks and keyboard focus, join desktop Spaces, and do not participate in normal window cycling. macOS owns window compositing, Mission Control and full-screen transitions. [Apple’s desktop image API](https://developer.apple.com/documentation/appkit/nsworkspace/setdesktopimageurl(_:for:options:)) · [Window collection behavior](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallspaces)

The app listens for workspace and IOKit changes. The lock notification names and initial lock flag are best-effort signals whose availability can vary. Sleep, session activity and window coverage provide additional inputs. No privileged API enumerates other applications or records their contents. On multiple screens, occlusion is evaluated independently. A paused view keeps its last frame and simulation state resident, avoiding texture churn on resume. Quitting destroys the windows and the OS reclaims their resources.


The square WidgetKit extension supplies static command tiles as SwiftUI links. Launch Services sends each allowlisted URL to the host, including events received before its settings store is ready. The host owns preference writes. Widget snapshots require no second preferences store, network access, App Group or recurring timeline refreshes.
