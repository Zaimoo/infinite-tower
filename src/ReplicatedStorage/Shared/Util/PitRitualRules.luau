--!strict
-- ReplicatedStorage/Shared/Util/PitRitualRules.luau
-- Pure, DataModel-free rules for The Pit's 3D Synthesis ("Arcane Infusion") and
-- Promotion ("Celestial Ascension") cutscenes: palettes, donor slot budgeting,
-- crystal counts, durations, and stat delta formatting.

local PitRitualRules = {}

-- Star-rank words (Pit promotion). They never reuse a rarity name (HeroCatalog.RarityNames): stars are not rarity.
PitRitualRules.STAR_RANK_WORDS = table.freeze({ [2] = "AWAKENED", [3] = "KINDLED", [4] = "ARCANE", [5] = "RADIANT", [6] = "SOVEREIGN", [7] = "CELESTIAL" })

PitRitualRules.MAX_DONOR_RIGS = 6
PitRitualRules.MAX_EXTRA_CRYSTALS = 6
PitRitualRules.MIN_PROMOTION_CRYSTALS = 5
PitRitualRules.MAX_PROMOTION_CRYSTALS = 10

export type RitualTheme = {
	Kind: "SYNTHESIS" | "PROMOTION",
	Primary: Color3,
	Secondary: Color3,
	Beam: Color3,
	Rim: Color3,
	Tint: Color3,
	Eyebrow: string,
	Badge: string,
	GatherDuration: number,
	InfuseDuration: number,
	BreakDuration: number,
	ClimaxDuration: number,
}

local STAR_PALETTES: { [number]: { Primary: Color3, Secondary: Color3, Beam: Color3, Tint: Color3, Label: string } } = {
	[2] = {
		Primary = Color3.fromRGB(168, 212, 232),
		Secondary = Color3.fromRGB(115, 165, 218),
		Beam = Color3.fromRGB(205, 235, 255),
		Tint = Color3.fromRGB(224, 238, 255),
		Label = "AWAKENED 2★",
	},
	[3] = {
		Primary = Color3.fromRGB(96, 178, 255),
		Secondary = Color3.fromRGB(56, 224, 248),
		Beam = Color3.fromRGB(165, 228, 255),
		Tint = Color3.fromRGB(215, 236, 255),
		Label = "KINDLED 3★",
	},
	[4] = {
		Primary = Color3.fromRGB(192, 132, 252),
		Secondary = Color3.fromRGB(125, 211, 252),
		Beam = Color3.fromRGB(228, 196, 255),
		Tint = Color3.fromRGB(238, 224, 255),
		Label = "ARCANE 4★",
	},
	[5] = {
		Primary = Color3.fromRGB(250, 204, 82),
		Secondary = Color3.fromRGB(255, 236, 168),
		Beam = Color3.fromRGB(255, 240, 185),
		Tint = Color3.fromRGB(255, 244, 218),
		Label = "RADIANT 5★",
	},
	[6] = {
		Primary = Color3.fromRGB(255, 128, 96),
		Secondary = Color3.fromRGB(255, 214, 108),
		Beam = Color3.fromRGB(255, 198, 152),
		Tint = Color3.fromRGB(255, 232, 222),
		Label = "SOVEREIGN 6★",
	},
	[7] = {
		Primary = Color3.fromRGB(118, 238, 255),
		Secondary = Color3.fromRGB(255, 224, 132),
		Beam = Color3.fromRGB(215, 250, 255),
		Tint = Color3.fromRGB(228, 248, 255),
		Label = "CELESTIAL 7★",
	},
}

function PitRitualRules.ResolveSynthesisTheme(leveledUp: boolean, levelGain: number?): RitualTheme
	local gain = math.max(0, math.floor(levelGain or 0))
	if leveledUp then
		return {
			Kind = "SYNTHESIS",
			Primary = Color3.fromRGB(250, 208, 96),
			Secondary = Color3.fromRGB(72, 218, 255),
			Beam = Color3.fromRGB(255, 236, 165),
			Rim = Color3.fromRGB(255, 248, 212),
			Tint = Color3.fromRGB(242, 244, 255),
			Eyebrow = if gain >= 5 then "ARCANE INFUSION • SURGE BREAKTHROUGH" else "ARCANE INFUSION • LEVEL UP",
			Badge = if gain == 1 then "+1 LEVEL" else string.format("+%d LEVELS", math.max(1, gain)),
			GatherDuration = 0.95,
			InfuseDuration = 1.25,
			BreakDuration = 0.12,
			ClimaxDuration = 2.05,
		}
	end
	return {
		Kind = "SYNTHESIS",
		Primary = Color3.fromRGB(64, 214, 255),
		Secondary = Color3.fromRGB(192, 132, 252),
		Beam = Color3.fromRGB(156, 236, 255),
		Rim = Color3.fromRGB(224, 246, 255),
		Tint = Color3.fromRGB(225, 238, 255),
		Eyebrow = "THE PIT • ARCANE INFUSION",
		Badge = "EXP INFUSED",
		GatherDuration = 0.85,
		InfuseDuration = 1.15,
		BreakDuration = 0.10,
		ClimaxDuration = 1.85,
	}
end

function PitRitualRules.ResolvePromotionTheme(newStars: number, isMirror: boolean?): RitualTheme
	local s = math.clamp(math.floor(newStars or 2), 2, 7)
	local pal = STAR_PALETTES[s] or STAR_PALETTES[5]
	local eyebrow = if s >= 7
		then "CELESTIAL ASCENSION • APEX RANK UNLOCKED"
		elseif isMirror then "MIRROR ASCENSION • REFLECTION AMPLIFIED"
		else "STAR ASCENSION • LIMIT BROKEN"
	return {
		Kind = "PROMOTION",
		Primary = pal.Primary,
		Secondary = pal.Secondary,
		Beam = pal.Beam,
		Rim = Color3.fromRGB(255, 248, 224),
		Tint = pal.Tint,
		Eyebrow = eyebrow,
		Badge = pal.Label,
		GatherDuration = 0.90,
		InfuseDuration = 1.35,
		BreakDuration = 0.14,
		ClimaxDuration = 2.35,
	}
end

-- Caps visible 3D Blender Promotion Crystals for crisp visual readability and 60 FPS pacing.
function PitRitualRules.ComputePromotionCrystalCount(stoneCount: number?): number
	local n = math.max(1, math.floor(stoneCount or 1))
	return math.clamp(n, PitRitualRules.MIN_PROMOTION_CRYSTALS, PitRitualRules.MAX_PROMOTION_CRYSTALS)
end

-- Budgets consumed donor heroes into up to 6 physical 3D HeroRigs (highest stars/level first)
-- plus up to 6 extra orbiting Blender soul crystal prisms representing any remaining donors.
function PitRitualRules.BudgetSynthesisDonors(donors: { any }?): ({ any }, number)
	if type(donors) ~= "table" or #donors == 0 then
		return {}, 0
	end
	local sorted = table.clone(donors)
	table.sort(sorted, function(a, b)
		local aStars = (type(a) == "table" and tonumber(a.Stars)) or 1
		local bStars = (type(b) == "table" and tonumber(b.Stars)) or 1
		if aStars ~= bStars then return aStars > bStars end
		local aLvl = (type(a) == "table" and tonumber(a.Level)) or 1
		local bLvl = (type(b) == "table" and tonumber(b.Level)) or 1
		if aLvl ~= bLvl then return aLvl > bLvl end
		return tostring(type(a) == "table" and a.UUID or "") < tostring(type(b) == "table" and b.UUID or "")
	end)
	local rigs: { any } = {}
	local rigCap = math.min(#sorted, PitRitualRules.MAX_DONOR_RIGS)
	for i = 1, rigCap do
		rigs[i] = sorted[i]
	end
	local extra = math.clamp(#sorted - rigCap, 0, PitRitualRules.MAX_EXTRA_CRYSTALS)
	return rigs, extra
end

function PitRitualRules.FormatNumber(n: number?): string
	local val = math.floor(n or 0)
	local str = tostring(val)
	return (str:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

function PitRitualRules.FormatStatDelta(beforeVal: number?, afterVal: number?): (string, number)
	local b = math.floor(beforeVal or 0)
	local a = math.floor(afterVal or b)
	local diff = a - b
	if diff > 0 then
		return string.format("%s → %s (+%s)", PitRitualRules.FormatNumber(b), PitRitualRules.FormatNumber(a), PitRitualRules.FormatNumber(diff)), diff
	end
	return PitRitualRules.FormatNumber(a), diff
end

return PitRitualRules
