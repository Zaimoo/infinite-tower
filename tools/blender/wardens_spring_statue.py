"""Carved guardian for Warden's Spring. Coordinates are fountain-local, front -Y."""

from math import cos, pi, sin, sqrt, tau

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


FOOT_LEVEL = 7.2
JUG_MOUTH = (-4.06, -4.23, 14.68)
JUG_IMPACT = (-4.56, -8.0, 1.72)
BLESSING_ANCHORS = {
    "Chest": (.15, .62, 19.05),
    "Hand": (6.33, -.56, 22.24),
    "Halo": (.11, .06, 24.48),
}


def interpolate(points, t):
    """Piecewise cubic with linear end tangents, for unevenly spaced sections."""
    if t <= points[0][0]:
        return points[0][1:]
    if t >= points[-1][0]:
        return points[-1][1:]
    i = next(i for i in range(len(points) - 1) if points[i + 1][0] >= t)
    before, a, b, after = (points[max(i - 1, 0)], points[i], points[i + 1],
                           points[min(i + 2, len(points) - 1)])
    length = b[0] - a[0]
    u = (t - a[0]) / length
    return tuple(
        (2*u**3-3*u*u+1)*a[k] + (-2*u**3+3*u*u)*b[k]
        + (u**3-2*u*u+u)*length*(b[k]-before[k])/(b[0]-before[0])
        + (u**3-u*u)*length*(after[k]-a[k])/(after[0]-a[0])
        for k in range(1, len(a)))


class Carving:
    def __init__(self, name):
        self.name = name
        self.vertices = []
        self.faces = []
        self.materials = []
        self.face_slots = []

    def loft(self, rows, mat, closed=True, caps=True):
        if mat not in self.materials:
            self.materials.append(mat)
        slot = self.materials.index(mat)
        start = len(self.vertices)
        n = len(rows[0])
        for row in rows:
            self.vertices.extend(row)
        def face(indices):
            self.faces.append(tuple(start + j for j in indices))
            self.face_slots.append(slot)
        for r in range(len(rows)-1):
            for j in range(n if closed else n-1):
                k = (j+1) % n
                face((r*n+j, r*n+k, (r+1)*n+k, (r+1)*n+j))
        if caps and closed:
            face(range(n-1, -1, -1))
            face(range((len(rows)-1)*n, len(rows)*n))

    def finish(self):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.vertices, [], self.faces)
        for mat in self.materials:
            mesh.materials.append(mat)
        for polygon, slot in zip(mesh.polygons, self.face_slots):
            polygon.material_index = slot
            polygon.use_smooth = True
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def material(name, rgb, roughness=.60, metal=0):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    def linear(k):
        u = k/255
        return u/12.92 if u <= .04045 else ((u+.055)/1.055)**2.4
    color = (*map(linear,rgb),1)
    mat.diffuse_color = color
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = color
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metal
    return mat


def sweep(part, mat, nodes, *, sides=12, between=2, guide=(0, 1, 0), transform=None):
    """An elliptical section (point, width, depth) follows each smoothly joined station."""
    pts = [(i,*p) for i,p in enumerate(nodes)]
    count = (len(pts)-1)*between
    stations = [interpolate(pts, j/between) for j in range(count+1)]
    rows = []
    for j, (x,y,z,w,d) in enumerate(stations):
        tangent = (Vector(stations[min(j+1,count)][:3])-Vector(stations[max(j-1,0)][:3])).normalized()
        lateral = tangent.cross(Vector(guide))
        if lateral.length < .001:
            lateral = tangent.cross(Vector((0,0,1)))
        lateral.normalize()
        depth = lateral.cross(tangent).normalized()
        center = Vector((x,y,z))
        row = [center + lateral*max(w,.005)*cos(i*tau/sides) +
               depth*max(d,.005)*sin(i*tau/sides) for i in range(sides)]
        rows.append([transform(*p) for p in row] if transform else row)
    part.loft(rows,mat)


def ellipsoid(part, mat, center, radii, transform=None, sides=20):
    rows=[]
    for j in range(9):
        lat= -.499*pi + .998*pi*j/8
        row=[]
        for i in range(sides):
            a=tau*i/sides
            point=(center[0]+radii[0]*cos(lat)*cos(a),
                   center[1]+radii[1]*cos(lat)*sin(a),center[2]+radii[2]*sin(lat))
            row.append(transform(*point) if transform else point)
        rows.append(row)
    part.loft(rows,mat)


# Cloth follows a single upright sectioned figure. The local front points along -Y.
DRESS_SECTIONS = [
    (0, .0, .0, 2.83, 1.37), (.20, .0, .0, 2.86, 1.41),
    (.68, .0, .0, 2.63, 1.37), (1.8, .07, .01, 2.27, 1.21),
    (3.2, .04, .04, 1.99, 1.15), (4.6, -.02, .09, 1.85, 1.12),
    (6.0, -.04, .12, 1.65, 1.08), (7.2, -.04, .09, 1.51, 1.04),
    (8.25, -.05, .0, 1.24, .85), (8.68, -.04, .0, 1.23, .81),
    (9.60, .01, -.01, 1.48, .99), (10.65, .02, .01, 1.72, 1.07),
    (11.55, .10, .045, 1.84, .97), (11.94, .14, .03, 1.67, .83),
    (12.23, .18, .03, 1.10, .67), (12.30, .19, .04, .61, .51)]


def body_surface(z, ang, relief=0):
    x,y,w,d=interpolate(DRESS_SECTIONS,z)
    return (x+(w+relief)*sin(ang),y-(d+relief)*cos(ang),z)


def fit_to_fabric(*carvings):
    """Measure the dressed silhouette at each height before adding a fastener."""
    trees=[BVHTree.FromPolygons(c.vertices,c.faces,all_triangles=False) for c in carvings]
    def point(z,a,relief):
        x,y,_,_=interpolate(DRESS_SECTIONS,z)
        axis=Vector((sin(a),-cos(a),0))
        start=Vector((x,y,z))+axis*6
        hits=[tree.ray_cast(start,-axis,6.0) for tree in trees]
        found=[(dist,q) for q,_,_,dist in hits if q is not None]
        if not found:
            return body_surface(z,a,relief)
        return min(found,key=lambda v:v[0])[1]+axis*relief
    return point


def dress(skirt, fabric, trim, ivory, gold):
    rows=[]
    for j in range(35):
        z=12.30*j/34
        row=[]
        for k in range(64):
            a=tau*k/64
            t=min(z/8.6,1)
            crease=.37+.29*cos(a)**2
            phase=6*a+.7*sin(2*a)-.74*sin(t*pi)+.18*z
            fullness=(.10+(.31-.17*t)*abs(sin(phase))**1.42)*crease
            if z>8.62:
                fullness=.045*(1+cos(4.1*z-.88*a))*max(0,cos(a))
            x,y,_=body_surface(z,a,fullness)
            hem=.13*(1+.84*cos(2*phase))*max(0,1-z/.75)
            row.append((x,y,z+hem))
        rows.append(row)
    skirt.loft(rows,ivory)

    # The rolled hems follow the load from the belt to the left and right
    # ankles. The central chiton is visible between the two overskirt panels.
    for side in (-1,1):
        rows=[]
        for j in range(21):
            t=j/20
            outer=[]; reverse=[]
            for k in range(19):
                u=k/18
                hem=.17+.16*sin(pi*u)+.22*u*u
                z=hem*(1-t)+8.39*t
                a=side*((.14+1.47*u)*(1-t)+(.12+.84*u)*t
                    +.44*sin(pi*t)+.23*u*sin(t*tau))
                fold=abs(sin(pi*(2.46*u+.27*sin(t*pi))))**1.35
                relief=.12+.48*fold*(1-.39*t)
                relief*=max(.21,min(1,(1-t)*12))
                xx,yy,_=body_surface(z,a,relief)
                outer.append((xx,yy,z))
                xx,yy,_=body_surface(z,a,relief-.105)
                reverse.append((xx,yy,z+.018))
            rows.append(outer+reverse[::-1])
        fabric.loft(rows,ivory)

    # Real cross-over bodice panels sit under the golden neckline.
    for side,dr in [(-1,.065),(1,.11)]:
        rows=[]
        for j in range(19):
            t=j/18; front=[]; back=[]
            for k in range(13):
                u=k/12
                z=8.64+3.42*t
                a=side*((-.36+.93*u)*(1-t)+(.27+.98*u)*t)
                r=dr+.082*sin(pi*u)+.11*max(0,1-u/.26)*sin(pi*t)
                front.append(body_surface(z,a,r))
                back.append(body_surface(z,a,r-.07))
            rows.append(front+back[::-1])
        fabric.loft(rows,ivory)

    # Two folded ivory sections cross the fitted bodice below the gold collar.
    under=material("Warden • folded alabaster",(212,196,168))
    cloth_point=fit_to_fabric(skirt,fabric)
    for side in [-1,1]:
        rows=[]
        for i in range(15):
            t=i/14;row=[]
            a=side*(.014+1.14*t)
            center=9.24+1.95*t+.18*sin(t*pi)
            h=.37*max(.15,sin(t*pi)**.70)
            for k in range(7):
                u=k/6
                row.append(cloth_point(center+(2*u-1)*h,a,.048+.114*sin(pi*u)))
            rows.append(row+[(x*.997,y*.997,z+.019) for x,y,z in row[::-1]])
        fabric.loft(rows,ivory if side==1 else under)

    # The collar is fitted to the finished bodice. Its smooth V is visible
    # continuously across the crossover folds and around both shoulders.
    collar_point=fit_to_fabric(skirt,fabric)
    rows=[]
    for u in [0,.07,.21,.51,.74,.93,1]:
        ring=[]
        for k in range(72):
            a=tau*k/72; front=max(0,cos(a)); side=abs(sin(a))
            back=max(0,-cos(a))
            inner=12.285-.36*front**2-.08*back
            lower=12.19-1.47*front**1.8*(1-.58*side)-.26*back
            z=inner*(1-u)+lower*u
            rad=.10+.048*sin(pi*u)+.035*u
            ring.append(collar_point(z,a,rad))
        rows.append(ring)
    trim.loft(rows,gold,caps=False)
    trim.loft([rows[-1],[(x*.976,y*.976,z+.009) for x,y,z in rows[-1]]],gold,caps=False)
    # A faceted lozenge fastens the V at the center.
    gem_z=10.70
    gem=[]
    for angle,z in [(0,gem_z-.22),(-.115,gem_z),(0,gem_z+.23),(.115,gem_z)]:
        gem.append(collar_point(z,angle,.175))
    trim.loft([gem,[(x*.80,y-.052,gem_z+(z-gem_z)*.80) for x,y,z in gem],
               [(x*.12,y-.15,gem_z+(z-gem_z)*.12) for x,y,z in gem]],gold)

    # Split gold-edged panels fold from the center fastening onto each hip.
    for side in [-1,1]:
        rows=[]; edging=[]
        for k in range(26):
            u=k/25
            a=side*(.12+1.50*u)
            hem=8.23-2.38*u-.17*sin(pi*u)
            row=[]
            for j in range(8):
                t=j/7
                z=hem*(1-t)+8.58*t
                rad=.2+.19*sin(pi*u)+.14*sin(pi*t)
                row.append(body_surface(z,a,rad))
            rows.append(row+[(x*.977,y*.977,z+.021) for x,y,z in row[::-1]])
            edging.append([body_surface(hem+dz,a,.26+.20*sin(pi*u)+rr)
                            for dz,rr in [(0,0),(.045,.03),(.22,.034),(.29,0)]])
        fabric.loft(rows,ivory)
        trim.loft(edging,gold,closed=False,caps=False)

    # Waist band, embossed circular clasp, and broad central stole.
    belt_point=fit_to_fabric(skirt,fabric)
    rings=[[] for k in range(4)]
    for k in range(64):
        a=k*tau/64
        axis=Vector((sin(a),-cos(a),0))
        body_center=Vector((-.045,.0,0))
        radius=max((Vector(belt_point(8.22+.061*i,a,0))-body_center).dot(axis) for i in range(9))
        for row,(z,rad) in zip(rings,[(8.25,.046),(8.30,.088),(8.64,.088),(8.69,.046)]):
            pt=body_center+axis*(radius+rad)
            row.append((pt.x,pt.y,z-.035*cos(a)))
    trim.loft(rings,gold)
    belt_y=rings[1][0][1]-.015
    dark_gold=material("Warden • buckle recess",(154,108,44),.37,.55)
    for r,depth,y,material_here in [(.39,.09,belt_y-.01,gold),(.30,.064,belt_y-.075,dark_gold),
                                    (.24,.065,belt_y-.115,gold)]:
        ellipsoid(trim,material_here,(-.04,y,8.45),(r,depth,r),sides=22)
    rows=[]
    for j in range(23):
        t=j/22
        z=3.48+4.79*t
        xcenter=-.05-.13*sin(pi*t)
        half=.38+.027*(1-t)
        front=[];back=[]
        for k in range(13):
            u=2*k/12-1
            x=xcenter+u*half
            xx,yy,w,d=interpolate(DRESS_SECTIONS,z)
            offset=.19+.17*(1-t)+.08*sin(.85*pi*t)+.032*cos(2*pi*u)
            y=yy-d*sqrt(max(0,1-((x-xx)/w)**2))-offset
            end=(1-t)**5*(.13*abs(u)+.055*cos(u*pi*4))
            front.append((x,y,z+end));back.append((x,y+.065,z+end+.01))
        rows.append(front+back[::-1])
    trim.loft(rows,gold)
    for side in (-1,1):
        ellipsoid(skirt,ivory,(side*1.31,-1.31,.24),(.43,.80,.245),sides=18)


def cloak(cloth,ivory):
    # A narrow back mantle descends nearly vertically from the shoulders,
    # ending in two long, tapered corners beside the hips.
    rows=[]
    for j in range(24):
        t=j/23
        front=[];back=[]
        for k in range(31):
            u=2*k/30-1
            edge=abs(u)
            width=1.96+.17*(1-t)+.14*sin(pi*t)
            x=.12+u*width
            y=.52+.68*(1-u*u)+.12*cos(4*pi*u+t)*sin(.84*pi*t)
            y-=.71*edge**2.7
            z=(4.9+.65*(1-edge)+.26*cos(pi*u*3))*(1-t)+(11.80+.16*(1-edge))*t
            front.append((x,y-.08,z))
            back.append((x,y+.11,z+.025))
        rows.append(front+back[::-1])
    cloth.loft(rows,ivory)


def arm_cuff(cloth,metal,ivory,gold,center,axis,length,radius):
    axis=Vector(axis).normalized()
    h=axis.cross(Vector((0,1,0))).normalized(); v=axis.cross(h).normalized()
    center=Vector(center)
    def row(distance,r):
        return [center+axis*distance+(h*cos(k*tau/32)+v*sin(k*tau/32)*.95)*r
                for k in range(32)]
    cloth.loft([row(-length*.5,radius*.88),row(-length*.17,radius),
                row(length*.43,radius*1.02),row(length*.49,radius)],ivory,caps=False)
    metal.loft([row(length*.28,radius*.998),row(length*.31,radius*1.065),
                row(length*.64,radius*1.055),row(length*.67,radius*.96)],gold,caps=False)


def arms(part, cloth, trim, gold, ivory):
    # Upper arm nearly horizontal, elbow lowered, forearm raised in blessing.
    upper=[(.9,.02,11.59,.46,.39),(1.53,.04,11.70,.64,.59),
           (2.18,.07,11.59,.59,.52),(2.91,.04,11.44,.50,.44),
           (3.65,.00,11.42,.43,.39),(4.01,-.05,11.52,.39,.37),
           (4.35,-.17,12.00,.40,.38),(4.75,-.24,12.73,.39,.36),
           (5.16,-.29,13.49,.30,.28),(5.58,-.34,14.08,.225,.22)]
    sweep(part,ivory,upper,sides=16)
    arm_cuff(cloth,trim,ivory,gold,(2.38,.06,11.56),(1,0,-.1),1.57,.65)

    wrist=jar_point(.32,2.48,.115)
    lower=[(-.78,.05,11.49,.41,.36),(-1.4,.03,11.58,.62,.57),
           (-1.92,.02,11.32,.57,.52),(-2.31,.00,10.91,.52,.47),
           (-2.60,-.05,10.57,.46,.40),(-2.87,-.28,10.28,.41,.35),
           (-2.96,-.74,10.25,.39,.37),(*wrist,.245,.218)]
    sweep(part,ivory,lower,sides=16)
    arm_cuff(cloth,trim,ivory,gold,(-1.94,.015,11.14),(-.67,-.07,-.74),1.21,.62)

    # The upward-facing palm is a shallow cup. Separate finger ends arc in
    # the same relaxed direction, with a clear notch between thumb and index.
    p=Vector((5.55,-.35,14.05)); along=Vector((.79,-.1,.60)).normalized()
    across=Vector((.33,-.84,-.52)); across=(across-along*across.dot(along)).normalized()
    n=along.cross(across).normalized()
    def frame(x,y,z):return p+across*x+n*y+along*z
    sweep(part,ivory,[(0,0,-.13,.20,.18),(.01,0,.12,.235,.19),(.02,.01,.36,.34,.19),
                      (.02,.0,.61,.36,.165),(0,.02,.77,.285,.13)],transform=frame,sides=14)
    for i,(xx,rad) in enumerate([(-.243,.094),(-.075,.105),(.097,.095),(.24,.080)]):
        end=Vector([(6.69,-.83,15.34),(6.85,-.63,15.39),(6.90,-.44,15.22),(6.81,-.24,15.04)][i])
        start=frame(xx,.02,.65)
        pts=[]
        for t,r in [(0,1),(.39,.97),(.72,.83),(1,.36)]:
            q=start.lerp(end,t);q.x+=.09*sin(t*pi);q.z-=.10*sin(t*pi)
            pts.append((*q,rad*r,rad*r*.86))
        sweep(part,ivory,pts,sides=10)
    sweep(part,ivory,[(5.72,-.42,14.23,.148,.138),(5.83,-.51,14.43,.134,.119),
                      (5.83,-.58,14.69,.116,.105),(5.88,-.61,14.86,.091,.078),
                      (5.96,-.60,14.95,.042,.043)],sides=11)

    # The lower palm rests directly on the vessel; its ends follow the surface.
    rows=[]
    for j in range(8):
        t=j/7;out=[];back=[]
        for k in range(11):
            u=k/10
            angle=2.48+.24*t+(2*u-1)*(.09+.14*sin(t*pi*.85))
            s=.32+.155*t-.012*u*t
            out.append(jar_point(s,angle,.10+.15*sin(pi*u)))
            back.append(jar_point(s,angle,.013))
        rows.append(out+back[::-1])
    part.loft(rows,ivory)
    for k,(end,r) in enumerate([(.657,.087),(.672,.098),(.655,.092),(.615,.080)]):
        pts=[]
        for t,w in [(0,1),(.37,.96),(.71,.82),(1,.42)]:
            angle=2.56+.09*k+.28*t
            q=jar_point(.462+t*(end-.462),angle,.083+.025*sin(pi*t))
            pts.append((*q,r*w,r*w*.87))
        sweep(part,ivory,pts,sides=10)
    pts=[]
    for s,a,r in [(.36,2.39,.124),(.40,2.31,.120),(.46,2.29,.106),(.51,2.36,.08),(.52,2.41,.04)]:
        pts.append((*jar_point(s,a,.097),r,r*.84))
    sweep(part,ivory,pts,sides=10)


JAR_PROFILE=[(0,.40),(.05,.61),(.11,.70),(.18,1.01),(.29,1.30),
             (.39,1.45),(.47,1.49),(.55,1.44),(.65,1.29),(.74,1.11),
             (.81,.87),(.86,.82),(.91,.80),(.94,.93),(.98,.96),(1,.94)]


def jar_surface(t,angle,radius):
    # The belly leans into the guardian's supporting arm. The short neck
    # turns outward so the circular hollow reads frontally from the courtyard.
    bottom=Vector((-1.58,-.52,9.92))
    lip=Vector((-4.00,-4.13,7.55))
    barrel=(lip-bottom).normalized()
    face=Vector((-.45,-.88,-.13)).normalized()
    blending=max(0,min(1,(t-.53)/.40))
    blending=blending*blending*(3-2*blending)
    axis=barrel.lerp(face,blending).normalized()
    h=Vector((1,0,0)); h=(h-axis*h.dot(axis)).normalized()
    v=axis.cross(h).normalized()
    p=bottom.lerp(lip,t)
    p.x-=.075*sin(pi*t)
    p.z+=.17*sin(pi*t)
    return p+radius*(h*cos(angle)+v*sin(angle))


def jar_point(t,angle,offset):
    return jar_surface(t,angle,interpolate(JAR_PROFILE,t)[0]+offset)


def vessel(jar, mount, clay, shade, gold):
    def section(t,r):
        return [jar_surface(t,k*tau/48,r) for k in range(48)]
    jar.loft([section(t,r) for t,r in JAR_PROFILE]+[section(1.002,.74),section(.967,.71)],clay,caps=False)
    inset=material("Warden • unlit jug bore",(65,54,40))
    jar.loft([section(.966,.71),section(.90,.69),section(.79,.64),section(.73,.54),
              section(.68,.032)],inset,caps=False)
    # Gilded mouth and a single narrower course at the heel of the ivory jug.
    for t,rad,width in [(.135,.837,.040),(.962,.97,.079)]:
        mount.loft([section(t+dt,rad+dr) for dt,dr in
                    [(-width/2,-.010),(-width/2+.004,.036),(width/2-.004,.034),(width/2,-.014)]],
                   gold,caps=False)
    # The lower basin carries all the scene's ironwork. The urn stays plain.


def build_statue():
    """Create the editable figure and return (jug mouth, splash) in Blender XYZ."""
    from wardens_spring_portrait import build_portrait
    ivory=material("Warden • warm carved ivory",(221,207,183))
    locks=material("Warden • honed hair",(197,183,159))
    gold=material("Warden • antique gilding",(205,151,58),.34,.62)
    clay=material("Warden • amphora stone",(231,207,168))
    shade=material("Warden • carved shadow",(149,136,116))
    skin=Carving("Warden_Goddess")
    skirt=Carving("Warden_Chiton")
    pleats=Carving("Warden_Folds")
    mantle=Carving("Warden_Cloak")
    hair=Carving("Warden_Hair")
    fittings=Carving("Warden_Gilding")
    jug=Carving("Warden_Amphora")
    dress(skirt,pleats,fittings,ivory,gold)
    cloak(mantle,ivory)
    arms(skin,skirt,fittings,gold,ivory)
    features=build_portrait(skin,hair,fittings,ivory,locks,gold,shade)
    vessel(jug,fittings,clay,shade,gold)
    for part in [skin,skirt,pleats,mantle,hair,fittings,jug]+([features] if features else []):
        obj=part.finish()
        # Bake the base elevation into the mesh so all origins agree with the basin.
        for vertex in obj.data.vertices:
            vertex.co.z+=FOOT_LEVEL
    return JUG_MOUTH, JUG_IMPACT
