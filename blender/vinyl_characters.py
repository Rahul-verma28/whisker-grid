"""
Soft-plush 3D character pipeline for Whisker Grid.

Builds standing bipedal animal characters with:
  - sculpted metaball head, muzzle, cheeks, pill torso, arms with mitten paws,
    separated legs with 3-toed feet, decimated cleanly to a mobile poly budget
  - crisp vertex-painted fur markings (tuxedo cat matching reference, golden puppy,
    pastel bunny, silver mouse)
  - rigged ears and multi-segment tail
  - expressive glossy eyes with white sclera, rich iris, pupil, and catchlights
  - clean upper/lower eyelids + sculpted 3D eyebrows + swappable mouths + nose + whiskers
  - shared Skeleton3D armature driven by Godot's CharacterRig

Outputs:  assets/characters/<id>.glb, assets/characters/<id>_icon.png, store/art/<id>_full.png
          (with --appicon: only store/art/<id>_head.png)

Run:  blender -b -P blender/vinyl_characters.py -- cat
      blender -b -P blender/vinyl_characters.py -- cat --preview
"""
import bpy
import bmesh
import math
import os
import sys

import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "characters")
ART = os.path.join(ROOT, "store", "art")
PREVIEW = os.path.join(ROOT, "build", "preview")


# ======================================================================== helpers

def hexc(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def lin(c):
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c)


def ss(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0))) if e1 != e0 else (1.0 if x >= e1 else 0.0)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def link(obj):
    bpy.context.scene.collection.objects.link(obj)
    return obj


def activate(obj):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


def set_colors(obj, fn):
    """fn(world_co, idx) -> linear rgb. Writes a POINT colour attribute 'Col'."""
    me = obj.data
    if "Col" in me.color_attributes:
        attr = me.color_attributes["Col"]
    else:
        attr = me.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
    mw = obj.matrix_world
    for i, v in enumerate(me.vertices):
        c = fn(mw @ v.co, i)
        attr.data[i].color = (c[0], c[1], c[2], 1.0)
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = me.color_attributes.active_color_index


def set_weights(obj, fn):
    """fn(world_co, index) -> {bone_name: weight}."""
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


def apply_all(obj):
    activate(obj)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def mesh_from_bmesh(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return link(bpy.data.objects.new(name, me))


def smooth(obj):
    for p in obj.data.polygons:
        p.use_smooth = True


def material(name, rough=0.86, coat=0.0, image=None):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = rough
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.08 if rough > 0.7 else 0.5
    for key in ("Coat Weight", "Clearcoat"):
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = coat
    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        ca = nt.nodes.new("ShaderNodeVertexColor")
        ca.layer_name = "Col"
        nt.links.new(ca.outputs["Color"], bsdf.inputs["Base Color"])
    return m


# ======================================================================== metaball sculpting

STIFF = 3.2
_K = None


def calibrate():
    global _K
    mb = bpy.data.metaballs.new("cal")
    mb.resolution = 0.02
    mb.render_resolution = 0.02
    e = mb.elements.new(type="BALL")
    e.radius = 1.0
    e.stiffness = STIFF
    ob = link(bpy.data.objects.new("cal", mb))
    activate(ob)
    bpy.ops.object.convert(target="MESH")
    ob = bpy.context.view_layer.objects.active
    _K = max(v.co.x for v in ob.data.vertices)
    bpy.data.objects.remove(ob)
    return _K


class Sculpt:
    def __init__(self, name, resolution=0.018):
        self.mb = bpy.data.metaballs.new(name + "MB")
        self.mb.resolution = resolution
        self.mb.render_resolution = resolution
        self.mb.threshold = 0.6
        self.obj = link(bpy.data.objects.new(name, self.mb))

    def ell(self, co, semi, rot=None):
        e = self.mb.elements.new(type="ELLIPSOID")
        e.co = co
        e.radius = 1.0
        e.stiffness = STIFF
        e.size_x, e.size_y, e.size_z = (s / _K for s in semi)
        if rot is not None:
            e.rotation = rot
        return e

    def capsule(self, a, b, r):
        a, b = Vector(a), Vector(b)
        e = self.mb.elements.new(type="CAPSULE")
        e.co = (a + b) / 2
        e.radius = r / _K
        e.stiffness = STIFF
        e.size_x = (b - a).length / 2
        e.rotation = Vector((1, 0, 0)).rotation_difference((b - a).normalized())
        return e

    def to_mesh(self, faces=18000):
        activate(self.obj)
        bpy.ops.object.convert(target="MESH")
        ob = bpy.context.view_layer.objects.active
        n = len(ob.data.polygons)
        if n > faces:
            d = ob.modifiers.new("dec", "DECIMATE")
            d.ratio = faces / n
            apply_all(ob)
        smooth(ob)
        return ob


def surface_y(obj, x, z, default):
    ok, loc, normal, _ = obj.ray_cast(Vector((x, -5.0, z)), Vector((0, 1, 0)))
    return (loc.y, normal) if ok else (default, Vector((0, -1, 0)))


# ======================================================================== parts

def ear_mesh(name, rx, ry, h, lean=0.0, rings=16, segs=22, profile=None, scoop=0.0):
    bm = bmesh.new()
    rows = []
    for i in range(rings):
        t = i / rings
        s = profile(t) if profile else (1.0 - t * 0.92) ** 0.72
        y_off = -lean * t * t
        row = []
        for j in range(segs):
            ang = 2 * math.pi * j / segs
            px = rx * s * math.cos(ang)
            py = ry * s * math.sin(ang) + y_off
            # gentle front concavity for realistic ear shell
            if scoop > 0.0 and math.sin(ang) < 0.0:
                py -= scoop * math.sin(ang) * math.sin(math.pi * t) * (1.0 - (px / max(0.01, rx * s)) ** 2 * 0.5)
            row.append(bm.verts.new((px, py, h * t)))
        rows.append(row)
    tip = bm.verts.new((0, -lean, h))
    base = bm.verts.new((0, 0, -0.02))
    for i in range(rings - 1):
        for j in range(segs):
            k = (j + 1) % segs
            bm.faces.new((rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]))
    for j in range(segs):
        k = (j + 1) % segs
        bm.faces.new((rows[-1][j], rows[-1][k], tip))
        bm.faces.new((rows[0][k], rows[0][j], base))
    ob = mesh_from_bmesh(name, bm)
    sub = ob.modifiers.new("sub", "SUBSURF")
    sub.levels = 2
    apply_all(ob)
    smooth(ob)
    return ob


def catmull(pts, n):
    P = [Vector(p) for p in pts]
    P = [P[0] * 2 - P[1]] + P + [P[-1] * 2 - P[-2]]
    out = []
    seg = len(P) - 3
    for i in range(n + 1):
        u = i / n * seg
        k = min(int(u), seg - 1)
        t = u - k
        p0, p1, p2, p3 = P[k], P[k + 1], P[k + 2], P[k + 3]
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                          + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t))
    return out


def tube(name, pts, r0, r1, rings=40, segs=16, cap=True):
    C = catmull(pts, rings)
    bm = bmesh.new()
    ts = []
    rows = []
    prev_n = None
    for i, p in enumerate(C):
        t = i / rings
        tan = (C[min(i + 1, rings)] - C[max(i - 1, 0)]).normalized()
        n = prev_n if prev_n is not None else tan.orthogonal().normalized()
        n = (n - tan * n.dot(tan)).normalized()
        prev_n = n
        b = tan.cross(n)
        r = r0 + (r1 - r0) * t
        if cap and t > 0.85:
            r *= math.sqrt(max(0.0, 1 - ((t - 0.85) / 0.155) ** 2)) * 0.95 + 0.05
        row = []
        for j in range(segs):
            a = 2 * math.pi * j / segs
            row.append(bm.verts.new(p + (n * math.cos(a) + b * math.sin(a)) * r))
            ts.append(t)
        rows.append(row)
    for i in range(rings):
        for j in range(segs):
            k = (j + 1) % segs
            bm.faces.new((rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]))
    end = bm.verts.new(C[-1])
    ts.append(1.0)
    start = bm.verts.new(C[0])
    ts.append(0.0)
    for j in range(segs):
        k = (j + 1) % segs
        bm.faces.new((rows[-1][j], rows[-1][k], end))
        bm.faces.new((rows[0][k], rows[0][j], start))
    ob = mesh_from_bmesh(name, bm)
    smooth(ob)
    return ob, ts


def ellipsoid(name, center, radii, segs=40, rings=24, front_half=False, rot_z=0.0):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    if front_half:
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y > 1e-4], context="VERTS")
    for v in bm.verts:
        v.co = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2]))
    ob = mesh_from_bmesh(name, bm)
    ob.rotation_euler = (0, 0, rot_z)
    ob.location = center
    apply_all(ob)
    smooth(ob)
    return ob


def conform_disc(name, body, center_xz, half_w, half_h, shape, offset=0.004, n=28):
    bm = bmesh.new()
    grid = {}
    for i in range(n + 1):
        for j in range(n + 1):
            u, v = i / n * 2 - 1, j / n * 2 - 1
            if shape(u, v):
                x, z = center_xz[0] + u * half_w, center_xz[1] + v * half_h
                y, _ = surface_y(body, x, z, -0.55)
                grid[(i, j)] = bm.verts.new((x, y - offset, z))
    for i in range(n):
        for j in range(n):
            q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            if all(k in grid for k in q):
                bm.faces.new([grid[k] for k in q])
    ob = mesh_from_bmesh(name, bm)
    smooth(ob)
    return ob


# ======================================================================== eye texture

def eye_image(name, iris_in, iris_out, size=512, iris_x_shift=0.0):
    """Animated-film style eye: clean warm-white sclera, rich radial iris, deep pupil, catchlights."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (xx + 0.5) / size * 2 - 1
    v = (yy + 0.5) / size * 2 - 1

    def disc(cx, cy, rx, ry, soft):
        d = np.sqrt(((u - cx) / rx) ** 2 + ((v - cy) / ry) ** 2)
        return np.clip((1.0 - d) / soft, 0, 1)

    # warm off-white sclera with soft outer edge shading
    sclera = np.array(lin(hexc("#FAF7F2")))
    edge_shadow = np.clip((np.sqrt(u ** 2 + v ** 2) - 0.65) / 0.35, 0, 1)[..., None] * 0.22
    img = np.ones((size, size, 3), np.float32) * sclera * (1.0 - edge_shadow)

    # large expressive iris (touches upper lid, white sclera mostly on sides -> warm & friendly)
    ix, iy = iris_x_shift, 0.02
    r = np.sqrt((u - ix) ** 2 + (v - iy) ** 2)
    iris = disc(ix, iy, 0.68, 0.76, 0.03)[..., None]
    g = np.clip(r / 0.72, 0, 1)[..., None]
    a, b = np.array(lin(hexc(iris_in))), np.array(lin(hexc(iris_out)))
    iris_col = a * (1 - g) + b * g
    # dark limbal ring around the iris
    limbus = np.clip((r - 0.56) / 0.13, 0, 1)[..., None]
    iris_col = iris_col * (1 - limbus * 0.75)
    img = img * (1 - iris) + iris_col * iris

    # pupil
    pupil = disc(ix, iy - 0.01, 0.39, 0.44, 0.03)[..., None]
    img = img * (1 - pupil) + np.array(lin(hexc("#0E0908"))) * pupil

    # warm lower bounce in iris
    glow = disc(ix, iy - 0.36, 0.36, 0.12, 0.5)[..., None] * 0.25
    img = img + np.array(lin(hexc("#FFD89A"))) * glow * iris

    # crisp specular catchlights
    for cx, cy, rx, ry in ((-0.26 + ix, 0.30, 0.16, 0.15), (0.24 + ix, -0.24, 0.07, 0.07)):
        h = disc(cx, cy, rx, ry, 0.08)[..., None]
        img = img * (1 - h) + np.ones(3) * h

    img = np.clip(img, 0, 1)
    srgb = np.where(img <= 0.0031308, img * 12.92, 1.055 * np.power(img, 1 / 2.4) - 0.055)
    rgba = np.concatenate([srgb, np.ones((size, size, 1))], axis=2).astype(np.float32)
    im = bpy.data.images.new(name, size, size, alpha=False)
    im.colorspace_settings.name = "sRGB"
    im.pixels.foreach_set(rgba.ravel())
    im.pack()
    return im


def front_uv(obj, center, half_w, half_h, rot_z=0.0):
    me = obj.data
    uv = me.uv_layers.new(name="UVMap")
    rz = Matrix.Rotation(-rot_z, 3, "Z")
    for loop in me.loops:
        p = rz @ (me.vertices[loop.vertex_index].co - Vector(center))
        uv.data[loop.index].uv = (0.5 + p.x / (2 * half_w), 0.5 + p.z / (2 * half_h))


# ======================================================================== shared standing bipedal sculpt

SPECS = {
    "cat": {
        "HZ": 1.26, "head": (0.50, 0.44, 0.44), "eye_x": 0.195, "eye_z_off": 0.01,
        "fur": "#242329", "cream": "#FAF7F2", "accent": "#18171C", "pink": "#F08A98", "paw": "#FAF7F2",
        "nose": "#F2798D", "mouth": "#2A1516", "tongue": "#EE788A", "lash": "#151418", "brow": "#3B3944",
        "iris_in": "#D6701A", "iris_out": "#5A2406", "whisker": "#FFFFFF",
        "nose_dz": 0.095, "nose_size": (0.048, 0.032, 0.034), "mouth_dz": 0.165, "mouth_w": 0.72,
        "icon": (1.30, 1.48), "art_z": 1.02,
    },
    "dog": {
        "HZ": 1.25, "head": (0.49, 0.45, 0.44), "eye_x": 0.20, "eye_z_off": 0.02,
        "fur": "#DC964A", "cream": "#FFF5E8", "accent": "#7A431E", "pink": "#F299A2", "paw": "#FFF5E8",
        "nose": "#2B1F1D", "mouth": "#3A1C1A", "tongue": "#F07A88", "lash": "#3D2212", "brow": "#6B3818",
        "iris_in": "#D4842E", "iris_out": "#4B260A", "whisker": None,
        "nose_dz": 0.075, "nose_size": (0.078, 0.052, 0.052), "mouth_dz": 0.175, "mouth_w": 0.95,
        "icon": (1.28, 1.50), "art_z": 1.0,
    },
    "bunny": {
        "HZ": 1.24, "head": (0.48, 0.44, 0.45), "eye_x": 0.195, "eye_z_off": 0.01,
        "fur": "#F3C3D1", "cream": "#FFF9F6", "accent": "#E485A4", "pink": "#EE8AA8", "paw": "#FFF9F6",
        "nose": "#E86D8E", "mouth": "#5E2634", "tongue": "#F07A96", "lash": "#5A3342", "brow": "#C46D8A",
        "iris_in": "#B67CE0", "iris_out": "#4E2A8A", "whisker": "#FFFFFF",
        "nose_dz": 0.095, "nose_size": (0.044, 0.030, 0.032), "mouth_dz": 0.165, "mouth_w": 0.70,
        "icon": (1.36, 1.78), "art_z": 1.15,
    },
    "mouse": {
        "HZ": 1.25, "head": (0.48, 0.44, 0.43), "eye_x": 0.195, "eye_z_off": 0.01,
        "fur": "#98A0BA", "cream": "#F8F6FC", "accent": "#6E7692", "pink": "#F29BB0", "paw": "#F8D5DF",
        "nose": "#EC7B98", "mouth": "#3E2430", "tongue": "#F07A96", "lash": "#383D54", "brow": "#545B78",
        "iris_in": "#4EA6EB", "iris_out": "#1F3F88", "whisker": "#E6E8F0",
        "nose_dz": 0.085, "nose_size": (0.046, 0.040, 0.038), "mouth_dz": 0.165, "mouth_w": 0.70,
        "icon": (1.36, 1.58), "art_z": 1.04,
    },
}


def build_character(cid):
    spec = SPECS[cid]
    pal = {k: lin(hexc(v)) for k, v in spec.items() if isinstance(v, str) and v.startswith("#")}
    F, C, A, P, PAW = pal["fur"], pal["cream"], pal["accent"], pal["pink"], pal["paw"]
    HZ = spec["HZ"]
    hx, hy, hzr = spec["head"]

    # ---------------- standing bipedal body (matching the reference proportions)
    sc = Sculpt("Body", resolution=0.017)

    # torso & belly (smooth standing pear-pill)
    sc.ell((0, 0.01, 0.42), (0.29, 0.25, 0.25))              # belly / hips
    sc.ell((0, 0.0, 0.65), (0.24, 0.22, 0.21))               # upper chest / shoulders
    sc.capsule((0, -0.01, 0.70), (0, -0.02, 0.90), 0.165)    # smooth neck

    # head, cheeks, muzzle
    sc.ell((0, -0.02, HZ), (hx, hy, hzr))
    for s in (-1, 1):
        sc.ell((0.28 * s, -0.10, HZ - 0.12), (0.19, 0.18, 0.15))   # soft lower cheeks
    sc.ell((0, -0.32, HZ - 0.12), (0.20, 0.15, 0.115))             # muzzle cushion
    sc.ell((0, -0.30, HZ - 0.21), (0.12, 0.11, 0.075))             # chin

    if cid == "dog":
        sc.ell((0, -0.39, HZ - 0.13), (0.17, 0.17, 0.12))          # fuller puppy snout
        for s in (-1, 1):
            sc.ell((0.07 * s, -0.46, HZ - 0.16), (0.088, 0.085, 0.072))
    elif cid == "mouse":
        sc.ell((0, -0.37, HZ - 0.11), (0.15, 0.18, 0.11))          # cute mouse snout
        for s in (-1, 1):
            sc.ell((0.055 * s, -0.44, HZ - 0.14), (0.072, 0.072, 0.065))
    else:
        for s in (-1, 1):
            sc.ell((0.072 * s, -0.39, HZ - 0.14), (0.092, 0.085, 0.075))

    # standing arms hanging naturally at the sides + mitten paws with thumb puff
    for s in (-1, 1):
        sc.capsule((0.19 * s, 0.0, 0.67), (0.31 * s, -0.03, 0.37), 0.078)
        sc.ell((0.32 * s, -0.04, 0.33), (0.078, 0.084, 0.082))     # paw
        sc.ell((0.255 * s, -0.08, 0.35), (0.042, 0.045, 0.042))    # thumb

        # two distinct sturdy standing legs + rounded feet + 3 toe puffs
        sc.capsule((0.14 * s, 0.01, 0.31), (0.14 * s, -0.01, 0.08), 0.10)
        sc.ell((0.14 * s, -0.07, 0.056), (0.10, 0.135, 0.056))
        for tx in (-0.046, 0.0, 0.046):
            sc.ell((0.14 * s + tx, -0.185, 0.044), (0.034, 0.042, 0.036))

    body = sc.to_mesh(22000)
    body.name = "Body"

    # facial landmarks measured directly on sculpted surface
    eye_z = HZ + spec["eye_z_off"]
    eye_x = spec["eye_x"]
    eye_rot = 0.12
    ey, _ = surface_y(body, eye_x, eye_z, -0.42)
    ER = (0.122, 0.132, 0.134)
    eye_c = Vector((eye_x, ey + ER[1] - 0.072, eye_z))
    nose_z = HZ - spec["nose_dz"]
    ny, _ = surface_y(body, 0.0, nose_z, -0.48)
    mouth_z = HZ - spec["mouth_dz"]
    my, _ = surface_y(body, 0.0, mouth_z, -0.47)

    # ---------------- fur markings
    def body_color(p, i):
        x, y, z = p
        ax = abs(x)
        # white belly oval on front torso
        belly = ss(1.0, 0.72, (x / 0.185) ** 2 + ((z - 0.47) / 0.26) ** 2) * ss(-0.04, -0.14, y)

        # muzzle / cheeks white patch
        if cid == "cat":
            # tuxedo cat: crisp white muzzle + cheeks + forehead blaze (just like reference)
            muzzle_low = ss(1.0, 0.74, (x / 0.31) ** 2 + ((z - (HZ - 0.175)) / 0.135) ** 2) * ss(-0.06, -0.18, y)
            # taper blaze up the nose bridge between the eyes
            bw = 0.068 * (1.0 - 0.45 * ss(HZ - 0.05, HZ + 0.30, z))
            blaze = ss(bw, bw * 0.45, ax) * ss(HZ - 0.14, HZ - 0.04, z) * ss(HZ + 0.34, HZ + 0.24, z) * ss(-0.18, -0.28, y)
            muzzle = max(muzzle_low, blaze)
        elif cid == "dog":
            muzzle_low = ss(1.0, 0.68, (x / 0.24) ** 2 + ((y + 0.42) / 0.20) ** 2 + ((z - (HZ - 0.16)) / 0.14) ** 2)
            blaze = ss(0.062, 0.032, ax) * ss(HZ - 0.10, HZ, z) * ss(HZ + 0.35, HZ + 0.24, z) * ss(-0.18, -0.28, y)
            muzzle = max(muzzle_low, blaze)
        else:
            mw = 0.23 if cid == "bunny" else 0.20
            muzzle = ss(1.0, 0.65, (x / mw) ** 2 + ((y + 0.40) / 0.18) ** 2 + ((z - (HZ - 0.14)) / 0.12) ** 2)

        # white mittens on arms + white hind feet
        arm_paw = ss(0.41, 0.37, z) * ss(0.22, 0.27, ax) * ss(0.25, 0.30, z)
        foot_paw = ss(0.125, 0.095, z)

        c = mix(F, C, max(belly, muzzle))
        c = mix(c, PAW, max(arm_paw, foot_paw))

        if cid == "dog":
            d_patch = (Vector((x, y, z)) - Vector((eye_x, ey + 0.03, eye_z + 0.02))).length
            c = mix(c, A, ss(0.18, 0.13, d_patch) * (1.0 - muzzle))
            back = ss(0.08, 0.20, y) * ss(0.32, 0.45, z) * ss(0.75, 0.65, z) * (1.0 - ss(0.18, 0.28, ax))
            c = mix(c, A, back * 0.85)
        elif cid == "mouse":
            c = mix(c, A, ss(HZ + 0.20, HZ + 0.38, z) * ss(-0.08, 0.12, y) * 0.45)

        if cid in ("bunny", "mouse"):
            for s in (-1, 1):
                d = (Vector((x, y, z)) - Vector((0.32 * s, ey + 0.02, HZ - 0.11))).length
                c = mix(c, P, 0.45 * ss(0.10, 0.03, d))
        return c

    set_colors(body, body_color)

    # ---------------- body skinning weights
    def body_weights(p, i):
        x, y, z = p
        head = ss(0.78, 0.96, z)
        w = {"head": head}
        rest = 1.0 - head
        arm = 0.0
        if abs(x) > 0.22 and 0.24 < z < 0.78:
            s = 1 if x > 0 else -1
            a = Vector((0.19 * s, 0.0, 0.67))
            b = Vector((0.32 * s, -0.04, 0.33))
            q = Vector(p)
            t = max(0.0, min(1.0, (q - a).dot(b - a) / (b - a).length_squared))
            d = (q - (a + (b - a) * t)).length
            arm = ss(0.115, 0.075, d) * ss(0.23, 0.28, abs(x)) * rest
            w["arm_L" if s > 0 else "arm_R"] = arm
        rest -= arm
        spine = ss(0.42, 0.72, z) * rest
        w["spine"] = spine
        w["hips"] = rest - spine
        return w

    set_weights(body, body_weights)

    # ---------------- ears
    ears = []
    ear_tips = {}
    for s, side in ((1, "L"), (-1, "R")):
        if cid == "mouse":
            R, T = 0.28, 0.055
            ear = ellipsoid("Ear_" + side, (0, 0, 0), (R, T, R * 0.96))
            rot = Matrix.Rotation(0.28 * s, 3, "Z") @ Matrix.Rotation(-0.10, 3, "X") @ Matrix.Rotation(0.38 * s, 3, "Y")
            cen = Vector((0.40 * s, 0.04, HZ + 0.34))
            ear.matrix_world = Matrix.Translation(cen) @ rot.to_4x4()
            apply_all(ear)
            base = cen + rot @ Vector((-0.10 * s, 0, -0.20))
            ear_tips[side] = (base, cen + rot @ Vector((0.05 * s, 0, R)))

            def ear_col(p, i, cen=cen, rot=rot, R=R):
                lp = rot.inverted() @ (p - cen)
                inner = ss(0.004, -0.018, lp.y) * ss(0.76, 0.62, math.hypot(lp.x, lp.z) / R)
                return mix(F, P, inner)

            def ear_w(p, i, cen=cen, rot=rot, side=side, s=s):
                lp = rot.inverted() @ (p - cen)
                e = ss(-0.22, -0.04, lp.z + lp.x * 0.3 * s)
                return {"ear_" + side: e, "head": 1.0 - e}
        elif cid == "dog":
            EH = 0.50
            prof = lambda t: math.sin(math.pi * (0.12 + 0.88 * t)) ** 0.55 * (0.65 + 0.35 * t)
            ear = ear_mesh("Ear_" + side, 0.065, 0.165, EH, lean=0.0, profile=prof)
            base = Vector((0.44 * s, -0.02, HZ + 0.26))
            ear.rotation_euler = (0.0, s * math.radians(150), 0.0)
            ear.location = base
            bpy.context.view_layer.update()
            ear_tips[side] = (base.copy(), ear.matrix_world @ Vector((0, 0, EH)))

            def ear_col(p, i, ear=ear, EH=EH):
                local = ear.matrix_world.inverted() @ p
                t = max(0.0, min(1.0, local.z / EH))
                return mix(A, mix(A, (0, 0, 0), 0.25), ss(0.7, 1.0, t))

            def ear_w(p, i, ear=ear, side=side, EH=EH):
                local = ear.matrix_world.inverted() @ p
                e = ss(-0.02, 0.3 * EH, local.z)
                return {"ear_" + side: e, "head": 1.0 - e}
        elif cid == "bunny":
            EH = 0.68
            prof = lambda t: math.sin(math.pi * (0.12 + 0.88 * t)) ** 0.5
            ear = ear_mesh("Ear_" + side, 0.12, 0.068, EH, lean=0.05, profile=prof, scoop=0.022)
            base = Vector((0.17 * s, 0.03, HZ + 0.35))
            ear.rotation_euler = (-0.10, 0.18 * s, 0.0)
            ear.location = base
            bpy.context.view_layer.update()
            ear_tips[side] = (base.copy(), ear.matrix_world @ Vector((0, 0, EH)))

            def ear_col(p, i, ear=ear, EH=EH, prof=prof):
                local = ear.matrix_world.inverted() @ p
                t = max(0.0, min(1.0, local.z / EH))
                inner = ss(0.008, -0.02, local.y + 0.05 * t * t) * ss(0.68, 0.42, abs(local.x) / max(0.02, 0.12 * prof(t))) \
                    * ss(0.06, 0.18, t) * ss(0.95, 0.80, t)
                return mix(F, P, inner)

            def ear_w(p, i, ear=ear, side=side, EH=EH):
                local = ear.matrix_world.inverted() @ p
                e = ss(-0.02, 0.28 * EH, local.z)
                return {"ear_" + side: e, "head": 1.0 - e}
        else:
            # cat: sculpted rounded triangular ears seated smoothly in the head
            EH = 0.37
            prof = lambda t: (1.0 - t * 0.85) ** 0.72
            ear = ear_mesh("Ear_" + side, 0.145, 0.095, EH, lean=0.035, profile=prof, scoop=0.028)
            base = Vector((0.24 * s, 0.0, HZ + 0.25))
            ear.rotation_euler = (0.04, 0.28 * s, -0.06 * s)
            ear.location = base
            bpy.context.view_layer.update()
            ear_tips[side] = (base.copy(), ear.matrix_world @ Vector((0, -0.04, EH)))

            def ear_col(p, i, ear=ear, EH=EH, prof=prof):
                local = ear.matrix_world.inverted() @ p
                t = max(0.0, min(1.0, local.z / EH))
                inner = ss(0.012, -0.022, local.y + 0.04 * t * t) * ss(0.64, 0.42, abs(local.x) / max(0.02, 0.145 * prof(t))) \
                    * ss(0.08, 0.22, t) * ss(0.88, 0.72, t)
                return mix(F, P, inner)

            def ear_w(p, i, ear=ear, side=side):
                local = ear.matrix_world.inverted() @ p
                e = ss(-0.02, 0.15, local.z)
                return {"ear_" + side: e, "head": 1.0 - e}

        set_colors(ear, ear_col)
        set_weights(ear, ear_w)
        apply_all(ear)
        ears.append(ear)

    # ---------------- tail
    tail_objs = []
    if cid == "bunny":
        tail = ellipsoid("Tail", (0, 0.34, 0.28), (0.12, 0.11, 0.12))
        set_colors(tail, lambda p, i: C)
        set_weights(tail, lambda p, i: {"tail_1": 1.0})
        tail_objs.append(tail)
        tail_c = [Vector((0, 0.25, 0.28)), Vector((0, 0.42, 0.30))]
    else:
        if cid == "cat":
            tail_pts = [(0.0, 0.22, 0.24), (-0.16, 0.36, 0.20), (-0.32, 0.42, 0.30), (-0.39, 0.36, 0.50), (-0.35, 0.28, 0.66)]
            r0, r1 = 0.072, 0.056
        elif cid == "dog":
            tail_pts = [(0.0, 0.24, 0.25), (0.0, 0.40, 0.28), (0.04, 0.50, 0.40), (0.07, 0.52, 0.54)]
            r0, r1 = 0.068, 0.048
        else:
            tail_pts = [(0.0, 0.24, 0.20), (0.10, 0.48, 0.13), (0.30, 0.62, 0.14), (0.48, 0.56, 0.30), (0.52, 0.42, 0.46)]
            r0, r1 = 0.036, 0.018
        tail, tvals = tube("Tail", tail_pts, r0, r1, rings=44, segs=18)

        def tail_col(p, i):
            t = tvals[i]
            if cid in ("cat", "dog"):
                return mix(F, C, ss(0.78, 0.86, t))
            return mix(P, mix(P, (1, 1, 1), 0.2), t)

        def tail_w(p, i):
            t = tvals[i] * 4.0
            w = {}
            for k in range(4):
                w["tail_%d" % (k + 1)] = max(0.0, 1.0 - abs(t - (k + 0.5)))
            if t < 0.5:
                w["hips"] = 0.5 - t
            return w

        set_colors(tail, tail_col)
        set_weights(tail, tail_w)
        tail_objs.append(tail)
        tail_c = catmull(tail_pts, 4)

    # ---------------- eyes, lids, eyebrows
    eye_img = eye_image("EyeTex", spec["iris_in"], spec["iris_out"])
    eye_objs, lid_objs, brow_objs = [], [], []
    eye_centers = {}
    for s, side in ((1, "L"), (-1, "R")):
        c = Vector((eye_c.x * s, eye_c.y, eye_c.z))
        eye_centers[side] = c
        rz = eye_rot * s
        eye = ellipsoid("Eye_" + side, c, ER, rot_z=rz)
        front_uv(eye, c, ER[0] * 1.04, ER[2] * 1.04, rz)
        set_weights(eye, lambda p, i, side=side: {"eye_" + side: 1.0})
        eye_objs.append(eye)
        for lid in ("up", "lo"):
            LR = tuple(r * (1.028 if lid == "up" else 1.020) for r in ER)
            sh = ellipsoid("Lid_%s_%s" % (lid, side), c, LR, front_half=True, rot_z=rz)

            def lid_col(p, i, c=c, rz=rz, lid=lid):
                local = Matrix.Rotation(-rz, 3, "Z") @ (p - c)
                if lid == "up":
                    lash = ss(-0.045, -0.010, local.y)
                    return mix(F, pal["lash"], lash)
                return F

            set_colors(sh, lid_col)
            set_weights(sh, lambda p, i, n="lid_%s_%s" % (lid, side): {n: 1.0})
            lid_objs.append(sh)

        # sculpted cute 3D curved eyebrows above each eye
        bz = eye_z + 0.165
        bx0, bx1, bx2 = (eye_x - 0.085) * s, eye_x * s, (eye_x + 0.085) * s
        by0, _ = surface_y(body, bx0, bz - 0.015, -0.40)
        by1, _ = surface_y(body, bx1, bz + 0.010, -0.40)
        by2, _ = surface_y(body, bx2, bz - 0.015, -0.40)
        bpts = [(bx0, by0 - 0.014, bz - 0.014), (bx1, by1 - 0.018, bz + 0.012), (bx2, by2 - 0.012, bz - 0.018)]
        brow, _ = tube("Brow_" + side, bpts, 0.014, 0.011, rings=16, segs=8, cap=True)
        set_colors(brow, lambda p, i: pal["brow"])
        set_weights(brow, lambda p, i: {"head": 1.0})
        brow_objs.append(brow)

    # ---------------- nose
    nx, nyy, nz = spec["nose_size"]
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=14, radius=1.0)
    for v in bm.verts:
        top = max(0.0, v.co.z)
        wide = (0.62 + 0.60 * top) if cid != "mouse" else 1.0
        v.co = Vector((v.co.x * nx * wide, v.co.y * nyy, v.co.z * nz))
    nose = mesh_from_bmesh("Nose", bm)
    nose.location = (0, ny - nyy * 0.35, nose_z)
    apply_all(nose)
    smooth(nose)
    set_colors(nose, lambda p, i: mix(pal["nose"], (1, 1, 1), 0.18 * ss(0.0, nz * 0.7, p.z - nose_z)))
    set_weights(nose, lambda p, i: {"head": 1.0})

    # ---------------- mouths (swapped at runtime)
    k = spec["mouth_w"]

    def mouth_line(name, pts):
        P3 = []
        for x, z in pts:
            y, _ = surface_y(body, x, z, my)
            P3.append((x, y - 0.005, z))
        ob, _ = tube(name, P3, 0.0075, 0.0075, rings=24, segs=8, cap=False)
        set_colors(ob, lambda p, i: pal["mouth"])
        return ob

    mouths = [
        # friendly gentle ":3" / soft upturned cat mouth
        mouth_line("Mouth_cat", [(-0.052 * k, mouth_z + 0.008), (-0.026 * k, mouth_z - 0.007), (0.0, mouth_z + 0.006),
                                 (0.026 * k, mouth_z - 0.007), (0.052 * k, mouth_z + 0.008)]),
        mouth_line("Mouth_sad", [(-0.060 * k, mouth_z - 0.022), (-0.030 * k, mouth_z - 0.004), (0.0, mouth_z + 0.002),
                                 (0.030 * k, mouth_z - 0.004), (0.060 * k, mouth_z - 0.022)]),
    ]

    def mouth_fill(name, half_w, half_h, cz, shape, tongue_v):
        ob = conform_disc(name, body, (0.0, cz), half_w, half_h, shape, offset=0.006)
        set_colors(ob, lambda p, i: mix(pal["mouth"], pal["tongue"], ss(tongue_v + 0.25, tongue_v - 0.1, (p.z - cz) / half_h)))
        return ob

    mouths.append(mouth_fill("Mouth_smile", 0.068 * k, 0.048 * k, mouth_z - 0.012,
                             lambda u, v: v <= 0.50 and (u * u + max(0.0, -v) ** 2) <= 1.0 and u * u <= 1.0 - max(0.0, v - 0.35) * 2, -0.35))
    mouths.append(mouth_fill("Mouth_open", 0.048 * k, 0.055 * k, mouth_z - 0.018, lambda u, v: u * u + v * v <= 1.0, -0.4))
    for m in mouths:
        set_weights(m, lambda p, i: {"head": 1.0})

    # ---------------- whiskers
    whiskers = []
    if spec["whisker"]:
        count = 3
        x0s = 0.12
        for s in (-1, 1):
            for k2 in range(count):
                dz = (k2 - 1) * 0.032
                x0 = x0s * s
                wz = HZ - 0.145
                y0, _ = surface_y(body, x0, wz + dz * 0.6, my)
                ln = 0.42
                pts = [(x0, y0 + 0.015, wz + dz * 0.5),
                       ((x0s + ln * 0.45) * s, y0 + 0.05, wz - 0.005 + dz * 1.1),
                       ((x0s + ln) * s, y0 + 0.13, wz - 0.025 + dz * 1.8)]
                w, _ = tube("Whisker", pts, 0.0055, 0.0022, rings=16, segs=6, cap=False)
                set_colors(w, lambda p, i: pal["whisker"])
                set_weights(w, lambda p, i: {"head": 1.0})
                whiskers.append(w)

    # ---------------- join fur parts (one draw call), keep mouths/eyes/nose separate
    activate(body)
    for o in ears + tail_objs + lid_objs + brow_objs + whiskers:
        o.select_set(True)
    bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    body.name = "Body"
    activate(eye_objs[0])
    eye_objs[1].select_set(True)
    bpy.ops.object.join()
    eyes = bpy.context.view_layer.objects.active
    eyes.name = "Eyes"

    body.data.materials.append(material("Fur", rough=0.88))
    eyes.data.materials.append(material("Eye", rough=0.05, coat=1.0, image=eye_img))
    gloss = material("Gloss", rough=0.24, coat=0.6)
    nose.data.materials.append(gloss)
    for m in mouths:
        m.data.materials.append(material("Mouth", rough=0.65, coat=0.0))

    # ---------------- armature (same bone names expected by Godot CharacterRig)
    bones = [
        ("root", (0, 0, 0), (0, 0, 0.15), None),
        ("hips", (0, 0.01, 0.25), (0, 0.01, 0.52), "root"),
        ("spine", (0, 0.0, 0.52), (0, -0.02, 0.80), "hips"),
        ("head", (0, -0.02, 0.80), (0, -0.02, 1.52), "spine"),
        ("ear_L", tuple(ear_tips["L"][0]), tuple(ear_tips["L"][1]), "head"),
        ("ear_R", tuple(ear_tips["R"][0]), tuple(ear_tips["R"][1]), "head"),
        ("arm_L", (0.19, 0.0, 0.67), (0.32, -0.04, 0.33), "spine"),
        ("arm_R", (-0.19, 0.0, 0.67), (-0.32, -0.04, 0.33), "spine"),
    ]
    for side in ("L", "R"):
        c = eye_centers[side]
        for nm in ("eye_", "lid_up_", "lid_lo_"):
            bones.append((nm + side, tuple(c), tuple(c + Vector((0, -0.2, 0))), "head"))
    prev = "hips"
    for kk in range(len(tail_c) - 1 if cid == "bunny" else 4):
        bones.append(("tail_%d" % (kk + 1), tuple(tail_c[kk]), tuple(tail_c[kk + 1]), prev))
        prev = "tail_%d" % (kk + 1)

    arm_data = bpy.data.armatures.new("Rig")
    rig = link(bpy.data.objects.new("Rig", arm_data))
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, h, t, parent in bones:
        b = arm_data.edit_bones.new(name)
        b.head, b.tail = Vector(h), Vector(t)
        b.roll = 0.0
        if parent:
            b.parent = arm_data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")

    meshes = [body, eyes, nose] + mouths
    for m in meshes:
        m.parent = rig
        mod = m.modifiers.new("Armature", "ARMATURE")
        mod.object = rig
    return rig, meshes, eye_centers


# ======================================================================== posing (Blender renders)

def pose_world(rig, bone, axis, angle):
    pb = rig.pose.bones[bone]
    local_axis = (pb.bone.matrix_local.to_3x3().inverted() @ Vector(axis)).normalized()
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = Matrix.Rotation(angle, 3, local_axis).to_quaternion() @ pb.rotation_quaternion


def open_eyes(rig, upper=0.06, lower=0.0):
    for side in ("L", "R"):
        pose_world(rig, "lid_up_" + side, (1, 0, 0), -math.pi * (1 - upper))
        pose_world(rig, "lid_lo_" + side, (1, 0, 0), math.pi * (1 - lower))


def show_mouth(meshes, name):
    for m in meshes:
        if m.name.startswith("Mouth_"):
            m.hide_render = m.name != name


# ======================================================================== render + export

def setup_scene():
    sc = bpy.context.scene
    world = bpy.data.worlds.new("World")
    sc.world = world
    try:
        world.use_nodes = True
    except Exception:
        pass
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (*lin(hexc("#FFF4E6")), 1)
    bg.inputs["Strength"].default_value = 0.65
    for name, kind, energy, color, rot, size in (
            ("Key", "AREA", 240.0, "#FFF5E8", (52, 0, -34), 3.4),
            ("Fill", "AREA", 110.0, "#FFE4CC", (68, 0, 46), 4.5),
            ("Rim", "AREA", 130.0, "#EAEFFF", (112, 0, 160), 2.6)):
        d = bpy.data.lights.new(name, kind)
        d.energy = energy
        d.color = lin(hexc(color))
        d.size = size
        o = link(bpy.data.objects.new(name, d))
        rx, ry, rz = (math.radians(a) for a in rot)
        o.rotation_euler = (rx, ry, rz)
        o.location = Matrix.Rotation(rz, 3, "Z") @ Matrix.Rotation(rx, 3, "X") @ Vector((0, 0, 6)) + Vector((0, 0, 1))
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "CYCLES"):
        try:
            sc.render.engine = engine
            break
        except Exception:
            continue
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    for vt in ("AgX", "Filmic", "Standard"):
        try:
            sc.view_settings.view_transform = vt
            break
        except Exception:
            continue
    for look_name in ("AgX - Medium High Contrast", "AgX - Punchy", "Medium High Contrast"):
        try:
            sc.view_settings.look = look_name
            break
        except Exception:
            continue
    cam_data = bpy.data.cameras.new("Cam")
    cam = link(bpy.data.objects.new("Cam", cam_data))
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
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["cat"]
    preview = "--preview" in args
    app_icon = "--appicon" in args
    cid = next((a for a in args if not a.startswith("--")), "cat")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    calibrate()
    rig, meshes, eyes = build_character(cid)
    spec = SPECS[cid]
    cam = setup_scene()
    open_eyes(rig, upper=0.14, lower=0.0)
    show_mouth(meshes, "Mouth_cat")
    bpy.context.view_layer.update()
    os.makedirs(PREVIEW, exist_ok=True)
    if preview:
        look(cam, (0, -6, 1.02), (0, 0, 1.02), ortho=2.3)
        render(os.path.join(PREVIEW, cid + "_front.png"), 640)
        look(cam, (2.6, -5.2, 1.8), (0.04, 0, 0.98), lens=60)
        render(os.path.join(PREVIEW, cid + "_34.png"), 640)
        look(cam, (6, 0.2, 1.0), (0, 0, 1.0), ortho=2.3)
        render(os.path.join(PREVIEW, cid + "_side.png"), 640)
        return
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(ART, exist_ok=True)
    body = next(m for m in meshes if m.name == "Body")
    grp = body.vertex_groups.new(name="portrait")
    tail_groups = {body.vertex_groups[n].index for n in ("tail_1", "tail_2", "tail_3", "tail_4") if n in body.vertex_groups}
    ear_groups = {body.vertex_groups[n].index for n in ("ear_L", "ear_R") if n in body.vertex_groups}
    hz = spec["HZ"]
    keep = [v.index for v in body.data.vertices
            if (v.co.z > hz - 0.04 or (v.co.x / 0.65) ** 2 + ((v.co.z - hz) / 0.34) ** 2 < 1.0
                or any(g.group in ear_groups and g.weight > 0.05 for g in v.groups))
            and not any(g.group in tail_groups and g.weight > 0.05 for g in v.groups)]
    grp.add(keep, 1.0, "REPLACE")
    mask = body.modifiers.new("PortraitMask", "MASK")
    mask.vertex_group = "portrait"
    iz, io = spec["icon"]
    look(cam, (0, -6, iz + 0.06), (0, 0, iz), ortho=io)
    bpy.context.scene.view_settings.exposure = 0.35
    if app_icon:
        render(os.path.join(ART, cid + "_head.png"), 1024)
        return
    render(os.path.join(OUT, cid + "_icon.png"), 384)
    bpy.context.scene.view_settings.exposure = 0.0
    body.modifiers.remove(mask)
    body.vertex_groups.remove(grp)
    az = spec["art_z"]
    look(cam, (2.5, -5.4, 2.0 + az - 1.0), (0.04, 0, az), lens=55 if az < 1.1 else 50)
    render(os.path.join(ART, cid + "_full.png"), 1024)
    for pb in rig.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
    for m in meshes:
        m.hide_render = False
    activate(rig)
    for m in meshes:
        m.select_set(True)
    kw = dict(filepath=os.path.join(OUT, cid + ".glb"), export_format="GLB", use_selection=True,
              export_cameras=False, export_lights=False, export_skins=True, export_animations=False)
    for extra in ({"export_vertex_color": "ACTIVE"}, {"export_colors": True}, {}):
        try:
            bpy.ops.export_scene.gltf(**kw, **extra)
            break
        except TypeError:
            continue
    print("Exported", cid)


main()
