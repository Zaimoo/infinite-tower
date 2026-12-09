--!strict
-- Quick select for the Pit's material grid (GDD §4.2a): the Common / Uncommon / Rare chips and Fill to Cap.
-- Pure: the Synthesis screen says which heroes are eligible donors and which carry a weapon.
--
-- Only safe fodder is picked for the player: eligible, unarmed, not a mirror, and below the rare-donor
-- confirmation (effective star < PitBalanceConfig.RareConfirmationStars). Heroes are taken weakest first
-- and the picking stops once the recipient would reach its level cap or the donor limit is full.
--
--   local pool = FodderSelectRules.Pool(heroes, isEligible, isArmed)
--   local donors, added, stop = FodderSelectRules.Add(recipient, pool, donors, heroById, { Bucket = "COMMON" })

local PitBalanceConfig = require(script.Parent.Parent.Config.PitBalanceConfig)
local PitMath = require(script.Parent.PitMath)
local StatFormulas = require(script.Parent.StatFormulas)

local FodderSelectRules = {}

export type Bucket = "COMMON" | "UNCOMMON" | "RARE"
export type Stop = "CAP" | "LIMIT" | "NONE"
export type AddOptions = { Bucket: Bucket?, MaxDonors: number?, Research: any? }

FodderSelectRules.Buckets = table.freeze({ "COMMON", "UNCOMMON", "RARE" } :: { Bucket })
FodderSelectRules.BucketRarity = table.freeze({ COMMON = 1, UNCOMMON = 2, RARE = 3 } :: { [string]: number })
FodderSelectRules.BucketNames = table.freeze({ COMMON = "Common", UNCOMMON = "Uncommon", RARE = "Rare" } :: { [string]: string })

-- The chip a hero belongs to, or nil for Superior and up.
function FodderSelectRules.Bucket(hero: any): Bucket?
	local rarity = StatFormulas.GetHeroRarity(hero)
	for _, bucket in FodderSelectRules.Buckets do
		if FodderSelectRules.BucketRarity[bucket] == rarity then return bucket end
	end
	return nil
end

-- True when quick select may take this hero without asking.
function FodderSelectRules.IsSafe(hero: any, eligible: boolean, armed: boolean): boolean
	if not eligible or armed or StatFormulas.IsMirror(hero) then return false end
	return PitMath.EffectiveStars(hero) < PitBalanceConfig.RareConfirmationStars
end

local function weaker(a: any, b: any): boolean
	local ae, be = PitMath.EffectiveStars(a), PitMath.EffectiveStars(b)
	if ae ~= be then return ae < be end
	local al, bl = tonumber(a.Level) or 1, tonumber(b.Level) or 1
	if al ~= bl then return al < bl end
	return tostring(a.UUID) < tostring(b.UUID)
end

-- The safe heroes in a chip, weakest first: lowest effective star, then lowest level.
function FodderSelectRules.Pool(heroes: { any }, isEligible: (any) -> boolean, isArmed: (any) -> boolean): { any }
	local pool = {}
	for _, hero in heroes do
		if FodderSelectRules.Bucket(hero) and FodderSelectRules.IsSafe(hero, isEligible(hero), isArmed(hero)) then
			table.insert(pool, hero)
		end
	end
	table.sort(pool, weaker)
	return pool
end

-- Per chip: Total safe heroes, and Selected donors of that rarity (also ones the player picked by hand).
function FodderSelectRules.Counts(pool: { any }, selected: { string }, heroById: { [string]: any }): { [string]: { Total: number, Selected: number } }
	local counts = {}
	for _, bucket in FodderSelectRules.Buckets do counts[bucket] = { Total = 0, Selected = 0 } end
	for _, hero in pool do
		local bucket = FodderSelectRules.Bucket(hero)
		if bucket then counts[bucket].Total += 1 end
	end
	for _, uuid in selected do
		local hero = heroById[uuid]
		local bucket = hero and FodderSelectRules.Bucket(hero)
		if bucket then counts[bucket].Selected += 1 end
	end
	return counts
end

-- Adds pool heroes (of one chip, or any chip when Bucket is nil) to a copy of `selected`, weakest first,
-- until the recipient would reach its level cap or MaxDonors is full. Returns the new list, how many were
-- added and why it stopped: "CAP" (cap reached, or already reached), "LIMIT" (donor limit) or "NONE"
-- (no safe heroes left to add).
function FodderSelectRules.Add(recipient: any, pool: { any }, selected: { string }, heroById: { [string]: any }, opts: AddOptions?): ({ string }, number, Stop)
	local o = opts or {}
	local maxDonors = o.MaxDonors or PitBalanceConfig.MaxDonors
	local result = table.clone(selected)
	local chosen: { [string]: boolean } = {}
	local total = 0
	for _, uuid in result do
		chosen[uuid] = true
		local donor = heroById[uuid]
		if donor then total += PitMath.GetSynthesisXP(donor, recipient, o.Research).Final end
	end
	if select(3, PitMath.GetProjectedLevel(recipient, total)) then return result, 0, "CAP" end
	local added = 0
	for _, hero in pool do
		if chosen[hero.UUID] or (o.Bucket and FodderSelectRules.Bucket(hero) ~= o.Bucket) then continue end
		if #result >= maxDonors then return result, added, "LIMIT" end
		table.insert(result, hero.UUID)
		chosen[hero.UUID] = true
		added += 1
		total += PitMath.GetSynthesisXP(hero, recipient, o.Research).Final
		if select(3, PitMath.GetProjectedLevel(recipient, total)) then return result, added, "CAP" end
	end
	return result, added, "NONE"
end

-- Drops every selected donor of one chip's rarity. Returns the new list and how many were removed.
function FodderSelectRules.Remove(selected: { string }, heroById: { [string]: any }, bucket: Bucket): ({ string }, number)
	local result, removed = {}, 0
	for _, uuid in selected do
		local hero = heroById[uuid]
		if hero and FodderSelectRules.Bucket(hero) == bucket then
			removed += 1
		else
			table.insert(result, uuid)
		end
	end
	return result, removed
end

return table.freeze(FodderSelectRules)
