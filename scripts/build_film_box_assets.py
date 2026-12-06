#!/usr/bin/env python3
"""
AG47 v2.2.0 Collectible 35mm Film Box & Canister Asset Pipeline
1. Stamps 100% ANSI/ISO 1007 bit-accurate 2x6 conductive brushed-silver & matte-black
   DX Camera Auto Sensing (CAS) grids onto every canister (cylindrically shaded!).
2. Auto-normalizes subject scale, baseline alignment, and uniform #16171B darkroom
   studio backdrop across all 11 assets so the 10-film catalog scrolls like a unified
   physical shelf.
3. Exports optimized @3x assets to both:
   - iOS: PLATA/Resources/Assets.xcassets/film_box_<id>.imageset/
   - Android: android/app/src/main/res/drawable-nodpi/film_box_<id>.webp
4. Generates visual QC contact sheet & zoomed DX verification grid.
"""
import json
import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter, ImageChops

SRC_DIR = "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4"
IOS_XCASSETS = "/Users/tusun/Downloads/plata/PLATA/Resources/Assets.xcassets"
ANDROID_DRAWABLE = "/Users/tusun/Downloads/plata/android/app/src/main/res/drawable-nodpi"

# Exact ANSI/ISO 1007 DX CAS truth table (1 = Conductive Bare Silver Metal, 0 = Matte Black Paint)
# Row 1 (Left Col top->bottom): [G1, S1, S2, S3, S4, S5]
DX_ISO_ROW1 = {
    50:     [1, 1, 0, 0, 1, 0],  # ISO 50/18°
    100:    [1, 0, 1, 0, 1, 0],  # ISO 100/21°
    200:    [1, 1, 1, 0, 1, 0],  # ISO 200/24°
    250:    [1, 1, 1, 0, 0, 1],  # ISO 250/25°
    400:    [1, 0, 0, 1, 1, 0],  # ISO 400/27°
    1600:   [1, 0, 1, 1, 1, 0],  # ISO 1600/33°
    3200:   [1, 1, 1, 1, 1, 0],  # ISO 3200/36°
    0:      [1, 0, 0, 0, 0, 0],  # Official ANSI "Custom 1"
}
# Row 2 (Right Col top->bottom): [G2, L1, L2, L3, T1, T2] — all 36 exposures (L1=0, L2=0, L3=1)
DX_ROW2_PRECISION = [1, 0, 0, 1, 1, 0]  # 36 exp, ±1 stop latitude
DX_ROW2_WIDE      = [1, 0, 0, 1, 1, 1]  # 36 exp, +3/-1 stop wide B&W latitude

# (asset_slug, source_filename, iso, wide_lat, dx_norm_box=(x0, y0, x1, y1), cyl_edge_right)
SPECS = [
    ("pan_50",           "v22_box_01_pan_50_1796552929587.jpg",       50,   False, (0.781, 0.453, 0.824, 0.838), True,  (0.08, 0.05, 0.94, 0.96)),
    ("ortho_100",        "v22_box_02_ortho_100.jpg",                 100,   False, (0.713, 0.435, 0.772, 0.785), False, (0.07, 0.05, 0.94, 0.96)),
    ("street_400",       "v22_box_03_street_400_1796552936024.jpg",  400,   True,  (0.773, 0.380, 0.825, 0.718), True,  (0.07, 0.04, 0.94, 0.96)),
    ("cine_250",         "v22_box_04_cine_250.png",                  250,   True,  (0.665, 0.456, 0.742, 0.768), False, (0.16, 0.14, 0.86, 0.86)),
    ("noir_1600",        "v22_box_05_noir_1600.png",                1600,   True,  (0.714, 0.438, 0.770, 0.732), False, (0.11, 0.11, 0.89, 0.86)),
    ("grit_3200",        "v22_box_06_grit_3200_1796552988517.jpg",  3200,   True,  (0.808, 0.482, 0.842, 0.834), True,  (0.09, 0.06, 0.93, 0.96)),
    ("deep_sky_r25",     "v22_box_07_deep_sky_r25_1796552924525.jpg",200,   False, (0.806, 0.425, 0.842, 0.744), True,  (0.08, 0.07, 0.94, 0.96)),
    ("selenium_gallery", "v22_box_08_selenium.png",                  100,   False, (0.715, 0.485, 0.773, 0.772), False, (0.13, 0.13, 0.88, 0.88)),
    ("warm_baryta",      "v22_box_09_baryta.png",                    200,   True,  (0.694, 0.544, 0.742, 0.740), False, (0.13, 0.12, 0.88, 0.88)),
    ("high_key_air",     "v22_box_10_high_key_air_1796552925820.jpg",100,   False, (0.805, 0.480, 0.838, 0.778), True,  (0.08, 0.05, 0.94, 0.96)),
    ("custom_lab",       "v22_box_11_custom_lab.png",                  0,   True,  (0.683, 0.495, 0.732, 0.772), False, (0.18, 0.14, 0.85, 0.88)),
]


def render_cylindrical_dx_patch(pw: int, ph: int, row1: list[int], row2: list[int], cyl_edge_right: bool) -> Image.Image:
    """
    Renders a photorealistic 2x6 brushed-steel & matte-black conductive DX contact grid
    with authentic cylindrical curvature shading, horizontal lathe micro-brushing,
    subtle bevel seams between contacts, and soft edge anti-aliasing.
    """
    ss = 2
    W, H = pw * ss, ph * ss
    patch = Image.new("RGB", (W, H), (16, 17, 19))
    px = patch.load()
    rng = random.Random(4700 + sum(b * (i + 1) for i, b in enumerate(row1 + row2)))

    # Subtle 1px dark conductive border + internal contact grid dividers
    pad_x = max(2, int(W * 0.04))
    pad_y = max(2, int(H * 0.015))
    inner_w = W - 2 * pad_x
    inner_h = H - 2 * pad_y
    col_w = inner_w / 2.0
    row_h = inner_h / 6.0

    # Pre-generate brushed horizontal metal noise lines
    row_brush = [rng.uniform(-9.0, 9.0) for _ in range(H)]

    for y in range(H):
        # Subtle vertical studio gradient (slightly brighter toward top studio key light)
        v_t = y / max(H - 1, 1)
        vert_light = 1.06 - 0.14 * v_t

        ry_f = (y - pad_y) / row_h
        r_idx = int(math.floor(ry_f))
        in_y = (0 <= r_idx < 6) and ((ry_f - r_idx) > 0.045) and ((ry_f - r_idx) < 0.955)

        for x in range(W):
            u_t = x / max(W - 1, 1)
            # Cylindrical specular light curve:
            # If the DX strip is near the far right edge of the canister, curvature rolls off toward the right
            if cyl_edge_right:
                cyl_shade = 1.08 - 0.42 * (u_t ** 1.35) + 0.14 * math.exp(-((u_t - 0.22) / 0.22) ** 2)
            else:
                # Near center-right of canister: rich glossy highlight peak around u=0.35
                cyl_shade = 0.78 + 0.40 * math.exp(-((u_t - 0.35) / 0.38) ** 2) - 0.20 * (u_t ** 2)

            cx_f = (x - pad_x) / col_w
            c_idx = int(math.floor(cx_f))
            in_x = (0 <= c_idx < 2) and ((cx_f - c_idx) > 0.04) and ((cx_f - c_idx) < 0.96)

            if in_x and in_y:
                bit = row1[r_idx] if c_idx == 0 else row2[r_idx]
                if bit == 1:
                    # Bare brushed conductive silver steel
                    base = 204.0 * cyl_shade * vert_light + row_brush[y]
                    # Micro metallic grain
                    grain = rng.uniform(-3.0, 3.0)
                    r = int(max(35, min(248, base + grain - 1)))
                    g = int(max(35, min(248, base + grain)))
                    b = int(max(38, min(252, base + grain + 3)))
                    px[x, y] = (r, g, b)
                else:
                    # Matte insulated black enamel paint (very subtle cylindrical sheen)
                    base = 21.0 * (0.75 + 0.35 * cyl_shade) * vert_light + rng.uniform(-1.5, 1.5)
                    v = int(max(8, min(42, base)))
                    px[x, y] = (v, v, v + 2)
            else:
                # Thin dark seam between contacts
                v = int(max(10, min(28, 16 * cyl_shade)))
                px[x, y] = (v, v, v + 1)

    return patch.resize((pw, ph), Image.Resampling.LANCZOS)


def normalize_frame(im: Image.Image, crop_norm: tuple[float, float, float, float], target_w: int = 560, target_h: int = 420) -> Image.Image:
    """
    Crops cleanly to standardized physical box+canister proportions, matches studio
    background to uniform #16171B darkroom charcoal, and aligns all 11 to identical scale.
    """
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
    fname = f"film_box_{slug}@3x.png"
    # Save crisp high-quality JPEG or PNG? Xcode imageset supports PNG and JPG cleanly;
    # Use high-quality JPEG (Q=92, ~38KB) to keep total IPA super slim (<450KB for all 11)!
    fname = f"film_box_{slug}@3x.jpg"
    img.save(os.path.join(folder, fname), format="JPEG", quality=92, optimize=True, subsampling=0)
    contents = {
        "images": [
            {"filename": fname, "idiom": "universal", "scale": "3x"}
        ],
        "info": {"author": "xcode", "version": 1}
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
    dx_sheet = Image.new("RGB", (cols * 320, rows * 320), (16, 17, 20))

    total_ios = 0
    total_and = 0

    for idx, (slug, fname, iso, wide_lat, (nx0, ny0, nx1, ny1), cyl_right, crop_norm) in enumerate(SPECS):
        src_path = os.path.join(SRC_DIR, fname)
        im = Image.open(src_path).convert("RGB")
        w, h = im.size

        x0, y0 = int(round(w * nx0)), int(round(h * ny0))
        x1, y1 = int(round(w * nx1)), int(round(h * ny1))
        pw, ph = max(8, x1 - x0), max(24, y1 - y0)

        row1 = DX_ISO_ROW1[iso]
        row2 = DX_ROW2_WIDE if wide_lat else DX_ROW2_PRECISION
        dx_patch = render_cylindrical_dx_patch(pw, ph, row1, row2, cyl_right)

        # Soft 2px edge mask so DX strip melts naturally onto the canister wrap
        mask = Image.new("L", (pw, ph), 255)
        md = ImageDraw.Draw(mask)
        md.rectangle([0, 0, pw - 1, ph - 1], outline=140)
        im.paste(dx_patch, (x0, y0), mask)

        # Zoomed DX crop for verification
        zpad_x, zpad_y = int(pw * 1.4), int(ph * 0.28)
        zcrop = im.crop((max(0, x0 - zpad_x), max(0, y0 - zpad_y), min(w, x1 + zpad_x), min(h, y1 + zpad_y)))
        zcrop = zcrop.resize((320, 320), Image.Resampling.LANCZOS)
        zd = ImageDraw.Draw(zcrop)
        bits_str = "".join("S" if b else "B" for b in row1) + " | " + "".join("S" if b else "B" for b in row2)
        zd.rectangle([0, 290, 320, 320], fill=(12, 13, 16))
        zd.text((8, 298), f"{slug} ISO {iso or 'C1'}: {bits_str}", fill=(245, 225, 165))
        r, c = divmod(idx, cols)
        dx_sheet.paste(zcrop, (c * 320, r * 320))

        # Normalize framing & export to both platforms
        norm = normalize_frame(im, crop_norm, cw, ch)
        write_ios_imageset(slug, norm)
        write_android_drawable(slug, norm)

        ios_sz = os.path.getsize(os.path.join(IOS_XCASSETS, f"film_box_{slug}.imageset", f"film_box_{slug}@3x.jpg"))
        and_sz = os.path.getsize(os.path.join(ANDROID_DRAWABLE, f"film_box_{slug}.webp"))
        total_ios += ios_sz
        total_and += and_sz
        print(f"[OK] {slug:18s} ISO={iso:4d} DX={bits_str}  iOS={ios_sz//1024:2d}KB  Android={and_sz//1024:2d}KB")

        proof_sheet.paste(norm, (c * cw, r * ch))

    proof_sheet.save("/tmp/ag47_v220_all11_calibrated.jpg", quality=92)
    dx_sheet.save("/tmp/ag47_v220_dx_verify.jpg", quality=92)
    print(f"\nDONE! Total iOS assets: {total_ios/1024:.1f} KB | Total Android WebP: {total_and/1024:.1f} KB")


if __name__ == "__main__":
    main()
