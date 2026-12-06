#!/usr/bin/env python3
"""
AG47 v2.2.1 Collectible 35mm Film Box & Clean Canister Asset Pipeline
1. Preserves 100% authentic photographic studio renders of all 11 35mm boxes & metal canisters.
2. Cleanly removes synthetic front-facing DX conductive checkerboards (real 35mm DX codes
   live on the rear door-facing side of the canister; the hero front stays minimalist Swiss matte).
3. Normalizes scale, baseline alignment, and uniform #16171B darkroom studio backdrop across
   all 11 assets and exports slim Retina assets to both iOS and Android.
"""
import json
import math
import os
import random
from PIL import Image, ImageDraw

SRC_DIR = "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4"
IOS_XCASSETS = "/Users/tusun/Downloads/plata/PLATA/Resources/Assets.xcassets"
ANDROID_DRAWABLE = "/Users/tusun/Downloads/plata/android/app/src/main/res/drawable-nodpi"

# (slug, source_filename, clean_spec=(x0,y0,x1,y1, sample_pt_x, sample_pt_y, cyl_cx, cyl_r, grain_std), crop_norm)
SPECS = [
    ("pan_50",           "v22_box_01_pan_50_1796552929587.jpg",       None,                                                              (0.08, 0.05, 0.94, 0.96)),
    ("ortho_100",        "v22_box_02_ortho_100.jpg",                  (0.706, 0.425, 0.802, 0.815, 0.703, 0.560, 0.708, 0.116, 2.2),     (0.07, 0.05, 0.94, 0.96)),
    ("street_400",       "v22_box_03_street_400_1796552936024.jpg",   None,                                                              (0.07, 0.04, 0.94, 0.96)),
    ("cine_250",         "v221_box_04_cine_250_purebw.png",           (0.675, 0.642, 0.808, 0.804, 0.650, 0.500, 0.728, 0.105, 2.5),     (0.12, 0.14, 0.90, 0.87)),
    ("noir_1600",        "v22_box_05_noir_1600.png",                  (0.708, 0.428, 0.786, 0.746, 0.698, 0.500, 0.705, 0.095, 1.8),     (0.11, 0.11, 0.89, 0.86)),
    ("grit_3200",        "v22_box_06_grit_3200_1796552988517.jpg",    (0.800, 0.470, 0.844, 0.842, 0.785, 0.600, 0.735, 0.116, 5.5),     (0.09, 0.06, 0.93, 0.96)),
    ("deep_sky_r25",     "v22_box_07_deep_sky_r25_1796552924525.jpg", None,                                                              (0.08, 0.07, 0.94, 0.96)),
    ("selenium_gallery", "v22_box_08_selenium.png",                   (0.704, 0.440, 0.784, 0.785, 0.688, 0.640, 0.692, 0.102, 2.6),     (0.13, 0.13, 0.88, 0.88)),
    ("warm_baryta",      "v22_box_09_baryta.png",                     (0.672, 0.530, 0.750, 0.752, 0.660, 0.640, 0.662, 0.092, 2.4),     (0.13, 0.12, 0.88, 0.88)),
    ("high_key_air",     "v221_box_10_air_100_clear.png",             (0.694, 0.562, 0.776, 0.788, 0.690, 0.660, 0.690, 0.102, 2.6),     (0.16, 0.11, 0.88, 0.89)),
    ("custom_lab",       "v22_box_11_custom_lab.png",                 (0.680, 0.460, 0.742, 0.784, 0.655, 0.445, 0.642, 0.100, 2.4),     (0.18, 0.14, 0.85, 0.88)),
]


def erase_dx_with_native_wrap(im: Image.Image, clean_spec: tuple):
    """
    Replaces front-facing DX checkerboards cleanly with continuous cylindrically shaded
    matte wrap paper matching the canister's exact sampled RGB, vertical tone gradient,
    and organic paper micro-grain — zero tiling artifacts, zero harsh seams.
    """
    x0f, y0f, x1f, y1f, spxf, spyf, cxf, rf, grain_std = clean_spec
    w, h = im.size
    x0, y0 = int(round(x0f * w)), int(round(y0f * h))
    x1, y1 = int(round(x1f * w)), int(round(y1f * h))
    spx_i, spy_i = int(round(spxf * w)), int(round(spyf * h))
    cx = cxf * w
    R = max(20.0, rf * w)

    src = im.copy()
    spx = src.load()
    px = im.load()
    rng = random.Random(x0 * 31 + y0 * 17)

    # Sample a clean 5x5 patch of the canister's true matte wrap background
    rs, gs, bs = [], [], []
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            r, g, b = spx[max(0, min(w - 1, spx_i + dx)), max(0, min(h - 1, spy_i + dy))]
            rs.append(r); gs.append(g); bs.append(b)
    rs.sort(); gs.sort(); bs.sort()
    base_r, base_g, base_b = rs[len(rs) // 2], gs[len(gs) // 2], bs[len(bs) // 2]

    # Sample vertical lighting trend from top and bottom of clean wrap above/below the erased rect
    def lum_at(ax: int, ay: int) -> float:
        r, g, b = spx[max(0, min(w - 1, ax)), max(0, min(h - 1, ay))]
        return 0.2126 * r + 0.7152 * g + 0.0722 * b

    u_ref = max(-0.92, min(0.92, (spx_i - cx) / R))
    th_ref = math.asin(u_ref)
    light_ref = max(0.28, 0.42 + 0.58 * max(0.0, math.cos(th_ref + 0.18)))

    # Also measure real right-side luminance just above y0 (if inside wrap) to calibrate exact real falloff!
    probe_y = max(0, y0 - 4)
    l_left = lum_at(max(0, x0 - 3), probe_y)
    l_right = lum_at(min(w - 1, x1 - 4), probe_y)
    use_real_slope = (l_left > 15 and l_right > 10 and abs(l_left - l_right) < 95)

    feather = 7.0
    span_x = max(1.0, float(x1 - x0))
    span_y = max(1.0, float(y1 - y0))

    for y in range(y0, min(h, y1)):
        ty = (y - y0) / span_y
        vert_k = 1.02 - 0.06 * ty
        fy = min((y - y0 + 1) / feather, (y1 - y) / feather, 1.0)
        for x in range(x0, min(w, x1)):
            tx = (x - x0) / span_x
            if use_real_slope:
                # Smoothly match the actual photographed horizontal shading gradient on this canister
                target_l = l_left * (1.0 - tx) + l_right * tx
                base_l = max(1.0, 0.2126 * base_r + 0.7152 * base_g + 0.0722 * base_b)
                ratio = max(0.55, min(1.18, (target_l / base_l) * vert_k))
            else:
                u = max(-0.96, min(0.96, (x - cx) / R))
                th = math.asin(u)
                light_x = max(0.24, 0.42 + 0.58 * max(0.0, math.cos(th + 0.18)))
                ratio = max(0.55, min(1.10, (light_x / light_ref) * vert_k))

            gn = rng.gauss(0.0, grain_std)
            nr = max(0, min(255, int(base_r * ratio + gn)))
            ng = max(0, min(255, int(base_g * ratio + gn)))
            nb = max(0, min(255, int(base_b * ratio + gn)))

            fx = min((x - x0 + 1) / feather, (x1 - x) / feather, 1.0)
            a = min(fx, fy)
            if a < 0.999:
                or_, og_, ob_ = px[x, y]
                px[x, y] = (
                    int(or_ * (1.0 - a) + nr * a),
                    int(og_ * (1.0 - a) + ng * a),
                    int(ob_ * (1.0 - a) + nb * a),
                )
            else:
                px[x, y] = (nr, ng, nb)


def normalize_frame(im: Image.Image, crop_norm: tuple[float, float, float, float], target_w: int = 560, target_h: int = 420) -> Image.Image:
    w, h = im.size
    bg_samples = [
        im.getpixel((8, 8)),
        im.getpixel((w - 9, 8)),
        im.getpixel((8, h - 9)),
        im.getpixel((w - 9, h - 9)),
    ]
    bg_r = sum(c[0] for c in bg_samples) // 4
    bg_g = sum(c[1] for c in bg_samples) // 4
    bg_b = sum(c[2] for c in bg_samples) // 4

    fx0, fy0, fx1, fy1 = crop_norm
    cropped = im.crop((int(w * fx0), int(h * fy0), int(w * fx1), int(h * fy1)))
    target_bg = (22, 23, 27)
    dr = target_bg[0] - bg_r
    dg = target_bg[1] - bg_g
    db = target_bg[2] - bg_b
    cw, ch = cropped.size
    out_canvas = Image.new("RGB", (target_w, target_h), target_bg)

    scale = min((target_w * 0.96) / cw, (target_h * 0.93) / ch)
    nw, nh = int(round(cw * scale)), int(round(ch * scale))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)

    feather = Image.new("L", (nw, nh), 255)
    fdraw = ImageDraw.Draw(feather)
    fade_px = 18
    for i in range(fade_px):
        alpha = int(255 * (i + 1) / fade_px)
        fdraw.rectangle([i, i, nw - 1 - i, nh - 1 - i], outline=alpha)

    if abs(dr) + abs(dg) + abs(db) > 0:
        rpx = resized.load()
        for yy in range(nh):
            for xx in range(nw):
                r, g, b = rpx[xx, yy]
                dist = abs(r - bg_r) + abs(g - bg_g) + abs(b - bg_b)
                if dist < 24:
                    w_blend = 1.0 - (dist / 24.0)
                    rpx[xx, yy] = (
                        max(0, min(255, int(r + dr * w_blend))),
                        max(0, min(255, int(g + dg * w_blend))),
                        max(0, min(255, int(b + db * w_blend))),
                    )

    ox = (target_w - nw) // 2
    oy = int(target_h * 0.965) - nh
    out_canvas.paste(resized, (ox, oy), feather)
    return out_canvas


def write_ios_imageset(slug: str, img: Image.Image):
    folder = os.path.join(IOS_XCASSETS, f"film_box_{slug}.imageset")
    os.makedirs(folder, exist_ok=True)
    fname = f"film_box_{slug}@3x.jpg"
    img.save(os.path.join(folder, fname), format="JPEG", quality=92, optimize=True, subsampling=0)
    contents = {
        "images": [{"filename": fname, "idiom": "universal", "scale": "3x"}],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(folder, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump(contents, f, indent=2)


def write_android_drawable(slug: str, img: Image.Image):
    os.makedirs(ANDROID_DRAWABLE, exist_ok=True)
    out_path = os.path.join(ANDROID_DRAWABLE, f"film_box_{slug}.webp")
    img.save(out_path, format="WEBP", quality=90, method=6)


def main():
    cols, rows = 4, 3
    cw, ch = 560, 420
    proof_sheet = Image.new("RGB", (cols * cw, rows * ch), (16, 17, 20))
    canister_sheet = Image.new("RGB", (cols * 320, rows * 320), (16, 17, 20))

    total_ios = 0
    total_and = 0

    for idx, (slug, fname, clean_spec, crop_norm) in enumerate(SPECS):
        src_path = os.path.join(SRC_DIR, fname)
        im = Image.open(src_path).convert("RGB")
        if clean_spec is not None:
            erase_dx_with_native_wrap(im, clean_spec)

        w, h = im.size
        zcrop = im.crop((int(w * 0.56), int(h * 0.34), int(w * 0.89), int(h * 0.88))).resize((320, 320), Image.Resampling.LANCZOS)
        r, c = divmod(idx, cols)
        canister_sheet.paste(zcrop, (c * 320, r * 320))

        norm = normalize_frame(im, crop_norm, cw, ch)
        write_ios_imageset(slug, norm)
        write_android_drawable(slug, norm)

        ios_sz = os.path.getsize(os.path.join(IOS_XCASSETS, f"film_box_{slug}.imageset", f"film_box_{slug}@3x.jpg"))
        and_sz = os.path.getsize(os.path.join(ANDROID_DRAWABLE, f"film_box_{slug}.webp"))
        total_ios += ios_sz
        total_and += and_sz
        print(f"[OK] {slug:18s} clean={'YES' if clean_spec else 'NATIVE'}  iOS={ios_sz//1024:2d}KB  Android={and_sz//1024:2d}KB")
        proof_sheet.paste(norm, (c * cw, r * ch))

    proof_sheet.save("/tmp/ag47_v221_all11_clean.jpg", quality=92)
    canister_sheet.save("/tmp/ag47_v221_canisters_clean.jpg", quality=92)
    print(f"\nDONE! Total iOS: {total_ios/1024:.1f} KB | Total Android WebP: {total_and/1024:.1f} KB")


if __name__ == "__main__":
    main()
