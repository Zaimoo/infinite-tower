--!strict
-- HubLayout.luau
-- Single source of truth for Central Hub world geometry (GDD §3.1, §3.2, §3.5).
-- The Cloister Commons is a compact circular sanctuary plaza (R = 185 studs) north of the tower gate.
-- Six fortress plots bridge radially onto its perimeter (3 on the west arc, 3 on the east arc),
-- leaving a wide southern avenue to Pilgrim's Causeway and dedicated radial wedges for every facility.
-- Hub-local frame: origin at HubCentre, +X east, -Z north (away from the tower).

local HubLayout = {}

HubLayout.IslandSurfaceY = 12 -- Hero ground height used by CombatSimulation & EntityRenderer
HubLayout.TowerWalkwayY = 16
HubLayout.TowerWalkwayRadius = 375
HubLayout.TowerClearRadius = 420 -- No plot geometry may come closer to the tower centre

-- Cloister Commons: compact circular hub (south edge stays at world Z -476, where the causeway lands)
HubLayout.IsCircular = true
HubLayout.HubRadius = 185
HubLayout.HubHalfX = HubLayout.HubRadius -- Backwards-compatible alias for half-extent checks
HubLayout.HubHalfZ = HubLayout.HubRadius -- Backwards-compatible alias for half-extent checks
HubLayout.OuterCornerRadius = HubLayout.HubRadius -- Circle is a rounded rect with corner radius == half-extent
HubLayout.DaisRadius = 38 -- Central Wayfinder Dais outer curb radius
HubLayout.RingPromenadeRadius = 72 -- Concentric circular boulevard linking all spokes & facilities
HubLayout.RingPromenadeWidth = 9
HubLayout.HubCentre = Vector3.new(0, 12, -476 - HubLayout.HubRadius) -- (0, 12, -661)
HubLayout.ParkCentre = HubLayout.HubCentre -- Fast travel and background islets centre on the hub
HubLayout.HubArrival = Vector3.new(0, HubLayout.IslandSurfaceY + 3.8, HubLayout.HubCentre.Z + 44) -- South red-runner entrance to the Wayfinder Dais

-- Plots (6 players / 6 fortresses). A plot island is not centred on its IslandRoot: the front gate is
-- PlotFrontDepth toward the hub and the back edge PlotBackDepth behind it (IslandBuilder).
HubLayout.PlotCount = 6
HubLayout.PlotHalfWidth = 92
HubLayout.PlotFrontDepth = 168
HubLayout.PlotBackDepth = 66
HubLayout.PlotBridgeWidth = 18
HubLayout.PlotBridgeLength = 40
HubLayout.PlotSpacing = 208 -- Reference spacing constant (184 wide + 24 gap)
HubLayout.PlotGateWidth = 20
-- Symmetrical radial bearings (degrees clockwise from North -Z): 3 west (-125, -75, -25) & 3 east (+25, +75, +125).
-- 50° separation guarantees >= 23 studs gap between adjacent plot islands and >= 449 studs clearance from the Tower.
HubLayout.PlotAngles = { -125, -75, -25, 25, 75, 125 }
-- Fill nearest-to-the-tower-gate first so small servers cluster near the south entrance
HubLayout.AssignmentOrder = { 1, 6, 2, 5, 3, 4 }

-- Pilgrim's Causeway: tower walkway -> Cloister South Gate (deck width; bastions and statues stand outside it)
HubLayout.CausewayWidth = 40
HubLayout.CausewayTowerZ = -(375 + 11) -- Outer edge of the tower walkway
HubLayout.SouthGateWidth = 44
HubLayout.BoulevardWidth = 24 -- Pilgrim's Way from the South Gate to the dais

-- Raid Portal (docs/raid-boss-plan.md §6): dedicated NE wedge (+50°, between Plot 4 & Plot 5),
-- facing inward toward the central Wayfinder Dais. Hub-local.
HubLayout.RaidPortal = { X = 101, Z = -85, Scale = 1.0, ClearRadius = 26 }
function HubLayout.RaidPortalCFrame(): CFrame
	local p = HubLayout.RaidPortal
	local pos = HubLayout.HubPoint(p.X, p.Z)
	local centre = HubLayout.HubPoint(0, 0)
	return CFrame.lookAt(pos, centre) -- LookVector faces the island centre (south-west)
end
-- Where Masters land when they leave a raid: on the Obsidian Staging Forecourt in front of the portal.
function HubLayout.RaidPortalLanding(): Vector3
	local cf = HubLayout.RaidPortalCFrame()
	local ahead = cf.Position + cf.LookVector * 28
	return Vector3.new(ahead.X, HubLayout.IslandSurfaceY + 3.5, ahead.Z)
end

-- Runesmith's Anvil (Weapon Reforge, GDD §7.6): dedicated NW wedge (-50°, between Plot 2 & Plot 3),
-- facing the island centre. Hub-local; ClearRadius keeps scatter off the R=36 chasm rim and bridge.
HubLayout.ReforgeStation = {
	X = -98,
	Z = -82,
	Scale = 1.0,
	ClearRadius = 44,
	HoleRadius = 36,
	PlatformRadius = 16.0,
	PlatformElevation = 5.40,
	BridgeHubZ = -42.5,
	BridgePlatformZ = -11.6,
	BridgeHalfWidth = 3.60,
}
function HubLayout.ReforgeStationCFrame(): CFrame
	local p = HubLayout.ReforgeStation
	return CFrame.lookAt(HubLayout.HubPoint(p.X, p.Z), HubLayout.HubPoint(0, 0)) -- LookVector faces the island centre
end

-- Hall of Masters (Shared Leaderboards Plaza): dedicated SE wedge (+152.5°, right of Pilgrim's Way),
-- facing inward toward HubArrival so all 3 monuments read immediately without blocking traffic.
HubLayout.LeaderboardPlaza = { X = 60, Z = 114, ClearRadius = 36 }
function HubLayout.LeaderboardPlazaCFrame(): CFrame
	local p = HubLayout.LeaderboardPlaza
	local arrivalLocalZ = HubLayout.HubArrival.Z - HubLayout.HubCentre.Z
	return CFrame.lookAt(HubLayout.HubPoint(p.X, p.Z), HubLayout.HubPoint(0, arrivalLocalZ))
end

-- Notoriety board (weekly Top Thieves / Top Hunters, GDD §6.1): on the grass right of the Hall of Masters
-- apron (as a visitor faces it, beside Pilgrim's Way), in the plaza's own space, turned `Yaw` degrees
-- toward the plaza's centre line. The left side is too tight against the Plot_6 spoke.
HubLayout.NotorietyBoard = { X = -45, Z = 5, Yaw = -20 }
function HubLayout.NotorietyBoardCFrame(): CFrame
	local b = HubLayout.NotorietyBoard
	return HubLayout.LeaderboardPlazaCFrame() * CFrame.new(b.X, 0, b.Z) * CFrame.Angles(0, math.rad(b.Yaw), 0)
end

-- Sanctuary Hearth Pavilion & Tower Overlook: mirrored SW wedge (-152.5°, left of Pilgrim's Way).
HubLayout.SanctuaryPavilion = { X = -58, Z = 112, ClearRadius = 24 }

-- Moonbridge Reflecting Pool: North wedge (0°, directly north behind the Wayfinder Dais).
HubLayout.ReflectingPool = { X = 0, Z = -126, ClearRadius = 30 }

-- Plot courtyard origin (`y = IslandSurfaceY`) for Plot_N. Matches `HubOverhaul` (`CenterOffsetZ = 100`),
-- where local -Z is the front bridge gate and local +Z points inward toward the courtyard centre.
function HubLayout.PlotCourtyardCFrame(index: number): CFrame
	return HubLayout.PlotIslandCFrame(index) * CFrame.new(0, 0, -100)
end

-- Group Chest (one-time Roblox Group reward): placed in plot-courtyard local space in front of the
-- Gothic wall bay immediately right of the front bridge gate (`Wall_West_Bay_29`), facing into the courtyard.
HubLayout.GroupChest = { X = 29, Z = -49.5, Scale = 1.0, ClearRadius = 6 }
function HubLayout.GroupChestCFrame(plotIndex: number?): CFrame
	local p = HubLayout.GroupChest
	local courtyard = HubLayout.PlotCourtyardCFrame(plotIndex or 1)
	return courtyard * CFrame.lookAt(Vector3.new(p.X, 0, p.Z), Vector3.new(p.X, 0, 0))
end

-- Boards flanking each Group Chest (GDD §4.8.1), in the chest's own space (-Z faces the courtyard). Yaw (degrees)
-- turns each board toward a Master standing in front of the chest.
HubLayout.CommunityBoards = table.freeze({
	Community = table.freeze({ X = -6.6, Z = 0.6, Yaw = -18 }),
	WhatsNext = table.freeze({ X = 6.6, Z = 0.6, Yaw = 18 }),
})

-- Safety catch plane & background horizon (scaled to the compact circular hub)
HubLayout.KillZoneCentre = Vector3.new(0, -95, -760)
HubLayout.KillZoneSize = Vector3.new(2000, 8, 2200)
HubLayout.IsletRingMin = 980
HubLayout.IsletRingMax = 1180

-- Hub-local (x, z) -> world point at height y (default island surface).
function HubLayout.HubPoint(x: number, z: number, y: number?): Vector3
	local c = HubLayout.HubCentre
	return Vector3.new(c.X + x, y or HubLayout.IslandSurfaceY, c.Z + z)
end

-- Each plot's hub-local IslandRoot and outward radial unit direction (DX, DZ).
-- Plot_1..3 west arc (south to north: -125°, -75°, -25°); Plot_4..6 east arc (north to south: +25°, +75°, +125°).
local function buildPlotSlots(): { { X: number, Z: number, DX: number, DZ: number, AngleDeg: number } }
	local slots = {}
	local reach = HubLayout.HubRadius + HubLayout.PlotBridgeLength + HubLayout.PlotFrontDepth
	for _, deg in HubLayout.PlotAngles do
		local rad = math.rad(deg)
		local dx = math.sin(rad)
		local dz = -math.cos(rad)
		table.insert(slots, {
			X = dx * reach,
			Z = dz * reach,
			DX = dx,
			DZ = dz,
			AngleDeg = deg,
		})
	end
	return slots
end
HubLayout.PlotSlots = buildPlotSlots()

function HubLayout.PlotCentre(index: number): Vector3
	local slot = HubLayout.PlotSlots[index]
	return HubLayout.HubPoint(slot.X, slot.Z)
end

-- IslandRoot CFrame for Plot_N: front (-Z local) faces back across its bridge into the hub centre.
function HubLayout.PlotIslandCFrame(index: number): CFrame
	local slot = HubLayout.PlotSlots[index]
	local centre = HubLayout.PlotCentre(index)
	return CFrame.lookAt(centre, centre - Vector3.new(slot.DX, 0, slot.DZ))
end

-- Point on the circular hub's outer rim where Plot_N's bridge lands.
function HubLayout.HubLandingPoint(index: number): Vector3
	local slot = HubLayout.PlotSlots[index]
	local back = HubLayout.PlotFrontDepth + HubLayout.PlotBridgeLength
	return HubLayout.HubPoint(slot.X - slot.DX * back, slot.Z - slot.DZ * back)
end

-- World Z of the hub's south rim, where Pilgrim's Causeway lands.
function HubLayout.CausewayParkZ(): number
	return HubLayout.HubCentre.Z + HubLayout.HubRadius
end

-- The 4 XZ corners of Plot_N's island footprint, gate side first (for overlap and clearance checks).
function HubLayout.PlotCorners(index: number): { { number } }
	local slot = HubLayout.PlotSlots[index]
	local fx, fz = slot.DX, slot.DZ
	local px, pz = -fz, fx
	local centre = HubLayout.PlotCentre(index)
	local out = {}
	local front, back = HubLayout.PlotFrontDepth, HubLayout.PlotBackDepth
	for _, c in { { -1, -front }, { 1, -front }, { 1, back }, { -1, back } } do
		local w, d = c[1] * HubLayout.PlotHalfWidth, c[2]
		table.insert(out, { centre.X + px * w + fx * d, centre.Z + pz * w + fz * d })
	end
	return out
end

-- Points the join loading screen streams in (Player:RequestStreamAroundAsync) so walking the hub never waits
-- on streaming: every plot's centre and corners, a spread over the circular Commons, the causeway and the tower plaza.
function HubLayout.StreamPreloadPoints(): { Vector3 }
	local y = HubLayout.IslandSurfaceY
	local points: { Vector3 } = {}
	for i = 1, HubLayout.PlotCount do
		table.insert(points, HubLayout.PlotCentre(i))
		for _, corner in HubLayout.PlotCorners(i) do
			table.insert(points, Vector3.new(corner[1], y, corner[2]))
		end
	end
	table.insert(points, HubLayout.HubPoint(0, 0))
	local midR = HubLayout.HubRadius * 0.62
	for k = 0, 5 do
		local a = math.rad(k * 60)
		table.insert(points, HubLayout.HubPoint(math.sin(a) * midR, -math.cos(a) * midR))
	end
	table.insert(points, Vector3.new(0, HubLayout.TowerWalkwayY, (HubLayout.CausewayParkZ() + HubLayout.CausewayTowerZ) * 0.5))
	local r = HubLayout.TowerWalkwayRadius
	for _, xz in { { 0, 0 }, { 0, -r }, { r, 0 }, { -r, 0 }, { 0, r } } do
		table.insert(points, Vector3.new(xz[1], HubLayout.TowerWalkwayY, xz[2]))
	end
	return points
end

-- Hub-local points around a circle of radius `radius + pad` sampled uniformly into `segments` vertices.
function HubLayout.CirclePoints(radius: number, pad: number, segments: number): { { number } }
	local out = {}
	local r = radius + pad
	local n = math.max(8, segments)
	for i = 0, n - 1 do
		local a = (i / n) * math.pi * 2
		table.insert(out, { math.cos(a) * r, math.sin(a) * r })
	end
	return out
end

-- Hub-local points around a rounded rectangle (degenerates cleanly to a circle when r == hx == hz).
function HubLayout.RoundedRectPoints(hx: number, hz: number, r: number, pad: number, perArc: number): { { number } }
	local out = {}
	local cx, cz = hx - r, hz - r
	for _, q in { { 1, 1 }, { -1, 1 }, { -1, -1 }, { 1, -1 } } do
		local a0 = math.atan2(q[2], q[1]) - math.pi * 0.25
		for i = 0, perArc do
			local a = a0 + (i / perArc) * math.pi * 0.5
			table.insert(out, { q[1] * cx + math.cos(a) * (r + pad), q[2] * cz + math.sin(a) * (r + pad) })
		end
	end
	return out
end

-- Safe, bankable hub zones as world XZ polygons: the circular Commons itself, each plot bridge and the causeway.
-- Plot interiors get their own zones from PlotSpawn in TowerFloorService.
function HubLayout.BankZonePolygons(): { { Id: string, Points: { { number } } } }
	local c = HubLayout.HubCentre
	local zones = {}
	local commons = {}
	for _, p in HubLayout.CirclePoints(HubLayout.HubRadius, 2, 32) do
		table.insert(commons, { c.X + p[1], c.Z + p[2] })
	end
	table.insert(zones, { Id = "HUB_COMMONS", Points = commons })
	local half = HubLayout.PlotBridgeWidth * 0.5 + 2
	for i, slot in HubLayout.PlotSlots do
		local fx, fz = slot.DX, slot.DZ
		local px, pz = -fz, fx
		local land = HubLayout.HubLandingPoint(i)
		local r0, r1 = -4, HubLayout.PlotBridgeLength + 6 -- from just inside the hub edge to past the plot gate
		table.insert(zones, {
			Id = "HUB_BRIDGE_" .. i,
			Points = {
				{ land.X + fx * r0 - px * half, land.Z + fz * r0 - pz * half },
				{ land.X + fx * r1 - px * half, land.Z + fz * r1 - pz * half },
				{ land.X + fx * r1 + px * half, land.Z + fz * r1 + pz * half },
				{ land.X + fx * r0 + px * half, land.Z + fz * r0 + pz * half },
			},
		})
	end
	local w = HubLayout.CausewayWidth * 0.5 + 2
	local z0, z1 = HubLayout.CausewayParkZ() - 4, HubLayout.CausewayTowerZ + 2
	table.insert(zones, { Id = "HUB_CAUSEWAY", Points = { { -w, z0 }, { w, z0 }, { w, z1 }, { -w, z1 } } })
	return zones
end

return HubLayout
