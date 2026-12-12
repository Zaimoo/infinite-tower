--!strict
-- ServerScriptService/Core/RewardCodeRules.luau
-- Live promo codes edited in Creator Hub (GDD §4.8). RewardsService reads the `promoCodes` experience
-- config through ConfigService (server-only, so clients never see it) and hands the decoded JSON
-- here. The built-in list in Core/RewardCodes stays as the fallback when the config cannot load.
--
-- Config value (JSON object), same shape as RewardCodes:
--   { "WINTER25": { "Reward": { "Gems": 500, "Gold": 10000 }, "Expires": "2026-01-01" } }
-- `Expires` may be a Unix time or a UTC date/time string ("2026-01-01", "2026-01-01T18:00",
-- "2026-01-01T18:00:00Z"); the code stops working at that moment (a bare date means 00:00 UTC).
--
-- Every entry is checked: a typo in Creator Hub must never break redemption or pay out an extra
-- zero. A bad entry is skipped with a reason; the other entries still load.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RewardRules = require(ReplicatedStorage.Shared.Util.RewardRules)

export type Reward = { Gold: number?, Gems: number?, PromotionStones: number? }
export type Code = { Reward: Reward, Expires: number? }

local RewardCodeRules = {}

-- Highest amount one code may pay per currency. Catches a mistyped extra zero; raise on purpose.
RewardCodeRules.MaxReward = table.freeze({ Gold = 10_000_000, Gems = 1_000_000, PromotionStones = 100 })

local ENTRY_FIELDS = { Reward = true, Expires = true }

local function isLeap(y: number): boolean
	return (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
end

local DAYS_IN_MONTH = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- Days since 1970-01-01 for a proleptic Gregorian date (Howard Hinnant's days_from_civil).
local function daysFromCivil(y: number, m: number, d: number): number
	y = if m <= 2 then y - 1 else y
	local era = y // 400
	local yoe = y - era * 400
	local mp = (m + 9) % 12
	local doy = (153 * mp + 2) // 5 + d - 1
	local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
	return era * 146097 + doe - 719468
end

-- "YYYY-MM-DD" with an optional "THH:MM[:SS]" (or a space instead of T) and optional trailing Z.
-- Always UTC. Returns nil for anything else, including impossible dates like 2026-02-30.
function RewardCodeRules.ParseUtcTime(text: string): number?
	local ys, ms, ds, rest = string.match(text, "^%s*(%d%d%d%d)%-(%d%d)%-(%d%d)(.-)%s*$")
	if not ys then return nil end
	local y, m, d = tonumber(ys) :: number, tonumber(ms) :: number, tonumber(ds) :: number
	local hour, minute, second = 0, 0, 0
	if rest ~= "" and rest ~= "Z" then
		local hs, mins, secs = string.match(rest, "^[T ](%d%d):(%d%d)(.-)Z?$")
		if not hs then return nil end
		hour, minute = tonumber(hs) :: number, tonumber(mins) :: number
		if secs ~= "" then
			local s = string.match(secs, "^:(%d%d)$")
			if not s then return nil end
			second = tonumber(s) :: number
		end
	end
	if m < 1 or m > 12 then return nil end
	local monthDays = if m == 2 and isLeap(y) then 29 else DAYS_IN_MONTH[m]
	if d < 1 or d > monthDays or hour > 23 or minute > 59 or second > 59 then return nil end
	return daysFromCivil(y, m, d) * 86400 + hour * 3600 + minute * 60 + second
end

local function parseReward(raw: any): (Reward?, string?)
	if type(raw) ~= "table" then return nil, "Reward must be an object like { \"Gems\": 100 }" end
	local reward: Reward = {}
	local paysSomething = false
	for field, amount in raw do
		local cap = RewardCodeRules.MaxReward[field]
		if not cap then
			return nil, `unknown reward "{tostring(field)}" (use Gold, Gems or PromotionStones)`
		end
		if type(amount) ~= "number" or amount ~= amount or amount % 1 ~= 0 or amount <= 0 then
			return nil, `{field} must be a whole number above 0`
		end
		if amount > cap then return nil, `{field} {amount} is over the cap of {cap}` end
		(reward :: any)[field] = amount
		paysSomething = true
	end
	if not paysSomething then return nil, "Reward pays nothing" end
	return reward, nil
end

local function parseExpires(raw: any): (number?, string?)
	if raw == nil then return nil, nil end
	if type(raw) == "number" then
		if raw ~= raw or raw % 1 ~= 0 or raw <= 0 or raw >= 2 ^ 53 then return nil, "Expires must be a whole Unix time" end
		return raw, nil
	end
	if type(raw) == "string" then
		local t = RewardCodeRules.ParseUtcTime(raw)
		if not t then return nil, `Expires "{raw}" is not a UTC date like 2026-01-01 or 2026-01-01T18:00` end
		return t, nil
	end
	return nil, "Expires must be a Unix time or a UTC date string"
end

-- Parses the decoded config value. Returns the valid codes and one message per skipped entry.
function RewardCodeRules.Parse(raw: any): ({ [string]: Code }, { string })
	local codes: { [string]: Code } = {}
	local problems: { string } = {}
	if type(raw) ~= "table" then
		table.insert(problems, "the value must be a JSON object of codes")
		return codes, problems
	end
	for key, entry in raw do
		local name = tostring(key)
		if type(key) ~= "string" or RewardRules.NormalizeCode(key) ~= key then
			table.insert(problems, `{name}: codes must be UPPERCASE letters and digits, at most 24 characters`)
			continue
		end
		if type(entry) ~= "table" then
			table.insert(problems, `{name}: entry must be an object with a Reward`)
			continue
		end
		local bad: string? = nil
		for field in entry do
			if not ENTRY_FIELDS[field] then
				bad = `unknown field "{tostring(field)}" (use Reward and Expires)`
				break
			end
		end
		local reward, rewardProblem = parseReward(entry.Reward)
		local expires, expiresProblem = parseExpires(entry.Expires)
		bad = bad or rewardProblem or expiresProblem
		if bad or not reward then
			table.insert(problems, `{name}: {bad or "invalid"}`)
			continue
		end
		codes[key] = { Reward = reward, Expires = expires }
	end
	table.sort(problems)
	return codes, problems
end

-- Built-in codes overlaid with live ones. A live entry replaces a built-in code with the same key,
-- so a shipped code can be retired from Creator Hub by giving it a past Expires.
function RewardCodeRules.Merge(builtIn: { [string]: any }, live: { [string]: Code }): { [string]: any }
	local merged: { [string]: any } = table.clone(builtIn)
	for key, entry in live do merged[key] = entry end
	return merged
end

return RewardCodeRules
