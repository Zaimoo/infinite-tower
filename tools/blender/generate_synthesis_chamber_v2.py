"""
=============================================================================
Infinite Towers: Become a Master! — Option B: Alchemical Obsidian Crucible Sanctum
Blender 5.x Procedural High-Craft Builder + Fast Cycles PBR Baker + Roblox FBX
=============================================================================
Coordinate Convention (1 Blender meter = 1 Roblox stud):
  - Blender: X = Width (+/-X), Y = Depth (-Y is Front toward entrance steps,
    +Y is Back), Z = Height (+Z is Up, Z = 0 is courtyard ground).
  - Exact 1:1 dimensional match with SynthesisChamberBuilder.luau (DIM) so all
    walkable interior colliders, 7-step stairs, 12x16 doorway, 95-deg outward
    hinged doors, and PitRitualCutscene anchors line up seamlessly!

Modular Sub-Mesh Hierarchy (every MeshPart < 14,000 tris for Roblox 20k cap):
  - SynthesisChamber_Root (Empty at 0,0,0)
    1. Chamber_Exterior_Drum          (Stepped podium, 7 stairs, drum walls, cornice, horned gable, window frames)
    2. Chamber_Exterior_Buttresses    (8 sweeping Gothic flying buttresses + corner pinnacles + stair braziers)
    3. Chamber_Exterior_Dome          (Smooth 16-seg 8-ribbed obsidian dome + oculus collar)
    4. Chamber_Astrolabe_Ring         (Gilded-bronze astrolabe crown + intersecting armillary arcs — animated!)
    5. Chamber_Violet_Glow            (Faceted violet oculus crystal spire, twin brazier flames, stair conduits)
    6. Chamber_Cyan_Glow              (Cauldron bubbling elixir + ceiling oculus glow + grimoire glow)
    7. Chamber_Door_Left              (Origin at hinge (-6.0, -17.4, 2.45), bronze-filigree alchemy arched door)
    8. Chamber_Door_Right             (Origin at hinge (+6.0, -17.4, 2.45), mirrored alchemy arched door)
    9. Chamber_Interior_Gallery       (Enterable 2-tier Gothic vaulted interior wall, balcony & ribbed ceiling)
   10. Chamber_Center_Dais            (Stepped circular dais, claw-foot bronze cauldron, open grimoire lectern)
   11. Chamber_Windows_StainedGlass   (7 pointed Gothic stained-glass lancets -> Synthesis_StainedGlass.png)
   12. Chamber_Cornice_Runes          (Upper carved glowing violet rune frieze -> Synthesis_RuneFrieze.png)
   13. Chamber_MagicCircle_Disc       (16x16 floor alchemical magic circle -> Synthesis_MagicCircle.png)
=============================================================================
"""

import bpy
import bmesh
import math
import os
import random
import numpy as np
from mathutils import Vector, Matrix, Euler

ROOT_NAME            = "SynthesisChamber_Root"
EXT_DRUM_NAME        = "Chamber_Exterior_Drum"
EXT_BUTTRESS_NAME    = "Chamber_Exterior_Buttresses"
EXT_DOME_NAME        = "Chamber_Exterior_Dome"
ASTROLABE_NAME       = "Chamber_Astrolabe_Ring"
VIOLET_GLOW_NAME     = "Chamber_Violet_Glow"
CYAN_GLOW_NAME       = "Chamber_Cyan_Glow"
DOOR_LEFT_NAME       = "Chamber_Door_Left"
DOOR_RIGHT_NAME      = "Chamber_Door_Right"
INT_GALLERY_NAME     = "Chamber_Interior_Gallery"
CENTER_DAIS_NAME     = "Chamber_Center_Dais"
WINDOWS_GLASS_NAME   = "Chamber_Windows_StainedGlass"
CORNICE_RUNES_NAME   = "Chamber_Cornice_Runes"
MAGIC_CIRCLE_NAME    = "Chamber_MagicCircle_Disc"

# Shared Dimensions (exact 1:1 match with SynthesisChamberBuilder.luau)
PLINTH_TOP_Z         = 1.2
PODIUM_R             = 18.6
FLOOR_Z              = 2.4
INT_FLOOR_Z          = 2.45
WALL_OUTER_R         = 17.0
WALL_INNER_R         = 15.0
WALL_TOP_Z           = 22.0
DOOR_HALF_W          = 6.0
DOOR_SPRING_Z        = 12.4
DOOR_ARCH_R          = 6.0
BAY_FRONT_Y          = -17.4   # Front doorway hinge plane (-Y is Front)
STEP_COUNT           = 7
STEP_FRONT_Y         = -25.0
STEP_HALF_W          = 7.0
DOME_BASE_Z          = 22.2
DOME_R               = 16.5
DOME_H               = 10.6

# Angles (degrees from Front -Y toward +X; 0 deg is straight Front -Y doorway)
BUTTRESS_ANGLES_DEG  = [-34, 34, -78, 78, -122, 122, -162, 162]
WINDOW_ANGLES_DEG    = [-56, 56, -100, 100, -142, 142, 180]

# Material slot indices on multi-material meshes
MAT_OBSIDIAN_DARK    = 0
MAT_OBSIDIAN_LIGHT   = 1
MAT_BRONZE_GOLD      = 2
MAT_DARK_IRON        = 3
MAT_INTERIOR_STONE   = 4

TEX_DIR = r"c:\WORK\infinite-tower\assets\models\facilities\synthesis_chamber_v2"


# =============================================================================
# 1. BMESH HELPERS
# =============================================================================
def ring_mat(angle_deg: float, radius: float, z: float) -> Matrix:
    """
    Transform on a circle at `angle_deg` (0 = Front -Y, +angle toward +X):
      local +X = tangent right, local -Y = radial outward, local +Z = up.
    """
    a = math.radians(angle_deg)
    px = math.sin(a) * radius
    py = -math.cos(a) * radius
    return Matrix.Translation((px, py, z)) @ Matrix.Rotation(a, 4, "Z")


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


def add_cylinder(bm, center, r1, r2, height, segs=16, mat_idx=0, rot_euler=(0.0, 0.0, 0.0), base_mat=None):
    local = Matrix.Translation(center) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    mat = (base_mat @ local) if base_mat is not None else local
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=height, matrix=mat)
    verts = ret["verts"]
    for f in {f for v in verts for f in v.link_faces}:
        f.material_index = mat_idx
    return verts


def add_tapered_box(bm, base_center, base_xy, top_xy, height, mat_idx=0, bevel=0.0, base_mat=None):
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
    if bevel > 0.0:
        edges = list({e for v in vs for e in v.link_edges})
        bev = bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return vs


def add_prism_extrude(bm, profile_xz, y_front, y_back, mat_idx=0, bevel=0.0, base_mat=None):
    if len(profile_xz) < 3:
        return []
    def xf(pt):
        return (base_mat @ Vector(pt)) if base_mat is not None else Vector(pt)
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
    vs = fv + bv
    if bevel > 0.0:
        edges = list({e for v in vs for e in v.link_edges})
        bev = bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        for f in bev.get("faces", []):
            f.material_index = mat_idx
    return vs


def add_hollow_ring(bm, r_in, r_out, z_bot, z_top, segs=32, mat_idx=0, angle_start_deg=0.0, angle_end_deg=360.0):
    """Builds a smooth annular ring / arc from angle_start_deg to angle_end_deg (0 = Front -Y)."""
    full = abs((angle_end_deg - angle_start_deg) - 360.0) < 0.01
    steps = segs
    ring_verts = []
    count = steps if full else steps + 1
    for i in range(count):
        a = math.radians(angle_start_deg + (angle_end_deg - angle_start_deg) * (i / steps))
        sx, sy = math.sin(a), -math.cos(a)
        v_ib = bm.verts.new((sx * r_in,  sy * r_in,  z_bot))
        v_ob = bm.verts.new((sx * r_out, sy * r_out, z_bot))
        v_ot = bm.verts.new((sx * r_out, sy * r_out, z_top))
        v_it = bm.verts.new((sx * r_in,  sy * r_in,  z_top))
        ring_verts.append((v_ib, v_ob, v_ot, v_it))

    for i in range(steps):
        j = (i + 1) % steps if full else (i + 1)
        a0, a1, a2, a3 = ring_verts[i]
        b0, b1, b2, b3 = ring_verts[j]
        for quad in (
            (a1, b1, b2, a2),  # outer
            (b0, a0, a3, b3),  # inner
            (a3, a2, b2, b3),  # top
            (a0, b0, b1, a1),  # bottom
        ):
            try:
                f = bm.faces.new(quad)
                f.material_index = mat_idx
            except ValueError:
                pass
    if not full:
        for cap in (
            (ring_verts[0][0], ring_verts[0][1], ring_verts[0][2], ring_verts[0][3]),
            (ring_verts[-1][3], ring_verts[-1][2], ring_verts[-1][1], ring_verts[-1][0]),
        ):
            try:
                f = bm.faces.new(cap)
                f.material_index = mat_idx
            except ValueError:
                pass


def add_pointed_arch_local(bm, hw_in, hw_out, z_spring, z_apex_in, z_apex_out, y_front, y_back,
                           segs=8, mat_idx=0, base_mat=None):
    for s in (-1, 1):
        for i in range(segs):
            t0, t1 = i / segs, (i + 1) / segs
            a0, a1 = t0 * math.pi * 0.5, t1 * math.pi * 0.5
            ix0, iz0 = s * hw_in * (math.cos(a0) ** 0.88), z_spring + (z_apex_in - z_spring) * (math.sin(a0) ** 0.78)
            ix1, iz1 = s * hw_in * (math.cos(a1) ** 0.88), z_spring + (z_apex_in - z_spring) * (math.sin(a1) ** 0.78)
            ox0, oz0 = s * hw_out * (math.cos(a0) ** 0.88), z_spring + (z_apex_out - z_spring) * (math.sin(a0) ** 0.78)
            ox1, oz1 = s * hw_out * (math.cos(a1) ** 0.88), z_spring + (z_apex_out - z_spring) * (math.sin(a1) ** 0.78)
            poly = [(ix0, iz0), (ox0, oz0), (ox1, oz1), (ix1, iz1)]
            if s == -1:
                poly.reverse()
            add_prism_extrude(bm, poly, y_front, y_back, mat_idx=mat_idx, bevel=0.0, base_mat=base_mat)


# =============================================================================
# 2. PROCEDURAL PBR MATERIALS (FAST BAKE READY)
# =============================================================================
def build_materials():
    mats = {}

    def make_stone(name, c_dark, c_light, rough_lo=0.72, rough_hi=0.88, metallic=0.08, n_scale=3.2, bump_d=0.08):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = metallic

        tc = nt.nodes.new("ShaderNodeTexCoord")
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = n_scale
        n.inputs["Detail"].default_value = 8.0
        n.inputs["Roughness"].default_value = 0.65
        nt.links.new(tc.outputs["Object"], n.inputs["Vector"])

        vor = nt.nodes.new("ShaderNodeTexVoronoi")
        vor.feature = "DISTANCE_TO_EDGE"
        vor.inputs["Scale"].default_value = n_scale * 2.0
        nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])

        mix_f = nt.nodes.new("ShaderNodeMix")
        mix_f.data_type = "FLOAT"
        mix_f.inputs["Factor"].default_value = 0.32
        nt.links.new(n.outputs["Fac"], mix_f.inputs["A"])
        nt.links.new(vor.outputs["Distance"], mix_f.inputs["B"])

        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.22
        ramp.color_ramp.elements[0].color = c_dark
        ramp.color_ramp.elements[1].position = 0.78
        ramp.color_ramp.elements[1].color = c_light
        nt.links.new(mix_f.outputs["Result"], ramp.inputs["Fac"])

        ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 12
        ao.inputs["Distance"].default_value = 2.2
        nt.links.new(ramp.outputs["Color"], ao.inputs["Color"])

        mix_ao = nt.nodes.new("ShaderNodeMix")
        mix_ao.data_type = "RGBA"
        mix_ao.blend_type = "MULTIPLY"
        mix_ao.inputs["Factor"].default_value = 0.68
        nt.links.new(ramp.outputs["Color"], mix_ao.inputs["A"])
        nt.links.new(ao.outputs["AO"], mix_ao.inputs["B"])
        nt.links.new(mix_ao.outputs["Result"], bsdf.inputs["Base Color"])

        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = 0.2
        mr.inputs["From Max"].default_value = 0.8
        mr.inputs["To Min"].default_value = rough_lo
        mr.inputs["To Max"].default_value = rough_hi
        nt.links.new(n.outputs["Fac"], mr.inputs["Value"])
        nt.links.new(mr.outputs["Result"], bsdf.inputs["Roughness"])

        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.42
        bump.inputs["Distance"].default_value = bump_d
        nt.links.new(mix_f.outputs["Result"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return m

    mats["obsidian_dark"] = make_stone(
        "M_ObsidianDark",
        (0.036, 0.042, 0.056, 1.0),
        (0.105, 0.120, 0.152, 1.0),
        rough_lo=0.68, rough_hi=0.86, metallic=0.10, n_scale=2.8, bump_d=0.08
    )
    mats["obsidian_light"] = make_stone(
        "M_ObsidianRib",
        (0.068, 0.078, 0.100, 1.0),
        (0.165, 0.188, 0.228, 1.0),
        rough_lo=0.62, rough_hi=0.80, metallic=0.14, n_scale=3.8, bump_d=0.06
    )
    mats["bronze_gold"] = make_stone(
        "M_AlchemicalBronzeGold",
        (0.28, 0.20, 0.11, 1.0),
        (0.66, 0.49, 0.26, 1.0),
        rough_lo=0.28, rough_hi=0.46, metallic=0.88, n_scale=5.8, bump_d=0.03
    )
    mats["dark_iron"] = make_stone(
        "M_ForgedAlchemicalIron",
        (0.045, 0.042, 0.054, 1.0),
        (0.118, 0.112, 0.135, 1.0),
        rough_lo=0.42, rough_hi=0.62, metallic=0.58, n_scale=6.5, bump_d=0.04
    )
    mats["interior_stone"] = make_stone(
        "M_SanctumInteriorStone",
        (0.072, 0.064, 0.098, 1.0),
        (0.175, 0.158, 0.225, 1.0),
        rough_lo=0.66, rough_hi=0.82, metallic=0.06, n_scale=3.4, bump_d=0.06
    )

    # Emissive glow preview materials
    def make_emissive(name, col, strength=5.0):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = col
        bsdf.inputs["Roughness"].default_value = 0.15
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = col
            bsdf.inputs["Emission Strength"].default_value = strength
        return m

    mats["violet_glow"] = make_emissive("M_ArcaneVioletGlow", (0.58, 0.16, 1.0, 1.0), 4.8)
    mats["cyan_glow"]   = make_emissive("M_ArcaneCyanGlow",   (0.05, 0.88, 1.0, 1.0), 4.5)

    # Custom textured emissive materials (Stained Glass, Rune Frieze, Magic Circle)
    def make_tex_emissive(name, filename, alpha=False, strength=2.4):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        tex = nt.nodes.new("ShaderNodeTexImage")
        fp = os.path.join(TEX_DIR, filename)
        if os.path.exists(fp):
            img = bpy.data.images.load(fp, check_existing=True)
            img.pack()
            tex.image = img
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if alpha:
            nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        if "Emission Color" in bsdf.inputs:
            nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = strength
        bsdf.inputs["Roughness"].default_value = 0.2
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return m

    mats["stained_glass"] = make_tex_emissive("M_SynthesisStainedGlass", "Synthesis_StainedGlass.png", alpha=False, strength=2.2)
    mats["rune_frieze"]   = make_tex_emissive("M_SynthesisRuneFrieze",   "Synthesis_RuneFrieze.png",   alpha=True,  strength=3.6)
    mats["magic_circle"]  = make_tex_emissive("M_SynthesisMagicCircle",  "Synthesis_MagicCircle.png",  alpha=True,  strength=3.2)

    return mats


def attach_pbr_mats(obj, mats):
    obj.data.materials.append(mats["obsidian_dark"])
    obj.data.materials.append(mats["obsidian_light"])
    obj.data.materials.append(mats["bronze_gold"])
    obj.data.materials.append(mats["dark_iron"])
    obj.data.materials.append(mats["interior_stone"])


# =============================================================================
# 3. EXTERIOR DRUM, STAIRS, HORNED PORTICO & WINDOW FRAMES
# =============================================================================
def build_exterior_drum(mats):
    bm = bmesh.new()

    # A. Stepped Circular Podium Base (Z = 0 to 2.4)
    add_cylinder(bm, (0, 0, 0.55), PODIUM_R + 0.7, PODIUM_R + 0.55, 1.10, segs=32, mat_idx=MAT_OBSIDIAN_DARK)
    add_cylinder(bm, (0, 0, 1.48), PODIUM_R, PODIUM_R - 0.15, 0.80, segs=32, mat_idx=MAT_OBSIDIAN_LIGHT)
    add_cylinder(bm, (0, 0, 2.15), PODIUM_R - 0.6, PODIUM_R - 0.65, 0.55, segs=32, mat_idx=MAT_OBSIDIAN_DARK)
    # Bronze trim ring at wall base
    add_hollow_ring(bm, WALL_OUTER_R - 0.1, WALL_OUTER_R + 0.45, 2.38, 2.66, segs=32, mat_idx=MAT_BRONZE_GOLD)

    # B. Smooth Circular Rotunda Drum Wall with Clean Doorway Opening (X in [-6, 6], Z in [2.4, 18.4])
    # Arc outside doorway (angle +-22 deg to +-180 deg) runs full height Z = 2.4 to 21.8
    add_hollow_ring(bm, WALL_INNER_R + 0.2, WALL_OUTER_R, FLOOR_Z, WALL_TOP_Z - 0.2, segs=28, mat_idx=MAT_OBSIDIAN_DARK, angle_start_deg=22.0, angle_end_deg=338.0)
    # Wall section directly ABOVE doorway arch (Z = 18.4 to 21.8, -22 deg to +22 deg)
    add_hollow_ring(bm, WALL_INNER_R + 0.2, WALL_OUTER_R, DOOR_SPRING_Z + DOOR_ARCH_R, WALL_TOP_Z - 0.2, segs=8, mat_idx=MAT_OBSIDIAN_DARK, angle_start_deg=-22.0, angle_end_deg=22.0)

    # Subtle stepped horizontal masonry stringcourses around drum
    for z_band, r_extra, h_band, m_i in (
        (3.8,  0.30, 0.42, MAT_OBSIDIAN_LIGHT),
        (18.9, 0.35, 0.45, MAT_OBSIDIAN_LIGHT),
        (19.4, 0.48, 0.24, MAT_BRONZE_GOLD),
        (21.7, 0.65, 0.60, MAT_OBSIDIAN_LIGHT),
        (22.35, 0.72, 0.22, MAT_BRONZE_GOLD),
    ):
        if z_band < 18.5:
            add_hollow_ring(bm, WALL_OUTER_R - 0.05, WALL_OUTER_R + r_extra, z_band, z_band + h_band, segs=28, mat_idx=m_i, angle_start_deg=22.5, angle_end_deg=337.5)
        else:
            add_hollow_ring(bm, WALL_INNER_R + 0.5, WALL_OUTER_R + r_extra, z_band, z_band + h_band, segs=32, mat_idx=m_i)

    # Recessed dark frieze band behind the glowing rune strip (Z = 19.65 to 21.65)
    add_hollow_ring(bm, WALL_OUTER_R - 0.1, WALL_OUTER_R + 0.16, 19.65, 21.65, segs=32, mat_idx=MAT_OBSIDIAN_DARK)

    # C. 7-Step Front Approach Staircase + Stepped Cheek Walls (Y = -17.4 to -25.0)
    step_h = FLOOR_Z / STEP_COUNT
    for i in range(STEP_COUNT):
        zb = i * step_h
        # Step 0 is frontmost (Y = -24.5), step 6 is top landing (Y = -18.5)
        sy = STEP_FRONT_Y + 0.5 + i * 1.02
        add_box(bm, (0.0, sy, zb + step_h * 0.46), (STEP_HALF_W * 2.0, 1.08, step_h * 0.92), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.04)
        add_box(bm, (0.0, sy - 0.06, zb + step_h - 0.05), (STEP_HALF_W * 2.0 + 0.14, 1.16, 0.12), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.02)
    # Top threshold deck bridging doorway
    add_box(bm, (0.0, -17.6, FLOOR_Z * 0.5), (STEP_HALF_W * 2.0 + 1.0, 2.6, FLOOR_Z), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.06)

    # Stepped Cheek Walls flanking the 7 stairs with bronze cap trim (clean flush base Z = 0!)
    for s in (-1, 1):
        cx = s * (STEP_HALF_W + 0.85)
        add_box(bm, (cx, -24.3, 1.15), (1.75, 1.95, 2.30), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.06)
        add_box(bm, (cx, -24.3, 2.36), (1.92, 2.12, 0.18), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
        # Clean stepped cheek blocks rising flush from ground Z=0 up to portal jamb
        add_box(bm, (cx, -21.8, 1.45), (1.58, 3.2, 2.90), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.05)
        add_box(bm, (cx, -19.2, 1.85), (1.58, 2.6, 3.70), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.05)
        # Sloped antique-bronze coping rail riding cleanly on top of the stepped cheek wall
        add_box(bm, (cx, -20.9, 3.40), (1.74, 5.6, 0.24), mat_idx=MAT_BRONZE_GOLD, bevel=0.03, rot_euler=(math.radians(17), 0.0, 0.0))

    # D. Projecting Entrance Bay & Iconic Horned Dark-Fantasy Gothic Gable (Option B!)
    for s in (-1, 1):
        # Heavy molded doorway jamb piers
        add_box(bm, (s * 6.85, -16.9, 10.6), (1.85, 3.6, 16.4), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.06)
        add_box(bm, (s * 7.85, -16.5, 10.4), (1.35, 3.0, 16.0), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.05)
        # Slender antique-bronze colonnettes framing doorway
        add_cylinder(bm, (s * 6.22, -18.55, 7.6), 0.24, 0.24, 10.4, segs=8, mat_idx=MAT_BRONZE_GOLD)
        add_box(bm, (s * 6.85, -17.3, 12.6), (2.25, 3.4, 0.50), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04)
        add_box(bm, (s * 6.85, -17.3, 12.92), (2.38, 3.52, 0.16), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    # Recessed round-to-pointed doorway arch surround matching DoorArchR=6.0 cleanly
    segs = 12
    for s in (-1, 1):
        for i in range(segs):
            a0 = (i / segs) * math.pi * 0.5
            a1 = ((i + 1) / segs) * math.pi * 0.5
            # Inner edge matches exact round door arch (R=6.0) so doors seal cleanly!
            ix0, iz0 = s * DOOR_ARCH_R * math.cos(a0), DOOR_SPRING_Z + DOOR_ARCH_R * math.sin(a0)
            ix1, iz1 = s * DOOR_ARCH_R * math.cos(a1), DOOR_SPRING_Z + DOOR_ARCH_R * math.sin(a1)
            ox0, oz0 = s * (DOOR_ARCH_R + 1.35) * math.cos(a0), DOOR_SPRING_Z + (DOOR_ARCH_R + 1.45) * math.sin(a0)
            ox1, oz1 = s * (DOOR_ARCH_R + 1.35) * math.cos(a1), DOOR_SPRING_Z + (DOOR_ARCH_R + 1.45) * math.sin(a1)
            poly = [(ix0, iz0), (ox0, oz0), (ox1, oz1), (ix1, iz1)]
            if s == -1:
                poly.reverse()
            add_prism_extrude(bm, poly, y_front=-18.55, y_back=-15.1, mat_idx=MAT_OBSIDIAN_LIGHT if i % 2 == 0 else MAT_OBSIDIAN_DARK, bevel=0.03)
            # Bronze inner fillet trim
            bx0, bz0 = s * (DOOR_ARCH_R + 0.18) * math.cos(a0), DOOR_SPRING_Z + (DOOR_ARCH_R + 0.18) * math.sin(a0)
            bx1, bz1 = s * (DOOR_ARCH_R + 0.18) * math.cos(a1), DOOR_SPRING_Z + (DOOR_ARCH_R + 0.18) * math.sin(a1)
            poly_b = [(ix0, iz0), (bx0, bz0), (bx1, bz1), (ix1, iz1)]
            if s == -1:
                poly_b.reverse()
            add_prism_extrude(bm, poly_b, y_front=-18.68, y_back=-18.30, mat_idx=MAT_BRONZE_GOLD, bevel=0.0)

    # Dramatic Sculpted Horned Gothic Gable Pediment crowning the doorway (Z = 16.5 to 26.8)
    # Recessed dark obsidian spandrel tympanum
    add_prism_extrude(
        bm,
        [(-7.6, 17.8), (7.6, 17.8), (0.0, 25.4)],
        y_front=-18.15, y_back=-16.40, mat_idx=MAT_OBSIDIAN_DARK, bevel=0.04
    )
    # Sweeping curved horned gable coping slopes + antique bronze flame-crest horns (Option B signature!)
    for s in (-1, 1):
        # Main steep gothic gable raking horn-arms
        horn_pts = [
            (7.8, 17.4),
            (6.2, 19.6),
            (3.6, 21.8),
            (1.2, 24.4),
            (0.0, 26.8),
        ]
        for k in range(len(horn_pts) - 1):
            x0, z0 = s * horn_pts[k][0], horn_pts[k][1]
            x1, z1 = s * horn_pts[k + 1][0], horn_pts[k + 1][1]
            p0, p1 = Vector((x0, -18.55, z0)), Vector((x1, -18.55, z1))
            mid = (p0 + p1) * 0.5
            delta = p1 - p0
            ang_y = -math.atan2(delta.z, delta.x)
            add_box(bm, mid, (delta.length + 0.35, 0.95, 0.82 - k * 0.08), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.05, rot_euler=(0.0, ang_y, 0.0))
            add_box(bm, mid + Vector((0, -0.45, 0)), (delta.length + 0.30, 0.24, 0.36), mat_idx=MAT_BRONZE_GOLD, bevel=0.03, rot_euler=(0.0, ang_y, 0.0))

        # Flanking upturned Gothic flame-horns rising from the gable shoulders (X = +-6.8, Z = 17.8 -> 22.8)
        flare_pts = [
            (7.6, 17.2),
            (8.3, 19.0),
            (7.6, 20.8),
            (6.4, 22.8),
        ]
        for k in range(len(flare_pts) - 1):
            x0, z0 = s * flare_pts[k][0], flare_pts[k][1]
            x1, z1 = s * flare_pts[k + 1][0], flare_pts[k + 1][1]
            p0, p1 = Vector((x0, -18.62, z0)), Vector((x1, -18.62, z1))
            mid = (p0 + p1) * 0.5
            delta = p1 - p0
            ang_y = -math.atan2(delta.z, delta.x)
            add_box(bm, mid, (delta.length + 0.22, 0.62, 0.56 - k * 0.12), mat_idx=MAT_BRONZE_GOLD, bevel=0.03, rot_euler=(0.0, ang_y, 0.0))

    # Central Gothic Flame Spire Finial above entrance gable peak
    add_tapered_box(bm, (0.0, -18.55, 25.4), (1.15, 0.85), (0.14, 0.14), 2.85, mat_idx=MAT_BRONZE_GOLD, bevel=0.03)

    # E. 7 Sculpted Pointed Gothic Window Frames around the Circular Drum
    for ang_deg in WINDOW_ANGLES_DEG:
        rm = ring_mat(ang_deg, WALL_OUTER_R + 0.06, 0.0)
        # Window sill + side jambs + pointed Gothic hood-mould
        add_box(bm, (0.0, -0.20, 6.2), (4.2, 0.65, 0.45), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, base_mat=rm)
        add_box(bm, (0.0, -0.24, 5.92), (4.4, 0.70, 0.16), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=rm)
        for s in (-1, 1):
            add_box(bm, (s * 1.95, -0.18, 9.8), (0.52, 0.60, 7.0), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, base_mat=rm)
        add_pointed_arch_local(bm, 1.72, 2.32, 13.2, 16.4, 17.2, -0.48, 0.18, segs=7, mat_idx=MAT_OBSIDIAN_LIGHT, base_mat=rm)
        add_pointed_arch_local(bm, 1.62, 1.76, 13.2, 16.25, 16.45, -0.52, -0.25, segs=7, mat_idx=MAT_BRONZE_GOLD, base_mat=rm)
        # Slender central stone mullion
        add_box(bm, (0.0, -0.26, 10.6), (0.22, 0.32, 8.4), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.02, base_mat=rm)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(EXT_DRUM_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(EXT_DRUM_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)
    return obj


# =============================================================================
# 4. 8 SWEEPING GOTHIC FLYING BUTTRESSES + PINNACLES + STAIR BRAZIERS
# =============================================================================
def build_exterior_buttresses(mats):
    bm = bmesh.new()

    for ang_deg in BUTTRESS_ANGLES_DEG:
        rm = ring_mat(ang_deg, 0.0, 0.0)
        # Outer buttress pier sitting at local y = -21.8 (R = 21.8)
        r_pier = 21.6
        # 1. Stepped heavy plinth base
        add_box(bm, (0.0, -r_pier, 0.70), (2.75, 2.75, 1.40), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.06, base_mat=rm)
        add_tapered_box(bm, (0.0, -r_pier, 1.40), (2.75, 2.75), (2.10, 2.10), 0.75, mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, base_mat=rm)
        add_box(bm, (0.0, -r_pier, 2.22), (2.22, 2.22, 0.16), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=rm)

        # 2. Tall outer chamfered buttress pier shaft (Z = 2.2 to 12.6)
        add_box(bm, (0.0, -r_pier, 7.45), (1.78, 1.95, 10.4), mat_idx=MAT_OBSIDIAN_DARK, bevel=0.06, base_mat=rm)
        add_box(bm, (0.0, -r_pier, 12.70), (2.15, 2.30, 0.45), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, base_mat=rm)
        add_box(bm, (0.0, -r_pier, 13.00), (2.22, 2.38, 0.14), mat_idx=MAT_BRONZE_GOLD, bevel=0.0, base_mat=rm)

        # 3. Sharp Gothic Pinnacle Spire atop outer buttress pier (Z = 13.05 to 16.4)
        add_tapered_box(bm, (0.0, -r_pier, 13.05), (1.65, 1.65), (0.16, 0.16), 3.15, mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.03, base_mat=rm)
        add_cylinder(bm, (0.0, -r_pier, 16.45), 0.16, 0.02, 0.65, segs=6, mat_idx=MAT_BRONZE_GOLD, base_mat=rm)

        # 4. Sweeping Curved Flying Buttress Arch Strut bracing the upper drum (R=21.2 -> 16.8, Z=10.8 -> 19.6)
        flyer_segs = 6
        for k in range(flyer_segs):
            t0, t1 = k / flyer_segs, (k + 1) / flyer_segs
            # Smooth parabolic arch curve rising inward toward the drum
            y0 = -(r_pier - 0.35 - t0 * (r_pier - WALL_OUTER_R + 0.15))
            y1 = -(r_pier - 0.35 - t1 * (r_pier - WALL_OUTER_R + 0.15))
            z0 = 11.4 + 8.0 * (1.0 - (1.0 - t0) ** 1.65)
            z1 = 11.4 + 8.0 * (1.0 - (1.0 - t1) ** 1.65)
            p0, p1 = Vector((0.0, y0, z0)), Vector((0.0, y1, z1))
            mid = (p0 + p1) * 0.5
            delta = p1 - p0
            ang_x = math.atan2(delta.z, delta.y)
            # Stone flyer arch body
            add_box(bm, mid, (1.10, delta.length + 0.25, 1.15), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, rot_euler=(ang_x, 0.0, 0.0), base_mat=rm)
            # Subtle antique-bronze upper coping cap
            add_box(bm, mid + Vector((0.0, 0.0, 0.62)), (0.95, delta.length + 0.22, 0.18), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, rot_euler=(ang_x, 0.0, 0.0), base_mat=rm)

        # 5. Engaged Wall Pilaster & Upper Cornice Pinnacle Spire where flyer meets the rotunda drum
        add_box(bm, (0.0, -WALL_OUTER_R - 0.18, 12.2), (1.45, 0.95, 19.4), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.05, base_mat=rm)
        add_tapered_box(bm, (0.0, -WALL_OUTER_R - 0.15, 22.35), (1.55, 1.55), (0.16, 0.16), 3.65, mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.03, base_mat=rm)
        add_cylinder(bm, (0.0, -WALL_OUTER_R - 0.15, 26.25), 0.16, 0.02, 0.65, segs=6, mat_idx=MAT_BRONZE_GOLD, base_mat=rm)

    # Twin Bronze Ritual Brazier Bowls atop the front stair cheek piers (Option B!)
    for s in (-1, 1):
        bx, by, bz = s * (STEP_HALF_W + 0.85), -24.3, 2.45
        add_cylinder(bm, (bx, by, bz + 0.22), 0.55, 0.85, 0.45, segs=12, mat_idx=MAT_BRONZE_GOLD)
        add_cylinder(bm, (bx, by, bz + 0.52), 0.92, 0.96, 0.18, segs=12, mat_idx=MAT_DARK_IRON)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(EXT_BUTTRESS_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(EXT_BUTTRESS_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)
    return obj


# =============================================================================
# 5. SMOOTH 16-SEGMENT 8-RIBBED OBSIDIAN DOME
# =============================================================================
def build_exterior_dome(mats):
    bm = bmesh.new()

    # Smooth Gothic ogive dome shell (24 radial x 10 elevation bands, open crown R=4.6 for crystal oculus)
    radial_segs = 24
    elev_segs = 10
    rings = []
    for e in range(elev_segs + 1):
        t = e / elev_segs  # 0 at base (R=16.5), 1 at oculus collar (R=4.4)
        ang = t * (math.pi * 0.42)
        r = 4.4 + (DOME_R - 4.4) * (math.cos(ang) ** 0.92)
        z = DOME_BASE_Z + DOME_H * (math.sin(ang) ** 0.85)
        ring = []
        for k in range(radial_segs):
            a = (k / radial_segs) * math.pi * 2.0
            ring.append(bm.verts.new((math.sin(a) * r, -math.cos(a) * r, z)))
        rings.append(ring)

    for e in range(elev_segs):
        for k in range(radial_segs):
            k2 = (k + 1) % radial_segs
            f = bm.faces.new((rings[e][k], rings[e][k2], rings[e + 1][k2], rings[e + 1][k]))
            f.material_index = MAT_OBSIDIAN_DARK if (e % 2 == 0) else MAT_OBSIDIAN_DARK

    # Solid inner roof cap at top oculus collar so no sky gap ever shows
    top_z = rings[-1][0].co.z
    add_hollow_ring(bm, 3.8, 4.9, top_z - 0.5, top_z + 0.6, segs=24, mat_idx=MAT_OBSIDIAN_LIGHT)
    add_hollow_ring(bm, 4.1, 5.1, top_z + 0.55, top_z + 0.82, segs=24, mat_idx=MAT_BRONZE_GOLD)
    add_cylinder(bm, (0, 0, top_z - 0.15), 4.2, 4.2, 0.55, segs=16, mat_idx=MAT_OBSIDIAN_DARK)

    # 8 Bold Sculpted Dome Ribs rising from the 8 cornice pinnacles up to the oculus collar
    for ang_deg in BUTTRESS_ANGLES_DEG:
        rm = ring_mat(ang_deg, 0.0, 0.0)
        for e in range(elev_segs):
            t0, t1 = e / elev_segs, (e + 1) / elev_segs
            a0, a1 = t0 * math.pi * 0.42, t1 * math.pi * 0.42
            r0 = 4.4 + (DOME_R - 4.4) * (math.cos(a0) ** 0.92) + 0.25
            r1 = 4.4 + (DOME_R - 4.4) * (math.cos(a1) ** 0.92) + 0.25
            z0 = DOME_BASE_Z + DOME_H * (math.sin(a0) ** 0.85) + 0.10
            z1 = DOME_BASE_Z + DOME_H * (math.sin(a1) ** 0.85) + 0.10
            p0, p1 = Vector((0.0, -r0, z0)), Vector((0.0, -r1, z1))
            mid = (p0 + p1) * 0.5
            delta = p1 - p0
            ang_x = math.atan2(delta.z, delta.y)
            add_box(bm, mid, (0.95 - 0.30 * t0, delta.length + 0.20, 0.72), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, rot_euler=(ang_x, 0.0, 0.0), base_mat=rm)

    # 4 Curved Obsidian-Gold Crystal Prong Claws cradling the Oculus Crystal Spire
    for k in range(4):
        rm = ring_mat(k * 90 + 45, 0.0, 0.0)
        add_box(bm, (0.0, -2.6, top_z + 1.8), (0.55, 0.55, 2.8), mat_idx=MAT_BRONZE_GOLD, bevel=0.03, rot_euler=(math.radians(-24), 0.0, 0.0), base_mat=rm)
        add_tapered_box(bm, (0.0, -2.0, top_z + 2.9), (0.48, 0.48), (0.10, 0.10), 1.65, mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=rm)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(EXT_DOME_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(EXT_DOME_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)
    return obj


# =============================================================================
# 6. GILDED-BRONZE ASTROLABE CROWN RING (SEPARATE ANIMATED MESHPART!)
# =============================================================================
def build_astrolabe_ring(mats):
    """Origin at (0, 0, 32.85) — sits cleanly & proudly above the curved obsidian dome ribs!"""
    bm = bmesh.new()
    # Flat wide beveled outer gilded-bronze astrolabe dial ring (local Z = 0)
    add_hollow_ring(bm, 6.7, 9.2, -0.24, 0.24, segs=36, mat_idx=MAT_BRONZE_GOLD)
    add_hollow_ring(bm, 7.1, 8.8, 0.20, 0.36, segs=36, mat_idx=MAT_DARK_IRON)
    # Inner astrolabe ring
    add_hollow_ring(bm, 4.9, 5.8, -0.22, 0.22, segs=32, mat_idx=MAT_BRONZE_GOLD)

    # 8 Radial Spokes + Cardinal Pointer Spikes protruding beyond outer ring
    for k in range(8):
        rm = ring_mat(k * 45, 0.0, 0.0)
        add_box(bm, (0.0, -6.30, 0.0), (0.42, 2.1, 0.32), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=rm)
        if k % 2 == 0:
            add_tapered_box(bm, (0.0, -9.2, 0.0), (0.90, 0.40), (0.08, 0.10), 2.1, mat_idx=MAT_BRONZE_GOLD, bevel=0.02,
                            base_mat=rm @ Matrix.Translation((0, -9.1, 0)) @ Matrix.Rotation(math.radians(90), 4, "X") @ Matrix.Translation((0, 9.1, 0)))

    # 2 Tilted Intersecting Armillary Arcs arching over the dome oculus
    for tilt_deg, yaw_deg, rad_arc in ((28.0, 20.0, 6.3), (-32.0, 110.0, 5.9)):
        tilt_m = Matrix.Rotation(math.radians(yaw_deg), 4, "Z") @ Matrix.Rotation(math.radians(tilt_deg), 4, "X")
        segs = 24
        for i in range(segs):
            a0 = (i / segs) * math.pi * 2.0
            a1 = ((i + 1) / segs) * math.pi * 2.0
            p0 = tilt_m @ Vector((math.cos(a0) * rad_arc, math.sin(a0) * rad_arc, 0.85))
            p1 = tilt_m @ Vector((math.cos(a1) * rad_arc, math.sin(a1) * rad_arc, 0.85))
            if p0.z < -0.35 and p1.z < -0.35:
                continue
            mid = (p0 + p1) * 0.5
            delta = p1 - p0
            quat = delta.normalized().to_track_quat("Y", "Z")
            seg_mat = Matrix.Translation(mid) @ quat.to_matrix().to_4x4()
            add_box(bm, (0, 0, 0), (0.34, delta.length + 0.14, 0.28), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=seg_mat)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(ASTROLABE_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(ASTROLABE_NAME, mesh)
    obj.location = (0.0, 0.0, 32.85)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)
    return obj


# =============================================================================
# 7. GLOWING VIOLET CRYSTAL SPIRE, BRAZIER FLAMES, STAIR CONDUITS & CYAN CORE
# =============================================================================
def build_glow_meshes(mats):
    # A. Chamber_Violet_Glow (Neon Violet in Roblox!)
    bm_v = bmesh.new()
    # 1. Faceted Violet Crystal Spire crowning the oculus (Z = 33.0 to 39.2)
    add_cylinder(bm_v, (0.0, 0.0, 34.4), 0.75, 1.55, 2.2, segs=6, mat_idx=0)
    add_cylinder(bm_v, (0.0, 0.0, 37.3), 1.55, 0.06, 3.6, segs=6, mat_idx=0)
    # 2. Twin glowing violet brazier crystal flames on stair cheek walls
    for s in (-1, 1):
        bx, by, bz = s * (STEP_HALF_W + 0.85), -24.3, 3.05
        add_cylinder(bm_v, (bx, by, bz + 0.25), 0.52, 0.62, 0.50, segs=6, mat_idx=0)
        add_cylinder(bm_v, (bx, by, bz + 0.90), 0.62, 0.04, 0.85, segs=6, mat_idx=0)
    # 3. Twin sleek glowing violet energy channels cascading down the 7 obsidian stairs (Option B!)
    step_h = FLOOR_Z / STEP_COUNT
    for s in (-1, 1):
        cx = s * (STEP_HALF_W - 0.45)
        for i in range(STEP_COUNT):
            zb = i * step_h
            sy = STEP_FRONT_Y + 0.5 + i * 1.02
            add_box(bm_v, (cx, sy - 0.02, zb + step_h + 0.02), (0.16, 1.08, 0.06), mat_idx=0)
            add_box(bm_v, (cx, sy - 0.54, zb + step_h * 0.5), (0.16, 0.06, step_h), mat_idx=0)
    # 4. Cauldron glowing violet rune belt
    add_cylinder(bm_v, (0.0, 0.0, INT_FLOOR_Z + 2.48), 1.94, 1.94, 0.16, segs=20, mat_idx=0)
    # 5. Interior ceiling oculus violet glow disc
    add_cylinder(bm_v, (0.0, 0.0, 22.58), 2.35, 2.35, 0.12, segs=20, mat_idx=0)

    bmesh.ops.recalc_face_normals(bm_v, faces=bm_v.faces)
    mv = bpy.data.meshes.new(VIOLET_GLOW_NAME)
    bm_v.to_mesh(mv)
    bm_v.free()
    obj_v = bpy.data.objects.new(VIOLET_GLOW_NAME, mv)
    bpy.context.collection.objects.link(obj_v)
    obj_v.data.materials.append(mats["violet_glow"])

    # B. Chamber_Cyan_Glow (Cauldron bubbling arcane elixir + Grimoire rune glow)
    bm_c = bmesh.new()
    add_cylinder(bm_c, (0.0, 0.0, INT_FLOOR_Z + 3.28), 1.56, 1.56, 0.14, segs=20, mat_idx=0)
    # Open Grimoire glowing cyan script pages on front lectern
    desk_m = Matrix.Translation((0.0, -2.05, INT_FLOOR_Z + 2.66)) @ Euler((math.radians(-28), 0.0, 0.0), "XYZ").to_matrix().to_4x4()
    for s in (-1, 1):
        add_box(bm_c, (s * 0.36, 0.0, 0.14), (0.48, 0.68, 0.05), mat_idx=0, base_mat=desk_m)

    bmesh.ops.recalc_face_normals(bm_c, faces=bm_c.faces)
    mc = bpy.data.meshes.new(CYAN_GLOW_NAME)
    bm_c.to_mesh(mc)
    bm_c.free()
    obj_c = bpy.data.objects.new(CYAN_GLOW_NAME, mc)
    bpy.context.collection.objects.link(obj_c)
    obj_c.data.materials.append(mats["cyan_glow"])

    return obj_v, obj_c


# =============================================================================
# 8. SCULPTED RUNIC ALCHEMY DOUBLE DOORS (EXACT HINGE ORIGINS!)
# =============================================================================
def build_alchemy_door_leaf(name: str, is_left: bool, mats):
    """
    Origin placed right on outer hinge: (-6.0, -17.4, 2.45) for Left, (+6.0, -17.4, 2.45) for Right.
    Matches round doorway arch (DoorArchR=6.0, DoorSpringY=12.4) 1:1.
    """
    bm = bmesh.new()
    sign = 1.0 if is_left else -1.0
    leaf_w = DOOR_HALF_W - 0.05
    spring_lz = DOOR_SPRING_Z - INT_FLOOR_Z

    def arch_z(u_from_hinge: float) -> float:
        x_from_center = max(0.0, DOOR_HALF_W - u_from_hinge * leaf_w)
        rise = math.sqrt(max(0.0, DOOR_ARCH_R * DOOR_ARCH_R - x_from_center * x_from_center))
        return spring_lz + rise - 0.06

    # 1. Core Arched Heavy Dark-Iron / Obsidian Door Leaf
    segs = 12
    poly = [(0.0, 0.04), (sign * leaf_w, 0.04)]
    for i in range(segs, -1, -1):
        u = i / segs
        poly.append((sign * u * leaf_w, arch_z(u)))
    if not is_left:
        poly.reverse()
    add_prism_extrude(bm, poly, y_front=-0.28, y_back=0.28, mat_idx=MAT_DARK_IRON, bevel=0.03)

    # 2. Tarnished Antique-Bronze Perimeter Frame & Arched Moulding
    ft = 0.44
    add_box(bm, (sign * ft * 0.5, 0.0, spring_lz * 0.5), (ft, 0.72, spring_lz), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
    add_box(bm, (sign * (leaf_w - ft * 0.48), 0.0, arch_z(1.0) * 0.5), (ft * 0.90, 0.76, arch_z(1.0)), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
    add_box(bm, (sign * leaf_w * 0.5, 0.0, 0.46), (leaf_w, 0.74, 0.86), mat_idx=MAT_BRONZE_GOLD, bevel=0.03)
    add_box(bm, (sign * leaf_w * 0.5, 0.0, 5.45), (leaf_w - 0.15, 0.66, 0.36), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    for i in range(segs):
        u0, u1 = i / segs, (i + 1) / segs
        x0, z0 = sign * u0 * leaf_w, arch_z(u0)
        x1, z1 = sign * u1 * leaf_w, arch_z(u1)
        p_arch = [(x0, z0 - ft), (x1, z1 - ft), (x1, z1 + 0.04), (x0, z0 + 0.04)]
        if not is_left:
            p_arch.reverse()
        add_prism_extrude(bm, p_arch, y_front=-0.38, y_back=0.38, mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    # 3. Sculpted Alchemical Circular Sigil Filigree & Forged Pull Rings on BOTH Faces
    for face_s in (-1.0, 1.0):
        fy = face_s * 0.32
        # Vertical bronze inlay rib down leaf center
        mid_x = sign * (leaf_w * 0.52)
        add_box(bm, (mid_x, fy, 7.6), (0.20, 0.14, 12.6), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)
        # Sculpted double concentric bronze alchemical ring crest (center Z = 9.4)
        for r_in, r_out in ((1.65, 1.92), (0.85, 1.08)):
            for k in range(14):
                a0 = (k / 14.0) * math.pi * 2.0
                a1 = ((k + 1) / 14.0) * math.pi * 2.0
                p_r = [
                    (mid_x + math.cos(a0) * r_in,  9.4 + math.sin(a0) * r_in),
                    (mid_x + math.cos(a0) * r_out, 9.4 + math.sin(a0) * r_out),
                    (mid_x + math.cos(a1) * r_out, 9.4 + math.sin(a1) * r_out),
                    (mid_x + math.cos(a1) * r_in,  9.4 + math.sin(a1) * r_in),
                ]
                add_prism_extrude(bm, p_r, y_front=fy - 0.06, y_back=fy + 0.06, mat_idx=MAT_BRONZE_GOLD, bevel=0.0)
        # Forged bronze diamond lattice bars in lower panel
        add_box(bm, (mid_x, fy + face_s * 0.04, 3.0), (2.2, 0.14, 2.2), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, rot_euler=(0.0, math.radians(45), 0.0))
        add_box(bm, (mid_x, fy + face_s * 0.08, 3.0), (1.45, 0.14, 1.45), mat_idx=MAT_DARK_IRON, bevel=0.02, rot_euler=(0.0, math.radians(45), 0.0))
        # Forged bronze pull ring near center meeting stile
        pr_x = sign * (leaf_w - 1.15)
        add_cylinder(bm, (pr_x, fy + face_s * 0.10, 5.45), 0.48, 0.48, 0.14, segs=12, mat_idx=MAT_BRONZE_GOLD, rot_euler=(math.radians(90), 0.0, 0.0))
        # Heavy hinge straps on hinge stile
        for hz in (2.8, 7.6, 11.2):
            add_box(bm, (sign * 1.15, fy + face_s * 0.06, hz), (2.0, 0.12, 0.38), mat_idx=MAT_BRONZE_GOLD, bevel=0.02)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = (-DOOR_HALF_W if is_left else DOOR_HALF_W, BAY_FRONT_Y, INT_FLOOR_Z)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)

    # Matching glowing violet alchemy rune accents parented to this door leaf (swings with door!)
    bm_g = bmesh.new()
    mid_x = sign * (leaf_w * 0.52)
    for face_s in (-1.0, 1.0):
        fy = face_s * 0.37
        # Glowing vertical violet center rune line + central alchemy core jewel
        add_box(bm_g, (mid_x, fy, 7.6), (0.10, 0.06, 11.4), mat_idx=0)
        add_cylinder(bm_g, (mid_x, fy + face_s * 0.02, 9.4), 0.36, 0.36, 0.08, segs=12, mat_idx=0, rot_euler=(math.radians(90), 0.0, 0.0))
    bmesh.ops.recalc_face_normals(bm_g, faces=bm_g.faces)
    mg = bpy.data.meshes.new(name + "_Glow")
    bm_g.to_mesh(mg)
    bm_g.free()
    obj_g = bpy.data.objects.new(name + "_Glow", mg)
    obj_g.parent = obj
    bpy.context.collection.objects.link(obj_g)
    obj_g.data.materials.append(mats["violet_glow"])
    return obj


# =============================================================================
# 9. ENTERABLE INTERIOR 2-TIER GOTHIC GALLERY & VAULTED CEILING
# =============================================================================
def build_interior_gallery(mats):
    bm = bmesh.new()

    # Smooth circular stone sanctum floor slab (Z = 2.45)
    add_cylinder(bm, (0, 0, INT_FLOOR_Z - 0.12), WALL_INNER_R + 0.15, WALL_INNER_R + 0.15, 0.24, segs=32, mat_idx=MAT_INTERIOR_STONE)

    # Interior rotunda wall (R = 15.0) with doorway cutout (-24 to +24 deg)
    add_hollow_ring(bm, WALL_INNER_R - 0.15, WALL_INNER_R + 0.25, INT_FLOOR_Z, WALL_TOP_Z + 0.8, segs=28, mat_idx=MAT_INTERIOR_STONE, angle_start_deg=24.0, angle_end_deg=336.0)
    # Interior dado plinth & upper gallery balcony ledge (Z = 15.2, R = 13.4..15.0)
    add_hollow_ring(bm, WALL_INNER_R - 0.65, WALL_INNER_R, INT_FLOOR_Z, INT_FLOOR_Z + 1.1, segs=28, mat_idx=MAT_OBSIDIAN_DARK, angle_start_deg=24.0, angle_end_deg=336.0)
    add_hollow_ring(bm, 13.3, WALL_INNER_R, 14.9, 15.6, segs=28, mat_idx=MAT_INTERIOR_STONE, angle_start_deg=24.0, angle_end_deg=336.0)
    # Balcony bronze handrail & gallery balustrade posts
    add_hollow_ring(bm, 13.35, 13.65, 16.55, 16.82, segs=28, mat_idx=MAT_BRONZE_GOLD, angle_start_deg=24.0, angle_end_deg=336.0)

    # 11 Sculpted Interior Gothic Pilasters & Balcony Posts
    for k in range(1, 12):
        ang = k * 30.0
        rm = ring_mat(ang, WALL_INNER_R - 0.35, 0.0)
        add_box(bm, (0.0, 0.0, 12.6), (0.85, 0.75, 20.2), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.04, base_mat=rm)
        add_box(bm, (0.0, 0.0, 14.75), (1.15, 1.05, 0.32), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=rm)
        # Balustrade posts on upper gallery edge
        for sub_off in (-7.5, 7.5):
            rm_b = ring_mat(ang + sub_off, 13.5, 0.0)
            add_box(bm, (0.0, 0.0, 16.05), (0.28, 0.28, 1.05), mat_idx=MAT_INTERIOR_STONE, bevel=0.02, base_mat=rm_b)

    # Upper Ceiling Frieze & 8 Vaulted Ceiling Dome Ribs converging on Oculus (Z = 22.8)
    add_hollow_ring(bm, 13.8, WALL_INNER_R + 0.2, 22.1, 22.8, segs=32, mat_idx=MAT_OBSIDIAN_DARK)
    add_hollow_ring(bm, 2.35, 3.25, 22.45, 23.05, segs=24, mat_idx=MAT_BRONZE_GOLD)
    for k in range(8):
        rm = ring_mat(k * 45 + 22.5, 0.0, 0.0)
        add_box(bm, (0.0, -8.5, 22.70), (0.58, 11.4, 0.55), mat_idx=MAT_OBSIDIAN_LIGHT, bevel=0.03, base_mat=rm)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(INT_GALLERY_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(INT_GALLERY_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)
    return obj


# =============================================================================
# 10. CENTRAL SYNTHESIS DAIS, CAULDRON & OPEN GRIMOIRE LECTERN
# =============================================================================
def build_center_dais(mats):
    bm = bmesh.new()
    fy = INT_FLOOR_Z

    # Stepped Circular Stone Dais with antique bronze trim rings
    add_cylinder(bm, (0, 0, fy + 0.40), 3.30, 3.15, 0.80, segs=24, mat_idx=MAT_OBSIDIAN_DARK)
    add_cylinder(bm, (0, 0, fy + 0.85), 3.22, 3.22, 0.12, segs=24, mat_idx=MAT_BRONZE_GOLD)
    add_cylinder(bm, (0, 0, fy + 1.05), 2.50, 2.35, 0.45, segs=24, mat_idx=MAT_DARK_IRON)

    # Forged-Iron & Bronze Alchemical Synthesis Cauldron (exact height match with SynthesisChamberBuilder)
    ay = fy + 1.30
    for k in range(4):
        rm = ring_mat(45 + k * 90, 1.45, ay + 0.28)
        add_box(bm, (0, 0, 0), (0.44, 0.68, 0.68), mat_idx=MAT_BRONZE_GOLD, bevel=0.04, rot_euler=(math.radians(18), 0, 0), base_mat=rm)

    add_cylinder(bm, (0, 0, ay + 0.42), 1.40, 1.65, 0.55, segs=20, mat_idx=MAT_DARK_IRON)
    add_cylinder(bm, (0, 0, ay + 1.10), 1.65, 1.92, 0.85, segs=20, mat_idx=MAT_DARK_IRON)
    add_cylinder(bm, (0, 0, ay + 1.68), 1.92, 1.62, 0.45, segs=20, mat_idx=MAT_DARK_IRON)
    add_hollow_ring(bm, 1.50, 1.96, ay + 1.85, ay + 2.12, segs=24, mat_idx=MAT_BRONZE_GOLD)
    # Side ring handles
    for s in (-1, 1):
        add_cylinder(bm, (s * 1.96, 0.0, ay + 1.25), 0.36, 0.36, 0.14, segs=12, mat_idx=MAT_BRONZE_GOLD, rot_euler=(0.0, math.radians(90), 0.0))

    # Ornate Forged-Iron & Bronze Grimoire Lectern + Open Spellbook on front (+Z Roblox / -Y Blender)
    ly = -2.05
    add_box(bm, (0.0, ly, fy + 0.94), (0.98, 0.98, 0.24), mat_idx=MAT_DARK_IRON, bevel=0.03)
    add_cylinder(bm, (0.0, ly, fy + 1.80), 0.22, 0.18, 1.55, segs=10, mat_idx=MAT_BRONZE_GOLD)
    desk_m = Matrix.Translation((0.0, ly, fy + 2.62)) @ Euler((math.radians(-28), 0.0, 0.0), "XYZ").to_matrix().to_4x4()
    add_box(bm, (0, 0, 0), (1.72, 1.24, 0.12), mat_idx=MAT_BRONZE_GOLD, bevel=0.02, base_mat=desk_m)
    for s in (-1, 1):
        add_box(bm, (s * 0.38, 0.0, 0.08), (0.74, 1.04, 0.08), mat_idx=MAT_DARK_IRON, bevel=0.01, base_mat=desk_m)
    add_box(bm, (0, 0, 0.09), (0.18, 1.06, 0.12), mat_idx=MAT_BRONZE_GOLD, bevel=0.01, base_mat=desk_m)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(CENTER_DAIS_NAME)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(CENTER_DAIS_NAME, mesh)
    bpy.context.collection.objects.link(obj)
    attach_pbr_mats(obj, mats)
    return obj


# =============================================================================
# 11. TEXTURED EMISSIVE MESHES (STAINED GLASS, RUNE FRIEZE, MAGIC CIRCLE)
# =============================================================================
def build_textured_emissives(mats):
    # A. 7 Pointed Gothic Stained-Glass Lancet Panes (Exterior + Interior double-sided!)
    bm_w = bmesh.new()
    uv_w = bm_w.loops.layers.uv.new("UVMap")
    for ang_deg in WINDOW_ANGLES_DEG:
        for r_pane, flip in ((WALL_OUTER_R + 0.02, False), (WALL_INNER_R - 0.04, True)):
            rm = ring_mat(ang_deg, r_pane, 0.0)
            hw = 1.68
            z_bot, z_spr, z_apx = 6.42, 13.2, 16.32
            # Build clean pointed lancet polygon + UV map [0,1]x[0,1]
            pts = [(-hw, 0.0, z_bot), (hw, 0.0, z_bot), (hw, 0.0, z_spr)]
            for i in range(1, 7):
                t = i / 6.0
                a = t * math.pi * 0.5
                pts.append((hw * (math.cos(a) ** 0.88), 0.0, z_spr + (z_apx - z_spr) * (math.sin(a) ** 0.78)))
            for i in range(5, -1, -1):
                t = i / 6.0
                a = t * math.pi * 0.5
                pts.append((-hw * (math.cos(a) ** 0.88), 0.0, z_spr + (z_apx - z_spr) * (math.sin(a) ** 0.78)))
            vs = [bm_w.verts.new(rm @ Vector(p)) for p in pts]
            if flip:
                vs.reverse()
            f = bm_w.faces.new(vs)
            f.material_index = 0
            for loop, p in zip(f.loops, (list(reversed(pts)) if flip else pts)):
                u = (p[0] + hw) / (2.0 * hw)
                v = (p[2] - z_bot) / (z_apx - z_bot)
                loop[uv_w].uv = (u, v)

    bmesh.ops.recalc_face_normals(bm_w, faces=bm_w.faces)
    mw = bpy.data.meshes.new(WINDOWS_GLASS_NAME)
    bm_w.to_mesh(mw)
    bm_w.free()
    obj_w = bpy.data.objects.new(WINDOWS_GLASS_NAME, mw)
    bpy.context.collection.objects.link(obj_w)
    obj_w.data.materials.append(mats["stained_glass"])

    # B. Seamless Glowing Violet Rune Frieze Cylinder Band (Z = 20.0 to 21.35, R = 17.22)
    bm_f = bmesh.new()
    uv_f = bm_f.loops.layers.uv.new("UVMap")
    segs = 32
    r_f = WALL_OUTER_R + 0.22
    z0, z1 = 20.0, 21.35
    col_verts = []
    for i in range(segs + 1):
        a = (i / segs) * math.pi * 2.0
        sx, sy = math.sin(a), -math.cos(a)
        col_verts.append((bm_f.verts.new((sx * r_f, sy * r_f, z0)), bm_f.verts.new((sx * r_f, sy * r_f, z1))))
    for i in range(segs):
        v00, v01 = col_verts[i]
        v10, v11 = col_verts[i + 1]
        f = bm_f.faces.new((v00, v10, v11, v01))
        f.material_index = 0
        u0 = (i / segs) * 2.0  # Tile 2x around circumference for crisp glyphs
        u1 = ((i + 1) / segs) * 2.0
        for loop, uv_co in zip(f.loops, ((u0, 0.0), (u1, 0.0), (u1, 1.0), (u0, 1.0))):
            loop[uv_f].uv = uv_co
    bmesh.ops.recalc_face_normals(bm_f, faces=bm_f.faces)
    mf = bpy.data.meshes.new(CORNICE_RUNES_NAME)
    bm_f.to_mesh(mf)
    bm_f.free()
    obj_f = bpy.data.objects.new(CORNICE_RUNES_NAME, mf)
    bpy.context.collection.objects.link(obj_f)
    obj_f.data.materials.append(mats["rune_frieze"])

    # C. 16x16 Glowing Alchemical Floor Magic Circle Disc (Z = 2.52)
    bm_m = bmesh.new()
    uv_m = bm_m.loops.layers.uv.new("UVMap")
    r_m = 8.0
    v0 = bm_m.verts.new((-r_m, -r_m, 0.0))
    v1 = bm_m.verts.new(( r_m, -r_m, 0.0))
    v2 = bm_m.verts.new(( r_m,  r_m, 0.0))
    v3 = bm_m.verts.new((-r_m,  r_m, 0.0))
    f = bm_m.faces.new((v0, v1, v2, v3))
    for loop, uv_co in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop[uv_m].uv = uv_co
    mm = bpy.data.meshes.new(MAGIC_CIRCLE_NAME)
    bm_m.to_mesh(mm)
    bm_m.free()
    obj_m = bpy.data.objects.new(MAGIC_CIRCLE_NAME, mm)
    obj_m.location = (0.0, 0.0, INT_FLOOR_Z + 0.06)
    bpy.context.collection.objects.link(obj_m)
    obj_m.data.materials.append(mats["magic_circle"])

    return obj_w, obj_f, obj_m


# =============================================================================
# 12. UV PACKING, FAST CYCLES PBR BAKER, PREVIEW LIGHTING & FBX EXPORT
# =============================================================================
def pack_shared_uvs(objs, margin=0.008):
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
    """
    Ultra-fast Cycles PBR baker:
      - ColorMap (with AO): `color_samples` samples (default 8)
      - Roughness, Metallic, Normal: 1 sample (exact for procedural noise/bump, < 2s each!)
    """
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


def set_door_preview_angle(open_deg: float = 0.0):
    dl = bpy.data.objects.get(DOOR_LEFT_NAME)
    dr = bpy.data.objects.get(DOOR_RIGHT_NAME)
    rad = math.radians(open_deg)
    if dl: dl.rotation_euler = (0.0, 0.0, -rad)
    if dr: dr.rotation_euler = (0.0, 0.0,  rad)


def setup_preview_lighting():
    world = bpy.context.scene.world or bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.12, 0.14, 0.20, 1.0)
        bg.inputs["Strength"].default_value = 0.85

    sun_d = bpy.data.lights.new("KeySun", type="SUN")
    sun_d.energy = 2.6
    sun_d.color = (1.0, 0.94, 0.88)
    sun = bpy.data.objects.new("KeySun", sun_d)
    sun.rotation_euler = (math.radians(46), math.radians(16), math.radians(-38))
    bpy.context.collection.objects.link(sun)

    pl_d = bpy.data.lights.new("OculusVioletLight", type="POINT")
    pl_d.energy = 16000.0
    pl_d.color = (0.72, 0.36, 1.0)
    pl_d.shadow_soft_size = 2.0
    pl = bpy.data.objects.new("OculusVioletLight", pl_d)
    pl.location = (0.0, 0.0, 36.0)
    bpy.context.collection.objects.link(pl)


def export_roblox_fbx(root_obj, export_path: str):
    os.makedirs(os.path.dirname(os.path.abspath(export_path)), exist_ok=True)
    set_door_preview_angle(0.0)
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
    print("Exported Roblox FBX:", export_path)


def generate_chamber(clean_scene: bool = True, preview_open_deg: float = 0.0,
                     do_bake: bool = False, export_fbx_path: str = None):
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

    obj_drum      = build_exterior_drum(mats)
    obj_buttress  = build_exterior_buttresses(mats)
    obj_dome      = build_exterior_dome(mats)
    obj_astrolabe = build_astrolabe_ring(mats)
    obj_vglow, obj_cglow = build_glow_meshes(mats)
    obj_door_l    = build_alchemy_door_leaf(DOOR_LEFT_NAME, True, mats)
    obj_door_r    = build_alchemy_door_leaf(DOOR_RIGHT_NAME, False, mats)
    obj_interior  = build_interior_gallery(mats)
    obj_dais      = build_center_dais(mats)
    obj_windows, obj_frieze, obj_circle = build_textured_emissives(mats)

    all_meshes = [
        obj_drum, obj_buttress, obj_dome, obj_astrolabe,
        obj_vglow, obj_cglow, obj_door_l, obj_door_r,
        obj_interior, obj_dais, obj_windows, obj_frieze, obj_circle,
    ]
    for o in all_meshes:
        o.parent = root

    # Pack clean UVs on PBR mesh groups
    pack_shared_uvs([obj_drum, obj_buttress, obj_dome, obj_astrolabe], margin=0.006)
    pack_shared_uvs([obj_door_l, obj_door_r], margin=0.010)
    pack_shared_uvs([obj_interior, obj_dais], margin=0.008)
    pack_shared_uvs([obj_vglow, obj_cglow], margin=0.015)

    set_door_preview_angle(0.0)

    if do_bake:
        bake_pbr_atlas_fast([obj_drum, obj_buttress, obj_dome, obj_astrolabe], "Synthesis_Exterior", 2048, TEX_DIR, color_samples=8)
        bake_pbr_atlas_fast([obj_door_l, obj_door_r], "Synthesis_Doors", 1024, TEX_DIR, color_samples=8)
        bake_pbr_atlas_fast([obj_interior, obj_dais], "Synthesis_Interior", 1024, TEX_DIR, color_samples=8)

    if export_fbx_path:
        export_roblox_fbx(root, export_fbx_path)

    set_door_preview_angle(preview_open_deg)
    setup_preview_lighting()

    def tris(o):
        return sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)

    print("=" * 76)
    print("Option B: Alchemical Obsidian Crucible Sanctum built!")
    for o in all_meshes:
        print(f"  {o.name:<30}: {tris(o):5d} tris | size {[round(d,2) for d in o.dimensions]}")
    print("=" * 76)
    return root


if __name__ == "__main__":
    generate_chamber(clean_scene=True, preview_open_deg=0.0, do_bake=False)
