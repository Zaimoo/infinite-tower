--!strict
-- tests/shop-layout.spec.luau
-- Robux Store pack cards (Hud/ShopPanel via ShopLayoutMath): the Star's Arrival, Gilded Mirror and
-- Gilded Anvil tiles and buy buttons fit inside their panel on phones (landscape and portrait),
-- tablets and desktop, never scale below their readable minimum unless one tile per row still
-- doesn't fit, and keep the original single-row layout on desktop.

local Layout = require(nodes["ReplicatedStorage.Shared.Util.ShopLayoutMath"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function sizes(...: { number }): { Vector2 }
	local out: { Vector2 } = {}
	for _, s in { ... } do table.insert(out, Vector2.new(s[1], s[2])) end
	return out
end

local SMALL, BIG, ANVIL, BUY = { 142, 196 }, { 196, 236 }, { 146, 206 }, { 196, 84 }
local PACKS = {
	{ Name = "Star's Arrival tiles", Sizes = sizes(SMALL, SMALL, SMALL, BIG), Gap = 12, RowGap = 12, Min = 0.7 },
	{ Name = "Gilded Mirror tiles", Sizes = sizes(SMALL, SMALL, SMALL, SMALL, BIG), Gap = 10, RowGap = 12, Min = 0.7 },
	{ Name = "Gilded Anvil tiles", Sizes = sizes(ANVIL, ANVIL, ANVIL, ANVIL, ANVIL, ANVIL), Gap = 8, RowGap = 16, Min = 0.75 },
	{ Name = "3 buy buttons", Sizes = sizes(BUY, BUY, BUY), Gap = 14, RowGap = 26, Min = 0.85 },
	{ Name = "2 buy buttons", Sizes = sizes(BUY, BUY), Gap = 14, RowGap = 26, Min = 0.85 },
}
-- Logical HUD-root widths: iPhone SE portrait/landscape, a 390 portrait phone, an 844 landscape phone,
-- a portrait tablet, a laptop and a wide desktop.
local SCREENS = { 320, 360, 375, 390, 667, 740, 768, 844, 1024, 1280, 1920 }

test("panel width follows the Store window and never goes below the minimum", function()
	assert(Layout.PanelWidth(1920) == Layout.PanelWidth(1280), "the window is capped at 1040 on wide screens")
	assert(Layout.PanelWidth(1280) == 1040 - 32 - 22 - 6, "desktop panel")
	assert(Layout.PanelWidth(667) == 643 - 60, "SE landscape panel")
	assert(Layout.PanelWidth(100) == Layout.MIN_PANEL_WIDTH, "clamped")
	assert(Layout.ContentWidth(667) == Layout.PanelWidth(667) - 32, "content inset")
end)

test("every pack's tiles and buttons fit inside the panel on every screen", function()
	for _, screen in SCREENS do
		local available = Layout.ContentWidth(screen)
		for _, pack in PACKS do
			local fit = Layout.FitTiles(pack.Sizes, pack.Gap, pack.RowGap, available, pack.Min)
			local tag = `{pack.Name} @ {screen}`
			assert(fit.Width <= available + 1e-6, `{tag}: {fit.Width} wider than {available}`)
			assert(fit.Scale > 0 and fit.Scale <= 1, `{tag}: scale {fit.Scale}`)
			local seen = 0
			for r, row in fit.Rows do
				assert(#row > 0, `{tag}: empty row {r}`)
				for _, index in row do
					seen += 1
					assert(index == seen, `{tag}: tiles out of order`)
				end
				assert(fit.RowWidths[r] <= fit.NaturalWidth, `{tag}: row {r} wider than the block`)
			end
			assert(seen == #pack.Sizes, `{tag}: {seen} of {#pack.Sizes} tiles placed`)
			-- Readable: below the minimum only when one tile per row still doesn't fit.
			if fit.Scale < pack.Min then
				assert(#fit.Rows == #pack.Sizes, `{tag}: scale {fit.Scale} with rows left to wrap into`)
			end
		end
	end
end)

test("desktop keeps every pack on one row at full size", function()
	for _, screen in { 1280, 1920 } do
		local available = Layout.ContentWidth(screen)
		for _, pack in PACKS do
			local fit = Layout.FitTiles(pack.Sizes, pack.Gap, pack.RowGap, available, pack.Min)
			assert(#fit.Rows == 1 and fit.Scale == 1, `{pack.Name} @ {screen}: {#fit.Rows} rows at {fit.Scale}`)
		end
	end
end)

test("the reported phone sizes wrap instead of clipping", function()
	-- 667x375 landscape: the Mirror's five heroes (804 px) wrap to two full-size rows.
	local mirror = Layout.FitTiles(PACKS[2].Sizes, 10, 12, Layout.ContentWidth(667), 0.7)
	assert(#mirror.Rows == 2 and mirror.Scale == 1, `mirror landscape {#mirror.Rows} rows at {mirror.Scale}`)
	assert(#mirror.Rows[1] == 3 and #mirror.Rows[2] == 2, "larger row first, Rook last")
	-- Star's Arrival (658 px) stays on one row, scaled.
	local stars = Layout.FitTiles(PACKS[1].Sizes, 12, 12, Layout.ContentWidth(667), 0.7)
	assert(#stars.Rows == 1 and stars.Scale < 1 and stars.Scale >= 0.7, `stars landscape {#stars.Rows} rows at {stars.Scale}`)
	-- 375 portrait: buy buttons stack one per row at full size.
	local buys = Layout.FitTiles(PACKS[4].Sizes, 14, 26, Layout.ContentWidth(375), 0.85)
	assert(#buys.Rows == 3 and buys.Scale == 1, `buys portrait {#buys.Rows} rows at {buys.Scale}`)
	assert(buys.Height == 84 * 3 + 26 * 2, "row gaps leave room for the struck-through price")
end)

test("heights add up the rows and scale with the block", function()
	local fit = Layout.FitTiles(sizes(SMALL, BIG), 10, 12, 1000, 0.7)
	assert(fit.NaturalHeight == 236 and fit.Height == 236 and fit.NaturalWidth == 348, "one row: tallest tile")
	local tight = Layout.FitTiles(sizes(SMALL, BIG), 10, 12, 174, 0.7)
	assert(#tight.Rows == 2 and tight.NaturalHeight == 196 + 12 + 236, "two rows")
	assert(math.abs(tight.Height - tight.NaturalHeight * tight.Scale) < 1e-9, "drawn height is scaled")
end)

test("text estimates grow with length and shrink with width", function()
	local odds = "Odds: Isabelle 50% · Nyx 28% · Caspian 14% · Seraphine 6% · Rook 2%. Every 10x includes Caspian or better. Mirror heroes copy 110-150% of your best hero's power."
	assert(Layout.TextLines(odds, 13, Layout.ContentWidth(1280)) == 2, "desktop odds keep their two lines")
	assert(Layout.TextLines(odds, 13, Layout.ContentWidth(375)) >= 5, "portrait odds wrap further")
	assert(Layout.TextLines("", 13, 100) == 1 and Layout.TextLines("x", 13, 0) >= 1, "edge cases")
	local perRow, rows = Layout.ButtonRows(5, 104, 8, 259)
	assert(perRow == 2 and rows == 3, `spark picks {perRow} per row, {rows} rows`)
	assert(select(2, Layout.ButtonRows(6, 100, 8, 1000)) == 1, "one row on desktop")
end)

print(`shop-layout: {passed} passed`)
