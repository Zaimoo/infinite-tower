--!strict
-- ServerScriptService/Combat/BossCurveRules.luau
-- Heavy Signatures (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 7, candidate C3). Pure.
--
-- CombatTuning SignatureDamageScale blends each cast's damage multiplier from the kit's (live) value to the v4 one:
-- live + (v4 - live) x scale, so the key can ramp 0.25 -> 0.5 -> 1. At 0 every cast keeps its kit's multiplier.
-- * a Biome Boss's Signature 1 goes 1.2 -> 3.25 and Signature 2 1.4 -> 3.9;
-- * an Alpha's targeted Special goes 1.3 -> 2.25 and its quake 1.2 -> 2.0.
-- Basic attacks, the Step 9 Leap, camp Elites and raid bosses keep their kits. The boss HP and ATK curve (C3b, C3c)
-- lives in StatBalance.BossCurveStats. The fight simulator uses the same numbers (tools/econ-model/combat.py
-- `signature_mults`, `alpha_special_mults`).
local BossCurveRules = {}

BossCurveRules.BOSS = table.freeze({ Signature1 = 3.25, Signature2 = 3.9 })
BossCurveRules.ALPHA = table.freeze({ TARGET_DISC = 2.25, SELF_DISC = 2.0 })

-- Telegraphed red-zone attacks (Elite Specials, Alpha Specials/Quakes, Biome Boss Signatures) carry a light
-- % MaxHP damage floor capped at TelegraphFloorCap x the flat hit, so standing in telegraphs still threatens
-- tanky/high-rarity heroes without letting early-floor mobs chunk far-above-curve visitors.
BossCurveRules.TelegraphFloor = table.freeze({
	ELITE = table.freeze({ Special = 0.25 }),
	ALPHA = table.freeze({ Special = 0.30 }),
	BOSS = table.freeze({ Signature1 = 0.35, Signature2 = 0.45 }),
})
BossCurveRules.TelegraphFloorCap = 2.5

function BossCurveRules.TelegraphFloorFraction(move: any, role: string?): number?
	if move == nil or move.Leap or role == nil then
		return nil
	end
	if move.Shape ~= "TARGET_DISC" and move.Shape ~= "SELF_DISC" then
		return nil
	end
	local byRole = (BossCurveRules.TelegraphFloor :: any)[role]
	return if byRole then byRole[move.AnimationKey] else nil
end

function BossCurveRules.ApplyTelegraphFloor(flatAmount: number, targetMaxHP: number?, move: any, role: string?): number
	if type(targetMaxHP) ~= "number" or targetMaxHP <= 0 or targetMaxHP ~= targetMaxHP then
		return flatAmount
	end
	local fraction = BossCurveRules.TelegraphFloorFraction(move, role)
	if not fraction then
		return flatAmount
	end
	local floorDamage = math.min(math.round(targetMaxHP * fraction), math.round(flatAmount * BossCurveRules.TelegraphFloorCap))
	return math.max(flatAmount, floorDamage)
end

-- The v4 multiplier for a move, or nil when the move keeps its kit's. `role`: "BOSS" or "ALPHA" (BossFightRole).
function BossCurveRules.Target(move: any, role: string?): number?
	if move == nil or move.Leap then
		return nil
	end
	if role == "BOSS" then
		return BossCurveRules.BOSS[move.AnimationKey]
	elseif role == "ALPHA" and move.AnimationKey == "Special" then
		return BossCurveRules.ALPHA[move.Shape]
	end
	return nil
end

-- The damage multiplier for this cast. `scale` is SignatureDamageScale (clamped to 0-1).
function BossCurveRules.Multiplier(move: any, role: string?, scale: number?): number
	local live = move.DamageMultiplier
	local v4 = BossCurveRules.Target(move, role)
	if v4 == nil or type(scale) ~= "number" or scale ~= scale or scale <= 0 then
		return live
	end
	return live + (v4 - live) * math.clamp(scale, 0, 1)
end

return table.freeze(BossCurveRules)
