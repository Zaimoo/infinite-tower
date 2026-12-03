--!strict
-- ReplicatedStorage/Shared/Config/RewardsConfig.luau
-- Free rewards (GDD §4.8): the daily login calendar, the weekly chest, playtime rewards and the
-- friend boost. Promo codes are NOT here: clients can read this module, so the code list lives on
-- the server (ServerScriptService/Core/RewardCodes).
--
-- All resets use UTC: days roll over at 00:00 UTC and weeks on Monday 00:00 UTC.

-- `Potions` maps a PotionConfig id to a count (GDD §4.9); every reward source can pay them.
-- `IncomeMinutes` (economy Step 12) pays that many minutes of the Master's frontier Gold income (FrontierIncome), worked
-- out by the server when the reward is claimed (RewardRules.Resolve) and added to Gold.
-- Heroes: hero template ids, one new 1★ hero each (Battle Pass rows). RewardRules.Grant can't create heroes: the
-- server caller grants them (BattlePassService), so only use Heroes where that caller exists.
export type Reward = { Gold: number?, Gems: number?, PromotionStones: number?, Potions: { [string]: number }?, IncomeMinutes: number?, Heroes: { string }? }
export type PlaytimeTier = { Minutes: number, Reward: Reward }

local RewardsConfig = {}

-- Daily login calendar. One claim per UTC day. Claiming on consecutive days walks through the
-- seven entries and then loops; missing a day restarts at Day 1.
RewardsConfig.Daily = table.freeze({
	table.freeze({ Gold = 2000 }),
	table.freeze({ Gems = 50 }),
	table.freeze({ Gold = 5000 }), -- one Forge pull
	table.freeze({ PromotionStones = 2 }),
	table.freeze({ Gems = 100 }), -- one Call of the Rift pull
	table.freeze({ Gold = 10000 }),
	table.freeze({ Gems = 300, PromotionStones = 3 }), -- three Call of the Rift pulls
} :: { Reward })

-- Weekly chest. One claim per UTC week (Monday to Sunday).
RewardsConfig.Weekly = table.freeze({ Gold = 30000, Gems = 500, PromotionStones = 5 } :: Reward)

-- Economy Step 12 (EconomyTuning IncomeMinuteRewards, player key): the v3 calendar and weekly chest from the econ model's
-- `proposed` preset. Gold is paid as minutes of frontier income, so it keeps its weight as the Master climbs, and the
-- Gems follow the re-anchored Gem economy (Step 9).
RewardsConfig.DailyV3 = table.freeze({
	table.freeze({ IncomeMinutes = 15, Gems = 60 }),
	table.freeze({ Gems = 90, PromotionStones = 2 }),
	table.freeze({ IncomeMinutes = 25, Gems = 90 }),
	table.freeze({ Gems = 120, PromotionStones = 3 }),
	table.freeze({ IncomeMinutes = 35, Gems = 120 }),
	table.freeze({ Gems = 180, PromotionStones = 4 }),
	table.freeze({ IncomeMinutes = 60, Gems = 360, PromotionStones = 6 }),
} :: { Reward })
RewardsConfig.WeeklyV3 = table.freeze({ IncomeMinutes = 90, Gems = 750, PromotionStones = 10 } :: Reward)

-- Economy Step 12 (EconomyTuning NewMasterTrack, player key): a one-time 7-day track, one claim per UTC day, that never
-- resets and ends after Day 7. 1,800 Gems in all (the model's `starter_7day_track_gems`).
RewardsConfig.NewMasterTrack = table.freeze({
	table.freeze({ Gems = 150 }),
	table.freeze({ Gems = 200 }),
	table.freeze({ Gems = 200, PromotionStones = 2 }),
	table.freeze({ Gems = 250 }),
	table.freeze({ Gems = 250, PromotionStones = 3 }),
	table.freeze({ Gems = 300 }),
	table.freeze({ Gems = 450, PromotionStones = 5 }),
} :: { Reward })

-- Playtime rewards. Time played in the current session unlocks each tier once; resets on leave/rejoin
-- and at 00:00 UTC. At most 7 tiers, and the last one is at most 60 minutes (checked below).
RewardsConfig.Playtime = table.freeze({
	table.freeze({ Minutes = 5, Reward = table.freeze({ Gold = 1000 }) }),
	table.freeze({ Minutes = 10, Reward = table.freeze({ Gems = 25 }) }),
	table.freeze({ Minutes = 15, Reward = table.freeze({ Gold = 2500 }) }),
	table.freeze({ Minutes = 20, Reward = table.freeze({ Gems = 40 }) }),
	table.freeze({ Minutes = 30, Reward = table.freeze({ PromotionStones = 2 }) }),
	table.freeze({ Minutes = 45, Reward = table.freeze({ Gold = 5000 }) }),
	table.freeze({ Minutes = 60, Reward = table.freeze({ Gems = 100 }) }),
} :: { PlaytimeTier })

RewardsConfig.MaxPlaytimeTiers = 7
RewardsConfig.MaxPlaytimeMinutes = 60

-- Friend boost: every Roblox friend in the same server raises the Gold from kills, floor bosses
-- and banked relics. Gems, Promotion Stones and drop chances are not affected.
RewardsConfig.FriendBoost = table.freeze({
	PerFriend = 0.10,
	MaxFriends = 3, -- +30% at most
})

-- Group Chest (one-time reward for Roblox group members at the hub Group Chest station).
RewardsConfig.GroupChest = table.freeze({ Gold = 50000, Gems = 2000 } :: Reward)
RewardsConfig.GroupId = 558670409
RewardsConfig.GroupIds = table.freeze({ 558670409, 980345483, 2664056 })

RewardsConfig.MaxCodeLength = 24

assert(#RewardsConfig.Daily == 7 and #RewardsConfig.DailyV3 == 7, "RewardsConfig: the daily calendar has 7 days")
assert(#RewardsConfig.NewMasterTrack == 7, "RewardsConfig: the New Master track has 7 days")
assert(#RewardsConfig.Playtime <= RewardsConfig.MaxPlaytimeTiers, "RewardsConfig: at most 7 playtime tiers")
do
	local last = 0
	for _, tier in RewardsConfig.Playtime do
		assert(tier.Minutes > last, "RewardsConfig: playtime tiers must ascend")
		last = tier.Minutes
	end
	assert(last <= RewardsConfig.MaxPlaytimeMinutes, "RewardsConfig: playtime tiers end within 60 minutes")
end

return RewardsConfig
