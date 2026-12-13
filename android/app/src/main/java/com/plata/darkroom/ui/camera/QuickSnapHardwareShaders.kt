package com.plata.darkroom.ui.camera

import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.ShaderBrush

internal object QuickSnapHardwareShaders {

    val isSupported: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

    private const val COMMON_PBR = """
        const float PI = 3.14159265359;

        float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        float noise2D(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            float2 u = f * f * (3.0 - 2.0 * f);
            float a = hash21(i);
            float b = hash21(i + float2(1.0, 0.0));
            float c = hash21(i + float2(0.0, 1.0));
            float d = hash21(i + float2(1.0, 1.0));
            return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
        }

        float2 beadNormal2D(float2 pos, float freq, float strength) {
            float2 p = pos * freq;
            float h0 = hash21(floor(p));
            float hx = hash21(floor(p + float2(1.0, 0.0)));
            float hy = hash21(floor(p + float2(0.0, 1.0)));
            float2 p2 = pos * (freq * 0.45);
            float g0 = noise2D(p2);
            float gx = noise2D(p2 + float2(0.75, 0.0));
            float gy = noise2D(p2 + float2(0.0, 0.75));
            return (float2(hx - h0, hy - h0) * 0.55 + float2(gx - g0, gy - g0) * 0.90) * strength;
        }

        float sdRoundBox(float2 p, float2 b, float r) {
            float2 q = abs(p) - (b - float2(r));
            return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        }

        float2 gradRoundBox(float2 p, float2 b, float r) {
            const float eps = 0.25;
            float dx = sdRoundBox(p + float2(eps, 0.0), b, r) - sdRoundBox(p - float2(eps, 0.0), b, r);
            float dy = sdRoundBox(p + float2(0.0, eps), b, r) - sdRoundBox(p - float2(0.0, eps), b, r);
            float2 g = float2(dx, dy);
            float len = length(g);
            return len > 1e-5 ? (g / len) : float2(0.0, -1.0);
        }

        float sdCapsuleX(float2 p, float halfSpan, float radius) {
            float2 q = float2(p.x - clamp(p.x, -halfSpan, halfSpan), p.y);
            return length(q) - radius;
        }

        float ggxSpec(float3 N, float3 V, float3 L, float roughness) {
            float3 H = normalize(V + L);
            float ndh = max(dot(N, H), 0.0);
            float ndl = max(dot(N, L), 0.0);
            float ndv = max(dot(N, V), 0.001);
            float a = max(0.04, roughness * roughness);
            float a2 = a * a;
            float denom = ndh * ndh * (a2 - 1.0) + 1.0;
            float D = a2 / (PI * denom * denom + 1e-5);
            float k = (roughness + 1.0);
            k = (k * k) * 0.125;
            float G = (ndl / (ndl * (1.0 - k) + k + 1e-5)) * (ndv / (ndv * (1.0 - k) + k + 1e-5));
            return (D * G) / (4.0 * ndv * ndl + 0.02);
        }

        float3 shadePBR(float3 N, float3 albedo, float metallic, float roughness, float ao, float tiltX) {
            float tx = clamp(tiltX, -1.0, 1.0);
            float3 L1 = normalize(float3(-0.56 + tx * 0.24, -0.66, 0.72));
            float3 L2 = normalize(float3( 0.52 + tx * 0.14,  0.60, 0.58));
            float3 L3 = normalize(float3(-0.18 + tx * 0.10, -0.25, 0.95));
            float3 V  = float3(0.0, 0.0, 1.0);

            float ndl1 = max(dot(N, L1), 0.0);
            float ndl2 = max(dot(N, L2), 0.0);
            float ndl3 = max(dot(N, L3), 0.0);
            float ndv  = max(dot(N, V), 0.001);

            float3 F0 = mix(float3(0.045), albedo, metallic);
            float3 F = F0 + (1.0 - F0) * pow(1.0 - ndv, 4.0);

            float spec1 = ggxSpec(N, V, L1, roughness);
            float spec2 = ggxSpec(N, V, L2, min(0.95, roughness + 0.14));
            float spec3 = ggxSpec(N, V, L3, min(0.95, roughness + 0.22));

            float3 R = reflect(-V, N);
            float envSoftbox = smoothstep(0.15, 0.88, dot(R, L1)) * (1.0 - roughness * 0.72);
            float envBounce  = smoothstep(0.20, 0.85, dot(R, L2)) * (1.0 - roughness * 0.75);

            float3 kd = (1.0 - metallic * 0.82) * albedo;
            float3 diff = kd * (0.26 + 0.86 * ndl1 + 0.24 * ndl2 + 0.22 * ndl3);
            float3 spec = F * (spec1 * ndl1 * 1.45 + spec2 * ndl2 * 0.42 + spec3 * ndl3 * 0.28)
                        + F0 * (envSoftbox * 0.44 + envBounce * 0.16);
            return clamp((diff + spec * float3(1.0, 0.995, 0.985)) * ao, 0.0, 1.0);
        }

        float terraceHeight(float u, float width, float bevelW, float peakH) {
            float rIn = smoothstep(0.0, bevelW, u);
            float rOut = smoothstep(0.0, bevelW * 0.95, width - u);
            float t = clamp(u / max(width, 0.001), 0.0, 1.0);
            float crown = 1.0 - 0.10 * pow((t - 0.46) * 2.0, 2.0);
            return peakH * rIn * rOut * crown;
        }

        float terraceSlope(float u, float width, float bevelW, float peakH) {
            const float eps = 0.08;
            return (terraceHeight(u + eps, width, bevelW, peakH) - terraceHeight(u - eps, width, bevelW, peakH)) / (2.0 * eps);
        }

        float latheBrushedFactor(float2 d, float radius, float twistRad, float lightAngle) {
            float theta = atan(d.y, d.x);
            float ring1 = sin(radius * 7.8 + noise2D(float2(radius * 0.8, 1.7)) * 2.2);
            float ring2 = sin(radius * 18.5 + 1.3);
            float microGroove = ring1 * 0.042 + ring2 * 0.022;
            float anisoAngle = theta - lightAngle - twistRad * 0.18;
            float bowtie = pow(abs(cos(anisoAngle * 2.0)), 1.65);
            float secondary = pow(abs(cos((anisoAngle + 0.55) * 2.0)), 3.2) * 0.35;
            return clamp(0.62 + 0.46 * bowtie + secondary + microGroove, 0.35, 1.28);
        }
    """

    const val CHASSIS_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float4 uFinderRect;
        uniform float uFinderRadius;
        uniform float uDensity;
        uniform float uTiltX;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 size = uSize / max(uDensity, 1.0);
            float4 finderRect = uFinderRect / max(uDensity, 1.0);
            float finderRadius = uFinderRadius / max(uDensity, 1.0);
            float2 uv = position / max(size, float2(1.0));

            float edgeCurveX = (uv.x - 0.5) * 0.22;
            float edgeCurveY = (uv.y - 0.42) * 0.12;
            float2 bead = beadNormal2D(position, 0.92, 0.115);
            float3 N = normalize(float3(edgeCurveX + bead.x, edgeCurveY + bead.y, 1.0));

            float distLight = length((uv - float2(0.06, 0.02)) * float2(0.92, 0.88));
            float studioWash = clamp(1.0 - pow(distLight, 0.85) * 0.78, 0.18, 1.0);
            float baseLuma = mix(0.056, 0.275, pow(studioWash, 1.15));
            float3 baseAlbedo = float3(baseLuma, baseLuma, baseLuma * 1.012);
            float sideRoll = 1.0 - 0.14 * pow(abs(uv.x - 0.5) * 2.0, 3.2);

            float2 fCenter = finderRect.xy + finderRect.zw * 0.5;
            float2 fHalf   = finderRect.zw * 0.5;
            float shadowMask = 1.0;
            if (finderRadius > 0.5 && fHalf.x > 10.0 && fHalf.y > 10.0) {
                float2 offsetSoft = float2(6.5 - uTiltX * 2.5, 15.0);
                float dSoft = sdRoundBox(position - fCenter - offsetSoft, fHalf + float2(1.0), finderRadius + 1.0);
                float umbraSoft = smoothstep(-2.0, 28.0, dSoft);
                float2 offsetContact = float2(1.2, 3.2);
                float dContact = sdRoundBox(position - fCenter - offsetContact, fHalf + float2(0.5), finderRadius);
                float umbraContact = smoothstep(-1.0, 6.5, dContact);
                float dOuter = sdRoundBox(position - fCenter, fHalf, finderRadius);
                float rimAmbient = smoothstep(0.0, 20.0, dOuter);
                shadowMask = mix(0.22, 1.0, umbraSoft) * mix(0.18, 1.0, umbraContact) * mix(0.86, 1.0, rimAmbient);
            }
            float3 col = shadePBR(N, baseAlbedo, 0.24, 0.70, sideRoll * shadowMask, uTiltX);
            return half4(half3(col), 1.0);
        }
    """

    const val BEZEL_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float uDensity;
        uniform float uWear;
        uniform float uTiltX;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 size = uSize / max(uDensity, 1.0);
            float tight = min(size.x, size.y);
            if (tight < 64.0) { return half4(0.0); }

            // Ultra-slim precision 3-step machined optical rim for Pro camera (~5.5dp side/top!)
            float s1 = min(2.0, tight * 0.0076);
            float s2 = min(1.8, tight * 0.0068);
            float s3 = min(1.7, tight * 0.0064);
            float sideWall = s1 + s2 + s3;
            float bottomExtra = min(5.0, tight * 0.017);

            float rOuter = min(11.0, tight * 0.038);
            float rStep2 = max(7.0,  rOuter - s1 * 0.92);
            float rStep3 = max(5.5,  rStep2 - s2 * 0.92);
            float rGlass = max(4.5,  rStep3 - s3 * 0.85);

            float2 center = size * 0.5;
            float2 halfBox = size * 0.5;
            float2 openCenter = float2(size.x * 0.5, (size.y - bottomExtra) * 0.5);
            float2 openHalf   = float2(max(12.0, size.x * 0.5 - sideWall), max(12.0, (size.y - bottomExtra) * 0.5 - sideWall));

            float dOuter = sdRoundBox(position - center, halfBox, rOuter);
            float dGlass = sdRoundBox(position - openCenter, openHalf, rGlass);
            float innerMask = smoothstep(-0.55, 0.55, dGlass);
            if (innerMask <= 0.002) { return half4(0.0); }

            // Seal all 4 outer corner spandrels with 100% opaque camera-well black so live preview NEVER leaks!
            float spandrelBlend = smoothstep(-0.55, 0.45, dOuter);
            if (spandrelBlend >= 0.998) {
                return half4(0.016, 0.016, 0.020, 1.0);
            }

            float2 s2Half = halfBox - float2(s1);
            float2 s3Half = halfBox - float2(s1 + s2);
            float dStep2 = sdRoundBox(position - center, s2Half, rStep2);
            float dStep3 = sdRoundBox(position - center, s3Half, rStep3);

            float2 g2D;
            float slope = 0.0;
            float3 albedo;
            float roughness = 0.36;
            float metallic = 0.54;
            float ao = 1.0;

            if (dStep2 >= 0.0) {
                float u = -dOuter;
                g2D = gradRoundBox(position - center, halfBox, rOuter);
                slope = terraceSlope(u, s1, 0.72, 1.35);
                albedo = float3(0.160, 0.162, 0.168);
                roughness = 0.30;
                metallic = 0.58;

                float crestMask = exp(-pow((u - 0.60) / 0.42, 2.0));
                float cornerAffinity = smoothstep(0.15, 0.85, abs(g2D.x * g2D.y) * 2.2 + 0.25);
                float brassAmt = crestMask * cornerAffinity * (0.36 + 0.64 * clamp(uWear, 0.0, 1.0));
                albedo = mix(albedo, float3(0.76, 0.64, 0.42), brassAmt * 0.82);
                metallic = mix(metallic, 0.92, brassAmt);
                roughness = mix(roughness, 0.22, brassAmt);
                ao *= mix(0.28, 1.0, smoothstep(0.0, 0.75, dStep2));
            } else if (dStep3 >= 0.0) {
                float u = -dStep2;
                g2D = gradRoundBox(position - center, s2Half, rStep2);
                slope = terraceSlope(u, s2, 0.65, 1.10);
                albedo = float3(0.112, 0.114, 0.118);
                roughness = 0.36;
                metallic = 0.46;
                ao *= mix(0.22, 1.0, smoothstep(0.0, 0.80, u));
                ao *= mix(0.26, 1.0, smoothstep(0.0, 0.70, dStep3));
            } else {
                float u = -dStep3;
                float localW = max(s3, u + max(0.0, dGlass));
                g2D = gradRoundBox(position - openCenter, openHalf, rGlass);
                slope = terraceSlope(u, localW, 0.62, 0.88);
                albedo = float3(0.068, 0.070, 0.074);
                roughness = 0.48;
                metallic = 0.36;
                ao *= mix(0.20, 1.0, smoothstep(0.0, 0.85, u));
                ao *= mix(0.50, 1.0, smoothstep(0.0, 0.75, dGlass));
            }

            float2 bead = beadNormal2D(position, 1.15, 0.045);
            float3 N = normalize(float3(g2D.x * slope + bead.x, g2D.y * slope + bead.y, 1.0));
            float3 col = shadePBR(N, albedo, metallic, roughness, ao, uTiltX);
            float cornerAccent = smoothstep(0.15, 0.85, abs(g2D.x * g2D.y) * 2.4);
            float glassRim = exp(-pow((dGlass - 0.5) / 0.65, 2.0)) * (0.04 + 0.10 * cornerAccent);
            col += float3(0.88, 0.93, 0.98) * glassRim;

            float3 sealedCol = mix(clamp(col, 0.0, 1.0), float3(0.016, 0.016, 0.020), spandrelBlend);
            return half4(half3(sealedCol * innerMask), half(innerMask));
        }
    """

    const val OPTICAL_GLASS_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float uDensity;
        uniform float4 uOpeningRect;
        uniform float uRGlass;
        uniform float uTiltX;
        uniform float uGain;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 openCenter = uOpeningRect.xy + uOpeningRect.zw * 0.5;
            float2 openHalf   = max(uOpeningRect.zw * 0.5, float2(12.0));
            float2 dPos = position - openCenter;
            float dGlass = sdRoundBox(dPos, openHalf, uRGlass);
            if (dGlass >= 0.5) { return half4(0.0); }

            float insideAA = 1.0 - smoothstep(-0.8, 0.35, dGlass);
            float distIn = max(0.0, -dGlass);
            float2 p = dPos / openHalf;
            float pr = length(p);
            float g = clamp(uGain, 0.45, 1.0);

            float dTop   = max(0.0, position.y - uOpeningRect.y);
            float dBot   = max(0.0, (uOpeningRect.y + uOpeningRect.w) - position.y);
            float dLeft  = max(0.0, position.x - uOpeningRect.x);
            float dRight = max(0.0, (uOpeningRect.x + uOpeningRect.z) - position.x);

            float shTop   = exp(-dTop / 8.0) * 0.42;
            float shLeft  = exp(-dLeft / 6.5) * 0.32;
            float shBot   = exp(-dBot / 4.2) * 0.18;
            float shRight = exp(-dRight / 4.2) * 0.16;
            float seatCrevice = exp(-distIn / 1.15) * 0.38;
            float cornerMaskAll = smoothstep(0.32, 0.90, abs(p.x) * abs(p.y) * 1.48);
            float cornerVig = smoothstep(0.82, 1.38, pr) * 0.22;
            float darkAlpha = clamp(max(max(shTop, shLeft), max(shBot, shRight)) + seatCrevice * 0.48 + cornerVig, 0.0, 0.68);

            float bowlCurve = 0.55;
            float2 lensSlope = -p * (bowlCurve * (0.45 + 0.55 * smoothstep(0.25, 1.0, pr)));
            float nz = sqrt(max(0.20, 1.0 - dot(lensSlope, lensSlope)));
            float3 Nlens = normalize(float3(lensSlope.x, lensSlope.y, nz));
            float3 V = float3(0.0, 0.0, 1.0);
            float3 Lkey = normalize(float3(-0.52 + uTiltX * 0.30, -0.60, 0.61));
            float3 R = reflect(-V, Nlens);

            float rimZone = smoothstep(0.76, 1.18, pr);
            float fresnel = pow(1.0 - max(dot(Nlens, V), 0.0), 2.3);

            // Subtle corner-weighted glass refraction bevel (NOT a bright full-perimeter ring!)
            float2 gOut = gradRoundBox(dPos, openHalf, uRGlass);
            float edgeBand = exp(-pow((distIn - 1.8) / 0.95, 2.0));
            float cornerRimGate = 0.10 + 0.90 * cornerMaskAll;
            float lowerRightCatch = smoothstep(-0.10, 0.85, dot(gOut, normalize(float2(0.55 - uTiltX * 0.22, 0.82))));
            float upperLeftCatch  = smoothstep(0.20, 0.92, dot(gOut, normalize(float2(-0.62 + uTiltX * 0.20, -0.78))));
            float3 thickGlassRim = float3(0.86, 0.95, 1.00) * (edgeBand * cornerRimGate * (0.14 * lowerRightCatch + 0.09 * upperLeftCatch) * g);
            float innerRefractLine = exp(-pow((distIn - 3.6) / 0.72, 2.0)) * cornerMaskAll * lowerRightCatch * 0.055 * g;
            thickGlassRim += float3(0.76, 0.91, 1.00) * innerRefractLine;

            // Whisper-light curved upper-left meniscus reflection confined strictly to corners
            float2 ulFocus = float2(-1.14 + uTiltX * 0.14, -1.18);
            float ulDist = length((p - ulFocus) * float2(0.88, 1.02));
            float ulCornerMask = smoothstep(0.42, 0.98, -(p.x * 0.65 + p.y * 0.75)) * cornerMaskAll;
            float ulArc = smoothstep(0.72, 0.48, ulDist) * smoothstep(0.26, 0.48, ulDist);
            float ulMeniscus = ulArc * ulCornerMask * (0.065 * g);
            float ulGlint = exp(-pow((ulDist - 0.46) / 0.062, 2.0)) * ulCornerMask * (0.085 * g);
            float3 meniscusCol = float3(0.93, 0.97, 1.00) * (ulMeniscus + ulGlint);

            // Subtle 4-corner multi-coated AR interference sheen
            float concaveSpec = pow(max(dot(R, Lkey), 0.0), 6.5) * rimZone * cornerMaskAll * 0.11 * g;
            float3 arTintUL = mix(float3(0.95, 0.40, 0.70), float3(0.32, 0.88, 0.75), smoothstep(0.78, 1.20, pr));
            float3 arTintLR = mix(float3(0.34, 0.86, 0.76), float3(1.00, 0.68, 0.38), smoothstep(0.80, 1.22, pr));
            float3 arTintURLL = float3(0.42, 0.76, 0.96);
            float ulCorner = smoothstep(0.44, 0.98, -p.x) * smoothstep(0.44, 0.98, -p.y);
            float lrCorner = smoothstep(0.42, 0.98,  p.x) * smoothstep(0.42, 0.98,  p.y);
            float urCorner = smoothstep(0.48, 0.99,  p.x) * smoothstep(0.48, 0.99, -p.y);
            float llCorner = smoothstep(0.48, 0.99, -p.x) * smoothstep(0.48, 0.99,  p.y);
            float arArcUL = exp(-pow((pr - 1.06 + uTiltX * 0.05) / 0.12, 2.0)) * ulCorner * 0.105 * g;
            float arArcLR = exp(-pow((pr - 1.04 - uTiltX * 0.05) / 0.13, 2.0)) * lrCorner * 0.120 * g;
            float arArcOpp = exp(-pow((pr - 1.08) / 0.11, 2.0)) * (urCorner + llCorner) * 0.055 * g;
            float3 arCol = arTintUL * arArcUL + arTintLR * (arArcLR + concaveSpec * 0.70) + arTintURLL * arArcOpp + float3(0.88, 0.95, 1.00) * (concaveSpec * 0.32 * fresnel);

            float3 lightRGB = clamp(thickGlassRim + meniscusCol + arCol, 0.0, 0.85);
            float lightLuma = max(lightRGB.r, max(lightRGB.g, lightRGB.b));
            float outAlpha = clamp(darkAlpha + lightLuma * (1.0 - darkAlpha * 0.55), 0.0, 0.92) * insideAA;
            return half4(half3(lightRGB * insideAA), half(outAlpha));
        }
    """

    const val COUNTER_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float uDensity;
        uniform float uTiltX;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 size = uSize / max(uDensity, 1.0);
            float2 center = size * 0.5;
            float2 d = position - center;
            float r = length(d);
            float outerR = min(size.x, size.y) * 0.5;
            float scale = outerR / 21.0;

            float housingR = 19.2 * scale;
            float ridgeR   = 17.2 * scale;
            float wellR    = 13.8 * scale;

            if (r > housingR + 1.6 * scale) { return half4(0.0); }
            float outerAlpha = 1.0 - smoothstep(housingR - 0.4, housingR + 1.4 * scale, r);
            float2 radialDir = r > 1e-4 ? (d / r) : float2(0.0, -1.0);

            if (r >= wellR) {
                float slope = 0.0;
                float ao = 1.0;
                if (r > ridgeR) {
                    float t = clamp((r - ridgeR) / max(0.001, housingR - ridgeR), 0.0, 1.0);
                    slope = mix(0.15, 1.45, smoothstep(0.0, 1.0, t));
                    ao = mix(1.0, 0.25, smoothstep(0.55, 1.0, t));
                } else {
                    float t = clamp((ridgeR - r) / max(0.001, ridgeR - wellR), 0.0, 1.0);
                    slope = -mix(0.25, 1.35, smoothstep(0.0, 0.85, t));
                    ao = mix(1.0, 0.42, pow(t, 1.8));
                }
                float2 bead = beadNormal2D(position, 1.1, 0.045);
                float3 N = normalize(float3(radialDir.x * slope + bead.x, radialDir.y * slope + bead.y, 1.0));
                float3 col = shadePBR(N, float3(0.145, 0.148, 0.156), 0.68, 0.28, ao, uTiltX);
                float grooveDark = 1.0 - smoothstep(housingR - 0.8 * scale, housingR + 0.5 * scale, r);
                col *= mix(0.15, 1.0, grooveDark);
                return half4(half3(col * outerAlpha), half(outerAlpha));
            }

            float ny = clamp(d.y / max(wellR, 1.0), -1.0, 1.0);
            float drumCurve = 1.0 - 0.62 * pow(abs(ny), 2.2);
            float wellRimAO = smoothstep(0.0, 2.2 * scale, wellR - r);
            float3 drumCol = float3(0.042, 0.044, 0.048) * drumCurve * mix(0.35, 1.0, wellRimAO);
            return half4(half3(drumCol), 1.0);
        }
    """

    const val COUNTER_GLASS_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float uDensity;
        uniform float uTiltX;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 size = uSize / max(uDensity, 1.0);
            float2 center = size * 0.5;
            float2 d = position - center;
            float r = length(d);
            float outerR = min(size.x, size.y) * 0.5;
            float wellR = 13.8 * (outerR / 21.0);
            if (r >= wellR) { return half4(0.0); }

            float2 p = d / max(wellR, 1.0);
            float nz = sqrt(max(0.04, 1.0 - dot(p, p) * 0.72));
            float3 N = normalize(float3(p.x * 0.85, p.y * 0.85, nz));
            float3 V = float3(0.0, 0.0, 1.0);
            float3 L1 = normalize(float3(-0.56 + uTiltX * 0.24, -0.66, 0.72));
            float3 L2 = normalize(float3( 0.52 + uTiltX * 0.14,  0.60, 0.58));

            float drumShadow = smoothstep(0.46, 0.98, abs(p.y)) * 0.74;
            float3 R = reflect(-V, N);
            float softboxDot = dot(R, normalize(float3(-0.56 + uTiltX * 0.22, -0.68, 0.48)));
            float edgeMask = smoothstep(0.32, 0.78, r / max(wellR, 1.0));
            float domeSoftbox = smoothstep(0.70, 0.93, softboxDot) * edgeMask * 0.64;
            float rimFresnel = pow(1.0 - max(dot(N, V), 0.0), 2.8);
            float upperArc = smoothstep(0.28, 0.90, dot(N, L1)) * rimFresnel * 0.72;
            float lowerCaustic = smoothstep(0.42, 0.92, dot(N, L2)) * rimFresnel * 0.48;

            float glassWhite = clamp(domeSoftbox + upperArc + lowerCaustic, 0.0, 0.76);
            float edgeFeather = 1.0 - smoothstep(wellR - 0.8, wellR, r);
            float outAlpha = clamp(drumShadow + glassWhite * (1.0 - drumShadow * 0.45), 0.0, 1.0) * edgeFeather;
            float3 premulRGB = float3(0.96, 0.98, 1.0) * (glassWhite * edgeFeather);
            return half4(half3(premulRGB), half(outAlpha));
        }
    """

    const val SHUTTER_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float uDensity;
        uniform float uCapOn;
        uniform float uTwistRad;
        uniform float uTiltX;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 size = uSize / max(uDensity, 1.0);
            float2 center = size * 0.5;
            float2 d = position - center;
            float r = length(d);
            float theta = atan(d.y, d.x);

            float canvasHalf = min(size.x, size.y) * 0.5;
            float outerR = canvasHalf * 0.775;
            float scale = outerR / 50.0;
            float lightAngle = -2.14 + uTiltX * 0.25;
            float3 L1 = normalize(float3(-0.56 + uTiltX * 0.24, -0.66, 0.72));

            const float knurlCount = 78.0;
            float knurlPhase = fract((theta / (2.0 * PI)) * knurlCount);
            float toothTri = 1.0 - abs(knurlPhase * 2.0 - 1.0);
            float toothDepth = 1.65 * scale;
            float knurlOuterR = outerR - toothDepth * (1.0 - toothTri);

            float2 shadowDir = normalize(float2(0.45 - uTiltX * 0.18, 0.89));
            float2 dShifted = d - shadowDir * (2.6 * scale);
            float rShifted = length(dShifted);
            float thetaShifted = atan(dShifted.y, dShifted.x);
            float toothShifted = 1.0 - abs(fract((thetaShifted / (2.0 * PI)) * knurlCount) * 2.0 - 1.0);
            float skirtOuterR = outerR - toothDepth * (1.0 - toothShifted);

            if (r > knurlOuterR + 0.5) {
                if (rShifted <= skirtOuterR) {
                    float wallAlpha = 1.0 - smoothstep(skirtOuterR - 0.6, skirtOuterR + 0.35, rShifted);
                    float facetSign = (fract((thetaShifted / (2.0 * PI)) * knurlCount) < 0.5) ? -1.0 : 1.0;
                    float2 tanDir = float2(-sin(thetaShifted), cos(thetaShifted));
                    float2 radDir = float2(cos(thetaShifted), sin(thetaShifted));
                    float3 Nwall = normalize(float3(radDir * 0.82 + tanDir * (facetSign * 0.52), 0.35));
                    float3 wallCol = shadePBR(Nwall, float3(0.56, 0.58, 0.61), 0.90, 0.34, 0.72, uTiltX);
                    return half4(half3(wallCol * wallAlpha), half(wallAlpha));
                }
                float2 dShadowSoft = d - shadowDir * (12.0 * scale);
                float softDist = length(dShadowSoft) - outerR * 0.96;
                float softAlpha = (1.0 - smoothstep(-2.0 * scale, 18.0 * scale, softDist)) * 0.64;
                float2 dShadowClose = d - shadowDir * (4.2 * scale);
                float closeDist = length(dShadowClose) - (outerR - toothDepth * 0.3 * (1.0 - toothTri));
                float closeAlpha = (1.0 - smoothstep(-1.0 * scale, 5.8 * scale, closeDist)) * 0.78;
                float totalShadow = clamp(max(softAlpha, closeAlpha), 0.0, 0.88);
                return half4(0.0, 0.0, 0.0, half(totalShadow));
            }

            float2 radDir = r > 1e-4 ? (d / r) : float2(0.0, -1.0);
            float2 tanDir = float2(-radDir.y, radDir.x);
            float bodyAA = 1.0 - smoothstep(knurlOuterR - 0.65, knurlOuterR + 0.35, r);
            float collarOuterR = outerR - 3.4 * scale;

            if (r >= collarOuterR) {
                float facetSign = (knurlPhase < 0.5) ? -1.0 : 1.0;
                float radialT = clamp((r - collarOuterR) / max(0.001, knurlOuterR - collarOuterR), 0.0, 1.0);
                float3 N = normalize(float3(
                    radDir.x * (0.28 + 0.75 * radialT) + tanDir.x * (facetSign * 0.72),
                    radDir.y * (0.28 + 0.75 * radialT) + tanDir.y * (facetSign * 0.72),
                    0.88
                ));
                float valleyAO = mix(0.50, 1.0, toothTri);
                float3 finalCol = shadePBR(N, float3(0.84, 0.85, 0.87), 0.86, 0.30, valleyAO, uTiltX);
                return half4(half3(finalCol * bodyAA), half(bodyAA));
            }

            float innerSocketR = (uCapOn > 0.5) ? (outerR * 0.635) : (outerR * 0.665);
            if (r >= innerSocketR) {
                float t = clamp((r - innerSocketR) / max(0.001, collarOuterR - innerSocketR), 0.0, 1.0);
                float slope = mix(-0.34, 0.30, smoothstep(0.0, 1.0, t));
                slope += exp(-pow((1.0 - t) / 0.09, 2.0)) * 0.36;
                slope -= exp(-pow(t / 0.085, 2.0)) * 0.72;
                float brush = latheBrushedFactor(d, r / scale, 0.0, lightAngle);
                float3 N = normalize(float3(radDir.x * slope, radDir.y * slope, 1.0));
                float3 silverAlbedo = float3(0.84, 0.85, 0.87) * mix(0.78, 1.12, (brush - 0.35) / 0.93);
                float ao = mix(0.66, 1.0, smoothstep(0.0, 0.22, t)) * mix(0.84, 1.0, smoothstep(1.0, 0.88, t));
                return half4(half3(shadePBR(N, silverAlbedo, 0.82, 0.38, ao, uTiltX)), 1.0);
            }

            if (uCapOn > 0.5) {
                float capOuterR = outerR * 0.585;
                float lipInnerR = capOuterR - 2.3 * scale;
                if (r > capOuterR) {
                    float t = clamp((r - capOuterR) / max(0.001, innerSocketR - capOuterR), 0.0, 1.0);
                    float skirtPhase = fract(((theta + uTwistRad) / (2.0 * PI)) * 120.0);
                    float skirtTooth = smoothstep(0.2, 0.8, 1.0 - abs(skirtPhase * 2.0 - 1.0));
                    float3 trenchCol = mix(float3(0.16, 0.03, 0.035) * (0.55 + 0.45 * skirtTooth), float3(0.04, 0.04, 0.045), smoothstep(0.15, 0.65, t));
                    float wallGlint = smoothstep(0.55, 1.0, t) * max(dot(normalize(float3(-radDir * 0.8, 0.5)), L1), 0.0);
                    trenchCol += float3(0.45, 0.46, 0.49) * wallGlint * 0.55;
                    return half4(half3(trenchCol), 1.0);
                }
                if (r >= lipInnerR) {
                    float u = (r - lipInnerR) / max(0.001, capOuterR - lipInnerR);
                    float lipSlope = (u - 0.45) * 1.9;
                    float knurlRed = (u > 0.62) ? (sin((theta + uTwistRad) * 120.0) * 0.18) : 0.0;
                    float3 N = normalize(float3(radDir.x * lipSlope + tanDir.x * knurlRed, radDir.y * lipSlope + tanDir.y * knurlRed, 1.0));
                    float ao = mix(0.85, 0.48, smoothstep(0.75, 1.0, u));
                    return half4(half3(shadePBR(N, float3(0.72, 0.13, 0.15), 0.62, 0.25, ao, uTiltX)), 1.0);
                }
                float rn = r / max(lipInnerR, 1.0);
                float dishSlope = -0.82 * pow(rn, 0.88);
                float brush = latheBrushedFactor(d, r / scale, uTwistRad, lightAngle);
                float microRing = sin(r / scale * 10.5) * 0.022;
                float3 N = normalize(float3(radDir.x * (dishSlope + microRing), radDir.y * (dishSlope + microRing), 1.0));
                float rimCast = smoothstep(-0.15, 0.92, dot(radDir, L1.xy));
                float bowlSelfShadow = 1.0 - (0.66 * rimCast * smoothstep(0.18, 0.98, rn));
                float edgeAO = mix(1.0, 0.66, smoothstep(0.84, 1.0, rn));
                float3 redAlbedo = float3(0.78, 0.145, 0.155) * mix(0.84, 1.12, (brush - 0.35) / 0.93);
                float3 col = shadePBR(N, redAlbedo, 0.48, 0.52, bowlSelfShadow * edgeAO, uTiltX);
                float lowerBloom = max(dot(N, L1), 0.0) * smoothstep(0.05, 0.88, dot(-radDir, L1.xy)) * smoothstep(0.10, 0.95, rn);
                col += float3(0.32, 0.065, 0.055) * lowerBloom * 0.85;
                return half4(half3(clamp(col, 0.0, 1.0)), 1.0);
            }

            float plungerR = outerR * 0.630;
            float funnelR  = 12.6 * scale;
            float boreR    = 8.0 * scale;
            if (r > plungerR) {
                float t = clamp((r - plungerR) / max(0.001, innerSocketR - plungerR), 0.0, 1.0);
                float wallGlint = smoothstep(0.55, 1.0, t) * max(dot(normalize(float3(-radDir * 0.8, 0.5)), L1), 0.0);
                float3 gapCol = float3(0.045, 0.047, 0.052) + float3(0.45, 0.46, 0.49) * wallGlint * 0.48;
                return half4(half3(gapCol), 1.0);
            }
            if (r >= funnelR) {
                float rn = r / max(plungerR, 1.0);
                float domeSlope = 0.38 * rn + smoothstep(0.86, 1.0, rn) * 0.58;
                float brush = latheBrushedFactor(d, r / scale, 0.0, lightAngle);
                float3 N = normalize(float3(radDir.x * domeSlope, radDir.y * domeSlope, 1.0));
                float3 plungerAlbedo = float3(0.87, 0.88, 0.90) * mix(0.82, 1.12, (brush - 0.35) / 0.93);
                float ao = mix(0.92, 1.0, smoothstep(0.0, 0.14, (r - funnelR) / (plungerR - funnelR))) * mix(1.0, 0.66, smoothstep(0.90, 1.0, rn));
                return half4(half3(shadePBR(N, plungerAlbedo, 0.82, 0.40, ao, uTiltX)), 1.0);
            }
            if (r >= boreR) {
                float t = (r - boreR) / max(0.001, funnelR - boreR);
                float brush = latheBrushedFactor(d, r / scale, 0.0, lightAngle);
                float3 N = normalize(float3(-radDir.x * 0.95, -radDir.y * 0.95, 0.72));
                return half4(half3(shadePBR(N, float3(0.76, 0.77, 0.80) * brush, 0.90, 0.24, mix(0.55, 1.0, t), uTiltX)), 1.0);
            }

            float boreFrac = r / max(boreR, 1.0);
            float helixPhase = (boreR - r) / (1.55 * scale) * 2.0 * PI + theta + uTwistRad * 0.8;
            float threadRidge = sin(helixPhase);
            float threadDeriv = cos(helixPhase);
            float3 Nbore = normalize(float3(-radDir.x * (0.85 + 0.55 * threadDeriv), -radDir.y * (0.85 + 0.55 * threadDeriv), 0.48));
            float depthDark = smoothstep(0.16, 0.96, boreFrac);
            float ridgeSpec = max(dot(Nbore, L1), 0.0);
            float ridgeHighlight = pow(ridgeSpec, 3.2) * smoothstep(-0.1, 0.85, threadRidge) * depthDark;
            float3 boreCol = float3(0.025, 0.026, 0.028)
                           + float3(0.68, 0.70, 0.74) * ridgeHighlight * 0.95
                           + float3(0.18, 0.19, 0.21) * ridgeSpec * depthDark * 0.35;
            float pinMask = 1.0 - smoothstep(1.3 * scale, 2.0 * scale, r);
            if (pinMask > 0.001) {
                float2 dp = d / max(1.8 * scale, 1.0);
                float3 Npin = normalize(float3(dp.x * 0.7, dp.y * 0.7, 1.0));
                boreCol = mix(boreCol, shadePBR(Npin, float3(0.32, 0.29, 0.25), 0.78, 0.32, 0.65, uTiltX), pinMask);
            }
            return half4(half3(clamp(boreCol, 0.0, 1.0)), 1.0);
        }
    """

    const val FOCAL_RAIL_AGSL = COMMON_PBR + """
        uniform float2 uSize;
        uniform float uDensity;
        uniform float uGrooveCenterY;
        uniform float uGrooveHeight;
        uniform float uActiveX;
        uniform float uTiltX;

        half4 main(float2 fragCoord) {
            float2 position = fragCoord / max(uDensity, 1.0);
            float2 size = uSize / max(uDensity, 1.0);
            float grooveCenterY = uGrooveCenterY / max(uDensity, 1.0);
            float grooveHeight = uGrooveHeight / max(uDensity, 1.0);
            float activeX = uActiveX / max(uDensity, 1.0);

            float3 V  = float3(0.0, 0.0, 1.0);
            float3 L1 = normalize(float3(-0.56 + uTiltX * 0.24, -0.66, 0.72));
            float3 L2 = normalize(float3( 0.52 + uTiltX * 0.14,  0.60, 0.58));
            float lightAngle = -2.14 + uTiltX * 0.25;

            float padX = 3.0;
            float gRadius = grooveHeight * 0.5;
            float halfSpan = max(8.0, size.x * 0.5 - padX - gRadius);
            float2 gCenter = float2(size.x * 0.5, grooveCenterY);
            float2 pG = position - gCenter;

            float dGroove = sdCapsuleX(pG, halfSpan, gRadius);
            float filletW = 2.6;
            float3 col = float3(0.0);
            float alpha = 0.0;

            if (dGroove <= filletW) {
                if (dGroove > 0.0) {
                    float2 q = float2(pG.x - clamp(pG.x, -halfSpan, halfSpan), pG.y);
                    float2 outDir = length(q) > 1e-4 ? normalize(q) : float2(0.0, 1.0);
                    float t = dGroove / filletW;
                    float chamferSlope = -mix(1.35, 0.0, smoothstep(0.0, 1.0, t));
                    float2 bead = beadNormal2D(position, 0.95, 0.06);
                    float3 N = normalize(float3(outDir.x * chamferSlope + bead.x, outDir.y * chamferSlope + bead.y, 1.0));
                    col = shadePBR(N, float3(0.14, 0.142, 0.146), 0.52, 0.38, mix(0.62, 1.0, t), uTiltX);
                    alpha = 1.0 - smoothstep(filletW - 0.8, filletW, dGroove);
                } else {
                    float depthY = clamp((pG.y + gRadius) / max(grooveHeight, 1.0), 0.0, 1.0);
                    float topWallShadow = smoothstep(0.10, 0.72, depthY);
                    float bottomBounce = smoothstep(0.68, 1.0, depthY) * 0.14;
                    float rimAO = smoothstep(0.0, 2.2, -dGroove);
                    col = float3(0.024, 0.025, 0.028) * mix(0.35, 1.0, topWallShadow) * mix(0.45, 1.0, rimAO)
                        + float3(0.16, 0.165, 0.175) * bottomBounce;
                    alpha = 1.0;

                    float stepW = size.x * 0.2;
                    float ballR = min(5.15, gRadius * 0.68);
                    for (int i = 0; i < 5; i++) {
                        float cx = (float(i) + 0.5) * stepW;
                        float2 db = position - float2(cx, grooveCenterY);
                        float rb = length(db);
                        float socketShadow = 1.0 - smoothstep(ballR * 0.90, ballR + 2.2, length(db - float2(0.4, 0.8)));
                        col *= mix(1.0, 0.18, socketShadow);
                        if (rb <= ballR + 0.5) {
                            float ballAA = 1.0 - smoothstep(ballR - 0.55, ballR + 0.35, rb);
                            float2 bp = db / max(ballR, 1.0);
                            float bz = sqrt(max(0.02, 1.0 - min(0.99, dot(bp, bp))));
                            float3 Nball = normalize(float3(bp.x, bp.y, bz));
                            float3 R = reflect(-V, Nball);
                            float softbox = smoothstep(0.76, 0.96, dot(R, normalize(float3(-0.48 + uTiltX * 0.2, -0.58, 0.66))));
                            float tightPin = pow(max(dot(Nball, normalize(L1 + V)), 0.0), 64.0);
                            float lowerRefl = smoothstep(0.30, 0.88, dot(R, L2)) * 0.24;
                            float fresnel = pow(1.0 - max(dot(Nball, V), 0.0), 3.0);
                            float3 chromeCol = float3(0.045, 0.047, 0.052)
                                             + float3(0.88, 0.90, 0.95) * (softbox * 0.78 + tightPin * 0.85)
                                             + float3(0.32, 0.34, 0.38) * (lowerRefl + fresnel * 0.32);
                            col = mix(col, clamp(chromeCol, 0.0, 1.0), ballAA);
                        }
                    }
                }
            }

            float3 pmCol = clamp(col, 0.0, 1.0) * alpha;
            float pmAlpha = alpha;

            float beadR = 9.8;
            float2 dBead = position - float2(activeX, grooveCenterY);
            float rBead = length(dBead);
            float2 beadShadowPos = dBead - float2(2.2 - uTiltX * 1.2, 4.4);
            float beadCastAlpha = (1.0 - smoothstep(beadR * 0.65, beadR * 1.55, length(beadShadowPos))) * 0.78;
            if (beadCastAlpha > 0.002) {
                pmCol *= (1.0 - beadCastAlpha);
                pmAlpha = beadCastAlpha + pmAlpha * (1.0 - beadCastAlpha);
            }
            if (rBead <= beadR + 0.55) {
                float beadAA = 1.0 - smoothstep(beadR - 0.6, beadR + 0.35, rBead);
                float2 bp = dBead / max(beadR, 1.0);
                float bz = sqrt(max(0.04, 1.0 - min(0.98, dot(bp, bp))));
                float3 Nbead = normalize(float3(bp.x, bp.y, bz));
                float brush = latheBrushedFactor(dBead, rBead * 1.45, 0.0, lightAngle);
                float3 steelAlbedo = float3(0.86, 0.87, 0.89) * mix(0.78, 1.16, (brush - 0.35) / 0.93);
                float3 steelCol = shadePBR(Nbead, steelAlbedo, 0.84, 0.38, 1.0, uTiltX);
                steelCol *= mix(0.46, 1.08, smoothstep(-0.68, 0.85, dot(Nbead, L1)));
                float rimBounce = pow(1.0 - max(dot(Nbead, V), 0.0), 2.4) * smoothstep(0.15, 0.90, dot(Nbead, L2));
                steelCol = clamp(steelCol + float3(0.30, 0.31, 0.33) * rimBounce, 0.0, 1.0);
                pmCol = steelCol * beadAA + pmCol * (1.0 - beadAA);
                pmAlpha = beadAA + pmAlpha * (1.0 - beadAA);
            }
            return half4(half3(clamp(pmCol, 0.0, 1.0)), half(clamp(pmAlpha, 0.0, 1.0)));
        }
    """

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    @Composable
    fun rememberShader(source: String): RuntimeShader = remember(source) { RuntimeShader(source) }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    fun asBrush(shader: RuntimeShader): ShaderBrush = ShaderBrush(shader)
}
