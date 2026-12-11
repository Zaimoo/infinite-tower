--!strict
-- ReplicatedStorage/Shared/Util/HubGrassMask.luau
-- Pure math bounds, Hub path/landmark exclusions, and deterministic grid sampling for
-- client-only proximity 3D grass on the circular Cloister Commons (MastersCommons).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local HubLayout = require(config:WaitForChild("HubLayout"))
local GardenSurface = require(config:WaitForChild("MoonbridgeGardenSurface"))

local HubGrassMask = {}

HubGrassMask.Config = table.freeze({
	CellSize = 3.6,
	ActiveRadius = 52,
	FadeStartRadius = 34,
	MaxPoolSize = 280,
	EdgeMargin = 5,
	DaisClearRadius = HubLayout.DaisRadius + 2.0,
	SurfaceOffsetY = 0.025,
	DensityThreshold = 0.44,
})

export type PathSegment = {
	ax: number,
	az: number,
	bx: number,
	bz: number,
	clearRadius: number,
}

export type CircleExclusion = {
	x: number,
	z: number,
	r: number,
}

export type RectExclusion = {
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
}

-- Precompute Hub-local path segments matching CloisterBuilder & CloisterDistrictsBuilder
local function buildPathSegments(): { PathSegment }
	local list: { PathSegment } = {}
	local c = HubLayout.HubCentre
	local daisEdge = HubLayout.DaisRadius
	local ringR = HubLayout.RingPromenadeRadius
	local spokeHalf = 7 + 2.2 -- PathWidth (14) * 0.5 + kerb & shoulder margin

	-- 6 straight radial plot spokes
	for i = 1, HubLayout.PlotCount do
		local land = HubLayout.HubLandingPoint(i)
		local lx, lz = land.X - c.X, land.Z - c.Z
		local len = math.sqrt(lx * lx + lz * lz)
		table.insert(list, {
			ax = lx,
			az = lz,
			bx = lx / len * daisEdge,
			bz = lz / len * daisEdge,
			clearRadius = spokeHalf,
		})
	end

	-- Runesmith Forge-Way (NW radial spoke)
	local ref = HubLayout.ReforgeStation
	local refDist = math.sqrt(ref.X * ref.X + ref.Z * ref.Z)
	local rux, ruz = ref.X / refDist, ref.Z / refDist
	local refBridgeDist = refDist + ((ref :: any).BridgeHubZ or -42.5)
	table.insert(list, {
		ax = rux * daisEdge,
		az = ruz * daisEdge,
		bx = rux * (refBridgeDist + 2),
		bz = ruz * (refBridgeDist + 2),
		clearRadius = 7.4,
	})

	-- Raid Rift-Way (NE radial spoke)
	local rp = HubLayout.RaidPortal
	local rpDist = math.sqrt(rp.X * rp.X + rp.Z * rp.Z)
	local pux, puz = rp.X / rpDist, rp.Z / rpDist
	local forecourtR = rpDist - 28
	table.insert(list, {
		ax = pux * daisEdge,
		az = puz * daisEdge,
		bx = pux * (forecourtR + 10),
		bz = puz * (forecourtR + 10),
		clearRadius = 7.4,
	})

	-- North Moonbridge Reflecting Garden Walk
	table.insert(list, {
		ax = 0,
		az = -daisEdge,
		bx = 0,
		bz = -98,
		clearRadius = 6.6,
	})

	-- Hall of Masters Leaderboard Spoke (SE radial spoke from Ring Promenade)
	local lp = HubLayout.LeaderboardPlaza
	local lpDist = math.sqrt(lp.X * lp.X + lp.Z * lp.Z)
	local lux, luz = lp.X / lpDist, lp.Z / lpDist
	table.insert(list, {
		ax = lux * ringR,
		az = luz * ringR,
		bx = lux * (lpDist - 10),
		bz = luz * (lpDist - 10),
		clearRadius = 7.8,
	})

	-- Sanctuary Pavilion Spoke (SW radial spoke from Ring Promenade)
	local pv = HubLayout.SanctuaryPavilion
	local pvDist = math.sqrt(pv.X * pv.X + pv.Z * pv.Z)
	local vux, vuz = pv.X / pvDist, pv.Z / pvDist
	table.insert(list, {
		ax = vux * ringR,
		az = vuz * ringR,
		bx = vux * (pvDist - 14),
		bz = vuz * (pvDist - 14),
		clearRadius = 7.4,
	})

	-- Pilgrim's Way Boulevard (South Gate -> Wayfinder Dais)
	table.insert(list, {
		ax = 0,
		az = HubLayout.HubRadius,
		bx = 0,
		bz = daisEdge,
		clearRadius = HubLayout.BoulevardWidth * 0.5 + 2.6,
	})

	return list
end

local function buildCircleExclusions(): { CircleExclusion }
	local rp = HubLayout.RaidPortal
	local rpDist = math.sqrt(rp.X * rp.X + rp.Z * rp.Z)
	local pux, puz = rp.X / rpDist, rp.Z / rpDist
	local forecourtR = rpDist - 28

	local list: { CircleExclusion } = {
		{ x = 0, z = 0, r = HubGrassMask.Config.DaisClearRadius },
		{ x = HubLayout.SanctuaryPavilion.X, z = HubLayout.SanctuaryPavilion.Z, r = 19.5 }, -- Sanctuary Pavilion & Overlook
		{ x = HubLayout.ReflectingPool.X, z = HubLayout.ReflectingPool.Z, r = 27.5 }, -- North Reflecting Pool
		{ x = pux * forecourtR, z = puz * forecourtR, r = 17.5 }, -- Raid Staging Forecourt
		{ x = rp.X, z = rp.Z, r = 20.0 }, -- Raid Portal
		{ x = HubLayout.ReforgeStation.X, z = HubLayout.ReforgeStation.Z, r = ((HubLayout.ReforgeStation :: any).ClearRadius or 44) + 1.5 },
		{ x = 124, z = 22, r = 21.0 }, -- East Ten-Biomes Sanctum Henge
	}
	local c = HubLayout.HubCentre
	for i = 1, HubLayout.PlotCount do
		local slot = HubLayout.PlotSlots[i]
		local land = HubLayout.HubLandingPoint(i)
		table.insert(list, {
			x = land.X - c.X - slot.DX * 8,
			z = land.Z - c.Z - slot.DZ * 8,
			r = 17.5,
		})
	end
	return list
end

local PATH_SEGMENTS = buildPathSegments()
local CIRCLE_EXCLUSIONS = buildCircleExclusions()
local RECT_EXCLUSIONS: { RectExclusion } = {
	{ minX = -30, maxX = 30, minZ = HubLayout.HubRadius - 24, maxZ = HubLayout.HubRadius + 5 }, -- SouthGate & braziers
}

-- Hall of Masters Leaderboard Plaza oriented footprint (centered at HubLayout.LeaderboardPlaza facing HubArrival)
local PAV_X = HubLayout.LeaderboardPlaza.X
local PAV_Z = HubLayout.LeaderboardPlaza.Z
local ARRIVAL_LOCAL_Z = HubLayout.HubArrival.Z - HubLayout.HubCentre.Z
local PAV_COS, PAV_SIN = (function(): (number, number)
	local dx, dz = -PAV_X, ARRIVAL_LOCAL_Z - PAV_Z
	local len = math.sqrt(dx * dx + dz * dz)
	local fx, fz = dx / len, dz / len
	local rx, rz = -fz, fx
	return rx, rz
end)()

local RING_MIN_R = HubLayout.RingPromenadeRadius - (HubLayout.RingPromenadeWidth * 0.5 + 1.5)
local RING_MAX_R = HubLayout.RingPromenadeRadius + (HubLayout.RingPromenadeWidth * 0.5 + 1.5)

local function segmentDistSq(px: number, pz: number, seg: PathSegment): number
	local dx = seg.bx - seg.ax
	local dz = seg.bz - seg.az
	local denom = dx * dx + dz * dz
	if denom <= 1e-6 then
		return (px - seg.ax) ^ 2 + (pz - seg.az) ^ 2
	end
	local t = math.clamp(((px - seg.ax) * dx + (pz - seg.az) * dz) / denom, 0, 1)
	local qx = seg.ax + t * dx - px
	local qz = seg.az + t * dz - pz
	return qx * qx + qz * qz
end

-- True when Hub-local (lx, lz) lies inside the circular Cloister Commons inset by `margin`.
function HubGrassMask.InsideHubBounds(lx: number, lz: number, margin: number?): boolean
	local m = margin or HubGrassMask.Config.EdgeMargin
	local r = math.max(0, HubLayout.HubRadius - m)
	return (lx * lx + lz * lz) <= (r * r)
end

-- True when Hub-local (lx, lz) overlaps any cobblestone path, Ring Promenade, plaza, pond, or Hub landmark.
function HubGrassMask.IsOnPathOrLandmark(lx: number, lz: number, moonbridgeGardens: boolean?): boolean
	-- Concentric Cloister Ring Promenade
	local rSq = lx * lx + lz * lz
	if not moonbridgeGardens and rSq >= (RING_MIN_R * RING_MIN_R) and rSq <= (RING_MAX_R * RING_MAX_R) then
		return true
	end

	for _, c in CIRCLE_EXCLUSIONS do
		local dx = lx - c.x
		local dz = lz - c.z
		if (dx * dx + dz * dz) <= (c.r * c.r) then
			return true
		end
	end

	for _, rect in RECT_EXCLUSIONS do
		if lx >= rect.minX and lx <= rect.maxX and lz >= rect.minZ and lz <= rect.maxZ then
			return true
		end
	end

	-- Hall of Masters Leaderboard Plaza oriented apron (68 x 26 + margin)
	local pdx, pdz = lx - PAV_X, lz - PAV_Z
	local localRight = pdx * PAV_COS + pdz * PAV_SIN
	local localBack = pdx * (-PAV_SIN) + pdz * PAV_COS
	if math.abs(localRight) <= 36.5 and math.abs(localBack) <= 16.0 then
		return true
	end

	if moonbridgeGardens then
		local intervals = GardenSurface.rows[math.floor(lz / 2)]
		if intervals then
			for i = 1, #intervals, 2 do
				if lx >= intervals[i] and lx <= intervals[i + 1] then
					return true
				end
			end
		end
		return false
	end

	for _, seg in PATH_SEGMENTS do
		if segmentDistSq(lx, lz, seg) <= (seg.clearRadius * seg.clearRadius) then
			return true
		end
	end

	return false
end

local function hash2D(cx: number, cz: number, salt: number): number
	local n = bit32.bxor(cx * 374761393, cz * 668265263, salt * 2147483647)
	n = bit32.bxor(n, bit32.rshift(n, 13))
	n = (n * 1274126177) % 2147483647
	return math.abs(n) / 2147483647
end

-- Smooth radial fade-out factor in [0, 1] from FadeStartRadius (1) to ActiveRadius (0).
function HubGrassMask.FadeFactor(distance: number): number
	local startR = HubGrassMask.Config.FadeStartRadius
	local maxR = HubGrassMask.Config.ActiveRadius
	if distance <= startR then
		return 1
	elseif distance >= maxR then
		return 0
	end
	local t = (distance - startR) / (maxR - startR)
	return 1 - (t * t * (3 - 2 * t))
end

-- Evaluates deterministic grid cell (cellX, cellZ) in Hub-local coordinates.
-- Returns (shouldSpawn, hubLocalX, hubLocalZ, densityWeight, yawRadians).
function HubGrassMask.SampleCell(cellX: number, cellZ: number, moonbridgeGardens: boolean?): (boolean, number, number, number, number)
	local cellSize = HubGrassMask.Config.CellSize
	local jx = (hash2D(cellX, cellZ, 17) - 0.5) * cellSize * 0.78
	local jz = (hash2D(cellX, cellZ, 53) - 0.5) * cellSize * 0.78
	local lx = cellX * cellSize + jx
	local lz = cellZ * cellSize + jz

	if not HubGrassMask.InsideHubBounds(lx, lz) or HubGrassMask.IsOnPathOrLandmark(lx, lz, moonbridgeGardens) then
		return false, 0, 0, 0, 0
	end

	local patch = 0.5
		+ 0.36 * math.noise(lx * 0.040, lz * 0.040, 713)
		+ 0.14 * math.noise(lx * 0.11, lz * 0.11, 919)
	local roll = hash2D(cellX, cellZ, 89)
	if patch < HubGrassMask.Config.DensityThreshold and roll > 0.12 then
		return false, 0, 0, 0, 0
	end

	local yaw = hash2D(cellX, cellZ, 137) * math.pi * 2
	return true, lx, lz, patch, yaw
end

return HubGrassMask
