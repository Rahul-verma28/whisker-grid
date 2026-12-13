"""
Imports the uploaded Tripo PBR models for mouse, dog, and bunny:
  - orients facing -Y, scales cleanly, grounds soles to z=0
  - decimates 1.9M polys -> ~60k tris while preserving UVMap
  - downscales 4K PBR textures -> 1024x1024 and boosts color vibrancy
  - adds facial Shape Keys (Smile, Open, Blink, Sad)
  - skins to Skeleton3D; for T-pose models (mouse, bunny), poses arms cleanly
    down at the sides and applies that as the natural Rest Pose
  - exports assets/characters/<id>.glb, renders assets/characters/<id>_icon.png
    and store/art/<id>_full.png

Run:  blender -b -P blender/import_tripo_friends.py
      blender -b -P blender/import_tripo_friends.py -- --preview
"""
import bpy
import math
import os
import sys

import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "characters")
ART = os.path.join(ROOT, "store", "art")
PREVIEW = os.path.join(ROOT, "build", "preview")

SPECS = {
    "mouse": {
        "glb": r"C:\Users\Rahul\.gemini\antigravity\brain\f7355296-500d-46a3-a121-04911244299c\.user_uploaded\media_1797075130734_91d80ee7.glb",
        "scale": 1.75,
        "t_pose": True,
        "arm_drop_deg": 62.0,
        "shoulder_x": 0.26,
        "shoulder_z": 0.89,
        "arm_z": (0.72, 0.98),
        "collar_z": 1.00,
        "head_top": 1.62,
        "ear_z": 1.30,
        "ear_x": 0.18,
        "tail_y": 0.19,
        "tail_z": (0.38, 0.68),
        "tail_x": 0.60,
        "eye_z": (1.16, 1.32),
        "mouth_z": (1.00, 1.09),
        "jaw_z": (0.94, 1.03),
        "brow_z": (1.27, 1.38),
        "icon": (1.28, 1.24),
        "art_z": 0.90,
    },
    "dog": {
        "glb": r"C:\Users\Rahul\.gemini\antigravity\brain\f7355296-500d-46a3-a121-04911244299c\.user_uploaded\media_1797075189232_4111ff3b.glb",
        "scale": 1.72,
        "t_pose": False,
        "arm_drop_deg": 0.0,
        "shoulder_x": 0.25,
        "shoulder_z": 0.98,
        "arm_z": (0.55, 1.04),
        "collar_z": 1.12,
        "head_top": 1.68,
        "ear_z": 1.30,
        "ear_x": 0.20,
        "tail_y": 0.30,
        "tail_z": (0.50, 0.85),
        "tail_x": 0.25,
        "eye_z": (1.38, 1.54),
        "mouth_z": (1.16, 1.29),
        "jaw_z": (1.10, 1.22),
        "brow_z": (1.46, 1.58),
        "icon": (1.38, 1.04),
        "art_z": 0.92,
    },
    "bunny": {
        "glb": r"C:\Users\Rahul\.gemini\antigravity\brain\f7355296-500d-46a3-a121-04911244299c\.user_uploaded\media_1797075202958_69cf8888.glb",
        "scale": 1.88,
        "t_pose": True,
        "arm_drop_deg": 60.0,
        "shoulder_x": 0.23,
        "shoulder_z": 0.84,
        "arm_z": (0.70, 0.94),
        "collar_z": 0.96,
        "head_top": 1.82,
        "ear_z": 1.36,
        "ear_x": 0.06,
        "tail_y": 0.24,
        "tail_z": (0.32, 0.62),
        "tail_x": 0.38,
        "eye_z": (1.10, 1.26),
        "mouth_z": (0.94, 1.03),
        "jaw_z": (0.89, 0.98),
        "brow_z": (1.22, 1.33),
        "icon": (1.36, 1.28),
        "art_z": 0.98,
    },
}


def ss(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0))) if e1 != e0 else (1.0 if x >= e1 else 0.0)
    return t * t * (3 - 2 * t)


def activate(obj):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


def set_weights(obj, fn):
    mw = obj.matrix_world
    groups = {}
    for i, v in enumerate(obj.data.vertices):
        w = fn(mw @ v.co, i)
        tot = sum(w.values()) or 1.0
        for name, val in w.items():
            if val <= 1e-4:
                continue
            if name not in groups:
                groups[name] = obj.vertex_groups.get(name) or obj.vertex_groups.new(name=name)
            groups[name].add([i], val / tot, "REPLACE")


def enhance_and_resize_images(mat, target=1024):
    if not mat or not mat.use_nodes:
        return
    seen = set()
    for node in mat.node_tree.nodes:
        if node.type != "TEX_IMAGE" or not node.image:
            continue
        im = node.image
        if im.name in seen:
            continue
        seen.add(im.name)
        w, h = im.size[0], im.size[1]
        if w != h or w < target:
            continue
        arr = np.empty(w * h * 4, dtype=np.float32)
        im.pixels.foreach_get(arr)
        arr = arr.reshape((h, w, 4))
        factor = w // target
        if factor > 1:
            arr = arr[factor // 2::factor, factor // 2::factor, :].copy()
        if "Color" in im.name:
            rgb = arr[..., :3]
            lum = (0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2])[..., None]
            rgb = lum + (rgb - lum) * 1.28
            rgb = np.clip(rgb * 1.05, 0.0, 1.0)
            arr[..., :3] = rgb
        new_im = bpy.data.images.new(im.name + "_1k", target, target, alpha=True)
        new_im.colorspace_settings.name = im.colorspace_settings.name
        new_im.pixels.foreach_set(arr.ravel())
        new_im.pack()
        node.image = new_im


def add_shape_keys(ob, spec):
    me = ob.data
    ob.shape_key_add(name="Basis", from_mix=False)
    ez0, ez1 = spec["eye_z"]
    mz0, mz1 = spec["mouth_z"]
    jz0, jz1 = spec["jaw_z"]
    bz0, bz1 = spec["brow_z"]

    def make_key(name, fn):
        sk = ob.shape_key_add(name=name, from_mix=False)
        sk.value = 0.0
        moved = 0
        for i, v in enumerate(me.vertices):
            p = v.co
            dx, dy, dz = fn(p.x, p.y, p.z)
            if abs(dx) + abs(dy) + abs(dz) > 1e-4:
                moved += 1
            sk.data[i].co = Vector((p.x + dx, p.y + dy, p.z + dz))
        print(f"  ShapeKey {name}: moved {moved} verts")
        return sk

    def smile_fn(x, y, z):
        if y > -0.14:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        corner = ss(0.03, 0.065, ax) * (1.0 - ss(0.10, 0.16, ax)) * ss(mz0 - 0.02, mz0 + 0.02, z) * (1.0 - ss(mz1 - 0.02, mz1 + 0.02, z)) * ss(-0.18, -0.26, y)
        cheek = ss(0.08, 0.15, ax) * (1.0 - ss(0.22, 0.34, ax)) * ss(mz0, mz1, z) * (1.0 - ss(ez0, ez0 + 0.06, z)) * ss(-0.16, -0.24, y)
        brow = (1.0 - ss(0.15, 0.25, ax)) * ss(bz0, bz0 + 0.04, z) * (1.0 - ss(bz1 - 0.03, bz1 + 0.02, z)) * ss(-0.18, -0.26, y)
        dx = (0.014 if x > 0 else (-0.014 if x < 0 else 0.0)) * corner
        dy = -0.012 * cheek - 0.006 * corner
        dz = 0.036 * corner + 0.022 * cheek + 0.018 * brow
        return (dx, dy, dz)

    def open_fn(x, y, z):
        if y > -0.16:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        jaw = (1.0 - ss(0.055, 0.13, ax)) * ss(jz0 - 0.02, jz0 + 0.03, z) * (1.0 - ss(jz1 - 0.02, jz1 + 0.02, z)) * ss(-0.18, -0.26, y)
        brow = (1.0 - ss(0.15, 0.24, ax)) * ss(bz0, bz0 + 0.04, z) * (1.0 - ss(bz1 - 0.03, bz1 + 0.02, z)) * ss(-0.18, -0.26, y)
        return (0.0, 0.014 * jaw, -0.042 * jaw + 0.022 * brow)

    def blink_fn(x, y, z):
        if y > -0.14:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        mid = (ez0 + ez1) * 0.5
        upper_lid = ss(0.045, 0.085, ax) * (1.0 - ss(0.18, 0.25, ax)) * ss(mid - 0.01, mid + 0.04, z) * (1.0 - ss(ez1 - 0.02, ez1 + 0.04, z)) * ss(-0.16, -0.24, y)
        return (0.0, -0.018 * upper_lid, -0.068 * upper_lid)

    def sad_fn(x, y, z):
        if y > -0.16:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        corner = ss(0.03, 0.065, ax) * (1.0 - ss(0.10, 0.16, ax)) * ss(mz0 - 0.02, mz0 + 0.02, z) * (1.0 - ss(mz1 - 0.02, mz1 + 0.02, z)) * ss(-0.18, -0.26, y)
        inner_brow = (1.0 - ss(0.04, 0.12, ax)) * ss(bz0, bz0 + 0.04, z) * (1.0 - ss(bz1 - 0.03, bz1 + 0.02, z)) * ss(-0.18, -0.26, y)
        return (0.0, 0.0, -0.028 * corner + 0.022 * inner_brow)

    make_key("Smile", smile_fn)
    make_key("Open", open_fn)
    make_key("Blink", blink_fn)
    make_key("Sad", sad_fn)


def setup_scene():
    sc = bpy.context.scene
    world = bpy.data.worlds.new("World")
    sc.world = world
    try:
        world.use_nodes = True
    except Exception:
        pass
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (1.0, 0.96, 0.90, 1.0)
    bg.inputs["Strength"].default_value = 0.72
    for name, energy, color, rot, size in (
            ("Key", 240.0, (1.0, 0.95, 0.88), (52, 0, -34), 3.4),
            ("Fill", 120.0, (1.0, 0.88, 0.78), (68, 0, 48), 4.5),
            ("Rim", 150.0, (0.88, 0.93, 1.0), (112, 0, 160), 2.8)):
        d = bpy.data.lights.new(name, "AREA")
        d.energy = energy
        d.color = color
        d.size = size
        o = bpy.data.objects.new(name, d)
        sc.collection.objects.link(o)
        rx, ry, rz = (math.radians(a) for a in rot)
        o.rotation_euler = (rx, ry, rz)
        o.location = Matrix.Rotation(rz, 3, "Z") @ Matrix.Rotation(rx, 3, "X") @ Vector((0, 0, 6)) + Vector((0, 0, 1))
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    for vt in ("AgX", "Filmic", "Standard"):
        try:
            sc.view_settings.view_transform = vt
            break
        except Exception:
            continue
    for lk in ("AgX - Medium High Contrast", "AgX - Punchy", "Medium High Contrast"):
        try:
            sc.view_settings.look = lk
            break
        except Exception:
            continue
    cam_d = bpy.data.cameras.new("Cam")
    cam = bpy.data.objects.new("Cam", cam_d)
    sc.collection.objects.link(cam)
    sc.camera = cam
    return cam


def look(cam, pos, target, lens=55, ortho=None):
    cam.location = pos
    d = Vector(target) - Vector(pos)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho
    else:
        cam.data.type = "PERSP"
        cam.data.lens = lens


def render(path, res):
    sc = bpy.context.scene
    sc.render.resolution_x = sc.render.resolution_y = res
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("Rendered", path)


def pose_bone_world(rig, bone, axis, angle):
    pb = rig.pose.bones[bone]
    local_axis = (pb.bone.matrix_local.to_3x3().inverted() @ Vector(axis)).normalized()
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = Matrix.Rotation(angle, 3, local_axis).to_quaternion() @ pb.rotation_quaternion


def build_one(cid, preview=False):
    spec = SPECS[cid]
    print(f"\n=== Building {cid} ===")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=spec["glb"])
    ob = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    ob.name = "Body"

    activate(ob)
    if ob.parent:
        bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    ob.rotation_mode = "XYZ"
    ob.rotation_euler = (0, 0, -math.pi / 2)
    sc_val = spec["scale"]
    ob.scale = (sc_val, sc_val, sc_val)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    min_z = min(v.co.z for v in ob.data.vertices)
    ob.location.z = -min_z
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Decimate cleanly while preserving UVMap
    n_polys = len(ob.data.polygons)
    if n_polys > 60000:
        d = ob.modifiers.new("dec", "DECIMATE")
        d.ratio = 60000.0 / n_polys
        d.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=d.name)
    for p in ob.data.polygons:
        p.use_smooth = True

    mat = ob.data.materials[0]
    mat.name = "TripoPBR"
    enhance_and_resize_images(mat, 1024)

    cz = spec["collar_z"]
    sx = spec["shoulder_x"]
    sz = spec["shoulder_z"]
    az0, az1 = spec["arm_z"]
    ez = spec["ear_z"]
    ex = spec["ear_x"]
    ty_min = spec["tail_y"]
    tz0, tz1 = spec["tail_z"]
    tx_max = spec["tail_x"]

    def body_weights(p, i):
        x, y, z = p
        # tail (check before arms so wide curved tail tip is never caught by arm weights)
        if y > ty_min and tz0 < z < tz1 and abs(x) < tx_max:
            t = ss(ty_min, ty_min + 0.26, y) * 3.0
            w = {"hips": max(0.0, 1.0 - t)}
            for k in range(4):
                w["tail_%d" % (k + 1)] = max(0.0, 1.0 - abs(t - (k + 0.5)))
            return w
        # head & ears
        head = ss(cz - 0.03, cz + 0.05, z)
        if head > 0.01:
            ear = 0.0
            if z > ez and abs(x) > ex:
                ear = ss(ez, ez + 0.14, z) * ss(ex, ex + 0.08, abs(x))
            w = {"head": head * (1.0 - ear)}
            if ear > 0.01:
                w["ear_L" if x > 0 else "ear_R"] = head * ear
            if head < 0.99:
                w["spine"] = 1.0 - head
            return w
        # arms
        arm = 0.0
        if spec["t_pose"]:
            if y < 0.16 and abs(x) > sx - 0.04 and az0 - 0.03 < z < az1 + 0.03:
                arm = ss(sx - 0.04, sx + 0.05, abs(x)) * ss(az0 - 0.03, az0 + 0.03, z) * (1.0 - ss(az1 - 0.02, az1 + 0.03, z))
        else:
            if y < 0.18 and abs(x) > sx and az0 < z < az1:
                arm = ss(sx, sx + 0.07, abs(x)) * ss(az0, az0 + 0.08, z) * (1.0 - ss(az1 - 0.06, az1 + 0.02, z))
        rest = 1.0 - arm
        spine = ss(0.50, sz, z) * rest
        hips = ss(0.12, 0.34, z) * (rest - spine)
        root = rest - spine - hips
        w = {"spine": spine, "hips": hips, "root": root}
        if arm > 0.01:
            w["arm_L" if x > 0 else "arm_R"] = arm
        return w

    set_weights(ob, body_weights)

    arm_tail_x = 0.62 if spec["t_pose"] else 0.32
    arm_tail_z = sz if spec["t_pose"] else 0.58
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.16), None),
        ("hips", (0, 0, 0.32), (0, 0, 0.60), "root"),
        ("spine", (0, 0, 0.60), (0, -0.02, cz), "hips"),
        ("head", (0, -0.02, cz), (0, -0.02, spec["head_top"]), "spine"),
        ("ear_L", (ex + 0.05, 0.0, ez), (ex + 0.15, 0.0, spec["head_top"]), "head"),
        ("ear_R", (-(ex + 0.05), 0.0, ez), (-(ex + 0.15), 0.0, spec["head_top"]), "head"),
        ("arm_L", (sx, -0.02, sz), (arm_tail_x, -0.02, arm_tail_z), "spine"),
        ("arm_R", (-sx, -0.02, sz), (-arm_tail_x, -0.02, arm_tail_z), "spine"),
        ("eye_L", (0.10, -0.30, ez - 0.08), (0.10, -0.48, ez - 0.08), "head"),
        ("eye_R", (-0.10, -0.30, ez - 0.08), (-0.10, -0.48, ez - 0.08), "head"),
        ("lid_up_L", (0.10, -0.30, ez - 0.08), (0.10, -0.48, ez - 0.08), "head"),
        ("lid_up_R", (-0.10, -0.30, ez - 0.08), (-0.10, -0.48, ez - 0.08), "head"),
        ("lid_lo_L", (0.10, -0.30, ez - 0.08), (0.10, -0.48, ez - 0.08), "head"),
        ("lid_lo_R", (-0.10, -0.30, ez - 0.08), (-0.10, -0.48, ez - 0.08), "head"),
        ("tail_1", (0.0, ty_min, (tz0 + tz1) * 0.5), (0.0, ty_min + 0.08, (tz0 + tz1) * 0.5 + 0.02), "hips"),
        ("tail_2", (0.0, ty_min + 0.08, (tz0 + tz1) * 0.5 + 0.02), (0.0, ty_min + 0.16, (tz0 + tz1) * 0.5 + 0.05), "tail_1"),
        ("tail_3", (0.0, ty_min + 0.16, (tz0 + tz1) * 0.5 + 0.05), (0.0, ty_min + 0.23, (tz0 + tz1) * 0.5 + 0.09), "tail_2"),
        ("tail_4", (0.0, ty_min + 0.23, (tz0 + tz1) * 0.5 + 0.09), (0.0, ty_min + 0.30, (tz0 + tz1) * 0.5 + 0.14), "tail_3"),
    ]
    arm_data = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm_data)
    bpy.context.scene.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, h, t, parent in bones:
        b = arm_data.edit_bones.new(name)
        b.head, b.tail = Vector(h), Vector(t)
        b.roll = 0.0
        if parent:
            b.parent = arm_data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")

    ob.parent = rig
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig

    # If T-pose (mouse, bunny), bake relaxed arms-at-sides pose into mesh + armature Rest Pose
    if spec["t_pose"]:
        ang = math.radians(spec["arm_drop_deg"])
        pose_bone_world(rig, "arm_L", (0, 1, 0), ang)
        pose_bone_world(rig, "arm_R", (0, 1, 0), -ang)
        bpy.context.view_layer.update()
        activate(ob)
        bpy.ops.object.modifier_apply(modifier=mod.name)
        activate(rig)
        bpy.ops.object.mode_set(mode="POSE")
        bpy.ops.pose.armature_apply()
        bpy.ops.object.mode_set(mode="OBJECT")
        mod = ob.modifiers.new("Armature", "ARMATURE")
        mod.object = rig

    # Add sculpted facial Shape Keys AFTER rest pose is finalized
    add_shape_keys(ob, spec)

    cam = setup_scene()
    os.makedirs(PREVIEW, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(ART, exist_ok=True)

    if preview:
        look(cam, (0, -5.5, 0.90), (0, 0, 0.90), ortho=2.0)
        render(os.path.join(PREVIEW, f"{cid}_tripo_neutral.png"), 512)
        ob.data.shape_keys.key_blocks["Smile"].value = 1.0
        ob.data.update()
        bpy.context.view_layer.update()
        render(os.path.join(PREVIEW, f"{cid}_tripo_smile.png"), 512)
        ob.data.shape_keys.key_blocks["Smile"].value = 0.0
        return

    # 2D board icon (head + ears above collar)
    grp = ob.vertex_groups.new(name="portrait")
    keep = [v.index for v in ob.data.vertices if v.co.z > cz + 0.02]
    grp.add(keep, 1.0, "REPLACE")
    mask = ob.modifiers.new("PortraitMask", "MASK")
    mask.vertex_group = "portrait"
    ob.data.shape_keys.key_blocks["Smile"].value = 0.6
    iz, io = spec["icon"]
    look(cam, (0, -5.5, iz), (0, 0, iz), ortho=io)
    bpy.context.scene.view_settings.exposure = 0.25
    render(os.path.join(OUT, f"{cid}_icon.png"), 384)
    bpy.context.scene.view_settings.exposure = 0.0
    ob.data.shape_keys.key_blocks["Smile"].value = 0.0
    ob.modifiers.remove(mask)
    ob.vertex_groups.remove(grp)

    az = spec["art_z"]
    look(cam, (2.2, -5.0, 1.7 + az - 0.9), (0.02, 0, az), lens=55)
    render(os.path.join(ART, f"{cid}_full.png"), 1024)

    activate(rig)
    ob.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUT, f"{cid}.glb"),
        export_format="GLB",
        use_selection=True,
        export_cameras=False,
        export_lights=False,
        export_skins=True,
        export_animations=False,
        export_morph=True,
        export_image_format="AUTO",
    )
    print(f"Exported Tripo {cid}.glb! Tris:", len(ob.data.polygons))


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    preview = "--preview" in args
    targets = [a for a in args if not a.startswith("--")] or ["mouse", "dog", "bunny"]
    for cid in targets:
        build_one(cid, preview=preview)


if __name__ == "__main__":
    main()
