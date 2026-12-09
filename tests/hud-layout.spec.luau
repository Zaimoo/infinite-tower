--!strict
-- tests/hud-layout.spec.luau
-- Layout regression suite for hub-polish Step 1A: reproduces the measured 388x762 portrait phone
-- intersection and verifies zero overlaps across portrait/landscape phones, tablets, desktop, and
-- ultrawide screens with 1..5 slots, drawer collapsed/expanded, and raid chip on/off.

local Layout = require(nodes["ReplicatedStorage.Shared.Util.HudLayoutMath"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function assertNoOverlaps(tag: string, res: Layout.BottomLayout, screenX: number, screenY: number)
	local named: { { Name: string, Rect: Layout.Rect } } = {
		{ Name = "Drawer", Rect = res.Rects.Drawer },
		{ Name = "Assign", Rect = res.Rects.Assign },
		{ Name = "Currency", Rect = res.Rects.Currency },
		{ Name = "Power", Rect = res.Rects.Power },
		{ Name = "Event", Rect = res.Rects.Event },
	}
	if res.Rects.RaidChip then
		table.insert(named, { Name = "RaidChip", Rect = res.Rects.RaidChip })
	end
	for _, entry in named do
		local r = entry.Rect
		assert(r.W > 0 and r.H > 0, `{tag}: {entry.Name} non-positive size`)
		assert(r.X >= 0 and r.Y >= 0, `{tag}: {entry.Name} negative origin ({r.X}, {r.Y})`)
		assert(r.X + r.W <= screenX, `{tag}: {entry.Name} overflows right ({r.X + r.W} > {screenX})`)
		assert(r.Y + r.H <= screenY, `{tag}: {entry.Name} overflows bottom ({r.Y + r.H} > {screenY})`)
	end
	for i = 1, #named do
		for j = i + 1, #named do
			local a, b = named[i], named[j]
			assert(
				not Layout.Intersects(a.Rect, b.Rect),
				string.format(
					"%s: %s (%d,%d %dx%d) intersects %s (%d,%d %dx%d)",
					tag,
					a.Name, a.Rect.X, a.Rect.Y, a.Rect.W, a.Rect.H,
					b.Name, b.Rect.X, b.Rect.Y, b.Rect.W, b.Rect.H
				)
			)
		end
	end
end

test("reproduces iPhone 13 portrait 388x762 with zero overlaps (collapsed & expanded)", function()
	for _, slots in { 1, 2, 5 } do
		for _, expanded in { false, true } do
			for _, raidChip in { false, true } do
				local res = Layout.Solve({
					ScreenX = 388,
					ScreenY = 762,
					OpenSlots = slots,
					HasLocked = slots < 5,
					DrawerExpanded = expanded,
					HasRaidChip = raidChip,
					Touch = true,
				})
				assert(res.Narrow and res.Compact, "388x762 must be Narrow + Compact")
				assertNoOverlaps(`388x762 slots={slots} exp={expanded} raid={raidChip}`, res, 388, 762)
				assert(res.AssignHeight >= 44 and res.AssignWidth >= 44, "Assign meets 44x44 touch target")
				assert(res.PowerHeight >= 44, "Power meets 44px touch height")
			end
		end
	end
end)

test("sweep across portrait, landscape, tablet, desktop and ultrawide viewports", function()
	local viewports = {
		{ 360, 640 },
		{ 388, 762 },
		{ 390, 844 },
		{ 749, 388 },
		{ 852, 455 },
		{ 1024, 768 },
		{ 1280, 720 },
		{ 1920, 1080 },
		{ 2560, 1080 },
	}
	for _, vp in viewports do
		for _, slots in { 2, 5 } do
			for _, expanded in { false, true } do
				local res = Layout.Solve({
					ScreenX = vp[1],
					ScreenY = vp[2],
					OpenSlots = slots,
					HasLocked = slots < 5,
					DrawerExpanded = expanded,
					HasRaidChip = true,
					GoalHeight = 88,
				})
				assertNoOverlaps(`{vp[1]}x{vp[2]} slots={slots} exp={expanded}`, res, vp[1], vp[2])
			end
		end
	end
end)

test("input hints resolve by PreferredInput (no Q/E on Touch, LB/RB on Gamepad)", function()
	assert(Layout.ResolveKeyHint("KeyboardAndMouse", "Q", "LB") == "Q")
	assert(Layout.ResolveKeyHint("Gamepad", "Q", "LB") == "LB")
	assert(Layout.ResolveKeyHint("Touch", "Q", "LB") == nil)
end)

test("travel pills outside topbar meet 44px touch height and fit within 388px width", function()
	local w, h = Layout.TravelPillSize(true, false, 388, 3, 8)
	assert(h >= 44, `expected >= 44 height, got {h}`)
	assert(3 * w + 2 * 8 <= 388 - 24, `3 pills ({3 * w + 16}) exceed 388px safe width`)
end)

test("one boost is one compact card, never a bar across the free width", function()
	local w = Layout.BoostCardWidth(52) -- "+50% GOLD"
	assert(w >= Layout.BOOST_CARD_MIN and w <= Layout.BOOST_CARD_MAX, `card width {w} out of range`)
	local g = Layout.BoostGrid(1, w, 962) -- the reported desktop case: ~960 px free beside the currency bar
	assert(g.Columns == 1 and g.Rows == 1 and g.Width == w and g.Height == Layout.BOOST_CARD_HEIGHT, `single card grid {g.Width}x{g.Height}`)
	assert(Layout.BoostCardWidth(0) == Layout.BOOST_CARD_MIN and Layout.BoostCardWidth(0 / 0) == Layout.BOOST_CARD_MIN, "empty or NaN text keeps the minimum")
	assert(Layout.BoostCardWidth(10000) == Layout.BOOST_CARD_MAX, "a long label is clamped, not stretched")
	local none = Layout.BoostGrid(0, w, 962)
	assert(none.Width == 0 and none.Height == 0, "no boosts, no strip")
end)

test("several boosts sit side by side, then stack upward in rows within the room", function()
	local w, gap = 110, Layout.BOOST_CARD_GAP
	local wide = Layout.BoostGrid(5, w, 962)
	assert(wide.Columns == 5 and wide.Rows == 1 and wide.Width == 5 * w + 4 * gap, `5 cards on one row, got {wide.Columns}x{wide.Rows}`)
	for _, room in { 160, 230, 300, 388 - 24, 500 } do
		for count = 1, 8 do
			local g = Layout.BoostGrid(count, w, room)
			assert(g.Width <= math.max(room, w), `{count} cards in {room}px: width {g.Width}`)
			assert(g.Columns * g.Rows >= count and (g.Rows - 1) * g.Columns < count, `{count} cards in {room}px: {g.Columns}x{g.Rows} grid`)
			assert(g.Height == g.Rows * Layout.BOOST_CARD_HEIGHT + (g.Rows - 1) * gap, "height follows rows")
			assert(g.Width == g.Columns * g.CardWidth + (g.Columns - 1) * gap, "width follows columns")
		end
	end
	local tiny = Layout.BoostGrid(3, w, 60) -- never wider than the room, even below one card
	assert(tiny.Columns == 1 and tiny.Rows == 3 and tiny.Width == 60, `tiny room grid {tiny.Width}`)
end)

test("boost cards stay clear of the squad drawer, Send Squad, Squad Power and the event badge", function()
	for _, vp in { { 1327, 697 }, { 1920, 1080 }, { 1280, 720 }, { 844, 390 }, { 388, 762 }, { 360, 640 } } do
		for slots = 1, 5 do
			for _, raid in { false, true } do
			local res = Layout.Solve({ ScreenX = vp[1], ScreenY = vp[2], OpenSlots = slots, HasLocked = slots < 5, DrawerExpanded = true, HasRaidChip = raid })
			local g = Layout.BoostGrid(5, 110, res.BoostMaxWidth)
			assert(g.Width <= res.BoostMaxWidth, "boosts fit their room")
			local rect = { X = res.BoostLeft, Y = vp[2] - res.BoostBottom - g.Height, W = g.Width, H = g.Height }
			for _, name in { "Drawer", "Assign", "Power", "Event", "RaidChip" } do
				local other = (res.Rects :: any)[name]
				assert(other == nil or not Layout.Intersects(rect, other), `{vp[1]}x{vp[2]} slots={slots} raid={raid}: boosts hit {name}`)
			end
			assert(rect.Y >= 0, `{vp[1]}x{vp[2]}: boosts run off the top`)
			end
		end
	end
end)

print(string.format("hud-layout.spec: %d passed", passed))
