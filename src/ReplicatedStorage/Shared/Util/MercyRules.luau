--!strict
-- ReplicatedStorage/Shared/Util/MercyRules.luau
-- The mercy buff (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 10, candidate C10). Pure.
--
-- After three failed attempts at a floor's boss or Alpha, each further attempt gives the Master's heroes +5% ATK
-- and HP, up to +15% (the 4th attempt +5%, the 5th +10%, the 6th on +15%). A clear removes it. Attempts are the
-- fights BossFightTracker opened on that floor this session; it forgets them on a clear. CombatTuning key BossMercy
-- (off by default). The fight simulator models the same ladder (tools/econ-model/combat.py, `mercy`).
--
-- Shared so the HUD can read the bonus: the server sets ATTRIBUTE (whole percent) on the player.
local MercyRules = {}

MercyRules.FREE_ATTEMPTS = 3
MercyRules.STEP = 0.05
MercyRules.MAX_LEVEL = 3
MercyRules.ATTRIBUTE = "MercyPercent"

-- Mercy level for the next attempt after `failed` attempts that did not clear: 0 to MAX_LEVEL.
function MercyRules.Level(failed: number): number
	return math.clamp(failed - (MercyRules.FREE_ATTEMPTS - 1), 0, MercyRules.MAX_LEVEL)
end

-- ATK and HP multiplier for a level.
function MercyRules.Multiplier(level: number): number
	return 1 + MercyRules.STEP * math.clamp(level, 0, MercyRules.MAX_LEVEL)
end

-- Whole percent for the HUD chip ("Mercy +10%").
function MercyRules.Percent(level: number): number
	return math.round(MercyRules.STEP * 100 * math.clamp(level, 0, MercyRules.MAX_LEVEL))
end

return table.freeze(MercyRules)
