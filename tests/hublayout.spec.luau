-- Hub geometry gate: circular compact hub, 6 non-overlapping plots clear of tower/causeway, and clean facility clearances.
local Hub = require(nodes["ReplicatedStorage.Shared.Config.HubLayout"])
local passed, failed = 0, 0
local function test(name, callback)
	local ok, err = pcall(callback)
	if ok then passed += 1; print("PASS " .. name)
	else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

local function segDist(px, pz, ax, az, bx, bz)
	local dx, dz = bx - ax, bz - az
	local t = math.clamp(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0, 1)
	return math.sqrt((ax + t * dx - px) ^ 2 + (az + t * dz - pz) ^ 2)
end
local function polyDistToPoint(poly, px, pz)
	local best = math.huge
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		best = math.min(best, segDist(px, pz, a[1], a[2], b[1], b[2]))
	end
	return best
end
-- Separating axis test for two convex quads.
local function overlaps(a, b)
	for _, poly in { a, b } do
		for i = 1, #poly do
			local p, q = poly[i], poly[i % #poly + 1]
			local nx, nz = -(q[2] - p[2]), q[1] - p[1]
			local function project(shape)
				local lo, hi = math.huge, -math.huge
				for _, v in shape do
					local d = v[1] * nx + v[2] * nz
					lo, hi = math.min(lo, d), math.max(hi, d)
				end
				return lo, hi
			end
			local aLo, aHi = project(a)
			local bLo, bHi = project(b)
			if aHi <= bLo or bHi <= aLo then return false end
		end
	end
	return true
end

local N = Hub.PlotCount
local R = Hub.HubRadius

test("Hub is circular, compact (R < 200), and exposes backwards-compatible half-extents", function()
	assert(Hub.IsCircular == true, "Hub.IsCircular must be true")
	assert(type(R) == "number" and R >= 145 and R <= 195, "expected compact circular HubRadius, got " .. tostring(R))
	assert(Hub.HubHalfX == R and Hub.HubHalfZ == R, "HubHalfX and HubHalfZ must alias HubRadius")
	assert(Hub.OuterCornerRadius == R, "OuterCornerRadius must equal HubRadius for circular hub")
	assert(Hub.DaisRadius < Hub.RingPromenadeRadius and Hub.RingPromenadeRadius < R, "Dais < RingPromenade < HubRadius")
end)

test("Six plots around the circular Commons, with distinct slots and a full assignment order", function()
	assert(N == 6 and #Hub.PlotSlots == 6, "expected 6 plot slots")
	local seen = {}
	for _, i in Hub.AssignmentOrder do
		assert(i >= 1 and i <= N and not seen[i], "assignment order must list each plot once")
		seen[i] = true
	end
	assert(#Hub.AssignmentOrder == N)
	assert(Hub.AssignmentOrder[1] == 1 and Hub.AssignmentOrder[2] == 6, "nearest-to-south-gate plots fill first")
end)

test("No two plot islands overlap, and neighbours keep at least 20 studs apart", function()
	for i = 1, N do
		for j = i + 1, N do
			local a, b = Hub.PlotCorners(i), Hub.PlotCorners(j)
			assert(not overlaps(a, b), string.format("Plot_%d overlaps Plot_%d", i, j))
			local gap = math.huge
			for _, v in a do gap = math.min(gap, polyDistToPoint(b, v[1], v[2])) end
			for _, v in b do gap = math.min(gap, polyDistToPoint(a, v[1], v[2])) end
			assert(gap >= 20, string.format("Plot_%d and Plot_%d are only %.1f studs apart", i, j, gap))
		end
	end
end)

test("Every plot island clears the tower, its walkway, and Pilgrim's Causeway", function()
	for i = 1, N do
		local corners = Hub.PlotCorners(i)
		local d = polyDistToPoint(corners, 0, 0)
		assert(d >= Hub.TowerClearRadius, string.format("Plot_%d is %.1f studs from the tower", i, d))
		for z = Hub.CausewayParkZ(), Hub.CausewayTowerZ, 10 do
			for _, x in { -(Hub.CausewayWidth * 0.5 + 8), Hub.CausewayWidth * 0.5 + 8 } do
				local dc = polyDistToPoint(corners, x, z)
				assert(dc >= 40, string.format("Plot_%d clips Pilgrim's Causeway (%.1f studs)", i, dc))
			end
		end
	end
end)

test("Every plot bridge is short and lands radially on the circular hub's outer rim", function()
	for i = 1, N do
		local slot = Hub.PlotSlots[i]
		local land = Hub.HubLandingPoint(i)
		local c = Hub.PlotCentre(i)
		local gate = Vector3.new(c.X - slot.DX * Hub.PlotFrontDepth, 12, c.Z - slot.DZ * Hub.PlotFrontDepth)
		local len = math.sqrt((gate.X - land.X) ^ 2 + (gate.Z - land.Z) ^ 2)
		assert(len >= 30 and len <= 60, string.format("Plot_%d bridge is %.1f studs", i, len))
		local lx, lz = land.X - Hub.HubCentre.X, land.Z - Hub.HubCentre.Z
		local radialDist = math.sqrt(lx * lx + lz * lz)
		assert(math.abs(radialDist - R) < 1, string.format("Plot_%d bridge landing r=%.2f != R=%.2f", i, radialDist, R))
		assert(land.Z < Hub.CausewayParkZ() - 40, "Plot_" .. i .. " lands too close to the South Gate")
	end
end)

test("Commons clears the tower walkway and leaves a gentle causeway", function()
	local southEdge = Hub.CausewayParkZ()
	assert(southEdge < Hub.CausewayTowerZ, "hub overlaps the tower walkway")
	assert(Hub.CausewayTowerZ - southEdge >= 60, "causeway too short to slope gently")
end)

test("Every island corner lies on the catch plane and in hub bounds", function()
	local kc, ks = Hub.KillZoneCentre, Hub.KillZoneSize
	for i = 1, N do
		for _, v in Hub.PlotCorners(i) do
			assert(math.abs(v[1] - kc.X) < ks.X / 2 - 50 and math.abs(v[2] - kc.Z) < ks.Z / 2 - 50, "corner off the catch plane")
			assert(math.abs(v[1]) < 1600 and v[2] > -2100 and v[2] < 1600, "corner outside rooms[0].Bounds")
		end
	end
end)

test("Circular hub bank zones cover the Commons, 6 plot bridges and causeway, but not the air around them", function()
	local Protocol = require(nodes["ReplicatedStorage.Shared.Util.TowerProtocol"])
	local zones = {}
	for _, z in Hub.BankZonePolygons() do
		local points = {}
		for _, p in z.Points do table.insert(points, Vector2.new(p[1], p[2])) end
		zones[z.Id] = { LocalPolygonXZ = points, MinY = -10, MaxY = 100 }
	end
	local origin = Vector3.new(0, 0, 0)
	local function inAny(pos)
		for _, z in zones do if Protocol.InZone(pos, origin, z) then return true end end
		return false
	end
	assert(inAny(Hub.HubPoint(0, 0)), "Commons centre not covered")
	assert(inAny(Hub.HubPoint(-R + 4, 0)) and inAny(Hub.HubPoint(R - 4, 0)), "Commons east/west rim not covered")
	assert(inAny(Hub.HubPoint(0, R - 4)) and inAny(Hub.HubPoint(0, -R + 4)), "Commons north/south rim not covered")
	local diag = (R - 5) * math.sqrt(0.5)
	assert(inAny(Hub.HubPoint(diag, diag)) and inAny(Hub.HubPoint(-diag, -diag)), "Commons diagonal rim not covered")
	for i = 1, N do
		local slot = Hub.PlotSlots[i]
		local land = Hub.HubLandingPoint(i)
		local h = Hub.PlotBridgeLength / 2
		local mid = Vector3.new(land.X + slot.DX * h, 12, land.Z + slot.DZ * h)
		assert(Protocol.InZone(mid, origin, zones["HUB_BRIDGE_" .. i]), "bridge " .. i .. " not covered")
	end
	assert(zones["HUB_BRIDGE_7"] == nil and zones["HUB_BRIDGE_8"] == nil, "no stale Plot 7/8 bridges")
	assert(Protocol.InZone(Vector3.new(0, 14, (Hub.CausewayTowerZ + Hub.CausewayParkZ()) / 2), origin, zones.HUB_CAUSEWAY), "causeway not covered")
	-- Air outside the circular rim (including old rectangular corners!) must NOT be a bank zone
	assert(not inAny(Hub.HubPoint(R * 0.8, R * 0.8)), "air outside the circular rim must not be a bank zone")
	assert(not inAny(Hub.HubPoint(R + 20, 0)), "air beside the circular Commons must not be a bank zone")
	assert(not inAny(Vector3.new(0, 16, -300)), "tower arrival must not be a bank zone")
	assert(inAny(Hub.HubArrival), "HubArrival must be inside a bankable hub zone")
end)

test("HubArrival is placed on the red runner right at the south entrance of the compact dais", function()
	assert(Hub.HubArrival ~= nil, "HubArrival must be defined")
	assert(math.abs(Hub.HubArrival.X) < 0.1, "HubArrival must be aligned on X = 0")
	assert(Hub.HubArrival.Z > Hub.HubCentre.Z, "HubArrival must be south of the Dais center (+Z)")
	local distFromPlazaCenter = math.abs(Hub.HubArrival.Z - Hub.HubCentre.Z)
	assert(distFromPlazaCenter >= Hub.DaisRadius and distFromPlazaCenter <= Hub.DaisRadius + 10, "HubArrival must be right at the south entrance to the Dais")
end)

test("Lighting: 6 plots and the Commons are Sanctuary, the walkway is Dread, the causeway blends, floors are Storm", function()
	local Light = require(nodes["ReplicatedStorage.Shared.Config.HubLighting"])
	local keys = {}
	for key in Light.Presets.Sanctuary do keys[key] = true end
	for name, preset in Light.Presets do
		for key in keys do assert(preset[key] ~= nil, name .. " is missing " .. key) end
		for key in preset do assert(keys[key], name .. " has extra field " .. key) end
	end
	for i = 1, N do
		local c = Hub.PlotCentre(i)
		local zone, dread = Light.Classify(c.X, c.Z)
		assert(zone == "Hub" and dread == 0, "Plot_" .. i .. " centre is not full Sanctuary")
	end
	assert(select(2, Light.Classify(0, Hub.CausewayParkZ())) == 0, "the Commons' south edge is not full Sanctuary")
	assert(select(2, Light.Classify(0, -Hub.TowerWalkwayRadius)) == 1, "tower walkway is not full Dread")
	local mid = select(2, Light.Classify(0, (Hub.CausewayTowerZ + Hub.CausewayParkZ()) / 2))
	assert(mid > 0.2 and mid < 0.8, "causeway midpoint should be mid-transition, got " .. mid)
	assert(Light.Classify(12000, 12000) == "Storm", "tower floors should use Storm")
end)

test("Raid Portal sits cleanly in the NE wedge inside the circular hub, clear of all 6 spokes and other facilities", function()
	local p = Hub.RaidPortal
	local footprint = 16 * p.Scale
	local distC = math.sqrt(p.X ^ 2 + p.Z ^ 2)
	assert(distC + footprint <= R - 20, "Raid Portal must sit well inside the circular Commons")
	assert(distC - footprint > Hub.RingPromenadeRadius + Hub.RingPromenadeWidth * 0.5, "Raid Portal clears Ring Promenade")
	assert(p.X > 0 and p.Z < 0, "Raid Portal sits in the NE wedge")
	for i = 1, N do
		local land = Hub.HubLandingPoint(i)
		local d = segDist(p.X, p.Z, land.X - Hub.HubCentre.X, land.Z - Hub.HubCentre.Z, 0, 0)
		assert(d - footprint > 7 + 4, "Raid Portal blocks the path to Plot_" .. i)
	end
	local pool = Hub.ReflectingPool
	local dPool = math.sqrt((p.X - pool.X) ^ 2 + (p.Z - pool.Z) ^ 2)
	assert(dPool > footprint + pool.ClearRadius + 15, "Raid Portal crowds the Reflecting Pool")
	local landing = Hub.RaidPortalLanding()
	local landDist = math.sqrt((landing.X - Hub.HubCentre.X) ^ 2 + (landing.Z - Hub.HubCentre.Z) ^ 2)
	assert(landDist < R - 20 and landDist > Hub.RingPromenadeRadius + 10, "RaidPortalLanding sits cleanly on staging forecourt")
end)

test("Runesmith's Anvil sits cleanly in the NW wedge inside the circular hub, clear of all 6 spokes and rim", function()
	local s = Hub.ReforgeStation
	local hole = s.HoleRadius
	local distC = math.sqrt(s.X ^ 2 + s.Z ^ 2)
	assert(s.X < 0 and s.Z < 0, "Runesmith's Anvil sits in the NW wedge")
	assert(hole == 36 and s.PlatformRadius == 16.0 and s.PlatformElevation > 0, "sanctuary chasm and elevated platform dimensions must be defined")
	assert(distC + hole <= R - 18, "Runesmith chasm rim must stay well inside the circular Commons")
	local bridgeLandDist = distC + s.BridgeHubZ
	assert(bridgeLandDist > Hub.RingPromenadeRadius + Hub.RingPromenadeWidth * 0.5, "Runesmith bridge lands cleanly outside Ring Promenade")
	for i = 1, N do
		local land = Hub.HubLandingPoint(i)
		local d = segDist(s.X, s.Z, land.X - Hub.HubCentre.X, land.Z - Hub.HubCentre.Z, 0, 0)
		assert(d - hole > 7 + 3, "Runesmith chasm crowds the path to Plot_" .. i)
	end
	local pool = Hub.ReflectingPool
	assert(math.sqrt((s.X - pool.X) ^ 2 + (s.Z - pool.Z) ^ 2) > s.ClearRadius + pool.ClearRadius + 15, "Runesmith crowds Reflecting Pool")
end)

test("Leaderboard Plaza & Sanctuary Pavilion flank Pilgrim's Way symmetrically inside the circle with full clearance", function()
	local lp = Hub.LeaderboardPlaza
	local pv = Hub.SanctuaryPavilion
	assert(lp.X > 0 and lp.Z > 0, "Leaderboard Plaza sits in the SE wedge")
	assert(pv.X < 0 and pv.Z > 0, "Sanctuary Pavilion sits in the SW wedge")

	local lpDist = math.sqrt(lp.X ^ 2 + lp.Z ^ 2)
	assert(lpDist + lp.ClearRadius <= R - 16, "Leaderboard Plaza must sit inside the circular Commons")
	assert(lpDist - lp.ClearRadius > Hub.RingPromenadeRadius + Hub.RingPromenadeWidth * 0.5, "Leaderboard Plaza clears Ring Promenade")

	-- Check all 4 corners of the 68x26 Leaderboard Plaza apron
	local arrivalLocalZ = Hub.HubArrival.Z - Hub.HubCentre.Z
	local fx, fz = -lp.X, arrivalLocalZ - lp.Z
	local flen = math.sqrt(fx * fx + fz * fz)
	fx, fz = fx / flen, fz / flen
	local rx, rz = -fz, fx
	for _, sx in { -34, 34 } do
		for _, sz in { -13, 13 } do
			local cx = lp.X + rx * sx - fx * sz
			local cz = lp.Z + rz * sx - fz * sz
			assert(math.sqrt(cx * cx + cz * cz) <= R - 20, "Leaderboard Plaza corner too close to circular rim")
			assert(segDist(cx, cz, 0, 0, 0, R) > Hub.BoulevardWidth * 0.5 + 8, "Leaderboard Plaza corner clips Pilgrim's Way")
			for i = 1, N do
				local land = Hub.HubLandingPoint(i)
				assert(segDist(cx, cz, 0, 0, land.X - Hub.HubCentre.X, land.Z - Hub.HubCentre.Z) > 7 + 8, "Leaderboard Plaza corner clips Plot_" .. i .. " spoke")
			end
		end
	end

	local pvDist = math.sqrt(pv.X ^ 2 + pv.Z ^ 2)
	assert(pvDist + pv.ClearRadius <= R - 20, "Sanctuary Pavilion sits inside the circular Commons")
	assert(segDist(pv.X, pv.Z, 0, 0, 0, R) > Hub.BoulevardWidth * 0.5 + pv.ClearRadius + 8, "Sanctuary Pavilion clears Pilgrim's Way")
	for i = 1, N do
		local land = Hub.HubLandingPoint(i)
		assert(segDist(pv.X, pv.Z, 0, 0, land.X - Hub.HubCentre.X, land.Z - Hub.HubCentre.Z) > 7 + pv.ClearRadius + 8, "Sanctuary Pavilion clears Plot_" .. i .. " spoke")
	end
end)

test("Notoriety board stands beside the Hall of Masters apron, inside the circle and clear of every path", function()
	local b = Hub.NotorietyBoard
	assert(type(b) == "table" and type(Hub.NotorietyBoardCFrame) == "function", "HubLayout.NotorietyBoard and its CFrame helper must exist")
	local lp = Hub.LeaderboardPlaza
	local arrivalLocalZ = Hub.HubArrival.Z - Hub.HubCentre.Z
	local fx, fz = -lp.X, arrivalLocalZ - lp.Z
	local flen = math.sqrt(fx * fx + fz * fz)
	fx, fz = fx / flen, fz / flen
	local rx, rz = -fz, fx
	-- The board's ends (posts, plinths and roof overhang reach 9 studs from its centre), turned by Yaw.
	local yaw = math.rad(b.Yaw)
	for _, along in { -9, 9 } do
		local sx, sz = b.X + along * math.cos(yaw), b.Z - along * math.sin(yaw)
		assert(math.abs(sx) > 34 + 1.5, "Notoriety board overlaps the 68-wide Hall of Masters apron")
		local cx = lp.X + rx * sx - fx * sz
		local cz = lp.Z + rz * sx - fz * sz
		assert(math.sqrt(cx * cx + cz * cz) <= R - 16, "Notoriety board too close to the circular rim")
		assert(segDist(cx, cz, 0, 0, 0, R) > Hub.BoulevardWidth * 0.5 + 8, "Notoriety board clips Pilgrim's Way")
		for i = 1, N do
			local land = Hub.HubLandingPoint(i)
			assert(segDist(cx, cz, 0, 0, land.X - Hub.HubCentre.X, land.Z - Hub.HubCentre.Z) > 7 + 4, "Notoriety board clips Plot_" .. i .. " spoke")
		end
	end
end)

test("Group Chest sits in front of the right front-gate Gothic wall bay on all 6 plot courtyards", function()
	local g = Hub.GroupChest
	assert(type(g) == "table" and g.X == 29 and g.Z == -49.5, "HubLayout.GroupChest coordinates must be defined")
	assert(type(Hub.PlotCourtyardCFrame) == "function", "HubLayout.PlotCourtyardCFrame helper must exist")
	assert(type(Hub.GroupChestCFrame) == "function", "HubLayout.GroupChestCFrame helper must exist")

	local halfW, halfD = 3.5 * g.Scale, 2.4 * g.Scale
	assert(g.X - halfW > 16 + 4, "GroupChest clears WestBridgeGateArch right pier and open door")
	assert(g.Z - halfD > -54 + 1.5, "GroupChest clears Wall_West_Bay_29 stone plinth")
	assert(g.X + halfW < 74, "GroupChest stays inside the courtyard walls")
	assert(math.sqrt(g.X ^ 2 + (g.Z + 38) ^ 2) > 15, "GroupChest clears PlotSpawn")
	assert(math.sqrt(g.X ^ 2 + g.Z ^ 2) > 16.5 + 10, "GroupChest clears PlazaFountain")
	assert(math.sqrt((g.X - 48) ^ 2 + (g.Z + 34) ^ 2) > 22, "GroupChest clears SummoningPortal")

	-- Verify expected courtyard world position stays inside Plot_N polygon bounds on all 6 rotated plots
	for i = 1, N do
		local slot = Hub.PlotSlots[i]
		local fx, fz = slot.DX, slot.DZ
		local px, pz = -fz, fx
		local c = Hub.PlotCentre(i)
		local courtyardX = c.X - fx * 100
		local courtyardZ = c.Z - fz * 100
		local worldX = courtyardX + px * g.X + fx * g.Z
		local worldZ = courtyardZ + pz * g.X + fz * g.Z
		-- Check exact local coordinates inside the rotated plot rectangle
		local relX = (worldX - c.X) * px + (worldZ - c.Z) * pz
		local relZ = (worldX - c.X) * fx + (worldZ - c.Z) * fz
		assert(math.abs(relX) < Hub.PlotHalfWidth - 10, "GroupChest local X inside Plot_" .. i)
		assert(relZ > -Hub.PlotFrontDepth + 10 and relZ < Hub.PlotBackDepth - 10, "GroupChest local Z inside Plot_" .. i)
	end
end)

print(string.format("HubLayout: %d passed, %d failed", passed, failed))
if failed > 0 then error("hub layout tests failed") end
