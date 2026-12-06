--!strict
-- tests/billboard-budget.spec.luau
-- Distance-band hysteresis, expanded sign cap, safe-area hero nameplate suppression, and hub zone
-- classification checks (hub-polish Step 2).

local Budget = require(nodes["ReplicatedStorage.Shared.Util.BillboardBudgetRules"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

test("distance bands resolve cleanly and resist flicker via hysteresis", function()
	assert(Budget.ResolveBand(200, nil) == "Far")
	assert(Budget.ResolveBand(80, nil) == "Approaching")
	assert(Budget.ResolveBand(20, nil) == "Nearby")
	-- Walking outward past 35 but within hysteresis (+6 = 41) stays Nearby
	assert(Budget.ResolveBand(39, "Nearby") == "Nearby")
	assert(Budget.ResolveBand(42, "Nearby") == "Approaching")
	-- Walking inward past 120 stays Far until <= 114
	assert(Budget.ResolveBand(117, "Far") == "Far")
	assert(Budget.ResolveBand(113, "Far") == "Approaching")
end)

test("caps simultaneously expanded non-critical signs at 2 by priority then proximity", function()
	local modes = Budget.AssignModes({
		{ Id = "A", Distance = 28, Priority = 0, Band = "Nearby" },
		{ Id = "B", Distance = 14, Priority = 0, Band = "Nearby" },
		{ Id = "C", Distance = 20, Priority = 0, Band = "Nearby" },
		{ Id = "D", Distance = 70, Priority = 0, Band = "Approaching" },
		{ Id = "E", Distance = 180, Priority = 0, Band = "Far" },
	}, 2)
	assert(modes.B == "Full" and modes.C == "Full", "closest two Nearby win Full")
	assert(modes.A == "Compact", "third Nearby degrades to Compact")
	assert(modes.D == "Compact", "Approaching stays Compact")
	assert(modes.E == "Hidden", "Far is Hidden")
end)

test("safe-area healthy idle heroes hide overhead plates; danger/combat/tower restores them", function()
	assert(not Budget.ShouldShowHeroNameplate({ InTower = false, HpFraction = 1, IsDown = false, IsFighting = false, IsDueling = false }))
	assert(Budget.ShouldShowHeroNameplate({ InTower = true, HpFraction = 1, IsDown = false, IsFighting = false, IsDueling = false }))
	assert(Budget.ShouldShowHeroNameplate({ InTower = false, HpFraction = 0.85, IsDown = false, IsFighting = false, IsDueling = false }))
	assert(Budget.ShouldShowHeroNameplate({ InTower = false, HpFraction = 1, IsDown = true, IsFighting = false, IsDueling = false }))
	assert(Budget.ShouldShowHeroNameplate({ InTower = false, HpFraction = 1, IsDown = false, IsFighting = true, IsDueling = false }))
	assert(Budget.ShouldShowHeroNameplate({ InTower = false, HpFraction = 1, IsDown = false, IsFighting = false, IsDueling = true }))
end)

test("hub location classifies Floor, Island, Hub and Tower Gate accurately", function()
	assert(Budget.ClassifyHubLocation(0, -735, 3, -448, -588) == "Floor")
	assert(Budget.ClassifyHubLocation(-440, -590, 0, -448, -588) == "Island")
	assert(Budget.ClassifyHubLocation(0, -735, 0, -448, -588) == "Hub")
	assert(Budget.ClassifyHubLocation(0, -342, 0, -448, -588) == "Tower")
end)

print(string.format("billboard-budget.spec: %d passed", passed))
