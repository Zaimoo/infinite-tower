--!strict
-- Phase 6 M7: tower run-loop analytics. Server-only, low-cardinality custom events (names and field values are categories,
-- never free text or ids), and always pcalled so a telemetry failure can never touch gameplay.
local AnalyticsService = game:GetService("AnalyticsService")

local Telemetry = {}

local FIELDS = {
	Enum.AnalyticsCustomFieldKeys.CustomField01.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField02.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField03.Name,
}

local function log(player: Player, event: string, value: number, ...: string)
	local fields: { [string]: string } = {}
	for i, text in { ... } do
		if FIELDS[i] then fields[FIELDS[i]] = text end
	end
	task.spawn(function()
		pcall(function()
			AnalyticsService:LogCustomEvent(player, event, value, fields)
		end)
	end)
end

-- value = floor id; fields = "first" or "repeat", the floor-in-biome slot ("boss" on every 5th floor).
function Telemetry.FloorClear(player: Player, floorId: number, firstClear: boolean, streak: number)
	log(player, "tower_floor_clear", floorId, if firstClear then "first" else "repeat", if floorId % 5 == 0 then "boss" else "alpha", tostring(math.min(streak, 10)))
end

-- value = floors cleared in the run; fields = why it ended, and (for wipes) whether unbanked earnings were lost.
function Telemetry.RunEnd(player: Player, summary: any)
	log(player, "tower_run_end", summary.FloorsCleared, summary.Reason, tostring(math.min(summary.BestStreak, 10)))
	if summary.Reason == "WIPE" then
		log(player, "tower_wipe", summary.HighestFloor, if (summary.LossGold or 0) > 0 or (summary.LossGems or 0) > 0 then "lost_earnings" else "banked")
	end
end

-- Plan §8: one boss or Alpha fight (BossFightTracker.Summary). Field values stay categories: the floor as "F05".."F50",
-- the result, and buckets for power and attempts. Counts that are zero are not sent.
local function powerBand(ratio: number?): string
	if not ratio then return "unknown" end
	if ratio < 0.8 then return "r<0.8" end
	if ratio < 1.0 then return "r0.8-1.0" end
	if ratio < 1.3 then return "r1.0-1.3" end
	if ratio < 1.6 then return "r1.3-1.6" end
	return "r1.6+"
end
Telemetry.PowerBand = powerBand

function Telemetry.BossFight(player: Player, s: any)
	local floor = string.format("F%02d", s.FloorId)
	local attempt = if s.Attempt >= 4 then "4+" else tostring(s.Attempt)
	-- value = fight seconds; fields = result, floor, power band.
	log(player, "tower_boss_fight", math.round(s.Duration), s.Result, floor, powerBand(s.PowerRatio))
	-- value = heroes downed; fields = result, floor, attempt number.
	log(player, "tower_boss_fight_downs", s.Downs, s.Result, floor, attempt)
	-- value = hero hits taken from Specials and Signatures; fields = result, floor, power band.
	log(player, "tower_boss_fight_sig_hits", s.SignatureHits, s.Result, floor, powerBand(s.PowerRatio))
	-- value = count; fields = what it was, floor, result. Dodges by cause, player inputs, and exploit signals.
	local counts = {
		{ "dodge_recall", s.DodgedByRecall },
		{ "dodge_evade", s.DodgedByEvade },
		{ "dodge_move", s.DodgedByMove },
		{ "recall", s.Recalls },
		{ "perfect_recall", s.PerfectRecalls or 0 },
		{ "overdrive", s.Overdrives },
		{ "chase_seconds", math.round(s.ChaseSeconds) },
		{ "sanctuary_seconds", math.round(s.SanctuarySeconds) },
		{ "resets", s.Resets },
		{ "mercy", s.Mercy or 0 }, -- the mercy level (1-3) the squad fought with (plan Step 10)
		{ "leap", s.Leaps or 0 }, -- gap-closer leaps (plan Step 9)
		{ "enraged", s.Enraged or 0 }, -- 1 when the fight reached the enrage (plan Step 9)
	}
	for _, pair in counts do
		if pair[2] > 0 then
			log(player, "tower_boss_fight_detail", pair[2], pair[1], floor, s.Result)
		end
	end
end

return Telemetry
