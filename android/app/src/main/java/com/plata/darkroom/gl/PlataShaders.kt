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
uniform vec4 uInputUvBounds;      // xy/zw: 生产者有效 UV 矩形内缩半个源纹素后的下限/上限
uniform vec4 uInputSampling;       // xy: 源纹理单像素步长，z: 实时 ISO 噪声因子，w: 是否提取光晕
uniform vec4 uDarkroomCraft;       // x: chemistryMode (0=STD,1=2-BATH,2=2-TRAY,3=SPLIT), y: showZoneMap, z: tpdfDither, w: reserved
uniform vec4 uDbHeader;            // x: count (0..32), y: showMaskOverlay, z: sigmaRangeEV (0.90), w: reserved
uniform vec4 uDb0[32];             // xy: p0, zw: p1 (normalized photo UV)
uniform vec4 uDb1[32];             // x: floor(toolType) + clamp(radius,0.03,0.85), y: deltaEV, z: seedLogLuma, w: edgeLock

float evalDodgeBurnDeltaEV(vec2 photoUv, float pixelLogLuma) {
    int count = int(uDbHeader.x + 0.5);
    if (count <= 0) return 0.0;
    float sigmaRange = max(uDbHeader.z, 0.25);
    float invTwoSigmaSq = 0.5 / (sigmaRange * sigmaRange);
    float totalEV = 0.0;
    for (int i = 0; i < 32; i++) {
        if (i >= count) break;
        vec4 d0 = uDb0[i];
        vec4 d1 = uDb1[i];
        vec2 p0 = d0.xy;
        vec2 p1 = d0.zw;
        float packedTR = d1.x;
        float toolType = floor(packedTR);
        float radius   = max(packedTR - toolType, 0.03);
        float deltaEV  = d1.y;
        float seedLuma = d1.z;
        float edgeLock = d1.w;

        float spatialW = 0.0;
        if (toolType < 0.5) {
            vec2 pa = photoUv - p0;
            vec2 ba = p1 - p0;
            float baLenSq = max(dot(ba, ba), 1e-6);
            float h = clamp(dot(pa, ba) / baLenSq, 0.0, 1.0);
            float dist = length(pa - ba * h);
            float t = clamp(dist / radius, 0.0, 1.0);
            float sm = 1.0 - (t * t * (3.0 - 2.0 * t));
            spatialW = sm * sm;
        } else if (toolType < 1.5) {
            vec2 axis = p1 - p0;
            float lenSq = max(dot(axis, axis), 1e-5);
            float proj = clamp(dot(photoUv - p0, axis) / lenSq, 0.0, 1.0);
            spatialW = 1.0 - (proj * proj * (3.0 - 2.0 * proj));
        } else {
            float dist = length(photoUv - p0);
            float t = clamp(dist / radius, 0.0, 1.0);
            float sm = 1.0 - (t * t * (3.0 - 2.0 * t));
            spatialW = sm * sm;
        }

        if (spatialW > 0.001) {
            float rangeW = 1.0;
            if (edgeLock > 0.5) {
                float dL = pixelLogLuma - seedLuma;
                rangeW = exp(-(dL * dL) * invTwoSigmaSq);
            }
            totalEV += deltaEV * spatialW * rangeW;
        }
    }
    return clamp(totalEV, -3.0, 3.0);
}

vec3 srgbEOTF3(vec3 v) {
    vec3 a = abs(v);
    vec3 lo = a / 12.92;
    vec3 hi = pow((a + 0.055) / 1.055, vec3(2.4));
    vec3 lin = mix(hi, lo, lessThanEqual(a, vec3(0.04045)));
    return sign(v) * lin;
}

float srgbEOTF1Base(float v) {
    float a = abs(v);
    float lin = (a <= 0.04045) ? (a / 12.92) : pow((a + 0.055) / 1.055, 2.4);
    return sign(v) * lin;
}

float srgbOETF1Base(float lin) {
    float x = max(lin, 0.0);
    return (x <= 0.0031308) ? (12.92 * x) : (1.055 * pow(x, 1.0 / 2.4) - 0.055);
}

float evalSplitGradePaper(float lVal, float t00, float t5) {
    float tNeg = pow(max(lVal, 1e-5) / 0.18, -0.65);
    float e0 = 0.392 * tNeg;
    const float b0 = 0.8709636;
    const float invLn10 = 0.43429448;
    float e1 = max(e0 * (t00 * 5.4954087 + t5 * b0), 1e-6);
    float e2 = max(e0 * (t00 * 1.0471285 + t5 * b0), 1e-6);
    float e3 = max(e0 * (t00 * 0.1995262 + t5 * b0), 1e-6);
    float d1 = 0.31 / (1.0 + exp(-12.1 * log(e1) * invLn10));
    float d2 = 0.36 / (1.0 + exp(-12.1 * log(e2) * invLn10));
    float d3 = 0.33 / (1.0 + exp(-12.1 * log(e3) * invLn10));
    float dPaper = 2.07 * (d1 + d2 + d3);
    const float dMaxFloor = 0.00851138;
    float rLin = clamp((pow(10.0, -dPaper) - dMaxFloor) / (1.0 - dMaxFloor), 0.0, 1.0);
    return srgbOETF1Base(rLin);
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

// 邻域只参与木效应色相判定和光晕上限，不平滑中心锐度、亮度或胶片曝光。
vec3 sampleInputLinear(vec2 uv) {
    // OES 的有效范围来自 HAL SurfaceTexture，不允许十字邻域采到生产者裁剪之外。
    vec2 clampedUv = clamp(uv, uInputUvBounds.xy, uInputUvBounds.zw);
    return max(srgbEOTF3(texture(uTexture, clampedUv).rgb), vec3(0.0));
}

float emulsionExposure(vec3 rgbLin, vec3 chromaAvgLin, bool infra, float isoNoiseFactor) {
    float baseExposureLin;
    if (uSpectralTileAndTau.w > 0.5 && uSpectralTileAndTau.x > -0.5) {
        float S = rgbLin.r + rgbLin.g + rgbLin.b;
        if (S <= 1e-6) {
            baseExposureLin = 0.0;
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
            baseExposureLin = max(S * q * autoGainFactor, 0.0);
        }
    } else {
        vec3 wRaw = uFilmWeightsAndGain.xyz * uFilterTrans.xyz;
        float tau = wRaw.r + wRaw.g + wRaw.b;
        float gain = min(1.0 / max(tau, 1e-4), uFilmWeightsAndGain.w);
        baseExposureLin = max(dot(rgbLin, wRaw) * gain, 0.0);
    }

    if (!infra) return baseExposureLin;
    float rgbSum = rgbLin.r + rgbLin.g + rgbLin.b + 0.02;
    float skyExcess = max(rgbLin.b - max(rgbLin.r, rgbLin.g * 0.96), 0.0) / rgbSum;
    float skyMask = smoothstep(0.03, 0.28, skyExcess);

    // 中心像素的 Rec.709 亮度建立阴影门，高 ISO 时提高下限，避免抬升绿色噪声。
    float rec709Luma = dot(rgbLin, vec3(0.2126, 0.7152, 0.0722));
    float shadowLumaGate = smoothstep(mix(0.028, 0.058, isoNoiseFactor),
                                     mix(0.110, 0.165, isoNoiseFactor), rec709Luma);
    float greenDominance = chromaAvgLin.g - max(chromaAvgLin.r * 0.88, chromaAvgLin.b * 1.08);
    float greenDominanceGate = smoothstep(mix(0.012, 0.028, isoNoiseFactor),
                                         mix(0.065, 0.095, isoNoiseFactor), greenDominance);
    float maxChannel = max(chromaAvgLin.r, max(chromaAvgLin.g, chromaAvgLin.b));
    // 0.045 固定正则项限制近黑放大；先判绝对绿差，再用相对优势区分真实叶片。
    float relativeGreenness = clamp(greenDominance / (maxChannel + 0.045), 0.0, 1.0);
    float woodMask = shadowLumaGate * greenDominanceGate * smoothstep(0.035, 0.22, relativeGreenness);
    vec3 filmWeights = uFilmWeightsAndGain.xyz;
    vec3 filterTrans = uFilterTrans.xyz;
    // Keep the original multiply order for color-neutral glass (UV, BM, ST).
    if (all(equal(filterTrans, vec3(1.0)))) {
        return (baseExposureLin * mix(1.0, 0.14, skyMask)) * exp2(woodMask * 1.60 * 1.75);
    }
    float redPurity = filterTrans.r / max(filterTrans.r + filterTrans.g + filterTrans.b, 1e-4);
    float irLongpass = smoothstep(0.34, 0.97, redPurity);
    float irGreenBlock = 1.0 - smoothstep(0.18, 0.32, redPurity);
    float irCarrier = max(dot(rgbLin, filmWeights), 0.0);
    float carrierExp = mix(baseExposureLin, irCarrier, woodMask * irLongpass);
    float skyFloor = 0.14 - 0.11 * irLongpass + 0.22 * irGreenBlock;
    float woodStrength = 1.60 + 0.45 * irLongpass - 1.45 * irGreenBlock;
    return (carrierExp * mix(1.0, skyFloor, skyMask)) * exp2(woodMask * woodStrength * 1.75);
}

void main() {
    if (vTexCoord.x < 0.0 || vTexCoord.x > 1.0 || vTexCoord.y < 0.0 || vTexCoord.y > 1.0) {
        fragColor = vec4(0.0, 0.0, 0.0, 0.0); // F16 和 RGBA8 均保留中心越界标记。
        return;
    }

    vec3 rgbLin = sampleInputLinear(vTexCoord);
    bool infra = uSpectralTileAndTau.x < -1.5;
    bool wantsHalation = uInputSampling.w > 0.5;
    float isoNoiseFactor = clamp(uInputSampling.z, 0.0, 1.0);
    vec3 north;
    vec3 south;
    vec3 east;
    vec3 west;
    vec3 chromaAvgLin = rgbLin;
    if (infra || wantsHalation) {
        // 十字五点逐样本解码至线性域再混合，仅给色度门；不改变中心几何。
        vec2 dx = vec2(uInputSampling.x, 0.0);
        vec2 dy = vec2(0.0, uInputSampling.y);
        north = sampleInputLinear(vTexCoord + dy);
        south = sampleInputLinear(vTexCoord - dy);
        east = sampleInputLinear(vTexCoord + dx);
        west = sampleInputLinear(vTexCoord - dx);
        if (infra) chromaAvgLin = rgbLin * 0.5 + (north + south + east + west) * 0.125;
    }

    float L_lin = emulsionExposure(rgbLin, chromaAvgLin, infra, isoNoiseFactor);

    // Stage 3: Darkroom Chemical Process (Standard / Two-Bath / Two-Tray / 3-Emulsion Split-Grade)
    float rawZoneEV  = log2(max(L_lin, 1e-5) / 0.18);
    // Stage 2b: Physical Linear Pre-Curve Local Dodge & Burn (L' = L * 2^deltaEV; zero sRGB gray mud!)
    float dbDeltaEV  = evalDodgeBurnDeltaEV(vTexCoord, rawZoneEV);
    float dbGain = (abs(dbDeltaEV) > 1e-4) ? exp2(dbDeltaEV) : 1.0;
    L_lin *= dbGain;
    float chemMode   = uDarkroomCraft.x;
    float blackFloor = uHdCore.x;
    float whiteCeil  = uHdCore.y;
    float pivotEV    = uHdCore.z;
    float grade      = uHdCurveAndOffsets.z;
    float eps        = uHdCurveAndOffsets.y;
    float shadows    = uShadowsAndHalThresh.x;
    float highlights = uHdCurveAndOffsets.w;

    float y;
    float dYdEV;

    if (chemMode > 2.5) {
        // Mode 3: 3-Emulsion Variable-Contrast Split-Grade (ISO R172 -> R50)
        float t00 = exp2(clamp(highlights * 0.28 - grade * 0.22, -2.5, 2.5));
        float t5  = exp2(clamp(-shadows * 0.26 + grade * 0.36, -2.5, 2.5));
        y = evalSplitGradePaper(L_lin, t00, t5);
        float yUp = evalSplitGradePaper(L_lin * 1.0717735, t00, t5);
        float yDn = evalSplitGradePaper(L_lin * 0.9330330, t00, t5);
        dYdEV = clamp(abs(yUp - yDn) * 5.0, 0.0, 1.0);
    } else if (chemMode > 1.5) {
        // Mode 2: Two-Tray Paper Developer (Soft First Tray + High-Density Hydroquinone Deep Blacks)
        float softGrade = grade - 1.35;
        float cSoft  = clamp(uHdCore.w * pow(2.0, softGrade * 0.145), 0.30, 3.20);
        float nuSoft = clamp(uHdCurveAndOffsets.x * (1.0 - softGrade * 0.035), 0.38, 2.20);
        float ySoft  = evalHDCurveRaw(L_lin, blackFloor, whiteCeil, pivotEV, cSoft, nuSoft, eps);
        float yHi    = evalHDCurveRaw(L_lin * 1.1892071, blackFloor, whiteCeil, pivotEV, cSoft, nuSoft, eps);
        float yLo    = evalHDCurveRaw(L_lin * 0.8408964, blackFloor, whiteCeil, pivotEV, cSoft, nuSoft, eps);
        if (abs(shadows) > 1e-4 || abs(highlights) > 1e-4) {
            ySoft = clamp(ySoft + (shadows * 0.034) * pow(1.0 - ySoft, 2.15) + (highlights * 0.032) * pow(ySoft, 1.95), 0.0, 1.0);
        }
        float rLinSoft = max(srgbEOTF1Base(ySoft), 0.00851138);
        float dSoft = clamp(-log(rLinSoft) * 0.43429448, 0.0, 2.07);
        float tMask = pow(smoothstep(0.65, 1.55, dSoft), 1.4);
        float d2Bath = dSoft + 0.72 * max(2.07 - dSoft, 0.0) * tMask;
        const float dMaxFloor = 0.00851138;
        float rLin2 = clamp((pow(10.0, -d2Bath) - dMaxFloor) / (1.0 - dMaxFloor), 0.0, 1.0);
        y = srgbOETF1Base(rLin2);
        dYdEV = clamp((yHi - yLo) * 2.0 * (1.0 + 0.35 * tMask), 0.0, 1.0);
    } else {
        // Mode 0 (Standard) & Mode 1 (Compensating Two-Bath C1 log-exhaustion above +0.5 EV)
        float L_eff = L_lin;
        if (chemMode > 0.5) {
            const float xKnee = 0.50;
            const float alpha = 0.65;
            float xEff = rawZoneEV + dbDeltaEV;
            float xComp = (xEff <= xKnee) ? xEff : (xKnee + log(1.0 + alpha * (xEff - xKnee)) / alpha);
            L_eff = 0.18 * exp2(xComp);
        }
        float contrast = clamp(uHdCore.w * pow(2.0, grade * 0.145), 0.30, 3.20);
        float nu       = clamp(uHdCurveAndOffsets.x * (1.0 - grade * 0.035), 0.38, 2.20);
        y = evalHDCurveRaw(L_eff, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
        float yHi = evalHDCurveRaw(L_eff * 1.1892071, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
        float yLo = evalHDCurveRaw(L_eff * 0.8408964, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
        dYdEV = clamp((yHi - yLo) * 2.0, 0.0, 1.0);
        if (abs(shadows) > 1e-4 || abs(highlights) > 1e-4) {
            float shadowMask    = pow(1.0 - y, 2.15);
            float highlightMask = pow(y, 1.95);
            y = clamp(y + (shadows * 0.034) * shadowMask + (highlights * 0.032) * highlightMask, 0.0, 1.0);
        }
    }

    float halEnergy = 0.0;
    if (wantsHalation) {
        float neighborMax = max(
            max(emulsionExposure(north, chromaAvgLin, infra, isoNoiseFactor),
                emulsionExposure(south, chromaAvgLin, infra, isoNoiseFactor)),
            max(emulsionExposure(east, chromaAvgLin, infra, isoNoiseFactor),
                emulsionExposure(west, chromaAvgLin, infra, isoNoiseFactor))
        ) * dbGain;
        // 限制孤立高亮对光晕的能量，不削减主成像或跨像素均值化亮度。
        float halationExposure = min(L_lin, neighborMax * 1.25 + 0.01);
        float halThresh = uShadowsAndHalThresh.y;
        halEnergy = smoothstep(halThresh, halThresh + 0.35, halationExposure);
    }

    // Pack radiometric rawZoneEV [-6..+4] into alpha [0.55..1.0] (safe on BOTH RGBA16F & RGBA8 GPUs; 0.0 stays out-of-frame!)
    float packedZoneAlpha = 0.55 + 0.45 * clamp((rawZoneEV + 6.0) / 10.0, 0.0, 1.0);
    fragColor = vec4(y, halEnergy, dYdEV, packedZoneAlpha);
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
uniform vec4 uEmulsionCraft;       // x: filmSoftness, y: callierQ, z: grainMorphology (0=tab..1=cubic), w: showZebra
uniform vec4 uDarkroomCraft;       // x: chemistryMode, y: showZoneMap, z: tpdfDither, w: reserved
uniform vec4 uOpticalAperture;     // x: shallowBokehStrength (0..1), yz: normalized focusPoint UV, w: deepClarityBoost (0..0.35)
uniform vec4 uSpectralTileAndTau;  // x: stockIdx, y: filterRowIndex (5 = ST 4-point star), z: tau81, w: use81WL
uniform vec4 uDbHeader;            // x: count (0..32), y: showMaskOverlay, z: sigmaRangeEV (0.90), w: reserved
uniform vec4 uDb0[32];
uniform vec4 uDb1[32];

float evalDodgeBurnDeltaEVComp(vec2 photoUv, float pixelLogLuma) {
    int count = int(uDbHeader.x + 0.5);
    if (count <= 0) return 0.0;
    float sigmaRange = max(uDbHeader.z, 0.25);
    float invTwoSigmaSq = 0.5 / (sigmaRange * sigmaRange);
    float totalEV = 0.0;
    for (int i = 0; i < 32; i++) {
        if (i >= count) break;
        vec4 d0 = uDb0[i];
        vec4 d1 = uDb1[i];
        vec2 p0 = d0.xy;
        vec2 p1 = d0.zw;
        float packedTR = d1.x;
        float toolType = floor(packedTR);
        float radius   = max(packedTR - toolType, 0.03);
        float deltaEV  = d1.y;
        float seedLuma = d1.z;
        float edgeLock = d1.w;

        float spatialW = 0.0;
        if (toolType < 0.5) {
            vec2 pa = photoUv - p0;
            vec2 ba = p1 - p0;
            float baLenSq = max(dot(ba, ba), 1e-6);
            float h = clamp(dot(pa, ba) / baLenSq, 0.0, 1.0);
            float dist = length(pa - ba * h);
            float t = clamp(dist / radius, 0.0, 1.0);
            float sm = 1.0 - (t * t * (3.0 - 2.0 * t));
            spatialW = sm * sm;
        } else if (toolType < 1.5) {
            vec2 axis = p1 - p0;
            float lenSq = max(dot(axis, axis), 1e-5);
            float proj = clamp(dot(photoUv - p0, axis) / lenSq, 0.0, 1.0);
            spatialW = 1.0 - (proj * proj * (3.0 - 2.0 * proj));
        } else {
            float dist = length(photoUv - p0);
            float t = clamp(dist / radius, 0.0, 1.0);
            float sm = 1.0 - (t * t * (3.0 - 2.0 * t));
            spatialW = sm * sm;
        }

        if (spatialW > 0.001) {
            float rangeW = 1.0;
            if (edgeLock > 0.5) {
                float dL = pixelLogLuma - seedLuma;
                rangeW = exp(-(dL * dL) * invTwoSigmaSq);
            }
            totalEV += deltaEV * spatialW * rangeW;
        }
    }
    return clamp(totalEV, -3.0, 3.0);
}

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

float evalOrganicSilverGrain(vec2 filmCoord, float fineScale, float clumpMix, float seed, float localTone, float morphology, bool fastLive) {
    vec2 offFine   = fract(vec2(seed * 0.75487766, seed * 0.56984029)) * 211.0;
    vec2 offClump  = fract(vec2(seed * 0.41321973 + 0.37, seed * 0.83928675 + 0.19)) * 211.0;

    vec2 fw = fwidth(filmCoord);
    float filmUnitsPerPx = max(length(fw) * 0.7071, 0.20);

    float fineUnit = max(fineScale, 0.65);
    mat2 rotFine = mat2(0.9438, 0.3305, -0.3305, 0.9438);
    float nFineRaw = simplexUnit2D(rotFine * (filmCoord / fineUnit) + offFine);
    float fineAA = 1.0 - smoothstep(0.55, 2.4, filmUnitsPerPx / fineUnit);
    float nFine = nFineRaw * mix(0.62, 1.0, fineAA);

    float m = clamp(morphology, 0.0, 1.0);
    mat2 rotClump = mat2(0.7944, 0.6074, -0.6074, 0.7944);
    vec2 pClump = (rotClump * filmCoord) / (fineUnit * 2.38);
    float nClump;
    float nMottle = 0.0;
    if (fastLive) {
        nClump = simplexUnit2D(pClump + offClump);
    } else {
        vec2 offWarp   = fract(vec2(seed * 0.61803399 + 0.53, seed * 0.27182818 + 0.71)) * 211.0;
        vec2 offMottle = fract(vec2(seed * 0.31415926 + 0.11, seed * 0.91827364 + 0.63)) * 211.0;
        float warpAmp = mix(0.16, 0.28, m);
        vec2 warp = vec2(
            simplexUnit2D(pClump * 0.58 + offWarp),
            simplexUnit2D(pClump * 0.58 + offWarp + vec2(37.1, 73.9))
        ) * warpAmp;
        nClump = simplexUnit2D(pClump + warp + offClump);

        mat2 rotMottle = mat2(-0.3859, 0.9225, -0.9225, -0.3859);
        nMottle = simplexUnit2D((rotMottle * filmCoord) / (fineUnit * 5.4) + offMottle);
    }

    float exposureClumpShift = mix(0.12, -0.10, localTone);
    float effClump = clamp(clumpMix + exposureClumpShift, 0.06, 0.84);
    float varNorm12 = inversesqrt((1.0 - effClump) * (1.0 - effClump) + effClump * effClump);
    float combined = mix(nFine, nClump, effClump) * varNorm12;

    // Tabular flat crystal (silky) vs Cubic 3D metallic silver (crisp documentary bite)
    float tabularShape = tanh(combined * 0.82) * 1.24;
    float cubicShape = sign(combined) * pow(max(abs(combined), 1e-4), 0.84) * 1.06;
    float shaped = mix(tabularShape, cubicShape, m);
    if (fastLive) return shaped * 0.96;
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
    float shallowBokeh = clamp(uOpticalAperture.x, 0.0, 1.0);
    float deepClarity = clamp(uOpticalAperture.w, 0.0, 0.35);

    // Stage 2.5: Rangefinder Optical Shallow-DOF Disc Bokeh (f/1.4 mode, pre-grain so bokeh wears real silver grain!)
    float cocWeight = 0.0;
    if (shallowBokeh > 0.01) {
        float viewAspect = viewSize.x / max(viewSize.y, 1.0);
        // GLES vUv.y is bottom-up, whereas focus point Y is top-down screen UV
        vec2 focusUv = vec2(uOpticalAperture.y, 1.0 - uOpticalAperture.z);
        vec2 fDelta = (vUv - focusUv) * vec2(viewAspect, 1.0);
        float fDist = length(fDelta);
        cocWeight = smoothstep(0.19, 0.66, fDist) * shallowBokeh;
        if (cocWeight > 0.01) {
            float maxBlurPx = clamp(shortEdge * 0.0145, 4.0, 28.0) * cocWeight;
            vec2 bStep = maxBlurPx / viewSize;
            vec2 vogel[12] = vec2[12](
                vec2( 0.288,  0.000), vec2(-0.369,  0.337),
                vec2( 0.056, -0.608), vec2( 0.491,  0.517),
                vec2(-0.774, -0.145), vec2( 0.654, -0.579),
                vec2(-0.184,  0.903), vec2(-0.465, -0.822),
                vec2( 0.946,  0.296), vec2(-0.885,  0.432),
                vec2( 0.366, -0.922), vec2( 0.294,  0.955)
            );
            float sumLin = srgbEOTF1(y) * 1.15;
            float sumW = 1.15;
            for (int k = 0; k < 12; k++) {
                vec4 bs = texture(uBaseTex, clamp(vUv + vogel[k] * bStep, vec2(0.0), vec2(1.0)));
                if (bs.a > 0.5) {
                    float sLin = srgbEOTF1(bs.r);
                    float w = 1.0 + sLin * 0.65;
                    sumLin += sLin * w;
                    sumW += w;
                }
            }
            y = srgbOETF1(clamp(sumLin / max(sumW, 1e-4), 0.0, 1.0));
        }
    }

    bool fastLive = (uDarkroomCraft.z > 1.5);

    if (abs(acutance) > 0.005 || filmSoftness > 0.005 || callierQ > 0.005 || deepClarity > 0.005) {
        float radiusPx = max(uAcutanceAndHal.y * (shortEdge / 3000.0), 0.75);
        vec2 texel = radiusPx / viewSize;

        if (fastLive) {
            vec2 diagDirs[4] = vec2[4](
                vec2( 0.707,  0.707), vec2(-0.707,  0.707),
                vec2( 0.707, -0.707), vec2(-0.707, -0.707)
            );
            float blurSum = y * 0.28;
            float wTotal = 0.28;
            for (int i = 0; i < 4; i++) {
                vec4 s = texture(uBaseTex, clamp(vUv + diagDirs[i] * texel, vec2(0.0), vec2(1.0)));
                if (s.a > 0.5) { blurSum += s.r * 0.18; wTotal += 0.18; }
            }
            float yBlur = blurSum / max(wTotal, 1e-4);
            dog = y - yBlur;
            float midMask = 0.45 + 0.55 * (4.0 * y * (1.0 - y));
            float callierBell = exp(-pow((y - 0.42) / 0.26, 2.0));
            float totalMicroContrast = (acutance * midMask + callierQ * 0.55 * callierBell + deepClarity * midMask) * (1.0 - cocWeight * 0.85);
            if (uDarkroomCraft.x > 0.5 && uDarkroomCraft.x < 1.5) {
                totalMicroContrast += 0.10 * midMask;
            }
            // 先对原始 DoG 软限幅，再按对比度及 sRGB 阴影门加权，与 iOS 保持一致。
            float rawDetail = dog;
            float softDetail = 0.115 * tanh(rawDetail / 0.115);
            y = clamp(y + softDetail * totalMicroContrast * smoothstep(0.03, 0.16, y), 0.0, 1.0);
        } else {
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
            float totalMicroContrast = (acutance * midMask + callierQ * 0.55 * callierBell + deepClarity * midMask) * (1.0 - cocWeight * 0.85);
            if (uDarkroomCraft.x > 0.5 && uDarkroomCraft.x < 1.5) {
                totalMicroContrast += 0.10 * midMask;
            }
            // 先对原始 DoG 软限幅，再按对比度及 sRGB 阴影门加权，与 iOS 保持一致。
            float rawDetail = dog;
            float softDetail = 0.115 * tanh(rawDetail / 0.115);
            y = clamp(y + softDetail * totalMicroContrast * smoothstep(0.03, 0.16, y), 0.0, 1.0);
        }
    }

    // Stage 4: Linear-Space Multi-Tier Gaussian Halation & Remjet-Free 800T / Black-Mist Optical Bloom
    float halAmount = uAcutanceAndHal.z;
    if (halAmount > 0.001 && uAcutanceAndHal.w > 0.5) {
        float hNarrow = texture(uHalNarrowTex, vUv).r;
        float hWide   = texture(uHalWideTex, vUv).r;
        float bloomMode = smoothstep(0.45, 0.95, halAmount);
        float classicHal = 0.65 * hNarrow + 0.35 * hWide;
        float coreHalo   = pow(max(hNarrow, 0.0), 0.70);
        float wideHalo   = pow(max(hWide,   0.0), 0.56);
        float cineHal    = 0.42 * coreHalo + 0.58 * wideHalo;
        float blurredHal = mix(classicHal, cineHal, bloomMode);

        float yLin = srgbEOTF1(y);
        float glow = blurredHal * halAmount;
        float rolloff = mix(0.65, 0.36, bloomMode);
        float outLin = yLin + glow * (1.0 - rolloff * yLin);
        if (bloomMode > 0.01 && outLin > 0.88) {
            outLin = 0.88 + 0.12 * tanh((outLin - 0.88) / 0.18);
        }
        y = srgbOETF1(clamp(outLin, 0.0, 1.0));
    }

    // Stage 4b: Physical 4-Point Cross-Screen Diffraction Star Filter (ST, uSpectralTileAndTau.y > 4.5)
    if (uSpectralTileAndTau.y > 4.5 && uAcutanceAndHal.w > 0.5) {
        float aspect = viewSize.x / max(viewSize.y, 1.0);
        vec2 ax1 = vec2( 0.84805 / aspect, 0.52992);
        vec2 ax2 = vec2(-0.52992 / aspect, 0.84805);
        float rayLen = 0.140;
        float starSum = 0.0;
        for (int i = 1; i <= 16; i++) {
            float t = float(i) / 16.0;
            float d = t * rayLen;
            float w = exp(-t * 2.85) * (1.0 - t * 0.20);
            float s1 = texture(uHalNarrowTex, clamp(vUv + ax1 * d, 0.0, 1.0)).r;
            float s2 = texture(uHalNarrowTex, clamp(vUv - ax1 * d, 0.0, 1.0)).r;
            float s3 = texture(uHalNarrowTex, clamp(vUv + ax2 * d, 0.0, 1.0)).r;
            float s4 = texture(uHalNarrowTex, clamp(vUv - ax2 * d, 0.0, 1.0)).r;
            starSum += (pow(max(s1, 0.0), 1.45) + pow(max(s2, 0.0), 1.45) +
                        pow(max(s3, 0.0), 1.45) + pow(max(s4, 0.0), 1.45)) * w;
        }
        float starLin = (starSum / 3.4) * 1.35;
        float yLinS = srgbEOTF1(y);
        float outS = yLinS + starLin * (1.0 - 0.32 * yLinS);
        if (outS > 0.90) {
            outS = 0.90 + 0.10 * tanh((outS - 0.90) / 0.16);
        }
        y = srgbOETF1(clamp(outS, 0.0, 1.0));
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

        float grainLumaMode = uDarkroomCraft.w;
        if (grainLumaMode > 0.5 && grainLumaMode < 1.5) {
            float hiQuiet = 1.0 - 0.86 * smoothstep(0.54, 0.92, yc);
            float shLift  = 1.0 + 0.34 * smoothstep(0.56, 0.12, yc);
            weight = clamp(weight * hiQuiet * shLift, 0.04, 1.45);
        } else if (grainLumaMode >= 1.5) {
            weight = clamp(mix(weight, 0.94, 0.58), 0.28, 1.45);
        }

        vec2 photoUv = computeNegativeUv(vUv, imageSize, viewSize, uGrainSeedAndZoom.z, uPanAndSizes.xy);
        float imgAspect = max(imageSize.x / max(imageSize.y, 1.0), 0.001);
        vec2 filmSpan = (imgAspect >= 1.0)
            ? vec2(1800.0 * imgAspect, 1800.0)
            : vec2(1800.0, 1800.0 / imgAspect);
        vec2 filmCoord = photoUv * filmSpan;

        float clumpMix = clamp(uGrainParams.z + max(grainOffset, 0.0) * 0.03, 0.0, 0.82);
        float grainNoise = evalOrganicSilverGrain(filmCoord, uGrainParams.y, clumpMix, uGrainSeedAndZoom.y, yc, uEmulsionCraft.z, fastLive);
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
    float tintBlend = smoothstep(0.025, 0.036, chromaSpread);
    vec3 effMult = mix(vec3(1.0), mult, tintBlend);
    vec3 outLin = clamp(vec3(yLin) * effMult, 0.0, 1.0);

    vec2 centered = vUv - 0.5;
    float r2 = dot(centered, centered);
    float vStr = max(uGrainSeedAndZoom.w, 0.0);
    float vig = (vStr <= 0.35)
        ? clamp(1.0 - r2 * vStr, 0.78, 1.0)
        : clamp(pow(max(1.0 - r2 * min(vStr, 1.45), 0.12), 1.08), 0.24, 1.0);
    outLin *= vig;

    vec3 outSRGB = srgbOETF3(outLin);

    // TPDF anti-banding dithering eliminates 8-bit dark-shadow contours
    if (uDarkroomCraft.z > 0.5) {
        vec2 pxCoord = vUv * viewSize;
        float r1 = fract(sin(dot(pxCoord, vec2(12.9898, 78.233)) + uGrainSeedAndZoom.y) * 43758.5453);
        float r2 = fract(sin(dot(pxCoord + vec2(17.3, 29.1), vec2(39.346, 11.135)) + uGrainSeedAndZoom.y) * 23421.631);
        float tpdf = (r1 + r2 - 1.0) * (0.5 / 255.0);
        outSRGB = clamp(outSRGB + vec3(tpdf), 0.0, 1.0);
    }

    // Optional live Ansel Adams Zone System 0-X 6-Tier Semantic False-Color Overlay
    if (uDarkroomCraft.y > 0.5) {
        float ev = ((baseSample.a - 0.55) / 0.45) * 10.0 - 6.0;
        vec3 zoneColor;
        if (ev <= -4.5) {
            zoneColor = vec3(0.03, 0.03, 0.04);
        } else if (ev <= -1.5) {
            zoneColor = vec3(0.14, 0.25, 0.58);
        } else if (ev <= 0.5) {
            zoneColor = vec3(0.47, 0.48, 0.49);
        } else if (ev <= 2.2) {
            zoneColor = vec3(0.84, 0.64, 0.26);
        } else if (ev <= 3.1) {
            zoneColor = vec3(0.84, 0.16, 0.19);
        } else {
            zoneColor = vec3(0.97, 0.97, 0.97);
        }
        outSRGB = mix(outSRGB, zoneColor, 0.72);
    } else if (uEmulsionCraft.w > 0.5 && y >= 0.962) {
        vec2 px = vUv * viewSize;
        float stripe = fract((px.x + px.y) * 0.075);
        if (stripe < 0.42) {
            outSRGB = mix(outSRGB, vec3(0.86, 0.16, 0.18), 0.72);
        }
    }

    // Optional transient Darkroom Safelight Dodge & Burn coverage mask while finger is painting
    if (uDbHeader.y > 0.5 && uDbHeader.x > 0.5) {
        float evPixel = ((baseSample.a - 0.55) / 0.45) * 10.0 - 6.0;
        vec2 topDownUv = vec2(vUv.x, 1.0 - vUv.y);
        vec2 dbPhotoUv = computeNegativeUv(topDownUv, imageSize, viewSize, uGrainSeedAndZoom.z, uPanAndSizes.xy);
        float maskEV = evalDodgeBurnDeltaEVComp(dbPhotoUv, evPixel);
        float mag = clamp(abs(maskEV) / 1.5, 0.0, 1.0);
        if (mag > 0.02) {
            vec3 veilColor = (maskEV < 0.0)
                ? vec3(0.84, 0.14, 0.16)
                : vec3(0.22, 0.58, 0.90);
            outSRGB = mix(outSRGB, veilColor, mag * 0.42);
        }
    }

    fragColor = vec4(outSRGB, 1.0);
}
"""
}
