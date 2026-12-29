// The orb's swarm, drawn on the GPU (Dylan, 2026-12-26: "1500 points. Ice
// blue. and swarm + orb", version C of the denser-orb mockup). The points
// and the lines between them never change; each frame only the turn, the
// voice and the look come in as a few numbers (see OrbSwarm.swift for the
// slots), and these functions place every point and line from them.
#include <metal_stdlib>
using namespace metal;

// Slots in the per-frame numbers (OrbSwarm.swift `uniforms`).
//  u[0..2] the turn, as the three columns of a rotation
//  u[3] view width, height, centre x, y (pixels)
//  u[4] shell radius, side (pixels), time (s), Jarvis's voice
//  u[5] line voice boost, wobble on (0/1), back half (1) or front (0), pixels per point
//  u[6] point colour, alpha scale
//  u[7] line colour, alpha scale
//  u[8] line opacity base, line opacity per nearness

struct SwarmPoint {
    float4 pos;    // x, y, z on the unit ball (tilted), size factor
    float4 extra;  // wobble phase, distance from the centre
};

struct Out {
    float4 position [[position]];
    float2 uv;        // -1..1 across the sprite or the line
    float alpha;
    float3 color;
    float edge;       // a line's half width in pixels (0 for a point)
};

/// A ball point turned and wobbled into pixels; z stays on the unit scale.
static float3 place(SwarmPoint p, constant float4 *u) {
    float3x3 turn = float3x3(u[0].xyz, u[1].xyz, u[2].xyz);
    float3 q = turn * p.pos.xyz;
    float t = u[4].z;
    float jarvis = u[4].w;
    float w = 1.0;
    if (u[5].y > 0.5) {
        // A slow shimmer per point, and a ripple outward while Jarvis talks.
        w = 1.0 + 0.018 * sin(t * 1.6 + p.extra.x) + jarvis * 0.10 * sin(p.extra.y * 9.0 - t * 7.0);
    }
    float r = u[4].x;
    return float3(u[3].z + q.x * r * w, u[3].w + q.y * r * w, q.z);
}

/// Pixels to clip space.
static float4 clip(float2 px, constant float4 *u) {
    return float4(px.x / u[3].x * 2.0 - 1.0, 1.0 - px.y / u[3].y * 2.0, 0.0, 1.0);
}

/// Off screen: a point or line on the half not being drawn.
static Out hidden() {
    Out o;
    o.position = float4(-2.0, -2.0, 0.0, 1.0);
    o.uv = float2(0.0);
    o.alpha = 0.0;
    o.color = float3(0.0);
    o.edge = 0.0;
    return o;
}

// The four corners of a quad drawn as a triangle strip.
constant float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };

/// One glowing point: bigger and brighter the nearer it is.
vertex Out swarmPointVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                            constant SwarmPoint *points [[buffer(0)]],
                            constant float4 *u [[buffer(1)]]) {
    SwarmPoint p = points[iid];
    float3 s = place(p, u);
    bool back = u[5].z > 0.5;
    if ((s.z < 0.0) != back) { return hidden(); }
    float near = (s.z + 1.0) * 0.5;
    float side = u[4].y / u[5].w;  // in points, as the mockup measures it
    float d = (1.8 + near * 3.2) * p.pos.w * sqrt(side / 430.0) * 1.25 * u[5].w;
    float2 c = corners[vid];
    Out o;
    o.position = clip(s.xy + c * d * 0.5, u);
    o.uv = c;
    o.alpha = min(1.0, 0.16 + near * 0.72) * u[6].w;
    o.color = u[6].xyz;
    o.edge = 0.0;
    return o;
}

/// The point's soft glow (the mockup's sprite: 1, .85 at .22, .22 at .45, 0).
fragment float4 swarmPointFragment(Out in [[stage_in]]) {
    float d = length(in.uv);
    if (d >= 1.0) { discard_fragment(); }
    float a;
    if (d < 0.22) {
        a = mix(1.0, 0.85, d / 0.22);
    } else if (d < 0.45) {
        a = mix(0.85, 0.22, (d - 0.22) / 0.23);
    } else {
        a = mix(0.22, 0.0, (d - 0.45) / 0.55);
    }
    a *= in.alpha;
    return float4(in.color * a, a);
}

/// One faint line between neighbours, sorted into three depth bands like
/// the mockup, a little wider and brighter the nearer it is.
vertex Out swarmLineVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                           constant SwarmPoint *points [[buffer(0)]],
                           constant float4 *u [[buffer(1)]],
                           constant uint2 *edges [[buffer(2)]]) {
    uint2 e = edges[iid];
    float3 a = place(points[e.x], u);
    float3 b = place(points[e.y], u);
    float z = (a.z + b.z) * 0.5;
    bool back = u[5].z > 0.5;
    if ((z < 0.0) != back) { return hidden(); }
    float band = min(2.0, floor(abs(z) * 3.0));
    float near = back ? 0.5 - (band + 0.5) / 6.0 : 0.5 + (band + 0.5) / 6.0;
    float half_w = (0.5 + near * 0.4) * 0.5 * u[5].w;
    float2 along = b.xy - a.xy;
    float len = max(length(along), 0.001);
    float2 n = float2(-along.y, along.x) / len;
    float2 c = corners[vid];
    float2 base = c.y < 0.0 ? a.xy : b.xy;
    // One pixel more on each side, faded off in the fragment.
    float reach = half_w + 1.0;
    Out o;
    o.position = clip(base + n * c.x * reach, u);
    o.uv = float2(c.x * reach, 0.0);
    o.alpha = (u[8].x + near * u[8].y) * (1.0 + u[5].x * 0.8) * u[7].w;
    o.color = u[7].xyz;
    o.edge = half_w;
    return o;
}

/// The line's colour, its edges smoothed over a pixel.
fragment float4 swarmLineFragment(Out in [[stage_in]]) {
    float cover = clamp(in.edge + 0.5 - abs(in.uv.x), 0.0, 1.0);
    float a = in.alpha * cover;
    return float4(in.color * a, a);
}

// The round things drawn from a short list each frame: the glow behind the
// swarm, the glass core and its halo and shine, and the orbiting dots.
struct Disc {
    float4 box;    // centre x, y, radius x, y (pixels)
    float4 color;  // colour, alpha
    float4 kind;   // kind, then up to three numbers for it
};

struct DiscOut {
    float4 position [[position]];
    float2 uv;
    float2 radius;
    float4 color;
    float4 kind;
};

vertex DiscOut discVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                          constant Disc *discs [[buffer(0)]],
                          constant float4 *u [[buffer(1)]]) {
    Disc d = discs[iid];
    float2 c = corners[vid];
    // A pixel of room for the smoothed rims.
    float2 reach = d.box.zw + 1.0;
    DiscOut o;
    o.position = clip(d.box.xy + c * reach, u);
    o.uv = c * reach / d.box.zw;
    o.radius = d.box.zw;
    o.color = d.color;
    o.kind = d.kind;
    return o;
}

/// Kinds: 0 the swarm's glow (alpha at the centre in kind.y, at half way in
/// kind.z), 1 a halo fading from kind.y of the way out to the rim, 2 a solid
/// disc, 3 a ring kind.y pixels wide, 4 the glass core (voice in kind.y,
/// pixels per point in kind.z).
fragment float4 discFragment(DiscOut in [[stage_in]]) {
    float d = length(in.uv);
    float px = 1.0 / max(min(in.radius.x, in.radius.y), 1.0);
    int kind = int(in.kind.x + 0.5);
    float3 color = in.color.rgb;
    float a = 0.0;
    if (kind == 0) {
        float centre = in.kind.y, half_way = in.kind.z;
        a = d < 0.5 ? mix(centre, half_way, d / 0.5) : mix(half_way, 0.0, min(1.0, (d - 0.5) / 0.5));
    } else if (kind == 1) {
        float start = in.kind.y;
        a = d < start ? 1.0 : max(0.0, 1.0 - (d - start) / max(1.0 - start, 0.001));
        a *= step(d, 1.0);
    } else if (kind == 2) {
        a = clamp((1.0 - d) / px + 0.5, 0.0, 1.0);
    } else if (kind == 3) {
        // The ring's centre line sits half its width inside the rim.
        float width = in.kind.y * px;
        float line = 1.0 - width * 0.5;
        a = clamp((width * 0.5 - abs(d - line)) / px + 0.5, 0.0, 1.0);
    } else {
        // The glass: white at the heart while he talks, the glow colour
        // through the body, faint at the rim, with a thin white rim line.
        float voice = in.kind.y;
        float inside = clamp((1.0 - d) / px + 0.5, 0.0, 1.0);
        float3 white = float3(1.0);
        float3 fill;
        float fa;
        if (d < 0.5) {
            float k = d / 0.5;
            fill = mix(white, color, k);
            fa = mix(voice * 0.35, 0.35 + voice * 0.45, k);
        } else {
            fill = color;
            fa = mix(0.35 + voice * 0.45, 0.08 + voice * 0.18, (d - 0.5) / 0.5);
        }
        // A rim line one point wide (kind.z pixels) just inside the edge.
        float rw = max(in.kind.z, 1.0) * px;
        float rim = clamp((rw * 0.5 - abs(d - (1.0 - rw * 0.5))) / px + 0.5, 0.0, 1.0) * (0.35 + voice * 0.3);
        float3 premul = fill * fa * inside;
        float alpha = fa * inside;
        // The rim goes over the fill.
        premul = white * rim + premul * (1.0 - rim);
        alpha = rim + alpha * (1.0 - rim);
        return float4(premul, alpha);
    }
    a *= in.color.a;
    return float4(color * a, a);
}
