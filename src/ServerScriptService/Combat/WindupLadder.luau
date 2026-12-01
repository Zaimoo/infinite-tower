--!strict
-- ServerScriptService/Combat/WindupLadder.luau
-- Wind-ups shorten with depth (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 6, candidate C4). Pure.
--
-- With CombatTuning TelegraphWindupScale on, TowerEncounterRuntime passes the result to AttackTimeline.Start as
-- `overrides.WindupSeconds`. Biome b = (FloorId - 1) // 5 + 1 and t = clamp((b - 2) / 8, 0, 1), so Biomes 1-2 keep
-- the kit's wind-ups and Biome 10 uses the short ones:
-- * a boss's Signature 1 goes from its kit wind-up (1.8 s) towards 1.2 s, Signature 2 (2.2 s) towards 1.4 s;
-- * an Elite's or Alpha's Special shrinks by up to 0.4/1.4 of its wind-up (1.4 s -> 1.0 s, the Alpha quake 1.6 s ->
--   about 1.14 s);
-- * never below 1.0 s (mobile ping), and never longer than the kit's.
-- Basic attacks, support kits and raid bosses keep their kit wind-ups. The fight simulator models the same ladder
-- (tools/econ-model/combat.py `build_kit`, `windup_ladder`).
local WindupLadder = {}

WindupLadder.MIN_WINDUP = 1.0
WindupLadder.SIGNATURE1_TARGET = 1.2
WindupLadder.SIGNATURE2_TARGET = 1.4
WindupLadder.SPECIAL_CUT = 0.4 / 1.4

-- Ladder position of a tower floor: 0 for Biomes 1-2, rising to 1 at Biome 10 (Floors 46-50).
function WindupLadder.Depth(floorId: number): number
	local biome = (floorId - 1) // 5 + 1
	return math.clamp((biome - 2) / 8, 0, 1)
end

-- The wind-up for this cast of `move` on `floorId`, or nil when the ladder leaves it at the kit's.
function WindupLadder.Windup(move: any, floorId: number): number?
	local kit = move and move.WindupSeconds
	if type(kit) ~= "number" then
		return nil
	end
	local t = WindupLadder.Depth(floorId)
	if t <= 0 then
		return nil
	end
	local w
	if move.AnimationKey == "Signature1" then
		w = kit - t * (kit - WindupLadder.SIGNATURE1_TARGET)
	elseif move.AnimationKey == "Signature2" then
		w = kit - t * (kit - WindupLadder.SIGNATURE2_TARGET)
	elseif move.AnimationKey == "Special" then
		w = kit * (1 - t * WindupLadder.SPECIAL_CUT)
	else
		return nil
	end
	w = math.min(kit, math.max(WindupLadder.MIN_WINDUP, w))
	return if w < kit then w else nil
end

return table.freeze(WindupLadder)
