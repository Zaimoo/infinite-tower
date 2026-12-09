--!strict
-- Part 1/4 floor configuration. Names, layouts, encounters and scaling across all 50 floors.
-- Requiring this module does not build rooms, change travel, or spawn encounters.
local MobCatalog = require(script.Parent.MobCatalog)
local StatBalance = require(script.Parent.StatBalance)
local EconomyTuning = require(script.Parent.EconomyTuning)
local RelicConfig = require(script.Parent.RelicConfig)

export type Encounter = { EnemyId: string, Count: number }
export type Floor = {
	Id: number,
	DisplayName: string,
	BiomeId: string,
	BiomeDisplayName: string,
	BiomeIndex: number,
	IndexInBiome: number,
	VariantKind: string,
	LayoutId: string,
	EnvironmentVariantId: string,
	Unlocked: boolean,
	BossEnemyId: string?,
	Encounters: { Encounter },
	Difficulty: { HPMultiplier: number, DamageMultiplier: number },
	Rewards: { GoldMultiplier: number, XPMultiplier: number },
	ContentStatus: string,
}

local Config = {}
Config.Version = 3
Config.ContentStatus = "LOCAL_AUTHORED_PROTOTYPE"
Config.BalanceStatus = "PROVISIONAL_NOT_PLAYTESTED"
Config.FloorCount = 50
Config.FloorsPerBiome = 5
Config.HubFloorId = 0 -- context only, never a playable floor/catalog record
-- Testing toggle: unlocks all 50 tower floors in TowerFloorService and TowerController. Must stay false in a release;
-- in Studio, set the Workspace attribute UnlockAllFloors = true instead (ignored outside Studio).
Config.UnlockAllFloorsForTesting = false

-- These curves are inputs for tower combat integration
-- replacements. Rewards stay physical; these values do not grant a travel payout.
Config.Scaling = table.freeze({ HPPerFloor = 1.08, DamagePerFloor = 1.045, RewardPerFloor = 1.055 })
Config.BaseStatsByRole = table.freeze({
	REGULAR = table.freeze({ MaxHP = 850, ATK = 18, GoldReward = 80, XPReward = 20 }),
	ELITE = table.freeze({ MaxHP = 2200, ATK = 35, GoldReward = 210, XPReward = 55 }),
	ALPHA = table.freeze({ MaxHP = 6000, ATK = 45, GoldReward = 450, XPReward = 110 }),
	BOSS = table.freeze({ MaxHP = 12000, ATK = 55, GoldReward = 800, XPReward = 200 }),
})

local floorNames = {
	{ "Overgrown Threshold", "Broken Aqueduct", "Rootway Crossing", "Vinebound Bastion", "Mossbound Court" },
	{ "Sporelit Entry", "Mycelium Galleries", "Blooming Chasm", "Rotcap Keep", "Matriarch's Hollow" },
	{ "Cinder Gate", "Buried Caravan", "Glasswind Ravine", "Sunscar Fortress", "Colossus Dais" },
	{ "Rimefall Approach", "Frozen Barracks", "Shattered Iceway", "Whiteguard Keep", "Frostbound Throne" },
	{ "Slagworks Entry", "Molten Assembly", "Furnace Causeway", "Ironflame Bulwark", "Titan's Crucible" },
	{ "Stormgrass Rise", "Thunderhead Outpost", "Skybridge Cliffs", "Tempest Redoubt", "Roc's Eyrie" },
	{ "Blighted Verge", "Twisted Orchard", "Briar Labyrinth", "Heartrot Stronghold", "Sovereign's Grove" },
	{ "Drowned Steps", "Coral Cloister", "Tidal Channels", "Pearlguard Vault", "Leviathan's Basin" },
	{ "Starlit Vestibule", "Orbiting Stacks", "Fractured Index", "Runeguard Athenaeum", "Rift Warden's Observatory" },
	{ "Abyssal Descent", "Crimson Procession", "Voidspan Crossing", "Dreadguard Citadel", "Overlord's Throne" },
}
-- Enemies placed on each floor, by EnemyId. Precomputed from TowerLayout.Placements, which is server-only
-- (ServerScriptService.Core.TowerLayout, ~250 KB) so clients never download it; tower-layout-variants.spec checks
-- this table still matches the layout. After changing a floor's placements, regenerate it from that spec's output.
local FLOOR_ENEMY_COUNTS: { [number]: { [string]: number } } = {
	[1] = { alpha_vinebound = 1, elite_vinebound = 1, mob_moss_crawler = 8, mob_ruin_guardian = 10 },
	[2] = { alpha_vinebound = 1, elite_vinebound = 2, mob_moss_crawler = 13, mob_ruin_guardian = 14 },
	[3] = { alpha_vinebound = 1, elite_vinebound = 3, mob_moss_crawler = 13, mob_ruin_guardian = 12 },
	[4] = { alpha_vinebound = 1, elite_vinebound = 4, mob_moss_crawler = 22, mob_ruin_guardian = 20 },
	[5] = { boss_mossbound_guardian = 1, elite_vinebound = 6, mob_moss_crawler = 22, mob_ruin_guardian = 19 },
	[6] = { alpha_mycelial_brute = 1, elite_mycelial_brute = 1, mob_lantern_spore = 10, mob_spore_skitter = 8 },
	[7] = { alpha_mycelial_brute = 1, elite_mycelial_brute = 2, mob_lantern_spore = 12, mob_spore_skitter = 11 },
	[8] = { alpha_mycelial_brute = 1, elite_mycelial_brute = 3, mob_lantern_spore = 12, mob_spore_skitter = 13 },
	[9] = { alpha_mycelial_brute = 1, elite_mycelial_brute = 4, mob_lantern_spore = 16, mob_spore_skitter = 18 },
	[10] = { boss_spore_matriarch = 1, elite_mycelial_brute = 6, mob_lantern_spore = 19, mob_spore_skitter = 22 },
	[11] = { alpha_glass_scorpion = 1, elite_glass_scorpion = 1, mob_ash_raider = 10, mob_dune_scarab = 8 },
	[12] = { alpha_glass_scorpion = 1, elite_glass_scorpion = 2, mob_ash_raider = 12, mob_dune_scarab = 11 },
	[13] = { alpha_glass_scorpion = 1, elite_glass_scorpion = 3, mob_ash_raider = 12, mob_dune_scarab = 13 },
	[14] = { alpha_glass_scorpion = 1, elite_glass_scorpion = 4, mob_ash_raider = 20, mob_dune_scarab = 22 },
	[15] = { boss_sandstone_colossus = 1, elite_glass_scorpion = 6, mob_ash_raider = 19, mob_dune_scarab = 22 },
	[16] = { alpha_glacier_knight = 1, elite_glacier_knight = 1, mob_frost_hound = 8, mob_rime_sentry = 10 },
	[17] = { alpha_glacier_knight = 1, elite_glacier_knight = 2, mob_frost_hound = 11, mob_rime_sentry = 12 },
	[18] = { alpha_glacier_knight = 1, elite_glacier_knight = 3, mob_frost_hound = 13, mob_rime_sentry = 12 },
	[19] = { alpha_glacier_knight = 1, elite_glacier_knight = 4, mob_frost_hound = 22, mob_rime_sentry = 20 },
	[20] = { boss_frostbound_king = 1, elite_glacier_knight = 6, mob_frost_hound = 22, mob_rime_sentry = 19 },
	[21] = { alpha_molten_taskmaster = 1, elite_molten_taskmaster = 1, mob_cinder_imp = 10, mob_forge_construct = 12 },
	[22] = { alpha_molten_taskmaster = 1, elite_molten_taskmaster = 2, mob_cinder_imp = 17, mob_forge_construct = 18 },
	[23] = { alpha_molten_taskmaster = 1, elite_molten_taskmaster = 3, mob_cinder_imp = 21, mob_forge_construct = 20 },
	[24] = { alpha_molten_taskmaster = 1, elite_molten_taskmaster = 4, mob_cinder_imp = 26, mob_forge_construct = 24 },
	[25] = { boss_ember_titan = 1, elite_molten_taskmaster = 6, mob_cinder_imp = 26, mob_forge_construct = 23 },
	[26] = { alpha_thunder_ram = 1, elite_thunder_ram = 1, mob_crag_channeler = 14, mob_storm_talon = 12 },
	[27] = { alpha_thunder_ram = 1, elite_thunder_ram = 2, mob_crag_channeler = 18, mob_storm_talon = 17 },
	[28] = { alpha_thunder_ram = 1, elite_thunder_ram = 3, mob_crag_channeler = 18, mob_storm_talon = 19 },
	[29] = { alpha_thunder_ram = 1, elite_thunder_ram = 4, mob_crag_channeler = 24, mob_storm_talon = 26 },
	[30] = { boss_storm_roc = 1, elite_thunder_ram = 6, mob_crag_channeler = 23, mob_storm_talon = 26 },
	[31] = { alpha_rotwood_keeper = 1, elite_rotwood_keeper = 1, mob_blight_wolf = 12, mob_thorn_weaver = 14 },
	[32] = { alpha_rotwood_keeper = 1, elite_rotwood_keeper = 2, mob_blight_wolf = 17, mob_thorn_weaver = 18 },
	[33] = { alpha_rotwood_keeper = 1, elite_rotwood_keeper = 3, mob_blight_wolf = 21, mob_thorn_weaver = 20 },
	[34] = { alpha_rotwood_keeper = 1, elite_rotwood_keeper = 4, mob_blight_wolf = 26, mob_thorn_weaver = 24 },
	[35] = { boss_blight_sovereign = 1, elite_rotwood_keeper = 6, mob_blight_wolf = 26, mob_thorn_weaver = 23 },
	[36] = { alpha_coral_warden = 1, elite_coral_warden = 1, mob_drowned_acolyte = 14, mob_tide_claw = 12 },
	[37] = { alpha_coral_warden = 1, elite_coral_warden = 2, mob_drowned_acolyte = 16, mob_tide_claw = 15 },
	[38] = { alpha_coral_warden = 1, elite_coral_warden = 3, mob_drowned_acolyte = 20, mob_tide_claw = 21 },
	[39] = { alpha_coral_warden = 1, elite_coral_warden = 4, mob_drowned_acolyte = 24, mob_tide_claw = 26 },
	[40] = { boss_tidal_leviathan = 1, elite_coral_warden = 6, mob_drowned_acolyte = 23, mob_tide_claw = 26 },
	[41] = { alpha_archive_executor = 1, elite_archive_executor = 1, mob_astral_scribe = 12, mob_rune_mite = 10 },
	[42] = { alpha_archive_executor = 1, elite_archive_executor = 2, mob_astral_scribe = 18, mob_rune_mite = 17 },
	[43] = { alpha_archive_executor = 1, elite_archive_executor = 3, mob_astral_scribe = 20, mob_rune_mite = 21 },
	[44] = { alpha_archive_executor = 1, elite_archive_executor = 4, mob_astral_scribe = 24, mob_rune_mite = 26 },
	[45] = { boss_archive_rift_warden = 1, elite_archive_executor = 6, mob_astral_scribe = 23, mob_rune_mite = 26 },
	[46] = { alpha_throne_executioner = 1, elite_throne_executioner = 1, mob_abyss_reaver = 12, mob_void_invoker = 14 },
	[47] = { alpha_throne_executioner = 1, elite_throne_executioner = 2, mob_abyss_reaver = 17, mob_void_invoker = 18 },
	[48] = { alpha_throne_executioner = 1, elite_throne_executioner = 3, mob_abyss_reaver = 21, mob_void_invoker = 20 },
	[49] = { alpha_throne_executioner = 1, elite_throne_executioner = 4, mob_abyss_reaver = 26, mob_void_invoker = 24 },
	[50] = { boss_crimson_overlord = 1, elite_throne_executioner = 6, mob_abyss_reaver = 26, mob_void_invoker = 23 },
}
Config.FloorEnemyCounts = FLOOR_ENEMY_COUNTS
-- Regulars in each floor's extra camps (TowerLayout EXTRA_CAMPS, 4 per camp; GDD §2.5 "Denser floors"). They are in
-- FLOOR_ENEMY_COUNTS above, but the live Attunement reference leaves them out, so denser floors never raise the hero
-- power cap. tower-layout-variants checks this table against the layout.
Config.FloorExtraCampRegulars = table.freeze({
	[2] = 4, [4] = 8, [5] = 8, [10] = 8, [14] = 8, [15] = 8, [19] = 8, [20] = 8,
	[21] = 4, [22] = 12, [23] = 16, [24] = 16, [25] = 16, [26] = 8, [27] = 12, [28] = 12, [29] = 16, [30] = 16,
	[31] = 8, [32] = 12, [33] = 16, [34] = 16, [35] = 16, [36] = 8, [37] = 8, [38] = 16, [39] = 16, [40] = 16,
	[41] = 4, [42] = 12, [43] = 16, [44] = 16, [45] = 16, [46] = 8, [47] = 12, [48] = 16, [49] = 16, [50] = 16,
} :: { [number]: number })

local variantKinds = { "INTRODUCTION", "EXPANDED_ENCOUNTER", "TERRAIN_VARIATION", "ELITE_STRONGHOLD", "BOSS_ARENA" }
local floors: { Floor } = {}
local layouts = {}
local environments = {}

for biomeIndex, biome in ipairs(MobCatalog.Biomes) do
	for indexInBiome = 1, Config.FloorsPerBiome do
		local id = (biomeIndex - 1) * Config.FloorsPerBiome + indexInBiome
		local layoutId = string.format("tower_floor_%02d", id)
		local environmentId = string.format("tower_environment_%02d", id)
		local variantKind = variantKinds[indexInBiome]
		local counts = FLOOR_ENEMY_COUNTS[id] or {}
		local encounters: { Encounter } = {}
		for _, enemyId in {biome.RegularEnemyIds[1], biome.RegularEnemyIds[2], biome.EliteEnemyId, biome.AlphaEnemyId, biome.BossEnemyId} do
			if counts[enemyId] then table.insert(encounters, table.freeze({EnemyId=enemyId, Count=counts[enemyId]})) end
		end
		local bossId: string? = if indexInBiome==5 then biome.BossEnemyId else nil
		layouts[layoutId] = table.freeze({
			Id = layoutId,
			FloorId = id,
			BiomeId = biome.Id,
			VariantKind = variantKind,
			Status = "LOCAL_AUTHORED_PROTOTYPE",
			SourceModule = "ServerScriptService.Core.TowerRoomBuilder",
		})
		environments[environmentId] = table.freeze({
			Id = environmentId,
			FloorId = id,
			BiomeId = biome.Id,
			VariantKind = variantKind,
			Status = "LOCAL_AUTHORED_PROTOTYPE",
			SourceModule = "ServerScriptService.Core.TowerRoomBuilder",
		})
		floors[id] = table.freeze({
			Id = id,
			DisplayName = floorNames[biomeIndex][indexInBiome],
			BiomeId = biome.Id,
			BiomeDisplayName = biome.DisplayName,
			BiomeIndex = biomeIndex,
			IndexInBiome = indexInBiome,
			VariantKind = variantKind,
			LayoutId = layoutId,
			EnvironmentVariantId = environmentId,
			Unlocked = true,
			BossEnemyId = bossId,
			Encounters = table.freeze(encounters),
			Difficulty = table.freeze({ HPMultiplier = Config.Scaling.HPPerFloor ^ (id - 1), DamageMultiplier = Config.Scaling.DamagePerFloor ^ (id - 1) }),
			Rewards = table.freeze({ GoldMultiplier = Config.Scaling.RewardPerFloor ^ (id - 1), XPMultiplier = Config.Scaling.RewardPerFloor ^ (id - 1) }),
			ContentStatus = "LOCAL_AUTHORED_PROTOTYPE",
		})
	end
end

Config.Floors = table.freeze(floors)
Config.Layouts = table.freeze(layouts)
Config.Environments = table.freeze(environments)

-- Never coerce strings, round fractions, or clamp invalid client destinations.
function Config.IsFloorId(value: any): boolean
	return type(value) == "number" and value == value and value >= 1 and value <= Config.FloorCount and value % 1 == 0
end

function Config.Get(floorId: any): Floor?
	if not Config.IsFloorId(floorId) then return nil end
	return floors[floorId]
end

function Config.GetAdjacent(floorId: any, direction: any): Floor?
	if not Config.IsFloorId(floorId) or (direction ~= -1 and direction ~= 1) then return nil end
	return Config.Get(floorId + direction)
end

-- Validate both floor and enemy membership to avoid borrowing another biome.
function Config.GetEnemyStats(floorId: any, enemyId: any): any?
	local floor = Config.Get(floorId)
	local enemy = type(enemyId) == "string" and MobCatalog.Get(enemyId) or nil
	if not floor or not enemy or enemy.BiomeId ~= floor.BiomeId then return nil end
	local included = false
	for _, encounter in ipairs(floor.Encounters) do
		if encounter.EnemyId == enemyId then included = true; break end
	end
	-- Supports (Phase D) join camps at runtime, so they are not in the placement manifest.
	if not included and not enemy.Support then return nil end
	local statRole = if enemy.Alpha then "ALPHA" else enemy.Role -- Floor Alphas have their own stat row
	local base = Config.BaseStatsByRole[statRole]
	if not base then return nil end
	local stats = StatBalance.GetTowerFloorStats(floorId, statRole)
	if not stats then return nil end
	return table.freeze({
		MaxHP = stats.MaxHP,
		ATK = stats.ATK,
		GoldReward = math.round(base.GoldReward * floor.Rewards.GoldMultiplier),
		XPReward = math.round(base.XPReward * floor.Rewards.XPMultiplier),
	})
end

local function roundPower(raw: number): number
	if raw < 100 then return math.round(raw) end
	local step = 10 ^ (math.floor(math.log10(raw)) - 1)
	return math.round(raw / step) * step
end

-- On-curve squad power needed for the floor, in the same 10 x DPS + HP units as hero power.
-- Floors 10-50 (and all floors under UnifiedCurve) report the anchor squad directly so squad power / RecommendedPower
-- is the true Power Ratio R. Floors 1-9 on the legacy curve scale by the geometric mean of their early-floor relief.
function Config.RecommendedPower(floorId: number): number
	local floor = Config.Get(floorId)
	if not floor then return 0 end
	local anchor = StatBalance.AnchorAt(floorId)
	if StatBalance.UnifiedCurveOn() or floorId >= StatBalance.CurveStartFloor then
		return roundPower(anchor.SquadPower)
	end
	local earlyHP, earlyATK = StatBalance.EarlyReliefAt(floorId)
	return roundPower(anchor.SquadPower * math.sqrt(earlyHP * earlyATK))
end

-- Preserve the cap's original reference so changing the UI estimate does not also scale heroes.
-- Live: a whole floor's mob power x 0.28 (StatFormulas divides it by the expected squad size).
-- Economy Step 3 (E1, EconomyTuning AttunementPerHero): the on-curve per-hero power (SquadPower / Size) of the active
-- curve. Past Floor 50 it extrapolates the last anchor step, so the top floors keep the same headroom.
function Config.AttunementReferencePower(floorId: number): number
	if EconomyTuning.Read("AttunementPerHero") == true then
		if floorId > Config.FloorCount then
			local list = StatBalance.ActiveAnchors()
			local last, prev = list[#list], list[#list - 1]
			local perFloor = ((last.SquadPower / last.Size) / (prev.SquadPower / prev.Size)) ^ (1 / (last.Floor - prev.Floor))
			return roundPower(last.SquadPower / last.Size * perFloor ^ (floorId - Config.FloorCount))
		end
		local anchor = StatBalance.AnchorAt(math.max(1, floorId))
		return roundPower(anchor.SquadPower / anchor.Size)
	end
	local floor = Config.Get(floorId)
	if not floor then return 0 end
	local total = 0
	for _, encounter in ipairs(floor.Encounters) do
		local enemy = assert(MobCatalog.Get(encounter.EnemyId))
		local role = if enemy.Alpha then "ALPHA" else enemy.Role
		local stats = assert(StatBalance.GetFloorStats(floorId, role))
		total += (stats.MaxHP + 10 * stats.ATK) * encounter.Count
	end
	-- The core camps only: the denser-floor extra camps add Regulars, not headroom.
	local regular = assert(StatBalance.GetFloorStats(floorId, "REGULAR"))
	total -= (regular.MaxHP + 10 * regular.ATK) * (Config.FloorExtraCampRegulars[floorId] or 0)
	return roundPower(total * 0.28)
end

-- Drop odds use three anchors: Floor 1, the start of Biome 3, and Floor 50.
-- Tier shares use the two end floors. Whatever share is left over is the biome's shard.
-- The Floor 50 anchors of Regulars and Elites were trimmed (0.085 -> 0.055, 0.34 -> 0.22) so late-floor grinding banks
-- fewer, richer relics (RelicConfig.ReanchorGemScaleByBiome); Floors 1-11 are unchanged, and Alphas and Biome Bosses keep
-- their odds.
local RELIC_DROP_STEP = 11
Config.RelicDrops = table.freeze({
	REGULAR = table.freeze({ Drop = { 0.04, 0.065, 0.055 }, Heart = { 0, 0 }, Core = { 0, 0 }, Urn = { 0.12, 0.25 } }),
	ELITE = table.freeze({ Drop = { 0.16, 0.24, 0.22 }, Heart = { 0, 0 }, Core = { 0.06, 0.15 }, Urn = { 0.30, 0.40 } }),
	ALPHA = table.freeze({ Drop = { 0.32, 0.40, 0.45 }, Heart = { 0.02, 0.05 }, Core = { 0, 0 }, Urn = { 0.45, 0.55 } }),
	BOSS = table.freeze({ Drop = { 0.38, 0.44, 0.49 }, Heart = { 0.04, 0.10 }, Core = { 0, 0 }, Urn = { 0.45, 0.55 } }),
})

-- Promotion Stone drop tables by enemy role. Each pair is { floor 1, floor 50 }, interpolated linearly with depth.
Config.PromotionStoneDrops = table.freeze({
	REGULAR = table.freeze({ Chance = { 0, 0 }, Min = 0, Max = 0 }),
	ELITE = table.freeze({ Chance = { 0.04, 0.08 }, Min = 1, Max = 1 }),
	ALPHA = table.freeze({ Chance = { 0.30, 0.70 }, Min = 1, Max = 2 }),
	BOSS = table.freeze({ Chance = { 0.60, 1.00 }, Min = 1, Max = 3 }),
})

-- Guaranteed Promotion Stones awarded on the first clear of a floor's apex encounter.
function Config.GetFirstClearPromotionStones(floorId: number, role: string?): number
	if not Config.IsFloorId(floorId) then return 0 end
	local biomeIndex = math.ceil(floorId / Config.FloorsPerBiome)
	local isBiomeBoss = (floorId % Config.FloorsPerBiome == 0) or role == "BOSS"
	if isBiomeBoss then
		return 2 + biomeIndex -- 3 on Floor 5, 4 on Floor 10 ... 12 on Floor 50
	end
	return 1 + math.floor((biomeIndex - 1) / 3) -- 1 in Biomes 1-3, 2 in Biomes 4-6, 3 in Biomes 7-9, 4 in Biome 10
end

-- Repeat-kill Promotion Stone roll for Elites, Floor Alphas, and Biome Bosses.
function Config.RollPromotionStones(floorId: number, role: string, roll: number, countRoll: number?): number
	if not Config.IsFloorId(floorId) then return 0 end
	local drops = Config.PromotionStoneDrops[role]
	if not drops or drops.Max <= 0 then return 0 end
	local progress = (floorId - 1) / (Config.FloorCount - 1)
	local chance = drops.Chance[1] + (drops.Chance[2] - drops.Chance[1]) * progress
	if roll >= chance then return 0 end
	local biomeIndex = math.ceil(floorId / Config.FloorsPerBiome)
	if role == "ALPHA" then
		return if biomeIndex >= 6 and (countRoll or 0) < 0.5 then 2 else 1
	elseif role == "BOSS" then
		if biomeIndex >= 7 then
			return if (countRoll or 0) < 0.5 then 3 else 2
		end
		return if (countRoll or 0) < 0.5 then 2 else 1
	end
	return drops.Min
end

-- Relic payouts scale from the drop floor. Gold gains 5% of base value per floor above the first floor of its biome
-- (x1.00 to x1.20, restarting each biome: the biome payout table already climbs between biomes, so a tower-wide
-- multiplier on top of it compounded to x3.45 at Floor 50). Gems gain 1% per floor above Floor 1.
Config.RelicGoldFloorScaling = 0.05
Config.RelicGemFloorScaling = 0.01

function Config.RelicFloorMultipliers(floorId: number): (number, number)
	if not Config.IsFloorId(floorId) then return 1, 1 end
	local floorInBiome = (floorId - 1) % Config.FloorsPerBiome
	return 1 + Config.RelicGoldFloorScaling * floorInBiome, 1 + Config.RelicGemFloorScaling * (floorId - 1)
end

-- Gems paid straight to the killer per kill, before the floor multiplier 1 + KillGemFloorScaling * (floor - 1).
-- GemReanchor does not touch these: kill Gems also pay a sent (idle) squad, so they stay the same either way.
Config.KillGemsByRole = table.freeze({ REGULAR = 1, ELITE = 5, ALPHA = 10, BOSS = 50 })
Config.KillGemFloorScaling = 0.02

-- Every kill (Regular, Elite, Alpha and Boss, a sent squad's too) pays this many times its table Gold and Gems.
-- Prices set in minutes of income (FrontierIncome.GoldPerMinute: the Fortress Tree, Guard Post, rewards) read the
-- base table, so the boost does not raise them; the Robux Store's Gold and Gem packs follow the boosted patrol income.
Config.KillGoldMultiplier = 3
Config.KillGemMultiplier = 3

-- Economy Step 9 (E3, EconomyTuning GemReanchor): Gems move from relics to first clears (FirstClearGems) and the
-- daily quests (BattlePassConfig).
function Config.GemReanchorOn(): boolean
	return EconomyTuning.Read("GemReanchor") == true
end

-- Gems for a floor boss's first clear, and the extra for a Biome Boss's first clear (tier = floor / 5).
function Config.FirstClearGems(floorId: number): number
	return if Config.GemReanchorOn() then 25 + 5 * floorId else 10 + 2 * floorId
end
function Config.BiomeBossFirstClearGems(tier: number): number
	return (if Config.GemReanchorOn() then 500 else 300) * tier
end

-- Kill Gold grows with RewardPerFloor ^ (floor - 1), kill Gems linearly by KillGemFloorScaling; relic odds and value grow too.
-- Gold and Gems are what a kill pays (KillGoldMultiplier and KillGemMultiplier applied); BaseGold and BaseGems are the
-- table values before them. `role` is REGULAR, ELITE, ALPHA or BOSS (Biome Boss).
function Config.GetKillRewards(floorId: number, role: string): any
	assert(Config.IsFloorId(floorId), "Invalid reward floor")
	local drops = assert(Config.RelicDrops[role], "Invalid enemy role")
	local base = assert(Config.BaseStatsByRole[role], "Invalid enemy role")
	local progress = (floorId - 1) / (Config.FloorCount - 1)
	local function at(pair: { number }): number return pair[1] + (pair[2] - pair[1]) * progress end
	local drop = drops.Drop
	local relicChance = if floorId <= RELIC_DROP_STEP
		then math.lerp(drop[1], drop[2], (floorId - 1) / (RELIC_DROP_STEP - 1))
		else math.lerp(drop[2], drop[3], (floorId - RELIC_DROP_STEP) / (Config.FloorCount - RELIC_DROP_STEP))
	local goldMult, gemMult = Config.RelicFloorMultipliers(floorId)
	local gems = assert(Config.KillGemsByRole[role], "Invalid enemy role") * (1 + Config.KillGemFloorScaling * (floorId - 1))
	local gold = base.GoldReward * Config.Scaling.RewardPerFloor ^ (floorId - 1)
	return {
		Gold = math.round(gold * Config.KillGoldMultiplier),
		Gems = math.round(gems * Config.KillGemMultiplier),
		BaseGold = math.round(gold),
		BaseGems = math.round(gems),
		RelicChance = relicChance,
		RelicMultiplier = goldMult,
		GemMultiplier = gemMult,
		HeartChance = at(drops.Heart),
		CoreChance = at(drops.Core),
		UrnChance = at(drops.Urn),
	}
end

-- A dropRoll of 0 forces a drop (boss first clears). Tiers are checked from the top:
-- Tier 4: Calamity Heart, Tier 3: Abyssal Core, Tier 2: Cursed Urn, Tier 1: Mana Geode.
-- The result is the floor's biome variant of that tier (RelicConfig.Biomes).
-- `mods` (optional, a timed tower event's TowerEventConfig.Mods) can scale the drop chance and the Heart
-- and Core shares, and upgrade Shards to Urns and an Elite's Urns to Cores.
function Config.RollRelic(floorId: number, role: string, dropRoll: number, tierRoll: number, mods: any?): string?
	local reward = Config.GetKillRewards(floorId, role)
	local m = mods or {}
	if dropRoll >= math.min(1, reward.RelicChance * (m.DropMult or 1)) and dropRoll > 0 then return nil end
	local heart = reward.HeartChance * (m.HeartMult or 1)
	local core = reward.CoreChance * (m.CoreMult or 1)
	local shift = (tierRoll * 7919) % 1 -- a second, independent-looking roll for event upgrades

	local tierIndex = 1
	if tierRoll < heart then
		tierIndex = 4
	elseif tierRoll < heart + core then
		tierIndex = 3
	elseif tierRoll < heart + core + reward.UrnChance then
		if role == "ELITE" and m.UrnUpgrade and shift < m.UrnUpgrade then
			tierIndex = 3
		else
			tierIndex = 2
		end
	elseif m.GeodeUpgrade and shift < m.GeodeUpgrade then
		tierIndex = 2
	else
		tierIndex = 1
	end

	local biome = RelicConfig.GetBiomeForFloor(floorId)
	if biome and biome.DropTable and biome.DropTable[tierIndex] then
		return biome.DropTable[tierIndex]
	end

	return RelicConfig.BaseTiers[tierIndex]
end

return table.freeze(Config)
