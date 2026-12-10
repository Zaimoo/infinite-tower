"""Build the Starwatch Drill Court in training-local studs and render the exported FBX."""
import argparse
from math import atan2, ceil, cos, hypot, pi, radians, sin
from pathlib import Path
import random
import sys
import tempfile

import bpy
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import generate_crownfire_smithy as craft
from generate_training_grounds import DUMMY_SPECS, FENCE_CHAIN_LEFT, FLOOR_POLYGON_2D

ROOT = HERE.parents[1]
OUT = ROOT / "assets/models/facilities/starwatch_drill_court"
MODEL = OUT / "StarwatchDrillCourt.fbx"
BLEND = ROOT / "assets-source/facilities/starwatch_drill_court/StarwatchDrillCourt.blend"
Part = craft.Part
RNG = random.Random(206)
# The outline below is counter-clockwise viewed from above in Blender coordinates.
OUTLINE = [(x, -z) for x, z in reversed(FLOOR_POLYGON_2D)]
PADS = [(s["rx"], -s["rz"]) for s in DUMMY_SPECS]


def palette():
    for i, color in enumerate(["333b50","394258","3c4559","353d50","41495e","384156"]):
        craft.material(f"slate{i}", color, .76)
    for i, color in enumerate(["d4c3a5","cdb99b","deceb5","cfbfa7","d8c9af"]):
        craft.material(f"limestone{i}", color, .81)
    for name, color, rough, metal, kind in [
        ("mortar","252b38",.91,0,"stone"), ("basalt","252c3c",.72,.03,"stone"),
        ("basaltLight","3e4558",.72,.03,"stone"), ("inset","292f42",.77,.03,"stone"),
        ("iron","353947",.55,.37,"iron"), ("gunmetal","4f5263",.56,.35,"iron"),
        ("bronze","a66c37",.37,.68,"brass"), ("deepBronze","78512f",.42,.49,"brass"),
        ("gold","d49a50",.35,.62,"brass"), ("edgeGold","efbc6e",.31,.59,"brass"),
        ("wingShade","855a38",.39,.61,"brass"), ("wingWarm","bd7c3f",.37,.60,"brass"),
        ("brassLine","bb8e58",.50,.45,"brass"), ("rune","8b6d4d",.68,.22,"brass"),
        ("indigo","2a356d",.84,0,"cloth"), ("indigoLight","35457d",.84,0,"cloth"),
        ("cyan","27c3d0",.26,.30,"gem"), ("cyanBright","80eff1",.24,.24,"gem"),
        ("cyanShade","247e9b",.26,.30,"gem")]:
        craft.material(name,color,rough,metal,kind)


def extrude_xy(part, poly, bottom, top, mat):
    part.layers([[(x,y,z) for x,y in poly] for z in (bottom,top)], mat)


def clip_polygon(poly, limit):
    """Clip a paving flag to a convex counter-clockwise boundary."""
    for i, (ax,ay) in enumerate(limit):
        bx,by=limit[(i+1)%len(limit)]
        def dist(pt):
            return (bx-ax)*(pt[1]-ay)-(by-ay)*(pt[0]-ax)
        if not poly:
            break
        clipped=[]
        prev=poly[-1]
        pd=dist(prev)
        for pt in poly:
            d=dist(pt)
            if (d>=0)!=(pd>=0):
                t=pd/(pd-d)
                clipped.append((prev[0]+(pt[0]-prev[0])*t,prev[1]+(pt[1]-prev[1])*t))
            if d>=0:
                clipped.append(pt)
            prev,pd=pt,d
        poly=clipped
    return poly


def paving():
    ground=Part("Arena_Floor")
    extrude_xy(ground,OUTLINE,-.10,.020,"mortar")
    ground.finish(.014)
    paving=Part("Starwatch_SlateFlags")
    angle=radians(38)
    def spin(x,y):
        return (x*cos(angle)-y*sin(angle),x*sin(angle)+y*cos(angle))
    for row in range(-13,13):
        for col in range(-12,12):
            u=col*4.0+(row%2)*.75
            v=row*3.26
            points=[spin(u+a,v+b) for a,b in [(-1.98,-1.607),(1.98,-1.607),(1.98,1.607),(-1.98,1.607)]]
            poly=clip_polygon(points,OUTLINE)
            if len(poly)>=3 and abs(sum(x*poly[(i+1)%len(poly)][1]-y*poly[(i+1)%len(poly)][0] for i,(x,y) in enumerate(poly)))>.016:
                extrude_xy(paving,poly,.016,.063+RNG.uniform(-.005,.005),f"slate{RNG.randrange(6)}")
    paving.finish(.022)


def line(part, a, b, width, bottom, top, material):
    x,y=a
    dx,dy=b[0]-x,b[1]-y
    part.box((x+dx/2,y+dy/2,(bottom+top)/2),(hypot(dx,dy),width,top-bottom),material,atan2(dy,dx))


def polygon_ring(part,center,radius,inside,sides,bottom,top,material,angle=pi/8):
    x,y=center
    for j in range(sides):
        a,b=angle+2*pi*j/sides,angle+2*pi*(j+1)/sides
        poly=[(x+r*cos(t),y+r*sin(t)) for r,t in [(inside,a),(radius,a),(radius,b),(inside,b)]]
        extrude_xy(part,poly,bottom,top,material)


def court_markings():
    trim=Part("Starwatch_BrassInlay")
    center=PADS[1]
    # Straight compass meridian and radiating arms pass beneath the limestone stations.
    line(trim,(0,12.42),(0,-26.1),.105,.065,.075,"brassLine")
    line(trim,(-5.2,12.05),(5.2,12.05),.125,.065,.075,"brassLine")
    for i in (0,2,3,4):
        line(trim,center,PADS[i],.097,.065,.075,"brassLine")
    for y in [5.5,-16.8]:
        polygon_ring(trim,(0,y),.44,.30,4,.074,.083,"brassLine",0)
        extrude_xy(trim,[(0,y-.16),(.16,y),(0,y+.16),(-.16,y)],.076,.083,"gold")
    trim.finish(0)
    pads=Part("Starwatch_LimestoneStations")
    for ix,(x,y) in enumerate(PADS):
        n=8
        ang=pi/8
        def circle(r): return [(x+r*cos(ang+2*pi*j/n),y+r*sin(ang+2*pi*j/n)) for j in range(n)]
        extrude_xy(pads,circle(3.12),.064,.086,"deepBronze")
        polygon_ring(pads,(x,y),3.10,2.956,n,.083,.105,"brassLine")
        extrude_xy(pads,circle(2.954),.081,.093,"rune")
        # Individual dressed stone sectors surround an unbroken central slab.
        extrude_xy(pads,circle(1.30),.090,.109,"limestone1")
        for j in range(n):
            aa,bb=ang+2*pi*j/n,ang+2*pi*(j+1)/n
            wedge=[(x+r*cos(t),y+r*sin(t)) for r,t in [(1.32,aa+.007),(2.945,aa+.007),(2.945,bb-.007),(1.32,bb-.007)]]
            extrude_xy(pads,wedge,.090,.109,f"limestone{(j+ix)%5}")
            # Engraved cardinal darts, with long north/south needles.
            a=2*pi*j/n
            s,c=sin(a),cos(a)
            local=[(2.65,0),(2.12,.085),(2.28,0),(2.12,-.085)]
            extrude_xy(pads,[(x+u*c-v*s,y+u*s+v*c) for u,v in local],.109,.112,"rune")
        polygon_ring(pads,(x,y),1.43,1.405,16,.109,.112,"brassLine",0)
    pads.finish(0)


def pier_stack(part,x,y,levels,mat):
    part.layers([craft.rect(x,y,z,width,depth,chamfer) for z,width,depth,chamfer in levels],mat)


def fences():
    rails=Part("Starwatch_PerimeterRails")
    posts=Part("Starwatch_FencePiers")
    chain=[(x,-z) for x,z in FENCE_CHAIN_LEFT]
    points=[]
    for a,b in zip(chain,chain[1:]):
        length=hypot(b[0]-a[0],b[1]-a[1])
        spans=round(length/5)
        points.extend([(a[0]+(b[0]-a[0])*i/spans,a[1]+(b[1]-a[1])*i/spans) for i in range(spans)])
        for z,width,height,mat in [(.25,.52,.40,"basalt"),(.95,.24,.19,"deepBronze"),(1.075,.25,.060,"bronze"),
                                   (1.86,.29,.22,"bronze"),(2.00,.27,.065,"gold")]:
            line(rails,a,b,width,z-height/2,z+height/2,mat)
    for x,y in points[1:]:
        pier_stack(posts,x,y,[(.02,1.05,.95,.10),(.28,1.05,.95,.10),(.39,.86,.77,.08)],"gunmetal")
        pier_stack(posts,x,y,[(.30,.82,.74,.075),(2.18,.68,.66,.06),(2.29,.93,.88,.08)],"basaltLight")
        pier_stack(posts,x,y,[(2.22,.88,.84,.08),(2.35,.92,.86,.08),(2.45,.60,.55,.045)],"bronze")
        pier_stack(posts,x,y,[(2.45,.60,.55,.04),(2.48,.58,.53,.04)],"gold")
    posts.finish(0)
    rails.finish(.023)


def front_plate(part,outline,y,depth,mat):
    part.profile(outline,y-depth,y,mat)


def coloured_shape(part,vertices,faces,materials):
    part.shape(vertices,faces,materials[0])
    for offset, name in enumerate(materials):
        material=craft.MATERIALS[name]
        if material not in part.slots:
            part.slots.append(material)
        part.indices[len(part.indices)-len(faces)+offset]=part.slots.index(material)


def wing(part, sx, cx, y):
    # A swept solid bronze crest with separate overlapping, sculpted feather planes.
    def pts(profile): return [(cx+sx*u,z) for u,z in profile]
    back=[(-.85,3.70),(-.68,4.44),(-.05,4.99),(.73,5.36),(1.65,5.55),
          (2.8,5.65),(3.71,5.82),(4.75,6.33),(4.05,5.45),(3.41,4.99),
          (2.61,4.64),(1.72,4.47),(.85,4.36),(.07,3.96),(-.28,3.66)]
    front_plate(part,pts(back),y+.03,.58,"wingShade")
    feathers=[
        ([(-.77,3.95),(-.52,4.52),(.10,5.00),(1.06,5.34),(2.18,5.46),(3.50,5.66),(4.69,6.27),
          (4.10,5.66),(3.38,5.28),(2.47,5.10),(1.45,4.99),(.52,4.83),(-.14,4.46)],"gold"),
        ([(-.51,3.89),(-.07,4.51),(.66,4.88),(1.60,5.02),(2.48,5.07),(3.61,5.37),
          (3.17,4.97),(2.56,4.76),(1.64,4.64),(.80,4.58),(.16,4.27)],"wingWarm"),
        ([(-.35,3.78),(.15,4.28),(.83,4.55),(1.75,4.62),(2.60,4.78),
          (2.09,4.43),(1.44,4.28),(.77,4.20),(.18,3.94)],"bronze"),
    ]
    for i,(poly,mat) in enumerate(feathers):
        front_plate(part,pts(poly),y+.11+i*.075,.14,mat)
    # Convex fluting along each curved vane gives the crest a folded, forged cross section.
    for i,(centerline,up,down,bright,shadow) in enumerate([
        ([(-.56,4.29),(-.04,4.80),(.74,5.15),(1.64,5.30),(2.72,5.39),(3.62,5.63),(4.53,6.15)],
          [.015,.12,.15,.13,.10,.055,.01],[.015,.10,.11,.10,.08,.04,.01],"gold","wingWarm"),
        ([(-.40,4.09),(.17,4.56),(.94,4.81),(1.77,4.89),(2.62,4.96),(3.42,5.24)],
          [.012,.08,.10,.082,.065,.01],[.012,.08,.08,.065,.045,.01],"wingWarm","bronze"),
        ([(-.24,3.92),(.25,4.25),(.84,4.42),(1.58,4.50),(2.37,4.68)],
          [.012,.064,.07,.047,.009],[.012,.050,.05,.035,.008],"bronze","wingShade")]):
        yy=y+.13+i*.077
        verts=[]
        faces=[]
        mats=[]
        for j,((u,z),hi,lo) in enumerate(zip(centerline,up,down)):
            verts.extend([(cx+sx*u,yy,z+hi),(cx+sx*u,yy+.04+lo*.85,z),(cx+sx*u,yy,z-lo)])
            if j:
                k=3*(j-1)
                faces.extend([(k,k+1,k+4,k+3),(k+1,k+2,k+5,k+4),(k+2,k,k+3,k+5)])
                mats.extend([bright,shadow,shadow])
        faces.extend([(0,1,2),(len(verts)-1,len(verts)-2,len(verts)-3)])
        coloured_shape(part,verts,faces,mats+[bright,shadow])
    # Raised leading fillet catching the light from the entrance.
    ridge=[(-.52,4.56),(.08,5.06),(.98,5.38),(2.25,5.51),(3.45,5.71),(4.57,6.19),
           (3.48,5.64),(2.23,5.44),(1.02,5.30),(.15,4.99)]
    front_plate(part,pts(ridge),y+.14,.045,"edgeGold")


def entry():
    piers=Part("Starwatch_GatePiers")
    wings=Part("Starwatch_BronzeWings")
    sigils=Part("Starwatch_GateJewels")
    cloth=Part("Starwatch_StarPennants")
    for side in (-1,1):
        x=5.33*side
        y=12.0
        pier_stack(piers,x,y,[(.015,2.76,2.39,.24),(.36,2.76,2.39,.24),(.46,2.63,2.27,.21)],"deepBronze")
        pier_stack(piers,x,y,[(.35,2.71,2.36,.21),(.47,2.66,2.30,.21),(.54,2.43,2.13,.18)],"gold")
        pier_stack(piers,x,y,[(.52,2.42,2.13,.19),(3.49,1.92,1.73,.17),(3.70,2.16,1.97,.19)],"basaltLight")
        pier_stack(piers,x,y,[(3.53,2.19,2.01,.16),(3.79,2.29,2.09,.17),(3.87,2.09,1.95,.15)],"bronze")
        pier_stack(piers,x,y,[(3.77,2.26,2.05,.17),(3.85,2.10,1.95,.15)],"gold")
        face=y+1.059
        plate=[(x-.92,.72),(x+.92,.72),(x+.75,3.34),(x-.75,3.34)]
        front_plate(piers,plate,face,.22,"gunmetal")
        inset=[(x-.78,.85),(x+.78,.85),(x+.64,3.20),(x-.64,3.20)]
        front_plate(piers,inset,face+.031,.105,"inset")
        c=2.42
        def diamond(w,h): return [(x,c+h),(x+w,c),(x,c-h),(x-w,c)]
        front_plate(sigils,diamond(.49,.76),face+.18,.16,"deepBronze")
        front_plate(sigils,diamond(.44,.69),face+.23,.08,"gold")
        outline=diamond(.33,.55)
        bezely=face+.242
        # Closed cyan gemstone with four triangular crown faces.
        apex=(x-.06,bezely+.19,c+.10)
        corners=[(u,bezely,v) for u,v in outline]
        coloured_shape(sigils,corners+[apex],[tuple(range(4))]+[(k,(k+1)%4,4) for k in range(4)],
                       ["cyanShade","cyanBright","cyan","cyanShade","cyan"])
        wing(wings,side,x,y+.28)
        # Pentagon banner with a raised embroidered border and faceted eight-point star.
        fx=x+side*2.33
        fy=12.14
        cloth.rod((fx-1.08,fy,3.62),(fx+1.08,fy,3.62),.105,"bronze",8)
        def flag(w,top,bottom):
            return [(fx-w,top),(fx+w,top),(fx+w,bottom+.65),(fx,bottom),(fx-w,bottom+.65)]
        front_plate(cloth,flag(.89,3.65,.80),fy+.11,.16,"gold")
        front_plate(cloth,flag(.79,3.57,.98),fy+.132,.07,"indigo")
        for du in (-.62,.62):
            cloth.box((fx+du,fy+.03,3.66),(.17,.25,.29),"indigoLight")
        z=2.30
        for k in range(8):
            a=pi*k/4
            w=.105 if k%2==0 else .080
            length=(.63 if k%4==0 else .47) if k%2==0 else .36
            crown=(fx,fy+.22,z)
            b1=(fx+cos(a)*w,fy+.16,z-sin(a)*w)
            b2=(fx-cos(a)*w,fy+.16,z+sin(a)*w)
            tip=(fx+sin(a)*length,fy+.16,z+cos(a)*length)
            coloured_shape(cloth,[tip,b1,b2,crown],[(0,1,2),(1,0,3),(2,3,0),(1,3,2)],
                           ["bronze","edgeGold","gold","gold"])
    piers.finish(.038)
    wings.finish(.027)
    sigils.finish(0)
    cloth.finish(0)


def export():
    from starwatch_props import build
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system="METRIC"
    bpy.context.preferences.filepaths.save_version=0
    OUT.mkdir(parents=True,exist_ok=True)
    BLEND.parent.mkdir(parents=True,exist_ok=True)
    palette()
    paving()
    court_markings()
    fences()
    entry()
    build()
    for name,point in [("Origin",(0,0,0)),("Right",(10,0,0)),("Front",(0,-10,0))]:
        craft.landmark("Fit_"+name,point)
    bpy.context.view_layer.update()
    objects=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    # Embed the surface maps in both working source and FBX. Keep the delivery a single import.
    with tempfile.TemporaryDirectory(prefix="starwatch_atlas_") as tex:
        craft.make_atlas(objects,output_dir=Path(tex),prefix="Starwatch",
                         material_name="Starwatch slate limestone enamel and bronze")
        bpy.ops.object.select_all(action="SELECT")
        bpy.ops.export_scene.fbx(filepath=str(MODEL),use_selection=True,object_types={"MESH"},
            axis_forward="-Z",axis_up="Y",apply_unit_scale=True,apply_scale_options="FBX_SCALE_UNITS",
            bake_anim=False,use_mesh_modifiers=True,mesh_smooth_type="FACE",path_mode="COPY",embed_textures=True)
        for image in bpy.data.images:
            if image.packed_file:
                image.filepath="//"+image.name
        # Open the editable source looking into the court from its actual approach.
        pivot=Vector((0,-4.5,1.9))
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=="VIEW_3D":
                    view=area.spaces.active.region_3d
                    view.view_distance=54
                    view.view_location=pivot
                    view.view_rotation=(Vector((0,54,34))-pivot).to_track_quat("Z","Y")
                    area.spaces.active.shading.color_type="TEXTURE"
        bpy.ops.object.select_all(action="DESELECT")
        bpy.ops.wm.save_as_mainfile(filepath=str(BLEND),compress=True)


def verify_front_faces():
    # Roblox culls backfaces. Sample the visible top/entry faces in the reimported meshes.
    def probe(name, origin, toward):
        obj=bpy.data.objects[name]
        inv=obj.matrix_world.inverted()
        start=inv@Vector(origin)
        direction=(inv.to_3x3()@Vector(toward)).normalized()
        hit,_,normal,_=obj.ray_cast(start,direction)
        assert hit and normal.dot(direction)<-.2, (name,hit,normal[:],origin)
    for x,y in PADS:
        probe("Starwatch_LimestoneStations",(x+1.76,y+.16,7),(0,0,-1))
    probe("Starwatch_SlateFlags",(3.13,4.32,7),(0,0,-1))
    for s in (-1,1):
        for name,u,z in [("Starwatch_BronzeWings",.80,5.10),("Starwatch_StarPennants",2.33,1.68),
                         ("Starwatch_GateJewels",0,2.50)]:
            probe(name,((5.33+u)*s,19,z),(0,-1,0))
        name="Target_Left" if s==1 else "Target_Right"
        obj=bpy.data.objects[name]
        # Equipment yaw is baked into its vertices, so probe from the archery station.
        facing=Vector((-9.4*s,4.6,0)).normalized()
        right=Vector((facing.y,-facing.x,0))
        for r in (.02,.64,1.0,1.4):
            probe(name,obj.matrix_world.translation+right*r+facing*4+Vector((0,0,.10)),-facing)
    print("Validated forward-facing FBX geometry for both target faces, wing reliefs, pennants, jewels and all pads",flush=True)


def show(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(MODEL),use_image_search=False)
    scene=bpy.context.scene
    objects=[o for o in scene.objects if o.type=="MESH"]
    for o in objects:
        o.data.calc_loop_triangles()
        if o.name.startswith("Fit_"):
            o.hide_render=True
    assert all(len(o.data.loop_triangles)<10000 for o in objects), [(o.name,len(o.data.loop_triangles)) for o in objects]
    assert all(bpy.data.objects.get(f"Dummy_{i}_Body") and bpy.data.objects.get(f"Dummy_{i}_Base") for i in range(1,6))
    packed=[im for im in bpy.data.images if im.packed_file]
    assert len(packed)==4, [im.name for im in packed]
    verify_front_faces()
    print("Reimported",len(objects),"meshes",sum(len(o.data.loop_triangles) for o in objects),"triangles",
          [i.name for i in packed],flush=True)
    def append_meshes(path, transform, exclude=()):
        with bpy.data.libraries.load(str(path),link=False) as (source,dest):
            dest.objects=[n for n in source.objects if n not in exclude]
        for o in dest.objects:
            if o and o.type=="MESH":
                scene.collection.objects.link(o)
                o.matrix_world=transform@o.matrix_world
    wall_transform=Matrix.Translation((0,-48,-.36)) @ Matrix.Rotation(-pi/4,4,"Z") @ Matrix.Translation((-78,59,0))
    append_meshes(ROOT/"assets/models/facilities/fortress_castle_v2/fortress_castle_v2.blend",wall_transform)
    append_meshes(ROOT/"assets-source/facilities/watchtower_blue/WatchtowerBlueCourtyard.blend",Matrix.Translation((0,0,-.31)))
    scene.world=bpy.data.worlds.new("Blue hour courtyard sky")
    scene.world.use_nodes=True
    bg=scene.world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value=(.59,.69,.93,1)
    bg.inputs[1].default_value=.48
    def aim(o,at):
        o.rotation_euler=(Vector(at)-o.location).to_track_quat("-Z","Y").to_euler()
    for pos,power,size,col in [((-16,5,25),11300,9,(1,.74,.49)),((19,3,17),5200,13,(.66,.76,1)),
                               ((5,-17,28),9300,12,(1,.80,.62)),((2,28,13),6300,11,(1,.81,.59))]:
        bpy.ops.object.light_add(type="AREA",location=pos)
        o=bpy.context.object
        o.data.energy=power
        o.data.shape="DISK"
        o.data.size=size
        o.data.color=col
        aim(o,(0,-3,1.6))
    bpy.ops.object.camera_add(location=(0,40,35))
    cam=bpy.context.object
    aim(cam,(0,-5.5,1.0))
    cam.data.lens=39
    scene.camera=cam
    scene.render.engine="CYCLES"
    scene.cycles.samples=20
    scene.cycles.use_denoising=True
    try:
        prefs=bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type="OPTIX"
        prefs.refresh_devices()
        for device in prefs.devices:
            device.use=device.type=="OPTIX"
        if any(d.use for d in prefs.devices): scene.cycles.device="GPU"
    except RuntimeError:
        pass
    scene.render.resolution_x=1440
    scene.render.resolution_y=960
    scene.render.resolution_percentage=100
    scene.render.image_settings.file_format="PNG"
    path.parent.mkdir(parents=True,exist_ok=True)
    scene.render.filepath=str(path)
    bpy.ops.render.render(write_still=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview",type=Path)
    parser.add_argument("--preview-only",action="store_true")
    args=parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    if not args.preview_only: export()
    if args.preview: show(args.preview)
