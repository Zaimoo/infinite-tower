--!strict
-- Shared authoritative progress calculations and types for Tower Floor Loop.
local RS = game:GetService("ReplicatedStorage")
local TowerFloorConfig = require(RS.Shared.Config.TowerFloorConfig)
local MobCatalog = require(RS.Shared.Config.MobCatalog)

export type PlayerFloorProgress = {
	FloorId: number,
	CurrentKills: number,
	RequiredKills: number,
	BossSpawned: boolean,
	BossNetId: number?,
	BossDefeated: boolean,
	SurgeSpawned: boolean,
}

local TowerProgress = {}

TowerProgress.BOSS_PARTICIPATION_THRESHOLD = 0.03
-- How far an assigned (sent) squad's heroes roam the floor to find a fight, in studs: the whole floor.
TowerProgress.ASSIGNED_SQUAD_LEASH = 1000

-- Denser floors (GDD §2.5): from Floor 21 every floor fields its full set of extra camps, so kills come ~20% faster
-- and the threshold rises by the same share to keep a floor's length. Floors 1-20 got few extra camps and keep it.
TowerProgress.DenseFloorFrom = 21
TowerProgress.DenseKillScale = 1.2

-- Target kills required to summon the floor boss: round(20 + 1.2 * floorId), x DenseKillScale from DenseFloorFrom.
-- Phase 6 raised it from 12 + 0.5f so floors take longer.
function TowerProgress.GetRequiredKills(floorId: number): number
	if floorId <= 0 then
		return 0
	end
	local scale = if floorId >= TowerProgress.DenseFloorFrom then TowerProgress.DenseKillScale else 1
	return math.max(1, math.round((20 + 1.2 * floorId) * scale))
end

-- Create fresh floor session progress
function TowerProgress.CreateProgress(floorId: number): PlayerFloorProgress
	return {
		FloorId = floorId,
		CurrentKills = 0,
		RequiredKills = TowerProgress.GetRequiredKills(floorId),
		BossSpawned = false,
		BossNetId = nil,
		BossDefeated = false,
		SurgeSpawned = false,
	}
end

-- Mob kill progress values: Regular = 1, Elite = 3
function TowerProgress.GetKillProgressValue(role: string): number
	if role == "ELITE" then
		return 3
	elseif role == "REGULAR" then
		return 1
	end
	return 1
end

-- Advances player kill progress and returns true if boss spawn condition was just triggered
-- `mult` (optional) scales the kill's progress, e.g. the Swarm event's x1.5.
function TowerProgress.RecordKill(progress: PlayerFloorProgress, role: string, mult: number?): boolean
	if progress.BossSpawned or progress.BossDefeated then
		return false
	end
	local add = TowerProgress.GetKillProgressValue(role) * (mult or 1)
	progress.CurrentKills += add
	if progress.CurrentKills >= progress.RequiredKills then
		progress.BossSpawned = true
		return true
	end
	return false
end

-- Personal surge pack: fires once per floor visit when a player's progress crosses SurgeAt of the threshold.
-- Biome Boss floors (every 5th) skip it because the boss itself is the event.
TowerProgress.SurgeAt = 0.5

function TowerProgress.CheckSurge(progress: PlayerFloorProgress): boolean
	if progress.SurgeSpawned or progress.BossSpawned or progress.BossDefeated then
		return false
	end
	if progress.FloorId % 5 == 0 then
		return false
	end
	if progress.CurrentKills >= progress.RequiredKills * TowerProgress.SurgeAt then
		progress.SurgeSpawned = true
		return true
	end
	return false
end
-- Resolves the floor boss template: the biome Boss on floor 5 of a biome, the biome Alpha on floors 1-4.
function TowerProgress.GetFloorBossEnemyId(floorId: number): string
	local floor = TowerFloorConfig.Get(floorId)
	if not floor then
		return "mob_moss_crawler"
	end
	if floor.BossEnemyId then
		return floor.BossEnemyId
	end
	local biome = MobCatalog.Biomes[floor.BiomeIndex]
	if biome then
		return biome.AlphaEnemyId or biome.EliteEnemyId or biome.BossEnemyId
	end
	return "elite_vinebound"
end

-- Checks if player dealt at least 3% of total boss HP
function TowerProgress.CheckParticipation(damageDealt: number, maxHP: number, isKiller: boolean?): boolean
	if isKiller == true then
		return true
	end
	if maxHP <= 0 then
		return false
	end
	return (damageDealt / maxHP) >= TowerProgress.BOSS_PARTICIPATION_THRESHOLD
end

export type RelicCandidate = { UserId: number, Damage: number, IsKiller: boolean }

-- Who gets a boss's contested relic, from the Masters standing on the floor: the killer if present, otherwise the
-- participant with the highest damage share (ties go to the lower UserId), so the relic is never lost. nil if nobody qualifies.
function TowerProgress.PickRelicOwner(candidates: { RelicCandidate }, maxHP: number): number?
	local best: RelicCandidate? = nil
	for _, c in candidates do
		if c.IsKiller then return c.UserId end
		if TowerProgress.CheckParticipation(c.Damage, maxHP, false)
			and (best == nil or c.Damage > best.Damage or (c.Damage == best.Damage and c.UserId < best.UserId)) then
			best = c
		end
	end
	return if best then best.UserId else nil
end

return table.freeze(TowerProgress)
