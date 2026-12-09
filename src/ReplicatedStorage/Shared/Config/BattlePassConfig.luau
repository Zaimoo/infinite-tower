--!strict
-- ReplicatedStorage/Shared/Config/BattlePassConfig.luau
-- The Battle Pass (GDD §4.9): a seasonal track of 50 levels with two reward rows.
--   * Free row: every player.
--   * Premium row: unlocked for the current season by a Robux purchase (ShopConfig.Pass). Buying it
--     late still pays every premium reward up to the level already reached.
--
-- Seasons run back to back on the UTC clock: season N starts at Epoch + (N - 1) * SeasonDays. A new
-- season resets XP, claims and Premium; rewards that were unlocked but not claimed are delivered
-- at the rollover, so nothing earned is lost.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)

export type Reward = RewardsConfig.Reward

local BattlePassConfig = {}

-- Monday 16 November 2026, 00:00 UTC: the start of Season 1.
BattlePassConfig.Epoch = 1794787200
BattlePassConfig.SeasonDays = 28

-- Season names cycle in this order.
BattlePassConfig.SeasonNames = table.freeze({ "Rift Awakening", "Ashen Crown", "Tidebound", "Starfall Vigil" })

-- 50 levels of 1,500 XP (75,000 for Lv.50). Paced with tools/econ-model: Core (85 min a day) reaches Lv.50 around
-- Day 25, a Grinder around Day 16, and Casual about Lv.32 by the season's end. Claims are kept as whole-number bitmasks
-- (BattlePassRules), so MaxLevel can go up to 52.
BattlePassConfig.MaxLevel = 50
BattlePassConfig.XpPerLevel = 1500

-- Battle Pass XP per action. The Pass XP Potion multiplies all of them.
BattlePassConfig.Xp = table.freeze({
	KillRegular = 1,
	KillElite = 4,
	KillAlpha = 15,
	FloorBoss = 60, -- a floor's boss (floors 1-4 of a biome)
	BiomeBoss = 150, -- every fifth floor
	FirstClear = 100, -- added the first time a floor is cleared
	RelicBanked = 8,
	Raid = 200, -- a raid the player qualified for
	DailyClaim = 150,
	WeeklyClaim = 500,
	PlaytimeClaim = 30,
} :: { [string]: number })

-- Kills and banked relics soft-cap at DailyCombatSoftCap XP a UTC day (after the Pass XP Potion); past the cap they
-- pay PostCapRate. Bosses, first clears, quests and claims are never capped.
BattlePassConfig.CombatSources = table.freeze({ KillRegular = true, KillElite = true, KillAlpha = true, RelicBanked = true } :: { [string]: boolean })
BattlePassConfig.DailyCombatSoftCap = 750
BattlePassConfig.PostCapRate = 0.20

-- Quests (GDD §4.9): small goals that pay Battle Pass XP when claimed. Every player has the same
-- list. Daily quests reset at 00:00 UTC, weekly quests on Monday 00:00 UTC. `Metric` is what the
-- quest counts; QuestMetrics maps the XP sources above to metrics, and the server reports
-- "Heroes" and "Artifacts" from the two summon handlers.
-- XpV3 is the quest's XP while the global EconomyTuning key PassV3 is on (economy Step 13).
export type Quest = { Id: string, Metric: string, Goal: number, Xp: number, XpV3: number, Text: string, Icon: string }

-- Economy Step 9 (EconomyTuning GemReanchor): Gems paid once a UTC day, when the last daily quest is claimed.
BattlePassConfig.DailyQuestCompletionGems = 120

BattlePassConfig.DailyQuests = table.freeze({
	{ Id = "d_floor", Metric = "Floors", Goal = 3, Xp = 150, XpV3 = 300, Text = "Clear 3 tower floors", Icon = "Tower" },
	{ Id = "d_hero", Metric = "Heroes", Goal = 1, Xp = 100, XpV3 = 200, Text = "Summon a hero", Icon = "Summon" },
	{ Id = "d_artifact", Metric = "Artifacts", Goal = 1, Xp = 100, XpV3 = 200, Text = "Summon an artifact at the Forge", Icon = "Forge" },
	{ Id = "d_kills", Metric = "Kills", Goal = 50, Xp = 150, XpV3 = 300, Text = "Defeat 50 enemies", Icon = "Power" },
	{ Id = "d_relic", Metric = "Relics", Goal = 2, Xp = 100, XpV3 = 200, Text = "Bank 2 relics", Icon = "Gems" },
} :: { Quest })

BattlePassConfig.WeeklyQuests = table.freeze({
	{ Id = "w_floor", Metric = "Floors", Goal = 25, Xp = 600, XpV3 = 1000, Text = "Clear 25 tower floors", Icon = "Tower" },
	{ Id = "w_hero", Metric = "Heroes", Goal = 10, Xp = 600, XpV3 = 1000, Text = "Summon 10 heroes", Icon = "Summon" },
	{ Id = "w_artifact", Metric = "Artifacts", Goal = 10, Xp = 600, XpV3 = 1000, Text = "Summon 10 artifacts at the Forge", Icon = "Forge" },
	{ Id = "w_kills", Metric = "Kills", Goal = 500, Xp = 600, XpV3 = 1000, Text = "Defeat 500 enemies", Icon = "Power" },
	{ Id = "w_boss", Metric = "BiomeBosses", Goal = 2, Xp = 600, XpV3 = 1000, Text = "Defeat 2 Biome Bosses", Icon = "EventAlphaHunt" },
	{ Id = "w_relic", Metric = "Relics", Goal = 15, Xp = 600, XpV3 = 1000, Text = "Bank 15 relics", Icon = "Gems" },
} :: { Quest })

-- Quest metrics each XP source counts towards (one per action).
BattlePassConfig.QuestMetrics = table.freeze({
	KillRegular = { "Kills" },
	KillElite = { "Kills" },
	KillAlpha = { "Kills" },
	FloorBoss = { "Floors" }, -- a floor is cleared when its boss falls
	BiomeBoss = { "Floors", "BiomeBosses" },
	RelicBanked = { "Relics" },
} :: { [string]: { string } })

-- A second Premium purchase in the same season (it can only come from a retried or gifted receipt;
-- the window hides the button) is paid as this many levels of XP instead.
BattlePassConfig.DuplicatePremiumLevels = 10

BattlePassConfig.Free = table.freeze({
	{ Gold = 2000 },
	{ Potions = { GoldPotion = 1 } },
	{ Gems = 30 },
	{ Gold = 4000 },
	{ PromotionStones = 1 },
	{ Potions = { XpPotion = 1 } },
	{ Gold = 6000 },
	{ Gems = 40 },
	{ Potions = { LuckPotion = 1 } },
	{ Gems = 100, PromotionStones = 2 },
	{ Gold = 8000 },
	{ Potions = { GemPotion = 1 } },
	{ Gems = 50 },
	{ Gold = 10000 },
	{ PromotionStones = 2 },
	{ Potions = { PassXpPotion = 1 } },
	{ Gold = 12000 },
	{ Gems = 60 },
	{ Potions = { GoldPotion = 1 } },
	{ Gems = 150, PromotionStones = 3 },
	{ Gold = 15000 },
	{ Potions = { XpPotion = 1 } },
	{ Gems = 70 },
	{ Gold = 18000 },
	{ PromotionStones = 3 },
	{ Potions = { LuckPotion = 1 } },
	{ Gold = 22000 },
	{ Gems = 80 },
	{ Potions = { GemPotion = 1 } },
	{ Gems = 200, PromotionStones = 4 }, -- Lv.30
	{ Gold = 25000 },
	{ Potions = { XpPotion = 1 } },
	{ Gems = 90 },
	{ Gold = 28000 },
	{ PromotionStones = 3 },
	{ Potions = { GoldPotion = 1 } },
	{ Gold = 32000 },
	{ Gems = 100 },
	{ Potions = { LuckPotion = 1 } },
	{ Gems = 200, PromotionStones = 4 }, -- Lv.40
	{ Gold = 36000 },
	{ Potions = { GemPotion = 1 } },
	{ Gems = 110 },
	{ Gold = 40000 },
	{ PromotionStones = 4 },
	{ Potions = { XpPotion = 1 } },
	{ Gold = 45000 },
	{ Gems = 120 },
	{ Potions = { LuckPotion = 1 } },
	-- Lv.50: Liora, the Lantern Pilgrim (an Exalted Healer on no banner, GDD §4.1), with a bundle.
	{ Heroes = { "hero_liora" }, Gems = 300, PromotionStones = 5 },
} :: { Reward })

BattlePassConfig.Premium = table.freeze({
	{ Gems = 200, Potions = { GoldPotion = 2 } },
	{ Gold = 8000 },
	{ Potions = { GemPotion = 1 } },
	{ Gems = 100 },
	{ PromotionStones = 3 },
	{ Potions = { LuckPotion = 2 } },
	{ Gold = 15000 },
	{ Gems = 120 },
	{ Potions = { XpPotion = 2 } },
	{ Gems = 300, PromotionStones = 5 },
	{ Gold = 20000 },
	{ Potions = { GoldPotion = 2 } },
	{ Gems = 150 },
	{ Potions = { PassXpPotion = 2 } },
	{ PromotionStones = 5 },
	{ Gems = 180 },
	{ Gold = 30000 },
	{ Potions = { GemPotion = 2 } },
	{ Gems = 200 },
	{ Gems = 500, PromotionStones = 8 },
	{ Gold = 40000 },
	{ Potions = { LuckPotion = 2 } },
	{ Gems = 220 },
	{ Potions = { XpPotion = 2 } },
	{ PromotionStones = 8 },
	{ Gems = 250 },
	{ Gold = 60000 },
	{ Potions = { GoldPotion = 3, GemPotion = 3 } },
	{ Gems = 300 },
	{ Gems = 600, PromotionStones = 10 }, -- Lv.30
	{ Gold = 70000 },
	{ Potions = { LuckPotion = 2 } },
	{ Gems = 320 },
	{ Potions = { XpPotion = 2 } },
	{ PromotionStones = 10 },
	{ Gems = 350 },
	{ Gold = 80000 },
	{ Potions = { GemPotion = 2 } },
	{ Gems = 380 },
	{ Gems = 700, PromotionStones = 12 }, -- Lv.40
	{ Gold = 90000 },
	{ Potions = { GoldPotion = 3 } },
	{ Gems = 400 },
	{ Potions = { PassXpPotion = 2 } },
	{ PromotionStones = 12 },
	{ Gems = 450 },
	{ Gold = 100000 },
	{ Potions = { GoldPotion = 3, GemPotion = 3 } },
	{ Gems = 500 },
	-- Lv.50: Halcyon, the Lighthouse Warden (a Mythical Vanguard on no banner, GDD §4.9), with a bundle.
	{ Heroes = { "hero_halcyon" }, Gems = 1000, PromotionStones = 12, Potions = { LuckPotion = 3 } },
} :: { Reward })

-- Economy Step 13 (E6, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §16): the quest-weighted pass, used while the
-- global EconomyTuning key PassV3 is on (tools/econ-model inputs.py, `proposed` preset). Levels cost 1,500 XP (75,000
-- for Lv.50, what Lv.30 cost before the pass grew to 50 levels); kills and relics soft-cap like the live pass; quests
-- pay XpV3 and first clears more. Past Lv.50, every ChestXp XP earns a repeatable Bonus Chest. Gold on the rows is paid as minutes of the Master's
-- frontier income (IncomeMinutes, resolved by the server). There is no v3 Premium row: the paid row stays
-- BattlePassConfig.Premium, whose contents are the store owner's call. Flip the key at a season rollover: XP already earned is
-- re-read against the new level size, and claimed rewards stay claimed.
BattlePassConfig.V3 = table.freeze({
	XpPerLevel = 1500,
	Xp = table.freeze({
		KillRegular = 1,
		KillElite = 4,
		KillAlpha = 15,
		FloorBoss = 60,
		BiomeBoss = 150,
		FirstClear = 150,
		RelicBanked = 8,
		Raid = 200,
		DailyClaim = 150,
		WeeklyClaim = 500,
		PlaytimeClaim = 30,
	} :: { [string]: number }),
	-- The sources that count towards the daily soft cap.
	CombatSources = table.freeze({ KillRegular = true, KillElite = true, KillAlpha = true, RelicBanked = true } :: { [string]: boolean }),
	DailyCombatSoftCap = 750,
	PostCapRate = 0.20,
	ChestXp = 2000,
	Chest = table.freeze({ IncomeMinutes = 10, Gems = 50 } :: Reward),
	-- 3,910 Gems, 45 Promotion Stones, 310 income minutes, 4 Hero XP Potions, and Liora at Lv.50.
	Free = table.freeze({
		{ IncomeMinutes = 5 },
		{ Potions = { GoldPotion = 1 } },
		{ Gems = 90 },
		{ IncomeMinutes = 5 },
		{ PromotionStones = 2 },
		{ Potions = { XpPotion = 1 } },
		{ IncomeMinutes = 10 },
		{ Gems = 120 },
		{ Potions = { LuckPotion = 1 } },
		{ Gems = 310, PromotionStones = 4 },
		{ IncomeMinutes = 15 },
		{ Potions = { GemPotion = 1 } },
		{ Gems = 155 },
		{ IncomeMinutes = 20 },
		{ PromotionStones = 4 },
		{ Potions = { PassXpPotion = 1 } },
		{ IncomeMinutes = 20 },
		{ Gems = 185 },
		{ Potions = { GoldPotion = 1 } },
		{ Gems = 460, PromotionStones = 5 },
		{ IncomeMinutes = 30 },
		{ Potions = { XpPotion = 1 } },
		{ Gems = 215 },
		{ IncomeMinutes = 35 },
		{ PromotionStones = 5 },
		{ Potions = { LuckPotion = 1 } },
		{ IncomeMinutes = 40 },
		{ Gems = 245 },
		{ Potions = { GemPotion = 1 } },
		{ Gems = 300, PromotionStones = 5 }, -- Lv.30
		{ IncomeMinutes = 15 },
		{ Potions = { XpPotion = 1 } },
		{ Gems = 140 },
		{ IncomeMinutes = 15 },
		{ PromotionStones = 3 },
		{ Potions = { GoldPotion = 1 } },
		{ IncomeMinutes = 20 },
		{ Gems = 150 },
		{ Potions = { LuckPotion = 1 } },
		{ Gems = 300, PromotionStones = 5 }, -- Lv.40
		{ IncomeMinutes = 25 },
		{ Potions = { GemPotion = 1 } },
		{ Gems = 160 },
		{ IncomeMinutes = 25 },
		{ PromotionStones = 4 },
		{ Potions = { XpPotion = 1 } },
		{ IncomeMinutes = 30 },
		{ Gems = 160 },
		{ Potions = { LuckPotion = 1 } },
		{ Heroes = { "hero_liora" }, Gems = 920, PromotionStones = 8 }, -- Lv.50: Liora, as on the v1 free row
	} :: { Reward }),
})

assert(#BattlePassConfig.Free == BattlePassConfig.MaxLevel, "BattlePassConfig: the free row needs one reward per level")
assert(#BattlePassConfig.Premium == BattlePassConfig.MaxLevel, "BattlePassConfig: the premium row needs one reward per level")
assert(#BattlePassConfig.V3.Free == BattlePassConfig.MaxLevel, "BattlePassConfig: the v3 free row needs one reward per level")
do
	local seen: { [string]: boolean } = {}
	for _, list in { BattlePassConfig.DailyQuests, BattlePassConfig.WeeklyQuests } do
		for _, quest in list do
			assert(not seen[quest.Id] and quest.Goal >= 1 and quest.Xp > 0 and quest.XpV3 > 0, "BattlePassConfig: bad quest " .. quest.Id)
			seen[quest.Id] = true
		end
	end
end
assert(BattlePassConfig.Epoch % 86400 == 0, "BattlePassConfig: seasons start at 00:00 UTC")

return BattlePassConfig
