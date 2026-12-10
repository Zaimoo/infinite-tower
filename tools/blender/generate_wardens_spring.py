"""Build Warden's Spring, its import landmarks, and packed Roblox FBX.

Run Blender in background with -P tools/blender/generate_wardens_spring.py.
Pass -- --preview <png> to render the exported model with illustrative water.
The source mesh uses Blender Z up, faces -Y, and measures one unit per stud.
"""

import argparse
from math import atan2, ceil, cos, pi, sin, sqrt
from pathlib import Path
import sys

import bpy
import numpy as np
import OpenImageIO as oiio
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
OUT = ROOT / "assets/models/facilities/wardens_spring"
BLEND = ROOT / "assets-source/facilities/wardens_spring/WardensSpring.blend"
MODEL = OUT / "WardensSpring.fbx"
LOW_WATER, UPPER_WATER = 1.72, 5.63
LOWER_RIM, STATUE_FOOT, STATUE_SCALE = 2.50, 9.40, .62
LIP, LAND = 7.65, 8.55
FRONT_FIRST = [-pi/4, pi/4, 3*pi/4, -3*pi/4]
STONE_SWATCHES = ["454c66", "555e78", "49516b", "525a74", "616781"]
COLLECTIONS = {}


def linear(c):
    return np.where(c <= .04045, c / 12.92, ((c + .055)/1.055)**2.4)


def srgb(c):
    return np.where(c <= .0031308, c * 12.92, 1.055*np.maximum(0, c)**(1/2.4)-.055)


def material(name, color, roughness=.7, metallic=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bs = mat.node_tree.nodes.get("Principled BSDF")
    rgba = (*linear(np.array(list(bytes.fromhex(color)))/255), 1)
    bs.inputs["Base Color"].default_value = rgba
    mat.diffuse_color = rgba
    bs.inputs["Roughness"].default_value = roughness
    bs.inputs["Metallic"].default_value = metallic
    return mat


def group(name):
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    COLLECTIONS[name] = collection
    return collection


def move(obj, collection):
    for old in list(obj.users_collection):
        old.objects.unlink(obj)
    collection.objects.link(obj)


def mesh(name, verts, faces, mat, collection, bevel=0):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.materials.append(mat)
    data.update()
    obj = bpy.data.objects.new(name, data)
    collection.objects.link(obj)
    if bevel:
        edge = obj.modifiers.new("Softly chiselled edges", "BEVEL")
        edge.width, edge.segments = bevel, 1
        edge.affect = "EDGES"
        edge.harden_normals = True
        normals = obj.modifiers.new("Flat dressed faces", "WEIGHTED_NORMAL")
        normals.keep_sharp = True
    return obj


def polar(r, a, z):
    return (r*cos(a), r*sin(a), z)


def circle_angles(count):
    return [2*pi*i/count for i in range(count)]


def shell(name, angles, profile, mat, collection, bevel=0, close=False):
    """Revolve a closed section around a partial course or an entire basin."""
    rows = [profile(a) for a in angles]
    n = len(rows[0])
    v = [polar(r, a, z) for a, row in zip(angles, rows) for r, z in row]
    faces = []
    steps = len(angles) if close else len(angles)-1
    for i in range(steps):
        j = (i+1) % len(angles)
        for k in range(n):
            l = (k+1) % n
            faces.append((i*n+k, j*n+k, j*n+l, i*n+l))
    if not close:
        faces.append(tuple(range(n)))
        faces.append(tuple(reversed(range((len(angles)-1)*n,len(angles)*n))))
    return mesh(name, v, faces, mat, collection, bevel)


def ring_profile(inner, outer, z0, z1):
    return [(outer,z0), (outer,z1), (inner,z1), (inner,z0)]


def disc(name, sections, radius, bottom, top, mat, col, bevel=0):
    angles = circle_angles(sections)
    v = [polar(radius(a),a,z) for z in (bottom, top) for a in angles]
    n = sections
    f = [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
    f += [tuple(reversed(range(n))),tuple(range(n,2*n))]
    return mesh(name,v,f,mat,col,bevel)


def box(name, pos, size, mat, collection, bevel=0):
    x,y,z = (value/2 for value in size)
    verts = [(a*x,b*y,c*z) for c in (-1,1) for b in (-1,1) for a in (-1,1)]
    obj = mesh(name,verts,[(0,2,3,1),(4,5,7,6),(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6)],mat,collection,bevel)
    obj.location = pos
    return obj


def radial_vertex(angle, radius, sideways, z):
    return (radius*cos(angle)-sideways*sin(angle), radius*sin(angle)+sideways*cos(angle), z)


def radial_block(name, angle, section, half_width, mat, col, bevel=.04):
    """Extrude a cut stone's (radius, height) profile across the flume."""
    n=len(section)
    verts=[radial_vertex(angle,r,t,z) for t in (-half_width,half_width) for r,z in section]
    faces=[tuple(range(n)),tuple(reversed(range(n,2*n)))]
    faces.extend((i,n+i,n+(i+1)%n,(i+1)%n) for i in range(n))
    return mesh(name,verts,faces,mat,col,bevel)


def jewel_mount(name, angle, r, depth, bottom_width, top_width, lo, hi, mat, col, tilt=.13):
    verts=[]
    for z,w in ((lo,bottom_width),(hi,top_width)):
        for u,v in ((-1,-1),(1,-1),(1,1),(-1,1)):
            verts.append(radial_vertex(angle,r+u*depth/2,v*w/2,z-(tilt*u if z==hi else 0)))
    faces=[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]
    return mesh(name,verts,faces,mat,col,.055)


def coin(name, pos, axis, radius, depth, mat, col):
    bpy.ops.mesh.primitive_cylinder_add(vertices=48,radius=radius,depth=depth,location=pos)
    obj=bpy.context.object
    obj.name=name
    obj.rotation_euler=Vector(axis).to_track_quat("Z","Y").to_euler()
    obj.data.materials.append(mat)
    edge=obj.modifiers.new("Burnished chamfer","BEVEL")
    edge.width=.065;edge.segments=2
    move(obj,col)
    return obj


def orbital_band(name,slope,y_radius,mat,col):
    # A tilted elliptical brass hoop with broad faces and narrow bevelled edges.
    normal=Vector((-slope,0,1)).normalized()
    verts=[]
    angles=circle_angles(96)
    section=[(-.31,-.08),(-.27,-.13),(.27,-.13),(.31,-.08),
             (.31,.08),(.27,.13),(-.27,.13),(-.31,.08)]
    for a in angles:
        x=4.93*cos(a)
        origin=Vector((x,y_radius*sin(a),7.18+slope*x))
        tangent=Vector((-4.93*sin(a),y_radius*cos(a),-slope*4.93*sin(a))).normalized()
        radial=tangent.cross(normal).normalized()
        for across,thick in section:
            verts.append(origin+normal*across+radial*thick)
    n=len(section)
    faces=[]
    for i in range(len(angles)):
        j=(i+1)%len(angles)
        for k in range(n):
            end=(k+1)%n
            faces.append((i*n+k,j*n+k,j*n+end,i*n+end))
    return mesh(name,verts,faces,mat,col)


def masonry():
    rim=group("Segmented celestial basin")
    stone=[material("Dressed basalt %02d"%(i+1),c,.72) for i,c in enumerate(STONE_SWATCHES)]
    bed=material("Deep blue basin floor","263753",.82)
    foot=material("Shaded granite foot","303647",.83)
    gold=material("Brushed astrolabe brass","c39749",.34,.72)
    gold_face=material("Hand-polished gold edge","d9b56a",.30,.70)
    brass_dark=material("Recessed brass","8a632b",.47,.65)
    jade=material("Luminous turquoise inset","82e5e2",.22,.14)
    angles=circle_angles(96)
    shell("Narrow lower plinth",angles,lambda a:[(12.33,0),(12.55,.10),(12.55,.29),(12.43,.40),(11.28,.40),(11.28,0)],foot,rim,close=True)
    shell("Mortar in exposed granite joints",angles,lambda a:ring_profile(11.36,12.46,.24,2.38),foot,rim,close=True)
    for i in range(24):
        start=(i+.5)*2*pi/24
        arc=np.linspace(start+.001,start+2*pi/24-.001,4)
        shell("Radial granite voussoir",arc,lambda a:[(12.43,.25),(12.57,.39),(12.57,2.38),
              (12.49,LOWER_RIM),(11.36,LOWER_RIM),(11.28,2.41),(11.28,.30)],stone[(i*7+i//3)%5],rim,.036)
    disc("Submerged round basin bed",96,lambda a:11.58,.25,1.25,bed,rim)
    for a in (0,pi/2,pi,-pi/2):
        # Narrow brass side rails surround the sloping face of each dark keystone.
        jewel_mount("Gilded keystone casing",a,12.02,1.89,2.94,2.42,.13,2.91,gold,rim,.43)
        jewel_mount("Keystone outer granite face",a,12.16,1.72,2.60,2.13,.12,2.79,stone[1],rim,.39)
        jewel_mount("Raised gold tablet bezel",a,12.0,1.68,2.10,2.00,2.36,3.00,gold_face,rim,.38)
        jewel_mount("Black recess for turquoise",a,12.0,1.44,1.72,1.72,2.53,3.04,foot,rim,.32)
        jewel_mount("Bevelled cyan crystal tile",a,12.0,1.27,1.55,1.43,2.65,3.12,jade,rim,.28)
    upper=group("Armillary and aqueducts")
    # Plinth ashlar and gilded mouldings read as stacked cylinders under the goddess.
    for name,r,z0,z1,mat in (("Submerged footing",3.59,1.22,2.0,foot),("Drum plinth",3.52,1.98,2.52,stone[2]),
          ("Gold base moulding",3.59,2.53,2.82,gold),("Recessed lower drum",3.14,2.82,4.03,stone[2]),
          ("Drum shadow fillet",3.20,4.03,4.17,foot),("Ashlar drum",3.02,4.17,6.04,stone[3]),
          ("Gold drum collar",3.14,6.03,6.28,brass_dark),("Cut upper drum",2.86,6.28,8.40,stone[1]),
          ("Top slab shadow",3.10,8.40,8.65,foot),("Granite disk",3.32,8.64,9.06,stone[3]),
          ("Gold fillet under marble",2.67,9.07,9.17,gold_face),("Ivory statue pad",2.48,9.15,STATUE_FOOT,
           material("Alabaster foot stone","cebfaa",.67))):
        disc(name,64,lambda a,r=r:r,z0,z1,mat,upper,.042)
    for a in FRONT_FIRST:
        profile=[(2.32,1.42),(3.97,1.42),(3.97,3.29),(4.05,3.52),(4.28,3.86),(4.54,4.03),
                 (4.91,4.12),(6.10,4.15),(7.29,4.39),(LIP,4.47),(LIP,5.51),(2.32,5.51)]
        radial_block("Cutwater bridge with arch",a,profile,1.10,stone[3],upper)
        for side in (-1,1):
            rail=radial_block("Flume stone channel edge",a,[(2.95,5.49),(7.58,5.49),(7.58,5.80),(2.95,5.80)],.12,stone[1],upper,.03)
            rail.location=Vector(radial_vertex(a,0,side*1.01,0))
            lip=radial_block("Gilded spout cheek",a,[(6.83,5.39),(7.67,5.39),(7.67,5.85),(6.83,5.85)],.15,gold_face,upper,.035)
            lip.location=Vector(radial_vertex(a,0,side*1.04,0))
            # Two thick granite coping pieces flank a narrower watercourse and
            # fan outward at the gold spout. Their joint lines remain visible.
            for lo,hi in ((3.18,4.87),(4.91,6.73)):
                def channel_half(r):
                    return .49+.38*max(0,(r-5.55)/(6.75-5.55))
                profile=[(lo,channel_half(lo)),(hi,channel_half(hi)),(hi,.98),(lo,.98)]
                verts=[radial_vertex(a,r,side*t,z) for z in (5.57,5.79) for r,t in profile]
                mesh("Coping flanking the stream",verts,[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],
                     stone[1 if lo<4 else 3],upper,.03)
        radial_block("Brass sill at spout",a,[(6.83,5.35),(LIP,5.35),(LIP,5.57),(6.83,5.57)],1.15,gold,upper,.027)
    bronze=group("Cast brass armillary")
    orbital_band("First armillary hoop",.71,4.26,gold,bronze)
    orbital_band("Second armillary hoop",-.71,4.46,gold_face,bronze)
    for side in (-1,1):
        coin("Astrolabe pin collar",(0,side*4.45,7.18),(0,side,0),.72,.32,gold_face,bronze)
        coin("Concentric shadow",(0,side*4.63,7.18),(0,side,0),.55,.085,brass_dark,bronze)
        coin("Domed crossing pin",(0,side*4.71,7.18),(0,side,0),.42,.12,gold,bronze)
    return [rim,upper,bronze]


def water_meshes():
    col=group("Main pool and aqueduct channels")
    mat=material("Deep azure spring water","2378b6",.23,.055)
    lower=disc("Warden_LowerWater",96,lambda a:11.39,LOW_WATER-.08,LOW_WATER,mat,col)
    strips=[]
    for angle in FRONT_FIRST:
        strips.append(radial_block("Aqueduct water tongue",angle,[(2.91,UPPER_WATER-.06),(LIP+.012,UPPER_WATER-.06),
            (LIP+.012,UPPER_WATER),(2.91,UPPER_WATER)],.91,mat,col,0))
    upper=joined(strips,"Warden_UpperWater")
    return [lower,upper]


def apply_modifiers(obj):
    if not obj.modifiers:
        return
    bpy.context.view_layer.update()
    evaluated=obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    data=bpy.data.meshes.new_from_object(evaluated,preserve_all_data_layers=True,depsgraph=bpy.context.evaluated_depsgraph_get())
    obj.modifiers.clear()
    obj.data=data


def joined(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        apply_modifiers(obj)
        obj.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    bpy.ops.object.join()
    result=bpy.context.object
    result.name=name
    return result


def png(path, data):
    out=oiio.ImageOutput.create(str(path))
    spec=oiio.ImageSpec(data.shape[1],data.shape[0],data.shape[2],oiio.UINT8)
    spec.attribute("png:compressionLevel",8)
    if not out.open(str(path),spec) or not out.write_image(data) or not out.close():
        raise ValueError(oiio.geterror())


def material_parameters(mat):
    bs=next((n for n in mat.node_tree.nodes if n.type=="BSDF_PRINCIPLED"),None) if mat and mat.use_nodes else None
    if bs:
        return np.array(bs.inputs["Base Color"].default_value[:3]),bs.inputs["Roughness"].default_value,bs.inputs["Metallic"].default_value
    return np.array(mat.diffuse_color[:3]),mat.roughness,mat.metallic


def tile_noise(side, seed):
    rng=np.random.default_rng(seed)
    def grid(freq):
        arr=rng.normal(0,1,(freq+1,freq+1))
        x=np.arange(side)*freq/side
        lo=x.astype(int)
        t=x-lo
        t=t*t*(3-2*t)
        top=arr[lo[:,None],lo]*(1-t)+arr[lo[:,None],lo+1]*t
        bot=arr[lo[:,None]+1,lo]*(1-t)+arr[lo[:,None]+1,lo+1]*t
        return (1-t[:,None])*top+t[:,None]*bot
    return .50*grid(8)+.30*grid(28)+.13*grid(90)+.07*rng.normal(0,1,(side,side))


def image_node(mat,path,channel,non_color):
    image=bpy.data.images.load(str(path),check_existing=True)
    if non_color:
        image.colorspace_settings.name="Non-Color"
    node=mat.node_tree.nodes.new("ShaderNodeTexImage")
    node.image=image
    node.location=(-350,200 if channel=="Base Color" else (-60 if channel=="Roughness" else -320))
    mat.node_tree.links.new(node.outputs["Color"],mat.node_tree.nodes.get("Principled BSDF").inputs[channel])
    image.pack()
    return image


def atlas(objects):
    # A single material keeps the FBX importer from arbitrarily splitting a mesh by color.
    # Assign each original surface a padded square swatch. Project in fountain-local space
    # so stone grain and marble mottling are continuous across neighboring faces.
    original=sorted({s.material for o in objects for s in o.material_slots if s.material},key=lambda m:m.name)
    cells=ceil(len(original)**.5)
    side=min(512,2048//cells)
    dim=cells*side
    rgb=np.zeros((dim,dim,3),np.uint8)
    rough=np.zeros((dim,dim,1),np.uint8)
    metal=rough.copy()
    for index,mat in enumerate(original):
        color,r,m=material_parameters(mat)
        noise=tile_noise(side,57+index)
        contrast=.033 if np.mean(color)>.44 else .100
        ys,xs=divmod(index,cells)
        key=np.s_[ys*side:(ys+1)*side,xs*side:(xs+1)*side]
        rgb[key]=np.clip(srgb(color)[None,None,:]*255*(1+contrast*noise[:,:,None]),0,255).astype(np.uint8)
        rough[key]=np.clip(255*(r+.022*noise[:,:,None]),0,255).astype(np.uint8)
        metal[key]=round(255*m)
    shared=material("Warden stone, marble and brass","ffffff")
    for channel,file,data in [("Base Color","Color",rgb),("Roughness","Roughness",rough),("Metallic","Metalness",metal)]:
        path=OUT/("WardensSpring_"+file+".png")
        png(path,data)
        image_node(shared,path,channel,channel!="Base Color")
    for o in objects:
        me=o.data
        if me.users>1:
            o.data=me.copy()
            me=o.data
        old=[s.material for s in o.material_slots]
        while me.uv_layers:
            me.uv_layers.remove(me.uv_layers[0])
        layer=me.uv_layers.new(name="FountainUV")
        normal_matrix=o.matrix_world.to_3x3().inverted_safe().transposed()
        verts=[o.matrix_world@v.co for v in me.vertices]
        for face in me.polygons:
            source=old[face.material_index]
            row,col=divmod(original.index(source),cells)
            normal=normal_matrix@face.normal
            axis=max(range(3),key=lambda j:abs(normal[j]))
            for li in face.loop_indices:
                x,y,z=verts[me.loops[li].vertex_index]
                u,v=(x,y) if axis==2 else ((x,z-10) if axis==1 else (y,z-10))
                u=np.clip(.5+u/31,.02,.98)
                v=np.clip(.5+v/32,.02,.98)
                layer.data[li].uv=((col+u)/cells,1-(row+1-v)/cells)
            face.material_index=0
        me.materials.clear()
        me.materials.append(shared)
    return shared


def water_material(objects):
    # Bent, interrupted caustics and long low-frequency undulations keep the
    # broad water surface readable after the PBR maps are flattened into FBX.
    mat=objects[0].data.materials[0]
    side=1024
    y,x=np.mgrid[:side,:side]/side
    wx=3*x+.024*np.sin(y*16*pi+.9*np.cos(x*12*pi))+.017*np.sin(2*pi*(12*x-9*y))
    wy=3*y+.021*np.sin(x*20*pi)+.019*np.sin(2*pi*(3*x+11*y))
    rng=np.random.default_rng(392)
    sites=rng.random((81,2))
    d0=np.full_like(x,10.)
    d1=d0.copy()
    for px,py in sites:
        dx=(wx-px+.5)%1-.5
        dy=(wy-py+.5)%1-.5
        ds=np.sqrt(dx*dx+dy*dy)
        d1=np.minimum(d1,np.maximum(ds,d0))
        d0=np.minimum(d0,ds)
    line=np.exp(-((d1-d0)/.0055)**2)
    glimmer=(np.sin(10*pi*wx+7*np.sin(6*pi*wy))+2)*.33
    surge=(.55*np.sin(2*pi*(3*x-2*y)+2*np.sin(2*pi*y))
           +.26*np.sin(2*pi*(4*y+2*x))+.19*np.sin(2*pi*(2*x+y)))
    color=(np.array([15,99,171])+surge[:,:,None]*[5,18,23]
        +(line*glimmer)[:,:,None]*[28,55,64]+tile_noise(side,311)[:,:,None]*[2,4,4])
    # Register the brass inlay to the bed of the pool. Mild displacement and
    # blue scatter across the gilding give it depth beneath the moving surface.
    px=(x-.5)*25.6 + .026*np.sin(y*96)
    py=(.5-y)*25.6 + .021*np.cos(x*113)
    radial=np.hypot(px,py)
    rings=np.maximum(np.exp(-((radial-6.30)/.065)**2),.47*np.exp(-((radial-9.53)/.040)**2))
    for a in FRONT_FIRST:
        hx,hy,_=polar(LAND,a,0)
        glow=np.exp(-((px-hx)**2+(py-hy)**2)/2.7)
        color+=glow[:,:,None]*[13,37,48]
    compass_y=-6.25
    qy=py-compass_y
    bearing=np.arctan2(qy,px)%(pi/2)
    outer=np.where(np.abs(qy)>np.abs(px),3.32,1.95)
    dx=np.abs(px); dy=np.abs(qy); diagonal=.38
    region=(np.maximum(dx,dy)/outer + np.minimum(dx,dy)*(1/diagonal-1/outer))<=1
    inner=np.hypot(px,qy)<.30
    facets=((bearing>pi/4)^(px*qy>0)).astype(float)
    star_color=np.array([142,113,51]) + facets[:,:,None]*[72,54,23]
    color=color*(1-rings[:,:,None])+np.array([176,147,78])*rings[:,:,None]
    color=np.where(region[:,:,None],star_color,color)
    color=np.where(inner[:,:,None],np.array([211,179,98]),color)
    color+=(line*glimmer)[:,:,None]*np.where(region[:,:,None],[12.,15.,16.],[0.,0.,0.])
    path=OUT/"WardensSpring_WaterColor.png"
    png(path,np.clip(color,0,255).astype(np.uint8))
    image_node(mat,path,"Base Color",False)
    wave=(.55*np.sin(2*pi*(4*x+y)+1.7*np.sin(4*pi*y))
          +.36*np.sin(2*pi*(2*x-5*y)+1.2*np.sin(2*pi*x))+.09*np.sin(2*pi*(8*x+7*y)))
    dy,dx=np.gradient(wave)
    normal=np.stack((-dx*3.7,-dy*3.7,np.ones_like(x)),axis=-1)
    normal/=np.linalg.norm(normal,axis=-1,keepdims=True)
    normals_path=OUT/"WardensSpring_WaterNormal.png"
    png(normals_path,np.clip((.5+.5*normal)*255,0,255).astype(np.uint8))
    tree=mat.node_tree
    normal_node=tree.nodes.new("ShaderNodeNormalMap")
    normal_node.inputs["Strength"].default_value=.32
    normal_image=bpy.data.images.load(str(normals_path),check_existing=True)
    normal_image.colorspace_settings.name="Non-Color"
    normal_image.pack()
    sample=tree.nodes.new("ShaderNodeTexImage")
    sample.image=normal_image
    tree.links.new(sample.outputs["Color"],normal_node.inputs["Color"])
    tree.links.new(normal_node.outputs["Normal"],tree.nodes.get("Principled BSDF").inputs["Normal"])
    for o in objects:
        me=o.data
        uv=me.uv_layers.new(name="WaterUV")
        for face in me.polygons:
            for li in face.loop_indices:
                x,y,z=me.vertices[me.loops[li].vertex_index].co
                uv.data[li].uv=(.5+x/25.6,.5+y/25.6) if o==objects[0] else (.75+x/150,.80+y/150)


def validate_water_landings(pairs):
    """Probe the runtime splash footprint on real geometry before adding locator meshes."""
    bpy.context.view_layer.update()
    scene = bpy.context.scene
    depsgraph = bpy.context.evaluated_depsgraph_get()
    down = Vector((0, 0, -1))

    def check(point, expected_pool, label):
        # Start above the coping and statue plinth so their submerged surfaces
        # cannot hide a stone landing. Check elevation as well as mesh identity.
        origin = point + Vector((0, 0, 1.5))
        hit, position, _, _, obj, _ = scene.ray_cast(depsgraph, origin, down, distance=1.6)
        if not hit or obj.name != expected_pool or abs(position.z - point.z) > .025:
            actual = f"{obj.name} at z={position.z:.3f}" if hit else "empty space"
            raise ValueError(f"{label} at {tuple(point)} hits {actual}; expected {expected_pool}")

    for index, (source, impact) in enumerate(pairs, 1):
        center = Vector(impact)
        expected_pool = "Warden_LowerWater"
        check(center, expected_pool, f"Waterfall {index} center")
        for step in range(8):
            angle = step * pi / 4
            check(center + Vector(polar(.82 if index==1 else .92, angle, 0)), expected_pool, f"Waterfall {index} splash edge")
        if index > 1:
            lip = Vector(source)
            outward = Vector((lip.x, lip.y, 0)).normalized()
            lip.z = UPPER_WATER
            check(lip - .25 * outward, "Warden_UpperWater", f"Waterfall {index} upstream")


def markers(jug, anchors):
    col=group("Import landmarks – replaced by Roblox attachments")
    mat=material("Socket location","657483")
    pairs=[jug]+[(polar(LIP,a,UPPER_WATER+.01),polar(LAND,a,LOW_WATER)) for a in FRONT_FIRST]
    validate_water_landings(pairs)
    for i,(start,end) in enumerate(pairs,1):
        for suffix,pos in (("Spout",start),("Impact",end)):
            box(f"Warden_{suffix}_{i}",pos,(.18,.18,.18),mat,col)
    for name,pos in anchors.items():
        box("Warden_Blessing"+name,pos,(.18,.18,.18),mat,col)
    box("Warden_GroundOrigin",(0,0,0),(.18,.18,.18),mat,col)
    box("Warden_DesignCompass",(0,0,1),(.18,.18,.18),mat,col)
    box("Warden_FrontRim",(0,-12.57,LOWER_RIM),(.18,.18,.18),mat,col)
    for o in col.objects:
        o.display_type="WIRE"
        o.hide_render=True
    return pairs


def export(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    bpy.ops.export_scene.fbx(filepath=str(MODEL),use_selection=True,object_types={"MESH"},
                             axis_forward="-Z",axis_up="Y",apply_unit_scale=True,apply_scale_options="FBX_SCALE_UNITS",
                             bake_space_transform=False,bake_anim=False,use_mesh_modifiers=True,mesh_smooth_type="FACE",
                             path_mode="COPY",embed_textures=True,use_custom_props=False)


def aim(obj, at):
    obj.rotation_euler=(Vector(at)-obj.location).to_track_quat("-Z","Y").to_euler()


def falling_water_material():
    """Illustrative longitudinal glints on the preview sheets; never exported."""
    mat=material("Illustrative clear flowing strands","a3dce0",.15)
    tr=mat.node_tree
    bs=tr.nodes.get("Principled BSDF")
    bs.inputs["Transmission Weight"].default_value=.46
    bs.inputs["IOR"].default_value=1.333
    uv=tr.nodes.new("ShaderNodeTexCoord")
    mapping=tr.nodes.new("ShaderNodeVectorMath")
    mapping.operation="MULTIPLY"
    mapping.inputs[1].default_value=(2.5,1.45,1)
    tr.links.new(uv.outputs["UV"],mapping.inputs[0])
    tex=tr.nodes.new("ShaderNodeTexNoise")
    tex.inputs["Scale"].default_value=2.2
    tex.inputs["Detail"].default_value=2.7
    tex.inputs["Distortion"].default_value=.24
    tr.links.new(mapping.outputs[0],tex.inputs["Vector"])
    ramp=tr.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position=.28
    ramp.color_ramp.elements[0].color=(*linear(np.array([107,179,186])/255),1)
    ramp.color_ramp.elements[1].position=.77
    ramp.color_ramp.elements[1].color=(*linear(np.array([234,247,242])/255),1)
    tr.links.new(tex.outputs["Fac"],ramp.inputs["Fac"])
    tr.links.new(ramp.outputs["Color"],bs.inputs["Base Color"])
    bump=tr.nodes.new("ShaderNodeBump")
    bump.inputs["Distance"].default_value=.06
    bump.inputs["Strength"].default_value=.23
    tr.links.new(tex.outputs["Fac"],bump.inputs["Height"])
    tr.links.new(bump.outputs["Normal"],bs.inputs["Normal"])
    return mat


def showcase(path,pairs):
    # Reopen the actual FBX and add only temporary presentation elements.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(MODEL),use_image_search=False)
    for obj in bpy.context.scene.objects:
        if obj.name.startswith(("Warden_Spout","Warden_Impact","Warden_Blessing")) or obj.name in {"Warden_GroundOrigin","Warden_FrontRim","Warden_DesignCompass"}:
            obj.hide_render=True
    col=group("Illustrative water and presentation")
    water=falling_water_material()
    foam=material("Impact foam","e8f4ee",.35)
    eye=Vector((0,-55.5,34.55))
    for i,(s,e) in enumerate(pairs):
        s,e=Vector(s),Vector(e)
        off=e-s
        outward=Vector((off.x,off.y,0)).normalized()
        width=.74 if i==0 else 1.66
        verts=[]
        p1=s+(outward*(.98 if i==0 else .95)-Vector((0,0,.16 if i==0 else .25))).normalized()*(1.5 if i==0 else .878)
        p2=e-(outward*.05-Vector((0,0,1))).normalized()*(1.815 if i==0 else 1.353)
        for k in range(21):
            t=k/20
            mid=s*(1-t)**3 + p1*(3*t*(1-t)**2) + p2*(3*t*t*(1-t)) + e*t**3
            tangent=((p1-s)*(1-t)**2 + (p2-p1)*(2*t*(1-t)) + (e-p2)*t*t).normalized()
            view=(eye-mid).normalized()
            # Match Roblox's camera-facing beams, including both side waterfalls.
            across=tangent.cross(view).normalized()
            toward=across.cross(tangent).normalized()
            for j in range(7):
                u=j/6-.5
                width1=.90 if i==0 else 1.85
                pt=mid+across*u*(width*(1-t)+width1*t)*(1+.016*sin(7*t+j)*sin(pi*t))
                pt+=toward*(.20*cos(u*pi)+.035*sin(14*u+.8*k))*sin(t*pi)
                pt.z+=.034*sin(k*.7+j*2.1)*sin(t*pi)
                verts.append(pt)
        obj=mesh("Illustrative falling water",verts,[(j,j+1,j+8,j+7) for k in range(20) for j in range(k*7,k*7+6)],water,col)
        uv=obj.data.uv_layers.new(name="StreamUV")
        for p in obj.data.polygons:
            p.use_smooth=True
            for li in p.loop_indices:
                k,j=divmod(obj.data.loops[li].vertex_index,7)
                uv.data[li].uv=(j/6,k/20)
        rng=np.random.default_rng(81+i)
        for n in range(45):
            dx,dy=rng.normal(0,.40 if i==0 else .53,2)
            r=rng.uniform(.075,.22)
            splash_height=(.10+.46*rng.random()) if n%6==0 else .013
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=r,location=(e.x+dx,e.y+dy,e.z+splash_height+r*.28))
            bead=bpy.context.object
            bead.name="Illustrative splash foam"
            bead.scale=(1.15,.85,.65)
            bead.data.materials.append(foam)
        for j in range(2):
            bpy.ops.mesh.primitive_torus_add(major_segments=64,minor_segments=6,major_radius=(.78 if i==0 else .91)+j*.32,minor_radius=.022/(1+j),location=(e.x,e.y,e.z+.025))
            ring=bpy.context.object
            ring.scale.y=.84
            ring.data.materials.append(foam)
    floor_mat=material("Watchtower courtyard backdrop","4a6078",.8)
    tile=ROOT/"assets/models/facilities/watchtower_blue/WatchtowerBlueCourtyard.fbm/WatchtowerBlue_Color.png"
    if tile.is_file(): image_node(floor_mat,tile,"Base Color",False)
    bpy.ops.mesh.primitive_plane_add(size=1200,location=(0,0,-.045))
    ground=bpy.context.object
    ground.data.materials.append(floor_mat)
    for uv in ground.data.uv_layers.active.data:uv.uv*=53.33
    sc=bpy.context.scene
    sc.world=bpy.data.worlds.new("Soft blue daylight")
    sc.world.use_nodes=True
    sc.world.node_tree.nodes.get("Background").inputs[0].default_value=(.55,.63,.78,1)
    sc.world.node_tree.nodes.get("Background").inputs[1].default_value=.37
    for pos,power,size,tint in [((-21,-23,35),12700,11,(1,.84,.68)),((14,-16,23),3600,18,(.77,.86,1)),((5,15,30),9200,13,(1,.89,.70))]:
        bpy.ops.object.light_add(type="AREA",location=pos)
        light=bpy.context.object;light.data.energy=power;light.data.shape="DISK";light.data.size=size;light.data.color=tint
        aim(light,(0,0,9))
    bpy.ops.object.camera_add(location=eye)
    camera=bpy.context.object
    camera.data.type="PERSP";camera.data.lens=42.6
    aim(camera,(0,0,5.6));sc.camera=camera
    sc.render.engine="CYCLES";sc.cycles.samples=24;sc.cycles.use_denoising=True
    sc.render.resolution_x=1536;sc.render.resolution_y=1024;sc.render.resolution_percentage=100
    sc.render.filepath=str(path)
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(path.with_name("showcase.blend")))
    bpy.ops.render.render(write_still=True)


def main():
    from wardens_spring_statue import build_statue, BLESSING_ANCHORS
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview",type=Path)
    args=parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    OUT.mkdir(parents=True,exist_ok=True)
    BLEND.parent.mkdir(parents=True,exist_ok=True)
    sc=bpy.context.scene
    sc.unit_settings.system="METRIC"
    sc.unit_settings.scale_length=1
    lower,upper,bronze=masonry()
    architecture=[joined(list(lower.objects),"Warden_BasinStone"),joined(list(upper.objects),"Warden_UpperStone"),
                  joined(list(bronze.objects),"Warden_Armillary")]
    water=water_meshes()
    before=set(bpy.data.objects)
    jug=build_statue()
    statue=[obj for obj in bpy.data.objects if obj not in before and obj.type=="MESH"]
    bpy.context.view_layer.update()
    # The statue is sculpted in its own chiton/hand coordinate system and then
    # seated on the raised basin. Use the same transform on every water and
    # blessing landmark so the game tracks the open jug and the hand exactly.
    mount=(Matrix.Translation((.30,0,STATUE_FOOT)) @ Matrix.Scale(STATUE_SCALE,4)
           @ Matrix.Translation((0,0,-7.2)))
    for obj in statue:
        obj.matrix_world=mount@obj.matrix_world
        apply_modifiers(obj)
    mouth=mount@Vector(jug[0])
    jug=(mouth,Vector((-2.90,-8.00,LOW_WATER)))
    anchors={name:mount@Vector(point) for name,point in BLESSING_ANCHORS.items()}
    bpy.context.view_layer.update()
    atlas([*architecture,*statue])
    water_material(water)
    pairs=markers(jug,anchors)
    objects=[obj for obj in bpy.context.scene.objects if obj.type=="MESH"]
    bpy.context.preferences.filepaths.save_version=0
    for image in bpy.data.images:
        if image.packed_file:image.filepath=bpy.path.relpath(image.filepath,start=str(BLEND.parent))
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))
    export(objects)
    print(f"WARDEN_EXPORT {len(objects)} meshes, {MODEL.stat().st_size:,} bytes; waterfalls {pairs}")
    if args.preview:
        args.preview.parent.mkdir(parents=True,exist_ok=True)
        showcase(args.preview,pairs)


if __name__=="__main__":
    main()
