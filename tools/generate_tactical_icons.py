#!/usr/bin/env python3
"""
Procedural Flat-Vector Tactical Insignia & Multi-Resolution App Icon Generator
for 《科大战境 // USTC: BREACH》 (EAST CAMPUS TACTICAL OPERATIONS).

Generates:
  - assets/ui/ustc_emblem.png  (512x512 RGBA crisp flat-vector tactical insignia)
  - assets/ui/app_icon.ico     (16, 24, 32, 48, 64, 128, 256 px multi-res Windows icon)

Design Language:
  - Matte Gunmetal #0D1117 octagonal stencil plate
  - Precision reticle crosshair + minimalist East Gate arch in USTC Cobalt #2B7AE4 & Tactical White #F1F5F9
  - Restrained #D9A441 amber datum ticks (zero AI-fantasy gold wings)
"""

from __future__ import annotations

import math
import os
import struct
import zlib
from pathlib import Path
from typing import List, Tuple

try:
    from PIL import Image, ImageDraw
    HAS_PIL = True
except ImportError:
    HAS_PIL = False


ROOT_DIR = Path(__file__).resolve().parent.parent
EMBLEM_PATH = ROOT_DIR / "assets" / "ui" / "ustc_emblem.png"
ICO_PATH = ROOT_DIR / "assets" / "ui" / "app_icon.ico"

# Tactical Palette
COL_TRANSPARENT = (0, 0, 0, 0)
COL_GUNMETAL = (13, 17, 23, 255)        # #0D1117
COL_SLATE = (22, 30, 41, 255)           # #161E29
COL_COBALT = (43, 122, 228, 255)        # #2B7AE4
COL_COBALT_DEEP = (23, 72, 148, 255)    # #174894
COL_CYAN = (34, 184, 207, 255)          # #22B8CF
COL_WHITE = (241, 245, 249, 255)        # #F1F5F9
COL_WHITE_DIM = (186, 198, 214, 220)    # #BAC6D6
COL_AMBER = (217, 164, 65, 255)         # #D9A441


def _octagon_points(cx: float, cy: float, r: float, chamfer_ratio: float = 0.42) -> List[Tuple[float, float]]:
    """Return an upright symmetric tactical octagon (flat top/bottom/left/right with 45-deg chamfers)."""
    d = r * (1.0 - chamfer_ratio)
    return [
        (cx - d, cy - r),
        (cx + d, cy - r),
        (cx + r, cy - d),
        (cx + r, cy + d),
        (cx + d, cy + r),
        (cx - d, cy + r),
        (cx - r, cy + d),
        (cx - r, cy - d),
    ]


def _render_emblem_pil(size: int = 512) -> "Image.Image":
    ss = 4
    w = size * ss
    c = w * 0.5
    s = w / 512.0  # normalized to 512 design grid

    img = Image.new("RGBA", (w, w), COL_TRANSPARENT)
    draw = ImageDraw.Draw(img, "RGBA")

    # 1. Outer Matte Gunmetal octagonal stencil plate
    outer_oct = _octagon_points(c, c, 232.0 * s, 0.42)
    draw.polygon(outer_oct, fill=COL_GUNMETAL)

    # Outer tactical rim (Cobalt)
    draw.line(outer_oct + [outer_oct[0]], fill=COL_COBALT, width=max(2, int(round(6.0 * s))))

    # Inner recessed tactical slate plate
    inner_oct = _octagon_points(c, c, 210.0 * s, 0.42)
    draw.polygon(inner_oct, fill=COL_SLATE)
    draw.line(inner_oct + [inner_oct[0]], fill=(56, 78, 106, 170), width=max(1, int(round(2.5 * s))))

    # 2. Corner bevel bracket ticks in restrained Amber (#D9A441)
    tick_r_in = 196.0 * s
    tick_r_out = 220.0 * s
    for deg in (45, 135, 225, 315):
        ang = math.radians(deg)
        dx, dy = math.cos(ang), math.sin(ang)
        draw.line(
            [(c + dx * tick_r_in, c + dy * tick_r_in), (c + dx * tick_r_out, c + dy * tick_r_out)],
            fill=COL_AMBER,
            width=max(2, int(round(5.0 * s))),
        )

    # 3. Precision Reticle Broken Ring (Cobalt + Cyan arcs)
    ring_r = 154.0 * s
    ring_box = [c - ring_r, c - ring_r, c + ring_r, c + ring_r]
    ring_w = max(2, int(round(5.0 * s)))
    for start_deg, end_deg in ((20, 70), (110, 160), (200, 250), (290, 340)):
        draw.arc(ring_box, start=start_deg, end=end_deg, fill=COL_COBALT, width=ring_w)

    inner_ring_r = 126.0 * s
    inner_box = [c - inner_ring_r, c - inner_ring_r, c + inner_ring_r, c + inner_ring_r]
    for start_deg, end_deg in ((28, 62), (118, 152), (208, 242), (298, 332)):
        draw.arc(inner_box, start=start_deg, end=end_deg, fill=(34, 184, 207, 150), width=max(1, int(round(2.5 * s))))

    # 4. Cardinal Reticle Crosshair Stems (Tactical White + Amber datum tips)
    card_w = max(2, int(round(6.0 * s)))
    # Top, Left, Right cardinal crosshair bars
    draw.line([(c, c - 190.0 * s), (c, c - 114.0 * s)], fill=COL_WHITE, width=card_w)
    draw.line([(c - 190.0 * s, c), (c - 118.0 * s, c)], fill=COL_WHITE, width=card_w)
    draw.line([(c + 118.0 * s, c), (c + 190.0 * s, c)], fill=COL_WHITE, width=card_w)
    # Bottom datum stem
    draw.line([(c, c + 124.0 * s), (c, c + 190.0 * s)], fill=COL_AMBER, width=card_w)

    # Fine calibration ticks along horizontal reticle axis
    for offset in (138.0, 158.0):
        for sign in (-1.0, 1.0):
            tx = c + sign * offset * s
            draw.line([(tx, c - 9.0 * s), (tx, c + 9.0 * s)], fill=COL_AMBER, width=max(1, int(round(3.0 * s))))

    # 5. Minimalist Geometric USTC East Gate / Old North Gate Arch Silhouette
    # Clean architectural lintel + twin piers + arch portal + tactical keystone
    gate_top_y = c - 46.0 * s
    gate_base_y = c + 92.0 * s

    # Stepped architectural roof cap / lintel (Tactical White)
    draw.polygon([
        (c - 92.0 * s, gate_top_y - 18.0 * s),
        (c + 92.0 * s, gate_top_y - 18.0 * s),
        (c + 98.0 * s, gate_top_y),
        (c - 98.0 * s, gate_top_y),
    ], fill=COL_WHITE)

    # Cobalt lower entablature beam
    draw.rectangle(
        [c - 86.0 * s, gate_top_y + 4.0 * s, c + 86.0 * s, gate_top_y + 18.0 * s],
        fill=COL_COBALT,
    )

    # Left & Right structural piers (Tactical White outer, Cobalt inner fluting)
    pier_y0 = gate_top_y + 22.0 * s
    for sign in (-1.0, 1.0):
        px0 = c + sign * 48.0 * s
        px1 = c + sign * 80.0 * s
        lx0, lx1 = min(px0, px1), max(px0, px1)
        draw.rectangle([lx0, pier_y0, lx1, gate_base_y], fill=COL_WHITE)
        # Inner Cobalt recess line
        ix = c + sign * 56.0 * s
        draw.line([(ix, pier_y0 + 6.0 * s), (ix, gate_base_y - 6.0 * s)], fill=COL_COBALT_DEEP, width=max(2, int(round(5.0 * s))))

    # Central arch portal framing (Cobalt arch over gunmetal void)
    arch_r_out = 46.0 * s
    arch_r_in = 30.0 * s
    arch_cy = pier_y0 + 44.0 * s
    draw.pieslice(
        [c - arch_r_out, arch_cy - arch_r_out, c + arch_r_out, arch_cy + arch_r_out],
        start=180, end=360, fill=COL_COBALT,
    )
    draw.pieslice(
        [c - arch_r_in, arch_cy - arch_r_in, c + arch_r_in, arch_cy + arch_r_in],
        start=180, end=360, fill=COL_GUNMETAL,
    )
    draw.rectangle([c - arch_r_in, arch_cy, c + arch_r_in, gate_base_y], fill=COL_GUNMETAL)

    # Base threshold plinth bar
    draw.rectangle(
        [c - 96.0 * s, gate_base_y, c + 96.0 * s, gate_base_y + 12.0 * s],
        fill=COL_WHITE,
    )
    draw.rectangle(
        [c - 32.0 * s, gate_base_y + 2.0 * s, c + 32.0 * s, gate_base_y + 10.0 * s],
        fill=COL_AMBER,
    )

    # 6. Center Sight Keystone Diamond / Calibration Pip above Gate Arch
    kc_y = gate_top_y - 48.0 * s
    kr = 14.0 * s
    draw.polygon([
        (c, kc_y - kr),
        (c + kr, kc_y),
        (c, kc_y + kr),
        (c - kr, kc_y),
    ], fill=COL_AMBER)
    draw.polygon([
        (c, kc_y - kr * 0.45),
        (c + kr * 0.45, kc_y),
        (c, kc_y + kr * 0.45),
        (c - kr * 0.45, kc_y),
    ], fill=COL_GUNMETAL)

    # Precision crosshair center dot inside gate portal
    draw.ellipse([c - 4.5 * s, c + 12.0 * s - 4.5 * s, c + 4.5 * s, c + 12.0 * s + 4.5 * s], fill=COL_CYAN)

    return img.resize((size, size), Image.Resampling.LANCZOS)


# ---------------------------------------------------------------------------
# Pure-Python Fallback RGBA PNG + ICO Writer (if Pillow is unavailable)
# ---------------------------------------------------------------------------
def _png_chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def _encode_png_rgba(width: int, height: int, pixels: bytearray) -> bytes:
    raw_rows = bytearray()
    stride = width * 4
    for y in range(height):
        raw_rows.append(0)
        raw_rows.extend(pixels[y * stride:(y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + _png_chunk(b"IHDR", ihdr) + _png_chunk(b"IDAT", zlib.compress(bytes(raw_rows), 9)) + _png_chunk(b"IEND", b"")


def _write_ico_from_png_blobs(blobs: List[Tuple[int, bytes]], out_path: Path) -> None:
    count = len(blobs)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    entries = bytearray()
    payload = bytearray()
    for sz, png_bytes in blobs:
        dim = 0 if sz >= 256 else sz
        entries.extend(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(png_bytes), offset))
        payload.extend(png_bytes)
        offset += len(png_bytes)
    out_path.write_bytes(header + bytes(entries) + bytes(payload))


def _render_emblem_pure_python(size: int = 512) -> bytearray:
    buf = bytearray(size * size * 4)
    c = size * 0.5
    inv_s = 512.0 / float(size)
    for py in range(size):
        for px in range(size):
            x = (px + 0.5 - c) * inv_s
            y = (py + 0.5 - c) * inv_s
            ax, ay = abs(x), abs(y)
            # Octagon SDF
            oct_dist = max(ax, ay, (ax + ay) / math.sqrt(2.0))
            col = COL_TRANSPARENT
            if oct_dist <= 232.0:
                if oct_dist >= 224.0:
                    col = COL_COBALT
                elif oct_dist <= 210.0:
                    col = COL_SLATE
                    # Crosshair stems
                    if (ax < 3.5 and 114.0 <= -y <= 190.0) or (ay < 3.5 and 118.0 <= ax <= 190.0):
                        col = COL_WHITE
                    elif ax < 3.5 and 124.0 <= y <= 190.0:
                        col = COL_AMBER
                    # Minimalist East Gate silhouette
                    if -64.0 <= y <= -46.0 and ax <= 95.0:
                        col = COL_WHITE
                    elif -42.0 <= y <= -28.0 and ax <= 86.0:
                        col = COL_COBALT
                    elif -24.0 <= y <= 92.0 and 48.0 <= ax <= 80.0:
                        col = COL_WHITE
                    elif 92.0 <= y <= 104.0 and ax <= 96.0:
                        col = COL_AMBER if ax <= 32.0 else COL_WHITE
                    elif abs(x) + abs(y + 94.0) <= 14.0:
                        col = COL_AMBER
                else:
                    col = COL_GUNMETAL
            idx = (py * size + px) * 4
            buf[idx:idx + 4] = bytes(col)
    return buf


def generate_all() -> None:
    EMBLEM_PATH.parent.mkdir(parents=True, exist_ok=True)
    ico_sizes = [16, 24, 32, 48, 64, 128, 256]

    if HAS_PIL:
        emblem = _render_emblem_pil(512)
        emblem.save(EMBLEM_PATH, format="PNG")
        ico_imgs = [emblem.resize((sz, sz), Image.Resampling.LANCZOS) for sz in ico_sizes]
        ico_imgs[-1].save(ICO_PATH, format="ICO", append_images=ico_imgs[:-1])
        print(f"[generate_tactical_icons] PIL OK -> {EMBLEM_PATH} (512x512) & {ICO_PATH} ({ico_sizes})")
    else:
        emblem_rgba = _render_emblem_pure_python(512)
        EMBLEM_PATH.write_bytes(_encode_png_rgba(512, 512, emblem_rgba))
        blobs: List[Tuple[int, bytes]] = []
        for sz in ico_sizes:
            rgba = _render_emblem_pure_python(sz)
            blobs.append((sz, _encode_png_rgba(sz, sz, rgba)))
        _write_ico_from_png_blobs(blobs, ICO_PATH)
        print(f"[generate_tactical_icons] Pure-Python fallback OK -> {EMBLEM_PATH} & {ICO_PATH}")


if __name__ == "__main__":
    generate_all()
