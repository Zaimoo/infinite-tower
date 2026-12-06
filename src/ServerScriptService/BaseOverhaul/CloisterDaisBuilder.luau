--!strict
-- ServerScriptService/BaseOverhaul/CloisterDaisBuilder.luau
-- Builds the centerpiece and grand entrance of the compact circular Cloister Commons:
--   1. Wayfinder Dais (R = HubLayout.DaisRadius = 38): multi-ring inlaid marble/slate sanctuary plaza,
--      stepped central plinth, Gothic Sovereign Reliquary spire arch, counter-rotating brass Astral Orrery,
--      sculpted faceted Wayfinder Crystal, 2 inter-spoke seating bays, and 4 directional signposts.
--   2. Pilgrim's Way & Grand South Gate: matte crimson-and-gold inlaid processional runner from the
--      South Gate (Z = HubRadius) straight to HubArrival & the Dais, framed by a Gothic Cathedral Portal.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HubLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("HubLayout"))
local WorldSignStyle = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("WorldSignStyle"))
local PartKit = require(script.Parent:WaitForChild("PartKit"))
local WallsBuilder = require(script.Parent:WaitForChild("WallsBuilder"))
local GothicLanternSpawner = require(script.Parent:WaitForChild("GothicLanternSpawner"))

local CloisterDaisBuilder = {}

local makePart = PartKit.Part
local makeWedge = PartKit.Wedge
local makeCorner = PartKit.CornerWedge

-- Refined Gothic Sanctuary palette
local SLATE = Color3.fromRGB(62, 66, 74)
local SLATE_DARK = Color3.fromRGB(36, 40, 48)
local OBSIDIAN = Color3.fromRGB(22, 24, 32)
local LIMESTONE = Color3.fromRGB(168, 164, 154)
local MARBLE = Color3.fromRGB(204, 198, 186)
local COBBLE = Color3.fromRGB(116, 112, 98)
local CRIMSON = Color3.fromRGB(128, 24, 34)
local GOLD = Color3.fromRGB(204, 166, 86)
local BRASS_DARK = Color3.fromRGB(154, 120, 58)
local IRON = Color3.fromRGB(32, 34, 40)
local WOOD = Color3.fromRGB(84, 56, 36)
local HEDGE = Color3.fromRGB(44, 76, 40)
local CYAN = Color3.fromRGB(86, 224, 255)
local CYAN_CORE = Color3.fromRGB(210, 248, 255)
local WARM_GLOW = Color3.fromRGB(255, 174, 78)

local DAIS_EDGE = HubLayout.DaisRadius

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function polar(deg: number, r: number): (number, number)
	local a = math.rad(deg)
	return math.sin(a) * r, -math.cos(a) * r
end

local function facingCentre(root: CFrame, deg: number, r: number, y: number): CFrame
	local x, z = polar(deg, r)
	local pos = (root * CFrame.new(x, y, z)).Position
	local centre = (root * CFrame.new(0, y, 0)).Position
	if r < 0.01 then
		return CFrame.new(pos)
	end
	return CFrame.lookAt(pos, centre)
end

local function cylinderY(
	name: string,
	radius: number,
	height: number,
	topY: number,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	decorative: boolean,
	parent: Instance
): Part
	return makePart({
		Name = name,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, radius * 2, radius * 2),
		CFrame = cf * CFrame.new(0, topY - height * 0.5, 0) * CFrame.Angles(0, 0, math.pi * 0.5),
		Color = color,
		Material = material,
		Decorative = decorative,
		Parent = parent,
	})
end

local function flatStrip(
	name: string,
	root: CFrame,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	width: number,
	y: number,
	thick: number,
	color: Color3,
	material: Enum.Material,
	parent: Instance
): Part
	local a = Vector3.new(x0, 0, z0)
	local b = Vector3.new(x1, 0, z1)
	local mid = (a + b) * 0.5
	local len = (b - a).Magnitude
	return makePart({
		Name = name,
		Size = Vector3.new(width, thick, len),
		CFrame = root * CFrame.lookAt(Vector3.new(mid.X, y, mid.Z), Vector3.new(b.X, y, b.Z)),
		Color = color,
		Material = material,
		Decorative = true,
		Parent = parent,
	})
end

local function pointLight(parent: Instance, color: Color3, range: number, brightness: number): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
	return l
end

-- Refined Gothic timber-and-wrought-iron bench (cf at floor level, -Z is facing direction)
function CloisterDaisBuilder.BuildBench(name: string, cf: CFrame, parent: Instance)
	makePart({
		Name = name .. "_Seat",
		Size = Vector3.new(7.4, 0.42, 2.2),
		CFrame = cf * CFrame.new(0, 1.55, 0),
		Color = WOOD,
		Material = Enum.Material.WoodPlanks,
		Parent = parent,
	})
	makePart({
		Name = name .. "_BackUpper",
		Size = Vector3.new(7.4, 0.85, 0.34),
		CFrame = cf * CFrame.new(0, 3.05, 0.96) * CFrame.Angles(math.rad(-10), 0, 0),
		Color = WOOD,
		Material = Enum.Material.WoodPlanks,
		Decorative = true,
		Parent = parent,
	})
	makePart({
		Name = name .. "_BackLower",
		Size = Vector3.new(7.4, 0.55, 0.30),
		CFrame = cf * CFrame.new(0, 2.22, 0.84) * CFrame.Angles(math.rad(-10), 0, 0),
		Color = WOOD,
		Material = Enum.Material.WoodPlanks,
		Decorative = true,
		Parent = parent,
	})
	for _, side in { -1, 1 } do
		makePart({
			Name = name .. "_Leg",
			Size = Vector3.new(0.45, 1.5, 2.0),
			CFrame = cf * CFrame.new(side * 3.1, 0.75, 0),
			Color = IRON,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = parent,
		})
		makePart({
			Name = name .. "_Arm",
			Size = Vector3.new(0.38, 0.28, 2.1),
			CFrame = cf * CFrame.new(side * 3.55, 2.25, 0.05),
			Color = IRON,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = parent,
		})
		makePart({
			Name = name .. "_ArmPost",
			Size = Vector3.new(0.32, 0.75, 0.32),
			CFrame = cf * CFrame.new(side * 3.55, 1.85, -0.78),
			Color = IRON,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = parent,
		})
		makePart({
			Name = name .. "_Finial",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.44, 0.44, 0.44),
			CFrame = cf * CFrame.new(side * 3.55, 2.42, -0.82),
			Color = GOLD,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = parent,
		})
	end
end

-- Carved Gothic Stone Urn Planter with lush shrub/foliage crown
function CloisterDaisBuilder.BuildStoneUrn(name: string, cf: CFrame, parent: Instance, envSpawner: any?, scale: number?)
	local s = scale or 1.0
	makePart({
		Name = name .. "_Plinth",
		Size = Vector3.new(3.4, 0.7, 3.4) * s,
		CFrame = cf * CFrame.new(0, 0.35 * s, 0),
		Color = SLATE_DARK,
		Material = Enum.Material.Slate,
		Parent = parent,
	})
	cylinderY(name .. "_Stem", 0.95 * s, 1.1 * s, 1.75 * s, cf, SLATE, Enum.Material.Slate, true, parent)
	cylinderY(name .. "_Bowl", 1.75 * s, 1.2 * s, 2.85 * s, cf, SLATE, Enum.Material.Slate, false, parent)
	cylinderY(name .. "_Lip", 1.95 * s, 0.32 * s, 3.05 * s, cf, LIMESTONE, Enum.Material.Slate, true, parent)
	cylinderY(name .. "_GoldBand", 1.82 * s, 0.16 * s, 2.45 * s, cf, GOLD, Enum.Material.Metal, true, parent)
	cylinderY(name .. "_Soil", 1.55 * s, 0.25 * s, 2.95 * s, cf, Color3.fromRGB(58, 44, 30), Enum.Material.Ground, true, parent)

	if envSpawner and envSpawner.HasTemplate("WildForestShrub") then
		envSpawner.SpawnShrub(parent, cf * CFrame.new(0, 2.75 * s, 0), 0.72 * s)
	else
		makePart({
			Name = name .. "_Foliage",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3.0, 2.4, 3.0) * s,
			CFrame = cf * CFrame.new(0, 3.8 * s, 0),
			Color = HEDGE,
			Material = Enum.Material.Grass,
			Decorative = true,
			Parent = parent,
		})
	end
end

-- Sculpted stone & wrought-iron fire brazier
function CloisterDaisBuilder.BuildBrazier(
	name: string,
	cf: CFrame,
	parent: Instance,
	scale: number?,
	flameColor: Color3?,
	secondaryColor: Color3?,
	withLight: boolean?
)
	local s = scale or 1.0
	local primary = flameColor or Color3.fromRGB(255, 148, 44)
	local secondary = secondaryColor or Color3.fromRGB(210, 48, 22)

	makePart({
		Name = name .. "_Base",
		Size = Vector3.new(2.8, 0.8, 2.8) * s,
		CFrame = cf * CFrame.new(0, 0.4 * s, 0),
		Color = SLATE_DARK,
		Material = Enum.Material.Slate,
		Parent = parent,
	})
	makePart({
		Name = name .. "_Pedestal",
		Size = Vector3.new(1.8, 2.6, 1.8) * s,
		CFrame = cf * CFrame.new(0, 2.1 * s, 0),
		Color = SLATE,
		Material = Enum.Material.Slate,
		Parent = parent,
	})
	makePart({
		Name = name .. "_Trim",
		Size = Vector3.new(2.1, 0.26, 2.1) * s,
		CFrame = cf * CFrame.new(0, 3.45 * s, 0),
		Color = GOLD,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = parent,
	})
	local bowl = cylinderY(name .. "_Bowl", 1.55 * s, 0.95 * s, 4.45 * s, cf, IRON, Enum.Material.Metal, true, parent)
	cylinderY(name .. "_Rim", 1.72 * s, 0.22 * s, 4.52 * s, cf, IRON, Enum.Material.Metal, true, parent)
	local coal = cylinderY(name .. "_Embers", 1.25 * s, 0.25 * s, 4.48 * s, cf, primary, Enum.Material.Neon, true, parent)
	coal.Transparency = 0.15

	local fire = Instance.new("Fire")
	fire.Size = 3.8 * s
	fire.Heat = 6
	fire.Color = primary
	fire.SecondaryColor = secondary
	fire.Parent = bowl

	if withLight ~= false then
		pointLight(bowl, primary:Lerp(Color3.new(1, 1, 1), 0.2), 20 * s, 1.45)
	end
end

-- Sculpted Gothic Wayfinder Signpost with gilded directional SurfaceGui blade
local function buildWayfinderSignpost(
	parent: Instance,
	name: string,
	cf: CFrame,
	titleText: string,
	subText: string,
	accentColor: Color3
)
	local m = folder(name, parent)
	makePart({
		Name = "BasePlinth",
		Size = Vector3.new(2.2, 1.0, 2.2),
		CFrame = cf * CFrame.new(0, 0.5, 0),
		Color = SLATE_DARK,
		Material = Enum.Material.Slate,
		Parent = m,
	})
	makePart({
		Name = "BaseCap",
		Size = Vector3.new(1.7, 0.42, 1.7),
		CFrame = cf * CFrame.new(0, 1.22, 0),
		Color = SLATE,
		Material = Enum.Material.Slate,
		Decorative = true,
		Parent = m,
	})
	makePart({
		Name = "IronPost",
		Size = Vector3.new(0.52, 8.2, 0.52),
		CFrame = cf * CFrame.new(0, 5.3, 0),
		Color = IRON,
		Material = Enum.Material.Metal,
		Parent = m,
	})
	makePart({
		Name = "CollarRing",
		Size = Vector3.new(0.82, 0.26, 0.82),
		CFrame = cf * CFrame.new(0, 9.4, 0),
		Color = GOLD,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = m,
	})
	local orb = makePart({
		Name = "CrownOrb",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.82, 0.82, 0.82),
		CFrame = cf * CFrame.new(0, 10.1, 0),
		Color = accentColor,
		Material = Enum.Material.Neon,
		Decorative = true,
		Parent = m,
	})
	orb.Transparency = 0.1
	pointLight(orb, accentColor, 14, 1.0)

	-- Directional gilded plaque extending along +Z (pointing outward down the route, since cf's -Z faces Dais center)
	local bladeCF = cf * CFrame.new(0, 7.4, 2.7)
	makePart({
		Name = "BladeFrame",
		Size = Vector3.new(0.48, 1.9, 5.4),
		CFrame = bladeCF,
		Color = IRON,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = m,
	})
	makePart({
		Name = "BladeTrimTop",
		Size = Vector3.new(0.54, 0.16, 5.5),
		CFrame = bladeCF * CFrame.new(0, 1.0, 0),
		Color = accentColor,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = m,
	})
	makePart({
		Name = "BladeTrimBot",
		Size = Vector3.new(0.54, 0.16, 5.5),
		CFrame = bladeCF * CFrame.new(0, -1.0, 0),
		Color = accentColor,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = m,
	})
	makeWedge({
		Name = "ArrowTipTop",
		Size = Vector3.new(0.40, 0.95, 1.2),
		CFrame = bladeCF * CFrame.new(0, 0.47, 3.3) * CFrame.Angles(0, math.pi, 0),
		Color = accentColor,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = m,
	})
	makeWedge({
		Name = "ArrowTipBot",
		Size = Vector3.new(0.40, 0.95, 1.2),
		CFrame = bladeCF * CFrame.new(0, -0.47, 3.3) * CFrame.Angles(math.pi, 0, 0),
		Color = accentColor,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = m,
	})

	local facePlate = makePart({
		Name = "SignBladePlate",
		Size = Vector3.new(0.52, 1.7, 5.15),
		CFrame = bladeCF,
		Color = OBSIDIAN,
		Material = Enum.Material.Slate,
		Decorative = true,
		Parent = m,
	})
	WorldSignStyle.BuildSurfacePlaque(facePlate, Enum.NormalId.Right, titleText, subText, accentColor, 50)
	WorldSignStyle.BuildSurfacePlaque(facePlate, Enum.NormalId.Left, titleText, subText, accentColor, 50)
end

--============================================================================
-- 1. COMPACT GRAND WAYFINDER PLAZA & ASTRAL ORRERY (R = 38)
--============================================================================
function CloisterDaisBuilder.BuildWayfinderDais(model: Model, root: CFrame, envSpawner: any?)
	local f = folder("WayfinderDais", model)

	-- Multi-ring circular sanctuary floor (R = 38.0 matching HubLayout.DaisRadius)
	cylinderY("PlazaOuterCurb", DAIS_EDGE, 0.42, 0.42, root, SLATE_DARK, Enum.Material.Slate, false, f)
	cylinderY("PlazaPromenade", DAIS_EDGE - 1.2, 0.45, 0.45, root, LIMESTONE, Enum.Material.Marble, true, f)
	cylinderY("PlazaBrassRingOuter", 26.8, 0.48, 0.48, root, GOLD, Enum.Material.Metal, true, f)
	cylinderY("PlazaInnerSanctum", 25.8, 0.50, 0.50, root, Color3.fromRGB(52, 56, 66), Enum.Material.Slate, true, f)
	cylinderY("PlazaInnerBrass", 18.6, 0.52, 0.52, root, BRASS_DARK, Enum.Material.Metal, true, f)
	cylinderY("PlazaCoreMarble", 17.8, 0.54, 0.54, root, MARBLE, Enum.Material.Marble, true, f)

	-- Inlaid cardinal & diagonal brass compass rays
	for i = 0, 3 do
		makePart({
			Name = "CompassBrassBar",
			Size = Vector3.new(0.95, 0.05, (DAIS_EDGE - 2) * 2),
			CFrame = root * CFrame.new(0, 0.52 + i * 0.008, 0) * CFrame.Angles(0, math.rad(i * 45), 0),
			Color = BRASS_DARK,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = f,
		})
	end

	-- Glowing astral-cyan compass rays guiding the eye down each of the 6 plot spokes
	for index = 1, HubLayout.PlotCount do
		local delta = HubLayout.HubLandingPoint(index) - root.Position
		local deg = math.deg(math.atan2(delta.X, -delta.Z))
		local x0, z0 = polar(deg, 19.0)
		local x1, z1 = polar(deg, DAIS_EDGE - 3.2)
		flatStrip("SpokeBrassEdge_" .. index, root, x0, z0, x1, z1, 1.25, 0.51, 0.05, BRASS_DARK, Enum.Material.Metal, f)
		local line = flatStrip("WayLine_" .. index, root, x0, z0, x1, z1, 0.44, 0.54, 0.05, CYAN, Enum.Material.Neon, f)
		line.Transparency = 0.25
		local rx, rz = polar(deg, DAIS_EDGE - 2.0)
		local gem = makePart({
			Name = "WayGem_" .. index,
			Size = Vector3.new(1.4, 0.08, 1.4),
			CFrame = root * CFrame.new(rx, 0.54, rz) * CFrame.Angles(0, math.rad(45 - deg), 0),
			Color = CYAN,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		gem.Transparency = 0.2
	end

	-- 3-Tier stepped circular sanctuary dais (smooth walkable 0.85-stud steps)
	cylinderY("DaisTier1", 15.2, 0.88, 1.32, root, SLATE_DARK, Enum.Material.Slate, false, f)
	cylinderY("DaisTier1Rim", 15.35, 0.14, 1.36, root, BRASS_DARK, Enum.Material.Metal, true, f)
	cylinderY("DaisTier2", 12.6, 0.88, 2.20, root, MARBLE, Enum.Material.Marble, false, f)
	cylinderY("DaisTier2Rim", 12.75, 0.14, 2.24, root, GOLD, Enum.Material.Metal, true, f)
	cylinderY("DaisTier3", 9.8, 0.88, 3.08, root, SLATE_DARK, Enum.Material.Slate, false, f)
	cylinderY("DaisTier3Rim", 9.95, 0.14, 3.12, root, GOLD, Enum.Material.Metal, true, f)

	-- 4 Sanctuary Braziers flanking the stepped dais on diagonal corners
	for k, deg in { 45, 135, -135, -45 } do
		local bx, bz = polar(deg, 13.8)
		CloisterDaisBuilder.BuildBrazier(
			"DaisBrazier_" .. k,
			root * CFrame.new(bx, 1.32, bz),
			f,
			0.82,
			Color3.fromRGB(255, 152, 48),
			Color3.fromRGB(210, 56, 20),
			k % 2 == 1
		)
	end

	--========================================================================
	-- CENTERPIECE: SOVEREIGN'S ASTRAL RELIQUARY & WAYFINDER ORRERY
	--========================================================================
	local monument = Instance.new("Model")
	monument.Name = "WayfinderAstralReliquary"
	monument.Parent = f

	-- Octagonal carved stone pedestal (Y = 3.08 .. 11.2)
	for rotDeg = 0, 45, 45 do
		makePart({
			Name = "PedestalPlinth",
			Size = Vector3.new(8.2, 1.4, 8.2),
			CFrame = root * CFrame.new(0, 3.78, 0) * CFrame.Angles(0, math.rad(rotDeg), 0),
			Color = OBSIDIAN,
			Material = Enum.Material.Slate,
			Parent = monument,
		})
		makePart({
			Name = "PedestalShaft",
			Size = Vector3.new(6.8, 5.4, 6.8),
			CFrame = root * CFrame.new(0, 7.18, 0) * CFrame.Angles(0, math.rad(rotDeg), 0),
			Color = SLATE_DARK,
			Material = Enum.Material.Slate,
			Parent = monument,
		})
		makePart({
			Name = "PedestalCornice",
			Size = Vector3.new(8.0, 1.0, 8.0),
			CFrame = root * CFrame.new(0, 10.4, 0) * CFrame.Angles(0, math.rad(rotDeg), 0),
			Color = SLATE,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = monument,
		})
		makePart({
			Name = "PedestalGoldTrim",
			Size = Vector3.new(8.3, 0.26, 8.3),
			CFrame = root * CFrame.new(0, 10.95, 0) * CFrame.Angles(0, math.rad(rotDeg), 0),
			Color = GOLD,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = monument,
		})
	end

	-- Recessed glowing astral rune slits on the 4 cardinal pedestal faces
	for k = 0, 3 do
		local a = math.rad(k * 90)
		local pcf = root * CFrame.Angles(0, a, 0) * CFrame.new(0, 7.18, -3.46)
		makePart({
			Name = "RuneFrame_" .. k,
			Size = Vector3.new(1.8, 3.6, 0.16),
			CFrame = pcf,
			Color = GOLD,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = monument,
		})
		local rune = makePart({
			Name = "RuneSlit_" .. k,
			Size = Vector3.new(0.7, 2.7, 0.22),
			CFrame = pcf * CFrame.new(0, 0, -0.04),
			Color = CYAN,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = monument,
		})
		rune.Transparency = 0.15
	end

	-- 4 Soaring Gothic Flying-Buttress Arch Ribs framing the floating Orrery
	for k = 0, 3 do
		local a = math.rad(45 + k * 90)
		local arm = root * CFrame.Angles(0, a, 0)
		makePart({
			Name = "SpirePier_" .. k,
			Size = Vector3.new(1.4, 9.6, 1.4),
			CFrame = arm * CFrame.new(0, 15.8, -4.8),
			Color = SLATE_DARK,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = monument,
		})
		makePart({
			Name = "SpirePierGold_" .. k,
			Size = Vector3.new(1.65, 0.34, 1.65),
			CFrame = arm * CFrame.new(0, 20.6, -4.8),
			Color = GOLD,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = monument,
		})
		makePart({
			Name = "ButtressSpur_" .. k,
			Size = Vector3.new(1.05, 6.4, 1.05),
			CFrame = arm * CFrame.new(0, 13.6, -6.0) * CFrame.Angles(math.rad(-22), 0, 0),
			Color = OBSIDIAN,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = monument,
		})
		makeCorner({
			Name = "ShoulderPinnacle_" .. k,
			Size = Vector3.new(1.3, 3.6, 1.3),
			CFrame = arm * CFrame.new(0, 22.6, -5.2) * CFrame.Angles(0, math.rad(45), 0),
			Color = SLATE,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = monument,
		})
		makePart({
			Name = "ArchRibLow_" .. k,
			Size = Vector3.new(1.1, 6.0, 1.2),
			CFrame = arm * CFrame.new(0, 23.2, -3.8) * CFrame.Angles(math.rad(24), 0, 0),
			Color = SLATE,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = monument,
		})
		makePart({
			Name = "ArchRibHigh_" .. k,
			Size = Vector3.new(0.95, 5.6, 1.1),
			CFrame = arm * CFrame.new(0, 27.6, -1.65) * CFrame.Angles(math.rad(38), 0, 0),
			Color = SLATE_DARK,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = monument,
		})
		makePart({
			Name = "ArchRibGilt_" .. k,
			Size = Vector3.new(0.26, 5.4, 1.22),
			CFrame = arm * CFrame.new(0, 27.6, -1.65) * CFrame.Angles(math.rad(38), 0, 0),
			Color = GOLD,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = monument,
		})
	end

	-- Crown Finial Spire atop the 4 arches
	cylinderY("CrownRing", 1.9, 1.1, 30.6, root, GOLD, Enum.Material.Metal, true, monument)
	makePart({
		Name = "CrownLantern",
		Size = Vector3.new(1.25, 2.1, 1.25),
		CFrame = root * CFrame.new(0, 31.7, 0) * CFrame.Angles(0, math.rad(45), 0),
		Color = CYAN,
		Material = Enum.Material.Neon,
		Decorative = true,
		Parent = monument,
	})
	makePart({
		Name = "CrownNeedle",
		Size = Vector3.new(0.4, 4.4, 0.4),
		CFrame = root * CFrame.new(0, 34.8, 0) * CFrame.Angles(0, math.rad(45), 0),
		Color = GOLD,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = monument,
	})

	-- Sculpted Faceted Wayfinder Crystal suspended inside the open reliquary
	local crystalY = 20.6
	local crystalCF = root * CFrame.new(0, crystalY, 0)
	local crystal = makePart({
		Name = "WayfinderCrystal",
		Size = Vector3.new(2.1, 5.8, 2.1),
		CFrame = crystalCF * CFrame.Angles(0, math.rad(45), 0),
		Color = CYAN,
		Material = Enum.Material.Neon,
		Decorative = true,
		Parent = f,
	})
	crystal.Transparency = 0.12
	crystal:SetAttribute("BaseY", crystal.Position.Y)
	CollectionService:AddTag(crystal, "CommonsSpinner")

	for _, spec in {
		{ name = "WayfinderCrystalFacetA", size = Vector3.new(3.0, 3.4, 1.35), rot = CFrame.Angles(0, math.rad(45), 0), off = 0 },
		{ name = "WayfinderCrystalFacetB", size = Vector3.new(1.35, 3.4, 3.0), rot = CFrame.Angles(0, math.rad(45), 0), off = 0 },
		{ name = "WayfinderCrystalCore", size = Vector3.new(1.5, 4.2, 1.5), rot = CFrame.Angles(0, 0, 0), off = 0 },
	} do
		local facet = makePart({
			Name = spec.name,
			Size = spec.size,
			CFrame = crystalCF * CFrame.new(0, spec.off, 0) * spec.rot,
			Color = if spec.name == "WayfinderCrystalCore" then CYAN_CORE else CYAN,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		facet.Transparency = if spec.name == "WayfinderCrystalCore" then 0.0 else 0.25
		facet:SetAttribute("BaseY", facet.Position.Y)
		CollectionService:AddTag(facet, "CommonsSpinner")
	end

	pointLight(crystal, CYAN, 34, 2.1)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "CrystalSparkle"
	sparkle.Color = ColorSequence.new(CYAN_CORE, CYAN)
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.42),
		NumberSequenceKeypoint.new(0.6, 0.22),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkle.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparkle.Lifetime = NumberRange.new(1.8, 3.0)
	sparkle.Rate = 8
	sparkle.Speed = NumberRange.new(0.8, 2.4)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Acceleration = Vector3.new(0, 0.8, 0)
	sparkle.Parent = crystal

	-- Dual Counter-Rotating Brass Astral Orrery Rings orbiting the crystal
	local function buildOrreryRing(ringName: string, radius: number, segments: number, tilt: CFrame, speed: number, color: Color3)
		local ringModel = Instance.new("Model")
		ringModel.Name = ringName
		local pivot = makePart({
			Name = "Pivot",
			Size = Vector3.new(0.5, 0.5, 0.5),
			CFrame = crystalCF * tilt,
			Transparency = 1,
			Decorative = true,
			Parent = ringModel,
		})
		ringModel.PrimaryPart = pivot
		ringModel.WorldPivot = pivot.CFrame
		local chord = 2 * radius * math.tan(math.pi / segments) + 0.15
		for i = 0, segments - 1 do
			local ang = (i / segments) * math.tau
			local segCF = pivot.CFrame * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0, -radius)
			makePart({
				Name = "Seg_" .. i,
				Size = Vector3.new(chord, 0.34, 0.40),
				CFrame = segCF,
				Color = color,
				Material = Enum.Material.Metal,
				Decorative = true,
				Parent = ringModel,
			})
			if i % 4 == 0 then
				local node = makePart({
					Name = "Node_" .. i,
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(0.78, 0.78, 0.78),
					CFrame = segCF,
					Color = CYAN,
					Material = Enum.Material.Neon,
					Decorative = true,
					Parent = ringModel,
				})
				node.Transparency = 0.15
			end
		end
		ringModel:SetAttribute("SpinSpeed", speed)
		CollectionService:AddTag(ringModel, "CommonsOrreryRing")
		ringModel.Parent = f
	end

	buildOrreryRing("AstralOrreryOuter", 6.8, 16, CFrame.Angles(math.rad(24), 0, math.rad(14)), 0.38, GOLD)
	buildOrreryRing("AstralOrreryInner", 5.1, 16, CFrame.Angles(math.rad(-32), math.rad(35), math.rad(-18)), -0.58, BRASS_DARK)

	--========================================================================
	-- 2 CURVED PERIMETER SANCTUARY BAYS (in the wide ±100° WSW/ESE garden wedges)
	-- Completely clear of all 6 plot spokes and all 5 facility approaches!
	--========================================================================
	local bays = folder("PlazaBays", f)
	for idx, centerDeg in { -100, 100 } do
		local bay = folder("Bay_" .. idx, bays)
		for seg = -1, 1 do
			local d = centerDeg + seg * 7.5
			local bcf = facingCentre(root, d, DAIS_EDGE - 1.8, 0.45)
			makePart({
				Name = "BalustradeWall",
				Size = Vector3.new(5.2, 2.2, 1.25),
				CFrame = bcf * CFrame.new(0, 1.1, 0),
				Color = SLATE,
				Material = Enum.Material.Slate,
				Parent = bay,
			})
			makePart({
				Name = "BalustradeCap",
				Size = Vector3.new(5.4, 0.34, 1.55),
				CFrame = bcf * CFrame.new(0, 2.35, 0),
				Color = LIMESTONE,
				Material = Enum.Material.Slate,
				Decorative = true,
				Parent = bay,
			})
		end
		for sideIdx, offDeg in { -12.5, 12.5 } do
			local pcf = facingCentre(root, centerDeg + offDeg, DAIS_EDGE - 2.0, 0.45)
			makePart({
				Name = "BayPier",
				Size = Vector3.new(2.0, 3.4, 2.0),
				CFrame = pcf * CFrame.new(0, 1.7, 0),
				Color = SLATE_DARK,
				Material = Enum.Material.Slate,
				Parent = bay,
			})
			makePart({
				Name = "BayPierCap",
				Size = Vector3.new(2.4, 0.38, 2.4),
				CFrame = pcf * CFrame.new(0, 3.6, 0),
				Color = GOLD,
				Material = Enum.Material.Metal,
				Decorative = true,
				Parent = bay,
			})
			if GothicLanternSpawner.GetTemplate() ~= nil then
				local lcf = facingCentre(root, centerDeg + offDeg * 1.05, DAIS_EDGE - 4.4, 0.45)
				GothicLanternSpawner.Spawn(bay, lcf, string.format("DaisLantern_%d_%d", idx, sideIdx))
			end
		end
		CloisterDaisBuilder.BuildBench("PlazaBench_" .. idx, facingCentre(root, centerDeg, DAIS_EDGE - 5.2, 0.45), bay)
		CloisterDaisBuilder.BuildStoneUrn("PlazaUrn_" .. idx .. "_L", facingCentre(root, centerDeg - 8.5, DAIS_EDGE - 4.4, 0.45), bay, envSpawner, 0.78)
		CloisterDaisBuilder.BuildStoneUrn("PlazaUrn_" .. idx .. "_R", facingCentre(root, centerDeg + 8.5, DAIS_EDGE - 4.4, 0.45), bay, envSpawner, 0.78)
	end

	--========================================================================
	-- 4 GOTHIC DIRECTIONAL WAYFINDER SIGNPOSTS AT QUADRANT FORKS
	--========================================================================
	local signs = folder("WayfinderSignposts", f)
	local ref = HubLayout.ReforgeStation
	local rp = HubLayout.RaidPortal
	local lp = HubLayout.LeaderboardPlaza
	local pv = HubLayout.SanctuaryPavilion
	local refDeg = math.deg(math.atan2(ref.X, -ref.Z))
	local raidDeg = math.deg(math.atan2(rp.X, -rp.Z))
	local leadDeg = math.deg(math.atan2(lp.X, -lp.Z))
	local pavDeg = math.deg(math.atan2(pv.X, -pv.Z))
	local signpostSpecs = {
		{
			name = "Sign_Runesmith",
			deg = refDeg,
			off = -7.5,
			title = "RUNESMITH",
			sub = "WEAPON REFORGE",
			color = Color3.fromRGB(245, 166, 52),
		},
		{
			name = "Sign_Raid",
			deg = raidDeg,
			off = 7.5,
			title = "RAID PORTAL",
			sub = "WORLD BOSS RIFT",
			color = Color3.fromRGB(192, 132, 252),
		},
		{
			name = "Sign_Leaderboards",
			deg = leadDeg,
			off = -8.0,
			title = "HALL OF MASTERS",
			sub = "LEADERBOARDS",
			color = Color3.fromRGB(229, 192, 108),
		},
		{
			name = "Sign_Pavilion",
			deg = pavDeg,
			off = 8.0,
			title = "SANCTUARY HEARTH",
			sub = "PAVILION & OVERLOOK",
			color = Color3.fromRGB(86, 214, 168),
		},
	}
	for _, spec in signpostSpecs do
		local scf = facingCentre(root, spec.deg + spec.off, DAIS_EDGE - 1.5, 0.45)
		buildWayfinderSignpost(signs, spec.name, scf, spec.title, spec.sub, spec.color)
	end
end

--============================================================================
-- 2. PILGRIM'S WAY & GRAND GOTHIC SOUTH GATE (Z = 185 -> Z = 38)
--============================================================================
function CloisterDaisBuilder.BuildGrandTerrace(model: Model, root: CFrame, applyCobbleColliderStyle: (BasePart, Instance?) -> (), envSpawner: any?)
	local f = folder("PilgrimsWay", model)
	local hz = HubLayout.HubRadius
	local w = HubLayout.BoulevardWidth
	local arrivalLocalZ = HubLayout.HubArrival.Z - HubLayout.HubCentre.Z

	local blvd = flatStrip("Boulevard", root, 0, hz, 0, DAIS_EDGE, w, 0.17, 0.34, COBBLE, Enum.Material.Cobblestone, f)
	applyCobbleColliderStyle(blvd, model)
	for _, side in { -1, 1 } do
		flatStrip("BoulevardKerb_" .. (if side < 0 then "L" else "R"), root, side * (w * 0.5 + 0.35), hz, side * (w * 0.5 + 0.35), DAIS_EDGE, 0.72, 0.22, 0.44, SLATE_DARK, Enum.Material.Slate, f)
	end

	-- Matte crimson inlaid processional runner with brushed-gold stone borders & medallions
	flatStrip("CrimsonRunner", root, 0, hz, 0, DAIS_EDGE - 1, 9.6, 0.40, 0.06, CRIMSON, Enum.Material.Slate, f)
	for _, side in { -1, 1 } do
		flatStrip("RunnerGoldEdge_" .. (if side < 0 then "L" else "R"), root, side * 5.05, hz, side * 5.05, DAIS_EDGE - 1, 0.52, 0.41, 0.06, GOLD, Enum.Material.Metal, f)
		flatStrip("RunnerSlateTrim_" .. (if side < 0 then "L" else "R"), root, side * 5.65, hz, side * 5.65, DAIS_EDGE - 1, 0.70, 0.39, 0.06, SLATE_DARK, Enum.Material.Slate, f)
	end
	for rz = DAIS_EDGE + 18, hz - 20, 28 do
		makePart({
			Name = "RunnerMedallion",
			Size = Vector3.new(2.1, 0.07, 2.1),
			CFrame = root * CFrame.new(0, 0.42, rz) * CFrame.Angles(0, math.rad(45), 0),
			Color = GOLD,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = f,
		})
	end

	-- Authoritative HubArrival marker aligned with HubLayout.HubArrival
	makePart({
		Name = "HubArrival",
		Size = Vector3.new(10, 1, 6),
		CFrame = root * CFrame.new(0, 0.4, arrivalLocalZ),
		Transparency = 1,
		Decorative = true,
		Parent = f,
	})

	-- Ceremonial lining along Pilgrim's Way (outside boulevard & strictly clear of Ring Promenade at Z = 72)
	local lanternZ = { 54, 92, 132, 162 }
	for idx, bz in lanternZ do
		for _, side in { -1, 1 } do
			local bx = side * (w * 0.5 + 3.0)
			if GothicLanternSpawner.GetTemplate() ~= nil then
				local lpos = (root * CFrame.new(bx, 0, bz)).Position
				local lcf = CFrame.lookAt(lpos, (root * CFrame.new(0, 0, bz)).Position)
				GothicLanternSpawner.Spawn(f, lcf, string.format("PilgrimsLantern_%d_%s", idx, if side < 0 then "L" else "R"))
			end
		end
	end

	-- Ceremonial braziers & heraldic banner standards framing the southern approach
	for k, bz in { 112, 152 } do
		for _, side in { -1, 1 } do
			local bx = side * (w * 0.5 + 3.2)
			CloisterDaisBuilder.BuildBrazier(
				string.format("PilgrimsBrazier_%d_%s", k, if side < 0 then "L" else "R"),
				root * CFrame.new(bx, 0, bz),
				f,
				1.0,
				Color3.fromRGB(255, 138, 38),
				Color3.fromRGB(195, 36, 20),
				side == 1
			)
			local pole = root * CFrame.new(bx, 0, bz - 14)
			makePart({ Name = "BannerPlinth", Size = Vector3.new(2.1, 1.3, 2.1), CFrame = pole * CFrame.new(0, 0.65, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })
			makePart({ Name = "BannerPole", Size = Vector3.new(0.72, 17.5, 0.72), CFrame = pole * CFrame.new(0, 9.6, 0), Color = IRON, Material = Enum.Material.Metal, Parent = f })
			makePart({ Name = "BannerFinial", Shape = Enum.PartType.Ball, Size = Vector3.new(1.05, 1.05, 1.05), CFrame = pole * CFrame.new(0, 18.6, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
			makePart({ Name = "BannerBracket", Size = Vector3.new(0.55, 0.24, 0.24), CFrame = pole * CFrame.new(-side * 0.42, 17.2, 0), Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = f })
			WallsBuilder.SpawnBanner(
				f,
				string.format("PilgrimsBanner_%d_%s", k, if side < 0 then "L" else "R"),
				pole * CFrame.new(-side * 2.45, 17.2, 0),
				{ Scale = 1.1, DoubleSided = true, IncludeCrossbar = true }
			)
		end
	end

	-- Manicured stone-curbed garden hedgerows along the outer southern promenade
	for _, zSpan in { { 118, 130 }, { 158, 170 } } do
		local zMid = (zSpan[1] + zSpan[2]) * 0.5
		local zLen = zSpan[2] - zSpan[1]
		for _, side in { -1, 1 } do
			local hx = side * (w * 0.5 + 4.4)
			makePart({
				Name = "PromenadeHedgeKerb",
				Size = Vector3.new(2.6, 0.85, zLen),
				CFrame = root * CFrame.new(hx, 0.42, zMid),
				Color = SLATE_DARK,
				Material = Enum.Material.Slate,
				Parent = f,
			})
			makePart({
				Name = "PromenadeHedge",
				Size = Vector3.new(2.0, 2.1, zLen - 0.8),
				CFrame = root * CFrame.new(hx, 1.8, zMid),
				Color = HEDGE,
				Material = Enum.Material.Grass,
				Decorative = true,
				Parent = f,
			})
			CloisterDaisBuilder.BuildStoneUrn(
				"PromenadeUrn",
				root * CFrame.new(hx, 0, zSpan[1] - 1.5),
				f,
				envSpawner,
				0.80
			)
		end
	end

	--========================================================================
	-- GRAND GOTHIC CATHEDRAL SOUTH GATE (framing the Crimson Tower)
	--========================================================================
	local gate = folder("SouthGate", model)
	local gz = hz - 1.5
	local half = HubLayout.SouthGateWidth * 0.5

	for _, side in { -1, 1 } do
		local base = root * CFrame.new(side * (half + 4.5), 0, gz)
		makePart({ Name = "GateTowerPlinth", Size = Vector3.new(10.2, 4.5, 10.2), CFrame = base * CFrame.new(0, 2.25, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = gate })
		makePart({ Name = "GatePylon", Size = Vector3.new(8.2, 30, 8.2), CFrame = base * CFrame.new(0, 19.5, 0), Color = SLATE, Material = Enum.Material.Slate, Parent = gate })
		for _, cx in { -1, 1 } do
			for _, cz in { -1, 1 } do
				makePart({
					Name = "TowerPilaster",
					Size = Vector3.new(1.5, 33, 1.5),
					CFrame = base * CFrame.new(cx * 4.0, 18.0, cz * 4.0),
					Color = SLATE_DARK,
					Material = Enum.Material.Slate,
					Decorative = true,
					Parent = gate,
				})
			end
		end
		for _, y in { 9, 18, 27 } do
			makePart({ Name = "PylonBand", Size = Vector3.new(8.7, 0.95, 8.7), CFrame = base * CFrame.new(0, y, 0), Color = CRIMSON, Material = Enum.Material.Slate, Decorative = true, Parent = gate })
			makePart({ Name = "PylonGoldTrim", Size = Vector3.new(8.9, 0.24, 8.9), CFrame = base * CFrame.new(0, y + 0.55, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = gate })
		end
		for _, faceZ in { -1, 1 } do
			for _, wy in { 13.5, 22.5 } do
				makePart({
					Name = "LancetFrame",
					Size = Vector3.new(2.0, 5.2, 0.35),
					CFrame = base * CFrame.new(0, wy, faceZ * 4.12),
					Color = OBSIDIAN,
					Material = Enum.Material.Slate,
					Decorative = true,
					Parent = gate,
				})
				local pane = makePart({
					Name = "LancetGlow",
					Size = Vector3.new(1.15, 4.3, 0.42),
					CFrame = base * CFrame.new(0, wy, faceZ * 4.18),
					Color = WARM_GLOW,
					Material = Enum.Material.Neon,
					Decorative = true,
					Parent = gate,
				})
				pane.Transparency = 0.08
			end
		end
		makePart({ Name = "PylonCap", Size = Vector3.new(10.0, 2.2, 10.0), CFrame = base * CFrame.new(0, 35.5, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Decorative = true, Parent = gate })
		for _, cx in { -3.8, 0, 3.8 } do
			for _, cz in { -3.8, 3.8 } do
				makePart({
					Name = "TowerMerlon",
					Size = Vector3.new(2.0, 2.2, 1.4),
					CFrame = base * CFrame.new(cx, 37.6, cz),
					Color = SLATE_DARK,
					Material = Enum.Material.Slate,
					Decorative = true,
					Parent = gate,
				})
			end
		end
		for k = 0, 3 do
			makeWedge({
				Name = "SpireRoof_" .. k,
				Size = Vector3.new(6.8, 12.5, 3.4),
				CFrame = base * CFrame.Angles(0, math.rad(k * 90), 0) * CFrame.new(0, 42.8, 1.7),
				Color = OBSIDIAN,
				Material = Enum.Material.Slate,
				Decorative = true,
				Parent = gate,
			})
		end
		makePart({ Name = "SpireFinial", Size = Vector3.new(0.45, 4.4, 0.45), CFrame = base * CFrame.new(0, 50.8, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = gate })
		local beacon = makePart({ Name = "SpireBeacon", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.1, 1.1), CFrame = base * CFrame.new(0, 49.4, 0), Color = WARM_GLOW, Material = Enum.Material.Neon, Decorative = true, Parent = gate })
		pointLight(beacon, WARM_GLOW, 26, 1.4)
		makeWedge({
			Name = "ArchHaunch",
			Size = Vector3.new(5.0, 9.0, 10.5),
			CFrame = base * CFrame.new(-side * 8.2, 20.5, 0) * CFrame.Angles(math.pi, if side > 0 then math.pi * 0.5 else -math.pi * 0.5, 0),
			Color = SLATE_DARK,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = gate,
		})
	end

	local spanW = HubLayout.SouthGateWidth + 14
	makePart({ Name = "GateLintel", Size = Vector3.new(spanW, 4.6, 5.4), CFrame = root * CFrame.new(0, 26.8, gz), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = gate })
	makePart({ Name = "LintelUpperMold", Size = Vector3.new(spanW + 1.2, 1.1, 6.2), CFrame = root * CFrame.new(0, 29.4, gz), Color = SLATE, Material = Enum.Material.Slate, Decorative = true, Parent = gate })
	makePart({ Name = "LintelTrim", Size = Vector3.new(spanW + 1.4, 0.55, 6.4), CFrame = root * CFrame.new(0, 24.4, gz), Color = CRIMSON, Material = Enum.Material.Slate, Decorative = true, Parent = gate })
	makePart({ Name = "LintelGoldLine", Size = Vector3.new(spanW + 1.5, 0.25, 6.5), CFrame = root * CFrame.new(0, 24.0, gz), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = gate })

	for px = -18, 18, 4.5 do
		makePart({
			Name = "PortcullisBar",
			Size = Vector3.new(0.45, 3.0, 0.45),
			CFrame = root * CFrame.new(px, 23.0, gz),
			Color = IRON,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = gate,
		})
		makeCorner({
			Name = "PortcullisSpike",
			Size = Vector3.new(0.55, 1.4, 0.55),
			CFrame = root * CFrame.new(px, 20.9, gz) * CFrame.Angles(math.pi, math.rad(45), 0),
			Color = IRON,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = gate,
		})
	end
	makePart({ Name = "PortcullisRail", Size = Vector3.new(40, 0.48, 0.6), CFrame = root * CFrame.new(0, 22.8, gz), Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = gate })

	makePart({ Name = "PedimentCore", Size = Vector3.new(18, 5.2, 4.8), CFrame = root * CFrame.new(0, 32.2, gz), Color = SLATE_DARK, Material = Enum.Material.Slate, Decorative = true, Parent = gate })
	for _, side in { -1, 1 } do
		makeWedge({
			Name = "PedimentSlope",
			Size = Vector3.new(4.8, 5.2, 8.0),
			CFrame = root * CFrame.new(side * 13.0, 32.2, gz) * CFrame.Angles(0, if side > 0 then math.pi * 0.5 else -math.pi * 0.5, 0),
			Color = SLATE_DARK,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = gate,
		})
	end
	makePart({ Name = "PedimentSpire", Size = Vector3.new(0.65, 6.2, 0.65), CFrame = root * CFrame.new(0, 37.8, gz), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = gate })
	for _, faceZ in { -1, 1 } do
		local rose = makePart({
			Name = "TowerRoseCrest",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.3, 3.6, 3.6),
			CFrame = root * CFrame.new(0, 32.2, gz + faceZ * 2.5) * CFrame.Angles(0, math.pi * 0.5, 0),
			Color = Color3.fromRGB(220, 38, 56),
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = gate,
		})
		rose.Transparency = 0.15
	end

	makePart({
		Name = "TowerSignBacking",
		Size = Vector3.new(29.4, 6.4, 1.2),
		CFrame = root * CFrame.new(0, 26.8, gz),
		Color = GOLD,
		Material = Enum.Material.Metal,
		Decorative = true,
		Parent = gate,
	})
	local sign = makePart({
		Name = "TowerSign",
		Size = Vector3.new(28.4, 5.6, 5.9),
		CFrame = root * CFrame.new(0, 26.8, gz),
		Color = OBSIDIAN,
		Material = Enum.Material.Slate,
		Decorative = true,
		Parent = gate,
	})
	WorldSignStyle.BuildSurfacePlaque(sign, Enum.NormalId.Front, "THE INFINITE TOWER", "ENTER THE ASCENT", GOLD, 48)
	WorldSignStyle.BuildSurfacePlaque(sign, Enum.NormalId.Back, "THE INFINITE TOWER", "ENTER THE ASCENT", GOLD, 48)
end

return CloisterDaisBuilder
