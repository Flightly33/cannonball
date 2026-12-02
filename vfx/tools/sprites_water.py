"""Water & splash sprites: droplets, bubbles, foam, spray, rings, crown/column flipbooks."""
from __future__ import annotations

import math

import numpy as np

from vfx2d import (Canvas, Registry, box, circle, coverage, ellipse, fbm, grid_sheet, ring, rotate, smin,
                   smoothstep, star, tapered_segment, to_rgba, union)

OUTLINE = 0.42  # outline grey (tints to a darker shade of the splash colour)


def toon_blob(cv: Canvas, d, light_dir=(-0.55, 0.7), shade=0.72, outline_w=0.045, highlight=True, hl_pos=None,
              hl_size=0.16, base=0.95):
    """Cartoon shading for any blob SDF: base fill, crescent shadow, rim outline, specular highlight."""
    X, Y = cv.X, cv.Y
    inside = coverage(d, cv)
    # crescent shadow: offset copy of the shape toward the light, shade what it doesn't cover
    lx, ly = light_dir
    # estimate shape centre/size from the coverage
    lum = np.full_like(X, base)
    # shadow via shifted SDF sampling: d(p + light*o) > 0 means "far side"
    o = 0.12
    yy = (Y - Y.min()) / (Y.max() - Y.min())
    shadow = smoothstep(-0.02, 0.02, d_shift(d, cv, lx * o, ly * o))
    lum = lum * (1 - shadow * (1 - shade))
    # rim outline
    rim = coverage(-(d + outline_w), cv)  # 1 near edge band
    lum = lum * (1 - rim) + OUTLINE * rim
    if highlight:
        hx, hy = hl_pos if hl_pos else (0, 0)
        hl = coverage(ellipse(X, Y, hx, hy, hl_size, hl_size * 0.62), cv)
        lum = np.maximum(lum, hl * 1.0)
    _ = yy
    return lum, inside


def d_shift(d, cv: Canvas, dx, dy):
    """Shift an SDF array by (dx, dy) coordinate units (nearest-pixel)."""
    spp = cv.px / cv.ss  # coordinate units per supersampled pixel
    sx, sy = int(round(dx / spp)), int(round(dy / spp))
    out = np.roll(d, shift=(sy, -sx), axis=(0, 1))  # +y is up (row index decreases)
    return out


def finish(cv, lum, alpha):
    return to_rgba(cv.down(lum * alpha) / np.maximum(cv.down(alpha), 1e-6), cv.down(alpha))


# ---------------------------------------------------------------------------
def droplet_sdf(X, Y, cx=0.0, cy=-0.12, r=0.5, tip=0.85, angle=0.0):
    x, y = rotate(X - cx, Y - cy, -angle)
    body = np.hypot(x, y) - r
    cone = tapered_segment(x, y, 0, 0, 0, tip, r * 0.86, 0.02)
    return smin(body, cone, 0.18)


def water_droplet(reg: Registry):
    cv = Canvas(256, 256)
    d = droplet_sdf(cv.X, cv.Y)
    lum, a = toon_blob(cv, d, hl_pos=(-0.2, 0.02), hl_size=0.13)
    dot = coverage(circle(cv.X, cv.Y, -0.27, 0.26, 0.05), cv)
    lum = np.maximum(lum, dot)
    reg.save("water_droplet", finish(cv, lum, a), "water", "particle",
             "Single cartoon droplet. Splash spray, falling drops (Orientation = VelocityParallel).")


def droplet_variants(reg: Registry):
    frames = []
    shapes = [
        lambda X, Y: np.hypot(X, Y + 0.02) - 0.55,                                           # round
        lambda X, Y: droplet_sdf(X, Y, r=0.45, cy=-0.18, tip=0.8),                         # teardrop
        lambda X, Y: union(np.hypot(X + 0.15, Y + 0.1) - 0.38, np.hypot(X - 0.32, Y - 0.25) - 0.2,
                           np.hypot(X - 0.45, Y + 0.35) - 0.12),                             # cluster
        lambda X, Y: ellipse(X, Y, 0, 0, 0.62, 0.36),                                        # squashed
    ]
    for shape in shapes:
        cv = Canvas(256, 256)
        d = shape(cv.X, cv.Y)
        lum, a = toon_blob(cv, d, hl_pos=(-0.18, 0.12), hl_size=0.12)
        frames.append(finish(cv, lum, a))
    reg.save("water_droplets_variants", grid_sheet(frames, 2), "water", "flipbook",
             "4 droplet shapes. FlipbookLayout Grid2x2, FlipbookMode Random, FlipbookStartRandom = true, "
             "FlipbookFramerate 0 for a random static shape per particle.", flipbook="Grid2x2", frames=4)


def bubble(reg: Registry):
    cv = Canvas(256, 256)
    X, Y = cv.X, cv.Y
    d = circle(X, Y, 0, 0, 0.78)
    a = coverage(d, cv)
    r = np.hypot(X, Y) / 0.78
    lum = 0.55 + 0.45 * smoothstep(0.55, 1.0, r)  # bright rim, soft centre
    alpha = a * (0.25 + 0.75 * smoothstep(0.5, 0.98, r))
    hl = coverage(ellipse(X, Y, -0.3, 0.32, 0.2, 0.12), cv)
    hl2 = coverage(circle(X, Y, 0.34, -0.36, 0.06), cv)
    lum = np.maximum(lum, np.maximum(hl, hl2))
    alpha = np.maximum(alpha, np.maximum(hl, hl2) * a)
    reg.save("bubble", finish(cv, lum, alpha), "water", "particle",
             "Soap-style bubble with bright rim. Underwater bubbles, pool ambience, Bubble trail.")


def foam_puff(reg: Registry):
    cv = Canvas(256, 256)
    X, Y = cv.X, cv.Y
    rng = np.random.default_rng(3)
    d = circle(X, Y, 0, -0.05, 0.42)
    for i in range(9):
        a = i / 9 * 2 * math.pi + rng.uniform(-0.2, 0.2)
        rr = rng.uniform(0.2, 0.3)
        d = smin(d, circle(X, Y, math.cos(a) * 0.48, math.sin(a) * 0.4 - 0.05, rr), 0.08)
    lum, a = toon_blob(cv, d, shade=0.8, outline_w=0.03, highlight=False, base=1.0)
    reg.save("foam_puff", finish(cv, lum, a), "water", "particle",
             "Bubbly foam cloud. White-water at impact, wake, landing foam ring.")


def mist(reg: Registry):
    cv = Canvas(256, 256, ss=2)
    X, Y = cv.X, cv.Y
    n = fbm(X.shape, 90, 11, octaves=4)
    r = np.hypot(X, Y)
    alpha = np.clip((1 - smoothstep(0.2, 0.95, r)) * (0.35 + 0.9 * n) - 0.15, 0, 1)
    reg.save("mist", finish(cv, np.ones_like(X), alpha), "water", "particle",
             "Soft spray mist. Big-splash haze, waterfall spray, high-speed fall clouds.")


def ripple_ring(reg: Registry):
    cv = Canvas(512, 512)
    X, Y = cv.X, cv.Y
    r = np.hypot(X, Y)
    band = smoothstep(0.62, 0.86, r) * (1 - smoothstep(0.88, 0.94, r))
    inner = (1 - smoothstep(0.0, 0.86, r)) * 0.0
    alpha = np.clip(band + inner, 0, 1)
    lum = 0.75 + 0.25 * smoothstep(0.8, 0.9, r)
    reg.save("ripple_ring", finish(cv, lum, alpha), "water", "particle",
             "Soft expanding ripple. Lay flat on the water (Orientation = VelocityPerpendicular, emit upward).")


def shockwave_ring(reg: Registry):
    cv = Canvas(512, 512)
    X, Y = cv.X, cv.Y
    r = np.hypot(X, Y)
    outer = coverage(r - 0.95, cv)
    rim = smoothstep(0.78, 0.9, r)
    alpha = outer * np.clip(rim + 0.35 * smoothstep(0.35, 0.85, r), 0, 1)
    lum = np.where(r > 0.86, 1.0, 0.82)
    lum = lum * (1 - coverage(np.abs(r - 0.955) - 0.012, cv) * 0.45)
    reg.save("shockwave_ring", finish(cv, lum, alpha), "water", "particle",
             "Bright cartoon shockwave with toon band. Impact shockwave (flat), egg burst, level-up.")


def impact_flash(reg: Registry):
    cv = Canvas(256, 256)
    X, Y = cv.X, cv.Y
    d = star(X, Y, 0, 0, 0.95, 0.42, points=8, angle=0.2, roundness=0.25)
    core = coverage(star(X, Y, 0, 0, 0.6, 0.3, points=8, angle=0.2, roundness=0.25), cv)
    a = coverage(d, cv)
    lum = 0.8 + 0.2 * core
    reg.save("impact_flash", finish(cv, lum, a), "water", "particle",
             "Cartoon impact star. One-frame flash at water impact, hit sparks, egg burst.")


def spray_burst_flipbook(reg: Registry):
    """16 frames of droplets bursting radially outward and thinning out."""
    frames = []
    rng = np.random.default_rng(21)
    n = 26
    ang = rng.uniform(0.12 * math.pi, 0.88 * math.pi, n)  # mostly upward fan
    spd = rng.uniform(0.5, 1.15, n)
    size = rng.uniform(0.06, 0.13, n)
    for f in range(16):
        t = (f + 1) / 16
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        d = np.full_like(X, 9.0)
        for i in range(n):
            dist = spd[i] * (1 - (1 - t) ** 2) * 0.95
            px = math.cos(ang[i]) * dist * 0.95
            py = math.sin(ang[i]) * dist * 1.25 - 0.8 - 1.1 * t * t * spd[i] * 0.45
            r = size[i] * (1 - 0.65 * t)
            # stretch along velocity early on
            vx, vy = math.cos(ang[i]), math.sin(ang[i]) - 1.2 * t
            ln = math.hypot(vx, vy)
            stretch = 0.16 * (1 - t)
            d = np.minimum(d, tapered_segment(X, Y, px - vx / ln * stretch, py - vy / ln * stretch, px, py, r * 0.4, r))
        # base splash body for the first frames
        body_r = 0.42 * (1 - t) ** 1.3
        if body_r > 0.01:
            d = smin(d, ellipse(X, Y, 0, -0.82, body_r * 1.7, body_r * 1.1), 0.08)
        lum, a = toon_blob(cv, d, outline_w=0.028, highlight=False, shade=0.75)
        alpha = a * (1 - smoothstep(0.8, 1.0, t))
        frames.append(finish(cv, lum, alpha))
    reg.save("splash_spray_burst", grid_sheet(frames, 4), "water", "flipbook",
             "Droplet fan bursting up and out. FlipbookLayout Grid4x4, FlipbookMode OneShot. "
             "Emit 1-3 large particles at impact (Size 6-30 depending on splash power).",
             flipbook="Grid4x4", frames=16)


def crown_column_flipbook(reg: Registry):
    """Side-view water crown that rises, throws droplets from its spikes and collapses."""
    frames = []
    spikes = 7
    rng = np.random.default_rng(5)
    amp = rng.uniform(0.65, 1.0, spikes + 2)  # uneven spike heights
    lean = rng.uniform(-0.25, 0.25, spikes + 2)
    drop_ang = rng.uniform(-0.5, 0.5, spikes + 1)
    for f in range(16):
        t = (f + 0.5) / 16
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        rise = math.sin(min(1.0, t / 0.45) * math.pi / 2)
        fall = smoothstep(0.45, 1.0, t)
        height = 0.95 * rise * (1 - 0.85 * fall)
        width = 0.48 + 0.38 * t
        base_y = -0.85
        u = X / width
        uc = np.clip(u, -1, 1)
        # per-spike amplitude, interpolated across the crown
        idx = (uc + 1) / 2 * spikes
        i0 = np.clip(np.floor(idx).astype(int), 0, spikes)
        amp_u = amp[i0] + (amp[np.minimum(i0 + 1, spikes + 1)] - amp[i0]) * (idx - i0)
        phase = uc * spikes * math.pi / 2 + lean[i0] * (Y - base_y) * 2.5 * height
        crest = base_y + height * (0.42 + 0.58 * amp_u * np.abs(np.cos(phase)) ** 4) * (1 - uc ** 2) ** 0.35
        # silhouette = inside |u| < 1 AND below the crest (max = intersection, keeps a clean edge)
        d = np.maximum((Y - crest) * 0.6, (np.abs(u) - 1.0) * width)
        d = np.maximum(d, base_y - 0.06 - Y)
        d = smin(d, ellipse(X, Y, 0, base_y, width * 1.15, 0.09), 0.06)
        lip = base_y + height * 0.38 * np.sqrt(1 - uc ** 2)
        # droplets flung from the spike tips on little arcs after the peak
        tt = max(0.0, t - 0.28)
        for k in range(spikes + 1):
            if t <= 0.28:
                break
            sx = (k / spikes * 2 - 1) * width * 0.92
            vx = sx * 0.9 + drop_ang[k] * 0.6
            px = sx + vx * tt
            py = base_y + 0.95 * amp[k] * 0.9 + 0.9 * tt - 2.2 * tt * tt
            if py > base_y - 0.05:
                d = np.minimum(d, circle(X, Y, px, py, 0.055 * (1 - 0.5 * tt)))
        lum, a = toon_blob(cv, d, outline_w=0.022, highlight=False, shade=0.72)
        inner = (np.abs(u) < 0.6) & (Y < crest - 0.04) & (Y > lip)
        lum = np.where(inner, lum * 0.84, lum)
        alpha = a * (1 - smoothstep(0.82, 1.0, t))
        frames.append(finish(cv, lum, alpha))
    reg.save("splash_crown_flipbook", grid_sheet(frames, 4), "water", "flipbook",
             "2D side-view water crown rising, flinging droplets, collapsing. Grid4x4 OneShot. "
             "(See splash_crown3d_flipbook for the Blender-rendered 3/4-view version.)", flipbook="Grid4x4", frames=16)


def water_column_flipbook(reg: Registry):
    """Vertical jet that shoots up, then pinches off into rounded blobs from the top down."""
    frames = []
    rng = np.random.default_rng(8)
    ph = rng.uniform(0, 2 * math.pi, 4)
    for f in range(16):
        t = (f + 0.5) / 16
        cv = Canvas(128, 256, ss=3)
        X, Y = cv.X, cv.Y  # X in [-1,1], Y in [-2,2]
        base = -1.92
        reach = 3.6 * math.sin(min(1.0, t / 0.42) * math.pi / 2)  # how high the jet got
        top = base + reach - 1.4 * max(0.0, t - 0.55) ** 2 * 4  # falls back late
        split = smoothstep(0.3, 0.85, t)  # fraction of the jet that has broken into blobs
        solid_top = base + (top - base) * (1 - 0.75 * split)
        yy = np.clip((Y - base) / max(top - base, 1e-3), 0, 1)
        w = (0.34 * (1 - 0.6 * yy) + 0.06) * (1 - 0.35 * split)
        w = w + 0.035 * np.sin(Y * 5 + ph[0] + t * 10) + 0.02 * np.sin(Y * 11 + ph[1])
        d = np.maximum(np.abs(X) - w, Y - solid_top)
        d = np.maximum(d, base - 0.08 - Y)
        d = smin(d, circle(X, Y, 0, solid_top, 0.16 * (1 - 0.4 * split) + 0.04), 0.12)
        # blobs above the solid part, shrinking with height
        nblobs = 4
        for k in range(nblobs):
            frac = (k + 1) / nblobs
            by = solid_top + (top - solid_top) * frac + 0.08 * math.sin(ph[2] + k)
            bx = 0.06 * math.sin(ph[3] + k * 1.7) * split
            br = (0.2 - 0.03 * k) * (1 - 0.45 * yy.max() * 0) * (0.6 + 0.4 * split)
            if split > 0.05 and by > base:
                d = smin(d, circle(X, Y, bx, by, br * split ** 0.3), 0.04)
        d = smin(d, ellipse(X, Y, 0, base, 0.8, 0.13), 0.12)  # foot on the water
        lum, a = toon_blob(cv, d, outline_w=0.035, highlight=False, shade=0.72)
        alpha = a * (1 - smoothstep(0.86, 1.0, t))
        frames.append(finish(cv, lum, alpha))
    reg.save("water_column_flipbook", grid_sheet(frames, 4), "water", "flipbook",
             "Tall water jet that shoots up and pinches into blobs (1:2 frames). Grid4x4 OneShot. "
             "Mid/late-game splash layer 4; use 3-6 around the impact for Massive splashes.",
             flipbook="Grid4x4", frames=16)


def build(reg: Registry):
    print("water:")
    water_droplet(reg)
    droplet_variants(reg)
    bubble(reg)
    foam_puff(reg)
    mist(reg)
    ripple_ring(reg)
    shockwave_ring(reg)
    impact_flash(reg)
    spray_burst_flipbook(reg)
    crown_column_flipbook(reg)
    water_column_flipbook(reg)
