--!strict
-- ServerScriptService/Combat/BossPhaseRules.luau
-- A tower Biome Boss's Phase 2 (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 8, candidate C5). Pure:
-- TowerEncounterRuntime passes the state in.
--
-- Live (CombatTuning BossPhase2 off): Phase 2 is cosmetic. It starts at 50% HP and ends if the boss heals back over.
-- Real Phase 2 (BossPhase2 on), as in the fight simulator (tools/econ-model/combat.py, `phase2`):
-- * it starts at 55% HP and holds until the boss is back at full HP (a reset, CombatResets);
-- * Signature cooldowns are multiplied by 0.75 when they are set;
-- * from Biome 3, a Signature 1 impact makes Signature 2 ready at once (the combo).
-- Raid bosses keep their own phases (RaidService) and never use these rules.
local BossPhaseRules = {}

BossPhaseRules.LIVE_THRESHOLD = 0.5
BossPhaseRules.THRESHOLD = 0.55
BossPhaseRules.SIGNATURE_COOLDOWN_SCALE = 0.75
BossPhaseRules.COMBO_BIOME = 3

-- Biome index of a tower floor: Floors 1-5 are Biome 1, 6-10 Biome 2, and so on.
function BossPhaseRules.Biome(floorId: number): number
	return (floorId - 1) // 5 + 1
end

function BossPhaseRules.IsSignature(move: any): boolean
	return move ~= nil and (move.Signature == true or move.AnimationKey == "Signature1" or move.AnimationKey == "Signature2")
end

-- The boss's phase for this step. `m`: CurrentHP, MaxHP, Phase (last step's), Enraged (raid).
function BossPhaseRules.Phase(m: any, enabled: boolean): number
	if m.Enraged then
		return 2
	end
	local hp, max = m.CurrentHP, math.max(1, m.MaxHP)
	if not enabled then
		return if hp <= max * BossPhaseRules.LIVE_THRESHOLD then 2 else 1
	end
	if hp <= max * BossPhaseRules.THRESHOLD or (m.Phase == 2 and hp < max) then
		return 2
	end
	return 1
end

-- Multiplier on a move's cooldown when it is set.
function BossPhaseRules.CooldownScale(move: any, phase: number, enabled: boolean): number
	if enabled and phase >= 2 and BossPhaseRules.IsSignature(move) then
		return BossPhaseRules.SIGNATURE_COOLDOWN_SCALE
	end
	return 1
end

-- On a Signature 1 impact: the id of the Signature 2 to make ready at once, or nil when there is no combo.
function BossPhaseRules.ComboFollowUp(kit: { any }, move: any, phase: number, floorId: number, enabled: boolean): string?
	if not enabled or phase < 2 or move == nil or move.AnimationKey ~= "Signature1" then
		return nil
	end
	if BossPhaseRules.Biome(floorId) < BossPhaseRules.COMBO_BIOME then
		return nil
	end
	for _, a in kit do
		if a.AnimationKey == "Signature2" then
			return a.Id
		end
	end
	return nil
end

return table.freeze(BossPhaseRules)
