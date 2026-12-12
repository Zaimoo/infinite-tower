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

-- Every shape a Next Goal card takes: a Later button or not, a reward or not, a two-line hint or not.
local function goalShapes(): { Layout.GoalCardInputs }
	local shapes = {}
	for _, deferrable in { false, true } do
		for _, reward in { false, true } do
			for _, tall in { false, true } do
				table.insert(shapes, { Compact = false, ScreenX = 0, Deferrable = deferrable, HasReward = reward, TallHint = tall, Collapsed = false })
			end
		end
	end
	return shapes
end

test("Next Goal card: desktop keeps its 300 px card, compact screens get a narrower, shorter one", function()
	local w, h = Layout.GoalCardSize({ Compact = false, ScreenX = 1920, Deferrable = false, HasReward = true, TallHint = false, Collapsed = false })
	assert(w == 300 and h == 88, `desktop card {w}x{h}`)
	w, h = Layout.GoalCardSize({ Compact = false, ScreenX = 1920, Deferrable = true, HasReward = true, TallHint = false, Collapsed = false })
	assert(w == 300 and h == 122, `desktop card with Later {w}x{h}`)
	for _, screenX in { 360, 627, 705, 750, 812, 900 } do
		for _, shape in goalShapes() do
			shape.Compact, shape.ScreenX = true, screenX
			local cw, ch = Layout.GoalCardSize(shape)
			assert(cw >= Layout.GOAL_COMPACT_WIDTH_MIN and cw <= Layout.GOAL_COMPACT_WIDTH_MAX, `{screenX}: compact width {cw}`)
			assert(ch <= 96 and ch < 122, `{screenX}: compact height {ch}`)
			if shape.Deferrable then
				assert(ch >= 27 + Layout.GOAL_COMPACT_LATER_H + 6, `{screenX}: the Later button fits ({ch})`)
			end
			shape.Collapsed = true
			local fw, fh = Layout.GoalCardSize(shape)
			assert(fw == cw and fh == Layout.GOAL_COLLAPSED_HEIGHT, `{screenX}: folded card {fw}x{fh}`)
		end
	end
	assert(Layout.IsCompact(750, 323) and Layout.IsCompact(388, 762) and not Layout.IsCompact(1280, 720), "phones are compact, desktop is not")
end)

test("landscape phones: the Right Rail keeps a 44 px row under the Next Goal card, which clears the bottom cards", function()
	local railRow = 44 + math.floor(math.floor(44 * 0.36) * 0.55) -- one 44 px rail button with its label
	-- HUD root sizes (inside CoreUISafeInsets) of phones in landscape, from the iPhone 17 Pro's 750x323 down.
	for _, vp in { { 750, 323 }, { 812, 333 }, { 705, 300 }, { 667, 317 }, { 627, 300 }, { 600, 290 } } do
		for _, shape in goalShapes() do
			shape.Compact, shape.ScreenX = Layout.IsCompact(vp[1], vp[2]), vp[1]
			local gw, gh = Layout.GoalCardSize(shape)
			for _, slots in { 1, 5 } do
				local res = Layout.Solve({ ScreenX = vp[1], ScreenY = vp[2], OpenSlots = slots, HasLocked = slots < 5, DrawerExpanded = true,
					HasRaidChip = false, GoalHeight = gh, Edge = 12, TopZone = 92, ZoneGap = 16, StackGap = 12, Touch = true })
				local tag = `{vp[1]}x{vp[2]} later={shape.Deferrable} reward={shape.HasReward} tall={shape.TallHint}`
				assert(res.GoalTop == 12, `{tag}: card starts at the top edge ({res.GoalTop})`)
				assert(res.RightBottom - res.RightTop >= railRow, `{tag}: rail gets {res.RightBottom - res.RightTop}px`)
				local card = { X = vp[1] - 12 - gw, Y = res.GoalTop, W = gw, H = gh }
				for _, name in { "Drawer", "Assign", "Currency", "Power", "Event" } do
					assert(not Layout.Intersects(card, (res.Rects :: any)[name]), `{tag}: goal card hits {name}`)
				end
			end
		end
	end
end)

test("desktop keeps the Next Goal card in the top zone", function()
	local res = Layout.Solve({ ScreenX = 1920, ScreenY = 1020, OpenSlots = 3, HasLocked = true, DrawerExpanded = false, HasRaidChip = false,
		GoalHeight = 122, TopZone = 92, ZoneGap = 16 })
	assert(res.GoalTop == 92 and res.GoalGap == 16 and res.RightTop == 92 + 122 + 16, `desktop goal top {res.GoalTop}, rail top {res.RightTop}`)
end)

test("touch actions clear jump, each other and the landscape thumbstick", function()
	-- CoreUISafeInsets sizes, including Studio's iPhone 7, iPhone 17 Pro and iPad.
	for _, size in { { 666, 316 }, { 750, 323 }, { 640, 280 }, { 320, 510 }, { 401, 720 },
		{ 960, 542 }, { 1179, 761 }, { 820, 1122 } } do
		local w, h = size[1], size[2]
		local controls = Layout.TouchControls(w, h, nil)
		for name, rect in controls do
			assert(rect.W >= 44 and rect.H >= 44, name)
			assert(rect.X >= 0 and rect.X + rect.W <= w and rect.Y >= 0 and rect.Y + rect.H <= h, name)
			if w > h then assert(rect.X >= w * 0.4, name .. " enters movement area") end
			for other, box in controls do
				assert(name == other or not Layout.Intersects(rect, box), `{name} overlaps {other} at {w}x{h}`)
			end
		end
	end
end)

test("touch controls follow native jump when it moves or resizes", function()
	local jump = { X = 620, Y = 210, W = 88, H = 88 }
	local controls = Layout.TouchControls(750, 323, jump)
	assert(controls.Sprint.X + controls.Sprint.W / 2 == jump.X + jump.W / 2)
	assert(controls.Sprint.Y + controls.Sprint.H < jump.Y)
	assert(controls.Recall.X + controls.Recall.W < jump.X)
end)

test("short landscape phones keep the goal clear of sprint even on tower floors", function()
	for _, w in { 568, 600, 666, 705, 750 } do
		local header = Layout.TouchHeader(w, 280)
		local controls = Layout.TouchControls(w, 280, nil)
		local goal = { X = w - 12 - header.GoalWidth, Y = 16, W = header.GoalWidth, H = 96 }
		assert(not header.Stacked and not Layout.Intersects(goal, controls.Sprint))
		assert(header.BannerTop >= 64 or (w - header.BannerWidth) / 2 >= 214)
	end
end)

test("mobile menu leaves the stick, jump and sprint usable", function()
	for _, size in { { 666, 316 }, { 705, 280 }, { 750, 323 }, { 360, 560 }, { 401, 720 }, { 960, 542 }, { 1179, 761 } } do
		local w, h = size[1], size[2]
		local controls = Layout.TouchControls(w, h, nil)
		for _, top in if w < 600 then { 60, 148 } else { 12 } do
			local menu = Layout.TouchMenu(w, h, top, controls.Jump)
			assert(menu.X + menu.W <= w and menu.Y + menu.H <= h)
			assert(not Layout.Intersects(menu, controls.Jump))
			assert(not Layout.Intersects(menu, controls.Sprint))
			if w > h then
				assert(menu.X >= w * 0.4)
			else
				assert(menu.Y + menu.H <= h * 0.6)
			end
		end
	end
end)

print(string.format("hud-layout.spec: %d passed", passed))
