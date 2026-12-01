--!strict
-- ServerScriptService/Combat/RecallRules.luau
-- The Recall whistle's rules (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 3: C1, C1b, C1c, C2). Pure:
-- CombatSimulation and TowerEncounterRuntime pass the state in.
--
-- * Cooldown (C1) and pacify (C1b) come from CombatTuning (RecallCooldown, RecallPacify). Live: 6 s and 2 s.
-- * Landing spot (C1c): the squad lands RecallLandingOffset studs behind the Master, away from the boss or Alpha they
--   are fighting. Live: 0, on the Master.
-- * Perfect Recall (C2): a hero that a Special or Signature would have hit within PERFECT_WINDOW seconds gains
--   PerfectRecallGauge skill gauge. Live: 0, off.
local RecallRules = {}

RecallRules.PERFECT_WINDOW = 0.5
RecallRules.MAX_GAUGE = 100

export type Settings = {
	Cooldown: number,
	Pacify: number,
	LandingOffset: number,
	PerfectGauge: number,
}

-- `tuning`: a CombatTuningService (anything with Get(key, player)).
function RecallRules.Settings(tuning: any, player: Player?): Settings
	return {
		Cooldown = tuning:Get("RecallCooldown", player),
		Pacify = tuning:Get("RecallPacify", player),
		LandingOffset = tuning:Get("RecallLandingOffset", player),
		PerfectGauge = tuning:Get("PerfectRecallGauge", player),
	}
end

-- Where the squad gathers: `offset` studs from the Master, straight away from the boss on the ground plane. With no
-- boss, no offset, or a boss on top of the Master, it is the Master's spot.
function RecallRules.LandingSpot(masterPos: Vector3, bossPos: Vector3?, offset: number): Vector3
	if not bossPos or offset <= 0 then
		return masterPos
	end
	local away = Vector3.new(masterPos.X - bossPos.X, 0, masterPos.Z - bossPos.Z)
	if away.Magnitude < 0.1 then
		return masterPos
	end
	return masterPos + away.Unit * offset
end

-- An enemy action that lands within `within` seconds of `now` and has not landed yet. Allies' support casts and basic
-- attacks do not count: the window rewards dodging Specials and Signatures, as in the fight simulator.
function RecallRules.ThreatLandsWithin(action: any, definition: any, now: number, within: number): boolean
	if not action or action.Impacted or action.Status ~= "WINDUP" then
		return false
	end
	local shape = (definition and definition.Shape) or action.Shape or ""
	if string.sub(shape, 1, 4) == "ALLY" then
		return false
	end
	if (action.AnimationKey or (definition and definition.AnimationKey)) == "BasicAttack" then
		return false
	end
	local remaining = action.StartServerTime + action.ImpactOffsetSeconds - now
	return remaining >= 0 and remaining <= within
end

-- Skill gauge after a Perfect Recall.
function RecallRules.PerfectGauge(current: number?, gain: number): number
	return math.clamp((current or 0) + gain, 0, RecallRules.MAX_GAUGE)
end

return table.freeze(RecallRules)
