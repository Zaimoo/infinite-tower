-- tests/auto-synth.spec.luau
-- Economy Step 11 (E3, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §14): with the player key AutoSynthFodder on, a
-- summon past the hero cap goes ahead and its new Common/Uncommon heroes feed the hero marked in The Pit, for free.
-- Covers AutoSynthRules and PitService's AUTO_TARGET command and AutoFeed.
local Catalog = require(nodes["ReplicatedStorage.Shared.Config.HeroCatalog"])
local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local Stats = require(nodes["ReplicatedStorage.Shared.Util.StatFormulas"])
local Math = require(nodes["ReplicatedStorage.Shared.Util.PitMath"])
local Rules = require(nodes["ReplicatedStorage.Shared.Util.AutoSynthRules"])
local PitService = require(nodes["ServerScriptService.Core.PitService"])

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function hero(id, seedId, fields)
	local seed = Catalog.Seeds[seedId]
	local value = {
		UUID = id, TemplateId = seed.HeroId, DisplayName = seed.DisplayName, Archetype = seed.Archetype,
		Stars = seed.BaseStar, Level = 1, XP = 0, OverflowXP = 0, QualityScalar = 1, Rarity = Catalog.RarityOf(seed.HeroId),
		BaseHP = seed.NativeHP, BaseATK = seed.NativeATK, BaseLabor = seed.NativeLabor,
		AttackInterval = seed.AttackInterval, AttackRange = seed.AttackRange,
		CurrentStamina = 100, MaxStamina = 100, ComaUntilTimestamp = 0, IsHardAuditComa = false, Assignment = "BENCHED",
		Locked = false, Favorite = false,
	}
	for k, v in pairs(fields or {}) do value[k] = v end
	return value
end
local function profile()
	return {
		SchemaVersion = 1, Currencies = { Gold = 1000, Gems = 0 },
		Heroes = { r = hero("r", "hero_catio", { Level = 5 }) },
		DeployedSquadOrder = {}, Facilities = {}, UnlockedResearch = {}, PitMaterials = {}, Social = {},
	}
end

test("Key is a player key published to the client, default off", function()
	assert(Tuning.Default("AutoSynthFodder") == false and not Tuning.IsGlobal("AutoSynthFodder"))
	assert(table.find(Tuning.ClientKeys, "AutoSynthFodder"))
end)

test("Only Common and Uncommon banner heroes are fodder", function()
	assert(Rules.IsFodder(hero("a", "hero_gide")) and Rules.IsFodder(hero("b", "hero_aaron")) and Rules.IsFodder(hero("c", "hero_jenna")))
	assert(not Rules.IsFodder(hero("d", "hero_catio")) and not Rules.IsFodder(hero("e", "hero_astrea")))
	assert(not Rules.IsFodder(hero("f", "hero_isabelle")), "mirror heroes are never fodder")
end)

test("PickFodder takes the weakest first and never more than asked", function()
	local list = { hero("1", "hero_aaron"), hero("2", "hero_catio"), hero("3", "hero_gide"), hero("4", "hero_shurn"), hero("5", "hero_edis") }
	local picked = Rules.PickFodder(list, 2)
	assert(#picked == 2 and picked[1].UUID == "3" and picked[2].UUID == "4", "Commons in summon order before the Uncommon")
	assert(#Rules.PickFodder(list, 10) == 3 and #Rules.PickFodder(list, 0) == 0)
end)

test("Target problems and repair", function()
	local p = profile()
	assert(Rules.TargetProblem(p, nil) and Rules.TargetProblem(p, "missing"))
	assert(Rules.TargetProblem(p, "r", 0) == nil)
	p.Heroes.r.Level = Stats.GetMaxLevel(p.Heroes.r.Stars)
	assert(string.find(Rules.TargetProblem(p, "r", 0) or "", "level cap"))
	p.Heroes.r.Level, p.Heroes.r.ComaUntilTimestamp = 5, 10
	assert(string.find(Rules.TargetProblem(p, "r", 5) or "", "Coma"))
	p.AutoSynthTarget = "gone"; Rules.Sanitize(p); assert(p.AutoSynthTarget == nil)
	p.AutoSynthTarget = "r"; Rules.Sanitize(p); assert(p.AutoSynthTarget == "r")
	assert(Rules.AllowsOverCap(50, 50) and not Rules.AllowsOverCap(51, 50))
end)

test("AUTO_TARGET marks and clears through The Pit", function()
	local now = 100
	local p = profile()
	PitService.EnsureDefaults(p)
	local service = PitService.new({ GetProfile = function() return p end, GenerateToken = function() return "t" end,
		Clock = function() return now end, SyncProfile = function() end })
	local r = service:Request("m", "AUTO_TARGET", { Hero = "r" })
	assert(r.Success and p.AutoSynthTarget == "r" and r.AutoSynthTarget == "r", tostring(r.Message))
	now += 5
	assert(not service:Request("m", "AUTO_TARGET", { Hero = "nope" }).Success and p.AutoSynthTarget == "r")
	now += 5
	assert(not service:Request("m", "AUTO_TARGET", { Hero = 5 }).Success)
	now += 5
	r = service:Request("m", "AUTO_TARGET", {})
	assert(r.Success and p.AutoSynthTarget == nil)
	assert(service:State(p).AutoSynthTarget == nil)
end)

test("AutoFeed is free and applies the synthesis EXP", function()
	local p = profile()
	PitService.EnsureDefaults(p)
	local service = PitService.new({ GetProfile = function() return p end, GenerateToken = function() return "t" end,
		Clock = function() return 0 end, SyncProfile = function() end })
	local donors = { hero("x", "hero_gide"), hero("y", "hero_aaron") }
	local expected = 0
	for _, d in donors do expected += Math.GetSynthesisXP(d, p.Heroes.r, p.UnlockedResearch).Final end
	local before = Math.AdvanceXP(p.Heroes.r, expected)
	local revision = p.PitRevision
	local applied, after = service:AutoFeed("m", "r", donors)
	assert(applied == expected and after and after.Level == before.Level and after.XP == before.XP)
	assert(p.Heroes.r == after and p.Currencies.Gold == 1000, "free: no Gold spent")
	assert(after.SynthesisHistory.DonorsConsumed == 2 and p.PitRevision == revision + 1)
	assert(select(1, service:AutoFeed("m", "missing", donors)) == 0)
	assert(select(1, service:AutoFeed("m", "r", {})) == 0)
end)

print(string.format("auto-synth: %d passed, %d failed", passed, failed))
assert(failed == 0, "auto-synth spec failed")
