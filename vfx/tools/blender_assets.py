"""
Blender (bpy) pipeline: builds every 3D VFX mesh, renders 3D flipbooks and icons.

Run headless with the `bpy` module (pip install bpy) or with Blender itself:
    python vfx/tools/blender_assets.py [group ...]
    blender -b -P vfx/tools/blender_assets.py -- [group ...]
Groups: water wind auras planets eggs rewards boards pets (default: all)

Meshes are exported as OBJ in studs (1 unit = 1 stud), Y-up, front = -Z, which is what
Roblox's importer expects. Renders use a light-independent toon shader (Cycles, emission
only) with inverted-hull outlines, so they look the same on any machine.
"""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path

import bpy  # noqa: I001  (must come first: it makes bmesh/mathutils importable)
import bmesh
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
MESH_DIR = ROOT / "meshes"
TEX_DIR = ROOT / "textures"
PREV_DIR = ROOT / "previews"
sys.path.insert(0, str(Path(__file__).resolve().parent))
from vfx2d import merge_manifest  # noqa: E402

LIGHT = Vector((-0.45, -0.6, 0.66)).normalized()  # toon light direction (Blender space)
MESH_ENTRIES: list[dict] = []
TEX_ENTRIES: list[dict] = []


# ---------------------------------------------------------------------------
# Scene / render helpers
# ---------------------------------------------------------------------------
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 12
    sc.cycles.use_denoising = False
    sc.cycles.max_bounces = 0
    sc.render.film_transparent = True
    sc.render.filter_size = 1.2
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    return sc


def socket(node, identifier_or_name, outputs=False):
    socks = node.outputs if outputs else node.inputs
    for s in socks:
        if s.identifier == identifier_or_name:
            return s
    for s in socks:
        if s.name == identifier_or_name and s.enabled:
            return s
    raise KeyError(identifier_or_name)


def toon_material(name, color=(1, 1, 1), shade=0.6, mid=0.84, rim=0.22, image=None, attribute=None,
                  emission_boost=1.0, alpha=1.0, spec=0.0):
    """Light-independent toon look: 3-step ramp on N·L, rim light, emission output."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = LIGHT
    nt.links.new(socket(geo, "Normal", True), dot.inputs[0])
    remap = nt.nodes.new("ShaderNodeMapRange")
    remap.inputs["From Min"].default_value = -1
    remap.inputs["From Max"].default_value = 1
    nt.links.new(socket(dot, "Value", True), remap.inputs["Value"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "CONSTANT"
    cr.elements[0].position = 0.0
    cr.elements[0].color = (shade, shade, shade, 1)
    cr.elements[1].position = 0.5
    cr.elements[1].color = (mid, mid, mid, 1)
    e = cr.elements.new(0.72)
    e.color = (1, 1, 1, 1)
    nt.links.new(socket(remap, "Result", True), ramp.inputs["Fac"])

    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        col_out = socket(tex, "Color", True)
    elif attribute is not None:
        attr = nt.nodes.new("ShaderNodeVertexColor")
        attr.layer_name = attribute
        col_out = socket(attr, "Color", True)
    else:
        rgb = nt.nodes.new("ShaderNodeRGB")
        rgb.outputs[0].default_value = (*color, 1)
        col_out = rgb.outputs[0]

    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    socket(mul, "Factor_Float").default_value = 1.0
    nt.links.new(col_out, socket(mul, "A_Color"))
    nt.links.new(socket(ramp, "Color", True), socket(mul, "B_Color"))

    lw = nt.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.35
    rim_ramp = nt.nodes.new("ShaderNodeValToRGB")
    rr = rim_ramp.color_ramp
    rr.interpolation = "CONSTANT"
    rr.elements[0].color = (0, 0, 0, 1)
    rr.elements[1].position = 0.78
    rr.elements[1].color = (rim, rim, rim, 1)
    nt.links.new(socket(lw, "Facing", True), rim_ramp.inputs["Fac"])
    add = nt.nodes.new("ShaderNodeMix")
    add.data_type = "RGBA"
    add.blend_type = "ADD"
    socket(add, "Factor_Float").default_value = 1.0
    nt.links.new(socket(mul, "Result_Color", True), socket(add, "A_Color"))
    nt.links.new(socket(rim_ramp, "Color", True), socket(add, "B_Color"))

    final = socket(add, "Result_Color", True)
    if spec > 0:
        # Cartoon specular dot: threshold N.H, with H = normalize(L + V) (V = Geometry.Incoming)
        hsum = nt.nodes.new("ShaderNodeVectorMath")
        hsum.operation = "ADD"
        hsum.inputs[1].default_value = LIGHT
        nt.links.new(socket(geo, "Incoming", True), hsum.inputs[0])
        hnorm = nt.nodes.new("ShaderNodeVectorMath")
        hnorm.operation = "NORMALIZE"
        nt.links.new(socket(hsum, "Vector", True), hnorm.inputs[0])
        ndh = nt.nodes.new("ShaderNodeVectorMath")
        ndh.operation = "DOT_PRODUCT"
        nt.links.new(socket(geo, "Normal", True), ndh.inputs[0])
        nt.links.new(socket(hnorm, "Vector", True), ndh.inputs[1])
        sramp = nt.nodes.new("ShaderNodeValToRGB")
        sr = sramp.color_ramp
        sr.interpolation = "CONSTANT"
        sr.elements[0].color = (0, 0, 0, 1)
        sr.elements[1].position = 0.975
        sr.elements[1].color = (spec, spec, spec, 1)
        nt.links.new(socket(ndh, "Value", True), sramp.inputs["Fac"])
        add2 = nt.nodes.new("ShaderNodeMix")
        add2.data_type = "RGBA"
        add2.blend_type = "ADD"
        socket(add2, "Factor_Float").default_value = 1.0
        nt.links.new(final, socket(add2, "A_Color"))
        nt.links.new(socket(sramp, "Color", True), socket(add2, "B_Color"))
        final = socket(add2, "Result_Color", True)
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Strength"].default_value = emission_boost
    nt.links.new(final, em.inputs["Color"])
    if alpha < 1:
        tr = nt.nodes.new("ShaderNodeBsdfTransparent")
        mix = nt.nodes.new("ShaderNodeMixShader")
        mix.inputs["Fac"].default_value = alpha
        nt.links.new(tr.outputs[0], mix.inputs[1])
        nt.links.new(em.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs["Surface"])
    else:
        nt.links.new(em.outputs[0], out.inputs["Surface"])
    return mat


def outline_material(color=(0.25, 0.25, 0.25)):
    mat = bpy.data.materials.new("Outline")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*color, 1)
    mix = nt.nodes.new("ShaderNodeMixShader")
    # Inverted hull: the hull's normals point inward, so its near side is "backfacing" and must be
    # invisible; only the far side (front-facing after the flip) shows, as a rim around the object.
    nt.links.new(socket(geo, "Backfacing", True), mix.inputs["Fac"])
    nt.links.new(em.outputs[0], mix.inputs[1])
    nt.links.new(tr.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return mat


def mesh_object(name, mesh, mat=None):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    if mat:
        mesh.materials.clear()
        mesh.materials.append(mat)
    return obj


def add_outline(obj, width=0.03, color=(0.25, 0.25, 0.25)):
    hull_mesh = obj.data.copy()
    for v in hull_mesh.vertices:
        v.co += v.normal * width
    hull_mesh.flip_normals()
    hull = mesh_object(obj.name + "_outline", hull_mesh, outline_material(color))
    hull.parent = obj  # follows any later move/rotation of the object
    hull.matrix_parent_inverse = Matrix.Identity(4)
    hull.matrix_basis = Matrix.Identity(4)
    return hull


def bm_to_mesh(bm, name, smooth=True):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    mesh.update()
    return mesh


def apply_modifiers(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    new = bpy.data.meshes.new_from_object(ev)
    obj.modifiers.clear()
    old = obj.data
    obj.data = new
    bpy.data.meshes.remove(old)
    return obj


def camera(sc, loc, target=(0, 0, 0), ortho=None, lens=50):
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = loc
    direction = Vector(target) - Vector(loc)
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho
    else:
        cam.data.lens = lens
    return cam


def render(sc, path, size, size_y=None):
    sc.render.resolution_x = size
    sc.render.resolution_y = size_y or size
    sc.render.resolution_percentage = 100
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def export_obj(objs, name, category, usage, extra=None):
    MESH_DIR.mkdir(parents=True, exist_ok=True)
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    path = MESH_DIR / f"{name}.obj"
    bpy.ops.wm.obj_export(filepath=str(path), export_selected_objects=True, export_materials=False,
                          export_uv=True, export_normals=True, apply_modifiers=True,
                          forward_axis="Z", up_axis="Y", global_scale=1.0)  # Blender -Y (front) -> -Z
    tris = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    entry = {"name": name, "file": f"meshes/{name}.obj", "category": category, "kind": "mesh",
             "triangles": tris, "usage": usage}
    if extra:
        entry.update(extra)
    MESH_ENTRIES.append(entry)
    print(f"  mesh {name:26s} {tris:6d} tris")
    return entry


def tex_entry(name, category, kind, usage, size, tint=False, flipbook=None, frames=1):
    e = {"name": name, "file": f"textures/{name}.png", "category": category, "kind": kind,
         "size": list(size), "tintable": tint, "usage": usage}
    if flipbook:
        e["flipbook"] = flipbook
        e["frames"] = frames
    TEX_ENTRIES.append(e)
    print(f"  tex  {name:26s} {size[0]}x{size[1]}")


def sheet_from_frames(paths, out, cols):
    from PIL import Image
    frames = [Image.open(p).convert("RGBA") for p in paths]
    fw, fh = frames[0].size
    rows = math.ceil(len(frames) / cols)
    sheet = Image.new("RGBA", (cols * fw, rows * fh), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        r, c = divmod(i, cols)
        sheet.paste(f, (c * fw, r * fh))
    sheet.save(out, optimize=True)
    for p in paths:
        Path(p).unlink()
    return sheet.size


def tmp_frame(name, i):
    d = PREV_DIR / "_frames"
    d.mkdir(parents=True, exist_ok=True)
    return d / f"{name}_{i:02d}.png"


def uv_cylindrical(mesh, v_scale=1.0):
    """u = angle around Z, v = height (normalised)."""
    uv = mesh.uv_layers.new(name="UVMap")
    zs = [v.co.z for v in mesh.vertices]
    z0, z1 = min(zs), max(zs)
    for poly in mesh.polygons:
        angs = []
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            angs.append(math.atan2(co.y, co.x) / (2 * math.pi) + 0.5)
        # keep a polygon on one side of the seam
        if max(angs) - min(angs) > 0.5:
            angs = [a + 1 if a < 0.5 else a for a in angs]
        for li, a in zip(poly.loop_indices, angs):
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            uv.data[li].uv = (a, (co.z - z0) / max(z1 - z0, 1e-6) * v_scale)


def ensure_uvs(mesh):
    """Spherical projection for meshes built without UVs (solid-colour props like coins/gems)."""
    if mesh.uv_layers:
        return
    uv = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        us = []
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            us.append(math.atan2(co.y, co.x) / (2 * math.pi) + 0.5)
        if max(us) - min(us) > 0.5:
            us = [u + 1 if u < 0.5 else u for u in us]
        for li, u in zip(poly.loop_indices, us):
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            r = max(co.length, 1e-6)
            uv.data[li].uv = (u, math.acos(max(-1.0, min(1.0, co.z / r))) / math.pi)


def preview(name, objs_builder, cam_loc, ortho, size=512, outline=0.03):
    """Render a still preview for the gallery."""
    sc = reset()
    objs = objs_builder()
    for o in list(objs):
        if outline:
            add_outline(o, outline, (0.15, 0.18, 0.28))
    camera(sc, cam_loc, ortho=ortho)
    PREV_DIR.mkdir(parents=True, exist_ok=True)
    render(sc, PREV_DIR / f"{name}.png", size)


# ---------------------------------------------------------------------------
# WATER: splash crown, water column, wave ring
# ---------------------------------------------------------------------------
def crown_mesh(height=1.0, flare=0.6, spikes=9, droplet_lift=0.25, droplet_spread=0.0, seed=3, seg=72, rings=14):
    rng = np.random.default_rng(seed)
    amp = rng.uniform(0.7, 1.0, spikes)
    bm = bmesh.new()
    verts = []
    for j in range(rings + 1):
        t = j / rings
        row = []
        for i in range(seg):
            th = i / seg * 2 * math.pi
            k = (th / (2 * math.pi)) * spikes
            idx = int(k) % spikes
            frac = k - int(k)
            a = amp[idx] * (1 - frac) + amp[(idx + 1) % spikes] * frac
            spike = 0.45 + 0.55 * a * abs(math.cos(th * spikes / 2)) ** 3
            z = t * height * spike
            r = 1.0 + flare * t * t + 0.04 * math.sin(th * 5 + t * 4)
            row.append(bm.verts.new((math.cos(th) * r, math.sin(th) * r, z)))
        verts.append(row)
    for j in range(rings):
        for i in range(seg):
            a, b = verts[j][i], verts[j][(i + 1) % seg]
            c, d = verts[j + 1][(i + 1) % seg], verts[j + 1][i]
            bm.faces.new((a, b, c, d))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # droplets off the spike tips
    for s in range(spikes):
        th = (s + 0.0) / spikes * 2 * math.pi
        r = 1.0 + flare + 0.15 + droplet_spread * 0.8
        z = height * (0.45 + 0.55 * amp[s]) + droplet_lift
        m = Matrix.Translation((math.cos(th) * r, math.sin(th) * r, z)) @ Matrix.Scale(0.11 * (0.7 + 0.3 * amp[s]), 4)
        bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=1.0, matrix=m)
    mesh = bm_to_mesh(bm, "Crown")
    return mesh


def water(sc_unused=None):
    print("water meshes:")
    sc = reset()
    mesh = crown_mesh()
    obj = mesh_object("splash_crown", mesh)
    sol = obj.modifiers.new("Thick", "SOLIDIFY")
    sol.thickness = 0.08
    sol.offset = 0
    apply_modifiers(obj)
    uv_cylindrical(obj.data)
    export_obj([obj], "splash_crown", "water",
               "Stylised water crown with droplets (radius ~1.6, height ~1). MeshPart, Material Glass or "
               "SmoothPlastic + Transparency 0.15, tween Size up and Transparency to 1 at impact.")

    # Water column (tapered, lumpy, with a head blob)
    sc = reset()
    bm = bmesh.new()
    rng = np.random.default_rng(4)
    seg, rings = 32, 24
    rows = []
    for j in range(rings + 1):
        t = j / rings
        row = []
        for i in range(seg):
            th = i / seg * 2 * math.pi
            r = (0.55 * (1 - 0.65 * t) + 0.08) * (1 + 0.08 * math.sin(th * 3 + t * 9) + 0.06 * math.sin(t * 17))
            row.append(bm.verts.new((math.cos(th) * r, math.sin(th) * r, t * 4.0)))
        rows.append(row)
    for j in range(rings):
        for i in range(seg):
            bm.faces.new((rows[j][i], rows[j][(i + 1) % seg], rows[j + 1][(i + 1) % seg], rows[j + 1][i]))
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=0.42, matrix=Matrix.Translation((0, 0, 4.0)))
    for k in range(4):
        m = Matrix.Translation((rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), 4.5 + k * 0.45))
        bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=0.22 - k * 0.04, matrix=m)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = mesh_object("water_column", bm_to_mesh(bm, "Column"))
    uv_cylindrical(obj.data)
    export_obj([obj], "water_column", "water",
               "Water jet with head blob (height ~5.5). Scale Y from 0 to full over 0.25s at impact, then fade. "
               "Use several for Massive splashes.")

    # Wave ring: raised ring crest for the expanding surface wave
    sc = reset()
    bm = bmesh.new()
    seg, prof = 96, 10
    rows = []
    for j in range(prof + 1):
        s = j / prof
        r = 0.75 + 0.25 * s
        z = 0.22 * math.sin(math.pi * s) ** 1.5
        rows.append([bm.verts.new((math.cos(i / seg * 2 * math.pi) * r, math.sin(i / seg * 2 * math.pi) * r, z))
                     for i in range(seg)])
    for j in range(prof):
        for i in range(seg):
            bm.faces.new((rows[j][i], rows[j][(i + 1) % seg], rows[j + 1][(i + 1) % seg], rows[j + 1][i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = mesh_object("water_wave_ring", bm_to_mesh(bm, "Wave"))
    uv = obj.data.uv_layers.new(name="UVMap")
    for li, loop in enumerate(obj.data.loops):
        co = obj.data.vertices[loop.vertex_index].co
        uv.data[li].uv = (co.x * 0.5 + 0.5, co.y * 0.5 + 0.5)  # planar, so ring textures map directly
    export_obj([obj], "water_wave_ring", "water",
               "Raised circular wave crest (radius 1). Lay on the water, tween Size outward + fade: the expanding "
               "shockwave wave. Planar UVs, so shockwave_ring/ripple_ring textures also fit.")

    # 3D crown flipbook (3/4 view), tintable greys
    print("water renders:")
    paths = []
    for f in range(16):
        t = (f + 0.5) / 16
        sc = reset()
        rise = math.sin(min(1.0, t / 0.45) * math.pi / 2)
        fall = max(0.0, (t - 0.45) / 0.55)
        h = 1.15 * rise * (1 - 0.8 * fall ** 1.3)
        mesh = crown_mesh(height=max(h, 0.05), flare=0.35 + 0.7 * t, droplet_lift=0.15 + 0.9 * max(0, t - 0.3)
                          - 1.6 * max(0, t - 0.3) ** 2, droplet_spread=0.6 * t)
        obj = mesh_object("crown", mesh, toon_material("water", (0.97, 0.97, 0.97), shade=0.42, mid=0.7, rim=0.2, spec=0.7))
        sol = obj.modifiers.new("Thick", "SOLIDIFY")
        sol.thickness = 0.06
        apply_modifiers(obj)
        add_outline(obj, 0.035, (0.3, 0.3, 0.3))
        camera(sc, (0, -6.2, 3.6), target=(0, 0, 0.8), ortho=6.0)
        p = tmp_frame("crown3d", f)
        render(sc, p, 256)
        paths.append(p)
    size = sheet_from_frames(paths, TEX_DIR / "splash_crown3d_flipbook.png", 4)
    tex_entry("splash_crown3d_flipbook", "water", "flipbook",
              "Blender-rendered 3/4-view water crown rising, flinging droplets and collapsing (grey, tintable). "
              "Grid4x4 OneShot, billboard at the impact point. The hero splash layer.", size, tint=True,
              flipbook="Grid4x4", frames=16)
    preview("preview_splash_crown", lambda: [_tinted(crown_mesh(height=1.1, flare=0.7), (0.35, 0.75, 1.0))],
            (0, -6.2, 3.6), 5.0)


def _tinted(mesh, rgb, solid=0.06):
    obj = mesh_object("o", mesh, toon_material("m", rgb))
    if solid:
        sol = obj.modifiers.new("Thick", "SOLIDIFY")
        sol.thickness = solid
        apply_modifiers(obj)
    return obj


# ---------------------------------------------------------------------------
# WIND: spiral ribbon, air ring
# ---------------------------------------------------------------------------
def wind():
    print("wind meshes:")
    sc = reset()
    bm = bmesh.new()
    n, turns, radius, height, width = 160, 2.5, 1.3, 4.0, 0.32
    rows = []
    for i in range(n + 1):
        s = i / n
        th = s * turns * 2 * math.pi
        r = radius * (0.85 + 0.3 * math.sin(s * math.pi))
        w = width * math.sin(math.pi * s) ** 0.5
        cx, cy, cz = math.cos(th) * r, math.sin(th) * r, s * height
        rows.append((bm.verts.new((cx, cy, cz - w / 2)), bm.verts.new((cx, cy, cz + w / 2))))
    for i in range(n):
        bm.faces.new((rows[i][0], rows[i + 1][0], rows[i + 1][1], rows[i][1]))
    obj = mesh_object("wind_spiral", bm_to_mesh(bm, "Spiral"))
    uv = obj.data.uv_layers.new(name="UVMap")
    for poly in obj.data.polygons:
        for li in poly.loop_indices:
            vi = obj.data.loops[li].vertex_index
            i, side = divmod(vi, 2)
            uv.data[li].uv = (i / n * 4, side)
    export_obj([obj], "wind_spiral", "wind",
               "2.5-turn helix ribbon (radius 1.3, height 4), U runs along the ribbon (tiles 4x). Weld around "
               "the falling player, spin it, TextureID = wind_swirl_strip / trail textures. Double-sided needed: "
               "set the MeshPart's DoubleSided in the importer.")

    sc = reset()
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=False, segments=64, radius1=1, radius2=1, depth=0.001)
    bm.free()
    bpy.ops.mesh.primitive_torus_add(major_radius=1.0, minor_radius=0.05, major_segments=64, minor_segments=8)
    obj = bpy.context.active_object
    obj.name = "wind_ring"
    for p in obj.data.polygons:
        p.use_smooth = True
    export_obj([obj], "wind_ring", "wind", "Thin air ring (radius 1). Spawn around a fast fall, tween Size + fade.")
    preview("preview_wind_spiral", lambda: [mesh_object("s", bpy.data.meshes.get("Spiral") or _spiral_mesh(),
                                                        toon_material("w", (0.75, 0.95, 1.0)))],
            (5, -5, 4), 7.5)


def _spiral_mesh():
    bm = bmesh.new()
    n, turns, radius, height, width = 160, 2.5, 1.3, 4.0, 0.32
    rows = []
    for i in range(n + 1):
        s = i / n
        th = s * turns * 2 * math.pi
        r = radius * (0.85 + 0.3 * math.sin(s * math.pi))
        w = width * math.sin(math.pi * s) ** 0.5
        cx, cy, cz = math.cos(th) * r, math.sin(th) * r, s * height
        rows.append((bm.verts.new((cx, cy, cz - w / 2 - 2)), bm.verts.new((cx, cy, cz + w / 2 - 2))))
    for i in range(n):
        bm.faces.new((rows[i][0], rows[i + 1][0], rows[i + 1][1], rows[i][1]))
    return bm_to_mesh(bm, "Spiral2")


# ---------------------------------------------------------------------------
# AURAS: wispy flame shell + ground halo
# ---------------------------------------------------------------------------
def auras():
    print("aura meshes:")
    sc = reset()
    bm = bmesh.new()
    seg, rings = 48, 16
    rows = []
    for j in range(rings + 1):
        t = j / rings
        row = []
        for i in range(seg):
            th = i / seg * 2 * math.pi
            r = 1.0 + 0.25 * math.sin(math.pi * t) - 0.55 * t * t + 0.06 * math.sin(th * 6 + t * 5)
            z = t * 3.2 + 0.25 * t * max(0, math.sin(th * 4)) ** 4
            row.append(bm.verts.new((math.cos(th) * r, math.sin(th) * r, z)))
        rows.append(row)
    for j in range(rings):
        for i in range(seg):
            bm.faces.new((rows[j][i], rows[j][(i + 1) % seg], rows[j + 1][(i + 1) % seg], rows[j + 1][i]))
    obj = mesh_object("aura_shell", bm_to_mesh(bm, "AuraShell"))
    uv_cylindrical(obj.data, v_scale=1.0)
    export_obj([obj], "aura_shell", "auras",
               "Open flame-shaped shell (radius 1, height 3.2), cylindrical UVs. TextureID = aura_wisp_strip, "
               "Transparency 0.2, Material Neon/ForceField, spin slowly around the player. Double-sided.")
    preview("preview_aura_shell", lambda: [mesh_object("a", bpy.data.meshes.new_from_object(obj)
                                                       if False else _aura_preview(), None)], (4, -5, 3), 6)


def _aura_preview():
    bm = bmesh.new()
    seg, rings = 48, 16
    rows = []
    for j in range(rings + 1):
        t = j / rings
        row = []
        for i in range(seg):
            th = i / seg * 2 * math.pi
            r = 1.0 + 0.25 * math.sin(math.pi * t) - 0.55 * t * t + 0.06 * math.sin(th * 6 + t * 5)
            z = t * 3.2 + 0.25 * t * max(0, math.sin(th * 4)) ** 4 - 1.6
            row.append(bm.verts.new((math.cos(th) * r, math.sin(th) * r, z)))
        rows.append(row)
    for j in range(rings):
        for i in range(seg):
            bm.faces.new((rows[j][i], rows[j][(i + 1) % seg], rows[j + 1][(i + 1) % seg], rows[j + 1][i]))
    mesh = bm_to_mesh(bm, "AuraPrev")
    uv_cylindrical(mesh)
    img = bpy.data.images.load(str(TEX_DIR / "aura_wisp_strip.png"))
    mat = toon_material("aura", image=img, shade=1, mid=1, rim=0, alpha=0.95)
    # use texture alpha
    nt = mat.node_tree
    tex = [n for n in nt.nodes if n.type == "TEX_IMAGE"][0]
    mix = [n for n in nt.nodes if n.type == "MIX_SHADER"][0]
    nt.links.new(socket(tex, "Alpha", True), mix.inputs["Fac"])
    tint = nt.nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    socket(tint, "Factor_Float").default_value = 1
    socket(tint, "B_Color").default_value = (0.65, 0.4, 1.0, 1)
    em = [n for n in nt.nodes if n.type == "EMISSION"][0]
    src = em.inputs["Color"].links[0].from_socket
    nt.links.new(src, socket(tint, "A_Color"))
    nt.links.new(socket(tint, "Result_Color", True), em.inputs["Color"])
    em.inputs["Strength"].default_value = 1.4
    mesh.materials.append(mat)
    return mesh


# ---------------------------------------------------------------------------
# PLANETS: sphere + ring meshes and lit previews of every planet texture
# ---------------------------------------------------------------------------
def planets():
    print("planet meshes:")
    sc = reset()
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=1.0)
    sph = bpy.context.active_object
    sph.name = "planet_sphere"
    for p in sph.data.polygons:
        p.use_smooth = True
    export_obj([sph], "planet_sphere", "planets",
               "UV sphere (radius 1) with equirectangular UVs: TextureID = any planet_* texture. Scale up to "
               "100-2000 studs for the Galaxy world skyline; spin slowly.")
    sc = reset()
    bm = bmesh.new()
    seg = 96
    inner, outer = 1.35, 2.3
    rows = [[bm.verts.new((math.cos(i / seg * 2 * math.pi) * r, math.sin(i / seg * 2 * math.pi) * r, 0))
             for i in range(seg)] for r in (inner, outer)]
    for i in range(seg):
        bm.faces.new((rows[0][i], rows[0][(i + 1) % seg], rows[1][(i + 1) % seg], rows[1][i]))
    ring = mesh_object("planet_ring", bm_to_mesh(bm, "Ring", smooth=False))
    uv = ring.data.uv_layers.new(name="UVMap")
    for li, loop in enumerate(ring.data.loops):
        vi = loop.vertex_index
        side, i = divmod(vi, seg)
        uv.data[li].uv = (float(side), i / seg)
    export_obj([ring], "planet_ring", "planets",
               "Flat planet ring (inner 1.35, outer 2.3): U = radius, so TextureID = planet_ring_strip. "
               "Double-sided; tilt ~20 degrees.")

    print("planet renders:")
    names = ["planet_gas_orange", "planet_ice", "planet_lava", "planet_candy", "planet_ocean",
             "planet_storm_purple", "planet_moon"]
    for nm in names:
        sc = reset()
        bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=1.0)
        o = bpy.context.active_object
        for p in o.data.polygons:
            p.use_smooth = True
        img = bpy.data.images.load(str(TEX_DIR / f"{nm}.png"))
        o.data.materials.append(toon_material(nm, image=img, shade=0.55, mid=0.85, rim=0.25))
        o.rotation_euler = (0.3, 0.2, 0.8)
        if nm in ("planet_gas_orange", "planet_storm_purple"):
            r = mesh_object("ring", bpy.data.meshes["Ring"].copy() if "Ring" in bpy.data.meshes else _ring_mesh())
            rimg = bpy.data.images.load(str(TEX_DIR / "planet_ring_strip.png"))
            rm = toon_material("ringm", image=rimg, shade=1, mid=1, rim=0, alpha=0.99)
            nt = rm.node_tree
            tex = [n for n in nt.nodes if n.type == "TEX_IMAGE"][0]
            mix = [n for n in nt.nodes if n.type == "MIX_SHADER"][0]
            nt.links.new(socket(tex, "Alpha", True), mix.inputs["Fac"])
            r.data.materials.append(rm)
            r.rotation_euler = (0.32, 0.22, 0)
        add_outline(o, 0.02, (0.1, 0.08, 0.2))
        camera(sc, (0, -6, 1.2), ortho=5.4 if nm in ("planet_gas_orange", "planet_storm_purple") else 2.6)
        render(sc, PREV_DIR / f"preview_{nm}.png", 384)


def _ring_mesh():
    bm = bmesh.new()
    seg = 96
    rows = [[bm.verts.new((math.cos(i / seg * 2 * math.pi) * r, math.sin(i / seg * 2 * math.pi) * r, 0))
             for i in range(seg)] for r in (1.35, 2.3)]
    for i in range(seg):
        bm.faces.new((rows[0][i], rows[0][(i + 1) % seg], rows[1][(i + 1) % seg], rows[1][i]))
    mesh = bm_to_mesh(bm, "Ring", smooth=False)
    uv = mesh.uv_layers.new(name="UVMap")
    for li, loop in enumerate(mesh.loops):
        side, i = divmod(loop.vertex_index, seg)
        uv.data[li].uv = (float(side), i / seg)
    return mesh


# ---------------------------------------------------------------------------
# EGGS: smooth egg + breakable shell halves
# ---------------------------------------------------------------------------
def egg_profile(t):
    """Radius of an egg at height fraction t in [0,1] (fuller at the bottom)."""
    return math.sin(math.pi * t) ** 0.85 * (1 + 0.18 * (0.5 - t))


def zigzag(th, cut, amp, n):
    """Height fraction of the break line at angle th: a sharp zig-zag around the egg."""
    tri = abs(((th / (2 * math.pi)) * n * 2) % 2 - 1)  # 0..1 triangle wave, n teeth
    return cut + amp * (tri - 0.5)


def egg_bmesh(seg=70, rings=None, height=3.0, cut=None, zig_amp=0.16, zig_n=7, part="all"):
    """Egg surface. With `cut`, returns only the top or bottom half; the half's boundary row follows the
    zig-zag exactly (seg is a multiple of 2*zig_n so every tooth corner is a vertex)."""
    rings = rings or (36 if cut is None else 20)  # halves get thickness, so fewer rings
    bm = bmesh.new()
    rows = []
    for j in range(rings + 1):
        f = j / rings
        row = []
        for i in range(seg):
            th = i / seg * 2 * math.pi
            if cut is None:
                t = f
            else:
                c = zigzag(th, cut, zig_amp, zig_n)
                t = c * f if part == "bottom" else c + (1 - c) * f
            r = 1.2 * egg_profile(t)
            row.append(bm.verts.new((math.cos(th) * r, math.sin(th) * r, t * height)))
        rows.append(row)
    for j in range(rings):
        for i in range(seg):
            bm.faces.new((rows[j][i], rows[j][(i + 1) % seg], rows[j + 1][(i + 1) % seg], rows[j + 1][i]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)  # weld the poles
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def eggs():
    print("egg meshes:")
    for part, name, usage in [
        ("all", "egg", "Smooth egg (2.4 x 3 x 2.4 studs), spherical UVs. TextureID = egg_crack_decal for a "
                       "cracked overlay (second, slightly larger MeshPart), or tint via Color."),
        ("top", "egg_shell_top", "Upper shell half with zig-zag break edge and thickness. Fly up/out at the burst."),
        ("bottom", "egg_shell_bottom", "Lower shell half with zig-zag edge. Stays, wobbles, fades at the burst."),
    ]:
        sc = reset()
        bm = egg_bmesh(cut=None if part == "all" else 0.56, part=part)
        mesh = bm_to_mesh(bm, name)
        obj = mesh_object(name, mesh)
        if part != "all":
            sol = obj.modifiers.new("Shell", "SOLIDIFY")
            sol.thickness = 0.09
            sol.offset = -1
            apply_modifiers(obj)
        uv_cylindrical(obj.data)
        obj.location.z = -1.5
        bpy.context.view_layer.update()
        obj.data.transform(Matrix.Translation((0, 0, -1.5)))
        obj.location.z = 0
        export_obj([obj], name, "eggs", usage)

    def egg_halves():
        objs = []
        for part, dz, col in [("bottom", 0, (0.45, 0.85, 1.0)), ("top", 0.7, (0.45, 0.85, 1.0))]:
            bm = egg_bmesh(cut=0.56, part=part)
            o = mesh_object(part, bm_to_mesh(bm, part), toon_material(part, col))
            sol = o.modifiers.new("Shell", "SOLIDIFY")
            sol.thickness = 0.09
            sol.offset = -1
            apply_modifiers(o)
            o.location = (0, 0, -1.5 + dz)
            if part == "top":
                o.rotation_euler = (0.3, 0.15, 0)
                o.location.x = 0.25
            objs.append(o)
        return objs
    preview("preview_egg_break", egg_halves, (0, -7, 2.5), 5.5)


# ---------------------------------------------------------------------------
# REWARDS: stud coin + gem (meshes + spinning flipbooks)
# ---------------------------------------------------------------------------
def coin_mesh():
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=48, radius1=1.0, radius2=1.0, depth=0.28)
    bmesh.ops.bevel(bm, geom=[e for e in bm.edges if len(e.link_faces) == 2 and
                              abs(e.link_faces[0].normal.z - e.link_faces[1].normal.z) > 0.5],
                    offset=0.06, segments=2, affect="EDGES")
    for zs in (0.14, -0.14):
        m = Matrix.Translation((0, 0, zs + (0.03 if zs > 0 else -0.03)))
        bmesh.ops.create_cone(bm, cap_ends=True, segments=32, radius1=0.48, radius2=0.48, depth=0.06, matrix=m)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm_to_mesh(bm, "Coin")


def gem_mesh():
    bm = bmesh.new()
    n = 8
    top = bm.verts.new((0, 0, 0.35))
    crown = [bm.verts.new((math.cos(i / n * 2 * math.pi) * 0.6, math.sin(i / n * 2 * math.pi) * 0.6, 0.35))
             for i in range(n)]
    girdle = [bm.verts.new((math.cos((i + 0.5) / n * 2 * math.pi), math.sin((i + 0.5) / n * 2 * math.pi), 0.0))
              for i in range(n)]
    bottom = bm.verts.new((0, 0, -1.0))
    for i in range(n):
        bm.faces.new((top, crown[i], crown[(i + 1) % n]))
        bm.faces.new((crown[i], girdle[i], crown[(i + 1) % n]))
        bm.faces.new((crown[(i + 1) % n], girdle[i], girdle[(i + 1) % n]))
        bm.faces.new((girdle[i], bottom, girdle[(i + 1) % n]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm_to_mesh(bm, "Gem", smooth=False)


def rewards():
    print("reward meshes:")
    sc = reset()
    o = mesh_object("coin", coin_mesh())
    ensure_uvs(o.data)
    o.rotation_euler = (math.pi / 2, 0, 0)
    bpy.context.view_layer.update()
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)
    export_obj([o], "stud_coin", "rewards", "Stud coin (diameter 2, faces front/back). Coin bursts and pickups; "
                                            "Material Metal, Color gold.")
    sc = reset()
    o = mesh_object("gem", gem_mesh())
    ensure_uvs(o.data)
    export_obj([o], "gem", "rewards", "Faceted gem (diameter 2). Gem rewards; Material Glass/Neon, any colour.")

    print("reward renders:")
    for name, builder, col, tint in [("coin_spin_flipbook", coin_mesh, (1.0, 0.74, 0.12), False),
                                     ("gem_spin_flipbook", gem_mesh, (0.95, 0.95, 0.95), True)]:
        paths = []
        for f in range(16):
            sc = reset()
            o = mesh_object("o", builder(), toon_material("m", col, shade=0.55, mid=0.82, rim=0.3))
            if name.startswith("coin"):
                o.rotation_euler = (math.pi / 2, 0, f / 16 * 2 * math.pi)
            else:
                o.rotation_euler = (0.25, 0, f / 16 * 2 * math.pi / 8 * 2)
            add_outline(o, 0.04, (0.45, 0.3, 0.05) if not tint else (0.35, 0.35, 0.35))
            camera(sc, (0, -6, 0.6 if name.startswith("coin") else 1.2), target=(0, 0, -0.1 if not tint else -0.2),
                   ortho=2.6)
            p = tmp_frame(name, f)
            render(sc, p, 128)
            paths.append(p)
        size = sheet_from_frames(paths, TEX_DIR / f"{name}.png", 4)
        tex_entry(name, "rewards", "flipbook",
                  ("Spinning gold stud coin. Grid4x4 Loop ~20fps. Coin bursts, reward popups (ImageLabel "
                   "flipbook via ImageRectOffset), currency icons." if not tint else
                   "Spinning faceted gem (grey, tint any colour). Grid4x4 Loop. Gem rewards and rare drops."),
                  size, tint=tint, flipbook="Grid4x4", frames=16)


# ---------------------------------------------------------------------------
# BOARDS: studded diving board plank
# ---------------------------------------------------------------------------
BOARD_DIMS = (16.0, 4.0, 0.6)  # studs


def board_mesh():
    L, W, T = BOARD_DIMS
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((L, W, T, 1)))
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.18, segments=3, affect="EDGES")
    for i in range(8):
        for j in range(2):
            m = Matrix.Translation((-L / 2 + (i + 0.5) * L / 8, -W / 2 + (j + 0.5) * W / 2, T / 2 + 0.1))
            bmesh.ops.create_cone(bm, cap_ends=True, segments=20, radius1=0.6, radius2=0.6, depth=0.2, matrix=m)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bm_to_mesh(bm, "Board")
    for p in mesh.polygons:
        p.use_smooth = abs(p.normal.z) < 0.99
    uv = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        side = poly.normal.z < 0.5  # sides & bottom: sample the trim colour at the board edge
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            if side:
                uv.data[li].uv = (0.5, 0.985)
            else:  # top-down planar: skins map along the plank
                uv.data[li].uv = ((co.x + L / 2) / L, (co.y + W / 2) / W)
    return mesh


def boards():
    print("board meshes:")
    reset()
    obj = mesh_object("diving_board", board_mesh())
    export_obj([obj], "diving_board", "boards",
               "Studded diving board plank, 16 x 4 x 0.6 studs (+0.2 studs), length along X. Planar top-down UVs: "
               "TextureID = any board_* skin. Pivot at centre; hinge end at -X.")

    def build_prev():
        img = bpy.data.images.load(str(TEX_DIR / "board_tropical.png"))
        o = mesh_object("b", board_mesh(), toon_material("bm", image=img, shade=0.6, mid=0.85, rim=0.2))
        o.rotation_euler = (0, 0, 0.35)
        return [o]
    preview("preview_diving_board", build_prev, (6, -14, 7), 18, outline=0)


# ---------------------------------------------------------------------------
# PETS: soft "toy" bodies (voxel-remeshed primitives), colour baked to a texture
# ---------------------------------------------------------------------------
def load_pet_config():
    """Reads pet colours/shapes straight from the game's EggConfig.luau."""
    src = (ROOT.parent / "src/shared/Eggs/EggConfig.luau").read_text()
    pets = {}
    import re
    for m in re.finditer(r'(\w+) = \{ Name = "([^"]+)", Rarity = "(\w+)", Shape = "(\w+)",\s*'
                         r'Color = Color3\.fromRGB\((\d+), (\d+), (\d+)\), Accent = Color3\.fromRGB\((\d+), (\d+), (\d+)\)',
                         src):
        pid, name, rarity, shape = m.group(1), m.group(2), m.group(3), m.group(4)
        col = tuple(int(m.group(i)) / 255 for i in (5, 6, 7))
        acc = tuple(int(m.group(i)) / 255 for i in (8, 9, 10))
        pets[pid] = {"name": name, "rarity": rarity, "shape": shape, "color": col, "accent": acc}
    return pets


# primitive = (kind, center xyz, radii xyz, colour key, rotation euler)
# Coordinates: Blender Z up, pet faces -Y (front). 1 unit ~ 1 stud; bodies ~2.2 studs.
def pet_shapes():
    S = {}
    S["Duck"] = [("ell", (0, 0, 0), (1.0, 1.1, 0.85), "body"), ("ell", (0, -0.55, 1.05), (0.68, 0.68, 0.68), "body"),
                 ("ell", (0, -1.28, 0.95), (0.36, 0.3, 0.13), "accent"),
                 ("ell", (-1.0, 0.15, 0.1), (0.2, 0.6, 0.42), "body"), ("ell", (1.0, 0.15, 0.1), (0.2, 0.6, 0.42), "body"),
                 ("ell", (0, 1.05, 0.45), (0.3, 0.35, 0.28), "body")]
    S["Crab"] = [("ell", (0, 0, 0), (1.15, 0.85, 0.6), "body"),
                 ("ell", (-1.45, -0.7, 0.25), (0.45, 0.4, 0.35), "accent"), ("ell", (1.45, -0.7, 0.25), (0.45, 0.4, 0.35), "accent"),
                 ("ell", (-0.35, -0.55, 0.7), (0.09, 0.09, 0.3), "body"), ("ell", (0.35, -0.55, 0.7), (0.09, 0.09, 0.3), "body")] + \
        [("ell", (s * 1.1, y, -0.45), (0.38, 0.09, 0.09), "body") for s in (-1, 1) for y in (-0.4, 0.05, 0.5)]
    S["Turtle"] = [("ell", (0, 0, -0.2), (0.9, 1.1, 0.42), "body"), ("ell", (0, 0.1, 0.25), (1.05, 1.1, 0.7), "accent"),
                   ("ell", (0, -1.35, 0.15), (0.48, 0.5, 0.45), "body")] + \
        [("ell", (sx * 0.95, sy * 0.7, -0.4), (0.35, 0.25, 0.13), "body") for sx in (-1, 1) for sy in (-1, 1)]
    S["Blob"] = [("ell", (0, 0, 0), (1.05, 1.05, 0.9), "body"), ("ell", (0, 0, 1.15), (0.25, 0.25, 0.35), "accent")]
    S["Penguin"] = [("ell", (0, 0, 0), (0.9, 0.9, 1.15), "body"), ("ell", (0, -0.6, -0.12), (0.62, 0.35, 0.9), "white"),
                    ("ell", (0, -0.98, 0.55), (0.24, 0.25, 0.12), "accent"),
                    ("ell", (-0.92, 0, -0.05), (0.13, 0.25, 0.55), "body"), ("ell", (0.92, 0, -0.05), (0.13, 0.25, 0.55), "body"),
                    ("ell", (-0.4, -0.3, -1.12), (0.25, 0.3, 0.08), "accent"), ("ell", (0.4, -0.3, -1.12), (0.25, 0.3, 0.08), "accent")]
    S["Fish"] = [("ell", (0, 0, 0), (0.7, 1.4, 0.7), "body"), ("ell", (0, -0.1, -0.38), (0.55, 1.1, 0.35), "accent"),
                 ("ell", (0, 0.15, 0.75), (0.09, 0.45, 0.35), "body"), ("ell", (0, 1.6, 0), (0.09, 0.3, 0.6), "body"),
                 ("ell", (-0.72, -0.2, -0.2), (0.3, 0.22, 0.08), "body"), ("ell", (0.72, -0.2, -0.2), (0.3, 0.22, 0.08), "body")]
    S["Axolotl"] = [("ell", (0, 0.35, -0.1), (0.7, 1.2, 0.55), "body"), ("ell", (0, -0.9, 0.15), (0.85, 0.7, 0.65), "body"),
                    ("ell", (0, 1.8, 0), (0.09, 0.6, 0.4), "accent")] + \
        [("ell", (s * 0.95, -0.7, 0.45 - k * 0.28), (0.28, 0.09, 0.09), "accent") for s in (-1, 1) for k in range(3)]
    S["Whale"] = [("ell", (0, 0, 0), (1.2, 1.6, 1.0), "body"), ("ell", (0, -0.05, -0.55), (0.95, 1.4, 0.5), "accent"),
                  ("ell", (-0.45, 1.85, 0.2), (0.45, 0.3, 0.08), "body"), ("ell", (0.45, 1.85, 0.2), (0.45, 0.3, 0.08), "body"),
                  ("ell", (-1.2, -0.3, -0.4), (0.4, 0.25, 0.08), "body"), ("ell", (1.2, -0.3, -0.4), (0.4, 0.25, 0.08), "body")]
    S["Jelly"] = [("ell", (0, 0, 0.4), (1.05, 1.05, 0.75), "body"), ("ell", (0, 0, 0.35), (0.65, 0.65, 0.45), "accent")] + \
        [("ell", (math.cos(a) * 0.55, math.sin(a) * 0.55, -0.55), (0.07, 0.07, 0.55), "accent")
         for a in [k / 6 * 2 * math.pi for k in range(6)]]
    return S


EYE_POS = {
    "Duck": [(-0.3, -1.12, 1.28, 0.13), (0.3, -1.12, 1.28, 0.13)],
    "Crab": [(-0.35, -0.6, 1.05, 0.15), (0.35, -0.6, 1.05, 0.15)],
    "Turtle": [(-0.22, -1.75, 0.3, 0.11), (0.22, -1.75, 0.3, 0.11)],
    "Blob": [(-0.38, -0.95, 0.25, 0.19), (0.38, -0.95, 0.25, 0.19)],
    "Penguin": [(-0.3, -0.82, 0.8, 0.13), (0.3, -0.82, 0.8, 0.13)],
    "Fish": [(-0.48, -0.95, 0.25, 0.13), (0.48, -0.95, 0.25, 0.13)],
    "Axolotl": [(-0.45, -1.48, 0.35, 0.12), (0.45, -1.48, 0.35, 0.12)],
    "Whale": [(-0.72, -1.38, 0.2, 0.14), (0.72, -1.38, 0.2, 0.14)],
    "Jelly": [(-0.35, -0.95, 0.35, 0.13), (0.35, -0.95, 0.35, 0.13)],
}


def ellipsoid_sdf(p, c, r):
    q = (p - np.asarray(c)) / np.asarray(r)
    return (np.linalg.norm(q, axis=1) - 1) * min(r)


def build_pet_mesh(shape_name):
    prims = pet_shapes()[shape_name]
    bm = bmesh.new()
    for kind, c, r, key in prims:
        m = Matrix.Translation(c) @ Matrix.Diagonal((*r, 1))
        bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=16, radius=1.0, matrix=m)
    body = mesh_object("body", bm_to_mesh(bm, "PetBody"))
    rem = body.modifiers.new("Remesh", "REMESH")
    rem.mode = "VOXEL"
    rem.voxel_size = 0.07
    sm = body.modifiers.new("Smooth", "SMOOTH")
    sm.iterations = 6
    sm.factor = 0.6
    dec = body.modifiers.new("Dec", "DECIMATE")
    dec.ratio = 0.35
    apply_modifiers(body)
    for p in body.data.polygons:
        p.use_smooth = True
    # Eyes are added after remeshing so they stay crisp
    bm = bmesh.new()
    bm.from_mesh(body.data)
    for (x, y, z, r) in EYE_POS[shape_name]:
        bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=r, matrix=Matrix.Translation((x, y, z)))
        bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=6, radius=r * 0.36,
                                  matrix=Matrix.Translation((x - r * 0.25, y - r * 0.75, z + r * 0.35)))
    bm.to_mesh(body.data)
    bm.free()
    for p in body.data.polygons:
        p.use_smooth = True
    return body, prims


def color_keys(mesh, prims, shape_name):
    """Per-vertex colour key from the nearest primitive (eyes/shines by position)."""
    co = np.array([v.co[:] for v in mesh.vertices])
    d = np.stack([ellipsoid_sdf(co, c, r) for (_, c, r, _) in prims], axis=1)
    keys = np.array([prims[i][3] for i in np.argmin(d, axis=1)], dtype=object)
    for (x, y, z, r) in EYE_POS[shape_name]:
        eye = np.linalg.norm(co - np.array([x, y, z]), axis=1) <= r * 1.02
        keys[eye] = "eye"
        sx, sy, sz = x - r * 0.25, y - r * 0.75, z + r * 0.35
        shine = np.linalg.norm(co - np.array([sx, sy, sz]), axis=1) <= r * 0.37
        keys[shine] = "shine"
    return keys


def bake_pet_texture(obj, keys, palette, out_path, size=256):
    mesh = obj.data
    attr = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
    for i, k in enumerate(keys):
        attr.data[i].color = (*palette[k], 1)
    # UV unwrap (smart project) in edit mode
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    img = bpy.data.images.new("PetTex", size, size, alpha=False)
    mat = bpy.data.materials.new("Bake")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(socket(vc, "Color", True), em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.nodes.active = tex
    mesh.materials.clear()
    mesh.materials.append(mat)
    sc = bpy.context.scene
    sc.cycles.bake_type = "EMIT"
    sc.render.bake.margin = 6
    bpy.ops.object.bake(type="EMIT")
    img.filepath_raw = str(out_path)
    img.file_format = "PNG"
    img.save()
    return img


def pets():
    print("pets:")
    cfg = load_pet_config()
    shapes_done = {}
    for pid, pet in sorted(cfg.items()):
        shape = pet["shape"]
        sc = reset()
        obj, prims = build_pet_mesh(shape)
        keys = color_keys(obj.data, prims, shape)
        palette = {"body": pet["color"], "accent": pet["accent"], "white": (0.97, 0.97, 0.97),
                   "eye": (0.07, 0.07, 0.1), "shine": (1, 1, 1)}
        tex_path = TEX_DIR / f"pet_{pid}.png"
        bake_pet_texture(obj, keys, palette, tex_path)
        tex_entry(f"pet_{pid}", "pets", "pet_texture",
                  f"Baked colours for {pet['name']} ({pet['rarity']}). TextureID for meshes/pet_{shape.lower()}.obj.",
                  (256, 256))
        if shape not in shapes_done:
            # center & size: ~2.4 studs long side
            export_obj([obj], f"pet_{shape.lower()}", "pets",
                       f"Soft toy {shape} body (voxel-remeshed, eyes included), front = -Z. Pair with the matching "
                       f"pet_<Id> texture. Replaces the part-built pet in EggModels.",
                       extra={"shape": shape})
            shapes_done[shape] = True
        # icon render
        img = bpy.data.images.load(str(tex_path))
        obj.data.materials.clear()
        obj.data.materials.append(toon_material("petm", image=img, shade=0.6, mid=0.85, rim=0.25, spec=0.55))
        add_outline(obj, 0.045, (0.12, 0.12, 0.2))
        obj.rotation_euler = (0, 0, math.radians(-28))
        camera(sc, (0, -9, 3.2), target=(0, 0, 0.1), ortho=4.6)
        render(sc, TEX_DIR / f"pet_icon_{pid}.png", 256)
        tex_entry(f"pet_icon_{pid}", "pets", "icon",
                  f"Inventory/shop icon for {pet['name']} (transparent PNG). ImageLabel instead of a ViewportFrame "
                  f"(much cheaper on mobile).", (256, 256))


MESH_COLORS = {"water": (0.4, 0.8, 1.0), "wind": (0.8, 0.95, 1.0), "auras": (0.75, 0.55, 1.0),
               "planets": (0.95, 0.75, 0.55), "eggs": (0.5, 0.85, 1.0), "rewards": (1.0, 0.78, 0.2),
               "boards": (0.3, 0.85, 0.8), "pets": (1.0, 0.85, 0.35)}


def mesh_previews():
    """Re-imports every exported OBJ (proves the files round-trip) and renders a 3/4 preview."""
    print("mesh previews (from the exported OBJ files):")
    manifest = json.loads((ROOT / "manifest.json").read_text())
    for m in manifest["meshes"]:
        sc = reset()
        bpy.ops.wm.obj_import(filepath=str(ROOT / m["file"]), forward_axis="Z", up_axis="Y")
        objs = [o for o in sc.objects if o.type == "MESH"]
        assert objs, f"{m['name']}: OBJ imported no geometry"
        o = objs[0]
        mat = toon_material("p", MESH_COLORS.get(m["category"], (0.8, 0.8, 0.8)), spec=0.4)
        o.data.materials.clear()
        o.data.materials.append(mat)
        for p in o.data.polygons:
            p.use_smooth = True
        bpy.context.view_layer.update()
        # frame the object: centre it, scale-independent ortho framing
        corners = [o.matrix_world @ Vector(c) for c in o.bound_box]
        lo = Vector((min(c.x for c in corners), min(c.y for c in corners), min(c.z for c in corners)))
        hi = Vector((max(c.x for c in corners), max(c.y for c in corners), max(c.z for c in corners)))
        centre, size = (lo + hi) / 2, max((hi - lo).length, 0.5)
        o.location -= centre
        add_outline(o, 0.012 * size, (0.12, 0.14, 0.24))
        camera(sc, (size * 0.9, -size * 1.4, size * 0.75), ortho=size * 1.05)
        render(sc, PREV_DIR / f"mesh_{m['name']}.png", 320)
        print(f"  preview {m['name']}")


GROUPS = {"water": water, "wind": wind, "auras": auras, "planets": planets, "eggs": eggs, "rewards": rewards,
          "boards": boards, "pets": pets, "previews": mesh_previews}

if __name__ == "__main__":
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else argv[1:]
    wanted = args or list(GROUPS)
    t0 = time.time()
    for g in wanted:
        GROUPS[g]()
    merge_manifest("meshes", MESH_ENTRIES)
    if TEX_ENTRIES:
        merge_manifest("textures", TEX_ENTRIES)
    frames = PREV_DIR / "_frames"
    if frames.exists() and not any(frames.iterdir()):
        frames.rmdir()
    print(f"done in {time.time() - t0:.1f}s: {len(MESH_ENTRIES)} meshes, {len(TEX_ENTRIES)} rendered textures")
