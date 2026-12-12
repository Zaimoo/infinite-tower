--!strict
-- tests/forge.spec.luau
-- Authoritative unit and regression tests for Blacksmith Forge System:
--   1. 84-Weapon Catalog (6 archetypes x 7 rarity tiers x 2 variants)
--   2. Gold Gacha Summon Banner & 120-pull Hard Pity (Legendary+)
--   3. God's Blessing luck integration across 7 tiers
--   4. Baseline 50 inventory limits for Heroes & Artifacts
--   5. Artifact selling valuation formula
--   6. Universal 1★ summoned baseline and star promotion
--   7. Combat stat snapshots and high-tier scaling

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArtifactCatalog = require(ReplicatedStorage.Shared.Config.ArtifactCatalog)
local Balance = require(ReplicatedStorage.Shared.Config.StatBalance)
local RollLuck = require(ReplicatedStorage.Shared.Util.RollLuck)
local Promotion = require(ReplicatedStorage.Shared.Util.WeaponPromotion)
local Stats = require(ReplicatedStorage.Shared.Util.StatFormulas)
local Heroes = require(ReplicatedStorage.Shared.Config.HeroCatalog)

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		print("PASS " .. name)
	else
		print("FAIL " .. name .. ": " .. tostring(err))
		error(err)
	end
end

local function assertEqual(a: any, b: any, msg: string?)
	if a ~= b then
		error(string.format("%s: expected %s, got %s", msg or "Assertion failed", tostring(b), tostring(a)))
	end
end

-- 1. 84-Weapon Matrix Catalog Verification
test("84 master catalog weapons exist across 6 archetypes and 7 rarity tiers", function()
	local countsByType: { [string]: number } = {}
	local countsByTier: { [number]: number } = {}
	local totalSeeds = 0

	for id, seed in pairs(ArtifactCatalog.Seeds) do
		if seed.Variant ~= "Gildforged" then
			totalSeeds += 1
			countsByType[seed.Type] = (countsByType[seed.Type] or 0) + 1
			local tier = seed.RarityTier or 1
			countsByTier[tier] = (countsByTier[tier] or 0) + 1

			assert(seed.DisplayName and #seed.DisplayName > 0, id .. " missing DisplayName")
			assert(seed.Description and #seed.Description > 0, id .. " missing Description")
			assert(seed.Variant == "Standard" or seed.Variant == "Enhanced", id .. " invalid variant")
			assert(seed.RarityTier >= 1 and seed.RarityTier <= 7, id .. " invalid RarityTier")
		end
	end

	assertEqual(totalSeeds, 84, "Master catalog must have exactly 84 weapons")
	for _role, weaponType in pairs(ArtifactCatalog.ArchetypeWeaponType) do
		assertEqual(countsByType[weaponType], 14, string.format("Weapon type %s must have exactly 14 weapons (2 per tier)", weaponType))
	end
	for tier = 1, 7 do
		assertEqual(countsByTier[tier], 12, string.format("Rarity Tier %d must have exactly 12 weapons (6 archetypes x 2 variants)", tier))
	end
end)

test("Every (tier, archetype) pair has exactly 1 Standard and 1 Enhanced variant", function()
	for tier = 1, 7 do
		for _, weaponType in ipairs(ArtifactCatalog.ArchetypeTypes) do
			local std, enh = ArtifactCatalog.GetTierPair(tier, weaponType)
			assert(std ~= nil, string.format("Missing Standard variant for tier %d, type %s", tier, weaponType))
			assert(enh ~= nil, string.format("Missing Enhanced variant for tier %d, type %s", tier, weaponType))
			assertEqual(std.Variant, "Standard")
			assertEqual(enh.Variant, "Enhanced")
			assertEqual(std.StatMultiplier, 1.0, "Standard variant has 1.0x power multiplier")
			assertEqual(enh.StatMultiplier, 1.20, "Enhanced variant has 1.20x power multiplier")
			assert(enh.SpeedBonusAdditive > 0, "Enhanced variant has positive additive attack speed bonus")
		end
	end
end)

-- 2. Class Restrictions
test("Each archetype equips exactly one weapon type", function()
	local expected = {
		Vanguard = "SWORD_SHIELD",
		Striker = "DAGGERS",
		Marksman = "BOW",
		Berserker = "AXE",
		Scholar = "STAFF",
		Healer = "TOME",
	}
	local weaponTypes = { "SWORD_SHIELD", "DAGGERS", "BOW", "AXE", "STAFF", "TOME" }
	for role, allowedType in pairs(expected) do
		for _, weaponType in ipairs(weaponTypes) do
			assertEqual(ArtifactCatalog.CanHeroEquip(role, weaponType :: any), weaponType == allowedType, role .. " / " .. weaponType)
		end
		assert(not ArtifactCatalog.CanHeroEquip(role, "RING" :: any), role .. " cannot equip RING")
		assert(not ArtifactCatalog.CanHeroEquip(role, "SHIELD" :: any), role .. " cannot equip SHIELD")
		assert(not ArtifactCatalog.CanHeroEquip(role, "SWORD" :: any), role .. " cannot equip legacy SWORD")
	end
end)

test("All 84 weapons appear in CatalogOrder", function()
	assertEqual(#ArtifactCatalog.CatalogOrder, 84, "CatalogOrder must contain all 84 items")
	local seen = {}
	for _, id in ipairs(ArtifactCatalog.CatalogOrder) do
		assert(ArtifactCatalog.Seeds[id] ~= nil, "CatalogOrder references unknown seed: " .. tostring(id))
		assert(not seen[id], "Duplicate id in CatalogOrder: " .. tostring(id))
		seen[id] = true
	end
end)

-- 3. Open Forge Free Rerolls, Relic-Floor Scaled Gold Pricing & Uncapped Roll Luck
test("Open Forge uses free rerolls, Relic-floor Gold pricing, and no pity counters", function()
	local banner = ArtifactCatalog.Banner
	assert(banner ~= nil, "ArtifactCatalog.Banner missing")
	assertEqual(banner.Currency, "Gold", "Pedestal purchase currency is Gold")
	assert(banner.Cost1X == nil and banner.Cost10X == nil, "Legacy 1X/10X Gold banner prices removed")
	assert(banner.MaxPity == nil and ArtifactCatalog.GetPityRemaining == nil, "Legacy Forge pity counters removed")

	-- Relic-floor milestone progression: each tier is strictly pricier, and Enhanced is ~1.30x Standard
	local prevStd = 0
	for tier = 1, 7 do
		local stdCost = ArtifactCatalog.RarityStandardPedestalCost[tier]
		local enhCost = ArtifactCatalog.RarityEnhancedPedestalCost[tier]
		assert(stdCost > prevStd, string.format("Tier %d Standard cost %d must exceed previous %d", tier, stdCost, prevStd))
		assert(enhCost > stdCost, string.format("Tier %d Enhanced cost %d must exceed Standard %d", tier, enhCost, stdCost))
		prevStd = stdCost
	end

	-- Spot-check GetPedestalCost against Standard / Enhanced table values
	local std1, enh1 = ArtifactCatalog.GetTierPair(1, "SWORD_SHIELD")
	assert(std1 and enh1)
	assertEqual(ArtifactCatalog.GetPedestalCost(std1), ArtifactCatalog.RarityStandardPedestalCost[1], "Common Standard pedestal cost")
	assertEqual(ArtifactCatalog.GetPedestalCost(enh1), ArtifactCatalog.RarityEnhancedPedestalCost[1], "Common Enhanced pedestal cost")
	assertEqual(ArtifactCatalog.GetPedestalCost(std1.TemplateId), ArtifactCatalog.GetPedestalCost(std1), "GetPedestalCost accepts templateId string")
end)

test("Open Forge base rarity rates sum to 1.0 and uncapped RollLuck lifts upper tiers", function()
	local rates = ArtifactCatalog.RollRates
	assertEqual(#rates, 7, "RollRates define 7 rarity tiers")
	local sum = 0
	for _, r in ipairs(rates) do sum += r end
	assert(math.abs(sum - 1.0) < 1e-6, "Base roll rates must sum to 1.0")

	local boosted = RollLuck.ApplyLuck(rates, 2.5)
	local boostedSum = 0
	for _, r in ipairs(boosted) do
		assert(r > 0 and r < 1, "Every tier probability remains in (0, 1)")
		boostedSum += r
	end
	assert(math.abs(boostedSum - 1.0) < 1e-6, "Boosted roll rates must sum to 1.0")
	assert(boosted[1] < rates[1], "Common tier shrinks as Roll Luck grows")
	assert(boosted[7] > rates[7], "Mythical tier rises with Roll Luck")
end)

-- 4. Baseline 50 Inventory Capacity Limits
test("Baseline inventory capacity for Heroes and Artifacts is 50", function()
	assertEqual(Balance.MaxHeroInventory, 50, "MaxHeroInventory must be 50")
	assertEqual(Balance.MaxArtifactInventory, 50, "MaxArtifactInventory must be 50")
end)

test("Promotion donors are any 1-star weapon of the same rarity tier (economy Step 6, Option A)", function()
	local target = { Type = "BOW", Rarity = 5, Star = 2 }
	assert(Promotion.IsDonorFor(target, { Type = "BOW", Rarity = 5, Star = 1 }), "1-star, same tier and type")
	assert(Promotion.IsDonorFor(target, { Type = "STAFF", Rarity = 5, Star = 1 }), "different weapon type allowed")
	assert(Promotion.IsDonorFor(target, { Type = "SWORD_SHIELD", Rarity = 5, Star = 1 }), "vanguard weapon for bow allowed")
	assert(Promotion.IsDonorFor(target, { Type = "DAGGERS", Rarity = 5, Star = 1 }), "striker weapon for bow allowed")
	assert(not Promotion.IsDonorFor(target, { Type = "BOW", Rarity = 4, Star = 1 }), "lower tier")
	assert(not Promotion.IsDonorFor(target, { Type = "BOW", Rarity = 5, Star = 2 }), "2-star donors are no longer accepted")
	assert(not Promotion.IsDonorFor(target, target), "itself")
	local std, enh = ArtifactCatalog.GetTierPair(5, "BOW")
	assert(std and enh)
	assert(Promotion.IsDonorFor({ Type = std.Type, Rarity = std.RarityTier, Star = 1 }, { Type = enh.Type, Rarity = enh.RarityTier, Star = 1 }), "the other variant")
end)

-- 5. Artifact Selling Valuation
test("Artifact sell price calculates accurately across all 7 tiers and star levels", function()
	assertEqual(ArtifactCatalog.CalculateSellPrice(1, 1), 100)
	assertEqual(ArtifactCatalog.CalculateSellPrice(1, 2), 150)
	assertEqual(ArtifactCatalog.CalculateSellPrice(1, 3), 200)
	assertEqual(ArtifactCatalog.CalculateSellPrice(2, 1), 250)
	assertEqual(ArtifactCatalog.CalculateSellPrice(3, 1), 600)
	assertEqual(ArtifactCatalog.CalculateSellPrice(3, 3), 1200)
	assertEqual(ArtifactCatalog.CalculateSellPrice(4, 1), 1500)
	assertEqual(ArtifactCatalog.CalculateSellPrice(5, 1), 5000)
	assertEqual(ArtifactCatalog.CalculateSellPrice(6, 1), 12000)
	assertEqual(ArtifactCatalog.CalculateSellPrice(7, 1), 40000)
	assertEqual(ArtifactCatalog.CalculateSellPrice(7, 7), 160000) -- 40,000 * (1 + 0.5 * 6)
end)

test("Selling a pedestal weapon is strictly under 20% of its Gold purchase cost across every tier", function()
	for tier = 1, 7 do
		local sell1 = ArtifactCatalog.CalculateSellPrice(tier, 1)
		local buyStd = ArtifactCatalog.RarityStandardPedestalCost[tier]
		local buyEnh = ArtifactCatalog.RarityEnhancedPedestalCost[tier]
		assert(sell1 < 0.20 * buyStd, string.format("tier %d sell %d must stay under 20%% of Standard buy %d", tier, sell1, buyStd))
		assert(sell1 < 0.20 * buyEnh, string.format("tier %d sell %d must stay under 20%% of Enhanced buy %d", tier, sell1, buyEnh))
	end
end)

test("Every rarity tier and weapon type has both a Standard and an Enhanced weapon", function()
	for tier = 1, 7 do
		for _, weaponType in ipairs(ArtifactCatalog.ArchetypeTypes) do
			local std, enh = ArtifactCatalog.GetTierPair(tier, weaponType)
			assert(std and not std.IsHighStat, string.format("tier %d %s lacks a Standard weapon", tier, weaponType))
			assert(enh and enh.IsHighStat, string.format("tier %d %s lacks an Enhanced weapon", tier, weaponType))
		end
	end
end)

-- 6. Weapon Star Progression & Fodder Rules
test("Weapon star progression replaces enhancement and ignores legacy fields", function()
	local p, speed = ArtifactCatalog.CalculateEffectiveStats(7, 7, 0, "art_blade_of_the_rift")
	assertEqual(p, 112000)
	assertEqual(speed, 0.30)

	local legacy = ArtifactCatalog.CalculateEffectiveStats(7, 7, 999, "art_blade_of_the_rift")
	assertEqual(legacy, p)

	assertEqual(ArtifactCatalog.MaxStars, 7)
	assertEqual(ArtifactCatalog.GetFodderRequirement(6), 6)
	assertEqual(ArtifactCatalog.GetFodderRequirement(7), 0)
end)

test("Enhanced variants provide 20 percent higher power and additive speed", function()
	local stdPower, stdSpeed = ArtifactCatalog.CalculateEffectiveStats(1, 5, nil, "art_paladin_claymore")
	local enhPower, enhSpeed = ArtifactCatalog.CalculateEffectiveStats(1, 5, nil, "art_aegis_of_valor")
	assertEqual(enhPower, math.round(stdPower * 1.20))
	assert(enhSpeed > stdSpeed, "Enhanced weapon has higher attack speed")
end)

local function fixture()
	local p = {
		Currencies = { Gold = 300000, Gems = 1000 },
		Heroes = {},
		Artifacts = {
			target = { TemplateId = "art_astral_executioner", Type = "SWORD_SHIELD", Star = 6, Rarity = 7, Level = 999 },
		},
	}
	local types = { "SWORD_SHIELD", "DAGGERS", "BOW", "AXE", "STAFF", "TOME" }
	local donors = {}
	for i = 1, 6 do
		local id = "donor" .. i
		-- Alternate weapon types across archetypes: any type is valid as long as the rarity matches and it is 1-star.
		local templateId = if i % 2 == 0 then "art_genesis_worldbreaker" else "art_astral_executioner"
		p.Artifacts[id] = { TemplateId = templateId, Type = types[i] or "SWORD_SHIELD", Star = 1, Rarity = 7 }
		table.insert(donors, id)
	end
	return p, donors
end

test("Six-donor final promotion preserves rarity and commits exact resources once", function()
	local p, d = fixture()
	p.Currencies.Gold = 50000 + Balance.WeaponPromotionCost(6, 7).Gold
	local target = p.Artifacts.target
	local ok, _, star = Promotion.Promote(p, "target", d)
	assert(ok)
	assertEqual(star, 7)
	assertEqual(target.Rarity, 7)
	assertEqual(target.Level, 999)
	assertEqual(p.Currencies.Gold, 50000)
	assertEqual(p.Currencies.Gems, 500)
	for _, id in ipairs(d) do assert(p.Artifacts[id] == nil) end
	assert(not Promotion.Promote(p, "target", d))
	assertEqual(p.Currencies.Gold, 50000)
end)

test("Every promotion step charges exactly once and retains identity, rarity and speed", function()
	for star = 1, 6 do
		local p, d = fixture()
		p.Artifacts.target.Star = star
		for i = 6, star + 1, -1 do d[i] = nil end
		local rule = Balance.WeaponPromotionCost(star, 7)
		p.Currencies.Gold = 300000 + rule.Gold
		local before = p.Artifacts.target
		local ok = Promotion.Promote(p, "target", d)
		assert(ok)
		assert(p.Artifacts.target == before)
		assertEqual(before.Star, star + 1)
		assertEqual(before.Rarity, 7)
		assertEqual(p.Currencies.Gold, 300000)
		assertEqual(p.Currencies.Gems, 1000 - rule.Gems)
		local _, speed = ArtifactCatalog.CalculateEffectiveStats(before.Star, before.Rarity)
		assertEqual(speed, 0.3)
		assert(not Promotion.Promote(p, "target", d))
		assertEqual(p.Currencies.Gold, 300000)
	end
end)

test("Malformed, stale, protected and insufficient promotions reject without mutation", function()
	for _, change in ipairs({
		function(_p, d) d[6] = d[1] end,
		function(_p, d) d[6] = "target" end,
		function(_p, d) d[6] = "foreign" end,
		function(_p, d) d[6] = nil end,
		function(_p, d) d[7] = "extra" end,
		function(_p, d) d.fake = "donor1" end,
		function(p, _d) p.Artifacts.donor1.Locked = true end,
		function(p, _d) p.Artifacts.donor1.EquippedHeroUUID = "hero" end,
		function(p, _d) p.Heroes.hero = { EquippedArtifactUUID = "donor1" } end,
		function(p, _d) p.Artifacts.donor1.Star = 2 end,
		function(p, _d) p.Artifacts.donor1.Rarity = 6 end,
		function(p, _d) p.Currencies.Gold = 0 end,
		function(p, _d) p.Currencies.Gems = 0 end,
		function(p, _d) p.Artifacts.target.Star = 0 / 0 end,
	}) do
		local p, d = fixture()
		change(p, d)
		local gold, gems = p.Currencies.Gold, p.Currencies.Gems
		local ok = Promotion.Promote(p, "target", d)
		assert(not ok)
		assertEqual(p.Currencies.Gold, gold)
		assertEqual(p.Currencies.Gems, gems)
		assert(p.Artifacts.donor1 ~= nil)
		assertEqual(p.Artifacts.target.Rarity, 7)
	end
end)

test("Vanguard mythical artifact can be promoted using striker mythical artifact with same stars", function()
	local p = {
		Currencies = { Gold = 50000, Gems = 500 },
		Heroes = {},
		Artifacts = {
			target_vanguard = { TemplateId = "art_genesis_worldbreaker", Type = "SWORD_SHIELD", Star = 1, Rarity = 7 },
			donor_striker = { TemplateId = "art_void_reapers", Type = "DAGGERS", Star = 1, Rarity = 7 },
		},
	}
	local ok, msg, star = Promotion.Promote(p, "target_vanguard", { "donor_striker" })
	assert(ok, "Promotion with striker daggers for vanguard sword should succeed: " .. tostring(msg))
	assertEqual(star, 2)
	assert(p.Artifacts.donor_striker == nil, "Donor striker weapon consumed")
	assertEqual(p.Artifacts.target_vanguard.Star, 2)
end)

test("Promotion fails if a donor is above 1 star", function()
	local p = {
		Currencies = { Gold = 50000, Gems = 500 },
		Heroes = {},
		Artifacts = {
			target_vanguard = { TemplateId = "art_genesis_worldbreaker", Type = "SWORD_SHIELD", Star = 1, Rarity = 7 },
			donor_striker = { TemplateId = "art_void_reapers", Type = "DAGGERS", Star = 2, Rarity = 7 },
		},
	}
	local ok, msg = Promotion.Promote(p, "target_vanguard", { "donor_striker" })
	assert(not ok, "Promotion should fail when the donor is not 1-star")
end)

test("All hero/weapon tiers are finite, monotonic and independent of legacy levels", function()
	for id, seed in pairs(Heroes.Seeds) do
		if seed.Mirror then continue end -- mirror heroes copy another hero (mirror.spec.luau)
		local hero = { TemplateId = id, Stars = 5, Level = 50, QualityScalar = 1, CurrentStamina = 100 }
		for r = 1, 16 do
			local last = 0
			for star = 1, 7 do
				local artifact = { TemplateId = "art_iron_broadsword", Rarity = r, Star = star, Level = 10000 }
				local v = Stats.GetCombatSnapshot(hero, artifact)
				assert(v.AttackDamage > last)
				last = v.AttackDamage
				assert(v.AttackSpeed <= 5)
				assertEqual(v.MovementSpeed, 20)
				local expectedPower = Balance.RarityPower[r] * Balance.WeaponStarMultipliers[star]
				local growth = 1.5 ^ 4 * 1.08 ^ 49 * Balance.HeroRarityCombat(seed.Rarity)
				assertEqual(v.AttackDamage, math.round(seed.BaseATK_1Star * 1 * growth * (1 + expectedPower / 40) * 1))
				assert(math.abs(v.AttackSpeed - (1 + Balance.RaritySpeed[r]) / seed.AttackInterval) < 1e-9)
				assertEqual(v.Health, math.round(seed.BaseHP_1Star * 1 * growth * (1 + expectedPower / Balance.WeaponHPDivisor) * 1))
			end
		end
	end
end)

test("Low-quality mixed squad exceeds one billion DPS at 75 percent uptime", function()
	local total = 0
	for _, id in ipairs({ "hero_han", "hero_jenna", "hero_aaron", "hero_velkist", "hero_eolka" }) do
		-- Han here is one summoned while he was Common: owned heroes keep their saved rarity.
		local h = { TemplateId = id, Rarity = if id == "hero_han" then 1 else nil, Stars = 7, Level = 70, QualityScalar = 0.9, CurrentStamina = 100 }
		local v = Stats.GetCombatSnapshot(h, { Star = 7, Rarity = 7 })
		total += v.DPS
	end
	-- 6,952,335,172 before economy Step 4 raised Aaron's seed (ATK 28 -> 36).
	assert(math.abs(total * 0.75 - 7197538348.05) < 2)
	assert(total * 0.75 > 1e9)
	assertEqual(Balance.GetFloorStats(50, "BOSS").MaxHP, 12908996447831)
end)

test("Legacy trait and imprint fields cannot restore retired stat bonuses", function()
	local hero = { TemplateId = "hero_han", Stars = 5, Level = 50, QualityScalar = 1, CurrentStamina = 100 }
	local clean = Stats.GetCombatSnapshot(hero, { Star = 7, Rarity = 7 })
	hero.PassiveTrait = "Blood Pact"
	hero.TraitATKBonus = 100
	hero.TraitHPBonus = 100
	hero.InheritedImprints = { melee_memory = 3 }
	local legacy = Stats.GetCombatSnapshot(hero, { Star = 7, Rarity = 7, Level = 999 }, false, true)
	assertEqual(legacy.AttackDamage, clean.AttackDamage)
	assertEqual(legacy.Health, clean.Health)
	assertEqual(legacy.AttackSpeed, clean.AttackSpeed)
end)

test("Formatting supports damage and health above unsigned 32-bit range", function()
	assertEqual(Balance.Format(110844632813), "110.84B")
	assertEqual(Balance.Format(0 / 0), "0")
end)

print("All Forge spec tests passed successfully!")

test("Promotion Gold scales with rarity for weapons and heroes; donors and Gems do not", function()
	assertEqual(Balance.RarityGoldFactor(1), 1)
	assertEqual(Balance.RarityGoldFactor(6), 25)
	assertEqual(Balance.RarityGoldFactor(7), 60)
	assertEqual(Balance.RarityGoldFactor(11), 60)
	assertEqual(Balance.RarityGoldFactor(nil), 1)
	for star = 1, 6 do
		local base = Balance.WeaponPromotionCosts[star]
		local mythic = ArtifactCatalog.GetStarPromotionCost(star, 7)
		assertEqual(mythic.Gold, base.Gold * 60)
		assertEqual(mythic.Donors, base.Donors)
		assertEqual(mythic.Gems, base.Gems)
		assertEqual(ArtifactCatalog.GetStarPromotionCost(star, 1).Gold, base.Gold)
	end
	assert(ArtifactCatalog.GetStarPromotionCost(7, 7) == nil)
	assertEqual(Stats.GetPromotionGoldCost(6, 7), 75000000)
	assertEqual(Stats.GetPromotionGoldCost(6, 6), 31250000)
	assertEqual(Stats.GetPromotionGoldCost(1, 1), 1500)
	-- A Common weapon is charged its base price; a Mythical one cannot be promoted on a Common budget.
	local p, d = fixture()
	p.Artifacts.target.Star = 1
	for _, donorId in ipairs(d) do p.Artifacts[donorId].Star = 1 end
	for i = 6, 2, -1 do d[i] = nil end
	p.Currencies.Gold = 500
	assert(not Promotion.Promote(p, "target", d), "Mythical 1★ costs 30,000 Gold, not 500")
	p.Currencies.Gold = 30000
	assert(Promotion.Promote(p, "target", d))
	assertEqual(p.Currencies.Gold, 0)
end)

test("Hero Promotion Stones scale up with the hero's rarity tier", function()
	local factors = { 1, 1.25, 1.5, 2, 3, 4, 5 }
	for tier, factor in ipairs(factors) do
		assertEqual(Balance.RarityStoneFactor(tier), factor)
	end
	assertEqual(Balance.RarityStoneFactor(11), 5) -- mirror heroes use the Mythical factor
	assertEqual(Balance.RarityStoneFactor(nil), 1)
	-- A Common pays the base table; each tier above pays more, rounded up per step.
	assertEqual(Stats.GetPromotionStoneCost(1, 1), 1)
	assertEqual(Stats.GetPromotionStoneCost(1, 2), 2)
	assertEqual(Stats.GetPromotionStoneCost(6, 1), 85)
	assertEqual(Stats.GetPromotionStoneCost(6, 3), 128)
	assertEqual(Stats.GetPromotionStoneCost(6, 7), 425)
	assertEqual(Stats.GetPromotionStoneCost(7, 1), 9999999)
	local totals = {}
	for tier = 1, 7 do
		local total = 0
		for star = 1, 6 do
			local cost = Stats.GetPromotionStoneCost(star, tier)
			if tier > 1 then assert(cost >= Stats.GetPromotionStoneCost(star, tier - 1), "stone cost fell with rarity") end
			total += cost
		end
		totals[tier] = total
	end
	assertEqual(totals[1], 155)
	assertEqual(totals[7], 775)
	for tier = 2, 7 do assert(totals[tier] > totals[tier - 1], "full path did not rise with rarity at tier " .. tier) end
end)
