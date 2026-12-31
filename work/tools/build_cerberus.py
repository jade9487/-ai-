"""
Blender 5.3 headless generator for Cerberus (三頭犬) character model.
Exports 4 SEPARATE named child objects under one scene so Godot ActorView can independently animate:
- Body: Powerful obsidian-armored beast torso, clawed limbs, spiked back ridge & sweeping tail
- Head_Center: Central alpha hound head (lunges far forward on T0/T2 0.5-damage sliding lunge!)
- Head_Left: Left flanking hound head (lunges together with Center + Right on 1.5 basic triple-bite!)
- Head_Right: Right flanking hound head (lunges together with Center + Left on 1.5 basic triple-bite!)
Exports to work/station3d/assets/characters/cerberus.glb (Godot Y-up, facing +Z via Blender -Y).
"""
import os
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

import os
OUT_PATH = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "station3d", "assets", "characters", "cerberus.glb"))
os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, base_color, roughness=0.65, metallic=0.22, emission=None, emission_strength=0.0):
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


def add_box(bm, size, loc=(0, 0, 0), rot=(0, 0, 0), mat_idx=0, bevel=0.0):
    b_tmp = bmesh.new()
    bmesh.ops.create_cube(b_tmp, size=1.0)
    bmesh.ops.transform(b_tmp, matrix=Matrix.Diagonal((size[0], size[1], size[2], 1.0)), verts=b_tmp.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(b_tmp, geom=list(b_tmp.edges), offset=bevel, offset_type='OFFSET', segments=2, profile=0.5, affect='EDGES')
    bmesh.ops.transform(b_tmp, matrix=Matrix.Translation(loc) @ Euler(rot, 'XYZ').to_matrix().to_4x4(), verts=b_tmp.verts)
    for f in b_tmp.faces:
        f.material_index = mat_idx
    me = bpy.data.meshes.new("_t")
    b_tmp.to_mesh(me)
    b_tmp.free()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)


def add_cyl(bm, r_bot, r_top, height, segs=10, loc=(0, 0, 0), rot=(0, 0, 0), mat_idx=0):
    b_tmp = bmesh.new()
    bmesh.ops.create_cone(b_tmp, cap_ends=True, cap_tris=False, segments=segs, radius1=r_bot, radius2=r_top, depth=height)
    bmesh.ops.transform(b_tmp, matrix=Matrix.Translation(loc) @ Euler(rot, 'XYZ').to_matrix().to_4x4(), verts=b_tmp.verts)
    for f in b_tmp.faces:
        f.material_index = mat_idx
    me = bpy.data.meshes.new("_t")
    b_tmp.to_mesh(me)
    b_tmp.free()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)


def make_obj(name, bm, mats, loc=(0, 0, 0)):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = loc
    bpy.context.collection.objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)
    return obj


def build_hound_head_bm(scale=1.0, yaw=0.0):
    """Build a fierce gothic hellhound head in local space, facing -Y (Godot +Z)."""
    bm = bmesh.new()
    s = scale
    # Muscular neck + iron collar
    add_cyl(bm, 0.16 * s, 0.14 * s, 0.36 * s, 8, (0, 0.12 * s, -0.06 * s), (-0.55, 0, 0), mat_idx=0)
    add_cyl(bm, 0.19 * s, 0.19 * s, 0.08 * s, 10, (0, 0.14 * s, -0.08 * s), (-0.55, 0, 0), mat_idx=1)
    # Cranium / skull
    add_box(bm, (0.30 * s, 0.36 * s, 0.28 * s), (0, -0.06 * s, 0.10 * s), mat_idx=0, bevel=0.03 * s)
    # Armored brow crest
    add_box(bm, (0.32 * s, 0.24 * s, 0.10 * s), (0, -0.08 * s, 0.23 * s), (0.12, 0, 0), mat_idx=1, bevel=0.02 * s)
    # Snout / upper jaw
    add_box(bm, (0.20 * s, 0.32 * s, 0.14 * s), (0, -0.34 * s, 0.08 * s), mat_idx=0, bevel=0.02 * s)
    # Lower jaw (slightly open menacingly)
    add_box(bm, (0.17 * s, 0.28 * s, 0.09 * s), (0, -0.31 * s, -0.04 * s), (-0.20, 0, 0), mat_idx=0, bevel=0.015 * s)
    # Glowing crimson fangs
    for fx in (-0.065 * s, 0.065 * s):
        add_cyl(bm, 0.022 * s, 0.005 * s, 0.09 * s, 6, (fx, -0.44 * s, 0.01 * s), (math.pi, 0, 0), mat_idx=3)
    # Swept-back devilish ears / horns
    for sx in (-1.0, 1.0):
        add_cyl(bm, 0.055 * s, 0.012 * s, 0.26 * s, 6, (sx * 0.13 * s, 0.06 * s, 0.29 * s), (0.55, sx * 0.30, 0), mat_idx=1)
        # Glowing crimson eyes
        add_box(bm, (0.06 * s, 0.04 * s, 0.035 * s), (sx * 0.11 * s, -0.23 * s, 0.16 * s), (0, 0, sx * 0.25), mat_idx=2)
    if abs(yaw) > 1e-4:
        bmesh.ops.transform(bm, matrix=Euler((0, 0, yaw), 'XYZ').to_matrix().to_4x4(), verts=bm.verts)
    return bm


def build():
    clear_scene()
    mats = [
        make_mat("BeastFur", (0.065, 0.032, 0.042), 0.82, 0.12),       # 0: Dark obsidian-crimson beast hide
        make_mat("ArmorIron", (0.09, 0.085, 0.10), 0.38, 0.84),        # 1: Forged black iron armor & horns
        make_mat("CrimsonEye", (0.98, 0.12, 0.18), 0.18, 0.20, (1.0, 0.14, 0.20), 3.6),  # 2: Burning red eyes
        make_mat("BoneFang", (0.76, 0.72, 0.66), 0.45, 0.10),          # 3: Ivory fangs/claws
        make_mat("EmberMantle", (0.45, 0.07, 0.10), 0.65, 0.25, (0.65, 0.10, 0.14), 0.8), # 4: Crimson mane/accents
    ]

    # 1) Body (powerful hunched dark-fantasy armored beast-arbiter, ~1.95m shoulder height)
    bm_body = bmesh.new()
    # Heavy legs & clawed greaves
    for sx in (-0.28, 0.28):
        add_cyl(bm_body, 0.15, 0.12, 0.72, 8, (sx, 0.04, 0.36), mat_idx=0)
        add_box(bm_body, (0.20, 0.26, 0.14), (sx, -0.06, 0.07), mat_idx=1, bevel=0.02)
        add_box(bm_body, (0.22, 0.22, 0.34), (sx, 0.02, 0.46), mat_idx=1, bevel=0.02)
    # Massive hunched armored chest & crimson furred shoulders
    add_box(bm_body, (0.78, 0.56, 0.68), (0, 0.02, 1.06), (0.12, 0, 0), mat_idx=0, bevel=0.05)
    add_box(bm_body, (0.86, 0.46, 0.42), (0, -0.04, 1.24), (0.15, 0, 0), mat_idx=1, bevel=0.04)
    # Crimson spiked mane mantle around the 3 necks
    add_box(bm_body, (0.98, 0.48, 0.24), (0, 0.06, 1.46), mat_idx=4, bevel=0.03)
    # Muscular arms + wicked clawed gauntlets
    for sx in (-1.0, 1.0):
        add_box(bm_body, (0.28, 0.32, 0.26), (sx * 0.52, -0.04, 1.38), (0, sx * 0.25, 0), mat_idx=1, bevel=0.03)
        add_cyl(bm_body, 0.13, 0.10, 0.66, 8, (sx * 0.54, -0.16, 0.96), (0.35, sx * 0.12, 0), mat_idx=0)
        # 3 long ivory-iron claws per hand
        for ci in (-0.06, 0.0, 0.06):
            add_cyl(bm_body, 0.02, 0.004, 0.22, 5, (sx * 0.54 + ci, -0.34, 0.64), (1.15, 0, 0), mat_idx=3)
    # Spiked beast ridge down the back + tail
    for bi in range(4):
        add_cyl(bm_body, 0.06, 0.01, 0.24, 6, (0, 0.30 + bi * 0.04, 1.48 - bi * 0.22), (0.85, 0, 0), mat_idx=1)
    add_cyl(bm_body, 0.09, 0.025, 0.72, 8, (0, 0.52, 0.58), (1.10, 0, 0), mat_idx=0)

    objs = [
        make_obj("Body", bm_body, mats, (0, 0, 0)),
        # 3 SEPARATE animated hound heads mounted at the top of the shoulders!
        make_obj("Head_Center", build_hound_head_bm(1.12, 0.0), mats, (0.0, -0.12, 1.68)),
        make_obj("Head_Left", build_hound_head_bm(0.96, -0.26), mats, (-0.42, -0.04, 1.56)),
        make_obj("Head_Right", build_hound_head_bm(0.96, 0.26), mats, (0.42, -0.04, 1.56)),
    ]

    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    bpy.ops.export_scene.gltf(
        filepath=OUT_PATH,
        export_format='GLB',
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_materials='EXPORT',
    )
    total_polys = sum(len(o.data.polygons) for o in objs)
    print(f"Exported {OUT_PATH} ({len(objs)} parts, {total_polys} polys)")


if __name__ == "__main__":
    build()
