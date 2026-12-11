# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26,<3", "Pillow>=10,<13", "scipy>=1.12,<2", "shapely>=2.1,<3"]
# ///
"""Export the packed Moonbridge Gardens source and its single-mesh Roblox FBX.

uv run tools/blender/build_moonbridge_gardens.py --blender PATH_TO_BLENDER
"""
import argparse
import json
import math
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

NAME = "MoonbridgeGardensPaths"
ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets-source/environment/moonbridge_gardens"
MODEL = ROOT / "assets/models/environment/moonbridge_gardens"
PROJECTION = 380
BOTTOM = -.055
BASE = .17
PBR = {"Limestone": "Base Color", "Roughness": "Roughness", "Normal": "Normal", "Brass": "Metallic"}


def polygons(geometry):
    if geometry.geom_type == "Polygon" and not geometry.is_empty:
        yield geometry
    elif hasattr(geometry, "geoms"):
        for child in geometry.geoms:
            yield from polygons(child)


def elevation(x, z, layout):
    # The decorative overlay tucks just under retained destination decks.
    distance = math.hypot(x, z)
    dais_weight = min(1., max(0., (44.5 - distance) / 6.5))
    y = BASE + (.407 - BASE) * dais_weight
    for (tx, tz), finish, inner, outer in layout["thresholdRamps"]:
        weight = min(1., max(0., (outer - math.hypot(x-tx, z-tz)) / (outer-inner)))
        y += (finish - BASE) * weight * weight * (3 - 2 * weight)
    return round(y, 5)


def slab(footprint, layout):
    from collections import Counter
    from shapely import constrained_delaunay_triangles, get_parts
    from shapely.geometry import Point, box

    points, lookup, upper = [], {}, []
    def point(xyz):
        key = tuple(round(v, 6) for v in xyz[:2])
        if key not in lookup:
            lookup[key] = len(points)
            points.append(key)
        return lookup[key]

    # Trim the top triangles at grid lines to interpolate gradients near old decks.
    # Both neighboring pieces use the same intersection vertices.
    cell = 21
    ramp_cuts = [Point(0, 0).buffer(radius, quad_segs=20) for radius in (38, 44.5)]
    for center, _, inner, outer in layout["thresholdRamps"]:
        ramp_cuts.extend(Point(center).buffer(radius, quad_segs=5) for radius in (inner, outer))
    for x in range(-189, 189, cell):
        for z in range(-189, 189, cell):
            region = footprint.intersection(box(x,z,x+cell,z+cell))
            regions = list(polygons(region))
            for cut in ramp_cuts:
                if not cut.boundary.intersects(region):
                    continue
                regions = [part for patch in regions for section in (patch.intersection(cut), patch.difference(cut))
                           for part in polygons(section)]
            for patch in regions:
                if patch.area < .000001:
                    continue
                for tri in get_parts(constrained_delaunay_triangles(patch)):
                    coords = list(tri.exterior.coords)[:3]
                    face = [point(v) for v in coords]
                    if len(set(face)) < 3:
                        continue
                    if tri.exterior.is_ccw:
                        face.reverse()
                    upper.append(face)

    edges = Counter(tuple(sorted((a,b))) for f in upper for a,b in zip(f, f[1:]+f[:1]))
    if max(edges.values()) > 2:
        raise ValueError("Non-manifold top face")
    top = [(x,-z,elevation(x,z,layout)) for x,z in points]
    floor = [(x,-z,BOTTOM) for x,z in points]
    count = len(top)
    faces = upper + [[i+count for i in reversed(f)] for f in upper]
    for f in upper:
        for a,b in zip(f,f[1:]+f[:1]):
            if edges[tuple(sorted((a,b)))] == 1:
                faces.append([b,a,a+count,b+count])
    triangle_count = sum(len(face)-2 for face in faces)
    if triangle_count > 10000:
        raise ValueError(f"Single mesh exceeds budget: {triangle_count} triangles")
    area = sum(abs((points[b][0]-points[a][0])*(points[c][1]-points[a][1])
                   -(points[b][1]-points[a][1])*(points[c][0]-points[a][0]))*.5 for a,b,c in upper)
    if abs(area-footprint.area) > .05:
        raise ValueError("Top triangles lost a courtyard opening")
    return {"vertices":top+floor, "faces":faces, "triangles":triangle_count}


def atlas(directory, footprint, secondary):
    import numpy as np
    from PIL import Image, ImageDraw
    from scipy.ndimage import gaussian_filter
    from shapely.geometry import box, Polygon
    from shapely.affinity import rotate

    size = 4096
    scale = size / PROJECTION
    labels = Image.new("L",(size,size))
    def paint(area, label):
        for part in polygons(area):
            def pixel(v): return ((v[0]+PROJECTION/2)*scale, (v[1]+PROJECTION/2)*scale)
            mask = Image.new("1",(size,size))
            draw = ImageDraw.Draw(mask)
            draw.polygon([pixel(v) for v in part.exterior.coords],fill=1)
            for hole in part.interiors:
                draw.polygon([pixel(v) for v in hole.coords],fill=0)
            labels.paste(label,(0,0,size,size),mask)
    paint(footprint.buffer(.5),1)
    paint(footprint.buffer(-.46),2)
    paint(footprint.buffer(-.76),3)
    interior = footprint.buffer(-1.02)
    paint(interior,4)
    paint(secondary.intersection(interior),5)
    runner = box(-3.55,36.1,3.55,185)
    paint(interior.intersection(runner),6)
    paint(interior.intersection(runner.buffer(-.32)),7)
    for z in (58,130,165):
        paint(Polygon([(0,z-1.45),(.82,z),(0,z+1.45),(-.82,z)]),6)
    for angle in (-125,-75,-25,25,75,125):
        for r in (171.8,173.1):
            paint(rotate(box(-11,-r-.11,11,-r+.11),angle,origin=(0,0)).intersection(interior),6)

    labels = np.asarray(labels)
    pixels = np.empty((size,size,3),np.uint8)
    relief = np.zeros((size,size),np.uint8)
    dims = np.array([[3,2],[3.1,1.8],[2.7,1.7],[2.5,1.6],[4.4,2.6],[3.1,1.8],[6,5.2],[3.6,2.35]],np.float32)
    angles = np.deg2rad(np.array([0,0,0,0,17,-20,0,0],np.float32))
    tones = np.array([[63,71,72],[65,77,79],[194,179,144],[106,108,98],[187,181,159],
                      [176,177,158],[193,153,87],[148,65,65]],np.float32)
    xs = (np.arange(size, dtype=np.float32)+.5)/scale-PROJECTION/2
    for y0 in range(0,size,96):
        y1 = min(size,y0+96)
        z = (np.arange(y0,y1,dtype=np.float32)[:,None]+.5)/scale-PROJECTION/2
        label = labels[y0:y1]
        angle=angles[label]
        u = xs*np.cos(angle)-z*np.sin(angle)
        v = xs*np.sin(angle)+z*np.cos(angle)
        width, height = dims[label,0], dims[label,1]
        row = np.floor(v/height)
        u = u + (row % 2)*width*.5
        tile = np.floor(u/width)
        # Small variations in mortar, edge light and stone tone remain consistent across joins.
        distance = np.minimum(np.minimum(u % width,width-u%width),np.minimum(v%height,height-v%height))
        variation = np.sin(tile*12.9898+row*78.233)*19453.57
        grit = np.sin(xs*5.14+z*9.2)*np.sin(xs*16.87-z*1.64)
        grout = np.clip((distance-.017-.01*grit)/.118,0,1)
        stone = np.clip((distance-.014)/.20,0,1)
        grout = np.where(label==6,1,grout)
        shade = (variation % 1-.5)*14 + 1.4*grit + 2.1*np.sin(u*.87+v*.33) - 38*(1-grout)
        shade[label==0] = 0
        pixels[y0:y1] = np.clip(tones[label]+shade[:,:,None],0,255).astype(np.uint8)
        relief[y0:y1] = np.where((label!=0)&(label!=6),60+140*stone+4*grit,145).astype(np.uint8)
    Image.fromarray(pixels).save(directory/(NAME+"_Limestone.png"), compress_level=7)
    def half(image):
        return np.asarray(Image.fromarray(image).resize((size//2,size//2),Image.Resampling.LANCZOS))
    height = gaussian_filter(half(relief).astype(np.float32)/255,.48)
    dz, dx = np.gradient(height, 2/scale)
    nx,ny = -.10*dx, .10*dz
    length = np.sqrt(1+nx*nx+ny*ny)
    normals=np.stack((nx/length,ny/length,1/length),axis=2)
    Image.fromarray(np.rint((normals+1)*127.5).astype(np.uint8)).save(directory/(NAME+"_Normal.png"))
    metal = half(np.where(labels==6,178,0).astype(np.uint8))
    roughness = np.clip(207-18*height-.43*metal,0,255).astype(np.uint8)
    for suffix,field in (("Brass",metal),("Roughness",roughness)):
        Image.fromarray(field).save(directory/(NAME+"_"+suffix+".png"))


def in_blender(tmpdir):
    import bpy
    from mathutils import Euler
    bpy.ops.wm.read_factory_settings(use_empty=True)
    data = json.loads((tmpdir/"slab.json").read_text())
    mesh=bpy.data.meshes.new(NAME)
    mesh.from_pydata(data["vertices"],[],data["faces"])
    mesh.update()
    if mesh.validate():
        raise ValueError("Blender repaired an invalid face")
    uv=mesh.uv_layers.new(name="MoonbridgeUV")
    for face in mesh.polygons:
        for idx in face.loop_indices:
            v = mesh.vertices[mesh.loops[idx].vertex_index].co
            uv.uv[idx].vector=(.5+v.x/PROJECTION,.5+v.y/PROJECTION)
    obj=bpy.data.objects.new(NAME,mesh)
    bpy.context.collection.objects.link(obj)
    mat=bpy.data.materials.new("Moonbridge Gardens | limestone and brass")
    mat.use_nodes=True
    nodes,links=mat.node_tree.nodes,mat.node_tree.links
    shader=nodes.get("Principled BSDF")
    for i,(key,dst) in enumerate(PBR.items()):
        path=tmpdir/(NAME+"_"+key+".png")
        texture=nodes.new("ShaderNodeTexImage")
        texture.location=(-500,320-i*265)
        img=bpy.data.images.load(str(path))
        img.colorspace_settings.name="sRGB" if key=="Limestone" else "Non-Color"
        img.pack()
        img.filepath="//"+path.name
        texture.image=img
        if key=="Normal":
            normal=nodes.new("ShaderNodeNormalMap")
            normal.location=(-160,-100)
            normal.uv_map=uv.name
            links.new(texture.outputs["Color"],normal.inputs["Color"])
            links.new(normal.outputs[0],shader.inputs[dst])
        else:
            links.new(texture.outputs["Color"],shader.inputs[dst])
        if key=="Limestone": nodes.active=texture
    mesh.materials.append(mat)
    bpy.context.view_layer.objects.active=obj
    obj.select_set(True)
    for area in bpy.context.screen.areas:
        if area.type=="VIEW_3D":
            space=area.spaces.active
            space.shading.color_type="TEXTURE"
            space.region_3d.view_distance=350
            space.region_3d.view_rotation=Euler((math.radians(15),0,0)).to_quaternion()
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/(NAME+".blend")),compress=True)
    output=MODEL/(NAME+".fbx")
    bpy.ops.export_scene.fbx(filepath=str(output),use_selection=True,object_types={"MESH"},
        axis_forward="Z",axis_up="Y",apply_scale_options="FBX_SCALE_UNITS",bake_space_transform=True,
        bake_anim=False,use_tspace=True,path_mode="COPY",embed_textures=True)
    fbx=output.read_bytes()
    for key in PBR:
        if (tmpdir/(NAME+"_"+key+".png")).read_bytes() not in fbx:
            raise ValueError("Missing embedded map "+key)
    print("Exported",data["triangles"],"triangles and",len(PBR),"embedded textures",flush=True)


def write_runtime_mask(layout, footprint):
    from shapely.geometry import box
    expanded = footprint.buffer(1)
    rows = []
    xmin,zmin,xmax,zmax = expanded.bounds
    for index in range(math.floor(zmin/2),math.floor(zmax/2)+1):
        band = expanded.intersection(box(xmin-1,index*2,xmax+1,index*2+2))
        spans = sorted((p.bounds[0],p.bounds[2]) for p in polygons(band))
        merged = []
        for left,right in spans:
            if merged and left <= merged[-1][1]+.1:
                merged[-1][1] = max(right,merged[-1][1])
            else:
                merged.append([left,right])
        # Round outwards: the strip includes the entire planting clearance.
        values = ", ".join(f"{v:g}" for a,b in merged for v in (math.floor(10*a)/10,math.ceil(10*b)/10))
        if values:
            rows.append(f"\t\t[{index}] = {{ {values} }},")
    def vec(key):
        return ", ".join(str(x) for x in layout[key])
    output = ROOT/"src/ReplicatedStorage/Shared/Config/MoonbridgeGardenSurface.luau"
    output.write_text("--!strict\n-- Generated from the Blender paving footprint. Rows span two hub-local Z studs.\n"
                      f"return {{\n\tcenter = Vector3.new({vec('meshCenter')}),\n"
                      f"\tsize = Vector3.new({vec('meshSize')}),\n\trows = {{\n"
                      +"\n".join(rows)+"\n\t},\n}\n",encoding="utf8")


def build():
    from shapely.geometry import shape
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender",default=shutil.which("blender"),required=not shutil.which("blender"))
    args=parser.parse_args()
    model_layout=SOURCE/"MoonbridgeGardensPlacement.json"
    layout=json.loads(model_layout.read_text())
    footprint=shape(layout["footprint"])
    if footprint.geom_type!="Polygon" or not footprint.is_valid:
        raise ValueError("Expected a connected island path footprint with garden cutouts")
    model=slab(footprint,layout)
    bbox=[(min(v[i] for v in model["vertices"]),max(v[i] for v in model["vertices"])) for i in range(3)]
    local=[bbox[0],bbox[2],[-bbox[1][1],-bbox[1][0]]]
    layout["meshCenter"]=[round((a+b)/2,6) for a,b in local]
    layout["meshSize"]=[round(b-a,6) for a,b in local]
    layout["triangles"]=model["triangles"]
    model_layout.write_text(json.dumps(layout,separators=(",",":"))+"\n")
    write_runtime_mask(layout,footprint)
    MODEL.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="moonbridge-") as tmp:
        temp=Path(tmp)
        (temp/"slab.json").write_text(json.dumps(model,separators=(",",":")))
        atlas(temp,footprint,shape(layout["pedestrianStone"]))
        subprocess.run([args.blender,"-b","--factory-startup","--python-exit-code","1","-P",str(Path(__file__).resolve()),"--",str(temp)],check=True)


if __name__=="__main__":
    if "--" in sys.argv:
        in_blender(Path(sys.argv[sys.argv.index("--")+1]))
    else:
        build()

