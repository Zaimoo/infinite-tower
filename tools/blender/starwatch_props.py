"""Practice equipment for Starwatch Drill Court. Coordinates are Blender Z-up studs."""

from math import atan2, cos, pi, sin, tau

import bpy
from mathutils import Vector


COLORS = {
    "Indigo": "293258", "IndigoShade": "1e2441", "IndigoHem": "3e4977",
    "IndigoSeam": "756552", "Sash": "303b83", "SashFold": "424d9a",
    "Leather": "b2783d", "LeatherLight": "c18a49", "LeatherShade": "86522f",
    "LeatherEdge": "d5a464", "LeatherThread": "683f27",
    "Oak": "84532f", "OakLight": "a36f40", "OakDark": "593923",
    "Brass": "aa783e", "BrassEdge": "d8a655", "OldBronze": "785537",
    "Iron": "494045", "BronzeShade": "614832", "Straw": "bb945c",
    "StrawLight": "dcb981", "TargetBlue": "344267", "TargetIvory": "e2c79b",
    "TargetCenter": "ba8743", "TargetThread": "71583d",
}

# X, Z on the Roblox facility and the original worker strike-station directions.
DUMMIES = [
    (-8.5, -1.5, .85, -.53), (0, 2, 0, -1), (8.5, -1.5, -.85, -.53),
    (-6.2, 11.2, .45, -.89), (6.2, 11.2, -.45, -.89),
]


def material(key):
    name = "Starwatch_Prop_" + key
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    rgb = [int(COLORS[key][i:i + 2], 16) / 255 for i in (0, 2, 4)]
    linear = [v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in rgb]
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*linear, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*linear, 1)
    metallic = key in {"Brass", "BrassEdge", "OldBronze", "Iron", "BronzeShade"}
    shader.inputs["Metallic"].default_value = .52 if metallic else 0
    shader.inputs["Roughness"].default_value = .43 if metallic else .79
    return mat


class Mesh:
    def __init__(self):
        self.verts = []
        self.faces = []
        self.keys = []

    def loop(self, coords):
        start = len(self.verts)
        self.verts.extend(Vector(p) for p in coords)
        return list(range(start, len(self.verts)))

    def face(self, indices, key):
        self.faces.append(tuple(indices))
        self.keys.append(key)

    def loft(self, rings, keys, capped=True):
        rings = [self.loop(ring) for ring in rings]
        if capped:
            self.face(reversed(rings[0]), keys[0])
        for a, b, key in zip(rings, rings[1:], keys):
            for i in range(len(a)):
                j = (i + 1) % len(a)
                self.face((a[i], a[j], b[j], b[i]), key)
        if capped:
            self.face(rings[-1], keys[-1])

    def object(self, name, origin, yaw=0):
        # Bake orientation into geometry so hit-pivot axes stay canonical after import.
        rotated = [(cos(yaw)*x - sin(yaw)*y, sin(yaw)*x + cos(yaw)*y, z)
                   for x, y, z in self.verts]
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(rotated, [], self.faces)
        palette = list(dict.fromkeys(self.keys))
        for key in palette:
            mesh.materials.append(material(key))
        slots = {key: i for i, key in enumerate(palette)}
        for f, key in zip(mesh.polygons, self.keys):
            f.material_index = slots[key]
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.location = origin
        return obj


def lathe(mesh, levels, sides=16):
    """Horizontal elliptical rings as (height, x radius, y radius, incoming material)."""
    rings = [[(rx*cos(tau*i/sides), ry*sin(tau*i/sides), z) for i in range(sides)]
             for z, rx, ry, _ in levels]
    mesh.loft(rings, [q[3] for q in levels[1:]])


def cylinder(mesh, start, end, radius, key, sides=10, end_radius=None):
    a, b = Vector(start), Vector(end)
    n = (b - a).normalized()
    helper = Vector((0, 0, 1)) if abs(n.z) < .9 else Vector((0, 1, 0))
    u = helper.cross(n).normalized()
    v = n.cross(u)
    rings = [[center + r*(u*cos(tau*i/sides) + v*sin(tau*i/sides)) for i in range(sides)]
             for center, r in ((a, radius), (b, radius if end_radius is None else end_radius))]
    mesh.loft(rings, [key])


def timber(mesh, start, end, width, depth, key):
    a, b = Vector(start), Vector(end)
    n = (b - a).normalized()
    helper = Vector((0, 1, 0)) if abs(n.y) < .92 else Vector((0, 0, 1))
    u = helper.cross(n).normalized() * (width / 2)
    v = n.cross(u).normalized() * (depth / 2)
    mesh.loft([[p - u - v, p + u - v, p + u + v, p - u + v] for p in (a, b)], [key])


def box(mesh, center, dims, key):
    x, y, z = center
    dx, dy, dz = (v / 2 for v in dims)
    mesh.loft([[(x-dx, y-dy, h), (x+dx, y-dy, h), (x+dx, y+dy, h), (x-dx, y+dy, h)]
               for h in (z-dz, z+dz)], [key])


def turned(mesh, levels, sides=16):
    lathe(mesh, [(h, r, r, key) for h, r, key in levels], sides)


def base():
    mesh = Mesh()
    turned(mesh, [(0, .88, ""), (.035, .99, "BronzeShade"), (.10, 1.02, "OldBronze"),
                  (.24, 1.00, "OldBronze"), (.28, .96, "Brass"), (.30, .84, "OldBronze"),
                  (.33, .49, "OldBronze"), (.36, .42, "BronzeShade")], 20)
    turned(mesh, [(.32, .42, ""), (.40, .42, "Brass"), (.46, .37, "BrassEdge"),
                  (.52, .31, "BronzeShade"), (1.04, .27, "Oak"),
                  (1.10, .31, "OldBronze"), (1.15, .31, "Brass")], 12)
    for i in range(8):
        a = (i + .5) * tau / 8
        x, y = .79*cos(a), .79*sin(a)
        cylinder(mesh, (x,y,.289), (x,y,.322), .067, "BronzeShade", 8)
        cylinder(mesh, (x,y,.322), (x,y,.344), .050, "Brass", 6, .042)
    for side in (-1, 1):
        cylinder(mesh, (side*.235,0,1.095), (side*.345,0,1.095), .10, "BrassEdge", 10)
    return mesh


HEAD = [(3.43,.21,.20,""), (3.52,.30,.27,"IndigoShade"),
        (3.71,.40,.34,"Indigo"), (4.02,.455,.385,"Indigo"),
        (4.25,.425,.36,"Indigo"), (4.41,.32,.275,"Indigo"),
        (4.49,.14,.14,"IndigoHem")]


def radii(profile, height):
    for p, q in zip(profile, profile[1:]):
        if height <= q[0]:
            t = (height - p[0]) / (q[0] - p[0])
            return p[1]*(1-t)+q[1]*t, p[2]*(1-t)+q[2]*t
    return profile[-1][1:3]


def patch_strip(mesh, points, key):
    # Each pair is a narrow ribbon on the outer surface. Give it outward winding.
    indices = [mesh.loop(pair) for pair in points]
    for a, b in zip(indices, indices[1:]):
        mesh.face((a[0], a[1], b[1], b[0]), key)


def quilt_head(mesh):
    lathe(mesh, HEAD, 20)
    for phase in (-1, 1):
        for k in range(5):
            pairs = []
            for j in range(15):
                t = j / 14
                z = 3.51 + .93*t
                a = tau*k/5 + phase*1.68*(t-.5)
                rx, ry = radii(HEAD, z)
                pairs.append([((rx+.008)*cos(a+d), (ry+.008)*sin(a+d), z)
                              for d in (-.024,.024)])
            patch_strip(mesh, pairs, "IndigoSeam")


def padded_arm(mesh, side):
    heights = [(1.02,.24),(1.13,.26),(1.58,.29),(1.70,.255),(1.76,.20)]
    def arm_point(x, angle, r):
        return (side*x, r*cos(angle), 2.78 + side*r*sin(angle))
    rings = [[arm_point(x,tau*i/14,r) for i in range(14)] for x,r in heights]
    mesh.loft(rings, ["IndigoShade","Indigo","Indigo","IndigoHem"])
    for direction in (-1,1):
        for start in range(3):
            rows = []
            for i in range(11):
                t = i/10
                x = 1.14 + .52*t
                r = .26 + (x-1.13)/.45*.03 if x < 1.58 else .29-(x-1.58)/.12*.035
                angle = tau*start/3 + direction*2.6*t
                rows.append([arm_point(x, angle+d, r+.007) for d in (-.036,.036)])
            # Cylindrical arm parameterization runs around the sleeve then along the shaft.
            for a,b in zip(rows, rows[1:]):
                mesh.face(mesh.loop((a[0],a[1],b[1],b[0])), "IndigoSeam")
    for x in (1.11,1.67):
        r = .272 if x < 1.5 else .271
        cylinder(mesh,(side*(x-.018),0,2.78),(side*(x+.018),0,2.78),r,"IndigoHem",14)


TORSO = [(1.40,.38,.32,""),(1.56,.53,.385,"LeatherShade"),(1.93,.59,.40,"Leather"),
         (2.15,.61,.438,"Leather"),(2.52,.71,.475,"LeatherLight"),
         (2.84,.73,.455,"Leather"),(3.04,.67,.407,"Leather"),(3.19,.47,.32,"LeatherShade")]


def cuirass_panel(mesh, side):
    # Moulded two-piece chest guard, with a stitched rolled edge curved over each shoulder.
    shape = [(.04,2.56),(.20,2.47),(.58,2.43),(.94,2.56),
             (1.15,2.87),(.93,3.07),(.61,3.11),(.15,2.96),(.04,2.92)]
    def at(t,z,raise_by):
        rx,ry=radii(TORSO,z)
        a=pi/2-side*t
        return ((rx+raise_by)*cos(a),(ry+raise_by)*sin(a),z)
    outer=mesh.loop([at(t,z,.007) for t,z in shape])
    inner=mesh.loop([at(.97*t+.015,.965*z+.097,.033) for t,z in shape])
    mid=mesh.loop([at(.49,2.75,.104)])[0]
    for i in range(len(shape)):
        j=(i+1)%len(shape)
        rim=(outer[i],outer[j],inner[j],inner[i])
        panel=(inner[i],inner[j],mid)
        mesh.face(rim if side == -1 else rim[::-1],"LeatherEdge")
        mesh.face(panel if side == -1 else panel[::-1],"LeatherLight")


def body(idx):
    mesh = Mesh()
    turned(mesh, [(-.035,.22,""),(.10,.25,"OakDark"),(.23,.25,"OldBronze"),
                  (.28,.23,"Brass"),(1.75,.19,"Oak")], 10)
    for i in range(5):
        a = tau*i/5
        pts = [[(.238*cos(a+d),.238*sin(a+d),.31),(.215*cos(a+d+.018),.215*sin(a+d+.018),1.30)]
               for d in (-.010,.010)]
        mesh.face(mesh.loop([pts[0][0],pts[1][0],pts[1][1],pts[0][1]]),"OakLight")
    lathe(mesh, TORSO, 20)
    for side in (-1,1):
        cuirass_panel(mesh,side)
    turned(mesh, [(3.05,.38,""),(3.18,.38,"LeatherShade"),(3.24,.37,"BrassEdge"),
                  (3.29,.29,"LeatherShade"),(3.49,.23,"IndigoShade")], 16)
    quilt_head(mesh)
    # Dark running stitches binding the two padded leather chest panels.
    for col in (0, .82, -.82):
        for j in range(8 if col == 0 else 4):
            z = 2.08+j*.124
            rx, ry = radii(TORSO,z)
            a = pi/2 + col
            x,y=(rx+.003)*cos(a), (ry+.006)*sin(a)
            cylinder(mesh, (x,y,z), (x+.008,y+.003,z+.060), .013, "LeatherThread", 5)
    for side in (-1,1):
        # Layered shoulder caps over each end of the wooden crossbar.
        for x1,x2,r1,r2,k in [(.60,.76,.30,.396,"LeatherShade"),
                              (.75,.80,.398,.405,"LeatherEdge"),
                              (.80,1.00,.404,.373,"LeatherLight"),
                              (1.00,1.055,.375,.356,"Brass"),(1.053,1.102,.356,.276,"LeatherShade")]:
            cylinder(mesh,(side*x1,0,2.81),(side*x2,0,2.81),r1,k,12,r2)
        cylinder(mesh,(side*.88,.36,2.83),(side*.88,.40,2.83),.054,"BrassEdge",8,.042)
        padded_arm(mesh,side)
    # Indigo sash wraps; the loose end is folded back and weighted with a gilt hem.
    lathe(mesh, [(1.53,.53,.405,""),(1.59,.58,.443,"SashFold"),(1.68,.59,.451,"Sash"),
                 (1.71,.58,.45,"IndigoHem"),(1.80,.607,.46,"Sash"),
                 (1.84,.599,.46,"SashFold"),(1.92,.605,.46,"Sash"),(1.96,.58,.43,"SashFold")], 18)
    side = -1 if idx in (2,4) else 1
    for offset,end in ((0,.80),(-.13,.98)):
        rings=[]
        for z, x, w in [(end,.73,.105),(end+.045,.73,.11),(1.19,.69,.12),(1.64,.57,.13),(1.84,.49,.105)]:
            x=side*(x+offset)
            y=.23+.07*(1.84-z)+offset*.3
            rings.append([(x-w,y-.033,z),(x+w,y-.033,z),(x+w,y+.032,z),(x,y+.060,z),(x-w,y+.044,z)])
        mesh.loft(rings, ["Brass", "Sash", "SashFold", "Sash"])
    return mesh


def target_mesh():
    mesh = Mesh()
    # Origin is the worker's bullseye, centered on the front face of the coiled straw.
    front = Vector((0, cos(.085), sin(.085)))
    horiz = Vector((1, 0, 0))
    down = horiz.cross(front) * -1
    def point(r, a, depth):
        return horiz*(r*cos(a)) + down*(r*sin(a)) + front*depth
    def ring(r, depth, n=48):
        return [point(r, tau*i/n, depth) for i in range(n)]
    for side in (-1,1):
        timber(mesh, (side*1.50,.15,-2.56), (side*.68,-.40,.45), .23,.28,"Oak")
        timber(mesh, (side*1.52,.15,-2.53), (side*1.47,.125,-2.38), .26,.30,"OakDark")
    timber(mesh,(0,-1.72,-2.54),(0,-.47,.88),.26,.28,"OakDark")
    timber(mesh,(-1.15,-.29,-1.25),(1.15,-.29,-1.25),.19,.21,"OakLight")
    mesh.loft([ring(1.65,-.51),ring(1.74,-.45),ring(1.76,-.31),ring(1.74,-.08),
               ring(1.71,-.015),ring(1.67,.006)],["OakDark","StrawLight","Straw","StrawLight","Straw"])
    for y in (-.42,-.18):
        mesh.loft([ring(1.75,y-.025),ring(1.773,y),ring(1.75,y+.025)],
                  ["TargetThread","StrawLight"],False)
    # The shared ring vertices put every painted annulus in one visible plane without z fighting.
    bands=[(1.66,"Straw"),(1.51,"TargetBlue"),(1.22,"TargetIvory"),(.85,"TargetBlue"),
           (.52,"TargetIvory"),(.31,"TargetBlue"),(.19,"TargetCenter")]
    loops=[mesh.loop(ring(r,.010)) for r,_ in bands]
    for a,b,(_,key) in zip(loops,loops[1:],bands):
        for i in range(len(a)):
            j=(i+1)%len(a)
            mesh.face((a[i],a[j],b[j],b[i]),key)
    mesh.face(loops[-1],"TargetCenter")
    # Rope coils and staggered radial straw bundles continue around the painted board.
    for i in range(24):
        a=tau*i/24
        quad=[point(r,a+d,.023) for r,d in [(1.52,-.006),(1.657,.025),(1.657,.034),(1.52,.002)]]
        mesh.face(mesh.loop(quad),"TargetThread")
        b=a+.11
        mesh.face(mesh.loop([point(1.656,b,-.006),point(1.713,b+.016,-.026),
                             point(1.716,b+.028,-.026),point(1.656,b+.010,-.006)]),"StrawLight")
    for r in (1.57,1.615,.88,1.21):
        a,b = mesh.loop(ring(r,.015)),mesh.loop(ring(r-.012,.015))
        for i in range(len(a)):
            j=(i+1)%len(a)
            mesh.face((a[i],a[j],b[j],b[i]),"StrawLight" if r>1.5 else "TargetThread")
    return mesh


def rack():
    mesh=Mesh()
    for x in (-1.88,1.88):
        for y in (-.55,.55):
            timber(mesh,(x,y,.01),(x,y*.43,1.75),.22,.22,"OakDark")
        box(mesh,(x,.02,.12),(.31,1.38,.18),"Oak")
    box(mesh,(0,-.22,1.68),(4.10,.27,.29),"OakLight")
    box(mesh,(0,.28,1.08),(4.13,.25,.25),"Oak")
    box(mesh,(0,0,.45),(4.04,.79,.15),"OakLight")
    box(mesh,(0,-.35,.56),(4.02,.13,.21),"OakDark")
    for i in range(4):
        x= -1.32 + .87*i
        top = 3.23 + .13*(i % 3)
        timber(mesh,(x,.15,.53),(x,-.36,top),.145,.115,"OakLight")
        timber(mesh,(x-.33,-.28,top-.55),(x+.33,-.28,top-.55),.112,.13,"Brass")
        cylinder(mesh,(x,-.27,top-.5),(x,-.36,top-.06),.08,"OakDark",8)
        cylinder(mesh,(x,-.356,top-.07),(x,-.366,top+.025),.102,"BrassEdge",8,.073)
    for x in (-1.87,1.87):
        for z in (1.69,1.1):
            cylinder(mesh,(x,.393,z),(x,.423,z),.052,"Brass",6)
    return mesh


def crate(scale=1):
    mesh=Mesh()
    box(mesh,(0,0,.72),(1.62,1.58,1.42),"OakDark")
    for side in (-1,1):
        for k,key in enumerate(("Oak","OakLight","Oak","Oak")):
            x=-.59+k*.393
            box(mesh,(x,side*.802,.72),(.378,.060,1.16),key)
            box(mesh,(side*.820,x,.72),(.05,.382,1.16),key)
        for z in (.13,1.31):
            box(mesh,(0,side*.836,z),(1.76,.082,.16),"OakLight")
            box(mesh,(side*.855,0,z),(.082,1.67,.16),"Oak")
        for x in (-.75,.75):
            box(mesh,(x,side*.85,.72),(.14,.10,1.34),"OakDark")
            for z in (.15,1.27):
                cylinder(mesh,(x,side*.895,z),(x,side*.915,z),.038,"Brass",6)
    for i in range(4):
        box(mesh,(-.599+i*.40,0,1.465),(.388,1.64,.08),"Oak" if i%2 else "OakLight")
    for x in (-.72,.72):
        box(mesh,(x,0,1.50),(.155,1.74,.085),"OakDark")
    if scale != 1:
        mesh.verts=[v*scale for v in mesh.verts]
    return mesh


def rolled_mats():
    mesh=Mesh()
    for i, (x, length) in enumerate(((-.51,3.8),(.48,3.63))):
        off = i*.11
        start=-length/2+off
        end=length/2+off
        cyl_center=.47
        cylinder(mesh,(x,start,cyl_center),(x,end,cyl_center),.46,"Sash",20)
        for y in (start+.10,0+off,end-.12):
            cylinder(mesh,(x,y-.047,cyl_center),(x,y+.047,cyl_center),.473,"Brass",20)
            cylinder(mesh,(x,y+.016,cyl_center),(x,y+.041,cyl_center),.476,"LeatherEdge",20)
        for side,y in ((-1,start-.003),(1,end+.003)):
            cylinder(mesh,(x,y,cyl_center),(x,y+.015*side,cyl_center),.446,"IndigoShade",20)
            for j in range(62):
                a,b = j*tau/30,(j+1)*tau/30
                r1,r2=.046+j*.0058,.046+(j+1)*.0058
                # Outward-wound spiral on each exposed cut end of the mat.
                poly=[(x+(r+dr)*cos(t),y+side*.019,cyl_center+(r+dr)*sin(t))
                      for r,t,dr in ((r1,a,0),(r2,b,0),(r2,b,.023),(r1,a,.023))]
                mesh.face(mesh.loop(poly if side==1 else poly[::-1]),"SashFold")
    return mesh


def rope():
    mesh=Mesh()
    # A low, hollow coil with a free end under the storage crate's lip.
    for k in range(4):
        rings=[]
        for i in range(37):
            a=tau*i/36+.13*k
            radial=Vector((cos(a),sin(a),0))
            center=radial*(.54+.025*sin(3*a+k)) + Vector((0,0,.07+k*.115))
            rings.append([center+.082*(radial*cos(tau*j/7)+Vector((0,0,-sin(tau*j/7))))
                          for j in range(7)])
        mesh.loft(rings, ["Straw" if i%6 else "StrawLight" for i in range(36)], False)
    for a,b in [((.45,-.30,.06),(.58,-.65,.06)),((.58,-.65,.06),(.32,-.93,.06)),
                ((.32,-.93,.06),(-.06,-1.02,.06))]:
        cylinder(mesh,a,b,.073,"Straw",8)
    return mesh


def build():
    objs=[]
    for i,(x,z,fx,fz) in enumerate(DUMMIES,1):
        yaw=atan2(-fx,-fz)
        objs.append(base().object(f"Dummy_{i}_Base",(x,-z,.11),yaw))
        objs.append(body(i).object(f"Dummy_{i}_Body",(x,-z,1.23),yaw))
    for side,name in ((1,"Left"),(-1,"Right")):
        # From the gate +facility X appears on the viewer's left.
        x=16.2*side
        toward_x=6.8*side-x
        toward_y=9.8-5.2
        objs.append(target_mesh().object("Target_"+name,(x,-9.8,2.65),atan2(-toward_x,toward_y)))
    # Court-side display plus the original kata specialist's rear inspection station.
    objs.extend([
        rack().object("Practice_Sword_Rack",(20.1,-1.85,.08),-1.26),
        rack().object("Kata_Inspection_Rack",(-5.4,-21.8,.08),-.56),
        rolled_mats().object("Indigo_Rolled_Mats",(16.6,4.85,.08),.55),
        crate(.94).object("Left_Gear_Crate",(19.7,-4.65,.08),-.30),
        crate(1.10).object("Right_Gear_Crate",(-20.8,-2.85,.08),.91),
        rope().object("Training_Rope_Coil",(-20.15,-1.09,.08),.55),
    ])
    return objs


build_props = build
