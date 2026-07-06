#!/usr/bin/env python3
"""Generate the Finder/Dock icon for Persona.app.

Produces ``app.icns`` next to this script. The icon is a dark squircle with
a white Chrome-style silhouette centred on it.
"""
from __future__ import annotations

import math
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageChops

SIZE = 1024
BG_COLOR = (28, 30, 36, 255)         # Near-black charcoal
SIL_COLOR = (255, 255, 255, 255)     # Pure white silhouette
INNER_HOLE_RATIO = 0.32              # Hole in the middle of the silhouette


def squircle_mask(size: int, radius_ratio: float = 0.235) -> Image.Image:
    """Apple-ish rounded-rectangle (squircle) alpha mask."""
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    r = int(size * radius_ratio)
    draw.rounded_rectangle((0, 0, size - 1, size - 1), radius=r, fill=255)
    return mask


def draw_chrome_silhouette(size: int) -> Image.Image:
    """Solid-white Chrome-style silhouette with a transparent centre hole."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    cx = cy = size / 2
    outer_r = size * 0.34
    inner_r = outer_r * INNER_HOLE_RATIO

    # Outer disc
    draw.ellipse(
        (cx - outer_r, cy - outer_r, cx + outer_r, cy + outer_r),
        fill=SIL_COLOR,
    )
    # Inner hole (transparent)
    draw.ellipse(
        (cx - inner_r, cy - inner_r, cx + inner_r, cy + inner_r),
        fill=(0, 0, 0, 0),
    )

    # Three subtle "petal" cuts to evoke Chrome's tri-segment design
    cut_color = (0, 0, 0, 0)
    cut = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    cut_draw = ImageDraw.Draw(cut)
    cut_w = size * 0.06
    for angle_deg in (90, 210, 330):
        a = math.radians(angle_deg)
        x = cx + math.cos(a) * outer_r * 0.55
        y = cy + math.sin(a) * outer_r * 0.55
        end_x = cx + math.cos(a) * outer_r * 1.05
        end_y = cy + math.sin(a) * outer_r * 1.05
        cut_draw.line((x, y, end_x, end_y), fill=(0, 0, 0, 255), width=int(cut_w))

    # Subtract cuts from silhouette
    sil_alpha = img.split()[3]
    cut_alpha = cut.split()[3]
    inverted_cut = ImageChops.invert(cut_alpha)
    new_alpha = ImageChops.multiply(sil_alpha, inverted_cut)
    img.putalpha(new_alpha)

    return img


def compose_icon() -> Image.Image:
    mask = squircle_mask(SIZE)

    bg_full = Image.new("RGBA", (SIZE, SIZE), BG_COLOR)
    bg = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    bg.paste(bg_full, (0, 0), mask)

    sil = draw_chrome_silhouette(SIZE)
    out = Image.alpha_composite(bg, sil)

    final = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    final.paste(out, (0, 0), mask)
    return final


def write_icns(image: Image.Image, dest: Path) -> None:
    """Write ``image`` as a multi-resolution .icns via iconutil."""
    sizes = [16, 32, 64, 128, 256, 512, 1024]
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "icon.iconset"
        iconset.mkdir()
        for s in sizes:
            scaled = image.resize((s, s), Image.LANCZOS)
            scaled.save(iconset / f"icon_{s}x{s}.png")
            if s <= 512:
                scaled2x = image.resize((s * 2, s * 2), Image.LANCZOS)
                scaled2x.save(iconset / f"icon_{s}x{s}@2x.png")
        subprocess.run(
            ["iconutil", "-c", "icns", "-o", str(dest), str(iconset)],
            check=True,
        )


def main() -> int:
    out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "app.icns"
    icon = compose_icon()
    write_icns(icon, out_path)
    print(f"Wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
