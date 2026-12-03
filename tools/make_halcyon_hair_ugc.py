"""
Halcyon's hair, UGC-accessory style (run inside Blender: exec(open(path).read())).

Halcyon, the Lighthouse Warden (the Premium Battle Pass's Lv.30 Vanguard): short, wind-swept
ash-blond hair, swept back from the brow and blown a little to his right as if by a sea wind,
a few loose strands falling on the forehead, short sideburns, and a tapered nape. No reference
image: built from the approved design brief. Derived from tools/make_morrigan_hair_ugc.py.

Same construction as tools/make_jenna_hair_ugc.py: thin ribbon locks with a centre ridge and
needle tips over a full scalp cap, built in Roblox head space on a 1.2-stud reference head.
Exports FBX + JSON to assets/hair (see docs/hero-art-pipeline.md 4.4).
"""

import bpy, bmesh, math, random, os, json
from mathutils import Vector

OUT_DIR = os.path.join(os.getcwd(), "assets", "hair")
NAME = "HalcyonHair"
rng = random.Random(731)

for ob in list(bpy.data.objects):
    if ob.name.startswith(NAME) or ob.name == "Cube":
        bpy.data.objects.remove(ob, do_unlink=True)
for ob in bpy.data.objects:
    if ob.name.endswith("Hair") and ob.name != NAME:
        ob.hide_set(True)

# Reference head (the in-game rounded head, authored size 1.2).
if not bpy.data.objects.get("RefHead"):
    bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=0.6, depth=1.2, location=(0, 0, 0))
    head = bpy.context.active_object
    head.name = "RefHead"
    bev = head.modifiers.new("Bevel", "BEVEL"); bev.width = 0.18; bev.segments = 5
    skin = bpy.data.materials.new("RefSkin"); skin.diffuse_color = (0.95, 0.8, 0.7, 1)
    head.data.materials.append(skin)
    bpy.ops.object.shade_smooth()

def B(p):
    return Vector((p[0], -p[2], p[1]))

# Scalp shell: an ellipsoid on top, a straight cylinder below its equator.
CX, CY, CZ = 0.0, 0.16, 0.04
RX, RY, RZ = 0.7, 0.76, 0.71

def shell(theta, y, off=0.0):
    """Point on the scalp at azimuth theta (0 = front, +90 deg = her right, +X) and height y."""
    k = 1.0 if y <= CY else math.sqrt(max(0.0, 1 - ((y - CY) / RY) ** 2))
    k = max(k, 0.06)
    x = (RX + off) * k * math.sin(theta)
    z = CZ - (RZ + off) * k * math.cos(theta)
    yy = min(y, CY + RY + off)
    return Vector((CX + x, yy + (off * 0.6 if y > CY else 0), z))

def out_normal(p):
    axis = Vector((CX, min(p.y, CY), CZ))
    n = p - axis
    return n.normalized() if n.length > 1e-5 else Vector((0, 1, 0))

bm = bmesh.new()

# --- Scalp cap: full coverage under the locks ---------------------------------------------
def cap():
    rings, segs = 22, 44
    verts = {}
    for i in range(rings + 1):
        y = CY + RY - (RY + 0.95) * i / rings  # top down to well below the equator
        for j in range(segs):
            th = 2 * math.pi * j / segs
            front = math.cos(th) > 0.55
            limit = 0.3 if front else (-0.12 if math.cos(th) > -0.2 else -0.3)
            if y < limit:
                continue
            verts[(i, j)] = bm.verts.new(B(shell(th, y, -0.01)))
    for i in range(rings):
        for j in range(segs):
            q = [(i, j), (i, (j + 1) % segs), (i + 1, (j + 1) % segs), (i + 1, j)]
            if all(k in verts for k in q):
                bm.faces.new([verts[k] for k in q])
cap()

# --- Ribbon lock ---------------------------------------------------------------------------
# Thin plate with a raised centre ridge (the UGC strand look); narrow root, needle tip.
PROFILE = [(1.0, 0.0), (0.55, 0.42), (0.0, 0.8), (-0.55, 0.42), (-1.0, 0.0), (0.0, -0.35)]

def smooth_path(pts, n):
    """Catmull-Rom resample of control points into n+1 points."""
    P = [Vector(p) for p in pts]
    P = [P[0] + (P[0] - P[1])] + P + [P[-1] + (P[-1] - P[-2])]
    out = []
    seg = len(P) - 3
    for s in range(n + 1):
        u = s / n * seg
        i = min(int(u), seg - 1)
        t = u - i
        p0, p1, p2, p3 = P[i], P[i + 1], P[i + 2], P[i + 3]
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    return out

def ribbon(ctrl, width, thick=0.035, segs=16, tip=2.2, root=0.55, end_tie=False, twist=0.0):
    pts = smooth_path(ctrl, segs)
    rings = []
    for s, p in enumerate(pts):
        t = s / segs
        a = pts[max(0, s - 1)]; b = pts[min(segs, s + 1)]
        tan = (b - a).normalized()
        nrm = out_normal(p)
        side = tan.cross(nrm)
        if side.length < 1e-5:
            side = tan.cross(Vector((0, 0, 1)))
        side.normalize()
        nrm = side.cross(tan).normalized()
        ang = twist * t
        side, nrm = side * math.cos(ang) + nrm * math.sin(ang), nrm * math.cos(ang) - side * math.sin(ang)
        grow = root + (1 - root) * min(1.0, t / 0.18)
        if end_tie:
            shape = grow * (1 - 0.75 * t ** 2)  # gathers into the tie instead of a point
        else:
            shape = grow * (1 - t ** tip) * (1 + 0.15 * math.sin(math.pi * t))
        w = width * shape + 0.004
        h = thick * (0.5 + 0.5 * shape) + 0.003
        rings.append([bm.verts.new(B(p + side * (sx * w) + nrm * (ny * h))) for sx, ny in PROFILE])
    n = len(PROFILE)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new([r0[k], r0[(k + 1) % n], r1[(k + 1) % n], r1[k]])
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])

def jitter(v, a=0.03):
    return Vector(v) + Vector((rng.uniform(-a, a), rng.uniform(-a, a), rng.uniform(-a, a)))


CROWN = Vector((0.0, CY + RY + 0.02, 0.18))
WIND = 0.08  # how far the ends drift to his right (+X): the sea wind

# 1. Swept-back top: wide locks from the front hairline up over the head and down the back, lying
# close to the scalp, every end drifting a little with the wind.
for k, th_deg in enumerate(range(-60, 61, 15)):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    back = math.pi - th * 0.7
    pts = [shell(th, 0.32, 0.0), shell(th * 0.95, 0.5, 0.045), shell(th * 0.9, 0.74, 0.06),
           Vector((math.sin(th) * 0.38, CY + RY + 0.07, 0.02)),
           shell(back, 0.74, 0.08) + Vector((WIND * 0.6, 0.03, 0)),
           shell(back, 0.42 + rng.uniform(-0.04, 0.04), 0.1) + Vector((WIND, 0, 0.03))]
    ribbon([jitter(p, 0.008) for p in pts], 0.22, 0.04, segs=22, tip=2.6, root=0.45, twist=rng.uniform(-0.2, 0.2))

# 2. Crown volume: short locks over the back of the crown that lift a little at their ends.
for k in range(5):
    a = math.radians(-40 + k * 20)
    pts = [CROWN + Vector((math.sin(a) * 0.1, 0.0, -0.1)), shell(math.pi - a, 0.82, 0.1) + Vector((WIND * 0.5, 0.04, 0)),
           shell(math.pi - a * 1.2, 0.6, 0.16) + Vector((WIND, 0.02, 0.04))]
    ribbon(pts, 0.18, 0.036, segs=12, tip=2.5, twist=rng.uniform(-0.3, 0.3))

# 3. Sides swept back from the temples over the ears, and short sideburns to mid-ear.
for side in (-1, 1):
    for d, y0 in [(64, 0.36), (82, 0.3), (100, 0.24)]:
        th = math.radians(d) * side
        pts = [shell(th, y0, 0.03), shell(th + math.radians(28) * side, y0 + 0.08, 0.045),
               shell(th + math.radians(56) * side, y0 + 0.1, 0.055), shell(math.radians(150) * side, y0 + 0.04, 0.07)]
        ribbon([jitter(p, 0.01) for p in pts], 0.18, 0.034, segs=14, tip=2.5, root=0.35)
    pts = [shell(math.radians(74) * side, 0.32, 0.02), shell(math.radians(72) * side, 0.12, 0.022), shell(math.radians(70) * side, -0.06, 0.025)]
    ribbon(pts, 0.11, 0.028, segs=10, tip=1.8, root=1.0)  # sideburn

# 4. Back: two overlapping layers of locks down the back of the head into a short, tapered nape.
for layer, (n, depth, span) in enumerate([(9, 0.075, 64), (8, 0.06, 56)]):
    for k in range(n):
        off = -span + k * (2 * span / (n - 1))
        th = math.pi + math.radians(off)
        end = -0.12 - 0.06 * math.cos(math.radians(off)) - 0.05 * layer + rng.uniform(-0.025, 0.025)
        pts = [shell(th, 0.66, depth + 0.005), shell(th, 0.3, depth), shell(th * 0.98 + math.pi * 0.02, end, depth - 0.02)]
        ribbon([jitter(p, 0.006) for p in pts], 0.24, 0.034, segs=12, tip=1.6, twist=rng.uniform(-0.12, 0.12))

# 5. Three loose strands falling on the forehead, close to the brow, blown a little to his right.
for x, ty in [(-0.15, 0.27), (0.03, 0.2), (0.17, 0.3)]:
    pts = [shell(x * 2, 0.52, 0.06), shell(x * 1.7, 0.38, 0.05), Vector((x * 1.5 + 0.05, ty, -0.69))]
    ribbon(pts, 0.085, 0.024, segs=10, tip=1.6)

bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
me = bpy.data.meshes.new(NAME)
bm.to_mesh(me); bm.free()
for p in me.polygons:
    p.use_smooth = True
hair = bpy.data.objects.new(NAME, me)
bpy.context.collection.objects.link(hair)

mat = bpy.data.materials.get("HalcyonHairAsh") or bpy.data.materials.new("HalcyonHairAsh")
mat.use_nodes = True
bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
if bsdf:
    bsdf.inputs[0].default_value = (0.78, 0.71, 0.55, 1)
    bsdf.inputs["Roughness"].default_value = 0.35
mat.diffuse_color = (0.78, 0.71, 0.55, 1)
me.materials.append(mat)

tris = sum(len(p.vertices) - 2 for p in me.polygons)
print("HalcyonHair tris", tris)
