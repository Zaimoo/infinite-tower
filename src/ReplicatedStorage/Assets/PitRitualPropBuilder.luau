--!strict
-- ReplicatedStorage/Assets/PitRitualPropBuilder.luau
-- Builds the 3D ritual set-pieces for The Pit's Synthesis & Promotion cutscenes
-- (`AltarPedestal`, `PromotionCrystal`, `AstrolabeHalo`, `ConduitObelisk`).
--
-- Zero mesh-baking / zero EditableMesh buffers:
--   1. If imported MeshParts exist under `ReplicatedStorage.Assets.CustomFacilityMeshes.PitRitual`
--      (from importing `assets/models/pit_ritual/pit_ritual.fbx` via Studio Import 3D), clones them.
--   2. Otherwise builds clean, crisp multi-part Roblox geometry matching the exact gothic-arcane design.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PitRitualPropBuilder = {}

local C_OBSIDIAN = Color3.fromRGB(28, 31, 44)
local C_OBSIDIAN_DARK = Color3.fromRGB(18, 20, 30)
local C_GOLD = Color3.fromRGB(236, 198, 112)
local C_CYAN = Color3.fromRGB(88, 224, 255)

export type BuildOptions = {
	Parent: Instance?,
	CFrame: CFrame?,
	Scale: number?,
	AccentColor: Color3?,
	Name: string?,
}

local function makePart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	transparency: number?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = material ~= Enum.Material.Neon
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeWedge(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	transparency: number?
): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.CFrame = cf
	w.Color = color
	w.Material = material
	w.Transparency = transparency or 0
	w.Anchored = true
	w.CanCollide = false
	w.CanTouch = false
	w.CanQuery = false
	w.Massless = true
	w.CastShadow = material ~= Enum.Material.Neon
	w.Parent = parent
	return w
end

-- Checks if the user imported `assets/models/pit_ritual/pit_ritual.fbx` into Studio under
-- `ReplicatedStorage.Assets.CustomFacilityMeshes.PitRitual`.
local function tryBuildImported(propName: string, baseCF: CFrame, scale: number, accent: Color3, model: Model): { BasePart }?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local custom = assets and assets:FindFirstChild("CustomFacilityMeshes")
	local container = custom and custom:FindFirstChild("PitRitual")
	local sub = container and container:FindFirstChild(propName)
	if not sub then
		return nil
	end
	local clone = sub:Clone()
	local recolorable: { BasePart } = {}
	local hasMesh = false
	for _, desc in clone:GetDescendants() do
		if desc:IsA("BasePart") then
			hasMesh = true
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = true
			if desc.Material == Enum.Material.Neon or desc:GetAttribute("Recolorable") == true then
				desc.Color = accent
				desc.CastShadow = false
				table.insert(recolorable, desc)
			end
		end
	end
	if not hasMesh then
		clone:Destroy()
		return nil
	end
	if clone:IsA("Model") then
		if scale ~= 1 then
			pcall(function() clone:ScaleTo(scale) end)
		end
		clone:PivotTo(baseCF)
		clone.Parent = model
		return recolorable
	end
	clone:Destroy()
	return nil
end

local function buildAltarPedestal(model: Model, cf: CFrame, s: number, accent: Color3, glows: { BasePart })
	-- 3 stepped octagonal/circular obsidian tiers + gilded rim + 8 corner buttresses + glowing rune inlays
	makePart(model, "AltarBaseTier", Vector3.new(0.28 * s, 9.6 * s, 9.6 * s), cf * CFrame.new(0, 0.14 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_OBSIDIAN_DARK, Enum.Material.Slate, 0, Enum.PartType.Cylinder)
	makePart(model, "AltarMidTier", Vector3.new(0.32 * s, 8.6 * s, 8.6 * s), cf * CFrame.new(0, 0.44 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_OBSIDIAN, Enum.Material.Slate, 0, Enum.PartType.Cylinder)
	makePart(model, "AltarTopTier", Vector3.new(0.28 * s, 7.7 * s, 7.7 * s), cf * CFrame.new(0, 0.74 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_OBSIDIAN_DARK, Enum.Material.Slate, 0, Enum.PartType.Cylinder)

	-- Gilded rim band
	makePart(model, "AltarGoldRim", Vector3.new(0.11 * s, 7.92 * s, 7.92 * s), cf * CFrame.new(0, 0.87 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_GOLD, Enum.Material.Metal, 0, Enum.PartType.Cylinder)
	makePart(model, "AltarTopFloor", Vector3.new(0.12 * s, 7.42 * s, 7.42 * s), cf * CFrame.new(0, 0.875 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_OBSIDIAN, Enum.Material.Granite, 0, Enum.PartType.Cylinder)

	-- Glowing concentric rune rings on the dais surface
	local outerGlow = makePart(model, "AltarRuneOuter", Vector3.new(0.05 * s, 6.1 * s, 6.1 * s), cf * CFrame.new(0, 0.92 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), accent, Enum.Material.Neon, 0, Enum.PartType.Cylinder)
	table.insert(glows, outerGlow)
	makePart(model, "AltarRuneMask1", Vector3.new(0.06 * s, 5.55 * s, 5.55 * s), cf * CFrame.new(0, 0.925 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_OBSIDIAN, Enum.Material.Granite, 0, Enum.PartType.Cylinder)
	local innerGlow = makePart(model, "AltarRuneInner", Vector3.new(0.07 * s, 3.25 * s, 3.25 * s), cf * CFrame.new(0, 0.93 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), accent, Enum.Material.Neon, 0, Enum.PartType.Cylinder)
	table.insert(glows, innerGlow)
	makePart(model, "AltarRuneMask2", Vector3.new(0.08 * s, 2.88 * s, 2.88 * s), cf * CFrame.new(0, 0.935 * s, 0) * CFrame.Angles(0, 0, math.pi * 0.5), C_OBSIDIAN, Enum.Material.Granite, 0, Enum.PartType.Cylinder)

	-- 8 gilded corner claw buttresses + 8 radial glowing rune spokes
	for i = 0, 7 do
		local ang = math.rad(22.5 + i * 45)
		local ca, sa = math.cos(ang), math.sin(ang)
		makePart(model, "AltarClaw_" .. i, Vector3.new(0.36 * s, 0.78 * s, 0.72 * s), cf * CFrame.new(ca * 4.25 * s, 0.42 * s, sa * 4.25 * s) * CFrame.Angles(0, -ang + math.pi * 0.5, 0), C_GOLD, Enum.Material.Metal)
		makePart(model, "AltarFinial_" .. i, Vector3.new(0.22 * s, 0.34 * s, 0.22 * s), cf * CFrame.new(ca * 3.85 * s, 1.02 * s, sa * 3.85 * s) * CFrame.Angles(0, -ang, 0), C_GOLD, Enum.Material.Metal)
		local spoke = makePart(model, "AltarSpoke_" .. i, Vector3.new(0.14 * s, 0.05 * s, 1.25 * s), cf * CFrame.new(ca * 2.15 * s, 0.95 * s, sa * 2.15 * s) * CFrame.Angles(0, -ang + math.pi * 0.5, 0), accent, Enum.Material.Neon)
		table.insert(glows, spoke)
	end
end

local function buildPromotionCrystal(model: Model, cf: CFrame, s: number, accent: Color3, glows: { BasePart })
	-- Faceted elongated double-terminated crystal prism (two crossed rotated blocks + tapered wedge tips)
	local core1 = makePart(model, "CrystalCoreA", Vector3.new(0.76 * s, 1.48 * s, 0.76 * s), cf * CFrame.Angles(0, math.rad(22.5), 0), accent, Enum.Material.Neon, 0.08)
	local core2 = makePart(model, "CrystalCoreB", Vector3.new(0.76 * s, 1.48 * s, 0.76 * s), cf * CFrame.Angles(0, math.rad(67.5), 0), accent, Enum.Material.Neon, 0.08)
	local tipTop = makePart(model, "CrystalTipTop", Vector3.new(0.54 * s, 0.54 * s, 0.54 * s), cf * CFrame.new(0, 0.84 * s, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)), accent, Enum.Material.Neon, 0.06)
	local tipBot = makePart(model, "CrystalTipBot", Vector3.new(0.54 * s, 0.54 * s, 0.54 * s), cf * CFrame.new(0, -0.84 * s, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)), accent, Enum.Material.Neon, 0.06)
	table.insert(glows, core1)
	table.insert(glows, core2)
	table.insert(glows, tipTop)
	table.insert(glows, tipBot)

	-- Gilded equatorial collar + 4 vertical clasp ribs
	makePart(model, "CrystalCollar", Vector3.new(0.24 * s, 1.26 * s, 1.26 * s), cf * CFrame.Angles(0, 0, math.pi * 0.5), C_GOLD, Enum.Material.Metal, 0, Enum.PartType.Cylinder)
	for i = 0, 3 do
		local ang = i * math.pi * 0.5
		makePart(model, "CrystalClasp_" .. i, Vector3.new(0.14 * s, 0.86 * s, 0.14 * s), cf * CFrame.new(math.cos(ang) * 0.58 * s, 0, math.sin(ang) * 0.58 * s) * CFrame.Angles(0, -ang, 0), C_GOLD, Enum.Material.Metal)
	end
end

local function buildAstrolabeHalo(model: Model, cf: CFrame, s: number, accent: Color3, glows: { BasePart })
	-- 24-segment smooth gilded outer ring + 8 pointed radial spires + glowing inner rune ring
	local segs = 24
	local outerR = 3.6 * s
	local innerR = 3.12 * s
	local outerSegLen = 2 * outerR * math.sin(math.pi / segs) + 0.06 * s
	local innerSegLen = 2 * innerR * math.sin(math.pi / segs) + 0.05 * s

	for i = 0, segs - 1 do
		local ang = (i / segs) * math.pi * 2
		local ca, sa = math.cos(ang), math.sin(ang)
		makePart(model, "HaloOuter_" .. i, Vector3.new(outerSegLen, 0.16 * s, 0.22 * s), cf * CFrame.new(ca * outerR, 0, sa * outerR) * CFrame.Angles(0, -ang + math.pi * 0.5, 0), C_GOLD, Enum.Material.Metal)
		local ig = makePart(model, "HaloInner_" .. i, Vector3.new(innerSegLen, 0.09 * s, 0.11 * s), cf * CFrame.new(ca * innerR, 0, sa * innerR) * CFrame.Angles(0, -ang + math.pi * 0.5, 0), accent, Enum.Material.Neon)
		table.insert(glows, ig)
	end

	-- 8 sleek pointed radial spires + 4 glowing cardinal diamond gems
	for i = 0, 7 do
		local ang = (i / 8) * math.pi * 2
		local ca, sa = math.cos(ang), math.sin(ang)
		local len = (if i % 2 == 0 then 0.72 else 0.42) * s
		makeWedge(model, "HaloSpire_" .. i, Vector3.new(0.16 * s, 0.14 * s, len), cf * CFrame.new(ca * (outerR + len * 0.52), 0, sa * (outerR + len * 0.52)) * CFrame.Angles(0, -ang + math.pi * 0.5, 0), C_GOLD, Enum.Material.Metal)
		if i % 2 == 0 then
			local gem = makePart(model, "HaloGem_" .. i, Vector3.new(0.24 * s, 0.24 * s, 0.24 * s), cf * CFrame.new(ca * (3.36 * s), 0, sa * (3.36 * s)) * CFrame.Angles(math.rad(45), -ang, math.rad(45)), accent, Enum.Material.Neon)
			table.insert(glows, gem)
		end
	end
end

local function buildConduitObelisk(model: Model, cf: CFrame, s: number, accent: Color3, glows: { BasePart })
	-- Stepped plinth + tapered obsidian shaft + gilded bands + 4 angled cradle prongs + floating glowing focus crystal
	makePart(model, "ObeliskPlinth1", Vector3.new(1.9 * s, 0.65 * s, 1.9 * s), cf * CFrame.new(0, 0.325 * s, 0), C_OBSIDIAN_DARK, Enum.Material.Slate)
	makePart(model, "ObeliskPlinth2", Vector3.new(1.5 * s, 0.50 * s, 1.5 * s), cf * CFrame.new(0, 0.90 * s, 0), C_OBSIDIAN, Enum.Material.Slate)
	makePart(model, "ObeliskShaftLow", Vector3.new(1.18 * s, 2.05 * s, 1.18 * s), cf * CFrame.new(0, 2.15 * s, 0), C_OBSIDIAN, Enum.Material.Slate)
	makePart(model, "ObeliskShaftHigh", Vector3.new(0.92 * s, 2.05 * s, 0.92 * s), cf * CFrame.new(0, 4.18 * s, 0), C_OBSIDIAN_DARK, Enum.Material.Slate)

	-- Gilded ornamental bands
	makePart(model, "ObeliskBand1", Vector3.new(1.58 * s, 0.18 * s, 1.58 * s), cf * CFrame.new(0, 0.70 * s, 0), C_GOLD, Enum.Material.Metal)
	makePart(model, "ObeliskBand2", Vector3.new(1.24 * s, 0.20 * s, 1.24 * s), cf * CFrame.new(0, 3.12 * s, 0), C_GOLD, Enum.Material.Metal)
	makePart(model, "ObeliskBand3", Vector3.new(1.02 * s, 0.22 * s, 1.02 * s), cf * CFrame.new(0, 5.18 * s, 0), C_GOLD, Enum.Material.Metal)

	-- 4 angled stone cradle prongs around the upper crystal
	for i = 0, 3 do
		local ang = math.rad(45 + i * 90)
		local ca, sa = math.cos(ang), math.sin(ang)
		makePart(model, "ObeliskProng_" .. i, Vector3.new(0.24 * s, 1.55 * s, 0.24 * s), cf * CFrame.new(ca * 0.56 * s, 5.75 * s, sa * 0.56 * s) * CFrame.Angles(sa * 0.24, -ang, -ca * 0.24), C_OBSIDIAN, Enum.Material.Slate)
	end

	-- Floating faceted focus crystal
	local focus1 = makePart(model, "ObeliskFocusA", Vector3.new(0.62 * s, 1.15 * s, 0.62 * s), cf * CFrame.new(0, 6.25 * s, 0) * CFrame.Angles(0, math.rad(45), 0), accent, Enum.Material.Neon, 0.05)
	local focus2 = makePart(model, "ObeliskFocusB", Vector3.new(0.46 * s, 0.46 * s, 0.46 * s), cf * CFrame.new(0, 6.92 * s, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)), accent, Enum.Material.Neon, 0.05)
	table.insert(glows, focus1)
	table.insert(glows, focus2)
end

function PitRitualPropBuilder.BuildProp(propName: string, opts: BuildOptions?): (Model, { BasePart })
	local o: BuildOptions = opts or {}
	local scale = o.Scale or 1
	local baseCF = o.CFrame or CFrame.identity
	local accent = o.AccentColor or C_CYAN

	local model = Instance.new("Model")
	model.Name = o.Name or propName

	local pivot = Instance.new("Part")
	pivot.Name = "Pivot"
	pivot.Size = Vector3.new(0.2, 0.2, 0.2)
	pivot.Transparency = 1
	pivot.Anchored = true
	pivot.CanCollide = false
	pivot.CanTouch = false
	pivot.CanQuery = false
	pivot.Massless = true
	pivot.CastShadow = false
	pivot.CFrame = baseCF
	pivot.Parent = model
	model.PrimaryPart = pivot

	-- Prefer imported Studio MeshParts if present under ReplicatedStorage.Assets.CustomFacilityMeshes.PitRitual
	local importedGlows = tryBuildImported(propName, baseCF, scale, accent, model)
	if importedGlows then
		if o.Parent then model.Parent = o.Parent end
		return model, importedGlows
	end

	local glows: { BasePart } = {}
	if propName == "AltarPedestal" then
		buildAltarPedestal(model, baseCF, scale, accent, glows)
	elseif propName == "PromotionCrystal" then
		buildPromotionCrystal(model, baseCF, scale, accent, glows)
	elseif propName == "AstrolabeHalo" then
		buildAstrolabeHalo(model, baseCF, scale, accent, glows)
	elseif propName == "ConduitObelisk" then
		buildConduitObelisk(model, baseCF, scale, accent, glows)
	end

	if o.Parent then
		model.Parent = o.Parent
	end
	return model, glows
end

return PitRitualPropBuilder
