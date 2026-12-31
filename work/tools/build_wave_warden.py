"""
Blender 5.3 headless generator for Wave Warden (波紋司) character model.
Nightreign-inspired dark-fantasy mystic arbiter:
- Tall, sleek layered midnight-indigo hooded robe & flowing cape (no chibi skeleton!)
- Shadowed obsidian visor mask with twin glowing cyan arcane eye slits
- Gold-trimmed armored mystic pauldrons & ceremonial chest stole
- Floating carved Qi Halo Ring + 3 orbiting glowing cyan rune crystals behind the back
- Tall arcane Qi channeling staff with glowing diamond crystal in right hand
Exports to work/station3d/assets/characters/wave_warden.glb (Godot Y-up, facing +Z).
"""
import os
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

import os
OUT_PATH = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "station3d", "assets", "characters", "wave_warden.glb"))
os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, base_color, roughness=0.72, metallic=0.15, emission=None, emission_strength=0.0):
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


def add_cyl(bm, r_bot, r_top, height, segs=14, loc=(0, 0, 0), rot=(0, 0, 0), mat_idx=0):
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


def add_torus_ring(bm, major_r, minor_r, segs=24, loc=(0, 0, 0), rot=(0, 0, 0), mat_idx=0):
    # Approximate clean hexagonal-section ring via segments
    for i in range(segs):
        a0 = (i / segs) * math.tau
        a1 = ((i + 1) / segs) * math.tau
        am = 0.5 * (a0 + a1)
        seg_len = 2.0 * major_r * math.sin(math.pi / segs) * 1.08
        px = math.cos(am) * major_r
        py = math.sin(am) * major_r
        b_tmp = bmesh.new()
        bmesh.ops.create_cube(b_tmp, size=1.0)
        bmesh.ops.transform(b_tmp, matrix=Matrix.Diagonal((minor_r * 2.0, seg_len, minor_r * 2.0, 1.0)), verts=b_tmp.verts)
        m_local = Matrix.Translation((px, py, 0)) @ Euler((0, 0, am), 'XYZ').to_matrix().to_4x4()
        m_world = Matrix.Translation(loc) @ Euler(rot, 'XYZ').to_matrix().to_4x4()
        bmesh.ops.transform(b_tmp, matrix=m_world @ m_local, verts=b_tmp.verts)
        for f in b_tmp.faces:
            f.material_index = mat_idx
        me = bpy.data.meshes.new("_t")
        b_tmp.to_mesh(me)
        b_tmp.free()
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)


def build():
    clear_scene()
    # Blender -Y faces Godot +Z (forward)!
    # 東方玄俠／氣宗裁決者（《黑夜君臨》冷月暗黑古風武俠）：玄青交領寬袍＋斗笠＋赤金玉帶＋太極氣環＋青鋒長劍！
    mats = [
        make_mat("WuxiaRobe", (0.042, 0.072, 0.115), 0.78, 0.10),        # 0: 玄青深藍俠袍
        make_mat("ObsidianSilk", (0.032, 0.036, 0.052), 0.58, 0.32),     # 1: 墨黑裡衣／斗笠竹骨
        make_mat("GoldJade", (0.72, 0.54, 0.20), 0.28, 0.84),            # 2: 古金鑲邊／劍格／玉帶扣
        make_mat("QiCyan", (0.14, 0.85, 0.96), 0.16, 0.20, (0.20, 0.90, 1.0), 3.2), # 3: 靈氣青光
        make_mat("CrimsonSash", (0.48, 0.08, 0.12), 0.72, 0.08),         # 4: 暗緋紅俠客腰帶／劍穗
    ]
    bm = bmesh.new()

    # 1) 開衩飄逸俠客長袍下擺（四片獨立垂擺，走動更有東方長衫輪廓）
    add_cyl(bm, 0.34, 0.22, 0.96, 10, (0, 0, 0.52), mat_idx=1) # 墨黑內襯
    add_box(bm, (0.34, 0.06, 0.96), (0, -0.26, 0.54), (-0.16, 0, 0), mat_idx=0, bevel=0.015) # 前擺
    add_box(bm, (0.44, 0.07, 1.02), (0, 0.25, 0.54), (0.18, 0, 0), mat_idx=0, bevel=0.015)   # 後擺
    add_box(bm, (0.07, 0.34, 0.92), (-0.28, 0.02, 0.54), (0, 0.16, 0), mat_idx=0, bevel=0.015) # 左擺
    add_box(bm, (0.07, 0.34, 0.92), (0.28, 0.02, 0.54), (0, -0.16, 0), mat_idx=0, bevel=0.015) # 右擺
    # 暗緋紅俠客腰帶＋垂墜玉佩
    add_cyl(bm, 0.26, 0.26, 0.12, 12, (0, 0, 1.04), mat_idx=4)
    add_box(bm, (0.11, 0.05, 0.14), (0, -0.27, 1.04), mat_idx=2, bevel=0.012) # 金玉帶扣
    add_box(bm, (0.08, 0.04, 0.42), (0.16, -0.24, 0.78), (-0.12, -0.08, 0), mat_idx=4, bevel=0.008) # 腰帶飄帶
    add_box(bm, (0.09, 0.04, 0.12), (-0.18, -0.24, 0.88), mat_idx=3, bevel=0.01) # 靈玉佩

    # 2) 交領右衽玄青上衫＋金線斜襟
    add_cyl(bm, 0.23, 0.31, 0.58, 10, (0, 0, 1.35), mat_idx=0)
    add_box(bm, (0.07, 0.06, 0.52), (-0.06, -0.21, 1.38), (0, 0.42, 0), mat_idx=2, bevel=0.008) # 交領金邊
    add_box(bm, (0.07, 0.06, 0.44), (0.06, -0.20, 1.40), (0, -0.42, 0), mat_idx=2, bevel=0.008)

    # 3) 寬大俠客長袖＋暗鐵護腕（右袖持劍、左袖掐訣行氣）
    for sx in (-1.0, 1.0):
        add_box(bm, (0.24, 0.28, 0.12), (sx * 0.34, 0, 1.60), (0, sx * 0.22, 0), mat_idx=0, bevel=0.02)
        add_cyl(bm, 0.19, 0.09, 0.58, 8, (sx * 0.38, -0.10, 1.28), (0.32, sx * 0.18, 0), mat_idx=0)
        add_cyl(bm, 0.07, 0.06, 0.16, 8, (sx * 0.42, -0.24, 1.06), (0.45, 0, 0), mat_idx=1)

    # 4) 俠客半披飄帶長氅（向後揚起）
    add_box(bm, (0.58, 0.06, 1.34), (0, 0.26, 0.98), (0.20, 0, 0), mat_idx=1, bevel=0.015)
    add_box(bm, (0.42, 0.05, 1.18), (0, 0.30, 0.94), (0.24, 0, 0), mat_idx=4, bevel=0.012)

    # 5) 標誌性東方竹骨黑曜斗笠（微傾遮面＋冷青劍目！）
    add_cyl(bm, 0.12, 0.11, 0.24, 10, (0, -0.02, 1.78), mat_idx=1) # 暗影面龐
    add_box(bm, (0.055, 0.03, 0.022), (-0.048, -0.125, 1.80), (0, 0.16, 0), mat_idx=3)
    add_box(bm, (0.055, 0.03, 0.022), (0.048, -0.125, 1.80), (0, -0.16, 0), mat_idx=3)
    # 寬沿斗笠主體＋金線帽沿＋笠頂束冠
    add_cyl(bm, 0.56, 0.08, 0.26, 16, (0, -0.02, 1.98), (-0.10, 0, 0), mat_idx=1)
    add_torus_ring(bm, 0.54, 0.022, 20, (0, -0.03, 1.86), (-0.10, 0, 0), mat_idx=2)
    add_cyl(bm, 0.06, 0.03, 0.12, 8, (0, -0.01, 2.14), (-0.10, 0, 0), mat_idx=2)

    # 6) 背後浮空【氣脈太極環】＋四枚懸浮青玉劍符
    halo_loc = (0, 0.36, 1.66)
    add_torus_ring(bm, 0.54, 0.032, 20, halo_loc, (math.pi * 0.5, 0, 0), mat_idx=2)
    add_torus_ring(bm, 0.42, 0.018, 18, halo_loc, (math.pi * 0.5, 0, 0), mat_idx=3)
    for k in range(4):
        ang = k * (math.tau / 4.0) + math.pi * 0.25
        qx = math.cos(ang) * 0.64
        qz = 1.66 + math.sin(ang) * 0.64
        add_box(bm, (0.06, 0.04, 0.22), (qx, 0.36, qz), (0, ang, 0), mat_idx=3, bevel=0.01)

    # 7) 右手斜持東方青鋒長劍＋緋紅劍穗
    add_cyl(bm, 0.026, 0.026, 0.34, 8, (-0.46, -0.26, 1.04), (1.15, 0, 0.15), mat_idx=1) # 劍柄
    add_box(bm, (0.18, 0.05, 0.04), (-0.48, -0.40, 1.12), (1.15, 0, 0.15), mat_idx=2, bevel=0.008) # 雲紋劍格
    add_box(bm, (0.065, 0.022, 1.38), (-0.54, -1.02, 1.40), (1.15, 0, 0.15), mat_idx=3, bevel=0.006) # 青光長劍刃
    add_box(bm, (0.04, 0.04, 0.24), (-0.44, -0.10, 0.88), (0.3, 0, 0), mat_idx=4, bevel=0.008) # 緋紅劍穗

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("WaveWarden")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("WaveWarden", mesh)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)

    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=OUT_PATH,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials='EXPORT',
    )
    print(f"Exported {OUT_PATH} ({len(mesh.polygons)} polys)")


if __name__ == "__main__":
    build()
