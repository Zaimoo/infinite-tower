# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26,<3", "Pillow>=10,<13", "scipy>=1.12,<2", "shapely>=2.1,<3"]
# ///
"""Rebuild the single Compass Court paving mesh and embedded-texture FBX.

Run: uv run tools/blender/build_compass_court_paths.py --blender /path/to/blender
Pass --inputs DIR to install revised compass-refined-footprint.wkt,
compass-refined-paving.png and compass-refined-relief.png. Coordinates are plot X,Z, with negative Z at the top
of the source texture. Blender is invoked in background mode for the final export.
"""

import argparse
import json
import math
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ASSET = "CompassCourtPaths"
INPUTS = ("compass-refined-footprint.wkt", "compass-refined-paving.png", "compass-refined-relief.png")
MAPS = ("Color", "Normal", "Roughness", "Metalness")
WIDTH, DEPTH = 160.0, 132.0
BOTTOM, TOP = -.045, .075
REPO = Path(__file__).resolve().parents[2]


def make_slab(footprint_file):
    from shapely import constrained_delaunay_triangles, from_wkt
    from shapely.geometry.polygon import orient

    exact = from_wkt(footprint_file.read_text(encoding="utf-8-sig"))
    if exact.geom_type != "Polygon" or not exact.is_valid:
        raise ValueError("The paving must be one connected valid polygon")
    # Less than half a source texel. Retain the shape and topology while keeping
    # short smoothing arcs out of the triangle budget of an imported MeshPart.
    poly = orient(exact.simplify(.012, preserve_topology=True), sign=1)
    if len(exact.interiors) != len(poly.interiors):
        raise ValueError("Lost a paving cutout while simplifying")
    points, lookup, upper, walls = [], {}, [], []

    def vertex(xy):
        xy = tuple(xy[:2])
        if xy not in lookup:
            lookup[xy] = len(points)
            points.append(xy)
        return lookup[xy]

    # CCW in plot X,Z becomes clockwise after (x,z) -> Blender (x,-z).
    # Build the upper face with the opposite order, toward Blender +Z.
    tris = constrained_delaunay_triangles(poly)
    for tri in tris.geoms:
        indices = [vertex(xy) for xy in orient(tri, sign=-1).exterior.coords[:-1]]
        if len(indices) != 3:
            raise ValueError("Unexpected non-triangle from constrained triangulation")
        upper.append(indices)
    if not math.isclose(sum(t.area for t in tris.geoms), poly.area, abs_tol=1.e-6):
        raise ValueError("Triangle area does not match the footprint with its cutouts")

    for ring in [poly.exterior, *poly.interiors]:
        ids = [vertex(xy) for xy in ring.coords]
        walls.extend(zip(ids, ids[1:]))
    return {"points": points, "upper": upper, "walls": walls, "area": poly.area}


def make_maps(inputs, destination):
    import numpy as np
    from PIL import Image
    from scipy import ndimage

    with Image.open(inputs / INPUTS[1]) as src:
        rgba = np.asarray(src.convert("RGBA"))
    with Image.open(inputs / INPUTS[2]) as src:
        relief = np.asarray(src.convert("L"))
    ny, nx = relief.shape
    if rgba.shape[:2] != (ny, nx) or abs(nx / ny - WIDTH / DEPTH) > .001:
        raise ValueError("Color and relief must share the 160 by 132 plot projection")
    active = rgba[:, :, 3] >= 128
    if not active.any() or active.all():
        raise ValueError("Supply the approved RGBA color map with its footprint mask")

    # No transparency on the exported material. Bleed the top texels beyond
    # the cut mesh so filtering the atlas cannot reveal dark transparency.
    dilated = ndimage.maximum_filter(active, size=25)
    ys, xs = np.nonzero(dilated & ~active)
    nearest = ndimage.distance_transform_edt(~active, return_distances=False, return_indices=True)
    ey, ex = nearest[:, ys, xs]
    del nearest
    rgb = rgba[:, :, :3].copy()
    rgb[~dilated] = (60, 73, 86)
    rgb[ys, xs] = rgb[ey, ex]
    Image.fromarray(rgb).save(destination / (ASSET + "_Color.png"), compress_level=8)

    height = relief.astype(np.float32) / 255.
    height[ys, xs] = height[ey, ex]
    height[~dilated] = .5
    # Physical relief is 0.09 studs over the full grayscale range. Image rows
    # grow toward -UV.v, hence the positive row derivative for tangent green.
    height = ndimage.gaussian_filter(height, sigma=.58)
    row, col = np.gradient(height, DEPTH / ny, WIDTH / nx)
    sx, sy = -.09 * col, .09 * row
    length = np.sqrt(1 + sx*sx + sy*sy)
    normals = np.empty((ny, nx, 3), dtype=np.uint8)
    for i, component in enumerate((sx, sy, 1.0)):
        normals[:, :, i] = np.rint(127.5 * (component / length + 1)).astype(np.uint8)
    Image.fromarray(normals).save(destination / (ASSET + "_Normal.png"), compress_level=8)

    # The warm brass line and compass ticks are the only metallic surface.
    warmth = rgb[:, :, 0].astype(np.float32) - rgb[:, :, 2].astype(np.float32)
    brass = np.clip((warmth - 8) / 62., 0, 1)
    rough = np.clip(.84 - .08 * height - .34 * brass, 0, 1)
    for name, field in (("Metalness", .78 * brass), ("Roughness", rough)):
        Image.fromarray(np.rint(255 * field).astype(np.uint8)).save(
            destination / (ASSET + "_" + name + ".png"), compress_level=8)


def make_material(model_dir):
    import bpy

    mat = bpy.data.materials.new("Compass Court | slate and brass")
    mat.use_nodes = True
    tree = mat.node_tree
    shader = tree.nodes.get("Principled BSDF")
    shader.location = (260, 0)
    tree.nodes.get("Material Output").location = (580, 0)
    sockets = {"Color": "Base Color", "Metalness": "Metallic", "Roughness": "Roughness"}
    for i, name in enumerate(MAPS):
        tex = tree.nodes.new("ShaderNodeTexImage")
        tex.location = (-460, 280-i*255)
        tex.label = name
        tex.image = bpy.data.images.load(str(model_dir / (ASSET + "_" + name + ".png")))
        tex.image.colorspace_settings.name = "sRGB" if name == "Color" else "Non-Color"
        tex.image.pack()
        if name == "Normal":
            norm = tree.nodes.new("ShaderNodeNormalMap")
            norm.uv_map = "PavingUV"
            norm.location = (-100, 0)
            tree.links.new(tex.outputs["Color"], norm.inputs["Color"])
            tree.links.new(norm.outputs["Normal"], shader.inputs["Normal"])
        else:
            tree.links.new(tex.outputs["Color"], shader.inputs[sockets[name]])
        if name == "Color":
            tree.nodes.active = tex
    return mat


def export_blender(staged_slab, source_dir, model_dir):
    from collections import Counter
    import bpy
    from mathutils import Euler

    bpy.ops.wm.read_factory_settings(use_empty=True)
    d = json.loads(staged_slab.read_text())
    xy = d["points"]
    count = len(xy)
    vertices = [(x, -z, y) for y in (TOP, BOTTOM) for x, z in xy]
    upper = d["upper"]
    faces = upper + [[k + count for k in reversed(face)] for face in upper]
    uv = [(x / WIDTH + .5, .5 - z / DEPTH) for x, z in xy]
    face_uv = [[uv[k % count] for k in face] for face in faces]
    for a, b in d["walls"]:
        faces.append([a, b, b + count, a + count])
        # Unwrap the submerged returns as a narrow strip into the texture
        # interior. The left side of each (outer or hole) contour is solid.
        dx, dz = xy[b][0] - xy[a][0], xy[b][1] - xy[a][1]
        length = math.hypot(dx, dz)
        du, dv = -dz/length*(TOP-BOTTOM)/WIDTH, -dx/length*(TOP-BOTTOM)/DEPTH
        face_uv.append([uv[a], uv[b], (uv[b][0]+du, uv[b][1]+dv), (uv[a][0]+du, uv[a][1]+dv)])

    edges = Counter(tuple(sorted((a, b))) for face in faces for a, b in zip(face, face[1:] + face[:1]))
    if any(n != 2 for n in edges.values()):
        raise ValueError("Found open or non-manifold slab edge")
    mesh = bpy.data.meshes.new(ASSET)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    if mesh.validate():
        raise ValueError("Blender repaired an invalid face")
    if min(poly.normal.z for poly in list(mesh.polygons)[:len(upper)]) < .999:
        raise ValueError("Flipped upper paving triangle")
    if max(poly.normal.z for poly in list(mesh.polygons)[len(upper):2*len(upper)]) > -.999:
        raise ValueError("Flipped lower paving triangle")
    layer = mesh.uv_layers.new(name="PavingUV")
    for face, coords in zip(mesh.polygons, face_uv):
        for index, coord in zip(face.loop_indices, coords):
            layer.uv[index].vector = coord
    obj = bpy.data.objects.new(ASSET, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(make_material(model_dir))
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            view = area.spaces.active
            view.shading.color_type = "TEXTURE"
            view.region_3d.view_distance = 145
            view.region_3d.view_rotation = Euler((math.radians(15), 0, 0)).to_quaternion()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(source_dir / (ASSET + ".blend")), compress=True)
    output = model_dir / (ASSET + ".fbx")
    bpy.ops.export_scene.fbx(
        filepath=str(output), use_selection=True, object_types={"MESH"},
        axis_forward="Z", axis_up="Y", apply_scale_options="FBX_SCALE_UNITS", bake_space_transform=True,
        bake_anim=False, use_tspace=True, path_mode="COPY", embed_textures=True,
    )
    contents = output.read_bytes()
    for name in MAPS:
        image = model_dir / (ASSET + "_" + name + ".png")
        if image.name.encode() not in contents or image.read_bytes() not in contents:
            raise ValueError(f"FBX lost the embedded image {image.name}")
    print(f"{ASSET}: {count*2} vertices, {2*len(upper)+2*len(d['walls'])} triangles, {d['area']:.3f} square studs", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inputs", type=Path)
    parser.add_argument("--blender", default=shutil.which("blender"))
    parser.add_argument("--output-root", type=Path, default=REPO)
    args = parser.parse_args()
    if not args.blender:
        parser.error("Pass the Blender executable with --blender")
    source = args.output_root.resolve() / "assets-source/facilities/compass_court"
    model = args.output_root.resolve() / "assets/models/facilities/compass_court"
    for directory in (source, model):
        directory.mkdir(exist_ok=True, parents=True)
    if args.inputs:
        for name in INPUTS:
            inp = args.inputs / name
            if not inp.is_file():
                parser.error(f"Missing production input {inp}")
        for name in INPUTS:
            inp = args.inputs / name
            if inp.resolve() != (source / name).resolve():
                shutil.copy2(inp, source / name)
    with tempfile.TemporaryDirectory(prefix="compass-court-") as tmp:
        slab_file = Path(tmp) / "slab.json"
        slab_file.write_text(json.dumps(make_slab(source / INPUTS[0])), encoding="utf-8")
        make_maps(source, model)
        command = [args.blender, "-b", "--factory-startup", "--python-exit-code", "1",
                   "-P", str(Path(__file__).resolve()), "--", str(slab_file), str(source), str(model)]
        subprocess.run(command, check=True)


if __name__ == "__main__":
    if "--" in sys.argv:
        export_blender(*(Path(arg) for arg in sys.argv[sys.argv.index("--")+1:]))
    else:
        main()
