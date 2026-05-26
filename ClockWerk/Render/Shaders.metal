#include <metal_stdlib>
using namespace metal;

// MARK: - Common

struct FullscreenVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenVertexOut fullscreen_vertex(uint vid [[vertex_id]]) {
    // Full-screen triangle trick — 3 vertices cover the whole viewport
    float2 positions[3] = { float2(-1, -1), float2( 3, -1), float2(-1,  3) };
    float2 uvs[3]       = { float2( 0,  1), float2( 2,  1), float2( 0, -1) };
    FullscreenVertexOut out;
    out.position = float4(positions[vid], 0, 1);
    out.uv       = uvs[vid];
    return out;
}

// MARK: - Background

struct BackgroundUniforms {
    float4 color0;     // gradient stop 0 OR solid color
    float4 color1;     // gradient stop 1
    float angle;       // radians, for gradient
    int mode;          // 0=solid, 1=gradient, 2=texture
};

fragment float4 background_fragment(
    FullscreenVertexOut in [[stage_in]],
    constant BackgroundUniforms& u [[buffer(0)]],
    texture2d<float> tex [[texture(0)]],
    sampler s [[sampler(0)]]
) {
    if (u.mode == 0) {
        return u.color0;
    } else if (u.mode == 1) {
        float2 dir = float2(cos(u.angle), sin(u.angle));
        float t = dot(in.uv - 0.5, dir) + 0.5;
        return mix(u.color0, u.color1, saturate(t));
    } else {
        // Sampled texture (wallpaper or image)
        float2 sampleUV = float2(in.uv.x, 1.0 - in.uv.y);
        return tex.sample(s, sampleUV);
    }
}

// MARK: - Video

struct VideoUniforms {
    float2 viewportSize;          // pixel size of render target
    float2 videoRectOrigin;       // top-left of video rect, in viewport pixels (Y-down)
    float2 videoRectSize;         // video rect size in pixels
    float cornerRadius;           // in pixels
    float shadowRadius;           // in pixels, 0 = no shadow
    float shadowOpacity;          // 0..1
    float videoSamplingScale;     // zoom factor (1.0 = no zoom)
    float2 videoSamplingOffset;   // focus point in normalised [0,1] video coords
    float2 motionBlurVec;         // displacement in `local` (sampling) space across the exposure window
    float _pad0;
    float _pad1;
};

// Signed distance to a rounded rectangle
inline float sdRoundedBox(float2 p, float2 halfSize, float r) {
    float2 q = abs(p) - halfSize + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

fragment float4 video_fragment(
    FullscreenVertexOut in [[stage_in]],
    constant VideoUniforms& u [[buffer(0)]],
    texture2d<float> videoTex [[texture(0)]],
    sampler s [[sampler(0)]]
) {
    // Pixel coordinate in viewport space (Y-down).
    // in.uv is already Y-down (0,0 top-left → 1,1 bottom-right) from the fullscreen-
    // triangle vertex setup. videoRectOrigin (computed in Swift) is also Y-down, and
    // a CVPixelBuffer-backed MTLTexture samples with (0,0) at the top of the image.
    // No Y flip needed — flipping it inverts the texture sampling vertically.
    float2 fragPixel = in.uv * u.viewportSize;

    // Video rect center + half-size
    float2 center = u.videoRectOrigin + u.videoRectSize * 0.5;
    float2 halfSize = u.videoRectSize * 0.5;

    // Signed distance to rounded video rect
    float d = sdRoundedBox(fragPixel - center, halfSize, u.cornerRadius);

    float4 outColor = float4(0, 0, 0, 0);

    if (d < 0.0) {
        // Inside video rect: sample
        float2 local = (fragPixel - u.videoRectOrigin) / u.videoRectSize;
        // Apply zoom around the focus point. When videoSamplingScale = 1.0, this is a no-op.
        local = (local - u.videoSamplingOffset) / u.videoSamplingScale + u.videoSamplingOffset;

        // Directional motion blur: average N samples along the focus-velocity direction
        // (`motionBlurVec` already encodes "Δfocus × (1 - 1/zoom)" — the displacement in
        // sampling space caused by camera motion over the exposure window). When the
        // camera is stationary, motionBlurVec is zero and all samples land at `local`
        // — i.e. the unblurred path with effectively a single sample.
        const int N = 12;
        float4 colorSum = float4(0.0);
        for (int i = 0; i < N; i++) {
            float t = (float(i) / float(N - 1)) - 0.5; // -0.5 .. 0.5
            float2 sampleLocal = clamp(local + u.motionBlurVec * t, float2(0.0), float2(1.0));
            colorSum += videoTex.sample(s, sampleLocal);
        }
        float4 sampleColor = colorSum / float(N);
        // AA edge: feather the last pixel for smooth corners
        float edgeAlpha = saturate(1.0 - smoothstep(-1.0, 0.0, d));
        outColor = float4(sampleColor.rgb, sampleColor.a * edgeAlpha);
    } else if (u.shadowRadius > 0.0 && d < u.shadowRadius) {
        // Drop shadow outside the rect, fading to 0 at shadowRadius
        float shadowFade = 1.0 - smoothstep(0.0, u.shadowRadius, d);
        outColor = float4(0, 0, 0, shadowFade * u.shadowOpacity);
    } else {
        discard_fragment();
    }
    return outColor;
}
