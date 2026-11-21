// Solver adapted from WebGL Fluid Simulation, Copyright (c) 2017 Pavel Dobryakov.
// Distributed under the MIT license. See the third-party notice.
#include <metal_stdlib>
using namespace metal;

struct Emitter {
    float4 motion; // normalized center, velocity impulse in grid cells/sec
    float4 ink;    // RGB, Gaussian radius measured relative to the screen height
};
struct Frame {
    float4 simulation; // simulation dt, elapsed simulation time, dye diffusion, aspect
    float4 lighting;   // bloom, rays, reserved, reserved
    float4 background;
    Emitter first, second, third, mouse;
};

typedef texture2d<float, access::read> Source;
typedef texture2d<float, access::write> Target;
typedef texture2d<float, access::sample> Field;
constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);

inline bool outside(uint2 p, Target t) { return p.x >= t.get_width() || p.y >= t.get_height(); }
inline float2 center(uint2 p, Target t) { return (float2(p) + 0.5) / float2(t.get_width(), t.get_height()); }
inline float4 neighbor(Source t, uint2 p, int dx, int dy) {
    int2 q = clamp(int2(p) + int2(dx, dy), int2(0), int2(t.get_width() - 1, t.get_height() - 1));
    return t.read(uint2(q));
}
inline float gaussian(float2 uv, Emitter e, float aspect) {
    float2 r = (uv - e.motion.xy) * float2(aspect, 1);
    return exp(-dot(r, r) / max(0.000001, e.ink.w * e.ink.w));
}

kernel void seedVelocity(Target out [[texture(0)]], uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 uv = center(p, out);
    float2 swirl = float2(sin(uv.y * 14 + cos(uv.x * 7)), cos(uv.x * 14 + sin(uv.y * 9)));
    out.write(float4(12 * swirl, 0, 0), p);
}
kernel void seedDye(Target out [[texture(0)]], constant Frame &f [[buffer(0)]],
                    uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 uv = center(p, out);
    // Fold an initial sheet of dye; subsequent frames transport it with the velocity field.
    float2 q = uv;
    for (int i = 0; i < 3; ++i) {
        q += 0.11 * float2(sin(6.7 * q.y + i * 1.3), cos(6.3 * q.x - i * 1.7));
    }
    float bands = exp(-abs(sin(q.y * 7.4 + q.x * 2.7)) * 5);
    float ridge = 0.5 + 0.5 * cos(19 * q.y + 11 * q.x);
    float3 ink = mix(f.first.ink.rgb, f.second.ink.rgb, smoothstep(-0.7, 0.7, sin(q.x * 7.1)));
    ink = mix(ink, f.third.ink.rgb, ridge * 0.7);
    out.write(float4(ink * bands * (0.16 + ridge * 0.53), 1), p);
}
kernel void zeroField(Target out [[texture(0)]], uint2 p [[thread_position_in_grid]]) {
    if (!outside(p, out))
        out.write(0, p);
}
kernel void curlField(Source v [[texture(0)]], Target out [[texture(1)]],
                      uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float curl =
        neighbor(v, p, 1, 0).y - neighbor(v, p, -1, 0).y - neighbor(v, p, 0, 1).x + neighbor(v, p, 0, -1).x;
    out.write(float4(curl * 0.5), p);
}
kernel void confine(Source v [[texture(0)]], Source curl [[texture(1)]], Target out [[texture(2)]],
                    constant Frame &f [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 dir = float2(abs(neighbor(curl, p, 0, 1).x) - abs(neighbor(curl, p, 0, -1).x),
                        abs(neighbor(curl, p, -1, 0).x) - abs(neighbor(curl, p, 1, 0).x));
    float2 force = dir / (length(dir) + 0.0001) * 23.0 * curl.read(p).x;
    out.write(float4(clamp(v.read(p).xy + f.simulation.x * force, -400.0, 400.0), 0, 0), p);
}
kernel void divergenceField(Source v [[texture(0)]], Target out [[texture(1)]],
                            uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 velocity = v.read(p).xy;
    float left = p.x == 0 ? -velocity.x : neighbor(v, p, -1, 0).x;
    float right = p.x + 1 == v.get_width() ? -velocity.x : neighbor(v, p, 1, 0).x;
    float top = p.y == 0 ? -velocity.y : neighbor(v, p, 0, -1).y;
    float bottom = p.y + 1 == v.get_height() ? -velocity.y : neighbor(v, p, 0, 1).y;
    out.write(float4((right - left + bottom - top) * 0.5), p);
}
kernel void pressureStep(Source pressure [[texture(0)]], Source div [[texture(1)]], Target out [[texture(2)]],
                         constant float &priorWeight [[buffer(1)]], uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float sum = neighbor(pressure, p, -1, 0).x + neighbor(pressure, p, 1, 0).x +
                neighbor(pressure, p, 0, -1).x + neighbor(pressure, p, 0, 1).x;
    out.write(float4((sum * priorWeight - div.read(p).x) * 0.25), p);
}
kernel void project(Source v [[texture(0)]], Source pressure [[texture(1)]], Target out [[texture(2)]],
                    uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 grad = float2(neighbor(pressure, p, 1, 0).x - neighbor(pressure, p, -1, 0).x,
                         neighbor(pressure, p, 0, 1).x - neighbor(pressure, p, 0, -1).x);
    out.write(float4(v.read(p).xy - grad, 0, 0), p);
}
kernel void transportVelocity(Field v [[texture(0)]], Target out [[texture(1)]],
                              constant Frame &f [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 uv = center(p, out);
    float2 cell = 1.0 / float2(v.get_width(), v.get_height());
    float2 from = uv - f.simulation.x * v.sample(linearSampler, uv).xy * cell;
    float2 velocity = v.sample(linearSampler, from).xy / (1 + 0.25 * f.simulation.x);
    Emitter emitters[] = {f.first, f.second, f.third, f.mouse};
    for (int i = 0; i < 4; ++i) {
        Emitter e = emitters[i];
        velocity += gaussian(uv, e, f.simulation.w) * e.motion.zw * f.simulation.x;
    }
    out.write(float4(clamp(velocity, -400.0, 400.0), 0, 0), p);
}
kernel void transportDye(Field v [[texture(0)]], Field dye [[texture(1)]], Target out [[texture(2)]],
                         constant Frame &f [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 uv = center(p, out);
    float2 from =
        uv - f.simulation.x * v.sample(linearSampler, uv).xy / float2(v.get_width(), v.get_height());
    float2 pixel = 1.0 / float2(dye.get_width(), dye.get_height());
    float3 ink = dye.sample(linearSampler, from).rgb;
    float weight = min(0.24, 2.2 * f.simulation.z * f.simulation.x);
    if (weight > 0) {
        float3 sum = dye.sample(linearSampler, from + float2(pixel.x, 0)).rgb +
                     dye.sample(linearSampler, from - float2(pixel.x, 0)).rgb +
                     dye.sample(linearSampler, from + float2(0, pixel.y)).rgb +
                     dye.sample(linearSampler, from - float2(0, pixel.y)).rgb;
        ink += weight * (sum - 4 * ink);
    }
    ink /= 1 + 0.21 * f.simulation.x;
    Emitter emitters[] = {f.first, f.second, f.third, f.mouse};
    for (int i = 0; i < 4; ++i) {
        Emitter e = emitters[i];
        ink += f.simulation.x * 2.5 * gaussian(uv, e, f.simulation.w) * e.ink.rgb;
    }
    out.write(float4(min(ink, 5.0), 1), p);
}
// Effects run at a fraction of dye resolution. Alpha carries the radial light mask.
kernel void highlights(Field dye [[texture(0)]], Target out [[texture(1)]],
                       uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float3 c = dye.sample(linearSampler, center(p, out)).rgb;
    float br = max(c.r, max(c.g, c.b));
    out.write(float4(c * smoothstep(0.13, 0.85, br), 1 - min(0.8, br)), p);
}
inline float3 blur(Field t, float2 uv, float2 step) {
    return t.sample(linearSampler, uv).rgb * 0.24 +
           (t.sample(linearSampler, uv + step * 1.45).rgb + t.sample(linearSampler, uv - step * 1.45).rgb) *
               0.28 +
           (t.sample(linearSampler, uv + step * 3.42).rgb + t.sample(linearSampler, uv - step * 3.42).rgb) *
               0.10;
}
kernel void lightSpread(Field mask [[texture(0)]], Target out [[texture(1)]], constant Frame &f [[buffer(0)]],
                        uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 uv = center(p, out);
    float3 bloom = 0;
    if (f.lighting.x > 0)
        bloom = blur(mask, uv, float2(1.8 / mask.get_width(), 0));
    float ray = 0;
    if (f.lighting.y > 0) {
        float2 delta = (uv - 0.5) * 0.035;
        float2 pos = uv;
        float density = 1.0;
        for (int i = 0; i < 10; i++) {
            pos -= delta;
            ray += mask.sample(linearSampler, pos).a * density;
            density *= 0.92;
        }
        ray /= 7.07;
    }
    out.write(float4(bloom, ray), p);
}
kernel void finishLight(Field spread [[texture(0)]], Target out [[texture(1)]],
                        constant Frame &f [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    if (outside(p, out))
        return;
    float2 uv = center(p, out);
    float3 bloom = f.lighting.x > 0 ? blur(spread, uv, float2(0, 1.8 / spread.get_height())) : float3(0);
    out.write(float4(bloom, spread.sample(linearSampler, uv).a), p);
}
struct Vertex {
    float4 position [[position]];
    float2 uv;
};
vertex Vertex fullscreen(uint index [[vertex_id]]) {
    float2 uv = float2((index << 1) & 2, index & 2);
    return {float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv};
}
fragment float4 displayFluid(Vertex in [[stage_in]], Field dye [[texture(0)]], Field fx [[texture(1)]],
                             constant Frame &f [[buffer(0)]]) {
    float3 ink = dye.sample(linearSampler, in.uv).rgb;
    if (f.lighting.x > 0 || f.lighting.y > 0) {
        float4 glow = fx.sample(linearSampler, in.uv);
        ink += glow.rgb * f.lighting.x * 0.8;
        ink *= mix(1.0, 0.50 + 0.85 * glow.a, f.lighting.y);
    }
    // Use a shoulder for HDR dye concentrations, with true black in empty regions.
    float3 mapped = ink * 1.65 / (0.63 + ink);
    return float4(saturate(f.background.rgb + (1 - f.background.rgb) * mapped), 1);
}
