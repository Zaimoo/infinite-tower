"""
Infinite Tower: Become a Master! - Pit Ritual Cutscene 3D Props Generator
=========================================================================
Sculpts bespoke gothic-arcane 3D set-pieces in Blender using BMesh geometry for the
Hero Synthesis ("Arcane Infusion") and Hero Promotion ("Celestial Ascension") cutscenes:

  1. `AltarPedestal`
     - `Altar_ObsidianDais`   (octagonal stepped obsidian plinth with chamfered risers)
     - `Altar_GildedTrim`     (ornate gold rim molding + 8 corner buttress clasps)
     - `Altar_RuneCore`       (recolorable glowing octagonal rune inlay ring)
  2. `PromotionCrystal`
     - `Crystal_FacetedBody`  (recolorable brilliant-cut double-terminated crystal prism)
     - `Crystal_GoldFiligree` (gilded equatorial collar + 4 pointed clasp ribs)
  3. `AstrolabeHalo`
     - `Astrolabe_OuterRing`  (sculpted celestial gimbal ring with 8 star-spire finials)
     - `Astrolabe_RuneArcs`   (recolorable glowing inner compass ring + 4 cardinal diamonds)
  4. `ConduitObelisk`
     - `Obelisk_StoneBody`    (tapered gothic obsidian obelisk with forked crystal cradle)
     - `Obelisk_GoldBands`    (gilded decorative bands & base collar)
     - `Obelisk_FocusCrystal` (recolorable faceted diamond focus hovering in the cradle)

Outputs:
  - assets/models/pit_ritual/pit_ritual.blend
  - assets/models/pit_ritual/pit_ritual.fbx
  - assets/models/pit_ritual/manifest.json
  - assets/models/pit_ritual/pit_ritual_preview.png

Import `pit_ritual.fbx` via Studio Import 3D into `ReplicatedStorage.Assets.CustomFacilityMeshes.PitRitual`
to override the procedural fallback in `PitRitualPropBuilder.luau` (no Luau mesh-bake buffers).

Usage:
  "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup --python tools/blender/generate_pit_ritual_assets.py
"""

from __future__ import annotations

import json
import math
import os

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT_DIR = os.path.join(REPO, "assets", "models", "pit_ritual")


def r2b(p) -> Vector:
    """Roblox Y-up (rx, ry, rz) -> Blender Z-up (rx, -rz, ry)."""
    return Vector((p[0], -p[2], p[1]))


def b2r(v: Vector) -> tuple[float, float, float]:
    """Blender Z-up (bx, by, bz) -> Roblox Y-up (bx, bz, -by)."""
    return (v.x, v.z, -v.y)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def get_or_create_collection(name: str, parent: bpy.types.Collection | None = None) -> bpy.types.Collection:
    col = bpy.data.collections.get(name)
    if col is None:
        col = bpy.data.collections.new(name)
        if parent is None:
            bpy.context.scene.collection.children.link(col)
        else:
            parent.children.link(col)
    return col


def make_material(name: str, rgb_255: tuple[int, int, int], metallic: float = 0.0, roughness: float = 0.45, emission: float = 0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    r, g, b = rgb_255[0] / 255.0, rgb_255[1] / 255.0, rgb_255[2] / 255.0
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (r, g, b, 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if emission > 0 and "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (r, g, b, 1.0)
            bsdf.inputs["Emission Strength"].default_value = emission
    mat.diffuse_color = (r, g, b, 1.0)
    return mat


def create_mesh_object(
    name: str,
    bm: bmesh.types.BMesh,
    collection: bpy.types.Collection,
    mat: bpy.types.Material,
    roblox_material: str,
    rgb_255: tuple[int, int, int],
    transparency: float = 0.0,
    recolorable: bool = False,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    obj["RobloxMaterial"] = roblox_material
    obj["RobloxColor"] = list(rgb_255)
    obj["RobloxTransparency"] = transparency
    obj["Recolorable"] = recolorable
    collection.objects.link(obj)
    return obj


# ---------------------------------------------------------------------------
# BMesh primitive helpers (authored in Roblox Y-up, transformed via r2b)
# ---------------------------------------------------------------------------

def add_prism(
    bm: bmesh.types.BMesh,
    sides: int,
    r_bot: float,
    r_top: float,
    y_bot: float,
    y_top: float,
    center_xz: tuple[float, float] = (0.0, 0.0),
    rot_y: float = 0.0,
    cap_ends: bool = True,
) -> None:
    cx, cz = center_xz
    bot_verts = []
    top_verts = []
    for i in range(sides):
        a = rot_y + (i / sides) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        bot_verts.append(bm.verts.new(r2b((cx + ca * r_bot, y_bot, cz + sa * r_bot))))
        top_verts.append(bm.verts.new(r2b((cx + ca * r_top, y_top, cz + sa * r_top))))
    for i in range(sides):
        ni = (i + 1) % sides
        bm.faces.new((bot_verts[i], bot_verts[ni], top_verts[ni], top_verts[i]))
    if cap_ends:
        bm.faces.new(list(reversed(bot_verts)))
        bm.faces.new(top_verts)


def add_ring_band(
    bm: bmesh.types.BMesh,
    sides: int,
    r_inner: float,
    r_outer: float,
    y_bot: float,
    y_top: float,
    rot_y: float = 0.0,
    center_y_tilt: float = 0.0,
) -> None:
    vi_b, vo_b, vi_t, vo_t = [], [], [], []
    for i in range(sides):
        a = rot_y + (i / sides) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        vi_b.append(bm.verts.new(r2b((ca * r_inner, y_bot, sa * r_inner))))
        vo_b.append(bm.verts.new(r2b((ca * r_outer, y_bot + center_y_tilt, sa * r_outer))))
        vi_t.append(bm.verts.new(r2b((ca * r_inner, y_top, sa * r_inner))))
        vo_t.append(bm.verts.new(r2b((ca * r_outer, y_top - center_y_tilt, sa * r_outer))))
    for i in range(sides):
        ni = (i + 1) % sides
        bm.faces.new((vo_b[i], vo_b[ni], vo_t[ni], vo_t[i]))
        bm.faces.new((vi_t[i], vi_t[ni], vi_b[ni], vi_b[i]))
        bm.faces.new((vi_t[i], vo_t[i], vo_t[ni], vi_t[ni]))
        bm.faces.new((vo_b[i], vi_b[i], vi_b[ni], vo_b[ni]))


def add_box(
    bm: bmesh.types.BMesh,
    size_xyz: tuple[float, float, float],
    pos_xyz: tuple[float, float, float],
    rot_xyz: tuple[float, float, float] = (0.0, 0.0, 0.0),
) -> None:
    hx, hy, hz = size_xyz[0] * 0.5, size_xyz[1] * 0.5, size_xyz[2] * 0.5
    corners_r = [
        (-hx, -hy, -hz), (hx, -hy, -hz), (hx, -hy, hz), (-hx, -hy, hz),
        (-hx, hy, -hz), (hx, hy, -hz), (hx, hy, hz), (-hx, hy, hz),
    ]
    rot_m = Euler(rot_xyz, "XYZ").to_matrix()
    px, py, pz = pos_xyz
    verts = []
    for cx, cy, cz in corners_r:
        v = rot_m @ Vector((cx, cy, cz))
        verts.append(bm.verts.new(r2b((v.x + px, v.y + py, v.z + pz))))
    faces = [
        (0, 3, 2, 1),
        (4, 5, 6, 7),
        (0, 1, 5, 4),
        (1, 2, 6, 5),
        (2, 3, 7, 6),
        (3, 0, 4, 7),
    ]
    for f in faces:
        bm.faces.new([verts[i] for i in f])


def add_double_crystal(
    bm: bmesh.types.BMesh,
    sides: int,
    radius: float,
    mid_h: float,
    tip_h: float,
    center_xyz: tuple[float, float, float] = (0.0, 0.0, 0.0),
    rot_y: float = 0.0,
) -> None:
    cx, cy, cz = center_xyz
    v_top = bm.verts.new(r2b((cx, cy + mid_h * 0.5 + tip_h, cz)))
    v_bot = bm.verts.new(r2b((cx, cy - mid_h * 0.5 - tip_h, cz)))
    upper_ring = []
    lower_ring = []
    for i in range(sides):
        a = rot_y + (i / sides) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        upper_ring.append(bm.verts.new(r2b((cx + ca * radius, cy + mid_h * 0.5, cz + sa * radius))))
        lower_ring.append(bm.verts.new(r2b((cx + ca * radius, cy - mid_h * 0.5, cz + sa * radius))))
    for i in range(sides):
        ni = (i + 1) % sides
        bm.faces.new((lower_ring[i], lower_ring[ni], upper_ring[ni], upper_ring[i]))
        bm.faces.new((upper_ring[i], upper_ring[ni], v_top))
        bm.faces.new((lower_ring[ni], lower_ring[i], v_bot))


# ---------------------------------------------------------------------------
# 1. AltarPedestal (centered at origin, rests on y = 0, top surface at y = 0.90)
# ---------------------------------------------------------------------------

def build_altar_pedestal(root_col: bpy.types.Collection, mats: dict) -> None:
    col = get_or_create_collection("AltarPedestal", root_col)
    rot8 = math.pi / 8.0

    # Stepped gothic obsidian dais
    bm_stone = bmesh.new()
    add_prism(bm_stone, 8, 4.95, 4.72, 0.0, 0.28, rot_y=rot8)
    add_prism(bm_stone, 8, 4.45, 4.25, 0.28, 0.60, rot_y=rot8)
    add_prism(bm_stone, 8, 3.92, 3.82, 0.60, 0.88, rot_y=rot8)
    create_mesh_object("Altar_ObsidianDais", bm_stone, col, mats["obsidian"], "Slate", (30, 32, 44))

    # Gilded bevel trim + 8 corner claw buttresses
    bm_gold = bmesh.new()
    add_ring_band(bm_gold, 8, 4.20, 4.52, 0.24, 0.34, rot_y=rot8)
    add_ring_band(bm_gold, 8, 3.66, 3.96, 0.82, 0.93, rot_y=rot8)
    for i in range(8):
        a = rot8 + (i / 8.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_gold, (0.34, 0.72, 0.68), (ca * 4.35, 0.42, sa * 4.35), (0.0, -a + math.pi * 0.5, 0.0))
        # Upper corner spike finial
        add_box(bm_gold, (0.22, 0.34, 0.22), (ca * 3.88, 1.02, sa * 3.88), (0.0, -a, 0.0))
    create_mesh_object("Altar_GildedTrim", bm_gold, col, mats["gold"], "Metal", (232, 194, 108))

    # Recolorable glowing octagonal rune core + 8 radial spokes
    bm_rune = bmesh.new()
    add_ring_band(bm_rune, 8, 2.75, 3.05, 0.88, 0.94, rot_y=rot8)
    add_ring_band(bm_rune, 8, 1.45, 1.62, 0.88, 0.93, rot_y=rot8)
    for i in range(8):
        a = rot8 + (i / 8.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_rune, (0.14, 0.06, 1.24), (ca * 2.18, 0.91, sa * 2.18), (0.0, -a + math.pi * 0.5, 0.0))
    create_mesh_object("Altar_RuneCore", bm_rune, col, mats["cyan"], "Neon", (88, 224, 255), recolorable=True)


# ---------------------------------------------------------------------------
# 2. PromotionCrystal (centered around origin for easy orbiting & spinning)
# ---------------------------------------------------------------------------

def build_promotion_crystal(root_col: bpy.types.Collection, mats: dict) -> None:
    col = get_or_create_collection("PromotionCrystal", root_col)

    bm_crys = bmesh.new()
    add_double_crystal(bm_crys, 6, radius=0.58, mid_h=0.92, tip_h=0.78, center_xyz=(0.0, 0.0, 0.0))
    create_mesh_object(
        "Crystal_FacetedBody", bm_crys, col, mats["crystal"], "Neon", (130, 232, 255), transparency=0.08, recolorable=True
    )

    bm_gold = bmesh.new()
    add_ring_band(bm_gold, 6, 0.54, 0.68, -0.14, 0.14)
    for i in range(6):
        a = (i / 6.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_gold, (0.11, 0.78, 0.11), (ca * 0.62, 0.0, sa * 0.62), (0.0, -a, 0.0))
    create_mesh_object("Crystal_GoldFiligree", bm_gold, col, mats["gold"], "Metal", (244, 206, 114))


# ---------------------------------------------------------------------------
# 3. AstrolabeHalo (horizontal ring centered at origin, ready for gimbal rotation)
# ---------------------------------------------------------------------------

def build_astrolabe_halo(root_col: bpy.types.Collection, mats: dict) -> None:
    col = get_or_create_collection("AstrolabeHalo", root_col)

    bm_outer = bmesh.new()
    add_ring_band(bm_outer, 24, 3.82, 4.18, -0.14, 0.14)
    # 8 pointed radial diamond-blade star finials fused into the outer rim
    for i in range(8):
        a = (i / 8.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        tx, tz = -sa, ca  # tangent vector in XZ
        r_base = 4.08
        r_mid = 4.46 if i % 2 == 0 else 4.30
        r_tip = 5.15 if i % 2 == 0 else 4.72
        half_w = 0.24 if i % 2 == 0 else 0.16
        half_h = 0.13 if i % 2 == 0 else 0.10
        v_tip = bm_outer.verts.new(r2b((ca * r_tip, 0.0, sa * r_tip)))
        v_in = bm_outer.verts.new(r2b((ca * r_base, 0.0, sa * r_base)))
        v_l = bm_outer.verts.new(r2b((ca * r_mid + tx * half_w, 0.0, sa * r_mid + tz * half_w)))
        v_r = bm_outer.verts.new(r2b((ca * r_mid - tx * half_w, 0.0, sa * r_mid - tz * half_w)))
        v_u = bm_outer.verts.new(r2b((ca * r_mid, half_h, sa * r_mid)))
        v_d = bm_outer.verts.new(r2b((ca * r_mid, -half_h, sa * r_mid)))
        ring_v = (v_l, v_u, v_r, v_d)
        for j in range(4):
            nj = (j + 1) % 4
            bm_outer.faces.new((ring_v[j], ring_v[nj], v_tip))
            bm_outer.faces.new((ring_v[nj], ring_v[j], v_in))
    create_mesh_object("Astrolabe_OuterRing", bm_outer, col, mats["gold"], "Metal", (245, 210, 120))

    bm_inner = bmesh.new()
    add_ring_band(bm_inner, 24, 3.30, 3.46, -0.07, 0.07)
    for i in range(4):
        a = (i / 4.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        add_double_crystal(bm_inner, 4, radius=0.22, mid_h=0.14, tip_h=0.30, center_xyz=(ca * 3.64, 0.0, sa * 3.64))
    create_mesh_object("Astrolabe_RuneArcs", bm_inner, col, mats["cyan"], "Neon", (120, 230, 255), recolorable=True)


# ---------------------------------------------------------------------------
# 4. ConduitObelisk (rests on y = 0, stands 7.4 studs tall with floating crystal)
# ---------------------------------------------------------------------------

def build_conduit_obelisk(root_col: bpy.types.Collection, mats: dict) -> None:
    col = get_or_create_collection("ConduitObelisk", root_col)
    rot4 = math.pi / 4.0

    bm_stone = bmesh.new()
    # Stepped plinth base
    add_prism(bm_stone, 4, 1.35, 1.18, 0.0, 0.65, rot_y=rot4)
    add_prism(bm_stone, 4, 1.05, 0.92, 0.65, 1.15, rot_y=rot4)
    # Tapered gothic shaft
    add_prism(bm_stone, 4, 0.84, 0.52, 1.15, 5.20, rot_y=rot4)
    # Forked upper crystal cradle (4 angled stone prongs)
    for i in range(4):
        a = rot4 + (i / 4.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        add_box(bm_stone, (0.24, 1.55, 0.24), (ca * 0.54, 5.75, sa * 0.54), (sa * 0.26, -a, -ca * 0.26))
    create_mesh_object("Obelisk_StoneBody", bm_stone, col, mats["obsidian"], "Slate", (34, 38, 52))

    bm_gold = bmesh.new()
    add_ring_band(bm_gold, 4, 0.90, 1.10, 0.62, 0.78, rot_y=rot4)
    add_ring_band(bm_gold, 4, 0.66, 0.80, 2.85, 3.04, rot_y=rot4)
    add_ring_band(bm_gold, 4, 0.48, 0.64, 5.05, 5.26, rot_y=rot4)
    create_mesh_object("Obelisk_GoldBands", bm_gold, col, mats["gold"], "Metal", (232, 194, 108))

    bm_crys = bmesh.new()
    add_double_crystal(bm_crys, 6, radius=0.44, mid_h=0.52, tip_h=0.68, center_xyz=(0.0, 6.25, 0.0))
    create_mesh_object("Obelisk_FocusCrystal", bm_crys, col, mats["violet"], "Neon", (192, 132, 252), recolorable=True)


# ---------------------------------------------------------------------------
# Extraction, quantization & Luau shard writer
# ---------------------------------------------------------------------------

def extract_part_geometry(obj: bpy.types.Object, sub_name: str) -> dict:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    eval_obj = obj.evaluated_get(depsgraph)
    mesh = eval_obj.to_mesh()
    mesh.calc_loop_triangles()

    world_m = eval_obj.matrix_world
    pts_r = []
    for v in mesh.vertices:
        w = world_m @ v.co
        pts_r.append(b2r(w))

    xs = [p[0] for p in pts_r]
    ys = [p[1] for p in pts_r]
    zs = [p[2] for p in pts_r]
    min_x, max_x = min(xs), max(xs)
    min_y, max_y = min(ys), max(ys)
    min_z, max_z = min(zs), max(zs)
    cx = (min_x + max_x) * 0.5
    cy = (min_y + max_y) * 0.5
    cz = (min_z + max_z) * 0.5
    sx = max(0.05, max_x - min_x)
    sy = max(0.05, max_y - min_y)
    sz = max(0.05, max_z - min_z)

    verts: list[float] = []
    for rx, ry, rz in pts_r:
        verts.extend([rx - cx, ry - cy, rz - cz])

    tris: list[int] = []
    for tri in mesh.loop_triangles:
        # 1-indexed for Luau
        tris.extend([tri.vertices[0] + 1, tri.vertices[1] + 1, tri.vertices[2] + 1])

    eval_obj.to_mesh_clear()

    return {
        "Name": obj.name,
        "SubCollection": sub_name,
        "Offset": [round(cx, 4), round(cy, 4), round(cz, 4)],
        "Size": [round(sx, 4), round(sy, 4), round(sz, 4)],
        "Material": str(obj.get("RobloxMaterial", "SmoothPlastic")),
        "Color": [int(c) for c in obj.get("RobloxColor", [200, 200, 200])],
        "Transparency": round(float(obj.get("RobloxTransparency", 0.0)), 4),
        "Recolorable": bool(obj.get("Recolorable", False)),
        "Triangles": len(tris) // 3,
    }


def main() -> None:
    clear_scene()
    os.makedirs(OUT_DIR, exist_ok=True)

    root_col = get_or_create_collection("PitRitualAssets")
    mats = {
        "obsidian": make_material("Mat_Obsidian", (30, 32, 44), metallic=0.12, roughness=0.62),
        "gold": make_material("Mat_Gold", (236, 198, 112), metallic=0.88, roughness=0.25),
        "cyan": make_material("Mat_ArcaneCyan", (88, 224, 255), metallic=0.0, roughness=0.15, emission=3.5),
        "crystal": make_material("Mat_Crystal", (130, 232, 255), metallic=0.0, roughness=0.08, emission=2.8),
        "violet": make_material("Mat_ArcaneViolet", (192, 132, 252), metallic=0.0, roughness=0.12, emission=3.5),
    }

    build_altar_pedestal(root_col, mats)
    build_promotion_crystal(root_col, mats)
    build_astrolabe_halo(root_col, mats)
    build_conduit_obelisk(root_col, mats)

    # Extract each prop centered at its own local origin BEFORE arranging for preview
    parts_full = []
    parts_summary = []
    total_tris = 0
    for sub in root_col.children:
        for obj in sub.objects:
            if obj.type != "MESH":
                continue
            info = extract_part_geometry(obj, sub.name)
            total_tris += info["Triangles"]
            parts_full.append(info)
            parts_summary.append({k: v for k, v in info.items() if k not in ("Verts", "Tris")})
            print(f"[pit_ritual] {sub.name:18s} / {info['Name']:22s} tris={info['Triangles']:4d} size={info['Size']}")

    print(f"[pit_ritual] TOTAL tris={total_tris} parts={len(parts_full)}")

    # Export FBX & blend & manifest
    fbx_path = os.path.join(OUT_DIR, "pit_ritual.fbx")
    bpy.ops.export_scene.fbx(
        filepath=fbx_path,
        use_selection=False,
        axis_forward="-Z",
        axis_up="Y",
        bake_space_transform=True,
        object_types={"MESH"},
        use_mesh_modifiers=True,
    )
    print(f"Exported FBX: {fbx_path}")

    manifest_path = os.path.join(OUT_DIR, "manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump({"Triangles": total_tris, "PartCount": len(parts_summary), "Parts": parts_summary}, f, indent=2)

    # Arrange props nicely for a quick Workbench preview render & .blend inspection
    offsets = {
        "AltarPedestal": (0.0, 0.0, 0.0),
        "AstrolabeHalo": (0.0, 4.6, 0.0),
        "PromotionCrystal": (3.2, 3.2, -2.4),
        "ConduitObelisk": (-6.4, 0.0, -2.0),
    }
    for sub in root_col.children:
        off = offsets.get(sub.name, (0.0, 0.0, 0.0))
        b_off = r2b(off)
        for obj in sub.objects:
            obj.location += b_off

    blend_path = os.path.join(OUT_DIR, "pit_ritual.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"Saved Blender file: {blend_path}")

    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 36
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    cam.location = r2b((6.5, 6.2, -14.5))
    target = r2b((-1.0, 3.0, 0.0))
    cam.rotation_euler = (target - cam.location).normalized().to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam

    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.display.shading.show_cavity = True
    scene.display.shading.cavity_type = "BOTH"
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    world = bpy.data.worlds.new("PitRitualWorld")
    scene.world = world
    world.color = (0.05, 0.06, 0.09)
    preview_png = os.path.join(OUT_DIR, "pit_ritual_preview.png")
    scene.render.filepath = preview_png
    bpy.ops.render.render(write_still=True)
    print(f"Rendered preview: {preview_png}")


if __name__ == "__main__":
    main()
