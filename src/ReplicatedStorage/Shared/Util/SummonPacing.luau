--!strict
-- ReplicatedStorage/Shared/Util/SummonPacing.luau
-- 10x pacing for the summon reveal (GDD §4.1.1). Pure.
--   * Every pull plays its own summoning beat, in slot order.
--   * SKIP jumps past repeat pulls to the next first discovery (which still plays its beat and its arrival
--     cutscene), and to the results once no first discovery is left. A SKIP holds for the rest of the batch: after
--     that first discovery the reveal skips on to the next one, never back to playing repeats (NextPos).
--   * Quick: one burst, then the results best-first.

local SummonPacing = {}

export type Entry = { Emphasis: number, Rarity: number, Arrival: string?, New: boolean? }

-- True when a pull still plays its beat (and its arrival cutscene) through a SKIP: a first discovery.
function SummonPacing.KeepsOnSkip(entry: Entry?): boolean
	return entry ~= nil and entry.New == true
end

-- The beat order for a batch: every pull, in slot order.
function SummonPacing.Order(entries: { Entry }): { number }
	local order = table.create(#entries)
	for i = 1, #entries do
		order[i] = i
	end
	return order
end

-- Where a SKIP press lands. `pos` is the position in `order` currently playing (0 = before the first beat).
-- Returns the position of the next first discovery (KeepsOnSkip), or 0 for the results grid.
function SummonPacing.NextNew(entries: { Entry }, order: { number }, pos: number): number
	for p = math.max(0, pos) + 1, #order do
		local entry = entries[order[p]]
		if SummonPacing.KeepsOnSkip(entry) then
			return p
		end
	end
	return 0
end

-- The position to play after the beat at `pos`: the next one in order, or, once the player has pressed SKIP in this
-- batch, the next first discovery. 0 means the results grid.
function SummonPacing.NextPos(entries: { Entry }, order: { number }, pos: number, skipping: boolean?): number
	if skipping then
		return SummonPacing.NextNew(entries, order, pos)
	end
	local nextPos = math.max(0, pos) + 1
	return if nextPos <= #order then nextPos else 0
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

-- The teaser's colour and line never promise more than Superior (upgrade-only suspense). Legendary+ is revealed by
-- the late "crack" step of the charge instead.
function SummonPacing.TeaseEmphasis(bestEmphasis: number): number
	return math.min(bestEmphasis, 1)
end

return SummonPacing
