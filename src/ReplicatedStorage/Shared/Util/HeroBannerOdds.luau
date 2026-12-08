--!strict
-- ReplicatedStorage/Shared/Util/HeroBannerOdds.luau
-- What a hero banner can drop and how likely each hero is, for the summon screen's
-- "View Heroes & Odds" window and the Hero Index. Mirrors DataManager's rollBannerHero: a tier is
-- rolled with the luck-boosted rates, then a hero is picked evenly from HeroesPoolByStar[tier]
-- (or HeroesByStar[tier] when the tier has no pool). Pity, soft pity and the 10-pull floor are not modelled.
-- While BannerSoftPity is on (economy Step 10, BannerFairness) the rates are the banner's FairRates, and on a 50/50
-- banner half of the Legendary+ share is the featured hero (a fresh 50/50, before any lost coin flip).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SummonLuck = require(ReplicatedStorage.Shared.Util.SummonLuck)
local BannerFairness = require(ReplicatedStorage.Shared.Util.BannerFairness)

local HeroBannerOdds = {}

export type HeroOdds = { HeroId: string, Chance: number }
export type TierOdds = { Tier: number, Rate: number, Heroes: { HeroOdds } }

-- The heroes a tier can award: its pool, else its single hero, else nothing.
function HeroBannerOdds.TierHeroes(banner: any, tier: number): { string }
	local pool = banner.HeroesPoolByStar and banner.HeroesPoolByStar[tier]
	if pool and #pool > 0 then
		return table.clone(pool)
	end
	local id = banner.HeroesByStar and banner.HeroesByStar[tier]
	return if id then { id } else {}
end

-- Every tier, rarest first, with its luck-boosted rate and each hero's chance per pull (0–1).
function HeroBannerOdds.Tiers(banner: any, luck: number?): { TierOdds }
	local rates = SummonLuck.ApplyLuck(BannerFairness.Rates(banner), luck or 0)
	if BannerFairness.Featured5050(banner) then
		local top, minTier = banner.MaxStar, banner.PityMinTier or 5
		local hi, others = 0, 0
		for tier = minTier, top do hi += rates[tier] end
		for tier = minTier, top - 1 do others += rates[tier] end
		if others > 0 then
			for tier = minTier, top - 1 do rates[tier] = 0.5 * hi * rates[tier] / others end
			rates[top] = 0.5 * hi
		end
	end
	local tiers: { TierOdds } = {}
	for tier = banner.MaxStar, 1, -1 do
		local rate = rates[tier] or 0
		local ids = HeroBannerOdds.TierHeroes(banner, tier)
		local heroes: { HeroOdds } = {}
		for _, id in ids do
			table.insert(heroes, { HeroId = id, Chance = rate / #ids })
		end
		table.insert(tiers, { Tier = tier, Rate = rate, Heroes = heroes })
	end
	return tiers
end

-- Every hero the banner can drop, rarest tier first, each listed once.
function HeroBannerOdds.Heroes(banner: any): { string }
	local list, seen = {}, {}
	for tier = banner.MaxStar, 1, -1 do
		for _, id in HeroBannerOdds.TierHeroes(banner, tier) do
			if not seen[id] then
				seen[id] = true
				table.insert(list, id)
			end
		end
	end
	return list
end

return table.freeze(HeroBannerOdds)
