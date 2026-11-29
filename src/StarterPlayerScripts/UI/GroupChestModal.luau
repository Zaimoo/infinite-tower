--!strict
-- StarterPlayerScripts/UI/GroupChestModal.luau
-- Neo-Gothic Astral Obsidian "Group Chest" reward modal:
--   * Cohesive astral-sapphire & champagne-gold header matching the hub Group Chest.
--   * Framed hero reward showcase with animated sunburst and dedicated Gold & Gems chips.
--   * 3 self-contained step cards (1. Like the game, 2. Favorite game, 3. Join community)
--     with crisp iconography, numbered pills, status badges, and live GroupService:PromptJoinAsync.
--   * Glossy emerald CLAIM REWARD! CTA (or refined jade-obsidian REWARD CLAIMED badge).

local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RewardsConfig = require(Shared:WaitForChild("Config"):WaitForChild("RewardsConfig"))
local GrimoireIcons = require(Shared:WaitForChild("Util"):WaitForChild("GrimoireIcons"))

local UI = script.Parent
local Kit = require(UI:WaitForChild("Kit"))
local ModalFit = require(UI:WaitForChild("ModalFit"))
local UIFeel = require(UI:WaitForChild("UIFeel"))
local WindowManager = require(UI:WaitForChild("WindowManager"))
local RewardsStore = require(UI:WaitForChild("Hud"):WaitForChild("RewardsStore"))

local Tokens = Kit.Tokens
local New = Tokens.New

local GroupChestModal = {}

local WIDTH = 588
local HEIGHT = 472
local WINDOW_ID = "GroupChest"

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local COLOR_HEADER_TOP = Color3.fromRGB(30, 96, 158)
local COLOR_HEADER_BOT = Color3.fromRGB(13, 38, 72)
local COLOR_GOLD = Color3.fromRGB(245, 212, 118)
local COLOR_GOLD_BRIGHT = Color3.fromRGB(255, 226, 134)
local COLOR_CYAN = Color3.fromRGB(76, 214, 255)
local COLOR_ICE = Color3.fromRGB(196, 240, 255)
local COLOR_EMERALD = Color3.fromRGB(74, 222, 128)
local COLOR_EMERALD_SOFT = Color3.fromRGB(154, 248, 188)
local COLOR_ARROW_RED = Color3.fromRGB(244, 63, 94)
local COLOR_ERROR = Color3.fromRGB(255, 132, 132)
local COLOR_SLATE_MUTED = Color3.fromRGB(148, 170, 196)

local COLOR_CLAIM_TOP = Color3.fromRGB(92, 232, 86)
local COLOR_CLAIM_BOT = Color3.fromRGB(26, 150, 56)
local COLOR_CLAIM_RAIL = Color3.fromRGB(218, 255, 214)

local COLOR_DONE_TOP = Color3.fromRGB(20, 56, 40)
local COLOR_DONE_BOT = Color3.fromRGB(11, 30, 22)

local activeCallback: (() -> ())? = nil
local busy = false
local groupVerifiedLocal = false
local likeAcknowledged = false
local favAcknowledged = false
local animConn: RBXScriptConnection? = nil

--============================================================================
-- Shape & styling helpers
--============================================================================

local function addBorderStroke(inst: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

local function addTextStroke(inst: Instance, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = Tokens.Ink
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.Parent = inst
	return s
end

local function shape(
	parent: Instance,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	opts: { Rot: number?, Radius: number?, Round: boolean?, Z: number?, Trans: number?, Outline: number? }?
): Frame
	local o = opts or {}
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(w, h)
	f.Rotation = o.Rot or 0
	f.BackgroundColor3 = color
	f.BackgroundTransparency = o.Trans or 0
	f.BorderSizePixel = 0
	f.ZIndex = o.Z or 8
	f.Parent = parent

	if o.Round then
		New("UICorner", { CornerRadius = UDim.new(1, 0) }, f)
	elseif o.Radius and o.Radius > 0 then
		New("UICorner", { CornerRadius = UDim.new(0, o.Radius) }, f)
	end
	if (o.Outline or 0) > 0 then
		addBorderStroke(f, Tokens.Ink, o.Outline :: number, 0)
	end
	return f
end

local function formatCount(n: number): string
	local s = tostring(math.max(0, math.floor(n)))
	while true do
		local replaced, count = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
		s = replaced
		if count == 0 then
			break
		end
	end
	return s
end

local function drawThumbGlyph(parent: Instance, cx: number, cy: number, color: Color3, down: boolean, z: number)
	local holder = New("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(22, 22),
		Rotation = if down then 180 else 0,
		ZIndex = z,
	}, parent)

	-- Wrist cuff
	shape(holder, 4, 15, 5, 11, color, { Radius = 1.5, Z = z })
	-- Palm + fingers block
	shape(holder, 14, 15, 11, 10, color, { Radius = 2.5, Z = z })
	-- Raised thumb
	shape(holder, 11, 7, 5, 9, color, { Rot = 16, Radius = 2.5, Z = z })
end

local function drawCommunityGlyph(parent: Instance, cx: number, cy: number, z: number): (Frame, Frame)
	local holder = New("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(cx, cy),
		Size = UDim2.fromOffset(58, 44),
		ZIndex = z,
	}, parent)

	-- Left back member (soft ice-cyan)
	shape(holder, 17, 15, 11, 11, Color3.fromRGB(130, 194, 232), { Round = true, Z = z, Outline = 1.6 })
	shape(holder, 17, 30, 18, 12, Color3.fromRGB(110, 174, 214), { Radius = 5, Z = z, Outline = 1.6 })

	-- Center front member (crisp white)
	shape(holder, 30, 13, 13, 13, Color3.new(1, 1, 1), { Round = true, Z = z + 2, Outline = 1.8 })
	shape(holder, 30, 31, 22, 14, Color3.fromRGB(238, 246, 255), { Radius = 6, Z = z + 1, Outline = 1.8 })

	-- Bottom-right circular "+" badge (swaps to emerald check when joined)
	local plusBadge = shape(holder, 46, 29, 18, 18, COLOR_CYAN, { Round = true, Z = z + 4, Outline = 1.8 })
	shape(plusBadge, 9, 9, 9, 2.5, Tokens.Ink, { Radius = 1, Z = z + 5 })
	shape(plusBadge, 9, 9, 2.5, 9, Tokens.Ink, { Radius = 1, Z = z + 5 })

	local checkBadge = shape(holder, 46, 29, 18, 18, COLOR_EMERALD, { Round = true, Z = z + 4, Outline = 1.8 })
	checkBadge.Visible = false
	local chkIcon = GrimoireIcons.Create("Check", 12, checkBadge, z + 5)
	chkIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	chkIcon.Position = UDim2.fromScale(0.5, 0.5)

	return plusBadge, checkBadge
end

--============================================================================
-- Group check helpers
--============================================================================

local function getTargetGroupId(): number
	if game.CreatorType == Enum.CreatorType.Group and game.CreatorId > 0 then
		return game.CreatorId
	end
	return RewardsConfig.GroupId
end

local function isLocalInGroup(): boolean
	if RunService:IsStudio() and Workspace:GetAttribute("DebugInGroup") ~= nil then
		return Workspace:GetAttribute("DebugInGroup") == true
	end
	if groupVerifiedLocal then
		return true
	end

	local ids: { number } = {}
	for _, id in RewardsConfig.GroupIds do
		table.insert(ids, id)
	end
	if game.CreatorType == Enum.CreatorType.Group and game.CreatorId > 0 then
		table.insert(ids, game.CreatorId)
	end

	for _, id in ids do
		local ok, inGroup = pcall(function()
			return localPlayer:IsInGroup(id)
		end)
		if ok and inGroup == true then
			groupVerifiedLocal = true
			return true
		end
	end
	return false
end

--============================================================================
-- Build Redesigned Modal UI
--============================================================================

local gui = New("ScreenGui", {
	Name = "GroupChestModalGui",
	DisplayOrder = 45,
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Enabled = false,
}, playerGui) :: ScreenGui

local scrim = New("TextButton", {
	Name = "Scrim",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Tokens.Ink,
	BackgroundTransparency = 0.46,
	Text = "",
	AutoButtonColor = false,
	Selectable = false,
	ZIndex = 1,
}, gui) :: TextButton
scrim:SetAttribute("NoFeel", true)

local root = New("Frame", {
	Name = "GroupChestModalRoot",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(WIDTH, HEIGHT),
	Active = true,
	ZIndex = 2,
}, gui) :: Frame
Tokens.Paint(root, Tokens.Surface.Window, 18, 3.5, 0.22)

local scale = New("UIScale", { Scale = 1 }, root) :: UIScale
local fit = ModalFit.Bind(root, scale, WIDTH, HEIGHT, { MaxScale = 1.15 })

local bodyClip = New("Frame", {
	Name = "BodyClip",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	ClipsDescendants = true,
	ZIndex = 3,
}, root)
New("UICorner", { CornerRadius = UDim.new(0, 18) }, bodyClip)

--============================================================================
-- 1. Astral Sapphire Header Bar
--============================================================================

local header = New("Frame", {
	Name = "Header",
	Size = UDim2.new(1, 0, 0, 64),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ZIndex = 5,
}, bodyClip)
New("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new(COLOR_HEADER_TOP, COLOR_HEADER_BOT),
}, header)

-- Soft top gloss & crisp gold bottom trim bar
New("Frame", {
	Name = "TopSheen",
	Position = UDim2.fromOffset(4, 3),
	Size = UDim2.new(1, -8, 0, 2),
	BackgroundColor3 = COLOR_ICE,
	BackgroundTransparency = 0.55,
	BorderSizePixel = 0,
	ZIndex = 6,
}, header)

local headerGoldRule = New("Frame", {
	Name = "GoldRule",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.new(1, 0, 0, 2),
	BackgroundColor3 = COLOR_GOLD,
	BorderSizePixel = 0,
	ZIndex = 7,
}, header)
New("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLOR_CYAN),
		ColorSequenceKeypoint.new(0.5, COLOR_GOLD_BRIGHT),
		ColorSequenceKeypoint.new(1, COLOR_CYAN),
	}),
}, headerGoldRule)

-- Crest medallion on left of header
local headerCrest = New("Frame", {
	Name = "Crest",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 16, 0.5, 0),
	Size = UDim2.fromOffset(42, 42),
	BackgroundColor3 = Color3.fromRGB(11, 24, 44),
	BorderSizePixel = 0,
	ZIndex = 7,
}, header)
New("UICorner", { CornerRadius = UDim.new(0, 11) }, headerCrest)
addBorderStroke(headerCrest, COLOR_CYAN, 1.8, 0.25)
local crestGem = GrimoireIcons.Create("Gems", 28, headerCrest, 8)
crestGem.AnchorPoint = Vector2.new(0.5, 0.5)
crestGem.Position = UDim2.fromScale(0.5, 0.5)

Tokens.Label(header, "COMMUNITY BONUS", 11, "Body", {
	Name = "HeaderEyebrow",
	Position = UDim2.fromOffset(68, 9),
	Size = UDim2.new(1, -134, 0, 14),
	TextColor3 = COLOR_ICE,
	ZIndex = 7,
})

local titleLabel = Tokens.Label(header, "FREE GROUP REWARD!", 25, "Title", {
	Name = "Title",
	Position = UDim2.fromOffset(68, 24),
	Size = UDim2.new(1, -134, 0, 32),
	TextColor3 = Color3.new(1, 1, 1),
	TextStrokeTransparency = 0,
	ZIndex = 7,
})
addTextStroke(titleLabel, 2.4)
New("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new(Color3.new(1, 1, 1), COLOR_ICE),
}, titleLabel)

local closeBtn = New("TextButton", {
	Name = "CloseButton",
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -14, 0.5, 0),
	Size = UDim2.fromOffset(40, 40),
	Text = "",
	AutoButtonColor = false,
	ZIndex = 8,
}, header) :: TextButton
Tokens.Paint(closeBtn, Tokens.Intent.Danger, 10, 2.2)
local closeIcon = GrimoireIcons.Create("Close", 18, closeBtn, 10)
closeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
closeIcon.Position = UDim2.fromScale(0.5, 0.5)

--============================================================================
-- 2. Framed Hero Reward Showcase Card
--============================================================================

local heroCard = New("Frame", {
	Name = "HeroShowcase",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 78),
	Size = UDim2.fromOffset(548, 134),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ClipsDescendants = true,
	ZIndex = 4,
}, bodyClip)
New("UICorner", { CornerRadius = UDim.new(0, 14) }, heroCard)
New("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new(Color3.fromRGB(20, 42, 74), Color3.fromRGB(10, 20, 36)),
}, heroCard)
addBorderStroke(heroCard, Tokens.Ink, 2.5, 0)

local heroInnerRail = New("Frame", {
	Name = "HeroRail",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(3, 3),
	Size = UDim2.new(1, -6, 1, -6),
	ZIndex = 5,
}, heroCard)
New("UICorner", { CornerRadius = UDim.new(0, 11) }, heroInnerRail)
local heroRailStroke = addBorderStroke(heroInnerRail, COLOR_CYAN, 1.5, 0.35)
New("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLOR_CYAN),
		ColorSequenceKeypoint.new(0.5, COLOR_GOLD),
		ColorSequenceKeypoint.new(1, COLOR_CYAN),
	}),
}, heroRailStroke)

-- Left treasure cluster with rotating sunburst
local artBox = New("Frame", {
	Name = "RewardArt",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(8, 0),
	Size = UDim2.fromOffset(156, 134),
	ClipsDescendants = true,
	ZIndex = 5,
}, heroCard)

local sunburst = New("Frame", {
	Name = "Sunburst",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.52),
	Size = UDim2.fromOffset(180, 180),
	ZIndex = 4,
}, artBox)

for rayIdx = 1, 10 do
	local ray = New("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, if rayIdx % 2 == 0 then 14 else 8, 1, 0),
		Rotation = (rayIdx - 1) * 18,
		BackgroundColor3 = if rayIdx % 2 == 0 then COLOR_GOLD else COLOR_CYAN,
		BackgroundTransparency = 0.68,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, sunburst)
	New("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.35, 0.45),
			NumberSequenceKeypoint.new(0.5, 0.18),
			NumberSequenceKeypoint.new(0.65, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, ray)
end

local goldArt = GrimoireIcons.Create("Gold", 76, artBox, 6)
goldArt.AnchorPoint = Vector2.new(0.5, 0.5)
goldArt.Position = UDim2.fromOffset(58, 72)
goldArt.Rotation = -8

local gemsArt = GrimoireIcons.Create("Gems", 78, artBox, 7)
gemsArt.AnchorPoint = Vector2.new(0.5, 0.5)
gemsArt.Position = UDim2.fromOffset(100, 66)
gemsArt.Rotation = 8

local spark1 = GrimoireIcons.Create("Spark", 24, artBox, 8)
spark1.AnchorPoint = Vector2.new(0.5, 0.5)
spark1.Position = UDim2.fromOffset(36, 30)

local spark2 = GrimoireIcons.Create("Spark", 18, artBox, 8)
spark2.AnchorPoint = Vector2.new(0.5, 0.5)
spark2.Position = UDim2.fromOffset(124, 34)

-- Right reward details: ONE-TIME pill + 2 framed currency chips
local rightCol = New("Frame", {
	Name = "RewardDetails",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(168, 14),
	Size = UDim2.new(1, -182, 1, -28),
	ZIndex = 6,
}, heroCard)

local oneTimePill = New("Frame", {
	Name = "OneTimePill",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 0),
	Size = UDim2.fromOffset(224, 24),
	BackgroundColor3 = Color3.fromRGB(58, 40, 16),
	BorderSizePixel = 0,
	ZIndex = 7,
}, rightCol)
New("UICorner", { CornerRadius = UDim.new(1, 0) }, oneTimePill)
addBorderStroke(oneTimePill, COLOR_GOLD, 1.4, 0.25)

Tokens.Label(oneTimePill, "★  ONE-TIME FREE REWARD  ★", 11, "Title", {
	Size = UDim2.fromScale(1, 1),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = COLOR_GOLD_BRIGHT,
	ZIndex = 8,
})

local chipsRow = New("Frame", {
	Name = "RewardChips",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(0, 34),
	Size = UDim2.new(1, 0, 0, 72),
	ZIndex = 7,
}, rightCol)
New("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	Padding = UDim.new(0, 10),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, chipsRow)

local function makeRewardChip(
	order: number,
	name: string,
	iconName: string,
	amountText: string,
	unitText: string,
	topColor: Color3,
	botColor: Color3,
	railColor: Color3,
	valueColor: Color3
)
	local chip = New("Frame", {
		Name = name,
		LayoutOrder = order,
		Size = UDim2.fromOffset(176, 70),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 7,
	}, chipsRow)
	New("UICorner", { CornerRadius = UDim.new(0, 12) }, chip)
	New("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(topColor, botColor),
	}, chip)
	addBorderStroke(chip, Tokens.Ink, 2.2, 0)

	local inner = New("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		ZIndex = 8,
	}, chip)
	New("UICorner", { CornerRadius = UDim.new(0, 10) }, inner)
	addBorderStroke(inner, railColor, 1.4, 0.25)

	local ico = GrimoireIcons.Create(iconName, 40, chip, 9)
	ico.AnchorPoint = Vector2.new(0, 0.5)
	ico.Position = UDim2.new(0, 10, 0.5, 0)

	local val = Tokens.Label(chip, amountText, 22, "Number", {
		Name = "Amount",
		Position = UDim2.fromOffset(56, 10),
		Size = UDim2.new(1, -62, 0, 28),
		TextColor3 = valueColor,
		TextStrokeTransparency = 0,
		ZIndex = 9,
	})
	addTextStroke(val, 2.2)

	Tokens.Label(chip, unitText, 12, "Body", {
		Name = "Unit",
		Position = UDim2.fromOffset(56, 38),
		Size = UDim2.new(1, -62, 0, 18),
		TextColor3 = Color3.fromRGB(216, 232, 248),
		ZIndex = 9,
	})
end

local goldAmount = RewardsConfig.GroupChest.Gold or 50000
local gemsAmount = RewardsConfig.GroupChest.Gems or 2000

makeRewardChip(
	1,
	"GoldChip",
	"Gold",
	"+" .. formatCount(goldAmount),
	"GOLD",
	Color3.fromRGB(78, 52, 18),
	Color3.fromRGB(30, 19, 8),
	COLOR_GOLD,
	COLOR_GOLD_BRIGHT
)

makeRewardChip(
	2,
	"GemsChip",
	"Gems",
	"+" .. formatCount(gemsAmount),
	"GEMS",
	Color3.fromRGB(16, 62, 98),
	Color3.fromRGB(8, 24, 44),
	COLOR_CYAN,
	COLOR_CYAN
)

--============================================================================
-- 3. Section Divider ("HOW TO UNLOCK")
--============================================================================

local divider = New("Frame", {
	Name = "HowToDivider",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 222),
	Size = UDim2.fromOffset(548, 20),
	BackgroundTransparency = 1,
	ZIndex = 5,
}, bodyClip)

New("Frame", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 0, 0.5, 0),
	Size = UDim2.new(0.5, -82, 0, 1),
	BackgroundColor3 = COLOR_GOLD,
	BackgroundTransparency = 0.65,
	BorderSizePixel = 0,
	ZIndex = 5,
}, divider)

New("Frame", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, 0, 0.5, 0),
	Size = UDim2.new(0.5, -82, 0, 1),
	BackgroundColor3 = COLOR_GOLD,
	BackgroundTransparency = 0.65,
	BorderSizePixel = 0,
	ZIndex = 5,
}, divider)

Tokens.Label(divider, "HOW TO UNLOCK", 12, "Title", {
	Size = UDim2.fromScale(1, 1),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = COLOR_GOLD,
	ZIndex = 6,
})

--============================================================================
-- 4. 3 Self-Contained Step Cards
--============================================================================

local stepsRow = New("Frame", {
	Name = "StepsRow",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 248),
	Size = UDim2.fromOffset(548, 130),
	BackgroundTransparency = 1,
	ZIndex = 5,
}, bodyClip)

New("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Top,
	Padding = UDim.new(0, 13),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, stepsRow)

type StepCardRefs = {
	Button: TextButton,
	Rail: UIStroke,
	NumberBg: Frame,
	NumberLabel: TextLabel,
	Arrow: Frame,
	PillBg: Frame,
	PillStroke: UIStroke,
	PillText: TextLabel,
	Stage: Frame,
}

local function makeStepCard(order: number, name: string, titleText: string): StepCardRefs
	local card = New("TextButton", {
		Name = name .. "Tile",
		LayoutOrder = order,
		Size = UDim2.fromOffset(174, 130),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 6,
	}, stepsRow) :: TextButton
	New("UICorner", { CornerRadius = UDim.new(0, 12) }, card)
	New("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.fromRGB(22, 34, 52), Color3.fromRGB(11, 18, 30)),
	}, card)
	addBorderStroke(card, Tokens.Ink, 2.4, 0)

	local inner = New("Frame", {
		Name = "Rail",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		ZIndex = 7,
	}, card)
	New("UICorner", { CornerRadius = UDim.new(0, 10) }, inner)
	local rail = addBorderStroke(inner, Color3.fromRGB(72, 102, 138), 1.4, 0.25)

	-- Top-left step number badge
	local numBg = New("Frame", {
		Name = "StepNum",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = Color3.fromRGB(30, 48, 74),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, card)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, numBg)
	addBorderStroke(numBg, Tokens.Ink, 1.5, 0)

	local numLabel = Tokens.Label(numBg, tostring(order), 12, "Number", {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = COLOR_ICE,
		TextStrokeTransparency = 0.2,
		ZIndex = 10,
	})

	-- Top-right animated downward chevron built from crisp shapes (no missing font glyphs)
	local arrow = New("Frame", {
		Name = "PointerArrow",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 8),
		Size = UDim2.fromOffset(18, 16),
		ZIndex = 10,
	}, card) :: Frame
	shape(arrow, 6, 8, 9, 3.5, COLOR_ARROW_RED, { Rot = 42, Radius = 1.5, Z = 10, Outline = 1.2 })
	shape(arrow, 12, 8, 9, 3.5, COLOR_ARROW_RED, { Rot = -42, Radius = 1.5, Z = 10, Outline = 1.2 })

	-- Center icon stage
	local stage = New("Frame", {
		Name = "IconStage",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 20),
		Size = UDim2.new(1, -20, 0, 56),
		ZIndex = 8,
	}, card)

	-- Card title
	local caption = Tokens.Label(card, titleText, 13, "Title", {
		Name = "Caption",
		Position = UDim2.fromOffset(8, 78),
		Size = UDim2.new(1, -16, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 9,
	})
	addTextStroke(caption, 1.6)

	-- Bottom status pill inside the card
	local pillBg = New("Frame", {
		Name = "StatusPill",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -22, 0, 21),
		BackgroundColor3 = Color3.fromRGB(16, 26, 42),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, card)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, pillBg)
	local pillStroke = addBorderStroke(pillBg, Color3.fromRGB(64, 92, 128), 1.2, 0.3)

	local pillText = Tokens.Label(pillBg, "", 11, "Body", {
		Name = "StatusBadge",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = COLOR_SLATE_MUTED,
		ZIndex = 10,
	})

	return {
		Button = card,
		Rail = rail,
		NumberBg = numBg,
		NumberLabel = numLabel,
		Arrow = arrow,
		PillBg = pillBg,
		PillStroke = pillStroke,
		PillText = pillText,
		Stage = stage,
	}
end

-- Step 1: LIKE THE GAME (sleek mini Roblox vote bar)
local likeCard = makeStepCard(1, "Like", "LIKE THE GAME")
do
	local voteBox = New("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(128, 42),
		BackgroundColor3 = Color3.fromRGB(9, 15, 25),
		BorderSizePixel = 0,
		ZIndex = 8,
	}, likeCard.Stage)
	New("UICorner", { CornerRadius = UDim.new(0, 9) }, voteBox)
	addBorderStroke(voteBox, Color3.fromRGB(48, 70, 98), 1.2, 0.25)

	drawThumbGlyph(voteBox, 28, 16, COLOR_EMERALD_SOFT, false, 9)
	drawThumbGlyph(voteBox, 100, 18, Color3.fromRGB(96, 114, 138), true, 9)

	-- Two-tone vote ratio bar (bright emerald majority + muted tail)
	local barBg = shape(voteBox, 64, 33, 98, 4, Color3.fromRGB(58, 74, 96), { Radius = 2, Z = 9 })
	local barFill = New("Frame", {
		Size = UDim2.fromScale(0.78, 1),
		BackgroundColor3 = COLOR_EMERALD,
		BorderSizePixel = 0,
		ZIndex = 10,
	}, barBg)
	New("UICorner", { CornerRadius = UDim.new(0, 2) }, barFill)
end

-- Step 2: FAVORITE GAME (razor-sharp 5-point gold star + twin sparkles)
local favCard = makeStepCard(2, "Favorite", "FAVORITE GAME")
do
	local starGlow = shape(favCard.Stage, 77, 29, 44, 44, COLOR_GOLD, { Round = true, Z = 8, Trans = 0.84 })
	starGlow.Name = "StarHalo"

	local starText = New("TextLabel", {
		Name = "StarGlyph",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		Size = UDim2.fromOffset(54, 54),
		Font = Enum.Font.GothamBlack,
		TextSize = 46,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "★",
		ZIndex = 9,
	}, favCard.Stage)
	starText:SetAttribute("KeepFont", true)
	New("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), COLOR_GOLD),
	}, starText)
	addTextStroke(starText, 2.4)

	local sp = GrimoireIcons.Create("Spark", 14, favCard.Stage, 10)
	sp.AnchorPoint = Vector2.new(0.5, 0.5)
	sp.Position = UDim2.fromOffset(106, 16)
end

-- Step 3: JOIN COMMUNITY (crisp duo silhouettes + interactive + / check badge)
local joinCard = makeStepCard(3, "Join", "JOIN COMMUNITY")
local joinPlusBadge, joinCheckBadge = drawCommunityGlyph(joinCard.Stage, 77, 29, 9)

--============================================================================
-- 5. Inline Status Line & Bottom CTA Button
--============================================================================

local statusLine = Tokens.Label(bodyClip, "", 12, "Body", {
	Name = "StatusLine",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 384),
	Size = UDim2.new(1, -48, 0, 18),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = COLOR_ERROR,
	ZIndex = 6,
})

local claimBtn = New("TextButton", {
	Name = "ClaimButton",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -16),
	Size = UDim2.fromOffset(396, 50),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	Text = "",
	AutoButtonColor = false,
	ZIndex = 7,
}, bodyClip) :: TextButton
New("UICorner", { CornerRadius = UDim.new(0, 12) }, claimBtn)
local claimGrad = New("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new(COLOR_CLAIM_TOP, COLOR_CLAIM_BOT),
}, claimBtn) :: UIGradient
addBorderStroke(claimBtn, Tokens.Ink, 3, 0)

local claimGloss = New("Frame", {
	Name = "Gloss",
	Position = UDim2.fromOffset(4, 3),
	Size = UDim2.new(1, -8, 0.42, 0),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BackgroundTransparency = 0.80,
	BorderSizePixel = 0,
	ZIndex = 8,
}, claimBtn)
New("UICorner", { CornerRadius = UDim.new(0, 8) }, claimGloss)

local claimRailFrame = New("Frame", {
	Name = "Rail",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(3, 3),
	Size = UDim2.new(1, -6, 1, -6),
	ZIndex = 8,
}, claimBtn)
New("UICorner", { CornerRadius = UDim.new(0, 9) }, claimRailFrame)
local claimRail = addBorderStroke(claimRailFrame, COLOR_CLAIM_RAIL, 1.6, 0.15)

local claimContent = New("Frame", {
	Name = "ClaimContent",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	ZIndex = 9,
}, claimBtn)
New("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	Padding = UDim.new(0, 10),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, claimContent)

local claimCheckIcon = GrimoireIcons.Create("Check", 20, claimContent, 10)
claimCheckIcon.LayoutOrder = 1
claimCheckIcon.Visible = false

local claimLabel = Tokens.Label(claimContent, "CLAIM REWARD!", 23, "Title", {
	Name = "ClaimLabel",
	LayoutOrder = 2,
	Size = UDim2.fromOffset(0, 36),
	AutomaticSize = Enum.AutomaticSize.X,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = Color3.new(1, 1, 1),
	TextStrokeTransparency = 0,
	ZIndex = 10,
})
addTextStroke(claimLabel, 2.4)

--============================================================================
-- Refresh & Interactions
--============================================================================

local function isAlreadyClaimed(): boolean
	local st = RewardsStore.State
	return type(st) == "table" and type(st.GroupChest) == "table" and st.GroupChest.Claimed == true
end

local function styleStepCard(card: StepCardRefs, done: boolean, pillTextStr: string, highlightAction: boolean, hideArrow: boolean)
	card.PillText.Text = pillTextStr
	card.Arrow.Visible = not done and not hideArrow

	if done then
		card.Rail.Color = COLOR_EMERALD
		card.Rail.Transparency = 0.35
		card.NumberBg.BackgroundColor3 = Color3.fromRGB(24, 96, 52)
		card.NumberLabel.TextColor3 = COLOR_EMERALD_SOFT
		card.PillBg.BackgroundColor3 = Color3.fromRGB(16, 52, 34)
		card.PillStroke.Color = COLOR_EMERALD
		card.PillStroke.Transparency = 0.25
		card.PillText.TextColor3 = COLOR_EMERALD_SOFT
	elseif highlightAction then
		card.Rail.Color = COLOR_CYAN
		card.Rail.Transparency = 0.12
		card.NumberBg.BackgroundColor3 = Color3.fromRGB(20, 82, 128)
		card.NumberLabel.TextColor3 = Color3.new(1, 1, 1)
		card.PillBg.BackgroundColor3 = Color3.fromRGB(24, 72, 114)
		card.PillStroke.Color = COLOR_CYAN
		card.PillStroke.Transparency = 0.1
		card.PillText.TextColor3 = COLOR_GOLD_BRIGHT
	else
		card.Rail.Color = Color3.fromRGB(72, 102, 138)
		card.Rail.Transparency = 0.28
		card.NumberBg.BackgroundColor3 = Color3.fromRGB(30, 48, 74)
		card.NumberLabel.TextColor3 = COLOR_ICE
		card.PillBg.BackgroundColor3 = Color3.fromRGB(15, 25, 40)
		card.PillStroke.Color = Color3.fromRGB(64, 92, 128)
		card.PillStroke.Transparency = 0.35
		card.PillText.TextColor3 = COLOR_SLATE_MUTED
	end
end

local function refreshVisuals()
	local claimed = isAlreadyClaimed()
	local inGroup = isLocalInGroup()

	styleStepCard(
		likeCard,
		likeAcknowledged or claimed,
		if claimed then "COMPLETED" elseif likeAcknowledged then "READY ✓" else "ON GAME PAGE",
		false,
		claimed
	)

	styleStepCard(
		favCard,
		favAcknowledged or claimed,
		if claimed then "COMPLETED" elseif favAcknowledged then "READY ✓" else "ON GAME PAGE",
		false,
		claimed
	)

	local joined = inGroup or claimed
	joinPlusBadge.Visible = not joined
	joinCheckBadge.Visible = joined
	styleStepCard(
		joinCard,
		joined,
		if joined then "JOINED ✓" else "TAP TO JOIN",
		not joined,
		claimed
	)

	if claimed then
		claimCheckIcon.Visible = true
		claimLabel.Text = "REWARD CLAIMED"
		claimLabel.TextColor3 = COLOR_EMERALD_SOFT
		claimGrad.Color = ColorSequence.new(COLOR_DONE_TOP, COLOR_DONE_BOT)
		claimRail.Color = COLOR_EMERALD
		claimRail.Transparency = 0.35
		claimGloss.Visible = false
		claimBtn.Active = false
	elseif busy then
		claimCheckIcon.Visible = false
		claimLabel.Text = "VERIFYING..."
		claimLabel.TextColor3 = Color3.new(1, 1, 1)
		claimGrad.Color = ColorSequence.new(Tokens.Intent.Primary.Top, Tokens.Intent.Primary.Bottom)
		claimRail.Color = Tokens.Intent.Primary.Rail
		claimRail.Transparency = 0.15
		claimGloss.Visible = true
		claimBtn.Active = false
	else
		claimCheckIcon.Visible = false
		claimLabel.Text = "CLAIM REWARD!"
		claimLabel.TextColor3 = Color3.new(1, 1, 1)
		claimGrad.Color = ColorSequence.new(COLOR_CLAIM_TOP, COLOR_CLAIM_BOT)
		claimRail.Color = COLOR_CLAIM_RAIL
		claimRail.Transparency = 0.15
		claimGloss.Visible = true
		claimBtn.Active = true
	end
end

local function promptCommunityJoin(): boolean
	local targetId = getTargetGroupId()
	local ok, result = pcall(function()
		return GroupService:PromptJoinAsync(targetId)
	end)
	if ok and (result == Enum.GroupMembershipStatus.Joined or result == Enum.GroupMembershipStatus.AlreadyMember) then
		groupVerifiedLocal = true
		return true
	end
	return isLocalInGroup()
end

likeCard.Button.Activated:Connect(function()
	UIFeel.Sfx("Click")
	likeAcknowledged = true
	statusLine.TextColor3 = COLOR_CYAN
	statusLine.Text = "Tap Thumbs Up on the game's Roblox page to support us!"
	UIFeel.Pop(likeCard.Button, 0.06)
	refreshVisuals()
end)

favCard.Button.Activated:Connect(function()
	UIFeel.Sfx("Click")
	favAcknowledged = true
	statusLine.TextColor3 = COLOR_GOLD_BRIGHT
	statusLine.Text = "Tap the Star on the game's Roblox page to favorite!"
	UIFeel.Pop(favCard.Button, 0.06)
	refreshVisuals()
end)

joinCard.Button.Activated:Connect(function()
	if busy then
		return
	end
	UIFeel.Sfx("Click")
	if isLocalInGroup() then
		statusLine.TextColor3 = COLOR_EMERALD_SOFT
		statusLine.Text = if isAlreadyClaimed()
			then "You're in the community & already claimed this reward!"
			else "You're in the community! Click CLAIM REWARD! below."
		UIFeel.Pop(joinCard.Button, 0.06)
		return
	end

	busy = true
	statusLine.TextColor3 = COLOR_CYAN
	statusLine.Text = "Opening Roblox Community prompt..."
	refreshVisuals()

	task.spawn(function()
		local joined = promptCommunityJoin()
		busy = false
		if joined then
			statusLine.TextColor3 = COLOR_EMERALD_SOFT
			statusLine.Text = "Community joined! Click CLAIM REWARD! to open your chest!"
			UIFeel.Sfx("Reward")
		else
			statusLine.TextColor3 = COLOR_GOLD_BRIGHT
			statusLine.Text = "Join our Roblox Community to unlock the Group Chest!"
		end
		refreshVisuals()
	end)
end)

claimBtn.Activated:Connect(function()
	if busy or isAlreadyClaimed() then
		return
	end
	UIFeel.Sfx("Click")
	busy = true
	statusLine.Text = ""
	refreshVisuals()

	task.spawn(function()
		if not isLocalInGroup() then
			statusLine.TextColor3 = COLOR_CYAN
			statusLine.Text = "Join our Roblox Community to claim!"
			promptCommunityJoin()
			if not gui.Enabled then
				busy = false
				return
			end
		end

		local ok, message = RewardsStore.Request("CLAIM_GROUP_CHEST")
		busy = false
		if not gui.Enabled then
			return
		end

		if ok then
			local cb = activeCallback
			activeCallback = nil
			WindowManager.Close(WINDOW_ID, true)
			if cb then
				cb()
			end
		else
			statusLine.TextColor3 = COLOR_ERROR
			statusLine.Text = message or "Join our Roblox Community & like the game to claim!"
			UIFeel.Sfx("Error")
			UIFeel.Shake(joinCard.Button, 5, 0.35)
			UIFeel.Shake(claimBtn, 4, 0.30)
			refreshVisuals()
		end
	end)
end)

--============================================================================
-- WindowManager lifecycle & Open/Close API
--============================================================================

local function stopAnims()
	if animConn then
		animConn:Disconnect()
		animConn = nil
	end
end

local function closeModal()
	stopAnims()
	gui.Enabled = false
	activeCallback = nil
	busy = false
end

function GroupChestModal.IsOpen(): boolean
	return gui.Enabled
end

function GroupChestModal.Close()
	WindowManager.Close(WINDOW_ID)
end

function GroupChestModal.Open(onClaimed: (() -> ())?)
	if gui.Enabled then
		return
	end
	activeCallback = onClaimed
	statusLine.Text = ""
	WindowManager.CloseAll(WINDOW_ID)
	gui.Enabled = true
	refreshVisuals()
	UIFeel.WindowIn(scale, fit())
	WindowManager.Opened(WINDOW_ID)

	stopAnims()
	if not UIFeel.ReducedMotion() then
		animConn = RunService.RenderStepped:Connect(function(dt: number)
			if not gui.Enabled then
				return
			end
			if sunburst.Parent then
				sunburst.Rotation = (sunburst.Rotation + dt * 20) % 360
			end
			local bob = math.sin(os.clock() * 5.2) * 2.5
			likeCard.Arrow.Position = UDim2.new(1, -8, 0, 8 + bob)
			favCard.Arrow.Position = UDim2.new(1, -8, 0, 8 + bob)
			joinCard.Arrow.Position = UDim2.new(1, -8, 0, 8 + bob)
		end)
	end
end

closeBtn.Activated:Connect(function()
	UIFeel.Sfx("Click")
	WindowManager.Close(WINDOW_ID)
end)

scrim.Activated:Connect(function()
	WindowManager.Close(WINDOW_ID)
end)

RewardsStore.Changed:Connect(function()
	if gui.Enabled then
		refreshVisuals()
	end
end)

WindowManager.Register(WINDOW_ID, {
	Open = GroupChestModal.Open,
	Close = closeModal,
	IsOpen = GroupChestModal.IsOpen,
	Root = function()
		return root
	end,
	HudCurrency = false,
})

return GroupChestModal
