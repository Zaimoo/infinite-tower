"""
=============================================================================
Infinite Towers: Become a Master! — Option A: Ornate Gothic Astral Gateway (v2.1)
Blender 5.x Procedural High-Craft Builder + Cycles PBR Baker + Roblox FBX Exporter
=============================================================================
Coordinate Convention (1 Blender meter = 1 Roblox stud):
  - Blender: X = Width (+/-X), Y = Depth (-Y is Front toward courtyard,
    +Y is Back toward castle wall), Z = Height (+Z is Up, Z = 0 is floor).
  - Exported to Roblox FBX (axis_forward='Z', axis_up='Y'):
    Matches PlotFacilityArchitecture.luau's existing BuildSummoning pipeline.

Modular Sub-Mesh Hierarchy (every MeshPart < 13,000 tris for Roblox 20k cap):
  - SummoningPortal_Root (Empty at 0, 0, 0)
    1. Portal_Frame_CenterArch   (Steps, threshold, multi-order Gothic arch, cathedral gable & tracery)
    2. Portal_Frame_LeftSpire    (Left ashlar buttress tower, belfry lancets, soaring needle spire)
    3. Portal_Frame_RightSpire   (Right ashlar buttress tower, belfry lancets, soaring needle spire)
    4. Portal_Rune_Conduits      (Twin sleek cyan step conduit channels -> Roblox Neon)
    5. Portal_Doors_ClosedMesh   (Empty container)
       - Portal_Door_Left        (Origin on hinge (-5.38, -3.45, 2.0), sculpted bronze-winged arched door)
       - Portal_Door_Right       (Origin on hinge (+5.38, -3.45, 2.0), mirrored sculpted arched door)
    6. Portal_Backing_Shield     (Light-tight dark obsidian vaulted back plane)
    7. Portal_Active_VortexMesh  (Pointed-arch UV-mapped curved energy plane)
=============================================================================
"""

import bpy
import bmesh
import math
import os
import random
import numpy as np
from mathutils import Vector, Matrix, Euler

# =============================================================================
# 1. DIMENSIONS & ARCHITECTURAL CONSTANTS (1 BLENDER METER = 1 ROBLOX STUD)
# =============================================================================
ROOT_NAME           = "SummoningPortal_Root"
FRAME_CENTER_NAME   = "Portal_Frame_CenterArch"
FRAME_LEFT_NAME     = "Portal_Frame_LeftSpire"
FRAME_RIGHT_NAME    = "Portal_Frame_RightSpire"
CONDUITS_NAME       = "Portal_Rune_Conduits"
DOORS_GROUP_NAME    = "Portal_Doors_ClosedMesh"
DOOR_LEFT_NAME      = "Portal_Door_Left"
DOOR_RIGHT_NAME     = "Portal_Door_Right"
BACKING_NAME        = "Portal_Backing_Shield"
VORTEX_NAME         = "Portal_Active_VortexMesh"

PLINTH_TOP_Z        = 2.0
ARCH_INNER_HALF_W   = 5.4     # 10.8-stud clear opening
ARCH_SPRING_Z       = 12.6    # Vertical jamb height before pointed arch begins
ARCH_INNER_APEX_Z   = 20.8    # Pointed inner apex
GABLE_BASE_Z        = 17.6    # Where steep cathedral gable starts at outer edge
GABLE_APEX_Z        = 29.8    # Dramatic pointed cathedral gable peak
PIER_CENTER_X       = 8.55    # Flanking gothic buttress tower centers
SPIRE_APEX_Z        = 33.4    # Taller, sharper cathedral spire needle tips

DOOR_HINGE_X        = 5.38
DOOR_HINGE_Y        = -3.45   # Front recess hinge plane (-Y is courtyard front)
DOOR_HINGE_Z        = PLINTH_TOP_Z

MAT_SLATE_DARK      = 0
MAT_SLATE_LIGHT     = 1
MAT_BRONZE_GOLD     = 2
MAT_DOOR_OBSIDIAN   = 3


# =============================================================================
# 2. POINTED GOTHIC ARCH CURVE HELPERS
# =============================================================================
def pointed_arch_xy(t: float, half_w: float, spring_z: float, apex_z: float, side: int = 1):
    angle = t * (math.pi * 0.5)
    x = side * half_w * (math.cos(angle) ** 0.88)
    z = spring_z + (apex_z - spring_z) * (math.sin(angle) ** 0.78)
    return x, z


def arch_height_at_x(x_abs: float, half_w: float, spring_z: float, apex_z: float) -> float:
    r = max(0.0, min(1.0, x_abs / max(half_w, 1e-6)))
    cos_a = r ** (1.0 / 0.88)
    angle = math.acos(max(-1.0, min(1.0, cos_a)))
    return spring_z + (apex_z - spring_z) * (math.sin(angle) ** 0.78)


# =============================================================================
# 3. BMESH PRIMITIVE BUILDERS
# =============================================================================
def add_box(bm: bmesh.types.BMesh, center, size, mat_idx: int = 0, bevel: float = 0.0,
            rot_euler=(0.0, 0.0, 0.0), bevel_segs: int = 1):
    sx, sy, sz = size
    cx, cy, cz = center
    mat = Matrix.Translation((cx, cy, cz)) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
    verts = ret["verts"]
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bev = bmesh.ops.bevel(
            bm, geom=edges, offset=bevel, offset_type="OFFSET",
            segments=bevel_segs, profile=0.5, affect="EDGES", clamp_overlap=True,
        )
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return verts


def add_prism_extrude(bm: bmesh.types.BMesh, profile_xz, y_front: float, y_back: float,
                      mat_idx: int = 0, bevel: float = 0.0):
    if len(profile_xz) < 3:
        return []
    front_verts = [bm.verts.new((x, y_front, z)) for (x, z) in profile_xz]
    back_verts  = [bm.verts.new((x, y_back,  z)) for (x, z) in profile_xz]
    n = len(profile_xz)
    faces = []
    try:
        faces.append(bm.faces.new(front_verts))
    except ValueError:
        pass
    try:
        faces.append(bm.faces.new(list(reversed(back_verts))))
    except ValueError:
        pass
    for i in range(n):
        j = (i + 1) % n
        try:
            faces.append(bm.faces.new((front_verts[i], back_verts[i], back_verts[j], front_verts[j])))
        except ValueError:
            pass
    for f in faces:
        f.material_index = mat_idx
    all_verts = front_verts + back_verts
    if bevel > 0.0:
        edges = list({e for v in all_verts for e in v.link_edges})
        bev = bmesh.ops.bevel(
            bm, geom=edges, offset=bevel, offset_type="OFFSET",
            segments=1, profile=0.5, affect="EDGES", clamp_overlap=True,
        )
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return all_verts


def add_prism_extrude_x(bm: bmesh.types.BMesh, profile_yz, x_left: float, x_right: float,
                        mat_idx: int = 0, bevel: float = 0.0):
    """Extrudes a closed 2D (y, z) polygon along X (for side belfry lancet windows)."""
    if len(profile_yz) < 3:
        return []
    left_verts  = [bm.verts.new((x_left,  y, z)) for (y, z) in profile_yz]
    right_verts = [bm.verts.new((x_right, y, z)) for (y, z) in profile_yz]
    n = len(profile_yz)
    faces = []
    try:
        faces.append(bm.faces.new(left_verts))
    except ValueError:
        pass
    try:
        faces.append(bm.faces.new(list(reversed(right_verts))))
    except ValueError:
        pass
    for i in range(n):
        j = (i + 1) % n
        try:
            faces.append(bm.faces.new((left_verts[i], right_verts[i], right_verts[j], left_verts[j])))
        except ValueError:
            pass
    for f in faces:
        f.material_index = mat_idx
    all_verts = left_verts + right_verts
    if bevel > 0.0:
        edges = list({e for v in all_verts for e in v.link_edges})
        bev = bmesh.ops.bevel(
            bm, geom=edges, offset=bevel, offset_type="OFFSET",
            segments=1, profile=0.5, affect="EDGES", clamp_overlap=True,
        )
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return all_verts


def add_tapered_box(bm: bmesh.types.BMesh, base_center, base_xy, top_xy, height: float,
                    mat_idx: int = 0, bevel: float = 0.0):
    cx, cy, z0 = base_center
    z1 = z0 + height
    bx, by = base_xy[0] * 0.5, base_xy[1] * 0.5
    tx, ty = top_xy[0] * 0.5, top_xy[1] * 0.5
    v0 = bm.verts.new((cx - bx, cy - by, z0))
    v1 = bm.verts.new((cx + bx, cy - by, z0))
    v2 = bm.verts.new((cx + bx, cy + by, z0))
    v3 = bm.verts.new((cx - bx, cy + by, z0))
    v4 = bm.verts.new((cx - tx, cy - ty, z1))
    v5 = bm.verts.new((cx + tx, cy - ty, z1))
    v6 = bm.verts.new((cx + tx, cy + ty, z1))
    v7 = bm.verts.new((cx - tx, cy + ty, z1))
    faces = [
        bm.faces.new((v3, v2, v1, v0)),
        bm.faces.new((v4, v5, v6, v7)),
        bm.faces.new((v0, v1, v5, v4)),
        bm.faces.new((v1, v2, v6, v5)),
        bm.faces.new((v2, v3, v7, v6)),
        bm.faces.new((v3, v0, v4, v7)),
    ]
    for f in faces:
        f.material_index = mat_idx
    verts = [v0, v1, v2, v3, v4, v5, v6, v7]
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        bev = bmesh.ops.bevel(
            bm, geom=edges, offset=bevel, offset_type="OFFSET",
            segments=1, profile=0.5, affect="EDGES", clamp_overlap=True,
        )
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return verts


def add_cylinder(bm: bmesh.types.BMesh, center, radius_bottom: float, radius_top: float,
                 height: float, segments: int = 10, mat_idx: int = 0, rot_euler=(0.0, 0.0, 0.0)):
    mat = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    ret = bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segments,
        radius1=radius_bottom, radius2=radius_top, depth=height, matrix=mat,
    )
    verts = ret["verts"]
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return verts


def add_arch_ring(bm: bmesh.types.BMesh, inner_hw: float, outer_hw: float,
                  spring_z: float, inner_apex_z: float, outer_apex_z: float,
                  y_front: float, y_back: float, steps_per_side: int = 12,
                  mat_idx: int = 0, alt_mat_idx: int = None, bevel: float = 0.0):
    for side in (-1, 1):
        for i in range(steps_per_side):
            t0, t1 = i / steps_per_side, (i + 1) / steps_per_side
            ix0, iz0 = pointed_arch_xy(t0, inner_hw, spring_z, inner_apex_z, side)
            ix1, iz1 = pointed_arch_xy(t1, inner_hw, spring_z, inner_apex_z, side)
            ox0, oz0 = pointed_arch_xy(t0, outer_hw, spring_z, outer_apex_z, side)
            ox1, oz1 = pointed_arch_xy(t1, outer_hw, spring_z, outer_apex_z, side)
            poly = [(ix0, iz0), (ox0, oz0), (ox1, oz1), (ix1, iz1)]
            if side == -1:
                poly.reverse()
            m_i = mat_idx if (alt_mat_idx is None or i % 2 == 0) else alt_mat_idx
            add_prism_extrude(bm, poly, y_front, y_back, mat_idx=m_i, bevel=bevel)


def add_ring_tracery(bm: bmesh.types.BMesh, cx: float, cz: float, r_in: float, r_out: float,
                     y_front: float, y_back: float, segs: int = 12, mat_idx: int = 1):
    """Adds a circular Gothic rose-window tracery ring in the XZ plane."""
    for i in range(segs):
        a0 = (i / segs) * math.pi * 2.0
        a1 = ((i + 1) / segs) * math.pi * 2.0
        poly = [
            (cx + math.cos(a0) * r_in,  cz + math.sin(a0) * r_in),
            (cx + math.cos(a0) * r_out, cz + math.sin(a0) * r_out),
            (cx + math.cos(a1) * r_out, cz + math.sin(a1) * r_out),
            (cx + math.cos(a1) * r_in,  cz + math.sin(a1) * r_in),
        ]
        add_prism_extrude(bm, poly, y_front, y_back, mat_idx=mat_idx, bevel=0.015)


def add_gothic_lancet_front(bm: bmesh.types.BMesh, cx: float, y_front: float,
                            base_z: float, width: float, spring_h: float, apex_h: float,
                            bar_w: float, depth: float, mat_idx: int, accent_idx: int,
                            with_mullion: bool = True):
    hw = width * 0.5
    sz = base_z + spring_h
    az = base_z + apex_h
    for s in (-1, 1):
        add_box(bm, (cx + s * (hw - bar_w * 0.5), y_front + depth * 0.5, base_z + spring_h * 0.5),
                (bar_w, depth, spring_h), mat_idx=mat_idx, bevel=0.02)
    segs = 7
    for s in (-1, 1):
        for i in range(segs):
            t0, t1 = i / segs, (i + 1) / segs
            ix0, iz0 = pointed_arch_xy(t0, max(0.12, hw - bar_w), sz, az - bar_w, s)
            ix1, iz1 = pointed_arch_xy(t1, max(0.12, hw - bar_w), sz, az - bar_w, s)
            ox0, oz0 = pointed_arch_xy(t0, hw, sz, az, s)
            ox1, oz1 = pointed_arch_xy(t1, hw, sz, az, s)
            poly = [(cx + ix0, iz0), (cx + ox0, oz0), (cx + ox1, oz1), (cx + ix1, iz1)]
            if s == -1:
                poly.reverse()
            add_prism_extrude(bm, poly, y_front, y_front + depth, mat_idx=mat_idx, bevel=0.015)
    if with_mullion:
        mid_h = spring_h + (apex_h - spring_h) * 0.52
        add_box(bm, (cx, y_front + depth * 0.62, base_z + mid_h * 0.5),
                (bar_w * 0.60, depth * 0.72, mid_h), mat_idx=mat_idx, bevel=0.015)
        sub_hw = (hw - bar_w) * 0.48
        for sub_s in (-1, 1):
            sub_cx = cx + sub_s * sub_hw
            for s in (-1, 1):
                for i in range(4):
                    t0, t1 = i / 4.0, (i + 1) / 4.0
                    ix0, iz0 = pointed_arch_xy(t0, max(0.06, sub_hw - bar_w * 0.50), sz - 0.10, sz + (apex_h - spring_h) * 0.44 - bar_w * 0.45, s)
                    ix1, iz1 = pointed_arch_xy(t1, max(0.06, sub_hw - bar_w * 0.50), sz - 0.10, sz + (apex_h - spring_h) * 0.44 - bar_w * 0.45, s)
                    ox0, oz0 = pointed_arch_xy(t0, sub_hw, sz - 0.10, sz + (apex_h - spring_h) * 0.44, s)
                    ox1, oz1 = pointed_arch_xy(t1, sub_hw, sz - 0.10, sz + (apex_h - spring_h) * 0.44, s)
                    poly = [(sub_cx + ix0, iz0), (sub_cx + ox0, oz0), (sub_cx + ox1, oz1), (sub_cx + ix1, iz1)]
                    if s == -1:
                        poly.reverse()
                    add_prism_extrude(bm, poly, y_front + depth * 0.15, y_front + depth * 0.85, mat_idx=accent_idx, bevel=0.0)


def add_gothic_lancet_side(bm: bmesh.types.BMesh, x_face: float, cy: float,
                           base_z: float, width: float, spring_h: float, apex_h: float,
                           bar_w: float, depth: float, side_sign: int, mat_idx: int):
    """Side-facing pointed Gothic lancet window on outer tower belfry walls."""
    hw = width * 0.5
    sz = base_z + spring_h
    az = base_z + apex_h
    x0 = x_face if side_sign > 0 else x_face - depth
    x1 = x_face + depth if side_sign > 0 else x_face
    for s in (-1, 1):
        add_box(bm, ((x0 + x1) * 0.5, cy + s * (hw - bar_w * 0.5), base_z + spring_h * 0.5),
                (depth, bar_w, spring_h), mat_idx=mat_idx, bevel=0.015)
    segs = 6
    for s in (-1, 1):
        for i in range(segs):
            t0, t1 = i / segs, (i + 1) / segs
            iy0, iz0 = pointed_arch_xy(t0, max(0.10, hw - bar_w), sz, az - bar_w, s)
            iy1, iz1 = pointed_arch_xy(t1, max(0.10, hw - bar_w), sz, az - bar_w, s)
            oy0, oz0 = pointed_arch_xy(t0, hw, sz, az, s)
            oy1, oz1 = pointed_arch_xy(t1, hw, sz, az, s)
            poly = [(cy + iy0, iz0), (cy + oy0, oz0), (cy + oy1, oz1), (cy + iy1, iz1)]
            if s == -1:
                poly.reverse()
            add_prism_extrude_x(bm, poly, x0, x1, mat_idx=mat_idx, bevel=0.0)
    # Center mullion
    add_box(bm, ((x0 + x1) * 0.5, cy, base_z + (spring_h + (apex_h - spring_h) * 0.45) * 0.5),
            (depth * 0.75, bar_w * 0.65, spring_h + (apex_h - spring_h) * 0.45), mat_idx=mat_idx, bevel=0.01)


# =============================================================================
# 4. RICH PROCEDURAL PBR MATERIALS
# =============================================================================
def build_materials():
    mats = {}

    def make_slate_mat(name, col_dark, col_light, rough_lo=0.76, rough_hi=0.90, noise_scale=3.8, bump_dist=0.08):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = 0.04

        texcoord = nt.nodes.new("ShaderNodeTexCoord")
        noise1 = nt.nodes.new("ShaderNodeTexNoise")
        noise1.inputs["Scale"].default_value = noise_scale
        noise1.inputs["Detail"].default_value = 8.0
        noise1.inputs["Roughness"].default_value = 0.65
        nt.links.new(texcoord.outputs["Object"], noise1.inputs["Vector"])

        vor = nt.nodes.new("ShaderNodeTexVoronoi")
        vor.feature = "DISTANCE_TO_EDGE"
        vor.inputs["Scale"].default_value = noise_scale * 2.2
        nt.links.new(texcoord.outputs["Object"], vor.inputs["Vector"])

        mix_fac = nt.nodes.new("ShaderNodeMix")
        mix_fac.data_type = "FLOAT"
        mix_fac.inputs["Factor"].default_value = 0.35
        nt.links.new(noise1.outputs["Fac"], mix_fac.inputs["A"])
        nt.links.new(vor.outputs["Distance"], mix_fac.inputs["B"])

        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.22
        ramp.color_ramp.elements[0].color = col_dark
        ramp.color_ramp.elements[1].position = 0.78
        ramp.color_ramp.elements[1].color = col_light
        nt.links.new(mix_fac.outputs["Result"], ramp.inputs["Fac"])

        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 16
        ao.inputs["Distance"].default_value = 1.8
        nt.links.new(ramp.outputs["Color"], ao.inputs["Color"])

        mix_ao = nt.nodes.new("ShaderNodeMix")
        mix_ao.data_type = "RGBA"
        mix_ao.blend_type = "MULTIPLY"
        mix_ao.inputs["Factor"].default_value = 0.70
        nt.links.new(ramp.outputs["Color"], mix_ao.inputs["A"])
        nt.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
        nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = 0.2
        mr.inputs["From Max"].default_value = 0.8
        mr.inputs["To Min"].default_value = rough_lo
        mr.inputs["To Max"].default_value = rough_hi
        nt.links.new(noise1.outputs["Fac"], mr.inputs["Value"])
        nt.links.new(mr.outputs["Result"], bsdf.inputs["Roughness"])

        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.45
        bump.inputs["Distance"].default_value = bump_dist
        nt.links.new(mix_fac.outputs["Result"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return m

    mats["slate_dark"] = make_slate_mat(
        "M_GothicSlateDark",
        (0.042, 0.052, 0.068, 1.0),  # Rich deep charcoal-obsidian slate
        (0.118, 0.142, 0.175, 1.0),  # Weathered cool slate highlight
        rough_lo=0.78, rough_hi=0.92, noise_scale=3.2, bump_dist=0.09
    )
    mats["slate_light"] = make_slate_mat(
        "M_GothicSlateAshlar",
        (0.072, 0.086, 0.108, 1.0),
        (0.175, 0.202, 0.242, 1.0),  # Carved ashlar / tracery stone
        rough_lo=0.72, rough_hi=0.86, noise_scale=4.4, bump_dist=0.07
    )

    m_gold = bpy.data.materials.new("M_TarnishedBronzeGold")
    m_gold.use_nodes = True
    nt = m_gold.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = 0.86
    tc = nt.nodes.new("ShaderNodeTexCoord")
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = 6.5
    n.inputs["Detail"].default_value = 6.0
    nt.links.new(tc.outputs["Object"], n.inputs["Vector"])

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.25
    ramp.color_ramp.elements[0].color = (0.26, 0.19, 0.11, 1.0)
    ramp.color_ramp.elements[1].position = 0.78
    ramp.color_ramp.elements[1].color = (0.62, 0.48, 0.26, 1.0)
    nt.links.new(n.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])

    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["To Min"].default_value = 0.30
    mr.inputs["To Max"].default_value = 0.48
    nt.links.new(n.outputs["Fac"], mr.inputs["Value"])
    nt.links.new(mr.outputs["Result"], bsdf.inputs["Roughness"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.20
    bump.inputs["Distance"].default_value = 0.03
    nt.links.new(n.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mats["bronze_gold"] = m_gold

    m_door = make_slate_mat(
        "M_ObsidianDoorIron",
        (0.045, 0.050, 0.068, 1.0),
        (0.115, 0.125, 0.155, 1.0),
        rough_lo=0.46, rough_hi=0.64, noise_scale=7.0, bump_dist=0.04
    )
    m_door.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 0.48
    mats["door_obsidian"] = m_door

    m_cyan = bpy.data.materials.new("M_CyanRuneGlow")
    m_cyan.use_nodes = True
    bsdf = m_cyan.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.12, 0.92, 1.0, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.15
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.05, 0.88, 1.0, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 6.5
    mats["cyan_glow"] = m_cyan

    # Swirling nebula + arcane rune ring preview shader in Blender
    m_vortex = bpy.data.materials.new("M_AstralVortex")
    m_vortex.use_nodes = True
    nt = m_vortex.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.04, 0.32, 0.78, 1.0)
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.06, 0.55, 0.98, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 3.2
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    mats["vortex"] = m_vortex

    return mats


def attach_four_mats(obj, mats):
    obj.data.materials.append(mats["slate_dark"])
    obj.data.materials.append(mats["slate_light"])
    obj.data.materials.append(mats["bronze_gold"])
    obj.data.materials.append(mats["door_obsidian"])


# =============================================================================
# 5A. BUILD CENTER ARCHWAY, STEPS & CATHEDRAL GABLE (< 12k TRIS)
# =============================================================================
def build_frame_center(mats):
    bm = bmesh.new()

    # A. Stepped Plinth Base & 3 Wide Beveled Approach Steps (Z = 0.0 to 2.0)
    add_box(bm, (0.0, -0.65, 0.95), (22.4, 8.8, 1.90), mat_idx=MAT_SLATE_DARK, bevel=0.12)
    add_box(bm, (0.0, -1.25, 1.92), (13.4, 7.4, 0.18), mat_idx=MAT_SLATE_LIGHT, bevel=0.04)

    step_specs = [
        (13.2, -5.85, 2.0, 1.32, 0.68),
        (14.6, -7.45, 2.0, 0.66, 0.68),
        (16.0, -9.05, 2.0, 0.00, 0.68),
    ]
    for sw, sy, sd, zb, sh in step_specs:
        add_box(bm, (0.0, sy, zb + sh * 0.46), (sw, sd, sh * 0.92), mat_idx=MAT_SLATE_DARK, bevel=0.05)
        add_box(bm, (0.0, sy - 0.08, zb + sh - 0.07), (sw + 0.24, sd + 0.18, 0.16), mat_idx=MAT_SLATE_LIGHT, bevel=0.03)

    for s in (-1, 1):
        add_box(bm, (s * 7.65, -6.5, 0.55), (1.7, 3.8, 1.10), mat_idx=MAT_SLATE_DARK, bevel=0.06)
        add_box(bm, (s * 7.65, -6.5, 1.15), (1.9, 4.0, 0.18), mat_idx=MAT_SLATE_LIGHT, bevel=0.03)

    # B. Compact Light-Tight Rear Masonry Vault (no bulky box sticking out behind belfries!)
    add_box(bm, (0.0, 1.55, 10.6), (14.4, 1.6, 17.6), mat_idx=MAT_SLATE_DARK, bevel=0.06)
    add_prism_extrude(
        bm,
        [(-7.6, 17.4), (7.6, 17.4), (0.0, GABLE_APEX_Z - 0.7)],
        y_front=0.35,
        y_back=2.25,
        mat_idx=MAT_SLATE_DARK,
        bevel=0.04,
    )

    # C. Deep Multi-Order Pointed Gothic Archway & Jambs
    for s in (-1, 1):
        add_box(bm, (s * 5.75, -1.65, (PLINTH_TOP_Z + ARCH_SPRING_Z) * 0.5),
                (0.75, 4.4, ARCH_SPRING_Z - PLINTH_TOP_Z), mat_idx=MAT_SLATE_DARK, bevel=0.05)
        add_box(bm, (s * 6.30, -2.55, (PLINTH_TOP_Z + ARCH_SPRING_Z) * 0.5),
                (0.85, 3.8, ARCH_SPRING_Z - PLINTH_TOP_Z), mat_idx=MAT_SLATE_LIGHT, bevel=0.06)
        add_cylinder(bm, (s * 5.95, -4.15, (PLINTH_TOP_Z + ARCH_SPRING_Z) * 0.5),
                     0.24, 0.24, ARCH_SPRING_Z - PLINTH_TOP_Z, segments=8, mat_idx=MAT_BRONZE_GOLD)
        add_box(bm, (s * 6.15, -2.6, ARCH_SPRING_Z + 0.15), (1.7, 4.5, 0.55), mat_idx=MAT_SLATE_LIGHT, bevel=0.05)
        add_box(bm, (s * 6.15, -2.6, ARCH_SPRING_Z + 0.46), (1.85, 4.65, 0.15), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    # 3 Stepped Pointed Gothic Archivolts
    add_arch_ring(
        bm, ARCH_INNER_HALF_W, ARCH_INNER_HALF_W + 0.72,
        ARCH_SPRING_Z, ARCH_INNER_APEX_Z, ARCH_INNER_APEX_Z + 0.85,
        y_front=-3.65, y_back=1.20, steps_per_side=12,
        mat_idx=MAT_SLATE_DARK, alt_mat_idx=MAT_SLATE_LIGHT, bevel=0.03,
    )
    add_arch_ring(
        bm, ARCH_INNER_HALF_W + 0.55, ARCH_INNER_HALF_W + 1.48,
        ARCH_SPRING_Z, ARCH_INNER_APEX_Z + 0.65, ARCH_INNER_APEX_Z + 1.75,
        y_front=-4.35, y_back=-2.45, steps_per_side=12,
        mat_idx=MAT_SLATE_LIGHT, alt_mat_idx=MAT_SLATE_DARK, bevel=0.04,
    )
    add_arch_ring(
        bm, ARCH_INNER_HALF_W + 1.42, ARCH_INNER_HALF_W + 1.92,
        ARCH_SPRING_Z, ARCH_INNER_APEX_Z + 1.68, ARCH_INNER_APEX_Z + 2.30,
        y_front=-4.68, y_back=-3.80, steps_per_side=12,
        mat_idx=MAT_SLATE_LIGHT, bevel=0.03,
    )
    add_arch_ring(
        bm, ARCH_INNER_HALF_W + 0.42, ARCH_INNER_HALF_W + 0.58,
        ARCH_SPRING_Z, ARCH_INNER_APEX_Z + 0.50, ARCH_INNER_APEX_Z + 0.70,
        y_front=-4.42, y_back=-4.12, steps_per_side=12,
        mat_idx=MAT_BRONZE_GOLD, bevel=0.0,
    )

    # D. Pointed Cathedral Gable Pediment & Clean Non-Clipping Gothic Tracery
    gable_half_w = 7.45
    gable_eave_z = GABLE_BASE_Z
    gable_peak_z = GABLE_APEX_Z

    def slope_z(x_val):
        u = max(0.0, min(1.0, abs(x_val) / gable_half_w))
        return gable_peak_z - u * (gable_peak_z - gable_eave_z) - 0.48

    # Solid recessed dark gable tympanum between outer arch hood and gable slopes
    for s in (-1, 1):
        segs = 10
        for i in range(segs):
            t0, t1 = i / segs, (i + 1) / segs
            ax0, az0 = pointed_arch_xy(t0, ARCH_INNER_HALF_W + 1.65, ARCH_SPRING_Z, ARCH_INNER_APEX_Z + 2.05, s)
            ax1, az1 = pointed_arch_xy(t1, ARCH_INNER_HALF_W + 1.65, ARCH_SPRING_Z, ARCH_INNER_APEX_Z + 2.05, s)
            gz0 = max(az0 + 0.25, slope_z(ax0))
            gz1 = max(az1 + 0.25, slope_z(ax1))
            poly = [(ax0, az0), (ax1, az1), (ax1, gz1), (ax0, gz0)]
            if s == 1:
                poly.reverse()
            add_prism_extrude(bm, poly, y_front=-3.88, y_back=1.10, mat_idx=MAT_SLATE_DARK, bevel=0.0)

    # Clean, graceful Gothic Blind-Tracery strictly INSIDE the triangular gable (Option A!)
    # 1. Central tall Gothic pointed lancet + circular rose trefoil medallion right under peak
    add_gothic_lancet_front(
        bm, cx=0.0, y_front=-4.32, base_z=23.05, width=2.25,
        spring_h=1.95, apex_h=5.20, bar_w=0.22, depth=0.46,
        mat_idx=MAT_SLATE_LIGHT, accent_idx=MAT_SLATE_LIGHT, with_mullion=True
    )
    add_ring_tracery(bm, 0.0, 26.85, 0.42, 0.62, y_front=-4.36, y_back=-3.90, segs=12, mat_idx=MAT_BRONZE_GOLD)

    # 2. Pair of mid pointed lancets tucked cleanly under gable slopes
    for s in (-1, 1):
        add_gothic_lancet_front(
            bm, cx=s * 2.45, y_front=-4.30, base_z=21.85, width=1.85,
            spring_h=1.35, apex_h=3.65, bar_w=0.20, depth=0.44,
            mat_idx=MAT_SLATE_LIGHT, accent_idx=MAT_SLATE_LIGHT, with_mullion=True
        )
        # 3. Pair of smaller spandrel lancets neatly seated inside gable corners (no overhang!)
        add_gothic_lancet_front(
            bm, cx=s * 4.45, y_front=-4.28, base_z=19.95, width=1.45,
            spring_h=0.85, apex_h=2.45, bar_w=0.18, depth=0.42,
            mat_idx=MAT_SLATE_LIGHT, accent_idx=MAT_BRONZE_GOLD, with_mullion=False
        )

    # Steep Pitched Gable Raking Coping Roof Slopes
    slope_dx = gable_half_w + 0.30
    slope_dz = gable_peak_z - gable_eave_z
    slope_len = math.hypot(slope_dx, slope_dz)
    slope_angle = math.atan2(slope_dz, slope_dx)
    for s in (-1, 1):
        mid_x = s * (slope_dx * 0.5)
        mid_z = (gable_eave_z + gable_peak_z) * 0.5
        rot_y = s * slope_angle
        # Weathered stone gable roof coping
        add_box(bm, (mid_x, -1.85, mid_z + 0.35), (slope_len + 0.50, 5.4, 0.90),
                mat_idx=MAT_SLATE_DARK, bevel=0.06, rot_euler=(0.0, rot_y, 0.0))
        # Front molded stone raking bargeboard
        add_box(bm, (mid_x, -4.65, mid_z + 0.14), (slope_len + 0.30, 0.72, 0.76),
                mat_idx=MAT_SLATE_LIGHT, bevel=0.05, rot_euler=(0.0, rot_y, 0.0))
        # Antique tarnished-gold fillet rib under raking bargeboard
        add_box(bm, (mid_x, -4.68, mid_z - 0.30), (slope_len - 0.15, 0.22, 0.16),
                mat_idx=MAT_BRONZE_GOLD, bevel=0.0, rot_euler=(0.0, rot_y, 0.0))
        # Sculpted Gothic stone crockets climbing the gable slope
        for c in range(1, 7):
            ct = c / 7.2
            cx_c = s * (slope_dx * (1.0 - ct))
            cz_c = gable_eave_z + slope_dz * ct + 0.90
            add_tapered_box(bm, (cx_c, -4.52, cz_c - 0.14), (0.48, 0.50), (0.12, 0.15), 0.70,
                            mat_idx=MAT_SLATE_LIGHT, bevel=0.02)

    # Crown Gothic Finial at Gable Peak
    add_tapered_box(bm, (0.0, -4.45, gable_peak_z + 0.18), (0.95, 0.95), (0.22, 0.22), 1.85,
                    mat_idx=MAT_SLATE_LIGHT, bevel=0.03)
    add_cylinder(bm, (0.0, -4.45, gable_peak_z + 2.25), 0.22, 0.03, 0.85, segments=8, mat_idx=MAT_BRONZE_GOLD)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(FRAME_CENTER_NAME)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(FRAME_CENTER_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    attach_four_mats(obj, mats)
    return obj


# =============================================================================
# 5B. BUILD FLANKING GOTHIC BUTTRESS TOWER & NEEDLE SPIRE (< 9k TRIS EACH)
# =============================================================================
def build_frame_spire_tower(name: str, side_sign: int, mats):
    bm = bmesh.new()
    rng = random.Random(100 + side_sign)
    s = side_sign
    px = s * PIER_CENTER_X

    # 1. Stepped Heavy Base Plinth (Z = 0.0 to 3.7)
    add_box(bm, (px, -1.65, 0.70), (5.8, 7.2, 1.40), mat_idx=MAT_SLATE_DARK, bevel=0.08)
    add_box(bm, (px, -1.75, 2.05), (5.3, 6.7, 1.35), mat_idx=MAT_SLATE_LIGHT, bevel=0.06)
    add_tapered_box(bm, (px, -1.75, 2.72), (5.3, 6.7), (4.60, 6.0), 0.78, mat_idx=MAT_SLATE_LIGHT, bevel=0.04)
    add_box(bm, (px, -1.75, 3.58), (4.76, 6.15, 0.20), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    # 2. Main Pier Core Shaft (Z = 3.6 to 16.5)
    add_box(bm, (px, -1.65, 10.05), (4.40, 5.6, 12.9), mat_idx=MAT_SLATE_DARK, bevel=0.06)

    # Coursed Beveled Ashlar Stone Relief Blocks (front & outer side)
    num_courses = 10
    course_h = 12.2 / num_courses
    for c in range(num_courses):
        cz = 4.15 + (c + 0.5) * course_h
        stagger = 0.52 if (c % 2 == 0) else -0.52
        for b_idx, bx_off in enumerate((-1.02 + stagger * 0.26, 1.02 + stagger * 0.26)):
            depth_var = 0.28 + rng.uniform(-0.04, 0.05)
            m_c = MAT_SLATE_LIGHT if (c + b_idx) % 2 == 0 else MAT_SLATE_DARK
            add_box(bm, (px + bx_off, -4.45, cz), (1.90, depth_var, course_h - 0.09),
                    mat_idx=m_c, bevel=0.04)
        for by_off in (-2.75, -0.85, 0.95):
            m_c = MAT_SLATE_LIGHT if (c + int(by_off)) % 2 == 0 else MAT_SLATE_DARK
            add_box(bm, (px + s * 2.22, by_off + stagger * 0.22, cz), (0.28, 1.72, course_h - 0.09),
                    mat_idx=m_c, bevel=0.04)

    # Mid-height Cornice Band (Z = 10.6)
    add_box(bm, (px, -1.70, 10.55), (4.90, 6.2, 0.44), mat_idx=MAT_SLATE_LIGHT, bevel=0.05)
    add_box(bm, (px, -1.70, 10.84), (5.00, 6.3, 0.15), mat_idx=MAT_BRONZE_GOLD, bevel=0.0)

    # Stepped Outer Side Buttress Fin
    add_box(bm, (px + s * 2.90, -1.75, 2.85), (1.30, 3.4, 5.7), mat_idx=MAT_SLATE_DARK, bevel=0.06)
    add_tapered_box(bm, (px + s * 2.90, -1.75, 5.70), (1.30, 3.4), (0.82, 2.6), 1.35, mat_idx=MAT_SLATE_LIGHT, bevel=0.04)
    add_box(bm, (px + s * 2.66, -1.75, 10.2), (0.86, 2.5, 6.4), mat_idx=MAT_SLATE_DARK, bevel=0.05)
    add_tapered_box(bm, (px + s * 2.66, -1.75, 13.4), (0.86, 2.5), (0.24, 1.7), 1.60, mat_idx=MAT_SLATE_LIGHT, bevel=0.03)

    # Upper Belfry Cornice Ledge (Z = 16.5)
    add_box(bm, (px, -1.75, 16.55), (5.05, 6.35, 0.60), mat_idx=MAT_SLATE_LIGHT, bevel=0.06)
    add_box(bm, (px, -1.75, 16.93), (5.18, 6.48, 0.16), mat_idx=MAT_BRONZE_GOLD, bevel=0.0)

    # 3. Gothic Belfry / Lantern Stage (Z = 17.0 to 22.8) — with FRONT AND SIDE lancets!
    belfry_w = 3.60
    belfry_d = 3.95
    belfry_cy = -2.20
    add_box(bm, (px, belfry_cy, 19.85), (belfry_w - 0.40, belfry_d - 0.40, 5.7), mat_idx=MAT_SLATE_DARK, bevel=0.04)

    for cx_s in (-1, 1):
        for cy_s in (-1, 1):
            add_box(
                bm,
                (px + cx_s * (belfry_w * 0.48), belfry_cy + cy_s * (belfry_d * 0.48), 19.85),
                (0.52, 0.52, 5.9),
                mat_idx=MAT_SLATE_LIGHT,
                bevel=0.04,
            )

    # Front Gothic Lancet Window + Mini Gablet
    add_gothic_lancet_front(
        bm, cx=px, y_front=belfry_cy - belfry_d * 0.50 - 0.08,
        base_z=17.45, width=2.40, spring_h=2.55, apex_h=4.75,
        bar_w=0.24, depth=0.42, mat_idx=MAT_SLATE_LIGHT, accent_idx=MAT_BRONZE_GOLD, with_mullion=True
    )
    add_prism_extrude(
        bm,
        [(px - 1.75, 22.35), (px + 1.75, 22.35), (px, 24.65)],
        y_front=belfry_cy - belfry_d * 0.52 - 0.16,
        y_back=belfry_cy - belfry_d * 0.52 + 0.30,
        mat_idx=MAT_SLATE_LIGHT,
        bevel=0.03,
    )
    # Outer Side Gothic Lancet Window + Mini Gablet (eliminates blank side wall!)
    outer_x = px + s * (belfry_w * 0.50)
    add_gothic_lancet_side(
        bm, x_face=outer_x - s * 0.24, cy=belfry_cy,
        base_z=17.45, width=2.45, spring_h=2.55, apex_h=4.75,
        bar_w=0.24, depth=0.38, side_sign=s, mat_idx=MAT_SLATE_LIGHT
    )
    add_prism_extrude_x(
        bm,
        [(belfry_cy - 1.85, 22.35), (belfry_cy + 1.85, 22.35), (belfry_cy, 24.55)],
        x_left=outer_x - (0.30 if s > 0 else 0.16),
        x_right=outer_x + (0.16 if s > 0 else 0.30),
        mat_idx=MAT_SLATE_LIGHT,
        bevel=0.03,
    )

    # Belfry Crown Cornice
    add_box(bm, (px, belfry_cy, 22.75), (4.20, 4.55, 0.50), mat_idx=MAT_SLATE_LIGHT, bevel=0.05)
    add_box(bm, (px, belfry_cy, 23.06), (4.32, 4.66, 0.14), mat_idx=MAT_BRONZE_GOLD, bevel=0.0)

    # 4. Soaring Slender Gothic Needle Spire (Z = 23.15 to 33.4)
    spire_base_z = 23.15
    spire_h = SPIRE_APEX_Z - spire_base_z
    add_tapered_box(
        bm,
        (px, belfry_cy, spire_base_z),
        base_xy=(3.10, 3.30),
        top_xy=(0.20, 0.20),
        height=spire_h,
        mat_idx=MAT_SLATE_DARK,
        bevel=0.03,
    )
    # 4 Corner Mini Pinnacle Finials around Spire Base
    for cx_s in (-1, 1):
        for cy_s in (-1, 1):
            fx = px + cx_s * 1.78
            fy = belfry_cy + cy_s * 1.94
            add_tapered_box(bm, (fx, fy, 23.15), (0.56, 0.56), (0.10, 0.10), 2.55,
                            mat_idx=MAT_SLATE_LIGHT, bevel=0.02)
    # 7 Tiers of Sculpted Gothic Stone Crockets climbing the spire ribs (clean stone, gold only on crown!)
    for tier in range(1, 8):
        tt = tier / 8.2
        cz = spire_base_z + tt * spire_h
        half_x = (3.10 * 0.5) * (1.0 - tt) + 0.10
        half_y = (3.30 * 0.5) * (1.0 - tt) + 0.10
        c_sz = 0.38 * (1.0 - 0.50 * tt)
        for cx_s in (-1, 1):
            for cy_s in (-1, 1):
                add_tapered_box(
                    bm,
                    (px + cx_s * half_x, belfry_cy + cy_s * half_y, cz - c_sz * 0.38),
                    (c_sz, c_sz),
                    (c_sz * 0.25, c_sz * 0.25),
                    c_sz * 1.40,
                    mat_idx=MAT_SLATE_LIGHT,
                    bevel=0.0,
                )
    # Spire Tip Finial Needle
    add_cylinder(bm, (px, belfry_cy, SPIRE_APEX_Z + 0.55), 0.20, 0.025, 1.35, segments=8, mat_idx=MAT_BRONZE_GOLD)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    attach_four_mats(obj, mats)
    return obj


# =============================================================================
# 6. TWIN SLEEK CYAN STEP CONDUIT CHANNELS (NO AWKWARD CROSS-BAR)
# =============================================================================
def build_rune_conduits(mats):
    bm = bmesh.new()
    for s in (-1, 1):
        cx = s * 3.15
        # Continuous sleek channel from beneath vortex straight down all 3 steps
        add_box(bm, (cx, -3.15, PLINTH_TOP_Z + 0.03), (0.20, 4.10, 0.06), mat_idx=0, bevel=0.01)
        add_box(bm, (cx, -5.92, 2.02), (0.20, 1.98, 0.06), mat_idx=0, bevel=0.01)
        add_box(bm, (cx, -6.88, 1.67), (0.20, 0.07, 0.70), mat_idx=0, bevel=0.01)
        add_box(bm, (cx, -7.52, 1.36), (0.20, 1.68, 0.06), mat_idx=0, bevel=0.01)
        add_box(bm, (cx, -8.46, 1.01), (0.20, 0.07, 0.70), mat_idx=0, bevel=0.01)
        add_box(bm, (cx, -9.12, 0.70), (0.20, 1.68, 0.06), mat_idx=0, bevel=0.01)
        add_box(bm, (cx, -10.06, 0.35), (0.20, 0.07, 0.70), mat_idx=0, bevel=0.01)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(CONDUITS_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(CONDUITS_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mats["cyan_glow"])
    return obj


# =============================================================================
# 7. SCULPTED WINGED BRONZE-OBSIDIAN DOUBLE DOORS (HINGE ORIGIN!)
# =============================================================================
def build_winged_door_leaf(name: str, is_left: bool, mats):
    bm = bmesh.new()
    sign = 1.0 if is_left else -1.0
    leaf_w = DOOR_HINGE_X - 0.06
    spring_local_z = ARCH_SPRING_Z - PLINTH_TOP_Z
    apex_local_z   = ARCH_INNER_APEX_Z - PLINTH_TOP_Z - 0.12

    def leaf_top_z(u_from_hinge: float) -> float:
        world_x_abs = max(0.0, DOOR_HINGE_X - u_from_hinge * leaf_w)
        return arch_height_at_x(world_x_abs, ARCH_INNER_HALF_W - 0.04, spring_local_z, apex_local_z)

    # 1. Core Arched Dark Obsidian-Iron Slab
    arch_segs = 12
    poly_slab = [(0.0, 0.08), (sign * leaf_w, 0.08)]
    for i in range(arch_segs, -1, -1):
        u = i / arch_segs
        poly_slab.append((sign * u * leaf_w, leaf_top_z(u)))
    if not is_left:
        poly_slab.reverse()
    add_prism_extrude(bm, poly_slab, y_front=-0.25, y_back=0.25, mat_idx=MAT_DOOR_OBSIDIAN, bevel=0.03)

    # 2. Tarnished-Bronze Perimeter Frame
    frame_t = 0.42
    add_box(bm, (sign * frame_t * 0.5, 0.0, spring_local_z * 0.5),
            (frame_t, 0.70, spring_local_z), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
    add_box(bm, (sign * (leaf_w - frame_t * 0.48), 0.0, apex_local_z * 0.5),
            (frame_t * 0.90, 0.74, apex_local_z - 0.10), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
    add_box(bm, (sign * leaf_w * 0.5, 0.0, 0.52), (leaf_w, 0.72, 0.88), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
    add_box(bm, (sign * leaf_w * 0.5, 0.0, 5.15), (leaf_w - 0.2, 0.64, 0.38), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    for i in range(arch_segs):
        u0, u1 = i / arch_segs, (i + 1) / arch_segs
        x0, z0 = sign * u0 * leaf_w, leaf_top_z(u0)
        x1, z1 = sign * u1 * leaf_w, leaf_top_z(u1)
        poly = [(x0, z0 - frame_t), (x1, z1 - frame_t), (x1, z1 + 0.03), (x0, z0 + 0.03)]
        if not is_left:
            poly.reverse()
        add_prism_extrude(bm, poly, y_front=-0.36, y_back=0.36, mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    # 3. Sculpted 3D Angelic Wing Relief & Lower Gothic Trefoil Panel on BOTH Faces
    for face_sign in (-1.0, 1.0):
        fy = face_sign * 0.29

        # Lower Panel Recessed Border + Ornate Gothic Pointed Arch Crest
        add_box(bm, (sign * leaf_w * 0.5, fy, 2.85), (leaf_w - 1.10, 0.12, 3.60),
                mat_idx=MAT_SLATE_DARK, bevel=0.02)
        add_gothic_lancet_front(
            bm, cx=sign * leaf_w * 0.5,
            y_front=(fy + 0.02) if face_sign > 0 else (fy - 0.14),
            base_z=1.35, width=leaf_w - 1.55, spring_h=1.75, apex_h=3.05,
            bar_w=0.18, depth=0.12, mat_idx=MAT_BRONZE_GOLD, accent_idx=MAT_BRONZE_GOLD, with_mullion=True
        )

        # Curved Wing Shoulder Crest
        crest_pts = [
            (0.82, 8.1),
            (0.70, 9.7),
            (0.52, 11.4),
            (0.32, 12.7),
            (0.18, 13.6),
        ]
        for k in range(len(crest_pts) - 1):
            u0, z0 = crest_pts[k]
            u1, z1 = crest_pts[k + 1]
            p0 = Vector((sign * u0 * leaf_w, fy + face_sign * 0.09, z0))
            p1 = Vector((sign * u1 * leaf_w, fy + face_sign * 0.09, z1))
            mid = (p0 + p1) * 0.5
            delta = p1 - p0
            ang_y = -math.atan2(delta.z, delta.x)
            add_box(bm, mid, (delta.length + 0.14, 0.22, 0.28 - k * 0.03),
                    mat_idx=MAT_BRONZE_GOLD, bevel=0.03, rot_euler=(0.0, ang_y, 0.0))

        # 3 Graceful Tiers of Sculpted Wing Feathers
        feather_tiers = [
            (7, 0.74, 10.6, 2.5, 4.0, 24.0, 64.0, 0.11),
            (6, 0.78, 8.8,  2.0, 3.3, -2.0, 32.0, 0.09),
            (5, 0.82, 7.2,  1.5, 2.5, -32.0, 0.0, 0.07),
        ]
        for count, u_st, z_st, l_min, l_max, a_st, a_en, protrude in feather_tiers:
            for f_i in range(count):
                ft = f_i / max(1, count - 1)
                flen = l_min + (l_max - l_min) * math.sin(ft * math.pi * 0.85 + 0.25)
                ang_rad = math.radians(a_st + (a_en - a_st) * ft)
                dir_x = -sign * math.cos(ang_rad)
                dir_z = math.sin(ang_rad)
                bx = sign * (u_st - ft * 0.10) * leaf_w
                bz = z_st + ft * 1.45
                cx = bx + dir_x * (flen * 0.44)
                cz = bz + dir_z * (flen * 0.44)
                max_z = leaf_top_z(max(0.08, min(0.92, abs(cx) / leaf_w))) - 0.65
                if cz + abs(dir_z) * flen * 0.44 > max_z:
                    flen *= 0.72
                    cx = bx + dir_x * (flen * 0.44)
                    cz = bz + dir_z * (flen * 0.44)
                rot_y = -math.atan2(dir_z, dir_x)
                add_box(
                    bm,
                    (cx, fy + face_sign * protrude, cz),
                    (flen, 0.14, 0.26 - ft * 0.03),
                    mat_idx=MAT_BRONZE_GOLD,
                    bevel=0.03,
                    rot_euler=(0.0, rot_y, 0.0),
                )

        # Forged Hinge Straps
        for hz in (3.2, 8.6, 12.2):
            add_box(bm, (sign * 1.00, fy + face_sign * 0.07, hz), (1.75, 0.12, 0.38),
                    mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = (
        -DOOR_HINGE_X if is_left else DOOR_HINGE_X,
        DOOR_HINGE_Y,
        DOOR_HINGE_Z,
    )
    attach_four_mats(obj, mats)
    return obj


# =============================================================================
# 8. BACKING SHIELD & POINTED-ARCH UV-MAPPED VORTEX PLANE
# =============================================================================
def build_backing_and_vortex(mats):
    bm_b = bmesh.new()
    add_box(bm_b, (0.0, 0.75, 11.4), (11.6, 0.45, 19.6), mat_idx=0, bevel=0.0)
    bmesh.ops.recalc_face_normals(bm_b, faces=bm_b.faces)
    m_b = bpy.data.meshes.new(BACKING_NAME)
    bm_b.to_mesh(m_b)
    bm_b.free()
    obj_back = bpy.data.objects.new(BACKING_NAME, m_b)
    bpy.context.collection.objects.link(obj_back)
    obj_back.data.materials.append(mats["slate_dark"])

    bm_v = bmesh.new()
    uv_layer = bm_v.loops.layers.uv.new("UVMap")
    cols, rows = 14, 20
    hw = ARCH_INNER_HALF_W - 0.05
    z_bot = PLINTH_TOP_Z + 0.05
    grid = []
    for r in range(rows + 1):
        v = r / rows
        row_verts = []
        for c in range(cols + 1):
            u = c / cols
            x = -hw + u * (2.0 * hw)
            z_top = arch_height_at_x(abs(x), hw, ARCH_SPRING_Z, ARCH_INNER_APEX_Z - 0.05)
            z = z_bot + v * (z_top - z_bot)
            nx = x / hw
            nz = (z - 11.4) / 9.4
            dish_y = -0.75 + 0.55 * min(1.0, nx * nx * 0.55 + nz * nz * 0.45)
            row_verts.append(bm_v.verts.new((x, dish_y, z)))
        grid.append(row_verts)

    for r in range(rows):
        for c in range(cols):
            v00, v10, v11, v01 = grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]
            f = bm_v.faces.new((v00, v10, v11, v01))
            f.material_index = 0
            for loop in f.loops:
                co = loop.vert.co
                lu = (co.x + hw) / (2.0 * hw)
                lv = (co.z - z_bot) / (ARCH_INNER_APEX_Z - z_bot)
                loop[uv_layer].uv = (lu, lv)

    bmesh.ops.recalc_face_normals(bm_v, faces=bm_v.faces)
    m_v = bpy.data.meshes.new(VORTEX_NAME)
    bm_v.to_mesh(m_v)
    bm_v.free()
    obj_vortex = bpy.data.objects.new(VORTEX_NAME, m_v)
    bpy.context.collection.objects.link(obj_vortex)
    obj_vortex.data.materials.append(mats["vortex"])
    return obj_back, obj_vortex


# =============================================================================
# 9. UV PACKING, LIGHTING, CYCLES PBR BAKER & FBX EXPORT
# =============================================================================
def pack_shared_uvs(objs, margin=0.006):
    """Unwraps and packs a group of meshes cleanly into one shared [0,1] UV atlas."""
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
    except Exception as e:
        print("[UV] pack_islands skipped:", e)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_pbr_atlas(objs, atlas_name: str, size: int, out_dir: str, samples: int = 24):
    """
    Bakes procedural PBR shaders (Color, Normal, Roughness, Metallic) of `objs`
    into 4 PNG maps (ColorMap, NormalMap, RoughnessMap, MetalnessMap) ready for
    Roblox SurfaceAppearance, and binds a clean Principled PBR material onto `objs`.
    """
    os.makedirs(out_dir, exist_ok=True)
    scene = bpy.context.scene
    prev_engine = scene.render.engine
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False

    def new_img(img_name, non_color=False):
        old = bpy.data.images.get(img_name)
        if old:
            bpy.data.images.remove(old)
        im = bpy.data.images.new(img_name, size, size, alpha=False, float_buffer=False)
        if non_color:
            im.colorspace_settings.name = "Non-Color"
        return im

    img_col   = new_img(atlas_name + "_Color", non_color=False)
    img_norm  = new_img(atlas_name + "_Normal", non_color=True)
    img_rough = new_img(atlas_name + "_Roughness", non_color=True)
    img_metal = new_img(atlas_name + "_Metalness", non_color=True)

    # Neutral fill backgrounds
    img_norm.pixels[:] = np.tile(np.array([0.5, 0.5, 1.0, 1.0], dtype=np.float32), size * size)

    # Helper to attach an unlinked Image Texture bake target node to every material on objs
    unique_mats = list({m for o in objs for m in o.data.materials if m and m.use_nodes})

    def set_target(img):
        nodes_added = []
        for m in unique_mats:
            nt = m.node_tree
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            nt.nodes.active = tex
            nodes_added.append((nt, tex))
        return nodes_added

    def clear_nodes(nodes_added):
        for nt, n in nodes_added:
            nt.nodes.remove(n)

    def select_objs():
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]

    # Bake 1: DIFFUSE COLOR (with baked AO already inside shader!)
    # Note: In Cycles, Metallic surfaces return black in DIFFUSE pass!
    # So we temporarily emit Base Color directly for a true albedo ColorMap bake!
    def bake_bsdf_input(input_name: str, target_img, is_color: bool = True):
        saved_links = []
        temp_nodes = []
        for m in unique_mats:
            nt = m.node_tree
            out_node = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
            bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if not out_node or not bsdf:
                continue
            orig_surf_link = list(out_node.inputs["Surface"].links)
            saved_links.append((nt, out_node, [l.from_socket for l in orig_surf_link]))
            em = nt.nodes.new("ShaderNodeEmission")
            inp = bsdf.inputs[input_name]
            if inp.is_linked:
                nt.links.new(inp.links[0].from_socket, em.inputs["Color"])
            else:
                val = inp.default_value
                if is_color:
                    em.inputs["Color"].default_value = (val[0], val[1], val[2], 1.0)
                else:
                    em.inputs["Color"].default_value = (val, val, val, 1.0)
            nt.links.new(em.outputs["Emission"], out_node.inputs["Surface"])
            temp_nodes.append((nt, em))

        added = set_target(target_img)
        select_objs()
        bpy.ops.object.bake(type="EMIT", margin=8, use_clear=True)
        clear_nodes(added)

        # Restore original shader links
        for nt, out_node, orig_sockets in saved_links:
            for l in list(out_node.inputs["Surface"].links):
                nt.links.remove(l)
            for s in orig_sockets:
                nt.links.new(s, out_node.inputs["Surface"])
        clear_nodes(temp_nodes)

    bake_bsdf_input("Base Color", img_col, is_color=True)
    print(f"[Bake] {atlas_name}: ColorMap done")
    bake_bsdf_input("Roughness", img_rough, is_color=False)
    print(f"[Bake] {atlas_name}: RoughnessMap done")
    bake_bsdf_input("Metallic", img_metal, is_color=False)
    print(f"[Bake] {atlas_name}: MetalnessMap done")

    # Bake 4: Tangent-space Normal Map directly from procedural Bump!
    added = set_target(img_norm)
    select_objs()
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", margin=8, use_clear=False)
    clear_nodes(added)
    print(f"[Bake] {atlas_name}: NormalMap done")

    # Save all 4 PBR maps as PNGs
    paths = {}
    for key, im in (
        ("ColorMap", img_col),
        ("NormalMap", img_norm),
        ("RoughnessMap", img_rough),
        ("MetalnessMap", img_metal),
    ):
        fp = os.path.join(out_dir, f"{atlas_name}_{key}.png")
        im.filepath_raw = fp
        im.file_format = "PNG"
        im.save()
        im.pack()
        paths[key] = fp

    # Create unified baked PBR material & assign to objs (embeds into FBX for Roblox Studio!)
    pbr = bpy.data.materials.new(f"M_{atlas_name}_PBR")
    pbr.use_nodes = True
    nt = pbr.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")

    t_col = nt.nodes.new("ShaderNodeTexImage"); t_col.image = img_col
    t_nrm = nt.nodes.new("ShaderNodeTexImage"); t_nrm.image = img_norm
    t_rgh = nt.nodes.new("ShaderNodeTexImage"); t_rgh.image = img_rough
    t_met = nt.nodes.new("ShaderNodeTexImage"); t_met.image = img_metal
    nmap  = nt.nodes.new("ShaderNodeNormalMap")

    nt.links.new(t_col.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(t_rgh.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(t_met.outputs["Color"], bsdf.inputs["Metallic"])
    nt.links.new(t_nrm.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(pbr)

    scene.render.engine = prev_engine
    return paths


def setup_preview_lighting():
    world = bpy.context.scene.world
    if not world:
        world = bpy.data.worlds.new("World")
        bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.14, 0.22, 0.30, 1.0)
        bg.inputs["Strength"].default_value = 0.85

    sun_data = bpy.data.lights.new("KeySun", type="SUN")
    sun_data.energy = 2.8
    sun_data.color = (0.95, 0.97, 1.0)
    sun = bpy.data.objects.new("KeySun", sun_data)
    sun.rotation_euler = (math.radians(48), math.radians(14), math.radians(-35))
    bpy.context.collection.objects.link(sun)

    pl_data = bpy.data.lights.new("PortalCyanGlow", type="POINT")
    pl_data.energy = 14000.0
    pl_data.color = (0.10, 0.88, 1.0)
    pl_data.shadow_soft_size = 2.5
    pl = bpy.data.objects.new("PortalCyanGlow", pl_data)
    pl.location = (0.0, -3.0, 11.2)
    bpy.context.collection.objects.link(pl)


def set_door_preview_angle(open_deg: float = 78.0):
    dl = bpy.data.objects.get(DOOR_LEFT_NAME)
    dr = bpy.data.objects.get(DOOR_RIGHT_NAME)
    rad = math.radians(open_deg)
    if dl:
        dl.rotation_euler = (0.0, 0.0, -rad)
    if dr:
        dr.rotation_euler = (0.0, 0.0, rad)


def export_roblox_fbx(root_obj, export_path: str):
    """Exports the complete portal hierarchy cleanly with closed doors (0 deg) & embedded textures."""
    os.makedirs(os.path.dirname(os.path.abspath(export_path)), exist_ok=True)
    # Close doors to 0 deg for clean default import state in Roblox Studio
    set_door_preview_angle(0.0)
    bpy.ops.object.select_all(action="DESELECT")
    root_obj.select_set(True)
    for child in root_obj.children_recursive:
        child.select_set(True)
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
    print(f"Exported Roblox FBX: {export_path}")


def generate_portal(clean_scene: bool = True, preview_open_deg: float = 78.0,
                    do_bake: bool = False, out_dir: str = None, export_fbx_path: str = None):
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
    root.empty_display_size = 2.0
    bpy.context.collection.objects.link(root)

    obj_center   = build_frame_center(mats)
    obj_left     = build_frame_spire_tower(FRAME_LEFT_NAME, -1, mats)
    obj_right    = build_frame_spire_tower(FRAME_RIGHT_NAME, 1, mats)
    obj_conduits = build_rune_conduits(mats)

    doors_group = bpy.data.objects.new(DOORS_GROUP_NAME, None)
    doors_group.empty_display_type = "PLAIN_AXES"
    bpy.context.collection.objects.link(doors_group)

    obj_door_l = build_winged_door_leaf(DOOR_LEFT_NAME, True, mats)
    obj_door_r = build_winged_door_leaf(DOOR_RIGHT_NAME, False, mats)
    obj_back, obj_vortex = build_backing_and_vortex(mats)

    for o in (obj_center, obj_left, obj_right, obj_conduits, doors_group, obj_back, obj_vortex):
        o.parent = root
    obj_door_l.parent = doors_group
    obj_door_r.parent = doors_group

    # Pack shared UV atlases (1 atlas for all 3 frame meshes, 1 atlas for both doors)
    pack_shared_uvs([obj_center, obj_left, obj_right], margin=0.008)
    pack_shared_uvs([obj_door_l, obj_door_r], margin=0.012)
    pack_shared_uvs([obj_conduits], margin=0.015)
    pack_shared_uvs([obj_back], margin=0.015)

    # Keep doors at 0 deg during bake so AO bakes cleanly
    set_door_preview_angle(0.0)

    if do_bake and out_dir:
        bake_pbr_atlas([obj_center, obj_left, obj_right], "SummoningPortal_Frame", 2048, out_dir, samples=16)
        bake_pbr_atlas([obj_door_l, obj_door_r], "SummoningPortal_Doors", 1024, out_dir, samples=16)

    if export_fbx_path:
        export_roblox_fbx(root, export_fbx_path)

    # Restore preview open angle so user sees the open Option A portal in Blender viewport
    set_door_preview_angle(preview_open_deg)
    setup_preview_lighting()

    def tris(o):
        return sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)

    print("=" * 72)
    print("Option A v2.1: Ornate Gothic Astral Gateway built!")
    for o in (obj_center, obj_left, obj_right, obj_conduits, obj_door_l, obj_door_r, obj_back, obj_vortex):
        print(f"  {o.name:<28}: {tris(o):5d} tris | size {[round(d,2) for d in o.dimensions]}")
    print("=" * 72)
    return root


if __name__ == "__main__":
    generate_portal(clean_scene=True, preview_open_deg=78.0, do_bake=False)
