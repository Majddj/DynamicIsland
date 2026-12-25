#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[stitchable]] float2 glassRefraction(float2 position, float2 size, float strength) {
    float2 uv = (position / size) * 2.0 - 1.0;
    float dist = dot(uv, uv);
    float2 offset = uv * dist * strength;
    return position - offset;
}
