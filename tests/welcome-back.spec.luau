-- tests/welcome-back.spec.luau
-- Economy Step 12 (E5, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §15): the Guard Post's share of frontier income
-- (GuardPostFrontierShare), a calendar that keeps its place after a missed day (CalendarNoReset), the v3 calendar and
-- weekly chest with Gold as income minutes (IncomeMinuteRewards) and the one-time New Master track (NewMasterTrack).
-- Every option off gives today's rewards.
local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local Config = require(nodes["ReplicatedStorage.Shared.Config.RewardsConfig"])
local Rules = require(nodes["ReplicatedStorage.Shared.Util.RewardRules"])
local Frontier = require(nodes["ReplicatedStorage.Shared.Util.FrontierIncome"])
local GuardPost = require(nodes["ReplicatedStorage.Shared.Util.GuardPostIncome"])
local Migrations = require(nodes["ServerScriptService.Core.ProfileMigrations"])

local DAY = 86400
local T0 = 20000 * DAY + 3600
local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

test("Keys are player keys, off by default; the Guard Post share reaches the client", function()
	for _, key in { "GuardPostFrontierShare", "CalendarNoReset", "NewMasterTrack", "IncomeMinuteRewards" } do
		local spec = Tuning.Keys[key]
		assert(spec and spec.Scope == "Player" and spec.Step == 12, key)
	end
	assert(Tuning.Default("GuardPostFrontierShare") == 0 and Tuning.Default("CalendarNoReset") == false)
	assert(table.find(Tuning.ClientKeys, "GuardPostFrontierShare"))
end)

test("Calendar: a missed day restarts at Day 1 live, keeps its place with NoReset", function()
	for _, noReset in { false, true } do
		local state = Rules.NewState()
		local opts = { NoReset = noReset }
		assert(Rules.ClaimDaily(state, T0, opts) == Config.Daily[1])
		assert(Rules.ClaimDaily(state, T0 + DAY, opts) == Config.Daily[2])
		local reward = Rules.ClaimDaily(state, T0 + 4 * DAY, opts) -- two days missed
		assert(reward == (if noReset then Config.Daily[3] else Config.Daily[1]), "noReset=" .. tostring(noReset))
		assert(Rules.View(state, T0 + 5 * DAY, opts).NoReset == noReset)
	end
end)

test("Income rewards: the v3 calendar and weekly chest pay income minutes as Gold", function()
	local state = Rules.NewState()
	local opts = { IncomeRewards = true, GoldPerMinute = 1234 }
	local reward = Rules.ClaimDaily(state, T0, opts)
	assert(reward == Config.DailyV3[1] and reward.IncomeMinutes == 15 and reward.Gems == 60)
	local paid = Rules.Resolve(reward, opts.GoldPerMinute)
	assert(paid.Gold == 18500 and paid.IncomeMinutes == nil and paid.Gems == 60, "15 x 1,234 rounded to 3 figures: " .. tostring(paid.Gold))
	assert(reward.IncomeMinutes == 15, "the config entry is untouched")
	assert(Rules.Resolve(Config.Daily[1], 999) == Config.Daily[1], "no income minutes: unchanged")
	assert(Rules.Resolve(reward, nil).Gold == nil, "no rate known: no Gold")
	local weekly = Rules.ClaimWeekly(state, T0, opts)
	assert(weekly == Config.WeeklyV3 and Rules.Resolve(weekly, 1000).Gold == 90000)
	local view = Rules.View(state, T0, opts)
	assert(view.DailyRewards[3].Gold == Frontier.Round(25 * 1234) and view.WeeklyReward.Gems == 750)
	assert(Rules.View(state, T0).DailyRewards[1] == Config.Daily[1], "off: the live calendar")
	assert(string.find(Rules.Describe(reward), "15 min of Gold income", 1, true))
end)

test("New Master track: 1,800 Gems over 7 days, one claim per UTC day, never resets", function()
	local gems = 0
	for _, reward in Config.NewMasterTrack do gems += reward.Gems or 0 end
	assert(gems == 1800 and #Config.NewMasterTrack == 7)
	local state = Rules.NewState()
	assert(not Rules.ClaimNewMaster(state, T0, nil), "off: not offered")
	assert(not Rules.View(state, T0).NewMaster.Active)
	local opts = { NewMaster = true }
	assert(Rules.View(state, T0, opts).NewMaster.CanClaim and Rules.ClaimableCount(Rules.View(state, T0, opts)) == 3)
	assert(Rules.ClaimNewMaster(state, T0, opts) == Config.NewMasterTrack[1])
	assert(not Rules.ClaimNewMaster(state, T0 + 60, opts), "one claim per day")
	assert(Rules.ClaimNewMaster(state, T0 + 5 * DAY, opts) == Config.NewMasterTrack[2], "missed days keep the place")
	for day = 3, 7 do assert(Rules.ClaimNewMaster(state, T0 + (4 + day) * DAY, opts) == Config.NewMasterTrack[day]) end
	assert(not Rules.ClaimNewMaster(state, T0 + 20 * DAY, opts), "finished")
	assert(not Rules.View(state, T0 + 20 * DAY, opts).NewMaster.Active)
	local damaged: any = { Rewards = { NewMaster = { Claimed = 99, LastClaimDay = "x" } } }
	local repaired = Rules.EnsureState(damaged)
	assert(repaired.NewMaster.Claimed == 7 and repaired.NewMaster.LastClaimDay == 0)
end)

test("Guard Post: the frontier share by level, and the formula when it pays more", function()
	assert(GuardPost.Share(1, 0.10) == 0.10 and math.abs(GuardPost.Share(5, 0.10) - 0.18) < 1e-12)
	assert(GuardPost.Share(3, 0) == 0 and GuardPost.Share(0, 0.10) == 0)
	assert(GuardPost.Rate(123, 3, 0, 20) == 123, "off: the live rate")
	local frontier = Frontier.GoldPerMinute(20)
	local rate = GuardPost.Rate(10, 1, 0.10, 20)
	assert(math.abs(rate - math.round(frontier * 0.10 * 100) / 100) < 1e-9, "the share beats a small formula rate")
	assert(GuardPost.Rate(1e12, 1, 0.10, 20) == 1e12, "the formula wins when it pays more")
end)

test("Schema 15 adds the New Master state to an old save", function()
	assert(Migrations.CurrentSchema >= 15)
	local old: any = { SchemaVersion = 14, Rewards = { Daily = { Streak = 3, LastClaimDay = 5 } } }
	Migrations.ToV15(old)
	assert(old.SchemaVersion == 15 and old.Rewards.NewMaster.Claimed == 0 and old.Rewards.Daily.Streak == 3)
end)

print(string.format("welcome-back: %d passed, %d failed", passed, failed))
assert(failed == 0, "welcome-back spec failed")
