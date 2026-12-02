--!strict
-- tests/pass-v3.spec.luau
-- Economy Step 13 (E6, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §16): the quest-weighted Battle Pass behind the
-- global EconomyTuning key PassV3. 2,500 XP levels, kill XP 1/4/15 and relics 8 soft-capped at 750 combat XP a day,
-- quests 1,200 a day and 6,000 a week, a Bonus Chest every 2,000 XP past Lv.30, and the model's v3 reward rows.
-- With the key off every value is today's.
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
	assert(not Rules.V3() and Rules.XpPerLevel() == 1000 and Rules.MaxXp() == 30000)
	assert(Rules.XpFor("KillRegular") == 5 and Rules.XpFor("FirstClear") == 100 and Rules.XpFor("Nope") == nil)
	assert(not Rules.IsCombatSource("KillRegular"))
	assert(Rules.Rows("Free") == Config.Free and Rules.Rows("Premium") == Config.Premium)
	assert(Rules.QuestXp(Config.DailyQuests[1]) == Config.DailyQuests[1].Xp)
end)

test("PassV3 values match the model's proposed preset", function()
	Tuning.Override("PassV3", true)
	assert(Rules.XpPerLevel() == 2500 and Rules.MaxXp() == 75000 and Rules.LevelOf(5000) == 2)
	for source, xp in { KillRegular = 1, KillElite = 4, KillAlpha = 15, RelicBanked = 8, FirstClear = 150 } do
		assert(Rules.XpFor(source) == xp, source)
	end
	assert(Rules.IsCombatSource("KillAlpha") and Rules.IsCombatSource("RelicBanked") and not Rules.IsCombatSource("FloorBoss"))
	local daily, weekly = 0, 0
	for _, quest in Config.DailyQuests do daily += Rules.QuestXp(quest) end
	for _, quest in Config.WeeklyQuests do weekly += Rules.QuestXp(quest) end
	assert(daily == 1200 and weekly == 6000, string.format("quests %d/%d", daily, weekly))
	local free, premium = totals(Rules.Rows("Free")), totals(Rules.Rows("Premium"))
	assert(#Rules.Rows("Free") == 30 and #Rules.Rows("Premium") == 30)
	assert(free.Gems == 2700 and free.PromotionStones == 28 and free.IncomeMinutes == 180 and free.Gold == 0 and free.XpPotion == 2,
		string.format("free %d/%d/%d/%d", free.Gems, free.PromotionStones, free.IncomeMinutes, free.XpPotion))
	assert(premium.Gems == 9000 and premium.PromotionStones == 65 and premium.IncomeMinutes == 420 and premium.Gold == 0
		and premium.XpPotion == 8, string.format("premium %d/%d/%d/%d", premium.Gems, premium.PromotionStones, premium.IncomeMinutes, premium.XpPotion))
end)

test("Combat XP soft-caps at 750 a UTC day, 20% after, fractions add up, a new day resets", function()
	Tuning.Override("PassV3", true)
	local state = Rules.NewState(T0)
	assert(Rules.CapCombatXp(state, 700, T0) == 700)
	assert(Rules.CapCombatXp(state, 100, T0) == 50 + 10, "50 under the cap, 50 at 20%")
	local paid = 0
	for _ = 1, 10 do paid += Rules.CapCombatXp(state, 1, T0) end
	assert(paid == 2, "ten 1-XP kills past the cap pay 2, got " .. paid)
	assert(Rules.CapCombatXp(state, 0, T0) == 0 and Rules.CapCombatXp(state, 0 / 0, T0) == 0)
	assert(Rules.CapCombatXp(state, 40, T0 + 86400) == 40 and state.CombatXp == 40)
end)

test("Bonus Chests: XP past Lv.30 banks chests every 2,000; live drops it", function()
	local live = Rules.NewState(T0)
	Rules.AddXp(live, 40000)
	assert(live.Xp == 30000 and live.ChestXp == 0 and Rules.ChestsReady(live) == 0)

	Tuning.Override("PassV3", true)
	local state = Rules.NewState(T0)
	assert(Rules.AddXp(state, 74000) == 29)
	Rules.AddXp(state, 5500)
	assert(state.Xp == 75000 and state.ChestXp == 4500 and Rules.ChestsReady(state) == 2)
	local into, needed = Rules.ChestProgress(state)
	assert(into == 500 and needed == 2000)
	assert(Rules.ClaimableCount(state) == 2 + 30, "two chests and the free row")
	local rewards = Rules.ClaimAll(state)
	local chests = 0
	for _, reward in rewards do if reward == Config.V3.Chest then chests += 1 end end
	assert(chests == 2 and #rewards == 32 and state.ChestXp == 500 and #Rules.ClaimChests(state) == 0)
end)

test("Rollover pays ready chests and clears ChestXp", function()
	Tuning.Override("PassV3", true)
	local state = Rules.NewState(T0)
	Rules.AddXp(state, 75000 + 2100)
	state.Free = 0xFFFFFFFF -- everything on the track already claimed
	state.Free = bit32.band(state.Free, bit32.lshift(1, 30) - 1)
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
