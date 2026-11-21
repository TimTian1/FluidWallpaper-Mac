import CoreGraphics
import simd

@main
enum PointerMotionTests {
  static func main() {
    let display = CGRect(x: -1200, y: 40, width: 1200, height: 800)
    var tracker = PointerMotion()
    var time = 0.0
    var probes = 0
    var covered = CGRect.null
    func sample(_ x: CGFloat, _ y: CGFloat = 400, viewport: CGRect = display) -> PointerImpulse? {
      time += 1.0 / 30
      return tracker.sample(at: CGPoint(x: x, y: y), in: viewport, time: time) {
        probes += 1
        return !covered.contains($0)
      }
    }
    precondition(sample(-800) == nil)
    for _ in 0..<30 { precondition(sample(-800) == nil) }
    precondition(probes == 0, "Idle pointer queried WindowServer")
    precondition(sample(-796) == nil)  // Prime eligibility following launch.
    let desktop = sample(-792)!
    precondition(abs(desktop.velocity.x - 0.1) < 0.001)
    precondition(abs(desktop.position.y - 0.55) < 0.001)
    covered = CGRect(x: -790, y: 300, width: 80, height: 200)
    precondition(sample(-780) == nil)
    precondition(sample(-740) == nil)
    let prior = probes
    for _ in 0..<30 { precondition(sample(-740) == nil) }
    precondition(probes == prior)
    precondition(sample(-700) == nil, "Crossing back from a window produced a jump")
    precondition(sample(-699) != nil)
    // Narrow, intervening window; current and previous endpoints are exposed.
    covered = CGRect(x: -678, y: 300, width: 20, height: 200)
    precondition(sample(-627) == nil)
    precondition(sample(-624) != nil)
    // New window covers the previous location while the pointer is parked there.
    covered = CGRect(x: -626, y: 395, width: 3, height: 10)
    precondition(sample(-621) == nil)
    covered = .null
    precondition(sample(-100) == nil, "Cursor warp produced an impulse")
    time += 1
    precondition(sample(-99) == nil, "Long frame stall produced an impulse")
    precondition(sample(-95) == nil)
    precondition(sample(-94) != nil)
    let differentDisplay = CGRect(x: -1000, y: 10, width: 1400, height: 880)
    precondition(sample(-90, viewport: differentDisplay) == nil)
    precondition(sample(3000) == nil)
    precondition(sample(-89) == nil)
    tracker.reset()
    precondition(sample(-80) == nil)
    precondition(sample(-79) == nil)
    precondition(simd_length(sample(-5)!.velocity) <= 1.50001)
    print(
      "PASS desktop motion eligibility, stationary lookup suppression, boundary and warp handling")
  }
}
