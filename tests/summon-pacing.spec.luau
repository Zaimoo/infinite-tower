--!strict
-- SummonPacing: every pull plays its own beat; SKIP jumps past repeats to the next first discovery; Quick best-first.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SummonPacing = require(ReplicatedStorage.Shared.Util.SummonPacing)

local function check(cond: any, label: string)
	if not cond then
		error("[FAIL] summon-pacing: " .. label)
	end
end

local entries = {
	{ Emphasis = 0, Rarity = 1, New = false },
	{ Emphasis = 2, Rarity = 6, Arrival = "FULL", New = true },
	{ Emphasis = 0, Rarity = 2, New = false },
	{ Emphasis = 1, Rarity = 4, Arrival = "CARD", New = false },
	{ Emphasis = 0, Rarity = 3, New = true },
	{ Emphasis = 1, Rarity = 4, Arrival = "GLIMPSE", New = true },
	{ Emphasis = 0, Rarity = 1, New = false },
	{ Emphasis = 0, Rarity = 2, New = false },
	{ Emphasis = 0, Rarity = 3, New = false },
	{ Emphasis = 0, Rarity = 1, New = false },
}

-- Every pull gets its own beat, in slot order.
local order = SummonPacing.Order(entries)
check(#order == 10, "all ten pulls play")
for i = 1, 10 do
	check(order[i] == i, "slot order " .. i)
end

-- SKIP lands on the next first discovery after the current beat, else the results.
check(SummonPacing.NextNew(entries, order, 0) == 2, "from the tease: first new pull")
check(SummonPacing.NextNew(entries, order, 1) == 2, "skips the repeat ahead of a new pull")
check(SummonPacing.NextNew(entries, order, 2) == 5, "skips repeats, a new Rare still plays")
check(SummonPacing.NextNew(entries, order, 5) == 6, "next new pull")
check(SummonPacing.NextNew(entries, order, 6) == 0, "no new pull left: results")
check(SummonPacing.NextNew(entries, order, 10) == 0, "on the last beat: results")
check(SummonPacing.NextNew({}, {}, 0) == 0, "empty batch: results")

-- Legendary+ arrival cutscenes are never skipped past, even as repeats; Legendary repeat cards and artifacts are.
do
	local mixed = {
		{ Emphasis = 0, Rarity = 1, New = false },
		{ Emphasis = 2, Rarity = 6, Arrival = "POSE", New = false },
		{ Emphasis = 1, Rarity = 5, Arrival = "CARD", New = false },
		{ Emphasis = 1, Rarity = 5, Arrival = "GLIMPSE", New = true },
		{ Emphasis = 2, Rarity = 7, New = false },
	}
	local o = SummonPacing.Order(mixed)
	check(SummonPacing.NextNew(mixed, o, 0) == 2, "a repeat Exalted walk-out still plays")
	check(SummonPacing.NextNew(mixed, o, 2) == 4, "a Legendary repeat card is skipped, its new arrival is not")
	check(SummonPacing.NextNew(mixed, o, 4) == 0, "no cutscene (artifact) left: results")
	check(SummonPacing.IsUnskippable(mixed[2]), "Exalted POSE is unskippable")
	check(SummonPacing.IsUnskippable(mixed[4]), "Legendary GLIMPSE is unskippable")
	check(not SummonPacing.IsUnskippable(mixed[3]), "Legendary CARD has no cutscene")
	check(not SummonPacing.IsUnskippable(mixed[5]), "no arrival, no cutscene")
	check(not SummonPacing.IsUnskippable(entries[6]), "Superior GLIMPSE stays skippable")
	check(not SummonPacing.IsUnskippable(nil), "nil entry")
end

-- Quick: best card first, then slot order.
do
	local best = SummonPacing.BestFirst(entries)
	check(#best == #entries, "best-first keeps every card")
	check(best[1] == 2, "best card first")
	check(best[2] == 1 and best[3] == 3, "the rest in slot order")
	check(#SummonPacing.BestFirst({}) == 0, "empty batch")
end

-- Upgrade-only tease never promises past Superior.
check(SummonPacing.TeaseEmphasis(0) == 0, "plain tease")
check(SummonPacing.TeaseEmphasis(3) == 1, "Exalted+ is capped to Superior in the tease")

print("[PASS] summon-pacing")
