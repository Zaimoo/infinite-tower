--!strict
-- ReplicatedStorage/Shared/Util/RelicIndexRules.luau
-- The Relic Index (GDD §5.5.1): every biome relic, grouped by biome, with what this Master has banked. Pure: the
-- client draws it from RelicConfig, TowerFloorConfig and profile.Codex.Relics (DiscoveryRules), and the server only
-- counts banked relics (RelicService). A relic is "found" once it has been banked at least once.

local RelicConfig = require(script.Parent.Parent.Config.RelicConfig)
local TowerFloorConfig = require(script.Parent.Parent.Config.TowerFloorConfig)
local DiscoveryRules = require(script.Parent.DiscoveryRules)

local RelicIndexRules = {}

RelicIndexRules.TierNames = table.freeze({ "Geode", "Urn", "Core", "Heart" })

-- Who drops each base tier (TowerFloorConfig.RelicDrops: Cores only from camp Elites, Hearts only from Alphas and Biome
-- Bosses; Geodes and Urns from anyone).
RelicIndexRules.Sources = table.freeze({
	MANA_GEODE = "Any enemy: Regulars, Elites, Alphas and bosses.",
	CURSED_URN = "Any enemy, more often from Elites, Alphas and bosses.",
	ABYSSAL_CORE = "Camp Elites only.",
	CALAMITY_HEART = "Floor Alphas and Biome Bosses only.",
})

export type Entry = {
	Id: string,
	Spec: any,
	BiomeIndex: number,
	Tier: number,
	Found: boolean,
	Banked: number,
}

export type Biome = {
	Index: number,
	Name: string,
	FloorRange: { number },
	Entries: { Entry },
	Found: number,
	Total: number,
}

export type Range = { Min: number, Max: number }

-- Every biome in tower order, each with its four relics (Geode, Urn, Core, Heart) and the Master's progress.
function RelicIndexRules.Biomes(codex: any): { Biome }
	local out: { Biome } = {}
	for index, biome in ipairs(RelicConfig.Biomes) do
		local entries: { Entry } = {}
		local found = 0
		for tier, id in ipairs(biome.DropTable) do
			local banked = DiscoveryRules.RelicBanked(codex, id)
			if banked > 0 then
				found += 1
			end
			table.insert(entries, { Id = id, Spec = RelicConfig.Items[id], BiomeIndex = index, Tier = tier, Found = banked > 0, Banked = banked })
		end
		table.insert(out, { Index = index, Name = biome.Name, FloorRange = biome.FloorRange, Entries = entries, Found = found, Total = #entries })
	end
	return out
end

-- Found and total across the whole index ("Collected X / 40 relics").
function RelicIndexRules.Totals(codex: any): (number, number)
	local found, total = 0, 0
	for _, biome in RelicIndexRules.Biomes(codex) do
		found += biome.Found
		total += biome.Total
	end
	return found, total
end

-- What one relic pays when banked across its biome's floors, before the Market, Friend Boost, potions and the climb
-- streak: Gold, Gems and Promotion Stones, low (the biome's first floor) to high (its last). Gems follow the live
-- payout table, including GemReanchor's biome scale while that switch is on.
function RelicIndexRules.Payout(spec: any): { Gold: Range, Gems: Range, Stones: number }
	local payout = RelicConfig.PayoutOf(spec)
	local gemScale = RelicConfig.GemScale(spec)
	local first, last = 1, 1
	if spec and spec.BiomeIndex then
		local biome = RelicConfig.Biomes[spec.BiomeIndex]
		first, last = biome.FloorRange[1], biome.FloorRange[2]
	end
	local goldLow, gemLow = TowerFloorConfig.RelicFloorMultipliers(first)
	local goldHigh, gemHigh = TowerFloorConfig.RelicFloorMultipliers(last)
	return {
		Gold = { Min = math.round(payout.Gold * goldLow), Max = math.round(payout.Gold * goldHigh) },
		Gems = { Min = math.round(payout.Gems * gemLow * gemScale), Max = math.round(payout.Gems * gemHigh * gemScale) },
		Stones = payout.PromotionStones or 0,
	}
end

-- The hauling rules a carrier lives with: walk speed lost, whether jumping is blocked, how long it lies on the ground
-- before it fades, and how long a fresh drop stays sealed to its finder.
function RelicIndexRules.CarryText(spec: any): string
	local parts = { string.format("-%d%% walk speed", math.round((spec.WalkSpeedPenalty or 0) * 100)) }
	if spec.DisableJump then
		table.insert(parts, "no jumping")
	end
	table.insert(parts, string.format("fades after %ds on the ground", spec.DespawnSeconds or 0))
	if (spec.InitialLockSeconds or 0) > 0 then
		table.insert(parts, string.format("sealed to its finder for %ds", spec.InitialLockSeconds))
	end
	return table.concat(parts, " · ")
end

function RelicIndexRules.FloorText(biome: { FloorRange: { number } }): string
	return string.format("Floors %d–%d", biome.FloorRange[1], biome.FloorRange[2])
end

return RelicIndexRules
