--!strict
-- CloisterBuilder.luau
-- ModuleScript: builds the Cloister Commons, the compact circular sanctuary garden hub (R = 185)
-- north of the tower gate (GDD §3.5):
--   * Circular ground deck with exact circular Runesmith chasm cutout, outer stone kerb,
--     circular Gothic rim wall with buttress piers, & rocky underside
--   * Clean radial + concentric circulation: Pilgrim's Way, 6 straight plot spokes,
--     Ring Promenade (R = 72), and direct radial facility approaches
--   * Compact Wayfinder Dais & rotating Astral Orrery (CloisterDaisBuilder)
--   * Grand Gothic Cathedral South Gate (CloisterDaisBuilder)
--   * Dedicated facility districts & Heraldic Plot Bridgeheads Gate_1..6 (CloisterDistrictsBuilder)
--   * Lush circular meadow groves, West Sakura Orchard, Reflecting Pool, & East Biome Sanctum
-- Hub-local frame: origin at HubLayout.HubCentre, y = 0 is the walking surface (world Y = 12),
-- -Z is north (away from the tower), +Z is south (toward the tower gate).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HubLayout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("HubLayout"))
local PartKit = require(script.Parent:WaitForChild("PartKit"))
local GothicLanternSpawner = require(script.Parent:WaitForChild("GothicLanternSpawner"))
local DaisBuilder = require(script.Parent:WaitForChild("CloisterDaisBuilder"))
local DistrictsBuilder = require(script.Parent:WaitForChild("CloisterDistrictsBuilder"))

local CloisterBuilder = {}

--============================================================================
-- CONFIGURATION TABLE
--============================================================================
CloisterBuilder.Config = {
	RandomSeed = 6502026,
	TopThickness = 6,
	WallHeight = 3.5,
	PathWidth = 14,
	PlazaRadius = HubLayout.DaisRadius,
	PavilionScale = 1.0,

	-- Banner colour per plot (Plot_1 .. Plot_6), shown on each gate landing & crest shield
	PlotColors = {
		Color3.fromRGB(196, 58, 58),
		Color3.fromRGB(214, 142, 46),
		Color3.fromRGB(90, 172, 72),
		Color3.fromRGB(56, 160, 160),
		Color3.fromRGB(66, 128, 204),
		Color3.fromRGB(154, 92, 208),
	},
}

-- Palette
local GRASS = Color3.fromRGB(64, 92, 52)
local SLATE = Color3.fromRGB(58, 62, 68)
local SLATE_DARK = Color3.fromRGB(40, 42, 48)
local OBSIDIAN = Color3.fromRGB(24, 26, 34)
local COBBLE = Color3.fromRGB(116, 112, 98)
local GOLD = Color3.fromRGB(204, 166, 86)
local WOOD = Color3.fromRGB(92, 64, 42)
local HEDGE = Color3.fromRGB(40, 70, 38)
local WARM_GLOW = Color3.fromRGB(255, 184, 92)
local ROCK_UPPER = Color3.fromRGB(65, 68, 72)
local ROCK_DEEP = Color3.fromRGB(42, 45, 50)
local OAK_LEAVES = { Color3.fromRGB(72, 128, 60), Color3.fromRGB(88, 142, 66), Color3.fromRGB(64, 116, 56) }
local PINE_NEEDLES = Color3.fromRGB(46, 92, 52)

local activeHubCobbleMeshes = false

local function getHubPathHydrator(): any
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local mod = assets and assets:FindFirstChild("HubPathMeshHydrator")
	if mod and mod:IsA("ModuleScript") then
		return require(mod)
	end
	return nil
end

local function applyCobbleColliderStyle(part: BasePart, model: Instance?)
	-- On the circular hub, procedural cobblestone paths & kerbs are the authoritative visible paths.
	if HubLayout.IsCircular then
		return
	end
	local hasMeshes = activeHubCobbleMeshes or (model ~= nil and model:FindFirstChild("HubCobblePaths") ~= nil)
	if not hasMeshes then
		local cur: Instance? = part.Parent
		for _ = 1, 3 do
			if not cur then
				break
			end
			if cur:FindFirstChild("HubCobblePaths") then
				hasMeshes = true
				break
			end
			cur = cur.Parent
		end
	end
	if hasMeshes then
		part.Transparency = 1
		part.CastShadow = false
	end
end

local cachedEnvSpawner: any = nil
local function getEnvSpawner(): any
	if not cachedEnvSpawner then
		cachedEnvSpawner = require(script.Parent:WaitForChild("EnvironmentSpawner"))
	end
	return cachedEnvSpawner
end

--============================================================================
-- HELPER FUNCTIONS
--============================================================================
local makePart = PartKit.Part
local makeWedge = PartKit.Wedge
local makeCorner = PartKit.CornerWedge

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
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

--============================================================================
-- CIRCULAR HUB GEOMETRY
--============================================================================
local function walkCircle(
	radius: number,
	segments: number,
	fn: (number, number, number, number, number, number) -> ()
)
	local n = math.max(12, segments)
	local stepAngle = (math.pi * 2) / n
	local chord = 2 * radius * math.tan(stepAngle * 0.5)
	for i = 1, n do
		local a = (i - 0.5) * stepAngle
		local nx, nz = math.sin(a), -math.cos(a)
		fn(nx * radius, nz * radius, nx, nz, chord, i)
	end
end

local function edgeCF(root: CFrame, x: number, z: number, nx: number, nz: number, y: number): CFrame
	local pos = (root * CFrame.new(x, y, z)).Position
	return CFrame.lookAt(pos, pos - Vector3.new(nx, 0, nz))
end

local function layerDrop(index: number, step: number?): number
	return (index % 6 + 1) * (step or 0.025)
end

local BARRIER_HEIGHT = 20

local function nearAny(x: number, z: number, points: { { number } }, radius: number): boolean
	for _, p in points do
		if (x - p[1]) ^ 2 + (z - p[2]) ^ 2 < (radius + (p[3] or 0)) ^ 2 then
			return true
		end
	end
	return false
end

local function outerOpenings(): { { number } }
	local list = {}
	local c = HubLayout.HubCentre
	for i = 1, HubLayout.PlotCount do
		local land = HubLayout.HubLandingPoint(i)
		table.insert(list, { land.X - c.X, land.Z - c.Z, HubLayout.PlotGateWidth * 0.5 })
	end
	table.insert(list, { 0, HubLayout.HubRadius, HubLayout.SouthGateWidth * 0.5 })
	return list
end

local DAIS_EDGE = HubLayout.DaisRadius
local RING_R = HubLayout.RingPromenadeRadius
local RING_HALF_W = HubLayout.RingPromenadeWidth * 0.5

-- Clean radial plot spokes + Pilgrim's Way boulevard (keep Pilgrim's Way last).
local function gardenPaths(): { { number } }
	local c = HubLayout.HubCentre
	local list = {}
	for i = 1, HubLayout.PlotCount do
		local land = HubLayout.HubLandingPoint(i)
		local lx, lz = land.X - c.X, land.Z - c.Z
		local len = math.sqrt(lx * lx + lz * lz)
		local ux, uz = lx / len, lz / len
		-- Stop 8 studs inside the rim where GateLanding apron sits seamlessly
		table.insert(list, { ux * (len - 8), uz * (len - 8), ux * DAIS_EDGE, uz * DAIS_EDGE, CloisterBuilder.Config.PathWidth })
	end
	-- Keep Pilgrim's Way last: buildEdges & spawnGardenLanterns treat list[#list] as the terrace-built boulevard.
	table.insert(list, { 0, HubLayout.HubRadius, 0, DAIS_EDGE, HubLayout.BoulevardWidth })
	return list
end

-- Clean straight radial facility approaches (for garden scatter clearance)
local function facilityPaths(): { { number } }
	local ref = HubLayout.ReforgeStation
	local refDist = math.sqrt(ref.X * ref.X + ref.Z * ref.Z)
	local rux, ruz = ref.X / refDist, ref.Z / refDist
	local refBridgeDist = refDist + ((ref :: any).BridgeHubZ or -42.5)

	local rp = HubLayout.RaidPortal
	local rpDist = math.sqrt(rp.X * rp.X + rp.Z * rp.Z)
	local pux, puz = rp.X / rpDist, rp.Z / rpDist

	local lp = HubLayout.LeaderboardPlaza
	local lpDist = math.sqrt(lp.X * lp.X + lp.Z * lp.Z)
	local lux, luz = lp.X / lpDist, lp.Z / lpDist

	local pv = HubLayout.SanctuaryPavilion
	local pvDist = math.sqrt(pv.X * pv.X + pv.Z * pv.Z)
	local vux, vuz = pv.X / pvDist, pv.Z / pvDist

	return {
		{ rux * DAIS_EDGE, ruz * DAIS_EDGE, rux * (refBridgeDist + 2), ruz * (refBridgeDist + 2), 12 }, -- Runesmith Forge-Way
		{ pux * DAIS_EDGE, puz * DAIS_EDGE, pux * 106, puz * 106, 12 }, -- Raid Rift-Way
		{ 0, -DAIS_EDGE, 0, -96, 11 }, -- North Moonbridge Walk
		{ lux * RING_R, luz * RING_R, lux * (lpDist - 12), luz * (lpDist - 12), 12 }, -- Hall of Masters Leaderboard Spoke
		{ vux * RING_R, vuz * RING_R, vux * (pvDist - 14), vuz * (pvDist - 14), 11 }, -- Sanctuary Pavilion Spoke
	}
end

local function segmentDistance(px: number, pz: number, seg: { number }): number
	local dx, dz = seg[3] - seg[1], seg[4] - seg[2]
	local denom = dx * dx + dz * dz
	if denom < 1e-6 then
		return math.sqrt((px - seg[1]) ^ 2 + (pz - seg[2]) ^ 2)
	end
	local t = math.clamp(((px - seg[1]) * dx + (pz - seg[2]) * dz) / denom, 0, 1)
	return math.sqrt((seg[1] + t * dx - px) ^ 2 + (seg[2] + t * dz - pz) ^ 2)
end

-- Circular Gothic Rim Wall with sculpted stone buttress piers + glowing finial lanterns
local function circularEdgeWall(
	parent: Instance,
	root: CFrame,
	radius: number,
	inset: number,
	height: number,
	openings: { { number } },
	outwardIsDrop: boolean
)
	local barriers = folder("InvisibleEdgeBarriers", parent)
	local barrierZ = if outwardIsDrop then 1.6 else -1.6

	local function buildButtressPier(cf: CFrame, withGlow: boolean)
		makePart({ Name = "RimButtress", Size = Vector3.new(3.6, height + 3.4, 3.2), CFrame = cf * CFrame.new(0, (height + 3.4) * 0.5, 0), Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = parent })
		makePart({ Name = "RimButtressCap", Size = Vector3.new(4.2, 0.7, 3.8), CFrame = cf * CFrame.new(0, height + 3.6, 0), Color = SLATE, Material = Enum.Material.Slate, Decorative = true, Parent = parent })
		makePart({ Name = "RimButtressTrim", Size = Vector3.new(3.8, 0.24, 3.4), CFrame = cf * CFrame.new(0, height + 2.8, 0), Color = GOLD, Material = Enum.Material.Metal, Decorative = true, Parent = parent })
		if withGlow then
			makePart({ Name = "RimFinialGlow", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.1, 1.1), CFrame = cf * CFrame.new(0, height + 4.8, 0), Color = WARM_GLOW, Material = Enum.Material.Neon, Decorative = true, Parent = parent })
		else
			makeCorner({ Name = "RimFinialSpire", Size = Vector3.new(1.6, 2.2, 1.6), CFrame = cf * CFrame.new(0, height + 5.0, 0) * CFrame.Angles(0, math.rad(45), 0), Color = OBSIDIAN, Material = Enum.Material.Slate, Decorative = true, Parent = parent })
		end
	end

	walkCircle(radius, 96, function(x, z, nx, nz, len, idx)
		if nearAny(x, z, openings, 2) then
			return
		end
		local cf = edgeCF(root, x - nx * inset, z - nz * inset, nx, nz, 0)
		local h = height + layerDrop(idx, 0.025)
		makePart({
			Name = "EdgeWall",
			Size = Vector3.new(len + 0.65, h, 2 + (idx % 3) * 0.02),
			CFrame = cf * CFrame.new(0, h * 0.5, 0),
			Color = SLATE,
			Material = Enum.Material.Slate,
			Parent = parent,
		})
		local barrier = makePart({
			Name = "Barrier",
			Size = Vector3.new(len + 0.65, BARRIER_HEIGHT, 1),
			CFrame = cf * CFrame.new(0, BARRIER_HEIGHT * 0.5, barrierZ),
			Transparency = 1,
			CastShadow = false,
			Parent = barriers,
		})
		barrier.CanQuery = false
		barrier.CanTouch = false
		if idx % 2 == 0 then
			makePart({
				Name = "EdgeCrenel",
				Size = Vector3.new(5.6, 1.2, 2.4),
				CFrame = cf * CFrame.new(0, height + 0.6, 0),
				Color = SLATE_DARK,
				Material = Enum.Material.Slate,
				Decorative = true,
				Parent = parent,
			})
		end
		if idx % 4 == 0 then
			buildButtressPier(cf, idx % 8 == 0)
		end
	end)
end

-- Tapered rock clusters hanging under the floating circular island
local function rockChunk(parent: Instance, base: CFrame, w: number, d: number, depth: number, rng: Random)
	local y = -CloisterBuilder.Config.TopThickness
	for tier = 1, 3 do
		local t = (tier - 1) / 2
		local h = depth / 3
		makePart({
			Name = "RockTier",
			Size = Vector3.new(w * (1 - t * 0.55), h + 2, d * (1 - t * 0.55)),
			CFrame = base * CFrame.new(0, y - h * 0.5, 0) * CFrame.Angles(0, math.rad(rng:NextNumber(-8, 8)), 0),
			Color = ROCK_UPPER:Lerp(ROCK_DEEP, t),
			Material = Enum.Material.Slate,
			Decorative = true,
			Parent = parent,
		})
		y -= h
	end
	makeWedge({
		Name = "RockSpike",
		Size = Vector3.new(w * 0.35, depth * 0.5, d * 0.35),
		CFrame = base * CFrame.new(0, y - depth * 0.2, 0) * CFrame.Angles(math.pi, rng:NextNumber(0, math.pi), 0),
		Color = ROCK_DEEP,
		Material = Enum.Material.Slate,
		Decorative = true,
		Parent = parent,
	})
end

--============================================================================
-- A. CIRCULAR GROUND DECK & ROCKY UNDERSIDE (with exact circular Runesmith chasm cutout)
--============================================================================
local function emitRightWedgeXZ(
	parent: Instance,
	root: CFrame,
	th: number,
	r90x: number,
	r90z: number,
	p1x: number,
	p1z: number,
	p2x: number,
	p2z: number
)
	local dx1, dz1 = p1x - r90x, p1z - r90z
	local l1 = math.sqrt(dx1 * dx1 + dz1 * dz1)
	local dx2, dz2 = p2x - r90x, p2z - r90z
	local l2 = math.sqrt(dx2 * dx2 + dz2 * dz2)
	if l1 < 0.08 or l2 < 0.08 then
		return
	end
	local u1 = root:VectorToWorldSpace(Vector3.new(dx1 / l1, 0, dz1 / l1))
	local u2 = root:VectorToWorldSpace(Vector3.new(dx2 / l2, 0, dz2 / l2))
	local yAxis = u1
	local zAxis = -u2
	local xAxis = yAxis:Cross(zAxis)
	local center = (root * CFrame.new(r90x + dx1 * 0.5 + dx2 * 0.5, -th * 0.5, r90z + dz1 * 0.5 + dz2 * 0.5)).Position
	makeWedge({
		Name = "CommonsSurface",
		Size = Vector3.new(th, l1, l2),
		CFrame = CFrame.fromMatrix(center, xAxis, yAxis, zAxis),
		Color = GRASS,
		Material = Enum.Material.Grass,
		Parent = parent,
	})
end

-- Splits any flat XZ triangle into 2 zero-overlap right-angle WedgeParts along its longest edge.
local function emitFlatTriangleXZ(
	parent: Instance,
	root: CFrame,
	th: number,
	ax: number,
	az: number,
	bx: number,
	bz: number,
	cx: number,
	cz: number
)
	local dab = (bx - ax) ^ 2 + (bz - az) ^ 2
	local dbc = (cx - bx) ^ 2 + (cz - bz) ^ 2
	local dca = (ax - cx) ^ 2 + (az - cz) ^ 2
	local px, pz, qx, qz, ox, oz
	if dab >= dbc and dab >= dca then
		px, pz, qx, qz, ox, oz = ax, az, bx, bz, cx, cz
	elseif dbc >= dab and dbc >= dca then
		px, pz, qx, qz, ox, oz = bx, bz, cx, cz, ax, az
	else
		px, pz, qx, qz, ox, oz = cx, cz, ax, az, bx, bz
	end
	local dx, dz = qx - px, qz - pz
	local lenSq = dx * dx + dz * dz
	if lenSq < 1e-4 then
		return
	end
	local t = math.clamp(((ox - px) * dx + (oz - pz) * dz) / lenSq, 0, 1)
	local hx, hz = px + dx * t, pz + dz * t
	emitRightWedgeXZ(parent, root, th, hx, hz, px, pz, ox, oz)
	emitRightWedgeXZ(parent, root, th, hx, hz, qx, qz, ox, oz)
end

local function buildGround(model: Model, root: CFrame, cfg: typeof(CloisterBuilder.Config), rng: Random): Part
	local f = folder("Ground", model)
	local R = HubLayout.HubRadius
	local th = cfg.TopThickness

	local anchor = makePart({
		Name = "CommonsCentreAnchor",
		Size = Vector3.new(2, th, 2),
		CFrame = root * CFrame.new(0, -th * 0.5, 0),
		Color = GRASS,
		Material = Enum.Material.Grass,
		Decorative = true,
		Parent = f,
	})
	anchor.Transparency = 1

	local reforge = HubLayout.ReforgeStation
	local ax, az = reforge.X, reforge.Z
	local hr = (reforge :: any).HoleRadius or 36

	-- Exact 60-sector circular deck with circular Runesmith chasm hole (zero gaps, zero overlap, zero z-fighting)
	local M = 60
	local outerX = table.create(M)
	local outerZ = table.create(M)
	local innerX = table.create(M)
	local innerZ = table.create(M)
	for k = 1, M do
		local a = ((k - 1) / M) * math.pi * 2
		local ox, oz = math.cos(a) * R, math.sin(a) * R
		outerX[k] = ox
		outerZ[k] = oz
		local dx, dz = ox - ax, oz - az
		local d = math.sqrt(dx * dx + dz * dz)
		innerX[k] = ax + hr * (dx / d)
		innerZ[k] = az + hr * (dz / d)
	end
	for k = 1, M do
		local kn = (k % M) + 1
		emitFlatTriangleXZ(f, root, th, innerX[k], innerZ[k], innerX[kn], innerZ[kn], outerX[kn], outerZ[kn])
		emitFlatTriangleXZ(f, root, th, innerX[k], innerZ[k], outerX[kn], outerZ[kn], outerX[k], outerZ[k])
	end

	-- Circular stone outer kerb framing the entire R = 185 rim
	walkCircle(R, 60, function(x, z, nx, nz, len, idx)
		makePart({
			Name = "OuterKerb",
			Size = Vector3.new(len + 0.7, th - 0.1, 6),
			CFrame = edgeCF(root, x - nx * 2.9, z - nz * 2.9, nx, nz, -0.3 - layerDrop(idx)) * CFrame.new(0, -(th - 0.1) * 0.5, 0),
			Color = SLATE,
			Material = Enum.Material.Slate,
			Parent = f,
		})
	end)

	-- Circular rocky underside (keeping strictly clear of the Runesmith chasm hole)
	local under = folder("RockyUnderside", f)
	walkCircle(R - 46, 18, function(x, z, nx, nz)
		if (x - ax) ^ 2 + (z - az) ^ 2 < (hr + 56) ^ 2 then
			return
		end
		rockChunk(under, edgeCF(root, x, z, nx, nz, 0), rng:NextNumber(58, 78), 72, rng:NextNumber(44, 68), rng)
	end)
	rockChunk(under, root * CFrame.new(42, 0, 26), 170, 190, 128, rng)
	rockChunk(under, root * CFrame.new(-36, 0, 74), 110, 120, 96, rng)

	return anchor
end

--============================================================================
-- B. CIRCULAR RIM WALL & CLEAN RADIAL PLOT SPOKES
--============================================================================
local function buildEdges(model: Model, root: CFrame, cfg: typeof(CloisterBuilder.Config))
	circularEdgeWall(folder("RimWall", model), root, HubLayout.HubRadius, 1.5, cfg.WallHeight, outerOpenings(), true)

	activeHubCobbleMeshes = false
	local hydrator = getHubPathHydrator()
	if hydrator and type(hydrator.BuildHubPaths) == "function" then
		local cobbleModel = hydrator.BuildHubPaths(model, root)
		activeHubCobbleMeshes = (not HubLayout.IsCircular) and cobbleModel ~= nil and #cobbleModel:GetChildren() > 0
	end

	-- 6 clean, straight radial cobblestone spokes with beveled slate kerbs from Dais -> each Plot Bridgehead
	local walk = folder("GardenPaths", model)
	local paths = gardenPaths()
	for i = 1, #paths - 1 do
		local p = paths[i]
		local a = Vector3.new(p[1], 0, p[2])
		local b = Vector3.new(p[3], 0, p[4])
		local mid = (a + b) * 0.5
		local len = (b - a).Magnitude
		local cf = root * CFrame.lookAt(Vector3.new(mid.X, 0, mid.Z), Vector3.new(b.X, 0, b.Z))
		local w = p[5]
		local t = 0.34
		local gp = makePart({
			Name = "GardenPath",
			Size = Vector3.new(w, t, len),
			CFrame = cf * CFrame.new(0, t * 0.5, 0),
			Color = COBBLE,
			Material = Enum.Material.Cobblestone,
			Decorative = true,
			Parent = walk,
		})
		applyCobbleColliderStyle(gp, model)
		for _, side in { -1, 1 } do
			makePart({
				Name = "GardenPathKerb",
				Size = Vector3.new(0.68, 0.44, len),
				CFrame = cf * CFrame.new(side * (w * 0.5 + 0.32), 0.22, 0),
				Color = SLATE_DARK,
				Material = Enum.Material.Slate,
				Decorative = true,
				Parent = walk,
			})
		end
	end
end

--============================================================================
-- C. TREES, ORCHARDS & CIRCULAR SANCTUARY LANDSCAPING
--============================================================================
local function oakTree(parent: Instance, base: CFrame, rng: Random, scaleOverride: number?)
	local s = scaleOverride or rng:NextNumber(0.90, 1.22)
	local envSpawner = getEnvSpawner()
	if envSpawner.HasTemplate("HeroOakTree") then
		envSpawner.SpawnOak(parent, base, s, rng)
		return
	end
	makePart({ Name = "OakTrunk", Size = Vector3.new(2.2, 9, 2.2) * s, CFrame = base * CFrame.new(0, 4.5 * s, 0), Color = WOOD, Material = Enum.Material.Wood, Parent = parent })
	for j, b in { { 0, 11, 0, 12 }, { -3.2, 9.6, 1.6, 9 }, { 3, 9.8, -1.8, 8.5 }, { 0.6, 13.6, 0.4, 8 } } do
		makePart({ Name = "OakCanopy_" .. j, Shape = Enum.PartType.Ball, Size = Vector3.one * b[4] * s, CFrame = base * CFrame.new(b[1] * s, b[2] * s, b[3] * s), Color = OAK_LEAVES[(j % #OAK_LEAVES) + 1], Material = Enum.Material.Grass, Decorative = true, Parent = parent })
	end
end

local function pineTree(parent: Instance, base: CFrame, rng: Random, scaleOverride: number?)
	local s = scaleOverride or rng:NextNumber(0.88, 1.24)
	local envSpawner = getEnvSpawner()
	if envSpawner.HasTemplate("HighlandPineTree") then
		envSpawner.SpawnPine(parent, base, s, rng)
		return
	end
	makePart({ Name = "PineTrunk", Size = Vector3.new(1.6, 6, 1.6) * s, CFrame = base * CFrame.new(0, 3 * s, 0), Color = WOOD, Material = Enum.Material.Wood, Parent = parent })
	for j, t in { { 5.5, 12 }, { 9, 9 }, { 12.2, 6 }, { 14.8, 3.2 } } do
		cylinderY("PineTier_" .. j, t[2] * 0.5 * s, 3 * s, (t[1] + 1.5) * s, base, PINE_NEEDLES, Enum.Material.Grass, true, parent)
	end
end

local function sakuraTree(parent: Instance, base: CFrame, rng: Random, scaleOverride: number?, pale: boolean?)
	local s = scaleOverride or rng:NextNumber(0.88, 1.16)
	local blossom = if pale then Color3.fromRGB(252, 234, 240) else Color3.fromRGB(255, 182, 198)
	local envSpawner = getEnvSpawner()
	if envSpawner.HasTemplate("SakuraBlossomTree") then
		envSpawner.SpawnSakura(parent, base, s, blossom, rng)
		return
	end
	makePart({ Name = "BlossomTrunk", Size = Vector3.new(1.6, 7 * s, 1.6), CFrame = base * CFrame.new(0, 3.5 * s, 0), Color = WOOD, Material = Enum.Material.Wood, Parent = parent })
	for j, b in { { 0, 8.5, 0, 9 }, { -2.4, 7.4, 1.2, 7 }, { 2.2, 7.6, -1.4, 6 } } do
		makePart({ Name = "BlossomCanopy_" .. j, Shape = Enum.PartType.Ball, Size = Vector3.one * b[4] * s, CFrame = base * CFrame.new(b[1] * s, b[2] * s, b[3] * s), Color = blossom, Material = Enum.Material.SmoothPlastic, Decorative = true, Parent = parent })
	end
end

local function willowTree(parent: Instance, w: CFrame, scale: number)
	local s = scale
	makePart({ Name = "WillowTrunk", Size = Vector3.new(2.2, 11, 2.2) * s, CFrame = w * CFrame.new(0, 5.5 * s, 0), Color = WOOD, Material = Enum.Material.Wood, Parent = parent })
	for j, ball in { { 0, 12, 0, 13 }, { -3, 10.5, 2, 9 }, { 3, 10.5, -2, 9 } } do
		makePart({ Name = "WillowCanopy_" .. j, Shape = Enum.PartType.Ball, Size = Vector3.new(ball[4], ball[4], ball[4]) * s, CFrame = w * CFrame.new(ball[1] * s, ball[2] * s, ball[3] * s), Color = Color3.fromRGB(110, 150, 70), Material = Enum.Material.Grass, Decorative = true, Parent = parent })
	end
	for k = 0, 5 do
		local a = math.rad(k * 60)
		makePart({ Name = "WillowFrond", Size = Vector3.new(1.2, 7, 1.2) * s, CFrame = w * CFrame.new(math.cos(a) * 5.5 * s, 7 * s, math.sin(a) * 5.5 * s), Color = Color3.fromRGB(96, 136, 62), Material = Enum.Material.Grass, Decorative = true, Parent = parent })
	end
end

local function spawnUndergrowthCluster(parent: Instance, base: CFrame, rng: Random, includeBoulder: boolean)
	local envSpawner = getEnvSpawner()
	if includeBoulder and envSpawner.HasTemplate("Outskirts_MossyBoulder") then
		envSpawner.SpawnOutskirtsBoulder(parent, base * CFrame.new(rng:NextNumber(-1.5, 1.5), 0, rng:NextNumber(-1.5, 1.5)), rng:NextNumber(0.85, 1.25), nil, rng)
	end
	if envSpawner.HasTemplate("Outskirts_LushBush") then
		envSpawner.SpawnOutskirtsBush(parent, base * CFrame.new(rng:NextNumber(-2.8, 2.8), 0, rng:NextNumber(-2.8, 2.8)), rng:NextNumber(0.85, 1.20), nil, rng)
	elseif envSpawner.HasTemplate("WildForestShrub") then
		envSpawner.SpawnShrub(parent, base, rng:NextNumber(0.85, 1.15), rng)
	else
		makePart({ Name = "GardenShrub", Shape = Enum.PartType.Ball, Size = Vector3.new(3.4, 2.6, 3.4), CFrame = base * CFrame.new(0, 1.2, 0), Color = HEDGE, Material = Enum.Material.Grass, Decorative = true, Parent = parent })
	end
	if envSpawner.HasTemplate("Outskirts_WoodlandFern") then
		for _ = 1, 2 do
			local a = rng:NextNumber(0, math.tau)
			local d = rng:NextNumber(1.8, 3.8)
			envSpawner.SpawnOutskirtsFern(parent, base * CFrame.new(math.cos(a) * d, 0, math.sin(a) * d), rng:NextNumber(0.85, 1.18), nil, rng)
		end
	end
end

-- Compact 5-tree Sakura Blossom Grove tucked cleanly inside the WSW (-100°) wedge
local function buildOrchard(model: Model, name: string, o: CFrame, rng: Random)
	local f = folder(name, model)
	local spots = {
		{ -18, -14 },
		{ 16, -16 },
		{ -18, 16 },
		{ 18, 14 },
		{ 0, -4 },
	}
	for i, sp in ipairs(spots) do
		local t = o * CFrame.new(sp[1] + rng:NextNumber(-2.0, 2.0), 0, sp[2] + rng:NextNumber(-2.0, 2.0))
		sakuraTree(f, t, rng, rng:NextNumber(0.86, 1.12), i % 2 == 1)
		if i % 2 == 0 then
			spawnUndergrowthCluster(f, t * CFrame.new(rng:NextNumber(-3.5, 3.5), 0, rng:NextNumber(-3.5, 3.5)), rng, i == 2)
		end
	end
	DaisBuilder.BuildBench(name .. "_Bench", o * CFrame.new(0, 0, 8), f)
	if GothicLanternSpawner.GetTemplate() ~= nil then
		GothicLanternSpawner.Spawn(f, o * CFrame.new(6.5, 0, 6.5), name .. "_Lantern")
	end

	local anchor = makePart({ Name = "FireflyAnchor", Size = Vector3.new(54, 1, 50), CFrame = o * CFrame.new(0, 3.5, 0), Transparency = 1, Decorative = true, Parent = f })
	local flies = Instance.new("ParticleEmitter")
	flies.Name = "Fireflies"
	flies.Color = ColorSequence.new(Color3.fromRGB(255, 226, 178), Color3.fromRGB(255, 192, 210))
	flies.LightEmission = 1
	flies.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 0) })
	flies.Lifetime = NumberRange.new(5, 7)
	flies.Rate = 4
	flies.Speed = NumberRange.new(0.5, 1.4)
	flies.SpreadAngle = Vector2.new(180, 180)
	flies.Shape = Enum.ParticleEmitterShape.Box
	flies.Parent = anchor
end

-- Hub-local feature clearings for the compact circular hub, {x, z, clearRadius}
local FEATURES = {
	Dais = { 0, 0, DAIS_EDGE + 6 },
	Pool = { HubLayout.ReflectingPool.X, HubLayout.ReflectingPool.Z, HubLayout.ReflectingPool.ClearRadius + 4 },
	RaidForecourt = { 80, -67, 20 },
	Gazebo = { HubLayout.SanctuaryPavilion.X, HubLayout.SanctuaryPavilion.Z, HubLayout.SanctuaryPavilion.ClearRadius + 4 },
	Pavilion = { HubLayout.LeaderboardPlaza.X, HubLayout.LeaderboardPlaza.Z, HubLayout.LeaderboardPlaza.ClearRadius + 4 },
	OrchardWest = { -124, 22, 28 },
	BiomeStones = { 124, 22, 26 },
}

local function gardenClearings(): { { number } }
	local list = {}
	for _, feature in FEATURES do
		table.insert(list, feature)
	end
	local portal = HubLayout.RaidPortal
	table.insert(list, { portal.X, portal.Z, portal.ClearRadius + 6 })
	local anvil = HubLayout.ReforgeStation
	table.insert(list, { anvil.X, anvil.Z, anvil.ClearRadius + 6 })
	local c = HubLayout.HubCentre
	for i = 1, HubLayout.PlotCount do
		local slot = HubLayout.PlotSlots[i]
		local land = HubLayout.HubLandingPoint(i)
		table.insert(list, { land.X - c.X - slot.DX * 12, land.Z - c.Z - slot.DZ * 12, 24 })
	end
	table.insert(list, { 0, HubLayout.HubRadius - 28, 36 })
	return list
end

local function spawnGardenLanterns(f: Instance, root: CFrame, clearPoints: { { number } }?)
	local paths = gardenPaths()
	local clear = clearPoints or gardenClearings()
	local lamps = 0
	for i = 1, #paths - 1 do
		local p = paths[i]
		local dx, dz = p[3] - p[1], p[4] - p[2]
		local len = math.sqrt(dx * dx + dz * dz)
		local ux, uz = dx / len, dz / len
		local off = p[5] * 0.5 + 2.8
		for k = 1, math.floor((len - 22) / 42) do
			local side = if k % 2 == 0 then 1 else -1
			local along = 16 + k * 42
			local x, z = p[1] + ux * along - uz * off * side, p[2] + uz * along + ux * off * side
			local distCenter = math.sqrt(x * x + z * z)
			-- Keep clear of the Ring Promenade belt
			if not nearAny(x, z, clear, 0) and (distCenter < RING_R - RING_HALF_W - 3 or distCenter > RING_R + RING_HALF_W + 3) then
				lamps += 1
				local name = string.format("GothicLantern_Path_%d", lamps)
				if not f:FindFirstChild(name) then
					local pos = (root * CFrame.new(x, 0, z)).Position
					local baseCF = CFrame.lookAt(pos, pos + Vector3.new(uz * side, 0, -ux * side))
					GothicLanternSpawner.Spawn(f, baseCF, name)
				end
			end
		end
	end
end

-- Lush circular sanctuary landscaping tucked cleanly into green pie-wedges between spokes
local function buildGarden(model: Model, root: CFrame, rng: Random)
	local f = folder("Garden", model)
	local paths = gardenPaths()
	local facPaths = facilityPaths()
	local clear = gardenClearings()
	spawnGardenLanterns(f, root, clear)

	local envSpawner = getEnvSpawner()
	local R = HubLayout.HubRadius

	local function onAnyPath(x: number, z: number): boolean
		local distCenter = math.sqrt(x * x + z * z)
		if distCenter >= (RING_R - RING_HALF_W - 4.5) and distCenter <= (RING_R + RING_HALF_W + 4.5) then
			return true
		end
		for _, p in paths do
			if segmentDistance(x, z, p) < p[5] * 0.5 + 6.5 then
				return true
			end
		end
		for _, p in facPaths do
			if segmentDistance(x, z, p) < p[5] * 0.5 + 6.5 then
				return true
			end
		end
		return false
	end

	-- 1. Inner Sanctuary Accent Belt (R = 50..60, strictly in open inter-spoke green wedges)
	for idx, bayDeg in { -100, 100, -152.5, 152.5 } do
		local a = math.rad(bayDeg)
		local rMid = 54
		local bx, bz = math.sin(a) * rMid, -math.cos(a) * rMid
		if not onAnyPath(bx, bz) and not nearAny(bx, bz, clear, 2) then
			local bCF = root * CFrame.new(bx, 0, bz) * CFrame.Angles(0, rng:NextNumber(0, math.tau), 0)
			spawnUndergrowthCluster(f, bCF, rng, idx <= 2)
		end
	end

	-- 2. Outer Circular Meadow Groves & Shrub Clusters (R = 82 .. R - 18)
	local inset, step = 18, 26
	local placedTrees: { { number } } = {}
	for gx = -R + inset, R - inset, step do
		for gz = -R + inset, R - inset, step do
			local x, z = gx + rng:NextNumber(-7, 7), gz + rng:NextNumber(-7, 7)
			local distCenter = math.sqrt(x * x + z * z)
			local insideRim = distCenter <= (R - inset)
			if insideRim and distCenter > (RING_R + RING_HALF_W + 7) and not onAnyPath(x, z) and not nearAny(x, z, clear, 3) then
				local pos = (root * CFrame.new(x, 0, z)).Position
				local base = CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, math.tau), 0)
				local nearEdge = distCenter > (R - 46)
				local roll = rng:NextNumber()
				if roll < (if nearEdge then 0.42 else 0.30) then
					oakTree(f, base, rng)
					table.insert(placedTrees, { x, z })
					spawnUndergrowthCluster(f, base * CFrame.new(rng:NextNumber(-4.5, 4.5), 0, rng:NextNumber(-4.5, 4.5)), rng, rng:NextNumber() < 0.4)
				elseif roll < (if nearEdge then 0.72 else 0.54) then
					pineTree(f, base, rng)
					table.insert(placedTrees, { x, z })
					if rng:NextNumber() < 0.6 then
						spawnUndergrowthCluster(f, base * CFrame.new(rng:NextNumber(-4.0, 4.0), 0, rng:NextNumber(-4.0, 4.0)), rng, rng:NextNumber() < 0.3)
					end
				elseif roll < 0.68 then
					sakuraTree(f, base, rng, rng:NextNumber(0.86, 1.08), rng:NextNumber() < 0.45)
					table.insert(placedTrees, { x, z })
				elseif roll < 0.90 then
					spawnUndergrowthCluster(f, base, rng, rng:NextNumber() < 0.6)
				end
			end
		end
	end

	-- 3. Subtle ambient sanctuary fireflies around the circular cloister garden
	local glowAnchor = makePart({
		Name = "SanctuaryFireflyAnchor",
		Size = Vector3.new(140, 2, 140),
		CFrame = root * CFrame.new(0, 4.5, 0),
		Transparency = 1,
		Decorative = true,
		Parent = f,
	})
	local motes = Instance.new("ParticleEmitter")
	motes.Name = "SanctuaryMotes"
	motes.Color = ColorSequence.new(Color3.fromRGB(255, 236, 168), Color3.fromRGB(160, 236, 255))
	motes.LightEmission = 1
	motes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.45, 0.28),
		NumberSequenceKeypoint.new(1, 0),
	})
	motes.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	motes.Lifetime = NumberRange.new(4.5, 7.5)
	motes.Rate = 6
	motes.Speed = NumberRange.new(0.4, 1.3)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Shape = Enum.ParticleEmitterShape.Box
	motes.Parent = glowAnchor

	-- Extra turf clumps sprinkled around inner garden pockets when Blender template is present
	if envSpawner.HasTemplate("GroundProp_MeadowTurfClump") then
		for k = 1, 14 do
			local deg = k * (360 / 14) + rng:NextNumber(-6, 6)
			local a = math.rad(deg)
			local distR = rng:NextNumber(DAIS_EDGE + 6, RING_R - RING_HALF_W - 6)
			local tx, tz = math.sin(a) * distR, -math.cos(a) * distR
			if not onAnyPath(tx, tz) and not nearAny(tx, tz, clear, 2) then
				envSpawner.SpawnTurfClump(f, root * CFrame.new(tx, 0, tz), rng:NextNumber(0.85, 1.15), rng)
			end
		end
	end
end

--============================================================================
-- FALLBACK PROCEDURAL REFLECTING POOL (when HeroBridgePond asset is absent)
--============================================================================
local function buildPoolFallback(model: Model, root: CFrame)
	local f = folder("ReflectingPool", model)
	local pc = root
	local poolR = 23
	cylinderY("PoolFloor", poolR, 0.2, 0.18, pc, Color3.fromRGB(25, 40, 50), Enum.Material.Slate, true, f)
	local water = cylinderY("PoolWater", poolR, 0.4, 0.4, pc, Color3.fromRGB(60, 110, 140), Enum.Material.Glass, false, f)
	water.Transparency = 0.15
	for i = 0, 27 do
		local a = math.rad(i * (360 / 28))
		local len = 2 * (poolR + 1) * math.tan(math.rad(180 / 28)) + 0.3
		local pos = pc * CFrame.new(math.sin(a) * (poolR + 1), 0.6, -math.cos(a) * (poolR + 1))
		makePart({ Name = "Coping", Size = Vector3.new(len, 1.2 + (i % 2) * 0.04, 2), CFrame = CFrame.lookAt(pos.Position, (pc * CFrame.new(0, 0.6, 0)).Position), Color = SLATE, Material = Enum.Material.Slate, Parent = f })
	end
	local envSpawner = getEnvSpawner()
	local willowRng = Random.new(409)
	for _, side in { -1, 1 } do
		local w = pc * CFrame.new(side * 18, 0, -26)
		if envSpawner.HasTemplate("WeepingWillowTree") then
			envSpawner.SpawnWillow(f, w, 1.05, willowRng)
		else
			willowTree(f, w, 1.05)
		end
	end
end

--============================================================================
-- BUILD
--============================================================================
function CloisterBuilder.Build(container: Instance): Model
	local cfg = CloisterBuilder.Config
	local rng = Random.new(cfg.RandomSeed)
	local old = container:FindFirstChild("MastersCommons")
	if old then
		old:Destroy()
	end

	local model = Instance.new("Model")
	model.Name = "MastersCommons"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local root = CFrame.new(HubLayout.HubCentre)
	local envSpawner = getEnvSpawner()

	local function at(feature: { number }): CFrame
		local pos = (root * CFrame.new(feature[1], 0, feature[2])).Position
		return CFrame.lookAt(pos, pos - Vector3.zAxis) -- -Z faces north
	end

	-- 1. Circular ground island (with chasm cutout), circular Rim Wall & 6 straight radial Plot Spokes
	model.PrimaryPart = buildGround(model, root, cfg, rng)
	if not HubLayout.IsCircular and envSpawner.HasTemplate("HubCommons_Ground") then
		envSpawner.SpawnHubCommonsGround(model, root)
	end
	buildEdges(model, root, cfg)

	-- 2. Heraldic Plot Bridgeheads (Gate_1..6)
	DistrictsBuilder.BuildGateLandings(model, root, cfg.PlotColors, applyCobbleColliderStyle, envSpawner)

	-- 3. Pilgrim's Way & Grand Gothic Cathedral South Gate
	DaisBuilder.BuildGrandTerrace(model, root, applyCobbleColliderStyle, envSpawner)

	-- 4. Compact Grand Wayfinder Dais & Rotating Astral Orrery (center 0, 0)
	DaisBuilder.BuildWayfinderDais(model, root, envSpawner)

	-- 5. Concentric Ring Promenade (R = 72) & Direct Radial Facility Approaches
	DistrictsBuilder.BuildRingPromenade(model, root, envSpawner)
	DistrictsBuilder.BuildRunesmithApproach(model, root, envSpawner)
	DistrictsBuilder.BuildRaidApproach(model, root, envSpawner)
	DistrictsBuilder.BuildMoonbridgeGarden(model, root, envSpawner)

	-- 6. North Reflecting Pool (HeroBridgePond scaled cleanly for compact wedge + Weeping Willows)
	local poolAnchor = root * CFrame.new(FEATURES.Pool[1], 0, FEATURES.Pool[2])
	if envSpawner.HasTemplate("HeroBridgePond") then
		local poolFolder = folder("ReflectingPool", model)
		envSpawner.SpawnPond("HeroBridgePond", poolFolder, poolAnchor, 0.78, 0, "HeroBridgePond")
		local willowRng = Random.new(409)
		for _, side in { -1, 1 } do
			local w = poolAnchor * CFrame.new(side * 18, 0, -26)
			if envSpawner.HasTemplate("WeepingWillowTree") then
				envSpawner.SpawnWillow(poolFolder, w, 1.05, willowRng)
			else
				willowTree(poolFolder, w, 1.05)
			end
		end
	else
		buildPoolFallback(model, poolAnchor)
	end

	-- 7. Dedicated Hub Facility Sectors: Sanctuary Hearth Pavilion & Overlook (SW), Hall of Masters Leaderboard Plaza (SE), East Ten-Biomes Sanctum
	DistrictsBuilder.BuildSanctuaryPavilion(model, at(FEATURES.Gazebo), root, envSpawner)
	local pavAnchor = HubLayout.LeaderboardPlazaCFrame()
	DistrictsBuilder.BuildLeaderboardPavilion(model, pavAnchor, root, applyCobbleColliderStyle, envSpawner)
	DistrictsBuilder.BuildBiomeStones(model, at(FEATURES.BiomeStones), root)

	-- 8. West Sakura Grove & Circular Meadow Landscaping
	buildOrchard(model, "OrchardWest", at(FEATURES.OrchardWest), rng)
	buildGarden(model, root, rng)

	model.Parent = container
	return model
end

-- Removes non-path hub lanterns (outer rim LampPylons and orchard lanterns) from existing geometry.
function CloisterBuilder.CleanupNonPathLanterns(commons: Instance)
	local lamps = commons:FindFirstChild("LampPylons")
	if lamps then
		lamps:Destroy()
	end
	for _, desc in commons:GetDescendants() do
		if desc.Parent and (desc.Name:find("^GothicLantern_Rim_") or desc.Name:find("^GothicLantern_Orchard_")) then
			desc:Destroy()
		end
	end
end

-- Populates (or backfills after prefab import) garden pathway Gothic lanterns and strips non-path hub lanterns.
function CloisterBuilder.SpawnHubLanterns(commons: Instance)
	GothicLanternSpawner.CleanupLegacyLamps(commons)
	CloisterBuilder.CleanupNonPathLanterns(commons)
	local root = CFrame.new(HubLayout.HubCentre)
	local garden = commons:FindFirstChild("Garden")
	if garden then
		spawnGardenLanterns(garden, root)
	end
end

return CloisterBuilder
