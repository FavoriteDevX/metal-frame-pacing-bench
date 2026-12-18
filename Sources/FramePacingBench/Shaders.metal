#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float phase;
    float aspectRatio;
    uint gpuStressIterations;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(uint vertexID [[vertex_id]]) {
    float2 positions[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    
    VertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.uv = positions[vertexID] * 0.5 + 0.5;
    return out;
}

fragment float4 fragment_main(VertexOut in [[stage_in]],
                              constant Uniforms &u [[buffer(0)]]) {
    // Controlled ALU load to observe GPU frequency scaling (DVFS) behavior
    float acc = 0.0;
    for (uint i = 0; i < u.gpuStressIterations; ++i) {
        acc += sin(in.uv.x * 12.566 + float(i) * 0.01) * cos(in.uv.y * 12.566);
    }
    float microTint = clamp(acc * 0.0001, -0.02, 0.02);

    // High-contrast vertical moving bar (UFO-style cadence test)
    float barPos = fract(u.phase);
    float dist = abs(in.uv.x - barPos);
    // Wrap-around distance
    dist = min(dist, 1.0 - dist);

    // Thin crisp bar + reference grid lines
    float bar = smoothstep(0.008, 0.006, dist);
    float grid = step(0.98, fract(in.uv.x * 20.0)) * 0.15;

    // Color alternates slightly per band to expose frame drops visually
    float3 baseColor = float3(0.06, 0.07, 0.09) + microTint;
    float3 barColor = (in.uv.y > 0.5) ? float3(0.0, 0.95, 0.75) : float3(1.0, 0.35, 0.25);

    float3 color = mix(baseColor + grid, barColor, bar);
    return float4(color, 1.0);
}
