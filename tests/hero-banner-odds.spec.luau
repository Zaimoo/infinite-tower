--!strict
-- tests/hero-banner-odds.spec.luau
-- HeroBannerOdds: the per-hero odds shown in the summon screen's "View Heroes & Odds" window.

local HeroCatalog = require(nodes["ReplicatedStorage.Shared.Config.HeroCatalog"])
local HeroBannerOdds = require(nodes["ReplicatedStorage.Shared.Util.HeroBannerOdds"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local BANNERS = { HeroCatalog.PermanentBanner, HeroCatalog.LimitedBanner }

test("hero chances sum to 1 on both banners, with and without luck", function()
	for _, banner in BANNERS do
		for _, luck in { 0, 0.25, 0.5 } do
			local total = 0
			for _, t in HeroBannerOdds.Tiers(banner, luck) do
				local tierSum = 0
				for _, h in t.Heroes do tierSum += h.Chance end
				assert(math.abs(tierSum - t.Rate) < 1e-12, banner.Title .. " tier " .. t.Tier .. " heroes add up to the tier rate")
				total += tierSum
			end
			assert(math.abs(total - 1) < 1e-9, string.format("%s sums to 1 at luck %.2f (got %.6f)", banner.Title, luck, total))
		end
	end
end)

test("tiers are listed rarest first and match the banner rates", function()
	for _, banner in BANNERS do
		local tiers = HeroBannerOdds.Tiers(banner)
		assert(#tiers == banner.MaxStar, "one entry per tier")
		for i, t in tiers do
			assert(t.Tier == banner.MaxStar - i + 1, "rarest first")
			assert(math.abs(t.Rate - banner.Rates[t.Tier]) < 1e-12, "no luck keeps the base rate")
		end
	end
end)

test("pool tiers split their rate evenly", function()
	local exalted = HeroBannerOdds.Tiers(HeroCatalog.PermanentBanner)[HeroCatalog.PermanentBanner.MaxStar - 5 + 1]
	assert(exalted.Tier == 5 and #exalted.Heroes == 2, "Call of the Rift Exalted holds Ignis and Diran")
	assert(exalted.Heroes[1].Chance == exalted.Heroes[2].Chance, "even split")
	local ids = HeroBannerOdds.Heroes(HeroCatalog.LimitedBanner)
	assert(table.find(ids, "hero_valeria") and table.find(ids, "hero_archon"), "Valeria and Archon both listed")
	assert(table.find(HeroBannerOdds.Heroes(HeroCatalog.PermanentBanner), "hero_shurn"), "Shurn listed")
end)

test("every listed hero has a seed and appears once", function()
	for _, banner in BANNERS do
		local seen = {}
		for _, id in HeroBannerOdds.Heroes(banner) do
			assert(HeroCatalog.Seeds[id], "seed for " .. id)
			assert(not seen[id], id .. " listed once")
			seen[id] = true
		end
		assert(seen[banner.FeaturedHeroId or banner.HeroesByStar[banner.MaxStar]], "featured hero listed")
	end
end)

-- The Hero Index lists exactly HeroBannerOdds.Heroes(banner), so a seed missing from every banner
-- never shows in the Index (or on the summon screen).
test("every hero seed but the Battle Pass heroes can be pulled from a banner at its own rarity", function()
	local found = {}
	for _, banner in { HeroCatalog.PermanentBanner, HeroCatalog.LimitedBanner, HeroCatalog.MirrorBanner } do
		for _, t in HeroBannerOdds.Tiers(banner) do
			for _, h in t.Heroes do
				found[h.HeroId] = found[h.HeroId] or {}
				table.insert(found[h.HeroId], t.Tier)
			end
		end
	end
	for id, seed in HeroCatalog.Seeds do
		if seed.BannerOrigin == "BATTLE_PASS" then
			-- Battle Pass heroes (Liora) are granted by the pass, never pulled.
			assert(not found[id], id .. " is a Battle Pass hero and on no banner")
			continue
		end
		assert(found[id], id .. " is on a hero banner (Hero Index and summon screen)")
		assert(table.find(found[id], seed.Rarity), string.format("%s is pulled at its own rarity %d", id, seed.Rarity))
	end
end)

test("the Gilded Mirror drops only its five mirror heroes, one per tier 7-11", function()
	local banner = HeroCatalog.MirrorBanner
	local total = 0
	for _, t in HeroBannerOdds.Tiers(banner) do
		total += t.Rate
		if t.Tier < 7 then
			assert(t.Rate == 0, "no filler below Mythical")
		else
			assert(#t.Heroes == 1, "one hero per tier")
			local seed = HeroCatalog.Seeds[t.Heroes[1].HeroId]
			assert(seed.Mirror == true and seed.Rarity == t.Tier, t.Heroes[1].HeroId .. " is a mirror hero of tier " .. t.Tier)
		end
	end
	assert(math.abs(total - 1) < 1e-9, "rates sum to 1")
	assert(banner.FeaturedHeroId == "hero_rook", "Rook is featured")
end)

test("a new Master's first Call of the Rift ten-pull is Superior or better, below pity", function()
	local perm = HeroCatalog.PermanentBanner
	assert(perm.FirstTenPullMinTier == 4, "Superior")
	assert(perm.FirstTenPullMinTier > perm.TenPullMinTier, "raises the usual ten-pull floor")
	assert(perm.FirstTenPullMinTier < (perm.PityMinTier or 5), "never an Exalted gift, so pity is untouched")
	assert(#HeroBannerOdds.TierHeroes(perm, perm.FirstTenPullMinTier) > 0, "the guaranteed tier has a hero to award")
	assert(HeroCatalog.LimitedBanner.FirstTenPullMinTier == nil, "only Call of the Rift carries it")
end)

print(string.format("hero-banner-odds: %d passed", passed))
