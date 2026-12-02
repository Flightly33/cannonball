"""
vfx2d - tiny numpy toolkit for crisp, cartoon-style VFX sprites.

Everything is drawn with signed distance functions (SDFs) at a supersampled
resolution and box-filtered down, which gives clean anti-aliased edges that
survive Roblox's texture compression. Coordinates are in [-1, 1] with +y up.
"""
from __future__ import annotations

import json
import math
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]  # vfx/
TEX_DIR = ROOT / "textures"
MANIFEST_PATH = ROOT / "manifest.json"


# ---------------------------------------------------------------------------
# Canvas & sampling
# ---------------------------------------------------------------------------
@dataclass
class Canvas:
    w: int
    h: int
    ss: int = 4  # supersampling factor

    def __post_init__(self):
        W, H = self.w * self.ss, self.h * self.ss
        aspect = W / H
        xs = (np.arange(W) + 0.5) / W * 2 - 1
        ys = 1 - (np.arange(H) + 0.5) / H * 2
        self.X, self.Y = np.meshgrid(xs * max(aspect, 1), ys / min(aspect, 1) if aspect < 1 else ys)
        # one output pixel in coordinate units (used for AA width)
        self.px = 2.0 / min(self.w, self.h)

    def zeros(self):
        return np.zeros_like(self.X)

    def down(self, a: np.ndarray) -> np.ndarray:
        s = self.ss
        return a.reshape(self.h, s, self.w, s).mean(axis=(1, 3))


def coverage(sdf: np.ndarray, cv: Canvas, soft: float = 0.0) -> np.ndarray:
    """Anti-aliased fill of the inside (sdf < 0). `soft` adds a feather (coord units)."""
    width = cv.px / cv.ss * 1.5 + soft
    return np.clip(0.5 - sdf / width, 0.0, 1.0)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------------------
# SDF primitives (p = (X, Y) arrays)
# ---------------------------------------------------------------------------
def circle(X, Y, cx, cy, r):
    return np.hypot(X - cx, Y - cy) - r


def ellipse(X, Y, cx, cy, rx, ry):
    # cheap approximation, good for rendering
    k = np.hypot((X - cx) / rx, (Y - cy) / ry)
    return (k - 1.0) * min(rx, ry)


def box(X, Y, cx, cy, hx, hy, r=0.0, angle=0.0):
    x, y = rotate(X - cx, Y - cy, -angle)
    qx, qy = np.abs(x) - hx + r, np.abs(y) - hy + r
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def segment(X, Y, ax, ay, bx, by, r):
    pax, pay = X - ax, Y - ay
    bax, bay = bx - ax, by - ay
    h = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay + 1e-12), 0, 1)
    return np.hypot(pax - bax * h, pay - bay * h) - r


def tapered_segment(X, Y, ax, ay, bx, by, ra, rb):
    """Capsule whose radius goes from ra (at a) to rb (at b)."""
    pax, pay = X - ax, Y - ay
    bax, bay = bx - ax, by - ay
    h = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay + 1e-12), 0, 1)
    return np.hypot(pax - bax * h, pay - bay * h) - (ra + (rb - ra) * h)


def star(X, Y, cx, cy, r_out, r_in, points=4, angle=0.0, roundness=0.0):
    x, y = rotate(X - cx, Y - cy, -angle)
    a = np.arctan2(y, x)
    d = np.hypot(x, y)
    seg = 2 * math.pi / points
    t = np.abs(((a % seg) / seg) * 2 - 1)  # 1 at tips, 0 between
    t = t ** (1.0 + roundness * 2)
    radius = r_in + (r_out - r_in) * t
    return (d - radius) * 0.7


def ring(X, Y, cx, cy, r, thickness):
    return np.abs(np.hypot(X - cx, Y - cy) - r) - thickness / 2


def rotate(x, y, a):
    c, s = math.cos(a), math.sin(a)
    return x * c - y * s, x * s + y * c


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


def union(*ds):
    out = ds[0]
    for d in ds[1:]:
        out = np.minimum(out, d)
    return out


# ---------------------------------------------------------------------------
# Noise
# ---------------------------------------------------------------------------
def value_noise(shape, scale, seed, tile=False):
    """Smooth value noise in [0,1] at the given feature scale (pixels)."""
    rng = np.random.default_rng(seed)
    h, w = shape
    gh, gw = max(2, int(h / scale) + 2), max(2, int(w / scale) + 2)
    grid = rng.random((gh, gw))
    if tile:
        gh, gw = max(2, int(round(h / scale))), max(2, int(round(w / scale)))
        grid = rng.random((gh, gw))
        grid = np.pad(grid, ((0, 1), (0, 1)), mode="wrap")
    ys = np.linspace(0, gh - 1.0001 if not tile else gh - 1.0001, h) if not tile else np.arange(h) / h * (gh - 1)
    xs = np.linspace(0, gw - 1.0001, w) if not tile else np.arange(w) / w * (gw - 1)
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    fy, fx = ys - y0, xs - x0
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    a = grid[y0][:, x0]
    b = grid[y0][:, x0 + 1]
    c = grid[y0 + 1][:, x0]
    d = grid[y0 + 1][:, x0 + 1]
    top = a + (b - a) * fx[None, :]
    bot = c + (d - c) * fx[None, :]
    return top + (bot - top) * fy[:, None]


def fbm(shape, scale, seed, octaves=4, tile=False, gain=0.5):
    total, amp, norm = np.zeros(shape), 1.0, 0.0
    for o in range(octaves):
        total += amp * value_noise(shape, max(1.5, scale / (2 ** o)), seed + o * 101, tile=tile)
        norm += amp
        amp *= gain
    return total / norm


def tileable_fbm(shape, periods, seed, octaves=4):
    """Seamless fbm built from sin/cos on a torus (exactly tileable)."""
    h, w = shape
    rng = np.random.default_rng(seed)
    u = np.arange(w) / w * 2 * math.pi
    v = np.arange(h) / h * 2 * math.pi
    U, V = np.meshgrid(u, v)
    total, amp, norm = np.zeros(shape), 1.0, 0.0
    for o in range(octaves):
        f = periods * (2 ** o)
        acc = np.zeros(shape)
        for _ in range(6):
            kx, ky = rng.integers(-f, f + 1), rng.integers(-f, f + 1)
            if kx == 0 and ky == 0:
                kx = 1
            ph = rng.random() * 2 * math.pi
            acc += np.sin(U * kx + V * ky + ph)
        total += amp * acc / 6
        norm += amp
        amp *= 0.5
    return total / norm * 0.5 + 0.5


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
def to_rgba(lum, alpha, color=None):
    """lum/alpha in [0,1] (output res). color: optional (h,w,3) array or rgb tuple."""
    h, w = alpha.shape
    if color is None:
        rgb = np.repeat(lum[..., None], 3, axis=2)
    else:
        col = np.asarray(color, dtype=float)
        if col.ndim == 1:
            col = np.broadcast_to(col / (255 if col.max() > 1 else 1), (h, w, 3))
        rgb = col * lum[..., None]
    out = np.concatenate([np.clip(rgb, 0, 1), np.clip(alpha, 0, 1)[..., None]], axis=2)
    return (out * 255 + 0.5).astype(np.uint8)


def grid_sheet(frames, cols):
    rows = math.ceil(len(frames) / cols)
    fh, fw = frames[0].shape[:2]
    sheet = np.zeros((rows * fh, cols * fw, 4), dtype=np.uint8)
    for i, f in enumerate(frames):
        r, c = divmod(i, cols)
        sheet[r * fh:(r + 1) * fh, c * fw:(c + 1) * fw] = f
    return sheet


@dataclass
class Registry:
    entries: list = field(default_factory=list)

    def save(self, name, rgba, category, kind, usage, tint=True, flipbook=None, frames=1, extra=None):
        TEX_DIR.mkdir(parents=True, exist_ok=True)
        path = TEX_DIR / f"{name}.png"
        Image.fromarray(rgba, "RGBA").save(path, optimize=True)
        entry = {
            "name": name,
            "file": f"textures/{name}.png",
            "category": category,
            "kind": kind,
            "size": [int(rgba.shape[1]), int(rgba.shape[0])],
            "tintable": tint,
            "usage": usage,
        }
        if flipbook:
            entry["flipbook"] = flipbook  # Roblox Enum.ParticleFlipbookLayout name
            entry["frames"] = frames
        if extra:
            entry.update(extra)
        self.entries = [e for e in self.entries if e["name"] != name] + [entry]
        print(f"  {name:28s} {rgba.shape[1]}x{rgba.shape[0]}  {category}/{kind}")
        return entry


def load_manifest() -> dict:
    if MANIFEST_PATH.exists():
        return json.loads(MANIFEST_PATH.read_text())
    return {"textures": [], "meshes": []}


def merge_manifest(section: str, entries: list):
    data = load_manifest()
    names = {e["name"] for e in entries}
    data[section] = [e for e in data.get(section, []) if e["name"] not in names] + entries
    data[section].sort(key=lambda e: (e["category"], e["name"]))
    MANIFEST_PATH.write_text(json.dumps(data, indent=2) + "\n")
