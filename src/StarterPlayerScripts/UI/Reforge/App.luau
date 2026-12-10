--!strict
-- StarterPlayerScripts/UI/Reforge/App.luau
-- The Runesmith's Anvil window (Weapon Reforge, GDD §7.6), drawn with React in the Forge's style.
--
--   ┌ header: icon · title · Gold · Odds & Effects · close ──────────────────────────────┐
--   │ filter chips (All / Equipped / Spare / No enchant)  │ selected weapon                 │
--   │ grid of weapon cards (3D weapon, stars, rarity,     │ CURRENT ⟶ NEW ROLL comparison   │
--   │ enchantment strip, the hero holding it)             │ holder · pity · auto · odds     │
--   │                                                     │ cost hint + actions (pinned)    │
--   └─────────────────────────────────────────────────────┴────────────────────────────────┘
--
-- The layout is fluid between MIN and MAX design sizes and ModalFit scales it to the screen, so phones
-- get a compact window (two card columns) instead of a shrunken desktop one. The window only renders and
-- asks: ReforgeController sends every action to the server, which repeats every rule.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"):WaitForChild("ReforgeConfig"))
local Catalog = require(Shared.Config:WaitForChild("ArtifactCatalog"))
local Balance = require(Shared.Config:WaitForChild("StatBalance"))
local Rules = require(Shared:WaitForChild("Util"):WaitForChild("ReforgeRules"))
local View = require(Shared.Util:WaitForChild("ReforgeView"))

local UI = script.Parent.Parent
local ModalFit = require(UI:WaitForChild("ModalFit"))
local WindowScale = require(UI:WaitForChild("WindowScale"))
local UIFeel = require(UI:WaitForChild("UIFeel"))
local Icons = require(UI:WaitForChild("Hud"):WaitForChild("Icons"))
local Kit = require(UI:WaitForChild("Kit"))
local C = require(UI:WaitForChild("ForgeWorkbench"):WaitForChild("Components"))
local T = require(UI.ForgeWorkbench:WaitForChild("Tokens"))
local WeaponCard = require(script.Parent:WaitForChild("WeaponCard"))

local e = React.createElement

local MIN_SIZE = Vector2.new(760, 440)
local MAX_SIZE = Vector2.new(1080, 640)
local HEADER = 62
local GAP = 10
local CARD_TARGET = 150
local FOOTER = 116
-- The Runesmith's header bar: arcane violet, the colour of the anvil's rune rings.
local DOMAIN = { Top = Color3.fromRGB(139, 92, 246), Bottom = Color3.fromRGB(64, 30, 136), Rail = Color3.fromRGB(233, 213, 255) }
local STAGE_DARK = Color3.fromRGB(16, 25, 40)

export type Props = {
	Profile: any,
	Version: number, -- bumps on every profile change, so the window re-renders
	Screen: Vector2, -- the ScreenGui's safe-area size
	Busy: boolean, -- a request is in flight
	AutoUUID: string?, -- the weapon Auto-Reforge is rolling, when it runs
	OwnsPass: boolean,
	PassLive: boolean, -- the Auto-Roll GamePass is on sale
	PassPrice: number,
	RollSequence: number, -- bumps when a new roll lands, for the reveal
	InitialSelection: string?,
	OnSelection: (uuid: string?) -> (),
	OnRoll: (uuid: string) -> (),
	OnChoose: (uuid: string, keepNew: boolean) -> (),
	OnAutoStart: (uuid: string) -> (),
	OnAutoStop: () -> (),
	OnAutoConfig: (payload: { MinGrade: number?, Enchantment: string? }) -> (),
	OnBuyPass: () -> (),
	OnClose: () -> (),
	BindBack: (handler: (() -> boolean)?) -> (),
}

local function designSize(available: Vector2): Vector2
	return Vector2.new(math.clamp(available.X, MIN_SIZE.X, MAX_SIZE.X), math.clamp(available.Y, MIN_SIZE.Y, MAX_SIZE.Y))
end

local function caption(text: string, order: number?, props: { [string]: any }?)
	local result: { [string]: any } = {
		Text = text, TextSize = 13, FontFace = T.Theme.Fonts.Number, TextColor3 = T.Muted, TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = order,
	}
	for key, value in props or {} do result[key] = value end
	return e(C.Text, result)
end

-- A rounded inset panel in the detail column.
local function block(name: string, order: number, height: number, children: { [string]: any })
	local all = table.clone(children)
	all.Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) })
	all.Fill = e("UIGradient", { Rotation = 90, Color = ColorSequence.new(Kit.Tokens.Surface.Inset.Top, Kit.Tokens.Surface.Inset.Bottom) })
	all.Rail = e("UIStroke", { Color = Kit.Tokens.Surface.Inset.Rail, Thickness = 1, Transparency = 0.45 })
	all.Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) })
	return e("Frame", { Name = name, LayoutOrder = order, Size = UDim2.new(1, 0, 0, height), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, all)
end

--------------------------------------------------------------------------------------------------------
-- Detail pieces
--------------------------------------------------------------------------------------------------------

-- One side of the comparison: the grade, the enchantment and what it does, framed in the grade colour.
local function EnchantBox(props: { Label: string, Enchantment: any, Empty: string, EmptyGlyph: string?, Ref: any?, Name: string, Position: UDim2, Size: UDim2, Highlight: boolean? })
	local color = View.GradeColor(props.Enchantment)
	local has = color ~= nil
	return e("Frame", {
		ref = props.Ref, Name = props.Name, Position = props.Position, Size = props.Size,
		BackgroundColor3 = if color then color:Lerp(STAGE_DARK, 0.7) else T.Theme.Tones.Deep.Bottom, BorderSizePixel = 0, ZIndex = 2,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
		Edge = e("UIStroke", { Color = color or T.Theme.Tones.Slate.Rail, Thickness = if props.Highlight then 2.6 else 1.6, Transparency = if has then 0 else 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }),
		Label = caption(props.Label, nil, { TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 3 }),
		Grade = if has then e(C.Text, {
			Name = "Grade", Text = string.upper(View.GradeName(props.Enchantment) or ""), TextSize = 14, FontFace = T.Theme.Fonts.Number, TextColor3 = color,
			TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = false, Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 18), ZIndex = 3,
		}) else nil,
		EnchantName = if has then e(C.Text, {
			Name = "EnchantName", Text = View.EnchantName(props.Enchantment) or "", TextSize = 20, TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = false, Position = UDim2.fromOffset(0, 38), Size = UDim2.new(1, 0, 0, 24), ZIndex = 3,
		}) else nil,
		Effect = if has then e(C.Text, {
			Name = "Effect", Text = View.Effect(props.Enchantment) or "", TextSize = 13, TextColor3 = T.Text, TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 1, -62), ZIndex = 3,
		}) else nil,
		Glyph = if not has and props.EmptyGlyph then e(C.Text, {
			Name = "Glyph", Text = props.EmptyGlyph, TextSize = 30, TextColor3 = T.Muted, TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 36), ZIndex = 3,
		}) else nil,
		EmptyText = if not has then e(C.Text, {
			Name = "EmptyText", Text = props.Empty, TextSize = 13, TextColor3 = T.Muted, TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(0, if props.EmptyGlyph then 56 else 22), Size = UDim2.new(1, 0, 1, if props.EmptyGlyph then -56 else -22), ZIndex = 3,
		}) else nil,
	})
end

local function PityMeter(props: { Pity: any, Rolls: any, Order: number })
	local info = View.Pity(props.Pity)
	local tone = if info.Ready then Kit.Tokens.BarTone.Jade else Kit.Tokens.BarTone.Gold
	local rolls = if type(props.Rolls) == "number" then props.Rolls else 0
	return block("PityMeter", props.Order, 62, {
		Label = e(C.Text, {
			Name = "PityLabel", Text = info.Label, TextSize = 14, TextColor3 = if info.Ready then T.Good else T.Text, TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, -96, 0, 20),
		}),
		Lifetime = e(C.Text, {
			Name = "LifetimeRolls", Text = string.format("%s rolls", Balance.Format(rolls)), TextSize = 12, TextColor3 = T.Muted, TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 92, 0, 20),
		}),
		Track = e("Frame", {
			Name = "PityTrack", Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 12), BackgroundColor3 = T.Theme.Ink, BorderSizePixel = 0,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
			Fill = e("Frame", {
				Name = "PityFill", Size = UDim2.fromScale(math.max(info.Fraction, if info.Count > 0 then 0.04 else 0), 1),
				BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Visible = info.Count > 0,
			}, {
				Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
				Gradient = e("UIGradient", { Color = ColorSequence.new(tone.Top, tone.Bottom), Rotation = 90 }),
			}),
		}),
	})
end

local function OddsStrip(props: { Order: number })
	local chips: { [string]: any } = {
		Grid = e("UIGridLayout", { CellSize = UDim2.new(1 / 3, -4, 0, 24), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	}
	for _, row in View.Odds() do
		chips["Grade" .. row.Grade] = e("Frame", {
			Name = "Odds_" .. row.Name, LayoutOrder = row.Grade, BackgroundColor3 = row.Color:Lerp(STAGE_DARK, 0.75), BorderSizePixel = 0,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 6) }),
			Edge = e("UIStroke", { Color = row.Color, Thickness = 1, Transparency = 0.3 }),
			Name = e(C.Text, {
				Text = row.Name, TextSize = 12, TextColor3 = row.Color, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.fromOffset(6, 0), Size = UDim2.new(1, -46, 1, 0),
			}),
			Chance = e(C.Text, {
				Text = row.Percent .. "%", TextSize = 12, FontFace = T.Theme.Fonts.Number, TextColor3 = T.Text, TextWrapped = false,
				TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 0), Size = UDim2.new(0, 40, 1, 0),
			}),
		})
	end
	return block("OddsStrip", props.Order, 100, {
		Caption = caption("ODDS PER ROLL · one of 4 enchantments, evenly"),
		Chips = e("Frame", { Name = "Chips", Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 1, -24), BackgroundTransparency = 1 }, chips),
	})
end

-- The full table behind the header's "Odds & Effects" button: every grade's chance and each enchantment's value.
local function OddsDialog(props: { OnClose: () -> (), Width: number, Height: number })
	local panelRef = React.useRef(nil)
	React.useEffect(function()
		local previous = GuiService.SelectedObject
		if panelRef.current and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then GuiService:Select(panelRef.current) end
		return function()
			if previous and previous.Parent then GuiService.SelectedObject = previous end
		end
	end, {})
	local width = math.min(600, props.Width - 40)
	local height = math.min(420, props.Height - 40)
	local columns = { "GRADE", "CHANCE" }
	for _, id in Config.EnchantmentOrder do table.insert(columns, string.upper(Config.Enchantments[id].Name)) end
	local share = 1 / #columns
	local function row(order: number, cells: { { Text: string, Color: Color3? } }, header: boolean)
		local children: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		for i, cell in cells do
			children["Cell" .. i] = e(C.Text, {
				LayoutOrder = i, Text = cell.Text, TextSize = if header then 12 else 15, FontFace = if header then T.Theme.Fonts.Number else T.Theme.Fonts.Body,
				TextColor3 = cell.Color or (if header then T.Muted else T.Text), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = if i == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center, Size = UDim2.new(share, 0, 1, 0),
			})
		end
		return e("Frame", {
			Name = if header then "HeaderRow" else "Row" .. order, LayoutOrder = order, Size = UDim2.new(1, 0, 0, if header then 22 else 28),
			BackgroundColor3 = T.Theme.Tones.Deep.Top, BackgroundTransparency = if header or order % 2 == 0 then 1 else 0.4, BorderSizePixel = 0,
		}, children)
	end
	local rows: { [string]: any } = {
		Layout = e("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }),
	}
	local headerCells = {}
	for _, label in columns do table.insert(headerCells, { Text = label }) end
	rows.Header = row(0, headerCells, true)
	for _, odds in View.Odds() do
		local cells = { { Text = odds.Name, Color = odds.Color }, { Text = odds.Percent .. "%" } }
		for _, id in Config.EnchantmentOrder do
			table.insert(cells, { Text = string.format("+%d%%", Config.Enchantments[id].Values[odds.Grade]) })
		end
		rows["Grade" .. odds.Grade] = row(odds.Grade, cells, false)
	end
	local effects = {}
	for _, id in Config.EnchantmentOrder do
		local def = Config.Enchantments[id]
		table.insert(effects, def.Name .. ": " .. string.gsub(string.format(def.Summary, 0), "^%+0%% ", ""))
	end
	local notes = string.format("%s.\nPity: after %d rolls in a row below %s, the next roll is %s or better (counted across all weapons).\nCost per roll grows with the weapon's rarity and stars. Rolling never changes rarity or stars.",
		table.concat(effects, " · "), Config.PityRolls - 1, Config.Grades[Config.PityGrade].Name, Config.Grades[Config.PityGrade].Name)

	return e("Frame", { Name = "OddsDialogLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 100 }, {
		Shade = e("TextButton", {
			Name = "Shade", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(), BackgroundTransparency = 0.35, Text = "",
			AutoButtonColor = false, Selectable = false, ZIndex = 1, [React.Event.Activated] = props.OnClose,
		}),
		Panel = e("Frame", {
			ref = panelRef, Name = "OddsDialog", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(width, height), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 2, SelectionGroup = true,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 14) }),
			Fill = e("UIGradient", { Rotation = 90, Color = ColorSequence.new(Kit.Tokens.Surface.Window.Top, Kit.Tokens.Surface.Inset.Bottom) }),
			Ink = e("UIStroke", { Color = T.Theme.Ink, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
			Title = e(C.Text, { Text = "ODDS & EFFECTS", TextSize = 22, TextColor3 = T.Gold, Position = UDim2.fromOffset(18, 12), Size = UDim2.new(1, -90, 0, 30) }),
			Close = e(C.Button, {
				Name = "CloseOddsButton", Text = "", Icon = "Close", Accent = T.Bad, Position = UDim2.new(1, -52, 0, 8), Size = UDim2.fromOffset(44, 44),
				OnActivate = props.OnClose,
			}),
			Table = e("Frame", { Name = "OddsTable", Position = UDim2.fromOffset(18, 56), Size = UDim2.new(1, -36, 0, 22 + 6 * 30), BackgroundTransparency = 1 }, rows),
			Notes = e(C.Text, {
				Name = "OddsNotes", Text = notes, TextSize = 13, TextColor3 = T.Muted, TextYAlignment = Enum.TextYAlignment.Top,
				Position = UDim2.fromOffset(18, 56 + 22 + 6 * 30 + 12), Size = UDim2.new(1, -36, 1, -(56 + 22 + 6 * 30 + 24)),
			}),
		}),
	})
end

--------------------------------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------------------------------

local function App(props: Props)
	local profile = props.Profile
	local artifacts: { [string]: any } = if type(profile) == "table" and type(profile.Artifacts) == "table" then profile.Artifacts else {}
	local state: any = if type(profile) == "table" and type(profile.Reforge) == "table" then profile.Reforge else {}
	local gold = if type(profile) == "table" and type(profile.Currencies) == "table" and Balance.Finite(profile.Currencies.Gold) then profile.Currencies.Gold else 0

	local filter, setFilter = React.useState("ALL" :: View.Filter)
	local selected, setSelected = React.useState(function()
		return View.PickSelection(profile, View.Entries(profile, "ALL"), props.InitialSelection)
	end)
	local dialog, setDialog = React.useState(nil :: string?)
	local gridView, setGridView = React.useState({ Top = 0, Height = 400 })
	local rootRef = React.useRef(nil)
	local headerRef = React.useRef(nil)
	local gridRef = React.useRef(nil)
	local detailRef = React.useRef(nil)
	local rollBoxRef = React.useRef(nil)
	local footerRef = React.useRef(nil)
	local backRef = React.useRef(function(): boolean return false end)

	local entries = View.Entries(profile, filter)
	local counts = View.Counts(profile)
	local pending = View.Pending(profile)
	local autoUUID = props.AutoUUID
	local autoRunning = autoUUID ~= nil
	local locked = props.Busy or autoRunning

	-- Always a valid selection: the Auto-Reforge weapon while it runs; else the player's pick while it is
	-- still owned and shown (the waiting roll's weapon stays shown even when the filter hides its card);
	-- else the waiting roll, else the first card.
	local function isShown(uuid: string?): boolean
		if not uuid or type(artifacts[uuid]) ~= "table" then return false end
		if pending and pending.UUID == uuid then return true end
		for _, entry in entries do
			if entry.UUID == uuid then return true end
		end
		return false
	end
	local current: string? = if autoUUID and type(artifacts[autoUUID]) == "table" then autoUUID
		elseif isShown(selected) then selected
		else View.PickSelection(profile, entries, nil)
	React.useEffect(function()
		if current ~= selected then setSelected(current) end
		props.OnSelection(current)
	end, { current or "" })

	local artifact = if current then artifacts[current] else nil
	local mine = pending ~= nil and pending.UUID == current
	local otherPending = pending ~= nil and not mine and type(artifacts[pending.UUID]) == "table"
	local rollBlock = View.RollBlock(profile, current)
	local cost = if artifact then Rules.Cost(artifact) else 0
	local cleanGrade, cleanEnchant = Rules.SanitizeAutoFilter(state.AutoMinGrade, state.AutoEnchantment)
	local minGrade = cleanGrade or Config.DefaultAutoMinGrade
	local targetEnchant = cleanEnchant or Config.DefaultAutoEnchantment

	-- Layout (design pixels; ModalFit scales the whole window).
	local windowPosition, windowScale, design = ModalFit.Calculate(props.Screen, 0, MAX_SIZE.X, MAX_SIZE.Y, { MaxScale = 1.15, DesignSize = designSize })
	local width, height = design.X, design.Y
	local bodyWidth, bodyHeight = width - 24, height - HEADER - 18
	local rightWidth = math.clamp(math.floor(width * 0.4), 320, 420)
	local leftWidth = bodyWidth - rightWidth - 12
	local gridWidth = leftWidth - 16 - 12 - 6 -- panel padding, grid padding, scroll bar
	local columns = math.max(1, math.floor((gridWidth + GAP) / (CARD_TARGET + GAP)))
	local cellWidth = math.floor((gridWidth - GAP * (columns - 1)) / columns)
	local cellHeight = WeaponCard.Height(cellWidth)
	local chipWidth = (leftWidth - 16 - 18) / #View.Filters

	--------------------------------------------------------------------------------------------------
	-- Actions (the server repeats every check)
	--------------------------------------------------------------------------------------------------
	local function deny(message: string?)
		if footerRef.current then UIFeel.Deny(footerRef.current) else UIFeel.Sfx("Error") end
		if message then Kit.Notify.Push("warn", message) end
	end

	-- Keep Old, Roll Again and Auto-Roll throw the waiting roll away; a better Epic-or-better roll asks first.
	local function guardDiscard(title: string, confirmText: string, run: () -> ())
		if mine and pending and artifact and View.DiscardNeedsConfirm(artifact.Enchantment, pending.Enchantment) then
			Kit.Confirm.Ask({
				Tier = "Hard",
				Title = title,
				Body = string.format("The waiting roll is lost for good. %s keeps %s.", tostring(artifact.DisplayName or "The weapon"),
					if Rules.IsEnchantment(artifact.Enchantment) then Rules.Describe(artifact.Enchantment) else "no enchantment"),
				Items = { Rules.Describe(pending.Enchantment) },
				ConfirmText = confirmText,
				ConfirmIntent = "Danger",
				OnConfirm = run,
			})
		else
			run()
		end
	end

	local function roll()
		if not current or locked then return end
		if rollBlock then deny(rollBlock) return end
		local uuid = current
		local grade = if pending then View.GradeName(pending.Enchantment) else nil
		guardDiscard(string.format("Roll again and lose the %s roll?", grade or "new"), "Roll again", function() props.OnRoll(uuid) end)
	end

	local function keepNew()
		if not current or not mine or not pending or not artifact or locked then return end
		local uuid = current
		local old = artifact.Enchantment
		if Rules.IsEnchantment(old) and old.Grade >= Config.PityGrade and View.Compare(old, pending.Enchantment) == "DOWNGRADE" then
			Kit.Confirm.Ask({
				Tier = "Hard",
				Title = string.format("Replace the %s enchantment?", View.GradeName(old) or ""),
				Body = string.format("%s gets %s instead.", tostring(artifact.DisplayName or "The weapon"), Rules.Describe(pending.Enchantment)),
				Items = { Rules.Describe(old) },
				ConfirmText = "Replace",
				ConfirmIntent = "Danger",
				OnConfirm = function() props.OnChoose(uuid, true) end,
			})
			return
		end
		props.OnChoose(uuid, true)
	end

	local function keepOld()
		if not current or not mine or not pending or locked then return end
		local uuid = current
		guardDiscard(string.format("Discard the %s roll?", View.GradeName(pending.Enchantment) or "new"), "Discard roll", function() props.OnChoose(uuid, false) end)
	end

	local function auto()
		if props.Busy then return end
		if autoRunning then props.OnAutoStop() return end
		if not props.OwnsPass then
			if props.PassLive then props.OnBuyPass() else deny("Reforge Auto-Roll is coming soon.") end
			return
		end
		if not current then return end
		if rollBlock then deny(rollBlock) return end
		if mine and pending and Rules.MatchesAutoTarget(pending.Enchantment, minGrade, targetEnchant) then
			deny("Already on target|Keep or discard this roll first")
			return
		end
		local uuid = current
		guardDiscard(string.format("Auto-roll and lose the %s roll?", if pending then View.GradeName(pending.Enchantment) or "new" else "new"), "Start auto-roll", function()
			props.OnAutoStart(uuid)
		end)
	end

	local function cycleGrade()
		if locked or not props.OwnsPass then return end
		props.OnAutoConfig({ MinGrade = if minGrade >= #Config.Grades then 1 else minGrade + 1 })
	end

	local function cycleEnchant()
		if locked or not props.OwnsPass then return end
		local cycle = View.AutoEnchantCycle
		local index = table.find(cycle, targetEnchant) or 1
		props.OnAutoConfig({ Enchantment = cycle[(index % #cycle) + 1] })
	end

	local function goToPending()
		if not pending or locked then return end
		UIFeel.Sfx("Click")
		setFilter("ALL")
		setSelected(pending.UUID)
	end

	--------------------------------------------------------------------------------------------------
	-- Effects
	--------------------------------------------------------------------------------------------------
	backRef.current = function(): boolean
		if dialog then
			setDialog(nil)
			return true
		end
		return false
	end
	React.useEffect(function()
		props.BindBack(function(): boolean return backRef.current() end)
		if rootRef.current then T.Theme.Frame(rootRef.current, { Class = "Window", Tone = "Violet", ZIndex = 2 }) end
		if headerRef.current then Kit.Tokens.Paint(headerRef.current, DOMAIN, 12, 0, 0.35) end
		if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad and gridRef.current then GuiService:Select(gridRef.current) end
		return function()
			props.BindBack(nil)
			local focus = GuiService.SelectedObject
			if focus and rootRef.current and focus:IsDescendantOf(rootRef.current) then GuiService.SelectedObject = nil end
		end
	end, {})

	-- The reveal: the NEW ROLL box pops, and an Epic-or-better roll bursts and plays the success sound.
	React.useEffect(function()
		if props.RollSequence == 0 then return end
		local box = rollBoxRef.current
		local waiting = View.Pending(props.Profile)
		if not box or not waiting then return end
		local big = waiting.Enchantment.Grade >= Config.PityGrade
		UIFeel.Pop(box, if big then 0.22 else 0.1)
		UIFeel.Sfx(if big then "UpgradeSuccess" else "StarTick")
		if big then
			UIFeel.Burst(box, UDim2.fromScale(0.5, 0.5), Config.Grades[waiting.Enchantment.Grade].Color, 14, box.ZIndex + 2, 140)
		end
	end, { props.RollSequence })

	-- Scroll a newly selected card into view (for "Go to" and the opening selection).
	React.useEffect(function()
		local grid = gridRef.current
		if not grid or not current then return end
		for index, entry in entries do
			if entry.UUID == current then
				local row = math.floor((index - 1) / columns)
				local top = 6 + row * (cellHeight + GAP)
				-- The grid's height in design pixels (its AbsoluteWindowSize is still 0 on the first frame).
				local view = bodyHeight - 62
				local y = grid.CanvasPosition.Y
				if top < y then
					grid.CanvasPosition = Vector2.new(0, math.max(0, top - 6))
				elseif top + cellHeight > y + view then
					grid.CanvasPosition = Vector2.new(0, top + cellHeight - view + 10)
				end
				break
			end
		end
	end, { current or "", filter, columns })

	--------------------------------------------------------------------------------------------------
	-- Left: filters and the card grid
	--------------------------------------------------------------------------------------------------
	local chips: { [string]: any } = {
		Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalFlex = Enum.UIFlexAlignment.Fill, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	}
	for index, id in View.Filters do
		local label = View.FilterLabels[id]
		chips[id] = e(C.Chip, {
			Name = "FilterChip_" .. id, Order = index, Selected = filter == id,
			Text = if chipWidth >= 108 then string.format("%s %d", label, counts[id] or 0) else label,
			OnActivate = function() setFilter(id) end,
		})
	end

	local rowStride = cellHeight + GAP
	local firstRow = math.floor(gridView.Top / rowStride)
	local visibleRows = math.max(1, math.ceil(gridView.Height / rowStride))
	local cards: { [string]: any } = {
		Layout = e("UIGridLayout", {
			CellSize = UDim2.fromOffset(cellWidth, cellHeight), CellPadding = UDim2.fromOffset(GAP, GAP), SortOrder = Enum.SortOrder.LayoutOrder,
		}),
		Pad = e("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 10) }),
	}
	for index, entry in entries do
		local row = math.floor((index - 1) / columns)
		cards[entry.UUID] = e(WeaponCard.Card, {
			Entry = entry, Order = index, Width = cellWidth,
			Selected = entry.UUID == current, Auto = entry.UUID == autoUUID, Locked = locked,
			ShowPreview = row >= firstRow - 1 and row <= firstRow + visibleRows,
			OnSelect = function(uuid: string) setSelected(uuid) end,
		})
	end
	local function observe(grid: ScrollingFrame)
		-- AbsoluteWindowSize is in screen pixels; the rows are in design pixels.
		local scale = math.max(windowScale, 0.01)
		local top, viewHeight = grid.CanvasPosition.Y, grid.AbsoluteWindowSize.Y / scale
		setGridView(function(previous)
			if math.floor(previous.Top / rowStride) == math.floor(top / rowStride) and math.abs(previous.Height - viewHeight) < 1 then return previous end
			return { Top = top, Height = viewHeight }
		end)
	end
	local emptyText = if counts.ALL == 0 then "No weapons yet.\nBuy one from a pedestal at the Open Forge, then bring it here to enchant it."
		else "No weapons match this filter."

	local left = e("Frame", {
		Name = "WeaponsPanel", Size = UDim2.fromOffset(leftWidth, bodyHeight), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
		Fill = e("UIGradient", { Rotation = 90, Color = ColorSequence.new(Kit.Tokens.Surface.Panel.Top, Kit.Tokens.Surface.Panel.Bottom) }),
		Rail = e("UIStroke", { Color = Kit.Tokens.Surface.Panel.Rail, Thickness = 1.4, Transparency = 0.35 }),
		Filters = e("Frame", { Name = "Filters", Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 0, 40), BackgroundTransparency = 1, SelectionGroup = true }, chips),
		Grid = e("ScrollingFrame", {
			ref = gridRef, Name = "WeaponGrid", Position = UDim2.fromOffset(8, 54), Size = UDim2.new(1, -16, 1, -62),
			BackgroundTransparency = 1, BorderSizePixel = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 6, ScrollBarImageColor3 = T.Gold,
			ClipsDescendants = true, SelectionGroup = true,
			[React.Change.CanvasPosition] = observe,
			[React.Change.AbsoluteWindowSize] = observe,
		}, cards),
		Empty = if #entries == 0 then e(C.Text, {
			Name = "EmptyGrid", Text = emptyText, TextSize = 16, TextColor3 = T.Muted, TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(24, 80), Size = UDim2.new(1, -48, 0, 80),
		}) else nil,
	})

	--------------------------------------------------------------------------------------------------
	-- Right: the selected weapon
	--------------------------------------------------------------------------------------------------
	local detailChildren: { [string]: any } = {
		Layout = e("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
		Pad = e("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 4) }),
	}
	local owner = if current then View.Owner(profile, current) else nil
	local slot = View.SquadSlot(owner)
	if artifact then
		local rarity = Catalog.GetRarityInfo(artifact.Rarity or 1)
		local power = Catalog.CalculateEffectiveStats(artifact.Star or 1, artifact.Rarity or 1, nil, artifact.TemplateId)
		detailChildren.Identity = e("Frame", { Name = "Identity", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 80), BackgroundTransparency = 1 }, {
			Stage = e(WeaponCard.Stage, { Artifact = artifact, Size = UDim2.fromOffset(80, 80) }),
			Name = e(C.Text, {
				Name = "SelectedName", Text = tostring(artifact.DisplayName or "Weapon"), TextSize = 20, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.fromOffset(92, 0), Size = UDim2.new(1, -92, 0, 26),
			}),
			Rarity = e(C.Text, {
				Name = "SelectedRarity", Text = string.format("%s · %s · %s", rarity.Name, WeaponCard.TypeLabel(artifact.Type), string.rep("★", math.clamp(artifact.Star or 1, 1, 7))),
				TextSize = 14, TextColor3 = rarity.Color, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.fromOffset(92, 27), Size = UDim2.new(1, -92, 0, 20),
			}),
			Power = e(C.PowerBadge, { Value = power, Position = UDim2.fromOffset(92, 54) }),
		})
		detailChildren.Holder = block("Holder", 3, 64, {
			Caption = caption(if owner then "EQUIPPED BY" else "NOT EQUIPPED"),
			Row = if owner then e(WeaponCard.OwnerRow, { Owner = owner, Slot = slot, Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 30) })
				else e(C.Text, {
					Name = "SpareHint", Text = "Enchantments work while a hero holds the weapon.", TextSize = 14, TextColor3 = T.Muted,
					Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 26),
				}),
		})

		local verdict = if mine and pending then View.Compare(artifact.Enchantment, pending.Enchantment) else nil
		local verdictColor = if verdict == "UPGRADE" then T.Good elseif verdict == "DOWNGRADE" then T.Bad else T.Muted
		local newEmpty = if otherPending then "Resolve your other roll first" elseif autoRunning then "Rolling…" else "Roll to reveal"
		detailChildren.Compare = block("Compare", 2, 140, {
			Caption = caption("ENCHANTMENT", nil, { Size = UDim2.new(0.5, 0, 0, 18) }),
			Verdict = if verdict then e(C.Text, {
				Name = "Verdict", Text = (if verdict == "UPGRADE" then "▲ " elseif verdict == "DOWNGRADE" then "▼ " else "= ") .. View.VerdictLabels[verdict],
				TextSize = 13, FontFace = T.Theme.Fonts.Number, TextColor3 = verdictColor, TextWrapped = false, TextXAlignment = Enum.TextXAlignment.Right,
				AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.5, 0, 0, 18),
			}) else nil,
			Current = e(EnchantBox, {
				Name = "CurrentEnchant", Label = "CURRENT", Enchantment = artifact.Enchantment, Empty = "No enchantment yet",
				Position = UDim2.fromOffset(0, 24), Size = UDim2.new(0.5, -14, 1, -24),
			}),
			Arrow = e(C.Text, {
				Name = "Arrow", Text = "›", TextSize = 28, TextColor3 = if mine then T.Gold else T.Muted, TextXAlignment = Enum.TextXAlignment.Center,
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 12), Size = UDim2.fromOffset(24, 32),
			}),
			New = e(EnchantBox, {
				Ref = rollBoxRef, Name = "NewRoll", Label = "NEW ROLL", Enchantment = if mine and pending then pending.Enchantment else nil,
				Empty = newEmpty, EmptyGlyph = "?", Highlight = mine,
				Position = UDim2.new(0.5, 14, 0, 24), Size = UDim2.new(0.5, -14, 1, -24),
			}),
		})
		detailChildren.Pity = e(PityMeter, { Pity = state.Pity, Rolls = state.Rolls, Order = 4 })
		if props.OwnsPass then
			local gradeInfo = Config.Grades[minGrade]
			detailChildren.AutoTarget = block("AutoTarget", 5, 82, {
				Caption = caption("AUTO-ROLL STOPS AT"),
				Grade = e(C.Button, {
					Name = "AutoGradeButton", Text = gradeInfo.Name .. (if minGrade < #Config.Grades then "+" else ""), Accent = gradeInfo.Color,
					Disabled = locked, Tooltip = "Tap to change the lowest grade that stops Auto-Roll",
					Position = UDim2.fromOffset(0, 22), Size = UDim2.new(0.5, -4, 0, 40), OnActivate = cycleGrade,
				}),
				Enchant = e(C.Button, {
					Name = "AutoEnchantButton", Text = if targetEnchant == "ANY" then "Any enchant" else Config.Enchantments[targetEnchant].Name,
					Disabled = locked, Tooltip = "Tap to change which enchantment stops Auto-Roll",
					Position = UDim2.new(0.5, 4, 0, 22), Size = UDim2.new(0.5, -4, 0, 40), OnActivate = cycleEnchant,
				}),
			})
		end
		detailChildren.Odds = e(OddsStrip, { Order = 6 })
	else
		detailChildren.Empty = e(C.Text, {
			Name = "EmptyDetail", LayoutOrder = 1, Text = "Pick a weapon to see its enchantment.", TextSize = 16, TextColor3 = T.Muted,
			TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 80),
		})
		detailChildren.Odds = e(OddsStrip, { Order = 2 })
	end

	-- Footer: what a roll costs (or why it can't happen) and the actions, pinned under the scrolling detail.
	local passText = if props.PassLive then string.format("Auto · %d", props.PassPrice) else "Auto · soon"
	local autoButton = function(size: UDim2, position: UDim2, full: boolean)
		if autoRunning then
			return e(C.Button, { Name = "AutoRollButton", Text = "Stop auto-roll", Intent = "Danger", Disabled = props.Busy, Size = size, Position = position, OnActivate = auto })
		elseif props.OwnsPass then
			return e(C.Button, {
				Name = "AutoRollButton", Text = "Auto-roll", Intent = "Confirm", Size = size, Position = position, OnActivate = auto,
				Disabled = props.Busy or otherPending or rollBlock ~= nil,
				Tooltip = "Rolls every " .. Config.AutoRollInterval .. " s until a roll meets your target",
			})
		end
		return e(C.Button, {
			Name = "AutoRollButton", Text = if full then (if props.PassLive then string.format("Unlock Auto-Roll · %d", props.PassPrice) else "Auto-Roll · coming soon") else passText,
			Icon = if props.PassLive then "Robux" else nil, Intent = if props.PassLive then "Secondary" else nil,
			Disabled = props.Busy or not props.PassLive, Size = size, Position = position, OnActivate = auto,
			Tooltip = "GamePass: rolls for you until a roll meets your target",
		})
	end
	local hint: string, hintColor: Color3
	if not artifact then
		hint, hintColor = "", T.Muted
	elseif autoRunning then
		hint, hintColor = "Auto-rolling until " .. View.AutoTargetText(minGrade, targetEnchant) .. " · stops if you leave the anvil", T.Good
	elseif rollBlock then
		hint, hintColor = rollBlock, if otherPending then T.Gold else T.Bad
	elseif mine then
		hint, hintColor = string.format("Keep one · rolling again costs %s Gold", Balance.Format(cost)), T.Gold
	else
		hint, hintColor = string.format("%s Gold per roll · you have %s", Balance.Format(cost), Balance.Format(gold)), T.Gold
	end
	local half, halfRight = UDim2.new(0.5, -4, 1, 0), UDim2.new(0.5, 4, 0, 0)
	local full = UDim2.fromScale(1, 1)
	local rowA: any, rowB: any = nil, nil
	if artifact then
		if autoRunning then
			rowA = e("Frame", { Name = "AutoStatus", Size = full, BackgroundColor3 = Kit.Tokens.Intent.Confirm.Bottom, BackgroundTransparency = 0.55, BorderSizePixel = 0 }, {
				Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
				Label = e(C.Text, { Text = "Auto-rolling " .. tostring(artifact.DisplayName or "weapon") .. "…", TextSize = 16, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, TextWrapped = false, Size = full }),
			})
			rowB = autoButton(full, UDim2.new(), true)
		elseif mine then
			rowA = e("Frame", { Name = "Choices", Size = full, BackgroundTransparency = 1 }, {
				KeepNew = e(C.Button, { Name = "KeepNewButton", Text = "Keep new", Intent = "Confirm", Disabled = props.Busy, Size = half, OnActivate = keepNew }),
				KeepOld = e(C.Button, { Name = "KeepOldButton", Text = "Keep old", Disabled = props.Busy, Size = half, Position = halfRight, OnActivate = keepOld }),
			})
			rowB = e("Frame", { Name = "Rerolls", Size = full, BackgroundTransparency = 1 }, {
				Roll = e(C.Button, { Name = "RollButton", Text = "Roll again", Icon = "Gold", Intent = "Primary", Disabled = props.Busy or rollBlock ~= nil, Size = half, OnActivate = roll }),
				Auto = autoButton(half, halfRight, false),
			})
		elseif otherPending and pending then
			local other = artifacts[pending.UUID]
			rowA = e(C.Button, {
				Name = "GoToPendingButton", Text = "Go to " .. tostring(other and other.DisplayName or "waiting roll"), Intent = "Travel",
				Disabled = props.Busy, Size = full, OnActivate = goToPending,
			})
			rowB = autoButton(full, UDim2.new(), true)
		else
			rowA = e(C.Button, {
				Name = "RollButton", Text = "Roll · " .. Balance.Format(cost), Icon = "Gold", Intent = "Primary",
				Disabled = props.Busy or rollBlock ~= nil, Size = full, OnActivate = roll,
			})
			rowB = autoButton(full, UDim2.new(), true)
		end
	end
	local right = e("Frame", {
		Name = "DetailPanel", Position = UDim2.fromOffset(leftWidth + 12, 0), Size = UDim2.fromOffset(rightWidth, bodyHeight),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
		Fill = e("UIGradient", { Rotation = 90, Color = ColorSequence.new(Kit.Tokens.Surface.Panel.Top, Kit.Tokens.Surface.Panel.Bottom) }),
		Rail = e("UIStroke", { Color = Kit.Tokens.Surface.Panel.Rail, Thickness = 1.4, Transparency = 0.35 }),
		Detail = e("ScrollingFrame", {
			ref = detailRef, Name = "Detail", Position = UDim2.fromOffset(10, 10), Size = UDim2.new(1, -12, 1, -(20 + (if artifact then FOOTER else 0))),
			BackgroundTransparency = 1, BorderSizePixel = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 5, ScrollBarImageColor3 = T.Gold, ClipsDescendants = true,
		}, detailChildren),
		Footer = if artifact then e("Frame", {
			ref = footerRef, Name = "Actions", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -10), Size = UDim2.new(1, -20, 0, FOOTER - 6),
			BackgroundTransparency = 1, SelectionGroup = true,
		}, {
			Hint = e(C.Text, {
				Name = "ActionHint", Text = hint, TextSize = 13, TextColor3 = hintColor, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 18),
			}),
			RowA = e("Frame", { Name = "RowA", Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1 }, { Content = rowA }),
			RowB = e("Frame", { Name = "RowB", Position = UDim2.fromOffset(0, 68), Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1 }, { Content = rowB }),
		}) else nil,
	})

	--------------------------------------------------------------------------------------------------
	-- Window
	--------------------------------------------------------------------------------------------------
	return e("Frame", {
		ref = rootRef, Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = windowPosition,
		Size = UDim2.fromOffset(width, height), BackgroundColor3 = T.Background, BorderSizePixel = 0, ZIndex = 2,
		Active = true, -- swallows clicks so they don't reach the world behind the window
		SelectionGroup = true,
		SelectionBehaviorUp = Enum.SelectionBehavior.Stop, SelectionBehaviorDown = Enum.SelectionBehavior.Stop,
		SelectionBehaviorLeft = Enum.SelectionBehavior.Stop, SelectionBehaviorRight = Enum.SelectionBehavior.Stop,
	}, {
		Scale = e(WindowScale, { Scale = windowScale, Window = "Reforge" }),
		HeaderBar = e("Frame", { ref = headerRef, Name = "HeaderBar", Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, HEADER - 6), ZIndex = 0 }),
		HeaderIcon = e("Frame", { Name = "HeaderIcon", Position = UDim2.fromOffset(18, 11), Size = UDim2.fromOffset(40, 40), BackgroundTransparency = 1 }, {
			Art = e(Icons.Icon, { Name = "Hammer", Size = 40 }),
		}),
		Title = e(C.Text, {
			Name = "Title", Text = "RUNESMITH'S ANVIL", TextSize = 24, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(66, 8), Size = UDim2.new(1, -66 - 372, 0, 28),
		}),
		Subtitle = e(C.Text, {
			Name = "Subtitle", Text = "Weapon Reforge · roll an enchantment, keep the new one or the old", TextSize = 13, TextColor3 = Color3.fromRGB(233, 213, 255),
			TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(66, 36), Size = UDim2.new(1, -66 - 372, 0, 18),
		}),
		Gold = e(C.Currency, { Icon = "Gold", Text = Balance.Format(gold), Position = UDim2.new(1, -362, 0, 14) }),
		Odds = e(C.Button, {
			Name = "OddsButton", Text = "Odds & Effects", Selected = dialog == "ODDS", Size = UDim2.fromOffset(142, 40), Position = UDim2.new(1, -204, 0, 11),
			OnActivate = function() setDialog(if dialog == "ODDS" then nil else "ODDS") end,
		}),
		Close = e(C.Button, {
			Name = "CloseButton", Text = "", Icon = "Close", Accent = T.Bad, Position = UDim2.new(1, -54, 0, 9), Size = UDim2.fromOffset(44, 44),
			OnActivate = props.OnClose, FocusOrder = -100,
		}),
		Body = e("Frame", { Name = "Body", Position = UDim2.fromOffset(12, HEADER + 6), Size = UDim2.fromOffset(bodyWidth, bodyHeight), BackgroundTransparency = 1 }, {
			Left = left,
			Right = right,
		}),
		Dialog = if dialog == "ODDS" then e(OddsDialog, { OnClose = function() setDialog(nil) end, Width = width, Height = height }) else nil,
	})
end

return App
