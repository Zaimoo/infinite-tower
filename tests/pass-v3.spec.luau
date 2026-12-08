--!strict
-- tests/pass-v3.spec.luau
-- Economy Step 13 (E6, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §16): the quest-weighted Battle Pass behind the
-- global EconomyTuning key PassV3. 1,500 XP levels (75,000 for Lv.50), first clears 150, quests 1,200 a day and 6,000 a
-- week, a Bonus Chest every 2,000 XP past Lv.50, and the v3 free row (the Premium row stays the live one). Kill XP and
-- the 750-a-day combat soft cap are the same as the live pass's.
-- With the key off every value is the live pass's.
local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local Config = require(nodes["ReplicatedStorage.Shared.Config.BattlePassConfig"])
local Rules = require(nodes["ReplicatedStorage.Shared.Util.BattlePassRules"])
local Migrations = require(nodes["ServerScriptService.Core.ProfileMigrations"])

local T0 = Config.Epoch + 3 * 86400 + 3600
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	Tuning.Override("PassV3", nil)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

local function totals(rows): { [string]: number }
	local sum = { Gems = 0, PromotionStones = 0, IncomeMinutes = 0, Gold = 0, XpPotion = 0 }
	for _, reward in rows do
		for _, key in { "Gems", "PromotionStones", "IncomeMinutes", "Gold" } do sum[key] += reward[key] or 0 end
		sum.XpPotion += reward.Potions and reward.Potions.XpPotion or 0
	end
	return sum
end

test("PassV3 is a global key, off by default; off reads the live pass", function()
	local spec = Tuning.Keys.PassV3
	assert(spec and spec.Scope == "Global" and spec.Step == 13 and Tuning.Default("PassV3") == false)
	assert(not Rules.V3() and Rules.XpPerLevel() == 1500 and Rules.MaxXp() == 75000)
	assert(Rules.XpFor("KillRegular") == 1 and Rules.XpFor("FirstClear") == 100 and Rules.XpFor("Nope") == nil)
	assert(Rules.IsCombatSource("KillRegular") and not Rules.IsCombatSource("FirstClear"), "the live pass soft-caps kills too")
	assert(Rules.Rows("Free") == Config.Free and Rules.Rows("Premium") == Config.Premium)
	assert(Rules.QuestXp(Config.DailyQuests[1]) == Config.DailyQuests[1].Xp)
end)

test("PassV3 values match the model's proposed preset", function()
	Tuning.Override("PassV3", true)
	assert(Rules.XpPerLevel() == 1500 and Rules.MaxXp() == 75000 and Rules.LevelOf(3000) == 2)
	for source, xp in { KillRegular = 1, KillElite = 4, KillAlpha = 15, RelicBanked = 8, FirstClear = 150 } do
		assert(Rules.XpFor(source) == xp, source)
	end
	assert(Rules.IsCombatSource("KillAlpha") and Rules.IsCombatSource("RelicBanked") and not Rules.IsCombatSource("FloorBoss"))
	local daily, weekly = 0, 0
	for _, quest in Config.DailyQuests do daily += Rules.QuestXp(quest) end
	for _, quest in Config.WeeklyQuests do weekly += Rules.QuestXp(quest) end
	assert(daily == 1200 and weekly == 6000, string.format("quests %d/%d", daily, weekly))
	local free = totals(Rules.Rows("Free"))
	assert(#Rules.Rows("Free") == 50)
	assert(free.Gems == 3910 and free.PromotionStones == 45 and free.IncomeMinutes == 310 and free.Gold == 0 and free.XpPotion == 4,
		string.format("free %d/%d/%d/%d", free.Gems, free.PromotionStones, free.IncomeMinutes, free.XpPotion))
	assert(Rules.Rows("Premium") == Config.Premium and (Config.V3 :: any).Premium == nil, "the paid row is not changed by PassV3")
end)

test("Combat XP soft-caps at 750 a UTC day, 20% after, fractions add up, a new day resets", function()
	local state = Rules.NewState(T0)
	assert(Rules.CapCombatXp(state, 700, T0) == 700)
	assert(Rules.CapCombatXp(state, 100, T0) == 50 + 10, "50 under the cap, 50 at 20%")
	local paid = 0
	for _ = 1, 10 do paid += Rules.CapCombatXp(state, 1, T0) end
	assert(paid == 2, "ten 1-XP kills past the cap pay 2, got " .. paid)
	assert(Rules.CapCombatXp(state, 0, T0) == 0 and Rules.CapCombatXp(state, 0 / 0, T0) == 0)
	assert(Rules.CapCombatXp(state, 40, T0 + 86400) == 40 and state.CombatXp == 40)
end)

test("Bonus Chests: XP past Lv.50 banks chests every 2,000; live drops it", function()
	local live = Rules.NewState(T0)
	Rules.AddXp(live, 90000)
	assert(live.Xp == 75000 and live.ChestXp == 0 and Rules.ChestsReady(live) == 0)

	Tuning.Override("PassV3", true)
	local state = Rules.NewState(T0)
	assert(Rules.AddXp(state, 74000) == 49)
	Rules.AddXp(state, 5500)
	assert(state.Xp == 75000 and state.ChestXp == 4500 and Rules.ChestsReady(state) == 2)
	local into, needed = Rules.ChestProgress(state)
	assert(into == 500 and needed == 2000)
	assert(Rules.ClaimableCount(state) == 2 + 50, "two chests and the free row")
	local rewards = Rules.ClaimAll(state)
	local chests = 0
	for _, reward in rewards do if reward == Config.V3.Chest then chests += 1 end end
	assert(chests == 2 and #rewards == 52 and state.ChestXp == 500 and #Rules.ClaimChests(state) == 0)
end)

test("Rollover pays ready chests and clears ChestXp", function()
	Tuning.Override("PassV3", true)
	local state = Rules.NewState(T0)
	Rules.AddXp(state, 75000 + 2100)
	state.Free = 2 ^ Config.MaxLevel - 1 -- everything on the track already claimed
	local owed = Rules.Rollover(state, T0 + Config.SeasonDays * 86400)
	assert(owed and #owed == 1 and owed[1] == Config.V3.Chest, "one chest owed")
	assert(state.ChestXp == 0 and state.Xp == 0)
end)

test("Old saves gain the v16 fields; damaged values are repaired", function()
	assert(Migrations.CurrentSchema >= 16)
	local profile: any = { SchemaVersion = 15, BattlePass = { Season = 1, Xp = 500, Premium = false, Free = 0, Paid = 0 } }
	Migrations.ToV16(profile)
	local pass = profile.BattlePass
	assert(profile.SchemaVersion == 16 and pass.ChestXp == 0 and pass.CombatXp == 0 and type(pass.CombatDay) == "number")
	pass.ChestXp, pass.CombatXp = 0 / 0, -5
	Rules.EnsureState(profile, T0)
	assert(pass.ChestXp == 0 and pass.CombatXp == 0)
end)

print(string.format("pass-v3: %d passed, %d failed", passed, failed))
assert(failed == 0, "pass-v3 spec failed")
