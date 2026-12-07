--!strict
-- Offline regression tests for PitRitualRules (Synthesis & Promotion 3D cutscenes).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PitRitualRules = require(ReplicatedStorage.Shared.Util.PitRitualRules)

local passed, failed = 0, 0
local function check(cond: any, label: string)
	if cond then
		passed += 1
	else
		failed += 1
		error("[FAIL] pit-cutscene: " .. label)
	end
end

-- 1. Synthesis themes (XP-only vs Level-Up vs Surge Breakthrough)
do
	local tXp = PitRitualRules.ResolveSynthesisTheme(false, 0)
	local tLv = PitRitualRules.ResolveSynthesisTheme(true, 1)
	local tSurge = PitRitualRules.ResolveSynthesisTheme(true, 8)
	check(tXp.Kind == "SYNTHESIS" and tXp.Badge == "EXP INFUSED", "XP-only synthesis resolves infusion theme")
	check(tLv.Kind == "SYNTHESIS" and tLv.Badge == "+1 LEVEL", "Single level-up resolves +1 LEVEL badge")
	check(tSurge.Badge == "+8 LEVELS" and string.find(tSurge.Eyebrow, "SURGE") ~= nil, "Multi-level surge resolves surge eyebrow")
end

-- 2. Promotion themes across 2★..7★ and Mirror heroes
do
	for s = 2, 7 do
		local t = PitRitualRules.ResolvePromotionTheme(s, false)
		check(t.Kind == "PROMOTION", "Promotion theme kind for " .. s .. "★")
		check(string.find(t.Badge, tostring(s) .. "★") ~= nil, "Promotion badge includes " .. s .. "★")
		check(t.GatherDuration > 0 and t.InfuseDuration > 0 and t.ClimaxDuration > 0, "Promotion timings positive for " .. s .. "★")
	end
	local t7 = PitRitualRules.ResolvePromotionTheme(7, false)
	check(string.find(t7.Eyebrow, "CELESTIAL") ~= nil, "7★ promotion uses Celestial eyebrow")
	local tMir = PitRitualRules.ResolvePromotionTheme(5, true)
	check(string.find(tMir.Eyebrow, "MIRROR") ~= nil, "Mirror hero promotion uses Mirror eyebrow")
end

-- 3. Crystal count clamping & donor rig budgeting
do
	check(PitRitualRules.ComputePromotionCrystalCount(1) == PitRitualRules.MIN_PROMOTION_CRYSTALS, "1 stone clamps to min visual crystals")
	check(PitRitualRules.ComputePromotionCrystalCount(8) == 8, "8 stones stays 8 visual crystals")
	check(PitRitualRules.ComputePromotionCrystalCount(99) == PitRitualRules.MAX_PROMOTION_CRYSTALS, "99 stones caps to max visual crystals")

	local donors = {}
	for i = 1, 10 do
		table.insert(donors, { UUID = "d" .. i, Stars = (i % 4) + 1, Level = i })
	end
	local rigs, extra = PitRitualRules.BudgetSynthesisDonors(donors)
	check(#rigs == PitRitualRules.MAX_DONOR_RIGS, "Caps 3D donor rigs at MAX_DONOR_RIGS (6)")
	check(extra == 4, "Remaining 4 donors become orbiting soul crystals")
	check(rigs[1].Stars >= rigs[2].Stars and rigs[2].Stars >= rigs[6].Stars, "Highest-star donors prioritized for physical rigs")
end

-- 4. Stat delta formatting
do
	local text, diff = PitRitualRules.FormatStatDelta(1200, 1850)
	check(diff == 650 and text == "1,200 → 1,850 (+650)", "Stat delta formats cleanly with commas")
	local flat, diff0 = PitRitualRules.FormatStatDelta(500, 500)
	check(diff0 == 0 and flat == "500", "Unchanged stat omits delta")
end

print(string.format("Pit ritual cutscene tests: %d passed, %d failed", passed, failed))
