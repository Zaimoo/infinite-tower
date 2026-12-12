--!strict
-- tests/rewards.spec.luau
-- Free rewards (GDD §4.8): daily calendar, weekly chest, playtime tiers, promo codes and the
-- friend boost (RewardRules + RewardsConfig + the server's RewardCodes).

local Config = require(nodes["ReplicatedStorage.Shared.Config.RewardsConfig"])
local Rules = require(nodes["ReplicatedStorage.Shared.Util.RewardRules"])
local Codes = require(nodes["ServerScriptService.Core.RewardCodes"])
local CodeRules = require(nodes["ServerScriptService.Core.RewardCodeRules"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local DAY = 86400
-- Monday 5 January 2026, 00:00 UTC.
local MONDAY = 1767571200

test("rewards: the calendar has 7 days and playtime has at most 7 tiers within one hour", function()
	assert(#Config.Daily == 7, "7 daily entries")
	assert(#Config.Playtime <= 7, "at most 7 playtime tiers")
	assert(Config.Playtime[#Config.Playtime].Minutes <= 60, "last tier within 60 minutes")
	assert(MONDAY % DAY == 0 and Rules.WeekOf(MONDAY) == Rules.WeekOf(MONDAY - 1) + 1, "weeks start on Monday 00:00 UTC")
	assert(Rules.WeekOf(MONDAY + 7 * DAY - 1) == Rules.WeekOf(MONDAY), "Sunday night is the same week")
end)

test("rewards: daily claims once per UTC day, walks the calendar and loops", function()
	local state = Rules.NewState()
	for i = 1, 8 do
		local now = MONDAY + (i - 1) * DAY + 3600
		local view = Rules.View(state, now)
		assert(view.Daily.CanClaim and view.Daily.Index == (i - 1) % 7 + 1, "day " .. i .. " is offered")
		local reward = Rules.ClaimDaily(state, now)
		assert(reward == Config.Daily[(i - 1) % 7 + 1], "day " .. i .. " pays its entry")
		local again, problem = Rules.ClaimDaily(state, now + 60)
		assert(again == nil and problem ~= nil, "second claim the same day is refused")
		assert(not Rules.View(state, now + 60).Daily.CanClaim, "view shows it claimed")
	end
	assert(state.Daily.Streak == 8, "streak counts every consecutive day")
end)

test("rewards: a missed day restarts the calendar at Day 1", function()
	local state = Rules.NewState()
	Rules.ClaimDaily(state, MONDAY)
	Rules.ClaimDaily(state, MONDAY + DAY)
	local view = Rules.View(state, MONDAY + 3 * DAY)
	assert(view.Daily.CanClaim and view.Daily.Index == 1 and view.Daily.Streak == 0, "streak lost after a gap")
	assert(Rules.ClaimDaily(state, MONDAY + 3 * DAY) == Config.Daily[1] and state.Daily.Streak == 1, "restarts at Day 1")
	-- A clock that moved backwards can never open a second claim.
	assert(Rules.ClaimDaily(state, MONDAY + 2 * DAY) == nil, "earlier day is refused")
end)

test("rewards: the weekly chest pays once per Monday-based week", function()
	local state = Rules.NewState()
	assert(Rules.ClaimWeekly(state, MONDAY + 2 * DAY) == Config.Weekly, "first claim")
	assert(Rules.ClaimWeekly(state, MONDAY + 6 * DAY + DAY - 1) == nil, "same week refused")
	local view = Rules.View(state, MONDAY + 6 * DAY)
	assert(not view.Weekly.CanClaim and view.WeekResetsIn == DAY, "one day until the reset")
	assert(Rules.ClaimWeekly(state, MONDAY + 7 * DAY) == Config.Weekly, "next Monday pays again")
end)

test("rewards: playtime tiers unlock by time played, pay once and reset daily", function()
	local state = Rules.NewState()
	local now = MONDAY + 100
	Rules.AddPlaytime(state, now, 299)
	local early, problem = Rules.ClaimPlaytime(state, now, 1)
	assert(early == nil and problem ~= nil, "5 minute tier is locked at 4:59")
	Rules.AddPlaytime(state, now, 1)
	local first, _, firstCount = Rules.ClaimPlaytime(state, now, 1)
	assert(first == Config.Playtime[1].Reward and firstCount == 1, "unlocks at 5:00")
	assert(Rules.ClaimPlaytime(state, now, 1) == nil, "pays once")
	for _, bad in { 0, 8, 1.5, -1, 0 / 0, "1", {} } do
		assert(Rules.ClaimPlaytime(state, now, bad :: any) == nil, "bad index is refused")
	end
	Rules.AddPlaytime(state, now, 10 * 3600)
	assert(state.Playtime.Seconds == 3600, "counter stops at the last tier")
	assert(Rules.ClaimableCount(Rules.View(state, now)) == #Config.Playtime - 1 + 2, "six tiers plus daily and weekly are ready")
	local batch, _, batchCount = Rules.ClaimPlaytime(state, now, 2)
	assert(batch ~= nil and batchCount == #Config.Playtime - 1, "claiming one unlocked tier claims all remaining unlocked tiers")
	local expectedRest = {}
	for i = 2, #Config.Playtime do table.insert(expectedRest, Config.Playtime[i].Reward) end
	local mergedRest = Rules.Merge(expectedRest)
	assert((batch :: any).Gold == mergedRest.Gold and (batch :: any).Gems == mergedRest.Gems and (batch :: any).PromotionStones == mergedRest.PromotionStones, "merged payout matches remaining tiers")
	assert(Rules.ClaimableCount(Rules.View(state, now)) == 2, "no playtime tiers remain ready after batch claim")
	for i = 1, #Config.Playtime do
		assert(state.Playtime.Claimed[i] == true, "tier " .. i .. " marked claimed")
		assert(Rules.ClaimPlaytime(state, now, i) == nil, "tier " .. i .. " cannot pay again")
	end
	-- Next UTC day: time and claims start over.
	local tomorrow = now + DAY
	assert(Rules.View(state, tomorrow).Playtime.Seconds == 0, "view shows a fresh day before the first tick")
	Rules.AddPlaytime(state, tomorrow, 300)
	assert(state.Playtime.Seconds == 300 and Rules.ClaimPlaytime(state, tomorrow, 1), "tier 1 pays again the next day")
end)

test("rewards: claiming one playtime tier auto-claims all other unlocked, unclaimed tiers", function()
	local now = MONDAY + 200

	-- 20 minutes played, click 5 min (tier 1) -> claims tiers 1..4 (5, 10, 15, 20 min).
	local fromFirst = Rules.NewState()
	Rules.AddPlaytime(fromFirst, now, 20 * 60)
	local r1, err1, c1 = Rules.ClaimPlaytime(fromFirst, now, 1)
	assert(r1 ~= nil and err1 == nil and c1 == 4, "claiming tier 1 at 20 min claims 4 tiers")
	assert(r1.Gold == 3500 and r1.Gems == 65 and r1.PromotionStones == nil, "payout equals 5+10+15+20 min rewards")
	for i = 1, 4 do assert(fromFirst.Playtime.Claimed[i] == true, "tier " .. i .. " claimed") end
	for i = 5, #Config.Playtime do assert(fromFirst.Playtime.Claimed[i] == false, "locked tier " .. i .. " untouched") end
	assert(Rules.ClaimPlaytime(fromFirst, now, 5) == nil, "locked tier still refused")

	-- 20 minutes played, click 15 min (tier 3) -> claims tiers 1..4 (earlier and later unlocked tiers).
	local fromMiddle = Rules.NewState()
	Rules.AddPlaytime(fromMiddle, now, 20 * 60)
	local r3, err3, c3 = Rules.ClaimPlaytime(fromMiddle, now, 3)
	assert(r3 ~= nil and err3 == nil and c3 == 4, "claiming tier 3 at 20 min claims 4 tiers")
	assert(r3.Gold == 3500 and r3.Gems == 65 and r3.PromotionStones == nil, "merged payout matches all 4 tiers")
	for i = 1, 4 do assert(fromMiddle.Playtime.Claimed[i] == true, "tier " .. i .. " claimed") end
	for i = 5, #Config.Playtime do assert(fromMiddle.Playtime.Claimed[i] == false, "locked tier " .. i .. " untouched") end

	-- Tier 1 already claimed earlier; at 20 min clicking tier 3 claims only tiers 2..4 without double-paying tier 1.
	local partial = Rules.NewState()
	Rules.AddPlaytime(partial, now, 5 * 60)
	assert(Rules.ClaimPlaytime(partial, now, 1) == Config.Playtime[1].Reward, "tier 1 claimed at 5 min")
	Rules.AddPlaytime(partial, now, 15 * 60)
	local rp, errp, cp = Rules.ClaimPlaytime(partial, now, 3)
	assert(rp ~= nil and errp == nil and cp == 3, "only the 3 remaining unlocked tiers are claimed")
	assert(rp.Gold == 2500 and rp.Gems == 65 and rp.PromotionStones == nil, "already-claimed tier 1 is not paid again")

	-- Clicking a locked tier refuses cleanly without claiming earlier unlocked tiers.
	local locked = Rules.NewState()
	Rules.AddPlaytime(locked, now, 20 * 60)
	local rl, errl, cl = Rules.ClaimPlaytime(locked, now, 5)
	assert(rl == nil and errl ~= nil and cl == nil, "locked tier refuses")
	for i = 1, #Config.Playtime do assert(locked.Playtime.Claimed[i] == false, "no tiers mutated on locked claim") end
end)

test("rewards: ResetPlaytime clears session time and claims for leave/rejoin resets", function()
	local now = MONDAY + 200
	local state = Rules.NewState()
	Rules.AddPlaytime(state, now, 20 * 60)
	assert(Rules.ClaimPlaytime(state, now, 1) ~= nil, "initial session tiers claimed")
	Rules.ResetPlaytime(state, now + 60)
	assert(state.Playtime.Seconds == 0, "playtime seconds reset to 0")
	assert(state.Playtime.Day == Rules.DayOf(now + 60), "playtime day set to current UTC day")
	for i = 1, #Config.Playtime do
		assert(state.Playtime.Claimed[i] == false, "tier " .. i .. " unclaimed after reset")
	end
	assert(Rules.ClaimPlaytime(state, now + 60, 1) == nil, "tier 1 locked again after reset")
	assert(Rules.ClaimableCount(Rules.View(state, now + 60)) == 2, "only daily and weekly remain claimable")
	Rules.AddPlaytime(state, now + 60, 300)
	assert(Rules.ClaimPlaytime(state, now + 60, 1) == Config.Playtime[1].Reward, "tier 1 can be earned and claimed again same UTC day")
end)

test("rewards: codes are case-insensitive, one use per profile, and can expire", function()
	local codes = { HELLO = { Reward = { Gems = 5 } }, OLD = { Reward = { Gold = 1 }, Expires = MONDAY } }
	local state = Rules.NewState()
	local reward, _, id = Rules.RedeemCode(state, MONDAY, " hel-lo ", codes)
	assert(reward and reward.Gems == 5 and id == "HELLO", "normalised and redeemed")
	local again, problem = Rules.RedeemCode(state, MONDAY, "HELLO", codes)
	assert(again == nil and problem == "You already redeemed that code.", "one use")
	assert(Rules.RedeemCode(state, MONDAY, "OLD", codes) == nil and not state.Codes.OLD, "expired code is not consumed")
	for _, bad in { "", "NOPE", "a b!", string.rep("A", 200), 12, {}, true } do
		assert(Rules.RedeemCode(state, MONDAY, bad :: any, codes) == nil, "invalid input is refused")
	end
	for code, entry in Codes do
		assert(Rules.NormalizeCode(code) == code, "server code " .. code .. " is uppercase letters and digits")
		assert(Rules.Describe(entry.Reward) ~= "", "server code " .. code .. " pays something")
	end
end)

test("rewards: live codes from Creator Hub parse UTC dates exactly", function()
	assert(CodeRules.ParseUtcTime("2026-01-05") == MONDAY, "bare date is 00:00 UTC")
	assert(CodeRules.ParseUtcTime("2026-01-05T18:30") == MONDAY + 18 * 3600 + 30 * 60, "date and time")
	assert(CodeRules.ParseUtcTime(" 2026-01-05 18:30:15Z ") == MONDAY + 18 * 3600 + 30 * 60 + 15, "space, seconds and Z")
	assert(CodeRules.ParseUtcTime("1970-01-01") == 0 and CodeRules.ParseUtcTime("2000-03-01") == 951868800, "epoch and post-leap-day")
	assert(CodeRules.ParseUtcTime("2028-02-29") ~= nil and CodeRules.ParseUtcTime("2026-02-29") == nil, "leap years")
	for _, bad in { "", "2026-1-5", "2026-13-01", "2026-04-31", "2026-01-05T24:00", "2026-01-05T10:60", "2026-01-05T10:00:5", "05/01/2026", "2026-01-05 junk" } do
		assert(CodeRules.ParseUtcTime(bad) == nil, "rejects " .. bad)
	end
end)

test("rewards: live codes are validated entry by entry and overlay the built-ins", function()
	local live, problems = CodeRules.Parse({
		WINTER25 = { Reward = { Gems = 500, Gold = 10000 }, Expires = "2026-01-05" },
		STONES = { Reward = { PromotionStones = 3 }, Expires = MONDAY },
		lower = { Reward = { Gems = 1 } },
		TYPO = { Reward = { Gems = 1 }, Expire = "2026-01-05" },
		HUGE = { Reward = { Gems = 1000001 } },
		FRACTION = { Reward = { Gold = 1.5 } },
		NEGATIVE = { Reward = { Gold = -5 } },
		HEROES = { Reward = { Heroes = 1 } },
		EMPTY = { Reward = {} },
		BADDATE = { Reward = { Gems = 1 }, Expires = "tomorrow" },
		NOTOBJECT = 5,
	})
	assert(live.WINTER25 and live.WINTER25.Reward.Gems == 500 and live.WINTER25.Expires == MONDAY, "valid entry with a date")
	assert(live.STONES and live.STONES.Reward.PromotionStones == 3 and live.STONES.Expires == MONDAY, "valid entry with a Unix time")
	local count = 0
	for _ in live do count += 1 end
	assert(count == 2 and #problems == 9, "every bad entry is skipped with a reason")
	local atCap = CodeRules.Parse({ HANIMBONGTOWERMASTER = { Reward = { Gems = 1000000 } } })
	assert(atCap.HANIMBONGTOWERMASTER and atCap.HANIMBONGTOWERMASTER.Reward.Gems == 1000000, "a code at the Gems cap loads")
	local _, notTable = CodeRules.Parse("WINTER25")
	assert(#notTable == 1, "a non-object value loads nothing")

	local merged = CodeRules.Merge(Codes, { WELCOME = { Reward = { Gems = 1 }, Expires = MONDAY } })
	assert(merged.WELCOME.Expires == MONDAY and Codes.WELCOME.Expires == nil, "live entry retires a built-in without mutating it")
	assert(merged.TOWER == Codes.TOWER, "other built-ins stay")
	local state = Rules.NewState()
	assert(Rules.RedeemCode(state, MONDAY - 1, "winter-25", CodeRules.Merge(Codes, live)) ~= nil, "live code redeems before expiry")
	assert(Rules.RedeemCode(Rules.NewState(), MONDAY, "WINTER25", live) == nil, "and stops at the expiry moment")
end)

test("rewards: grants add to balances and describe themselves", function()
	local profile: any = { Currencies = { Gold = 10, Gems = 1 } }
	Rules.Grant(profile, { Gold = 500, Gems = 20, PromotionStones = 2 })
	assert(profile.Currencies.Gold == 510 and profile.Currencies.Gems == 21 and profile.PitMaterials.PromotionStone == 2, "granted")
	assert(Rules.Describe({ Gold = 10000, Gems = 150, PromotionStones = 1 }) == "+150 Gems · +10,000 Gold · +1 Promotion Stone", "describe")
	assert(Rules.FormatDuration(2 * DAY + 4 * 3600) == "2d 4h" and Rules.FormatDuration(249) == "4m 09s", "durations")
end)

test("rewards: the friend boost is +10% Gold per friend, capped", function()
	assert(Rules.FriendBoost(0) == 1 and Rules.FriendBoost(-3) == 1 and Rules.FriendBoost(0 / 0) == 1, "no friends, no boost")
	assert(math.abs(Rules.FriendBoost(1) - 1.1) < 1e-9 and math.abs(Rules.FriendBoost(2) - 1.2) < 1e-9, "per friend")
	local cap = 1 + Config.FriendBoost.PerFriend * Config.FriendBoost.MaxFriends
	assert(math.abs(Rules.FriendBoost(7) - cap) < 1e-9, "a full server of friends is capped")
end)

test("rewards: damaged or missing saved state is rebuilt without granting anything", function()
	local profile: any = { Rewards = { Daily = "x", Weekly = { LastClaimWeek = 0 / 0 }, Playtime = { Seconds = -50, Claimed = { true, "yes" } }, Codes = { A = true, B = 1, [3] = true }, GroupChest = "bad" } }
	local state = Rules.EnsureState(profile)
	assert(state.Daily.Streak == 0 and state.Weekly.LastClaimWeek == 0 and state.Playtime.Seconds == 0, "numbers repaired")
	assert(state.Playtime.Claimed[1] == true and state.Playtime.Claimed[2] == false and #state.Playtime.Claimed == #Config.Playtime, "claims are booleans")
	assert(state.Codes.A == true and state.Codes.B == nil and state.Codes[3 :: any] == nil, "only redeemed string codes are kept")
	assert(type(state.GroupChest) == "table" and state.GroupChest.Claimed == false, "damaged GroupChest repaired to unclaimed")

	local damagedField: any = { Rewards = { GroupChest = { Claimed = "yes" } } }
	assert(Rules.EnsureState(damagedField).GroupChest.Claimed == false, "non-boolean GroupChest.Claimed repaired to false")
	local claimedSave: any = { Rewards = { GroupChest = { Claimed = true } } }
	assert(Rules.EnsureState(claimedSave).GroupChest.Claimed == true, "valid GroupChest.Claimed preserved")

	local fresh: any = {}
	assert(Rules.EnsureState(fresh) == fresh.Rewards and fresh.Rewards.Daily.LastClaimDay == 0 and fresh.Rewards.GroupChest.Claimed == false, "old saves gain the table")
end)

test("rewards: group chest pays once for group members and refuses non-members or duplicates", function()
	assert(Config.GroupChest.Gold == 50000 and Config.GroupChest.Gems == 2000, "GroupChest config matches 50K Gold + 2K Gems")
	local state = Rules.NewState()
	local initialView = Rules.View(state, MONDAY)
	assert(initialView.GroupChest.Claimed == false, "new state starts unclaimed")
	assert(Rules.ClaimableCount(initialView) == 2, "GroupChest does not alter ClaimableCount")

	local noGroupReward, noGroupErr = Rules.ClaimGroupChest(state, false)
	assert(noGroupReward == nil and noGroupErr ~= nil, "non-members are refused")
	assert(not state.GroupChest.Claimed and not Rules.View(state, MONDAY).GroupChest.Claimed, "failed claim does not mark claimed")

	local reward, err = Rules.ClaimGroupChest(state, true)
	assert(reward == Config.GroupChest and err == nil, "group member receives GroupChest reward")
	assert(reward ~= nil and reward.Gold == 50000 and reward.Gems == 2000, "GroupChest pays 50,000 Gold and 2,000 Gems")
	assert(state.GroupChest.Claimed == true and Rules.View(state, MONDAY).GroupChest.Claimed == true, "view reflects claimed GroupChest")
	assert(Rules.ClaimableCount(Rules.View(state, MONDAY)) == 2, "ClaimableCount stays unchanged after GroupChest claim")

	local dupReward, dupErr = Rules.ClaimGroupChest(state, true)
	assert(dupReward == nil and dupErr ~= nil, "duplicate GroupChest claim is refused")
end)

print(string.format("rewards.spec: %d passed", passed))
