"""Build the Crownfire Smithy FBX in forge-local studs, Blender Z up and front at -Y.

blender -b -P tools/blender/generate_crownfire_smithy.py -- --preview <png>
"""
import argparse
from math import cos, pi, sin, sqrt
from pathlib import Path
import random
import sys

import bpy
import bmesh
from mathutils import Vector
import numpy as np
import OpenImageIO as oiio

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
OUT = ROOT / "assets/models/facilities/crownfire_smithy"
MODEL = OUT / "CrownfireSmithy.fbx"
BLEND = ROOT / "assets-source/facilities/crownfire_smithy/CrownfireSmithy.blend"
RNG = random.Random(219)
MATERIALS = {}
TEXTURE_KIND = {}


def linear(v):
    a = np.asarray(v)
    return np.where(a <= .04045, a / 12.92, ((a + .055)/1.055)**2.4)


def material(name, color, rough=.72, metal=0, kind="stone"):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    rgba = (*linear(np.array(list(bytes.fromhex(color)))/255), 1.)
    b.inputs["Base Color"].default_value = rgba
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    m.diffuse_color = rgba
    MATERIALS[name] = m
    TEXTURE_KIND[name] = kind
    return m


def palette():
    groups = {
        "flag": ("5b5b65", "6d686b", "68656a", "64646d", "726d70"),
        "coping": ("535866", "62646e", "525360"),
        "ashlar": ("3f424a", "505159", "595a62", "474954", "55535b"),
        "firebrick": ("6d3324", "854532", "9c5035", "793e31"),
    }
    for group, colors in groups.items():
        for n, col in enumerate(colors):
            material(f"{group}{n}", col)
    for name, col, rough, met, kind in [
        ("grout", "35343d", .94, 0, "stone"), ("coal", "352826", .94, 0, "stone"),
        ("copper", "ab5635", .49, .70, "copper"), ("copper2", "994930", .55, .68, "copper"),
        ("copper3", "b26643", .45, .70, "copper"), ("copperDark", "6b382d", .55, .66, "copper"),
        ("brass", "c9944e", .40, .75, "brass"), ("gold", "e8b65e", .32, .75, "brass"),
        ("iron", "35363c", .52, .68, "iron"), ("steel", "858994", .38, .75, "iron"),
        ("wood", "82502f", .7, .03, "wood"), ("woodDark", "573720", .78, .01, "wood"),
        ("woodPale", "a47043", .67, .02, "wood"),
        ("heatOrange", "ff7019", .77, 0, "ember"), ("heatGold", "ffd267", .69, 0, "ember"),
        ("heatRed", "c23e0c", .80, .02, "ember"),
    ]:
        material(name, col, rough, met, kind)


class Part:
    """Collect disconnected solids of one architectural mesh, maintaining per-face materials."""
    def __init__(self, name):
        self.name = name
        self.verts = []
        self.faces = []
        self.indices = []
        self.slots = []

    def shape(self, verts, faces, mat):
        if isinstance(mat, str):
            mat = MATERIALS[mat]
        if mat not in self.slots:
            self.slots.append(mat)
        start = len(self.verts)
        self.verts.extend(verts)
        self.faces.extend(tuple(start+i for i in f) for f in faces)
        self.indices.extend([self.slots.index(mat)]*len(faces))

    def layers(self, rings, mat, cap=True):
        n = len(rings[0])
        faces = [tuple(reversed(range(n)))] if cap else []
        for i in range(len(rings)-1):
            for j in range(n):
                k = (j+1) % n
                faces.append((i*n+j,i*n+k,(i+1)*n+k,(i+1)*n+j))
        if cap:
            faces.append(tuple(range((len(rings)-1)*n,len(rings)*n)))
        self.shape([v for r in rings for v in r],faces,mat)

    def box(self, loc, size, mat, rotation=0):
        x,y,z = loc
        w,d,h = (v*.5 for v in size)
        self.layers([[(x+a*cos(rotation)-b*sin(rotation),y+a*sin(rotation)+b*cos(rotation),z+c)
                      for a,b in [(-w,-d),(w,-d),(w,d),(-w,d)]] for c in [-h,h]], mat)

    def rod(self, a, b, radius, mat, n=10, end_radius=None):
        a,b = Vector(a),Vector(b)
        axis = (b-a).normalized()
        side = axis.cross(Vector((0,0,1)) if abs(axis.z)<.9 else Vector((0,1,0))).normalized()
        other = axis.cross(side)
        rings = [[p+r*(cos(2*pi*k/n)*side+sin(2*pi*k/n)*other) for k in range(n)]
                 for p,r in [(a,radius),(b,radius if end_radius is None else end_radius)]]
        self.layers(rings,mat)

    def profile(self, outline, near, far, mat):
        self.layers([[(x,y,z) for x,z in outline] for y in (near,far)], mat)

    def finish(self, bevel=.028, *, preserve_winding=False):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.verts,[],self.faces)
        for slot in self.slots: mesh.materials.append(slot)
        for face,idx in zip(mesh.polygons,self.indices): face.material_index=idx
        if not preserve_winding:
            bm=bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
            bm.to_mesh(mesh)
            bm.free()
        mesh.update()
        obj=bpy.data.objects.new(self.name,mesh)
        bpy.context.collection.objects.link(obj)
        if bevel:
            mod=obj.modifiers.new("Dressed edges","BEVEL")
            mod.width=bevel
            mod.segments=1
            mod.harden_normals=True
            normals=obj.modifiers.new("Face weighted normals","WEIGHTED_NORMAL")
            normals.keep_sharp=True
            apply_modifiers(obj)
        return obj


def apply_modifiers(obj):
    if obj.modifiers:
        dg=bpy.context.evaluated_depsgraph_get()
        data=bpy.data.meshes.new_from_object(obj.evaluated_get(dg),preserve_all_data_layers=True,depsgraph=dg)
        obj.modifiers.clear()
        obj.data=data


def terrace():
    # Low mortar joints and individually bevelled flags make the bond legible from the gameplay camera.
    p=Part("Crown_Terrace")
    p.box((0,0,.19),(37.9,27.9,.38),"grout")
    for j in range(10):
        y=-12.36+j*2.745
        left=-18.70
        right=18.70
        phase=(j%2)*1.85
        cuts=[left]+[x for k in range(-8,9) if left+.8<(x:=k*4.4+phase+RNG.uniform(-.33,.33))<right-.8]+[right]
        for a,b in zip(cuts,cuts[1:]):
            p.box(((a+b)/2,y,.443),(b-a-.045,2.70,.174+RNG.uniform(-.012,.012)),f"flag{RNG.randrange(5)}")
    p.finish(.04)
    p=Part("Crown_Coping")
    for side in (-1,1):
        for k in range(8):
            p.box((side*18.50,-12.05+k*3.44,.39),(.93,3.39,.78),f"coping{k%3}")
        for k in range(10):
            p.box((-17.1+k*3.80,side*13.54,.37),(3.75,.92,.74),f"coping{(k+1)%3}")
        for y in (-13.49,-7.4,.50,8.5,13.48):
            p.box((side*18.5,y,.48),(1.01,.58,.80),"brass")
        for x in (-12,0,12):
            p.box((x,side*13.55,.42),(.40,1.0,.82),"brass")
    p.finish(.043)


def rect(x,y,z,w,d,clip):
    a,b=w/2,d/2
    return [(x+u,y+v,z) for u,v in [(-a+clip,-b),(a-clip,-b),(a,-b+clip),
        (a,b-clip),(a-clip,b),(-a+clip,b),(-a,b-clip),(-a,-b+clip)]]


def furnace():
    x,y=-10.5,9.6
    stone=Part("Crown_HearthStone")
    inset=Part("Crown_Refractory")
    metal=Part("Crown_HearthGrate")
    # The opening is a barrel vault; the arch has real depth all the way to a staggered brick back wall.
    face=5.35
    zc=2.96
    inner,outer=2.85,4.16
    for side in (-1,1):
        for j in range(3):
            h=(zc-.53)/3
            stone.box((x+side*(inner+outer)/2,face+2.35,.53+h*(j+.5)),
                      (outer-inner-.02,4.66,h-.035),f"ashlar{(j+(side+1))%5}")
        for j in range(5):
            h=1.36
            stone.box((x+side*4.94,face+3.4,.53+h*(j+.5)),(1.55,6.4,h-.04),f"ashlar{(j+2)%5}")
        stone.box((x+side*4.85,face+3.30,.81),(2.0,6.85,.58),"ashlar2")
    for j in range(11):
        a0=j*pi/11+.004
        a1=(j+1)*pi/11-.004
        am=(a0+a1)/2
        radius=outer+(.14 if j==5 else RNG.uniform(-.045,.045))
        outline=[(x+r*cos(a),zc+r*sin(a)) for r,a in
                 [(inner,a0),(inner,am),(inner,a1),(radius,a1),(radius,am),(radius,a0)]]
        stone.profile(outline,face-(.20 if j==5 else RNG.uniform(0,.07)),face+5.78,f"ashlar{(j*3)%5}")
    # The spandrel behind the voussoirs follows their curve; the firebox stays open below it.
    for j in range(10):
        a0,a1=j*pi/10,(j+1)*pi/10
        aa,bb=(x+outer*cos(a0),zc+outer*sin(a0)),(x+outer*cos(a1),zc+outer*sin(a1))
        stone.profile([aa,bb,(bb[0],7.53),(aa[0],7.53)],face+.16,face+5.60,f"ashlar{(j+2)%5}")
    stone.box((x,9.59,7.65),(10.8,7.7,1.05),"ashlar0")
    stone.box((x,9.6,.92),(9.8,7.8,.76),"ashlar1")
    for k in range(6):
        inset.box((x-2.66+k*1.07,8.8,1.33), (1.04,5.8,.31),f"firebrick{k%4}")
    for j in range(6):
        zz=1.5+j*.83
        cuts=[-3.4,-1.95,-.02,1.86,3.4] if j%2 else [-3.4,-2.78,-.95,1,2.86,3.4]
        for a,b in zip(cuts,cuts[1:]):
            inset.box((x+(a+b)/2,11.68,zz),(b-a-.025,.75,.805),f"firebrick{RNG.randrange(4)}")
    for s in (-1,1):
        for j in range(3):
            for k in range(4):
                inset.box((x+s*2.77,6.72+1.32*k,1.55+j*.82),(.29,1.29,.785),f"firebrick{RNG.randrange(4)}")
    # Black grate and hand-set coals, directly under the existing ember emitter.
    metal.box((x,6.48,1.19),(5.62,.54,.45),"iron")
    metal.box((x,6.58,2.12),(5.65,.27,.27),"iron")
    for k in range(9):
        bx=x-2.54+k*.635
        metal.box((bx,6.5,1.69),(.24,.29,1.26),"iron")
        metal.rod((bx,6.49,1.21),(bx,9.9,1.75),.11,"iron",7)
    coals=Part("Crown_Firebed")
    for j in range(5):
        for i in range(8):
            cx=x-2.14+i*.60+RNG.uniform(-.15,.15)
            cy=6.95+j*.67+RNG.uniform(-.2,.2)
            radius=RNG.uniform(.36,.55)
            mid=1.56+RNG.uniform(0,.27)
            if j>0 and 1<i<7: mid+=.25
            sides=7
            angles=[(k+RNG.uniform(-.15,.15))*2*pi/sides for k in range(sides)]
            rings=[[(cx+rr*cos(a),cy+rr*sin(a)*.83,mid+dz+RNG.uniform(-.07,.07)) for a in angles]
                   for rr,dz in [(radius*.70,-.23),(radius,.03),(radius*.58,.30)]]
            coals.layers(rings,RNG.choices(["heatRed","heatGold","heatOrange","coal"],[2,3,5,2])[0])
    stone.finish(.055)
    inset.finish(.034)
    metal.finish(.027)
    coals.finish(.018)

    hood=Part("Crown_CopperHood")
    trim=Part("Crown_CopperBands")
    rivets=Part("Crown_HoodRivets")
    levels=[(7.66,11.60,8.88,1.22),(8.31,11.78,9.02,1.26),(8.96,11.55,8.82,1.25),
            (12.38,5.40,4.94,.52),(13.12,5.04,4.52,.46),(16.93,4.40,3.96,.38),
            (17.16,4.35,3.91,.37),(21.58,3.88,3.53,.32)]
    for j,(start,end) in enumerate(zip(levels,levels[1:])):
        z,w,d,c=start
        zz,ww,dd,cc=end
        lower,upper=rect(x,y,z,w,d,c),rect(x,y,zz,ww,dd,cc)
        for n in range(8):
            k=(n+1)%8
            quad=[lower[n],lower[k],upper[k],upper[n]]
            hood.shape(quad,[(0,1,2,3)],["copper","copper2","copper3","copper2"][n%4])
            if j in (2,4,6):
                # Forged standing seams tracing the actual corners of each tapered panel.
                trim.rod(lower[n],upper[n],.060 if j!=2 else .095,"copperDark",7)
                if j==2:
                    for pos in (.16,.42,.7):
                        u=Vector(lower[n]).lerp(Vector(upper[n]),pos)
                        rivets.rod(u,u+Vector((u.x-x,u.y-y,.05)).normalized()*.085,.094,"brass",7)
    def band(z,w,d,ch,depth,mat):
        lower=rect(x,y,z,w,d,ch)
        upper=rect(x,y,z+depth,w-.035,d-.035,ch)
        trim.layers([lower,upper],mat,False)
        for n in range(8):
            a,b=Vector(lower[n]),Vector(lower[(n+1)%8])
            side=(b-a).cross(Vector((0,0,1))).normalized()
            count=max(1,round((a-b).length/1.34))
            for k in range(count):
                v=a.lerp(b,(k+.5)/count)+Vector((0,0,depth*.52))
                rivets.rod(v,v+side*.085,.113,"gold",8,.083)
    for v in [(7.69,11.79,9.02,1.24,.62,"brass"),(12.49,5.54,5.02,.54,.45,"brass"),
              (16.87,4.57,4.14,.40,.40,"brass"),(21.48,4.21,3.89,.38,.54,"brass")]:
        band(*v)
    # A real open chimney rim; the calibration/live glow emitter is centered in its throat.
    outer_top=rect(x,y,22.02,4.175,3.855,.38)
    inner_top=rect(x,y,22.02,3.52,3.20,.28)
    trim.layers([outer_top,inner_top],"brass",False)
    trim.layers([inner_top,rect(x,y,20.58,3.40,3.08,.26)],"copperDark",False)
    trim.box((x,y,20.55),(3.4,3.1,.1),"iron")
    # The hood's individual sheets face out, the rim faces up, and its liner
    # faces into the flue. An open surface has no volume to infer this from.
    hood.finish(0,preserve_winding=True)
    trim.finish(.015,preserve_winding=True)
    rivets.finish(0)

    # Applied cast crown, on a chamfered dark escutcheon in front of the central voussoir.
    badge=Part("Crown_Crest")
    by=5.00
    outline=[(-1.20,7.50),(1.20,7.50),(.92,6.35),(0,6.12),(-.92,6.35)]
    badge.profile([(x+xx,zz) for xx,zz in outline],by-.1,by+.16,"brass")
    badge.profile([(x+.91*xx,6.89+(zz-6.89)*.86) for xx,zz in outline],by-.14,by+.03,"iron")
    crown=[(-.96,7.14),(-.58,6.96),(-.44,7.13),(-.14,6.98),(0,7.43),(.24,6.99),
           (.53,7.17),(.58,6.97),(.95,7.16),(.71,6.60),(-.70,6.60)]
    badge.profile([(x+xx,zz) for xx,zz in crown],by-.29,by-.13,"gold")
    badge.box((x,by-.24,6.59),(1.48,.24,.13),"brass")
    badge.finish(.021)


def smith_tools():
    # Low rack, hanging blacksmith's tongs, poker and cross-peen at the back of the terrace.
    rack=Part("Crown_Toolrack")
    x,y=3.7,11.40
    for s in (-1,1):
        sx=x+s*2.90
        rack.box((sx,y,2.52),(.37,.42,4.0),"wood")
        rack.box((sx,y,.67),(.61,1.34,.29),"woodDark")
        rack.box((sx,y,4.52),(.51,.53,.28),"brass")
        rack.box((sx,y,1.47),(.44,.47,.25),"brass")
    rack.box((x,y,4.04),(5.82,.34,.44),"woodPale")
    rack.box((x,y,1.57),(5.72,.30,.43),"wood")
    for index,delta in enumerate([-1.84,-.61,.63,1.82]):
        tx=x+delta
        rack.rod((tx,y+.01,4.16),(tx,y-.42,4.16),.105,"brass",8)
        fy=y-.5
        if index in (0,1,3):
            for s in (-1,1):
                spine=[(tx+s*.15,fy,4.35),(tx+s*.29,fy,4.04),(tx+s*.23,fy,3.82),
                       (tx,fy,3.62),(tx+s*.14,fy,3.28),(tx+s*.24,fy,2.01+.15*index)]
                for a,b in zip(spine,spine[1:]): rack.rod(a,b,.077,"steel" if index==1 else "iron",7)
            rack.rod((tx,fy-.065,3.61),(tx,fy+.105,3.61),.115,"brass",8)
        else:
            rack.rod((tx,fy,2.05),(tx,fy,4.14),.11,"woodPale",10)
            rack.box((tx,fy,3.87),(.81,.36,.32),"steel")
    rack.finish(.013)

    bench=Part("Crown_Workbench")
    x,y=11.25,10.60
    for s in (-1,1):
        for t in (-1,1):
            bx,by=x+s*2.82,y+t*.92
            bench.box((bx,by,1.69),(.44,.48,2.34),"woodDark")
            bench.box((bx,by,2.59),(.45,.50,.28),"brass")
        bench.box((x+s*2.83,y,1.12),(.32,2.11,.34),"wood")
    bench.box((x,y-1.12,2.58),(5.82,.20,.47),"wood")
    bench.box((x,y,1.14),(5.82,.35,.32),"wood")
    for k in range(4):
        bench.box((x,y+(k-1.5)*.64,2.94),(6.65,.62,.32),"woodPale" if k==1 else "wood")
    for s in (-1,1):
        for t in (-1,1):
            bench.rod((x+s*2.83,y+t*.92,3.09),(x+s*2.83,y+t*.92,3.12),.062,"iron",7)
    bench.box((x-.74,y+.12,3.44),(2.0,1.03,.64),"woodDark")
    bench.box((x-.74,y+.12,3.81),(2.13,1.10,.17),"wood")
    for s in (-1,1):
        bench.box((x-.74+s*.79,y+.12,3.87),(.12,1.12,.12),"brass")
        bench.box((x-.74+s*.79,y-.42,3.50),(.12,.07,.71),"brass")
    bench.box((x-.74,y-.47,3.50),(.26,.10,.30),"brass")
    bx=x+1.72
    bench.rod((bx,y,3.12),(bx,y,3.95),.40,"brass",12,.48)
    bench.rod((bx,y,3.93),(bx,y,3.96),.40,"iron",12)
    for i in range(5):
        a=i*2.4
        bench.rod((bx+.14*cos(a),y+.14*sin(a),3.83),(bx+.52*cos(a),y+.46*sin(a),4.68+.17*sin(a)),.043,"steel",7)
    bench.finish(.035)

    barrel=Part("Crown_Barrel")
    bx,by=16.60,10.4
    profile=[(.54,.96),(.73,1.06),(1.39,1.23),(2.21,1.24),(2.77,1.11),(3.08,1.00)]
    for k in range(14):
        a0=k*2*pi/14+.007
        a1=(k+1)*2*pi/14-.007
        # Staves with real, narrow joins even after texture export.
        rings=[[(bx+rr*cos(a),by+rr*sin(a),zz) for rr,a in [(r-.13,a0),(r,a0),(r,a1),(r-.13,a1)]]
               for zz,r in profile]
        barrel.layers(rings,"wood" if k%3 else "woodPale")
    for zz,r in [(1.04,1.18),(2.51,1.205),(2.99,1.06)]:
        barrel.rod((bx,by,zz-.085),(bx,by,zz+.085),r,"brass",14)
    barrel.rod((bx,by,3.00),(bx,by,3.06),.96,"woodDark",14)
    barrel.finish(.022)

    for s in (-1,1):
        lamp=Part("Crown_CornerLamp_"+("Left" if s<0 else "Right"))
        lx,ly=s*16.5,-11.4
        lamp.box((lx,ly,.67),(1.94,1.88,.28),"ashlar2")
        lamp.box((lx,ly,.88),(1.63,1.60,.23),"iron")
        lamp.box((lx,ly,1.30),(1.27,1.18,.76),"heatGold")
        for t in (-1,1):
            for u in (-1,1):
                lamp.rod((lx+t*.68,ly+u*.65,.95),(lx+t*.53,ly+u*.48,1.79),.091,"brass",8)
            lamp.box((lx+t*.62,ly,1.31),(.07,1.18,.081),"brass")
            lamp.box((lx,ly+t*.59,1.31),(1.27,.08,.081),"brass")
        lamp.box((lx,ly,1.81),(1.22,1.12,.17),"brass")
        lamp.box((lx,ly,1.91),(.84,.75,.04),"heatGold")
        lamp.finish(.022)


def noise(side,freq,rng):
    grid=rng.normal(0,1,(freq+1,freq+1))
    x=np.arange(side)*freq/side
    ind=x.astype(int)
    t=x-ind
    t=t*t*(3-2*t)
    a=grid[ind[:,None],ind]*(1-t)+grid[ind[:,None],ind+1]*t
    b=grid[ind[:,None]+1,ind]*(1-t)+grid[ind[:,None]+1,ind+1]*t
    return a*(1-t[:,None])+b*t[:,None]


def png(path, data):
    data=np.ascontiguousarray(data,dtype=np.uint8)
    out=oiio.ImageOutput.create(str(path))
    spec=oiio.ImageSpec(data.shape[1],data.shape[0],data.shape[2],oiio.UINT8)
    if not out.open(str(path),spec) or not out.write_image(data) or not out.close():
        raise RuntimeError(oiio.geterror())


def make_atlas(objects, *, output_dir=OUT, prefix="Crownfire", material_name="Crownfire forged metal and dressed stone"):
    originals=sorted({s.material for o in objects for s in o.material_slots if s.material},key=lambda m:m.name)
    cols=int(np.ceil(np.sqrt(len(originals))))
    dim=2048
    cell=dim//cols
    rgb=np.zeros((dim,dim,3),np.uint8)
    metal=np.zeros((dim,dim,1),np.uint8)
    rough=metal.copy()
    normal=np.full((dim,dim,3),128,np.uint8)
    normal[:,:,2]=255
    y,x=np.mgrid[:cell,:cell]/cell
    lookup={}
    for index,mat in enumerate(originals):
        bs=mat.node_tree.nodes.get("Principled BSDF") if mat.use_nodes else None
        lin=np.array(bs.inputs["Base Color"].default_value[:3] if bs else mat.diffuse_color[:3])
        color=np.where(lin<=.0031308,lin*12.92,1.055*lin.clip(0,1)**(1/2.4)-.055)*255
        r=bs.inputs["Roughness"].default_value if bs else mat.roughness
        m=bs.inputs["Metallic"].default_value if bs else mat.metallic
        kind=TEXTURE_KIND.get(mat.name)
        if kind is None:
            kind="wood" if any(k in mat.name.lower() for k in ("wood","stave","oak","leather","hide","grain")) else ("iron" if m>.25 else "stone")
        rng=np.random.default_rng(17+index)
        low=noise(cell,5,rng)
        fine=noise(cell,36,rng)
        speck=rng.normal(0,1,(cell,cell))
        patina=noise(cell,12,rng)*.65+low*.8+fine*.40
        varying=.095*low+.07*fine+.035*speck
        tint=np.ones((cell,cell,3))
        bump=.50*fine+.30*speck
        if kind=="wood":
            warp=.60*np.sin(y*9+low*.55)+.5*patina
            rings=np.sin(2*pi*x*14+warp*3)
            veins=np.clip((-rings-.40)*1.20,0,1)
            varying=.065*patina+.045*fine+.04*speck-.14*veins+.03*np.sin(x*83*pi+warp)
            bump+=veins
        elif kind=="copper":
            oxidation=np.maximum(patina-.50,0)*.13
            tint[:,:,0]-=oxidation*.53
            tint[:,:,1]+=oxidation*.65
            tint[:,:,2]+=oxidation*.95
            marks=np.exp(-((np.sin((x+.18*y)*22*pi+low*.4))/.085)**2)
            varying=.081*low+.076*fine+.036*speck+.045*marks
            bump+=.95*low+.55*marks
        elif kind in ("brass","iron"):
            marks=np.exp(-((np.sin((x+y*.29)*43*pi+low*.18))/.09)**2)
            varying=.065*low+.042*fine+.031*speck+.055*marks
        elif kind=="stone":
            flecks=np.maximum(fine+speck*.46-1,0)*.070
            varying=.066*low+.046*fine+.026*speck+flecks
            bump*=.40
        else:
            varying=.075*low+.14*fine
        ry,cx=divmod(index,cols)
        box=np.s_[ry*cell:(ry+1)*cell,cx*cell:(cx+1)*cell]
        rgb[box]=np.clip(color[None,None,:]*(1+varying[:,:,None])*tint,0,255)
        metal[box]=int(255*m)
        rough[box]=np.clip((r+.032*fine+.018*speck)*255,0,255)[:,:,None]
        dy,dx=np.gradient(bump)
        normals=np.stack((-dx*.32,dy*.32,np.ones_like(dx)),axis=2)
        normals/=np.linalg.norm(normals,axis=2)[:,:,None]
        normal[box]=(normals*.5+.5)*255
        lookup[mat]=(cx,ry)
    atlas=material(material_name,"ffffff",.5,0)
    bs=atlas.node_tree.nodes.get("Principled BSDF")
    for suffix,channel,data in [("Color","Base Color",rgb),("Roughness","Roughness",rough),
                                ("Metalness","Metallic",metal),("Normal","Normal",normal)]:
        path=output_dir/(prefix+"_"+suffix+".png")
        png(path,data)
        im=bpy.data.images.load(str(path),check_existing=True)
        if channel!="Base Color": im.colorspace_settings.name="Non-Color"
        im.pack()
        n=atlas.node_tree.nodes.new("ShaderNodeTexImage")
        n.image=im
        result=n.outputs["Color"]
        if channel=="Normal":
            norm=atlas.node_tree.nodes.new("ShaderNodeNormalMap")
            norm.inputs["Strength"].default_value=.46
            atlas.node_tree.links.new(result,norm.inputs["Color"])
            result=norm.outputs["Normal"]
        atlas.node_tree.links.new(result,bs.inputs[channel])

    for obj in objects:
        if obj.data.users>1: obj.data=obj.data.copy()
        me=obj.data
        old=list(me.materials)
        while me.uv_layers: me.uv_layers.remove(me.uv_layers[0])
        layer=me.uv_layers.new(name=prefix+"UV")
        coords=np.array([list(obj.matrix_world@v.co) for v in me.vertices])
        for poly in me.polygons:
            source=old[poly.material_index]
            cx,ry=lookup[source]
            xyz=coords[list(poly.vertices)]
            normal_world=obj.matrix_world.to_3x3().inverted_safe().transposed()@poly.normal
            axis=np.argmax(np.abs(normal_world[:]))
            v1,v2=[(1,2),(0,2),(0,1)][axis]
            data=xyz[:,[v1,v2]]
            # Keep a coherent brush grain across smooth surfaces and connected bevels.
            center=data.mean(axis=0)
            stretch=np.array([4.8,7.0]) if TEXTURE_KIND.get(source.name)=="wood" else np.array([7.0,7.0])
            ext=np.ptp(data,axis=0)
            scale=max(1.,float(np.max(ext/stretch)))*1.22
            shift=np.sin(np.floor(center*.32)@np.array([[23.11,17.9],[3.73,19.92]]))*.09
            local=.50+(data-center)/stretch/scale+shift
            uv=np.clip(local,.018,.982)
            for j,li in enumerate(poly.loop_indices):
                layer.data[li].uv=((cx+uv[j,0])*cell/dim,1-(ry+1-uv[j,1])*cell/dim)
            poly.material_index=0
        me.materials.clear()
        me.materials.append(atlas)


def landmark(name,xyz):
    p=Part(name)
    p.box(xyz,(.11,.11,.11),"iron")
    obj=p.finish(0)
    obj.display_type="WIRE"
    obj.hide_render=True


def export():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.fbx(filepath=str(MODEL),use_selection=True,object_types={"MESH"},
        axis_forward="-Z",axis_up="Y",apply_unit_scale=True,apply_scale_options="FBX_SCALE_UNITS",
        bake_anim=False,use_mesh_modifiers=True,mesh_smooth_type="FACE",path_mode="COPY",embed_textures=True)


def showcase(path):
    from mathutils import Matrix
    import json
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(MODEL),use_image_search=False)
    scene=bpy.context.scene
    imported=[o for o in scene.objects if o.type=="MESH"]
    tris={}
    for obj in imported:
        obj.data.calc_loop_triangles()
        tris[obj.name]=len(obj.data.loop_triangles)
        if obj.name in {"Crown_Origin","Crown_Right","Crown_Front"}:
            obj.hide_render=True
        if obj.name.startswith("Crown_Rune_"):
            obj.data.materials.clear()
            obj.data.materials.append(material("Showcase compass bronze "+obj.name,"8b6338",.47,.59))
    assert len([n for n in tris if n.startswith("Crown_Pedestal_")])==6
    assert len([n for n in tris if n.startswith("Crown_Rune_")])==6
    assert max(tris.values())<20000,tris
    embedded=[im.name for im in bpy.data.images if im.packed_file]
    assert len(embedded)==4,embedded
    print("FBX reimport",len(tris),sum(tris.values()),"triangles; largest",max(tris,key=tris.get),max(tris.values()),embedded)

    def append_meshes(file,transform):
        with bpy.data.libraries.load(str(file),link=False) as (data,dest):
            dest.objects=list(data.objects)
        for o in dest.objects:
            if o and o.type=="MESH":
                scene.collection.objects.link(o)
                o.matrix_world=transform @ o.matrix_world
    append_meshes(ROOT/"assets/models/facilities/fortress_castle_v2/fortress_castle_v2.blend",
                  Matrix.Translation((-38,-33,0))@Matrix.Diagonal((1,1,.72,1)))
    append_meshes(ROOT/"assets-source/facilities/watchtower_blue/WatchtowerBlueCourtyard.blend",
                  Matrix.Translation((0,0,-.24)))

    # Representative rolled weapon is a game mesh and only exists in the presentation.
    data=json.loads((ROOT/"assets/models/weapons/iron_broadsword_mesh.json").read_text())
    verts=np.array(data["verts"])
    min_y,max_y=verts[:,1].min(),verts[:,1].max()
    scale=5.3/(max_y-min_y)
    coords=[(-.50+x*scale,-6.6+z*scale,4.08+(max_y-y)*scale) for x,y,z in verts]
    faces=np.array(data["tris"],dtype=int)
    if faces.min()==1: faces-=1
    sword=bpy.data.meshes.new("Rolled iron broadsword")
    sword.from_pydata(coords,[],faces.tolist())
    for name,color in [("Blade","a2a8b1"),("Guard","b98b4c"),("Grip","543c2c")]:
        sword.materials.append(material("Illustrative sword "+name,color,.34,.72))
    for poly in sword.polygons:
        height=np.mean(verts[list(poly.vertices),1])
        poly.material_index=0 if height>.46 else (2 if .10<height<.37 else 1)
    scene.collection.objects.link(bpy.data.objects.new("Illustrative rolled broadsword",sword))

    scene.world=bpy.data.worlds.new("Courtyard sky")
    scene.world.use_nodes=True
    scene.world.node_tree.nodes.get("Background").inputs[0].default_value=(.53,.67,.89,1)
    scene.world.node_tree.nodes.get("Background").inputs[1].default_value=.52
    def point(name,pos,energy,color,size=1):
        light=bpy.data.lights.new(name,"POINT")
        light.energy=energy
        light.color=color
        light.shadow_soft_size=size
        obj=bpy.data.objects.new(name,light)
        scene.collection.objects.link(obj)
        obj.location=pos
    def aim(obj,at):
        obj.rotation_euler=(Vector(at)-obj.location).to_track_quat("-Z","Y").to_euler()
    for pos,energy,size,color in [((-14,-18,32),13700,14,(1,.79,.62)),((19,-12,25),8200,14,(.74,.85,1)),
                                    ((1,15,29),14300,13,(1,.78,.55))]:
        bpy.ops.object.light_add(type="AREA",location=pos)
        light=bpy.context.object
        light.data.energy=energy
        light.data.color=color
        light.data.shape="DISK"
        light.data.size=size
        aim(light,(0,0,4))
    point("Hearth light",(-10.5,9.88,3.25),370,(1,.18,.02),1.2)
    point("Banked coals",(-10.5,7.55,2.01),45,(1,.32,.025),.80)
    point("Firelight on apron",(-10.5,5.6,1.75),140,(1,.38,.10),1.18)
    for side in (-1,1): point("Corner lantern",(side*16.5,-11.4,2.06),54,(1,.39,.09),.43)
    bpy.ops.object.camera_add(location=(0,-57,33))
    cam=bpy.context.object
    aim(cam,(0,0,6.85))
    cam.data.lens=41.6
    scene.camera=cam
    scene.render.engine="CYCLES"
    scene.cycles.samples=26
    scene.cycles.use_denoising=True
    try:
        preferences=bpy.context.preferences.addons["cycles"].preferences
        preferences.compute_device_type="OPTIX"
        preferences.refresh_devices()
        for device in preferences.devices: device.use=device.type=="OPTIX"
        if any(d.use for d in preferences.devices): scene.cycles.device="GPU"
    except RuntimeError:
        pass
    scene.render.resolution_x=1536
    scene.render.resolution_y=1024
    scene.render.resolution_percentage=100
    scene.render.image_settings.file_format="PNG"
    scene.render.filepath=str(path)
    bpy.ops.render.render(write_still=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview",type=Path)
    parser.add_argument("--preview-only",action="store_true")
    args=parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    if not args.preview_only:
        from crownfire_props import build_props
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.context.scene.unit_settings.system="METRIC"
        bpy.context.preferences.filepaths.save_version=0
        OUT.mkdir(parents=True,exist_ok=True)
        BLEND.parent.mkdir(parents=True,exist_ok=True)
        palette()
        terrace()
        furnace()
        smith_tools()
        build_props()
        bpy.context.view_layer.update()
        make_atlas([o for o in bpy.context.scene.objects if o.type=="MESH" and not o.name.startswith("Crown_Rune_")])
        for n,xyz in [("Origin",(0,0,0)),("Right",(10,0,0)),("Front",(0,-10,0))]:
            landmark("Crown_"+n,xyz)
        for im in bpy.data.images:
            if im.packed_file: im.filepath=bpy.path.relpath(im.filepath,start=str(BLEND.parent))
        bpy.ops.wm.save_as_mainfile(filepath=str(BLEND),compress=True)
        export()
    if args.preview:
        args.preview.parent.mkdir(parents=True,exist_ok=True)
        showcase(args.preview)


if __name__=="__main__":
    main()
