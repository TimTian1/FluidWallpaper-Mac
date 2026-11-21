import CoreGraphics
import simd

struct PointerImpulse {
  let position: SIMD2<Float>
  let velocity: SIMD2<Float>
}

// Track global display points so moving to a different display, resizing a desktop, or
// resuming a paused surface never turns an old position into a new velocity impulse.
struct PointerMotion {
  private var lastPoint: CGPoint?
  private var lastViewport: CGRect?
  private var lastTime: Double?
  private var lastPointWasExposed = false

  mutating func reset() { self = Self() }

  mutating func sample(
    at point: CGPoint, in viewport: CGRect, time: Double,
    isDesktop: (CGPoint) -> Bool
  ) -> PointerImpulse? {
    guard !viewport.isEmpty, viewport.contains(point) else {
      reset()
      return nil
    }
    let previous = lastPoint
    let previousTime = lastTime
    let previousWasExposed = lastPointWasExposed
    let sameViewport = lastViewport == viewport
    lastPoint = point
    lastTime = time
    lastViewport = viewport
    guard sameViewport, let previous, let previousTime else {
      lastPointWasExposed = false
      return nil
    }
    let interval = time - previousTime
    guard interval > 0, interval <= 0.15 else {
      lastPointWasExposed = false
      return nil
    }
    guard point != previous else { return nil }
    lastPointWasExposed = isDesktop(point)
    guard lastPointWasExposed, previousWasExposed else { return nil }

    let dx = point.x - previous.x
    let dy = point.y - previous.y
    let distance = hypot(dx, dy)
    // Drop warps and very fast sample-to-sample jumps. Inject only at the observed
    // endpoint. Intermediate checks prevent a sampled path from bridging a window.
    let maxStep = min(96, min(viewport.width, viewport.height) * 0.12)
    guard distance <= maxStep else { return nil }
    let steps = max(1, Int(ceil(distance / 24)))
    for i in 0..<steps {
      let f = CGFloat(i) / CGFloat(steps)
      // Also check the old endpoint. A window can appear beneath a stationary cursor.
      guard isDesktop(CGPoint(x: previous.x + f * dx, y: previous.y + f * dy)) else { return nil }
    }
    let position = SIMD2(
      Float((point.x - viewport.minX) / viewport.width),
      Float(1 - (point.y - viewport.minY) / viewport.height))
    var velocity = SIMD2(Float(dx / viewport.width), Float(-dy / viewport.height)) / Float(interval)
    // WindowServer provides point-in-time hits. Bound the impulse even when crossing
    // a sliver between probes or receiving a batch of trackpad events.
    let speed = simd_length(velocity)
    if speed > 1.5 { velocity *= 1.5 / speed }
    return PointerImpulse(position: position, velocity: velocity)
  }
}
