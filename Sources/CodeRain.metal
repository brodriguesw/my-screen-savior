#include <metal_stdlib>
using namespace metal;

vertex float4 fullscreenVertex(uint i [[vertex_id]]) {
    const float2 p[] = {float2(-1, -1), float2(3, -1), float2(-1, 3)};
    return float4(p[i], 0, 1);
}

fragment half4 phosphor(float4 pixel [[position]], device const uchar2 *grid [[buffer(0)]],
                        constant float4 &layout [[buffer(1)]], texture2d<half> atlas [[texture(0)]]) {
    // layout.xy converts pixels to cells. z is the row stride and w is the gain.
    float2 pos = pixel.xy * layout.xy;
    uint2 cell = uint2(pos);
    uchar2 data = grid[cell.y * uint(layout.z) + cell.x];
    if (!data.y) {
        return half4(0, 0, 0, 1);
    }

    // The CPU packs 16 columns and 8 rows of glyphs into the atlas.
    float2 tile = float2(data.x % 16, data.x / 16);
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    half2 ink = atlas.sample(linearSampler, (tile + fract(pos)) / float2(16, 8)).rg;

    half energy = half(data.y) / 255.h;
    half head = smoothstep(0.64h, 1.h, energy);
    half3 green = mix(half3(0.073h, 1.h, 0.32h), half3(0.62h, 1.h, 0.71h), head);
    half3 rgb = ink.r * green + ink.g * half3(0.025h, 0.46h, 0.16h);
    return half4(rgb * energy * 0.444h * half(layout.w), 1.h);
}
