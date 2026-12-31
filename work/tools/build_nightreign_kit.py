"""
Blender 5.3 headless generator for Nightreign-inspired Gothic Ruin 3D Kit v3 (Arms Factory Scale).
- TILE = 2.4m -> 56x42 arena = 134.4m x 100.8m (authentic Arms Factory / Moonlit scale!)
- Tall 5.6m+ Strong Room ceilings & support piers so 3rd-person camera NEVER clips roof/rafters!
- 3 Iconic Landmarks: NW Gothic Belfry (17m), SE Foundry Twin Smokestacks (17m), SW Killer Shack (小木屋)
- Grand Moonlit Gate (月亮傳送門) archway for Warp Arrays
"""
import os
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

import os
OUT_DIR = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "station3d", "assets", "env"))
os.makedirs(OUT_DIR, exist_ok=True)
TILE = 3.6
HALF_T = TILE * 0.5  # 1.8m


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, base_color, roughness=0.82, metallic=0.14, emission=None, emission_strength=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None and emission_strength > 0.0:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def init_materials():
    return {
        "stone_dark": make_mat("StoneDark", (0.045, 0.055, 0.078), 0.88, 0.14),
        "stone_mid": make_mat("StoneMid", (0.085, 0.102, 0.135), 0.84, 0.12),
        "stone_light": make_mat("StoneLight", (0.145, 0.172, 0.220), 0.78, 0.14),
        "stone_cap": make_mat("StoneCap", (0.185, 0.215, 0.270), 0.68, 0.22),
        "roof_slate": make_mat("RoofSlate", (0.055, 0.068, 0.105), 0.76, 0.20),
        "iron_dark": make_mat("IronDark", (0.065, 0.075, 0.095), 0.42, 0.86),
        "gold_trim": make_mat("GoldTrim", (0.48, 0.35, 0.14), 0.36, 0.80),
        "wood_plank": make_mat("WoodPlank", (0.26, 0.15, 0.08), 0.84, 0.05),
        "wood_dark": make_mat("WoodDark", (0.15, 0.085, 0.045), 0.88, 0.05),
        "hay_gold": make_mat("HayGold", (0.52, 0.40, 0.16), 0.94, 0.02),
        "hay_dark": make_mat("HayDark", (0.34, 0.25, 0.10), 0.95, 0.02),
        "resin_bark": make_mat("ResinBark", (0.09, 0.075, 0.085), 0.88, 0.08),
        "resin_sap": make_mat("ResinSap", (0.88, 0.46, 0.08), 0.22, 0.15, (0.95, 0.52, 0.10), 2.2),
        "rune_cyan": make_mat("RuneCyan", (0.14, 0.62, 0.88), 0.28, 0.20, (0.18, 0.70, 0.98), 1.8),
        "ember_amber": make_mat("EmberAmber", (0.85, 0.38, 0.08), 0.30, 0.20, (0.95, 0.42, 0.10), 2.4),
        "crimson_iron": make_mat("CrimsonIron", (0.38, 0.06, 0.10), 0.42, 0.58, (0.78, 0.14, 0.22), 1.3),
    }


def add_box(bm, size, loc=(0, 0, 0), rot=(0, 0, 0), mat_idx=0, bevel=0.0):
    b_tmp = bmesh.new()
    bmesh.ops.create_cube(b_tmp, size=1.0)
    bmesh.ops.transform(b_tmp, matrix=Matrix.Diagonal((size[0], size[1], size[2], 1.0)), verts=b_tmp.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(b_tmp, geom=list(b_tmp.edges), offset=bevel, offset_type='OFFSET', segments=2, profile=0.5, affect='EDGES')
    bmesh.ops.transform(b_tmp, matrix=Matrix.Translation(loc) @ Euler(rot, 'XYZ').to_matrix().to_4x4(), verts=b_tmp.verts)
    for f in b_tmp.faces:
        f.material_index = mat_idx
    me_tmp = bpy.data.meshes.new("_tmp")
    b_tmp.to_mesh(me_tmp)
    b_tmp.free()
    bm.from_mesh(me_tmp)
    bpy.data.meshes.remove(me_tmp)


def add_cyl(bm, r_bot, r_top, height, segs=12, loc=(0, 0, 0), rot=(0, 0, 0), mat_idx=0):
    b_tmp = bmesh.new()
    bmesh.ops.create_cone(b_tmp, cap_ends=True, cap_tris=False, segments=segs, radius1=r_bot, radius2=r_top, depth=height)
    bmesh.ops.transform(b_tmp, matrix=Matrix.Translation(loc) @ Euler(rot, 'XYZ').to_matrix().to_4x4(), verts=b_tmp.verts)
    for f in b_tmp.faces:
        f.material_index = mat_idx
    me_tmp = bpy.data.meshes.new("_tmp")
    b_tmp.to_mesh(me_tmp)
    b_tmp.free()
    bm.from_mesh(me_tmp)
    bpy.data.meshes.remove(me_tmp)


def build_and_export(filename, mat_list, build_fn):
    clear_scene()
    mats = init_materials()
    bm = bmesh.new()
    build_fn(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(filename)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(filename, mesh)
    bpy.context.collection.objects.link(obj)
    for mkey in mat_list:
        obj.data.materials.append(mats[mkey])

    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    out_path = os.path.join(OUT_DIR, filename + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials='EXPORT',
    )
    print(f"Exported {out_path} ({len(mesh.polygons)} polys)")


# 1) High Gothic Wall Corner (thickened layered stone + wainscot + timber band, stays flush inside 0.62m!)
def build_wall_pillar_high(bm):
    add_box(bm, (0.62, 0.62, 0.62), (0, 0, 0.31), mat_idx=0, bevel=0.025)
    add_box(bm, (0.56, 0.56, 4.62), (0, 0, 2.92), mat_idx=1, bevel=0.02)
    add_box(bm, (0.64, 0.64, 0.16), (0, 0, 2.55), mat_idx=2, bevel=0.018)
    add_box(bm, (0.64, 0.64, 0.22), (0, 0, 5.32), mat_idx=2, bevel=0.022)
    add_cyl(bm, 0.11, 0.02, 0.52, 6, (0, 0, 5.68), mat_idx=3)


# 2) High Gothic Wall Half-Span (layered stone + base plinth + mid-course + timber rib, no paper-thin look!)
def build_wall_span_high(bm):
    L = HALF_T + 0.06
    add_box(bm, (L, 0.60, 0.58), (0, 0, 0.29), mat_idx=0, bevel=0.02)
    add_box(bm, (L, 0.52, 4.66), (0, 0, 2.90), mat_idx=1, bevel=0.018)
    add_box(bm, (L, 0.60, 0.15), (0, 0, 2.55), mat_idx=2, bevel=0.015)
    add_box(bm, (L, 0.62, 0.20), (0, 0, 5.32), mat_idx=2, bevel=0.02)
    # Recessed stone buttress rib at center of span for strong 3D depth
    add_box(bm, (0.24, 0.62, 4.70), (0, 0, 2.88), mat_idx=0, bevel=0.015)


# 3) Half-Wall Corner (solid 0.50m stone-timber pier, 1.92m height)
def build_wall_pillar_half(bm):
    add_box(bm, (0.52, 0.52, 0.36), (0, 0, 0.18), mat_idx=0, bevel=0.02)
    add_box(bm, (0.46, 0.46, 1.46), (0, 0, 1.09), mat_idx=1, bevel=0.018)
    add_box(bm, (0.52, 0.52, 0.14), (0, 0, 1.87), mat_idx=2, bevel=0.016)
    add_box(bm, (0.28, 0.28, 0.09), (0, 0, 1.96), mat_idx=3, bevel=0.01)


# 4) Half-Wall Span (solid 0.48m stone masonry + timber beam + iron strap, 1.92m height)
def build_wall_span_half(bm):
    L = HALF_T + 0.06
    add_box(bm, (L, 0.50, 0.34), (0, 0, 0.17), mat_idx=0, bevel=0.018)
    add_box(bm, (L, 0.44, 1.48), (0, 0, 1.08), mat_idx=1, bevel=0.016)
    add_box(bm, (L, 0.52, 0.14), (0, 0, 1.87), mat_idx=2, bevel=0.015)
    add_box(bm, (0.20, 0.52, 1.52), (0, 0, 1.08), mat_idx=3, bevel=0.012)


# 5) Bollard (kept as asset in case future maps use 'o')
def build_bollard_rune(bm):
    add_cyl(bm, 0.36, 0.32, 0.20, 8, (0, 0, 0.10), mat_idx=0)
    add_cyl(bm, 0.26, 0.24, 0.68, 8, (0, 0, 0.54), mat_idx=1)
    add_cyl(bm, 0.27, 0.27, 0.06, 8, (0, 0, 0.88), mat_idx=2)


# 6) Thick Architectural Stone-and-Timber Vault Window (scaled flush to TILE=3.6m!)
def build_window_arch(bm):
    add_box(bm, (3.58, 0.64, 0.28), (0, 0, 0.14), mat_idx=0, bevel=0.024)
    add_box(bm, (3.52, 0.56, 0.84), (0, 0, 0.68), mat_idx=1, bevel=0.022)
    add_box(bm, (2.98, 0.66, 0.14), (0, 0, 1.14), mat_idx=2, bevel=0.018)
    add_box(bm, (2.78, 0.58, 0.06), (0, 0, 1.22), mat_idx=3, bevel=0.012)
    for sx in (-1.56, 1.56):
        add_box(bm, (0.50, 0.64, 3.92), (sx, 0, 1.96), mat_idx=0, bevel=0.026)
        add_box(bm, (0.58, 0.70, 0.22), (sx, 0, 3.88), mat_idx=2, bevel=0.022)
        # Diagonal timber-iron knee braces under the arch
        add_box(bm, (0.14, 0.24, 0.78), (sx * 0.78, 0, 3.55), (0, sx * 0.45, 0), mat_idx=4, bevel=0.012)
    add_box(bm, (1.98, 0.64, 0.42), (-0.74, 0, 4.24), (0, -0.32, 0), mat_idx=0, bevel=0.026)
    add_box(bm, (1.98, 0.64, 0.42), (0.74, 0, 4.24), (0, 0.32, 0), mat_idx=0, bevel=0.026)
    add_box(bm, (0.54, 0.70, 0.54), (0, 0, 4.52), mat_idx=2, bevel=0.028)
    for sx in (-1.56, 1.56):
        add_cyl(bm, 0.07, 0.02, 0.44, 6, (sx, 0, 4.22), mat_idx=4)


# 7) Iron-Bound Timber Pallet Barricade (3.24m tall to cleanly seal TILE=3.6m gap when dropped!)
def build_pallet_barricade(bm):
    for py in (-0.62, -0.21, 0.21, 0.62):
        add_box(bm, (0.18, 0.32, 3.24), (0, py, 1.64), mat_idx=0, bevel=0.02)
    add_box(bm, (0.24, 1.70, 0.24), (0, 0, 0.62), mat_idx=1, bevel=0.02)
    add_box(bm, (0.24, 1.70, 0.24), (0, 0, 2.64), mat_idx=1, bevel=0.02)
    add_box(bm, (0.22, 1.66, 0.18), (0, 0, 1.64), (0.94, 0, 0), mat_idx=1, bevel=0.016)
    for pz in (0.62, 2.64):
        add_box(bm, (0.28, 1.74, 0.11), (0, 0, pz), mat_idx=2, bevel=0.01)
        for py in (-0.64, -0.21, 0.21, 0.64):
            add_box(bm, (0.31, 0.08, 0.08), (0, py, pz), mat_idx=3, bevel=0.008)
    add_box(bm, (0.26, 1.72, 0.10), (0, 0, 0.05), mat_idx=2, bevel=0.01)
    add_box(bm, (0.26, 1.72, 0.10), (0, 0, 3.26), mat_idx=2, bevel=0.01)


# 8) Seal Stone Pedestal & Iron Cage
def build_seal_stone(bm):
    add_cyl(bm, 0.88, 0.78, 0.24, 8, (0, 0, 0.12), mat_idx=0)
    add_cyl(bm, 0.70, 0.60, 0.28, 8, (0, 0, 0.38), mat_idx=1)
    add_cyl(bm, 0.52, 0.48, 0.66, 8, (0, 0, 0.85), mat_idx=0)
    add_cyl(bm, 0.58, 0.54, 0.12, 8, (0, 0, 1.22), mat_idx=3)
    for k in range(4):
        ang = k * (math.pi * 0.5) + math.pi * 0.25
        cx = math.cos(ang) * 0.52
        cy = math.sin(ang) * 0.52
        add_box(bm, (0.12, 0.12, 1.40), (cx, cy, 1.52), (0, 0, ang), mat_idx=2, bevel=0.015)
        tx = math.cos(ang) * 0.38
        ty = math.sin(ang) * 0.38
        add_box(bm, (0.36, 0.10, 0.12), (tx, ty, 2.24), (0, 0.45, ang), mat_idx=2, bevel=0.012)
    add_cyl(bm, 0.56, 0.56, 0.09, 12, (0, 0, 0.54), mat_idx=3)


# 9) Seal Spike Containment Cage
def build_seal_spike(bm):
    add_cyl(bm, 0.76, 0.66, 0.22, 6, (0, 0, 0.11), mat_idx=0)
    add_cyl(bm, 0.56, 0.48, 0.18, 6, (0, 0, 0.31), mat_idx=1)
    for k in range(3):
        ang = k * (2.0 * math.pi / 3.0) + math.pi * 0.5
        bx = math.cos(ang) * 0.46
        by = math.sin(ang) * 0.46
        tilt_x = math.sin(ang) * 0.18
        tilt_y = -math.cos(ang) * 0.18
        add_cyl(bm, 0.14, 0.02, 2.25, 6, (bx, by, 1.32), (tilt_x, tilt_y, 0), mat_idx=2 if k == 0 else 1)
        sx = math.cos(ang) * 0.36
        sy = math.sin(ang) * 0.36
        add_box(bm, (0.28, 0.08, 0.10), (sx, sy, 1.90), (0, -0.5, ang), mat_idx=2, bevel=0.01)


# 10) Grand Moonlit Warp Array Gate (月亮傳送門 — monumental 3.8m wide x 6.9m tall!)
def build_warp_array(bm):
    add_cyl(bm, 1.85, 1.70, 0.16, 16, (0, 0, 0.08), mat_idx=0)
    for sx in (-1.62, 1.62):
        add_box(bm, (0.82, 0.90, 0.48), (sx, 0, 0.32), mat_idx=0, bevel=0.03)
        add_box(bm, (0.66, 0.76, 5.25), (sx, 0, 3.16), mat_idx=1, bevel=0.03)
        add_box(bm, (0.80, 0.88, 0.26), (sx, 0, 5.84), mat_idx=2, bevel=0.025)
        add_cyl(bm, 0.30, 0.03, 1.05, 4, (sx, 0, 6.48), (0, 0, math.pi * 0.25), mat_idx=3)
    add_box(bm, (2.02, 0.80, 0.52), (-0.80, 0, 6.14), (0, -0.26, 0), mat_idx=0, bevel=0.03)
    add_box(bm, (2.02, 0.80, 0.52), (0.80, 0, 6.14), (0, 0.26, 0), mat_idx=0, bevel=0.03)
    add_box(bm, (0.60, 0.92, 0.78), (0, 0, 6.54), mat_idx=2, bevel=0.03)
    add_box(bm, (0.26, 0.98, 0.98), (0, 0, 6.72), mat_idx=3, bevel=0.02)


# 11) Strong Room NW Landmark: Evernight Stable (永夜馬廄 — 8.2m high timber gable roof + cupola + hay loft!)
def build_landmark_nw_belfry(bm):
    W_X = 9.0 * TILE   # 27.0m
    W_Y = 7.0 * TILE   # 21.0m
    Z_WALL = 5.40
    Z0 = 8.20          # 8.2m timber eaves — ZERO camera clipping!
    for px in (-W_X * 0.5, 0.0, W_X * 0.5):
        for py in (-W_Y * 0.5, W_Y * 0.5):
            add_box(bm, (0.82, 0.82, Z0 - Z_WALL + 0.4), (px, py, Z_WALL + (Z0 - Z_WALL) * 0.5), mat_idx=1, bevel=0.03)
    # Heavy perimeter timber beams
    add_box(bm, (W_X + 1.2, 0.72, 0.56), (0, W_Y * 0.5, Z0 + 0.28), mat_idx=1, bevel=0.025)
    add_box(bm, (W_X + 1.2, 0.72, 0.56), (0, -W_Y * 0.5, Z0 + 0.28), mat_idx=1, bevel=0.025)
    add_box(bm, (0.72, W_Y + 1.2, 0.56), (W_X * 0.5, 0, Z0 + 0.28), mat_idx=1, bevel=0.025)
    add_box(bm, (0.72, W_Y + 1.2, 0.56), (-W_X * 0.5, 0, Z0 + 0.28), mat_idx=1, bevel=0.025)
    # Exposed barn wooden rafters & ridge beam
    for rx in (-10.0, -5.0, 0.0, 5.0, 10.0):
        add_box(bm, (0.42, W_Y * 0.56, 0.36), (rx, -W_Y * 0.25, Z0 + 2.45), (0.38, 0, 0), mat_idx=0, bevel=0.02)
        add_box(bm, (0.42, W_Y * 0.56, 0.36), (rx, W_Y * 0.25, Z0 + 2.45), (-0.38, 0, 0), mat_idx=0, bevel=0.02)
    add_box(bm, (W_X + 1.6, 0.45, 0.55), (0, 0, Z0 + 4.55), mat_idx=1, bevel=0.02)
    # Sloped weathered barn roof eaves (open center rafters for airy OB view!)
    add_box(bm, (W_X + 1.6, 5.2, 0.32), (0, -W_Y * 0.40, Z0 + 1.35), (0.38, 0, 0), mat_idx=2, bevel=0.02)
    add_box(bm, (W_X + 1.6, 5.2, 0.32), (0, W_Y * 0.40, Z0 + 1.35), (-0.38, 0, 0), mat_idx=2, bevel=0.02)
    # Stable Ventilator Cupola + Warm Amber Barn Lantern
    add_box(bm, (3.4, 3.4, 2.8), (0, 0, Z0 + 5.8), mat_idx=0, bevel=0.03)
    add_cyl(bm, 2.5, 0.18, 2.8, 4, (0, 0, Z0 + 8.5), (0, 0, math.pi * 0.25), mat_idx=2)
    add_box(bm, (1.4, 1.4, 1.6), (0, 0, Z0 + 5.8), mat_idx=4, bevel=0.02)
    # Iron hanging lantern inside stable rafters
    add_cyl(bm, 0.08, 0.08, 2.2, 6, (0, 0, Z0 + 2.6), mat_idx=3)
    add_box(bm, (0.72, 0.72, 0.95), (0, 0, Z0 + 1.3), mat_idx=4, bevel=0.02)


# 12) Strong Room SE Landmark: Evernight Guild Office (永夜事務所 — 8.2m slate mansard roof + clock gable!)
def build_landmark_se_foundry(bm):
    W_X = 9.0 * TILE
    W_Y = 7.0 * TILE
    Z_WALL = 5.40
    Z0 = 8.20
    for px in (-W_X * 0.5, 0.0, W_X * 0.5):
        for py in (-W_Y * 0.5, W_Y * 0.5):
            add_box(bm, (0.86, 0.86, Z0 - Z_WALL + 0.4), (px, py, Z_WALL + (Z0 - Z_WALL) * 0.5), mat_idx=0, bevel=0.03)
    add_box(bm, (W_X + 1.0, 0.84, 0.62), (0, W_Y * 0.5, Z0 + 0.31), mat_idx=0, bevel=0.03)
    add_box(bm, (W_X + 1.0, 0.84, 0.62), (0, -W_Y * 0.5, Z0 + 0.31), mat_idx=0, bevel=0.03)
    add_box(bm, (0.84, W_Y + 1.0, 0.62), (W_X * 0.5, 0, Z0 + 0.31), mat_idx=0, bevel=0.03)
    add_box(bm, (0.84, W_Y + 1.0, 0.62), (-W_X * 0.5, 0, Z0 + 0.31), mat_idx=0, bevel=0.03)
    for rx in (-9.6, -3.2, 3.2, 9.6):
        add_box(bm, (0.44, W_Y * 0.96, 0.38), (rx, 0, Z0 + 1.65), mat_idx=3, bevel=0.02)
    add_box(bm, (5.0, W_Y + 1.2, 0.34), (-W_X * 0.40, 0, Z0 + 1.24), (0, -0.34, 0), mat_idx=2, bevel=0.02)
    add_box(bm, (5.0, W_Y + 1.2, 0.34), (W_X * 0.40, 0, Z0 + 1.24), (0, 0.34, 0), mat_idx=2, bevel=0.02)
    # Guild Office Stepped Gable + Glowing Amber Office Clock / Crest
    tx, ty = W_X * 0.32, 0.0
    add_box(bm, (4.8, 6.2, 5.4), (tx, ty, Z0 + 2.7), mat_idx=1, bevel=0.04)
    add_cyl(bm, 3.8, 0.25, 4.6, 4, (tx, ty, Z0 + 7.6), (0, 0, math.pi * 0.25), mat_idx=2)
    add_cyl(bm, 1.15, 1.15, 5.1, 16, (tx, ty, Z0 + 3.2), (0, math.pi * 0.5, 0), mat_idx=4)
    add_cyl(bm, 0.14, 0.02, 2.2, 6, (tx, ty, Z0 + 10.9), mat_idx=3)


# 14) Hay Bale Cluster (馬廄乾草堆障礙物)
def build_hay_bale(bm):
    add_box(bm, (1.55, 0.95, 0.85), (0.0, 0.0, 0.42), (0, 0, 0.06), mat_idx=0, bevel=0.08)
    add_box(bm, (1.42, 0.88, 0.78), (0.12, 0.05, 1.20), (0, 0, -0.22), mat_idx=1, bevel=0.08)
    # Twine rope straps
    for sx in (-0.42, 0.42):
        add_box(bm, (0.06, 0.99, 0.88), (sx, 0.0, 0.42), (0, 0, 0.06), mat_idx=2)
    add_cyl(bm, 0.52, 0.52, 1.15, 12, (-0.95, 0.45, 0.52), (0, math.pi * 0.5, 0.35), mat_idx=0)


# 15) Guild Office Desk & Table (事務所木桌＋銅燈＋卷宗)
def build_office_table(bm):
    add_box(bm, (2.30, 1.15, 0.12), (0, 0, 0.92), mat_idx=0, bevel=0.02)
    for sx in (-0.98, 0.98):
        for sy in (-0.44, 0.44):
            add_box(bm, (0.12, 0.12, 0.90), (sx, sy, 0.45), mat_idx=1, bevel=0.015)
    add_box(bm, (2.05, 0.10, 0.10), (0, 0, 0.28), mat_idx=1, bevel=0.01)
    # Ledger stacks + glowing brass desk lamp
    add_box(bm, (0.44, 0.34, 0.16), (-0.52, 0.10, 1.06), (0, 0, 0.18), mat_idx=2, bevel=0.01)
    add_box(bm, (0.36, 0.28, 0.12), (-0.46, 0.08, 1.20), (0, 0, -0.14), mat_idx=2, bevel=0.01)
    add_cyl(bm, 0.14, 0.10, 0.08, 10, (0.68, -0.15, 1.02), mat_idx=2)
    add_cyl(bm, 0.03, 0.03, 0.36, 8, (0.68, -0.15, 1.22), mat_idx=2)
    add_cyl(bm, 0.18, 0.12, 0.22, 10, (0.68, -0.15, 1.44), mat_idx=3)


# 16) Sculpted Dark Resin Tree (暗黑樹脂枯樹：扭曲主幹＋琥珀樹脂光脈，少量點綴)
def build_resin_tree(bm):
    add_cyl(bm, 0.56, 0.38, 1.6, 8, (0, 0, 0.8), (0.06, -0.04, 0), mat_idx=0)
    add_cyl(bm, 0.38, 0.22, 2.8, 8, (0.12, -0.08, 2.8), (-0.12, 0.08, 0.2), mat_idx=0)
    # Glowing amber resin sap veins along trunk
    add_box(bm, (0.14, 0.14, 1.85), (0.28, -0.18, 1.45), (0.12, 0.18, 0.35), mat_idx=1, bevel=0.02)
    add_box(bm, (0.12, 0.12, 1.35), (-0.24, 0.20, 2.15), (-0.15, -0.12, -0.4), mat_idx=1, bevel=0.02)
    # Twisted spreading branches
    for bx, by, bz, rx, ry, rz, ln in [
        (0.75, 0.25, 4.3, 0.35, -0.68, 0.2, 2.6),
        (-0.82, -0.35, 3.9, -0.40, 0.72, -0.3, 2.4),
        (0.15, 0.78, 4.6, 0.65, 0.15, 0.4, 2.2),
        (-0.25, -0.75, 4.4, -0.62, -0.22, -0.2, 2.1),
    ]:
        add_cyl(bm, 0.14, 0.03, ln, 6, (bx, by, bz), (rx, ry, rz), mat_idx=0)
    # Root buttresses
    for k in range(4):
        ang = k * (math.pi * 0.5) + 0.4
        add_cyl(bm, 0.22, 0.08, 1.15, 6, (math.cos(ang) * 0.52, math.sin(ang) * 0.52, 0.32), (math.sin(ang) * 0.85, -math.cos(ang) * 0.85, 0), mat_idx=0)


# 17) Low Broken Stone Ruin Wall Accent (低矮石砌殘垣：純石塊無突出木撐，100% 貼合 OBB 碰撞箱、絕不像棺材也不卡人！)
def build_angled_ruin_wall(bm):
    add_box(bm, (2.40, 0.54, 0.32), (0, 0, 0.16), mat_idx=0, bevel=0.025)
    add_box(bm, (2.26, 0.46, 0.82), (0, 0, 0.72), mat_idx=1, bevel=0.025)
    add_box(bm, (1.15, 0.46, 0.38), (-0.48, 0, 1.28), (0, -0.14, 0), mat_idx=1, bevel=0.025)
    add_box(bm, (0.68, 0.44, 0.24), (0.58, 0, 1.20), (0, 0.16, 0), mat_idx=2, bevel=0.02)


# 18) Sight-Blocking Dark Basalt Boulder Cluster (天然巨石障蔽：遮擋遠距視野＋強化荒野層次)
def build_boulder_rock(bm):
    add_cyl(bm, 1.55, 0.95, 2.55, 7, (0.0, 0.0, 1.20), (0.08, -0.10, 0.4), mat_idx=0)
    add_cyl(bm, 1.12, 0.58, 1.85, 6, (1.05, 0.42, 0.88), (-0.14, 0.18, 1.1), mat_idx=1)
    add_cyl(bm, 0.88, 0.42, 1.40, 6, (-0.98, -0.35, 0.65), (0.16, -0.12, -0.6), mat_idx=1)
    add_box(bm, (1.10, 0.90, 0.65), (0.12, -0.10, 2.42), (0.18, -0.22, 0.5), mat_idx=2, bevel=0.14)


# 13) 3rd Iconic Landmark: SW Ruined Killer Shack (西南小木屋 — 屋簷支柱一律自 Z_WALL=5.2m 起升，徹底消除地面無碰撞箱幽靈柱！)
def build_landmark_sw_shack(bm):
    W_X = 7.5 * TILE
    W_Y = 5.5 * TILE
    Z_WALL = 5.20
    Z0 = 6.80
    for px in (-W_X * 0.5, W_X * 0.5):
        for py in (-W_Y * 0.5, W_Y * 0.5):
            add_box(bm, (0.58, 0.58, Z0 - Z_WALL + 0.35), (px, py, Z_WALL + (Z0 - Z_WALL) * 0.5), mat_idx=1, bevel=0.02)
    add_box(bm, (W_X + 0.8, 0.50, 0.44), (0, W_Y * 0.5, Z0), mat_idx=0, bevel=0.02)
    add_box(bm, (W_X + 0.8, 0.50, 0.44), (0, -W_Y * 0.5, Z0), mat_idx=0, bevel=0.02)
    for rx in (-7.5, -2.5, 2.5, 7.5):
        add_box(bm, (0.34, W_Y * 0.54, 0.30), (rx, -W_Y * 0.25, Z0 + 1.85), (0.38, 0, 0), mat_idx=0, bevel=0.018)
        add_box(bm, (0.34, W_Y * 0.54, 0.30), (rx, W_Y * 0.25, Z0 + 1.85), (-0.38, 0, 0), mat_idx=0, bevel=0.018)
    add_box(bm, (W_X + 1.0, 3.8, 0.24), (0, -W_Y * 0.39, Z0 + 1.05), (0.38, 0, 0), mat_idx=1, bevel=0.018)
    add_box(bm, (W_X + 1.0, 3.8, 0.24), (0, W_Y * 0.39, Z0 + 1.05), (-0.38, 0, 0), mat_idx=1, bevel=0.018)
    add_cyl(bm, 0.10, 0.10, 1.3, 6, (0, 0, Z0 + 2.9), mat_idx=2)
    add_box(bm, (0.64, 0.64, 0.82), (0, 0, Z0 + 2.1), mat_idx=3, bevel=0.02)


if __name__ == "__main__":
    build_and_export("wall_pillar_high", ["stone_dark", "stone_mid", "stone_cap", "iron_dark"], build_wall_pillar_high)
    build_and_export("wall_span_high", ["stone_dark", "stone_mid", "stone_cap"], build_wall_span_high)
    build_and_export("wall_pillar_half", ["stone_dark", "stone_light", "stone_cap", "iron_dark"], build_wall_pillar_half)
    build_and_export("wall_span_half", ["stone_dark", "stone_light", "stone_cap", "iron_dark"], build_wall_span_half)
    build_and_export("bollard_rune", ["stone_dark", "stone_light", "rune_cyan"], build_bollard_rune)
    build_and_export("window_arch", ["stone_dark", "stone_light", "stone_cap", "rune_cyan", "iron_dark"], build_window_arch)
    build_and_export("pallet_barricade", ["wood_plank", "wood_dark", "iron_dark", "gold_trim"], build_pallet_barricade)
    build_and_export("seal_stone", ["stone_dark", "stone_light", "iron_dark", "gold_trim"], build_seal_stone)
    build_and_export("seal_spike", ["stone_dark", "iron_dark", "crimson_iron"], build_seal_spike)
    build_and_export("warp_array", ["stone_dark", "stone_mid", "stone_cap", "gold_trim"], build_warp_array)
    build_and_export("landmark_nw_belfry", ["wood_plank", "wood_dark", "roof_slate", "iron_dark", "ember_amber"], build_landmark_nw_belfry)
    build_and_export("landmark_se_foundry", ["stone_dark", "stone_mid", "roof_slate", "iron_dark", "ember_amber"], build_landmark_se_foundry)
    build_and_export("landmark_sw_shack", ["wood_plank", "wood_dark", "iron_dark", "ember_amber"], build_landmark_sw_shack)
    build_and_export("hay_bale", ["hay_gold", "hay_dark", "wood_dark"], build_hay_bale)
    build_and_export("office_table", ["wood_plank", "wood_dark", "gold_trim", "ember_amber"], build_office_table)
    build_and_export("resin_tree", ["resin_bark", "resin_sap"], build_resin_tree)
    build_and_export("angled_ruin_wall", ["stone_dark", "stone_mid", "stone_cap", "wood_dark"], build_angled_ruin_wall)
    build_and_export("boulder_rock", ["stone_dark", "stone_mid", "stone_cap"], build_boulder_rock)
    print("ALL 18 EVERNIGHT TOWN (TILE=3.6m) GLB ASSETS EXPORTED SUCCESSFULLY!")
