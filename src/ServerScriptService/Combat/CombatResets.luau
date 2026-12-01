--!strict
-- ServerScriptService/Combat/CombatResets.luau
-- Closes the mid-fight heal exploit (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 2, candidate C6).
--
-- Before this, a squad could be pulled into a floor's Arrival sanctuary (or past a boss's leash) mid-fight: the
-- sanctuary healed it 10% per second while the boss dropped its target and walked home keeping all its damage. A
-- Studio bench run showed the squad going from 73% to 100% HP with the boss untouched.
--
-- Now:
-- * a Biome Boss or floor Alpha that has had no hero to fight for RESET_GRACE seconds (leash, or every hero safe)
--   heals to full and clears its cooldowns, so walking away restarts the fight (CombatTuning key BossResetHeal);
-- * sanctuary healing waits SANCTUARY_PAUSE seconds after a hero was hit, and never runs while the hero's Master
--   is in a boss or Alpha fight (the fight ends with the boss's reset, so retreating still heals, just not for free).
-- Pure: TowerEncounterRuntime and CombatSimulation pass the state in.
local CombatResets = {}

CombatResets.RESET_GRACE = 5
CombatResets.SANCTUARY_PAUSE = 8

export type BossStep = "ENGAGED" | "WAITING" | "RESET" | "IDLE"

-- Call on every boss or Alpha decision. `engaged`: it has a hero to fight. Returns "RESET" once, on the step it heals.
function CombatResets.StepBoss(m: any, now: number, engaged: boolean, enabled: boolean): BossStep
	if engaged then
		m.OutOfCombatSince = nil
		return "ENGAGED"
	end
	local since = m.OutOfCombatSince
	if since == nil then
		m.OutOfCombatSince = now
		return "WAITING"
	end
	if now - since < CombatResets.RESET_GRACE then
		return "WAITING"
	end
	if not enabled or (m.CurrentHP >= m.MaxHP and next(m.Cooldowns or {}) == nil) then
		return "IDLE"
	end
	m.CurrentHP = m.MaxHP
	m.Cooldowns = {}
	m.Phase = 1
	return "RESET"
end

-- `inBossFight`: the hero's Master has an open boss or Alpha fight (BossFightTracker).
function CombatResets.SanctuaryHealAllowed(hero: any, now: number, inBossFight: boolean): boolean
	if inBossFight then
		return false
	end
	return now - (hero.LastDamagedAt or -math.huge) >= CombatResets.SANCTUARY_PAUSE
end

return table.freeze(CombatResets)
