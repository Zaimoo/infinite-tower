"""Crownfire Smithy's anvil and six display plinths, in Blender Z-up studs."""

from math import cos, pi, sin, tau

import bpy
from mathutils import Vector


PALETTE = {
    "DarkSlate": ("373945", .11, .71),
    "Slate": ("494955", .10, .65),
    "SlateEdge": ("585966", .13, .58),
    "CutSlate": ("24242e", .08, .80),
    "Brass": ("bb853c", .66, .38),
    "BrassEdge": ("dda954", .61, .33),
    "OakDark": ("56341e", 0, .81),
    "Oak": ("745033", 0, .74),
    "OakLight": ("815835", 0, .71),
    "Endgrain": ("5f4027", 0, .72),
    "OakSplit": ("37261e", 0, .84),
    "Iron": ("454955", .66, .49),
    "IronEdge": ("767b87", .67, .36),
    "Steel": ("9699a2", .72, .34),
    "SteelEdge": ("c1c2c4", .71, .30),
    "Leather": ("643622", 0, .66),
    "Welt": ("976343", 0, .61),
    "Rune": ("ffffff", 0, .61),
}


def material(key):
    name = "Crownfire_" + key
    mat = bpy.data.materials.get(name)
    if mat is None:
        hex_rgb, metal, roughness = PALETTE[key]
        srgb = [int(hex_rgb[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        rgb = [v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in srgb]
        mat = bpy.data.materials.new(name)
        mat.diffuse_color = (*rgb, 1)
        mat.use_nodes = True
        bs = mat.node_tree.nodes.get("Principled BSDF")
        bs.inputs["Base Color"].default_value = (*rgb, 1)
        bs.inputs["Metallic"].default_value = metal
        bs.inputs["Roughness"].default_value = roughness
    return mat


class Surface:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.face_materials = []
        self.palette = []

    def loop(self, coords):
        start = len(self.vertices)
        self.vertices.extend(coords)
        return list(range(start, len(self.vertices)))

    def face(self, indices, key):
        if key not in self.palette:
            self.palette.append(key)
        self.faces.append(indices)
        self.face_materials.append(self.palette.index(key))

    def bridge(self, low, high, key):
        for i in range(len(low)):
            j = (i + 1) % len(low)
            self.face((low[i], low[j], high[j], high[i]), key)

    def loft(self, rings, materials, bottom=None, top=None):
        loops = [self.loop(ring) for ring in rings]
        if bottom:
            self.face(loops[0][::-1], bottom)
        for a, b, key in zip(loops, loops[1:], materials):
            self.bridge(a, b, key)
        if top:
            self.face(loops[-1], top)
        return loops[-1]

    def object(self, name, position):
        data = bpy.data.meshes.new(name)
        data.from_pydata(self.vertices, [], self.faces)
        for key in self.palette:
            data.materials.append(material(key))
        for face, idx in zip(data.polygons, self.face_materials):
            face.material_index = idx
        data.update()
        obj = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(obj)
        obj.location = position
        return obj


def octagon(apothem, z):
    """The audience sees a broad flat face on each of the four cardinal sides."""
    radius = apothem / cos(pi / 8)
    return [(radius * cos((i + .5) * pi / 4), radius * sin((i + .5) * pi / 4), z)
            for i in range(8)]


def rect_loop(xmin, xmax, ymin, ymax, z, chamfer):
    c = chamfer
    return [(xmin + c, ymin, z), (xmax - c, ymin, z), (xmax, ymin + c, z),
            (xmax, ymax - c, z), (xmax - c, ymax, z), (xmin + c, ymax, z),
            (xmin, ymax - c, z), (xmin, ymin + c, z)]


def oct_profile(mesh, levels, bottom="DarkSlate", top=None):
    return mesh.loft([octagon(radius, z) for z, radius, _ in levels],
                     [m for _, _, m in levels[1:]], bottom, top)


def tack(mesh, at, normal, radius, depth):
    """A low hammered dome. The base sits on the face of the band."""
    center = Vector(at)
    n = Vector(normal).normalized()
    u = n.cross(Vector((0, 0, 1))).normalized()
    v = n.cross(u)
    rings = []
    for height, r in [(0, radius), (.28 * depth, radius), (.82 * depth, radius * .71),
                      (depth, radius * .31)]:
        rings.append([center + n * height + r * (u * cos(tau * i / 8) + v * sin(tau * i / 8))
                      for i in range(8)])
    mesh.loft(rings, ["Brass", "Brass", "BrassEdge"], top="BrassEdge")


def compass_outline(radius, inner, z):
    return [((radius if i % 2 == 0 else inner) * cos(i * pi / 4),
             (radius if i % 2 == 0 else inner) * sin(i * pi / 4), z) for i in range(8)]


def pedestal_surface():
    slate = Surface()
    oct_profile(slate, [
        (.53, 1.98, ""), (.61, 2.05, "SlateEdge"), (.99, 2.05, "DarkSlate"),
        (1.09, 1.98, "SlateEdge"), (1.16, 1.71, "Slate"), (1.22, 1.64, "DarkSlate"),
        (2.58, 1.28, "Slate"), (2.66, 1.28, "DarkSlate"), (2.71, 1.40, "SlateEdge"),
        (2.75, 1.49, "BrassEdge"), (3.12, 1.49, "Brass"), (3.17, 1.46, "BrassEdge"),
        (3.22, 1.59, "DarkSlate"), (3.28, 1.79, "SlateEdge"),
        (3.52, 1.79, "DarkSlate"), (3.60, 1.72, "SlateEdge")])
    # Split the flat top on the same radial lines as the four-point compass socket.
    top = octagon(1.72, 3.60)
    perimeter = []
    for i in range(8):
        a = top[(i - 1) % 8]
        b = top[i]
        perimeter.extend([((a[0]+b[0])/2, (a[1]+b[1])/2, 3.60), b])
    outer = slate.loop(perimeter)
    rim = slate.loop(compass_outline(.87, .097, 3.60))
    floor = slate.loop(compass_outline(.84, .077, 3.56))
    for i in range(8):
        j = (i+1) % 8
        slate.face((outer[2*i], outer[2*i+1], rim[i]), "Slate")
        slate.face((outer[2*i+1], outer[2*j], rim[j], rim[i]), "Slate")
        slate.face((rim[i], rim[j], floor[j], floor[i]), "CutSlate")
    slate.face(floor, "CutSlate")
    for side in range(8):
        n = Vector((cos(side*pi/4), sin(side*pi/4), 0))
        tang = Vector((-n.y, n.x, 0))
        for offset in (-.32, .32):
            tack(slate, n*1.49 + tang*offset + Vector((0, 0, 2.935)), n, .088, .051)

    cue = Surface()
    # The reveal controller recolors this sunken inlay for each rolled item.
    edge = cue.loop(compass_outline(.82, .071, 3.586))
    core = cue.loop([(0, 0, 3.595)])[0]
    for i in range(8):
        cue.face((edge[i], edge[(i+1) % 8], core), "Rune")
    return slate, cue


def stump(mesh):
    count = 18
    radius = 2.00
    woods = ["Oak", "OakDark", "Oak", "OakLight", "OakDark", "Oak"]
    for i in range(count):
        a0 = tau * i / count + .003
        a1 = tau * (i+1) / count - .003
        r = radius + .012 * sin(i*5.11)
        corners = [(r*cos(a0), r*sin(a0)), (r*cos(a1), r*sin(a1))]
        slab = [(0, 0)] + corners
        mesh.loft([[(x, y, .53) for x,y in slab], [(x, y, 2.49) for x,y in slab]],
                  [woods[i % len(woods)]], "OakDark", "Endgrain")
        # A few short checks in the end grain and drying splits in the sturdy oak block.
        middle = (a1 + a0)/2
        n = Vector((cos(middle), sin(middle), 0))
        tang = Vector((-n.y, n.x, 0))
        plane = r*cos((a1-a0)/2) + .002
        for k in range(2):
            u = (-.14 if k == 0 else .11) + .025*sin(i*3.4+k)
            low = .72 if k == 0 else 1.26 + .15*sin(i*5)
            high = 1.98+.1*cos(i*3) if k == 0 else 2.39
            ctr = n*plane + tang*u
            poly = [ctr+Vector((0,0,low)), ctr+tang*.019+Vector((0,0,(low+high)/2)),
                    ctr+tang*(.035*sin(i+1))+Vector((0,0,high)),
                    ctr-tang*.007+Vector((0,0,(low+high)/2))]
            mesh.face(mesh.loop(poly), "OakSplit")
    for z in (.57, 2.02):
        rings = []
        for h, r in [(0,2.006), (.045,2.063), (.322,2.063), (.369,2.006)]:
            rings.append([(r*cos(tau*i/count), r*sin(tau*i/count), z+h) for i in range(count)])
        mesh.loft(rings, ["BrassEdge", "Brass", "BrassEdge"], "Brass", "Brass")
        for i in range(0, count, 2):
            angle = (i+.5)*tau/count
            n = Vector((cos(angle), sin(angle), 0))
            tack(mesh, n*2.063*cos(pi/count) + Vector((0,0,z+.18)), n, .095, .065)


def anvil(mesh):
    # Wrought foot flares, pinched waist and a heavy square heel, finished with a thin polished face.
    profile = [
        (2.49,-1.63,1.47,.89,.18,""), (2.56,-1.73,1.57,.97,.19,"IronEdge"),
        (2.78,-1.73,1.57,.97,.20,"Iron"), (2.84,-1.59,1.44,.89,.19,"IronEdge"),
        (2.99,-1.40,1.25,.76,.18,"Iron"), (3.18,-1.25,1.10,.63,.18,"Iron"),
        (3.39,-1.20,1.07,.59,.16,"Iron"), (3.60,-1.25,1.10,.64,.15,"Iron"),
        (3.81,-1.42,1.19,.71,.12,"Iron"), (3.97,-1.74,1.31,.77,.11,"Iron"),
        (4.00,-2.16,1.35,.79,.095,"Iron"), (4.42,-2.16,1.35,.79,.095,"Iron"),
        (4.50,-2.13,1.34,.77,.08,"Steel"), (4.55,-2.08,1.29,.73,.08,"SteelEdge"),
    ]
    rings = [rect_loop(l,r,-w,w,z,c) for z,l,r,w,c,_ in profile]
    mesh.loft(rings,[v[-1] for v in profile[1:]],"Iron","Steel")
    # Hand-shaped horn with a narrow flat on top and full rounded belly underneath.
    shape = [(-.82,1),(-1,.73),(-.95,.28),(-.62,.06),(-.30,0),
             (.30,0),(.62,.06),(.95,.28),(1,.73),(.82,1)]
    rings = []
    for x, width, bottom, top in [(1.23,.69,3.80,4.46),(1.48,.73,3.87,4.47),
                                   (1.57,.7,3.90,4.47),(1.61,.69,3.91,4.47),
                                   (1.99,.55,4.02,4.47),(2.53,.34,4.16,4.47),
                                   (2.92,.18,4.28,4.455),(3.18,.035,4.397,4.445)]:
        rings.append([(x, width*y, bottom + z*(top-bottom)) for y,z in shape])
    mesh.loft(rings,["Iron","Iron","IronEdge","Steel","Steel","Steel","Steel"],"Iron","SteelEdge")


def hammer(mesh):
    # The hammer lies diagonally across the heel. Broad brass striking cheeks flank a steel head.
    u = Vector((.93,.37,0)).normalized()
    v = Vector((-u.y,u.x,0))
    w = Vector((0,0,1))
    head = Vector((-.96,-.18,4.84))
    def xy_rings(levels):
        return [[head + u*x + v*(a*y) + w*(a*z) for y,z in
                 [(cos((i+.5)*tau/10),sin((i+.5)*tau/10)) for i in range(10)]]
                for x,a in levels]
    mesh.loft(xy_rings([(-.34,.113),(.32,.116),(.46,.107),(.85,.124),(1.61,.143),(1.78,.119)]),
              ["Oak","Oak","Oak","Leather","OakLight"],"OakDark","OakDark")
    for i in range(6):
        start=.91+i*.123
        mesh.loft(xy_rings([(start,.135+i*.002),(start+.028,.14+i*.002),
                           (start+.05,.133+i*.002)]),["Welt","Leather"])
    shape=[(-.82,-1),(.82,-1),(1,-.76),(1,.76),(.82,1),(-.82,1),(-1,.76),(-1,-.76)]
    rings=[]
    for y,a,b in [(-.51,.22,.23),(-.48,.255,.265),(-.37,.26,.265),
                  (-.335,.275,.29),(.31,.275,.29),(.345,.255,.27),(.47,.25,.26),(.51,.22,.23)]:
        rings.append([head + v*y + u*a*x + w*b*z for x,z in reversed(shape)])
    mesh.loft(rings,["BrassEdge","Brass","SteelEdge","Steel","SteelEdge","Brass","BrassEdge"],
              "BrassEdge","BrassEdge")


def build_props():
    """Create the six separately bindable plinths and rune inlays plus the anvil assembly."""
    prop = Surface()
    stump(prop)
    anvil(prop)
    hammer(prop)
    objects = [prop.object("Crown_Anvil", (-11.5,-5.2,0))]
    display, cue = pedestal_surface()
    for i, (x,y) in enumerate(((x,y) for y in (-6.6,3.4) for x in (-.5,7.25,15)), start=1):
        objects.append(display.object(f"Crown_Pedestal_{i}", (x,y,0)))
        objects.append(cue.object(f"Crown_Rune_{i}", (x,y,0)))
    return objects
