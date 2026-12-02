"""Builds preview contact sheets of generated textures (on a dark + checker background)."""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]


def checker(w, h, s=16):
    img = Image.new("RGB", (w, h), (40, 46, 66))
    d = ImageDraw.Draw(img)
    for y in range(0, h, s):
        for x in range(0, w, s):
            if (x // s + y // s) % 2 == 0:
                d.rectangle([x, y, x + s - 1, y + s - 1], fill=(52, 60, 84))
    return img


def tinted(img: Image.Image, rgb):
    r, g, b, a = img.split()
    tint = Image.new("RGB", img.size, rgb)
    base = Image.merge("RGB", (r, g, b))
    from PIL import ImageChops
    return Image.merge("RGBA", (*ImageChops.multiply(base, tint).split(), a))


def sheet(files, out, cell=256, cols=4, tint=None):
    rows = (len(files) + cols - 1) // cols
    W, H = cols * cell, rows * (cell + 22)
    canvas = checker(W, H)
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.load_default(size=14)
    except TypeError:
        font = ImageFont.load_default()
    for i, f in enumerate(files):
        img = Image.open(f).convert("RGBA")
        if tint:
            img = tinted(img, tint)
        img.thumbnail((cell - 8, cell - 8))
        r, c = divmod(i, cols)
        x0, y0 = c * cell, r * (cell + 22)
        canvas.paste(img, (x0 + (cell - img.width) // 2, y0 + (cell - img.height) // 2), img)
        draw.text((x0 + 6, y0 + cell + 3), Path(f).stem[:34], fill=(230, 235, 255), font=font)
    canvas.save(out)
    print("wrote", out)


if __name__ == "__main__":
    out = sys.argv[1]
    tint = tuple(int(v) for v in sys.argv[2].split(",")) if len(sys.argv) > 2 and sys.argv[2] != "-" else None
    files = sys.argv[3:]
    sheet(files, out, tint=tint)
