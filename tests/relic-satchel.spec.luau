--!strict
-- tests/relic-satchel.spec.luau
-- Relic Satchel branch (rs_1..rs_5), capacity 1..6, speed/jump curves, back-stack offsets,
-- value line formatting, glow scaling, satchel-keyed contests, and LootDuel.PickPrize.

local TreeConfig = require(nodes["ReplicatedStorage.Shared.Config.FortressTreeConfig"])
local RelicConfig = require(nodes["ReplicatedStorage.Shared.Config.RelicConfig"])
local FortressTree = require(nodes["ReplicatedStorage.Shared.Util.FortressTree"])
local RelicSatchel = require(nodes["ReplicatedStorage.Shared.Util.RelicSatchel"])
local LootDuel = require(nodes["ReplicatedStorage.Shared.Util.LootDuel"])
local GrimoireIcons = require(nodes["ReplicatedStorage.Shared.Util.GrimoireIcons"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function approx(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

local function treeWithSatchel(level: number): FortressTree.Tree
	local tree = FortressTree.DefaultTree()
	for i = 1, level do
		tree.Nodes["rs_" .. i] = true
	end
	return tree
end

test("Satchel tree branch chains rs_1..rs_5 with rising costs, gates, and icon", function()
	assert(TreeConfig.SatchelFacility == "Satchel")
	assert(TreeConfig.BaseRelicSatchel == 1 and TreeConfig.MaxRelicSatchel == 6)
	assert(GrimoireIcons.Resolve("Satchel") ~= nil, "Satchel icon exists")
	assert(GrimoireIcons.Resolve("RelicSatchel") ~= nil, "RelicSatchel alias resolves")

	local expected = {
		{ Id = "rs_1", Name = "Leather Strap", Gold = 2000, Gate = 0 },
		{ Id = "rs_2", Name = "Lashed Frame", Gold = 8000, Gate = 5 },
		{ Id = "rs_3", Name = "Iron-Bound Pack", Gold = 30000, Gate = 10 },
		{ Id = "rs_4", Name = "Runed Harness", Gold = 100000, Gate = 20 },
		{ Id = "rs_5", Name = "Reliquary Carrier", Gold = 300000, Gate = 30 },
	}
	local unlocks = { FortressTree = true }
	local tree = FortressTree.DefaultTree()
	assert(FortressTree.RelicSatchel(nil) == 1 and RelicSatchel.Capacity(nil) == 1)
	assert(FortressTree.RelicSatchel(tree) == 1 and RelicSatchel.Capacity(tree) == 1)

	for i, spec in ipairs(expected) do
		local node = TreeConfig.ById[spec.Id]
		assert(node and node.Kind == "LEVEL" and node.Facility == "Satchel" and node.Level == i, spec.Id .. " exists")
		assert(node.Name == spec.Name and node.Gold == spec.Gold and node.FloorGate == spec.Gate, spec.Id .. " matches plan")
		assert(node.Requires[1] == (if i == 1 then "root" else "rs_" .. (i - 1)), spec.Id .. " chain")
		if spec.Gate > 0 then
			assert(not FortressTree.CanUnlock(tree, spec.Id, 1e9, spec.Gate - 1, unlocks), spec.Id .. " floor gate")
		end
		-- rs_3..rs_5 are income-priced: they cost at least their fixed Gold (FortressTree.BaseCost).
		local cost = FortressTree.NodeCost(tree, spec.Id)
		assert(cost >= spec.Gold and (cost == spec.Gold) == (node.IncomeMinutes == nil), spec.Id .. " price")
		assert(not FortressTree.CanUnlock(tree, spec.Id, cost - 1, 50, unlocks), spec.Id .. " gold gate")
		assert(FortressTree.CanUnlock(tree, spec.Id, cost, spec.Gate, unlocks), spec.Id .. " unlockable")
		tree.Nodes[spec.Id] = true
		assert(FortressTree.RelicSatchel(tree) == i + 1, "RelicSatchel grows to " .. (i + 1))
		assert(RelicSatchel.Capacity(tree) == i + 1, "Capacity grows to " .. (i + 1))
	end
	assert(FortressTree.RelicSatchel(tree) == 6 and RelicSatchel.Capacity(tree) == 6)
	assert(not FortressTree.CanUnlock(tree, "rs_5", 1e9, 50, unlocks), "rs_5 cannot be bought twice")
	assert(RelicSatchel.Capacity(tree, 2) == 8, "extraBonus term ready for future sources")
end)

test("a gap in owned Satchel nodes stops the capacity count", function()
	local tree = treeWithSatchel(1)
	tree.Nodes.rs_3 = true
	assert(FortressTree.RelicSatchel(tree) == 2 and RelicSatchel.Capacity(tree) == 2)
end)

test("speed curve matches single relic today and stacks -5% per extra relic down to 0.35", function()
	assert(approx(RelicSatchel.SpeedMultiplier({}), 1.0), "empty satchel is full speed")
	assert(approx(RelicSatchel.SpeedMultiplier({ RelicConfig.MANA_GEODE }), 0.85), "1 geode = -15%")
	assert(approx(RelicSatchel.SpeedMultiplier({ RelicConfig.CURSED_URN }), 0.75), "1 urn = -25%")
	assert(approx(RelicSatchel.SpeedMultiplier({ RelicConfig.ABYSSAL_CORE }), 0.65), "1 core = -35%")
	assert(approx(RelicSatchel.SpeedMultiplier({ RelicConfig.CALAMITY_HEART }), 0.55), "1 heart = -45%")

	-- 2 geodes: 1 - (0.15 + 0.05) = 0.80
	assert(approx(RelicSatchel.SpeedMultiplier({ { TierId = "MANA_GEODE" }, { TierId = "MANA_GEODE" } }), 0.80))
	-- 6 geodes: 1 - (0.15 + 0.25) = 0.60
	local sixGeodes = {}
	for i = 1, 6 do sixGeodes[i] = RelicConfig.MANA_GEODE end
	assert(approx(RelicSatchel.SpeedMultiplier(sixGeodes), 0.60))

	-- Mixed stack: heaviest tier penalty (Core 0.35) + 2 extra * 0.05 = 0.45 -> 0.55
	assert(approx(RelicSatchel.SpeedMultiplier({
		{ TierId = "MANA_GEODE" },
		{ TierId = "ABYSSAL_CORE" },
		{ TierId = "CURSED_URN" },
	}), 0.55))

	-- 6 Hearts: 1 - (0.45 + 0.25) = 0.30 -> clamped at 0.35
	local sixHearts = {}
	for i = 1, 6 do sixHearts[i] = RelicConfig.CALAMITY_HEART end
	assert(approx(RelicSatchel.SpeedMultiplier(sixHearts), 0.35))
end)

test("jump is disabled iff any carried relic disables jump", function()
	assert(not RelicSatchel.DisablesJump({}))
	assert(not RelicSatchel.DisablesJump({ RelicConfig.MANA_GEODE, RelicConfig.CURSED_URN }))
	assert(RelicSatchel.DisablesJump({ RelicConfig.MANA_GEODE, RelicConfig.ABYSSAL_CORE }))
	assert(RelicSatchel.DisablesJump({ { TierId = "MANA_GEODE" }, { TierId = "CALAMITY_HEART" } }))
end)

test("back-stack offsets climb behind the back and glow scales with fill ratio", function()
	local prevY = -math.huge
	for i = 1, 6 do
		local cf = RelicSatchel.StackOffset(i)
		assert(cf.Position.X == 0 and approx(cf.Position.Z, RelicConfig.Satchel.StackBackZ), "behind back on +Z")
		assert(cf.Position.Y > prevY, "each relic stacks higher")
		prevY = cf.Position.Y
	end
	assert(approx(RelicSatchel.BillboardOffsetY(1), 4.1), "1-relic billboard stays above LootThiefTag")
	assert(RelicSatchel.BillboardOffsetY(6) > RelicSatchel.BillboardOffsetY(4) and RelicSatchel.BillboardOffsetY(4) > 4.1,
		"billboard rises cleanly above taller 4-6 relic stacks")
	local b1, r1 = RelicSatchel.GlowIntensity(1, 6)
	local b6, r6 = RelicSatchel.GlowIntensity(6, 6)
	assert(b1 > 0 and b6 > b1 and r6 > r1, "glow grows brighter with count / capacity")
	local b0, r0 = RelicSatchel.GlowIntensity(0, 6)
	assert(b0 == 0 and r0 == 0)
end)

test("value totals and billboard value line formatting", function()
	local stack = {
		{ TierId = "MANA_GEODE", GemMultiplier = 1, RewardMultiplier = 1 }, -- 100 Gems, 250 Gold
		{ TierId = "CURSED_URN", GemMultiplier = 2, RewardMultiplier = 2 }, -- 600 Gems, 2400 Gold, 1 Stone
		{ TierId = "ABYSSAL_CORE", GemMultiplier = 1.4, RewardMultiplier = 1 }, -- 1400 Gems, 4000 Gold, 2 Stones
	}
	local gems, gold, stones = RelicSatchel.Value(stack)
	assert(gems == 2100 and gold == 6650 and stones == 3, `got {gems}, {gold}, {stones}`)
	assert(RelicSatchel.FormatValueLine(1, 100) == "carrying 1 relic · 100 Gems")
	assert(RelicSatchel.FormatValueLine(4, 2100) == "carrying 4 relics · 2.1K Gems")
	assert(RelicSatchel.FormatValueLine(2, 1000) == "carrying 2 relics · 1K Gems")
	assert(RelicSatchel.FormatValueLine(6, 1500000) == "carrying 6 relics · 1.5M Gems")
end)

test("LootDuel.PickPrize picks highest value (Gems then Gold) plus one random other", function()
	assert(#LootDuel.PickPrize({}) == 0, "empty satchel pays nothing")

	local geode = { RelicId = 1, TierId = "MANA_GEODE", GemMultiplier = 1, RewardMultiplier = 1 }
	local urn = { RelicId = 2, TierId = "CURSED_URN", GemMultiplier = 1, RewardMultiplier = 1 }
	local core = { RelicId = 3, TierId = "ABYSSAL_CORE", GemMultiplier = 1, RewardMultiplier = 1 }
	local heart = { RelicId = 4, TierId = "CALAMITY_HEART", GemMultiplier = 1, RewardMultiplier = 1 }

	local single = LootDuel.PickPrize({ geode })
	assert(#single == 1 and single[1] == geode, "single relic returns that one relic")

	-- Deterministic rng picking first and last of remaining
	local pFirst = LootDuel.PickPrize({ geode, heart, urn, core }, function() return 0.0 end)
	assert(#pFirst == 2 and pFirst[1] == heart and pFirst[2] == geode, "highest is Heart, random(0) picks first remaining (Geode)")
	local pLast = LootDuel.PickPrize({ geode, heart, urn, core }, function() return 0.999 end)
	assert(#pLast == 2 and pLast[1] == heart and pLast[2] == core, "highest is Heart, random(0.999) picks last remaining (Core)")

	-- Tie in Gems broken by Gold at its floor
	local lowFloor = { RelicId = 10, TierId = "MANA_GEODE", GemMultiplier = 1, RewardMultiplier = 1 }
	local highGold = { RelicId = 11, TierId = "MANA_GEODE", GemMultiplier = 1, RewardMultiplier = 3 }
	local tiePick = LootDuel.PickPrize({ lowFloor, highGold }, function() return 0.0 end)
	assert(tiePick[1] == highGold and tiePick[2] == lowFloor, "Gems tie breaks by higher floor-scaled Gold")

	-- Exact tie in Gems and Gold keeps earliest relic deterministically
	local tieA = { RelicId = 20, Gems = 500, Gold = 1000 }
	local tieB = { RelicId = 21, Gems = 500, Gold = 1000 }
	local exactTie = LootDuel.PickPrize({ tieA, tieB }, function() return 0.0 end)
	assert(exactTie[1] == tieA and exactTie[2] == tieB, "exact tie picks first relic deterministically")

	-- Readable prize phrases
	assert(RelicSatchel.FormatPrizeName({ heart, geode }) == "the Calamity Heart and a Mana Geode")
	assert(RelicSatchel.FormatPrizeName({ core }) == "the Abyssal Core")
	assert(RelicSatchel.FormatPrizeName({ heart, core }) == "the Calamity Heart and an Abyssal Core")
	assert(RelicSatchel.FormatPrizeName({}) == "")
end)

test("satchel-keyed contests accumulate stolen relics and resolve over a prize list", function()
	local THIEF, VICTIM_A, VICTIM_B, HUNTER = 10, 20, 30, 40
	local contest = LootDuel.NewContest(101, VICTIM_A, THIEF, 500)
	assert(contest.SatchelUserId == THIEF and contest.ThiefUserId == THIEF)
	assert(contest.StolenIds[101] and contest.Victims[VICTIM_A])

	LootDuel.AddStolen(contest, 102, VICTIM_B, 560)
	assert(contest.StolenIds[101] and contest.StolenIds[102])
	assert(contest.Victims[VICTIM_A] and contest.Victims[VICTIM_B])
	assert(contest.ExpiresAt == 560 + LootDuel.THIEF_FLAG_SECONDS, "new theft refreshes ExpiresAt")

	-- Victim A recovers 101: contest stays open while 102 remains
	assert(not LootDuel.RemoveStolen(contest, 101))
	assert(LootDuel.HasStolen(contest) and not contest.StolenIds[101] and contest.StolenIds[102])

	-- Resolve over two prize drops locks loser out of both and transfers ownership of both
	contest.ChallengerUserId = HUNTER
	local d1: any = { RelicId = 102, KillerUserId = VICTIM_B, DuelLocked = true }
	local d2: any = { RelicId = 103, KillerUserId = THIEF, DuelLocked = true }
	local loser = LootDuel.Resolve(contest, { d1, d2 }, HUNTER)
	assert(loser == THIEF and contest.Status == "RESOLVED" and contest.WinnerUserId == HUNTER)
	assert(d1.KillerUserId == HUNTER and d2.KillerUserId == HUNTER)
	assert(d1.LockedOut[THIEF] and d2.LockedOut[THIEF])
	assert(not d1.DuelLocked and not d2.DuelLocked)

	-- Removing the last stolen id reports empty
	assert(LootDuel.RemoveStolen(contest, 102) and not LootDuel.HasStolen(contest))
end)

test("re-anchored satchel value uses the biome Gem scale, capped by the carrier's progress", function()
	local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
	Tuning.Override("GemReanchor", true)
	local urnId = RelicConfig.Biomes[1].DropTable[2]
	local relic = { TierId = urnId, GemMultiplier = 1, RewardMultiplier = 1 }
	local base = RelicConfig.PayoutOf(RelicConfig.GetItem(urnId)).Gems
	assert(RelicSatchel.RelicValue(relic) == math.round(base * 3.5), "the relic's own value carries its biome's scale")
	assert(RelicSatchel.RelicValue(relic, 3) == math.round(base * 3.5), "a newcomer banks the full scale")
	assert(RelicSatchel.RelicValue(relic, 50) == math.round(base * 1.51), "a Floor 50 Master banks the top biome's scale")
	assert(RelicSatchel.Value({ relic, relic }, 50) == 2 * math.round(base * 1.51))
	Tuning.Override("GemReanchor", nil)
	assert(RelicSatchel.RelicValue(relic, 50) == RelicConfig.GetItem(urnId).Payout.Gems, "unchanged while GemReanchor is off")
end)

print(string.format("relic-satchel.spec: %d passed", passed))
