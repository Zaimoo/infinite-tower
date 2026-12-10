"""Build the Watchtower Blue courtyard with Blender in background mode.

Run: blender -b --factory-startup --python-exit-code 1 -P tools/blender/generate_watchtower_blue_courtyard.py
"""

import math
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from mathutils import Euler

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_castle_courtyard_ground as ground


TILE = 32
RES = 2048
NAME = "WatchtowerBlueCourtyard"
EXPORT = ground.ASSET_DIR / "watchtower_blue" / (NAME + ".fbx")
SOURCE = ground.REPO_ROOT / "assets-source" / "facilities" / "watchtower_blue" / (NAME + ".blend")


def bake_brick_maps(directory):
    """Cut 128 different blue basalt bricks into one periodic 32-stud square."""
    rng = np.random.default_rng(1472)
    axis = (np.arange(RES, dtype=np.float32) + 0.5) * TILE / RES
    # Image rows start at the top. Work in increasing UV coordinates for the normal map.
    u, v = np.meshgrid(axis, axis[::-1])
    noise = ground._tileable_noise
    block = noise(RES, 13, 141) - 0.5
    cleft = noise(RES, 48, 142) - 0.5
    grit = noise(RES, 312, 143) - 0.5
    pores = noise(RES, 800, 144) - 0.5
    u += 0.090 * cleft + 0.037 * grit
    v += 0.073 * (noise(RES, 39, 145) - 0.5) + 0.028 * grit

    rows, cols = 16, 8
    row_edges = 2.0 * np.arange(rows) + rng.uniform(-0.11, 0.11, rows)
    row_edges[0] = 0
    row = np.searchsorted(row_edges, v % TILE, side="right") - 1
    row_height = (np.roll(row_edges, -1) - row_edges) % TILE
    dy = ((v - row_edges[row]) % TILE) - 0.5 * row_height[row]

    # Move shared joints, so neighbouring hand-cut bricks still fit each other.
    shifts = 2 * (np.arange(rows) % 2) + rng.uniform(-0.19, 0.19, rows)
    joints = np.arange(cols) * 4.0 + rng.uniform(-0.31, 0.31, (rows, cols))
    joints[:, 0] = 0
    ux = (u - shifts[row]) % TILE
    col = np.zeros(row.shape, dtype=np.int8)
    for index in range(1, cols):
        col += ux >= joints[row, index]
    widths = (np.roll(joints, -1, axis=1) - joints) % TILE
    width = widths[row, col]
    dx = ux - joints[row, col] - width * 0.5

    def brick_values(low, high):
        return rng.uniform(low, high, (rows, cols)).astype(np.float32)[row, col]

    radius = brick_values(0.065, 0.16)
    half_x = 0.5 * width - 0.029
    half_y = 0.5 * row_height[row] - 0.029
    qx = np.abs(dx) - half_x + radius
    qy = np.abs(dy) - half_y + radius
    inset = radius - (np.hypot(np.maximum(qx, 0), np.maximum(qy, 0))
                      + np.minimum(np.maximum(qx, qy), 0))
    # A broken corner exposes the mortar bed underneath a small subset of stones.
    chip = brick_values(-0.56, 0.41)
    corner_x = np.sign(brick_values(-1, 1)) * dx
    corner_y = np.sign(brick_values(-1, 1)) * dy
    inset = np.minimum(inset, (half_x + half_y - corner_x - corner_y - chip) * 0.7071)
    inset += 0.025 * grit + 0.014 * pores
    bevel = np.clip((inset + 0.015) / brick_values(0.070, 0.12), 0, 1)
    stone = np.clip((inset + 0.014) / 0.043, 0, 1)

    # Low-contrast, broken mineral layers, plus a few fine surface fractures.
    strata = np.abs(np.sin(10.0 * dy + 2.8 * dx + 8.0 * cleft + 6.0 * block))
    lamina = (1 - strata) ** 8 * np.clip(2 * block + 0.4, 0, 1)
    crack_line = dy - brick_values(-0.75, 0.75) * dx - 0.22 * cleft - 0.065 * grit
    cracks = (brick_values(0, 1) < 0.095) * np.clip(1 - np.abs(crack_line) / 0.024, 0, 1)
    cracks *= np.clip(0.55 - dx + 0.6 * block, 0, 1)
    height = (bevel * (0.062 + brick_values(-0.014, 0.014)) +
              stone * (0.016 * cleft + 0.006 * grit + 0.004 * lamina - 0.018 * cracks) +
              0.0016 * pores)
    slope_u = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * (RES / (2 * TILE))
    slope_v = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * (RES / (2 * TILE))
    inv_length = 1 / np.sqrt(1 + slope_u ** 2 + slope_v ** 2)
    normals = np.stack((-slope_u * inv_length, -slope_v * inv_length, inv_length), axis=-1)

    edge_wear = np.clip(1 - np.abs(inset - 0.09) / 0.085, 0, 1)
    edge_wear *= np.clip(0.50 + 1.6 * cleft + 0.6 * grit, 0, 1)
    tone = (brick_values(-9, 9) + 14 * block + 13 * cleft + 11 * grit + 8 * pores
            + 6 * lamina + 13 * edge_wear - 12 * cracks)
    hue = brick_values(-1.0, 1.0)
    rock = np.stack((81 + tone + hue * 3, 94 + tone, 112 + tone - hue * 4), axis=-1)
    mortar = np.stack([base + 11 * grit + 9 * pores for base in (48, 53, 61)], axis=-1)
    color = mortar + stone[:, :, None] * (rock - mortar)
    roughness = 0.90 - stone * (0.115 + brick_values(-0.045, 0.045) + 0.09 * edge_wear)
    roughness += 0.06 * grit + 0.035 * cleft

    def save_map(label, rgb):
        pixels = np.empty((RES, RES, 4), dtype=np.uint8)
        pixels[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
        pixels[:, :, 3] = 255
        filename = directory / ("WatchtowerBlue_" + label + ".png")
        ground.write_png_rgba(filename, pixels)
        return filename

    return (save_map("Color", color), save_map("Normal", (normals + 1) * 127.5),
            save_map("Roughness", roughness[:, :, None] * 255))


def make_floor(material):
    """Closed slab. Split at texture repeats so each UV island fits in [0, 1]."""
    xs = list(range(0, int(ground.COURTYARD_W), TILE)) + [int(ground.COURTYARD_W)]
    ys = list(range(0, int(ground.COURTYARD_L), TILE)) + [int(ground.COURTYARD_L)]
    verts, faces, uvs = [], [], []
    for z in (ground.SKIRT_BOTTOM_Y, ground.FLOOR_Y):
        for y in ys:
            for x in xs:
                verts.append((x - ground.COURTYARD_W / 2, y - ground.COURTYARD_L / 2, z))
    upper = len(xs) * len(ys)

    def quad(indices, width, height):
        faces.append(indices)
        uvs.append(((0, 0), (width / TILE, 0), (width / TILE, height / TILE), (0, height / TILE)))

    for j in range(len(ys) - 1):
        for i in range(len(xs) - 1):
            a = j * len(xs) + i
            b, d, c = a + 1, a + len(xs), a + len(xs) + 1
            w, h = xs[i + 1] - xs[i], ys[j + 1] - ys[j]
            quad((a + upper, b + upper, c + upper, d + upper), w, h)
            quad((d, c, b, a), w, h)
            thickness = ground.FLOOR_Y - ground.SKIRT_BOTTOM_Y
            if i == 0:
                quad((d, a, a + upper, d + upper), h, thickness)
            if i == len(xs) - 2:
                quad((b, c, c + upper, b + upper), h, thickness)
            if j == 0:
                quad((a, b, b + upper, a + upper), w, thickness)
            if j == len(ys) - 2:
                quad((c, d, d + upper, c + upper), w, thickness)

    mesh = bpy.data.meshes.new("Courtyard_FlagstoneFloor")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    uv_layer = mesh.uv_layers.new(name="BrickUV")
    for face, coords in zip(mesh.polygons, uvs):
        for loop_index, uv in zip(face.loop_indices, coords):
            uv_layer.uv[loop_index].vector = uv
    obj = bpy.data.objects.new(NAME, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(material)
    return obj


def export_fbx(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.fbx(
        filepath=str(EXPORT),
        use_selection=True,
        object_types={"MESH"},
        axis_forward="Z",
        axis_up="Y",
        apply_scale_options="FBX_SCALE_UNITS",
        bake_space_transform=True,
        bake_anim=False,
        use_tspace=True,
        path_mode="COPY",
        embed_textures=True,
    )


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with tempfile.TemporaryDirectory(prefix="watchtower-blue-") as temp:
        maps = bake_brick_maps(Path(temp))
        material = ground.create_pbr_material("Watchtower Blue Basalt", *maps)
        material.use_backface_culling = True
        nodes = material.node_tree.nodes
        shader = nodes.get("Principled BSDF")
        shader.location = (0, 220)
        nodes.get("Material Output").location = (340, 220)
        nodes.get("Normal Map").location = (-280, -120)
        for socket, height in (("Base Color", 440), ("Roughness", 140), ("Normal", -160)):
            source = shader.inputs[socket].links[0].from_node
            if socket == "Normal":
                source = source.inputs["Color"].links[0].from_node
            source.location = (-580, height)
            if socket == "Base Color":
                nodes.active = source
        obj = make_floor(material)
        for node in material.node_tree.nodes:
            if node.type == "TEX_IMAGE":
                node.image.pack()
                node.image.filepath = "//" + node.image.name
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        for area in bpy.context.screen.areas:
            if area.type == "VIEW_3D":
                space = area.spaces.active
                space.shading.color_type = "TEXTURE"
                space.clip_end = 2000
                space.region_3d.view_distance = 210
                space.region_3d.view_rotation = Euler((math.radians(34), 0, math.radians(-14))).to_quaternion()
        for path in (EXPORT, SOURCE):
            path.parent.mkdir(parents=True, exist_ok=True)
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE), compress=True)
        export_fbx(obj)


if __name__ == "__main__":
    main()
