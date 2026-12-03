--!strict
-- ReplicatedStorage/Shared/Util/RewardRules.luau
-- Pure rules for the free rewards (GDD §4.8): daily calendar, weekly chest, playtime tiers, promo
-- codes and the friend boost. No Roblox services, so tests/rewards.spec.luau runs them in the CLI.
-- The server (Core/RewardsService) is the only caller that mutates a profile; the client uses the
-- read-only helpers (View, Describe, ClaimableCount) to draw the Rewards window.
--
-- State lives at profile.Rewards:
--   Daily    = { Streak, LastClaimDay }           -- UTC day numbers (floor(unix / 86400))
--   Weekly   = { LastClaimWeek }                  -- UTC week numbers, Monday-based
--   Playtime   = { Day, Seconds, Claimed = { bool x tiers } }
--   Codes      = { [CODE] = true }
--   GroupChest = { Claimed = bool }
--   NewMaster  = { Claimed, LastClaimDay }       -- economy Step 12: days of the one-time track claimed (0-7)
--
-- Economy Step 12 options (player EconomyTuning keys, read by the server and passed in as `Options`):
--   NoReset (CalendarNoReset): a missed day keeps the calendar where it was instead of restarting at Day 1.
--   IncomeRewards (IncomeMinuteRewards): the v3 calendar and weekly chest, with Gold as minutes of frontier income.
--   NewMaster (NewMasterTrack): the one-time 7-day New Master track is offered until its 7 days are claimed.
--   GoldPerMinute: the Master's frontier Gold per minute (FrontierIncome), used to show and pay IncomeMinutes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local PotionConfig = require(ReplicatedStorage.Shared.Config.PotionConfig)
local PotionRules = require(ReplicatedStorage.Shared.Util.PotionRules)
local HeroCatalog = require(ReplicatedStorage.Shared.Config.HeroCatalog)

export type Reward = Config.Reward
export type State = {
	Daily: { Streak: number, LastClaimDay: number },
	Weekly: { LastClaimWeek: number },
	Playtime: { Day: number, Seconds: number, Claimed: { boolean } },
	Codes: { [string]: boolean },
	GroupChest: { Claimed: boolean },
	NewMaster: { Claimed: number, LastClaimDay: number },
}
export type Options = { NoReset: boolean?, IncomeRewards: boolean?, NewMaster: boolean?, GoldPerMinute: number? }
export type View = {
	Now: number,
	DayResetsIn: number,
	WeekResetsIn: number,
	Daily: { CanClaim: boolean, Index: number, Streak: number },
	Weekly: { CanClaim: boolean },
	Playtime: { Seconds: number, Claimed: { boolean } },
	GroupChest: { Claimed: boolean },
	NewMaster: { Active: boolean, Claimed: number, CanClaim: boolean, Rewards: { Reward } },
	DailyRewards: { Reward }, -- the calendar in force, IncomeMinutes resolved to Gold
	WeeklyReward: Reward,
	NoReset: boolean,
}

local DAY = 86400
local WEEK = 7 * DAY
-- 1 January 1970 was a Thursday; shifting by three days puts the week boundary on Monday.
local WEEK_SHIFT = 3 * DAY

local RewardRules = {}

local function int(value: any, min: number, max: number): number
	if type(value) ~= "number" or value ~= value then return min end
	return math.clamp(math.floor(value), min, max)
end

function RewardRules.DayOf(now: number): number
	return math.floor(now / DAY)
end

function RewardRules.WeekOf(now: number): number
	return math.floor((now + WEEK_SHIFT) / WEEK)
end

function RewardRules.NewState(): State
	return {
		Daily = { Streak = 0, LastClaimDay = 0 },
		Weekly = { LastClaimWeek = 0 },
		Playtime = { Day = 0, Seconds = 0, Claimed = {} },
		Codes = {},
		GroupChest = { Claimed = false },
		NewMaster = { Claimed = 0, LastClaimDay = 0 },
	}
end

-- Creates or repairs profile.Rewards. Old saves have no table; a damaged one is rebuilt field by
-- field so a bad value can never grant a reward twice or raise an error mid-claim.
function RewardRules.EnsureState(profile: any): State
	local raw = profile.Rewards
	if type(raw) ~= "table" then
		raw = {}
		profile.Rewards = raw
	end
	local daily = if type(raw.Daily) == "table" then raw.Daily else {}
	raw.Daily = daily
	daily.Streak = int(daily.Streak, 0, 1e6)
	daily.LastClaimDay = int(daily.LastClaimDay, 0, 1e7)

	local weekly = if type(raw.Weekly) == "table" then raw.Weekly else {}
	raw.Weekly = weekly
	weekly.LastClaimWeek = int(weekly.LastClaimWeek, 0, 1e7)

	local playtime = if type(raw.Playtime) == "table" then raw.Playtime else {}
	raw.Playtime = playtime
	playtime.Day = int(playtime.Day, 0, 1e7)
	playtime.Seconds = int(playtime.Seconds, 0, DAY)
	local claimed = {}
	local saved = if type(playtime.Claimed) == "table" then playtime.Claimed else {}
	for i = 1, #Config.Playtime do claimed[i] = saved[i] == true end
	playtime.Claimed = claimed

	local codes = {}
	if type(raw.Codes) == "table" then
		for code, used in raw.Codes do
			if type(code) == "string" and used == true then codes[code] = true end
		end
	end
	raw.Codes = codes

	local groupChest = if type(raw.GroupChest) == "table" then raw.GroupChest else {}
	raw.GroupChest = groupChest
	groupChest.Claimed = groupChest.Claimed == true

	local newMaster = if type(raw.NewMaster) == "table" then raw.NewMaster else {}
	raw.NewMaster = newMaster
	newMaster.Claimed = int(newMaster.Claimed, 0, #Config.NewMasterTrack)
	newMaster.LastClaimDay = int(newMaster.LastClaimDay, 0, 1e7)

	return raw
end

-- Resets playtime progress (on UTC day rollover or when leaving/rejoining a server).
function RewardRules.ResetPlaytime(state: State, now: number?)
	state.Playtime.Day = if now then RewardRules.DayOf(now) else 0
	state.Playtime.Seconds = 0
	for i = 1, #Config.Playtime do state.Playtime.Claimed[i] = false end
end

-- Starts a new playtime day when the UTC day has changed. Returns true when it reset.
function RewardRules.Touch(state: State, now: number): boolean
	local day = RewardRules.DayOf(now)
	if state.Playtime.Day == day then return false end
	RewardRules.ResetPlaytime(state, now)
	return true
end

function RewardRules.AddPlaytime(state: State, now: number, seconds: number)
	RewardRules.Touch(state, now)
	if seconds ~= seconds or seconds <= 0 then return end
	-- Nothing unlocks past the last tier, so the counter stops there.
	local cap = Config.Playtime[#Config.Playtime].Minutes * 60
	state.Playtime.Seconds = math.min(cap, state.Playtime.Seconds + seconds)
end

-- The calendar and weekly chest in force (economy Step 12: IncomeRewards picks the v3 tables).
function RewardRules.DailyTable(opts: Options?): { Reward }
	return if opts and opts.IncomeRewards then Config.DailyV3 else Config.Daily
end

function RewardRules.WeeklyReward(opts: Options?): Reward
	return if opts and opts.IncomeRewards then Config.WeeklyV3 else Config.Weekly
end

-- Rounds Gold to three significant figures, like FrontierIncome.Round.
local function round3(value: number): number
	if value < 1000 then return math.round(value) end
	local step = 10 ^ (math.floor(math.log10(value)) - 2)
	return math.round(value / step) * step
end

-- A copy of `reward` with IncomeMinutes paid as Gold at `goldPerMinute` (economy Step 12). A reward without
-- IncomeMinutes comes back unchanged (the same table).
function RewardRules.Resolve(reward: Reward, goldPerMinute: number?): Reward
	local minutes = reward.IncomeMinutes
	if not minutes or minutes <= 0 then return reward end
	local copy = table.clone(reward) :: Reward
	copy.IncomeMinutes = nil
	local rate = if type(goldPerMinute) == "number" and goldPerMinute == goldPerMinute and goldPerMinute > 0 then goldPerMinute else 0
	local gold = round3(minutes * rate)
	if gold > 0 then copy.Gold = (copy.Gold or 0) + gold end
	return copy
end

-- Which calendar entry a claim made at `now` pays, and the streak it would set. With NoReset (economy Step 12) a
-- missed day keeps the progress: the next claim is the next entry.
local function nextDaily(state: State, now: number, opts: Options?): (boolean, number, number)
	local length = #RewardRules.DailyTable(opts)
	local day = RewardRules.DayOf(now)
	local last = state.Daily.LastClaimDay
	if day <= last then
		-- Already claimed today: show the entry that was just paid.
		local streak = math.max(1, state.Daily.Streak)
		return false, (streak - 1) % length + 1, streak
	end
	local keep = day == last + 1 or (opts ~= nil and opts.NoReset == true)
	local streak = if keep then state.Daily.Streak + 1 else 1
	return true, (streak - 1) % length + 1, streak
end

-- The reward is returned as configured: the caller resolves IncomeMinutes (RewardRules.Resolve) before granting it.
function RewardRules.ClaimDaily(state: State, now: number, opts: Options?): (Reward?, string?)
	local canClaim, index, streak = nextDaily(state, now, opts)
	if not canClaim then return nil, "Already claimed today." end
	state.Daily.Streak = streak
	state.Daily.LastClaimDay = RewardRules.DayOf(now)
	return RewardRules.DailyTable(opts)[index], nil
end

function RewardRules.ClaimWeekly(state: State, now: number, opts: Options?): (Reward?, string?)
	local week = RewardRules.WeekOf(now)
	if week <= state.Weekly.LastClaimWeek then return nil, "Already claimed this week." end
	state.Weekly.LastClaimWeek = week
	return RewardRules.WeeklyReward(opts), nil
end

-- The New Master track (economy Step 12): one claim per UTC day, never resets, ends after the last day.
local function newMasterReady(state: State, now: number): boolean
	return state.NewMaster.Claimed < #Config.NewMasterTrack and RewardRules.DayOf(now) > state.NewMaster.LastClaimDay
end

function RewardRules.ClaimNewMaster(state: State, now: number, opts: Options?): (Reward?, string?)
	if not (opts and opts.NewMaster) then return nil, "The New Master track is not available." end
	if state.NewMaster.Claimed >= #Config.NewMasterTrack then return nil, "You finished the New Master track." end
	if not newMasterReady(state, now) then return nil, "Come back tomorrow for the next day." end
	state.NewMaster.Claimed += 1
	state.NewMaster.LastClaimDay = RewardRules.DayOf(now)
	return Config.NewMasterTrack[state.NewMaster.Claimed], nil
end

function RewardRules.ClaimPlaytime(state: State, now: number, index: any): (Reward?, string?, number?)
	RewardRules.Touch(state, now)
	if type(index) ~= "number" or index ~= index or index % 1 ~= 0 then return nil, "Unknown reward.", nil end
	local tier = Config.Playtime[index]
	if not tier then return nil, "Unknown reward.", nil end
	if state.Playtime.Claimed[index] then return nil, "Already claimed today.", nil end
	if state.Playtime.Seconds < tier.Minutes * 60 then return nil, "Keep playing to unlock this reward.", nil end
	local claimed: { Reward } = {}
	for i, entry in Config.Playtime do
		if not state.Playtime.Claimed[i] and state.Playtime.Seconds >= entry.Minutes * 60 then
			state.Playtime.Claimed[i] = true
			table.insert(claimed, entry.Reward)
		end
	end
	local reward = if #claimed == 1 then claimed[1] else RewardRules.Merge(claimed)
	return reward, nil, #claimed
end

-- Uppercase letters and digits only; nil when the input cannot be a code.
function RewardRules.NormalizeCode(raw: any): string?
	if type(raw) ~= "string" or #raw > Config.MaxCodeLength * 2 then return nil end
	local code = string.upper((string.gsub(raw, "[%s%-_]", "")))
	if code == "" or #code > Config.MaxCodeLength or string.find(code, "[^A-Z0-9]") then return nil end
	return code
end

-- `codes` is the server's list (Core/RewardCodes). An unknown code and a malformed one give the
-- same answer, so replies never reveal which strings are close to a real code.
function RewardRules.RedeemCode(state: State, now: number, raw: any, codes: { [string]: any }): (Reward?, string?, string?)
	local code = RewardRules.NormalizeCode(raw)
	local entry = code and codes[code]
	if not code or type(entry) ~= "table" then return nil, "That code isn't valid.", nil end
	if state.Codes[code] then return nil, "You already redeemed that code.", nil end
	if type(entry.Expires) == "number" and now >= entry.Expires then return nil, "That code has expired.", nil end
	state.Codes[code] = true
	return entry.Reward, nil, code
end

function RewardRules.ClaimGroupChest(state: State, inGroup: boolean): (Reward?, string?)
	if state.GroupChest.Claimed then return nil, "You already claimed the Group Chest." end
	if not inGroup then return nil, "Join our Roblox Group to unlock the Group Chest!" end
	state.GroupChest.Claimed = true
	return Config.GroupChest, nil
end

-- Adds a reward to the profile's balances. Heroes are not granted here: creating a hero needs the server
-- (DataManager.CreateHeroFromSeed), so the caller grants reward.Heroes itself (BattlePassService).
function RewardRules.Grant(profile: any, reward: Reward)
	profile.Currencies = profile.Currencies or {}
	if reward.Gold then profile.Currencies.Gold = (profile.Currencies.Gold or 0) + reward.Gold end
	if reward.Gems then profile.Currencies.Gems = (profile.Currencies.Gems or 0) + reward.Gems end
	if reward.PromotionStones then
		profile.PitMaterials = profile.PitMaterials or {}
		profile.PitMaterials.PromotionStone = (profile.PitMaterials.PromotionStone or 0) + reward.PromotionStones
	end
	if reward.Potions then
		for id, amount in reward.Potions do PotionRules.Add(profile, id, amount) end
	end
end

-- Adds several rewards into one (Battle Pass "claim all" and season rollover). Returns a new table.
function RewardRules.Merge(rewards: { Reward }): Reward
	local total: Reward = {}
	for _, reward in rewards do
		if reward.Gold then total.Gold = (total.Gold or 0) + reward.Gold end
		if reward.Gems then total.Gems = (total.Gems or 0) + reward.Gems end
		if reward.PromotionStones then total.PromotionStones = (total.PromotionStones or 0) + reward.PromotionStones end
		if reward.IncomeMinutes then total.IncomeMinutes = (total.IncomeMinutes or 0) + reward.IncomeMinutes end
		if reward.Potions then
			local potions = total.Potions or {}
			total.Potions = potions
			for id, amount in reward.Potions do potions[id] = (potions[id] or 0) + amount end
		end
		if reward.Heroes then
			local heroes = total.Heroes or {}
			total.Heroes = heroes
			for _, id in reward.Heroes do table.insert(heroes, id) end
		end
	end
	return total
end

-- How many heroes a reward adds to the roster.
function RewardRules.HeroCount(reward: Reward): number
	return if reward.Heroes then #reward.Heroes else 0
end

local function grouped(n: number): string
	local s = tostring(math.floor(n))
	while true do
		local replaced, count = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
		s = replaced
		if count == 0 then break end
	end
	return s
end

-- "+500 Gold · +20 Gems". `plus` false drops the signs (for reward cards).
function RewardRules.Describe(reward: Reward, plus: boolean?): string
	local sign = if plus == false then "" else "+"
	local parts = {}
	-- A hero leads: it is the headline of any reward that has one ("Halcyon · Mythical hero").
	for _, id in reward.Heroes or {} do
		local seed = HeroCatalog.Seeds[id]
		if seed then
			table.insert(parts, string.format("%s · %s hero", seed.DisplayName, HeroCatalog.RarityName(seed.Rarity)))
		end
	end
	if reward.Gems then table.insert(parts, string.format("%s%s Gems", sign, grouped(reward.Gems))) end
	if reward.Gold then table.insert(parts, string.format("%s%s Gold", sign, grouped(reward.Gold))) end
	-- Unresolved income minutes (no frontier rate known yet).
	if reward.IncomeMinutes then table.insert(parts, string.format("%s%d min of Gold income", sign, reward.IncomeMinutes)) end
	if reward.PromotionStones then
		table.insert(parts, string.format("%s%d Promotion Stone%s", sign, reward.PromotionStones, if reward.PromotionStones == 1 then "" else "s"))
	end
	if reward.Potions then
		-- PotionConfig.Order keeps the text stable (dictionary order is not).
		for _, id in PotionConfig.Order do
			local amount = reward.Potions[id]
			if amount and amount > 0 then
				table.insert(parts, string.format("%s%d %s%s", sign, amount, PotionConfig.Potions[id].Name, if amount == 1 then "" else "s"))
			end
		end
	end
	return table.concat(parts, " · ")
end

-- Gold multiplier for `friends` Roblox friends in the same server.
function RewardRules.FriendBoost(friends: number): number
	if friends ~= friends then return 1 end
	local counted = math.clamp(math.floor(friends), 0, Config.FriendBoost.MaxFriends)
	return 1 + counted * Config.FriendBoost.PerFriend
end

-- What the client needs to draw the window. Does not mutate `state`.
function RewardRules.View(state: State, now: number, opts: Options?): View
	local canDaily, index, streak = nextDaily(state, now, opts)
	local rate = opts and opts.GoldPerMinute
	local dailyRewards = {}
	for i, reward in RewardRules.DailyTable(opts) do dailyRewards[i] = RewardRules.Resolve(reward, rate) end
	local newMasterActive = opts ~= nil and opts.NewMaster == true and state.NewMaster.Claimed < #Config.NewMasterTrack
	local today = state.Playtime.Day == RewardRules.DayOf(now)
	local claimed = {}
	for i = 1, #Config.Playtime do claimed[i] = today and state.Playtime.Claimed[i] == true end
	return {
		Now = now,
		DayResetsIn = DAY - now % DAY,
		WeekResetsIn = WEEK - (now + WEEK_SHIFT) % WEEK,
		Daily = { CanClaim = canDaily, Index = index, Streak = if canDaily then streak - 1 else streak },
		Weekly = { CanClaim = RewardRules.WeekOf(now) > state.Weekly.LastClaimWeek },
		Playtime = { Seconds = if today then state.Playtime.Seconds else 0, Claimed = claimed },
		GroupChest = { Claimed = state.GroupChest.Claimed },
		NewMaster = { Active = newMasterActive, Claimed = state.NewMaster.Claimed,
			CanClaim = newMasterActive and newMasterReady(state, now), Rewards = Config.NewMasterTrack },
		DailyRewards = dailyRewards,
		WeeklyReward = RewardRules.Resolve(RewardRules.WeeklyReward(opts), rate),
		NoReset = opts ~= nil and opts.NoReset == true,
	}
end

-- Rewards ready to claim in a view; `extraSeconds` is playtime the client has counted since the view.
function RewardRules.ClaimableCount(view: View, extraSeconds: number?): number
	local count = 0
	if view.Daily.CanClaim then count += 1 end
	if view.Weekly.CanClaim then count += 1 end
	if view.NewMaster and view.NewMaster.CanClaim then count += 1 end
	local seconds = view.Playtime.Seconds + (extraSeconds or 0)
	for i, tier in Config.Playtime do
		if not view.Playtime.Claimed[i] and seconds >= tier.Minutes * 60 then count += 1 end
	end
	return count
end

-- "2d 4h", "3h 12m", "4m 09s".
function RewardRules.FormatDuration(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s >= DAY then return string.format("%dd %dh", s // DAY, s % DAY // 3600) end
	if s >= 3600 then return string.format("%dh %02dm", s // 3600, s % 3600 // 60) end
	return string.format("%dm %02ds", s // 60, s % 60)
end

return RewardRules
