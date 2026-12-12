"""Shared helpers for the roster-expansion hair generators (tools/make_<hero>_hair_ugc.py).

The same construction as tools/make_caspian_hair_ugc.py and tools/make_nyx_hair_ugc.py, gathered in
one place so the eleven roster heroes (docs/hero-roster-expansion-concept.md) share it: a scalp
cap, a grooved `curtain` base sheet, thick rounded `clump` locks, thin `ribbon` strands, a
`braid`, and strand UVs (V from the root at the top to the tip at the bottom, U across each lock,
a random slice per lock), so a strand texture from assets/hair/make_roster_hair_textures.py follows
every lock. Roblox head space (Y up, -Z front, +X the hero's right) on a 1.2-stud reference head;
B(p) converts to Blender.

A generator runs this file into its own globals, then builds its locks and calls finish():

    exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
    begin("BramHair", seed=4101)
    curtain(...); clump(...); ...
    finish("bram", (0.42, 0.27, 0.16))

Run the generators with .claude/skills/hero-creation/scripts/run_hair_headless.py from the repo root.
"""

import bpy, bmesh, math, os, random
from mathutils import Vector

OUT_DIR = os.path.join(os.getcwd(), "assets", "hair")

CX, CY, CZ = 0.0, 0.16, 0.04
RX, RY, RZ = 0.7, 0.76, 0.71
PROFILE = [(1.0, 0.0), (0.72, 0.6), (0.0, 0.95), (-0.72, 0.6), (-1.0, 0.0), (-0.62, -0.32), (0.0, -0.42), (0.62, -0.32)]
PROFILE_U = [1.0, 0.86, 0.5, 0.14, 0.0, 0.19, 0.5, 0.81]

K = {}  # the hair being built: bm, rng, uv_rng, VERT_UV, NAME


def begin(name, seed):
    for ob in list(bpy.data.objects):
        if ob.name == name or ob.name == "Cube":
            bpy.data.objects.remove(ob, do_unlink=True)
    if not bpy.data.objects.get("RefHead"):
        bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=0.6, depth=1.2, location=(0, 0, 0))
        head = bpy.context.active_object
        head.name = "RefHead"
        bev = head.modifiers.new("Bevel", "BEVEL"); bev.width = 0.18; bev.segments = 5
        skin = bpy.data.materials.new("RefSkin"); skin.diffuse_color = (0.95, 0.8, 0.7, 1)
        head.data.materials.append(skin)
        bpy.ops.object.shade_smooth()
    K.update(bm=bmesh.new(), rng=random.Random(seed), uv_rng=random.Random(seed + 77), VERT_UV={}, NAME=name)
    return K["rng"]


def B(p):
    return Vector((p[0], -p[2], p[1]))


def shell(theta, y, off=0.0):
    """Point on the scalp at azimuth theta (0 = front, +90 deg = the hero's right, +X) and height y."""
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


def jitter(v, a=0.03):
    rng = K["rng"]
    return Vector(v) + Vector((rng.uniform(-a, a), rng.uniform(-a, a), rng.uniform(-a, a)))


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


def cap(front=0.3, side=-0.12, back=-0.3):
    """Scalp cap under the locks: down to `front` at the brow, `side` at the temples, `back` at the nape."""
    bm, uv = K["bm"], K["VERT_UV"]
    rings, segs = 22, 44
    verts = {}
    for i in range(rings + 1):
        y = CY + RY - (RY + 0.95) * i / rings
        for j in range(segs):
            th = 2 * math.pi * j / segs
            c = math.cos(th)
            limit = front if c > 0.55 else (side if c > -0.2 else back)
            if y < limit:
                continue
            v = bm.verts.new(B(shell(th, y, -0.01)))
            uv[v] = (0.5 + 0.45 * abs(((j / segs) * 8) % 2 - 1) * 0.5, 0.97)
            verts[(i, j)] = v
    for i in range(rings):
        for j in range(segs):
            q = [(i, j), (i, (j + 1) % segs), (i + 1, (j + 1) % segs), (i + 1, j)]
            if all(k in verts for k in q):
                bm.faces.new([verts[k] for k in q])


def ribbon(ctrl, width, thick=0.035, segs=16, tip=2.5, root=0.6, end_tie=False, twist=0.0, u_band=None, blunt=False):
    bm, uv = K["bm"], K["VERT_UV"]
    pts = smooth_path(ctrl, segs)
    u_lo = K["uv_rng"].uniform(*(u_band or (0.02, 0.5)))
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
            shape = grow * (1 - 0.7 * t ** 2)
        elif blunt:
            shape = grow * (1 - 0.5 * t ** 4) * (1 + 0.1 * math.sin(math.pi * t))  # a soft, rounded cut
        else:
            shape = grow * (1 - t ** tip) * (1 + 0.15 * math.sin(math.pi * t))
        w = width * shape + 0.004
        h = thick * (0.5 + 0.5 * shape) + 0.003
        ring = [bm.verts.new(B(p + side * (sx * w) + nrm * (ny * h))) for sx, ny in PROFILE]
        for k, vert in enumerate(ring):
            uv[vert] = (u_lo + 0.46 * PROFILE_U[k], 0.98 - 0.96 * t)
        rings.append(ring)
    n = len(PROFILE)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new([r0[k], r0[(k + 1) % n], r1[(k + 1) % n], r1[k]])
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


def clump(pts, width, thick=0.06, segs=14, tip=3.0, twist=0.0, root=0.75, inner=False, blunt=False):
    """One UGC-style clump: thick and rounded, keeping its width most of the way to a soft point.
    inner=True uses the darker half of the texture (under-layers)."""
    ribbon([jitter(p, 0.004) for p in pts], width, thick, segs=segs, tip=tip, root=root, twist=twist,
           u_band=(0.52, 0.54) if inner else None, blunt=blunt)


def strand(pts, width, thick=0.03, segs=12, tip=2.0, root=0.9):
    """A thin loose strand (ahoge, flyaway)."""
    ribbon(pts, width, thick, segs=segs, tip=tip, root=root)


def curtain(th0, th1, y_top, y_end, off_top, off_bot, thick=0.045, nth=72, ny=12, grooves=17, depth=0.014):
    """A grooved sheet of hair over the scalp between azimuths th0..th1, from y_top down to
    y_end(theta), standing off the head from off_top to off_bot (the base under the clumps)."""
    bm, uv = K["bm"], K["VERT_UV"]
    outer, inner = [], []
    for i in range(nth + 1):
        u = i / nth
        th = th0 + (th1 - th0) * u
        groove = depth * abs(math.sin(math.pi * grooves * u))
        col_o, col_i = [], []
        for j in range(ny + 1):
            v = j / ny
            y = y_top + (y_end(th) - y_top) * v
            off = off_top + (off_bot - off_top) * v
            vo = bm.verts.new(B(shell(th, y, off + groove)))
            vi = bm.verts.new(B(shell(th, y, off - thick)))
            c = (0.52 + 0.46 * abs((u * 6) % 2 - 1), 0.98 - 0.6 * v)
            uv[vo] = c
            uv[vi] = c
            col_o.append(vo); col_i.append(vi)
        outer.append(col_o); inner.append(col_i)
    for i in range(nth):
        for j in range(ny):
            bm.faces.new([outer[i][j], outer[i + 1][j], outer[i + 1][j + 1], outer[i][j + 1]])
            bm.faces.new([inner[i][j + 1], inner[i + 1][j + 1], inner[i + 1][j], inner[i][j]])
    for i in range(nth):
        bm.faces.new([outer[i][0], inner[i][0], inner[i + 1][0], outer[i + 1][0]])
        bm.faces.new([outer[i + 1][ny], inner[i + 1][ny], inner[i][ny], outer[i][ny]])
    for j in range(ny):
        bm.faces.new([outer[0][j + 1], inner[0][j + 1], inner[0][j], outer[0][j]])
        bm.faces.new([outer[nth][j], inner[nth][j], inner[nth][j + 1], outer[nth][j + 1]])


def crown(dy=-0.01, dz=0.02, r=0.1):
    """A small flattened dome at the crown, closing the top where the locks meet."""
    bm = K["bm"]
    dome = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=8, radius=r)
    for v in dome["verts"]:
        v.co = B(Vector((v.co.x * 1.4, v.co.z * 0.5, v.co.y * 1.4)) + shell(0, CY + RY, 0.0) + Vector((0, dy, dz)))


def braid(points, width=0.075, plaits=9, segs=10):
    """A three-strand braid along `points` (a Catmull-Rom path): alternating plump plaits that
    cross the centre line, narrowing toward the end. Returns the end point (for a tie)."""
    path = smooth_path(points, plaits * 4)
    n = len(path) - 1
    for k in range(plaits):
        t0, t1 = k / plaits, (k + 1.15) / plaits
        a, b = path[int(t0 * n)], path[min(n, int(t1 * n))]
        tan = (b - a).normalized()
        side = tan.cross(out_normal(a))
        if side.length < 1e-5:
            side = tan.cross(Vector((0, 0, 1)))
        side.normalize()
        sgn = 1 if k % 2 == 0 else -1
        w = width * (1 - 0.35 * t0)
        mid = (a + b) / 2
        ribbon([a + side * (sgn * w * 0.55), mid + side * (-sgn * w * 0.1), b - side * (sgn * w * 0.5)],
               w * 0.95, w * 0.85, segs=segs, tip=1.4, root=0.8)
    return path[-1]


def _ease(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def hem(front, side, back, front_deg=60, side_deg=100):
    """A curtain's y_end(theta): `front` within front_deg of the front, easing to `side` at
    side_deg and to `back` at the back."""
    def f(th):
        a = abs(math.degrees(math.atan2(math.sin(th), math.cos(th))))
        if a <= front_deg:
            return front
        if a <= side_deg:
            return front + (side - front) * _ease((a - front_deg) / (side_deg - front_deg))
        return side + (back - side) * _ease((a - side_deg) / (180 - side_deg))
    return f


def long_back(count=9, span=70, length=-1.85, z_back=0.5, width=0.17, thick=0.07, centre_longer=0.12, wave=0.0):
    """Long hair falling down the back: `count` clumps from the back of the head (azimuths
    180 +- span) draping over the backs of the shoulders to `length`, plus an inner layer
    between them so no gap shows. `wave` adds a gentle S-curve."""
    rng = K["rng"]
    for layer in (1, 0):
        n = count - layer
        for i in range(n):
            f = ((i + 0.5 * layer) / (count - 1)) * 2 - 1
            th = math.pi + math.radians(span) * f
            end = length - centre_longer * (1 - f * f) + rng.uniform(-0.05, 0.05)
            zb = z_back - 0.03 * layer
            w = wave * (1 if i % 2 else -1)
            # Down the back of the head, then over the backs of the shoulders at their own width
            # (no narrowing at the neck), hanging straight behind the back.
            head = shell(th, -0.3, 0.1 - 0.02 * layer)
            xs = head.x * 0.97
            pts = [shell(th, 0.72, 0.05 - 0.02 * layer), shell(th, 0.15, 0.09 - 0.02 * layer), head,
                   Vector((xs * 0.96 + w, -0.75, max(zb + 0.04, head.z * 0.8))), Vector((xs * 0.88 - w, -1.3, zb)), Vector((xs * 0.85 + w * 0.5, end, zb - 0.02))]
            clump(pts, width * (0.9 if layer else 1.0), thick, segs=22, tip=rng.uniform(3.4, 4.4), inner=bool(layer))


def finish(stem, colour):
    """Writes the UVs, merges, builds the object with a material (the strand texture when it
    exists, else `colour`) and prints the triangle count."""
    bm, uv, name = K["bm"], K["VERT_UV"], K["NAME"]
    uvl = bm.loops.layers.uv.verify()
    for face in bm.faces:
        for loop in face.loops:
            loop[uvl].uv = uv.get(loop.vert, (0.5, 0.96))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    for p in me.polygons:
        p.use_smooth = True
    hair = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(hair)
    mat = bpy.data.materials.get(name + "Mat") or bpy.data.materials.new(name + "Mat")
    mat.use_nodes = True
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    tex_path = os.path.join(OUT_DIR, f"{stem}_hair_texture.png")
    if bsdf:
        bsdf.inputs[0].default_value = (*colour, 1)
        bsdf.inputs["Roughness"].default_value = 0.45
        if os.path.exists(tex_path):
            node = mat.node_tree.nodes.new("ShaderNodeTexImage")
            node.image = bpy.data.images.load(tex_path, check_existing=True)
            mat.node_tree.links.new(node.outputs["Color"], bsdf.inputs[0])
    mat.diffuse_color = (*colour, 1)
    me.materials.append(mat)
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    print(name, "tris", tris)
    return hair
