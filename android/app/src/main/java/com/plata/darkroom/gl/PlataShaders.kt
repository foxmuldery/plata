package com.plata.darkroom.gl

/**
 * 3-Pass OpenGL ES 3.0 Photochemical Silver-Halide Shader Suite matching PLATA iOS v1.0.5:
 * - Pass 1 (Base): sRGB EOTF + non-negative clamp -> Spectral x Optical Filter (12x soft ceiling)
 *                  -> Asymmetric Log-Richards H&D curve + exact local slope dY/dEV + linear halation extract
 * - Pass 2 (Blur): 9-tap separable Gaussian dual-radius halation pyramid (1/4 narrow + 1/8 wide)
 * - Pass 3 (Composite): Pre-grain 12-tap MTF DoG adjacency -> linear halation -> zero-grid 2D Simplex
 *                       domain-warped organic grain anchored to negative physical coordinates -> CIE 3-zone toning
 */
object PlataShaders {

    const val VERTEX_SHADER = """#version 300 es
layout(location = 0) in vec2 aPosition;
layout(location = 1) in vec2 aTexCoord;

uniform mat4 uTexMatrix;
out vec2 vTexCoord;
out vec2 vScreenUv;

void main() {
    gl_Position = vec4(aPosition, 0.0, 1.0);
    vScreenUv = aPosition * 0.5 + 0.5;
    vec4 transformed = uTexMatrix * vec4(aTexCoord, 0.0, 1.0);
    vTexCoord = transformed.xy;
}
"""

    const val FULLSCREEN_VERTEX_SHADER = """#version 300 es
layout(location = 0) in vec2 aPosition;
layout(location = 1) in vec2 aTexCoord;

out vec2 vUv;

void main() {
    gl_Position = vec4(aPosition, 0.0, 1.0);
    vUv = aPosition * 0.5 + 0.5;
}
"""

    fun buildBypassFragmentShader(isExternalOes: Boolean): String {
        val header = if (isExternalOes) {
            """#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision highp float;
uniform samplerExternalOES uTexture;
"""
        } else {
            """#version 300 es
precision highp float;
uniform sampler2D uTexture;
"""
        }
        return header + """
in vec2 vTexCoord;
out vec4 fragColor;

void main() {
    if (vTexCoord.x < 0.0 || vTexCoord.x > 1.0 || vTexCoord.y < 0.0 || vTexCoord.y > 1.0) {
        fragColor = vec4(0.035, 0.035, 0.043, 1.0);
        return;
    }
    fragColor = vec4(texture(uTexture, vTexCoord).rgb, 1.0);
}
"""
    }

    fun buildBasePassFragmentShader(isExternalOes: Boolean): String {
        val header = if (isExternalOes) {
            """#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision highp float;
uniform samplerExternalOES uTexture;
"""
        } else {
            """#version 300 es
precision highp float;
uniform sampler2D uTexture;
"""
        }
        return header + """
in vec2 vTexCoord;
out vec4 fragColor;

uniform sampler2D uSpectralAtlas;
uniform vec4 uFilmWeightsAndGain;  // xyz: emulsion weights, w: maxAutoGain
uniform vec4 uFilterTrans;         // xyz: filter linear transmission
uniform vec4 uSpectralTileAndTau;  // x: stockIdx (0..5 or -1), y: filterIdx (0..4), z: tau81, w: use81WL
uniform vec4 uHdCore;              // x: blackFloor, y: whiteCeil, z: pivotEV, w: baseContrast
uniform vec4 uHdCurveAndOffsets;   // x: nu, y: eps, z: gradeOffset, w: highlightsOffset
uniform vec4 uShadowsAndHalThresh; // x: shadowsOffset, y: halationThresh

vec3 srgbEOTF3(vec3 v) {
    vec3 a = abs(v);
    vec3 lo = a / 12.92;
    vec3 hi = pow((a + 0.055) / 1.055, vec3(2.4));
    vec3 lin = mix(hi, lo, lessThanEqual(a, vec3(0.04045)));
    return sign(v) * lin;
}

float evalHDCurveRaw(float L_lin, float blackFloor, float whiteCeil, float pivotEV, float contrast, float nu, float eps) {
    const float m = 0.4614;
    float mPowNu = pow(m, nu);
    float q = (1.0 / mPowNu) - 1.0;
    float B = contrast * (nu / (m * (1.0 - mPowNu))) * 0.215;

    float x0 = log2(eps / (0.18 + eps)) - pivotEV;
    float r0 = pow(1.0 + q * exp(-B * x0), -1.0 / nu);

    float x  = log2((max(L_lin, 0.0) + eps) / (0.18 + eps)) - pivotEV;
    float r  = pow(1.0 + q * exp(-B * x), -1.0 / nu);

    float yNorm = clamp((r - r0) / max(1.0 - r0, 1e-5), 0.0, 1.0);
    return blackFloor + (whiteCeil - blackFloor) * yNorm;
}

void main() {
    if (vTexCoord.x < 0.0 || vTexCoord.x > 1.0 || vTexCoord.y < 0.0 || vTexCoord.y > 1.0) {
        fragColor = vec4(0.0, 0.0, 0.0, 0.0); // alpha 0 flags out-of-frame border safely in both F16 and RGBA8
        return;
    }

    vec3 raw = texture(uTexture, vTexCoord).rgb;
    vec3 rgbLin = max(srgbEOTF3(raw), vec3(0.0));

    // Stage 2: 81-Wavelength (380-780 nm) Continuous Spectral Atlas with 3-channel fallback
    float L_lin;
    if (uSpectralTileAndTau.w > 0.5 && uSpectralTileAndTau.x > -0.5) {
        float S = rgbLin.r + rgbLin.g + rgbLin.b;
        if (S <= 1e-6) {
            L_lin = 0.0;
        } else {
            vec2 rg = clamp(rgbLin.rg / S, vec2(0.0), vec2(1.0));
            vec2 tileUv = (0.5 + rg * 63.0) / 64.0;
            vec2 atlasUv = vec2(
                (uSpectralTileAndTau.x + tileUv.x) / 6.0,
                (uSpectralTileAndTau.y + tileUv.y) / 5.0
            );
            float q = texture(uSpectralAtlas, atlasUv).r;
            float tau81 = max(uSpectralTileAndTau.z, 1e-5);
            float autoGainFactor = min(1.0, uFilmWeightsAndGain.w * tau81);
            L_lin = max(S * q * autoGainFactor, 0.0);
        }
    } else {
        vec3 wRaw = uFilmWeightsAndGain.xyz * uFilterTrans.xyz;
        float tau = wRaw.r + wRaw.g + wRaw.b;
        float gain = min(1.0 / max(tau, 1e-4), uFilmWeightsAndGain.w);
        L_lin = max(dot(rgbLin, wRaw) * gain, 0.0);
    }

    // Stage 3: Generalized Asymmetric Log-Richards H&D Curve + local derivative dY/dEV
    float blackFloor = uHdCore.x;
    float whiteCeil  = uHdCore.y;
    float pivotEV    = uHdCore.z;
    float grade      = uHdCurveAndOffsets.z;
    float contrast   = clamp(uHdCore.w * pow(2.0, grade * 0.145), 0.30, 3.20);
    float nu         = clamp(uHdCurveAndOffsets.x * (1.0 - grade * 0.035), 0.38, 2.20);
    float eps        = uHdCurveAndOffsets.y;

    float y   = evalHDCurveRaw(L_lin, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
    float yHi = evalHDCurveRaw(L_lin * 1.1892071, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
    float yLo = evalHDCurveRaw(L_lin * 0.8408964, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
    float dYdEV = clamp((yHi - yLo) * 2.0, 0.0, 1.0);

    float shadows    = uShadowsAndHalThresh.x;
    float highlights = uHdCurveAndOffsets.w;
    if (abs(shadows) > 1e-4 || abs(highlights) > 1e-4) {
        float shadowMask    = pow(1.0 - y, 2.15);
        float highlightMask = pow(y, 1.95);
        y = clamp(y + (shadows * 0.034) * shadowMask + (highlights * 0.032) * highlightMask, 0.0, 1.0);
    }

    float halThresh = uShadowsAndHalThresh.y;
    float halEnergy = smoothstep(halThresh, halThresh + 0.35, L_lin);

    // .r = y_hd, .g = halation energy, .b = local dY/dEV slope, .a = 1.0 (in-frame)
    fragColor = vec4(y, halEnergy, dYdEV, 1.0);
}
"""
    }

    const val BLUR_PASS_FRAGMENT_SHADER = """#version 300 es
precision highp float;

in vec2 vUv;
out vec4 fragColor;

uniform sampler2D uSrcTex;
uniform vec2 uTexelStep;
uniform float uUseGreenChannel;

void main() {
    float weights[5] = float[5](0.22702703, 0.19459459, 0.12162162, 0.05405405, 0.01621622);
    vec4 c0 = texture(uSrcTex, vUv);
    float acc = ((uUseGreenChannel > 0.5) ? c0.g : c0.r) * weights[0];
    for (int i = 1; i < 5; i++) {
        vec2 off = uTexelStep * float(i);
        vec4 sp = texture(uSrcTex, clamp(vUv + off, vec2(0.0), vec2(1.0)));
        vec4 sm = texture(uSrcTex, clamp(vUv - off, vec2(0.0), vec2(1.0)));
        float vp = (uUseGreenChannel > 0.5) ? sp.g : sp.r;
        float vm = (uUseGreenChannel > 0.5) ? sm.g : sm.r;
        acc += (vp + vm) * weights[i];
    }
    fragColor = vec4(acc, 0.0, 0.0, 1.0);
}
"""

    const val COMPOSITE_PASS_FRAGMENT_SHADER = """#version 300 es
precision highp float;

in vec2 vUv;
out vec4 fragColor;

uniform sampler2D uBaseTex;
uniform sampler2D uHalNarrowTex;
uniform sampler2D uHalWideTex;

uniform vec4 uAcutanceAndHal;      // x: acutanceAmount, y: acutanceRadius@3K, z: halationAmount, w: halationActive
uniform vec4 uGrainParams;         // x: grainStrength, y: grainFineScale@3K, z: grainClumpMix, w: grainShadowFloor
uniform vec4 uGrainSeedAndZoom;    // x: grainOffset, y: grainSeed, z: zoom, w: vignetteStrength
uniform vec4 uPanAndSizes;         // xy: pan, zw: imageSize
uniform vec2 uViewSize;
uniform vec4 uToneShadowAndDmax;   // xyz: shadow mult, w: seleniumDmaxBoost
uniform vec4 uToneMid;             // xyz: mid mult
uniform vec4 uToneHigh;            // xyz: high mult
uniform vec4 uEmulsionCraft;       // x: filmSoftness, y: callierQ, z: grainMorphology (0=tab..1=cubic), w: reserved

float srgbEOTF1(float v) {
    float a = abs(v);
    float lin = (a <= 0.04045) ? (a / 12.92) : pow((a + 0.055) / 1.055, 2.4);
    return (v < 0.0) ? -lin : lin;
}

float srgbOETF1(float lin) {
    float x = max(lin, 0.0);
    return (x <= 0.0031308) ? (12.92 * x) : (1.055 * pow(x, 1.0 / 2.4) - 0.055);
}

vec3 srgbOETF3(vec3 lin) {
    vec3 x = max(lin, vec3(0.0));
    vec3 lo = 12.92 * x;
    vec3 hi = 1.055 * pow(x, vec3(1.0 / 2.4)) - 0.055;
    return mix(hi, lo, lessThanEqual(x, vec3(0.0031308)));
}

vec3 mod289_3(vec3 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec2 mod289_2(vec2 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec3 permute3(vec3 x) { return mod289_3(((x * 34.0) + 1.0) * x); }

float simplexUnit2D(vec2 v) {
    const vec4 C = vec4(
         0.211324865405187,
         0.366025403784439,
        -0.577350269189626,
         0.024390243902439
    );
    vec2 i  = floor(v + dot(v, C.yy));
    vec2 x0 = v - i + dot(i, C.xx);
    vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    vec4 x12 = x0.xyxy + C.xxzz;
    x12.xy -= i1;

    i = mod289_2(i);
    vec3 p = permute3(permute3(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
    vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
    m = m * m;
    m = m * m;

    vec3 x = 2.0 * fract(p * C.www) - 1.0;
    vec3 h = abs(x) - 0.5;
    vec3 ox = floor(x + 0.5);
    vec3 a0 = x - ox;

    m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
    vec3 g;
    g.x  = a0.x * x0.x   + h.x * x0.y;
    g.yz = a0.yz * x12.xz + h.yz * x12.yw;
    return 130.0 * dot(m, g) * 2.13;
}

float evalOrganicSilverGrain(vec2 filmCoord, float fineScale, float clumpMix, float seed, float localTone, float morphology) {
    vec2 offFine   = fract(vec2(seed * 0.75487766, seed * 0.56984029)) * 211.0;
    vec2 offClump  = fract(vec2(seed * 0.41321973 + 0.37, seed * 0.83928675 + 0.19)) * 211.0;
    vec2 offWarp   = fract(vec2(seed * 0.61803399 + 0.53, seed * 0.27182818 + 0.71)) * 211.0;
    vec2 offMottle = fract(vec2(seed * 0.31415926 + 0.11, seed * 0.91827364 + 0.63)) * 211.0;

    vec2 fw = fwidth(filmCoord);
    float filmUnitsPerPx = max(length(fw) * 0.7071, 0.20);

    float fineUnit = max(fineScale, 0.65);
    mat2 rotFine = mat2(0.9438, 0.3305, -0.3305, 0.9438);
    float nFineRaw = simplexUnit2D(rotFine * (filmCoord / fineUnit) + offFine);
    float fineAA = smoothstep(2.4, 0.55, filmUnitsPerPx / fineUnit);
    float nFine = nFineRaw * mix(0.62, 1.0, fineAA);

    float m = clamp(morphology, 0.0, 1.0);
    mat2 rotClump = mat2(0.7944, 0.6074, -0.6074, 0.7944);
    vec2 pClump = (rotClump * filmCoord) / (fineUnit * 2.38);
    float warpAmp = mix(0.16, 0.28, m);
    vec2 warp = vec2(
        simplexUnit2D(pClump * 0.58 + offWarp),
        simplexUnit2D(pClump * 0.58 + offWarp + vec2(37.1, 73.9))
    ) * warpAmp;
    float nClump = simplexUnit2D(pClump + warp + offClump);

    mat2 rotMottle = mat2(-0.3859, 0.9225, -0.9225, -0.3859);
    float nMottle = simplexUnit2D((rotMottle * filmCoord) / (fineUnit * 5.4) + offMottle);

    float exposureClumpShift = mix(0.12, -0.10, localTone);
    float effClump = clamp(clumpMix + exposureClumpShift, 0.06, 0.84);
    float varNorm12 = inversesqrt((1.0 - effClump) * (1.0 - effClump) + effClump * effClump);
    float combined = mix(nFine, nClump, effClump) * varNorm12;

    // Tabular flat crystal (silky) vs Cubic 3D metallic silver (crisp documentary bite)
    float tabularShape = tanh(combined * 0.82) * 1.24;
    float cubicShape = sign(combined) * pow(max(abs(combined), 1e-4), 0.84) * 1.06;
    float shaped = mix(tabularShape, cubicShape, m);
    float mottleWeight = mix(0.09, 0.16, m);
    return shaped * 0.94 + nMottle * mottleWeight;
}

vec2 computeNegativeUv(vec2 uv, vec2 imageSize, vec2 viewSize, float zoom, vec2 pan) {
    float imgAspect  = max(imageSize.x / max(imageSize.y, 1.0), 0.001);
    float viewAspect = max(viewSize.x / max(viewSize.y, 1.0), 0.001);
    vec2 c = uv - 0.5;
    if (viewAspect > imgAspect) {
        c.y *= imgAspect / viewAspect;
    } else {
        c.x *= viewAspect / imgAspect;
    }
    c /= max(zoom, 1.0);
    c -= pan;
    return c + 0.5;
}

void main() {
    vec4 baseSample = texture(uBaseTex, vUv);
    if (baseSample.a < 0.5) {
        fragColor = vec4(0.035, 0.035, 0.043, 1.0);
        return;
    }
    float y = baseSample.r;
    float localSlope = baseSample.b;

    vec2 viewSize  = max(uViewSize, vec2(1.0));
    vec2 imageSize = max(uPanAndSizes.zw, vec2(1.0));
    float shortEdge = min(viewSize.x, viewSize.y);

    // Stage 3a & 3b: Pre-Grain Bidirectional Overshoot Halo Clamping + 1-2px Bilateral MTF Roll-Off
    // + Adjacency DoG + Callier Q-Factor Metallic Silver Mid-Density Bite.
    float dog = 0.0;
    float acutance = uAcutanceAndHal.x;
    float filmSoftness = clamp(uEmulsionCraft.x, 0.0, 0.45);
    float callierQ = clamp(uEmulsionCraft.y, 0.0, 0.38);
    if (abs(acutance) > 0.005 || filmSoftness > 0.005 || callierQ > 0.005) {
        float radiusPx = max(uAcutanceAndHal.y * (shortEdge / 3000.0), 0.75);
        vec2 texel = radiusPx / viewSize;
        float mtfRadiusPx = max(uGrainParams.y * (shortEdge / 2600.0), 0.85);
        vec2 mtfTexel = mtfRadiusPx / viewSize;

        vec2 innerDirs[4] = vec2[4](
            vec2( 0.52,  0.00), vec2(-0.52,  0.00),
            vec2( 0.00,  0.52), vec2( 0.00, -0.52)
        );
        vec2 outerDirs[8] = vec2[8](
            vec2( 1.000,  0.000), vec2(-1.000,  0.000),
            vec2( 0.000,  1.000), vec2( 0.000, -1.000),
            vec2( 0.707,  0.707), vec2(-0.707,  0.707),
            vec2( 0.707, -0.707), vec2(-0.707, -0.707)
        );

        float blurSum = y * 0.22;
        float wTotal = 0.22;
        float yLin0 = srgbEOTF1(y);
        float mtfLinSum = yLin0 * 0.32;
        float mtfWTotal = 0.32;
        float nMinLin = 1.0;
        float nMaxLin = 0.0;
        float nCount = 0.0;
        for (int i = 0; i < 4; i++) {
            vec4 s = texture(uBaseTex, clamp(vUv + innerDirs[i] * texel, vec2(0.0), vec2(1.0)));
            if (s.a > 0.5) { blurSum += s.r * 0.11; wTotal += 0.11; }
            vec4 sm = texture(uBaseTex, clamp(vUv + outerDirs[i] * mtfTexel, vec2(0.0), vec2(1.0)));
            if (sm.a > 0.5) {
                float smLin = srgbEOTF1(sm.r);
                nMinLin = min(nMinLin, smLin);
                nMaxLin = max(nMaxLin, smLin);
                nCount += 1.0;
                float bw = exp(-abs(smLin - yLin0) * 6.5) * 0.17;
                mtfLinSum += smLin * bw;
                mtfWTotal += bw;
            }
        }
        for (int i = 0; i < 8; i++) {
            vec4 s = texture(uBaseTex, clamp(vUv + outerDirs[i] * texel, vec2(0.0), vec2(1.0)));
            if (s.a > 0.5) { blurSum += s.r * 0.0425; wTotal += 0.0425; }
        }
        if (filmSoftness > 0.005 && nCount >= 2.0) {
            float clampedLin = clamp(yLin0, nMinLin, nMaxLin);
            float haloStrength = clamp(filmSoftness * 1.45, 0.0, 0.65);
            float deHaloLin = mix(yLin0, clampedLin, haloStrength);
            float mtfLin = mtfLinSum / max(mtfWTotal, 1e-4);
            y = srgbOETF1(mix(deHaloLin, mtfLin, filmSoftness * 0.85));
        }

        float yBlur = blurSum / max(wTotal, 1e-4);
        dog = y - yBlur;
        float midMask = 0.45 + 0.55 * (4.0 * y * (1.0 - y));
        float callierBell = exp(-pow((y - 0.42) / 0.26, 2.0));
        float totalMicroContrast = acutance * midMask + callierQ * 0.55 * callierBell;
        y = clamp(y + dog * totalMicroContrast, 0.0, 1.0);
    }

    // Stage 4: Linear-Space Dual-Gaussian Halation & Irradiation Soft-Add Blend
    float halAmount = uAcutanceAndHal.z;
    if (halAmount > 0.001 && uAcutanceAndHal.w > 0.5) {
        float hNarrow = texture(uHalNarrowTex, vUv).r;
        float hWide   = texture(uHalWideTex, vUv).r;
        float blurredHal = 0.65 * hNarrow + 0.35 * hWide;

        float yLin = srgbEOTF1(y);
        float glow = blurredHal * halAmount;
        float outLin = yLin + glow * (1.0 - 0.65 * yLin);
        y = srgbOETF1(min(outLin, 1.0));
    }

    // Stage 5: Negative-Locked, Slope- & Exposure-Coupled Organic Silver-Halide Grain
    float baseStrength = uGrainParams.x;
    float grainOffset  = uGrainSeedAndZoom.x;
    float grainScale   = (grainOffset >= 0.0)
        ? (1.0 + grainOffset * 0.25)
        : max(0.15, 1.0 + grainOffset * 0.17);
    float effGrainStrength = baseStrength * grainScale;

    if (effGrainStrength > 0.0005) {
        float yc = clamp(y, 1e-4, 1.0 - 1e-4);
        float bell = 5.238 * pow(yc, 1.356) * pow(1.0 - yc, 1.060);
        float slopeFactor = clamp(localSlope / 0.21, 0.0, 1.55);
        float shTerm = uGrainParams.w * pow(1.0 - yc, 2.5);
        float photoTransfer = 0.55 * bell + 0.45 * slopeFactor;
        float weight = clamp(shTerm + (1.0 - shTerm) * photoTransfer, 0.0, 1.38);

        vec2 photoUv = computeNegativeUv(vUv, imageSize, viewSize, uGrainSeedAndZoom.z, uPanAndSizes.xy);
        float imgAspect = max(imageSize.x / max(imageSize.y, 1.0), 0.001);
        vec2 filmSpan = (imgAspect >= 1.0)
            ? vec2(1800.0 * imgAspect, 1800.0)
            : vec2(1800.0, 1800.0 / imgAspect);
        vec2 filmCoord = photoUv * filmSpan;

        float clumpMix = clamp(uGrainParams.z + max(grainOffset, 0.0) * 0.03, 0.0, 0.82);
        float grainNoise = evalOrganicSilverGrain(filmCoord, uGrainParams.y, clumpMix, uGrainSeedAndZoom.y, yc, uEmulsionCraft.z);
        float callierGrainBite = 1.0 + clamp(uEmulsionCraft.y, 0.0, 0.38) * 0.35 * exp(-pow((yc - 0.42) / 0.28, 2.0));
        float edgeCoupling = 1.0 + 0.16 * clamp(abs(dog) * 4.5, 0.0, 1.0);
        y = clamp(y + grainNoise * effGrainStrength * weight * edgeCoupling * callierGrainBite, 0.0, 1.0);
    }

    // Stage 6: 3-Zone Darkroom Paper Toning (Linear Reflectance Space) + Selenium Dmax Boost
    float yAdj = y;
    float seleniumDmax = uToneShadowAndDmax.w;
    if (seleniumDmax > 0.0) {
        float shadowMask = pow(1.0 - clamp(y / 0.45, 0.0, 1.0), 2.0);
        yAdj = max(y * (1.0 - seleniumDmax * shadowMask), 0.0);
    }

    float yLin = srgbEOTF1(yAdj);
    float tLow  = smoothstep(0.18, 0.47, yAdj);
    float tHigh = smoothstep(0.47, 0.95, yAdj);
    vec3 mult = mix(uToneShadowAndDmax.xyz, uToneMid.xyz, tLow);
    mult = mix(mult, uToneHigh.xyz, tHigh);

    // Enforce exact R == G == B purity on neutral silver mode (YCbCr Cb=Cr=0 -> 100% bitrate to luminance grain)
    float chromaSpread = max(abs(mult.r - mult.g), abs(mult.b - mult.g));
    vec3 outLin = (chromaSpread < 0.03)
        ? vec3(clamp(yLin, 0.0, 1.0))
        : clamp(vec3(yLin) * mult, 0.0, 1.0);

    vec2 centered = vUv - 0.5;
    float vig = clamp(1.0 - dot(centered, centered) * uGrainSeedAndZoom.w, 0.78, 1.0);
    outLin *= vig;

    vec3 outSRGB = srgbOETF3(outLin);
    if (uEmulsionCraft.w > 0.5 && y >= 0.962) {
        vec2 px = vUv * viewSize;
        float stripe = fract((px.x + px.y) * 0.075);
        if (stripe < 0.42) {
            outSRGB = mix(outSRGB, vec3(0.86, 0.16, 0.18), 0.72);
        }
    }

    fragColor = vec4(outSRGB, 1.0);
}
"""
}
