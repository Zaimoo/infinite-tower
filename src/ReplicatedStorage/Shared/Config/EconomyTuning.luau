--!strict
-- ReplicatedStorage/Shared/Config/EconomyTuning.luau
-- The economy switchboard (docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §4). Every economy and progression change in
-- that plan ships behind one of these keys. Each default is today's live behaviour, so merging a step changes nothing
-- until its key is set in the experience's configs (ConfigService, read by ServerScriptService/Core/EconomyTuningService)
-- or, in Studio, with ConfigService:SetTestingValue.
--
-- Scope:
-- * "Global": one value for the whole server, read from the universe config only (never an experiment arm). The
--   server mirrors every global key to ReplicatedStorage attributes (ATTRIBUTE_PREFIX .. key), so shared modules read
--   them the same way on client and server with EconomyTuning.Read(key). Keys with `AtStart` (they change mob stats
--   or caps) keep the value the server loaded first; a published change reaches new servers.
-- * "Player": may differ per player (experiments). Players are enrolled at join. Server code reads them with
--   EconomyTuningService:Get(key, player); keys in ClientKeys are copied to player attributes for the client.

export type Spec = {
	Default: number | boolean,
	Min: number?, -- numbers only: values outside [Min, Max] fall back to Default
	Max: number?,
	Step: number, -- ECONOMY_IMPLEMENTATION_PLAN.md step that reads the key
	Scope: "Global" | "Player",
	AtStart: boolean?, -- global keys only: the first loaded value is kept for the server's lifetime
	Note: string,
}

local EconomyTuning = {}

EconomyTuning.NAME = "EconomyTuning"
EconomyTuning.ATTRIBUTE_PREFIX = "EconomyTuning_"

EconomyTuning.Keys = table.freeze({
	-- Step 2 (E1): one F1-F50 anchor curve and an on-curve RecommendedPower.
	UnifiedCurve = table.freeze({ Default = false, Step = 2, Scope = "Global", AtStart = true, Note = "Unified F1-F50 stat curve: every floor harder, accelerating from F35" }),
	-- Step 3 (E1): the Attunement cap references the on-curve hero two floors ahead.
	AttunementPerHero = table.freeze({ Default = false, Step = 3, Scope = "Global", AtStart = true, Note = "Per-hero Attunement reference" }),
	-- Step 5 (combat Step 12, C9): Rift Attunement headroom (live 1.25).
	AttunementHeadroom = table.freeze({ Default = 1.25, Min = 1, Max = 5, Step = 5, Scope = "Global", AtStart = true, Note = "Rift Attunement headroom" }),
	-- Step 7 (E4): combat XP grows with the floor. Off = live flat 25/65/150.
	CombatXpCurve = table.freeze({ Default = false, Step = 7, Scope = "Player", Note = "Combat XP 7/20/35/65 x growth^(floor-1)" }),
	CombatXpFloorGrowth = table.freeze({ Default = 1.033, Min = 1, Max = 1.1, Step = 7, Scope = "Player", Note = "Combat XP growth per floor" }),
	-- Step 8 (E4): Rested XP. A bonus of 0 is off (live).
	RestedXpBonus = table.freeze({ Default = 0, Min = 0, Max = 5, Step = 8, Scope = "Player", Note = "Extra combat XP while Rested (2 = +200%)" }),
	RestedXpMinutesPerDay = table.freeze({ Default = 30, Min = 0, Max = 240, Step = 8, Scope = "Player", Note = "Rested minutes per UTC day away" }),
	RestedXpCapMinutes = table.freeze({ Default = 90, Min = 0, Max = 600, Step = 8, Scope = "Player", Note = "Rested minutes banked at most" }),
	-- Step 9 (E3): Gems move from kills into first clears and quests; relic Gold inflation is compressed.
	GemReanchor = table.freeze({ Default = false, Step = 9, Scope = "Global", Note = "Re-anchored relic payouts, first-clear and quest Gems (kill Gems unchanged)" }),
	-- Step 9 follow-up: multiplies the per-biome relic Gem scale (RelicConfig.ReanchorGemScaleByBiome) while GemReanchor
	-- is on. 1 = the table as designed; 0 turns the scale off (plain re-anchored relic Gems).
	ReanchorGemScale = table.freeze({ Default = 1, Min = 0, Max = 5, Step = 9, Scope = "Global", Note = "Multiplier on the per-biome re-anchored relic Gem scale" }),
	-- Step 10 (E3): banner fairness.
	BannerSoftPity = table.freeze({ Default = false, Step = 10, Scope = "Global", Note = "Soft pity and new rates" }),
	WishlistSpark = table.freeze({ Default = 0, Min = 0, Max = 1000, Step = 10, Scope = "Global", Note = "Call of the Rift pulls per Wishlist Spark; 0 = off" }),
	-- Step 11 (E3): spare Common/Uncommon heroes feed The Pit.
	AutoSynthFodder = table.freeze({ Default = false, Step = 11, Scope = "Player", Note = "Free auto-synthesis of Common/Uncommon fodder" }),
	-- Step 12 (E5): welcome-back loop.
	GuardPostFrontierShare = table.freeze({ Default = 0, Min = 0, Max = 1, Step = 12, Scope = "Player", Note = "Guard Post Lv.1 share of frontier income (+0.02 a level); 0 = live" }),
	CalendarNoReset = table.freeze({ Default = false, Step = 12, Scope = "Player", Note = "A missed day keeps the 7-day calendar" }),
	NewMasterTrack = table.freeze({ Default = false, Step = 12, Scope = "Player", Note = "One-time 7-day New Master track" }),
	IncomeMinuteRewards = table.freeze({ Default = false, Step = 12, Scope = "Player", Note = "v3 calendar and weekly chest: Gold as minutes of frontier income" }),
	-- Step 13 (E6): quest-weighted Battle Pass.
	PassV3 = table.freeze({ Default = false, Step = 13, Scope = "Global", Note = "2,500 XP levels, capped kill XP, bigger quests" }),
} :: { [string]: Spec })

-- Player keys the client needs; each step adds its own.
EconomyTuning.ClientKeys = table.freeze({
	"AutoSynthFodder", -- Step 11: the Pit shows the auto-feed mark
	"GuardPostFrontierShare", -- Step 12: the Guard Post panels show the rate the server pays
} :: { string })

function EconomyTuning.Default(key: string): any
	local spec = EconomyTuning.Keys[key]
	assert(spec, "Unknown EconomyTuning key " .. tostring(key))
	return spec.Default
end

-- A raw config value made safe: wrong type, NaN or out of range gives the default. The second result is false when
-- the raw value was present but rejected, so the caller can warn once.
function EconomyTuning.Sanitize(key: string, raw: any): (any, boolean)
	local spec = EconomyTuning.Keys[key]
	assert(spec, "Unknown EconomyTuning key " .. tostring(key))
	if raw == nil then
		return spec.Default, true
	end
	if type(spec.Default) == "boolean" then
		if type(raw) == "boolean" then return raw, true end
		return spec.Default, false
	end
	if type(raw) ~= "number" or raw ~= raw then
		return spec.Default, false
	end
	if (spec.Min and raw < spec.Min) or (spec.Max and raw > spec.Max) then
		return spec.Default, false
	end
	return raw, true
end

function EconomyTuning.AttributeName(key: string): string
	return EconomyTuning.ATTRIBUTE_PREFIX .. key
end

function EconomyTuning.IsGlobal(key: string): boolean
	local spec = EconomyTuning.Keys[key]
	assert(spec, "Unknown EconomyTuning key " .. tostring(key))
	return spec.Scope == "Global"
end

-- Where global keys are mirrored. Tests pass their own holder to Read.
local holder: any = nil
local function globalHolder(): any
	if not holder then
		holder = game:GetService("ReplicatedStorage")
	end
	return holder
end

-- Specs only: force a key's value for EconomyTuning.Read (nil clears it). The game never calls this.
local overrides: { [string]: any } = {}
function EconomyTuning.Override(key: string, value: any)
	assert(EconomyTuning.Keys[key], "Unknown EconomyTuning key " .. tostring(key))
	overrides[key] = value
end

-- Shared read, client or server: a global key from the ReplicatedStorage mirror, a player key from the player's
-- attributes (only ClientKeys are published there). The default until the server has published.
function EconomyTuning.Read(key: string, player: any?, source: any?): any
	if overrides[key] ~= nil and source == nil then
		return overrides[key]
	end
	local from = source or (if EconomyTuning.IsGlobal(key) then globalHolder() else player)
	if from == nil then
		return EconomyTuning.Default(key)
	end
	local ok, raw = pcall(function()
		return from:GetAttribute(EconomyTuning.AttributeName(key))
	end)
	local value = EconomyTuning.Sanitize(key, if ok then raw else nil)
	return value
end

return table.freeze(EconomyTuning)
