"""Seamless pool-tile skins, diving-board skins, pool caustics and planet textures (baked colour)."""
from __future__ import annotations

import math

import numpy as np

from sprites_fx import lerp_colors
from vfx2d import Registry, smoothstep, tileable_fbm


def to_u8(rgb, alpha=None):
    rgb = np.clip(rgb, 0, 1)
    if alpha is None:
        alpha = np.ones(rgb.shape[:2])
    return (np.concatenate([rgb, np.clip(alpha, 0, 1)[..., None]], 2) * 255 + 0.5).astype(np.uint8)


def hex3(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255


# ---------------------------------------------------------------------------
# Pool tiles (512, seamless: tile grid divides the image exactly)
# ---------------------------------------------------------------------------
def tile_grid(size, n, grout, radius):
    """Returns (tile_id_x, tile_id_y, inside_mask, local_u, local_v, edge_dist) for an n x n tile grid."""
    ys, xs = np.mgrid[0:size, 0:size].astype(float) + 0.5
    cell = size / n
    ix, iy = np.floor(xs / cell).astype(int), np.floor(ys / cell).astype(int)
    lu, lv = (xs % cell) / cell * 2 - 1, (ys % cell) / cell * 2 - 1  # -1..1 within tile
    half = 1 - grout
    qx, qy = np.abs(lu) - half + radius, np.abs(lv) - half + radius
    sd = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - radius
    inside = np.clip(0.5 - sd * cell / 1.5, 0, 1)
    return ix, iy, inside, lu, lv, sd


def tiles(reg: Registry):
    S = 512
    rng = np.random.default_rng(1)

    def make(name, n, grout_col, tile_cols, usage, grout=0.08, radius=0.18, gloss=0.25, pattern=None, extra=None):
        ix, iy, inside, lu, lv, sd = tile_grid(S, n, grout, radius)
        pick = rng.integers(0, len(tile_cols), (n, n))
        if pattern is not None:
            pick = pattern(n)
        cols = np.array([hex3(c) for c in tile_cols])
        tile_rgb = cols[pick[iy % n, ix % n]]
        # per-tile brightness jitter + soft bevel + glossy highlight
        jitter = rng.uniform(0.94, 1.05, (n, n))[iy % n, ix % n]
        bevel = 1 - 0.12 * smoothstep(-0.25, 0.0, sd)
        hl = np.exp(-(((lu + 0.35) / 0.35) ** 2 + ((lv + 0.4) / 0.22) ** 2)) * gloss
        rgb = tile_rgb * (jitter * bevel)[..., None] + hl[..., None]
        rgb = rgb * inside[..., None] + hex3(grout_col) * (1 - inside[..., None])
        if extra:
            rgb = extra(rgb, inside, lu, lv, ix, iy)
        reg.save(name, to_u8(rgb), "skins", "tile", usage, tint=False)

    make("pool_tile_classic", 8, "#bfefff", ["#5fd3f5", "#4cc6ef", "#73dcf8", "#3fb8e6"],
         "Classic pool mosaic (seamless). Texture on pool floor/walls, StudsPerTile 8.")
    make("pool_tile_tropical", 8, "#e9fbff", ["#2ed3c6", "#29c3d9", "#43e0d0", "#ffb347", "#ff7f6a"],
         "Tropical turquoise with coral/mango accents (seamless). Tropical Pool skin.",
         pattern=lambda n: np.where((np.add.outer(np.arange(n), np.arange(n)) % 5) == 0,
                                    rng.integers(3, 5, (n, n)), rng.integers(0, 3, (n, n))))

    def neon_glow(rgb, inside, lu, lv, ix, iy):
        glow = (1 - inside)[..., None] * hex3("#38f0ff") * 1.0
        edge = np.exp(-((1 - np.maximum(np.abs(lu), np.abs(lv))) / 0.06) ** 2)[..., None] * 0.35
        return rgb + glow + edge * hex3("#c24bff")
    make("pool_tile_neon", 8, "#38f0ff", ["#131a3a", "#161f45", "#10173a"],
         "Dark tiles with glowing cyan grout (seamless). Neon Aqua world / Neon Pool skin.", gloss=0.12,
         extra=neon_glow)
    make("pool_tile_candy", 8, "#fff4fa", ["#ff9ccf", "#ffffff"],
         "Pink & white candy checker (seamless). Candy Pool skin.", radius=0.32,
         pattern=lambda n: (np.add.outer(np.arange(n), np.arange(n)) % 2))

    def lava_cracks(rgb, inside, lu, lv, ix, iy):
        hot = (1 - inside)[..., None]
        n = tileable_fbm(rgb.shape[:2], 4, 77, octaves=3)[..., None]
        return rgb * (1 - hot) + hot * lerp_colors(n[..., 0], [(255, 80, 20), (255, 200, 60)])
    make("pool_tile_lava", 6, "#ff6a1a", ["#2b2230", "#332838", "#241c29"],
         "Basalt tiles with molten seams (seamless). Volcano world / Lava Pool skin.", gloss=0.1,
         radius=0.1, grout=0.1, extra=lava_cracks)

    def galaxy_stars(rgb, inside, lu, lv, ix, iy):
        r2 = np.random.default_rng(5)
        out = rgb + (1 - inside)[..., None] * hex3("#b46bff") * 0.6
        ys, xs = np.mgrid[0:S, 0:S]
        for _ in range(140):
            sx, sy = r2.integers(0, S, 2)
            dx = np.minimum(np.abs(xs - sx), S - np.abs(xs - sx))
            dy = np.minimum(np.abs(ys - sy), S - np.abs(ys - sy))
            out += np.exp(-(dx ** 2 + dy ** 2) / r2.uniform(0.6, 3.0))[..., None] * 0.9
        return out
    make("pool_tile_galaxy", 8, "#6a2bd1", ["#1b1145", "#22155a", "#2a1a66", "#170e3a"],
         "Deep-space tiles with stars (seamless). Galaxy Pool skin.", gloss=0.15, extra=galaxy_stars)
    make("pool_tile_gold", 8, "#fff1b8", ["#ffcc33", "#ffd84d", "#f5b82e", "#ffe27a"],
         "Shiny gold tiles (seamless). Golden Pool skin.", gloss=0.55)
    make("pool_tile_crystal", 8, "#ffffff", ["#bff6ff", "#a8ecff", "#d9fbff", "#9fe2ff"],
         "Icy crystal tiles (seamless). Crystal Pool skin.", gloss=0.6, radius=0.05)


# ---------------------------------------------------------------------------
# Pool caustics (white, seamless): tileable Voronoi F2-F1 light network
# ---------------------------------------------------------------------------
def caustics(reg: Registry):
    S = 512
    rng = np.random.default_rng(14)
    g = 6  # jittered grid: one feature point per cell, so points never bunch up (no streak artefacts)
    pts = [((i + 0.5 + rng.uniform(-0.35, 0.35)) / g, (j + 0.5 + rng.uniform(-0.35, 0.35)) / g)
           for i in range(g) for j in range(g)]
    ys, xs = (np.mgrid[0:S, 0:S].astype(float) + 0.5) / S
    # periodic domain warp keeps it seamless while bending the lines like real caustics
    xs = xs + 0.035 * (tileable_fbm((S, S), 2, 91, octaves=3) - 0.5) * 2
    ys = ys + 0.035 * (tileable_fbm((S, S), 2, 92, octaves=3) - 0.5) * 2
    f1 = np.full((S, S), 9.0)
    f2 = np.full((S, S), 9.0)
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            for px, py in pts:
                d = np.hypot(xs - (px + ox), ys - (py + oy))
                f2 = np.where(d < f1, f1, np.minimum(f2, d))
                f1 = np.minimum(f1, d)
    edge = f2 - f1
    lines = np.exp(-(edge / 0.011) ** 2) + 0.35 * np.exp(-(edge / 0.03) ** 2)
    a = np.clip(lines, 0, 1)
    reg.save("water_caustics_tile", to_u8(np.ones((S, S, 3)), a), "water", "tile",
             "Seamless caustic light network (white). Two Texture objects on the pool floor scrolling in "
             "different directions (OffsetStudsU/V), Transparency 0.4: instantly beautiful pools.", tint=True)


# ---------------------------------------------------------------------------
# Diving board skins (512x256; top-face texture for the board mesh)
# ---------------------------------------------------------------------------
def boards(reg: Registry):
    W, H = 512, 256
    ys, xs = np.mgrid[0:H, 0:W].astype(float)
    u, v = xs / W, ys / H

    def studs(rgb, col, alpha=0.35, n=8):
        # embossed stud dots along the board: highlight top-left, shadow bottom-right
        cx = (np.floor(u * n) + 0.5) / n
        cy = (np.floor(v * 2) + 0.5) / 2
        dx, dy = (u - cx) * W / (W / n), (v - cy) * H / (H / 2)
        r = np.hypot(dx, dy)
        disc = np.clip((0.3 - r) * 40, 0, 1)
        shade = np.clip(-(dx + dy) * 2.2, -1, 1)
        return rgb * (1 - disc[..., None] * alpha) + disc[..., None] * alpha * (hex3(col) + shade[..., None] * 0.25)

    def edge(rgb, col, w=0.06):
        e = ((v < w) | (v > 1 - w) | (u > 1 - w * H / W)).astype(float)
        return rgb * (1 - e[..., None]) + hex3(col) * e[..., None]

    def save(name, rgb, usage):
        reg.save(name, to_u8(rgb), "skins", "board", usage, tint=False)

    # Wood: cartoon planks with grain
    plank = np.floor(v * 3)
    grain = np.sin((u * 18 + np.sin(v * 9 + plank * 2) * 0.6 + tileable_fbm((H, W), 3, 2) * 2) * math.pi)
    base = lerp_colors(0.5 + 0.25 * grain, [(170, 105, 55), (205, 140, 80), (230, 170, 105)])
    seams = (np.abs((v * 3) % 1 - 0.0) < 0.03) | (np.abs((v * 3) % 1 - 1) < 0.03)
    save("board_wood", studs(np.where(seams[..., None], base * 0.6, base), "#f2c38a", 0.25),
         "Cartoon wooden planks with studs. Starter Board.")
    stripes = ((u * 10 + v * 0) % 1 < 0.5)
    save("board_tropical", edge(studs(np.where(stripes[..., None], hex3("#2fd1c5"), hex3("#ffffff")), "#ffffff"),
                                "#ff8a4c"), "Teal/white stripes with mango trim. Poolside/Tropical Board.")
    neon = np.full((H, W, 3), hex3("#151b3d"))
    glow = np.exp(-(np.minimum(v, 1 - v) / 0.05) ** 2)[..., None] * hex3("#38f0ff") + \
        np.exp(-((u * 8) % 1 - 0.5) ** 2 / 0.002)[..., None] * hex3("#c24bff") * 0.6
    save("board_neon", studs(neon + glow, "#38f0ff", 0.5), "Dark board with glowing edges. Neon Board.")
    diag = (((u * W + v * H) / 48) % 1 < 0.5)
    save("board_candy", edge(np.where(diag[..., None], hex3("#ff8cc6"), hex3("#ffffff")), "#ff5fa2"),
         "Candy-cane diagonal stripes. Candy Board.")
    gold = lerp_colors(0.5 + 0.5 * np.sin(u * 6 + v * 3), [(225, 160, 30), (255, 210, 70), (255, 240, 170)])
    save("board_gold", studs(gold, "#fff3b0", 0.45), "Polished gold with studs. Gold Board.")
    from sprites_fx import RAINBOW
    save("board_rainbow", studs(lerp_colors(v, RAINBOW), "#ffffff", 0.3), "Rainbow bands. Rainbow Board.")
    nn = tileable_fbm((H, W), 3, 33, octaves=5)
    gal = lerp_colors(nn, [(30, 15, 80), (110, 40, 190), (230, 90, 210), (90, 210, 255)])
    rs = np.random.default_rng(4)
    for _ in range(90):
        sx, sy = rs.integers(0, W), rs.integers(0, H)
        gal += np.exp(-((xs - sx) ** 2 + (ys - sy) ** 2) / rs.uniform(0.5, 2.5))[..., None]
    save("board_galaxy", gal, "Nebula with stars. Galaxy/Cosmic Board.")
    rock = lerp_colors(tileable_fbm((H, W), 4, 61), [(35, 28, 40), (60, 48, 62)])
    veins = np.exp(-(np.abs(tileable_fbm((H, W), 2, 71, octaves=4) - 0.5) / 0.025) ** 2)
    save("board_lava", rock * (1 - veins[..., None]) + veins[..., None] * hex3("#ff7a1a") * 1.2,
         "Basalt with lava veins. Lava Board (pair with fire_flipbook particles).")
    facets = np.abs(np.sin(u * 11 + np.floor(v * 4) * 1.7)) * 0.5 + np.abs(np.sin(v * 7 - u * 3)) * 0.5
    save("board_crystal", lerp_colors(facets, [(150, 225, 255), (220, 250, 255), (255, 255, 255)]),
         "Icy faceted crystal. Crystal Board.")
    panel = np.full((H, W, 3), hex3("#9aa7b8"))
    seams_r = ((u * 4) % 1 < 0.015) | ((v * 2) % 1 < 0.03)
    panel = np.where(seams_r[..., None], hex3("#5d6878"), panel)
    hazard = (v > 0.86) & ((((u * W) + (v * H)) / 20) % 2 < 1)
    panel = np.where(hazard[..., None], hex3("#ffcc00"), np.where((v > 0.86)[..., None], hex3("#222831"), panel))
    save("board_robotic", studs(panel, "#dfe7f2", 0.5, n=16), "Metal panels, rivets, hazard stripe. Robotic Board.")


# ---------------------------------------------------------------------------
# Planets (1024x512 equirectangular, seamless on the sphere)
# ---------------------------------------------------------------------------
class Noise3:
    def __init__(self, seed, size=64):
        self.g = np.random.default_rng(seed).random((size, size, size))
        self.n = size

    def value(self, x, y, z):
        n = self.n
        xi, yi, zi = np.floor(x).astype(int), np.floor(y).astype(int), np.floor(z).astype(int)
        fx, fy, fz = x - xi, y - yi, z - zi
        fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
        g = self.g

        def at(dx, dy, dz):
            return g[(xi + dx) % n, (yi + dy) % n, (zi + dz) % n]
        c00 = at(0, 0, 0) * (1 - fx) + at(1, 0, 0) * fx
        c10 = at(0, 1, 0) * (1 - fx) + at(1, 1, 0) * fx
        c01 = at(0, 0, 1) * (1 - fx) + at(1, 0, 1) * fx
        c11 = at(0, 1, 1) * (1 - fx) + at(1, 1, 1) * fx
        c0 = c00 * (1 - fy) + c10 * fy
        c1 = c01 * (1 - fy) + c11 * fy
        return c0 * (1 - fz) + c1 * fz

    def fbm(self, x, y, z, octaves=5, freq=2.0):
        total, amp, norm = 0, 1.0, 0
        for o in range(octaves):
            f = freq * (2 ** o)
            total = total + amp * self.value(x * f + 17 * o, y * f + 31 * o, z * f + 7 * o)
            norm += amp
            amp *= 0.5
        return total / norm


def sphere_coords(W=1024, H=512):
    ys, xs = np.mgrid[0:H, 0:W].astype(float) + 0.5
    lon = xs / W * 2 * math.pi - math.pi
    lat = math.pi / 2 - ys / H * math.pi
    x = np.cos(lat) * np.cos(lon)
    y = np.sin(lat)
    z = np.cos(lat) * np.sin(lon)
    return x, y, z, lat


def posterize(t, steps):
    return np.round(np.clip(t, 0, 1) * steps) / steps


def planets(reg: Registry):
    x, y, z, lat = sphere_coords()
    usage = "Equirectangular planet map. Ball MeshPart / sphere mesh (planet_sphere.obj) TextureID; Galaxy world."

    n = Noise3(1)
    warp = n.fbm(x, y, z, 4, 1.5)
    bands = 0.5 + 0.5 * np.sin(y * 9 + warp * 4)
    rgb = lerp_colors(posterize(bands, 5), [(190, 80, 40), (235, 140, 60), (250, 200, 120), (255, 235, 190)])
    spot = np.exp(-(((np.arctan2(z, x) - 0.8) / 0.25) ** 2 + ((y + 0.25) / 0.09) ** 2))
    rgb = rgb * (1 - spot[..., None] * 0.8) + spot[..., None] * 0.8 * hex3("#d94a2b")
    reg.save("planet_gas_orange", to_u8(rgb), "planets", "planet", usage + " Gas giant with storm spot.", tint=False)

    n = Noise3(2)
    ridge = 1 - np.abs(n.fbm(x, y, z, 5, 2.5) * 2 - 1)
    ice = lerp_colors(posterize(n.fbm(x, y, z, 4, 1.2), 4), [(110, 190, 240), (170, 230, 255), (225, 248, 255)])
    cracks = smoothstep(0.88, 0.97, ridge)
    rgb = ice * (1 - cracks[..., None] * 0.5) + cracks[..., None] * 0.5 * hex3("#3c8fd6")
    cap = smoothstep(0.75, 0.82, np.abs(y))
    rgb = rgb * (1 - cap[..., None]) + cap[..., None]
    reg.save("planet_ice", to_u8(rgb), "planets", "planet", usage + " Ice planet with polar caps.", tint=False)

    n = Noise3(3)
    ridge = 1 - np.abs(n.fbm(x, y, z, 5, 2.0) * 2 - 1)
    rock = lerp_colors(posterize(n.fbm(x, y, z, 3, 3), 3), [(40, 25, 35), (75, 45, 55), (100, 60, 60)])
    lava = smoothstep(0.82, 0.93, ridge)
    rgb = rock * (1 - lava[..., None]) + lava[..., None] * lerp_colors(ridge, [(255, 90, 20), (255, 220, 80)])
    reg.save("planet_lava", to_u8(rgb), "planets", "planet", usage + " Molten lava world.", tint=False)

    n = Noise3(4)
    swirl = 0.5 + 0.5 * np.sin(np.arctan2(z, x) * 3 + y * 6 + n.fbm(x, y, z, 3, 1.5) * 5)
    rgb = lerp_colors(posterize(swirl, 4), [(255, 130, 200), (255, 190, 225), (170, 245, 220), (255, 250, 250)])
    sprinkles = (n.value(x * 60, y * 60, z * 60) > 0.93).astype(float)
    sp_col = lerp_colors(n.value(x * 60 + 5, y * 60, z * 60), [(255, 90, 90), (255, 220, 60), (80, 180, 255)])
    rgb = rgb * (1 - sprinkles[..., None]) + sprinkles[..., None] * sp_col
    reg.save("planet_candy", to_u8(rgb), "planets", "planet", usage + " Candy swirl with sprinkles.", tint=False)

    n = Noise3(5)
    land = n.fbm(x, y, z, 6, 1.6)
    ocean = lerp_colors(posterize(land / 0.55, 3), [(25, 90, 200), (40, 140, 230), (80, 200, 240)])
    green = lerp_colors(posterize((land - 0.55) / 0.2, 3), [(90, 200, 90), (60, 160, 70), (230, 220, 140)])
    is_land = smoothstep(0.545, 0.555, land)
    rgb = ocean * (1 - is_land[..., None]) + green * is_land[..., None]
    clouds = smoothstep(0.58, 0.64, Noise3(15).fbm(x * 1.3, y * 2.2, z * 1.3, 5, 1.8))
    rgb = rgb * (1 - clouds[..., None] * 0.85) + clouds[..., None] * 0.85
    reg.save("planet_ocean", to_u8(rgb), "planets", "planet", usage + " Ocean world with islands and clouds.",
             tint=False)

    n = Noise3(6)
    bands = 0.5 + 0.5 * np.sin(y * 14 + n.fbm(x, y, z, 4, 2) * 6)
    rgb = lerp_colors(posterize(bands, 5), [(60, 30, 130), (120, 60, 200), (190, 110, 255), (240, 200, 255)])
    reg.save("planet_storm_purple", to_u8(rgb), "planets", "planet", usage + " Purple storm giant.", tint=False)

    n = Noise3(7)
    base = lerp_colors(posterize(n.fbm(x, y, z, 4, 2.5), 4), [(120, 120, 135), (165, 165, 180), (205, 205, 215)])
    rng = np.random.default_rng(7)
    shade = np.zeros_like(x)
    for _ in range(38):
        th, ph = rng.uniform(0, 2 * math.pi), math.acos(rng.uniform(-1, 1))
        cx, cy, cz = math.sin(ph) * math.cos(th), math.cos(ph), math.sin(ph) * math.sin(th)
        ang = np.arccos(np.clip(x * cx + y * cy + z * cz, -1, 1))
        r = rng.uniform(0.04, 0.16)
        shade += np.where(ang < r, -0.25 + 0.4 * smoothstep(r * 0.7, r, ang), 0)
    rgb = base * (1 + shade[..., None])
    reg.save("planet_moon", to_u8(rgb), "planets", "planet", usage + " Cratered moon.", tint=False)

    # Ring strip: u = radius (inner->outer), alpha bands
    W, H = 512, 64
    u = (np.arange(W) + 0.5) / W
    rr = np.random.default_rng(8)
    bands = np.zeros(W)
    for _ in range(14):
        c, w, a = rr.uniform(0.05, 0.95), rr.uniform(0.01, 0.08), rr.uniform(0.3, 1)
        bands += a * np.exp(-((u - c) / w) ** 2)
    alpha = np.clip(bands, 0, 1) * smoothstep(0.0, 0.08, u) * (1 - smoothstep(0.92, 1.0, u))
    rgb = lerp_colors(u, [(255, 230, 190), (230, 170, 120), (255, 240, 220)])
    reg.save("planet_ring_strip", to_u8(np.broadcast_to(rgb, (H, W, 3)).copy(), np.broadcast_to(alpha, (H, W))),
             "planets", "planet", "Planet ring bands (U = inner->outer radius). Texture for planet_ring.obj.",
             tint=True)


def build(reg: Registry):
    print("pool tiles:")
    tiles(reg)
    print("caustics:")
    caustics(reg)
    print("boards:")
    boards(reg)
    print("planets:")
    planets(reg)
