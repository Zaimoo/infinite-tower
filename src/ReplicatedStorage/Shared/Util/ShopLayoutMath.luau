--!strict
-- ReplicatedStorage/Shared/Util/ShopLayoutMath.luau
-- Pure geometry for the Robux Store's summon pack cards (Hud/ShopPanel). The hero and relic tiles
-- are drawn at fixed design sizes; on a narrow screen a row of them is scaled down to fit and, once
-- that would make them too small to read, wrapped onto more rows. Everything here is in logical
-- pixels of the HUD root (ScreenInsets.CoreUISafeInsets), the same units ShopPanel's Width uses.

export type Fit = {
	Rows: { { number } }, -- tile indices per row, in order
	RowWidths: { number }, -- unscaled width of each row (tiles plus gaps)
	RowHeights: { number }, -- unscaled height of each row (its tallest tile)
	NaturalWidth: number, -- unscaled bounding box of all rows
	NaturalHeight: number,
	Scale: number, -- UIScale for the whole block, at most 1
	Width: number, -- drawn size after Scale
	Height: number,
}

local ShopLayoutMath = {}

ShopLayoutMath.WINDOW_MARGIN = 24 -- Window = screen minus 24 on each axis
ShopLayoutMath.WINDOW_MAX_WIDTH = 1040 -- the Window's UISizeConstraint
ShopLayoutMath.SCROLL_INSET = 32 -- Scroll sits 16 px in from each side of the Window
ShopLayoutMath.LIST_PADDING = 22 -- the Scroll's UIPadding (8 left, 14 right)
ShopLayoutMath.SCROLLBAR = 6 -- the scroll bar draws over the content
ShopLayoutMath.PANEL_INSET = 32 -- pack contents sit 16 px in from each side of the pack panel
ShopLayoutMath.MIN_PANEL_WIDTH = 220

-- Width of one Store row (a pack panel) for a HUD root `screenWidth` wide.
function ShopLayoutMath.PanelWidth(screenWidth: number): number
	local window = math.min(screenWidth - ShopLayoutMath.WINDOW_MARGIN, ShopLayoutMath.WINDOW_MAX_WIDTH)
	local panel = window - ShopLayoutMath.SCROLL_INSET - ShopLayoutMath.LIST_PADDING - ShopLayoutMath.SCROLLBAR
	return math.max(ShopLayoutMath.MIN_PANEL_WIDTH, math.floor(panel))
end

-- Width inside a pack panel that tile rows, odds and buttons may use.
function ShopLayoutMath.ContentWidth(screenWidth: number): number
	return ShopLayoutMath.PanelWidth(screenWidth) - ShopLayoutMath.PANEL_INSET
end

-- Splits `count` items into `rows` consecutive rows whose sizes differ by at most one (larger rows first).
local function split(count: number, rows: number): { { number } }
	local out: { { number } } = {}
	local base, extra = count // rows, count % rows
	local index = 1
	for r = 1, rows do
		local row: { number } = {}
		for _ = 1, base + (if r <= extra then 1 else 0) do
			table.insert(row, index)
			index += 1
		end
		table.insert(out, row)
	end
	return out
end

-- Lays `sizes` (unscaled tile sizes, in display order) into the fewest rows that fit `available`
-- width at a scale of at least `minScale`; if even one tile per row is wider than `available`,
-- that layout is returned scaled to fit. `gap` separates tiles in a row, `rowGap` the rows.
function ShopLayoutMath.FitTiles(sizes: { Vector2 }, gap: number, rowGap: number, available: number, minScale: number): Fit
	local count = #sizes
	local best: Fit? = nil
	for rowCount = 1, math.max(1, count) do
		local rows = split(count, rowCount)
		local widths: { number }, heights: { number } = {}, {}
		local naturalWidth, naturalHeight = 0, 0
		for r, row in rows do
			local w, h = 0, 0
			for i, index in row do
				local size = sizes[index]
				w += size.X + (if i > 1 then gap else 0)
				h = math.max(h, size.Y)
			end
			widths[r], heights[r] = w, h
			naturalWidth = math.max(naturalWidth, w)
			naturalHeight += h + (if r > 1 then rowGap else 0)
		end
		local scale = if naturalWidth > 0 then math.min(1, available / naturalWidth) else 1
		best = {
			Rows = rows, RowWidths = widths, RowHeights = heights,
			NaturalWidth = naturalWidth, NaturalHeight = naturalHeight,
			Scale = scale, Width = naturalWidth * scale, Height = naturalHeight * scale,
		}
		if scale >= minScale then break end
	end
	return best :: Fit
end

-- Rough line count for wrapped body text: Store fonts average about 0.55 em per character.
-- Used to size pack panels around their odds and subtitles, which must never be truncated.
function ShopLayoutMath.TextLines(text: string, textSize: number, width: number): number
	local chars = utf8.len(text) or #text
	if width <= 0 then return chars end
	return math.max(1, math.ceil(chars * textSize * 0.55 / width))
end

-- A single-line width estimate, for deciding whether text fits beside something else.
function ShopLayoutMath.TextWidth(text: string, textSize: number): number
	return (utf8.len(text) or #text) * textSize * 0.55
end

-- How many buttons of `buttonWidth` fit per row in `available`, and the rows needed for `count`.
function ShopLayoutMath.ButtonRows(count: number, buttonWidth: number, gap: number, available: number): (number, number)
	local perRow = math.max(1, math.floor((available + gap) / (buttonWidth + gap)))
	return perRow, math.max(1, math.ceil(count / perRow))
end

return ShopLayoutMath
