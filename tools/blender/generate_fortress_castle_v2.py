"""
=============================================================================
Infinite Towers: Become a Master! — Option B: Ironclad Bastion Stronghold
Blender 5.x Single-Asset Low-Poly Builder + Fast Cycles PBR Baker + FBX
=============================================================================
Replaces ~2,300 blocky Roblox Parts in WallsBuilder.luau with ONE single,
ultra-lean FBX import (~16k-19k tris total across the entire 160x120 castle):
  - FortressCastle_Root (Empty at 0, 0, 0)
    1. Castle_CurtainWalls_And_Gates  (~8k tris: all 4 walls, buttresses, battlements, ONLY 2 barbican gatehouses)
    2. Castle_CornerTowers            (~7.5k tris: all 4 bastion keep-towers, corner turrets, slate roofs, braziers)
    3. Castle_Banners_And_Iron        (~2.2k tris: crimson-and-gold heraldic banners, raised portcullises, torch sconces)
    4. Castle_Emissive_Glow           (~450 tris: warm amber Gothic tower windows & brazier coal cores -> Roblox Neon)

Strictly 2 Entrances Only (NO 3rd side gate):
  - Front Hub Bridge Gatehouse:   Roblox (X = 0,   Z = -57) -> Blender (X = 0,   Y = +57)
  - Rear Guard Tower Gatehouse:   Roblox (X = +14, Z = +57) -> Blender (X = +14, Y = -57)
  - 4 Corner Bastion Towers:      Roblox (+/-77, +/-57)     -> Blender (+/-77, -/+57)

Coordinate Convention (1 Blender meter = 1 Roblox stud):
  - Blender: X = Roblox X, Y = -Roblox Z, Z = Roblox Y (Up).
  - Exported with axis_forward='Z', axis_up='Y' -> Roblox applies CFrame.Angles(0, math.pi, 0).
=============================================================================
"""

import bpy
import bmesh
import math
import os
import numpy as np
from mathutils import Vector, Matrix, Euler

ROOT_NAME          = "FortressCastle_Root"
WALLS_GATES_NAME   = "Castle_CurtainWalls_And_Gates"
TOWERS_NAME        = "Castle_CornerTowers"
BANNERS_IRON_NAME  = "Castle_Banners_And_Iron"
EMISSIVE_NAME      = "Castle_Emissive_Glow"

OUT_DIR = r"c:\WORK\infinite-tower\assets\models\facilities\fortress_castle_v2"

# Exact Perimeter Constants (matches WallsBuilder.Config 1:1)
HALF_W             = 77.0   # X in [-77, +77] wall centerlines (160 outer width)
HALF_L             = 57.0   # Y in [-57, +57] wall centerlines (120 outer length)
WALL_H             = 22.0
WALL_T             = 6.0
TOWER_HALF         = 9.2    # Corner towers span +-9.2 around (+-77, +-57)

HUB_GATE_X         = 0.0    # On Y = +57 (Roblox Z = -57)
REAR_GATE_X        = 14.0   # On Y = -57 (Roblox Z = +57)
GATE_OPEN_W        = 14.0
GATE_OPEN_H        = 15.0
GATE_BAY_W         = 30.0   # Total barbican gatehouse span along wall

# Material slots on shared PBR atlas meshes
MAT_STONE_DARK     = 0
MAT_STONE_LIGHT    = 1
MAT_IRON_DARK      = 2
MAT_BRONZE_GOLD    = 3
MAT_SLATE_ROOF     = 4
MAT_CRIMSON_CLOTH  = 5


# =============================================================================
# 1. LOW-POLY ARCHITECTURAL BMESH PRIMITIVES (ZERO UNNECESSARY SUBDIVISIONS!)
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


def add_cylinder(bm, center, r1, r2, height, segs=8, mat_idx=0, rot_euler=(0.0, 0.0, 0.0), base_mat=None):
    local = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    mat = (base_mat @ local) if base_mat is not None else local
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=height, matrix=mat)
    verts = ret["verts"]
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return verts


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
# 2. PROCEDURAL PBR MATERIALS (IRONCLAD BASTION CHARCOAL-LIMESTONE + IRON + BRONZE)
# =============================================================================
def build_materials():
    mats = {}

    def make_stone(name, c_dark, c_light, rough_lo=0.72, rough_hi=0.88, metallic=0.06, n_scale=1.6, bump_d=0.10):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = metallic

        tc = nt.nodes.new("ShaderNodeTexCoord")
        # Brick ashlar stone courses + natural weathering noise for crisp low-poly masonry!
        brick = nt.nodes.new("ShaderNodeTexBrick")
        brick.offset = 0.5
        brick.inputs["Scale"].default_value = 0.22
        brick.inputs["Mortar Size"].default_value = 0.025
        brick.inputs["Mortar Smooth"].default_value = 0.15
        brick.inputs["Color1"].default_value = c_light
        brick.inputs["Color2"].default_value = c_dark
        brick.inputs["Mortar"].default_value = (c_dark[0] * 0.45, c_dark[1] * 0.45, c_dark[2] * 0.45, 1.0)
        # Use Object XYZ folded nicely so vertical walls get horizontal ashlar courses!
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        comb = nt.nodes.new("ShaderNodeCombineXYZ")
        add_xy = nt.nodes.new("ShaderNodeMath")
        add_xy.operation = "ADD"
        nt.links.new(tc.outputs["Object"], sep.inputs["Vector"])
        nt.links.new(sep.outputs["X"], add_xy.inputs[0])
        nt.links.new(sep.outputs["Y"], add_xy.inputs[1])
        nt.links.new(add_xy.outputs["Value"], comb.inputs["X"])
        nt.links.new(sep.outputs["Z"], comb.inputs["Y"])
        nt.links.new(comb.outputs["Vector"], brick.inputs["Vector"])

        noise = nt.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = n_scale
        noise.inputs["Detail"].default_value = 8.0
        noise.inputs["Roughness"].default_value = 0.65
        nt.links.new(tc.outputs["Object"], noise.inputs["Vector"])

        mix_c = nt.nodes.new("ShaderNodeMix")
        mix_c.data_type = "RGBA"
        mix_c.blend_type = "MULTIPLY"
        mix_c.inputs["Factor"].default_value = 0.30
        nt.links.new(brick.outputs["Color"], mix_c.inputs["A"])
        nt.links.new(noise.outputs["Color"], mix_c.inputs["B"])

        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 10
        ao.inputs["Distance"].default_value = 3.2
        nt.links.new(mix_c.outputs["Result"], ao.inputs["Color"])

        mix_ao = nt.nodes.new("ShaderNodeMix")
        mix_ao.data_type = "RGBA"
        mix_ao.blend_type = "MULTIPLY"
        mix_ao.inputs["Factor"].default_value = 0.65
        nt.links.new(mix_c.outputs["Result"], mix_ao.inputs["A"])
        nt.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
        nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["To Min"].default_value = rough_lo
        mr.inputs["To Max"].default_value = rough_hi
        nt.links.new(noise.outputs["Fac"], mr.inputs["Value"])
        nt.links.new(mr.outputs["Result"], bsdf.inputs["Roughness"])

        # Combine brick mortar + surface grain into Normal bump
        mix_h = nt.nodes.new("ShaderNodeMix")
        mix_h.data_type = "FLOAT"
        mix_h.inputs["Factor"].default_value = 0.45
        nt.links.new(brick.outputs["Fac"], mix_h.inputs["A"])
        nt.links.new(noise.outputs["Fac"], mix_h.inputs["B"])

        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.50
        bump.inputs["Distance"].default_value = bump_d
        nt.links.new(mix_h.outputs["Result"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return m

    # Warm-charcoal weathered fortress limestone (bridges warm Hub + dark obsidian facilities!)
    mats["stone_dark"] = make_stone(
        "M_BastionStoneDark",
        (0.088, 0.090, 0.098, 1.0),
        (0.165, 0.168, 0.178, 1.0),
        rough_lo=0.76, rough_hi=0.90, metallic=0.04, n_scale=0.65, bump_d=0.10
    )
    mats["stone_light"] = make_stone(
        "M_BastionTrimStone",
        (0.135, 0.138, 0.148, 1.0),
        (0.245, 0.248, 0.258, 1.0),
        rough_lo=0.70, rough_hi=0.84, metallic=0.06, n_scale=0.85, bump_d=0.08
    )
    mats["slate_roof"] = make_stone(
        "M_BastionRoofSlate",
        (0.045, 0.055, 0.072, 1.0),
        (0.105, 0.122, 0.152, 1.0),
        rough_lo=0.58, rough_hi=0.76, metallic=0.18, n_scale=1.1, bump_d=0.07
    )

    def make_metal(name, c_dark, c_light, metallic=0.85, r_lo=0.32, r_hi=0.50):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = metallic
        tc = nt.nodes.new("ShaderNodeTexCoord")
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = 2.4
        n.inputs["Detail"].default_value = 6.0
        nt.links.new(tc.outputs["Object"], n.inputs["Vector"])
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.25
        ramp.color_ramp.elements[0].color = c_dark
        ramp.color_ramp.elements[1].position = 0.78
        ramp.color_ramp.elements[1].color = c_light
        nt.links.new(n.outputs["Fac"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["To Min"].default_value = r_lo
        mr.inputs["To Max"].default_value = r_hi
        nt.links.new(n.outputs["Fac"], mr.inputs["Value"])
        nt.links.new(mr.outputs["Result"], bsdf.inputs["Roughness"])
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return m

    mats["iron_dark"]   = make_metal("M_BastionForgedIron", (0.042, 0.046, 0.055, 1.0), (0.115, 0.124, 0.142, 1.0), 0.78, 0.36, 0.56)
    mats["bronze_gold"] = make_metal("M_BastionBronzeGold", (0.34, 0.23, 0.10, 1.0),    (0.72, 0.54, 0.24, 1.0),    0.86, 0.28, 0.44)
    mats["crimson"]     = make_metal("M_BastionCrimson",    (0.28, 0.035, 0.035, 1.0),  (0.54, 0.075, 0.065, 1.0),  0.04, 0.78, 0.92)

    m_glow = bpy.data.materials.new("M_BastionAmberGlow")
    m_glow.use_nodes = True
    bsdf = m_glow.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (1.0, 0.72, 0.24, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.15
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.65, 0.18, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 5.5
    mats["amber_glow"] = m_glow

    return mats


def attach_six_mats(obj, mats):
    for key in ("stone_dark", "stone_light", "iron_dark", "bronze_gold", "slate_roof", "crimson"):
        obj.data.materials.append(mats[key])


# =============================================================================
# 3. WALL SEGMENT & BARBICAN GATEHOUSE BUILDERS (LOCAL +X ALONG WALL, -Y INWARD)
# =============================================================================
def add_straight_wall_span(bm_walls, bm_props, bm_glow, base_mat: Matrix, span_len: float,
                           with_banners: bool = True, with_torches: bool = True,
                           torch_positions_out: list = None):
    """
    Builds one crisp Ironclad Bastion curtain wall span centered at local (0,0,0),
    running along local X in [-span_len/2, +span_len/2], local -Y = courtyard interior,
    local +Y = exterior cliffside.
    """
    if span_len < 4.0:
        return
    # 1. Sloped Battered Fortress Plinth Base (Z = 0 to 4.2)
    add_tapered_box(bm_walls, (0.0, 0.0, 0.0), (span_len + 0.2, WALL_T + 2.4), (span_len + 0.2, WALL_T + 0.3), 4.2,
                    mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
    # 2. Main Thick Curtain Wall Body (Z = 4.2 to 20.4)
    add_box(bm_walls, (0.0, 0.0, 12.3), (span_len + 0.2, WALL_T, 16.2), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
    # 3. Projecting Corbelled Parapet Cornice Ledge & Wall-Walk Rim (Z = 20.0 to 21.6)
    add_box(bm_walls, (0.0, 0.0, 20.6), (span_len + 0.3, WALL_T + 1.4, 1.35), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
    add_box(bm_walls, (0.0, 0.0, 21.38), (span_len + 0.3, WALL_T + 1.55, 0.26), mat_idx=MAT_IRON_DARK, base_mat=base_mat)

    # 4. Crisp Beveled Crenellations (Merlons on BOTH outer & inner parapet edges)
    merlon_step = 6.4
    n_merlons = max(1, int(round(span_len / merlon_step)))
    actual_step = span_len / n_merlons
    for i in range(n_merlons):
        mx = -span_len * 0.5 + (i + 0.5) * actual_step
        # Outer taller defensive merlon
        add_box(bm_walls, (mx,  WALL_T * 0.5 + 0.05, 22.85), (3.4, 1.25, 2.65), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
        add_box(bm_walls, (mx,  WALL_T * 0.5 + 0.05, 24.30), (3.7, 1.48, 0.32), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
        # Inner lower parapet coping merlon
        add_box(bm_walls, (mx, -WALL_T * 0.5 - 0.05, 22.35), (3.4, 1.05, 1.65), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
        add_box(bm_walls, (mx, -WALL_T * 0.5 - 0.05, 23.30), (3.65, 1.24, 0.26), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)

    # 5. Sturdy Exterior Buttress Piers & Interior Pilaster Bays (every ~22 studs)
    n_bays = max(1, int(round(span_len / 22.0)))
    bay_w = span_len / n_bays
    for b in range(n_bays + 1):
        px = -span_len * 0.5 + b * bay_w
        if abs(px) > span_len * 0.5 - 1.5:
            continue
        # Outer stepped stone buttress
        add_tapered_box(bm_walls, (px, WALL_T * 0.5 + 0.9, 0.0), (2.6, 2.4), (2.0, 1.4), 19.6, mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
        # Inner engaged wall pilaster
        add_box(bm_walls, (px, -WALL_T * 0.5 - 0.45, 11.8), (1.9, 1.1, 16.4), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)

    # 6. Heraldic Crimson-and-Gold Banners & Wrought-Iron Torches centered in each wall bay
    for b in range(n_bays):
        bx = -span_len * 0.5 + (b + 0.5) * bay_w
        if with_banners and bay_w >= 14.0:
            for face_y, face_sign in ((-WALL_T * 0.5 - 0.25, -1.0), (WALL_T * 0.5 + 0.25, 1.0)):
                # Only place outer banners on every other bay to keep poly count lean
                if face_sign > 0 and (b % 2 == 1):
                    continue
                # Top gold crossbar + wall mount
                add_box(bm_props, (bx, face_y, 16.2), (3.2, 0.28, 0.28), mat_idx=MAT_BRONZE_GOLD, base_mat=base_mat)
                # Pointed swallowtail crimson banner cloth
                b_poly = [
                    (bx - 1.35, 16.1), (bx + 1.35, 16.1),
                    (bx + 1.35, 10.6), (bx, 9.2), (bx - 1.35, 10.6),
                ]
                add_prism_xz(bm_props, b_poly, face_y - 0.08, face_y + 0.08, mat_idx=MAT_CRIMSON_CLOTH, base_mat=base_mat)
                # Gold vertical emblem stripe + crest diamond
                add_box(bm_props, (bx, face_y + face_sign * 0.10, 13.0), (0.95, 0.08, 0.95),
                        mat_idx=MAT_BRONZE_GOLD, rot_euler=(0.0, math.radians(45), 0.0), base_mat=base_mat)

        if with_torches and bay_w >= 14.0 and (b % 2 == 0):
            tx = bx + bay_w * 0.34
            ty = -WALL_T * 0.5 - 0.65
            # Wrought-iron sconce bracket + brazier cup
            add_box(bm_props, (tx, ty + 0.35, 11.4), (0.38, 0.75, 1.25), mat_idx=MAT_IRON_DARK, base_mat=base_mat)
            add_cylinder(bm_props, (tx, ty - 0.15, 12.1), 0.26, 0.42, 0.75, segs=6, mat_idx=MAT_IRON_DARK, base_mat=base_mat)
            # Glowing ember bed inside torch cup
            add_cylinder(bm_glow, (tx, ty - 0.15, 12.55), 0.30, 0.18, 0.32, segs=6, mat_idx=0, base_mat=base_mat)
            if torch_positions_out is not None:
                torch_positions_out.append(base_mat @ Vector((tx, ty - 0.15, 12.75)))


def add_barbican_gatehouse(bm_walls, bm_props, bm_glow, base_mat: Matrix,
                           torch_positions_out: list = None):
    """
    Builds ONE imposing Ironclad Bastion Barbican Gatehouse centered at local (0,0,0):
      - Exact clear opening: X in [-7, +7] (14W), Z in [0, 15] (15H) so players walk smoothly through!
      - Twin flanking battlemented gatehouse bastion piers (total span 30W, H = 29.5)
      - Raised wrought-iron portcullis teeth tucked at Z = 12.8..15.2
      - Bronze heraldic crest shield & twin warm gatehouse torches!
    """
    hw_open = GATE_OPEN_W * 0.5  # 7.0
    pier_w = (GATE_BAY_W - GATE_OPEN_W) * 0.5  # 8.0
    pier_cx = hw_open + pier_w * 0.5  # 11.0

    # 1. Twin Projecting Gatehouse Bastion Piers (left & right of 14W opening)
    for s in (-1, 1):
        px = s * pier_cx
        # Battered stone plinth base
        add_tapered_box(bm_walls, (px, 0.0, 0.0), (pier_w + 1.2, WALL_T + 4.8), (pier_w + 0.4, WALL_T + 3.2), 4.2,
                        mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
        # Main gatehouse pier tower shaft (Z = 4.2 to 26.8)
        add_box(bm_walls, (px, 0.0, 15.5), (pier_w, WALL_T + 3.0, 22.6), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
        # Iron reinforcement band + corbelled upper parapet cornice
        add_box(bm_walls, (px, 0.0, 25.8), (pier_w + 1.2, WALL_T + 4.2, 1.4), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
        add_box(bm_walls, (px, 0.0, 26.62), (pier_w + 1.35, WALL_T + 4.35, 0.24), mat_idx=MAT_IRON_DARK, base_mat=base_mat)
        # 4 Corner Merlons atop each gatehouse pier (Z = 26.8 to 29.4)
        for mx in (-pier_w * 0.36, pier_w * 0.36):
            for my in (-(WALL_T * 0.5 + 1.4), (WALL_T * 0.5 + 1.4)):
                add_box(bm_walls, (px + mx, my, 28.0), (2.6, 1.35, 2.4), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
                add_box(bm_walls, (px + mx, my, 29.35), (2.85, 1.55, 0.30), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)

        # Gatehouse Entrance Torches on BOTH courtyard (-Y) and outer (+Y) sides
        for ty_s in (-1, 1):
            tx = s * (hw_open + 1.65)
            ty = ty_s * (WALL_T * 0.5 + 2.05)
            add_box(bm_props, (tx, ty - ty_s * 0.35, 9.6), (0.42, 0.80, 1.35), mat_idx=MAT_IRON_DARK, base_mat=base_mat)
            add_cylinder(bm_props, (tx, ty, 10.4), 0.30, 0.48, 0.80, segs=6, mat_idx=MAT_IRON_DARK, base_mat=base_mat)
            add_cylinder(bm_glow, (tx, ty, 10.9), 0.34, 0.18, 0.36, segs=6, mat_idx=0, base_mat=base_mat)
            if torch_positions_out is not None:
                torch_positions_out.append(base_mat @ Vector((tx, ty, 11.1)))

    # 2. Central Gatehouse Arch Bridge Lintel above opening (Z = 15.0 to 25.0)
    add_box(bm_walls, (0.0, 0.0, 20.0), (GATE_OPEN_W + 0.6, WALL_T + 2.0, 10.0), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
    add_box(bm_walls, (0.0, 0.0, 24.4), (GATE_OPEN_W + 1.2, WALL_T + 3.0, 1.2), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)
    # 3 Center parapet merlons spanning between the twin piers
    for mx in (-4.4, 0.0, 4.4):
        for my in (-(WALL_T * 0.5 + 0.8), (WALL_T * 0.5 + 0.8)):
            add_box(bm_walls, (mx, my, 26.2), (2.7, 1.2, 2.3), mat_idx=MAT_STONE_DARK, base_mat=base_mat)
            add_box(bm_walls, (mx, my, 27.5), (2.95, 1.4, 0.28), mat_idx=MAT_STONE_LIGHT, base_mat=base_mat)

    # 3. Sculpted Curved Medieval Stone Archway Voussoirs framing the 14x15 opening cleanly!
    arch_segs = 8
    spring_z = 9.5
    arch_r = hw_open  # 7.0 -> crown at 9.5 + 7.0 = 16.5 (full 15+ stud clearance at center!)
    for s in (-1, 1):
        for i in range(arch_segs):
            a0 = (i / arch_segs) * math.pi * 0.5
            a1 = ((i + 1) / arch_segs) * math.pi * 0.5
            ix0, iz0 = s * arch_r * math.cos(a0), spring_z + arch_r * math.sin(a0)
            ix1, iz1 = s * arch_r * math.cos(a1), spring_z + arch_r * math.sin(a1)
            ox0, oz0 = s * (arch_r + 1.35) * math.cos(a0), spring_z + (arch_r + 1.35) * math.sin(a0)
            ox1, oz1 = s * (arch_r + 1.35) * math.cos(a1), spring_z + (arch_r + 1.35) * math.sin(a1)
            poly = [(ix0, iz0), (ox0, oz0), (ox1, oz1), (ix1, iz1)]
            if s == -1:
                poly.reverse()
            add_prism_xz(bm_walls, poly, -(WALL_T * 0.5 + 1.45), (WALL_T * 0.5 + 1.45),
                         mat_idx=MAT_STONE_LIGHT if i % 2 == 0 else MAT_STONE_DARK, base_mat=base_mat)

    # 4. Raised Wrought-Iron Portcullis Grate (tucked high at Z = 12.6..15.0 so players walk freely underneath!)
    add_box(bm_props, (0.0, 0.0, 14.5), (GATE_OPEN_W - 0.4, 0.35, 0.42), mat_idx=MAT_IRON_DARK, base_mat=base_mat)
    add_box(bm_props, (0.0, 0.0, 13.4), (GATE_OPEN_W - 0.4, 0.35, 0.36), mat_idx=MAT_IRON_DARK, base_mat=base_mat)
    for i in range(-5, 6):
        px = i * 1.18
        add_box(bm_props, (px, 0.0, 13.8), (0.24, 0.32, 2.4), mat_idx=MAT_IRON_DARK, base_mat=base_mat)
        # Sharp iron portcullis teeth spikes
        add_tapered_box(bm_props, (px, 0.0, 12.1), (0.06, 0.06), (0.28, 0.28), 0.55, mat_idx=MAT_IRON_DARK, base_mat=base_mat)

    # 5. Crimson & Antique-Bronze Heraldic Shield Crest above BOTH faces of Gatehouse
    for face_s in (-1, 1):
        fy = face_s * (WALL_T * 0.5 + 1.25)
        shield = [(-1.8, 22.0), (1.8, 22.0), (1.8, 19.6), (0.0, 17.8), (-1.8, 19.6)]
        add_prism_xz(bm_props, shield, fy - 0.16, fy + 0.16, mat_idx=MAT_BRONZE_GOLD, base_mat=base_mat)
        inner = [(-1.35, 21.6), (1.35, 21.6), (1.35, 19.8), (0.0, 18.4), (-1.35, 19.8)]
        add_prism_xz(bm_props, inner, fy + face_s * 0.04 - 0.14, fy + face_s * 0.04 + 0.14, mat_idx=MAT_CRIMSON_CLOTH, base_mat=base_mat)


# =============================================================================
# 4. 4 IRONCLAD BASTION CORNER KEEP-TOWERS (WITH BARTIZAN TURRETS & BEACONS!)
# =============================================================================
def build_corner_towers(bm_towers, bm_glow, beacon_positions_out: list):
    corners = [
        ( HALF_W,  HALF_L),   # NW (Roblox +77, -57)
        ( HALF_W, -HALF_L),   # NE (Roblox +77, +57)
        (-HALF_W,  HALF_L),   # SW (Roblox -77, -57)
        (-HALF_W, -HALF_L),   # SE (Roblox -77, +57)
    ]

    for cx, cy in corners:
        tm = Matrix.Translation((cx, cy, 0.0))

        # 1. Heavy Sloped Battered Bastion Plinth Base (Z = 0 to 7.0)
        add_tapered_box(bm_towers, (0, 0, 0.0), (22.8, 22.8), (19.6, 19.6), 7.0, mat_idx=MAT_STONE_LIGHT, base_mat=tm)
        add_box(bm_towers, (0, 0, 7.25), (20.1, 20.1, 0.55), mat_idx=MAT_IRON_DARK, base_mat=tm)

        # 2. Main Square Fortified Bastion Keep Shaft (Z = 7.5 to 34.5)
        add_box(bm_towers, (0, 0, 21.0), (18.6, 18.6, 27.0), mat_idx=MAT_STONE_DARK, base_mat=tm)
        # 4 Heavy Vertical Corner Stone Pilaster Buttresses
        for sx in (-1, 1):
            for sy in (-1, 1):
                add_box(bm_towers, (sx * 8.9, sy * 8.9, 21.0), (2.4, 2.4, 27.2), mat_idx=MAT_STONE_LIGHT, base_mat=tm)

        # Mid-height Stone & Iron Stringcourse Belt (Z = 21.5)
        add_box(bm_towers, (0, 0, 21.5), (19.8, 19.8, 1.15), mat_idx=MAT_STONE_LIGHT, base_mat=tm)
        add_box(bm_towers, (0, 0, 22.2), (20.1, 20.1, 0.30), mat_idx=MAT_BRONZE_GOLD, base_mat=tm)

        # 4 Glowing Warm-Amber Pointed Gothic Lancet Windows (1 on each upper tower face, Z = 24.5..31.5)
        for ang_deg in (0, 90, 180, 270):
            wm = tm @ Matrix.Rotation(math.radians(ang_deg), 4, "Z")
            # Stone lancet frame
            add_box(bm_towers, (0.0, -9.45, 24.2), (4.2, 0.9, 0.55), mat_idx=MAT_STONE_LIGHT, base_mat=wm)
            for ws in (-1, 1):
                add_box(bm_towers, (ws * 1.85, -9.40, 27.5), (0.65, 0.80, 6.2), mat_idx=MAT_STONE_LIGHT, base_mat=wm)
            # Pointed gablet arch hood over window
            hood = [(-2.3, 30.4), (2.3, 30.4), (0.0, 32.8)]
            add_prism_xz(bm_towers, hood, -9.85, -9.00, mat_idx=MAT_STONE_LIGHT, base_mat=wm)
            # Slender dark-iron center mullion bar
            add_box(bm_towers, (0.0, -9.48, 27.8), (0.28, 0.35, 6.6), mat_idx=MAT_IRON_DARK, base_mat=wm)
            # Glowing warm amber Gothic window glass pane
            pane = [(-1.45, 24.5), (1.45, 24.5), (1.45, 29.8), (0.0, 31.8), (-1.45, 29.8)]
            add_prism_xz(bm_glow, pane, -9.42, -9.18, mat_idx=0, base_mat=wm)

        # 3. Projecting Machicolated Corbelled Watch-Parapet Crown (Z = 34.5 to 38.6)
        add_tapered_box(bm_towers, (0, 0, 34.0), (19.0, 19.0), (21.8, 21.8), 1.8, mat_idx=MAT_STONE_LIGHT, base_mat=tm)
        add_box(bm_towers, (0, 0, 36.6), (21.8, 21.8, 1.6), mat_idx=MAT_STONE_DARK, base_mat=tm)
        add_box(bm_towers, (0, 0, 37.55), (22.1, 22.1, 0.32), mat_idx=MAT_IRON_DARK, base_mat=tm)

        # Crenellated Merlons ringing all 4 sides of tower parapet (Z = 37.7 to 40.3)
        for ang_deg in (0, 90, 180, 270):
            pm = tm @ Matrix.Rotation(math.radians(ang_deg), 4, "Z")
            for mx in (-5.2, 0.0, 5.2):
                add_box(bm_towers, (mx, -10.35, 38.9), (3.1, 1.25, 2.3), mat_idx=MAT_STONE_DARK, base_mat=pm)
                add_box(bm_towers, (mx, -10.35, 40.2), (3.35, 1.45, 0.28), mat_idx=MAT_STONE_LIGHT, base_mat=pm)

        # 4. 4 Cantilevered Corner Bartizan Mini-Turrets (Option B iconic silhouette!)
        for sx in (-1, 1):
            for sy in (-1, 1):
                tx, ty = sx * 10.6, sy * 10.6
                add_tapered_box(bm_towers, (tx, ty, 33.4), (1.8, 1.8), (3.8, 3.8), 2.4, mat_idx=MAT_STONE_LIGHT, base_mat=tm)
                add_box(bm_towers, (tx, ty, 38.4), (3.8, 3.8, 5.2), mat_idx=MAT_STONE_DARK, base_mat=tm)
                add_box(bm_towers, (tx, ty, 41.2), (4.2, 4.2, 0.45), mat_idx=MAT_STONE_LIGHT, base_mat=tm)
                # Pointed dark-slate turret cap + bronze tip
                add_tapered_box(bm_towers, (tx, ty, 41.45), (3.9, 3.9), (0.20, 0.20), 4.2, mat_idx=MAT_SLATE_ROOF, base_mat=tm)
                add_cylinder(bm_towers, (tx, ty, 45.9), 0.20, 0.03, 0.75, segs=6, mat_idx=MAT_BRONZE_GOLD, base_mat=tm)

        # 5. Steep Dark-Slate Hipped/Pyramidal Bastion Roof (Z = 37.8 to 51.8)
        add_tapered_box(bm_towers, (0, 0, 37.8), (18.4, 18.4), (4.4, 4.4), 14.0, mat_idx=MAT_SLATE_ROOF, base_mat=tm)
        # Forged-iron hip ridge collar + Beacon Platform (Z = 51.8 to 52.8)
        add_box(bm_towers, (0, 0, 52.1), (5.2, 5.2, 0.9), mat_idx=MAT_STONE_LIGHT, base_mat=tm)
        add_box(bm_towers, (0, 0, 52.68), (5.45, 5.45, 0.28), mat_idx=MAT_BRONZE_GOLD, base_mat=tm)

        # 6. Forged-Iron & Bronze Beacon Brazier Cauldron atop each Corner Tower!
        add_cylinder(bm_towers, (0, 0, 53.5), 1.45, 2.35, 1.55, segs=8, mat_idx=MAT_IRON_DARK, base_mat=tm)
        add_cylinder(bm_towers, (0, 0, 54.35), 2.48, 2.52, 0.30, segs=8, mat_idx=MAT_BRONZE_GOLD, base_mat=tm)
        # Glowing ember coal mound inside the brazier (where Roblox billowing fire_main.dds + smoke_main.dds spawns!)
        add_cylinder(bm_glow, (0, 0, 54.65), 1.95, 1.15, 0.65, segs=8, mat_idx=0, base_mat=tm)
        beacon_positions_out.append(Vector((cx, cy, 55.0)))


# =============================================================================
# 5. UV PACKING, FAST CYCLES PBR BAKER & FBX EXPORT
# =============================================================================
def pack_shared_uvs(objs, margin=0.005):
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


def bake_pbr_atlas_fast(objs, atlas_name: str, size: int, out_dir: str, color_samples: int = 6):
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
    sun.rotation_euler = (math.radians(48), math.radians(15), math.radians(-35))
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
    print("Exported single-asset Fortress FBX:", export_path)


def generate_fortress(clean_scene: bool = True, do_bake: bool = False, export_fbx_path: str = None):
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
    root.empty_display_size = 4.0
    bpy.context.collection.objects.link(root)

    bm_walls  = bmesh.new()
    bm_towers = bmesh.new()
    bm_props  = bmesh.new()
    bm_glow   = bmesh.new()

    torch_pts = []
    beacon_pts = []

    # 1. FOUR CORNER BASTION KEEP-TOWERS at (+/-77, +/-57)
    build_corner_towers(bm_towers, bm_glow, beacon_pts)

    # Clear spans between corner towers (tower faces at +/-67.8 along X, +/-47.8 along Y)
    x_min, x_max = -(HALF_W - TOWER_HALF), (HALF_W - TOWER_HALF)  # -67.8 to +67.8
    y_min, y_max = -(HALF_L - TOWER_HALF), (HALF_L - TOWER_HALF)  # -47.8 to +47.8

    # 2. FRONT HUB BRIDGE WALL (Blender Y = +57 -> Roblox Z = -57; local -Y points INWARD toward courtyard Y=0)
    #    Hub Bridge Barbican Gatehouse at X = 0 (spans [-15, +15])
    hub_mat = Matrix.Translation((HUB_GATE_X, HALF_L, 0.0))
    add_barbican_gatehouse(bm_walls, bm_props, bm_glow, hub_mat, torch_pts)
    # Left span [-67.8, -15] (len 52.8) and Right span [+15, +67.8] (len 52.8)
    for x0, x1 in ((x_min, HUB_GATE_X - GATE_BAY_W * 0.5), (HUB_GATE_X + GATE_BAY_W * 0.5, x_max)):
        cx = (x0 + x1) * 0.5
        add_straight_wall_span(bm_walls, bm_props, bm_glow, Matrix.Translation((cx, HALF_L, 0.0)), x1 - x0, True, True, torch_pts)

    # 3. REAR GUARD TOWER / OUTSKIRTS WALL (Blender Y = -57 -> Roblox Z = +57; rotate 180 so local -Y points INWARD toward Y=0)
    #    Guardpost Barbican Gatehouse at X = +14 (spans [-1, +29])
    rear_rot = Matrix.Rotation(math.pi, 4, "Z")
    add_barbican_gatehouse(bm_walls, bm_props, bm_glow, Matrix.Translation((REAR_GATE_X, -HALF_L, 0.0)) @ rear_rot, torch_pts)
    for x0, x1 in ((x_min, REAR_GATE_X - GATE_BAY_W * 0.5), (REAR_GATE_X + GATE_BAY_W * 0.5, x_max)):
        cx = (x0 + x1) * 0.5
        add_straight_wall_span(bm_walls, bm_props, bm_glow, Matrix.Translation((cx, -HALF_L, 0.0)) @ rear_rot, x1 - x0, True, True, torch_pts)

    # 4. SOLID EAST/NORTH SIDE WALL (Blender X = +77 -> Roblox X = +77; rotate -90 so local -Y points INWARD toward -X)
    #    ZERO 3rd gate! Continuous fortified Gothic curtain wall spanning Y in [-47.8, +47.8] (len 95.6)
    east_mat = Matrix.Translation((HALF_W, 0.0, 0.0)) @ Matrix.Rotation(-math.pi * 0.5, 4, "Z")
    add_straight_wall_span(bm_walls, bm_props, bm_glow, east_mat, y_max - y_min, True, True, torch_pts)

    # 5. SOLID WEST/SOUTH SIDE WALL (Blender X = -77 -> Roblox X = -77; rotate +90 so local -Y points INWARD toward +X)
    west_mat = Matrix.Translation((-HALF_W, 0.0, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, "Z")
    add_straight_wall_span(bm_walls, bm_props, bm_glow, west_mat, y_max - y_min, True, True, torch_pts)

    # Finalize 4 clean MeshParts
    def finish_mesh(bm, name, attach_six=True):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.parent = root
        if attach_six:
            attach_six_mats(obj, mats)
        else:
            obj.data.materials.append(mats["amber_glow"])
        return obj

    obj_walls   = finish_mesh(bm_walls,  WALLS_GATES_NAME, True)
    obj_towers  = finish_mesh(bm_towers, TOWERS_NAME,      True)
    obj_props   = finish_mesh(bm_props,  BANNERS_IRON_NAME, True)
    obj_glow    = finish_mesh(bm_glow,   EMISSIVE_NAME,    False)

    # Pack 3 high-texel-density UV atlases (Walls 2K, Towers 2K, Banners/Iron 1K — 3x sharper up close!)
    pack_shared_uvs([obj_walls],  margin=0.004)
    pack_shared_uvs([obj_towers], margin=0.005)
    pack_shared_uvs([obj_props],  margin=0.008)
    pack_shared_uvs([obj_glow],   margin=0.015)

    if do_bake:
        bake_pbr_atlas_fast([obj_walls],  "Castle_Walls",  2048, OUT_DIR, color_samples=6)
        bake_pbr_atlas_fast([obj_towers], "Castle_Towers", 2048, OUT_DIR, color_samples=6)
        bake_pbr_atlas_fast([obj_props],  "Castle_Props",  1024, OUT_DIR, color_samples=6)

    if export_fbx_path:
        export_roblox_fbx(root, export_fbx_path)

    setup_preview_lighting()

    def tris(o):
        return sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)

    total = sum(tris(o) for o in (obj_walls, obj_towers, obj_props, obj_glow))
    print("=" * 76)
    print(f"Option B: Ironclad Bastion Stronghold built! TOTAL = {total} tris")
    for o in (obj_walls, obj_towers, obj_props, obj_glow):
        print(f"  {o.name:<32}: {tris(o):5d} tris | size {[round(d,1) for d in o.dimensions]}")
    print(f"  Beacon sockets: {len(beacon_pts)} | Torch sockets: {len(torch_pts)}")
    print("=" * 76)
    return root


if __name__ == "__main__":
    generate_fortress(clean_scene=True, do_bake=False)
