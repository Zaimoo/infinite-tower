--!strict
-- ReplicatedStorage/Shared/Util/RestedXpRules.luau
-- Rested XP (economy Step 8, E4; GDD §4.2a). Each UTC day since the last accrual adds RestedXpMinutesPerDay minutes
-- to a pool, banked up to RestedXpCapMinutes. While the pool has minutes, combat XP is multiplied by
-- 1 + RestedXpBonus (instead of the Hero XP Potion, never on top of it), and time on a tower floor drains the pool.
-- Save: profile.RestedXp = { Minutes, LastAccrualDay }. Pure: RestedXpService passes the clock and the settings.
local Rules = {}

-- Player attributes the server publishes for the HUD chip and the defeat screen: whole minutes left (0 when empty or
-- the bonus is off) and the bonus in whole percent.
Rules.ATTRIBUTE_MINUTES = "RestedXpMinutes"
Rules.ATTRIBUTE_BONUS = "RestedXpBonusPct"

local DAY = 86400

function Rules.Day(unixTime: number): number
	return math.floor(unixTime / DAY)
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- Creates or repairs profile.RestedXp. A new or damaged pool starts empty on today's date, so it never pays out for
-- days before this feature existed.
function Rules.EnsureState(profile: any, unixTime: number)
	local state = profile.RestedXp
	local today = Rules.Day(unixTime)
	if type(state) ~= "table" then
		profile.RestedXp = { Minutes = 0, LastAccrualDay = today }
		return
	end
	if not finite(state.Minutes) or state.Minutes < 0 then state.Minutes = 0 end
	if not finite(state.LastAccrualDay) or state.LastAccrualDay % 1 ~= 0 or state.LastAccrualDay > today then
		state.LastAccrualDay = today
	end
end

-- Adds the minutes for every UTC day since the last accrual, up to the cap. Returns the minutes added.
function Rules.Accrue(profile: any, unixTime: number, minutesPerDay: number, capMinutes: number): number
	Rules.EnsureState(profile, unixTime)
	local state = profile.RestedXp
	local today = Rules.Day(unixTime)
	local days = today - state.LastAccrualDay
	state.LastAccrualDay = today
	if days <= 0 or not finite(minutesPerDay) or minutesPerDay <= 0 or not finite(capMinutes) then return 0 end
	local before = state.Minutes
	state.Minutes = math.max(before, math.min(math.max(0, capMinutes), before + minutesPerDay * days))
	return state.Minutes - before
end

-- Spends tower time from the pool. Returns true when the pool just ran out.
function Rules.Drain(profile: any, seconds: number): boolean
	local state = profile.RestedXp
	if type(state) ~= "table" or not finite(state.Minutes) or state.Minutes <= 0 or not finite(seconds) or seconds <= 0 then return false end
	state.Minutes = math.max(0, state.Minutes - seconds / 60)
	return state.Minutes <= 0
end

function Rules.Minutes(profile: any): number
	local state = profile and profile.RestedXp
	return if type(state) == "table" and finite(state.Minutes) and state.Minutes > 0 then state.Minutes else 0
end

-- The combat XP multiplier while rested (1 when the bonus is off or the pool is empty).
function Rules.Multiplier(profile: any, bonus: number): number
	if not finite(bonus) or bonus <= 0 or Rules.Minutes(profile) <= 0 then return 1 end
	return 1 + bonus
end

return table.freeze(Rules)
