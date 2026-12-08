--!strict
-- tests/banner-fairness.spec.luau
-- Economy Step 10 (E3, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §13): with EconomyTuning BannerSoftPity on, the
-- hero banners use the model's FairRates, Legendary+ odds ramp from pull 90 (Call of the Rift) and 75 (A Star's Arrival)
-- towards 50% before hard pity, and every Legendary+ hit on A Star's Arrival is a 50/50 for Astrea. WishlistSpark banks a
-- pick of any Call of the Rift Exalted or Mythical every N pulls (schema 14 saves the counter and the choice).
-- Off, the live banners are unchanged.
local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local HeroCatalog = require(nodes["ReplicatedStorage.Shared.Config.HeroCatalog"])
local Fair = require(nodes["ReplicatedStorage.Shared.Util.BannerFairness"])
local Odds = require(nodes["ReplicatedStorage.Shared.Util.HeroBannerOdds"])
local Migrations = require(nodes["ServerScriptService.Core.ProfileMigrations"])

local Perm, Lim = HeroCatalog.PermanentBanner, HeroCatalog.LimitedBanner
local passed, failed = 0, 0
local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
	Tuning.Override("BannerSoftPity", nil)
	Tuning.Override("WishlistSpark", nil)
end
local function near(a: number, b: number, eps: number?): boolean return math.abs(a - b) < (eps or 1e-9) end
local function sum(t: { number }, from: number?, to: number?): number
	local s = 0
	for i = from or 1, to or #t do s += t[i] end
	return s
end

test("Off: live rates, no soft pity, no 50/50 on every hit, no Wishlist Spark", function()
	assert(Tuning.Default("BannerSoftPity") == false and Tuning.Default("WishlistSpark") == 0)
	assert(Fair.Rates(Perm) == Perm.Rates and Fair.Rates(Lim) == Lim.Rates)
	assert(Fair.SoftPityStart(Perm) == nil and Fair.SoftPityRates(Perm.Rates, Perm, 110) == Perm.Rates)
	assert(not Fair.Featured5050(Lim) and Fair.SparkPulls() == 0)
	assert(near(Odds.Tiers(Lim)[1].Rate, Lim.Rates[7]), "odds window shows the live Astrea rate")
end)

test("On: FairRates are the model's v3 rates and sum to 1", function()
	Tuning.Override("BannerSoftPity", true)
	local p, l = Fair.Rates(Perm), Fair.Rates(Lim)
	assert(near(sum(p), 1) and near(sum(l), 1))
	assert(near(p[5], 0.0040) and near(p[7], 0.0005) and near(l[5], 0.0130) and near(l[7], 0.0008))
	assert(Fair.SoftPityStart(Perm) == 90 and Fair.SoftPityStart(Lim) == 75)
	assert(Fair.Featured5050(Lim) and not Fair.Featured5050(Perm))
end)

test("On: soft pity ramps Legendary+ from the start pull and stops at hard pity", function()
	Tuning.Override("BannerSoftPity", true)
	local base = Fair.Rates(Perm)
	local hi = sum(base, 5)
	assert(Fair.SoftPityRates(base, Perm, 89) == base, "no ramp before pull 90")
	local at90 = Fair.SoftPityRates(base, Perm, 90)
	assert(near(sum(at90), 1) and near(sum(at90, 5), hi + 0.42 / 30), "pull 90: one step of the 30-pull ramp")
	assert(near(at90[7] / at90[5], base[7] / base[5]) and near(at90[1] / at90[2], base[1] / base[2]), "bands keep their proportions")
	local at119 = Fair.SoftPityRates(base, Perm, 119)
	assert(near(sum(at119, 5), math.min(0.5, hi + 0.42 * 30 / 30)), "capped at 50%")
	assert(Fair.SoftPityRates(base, Perm, 120) == base, "hard pity forces the tier instead")
	local lim = Fair.Rates(Lim)
	assert(near(sum(Fair.SoftPityRates(lim, Lim, 87), 5), sum(lim, 5) + 0.42 * 13 / 25), "A Star's Arrival ramps over 25 pulls")
end)

test("On: a Legendary+ hit on A Star's Arrival is a 50/50 for Astrea", function()
	Tuning.Override("BannerSoftPity", true)
	local rates = Fair.Rates(Lim)
	assert(select(1, Fair.ResolveExalted(Lim, rates, true, 0.99, 0.5)) == 7, "a lost 50/50 guarantees the featured hero")
	local tier, featured = Fair.ResolveExalted(Lim, rates, false, 0.3, 0.5)
	assert(tier == 7 and featured, "coin < 0.5 wins")
	local share6 = rates[6] / (rates[5] + rates[6])
	assert(select(1, Fair.ResolveExalted(Lim, rates, false, 0.7, share6 - 1e-6)) == 6)
	tier, featured = Fair.ResolveExalted(Lim, rates, false, 0.7, share6 + 1e-6)
	assert(tier == 5 and not featured)
	-- The odds window discloses the fresh-50/50 split: Astrea holds half of the Legendary+ share.
	local tiers = Odds.Tiers(Lim)
	local total = 0
	for _, t in tiers do total += t.Rate end
	assert(near(total, 1) and near(tiers[1].Rate, 0.5 * sum(rates, 5)), "Astrea is half the Legendary+ share")
end)

test("On: Legendary+ arrives sooner (Monte Carlo, Call of the Rift)", function()
	local function meanPulls(on: boolean): number
		Tuning.Override("BannerSoftPity", on)
		local rng = Random.new(7)
		local total, trials = 0, 3000
		for _ = 1, trials do
			local pull = 0
			while true do
				pull += 1
				if pull >= Perm.MaxPity then break end
				local r = Fair.SoftPityRates(Fair.Rates(Perm), Perm, pull)
				if rng:NextNumber() < sum(r, 5) then break end
			end
			total += pull
		end
		return total / trials
	end
	local off, on = meanPulls(false), meanPulls(true)
	assert(on < off - 5 and on > 60 and on < 95, string.format("mean pulls to Legendary+ %.1f -> %.1f", off, on))
end)

test("Wishlist Spark: choices, counter and repair", function()
	local choices = Fair.WishlistChoices()
	assert(choices[1] == "hero_han" and table.find(choices, "hero_edis") and table.find(choices, "hero_vane") and #choices == 3)
	assert(not Fair.IsWishlistChoice("hero_astrea") and not Fair.IsWishlistChoice("hero_ignis") and not Fair.IsWishlistChoice(5))
	local profile: any = { WishlistSpark = { Pulls = -4, Selections = 0 / 0, Choice = "hero_gide" } }
	local state = Fair.EnsureWishlist(profile)
	assert(state.Pulls == 0 and state.Selections == 0 and state.Choice == "hero_han", "damaged state repaired")
	assert(Fair.AddWishlistPulls(state, 10, 0) == 0 and state.Pulls == 0, "off: nothing counts")
	Tuning.Override("WishlistSpark", 300)
	assert(Fair.SparkPulls() == 300)
	for _ = 1, 29 do assert(Fair.AddWishlistPulls(state, 10, Fair.SparkPulls()) == 0) end
	assert(state.Pulls == 290)
	assert(Fair.AddWishlistPulls(state, 10, 300) == 1 and state.Pulls == 0 and state.Selections == 1, "pull 300 banks a pick")
	state.Pulls = 295
	assert(Fair.AddWishlistPulls(state, 610, 300) == 3 and state.Pulls == 5 and state.Selections == 4)
end)

test("Schema 14 adds the Wishlist Spark to an old save", function()
	assert(Migrations.CurrentSchema >= 14)
	local old: any = { SchemaVersion = 13 }
	Migrations.ToV14(old)
	assert(old.SchemaVersion == 14 and old.WishlistSpark.Pulls == 0 and old.WishlistSpark.Choice == "hero_han")
	old.WishlistSpark.Pulls = 120
	Migrations.ToV14(old)
	assert(old.WishlistSpark.Pulls == 120, "idempotent")
end)

print(string.format("banner-fairness: %d passed, %d failed", passed, failed))
assert(failed == 0, "banner-fairness spec failed")
