#!/usr/bin/env python3
"""
Ultra-Minimalist Geometric Icon Generator for Campus Fight.

Generates:
  - assets/ui/ustc_emblem.png  (512x512 RGBA crisp minimalist emblem)
  - assets/ui/app_icon.ico     (16, 24, 32, 48, 64, 128, 256 px multi-res Windows icon)

Design:
  - Clean obsidian matte tile (#0D1117) with subtle 45-deg top-right & bottom-left tactical bevels
  - Bold razor-sharp white geometric "CF" monogram integrated with a clean precision sight notch
  - Single restrained champagne-gold (#E2AA42) focal reticle pip
  - Zero clutter, zero rings, zero text — reads crisply even at 16x16 taskbar scale.
"""

from __future__ import annotations

import struct
from pathlib import Path
from typing import List, Tuple

from PIL import Image, ImageDraw

ROOT_DIR = Path(__file__).resolve().parent.parent
EMBLEM_PATH = ROOT_DIR / "assets" / "ui" / "ustc_emblem.png"
ICO_PATH = ROOT_DIR / "assets" / "ui" / "app_icon.ico"

COL_TRANSPARENT = (0, 0, 0, 0)
COL_BG = (15, 19, 26, 255)          # Deep Matte Obsidian #0F131A
COL_BORDER = (46, 56, 72, 255)      # Subtle Gunmetal Edge
COL_WHITE = (246, 248, 252, 255)    # Stark Minimalist White #F6F8FC
COL_ACCENT = (226, 170, 66, 255)    # Single Restrained Brushed Gold Pip #E2AA42


def _chamfer_rect(x0: float, y0: float, x1: float, y1: float, cut: float) -> List[Tuple[float, float]]:
    return [
        (x0, y0),
        (x1 - cut, y0),
        (x1, y0 + cut),
        (x1, y1),
        (x0 + cut, y1),
        (x0, y1 - cut),
    ]


def render_minimalist_icon(size: int = 512) -> Image.Image:
    ss = 4
    w = size * ss
    s = w / 512.0

    img = Image.new("RGBA", (w, w), COL_TRANSPARENT)
    draw = ImageDraw.Draw(img, "RGBA")

    # 1. Clean Matte Obsidian Chamfered Square Tile (bold silhouette at 16px & 512px)
    pad = 24.0 * s
    cut = 64.0 * s
    tile = _chamfer_rect(pad, pad, w - pad, w - pad, cut)
    draw.polygon(tile, fill=COL_BG)

    # Subtle hairline architectural edge
    draw.line(tile + [tile[0]], fill=COL_BORDER, width=max(2, int(round(5.0 * s))))

    # 2. Ultra-Minimalist Geometric "CF" Monogram — crisp thick architectural bars
    # Shared vertical grid: top=136, bottom=376, stroke=46
    # Left "C" block (x: 112..252, clean angled open mouth on right)
    t = 44.0 * s
    y_top = 138.0 * s
    y_bot = 374.0 * s

    # C vertical spine + top/bottom arms (sharp tactical cut on outer corners)
    c_left = 108.0 * s
    c_right = 242.0 * s
    draw.polygon([
        (c_left + 16.0 * s, y_top),
        (c_right, y_top),
        (c_right, y_top + t),
        (c_left + t, y_top + t),
        (c_left + t, y_bot - t),
        (c_right, y_bot - t),
        (c_right, y_bot),
        (c_left, y_bot),
        (c_left, y_top + 16.0 * s),
    ], fill=COL_WHITE)

    # Right "F" block (x: 274..404) — clean paired geometry, chamfered top-right
    f_left = 274.0 * s
    f_right = 404.0 * s
    f_mid_y = 236.0 * s
    f_mid_right = 376.0 * s

    draw.polygon([
        (f_left, y_top),
        (f_right - 16.0 * s, y_top),
        (f_right, y_top + 16.0 * s),
        (f_right, y_top + t),
        (f_left + t, y_top + t),
        (f_left + t, f_mid_y),
        (f_mid_right, f_mid_y),
        (f_mid_right - 14.0 * s, f_mid_y + t),
        (f_left + t, f_mid_y + t),
        (f_left + t, y_bot),
        (f_left, y_bot),
    ], fill=COL_WHITE)

    # 3. Single Restrained Brushed-Gold Focal Pip (precision sight dot in C-cavity / bottom-right balance)
    # Clean diagonal gold slash/pip sitting in the lower-right negative space of "F"
    px0, py0 = 342.0 * s, 326.0 * s
    px1, py1 = 404.0 * s, 374.0 * s
    draw.polygon([
        (px0 + 14.0 * s, py0),
        (px1, py0),
        (px1, py1),
        (px0, py1),
    ], fill=COL_ACCENT)

    return img.resize((size, size), Image.Resampling.LANCZOS)


def save_multi_res_ico(base_img: Image.Image, ico_path: Path) -> None:
    sizes = [16, 24, 32, 48, 64, 128, 256]
    png_blobs: List[Tuple[int, bytes]] = []
    import io
    for sz in sizes:
        resized = base_img.resize((sz, sz), Image.Resampling.LANCZOS)
        buf = io.BytesIO()
        resized.save(buf, format="PNG")
        png_blobs.append((sz, buf.getvalue()))

    count = len(png_blobs)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    entries = bytearray()
    payload = bytearray()
    for sz, blob in png_blobs:
        dim = 0 if sz >= 256 else sz
        entries.extend(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(blob), offset))
        payload.extend(blob)
        offset += len(blob)

    ico_path.parent.mkdir(parents=True, exist_ok=True)
    ico_path.write_bytes(header + bytes(entries) + bytes(payload))


def main() -> None:
    EMBLEM_PATH.parent.mkdir(parents=True, exist_ok=True)
    emblem = render_minimalist_icon(512)
    emblem.save(EMBLEM_PATH, format="PNG")
    save_multi_res_ico(emblem, ICO_PATH)
    print(f"[Icons] Generated minimalist Campus Fight icon -> {EMBLEM_PATH} ({EMBLEM_PATH.stat().st_size} B) & {ICO_PATH} ({ICO_PATH.stat().st_size} B)")


if __name__ == "__main__":
    main()
