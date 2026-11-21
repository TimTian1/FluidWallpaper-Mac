import Foundation
import simd

// Keep fields aligned to float4 to match Fluid.metal's constant-buffer ABI.
struct FluidEmitter {
  var motion = SIMD4<Float>.zero
  var ink = SIMD4<Float>.zero
}

struct FluidFrame {
  var simulation: SIMD4<Float>
  var lighting: SIMD4<Float>
  var background: SIMD4<Float>
  var first: FluidEmitter
  var second: FluidEmitter
  var third: FluidEmitter
  var mouse: FluidEmitter

  init(
    settings s: WallpaperSettings, dt: Float, elapsed t: Float,
    width: Int, height: Int, pointer: SIMD2<Float>?, pointerSpeed: SIMD2<Float>
  ) {
    simulation = SIMD4(dt, t, Float(s.diffusion), Float(width) / Float(height))
    lighting = SIMD4(
      s.bloomEnabled ? Float(s.bloomStrength) : 0,
      s.sunraysEnabled ? Float(s.sunraysStrength) : 0, 0, 0)
    background = Self.rgb(s.background)
    let palette = s.palette
    func inkColor(_ phase: Float) -> SIMD4<Float> {
      guard !palette.isEmpty else { return SIMD4(0.05, 0.5, 1, 1) }
      let cycle = phase.truncatingRemainder(dividingBy: Float(palette.count))
      let i = Int(cycle)
      let blend = cycle - Float(i)
      return simd_mix(
        Self.rgb(palette[i]), Self.rgb(palette[(i + 1) % palette.count]),
        SIMD4(repeating: blend * blend * (3 - 2 * blend)))
    }
    let phase = t * Float(s.colorSpeed) * 0.13
    func source(_ i: Float) -> FluidEmitter {
      let a = t * (0.16 + i * 0.015) + i * 2.1
      let b = t * (0.21 - i * 0.01) + i * 2.3
      let x = 0.5 + 0.32 * sin(a) + 0.055 * sin(2.7 * b)
      let y = 0.5 + 0.32 * cos(b) + 0.05 * cos(2.2 * a)
      let scale = Float(min(width, height))
      var color = inkColor(phase + i * 1.35)
      color.w = 0.039 + i * 0.004
      return FluidEmitter(
        motion: SIMD4(
          x, y, scale * (0.38 * cos(a) + 0.25 * sin(2 * b)),
          scale * (-0.44 * sin(b) + 0.28 * cos(2 * a))), ink: color)
    }
    first = source(0)
    second = source(1)
    third = source(2)
    mouse = FluidEmitter()
    if let position = pointer, s.mouseEnabled {
      // Weight dye by motion, so a parked cursor leaves no persistent spot.
      let amount = min(2.0, simd_length(pointerSpeed) * 2.8)
      let grid = SIMD2(Float(width), Float(height))
      let force = simd_clamp(
        pointerSpeed * grid * Float(s.mouseStrength) * 13,
        SIMD2(repeating: -1800), SIMD2(repeating: 1800))
      var color = (s.fixedMouseColor.map(Self.rgb) ?? inkColor(phase + 0.7)) * amount
      color.w = Float(s.mouseRadius)
      mouse = FluidEmitter(motion: SIMD4(position.x, position.y, force.x, force.y), ink: color)
    }
  }

  private static func rgb(_ color: RGBColor) -> SIMD4<Float> {
    SIMD4(Float(color.red), Float(color.green), Float(color.blue), 1)
  }
}
