--!strict
-- ReplicatedStorage/Shared/Util/HudLayoutMath.luau
-- Single layout owner for the HUD's bottom dock, rails, and travel row (hub-polish Step 1A).
-- Pure geometry: given live safe-area dimensions, squad slot count, drawer expansion and active
-- badges, returns non-overlapping logical-pixel rectangles across portrait/landscape phones,
-- tablets, desktop, and ultrawide viewports.

export type Rect = {
	X: number,
	Y: number,
	W: number,
	H: number,
}

export type Inputs = {
	ScreenX: number,
	ScreenY: number,
	Edge: number?,
	TopZone: number?,
	GoalHeight: number?,
	ZoneGap: number?,
	StackGap: number?,
	OpenSlots: number,
	HasLocked: boolean,
	DrawerExpanded: boolean,
	HasRaidChip: boolean,
	RaidChipHeight: number?,
	Touch: boolean?,
}

export type BottomLayout = {
	Compact: boolean,
	Narrow: boolean,
	Short: boolean,
	TileWidth: number,
	StripSlotSize: number,
	StripGap: number,
	DrawerCollapsedWidth: number,
	CardWidth: number,
	CardHeight: number,
	DrawerWidth: number,
	DrawerHeight: number,
	AssignWidth: number,
	AssignHeight: number,
	AssignButtonSize: number,
	AssignMode: "BesideDrawer" | "RightDock",
	CurrencyWidth: number,
	CurrencyChipWidth: number,
	CurrencyHeight: number,
	CurrencyBottom: number,
	PowerWidth: number,
	PowerHeight: number,
	PowerBottom: number,
	EventWidth: number,
	EventHeight: number,
	EventBottom: number,
	RaidChipBottom: number,
	BoostLeft: number,
	BoostBottom: number,
	BoostMaxWidth: number,
	LeftTop: number,
	LeftBottom: number,
	GoalTop: number, -- the Next Goal card's top (HudApp may push it below a dropped travel row)
	GoalGap: number, -- between the goal card and the Right Rail
	RightTop: number,
	RightBottom: number,
	-- Resolved logical-pixel bounding boxes inside the inset-aware HUD root (origin top-left).
	Rects: {
		Drawer: Rect,
		Assign: Rect,
		Currency: Rect,
		Power: Rect,
		Event: Rect,
		RaidChip: Rect?,
	},
}

local HudLayoutMath = {}

HudLayoutMath.STRIP_HEIGHT = 56
HudLayoutMath.STRIP_PAD = 6
HudLayoutMath.STRIP_SLOT_DEFAULT = 44
HudLayoutMath.STRIP_SLOT_MIN = 44 -- never shrink below 44px touch target
HudLayoutMath.STRIP_GAP_DEFAULT = 4
HudLayoutMath.DRAWER_TAB_WIDTH = 50 -- 6px gap + 44px collapse tab
HudLayoutMath.STATUS_TILE_MAX = 180
HudLayoutMath.STATUS_TILE_MIN = 136
HudLayoutMath.LOCKED_TILE = 92
HudLayoutMath.CARD_PAD = 10
HudLayoutMath.CARD_HEADER_H = 22
HudLayoutMath.CARD_TILE_H = 86
HudLayoutMath.CARD_TILE_GAP = 6
HudLayoutMath.CURRENCY_HEIGHT = 40
HudLayoutMath.CURRENCY_WIDTH_MAX = 296
HudLayoutMath.POWER_WIDTH_DESKTOP = 200
HudLayoutMath.POWER_HEIGHT_DESKTOP = 58
HudLayoutMath.EVENT_HEIGHT_DESKTOP = 52
HudLayoutMath.POWER_WIDTH_COMPACT = 130
HudLayoutMath.POWER_HEIGHT_COMPACT = 44
HudLayoutMath.EVENT_HEIGHT_COMPACT = 40
HudLayoutMath.POWER_WIDTH_NARROW = 116
HudLayoutMath.POWER_HEIGHT_NARROW = 44
HudLayoutMath.EVENT_HEIGHT_NARROW = 40
HudLayoutMath.ZONE_GAP_HORIZONTAL = 8
HudLayoutMath.ROW_GAP = 8
-- Running-boost cards (potions, mercy, Rested XP, satchel) beside the currency bar (GDD §4.9).
HudLayoutMath.BOOST_CARD_HEIGHT = 38
HudLayoutMath.BOOST_CARD_GAP = 6
HudLayoutMath.BOOST_CARD_CHROME = 44 -- 6 left pad + 24 icon + 5 gap + 9 right pad
HudLayoutMath.BOOST_CARD_MIN = 84
HudLayoutMath.BOOST_CARD_MAX = 150
-- Next Goal card (top-right). Compact screens get a narrower, shorter card; a collapsed card is
-- only its header strip.
HudLayoutMath.GOAL_WIDTH = 300
HudLayoutMath.GOAL_HEIGHT = 88
HudLayoutMath.GOAL_LATER_ROW = 34 -- desktop: the Later button gets its own row under the text
HudLayoutMath.GOAL_COMPACT_WIDTH_MIN = 200
HudLayoutMath.GOAL_COMPACT_WIDTH_MAX = 260
HudLayoutMath.GOAL_COMPACT_WIDTH_SHARE = 0.32
HudLayoutMath.GOAL_COLLAPSED_HEIGHT = 32
HudLayoutMath.GOAL_COMPACT_LATER_W = 60 -- compact: the Later button sits beside the title and hint
HudLayoutMath.GOAL_COMPACT_LATER_H = 30

export type GoalCardInputs = {
	Compact: boolean,
	ScreenX: number,
	Deferrable: boolean, -- shows a Later / Skip button
	HasReward: boolean,
	TallHint: boolean, -- a hint that wraps onto two lines
	Collapsed: boolean,
}

export type BoostGrid = {
	Columns: number,
	Rows: number,
	CardWidth: number,
	Width: number,
	Height: number,
}

-- True when two axis-aligned rectangles have a positive-area intersection.
function HudLayoutMath.Intersects(a: Rect, b: Rect): boolean
	return a.X < (b.X + b.W) and (a.X + a.W) > b.X and a.Y < (b.Y + b.H) and (a.Y + a.H) > b.Y
end

function HudLayoutMath.StatusCardWidth(tiles: number, hasLocked: boolean, tileWidth: number): number
	local count = tiles + (if hasLocked then 1 else 0)
	return HudLayoutMath.CARD_PAD * 2
		+ tiles * tileWidth
		+ (if hasLocked then HudLayoutMath.LOCKED_TILE else 0)
		+ math.max(0, count - 1) * HudLayoutMath.CARD_TILE_GAP
end

function HudLayoutMath.StatusCardHeight(compact: boolean): number
	if compact then
		return 66
	end
	return HudLayoutMath.CARD_PAD * 2 + HudLayoutMath.CARD_HEADER_H + HudLayoutMath.CARD_TILE_H
end

function HudLayoutMath.StripWidth(slots: number, hasLocked: boolean, slotSize: number?, gap: number?): number
	local s = slotSize or HudLayoutMath.STRIP_SLOT_DEFAULT
	local g = gap or HudLayoutMath.STRIP_GAP_DEFAULT
	local count = slots + (if hasLocked then 1 else 0) + 1 -- + chevron toggle
	return HudLayoutMath.STRIP_PAD * 2 + count * s + math.max(0, count - 1) * g
end

-- One boost card's width: padding, icon and its widest text line, clamped so a card stays compact.
function HudLayoutMath.BoostCardWidth(textWidth: number): number
	local text = if textWidth == textWidth then math.max(0, textWidth) else 0
	return math.clamp(math.ceil(HudLayoutMath.BOOST_CARD_CHROME + text), HudLayoutMath.BOOST_CARD_MIN, HudLayoutMath.BOOST_CARD_MAX)
end

-- Boost cards side by side, as many per row as fit in maxWidth; extra rows stack above. The grid is
-- only as wide and tall as its cards, so one boost is one card, never a bar across the screen.
function HudLayoutMath.BoostGrid(count: number, cardWidth: number, maxWidth: number, gap: number?, cardHeight: number?): BoostGrid
	if count <= 0 then
		return { Columns = 0, Rows = 0, CardWidth = 0, Width = 0, Height = 0 }
	end
	local g = gap or HudLayoutMath.BOOST_CARD_GAP
	local h = cardHeight or HudLayoutMath.BOOST_CARD_HEIGHT
	local room = math.max(1, maxWidth)
	local w = math.min(cardWidth, room)
	local columns = math.clamp((room + g) // (w + g), 1, count)
	local rows = math.ceil(count / columns)
	return {
		Columns = columns,
		Rows = rows,
		CardWidth = w,
		Width = columns * w + (columns - 1) * g,
		Height = rows * h + (rows - 1) * g,
	}
end

function HudLayoutMath.ResolveKeyHint(preferredInput: string, keyboardHint: string, gamepadHint: string?): string?
	if preferredInput == "KeyboardAndMouse" then
		return keyboardHint
	elseif preferredInput == "Gamepad" then
		return gamepadHint
	end
	return nil
end

function HudLayoutMath.TravelPillSize(compact: boolean, inTopbar: boolean, screenX: number, count: number, gap: number?): (number, number)
	local g = gap or 8
	if inTopbar then
		return if compact then 86 else 106, if compact then 34 else 38
	end
	-- Outside the topbar (narrow phones / portrait): guarantee >= 44px touch target height.
	local maxPerPill = math.floor((math.max(180, screenX - 24) - math.max(0, count - 1) * g) / math.max(1, count))
	local w = math.clamp(maxPerPill, 64, if compact then 110 else 116)
	return w, 44
end

-- Phones and short windows: the HUD switches to its compact sizes (Solve's `Compact`).
function HudLayoutMath.IsCompact(screenX: number, screenY: number): boolean
	return screenX < 700 or screenY < 480
end

-- Width and height of the Next Goal card. Desktop keeps the full 300 px card (88 px, plus a row for
-- the Later button); compact screens get about a third of the width (200-260 px) and only the rows
-- the goal uses, with the Later button beside the text. Collapsed, the card is its header strip.
function HudLayoutMath.GoalCardSize(input: GoalCardInputs): (number, number)
	if not input.Compact then
		if input.Collapsed then return HudLayoutMath.GOAL_WIDTH, HudLayoutMath.GOAL_COLLAPSED_HEIGHT end
		return HudLayoutMath.GOAL_WIDTH, HudLayoutMath.GOAL_HEIGHT + (if input.Deferrable then HudLayoutMath.GOAL_LATER_ROW else 0)
	end
	local width = math.clamp(math.floor(input.ScreenX * HudLayoutMath.GOAL_COMPACT_WIDTH_SHARE),
		HudLayoutMath.GOAL_COMPACT_WIDTH_MIN, HudLayoutMath.GOAL_COMPACT_WIDTH_MAX)
	if input.Collapsed then return width, HudLayoutMath.GOAL_COLLAPSED_HEIGHT end
	-- Header 24, title from 27 (17 tall), hint (15 a line), reward (16), 6 px under the last row.
	local height = 27 + 17 + (if input.TallHint then 30 else 15) + (if input.HasReward then 16 else 0) + 6
	if input.Deferrable then height = math.max(height, 27 + HudLayoutMath.GOAL_COMPACT_LATER_H + 6) end
	return width, height
end

-- Stack the header only when there is room above the stick. Short phones keep
-- a single row of buttons and can drop the floor title below it.
function HudLayoutMath.TouchHeader(width: number, height: number)
	local stacked = width < 600 and height > width
	local smallWide = width < 600 and not stacked
	return {
		Stacked = stacked,
		SmallWide = smallWide,
		GoalWidth = if stacked then math.clamp(width - 166, 140, 260) else 200,
		BannerTop = if smallWide then 68 else 14,
		BannerWidth = if stacked then width - 32 elseif smallWide then math.floor(width * 0.44) else width - 440,
	}
end

-- Native controls share the HUD's safe-area coordinates. Reserve both bottom corners,
-- including the space a dynamic stick needs when a player picks their thumb back up.
function HudLayoutMath.TouchControls(width: number, height: number, nativeJump: Rect?)
	local large = math.min(width, height) >= 500
	local jump = nativeJump or (if large
		then { X = width - 170, Y = height - 210, W = 120, H = 120 }
		else { X = width - 95, Y = height - 90, W = 70, H = 70 })
	local size = if jump.W >= 100 then 76 else 60
	local gap = 12
	local sprint = {
		X = math.round(jump.X + (jump.W - size) / 2),
		Y = jump.Y - gap - size,
		W = size, H = size,
	}
	local x = jump.X - gap - 68
	local y = math.round(jump.Y + (jump.H - 52) / 2)
	return {
		Jump = jump,
		Sprint = sprint,
		Overdrive = { X = x, Y = y - 64, W = 68, H = 52 },
		Recall = { X = x, Y = y, W = 68, H = 52 },
	}
end

-- Below the header, to the right of the dynamic stick's landscape activation
-- zone. In portrait the stick spans the full width of the lower 40% instead.
function HudLayoutMath.TouchMenu(width: number, height: number, top: number, jump: Rect): Rect
	local portrait = height > width
	local left = if portrait then 8 else math.ceil(width * 0.4) + 6
	local right = if portrait then width - 8 else jump.X - 8
	local w = math.clamp(right - left, 236, 330)
	local bottom = if portrait then math.floor(height * 0.6) - 6 else height - 8
	local y = math.min(top + (if HudLayoutMath.TouchHeader(width, height).Stacked then 116 else 64), bottom - 96)
	return {
		X = math.max(left, math.floor((width - w) / 2)),
		Y = y,
		W = w,
		H = math.clamp(bottom - y, 96, 342),
	}
end

function HudLayoutMath.Solve(input: Inputs): BottomLayout
	local screenX = math.max(280, math.floor(input.ScreenX))
	local screenY = math.max(280, math.floor(input.ScreenY))
	local edge = input.Edge or 12
	local topZone = input.TopZone or 92
	local goalHeight = input.GoalHeight or 0
	local zoneGap = input.ZoneGap or 16
	local stackGap = input.StackGap or 12
	local openSlots = math.clamp(math.floor(input.OpenSlots), 1, 5)
	local hasLocked = input.HasLocked == true
	local expanded = input.DrawerExpanded == true
	local hasRaidChip = input.HasRaidChip == true
	local raidChipH = input.RaidChipHeight or 44
	local gap = HudLayoutMath.ZONE_GAP_HORIZONTAL
	local rowGap = HudLayoutMath.ROW_GAP

	local usableW = math.max(240, screenX - 2 * edge)
	local narrow = screenX < 540
	local short = screenY < 480
	local compact = HudLayoutMath.IsCompact(screenX, screenY)

	local powerW: number
	local powerH: number
	local eventW: number
	local eventH: number
	if narrow then
		powerW = math.min(HudLayoutMath.POWER_WIDTH_NARROW, math.floor(usableW * 0.34))
		powerH = HudLayoutMath.POWER_HEIGHT_NARROW
		eventW = powerW
		eventH = HudLayoutMath.EVENT_HEIGHT_NARROW
	elseif compact then
		powerW = HudLayoutMath.POWER_WIDTH_COMPACT
		powerH = HudLayoutMath.POWER_HEIGHT_COMPACT
		eventW = powerW
		eventH = HudLayoutMath.EVENT_HEIGHT_COMPACT
	else
		powerW = HudLayoutMath.POWER_WIDTH_DESKTOP
		powerH = HudLayoutMath.POWER_HEIGHT_DESKTOP
		eventW = powerW
		eventH = HudLayoutMath.EVENT_HEIGHT_DESKTOP
	end

	-- Assign button footprint (kept >= 44x44 logical touch target).
	local assignButtonSize = if compact then 44 else 48
	local assignW = if narrow then 60 elseif compact then 68 else 72
	local assignH = assignButtonSize + math.floor(math.floor(assignButtonSize * 0.36) * 0.55)

	-- Narrow portrait phones stack Power & Event into Row 2/3 on the right, giving Row 1
	-- exclusively to SquadDrawer + right-docked Assign so nothing can ever overlap.
	local assignMode: "BesideDrawer" | "RightDock" = if narrow then "RightDock" else "BesideDrawer"
	local row1MaxDrawerW = if narrow
		then math.max(140, usableW - assignW - gap)
		else math.max(160, usableW - powerW - gap - assignW - gap)

	local stripGap = if narrow then 2 else HudLayoutMath.STRIP_GAP_DEFAULT
	local stripSlotSize = HudLayoutMath.STRIP_SLOT_DEFAULT
	local collapsedW = HudLayoutMath.StripWidth(openSlots, hasLocked, stripSlotSize, stripGap)
	if collapsedW > row1MaxDrawerW then
		-- Fit within row1MaxDrawerW by reducing horizontal padding/gap first; keep slot >= 40px on extreme <=320px screens.
		local count = openSlots + (if hasLocked then 1 else 0) + 1
		stripGap = 2
		stripSlotSize = math.clamp(math.floor((row1MaxDrawerW - HudLayoutMath.STRIP_PAD * 2 - (count - 1) * stripGap) / count), 34, HudLayoutMath.STRIP_SLOT_DEFAULT)
		collapsedW = math.min(row1MaxDrawerW, HudLayoutMath.StripWidth(openSlots, hasLocked, stripSlotSize, stripGap))
	end

	local tileWidth = HudLayoutMath.STATUS_TILE_MAX
	local useCompactCard = compact
	if not useCompactCard then
		local roomForExpandedCard = row1MaxDrawerW - HudLayoutMath.DRAWER_TAB_WIDTH
		local fixed = HudLayoutMath.StatusCardWidth(0, hasLocked, 0) + openSlots * HudLayoutMath.CARD_TILE_GAP
		tileWidth = math.min(HudLayoutMath.STATUS_TILE_MAX, math.floor((roomForExpandedCard - fixed) / openSlots))
		if tileWidth < HudLayoutMath.STATUS_TILE_MIN then
			useCompactCard = true
		end
	end

	local cardHeight = HudLayoutMath.StatusCardHeight(useCompactCard)
	local rawCardWidth = if useCompactCard
		then 20 + (openSlots + (if hasLocked then 1 else 0)) * 54
		else HudLayoutMath.StatusCardWidth(openSlots, hasLocked, tileWidth)
	local maxExpandedCardW = math.max(120, row1MaxDrawerW - HudLayoutMath.DRAWER_TAB_WIDTH)
	local cardWidth = math.min(rawCardWidth, maxExpandedCardW)

	local drawerW = if expanded then cardWidth + HudLayoutMath.DRAWER_TAB_WIDTH else collapsedW
	local drawerH = if expanded then math.max(cardHeight, HudLayoutMath.STRIP_HEIGHT) else HudLayoutMath.STRIP_HEIGHT

	-- Currency bar + right-side badges:
	local currencyH = HudLayoutMath.CURRENCY_HEIGHT
	local currencyBottom = edge + drawerH + rowGap
	local currencyW: number
	local powerBottom: number
	local eventBottom: number
	local raidChipBottom: number

	if narrow then
		-- Row 2 (right): Power badge shares the row with CurrencyBar (guaranteed 8px gap).
		powerBottom = currencyBottom
		currencyW = math.max(148, math.min(HudLayoutMath.CURRENCY_WIDTH_MAX, usableW - powerW - gap))
		-- Row 3 (right): Event badge sits above Power (and above CurrencyBar).
		eventBottom = powerBottom + math.max(powerH, currencyH) + 6
		raidChipBottom = eventBottom + eventH + 6
	else
		-- Wide / landscape: Power sits at bottom-right (Row 1), Event above Power (Row 2).
		powerBottom = edge
		eventBottom = edge + powerH + rowGap
		raidChipBottom = eventBottom + eventH + rowGap
		local maxCurrencyW = usableW - eventW - gap
		currencyW = math.max(160, math.min(HudLayoutMath.CURRENCY_WIDTH_MAX, maxCurrencyW))
	end

	local currencyChipW = math.max(68, math.floor((currencyW - 8) / 2))

	-- Assign rect:
	local assignX = if assignMode == "RightDock"
		then screenX - edge - assignW
		else edge + drawerW + gap
	local drawerRect: Rect = {
		X = edge,
		Y = screenY - edge - drawerH,
		W = drawerW,
		H = drawerH,
	}
	local assignRect: Rect = {
		X = assignX,
		Y = screenY - edge - assignH,
		W = assignW,
		H = assignH,
	}
	local currencyRect: Rect = {
		X = edge,
		Y = screenY - currencyBottom - currencyH,
		W = currencyW,
		H = currencyH,
	}
	local powerRect: Rect = {
		X = screenX - edge - powerW,
		Y = screenY - powerBottom - powerH,
		W = powerW,
		H = powerH,
	}
	local eventRect: Rect = {
		X = screenX - edge - eventW,
		Y = screenY - eventBottom - eventH,
		W = eventW,
		H = eventH,
	}
	local raidChipRect: Rect? = if hasRaidChip
		then {
			X = screenX - edge - eventW,
			Y = screenY - raidChipBottom - raidChipH,
			W = eventW,
			H = raidChipH,
		}
		else nil

	-- Boost strip: beside CurrencyBar on wide screens, or stacked cleanly above CurrencyBar on narrow screens.
	local boostLeft: number
	local boostBottom: number
	if narrow or (edge + currencyW + 8 + 160 > eventRect.X - gap) then
		boostLeft = edge
		boostBottom = currencyBottom + currencyH + 6
	else
		boostLeft = edge + currencyW + 8
		boostBottom = currencyBottom + math.floor((currencyH - HudLayoutMath.BOOST_CARD_HEIGHT) / 2)
	end
	-- The boost cards stop short of the right dock column (event badge, raid chip, Squad Power) on every
	-- screen; extra rows stack upward, away from the squad drawer and Send Squad.
	local boostMaxWidth = math.max(HudLayoutMath.BOOST_CARD_MIN, math.min(eventRect.X, powerRect.X) - gap - boostLeft)

	local leftTop = edge
	local leftBottom = screenY - currencyBottom - currencyH - stackGap
	-- Short and narrow screens start the Next Goal card at the top edge (the player list starts closed
	-- on phones, so nothing needs the top zone) and keep a tighter gap under it.
	local goalTop = if narrow or short then edge else topZone
	local goalGap = if compact then math.min(zoneGap, 8) else zoneGap
	local rightTop = goalTop + (if goalHeight > 0 then goalHeight + goalGap else 0)
	local rightBottom = screenY - eventBottom - eventH - stackGap - (if hasRaidChip then raidChipH + 6 else 0)

	return {
		Compact = compact,
		Narrow = narrow,
		Short = short,
		TileWidth = tileWidth,
		StripSlotSize = stripSlotSize,
		StripGap = stripGap,
		DrawerCollapsedWidth = collapsedW,
		CardWidth = cardWidth,
		CardHeight = cardHeight,
		DrawerWidth = drawerW,
		DrawerHeight = drawerH,
		AssignWidth = assignW,
		AssignHeight = assignH,
		AssignButtonSize = assignButtonSize,
		AssignMode = assignMode,
		CurrencyWidth = currencyW,
		CurrencyChipWidth = currencyChipW,
		CurrencyHeight = currencyH,
		CurrencyBottom = currencyBottom,
		PowerWidth = powerW,
		PowerHeight = powerH,
		PowerBottom = powerBottom,
		EventWidth = eventW,
		EventHeight = eventH,
		EventBottom = eventBottom,
		RaidChipBottom = raidChipBottom,
		BoostLeft = boostLeft,
		BoostBottom = boostBottom,
		BoostMaxWidth = boostMaxWidth,
		LeftTop = leftTop,
		LeftBottom = leftBottom,
		GoalTop = goalTop,
		GoalGap = goalGap,
		RightTop = rightTop,
		RightBottom = rightBottom,
		Rects = {
			Drawer = drawerRect,
			Assign = assignRect,
			Currency = currencyRect,
			Power = powerRect,
			Event = eventRect,
			RaidChip = raidChipRect,
		},
	}
end

return HudLayoutMath
