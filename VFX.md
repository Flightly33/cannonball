# Cannonball VFX Pack

**99 textures (14 flipbooks), 23 meshes, and a Luau effects library** for splashes, fall wind, auras, trails, egg hatching, pets, pool and board skins, and Galaxy-world planets.

**Gallery** (every asset, playing flipbooks, live splash-colour tinting): https://claude.ai/artifact/FdSyu4WJCFYivUESM5FrUX. It's private to your account until you share it from the page's Share menu.

## How it was made

- **2D sprites, flipbooks, tiles, planets:** drawn procedurally with signed-distance shapes, supersampled for clean edges (`vfx/tools/build_textures.py`).
- **3D meshes and rendered flipbooks:** built and rendered in **Blender 5.3** (headless, Cycles) with a toon shader and inverted-hull outlines (`vfx/tools/blender_assets.py`). This covers the 3D water crown, spinning coin and gem, pet bodies and icons, eggs, planets, wind spiral, aura shell and diving board.
- **No AI image generation.** Every frame is reproducible from the scripts, so anything can be re-rendered bigger, recoloured or restyled.

Art direction follows the game directive: bright cartoon look, stud motifs (stud particles, stud rune ring, stud trail, studded board, stud coin), a tropical palette, and readable silhouettes.

**Tintable textures are white or grey.** A single texture serves every splash colour (Blue, Aqua, Purple, Pink, Orange, Green, Gold, Rainbow, Galaxy, Neon, Toxic, Fire) through `ParticleEmitter.Color`, `Beam.Color` or `Trail.Color`. Textures that need fixed colours are baked: fire, confetti, rainbow, galaxy, skins and planets.

## What's in it

| Group | Assets |
|---|---|
| **Water & splash** | 3D-rendered water crown flipbook, 2D crown flipbook, spray burst flipbook, water column flipbook, droplet + 4 droplet variants, bubble, foam, mist, ripple ring, shockwave ring, impact flash, seamless pool caustics; meshes: splash crown, water column, wave-crest ring |
| **Wind & speed** | air streak, swirl band strip, speed-line screen overlay, air ring, energy streak, 4 lightning bolts, wind curl flipbook; meshes: spiral ribbon, air ring |
| **Magic & rewards** | sparkle, glow orb, twinkle flipbook, stud, heart, confetti (16 baked pieces), rainbow ring, galaxy dust, smoke puff flipbook, cartoon fire flipbook; spinning stud-coin and gem flipbooks; meshes: stud coin, gem |
| **Egg hatching** | crack-network decal, 4 shell shards, light-ray burst; meshes: egg + zig-zag shell halves |
| **Auras** | rising wisp strip, stud-rune ground ring, flame tongue; mesh: aura shell |
| **Trails** | water, neon, stars, studs, rainbow, fire, galaxy (seamless) |
| **Pool & board skins** | 8 seamless pool tiles (classic, tropical, neon, candy, lava, galaxy, gold, crystal); 10 board skins (wood, tropical, neon, candy, gold, rainbow, galaxy, lava, crystal, robotic); mesh: studded diving board |
| **Planets** | gas giant, ice, lava, candy, ocean, purple storm, moon (equirectangular), ring bands; meshes: planet sphere + ring |
| **Pets** | 9 soft-toy body meshes (one per shape) + a baked texture and a transparent icon for each of the 14 pets |

`vfx/manifest.json` lists every asset with its size, flipbook grid, whether it's tintable, and how to use it.

## Getting it into Roblox

Textures and meshes must be uploaded to Roblox before they render. Until then, every effect falls back to built-in Roblox textures, so nothing breaks.

### Recommended: Studio bulk import (no ids to copy)

1. **Add the library.** Insert `dist/ReplicatedStorage_VFX.rbxm` into **ReplicatedStorage**; it must be called `VFX`. It's already in the Rojo project and `CannonballDemo.rbxl`.
2. **Import the textures.** In **View → Asset Manager → Bulk Import**, select all of `vfx/textures/*.png`.
3. **Put the textures in a `VFXTextures` folder.** Create a Folder named `VFXTextures` in ReplicatedStorage. For each image, add a `Decal` (or a `StringValue`) named exactly like the file, without `.png`, and set its Texture (or Value) to the image. In Asset Manager, right-click an image → **Copy ID to Clipboard**.
4. **Import the meshes.** Import `vfx/meshes/*.obj` with Bulk Import or the 3D Importer. Put the resulting MeshParts in a Folder named `VFXMeshes` in ReplicatedStorage, keeping the file names. Tick **double-sided** for `wind_spiral`, `aura_shell` and `planet_ring`.

The library finds assets by name. When it resolves them, pets switch to the soft-toy meshes and the hatch effects use the new shards and light rays automatically.

### Alternative: ids in code

1. Put `name → rbxassetid://…` pairs in `vfx/asset_ids.json`.
2. Run:
   ```bash
   python vfx/tools/make_luau_assets.py
   ```
   This writes the ids into `src/shared/VFX/VFXAssets.luau`.

### Experimental: automatic upload

`vfx/tools/upload_assets.py` uploads every texture with an Open Cloud API key and fills `asset_ids.json` for you.

> **Untested:** it was written without access to a key, so it has never been run against the live API. Try it with `--only water_droplet` first.

## Using the effects

```lua
local VFX = game.ReplicatedStorage.VFX
local SplashVFX = require(VFX.SplashVFX)
local WindVFX = require(VFX.WindVFX)

-- When a player hits the water (run on each client that should see it):
SplashVFX.Play(impactPosition, SplashVFX.PowerFrom(fallSpeed, splashUpgradeMultiplier), "Galaxy")

-- While a player falls:
local wind = WindVFX.Attach(character, "Blue")
-- every frame:
wind:SetSpeed(math.abs(root.AssemblyLinearVelocity.Y))
-- on impact:
wind:Destroy()

-- Cosmetics:
local aura = require(VFX.AuraVFX).Attach(character, "Rainbow")    -- Aqua, Fire, Stud, Galaxy, Storm, Rainbow
local trail = require(VFX.TrailVFX).Attach(character, "Fire")     -- Water, Neon, Stars, Studs, Rainbow, Fire, Galaxy

-- World:
local World = require(VFX.WorldVFX)
World.Planet("planet_gas_orange", CFrame.new(0, 600, -900), 250, { Ring = true })
World.Caustics(poolFloor)                   -- animated caustic light on the pool floor
World.PoolSkin(poolFloor, "pool_tile_neon")
World.BoardSkin(boardMeshPart, "board_galaxy")
```

### Splash tiers

Each tier adds layers, matching directive section 8:

| Power | Tier | Layers added |
|---|---|---|
| 0+ | 1 | Impact flash, spray burst, droplets, ripple ring |
| 0.15+ | 2 | 3D water crown, foam |
| 0.25+ | 3 | Expanding shockwave, plus the wave-crest mesh once imported |
| 0.45+ | 4 | Water columns, mist |
| 0.75+ | 5 | Column ring, extra shockwaves, glitter |

Above 1.0 the splash keeps growing. Colour themes add their own extras: rainbow ring, galaxy dust, fire, toxic bubbles, gold coins, neon sparks.

### Wind tiers

`WindVFX.Tiers` sets the fall speeds (studs/s) at which each layer starts; tune them to your jumps.

| Tier | Starts at | What it adds |
|---|---|---|
| Low | 30 | Streaks |
| Medium | 110 | Air rings and swirl bands |
| High | 260 | Spiral mesh and energy streaks |
| Extreme | 520 | Lightning and a screen speed-line overlay |

### Settings

Set these attributes on the player from your settings menu:
- `VFXQuality`: `"Low"`, `"Medium"` or `"High"`. Low cuts particle counts by about 65% and drops the heavy layers.
- `CameraShake = false`: turns off the hatch camera shake.

## Try it

Open `CannonballDemo.rbxl` and press Play.

| Key | Action |
|---|---|
| 1–5 | Splash tiers |
| T | Cycle splash colour |
| Y | Cycle auras |
| U | Cycle trails |
| F | Fake 4-second high-speed fall into a splash |

## Regenerating or improving the art

```bash
pip install -r vfx/requirements.txt
```

The Blender module needs Python 3.13. You can also run the Blender scripts with a normal Blender install: `blender -b -P vfx/tools/blender_assets.py --`.

Then run each step in order:

```bash
python vfx/tools/build_textures.py
```
```bash
python vfx/tools/blender_assets.py
```
```bash
python vfx/tools/make_luau_assets.py
```
```bash
python vfx/tools/make_gallery.py
```
```bash
lune run tests/vfx.luau
```

1. Build the 2D sprites, tiles and planets (~70 s).
2. Build the meshes and 3D renders (~30 s on CPU).
3. Sync the Luau asset table.
4. Rebuild the gallery page.
5. Run the tests (they check sizes, Roblox limits and that every name used in code exists).

On a PC with a GPU you can raise render sizes and samples in `blender_assets.py`, or restyle any sprite: each one is a short function.

## Tests

`tests/vfx.luau` (22 tests) checks:
- **Files:** every manifest file exists at the stated size, within 1024 px.
- **Flipbooks:** each uses a real Roblox grid.
- **Meshes:** each has UVs and normals and stays under 10k triangles.
- **Asset table:** the Luau asset table matches the manifest.
- **Names:** every texture or mesh name used anywhere in `src/` exists in the pack.
- **Pets:** every pet has a mesh, texture and icon.
- **Effects:** every splash tier and colour, every wind tier, every aura, trail, planet and skin builds against Roblox's real class and property database, both with and without the pack imported.

Two problems these tests caught were fixed:
- The bottom egg shell had too many triangles (13k).
- Textures added after first use would never load.

## What hasn't been verified

- **None of this has been seen running inside Roblox.** The look in game depends on lighting, particle sizes and camera distance, so expect to tune `Size` and `Lifetime` numbers in `SplashVFX.luau` after a first look.
- **Roblox compresses textures and moderates every upload.** Images can take a few minutes to appear after import.
- **ForgeGUI was not used.** No AI image generation was available here, and generated images can't produce consistent flipbook frames or clean transparency anyway. They would still suit skybox, concept or icon art.
