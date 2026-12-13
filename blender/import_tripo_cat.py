"""
Converts the uploaded Tripo PBR cat model into an animated, colorful, mobile-ready
Godot character matching Whisker Grid's CharacterRig:
  - rotates to face -Y, scales to 1.71m tall with sneaker soles grounded at z=0
  - decimates 1.93M polys -> ~28,000 tris while preserving UVMap
  - downscales 4096x4096 PBR maps (Color, ORM, NormalGL) -> 1024x1024 and boosts
    color vibrancy/warmth so it pops cheerfully in the app
  - adds sculpted Shape Keys (Smile, Open, Blink, Sad) for expressive facial animation
  - skins to the full Skeleton3D armature (root, hips, spine, head, ear_L/R, arm_L/R,
    eye_L/R, lid_up/lo_L/R, tail_1..4)
  - exports assets/characters/cat.glb, renders assets/characters/cat_icon.png and
    store/art/cat_full.png

Run:  blender -b -P blender/import_tripo_cat.py
      blender -b -P blender/import_tripo_cat.py -- --preview
"""
import bpy
import math
import os
import sys

import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_GLB = r"C:\Users\Rahul\.gemini\antigravity\brain\f7355296-500d-46a3-a121-04911244299c\.user_uploaded\media_1797071414737_02c4f14c.glb"
OUT = os.path.join(ROOT, "assets", "characters")
ART = os.path.join(ROOT, "store", "art")
PREVIEW = os.path.join(ROOT, "build", "preview")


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
    """Resize 4K textures cleanly -> 1024x1024 (using max/nearest-safe filter on UV borders)
    and boost vibrancy on Color map."""
    if not mat or not mat.use_nodes:
        return
    seen = set()
    for node in mat.node_tree.nodes:
        if node.type != "TEX_IMAGE" or not mat or not node.image:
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
            # Sample center texel of each block so white UV gutter pixels don't bleed into seams
            arr = arr[factor // 2::factor, factor // 2::factor, :].copy()
        if "Color" in im.name:
            rgb = arr[..., :3]
            lum = (0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2])[..., None]
            rgb = lum + (rgb - lum) * 1.30
            rgb = np.clip(rgb * 1.05, 0.0, 1.0)
            arr[..., :3] = rgb
        new_im = bpy.data.images.new(im.name + "_1k", target, target, alpha=True)
        new_im.colorspace_settings.name = im.colorspace_settings.name
        new_im.pixels.foreach_set(arr.ravel())
        new_im.pack()
        node.image = new_im


def add_shape_keys(ob):
    """Sculpt smooth proportional facial shape keys directly onto the mesh."""
    me = ob.data
    ob.shape_key_add(name="Basis", from_mix=False)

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
        print(f"ShapeKey {name}: moved {moved} verts")
        return sk

    # Smile: clearly lift mouth corners & cheeks up into a happy grin, soften brows up (never touch nose)
    def smile_fn(x, y, z):
        if y > -0.20:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        # mouth corners (well outside nose)
        corner = ss(0.035, 0.065, ax) * (1.0 - ss(0.095, 0.16, ax)) * ss(0.96, 1.01, z) * (1.0 - ss(1.045, 1.08, z)) * ss(-0.26, -0.34, y)
        # happy cheek puff pushing up under the eyes
        cheek = ss(0.08, 0.15, ax) * (1.0 - ss(0.22, 0.34, ax)) * ss(1.01, 1.07, z) * (1.0 - ss(1.13, 1.19, z)) * ss(-0.22, -0.31, y)
        # friendly lifted brows
        brow = (1.0 - ss(0.15, 0.25, ax)) * ss(1.22, 1.26, z) * (1.0 - ss(1.31, 1.36, z)) * ss(-0.26, -0.35, y)
        dx = (0.016 if x > 0 else (-0.016 if x < 0 else 0.0)) * corner
        dy = -0.014 * cheek - 0.008 * corner
        dz = 0.040 * corner + 0.026 * cheek + 0.020 * brow
        return (dx, dy, dz)

    # Open: drop chin/lower mouth clearly for surprise / giggle / excited react (below nose z=1.06)
    def open_fn(x, y, z):
        if y > -0.22:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        jaw = (1.0 - ss(0.055, 0.13, ax)) * ss(0.92, 0.97, z) * (1.0 - ss(1.025, 1.055, z)) * ss(-0.26, -0.34, y)
        brow = (1.0 - ss(0.15, 0.24, ax)) * ss(1.22, 1.26, z) * (1.0 - ss(1.31, 1.36, z)) * ss(-0.26, -0.35, y)
        return (0.0, 0.016 * jaw, -0.045 * jaw + 0.024 * brow)

    # Blink: sweep upper eye/brow lid smoothly down & forward over both eye openings
    def blink_fn(x, y, z):
        if y > -0.18:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        upper_lid = ss(0.062, 0.095, ax) * (1.0 - ss(0.18, 0.25, ax)) * ss(1.14, 1.19, z) * (1.0 - ss(1.26, 1.32, z)) * ss(-0.20, -0.27, y)
        lower_lid = ss(0.065, 0.095, ax) * (1.0 - ss(0.18, 0.25, ax)) * ss(1.10, 1.125, z) * (1.0 - ss(1.145, 1.175, z)) * ss(-0.20, -0.27, y)
        return (0.0, -0.020 * upper_lid - 0.008 * lower_lid, -0.072 * upper_lid + 0.018 * lower_lid)

    # Sad: drop mouth corners, tilt inner brows up
    def sad_fn(x, y, z):
        if y > -0.22:
            return (0.0, 0.0, 0.0)
        ax = abs(x)
        corner = ss(0.035, 0.065, ax) * (1.0 - ss(0.095, 0.15, ax)) * ss(0.97, 1.01, z) * (1.0 - ss(1.045, 1.08, z)) * ss(-0.26, -0.34, y)
        inner_brow = (1.0 - ss(0.04, 0.12, ax)) * ss(1.22, 1.26, z) * (1.0 - ss(1.31, 1.36, z)) * ss(-0.26, -0.35, y)
        return (0.0, 0.0, -0.032 * corner + 0.024 * inner_brow)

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
    bg.inputs["Strength"].default_value = 0.7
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


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    preview = "--preview" in args
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SRC_GLB)
    ob = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    ob.name = "Body"

    # Clear any parent transforms, switch out of QUATERNION mode, orient facing -Y, scale 1.75x, ground z=0
    activate(ob)
    if ob.parent:
        bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    ob.rotation_mode = "XYZ"
    ob.rotation_euler = (0, 0, -math.pi / 2)
    ob.scale = (1.75, 1.75, 1.75)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    min_z = min(v.co.z for v in ob.data.vertices)
    ob.location.z = -min_z
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Decimate 1.93M -> ~65k tris while preserving UVMap cleanly (minimal seam drift)
    n_polys = len(ob.data.polygons)
    if n_polys > 65000:
        d = ob.modifiers.new("dec", "DECIMATE")
        d.ratio = 65000.0 / n_polys
        d.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=d.name)
    for p in ob.data.polygons:
        p.use_smooth = True

    # Enhance PBR colors + downsample 4K -> 1K
    mat = ob.data.materials[0]
    mat.name = "TripoPBR"
    enhance_and_resize_images(mat, 1024)

    # Add sculpted facial Shape Keys
    add_shape_keys(ob)

    # Skinning weights for CharacterRig
    def body_weights(p, i):
        x, y, z = p
        # tail (poking out behind jacket)
        if y > 0.22 and 0.50 < z < 0.80 and abs(x) < 0.22:
            t = ss(0.22, 0.50, y) * 3.0
            w = {"hips": max(0.0, 1.0 - t)}
            for k in range(4):
                w["tail_%d" % (k + 1)] = max(0.0, 1.0 - abs(t - (k + 0.5)))
            return w
        # head & cap
        head = ss(0.86, 0.96, z)
        if head > 0.01:
            ear = 0.0
            if z > 1.32 and abs(x) > 0.14 and y > -0.18:
                ear = ss(1.32, 1.48, z) * ss(0.14, 0.22, abs(x)) * ss(-0.18, -0.05, y)
            w = {"head": head * (1.0 - ear)}
            if ear > 0.01:
                w["ear_L" if x > 0 else "ear_R"] = head * ear
            if head < 0.99:
                w["spine"] = 1.0 - head
            return w
        # jacket arms (gentle shoulder/sleeve follow)
        arm = 0.0
        if abs(x) > 0.20 and 0.56 < z < 0.88:
            arm = ss(0.20, 0.28, abs(x)) * ss(0.56, 0.65, z) * (1.0 - ss(0.82, 0.89, z))
        rest = 1.0 - arm
        spine = ss(0.50, 0.72, z) * rest
        hips = ss(0.12, 0.34, z) * (rest - spine)
        root = rest - spine - hips
        w = {"spine": spine, "hips": hips, "root": root}
        if arm > 0.01:
            w["arm_L" if x > 0 else "arm_R"] = arm
        return w

    set_weights(ob, body_weights)

    # Armature (same shared bone names used by CharacterRig)
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.16), None),
        ("hips", (0, 0, 0.32), (0, 0, 0.60), "root"),
        ("spine", (0, 0, 0.60), (0, -0.02, 0.88), "hips"),
        ("head", (0, -0.02, 0.88), (0, -0.02, 1.62), "spine"),
        ("ear_L", (0.20, 0.0, 1.36), (0.30, 0.0, 1.62), "head"),
        ("ear_R", (-0.20, 0.0, 1.36), (-0.30, 0.0, 1.62), "head"),
        ("arm_L", (0.21, 0.0, 0.80), (0.34, -0.04, 0.60), "spine"),
        ("arm_R", (-0.21, 0.0, 0.80), (-0.34, -0.04, 0.60), "spine"),
        ("eye_L", (0.11, -0.32, 1.18), (0.11, -0.50, 1.18), "head"),
        ("eye_R", (-0.11, -0.32, 1.18), (-0.11, -0.50, 1.18), "head"),
        ("lid_up_L", (0.11, -0.32, 1.18), (0.11, -0.50, 1.18), "head"),
        ("lid_up_R", (-0.11, -0.32, 1.18), (-0.11, -0.50, 1.18), "head"),
        ("lid_lo_L", (0.11, -0.32, 1.18), (0.11, -0.50, 1.18), "head"),
        ("lid_lo_R", (-0.11, -0.32, 1.18), (-0.11, -0.50, 1.18), "head"),
        ("tail_1", (0.0, 0.22, 0.58), (0.0, 0.30, 0.60), "hips"),
        ("tail_2", (0.0, 0.30, 0.60), (0.0, 0.38, 0.63), "tail_1"),
        ("tail_3", (0.0, 0.38, 0.63), (0.0, 0.45, 0.67), "tail_2"),
        ("tail_4", (0.0, 0.45, 0.67), (0.0, 0.50, 0.72), "tail_3"),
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

    cam = setup_scene()
    os.makedirs(PREVIEW, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(ART, exist_ok=True)

    if preview:
        look(cam, (0, -5.5, 0.88), (0, 0, 0.88), ortho=1.95)
        render(os.path.join(PREVIEW, "tripo_cat_neutral.png"), 640)
        ob.data.shape_keys.key_blocks["Smile"].value = 1.0
        ob.data.update()
        bpy.context.view_layer.update()
        render(os.path.join(PREVIEW, "tripo_cat_smile.png"), 640)
        ob.data.shape_keys.key_blocks["Smile"].value = 0.0
        ob.data.shape_keys.key_blocks["Blink"].value = 1.0
        ob.data.update()
        bpy.context.view_layer.update()
        render(os.path.join(PREVIEW, "tripo_cat_blink.png"), 640)
        ob.data.shape_keys.key_blocks["Blink"].value = 0.0
        ob.data.shape_keys.key_blocks["Open"].value = 1.0
        ob.data.update()
        bpy.context.view_layer.update()
        render(os.path.join(PREVIEW, "tripo_cat_open.png"), 640)
        return

    # 2D board icon: mask below collar so only head + cap + ears appear cleanly
    grp = ob.vertex_groups.new(name="portrait")
    keep = [v.index for v in ob.data.vertices if v.co.z > 0.90]
    grp.add(keep, 1.0, "REPLACE")
    mask = ob.modifiers.new("PortraitMask", "MASK")
    mask.vertex_group = "portrait"
    ob.data.shape_keys.key_blocks["Smile"].value = 0.55
    look(cam, (0, -5.5, 1.25), (0, 0, 1.24), ortho=1.08)
    bpy.context.scene.view_settings.exposure = 0.25
    render(os.path.join(OUT, "cat_icon.png"), 384)
    bpy.context.scene.view_settings.exposure = 0.0
    ob.data.shape_keys.key_blocks["Smile"].value = 0.0
    ob.modifiers.remove(mask)
    ob.vertex_groups.remove(grp)

    # Full promo art
    look(cam, (2.2, -5.0, 1.7), (0.02, 0, 0.88), lens=55)
    render(os.path.join(ART, "cat_full.png"), 1024)

    # Export cat.glb (with blend shapes + armature + 1k PBR textures)
    activate(rig)
    ob.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUT, "cat.glb"),
        export_format="GLB",
        use_selection=True,
        export_cameras=False,
        export_lights=False,
        export_skins=True,
        export_animations=False,
        export_morph=True,
        export_image_format="AUTO",
    )
    print("Exported Tripo cat.glb! Tris:", len(ob.data.polygons))


if __name__ == "__main__":
    main()
