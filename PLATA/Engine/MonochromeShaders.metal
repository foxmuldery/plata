#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

struct MonochromeUniforms {
    float3 channelWeights;   // Linear RGB optical filter weights (OFF / Y2 / O2 / R25 / G11)
    float  highlights;       // -5.0 .. +5.0
    float  shadows;          // -5.0 .. +5.0
    float  grade;            // -5.0 .. +5.0 (multigrade paper contrast)
    float  grainAmount;      // -5.0 .. +5.0
    float  grainSize;        // 0.72 .. 1.92
    float  halationGlow;     // 0.0 .. 0.5
    float  bypassRaw;        // 1.0 = show original ungraded color image
    float  zoom;             // >= 1.0
    float2 pan;              // normalized [-0.45, 0.45]
    float2 imageSize;
    float2 viewSize;
    float3 shadowTint;       // Paper toning shadows
    float3 highlightTint;    // Paper toning highlights
    float  grainSeed;
};

vertex VertexOut plataQuadVertex(uint vid [[vertex_id]]) {
    constexpr float2 positions[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    constexpr float2 uvs[4] = {
        float2(0.0, 1.0),
        float2(1.0, 1.0),
        float2(0.0, 0.0),
        float2(1.0, 0.0)
    };
    VertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

static inline float3 srgbToLinear(float3 c) {
    float3 low = c / 12.92;
    float3 high = pow((c + 0.055) / 1.055, float3(2.4));
    return select(low, high, c > float3(0.04045));
}

static inline float linearToSrgbScalar(float v) {
    v = clamp(v, 0.0, 1.0);
    return (v <= 0.0031308) ? (12.92 * v) : (1.055 * pow(v, 1.0 / 2.4) - 0.055);
}

static inline float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float2 computeCoverUv(float2 uv, float2 imageSize, float2 viewSize, float zoom, float2 pan) {
    float imgAspect = max(imageSize.x / max(imageSize.y, 1.0), 0.001);
    float viewAspect = max(viewSize.x / max(viewSize.y, 1.0), 0.001);
    float2 c = uv - 0.5;
    if (viewAspect > imgAspect) {
        c.y *= imgAspect / viewAspect;
    } else {
        c.x *= viewAspect / imgAspect;
    }
    c /= max(zoom, 1.0);
    c -= pan;
    return c + 0.5;
}

fragment float4 plataMonochromeFragment(
    VertexOut in [[stage_in]],
    texture2d<float> photoTex [[texture(0)]],
    constant MonochromeUniforms& u [[buffer(0)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);
    float2 uv = computeCoverUv(in.uv, u.imageSize, u.viewSize, u.zoom, u.pan);

    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
        return float4(0.035, 0.035, 0.043, 1.0);
    }

    float3 raw = photoTex.sample(linSampler, uv).rgb;
    if (u.bypassRaw > 0.5) {
        return float4(raw, 1.0);
    }

    // 1. Linearize and pass through physical optical glass color filter (OFF / Y2 / O2 / R25 / G11)
    float3 lin = srgbToLinear(raw);
    float monoLin = max(dot(lin, u.channelWeights), 0.0);

    // Subtle filmic shoulder roll-off before display encoding
    monoLin = monoLin / (1.0 + monoLin * 0.12);
    float tone = linearToSrgbScalar(monoLin);

    // 2. Zone-separated Shadows & Highlights (-5 .. +5)
    float shadowMask = pow(1.0 - tone, 2.2);
    float highlightMask = pow(tone, 2.0);
    tone += (u.shadows * 0.036) * shadowMask;
    tone += (u.highlights * 0.032) * highlightMask;
    tone = clamp(tone, 0.0, 1.0);

    // 3. Multigrade paper contrast curve (-5 soft Grade 00 .. +5 hard Grade 5)
    float contrastSlope = 1.0 + (u.grade * 0.135);
    float pivot = 0.46;
    tone = clamp((tone - pivot) * contrastSlope + pivot, 0.0, 1.0);
    // Smooth silver-gelatin S-curve toe & shoulder
    float sCurve = tone * tone * (3.0 - 2.0 * tone);
    float sWeight = clamp(0.18 + max(u.grade, 0.0) * 0.055, 0.05, 0.48);
    tone = mix(tone, sCurve, sWeight);

    // 4. Subtle silver-halide highlight halation/glow (8-tap radial bleed)
    if (u.halationGlow > 0.001) {
        float2 texel = (14.0 / max(u.imageSize.x, u.imageSize.y)) * float2(1.0, u.imageSize.x / max(u.imageSize.y, 1.0));
        constexpr float2 dirs[8] = {
            float2( 1.0,  0.0), float2(-1.0,  0.0), float2( 0.0,  1.0), float2( 0.0, -1.0),
            float2( 0.707,  0.707), float2(-0.707,  0.707), float2( 0.707, -0.707), float2(-0.707, -0.707)
        };
        float hiAccum = 0.0;
        for (int i = 0; i < 8; i++) {
            float3 s = photoTex.sample(linSampler, clamp(uv + dirs[i] * texel, 0.0, 1.0)).rgb;
            float l = dot(srgbToLinear(s), u.channelWeights);
            hiAccum += smoothstep(0.68, 1.0, linearToSrgbScalar(l));
        }
        tone = clamp(tone + (hiAccum * 0.125) * u.halationGlow * 0.28, 0.0, 1.0);
    }

    // 5. Luminance-weighted organic Silver-Halide Film Grain
    float normalizedGrain = clamp((u.grainAmount + 5.0) / 10.0, 0.0, 1.0); // 0..1
    float grainMask = 4.0 * tone * (1.0 - tone); // peaks in midtones, gentle in pure black/white
    float2 grainCell = floor((in.uv * u.viewSize) / max(u.grainSize, 0.55));
    float g1 = hash12(grainCell + u.grainSeed) - 0.5;
    float g2 = hash12(grainCell * 0.5 + u.grainSeed + 17.31) - 0.5;
    float organicNoise = g1 * 0.72 + g2 * 0.28;
    tone = clamp(tone + organicNoise * (normalizedGrain * 0.22 * grainMask), 0.0, 1.0);

    // 6. Paper Toning (SILVER / SELENIUM / WARM)
    float3 rgb = float3(tone);
    float shT = 1.0 - tone;
    float hiT = tone;
    rgb += u.shadowTint * shT * (1.0 - shT * 0.35);
    rgb += u.highlightTint * hiT * (1.0 - (1.0 - hiT) * 0.35);

    // Subtle lens optical vignette
    float2 vUv = in.uv - 0.5;
    float vig = 1.0 - dot(vUv, vUv) * 0.24;
    rgb *= clamp(vig, 0.72, 1.0);

    return float4(clamp(rgb, 0.0, 1.0), 1.0);
}
