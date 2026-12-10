--!strict
-- Executable Part 3/4 Tower Combat registry covering all 10 biomes, 40 enemies, and 50 floors.
-- Native articulated parts and authored pose clips; no uploaded Roblox asset IDs are implied.
local MobCatalog = require(script.Parent.MobCatalog)
local TowerFloorConfig = require(script.Parent.TowerFloorConfig)
local SupportRules = require(script.Parent.Parent.Util.SupportRules)
local RaidConfig = require(script.Parent.RaidConfig)

local C: any = {
	ReleaseEnabled = true,
	RespawnSeconds = 25, -- fallback for slots outside any camp
	BossRespawnSeconds = 300,
	-- Phase 6 M1: a camp respawns as a wave once every member is dead.
	CampRespawnSeconds = 10,
	CampMaxWaitSeconds = 45, -- a lone survivor cannot hold the rest of its camp back forever
	PlayerSpawnScale = 0.4, -- +40% camp members per extra Master on the floor
	-- Live-mob budget per floor: the densest floors field 51 camp mobs, ~6 camp supports, two patrols (up to 8)
	-- and a surge pack (4), so a solo Master sees the whole floor; extra Masters' scaled-in members fill the
	-- rest. ~102 entities with six five-hero squads (was 48 before the denser-camps change).
	MaxLiveMobsPerFloor = 72,
	PatrolSlotBase = 40000, -- patrol members (Phase E): PatrolSlotBase + patrol * 10 + member
	PatrolRespawnSeconds = 20, -- a wiped patrol returns at its route start after this
	PatrolClearRadius = 40, -- ...but waits while anyone stands this close to that start
	PatrolLeash = 45,
	SupportSlotBase = 50000, -- a camp's support member (Phase D): SupportSlotBase + camp index
	ExtraSlotBase = 60000, -- scaled-in camp members; layout slots are small integers
	SurgeRegulars = 3, -- plus one Elite, spawned when a player crosses TowerProgress.SurgeAt
	SurgeMinDistance = 25,
	SurgeMaxDistance = 35,
	AnchorLocal = Vector3.new(0, 0, 12),
	AcquisitionRange = 95,
	LeashRange = 105,
	AssetStatus = "LOCAL_AUTHORED_UNVERIFIED",
	PublishedAccess = "NOT_VERIFIED",
	Entries = {},
	Floors = {},
}

local function move(id: string, slot: string, shape: string, windup: number, recovery: number, range: number, radius: number, damage: number, cooldown: number, travel: number?)
	local flight = travel or 0
	return {
		Id = id,
		AnimationKey = slot,
		Shape = shape,
		WindupSeconds = windup,
		TravelSeconds = flight,
		ImpactOffsetSeconds = windup + flight,
		RecoverySeconds = recovery,
		Range = range,
		Radius = radius,
		HalfArcCos = .05,
		DamageMultiplier = damage,
		CooldownSeconds = cooldown,
		MaxLatenessSeconds = .45,
		TargetRule = "QUALIFIED_LIVE_UNSAFE_SAME_ROOM",
		ImpactRule = if shape == "PROJECTILE" then "SERVER_SWEPT_PROJECTILE_SAME_FLOOR_ONCE" else "SCHEDULED_SERVER_SHAPE_ONCE",
		TelegraphGeometry = shape,
	}
end

local rootHeightByFamily: { [string]: number } = {
	CRAWLER = 1.3,
	INSECT = 1.3,
	CRUSTACEAN = 1.6,
	SCORPION = 2.2,
	QUADRUPED = 2.4,
	AVIAN = 2.8,
	SMALL_BIPED = 2.1,
	FUNGAL_BIPED = 3.0,
	CASTER_BIPED = 3.5,
	WEAPON_BIPED = 3.5,
	ARMORED_BIPED = 3.8,
	ROOTED_BIPED = 4.3,
	HEAVY_BIPED = 4.6,
	TREANT = 5.5,
	ROYAL_BIPED = 8.0,
	SERPENT = 4.2,
	GIANT_AVIAN = 7.2,
	STONE_COLOSSUS = 8.5,
	FUNGAL_COLOSSUS = 8.0,
	FORGE_COLOSSUS = 9.5,
	GROVE_COLOSSUS = 9.8,
	ARCANE_COLOSSUS = 8.8,
	ROYAL_COLOSSUS = 9.8,
}

for enemyId, cat in pairs(MobCatalog.Entries) do
	local role = cat.Role
	local family = cat.Rig.ProposedFamily
	local height = cat.Bounds.Height
	local rootHeight = rootHeightByFamily[family] or math.max(1.3, math.round(height * 0.48 * 10) / 10)
	local isBoss = role == "BOSS"
	local isElite = role == "ELITE"
	local basicAttackSpec = cat.Attacks[1]
	local isProjectile = basicAttackSpec and basicAttackSpec.Kind == "PROJECTILE"

	local requiredSlots = { "Idle", "Locomotion", "BasicAttack", "HitReaction", "Death" }
	if isElite then
		table.insert(requiredSlots, "Special")
	elseif isBoss then
		table.insert(requiredSlots, "Awakening")
		table.insert(requiredSlots, "Signature1")
		table.insert(requiredSlots, "Signature2")
	end

	local attacks: { any }
	if enemyId == "mob_moss_crawler" then
		attacks = { move("moss_bite", "BasicAttack", "ARC", .65, .65, 7, 0, 1, 1.8) }
	elseif enemyId == "elite_vinebound" then
		attacks = {
			move("vine_cleave", "BasicAttack", "ARC", .9, .8, 9, 0, 1, 2.4),
			move("root_bloom", "Special", "TARGET_DISC", 1.4, 1, 34, 9, 1.25, 8),
		}
	elseif enemyId == "boss_mossbound_guardian" then
		attacks = {
			move("guardian_crush", "BasicAttack", "ARC", 1.1, 1, 13, 0, 1, 3),
			move("moss_quake", "Signature1", "SELF_DISC", 1.8, 1.2, 22, 22, 1.2, 10),
			move("sweeping_roots", "Signature2", "TARGET_DISC", 2.2, 1.5, 55, 13, 1.4, 14),
		}
	elseif isBoss then
		attacks = {
			move(enemyId .. "_basic", "BasicAttack", "ARC", 1.1, 1.0, 14, 0, 1.0, 3.0),
			move(enemyId .. "_signature_1", "Signature1", "SELF_DISC", 1.8, 1.2, 22, 22, 1.2, 10.0),
			move(enemyId .. "_signature_2", "Signature2", "TARGET_DISC", 2.2, 1.5, 55, 13, 1.4, 14.0),
		}
	elseif cat.Alpha then
		-- Floor Alpha: the Elite kit plus a boss-lite self quake, so it plays differently from a camp Elite.
		attacks = {
			move(enemyId .. "_basic", "BasicAttack", "ARC", .9, .8, 10.5, 0, 1.0, 2.2),
			move(enemyId .. "_special", "Special", "TARGET_DISC", 1.4, 1.0, 34, 10, 1.3, 7.0),
			move(enemyId .. "_quake", "Special", "SELF_DISC", 1.6, 1.1, 16, 16, 1.2, 11.0),
		}
	elseif isElite then
		attacks = {
			move(enemyId .. "_basic", "BasicAttack", "ARC", .9, .8, 9.5, 0, 1.0, 2.4),
			move(enemyId .. "_special", "Special", "TARGET_DISC", 1.4, 1.0, 34, 9, 1.25, 8.0),
		}
	elseif cat.Support then
		-- Support (Phase D): its kit cast first, then a weak bolt it only uses once no ally is left.
		local kit = SupportRules.Kits[cat.Support]
		attacks = {
			move(enemyId .. "_kit", "BasicAttack", kit.Shape, kit.Windup, kit.Recovery, kit.Range, kit.Radius, 0, kit.Cooldown),
			move(enemyId .. "_bolt", "BasicAttack", "PROJECTILE", .65, .75, 28, 2.4, 1.0, 2.6, .35),
		}
	elseif isProjectile then
		attacks = {
			move(enemyId .. "_basic", "BasicAttack", "PROJECTILE", .65, .75, 32, 2.4, 1.0, 2.2, .35),
		}
	else
		attacks = {
			move(enemyId .. "_basic", "BasicAttack", "ARC", .68, .68, 7.5, 0, 1.0, 1.9),
		}
	end

	-- Step 9 (C14) gap-closer: every Biome Boss and Alpha carries a Leap, which normal move selection skips; only
	-- TowerEncounterRuntime's anti-kite rule casts it, with CombatTuning BossGapCloser on (AntiKiteRules). Bosses reuse
	-- their Awakening clip and Alphas their Special until leap clips exist.
	if isBoss or cat.Alpha then
		local leap = move(enemyId .. "_leap", if isBoss then "Awakening" else "Special", "TARGET_DISC", 1.0, .8, 45, 8, 2.0, 8.0)
		leap.Leap = true
		table.insert(attacks, leap)
	end

	C.Entries[enemyId] = {
		EnemyId = enemyId,
		DisplayName = cat.DisplayName,
		BiomeId = cat.BiomeId,
		Role = role,
		Alpha = cat.Alpha == true,
		Support = cat.Support,
		Height = if enemyId == "mob_moss_crawler" then 3.2 else height,
		Width = cat.Bounds.Width,
		Depth = cat.Bounds.Depth,
		RootHeight = rootHeight,
		MoveSpeed = if isBoss then 7 elseif isElite then 9 elseif cat.Support then 10 elseif isProjectile then 10 else 12,
		AggroRange = if isBoss then 75 elseif isElite then 48 elseif cat.Support then 46 elseif isProjectile then 44 else 38,
		MaxHP = if isBoss then 16326 elseif isElite then 2200 elseif cat.Support then math.round(850 * SupportRules.HpScale) else 850,
		ATK = if isBoss then 66 elseif isElite then 35 elseif cat.Support then math.round(18 * SupportRules.AtkScale) else 18,
		Gold = if isBoss then 991 elseif isElite then 210 else 80,
		RigFamily = if enemyId == "mob_moss_crawler" then "SIX_LEGGED_CRAWLER" else family,
		CatalogFamily = family,
		ModelSource = "Assets.TowerEnemyRigs",
		ClipSource = "Assets.TowerEnemyClips",
		RequiredSlots = requiredSlots,
		Attacks = attacks,
	}
end

-- Raid bosses (docs/raid-boss-plan.md): kits come from RaidConfig. Until the Blender meshes are uploaded
-- they render with the procedural rig of a matching colossus family, in a matching biome palette.
-- RaidService overrides HP and ATK at spawn; the enrage move stays on cooldown until Phase 2.
local RAID_LOOK: { [string]: { Family: string, Biome: string } } = {
	HOLLOW_KING = { Family = "ROYAL_COLOSSUS", Biome = "abyssal_throne" },
	THOUSAND_EYED = { Family = "ARCANE_COLOSSUS", Biome = "astral_archives" },
	BROODMOTHER = { Family = "FUNGAL_COLOSSUS", Biome = "corrupted_grove" },
	SHARDBOUND = { Family = "STONE_COLOSSUS", Biome = "frozen_citadel" },
}
local function raidMove(a: any, slot: string, cooldown: number)
	local range = if a.Shape == "TARGET_DISC" then 60 else a.Radius
	local radius = if a.Shape == "ARC" then 0 elseif a.Shape == "PROJECTILE" then 2.6 else a.Radius
	local m = move(a.Id, slot, a.Shape, a.Windup, if a.Signature then 1.4 else 0.9, range, radius, a.DamageMult, cooldown, if a.Shape == "PROJECTILE" then .4 else nil)
	if a.Shape == "ARC" then m.HalfArcCos = math.cos(math.rad((a.ArcDegrees or 100) / 2)) end
	m.Signature = a.Signature == true
	return m
end
function C.RaidEnemyId(bossId: string): string
	return "raid_" .. string.lower(bossId)
end
function C.RaidEnrageAttackId(bossId: string): string?
	local boss = RaidConfig.Get(bossId)
	return boss and boss.Enrage.Id
end
for _, boss in RaidConfig.Bosses do
	local look = RAID_LOOK[boss.Id]
	local attacks = { raidMove(boss.Basic, "BasicAttack", boss.AttackInterval) }
	for i, sig in boss.Signatures do
		table.insert(attacks, raidMove(sig, if i == 1 then "Signature1" else "Signature2", 9 + i * 4))
	end
	table.insert(attacks, raidMove(boss.Enrage, "Signature2", 12))
	local id = C.RaidEnemyId(boss.Id)
	C.Entries[id] = {
		EnemyId = id,
		DisplayName = RaidConfig.FullName(boss),
		BiomeId = look.Biome,
		Role = "BOSS",
		Raid = boss.Id,
		Alpha = false,
		Height = boss.Height,
		Width = boss.HitRadius * 1.6,
		Depth = boss.HitRadius * 1.4,
		RootHeight = rootHeightByFamily[look.Family] or 9,
		MoveSpeed = boss.MoveSpeed,
		AggroRange = RaidConfig.ArenaRadius * 2,
		MaxHP = 1,
		ATK = 1,
		Gold = 0,
		RigFamily = look.Family,
		CatalogFamily = look.Family,
		ModelSource = "Assets.TowerEnemyRigs",
		ClipSource = "Assets.TowerEnemyClips",
		RequiredSlots = { "Idle", "Locomotion", "BasicAttack", "HitReaction", "Death", "Awakening", "Signature1", "Signature2" },
		Attacks = attacks,
	}
end

-- Per-floor placements come from TowerLayout, which lives in ServerScriptService.Core so its ~250 KB of layout data
-- never replicates. Floors is filled wherever that module is reachable (the server, Studio, the specs) and stays
-- empty on clients, which only need enemy kits; per-floor enemy counts for the UI are TowerFloorConfig.FloorEnemyCounts.
do
	local serverScripts = game:GetService("ServerScriptService")
	local core = serverScripts and serverScripts:FindFirstChild("Core")
	local layoutModule = core and core:FindFirstChild("TowerLayout")
	if layoutModule then
		local Layout = require(layoutModule :: any)
		for floorId = 1, TowerFloorConfig.FloorCount do
			local floor = assert(TowerFloorConfig.Get(floorId))
			C.Floors[floorId] = Layout.Placements(MobCatalog.Biomes[floor.BiomeIndex], floor.IndexInBiome, floorId)
		end
	end
end
function C.Get(id: string)
	return C.Entries[id]
end

function C.Attack(enemyId: string, attackId: string)
	local e = C.Get(enemyId)
	if e then
		for _, a in e.Attacks do
			if a.Id == attackId then
				return a
			end
		end
	end
	return nil
end

local function freeze(t: any)
	for _, v in pairs(t) do
		if type(v) == "table" and not table.isfrozen(v) then
			freeze(v)
		end
	end
	return table.freeze(t)
end

return freeze(C)
