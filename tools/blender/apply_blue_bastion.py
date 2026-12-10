"""Bake Watchtower Blue stone onto the existing fortress UVs; retain its FBX hierarchy.

Run in Blender: blender -b --factory-startup --python-exit-code 1 -P tools/blender/apply_blue_bastion.py
"""

import hashlib
import tempfile
from pathlib import Path
import sys

import bpy
import numpy as np
import OpenImageIO as oiio
from io_scene_fbx import parse_fbx

sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_fortress_castle_v2 import export_roblox_fbx


REPO = Path(__file__).resolve().parents[2]
DEST = REPO / "assets/models/facilities/fortress_castle_v2"
SOURCE = DEST / "fortress_castle_v2.blend"
GROUND = REPO / "assets-source/facilities/watchtower_blue/WatchtowerBlueCourtyard.blend"
# Palette (sRGB) and physical repeat width/height in studs from the chosen material study.
STONE = {
    "wall": ("596d82", (38, 29)),
    "trim": ("8092a1", (46, 37)),
    "base": ("354756", (49, 32)),
    "roof": ("2d4059", (40, 19)),
}


def srgb_to_linear(value):
    return np.where(value <= 0.04045, value / 12.92, ((value + 0.055) / 1.055) ** 2.4)


def palette_color(hex_value):
    return srgb_to_linear(np.array(list(bytes.fromhex(hex_value))) / 255)


def linear_to_srgb(value):
    return np.where(value <= 0.0031308, value * 12.92, 1.055 * value**(1/2.4) - 0.055)


def read_rgb(path):
    image = oiio.ImageInput.open(str(path))
    if not image:
        raise OSError(oiio.geterror())
    try:
        return image.read_image(format=oiio.UINT8)[:, :, :3].copy()
    finally:
        image.close()


def write_rgb(path, array):
    image = oiio.ImageOutput.create(str(path))
    spec = oiio.ImageSpec(array.shape[1], array.shape[0], array.shape[2], oiio.UINT8)
    spec.attribute("png:compressionLevel", 9)
    if not image.open(str(path), spec) or not image.write_image(array) or not image.close():
        raise OSError(image.geterror())


def ground_mipmaps(temp):
    """Filter the 2K courtyard maps down to the texel density of each castle face."""
    with bpy.data.libraries.load(str(GROUND)) as (source, target):
        target.images = [n for n in source.images if n.startswith("WatchtowerBlue_")]
    layers = {}
    for image in target.images:
        path = temp / image.name
        path.write_bytes(image.packed_file.data)
        layers[path.stem.split("_")[-1]] = read_rgb(path).astype(np.float32) / 255
        bpy.data.images.remove(image)
    # The wall atlas covers much more area than the tile. Give the recessed
    # mortar a narrow contrast shoulder before filtering away sub-texel detail.
    joint = np.clip((82 - layers["Color"][:,:,2]*255) / 16, 0, 1)
    shoulder = np.maximum.reduce([joint, np.roll(joint, 2, 0), np.roll(joint, -2, 0),
                                  np.roll(joint, 2, 1), np.roll(joint, -2, 1)])
    albedo = srgb_to_linear(layers["Color"]) * (1 - 0.16*joint - 0.24*(shoulder-joint))[:,:,None]
    channels = [albedo, layers["Normal"]*2-1, layers["Roughness"][:, :, :1]]
    mips = [np.concatenate(channels, axis=-1)]
    while mips[-1].shape[0] > 1:
        a = mips[-1]
        mips.append((a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) * 0.25)
    return mips


def role_for_component(is_tower, lo, hi):
    x, y, z = (lo + hi) * 0.5
    dx, dy, dz = hi - lo
    if is_tower:
        if (37.75 < lo[2] < 38 and dz > 12) or (41.30 < lo[2] < 41.60 and 4 < dz < 4.6):
            return "roof"
        if lo[2] >= 51.8 or (dz < 0.4 and (22.1 < z < 22.35 or 37.4 < z < 37.75)):
            return None  # Beacon, metal collar and stringcourse.
        if hi[2] < 7.8:
            return "base"
        if dz > 20 and min(dx,dy) > 12 or (35.9 < z < 37.3 or 37.9 < z < 40) and dz > 1.3:
            return "wall"
        if dz > 5 and min(dx,dy) < 0.5:
            return None  # Iron window mullions.
        return "trim"
    if hi[2] < 4.6:
        return "base"
    if dz < 0.32 and (21.2 < z < 21.55 or 26.47 < z < 26.77):
        return None  # Iron beneath coping stones.
    gate_x = 0 if y > 0 else 14
    if dz > 12 and min(dx,dy) > 3.2 or abs(abs(y)-57) < 2 and abs(x-gate_x) < 6 and dz > 8:
        return "wall"
    if dz > 1.5 and (22 < z < 23.5 or 25 < z < 29.2) and max(dx,dy) < 4:
        return "wall"
    return "trim"


def vertex_roles(mesh, points, is_tower):
    # The original builder joined each tower and wall into an atlas mesh.
    # Connected components still correspond to its actual individual masonry pieces.
    component = list(range(len(points)))
    def root(i):
        while component[i] != i:
            component[i] = component[component[i]]
            i = component[i]
        return i
    for edge in mesh.edges:
        a,b = edge.vertices
        component[root(a)] = root(b)
    groups = {}
    for i in range(len(points)):
        groups.setdefault(root(i), []).append(i)
    roles = [None] * len(points)
    for group in groups.values():
        vertices = points[group]
        role = role_for_component(is_tower, vertices.min(axis=0), vertices.max(axis=0))
        for i in group:
            roles[i] = role
    return roles


def course_uv(points, normal, role):
    axis = np.abs(normal).argmax()
    if axis == 2:
        st = points[:, [0, 1]]
    elif axis == 0:
        st = np.column_stack((points[:, 1] * np.sign(normal[0]), points[:, 2]))
    else:
        st = np.column_stack((-points[:, 0] * np.sign(normal[1]), points[:, 2]))
    return st / STONE[role][1]


def tangent_frame(edges, uv_edges, normal):
    tangent, bitangent = np.linalg.solve(uv_edges, edges)
    tangent -= tangent.dot(normal) * normal
    tangent /= np.linalg.norm(tangent)
    cross = np.cross(normal, tangent)
    return np.stack((tangent, cross * np.sign(cross.dot(bitangent)), normal))


def sample_repeat(image, coords):
    pixel = (coords * (1,-1)) * image.shape[0] - 0.5
    p = np.floor(pixel).astype(int)
    fx,fy = (pixel - p).astype(np.float32).T[:, :, None]
    x,y = (p % image.shape[0]).T
    xx,yy = ((p+1) % image.shape[0]).T
    return (image[y,x]*(1-fx) + image[y,xx]*fx)*(1-fy) + (image[yy,x]*(1-fx) + image[yy,xx]*fx)*fy


def pad_islands(layers, coverage, margin=6):
    # Expand the nearest occupied atlas texel into blank gutters, including
    # the original hardware texels so padding cannot bleed across those islands.
    for _ in range(margin):
        added = np.zeros_like(coverage)
        for dy,dx in ((-1,0),(1,0),(0,-1),(0,1),(-1,-1),(1,1),(-1,1),(1,-1)):
            dest = (slice(max(0,dy),coverage.shape[0]+min(0,dy)), slice(max(0,dx),coverage.shape[1]+min(0,dx)))
            src = (slice(max(0,-dy),coverage.shape[0]-max(0,dy)), slice(max(0,-dx),coverage.shape[1]-max(0,dx)))
            fill = ~coverage[dest] & ~added[dest] & coverage[src]
            py, px = np.nonzero(fill)
            for layer in layers.values():
                layer[dest][py,px] = layer[src][py,px]
            added[dest] |= fill
        coverage |= added


def bake(mesh, name, mips, temp, resolution, scalar):
    layers = {}
    for key in (("Roughness", "Metalness") if scalar else ("Color", "Normal")):
        image = read_rgb(DEST / f"{name}_{key}Map.png")
        if image.shape[0] != resolution:
            roi = oiio.ROI(0, resolution, 0, resolution, 0, 1, 0, image.shape[2])
            image = oiio.ImageBufAlgo.resize(oiio.ImageBuf(image), filtername="triangle", roi=roi).get_pixels(oiio.UINT8)
        layers[key] = image[:, :, :1].copy() if scalar else image
    coverage = np.zeros((resolution, resolution), dtype=bool)
    points = np.array([v.co[:] for v in mesh.vertices])
    atlas = np.array([v.vector[:] for v in mesh.uv_layers[0].uv])
    roles = vertex_roles(mesh, points, name == "Castle_Towers")
    tint = {role:palette_color(color) / palette_color("515e70") for role,(color,_) in STONE.items()}
    mesh.calc_loop_triangles()
    for tri in mesh.loop_triangles:
        vertices = list(tri.vertices)
        role = roles[vertices[0]]
        xyz = points[vertices]
        uv = atlas[list(tri.loops)]
        corners = (uv * (1,-1) + (0,1)) * resolution - 0.5
        edge_matrix = corners[1:] - corners[0]
        if abs(np.linalg.det(edge_matrix)) < 1e-8:
            continue
        left,top = np.maximum(np.ceil(corners.min(axis=0)).astype(int), 0)
        right,bottom = np.minimum(np.floor(corners.max(axis=0)).astype(int), resolution-1)
        yy,xx = np.mgrid[top:bottom+1, left:right+1]
        pos = np.stack((xx, yy), axis=-1)
        weights = (pos-corners[0]) @ np.linalg.inv(edge_matrix)
        inside = (weights.min(axis=-1) >= -1e-8) & (weights.sum(axis=-1) <= 1.00000001)
        if not inside.any():
            continue
        y, x = yy[inside], xx[inside]
        coverage[y, x] = True
        if not role:
            continue
        normal = np.array(mesh.polygons[tri.polygon_index].normal)
        stone_uv = course_uv(xyz, normal, role)
        stone_edges = stone_uv[1:] - stone_uv[0]
        coords = stone_uv[0] + weights[inside] @ stone_edges
        footprint = np.linalg.norm(np.linalg.solve(edge_matrix, stone_edges), axis=1).max() * mips[0].shape[0]
        level = int(np.clip(np.log2(max(1, footprint))-0.5, 0, len(mips)-1))
        sample = sample_repeat(mips[level], coords)
        if scalar:
            layers["Roughness"][y,x] = np.rint(sample[:,6:7] * 255).astype(np.uint8)
            layers["Metalness"][y,x] = 0
            continue
        rgb = linear_to_srgb(sample[:,:3] * tint[role])
        layers["Color"][y,x] = np.rint(np.clip(rgb,0,1) * 255).astype(np.uint8)
        # The packed UV islands are rotated and mirrored. Convert the courtyard
        # tangent-space normal through the face basis into the castle atlas basis.
        edges = xyz[1:] - xyz[0]
        stone_frame = tangent_frame(edges, stone_edges, normal)
        atlas_frame = tangent_frame(edges, uv[1:] - uv[0], normal)
        detail = sample[:,3:6] * 0.78
        detail[:,2] += 0.22
        detail = detail @ (stone_frame @ atlas_frame.T)
        detail /= np.linalg.norm(detail,axis=1,keepdims=True)
        layers["Normal"][y,x] = np.rint(np.clip(detail*0.5+0.5,0,1)*255).astype(np.uint8)

    pad_islands(layers, coverage, margin=6*resolution//2048)
    for key,image in layers.items():
        path = temp / f"{name}_{key}Map.png"
        write_rgb(path, image)
        block = bpy.data.images[f"{name}_{key}"]
        new = bpy.data.images.load(str(path), check_existing=False)
        new.colorspace_settings.name = block.colorspace_settings.name
        new.pack()
        new.filepath = "//" + path.name
        block.user_remap(new)
        bpy.data.images.remove(block)
        new.name = f"{name}_{key}"
    print(f"Baked {name} on {len(mesh.loop_triangles)} triangles at {resolution}px", flush=True)


def main():
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE))
    with tempfile.TemporaryDirectory(dir=DEST, prefix=".blue_bastion_") as work:
        temp = Path(work)
        mips = ground_mipmaps(temp)
        for objname, atlas in (("Castle_CurtainWalls_And_Gates","Castle_Walls"), ("Castle_CornerTowers","Castle_Towers")):
            mesh = bpy.data.objects[objname].data
            bake(mesh, atlas, mips, temp, resolution=4096, scalar=False)
            bake(mesh, atlas, mips, temp, resolution=2048, scalar=True)
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(temp / SOURCE.name), relative_remap=False, compress=True)
        fbx = temp / SOURCE.with_suffix(".fbx").name
        export_roblox_fbx(bpy.data.objects["FortressCastle_Root"], str(fbx))
        root, _ = parse_fbx.parse(str(fbx))
        objects = next(i for i in root.elems if i.id == b"Objects")
        assert sum(i.id == b"Geometry" for i in objects.elems) == 4
        embedded = {hashlib.sha256(c.props[0]).digest() for v in objects.elems if v.id == b"Video"
                    for c in v.elems if c.id == b"Content"}
        for image in bpy.data.images:
            if image.packed_file:
                assert hashlib.sha256(image.packed_file.data).digest() in embedded, image.name
        for path in [*temp.glob("Castle_*Map.png"), fbx, temp / SOURCE.name]:
            path.replace(DEST / path.name)
        print(f"Exported four original meshes and {len(embedded)} embedded textures to {DEST}", flush=True)


if __name__ == "__main__":
    main()
