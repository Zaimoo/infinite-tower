--!strict
-- ServerScriptService/BaseOverhaul/CloisterDistrictsBuilder.luau
-- Builds the dedicated facility sectors, concentric Ring Promenade, and 6 Plot Bridgeheads
-- around the compact circular Cloister Commons (R = 185):
--   * Concentric Cloister Ring Promenade (R = 72) smoothly linking all 6 plot spokes & 5 facility spokes
--   * Runesmith's Forge-Way (NW -50° straight approach + Forge Gateway Arch + Smithy Nook)
--   * Rift Watch / Raid Approach (NE +50° straight Rift-Way + Threshold Gate + Obsidian Staging Forecourt)
--   * Moonbridge Reflecting Garden (North 0° straight walk + Stone Moon-Arch to Reflecting Pool)
--   * Hall of Masters Leaderboard Court (SE +152.5° dedicated alcove with straight Ring spoke + 3 monuments)
--   * Sanctuary Hearth Pavilion & Tower Overlook (SW -152.5° mirrored octagonal pavilion + telescopes)
--   * East Ten-Biomes Sanctum Henge (ESE +100° compact 10-obelisk circle)
--   * Heraldic Plot Bridgeheads (Gate_1..6, Roman numerals I..VI)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HubLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("HubLayout"))
local WorldSignStyle = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("WorldSignStyle"))
local PartKit = require(script.Parent:WaitForChild("PartKit"))
local WallsBuilder = require(script.Parent:WaitForChild("WallsBuilder"))
local GothicLanternSpawner = require(script.Parent:WaitForChild("GothicLanternSpawner"))
local DaisBuilder = require(script.Parent:WaitForChild("CloisterDaisBuilder"))

local CloisterDistrictsBuilder = {}

local makePart = PartKit.Part
local makeWedge = PartKit.Wedge
local makeCorner = PartKit.CornerWedge

-- Palette
local SLATE = Color3.fromRGB(62, 66, 74)
local SLATE_DARK = Color3.fromRGB(36, 40, 48)
local OBSIDIAN = Color3.fromRGB(22, 24, 32)
local FLAGSTONE = Color3.fromRGB(98, 96, 94)
local LIMESTONE = Color3.fromRGB(168, 164, 154)
local COBBLE = Color3.fromRGB(116, 112, 98)
local CRIMSON = Color3.fromRGB(128, 24, 34)
local GOLD = Color3.fromRGB(204, 166, 86)
local BRASS_DARK = Color3.fromRGB(154, 120, 58)
local IRON = Color3.fromRGB(32, 34, 40)
local WOOD = Color3.fromRGB(84, 56, 36)
local WOOD_LIGHT = Color3.fromRGB(116, 82, 52)
local CYAN = Color3.fromRGB(86, 224, 255)
local AMBER = Color3.fromRGB(245, 166, 52)
local VIOLET = Color3.fromRGB(178, 108, 252)
local WARM_GLOW = Color3.fromRGB(255, 178, 86)

local ROMAN = { "I", "II", "III", "IV", "V", "VI" }
local DAIS_EDGE = HubLayout.DaisRadius
local RING_R = HubLayout.RingPromenadeRadius
local RING_W = HubLayout.RingPromenadeWidth

local BIOME_COLORS = {
	Color3.fromRGB(88, 170, 82), -- Verdant Ruins
	Color3.fromRGB(150, 92, 190), -- Fungal Hollow
	Color3.fromRGB(214, 184, 120), -- Ashen Dunes
	Color3.fromRGB(150, 210, 240), -- Frozen Citadel
	Color3.fromRGB(240, 120, 40), -- Infernal Foundry
	Color3.fromRGB(240, 200, 60), -- Thunder Highlands
	Color3.fromRGB(110, 50, 100), -- Corrupted Grove
	Color3.fromRGB(50, 170, 160), -- Sunken Sanctuary
	Color3.fromRGB(140, 110, 240), -- Astral Archives
	Color3.fromRGB(190, 30, 46), -- Abyssal Throne
}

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

local function bearingDelta(a: number, b: number): number
	return (a - b + 540) % 360 - 180
end

local function facingCentre(root: CFrame, deg: number, r: number, y: number): CFrame
	local x, z = polar(deg, r)
	local pos = (root * CFrame.new(x, y, z)).Position
	local centre = (root * CFrame.new(0, y, 0)).Position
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

local function pointLight(parent: Instance, color: Color3, range: number, brightness: number): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
	return l
end

-- Straight flagged stone path with beveled side kerbs between two hub-local XZ points
local function buildFlaggedPath(
	parent: Instance,
	name: string,
	root: CFrame,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	width: number,
	topY: number,
	deckColor: Color3,
	kerbColor: Color3,
	material: Enum.Material?
): CFrame
	local a = Vector3.new(x0, 0, z0)
	local b = Vector3.new(x1, 0, z1)
	local mid = (a + b) * 0.5
	local len = (b - a).Magnitude
	local cf = root * CFrame.lookAt(Vector3.new(mid.X, 0, mid.Z), Vector3.new(b.X, 0, b.Z))

	makePart({
		Name = name .. "_Deck",
		Size = Vector3.new(width, 0.34, len),
		CFrame = cf * CFrame.new(0, topY - 0.17, 0),
		Color = deckColor,
		Material = material or Enum.Material.Cobblestone,
		Decorative = true,
		Parent = parent,
	})
	for _, side in { -1, 1 } do
		makePart({
			Name = name .. "_Kerb",
			Size = Vector3.new(0.62, 0.44, len),
			CFrame = cf * CFrame.new(side * (width * 0.5 + 0.28), topY - 0.12, 0),
			Color = kerbColor,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = parent,
		})
	end
	return cf
end

--============================================================================
-- 1. CONCENTRIC CLOISTER RING PROMENADE (R = 72)
--============================================================================
function CloisterDistrictsBuilder.BuildRingPromenade(model: Model, root: CFrame, envSpawner: any?)
	local f = folder("RingPromenade", model)
	local ringR = RING_R
	local width = RING_W

	local ref = HubLayout.ReforgeStation
	local rp = HubLayout.RaidPortal
	local lp = HubLayout.LeaderboardPlaza
	local pv = HubLayout.SanctuaryPavilion
	local refDeg = math.deg(math.atan2(ref.X, -ref.Z))
	local raidDeg = math.deg(math.atan2(rp.X, -rp.Z))
	local leadDeg = math.deg(math.atan2(lp.X, -lp.Z))
	local pavDeg = math.deg(math.atan2(pv.X, -pv.Z))

	local crossings: { { deg: number, pad: number } } = {
		{ deg = 180, pad = 9.5 }, -- Pilgrim's Way (24 studs wide)
		{ deg = 0, pad = 4.2 }, -- Moonbridge Garden Walk
		{ deg = refDeg, pad = 4.6 }, -- Runesmith Forge-Way
		{ deg = raidDeg, pad = 4.6 }, -- Raid Rift-Way
		{ deg = leadDeg, pad = 4.6 }, -- Hall of Masters Leaderboard Spoke
		{ deg = pavDeg, pad = 4.6 }, -- Sanctuary Pavilion Spoke
	}
	local c = HubLayout.HubCentre
	for i = 1, HubLayout.PlotCount do
		local land = HubLayout.HubLandingPoint(i)
		local deg = math.deg(math.atan2(land.X - c.X, -(land.Z - c.Z)))
		table.insert(crossings, { deg = deg, pad = 5.4 })
	end

	local function isClear(deg: number): boolean
		for _, cr in crossings do
			if math.abs(bearingDelta(deg, cr.deg)) < cr.pad then
				return false
			end
		end
		return true
	end

	local stepDeg = 2
	local chord = 2 * ringR * math.tan(math.rad(stepDeg * 0.5)) + 0.48
	local segIdx = 0
	local inArc = false
	local arcStart = 0
	local arcs: { { a: number, b: number } } = {}

	for k = 0, 179 do
		local deg = -180 + (k + 0.5) * stepDeg
		if isClear(deg) then
			if not inArc then
				inArc = true
				arcStart = deg
			end
			segIdx += 1
			local cf = facingCentre(root, deg, ringR, 0)
			local yDrop = (segIdx % 4) * 0.006
			makePart({
				Name = "RingDeck_" .. segIdx,
				Size = Vector3.new(chord, 0.28, width),
				CFrame = cf * CFrame.new(0, 0.08 - yDrop, 0),
				Color = FLAGSTONE,
				Material = Enum.Material.Slate,
				Decorative = true,
				Parent = f,
			})
			for _, side in { -1, 1 } do
				makePart({
					Name = "RingKerb",
					Size = Vector3.new(chord + 0.08, 0.34, 0.52),
					CFrame = cf * CFrame.new(0, 0.13 - yDrop, side * (width * 0.5 + 0.24)),
					Color = SLATE_DARK,
					Material = Enum.Material.Slate,
					Decorative = true,
					Parent = f,
				})
			end
		else
			if inArc then
				table.insert(arcs, { a = arcStart, b = deg - stepDeg })
				inArc = false
			end
		end
	end
	if inArc then
		table.insert(arcs, { a = arcStart, b = 180 - stepDeg * 0.5 })
	end

	-- Dress wider arcs with stone bollards, midpoint Gothic lantern, and cozy garden benches
	for arcIdx, arc in ipairs(arcs) do
		local span = arc.b - arc.a
		local midDeg = (arc.a + arc.b) * 0.5
		if span >= 10 then
			for _, endDeg in { arc.a + 1.8, arc.b - 1.8 } do
				for _, side in { -1, 1 } do
					local bcf = facingCentre(root, endDeg, ringR + side * (width * 0.5 + 0.8), 0)
					makePart({
						Name = "RingBollard",
						Size = Vector3.new(1.05, 1.9, 1.05),
						CFrame = bcf * CFrame.new(0, 0.95, 0),
						Color = SLATE_DARK,
						Material = Enum.Material.Slate,
						Parent = f,
					})
					makePart({
						Name = "RingBollardCap",
						Size = Vector3.new(1.3, 0.28, 1.3),
						CFrame = bcf * CFrame.new(0, 2.04, 0),
						Color = LIMESTONE,
						Material = Enum.Material.Slate,
						Decorative = true,
						Parent = f,
					})
				end
			end
		end
		if span >= 16 then
			if GothicLanternSpawner.GetTemplate() ~= nil then
				local lcf = facingCentre(root, midDeg, ringR + width * 0.5 + 2.4, 0)
				GothicLanternSpawner.Spawn(f, lcf, "RingLantern_" .. arcIdx)
			end
			if span >= 26 then
				DaisBuilder.BuildBench("RingBench_" .. arcIdx, facingCentre(root, midDeg, ringR + width * 0.5 + 2.8, 0), f)
				DaisBuilder.BuildStoneUrn("RingUrn_" .. arcIdx .. "_L", facingCentre(root, midDeg - 6.0, ringR - width * 0.5 - 2.4, 0), f, envSpawner, 0.76)
				DaisBuilder.BuildStoneUrn("RingUrn_" .. arcIdx .. "_R", facingCentre(root, midDeg + 6.0, ringR - width * 0.5 - 2.4, 0), f, envSpawner, 0.76)
			end
		end
	end
end

--============================================================================
-- 2. RUNESMITH'S FORGE-WAY (NW -50° straight approach to ReforgeStation)
--============================================================================
function CloisterDistrictsBuilder.BuildRunesmithApproach(model: Model, root: CFrame, envSpawner: any?)
	local f = folder("RunesmithApproach", model)
	local ref = HubLayout.ReforgeStation
	local dist = math.sqrt(ref.X * ref.X + ref.Z * ref.Z)
	local ux, uz = ref.X / dist, ref.Z / dist -- unit direction from Dais -> Reforge
	local bridgeLandDist = dist + ref.BridgeHubZ -- ~85.3

	-- Straight dark-basalt Forge-Way from Dais edge (38) through Ring Promenade (72) directly onto bridge abutment
	buildFlaggedPath(
		f,
		"ForgeWay",
		root,
		ux * (DAIS_EDGE - 0.5),
		uz * (DAIS_EDGE - 0.5),
		ux * (bridgeLandDist + 1.5),
		uz * (bridgeLandDist + 1.5),
		11.0,
		0.30,
		Color3.fromRGB(76, 72, 68),
		SLATE_DARK,
		Enum.Material.Cobblestone
	)

	-- Glowing amber forge rune diamonds along the centerline
	for r = DAIS_EDGE + 10, bridgeLandDist - 6, 14 do
		local cf = CFrame.lookAt(
			(root * CFrame.new(ux * r, 0.32, uz * r)).Position,
			(root * CFrame.new(ref.X, 0.32, ref.Z)).Position
		)
		local rune = makePart({
			Name = "ForgePathRune",
			Size = Vector3.new(1.15, 0.06, 1.15),
			CFrame = cf * CFrame.Angles(0, math.rad(45), 0),
			Color = AMBER,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		rune.Transparency = 0.25
	end

	-- Runesmith's Forge Gateway Arch cleanly framing the bridge threshold right past the Ring Promenade
	local archR = math.max(RING_R + RING_W * 0.5 + 3.8, bridgeLandDist - 3.5)
	local archCF = CFrame.lookAt(
		(root * CFrame.new(ux * archR, 0, uz * archR)).Position,
		(root * CFrame.new(0, 0, 0)).Position
	)
	local archSpan = 15.6
	for _, side in { -1, 1 } do
		local pier = archCF * CFrame.new(side * (archSpan * 0.5 + 1.7), 0, 0)
		makePart({ Name = "ForgePierPlinth", Size = Vector3.new(4.2, 2.2, 4.2), CFrame = pier * CFrame.new(0, 1.1, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "ForgePierShaft", Size = Vector3.new(3.0, 13.0, 3.0), CFrame = pier * CFrame.new(0, 8.7, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "ForgePierCap", Size = Vector3.new(4.0, 1.3, 4.0), CFrame = pier * CFrame.new(0, 15.8, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Decorative = true, Parent = f })
		makePart({ Name = "ForgePierBand", Size = Vector3.new(3.3, 0.38, 3.3), CFrame = pier * CFrame.new(0, 11.4, 0), Color = AMBER, Material = Enum.Material.Metal, Decorative = true, Parent = f })
		makePart({
			Name = "ForgePierRune",
			Size = Vector3.new(0.42, 6.8, 0.18),
			CFrame = pier * CFrame.new(0, 7.8, -1.55),
			Color = AMBER,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		DaisBuilder.BuildBrazier("ForgeGateBrazier_" .. (if side < 0 then "L" else "R"), pier * CFrame.new(0, 16.4, 0), f, 0.82, AMBER, Color3.fromRGB(220, 68, 18), side == 1)
		makeWedge({
			Name = "ForgeArchHaunch",
			Size = Vector3.new(2.0, 3.8, 4.0),
			CFrame = pier * CFrame.new(-side * 3.3, 13.0, 0) * CFrame.Angles(math.pi, if side > 0 then math.pi * 0.5 else -math.pi * 0.5, 0),
			Color = IRON,
			Material = Enum.Material.Metal,
			Decorative = true,
			Parent = f,
		})
	end
	makePart({ Name = "ForgeArchBeam", Size = Vector3.new(archSpan + 4.2, 2.1, 2.5), CFrame = archCF * CFrame.new(0, 15.2, 0), Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	makePart({ Name = "ForgeArchTrim", Size = Vector3.new(archSpan + 4.6, 0.34, 2.8), CFrame = archCF * CFrame.new(0, 14.0, 0), Color = AMBER, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	local plate = makePart({
		Name = "ForgeGatewayPlaque",
		Size = Vector3.new(11.2, 2.5, 2.9),
		CFrame = archCF * CFrame.new(0, 15.4, 0),
		Color = OBSIDIAN,
		Material = Enum.Material.Slate,
		Decorative = true,
		Parent = f,
	})
	WorldSignStyle.BuildSurfacePlaque(plate, Enum.NormalId.Front, "RUNESMITH'S SANCTUARY", "WEAPON REFORGE", AMBER, 44)
	WorldSignStyle.BuildSurfacePlaque(plate, Enum.NormalId.Back, "RUNESMITH'S SANCTUARY", "WEAPON REFORGE", AMBER, 44)

	-- Flanking Forge-Way lanterns between Dais and Ring Promenade
	if GothicLanternSpawner.GetTemplate() ~= nil then
		local lr = 55
		for _, side in { -1, 1 } do
			local lcf = CFrame.lookAt(
				(root * CFrame.new(ux * lr - uz * side * 8.6, 0, uz * lr + ux * side * 8.6)).Position,
				(root * CFrame.new(ux * lr, 0, uz * lr)).Position
			)
			GothicLanternSpawner.Spawn(f, lcf, "ForgeWayLantern_" .. (if side < 0 then "L" else "R"))
		end
	end

	-- Compact Wayside Smithy Nook tucked beside the outer arch verge
	local nookR = 57
	local nookCF = CFrame.lookAt(
		(root * CFrame.new(ux * nookR - uz * 13.5, 0, uz * nookR + ux * 13.5)).Position,
		(root * CFrame.new(ux * nookR, 0, uz * nookR)).Position
	)
	makePart({ Name = "SmithyPad", Size = Vector3.new(8.2, 0.30, 6.4), CFrame = nookCF * CFrame.new(0, 0.15, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Decorative = true, Parent = f })
	makePart({ Name = "SmithyCrateA", Size = Vector3.new(2.5, 2.2, 2.5), CFrame = nookCF * CFrame.new(-2.1, 1.4, 1.0) * CFrame.Angles(0, 0.2, 0), Color = WOOD, Material = Enum.Material.WoodPlanks, Parent = f })
	makePart({ Name = "SmithyIngotBase", Size = Vector3.new(2.4, 1.3, 1.5), CFrame = nookCF * CFrame.new(1.8, 0.95, 1.0), Color = SLATE, Material = Enum.Material.Slate, Parent = f })
	for k = 0, 2 do
		makePart({ Name = "MoltenIngot_" .. k, Size = Vector3.new(1.3, 0.32, 0.60), CFrame = nookCF * CFrame.new(1.4 + (k % 2) * 0.75, 1.75 + math.floor(k / 2) * 0.35, 1.0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	end
	if envSpawner and envSpawner.HasTemplate("Outskirts_MossyBoulder") then
		envSpawner.SpawnOutskirtsBoulder(f, nookCF * CFrame.new(-4.8, 0, 2.0), 0.9)
	end
end

--============================================================================
-- 3. RIFT WATCH / RAID PORTAL APPROACH (NE +50° straight approach to RaidPortal)
--============================================================================
function CloisterDistrictsBuilder.BuildRaidApproach(model: Model, root: CFrame, _envSpawner: any?)
	local f = folder("RaidApproach", model)
	local rp = HubLayout.RaidPortal
	local dist = math.sqrt(rp.X * rp.X + rp.Z * rp.Z) -- ~132.0
	local ux, uz = rp.X / dist, rp.Z / dist
	local forecourtR = dist - 28 -- 104, exact match with HubLayout.RaidPortalLanding()!

	-- Straight obsidian Rift-Way from Dais edge through Ring Promenade straight into the Staging Forecourt
	buildFlaggedPath(
		f,
		"RiftWay",
		root,
		ux * (DAIS_EDGE - 0.5),
		uz * (DAIS_EDGE - 0.5),
		ux * (forecourtR + 10),
		uz * (forecourtR + 10),
		11.0,
		0.30,
		Color3.fromRGB(54, 48, 66),
		OBSIDIAN,
		Enum.Material.Slate
	)

	-- Glowing violet rune markers along the Rift-Way
	for r = DAIS_EDGE + 10, forecourtR - 12, 14 do
		local cf = CFrame.lookAt(
			(root * CFrame.new(ux * r, 0.32, uz * r)).Position,
			(root * CFrame.new(rp.X, 0.32, rp.Z)).Position
		)
		local rune = makePart({
			Name = "RiftPathRune",
			Size = Vector3.new(1.15, 0.06, 1.15),
			CFrame = cf * CFrame.Angles(0, math.rad(45), 0),
			Color = VIOLET,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		rune.Transparency = 0.25
	end

	-- Ceremonial Obsidian Staging Forecourt cleanly in front of the Raid Portal
	local forecourtCF = CFrame.lookAt(
		(root * CFrame.new(ux * forecourtR, 0, uz * forecourtR)).Position,
		(root * CFrame.new(rp.X, 0, rp.Z)).Position
	)
	cylinderY("RaidForecourtCurb", 15.4, 0.30, 0.30, forecourtCF, OBSIDIAN, Enum.Material.Slate, true, f)
	cylinderY("RaidForecourtDeck", 14.4, 0.34, 0.34, forecourtCF, Color3.fromRGB(44, 38, 56), Enum.Material.Slate, true, f)
	local ring = cylinderY("RaidForecourtRuneRing", 11.6, 0.08, 0.36, forecourtCF, VIOLET, Enum.Material.Neon, true, f)
	ring.Transparency = 0.35
	cylinderY("RaidForecourtInner", 10.8, 0.10, 0.37, forecourtCF, Color3.fromRGB(36, 32, 46), Enum.Material.Slate, true, f)

	-- 4 Obsidian Ward Bollards ringing the staging forecourt
	for k, angDeg in { -55, 55, -125, 125 } do
		local a = math.rad(angDeg)
		local bcf = forecourtCF * CFrame.new(math.sin(a) * 13.4, 0, -math.cos(a) * 13.4)
		makePart({ Name = "WardBollard_" .. k, Size = Vector3.new(1.5, 4.4, 1.5), CFrame = bcf * CFrame.new(0, 2.2, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Parent = f })
		local crystal = makePart({
			Name = "WardCrystal_" .. k,
			Size = Vector3.new(0.8, 1.7, 0.8),
			CFrame = bcf * CFrame.new(0, 5.4, 0) * CFrame.Angles(0, math.rad(45), 0),
			Color = VIOLET,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		crystal.Transparency = 0.12
	end

	-- Rift Watch Threshold Gate right past the Ring Promenade (R = 84) facing the Dais
	local gateR = RING_R + RING_W * 0.5 + 7.5
	local gateCF = CFrame.lookAt(
		(root * CFrame.new(ux * gateR, 0, uz * gateR)).Position,
		(root * CFrame.new(0, 0, 0)).Position
	)
	local gateSpan = 15.6
	for _, side in { -1, 1 } do
		local pier = gateCF * CFrame.new(side * (gateSpan * 0.5 + 1.7), 0, 0)
		makePart({ Name = "RiftPierBase", Size = Vector3.new(4.4, 2.2, 4.4), CFrame = pier * CFrame.new(0, 1.1, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "RiftPierShaft", Size = Vector3.new(3.0, 14.4, 3.0), CFrame = pier * CFrame.new(0, 9.4, 0), Color = Color3.fromRGB(32, 26, 44), Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "RiftPierBand", Size = Vector3.new(3.4, 0.42, 3.4), CFrame = pier * CFrame.new(0, 14.0, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
		makePart({ Name = "RiftPierRune", Size = Vector3.new(0.42, 7.8, 0.18), CFrame = pier * CFrame.new(0, 8.2, -1.55), Color = VIOLET, Material = Enum.Material.Neon, Decorative = true, Parent = f })
		local shard = makePart({
			Name = "RiftPierCrystal",
			Size = Vector3.new(1.25, 3.2, 1.25),
			CFrame = pier * CFrame.new(0, 18.8, 0) * CFrame.Angles(0, math.rad(45), 0),
			Color = VIOLET,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
		shard.Transparency = 0.1
		if side == 1 then
			pointLight(shard, VIOLET, 24, 1.5)
		end
		DaisBuilder.BuildBrazier(
			"RiftGateBrazier_" .. (if side < 0 then "L" else "R"),
			pier * CFrame.new(side * 3.5, 0, -1.8),
			f,
			0.86,
			Color3.fromRGB(190, 92, 255),
			Color3.fromRGB(120, 26, 170),
			side == -1
		)
	end
	makePart({ Name = "RiftArchBeam", Size = Vector3.new(gateSpan + 4.2, 2.0, 2.4), CFrame = gateCF * CFrame.new(0, 15.4, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Decorative = true, Parent = f })
	makePart({ Name = "RiftArchTrim", Size = Vector3.new(gateSpan + 4.6, 0.34, 2.7), CFrame = gateCF * CFrame.new(0, 14.3, 0), Color = VIOLET, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	local plate = makePart({
		Name = "RiftGatewayPlaque",
		Size = Vector3.new(10.6, 2.4, 2.8),
		CFrame = gateCF * CFrame.new(0, 15.6, 0),
		Color = OBSIDIAN,
		Material = Enum.Material.Slate,
		Decorative = true,
		Parent = f,
	})
	WorldSignStyle.BuildSurfacePlaque(plate, Enum.NormalId.Front, "RIFT WATCH", "WORLD RAID PORTAL", VIOLET, 44)
	WorldSignStyle.BuildSurfacePlaque(plate, Enum.NormalId.Back, "RIFT WATCH", "WORLD RAID PORTAL", VIOLET, 44)
end

--============================================================================
-- 4. MOONBRIDGE REFLECTING GARDEN (North 0° straight walk to Reflecting Pool)
--============================================================================
function CloisterDistrictsBuilder.BuildMoonbridgeGarden(model: Model, root: CFrame, envSpawner: any?)
	local f = folder("MoonbridgeGarden", model)

	-- Straight north stone walk from Dais edge through Ring Promenade straight to the Reflecting Pool
	buildFlaggedPath(f, "MoonbridgeWalk", root, 0, -(DAIS_EDGE - 0.5), 0, -98, 9.6, 0.28, FLAGSTONE, SLATE_DARK, Enum.Material.Slate)

	-- Graceful Stone Moon-Arch at (0, -86) framing the pond reflection
	local archCF = root * CFrame.new(0, 0, -86)
	local span = 12.8
	for _, side in { -1, 1 } do
		local p = archCF * CFrame.new(side * (span * 0.5 + 1.3), 0, 0)
		makePart({ Name = "MoonPierBase", Size = Vector3.new(3.4, 1.7, 3.4), CFrame = p * CFrame.new(0, 0.85, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "MoonPier", Size = Vector3.new(2.4, 10.6, 2.4), CFrame = p * CFrame.new(0, 7.0, 0), Color = SLATE, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "MoonPierCap", Size = Vector3.new(3.2, 0.85, 3.2), CFrame = p * CFrame.new(0, 12.6, 0), Color = LIMESTONE, Material = Enum.Material.Slate, Decorative = true, Parent = f })
		makeWedge({
			Name = "MoonArchCurve",
			Size = Vector3.new(2.0, 3.2, 3.6),
			CFrame = p * CFrame.new(-side * 2.9, 10.8, 0) * CFrame.Angles(math.pi, if side > 0 then math.pi * 0.5 else -math.pi * 0.5, 0),
			Color = SLATE,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = f,
		})
		DaisBuilder.BuildStoneUrn("MoonUrn_" .. (if side < 0 then "L" else "R"), p * CFrame.new(side * 3.1, 0, 1.6), f, envSpawner, 0.80)
	end
	makePart({ Name = "MoonArchLintel", Size = Vector3.new(span + 4.0, 1.9, 2.4), CFrame = archCF * CFrame.new(0, 12.9, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Decorative = true, Parent = f })
	makePart({ Name = "MoonArchRoof", Size = Vector3.new(span + 4.8, 0.50, 3.0), CFrame = archCF * CFrame.new(0, 14.0, 0), Color = LIMESTONE, Material = Enum.Material.Slate, Decorative = true, Parent = f })
	makePart({ Name = "MoonChain", Size = Vector3.new(0.20, 1.9, 0.20), CFrame = archCF * CFrame.new(0, 11.1, 0), Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	local lan = makePart({ Name = "MoonLantern", Size = Vector3.new(1.05, 1.35, 1.05), CFrame = archCF * CFrame.new(0, 9.7, 0), Color = WARM_GLOW, Material = Enum.Material.Neon, Decorative = true, Parent = f })
	pointLight(lan, WARM_GLOW, 20, 1.35)
end

--============================================================================
-- 5. HALL OF MASTERS — LEADERBOARD COURT (SE wedge, HubLayout.LeaderboardPlaza)
--============================================================================
function CloisterDistrictsBuilder.BuildLeaderboardPavilion(
	model: Model,
	root: CFrame,
	hubRoot: CFrame,
	applyCobbleColliderStyle: (BasePart, Instance?) -> (),
	envSpawner: any?
)
	local f = folder("LeaderboardPavilion", model)
	local p = root

	-- Straight radial cobblestone spoke connecting the Ring Promenade directly into the Hall of Masters apron
	local lp = HubLayout.LeaderboardPlaza
	local lpDist = math.sqrt(lp.X * lp.X + lp.Z * lp.Z)
	local lux, luz = lp.X / lpDist, lp.Z / lpDist
	buildFlaggedPath(
		f,
		"LeaderboardSpoke",
		hubRoot,
		lux * RING_R,
		luz * RING_R,
		lux * (lpDist - 10),
		luz * (lpDist - 10),
		12.0,
		0.30,
		COBBLE,
		SLATE_DARK,
		Enum.Material.Cobblestone
	)

	-- Compact stepped gothic stone apron (68 x 26) sized cleanly for the 3 Blender leaderboard monuments
	makePart({ Name = "PlazaApronBase", Size = Vector3.new(68, 0.5, 26), CFrame = p * CFrame.new(0, 0.25, -0.5), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })
	local deckPart = makePart({ Name = "PlazaApronDeck", Size = Vector3.new(63, 0.4, 21), CFrame = p * CFrame.new(0, 0.65, -0.5), Color = COBBLE, Material = Enum.Material.Cobblestone, Parent = f })
	applyCobbleColliderStyle(deckPart, model)
	makePart({ Name = "CenterMonolithStep", Size = Vector3.new(24, 0.6, 11), CFrame = p * CFrame.new(0, 1.15, 0.5), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })

	-- Authoritative mount points for the 3 Blender leaderboard monuments
	makePart({ Name = "BoardSlot_Donated", Size = Vector3.new(1, 1, 1), CFrame = p * CFrame.new(21.5, 0.85, -2.8) * CFrame.Angles(0, math.rad(16), 0), Transparency = 1, Decorative = true, Parent = f })
	makePart({ Name = "BoardSlot_Power", Size = Vector3.new(1, 1, 1), CFrame = p * CFrame.new(0, 1.45, 0), Transparency = 1, Decorative = true, Parent = f })
	makePart({ Name = "BoardSlot_Playtime", Size = Vector3.new(1, 1, 1), CFrame = p * CFrame.new(-21.5, 0.85, -2.8) * CFrame.Angles(0, math.rad(-16), 0), Transparency = 1, Decorative = true, Parent = f })

	-- Champions' Sculpted Gothic Framing Wings & Rear Plinth Rail
	local backdrop = folder("ChampionsColonnade", f)
	makePart({ Name = "RearBalustradeWall", Size = Vector3.new(62, 2.5, 2.0), CFrame = p * CFrame.new(0, 1.75, 11.0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = backdrop })
	makePart({ Name = "RearBalustradeCap", Size = Vector3.new(63, 0.42, 2.4), CFrame = p * CFrame.new(0, 3.15, 11.0), Color = LIMESTONE, Material = Enum.Material.Slate, Decorative = true, Parent = backdrop })
	makePart({ Name = "RearGoldRail", Size = Vector3.new(63.2, 0.20, 2.5), CFrame = p * CFrame.new(0, 3.40, 11.0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = backdrop })

	for side, nameSuffix in { [-1] = "R", [1] = "L" } do
		local wingCF = p * CFrame.new(side * 33.2, 0.5, 1.2) * CFrame.Angles(0, side * math.rad(-16), 0)
		makePart({ Name = "WingPierPlinth_" .. nameSuffix, Size = Vector3.new(4.8, 2.6, 4.8), CFrame = wingCF * CFrame.new(0, 1.3, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Parent = backdrop })
		makePart({ Name = "WingPierShaft_" .. nameSuffix, Size = Vector3.new(3.4, 15.5, 3.4), CFrame = wingCF * CFrame.new(0, 10.2, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = backdrop })
		makePart({ Name = "WingPierGoldBand_" .. nameSuffix, Size = Vector3.new(3.7, 0.42, 3.7), CFrame = wingCF * CFrame.new(0, 14.8, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = backdrop })
		makePart({ Name = "WingPierCap_" .. nameSuffix, Size = Vector3.new(4.4, 1.2, 4.4), CFrame = wingCF * CFrame.new(0, 18.4, 0), Color = SLATE, Material = Enum.Material.Slate, Decorative = true, Parent = backdrop })
		makeCorner({ Name = "WingPierSpire_" .. nameSuffix, Size = Vector3.new(2.0, 4.0, 2.0), CFrame = wingCF * CFrame.new(0, 21.0, 0) * CFrame.Angles(0, math.rad(45), 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Decorative = true, Parent = backdrop })
		local wingGlow = makePart({ Name = "WingLanternOrb_" .. nameSuffix, Shape = Enum.PartType.Ball, Size = Vector3.new(1.15, 1.15, 1.15), CFrame = wingCF * CFrame.new(0, 23.4, 0), Color = WARM_GLOW, Material = Enum.Material.Neon, Decorative = true, Parent = backdrop })
		if side == 1 then
			pointLight(wingGlow, WARM_GLOW, 26, 1.3)
		end

		local lanternCF = p * CFrame.new(side * 31.8, 0.85, -9.8)
		if GothicLanternSpawner.GetTemplate() ~= nil then
			GothicLanternSpawner.Spawn(f, lanternCF, "PlazaLantern_" .. nameSuffix)
		end
		DaisBuilder.BuildBrazier(
			"LeaderboardBrazier_" .. nameSuffix,
			p * CFrame.new(side * 28.8, 0.85, -6.6),
			f,
			0.86,
			Color3.fromRGB(255, 180, 72),
			Color3.fromRGB(210, 72, 24),
			side == -1
		)
		local pole = wingCF * CFrame.new(0, 0.5, -3.2)
		makePart({ Name = "HallBannerPole", Size = Vector3.new(0.62, 15.5, 0.62), CFrame = pole * CFrame.new(0, 7.75, 0), Color = IRON, Material = Enum.Material.Metal, Parent = f })
		makePart({ Name = "HallBannerFinial", Shape = Enum.PartType.Ball, Size = Vector3.new(0.90, 0.90, 0.90), CFrame = pole * CFrame.new(0, 15.8, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
		WallsBuilder.SpawnBanner(
			f,
			"HallBanner_" .. nameSuffix,
			pole * CFrame.new(-side * 2.0, 14.4, 0),
			{ Scale = 1.05, DoubleSided = true, IncludeCrossbar = true }
		)
		DaisBuilder.BuildStoneUrn("HallUrn_" .. nameSuffix, p * CFrame.new(side * 31.5, 0.85, -3.6), f, envSpawner, 0.80)
		local benchCF = p * CFrame.new(side * 23.0, 0.0, -14.8) * CFrame.Angles(0, math.pi + side * math.rad(24), 0)
		makePart({ Name = "BenchPad_" .. nameSuffix, Size = Vector3.new(8.8, 0.30, 4.8), CFrame = benchCF * CFrame.new(0, 0.15, 0), Color = FLAGSTONE, Material = Enum.Material.Slate, Decorative = true, Parent = f })
		DaisBuilder.BuildBench("LeaderboardBench_" .. nameSuffix, benchCF * CFrame.new(0, 0.30, 0), f)
	end
end

--============================================================================
-- 6. SANCTUARY HEARTH PAVILION & TOWER OVERLOOK (SW wedge, HubLayout.SanctuaryPavilion)
--============================================================================
function CloisterDistrictsBuilder.BuildSanctuaryPavilion(model: Model, root: CFrame, hubRoot: CFrame, _envSpawner: any?)
	local f = folder("Gazebo", model)

	-- Straight radial cobblestone spoke connecting Ring Promenade directly into the Sanctuary Pavilion
	local pv = HubLayout.SanctuaryPavilion
	local pvDist = math.sqrt(pv.X * pv.X + pv.Z * pv.Z)
	local vux, vuz = pv.X / pvDist, pv.Z / pvDist
	buildFlaggedPath(
		f,
		"PavilionSpoke",
		hubRoot,
		vux * RING_R,
		vuz * RING_R,
		vux * (pvDist - 14),
		vuz * (pvDist - 14),
		11.0,
		0.30,
		COBBLE,
		SLATE_DARK,
		Enum.Material.Cobblestone
	)
	if GothicLanternSpawner.GetTemplate() ~= nil then
		local lr = RING_R + 18
		for _, side in { -1, 1 } do
			local lpos = (hubRoot * CFrame.new(vux * lr - vuz * side * 8.2, 0, vuz * lr + vux * side * 8.2)).Position
			local lcf = CFrame.lookAt(lpos, (hubRoot * CFrame.new(vux * lr, 0, vuz * lr)).Position)
			GothicLanternSpawner.Spawn(f, lcf, "PavilionSpokeLantern_" .. (if side < 0 then "L" else "R"))
		end
	end

	-- Stepped octagonal gothic foundation (compact R = 16.5)
	local g = root
	cylinderY("PavilionStep1", 17.0, 0.72, 0.72, g, SLATE_DARK, Enum.Material.Slate, false, f)
	cylinderY("PavilionFloor", 15.4, 0.72, 1.44, g, FLAGSTONE, Enum.Material.Cobblestone, false, f)
	cylinderY("PavilionGoldRing", 10.0, 0.12, 1.48, g, BRASS_DARK, Enum.Material.Metal, true, f)

	local colR = 13.6
	local colH = 11.8
	for i = 0, 7 do
		local a = math.rad(i * 45 + 22.5)
		local cx, cz = math.sin(a) * colR, -math.cos(a) * colR
		local colCF = CFrame.lookAt((g * CFrame.new(cx, 1.44, cz)).Position, (g * CFrame.new(0, 1.44, 0)).Position)
		makePart({ Name = "PavilionPlinth", Size = Vector3.new(2.0, 2.0, 2.0), CFrame = colCF * CFrame.new(0, 1.0, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "PavilionColumn", Size = Vector3.new(1.2, colH - 1.8, 1.2), CFrame = colCF * CFrame.new(0, 2.0 + (colH - 1.8) * 0.5, 0), Color = WOOD, Material = Enum.Material.Wood, Parent = f })
		makePart({ Name = "PavilionCapital", Size = Vector3.new(1.85, 0.75, 1.85), CFrame = colCF * CFrame.new(0, colH + 0.35, 0), Color = SLATE, Material = Enum.Material.Slate, Decorative = true, Parent = f })
		makeWedge({ Name = "PavilionCorbel", Size = Vector3.new(0.50, 2.0, 2.0), CFrame = colCF * CFrame.new(0, colH - 0.9, -1.45) * CFrame.Angles(math.pi, 0, 0), Color = WOOD, Material = Enum.Material.Wood, Decorative = true, Parent = f })

		local nextA = math.rad((i + 1) * 45 + 22.5)
		local nx, nz = math.sin(nextA) * colR, -math.cos(nextA) * colR
		local midX, midZ = (cx + nx) * 0.5, (cz + nz) * 0.5
		local segLen = math.sqrt((nx - cx) ^ 2 + (nz - cz) ^ 2)
		local bayCF = CFrame.lookAt((g * CFrame.new(midX, 1.44, midZ)).Position, (g * CFrame.new(0, 1.44, 0)).Position)
		makePart({ Name = "PavilionBeam", Size = Vector3.new(segLen + 0.4, 1.0, 1.2), CFrame = bayCF * CFrame.new(0, colH + 0.75, 0), Color = WOOD, Material = Enum.Material.Wood, Decorative = true, Parent = f })
		makePart({ Name = "PavilionBeamTrim", Size = Vector3.new(segLen + 0.5, 0.26, 1.4), CFrame = bayCF * CFrame.new(0, colH + 1.3, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })

		-- Open on the NE spoke entrance (bays 0, 1) and south overlook (bay 4)
		local isEntrance = (i == 0 or i == 1 or i == 4)
		if not isEntrance then
			makePart({ Name = "PavilionRailWall", Size = Vector3.new(segLen - 1.3, 2.2, 0.95), CFrame = bayCF * CFrame.new(0, 1.1, 0), Color = SLATE, Material = Enum.Material.Slate, Parent = f })
			makePart({ Name = "PavilionRailCap", Size = Vector3.new(segLen - 1.0, 0.34, 1.25), CFrame = bayCF * CFrame.new(0, 2.35, 0), Color = LIMESTONE, Material = Enum.Material.Slate, Decorative = true, Parent = f })
			DaisBuilder.BuildBench("PavilionBench_" .. i, bayCF * CFrame.new(0, 0, -2.4), f)
		end
	end

	-- Multi-tiered ribbed octagonal gothic slate roof & warm lantern finial
	for i, tier in {
		{ r = 18.0, h = 1.5, top = 15.4, col = SLATE_DARK },
		{ r = 14.2, h = 1.6, top = 17.0, col = CRIMSON },
		{ r = 10.2, h = 1.7, top = 18.7, col = SLATE_DARK },
		{ r = 6.4, h = 1.6, top = 20.3, col = SLATE },
		{ r = 3.4, h = 1.4, top = 21.7, col = OBSIDIAN },
	} do
		cylinderY("PavilionRoof_" .. i, tier.r, tier.h, tier.top, g, tier.col, Enum.Material.Slate, true, f)
	end
	for i = 0, 7 do
		local a = math.rad(i * 45 + 22.5)
		local rcf = g * CFrame.Angles(0, a, 0) * CFrame.new(0, 18.4, -10.0) * CFrame.Angles(math.rad(-25), 0, 0)
		makePart({ Name = "RoofRib_" .. i, Size = Vector3.new(0.38, 0.42, 17.2), CFrame = rcf, Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	end
	makePart({ Name = "PavilionSpire", Size = Vector3.new(0.45, 3.8, 0.45), CFrame = g * CFrame.new(0, 23.6, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	local finial = makePart({ Name = "GazeboFinial", Shape = Enum.PartType.Ball, Size = Vector3.new(1.45, 1.45, 1.45), CFrame = g * CFrame.new(0, 22.2, 0), Color = WARM_GLOW, Material = Enum.Material.Neon, Decorative = true, Parent = f })
	pointLight(finial, WARM_GLOW, 20, 1.2)

	-- Central Sanctuary Hearth Brazier & chandelier
	DaisBuilder.BuildBrazier("SanctuaryHearth", g * CFrame.new(0, 1.44, 0), f, 1.15, Color3.fromRGB(255, 154, 48), Color3.fromRGB(220, 62, 18), true)
	makePart({ Name = "ChandelierChain", Size = Vector3.new(0.22, 4.0, 0.22), CFrame = g * CFrame.new(0, 12.8, 0), Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	cylinderY("ChandelierRing", 2.9, 0.26, 10.8, g, IRON, Enum.Material.Metal, true, f)
	for k = 0, 5 do
		local a = math.rad(k * 60)
		makePart({
			Name = "ChandelierCandle_" .. k,
			Size = Vector3.new(0.44, 0.68, 0.44),
			CFrame = g * CFrame.new(math.cos(a) * 2.7, 11.2, math.sin(a) * 2.7),
			Color = WARM_GLOW,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = f,
		})
	end

	-- Twin brass Tower Overlook telescopes on the southern balcony aimed straight at the Crimson Tower peak
	local towerTop = Vector3.new(0, 320, 0)
	for _, x in { -4.2, 4.2 } do
		local base = g * CFrame.new(x, 1.44, 12.4)
		makePart({ Name = "TelescopeBase", Size = Vector3.new(2.0, 0.45, 2.0), CFrame = base * CFrame.new(0, 0.22, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = f })
		makePart({ Name = "TelescopeStand", Size = Vector3.new(0.60, 3.6, 0.60), CFrame = base * CFrame.new(0, 2.0, 0), Color = IRON, Material = Enum.Material.Metal, Parent = f })
		local pivot = (base * CFrame.new(0, 4.1, 0)).Position
		makePart({ Name = "TelescopeTube", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4.4, 0.90, 0.90), CFrame = CFrame.lookAt(pivot, towerTop) * CFrame.Angles(0, math.pi * 0.5, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
		makePart({ Name = "TelescopeLens", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.48, 1.08, 1.08), CFrame = CFrame.lookAt(pivot, towerTop) * CFrame.new(0, 0, -2.0) * CFrame.Angles(0, math.pi * 0.5, 0), Color = BRASS_DARK, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	end
end

--============================================================================
-- 7. TEN-BIOMES SANCTUM HENGE (East +100° green wedge)
--============================================================================
function CloisterDistrictsBuilder.BuildBiomeStones(model: Model, root: CFrame, _hubRoot: CFrame)
	local f = folder("BiomeStones", model)
	local c = root

	-- Compact stepped circular ancient flagstone sanctum terrace (R = 19)
	cylinderY("SanctumOuterStep", 19.0, 0.40, 0.40, c, SLATE_DARK, Enum.Material.Slate, false, f)
	cylinderY("SanctumTerrace", 17.6, 0.44, 0.82, c, FLAGSTONE, Enum.Material.Cobblestone, false, f)
	cylinderY("SanctumBrassRing", 11.8, 0.12, 0.86, c, BRASS_DARK, Enum.Material.Metal, true, f)
	cylinderY("SanctumInnerDisk", 11.1, 0.14, 0.88, c, SLATE_DARK, Enum.Material.Slate, true, f)

	-- Central Astrolabe Biome Altar with floating prism
	cylinderY("AltarStep", 4.4, 0.60, 1.45, c, SLATE, Enum.Material.Slate, false, f)
	makePart({ Name = "StoneAltar", Size = Vector3.new(3.8, 2.9, 3.8), CFrame = c * CFrame.new(0, 2.85, 0) * CFrame.Angles(0, math.rad(45), 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Parent = f })
	makePart({ Name = "AltarTrim", Size = Vector3.new(4.2, 0.32, 4.2), CFrame = c * CFrame.new(0, 4.35, 0) * CFrame.Angles(0, math.rad(45), 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = f })
	local prism = makePart({
		Name = "BiomeSanctumPrism",
		Size = Vector3.new(1.4, 3.0, 1.4),
		CFrame = c * CFrame.new(0, 7.1, 0) * CFrame.Angles(0, math.rad(45), 0),
		Color = CYAN,
		Material = Enum.Material.Neon,
		Decorative = true,
		Parent = f,
	})
	prism.Transparency = 0.12
	prism:SetAttribute("BaseY", prism.Position.Y)
	CollectionService:AddTag(prism, "CommonsSpinner")
	pointLight(prism, CYAN, 20, 1.3)

	-- 10 Sculpted Tapered Gothic Biome Obelisks (carrying BiomeIndex = 1..10)
	for i, color in BIOME_COLORS do
		local a = math.rad((i - 1) * 36)
		local h = 9.0 + ((i * 3) % 4) * 1.0
		local basePos = (c * CFrame.new(math.sin(a) * 15.2, 0.82, -math.cos(a) * 15.2)).Position
		local face = CFrame.lookAt(basePos, (c * CFrame.new(0, 0.82, 0)).Position)

		makePart({ Name = string.format("MenhirPlinth_%02d", i), Size = Vector3.new(3.6, 1.3, 2.8), CFrame = face * CFrame.new(0, 0.65, 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Parent = f })
		local stone = makePart({
			Name = string.format("Menhir_%02d", i),
			Size = Vector3.new(2.6, h, 1.8),
			CFrame = face * CFrame.new(0, 1.3 + h * 0.5, 0) * CFrame.Angles(0, 0, math.rad(((i % 3) - 1) * 2)),
			Color = SLATE_DARK:Lerp(color, 0.35),
			Material = Enum.Material.Slate,
			Parent = f,
		})
		stone:SetAttribute("BiomeIndex", i)
		makePart({ Name = "MenhirCap", Size = Vector3.new(2.9, 0.40, 2.1), CFrame = face * CFrame.new(0, 1.3 + h + 0.2, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Decorative = true, Parent = stone })
		local rune = makePart({ Name = "Rune", Size = Vector3.new(0.38, h * 0.60, 0.16), CFrame = face * CFrame.new(0, 1.5 + h * 0.5, -0.94), Color = color, Material = Enum.Material.Neon, Decorative = true, Parent = stone })
		rune.Transparency = 0.2
		local shard = makePart({
			Name = "BiomeCrystal",
			Size = Vector3.new(0.78, 1.75, 0.78),
			CFrame = face * CFrame.new(0, 1.3 + h + 1.85, 0) * CFrame.Angles(0, math.rad(45), 0),
			Color = color,
			Material = Enum.Material.Neon,
			Decorative = true,
			Parent = stone,
		})
		shard.Transparency = 0.15
	end
end

--============================================================================
-- 8. HERALDIC PLOT BRIDGEHEAD GATEWAYS (Gate_1..6)
--============================================================================
function CloisterDistrictsBuilder.BuildGateLandings(
	model: Model,
	root: CFrame,
	plotColors: { Color3 },
	applyCobbleColliderStyle: (BasePart, Instance?) -> (),
	envSpawner: any?
)
	local landings = folder("GateLandings", model)
	local c = HubLayout.HubCentre

	local function edgeCF(x: number, z: number, nx: number, nz: number, y: number): CFrame
		local pos = (root * CFrame.new(x, y, z)).Position
		return CFrame.lookAt(pos, pos - Vector3.new(nx, 0, nz))
	end

	for index = 1, HubLayout.PlotCount do
		local slot = HubLayout.PlotSlots[index]
		local land = HubLayout.HubLandingPoint(index)
		local plotColor = plotColors[index] or GOLD
		local g = folder("Gate_" .. index, landings)
		g:SetAttribute("PlotIndex", index)

		local apron = edgeCF(land.X - c.X - slot.DX * 8, land.Z - c.Z - slot.DZ * 8, slot.DX, slot.DZ, 0)
		local apronPart = makePart({
			Name = "Apron",
			Size = Vector3.new(24, 0.34, 16),
			CFrame = apron * CFrame.new(0, 0.17, 0),
			Color = COBBLE,
			Material = Enum.Material.Cobblestone,
			Decorative = true,
			Parent = g,
		})
		applyCobbleColliderStyle(apronPart, model)

		cylinderY("GateMedallionBorder", 3.4, 0.10, 0.30, apron, BRASS_DARK, Enum.Material.Metal, true, g)
		local rune = cylinderY("GateRune", 2.9, 0.10, 0.32, apron, plotColor:Lerp(CYAN, 0.35), Enum.Material.Neon, true, g)
		rune.Transparency = 0.35

		local pierHalfSpan = 13.0
		for _, side in { -1, 1 } do
			local post = apron * CFrame.new(side * pierHalfSpan, 0, 5.2)
			makePart({ Name = "GatePierPlinth", Size = Vector3.new(3.6, 2.0, 3.6), CFrame = post * CFrame.new(0, 1.0, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = g })
			makePart({ Name = "BannerPylon", Size = Vector3.new(2.7, 13.4, 2.7), CFrame = post * CFrame.new(0, 8.7, 0), Color = SLATE, Material = Enum.Material.Slate, Parent = g })
			makePart({ Name = "GatePierCap", Size = Vector3.new(3.5, 1.1, 3.5), CFrame = post * CFrame.new(0, 15.8, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Decorative = true, Parent = g })
			makePart({ Name = "GatePierColorBand", Size = Vector3.new(3.0, 0.52, 3.0), CFrame = post * CFrame.new(0, 13.4, 0), Color = plotColor, Material = Enum.Material.Slate, Decorative = true, Parent = g })
			makePart({ Name = "GatePierGoldTrim", Size = Vector3.new(3.1, 0.22, 3.1), CFrame = post * CFrame.new(0, 13.8, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = g })
			local lantern = makePart({ Name = "PierLanternCore", Size = Vector3.new(1.05, 1.55, 1.05), CFrame = post * CFrame.new(0, 17.2, 0), Color = WARM_GLOW, Material = Enum.Material.Neon, Decorative = true, Parent = g })
			makeCorner({ Name = "PierLanternRoof", Size = Vector3.new(1.75, 1.55, 1.75), CFrame = post * CFrame.new(0, 18.7, 0) * CFrame.Angles(0, math.rad(45), 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Decorative = true, Parent = g })
			if side == 1 then
				pointLight(lantern, WARM_GLOW, 20, 1.2)
			end
			makePart({ Name = "BannerArm", Size = Vector3.new(0.4, 0.4, 4.0), CFrame = post * CFrame.new(0, 12.8, -2.0), Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = g })
			WallsBuilder.SpawnBanner(
				g,
				"GateBanner_" .. (if side < 0 then "L" else "R"),
				post * CFrame.new(0, 12.6, -2.5) * CFrame.Angles(0, math.pi * 0.5, 0),
				{ Scale = 1.0, DoubleSided = true, IncludeCrossbar = true }
			)
			DaisBuilder.BuildStoneUrn("GateUrn_" .. (if side < 0 then "L" else "R"), post * CFrame.new(side * 2.6, 0, -2.4), g, envSpawner, 0.76)
		end

		local archCenter = apron * CFrame.new(0, 15.0, 5.2)
		makePart({ Name = "GateArchBeam", Size = Vector3.new(pierHalfSpan * 2, 1.05, 1.05), CFrame = archCenter, Color = IRON, Material = Enum.Material.Metal, Decorative = true, Parent = g })
		makePart({ Name = "GateArchGoldRail", Size = Vector3.new(pierHalfSpan * 2 - 2, 0.24, 1.25), CFrame = archCenter * CFrame.new(0, 0.62, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = g })
		local shield = makePart({
			Name = "PlotCrestShield",
			Size = Vector3.new(7.2, 2.7, 1.45),
			CFrame = archCenter * CFrame.new(0, 0.4, 0),
			Color = OBSIDIAN,
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = g,
		})
		WorldSignStyle.BuildSurfacePlaque(shield, Enum.NormalId.Front, "FORT " .. (ROMAN[index] or tostring(index)), nil, plotColor, 46)
		WorldSignStyle.BuildSurfacePlaque(shield, Enum.NormalId.Back, "FORT " .. (ROMAN[index] or tostring(index)), nil, plotColor, 46)
	end
end

return CloisterDistrictsBuilder
