--!strict
-- A Master's typical tower income per minute on their frontier floor, built from the live reward tables.
-- Used to price things in "minutes of your income" (GDD §4.10), so a price keeps its weight as the
-- Master climbs. It is a model, not a measurement: per minute it counts KillsPerMinute kills and
-- RelicsPerMinute banked Regular relics (the floor's Geode/Urn mix), with no Market, streak, friend or
-- potion bonus.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TowerFloorConfig = require(ReplicatedStorage.Shared.Config.TowerFloorConfig)
local RelicConfig = require(ReplicatedStorage.Shared.Config.RelicConfig)

local FrontierIncome = {}

FrontierIncome.KillsPerMinute = table.freeze({ REGULAR = 30, ELITE = 3 })
FrontierIncome.RelicsPerMinute = 1
-- Denser floors (GDD §2.5): from Floor 21 every floor has its full set of extra Regular camps, so Regular kills
-- (and the Regular relics they drop) come ~20% faster there. Elites are unchanged (the Elite count is fixed).
FrontierIncome.DenseFloorFrom = 21
FrontierIncome.DenseRegularScale = 1.2

local function clampFloor(floor: any): number
	return if type(floor) == "number" and floor == floor then math.clamp(math.floor(floor), 1, TowerFloorConfig.FloorCount) else 1
end

-- Kills of `role` per minute on floor `f` (KillsPerMinute, with the dense-floor bonus on Regulars).
function FrontierIncome.KillRate(f: number, role: string): number
	local kills = FrontierIncome.KillsPerMinute[role] or 0
	return if role == "REGULAR" and f >= FrontierIncome.DenseFloorFrom then kills * FrontierIncome.DenseRegularScale else kills
end

-- Banked Regular relics per minute on floor `f`; they follow the Regular kill rate.
function FrontierIncome.RelicRate(f: number): number
	return FrontierIncome.RelicsPerMinute * (if f >= FrontierIncome.DenseFloorFrom then FrontierIncome.DenseRegularScale else 1)
end

-- The floor's banked Regular relic (Geode/Urn mix) per minute, as { Gold, Gems }.
local function relicsPerMinute(f: number, baseRelics: boolean?): (number, number)
	local regular = TowerFloorConfig.GetKillRewards(f, "REGULAR")
	local biome = RelicConfig.GetBiomeForFloor(f)
	if not biome then return 0, 0 end
	local geodeSpec, urnSpec = RelicConfig.Items[biome.DropTable[1]], RelicConfig.Items[biome.DropTable[2]]
	local geode = if baseRelics then geodeSpec.Payout else RelicConfig.PayoutOf(geodeSpec)
	local urn = if baseRelics then urnSpec.Payout else RelicConfig.PayoutOf(urnSpec)
	local per = FrontierIncome.RelicRate(f)
	return (geode.Gold * (1 - regular.UrnChance) + urn.Gold * regular.UrnChance) * regular.RelicMultiplier * per,
		(geode.Gems * (if baseRelics then 1 else RelicConfig.GemScale(geodeSpec, f)) * (1 - regular.UrnChance)
			+ urn.Gems * (if baseRelics then 1 else RelicConfig.GemScale(urnSpec, f)) * regular.UrnChance) * regular.GemMultiplier * per
end

-- `floor` is the Master's highest cleared floor; 0, nil or anything invalid counts as Floor 1.
-- Kills count at their base table Gold (TowerFloorConfig BaseGold), before KillGoldMultiplier, so the prices and
-- rewards set in minutes of this income (Fortress Tree, Guard Post, calendar, Battle Pass) keep their size.
-- `baseRelics` prices relics from their base payout table even while GemReanchor is on (the Fortress Tree uses
-- it, so flipping GemReanchor never makes the tree cheaper).
function FrontierIncome.GoldPerMinute(floor: any, baseRelics: boolean?): number
	local f = clampFloor(floor)
	local gold = 0
	for role in FrontierIncome.KillsPerMinute do
		gold += TowerFloorConfig.GetKillRewards(f, role).BaseGold * FrontierIncome.KillRate(f, role)
	end
	return gold + (relicsPerMinute(f, baseRelics))
end

-- What a patrol actually earns per minute on the floor: kills at their paid (boosted) Gold and Gems plus the banked
-- relic. The Robux Store's Gold and Gem packs scale with these (ShopConfig.GrantAmount).
function FrontierIncome.PatrolGoldPerMinute(floor: any): number
	local f = clampFloor(floor)
	local gold = 0
	for role in FrontierIncome.KillsPerMinute do
		gold += TowerFloorConfig.GetKillRewards(f, role).Gold * FrontierIncome.KillRate(f, role)
	end
	return gold + (relicsPerMinute(f))
end

function FrontierIncome.PatrolGemsPerMinute(floor: any): number
	local f = clampFloor(floor)
	local gems = 0
	for role in FrontierIncome.KillsPerMinute do
		gems += TowerFloorConfig.GetKillRewards(f, role).Gems * FrontierIncome.KillRate(f, role)
	end
	local _, relicGems = relicsPerMinute(f)
	return gems + relicGems
end

-- How many times more Gold a patrol makes on the floor than the income anchor: (kills at the paid rate + relic) /
-- (kills at the base table + relic). About 2.8 on Floor 1, falling toward 1.1 on Floor 50, where relics carry the
-- income. Gold prices set before kill rewards tripled are multiplied by it so they cost the same minutes of play
-- (Fortress Tree nodes at their gate floor, Open Forge pedestals at their tier's target floor). It reads the base
-- relic table, or with `reanchoredRelics` the GemReanchor one; never a live key, so it is fixed for a floor.
function FrontierIncome.PatrolGoldRatio(floor: any, reanchoredRelics: boolean?): number
	local f = clampFloor(floor)
	local regular = TowerFloorConfig.GetKillRewards(f, "REGULAR")
	local relicGold = 0
	local biome = RelicConfig.GetBiomeForFloor(f)
	if biome then
		local geodeSpec: any, urnSpec: any = RelicConfig.Items[biome.DropTable[1]], RelicConfig.Items[biome.DropTable[2]]
		local geode = if reanchoredRelics and geodeSpec.ReanchoredPayout then geodeSpec.ReanchoredPayout else geodeSpec.Payout
		local urn = if reanchoredRelics and urnSpec.ReanchoredPayout then urnSpec.ReanchoredPayout else urnSpec.Payout
		relicGold = (geode.Gold * (1 - regular.UrnChance) + urn.Gold * regular.UrnChance) * regular.RelicMultiplier * FrontierIncome.RelicRate(f)
	end
	local paid, base = relicGold, relicGold
	for role in FrontierIncome.KillsPerMinute do
		local reward = TowerFloorConfig.GetKillRewards(f, role)
		paid += reward.Gold * FrontierIncome.KillRate(f, role)
		base += reward.BaseGold * FrontierIncome.KillRate(f, role)
	end
	return paid / base
end

-- Rounds to three significant figures, so prices read cleanly ("16.2M", not "16,237,481").
function FrontierIncome.Round(value: number): number
	if value < 1000 then return math.round(value) end
	local step = 10 ^ (math.floor(math.log10(value)) - 2)
	return math.round(value / step) * step
end

return table.freeze(FrontierIncome)
