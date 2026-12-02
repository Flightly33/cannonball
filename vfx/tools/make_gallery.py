"""Builds vfx/gallery.html: a browsable specimen page for the whole VFX pack.

The page embeds the manifest, loads images from textures/ and previews/ next to it, plays
flipbooks, and live-tints every tintable texture with the game's splash colours.
Usage: python vfx/tools/make_gallery.py   (then open vfx/gallery.html via any static server)
"""
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

SECTIONS = [
    ("water", "Water & splash", "The splash is the reward. Layered sprites and flipbooks that scale from a plop to a tidal explosion."),
    ("wind", "Wind & speed", "Builds around the falling player: streaks, air rings, swirl bands, energy and lightning."),
    ("magic", "Magic & rewards", "Sparkles, studs, confetti, smoke and cartoon fire for rewards, records and rare moments."),
    ("rewards", "Coins & gems", "Blender-rendered spinning currency for bursts and reward popups."),
    ("eggs", "Egg hatching", "Cracks, shell shards and light rays for the in-world hatch."),
    ("auras", "Auras", "Rising wisps and stud-rune rings for cosmetic auras."),
    ("trails", "Trails", "Seamless ribbons for jump trails (TextureMode Wrap)."),
    ("skins", "Pool & board skins", "Seamless pool tiles and diving-board skins."),
    ("planets", "Planets", "Equirectangular maps for the Galaxy world skyline."),
    ("pets", "Pets", "Soft-toy pets: baked colour textures and transparent inventory icons."),
]

MESH_PREVIEW = {}  # mesh name -> preview file (filled from previews/mesh_*.png)

THEMES = [
    ("Blue", "#4fb8ff"), ("Aqua", "#38e6dc"), ("Purple", "#a46bff"), ("Pink", "#ff6fc4"),
    ("Orange", "#ff9a3c"), ("Green", "#5fe06a"), ("Gold", "#ffcf3a"), ("Rainbow", "rainbow"),
    ("Galaxy", "#c45cff"), ("Neon", "#3dffff"), ("Toxic", "#a6ff3a"), ("Fire", "#ff6a2a"), ("White", "#ffffff"),
]


def main():
    manifest = json.loads((ROOT / "manifest.json").read_text())
    for p in sorted((ROOT / "previews").glob("mesh_*.png")):
        MESH_PREVIEW[p.stem[5:]] = f"previews/{p.name}"
    for m in manifest["meshes"]:
        m["preview"] = MESH_PREVIEW.get(m["name"])
    data = {
        "textures": manifest["textures"],
        "meshes": manifest["meshes"],
        "sections": [{"id": s, "title": t, "blurb": b} for s, t, b in SECTIONS],
        "themes": [{"name": n, "color": c} for n, c in THEMES],
        "planetPreviews": sorted(f"previews/{p.name}" for p in (ROOT / "previews").glob("preview_planet_*.png")),
    }
    html = TEMPLATE.replace("/*__DATA__*/null", json.dumps(data, separators=(",", ":")))
    (ROOT / "gallery.html").write_text(html)
    print(f"wrote vfx/gallery.html ({len(html) // 1024} KB, {len(data['textures'])} textures, {len(data['meshes'])} meshes)")


TEMPLATE = r"""<title>Cannonball VFX Pack</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Fredoka:wght@500;600;700&family=Nunito:wght@400;600;700&family=JetBrains+Mono:wght@400;600&display=swap">
<style>
/* Layout: a night-pool specimen wall. Every asset sits on its own dark "stage" so white, tintable
   sprites read; a sticky splash-colour bar re-tints the whole wall live. */
:root {
  --bg: #061626;          /* pool at night */
  --surface: #0b2238;     /* card */
  --stage: #091b2e;       /* sprite backdrop */
  --stage-check: #0d2540;
  --line: #17395a;
  --fg: #e9f7ff;
  --muted: #8db1cb;
  --accent: #3fd8ff;      /* pool cyan */
  --hot: #ff8a5c;         /* coral, used sparingly */
  --font-display: "Fredoka", "Nunito", system-ui, sans-serif;
  --font-body: "Nunito", system-ui, -apple-system, "Segoe UI", sans-serif;
  --font-mono: "JetBrains Mono", ui-monospace, "SFMono-Regular", Menlo, monospace;
  color-scheme: dark;
}
* { box-sizing: border-box; }
body { background: var(--bg); color: var(--fg); font-family: var(--font-body); font-size: 15px; line-height: 1.5; }
body::before { content: ""; position: fixed; inset: 0 0 auto; height: env(safe-area-inset-top, 0px); z-index: 30; background: var(--bg); }
.wrap { max-width: 1240px; margin: 0 auto; padding-left: max(16px, env(safe-area-inset-left, 0px)); padding-right: max(16px, env(safe-area-inset-right, 0px)); }
header.hero { padding-block: 28px 18px; }
.eyebrow { font-family: var(--font-mono); font-size: 12px; letter-spacing: .12em; text-transform: uppercase; color: var(--accent); }
h1 { font-family: var(--font-display); font-weight: 700; font-size: clamp(30px, 6vw, 52px); line-height: 1.05; margin: 6px 0 10px; text-wrap: balance; }
.lede { color: var(--muted); max-width: 66ch; margin: 0; }
.stats { display: flex; flex-wrap: wrap; gap: 8px 18px; margin-top: 14px; font-family: var(--font-mono); font-size: 13px; color: var(--muted); }
.stats b { color: var(--fg); font-weight: 600; }

.bar { position: sticky; top: env(safe-area-inset-top, 0px); z-index: 20; background: color-mix(in srgb, var(--bg) 92%, transparent); backdrop-filter: blur(8px); border-bottom: 1px solid var(--line); }
.bar .wrap { display: flex; flex-wrap: wrap; align-items: center; gap: 10px 16px; padding-block: 10px; }
.bar-label { font-family: var(--font-mono); font-size: 11px; letter-spacing: .1em; text-transform: uppercase; color: var(--muted); }
.swatches { display: flex; flex-wrap: wrap; gap: 6px; }
.swatch { width: 30px; height: 30px; border-radius: 50%; border: 2px solid transparent; cursor: pointer; padding: 0; background: var(--c); box-shadow: inset 0 -3px 0 rgba(0,0,0,.25); }
.swatch[data-rainbow] { background: conic-gradient(#ff5050, #ffc832, #5aeb5a, #3cbeff, #aa5aff, #ff50c8, #ff5050); }
.swatch[aria-pressed="true"] { border-color: var(--fg); transform: scale(1.12); }
.swatch:focus-visible, .chip:focus-visible, .toggle:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
.theme-name { font-family: var(--font-display); font-weight: 600; min-width: 5.5em; }
.toggle { margin-left: auto; font: 600 13px var(--font-body); color: var(--fg); background: var(--surface); border: 1px solid var(--line); border-radius: 999px; padding: 6px 12px; cursor: pointer; }
nav.jump { display: flex; gap: 6px; overflow-x: auto; padding-block: 12px 4px; scrollbar-width: none; }
.chip { flex: none; font: 600 13px var(--font-body); color: var(--muted); text-decoration: none; border: 1px solid var(--line); border-radius: 999px; padding: 5px 12px; white-space: nowrap; }
.chip:hover { color: var(--fg); border-color: var(--accent); }

section.cat { padding-block: 26px 6px; scroll-margin-top: 110px; }
section.cat h2 { font-family: var(--font-display); font-weight: 600; font-size: 26px; margin: 0; }
section.cat p.blurb { color: var(--muted); margin: 4px 0 14px; max-width: 70ch; }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 220px), 1fr)); gap: 14px; }
.card { background: var(--surface); border: 1px solid var(--line); border-radius: 14px; overflow: hidden; display: flex; flex-direction: column; min-width: 0; }
.card.wide { grid-column: span 2; }
@media (max-width: 520px) { .card.wide { grid-column: span 1; } }
.stage { position: relative; aspect-ratio: 1 / 1; background-color: var(--stage); background-image: linear-gradient(45deg, var(--stage-check) 25%, transparent 25%, transparent 75%, var(--stage-check) 75%), linear-gradient(45deg, var(--stage-check) 25%, transparent 25%, transparent 75%, var(--stage-check) 75%); background-size: 22px 22px; background-position: 0 0, 11px 11px; max-width: 100%; }
.stage.strip { aspect-ratio: 3 / 1; }
.stage canvas, .stage img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: contain; image-rendering: auto; }
.meta { padding: 10px 12px 12px; display: flex; flex-direction: column; gap: 6px; min-width: 0; }
.name { font-family: var(--font-mono); font-size: 13px; font-weight: 600; overflow-wrap: anywhere; }
.tags { display: flex; flex-wrap: wrap; gap: 5px; }
.tag { font-family: var(--font-mono); font-size: 11px; color: var(--muted); border: 1px solid var(--line); border-radius: 6px; padding: 1px 6px; font-variant-numeric: tabular-nums; }
.tag.tint { color: var(--accent); border-color: color-mix(in srgb, var(--accent) 45%, var(--line)); }
.tag.fb { color: var(--hot); border-color: color-mix(in srgb, var(--hot) 45%, var(--line)); }
.usage { color: var(--muted); font-size: 13px; margin: 0; }
footer { color: var(--muted); font-size: 13px; padding-block: 30px 40px; border-top: 1px solid var(--line); margin-top: 30px; }
footer code { font-family: var(--font-mono); color: var(--fg); font-size: 12px; }
@media (prefers-reduced-motion: reduce) { .swatch[aria-pressed="true"] { transform: none; } }
</style>

<header class="hero"><div class="wrap">
  <div class="eyebrow">Cannonball Jump Simulator · VFX pack v1</div>
  <h1>Cannonball VFX Pack</h1>
  <p class="lede">Every texture, flipbook and mesh generated for the game: rendered in Blender, drawn as clean cartoon sprites, and ready for Roblox. Pick a splash colour to see how the tintable sprites recolour in game.</p>
  <div class="stats" id="stats"></div>
</div></header>

<div class="bar"><div class="wrap">
  <span class="bar-label">Splash colour</span>
  <div class="swatches" id="swatches" role="group" aria-label="Splash colour"></div>
  <span class="theme-name" id="themeName">Blue</span>
  <button class="toggle" id="anim" type="button" aria-pressed="true">Pause flipbooks</button>
</div></div>

<main class="wrap">
  <nav class="jump" id="jump" aria-label="Sections"></nav>
  <div id="sections"></div>
</main>
<footer><div class="wrap">
  Generated by <code>vfx/tools/build_textures.py</code> and <code>vfx/tools/blender_assets.py</code> (Blender 5.3, Cycles toon shading). Textures are white or grey where marked <span class="tag tint">tint</span>, so ParticleEmitter.Color recolours them. Flipbooks list their Roblox grid. Meshes are OBJ in studs, Y-up, front −Z.
</div></footer>

<script>
const DATA = /*__DATA__*/null;
const GRID = { Grid2x2: 2, Grid4x4: 4, Grid8x8: 8 };
const RANDOM_LIKE = /variants|confetti/;
let tint = "#4fb8ff", rainbow = false, playing = true;
const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
if (reduceMotion) playing = false;

// ---- header stats
const flipbooks = DATA.textures.filter(t => t.flipbook).length;
const tris = DATA.meshes.reduce((a, m) => a + m.triangles, 0);
document.getElementById("stats").innerHTML =
  `<span><b>${DATA.textures.length}</b> textures</span><span><b>${flipbooks}</b> flipbooks</span>` +
  `<span><b>${DATA.meshes.length}</b> meshes</span><span><b>${tris.toLocaleString()}</b> triangles total</span>`;

// ---- swatches
const sw = document.getElementById("swatches");
DATA.themes.forEach((t, i) => {
  const b = document.createElement("button");
  b.className = "swatch"; b.type = "button"; b.title = t.name; b.setAttribute("aria-label", t.name);
  b.setAttribute("aria-pressed", i === 0 ? "true" : "false");
  if (t.color === "rainbow") b.dataset.rainbow = "1"; else b.style.setProperty("--c", t.color);
  b.addEventListener("click", () => {
    sw.querySelectorAll(".swatch").forEach(x => x.setAttribute("aria-pressed", "false"));
    b.setAttribute("aria-pressed", "true");
    rainbow = t.color === "rainbow"; tint = rainbow ? "#ff5050" : t.color;
    document.getElementById("themeName").textContent = t.name;
    retintAll();
  });
  sw.appendChild(b);
});
const animBtn = document.getElementById("anim");
animBtn.textContent = playing ? "Pause flipbooks" : "Play flipbooks";
animBtn.setAttribute("aria-pressed", String(playing));
animBtn.addEventListener("click", () => {
  playing = !playing; animBtn.textContent = playing ? "Pause flipbooks" : "Play flipbooks";
  animBtn.setAttribute("aria-pressed", String(playing));
});

// ---- cards
const sprites = [];
function tag(text, cls) { const s = document.createElement("span"); s.className = "tag" + (cls ? " " + cls : ""); s.textContent = text; return s; }
function card(title, tags, usage, wide) {
  const c = document.createElement("article"); c.className = "card" + (wide ? " wide" : "");
  const stage = document.createElement("div"); stage.className = "stage"; c.appendChild(stage);
  const meta = document.createElement("div"); meta.className = "meta";
  const n = document.createElement("div"); n.className = "name"; n.textContent = title; meta.appendChild(n);
  const tg = document.createElement("div"); tg.className = "tags"; tags.forEach(t => tg.appendChild(t)); meta.appendChild(tg);
  if (usage) { const u = document.createElement("p"); u.className = "usage"; u.textContent = usage; meta.appendChild(u); }
  c.appendChild(meta);
  return { el: c, stage };
}

function textureCard(t) {
  const strip = t.size[0] / t.size[1] >= 2.5;
  const tags = [tag(`${t.size[0]}×${t.size[1]}`)];
  if (t.flipbook) tags.push(tag(`${t.flipbook} · ${t.frames}f`, "fb"));
  if (t.tintable) tags.push(tag("tint", "tint"));
  tags.push(tag(t.kind));
  const { el, stage } = card(t.name, tags, t.usage, strip);
  if (strip) stage.classList.add("strip");
  const canvas = document.createElement("canvas");
  stage.appendChild(canvas);
  const img = new Image();
  img.decoding = "async";
  img.src = t.file;
  const s = { t, img, canvas, tinted: null, frame: 0, acc: Math.random(), grid: GRID[t.flipbook] || 1, loaded: false };
  img.onload = () => { s.loaded = true; sizeCanvas(s); retint(s); draw(s); };
  sprites.push(s);
  return el;
}

function sizeCanvas(s) {
  const g = s.grid;
  const fw = s.img.naturalWidth / g, fh = s.img.naturalHeight / g;
  s.canvas.width = Math.min(512, fw); s.canvas.height = Math.round(s.canvas.width * fh / fw);
}

function retint(s) {
  if (!s.loaded) return;
  const w = s.img.naturalWidth, h = s.img.naturalHeight;
  if (!s.t.tintable) { s.tinted = s.img; return; }
  const c = s.tinted instanceof HTMLCanvasElement ? s.tinted : document.createElement("canvas");
  c.width = w; c.height = h;
  const x = c.getContext("2d");
  x.globalCompositeOperation = "source-over"; x.clearRect(0, 0, w, h);
  x.drawImage(s.img, 0, 0);
  x.globalCompositeOperation = "multiply"; x.fillStyle = tint; x.fillRect(0, 0, w, h);
  x.globalCompositeOperation = "destination-in"; x.drawImage(s.img, 0, 0);
  s.tinted = c;
}
function retintAll() { sprites.forEach(s => { retint(s); draw(s); }); }

function draw(s) {
  if (!s.loaded || !s.tinted) return;
  const g = s.grid, fw = s.img.naturalWidth / g, fh = s.img.naturalHeight / g;
  const total = s.t.frames || 1;
  const f = Math.min(s.frame, total - 1);
  const ctx = s.canvas.getContext("2d");
  ctx.clearRect(0, 0, s.canvas.width, s.canvas.height);
  ctx.drawImage(s.tinted, (f % g) * fw, Math.floor(f / g) * fh, fw, fh, 0, 0, s.canvas.width, s.canvas.height);
}

let last = performance.now(), hue = 0;
function tick(now) {
  const dt = Math.min(0.1, (now - last) / 1000); last = now;
  if (rainbow) {
    hue = (hue + dt * 90) % 360; tint = `hsl(${hue} 95% 62%)`;
    if (Math.floor(hue) % 6 === 0) retintAll();
  }
  if (playing) {
    for (const s of sprites) {
      if (s.grid === 1 || !s.loaded) continue;
      const total = s.t.frames || 1;
      const fps = RANDOM_LIKE.test(s.t.name) ? 2 : 18;
      s.acc += dt * fps;
      const loopLen = total + (RANDOM_LIKE.test(s.t.name) ? 0 : 6); // hold the last frame briefly
      const next = Math.floor(s.acc) % loopLen;
      if (next !== s.frame) { s.frame = next; draw(s); }
    }
  }
  requestAnimationFrame(tick);
}
requestAnimationFrame(tick);

// ---- sections
const root = document.getElementById("sections");
const jump = document.getElementById("jump");
function addSection(id, title, blurb, cards) {
  if (!cards.length) return;
  const sec = document.createElement("section"); sec.className = "cat"; sec.id = id;
  sec.innerHTML = `<h2></h2><p class="blurb"></p>`;
  sec.querySelector("h2").textContent = title; sec.querySelector(".blurb").textContent = blurb;
  const grid = document.createElement("div"); grid.className = "grid";
  cards.forEach(c => grid.appendChild(c)); sec.appendChild(grid); root.appendChild(sec);
  const a = document.createElement("a"); a.className = "chip"; a.href = "#" + id; a.textContent = title;
  jump.appendChild(a);
}
for (const s of DATA.sections) {
  let items = DATA.textures.filter(t => t.category === s.id);
  if (s.id === "pets") items = items.filter(t => t.kind === "icon").concat(items.filter(t => t.kind !== "icon"));
  addSection(s.id, s.title, s.blurb, items.map(textureCard));
  if (s.id === "planets") {
    const shots = DATA.planetPreviews.map(src => {
      const { el, stage } = card(src.split("/").pop().replace(".png", "").replace("preview_", ""), [tag("Blender render")], null);
      const im = document.createElement("img"); im.src = src; im.alt = "Rendered planet"; im.loading = "lazy"; stage.appendChild(im);
      return el;
    });
    addSection("planet-renders", "Planets, rendered", "The same maps on the planet_sphere mesh with toon shading and rings.", shots);
  }
}
const meshCards = DATA.meshes.map(m => {
  const { el, stage } = card(m.name, [tag(`${m.triangles.toLocaleString()} tris`), tag(m.category)], m.usage);
  if (m.preview) { const im = document.createElement("img"); im.src = m.preview; im.alt = m.name + " mesh preview"; im.loading = "lazy"; stage.appendChild(im); }
  return el;
});
addSection("meshes", "3D meshes", "OBJ files in studs (Y-up, front −Z) for MeshParts. Previews are rendered from the exported files themselves.", meshCards);
</script>
"""

if __name__ == "__main__":
    main()
