--!strict
-- tests/inventory-capacity.spec.luau
-- Storage branch of the Fortress Tree and the hero/artifact backpack caps (InventoryCapacity).

local TreeConfig = require(nodes["ReplicatedStorage.Shared.Config.FortressTreeConfig"])
local FortressTree = require(nodes["ReplicatedStorage.Shared.Util.FortressTree"])
local InventoryCapacity = require(nodes["ReplicatedStorage.Shared.Util.InventoryCapacity"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function treeWith(level: number): any
	local tree = FortressTree.DefaultTree()
	for i = 1, level do tree.Nodes["st_" .. i] = true end
	return tree
end

test("base caps are 50 heroes and 50 artifacts", function()
	assert(InventoryCapacity.HeroCap(nil) == 50 and InventoryCapacity.ArtifactCap(nil) == 50, "base caps")
	local tree = FortressTree.DefaultTree()
	assert(InventoryCapacity.HeroCap(tree) == 50 and InventoryCapacity.ArtifactCap(tree) == 50, "default tree caps")
end)

test("Storage nodes alternate +25 heroes and +25 artifacts", function()
	local expected = { { 75, 50 }, { 75, 75 }, { 100, 75 }, { 100, 100 }, { 125, 100 }, { 125, 125 } }
	for level, caps in expected do
		local tree = treeWith(level)
		assert(InventoryCapacity.HeroCap(tree) == caps[1], "hero cap at Storage " .. level)
		assert(InventoryCapacity.ArtifactCap(tree) == caps[2], "artifact cap at Storage " .. level)
	end
end)

test("Storage nodes chain from the root with rising costs and floor gates", function()
	local previousGold, previousGate = 0, 0
	for level = 1, 6 do
		local node = TreeConfig.ById["st_" .. level]
		assert(node and node.Kind == "LEVEL" and node.Facility == TreeConfig.StorageFacility, "st_" .. level .. " exists")
		assert(node.Requires[1] == (if level == 1 then "root" else "st_" .. (level - 1)), "chain")
		assert(node.Gold > previousGold and node.FloorGate >= previousGate, "progression")
		previousGold, previousGate = node.Gold, node.FloorGate
	end
	local unlocks = { FortressTree = true }
	assert(not FortressTree.CanUnlock(FortressTree.DefaultTree(), "st_2", 1e9, 50, unlocks), "st_2 needs st_1")
	assert(FortressTree.CanUnlock(FortressTree.DefaultTree(), "st_1", 1e9, 0, unlocks), "st_1 buyable")
end)

test("a gap in owned Storage nodes stops the level count", function()
	local tree = treeWith(1)
	tree.Nodes.st_3 = true
	assert(InventoryCapacity.HeroCap(tree) == 75 and InventoryCapacity.ArtifactCap(tree) == 50, "gap ignored")
end)

test("facility workers are out of the backpack and the hero count", function()
	local profile = {
		Heroes = {
			a = { Assignment = "BENCHED" },
			b = { Assignment = "SQUAD_SLOT_1" },
			c = { Assignment = "FACILITY_MARKET" },
			d = { Assignment = "FACILITY_GUARD_POST" },
		},
		Artifacts = { x = {}, y = {} },
	}
	assert(InventoryCapacity.IsInFacility(profile.Heroes.c), "market worker is in a facility")
	assert(not InventoryCapacity.IsInFacility(profile.Heroes.b), "squad hero is not")
	assert(InventoryCapacity.HeroCount(profile) == 2, "only backpack heroes count")
	assert(InventoryCapacity.ArtifactCount(profile) == 2, "artifact count")
	profile.Heroes.c.Assignment = "BENCHED"
	assert(InventoryCapacity.HeroCount(profile) == 3, "unassigned hero returns to the count")
end)

test("deep tree nodes cost minutes of frontier income at their gate; every price follows the patrol Gold ratio", function()
	local FrontierIncome = require(nodes["ReplicatedStorage.Shared.Util.FrontierIncome"])
	local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
	local priced = 0
	for _, node in TreeConfig.Nodes do
		local cost = FortressTree.BaseCost(node)
		local ratio = FrontierIncome.PatrolGoldRatio(node.FloorGate)
		if node.IncomeMinutes then
			priced += 1
			assert(node.FloorGate >= 10 and node.Branch ~= "Command", node.Id .. " income pricing is for deep nodes only")
			local minutes = node.IncomeMinutes * FrontierIncome.GoldPerMinute(node.FloorGate, true)
			assert(cost == FrontierIncome.Round(math.max(node.Gold, minutes) * ratio), node.Id .. " costs its income minutes")
		else
			assert(cost == FrontierIncome.Round(node.Gold * ratio), node.Id .. " scales its fixed price")
		end
		assert(node.Gold == 0 or cost > node.Gold, node.Id .. " costs more than before kill rewards tripled")
	end
	assert(priced == 24, "24 income-priced nodes, got " .. priced)
	assert(FortressTree.NodeCost(nil, "sq_1") == 1390, "the second squad slot is 500 x the Floor 1 patrol ratio")
	assert(FortressTree.NodeCost(nil, "sq_4") == 36800, "the fifth squad slot is 15,000 x the Floor 10 patrol ratio")
	assert(FortressTree.NodeCost(nil, "gb_5") == FrontierIncome.Round(50 * FrontierIncome.GoldPerMinute(25, true) * FrontierIncome.PatrolGoldRatio(25)))
	-- Eternal Stoking grows from its income-priced rank-0 cost.
	local base = FortressTree.NodeCost({ Nodes = {}, RollLuckRank = 0 }, "rl_endless")
	local rank3 = FortressTree.NodeCost({ Nodes = {}, RollLuckRank = 3 }, "rl_endless")
	assert(base == FortressTree.BaseCost(TreeConfig.ById.rl_endless) and rank3 == FrontierIncome.Round(base * 1.22 ^ 3))
	-- Prices are measured on the base relic table, so turning GemReanchor on never makes the tree cheaper,
	-- even though the frontier income it re-anchors does drop.
	local before = {}
	for _, node in TreeConfig.Nodes do
		before[node.Id] = FortressTree.BaseCost(node)
	end
	local liveIncome = FrontierIncome.GoldPerMinute(25)
	Tuning.Override("GemReanchor", true)
	local reanchoredIncome = FrontierIncome.GoldPerMinute(25)
	local unchanged = true
	for _, node in TreeConfig.Nodes do
		unchanged = unchanged and FortressTree.BaseCost(node) == before[node.Id]
	end
	Tuning.Override("GemReanchor", nil)
	assert(unchanged, "GemReanchor leaves every tree price unchanged")
	assert(reanchoredIncome < liveIncome, "GemReanchor still re-anchors frontier income for other prices")
end)

test("Denser floors: from Floor 21 frontier income counts 20% more Regular kills and relics, Elites unchanged", function()
	local FrontierIncome = require(nodes["ReplicatedStorage.Shared.Util.FrontierIncome"])
	local Floors = require(nodes["ReplicatedStorage.Shared.Config.TowerFloorConfig"])
	assert(FrontierIncome.KillRate(20, "REGULAR") == 30 and FrontierIncome.KillRate(21, "REGULAR") == 36)
	assert(FrontierIncome.KillRate(20, "ELITE") == 3 and FrontierIncome.KillRate(50, "ELITE") == 3)
	assert(FrontierIncome.RelicRate(20) == 1 and FrontierIncome.RelicRate(21) == 1.2)
	-- Floor 21's income counts 36 Regular and 3 Elite kills a minute, plus 1.2 banked relics.
	local regular = Floors.GetKillRewards(21, "REGULAR")
	local elite = Floors.GetKillRewards(21, "ELITE")
	assert(FrontierIncome.GoldPerMinute(21) > regular.BaseGold * 36 + elite.BaseGold * 3, "kills plus a banked relic")
	assert(FrontierIncome.PatrolGemsPerMinute(21) > regular.Gems * 36 + elite.Gems * 3, "patrol Gems count the dense kill rate plus relics")
end)

print(string.format("inventory-capacity: %d passed", passed))
