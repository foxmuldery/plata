#include <metal_stdlib>
using namespace metal;

// ============================================================================
// Ag47 QuickSnap v2.0 — Real-Time 2.5D Analytical SDF PBR Hardware Shaders
// Unified 11-o'clock studio softbox + 5-o'clock bounce + micro-bead normal PBR
// ============================================================================

namespace qs {

constant float PI = 3.14159265359f;

// Fast deterministic 2D hash -> [0, 1]
inline float hash21(float2 p) {
    p = fract(p * float2(123.34f, 456.21f));
    p += dot(p, p + 45.32f);
    return fract(p.x * p.y);
}

// Smooth value noise for organic micro-surface & brushed grain
inline float noise2D(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0f, 0.0f));
    float c = hash21(i + float2(0.0f, 1.0f));
    float d = hash21(i + float2(1.0f, 1.0f));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// High-frequency bead-blasted anodized micro-normal perturbation (physical powder/anodized metal grain)
inline float2 beadNormal2D(float2 pos, float freq, float strength) {
    float2 p = pos * freq;
    float h0 = hash21(floor(p));
    float hx = hash21(floor(p + float2(1.0f, 0.0f)));
    float hy = hash21(floor(p + float2(0.0f, 1.0f)));
    // Blend fine pixel-scale sparkle with slightly broader 2px anodized micro-pitting
    float2 p2 = pos * (freq * 0.45f);
    float g0 = noise2D(p2);
    float gx = noise2D(p2 + float2(0.75f, 0.0f));
    float gy = noise2D(p2 + float2(0.0f, 0.75f));
    return (float2(hx - h0, hy - h0) * 0.55f + float2(gx - g0, gy - g0) * 0.90f) * strength;
}

// Exact signed distance to a rounded box centered at origin (negative inside, positive outside)
inline float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - (b - float2(r));
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - r;
}

// Exact analytical gradient of sdRoundBox (outward pointing unit normal in 2D)
inline float2 gradRoundBox(float2 p, float2 b, float r) {
    const float eps = 0.25f;
    float dx = sdRoundBox(p + float2(eps, 0.0f), b, r) - sdRoundBox(p - float2(eps, 0.0f), b, r);
    float dy = sdRoundBox(p + float2(0.0f, eps), b, r) - sdRoundBox(p - float2(0.0f, eps), b, r);
    float2 g = float2(dx, dy);
    float len = length(g);
    return len > 1e-5f ? (g / len) : float2(0.0f, -1.0f);
}

// Exact signed distance to a horizontal capsule centered at origin
inline float sdCapsuleX(float2 p, float halfSpan, float radius) {
    float2 q = float2(p.x - clamp(p.x, -halfSpan, halfSpan), p.y);
    return length(q) - radius;
}

// Cook-Torrance GGX microfacet specular term
inline float ggxSpec(float3 N, float3 V, float3 L, float roughness) {
    float3 H = normalize(V + L);
    float ndh = max(dot(N, H), 0.0f);
    float ndl = max(dot(N, L), 0.0f);
    float ndv = max(dot(N, V), 0.001f);
    float a = max(0.04f, roughness * roughness);
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0f) + 1.0f;
    float D = a2 / (PI * denom * denom + 1e-5f);
    float k = (roughness + 1.0f);
    k = (k * k) * 0.125f;
    float G = (ndl / (ndl * (1.0f - k) + k + 1e-5f)) * (ndv / (ndv * (1.0f - k) + k + 1e-5f));
    return (D * G) / (4.0f * ndv * ndl + 0.02f);
}

// Unified studio lighting setup (11 o'clock softbox key + 5 o'clock subtle table bounce + overhead fill)
struct StudioLights {
    float3 L1;
    float3 L2;
    float3 L3;
    float3 V;
};

inline StudioLights makeLights(float tiltX) {
    float tx = clamp(tiltX, -1.0f, 1.0f);
    StudioLights s;
    s.L1 = normalize(float3(-0.56f + tx * 0.24f, -0.66f, 0.72f)); // Primary 11 o'clock overhead studio softbox
    s.L2 = normalize(float3( 0.52f + tx * 0.14f,  0.60f, 0.58f)); // Secondary 5 o'clock soft rim/bounce
    s.L3 = normalize(float3(-0.18f + tx * 0.10f, -0.25f, 0.95f)); // Soft frontal studio ceiling fill
    s.V  = float3(0.0f, 0.0f, 1.0f);
    return s;
}

// Unified PBR metal/anodized evaluator (returns linear-ish display-ready sRGB color)
inline float3 shadePBR(
    float3 N,
    float3 albedo,
    float metallic,
    float roughness,
    float ao,
    StudioLights lights
) {
    float ndl1 = max(dot(N, lights.L1), 0.0f);
    float ndl2 = max(dot(N, lights.L2), 0.0f);
    float ndl3 = max(dot(N, lights.L3), 0.0f);
    float ndv  = max(dot(N, lights.V), 0.001f);

    float3 F0 = mix(float3(0.045f), albedo, metallic);
    float3 F = F0 + (1.0f - F0) * pow(1.0f - ndv, 4.0f);

    float spec1 = ggxSpec(N, lights.V, lights.L1, roughness);
    float spec2 = ggxSpec(N, lights.V, lights.L2, min(0.95f, roughness + 0.14f));
    float spec3 = ggxSpec(N, lights.V, lights.L3, min(0.95f, roughness + 0.22f));

    // Subtle studio reflection environment (horizon band + top softbox sky) for realistic metallic depth
    float3 R = reflect(-lights.V, N);
    float envSoftbox = smoothstep(0.15f, 0.88f, dot(R, lights.L1)) * (1.0f - roughness * 0.72f);
    float envBounce  = smoothstep(0.20f, 0.85f, dot(R, lights.L2)) * (1.0f - roughness * 0.75f);

    float3 kd = (1.0f - metallic * 0.82f) * albedo;
    float3 diff = kd * (0.26f + 0.86f * ndl1 + 0.24f * ndl2 + 0.22f * ndl3);
    float3 spec = F * (spec1 * ndl1 * 1.45f + spec2 * ndl2 * 0.42f + spec3 * ndl3 * 0.28f)
                + F0 * (envSoftbox * 0.44f + envBounce * 0.16f);

    // Warm subtle studio key tint vs crisp cool rim
    float3 col = (diff + spec * float3(1.00f, 0.995f, 0.985f)) * ao;
    return clamp(col, 0.0f, 1.0f);
}

// Smooth rounded ridge height profile h(u) across a terrace width w: rises cleanly, plateaus, rolls down
inline float terraceHeight(float u, float width, float bevelW, float peakH) {
    float rIn = smoothstep(0.0f, bevelW, u);
    float rOut = smoothstep(0.0f, bevelW * 0.95f, width - u);
    // Slight convex crown on the plateau so normals never read completely flat
    float t = clamp(u / max(width, 0.001f), 0.0f, 1.0f);
    float crown = 1.0f - 0.10f * pow((t - 0.46f) * 2.0f, 2.0f);
    return peakH * rIn * rOut * crown;
}

inline float terraceSlope(float u, float width, float bevelW, float peakH) {
    const float eps = 0.08f;
    return (terraceHeight(u + eps, width, bevelW, peakH) - terraceHeight(u - eps, width, bevelW, peakH)) / (2.0f * eps);
}

// Anisotropic radial brushed-metal modulation (authentic lathe-turned satin "bowtie" sheen + micro-grooves)
inline float latheBrushedFactor(float2 d, float radius, float twistRad, float lightAngle) {
    float theta = atan2(d.y, d.x);
    // Concentric lathe tool micro-grooves (multi-frequency radial rings)
    float ring1 = sin(radius * 7.8f + noise2D(float2(radius * 0.8f, 1.7f)) * 2.2f);
    float ring2 = sin(radius * 18.5f + 1.3f);
    float microGroove = ring1 * 0.042f + ring2 * 0.022f;
    // Silky Ward anisotropic bowtie reflection perpendicular to brushed groove tangent!
    float anisoAngle = theta - lightAngle - twistRad * 0.18f;
    float bowtie = pow(abs(cos(anisoAngle * 2.0f)), 1.65f);
    float secondary = pow(abs(cos((anisoAngle + 0.55f) * 2.0f)), 3.2f) * 0.35f;
    return clamp(0.62f + 0.46f * bowtie + secondary + microGroove, 0.35f, 1.28f);
}

} // namespace qs

// ============================================================================
// 1. CHASSIS PBR SHADER: Bead-Blasted Matte-Black Anodized Brass + Real Viewfinder Cast Shadow
// ============================================================================
[[ stitchable ]] half4 quicksnapChassisPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float4 finderRect,
    float finderRadius,
    float tiltX
) {
    using namespace qs;
    float2 uv = position / max(size, float2(1.0f));
    StudioLights lights = makeLights(tiltX);

    // Subtle 3D crowned metal slab curvature across the phone top-plate (edges gently roll away from camera)
    float edgeCurveX = (uv.x - 0.5f) * 0.22f;
    float edgeCurveY = (uv.y - 0.42f) * 0.12f;
    float2 bead = beadNormal2D(position, 0.92f, 0.115f);
    float3 N = normalize(float3(edgeCurveX + bead.x, edgeCurveY + bead.y, 1.0f));

    // Calibrated bead-blasted anodized black-painted brass matching benchmark studio luminance:
    // top-left RGB ~(76,76,78) overhead softbox wash -> mid-left ~(47,47,48) -> bottom-left ~(28,28,29) -> bottom-right ~(19,19,19)!
    float distLight = length((uv - float2(0.06f, 0.02f)) * float2(0.92f, 0.88f));
    float studioWash = clamp(1.0f - pow(distLight, 0.85f) * 0.78f, 0.18f, 1.0f);
    // Smooth studio base luminance gradient matching image1.jpg curve precisely
    float baseLuma = mix(0.056f, 0.275f, pow(studioWash, 1.15f));
    float3 baseAlbedo = float3(baseLuma, baseLuma, baseLuma * 1.012f);

    // Subtle physical left/right anodized body roll-off (no artificial dark top bar!)
    float sideRoll = 1.0f - 0.14f * pow(abs(uv.x - 0.5f) * 2.0f, 3.2f);

    // Analytical directional 3D cast shadow (enabled only when finderRadius > 0; Cycles bezel carries its own raytraced shadow)
    float2 fCenter = finderRect.xy + finderRect.zw * 0.5f;
    float2 fHalf   = finderRect.zw * 0.5f;
    float shadowMask = 1.0f;
    if (finderRadius > 0.5f && fHalf.x > 10.0f && fHalf.y > 10.0f) {
        float2 offsetSoft = float2(6.5f - tiltX * 2.5f, 15.0f);
        float dSoft = sdRoundBox(position - fCenter - offsetSoft, fHalf + float2(1.0f), finderRadius + 1.0f);
        float umbraSoft = smoothstep(-2.0f, 28.0f, dSoft);
        float2 offsetContact = float2(1.2f, 3.2f);
        float dContact = sdRoundBox(position - fCenter - offsetContact, fHalf + float2(0.5f), finderRadius);
        float umbraContact = smoothstep(-1.0f, 6.5f, dContact);
        float dOuter = sdRoundBox(position - fCenter, fHalf, finderRadius);
        float rimAmbient = smoothstep(0.0f, 20.0f, dOuter);
        shadowMask = mix(0.22f, 1.0f, umbraSoft) * mix(0.18f, 1.0f, umbraContact) * mix(0.86f, 1.0f, rimAmbient);
    }

    float3 col = shadePBR(N, baseAlbedo, 0.24f, 0.70f, sideRoll * shadowMask, lights);
    return half4(half3(col), 1.0h);
}

// ============================================================================
// 2A. VIEWFINDER 3-STEP BEZEL PBR SHADER: Slim Architectural CNC Eyepiece + Sealed Outer Corners
// ============================================================================
[[ stitchable ]] half4 quicksnapBezelPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float wear,
    float tiltX
) {
    using namespace qs;
    float tight = min(size.x, size.y);
    if (tight < 64.0f) { return half4(0.0h); }

    // Ultra-slim precision 3-step machined optical rim for Pro camera (side/top ~5.5pt -> razor-fine around pro dials!)
    float s1 = min(2.0f, tight * 0.0076f);
    float s2 = min(1.8f, tight * 0.0068f);
    float s3 = min(1.7f, tight * 0.0064f);
    float sideWall = s1 + s2 + s3;
    float bottomExtra = min(5.0f, tight * 0.017f);

    float rOuter = min(11.0f, tight * 0.038f);
    float rStep2 = max(7.0f,  rOuter - s1 * 0.92f);
    float rStep3 = max(5.5f,  rStep2 - s2 * 0.92f);
    float rGlass = max(4.5f,  rStep3 - s3 * 0.85f);

    float2 center = size * 0.5f;
    float2 halfBox = size * 0.5f;

    // Asymmetric inner aperture (clean bottom shelf for micro-engraved MULTI-COATED · SN XXXX)
    float2 openCenter = float2(size.x * 0.5f, (size.y - bottomExtra) * 0.5f);
    float2 openHalf   = float2(max(12.0f, size.x * 0.5f - sideWall), max(12.0f, (size.y - bottomExtra) * 0.5f - sideWall));

    float dOuter = sdRoundBox(position - center, halfBox, rOuter);
    float dGlass = sdRoundBox(position - openCenter, openHalf, rGlass);

    // Strictly inside live optical glass aperture -> transparent (glass shader handles interior optics)
    float innerMask = smoothstep(-0.55f, 0.55f, dGlass);
    if (innerMask <= 0.002f) { return half4(0.0h); }

    // Outer corner spandrels outside rOuter MUST be 100% opaque camera-well black (#050506) so live preview NEVER leaks at corners!
    float spandrelBlend = smoothstep(-0.55f, 0.45f, dOuter);
    if (spandrelBlend >= 0.998f) {
        return half4(0.016h, 0.016h, 0.020h, 1.0h);
    }

    float2 s2Half = halfBox - float2(s1);
    float2 s3Half = halfBox - float2(s1 + s2);
    float dStep2 = sdRoundBox(position - center, s2Half, rStep2);
    float dStep3 = sdRoundBox(position - center, s3Half, rStep3);

    float2 g2D;
    float slope = 0.0f;
    float3 albedo;
    float roughness = 0.36f;
    float metallic = 0.54f;
    float ao = 1.0f;

    if (dStep2 >= 0.0f) {
        // STEP 1 (Ultra-fine machined outer anodized shoulder + whisper-thin champagne-brass edge)
        float u = -dOuter;
        g2D = gradRoundBox(position - center, halfBox, rOuter);
        slope = terraceSlope(u, s1, 0.72f, 1.35f);
        albedo = float3(0.160f, 0.162f, 0.168f);
        roughness = 0.30f;
        metallic = 0.58f;

        float crestMask = exp(-pow((u - 0.60f) / 0.42f, 2.0f));
        float cornerAffinity = smoothstep(0.15f, 0.85f, abs(g2D.x * g2D.y) * 2.2f + 0.25f);
        float brassAmt = crestMask * cornerAffinity * (0.36f + 0.64f * clamp(wear, 0.0f, 1.0f));
        albedo = mix(albedo, float3(0.76f, 0.64f, 0.42f), brassAmt * 0.82f);
        metallic = mix(metallic, 0.92f, brassAmt);
        roughness = mix(roughness, 0.22f, brassAmt);
        ao *= mix(0.28f, 1.0f, smoothstep(0.0f, 0.75f, dStep2));
    } else if (dStep3 >= 0.0f) {
        // STEP 2 (Micro-stepped mid anodized terrace)
        float u = -dStep2;
        g2D = gradRoundBox(position - center, s2Half, rStep2);
        slope = terraceSlope(u, s2, 0.65f, 1.10f);
        albedo = float3(0.112f, 0.114f, 0.118f);
        roughness = 0.36f;
        metallic = 0.46f;
        ao *= mix(0.22f, 1.0f, smoothstep(0.0f, 0.80f, u));
        ao *= mix(0.26f, 1.0f, smoothstep(0.0f, 0.70f, dStep3));
    } else {
        // STEP 3 (Innermost extinction baffle + sleek compact bottom SN lip)
        float u = -dStep3;
        float localW = max(s3, u + max(0.0f, dGlass));
        g2D = gradRoundBox(position - openCenter, openHalf, rGlass);
        slope = terraceSlope(u, localW, 0.62f, 0.88f);
        albedo = float3(0.068f, 0.070f, 0.074f);
        roughness = 0.48f;
        metallic = 0.36f;
        ao *= mix(0.20f, 1.0f, smoothstep(0.0f, 0.85f, u));
        ao *= mix(0.50f, 1.0f, smoothstep(0.0f, 0.75f, dGlass));
    }

    float2 bead = beadNormal2D(position, 1.15f, 0.045f);
    float3 N = normalize(float3(g2D.x * slope + bead.x, g2D.y * slope + bead.y, 1.0f));
    StudioLights lights = makeLights(tiltX);
    float3 col = shadePBR(N, albedo, metallic, roughness, ao, lights);

    // Subtle optical seating glint strictly accented near the 4 curved corners (not a bright full-perimeter ring!)
    float cornerAccent = smoothstep(0.15f, 0.85f, abs(g2D.x * g2D.y) * 2.4f);
    float glassRim = exp(-pow((dGlass - 0.5f) / 0.65f, 2.0f)) * (0.04f + 0.10f * cornerAccent);
    col += float3(0.88f, 0.93f, 0.98f) * glassRim;

    // Seal outer corner spandrel smoothly into opaque camera-well black (zero preview corner bleed!)
    float3 sealedCol = mix(clamp(col, 0.0f, 1.0f), float3(0.016f, 0.016f, 0.020f), spandrelBlend);
    return half4(half3(sealedCol * innerMask), half(innerMask));
}

// ============================================================================
// 2B. CURVED OPTICAL EYEPIECE LENS GLASS SHADER: Real Concave Meniscus Curvature,
//     Thick-Glass Internal Edge Refraction, Baffle Depth & Multi-Coated AR Sheen
// ============================================================================
[[ stitchable ]] half4 quicksnapOpticalGlassPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float4 openingRect,
    float rGlass,
    float tiltX,
    float gain
) {
    using namespace qs;
    float2 openCenter = openingRect.xy + openingRect.zw * 0.5f;
    float2 openHalf   = max(openingRect.zw * 0.5f, float2(12.0f));
    float2 dPos = position - openCenter;
    float dGlass = sdRoundBox(dPos, openHalf, rGlass);
    if (dGlass >= 0.5f) { return half4(0.0h); }

    float insideAA = 1.0f - smoothstep(-0.8f, 0.35f, dGlass);
    float distIn = max(0.0f, -dGlass); // inward distance in pt from inner metal baffle rim
    float tight = min(openingRect.z, openingRect.w);
    float2 p = dPos / openHalf;        // [-1, 1] normalized lens plane coordinates
    float pr = length(p);
    float g = clamp(gain, 0.45f, 1.0f);

    // 1. DEEP RECESSED BAFFLE DROP SHADOW (seats the glass physically BELOW the metal bezel!)
    float dTop   = max(0.0f, position.y - openingRect.y);
    float dBot   = max(0.0f, (openingRect.y + openingRect.w) - position.y);
    float dLeft  = max(0.0f, position.x - openingRect.x);
    float dRight = max(0.0f, (openingRect.x + openingRect.z) - position.x);

    float shTop   = exp(-dTop / 8.0f) * 0.42f;
    float shLeft  = exp(-dLeft / 6.5f) * 0.32f;
    float shBot   = exp(-dBot / 4.2f) * 0.18f;
    float shRight = exp(-dRight / 4.2f) * 0.16f;
    // Crisp contact occlusion groove right where glass edge seats into anodized bezel
    float seatCrevice = exp(-distIn / 1.15f) * 0.38f;
    // Gentle corner optical barrel depth (4 corners slightly deeper, straight sides & center completely clean!)
    float cornerMaskAll = smoothstep(0.32f, 0.90f, abs(p.x) * abs(p.y) * 1.48f);
    float cornerVig = smoothstep(0.82f, 1.38f, pr) * 0.22f;
    float darkAlpha = clamp(max(max(shTop, shLeft), max(shBot, shRight)) + seatCrevice * 0.48f + cornerVig, 0.0f, 0.68f);

    // 2. TRUE 3D CONCAVE SPHERICAL MENISCUS LENS NORMAL FIELD
    float bowlCurve = 0.55f;
    float2 lensSlope = -p * (bowlCurve * (0.45f + 0.55f * smoothstep(0.25f, 1.0f, pr)));
    float nz = sqrt(max(0.20f, 1.0f - dot(lensSlope, lensSlope)));
    float3 Nlens = normalize(float3(lensSlope.x, lensSlope.y, nz));
    float3 V = float3(0.0f, 0.0f, 1.0f);
    float3 Lkey = normalize(float3(-0.52f + tiltX * 0.30f, -0.60f, 0.61f));
    float3 R = reflect(-V, Nlens);

    float rimZone = smoothstep(0.76f, 1.18f, pr);
    float fresnel = pow(1.0f - max(dot(Nlens, V), 0.0f), 2.3f);

    // 3. SUBTLE CORNER-WEIGHTED GLASS REFRACTION BEVEL (NOT a full-perimeter bright ring — whispers cleanly at the 4 corners!)
    float2 gOut = gradRoundBox(dPos, openHalf, rGlass);
    float edgeBand = exp(-pow((distIn - 1.8f) / 0.95f, 2.0f));
    // Strongest at the 4 curved corners, fading nearly to zero along the 4 straight edges!
    float cornerRimGate = 0.10f + 0.90f * cornerMaskAll;
    float lowerRightCatch = smoothstep(-0.10f, 0.85f, dot(gOut, normalize(float2(0.55f - tiltX * 0.22f, 0.82f))));
    float upperLeftCatch  = smoothstep(0.20f, 0.92f, dot(gOut, normalize(float2(-0.62f + tiltX * 0.20f, -0.78f))));
    float3 thickGlassRim = float3(0.86f, 0.95f, 1.00f) * (edgeBand * cornerRimGate * (0.14f * lowerRightCatch + 0.09f * upperLeftCatch) * g);
    float innerRefractLine = exp(-pow((distIn - 3.6f) / 0.72f, 2.0f)) * cornerMaskAll * lowerRightCatch * 0.055f * g;
    thickGlassRim += float3(0.76f, 0.91f, 1.00f) * innerRefractLine;

    // 4. WHISPER-LIGHT CURVED MENISCUS REFLECTION CONFINED TO CORNERS
    float2 ulFocus = float2(-1.14f + tiltX * 0.14f, -1.18f);
    float ulDist = length((p - ulFocus) * float2(0.88f, 1.02f));
    float ulCornerMask = smoothstep(0.42f, 0.98f, -(p.x * 0.65f + p.y * 0.75f)) * cornerMaskAll;
    float ulArc = smoothstep(0.72f, 0.48f, ulDist) * smoothstep(0.26f, 0.48f, ulDist);
    float ulMeniscus = ulArc * ulCornerMask * (0.065f * g);
    float ulGlint = exp(-pow((ulDist - 0.46f) / 0.062f, 2.0f)) * ulCornerMask * (0.085f * g);
    float3 meniscusCol = float3(0.93f, 0.97f, 1.00f) * (ulMeniscus + ulGlint);

    // 5. SUBTLE 4-CORNER MULTI-COATED AR INTERFERENCE SHEEN (gentle optical elegance, strongest in corners!)
    float concaveSpec = pow(max(dot(R, Lkey), 0.0f), 6.5f) * rimZone * cornerMaskAll * 0.11f * g;
    float3 arTintUL = mix(float3(0.95f, 0.40f, 0.70f), float3(0.32f, 0.88f, 0.75f), smoothstep(0.78f, 1.20f, pr));
    float3 arTintLR = mix(float3(0.34f, 0.86f, 0.76f), float3(1.00f, 0.68f, 0.38f), smoothstep(0.80f, 1.22f, pr));
    float3 arTintURLL = float3(0.42f, 0.76f, 0.96f); // ultra-delicate cool sapphire whisper on opposite two corners
    float ulCorner = smoothstep(0.44f, 0.98f, -p.x) * smoothstep(0.44f, 0.98f, -p.y);
    float lrCorner = smoothstep(0.42f, 0.98f,  p.x) * smoothstep(0.42f, 0.98f,  p.y);
    float urCorner = smoothstep(0.48f, 0.99f,  p.x) * smoothstep(0.48f, 0.99f, -p.y);
    float llCorner = smoothstep(0.48f, 0.99f, -p.x) * smoothstep(0.48f, 0.99f,  p.y);
    float arArcUL = exp(-pow((pr - 1.06f + tiltX * 0.05f) / 0.12f, 2.0f)) * ulCorner * 0.105f * g;
    float arArcLR = exp(-pow((pr - 1.04f - tiltX * 0.05f) / 0.13f, 2.0f)) * lrCorner * 0.120f * g;
    float arArcOpp = exp(-pow((pr - 1.08f) / 0.11f, 2.0f)) * (urCorner + llCorner) * 0.055f * g;
    float3 arCol = arTintUL * arArcUL + arTintLR * (arArcLR + concaveSpec * 0.70f) + arTintURLL * arArcOpp + float3(0.88f, 0.95f, 1.00f) * (concaveSpec * 0.32f * fresnel);

    // Combine optical light reflections cleanly (premultiplied source-over: darkens baffle shadows AND adds crisp glass sheen!)
    float3 lightRGB = clamp(thickGlassRim + meniscusCol + arCol, 0.0f, 0.85f);
    float lightLuma = max(lightRGB.r, max(lightRGB.g, lightRGB.b));
    float outAlpha = clamp(darkAlpha + lightLuma * (1.0f - darkAlpha * 0.55f), 0.0f, 0.92f) * insideAA;
    return half4(half3(lightRGB * insideAA), half(outAlpha));
}

// ============================================================================
// 3A. COUNTER HOUSING PBR SHADER: 3D Milled Chamfered Peephole Rim & Recessed Drum Well
// ============================================================================
[[ stitchable ]] half4 quicksnapCounterPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float tiltX
) {
    using namespace qs;
    float2 center = size * 0.5f;
    float2 d = position - center;
    float r = length(d);
    float outerR = min(size.x, size.y) * 0.5f;
    float scale = outerR / 21.0f;

    float housingR = 19.2f * scale;
    float ridgeR   = 17.2f * scale;
    float wellR    = 13.8f * scale;

    // Soft recessed chassis shadow outside housingR
    if (r > housingR + 1.6f * scale) { return half4(0.0h); }
    float outerAlpha = 1.0f - smoothstep(housingR - 0.4f, housingR + 1.4f * scale, r);

    float2 radialDir = r > 1e-4f ? (d / r) : float2(0.0f, -1.0f);
    StudioLights lights = makeLights(tiltX);

    if (r >= wellR) {
        // Sculpted dark-anodized chamfered bezel ring:
        // Outer slope rises steeply to ridgeR -> inner slope drops at 45° INTO the drum well!
        // That inward 45° slope automatically catches a crisp bright highlight at 4:30-5:30 (matching Panel 02)!
        float slope = 0.0f;
        float ao = 1.0f;
        if (r > ridgeR) {
            float t = clamp((r - ridgeR) / max(0.001f, housingR - ridgeR), 0.0f, 1.0f);
            slope = mix(0.15f, 1.45f, smoothstep(0.0f, 1.0f, t));
            ao = mix(1.0f, 0.25f, smoothstep(0.55f, 1.0f, t));
        } else {
            float t = clamp((ridgeR - r) / max(0.001f, ridgeR - wellR), 0.0f, 1.0f);
            // Negative slope -> normal points INWARD toward center -> 4-5 o'clock wall faces 11 o'clock light!
            slope = -mix(0.25f, 1.35f, smoothstep(0.0f, 0.85f, t));
            ao = mix(1.0f, 0.42f, pow(t, 1.8f));
        }

        float2 bead = beadNormal2D(position, 1.1f, 0.045f);
        float3 N = normalize(float3(radialDir.x * slope + bead.x, radialDir.y * slope + bead.y, 1.0f));
        float3 col = shadePBR(N, float3(0.145f, 0.148f, 0.156f), 0.68f, 0.28f, ao, lights);
        // Dark milled seating groove right at outer perimeter
        float grooveDark = 1.0f - smoothstep(housingR - 0.8f * scale, housingR + 0.5f * scale, r);
        col *= mix(0.15f, 1.0f, grooveDark);
        return half4(half3(col * outerAlpha), half(outerAlpha));
    }

    // Inside deep odometer drum cavity (#08090B) + cylindrical top/bottom drum shading
    float ny = clamp(d.y / max(wellR, 1.0f), -1.0f, 1.0f);
    float drumCurve = 1.0f - 0.62f * pow(abs(ny), 2.2f);
    float wellRimAO = smoothstep(0.0f, 2.2f * scale, wellR - r);
    float3 drumCol = float3(0.042f, 0.044f, 0.048f) * drumCurve * mix(0.35f, 1.0f, wellRimAO);
    return half4(half3(drumCol), 1.0h);
}

// ============================================================================
// 3B. COUNTER SAPPHIRE GLASS DOME SHADER: 3D Convex Magnifier Crystal Reflection
// ============================================================================
[[ stitchable ]] half4 quicksnapCounterGlassPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float tiltX
) {
    using namespace qs;
    float2 center = size * 0.5f;
    float2 d = position - center;
    float r = length(d);
    float outerR = min(size.x, size.y) * 0.5f;
    float wellR = 13.8f * (outerR / 21.0f);
    if (r >= wellR) { return half4(0.0h); }

    float2 p = d / max(wellR, 1.0f);
    float rr = dot(p, p);
    float nz = sqrt(max(0.04f, 1.0f - rr * 0.72f));
    float3 N = normalize(float3(p.x * 0.85f, p.y * 0.85f, nz));
    StudioLights lights = makeLights(tiltX);

    // Cylindrical drum darkening overlay strictly at top & bottom curved roll-off (keeping center over '04' crystal-clear!)
    float drumShadow = smoothstep(0.46f, 0.98f, abs(p.y)) * 0.74f;

    // Optically clear sapphire magnifier crystal: crisp curved upper-left softbox arc near meniscus rim (ZERO hazy central cloud!)
    float3 R = reflect(-lights.V, N);
    float softboxDot = dot(R, normalize(float3(-0.56f + tiltX * 0.22f, -0.68f, 0.48f)));
    float edgeMask = smoothstep(0.32f, 0.78f, r / max(wellR, 1.0f));
    float domeSoftbox = smoothstep(0.70f, 0.93f, softboxDot) * edgeMask * 0.64f;
    // Crisp thin curved inner meniscus glint along 10:30-12:00 sapphire dome edge
    float rimFresnel = pow(1.0f - max(dot(N, lights.V), 0.0f), 2.8f);
    float upperArc = smoothstep(0.28f, 0.90f, dot(N, lights.L1)) * rimFresnel * 0.72f;
    // Delicate lower-right internal crystal rim caustic (4:30)
    float lowerCaustic = smoothstep(0.42f, 0.92f, dot(N, lights.L2)) * rimFresnel * 0.48f;

    float glassWhite = clamp(domeSoftbox + upperArc + lowerCaustic, 0.0f, 0.76f);
    float edgeFeather = 1.0f - smoothstep(wellR - 0.8f, wellR, r);
    // Exact premultiplied Porter-Duff source-over: darkens top/bottom drum AND adds luminous sapphire dome reflection!
    float outAlpha = clamp(drumShadow + glassWhite * (1.0f - drumShadow * 0.45f), 0.0f, 1.0f) * edgeFeather;
    float3 premulRGB = float3(0.96f, 0.98f, 1.0f) * (glassWhite * edgeFeather);
    return half4(half3(premulRGB), half(outAlpha));
}

// ============================================================================
// 4. SHUTTER PBR SHADER: 78-Tooth 3D Knurled Sleeve + Concave Crimson Cap vs Bare M3 Plunger
// ============================================================================
[[ stitchable ]] half4 quicksnapShutterPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float capOn,
    float twistRad,
    float tiltX
) {
    using namespace qs;
    float2 center = size * 0.5f;
    float2 d = position - center;
    float r = length(d);
    float theta = atan2(d.y, d.x);

    // Physical shutter diameter = 100pt inside a 132pt canvas pad so real 3D cast shadows never clip!
    float canvasHalf = min(size.x, size.y) * 0.5f;
    float outerR = canvasHalf * 0.775f;
    float scale = outerR / 50.0f;
    StudioLights lights = makeLights(tiltX);
    float lightAngle = -2.14f + tiltX * 0.25f;

    // 78 tight CNC machined pyramid knurling teeth around perimeter
    const float knurlCount = 78.0f;
    float knurlPhase = fract((theta / (2.0f * PI)) * knurlCount);
    // Crisp triangular pyramid tooth profile: 0 at valley -> 1 at peak
    float toothTri = 1.0f - abs(knurlPhase * 2.0f - 1.0f);
    float toothDepth = 1.65f * scale;
    float knurlOuterR = outerR - toothDepth * (1.0f - toothTri);

    // 3D cylindrical side-wall extrusion visible along 5-o'clock bottom-right perimeter!
    float2 shadowDir = normalize(float2(0.45f - tiltX * 0.18f, 0.89f));
    float2 dShifted = d - shadowDir * (2.6f * scale);
    float rShifted = length(dShifted);
    float thetaShifted = atan2(dShifted.y, dShifted.x);
    float toothShifted = 1.0f - abs(fract((thetaShifted / (2.0f * PI)) * knurlCount) * 2.0f - 1.0f);
    float skirtOuterR = outerR - toothDepth * (1.0f - toothShifted);

    // --- A. OUTSIDE SHUTTER BODY: REAL DIRECTIONAL 3D CAST SHADOW + SCALLOPED CONTACT SHADOW ---
    if (r > knurlOuterR + 0.5f) {
        // Check if pixel lies on the extruded 3D lower-right knurled cylindrical wall skirt!
        if (rShifted <= skirtOuterR) {
            float wallAlpha = 1.0f - smoothstep(skirtOuterR - 0.6f, skirtOuterR + 0.35f, rShifted);
            float facetSign = (fract((thetaShifted / (2.0f * PI)) * knurlCount) < 0.5f) ? -1.0f : 1.0f;
            float2 tanDir = float2(-sin(thetaShifted), cos(thetaShifted));
            float2 radDir = float2(cos(thetaShifted), sin(thetaShifted));
            float3 Nwall = normalize(float3(radDir * 0.82f + tanDir * (facetSign * 0.52f), 0.35f));
            float3 wallCol = shadePBR(Nwall, float3(0.56f, 0.58f, 0.61f), 0.90f, 0.34f, 0.72f, lights);
            return half4(half3(wallCol * wallAlpha), half(wallAlpha));
        }

        // Soft directional cast shadow + tight scalloped tooth contact shadow onto anodized chassis
        float2 dShadowSoft = d - shadowDir * (12.0f * scale);
        float softDist = length(dShadowSoft) - outerR * 0.96f;
        float softAlpha = (1.0f - smoothstep(-2.0f * scale, 18.0f * scale, softDist)) * 0.64f;

        float2 dShadowClose = d - shadowDir * (4.2f * scale);
        float closeDist = length(dShadowClose) - (outerR - toothDepth * 0.3f * (1.0f - toothTri));
        float closeAlpha = (1.0f - smoothstep(-1.0f * scale, 5.8f * scale, closeDist)) * 0.78f;

        float totalShadow = clamp(max(softAlpha, closeAlpha), 0.0f, 0.88f);
        return half4(0.0h, 0.0h, 0.0h, half(totalShadow));
    }

    float2 radDir = r > 1e-4f ? (d / r) : float2(0.0f, -1.0f);
    float2 tanDir = float2(-radDir.y, radDir.x);
    float bodyAA = 1.0f - smoothstep(knurlOuterR - 0.65f, knurlOuterR + 0.35f, r);

    float collarOuterR = outerR - 3.4f * scale;
    float3 finalCol = float3(0.0f);

    // --- B. OUTER 78-TOOTH 3D PYRAMID KNURLED MACHINED STEEL SLEEVE ---
    if (r >= collarOuterR) {
        float facetSign = (knurlPhase < 0.5f) ? -1.0f : 1.0f;
        // Steep outer tooth bevel + sharp alternating facet normals -> authentic CNC steel teeth!
        float radialT = clamp((r - collarOuterR) / max(0.001f, knurlOuterR - collarOuterR), 0.0f, 1.0f);
        float3 N = normalize(float3(
            radDir.x * (0.28f + 0.75f * radialT) + tanDir.x * (facetSign * 0.72f),
            radDir.y * (0.28f + 0.75f * radialT) + tanDir.y * (facetSign * 0.72f),
            0.88f
        ));
        float valleyAO = mix(0.50f, 1.0f, toothTri);
        finalCol = shadePBR(N, float3(0.84f, 0.85f, 0.87f), 0.86f, 0.30f, valleyAO, lights);
        return half4(half3(finalCol * bodyAA), half(bodyAA));
    }

    // --- C. SLOPED ANISOTROPIC LATHE-BRUSHED SILVER COLLAR ---
    float innerSocketR = (capOn > 0.5f) ? (outerR * 0.635f) : (outerR * 0.665f);
    if (r >= innerSocketR) {
        float t = clamp((r - innerSocketR) / max(0.001f, collarOuterR - innerSocketR), 0.0f, 1.0f);
        // Sculpted crowned slope curving gracefully down into the central button socket
        float slope = mix(-0.34f, 0.30f, smoothstep(0.0f, 1.0f, t));
        // Sharp bright machined shoulder chamfer right next to knurled edge
        float outerLip = exp(-pow((1.0f - t) / 0.09f, 2.0f));
        slope += outerLip * 0.36f;
        // Crisp inner bevel dropping into the button socket (catches bright lower-right rim light!)
        float innerBevel = exp(-pow(t / 0.085f, 2.0f));
        slope -= innerBevel * 0.72f;

        float brush = latheBrushedFactor(d, r / scale, 0.0f, lightAngle);
        float3 N = normalize(float3(radDir.x * slope, radDir.y * slope, 1.0f));
        float3 silverAlbedo = float3(0.84f, 0.85f, 0.87f) * mix(0.78f, 1.12f, (brush - 0.35f) / 0.93f);
        float ao = mix(0.66f, 1.0f, smoothstep(0.0f, 0.22f, t)) * mix(0.84f, 1.0f, smoothstep(1.0f, 0.88f, t));
        finalCol = shadePBR(N, silverAlbedo, 0.82f, 0.38f, ao, lights);
        return half4(half3(finalCol), 1.0h);
    }

    // --- D1. STATE A: CONCAVE SATIN-ANODIZED CRIMSON SOFT-RELEASE CAP ---
    if (capOn > 0.5f) {
        float capOuterR = outerR * 0.585f;
        float lipInnerR = capOuterR - 2.3f * scale;

        // Deep recessed socket clearance trench casting real AO around the crimson cap
        if (r > capOuterR) {
            float t = clamp((r - capOuterR) / max(0.001f, innerSocketR - capOuterR), 0.0f, 1.0f);
            // Subtle 120-tooth crimson micro-knurled skirt peeking inside the dark socket
            float skirtPhase = fract(((theta + twistRad) / (2.0f * PI)) * 120.0f);
            float skirtTooth = smoothstep(0.2f, 0.8f, 1.0f - abs(skirtPhase * 2.0f - 1.0f));
            float3 trenchCol = mix(float3(0.16f, 0.03f, 0.035f) * (0.55f + 0.45f * skirtTooth), float3(0.04f, 0.04f, 0.045f), smoothstep(0.15f, 0.65f, t));
            // Lower-right inner socket wall catches soft metallic bounce
            float wallGlint = smoothstep(0.55f, 1.0f, t) * max(dot(normalize(float3(-radDir * 0.8f, 0.5f)), lights.L1), 0.0f);
            trenchCol += float3(0.45f, 0.46f, 0.49f) * wallGlint * 0.55f;
            return half4(half3(trenchCol), 1.0h);
        }

        // Raised convex anodized crimson outer rim lip (catches bright crimson-silver highlight top-left!)
        if (r >= lipInnerR) {
            float u = (r - lipInnerR) / max(0.001f, capOuterR - lipInnerR); // 0 inner edge -> 1 outer edge
            float lipSlope = (u - 0.45f) * 1.9f;
            // Subtle 120-tooth micro-knurl texture right on the outer millimeter of the red lip
            float knurlRed = (u > 0.62f) ? (sin((theta + twistRad) * 120.0f) * 0.18f) : 0.0f;
            float3 N = normalize(float3(radDir.x * lipSlope + tanDir.x * knurlRed, radDir.y * lipSlope + tanDir.y * knurlRed, 1.0f));
            float3 redLipAlbedo = float3(0.72f, 0.13f, 0.15f);
            float ao = mix(0.85f, 0.48f, smoothstep(0.75f, 1.0f, u));
            finalCol = shadePBR(N, redLipAlbedo, 0.62f, 0.25f, ao, lights);
            return half4(half3(finalCol), 1.0h);
        }

        // TRUE 3D PARABOLOID CONCAVE THUMB DISH — SILKY SATIN-MATTE ANODIZED CRIMSON (ZERO plastic hotspot!)
        // z(r) = +depth * (r / R)^2 -> Surface normal N points INWARD toward center:
        // Upper-left inner bowl wall faces AWAY from 11-o'clock key light -> deep velvety #3B0407 shadow!
        // Lower-right 4:45 bowl slope faces DIRECTLY INTO 11-o'clock key light -> broad satin-anodized crimson glow!
        float rn = r / max(lipInnerR, 1.0f); // 0 center -> 1 rim
        float dishSlope = -0.82f * pow(rn, 0.88f); // inward normal!
        float brush = latheBrushedFactor(d, r / scale, twistRad, lightAngle);
        float microRing = sin(r / scale * 10.5f) * 0.022f;
        float3 N = normalize(float3(radDir.x * (dishSlope + microRing), radDir.y * (dishSlope + microRing), 1.0f));

        // Physical rim self-shadowing: upper-left raised rim casts a real curved crescent shadow into the upper-left bowl!
        float rimCast = smoothstep(-0.15f, 0.92f, dot(radDir, lights.L1.xy));
        float bowlSelfShadow = 1.0f - (0.66f * rimCast * smoothstep(0.18f, 0.98f, rn));
        float edgeAO = mix(1.0f, 0.66f, smoothstep(0.84f, 1.0f, rn));

        float3 redAlbedo = float3(0.78f, 0.145f, 0.155f) * mix(0.84f, 1.12f, (brush - 0.35f) / 0.93f);
        // Satin-matte anodized roughness (0.52) -> smooth velvety metallic bloom, zero sharp white plastic dot!
        finalCol = shadePBR(N, redAlbedo, 0.48f, 0.52f, bowlSelfShadow * edgeAO, lights);

        // Rich velvety satin sheen boost across the lower-right illuminated concavity
        float lowerBloom = max(dot(N, lights.L1), 0.0f) * smoothstep(0.05f, 0.88f, dot(-radDir, lights.L1.xy)) * smoothstep(0.10f, 0.95f, rn);
        finalCol += float3(0.32f, 0.065f, 0.055f) * lowerBloom * 0.85f;
        return half4(half3(clamp(finalCol, 0.0f, 1.0f)), 1.0h);
    }

    // --- D2. STATE B: BARE DOMED SATIN-SILVER PLUNGER + 45° CHAMFER + HELICAL M3 THREAD BORE ---
    float plungerR = outerR * 0.630f;
    float funnelR  = 12.6f * scale;
    float boreR    = 8.0f * scale;

    if (r > plungerR) {
        // Dark mechanical clearance gap separating outer knurled collar from bare domed plunger
        float t = clamp((r - plungerR) / max(0.001f, innerSocketR - plungerR), 0.0f, 1.0f);
        float wallGlint = smoothstep(0.55f, 1.0f, t) * max(dot(normalize(float3(-radDir * 0.8f, 0.5f)), lights.L1), 0.0f);
        float3 gapCol = float3(0.045f, 0.047f, 0.052f) + float3(0.45f, 0.46f, 0.49f) * wallGlint * 0.48f;
        return half4(half3(gapCol), 1.0h);
    }

    if (r >= funnelR) {
        // True 3D gently domed satin-brushed aluminum plunger (fine satin roughness 0.40, zero harsh mirror blob)
        float rn = r / max(plungerR, 1.0f);
        float domeSlope = 0.38f * rn + smoothstep(0.86f, 1.0f, rn) * 0.58f;
        float brush = latheBrushedFactor(d, r / scale, 0.0f, lightAngle);
        float3 N = normalize(float3(radDir.x * domeSlope, radDir.y * domeSlope, 1.0f));
        float3 plungerAlbedo = float3(0.87f, 0.88f, 0.90f) * mix(0.82f, 1.12f, (brush - 0.35f) / 0.93f);
        float ao = mix(0.92f, 1.0f, smoothstep(0.0f, 0.14f, (r - funnelR) / (plungerR - funnelR)))
                 * mix(1.0f, 0.66f, smoothstep(0.90f, 1.0f, rn));
        finalCol = shadePBR(N, plungerAlbedo, 0.82f, 0.40f, ao, lights);
        return half4(half3(finalCol), 1.0h);
    }

    if (r >= boreR) {
        // 45° Machined Chamfer Funnel leading down into the M3 cable-release socket!
        // Normal slopes inward at 45° -> upper-left funnel dark gunmetal, lower-right funnel bright brushed steel!
        float t = (r - boreR) / max(0.001f, funnelR - boreR);
        float brush = latheBrushedFactor(d, r / scale, 0.0f, lightAngle);
        float3 N = normalize(float3(-radDir.x * 0.95f, -radDir.y * 0.95f, 0.72f));
        float ao = mix(0.55f, 1.0f, t);
        finalCol = shadePBR(N, float3(0.76f, 0.77f, 0.80f) * brush, 0.90f, 0.24f, ao, lights);
        return half4(half3(finalCol), 1.0h);
    }

    // Deep M3 Threaded Cable-Release Bore with true analytical helical screw-thread normals!
    float boreFrac = r / max(boreR, 1.0f); // 0 center -> 1 outer wall
    // Helical pitch: 4.5 turns spiraling cleanly down into the bore!
    float helixPhase = (boreR - r) / (1.55f * scale) * 2.0f * PI + theta + twistRad * 0.8f;
    float threadRidge = sin(helixPhase);
    float threadDeriv = cos(helixPhase);

    // Inner cylindrical bore wall leans inward + modulated by helical thread crest derivative!
    float3 Nbore = normalize(float3(
        -radDir.x * (0.85f + 0.55f * threadDeriv),
        -radDir.y * (0.85f + 0.55f * threadDeriv),
        0.48f
    ));
    float depthDark = smoothstep(0.16f, 0.96f, boreFrac);
    float ridgeSpec = max(dot(Nbore, lights.L1), 0.0f);
    float ridgeHighlight = pow(ridgeSpec, 3.2f) * smoothstep(-0.1f, 0.85f, threadRidge) * depthDark;
    float3 boreCol = float3(0.025f, 0.026f, 0.028f)
                   + float3(0.68f, 0.70f, 0.74f) * ridgeHighlight * 0.95f
                   + float3(0.18f, 0.19f, 0.21f) * ridgeSpec * depthDark * 0.35f;

    // Subtle dark striker floor pin at exact bore center
    float pinMask = 1.0f - smoothstep(1.3f * scale, 2.0f * scale, r);
    if (pinMask > 0.001f) {
        float2 dp = d / max(1.8f * scale, 1.0f);
        float3 Npin = normalize(float3(dp.x * 0.7f, dp.y * 0.7f, 1.0f));
        float3 pinCol = shadePBR(Npin, float3(0.32f, 0.29f, 0.25f), 0.78f, 0.32f, 0.65f, lights);
        boreCol = mix(boreCol, pinCol, pinMask);
    }

    return half4(half3(clamp(boreCol, 0.0f, 1.0f)), 1.0h);
}

// ============================================================================
// 5. FOCAL RAIL PBR SHADER: 3D Milled Groove + 5 Mirror Black-Chrome Bearings + Sliding Silver Sphere
// ============================================================================
[[ stitchable ]] half4 quicksnapFocalRailPBR(
    float2 position,
    half4 currentColor,
    float2 size,
    float grooveCenterY,
    float grooveHeight,
    float activeX,
    float tiltX
) {
    using namespace qs;
    StudioLights lights = makeLights(tiltX);
    float lightAngle = -2.14f + tiltX * 0.25f;

    float padX = 3.0f;
    float gRadius = grooveHeight * 0.5f;
    float halfSpan = max(8.0f, size.x * 0.5f - padX - gRadius);
    float2 gCenter = float2(size.x * 0.5f, grooveCenterY);
    float2 pG = position - gCenter;

    float dGroove = sdCapsuleX(pG, halfSpan, gRadius);
    float filletW = 2.6f; // Wide 3D rounded chamfer curving from chassis down into the milled slot!

    float3 col = float3(0.0f);
    float alpha = 0.0f;

    // --- A. 3D MILLED CAPSULE GROOVE + ROUNDED CHAMFER FILLET ---
    if (dGroove <= filletW) {
        if (dGroove > 0.0f) {
            // Rounded chamfer shoulder lip around the milled groove:
            // Top chamfer slopes away from 11-o'clock (deep dark shadow),
            // Bottom chamfer slopes directly INTO 11-o'clock (crisp luminous satin-metal lip catchlight!).
            float2 q = float2(pG.x - clamp(pG.x, -halfSpan, halfSpan), pG.y);
            float2 outDir = length(q) > 1e-4f ? normalize(q) : float2(0.0f, 1.0f);
            float t = dGroove / filletW; // 0 inner slot edge -> 1 flush with chassis
            float chamferSlope = -mix(1.35f, 0.0f, smoothstep(0.0f, 1.0f, t)); // inward slope!
            float2 bead = beadNormal2D(position, 0.95f, 0.06f);
            float3 N = normalize(float3(outDir.x * chamferSlope + bead.x, outDir.y * chamferSlope + bead.y, 1.0f));
            float lipAO = mix(0.62f, 1.0f, t);
            col = shadePBR(N, float3(0.14f, 0.142f, 0.146f), 0.52f, 0.38f, lipAO, lights);
            alpha = 1.0f - smoothstep(filletW - 0.8f, filletW, dGroove);
        } else {
            // Inside recessed CNC milled trough (#060607) with directional top-wall cast shadow + subtle floor bounce
            float depthY = clamp((pG.y + gRadius) / max(grooveHeight, 1.0f), 0.0f, 1.0f); // 0 top wall -> 1 bottom wall
            float topWallShadow = smoothstep(0.10f, 0.72f, depthY);
            float bottomBounce = smoothstep(0.68f, 1.0f, depthY) * 0.14f;
            float rimAO = smoothstep(0.0f, 2.2f, -dGroove);
            col = float3(0.024f, 0.025f, 0.028f) * mix(0.35f, 1.0f, topWallShadow) * mix(0.45f, 1.0f, rimAO)
                + float3(0.16f, 0.165f, 0.175f) * bottomBounce;
            alpha = 1.0f;

            // --- B. 5 GLOSSY 3D BLACK-CHROME STEEL BEARING BALLS SEATED IN RECESSED SOCKETS ---
            float stepW = size.x * 0.2f;
            float ballR = min(5.15f, gRadius * 0.68f);
            for (int i = 0; i < 5; i++) {
                float cx = (float(i) + 0.5f) * stepW;
                float2 db = position - float2(cx, grooveCenterY);
                float rb = length(db);

                // Recessed dark circular dimple socket under each steel ball
                float socketShadow = 1.0f - smoothstep(ballR * 0.90f, ballR + 2.2f, length(db - float2(0.4f, 0.8f)));
                col *= mix(1.0f, 0.18f, socketShadow);

                if (rb <= ballR + 0.5f) {
                    float ballAA = 1.0f - smoothstep(ballR - 0.55f, ballR + 0.35f, rb);
                    float2 bp = db / max(ballR, 1.0f);
                    float bz = sqrt(max(0.02f, 1.0f - min(0.99f, dot(bp, bp))));
                    float3 Nball = normalize(float3(bp.x, bp.y, bz));

                    // Mirror black-chrome environment reflection (curved studio softbox + dark equatorial band + lower bounce!)
                    float3 R = reflect(-lights.V, Nball);
                    float softbox = smoothstep(0.76f, 0.96f, dot(R, normalize(float3(-0.48f + tiltX * 0.2f, -0.58f, 0.66f))));
                    float tightPin = pow(max(dot(Nball, normalize(lights.L1 + lights.V)), 0.0f), 64.0f);
                    float lowerRefl = smoothstep(0.30f, 0.88f, dot(R, lights.L2)) * 0.24f;
                    float fresnel = pow(1.0f - max(dot(Nball, lights.V), 0.0f), 3.0f);

                    float3 chromeCol = float3(0.045f, 0.047f, 0.052f)
                                     + float3(0.88f, 0.90f, 0.95f) * (softbox * 0.78f + tightPin * 0.85f)
                                     + float3(0.32f, 0.34f, 0.38f) * (lowerRefl + fresnel * 0.32f);
                    col = mix(col, clamp(chromeCol, 0.0f, 1.0f), ballAA);
                }
            }
        }
    }

    // Convert base groove/lip to premultiplied before compositing proud silver sphere + its cast shadow
    float3 pmCol = clamp(col, 0.0f, 1.0f) * alpha;
    float pmAlpha = alpha;

    // --- C. PROUD SLIDING 19.5pt BRUSHED STAINLESS-STEEL SPHERE + REAL CAST SHADOW ON GROOVE & CHASSIS ---
    float beadR = 9.8f;
    float2 dBead = position - float2(activeX, grooveCenterY);
    float rBead = length(dBead);

    // Directional 5-o'clock soft + contact shadow cast BY the silver sphere onto the groove lip and chassis!
    float2 beadShadowPos = dBead - float2(2.2f - tiltX * 1.2f, 4.4f);
    float rShadow = length(beadShadowPos);
    float beadCastAlpha = (1.0f - smoothstep(beadR * 0.65f, beadR * 1.55f, rShadow)) * 0.78f;
    if (beadCastAlpha > 0.002f) {
        pmCol *= (1.0f - beadCastAlpha);
        pmAlpha = beadCastAlpha + pmAlpha * (1.0f - beadCastAlpha);
    }

    if (rBead <= beadR + 0.55f) {
        float beadAA = 1.0f - smoothstep(beadR - 0.6f, beadR + 0.35f, rBead);
        float2 bp = dBead / max(beadR, 1.0f);
        float bz = sqrt(max(0.04f, 1.0f - min(0.98f, dot(bp, bp))));
        float3 Nbead = normalize(float3(bp.x, bp.y, bz));

        // Concentric lathe-turned satin brushed stainless-steel sheen on a 3D sphere (Panel 04!)
        float brush = latheBrushedFactor(dBead, rBead * 1.45f, 0.0f, lightAngle);
        float3 steelAlbedo = float3(0.86f, 0.87f, 0.89f) * mix(0.78f, 1.16f, (brush - 0.35f) / 0.93f);
        float3 steelCol = shadePBR(Nbead, steelAlbedo, 0.84f, 0.38f, 1.0f, lights);

        // Smooth satin metallic dome roll-off (bright 11-o'clock satin sheen, rich dark 5-o'clock curvature)
        float domeRoll = mix(0.46f, 1.08f, smoothstep(-0.68f, 0.85f, dot(Nbead, lights.L1)));
        steelCol *= domeRoll;
        // Subtle reflected warm bounce along bottom-right edge from chassis/groove
        float rimBounce = pow(1.0f - max(dot(Nbead, lights.V), 0.0f), 2.4f) * smoothstep(0.15f, 0.90f, dot(Nbead, lights.L2));
        steelCol += float3(0.30f, 0.31f, 0.33f) * rimBounce;
        steelCol = clamp(steelCol, 0.0f, 1.0f);

        pmCol = steelCol * beadAA + pmCol * (1.0f - beadAA);
        pmAlpha = beadAA + pmAlpha * (1.0f - beadAA);
    }

    return half4(half3(clamp(pmCol, 0.0f, 1.0f)), half(clamp(pmAlpha, 0.0f, 1.0f)));
}
