--!strict
-- ServerScriptService/Combat/CombatXpRules.luau
-- How much combat XP one kill grants each participating hero (economy Step 7, E4; GDD §4.2a).
-- * Live (EconomyTuning CombatXpCurve off): PitBalanceConfig.CombatXP, 25 / 65 / 150 for Regular / Elite / Boss, each grant
--   capped at MaxGrant. Alphas now grant the Elite amount; before Step 7 they fell through to the Regular one.
-- * Curve on: 7 / 20 / 35 / 65 (Regular / Elite / Alpha / Boss) x CombatXpFloorGrowth^(floor - 1), and 5x for a floor
--   boss the Master has never cleared. The grant cap becomes the amount itself, so deep floors are not flattened.
-- Pure: CombatSimulation passes the settings it read from EconomyTuningService.
local Rules = {}

Rules.Curve = table.freeze({ REGULAR = 7, ELITE = 20, ALPHA = 35, BOSS = 65 })
Rules.BossFirstClearMultiplier = 5

export type Settings = { Curve: boolean, Growth: number }

-- Returns the XP to grant and the per-grant cap PitService applies (both before the Hero XP Potion).
function Rules.Amount(live: any, role: string?, floorId: number?, settings: Settings, firstClear: boolean): (number, number)
	if not settings.Curve then
		local amount = if role == "BOSS" then live.Boss elseif role == "ELITE" or role == "ALPHA" then live.Ring2 else live.Ring1
		return amount, live.MaxGrant
	end
	local floor = if type(floorId) == "number" and floorId == floorId and floorId >= 1 then math.floor(floorId) else 1
	local growth = if type(settings.Growth) == "number" and settings.Growth == settings.Growth and settings.Growth >= 1 then settings.Growth else 1
	local base = Rules.Curve[role or "REGULAR"] or Rules.Curve.REGULAR
	local amount = base * growth ^ (floor - 1)
	if role == "BOSS" and firstClear then
		amount *= Rules.BossFirstClearMultiplier
	end
	amount = math.max(1, math.round(amount))
	return amount, amount
end

return table.freeze(Rules)
