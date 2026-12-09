"""
=============================================================================
Infinite Towers: Become a Master! — Option A: Royal Guild Emporium (Market v2)
Blender 5.x High-Craft Builder + Fast Cycles PBR Baker + Single Roblox FBX
=============================================================================
Upgrades the 3-stall MarketCluster to match the dark-fantasy Gothic citadel:
  - ZERO cobble/dirt/grass floor patch (stalls sit cleanly on courtyard stone!)
  - Preserves 100% of live bazaar features & hero worker slot coordinates:
      * Exact 3 curved stalls: Left (-10.8, -3.8, +15 deg), Center (0.9, -7.6, -2 deg),
        Right (11.4, -1.6, -26 deg) -> all 4 FacilityWorkerRules slots stay unobstructed!
      * `Sign_HangingBoard` (separate MeshPart, origin on top hanging bar for wind sway)
      * `Lantern_Housing_1..3` (separate MeshParts, origins on top chain rings for sway
        + staffed brightness flicker in FacilityWorkerController.client.luau)
  - Modular low-poly hierarchy (~11k tris total):
      1. Market_Timber_And_Counters  (Dark walnut-oak frames, gothic knee-braces, paneled brass-trim counters)
      2. Market_Velvet_Awnings       (Scalloped gold-trimmed crimson, indigo, and emerald velvet canopies)
      3. Market_Guild_Wares          (Potion racks, scrolls, open gold coffers, amphorae, spice sacks, crates, barrels)
      4. Sign_HangingBoard           (Swinging carved oak & bronze guild emblem sign)
      5. Lantern_Housing_1..3        (3 swinging wrought-iron & warm-amber glass gothic lanterns)
      6. Market_Emissive_Glow        (Glowing potion flasks & gold coin/scroll highlights)

Coordinate Convention (1 Blender meter = 1 Roblox stud):
  - Blender: bx = rx (+X), by = -rz (-Y is Front toward courtyard), bz = ry (+Z is Up).
  - Yaw in Roblox `CFrame.Angles(0, yaw, 0)` rotates +X toward -Z -> in Blender (+X toward +Y) = `+yaw` around Z!
  - Exported with axis_forward='Z', axis_up='Y' -> Roblox applies CFrame.Angles(0, math.pi, 0).
=============================================================================
"""

import bpy
import bmesh
import math
import os
import random
import numpy as np
from mathutils import Vector, Matrix, Euler

ROOT_NAME        = "MarketGuildEmporium_Root"
TIMBER_NAME      = "Market_Timber_And_Counters"
AWNINGS_NAME     = "Market_Velvet_Awnings"
WARES_NAME       = "Market_Guild_Wares"
SIGN_NAME        = "Sign_HangingBoard"
GLOW_NAME        = "Market_Emissive_Glow"

OUT_DIR = r"c:\WORK\infinite-tower\assets\models\facilities\market_guild_v2"

# Exact 3-stall layout matching FacilityWorkerRules.luau & PlotFacilityArchitecture colliders 1:1
# (rbx_x, rbx_z, yaw_deg, width, depth, awning_mat_idx)
STALL_SPECS = [
    ("Left",   -10.8, -3.8,  15.0, 10.6, 6.2, 4),  # Deep Crimson-Burgundy velvet
    ("Center",   0.9, -7.6,  -2.0, 12.0, 6.4, 5),  # Charcoal-Indigo velvet
    ("Right",   11.4, -1.6, -26.0, 10.2, 6.2, 6),  # Deep Forest-Emerald velvet
]

# Exact lantern & sign world positions (Roblox local -> Blender (rx, -rz, ry))
SIGN_RBX_POS = (-16.98, 7.61, -0.02)
LANTERN_RBX_POSITIONS = [
    (-5.85, 6.72, -2.54),
    ( 0.81, 7.12, -5.05),
    ( 6.53, 6.72, -1.31),
]

# Material slot indices
MAT_WALNUT_DARK   = 0
MAT_WALNUT_LIGHT  = 1
MAT_IRON_DARK     = 2
MAT_BRONZE_GOLD   = 3
MAT_VELVET_CRIM   = 4
MAT_VELVET_INDIGO = 5
MAT_VELVET_EMER   = 6
MAT_PARCHMENT     = 7
MAT_TERRACOTTA    = 8
MAT_GOLD_COINS    = 9


def r2b_pos(rx: float, ry: float, rz: float) -> Vector:
    return Vector((rx, -rz, ry))


def stall_matrix(rx: float, rz: float, yaw_deg: float) -> Matrix:
    """
    Stall-local frame in Blender:
      local +X = stall right, local -Y = stall front (+Z in Roblox), local +Z = up.
    Note: Roblox CFrame.Angles(0, +yaw, 0) maps local +Z to (+sin(yaw), +cos(yaw))
    which in Blender (bx=rx, by=-rz) maps local -Y to (+sin(yaw), -cos(yaw)) -> Matrix.Rotation(+yaw, 4, 'Z')!
    """
    return Matrix.Translation((rx, -rz, 0.0)) @ Matrix.Rotation(math.radians(yaw_deg), 4, "Z")


# =============================================================================
# 1. BMESH PRIMITIVES
# =============================================================================
def add_box(bm, center, size, mat_idx=0, bevel=0.0, rot_euler=(0.0, 0.0, 0.0), base_mat=None):
    sx, sy, sz = size
    local = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    mat = (base_mat @ local) if base_mat is not None else local
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bev = bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return verts


def add_cylinder(bm, center, r1, r2, height, segs=10, mat_idx=0, rot_euler=(0.0, 0.0, 0.0), base_mat=None):
    local = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    mat = (base_mat @ local) if base_mat is not None else local
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=height, matrix=mat)
    verts = ret["verts"]
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return verts


def add_tapered_box(bm, base_center, base_xy, top_xy, height, mat_idx=0, base_mat=None):
    cx, cy, z0 = base_center
    z1 = z0 + height
    bx, by = base_xy[0] * 0.5, base_xy[1] * 0.5
    tx, ty = top_xy[0] * 0.5, top_xy[1] * 0.5
    pts = [
        (cx - bx, cy - by, z0), (cx + bx, cy - by, z0), (cx + bx, cy + by, z0), (cx - bx, cy + by, z0),
        (cx - tx, cy - ty, z1), (cx + tx, cy - ty, z1), (cx + tx, cy + ty, z1), (cx - tx, cy + ty, z1),
    ]
    if base_mat is not None:
        pts = [base_mat @ Vector(p) for p in pts]
    vs = [bm.verts.new(p) for p in pts]
    faces = [
        bm.faces.new((vs[3], vs[2], vs[1], vs[0])),
        bm.faces.new((vs[4], vs[5], vs[6], vs[7])),
        bm.faces.new((vs[0], vs[1], vs[5], vs[4])),
        bm.faces.new((vs[1], vs[2], vs[6], vs[5])),
        bm.faces.new((vs[2], vs[3], vs[7], vs[6])),
        bm.faces.new((vs[3], vs[0], vs[4], vs[7])),
    ]
    for f in faces:
        f.material_index = mat_idx
    return vs


def add_prism_xz(bm, profile_xz, y_front, y_back, mat_idx=0, base_mat=None):
    def xf(p):
        return (base_mat @ Vector(p)) if base_mat is not None else Vector(p)
    fv = [bm.verts.new(xf((x, y_front, z))) for (x, z) in profile_xz]
    bv = [bm.verts.new(xf((x, y_back,  z))) for (x, z) in profile_xz]
    n = len(profile_xz)
    faces = []
    try: faces.append(bm.faces.new(fv))
    except ValueError: pass
    try: faces.append(bm.faces.new(list(reversed(bv))))
    except ValueError: pass
    for i in range(n):
        j = (i + 1) % n
        try: faces.append(bm.faces.new((fv[i], bv[i], bv[j], fv[j])))
        except ValueError: pass
    for f in faces:
        f.material_index = mat_idx
    return fv + bv


# =============================================================================
# 2. RICH PROCEDURAL PBR MATERIALS (DARK WALNUT, VELVET, BRONZE, IRON, RPG LOOT)
# =============================================================================
def build_materials():
    mats = {}

    def make_pbr(name, c_dark, c_light, metallic=0.05, r_lo=0.65, r_hi=0.84, scale=4.0, bump_d=0.04, ao_fac=0.62):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = metallic

        tc = nt.nodes.new("ShaderNodeTexCoord")
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = 7.0
        n.inputs["Roughness"].default_value = 0.62
        nt.links.new(tc.outputs["Object"], n.inputs["Vector"])

        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.24
        ramp.color_ramp.elements[0].color = c_dark
        ramp.color_ramp.elements[1].position = 0.78
        ramp.color_ramp.elements[1].color = c_light
        nt.links.new(n.outputs["Fac"], ramp.inputs["Fac"])

        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 10
        ao.inputs["Distance"].default_value = 1.6
        nt.links.new(ramp.outputs["Color"], ao.inputs["Color"])

        mix_ao = nt.nodes.new("ShaderNodeMix")
        mix_ao.data_type = "RGBA"
        mix_ao.blend_type = "MULTIPLY"
        mix_ao.inputs["Factor"].default_value = ao_fac
        nt.links.new(ramp.outputs["Color"], mix_ao.inputs["A"])
        nt.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
        nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["To Min"].default_value = r_lo
        mr.inputs["To Max"].default_value = r_hi
        nt.links.new(n.outputs["Fac"], mr.inputs["Value"])
        nt.links.new(mr.outputs["Result"], bsdf.inputs["Roughness"])

        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.32
        bump.inputs["Distance"].default_value = bump_d
        nt.links.new(n.outputs["Fac"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return m

    mats["walnut_dark"]   = make_pbr("M_GuildWalnutDark",    (0.042, 0.022, 0.012, 1.0), (0.105, 0.056, 0.028, 1.0), 0.04, 0.58, 0.78, 4.8, 0.05, 0.68)
    mats["walnut_light"]  = make_pbr("M_GuildWalnutTrim",    (0.115, 0.062, 0.030, 1.0), (0.225, 0.130, 0.064, 1.0), 0.06, 0.50, 0.70, 5.4, 0.04, 0.62)
    mats["iron_dark"]     = make_pbr("M_GuildWroughtIron",   (0.028, 0.032, 0.040, 1.0), (0.088, 0.098, 0.115, 1.0), 0.86, 0.30, 0.50, 6.2, 0.03, 0.65)
    mats["bronze_gold"]   = make_pbr("M_GuildAntiqueBronze", (0.42,  0.28,  0.08,  1.0), (0.86,  0.64,  0.22,  1.0), 0.92, 0.22, 0.40, 5.5, 0.02, 0.50)
    # Rich saturated dark-fantasy royal velvet canopies (NO loud cartoon stripes!)
    mats["velvet_crim"]   = make_pbr("M_VelvetCrimson",      (0.18,  0.014, 0.024, 1.0), (0.42,  0.036, 0.056, 1.0), 0.02, 0.80, 0.95, 3.6, 0.05, 0.60)
    mats["velvet_indigo"] = make_pbr("M_VelvetIndigo",       (0.032, 0.048, 0.135, 1.0), (0.088, 0.118, 0.275, 1.0), 0.02, 0.80, 0.95, 3.6, 0.05, 0.60)
    mats["velvet_emer"]   = make_pbr("M_VelvetEmerald",      (0.014, 0.115, 0.068, 1.0), (0.042, 0.265, 0.155, 1.0), 0.02, 0.80, 0.95, 3.6, 0.05, 0.60)
    mats["parchment"]     = make_pbr("M_GuildParchment",     (0.50,  0.40,  0.24,  1.0), (0.80,  0.69,  0.47,  1.0), 0.02, 0.72, 0.86, 5.0, 0.02, 0.45)
    mats["terracotta"]    = make_pbr("M_GuildTerracotta",    (0.28,  0.13,  0.06,  1.0), (0.52,  0.27,  0.13,  1.0), 0.05, 0.58, 0.76, 4.5, 0.03, 0.52)
    mats["gold_coins"]    = make_pbr("M_GuildGoldCoins",     (0.75,  0.52,  0.08,  1.0), (1.00,  0.82,  0.24,  1.0), 0.96, 0.16, 0.30, 8.0, 0.02, 0.35)

    m_glow = bpy.data.materials.new("M_MarketAmberGlow")
    m_glow.use_nodes = True
    bsdf = m_glow.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (1.0, 0.74, 0.28, 1.0)
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.68, 0.22, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 5.0
    mats["amber_glow"] = m_glow

    return mats


def attach_ten_mats(obj, mats):
    for key in ("walnut_dark", "walnut_light", "iron_dark", "bronze_gold",
                "velvet_crim", "velvet_indigo", "velvet_emer", "parchment", "terracotta", "gold_coins"):
        obj.data.materials.append(mats[key])


# =============================================================================
# 3. BUILD 3 SCULPTED GOTHIC ROYAL GUILD STALLS + COUNTERS + VELVET AWNINGS
# =============================================================================
def build_stall(bm_timber, bm_awnings, bm_wares, bm_glow, sm: Matrix,
                width: float, depth: float, awning_mat: int, stall_idx: int):
    hw = width * 0.5
    hd = depth * 0.5
    front_y = -hd + 0.35
    back_y  =  hd - 0.35
    front_h = 8.2 if stall_idx != 1 else 8.7
    back_h  = 10.55 if stall_idx != 1 else 11.15

    # 1. 4 Carved Dark-Walnut Corner Posts with Forged-Iron Base Shoes, Riveted Collars & Finials
    for sx in (-1, 1):
        px = sx * (hw - 0.45)
        for py, ph in ((front_y, front_h), (back_y, back_h)):
            # Stepped forged-iron bolted foot plinth sitting flush on courtyard stone
            add_box(bm_timber, (px, py, 0.22), (0.94, 0.94, 0.44), mat_idx=MAT_IRON_DARK, bevel=0.03, base_mat=sm)
            add_box(bm_timber, (px, py, 0.58), (0.78, 0.78, 0.32), mat_idx=MAT_IRON_DARK, bevel=0.02, base_mat=sm)
            add_box(bm_timber, (px, py, 0.78), (0.84, 0.84, 0.10), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
            # Chamfered dark-walnut post shaft + mid bronze ring
            add_box(bm_timber, (px, py, ph * 0.5), (0.56, 0.56, ph), mat_idx=MAT_WALNUT_DARK, bevel=0.03, base_mat=sm)
            add_box(bm_timber, (px, py, ph * 0.48), (0.66, 0.66, 0.14), mat_idx=MAT_IRON_DARK, base_mat=sm)
            # Upper iron capital collar
            add_box(bm_timber, (px, py, ph - 0.52), (0.76, 0.76, 0.26), mat_idx=MAT_IRON_DARK, base_mat=sm)
            add_box(bm_timber, (px, py, ph - 0.36), (0.80, 0.80, 0.08), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
            # Pointed bronze Gothic spire finial atop front & rear corner posts
            add_tapered_box(bm_timber, (px, py, ph + 0.18), (0.48, 0.48), (0.06, 0.06), 0.95, mat_idx=MAT_BRONZE_GOLD, base_mat=sm)

        # Ornate double-tier Gothic wrought-iron knee-braces supporting front lintel
        add_box(bm_timber, (sx * (hw - 1.38), front_y, front_h - 1.05), (2.05, 0.26, 0.24),
                mat_idx=MAT_IRON_DARK, rot_euler=(0.0, sx * math.radians(42), 0.0), base_mat=sm)
        add_box(bm_timber, (sx * (hw - 1.05), front_y, front_h - 0.72), (1.15, 0.16, 0.12),
                mat_idx=MAT_BRONZE_GOLD, rot_euler=(0.0, sx * math.radians(42), 0.0), base_mat=sm)
        # Side roof rafter beam connecting front post to taller rear post
        dx_y = back_y - front_y
        dz_h = back_h - front_h
        r_len = math.hypot(dx_y, dz_h)
        r_ang = math.atan2(dz_h, dx_y)
        add_box(bm_timber, (px, (front_y + back_y) * 0.5, (front_h + back_h) * 0.5),
                (0.46, r_len + 1.5, 0.44), mat_idx=MAT_WALNUT_DARK, rot_euler=(r_ang, 0.0, 0.0), base_mat=sm)
        # Side upper railing beam tying front to rear at waist height (outside worker lane!)
        add_box(bm_timber, (px, (front_y + back_y) * 0.5, 3.05), (0.28, (back_y - front_y) - 0.4, 0.28),
                mat_idx=MAT_WALNUT_DARK, base_mat=sm)

    # Front & rear horizontal carved timber header beams
    add_box(bm_timber, (0.0, front_y, front_h - 0.15), (width - 0.1, 0.50, 0.54), mat_idx=MAT_WALNUT_DARK, bevel=0.03, base_mat=sm)
    add_box(bm_timber, (0.0, back_y,  back_h - 0.15),  (width - 0.1, 0.50, 0.54), mat_idx=MAT_WALNUT_DARK, bevel=0.03, base_mat=sm)
    # Central bronze crest plaque + iron fillet under front header
    add_box(bm_timber, (0.0, front_y, front_h - 0.48), (width - 1.4, 0.18, 0.12), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
    add_box(bm_timber, (0.0, front_y - 0.26, front_h - 0.16), (1.35, 0.12, 0.62), mat_idx=MAT_IRON_DARK, bevel=0.02, base_mat=sm)
    add_box(bm_timber, (0.0, front_y - 0.30, front_h - 0.16), (0.58, 0.10, 0.58), mat_idx=MAT_BRONZE_GOLD, rot_euler=(0, math.radians(45), 0), base_mat=sm)

    # 1B. Rear Merchant Display Shelving Unit flush against the rear posts (local_y = back_y - 0.15, cleanly behind worker lane!)
    sh_y = back_y - 0.16
    sh_w = width - 1.85
    # Wooden back-board wainscoting & 3 display shelves
    add_box(bm_timber, (0.0, back_y + 0.10, 3.45), (sh_w + 0.30, 0.18, 6.20), mat_idx=MAT_WALNUT_DARK, base_mat=sm)
    add_box(bm_timber, (0.0, back_y + 0.02, 6.62), (sh_w + 0.55, 0.46, 0.24), mat_idx=MAT_WALNUT_LIGHT, bevel=0.02, base_mat=sm)
    add_box(bm_timber, (0.0, back_y - 0.20, 6.62), (sh_w + 0.55, 0.10, 0.14), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
    for sz_s in (2.35, 4.05, 5.55):
        add_box(bm_timber, (0.0, sh_y - 0.22, sz_s), (sh_w, 0.68, 0.16), mat_idx=MAT_WALNUT_LIGHT, bevel=0.02, base_mat=sm)
        add_box(bm_timber, (0.0, sh_y - 0.56, sz_s), (sh_w, 0.08, 0.10), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
    # 2 interior vertical shelf dividers
    for dx_div in (-sh_w * 0.18, sh_w * 0.18):
        add_box(bm_timber, (dx_div, sh_y - 0.18, 4.45), (0.16, 0.58, 4.30), mat_idx=MAT_WALNUT_DARK, base_mat=sm)

    # 2. Carved Dark-Walnut & Brass-Bound Merchant Display Counter (aligned to CounterCollider; worker stands behind at local_y = +1.55)
    cy_cnt = -1.15
    cw = width - 1.25
    add_box(bm_timber, (0.0, cy_cnt, 0.24), (cw + 0.38, 2.38, 0.48), mat_idx=MAT_IRON_DARK, bevel=0.03, base_mat=sm)
    add_box(bm_timber, (0.0, cy_cnt, 1.65), (cw, 2.05, 2.46), mat_idx=MAT_WALNUT_DARK, bevel=0.03, base_mat=sm)
    # Overhanging polished walnut countertop slab with antique-bronze corner caps & edge trim
    add_box(bm_timber, (0.0, cy_cnt - 0.06, 3.04), (cw + 0.52, 2.52, 0.26), mat_idx=MAT_WALNUT_LIGHT, bevel=0.04, base_mat=sm)
    add_box(bm_timber, (0.0, cy_cnt - 1.32, 3.04), (cw + 0.56, 0.12, 0.16), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
    # 3 Carved Recessed Gothic Front Counter Panels with brass diamond bosses & velvet runner drape
    n_panels = 3
    pw = (cw - 0.9) / n_panels
    for p in range(n_panels):
        px = -cw * 0.5 + 0.45 + (p + 0.5) * pw
        add_box(bm_timber, (px, cy_cnt - 1.05, 1.68), (pw - 0.30, 0.16, 1.80), mat_idx=MAT_WALNUT_LIGHT, bevel=0.03, base_mat=sm)
        add_box(bm_timber, (px, cy_cnt - 1.13, 1.68), (pw - 0.62, 0.10, 1.44), mat_idx=MAT_WALNUT_DARK, bevel=0.02, base_mat=sm)
        add_box(bm_timber, (px, cy_cnt - 1.17, 1.68), (0.36, 0.12, 0.36), mat_idx=MAT_BRONZE_GOLD, rot_euler=(0, math.radians(45), 0), base_mat=sm)
    # Draped royal velvet table runner hanging down center of counter front!
    add_box(bm_awnings, (0.0, cy_cnt - 0.06, 3.19), (1.75, 2.56, 0.06), mat_idx=awning_mat, base_mat=sm)
    add_box(bm_awnings, (0.0, cy_cnt - 1.35, 2.40), (1.75, 0.08, 1.60), mat_idx=awning_mat, base_mat=sm)
    add_box(bm_awnings, (0.0, cy_cnt - 1.37, 1.64), (1.78, 0.10, 0.12), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)

    # 3. Draped Scalloped Royal Velvet Canopy Awning with Gold Embroidered Seams, Side Tieback Curtains & Valance
    dx_y = back_y - front_y
    dz_h = back_h - front_h
    roof_len = math.hypot(dx_y, dz_h) + 2.1
    roof_ang = math.atan2(dz_h, dx_y)
    segs_s = 6
    aw_w = width + 0.85
    for i in range(segs_s):
        t0, t1 = i / segs_s, (i + 1) / segs_s
        tm = (t0 + t1) * 0.5
        sag = -0.24 * math.sin(tm * math.pi)
        sy = (front_y - 0.90) + tm * (dx_y + 1.65)
        sz = (front_h - 0.02) + tm * (dz_h + 0.45) + sag + 0.32
        seg_l = (roof_len / segs_s) + 0.08
        add_box(bm_awnings, (0.0, sy, sz), (aw_w, seg_l, 0.24),
                mat_idx=awning_mat, rot_euler=(roof_ang, 0.0, 0.0), base_mat=sm)
        # Antique-gold embroidered seam bands following the exact fabric sag curve from eave to ridge!
        for gx in (-aw_w * 0.5 + 0.18, -aw_w * 0.18, aw_w * 0.18, aw_w * 0.5 - 0.18):
            thick = 0.28 if abs(gx) > aw_w * 0.4 else 0.16
            add_box(bm_awnings, (gx, sy, sz + 0.05), (thick, seg_l + 0.02, 0.22),
                    mat_idx=MAT_BRONZE_GOLD, rot_euler=(roof_ang, 0.0, 0.0), base_mat=sm)
    # Scalloped hanging velvet front valance with antique-gold scalloped edge hem & medallions
    n_scallops = 7
    sc_w = aw_w / n_scallops
    val_y = front_y - 0.92
    val_top_z = front_h + 0.04
    for k in range(n_scallops):
        sc_x = -aw_w * 0.5 + (k + 0.5) * sc_w
        hw_s = sc_w * 0.49
        tab = [
            (sc_x - hw_s, val_top_z),
            (sc_x + hw_s, val_top_z),
            (sc_x + hw_s * 0.88, val_top_z - 0.78),
            (sc_x + hw_s * 0.45, val_top_z - 1.12),
            (sc_x,               val_top_z - 1.24),
            (sc_x - hw_s * 0.45, val_top_z - 1.12),
            (sc_x - hw_s * 0.88, val_top_z - 0.78),
        ]
        add_prism_xz(bm_awnings, tab, val_y - 0.09, val_y + 0.09, mat_idx=awning_mat, base_mat=sm)
        # Gold trim tassel bar + drop bead at tip of each scallop
        add_box(bm_awnings, (sc_x, val_y - 0.05, val_top_z - 1.16), (sc_w * 0.68, 0.16, 0.14), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        add_cylinder(bm_awnings, (sc_x, val_y - 0.06, val_top_z - 1.34), 0.08, 0.04, 0.22, segs=6, mat_idx=MAT_GOLD_COINS, base_mat=sm)

    # Draped Velvet Corner Curtains tied back to both front posts with gold sashes!
    for sx in (-1, 1):
        cx = sx * (hw - 0.76)
        add_tapered_box(bm_awnings, (cx, front_y - 0.14, 4.35), (0.52, 0.44), (1.08, 0.52), front_h - 4.75, mat_idx=awning_mat, base_mat=sm)
        add_tapered_box(bm_awnings, (cx, front_y - 0.14, 2.85), (0.84, 0.46), (0.50, 0.44), 1.50, mat_idx=awning_mat, base_mat=sm)
        # Gold tieback cord sash around curtain waist
        add_box(bm_awnings, (cx, front_y - 0.14, 4.35), (0.62, 0.54, 0.20), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)

    # 4. BESPOKE FANTASY RPG WARES PER STALL (Countertop Z = 3.22 + Rear Shelves!)
    top_z = 3.22
    if stall_idx == 0:
        # === LEFT STALL (Crimson — Royal Apothecary & Alchemy) ===
        # Left counter: 2-tier dark walnut potion rack with 5 glowing elixir flasks
        rk_x = -cw * 0.28
        add_box(bm_wares, (rk_x, cy_cnt, top_z + 0.12), (2.65, 0.85, 0.20), mat_idx=MAT_WALNUT_LIGHT, base_mat=sm)
        for rs in (-1, 1):
            add_box(bm_wares, (rk_x + rs * 1.20, cy_cnt, top_z + 0.78), (0.16, 0.64, 1.28), mat_idx=MAT_WALNUT_DARK, base_mat=sm)
        add_box(bm_wares, (rk_x, cy_cnt, top_z + 1.36), (2.60, 0.48, 0.14), mat_idx=MAT_WALNUT_LIGHT, base_mat=sm)
        for b_i in range(5):
            bx = rk_x - 0.92 + b_i * 0.46
            add_cylinder(bm_glow,  (bx, cy_cnt, top_z + 0.52), 0.17, 0.13, 0.56, segs=8, mat_idx=0, base_mat=sm)
            add_cylinder(bm_wares, (bx, cy_cnt, top_z + 0.90), 0.06, 0.08, 0.22, segs=6, mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        # Center counter: Antique brass Apothecary Balance Scale
        add_cylinder(bm_wares, (0.0, cy_cnt, top_z + 0.08), 0.42, 0.34, 0.16, segs=10, mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        add_cylinder(bm_wares, (0.0, cy_cnt, top_z + 0.88), 0.07, 0.05, 1.55, segs=8,  mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        add_box(bm_wares,      (0.0, cy_cnt, top_z + 1.55), (1.45, 0.08, 0.08), mat_idx=MAT_BRONZE_GOLD, rot_euler=(0, math.radians(6), 0), base_mat=sm)
        for ps, dz_p in ((-0.65, -0.07), (0.65, 0.07)):
            add_cylinder(bm_wares, (ps, cy_cnt, top_z + 1.15 + dz_p), 0.02, 0.02, 0.75, segs=6, mat_idx=MAT_IRON_DARK, base_mat=sm)
            add_cylinder(bm_wares, (ps, cy_cnt, top_z + 0.76 + dz_p), 0.28, 0.34, 0.10, segs=10, mat_idx=MAT_GOLD_COINS, base_mat=sm)
        # Right counter: Terracotta mortar & pestle, glowing alembic flask, rolled parchment recipes
        add_cylinder(bm_wares, (cw * 0.24, cy_cnt - 0.12, top_z + 0.28), 0.30, 0.44, 0.56, segs=10, mat_idx=MAT_TERRACOTTA, base_mat=sm)
        add_cylinder(bm_wares, (cw * 0.26, cy_cnt - 0.10, top_z + 0.62), 0.08, 0.12, 0.62, segs=8, mat_idx=MAT_WALNUT_LIGHT, rot_euler=(0.3, 0.4, 0), base_mat=sm)
        add_cylinder(bm_glow,  (cw * 0.38, cy_cnt + 0.12, top_z + 0.42), 0.32, 0.14, 0.78, segs=10, mat_idx=0, base_mat=sm)
        add_cylinder(bm_wares, (cw * 0.38, cy_cnt + 0.12, top_z + 0.92), 0.09, 0.11, 0.26, segs=8, mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        # Rear shelves: rows of apothecary jars & glowing elixir vials
        for sz_s in (4.15, 5.65):
            for j in range(7):
                jx = -sh_w * 0.40 + j * (sh_w * 0.80 / 6.0)
                if j % 2 == 0:
                    add_cylinder(bm_glow, (jx, sh_y - 0.20, sz_s + 0.35), 0.18, 0.14, 0.55, segs=8, mat_idx=0, base_mat=sm)
                else:
                    add_cylinder(bm_wares, (jx, sh_y - 0.20, sz_s + 0.42), 0.24, 0.28, 0.68, segs=8, mat_idx=MAT_TERRACOTTA, base_mat=sm)

    elif stall_idx == 1:
        # === CENTER STALL (Royal Indigo — Guild Vault, Grimoires & Relics) ===
        # Right counter: Open Gilded Royal Treasury Chest overflowing with gold coins
        ch_x = cw * 0.30
        add_box(bm_wares, (ch_x, cy_cnt, top_z + 0.46), (1.95, 1.25, 0.92), mat_idx=MAT_WALNUT_DARK, bevel=0.03, base_mat=sm)
        add_box(bm_wares, (ch_x, cy_cnt, top_z + 0.46), (2.02, 1.32, 0.20), mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        add_box(bm_wares, (ch_x, cy_cnt + 0.62, top_z + 1.24), (1.98, 0.22, 0.98), mat_idx=MAT_WALNUT_DARK, rot_euler=(math.radians(-22), 0, 0), base_mat=sm)
        add_tapered_box(bm_wares, (ch_x, cy_cnt - 0.04, top_z + 0.82), (1.58, 0.96), (1.02, 0.58), 0.42, mat_idx=MAT_GOLD_COINS, base_mat=sm)
        # Center counter: Carved walnut Grimoire Lectern with Open Illuminated Tome + Glowing Arcane Orb
        add_box(bm_wares, (-0.35, cy_cnt - 0.05, top_z + 0.24), (1.45, 1.05, 0.48), mat_idx=MAT_WALNUT_DARK, rot_euler=(math.radians(22), 0, 0), base_mat=sm)
        add_box(bm_wares, (-0.35, cy_cnt - 0.08, top_z + 0.50), (1.35, 0.92, 0.14), mat_idx=MAT_PARCHMENT, rot_euler=(math.radians(22), 0, 0), base_mat=sm)
        add_cylinder(bm_wares, (1.10, cy_cnt + 0.10, top_z + 0.22), 0.36, 0.24, 0.44, segs=8, mat_idx=MAT_BRONZE_GOLD, base_mat=sm)
        add_cylinder(bm_glow,  (1.10, cy_cnt + 0.10, top_z + 0.72), 0.34, 0.34, 0.62, segs=10, mat_idx=0, base_mat=sm)
        # Left counter: Stacked leather guild tomes, wax-sealed parchment scrolls, golden chalice
        for bi, (bx, bz, ang, m_b) in enumerate(((-cw * 0.32, 0.14, 12, MAT_VELVET_CRIM), (-cw * 0.31, 0.38, -8, MAT_VELVET_INDIGO), (-cw * 0.32, 0.60, 5, MAT_WALNUT_LIGHT))):
            add_box(bm_wares, (bx, cy_cnt, top_z + bz), (1.05, 0.80, 0.22), mat_idx=m_b, rot_euler=(0, 0, math.radians(ang)), base_mat=sm)
        for sx, sy_o, rot_z in ((-cw * 0.16, -0.25, 22), (-cw * 0.13, 0.15, -15)):
            add_cylinder(bm_wares, (sx, cy_cnt + sy_o, top_z + 0.15), 0.15, 0.15, 1.25, segs=8,
                         mat_idx=MAT_PARCHMENT, rot_euler=(0.0, math.radians(90), math.radians(rot_z)), base_mat=sm)
            add_cylinder(bm_wares, (sx, cy_cnt + sy_o, top_z + 0.15), 0.17, 0.17, 0.16, segs=8,
                         mat_idx=MAT_VELVET_CRIM, rot_euler=(0.0, math.radians(90), math.radians(rot_z)), base_mat=sm)
        # Golden Guild Chalice
        add_cylinder(bm_wares, (-cw * 0.20, cy_cnt + 0.42, top_z + 0.22), 0.22, 0.08, 0.44, segs=10, mat_idx=MAT_GOLD_COINS, base_mat=sm)
        add_cylinder(bm_wares, (-cw * 0.20, cy_cnt + 0.42, top_z + 0.62), 0.10, 0.30, 0.42, segs=10, mat_idx=MAT_GOLD_COINS, base_mat=sm)
        # Rear shelves: neat rows of upright leather guild ledgers & golden relic chests
        for sz_s in (4.15, 5.65):
            for b_i in range(9):
                bx = -sh_w * 0.42 + b_i * (sh_w * 0.84 / 8.0)
                bm_m = (MAT_VELVET_CRIM, MAT_VELVET_INDIGO, MAT_WALNUT_LIGHT, MAT_GOLD_COINS)[b_i % 4]
                add_box(bm_wares, (bx, sh_y - 0.18, sz_s + 0.44), (0.34, 0.52, 0.78), mat_idx=bm_m, base_mat=sm)

    else:
        # === RIGHT STALL (Royal Emerald — Adventurer's Armory, Gems & Provisions) ===
        # Left counter: Velvet-lined Crystal & Mana Gem Display Tray with glowing shards
        tx = -cw * 0.28
        add_box(bm_wares, (tx, cy_cnt - 0.05, top_z + 0.16), (2.25, 1.35, 0.24), mat_idx=MAT_WALNUT_DARK, rot_euler=(math.radians(16), 0, 0), base_mat=sm)
        add_box(bm_wares, (tx, cy_cnt - 0.05, top_z + 0.28), (2.05, 1.15, 0.08), mat_idx=MAT_VELVET_EMER, rot_euler=(math.radians(16), 0, 0), base_mat=sm)
        for gx, gh in ((-0.65, 0.62), (-0.18, 0.82), (0.28, 0.58), (0.68, 0.72)):
            add_tapered_box(bm_glow, (tx + gx, cy_cnt - 0.04, top_z + 0.28), (0.26, 0.26), (0.04, 0.04), gh, mat_idx=0, base_mat=sm)
        # Center counter: Forged-iron & bronze Guild Buckler Shield propped on stand + Upright Dagger Stand
        add_cylinder(bm_wares, (0.05, cy_cnt + 0.05, top_z + 0.72), 0.72, 0.72, 0.16, segs=12,
                     mat_idx=MAT_IRON_DARK, rot_euler=(math.radians(74), 0, math.radians(-10)), base_mat=sm)
        add_cylinder(bm_wares, (0.05, cy_cnt - 0.04, top_z + 0.72), 0.24, 0.10, 0.18, segs=10,
                     mat_idx=MAT_BRONZE_GOLD, rot_euler=(math.radians(74), 0, math.radians(-10)), base_mat=sm)
        # Right counter: Iron-bound Adventurer's Supply Box + Twin Broadsword/Dagger Rack
        add_box(bm_wares, (cw * 0.28, cy_cnt, top_z + 0.42), (1.75, 1.10, 0.84), mat_idx=MAT_WALNUT_LIGHT, bevel=0.03, base_mat=sm)
        add_box(bm_wares, (cw * 0.28, cy_cnt, top_z + 0.42), (1.82, 1.16, 0.18), mat_idx=MAT_IRON_DARK, base_mat=sm)
        add_box(bm_wares, (cw * 0.28, cy_cnt, top_z + 0.90), (0.55, 0.42, 0.22), mat_idx=MAT_GOLD_COINS, base_mat=sm)
        # Rear shelves: helmets, supply boxes & rolled guild banners
        for sz_s in (4.15, 5.65):
            for rx_i in range(5):
                rx_p = -sh_w * 0.36 + rx_i * (sh_w * 0.72 / 4.0)
                add_box(bm_wares, (rx_p, sh_y - 0.18, sz_s + 0.38), (0.95, 0.56, 0.64),
                        mat_idx=MAT_WALNUT_LIGHT if rx_i % 2 == 0 else MAT_IRON_DARK, base_mat=sm)

        # Front angled supply crates right in front of the Right stall (matches ClutterCollider_RightFruitCrates!)
        for fx, m_fill in ((-2.25, MAT_GOLD_COINS), (-0.45, MAT_TERRACOTTA)):
            cm = sm @ Matrix.Translation((fx, -2.85, 0.68)) @ Matrix.Rotation(math.radians(-14), 4, "X")
            add_box(bm_wares, (0, 0, 0), (1.55, 1.35, 1.15), mat_idx=MAT_WALNUT_LIGHT, bevel=0.03, base_mat=cm)
            add_box(bm_wares, (0, 0, 0), (1.60, 1.40, 0.18), mat_idx=MAT_IRON_DARK, base_mat=cm)
            add_tapered_box(bm_wares, (0, 0, 0.42), (1.30, 1.10), (0.95, 0.80), 0.36, mat_idx=m_fill, base_mat=cm)


def build_clutter_clusters(bm_timber, bm_wares):
    """Iron-banded oak barrels, sturdy merchant crates, amphorae, seamless sign arm & lantern hanging chains."""
    def add_barrel(pos_rbx, scale=1.0):
        c = r2b_pos(*pos_rbx)
        add_cylinder(bm_wares, c + Vector((0, 0, 0.65 * scale)), 0.72 * scale, 0.88 * scale, 1.30 * scale, segs=10, mat_idx=MAT_WALNUT_DARK)
        add_cylinder(bm_wares, c + Vector((0, 0, 1.85 * scale)), 0.88 * scale, 0.72 * scale, 1.10 * scale, segs=10, mat_idx=MAT_WALNUT_DARK)
        for hz in (0.45, 1.25, 2.05):
            add_cylinder(bm_wares, c + Vector((0, 0, hz * scale)), 0.89 * scale, 0.89 * scale, 0.14 * scale, segs=10, mat_idx=MAT_IRON_DARK)

    def add_crate(pos_rbx, sz, yaw_deg=0.0):
        c = r2b_pos(*pos_rbx)
        m = Matrix.Translation(c + Vector((0, 0, sz[2] * 0.5))) @ Matrix.Rotation(math.radians(yaw_deg), 4, "Z")
        add_box(bm_wares, (0, 0, 0), sz, mat_idx=MAT_WALNUT_LIGHT, bevel=0.03, base_mat=m)
        add_box(bm_wares, (0, 0, 0), (sz[0] + 0.06, sz[1] + 0.06, 0.22), mat_idx=MAT_IRON_DARK, base_mat=m)

    def add_amphora(pos_rbx, sc=1.0):
        c = r2b_pos(*pos_rbx)
        add_cylinder(bm_wares, c + Vector((0, 0, 0.52 * sc)), 0.42 * sc, 0.62 * sc, 1.05 * sc, segs=10, mat_idx=MAT_TERRACOTTA)
        add_cylinder(bm_wares, c + Vector((0, 0, 1.22 * sc)), 0.62 * sc, 0.26 * sc, 0.42 * sc, segs=10, mat_idx=MAT_TERRACOTTA)
        add_cylinder(bm_wares, c + Vector((0, 0, 1.50 * sc)), 0.26 * sc, 0.34 * sc, 0.22 * sc, segs=10, mat_idx=MAT_TERRACOTTA)

    # Left flank cluster (matches ClutterCollider_Left around (-15.8, 0, -1.2))
    add_barrel((-16.3, 0, -2.6), 1.0)
    add_barrel((-15.0, 0, -3.4), 0.92)
    add_crate((-15.9, 0, 0.1), (2.2, 2.0, 1.75), 14.0)
    add_amphora((-14.6, 0, 1.4), 0.95)
    add_amphora((-15.8, 0, 2.0), 0.80)

    # Center spice amphora & crate (matches ClutterCollider_CenterSack / CenterCrate)
    add_amphora((-3.1, 0, -4.2), 1.05)
    add_crate((5.2, 0, -4.3), (2.1, 1.6, 1.55), -12.0)

    # Right flank cluster (matches ClutterCollider_Right around (13.5, 0, 3.0))
    add_barrel((14.4, 0, 2.2), 1.02)
    add_barrel((13.0, 0, 3.4), 0.96)
    add_crate((11.6, 0, 4.4), (2.3, 1.8, 1.65), -24.0)

    # Seamless wrought-iron hanging sign arm bolted straight onto Left stall front-left post!
    # Left front-left post top is at Blender (-14.77, -0.11, 8.20); SIGN_RBX_POS top bar is at (-16.98, +0.02, 8.85).
    sx, sy, sz = SIGN_RBX_POS
    bar_z = sy + 1.24  # 8.85
    # Tall iron mounting stanchion clamped onto Left front-left post up to bar_z
    add_box(bm_timber, (-14.77, -0.05, 8.45), (0.34, 0.34, 1.25), mat_idx=MAT_IRON_DARK)
    # Horizontal cantilevered wrought-iron sign arm spanning cleanly from post (-14.65) out past sign (-18.35)
    add_box(bm_timber, (-16.50, 0.02, bar_z + 0.08), (3.70, 0.20, 0.20), mat_idx=MAT_IRON_DARK)
    add_tapered_box(bm_timber, (-18.42, 0.02, bar_z + 0.08), (0.24, 0.24), (0.04, 0.04), 0.36, mat_idx=MAT_BRONZE_GOLD)
    # Diagonal wrought-iron brace strut anchoring arm cleanly back down into the front-left post
    add_box(bm_timber, (-15.55, -0.02, bar_z - 0.65), (1.85, 0.15, 0.15), mat_idx=MAT_IRON_DARK, rot_euler=(0, math.radians(38), 0))

    # Seamless wrought-iron hanging chains & ceiling hooks directly above Lantern_Housing_1..3 so ZERO lanterns float!
    for i, (lx, ly, lz) in enumerate(LANTERN_RBX_POSITIONS):
        top_ring_b = r2b_pos(lx, ly + 0.55, lz)
        beam_z = 8.45 if i == 1 else 8.05
        chain_h = max(0.35, beam_z - top_ring_b.z)
        add_cylinder(bm_timber, top_ring_b + Vector((0, 0, chain_h * 0.5)), 0.06, 0.06, chain_h, segs=6, mat_idx=MAT_IRON_DARK)
        add_box(bm_timber, top_ring_b + Vector((0, 0, chain_h)), (0.32, 0.32, 0.18), mat_idx=MAT_BRONZE_GOLD)


# =============================================================================
# 4. SEPARATE ANIMATED HANGING SIGN & 3 SWINGING GOTHIC LANTERNS (TOP PIVOTS!)
# =============================================================================
def build_hanging_sign(mats):
    """
    Origin placed directly on the TOP hanger bar: SIGN_RBX_POS + (0, +1.24, 0) in Roblox!
    So FacilityWorkerController's CFrame.Angles(rx, 0, 0) swings the sign cleanly from its top rings!
    """
    bm = bmesh.new()
    # Local Z runs downward from 0 (hanger bar) to -2.5 (pointed crest tip)
    # 2 hanging iron chain links at top
    for sx in (-0.85, 0.85):
        add_box(bm, (sx, 0.0, -0.22), (0.14, 0.14, 0.44), mat_idx=MAT_IRON_DARK)
    # Ornate Gothic shield/crest carved walnut board with antique bronze border
    board_outer = [(-1.28, -0.42), (1.28, -0.42), (1.28, -2.02), (0.0, -2.62), (-1.28, -2.02)]
    add_prism_xz(bm, board_outer, -0.14, 0.14, mat_idx=MAT_BRONZE_GOLD)
    board_inner = [(-1.08, -0.58), (1.08, -0.58), (1.08, -1.92), (0.0, -2.40), (-1.08, -1.92)]
    add_prism_xz(bm, board_inner, -0.18, 0.18, mat_idx=MAT_WALNUT_DARK)
    # Raised antique-gold guild coin/crown emblem on both sides
    for fy in (-0.21, 0.21):
        add_cylinder(bm, (0.0, fy, -1.35), 0.52, 0.52, 0.06, segs=12, mat_idx=MAT_BRONZE_GOLD, rot_euler=(math.radians(90), 0, 0))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(SIGN_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(SIGN_NAME, mesh)
    # Place origin at top hinge bar
    obj.location = r2b_pos(SIGN_RBX_POS[0], SIGN_RBX_POS[1] + 1.24, SIGN_RBX_POS[2])
    bpy.context.collection.objects.link(obj)
    attach_ten_mats(obj, mats)
    return obj


def build_hanging_lantern(idx: int, rbx_pos, mats):
    """
    Origin placed at top hanging ring: rbx_pos + (0, +0.55, 0) in Roblox!
    So FacilityWorkerController gently sways Lantern_Housing_1..3 from their top rings!
    """
    name = f"Lantern_Housing_{idx}"
    bm = bmesh.new()
    # Top iron hanging rod + gothic peaked lantern hood
    add_cylinder(bm, (0, 0, -0.14), 0.05, 0.05, 0.28, segs=6, mat_idx=MAT_IRON_DARK)
    add_tapered_box(bm, (0, 0, -0.52), (0.76, 0.76), (0.16, 0.16), 0.30, mat_idx=MAT_IRON_DARK)
    # 4 slender iron corner cage ribs
    for sx in (-1, 1):
        for sy in (-1, 1):
            add_box(bm, (sx * 0.28, sy * 0.28, -0.82), (0.07, 0.07, 0.62), mat_idx=MAT_IRON_DARK)
    # Bottom lantern base plate + bronze finial
    add_box(bm, (0, 0, -1.16), (0.64, 0.64, 0.12), mat_idx=MAT_IRON_DARK)
    add_tapered_box(bm, (0, 0, -1.38), (0.10, 0.10), (0.36, 0.36), 0.20, mat_idx=MAT_BRONZE_GOLD)
    # Warm golden inner glass core (uses gold_coins bright warm slot)
    add_box(bm, (0, 0, -0.82), (0.44, 0.44, 0.54), mat_idx=MAT_GOLD_COINS)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = r2b_pos(rbx_pos[0], rbx_pos[1] + 0.55, rbx_pos[2])
    bpy.context.collection.objects.link(obj)
    attach_ten_mats(obj, mats)
    return obj


# =============================================================================
# 5. UV PACKING, FAST CYCLES PBR BAKER & SINGLE FBX EXPORT
# =============================================================================
def pack_shared_uvs(objs, margin=0.006):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin, scale_to_bounds=False)
    bpy.ops.uv.select_all(action="SELECT")
    try:
        bpy.ops.uv.pack_islands(rotate=True, margin=margin * 0.5)
    except Exception:
        pass
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_pbr_atlas_fast(objs, atlas_name: str, size: int, out_dir: str, color_samples: int = 8):
    os.makedirs(out_dir, exist_ok=True)
    scene = bpy.context.scene
    prev_engine = scene.render.engine
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = False

    def new_img(img_name, non_color=False):
        old = bpy.data.images.get(img_name)
        if old:
            bpy.data.images.remove(old)
        im = bpy.data.images.new(img_name, size, size, alpha=False, float_buffer=False)
        if non_color:
            im.colorspace_settings.name = "Non-Color"
        return im

    img_col   = new_img(atlas_name + "_Color", False)
    img_norm  = new_img(atlas_name + "_Normal", True)
    img_rough = new_img(atlas_name + "_Roughness", True)
    img_metal = new_img(atlas_name + "_Metalness", True)
    img_norm.pixels[:] = np.tile(np.array([0.5, 0.5, 1.0, 1.0], dtype=np.float32), size * size)

    unique_mats = list({m for o in objs for m in o.data.materials if m and m.use_nodes})

    def set_target(img):
        added = []
        for m in unique_mats:
            nt = m.node_tree
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            nt.nodes.active = tex
            added.append((nt, tex))
        return added

    def clear_nodes(added):
        for nt, n in added:
            nt.nodes.remove(n)

    def select_objs():
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]

    def bake_bsdf_input(input_name: str, target_img, samples: int, is_color: bool = True):
        scene.cycles.samples = samples
        saved, temp = [], []
        for m in unique_mats:
            nt = m.node_tree
            out_n = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
            bsdf  = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if not out_n or not bsdf:
                continue
            saved.append((nt, out_n, [l.from_socket for l in out_n.inputs["Surface"].links]))
            em = nt.nodes.new("ShaderNodeEmission")
            inp = bsdf.inputs[input_name]
            if inp.is_linked:
                nt.links.new(inp.links[0].from_socket, em.inputs["Color"])
            else:
                v = inp.default_value
                em.inputs["Color"].default_value = (v[0], v[1], v[2], 1.0) if is_color else (v, v, v, 1.0)
            nt.links.new(em.outputs["Emission"], out_n.inputs["Surface"])
            temp.append((nt, em))

        added = set_target(target_img)
        select_objs()
        bpy.ops.object.bake(type="EMIT", margin=6, use_clear=True)
        clear_nodes(added)
        for nt, out_n, orig in saved:
            for l in list(out_n.inputs["Surface"].links):
                nt.links.remove(l)
            for s in orig:
                nt.links.new(s, out_n.inputs["Surface"])
        clear_nodes(temp)

    bake_bsdf_input("Base Color", img_col,   color_samples, True)
    bake_bsdf_input("Roughness",  img_rough, 1, False)
    bake_bsdf_input("Metallic",   img_metal, 1, False)

    scene.cycles.samples = 1
    added = set_target(img_norm)
    select_objs()
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", margin=6, use_clear=False)
    clear_nodes(added)

    for key, im in (("ColorMap", img_col), ("NormalMap", img_norm), ("RoughnessMap", img_rough), ("MetalnessMap", img_metal)):
        fp = os.path.join(out_dir, f"{atlas_name}_{key}.png")
        im.filepath_raw = fp
        im.file_format = "PNG"
        im.save()
        im.pack()

    pbr = bpy.data.materials.new(f"M_{atlas_name}_PBR")
    pbr.use_nodes = True
    nt = pbr.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    tc = nt.nodes.new("ShaderNodeTexImage"); tc.image = img_col
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = img_norm
    tr = nt.nodes.new("ShaderNodeTexImage"); tr.image = img_rough
    tm = nt.nodes.new("ShaderNodeTexImage"); tm.image = img_metal
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(tm.outputs["Color"], bsdf.inputs["Metallic"])
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(pbr)

    scene.render.engine = prev_engine
    print(f"[Bake] {atlas_name} ({size}px) complete!")


def setup_preview_lighting():
    world = bpy.context.scene.world or bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.14, 0.16, 0.22, 1.0)
        bg.inputs["Strength"].default_value = 0.85
    sun_d = bpy.data.lights.new("KeySun", type="SUN")
    sun_d.energy = 2.6
    sun_d.color = (1.0, 0.94, 0.86)
    sun = bpy.data.objects.new("KeySun", sun_d)
    sun.rotation_euler = (math.radians(48), math.radians(15), math.radians(-32))
    bpy.context.collection.objects.link(sun)


def export_roblox_fbx(root_obj, export_path: str):
    os.makedirs(os.path.dirname(os.path.abspath(export_path)), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    root_obj.select_set(True)
    for ch in root_obj.children_recursive:
        ch.select_set(True)
    bpy.context.view_layer.objects.active = root_obj
    bpy.ops.export_scene.fbx(
        filepath=export_path,
        use_selection=True,
        object_types={"MESH", "EMPTY"},
        use_mesh_modifiers=True,
        mesh_smooth_type="FACE",
        use_subsurf=False,
        path_mode="COPY",
        embed_textures=True,
        axis_forward="Z",
        axis_up="Y",
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_UNITS",
        bake_space_transform=False,
    )
    print("Exported Royal Guild Emporium FBX:", export_path)


def generate_market(clean_scene: bool = True, do_bake: bool = False, export_fbx_path: str = None):
    if clean_scene:
        for obj in list(bpy.data.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        for m in list(bpy.data.meshes):
            bpy.data.meshes.remove(m)
        for mat in list(bpy.data.materials):
            bpy.data.materials.remove(mat)

    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    mats = build_materials()
    root = bpy.data.objects.new(ROOT_NAME, None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 2.5
    bpy.context.collection.objects.link(root)

    bm_timber  = bmesh.new()
    bm_awnings = bmesh.new()
    bm_wares   = bmesh.new()
    bm_glow    = bmesh.new()

    for idx, (_tag, rx, rz, yaw_deg, w, d, aw_mat) in enumerate(STALL_SPECS):
        sm = stall_matrix(rx, rz, yaw_deg)
        build_stall(bm_timber, bm_awnings, bm_wares, bm_glow, sm, w, d, aw_mat, idx)

    build_clutter_clusters(bm_timber, bm_wares)

    def finish(bm, name, ten_mats=True):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.parent = root
        if ten_mats:
            attach_ten_mats(obj, mats)
        else:
            obj.data.materials.append(mats["amber_glow"])
        return obj

    obj_timber  = finish(bm_timber,  TIMBER_NAME,  True)
    obj_awnings = finish(bm_awnings, AWNINGS_NAME, True)
    obj_wares   = finish(bm_wares,   WARES_NAME,   True)
    obj_glow    = finish(bm_glow,    GLOW_NAME,    False)

    obj_sign = build_hanging_sign(mats)
    obj_sign.parent = root

    lantern_objs = []
    for i, lp in enumerate(LANTERN_RBX_POSITIONS, start=1):
        lo = build_hanging_lantern(i, lp, mats)
        lo.parent = root
        lantern_objs.append(lo)

    arch_objs = [obj_timber, obj_awnings, obj_sign] + lantern_objs
    pack_shared_uvs(arch_objs, margin=0.006)
    pack_shared_uvs([obj_wares], margin=0.008)
    pack_shared_uvs([obj_glow],  margin=0.015)

    if do_bake:
        bake_pbr_atlas_fast(arch_objs,   "Market_Architecture", 2048, OUT_DIR, color_samples=8)
        bake_pbr_atlas_fast([obj_wares], "Market_Wares",        1024, OUT_DIR, color_samples=8)

    if export_fbx_path:
        export_roblox_fbx(root, export_fbx_path)

    setup_preview_lighting()

    all_objs = arch_objs + [obj_wares, obj_glow]
    def tris(o):
        return sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)
    total = sum(tris(o) for o in all_objs)
    print("=" * 74)
    print(f"Option A: Royal Guild Emporium built! TOTAL = {total} tris")
    for o in all_objs:
        print(f"  {o.name:<28}: {tris(o):5d} tris | size {[round(d,2) for d in o.dimensions]}")
    print("=" * 74)
    return root


if __name__ == "__main__":
    generate_market(clean_scene=True, do_bake=False)
