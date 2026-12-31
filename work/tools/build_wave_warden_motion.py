"""以原有波紋司造型製作骨架前的分件動畫原型；輸出至 .playtest。"""
from pathlib import Path
import math
import bpy
import bmesh
from mathutils import Vector
from build_wave_warden import clear_scene, make_mat, add_box, add_cyl, add_torus_ring

OUT = Path(__file__).resolve().parent.parent / 'station3d' / '.playtest' / 'layout_assets' / 'wave_warden_motion_v02.glb'


def build():
    if OUT.exists():
        raise FileExistsError(OUT)
    clear_scene()
    materials = [make_mat('Indigo', (.042, .072, .115)), make_mat('Silk', (.032, .036, .052)),
                 make_mat('Gold', (.72, .54, .20)), make_mat('Qi', (.14, .85, .96), emission=(.2, .9, 1), emission_strength=2),
                 make_mat('Sash', (.48, .08, .12))]
    collection = bpy.context.scene.collection
    root = bpy.data.objects.new('WaveWardenMotion', None)
    collection.objects.link(root)
    parts = {}

    def part(name, pivot, geometry, parent=root):
        bm = bmesh.new()
        geometry(bm)
        for v in bm.verts:
            v.co -= Vector(pivot)
        bm.normal_update()
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        for material in materials:
            mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        obj.parent = parent
        obj.location = Vector(pivot) - (Vector((0, 0, 1.05)) if parent != root else Vector((0, 0, 0)))
        parts[name] = obj
        return obj

    def body(bm):
        add_cyl(bm, .23, .31, .58, 10, (0, 0, 1.35), mat_idx=0)
        add_cyl(bm, .26, .26, .12, 12, (0, 0, 1.04), mat_idx=4)
        add_box(bm, (.11, .05, .14), (0, -.27, 1.04), mat_idx=2)
        for side in (-1, 1):
            add_box(bm, (.07, .06, .51), (side * .06, -.21, 1.38), (0, -side*.42, 0), mat_idx=2)
        add_cyl(bm, .16, .14, .26, 10, (0, 0, 1.76), mat_idx=1)
        add_cyl(bm, .37, .09, .17, 14, (0, 0, 1.98), mat_idx=0)
        for side in (-1, 1):
            add_box(bm, (.043, .025, .029), (side*.062, -.15, 1.79), mat_idx=3)
        add_torus_ring(bm, .34, .022, 22, (0, .33, 1.50), (math.pi/2, 0, 0), mat_idx=2)

    torso = part('Torso', (0, 0, 1.05), body)
    part('Cape', (0, .22, 1.57), lambda bm: add_box(bm, (.56, .08, .87), (0, .34, 1.18), (.20, 0, 0), mat_idx=0), torso)
    for side, tag in ((-1, 'SwordArm'), (1, 'FreeArm')):
        def arm(bm, side=side):
            add_box(bm, (.24, .28, .12), (side*.34, 0, 1.60), mat_idx=0)
            add_cyl(bm, .19, .09, .58, 8, (side*.38, -.10, 1.28), (.32, side*.18, 0), mat_idx=0)
            add_cyl(bm, .07, .06, .16, 8, (side*.42, -.24, 1.06), (.45, 0, 0), mat_idx=1)
            if side < 0:
                add_cyl(bm, .026, .026, .34, 8, (-.46, -.26, 1.04), (1.15, 0, .15), mat_idx=1)
                add_box(bm, (.18, .05, .04), (-.48, -.40, 1.12), (1.15, 0, .15), mat_idx=2)
                add_box(bm, (.065, .022, 1.38), (-.54, -1.02, 1.40), (1.15, 0, .15), mat_idx=3)
        part(tag, (side*.34, 0, 1.58), arm, torso)
    for side, tag in ((-1, 'LegR'), (1, 'LegL')):
        def leg(bm, side=side):
            add_box(bm, (.20, .25, .76), (side*.14, 0, .62), mat_idx=0)
            add_box(bm, (.17, .22, .20), (side*.14, 0, .20), mat_idx=1)
            add_box(bm, (.19, .34, .13), (side*.14, -.07, .075), mat_idx=1)
        part(tag, (side*.14, 0, 1.0), leg)

    def clip(name, samples):
        for key, obj in parts.items():
            obj.animation_data_create()
            for time, poses in samples:
                obj.rotation_euler = poses.get(key, (0, 0, 0))
                obj.keyframe_insert(data_path='rotation_euler', frame=time)
            action = obj.animation_data.action
            action.name = name + '_' + key
            obj.animation_data.action = None
            track = obj.animation_data.nla_tracks.new()
            track.name = name
            track.strips.new(action.name, 0, action)
            obj.rotation_euler = (0, 0, 0)

    run = []
    for frame in (0, 4, 8, 12, 16):
        swing = math.cos(math.tau * frame / 16)
        run.append((frame, {'Torso': (-.12, 0, .045*swing), 'Cape': (.10+.11*swing, 0, 0),
                            'SwordArm': (-.12+.21*swing, 0, -.10), 'FreeArm': (-.38*swing, 0, .12),
                            'LegR': (-.67*swing, 0, 0), 'LegL': (.67*swing, 0, 0)}))
    clip('Running_A', run)
    # 60 FPS：第 12 格對應目前裁判的 0.20 秒蓄力；劍臂在此進入出手姿勢。
    clip('Wave_Q', [(0, {}), (7, {'Torso': (.12, 0, -.35), 'SwordArm': (.48, 0, -.85), 'FreeArm': (-.45, 0, .35)}),
                    (11, {'Torso': (.17, 0, -.46), 'SwordArm': (.62, 0, -.96), 'FreeArm': (-.56, 0, .37)}),
                    (12, {'Torso': (-.23, 0, .16), 'SwordArm': (-.72, 0, .18), 'FreeArm': (.22, 0, .12), 'Cape': (.27, 0, 0)}),
                    (17, {'Torso': (-.13, 0, .22), 'SwordArm': (-.48, 0, .38), 'Cape': (.18, 0, 0)}), (26, {})])
    bpy.context.scene.render.fps = 60
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = 26
    bpy.context.scene.frame_set(0)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT), export_format='GLB', export_yup=True,
                              export_animations=True, export_animation_mode='NLA_TRACKS')
    print('WAVE_MOTION_EXPORT', OUT)


if __name__ == '__main__':
    build()
