--!strict
-- StarterPlayerScripts/UI/Hud/SquadBar.luau
-- The sent squad's bar (GDD §4.6, Squad bar): a gothic card under the travel row while a squad is assigned.
--   Collapsed: where the squad is, what it has earned (DispatchLedger), its Gold rate, the hybrid relic chip,
--   VIEW, VISIT and a toggle for the sheet.
--   Expanded sheet: the ledger since the squad was sent (totals and per hour), kills, bosses and relics banked,
--   and VISIT SQUAD / VIEW / RECALL (RECALL asks first, Kit.Confirm Soft).
--   Phones: one chip at the top; the sheet opens as a bottom sheet above the squad drawer with 44 px buttons.
-- The words and numbers come from SquadBarRules; this file only draws them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Grimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local Rules = require(Shared:WaitForChild("Util"):WaitForChild("SquadBarRules"))
local Components = require(script.Parent:WaitForChild("Components"))
local BoostStrip = require(script.Parent:WaitForChild("BoostStrip"))
local Kit = require(script.Parent.Parent:WaitForChild("Kit"))

local e = React.createElement
local Tones = Grimoire.Tones
local TEXT = Grimoire.Text

local SquadBar = {}

SquadBar.SHEET_WIDTH = 420
local BAR_HEIGHT = 48
local CHIP_HEIGHT = 36

-- Survives the bar unmounting (hidden by a window, the hub or the plot), for the "While you were away" expand.
local memory = { HiddenAt = nil :: number?, SeenTotals = nil :: { [string]: number }?, AssignmentId = nil :: number? }

local CHIP_TONES = {
	Slate = { Top = Tones.Slate.Top, Bottom = Tones.Slate.Bottom, Rail = Tones.Slate.Rail, Text = TEXT.Muted },
	Gold = { Top = Tones.Gilded.Top, Bottom = Tones.Gilded.Bottom, Rail = Tones.Gilded.Rail, Text = TEXT.Gold },
	Warn = { Top = Tones.Amber.Top, Bottom = Tones.Amber.Bottom, Rail = Color3.fromRGB(251, 191, 36), Text = Color3.fromRGB(253, 224, 71) },
}

local function label(props: { [string]: any })
	local base: { [string]: any } = {
		BackgroundTransparency = 1,
		FontFace = Components.LabelFont,
		TextColor3 = TEXT.Parchment,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 12,
	}
	for k, v in props do base[k] = v end
	return e("TextLabel", base)
end

local function hlist(padding: number, align: Enum.HorizontalAlignment?)
	return e("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, padding),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
	})
end

local function pad(x: number, y: number)
	return e("UIPadding", {
		PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x), PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y),
	})
end

-- The hybrid relic chip, with its tooltip (hover, long-press or gamepad dwell).
local function RelicChip(props: { Chip: Rules.Chip, Order: number, IconOnly: boolean? })
	local ref = React.useRef(nil)
	local tipRef = React.useRef(props.Chip.Tooltip)
	tipRef.current = props.Chip.Tooltip
	React.useEffect(function()
		local inst = ref.current
		if not inst then return nil end
		return Kit.Tooltip.Bind(inst, function() return tipRef.current end)
	end, {})
	local tone = CHIP_TONES[props.Chip.Tone]
	return Components.Panel({
		ref = ref,
		Name = "RelicChip",
		LayoutOrder = props.Order,
		Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		Top = tone.Top, Bottom = tone.Bottom, Rail = tone.Rail, Radius = 8,
		ZIndex = 11,
	}, {
		Content = e("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30), ZIndex = 12 }, {
			Layout = hlist(5),
			Pad = pad(if props.IconOnly then 4 else 8, 0),
			Icon = Components.IconAt("Satchel", 20, { LayoutOrder = 1, ZIndex = 12 }),
			Text = if props.IconOnly then nil else label({
				LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30),
				Text = props.Chip.Text, TextSize = 13, TextColor3 = tone.Text, TextTruncate = Enum.TextTruncate.None,
			}),
		}),
	})
end

local function kitButton(name: string, text: string, intent: string, width: number, height: number, order: number, onActivate: () -> ())
	return e(Kit.React.Button, {
		Name = name, Text = text, Intent = intent, LayoutOrder = order,
		Size = UDim2.fromOffset(width, height), ZIndex = 12, OnActivate = onActivate,
	})
end

export type Props = {
	SquadAssignment: number,
	Ledger: any?, -- Store.SquadLedger (a DispatchLedger snapshot)
	LedgerReceivedAt: number?, -- Store.SquadLedgerReceivedAt
	PlayerFloorId: number,
	ViewingSquad: boolean,
	Compact: boolean,
	PreferredInput: Enum.PreferredInput?,
	SatchelCapacity: number,
	Top: number, -- the bar's top edge
	SheetBottom: number, -- phones: the bottom sheet's bottom edge, from the top of the HUD root
	SheetWidth: number,
	OnToggleView: () -> (),
	OnVisit: () -> (),
	OnRecall: () -> (),
}

function SquadBar.Bar(props: Props)
	BoostStrip.useClock() -- ticks the elapsed time once a second and follows the satchel
	local now = os.clock()
	local floor = props.SquadAssignment
	local ledger = Rules.LiveLedger(props.Ledger, floor)
	local totals: { [string]: number } = if ledger then ledger.Totals else {}
	local elapsed = if ledger then Rules.Elapsed(ledger, props.LedgerReceivedAt, now) else 0
	local present = props.PlayerFloorId == floor
	local viewing = props.ViewingSquad

	-- "While you were away": the bar comes back after AWAY_SECONDS hidden, so it opens once with the difference.
	local away, setAway = React.useState(function(): string?
		if not Rules.ShouldAutoExpand(memory.HiddenAt, now) then return nil end
		local before = if ledger and memory.AssignmentId == ledger.AssignmentId then memory.SeenTotals else nil
		local line = Rules.AwayLine(before, totals)
		return if line ~= "" then line else nil
	end)
	local expanded, setExpanded = React.useState(away ~= nil)
	local latest = React.useRef({ Totals = totals, AssignmentId = ledger and ledger.AssignmentId })
	latest.current = { Totals = totals, AssignmentId = ledger and ledger.AssignmentId }
	React.useEffect(function()
		memory.HiddenAt = nil
		return function()
			memory.HiddenAt = os.clock()
			memory.SeenTotals = latest.current.Totals
			memory.AssignmentId = latest.current.AssignmentId
		end
	end, {})

	local input = props.PreferredInput or UserInputService.PreferredInput
	local keyCap = if input == Enum.PreferredInput.KeyboardAndMouse then " [V]" elseif input == Enum.PreferredInput.Gamepad then " (Up)" else ""
	local viewText = (if viewing then "EXIT" else "VIEW") .. keyCap
	local chip = Rules.RelicChip(floor, props.PlayerFloorId, BoostStrip.SatchelCount(), props.SatchelCapacity)
	local rate = Rules.GoldRate(totals, elapsed)
	local earned = if (totals.Gold or 0) > 0 or (totals.Gems or 0) > 0
		then `+{Rules.Short(totals.Gold or 0)} Gold · +{Rules.Short(totals.Gems or 0)} Gems`
		else `Sent {Rules.Duration(elapsed)} ago`
	local headline = Rules.Headline(floor, props.PlayerFloorId, viewing)

	local function toggleSheet()
		setExpanded(not expanded)
		if expanded then setAway(nil) end
	end
	local function recall()
		local ask = Rules.RecallConfirm(floor, totals)
		Kit.Confirm.Ask({ Tier = "Soft", Title = ask.Title, Body = ask.Body, ConfirmText = "Recall", SessionKey = "RECALL_SQUAD",
			OnConfirm = props.OnRecall })
	end

	local compact = props.Compact
	local buttonHeight = if compact then 44 else 36

	-- The expanded sheet: ledger table, counts, buttons.
	local sheet = nil
	local width = props.SheetWidth
	if expanded then
		local rows: { [string]: any } = {
			Layout = e("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
			Pad = pad(16, 14),
		}
		if away then
			rows.AwayHead = label({ LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 18), Text = "WHILE YOU WERE AWAY", TextColor3 = TEXT.Gold, TextSize = 14 })
			rows.AwayLine = label({ LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 18), Text = away, TextSize = 13, FontFace = Components.BodyFont })
		end
		rows.Head = e("Frame", { LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, ZIndex = 12 }, {
			Left = label({ Size = UDim2.fromScale(0.6, 1), Text = `SINCE SENT · {Rules.Duration(elapsed)}`, TextSize = 13, TextColor3 = TEXT.Muted }),
			Right = label({ Position = UDim2.fromScale(0.6, 0), Size = UDim2.fromScale(0.4, 1), Text = "PER HOUR", TextSize = 13,
				TextColor3 = TEXT.Muted, TextXAlignment = Enum.TextXAlignment.Right }),
		})
		for i, row in Rules.Rows(totals, elapsed) do
			rows["Row" .. row.Kind] = e("Frame", { LayoutOrder = 3 + i, Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, ZIndex = 12 }, {
				Name_ = label({ Size = UDim2.fromScale(0.42, 1), Text = row.Label, TextSize = 14, FontFace = Components.BodyFont }),
				Total = label({ Position = UDim2.fromScale(0.42, 0), Size = UDim2.fromScale(0.24, 1), Text = row.Total, TextSize = 14,
					FontFace = Components.NumberFont, TextColor3 = TEXT.Gold, TextXAlignment = Enum.TextXAlignment.Right }),
				Rate = label({ Position = UDim2.fromScale(0.66, 0), Size = UDim2.fromScale(0.34, 1), Text = row.PerHour, TextSize = 14,
					FontFace = Components.NumberFont, TextXAlignment = Enum.TextXAlignment.Right }),
			})
		end
		rows.Counts = label({ LayoutOrder = 20, Size = UDim2.new(1, 0, 0, 18), Text = Rules.CountsLine(totals), TextSize = 13, TextColor3 = TEXT.Muted })
		-- On phones the buttons share the sheet's width (32 px of padding, 8 px gaps) so they never spill past it.
		local count = if present then 2 else 3
		local shared = math.floor((width - 32 - 8 * (count - 1)) / count)
		rows.Buttons = e("Frame", { LayoutOrder = 21, Size = UDim2.new(1, 0, 0, buttonHeight), BackgroundTransparency = 1, ZIndex = 12 }, {
			Layout = hlist(8, Enum.HorizontalAlignment.Center),
			Visit = if present then nil else kitButton("VisitSquadButton", if compact then "VISIT" else "VISIT SQUAD", "Travel", if compact then shared else 128, buttonHeight, 1, props.OnVisit),
			View = kitButton("ViewSquadButton", viewText, "Secondary", if compact then shared else 112, buttonHeight, 2, props.OnToggleView),
			Recall = kitButton("RecallSquadButton", "RECALL", "Travel", if compact then shared else 96, buttonHeight, 3, recall),
		})
		sheet = Components.Panel({
			Name = "SquadSheet",
			AnchorPoint = if compact then Vector2.new(0.5, 1) else Vector2.new(0.5, 0),
			Position = if compact then UDim2.new(0.5, 0, 0, props.SheetBottom) else UDim2.new(0.5, 0, 0, props.Top + BAR_HEIGHT + 6),
			Size = UDim2.fromOffset(width, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Top = Tones.Deep.Top, Bottom = Tones.Deep.Bottom, Rail = Tones.Azure.Rail, Radius = 12,
			ZIndex = 11,
		}, {
			-- The padding lives on the content frame: on the panel it would also inset the panel's rail into the text.
			Content = e("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 12 }, rows),
		})
	end

	-- Collapsed: phones get one chip; wider screens the full bar.
	local bar
	if compact then
		bar = Components.Panel({
			Class = "TextButton",
			Name = "SquadBarChip",
			Text = "",
			AutoButtonColor = false,
			Selectable = true,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, props.Top),
			Size = UDim2.fromOffset(0, CHIP_HEIGHT),
			AutomaticSize = Enum.AutomaticSize.X,
			Top = Tones.Deep.Top, Bottom = Tones.Deep.Bottom, Rail = if viewing then Tones.Gold.Rail else Tones.Azure.Rail, Radius = 10,
			ZIndex = 10,
			[React.Event.Activated] = toggleSheet,
		}, {
			Content = e("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, CHIP_HEIGHT), ZIndex = 11 }, {
				Layout = hlist(6),
				Pad = pad(8, 0),
				Icon = Components.IconAt("Squad", 22, { LayoutOrder = 1, ZIndex = 12 }),
				Text = label({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, CHIP_HEIGHT), TextSize = 14,
					TextTruncate = Enum.TextTruncate.None,
					Text = if viewing then `VIEWING F{floor}` else `F{floor}` .. (if rate then ` · {rate}` else ""),
					TextColor3 = if viewing then TEXT.Gold else TEXT.Parchment }),
				Relic = e(RelicChip, { Chip = chip, Order = 3, IconOnly = true }),
				Toggle = label({ LayoutOrder = 4, Size = UDim2.fromOffset(14, CHIP_HEIGHT), Text = if expanded then "▲" else "▼", TextSize = 12,
					TextColor3 = TEXT.Muted, TextXAlignment = Enum.TextXAlignment.Center }),
			}),
		})
	else
		bar = Components.Panel({
			Name = "SquadBar",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, props.Top),
			Size = UDim2.fromOffset(0, BAR_HEIGHT),
			AutomaticSize = Enum.AutomaticSize.X,
			Top = Tones.Deep.Top, Bottom = Tones.Deep.Bottom, Rail = if viewing then Tones.Gold.Rail else Tones.Azure.Rail, Radius = 12,
			ZIndex = 10,
		}, {
			Content = e("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, BAR_HEIGHT), ZIndex = 11 }, {
				Layout = hlist(10),
				Pad = pad(12, 0),
				Icon = Components.IconAt("Squad", 24, { LayoutOrder = 1, ZIndex = 12 }),
				Text = e("Frame", { LayoutOrder = 2, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 36), ZIndex = 12 }, {
					Layout = e("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }),
					Headline = label({ LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 18), Text = headline,
						TextColor3 = if viewing then TEXT.Gold else TEXT.Parchment, TextTruncate = Enum.TextTruncate.None }),
					Earned = label({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 16), Text = earned, TextSize = 13,
						FontFace = Components.BodyFont, TextColor3 = TEXT.Muted, TextTruncate = Enum.TextTruncate.None }),
				}),
				Rate = if rate then Components.Panel({
					Name = "GoldRateChip", LayoutOrder = 3, Size = UDim2.fromOffset(0, 30), AutomaticSize = Enum.AutomaticSize.X,
					Top = Tones.Bronze.Top, Bottom = Tones.Bronze.Bottom, Rail = Tones.Bronze.Rail, Radius = 8, ZIndex = 11,
				}, {
					Content = e("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30), ZIndex = 12 }, {
						Layout = hlist(4),
						Pad = pad(8, 0),
						Icon = Components.IconAt("Gold", 18, { LayoutOrder = 1, ZIndex = 12 }),
						Text = label({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30), Text = rate, TextSize = 14,
							FontFace = Components.NumberFont, TextColor3 = TEXT.Gold, TextTruncate = Enum.TextTruncate.None }),
					}),
				}) else nil,
				Relic = e(RelicChip, { Chip = chip, Order = 4 }),
				View = kitButton("ViewSquadToggle", viewText, "Secondary", if keyCap ~= "" then 104 else 80, 34, 5, props.OnToggleView),
				Visit = if present then nil else kitButton("VisitSquadToggle", "VISIT", "Travel", 76, 34, 6, props.OnVisit),
				Expand = kitButton("SquadSheetToggle", if expanded then "▲" else "▼", "Secondary", 40, 34, 7, toggleSheet),
			}),
		})
	end

	return e("Frame", { Name = "SquadBarRoot", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 10 }, {
		Bar = bar,
		Sheet = sheet,
	})
end

return SquadBar
