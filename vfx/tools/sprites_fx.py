"""Wind/speed, magic/reward, egg/pet, aura and trail sprites."""
from __future__ import annotations

import math

import numpy as np

from sprites_water import finish, toon_blob
from vfx2d import (Canvas, Registry, box, circle, coverage, ellipse, fbm, grid_sheet, ring, rotate, segment, smin,
                   smoothstep, star, tapered_segment, to_rgba, union)

RAINBOW = [(255, 70, 70), (255, 160, 40), (255, 230, 60), (90, 230, 90), (60, 190, 255), (150, 90, 255),
           (255, 90, 210)]


def soft(cv, a, lum=None):
    return finish(cv, np.ones_like(a) if lum is None else lum, a)


def glow_of(d, radius):
    """Soft glow falloff outside an SDF."""
    return np.exp(-np.maximum(d, 0) / radius)


def lerp_colors(t, colors):
    """t in [0,1] array -> (..,3) colour along a list of RGB tuples."""
    cols = np.asarray(colors, dtype=float) / 255
    n = len(cols) - 1
    x = np.clip(t, 0, 1) * n
    i = np.minimum(np.floor(x).astype(int), n - 1)
    f = (x - i)[..., None]
    return cols[i] * (1 - f) + cols[i + 1] * f


def save_color(reg, name, rgb, alpha, cv, *args, **kw):
    """rgb: (H,W,3) at supersampled res, alpha same. Premultiplied downsample."""
    a = cv.down(alpha)
    rgb_d = np.stack([cv.down(rgb[..., k] * alpha) for k in range(3)], axis=2) / np.maximum(a, 1e-6)[..., None]
    out = np.concatenate([np.clip(rgb_d, 0, 1), np.clip(a, 0, 1)[..., None]], axis=2)
    return reg.save(name, (out * 255 + 0.5).astype(np.uint8), *args, tint=False, **kw)


# ---------------------------------------------------------------------------
# Wind & speed
# ---------------------------------------------------------------------------
def wind(reg: Registry):
    # Tapered streak (head right)
    cv = Canvas(512, 128)
    X, Y = cv.X, cv.Y  # X in [-4,4]
    d = tapered_segment(X, Y, -3.8, 0, 3.4, 0, 0.02, 0.32)
    a = coverage(d, cv, soft=0.15) * smoothstep(-3.9, 0.5, X)
    reg.save("wind_streak", soft(cv, a), "wind", "particle",
             "Tapered air streak (head on the right). ParticleEmitter with Orientation = VelocityParallel "
             "around a falling player; also a Beam texture.")

    # Tileable swirl strip: three wavy bands (integer periods => seamless in X)
    cv = Canvas(512, 128)
    X, Y = cv.X, cv.Y
    u = (X + 4) / 8  # 0..1 across the strip
    alpha = np.zeros_like(X)
    for k, (amp, per, ph, w) in enumerate([(0.35, 1, 0.0, 0.07), (0.25, 2, 1.7, 0.05), (0.18, 3, 3.1, 0.035)]):
        yline = amp * np.sin(u * 2 * math.pi * per + ph) + (k - 1) * 0.25
        dist = np.abs(Y - yline) - w
        alpha = np.maximum(alpha, coverage(dist, cv, soft=0.04) * (0.9 - k * 0.15))
        alpha = np.maximum(alpha, glow_of(dist, 0.08) * 0.35)
    alpha *= 1 - smoothstep(0.75, 1.0, np.abs(Y))
    reg.save("wind_swirl_strip", soft(cv, np.clip(alpha, 0, 1)), "wind", "trail",
             "Seamless (horizontal) wavy wind bands. Beam texture with TextureMode Wrap + TextureSpeed for "
             "spiralling wind around the player; texture for the wind_spiral mesh.")

    # Speed-lines overlay (screen space)
    cv = Canvas(1024, 1024, ss=2)
    X, Y = cv.X, cv.Y
    ang = np.arctan2(Y, X)
    r = np.hypot(X, Y)
    rng = np.random.default_rng(4)
    n = 90
    centers = np.sort(rng.uniform(-math.pi, math.pi, n))
    widths = rng.uniform(0.004, 0.018, n)
    starts = rng.uniform(0.45, 0.85, n)
    alpha = np.zeros_like(X)
    for c, w, s0 in zip(centers, widths, starts):
        da = np.abs((ang - c + math.pi) % (2 * math.pi) - math.pi)
        width_here = w * (r - s0) / (1.45 - s0)
        line = np.clip(1 - da / np.maximum(width_here, 1e-4), 0, 1) * (r > s0)
        alpha = np.maximum(alpha, line * smoothstep(s0, s0 + 0.25, r))
    reg.save("speed_lines_overlay", soft(cv, alpha), "wind", "screen",
             "Anime speed lines with a clear centre. Full-screen ImageLabel (ScaleType Stretch) faded in by "
             "fall speed; rotate slightly every frame for energy.")

    # Air ring (motion-blurred)
    cv = Canvas(512, 512)
    X, Y = cv.X, cv.Y
    r = np.hypot(X, Y)
    ang = np.arctan2(Y, X)
    gaps = 0.55 + 0.45 * np.sin(ang * 3 + 0.6) ** 2
    band = np.exp(-((r - 0.78) / 0.07) ** 2) * gaps
    trail = np.exp(-((r - 0.74) / 0.16) ** 2) * 0.35 * gaps
    reg.save("air_ring", soft(cv, np.clip(band + trail, 0, 1)), "wind", "particle",
             "Motion-blurred air ring. Spawn flat around a fast-falling player every ~0.15s and scale up.")

    # Energy streak (both ends tapered, hot core)
    cv = Canvas(512, 128)
    X, Y = cv.X, cv.Y
    d = tapered_segment(X, Y, -3.7, 0, 0, 0, 0.0, 0.18)
    d = np.minimum(d, tapered_segment(X, Y, 3.7, 0, 0, 0, 0.0, 0.18))
    core = coverage(d + 0.08, cv)
    a = np.clip(coverage(d, cv) * 0.85 + glow_of(d, 0.12) * 0.5, 0, 1)
    lum = 0.75 + 0.25 * core
    reg.save("energy_streak", finish(cv, lum, a), "wind", "particle",
             "Hot-core energy streak. High/Extreme wind tier, Meteor Cannonball, launch boost.")

    # Lightning bolt variants (2x2)
    frames = []
    for v in range(4):
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        rng = np.random.default_rng(40 + v)
        pts = [(rng.uniform(-0.2, 0.2), 0.95)]
        for k in range(1, 8):
            pts.append((pts[-1][0] + rng.uniform(-0.32, 0.32), 0.95 - k * 0.27))
        d = np.full_like(X, 9.0)
        for (ax, ay), (bx, by) in zip(pts, pts[1:]):
            d = np.minimum(d, tapered_segment(X, Y, ax, ay, bx, by, 0.045, 0.03))
        # a fork
        fx, fy = pts[3]
        d = np.minimum(d, tapered_segment(X, Y, fx, fy, fx + rng.choice([-0.45, 0.45]), fy - 0.4, 0.03, 0.005))
        core = coverage(d + 0.015, cv)
        a = np.clip(coverage(d, cv) + glow_of(d, 0.06) * 0.6, 0, 1)
        frames.append(finish(cv, 0.7 + 0.3 * core, a))
    reg.save("lightning_variants", grid_sheet(frames, 2), "wind", "flipbook",
             "4 forked bolts. Grid2x2 Random + StartRandom, Framerate 0..30 for flicker. Extreme wind tier, "
             "Mythic hatch, rebirth.", flipbook="Grid2x2", frames=4)

    # Cartoon wind curl flipbook: a stroke that travels and curls up, then fades
    frames = []
    path = []
    for i in range(200):
        s = i / 199
        if s < 0.6:
            path.append((-0.9 + s / 0.6 * 1.3, -0.1 + 0.1 * math.sin(s * 6)))
        else:
            k = (s - 0.6) / 0.4
            ang = -math.pi / 2 + k * 1.75 * math.pi
            rad = 0.3 * (1 - 0.65 * k)
            path.append((0.4 + rad * math.cos(ang), 0.2 + rad * math.sin(ang)))
    for f in range(16):
        t = (f + 1) / 16
        head = min(1.0, t * 1.35)
        tail = max(0.0, (t - 0.35) * 1.4)
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        d = np.full_like(X, 9.0)
        i0, i1 = int(tail * 199), int(head * 199)
        for i in range(i0, max(i0 + 1, i1)):
            ax, ay = path[i]
            bx, by = path[min(i + 1, 199)]
            w = 0.07 * math.sin(math.pi * (i - i0) / max(1, i1 - i0)) + 0.015
            d = np.minimum(d, segment(X, Y, ax, ay, bx, by, w))
        a = coverage(d, cv) * (1 - smoothstep(0.85, 1.0, t))
        frames.append(soft(cv, a))
    reg.save("wind_curl_flipbook", grid_sheet(frames, 4), "wind", "flipbook",
             "Cartoon wind stroke that travels and curls. Grid4x4 OneShot. Sky world ambience, launch puffs.",
             flipbook="Grid4x4", frames=16)


# ---------------------------------------------------------------------------
# Magic, rewards, celebration
# ---------------------------------------------------------------------------
def magic(reg: Registry):
    cv = Canvas(256, 256)
    X, Y = cv.X, cv.Y
    d = star(X, Y, 0, 0, 0.92, 0.12, points=4, roundness=0.6)
    d2 = star(X, Y, 0, 0, 0.45, 0.08, points=4, angle=math.pi / 4, roundness=0.6)
    a = np.clip(coverage(np.minimum(d, d2), cv) + glow_of(np.minimum(d, d2), 0.1) * 0.45, 0, 1)
    reg.save("sparkle_star", soft(cv, a), "magic", "particle",
             "4-point sparkle with glow. Rewards, rare pets, record-breaking jumps, shop rarity cards.")

    cv = Canvas(256, 256)
    r = np.hypot(cv.X, cv.Y)
    reg.save("glow_orb", soft(cv, np.clip(np.exp(-(r / 0.42) ** 2) * 1.05, 0, 1)), "magic", "particle",
             "Soft radial glow. Light blooms, orbs, pet glow, aura cores.")

    frames = []
    for f in range(16):
        t = f / 16
        s = 0.35 + 0.65 * math.sin(math.pi * t) ** 2
        cv = Canvas(128, 128, ss=4)
        d = star(cv.X, cv.Y, 0, 0, 0.9 * s, 0.1 * s, points=4, angle=t * math.pi / 2, roundness=0.6)
        frames.append(soft(cv, np.clip(coverage(d, cv) + glow_of(d, 0.1) * 0.4 * s, 0, 1)))
    reg.save("twinkle_flipbook", grid_sheet(frames, 4), "magic", "flipbook",
             "Twinkling, rotating star. Grid4x4 Loop. Galaxy ambience, Secret pets, night skies.",
             flipbook="Grid4x4", frames=16)

    # Roblox-style stud (3/4 view)
    cv = Canvas(256, 256)
    X, Y = cv.X, cv.Y
    top = ellipse(X, Y, 0, 0.18, 0.62, 0.3)
    side = np.maximum(np.abs(X) - 0.62, np.maximum(Y - 0.18, -0.25 - Y))
    bottom = ellipse(X, Y, 0, -0.25, 0.62, 0.3)
    body = union(side, bottom)
    a = coverage(union(top, body), cv)
    lum = np.full_like(X, 0.62)
    lum = np.where(coverage(top, cv) > 0.5, 0.97, lum)
    lum = np.maximum(lum, coverage(ellipse(X, Y, -0.32, -0.05, 0.1, 0.16), cv) * 0.85)  # side shine
    lum = lum * (1 - coverage(np.abs(top) - 0.012, cv) * 0.3)
    lum = np.where(coverage(ellipse(X, Y, -0.15, 0.26, 0.2, 0.08), cv) > 0.5, 1.0, lum)
    reg.save("stud", finish(cv, lum, a), "magic", "particle",
             "Roblox-style stud in 3/4 view. Coin/stud bursts on rewards, stud trails, Stud aura. Tint gold.")

    # Heart
    cv = Canvas(256, 256)
    X, Y = cv.X, cv.Y
    px, py = np.abs(X) / 1.15, (Y + 0.82) / 1.15
    upper = np.hypot(px - 0.25, py - 0.75) - math.sqrt(2) / 4
    m = np.maximum(px + py, 0) * 0.5
    lower = np.sqrt(np.minimum((px) ** 2 + (py - 1.0) ** 2, (px - m) ** 2 + (py - m) ** 2)) * np.sign(px - py)
    d = np.where(px + py > 1.0, upper, lower) * 1.15
    lum, a = toon_blob(cv, d, hl_pos=(-0.38, 0.38), hl_size=0.12)
    reg.save("heart", finish(cv, lum, a), "magic", "particle",
             "Cartoon heart. Pet happy reactions, likes, gifting.")

    # Confetti (baked colours, random static frames)
    frames = []
    rng = np.random.default_rng(9)
    for i in range(16):
        cv = Canvas(64, 64, ss=4)
        X, Y = cv.X, cv.Y
        kind = i % 4
        ang = rng.uniform(0, math.pi)
        if kind == 0:
            d = box(X, Y, 0, 0, 0.75, 0.32, 0.06, ang)
        elif kind == 1:
            d = circle(X, Y, 0, 0, 0.6)
        elif kind == 2:
            d = star(X, Y, 0, 0, 0.9, 0.42, points=5, angle=ang)
        else:
            d = box(X, Y, 0, 0, 0.8, 0.18, 0.1, ang)
        col = np.asarray(RAINBOW[i % len(RAINBOW)]) / 255
        a = coverage(d, cv)
        shade = 0.82 + 0.18 * coverage(d + 0.18, cv)
        rgb = np.broadcast_to(col, X.shape + (3,)) * shade[..., None]
        al = cv.down(a)
        rgbd = np.stack([cv.down(rgb[..., k] * a) for k in range(3)], 2) / np.maximum(al, 1e-6)[..., None]
        frames.append((np.concatenate([np.clip(rgbd, 0, 1), al[..., None]], 2) * 255 + 0.5).astype(np.uint8))
    reg.save("confetti_variants", grid_sheet(frames, 4), "magic", "flipbook",
             "16 coloured confetti pieces. Grid4x4, Random + StartRandom, Framerate 0, RotSpeed for flutter. "
             "New records, level-ups, world unlocks.", tint=False, flipbook="Grid4x4", frames=16)

    # Rainbow ring (baked)
    cv = Canvas(512, 512)
    X, Y = cv.X, cv.Y
    r = np.hypot(X, Y)
    band = (r - 0.62) / 0.3
    a = coverage(np.abs(r - 0.77) - 0.15, cv)
    rgb = lerp_colors(np.clip(band, 0, 1), RAINBOW)
    save_color(reg, "rainbow_ring", rgb, a, cv, "magic", "particle",
               "Baked rainbow ring. Rainbow Jump event, Rainbow splash colour, Secret hatch.")

    # Galaxy dust (baked)
    cv = Canvas(512, 512, ss=2)
    X, Y = cv.X, cv.Y
    n1 = fbm(X.shape, 160, 31, octaves=5)
    n2 = fbm(X.shape, 90, 37, octaves=4)
    r = np.hypot(X, Y)
    a = np.clip((n1 - 0.42) * 2.4, 0, 1) * (1 - smoothstep(0.5, 0.98, r))
    rgb = lerp_colors(n2, [(90, 40, 200), (200, 70, 220), (255, 120, 200), (90, 210, 255)])
    rng = np.random.default_rng(2)
    stars = np.zeros_like(X)
    for _ in range(70):
        sx, sy = rng.uniform(-0.8, 0.8, 2)
        stars = np.maximum(stars, np.exp(-(np.hypot(X - sx, Y - sy) / rng.uniform(0.004, 0.012)) ** 2))
    rgb = rgb * (1 - stars[..., None]) + stars[..., None]
    a = np.clip(a * 0.85 + stars, 0, 1)
    save_color(reg, "galaxy_dust", rgb, a, cv, "magic", "particle",
               "Baked nebula wisp with stars. Galaxy world ambience, Galaxy splash colour, Cosmic board.")

    # Toon smoke puff flipbook (grey, tint as needed)
    frames = []
    rng = np.random.default_rng(12)
    blobs = [(rng.uniform(-0.4, 0.4), rng.uniform(-0.35, 0.3), rng.uniform(0.3, 0.46)) for _ in range(7)]
    for f in range(16):
        t = (f + 0.5) / 16
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        grow = 0.6 + 0.55 * (1 - (1 - t) ** 2)
        d = np.full_like(X, 9.0)
        for bx, by, br in blobs:
            d = smin(d, circle(X, Y, bx * grow, by * grow + 0.15 * t, br * grow * (1 - 0.25 * t)), 0.1)
        erode = fbm(X.shape, 40, 13, octaves=3)
        d = d + (erode - 0.5) * 0.12 + smoothstep(0.5, 1.0, t) * 0.45 * erode
        lum, a = toon_blob(cv, d, shade=0.7, outline_w=0.0001, highlight=False, base=0.98)
        frames.append(finish(cv, lum, a * (1 - smoothstep(0.7, 1.0, t))))
    reg.save("smoke_puff_flipbook", grid_sheet(frames, 4), "magic", "flipbook",
             "Cartoon smoke puff expanding and dissolving. Grid4x4 OneShot. Landing dust, board launch puff, "
             "egg burst, Volcano steam (tint).", flipbook="Grid4x4", frames=16)

    # Cartoon fire loop (baked colours)
    frames = []
    for f in range(16):
        t = f / 16
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        rgb = np.zeros(X.shape + (3,))
        alpha = np.zeros_like(X)
        for layer, (scale, col) in enumerate([(1.0, (230, 60, 30)), (0.74, (255, 150, 30)), (0.46, (255, 235, 120))]):
            ph = t * 2 * math.pi
            wob = 0.08 * np.sin(Y * 5 - ph * 2 + layer) + 0.05 * np.sin(Y * 9 + ph * 3)
            d = droplet_flame(X - wob * (1 + Y), Y, scale, ph + layer)
            a = coverage(d, cv)
            rgb = rgb * (1 - a[..., None]) + np.asarray(col)[None, None, :] / 255 * a[..., None]
            alpha = np.maximum(alpha, a)
        a_d = cv.down(alpha)
        rgbd = np.stack([cv.down(rgb[..., k]) for k in range(3)], 2) / np.maximum(a_d, 1e-6)[..., None]
        frames.append((np.concatenate([np.clip(rgbd, 0, 1), a_d[..., None]], 2) * 255 + 0.5).astype(np.uint8))
    reg.save("fire_flipbook", grid_sheet(frames, 4), "magic", "flipbook",
             "Cartoon flame loop, baked colours. Grid4x4 Loop. Fire splash colour, Meteor Cannonball, "
             "Volcano world torches, Fire aura.", tint=False, flipbook="Grid4x4", frames=16)


def droplet_flame(X, Y, scale, ph):
    y = (Y + 0.75) / scale
    x = X / scale
    body = np.hypot(x, y - 0.35) - 0.42
    tip = tapered_segment(x, y, 0, 0.35, 0.08 * math.sin(ph), 1.45, 0.4, 0.0)
    return smin(body, tip, 0.15) * scale


# ---------------------------------------------------------------------------
# Eggs & pets
# ---------------------------------------------------------------------------
def eggs(reg: Registry):
    # Crack network decal
    cv = Canvas(512, 512, ss=2)
    X, Y = cv.X, cv.Y
    rng = np.random.default_rng(17)
    d = np.full_like(X, 9.0)

    def crack(x, y, ang, length, w, depth):
        nonlocal d
        steps = 6
        for _ in range(steps):
            nx = x + math.cos(ang) * length / steps
            ny = y + math.sin(ang) * length / steps
            d = np.minimum(d, tapered_segment(X, Y, x, y, nx, ny, w, w * 0.8))
            x, y, w = nx, ny, w * 0.85
            ang += rng.uniform(-0.6, 0.6)
            if depth > 0 and rng.random() < 0.3:
                crack(x, y, ang + rng.choice([-1, 1]) * rng.uniform(0.6, 1.1), length * 0.5, w * 0.7, depth - 1)

    for k in range(5):
        a0 = k / 5 * 2 * math.pi + rng.uniform(-0.3, 0.3)
        crack(0.05 * math.cos(a0), 0.05 * math.sin(a0), a0, 0.95, 0.022, 2)
    a = np.clip(coverage(d, cv) + glow_of(d, 0.02) * 0.6, 0, 1)
    reg.save("egg_crack_decal", soft(cv, a), "eggs", "decal",
             "Branching crack network (white). Decal on the egg mesh, Color3 = rarity colour, reveal by "
             "lowering Transparency as the egg shakes. Glows when Material Neon / LightInfluence 0.")

    # Shell shard variants
    frames = []
    for v in range(4):
        cv = Canvas(256, 256, ss=3)
        X, Y = cv.X, cv.Y
        rng = np.random.default_rng(60 + v)
        n = int(rng.integers(5, 7))
        angs = [k / n * 2 * math.pi + rng.uniform(-0.25, 0.25) for k in range(n)]
        pts = [(math.cos(t) * rng.uniform(0.6, 0.85), math.sin(t) * rng.uniform(0.5, 0.8)) for t in angs]
        # polygon SDF via max of half-planes (convex hull of jagged points)
        d = np.full_like(X, -9.0)
        for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
            nx, ny = by - ay, -(bx - ax)
            ln = math.hypot(nx, ny)
            d = np.maximum(d, ((X - ax) * nx + (Y - ay) * ny) / ln)
        lum, a = toon_blob(cv, d, outline_w=0.035, hl_pos=(-0.15, 0.2), hl_size=0.14, shade=0.75)
        frames.append(finish(cv, lum, a))
    reg.save("shell_shards_variants", grid_sheet(frames, 2), "eggs", "flipbook",
             "4 egg-shell shards. Grid2x2 Random + StartRandom, Framerate 0, high RotSpeed. Egg burst; "
             "tint with the egg colour.", flipbook="Grid2x2", frames=4)

    # God-ray burst behind a revealed pet
    cv = Canvas(512, 512, ss=2)
    X, Y = cv.X, cv.Y
    ang = np.arctan2(Y, X)
    r = np.hypot(X, Y)
    rays = np.clip(np.cos(ang * 12) * 1.6 - 0.4, 0, 1)
    a = rays * (1 - smoothstep(0.2, 0.98, r)) * smoothstep(0.02, 0.15, r)
    a = np.clip(a + np.exp(-(r / 0.25) ** 2) * 0.8, 0, 1)
    reg.save("reveal_rays", soft(cv, a), "eggs", "particle",
             "12-ray light burst. Billboard behind a newly hatched pet (rotate slowly), rarity-tinted; "
             "world-unlock and record celebrations.")


# ---------------------------------------------------------------------------
# Auras
# ---------------------------------------------------------------------------
def auras(reg: Registry):
    # Rising wisps, seamless vertically (Beam texture, scroll with TextureSpeed)
    cv = Canvas(256, 512, ss=2)
    X, Y = cv.X, cv.Y  # X [-1,1], Y [-2,2]
    v = (Y + 2) / 4
    u = (X + 1) / 2
    alpha = np.zeros_like(X)
    rng = np.random.default_rng(23)
    for k in range(7):
        cx = rng.uniform(0.1, 0.9)
        per = int(rng.integers(1, 3))
        ph = rng.uniform(0, 2 * math.pi)
        xline = cx + 0.08 * np.sin(v * 2 * math.pi * per + ph)
        w = 0.035 + 0.03 * (0.5 + 0.5 * np.sin(v * 2 * math.pi * 2 + ph))
        dist = np.abs(u - xline) - w
        alpha = np.maximum(alpha, np.clip(1 - dist / 0.03, 0, 1) * (0.55 + 0.45 * np.sin(v * 2 * math.pi + ph) ** 2))
    alpha *= 1 - smoothstep(0.6, 1.0, np.abs(X))
    reg.save("aura_wisp_strip", soft(cv, np.clip(alpha, 0, 1)), "auras", "trail",
             "Rising flame wisps, seamless vertically. Beams from feet to head around the player, "
             "TextureMode Wrap, TextureSpeed 1-3, rarity/aura colour. The core of every aura.")

    # Stud rune ring (ground)
    cv = Canvas(512, 512)
    X, Y = cv.X, cv.Y
    r = np.hypot(X, Y)
    ang = np.arctan2(Y, X)
    a = coverage(np.abs(r - 0.9) - 0.025, cv)
    a = np.maximum(a, coverage(np.abs(r - 0.62) - 0.015, cv))
    for k in range(12):
        t = k / 12 * 2 * math.pi
        a = np.maximum(a, coverage(circle(X, Y, math.cos(t) * 0.76, math.sin(t) * 0.76, 0.055), cv))
    ticks = coverage(np.maximum(np.abs(r - 0.76) - 0.1, np.abs(np.sin(ang * 24)) * r - 0.012), cv)
    a = np.maximum(a, ticks * 0.6)
    glow = np.exp(-((r - 0.9) / 0.06) ** 2) * 0.4
    reg.save("aura_ring_studs", soft(cv, np.clip(a + glow, 0, 1)), "auras", "particle",
             "Ground ring of studs and runes. Flat under the player (Orientation = VelocityPerpendicular, "
             "RotSpeed 20) for auras, rebirth, level-ups.")

    # Single flame tongue particle
    cv = Canvas(128, 256, ss=3)
    X, Y = cv.X, cv.Y
    d = droplet_flame(X * 1.4, Y * 0.55, 1.0, 0.0) / 1.4
    a = np.clip(coverage(d, cv) * (0.4 + 0.6 * smoothstep(-1.8, 0.5, -Y)) + glow_of(d, 0.08) * 0.3, 0, 1)
    reg.save("aura_flame_tongue", soft(cv, a), "auras", "particle",
             "Single rising flame tongue (1:2). Aura particles rising from the feet; fire/ghost auras.")


# ---------------------------------------------------------------------------
# Trails (512x128, seamless horizontally; TextureMode Wrap)
# ---------------------------------------------------------------------------
def trails(reg: Registry):
    def strip():
        cv = Canvas(512, 128)
        return cv, cv.X, cv.Y, (cv.X + 4) / 8  # u in 0..1

    # Neon (tintable)
    cv, X, Y, u = strip()
    d = np.abs(Y) - 0.12
    a = np.clip(coverage(d, cv) + glow_of(d, 0.25) * 0.7, 0, 1)
    reg.save("trail_neon", finish(cv, 0.8 + 0.2 * coverage(np.abs(Y) - 0.05, cv), a), "trails", "trail",
             "Hot neon ribbon. Trail/Beam, tint any colour (Neon trail, Neon board).")

    # Water (tintable): wavy ribbon + bubbles
    cv, X, Y, u = strip()
    yline = 0.18 * np.sin(u * 2 * math.pi * 2)
    d = np.abs(Y - yline) - 0.22
    a = coverage(d, cv, soft=0.05) * 0.75
    for k in range(6):
        bx = -4 + (k + 0.5) * 8 / 6
        a = np.maximum(a, coverage(np.abs(np.hypot(X - bx, Y - 0.45 * math.sin(k * 2.1)) - 0.16) - 0.03, cv))
    reg.save("trail_water", soft(cv, np.clip(a, 0, 1)), "trails", "trail",
             "Wavy water ribbon with bubbles. Water/Splash trail; jump trail while launching.")

    # Stars (tintable)
    cv, X, Y, u = strip()
    a = np.zeros_like(X)
    for k in range(8):
        sx = -4 + (k + 0.5)
        sy = 0.35 * math.sin(k * 1.3)
        s = 0.35 if k % 2 == 0 else 0.22
        dd = star(X, Y, sx, sy, s, s * 0.18, points=4, roundness=0.5)
        a = np.maximum(a, np.clip(coverage(dd, cv) + glow_of(dd, 0.08) * 0.5, 0, 1))
    reg.save("trail_stars", soft(cv, a), "trails", "trail", "Sparkle chain. Star trail, Secret pets.")

    # Studs (tintable)
    cv, X, Y, u = strip()
    a = np.zeros_like(X)
    lum = np.full_like(X, 0.7)
    for k in range(8):
        sx = -4 + (k + 0.5)
        top = ellipse(X, Y, sx, 0.1, 0.36, 0.17)
        side = np.maximum(np.abs(X - sx) - 0.36, np.maximum(Y - 0.1, -0.15 - Y))
        bottom = ellipse(X, Y, sx, -0.15, 0.36, 0.17)
        a = np.maximum(a, coverage(union(top, side, bottom), cv))
        lum = np.where(coverage(top, cv) > 0.5, 1.0, lum)
    reg.save("trail_studs", finish(cv, lum, a), "trails", "trail", "Row of studs. Stud trail (tint gold for VIP).")

    # Rainbow (baked): bands across the width
    cv, X, Y, u = strip()
    t = (Y + 1) / 2
    a = coverage(np.abs(Y) - 0.85, cv) * (0.85 + 0.15 * np.sin(u * 2 * math.pi * 4))
    save_color(reg, "trail_rainbow", lerp_colors(1 - t, RAINBOW), a, cv, "trails", "trail",
               "Baked rainbow bands. Rainbow trail, Rainbow Jump event.")

    # Fire (baked)
    cv, X, Y, u = strip()
    n = np.zeros_like(X)
    for k, per in enumerate([3, 5, 9]):
        n += np.sin(u * 2 * math.pi * per + k * 1.3 + Y * 3) / (k + 1)
    width = 0.55 + 0.25 * n / 1.8
    d = np.abs(Y) - width
    heat = np.clip(1 - np.abs(Y) / np.maximum(width, 1e-3), 0, 1)
    a = coverage(d, cv)
    rgb = lerp_colors(heat, [(220, 40, 30), (255, 140, 30), (255, 240, 140)])
    save_color(reg, "trail_fire", rgb, a, cv, "trails", "trail", "Baked flame ribbon. Fire trail, Meteor event.")

    # Galaxy (baked)
    cv, X, Y, u = strip()
    from vfx2d import tileable_fbm
    nn = tileable_fbm(X.shape, 2, 51, octaves=4)
    a = coverage(np.abs(Y) - 0.8, cv) * np.clip(0.35 + nn, 0, 1)
    rgb = lerp_colors(nn, [(60, 30, 150), (170, 60, 220), (255, 110, 200), (110, 220, 255)])
    rng = np.random.default_rng(3)
    for _ in range(40):
        sx, sy = rng.uniform(-4, 4), rng.uniform(-0.7, 0.7)
        s = np.exp(-(np.hypot(X - sx, Y - sy) / 0.03) ** 2)
        rgb = rgb * (1 - s[..., None]) + s[..., None]
        a = np.maximum(a, s * coverage(np.abs(Y) - 0.8, cv))
    save_color(reg, "trail_galaxy", rgb, a, cv, "trails", "trail", "Baked nebula ribbon with stars. Galaxy trail.")


def build(reg: Registry):
    print("wind:")
    wind(reg)
    print("magic:")
    magic(reg)
    print("eggs:")
    eggs(reg)
    print("auras:")
    auras(reg)
    print("trails:")
    trails(reg)
