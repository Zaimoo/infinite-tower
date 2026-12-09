--!strict
-- ReplicatedStorage/Shared/Util/CeremonyRules.luau
-- How much ceremony a summon, Pit ritual or weapon promotion plays (docs/summon-ceremony-plan.md, GDD §4.1.1).
-- Pure and DataModel-free. The Ceremony setting (SettingsConfig CeremonySummons / CeremonyPit / CeremonyForge) maps
-- the base arrival from SummonCutsceneRules.ResolveArrival. Quick costs time, never information: results, NEW badges,
-- rarity glow and stat changes always show, and a skipped first-discovery cinematic can be replayed.

local CeremonyRules = {}

export type Level = "FULL" | "NEW" | "QUICK"
export type Arrival = "FULL" | "GLIMPSE" | "POSE" | "CARD"
export type ForgeCeremony = "AWAKEN" | "QUENCH" | "HAMMER" | "PANEL" | "LINE"

export type Context = {
	InEncounter: boolean?, -- a tower fight is running around the Master
	CarryingBounty: boolean?, -- the Master's satchel carries an open bounty
	InDuel: boolean?, -- a squad duel is live
}

CeremonyRules.DEFAULT_LEVEL = "NEW" :: Level
CeremonyRules.SKIP_STREAK_HINT = 5
-- Legendary (rarity 5) and higher arrivals play at every level; only a forced context (D6) turns them into cards.
CeremonyRules.ALWAYS_PLAY_MIN_RARITY = 5 -- consecutive skips of one system's cinematic before the "switch to Quick?" toast

function CeremonyRules.NormalizeLevel(level: any): Level
	if level == "FULL" or level == "NEW" or level == "QUICK" then
		return level
	end
	return CeremonyRules.DEFAULT_LEVEL
end

-- D6: the 3D camera is never taken during an active fight, a bounty or a duel.
function CeremonyRules.ContextForcesQuick(ctx: Context?): boolean
	if type(ctx) ~= "table" then
		return false
	end
	return ctx.InEncounter == true or ctx.CarryingBounty == true or ctx.InDuel == true
end

-- The level table (plan §3). Returns the arrival to play and whether the card should offer "Watch arrival".
--   Full:     FULL, GLIMPSE, POSE, CARD as given
--   New only: a repeat's POSE becomes a CARD
--   Quick:    everything is a CARD; FULL and GLIMPSE (first discoveries) offer "Watch arrival"
-- A Legendary+ hero (`rarity`) keeps its arrival under New only and Quick.
-- A context override turns anything into a CARD, still offering the replay of a cinematic it cut.
function CeremonyRules.ApplyLevel(arrival: Arrival, level: any, forcedQuick: boolean?, rarity: number?): (Arrival, boolean)
	local lvl = CeremonyRules.NormalizeLevel(level)
	local cinematic = arrival == "FULL" or arrival == "GLIMPSE"
	if forcedQuick then
		return "CARD", arrival ~= "CARD"
	end
	if arrival ~= "CARD" and type(rarity) == "number" and rarity >= CeremonyRules.ALWAYS_PLAY_MIN_RARITY then
		return arrival, false
	end
	if lvl == "QUICK" then
		return "CARD", cinematic
	end
	if lvl == "NEW" and arrival == "POSE" then
		return "CARD", false
	end
	return arrival, false
end

-- Pit rituals: Full always plays the 3D ritual. New only plays promotion always and synthesis only on a level-up.
-- Quick shows the 2D result only. A forced context also shows the 2D result.
function CeremonyRules.ResolvePit(level: any, kind: "SYNTHESIS" | "PROMOTION", leveledUp: boolean?, forcedQuick: boolean?): boolean
	if forcedQuick then
		return false
	end
	local lvl = CeremonyRules.NormalizeLevel(level)
	if lvl == "QUICK" then
		return false
	elseif lvl == "FULL" then
		return true
	end
	return kind == "PROMOTION" or leveledUp == true
end

-- Weapon promotion (plan PR 5). Full / New only scale with the star reached: AWAKEN at 7★, QUENCH on reaching 4★
-- (the first visible star layer), HAMMER for every other step. Quick: the instant PANEL, or one LINE for a batch.
-- A batch plays one ceremony for its final star.
function CeremonyRules.ResolveForge(level: any, oldStars: number?, newStars: number?, isBatch: boolean?): ForgeCeremony
	local lvl = CeremonyRules.NormalizeLevel(level)
	if lvl == "QUICK" then
		return if isBatch then "LINE" else "PANEL"
	end
	local before = math.floor(oldStars or 1)
	local after = math.floor(newStars or before)
	if after >= 7 and before < 7 then
		return "AWAKEN"
	elseif after >= 4 and before < 4 then
		return "QUENCH"
	end
	return "HAMMER"
end

-- Skip-streak bookkeeping (client session only). Returns the new streak and whether to offer Quick now.
function CeremonyRules.NoteSkip(streak: number?, skipped: boolean, level: any, hintShown: boolean?): (number, boolean)
	if not skipped then
		return 0, false
	end
	local n = math.max(0, math.floor(streak or 0)) + 1
	local offer = n >= CeremonyRules.SKIP_STREAK_HINT and hintShown ~= true and CeremonyRules.NormalizeLevel(level) ~= "QUICK"
	return n, offer
end

-- Cycles the summon-screen chip: New only -> Full -> Quick -> New only.
function CeremonyRules.NextLevel(level: any): Level
	local lvl = CeremonyRules.NormalizeLevel(level)
	if lvl == "NEW" then
		return "FULL"
	elseif lvl == "FULL" then
		return "QUICK"
	end
	return "NEW"
end

return CeremonyRules
