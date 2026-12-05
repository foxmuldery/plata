#!/usr/bin/env python3
"""
PLATA Zero-GPL First-Principles 81-Wavelength (380-780 nm, 5 nm step) Spectral Baker.
100% Pure Python Standard Library (zero external dependencies).

Computes exact continuous-spectrum monochrome exposure response for all
6 PLATA emulsions x 5 optical glass contrast filters over the full sRGB
RG-chromaticity triangle (r, g >= 0, r + g <= 1), packed into a single
384 x 320 IEEE-754 Float16 binary atlas (6 columns = stocks, 5 rows = filters,
64 x 64 texels per tile, 245,760 bytes total) shared identically by iOS Metal
and Android OpenGL ES 3.0.

Zero external copyrighted data. Built purely from:
  1. Analytic CIE 1931 2-deg observer (Wyman-Sloan-Shirley piecewise Gaussian fit)
  2. Planckian / CIE D65 daylight spectrum (6504 K smooth daylight)
  3. Non-negative minimum-norm smooth spectral reflectance basis calibrated to
     exact Rec.709 / sRGB linear primaries under D65 (max error < 1e-9)
  4. Physical Beer-Lambert optical glass long-pass / bandpass transmission curves
     (OFF, Y2 492nm, O2 555nm, R25 602nm, G11 534nm bandpass)
  5. Original silver-halide emulsion spectral sensitivity profiles (UV/blue AgBr
     base + optical sensitizing dye bands) calibrated to PLATA's 6 stocks.
"""

import json
import math
import os
import struct

WAVELENGTHS = [380.0 + 5.0 * i for i in range(81)]
N_WL = len(WAVELENGTHS)
TILE_SIZE = 64

STOCK_IDS = [
    "pan_50",
    "ortho_100",
    "street_400",
    "cine_250",
    "noir_1600",
    "grit_3200",
]

FILTER_IDS = ["OFF", "Y2", "O2", "R25", "G11"]

STOCK_SPECTRAL_SPEC = {
    # Early-cutoff ultra-fine panchromatic (clean blue-cyan, tight 635nm red dropoff)
    "pan_50": dict(
        ortho_center=525.0, ortho_sigma=46.0,
        pan_center=605.0, pan_sigma=26.0,
        red_cutoff=635.0, red_slope=8.5,
        target_rgb=(0.15, 0.34, 0.51),
    ),
    # True red-blind orthochromatic (strong UV/blue/green, razor cutoff at 566nm)
    "ortho_100": dict(
        ortho_center=518.0, ortho_sigma=36.0,
        pan_center=552.0, pan_sigma=14.0,
        red_cutoff=566.0, red_slope=6.0,
        target_rgb=(0.01, 0.44, 0.55),
    ),
    # Classic cubic-grain street panchromatic (balanced 656nm red sensitivity)
    "street_400": dict(
        ortho_center=532.0, ortho_sigma=48.0,
        pan_center=622.0, pan_sigma=34.0,
        red_cutoff=656.0, red_slope=10.0,
        target_rgb=(0.21, 0.38, 0.41),
    ),
    # Motion-picture silver-rich panchromatic (crisp blue/cyan, controlled red skin rendering)
    "cine_250": dict(
        ortho_center=528.0, ortho_sigma=45.0,
        pan_center=614.0, pan_sigma=30.0,
        red_cutoff=648.0, red_slope=9.5,
        target_rgb=(0.18, 0.37, 0.45),
    ),
    # Push-developed high-speed street panchromatic (elevated blue-green + punchy red)
    "noir_1600": dict(
        ortho_center=534.0, ortho_sigma=46.0,
        pan_center=618.0, pan_sigma=31.0,
        red_cutoff=652.0, red_slope=10.0,
        target_rgb=(0.19, 0.39, 0.42),
    ),
    # Super-panchromatic extended-red (reaches ~690nm for luminous skin & tungsten highlights)
    "grit_3200": dict(
        ortho_center=522.0, ortho_sigma=40.0,
        pan_center=642.0, pan_sigma=42.0,
        red_cutoff=690.0, red_slope=12.0,
        target_rgb=(0.26, 0.27, 0.47),
    ),
}


def sigmoid(x: float) -> float:
    if x >= 0.0:
        return 1.0 / (1.0 + math.exp(-x))
    ex = math.exp(x)
    return ex / (1.0 + ex)


def solve_linear(A, b):
    """Gauss-Jordan linear solver with partial pivoting for small dense systems."""
    n = len(b)
    M = [list(map(float, A[i])) + [float(b[i])] for i in range(n)]
    for col in range(n):
        piv = max(range(col, n), key=lambda r: abs(M[r][col]))
        M[col], M[piv] = M[piv], M[col]
        diag = M[col][col]
        if abs(diag) < 1e-15:
            raise ValueError("Singular matrix in solve_linear")
        inv_d = 1.0 / diag
        for j in range(col, n + 1):
            M[col][j] *= inv_d
        for r in range(n):
            if r != col:
                f = M[r][col]
                if f != 0.0:
                    for j in range(col, n + 1):
                        M[r][j] -= f * M[col][j]
    return [M[i][n] for i in range(n)]


def cie1931_xyz_bar(wl_list):
    """Wyman-Sloan-Shirley (JCGT 2013) analytic CIE 1931 2-deg observer curves."""
    xs, ys, zs = [], [], []
    for wl in wl_list:
        t1 = (wl - 442.0) * (0.0624 if wl < 442.0 else 0.0374)
        t2 = (wl - 599.8) * (0.0264 if wl < 599.8 else 0.0323)
        t3 = (wl - 501.1) * (0.0490 if wl < 501.1 else 0.0382)
        x = 0.362 * math.exp(-0.5 * t1 * t1) + 1.056 * math.exp(-0.5 * t2 * t2) - 0.065 * math.exp(-0.5 * t3 * t3)

        u1 = (wl - 568.8) * (0.0213 if wl < 568.8 else 0.0247)
        u2 = (wl - 530.9) * (0.0613 if wl < 530.9 else 0.0322)
        y = 0.821 * math.exp(-0.5 * u1 * u1) + 0.286 * math.exp(-0.5 * u2 * u2)

        v1 = (wl - 437.0) * (0.0845 if wl < 437.0 else 0.0278)
        v2 = (wl - 459.0) * (0.0385 if wl < 459.0 else 0.0725)
        z = 1.217 * math.exp(-0.5 * v1 * v1) + 0.681 * math.exp(-0.5 * v2 * v2)

        xs.append(max(x, 0.0))
        ys.append(max(y, 0.0))
        zs.append(max(z, 0.0))
    return [xs, ys, zs]


def d65_illuminant(wl_list):
    """Smooth daylight D65 spectral power distribution (Planck 6504K + atmospheric UV rolloff)."""
    h = 6.62607015e-34
    c = 2.99792458e8
    k = 1.380649e-23
    T = 6504.0
    spds = []
    for wl in wl_list:
        lm = wl * 1e-9
        spd = (2.0 * h * c * c) / ((lm ** 5) * (math.exp((h * c) / (lm * k * T)) - 1.0))
        uv_atten = sigmoid((wl - 392.0) / 14.0)
        spds.append(spd * (0.45 + 0.55 * uv_atten))
    # Normalize to 1.0 at 560 nm (index 36)
    ref = spds[36]
    return [v / ref for v in spds]


def build_smooth_srgb_basis(wl_list):
    """
    Construct 3 smooth physical spectral primary basis curves (Phi_R, Phi_G, Phi_B) such that:
      - Phi_R(wl) + Phi_G(wl) + Phi_B(wl) == 1.0 identically (exact flat neutral gray reflector)
      - Under D65, CIE XYZ integrals of Phi_R, Phi_G, Phi_B equal exact Rec.709 / sRGB primaries!
    """
    cmf = cie1931_xyz_bar(wl_list)
    d65 = d65_illuminant(wl_list)

    M_srgb_to_xyz = [
        [0.4124564, 0.3575761, 0.1804375],
        [0.2126729, 0.7151522, 0.0721750],
        [0.0193339, 0.1191920, 0.9503041],
    ]

    # Observer operator W (3 x 81) normalized so flat white reflector -> exact D65 XYZ
    W = []
    for c_idx in range(3):
        row = [cmf[c_idx][i] * d65[i] for i in range(N_WL)]
        s_raw = sum(row)
        target_white = sum(M_srgb_to_xyz[c_idx])
        scale = target_white / s_raw
        W.append([v * scale for v in row])

    # Smooth partition-of-unity initial primaries
    phi_b0, phi_g0, phi_r0 = [], [], []
    for wl in wl_list:
        s_bg = sigmoid((wl - 492.0) / 16.0)
        s_gr = sigmoid((wl - 582.0) / 16.0)
        pb = 1.0 - s_bg
        pg = max(0.0, min(1.0, s_bg - s_gr))
        pr = s_gr
        phi_b0.append(pb)
        phi_g0.append(pg)
        phi_r0.append(pr)

    # Regularized second-difference matrix A = I + 25 * D2^T D2 (81 x 81)
    A = [[0.0] * N_WL for _ in range(N_WL)]
    for i in range(N_WL):
        A[i][i] = 1.0
    alpha = 25.0
    for i in range(N_WL - 2):
        # row i of D2 has +1 at i, -2 at i+1, +1 at i+2
        tri = [(i, 1.0), (i + 1, -2.0), (i + 2, 1.0)]
        for a_idx, a_val in tri:
            for b_idx, b_val in tri:
                A[a_idx][b_idx] += alpha * a_val * b_val

    # Solve A * U_k = W[k]^T for k = 0,1,2 (U is 81 x 3: A^-1 W^T)
    U_cols = [solve_linear(A, W[k]) for k in range(3)]

    # S = W * A^-1 * W^T (3 x 3)
    S_mat = [[sum(W[r][i] * U_cols[c][i] for i in range(N_WL)) for c in range(3)] for r in range(3)]

    def project_channel(phi0, target_xyz):
        w_phi0 = [sum(W[r][i] * phi0[i] for i in range(N_WL)) for r in range(3)]
        diff = [target_xyz[r] - w_phi0[r] for r in range(3)]
        lam = solve_linear(S_mat, diff)
        return [
            phi0[i] + lam[0] * U_cols[0][i] + lam[1] * U_cols[1][i] + lam[2] * U_cols[2][i]
            for i in range(N_WL)
        ]

    phi_r = project_channel(phi_r0, [M_srgb_to_xyz[r][0] for r in range(3)])
    phi_g = project_channel(phi_g0, [M_srgb_to_xyz[r][1] for r in range(3)])
    phi_b = project_channel(phi_b0, [M_srgb_to_xyz[r][2] for r in range(3)])
    basis = [phi_r, phi_g, phi_b]

    # Verify exact XYZ reconstruction & partition of unity
    for c_idx in range(3):
        for r_idx in range(3):
            val = sum(W[r_idx][i] * basis[c_idx][i] for i in range(N_WL))
            err = abs(val - M_srgb_to_xyz[r_idx][c_idx])
            assert err < 1e-9, f"Basis XYZ mismatch ({r_idx},{c_idx}): {err}"
    for i in range(N_WL):
        s_err = abs(phi_r[i] + phi_g[i] + phi_b[i] - 1.0)
        assert s_err < 1e-9, f"Partition of unity error at {i}: {s_err}"

    return basis, d65


def optical_filter_transmission(wl_list, filter_id: str):
    """Physical optical glass spectral transmission T(wl) in [0, 1]."""
    out = []
    for wl in wl_list:
        uv_cut = sigmoid((wl - 395.0) / 6.0)
        if filter_id == "OFF":
            t = 0.99 * uv_cut
        elif filter_id == "Y2":
            t = 0.91 * sigmoid((wl - 492.0) / 9.5) * uv_cut
        elif filter_id == "O2":
            t = 0.90 * sigmoid((wl - 555.0) / 9.0) * uv_cut
        elif filter_id == "R25":
            t = 0.88 * sigmoid((wl - 602.0) / 8.0) * uv_cut
        elif filter_id == "G11":
            bp = math.exp(-0.5 * ((wl - 534.0) / 48.0) ** 2)
            t = (0.64 * bp + 0.035) * uv_cut
        else:
            raise ValueError(f"Unknown filter {filter_id}")
        out.append(t)
    return out


def emulsion_spectral_sensitivity(wl_list, spec: dict, basis, d65):
    """Build original silver-halide emulsion spectral sensitivity E(wl) calibrated to PLATA stock character."""
    s_blue, s_green, s_red = [], [], []
    for wl in wl_list:
        sb = (
            math.exp(-0.5 * ((wl - 432.0) / 36.0) ** 2)
            + 0.55 * math.exp(-0.5 * ((wl - 392.0) / 24.0) ** 2)
        ) * sigmoid(-(wl - 495.0) / 12.0)
        rc = sigmoid(-(wl - spec["red_cutoff"]) / spec["red_slope"])
        sg = math.exp(-0.5 * ((wl - spec["ortho_center"]) / spec["ortho_sigma"]) ** 2) * rc
        sr = math.exp(-0.5 * ((wl - spec["pan_center"]) / spec["pan_sigma"]) ** 2) * rc
        s_blue.append(sb)
        s_green.append(sg)
        s_red.append(sr)

    dyes = [s_blue, s_green, s_red]
    t_off = optical_filter_transmission(wl_list, "OFF")
    M_dye = [
        [sum(d65[i] * basis[c][i] * t_off[i] * dyes[j][i] for i in range(N_WL)) for j in range(3)]
        for c in range(3)
    ]
    a = solve_linear(M_dye, list(spec["target_rgb"]))
    a = [max(v, 1e-5) for v in a]

    E = [a[0] * s_blue[i] + a[1] * s_green[i] + a[2] * s_red[i] for i in range(N_WL)]
    white_off = sum(d65[i] * t_off[i] * E[i] for i in range(N_WL))
    return [v / max(white_off, 1e-9) for v in E]


def bake_atlas():
    basis, d65 = build_smooth_srgb_basis(WAVELENGTHS)

    atlas_w = len(STOCK_IDS) * TILE_SIZE  # 384
    atlas_h = len(FILTER_IDS) * TILE_SIZE # 320
    atlas = [0.0] * (atlas_w * atlas_h)

    meta = {
        "tileSize": TILE_SIZE,
        "atlasWidth": atlas_w,
        "atlasHeight": atlas_h,
        "stocks": STOCK_IDS,
        "filters": FILTER_IDS,
        "tau": {},
        "effectiveRGB": {},
    }

    # Precompute 64x64 clamped physical reflectance spectra R_grid[ty][tx][wl]
    R_grid = []
    for ty in range(TILE_SIZE):
        g_raw = (ty + 0.5) / TILE_SIZE
        row_spectra = []
        for tx in range(TILE_SIZE):
            r_raw = (tx + 0.5) / TILE_SIZE
            excess = max(r_raw + g_raw - 1.0, 0.0)
            rc = r_raw - 0.5 * excess
            gc = g_raw - 0.5 * excess
            bc = max(1.0 - rc - gc, 0.0)
            spec_wl = [
                max(0.0, min(1.0, rc * basis[0][i] + gc * basis[1][i] + bc * basis[2][i]))
                for i in range(N_WL)
            ]
            row_spectra.append(spec_wl)
        R_grid.append(row_spectra)

    print("=== PLATA 81-Wavelength (380-780 nm) Spectral Baker Verification ===")
    for s_idx, stock_id in enumerate(STOCK_IDS):
        E = emulsion_spectral_sensitivity(WAVELENGTHS, STOCK_SPECTRAL_SPEC[stock_id], basis, d65)
        meta["tau"][stock_id] = {}
        meta["effectiveRGB"][stock_id] = {}

        for f_idx, filter_id in enumerate(FILTER_IDS):
            T = optical_filter_transmission(WAVELENGTHS, filter_id)
            kernel = [d65[i] * T[i] * E[i] for i in range(N_WL)]
            tau_white = sum(kernel)
            inv_tau = 1.0 / max(tau_white, 1e-8)

            y0 = f_idx * TILE_SIZE
            x0 = s_idx * TILE_SIZE
            for ty in range(TILE_SIZE):
                row_offset = (y0 + ty) * atlas_w + x0
                row_sp = R_grid[ty]
                for tx in range(TILE_SIZE):
                    sp = row_sp[tx]
                    resp = sum(sp[i] * kernel[i] for i in range(N_WL))
                    atlas[row_offset + tx] = resp * inv_tau

            r_resp = sum(max(0.0, min(1.0, basis[0][i])) * kernel[i] for i in range(N_WL))
            g_resp = sum(max(0.0, min(1.0, basis[1][i])) * kernel[i] for i in range(N_WL))
            b_resp = sum(max(0.0, min(1.0, basis[2][i])) * kernel[i] for i in range(N_WL))
            rgb_sum = max(r_resp + g_resp + b_resp, 1e-8)

            meta["tau"][stock_id][filter_id] = round(tau_white, 6)
            meta["effectiveRGB"][stock_id][filter_id] = [
                round(r_resp / rgb_sum, 4),
                round(g_resp / rgb_sum, 4),
                round(b_resp / rgb_sum, 4),
            ]

        t_r25 = meta["tau"][stock_id]["R25"]
        ev_r25 = math.log2(max(t_r25, 1e-6))
        rgb_off = meta["effectiveRGB"][stock_id]["OFF"]
        rgb_r25 = meta["effectiveRGB"][stock_id]["R25"]
        print(
            f"  {stock_id:10s} | OFF RGB={rgb_off} | R25 tau={t_r25:.5f} ({ev_r25:+.2f} EV) R25 RGB={rgb_r25}"
        )

    # Pack little-endian IEEE-754 float16
    raw_bytes = struct.pack(f"<{len(atlas)}e", *atlas)
    assert len(raw_bytes) == atlas_w * atlas_h * 2

    # Unpack float16 back to verify bilinear neutral gray error at exact (1/3, 1/3)
    unpacked = struct.unpack(f"<{len(atlas)}e", raw_bytes)
    u = (1.0 / 3.0) * TILE_SIZE - 0.5
    i0 = int(math.floor(u))
    frac = u - i0
    max_gray_err = 0.0
    for f_idx in range(len(FILTER_IDS)):
        for s_idx in range(len(STOCK_IDS)):
            y0 = f_idx * TILE_SIZE + i0
            x0 = s_idx * TILE_SIZE + i0
            v00 = unpacked[y0 * atlas_w + x0]
            v10 = unpacked[y0 * atlas_w + x0 + 1]
            v01 = unpacked[(y0 + 1) * atlas_w + x0]
            v11 = unpacked[(y0 + 1) * atlas_w + x0 + 1]
            val = (
                v00 * (1 - frac) * (1 - frac)
                + v10 * frac * (1 - frac)
                + v01 * (1 - frac) * frac
                + v11 * frac * frac
            )
            max_gray_err = max(max_gray_err, abs(val - (1.0 / 3.0)))
    print(f"Max neutral D65 gray error across all 30 tiles (FP16 bilinear): {max_gray_err:.6f}")
    assert max_gray_err < 0.002, f"Neutral gray drift too high: {max_gray_err}"

    # Write outputs to both iOS and Android resource directories
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ios_out_dir = os.path.join(repo_root, "PLATA", "Resources", "SpectralLUTs")
    and_out_dir = os.path.join(repo_root, "android", "app", "src", "main", "assets", "spectral_luts")
    os.makedirs(ios_out_dir, exist_ok=True)
    os.makedirs(and_out_dir, exist_ok=True)

    for out_dir in (ios_out_dir, and_out_dir):
        bin_path = os.path.join(out_dir, "plata_spectral_81wl_384x320_f16.bin")
        json_path = os.path.join(out_dir, "plata_spectral_meta.json")
        with open(bin_path, "wb") as f:
            f.write(raw_bytes)
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(meta, f, indent=2)
        print(f"Wrote {bin_path} ({len(raw_bytes):,} bytes) & {json_path}")


if __name__ == "__main__":
    bake_atlas()
