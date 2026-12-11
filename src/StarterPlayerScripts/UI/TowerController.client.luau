--!strict
-- StarterPlayerScripts/UI/TowerController.client.luau
-- Authoritative Infinite Tower Travel & Hub Floor Selector Modal.
-- Designed to match the 50-Floor 10-Biome Gothic Modal specification.

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Http = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local floors = require(RS.Shared.Config.TowerFloorConfig)
local TowerRequestPolicy = require(RS.Shared.Util.TowerRequestPolicy)
local mobs = require(RS.Shared.Config.MobCatalog)
local RaidConfig = require(RS.Shared.Config.RaidConfig) -- the raid arena is its own location, never "Floor N"
local GothicBoxStyle = require(RS.Shared.Util.GothicBoxStyle)
local ModalFit = require(script.Parent:WaitForChild("ModalFit"))
local GildedGrimoire = require(RS.Shared.Util.GildedGrimoire)
local GrimoireIcons = require(RS.Shared.Util.GrimoireIcons)
local UIAssets = require(script.Parent:WaitForChild("UIAssets"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))
local Kit = require(script.Parent:WaitForChild("Kit"))
local StatBalance = require(RS.Shared.Config.StatBalance)
local SquadBarRules = require(RS.Shared.Util.SquadBarRules)
local StatFormulas = require(RS.Shared.Util.StatFormulas)
local remotes = RS:WaitForChild("Remotes"):WaitForChild("TowerRemotes")
local Store = require(script.Parent:WaitForChild("Hud"):WaitForChild("Store"))
local WindowManager = require(script.Parent:WaitForChild("WindowManager"))
local SquadCommandCamera = require(script.Parent:WaitForChild("SquadCommandCamera"))
local SettingsGraphicsEngine = require(script.Parent:WaitForChild("Settings"):WaitForChild("SettingsGraphicsEngine"))

local selfState: any = nil
local context: any = nil
local pending: any = nil
local PENDING_TIMEOUT = 45 -- seconds; longer than the server's own build + ready limits
local pendingActionName: string? = nil
local guidedSendRequest: string? = nil
local lastFeedback: string? = nil
local selected = 1
local activeBiomeIndex = 1
local presence: any = nil
local lastSelectorOpenTime = 0
local selectorMode: "TRAVEL" | "ASSIGN" = "TRAVEL"
local setViewSquad: (boolean) -> () -- forward declaration
local render: () -> ()
-- Declared up here because openSelector (above the camera section) reads it; declared lower down it was a
-- nil global there, so opening the selector never left the bird's-eye squad view.
local isViewingSquad = false

-- Visual Palette
local C = {
	ObsidianDark = Color3.fromRGB(11, 16, 24),
	ObsidianMid = Color3.fromRGB(16, 25, 40),
	ObsidianSheen = Color3.fromRGB(22, 32, 48),
	BorderNormal = Color3.fromRGB(51, 65, 85),
	BorderSelected = Color3.fromRGB(229, 196, 112),
	BorderVisiting = Color3.fromRGB(74, 222, 128),
	BorderSquad = Color3.fromRGB(56, 189, 248),
	TextWhite = Color3.fromRGB(238, 244, 251),
	TextMuted = Color3.fromRGB(148, 163, 184),
	TextDim = Color3.fromRGB(100, 116, 139),
	GreenAccent = Color3.fromRGB(74, 222, 128),
	GoldAccent = Color3.fromRGB(229, 196, 112),
}

-- Biome Environmental Atmospheric Color Themes
local BIOME_PALETTES = {
	[1] = { Top = Color3.fromRGB(38, 70, 50), Bot = Color3.fromRGB(16, 28, 22), Accent = Color3.fromRGB(60, 115, 82) },    -- Verdant Ruins
	[2] = { Top = Color3.fromRGB(58, 36, 78), Bot = Color3.fromRGB(22, 16, 36), Accent = Color3.fromRGB(85, 55, 120) },   -- Fungal Hollow
	[3] = { Top = Color3.fromRGB(78, 54, 34), Bot = Color3.fromRGB(30, 20, 14), Accent = Color3.fromRGB(120, 85, 52) },  -- Ashen Dunes
	[4] = { Top = Color3.fromRGB(32, 64, 92), Bot = Color3.fromRGB(16, 30, 44), Accent = Color3.fromRGB(56, 110, 155) },  -- Frozen Citadel
	[5] = { Top = Color3.fromRGB(84, 32, 32), Bot = Color3.fromRGB(32, 14, 14), Accent = Color3.fromRGB(135, 48, 48) },   -- Infernal Foundry
	[6] = { Top = Color3.fromRGB(52, 32, 88), Bot = Color3.fromRGB(22, 14, 40), Accent = Color3.fromRGB(92, 54, 142) },   -- Thunder Highlands
	[7] = { Top = Color3.fromRGB(68, 28, 74), Bot = Color3.fromRGB(28, 12, 32), Accent = Color3.fromRGB(110, 42, 120) },  -- Corrupted Grove
	[8] = { Top = Color3.fromRGB(24, 62, 82), Bot = Color3.fromRGB(12, 26, 36), Accent = Color3.fromRGB(42, 98, 128) },   -- Sunken Sanctuary
	[9] = { Top = Color3.fromRGB(58, 40, 94), Bot = Color3.fromRGB(24, 16, 42), Accent = Color3.fromRGB(105, 68, 160) },  -- Astral Archives
	[10] = { Top = Color3.fromRGB(78, 22, 38), Bot = Color3.fromRGB(30, 10, 16), Accent = Color3.fromRGB(130, 35, 62) },   -- Abyssal Throne
}

local function new<T>(className: string, props: { [string]: any }, parent: Instance?): T
	local inst = Instance.new(className)
	for k, v in pairs(props) do
		if k ~= "Parent" then
			(inst :: any)[k] = v
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst :: any
end

-- People previews: overlapping avatar headshots of the Masters on a floor (or anywhere in a biome), read from
-- the server's presence push. Shows up to `maxHeads` faces, then a "+N" chip.
type PeopleStack = { Root: Frame, Heads: { ImageLabel }, More: TextLabel, Size: number, Overlap: number }

local function createPeopleStack(parent: GuiObject, headSize: number, maxHeads: number, zIndex: number): PeopleStack
	local overlap = math.floor(headSize * 0.3)
	local holder = new("Frame", {
		Name = "PeoplePreview",
		Size = UDim2.fromOffset(headSize, headSize),
		BackgroundTransparency = 1,
		Active = false,
		Visible = false,
		ZIndex = zIndex,
	}, parent) :: Frame
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, -overlap),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, holder)
	local heads: { ImageLabel } = {}
	for i = 1, maxHeads do
		local head = new("ImageLabel", {
			Name = "Head" .. i,
			LayoutOrder = i,
			Size = UDim2.fromOffset(headSize, headSize),
			BackgroundColor3 = C.ObsidianMid,
			Image = "",
			Visible = false,
			Active = false,
			ZIndex = zIndex + i,
		}, holder) :: ImageLabel
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, head)
		new("UIStroke", { Color = C.GoldAccent, Thickness = 1.5 }, head)
		heads[i] = head
	end
	local more = new("TextLabel", {
		Name = "More",
		LayoutOrder = maxHeads + 1,
		Size = UDim2.fromOffset(headSize, headSize),
		BackgroundColor3 = C.ObsidianDark,
		Text = "",
		TextColor3 = C.TextWhite,
		Font = Enum.Font.GothamBold,
		TextSize = math.floor(headSize * 0.45),
		Visible = false,
		Active = false,
		ZIndex = zIndex + maxHeads + 1,
	}, holder) :: TextLabel
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, more)
	new("UIStroke", { Color = C.GoldAccent, Thickness = 1.5 }, more)
	return { Root = holder, Heads = heads, More = more, Size = headSize, Overlap = overlap }
end

local function setPeopleStack(stack: PeopleStack, people: { any })
	local count = #people
	local shown = math.min(count, #stack.Heads)
	for i, head in ipairs(stack.Heads) do
		local who = people[i]
		if i <= shown and who then
			local image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48", math.max(1, who.UserId))
			if head.Image ~= image then head.Image = image end
			head.Visible = true
		else
			head.Visible = false
		end
	end
	local extra = count - shown
	stack.More.Visible = extra > 0
	stack.More.Text = "+" .. extra
	local items = shown + (if extra > 0 then 1 else 0)
	stack.Root.Size = UDim2.fromOffset(math.max(1, items * stack.Size - math.max(0, items - 1) * stack.Overlap), stack.Size)
	stack.Root.Visible = count > 0
end

-- ScreenGui Setup
local gui = new("ScreenGui", {
	Name = "TowerTravel",
	ResetOnSpawn = false,
	DisplayOrder = 40,
}, player:WaitForChild("PlayerGui"))

-- Dim Scrim Backdrop
local scrim = new("TextButton", {
	Name = "TowerScrim",
	Text = "",
	AutoButtonColor = false,
	BackgroundColor3 = Color3.fromRGB(6, 10, 16),
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	Visible = false,
	ZIndex = 38,
}, gui)

-- Main Modal Window Container (TextButton at ZIndex 40 > scrim 38 so empty clicks never reach the scrim)
local panel = new("TextButton", {
	Name = "FloorSelector",
	Text = "",
	AutoButtonColor = false,
	Selectable = false,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(830, 560),
	BackgroundColor3 = C.ObsidianDark,
	Active = true,
	Visible = false,
	ZIndex = 40,
}, gui)
panel:SetAttribute("NoFeel", true)
GothicBoxStyle.Apply(panel, { Style = "Window" })

-- Gilded Grimoire: every label in the selector uses the theme fonts.
GildedGrimoire.Watch(panel)

local scale = new("UIScale", { Scale = 1.0 }, panel)

-- Fit the selector inside the safe area (below the top bar, clear of the bottom edge).
ModalFit.Bind(panel, scale, 830, 560, { MaxScale = 1.25, FillWidth = true })

local titleIcon: Frame? = nil
local function updateTitleIcon(iconName: string)
	if titleIcon then titleIcon:Destroy() end
	titleIcon = GrimoireIcons.Create(iconName, 46, panel, 42)
	titleIcon.Position = UDim2.fromOffset(20, 12)
end

local function closeSelector()
	panel.Visible = false
	scrim.Visible = false
	selectorMode = "TRAVEL"
	updateTitleIcon("Tower")
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(false)
	end
	if _G.UpdateBottomTabHighlights then
		_G.UpdateBottomTabHighlights()
	end
end
GothicBoxStyle.CreateCloseButton(panel, closeSelector)

scrim.Activated:Connect(function()
	if os.clock() - lastSelectorOpenTime < 0.25 then return end
	closeSelector()
end)

_G.CloseTowerSelector = closeSelector
_G.IsTowerSelectorOpen = function(): boolean
	return panel.Visible
end

-- Title & Subtitle Header
updateTitleIcon("Tower")
local titleLabel = new("TextLabel", {
	Name = "Title",
	Position = UDim2.fromOffset(74, 14),
	Size = UDim2.fromOffset(560, 30),
	BackgroundTransparency = 1,
	Text = "INFINITE TOWER · 50 FLOORS",
	TextColor3 = C.TextWhite,
	Font = Enum.Font.GothamBlack,
	TextSize = 24,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 42,
}, panel)
new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), GildedGrimoire.Text.Gold) }, titleLabel)

local subtitleLabel = new("TextLabel", {
	Name = "Subtitle",
	Position = UDim2.fromOffset(74, 44),
	Size = UDim2.fromOffset(500, 18),
	BackgroundTransparency = 1,
	Text = "Choose a floor to visit or station your squad",
	TextColor3 = C.TextMuted,
	Font = Enum.Font.Gotham,
	TextSize = 13,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 42,
}, panel)

-- Body Layout Area (Left Column = Biome List, Right Column = Floors & Telemetry)
local body = new("Frame", {
	Name = "Body",
	Position = UDim2.fromOffset(26, 72),
	Size = UDim2.new(1, -52, 1, -90),
	BackgroundTransparency = 1,
	ZIndex = 41,
}, panel)

-- ============================================================================
-- LEFT COLUMN: 10 BIOME CARDS SCROLLING FRAME
-- ============================================================================
local BIOME_COUNT = #mobs.Biomes
local BIOME_CARD_HEIGHT = 92
local BIOME_CARD_PADDING = 8
local BIOME_SCROLL_VIEW_HEIGHT = 470
local BIOME_CANVAS_HEIGHT = BIOME_COUNT * BIOME_CARD_HEIGHT + (BIOME_COUNT - 1) * BIOME_CARD_PADDING

local biomeScroll = new("ScrollingFrame", {
	Name = "BiomeScroll",
	Position = UDim2.fromScale(0, 0),
	Size = UDim2.new(0.36, -14, 1, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = Color3.fromRGB(240, 196, 110),
	CanvasSize = UDim2.new(0, 0, 0, BIOME_CANVAS_HEIGHT),
	ZIndex = 42,
}, body)

-- Subtle Vertical Divider between Left & Right Columns
local columnDivider = new("Frame", {
	Name = "ColumnDivider",
	Position = UDim2.new(0.36, 0, 0, 6),
	Size = UDim2.new(0, 2, 1, -12),
	BackgroundColor3 = Color3.fromRGB(51, 65, 85),
	BorderSizePixel = 0,
	ZIndex = 42,
}, body)
new("UICorner", { CornerRadius = UDim.new(0, 1) }, columnDivider)

local biomeListLayout = new("UIListLayout", {
	Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, biomeScroll)

local biomeCards: { [number]: { Root: TextButton, Stroke: UIStroke, Label: TextLabel, PillStroke: UIStroke, Banner: ImageLabel?, Vignette: Frame?, People: PeopleStack } } = {}

-- ============================================================================
-- RIGHT COLUMN: ACTIVE BIOME FLOOR SELECTION & TELEMETRY
-- ============================================================================
local rightPane = new("Frame", {
	Name = "RightPane",
	Position = UDim2.new(0.36, 14, 0, 0),
	Size = UDim2.new(0.64, -14, 1, 0),
	BackgroundTransparency = 1,
	ZIndex = 42,
}, body)

-- 1. Floor Button Row (Top)
local floorRow = new("Frame", {
	Name = "FloorRow",
	Position = UDim2.fromScale(0, 0),
	Size = UDim2.new(1, 0, 0, 68),
	BackgroundTransparency = 1,
	ZIndex = 43,
}, rightPane)

local floorRowLayout = new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	Padding = UDim.new(0, 10),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, floorRow)

local activeFloorButtons: { [number]: { Root: TextButton, Stroke: UIStroke, Corners: { Frame }, Number: TextLabel, Tag: TextLabel, Lock: Frame, People: PeopleStack, FloorId: number } } = {}

-- 2. Floor Details Card (Middle)
local detailsCard = new("Frame", {
	Name = "FloorDetailsCard",
	Position = UDim2.fromOffset(0, 80),
	Size = UDim2.new(1, 0, 0, 176),
	BorderSizePixel = 0,
	ClipsDescendants = true,
	ZIndex = 43,
}, rightPane)
GildedGrimoire.Frame(detailsCard, { Class = "Panel", Tone = "Deep", ZIndex = 44 })

-- Atmospheric Biome Banner Backdrop for Floor Details
local detailBanner = new("ImageLabel", {
	Name = "DetailBannerArt",
	Size = UDim2.fromScale(1, 1),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	BackgroundTransparency = 1,
	ScaleType = Enum.ScaleType.Crop,
	Image = UIAssets.GetBiomeBanner(1),
	ImageTransparency = 0.65,
	Active = false,
	ZIndex = 44,
}, detailsCard)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, detailBanner)

local detailBannerScrim = new("Frame", {
	Name = "DetailBannerScrim",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.fromRGB(11, 16, 24),
	BackgroundTransparency = 0.42,
	BorderSizePixel = 0,
	Active = false,
	ZIndex = 44,
}, detailsCard)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, detailBannerScrim)
new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(9, 14, 23)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(16, 25, 40)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(9, 14, 23)),
	}),
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.15),
		NumberSequenceKeypoint.new(0.55, 0.48),
		NumberSequenceKeypoint.new(1.0, 0.2),
	}),
	Rotation = 85,
}, detailBannerScrim)

-- Details Content Labels
local detailHeader = new("TextLabel", {
	Name = "DetailHeader",
	Position = UDim2.fromOffset(18, 16),
	Size = UDim2.new(1, -36, 0, 22),
	BackgroundTransparency = 1,
	Text = "Floor 1 · Overgrown Threshold (Verdant Ruins)",
	TextColor3 = GildedGrimoire.Text.Gold,
	Font = Enum.Font.GothamBlack,
	TextSize = 20,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 45,
}, detailsCard)

local detailScaling = new("TextLabel", {
	Name = "DetailScaling",
	Position = UDim2.fromOffset(18, 48),
	Size = UDim2.new(1, -36, 0, 20),
	BackgroundTransparency = 1,
	RichText = true,
	Text = "Suggested Power",
	TextColor3 = Color3.fromRGB(238, 244, 251),
	Font = Enum.Font.Gotham,
	TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 45,
}, detailsCard)

local detailRoster = new("TextLabel", {
	Name = "DetailRoster",
	Position = UDim2.fromOffset(18, 80),
	Size = UDim2.new(1, -36, 0, 40),
	BackgroundTransparency = 1,
	RichText = true,
	Text = "Roster: Moss Crawler ×5, Ruin Guardian ×5, Vinebound Elite ×1",
	TextColor3 = Color3.fromRGB(203, 213, 225),
	Font = Enum.Font.Gotham,
	TextSize = 16,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 45,
}, detailsCard)

local detailVisitors = new("TextLabel", {
	Name = "DetailVisitors",
	Position = UDim2.fromOffset(18, 130),
	Size = UDim2.new(1, -36, 0, 20),
	BackgroundTransparency = 1,
	Text = "Visitors: 0 · Stationed Squads: none",
	TextColor3 = Color3.fromRGB(148, 163, 184),
	Font = Enum.Font.Gotham,
	TextSize = 15,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 45,
}, detailsCard)

-- 3. Action Buttons Row (Bottom)
local actionRow = new("Frame", {
	Name = "ActionRow",
	Position = UDim2.fromOffset(0, 274),
	Size = UDim2.new(1, 0, 0, 44),
	BackgroundTransparency = 1,
	ZIndex = 43,
}, rightPane)

local actionLayout = new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 10),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, actionRow)

-- 4. Status Footer
local statusFooter = new("TextLabel", {
	Name = "StatusFooter",
	Position = UDim2.fromOffset(2, 332),
	Size = UDim2.new(1, -4, 0, 40),
	BackgroundTransparency = 1,
	Text = "You: Hub · Squad: Following Master\nHub travel complete",
	TextColor3 = Color3.fromRGB(148, 163, 184),
	Font = Enum.Font.Gotham,
	TextSize = 14,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 43,
}, rightPane)

-- ============================================================================
-- HELPER: CREATE ORNATE ACTION BUTTON WITH CORNER & SIDE DIAMONDS
-- ============================================================================
local function createOrnateButton(parent: Instance, text: string, order: number, isPrimary: boolean?, onClick: () -> ()): TextButton
	local btn = new("TextButton", {
		Name = text:gsub("[^%w]", "") .. "Btn",
		LayoutOrder = order,
		Size = UDim2.new(0.333, -7, 1, 0),
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = text,
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBlack,
		TextSize = 15,
		ZIndex = 44,
	}, parent)
	GothicBoxStyle.Apply(btn, { Style = if isPrimary then "Button" else "ButtonSecondary" })
	btn.TextStrokeColor3 = GildedGrimoire.Ink
	btn.TextStrokeTransparency = 0.15
	btn.Activated:Connect(onClick)
	return btn
end

-- ============================================================================
-- HELPER: CREATE ORNATE SQUARE FLOOR BUTTON (1, 2, 3, 4, 5◆)
-- ============================================================================
local function createFloorTile(indexInRow: number): any
	local btn = new("TextButton", {
		Name = "FloorSlot_" .. indexInRow,
		LayoutOrder = indexInRow,
		Size = UDim2.fromOffset(78, 68),
		BackgroundColor3 = Color3.fromRGB(11, 16, 24),
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 44,
	}, floorRow)

	GildedGrimoire.Frame(btn, { Class = "Slot", Tone = "Deep", Rail = C.BorderNormal, ZIndex = 45 })
	-- The inner rail shows the tile state (selected, here, squad, boss); the ink outline stays black.
	local stroke = GildedGrimoire.StateStroke(btn) :: UIStroke
	stroke.Transparency = 0

	-- 4 Corner Diamonds
	local cornerCoords = {
		UDim2.fromScale(0, 0),
		UDim2.fromScale(1, 0),
		UDim2.fromScale(0, 1),
		UDim2.fromScale(1, 1),
	}
	local cornerDiamonds: { Frame } = {}
	for _, pos in ipairs(cornerCoords) do
		local d = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = pos,
			Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = C.BorderNormal,
			BorderSizePixel = 0,
			Rotation = 45,
			Active = false,
			ZIndex = 47,
		}, btn)
		new("UIStroke", { Color = GildedGrimoire.Ink, Thickness = 1.5 }, d)
		table.insert(cornerDiamonds, d)
	end

	local numLabel = new("TextLabel", {
		Name = "Num",
		Position = UDim2.fromOffset(0, 6),
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		Text = tostring(indexInRow),
		TextColor3 = C.TextMuted,
		TextSize = 28,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Active = false,
		ZIndex = 46,
	}, btn)
	numLabel:SetAttribute("Grimoire", true)
	GildedGrimoire.StyleText(numLabel, "Number")
	local tagLabel = new("TextLabel", {
		Name = "Tag",
		Position = UDim2.new(0, 4, 1, -24),
		Size = UDim2.new(1, -8, 0, 16),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = C.TextMuted,
		TextScaled = true,
		Active = false,
		ZIndex = 46,
	}, btn)
	tagLabel:SetAttribute("Grimoire", true)
	GildedGrimoire.StyleText(tagLabel, "Title")
	local lockIcon = GrimoireIcons.Create("Lock", 22, btn, 47)
	lockIcon.AnchorPoint = Vector2.new(1, 0)
	lockIcon.Position = UDim2.new(1, 4, 0, -6)
	lockIcon.Visible = false
	-- Faces of the Masters on this floor straddle the tile's top edge, left of the lock.
	local people = createPeopleStack(btn, 20, 3, 48)
	people.Root.AnchorPoint = Vector2.new(0, 0.5)
	people.Root.Position = UDim2.fromOffset(-3, 0)

	local slotData: any
	slotData = {
		Root = btn,
		Stroke = stroke,
		Corners = cornerDiamonds,
		Number = numLabel,
		Tag = tagLabel,
		Lock = lockIcon,
		People = people,
		FloorId = indexInRow,
	}

	btn.Activated:Connect(function()
		if slotData.FloorId and slotData.FloorId > 0 then
			selected = slotData.FloorId
			render()
		end
	end)

	btn.MouseEnter:Connect(function()
		if UserInputService.PreferredInput == Enum.PreferredInput.Touch then return end
		if selected ~= slotData.FloorId then
			stroke.Thickness = 2.4
		end
	end)
	btn.MouseLeave:Connect(function()
		if selected ~= slotData.FloorId then
			render()
		end
	end)

	return slotData
end

-- Create the 5 permanent floor slots
for i = 1, 5 do
	activeFloorButtons[i] = createFloorTile(i)
end

-- ============================================================================
-- HELPER: BUILD 10 BIOME CARDS
-- ============================================================================
for biomeIdx, biome in ipairs(mobs.Biomes) do
	local firstF = (biomeIdx - 1) * 5 + 1
	local lastF = biomeIdx * 5
	local pal = BIOME_PALETTES[biomeIdx] or BIOME_PALETTES[1]

	local card = new("TextButton", {
		Name = "BiomeCard_" .. biomeIdx,
		LayoutOrder = biomeIdx,
		Size = UDim2.new(1, -6, 0, 92),
		BackgroundColor3 = pal.Bot,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = "",
		ClipsDescendants = true,
		ZIndex = 43,
	}, biomeScroll)

	new("UICorner", { CornerRadius = UDim.new(0, 10) }, card)

	-- Atmospheric Environmental Landscape Gradient
	new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, pal.Top),
			ColorSequenceKeypoint.new(0.45, pal.Accent),
			ColorSequenceKeypoint.new(1.0, pal.Bot),
		}),
		Rotation = 75,
	}, card)

	-- Biome Banner Art
	local bannerAsset = UIAssets.GetBiomeBanner(biome.Id)
	local bannerImage: ImageLabel? = nil
	if bannerAsset and bannerAsset ~= "" then
		bannerImage = new("ImageLabel", {
			Name = "BannerArt",
			Size = UDim2.fromScale(1, 1),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			Image = bannerAsset,
			ScaleType = Enum.ScaleType.Crop,
			Active = false,
			ZIndex = 44,
		}, card)
		new("UICorner", { CornerRadius = UDim.new(0, 10) }, bannerImage)
	else
		-- Atmospheric horizon silhouette layer fallback
		local horizon = new("Frame", {
			Name = "HorizonArt",
			Position = UDim2.new(0, 0, 0.12, 0),
			Size = UDim2.new(1, 0, 0.68, 0),
			BackgroundTransparency = 0.55,
			BackgroundColor3 = Color3.fromRGB(6, 10, 16),
			BorderSizePixel = 0,
			Active = false,
			ZIndex = 44,
		}, card)
		new("UICorner", { CornerRadius = UDim.new(0, 4) }, horizon)
	end

	-- Vignette overlay
	local vignette = new("Frame", {
		Name = "Vignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(9, 14, 23),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 45,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, vignette)
	new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(0, 0, 0)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.3),
			NumberSequenceKeypoint.new(0.5, 0.55),
			NumberSequenceKeypoint.new(1.0, 0.15),
		}),
		Rotation = 90,
	}, vignette)

	-- Gilded Grimoire: ink outline; the inset rail is the selection stroke.
	new("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = GildedGrimoire.Ink,
		Thickness = 2.5,
		LineJoinMode = Enum.LineJoinMode.Round,
	}, card)
	local cardRail = GildedGrimoire.Rail(card, C.BorderNormal, 10, 46)
	local cardStroke = cardRail:FindFirstChildOfClass("UIStroke") :: UIStroke
	cardStroke.Transparency = 0

	-- Inner Artwork Border Frame
	local innerArtFrame = new("Frame", {
		Name = "ArtFrame",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 45,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, innerArtFrame)
	new("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Color3.fromRGB(51, 65, 85),
		Thickness = 1,
		Transparency = 0.4,
	}, innerArtFrame)

	-- Bottom Label Pill (e.g. BIOME 1 · VERDANT RUINS (FLOORS 1–5))
	local pill = new("Frame", {
		Name = "TitlePill",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -5),
		Size = UDim2.new(1, -14, 0, 24),
		BackgroundColor3 = Color3.fromRGB(9, 14, 23),
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 46,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, pill)

	local pillStroke = new("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Color3.fromRGB(51, 65, 85),
		Thickness = 1,
	}, pill)

	local pillText = new("TextLabel", {
		Name = "PillText",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = string.format("BIOME %d · %s (FLOORS %d–%d)", biomeIdx, string.upper(biome.DisplayName), firstF, lastF),
		TextColor3 = C.TextMuted,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 47,
	}, pill)

	-- Faces of the Masters anywhere in this biome's five floors, top-right of the banner.
	local people = createPeopleStack(card, 24, 4, 48)
	people.Root.AnchorPoint = Vector2.new(1, 0)
	people.Root.Position = UDim2.new(1, -8, 0, 7)

	card.Activated:Connect(function()
		activeBiomeIndex = biomeIdx
		selected = (biomeIdx - 1) * 5 + 1
		render()
	end)

	card.MouseEnter:Connect(function()
		if UserInputService.PreferredInput == Enum.PreferredInput.Touch then return end
		if activeBiomeIndex ~= biomeIdx then
			cardStroke.Thickness = 1.4
			if bannerImage then
				bannerImage.ImageColor3 = Color3.new(1, 1, 1)
				bannerImage.ImageTransparency = 0.05
			end
		end
	end)
	card.MouseLeave:Connect(function()
		if activeBiomeIndex ~= biomeIdx then
			render()
		end
	end)

	biomeCards[biomeIdx] = {
		Root = card,
		Stroke = cardStroke,
		Label = pillText,
		PillStroke = pillStroke,
		Banner = bannerImage,
		Vignette = vignette,
		People = people,
	}
end

-- ============================================================================
-- ACTION BUTTON HANDLERS
-- ============================================================================
-- 1234 -> "1.2K", 3400000 -> "3.4M" (power numbers grow very large on high floors).
local function abbreviate(n: number): string
	for _, unit in { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } } do
		if n >= unit[1] then
			return (string.gsub(string.format("%.1f%s", n / unit[1], unit[2]), "%.0(%a)$", "%1"))
		end
	end
	return tostring(math.round(n))
end

local function request(action: string, id: number?, recallSquad: boolean?)
	if not selfState or pending then return end
	local r = {
		ContractVersion = 1,
		RequestId = Http:GenerateGUID(false),
		Action = action,
		FloorId = id,
		RecallSquad = recallSquad,
		CharacterGeneration = selfState.CharacterGeneration,
		ExpectedLocationRevision = selfState.LocationRevision,
		ExpectedSquadRevision = selfState.SquadRevision,
	}
	pending = r.RequestId
	guidedSendRequest = if action == "ASSIGN" and Store.Goal and Store.Goal.Id == "SendSquad" then r.RequestId else nil
	pendingActionName = if id then string.format("%s Floor %d", action, id) else action
	lastFeedback = nil
	render()
	remotes.Request:FireServer(r)
	-- The server answers every request (a floor build is capped at 30 s, the ready window at 8 s). If the
	-- answer is lost anyway, let go so the selector, and the onboarding spotlight on it, never stay stuck.
	local requestId = r.RequestId
	task.delay(PENDING_TIMEOUT, function()
		if pending ~= requestId then return end
		lastFeedback = string.format("%s timed out · Try again", pendingActionName or "Request")
		pending = nil
		pendingActionName = nil
		Kit.Notify.Push("warn", lastFeedback :: string)
		render()
	end)
end

local function getMaxAllowedFloor(action: string?): number
	local bypass = floors.UnlockAllFloorsForTesting == true
		or (RunService:IsStudio() and Workspace:GetAttribute("UnlockAllFloors") == true)
	return TowerRequestPolicy.FloorLimit(action or "VISIT", _G.CurrentProfile, bypass, floors.FloorCount)
end

local function scrollBiomeIntoView(biomeIdx: number)
	local clampedBiome = math.clamp(biomeIdx, 1, BIOME_COUNT)
	local cardStride = BIOME_CARD_HEIGHT + BIOME_CARD_PADDING
	local cardCenterY = (clampedBiome - 1) * cardStride + (BIOME_CARD_HEIGHT * 0.5)
	local maxScrollY = math.max(0, BIOME_CANVAS_HEIGHT - BIOME_SCROLL_VIEW_HEIGHT)
	local desiredY = math.clamp(cardCenterY - (BIOME_SCROLL_VIEW_HEIGHT * 0.5), 0, maxScrollY)
	local currentScale = if scale then scale.Scale else 1.0
	biomeScroll.CanvasPosition = Vector2.new(0, math.round(desiredY * currentScale))
end

-- `floorId` defaults to the selector's selected floor (the squad bar passes the squad's floor).
local function visitFloor(recallSquad: boolean?, floorId: number?)
	local target = floorId or selected
	local visitingFloor = if selfState and selfState.PlayerLocation then selfState.PlayerLocation.FloorId else 0
	if visitingFloor == target then
		request("HUB")
		return
	end
	local maxAllowed = getMaxAllowedFloor()
	if target > maxAllowed then
		lastFeedback = string.format("Floor %d is locked! Slay Floor %d Boss first.", target, target - 1)
		Kit.Notify.Push("warn", lastFeedback :: string)
		render()
		return
	end
	-- Below the estimate, give the player the choice to try the fight.
	local profile = _G.CurrentProfile
	local recommended = floors.RecommendedPower(target)
	local mine = StatFormulas.GetTowerSquadPower(profile)
	if profile and Kit.Rules.ConfirmTier("VISIT_FLOOR", { SquadPower = mine, Recommended = recommended }) ~= "None" then
		local floorToVisit = target
		Kit.Confirm.Ask({
			Tier = "Soft",
			Title = string.format("Try Floor %d?", floorToVisit),
			Body = string.format("Your squad has %s Tower Power. The suggested power for this floor is %s.",
				StatBalance.Format(mine), StatBalance.Format(recommended)),
			ConfirmText = "Visit anyway",
			SessionKey = "VISIT_UNDERPOWERED",
			OnConfirm = function() request("VISIT", floorToVisit, recallSquad) end,
		})
		return
	end
	request("VISIT", target, recallSquad)
end
local visitBtn = createOrnateButton(actionRow, "VISIT FLOOR", 1, true, function() visitFloor(nil) end)
local recallVisitBtn = createOrnateButton(rightPane, "RECALL SQUAD AND ENTER", 0, true, function() visitFloor(true) end)
recallVisitBtn.Position = UDim2.fromOffset(0, 274)
recallVisitBtn.Size = UDim2.new(1, 0, 0, 44)
recallVisitBtn.Visible = false

local assignBtn = createOrnateButton(actionRow, "ASSIGN SQUAD", 2, false, function()
	request("ASSIGN", selected)
end)
local recallBtn = createOrnateButton(actionRow, "RECALL SQUAD", 3, false, function()
	request("RECALL")
end)
local viewBtn = createOrnateButton(actionRow, "VIEW SQUAD", 4, false, function()
	closeSelector()
	if setViewSquad then setViewSquad(true) end
end)

-- ============================================================================
-- RENDER & REFRESH LOGIC
-- ============================================================================
render = function()
	local floor = floors.Get(selected)
	if not floor then return end

	activeBiomeIndex = math.clamp(math.floor((selected - 1) / 5) + 1, 1, 10)
	local biome = mobs.Biomes[floor.BiomeIndex]
	local info = presence and presence.Floors[selected + 1]

	local squadSummaries = {}
	if info and info.Squads then
		for _, s in info.Squads do
			table.insert(squadSummaries, string.format("%s (%d)", s.DisplayName, s.RosterSize))
		end
	end

	local encounterNames = {}
	for _, enc in ipairs(floor.Encounters) do
		local m = mobs.Get(enc.EnemyId)
		if m then
			table.insert(encounterNames, string.format("%s x%d", m.DisplayName, enc.Count))
		end
	end
	local bossEntry = floor.BossEnemyId and mobs.Get(floor.BossEnemyId) or nil
	local bossText = if bossEntry then string.format(" · BOSS: %s", bossEntry.DisplayName) else ""

	local profile = _G.CurrentProfile
	local maxAllowed = getMaxAllowedFloor()
	local isSelectedLocked = selected > maxAllowed

	-- 1. Update Floor Details Card
	-- Panoramic Biome Banner update
	local currentBiomeBanner = UIAssets.GetBiomeBanner(activeBiomeIndex)
	if detailBanner.Image ~= currentBiomeBanner then
		detailBanner.Image = currentBiomeBanner
	end
	if isSelectedLocked then
		detailBanner.ImageColor3 = Color3.fromRGB(100, 116, 139)
		detailBanner.ImageTransparency = 0.8
		detailHeader.Text = string.format("Floor %d · %s (LOCKED)", selected, floor.DisplayName)
		detailScaling.Text = string.format(
			"LOCKED · Slay Floor %d Boss to unlock!",
			selected - 1
		)
	else
		detailBanner.ImageColor3 = Color3.new(1, 1, 1)
		detailBanner.ImageTransparency = 0.65
		detailHeader.Text = string.format("Floor %d · %s (%s%s)", selected, floor.DisplayName, floor.BiomeDisplayName or (biome and biome.DisplayName) or floor.BiomeId, bossText)
		local recommended = floors.RecommendedPower(selected)
		local mine = StatFormulas.GetTowerSquadPower(profile)
		local ready = mine >= recommended
		detailScaling.Text = string.format(
			"Suggested Power: <font color=\"#FFD66E\"><b>%s</b></font>  ·  Your Squad: <font color=\"%s\"><b>%s</b></font>",
			abbreviate(recommended),
			if ready then "#4ADE80" else "#FF6B6B",
			abbreviate(mine)
		)
	end
	detailRoster.Text = string.format("Roster: %s", #encounterNames > 0 and table.concat(encounterNames, ", ") or "None")

	local visitorNames = {}
	if info and info.Visitors then
		for _, v in info.Visitors do
			table.insert(visitorNames, v.DisplayName)
		end
	end
	detailVisitors.Text = string.format(
		"Visitors: %s · Stationed Squads: %s",
		if #visitorNames > 0 then string.format("%d (%s)", #visitorNames, table.concat(visitorNames, ", ")) else "0",
		#squadSummaries > 0 and table.concat(squadSummaries, ", ") or "none"
	)
	detailVisitors.TextTruncate = Enum.TextTruncate.AtEnd

	-- Masters standing on a floor (presence.Floors is indexed FloorId + 1).
	local function visitorsOn(fId: number): { any }
		local at = presence and presence.Floors and presence.Floors[fId + 1]
		return if at and at.Visitors then at.Visitors else {}
	end

	local visitingFloor = if selfState and selfState.PlayerLocation then selfState.PlayerLocation.FloorId else 0
	local assignedFloor = if selfState then selfState.SquadAssignment else nil

	-- 2. Update 10 Biome Cards Highlight State
	for bIdx = 1, 10 do
		local cardData = biomeCards[bIdx]
		if cardData then
			local firstF = (bIdx - 1) * 5 + 1
			local isBiomeLocked = firstF > maxAllowed
			local isCurrentBiome = (bIdx == activeBiomeIndex)
			if isCurrentBiome then
				cardData.Stroke.Color = C.BorderSelected
				cardData.Stroke.Thickness = 1.8
				cardData.PillStroke.Color = C.BorderSelected
				cardData.Label.TextColor3 = C.TextWhite
				if cardData.Banner then
					cardData.Banner.ImageColor3 = Color3.new(1, 1, 1)
					cardData.Banner.ImageTransparency = 0.0
				end
				if cardData.Vignette then
					cardData.Vignette.BackgroundTransparency = 0.5
				end
			elseif isBiomeLocked then
				cardData.Stroke.Color = Color3.fromRGB(30, 41, 59)
				cardData.Stroke.Thickness = 1.0
				cardData.PillStroke.Color = Color3.fromRGB(36, 48, 68)
				cardData.Label.TextColor3 = Color3.fromRGB(100, 116, 139)
				if cardData.Banner then
					cardData.Banner.ImageColor3 = Color3.fromRGB(71, 85, 105)
					cardData.Banner.ImageTransparency = 0.5
				end
				if cardData.Vignette then
					cardData.Vignette.BackgroundTransparency = 0.25
				end
			else
				cardData.Stroke.Color = C.BorderNormal
				cardData.Stroke.Thickness = 1.0
				cardData.PillStroke.Color = Color3.fromRGB(51, 65, 85)
				cardData.Label.TextColor3 = C.TextMuted
				if cardData.Banner then
					cardData.Banner.ImageColor3 = Color3.fromRGB(215, 215, 225)
					cardData.Banner.ImageTransparency = 0.15
				end
				if cardData.Vignette then
					cardData.Vignette.BackgroundTransparency = 0.45
				end
			end
			local biomePeople = {}
			for fId = firstF, firstF + 4 do
				for _, v in visitorsOn(fId) do
					table.insert(biomePeople, v)
				end
			end
			setPeopleStack(cardData.People, biomePeople)
		end
	end
	-- 3. Update 5 Floor Buttons of the Active Biome
	local firstFloorOfBiome = (activeBiomeIndex - 1) * 5 + 1
	for slotIdx = 1, 5 do
		local fId = firstFloorOfBiome + slotIdx - 1
		local slotData = activeFloorButtons[slotIdx]
		if slotData then
			slotData.Root.Name = if fId == 1 then "GuideFloor1" else "FloorSlot_" .. slotIdx
			local isSelectedFloor = (fId == selected)
			local isVisiting = (visitingFloor == fId)
			local isAssigned = (assignedFloor == fId)
			local isBoss = (fId % 5 == 0)
			local isFloorLocked = (fId > maxAllowed)

			slotData.Number.Text = tostring(fId)
			slotData.Tag.Text = if isFloorLocked then "LOCKED"
				elseif isVisiting and isAssigned then "YOU + SQUAD"
				elseif isVisiting then "YOU ARE HERE"
				elseif isAssigned then "SQUAD"
				elseif isBoss then "BOSS"
				else ""
			slotData.Lock.Visible = isFloorLocked
			setPeopleStack(slotData.People, visitorsOn(fId))

			-- State Colors
			if isSelectedFloor then
				slotData.Stroke.Color = C.BorderSelected
				slotData.Stroke.Thickness = 1.8
				slotData.Number.TextColor3 = C.TextWhite
				for _, d in ipairs(slotData.Corners) do
					d.BackgroundColor3 = C.BorderSelected
				end
			elseif isFloorLocked then
				slotData.Stroke.Color = Color3.fromRGB(30, 41, 59)
				slotData.Stroke.Thickness = 1.0
				slotData.Number.TextColor3 = Color3.fromRGB(71, 85, 105)
				for _, d in ipairs(slotData.Corners) do
					d.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
				end
			elseif isVisiting then
				slotData.Stroke.Color = C.BorderVisiting
				slotData.Stroke.Thickness = 1.5
				slotData.Number.TextColor3 = C.GreenAccent
				for _, d in ipairs(slotData.Corners) do
					d.BackgroundColor3 = C.BorderVisiting
				end
			elseif isAssigned then
				slotData.Stroke.Color = C.BorderSquad
				slotData.Stroke.Thickness = 1.5
				slotData.Number.TextColor3 = Color3.fromRGB(135, 215, 255)
				for _, d in ipairs(slotData.Corners) do
					d.BackgroundColor3 = C.BorderSquad
				end
			elseif isBoss then
				slotData.Stroke.Color = Color3.fromRGB(244, 63, 94)
				slotData.Stroke.Thickness = 1.2
				slotData.Number.TextColor3 = Color3.fromRGB(254, 205, 211)
				for _, d in ipairs(slotData.Corners) do
					d.BackgroundColor3 = Color3.fromRGB(244, 63, 94)
				end
			else
				slotData.Stroke.Color = C.BorderNormal
				slotData.Stroke.Thickness = 1.2
				slotData.Number.TextColor3 = C.TextMuted
				for _, d in ipairs(slotData.Corners) do
					d.BackgroundColor3 = C.BorderNormal
				end
			end

			slotData.Tag.TextColor3 = if isBoss and not isFloorLocked and not isSelectedFloor and not isVisiting and not isAssigned then Color3.fromRGB(255, 120, 140) else slotData.Number.TextColor3
			slotData.FloorId = fId
		end
	end
	-- 4. Dynamic Action Button Text & Mode Adaptation (explicit subject + floor number)
	visitBtn.Name = if selected == 1 and not isSelectedLocked and visitingFloor ~= 1 and not pendingActionName then "GuideVisitFloor1" else "VisitFloorBtn"
	-- The onboarding guide reads this: while a trip is on its way it stops holding the player to a control.
	panel:SetAttribute("TowerPending", pending ~= nil)
	local goFloorText = string.format("GO TO FLOOR %d", selected)
	local canAssign = selected <= getMaxAllowedFloor("ASSIGN") and not isSelectedLocked
	assignBtn.Name = if selected == 1 and canAssign then "GuideSendFloor1" else "AssignSquadBtn"
	assignBtn.Interactable = canAssign
	assignBtn.Selectable = canAssign
	assignBtn.TextColor3 = if canAssign then C.TextWhite else C.TextMuted
	assignBtn.Text = if not canAssign then string.format("CLEAR F%d FIRST", selected)
		elseif assignedFloor == selected then string.format("SQUAD ON F%d", selected)
		else string.format("SEND SQUAD · F%d", selected)
	visitBtn.Text = if isSelectedLocked then "LOCKED"
		elseif visitingFloor == selected then "RETURN TO HUB"
		else SquadBarRules.TravelLabel(selected, assignedFloor, visitingFloor) or goFloorText
	if selectorMode == "ASSIGN" then
		assignBtn.LayoutOrder = 1
		recallBtn.LayoutOrder = 2
		viewBtn.LayoutOrder = 3
		visitBtn.LayoutOrder = 4
	else
		visitBtn.LayoutOrder = 1
		assignBtn.LayoutOrder = 2
		recallBtn.LayoutOrder = 3
		viewBtn.LayoutOrder = 4
	end
	recallBtn.Visible = assignedFloor ~= nil
	viewBtn.Visible = assignedFloor ~= nil
	local offerRecall = selectorMode == "TRAVEL" and visitingFloor == 0 and assignedFloor ~= nil and assignedFloor ~= selected and not isSelectedLocked
	recallVisitBtn.Visible = offerRecall
	recallVisitBtn.Text = string.format("RECALL SQUAD AND ENTER FLOOR %d", selected)
	actionRow.Position = UDim2.fromOffset(0, if offerRecall then 328 else 274)
	statusFooter.Position = UDim2.fromOffset(2, if offerRecall then 386 else 332)
	if offerRecall then visitBtn.Text = "VISIT ONLY" end

	local visibleButtons = {}
	for _, b in ipairs({ visitBtn, assignBtn, recallBtn, viewBtn }) do
		if b.Visible then table.insert(visibleButtons, b) end
	end
	table.sort(visibleButtons, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
	local btnCount = math.max(1, #visibleButtons)
	local widthScale = 1 / btnCount
	local gapOffset = math.round(10 * (btnCount - 1) / btnCount)
	for _, b in ipairs(visibleButtons) do
		b.Size = UDim2.new(widthScale, -gapOffset, 1, 0)
	end
	-- 5. Status Footer Readout
	if selfState then
		local floorSpec = if visitingFloor > 0 then floors.Get(visitingFloor) else nil
		local locStr = if visitingFloor == 0 then "Hub"
			elseif RaidConfig.IsArena(visitingFloor) then RaidConfig.LocationName
			elseif floorSpec then string.format("Floor %d (%s)", visitingFloor, floorSpec.DisplayName)
			else string.format("Floor %d", visitingFloor)
		local sqStr = if assignedFloor then string.format("Patrolling Floor %d camps", assignedFloor) else "Following Master"
		local feedbackStr = if pending then string.format("Pending: %s…", pendingActionName or "request")
			elseif lastFeedback then lastFeedback
			else "Hub travel complete"
		statusFooter.Text = string.format("You: %s · Squad: %s\n%s", locStr, sqStr, feedbackStr)
	end
end

-- Global Control APIs
_G.RequestTowerHub = function(): boolean
	if not selfState then
		warn("[TowerController] Cannot travel to Hub: selfState not ready yet")
		return false
	end
	if pending then
		warn("[TowerController] Travel already pending: " .. tostring(pending))
		return false
	end
	request("HUB")
	return true
end

local function openSelector(mode: string?)
	if isViewingSquad then
		setViewSquad(false)
	end
	-- Several triggers can land together (the floor prompt opens it here and through the server's
	-- OpenSelector, and the pad fires on every touch). When it is already open, refresh it in place:
	-- closing other windows would close this one too and replay its open pop and sound.
	local nextMode = if mode == "ASSIGN" then "ASSIGN" else "TRAVEL"
	local alreadyOpen = panel.Visible
	if alreadyOpen and nextMode == selectorMode then
		render() -- keep the player's selection and scroll
		return
	end
	if not alreadyOpen then
		lastSelectorOpenTime = os.clock()
		if _G.OpenMasterModal then _G.OpenMasterModal("NONE") end
	end
	selectorMode = nextMode

	if selectorMode == "ASSIGN" then
		titleLabel.Text = "ASSIGN SQUAD · 50 FLOORS"
		subtitleLabel.Text = "Send your squad to a cleared floor to earn Gold, Gems and XP while you play."
		updateTitleIcon("Squad")
		if selfState and selfState.SquadAssignment and selfState.SquadAssignment > 0 then
			selected = selfState.SquadAssignment
		else
			selected = if Store.Goal and Store.Goal.Id == "SendSquad" then 1 else math.max(1, getMaxAllowedFloor("ASSIGN"))
		end
	else
		titleLabel.Text = "INFINITE TOWER · 50 FLOORS"
		subtitleLabel.Text = "Choose a floor to visit or station your squad"
		updateTitleIcon("Tower")
		selected = getMaxAllowedFloor()
	end

	activeBiomeIndex = math.clamp(math.floor((selected - 1) / 5) + 1, 1, BIOME_COUNT)
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(true)
	end
	panel.Visible = true
	scrim.Visible = true
	render()
	scrollBiomeIntoView(activeBiomeIndex)
	task.defer(function()
		scrollBiomeIntoView(activeBiomeIndex)
	end)
	if _G.UpdateBottomTabHighlights then
		_G.UpdateBottomTabHighlights()
	end
end

-- ============================================================================
-- BIRD'S-EYE SQUAD FOLLOW CAMERA
-- ============================================================================
-- Framing (crane-in, follow, threat lean, drift) lives in SquadCommandCamera; this section owns the
-- Scriptable camera type, the squad/threat lookups and the input.
local prevCameraType: Enum.CameraType? = nil
local prevCameraSubject: Instance? = nil
local lastSquadSpread = 0 -- largest hero distance from the centroid, set by getSquadCentroid
local isSpectatingRemoteFloor = false
local lastCharHealth: number? = nil
local camera = Workspace.CurrentCamera

local function getFloorFallbackPos(floorId: number?): Vector3
	if floorId and floorId > 0 then
		if _G.TowerView and _G.TowerView.FloorId == floorId then
			if _G.TowerView.Origin then
				return _G.TowerView.Origin + Vector3.new(0, 11.5, 0)
			elseif _G.TowerView.Arrival then
				return _G.TowerView.Arrival.Position
			end
		end
		local ox = 12000 + ((floorId - 1) % 10) * 2400
		local oz = 12000 + math.floor((floorId - 1) / 10) * 2400
		return Vector3.new(ox, 1011.5, oz)
	end
	local char = player.Character
	return (char and char:GetPivot().Position) or Vector3.new(0, 1011.5, 0)
end

local function getSquadCentroid(): Vector3?
	local state = _G.ClientCombatState
	if not state or not state.Metadata then return nil end
	local targetFloorId = if selfState then selfState.SquadAssignment else nil
	local aliveEntries: { { Pos: Vector3, Slot: number } } = {}
	local allEntries: { { Pos: Vector3, Slot: number } } = {}
	for netId, meta in pairs(state.Metadata) do
		if meta.IsHero and meta.OwnerUserId == player.UserId then
			if targetFloorId ~= nil and meta.FloorId ~= nil and meta.FloorId > 0 and meta.FloorId ~= targetFloorId then
				continue
			end
			local node = state.VisualNodes and state.VisualNodes[netId]
			local pos: Vector3? = nil
			if node then
				pos = node.CurrentPos or node.GoalPos or (node.RootPart and node.RootPart.Position)
			end
			if not pos and typeof(meta.Position) == "Vector3" then
				pos = meta.Position
			end
			if pos then
				local entry = { Pos = pos, Slot = meta.SlotIndex or 99 }
				local isAlive = if node
					then (node.StateEnum ~= 4 and (node.HpPermille == nil or node.HpPermille > 0))
					else (meta.IsAlive ~= false)
				if isAlive then
					table.insert(aliveEntries, entry)
				end
				table.insert(allEntries, entry)
			end
		end
	end
	local pool = if #aliveEntries > 0 then aliveEntries else allEntries
	if #pool == 0 then
		lastSquadSpread = 0
		return nil
	end
	table.sort(pool, function(a, b)
		return a.Slot < b.Slot
	end)
	-- Anchor on the lead slot hero and average only nearby heroes (within 20 studs) so a split squad
	-- never points the camera at empty ground between two distant groups.
	local anchor = pool[1].Pos
	local clusterSum = Vector3.zero
	local clusterCount = 0
	for _, item in ipairs(pool) do
		if (item.Pos - anchor).Magnitude <= 20 then
			clusterSum += item.Pos
			clusterCount += 1
		end
	end
	local center = if clusterCount > 0 then (clusterSum / clusterCount) else anchor
	local spread = 0
	for _, item in ipairs(pool) do
		spread = math.max(spread, (item.Pos - center).Magnitude)
	end
	lastSquadSpread = spread
	return center + Vector3.new(0, 2.5, 0)
end

local THREAT_SCAN_RANGE = 70 -- studs from the squad; further enemies don't pull the framing

-- Where the enemies are, for the camera to lean toward: the nearest living enemy blended with the
-- next two (a lone straggler shouldn't drag the frame off a pack), and whether a boss is in reach.
local function getSquadThreat(center: Vector3): (Vector3?, boolean)
	local state = _G.ClientCombatState
	if not state or not state.VisualNodes then return nil, false end
	local bossNetId: number? = nil
	local floorBoss = state.FloorBoss
	if floorBoss and floorBoss.Enabled == true then
		bossNetId = floorBoss.NetId
	end
	local nearest: { { Pos: Vector3, Dist: number } } = {}
	local bossPos: Vector3? = nil
	for netId, node in pairs(state.VisualNodes) do
		if node.IsHero or node.StateEnum == 4 or (node.HpPermille ~= nil and node.HpPermille <= 0) then continue end
		local pos = node.CurrentPos or node.GoalPos
		if typeof(pos) ~= "Vector3" then continue end
		local dist = (pos - center).Magnitude
		if dist > THREAT_SCAN_RANGE then continue end
		if netId == bossNetId then bossPos = pos end
		table.insert(nearest, { Pos = pos, Dist = dist })
	end
	if bossPos then return bossPos, true end
	if #nearest == 0 then return nil, false end
	table.sort(nearest, function(a, b) return a.Dist < b.Dist end)
	local sum, count = Vector3.zero, math.min(#nearest, 3)
	for i = 1, count do sum += nearest[i].Pos end
	return sum / count, false
end

setViewSquad = function(active: boolean)
	if active == isViewingSquad then return end
	if active then
		if not selfState or selfState.SquadAssignment == nil then return end
		if _G.IsDuelActive and _G.IsDuelActive() then return end
		if panel.Visible then
			closeSelector()
		end
		WindowManager.CloseAll(nil, true)
		if (_G :: any).CancelFacilityCamera then
			(_G :: any).CancelFacilityCamera()
		end

		local visitingFloor = if selfState and selfState.PlayerLocation then selfState.PlayerLocation.FloorId else 0
		local assignedFloor = selfState.SquadAssignment

		if assignedFloor ~= nil and assignedFloor ~= visitingFloor then
			isSpectatingRemoteFloor = true
			remotes.Request:FireServer({
				ContractVersion = 1,
				RequestId = Http:GenerateGUID(false),
				Action = "SPECTATE_SQUAD",
			})
		else
			isSpectatingRemoteFloor = false
		end

		isViewingSquad = true
		Store.SetViewingSquad(true)

		camera = Workspace.CurrentCamera or camera
		prevCameraType = if camera.CameraType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else camera.CameraType
		prevCameraSubject = camera.CameraSubject

		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		lastCharHealth = if hum then hum.Health else nil

		camera.CameraType = Enum.CameraType.Scriptable

		local centroid = getSquadCentroid()
		local initialLook = centroid or getFloorFallbackPos(assignedFloor)
		SquadCommandCamera.Begin(initialLook)
		local firstThreat, firstBoss = getSquadThreat(initialLook)
		local firstCFrame, firstFov = SquadCommandCamera.Step(0, centroid, lastSquadSpread, firstThreat, firstBoss)
		camera.CFrame = firstCFrame
		SettingsGraphicsEngine.setCinematicFov(firstFov)

		RunService:BindToRenderStep("SquadBirdsEyeCam", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
			if _G.IsDuelActive and _G.IsDuelActive() then
				setViewSquad(false)
				return
			end
			if not selfState or selfState.SquadAssignment == nil then
				setViewSquad(false)
				return
			end
			local currentChar = player.Character
			local currentHum = currentChar and currentChar:FindFirstChildOfClass("Humanoid")
			if currentHum then
				if lastCharHealth and currentHum.Health < lastCharHealth - 0.5 then
					setViewSquad(false)
					return
				end
				lastCharHealth = currentHum.Health
				if currentHum.MoveDirection.Magnitude > 0.1 then
					setViewSquad(false)
					return
				end
			end

			-- No hero position known: the camera holds its last focus (SquadCommandCamera keeps it).
			local liveCentroid = getSquadCentroid()
			local threat, bossActive = nil, false
			if liveCentroid then
				threat, bossActive = getSquadThreat(liveCentroid)
			end
			local cframe, fov = SquadCommandCamera.Step(dt, liveCentroid, lastSquadSpread, threat, bossActive)
			camera.CFrame = cframe
			SettingsGraphicsEngine.setCinematicFov(fov)
		end)
	else
		isViewingSquad = false
		Store.SetViewingSquad(false)
		pcall(function()
			RunService:UnbindFromRenderStep("SquadBirdsEyeCam")
		end)
		if isSpectatingRemoteFloor then
			isSpectatingRemoteFloor = false
			remotes.Request:FireServer({
				ContractVersion = 1,
				RequestId = Http:GenerateGUID(false),
				Action = "UNSPECTATE_SQUAD",
			})
		end
		camera = Workspace.CurrentCamera or camera
		camera.CameraType = if prevCameraType and prevCameraType ~= Enum.CameraType.Scriptable then prevCameraType else Enum.CameraType.Custom
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		camera.CameraSubject = hum or prevCameraSubject
		SettingsGraphicsEngine.setCinematicFov(0)
	end
end

player.CharacterRemoving:Connect(function()
	if isViewingSquad then
		setViewSquad(false)
	end
end)

local function toggleViewSquad()
	setViewSquad(not isViewingSquad)
end

UserInputService.PointerAction:Connect(function(wheel: number, _pan: Vector2, pinch: number, processed: boolean)
	if not isViewingSquad or processed then return end
	if wheel ~= 0 then
		SquadCommandCamera.Zoom(-wheel * 2.5)
	end
	if pinch ~= 0 then
		SquadCommandCamera.Zoom(-pinch * 14)
	end
end)

local isOrbitDragging = false
UserInputService.InputBegan:Connect(function(input: InputObject, _processed: boolean)
	if not isViewingSquad then return end
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		isOrbitDragging = true
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		isOrbitDragging = false
	end
end)

UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
	if not isViewingSquad then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement and isOrbitDragging then
		SquadCommandCamera.Orbit(-input.Delta.X * 0.006)
	elseif input.UserInputType == Enum.UserInputType.Touch and not processed then
		SquadCommandCamera.Orbit(-input.Delta.X * 0.006)
	end
end)

-- Keyboard hotkey: [V] toggles squad bird's-eye cam, [Backspace] exits
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then return end
	-- D-pad Up toggles squad view on a gamepad when no menu item is selected (the D-pad then moves the selection).
	if input.KeyCode == Enum.KeyCode.V or (input.KeyCode == Enum.KeyCode.DPadUp and GuiService.SelectedObject == nil) then
		if UserInputService:GetFocusedTextBox() ~= nil then return end
		if panel.Visible then return end
		if _G.IsAnyMasterModalOpen and _G.IsAnyMasterModalOpen() then return end
		toggleViewSquad()
	elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonB then
		if isViewingSquad then
			setViewSquad(false)
		end
	elseif isViewingSquad and (input.KeyCode == Enum.KeyCode.W or input.KeyCode == Enum.KeyCode.A
		or input.KeyCode == Enum.KeyCode.S or input.KeyCode == Enum.KeyCode.D
		or input.KeyCode == Enum.KeyCode.Space) then
		setViewSquad(false)
	end
end)

_G.OpenTowerSelector = openSelector
_G.ToggleViewSquad = toggleViewSquad
_G.SetViewSquad = setViewSquad
_G.IsViewingSquad = function(): boolean
	return isViewingSquad
end
_G.TowerAssignSquad = function(floorId: number)
	request("ASSIGN", floorId)
end
-- The squad bar's VISIT: travel to the sent squad's floor (same checks as the selector's travel button).
_G.TowerVisitSquad = function()
	local floorId = selfState and selfState.SquadAssignment
	if floorId then visitFloor(nil, floorId) end
end
_G.TowerRecallSquad = function()
	if isViewingSquad then
		setViewSquad(false)
	end
	request("RECALL")
end

-- Keyboard / Gamepad Navigation
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if not panel.Visible then return end
	if input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonB then
		-- Backspace while typing (chat, a search box) edits text; it doesn't close the selector.
		if gameProcessed or UserInputService:GetFocusedTextBox() ~= nil then return end
		closeSelector()
		return
	end
	if gameProcessed then return end
	if input.KeyCode == Enum.KeyCode.DPadLeft or input.KeyCode == Enum.KeyCode.PageUp then
		selected = math.clamp(selected - 1, 1, 50)
		render()
	elseif input.KeyCode == Enum.KeyCode.DPadRight or input.KeyCode == Enum.KeyCode.PageDown then
		selected = math.clamp(selected + 1, 1, 50)
		render()
	end
end)

-- Remote Event Listeners

local SyndicateRemotes = RS:WaitForChild("Remotes"):WaitForChild("SyndicateRemotes")
local ProfileDeltaSyncEvent = SyndicateRemotes:WaitForChild("ProfileDeltaSync") :: RemoteEvent
ProfileDeltaSyncEvent.OnClientEvent:Connect(function(profile: any)
	if not profile then return end
	if profile._Delta then
		-- HUDController patches _G.CurrentProfile; the selector only shows floor progress.
		local set = profile.Set
		if set and (set.MaxFloorReached ~= nil or set.HighestClearedFloor ~= nil) then
			task.defer(function()
				if panel.Visible then
					render()
				end
			end)
		end
		return
	end
	-- HUDController owns the cache. Only fill it if the HUD hasn't yet, so the HUD bar never shows
	-- a copy that the HUD's deltas don't patch.
	if not _G.CurrentProfile then
		_G.CurrentProfile = profile
	end
	if panel.Visible then
		render()
	end
end)
remotes.OpenSelector.OnClientEvent:Connect(function()
	openSelector()
end)

PromptService.PromptTriggered:Connect(function(prompt, who)
	if who and who ~= player then return end
	local action = prompt:GetAttribute("TowerAction")
	local curFloor = if context and context.FloorId then context.FloorId elseif selfState and selfState.PlayerLocation then selfState.PlayerLocation.FloorId else 0
	if action == "SELECTOR" or prompt.Name == "TowerSelectorPrompt" then
		openSelector()
	elseif action == "HUB" then
		request("HUB")
	elseif action == "PREVIOUS" and curFloor > 1 then
		request("VISIT", curFloor - 1)
	elseif action == "NEXT" and curFloor > 0 and curFloor < 50 then
		local nextFloor = curFloor + 1
		local maxAllowed = getMaxAllowedFloor()
		if nextFloor <= maxAllowed then
			request("VISIT", nextFloor)
		else
			lastFeedback = string.format("Floor %d is locked! Slay Floor %d Boss first.", nextFloor, curFloor)
			Kit.Notify.Push("warn", lastFeedback :: string)
			openSelector()
		end
	end
end)

remotes.Presence.OnClientEvent:Connect(function(p)
	if presence and p.ServerSessionId == presence.ServerSessionId and p.PresenceRevision < presence.PresenceRevision then return end
	presence = p
	selfState = p.Self
	if selfState then
		local curFloor = if selfState.PlayerLocation then selfState.PlayerLocation.FloorId else 0
		Store.SetTowerState(curFloor, selfState.SquadAssignment)
		if selfState.SquadLedger then Store.SetSquadLedger(selfState.SquadLedger) end
		if isViewingSquad and selfState.SquadAssignment == nil then
			setViewSquad(false)
		end
	end
	render()
end)

remotes:WaitForChild("SquadLedger").OnClientEvent:Connect(Store.SetSquadLedger)

remotes.Response.OnClientEvent:Connect(function(r)
	if r.RequestId ~= pending then return end
	if r.Status ~= "PENDING" then
		local act = pendingActionName or "Action"
		pending = nil
		pendingActionName = nil
		if r.Status == "OK" or not r.ErrorCode then
			lastFeedback = string.format("%s complete", act)
			if guidedSendRequest == r.RequestId and panel.Visible and selectorMode == "ASSIGN" then closeSelector() end
		else
			lastFeedback = string.format("%s failed: %s", act, tostring(r.ErrorCode))
			Kit.Notify.Push("warn", lastFeedback :: string)
		end
		render()
	end
end)

local lastCommittedFloorId: number? = nil

remotes.Context.OnClientEvent:Connect(function(c)
	if c.Stage == "PREPARE" then
		task.spawn(function()
			local ok = true
			if workspace.StreamingEnabled then
				ok = pcall(function()
					player:RequestStreamAroundAsync(c.Arrival.Position, math.max(.1, c.ReadyDeadline - workspace:GetServerTimeNow()))
				end)
			end
			remotes.Ready:FireServer({
				ContractVersion = 1,
				RequestId = c.RequestId,
				ReadyToken = c.ReadyToken,
				ViewEpoch = c.ViewEpoch,
				CharacterGeneration = c.CharacterGeneration,
				Result = ok and workspace:GetServerTimeNow() <= c.ReadyDeadline and "READY" or "FAILED",
			})
		end)
	elseif c.Stage == "COMMIT" then
		if c.RequestId == "ENTITY_RESYNC" and context and c.FloorId == context.FloorId
			and c.RoomGeneration == context.RoomGeneration and c.ViewEpoch == context.ViewEpoch then
			-- The server re-sends the unchanged view with every entity resync. Nothing moved, so the
			-- Master's velocity is left alone (zeroing it here stalled walking on each resync).
			context = c
			_G.TowerView = c
			return
		end
		local prevFloor = lastCommittedFloorId
		lastCommittedFloorId = c.FloorId
		if prevFloor ~= nil and prevFloor ~= c.FloorId then
			UIFeel.Sfx("FloorTeleportTransition", nil, 0.7)
			if type(c.FloorId) == "number" and c.FloorId > 0 and c.FloorId <= 50 then
				local newBiome = math.clamp(math.floor((c.FloorId - 1) / 5) + 1, 1, 10)
				local oldBiome = if type(prevFloor) == "number" and prevFloor > 0 and prevFloor <= 50
					then math.clamp(math.floor((prevFloor - 1) / 5) + 1, 1, 10)
					else nil
				if oldBiome ~= newBiome then
					task.delay(0.25, function()
						UIFeel.Sfx("BiomeBannerReveal", nil, 0.72)
					end)
				end
			end
		end
		context = c
		_G.TowerView = c
		if c.FloorId > 0 and c.FloorId <= 50 and not isViewingSquad then selected = c.FloorId end -- the raid arena is not a floor
		if c.MasterFloorId ~= nil then
			Store.SetTowerState(c.MasterFloorId, selfState and selfState.SquadAssignment)
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		if panel.Visible then
			closeSelector()
		end
		render()
	end
end)

task.defer(function()
	remotes.Request:FireServer({ ContractVersion = 1, RequestId = Http:GenerateGUID(false), Action = "PRESENCE_SUBSCRIBE" })
end)
