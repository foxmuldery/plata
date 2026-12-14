/* Ag47 Photochemical Silver-Halide WebGL2 + Sensitometry Preview Engine
 * 1:1 parity with Ag47 iOS Metal (MonochromeShaders.metal / FilmStock.swift)
 * and Android OpenGL ES 3.0 (PlataShaders.kt / PlataModels.kt).
 */
(function (global) {
  "use strict";

  const MAX_AUTO_GAIN = 12.0;
  const DEFAULT_GRAIN_SEED = 17.3;
  const LN2 = Math.LN2;

  const PAPER_TONES = {
    SILVER: {
      shadow: [0.995, 1.000, 1.011],
      mid:    [0.998, 1.000, 1.012],
      high:   [0.999, 0.998, 1.022],
      seleniumDmaxBoost: 0.0
    },
    SELENIUM: {
      shadow: [1.102, 0.956, 1.133],
      mid:    [1.004, 0.995, 1.035],
      high:   [1.001, 0.998, 1.024],
      seleniumDmaxBoost: 0.10
    },
    WARM: {
      shadow: [1.234, 0.957, 0.736],
      mid:    [1.096, 0.984, 0.872],
      high:   [1.040, 0.994, 0.944],
      seleniumDmaxBoost: 0.0
    }
  };

  const BASE_TINTS = {
    NEUTRAL: {
      shadow: [1.000, 1.000, 1.000],
      mid:    [1.000, 1.000, 1.000],
      high:   [1.000, 1.000, 1.000]
    },
    COOL_SILVER_FROST: {
      shadow: [0.865, 1.005, 1.165],
      mid:    [0.915, 1.006, 1.115],
      high:   [0.948, 1.004, 1.072]
    },
    WARM_CREAM_PAPER: {
      shadow: [1.240, 0.975, 0.745],
      mid:    [1.145, 1.005, 0.815],
      high:   [1.085, 1.018, 0.865]
    },
    COOL_CYAN_PAPER: {
      shadow: [0.895, 1.015, 1.125],
      mid:    [0.945, 1.005, 1.065],
      high:   [0.962, 1.002, 1.046]
    },
    BARYTA_WARM_IVORY: {
      shadow: [0.985, 0.995, 1.020],
      mid:    [1.048, 1.006, 0.935],
      high:   [1.068, 1.014, 0.918]
    },
    CARBON_COOL_INK: {
      shadow: [0.905, 0.985, 1.115],
      mid:    [0.952, 0.994, 1.062],
      high:   [0.988, 0.998, 1.020]
    },
    CINEMA_TEAL_TUNGSTEN: {
      shadow: [0.885, 1.012, 1.105],
      mid:    [0.975, 1.005, 1.010],
      high:   [1.075, 1.012, 0.902]
    },
    SMOKY_OLIVE_CHARCOAL: {
      shadow: [1.065, 1.045, 0.885],
      mid:    [1.055, 1.028, 0.905],
      high:   [1.042, 1.015, 0.932]
    },
    INFRARED_ROSE_PEARL: {
      shadow: [1.095, 0.930, 1.125],
      mid:    [1.072, 0.972, 1.015],
      high:   [1.062, 0.992, 0.955]
    }
  };

  const GRAIN_LUMA_MODE = {
    MIDTONE_PEAK: 0.0,
    SHADOW_WEIGHTED: 1.0,
    FULL_RANGE: 2.0
  };

  const FILTERS = {
    UV:  { id: "UV",  trans: [1.00, 1.00, 1.000], spectralRow: 0, isBlackMist: false, isStarFilter: false },
    OFF: { id: "OFF", trans: [1.00, 1.00, 1.000], spectralRow: 0, isBlackMist: false, isStarFilter: false },
    Y2:  { id: "Y2",  trans: [0.88, 0.84, 0.080], spectralRow: 1, isBlackMist: false, isStarFilter: false },
    O2:  { id: "O2",  trans: [0.88, 0.36, 0.005], spectralRow: 2, isBlackMist: false, isStarFilter: false },
    R25: { id: "R25", trans: [0.62, 0.02, 0.000], spectralRow: 3, isBlackMist: false, isStarFilter: false },
    G11: { id: "G11", trans: [0.16, 0.58, 0.100], spectralRow: 4, isBlackMist: false, isStarFilter: false },
    BM:  { id: "BM",  trans: [1.00, 1.00, 1.000], spectralRow: 0, isBlackMist: true,  isStarFilter: false },
    ST:  { id: "ST",  trans: [1.00, 1.00, 1.000], spectralRow: 5, isBlackMist: false, isStarFilter: true  }
  };

  const STOCK_LIST = [
    {
      id: "MONO125",
      recipeId: "mono_m",
      code: "MONO 125",
      filmWeights: [0.420, 0.360, 0.220],
      blackFloor: 0.010, whiteCeil: 0.962, pivotEV: -0.10,
      baseContrast: 1.06, nu: 1.62, eps: 0.0022,
      filmSoftness: 0.02, callierQ: 0.28,
      acutanceAmount: 0.38, acutanceRadius: 4.2,
      halationThresh: 1.02, halationGlow: 0.06, halationRadiusFrac: 0.007,
      grainStrength: 0.010, grainSize: 0.74, grainClumpMix: 0.10, grainShadowFloor: 0.07,
      grainMorphology: 0.10, spectralProfileIndex: -1,
      toning: "SILVER", baseTint: "BARYTA_WARM_IVORY",
      vignetteStrength: 0.22, grainLumaMode: GRAIN_LUMA_MODE.SHADOW_WEIGHTED
    },
    {
      id: "HICON400",
      recipeId: "street_hc",
      code: "HI-CON 400",
      filmWeights: [0.240, 0.640, 0.120],
      blackFloor: 0.000, whiteCeil: 1.000, pivotEV: 0.30,
      baseContrast: 2.05, nu: 0.46, eps: 0.0006,
      filmSoftness: 0.00, callierQ: 0.34,
      acutanceAmount: 0.58, acutanceRadius: 2.0,
      halationThresh: 1.30, halationGlow: 0.00, halationRadiusFrac: 0.004,
      grainStrength: 0.068, grainSize: 1.72, grainClumpMix: 0.64, grainShadowFloor: 0.26,
      grainMorphology: 0.96, spectralProfileIndex: -1,
      toning: "SILVER", baseTint: "CARBON_COOL_INK",
      vignetteStrength: 1.28, grainLumaMode: GRAIN_LUMA_MODE.FULL_RANGE
    },
    {
      id: "STREET400",
      recipeId: "street_400",
      code: "STREET 400",
      filmWeights: [0.180, 0.350, 0.470],
      blackFloor: 0.012, whiteCeil: 0.984, pivotEV: 0.02,
      baseContrast: 1.26, nu: 1.18, eps: 0.0022,
      filmSoftness: 0.12, callierQ: 0.24,
      acutanceAmount: 0.26, acutanceRadius: 2.2,
      halationThresh: 0.90, halationGlow: 0.10, halationRadiusFrac: 0.009,
      grainStrength: 0.044, grainSize: 1.45, grainClumpMix: 0.46, grainShadowFloor: 0.15,
      grainMorphology: 0.82, spectralProfileIndex: -1,
      toning: "SILVER", baseTint: "NEUTRAL",
      vignetteStrength: 0.22, grainLumaMode: GRAIN_LUMA_MODE.MIDTONE_PEAK
    },
    {
      id: "INSTANT640",
      recipeId: "instant_600",
      code: "INSTANT 640",
      filmWeights: [0.260, 0.440, 0.300],
      blackFloor: 0.118, whiteCeil: 0.918, pivotEV: -0.16,
      baseContrast: 1.42, nu: 0.82, eps: 0.0065,
      filmSoftness: 0.44, callierQ: 0.04,
      acutanceAmount: -0.28, acutanceRadius: 2.8,
      halationThresh: 0.58, halationGlow: 0.56, halationRadiusFrac: 0.025,
      grainStrength: 0.016, grainSize: 1.08, grainClumpMix: 0.24, grainShadowFloor: 0.14,
      grainMorphology: 0.28, spectralProfileIndex: -1,
      toning: "SILVER", baseTint: "WARM_CREAM_PAPER",
      vignetteStrength: 0.94, grainLumaMode: GRAIN_LUMA_MODE.MIDTONE_PEAK
    },
    {
      id: "FROST100",
      recipeId: "frost_100",
      code: "FROST 100",
      filmWeights: [0.125, 0.495, 0.380],
      blackFloor: 0.020, whiteCeil: 0.996, pivotEV: -0.28,
      baseContrast: 1.16, nu: 1.68, eps: 0.0032,
      filmSoftness: 0.00, callierQ: 0.20,
      acutanceAmount: 0.44, acutanceRadius: 1.6,
      halationThresh: 1.08, halationGlow: 0.04, halationRadiusFrac: 0.005,
      grainStrength: 0.022, grainSize: 0.88, grainClumpMix: 0.20, grainShadowFloor: 0.16,
      grainMorphology: 0.20, spectralProfileIndex: -1,
      toning: "SILVER", baseTint: "COOL_SILVER_FROST",
      vignetteStrength: 0.08, grainLumaMode: GRAIN_LUMA_MODE.SHADOW_WEIGHTED
    },
    {
      id: "CINE250",
      recipeId: "cine_250",
      code: "CINE 250",
      filmWeights: [0.340, 0.400, 0.260],
      blackFloor: 0.042, whiteCeil: 0.912, pivotEV: 0.04,
      baseContrast: 0.96, nu: 1.36, eps: 0.0038,
      filmSoftness: 0.22, callierQ: 0.22,
      acutanceAmount: 0.10, acutanceRadius: 6.4,
      halationThresh: 0.56, halationGlow: 0.64, halationRadiusFrac: 0.028,
      grainStrength: 0.032, grainSize: 1.28, grainClumpMix: 0.36, grainShadowFloor: 0.12,
      grainMorphology: 0.60, spectralProfileIndex: -1,
      toning: "SELENIUM", baseTint: "CINEMA_TEAL_TUNGSTEN",
      vignetteStrength: 0.38, grainLumaMode: GRAIN_LUMA_MODE.MIDTONE_PEAK
    },
    {
      id: "GRIT3200",
      recipeId: "grit_3200",
      code: "GRIT 3200",
      filmWeights: [0.150, 0.300, 0.550],
      blackFloor: 0.064, whiteCeil: 0.952, pivotEV: 0.14,
      baseContrast: 1.44, nu: 0.84, eps: 0.0056,
      filmSoftness: 0.28, callierQ: 0.22,
      acutanceAmount: -0.08, acutanceRadius: 2.4,
      halationThresh: 0.60, halationGlow: 0.50, halationRadiusFrac: 0.022,
      grainStrength: 0.096, grainSize: 2.45, grainClumpMix: 0.80, grainShadowFloor: 0.34,
      grainMorphology: 0.88, spectralProfileIndex: -1,
      toning: "SILVER", baseTint: "SMOKY_OLIVE_CHARCOAL",
      vignetteStrength: 0.62, grainLumaMode: GRAIN_LUMA_MODE.FULL_RANGE
    },
    {
      id: "INFRA400",
      recipeId: "infra_400",
      code: "INFRA 400",
      filmWeights: [0.820, 0.180, 0.000],
      blackFloor: 0.004, whiteCeil: 0.996, pivotEV: 0.04,
      baseContrast: 1.38, nu: 1.04, eps: 0.0016,
      filmSoftness: 0.16, callierQ: 0.18,
      acutanceAmount: 0.18, acutanceRadius: 2.2,
      halationThresh: 0.54, halationGlow: 0.68, halationRadiusFrac: 0.028,
      grainStrength: 0.046, grainSize: 1.54, grainClumpMix: 0.50, grainShadowFloor: 0.15,
      grainMorphology: 0.76, spectralProfileIndex: -2,
      toning: "SILVER", baseTint: "INFRARED_ROSE_PEARL",
      vignetteStrength: 0.44, grainLumaMode: GRAIN_LUMA_MODE.MIDTONE_PEAK
    }
  ];

  const STOCKS = {};
  for (let i = 0; i < STOCK_LIST.length; i++) {
    const s = STOCK_LIST[i];
    STOCKS[s.id] = s;
    STOCKS[s.recipeId] = s;
    STOCKS[s.code] = s;
  }

  function clamp(v, lo, hi) {
    return v < lo ? lo : (v > hi ? hi : v);
  }

  function smoothstep(edge0, edge1, x) {
    const t = clamp((x - edge0) / Math.max(edge1 - edge0, 1e-5), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  function lerp(a, b, t) {
    return a + (b - a) * t;
  }

  function srgbEOTF(v) {
    const a = Math.abs(v);
    const lin = a <= 0.04045 ? (a / 12.92) : Math.pow((a + 0.055) / 1.055, 2.4);
    return v < 0.0 ? -lin : lin;
  }

  function srgbOETF(lin) {
    const x = Math.max(lin, 0.0);
    return x <= 0.0031308 ? (12.92 * x) : (1.055 * Math.pow(x, 1.0 / 2.4) - 0.055);
  }

  function resolveStock(idOrCode) {
    return STOCKS[idOrCode] || STOCK_LIST[0];
  }

  function resolveFilter(idOrCode) {
    return FILTERS[idOrCode] || FILTERS.UV;
  }

  function emulsionOptics(stock, filter) {
    if (filter.isBlackMist) {
      return {
        acutance: stock.acutanceAmount >= 0.0
          ? stock.acutanceAmount * 0.48
          : Math.max(stock.acutanceAmount - 0.08, -0.45),
        threshold: Math.min(stock.halationThresh, 0.58),
        glow: Math.min(1.55 + stock.halationGlow * 0.62, 2.02),
        radius: Math.max(stock.halationRadiusFrac, 0.042),
        softness: clamp(stock.filmSoftness + 0.18, 0.18, 0.46)
      };
    }
    if (filter.isStarFilter) {
      return {
        acutance: stock.acutanceAmount,
        threshold: Math.max(Math.min(stock.halationThresh, 0.72), 0.68),
        glow: Math.max(stock.halationGlow, 0.24),
        radius: Math.max(stock.halationRadiusFrac, 0.010),
        softness: stock.filmSoftness
      };
    }
    return {
      acutance: stock.acutanceAmount,
      threshold: stock.halationThresh,
      glow: stock.halationGlow,
      radius: stock.halationRadiusFrac,
      softness: stock.filmSoftness
    };
  }

  function mixSpectralWithFilter(linR, linG, linB, stock, filter, maxAutoGain) {
    const gainCap = maxAutoGain !== undefined ? maxAutoGain : MAX_AUTO_GAIN;
    const wR = stock.filmWeights[0] * filter.trans[0];
    const wG = stock.filmWeights[1] * filter.trans[1];
    const wB = stock.filmWeights[2] * filter.trans[2];
    const tau = wR + wG + wB;
    const gain = Math.min(1.0 / Math.max(tau, 1e-4), gainCap);
    return Math.max((linR * wR + linG * wG + linB * wB) * gain, 0.0);
  }

  function emulsionExposure(rgbLin, chromaAvgLin, stock, filter, maxAutoGain) {
    const baseExp = mixSpectralWithFilter(rgbLin[0], rgbLin[1], rgbLin[2], stock, filter, maxAutoGain);
    if (stock.spectralProfileIndex > -1.5) return baseExp;

    const r = rgbLin[0], g = rgbLin[1], b = rgbLin[2];
    const cr = chromaAvgLin[0], cg = chromaAvgLin[1], cb = chromaAvgLin[2];
    const rgbSum = r + g + b + 0.02;
    const skyExcess = Math.max(b - Math.max(r, g * 0.96), 0.0) / rgbSum;
    const skyMask = smoothstep(0.03, 0.28, skyExcess);

    const rec709Luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    const shadowLumaGate = smoothstep(0.028, 0.110, rec709Luma);
    const greenDominance = cg - Math.max(cr * 0.88, cb * 1.08);
    const greenDominanceGate = smoothstep(0.012, 0.065, greenDominance);
    const maxChannel = Math.max(cr, Math.max(cg, cb));
    const relativeGreenness = clamp(greenDominance / (maxChannel + 0.045), 0.0, 1.0);
    const woodMask = shadowLumaGate * greenDominanceGate * smoothstep(0.035, 0.22, relativeGreenness);

    const ft = filter.trans;
    if (ft[0] === 1.0 && ft[1] === 1.0 && ft[2] === 1.0) {
      return (baseExp * lerp(1.0, 0.14, skyMask)) * Math.pow(2.0, woodMask * 1.60 * 1.75);
    }
    const redPurity = ft[0] / Math.max(ft[0] + ft[1] + ft[2], 1e-4);
    const irLongpass = smoothstep(0.34, 0.97, redPurity);
    const irGreenBlock = 1.0 - smoothstep(0.18, 0.32, redPurity);
    const fw = stock.filmWeights;
    const irCarrier = Math.max(r * fw[0] + g * fw[1] + b * fw[2], 0.0);
    const carrierExp = lerp(baseExp, irCarrier, woodMask * irLongpass);
    const skyFloor = 0.14 - 0.11 * irLongpass + 0.22 * irGreenBlock;
    const woodStrength = 1.60 + 0.45 * irLongpass - 1.45 * irGreenBlock;
    return (carrierExp * lerp(1.0, skyFloor, skyMask)) * Math.pow(2.0, woodMask * woodStrength * 1.75);
  }

  function evalHDCurve(linearExposure, stock) {
    const m = 0.4614;
    const contrast = clamp(stock.baseContrast, 0.30, 3.20);
    const nu = clamp(stock.nu, 0.38, 2.20);
    const mPowNu = Math.pow(m, nu);
    const q = (1.0 / mPowNu) - 1.0;
    const B = contrast * (nu / (m * (1.0 - mPowNu))) * 0.215;

    const eps = stock.eps;
    const piv = stock.pivotEV;
    const x0 = Math.log(eps / (0.18 + eps)) / LN2 - piv;
    const r0 = Math.pow(1.0 + q * Math.exp(-B * x0), -1.0 / nu);

    const x = Math.log((Math.max(linearExposure, 0.0) + eps) / (0.18 + eps)) / LN2 - piv;
    const r = Math.pow(1.0 + q * Math.exp(-B * x), -1.0 / nu);

    const yNorm = clamp((r - r0) / Math.max(1.0 - r0, 1e-5), 0.0, 1.0);
    return stock.blackFloor + (stock.whiteCeil - stock.blackFloor) * yNorm;
  }

  function resolveCombinedToning(stock) {
    const tone = PAPER_TONES[stock.toning] || PAPER_TONES.SILVER;
    const base = BASE_TINTS[stock.baseTint] || BASE_TINTS.NEUTRAL;
    return {
      shadow: [tone.shadow[0] * base.shadow[0], tone.shadow[1] * base.shadow[1], tone.shadow[2] * base.shadow[2]],
      mid:    [tone.mid[0] * base.mid[0],       tone.mid[1] * base.mid[1],       tone.mid[2] * base.mid[2]],
      high:   [tone.high[0] * base.high[0],     tone.high[1] * base.high[1],     tone.high[2] * base.high[2]],
      seleniumDmaxBoost: tone.seleniumDmaxBoost
    };
  }

  function applyPaperToningLinear(ySRGB, combinedTone) {
    let yAdj = clamp(ySRGB, 0.0, 1.0);
    if (combinedTone.seleniumDmaxBoost > 0.0) {
      const t = clamp(yAdj / 0.45, 0.0, 1.0);
      const shMask = (1.0 - t) * (1.0 - t);
      yAdj = Math.max(yAdj * (1.0 - combinedTone.seleniumDmaxBoost * shMask), 0.0);
    }
    const yLin = srgbEOTF(yAdj);
    const tLow = smoothstep(0.18, 0.47, yAdj);
    const tHigh = smoothstep(0.47, 0.95, yAdj);
    const rawR = lerp(lerp(combinedTone.shadow[0], combinedTone.mid[0], tLow), combinedTone.high[0], tHigh);
    const rawG = lerp(lerp(combinedTone.shadow[1], combinedTone.mid[1], tLow), combinedTone.high[1], tHigh);
    const rawB = lerp(lerp(combinedTone.shadow[2], combinedTone.mid[2], tLow), combinedTone.high[2], tHigh);
    const spread = Math.max(Math.abs(rawR - rawG), Math.abs(rawB - rawG));
    const blend = smoothstep(0.025, 0.036, spread);
    const mR = lerp(1.0, rawR, blend);
    const mG = lerp(1.0, rawG, blend);
    const mB = lerp(1.0, rawB, blend);
    return [
      clamp(yLin * mR, 0.0, 1.0),
      clamp(yLin * mG, 0.0, 1.0),
      clamp(yLin * mB, 0.0, 1.0)
    ];
  }

  function applyPaperToning(ySRGB, stock) {
    const lin = applyPaperToningLinear(ySRGB, resolveCombinedToning(stock));
    return [srgbOETF(lin[0]), srgbOETF(lin[1]), srgbOETF(lin[2])];
  }

  /* =========================================================================
   * WebGL2 3-Pass Photochemical Silver-Halide Pipeline (GLSL ES 3.00)
   * ========================================================================= */
  const VERT_SRC = `#version 300 es
layout(location = 0) in vec2 aPosition;
uniform vec2 uCoverScale;
out vec2 vUv;
out vec2 vTexCoord;
void main() {
  gl_Position = vec4(aPosition, 0.0, 1.0);
  vUv = aPosition * 0.5 + 0.5;
  vTexCoord = 0.5 + (vUv - 0.5) * uCoverScale;
}
`;

  const BYPASS_FRAG_SRC = `#version 300 es
precision highp float;
uniform sampler2D uTexture;
in vec2 vTexCoord;
out vec4 fragColor;
void main() {
  fragColor = vec4(texture(uTexture, clamp(vTexCoord, vec2(0.0), vec2(1.0))).rgb, 1.0);
}
`;

  const BASE_FRAG_SRC = `#version 300 es
precision highp float;
uniform sampler2D uTexture;
uniform vec4 uFilmWeightsAndGain;
uniform vec4 uFilterTrans;
uniform vec4 uSpectralTileAndTau;
uniform vec4 uHdCore;
uniform vec4 uHdCurveAndHal;
uniform vec4 uInputUvBounds;
uniform vec4 uInputSampling;

in vec2 vTexCoord;
out vec4 fragColor;

vec3 srgbEOTF3(vec3 v) {
  vec3 a = abs(v);
  vec3 lo = a / 12.92;
  vec3 hi = pow((a + 0.055) / 1.055, vec3(2.4));
  return sign(v) * mix(hi, lo, lessThanEqual(a, vec3(0.04045)));
}

float evalHDCurveRaw(float L_lin, float blackFloor, float whiteCeil, float pivotEV, float contrast, float nu, float eps) {
  const float m = 0.4614;
  float mPowNu = pow(m, nu);
  float q = (1.0 / mPowNu) - 1.0;
  float B = contrast * (nu / (m * (1.0 - mPowNu))) * 0.215;

  float x0 = log2(eps / (0.18 + eps)) - pivotEV;
  float r0 = pow(1.0 + q * exp(-B * x0), -1.0 / nu);

  float x = log2((max(L_lin, 0.0) + eps) / (0.18 + eps)) - pivotEV;
  float r = pow(1.0 + q * exp(-B * x), -1.0 / nu);

  float yNorm = clamp((r - r0) / max(1.0 - r0, 1e-5), 0.0, 1.0);
  return blackFloor + (whiteCeil - blackFloor) * yNorm;
}

vec3 sampleInputLinear(vec2 uv) {
  vec2 clampedUv = clamp(uv, uInputUvBounds.xy, uInputUvBounds.zw);
  return max(srgbEOTF3(texture(uTexture, clampedUv).rgb), vec3(0.0));
}

float emulsionExposure(vec3 rgbLin, vec3 chromaAvgLin, bool infra) {
  vec3 wRaw = uFilmWeightsAndGain.xyz * uFilterTrans.xyz;
  float tau = wRaw.r + wRaw.g + wRaw.b;
  float gain = min(1.0 / max(tau, 1e-4), uFilmWeightsAndGain.w);
  float baseExposureLin = max(dot(rgbLin, wRaw) * gain, 0.0);

  if (!infra) return baseExposureLin;

  float rgbSum = rgbLin.r + rgbLin.g + rgbLin.b + 0.02;
  float skyExcess = max(rgbLin.b - max(rgbLin.r, rgbLin.g * 0.96), 0.0) / rgbSum;
  float skyMask = smoothstep(0.03, 0.28, skyExcess);

  float rec709Luma = dot(rgbLin, vec3(0.2126, 0.7152, 0.0722));
  float shadowLumaGate = smoothstep(0.028, 0.110, rec709Luma);
  float greenDominance = chromaAvgLin.g - max(chromaAvgLin.r * 0.88, chromaAvgLin.b * 1.08);
  float greenDominanceGate = smoothstep(0.012, 0.065, greenDominance);
  float maxChannel = max(chromaAvgLin.r, max(chromaAvgLin.g, chromaAvgLin.b));
  float relativeGreenness = clamp(greenDominance / (maxChannel + 0.045), 0.0, 1.0);
  float woodMask = shadowLumaGate * greenDominanceGate * smoothstep(0.035, 0.22, relativeGreenness);

  vec3 filmWeights = uFilmWeightsAndGain.xyz;
  vec3 filterTrans = uFilterTrans.xyz;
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
  vec3 rgbLin = sampleInputLinear(vTexCoord);
  bool infra = uSpectralTileAndTau.x < -1.5;
  bool wantsHalation = uInputSampling.w > 0.5;
  vec3 north = rgbLin;
  vec3 south = rgbLin;
  vec3 east = rgbLin;
  vec3 west = rgbLin;
  vec3 chromaAvgLin = rgbLin;

  if (infra || wantsHalation) {
    vec2 dx = vec2(uInputSampling.x, 0.0);
    vec2 dy = vec2(0.0, uInputSampling.y);
    north = sampleInputLinear(vTexCoord + dy);
    south = sampleInputLinear(vTexCoord - dy);
    east  = sampleInputLinear(vTexCoord + dx);
    west  = sampleInputLinear(vTexCoord - dx);
    if (infra) {
      chromaAvgLin = rgbLin * 0.5 + (north + south + east + west) * 0.125;
    }
  }

  float L_lin = emulsionExposure(rgbLin, chromaAvgLin, infra);
  float blackFloor = uHdCore.x;
  float whiteCeil  = uHdCore.y;
  float pivotEV    = uHdCore.z;
  float contrast   = clamp(uHdCore.w, 0.30, 3.20);
  float nu         = clamp(uHdCurveAndHal.x, 0.38, 2.20);
  float eps        = uHdCurveAndHal.y;

  float y   = evalHDCurveRaw(L_lin, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
  float yHi = evalHDCurveRaw(L_lin * 1.1892071, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
  float yLo = evalHDCurveRaw(L_lin * 0.8408964, blackFloor, whiteCeil, pivotEV, contrast, nu, eps);
  float dYdEV = clamp((yHi - yLo) * 2.0, 0.0, 1.0);

  float halEnergy = 0.0;
  if (wantsHalation) {
    float neighborMax = max(
      max(emulsionExposure(north, chromaAvgLin, infra),
          emulsionExposure(south, chromaAvgLin, infra)),
      max(emulsionExposure(east, chromaAvgLin, infra),
          emulsionExposure(west, chromaAvgLin, infra))
    );
    float halationExposure = min(L_lin, neighborMax * 1.25 + 0.01);
    float halThresh = uHdCurveAndHal.z;
    halEnergy = smoothstep(halThresh, halThresh + 0.35, halationExposure);
  }

  fragColor = vec4(y, halEnergy, dYdEV, 1.0);
}
`;

  const BLUR_FRAG_SRC = `#version 300 es
precision highp float;
uniform sampler2D uSrcTex;
uniform vec2 uTexelStep;
uniform float uUseGreenChannel;

in vec2 vUv;
out vec4 fragColor;

void main() {
  const float w0 = 0.22702703;
  const float w1 = 0.19459459;
  const float w2 = 0.12162162;
  const float w3 = 0.05405405;
  const float w4 = 0.01621622;
  vec4 c0 = texture(uSrcTex, vUv);
  float acc = ((uUseGreenChannel > 0.5) ? c0.g : c0.r) * w0;

  vec2 o1 = uTexelStep;
  vec2 o2 = uTexelStep * 2.0;
  vec2 o3 = uTexelStep * 3.0;
  vec2 o4 = uTexelStep * 4.0;

  vec4 p1 = texture(uSrcTex, clamp(vUv + o1, vec2(0.0), vec2(1.0)));
  vec4 m1 = texture(uSrcTex, clamp(vUv - o1, vec2(0.0), vec2(1.0)));
  vec4 p2 = texture(uSrcTex, clamp(vUv + o2, vec2(0.0), vec2(1.0)));
  vec4 m2 = texture(uSrcTex, clamp(vUv - o2, vec2(0.0), vec2(1.0)));
  vec4 p3 = texture(uSrcTex, clamp(vUv + o3, vec2(0.0), vec2(1.0)));
  vec4 m3 = texture(uSrcTex, clamp(vUv - o3, vec2(0.0), vec2(1.0)));
  vec4 p4 = texture(uSrcTex, clamp(vUv + o4, vec2(0.0), vec2(1.0)));
  vec4 m4 = texture(uSrcTex, clamp(vUv - o4, vec2(0.0), vec2(1.0)));

  if (uUseGreenChannel > 0.5) {
    acc += (p1.g + m1.g) * w1 + (p2.g + m2.g) * w2 + (p3.g + m3.g) * w3 + (p4.g + m4.g) * w4;
  } else {
    acc += (p1.r + m1.r) * w1 + (p2.r + m2.r) * w2 + (p3.r + m3.r) * w3 + (p4.r + m4.r) * w4;
  }
  fragColor = vec4(acc, 0.0, 0.0, 1.0);
}
`;

  const COMPOSITE_FRAG_SRC = `#version 300 es
precision highp float;

uniform sampler2D uBaseTex;
uniform sampler2D uHalNarrowTex;
uniform sampler2D uHalWideTex;

uniform vec4 uAcutanceAndHal;
uniform vec4 uGrainParams;
uniform vec4 uGrainSeedAndVignette;
uniform vec4 uImageAndViewSize;
uniform vec4 uToneShadowAndDmax;
uniform vec4 uToneMid;
uniform vec4 uToneHigh;
uniform vec4 uEmulsionCraft;
uniform vec4 uSpectralTileAndTau;

in vec2 vUv;
out vec4 fragColor;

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

float evalOrganicSilverGrain(vec2 filmCoord, float filmUnitsPerPx, float fineScale, float clumpMix, float seed, float localTone, float morphology) {
  vec2 offFine   = fract(vec2(seed * 0.75487766, seed * 0.56984029)) * 211.0;
  vec2 offClump  = fract(vec2(seed * 0.41321973 + 0.37, seed * 0.83928675 + 0.19)) * 211.0;
  vec2 offWarp   = fract(vec2(seed * 0.61803399 + 0.53, seed * 0.27182818 + 0.71)) * 211.0;
  vec2 offMottle = fract(vec2(seed * 0.31415926 + 0.11, seed * 0.91827364 + 0.63)) * 211.0;

  float fineUnit = max(fineScale, 0.65);
  mat2 rotFine = mat2(0.9438, 0.3305, -0.3305, 0.9438);
  float nFineRaw = simplexUnit2D(rotFine * (filmCoord / fineUnit) + offFine);
  float fineAA = 1.0 - smoothstep(0.55, 2.4, filmUnitsPerPx / fineUnit);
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

  float tabularShape = tanh(combined * 0.82) * 1.24;
  float cubicShape = sign(combined) * pow(max(abs(combined), 1e-4), 0.84) * 1.06;
  float shaped = mix(tabularShape, cubicShape, m);
  float mottleWeight = mix(0.09, 0.16, m);
  return shaped * 0.94 + nMottle * mottleWeight;
}

vec2 computeNegativeUv(vec2 uv, vec2 imageSize, vec2 viewSize) {
  float imgAspect  = max(imageSize.x / max(imageSize.y, 1.0), 0.001);
  float viewAspect = max(viewSize.x / max(viewSize.y, 1.0), 0.001);
  vec2 c = uv - 0.5;
  if (viewAspect > imgAspect) {
    c.y *= imgAspect / viewAspect;
  } else {
    c.x *= viewAspect / imgAspect;
  }
  return c + 0.5;
}

void main() {
  vec2 imageSize = max(uImageAndViewSize.xy, vec2(1.0));
  vec2 viewSize  = max(uImageAndViewSize.zw, vec2(1.0));
  float shortEdge = min(viewSize.x, viewSize.y);

  // Compute negative physical coordinates and screen-space derivative unconditionally outside branches
  vec2 photoUv = computeNegativeUv(vUv, imageSize, viewSize);
  float imgAspect = max(imageSize.x / max(imageSize.y, 1.0), 0.001);
  vec2 filmSpan = (imgAspect >= 1.0)
    ? vec2(1800.0 * imgAspect, 1800.0)
    : vec2(1800.0, 1800.0 / imgAspect);
  vec2 filmCoord = photoUv * filmSpan;
  vec2 fw = fwidth(filmCoord);
  float filmUnitsPerPx = max(length(fw) * 0.7071, 0.20);

  vec4 baseSample = texture(uBaseTex, vUv);
  float y = baseSample.r;
  float localSlope = baseSample.b;

  float dog = 0.0;
  float acutance = uAcutanceAndHal.x;
  float filmSoftness = clamp(uEmulsionCraft.x, 0.0, 0.46);
  float callierQ = clamp(uEmulsionCraft.y, 0.0, 0.38);

  if (abs(acutance) > 0.005 || filmSoftness > 0.005 || callierQ > 0.005) {
    float radiusPx = max(uAcutanceAndHal.y * (shortEdge / 3000.0), 0.75);
    vec2 texel = radiusPx / viewSize;
    float mtfRadiusPx = max(uGrainParams.y * (shortEdge / 2600.0), 0.85);
    vec2 mtfTexel = mtfRadiusPx / viewSize;

    const vec2 innerDirs[4] = vec2[4](
      vec2( 0.52,  0.00), vec2(-0.52,  0.00),
      vec2( 0.00,  0.52), vec2( 0.00, -0.52)
    );
    const vec2 outerDirs[8] = vec2[8](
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

    for (int i = 0; i < 4; i++) {
      vec4 s = texture(uBaseTex, clamp(vUv + innerDirs[i] * texel, vec2(0.0), vec2(1.0)));
      blurSum += s.r * 0.11;
      wTotal += 0.11;

      vec4 sm = texture(uBaseTex, clamp(vUv + outerDirs[i] * mtfTexel, vec2(0.0), vec2(1.0)));
      float smLin = srgbEOTF1(sm.r);
      nMinLin = min(nMinLin, smLin);
      nMaxLin = max(nMaxLin, smLin);
      float bw = exp(-abs(smLin - yLin0) * 6.5) * 0.17;
      mtfLinSum += smLin * bw;
      mtfWTotal += bw;
    }
    for (int i = 0; i < 8; i++) {
      vec4 s = texture(uBaseTex, clamp(vUv + outerDirs[i] * texel, vec2(0.0), vec2(1.0)));
      blurSum += s.r * 0.0425;
      wTotal += 0.0425;
    }
    if (filmSoftness > 0.005) {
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
    float softDetail = 0.115 * tanh(dog / 0.115);
    y = clamp(y + softDetail * totalMicroContrast * smoothstep(0.03, 0.16, y), 0.0, 1.0);
  }

  // Stage 4: Dual-Radius Exponential Halation & Black-Mist Optical Bloom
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

  // Stage 4b: Physical 4-Point Cross-Screen Diffraction Star Filter (ST)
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
      float s1 = texture(uHalNarrowTex, clamp(vUv + ax1 * d, vec2(0.0), vec2(1.0))).r;
      float s2 = texture(uHalNarrowTex, clamp(vUv - ax1 * d, vec2(0.0), vec2(1.0))).r;
      float s3 = texture(uHalNarrowTex, clamp(vUv + ax2 * d, vec2(0.0), vec2(1.0))).r;
      float s4 = texture(uHalNarrowTex, clamp(vUv - ax2 * d, vec2(0.0), vec2(1.0))).r;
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

  // Stage 5: Negative-Locked Organic Silver-Halide Grain
  float effGrainStrength = uGrainParams.x;
  if (effGrainStrength > 0.0005) {
    float yc = clamp(y, 1e-4, 1.0 - 1e-4);
    float bell = 5.238 * pow(yc, 1.356) * pow(1.0 - yc, 1.060);
    float slopeFactor = clamp(localSlope / 0.21, 0.0, 1.55);
    float shTerm = uGrainParams.w * pow(1.0 - yc, 2.5);
    float photoTransfer = 0.55 * bell + 0.45 * slopeFactor;
    float weight = clamp(shTerm + (1.0 - shTerm) * photoTransfer, 0.0, 1.38);

    float grainLumaMode = uEmulsionCraft.w;
    if (grainLumaMode > 0.5 && grainLumaMode < 1.5) {
      float hiQuiet = 1.0 - 0.86 * smoothstep(0.54, 0.92, yc);
      float shLift  = 1.0 + 0.34 * smoothstep(0.56, 0.12, yc);
      weight = clamp(weight * hiQuiet * shLift, 0.04, 1.45);
    } else if (grainLumaMode >= 1.5) {
      weight = clamp(mix(weight, 0.94, 0.58), 0.28, 1.45);
    }

    float grainNoise = evalOrganicSilverGrain(
      filmCoord, filmUnitsPerPx, uGrainParams.y, uGrainParams.z,
      uGrainSeedAndVignette.x, yc, uEmulsionCraft.z
    );
    float callierGrainBite = 1.0 + callierQ * 0.35 * exp(-pow((yc - 0.42) / 0.28, 2.0));
    float edgeCoupling = 1.0 + 0.16 * clamp(abs(dog) * 4.5, 0.0, 1.0);
    y = clamp(y + grainNoise * effGrainStrength * weight * edgeCoupling * callierGrainBite, 0.0, 1.0);
  }

  // Stage 6: 3-Zone Darkroom Paper Toning + StockBaseTint + Neutrality Deadband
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

  float chromaSpread = max(abs(mult.r - mult.g), abs(mult.b - mult.g));
  float tintBlend = smoothstep(0.025, 0.036, chromaSpread);
  vec3 effMult = mix(vec3(1.0), mult, tintBlend);
  vec3 outLin = clamp(vec3(yLin) * effMult, 0.0, 1.0);

  vec2 centered = vUv - 0.5;
  float r2 = dot(centered, centered);
  float vStr = max(uGrainSeedAndVignette.y, 0.0);
  float vig = (vStr <= 0.35)
    ? clamp(1.0 - r2 * vStr, 0.78, 1.0)
    : clamp(pow(max(1.0 - r2 * min(vStr, 1.45), 0.12), 1.08), 0.24, 1.0);
  outLin *= vig;

  vec3 outSRGB = srgbOETF3(outLin);

  // TPDF 8-bit anti-banding dithering
  vec2 pxCoord = vUv * viewSize;
  float r1 = fract(sin(dot(pxCoord, vec2(12.9898, 78.233)) + uGrainSeedAndVignette.x) * 43758.5453);
  float r2d = fract(sin(dot(pxCoord + vec2(17.3, 29.1), vec2(39.346, 11.135)) + uGrainSeedAndVignette.x) * 23421.631);
  float tpdf = (r1 + r2d - 1.0) * (0.5 / 255.0);
  outSRGB = clamp(outSRGB + vec3(tpdf), 0.0, 1.0);

  fragColor = vec4(outSRGB, 1.0);
}
`;

  function compileShader(gl, type, source) {
    const sh = gl.createShader(type);
    gl.shaderSource(sh, source);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
      const info = gl.getShaderInfoLog(sh) || "shader compile failed";
      gl.deleteShader(sh);
      throw new Error(info);
    }
    return sh;
  }

  function linkProgram(gl, vsSrc, fsSrc) {
    const vs = compileShader(gl, gl.VERTEX_SHADER, vsSrc);
    const fs = compileShader(gl, gl.FRAGMENT_SHADER, fsSrc);
    const prog = gl.createProgram();
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    gl.deleteShader(vs);
    gl.deleteShader(fs);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      const info = gl.getProgramInfoLog(prog) || "program link failed";
      gl.deleteProgram(prog);
      throw new Error(info);
    }
    return prog;
  }

  class WebGL2DarkroomPipeline {
    constructor() {
      this.masterCanvas = typeof document !== "undefined" ? document.createElement("canvas") : null;
      this.gl = null;
      this.ready = false;
      this.useFloatFbo = false;
      this.srcTextures = new Map();
      this.scratch = { w: 0, h: 0, base: null, q1: null, narrow: null, e1: null, wide: null };

      if (!this.masterCanvas) return;
      this.masterCanvas.addEventListener("webglcontextlost", (e) => {
        e.preventDefault();
        this.ready = false;
        this.srcTextures.clear();
        this.scratch = { w: 0, h: 0, base: null, q1: null, narrow: null, e1: null, wide: null };
      });
      this.masterCanvas.addEventListener("webglcontextrestored", () => {
        this._initGL();
      });
      this._initGL();
    }

    _initGL() {
      try {
        const gl = this.masterCanvas.getContext("webgl2", {
          alpha: false,
          antialias: false,
          depth: false,
          stencil: false,
          premultipliedAlpha: false,
          preserveDrawingBuffer: true
        });
        if (!gl) return;
        this.gl = gl;

        const extFloat = gl.getExtension("EXT_color_buffer_float");
        const extHalf = gl.getExtension("EXT_color_buffer_half_float");
        gl.getExtension("OES_texture_float_linear");
        this.useFloatFbo = Boolean(extFloat || extHalf) && this._probeHalfFloatFbo(gl);

        this.progBypass = linkProgram(gl, VERT_SRC, BYPASS_FRAG_SRC);
        this.progBase   = linkProgram(gl, VERT_SRC, BASE_FRAG_SRC);
        this.progBlur   = linkProgram(gl, VERT_SRC, BLUR_FRAG_SRC);
        this.progComp   = linkProgram(gl, VERT_SRC, COMPOSITE_FRAG_SRC);

        this.vao = gl.createVertexArray();
        gl.bindVertexArray(this.vao);
        const vbo = gl.createBuffer();
        gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
        gl.bufferData(
          gl.ARRAY_BUFFER,
          new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]),
          gl.STATIC_DRAW
        );
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
        gl.bindVertexArray(null);

        this.ready = true;
      } catch (_) {
        this.ready = false;
      }
    }

    _probeHalfFloatFbo(gl) {
      const tex = gl.createTexture();
      const fbo = gl.createFramebuffer();
      gl.bindTexture(gl.TEXTURE_2D, tex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, 4, 4, 0, gl.RGBA, gl.HALF_FLOAT, null);
      gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
      const ok = gl.checkFramebufferStatus(gl.FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE;
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.deleteFramebuffer(fbo);
      gl.deleteTexture(tex);
      return ok;
    }

    _createRenderTarget(w, h, singleChannel) {
      const gl = this.gl;
      const tex = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, tex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);

      if (this.useFloatFbo) {
        if (singleChannel) {
          gl.texImage2D(gl.TEXTURE_2D, 0, gl.R16F, w, h, 0, gl.RED, gl.HALF_FLOAT, null);
        } else {
          gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, null);
        }
      } else {
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
      }

      const fbo = gl.createFramebuffer();
      gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
      const status = gl.checkFramebufferStatus(gl.FRAMEBUFFER);
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);

      if (status !== gl.FRAMEBUFFER_COMPLETE && this.useFloatFbo) {
        gl.deleteFramebuffer(fbo);
        gl.deleteTexture(tex);
        this.useFloatFbo = false;
        return this._createRenderTarget(w, h, false);
      }
      return { tex, fbo, w, h };
    }

    _deleteRT(rt) {
      if (!rt || !this.gl) return;
      this.gl.deleteFramebuffer(rt.fbo);
      this.gl.deleteTexture(rt.tex);
    }

    _ensureScratch(w, h) {
      const safeW = Math.max(w, 4);
      const safeH = Math.max(h, 4);
      if (this.scratch.w === safeW && this.scratch.h === safeH && this.scratch.base) {
        return;
      }
      this._deleteRT(this.scratch.base);
      this._deleteRT(this.scratch.q1);
      this._deleteRT(this.scratch.narrow);
      this._deleteRT(this.scratch.e1);
      this._deleteRT(this.scratch.wide);

      const qW = Math.max(Math.floor(safeW / 4), 2);
      const qH = Math.max(Math.floor(safeH / 4), 2);
      const eW = Math.max(Math.floor(safeW / 8), 2);
      const eH = Math.max(Math.floor(safeH / 8), 2);

      this.scratch = {
        w: safeW,
        h: safeH,
        base:   this._createRenderTarget(safeW, safeH, false),
        q1:     this._createRenderTarget(qW, qH, true),
        narrow: this._createRenderTarget(qW, qH, true),
        e1:     this._createRenderTarget(eW, eH, true),
        wide:   this._createRenderTarget(eW, eH, true)
      };
    }

    _getSourceTexture(key, img) {
      const existing = this.srcTextures.get(key);
      if (existing) return existing;
      const gl = this.gl;
      const tex = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, tex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      const entry = {
        tex,
        w: img.naturalWidth || img.width,
        h: img.naturalHeight || img.height
      };
      this.srcTextures.set(key, entry);
      return entry;
    }

    renderToMaster(sourceKey, img, outW, outH, stock, filter, bypassRaw) {
      if (!this.ready || !this.gl) return false;
      const gl = this.gl;
      if (this.masterCanvas.width !== outW || this.masterCanvas.height !== outH) {
        this.masterCanvas.width = outW;
        this.masterCanvas.height = outH;
      }

      const src = this._getSourceTexture(sourceKey, img);
      const imgAspect = Math.max(src.w / Math.max(src.h, 1), 0.001);
      const viewAspect = Math.max(outW / Math.max(outH, 1), 0.001);
      const coverScaleX = viewAspect > imgAspect ? 1.0 : (viewAspect / imgAspect);
      const coverScaleY = viewAspect > imgAspect ? (imgAspect / viewAspect) : 1.0;

      gl.bindVertexArray(this.vao);
      gl.disable(gl.BLEND);
      gl.disable(gl.DEPTH_TEST);

      if (bypassRaw) {
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.viewport(0, 0, outW, outH);
        gl.useProgram(this.progBypass);
        gl.uniform2f(gl.getUniformLocation(this.progBypass, "uCoverScale"), coverScaleX, coverScaleY);
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, src.tex);
        gl.uniform1i(gl.getUniformLocation(this.progBypass, "uTexture"), 0);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        gl.bindVertexArray(null);
        return true;
      }

      this._ensureScratch(outW, outH);
      const optics = emulsionOptics(stock, filter);
      const halationActive = optics.glow > 0.001 || filter.isStarFilter;
      const combinedTone = resolveCombinedToning(stock);

      // PASS 1: Base Sensitometry & Halation Extract
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.scratch.base.fbo);
      gl.viewport(0, 0, outW, outH);
      gl.useProgram(this.progBase);
      gl.uniform2f(gl.getUniformLocation(this.progBase, "uCoverScale"), coverScaleX, coverScaleY);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, src.tex);
      gl.uniform1i(gl.getUniformLocation(this.progBase, "uTexture"), 0);

      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uFilmWeightsAndGain"),
        stock.filmWeights[0], stock.filmWeights[1], stock.filmWeights[2], MAX_AUTO_GAIN
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uFilterTrans"),
        filter.trans[0], filter.trans[1], filter.trans[2], 0.0
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uSpectralTileAndTau"),
        stock.spectralProfileIndex, filter.spectralRow, 1.0, 0.0
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uHdCore"),
        stock.blackFloor, stock.whiteCeil, stock.pivotEV, stock.baseContrast
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uHdCurveAndHal"),
        stock.nu, stock.eps, optics.threshold, 0.0
      );
      const halfU = 0.5 / Math.max(src.w, 1);
      const halfV = 0.5 / Math.max(src.h, 1);
      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uInputUvBounds"),
        halfU, halfV, 1.0 - halfU, 1.0 - halfV
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progBase, "uInputSampling"),
        1.0 / Math.max(src.w, 1), 1.0 / Math.max(src.h, 1), 0.0, halationActive ? 1.0 : 0.0
      );
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);

      // PASS 2: Dual-Radius Separable Gaussian Halation Pyramid (1/4 narrow + 1/8 wide + Black-Mist cascades)
      if (halationActive) {
        const shortEdge = Math.min(outW, outH);
        const sigma1Px = Math.max(optics.radius * shortEdge, 1.5);
        const narrowCap = filter.isStarFilter ? 2.2 : 5.5;
        const narrowStepPx = Math.min(sigma1Px / 2.2, narrowCap);
        const narrowStepX = narrowStepPx / outW;
        const narrowStepY = narrowStepPx / outH;
        const wideStepPx = Math.min((sigma1Px * 2.5) / 2.2, 13.0);
        const wideStepX = wideStepPx / outW;
        const wideStepY = wideStepPx / outH;

        gl.useProgram(this.progBlur);
        gl.uniform2f(gl.getUniformLocation(this.progBlur, "uCoverScale"), 1.0, 1.0);
        gl.uniform1i(gl.getUniformLocation(this.progBlur, "uSrcTex"), 0);
        const locStep = gl.getUniformLocation(this.progBlur, "uTexelStep");
        const locGreen = gl.getUniformLocation(this.progBlur, "uUseGreenChannel");

        const runBlur = (srcTex, dstRT, stepX, stepY, useGreen) => {
          gl.bindFramebuffer(gl.FRAMEBUFFER, dstRT.fbo);
          gl.viewport(0, 0, dstRT.w, dstRT.h);
          gl.activeTexture(gl.TEXTURE0);
          gl.bindTexture(gl.TEXTURE_2D, srcTex);
          gl.uniform2f(locStep, stepX, stepY);
          gl.uniform1f(locGreen, useGreen ? 1.0 : 0.0);
          gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        };

        runBlur(this.scratch.base.tex,   this.scratch.q1,     narrowStepX, 0.0, true);
        runBlur(this.scratch.q1.tex,     this.scratch.narrow, 0.0, narrowStepY, false);
        runBlur(this.scratch.narrow.tex, this.scratch.e1,     wideStepX, 0.0, false);
        runBlur(this.scratch.e1.tex,     this.scratch.wide,   0.0, wideStepY, false);

        if (optics.radius > 0.020) {
          const scale = clamp(optics.radius / 0.020, 1.0, 2.8);
          const passes = optics.radius > 0.044 ? 4 : (optics.radius > 0.032 ? 3 : 2);
          for (let pIdx = 0; pIdx < passes; pIdx++) {
            const mult = (1.15 + pIdx * 0.28) * Math.min(1.0 + (scale - 1.0) * 0.25, 1.45);
            runBlur(this.scratch.wide.tex, this.scratch.e1,   wideStepX * mult, 0.0, false);
            runBlur(this.scratch.e1.tex,   this.scratch.wide, 0.0, wideStepY * mult, false);
          }
        }
      }

      // PASS 3: Composite (MTF/DoG/Callier -> Halation -> Star -> Simplex Silver Grain -> 3-Zone Toning)
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.viewport(0, 0, outW, outH);
      gl.useProgram(this.progComp);
      gl.uniform2f(gl.getUniformLocation(this.progComp, "uCoverScale"), 1.0, 1.0);

      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, this.scratch.base.tex);
      gl.uniform1i(gl.getUniformLocation(this.progComp, "uBaseTex"), 0);

      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D, this.scratch.narrow.tex);
      gl.uniform1i(gl.getUniformLocation(this.progComp, "uHalNarrowTex"), 1);

      gl.activeTexture(gl.TEXTURE2);
      gl.bindTexture(gl.TEXTURE_2D, this.scratch.wide.tex);
      gl.uniform1i(gl.getUniformLocation(this.progComp, "uHalWideTex"), 2);

      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uAcutanceAndHal"),
        optics.acutance, stock.acutanceRadius, optics.glow, halationActive ? 1.0 : 0.0
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uGrainParams"),
        stock.grainStrength, stock.grainSize, stock.grainClumpMix, stock.grainShadowFloor
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uGrainSeedAndVignette"),
        DEFAULT_GRAIN_SEED, stock.vignetteStrength, 0.0, 0.0
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uImageAndViewSize"),
        src.w, src.h, outW, outH
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uToneShadowAndDmax"),
        combinedTone.shadow[0], combinedTone.shadow[1], combinedTone.shadow[2], combinedTone.seleniumDmaxBoost
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uToneMid"),
        combinedTone.mid[0], combinedTone.mid[1], combinedTone.mid[2], 0.0
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uToneHigh"),
        combinedTone.high[0], combinedTone.high[1], combinedTone.high[2], 0.0
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uEmulsionCraft"),
        optics.softness, stock.callierQ, stock.grainMorphology, stock.grainLumaMode
      );
      gl.uniform4f(
        gl.getUniformLocation(this.progComp, "uSpectralTileAndTau"),
        stock.spectralProfileIndex, filter.spectralRow, 1.0, 0.0
      );

      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      gl.bindVertexArray(null);
      return true;
    }
  }

  /* =========================================================================
   * Deterministic Canvas2D Sensitometry Fallback (when WebGL2 is disabled)
   * ========================================================================= */
  const EOTF_LUT = new Float32Array(256);
  for (let i = 0; i < 256; i++) {
    EOTF_LUT[i] = srgbEOTF(i / 255.0);
  }

  function renderCanvas2DFallback(targetCanvas, img, outW, outH, stock, filter, bypassRaw) {
    if (targetCanvas.width !== outW || targetCanvas.height !== outH) {
      targetCanvas.width = outW;
      targetCanvas.height = outH;
    }
    const ctx = targetCanvas.getContext("2d", { willReadFrequently: true });
    if (!ctx) return;

    const srcW = img.naturalWidth || img.width;
    const srcH = img.naturalHeight || img.height;
    const srcRatio = srcW / Math.max(srcH, 1);
    const dstRatio = outW / Math.max(outH, 1);
    let sx = 0, sy = 0, sw = srcW, sh = srcH;
    if (srcRatio > dstRatio) {
      sw = srcH * dstRatio;
      sx = (srcW - sw) * 0.5;
    } else {
      sh = srcW / dstRatio;
      sy = (srcH - sh) * 0.5;
    }

    ctx.drawImage(img, sx, sy, sw, sh, 0, 0, outW, outH);
    if (bypassRaw) return;

    const imgData = ctx.getImageData(0, 0, outW, outH);
    const d = imgData.data;
    const combinedTone = resolveCombinedToning(stock);
    const vStr = Math.max(stock.vignetteStrength, 0.0);
    const gStr = stock.grainStrength;
    const lumaMode = stock.grainLumaMode;
    let rng = 0x1A47F117;

    for (let py = 0; py < outH; py++) {
      const cy = (py + 0.5) / outH - 0.5;
      const cy2 = cy * cy;
      for (let px = 0; px < outW; px++) {
        const idx = (py * outW + px) * 4;
        const rLin = EOTF_LUT[d[idx]];
        const gLin = EOTF_LUT[d[idx + 1]];
        const bLin = EOTF_LUT[d[idx + 2]];
        const rgb = [rLin, gLin, bLin];

        const expLin = emulsionExposure(rgb, rgb, stock, filter, MAX_AUTO_GAIN);
        let y = evalHDCurve(expLin, stock);

        if (gStr > 0.0005) {
          const yc = clamp(y, 1e-4, 0.9999);
          const bell = 5.238 * Math.pow(yc, 1.356) * Math.pow(1.0 - yc, 1.060);
          const shTerm = stock.grainShadowFloor * Math.pow(1.0 - yc, 2.5);
          let weight = clamp(shTerm + (1.0 - shTerm) * (0.72 * bell + 0.28), 0.0, 1.38);
          if (lumaMode > 0.5 && lumaMode < 1.5) {
            const hiQuiet = 1.0 - 0.86 * smoothstep(0.54, 0.92, yc);
            const shLift = 1.0 + 0.34 * smoothstep(0.56, 0.12, yc);
            weight = clamp(weight * hiQuiet * shLift, 0.04, 1.45);
          } else if (lumaMode >= 1.5) {
            weight = clamp(lerp(weight, 0.94, 0.58), 0.28, 1.45);
          }
          rng = (Math.imul(rng, 1664525) + 1013904223) | 0;
          const u1 = ((rng >>> 8) & 0xffff) / 65535.0;
          rng = (Math.imul(rng, 1664525) + 1013904223) | 0;
          const u2 = ((rng >>> 8) & 0xffff) / 65535.0;
          const triNoise = (u1 + u2 - 1.0) * 1.42;
          y = clamp(y + triNoise * gStr * weight, 0.0, 1.0);
        }

        const outLin = applyPaperToningLinear(y, combinedTone);
        const cx = (px + 0.5) / outW - 0.5;
        const r2 = cx * cx + cy2;
        const vig = vStr <= 0.35
          ? clamp(1.0 - r2 * vStr, 0.78, 1.0)
          : clamp(Math.pow(Math.max(1.0 - r2 * Math.min(vStr, 1.45), 0.12), 1.08), 0.24, 1.0);

        d[idx]     = clamp(Math.round(srgbOETF(outLin[0] * vig) * 255.0), 0, 255);
        d[idx + 1] = clamp(Math.round(srgbOETF(outLin[1] * vig) * 255.0), 0, 255);
        d[idx + 2] = clamp(Math.round(srgbOETF(outLin[2] * vig) * 255.0), 0, 255);
        d[idx + 3] = 255;
      }
    }
    ctx.putImageData(imgData, 0, 0);
  }

  /* =========================================================================
   * High-Level Image Cache & Canvas / Plate Rendering Controller
   * ========================================================================= */
  let sharedPipeline = null;
  const imagePromises = new Map();

  function getPipeline() {
    if (!sharedPipeline) {
      sharedPipeline = new WebGL2DarkroomPipeline();
    }
    return sharedPipeline;
  }

  function loadImage(src) {
    if (imagePromises.has(src)) return imagePromises.get(src);
    const p = new Promise((resolve, reject) => {
      const img = new Image();
      img.decoding = "async";
      img.onload = () => resolve(img);
      img.onerror = (err) => {
        imagePromises.delete(src);
        reject(err);
      };
      img.src = src;
    });
    imagePromises.set(src, p);
    return p;
  }

  function renderImageToCanvas(targetCanvas, sourceKey, img, outW, outH, stockId, filterId, bypassRaw) {
    const stock = resolveStock(stockId);
    const filter = resolveFilter(filterId);
    const pipe = getPipeline();

    if (pipe.ready && pipe.renderToMaster(sourceKey, img, outW, outH, stock, filter, Boolean(bypassRaw))) {
      if (targetCanvas.width !== outW || targetCanvas.height !== outH) {
        targetCanvas.width = outW;
        targetCanvas.height = outH;
      }
      const ctx = targetCanvas.getContext("2d");
      if (ctx) {
        ctx.drawImage(pipe.masterCanvas, 0, 0, outW, outH);
        return "webgl2";
      }
    }
    renderCanvas2DFallback(targetCanvas, img, outW, outH, stock, filter, Boolean(bypassRaw));
    return "canvas2d";
  }

  async function renderUrlToBlobUrl(srcUrl, outW, outH, stockId, filterId) {
    const img = await loadImage(srcUrl);
    const stock = resolveStock(stockId);
    const filter = resolveFilter(filterId);
    const pipe = getPipeline();

    let srcCanvas;
    if (pipe.ready && pipe.renderToMaster(srcUrl, img, outW, outH, stock, filter, false)) {
      srcCanvas = pipe.masterCanvas;
    } else {
      srcCanvas = document.createElement("canvas");
      renderCanvas2DFallback(srcCanvas, img, outW, outH, stock, filter, false);
    }

    return new Promise((resolve) => {
      if (typeof srcCanvas.toBlob === "function") {
        srcCanvas.toBlob((blob) => {
          if (blob) {
            resolve(URL.createObjectURL(blob));
          } else {
            resolve(srcCanvas.toDataURL("image/jpeg", 0.93));
          }
        }, "image/jpeg", 0.93);
      } else {
        resolve(srcCanvas.toDataURL("image/jpeg", 0.93));
      }
    });
  }

  const api = {
    STOCK_LIST,
    STOCKS,
    FILTERS,
    PAPER_TONES,
    BASE_TINTS,
    GRAIN_LUMA_MODE,
    resolveStock,
    resolveFilter,
    emulsionOptics,
    resolveCombinedToning,
    loadImage,
    renderImageToCanvas,
    renderUrlToBlobUrl,
    math: {
      srgbEOTF,
      srgbOETF,
      mixSpectralWithFilter,
      emulsionExposure,
      evalHDCurve,
      applyPaperToningLinear,
      applyPaperToning
    }
  };

  global.Ag47EmulsionEngine = api;
  if (typeof module !== "undefined" && module.exports) {
    module.exports = api;
  }
})(typeof window !== "undefined" ? window : globalThis);
