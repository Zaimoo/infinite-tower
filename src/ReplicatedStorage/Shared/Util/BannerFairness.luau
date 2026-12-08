--!strict
-- ReplicatedStorage/Shared/Util/BannerFairness.luau
-- Economy Step 10 (E3), docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §13 and GDD §4.1. Pure rules shared by
-- DataManager's hero summons, the Summoning Altar, the odds window and the specs. Two global EconomyTuning keys:
--   * BannerSoftPity: each banner's FairRates, a soft-pity ramp from SoftPityStart, and on A Star's Arrival a 50/50
--     on every Legendary+ hit (live: only the hard-pity pull is a 50/50).
--   * WishlistSpark: every N Call of the Rift pulls bank one free pick of any Exalted or Mythical on that banner
--     (0 = off). The Master keeps a wishlist choice; a banked pick is spent on it at the altar.
-- Both default off, so the live banners are unchanged until a key is set.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HeroCatalog = require(ReplicatedStorage.Shared.Config.HeroCatalog)
local EconomyTuning = require(ReplicatedStorage.Shared.Config.EconomyTuning)

local BannerFairness = {}

-- Soft pity raises the Legendary+ share by up to SOFT_PITY_BOOST across the ramp, never above SOFT_PITY_CEILING
-- (tools/econ-model/progression.py _roll_tier_with_soft_pity).
BannerFairness.SOFT_PITY_BOOST = 0.42
BannerFairness.SOFT_PITY_CEILING = 0.50
-- Banked Wishlist pulls are never stored above this (the key's Max).
BannerFairness.MAX_WISHLIST_PULLS = 1000

export type Wishlist = { Pulls: number, Selections: number, Choice: string }

function BannerFairness.SoftPityOn(): boolean
	return EconomyTuning.Read("BannerSoftPity") == true
end

-- The base rates a pull uses: FairRates while BannerSoftPity is on, else the live Rates.
function BannerFairness.Rates(banner: any): { number }
	if BannerFairness.SoftPityOn() and type(banner.FairRates) == "table" then
		return banner.FairRates
	end
	return banner.Rates
end

-- The pull a banner's soft pity starts on, or nil when there is none (key off, or the banner has no ramp).
function BannerFairness.SoftPityStart(banner: any): number?
	if not BannerFairness.SoftPityOn() then return nil end
	return if type(banner.SoftPityStart) == "number" then banner.SoftPityStart else nil
end

-- Soft pity: from SoftPityStart until hard pity, the Legendary+ share ramps linearly towards SOFT_PITY_CEILING. Tiers
-- keep their proportions inside each band (Legendary+ and below). `pull` counts this pull (1 = first after a reset).
-- Returns `rates` itself when no ramp applies; never modifies it.
function BannerFairness.SoftPityRates(rates: { number }, banner: any, pull: number): { number }
	local start = BannerFairness.SoftPityStart(banner)
	if not start or pull < start or pull >= banner.MaxPity then
		return rates
	end
	local minTier = banner.PityMinTier or 5
	local hi = 0
	for tier = minTier, #rates do
		hi += rates[tier]
	end
	if hi <= 0 or hi >= 1 then return rates end
	local frac = (pull - start + 1) / math.max(1, banner.MaxPity - start)
	local boosted = math.min(BannerFairness.SOFT_PITY_CEILING, hi + BannerFairness.SOFT_PITY_BOOST * frac)
	if boosted <= hi then return rates end
	local scaleHi, scaleLo = boosted / hi, (1 - boosted) / (1 - hi)
	local out = table.create(#rates, 0)
	for tier = 1, #rates do
		out[tier] = rates[tier] * (if tier >= minTier then scaleHi else scaleLo)
	end
	return out
end

-- Whether every Legendary+ hit on this banner is a 50/50 for its featured hero.
function BannerFairness.Featured5050(banner: any): boolean
	return BannerFairness.SoftPityOn() and banner.FairFeatured5050 == true and banner.FeaturedHeroId ~= nil
end

-- A Legendary+ hit on a 50/50 banner: the featured tier when `guaranteed` (the last 50/50 was lost) or the coin wins
-- (`coin` < 0.5), else a non-featured Legendary+ tier picked by `rates` with `r`. Both rolls are in [0, 1).
-- Returns the tier and whether it is the featured hero. The featured hero is the banner's only top-tier hero.
function BannerFairness.ResolveExalted(banner: any, rates: { number }, guaranteed: boolean, coin: number, r: number): (number, boolean)
	local top = banner.MaxStar
	if guaranteed or coin < 0.5 then
		return top, true
	end
	local minTier = banner.PityMinTier or 5
	local total = 0
	for tier = minTier, top - 1 do
		total += rates[tier]
	end
	if total <= 0 then return minTier, false end
	local cumulative = 0
	for tier = top - 1, minTier + 1, -1 do
		cumulative += rates[tier] / total
		if r < cumulative then
			return tier, false
		end
	end
	return minTier, false
end

-- Call of the Rift pulls per Wishlist pick; 0 when the Wishlist Spark is off.
function BannerFairness.SparkPulls(): number
	return math.floor(EconomyTuning.Read("WishlistSpark"))
end

-- The heroes a Wishlist pick may name: every Exalted and Mythical on Call of the Rift, rarest first.
function BannerFairness.WishlistChoices(): { string }
	local banner = HeroCatalog.PermanentBanner
	local list = {}
	for tier = banner.MaxStar, 6, -1 do
		local pool = banner.HeroesPoolByStar and banner.HeroesPoolByStar[tier]
		for _, id in (if pool then pool else { banner.HeroesByStar[tier] }) do
			if id and not table.find(list, id) then table.insert(list, id) end
		end
	end
	return list
end

function BannerFairness.IsWishlistChoice(heroId: any): boolean
	return type(heroId) == "string" and table.find(BannerFairness.WishlistChoices(), heroId) ~= nil
end

-- The profile's Wishlist Spark, created or repaired in place (ProfileMigrations v14 and every load).
function BannerFairness.EnsureWishlist(profile: any): Wishlist
	local state = profile.WishlistSpark
	if type(state) ~= "table" then
		state = { Pulls = 0, Selections = 0, Choice = HeroCatalog.PermanentBanner.HeroesByStar[7] }
		profile.WishlistSpark = state
	end
	local function whole(v: any): number
		return if type(v) == "number" and v == v and v >= 0 and v < math.huge then math.floor(v) else 0
	end
	state.Pulls = math.min(whole(state.Pulls), BannerFairness.MAX_WISHLIST_PULLS)
	state.Selections = whole(state.Selections)
	if not BannerFairness.IsWishlistChoice(state.Choice) then
		state.Choice = HeroCatalog.PermanentBanner.HeroesByStar[7]
	end
	return state
end

-- Counts `count` Call of the Rift pulls; every `sparkPulls` bank one pick. Returns the picks earned (0 when off).
function BannerFairness.AddWishlistPulls(state: Wishlist, count: number, sparkPulls: number): number
	if sparkPulls <= 0 or count <= 0 then return 0 end
	local total = state.Pulls + count
	local earned = total // sparkPulls
	state.Pulls = total % sparkPulls
	state.Selections += earned
	return earned
end

return table.freeze(BannerFairness)
