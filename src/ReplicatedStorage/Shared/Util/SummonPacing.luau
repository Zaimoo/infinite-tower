--!strict
-- ReplicatedStorage/Shared/Util/SummonPacing.luau
-- 10x pacing for the summon reveal (GDD §4.1.1). Pure.
--   * Every pull plays its own summoning beat, in slot order.
--   * SKIP jumps past repeat pulls to the next first discovery or Legendary+ arrival cutscene (which still plays its
--     beat and its cutscene), and to the results once none is left. Legendary+ cutscenes cannot be skipped.
--   * Quick: one burst, then the results best-first.

local SummonPacing = {}

-- Legendary (rarity 5) and higher hero arrival cutscenes can never be skipped.
SummonPacing.UNSKIPPABLE_MIN_RARITY = 5

export type Entry = { Emphasis: number, Rarity: number, Arrival: string?, New: boolean? }

-- The beat order for a batch: every pull, in slot order.
function SummonPacing.Order(entries: { Entry }): { number }
	local order = table.create(#entries)
	for i = 1, #entries do
		order[i] = i
	end
	return order
end

-- True when this pull's arrival is a Legendary+ cutscene, which SKIP never jumps past or cuts short.
function SummonPacing.IsUnskippable(entry: Entry?): boolean
	if not entry then
		return false
	end
	local arrival = entry.Arrival
	return arrival ~= nil and arrival ~= "CARD" and (entry.Rarity or 1) >= SummonPacing.UNSKIPPABLE_MIN_RARITY
end

-- Where a SKIP press lands. `pos` is the position in `order` currently playing (0 = before the first beat).
-- Returns the position of the next first discovery or Legendary+ arrival cutscene, or 0 for the results grid.
function SummonPacing.NextNew(entries: { Entry }, order: { number }, pos: number): number
	for p = math.max(0, pos) + 1, #order do
		local entry = entries[order[p]]
		if entry and (entry.New == true or SummonPacing.IsUnskippable(entry)) then
			return p
		end
	end
	return 0
end

-- Results order for Quick: the best card first, then the rest in slot order.
function SummonPacing.BestFirst(entries: { Entry }): { number }
	local best = 0
	for i, e in ipairs(entries) do
		local b = entries[best]
		if best == 0 or (e.Rarity or 1) > (b.Rarity or 1) or ((e.Rarity or 1) == (b.Rarity or 1) and (e.Emphasis or 0) > (b.Emphasis or 0)) then
			best = i
		end
	end
	local order: { number } = {}
	if best > 0 then
		table.insert(order, best)
	end
	for i = 1, #entries do
		if i ~= best then
			table.insert(order, i)
		end
	end
	return order
end

-- The teaser's colour and line never promise more than Superior (upgrade-only suspense). Exalted+ is revealed by
-- the late "crack" step of the charge instead.
function SummonPacing.TeaseEmphasis(bestEmphasis: number): number
	return math.min(bestEmphasis, 1)
end

return SummonPacing
