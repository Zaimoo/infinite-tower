--!strict
-- tests/hub-grass-mask.spec.luau
-- Pure math & layout tests for HubGrassMask (circular bounds, radial+ring Hub path/landmark exclusions,
-- deterministic noise clustering, and distance emergence fade).

local HubLayout = require(nodes["ReplicatedStorage.Shared.Config.HubLayout"])
local HubGrassMask = require(nodes["ReplicatedStorage.Shared.Util.HubGrassMask"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

test("InsideHubBounds matches the circular Cloister Commons (R = 185) with rim margin", function()
	local rEff = HubLayout.HubRadius - HubGrassMask.Config.EdgeMargin
	assert(HubGrassMask.InsideHubBounds(0, 0), "Hub centre should be inside")
	assert(HubGrassMask.InsideHubBounds(-110, 90), "SW circular lawn should be inside")
	assert(HubGrassMask.InsideHubBounds(110, -90), "NE circular lawn should be inside")
	assert(HubGrassMask.InsideHubBounds(rEff - 1, 0), "Just inside circular rim margin should be inside")
	assert(not HubGrassMask.InsideHubBounds(rEff + 1, 0), "Rim margin should exclude outer wall strip")
	assert(not HubGrassMask.InsideHubBounds(0, HubLayout.HubRadius - 2), "Rim margin should exclude south wall strip")
	-- Diagonal outside circle (140^2 + 140^2 = 198^2 > 180^2) must be excluded!
	assert(not HubGrassMask.InsideHubBounds(140, 140), "Outside circular arc must be excluded")
	assert(not HubGrassMask.InsideHubBounds(-140, -140), "Old rectangular NW corner must be excluded")
end)

test("IsOnPathOrLandmark excludes Dais, Ring Promenade, Pilgrim's Way, 6 radial spokes, and facilities", function()
	assert(HubGrassMask.IsOnPathOrLandmark(0, 0), "WayfinderDais centre excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(0, HubLayout.DaisRadius), "WayfinderDais edge excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(0, 120), "Pilgrim's Way boulevard excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(HubLayout.RingPromenadeRadius, 0), "RingPromenade east arc excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(-HubLayout.RingPromenadeRadius, 0), "RingPromenade west arc excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(HubLayout.LeaderboardPlaza.X, HubLayout.LeaderboardPlaza.Z), "Leaderboard Plaza footprint excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(HubLayout.SanctuaryPavilion.X, HubLayout.SanctuaryPavilion.Z), "Sanctuary Pavilion footprint excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(HubLayout.ReflectingPool.X, HubLayout.ReflectingPool.Z), "ReflectingPool excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(HubLayout.RaidPortal.X, HubLayout.RaidPortal.Z), "RaidPortal excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(HubLayout.ReforgeStation.X, HubLayout.ReforgeStation.Z), "ReforgeStation excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(124, 22), "East Ten-Biomes Sanctum excluded")
	assert(HubGrassMask.IsOnPathOrLandmark(0, -60), "North Moonbridge Walk excluded")

	-- Radial path midpoints to all 6 plots must be excluded
	local c = HubLayout.HubCentre
	for i = 1, HubLayout.PlotCount do
		local land = HubLayout.HubLandingPoint(i)
		local lx, lz = land.X - c.X, land.Z - c.Z
		assert(HubGrassMask.IsOnPathOrLandmark(lx * 0.55, lz * 0.55), "Plot_" .. i .. " radial path midpoint excluded")
	end

	-- Open green pie-wedges inside the circle must remain clear for proximity grass
	assert(not HubGrassMask.IsOnPathOrLandmark(-124, 22), "West Sakura Grove open lawn should allow grass")
	assert(not HubGrassMask.IsOnPathOrLandmark(-52, 10), "Inner WSW green bay should allow grass")
	assert(not HubGrassMask.IsOnPathOrLandmark(52, 10), "Inner ESE green bay should allow grass")
end)

test("SampleCell is deterministic and produces natural clustered patches", function()
	local ok1, x1, z1, d1, y1 = HubGrassMask.SampleCell(-34, 6)
	local ok2, x2, z2, d2, y2 = HubGrassMask.SampleCell(-34, 6)
	assert(ok1 == ok2 and x1 == x2 and z1 == z2 and d1 == d2 and y1 == y2, "Same cell must sample identically")

	local hits, total = 0, 0
	for cx = -42, -26 do
		for cz = -4, 14 do
			total += 1
			local ok, lx, lz = HubGrassMask.SampleCell(cx, cz)
			if ok then
				hits += 1
				assert(HubGrassMask.InsideHubBounds(lx, lz), "Sampled cell must be inside circular Hub bounds")
				assert(not HubGrassMask.IsOnPathOrLandmark(lx, lz), "Sampled cell must clear paths and landmarks")
			end
		end
	end
	assert(hits > 0 and hits < total, string.format("Expected organic grass clustering (got %d/%d hits)", hits, total))
end)

test("FadeFactor smoothly fades from 1 inside FadeStartRadius to 0 at ActiveRadius", function()
	local cfg = HubGrassMask.Config
	assert(HubGrassMask.FadeFactor(0) == 1)
	assert(HubGrassMask.FadeFactor(cfg.FadeStartRadius) == 1)
	local mid = HubGrassMask.FadeFactor((cfg.FadeStartRadius + cfg.ActiveRadius) * 0.5)
	assert(mid > 0.4 and mid < 0.6, "Midpoint smoothstep should be near 0.5, got " .. tostring(mid))
	assert(HubGrassMask.FadeFactor(cfg.FadeStartRadius + 1) > HubGrassMask.FadeFactor(cfg.ActiveRadius - 1))
	assert(HubGrassMask.FadeFactor(cfg.ActiveRadius) == 0)
	assert(HubGrassMask.FadeFactor(cfg.ActiveRadius + 20) == 0)
end)

print(`hub-grass-mask: {passed} passed`)
