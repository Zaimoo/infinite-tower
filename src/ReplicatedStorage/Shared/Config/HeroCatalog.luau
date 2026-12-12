--!strict
-- ReplicatedStorage/Shared/Config/HeroCatalog.luau
-- Authoritative Hero Seed & Banner Configuration
-- Features:
--   1. Permanent Banner: "Call of the Rift" (rarity tiers 1-7; HeroesPoolByStar lists every hero of a tier)
--   2. Limited Time Banner: "A Star's Arrival" (rarity tiers 1-7; tiers 1-4 hold 4/2/2/2 heroes,
--      docs/hero-roster-expansion-concept.md)
--   3. Inherent hero rarity (Phase 4 §7): fixed per template, multiplies base stats only.
--      Every hero is summoned at 1★ (BaseStar); its rarity factor carries the power its tier used to get from stars.

export type HeroSeed = {
	HeroId: string,
	DisplayName: string,
	BannerOrigin: "STANDARD" | "WORLD_BOSS" | "LIMITED" | "PREMIUM" | "BATTLE_PASS", -- BATTLE_PASS: on no banner, granted by the pass
	Mirror: boolean?, -- The Gilded Mirror: no stats of its own, copies the best normal hero (StatFormulas)
	DropWeight: number, -- Relative weight within tier
	BaseStar: number, -- summon star; 1 for every hero
	Rarity: number, -- Inherent rarity tier (1 Common .. 7 Mythical at launch); never changes
	Archetype: "Vanguard" | "Striker" | "Marksman" | "Berserker" | "Healer" | "Scholar",
	BaseHP_1Star: number,
	BaseATK_1Star: number,
	NativeHP: number,
	NativeATK: number,
	AttackInterval: number,
	MovementSpeed: number?,
	AttackRange: number,
	BaseLabor_1Star: number,
	NativeLabor: number,
	PreferredFacility: string,
	Color: Color3,
}

local StatBalance = require(game:GetService("ReplicatedStorage").Shared.Config.StatBalance)

local HeroCatalog = {}

--============================================================================
-- BANNER CONFIGURATIONS
--============================================================================

HeroCatalog.PermanentBanner = {
	BannerId = "banner_call_of_the_rift",
	Title = "CALL OF THE RIFT",
	Subtitle = "7-STAR PERMANENT HERO BANNER",
	MaxStar = 7,
	MaxPity = 120,
	PityMinTier = 5, -- hard pity guarantees a Legendary or better hero (Ignis, Edis or Han)
	Cost1X = 100,
	Cost10X = 900,
	TenPullMinTier = 3, -- every 10-pull includes a Rare or better hero
	-- Retuned with the 100-gem relic economy: hours of play per copy match the old rates at the higher income.
	Rates = {
		[1] = 0.7514, -- 75.14% Common (Gide, Shurn, Bram or Kestrel)
		[2] = 0.1800, -- 18.0% Uncommon (Aaron or Corvin)
		[3] = 0.0470, -- 4.7% Rare (Catio or Tamsin)
		[4] = 0.0165, -- 1.65% Superior (Aeli or Orin)
		[5] = 0.0033, -- 0.33% Legendary (Ignis or Diran)
		[6] = 0.0015, -- 0.15% Exalted (Edis or Vane): the tier's heroes split its rate evenly
		-- 0.03% Mythical Han: the same Gems per copy as Astrea on A Star's Arrival (0.06% at twice the price).
		[7] = 0.0003,
	},
	-- Economy Step 10 (BannerSoftPity, BannerFairness): the rates in force while the key is on, and the soft-pity
	-- ramp that starts at this pull. Legendary+ 0.60% (live 0.51%), Mythical Han 0.05%.
	FairRates = { 0.7420, 0.1840, 0.0500, 0.0180, 0.0040, 0.0015, 0.0005 },
	SoftPityStart = 90,
	HeroesByStar = {
		[1] = "hero_gide",
		[2] = "hero_aaron",
		[3] = "hero_catio",
		[4] = "hero_aeli",
		[5] = "hero_diran",
		[6] = "hero_edis",
		[7] = "hero_han",
	},
	-- A tier's rate is split evenly between its heroes (HeroBannerOdds, DataManager).
	HeroesPoolByStar = {
		[1] = { "hero_gide", "hero_shurn", "hero_bram", "hero_kestrel" },
		[2] = { "hero_aaron", "hero_corvin" },
		[3] = { "hero_catio", "hero_tamsin" },
		[4] = { "hero_aeli", "hero_orin" },
		[5] = { "hero_ignis", "hero_diran" },
		[6] = { "hero_edis", "hero_vane" },
	},
}

HeroCatalog.LimitedBanner = {
	BannerId = "banner_a_stars_arrival",
	Title = "A STAR'S ARRIVAL",
	Subtitle = "7-STAR LIMITED RATE-UP EVENT",
	MaxStar = 7,
	MaxPity = 100,
	PityMinTier = 5, -- hard pity guarantees a Legendary or better hero (Archon, Valeria, Solaris, Rhyman or Astrea)
	Cost1X = 200,
	Cost10X = 1800,
	TenPullMinTier = 3, -- every 10-pull includes a Rare or better hero
	FeaturedHeroId = "hero_astrea",
	-- The 200-gem price does most of the offsetting; these rates are a light trim on top.
	Rates = {
		[1] = 0.6114, -- 61.14% Common (Jenna, Pell, Mira or Wren)
		[2] = 0.2400, -- 24.0% Uncommon (Velkist or Draxen)
		[3] = 0.0950, -- 9.5% Rare (Eolka or Lyra)
		[4] = 0.0380, -- 3.8% Superior (Morrigan or Celeste)
		[5] = 0.0120, -- 1.2% Legendary (Archon or Valeria)
		[6] = 0.0030, -- 0.30% Exalted (Solaris or Rhyman): the tier's heroes split its rate evenly
		[7] = 0.0006, -- 0.06% Mythical Astrea (Featured)
	},
	-- Economy Step 10 (BannerSoftPity, BannerFairness): the rates in force while the key is on, and the soft-pity
	-- ramp start. There is no 50/50 and no guaranteed Astrea: she only comes from her own rate.
	FairRates = { 0.6000, 0.2450, 0.0980, 0.0400, 0.0130, 0.0032, 0.0008 },
	SoftPityStart = 75,
	HeroesByStar = {
		[1] = "hero_jenna",
		[2] = "hero_velkist",
		[3] = "hero_eolka",
		[4] = "hero_morrigan",
		[5] = "hero_archon",
		[6] = "hero_solaris",
		[7] = "hero_astrea",
	},
	HeroesPoolByStar = {
		[1] = { "hero_jenna", "hero_pell", "hero_mira", "hero_wren" },
		[2] = { "hero_velkist", "hero_draxen" },
		[3] = { "hero_eolka", "hero_lyra" },
		[4] = { "hero_morrigan", "hero_celeste" },
		[5] = { "hero_archon", "hero_valeria" },
		[6] = { "hero_solaris", "hero_rhyman" },
	},
}

-- The Gilded Mirror (docs/gilded-mirror-plan.md): a Robux-only banner of five mirror heroes, one per tier 7-11.
-- Every pull is one of the five, so tiers 1-6 are 0 (Rates stays a dense array for SummonLuck). Pull rules (ten-pull
-- floor, Spark) live in Util/MirrorBanner; purchases go through ShopConfig.Mirror and ShopService.
HeroCatalog.MirrorBanner = {
	BannerId = "banner_gilded_mirror",
	Title = "THE GILDED MIRROR",
	Subtitle = "PREMIUM MIRROR HERO BANNER",
	MaxStar = 11,
	RobuxOnly = true,
	TenPullMinTier = 9, -- every 10-pull includes Caspian or better
	SparkPulls = 80, -- after 80 pulls the Master picks any of the five
	-- A restricted player's purchase becomes Gems: 49.9 R$ a pull at the Gem store's 3 Gems per Robux.
	RestrictedGemsPerPull = 150,
	FeaturedHeroId = "hero_rook",
	Rates = { 0, 0, 0, 0, 0, 0,
		0.50, -- 50% Mythical Isabelle (110% mirror)
		0.28, -- 28% Transcendent Nyx (120%)
		0.14, -- 14% Ascendant Caspian (130%)
		0.06, -- 6% Ethereal Seraphine (140%)
		0.02, -- 2% Immortal Rook (150%, featured)
	},
	HeroesByStar = {
		[7] = "hero_isabelle",
		[8] = "hero_nyx",
		[9] = "hero_caspian",
		[10] = "hero_seraphine",
		[11] = "hero_rook",
	},
}

-- Legacy fallback drop rates
HeroCatalog.BannerDropRates = HeroCatalog.PermanentBanner.Rates

--============================================================================
-- HERO SEEDS
--============================================================================

HeroCatalog.Seeds = {
	-- ------------------------------------------------------------------------
	-- CALL OF THE RIFT (Permanent Banner: 1★ to 7★)
	-- ------------------------------------------------------------------------
	hero_gide = {
		HeroId = "hero_gide",
		DisplayName = "Gide",
		BannerOrigin = "STANDARD",
		DropWeight = 60.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Berserker",
		BaseHP_1Star = 340,
		BaseATK_1Star = 36,
		NativeHP = 340,
		NativeATK = 36,
		AttackInterval = 1.05,
		AttackRange = 6,
		BaseLabor_1Star = 18.0,
		NativeLabor = 18.0,
		PreferredFacility = "FACILITY_MARKET",
		Color = Color3.fromRGB(168, 142, 98),
	},
	hero_shurn = {
		HeroId = "hero_shurn",
		DisplayName = "Shurn",
		BannerOrigin = "STANDARD",
		DropWeight = 60.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Scholar",
		BaseHP_1Star = 220,
		BaseATK_1Star = 46,
		NativeHP = 220,
		NativeATK = 46,
		AttackInterval = 1.00,
		AttackRange = 28,
		BaseLabor_1Star = 18.0,
		NativeLabor = 18.0,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(215, 175, 105),
	},
	hero_han = {
		HeroId = "hero_han",
		DisplayName = "Han",
		BannerOrigin = "STANDARD",
		DropWeight = 0.1,
		BaseStar = 1,
		-- Mythical since the Han rework. He used to be the Common starter: Hans summoned before then keep
		-- their saved Common rarity (StatFormulas reads the hero's own Rarity first). Base stats are unchanged.
		Rarity = 7,
		Archetype = "Striker",
		BaseHP_1Star = 300,
		BaseATK_1Star = 40,
		NativeHP = 661944,
		NativeATK = 88259,
		AttackInterval = 0.85,
		AttackRange = 6,
		BaseLabor_1Star = 14.0,
		NativeLabor = 83.6,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(70, 155, 255),
	},
	hero_aaron = {
		HeroId = "hero_aaron",
		DisplayName = "Aaron",
		BannerOrigin = "STANDARD",
		DropWeight = 25.0,
		BaseStar = 1,
		Rarity = 2,
		Archetype = "Vanguard",
		BaseHP_1Star = 450,
		BaseATK_1Star = 36,
		NativeHP = 743,
		NativeATK = 46,
		AttackInterval = 1.00,
		AttackRange = 7,
		BaseLabor_1Star = 16.0,
		NativeLabor = 21.6,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(255, 155, 60),
	},
	hero_catio = {
		HeroId = "hero_catio",
		DisplayName = "Catio",
		BannerOrigin = "STANDARD",
		DropWeight = 10.0,
		BaseStar = 1,
		Rarity = 3,
		Archetype = "Berserker",
		BaseHP_1Star = 300,
		BaseATK_1Star = 38,
		NativeHP = 762,
		NativeATK = 65,
		AttackInterval = 0.95,
		AttackRange = 6,
		BaseLabor_1Star = 20.0,
		NativeLabor = 36.5,
		PreferredFacility = "FACILITY_MARKET",
		Color = Color3.fromRGB(255, 205, 75),
	},
	hero_diran = {
		HeroId = "hero_diran",
		DisplayName = "Diran",
		BannerOrigin = "STANDARD",
		DropWeight = 1.0,
		BaseStar = 1,
		Rarity = 5,
		Archetype = "Healer",
		BaseHP_1Star = 300,
		BaseATK_1Star = 44,
		NativeHP = 40356,
		NativeATK = 2959,
		AttackInterval = 0.90,
		AttackRange = 24,
		BaseLabor_1Star = 20.0,
		NativeLabor = 52.3,
		PreferredFacility = "FACILITY_GODS_BLESSING",
		Color = Color3.fromRGB(82, 188, 126),
	},
	hero_valeria = {
		HeroId = "hero_valeria",
		DisplayName = "Valeria",
		BannerOrigin = "LIMITED",
		DropWeight = 3.5,
		BaseStar = 1,
		Rarity = 5,
		Archetype = "Healer",
		BaseHP_1Star = 260,
		BaseATK_1Star = 18,
		NativeHP = 34975,
		NativeATK = 2421,
		AttackInterval = 1.25,
		AttackRange = 24,
		BaseLabor_1Star = 18.0,
		NativeLabor = 47.0,
		PreferredFacility = "FACILITY_GODS_BLESSING",
		Color = Color3.fromRGB(100, 232, 175),
	},
	hero_ignis = {
		HeroId = "hero_ignis",
		DisplayName = "Ignis",
		BannerOrigin = "STANDARD",
		DropWeight = 1.0,
		BaseStar = 1,
		Rarity = 5,
		Archetype = "Vanguard",
		BaseHP_1Star = 450,
		BaseATK_1Star = 40,
		NativeHP = 3335,
		NativeATK = 193,
		AttackInterval = 1.00,
		AttackRange = 8,
		BaseLabor_1Star = 16.0,
		NativeLabor = 53.1,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(255, 85, 40),
	},
	hero_edis = {
		HeroId = "hero_edis",
		DisplayName = "Edis Callen",
		BannerOrigin = "STANDARD",
		DropWeight = 0.5,
		BaseStar = 1,
		Rarity = 6,
		Archetype = "Striker",
		BaseHP_1Star = 320,
		BaseATK_1Star = 62,
		NativeHP = 174339,
		NativeATK = 33778,
		AttackInterval = 0.75,
		AttackRange = 6,
		BaseLabor_1Star = 16.0,
		NativeLabor = 63.2,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(214, 150, 82),
	},
	-- Valerius "Vane": a void archmage who outlived a wiped Master's account on the deep floors.
	-- Long reach and high ATK, traded for the frailest HP of the Exalteds.
	hero_vane = {
		HeroId = "hero_vane",
		DisplayName = "Vane",
		BannerOrigin = "STANDARD",
		DropWeight = 0.5,
		BaseStar = 1,
		Rarity = 6,
		Archetype = "Scholar",
		BaseHP_1Star = 220,
		BaseATK_1Star = 60,
		NativeHP = 119856,
		NativeATK = 32688,
		AttackInterval = 1.00,
		AttackRange = 32,
		BaseLabor_1Star = 20.0,
		NativeLabor = 79.0,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(150, 70, 230),
	},
	-- Aeli: an elven ranger of the deep woods, the permanent banner's Superior.
	hero_aeli = {
		HeroId = "hero_aeli",
		DisplayName = "Aeli",
		BannerOrigin = "STANDARD",
		DropWeight = 4.0,
		BaseStar = 1,
		Rarity = 4,
		Archetype = "Marksman",
		BaseHP_1Star = 220,
		BaseATK_1Star = 42,
		NativeHP = 988,
		NativeATK = 189,
		AttackInterval = 0.80,
		AttackRange = 30,
		BaseLabor_1Star = 17.0,
		NativeLabor = 41.9,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(120, 190, 110),
	},
	-- Roster expansion (docs/hero-roster-expansion-concept.md): frontier delvers, Cloister watchmen and
	-- lower-tower survivors. Pure archetype kits, stats inside their tier's existing band.
	-- Bram, the Gatehouse Levy: a Cloister gate watchman.
	hero_bram = {
		HeroId = "hero_bram",
		DisplayName = "Bram",
		BannerOrigin = "STANDARD",
		DropWeight = 60.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Vanguard",
		BaseHP_1Star = 430,
		BaseATK_1Star = 24,
		NativeHP = 430,
		NativeATK = 24,
		AttackInterval = 1.15,
		AttackRange = 6,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(212, 154, 74),
	},
	-- Kestrel, the Causeway Scout: a Solmere causeway lookout with a brass whistle.
	hero_kestrel = {
		HeroId = "hero_kestrel",
		DisplayName = "Kestrel",
		BannerOrigin = "STANDARD",
		DropWeight = 60.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Marksman",
		BaseHP_1Star = 210,
		BaseATK_1Star = 35,
		NativeHP = 210,
		NativeATK = 35,
		AttackInterval = 0.80,
		AttackRange = 28,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(224, 122, 72),
	},
	-- Corvin, the Alleyway Fixer: a Cloister back-street knife.
	hero_corvin = {
		HeroId = "hero_corvin",
		DisplayName = "Corvin",
		BannerOrigin = "STANDARD",
		DropWeight = 25.0,
		BaseStar = 1,
		Rarity = 2,
		Archetype = "Striker",
		BaseHP_1Star = 290,
		BaseATK_1Star = 42,
		NativeHP = 290,
		NativeATK = 42,
		AttackInterval = 0.78,
		AttackRange = 6,
		BaseLabor_1Star = 15.0,
		NativeLabor = 22.7,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(98, 196, 216),
	},
	-- Tamsin, the Velmari Lamp-Sister: a Lampkeeper healer, the first Healer below Legendary.
	hero_tamsin = {
		HeroId = "hero_tamsin",
		DisplayName = "Tamsin",
		BannerOrigin = "STANDARD",
		DropWeight = 10.0,
		BaseStar = 1,
		Rarity = 3,
		Archetype = "Healer",
		BaseHP_1Star = 270,
		BaseATK_1Star = 26,
		NativeHP = 270,
		NativeATK = 26,
		AttackInterval = 1.15,
		AttackRange = 24,
		BaseLabor_1Star = 18.0,
		NativeLabor = 41.2,
		PreferredFacility = "FACILITY_GODS_BLESSING",
		Color = Color3.fromRGB(92, 224, 184),
	},
	-- Orin, the Kairnfolk Storm-Cantor: Highland Tempest falls as three thunderbolts.
	hero_orin = {
		HeroId = "hero_orin",
		DisplayName = "Orin",
		BannerOrigin = "STANDARD",
		DropWeight = 4.0,
		BaseStar = 1,
		Rarity = 4,
		Archetype = "Scholar",
		BaseHP_1Star = 230,
		BaseATK_1Star = 50,
		NativeHP = 230,
		NativeATK = 50,
		AttackInterval = 1.00,
		AttackRange = 28,
		BaseLabor_1Star = 20.0,
		NativeLabor = 34.6,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(85, 168, 255),
	},

	-- ------------------------------------------------------------------------
	-- A STAR'S ARRIVAL (Limited Time Banner: 1★ to 7★)
	-- ------------------------------------------------------------------------
	hero_jenna = {
		HeroId = "hero_jenna",
		DisplayName = "Jenna",
		BannerOrigin = "LIMITED",
		DropWeight = 50.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Marksman",
		BaseHP_1Star = 210,
		BaseATK_1Star = 34,
		NativeHP = 210,
		NativeATK = 34,
		AttackInterval = 0.80,
		AttackRange = 28,
		BaseLabor_1Star = 13.0,
		NativeLabor = 13.0,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(80, 200, 255),
	},
	hero_velkist = {
		HeroId = "hero_velkist",
		DisplayName = "Velkist",
		BannerOrigin = "LIMITED",
		DropWeight = 25.0,
		BaseStar = 1,
		Rarity = 2,
		Archetype = "Striker",
		BaseHP_1Star = 300,
		BaseATK_1Star = 44,
		NativeHP = 495,
		NativeATK = 73,
		AttackInterval = 0.75,
		AttackRange = 6,
		BaseLabor_1Star = 14.0,
		NativeLabor = 18.9,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(235, 55, 85),
	},
	hero_eolka = {
		HeroId = "hero_eolka",
		DisplayName = "Eolka",
		BannerOrigin = "LIMITED",
		DropWeight = 13.5,
		BaseStar = 1,
		Rarity = 3,
		Archetype = "Scholar",
		BaseHP_1Star = 230,
		BaseATK_1Star = 52,
		NativeHP = 626,
		NativeATK = 142,
		AttackInterval = 1.00,
		AttackRange = 30,
		BaseLabor_1Star = 22.0,
		NativeLabor = 40.1,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(220, 40, 24),
	},
	hero_morrigan = {
		HeroId = "hero_morrigan",
		DisplayName = "Morrigan",
		BannerOrigin = "LIMITED",
		DropWeight = 6.5,
		BaseStar = 1,
		Rarity = 4,
		Archetype = "Vanguard",
		BaseHP_1Star = 450,
		BaseATK_1Star = 24,
		NativeHP = 2021,
		NativeATK = 108,
		AttackInterval = 1.15,
		AttackRange = 7,
		BaseLabor_1Star = 16.0,
		NativeLabor = 39.4,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(160, 100, 240),
	},
	-- Roster expansion (docs/hero-roster-expansion-concept.md): astral wanderers, Halcyr star-archivists and
	-- Runeguard squires.
	-- Pell, the Observatory Page: a Runeguard squire of the Halcyr archive.
	hero_pell = {
		HeroId = "hero_pell",
		DisplayName = "Pell",
		BannerOrigin = "LIMITED",
		DropWeight = 50.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Vanguard",
		BaseHP_1Star = 440,
		BaseATK_1Star = 23,
		NativeHP = 440,
		NativeATK = 23,
		AttackInterval = 1.15,
		AttackRange = 6,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(109, 148, 255),
	},
	-- Mira, the Comet-Step Runner: an astral courier.
	hero_mira = {
		HeroId = "hero_mira",
		DisplayName = "Mira",
		BannerOrigin = "LIMITED",
		DropWeight = 50.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Striker",
		BaseHP_1Star = 270,
		BaseATK_1Star = 35,
		NativeHP = 270,
		NativeATK = 35,
		AttackInterval = 0.85,
		AttackRange = 6,
		BaseLabor_1Star = 13.0,
		NativeLabor = 13.0,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(255, 138, 212),
	},
	-- Wren, the Chart-Scribe Apprentice: a Halcyr star-chart copyist.
	hero_wren = {
		HeroId = "hero_wren",
		DisplayName = "Wren",
		BannerOrigin = "LIMITED",
		DropWeight = 50.0,
		BaseStar = 1,
		Rarity = 1,
		Archetype = "Scholar",
		BaseHP_1Star = 215,
		BaseATK_1Star = 44,
		NativeHP = 215,
		NativeATK = 44,
		AttackInterval = 1.00,
		AttackRange = 26,
		BaseLabor_1Star = 18.0,
		NativeLabor = 18.0,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(245, 206, 98),
	},
	-- Draxen, the Meteorite Breaker: a star-forge smith.
	hero_draxen = {
		HeroId = "hero_draxen",
		DisplayName = "Draxen",
		BannerOrigin = "LIMITED",
		DropWeight = 25.0,
		BaseStar = 1,
		Rarity = 2,
		Archetype = "Berserker",
		BaseHP_1Star = 340,
		BaseATK_1Star = 42,
		NativeHP = 340,
		NativeATK = 42,
		AttackInterval = 1.00,
		AttackRange = 6,
		BaseLabor_1Star = 20.0,
		NativeLabor = 30.2,
		PreferredFacility = "FACILITY_MARKET",
		Color = Color3.fromRGB(255, 122, 56),
	},
	-- Lyra, the Dusk-String Huntress: a twilight archer.
	hero_lyra = {
		HeroId = "hero_lyra",
		DisplayName = "Lyra",
		BannerOrigin = "LIMITED",
		DropWeight = 13.5,
		BaseStar = 1,
		Rarity = 3,
		Archetype = "Marksman",
		BaseHP_1Star = 220,
		BaseATK_1Star = 41,
		NativeHP = 220,
		NativeATK = 41,
		AttackInterval = 0.80,
		AttackRange = 30,
		BaseLabor_1Star = 16.0,
		NativeLabor = 36.6,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(146, 107, 255),
	},
	-- Celeste, the Vespers Cantor: Twin Star-Hymn mends two allies (TWIN_MEND).
	hero_celeste = {
		HeroId = "hero_celeste",
		DisplayName = "Celeste",
		BannerOrigin = "LIMITED",
		DropWeight = 6.5,
		BaseStar = 1,
		Rarity = 4,
		Archetype = "Healer",
		BaseHP_1Star = 270,
		BaseATK_1Star = 30,
		NativeHP = 270,
		NativeATK = 30,
		AttackInterval = 1.10,
		AttackRange = 26,
		BaseLabor_1Star = 19.0,
		NativeLabor = 32.8,
		PreferredFacility = "FACILITY_GODS_BLESSING",
		Color = Color3.fromRGB(156, 214, 255),
	},
	hero_archon = {
		HeroId = "hero_archon",
		DisplayName = "Sovereign Archon",
		BannerOrigin = "LIMITED",
		DropWeight = 3.5,
		BaseStar = 1,
		Rarity = 5,
		Archetype = "Striker",
		BaseHP_1Star = 350,
		BaseATK_1Star = 65,
		NativeHP = 2594,
		NativeATK = 482,
		AttackInterval = 0.80,
		AttackRange = 14,
		BaseLabor_1Star = 25.0,
		NativeLabor = 83.0,
		PreferredFacility = "ALL",
		Color = Color3.fromRGB(190, 85, 255),
	},
	hero_solaris = {
		HeroId = "hero_solaris",
		DisplayName = "Solaris",
		BannerOrigin = "LIMITED",
		DropWeight = 1.2,
		BaseStar = 1,
		Rarity = 6,
		Archetype = "Scholar",
		BaseHP_1Star = 240,
		BaseATK_1Star = 55,
		NativeHP = 2935,
		NativeATK = 673,
		AttackInterval = 0.95,
		AttackRange = 30,
		BaseLabor_1Star = 22.0,
		NativeLabor = 98.6,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(255, 215, 0),
	},
	hero_rhyman = {
		HeroId = "hero_rhyman",
		DisplayName = "Rhyman",
		BannerOrigin = "LIMITED",
		DropWeight = 1.2,
		BaseStar = 1,
		Rarity = 6,
		Archetype = "Berserker",
		BaseHP_1Star = 360,
		BaseATK_1Star = 58,
		NativeHP = 196132,
		NativeATK = 31599,
		AttackInterval = 1.00,
		AttackRange = 6,
		BaseLabor_1Star = 20.0,
		NativeLabor = 79.0,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(128, 44, 56),
	},
	hero_astrea = {
		HeroId = "hero_astrea",
		DisplayName = "Astrea",
		BannerOrigin = "LIMITED",
		DropWeight = 0.3,
		BaseStar = 1,
		Rarity = 7,
		Archetype = "Marksman",
		BaseHP_1Star = 230,
		BaseATK_1Star = 48,
		NativeHP = 4641,
		NativeATK = 969,
		AttackInterval = 0.70,
		AttackRange = 32,
		BaseLabor_1Star = 23.0,
		NativeLabor = 139.2,
		PreferredFacility = "ALL",
		Color = Color3.fromRGB(235, 220, 255),
	},

	-- ------------------------------------------------------------------------
	-- THE GILDED MIRROR (Robux banner, docs/gilded-mirror-plan.md)
	-- Mirror heroes have no stats of their own (StatFormulas.GetMirrorSnapshotBase). BaseHP/BaseATK/AttackInterval
	-- only set the SHAPE their mirrored power is split into; BaseLabor is unused (labor copies the source hero).
	-- ------------------------------------------------------------------------
	hero_isabelle = {
		HeroId = "hero_isabelle",
		DisplayName = "Isabelle",
		BannerOrigin = "PREMIUM",
		Mirror = true,
		DropWeight = 50.0,
		BaseStar = 1,
		Rarity = 7,
		Archetype = "Marksman",
		BaseHP_1Star = 220,
		BaseATK_1Star = 44,
		NativeHP = 220,
		NativeATK = 44,
		AttackInterval = 0.75,
		AttackRange = 30,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_MARKET",
		Color = Color3.fromRGB(236, 230, 214),
	},
	hero_nyx = {
		HeroId = "hero_nyx",
		DisplayName = "Nyx",
		BannerOrigin = "PREMIUM",
		Mirror = true,
		DropWeight = 28.0,
		BaseStar = 1,
		Rarity = 8,
		Archetype = "Striker",
		BaseHP_1Star = 310,
		BaseATK_1Star = 62,
		NativeHP = 310,
		NativeATK = 62,
		AttackInterval = 0.70,
		AttackRange = 6,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(26, 188, 156),
	},
	hero_caspian = {
		HeroId = "hero_caspian",
		DisplayName = "Caspian",
		BannerOrigin = "PREMIUM",
		Mirror = true,
		DropWeight = 14.0,
		BaseStar = 1,
		Rarity = 9,
		Archetype = "Vanguard",
		BaseHP_1Star = 460,
		BaseATK_1Star = 26,
		NativeHP = 460,
		NativeATK = 26,
		AttackInterval = 1.15,
		AttackRange = 8,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(224, 86, 253),
	},
	hero_seraphine = {
		HeroId = "hero_seraphine",
		DisplayName = "Seraphine",
		BannerOrigin = "PREMIUM",
		Mirror = true,
		DropWeight = 6.0,
		BaseStar = 1,
		Rarity = 10,
		Archetype = "Scholar",
		BaseHP_1Star = 220,
		BaseATK_1Star = 60,
		NativeHP = 220,
		NativeATK = 60,
		AttackInterval = 1.00,
		AttackRange = 32,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_TRAINING",
		Color = Color3.fromRGB(104, 109, 224),
	},
	hero_rook = {
		HeroId = "hero_rook",
		DisplayName = "Rook",
		BannerOrigin = "PREMIUM",
		Mirror = true,
		DropWeight = 2.0,
		BaseStar = 1,
		Rarity = 11,
		Archetype = "Berserker",
		BaseHP_1Star = 370,
		BaseATK_1Star = 58,
		NativeHP = 370,
		NativeATK = 58,
		AttackInterval = 1.00,
		AttackRange = 6,
		BaseLabor_1Star = 14.0,
		NativeLabor = 14.0,
		PreferredFacility = "FACILITY_MARKET",
		Color = Color3.fromRGB(255, 121, 121),
	},
	-- Liora, the Lantern Pilgrim: the Battle Pass's Lv.50 hero. On no banner (BannerOrigin BATTLE_PASS),
	-- so no summon can pull her; the free row's Lv.50 reward (BattlePassConfig).
	hero_liora = {
		HeroId = "hero_liora",
		DisplayName = "Liora",
		BannerOrigin = "BATTLE_PASS",
		DropWeight = 0,
		BaseStar = 1,
		Rarity = 6,
		Archetype = "Healer",
		BaseHP_1Star = 300,
		BaseATK_1Star = 44,
		NativeHP = 163440,
		NativeATK = 23971,
		AttackInterval = 0.90,
		AttackRange = 24,
		BaseLabor_1Star = 20.0,
		NativeLabor = 79.0,
		PreferredFacility = "FACILITY_GODS_BLESSING",
		Color = Color3.fromRGB(255, 178, 74),
	},
	-- The Premium row's Lv.50 reward (BattlePassConfig.Premium, GDD §4.9), on no banner. A Mythical tank: the
	-- Vanguard's low attack and the archetype's kit numbers keep his damage about half of Han's or Astrea's.
	hero_halcyon = {
		HeroId = "hero_halcyon",
		DisplayName = "Halcyon",
		BannerOrigin = "BATTLE_PASS",
		DropWeight = 0,
		BaseStar = 1,
		Rarity = 7,
		Archetype = "Vanguard",
		BaseHP_1Star = 450,
		BaseATK_1Star = 34,
		NativeHP = 992916,
		NativeATK = 75020,
		AttackInterval = 1.10,
		AttackRange = 7,
		BaseLabor_1Star = 16.0,
		NativeLabor = 95.5,
		PreferredFacility = "FACILITY_GUARD_POST",
		Color = Color3.fromRGB(255, 226, 150),
	},
}

-- Hero rarity uses the weapon tier names (GDD §4.1). Tiers 8-11 are the Gilded Mirror heroes; 12-16 are reserved.
HeroCatalog.RarityNames = table.freeze({ "Common", "Uncommon", "Rare", "Superior", "Legendary", "Exalted", "Mythical",
	"Transcendent", "Ascendant", "Ethereal", "Immortal" })

-- Mirror heroes copy the Master's best normal hero instead of having stats of their own.
function HeroCatalog.IsMirror(templateId: string?): boolean
	local seed = templateId and HeroCatalog.Seeds[templateId]
	return seed ~= nil and (seed :: any).Mirror == true
end

-- Derived compatibility fields; immutable one-star seeds remain authoritative.
-- Native stats are the stats at the summon star (1★), Lv. 1, quality 1.
for _, seed in pairs(HeroCatalog.Seeds) do
 if (seed :: any).Mirror then seed.MovementSpeed = 20; continue end -- no stats of their own to derive
 local growth = StatBalance.HeroPromotionMultiplier^(seed.BaseStar-1) * StatBalance.HeroRarityCombat(seed.Rarity)
 seed.NativeHP = math.round(seed.BaseHP_1Star * growth)
 seed.NativeATK = math.round(seed.BaseATK_1Star * growth)
 seed.MovementSpeed = 20
end

function HeroCatalog.RarityOf(templateId: string?): number
	local seed = templateId and HeroCatalog.Seeds[templateId]
	return if seed then seed.Rarity else 1
end

-- One-line epithets shown on PoseHit in a FULL summon arrival (docs/summon-ceremony-plan.md PR 4). Every hero has one;
-- HeroCatalog.Epithet falls back to the archetype line for any hero added later without one.
HeroCatalog.Epithets = table.freeze({
	hero_gide = "Swings first, asks never.",
	hero_shurn = "The apprentice who read ahead.",
	hero_jenna = "Her first arrow never misses twice.",
	hero_aaron = "A shield that has never stepped back.",
	hero_velkist = "Quick hands, quicker grin.",
	hero_catio = "The quarry-breaker of the lower steps.",
	hero_eolka = "Wind-script scrawled in falling ink.",
	hero_aeli = "Reads the wind before it blows.",
	hero_morrigan = "The wall that remembers every siege.",
	hero_diran = "Mends what the tower breaks.",
	hero_valeria = "A vow of light, kept in the dark.",
	hero_ignis = "Forged in the furnace he guards.",
	hero_archon = "Crowned by no one, obeyed by all.",
	hero_edis = "The blade that finished the war.",
	hero_vane = "Every spell a signature.",
	hero_solaris = "Noon given a name and a will.",
	hero_rhyman = "The ground answers when he calls.",
	hero_liora = "Where she walks, the fallen stand.",
	hero_han = "A shadow that learned to cut.",
	hero_astrea = "The star that chose to fall.",
	hero_halcyon = "Calm before, calm after, nothing in between.",
	hero_isabelle = "A reflection that aims back.",
	hero_nyx = "The dark between two mirrors.",
	hero_caspian = "Your strength, held up to the light.",
	hero_seraphine = "Every spell, cast twice.",
	hero_rook = "The last piece left standing.",
	hero_bram = "Holds the gate until someone better arrives.",
	hero_kestrel = "Counts the targets before she counts the arrows.",
	hero_corvin = "Never pays full price, never fights face-on.",
	hero_tamsin = "Keeps a wick dry for the darkest floor.",
	hero_orin = "Hears the thunder six floors before the cloud.",
	hero_pell = "Polishes his shield until the stars show in it.",
	hero_mira = "Arrives before the lantern light catches up.",
	hero_wren = "Misspelled one star and lit up the whole corridor.",
	hero_draxen = "If it fell from the sky, he can split it in two.",
	hero_lyra = "Looses on the beat between two stars.",
	hero_celeste = "Reads the quietest verse when the fight is loudest.",
} :: { [string]: string })

local ARCHETYPE_EPITHETS: { [string]: string } = {
	Vanguard = "Steel between you and the dark.",
	Striker = "Gone before the blow lands.",
	Marksman = "Patience with a bowstring.",
	Berserker = "The quarrel ends with them.",
	Scholar = "Knowledge, sharpened.",
	Healer = "No one is left behind.",
}

function HeroCatalog.Epithet(templateId: string?): string
	local line = templateId and HeroCatalog.Epithets[templateId]
	if line then return line end
	local seed = templateId and HeroCatalog.Seeds[templateId]
	return (seed and ARCHETYPE_EPITHETS[seed.Archetype]) or "Answers your call."
end

function HeroCatalog.RarityName(tier: number?): string
	return HeroCatalog.RarityNames[math.clamp(math.floor(tier or 1), 1, #HeroCatalog.RarityNames)]
end

HeroCatalog.PoolByStar = {
	[1] = { "hero_gide", "hero_shurn", "hero_jenna", "hero_bram", "hero_kestrel", "hero_pell", "hero_mira", "hero_wren" },
	[2] = { "hero_aaron", "hero_velkist", "hero_corvin", "hero_draxen" },
	[3] = { "hero_catio", "hero_eolka", "hero_tamsin", "hero_lyra" },
	[4] = { "hero_aeli", "hero_morrigan", "hero_orin", "hero_celeste" },
	[5] = { "hero_ignis", "hero_diran", "hero_archon", "hero_valeria" },
	[6] = { "hero_edis", "hero_vane", "hero_solaris", "hero_rhyman" },
	[7] = { "hero_han", "hero_astrea" },
}

return HeroCatalog
