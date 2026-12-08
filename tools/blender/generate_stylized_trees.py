"""Generate 4 stylized alpha-card trees in Blender matching the user's 4 reference images (Pass 2 Refined):
  1. HeroOakTree.fbx        - Stylized Roblox/Ghibli puffy leaf-card oak with spherical normals
  2. HighlandPineTree.fbx   - Natural conifer spruce with wide drooping boughs, bare spire & needle cards
  3. SakuraBlossomTree.fbx  - Japanese cherry blossom with airy luminous pink clouds & visible dark twigs
  4. WeepingWillowTree.fbx  - Painterly weeping willow with open Y-fork & wispy hanging vine curtains

Run via:
  "C:/Program Files (x86)/Steam/steamapps/common/Blender/blender.exe" -b --factory-startup -P tools/blender/generate_stylized_trees.py
"""

from __future__ import annotations

import math
import os
import random
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[2]
ENV_DIR = REPO_ROOT / "assets" / "meshes" / "environment"
TEX_DIR = ENV_DIR / "textures"
PREVIEW_DIR = Path(
    os.environ.get(
        "TREE_PREVIEW_DIR",
        r"C:\Users\enter\.gemini\antigravity\brain\b8f41bba-0564-4d4b-8038-199a67d7004e\scratch",
    )
)

MAX_TRIS_PER_MESHPART = 9600
TEX_SIZE = 1024


# ---------------------------------------------------------------------------
# Scene & Cycles Setup
# ---------------------------------------------------------------------------

def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.display_settings.display_device = "sRGB"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0

    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    use_gpu = False
    for backend in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = backend
            prefs.get_devices()
            for dev in prefs.devices:
                dev.use = dev.type == backend
                if dev.use:
                    use_gpu = True
            if use_gpu:
                break
        except Exception:
            pass
    scene.cycles.device = "GPU" if use_gpu else "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.cycles.transparent_max_bounces = 32
    scene.cycles.max_bounces = 8
    print(f"[Cycles] Device={'GPU' if use_gpu else 'CPU'} ({prefs.compute_device_type})")


def ensure_dirs() -> None:
    ENV_DIR.mkdir(parents=True, exist_ok=True)
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)


def clear_objects() -> None:
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)
    for light in list(bpy.data.lights):
        if light.users == 0:
            bpy.data.lights.remove(light)
    for cam in list(bpy.data.cameras):
        if cam.users == 0:
            bpy.data.cameras.remove(cam)


def link_obj(obj: bpy.types.Object) -> bpy.types.Object:
    bpy.context.collection.objects.link(obj)
    return obj


def set_active_only(objs: list[bpy.types.Object], active: bpy.types.Object) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active


# ---------------------------------------------------------------------------
# Fast Numpy RGBA Image Post-Processing (Edge Bleed + Crisp Alpha)
# ---------------------------------------------------------------------------

def postprocess_alpha_card_png(
    path: Path,
    alpha_low: float = 0.14,
    alpha_high: float = 0.58,
    dilate_iters: int = 28,
) -> Path:
    """Dilates RGB into transparent pixels (zero mipmap dark halos in Roblox) and sharpens alpha."""
    img = bpy.data.images.load(str(path), check_existing=False)
    w, h = img.size
    arr = np.array(img.pixels[:], dtype=np.float32).reshape((h, w, 4))

    alpha = arr[:, :, 3].copy()
    rgb = arr[:, :, :3].copy()

    t = np.clip((alpha - alpha_low) / max(1e-4, alpha_high - alpha_low), 0.0, 1.0)
    alpha_clean = t * t * (3.0 - 2.0 * t)

    valid = alpha > 0.25
    out_rgb = rgb.copy()

    mask = valid.copy()
    for _ in range(dilate_iters):
        if mask.all():
            break
        p_rgb = np.pad(out_rgb, ((1, 1), (1, 1), (0, 0)), mode="edge")
        p_m = np.pad(mask.astype(np.float32), ((1, 1), (1, 1)), mode="constant", constant_values=0.0)

        acc = np.zeros_like(out_rgb)
        cnt = np.zeros((h, w), dtype=np.float32)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                nm = p_m[1 + dy : 1 + dy + h, 1 + dx : 1 + dx + w]
                acc += p_rgb[1 + dy : 1 + dy + h, 1 + dx : 1 + dx + w, :] * nm[:, :, None]
                cnt += nm

        fill = (~mask) & (cnt > 0.0)
        if not fill.any():
            break
        out_rgb[fill] = acc[fill] / cnt[fill, None]
        mask[fill] = True

    if (~mask).any() and valid.any():
        out_rgb[~mask] = out_rgb[valid].mean(axis=0)

    out = np.concatenate([np.clip(out_rgb, 0.0, 1.0), alpha_clean[:, :, None]], axis=2)
    img.pixels.foreach_set(out.ravel())
    img.file_format = "PNG"
    img.filepath_raw = str(path)
    img.save()
    bpy.data.images.remove(img)
    return path


def save_numpy_rgba(arr_rgba: np.ndarray, out_path: Path) -> Path:
    h, w, _ = arr_rgba.shape
    img = bpy.data.images.new(out_path.stem, width=w, height=h, alpha=True)
    img.colorspace_settings.name = "sRGB"
    img.pixels.foreach_set(np.clip(arr_rgba, 0.0, 1.0).astype(np.float32).ravel())
    img.file_format = "PNG"
    img.filepath_raw = str(out_path)
    img.save()
    bpy.data.images.remove(img)
    return out_path


# ---------------------------------------------------------------------------
# Stylized Bark Textures (Pure Numpy - Clean, Seamless, Stylized)
# ---------------------------------------------------------------------------

def generate_stylized_bark_texture(
    name: str,
    c_dark: tuple[float, float, float],
    c_mid: tuple[float, float, float],
    c_light: tuple[float, float, float],
    freq_x: float = 10.0,
    freq_y: float = 2.0,
    horizontal_bands: bool = False,
    soft_rings: bool = False,
    size: int = 512,
) -> Path:
    ys = np.linspace(0.0, math.tau, size, endpoint=False, dtype=np.float32)[:, None]
    xs = np.linspace(0.0, math.tau, size, endpoint=False, dtype=np.float32)[None, :]

    if soft_rings:
        # Ref 1 Oak bark: smooth warm cinnamon wood with very subtle soft vertical wood grain
        v_soft = 0.5 + 0.5 * np.sin(xs * 7.0 + 0.25 * np.sin(ys * 1.0))
        v_fine = 0.5 + 0.5 * np.sin(xs * 13.0 - ys * 1.0 + 0.5)
        h_subtle = 0.5 + 0.5 * np.sin(ys * 5.0 + 0.3 * np.sin(xs * 2.0))
        h_val = 0.35 + 0.36 * v_soft + 0.18 * v_fine + 0.11 * h_subtle
    elif horizontal_bands:
        # Ref 3 Sakura bark: rich dark cherry bark with subtle lenticel bands & organic ridges
        warp = 0.35 * np.sin(xs * 2.0 + ys) + 0.18 * np.cos(xs * 3.0 - ys * 2.0)
        v_grain = 0.5 + 0.5 * np.sin(xs * 8.0 + 0.6 * np.sin(ys * 2.0))
        lenticel = np.abs(np.sin(ys * 10.0 + warp * 2.0)) ** 4.5
        patch = 0.5 + 0.5 * np.sin(xs * 3.0 + ys * 2.0) * np.cos(xs * 2.0 - ys * 3.0)
        h_val = 0.32 + 0.30 * v_grain + 0.28 * lenticel * (0.4 + 0.6 * patch)
        h_val += 0.10 * np.sin(xs * 17.0 + ys) * np.cos(xs * 7.0 - ys * 2.0)
    else:
        warp = 0.42 * np.sin(ys * freq_y + 0.5 * np.cos(xs * 2.0)) + 0.20 * np.cos(ys * (freq_y * 2.0) - xs)
        r1 = 0.5 + 0.5 * np.sin(xs * freq_x + warp * 2.2)
        r2 = 0.5 + 0.5 * np.sin(xs * (freq_x * 1.7) - ys - warp * 1.4 + 1.3)
        r3 = 0.5 + 0.5 * np.sin(xs * (freq_x * 3.0) + ys * 2.0 + 0.7)
        h_val = 0.52 * (r1 ** 0.78) + 0.32 * (r2 ** 0.85) + 0.16 * r3

    h_val = np.clip(h_val, 0.0, 1.0)
    cd = np.array(c_dark, dtype=np.float32)
    cm = np.array(c_mid, dtype=np.float32)
    cl = np.array(c_light, dtype=np.float32)

    low_t = np.clip(h_val * 2.0, 0.0, 1.0)[:, :, None]
    hi_t = np.clip((h_val - 0.5) * 2.0, 0.0, 1.0)[:, :, None]
    rgb = np.where(h_val[:, :, None] < 0.5, cd * (1.0 - low_t) + cm * low_t, cm * (1.0 - hi_t) + cl * hi_t)
    rgba = np.concatenate([rgb, np.ones((size, size, 1), dtype=np.float32)], axis=2)

    out_path = TEX_DIR / f"{name}.png"
    return save_numpy_rgba(rgba, out_path)


# ---------------------------------------------------------------------------
# Cycles Ortho Transparent Card Renderer
# ---------------------------------------------------------------------------

def _get_node_tree(mat: bpy.types.Material) -> bpy.types.NodeTree:
    if mat.node_tree is None:
        mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    return nt


def _make_emission_leaf_mat(
    name: str,
    c_base: tuple[float, float, float],
    c_tip: tuple[float, float, float],
    c_midrib: tuple[float, float, float] | None = None,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    nt = _get_node_tree(mat)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Strength"].default_value = 1.0
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])

    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["UV"], sep.inputs["Vector"])

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.elements[0].position = 0.06
    cr.elements[0].color = (*c_base, 1.0)
    cr.elements[1].position = 0.92
    cr.elements[1].color = (*c_tip, 1.0)
    nt.links.new(sep.outputs["Y"], ramp.inputs["Fac"])

    if c_midrib is not None:
        sub = nt.nodes.new("ShaderNodeMath")
        sub.operation = "SUBTRACT"
        sub.inputs[1].default_value = 0.5
        nt.links.new(sep.outputs["X"], sub.inputs[0])

        ab = nt.nodes.new("ShaderNodeMath")
        ab.operation = "ABSOLUTE"
        nt.links.new(sub.outputs["Value"], ab.inputs[0])

        vein_ramp = nt.nodes.new("ShaderNodeValToRGB")
        vein_ramp.color_ramp.elements[0].position = 0.0
        vein_ramp.color_ramp.elements[0].color = (0.24, 0.24, 0.24, 1.0)
        vein_ramp.color_ramp.elements[1].position = 0.14
        vein_ramp.color_ramp.elements[1].color = (0.0, 0.0, 0.0, 1.0)
        nt.links.new(ab.outputs["Value"], vein_ramp.inputs["Fac"])

        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        fac_in = next(s for s in mix.inputs if s.enabled and s.name == "Factor")
        a_in = next(s for s in mix.inputs if s.enabled and s.name == "A")
        b_in = next(s for s in mix.inputs if s.enabled and s.name == "B")
        res_out = next(s for s in mix.outputs if s.enabled and s.name == "Result")
        nt.links.new(vein_ramp.outputs["Color"], fac_in)
        nt.links.new(ramp.outputs["Color"], a_in)
        b_in.default_value = (*c_midrib, 1.0)
        nt.links.new(res_out, em.inputs["Color"])
    else:
        nt.links.new(ramp.outputs["Color"], em.inputs["Color"])
    return mat


def _make_flat_mat(name: str, rgb: tuple[float, float, float]) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    nt = _get_node_tree(mat)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*rgb, 1.0)
    em.inputs["Strength"].default_value = 1.0
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    return mat


def _srgb_to_lin(c: tuple[float, float, float]) -> tuple[float, float, float]:
    def conv(v: float) -> float:
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (conv(c[0]), conv(c[1]), conv(c[2]))


def _rgb255(r: int, g: int, b: int) -> tuple[float, float, float]:
    return _srgb_to_lin((r / 255.0, g / 255.0, b / 255.0))


def _render_ortho_rgba(out_path: Path, scale: float = 4.0, size: int = TEX_SIZE) -> Path:
    scene = bpy.context.scene
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.0
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.render.resolution_x = size
    scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False

    cam_d = bpy.data.cameras.new("OrthoAtlasCam")
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = scale
    cam_d.clip_start = 0.1
    cam_d.clip_end = 50.0
    cam = link_obj(bpy.data.objects.new("OrthoAtlasCam", cam_d))
    cam.location = (0.0, 0.0, 10.0)
    cam.rotation_euler = (0.0, 0.0, 0.0)
    scene.camera = cam

    scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)
    return postprocess_alpha_card_png(out_path)


def _add_stylized_oval_leaf(
    bm: bmesh.types.BMesh,
    uv_layer,
    pos: Vector,
    yaw: float,
    width: float,
    length: float,
    z_layer: float,
    pointy: float = 1.0,
) -> None:
    rot = Matrix.Rotation(yaw, 3, "Z")
    profile = [
        (0.0, 0.0, 0.5, 0.0),
        (-0.36, 0.24, 0.14, 0.24),
        (0.36, 0.24, 0.86, 0.24),
        (-0.50, 0.52, 0.0, 0.52),
        (0.50, 0.52, 1.0, 0.52),
        (-0.32, 0.80, 0.18, 0.80),
        (0.32, 0.80, 0.82, 0.80),
        (0.0, 1.0 * pointy, 0.5, 1.0),
    ]
    vs = []
    uvs = []
    for px, py, u, v in profile:
        wp = Vector((pos.x, pos.y, z_layer)) + rot @ Vector((px * width, py * length, 0.0))
        vs.append(bm.verts.new(wp))
        uvs.append((u, v))
    for fidx in [(0, 2, 1), (1, 2, 4, 3), (3, 4, 6, 5), (5, 6, 7)]:
        f = bm.faces.new([vs[i] for i in fidx])
        for loop, idx in zip(f.loops, fidx):
            loop[uv_layer].uv = uvs[idx]


def _add_sakura_petal(
    bm: bmesh.types.BMesh,
    uv_layer,
    center: Vector,
    yaw: float,
    width: float,
    length: float,
    z_layer: float,
) -> None:
    rot = Matrix.Rotation(yaw, 3, "Z")
    profile = [
        (0.0, 0.0, 0.5, 0.0),
        (-0.30, 0.30, 0.2, 0.30),
        (0.30, 0.30, 0.8, 0.30),
        (-0.50, 0.68, 0.0, 0.68),
        (0.50, 0.68, 1.0, 0.68),
        (-0.34, 0.96, 0.16, 0.96),
        (0.0, 0.84, 0.5, 0.88),
        (0.34, 0.96, 0.84, 0.96),
    ]
    vs = []
    uvs = []
    for px, py, u, v in profile:
        wp = Vector((center.x, center.y, z_layer)) + rot @ Vector((px * width, py * length, 0.0))
        vs.append(bm.verts.new(wp))
        uvs.append((u, v))
    for fidx in [(0, 2, 1), (1, 2, 4, 3), (3, 4, 6), (3, 6, 5), (4, 7, 6)]:
        f = bm.faces.new([vs[i] for i in fidx])
        for loop, idx in zip(f.loops, fidx):
            loop[uv_layer].uv = uvs[idx]


def _add_tapered_strip_2d(
    bm: bmesh.types.BMesh,
    uv_layer,
    pts: list[Vector],
    widths: list[float],
    z_layer: float,
) -> None:
    n = len(pts)
    rows = []
    for i, (p, w) in enumerate(zip(pts, widths)):
        if i == 0:
            tan = pts[1] - pts[0]
        elif i == n - 1:
            tan = pts[-1] - pts[-2]
        else:
            tan = pts[i + 1] - pts[i - 1]
        tan = Vector((tan.x, tan.y, 0.0))
        tan = tan.normalized() if tan.length > 1e-6 else Vector((0.0, 1.0, 0.0))
        side = Vector((-tan.y, tan.x, 0.0))
        v_l = bm.verts.new(Vector((p.x, p.y, z_layer)) - side * (w * 0.5))
        v_r = bm.verts.new(Vector((p.x, p.y, z_layer)) + side * (w * 0.5))
        rows.append((i / max(1, n - 1), v_l, v_r))
    for i in range(n - 1):
        t0, l0, r0 = rows[i]
        t1, l1, r1 = rows[i + 1]
        f = bm.faces.new((l0, r0, r1, l1))
        for loop, uv_pt in zip(f.loops, ((0.0, t0), (1.0, t0), (1.0, t1), (0.0, t1))):
            loop[uv_layer].uv = uv_pt


# ---------------------------------------------------------------------------
# Texture 1: Stylized Oak Leaf Cluster Atlas (2x2) - Reference 1 (Refined!)
# ---------------------------------------------------------------------------

def render_oak_leaf_atlas() -> Path:
    """2x2 dense clusters of crisp small oval leaves with zero hollow center & rich Ref 1 greens!"""
    clear_objects()
    rng = random.Random(1109)

    # Carefully saturated Ref 1 palette: deep lush emerald shadow -> vibrant sunny yellow-lime (no white clip!)
    palettes = [
        (-1.0, -1.0, [
            (_rgb255(18, 68, 34), _rgb255(36, 108, 44), _rgb255(50, 124, 52)),
            (_rgb255(26, 86, 40), _rgb255(52, 134, 48), _rgb255(68, 152, 58)),
            (_rgb255(36, 104, 44), _rgb255(70, 156, 54), _rgb255(88, 174, 62)),
        ]),
        (1.0, -1.0, [
            (_rgb255(24, 82, 38), _rgb255(46, 124, 46), _rgb255(62, 142, 54)),
            (_rgb255(38, 106, 44), _rgb255(74, 158, 52), _rgb255(92, 176, 62)),
            (_rgb255(54, 128, 46), _rgb255(98, 180, 56), _rgb255(118, 198, 66)),
        ]),
        (-1.0, 1.0, [
            (_rgb255(34, 102, 42), _rgb255(72, 156, 50), _rgb255(92, 174, 60)),
            (_rgb255(56, 132, 46), _rgb255(110, 186, 54), _rgb255(132, 204, 66)),
            (_rgb255(80, 158, 50), _rgb255(142, 210, 62), _rgb255(162, 224, 76)),
        ]),
        (1.0, 1.0, [
            (_rgb255(46, 122, 44), _rgb255(96, 176, 54), _rgb255(118, 194, 64)),
            (_rgb255(74, 152, 48), _rgb255(134, 204, 58), _rgb255(156, 218, 72)),
            (_rgb255(102, 178, 54), _rgb255(168, 224, 70), _rgb255(186, 236, 86)),
        ]),
    ]

    for c_idx, (cx, cy, tiers) in enumerate(palettes):
        mats = [_make_emission_leaf_mat(f"OakLeafM_{c_idx}_{t_i}", b, t, m) for t_i, (b, t, m) in enumerate(tiers)]
        bms = [bmesh.new() for _ in tiers]
        uvs = [bm.loops.layers.uv.new("UVMap") for bm in bms]

        # 86 crisp small stylized oval leaves packed evenly from center out to r=0.76 (ZERO dark center eye, ZERO border clip!)
        z_cur = 0.01
        for layer_idx, count, r_max, sz_scale in [
            (0, 30, 0.56, 1.05),
            (1, 30, 0.64, 0.96),
            (2, 26, 0.58, 0.88),
        ]:
            for k in range(count):
                # Uniform disk sampling (sqrt(u)) so center is nicely filled too!
                ang = rng.uniform(0.0, math.tau)
                rad = math.sqrt(rng.random()) * r_max
                px = cx + math.cos(ang) * rad
                py = cy + math.sin(ang) * rad
                # Natural varied leaf directions (more outward near rim, playful angles inside)
                if rad > 0.34:
                    leaf_yaw = ang - math.pi * 0.5 + rng.uniform(-0.70, 0.70)
                else:
                    leaf_yaw = rng.uniform(0.0, math.tau)
                lw = rng.uniform(0.115, 0.165) * sz_scale
                ll = rng.uniform(0.19, 0.27) * sz_scale
                # Guarantee tip stays strictly inside radius 0.82 of cell center!
                tip_x = px - math.sin(leaf_yaw) * ll
                tip_y = py + math.cos(leaf_yaw) * ll
                tip_r = math.hypot(tip_x - cx, tip_y - cy)
                if tip_r > 0.82:
                    s = 0.82 / tip_r
                    px = cx + (px - cx) * s
                    py = cy + (py - cy) * s
                z_cur += 0.003
                _add_stylized_oval_leaf(bms[layer_idx], uvs[layer_idx], Vector((px, py, 0.0)), leaf_yaw, lw, ll, z_cur, pointy=1.08)

        for t_i, (bm, mat) in enumerate(zip(bms, mats)):
            m = bpy.data.meshes.new(f"OakAtlas_{c_idx}_{t_i}")
            bm.to_mesh(m)
            bm.free()
            o = link_obj(bpy.data.objects.new(f"OakAtlas_{c_idx}_{t_i}", m))
            o.data.materials.append(mat)

    out_path = TEX_DIR / "Tex_StylizedOak_LeafCard.png"
    print("[Atlas] Rendering Refined Stylized Oak Leaf Cards...")
    return _render_ortho_rgba(out_path, scale=4.0, size=TEX_SIZE)


# ---------------------------------------------------------------------------
# Texture 2: Pine / Spruce Needle Sprig Atlas (2x2) - Reference 2 (Refined!)
# ---------------------------------------------------------------------------

def render_pine_needle_atlas() -> Path:
    """2x2 lush feathery bristling pine/spruce bough sprigs matching Reference 2!"""
    clear_objects()
    rng = random.Random(2209)

    stem_mat = _make_flat_mat("PineStemM", _rgb255(44, 34, 28))
    needle_mats = [
        _make_emission_leaf_mat("PineN_Dark", _rgb255(30, 56, 34), _rgb255(54, 88, 52)),
        _make_emission_leaf_mat("PineN_Mid", _rgb255(44, 78, 46), _rgb255(82, 120, 68)),
        _make_emission_leaf_mat("PineN_Light", _rgb255(62, 102, 58), _rgb255(112, 152, 86)),
    ]

    bm_stem = bmesh.new()
    uv_stem = bm_stem.loops.layers.uv.new("UVMap")
    bms_n = [bmesh.new() for _ in needle_mats]
    uvs_n = [bm.loops.layers.uv.new("UVMap") for bm in bms_n]

    def draw_spruce_shoot(
        p0: Vector,
        p1: Vector,
        needle_len: float,
        needle_w: float,
        density: int,
        z_base: float,
        bright_bias: int = 0,
    ) -> None:
        d = p1 - p0
        if d.length < 1e-4:
            return
        fwd = d.normalized()
        ang_main = math.atan2(fwd.y, fwd.x) - math.pi * 0.5
        _add_tapered_strip_2d(bm_stem, uv_stem, [p0, p0.lerp(p1, 0.5), p1], [0.032, 0.022, 0.008], z_base + 0.02)

        for k in range(density):
            t = (k + rng.uniform(0.0, 0.7)) / max(1, density)
            base_pt = p0.lerp(p1, t)
            tip_taper = 1.0 - 0.44 * (t ** 1.3)
            for side in (-1.0, 1.0):
                spread = side * rng.uniform(0.42, 1.18)
                nyaw = ang_main + spread
                nlen = needle_len * tip_taper * rng.uniform(0.78, 1.24)
                nw = needle_w * rng.uniform(0.85, 1.15)
                m_idx = min(2, max(0, bright_bias + (2 if t > 0.65 else (1 if rng.random() > 0.30 else 0))))
                z_n = z_base + 0.004 * m_idx + rng.uniform(0.0, 0.015)
                _add_stylized_oval_leaf(bms_n[m_idx], uvs_n[m_idx], base_pt, nyaw, nw, nlen, z_n, pointy=1.22)
        for k in range(5):
            nyaw = ang_main + (k - 2) * 0.32 + rng.uniform(-0.08, 0.08)
            _add_stylized_oval_leaf(
                bms_n[min(2, bright_bias + 1)],
                uvs_n[min(2, bright_bias + 1)],
                p1,
                nyaw,
                needle_w * 0.88,
                needle_len * 0.72,
                z_base + 0.03,
                pointy=1.20,
            )

    cells = [(-1.0, -1.0, 0), (1.0, -1.0, 0), (-1.0, 1.0, 1), (1.0, 1.0, 1)]
    for cx, cy, b_bias in cells:
        base = Vector((cx, cy - 0.84, 0.0))
        tip = Vector((cx + rng.uniform(-0.06, 0.06), cy + 0.80, 0.0))
        draw_spruce_shoot(base, tip, needle_len=0.22, needle_w=0.042, density=30, z_base=0.05, bright_bias=b_bias)

        # 6 pairs of wider feathery radiating conifer shoots with crisp star-like needle fringes!
        for pair_i in range(6):
            frac = 0.10 + pair_i * 0.145
            anchor = base.lerp(tip, frac)
            span_scale = 1.0 - 0.58 * (frac ** 1.05)
            for side in (-1.0, 1.0):
                sub_ang = math.pi * 0.5 - side * rng.uniform(0.58, 1.00)
                sub_len = rng.uniform(0.62, 0.86) * span_scale
                sub_tip = anchor + Vector((math.cos(sub_ang) * sub_len, math.sin(sub_ang) * sub_len, 0.0))
                sub_tip.x = max(cx - 0.82, min(cx + 0.82, sub_tip.x))
                sub_tip.y = max(cy - 0.82, min(cy + 0.82, sub_tip.y))
                draw_spruce_shoot(anchor, sub_tip, needle_len=0.19, needle_w=0.038, density=18, z_base=0.02 + pair_i * 0.008, bright_bias=b_bias)
                if pair_i < 4:
                    f_pt = anchor.lerp(sub_tip, 0.45)
                    f_ang = sub_ang - side * rng.uniform(0.32, 0.56)
                    f_tip = f_pt + Vector((math.cos(f_ang) * sub_len * 0.48, math.sin(f_ang) * sub_len * 0.48, 0.0))
                    f_tip.x = max(cx - 0.82, min(cx + 0.82, f_tip.x))
                    f_tip.y = max(cy - 0.82, min(cy + 0.82, f_tip.y))
                    draw_spruce_shoot(f_pt, f_tip, needle_len=0.15, needle_w=0.034, density=11, z_base=0.01, bright_bias=b_bias)

    m_s = bpy.data.meshes.new("PineStemMesh")
    bm_stem.to_mesh(m_s)
    bm_stem.free()
    o_s = link_obj(bpy.data.objects.new("PineStemMesh", m_s))
    o_s.data.materials.append(stem_mat)

    for idx, (bm, mat) in enumerate(zip(bms_n, needle_mats)):
        m = bpy.data.meshes.new(f"PineNeedle_{idx}")
        bm.to_mesh(m)
        bm.free()
        o = link_obj(bpy.data.objects.new(f"PineNeedle_{idx}", m))
        o.data.materials.append(mat)

    out_path = TEX_DIR / "Tex_StylizedPine_NeedleCard.png"
    print("[Atlas] Rendering Refined Stylized Pine Needle Sprig Cards...")
    return _render_ortho_rgba(out_path, scale=4.0, size=TEX_SIZE)


# ---------------------------------------------------------------------------
# Texture 3: Sakura Cherry Blossom Spray Atlas (2x2) - Reference 3 (Refined!)
# ---------------------------------------------------------------------------

def render_sakura_blossom_atlas() -> Path:
    """2x2 soft organic cherry-blossom clouds strictly bounded inside r<=0.74 (ZERO square edges!)"""
    clear_objects()
    rng = random.Random(3309)

    # Rich, vibrant anime Japanese cherry blossom pinks (saturated so they glow pink, never washed grey-white!)
    cell_specs = [
        (-1.0, -1.0, [
            (_rgb255(192, 64, 118), _rgb255(232, 114, 162)),
            (_rgb255(216, 88, 142), _rgb255(246, 146, 188)),
            (_rgb255(236, 116, 166), _rgb255(254, 178, 210)),
        ]),
        (1.0, -1.0, [
            (_rgb255(204, 74, 128), _rgb255(240, 128, 174)),
            (_rgb255(228, 102, 154), _rgb255(252, 164, 200)),
            (_rgb255(244, 134, 180), _rgb255(255, 196, 222)),
        ]),
        (-1.0, 1.0, [
            (_rgb255(220, 92, 146), _rgb255(250, 156, 196)),
            (_rgb255(240, 128, 176), _rgb255(255, 194, 220)),
            (_rgb255(252, 168, 206), _rgb255(255, 224, 238)),
        ]),
        (1.0, 1.0, [
            (_rgb255(228, 106, 158), _rgb255(254, 172, 208)),
            (_rgb255(246, 146, 190), _rgb255(255, 208, 228)),
            (_rgb255(255, 186, 218), _rgb255(255, 236, 246)),
        ]),
    ]

    center_mat = _make_flat_mat("SakuraCore", _rgb255(184, 48, 104))
    bm_core = bmesh.new()
    uv_core = bm_core.loops.layers.uv.new("UVMap")

    for c_i, (cx, cy, tiers) in enumerate(cell_specs):
        mats = [_make_emission_leaf_mat(f"SakuraM_{c_i}_{t_i}", b, t) for t_i, (b, t) in enumerate(tiers)]
        bms = [bmesh.new() for _ in tiers]
        uvs = [bm.loops.layers.uv.new("UVMap") for bm in bms]

        # Airy, lacy clusters of individual sakura petals & tiny delicate 5-petal blossoms with sky gaps!
        # (Prevents solid pink pancake cards so overlapping foliage forms fluffy volumetric clouds like Ref 3!)
        z_cur = 0.01
        # 18 dainty small 5-petal blossoms scattered with airy breathing space
        for layer_idx, count, r_max, f_rad in [
            (0, 6, 0.54, 0.105),
            (1, 7, 0.58, 0.095),
            (2, 6, 0.52, 0.090),
        ]:
            for k in range(count):
                ang = (k / count) * math.tau + rng.uniform(-0.42, 0.42)
                dist = (0.12 + 0.88 * math.sqrt(rng.random())) * r_max
                fx = cx + math.cos(ang) * dist
                fy = cy + math.sin(ang) * dist
                rad = f_rad * rng.uniform(0.82, 1.16)
                max_center_r = max(0.05, 0.76 - rad * 1.15)
                cur_r = math.hypot(fx - cx, fy - cy)
                if cur_r > max_center_r:
                    fx = cx + (fx - cx) * (max_center_r / cur_r)
                    fy = cy + (fy - cy) * (max_center_r / cur_r)
                z_cur += 0.005
                base_yaw = rng.uniform(0.0, math.tau)
                for p_i in range(5):
                    pyaw = base_yaw + p_i * (math.tau / 5.0) + rng.uniform(-0.08, 0.08)
                    _add_sakura_petal(bms[layer_idx], uvs[layer_idx], Vector((fx, fy, 0.0)), pyaw, rad * 0.84, rad * 1.10, z_cur)
                _add_stylized_oval_leaf(bm_core, uv_core, Vector((fx, fy - rad * 0.10, 0.0)), 0.0, rad * 0.24, rad * 0.24, z_cur + 0.002)

        # 58 individual delicate airy sakura petals & twin-petal tufts filling the bouquet with lacy edges!
        for k in range(58):
            ang = rng.uniform(0.0, math.tau)
            dist = math.sqrt(rng.random()) * 0.68
            fx = cx + math.cos(ang) * dist
            fy = cy + math.sin(ang) * dist
            t_i = rng.choices([0, 1, 2], weights=[2, 3, 3])[0]
            z_cur += 0.003
            pyaw = rng.uniform(0.0, math.tau)
            pw = rng.uniform(0.075, 0.115)
            pl = rng.uniform(0.105, 0.155)
            _add_sakura_petal(bms[t_i], uvs[t_i], Vector((fx, fy, 0.0)), pyaw, pw, pl, z_cur)

        for t_i, (bm, mat) in enumerate(zip(bms, mats)):
            m = bpy.data.meshes.new(f"SakuraAtlas_{c_i}_{t_i}")
            bm.to_mesh(m)
            bm.free()
            o = link_obj(bpy.data.objects.new(f"SakuraAtlas_{c_i}_{t_i}", m))
            o.data.materials.append(mat)

    m_c = bpy.data.meshes.new("SakuraCores")
    bm_core.to_mesh(m_c)
    bm_core.free()
    o_c = link_obj(bpy.data.objects.new("SakuraCores", m_c))
    o_c.data.materials.append(center_mat)

    out_path = TEX_DIR / "Tex_StylizedSakura_BlossomCard.png"
    print("[Atlas] Rendering Refined Stylized Sakura Blossom Cards...")
    return _render_ortho_rgba(out_path, scale=4.0, size=TEX_SIZE)


# ---------------------------------------------------------------------------
# Texture 4: Weeping Willow Curtain Strip Atlas (4 tall strips) - Reference 4 (Refined!)
# ---------------------------------------------------------------------------

def render_willow_curtain_atlas() -> Path:
    """4 tall painterly sage-green wispy hanging willow curtains (lifted tones so zero black shadows!)."""
    clear_objects()
    rng = random.Random(4409)

    stem_mat = _make_flat_mat("WillowStemM", _rgb255(90, 114, 68))
    # Painterly sunlit golden-sage Ref 4 greens (lifted so shadowed interior stays soft & lush, never black!)
    leaf_mats = [
        _make_emission_leaf_mat("WillowL_Deep", _rgb255(78, 108, 62), _rgb255(106, 138, 78)),
        _make_emission_leaf_mat("WillowL_Mid", _rgb255(104, 138, 76), _rgb255(138, 170, 96)),
        _make_emission_leaf_mat("WillowL_Sun", _rgb255(132, 166, 94), _rgb255(172, 198, 120)),
    ]

    bm_stem = bmesh.new()
    uv_stem = bm_stem.loops.layers.uv.new("UVMap")
    bms_l = [bmesh.new() for _ in leaf_mats]
    uvs_l = [bm.loops.layers.uv.new("UVMap") for bm in bms_l]

    strip_centers = [-1.5, -0.5, 0.5, 1.5]
    for s_idx, sx_center in enumerate(strip_centers):
        is_wispy = s_idx >= 2
        num_strands = 5 if is_wispy else 6
        z_cur = 0.02

        if not is_wispy:
            for k in range(20):
                lx = sx_center + rng.uniform(-0.34, 0.34)
                ly = rng.uniform(1.25, 1.88)
                yaw = math.pi + rng.uniform(-0.85, 0.85)
                m_i = rng.choices([0, 1, 2], weights=[1, 4, 4])[0]
                z_cur += 0.002
                _add_stylized_oval_leaf(bms_l[m_i], uvs_l[m_i], Vector((lx, ly, 0.0)), yaw, rng.uniform(0.058, 0.088), rng.uniform(0.18, 0.28), z_cur, pointy=1.2)

        for st_i in range(num_strands):
            frac_x = (st_i + 0.5) / num_strands - 0.5
            x0 = sx_center + frac_x * (0.64 if is_wispy else 0.70) + rng.uniform(-0.04, 0.04)
            y_top = 1.92 - rng.uniform(0.0, 0.14)
            edge_pen = abs(frac_x) * 1.10
            strand_len = rng.uniform(2.30, 3.76) * (1.0 - 0.30 * edge_pen)
            if st_i == num_strands // 2:
                strand_len = rng.uniform(3.40, 3.78)

            segs = 14
            pts = []
            widths = []
            sway_phase = rng.uniform(0.0, math.tau)
            sway_amp = rng.uniform(0.03, 0.065)
            for k in range(segs + 1):
                t = k / segs
                px = x0 + sway_amp * math.sin(t * math.pi * 1.6 + sway_phase)
                px = max(sx_center - 0.40, min(sx_center + 0.40, px))
                py = y_top - t * strand_len
                pts.append(Vector((px, py, 0.0)))
                widths.append(0.018 * (1.0 - 0.65 * t))

            z_cur += 0.005
            _add_tapered_strip_2d(bm_stem, uv_stem, pts, widths, z_cur)

            num_leaves = int(strand_len * (10.5 if is_wispy else 13.5))
            for l_i in range(num_leaves):
                t = (l_i + rng.uniform(0.0, 0.7)) / max(1, num_leaves)
                idx_f = t * segs
                i0 = min(segs - 1, int(idx_f))
                f_loc = idx_f - i0
                p = pts[i0].lerp(pts[i0 + 1], f_loc)
                side = 1.0 if (l_i % 2 == 0) else -1.0
                lyaw = math.pi + side * rng.uniform(0.18, 0.56)
                taper_tip = 1.0 - 0.40 * (t ** 1.6)
                lw = rng.uniform(0.038, 0.060) * taper_tip
                ll = rng.uniform(0.17, 0.27) * taper_tip
                lx = max(sx_center - 0.38, min(sx_center + 0.38, p.x + side * 0.012))
                if s_idx in (0, 2):
                    m_i = rng.choices([0, 1, 2], weights=[2, 4, 3])[0]
                else:
                    m_i = rng.choices([0, 1, 2], weights=[1, 3, 5])[0]
                z_cur += 0.0015
                _add_stylized_oval_leaf(bms_l[m_i], uvs_l[m_i], Vector((lx, p.y, 0.0)), lyaw, lw, ll, z_cur, pointy=1.28)

    m_s = bpy.data.meshes.new("WillowStemMesh")
    bm_stem.to_mesh(m_s)
    bm_stem.free()
    o_s = link_obj(bpy.data.objects.new("WillowStemMesh", m_s))
    o_s.data.materials.append(stem_mat)

    for idx, (bm, mat) in enumerate(zip(bms_l, leaf_mats)):
        m = bpy.data.meshes.new(f"WillowLeaf_{idx}")
        bm.to_mesh(m)
        bm.free()
        o = link_obj(bpy.data.objects.new(f"WillowLeaf_{idx}", m))
        o.data.materials.append(mat)

    out_path = TEX_DIR / "Tex_StylizedWillow_CurtainCard.png"
    print("[Atlas] Rendering Refined Stylized Weeping Willow Curtain Cards...")
    return _render_ortho_rgba(out_path, scale=4.0, size=TEX_SIZE)


# ---------------------------------------------------------------------------
# Roblox-Compatible Material Wiring (Matte Stylized PBR!)
# ---------------------------------------------------------------------------

def make_bark_material(name: str, tex_path: Path, roughness: float = 0.88) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    nt = _get_node_tree(mat)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.08
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex = nt.nodes.new("ShaderNodeTexImage")
    img = bpy.data.images.load(str(tex_path), check_existing=True)
    img.colorspace_settings.name = "sRGB"
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def make_alpha_foliage_material(name: str, tex_path: Path, roughness: float = 0.90) -> bpy.types.Material:
    """Matte stylized alpha-cutout foliage (ZERO white specular glare, clean Roblox SurfaceAppearance export)."""
    mat = bpy.data.materials.new(name)
    nt = _get_node_tree(mat)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.03
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex = nt.nodes.new("ShaderNodeTexImage")
    img = bpy.data.images.load(str(tex_path), check_existing=True)
    img.colorspace_settings.name = "sRGB"
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    return mat


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------

def _subdivide_chain(pts: list[Vector], rads: list[float], subdivs: int = 1) -> tuple[list[Vector], list[float]]:
    for _ in range(subdivs):
        if len(pts) < 2:
            break
        n_pts = [pts[0]]
        n_rads = [rads[0]]
        for i in range(len(pts) - 1):
            n_pts.append(pts[i].lerp(pts[i + 1], 0.25))
            n_pts.append(pts[i].lerp(pts[i + 1], 0.75))
            n_rads.append(rads[i] * 0.75 + rads[i + 1] * 0.25)
            n_rads.append(rads[i] * 0.25 + rads[i + 1] * 0.75)
        n_pts.append(pts[-1])
        n_rads.append(rads[-1])
        pts, rads = n_pts, n_rads
    return pts, rads


def _sweep_tube(
    bm: bmesh.types.BMesh,
    points: list[Vector],
    radii: list[float],
    sides: int = 10,
    root_flare: float = 0.0,
    flute_count: int = 5,
    uv_v_scale: float = 3.8,
    cap_tip: bool = True,
) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    n = len(points)
    arc = [0.0]
    for i in range(1, n):
        arc.append(arc[-1] + (points[i] - points[i - 1]).length)

    t0 = (points[1] - points[0]).normalized()
    ref = Vector((1, 0, 0)) if abs(t0.x) < 0.9 else Vector((0, 1, 0))
    u_ax = ref.cross(t0).normalized()
    u_tiles = float(max(1, round((math.tau * radii[0]) / 2.2)))

    rings: list[list[bmesh.types.BMVert]] = []
    for i, (pt, rad) in enumerate(zip(points, radii)):
        t = i / max(1, n - 1)
        if i == 0:
            tan = (points[1] - points[0]).normalized()
        elif i == n - 1:
            tan = (points[-1] - points[-2]).normalized()
        else:
            tan = (points[i + 1] - points[i - 1]).normalized()

        u_ax = u_ax - tan * u_ax.dot(tan)
        if u_ax.length < 1e-4:
            ref2 = Vector((0, 1, 0)) if abs(tan.y) < 0.9 else Vector((1, 0, 0))
            u_ax = ref2.cross(tan)
        u_ax.normalize()
        v_ax = tan.cross(u_ax).normalized()

        ring = []
        base_f = max(0.0, 1.0 - t * 3.0)
        for s in range(sides):
            ang = s * math.tau / sides
            flare = 1.0 + root_flare * (base_f ** 1.65) * (0.52 + 0.48 * math.cos(ang * flute_count))
            r_eff = rad * flare
            pos = pt + (u_ax * math.cos(ang) + v_ax * math.sin(ang)) * r_eff
            ring.append(bm.verts.new(pos))
        rings.append(ring)

    for i in range(n - 1):
        r0, r1 = rings[i], rings[i + 1]
        v0, v1 = arc[i] / uv_v_scale, arc[i + 1] / uv_v_scale
        for s in range(sides):
            ns = (s + 1) % sides
            u0 = (s / sides) * u_tiles
            u1 = ((s + 1) / sides) * u_tiles
            f = bm.faces.new((r0[s], r0[ns], r1[ns], r1[s]))
            f.smooth = True
            for loop, uv_pt in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uv_layer].uv = uv_pt

    if cap_tip and radii[-1] > 0.015:
        tip = bm.faces.new(rings[-1])
        tip.smooth = True
        for s, loop in enumerate(tip.loops):
            ang = s * math.tau / sides
            loop[uv_layer].uv = (0.5 + 0.1 * math.cos(ang), 0.5 + 0.1 * math.sin(ang))


def _uv_cell_2x2(col: int, row: int, margin: float = 0.008) -> tuple[float, float, float, float]:
    return (col * 0.5 + margin, (col + 1) * 0.5 - margin, row * 0.5 + margin, (row + 1) * 0.5 - margin)


def _uv_strip_4x1(strip_idx: int, margin_u: float = 0.006, margin_v: float = 0.006) -> tuple[float, float, float, float]:
    return (strip_idx * 0.25 + margin_u, (strip_idx + 1) * 0.25 - margin_u, margin_v, 1.0 - margin_v)


def _add_cupped_card(
    bm: bmesh.types.BMesh,
    uv_layer,
    center: Vector,
    normal: Vector,
    roll: float,
    size_x: float,
    size_y: float,
    cup: float,
    uv_bounds: tuple[float, float, float, float],
    vert_normals: dict[bmesh.types.BMVert, Vector] | None = None,
    custom_normal: Vector | None = None,
) -> None:
    u0, u1, v0, v1 = uv_bounds
    um = 0.5 * (u0 + u1)
    n = normal.normalized()
    ref = Vector((0, 0, 1)) if abs(n.z) < 0.92 else Vector((1, 0, 0))
    tx = ref.cross(n).normalized()
    ty = n.cross(tx).normalized()

    cr, sr = math.cos(roll), math.sin(roll)
    ax = tx * cr + ty * sr
    ay = -tx * sr + ty * cr

    hx, hy = size_x * 0.5, size_y * 0.5
    pts = [
        center - ax * hx - ay * hy - n * (cup * 0.4),
        center - ay * hy + n * cup,
        center + ax * hx - ay * hy - n * (cup * 0.4),
        center - ax * hx + ay * hy - n * (cup * 0.4),
        center + ay * hy + n * cup,
        center + ax * hx + ay * hy - n * (cup * 0.4),
    ]
    uvs = [(u0, v0), (um, v0), (u1, v0), (u0, v1), (um, v1), (u1, v1)]
    vs = []
    for p in pts:
        v = bm.verts.new(p)
        if vert_normals is not None and custom_normal is not None:
            vert_normals[v] = custom_normal
        vs.append(v)

    for fidx in [(0, 1, 4, 3), (1, 2, 5, 4)]:
        f = bm.faces.new([vs[i] for i in fidx])
        f.smooth = True
        for loop, idx in zip(f.loops, fidx):
            loop[uv_layer].uv = uvs[idx]


def _add_pine_sprig_card(
    bm: bmesh.types.BMesh,
    uv_layer,
    base_pt: Vector,
    fwd: Vector,
    side: Vector,
    up: Vector,
    length: float,
    width: float,
    droop: float,
    v_fold: float,
    uv_bounds: tuple[float, float, float, float],
    vert_normals: dict[bmesh.types.BMVert, Vector],
    shade_normal: Vector,
) -> None:
    u0, u1, v0, v1 = uv_bounds
    um = 0.5 * (u0 + u1)
    vm = 0.5 * (v0 + v1)

    rows = []
    for i, t in enumerate((0.0, 0.5, 1.0)):
        c = base_pt + fwd * (length * t) + up * (-droop * (t ** 1.5))
        w = width * (0.88 if i == 0 else (1.06 if i == 1 else 0.78))
        hw = w * 0.5
        lift = v_fold * hw
        rv = []
        for p in (c - side * hw + up * lift, c, c + side * hw + up * lift):
            v = bm.verts.new(p)
            vert_normals[v] = shade_normal
            rv.append(v)
        rows.append((t, rv))

    v_coords = [v0, vm, v1]
    for i in range(2):
        r0 = rows[i][1]
        r1 = rows[i + 1][1]
        va, vb = v_coords[i], v_coords[i + 1]
        for f_vs, f_uvs in [
            ((r0[0], r0[1], r1[1], r1[0]), ((u0, va), (um, va), (um, vb), (u0, vb))),
            ((r0[1], r0[2], r1[2], r1[1]), ((um, va), (u1, va), (u1, vb), (um, vb))),
        ]:
            f = bm.faces.new(f_vs)
            f.smooth = True
            for loop, uv_pt in zip(f.loops, f_uvs):
                loop[uv_layer].uv = uv_pt


def _add_willow_curtain_ribbon(
    bm: bmesh.types.BMesh,
    uv_layer,
    origin: Vector,
    out_dir: Vector,
    arch_out: float,
    drop_len: float,
    width: float,
    sway_amp: float,
    yaw_twist: float,
    uv_bounds: tuple[float, float, float, float],
    vert_normals: dict[bmesh.types.BMVert, Vector],
    phase: float,
    segs: int = 5,
    min_z: float = 0.80,
    crossed: bool = False,
) -> None:
    u0, u1, v0, v1 = uv_bounds
    out_xy = Vector((out_dir.x, out_dir.y, 0.0))
    out_xy = out_xy.normalized() if out_xy.length > 1e-4 else Vector((1.0, 0.0, 0.0))
    side_xy = Vector((-out_xy.y, out_xy.x, 0.0))

    passes = [yaw_twist, yaw_twist + math.pi * 0.48] if crossed else [yaw_twist]
    for p_idx, base_tw in enumerate(passes):
        rows = []
        for i in range(segs + 1):
            t = i / segs
            radial = arch_out * math.sin(min(1.0, t * 1.45) * math.pi * 0.5)
            z = max(min_z, origin.z - (t ** 1.10) * drop_len)
            sway = sway_amp * math.sin(t * math.pi * 1.4 + phase + p_idx * 0.7)
            center = origin + out_xy * radial + side_xy * sway
            center.z = z

            w_cur = width * (0.94 + 0.14 * math.sin(t * math.pi)) * (1.0 - 0.14 * t)
            tw = base_tw + 0.14 * math.sin(t * 2.2 + phase)
            ax = (side_xy * math.cos(tw) + out_xy * math.sin(tw)).normalized()
            # Bright, soft painterly dome normal pointing outward + upward (prevents dark shadow caverns!)
            n_out = (out_xy * 0.65 + Vector((0.0, 0.0, 0.75))).normalized()

            vl = bm.verts.new(center - ax * (w_cur * 0.5))
            vr = bm.verts.new(center + ax * (w_cur * 0.5))
            vert_normals[vl] = n_out
            vert_normals[vr] = n_out
            rows.append((t, vl, vr))

        for i in range(segs):
            t0, l0, r0 = rows[i]
            t1, l1, r1 = rows[i + 1]
            va = v1 + (v0 - v1) * t0
            vb = v1 + (v0 - v1) * t1
            f = bm.faces.new((l0, r0, r1, l1))
            f.smooth = True
            for loop, uv_pt in zip(f.loops, ((u0, va), (u1, va), (u1, vb), (u0, vb))):
                loop[uv_layer].uv = uv_pt


def _finalize_mesh(
    name: str,
    bm: bmesh.types.BMesh,
    mat: bpy.types.Material,
    vert_normals: dict[bmesh.types.BMVert, Vector] | None = None,
) -> bpy.types.Object:
    bm.normal_update()
    custom_norms = None
    if vert_normals:
        custom_norms = []
        for v in bm.verts:
            cn = vert_normals.get(v, v.normal)
            cn = cn.normalized() if cn.length > 1e-4 else Vector((0.0, 0.0, 1.0))
            custom_norms.append((cn.x, cn.y, cn.z))

    m = bpy.data.meshes.new(name)
    bm.to_mesh(m)
    bm.free()
    if custom_norms and hasattr(m, "normals_split_custom_set_from_vertices"):
        m.normals_split_custom_set_from_vertices(custom_norms)

    obj = link_obj(bpy.data.objects.new(name, m))
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    print(f"  [Mesh] {name}: {tris} tris")
    assert tris <= MAX_TRIS_PER_MESHPART, f"{name} exceeded {MAX_TRIS_PER_MESHPART} tris ({tris})!"
    obj.data.materials.append(mat)
    return obj


def _export_fbx(objs: list[bpy.types.Object], filename: str) -> Path:
    set_active_only(objs, objs[0])
    out_path = ENV_DIR / filename
    bpy.ops.export_scene.fbx(
        filepath=str(out_path),
        use_selection=True,
        object_types={"MESH"},
        axis_forward="-Z",
        axis_up="Y",
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_UNITS",
        bake_space_transform=False,
        path_mode="COPY",
        embed_textures=True,
        mesh_smooth_type="FACE",
        use_mesh_modifiers=True,
    )
    print(f"[Export FBX] {out_path.name} ({out_path.stat().st_size // 1024} KB)")
    return out_path


# ---------------------------------------------------------------------------
# Tree 1: Stylized Normal Oak Tree (Reference 1 - Refined!)
# ---------------------------------------------------------------------------

def build_stylized_oak(leaf_tex: Path, bark_tex: Path) -> Path:
    clear_objects()
    rng = random.Random(1019)
    bm_bark = bmesh.new()
    bm_fol = bmesh.new()
    uv_fol = bm_fol.loops.layers.uv.new("UVMap")
    v_norms: dict[bmesh.types.BMVert, Vector] = {}

    # 1. Clean warm slender stylized trunk matching Ref 1!
    trunk_pts, trunk_r = _subdivide_chain(
        [
            Vector((0.0, 0.0, -0.35)),
            Vector((0.01, 0.0, 1.4)),
            Vector((0.03, 0.01, 4.0)),
            Vector((0.00, 0.01, 6.4)),
            Vector((-0.02, 0.0, 7.6)),
        ],
        [0.74, 0.62, 0.54, 0.46, 0.38],
        subdivs=1,
    )
    _sweep_tube(bm_bark, trunk_pts, trunk_r, sides=12, root_flare=0.10, flute_count=5)

    branches = [
        # Iconic right angled side limb just like Ref 1!
        ([Vector((0.12, -0.02, 5.65)), Vector((1.55, -0.08, 7.15)), Vector((2.95, -0.10, 8.70))], [0.30, 0.25, 0.14]),
        # Upper left limb cradling left puff
        ([Vector((-0.04, 0.0, 7.15)), Vector((-1.35, -0.22, 8.45)), Vector((-2.45, -0.35, 9.85))], [0.34, 0.26, 0.15]),
        # Upper central limb
        ([Vector((0.0, 0.02, 7.35)), Vector((-0.08, 0.16, 9.50)), Vector((0.04, 0.12, 11.45))], [0.32, 0.22, 0.13]),
        # Rear 360° support limbs
        ([Vector((-0.04, 0.10, 7.05)), Vector((-1.25, 1.25, 8.60)), Vector((-1.90, 2.15, 9.85))], [0.28, 0.20, 0.12]),
        ([Vector((0.06, 0.10, 6.95)), Vector((1.30, 1.15, 8.45)), Vector((2.00, 2.05, 9.65))], [0.28, 0.20, 0.12]),
    ]
    for pts, rads in branches:
        sp, sr = _subdivide_chain(pts, rads, subdivs=1)
        _sweep_tube(bm_bark, sp, sr, sides=8)

    # 2. Dense Lush Trefoil Puffs (~520 smaller matte cards = 2,080 tris!)
    puffs = [
        (Vector((-2.45, -0.60, 10.15)), 3.30, 3.10, 3.00, 116),
        (Vector((2.80, -0.35, 10.20)), 2.95, 2.85, 2.85, 104),
        (Vector((0.05, -0.05, 13.40)), 3.25, 3.10, 3.05, 120),
        (Vector((-1.50, 2.10, 10.65)), 2.90, 2.80, 2.75, 90),
        (Vector((1.75, 2.00, 10.45)), 2.80, 2.70, 2.65, 90),
    ]

    golden = math.pi * (3.0 - math.sqrt(5.0))
    for p_idx, (ctr, rx, ry, rz, count) in enumerate(puffs):
        for k in range(count):
            is_inner = (k % 4 == 0)
            y_u = 1.0 - (2.0 * (k + 0.5) / count)
            r_xy = math.sqrt(max(0.0, 1.0 - y_u * y_u))
            theta = golden * k + p_idx * 1.7 + rng.uniform(-0.16, 0.16)

            dir_v = Vector((math.cos(theta) * r_xy, math.sin(theta) * r_xy, y_u)).normalized()
            shell_r = rng.uniform(0.55, 0.78) if is_inner else rng.uniform(0.86, 1.06)
            pos = ctr + Vector((dir_v.x * rx * shell_r, dir_v.y * ry * shell_r, dir_v.z * rz * shell_r))

            card_n = (dir_v + Vector((rng.uniform(-0.36, 0.36), rng.uniform(-0.36, 0.36), rng.uniform(-0.32, 0.32)))).normalized()
            # Smooth spherical normal for lush sunlit top & rich emerald underside (matching Ref 1!)
            shade_n = (dir_v * 0.86 + Vector((0.0, 0.0, 0.30))).normalized()

            sun_score = 0.58 * dir_v.z + 0.24 * ((pos.z - 7.5) / 8.5) + (0.22 if not is_inner else -0.38)
            row = 1 if (sun_score + rng.uniform(-0.12, 0.12)) > 0.16 else 0
            col = 1 if (sun_score + rng.uniform(-0.18, 0.18)) > 0.42 else 0
            if row == 0:
                col = 1 if sun_score > -0.14 else 0

            card_sz = rng.uniform(1.60, 2.20) * (0.92 if is_inner else 1.0)
            _add_cupped_card(
                bm_fol,
                uv_fol,
                pos,
                card_n,
                rng.uniform(0.0, math.tau),
                card_sz,
                card_sz * rng.uniform(0.92, 1.08),
                cup=card_sz * 0.16,
                uv_bounds=_uv_cell_2x2(col, row),
                vert_normals=v_norms,
                custom_normal=shade_n,
            )

    bark_obj = _finalize_mesh("HeroOakTree_Bark", bm_bark, make_bark_material("OakBarkMat", bark_tex, roughness=0.86))
    fol_obj = _finalize_mesh("HeroOakTree_Foliage", bm_fol, make_alpha_foliage_material("OakFoliageMat", leaf_tex, roughness=0.90), v_norms)
    return _export_fbx([bark_obj, fol_obj], "HeroOakTree.fbx")


# ---------------------------------------------------------------------------
# Tree 2: Natural Conifer Pine / Spruce Tree (Reference 2 - Refined!)
# ---------------------------------------------------------------------------

def build_stylized_pine(needle_tex: Path, bark_tex: Path) -> Path:
    """Matches Reference 2: Wider natural triangular spruce silhouette, drooping dark woody spines,
    thick feathery needle sprays, and sturdy bare spire apex!"""
    clear_objects()
    rng = random.Random(2019)
    bm_bark = bmesh.new()
    bm_fol = bmesh.new()
    uv_fol = bm_fol.loops.layers.uv.new("UVMap")
    v_norms: dict[bmesh.types.BMVert, Vector] = {}

    # 1. Straight dark trunk tapering to sturdy bare spire at Z=20.6 (bare above ~18.0!)
    trunk_pts = [
        Vector((0.0, 0.0, -0.40)),
        Vector((0.02, -0.01, 2.5)),
        Vector((0.04, 0.02, 6.8)),
        Vector((0.01, 0.02, 11.4)),
        Vector((-0.02, 0.01, 15.6)),
        Vector((0.0, 0.0, 18.0)),
        Vector((0.0, 0.0, 20.6)),
    ]
    trunk_r = [0.74, 0.58, 0.48, 0.38, 0.28, 0.18, 0.032]
    _sweep_tube(bm_bark, trunk_pts, trunk_r, sides=10, root_flare=0.16, flute_count=5, cap_tip=True)

    # 2. 14 wider irregular whorls of sweeping downward dark woody boughs (Z=2.4..18.0)
    num_tiers = 14
    for t_i in range(num_tiers):
        h_n = t_i / (num_tiers - 1)
        z_tier = 2.4 + h_n * 15.6
        n_boughs = 5 if h_n < 0.72 else 4
        # ~1.45x wider base than Pass 1 for lush authentic Ref 2 conifer silhouette!
        base_len = 7.2 * (1.0 - 0.74 * (h_n ** 0.88))
        tier_yaw = t_i * 1.18 + rng.uniform(-0.22, 0.22)

        for b_i in range(n_boughs):
            az = tier_yaw + b_i * (math.tau / n_boughs) + rng.uniform(-0.22, 0.22)
            horiz = Vector((math.cos(az), math.sin(az), 0.0))
            side_xy = Vector((-horiz.y, horiz.x, 0.0))

            # Natural graceful downward sweep (~27–36° below horizontal!)
            droop_angle = math.radians(rng.uniform(27.0, 36.0) - 5.0 * h_n)
            b_len = base_len * rng.uniform(0.84, 1.16)
            b_dir = (horiz * math.cos(droop_angle) - Vector((0, 0, math.sin(droop_angle)))).normalized()

            z0 = z_tier + rng.uniform(-0.30, 0.30)
            p0 = Vector((0.0, 0.0, z0))
            p1 = p0 + b_dir * (b_len * 0.38) + Vector((0, 0, 0.10))
            p2 = p0 + b_dir * (b_len * 0.70) + side_xy * rng.uniform(-0.14, 0.14)
            p3 = p0 + b_dir * (b_len * 0.90) + Vector((0, 0, -0.04))

            r0 = max(0.06, 0.145 * (1.0 - 0.52 * h_n))
            _sweep_tube(bm_bark, [p0, p1, p2, p3], [r0, r0 * 0.72, r0 * 0.42, 0.020], sides=6, cap_tip=True)

            branch_fwd = (p3 - p0).normalized()
            branch_side = branch_fwd.cross(Vector((0, 0, 1)))
            branch_side = branch_side.normalized() if branch_side.length > 1e-4 else side_xy
            branch_up = branch_side.cross(branch_fwd).normalized()

            # Lush overlapping needle bough sprigs along both sides + underside (dark spine visible on top!)
            num_pairs = 4 if h_n < 0.55 else (3 if h_n < 0.85 else 2)
            for s_k in range(num_pairs):
                frac = 0.08 + (s_k / max(1, num_pairs)) * 0.76
                anchor = p0.lerp(p3, frac)
                sz_scale = (1.0 - 0.48 * h_n) * (1.12 - 0.34 * frac)
                row = 1 if (h_n > 0.38 or frac > 0.45) else 0
                shade_n = (horiz * 0.62 + Vector((0, 0, 0.68))).normalized()

                for side_sign in (-1.0, 1.0):
                    fan_ang = side_sign * rng.uniform(0.45, 0.82)
                    c_fwd = (branch_fwd * math.cos(fan_ang) + branch_side * math.sin(fan_ang) + branch_up * rng.uniform(-0.08, 0.16)).normalized()
                    c_side = c_fwd.cross(Vector((0, 0, 1))).normalized()
                    c_up = c_side.cross(c_fwd).normalized()

                    card_orig = anchor + branch_side * (side_sign * 0.08) - branch_up * 0.06
                    _add_pine_sprig_card(
                        bm_fol,
                        uv_fol,
                        card_orig,
                        c_fwd,
                        c_side,
                        c_up,
                        length=rng.uniform(2.05, 2.75) * sz_scale,
                        width=rng.uniform(1.85, 2.45) * sz_scale,
                        droop=0.22 * sz_scale,
                        v_fold=rng.uniform(-0.14, 0.24),
                        uv_bounds=_uv_cell_2x2(rng.randint(0, 1), row),
                        vert_normals=v_norms,
                        shade_normal=shade_n,
                    )

                if s_k % 2 == 0 or s_k == num_pairs - 1:
                    c_fwd = (branch_fwd + branch_up * rng.uniform(-0.14, 0.08)).normalized()
                    _add_pine_sprig_card(
                        bm_fol,
                        uv_fol,
                        anchor - branch_up * 0.12,
                        c_fwd,
                        branch_side,
                        branch_up,
                        length=rng.uniform(1.95, 2.55) * sz_scale,
                        width=rng.uniform(1.75, 2.25) * sz_scale,
                        droop=0.26 * sz_scale,
                        v_fold=0.20,
                        uv_bounds=_uv_cell_2x2(rng.randint(0, 1), row),
                        vert_normals=v_norms,
                        shade_normal=shade_n,
                    )

    bark_obj = _finalize_mesh("HighlandPineTree_Bark", bm_bark, make_bark_material("PineBarkMat", bark_tex, roughness=0.90))
    fol_obj = _finalize_mesh("HighlandPineTree_Foliage", bm_fol, make_alpha_foliage_material("PineFoliageMat", needle_tex, roughness=0.90), v_norms)
    return _export_fbx([bark_obj, fol_obj], "HighlandPineTree.fbx")


# ---------------------------------------------------------------------------
# Tree 3: Japanese Cherry Blossom / Sakura Tree (Reference 3 - Refined!)
# ---------------------------------------------------------------------------

def build_stylized_sakura(blossom_tex: Path, bark_tex: Path) -> Path:
    """Matches Reference 3: Graceful dark curved trunk with smooth organic root flare, sweeping
    open branches & delicate dark twigs weaving through airy, fluffy, saturated pink blossom clouds!"""
    clear_objects()
    rng = random.Random(3019)
    bm_bark = bmesh.new()
    bm_fol = bmesh.new()
    uv_fol = bm_fol.loops.layers.uv.new("UVMap")
    v_norms: dict[bmesh.types.BMVert, Vector] = {}

    # 1. Graceful S-curved dark trunk with smooth fluted root flare (no stuck-on wooden pegs!)
    trunk_pts, trunk_r = _subdivide_chain(
        [
            Vector((0.0, 0.0, -0.35)),
            Vector((-0.12, 0.05, 0.65)),
            Vector((-0.26, 0.10, 1.95)),
            Vector((-0.14, 0.06, 3.35)),
            Vector((0.06, -0.04, 4.45)),
        ],
        [1.08, 0.72, 0.56, 0.48, 0.38],
        subdivs=1,
    )
    _sweep_tube(bm_bark, trunk_pts, trunk_r, sides=12, root_flare=0.34, flute_count=5)

    # 2. Sweeping graceful upward-and-outward cherry limbs + central crown bough + delicate dark twigs (Ref 3!)
    limbs = [
        (Vector((-0.08, 0.05, 3.85)), 0.25, 0.58, 5.8, 0.32),
        (Vector((0.05, -0.02, 4.25)), 1.50, 0.64, 5.9, 0.30),
        (Vector((-0.10, 0.04, 3.95)), 2.75, 0.54, 6.0, 0.32),
        (Vector((0.04, -0.04, 4.15)), 4.08, 0.60, 5.6, 0.30),
        (Vector((0.06, -0.02, 4.35)), 5.32, 0.68, 5.4, 0.28),
        # Central ascending crown bough so the top dome is full, tall & rounded (no V-gap!)
        (Vector((0.00, 0.02, 4.35)), 0.85, 1.32, 5.8, 0.30),
    ]

    for base_pt, az, elev, length, r0 in limbs:
        horiz = Vector((math.cos(az), math.sin(az), 0.0))
        side_v = Vector((-horiz.y, horiz.x, 0.0))
        d = (horiz * math.cos(elev) + Vector((0, 0, math.sin(elev)))).normalized()

        p1 = base_pt + d * (length * 0.38) + side_v * rng.uniform(-0.28, 0.28) + Vector((0, 0, 0.25))
        p2 = p1 + (d + Vector((0, 0, 0.08))).normalized() * (length * 0.36) + side_v * rng.uniform(-0.24, 0.24)
        p3 = p2 + (d + Vector((0, 0, 0.16))).normalized() * (length * 0.32)
        bp, br = _subdivide_chain([base_pt, p1, p2, p3], [r0, r0 * 0.64, r0 * 0.36, 0.055], subdivs=1)
        _sweep_tube(bm_bark, bp, br, sides=7)

        for src, d_az, slen, sr0 in [(p1, 0.56, 3.2, 0.15), (p2, -0.58, 3.0, 0.12), (p2, 0.44, 2.8, 0.11)]:
            faz = az + d_az + rng.uniform(-0.16, 0.16)
            felev = rng.uniform(0.32, 0.82)
            fdir = Vector((math.cos(faz) * math.cos(felev), math.sin(faz) * math.cos(felev), math.sin(felev))).normalized()
            fp1 = src + fdir * (slen * 0.50)
            fp2 = fp1 + (fdir + Vector((0, 0, 0.18))).normalized() * (slen * 0.50)
            fp, fr = _subdivide_chain([src, fp1, fp2], [sr0, sr0 * 0.52, 0.022], subdivs=1)
            _sweep_tube(bm_bark, fp, fr, sides=5)

            for tw_s in (-0.48, 0.48):
                tw_az = faz + tw_s
                tw_dir = Vector((math.cos(tw_az) * 0.72, math.sin(tw_az) * 0.72, rng.uniform(0.45, 0.85))).normalized()
                tw_start = fp1.lerp(fp2, 0.62)
                tw_end = tw_start + tw_dir * rng.uniform(1.1, 1.8)
                _sweep_tube(bm_bark, [tw_start, tw_end], [0.038, 0.013], sides=4)

    # 3. Fluffy Volumetric Sakura Blossom Cloud Puffs (same spherical-normal secret as Oak, airier & taller like Ref 3!)
    # 9 overlapping organic cherry-blossom clouds crowning the sweeping branches (~600 lacy cards = 2,400 tris!)
    sakura_puffs = [
        (Vector((0.0, 0.0, 11.55)), 3.25, 3.10, 2.35, 84),     # Tall sunlit central crown dome
        (Vector((-3.45, -0.55, 8.65)), 2.95, 2.75, 2.20, 74),  # Wide left-front blossom cloud
        (Vector((3.55, -0.45, 8.95)), 2.90, 2.75, 2.25, 74),   # Wide right-front blossom cloud
        (Vector((-1.95, -2.25, 9.65)), 2.55, 2.45, 2.05, 62),  # Front-left upper shoulder
        (Vector((2.15, -2.05, 9.95)), 2.50, 2.40, 2.05, 62),   # Front-right upper shoulder
        (Vector((-2.65, 2.25, 9.20)), 2.75, 2.60, 2.15, 64),   # Back-left cloud
        (Vector((2.75, 2.15, 9.35)), 2.70, 2.55, 2.15, 64),    # Back-right cloud
        (Vector((0.15, 2.85, 10.25)), 2.65, 2.45, 2.10, 58),   # Back-center high cloud
        (Vector((-0.20, -2.65, 8.15)), 2.25, 2.15, 1.80, 52),  # Lower front overhang accent
    ]

    golden = math.pi * (3.0 - math.sqrt(5.0))
    for p_idx, (ctr, rx, ry, rz, count) in enumerate(sakura_puffs):
        for k in range(count):
            is_inner = (k % 4 == 0)
            y_u = 1.0 - (2.0 * (k + 0.5) / count)
            r_xy = math.sqrt(max(0.0, 1.0 - y_u * y_u))
            theta = golden * k + p_idx * 1.9 + rng.uniform(-0.18, 0.18)

            dir_v = Vector((math.cos(theta) * r_xy, math.sin(theta) * r_xy, y_u)).normalized()
            shell_r = rng.uniform(0.50, 0.76) if is_inner else rng.uniform(0.84, 1.06)
            pos = ctr + Vector((dir_v.x * rx * shell_r, dir_v.y * ry * shell_r, dir_v.z * rz * shell_r))
            if pos.z < 5.35:
                pos.z = 5.35 + rng.uniform(0.0, 0.45)

            card_n = (dir_v + Vector((rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35), rng.uniform(-0.28, 0.32)))).normalized()
            # Smooth outward-upward spherical normal per cloud puff (zero harsh card seams!)
            shade_n = (dir_v * 0.78 + Vector((0.0, 0.0, 0.48))).normalized()

            sun_score = 0.55 * dir_v.z + 0.28 * ((pos.z - 5.5) / 8.0) + (0.20 if not is_inner else -0.35)
            row = 1 if (sun_score + rng.uniform(-0.14, 0.14)) > 0.18 else 0
            col = 1 if (sun_score + rng.uniform(-0.18, 0.18)) > 0.44 else 0
            if row == 0:
                col = 1 if sun_score > -0.12 else 0

            sz = rng.uniform(1.65, 2.25) * (0.90 if is_inner else 1.0)
            _add_cupped_card(
                bm_fol,
                uv_fol,
                pos,
                card_n,
                rng.uniform(0.0, math.tau),
                sz,
                sz * rng.uniform(0.92, 1.08),
                cup=sz * 0.15,
                uv_bounds=_uv_cell_2x2(col, row),
                vert_normals=v_norms,
                custom_normal=shade_n,
            )

    bark_obj = _finalize_mesh("SakuraBlossomTree_Bark", bm_bark, make_bark_material("SakuraBarkMat", bark_tex, roughness=0.78))
    fol_obj = _finalize_mesh("SakuraBlossomTree_Foliage", bm_fol, make_alpha_foliage_material("SakuraFoliageMat", blossom_tex, roughness=0.90), v_norms)
    return _export_fbx([bark_obj, fol_obj], "SakuraBlossomTree.fbx")


# ---------------------------------------------------------------------------
# Tree 4: Painterly Weeping Willow Tree (Reference 4 - Refined!)
# ---------------------------------------------------------------------------

def build_stylized_willow(curtain_tex: Path, bark_tex: Path) -> Path:
    """Matches Reference 4: Sturdy leaning brown trunk with seamless prominent open Y-fork,
    tucked-in arching upper limbs (NO bare spider-legs!), and soft sunlit sage-green hanging curtains!"""
    clear_objects()
    rng = random.Random(4019)
    bm_bark = bmesh.new()
    bm_fol = bmesh.new()
    uv_fol = bm_fol.loops.layers.uv.new("UVMap")
    v_norms: dict[bmesh.types.BMVert, Vector] = {}

    # 1. Sturdy grounded painterly trunk leaning gracefully (Ref 4!) up to Z=4.8
    trunk_pts, trunk_r = _subdivide_chain(
        [
            Vector((0.28, 0.0, -0.40)),
            Vector((0.18, 0.02, 1.35)),
            Vector((0.02, 0.03, 3.10)),
            Vector((-0.12, 0.02, 4.75)),
        ],
        [1.16, 0.84, 0.72, 0.62],
        subdivs=1,
    )
    _sweep_tube(bm_bark, trunk_pts, trunk_r, sides=12, root_flare=0.28, flute_count=6)

    # 2. Seamless Open Y-Fork Limbs starting slightly inside trunk top (Z=4.15) so junction blends cleanly!
    fork_origin = Vector((-0.08, 0.02, 4.15))
    primary_limbs = [
        # Iconic Left-ascending Y-limb
        ([fork_origin, Vector((-1.15, -0.06, 6.45)), Vector((-2.55, -0.10, 9.15)), Vector((-3.85, -0.15, 10.95))], [0.54, 0.38, 0.24, 0.11]),
        # Iconic Right-ascending Y-limb
        ([fork_origin, Vector((1.05, -0.04, 6.65)), Vector((2.35, -0.04, 9.45)), Vector((3.65, -0.05, 11.15))], [0.52, 0.36, 0.22, 0.11]),
        # Back-center supporting Y-limb (360° volume without blocking front open Y-fork!)
        ([fork_origin, Vector((-0.10, 1.20, 6.65)), Vector((-0.20, 2.55, 9.35)), Vector((-0.25, 3.80, 11.05))], [0.44, 0.31, 0.19, 0.09]),
        # Upper-front high crown limb starting higher so lower Y-fork stays super clean and open!
        ([Vector((-0.45, 0.0, 5.45)), Vector((-0.30, -1.15, 7.95)), Vector((-0.18, -2.35, 10.35)), Vector((-0.12, -3.45, 11.35))], [0.34, 0.24, 0.15, 0.08]),
    ]

    curtain_anchors: list[tuple[Vector, Vector]] = []
    for pts, rads in primary_limbs:
        sp, sr = _subdivide_chain(pts, rads, subdivs=1)
        _sweep_tube(bm_bark, sp, sr, sides=8)

        p_mid = pts[2]
        p_end = pts[3]
        base_az = math.atan2(p_end.y, p_end.x)

        # Compact arching upper limbs staying cleanly inside radius <= 5.2 so curtains hug them (zero spider legs!)
        for d_az in (-0.55, 0.0, 0.55):
            az = base_az + d_az + rng.uniform(-0.12, 0.12)
            h_dir = Vector((math.cos(az), math.sin(az), 0.0))
            a0 = p_mid if abs(d_az) > 0.1 else p_end
            a1 = a0 + h_dir * rng.uniform(1.0, 1.45) + Vector((0, 0, rng.uniform(0.95, 1.50)))
            a2 = a1 + h_dir * rng.uniform(1.0, 1.45) + Vector((0, 0, rng.uniform(-0.15, 0.35)))
            a3 = a2 + h_dir * rng.uniform(0.65, 1.05) + Vector((0, 0, rng.uniform(-0.95, -0.55)))
            ap, ar = _subdivide_chain([a0, a1, a2, a3], [0.13, 0.085, 0.048, 0.020], subdivs=1)
            _sweep_tube(bm_bark, ap, ar, sides=5)
            curtain_anchors.append((a1, h_dir))
            curtain_anchors.append((a2, h_dir))
            curtain_anchors.append((a3, h_dir))

        # High crown dome limbs reaching Z=13.6..15.2 for taller graceful Ref 4 silhouette!
        for k in range(2):
            az = base_az + (k - 0.5) * 0.72
            h_dir = Vector((math.cos(az), math.sin(az), 0.0))
            c0 = p_mid
            c1 = c0 + h_dir * 0.9 + Vector((0, 0, 2.7))
            c2 = c1 + h_dir * 1.4 + Vector((0, 0, 1.5))
            cp, cr = _subdivide_chain([c0, c1, c2], [0.14, 0.085, 0.025], subdivs=1)
            _sweep_tube(bm_bark, cp, cr, sides=5)
            curtain_anchors.append((c1, h_dir))
            curtain_anchors.append((c2, h_dir))

    # 3. Painterly Hanging Willow Vine Curtains — Airy light-filtering drapes attached to limbs!
    # A) Tall Arched Crown Cap Drapes (Z=12.0..15.8)
    for k in range(26):
        az = (k / 26.0) * math.tau + rng.uniform(-0.12, 0.12)
        h_dir = Vector((math.cos(az), math.sin(az), 0.0))
        rad = rng.uniform(0.6, 3.4)
        z_top = 15.8 - (rad / 3.4) * 2.1 + rng.uniform(-0.35, 0.35)
        orig = Vector((h_dir.x * rad, h_dir.y * rad, z_top))
        _add_willow_curtain_ribbon(
            bm_fol,
            uv_fol,
            orig,
            h_dir,
            arch_out=rng.uniform(1.0, 1.75),
            drop_len=rng.uniform(4.2, 5.8),
            width=rng.uniform(1.75, 2.30),
            sway_amp=rng.uniform(-0.20, 0.20),
            yaw_twist=rng.uniform(-0.4, 0.4),
            uv_bounds=_uv_strip_4x1(rng.randint(0, 1)),
            vert_normals=v_norms,
            phase=k * 0.77,
            segs=5,
            min_z=6.8,
            crossed=(k % 2 == 0),
        )

    # B) Mid-Ring Cascading Curtains framing the open Y-fork cleanly!
    for k in range(36):
        az = (k / 36.0) * math.tau + rng.uniform(-0.08, 0.08)
        h_dir = Vector((math.cos(az), math.sin(az), 0.0))
        rad = rng.uniform(2.5, 4.4)
        z_top = rng.uniform(11.2, 13.4)
        orig = Vector((h_dir.x * rad, h_dir.y * rad, z_top))

        side_weight = abs(math.cos(az))
        drop = rng.uniform(4.8, 7.6) * (0.68 + 0.42 * side_weight)
        strip_idx = rng.choices([0, 1, 2, 3], weights=[2, 2, 3, 3])[0]
        _add_willow_curtain_ribbon(
            bm_fol,
            uv_fol,
            orig,
            h_dir,
            arch_out=rng.uniform(0.95, 1.65),
            drop_len=drop,
            width=rng.uniform(1.60, 2.15),
            sway_amp=rng.uniform(-0.26, 0.26),
            yaw_twist=rng.uniform(-0.48, 0.48),
            uv_bounds=_uv_strip_4x1(strip_idx),
            vert_normals=v_norms,
            phase=k * 0.93,
            segs=5,
            min_z=2.2 if side_weight > 0.42 else 5.2,
            crossed=(k % 3 == 0),
        )

    # C) Delicate Outer Trailing Wispy Curtain Strands anchored right onto the arching branch tips!
    for idx_a, (ap, h_dir) in enumerate(curtain_anchors):
        for sub in range(2):
            off = Vector((rng.uniform(-0.30, 0.30), rng.uniform(-0.30, 0.30), rng.uniform(-0.12, 0.22)))
            orig = ap + off
            if orig.z < 9.2:
                orig.z = 9.2 + rng.uniform(0.0, 0.8)
            rad_xy = Vector((orig.x, orig.y, 0.0)).length
            side_w = abs(orig.x) / max(0.5, rad_xy)
            drop = rng.uniform(5.8, 9.6) * (0.74 + 0.34 * side_w)
            _add_willow_curtain_ribbon(
                bm_fol,
                uv_fol,
                orig,
                h_dir,
                arch_out=rng.uniform(0.40, 0.85),
                drop_len=drop,
                width=rng.uniform(1.40, 1.95),
                sway_amp=rng.uniform(-0.28, 0.28),
                yaw_twist=rng.uniform(-0.65, 0.65),
                uv_bounds=_uv_strip_4x1(rng.choice([2, 3])),
                vert_normals=v_norms,
                phase=idx_a * 1.3 + sub * 2.1,
                segs=5,
                min_z=1.35 if rad_xy > 3.2 else 4.8,
                crossed=False,
            )

    bark_obj = _finalize_mesh("WeepingWillowTree_Bark", bm_bark, make_bark_material("WillowBarkMat", bark_tex, roughness=0.88))
    fol_obj = _finalize_mesh("WeepingWillowTree_Foliage", bm_fol, make_alpha_foliage_material("WillowFoliageMat", curtain_tex, roughness=0.90), v_norms)
    return _export_fbx([bark_obj, fol_obj], "WeepingWillowTree.fbx")


# ---------------------------------------------------------------------------
# High-Res Cycles Visual Showcase Renders
# ---------------------------------------------------------------------------

def _setup_preview_sky_and_ground() -> None:
    scene = bpy.context.scene
    scene.render.film_transparent = False
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Punchy"
    scene.view_settings.exposure = -1.35
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.cycles.transparent_max_bounces = 32

    world = bpy.data.worlds.new("TreePreviewWorld")
    scene.world = world
    if world.node_tree is None:
        world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    sky = nt.nodes.new("ShaderNodeTexSky")
    sky.sky_type = "MULTIPLE_SCATTERING"
    if hasattr(sky, "sun_elevation"):
        sky.sun_elevation = math.radians(42.0)
        sky.sun_rotation = math.radians(38.0)
    bg.inputs["Strength"].default_value = 0.55  # bright soft outdoor ambient fill (matches Roblox sky!)
    nt.links.new(sky.outputs["Color"], bg.inputs["Color"])
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])

    sun_d = bpy.data.lights.new("PreviewSun", type="SUN")
    sun_d.energy = 2.4
    sun_d.angle = math.radians(3.0)
    sun_d.color = (1.0, 0.97, 0.92)
    sun = link_obj(bpy.data.objects.new("PreviewSun", sun_d))
    sun.rotation_euler = (math.radians(42.0), math.radians(14.0), math.radians(-35.0))

    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=80.0)
    m = bpy.data.meshes.new("PreviewGround")
    bm.to_mesh(m)
    bm.free()
    g = link_obj(bpy.data.objects.new("PreviewGround", m))
    gmat = bpy.data.materials.new("PreviewGroundMat")
    nt_g = _get_node_tree(gmat)
    out_g = nt_g.nodes.new("ShaderNodeOutputMaterial")
    bsdf_g = nt_g.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf_g.inputs["Base Color"].default_value = (*_rgb255(94, 130, 78), 1.0)
    bsdf_g.inputs["Roughness"].default_value = 0.94
    nt_g.links.new(bsdf_g.outputs["BSDF"], out_g.inputs["Surface"])
    g.data.materials.append(gmat)


def _import_fbx_at(fbx_path: Path, loc: tuple[float, float, float]) -> list[bpy.types.Object]:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=str(fbx_path))
    added = [o for o in bpy.data.objects if o not in before]
    for o in added:
        o.location = (o.location.x + loc[0], o.location.y + loc[1], o.location.z + loc[2])
    return added


def _render_cam(pos: Vector, target: Vector, out_path: Path, res_x: int = 960, res_y: int = 960, lens: float = 40.0) -> None:
    scene = bpy.context.scene
    cam_d = bpy.data.cameras.new("RenderCam")
    cam_d.lens = lens
    cam = link_obj(bpy.data.objects.new("RenderCam", cam_d))
    cam.location = pos
    cam.rotation_euler = (target - pos).normalized().to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)


def render_all_previews(oak_fbx: Path, pine_fbx: Path, sakura_fbx: Path, willow_fbx: Path) -> None:
    specs = [
        ("preview_1_oak.png", oak_fbx, Vector((0.0, -25.0, 9.0)), Vector((0.0, 0.0, 8.8)), 42.0),
        ("preview_2_pine.png", pine_fbx, Vector((0.0, -27.0, 17.5)), Vector((0.0, 0.0, 9.8)), 40.0),
        ("preview_3_sakura.png", sakura_fbx, Vector((0.0, -24.0, 8.0)), Vector((0.0, 0.0, 7.8)), 40.0),
        ("preview_4_willow.png", willow_fbx, Vector((0.0, -26.0, 8.4)), Vector((0.0, 0.0, 8.2)), 40.0),
    ]
    for fname, fbx, cam_p, cam_t, lens in specs:
        clear_objects()
        _setup_preview_sky_and_ground()
        _import_fbx_at(fbx, (0.0, 0.0, 0.0))
        _render_cam(cam_p, cam_t, PREVIEW_DIR / fname, res_x=960, res_y=960, lens=lens)

    clear_objects()
    _setup_preview_sky_and_ground()
    _import_fbx_at(oak_fbx, (-23.0, 0.0, 0.0))
    _import_fbx_at(pine_fbx, (-7.5, 1.5, 0.0))
    _import_fbx_at(sakura_fbx, (8.0, 0.0, 0.0))
    _import_fbx_at(willow_fbx, (23.5, 0.0, 0.0))

    bpy.ops.wm.save_as_mainfile(filepath=str(PREVIEW_DIR / "stylized_trees_lineup.blend"))
    _render_cam(Vector((0.0, -52.0, 14.0)), Vector((0.0, 0.0, 9.2)), PREVIEW_DIR / "preview_all_4_lineup.png", res_x=1600, res_y=900, lens=36.0)
    print(f"[Previews] All Pass 2 renders saved to {PREVIEW_DIR}")


# ---------------------------------------------------------------------------
# Entrypoint
# ---------------------------------------------------------------------------

def main() -> None:
    ensure_dirs()
    reset_scene()

    print("=== Step 1: Generating Refined Stylized Bark & Alpha-Cutout Foliage Atlases ===")
    oak_bark = generate_stylized_bark_texture(
        "Tex_StylizedOak_Bark",
        (0.36, 0.22, 0.14),
        (0.50, 0.32, 0.21),
        (0.60, 0.40, 0.27),
        soft_rings=True,
    )
    pine_bark = generate_stylized_bark_texture(
        "Tex_StylizedPine_Bark",
        (0.11, 0.09, 0.08),
        (0.19, 0.15, 0.13),
        (0.27, 0.22, 0.19),
        freq_x=10.0,
        freq_y=2.0,
    )
    sakura_bark = generate_stylized_bark_texture(
        "Tex_StylizedSakura_Bark",
        (0.15, 0.10, 0.08),
        (0.26, 0.18, 0.14),
        (0.37, 0.26, 0.20),
        horizontal_bands=True,
    )
    willow_bark = generate_stylized_bark_texture(
        "Tex_StylizedWillow_Bark",
        (0.20, 0.14, 0.10),
        (0.32, 0.23, 0.16),
        (0.42, 0.31, 0.22),
        freq_x=8.0,
        freq_y=2.0,
    )

    oak_leaf = render_oak_leaf_atlas()
    pine_needle = render_pine_needle_atlas()
    sakura_blossom = render_sakura_blossom_atlas()
    willow_curtain = render_willow_curtain_atlas()

    print("=== Step 2: Building & Exporting All 4 Refined Stylized Trees ===")
    oak_fbx = build_stylized_oak(oak_leaf, oak_bark)
    pine_fbx = build_stylized_pine(pine_needle, pine_bark)
    sakura_fbx = build_stylized_sakura(sakura_blossom, sakura_bark)
    willow_fbx = build_stylized_willow(willow_curtain, willow_bark)

    print("=== Step 3: Rendering Pass 2 Cycles Previews ===")
    render_all_previews(oak_fbx, pine_fbx, sakura_fbx, willow_fbx)
    print("=== DONE: ALL 4 REFINED STYLIZED TREES GENERATED ===")


if __name__ == "__main__":
    main()
