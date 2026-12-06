--!strict
-- tests/world-sign-style.spec.luau
-- Verifies WorldSignStyle themes, hub skyline distance budgets, and smoothstep fade math.

local HubLayout = require(nodes["ReplicatedStorage.Shared.Config.HubLayout"])
local WorldSignStyle = require(nodes["ReplicatedStorage.Shared.Util.WorldSignStyle"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

test("every hub station and plot facility has a valid obsidian-and-accent theme preset", function()
	local required = {
		"Raid",
		"Reforge",
		"GroupChest",
		"Market",
		"TrainingGrounds",
		"GuardPost",
		"Blacksmith",
		"ThePit",
		"Summoning",
		"GodsBlessing",
		"Landmark",
	}
	for _, key in required do
		local t = WorldSignStyle.GetTheme(key)
		assert(t == WorldSignStyle.Themes[key], "missing WorldSignStyle theme: " .. key)
		assert(t.BgTop ~= nil and t.BgBottom ~= nil and t.Accent ~= nil, key .. " missing base colors")
		assert(t.TitleTop ~= nil and t.TitleBottom ~= nil and t.SubText ~= nil, key .. " missing text colors")
	end
	assert(WorldSignStyle.GetTheme("UnknownKey") == WorldSignStyle.Themes.Landmark, "unknown theme falls back to Landmark")
end)

test("hub distance budgets keep distant Raid, Reforge, and Group Chest titles off the central skyline", function()
	local b = WorldSignStyle.Budgets
	local arrivalLocalZ = HubLayout.HubArrival.Z - HubLayout.HubCentre.Z -- +61
	local raidDistFromArrival = math.sqrt(HubLayout.RaidPortal.X ^ 2 + (HubLayout.RaidPortal.Z - arrivalLocalZ) ^ 2)
	local reforgeDistFromArrival = math.sqrt(HubLayout.ReforgeStation.X ^ 2 + (HubLayout.ReforgeStation.Z - arrivalLocalZ) ^ 2)

	assert(b.RaidCalm.MaxDistance < raidDistFromArrival, "calm Raid sign must vanish before HubArrival")
	assert(b.RaidOpen.MaxDistance > b.RaidCalm.MaxDistance and b.RaidOpen.MaxDistance < raidDistFromArrival, "open Raid sign extends slightly without reaching HubArrival")
	assert(b.Reforge.MaxDistance < reforgeDistFromArrival, "Reforge sign must vanish before HubArrival")
	assert(b.GroupChest.MaxDistance <= 80, "Group Chest sign must stay inside its plot courtyard and not cross the chasm")
	assert(b.PlotFacility.MaxDistance <= 120 and b.PlotFacility.FadeStart < b.PlotFacility.MaxDistance, "Plot facility fade range must be valid")
end)

test("DistanceTransparency smoothly interpolates from 0 at fadeStart to 1 at maxDistance", function()
	assert(WorldSignStyle.DistanceTransparency(0, 80, 120) == 0)
	assert(WorldSignStyle.DistanceTransparency(80, 80, 120) == 0)
	local mid = WorldSignStyle.DistanceTransparency(100, 80, 120)
	assert(math.abs(mid - 0.5) < 1e-4, "midpoint smoothstep should be 0.5, got " .. tostring(mid))
	assert(WorldSignStyle.DistanceTransparency(120, 80, 120) == 1)
	assert(WorldSignStyle.DistanceTransparency(250, 80, 120) == 1)
	assert(WorldSignStyle.DistanceTransparency(90, 80, 120) < WorldSignStyle.DistanceTransparency(110, 80, 120))
end)

print(string.format("world-sign-style: %d passed", passed))
