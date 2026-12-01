--!strict
-- ServerScriptService/Combat/AntiKiteRules.luau
-- Anti-kite for tower Biome Bosses and Alphas (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 9, C14 and C15). Pure:
-- TowerEncounterRuntime passes the state in. Raid bosses never use these rules.
--
-- Gap-closer (CombatTuning BossGapCloser): every boss and Alpha kit carries a `Leap` move (FirstBiomeCombat), which
-- normal move selection skips. Once the boss has had nothing it can cast for LEAP_IDLE seconds, and its target is past
-- basic reach but within the leap's range, it leaps: a TARGET_DISC that tracks like any other (Step 5) and, on impact,
-- moves the boss to where it landed (HeroNavigation.Displace stops it at walls).
--
-- Enrage (CombatTuning BossEnrageSeconds, 0 = off): the clock starts on the boss's first action of a fight and stops
-- when the boss gives up (CombatResets). From EnrageSeconds on, every hero fighting it on the floor takes
-- PULSE_ATK x boss ATK per second: a flat amount, so stronger squads hold out longer.
--
-- The fight simulator models both (tools/econ-model/combat.py GAP_CLOSER, `gap_closer`, `enrage_seconds`).
local AntiKiteRules = {}

AntiKiteRules.LEAP = table.freeze({
	WindupSeconds = 1.0,
	RecoverySeconds = 0.8,
	Range = 45,
	Radius = 8,
	DamageMultiplier = 2.0,
	CooldownSeconds = 8.0,
})
AntiKiteRules.LEAP_IDLE = 1.0
AntiKiteRules.PULSE_ATK = 1.0
AntiKiteRules.HUD_WARN_SECONDS = 30 -- the HUD counts down the last 30 s (from 90 s at the default 120 s)

-- The kit's Leap move, or nil.
function AntiKiteRules.LeapMove(kit: { any }): any
	for _, a in kit do
		if a.Leap then
			return a
		end
	end
	return nil
end

-- Called when the boss has nothing it can cast this step. Starts the out-of-reach clock and says whether to leap.
-- `m`: OutOfReachSince, Cooldowns. `distance`: to the target. `basicRange`: the kit's basic attack reach.
function AntiKiteRules.ShouldLeap(m: any, leap: any, distance: number, basicRange: number, now: number, enabled: boolean): boolean
	if m.OutOfReachSince == nil then
		m.OutOfReachSince = now
	end
	if not enabled or leap == nil then
		return false
	end
	if distance <= basicRange or distance > leap.Range then
		return false
	end
	if now < (m.Cooldowns[leap.Id] or 0) then
		return false
	end
	return now - m.OutOfReachSince >= AntiKiteRules.LEAP_IDLE - 1e-6
end

-- Server time the boss enrages at, or nil when its enrage is off or no fight is running.
function AntiKiteRules.EnrageAt(m: any): number?
	local seconds = m.EnrageSeconds
	if m.FightStartedAt == nil or type(seconds) ~= "number" or seconds <= 0 then
		return nil
	end
	return m.FightStartedAt + seconds
end

-- Whole hit points one hero takes from the enrage this tick. `m.EnrageCarry` keeps the fractions, so the total over a
-- second is exactly PULSE_ATK x ATK.
function AntiKiteRules.PulseDamage(m: any, dt: number): number
	local raw = AntiKiteRules.PULSE_ATK * (m.ATK or 0) * math.max(0, dt) + (m.EnrageCarry or 0)
	local whole = math.floor(raw)
	m.EnrageCarry = raw - whole
	return whole
end

-- The fight is over (the boss gave up or reset): clear the out-of-reach and enrage clocks.
function AntiKiteRules.EndFight(m: any)
	m.FightStartedAt = nil
	m.EnrageSeconds = nil
	m.EnrageCarry = nil
	m.EnragedAt = nil
	m.OutOfReachSince = nil
end

return table.freeze(AntiKiteRules)
