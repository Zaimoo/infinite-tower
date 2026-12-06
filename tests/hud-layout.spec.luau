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

print(string.format("hud-layout.spec: %d passed", passed))
