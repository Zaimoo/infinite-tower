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

local function clampFloor(floor: any): number
	return if type(floor) == "number" and floor == floor then math.clamp(math.floor(floor), 1, TowerFloorConfig.FloorCount) else 1
end

-- The floor's banked Regular relic (Geode/Urn mix) per minute, as { Gold, Gems }.
local function relicsPerMinute(f: number, baseRelics: boolean?): (number, number)
	local regular = TowerFloorConfig.GetKillRewards(f, "REGULAR")
	local biome = RelicConfig.GetBiomeForFloor(f)
	if not biome then return 0, 0 end
	local geodeSpec, urnSpec = RelicConfig.Items[biome.DropTable[1]], RelicConfig.Items[biome.DropTable[2]]
	local geode = if baseRelics then geodeSpec.Payout else RelicConfig.PayoutOf(geodeSpec)
	local urn = if baseRelics then urnSpec.Payout else RelicConfig.PayoutOf(urnSpec)
	local per = FrontierIncome.RelicsPerMinute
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
	for role, kills in FrontierIncome.KillsPerMinute do
		gold += TowerFloorConfig.GetKillRewards(f, role).BaseGold * kills
	end
	return gold + (relicsPerMinute(f, baseRelics))
end

-- What a patrol actually earns per minute on the floor: kills at their paid (boosted) Gold and Gems plus the banked
-- relic. The Robux Store's Gold and Gem packs scale with these (ShopConfig.GrantAmount).
function FrontierIncome.PatrolGoldPerMinute(floor: any): number
	local f = clampFloor(floor)
	local gold = 0
	for role, kills in FrontierIncome.KillsPerMinute do
		gold += TowerFloorConfig.GetKillRewards(f, role).Gold * kills
	end
	return gold + (relicsPerMinute(f))
end

function FrontierIncome.PatrolGemsPerMinute(floor: any): number
	local f = clampFloor(floor)
	local gems = 0
	for role, kills in FrontierIncome.KillsPerMinute do
		gems += TowerFloorConfig.GetKillRewards(f, role).Gems * kills
	end
	local _, relicGems = relicsPerMinute(f)
	return gems + relicGems
end

-- Rounds to three significant figures, so prices read cleanly ("16.2M", not "16,237,481").
function FrontierIncome.Round(value: number): number
	if value < 1000 then return math.round(value) end
	local step = 10 ^ (math.floor(math.log10(value)) - 2)
	return math.round(value / step) * step
end

return table.freeze(FrontierIncome)
