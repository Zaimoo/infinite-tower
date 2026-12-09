--!strict
-- ReplicatedStorage/Shared/Util/ForgeRollRules.luau
-- Pure, deterministic rules for the Open Forge pedestal rolling & relic-scaled purchase system.
-- Contains no Roblox service yields so unit tests exercise exact production logic in the Luau CLI.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArtifactCatalog = require(ReplicatedStorage.Shared.Config.ArtifactCatalog)
local StatBalance = require(ReplicatedStorage.Shared.Config.StatBalance)
local FortressTree = require(ReplicatedStorage.Shared.Util.FortressTree)
local InventoryCapacity = require(ReplicatedStorage.Shared.Util.InventoryCapacity)
local RollLuck = require(ReplicatedStorage.Shared.Util.RollLuck)

export type State = {
	Slots: { [string]: string }, -- "1".."6" -> TemplateId (string keys avoid sparse JSON array holes)
	MinRarity: number, -- 1..7 Auto-Roll stop threshold
	WeaponType: string, -- "ANY" or WeaponType (legacy single-type filter, kept in step with WeaponTypes)
	WeaponTypes: { string }?, -- Auto-Roll weapon types; empty = any type
	Variant: string?, -- "ANY" or "ENHANCED"
	AlwaysStopTier: number?, -- 0 = off; 5..7 = also stop for ANY weapon of this tier or better
	RollLimit: number?, -- 0 = no limit; otherwise Auto-Roll stops after this many rolls
	Initialized: boolean?, -- true once starter pedestals have been rolled (bought slots stay empty until reroll)
}

local VALID_TYPES: { [string]: boolean } = { ANY = true }
for _, wt in ipairs(ArtifactCatalog.ArchetypeTypes) do
	VALID_TYPES[wt] = true
end

local ForgeRollRules = {}

-- Share of rolls that land on the Enhanced (High-Stat) variant of the rolled tier and type.
ForgeRollRules.ENHANCED_CHANCE = 0.40
-- Auto-Roll options the Master Anvil panel offers (the server accepts only these).
ForgeRollRules.VARIANTS = table.freeze({ "ANY", "ENHANCED" })
ForgeRollRules.ROLL_LIMITS = table.freeze({ 0, 25, 50, 100, 250, 500 })
ForgeRollRules.ALWAYS_STOP_TIERS = table.freeze({ 0, 5, 6, 7 })
-- Fastest server pace between Auto-Rolls (ForgeRollService also waits for the batch reveal).
ForgeRollRules.AUTO_ROLL_MIN_INTERVAL = 0.85

local function sanitizeTypes(list: any): { string }?
	if type(list) ~= "table" then
		return nil
	end
	local seen: { [string]: boolean } = {}
	local count = 0
	for _, v in list do
		count += 1
		if count > 12 or type(v) ~= "string" or not VALID_TYPES[v] then
			return nil
		end
		if v == "ANY" then
			return {}
		end
		seen[v] = true
	end
	local out: { string } = {}
	for _, wt in ipairs(ArtifactCatalog.ArchetypeTypes) do
		if seen[wt] then
			table.insert(out, wt)
		end
	end
	-- Every type ticked is the same as Any.
	if #out == #ArtifactCatalog.ArchetypeTypes then
		return {}
	end
	return out
end

local function legacyTypeFor(types: { string }): string
	return if #types == 1 then types[1] else "ANY"
end

function ForgeRollRules.SlotKey(slotIndex: number): string
	return tostring(math.floor(slotIndex))
end

function ForgeRollRules.NewState(): State
	return {
		Slots = {},
		MinRarity = 3,
		WeaponType = "ANY",
		WeaponTypes = {},
		Variant = "ANY",
		AlwaysStopTier = 0,
		RollLimit = 0,
		Initialized = false,
	}
end

function ForgeRollRules.EnsureState(profile: any): State
	local raw = type(profile) == "table" and profile.ForgeRoll
	if type(raw) ~= "table" then
		local fresh = ForgeRollRules.NewState()
		if type(profile) == "table" then
			profile.ForgeRoll = fresh
		end
		return fresh
	end

	local cleanSlots: { [string]: string } = {}
	if type(raw.Slots) == "table" then
		for k, v in pairs(raw.Slots) do
			local idx = tonumber(k)
			if idx and idx >= 1 and idx <= 6 and idx % 1 == 0 and type(v) == "string" and ArtifactCatalog.Seeds[v] ~= nil then
				cleanSlots[tostring(idx)] = v
			end
		end
	end
	raw.Slots = cleanSlots

	local minR = tonumber(raw.MinRarity)
	raw.MinRarity = if minR and minR == minR then math.clamp(math.floor(minR), 1, 7) else 3
	raw.WeaponType = if type(raw.WeaponType) == "string" and VALID_TYPES[raw.WeaponType] then raw.WeaponType else "ANY"
	-- Lazy repair (no schema bump): saves from before the multi-type filter carry only WeaponType.
	local types = sanitizeTypes(raw.WeaponTypes)
	if types == nil then
		types = if raw.WeaponType == "ANY" then {} else { raw.WeaponType }
	end
	raw.WeaponTypes = types
	raw.WeaponType = legacyTypeFor(types :: { string })
	raw.Variant = if raw.Variant == "ENHANCED" then "ENHANCED" else "ANY"
	raw.AlwaysStopTier = if type(raw.AlwaysStopTier) == "number" and table.find(ForgeRollRules.ALWAYS_STOP_TIERS, raw.AlwaysStopTier)
		then raw.AlwaysStopTier
		else 0
	raw.RollLimit = if type(raw.RollLimit) == "number" and table.find(ForgeRollRules.ROLL_LIMITS, raw.RollLimit) then raw.RollLimit else 0
	if type(raw.Initialized) ~= "boolean" then
		raw.Initialized = next(cleanSlots) ~= nil
	end
	return raw :: State
end

function ForgeRollRules.SanitizeFilter(minRarity: any, weaponType: any): (number?, string?)
	local outRarity: number? = nil
	local outType: string? = nil
	if minRarity ~= nil then
		if type(minRarity) == "number" and minRarity == minRarity and minRarity >= 1 and minRarity <= 7 and minRarity % 1 == 0 then
			outRarity = minRarity
		else
			return nil, nil
		end
	end
	if weaponType ~= nil then
		if type(weaponType) == "string" and VALID_TYPES[weaponType] then
			outType = weaponType
		else
			return nil, nil
		end
	end
	return outRarity, outType
end

-- Validates an Auto-Roll config payload from the Master Anvil panel and applies it to the state.
-- Every field is optional; nothing changes unless every field given is valid.
-- Fields: MinRarity (1..7), WeaponType (legacy single type or "ANY"), WeaponTypes ({ type } list,
-- empty = any), Variant ("ANY"/"ENHANCED"), AlwaysStopTier (0/5/6/7), RollLimit (ROLL_LIMITS).
function ForgeRollRules.ApplyConfig(state: State, payload: any): (boolean, string?)
	if type(payload) ~= "table" then
		return false, "Invalid request"
	end
	local minR, wType = ForgeRollRules.SanitizeFilter(payload.MinRarity, payload.WeaponType)
	if payload.MinRarity ~= nil and minR == nil then
		return false, "Invalid rarity filter"
	end
	if payload.WeaponType ~= nil and wType == nil then
		return false, "Invalid weapon filter"
	end
	local types: { string }? = nil
	if payload.WeaponTypes ~= nil then
		types = sanitizeTypes(payload.WeaponTypes)
		if types == nil then
			return false, "Invalid weapon filter"
		end
	elseif wType then
		types = if wType == "ANY" then {} else { wType }
	end
	if payload.Variant ~= nil and not table.find(ForgeRollRules.VARIANTS, payload.Variant) then
		return false, "Invalid variant filter"
	end
	if payload.AlwaysStopTier ~= nil and not table.find(ForgeRollRules.ALWAYS_STOP_TIERS, payload.AlwaysStopTier) then
		return false, "Invalid jackpot stop"
	end
	if payload.RollLimit ~= nil and not table.find(ForgeRollRules.ROLL_LIMITS, payload.RollLimit) then
		return false, "Invalid roll limit"
	end

	if minR then
		state.MinRarity = minR
	end
	if types then
		state.WeaponTypes = types
		state.WeaponType = legacyTypeFor(types)
	end
	if payload.Variant ~= nil then
		state.Variant = payload.Variant
	end
	if payload.AlwaysStopTier ~= nil then
		state.AlwaysStopTier = payload.AlwaysStopTier
	end
	if payload.RollLimit ~= nil then
		state.RollLimit = payload.RollLimit
	end
	return true, nil
end

-- The weapon types the filter accepts (empty = any), reading legacy single-type states too.
function ForgeRollRules.FilterTypes(state: State): { string }
	local types = state.WeaponTypes
	if type(types) == "table" then
		return types
	end
	return if state.WeaponType and state.WeaponType ~= "ANY" then { state.WeaponType } else {}
end

local function pickSeed(rates: { number }, rand: () -> number, forcedType: string?, capTier: number?): ArtifactCatalog.ArtifactSeed
	local tier = RollLuck.Roll(rates, rand())
	if capTier then
		tier = math.min(tier, capTier)
	end
	local types = ArtifactCatalog.ArchetypeTypes
	local chosenType: ArtifactCatalog.WeaponType = if forcedType and VALID_TYPES[forcedType] and forcedType ~= "ANY"
		then (forcedType :: ArtifactCatalog.WeaponType)
		else types[math.clamp(math.floor(rand() * #types) + 1, 1, #types)]

	local stdSeed, enhSeed = ArtifactCatalog.GetTierPair(tier, chosenType)
	local chosen = if rand() <= 1 - ForgeRollRules.ENHANCED_CHANCE then (stdSeed or enhSeed) else (enhSeed or stdSeed)
	assert(chosen, string.format("Missing artifact seed for tier %d %s", tier, chosenType))
	return chosen
end

-- Rerolls ALL unlocked pedestals (`1..PedestalCount`), clearing any previous unbought slots.
function ForgeRollRules.RollAll(profile: any, rng: (() -> number)?, guidedWeaponType: string?): { [number]: string }
	local state = ForgeRollRules.EnsureState(profile)
	local rand = rng or math.random
	local pedestalCount = FortressTree.ForgePedestals(profile.FortressTree)
	local luck = FortressTree.RollLuck(profile.FortressTree)
	local rates = RollLuck.ApplyLuck(ArtifactCatalog.RollRates, luck)

	local newSlots: { [string]: string } = {}
	local byIndex: { [number]: string } = {}
	for slot = 1, pedestalCount do
		-- First onboarding roll guarantees an affordable (Common/Uncommon) weapon matching the starter hero.
		local seed = if slot == 1 and guidedWeaponType
			then pickSeed(rates, rand, guidedWeaponType, 2)
			else pickSeed(rates, rand, nil, nil)
		newSlots[tostring(slot)] = seed.TemplateId
		byIndex[slot] = seed.TemplateId
	end
	state.Slots = newSlots
	state.Initialized = true
	return byIndex
end

-- Populates a single unlocked pedestal if it is empty (used when unlocking a brand-new pedestal slot).
-- Never refills other previously bought/empty pedestals.
function ForgeRollRules.PopulateSlot(profile: any, slotIndex: number, rng: (() -> number)?): boolean
	local state = ForgeRollRules.EnsureState(profile)
	local pedestalCount = FortressTree.ForgePedestals(profile.FortressTree)
	if slotIndex < 1 or slotIndex > pedestalCount then
		return false
	end
	local key = tostring(math.floor(slotIndex))
	if state.Slots[key] ~= nil then
		return false
	end
	local rand = rng or math.random
	local luck = FortressTree.RollLuck(profile.FortressTree)
	local rates = RollLuck.ApplyLuck(ArtifactCatalog.RollRates, luck)
	local seed = pickSeed(rates, rand, nil, nil)
	state.Slots[key] = seed.TemplateId
	state.Initialized = true
	return true
end

-- Performs the one-time initial starter roll on a brand-new ForgeRoll state.
-- Once Initialized is true, bought/empty pedestals remain empty until the player explicitly rerolls!
function ForgeRollRules.EnsureUnlockedPopulated(profile: any, rng: (() -> number)?, guidedWeaponType: string?): boolean
	local state = ForgeRollRules.EnsureState(profile)
	if state.Initialized then
		return false
	end
	ForgeRollRules.RollAll(profile, rng, guidedWeaponType)
	return true
end

function ForgeRollRules.MatchesFilter(state: State, templateId: string?): boolean
	if type(templateId) ~= "string" or templateId == "" then
		return false
	end
	local seed = ArtifactCatalog.Seeds[templateId]
	if not seed then
		return false
	end
	local tier = seed.RarityTier or 1
	-- Jackpot guard: a weapon this good stops Auto-Roll whatever its type or variant.
	local always = state.AlwaysStopTier or 0
	if always > 0 and tier >= always then
		return true
	end
	if tier < (state.MinRarity or 3) then
		return false
	end
	local types = ForgeRollRules.FilterTypes(state)
	if #types > 0 and not table.find(types, seed.Type) then
		return false
	end
	if state.Variant == "ENHANCED" and not seed.IsHighStat then
		return false
	end
	return true
end

-- Chance that one pedestal roll matches the filter at this Roll Luck (types are uniform, Enhanced
-- is ENHANCED_CHANCE). Mirrors pickSeed and MatchesFilter; the onboarding-guided slot is ignored.
function ForgeRollRules.SlotMatchChance(state: State, rollLuck: number): number
	local rates = RollLuck.ApplyLuck(ArtifactCatalog.RollRates, math.max(0, rollLuck))
	local types = ForgeRollRules.FilterTypes(state)
	local typeShare = if #types == 0 then 1 else #types / #ArtifactCatalog.ArchetypeTypes
	local variantShare = if state.Variant == "ENHANCED" then ForgeRollRules.ENHANCED_CHANCE else 1
	local always = state.AlwaysStopTier or 0
	local minR = state.MinRarity or 3
	local chance = 0
	for tier, p in ipairs(rates) do
		if always > 0 and tier >= always then
			chance += p
		elseif tier >= minR then
			chance += p * typeShare * variantShare
		end
	end
	return math.clamp(chance, 0, 1)
end

-- Chance that at least one of `pedestals` pedestals matches in one roll.
function ForgeRollRules.BatchMatchChance(slotChance: number, pedestals: number): number
	return 1 - (1 - math.clamp(slotChance, 0, 1)) ^ math.max(1, pedestals)
end

-- Approximate seconds per Auto-Roll: the server waits for the batch reveal (AUTO_SLOT_SECONDS,
-- mostly 0.14 s a slot, plus the settle) and never rolls faster than AUTO_ROLL_MIN_INTERVAL.
function ForgeRollRules.EstimatedAutoRollSeconds(pedestals: number): number
	return math.max(ForgeRollRules.AUTO_ROLL_MIN_INTERVAL, math.max(1, pedestals) * 0.15 + 0.4) + 0.08
end

function ForgeRollRules.MatchingSlots(profile: any): { number }
	local state = ForgeRollRules.EnsureState(profile)
	local pedestalCount = FortressTree.ForgePedestals(profile.FortressTree)
	local matched: { number } = {}
	for slot = 1, pedestalCount do
		if ForgeRollRules.MatchesFilter(state, state.Slots[tostring(slot)]) then
			table.insert(matched, slot)
		end
	end
	return matched
end

function ForgeRollRules.ValidatePurchase(profile: any, slotIndex: any): (boolean, string?, ArtifactCatalog.ArtifactSeed?, number?)
	if type(profile) ~= "table" then
		return false, "Profile not loaded", nil, nil
	end
	if type(slotIndex) ~= "number" or slotIndex ~= slotIndex or slotIndex % 1 ~= 0 or slotIndex < 1 or slotIndex > 6 then
		return false, "Invalid pedestal", nil, nil
	end
	local pedestalCount = FortressTree.ForgePedestals(profile.FortressTree)
	if slotIndex > pedestalCount then
		return false, "Pedestal not unlocked yet", nil, nil
	end

	local state = ForgeRollRules.EnsureState(profile)
	local templateId = state.Slots[tostring(slotIndex)]
	if not templateId or templateId == "" then
		return false, "This pedestal is empty · Pull the Forge Lever to reroll", nil, nil
	end
	local seed = ArtifactCatalog.Seeds[templateId]
	if not seed then
		return false, "Unknown artifact", nil, nil
	end

	local cap = InventoryCapacity.ArtifactCap(profile.FortressTree)
	if InventoryCapacity.ArtifactCount(profile) + 1 > cap then
		return false, string.format("Artifacts full (%d/%d) · Sell or promote to make room", cap, cap), nil, nil
	end

	local cost = ArtifactCatalog.GetPedestalCost(seed)
	local gold = profile.Currencies and profile.Currencies.Gold or 0
	if gold < cost then
		return false, string.format("Need %s Gold (have %s)", StatBalance.Format(cost), StatBalance.Format(gold)), nil, nil
	end

	return true, nil, seed, cost
end

return table.freeze(ForgeRollRules)
