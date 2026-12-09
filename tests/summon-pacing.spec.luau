--!strict
-- SummonPacing: every pull plays its own beat; SKIP jumps past repeats to the next first discovery and holds for the
-- rest of the batch; Quick best-first.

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
	{ Emphasis = 1, Rarity = 5, Arrival = "GLIMPSE", New = true },
	{ Emphasis = 1, Rarity = 5, Arrival = "CARD", New = false },
	{ Emphasis = 0, Rarity = 3, New = false },
	{ Emphasis = 0, Rarity = 1, New = false },
}

-- Every pull gets its own beat, in slot order.
local order = SummonPacing.Order(entries)
check(#order == 10, "all ten pulls play")
for i = 1, 10 do
	check(order[i] == i, "slot order " .. i)
end

-- SKIP lands on the next first discovery after the current beat, whatever its rarity, else the results.
check(SummonPacing.NextNew(entries, order, 0) == 2, "from the tease: first new pull")
check(SummonPacing.NextNew(entries, order, 1) == 2, "skips the repeat ahead of a new pull")
check(SummonPacing.NextNew(entries, order, 2) == 5, "skips repeats, a new Rare still plays")
check(SummonPacing.NextNew(entries, order, 5) == 6, "a new Superior still plays")
check(SummonPacing.NextNew(entries, order, 6) == 7, "a new Exalted still plays")
check(SummonPacing.NextNew(entries, order, 7) == 0, "a repeat Exalted is skipped: results")
check(SummonPacing.NextNew(entries, order, 10) == 0, "on the last beat: results")
check(SummonPacing.NextNew({}, {}, 0) == 0, "empty batch: results")
check(SummonPacing.KeepsOnSkip({ Emphasis = 0, Rarity = 1, New = true }), "a new Common keeps its beat")
check(not SummonPacing.KeepsOnSkip({ Emphasis = 2, Rarity = 7, New = false }), "a repeat Mythical does not")
check(not SummonPacing.KeepsOnSkip(nil), "nil entry")

-- A SKIP holds for the rest of the batch: after the first discovery it skipped to, the reveal never falls back to
-- playing the repeats behind it (the bug: SKIP worked once, then every remaining pull played again).
check(SummonPacing.NextPos(entries, order, 2, false) == 3, "no skip: the next pull plays")
check(SummonPacing.NextPos(entries, order, 10, false) == 0, "no skip: after the last pull, the results")
check(SummonPacing.NextPos(entries, order, 2, true) == 5, "skipping: from the new Legendary on to the new Rare, past the repeats")
check(SummonPacing.NextPos(entries, order, 5, true) == 6, "skipping: on to the new Superior")
check(SummonPacing.NextPos(entries, order, 7, true) == 0, "skipping: no first discovery left, the results")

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
check(SummonPacing.TeaseEmphasis(3) == 1, "Legendary+ is capped to Superior in the tease")

print("[PASS] summon-pacing")
