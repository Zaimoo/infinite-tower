--!strict
-- ReplicatedStorage/Shared/Util/RelicSatchel.luau
-- Pure rules for the Relic Satchel (docs/relic-satchel-plan.md): carrying capacity from the
-- Fortress Tree, stacked speed/jump penalties, back-stack weld offsets, floor-scaled value totals,
-- glow intensity, and readable formatting for billboards and duel results.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RelicConfig = require(ReplicatedStorage.Shared.Config.RelicConfig)
local FortressTree = require(ReplicatedStorage.Shared.Util.FortressTree)

local RelicSatchel = {}

local SATCHEL = RelicConfig.Satchel

-- Total carrying capacity from the Fortress Tree (1..6), with optional extra bonus terms
-- reserved for future capacity sources (e.g. Battle Pass or GamePass).
function RelicSatchel.Capacity(tree: FortressTree.Tree?, extraBonus: number?): number
	local base = FortressTree.RelicSatchel(tree)
	local bonus = if type(extraBonus) == "number" and extraBonus == extraBonus and extraBonus > 0 and extraBonus < math.huge
		then math.floor(extraBonus)
		else 0
	return math.max(SATCHEL.BaseCapacity, base + bonus)
end

-- WalkSpeed multiplier for a stack of carried relic specs (or ActiveRelics with TierId/Spec).
-- One relic matches its base tier penalty exactly; each extra relic adds ExtraPenaltyPerRelic (5%),
-- clamped at MinSpeedMultiplier (0.35).
function RelicSatchel.SpeedMultiplier(specs: { any }?): number
	if not specs or #specs == 0 then
		return 1.0
	end
	local heaviest = 0
	for _, entry in specs do
		local spec = if type(entry) == "table" and entry.WalkSpeedPenalty ~= nil
			then entry
			elseif type(entry) == "table" and type(entry.TierId) == "string" then RelicConfig.GetItem(entry.TierId)
			else nil
		if spec then
			local penalty = spec.WalkSpeedPenalty or spec.SpeedPenalty or 0
			if penalty > heaviest then
				heaviest = penalty
			end
		end
	end
	local extra = SATCHEL.ExtraPenaltyPerRelic * (#specs - 1)
	return math.clamp(1.0 - (heaviest + extra), SATCHEL.MinSpeedMultiplier, 1.0)
end

-- True when any carried relic in the satchel disables jumping.
function RelicSatchel.DisablesJump(specs: { any }?): boolean
	if not specs then
		return false
	end
	for _, entry in specs do
		local spec = if type(entry) == "table" and entry.DisableJump ~= nil
			then entry
			elseif type(entry) == "table" and type(entry.TierId) == "string" then RelicConfig.GetItem(entry.TierId)
			else nil
		if spec and spec.DisableJump == true then
			return true
		end
	end
	return false
end

-- Weld offset relative to HumanoidRootPart for the n-th relic (1-based) stacked behind the back.
function RelicSatchel.StackOffset(index: number): CFrame
	local n = math.max(1, math.floor(index))
	return CFrame.new(0, SATCHEL.StackBaseY + (n - 1) * SATCHEL.StackStepY, SATCHEL.StackBackZ)
end

-- Head-relative StudsOffset.Y for SatchelBillboard: stays above LootThiefTag (3.2) for small
-- stacks and rises cleanly above the crown of taller 3-6 relic back stacks.
function RelicSatchel.BillboardOffsetY(count: number): number
	local n = math.max(1, math.floor(count))
	local topRelicY = SATCHEL.StackBaseY + (n - 1) * SATCHEL.StackStepY
	-- Head sits ~1.5 studs above HumanoidRootPart; add 2.4 studs clearance over the top relic center.
	return math.max(4.1, (topRelicY - 1.5) + 2.4)
end

-- Floor-scaled base value of a single relic (before Market and climb-streak multipliers). With `highestClearedFloor`,
-- the Gems a Master who has cleared that floor would bank (RelicConfig.GemScale); without it, the relic's own value.
function RelicSatchel.RelicValue(relic: any, highestClearedFloor: number?): (number, number, number)
	if type(relic) ~= "table" then
		return 0, 0, 0
	end
	local spec = relic.Spec or (if type(relic.TierId) == "string" then RelicConfig.GetItem(relic.TierId) else nil)
	if not spec then
		return relic.Gems or 0, relic.Gold or 0, relic.PromotionStones or 0
	end
	local payout = RelicConfig.PayoutOf(spec)
	local gems = math.round((payout.Gems or 0) * (relic.GemMultiplier or 1) * RelicConfig.GemScale(spec, highestClearedFloor))
	local gold = math.round((payout.Gold or 0) * (relic.RewardMultiplier or 1))
	local stones = payout.PromotionStones or 0
	return gems, gold, stones
end

-- Total floor-scaled base (Gems, Gold, PromotionStones) across a list of carried relics.
function RelicSatchel.Value(relics: { any }?, highestClearedFloor: number?): (number, number, number)
	local totalGems, totalGold, totalStones = 0, 0, 0
	if not relics then
		return 0, 0, 0
	end
	for _, relic in relics do
		local gems, gold, stones = RelicSatchel.RelicValue(relic, highestClearedFloor)
		totalGems += gems
		totalGold += gold
		totalStones += stones
	end
	return totalGems, totalGold, totalStones
end

-- Highest-tier relic spec in a list of carried relics (drives satchel glow and billboard colour).
function RelicSatchel.HighestSpec(relics: { any }?): RelicConfig.RelicSpec?
	if not relics or #relics == 0 then
		return nil
	end
	local bestSpec: RelicConfig.RelicSpec? = nil
	local bestTier = -1
	local bestGems = -1
	for _, relic in relics do
		local spec = relic.Spec or (if type(relic.TierId) == "string" then RelicConfig.GetItem(relic.TierId) else nil)
		if spec then
			local tier = spec.BiomeTier or 1
			local gems = RelicSatchel.RelicValue(relic)
			if tier > bestTier or (tier == bestTier and gems > bestGems) then
				bestSpec = spec
				bestTier = tier
				bestGems = gems
			end
		end
	end
	return bestSpec
end

-- Compact Gem formatter for world billboards ("850", "1K", "2.1K", "1.4M").
function RelicSatchel.FormatGems(gems: number): string
	local n = math.max(0, math.round(gems))
	if n >= 1000000 then
		local s = string.format("%.1fM", n / 1000000)
		return (string.gsub(s, "%.0M$", "M"))
	elseif n >= 1000 then
		local s = string.format("%.1fK", n / 1000)
		return (string.gsub(s, "%.0K$", "K"))
	end
	return tostring(n)
end

-- Value line shown above a carrier's head: "carrying 4 relics · 2.1K Gems".
function RelicSatchel.FormatValueLine(count: number, gems: number): string
	local n = math.max(0, math.floor(count))
	local noun = if n == 1 then "relic" else "relics"
	return string.format("carrying %d %s · %s Gems", n, noun, RelicSatchel.FormatGems(gems))
end

-- PointLight (brightness, range) scaling with count / capacity.
function RelicSatchel.GlowIntensity(count: number, capacity: number): (number, number)
	if count <= 0 then
		return 0, 0
	end
	local ratio = math.clamp(count / math.max(1, capacity), 0, 1)
	local brightness = SATCHEL.MinGlowBrightness + (SATCHEL.MaxGlowBrightness - SATCHEL.MinGlowBrightness) * ratio
	local range = SATCHEL.MinGlowRange + (SATCHEL.MaxGlowRange - SATCHEL.MinGlowRange) * ratio
	return brightness, range
end

local function displayNameOf(relic: any): string
	if type(relic) == "table" then
		local spec = relic.Spec or (if type(relic.TierId) == "string" then RelicConfig.GetItem(relic.TierId) else nil)
		if spec and type(spec.DisplayName) == "string" then
			return spec.DisplayName
		end
		if type(relic.DisplayName) == "string" and relic.DisplayName ~= "" then
			return relic.DisplayName
		end
	end
	return "relic"
end

local function withDefinite(name: string): string
	if string.sub(name, 1, 4) == "The " or string.sub(name, 1, 4) == "the " then
		return "the " .. string.sub(name, 5)
	end
	return "the " .. name
end

local function withIndefinite(name: string): string
	if string.sub(name, 1, 4) == "The " or string.sub(name, 1, 4) == "the " then
		return "the " .. string.sub(name, 5)
	end
	local first = string.lower(string.sub(name, 1, 1))
	local article = if first == "a" or first == "e" or first == "i" or first == "o" or first == "u" then "an" else "a"
	return article .. " " .. name
end

-- Readable duel prize phrase, e.g. "the Calamity Heart and a Mana Geode" or "the Mana Geode".
function RelicSatchel.FormatPrizeName(relics: { any }?): string
	if not relics or #relics == 0 then
		return ""
	end
	if #relics == 1 then
		return withDefinite(displayNameOf(relics[1]))
	end
	if #relics == 2 then
		return withDefinite(displayNameOf(relics[1])) .. " and " .. withIndefinite(displayNameOf(relics[2]))
	end
	return string.format("%s and %d other relics", withDefinite(displayNameOf(relics[1])), #relics - 1)
end

return table.freeze(RelicSatchel)
