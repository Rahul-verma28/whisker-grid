"""Render a crisp 1024x1024 portrait of Mochi (assets/characters/cat.glb) to store/art/cat_head.png
for the Play Store app icon and Android adaptive launcher icons.
Run: blender -b -P blender/render_cat_head.py
"""
import math
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "blender"))
import import_tripo_cat as itc  # reuse clean 3-point studio setup & renderer

CAT_GLB = os.path.join(ROOT, "assets", "characters", "cat.glb")
OUT_PNG = os.path.join(ROOT, "store", "art", "cat_head.png")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=CAT_GLB)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    ob = max(meshes, key=lambda o: len(o.data.vertices))
    itc.activate(ob)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

    # Slightly cheerfully smiling head portrait, cleanly masking below the chin (z > 0.925)
    world_verts = [(ob.matrix_world @ v.co).z for v in ob.data.vertices]
    keep = [i for i, z in enumerate(world_verts) if z > 0.925]
    grp = ob.vertex_groups.new(name="head_mask")
    grp.add(keep, 1.0, "REPLACE")
    mask = ob.modifiers.new("PortraitMask", "MASK")
    mask.vertex_group = "head_mask"

    if ob.data.shape_keys and "Smile" in ob.data.shape_keys.key_blocks:
        ob.data.shape_keys.key_blocks["Smile"].value = 0.72
        ob.data.update()

    cam = itc.setup_scene()
    bpy.context.scene.view_settings.exposure = 0.25
    # Slight 3/4 hero angle with generous ortho margin so ears & cap brim never clip
    itc.look(cam, (0.40, -5.2, 1.32), (0.0, 0.0, 1.24), ortho=1.18)
    os.makedirs(os.path.dirname(OUT_PNG), exist_ok=True)
    itc.render(OUT_PNG, 1024)
    print("Rendered 1024x1024 cat_head.png")


if __name__ == "__main__":
    main()
