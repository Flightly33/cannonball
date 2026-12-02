"""Generates every 2D texture in the VFX pack and records it in vfx/manifest.json.

Usage (any Python 3.10+ with numpy + pillow):
    python vfx/tools/build_textures.py            # everything
    python vfx/tools/build_textures.py water      # one group
"""
from __future__ import annotations

import sys
import time

from vfx2d import Registry, merge_manifest

import sprites_fx
import sprites_water
import surfaces

GROUPS = {
    "water": sprites_water.build,
    "fx": sprites_fx.build,
    "surfaces": surfaces.build,
}

if __name__ == "__main__":
    wanted = sys.argv[1:] or list(GROUPS)
    reg = Registry()
    t0 = time.time()
    for name in wanted:
        GROUPS[name](reg)
    merge_manifest("textures", reg.entries)
    print(f"done: {len(reg.entries)} textures in {time.time() - t0:.1f}s")
