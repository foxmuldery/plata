#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

/// 272-byte strictly 16-byte aligned uniform block shared identically between Swift and MSL.
struct MonochromeUniforms {
    float4 filmWeightsAndGain;   // xyz: emulsion linear sRGB weights, w: maxAutoGain (12.0 soft / 1.0 raw)
    float4 filterTransAndP3;     // xyz: optical filter linear transmission, w: isDisplayP3 (0 or 1)
    float4 hdCore;               // x: blackFloor, y: whiteCeil, z: pivotEV, w: baseContrast
    float4 hdCurveAndOffsets;    // x: nu, y: eps, z: gradeOffset (-5..+5), w: highlightsOffset (-5..+5)
    float4 acutanceAndBypass;    // x: shadowsOffset (-5..+5), y: acutanceAmount, z: acutanceRadius@3K, w: bypassRaw
    float4 halationAndZoom;      // x: halationThresh, y: halationAmount, z: halationRadiusFrac, w: zoom
    float4 grainParams;          // x: grainStrength, y: grainFineScale@3K, z: grainClumpMix, w: grainShadowFloor
    float4 grainSeedAndPan;      // x: grainOffset (-5..+5), y: grainSeed, zw: pan
    float4 sizes;                // xy: imageSize, zw: viewSize
    float4 toneShadowAndDmax;    // xyz: shadow linear mult (L* ~ 20), w: seleniumDmaxBoost
    float4 toneMidAndVignette;   // xyz: midtone linear mult (L* ~ 50), w: vignetteStrength
    float4 toneHighAndReserved;  // xyz: highlight linear mult (L* ~ 96), w: halationActive (0 or 1)
    float4 spectralTileAndTau;   // x: stockTileIdx (0..5 or -1), y: filterTileIdx (0..4), z: tau81, w: useSpectralLUT (0/1)
    float4 emulsionCraft;        // x: filmSoftness (0..0.45), y: callierQ (0..0.38), z: grainMorphology (0=tab..1=cubic), w: showZebra (0/1)
    float4 darkroomCraft;        // x: chemistryMode (0=STD,1=2-BATH,2=2-TRAY,3=SPLIT), y: showZoneMap (0/1), z: tpdfDither (0/1), w: reserved
    float4 opticalAperture;      // x: shallowBokehStrength (0..1), yz: normalized focusPoint UV, w: deepClarityBoost (0..0.35)
    float4 liveNoiseAndPadding; // x: 实时 ISO 噪声因子；yzw: 共享 ABI 显式保留
};

static_assert(sizeof(MonochromeUniforms) == 272, "Monochrome uniform size");
static_assert(alignof(MonochromeUniforms) == 16, "Monochrome uniform alignment");
static_assert(__builtin_offsetof(MonochromeUniforms, liveNoiseAndPadding) == 256, "Live ISO uniform offset");

struct BlurUniforms {
    float2 texelStep;
    float  useGreenChannel;      // 1.0 when reading halation energy from Pass 1 baseTex.g; 0.0 when reading .r
    float  _pad;
};

/// 1040-byte strictly 16-byte aligned non-destructive parametric Linear Dodge & Burn uniform block (up to 32 primitives).
struct DodgeBurnUniforms {
    float4 header;               // x: count (0..32), y: showMaskOverlay (0/1), z: sigmaRangeEV (0.90), w: reserved
    float4 d0[32];               // xy: p0 UV, zw: p1 UV (normalized photo coordinates [0..1])
    float4 d1[32];               // x: floor(toolType 0/1/2) + clamp(radius, 0.03, 0.85), y: deltaEV, z: seedLogLuma, w: edgeLock (0/1)
};

/// Evaluates cumulative physical linear exposure deltaEV at normalized photo UV using enlarger penumbra
/// falloff and optional seed-luma Gaussian affinity edge-locking (eliminates boundary halo spillover).
static inline float evalDodgeBurnDeltaEV(
    float2 photoUv,
    float  pixelLogLuma,
    constant DodgeBurnUniforms& db
) {
    int count = min(int(db.header.x + 0.5f), 32);
    if (count <= 0) return 0.0f;

    float sigmaR = max(db.header.z, 0.25f);
    float invTwoSigma2 = 0.5f / (sigmaR * sigmaR);
    float totalEV = 0.0f;

    for (int i = 0; i < count; i++) {
        float4 p = db.d0[i];
        float4 m = db.d1[i];
        float2 p0 = p.xy;
        float2 p1 = p.zw;
        float toolType = floor(m.x);
        float radius = max(fract(m.x), 0.03f);
        float deltaEV = m.y;
        float seedLog = m.z;
        float edgeLock = m.w;

        float spatialW = 0.0f;
        if (toolType < 0.5f) {
            // Tool 0: Enlarger Wand soft penumbra capsule
            float2 seg = p1 - p0;
            float segLen2 = dot(seg, seg);
            float t = (segLen2 > 1e-6f) ? clamp(dot(photoUv - p0, seg) / segLen2, 0.0f, 1.0f) : 0.0f;
            float dist = length(photoUv - (p0 + seg * t));
            float f = smoothstep(radius, 0.0f, dist);
            spatialW = f * f;
        } else if (toolType < 1.5f) {
            // Tool 1: Linear Graduated Edge-Burning Card (p0 = full strength side, p1 = zero falloff line)
            float2 v = p1 - p0;
            float vLen2 = max(dot(v, v), 1e-4f);
            float t = clamp(dot(photoUv - p0, v) / vLen2, 0.0f, 1.0f);
            spatialW = smoothstep(1.0f, 0.0f, t);
        } else {
            // Tool 2: Radial Enlarger Spotlight / Vignette Card (center p0, radius = length(p1 - p0))
            float rSpan = max(length(p1 - p0), radius);
            float d = length(photoUv - p0) / max(rSpan, 0.04f);
            float f = smoothstep(1.0f, 0.12f, d);
            spatialW = f * f;
        }

        if (spatialW > 1e-4f) {
            if (edgeLock > 0.5f) {
                float diff = pixelLogLuma - seedLog;
                float affinity = exp(-diff * diff * invTwoSigma2);
                spatialW *= affinity;
            }
            totalEV += spatialW * deltaEV;
        }
    }
    return clamp(totalEV, -3.0f, 3.0f);
}

vertex VertexOut plataQuadVertex(uint vid [[vertex_id]]) {
    constexpr float2 positions[4] = {
        float2(-1.0f, -1.0f),
        float2( 1.0f, -1.0f),
        float2(-1.0f,  1.0f),
        float2( 1.0f,  1.0f)
    };
    constexpr float2 uvs[4] = {
        float2(0.0f, 1.0f),
        float2(1.0f, 1.0f),
        float2(0.0f, 0.0f),
        float2(1.0f, 0.0f)
    };
    VertexOut out;
    out.position = float4(positions[vid], 0.0f, 1.0f);
    out.uv = uvs[vid];
    return out;
}

// MARK: - Stage 1: Exact sRGB / Display P3 -> Non-Negative Linear sRGB

static inline float3 srgbEOTF3(float3 v) {
    float3 a = abs(v);
    float3 lin = select(pow((a + 0.055f) / 1.055f, float3(2.4f)), a / 12.92f, a <= float3(0.04045f));
    return copysign(lin, v);
}

static inline float srgbEOTF1(float v) {
    float a = abs(v);
    float lin = (a <= 0.04045f) ? (a / 12.92f) : pow((a + 0.055f) / 1.055f, 2.4f);
    return copysign(lin, v);
}

static inline float3 srgbOETF3(float3 lin) {
    float3 x = max(lin, float3(0.0f));
    return select(1.055f * pow(x, float3(1.0f / 2.4f)) - 0.055f, 12.92f * x, x <= float3(0.0031308f));
}

static inline float srgbOETF1(float lin) {
    float x = max(lin, 0.0f);
    return (x <= 0.0031308f) ? (12.92f * x) : (1.055f * pow(x, 1.0f / 2.4f) - 0.055f);
}

static inline float3 displayP3ToLinearSRGBSafe(float3 encoded, bool isDisplayP3) {
    float3 lin = srgbEOTF3(encoded);
    if (isDisplayP3) {
        // Exact D65 Display P3 -> Linear sRGB matrix (column-major in MSL)
        const float3x3 M_P3_to_sRGB = float3x3(
            float3( 1.2249402f, -0.0420570f, -0.0196376f),
            float3(-0.2249402f,  1.0420570f, -0.0786360f),
            float3( 0.0000000f,  0.0000000f,  1.0982736f)
        );
        lin = M_P3_to_sRGB * lin;
    }
    // Unified cross-platform SDR Linear-sRGB [0, 1] working domain:
    // Matches Android's explicit sRGB-decoded Bitmap -> GLES sRGB EOTF domain so out-of-gamut
    // Display P3 primaries never produce negative channels or >1.0 highlight divergence across platforms.
    return clamp(lin, float3(0.0f), float3(1.0f));
}

// MARK: - Stage 2: Emulsion Spectral Sensitivity x Optical Contrast Filter

static inline float mixSpectralWithFilter(
    float3 rgbLin,
    float3 filmWeights,
    float3 filterTrans,
    float  maxAutoGain
) {
    float3 wRaw = filmWeights * filterTrans;
    float  tau  = wRaw.r + wRaw.g + wRaw.b;
    // Normal combinations: gain = 1/tau (0 EV drift).
    // Orthochromatic red-blind x R25: clamped at maxAutoGain (12x -> darkened optical silhouette).
    float  gain = min(1.0f / max(tau, 1e-4f), maxAutoGain);
    return max(dot(rgbLin, wRaw) * gain, 0.0f);
}

/// Zero-GPL 81-Wavelength (380-780 nm) Continuous Spectral Chromaticity Lookup.
/// Uses exact degree-1 homogeneity L(R,G,B) = (R+G+B) * q_81wl(r, g) with 64x64 Float16 tiles.
static inline float mixSpectral81WL(
    float3 rgbLin,
    texture2d<float> spectralAtlas,
    float4 spectralTileAndTau,
    float3 filmWeights,
    float3 filterTrans,
    float  maxAutoGain
) {
    if (spectralTileAndTau.w < 0.5f || spectralTileAndTau.x < -0.5f) {
        return mixSpectralWithFilter(rgbLin, filmWeights, filterTrans, maxAutoGain);
    }
    float S = rgbLin.r + rgbLin.g + rgbLin.b;
    if (S <= 1e-6f) {
        return 0.0f;
    }
    float2 rg = clamp(rgbLin.rg / S, 0.0f, 1.0f);
    // Clamp strictly inside texel centers [0.5/64, 63.5/64] so adjacent atlas tiles never bleed
    float2 tileUV = (0.5f + rg * 63.0f) / 64.0f;
    float2 atlasUV = float2(
        (spectralTileAndTau.x + tileUV.x) / 6.0f,
        (spectralTileAndTau.y + tileUV.y) / 5.0f
    );
    constexpr sampler lutSampler(address::clamp_to_edge, filter::linear);
    float q = spectralAtlas.sample(lutSampler, atlasUV).r;
    float tau = max(spectralTileAndTau.z, 1e-5f);
    // Normal combinations (1/tau <= maxAutoGain): factor = 1.0 (0.00008 error on D65 neutral gray!)
    // Optical-block combos (ORTHO 100 x R25): factor = maxAutoGain * tau < 1.0 (true dark optical cutoff)
    float autoGainFactor = min(1.0f, maxAutoGain * tau);
    return max(S * q * autoGainFactor, 0.0f);
}

// MARK: - Stage 3: Generalized Asymmetric Log-Richards H&D Characteristic Curve

static inline float evalHDCurveRaw(
    float L_lin,
    float blackFloor,
    float whiteCeil,
    float pivotEV,
    float contrast,
    float nu,
    float eps
) {
    constexpr float m = 0.4614f; // sRGB anchor for 18% Zone V neutral gray
    float mPowNu = pow(m, nu);
    float q = (1.0f / mPowNu) - 1.0f;
    float B = contrast * (nu / (m * (1.0f - mPowNu))) * 0.215f;

    float x0 = log2(eps / (0.18f + eps)) - pivotEV;
    float r0 = pow(1.0f + q * exp(-B * x0), -1.0f / nu);

    float x  = log2((max(L_lin, 0.0f) + eps) / (0.18f + eps)) - pivotEV;
    float r  = pow(1.0f + q * exp(-B * x), -1.0f / nu);

    float yNorm = clamp((r - r0) / max(1.0f - r0, 1e-5f), 0.0f, 1.0f);
    return blackFloor + (whiteCeil - blackFloor) * yNorm;
}

static inline float2 evalHDCurveAndSlopeWithBias(float L_lin, constant MonochromeUniforms& u, float gradeBias) {
    float blackFloor = u.hdCore.x;
    float whiteCeil  = u.hdCore.y;
    float pivotEV    = u.hdCore.z;
    float grade      = u.hdCurveAndOffsets.z + gradeBias;
    float contrast   = clamp(u.hdCore.w * pow(2.0f, grade * 0.145f), 0.30f, 3.20f);
    float nu         = clamp(u.hdCurveAndOffsets.x * (1.0f - grade * 0.035f), 0.38f, 2.20f);
    float eps        = u.hdCurveAndOffsets.y;

    float y = evalHDCurveRaw(L_lin, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);

    // Exact local sensitometric transfer derivative dY/d(log2 E) at this pixel's exposure (+/- 0.25 EV).
    // Drives photochemical grain amplification directly from the stock's actual H&D + paper Grade slope.
    float yHi = evalHDCurveRaw(L_lin * 1.1892071f, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
    float yLo = evalHDCurveRaw(L_lin * 0.8408964f, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
    float dYdEV = max((yHi - yLo) * 2.0f, 0.0f);

    // Darkroom zone-separated Shadows & Highlights vernier offsets (-5..+5; exact no-op at 0)
    float shadows    = u.acutanceAndBypass.x;
    float highlights = u.hdCurveAndOffsets.w;
    if (abs(shadows) > 1e-4f || abs(highlights) > 1e-4f) {
        float shadowMask    = pow(1.0f - y, 2.15f);
        float highlightMask = pow(y, 1.95f);
        y = clamp(y + (shadows * 0.034f) * shadowMask + (highlights * 0.032f) * highlightMask, 0.0f, 1.0f);
    }
    return float2(y, dYdEV);
}

static inline float evalSplitGradePaper(float lVal, float t00, float t5) {
    float tNeg = pow(max(lVal, 1e-5f) / 0.18f, -0.65f);
    float e0 = 0.392f * tNeg;
    // Calibrated 3-emulsion green log-speeds (+0.74, +0.02, -0.70), unified blue log-speed (-0.06)
    const float b0 = 0.8709636f; // 10^-0.06
    float e1 = max(e0 * (t00 * 5.4954087f + t5 * b0), 1e-6f);
    float e2 = max(e0 * (t00 * 1.0471285f + t5 * b0), 1e-6f);
    float e3 = max(e0 * (t00 * 0.1995262f + t5 * b0), 1e-6f);
    float d1 = 0.31f / (1.0f + exp(-12.1f * log10(e1)));
    float d2 = 0.36f / (1.0f + exp(-12.1f * log10(e2)));
    float d3 = 0.33f / (1.0f + exp(-12.1f * log10(e3)));
    float dPaper = 2.07f * (d1 + d2 + d3);
    const float dMaxFloor = 0.00851138f; // 10^-2.07
    float rLin = clamp((pow(10.0f, -dPaper) - dMaxFloor) / (1.0f - dMaxFloor), 0.0f, 1.0f);
    return srgbOETF1(rLin);
}

// MARK: - Geometry Cover UV Helper

static inline float2 computeCoverUv(float2 uv, float2 imageSize, float2 viewSize, float zoom, float2 pan) {
    float imgAspect  = max(imageSize.x / max(imageSize.y, 1.0f), 0.001f);
    float viewAspect = max(viewSize.x / max(viewSize.y, 1.0f), 0.001f);
    float2 c = uv - 0.5f;
    if (viewAspect > imgAspect) {
        c.y *= imgAspect / viewAspect;
    } else {
        c.x *= viewAspect / imgAspect;
    }
    c /= max(zoom, 1.0f);
    c -= pan;
    return c + 0.5f;
}

// MARK: - Isotropic Zero-Grid 2D Simplex Silver-Halide Crystal Morphology

static inline float3 mod289_3(float3 x) { return x - floor(x * (1.0f / 289.0f)) * 289.0f; }
static inline float2 mod289_2(float2 x) { return x - floor(x * (1.0f / 289.0f)) * 289.0f; }
static inline float3 permute3(float3 x) { return mod289_3(((x * 34.0f) + 1.0f) * x); }

/// Equilateral-triangle 2D Simplex noise normalized to zero mean and unit standard deviation (std ~ 1.0).
/// Completely eliminates Cartesian 90-degree square grid/template artifacts at every magnification.
static inline float simplexUnit2D(float2 v) {
    constexpr float4 C = float4(
         0.211324865405187f,  // (3.0 - sqrt(3.0)) / 6.0
         0.366025403784439f,  // 0.5 * (sqrt(3.0) - 1.0)
        -0.577350269189626f,  // -1.0 + 2.0 * C.x
         0.024390243902439f   // 1.0 / 41.0
    );

    float2 i  = floor(v + dot(v, C.yy));
    float2 x0 = v - i + dot(i, C.xx);

    float2 i1 = (x0.x > x0.y) ? float2(1.0f, 0.0f) : float2(0.0f, 1.0f);
    float4 x12 = x0.xyxy + C.xxzz;
    x12.xy -= i1;

    i = mod289_2(i);
    float3 p = permute3(permute3(i.y + float3(0.0f, i1.y, 1.0f)) + i.x + float3(0.0f, i1.x, 1.0f));

    float3 m = max(0.5f - float3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0f);
    m = m * m;
    m = m * m;

    float3 x = 2.0f * fract(p * C.www) - 1.0f;
    float3 h = abs(x) - 0.5f;
    float3 ox = floor(x + 0.5f);
    float3 a0 = x - ox;

    m *= 1.79284291400159f - 0.85373472095314f * (a0 * a0 + h * h);

    float3 g;
    g.x  = a0.x * x0.x   + h.x * x0.y;
    g.yz = a0.yz * x12.xz + h.yz * x12.yw;

    // Raw 130*dot(m,g) has stdev ~ 0.470; scale by 2.13 for calibrated unit-variance N(0,1)
    return 130.0f * dot(m, g) * 2.13f;
}

/// Computes organic, non-repeating, domain-warped multi-scale silver-halide crystal density noise
/// anchored to negative physical coordinates with hardware derivative band-limiting and
/// Tabular (silky flat platelet) vs Cubic (crisp 3D faceted silver) crystal morphology shaping.
static inline float evalOrganicSilverGrain(
    float2 filmCoord,
    float  fineScale,
    float  clumpMix,
    float  seed,
    float  localTone,
    float  morphology,
    bool   fastLive
) {
    // Seed-derived non-repeating phase shifts wrapped safely inside [0, 289) for full FP32 precision
    float2 offFine   = fract(float2(seed * 0.75487766f, seed * 0.56984029f)) * 211.0f;
    float2 offClump  = fract(float2(seed * 0.41321973f + 0.37f, seed * 0.83928675f + 0.19f)) * 211.0f;

    // Hardware 2x2 quad derivative band-limiting: zero moire when zoomed out, full crystal detail at 3x zoom
    float2 fw = fwidth(filmCoord);
    float filmUnitsPerDisplayPx = max(length(fw) * 0.7071f, 0.20f);

    // 1. Fine discrete silver-halide micro-crystals (equilateral simplex, zero square axes)
    float fineUnit = max(fineScale, 0.65f);
    float2 pFine = filmCoord / fineUnit;
    // Slight non-collinear rotation (19.3 deg) to break horizontal/vertical scan alignment
    const float2x2 rotFine = float2x2(float2(0.9438f, 0.3305f), float2(-0.3305f, 0.9438f));
    float nFineRaw = simplexUnit2D(rotFine * pFine + offFine);
    // Band-limit fine octave gently when sub-pixel so live viewfinder never shimmers harshly
    float fineAA = 1.0f - smoothstep(0.55f, 2.4f, filmUnitsPerDisplayPx / fineUnit);
    float nFine = nFineRaw * mix(0.62f, 1.0f, fineAA);

    // 2. Developed silver clumps (rotated 37.4 deg; live viewfinder skips 2-octave domain warp & mottle for -60% ALU,
    //    while final shutter capture & Darkroom run the full 5-octave organic crystal model!)
    const float2x2 rotClump = float2x2(float2(0.7944f, 0.6074f), float2(-0.6074f, 0.7944f));
    float2 pClump = (rotClump * filmCoord) / (fineUnit * 2.38f);
    float m = clamp(morphology, 0.0f, 1.0f);
    float nClump;
    float nMottle = 0.0f;
    if (fastLive) {
        nClump = simplexUnit2D(pClump + offClump);
    } else {
        float2 offWarp   = fract(float2(seed * 0.61803399f + 0.53f, seed * 0.27182818f + 0.71f)) * 211.0f;
        float2 offMottle = fract(float2(seed * 0.31415926f + 0.11f, seed * 0.91827364f + 0.63f)) * 211.0f;
        float warpAmp = mix(0.16f, 0.28f, m);
        float2 warp = float2(
            simplexUnit2D(pClump * 0.58f + offWarp),
            simplexUnit2D(pClump * 0.58f + offWarp + float2(37.1f, 73.9f))
        ) * warpAmp;
        nClump = simplexUnit2D(pClump + warp + offClump);

        // 3. Subtle low-frequency gelatin/agitation micro-mottle (rotated 112.7 deg)
        const float2x2 rotMottle = float2x2(float2(-0.3859f, 0.9225f), float2(-0.9225f, -0.3859f));
        float2 pMottle = (rotMottle * filmCoord) / (fineUnit * 5.4f);
        nMottle = simplexUnit2D(pMottle + offMottle);
    }

    // Exposure-coupled crystal morphology:
    // Darker exposures trigger larger fast silver crystals first (+clump dominance);
    // Brighter exposures fill with dense overlapping smaller crystals (-clump dominance).
    float exposureClumpShift = mix(0.12f, -0.10f, localTone);
    float effClump = clamp(clumpMix + exposureClumpShift, 0.06f, 0.84f);

    // Variance-conserving blend of fine micro-crystals + organic clumps
    float varNorm12 = rsqrt((1.0f - effClump) * (1.0f - effClump) + effClump * effClump);
    float combined = mix(nFine, nClump, effClump) * varNorm12;

    // Crystal Geometry Shaping (Tabular Flat Crystal vs Cubic 3D Silver):
    // - Tabular (morphology ~ 0.1): soft tanh compression -> silky smooth continuous gradations
    // - Cubic   (morphology ~ 0.8): crisper faceted crystal peaks -> unmistakable documentary bite
    float tabularShape = tanh(combined * 0.82f) * 1.24f;
    float absC = abs(combined);
    float cubicShape = copysign(pow(max(absC, 1e-4f), 0.84f) * 1.06f, combined);
    float shaped = mix(tabularShape, cubicShape, m);
    if (fastLive) return shaped * 0.96f;

    float mottleWeight = mix(0.09f, 0.16f, m);
    return shaped * 0.94f + nMottle * mottleWeight;
}

// MARK: - Fast Bypass Pass (Long-Press Raw Color Comparison)

fragment float4 plataBypassFragment(
    VertexOut in [[stage_in]],
    texture2d<float> photoTex [[texture(0)]],
    constant MonochromeUniforms& u [[buffer(0)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);
    float2 uv = computeCoverUv(in.uv, u.sizes.xy, u.sizes.zw, u.halationAndZoom.w, u.grainSeedAndPan.zw);
    if (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f) {
        return float4(0.035f, 0.035f, 0.043f, 1.0f);
    }
    return float4(photoTex.sample(linSampler, uv).rgb, 1.0f);
}

// 红外叶绿素判别必须同时满足绝对亮度和净绿光余量。暗部半影区中，
// 绿噪的绝对能量很低，除以近零色度分母却会伪装成高饱和；0.045 保证分母稳定。
static inline float infraredExposure(float baseExposureLin, float3 centerLin, float3 chromaAvgLin, float isoNoiseFactor,
                                    float3 filmWeights, float3 filterTrans) {
    float rgbSum = centerLin.r + centerLin.g + centerLin.b + 0.02f;
    float skyExcess = max(centerLin.b - max(centerLin.r, centerLin.g * 0.96f), 0.0f) / rgbSum;
    float skyMask = smoothstep(0.03f, 0.28f, skyExcess);
    float rec709Luma = dot(centerLin, float3(0.2126f, 0.7152f, 0.0722f));
    float lumaLo = mix(0.028f, 0.058f, isoNoiseFactor);
    float lumaHi = mix(0.110f, 0.165f, isoNoiseFactor);
    float shadowLumaGate = smoothstep(lumaLo, lumaHi, rec709Luma);
    float greenDominance = chromaAvgLin.g - max(chromaAvgLin.r * 0.88f, chromaAvgLin.b * 1.08f);
    float greenGate = smoothstep(mix(0.012f, 0.028f, isoNoiseFactor),
                                 mix(0.065f, 0.095f, isoNoiseFactor), greenDominance);
    float maxChannel = max(chromaAvgLin.r, max(chromaAvgLin.g, chromaAvgLin.b));
    float relativeGreen = clamp(greenDominance / (maxChannel + 0.045f), 0.0f, 1.0f);
    float woodMask = shadowLumaGate * greenGate * smoothstep(0.035f, 0.22f, relativeGreen);
    // Keep the original multiply order for color-neutral glass (UV, BM, ST).
    if (all(filterTrans == float3(1.0f))) {
        return (baseExposureLin * mix(1.0f, 0.14f, skyMask)) * exp2(woodMask * 1.60f * 1.75f);
    }
    float redPurity = filterTrans.r / max(filterTrans.r + filterTrans.g + filterTrans.b, 1e-4f);
    float irLongpass = smoothstep(0.34f, 0.97f, redPurity);
    float irGreenBlock = 1.0f - smoothstep(0.18f, 0.32f, redPurity);
    float irCarrier = max(dot(centerLin, filmWeights), 0.0f);
    float carrierExp = mix(baseExposureLin, irCarrier, woodMask * irLongpass);
    float skyFloor = 0.14f - 0.11f * irLongpass + 0.22f * irGreenBlock;
    float woodStrength = 1.60f + 0.45f * irLongpass - 1.45f * irGreenBlock;
    return (carrierExp * mix(1.0f, skyFloor, skyMask)) * exp2(woodMask * woodStrength * 1.75f);
}

// MARK: - Pass 1: Linearize -> Spectral x Filter -> H&D Curve + Local Slope dY/dEV + Halation Energy (RGBA16Float)

fragment float4 plataBasePassFragment(
    VertexOut in [[stage_in]],
    texture2d<float> photoTex      [[texture(0)]],
    texture2d<float> spectralAtlas [[texture(1)]],
    constant MonochromeUniforms& u [[buffer(0)]],
    constant DodgeBurnUniforms& db [[buffer(1)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);
    float2 uv = computeCoverUv(in.uv, u.sizes.xy, u.sizes.zw, u.halationAndZoom.w, u.grainSeedAndPan.zw);
    if (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f) {
        return float4(-1.0f, 0.0f, 0.0f, 1.0f); // Negative sentinel flags out-of-frame border
    }

    float3 raw = photoTex.sample(linSampler, uv).rgb;
    float3 rgbLin = displayP3ToLinearSRGBSafe(raw, u.filterTransAndP3.w > 0.5f);

    float L_lin = mixSpectral81WL(
        rgbLin,
        spectralAtlas,
        u.spectralTileAndTau,
        u.filmWeightsAndGain.xyz,
        u.filterTransAndP3.xyz,
        u.filmWeightsAndGain.w
    );

    bool isInfrared = u.spectralTileAndTau.x < -1.5f;
    bool halationActive = u.toneHighAndReserved.w > 0.5f;
    float isoNoiseFactor = clamp(u.liveNoiseAndPadding.x, 0.0f, 1.0f);
    float3 nearbyLin[4];
    float3 chromaAvgLin = rgbLin;
    if (isInfrared || halationActive) {
        // 4:2:0 预览的色度分辨率低于亮度；边缘色度错位和单像素彩噪会跳动。
        // 在源纹理像素中心范围内取十字邻域，仅给伍德效应做色度分类，主干曝光仍取中心像素。
        float2 srcTexSize = max(float2(photoTex.get_width(), photoTex.get_height()), float2(1.0f));
        float2 texel = 1.0f / srcTexSize;
        float2 edge = 0.5f * texel;
        constexpr float2 dirs[4] = {float2(0.0f, -1.0f), float2(0.0f, 1.0f),
                                    float2(1.0f, 0.0f), float2(-1.0f, 0.0f)};
        for (int i = 0; i < 4; ++i) {
            float2 neighborUV = clamp(uv + dirs[i] * texel, edge, 1.0f - edge);
            nearbyLin[i] = displayP3ToLinearSRGBSafe(photoTex.sample(linSampler, neighborUV).rgb,
                                                          u.filterTransAndP3.w > 0.5f);
        }
        if (isInfrared) {
            chromaAvgLin = 0.5f * rgbLin + 0.125f * (nearbyLin[0] + nearbyLin[1] + nearbyLin[2] + nearbyLin[3]);
            L_lin = infraredExposure(L_lin, rgbLin, chromaAvgLin, isoNoiseFactor,
                                                    u.filmWeightsAndGain.xyz, u.filterTransAndP3.xyz);
        }
    }

    // True pre-curve radiometric EV relative to Zone V (18% middle gray) for Ansel Adams Zone 0-X & Edge-Lock
    float rawZoneEV = log2(max(L_lin, 1e-5f) / 0.18f);

    // Stage 2b: Physical Linear Pre-Curve Local Dodge & Burn (L' = L * 2^deltaEV; zero sRGB gray mud!)
    float dbDeltaEV = evalDodgeBurnDeltaEV(uv, rawZoneEV, db);
    float localExposureGain = abs(dbDeltaEV) > 1e-4f ? exp2(dbDeltaEV) : 1.0f;
    L_lin *= localExposureGain;

    float chemMode = u.darkroomCraft.x;
    float2 hdAndSlope;

    if (chemMode > 2.5f) {
        // Mode 3: 3-Emulsion Variable-Contrast Split-Grade Analytical Paper Model (ISO R172 -> R50)
        // Highlights vernier governs 00# Soft Green Exposure; Shadows/Grade govern 5# Hard Blue Exposure.
        float gradeOff = u.hdCurveAndOffsets.z;
        float hiOff    = u.hdCurveAndOffsets.w;
        float shOff    = u.acutanceAndBypass.x;
        float t00 = exp2(clamp(hiOff * 0.28f - gradeOff * 0.22f, -2.5f, 2.5f));
        float t5  = exp2(clamp(-shOff * 0.26f + gradeOff * 0.36f, -2.5f, 2.5f));

        float ySplit = evalSplitGradePaper(L_lin, t00, t5);
        float yUp    = evalSplitGradePaper(L_lin * 1.0717735f, t00, t5); // +0.1 EV
        float yDn    = evalSplitGradePaper(L_lin * 0.9330330f, t00, t5); // -0.1 EV
        hdAndSlope = float2(ySplit, abs(yUp - yDn) * 5.0f);
    } else if (chemMode > 1.5f) {
        // Mode 2: Two-Tray Paper Developer (Soft First Tray Highlights + High-Density Hydroquinone Deep Blacks)
        float2 softPair = evalHDCurveAndSlopeWithBias(L_lin, u, -1.35f);
        float rLinSoft = max(srgbEOTF1(softPair.x), 0.00851138f);
        float dSoft = clamp(-log10(rLinSoft), 0.0f, 2.07f);
        float thresholdMask = pow(smoothstep(0.65f, 1.55f, dSoft), 1.4f);
        float d2Bath = dSoft + 0.72f * max(2.07f - dSoft, 0.0f) * thresholdMask;
        const float dMaxFloor = 0.00851138f;
        float rLin2 = clamp((pow(10.0f, -d2Bath) - dMaxFloor) / (1.0f - dMaxFloor), 0.0f, 1.0f);
        hdAndSlope = float2(srgbOETF1(rLin2), softPair.y * (1.0f + 0.35f * thresholdMask));
    } else if (chemMode > 0.5f) {
        // Mode 1: Compensating Two-Bath Negative Developer (C1 gelatin exhaustion above +0.5 EV; Z2-Z5 zero shift)
        float x = rawZoneEV + dbDeltaEV;
        const float xKnee = 0.50f;
        const float alpha = 0.65f;
        float xComp = (x <= xKnee) ? x : (xKnee + log(1.0f + alpha * (x - xKnee)) / alpha);
        float L_2bath = 0.18f * exp2(xComp);
        hdAndSlope = evalHDCurveAndSlopeWithBias(L_2bath, u, 0.0f);
    } else {
        // Mode 0: Classic Standard Silver-Gelatin H&D Curve
        hdAndSlope = evalHDCurveAndSlopeWithBias(L_lin, u, 0.0f);
    }

    // 线性域萤火夹紧仅约束光晕提取：孤立热噪不能越过邻域上限后被
    // sRGB 的 12.92× 暗段斜率放大；成片中心曝光和真实多像素高光不被邻域模糊。
    float halEnergy = 0.0f;
    if (halationActive) {
        float neighborMax = 0.0f;
        for (int i = 0; i < 4; ++i) {
            float3 sampleLin = nearbyLin[i];
            float exposureLin = mixSpectral81WL(sampleLin, spectralAtlas, u.spectralTileAndTau,
                                                u.filmWeightsAndGain.xyz, u.filterTransAndP3.xyz, u.filmWeightsAndGain.w);
            if (isInfrared) {
                exposureLin = infraredExposure(exposureLin, sampleLin, chromaAvgLin, isoNoiseFactor,
                                                    u.filmWeightsAndGain.xyz, u.filterTransAndP3.xyz);
            }
            neighborMax = max(neighborMax, exposureLin * localExposureGain);
        }
        float clampedExposure = min(L_lin, neighborMax * 1.25f + 0.01f);
        float halThresh = u.halationAndZoom.x;
        halEnergy = smoothstep(halThresh, halThresh + 0.35f, clampedExposure);
    }

    // .r = y_hd, .g = halation energy, .b = local H&D transfer slope dY/dEV, .a = true pre-curve Zone EV
    return float4(hdAndSlope.x, halEnergy, hdAndSlope.y, rawZoneEV);
}

// MARK: - Pass 2: Separable 9-Tap Gaussian Blur (Dual-Radius Exponential Halation Pyramid)

fragment float4 plataBlurPassFragment(
    VertexOut in [[stage_in]],
    texture2d<float> srcTex [[texture(0)]],
    constant BlurUniforms& b [[buffer(0)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);
    constexpr float weights[5] = { 0.22702703f, 0.19459459f, 0.12162162f, 0.05405405f, 0.01621622f };

    float4 c0 = srcTex.sample(linSampler, in.uv);
    float acc = ((b.useGreenChannel > 0.5f) ? c0.g : c0.r) * weights[0];

    for (int i = 1; i < 5; i++) {
        float2 off = b.texelStep * float(i);
        float4 sp = srcTex.sample(linSampler, clamp(in.uv + off, 0.0f, 1.0f));
        float4 sm = srcTex.sample(linSampler, clamp(in.uv - off, 0.0f, 1.0f));
        float vp = (b.useGreenChannel > 0.5f) ? sp.g : sp.r;
        float vm = (b.useGreenChannel > 0.5f) ? sm.g : sm.r;
        acc += (vp + vm) * weights[i];
    }

    return float4(acc, 0.0f, 0.0f, 1.0f);
}

// MARK: - Pass 3: Stage 3b MTF DoG Acutance -> Stage 4 Linear Halation -> Stage 5 Exposure-Coupled Organic Grain -> Stage 6 3-Zone Toning

fragment float4 plataCompositePassFragment(
    VertexOut in [[stage_in]],
    texture2d<float> baseTex      [[texture(0)]],
    texture2d<float> halNarrowTex [[texture(1)]],
    texture2d<float> halWideTex   [[texture(2)]],
    constant MonochromeUniforms& u [[buffer(0)]],
    constant DodgeBurnUniforms& db [[buffer(1)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);

    float4 baseSample = baseTex.sample(linSampler, in.uv);
    float y = baseSample.r;
    if (y < -0.5f) {
        return float4(0.035f, 0.035f, 0.043f, 1.0f);
    }
    float localSlope = baseSample.b; // Exact dY/dEV from Pass 1 H&D + paper grade

    float2 imageSize = max(u.sizes.xy, float2(1.0f));
    float2 viewSize  = max(u.sizes.zw, float2(1.0f));
    float  shortEdge = min(viewSize.x, viewSize.y);

    // Stage 3a & 3b: Pre-Grain Bidirectional Overshoot Clamping (anti-smartphone sharpening halo removal)
    // + 1-2px Edge-Preserving MTF Roll-Off + Adjacency DoG + Callier Q-Factor Mid-Density Bite.
    // Must strictly precede grain synthesis so synthetic grain is never digitally sharpened.
    float dog = 0.0f;
    float acutance = u.acutanceAndBypass.y;
    float filmSoftness = clamp(u.emulsionCraft.x, 0.0f, 0.45f);
    float callierQ = clamp(u.emulsionCraft.y, 0.0f, 0.38f);
    float shallowBokeh = clamp(u.opticalAperture.x, 0.0f, 1.0f);
    float deepClarity = clamp(u.opticalAperture.w, 0.0f, 0.35f);

    // Stage 2.5: Rangefinder Optical Shallow-DOF Disc Bokeh (f/1.4 mode, strictly pre-grain so bokeh wears real silver grain!)
    float cocWeight = 0.0f;
    if (shallowBokeh > 0.01f) {
        float viewAspect = viewSize.x / max(viewSize.y, 1.0f);
        float2 fDelta = (in.uv - u.opticalAperture.yz) * float2(viewAspect, 1.0f);
        float fDist = length(fDelta);
        cocWeight = smoothstep(0.19f, 0.66f, fDist) * shallowBokeh;
        if (cocWeight > 0.01f) {
            float maxBlurPx = clamp(shortEdge * 0.0145f, 4.0f, 28.0f) * cocWeight;
            float2 bStep = maxBlurPx / viewSize;
            constexpr float2 vogel[12] = {
                float2( 0.288f,  0.000f), float2(-0.369f,  0.337f),
                float2( 0.056f, -0.608f), float2( 0.491f,  0.517f),
                float2(-0.774f, -0.145f), float2( 0.654f, -0.579f),
                float2(-0.184f,  0.903f), float2(-0.465f, -0.822f),
                float2( 0.946f,  0.296f), float2(-0.885f,  0.432f),
                float2( 0.366f, -0.922f), float2( 0.294f,  0.955f)
            };
            float sumLin = srgbEOTF1(y) * 1.15f;
            float sumW = 1.15f;
            for (int k = 0; k < 12; k++) {
                float2 sUv = clamp(in.uv + vogel[k] * bStep, 0.0f, 1.0f);
                float sr = baseTex.sample(linSampler, sUv).r;
                if (sr >= 0.0f) {
                    float sLin = srgbEOTF1(sr);
                    // Optical specular highlight bokeh weighting (bright points bloom into creamy round discs)
                    float w = 1.0f + sLin * 0.65f;
                    sumLin += sLin * w;
                    sumW += w;
                }
            }
            y = srgbOETF1(clamp(sumLin / max(sumW, 1e-4f), 0.0f, 1.0f));
        }
    }

    bool fastLive = (u.darkroomCraft.z > 1.5f);

    if (abs(acutance) > 0.005f || filmSoftness > 0.005f || callierQ > 0.005f || deepClarity > 0.005f) {
        float radiusPx = max(u.acutanceAndBypass.z * (shortEdge / 3000.0f), 0.75f);
        float2 texel = radiusPx / viewSize;

        if (fastLive) {
            // Fast 4-tap diagonal cross DoG for high-FPS live viewfinder (-75% texture bandwidth; export runs full 16-tap!)
            constexpr float2 diagDirs[4] = {
                float2( 0.707f,  0.707f), float2(-0.707f,  0.707f),
                float2( 0.707f, -0.707f), float2(-0.707f, -0.707f)
            };
            float blurSum = y * 0.28f;
            float wTotal  = 0.28f;
            for (int i = 0; i < 4; i++) {
                float s = baseTex.sample(linSampler, clamp(in.uv + diagDirs[i] * texel, 0.0f, 1.0f)).r;
                if (s >= 0.0f) { blurSum += s * 0.18f; wTotal += 0.18f; }
            }
            float yBlur = blurSum / max(wTotal, 1e-4f);
            // 暗部信噪比不足时禁止锐化放大噪声；软限幅保留正常细节并约束边缘白线。
            float rawDetail = y - yBlur;
            dog = 0.115f * tanh(rawDetail / 0.115f);
            float midMask = 0.45f + 0.55f * (4.0f * y * (1.0f - y));
            float callierBell = exp(-pow((y - 0.42f) / 0.26f, 2.0f));
            float totalMicroContrast = (acutance * midMask + callierQ * 0.55f * callierBell + deepClarity * midMask) * (1.0f - cocWeight * 0.85f);
            if (u.darkroomCraft.x > 0.5f && u.darkroomCraft.x < 1.5f) {
                totalMicroContrast += 0.10f * midMask;
            }
            y = clamp(y + dog * totalMicroContrast * smoothstep(0.03f, 0.16f, y), 0.0f, 1.0f);
        } else {
            // Tight 1-2 px kernel scaled to physical silver grain diameter for bidirectional halo clamping
            float mtfRadiusPx = max(u.grainParams.y * (shortEdge / 2600.0f), 0.85f);
            float2 mtfTexel = mtfRadiusPx / viewSize;

            constexpr float2 innerDirs[4] = {
                float2( 0.52f,  0.00f), float2(-0.52f,  0.00f),
                float2( 0.00f,  0.52f), float2( 0.00f, -0.52f)
            };
            constexpr float2 outerDirs[8] = {
                float2( 1.000f,  0.000f), float2(-1.000f,  0.000f),
                float2( 0.000f,  1.000f), float2( 0.000f, -1.000f),
                float2( 0.707f,  0.707f), float2(-0.707f,  0.707f),
                float2( 0.707f, -0.707f), float2(-0.707f, -0.707f)
            };

            float blurSum = y * 0.22f;
            float wTotal  = 0.22f;
            float yLin0   = srgbEOTF1(y);
            float mtfLinSum = yLin0 * 0.32f;
            float mtfWTotal = 0.32f;
            float nMinLin = 1.0f;
            float nMaxLin = 0.0f;
            float nCount  = 0.0f;

            for (int i = 0; i < 4; i++) {
                float s = baseTex.sample(linSampler, clamp(in.uv + innerDirs[i] * texel, 0.0f, 1.0f)).r;
                if (s >= 0.0f) { blurSum += s * 0.11f; wTotal += 0.11f; }
                float sm = baseTex.sample(linSampler, clamp(in.uv + outerDirs[i] * mtfTexel, 0.0f, 1.0f)).r;
                if (sm >= 0.0f) {
                    float smLin = srgbEOTF1(sm);
                    nMinLin = min(nMinLin, smLin);
                    nMaxLin = max(nMaxLin, smLin);
                    nCount += 1.0f;
                    // Bilateral edge-preserving weight: attenuates 1-2px ringing while sparing real high-contrast texture
                    float bw = exp(-abs(smLin - yLin0) * 6.5f) * 0.17f;
                    mtfLinSum += smLin * bw;
                    mtfWTotal += bw;
                }
            }
            for (int i = 0; i < 8; i++) {
                float s = baseTex.sample(linSampler, clamp(in.uv + outerDirs[i] * texel, 0.0f, 1.0f)).r;
                if (s >= 0.0f) { blurSum += s * 0.0425f; wTotal += 0.0425f; }
            }

            // Stage 3a: Bidirectional Overshoot Halo Clamping + Edge-Preserving MTF Roll-Off in linear light
            if (filmSoftness > 0.005f && nCount >= 2.0f) {
                // Softly clamp white/dark digital sharpening overshoot back inside local neighbor envelope [nMinLin, nMaxLin]
                float clampedLin = clamp(yLin0, nMinLin, nMaxLin);
                float haloStrength = clamp(filmSoftness * 1.45f, 0.0f, 0.65f);
                float deHaloLin = mix(yLin0, clampedLin, haloStrength);
                // Edge-preserving 1-2px high-frequency ringing attenuation (preserves 3-6px stone/skin micro-detail)
                float mtfLin = mtfLinSum / max(mtfWTotal, 1e-4f);
                y = srgbOETF1(mix(deHaloLin, mtfLin, filmSoftness * 0.85f));
            }

            // Stage 3b: Adjacency DoG + Callier Q-Factor mid-density scattering micro-contrast
            float yBlur = blurSum / max(wTotal, 1e-4f);
            // 暗部信噪比不足时禁止锐化放大噪声；软限幅保留正常细节并约束边缘白线。
            float rawDetail = y - yBlur;
            dog = 0.115f * tanh(rawDetail / 0.115f);
            float midMask = 0.45f + 0.55f * (4.0f * y * (1.0f - y));
            // Callier Q bell peaks at medium silver density (D ~ 1.2-1.5 -> print y ~ 0.42), tapering to 0 at Dmin/Dmax
            float callierBell = exp(-pow((y - 0.42f) / 0.26f, 2.0f));
            float totalMicroContrast = (acutance * midMask + callierQ * 0.55f * callierBell + deepClarity * midMask) * (1.0f - cocWeight * 0.85f);
            // Compensating Two-Bath surface development adds subtle Eberhard adjacency crispness
            if (u.darkroomCraft.x > 0.5f && u.darkroomCraft.x < 1.5f) {
                totalMicroContrast += 0.10f * midMask;
            }
            y = clamp(y + dog * totalMicroContrast * smoothstep(0.03f, 0.16f, y), 0.0f, 1.0f);
        }
    }

    // Stage 4: Linear-Space Multi-Tier Gaussian Halation & Remjet-Free 800T / Black-Mist Optical Bloom
    float halAmount = u.halationAndZoom.y;
    if (halAmount > 0.001f && u.toneHighAndReserved.w > 0.5f) {
        float hNarrow = halNarrowTex.sample(linSampler, in.uv).r;
        float hWide   = halWideTex.sample(linSampler, in.uv).r;
        // Classic film halation (<= 0.45) stays 100% bit-identical (0.65 narrow / 0.35 wide).
        // Strong 800T / Black-Mist bloom (> 0.45) applies an exponential-tail optical PSF so small lamps & neon
        // radiate outward into lush glowing coronas while unlit shadows stay crisp black.
        float bloomMode = smoothstep(0.45f, 0.95f, halAmount);
        float classicHal = 0.65f * hNarrow + 0.35f * hWide;
        float coreHalo   = pow(max(hNarrow, 0.0f), 0.70f);
        float wideHalo   = pow(max(hWide,   0.0f), 0.56f);
        float cineHal    = 0.42f * coreHalo + 0.58f * wideHalo;
        float blurredHal = mix(classicHal, cineHal, bloomMode);

        float yLin = srgbEOTF1(y);
        float glow = blurredHal * halAmount;
        float rolloff = mix(0.65f, 0.36f, bloomMode);
        float outLin = yLin + glow * (1.0f - rolloff * yLin);
        if (bloomMode > 0.01f && outLin > 0.88f) {
            outLin = 0.88f + 0.12f * tanh((outLin - 0.88f) / 0.18f);
        }
        y = srgbOETF1(clamp(outLin, 0.0f, 1.0f));
    }

    // Stage 4b: Physical 4-Point Cross-Screen Diffraction Star Filter (ST, spectralTileAndTau.y > 4.5)
    if (u.spectralTileAndTau.y > 4.5f && u.toneHighAndReserved.w > 0.5f) {
        float aspect = viewSize.x / max(viewSize.y, 1.0f);
        // Two orthogonal 90-deg diffraction axes rotated 32 deg off-horizontal (authentic cross-screen glass angle)
        float2 ax1 = float2( 0.84805f / aspect, 0.52992f);
        float2 ax2 = float2(-0.52992f / aspect, 0.84805f);
        float rayLen = 0.140f;
        float starSum = 0.0f;
        constexpr int STAR_TAPS = 16;
        for (int i = 1; i <= STAR_TAPS; i++) {
            float t = float(i) / float(STAR_TAPS);
            float d = t * rayLen;
            float w = exp(-t * 2.85f) * (1.0f - t * 0.20f);
            float s1 = halNarrowTex.sample(linSampler, clamp(in.uv + ax1 * d, 0.0f, 1.0f)).r;
            float s2 = halNarrowTex.sample(linSampler, clamp(in.uv - ax1 * d, 0.0f, 1.0f)).r;
            float s3 = halNarrowTex.sample(linSampler, clamp(in.uv + ax2 * d, 0.0f, 1.0f)).r;
            float s4 = halNarrowTex.sample(linSampler, clamp(in.uv - ax2 * d, 0.0f, 1.0f)).r;
            starSum += (pow(max(s1, 0.0f), 1.45f) + pow(max(s2, 0.0f), 1.45f) +
                        pow(max(s3, 0.0f), 1.45f) + pow(max(s4, 0.0f), 1.45f)) * w;
        }
        float starLin = (starSum / 3.4f) * 1.35f;
        float yLinS = srgbEOTF1(y);
        float outS = yLinS + starLin * (1.0f - 0.32f * yLinS);
        if (outS > 0.90f) {
            outS = 0.90f + 0.10f * tanh((outS - 0.90f) / 0.16f);
        }
        y = srgbOETF1(clamp(outS, 0.0f, 1.0f));
    }

    // Stage 5: True Negative-Locked, Slope- & Exposure-Coupled Organic Silver-Halide Grain
    float baseStrength = u.grainParams.x;
    float grainOffset  = u.grainSeedAndPan.x;
    float grainScale   = (grainOffset >= 0.0f)
        ? (1.0f + grainOffset * 0.25f)
        : max(0.15f, 1.0f + grainOffset * 0.17f);
    float effGrainStrength = baseStrength * grainScale;

    if (effGrainStrength > 0.0005f) {
        float yc = clamp(y, 1e-4f, 1.0f - 1e-4f);

        // Couple Siedentopf Beta-Bell density curve with the ACTUAL local H&D + paper Grade slope dY/dEV!
        float bell = 5.238f * pow(yc, 1.356f) * pow(1.0f - yc, 1.060f);
        float slopeFactor = clamp(localSlope / 0.21f, 0.0f, 1.55f);
        float shTerm = u.grainParams.w * pow(1.0f - yc, 2.5f);
        float photoTransfer = 0.55f * bell + 0.45f * slopeFactor;
        float weight = clamp(shTerm + (1.0f - shTerm) * photoTransfer, 0.0f, 1.38f);

        // Optional grain luminance envelope mode in darkroomCraft.w (0 = midtonePeak default, 1 = shadowWeighted ACROS/Bare, 2 = fullRange GR/3200)
        float grainLumaMode = u.darkroomCraft.w;
        if (grainLumaMode > 0.5f && grainLumaMode < 1.5f) {
            float hiQuiet = 1.0f - 0.86f * smoothstep(0.54f, 0.92f, yc);
            float shLift  = 1.0f + 0.34f * smoothstep(0.56f, 0.12f, yc);
            weight = clamp(weight * hiQuiet * shLift, 0.04f, 1.45f);
        } else if (grainLumaMode >= 1.5f) {
            weight = clamp(mix(weight, 0.94f, 0.58f), 0.28f, 1.45f);
        }

        // Anchor silver crystals to the NEGATIVE'S physical 35mm coordinates (tracks zoom & pan 1:1!)
        float2 photoUv = computeCoverUv(in.uv, imageSize, viewSize, u.halationAndZoom.w, u.grainSeedAndPan.zw);
        float imgAspect = max(imageSize.x / max(imageSize.y, 1.0f), 0.001f);
        float2 filmSpan = (imgAspect >= 1.0f)
            ? float2(1800.0f * imgAspect, 1800.0f)
            : float2(1800.0f, 1800.0f / imgAspect);
        float2 filmCoord = photoUv * filmSpan;

        float clumpMix = clamp(u.grainParams.z + max(grainOffset, 0.0f) * 0.03f, 0.0f, 0.82f);
        float grainNoise = evalOrganicSilverGrain(
            filmCoord,
            u.grainParams.y,
            clumpMix,
            u.grainSeedAndPan.y,
            yc,
            u.emulsionCraft.z,
            fastLive
        );

        // Callier scattering enhances apparent grain crispness subtly in mid-density silver layers
        float callierGrainBite = 1.0f + clamp(u.emulsionCraft.y, 0.0f, 0.38f) * 0.35f * exp(-pow((yc - 0.42f) / 0.28f, 2.0f));
        // Subtle Eberhard adjacency silver accumulation along micro-contrast edges
        float edgeCoupling = 1.0f + 0.16f * clamp(abs(dog) * 4.5f, 0.0f, 1.0f);
        y = clamp(y + grainNoise * effGrainStrength * weight * edgeCoupling * callierGrainBite, 0.0f, 1.0f);
    }

    // Stage 6: 3-Zone Darkroom Paper Toning (Linear Reflectance Space) + Selenium Dmax Boost
    float yAdj = y;
    float seleniumDmax = u.toneShadowAndDmax.w;
    if (seleniumDmax > 0.0f) {
        float shadowMask = pow(1.0f - clamp(y / 0.45f, 0.0f, 1.0f), 2.0f);
        yAdj = max(y * (1.0f - seleniumDmax * shadowMask), 0.0f);
    }

    float yLin = srgbEOTF1(yAdj);
    float tLow  = smoothstep(0.18f, 0.47f, yAdj);
    float tHigh = smoothstep(0.47f, 0.95f, yAdj);
    float3 mult = mix(u.toneShadowAndDmax.xyz, u.toneMidAndVignette.xyz, tLow);
    mult = mix(mult, u.toneHighAndReserved.xyz, tHigh);

    // Enforce exact R == G == B purity on neutral silver mode (YCbCr Cb=Cr=0 -> 100% bitrate to luminance grain, zero shadow tint blotches)
    float chromaSpread = max(abs(mult.r - mult.g), abs(mult.b - mult.g));
    float tintBlend = smoothstep(0.025f, 0.036f, chromaSpread);
    float3 effMult = mix(float3(1.0f), mult, tintBlend);
    float3 outLin = clamp(float3(yLin) * effMult, 0.0f, 1.0f);

    // Optical lens vignette in linear light space (preserves exact legacy behavior when <= 0.35; supports dramatic GR/Polaroid falloff when > 0.35)
    float2 vUv = in.uv - 0.5f;
    float r2 = dot(vUv, vUv);
    float vStr = max(u.toneMidAndVignette.w, 0.0f);
    float vig = (vStr <= 0.35f)
        ? clamp(1.0f - r2 * vStr, 0.78f, 1.0f)
        : clamp(pow(max(1.0f - r2 * min(vStr, 1.45f), 0.12f), 1.08f), 0.24f, 1.0f);
    outLin *= vig;

    float3 outSRGB = srgbOETF3(outLin);

    // TPDF (Triangular Probability Density Function) anti-banding dithering eliminates 8-bit dark-shadow contours
    if (u.darkroomCraft.z > 0.5f) {
        float2 pxCoord = in.uv * viewSize;
        float r1 = fract(sin(dot(pxCoord, float2(12.9898f, 78.233f)) + u.grainSeedAndPan.y) * 43758.5453f);
        float r2 = fract(sin(dot(pxCoord + float2(17.3f, 29.1f), float2(39.346f, 11.135f)) + u.grainSeedAndPan.y) * 23421.631f);
        float tpdf = (r1 + r2 - 1.0f) * (0.5f / 255.0f);
        outSRGB = clamp(outSRGB + float3(tpdf), 0.0f, 1.0f);
    }

    // Optional live Ansel Adams Zone System 0-X 6-Tier Semantic False-Color Overlay (on-demand metering view)
    if (u.darkroomCraft.y > 0.5f) {
        float ev = baseSample.a; // Exact pre-curve radiometric stops relative to 18% Zone V
        float3 zoneColor;
        if (ev <= -4.5f) {
            zoneColor = float3(0.03f, 0.03f, 0.04f);       // Zone 0: Pure Black
        } else if (ev <= -1.5f) {
            zoneColor = float3(0.14f, 0.25f, 0.58f);       // Zone I-III: Cool Indigo (Shadow Texture Anchor)
        } else if (ev <= 0.5f) {
            zoneColor = float3(0.47f, 0.48f, 0.49f);       // Zone IV-V: Neutral Middle Gray
        } else if (ev <= 2.2f) {
            zoneColor = float3(0.84f, 0.64f, 0.26f);       // Zone VI-VII: Warm Amber (Skin & Highlight Texture)
        } else if (ev <= 3.1f) {
            zoneColor = float3(0.84f, 0.16f, 0.19f);       // Zone VIII-IX: Crimson Alert (Highlight Ceiling)
        } else {
            zoneColor = float3(0.97f, 0.97f, 0.97f);       // Zone X: Sensor Saturation Pure White
        }
        outSRGB = mix(outSRGB, zoneColor, 0.72f);
    } else if (u.emulsionCraft.w > 0.5f && y >= 0.962f) {
        // Optional live viewfinder Zone IX-X Highlight Clipping Zebra (ETTR street metering aid)
        float2 px = in.uv * viewSize;
        float stripe = fract((px.x + px.y) * 0.075f);
        if (stripe < 0.42f) {
            outSRGB = mix(outSRGB, float3(0.86f, 0.16f, 0.18f), 0.72f);
        }
    }

    // Optional transient Darkroom Safelight Dodge & Burn coverage mask while finger is painting
    if (db.header.y > 0.5f && db.header.x > 0.5f) {
        float2 photoUv = computeCoverUv(in.uv, imageSize, viewSize, u.halationAndZoom.w, u.grainSeedAndPan.zw);
        float maskEV = evalDodgeBurnDeltaEV(photoUv, baseSample.a, db);
        float mag = clamp(abs(maskEV) / 1.5f, 0.0f, 1.0f);
        if (mag > 0.02f) {
            float3 veilColor = (maskEV < 0.0f)
                ? float3(0.84f, 0.14f, 0.16f)  // Safelight Crimson (Burn / Add Exposure)
                : float3(0.22f, 0.58f, 0.90f); // Cool Enlarger Cyan-Blue (Dodge / Hold Back Light)
            outSRGB = mix(outSRGB, veilColor, mag * 0.42f);
        }
    }

    return float4(outSRGB, 1.0f);
}
