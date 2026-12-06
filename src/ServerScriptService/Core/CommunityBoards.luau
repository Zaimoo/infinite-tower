--!strict
-- ServerScriptService/Core/CommunityBoards.luau
-- The two small boards beside every Group Chest (GDD §4.8.1), built by RewardsService with the chests:
-- * Community board: "JOIN OUR COMMUNITY" with a CommunityBoardPrompt (F). The client
--   (Rendering/CommunityBoardController) runs the same Roblox join prompt as the Group Chest window.
-- * "What's next?" board: the live announcement (AnnouncementConfig via AnnouncementService's ReplicatedStorage
--   attributes). It redraws whenever an Announce_* attribute changes and disappears while Announce_Visible is false.
-- The words are designer-authored, never player text, so they need no filtering.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnnouncementConfig = require(ReplicatedStorage.Shared.Config.AnnouncementConfig)
local AnnouncementRules = require(ReplicatedStorage.Shared.Util.AnnouncementRules)
local HubLayout = require(ReplicatedStorage.Shared.Config.HubLayout)
local WorldSignStyle = require(ReplicatedStorage.Shared.Util.WorldSignStyle)

local CommunityBoards = {}

CommunityBoards.COMMUNITY_TAG = "CommunityBoard"
CommunityBoards.WHATS_NEXT_TAG = "WhatsNextBoard"

local PANEL_SIZE = Vector3.new(6.2, 4.4, 0.35)
local PANEL_BOTTOM = 2.0
local PIXELS_PER_STUD = 60
local MAX_DISTANCE = 80

local INK = WorldSignStyle.Ink
local WOOD = Color3.fromRGB(58, 40, 30)
local SLATE = Color3.fromRGB(24, 22, 32)
local GOLD = Color3.fromRGB(214, 172, 88)
local GOLD_BRIGHT = Color3.fromRGB(255, 220, 128)
local CYAN = Color3.fromRGB(82, 212, 255)
local WHITE = Color3.fromRGB(240, 244, 252)
local MUTED = Color3.fromRGB(176, 186, 204)

type Theme = { Accent: Color3, Top: Color3, Bottom: Color3 }
local COMMUNITY_THEME: Theme = { Accent = CYAN, Top = Color3.fromRGB(20, 40, 64), Bottom = Color3.fromRGB(10, 18, 32) }
local WHATS_NEXT_THEME: Theme = { Accent = GOLD_BRIGHT, Top = Color3.fromRGB(46, 32, 60), Bottom = Color3.fromRGB(18, 12, 28) }

local chestOrigins: { CFrame } = {}
local parentOf: Instance? = nil
local whatsNextModels: { Model } = {}
local watching = false
local redrawQueued = false

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number, contextual: boolean?)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	if contextual then s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual end
	s.Parent = parent
end

-- Text shrinks to fit its box (down to MIN_TEXT) instead of clipping, so long Config text stays whole.
local MIN_TEXT = 11
local function fit(l: TextLabel, size: number)
	l.TextScaled = true
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = size
	c.MinTextSize = MIN_TEXT
	c.Parent = l
end

local function text(parent: Instance, name: string, value: string, size: number, color: Color3, y: number, height: number, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = UDim2.new(0, 22, 0, y)
	l.Size = UDim2.new(1, -44, 0, height)
	l.FontFace = font or WorldSignStyle.Fonts.Subtitle
	l.Text = value
	l.TextColor3 = color
	l.TextWrapped = true
	fit(l, size)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextYAlignment = Enum.TextYAlignment.Center
	stroke(l, INK, 2)
	l.Parent = parent
	return l
end

-- Posts, a slate panel with gold trim, and an empty SurfaceGui canvas on the panel's front (-Z) face.
local function buildFrame(name: string, origin: CFrame, parent: Instance, theme: Theme): (Model, Part, Frame)
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	local centreY = PANEL_BOTTOM + PANEL_SIZE.Y / 2
	for i, x in { -1, 1 } do
		part({
			Name = "Post_" .. i, Size = Vector3.new(0.45, centreY + PANEL_SIZE.Y / 2 + 0.4, 0.45),
			CFrame = origin * CFrame.new(x * (PANEL_SIZE.X / 2 + 0.05), (centreY + PANEL_SIZE.Y / 2 + 0.4) / 2, 0.3),
			Color = WOOD, Material = Enum.Material.Wood, Parent = model,
		})
	end
	local panel = part({
		Name = "Panel", Size = PANEL_SIZE, CFrame = origin * CFrame.new(0, centreY, 0),
		Color = SLATE, Material = Enum.Material.Slate, Parent = model,
	})
	part({
		Name = "TrimTop", Size = Vector3.new(PANEL_SIZE.X + 0.9, 0.32, 0.7),
		CFrame = origin * CFrame.new(0, centreY + PANEL_SIZE.Y / 2 + 0.16, 0.1),
		Color = GOLD, Material = Enum.Material.Metal, CanCollide = false, Parent = model,
	})
	part({
		Name = "TrimBottom", Size = Vector3.new(PANEL_SIZE.X + 0.3, 0.22, 0.55),
		CFrame = origin * CFrame.new(0, PANEL_BOTTOM - 0.11, 0.05),
		Color = GOLD, Material = Enum.Material.Metal, CanCollide = false, Parent = model,
	})
	model.PrimaryPart = panel

	local gui = Instance.new("SurfaceGui")
	gui.Name = "BoardGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS_PER_STUD
	gui.LightInfluence = 0.15
	gui.Brightness = 1.3
	gui.MaxDistance = MAX_DISTANCE
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = panel

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.Position = UDim2.fromOffset(6, 6)
	card.Size = UDim2.new(1, -12, 1, -12)
	card.Parent = gui
	corner(card, 18)
	stroke(card, theme.Accent, 4, true)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(theme.Top, theme.Bottom)
	gradient.Parent = card

	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Front
	light.Color = theme.Accent
	light.Brightness = 0.6
	light.Range = 6
	light.Angle = 70
	light.Shadows = false
	light.Parent = panel

	model.Parent = parent
	return model, panel, card
end

local function buildCommunity(origin: CFrame, parent: Instance, index: number)
	local model, panel, card = buildFrame(if index == 1 then "CommunityBoard" else "CommunityBoard_Plot_" .. index, origin, parent, COMMUNITY_THEME)
	text(card, "Title", "JOIN OUR COMMUNITY", 34, CYAN, 16, 44, WorldSignStyle.Fonts.Title)
	text(card, "Line1", "Get rewards and follow game updates.", 22, WHITE, 70, 54)
	text(card, "Line2", "Visit the experience page for more news.", 18, MUTED, 128, 44)

	local button = Instance.new("Frame")
	button.Name = "JoinButton"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.new(0.5, 0, 1, -18)
	button.Size = UDim2.new(0.72, 0, 0, 48)
	button.BackgroundColor3 = Color3.new(1, 1, 1)
	button.Parent = card
	corner(button, 12)
	stroke(button, INK, 3, true)
	local buttonGradient = Instance.new("UIGradient")
	buttonGradient.Rotation = 90
	buttonGradient.Color = ColorSequence.new(Color3.fromRGB(120, 230, 255), Color3.fromRGB(36, 150, 220))
	buttonGradient.Parent = button
	local buttonText = text(button, "Label", "JOIN COMMUNITY", 26, WHITE, 0, 48, WorldSignStyle.Fonts.Title)
	buttonText.Position = UDim2.fromOffset(0, 0)
	buttonText.Size = UDim2.fromScale(1, 1)

	local anchor = Instance.new("Attachment")
	anchor.Name = "PromptAnchor"
	anchor.Position = Vector3.new(0, -PANEL_SIZE.Y / 2 + 0.6, -0.6)
	anchor.Parent = panel
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CommunityBoardPrompt"
	prompt.ActionText = "Join Community"
	prompt.ObjectText = "Community Board"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor

	CollectionService:AddTag(model, CommunityBoards.COMMUNITY_TAG)
end

-- Clears and redraws a What's next card from the live announcement.
local function drawWhatsNext(card: Frame, announcement: AnnouncementRules.Announcement)
	for _, child in card:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local headline, features, window = AnnouncementRules.BoardLines(announcement)
	text(card, "Title", "WHAT'S NEXT?", 36, GOLD_BRIGHT, 12, 44, WorldSignStyle.Fonts.Title)
	text(card, "Headline", headline, 22, WHITE, 56, 30)

	local list = Instance.new("Frame")
	list.Name = "Features"
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromOffset(34, 92)
	list.Size = UDim2.new(1, -68, 0, 108)
	list.Parent = card
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 2)
	layout.Parent = list
	for i, feature in features do
		local row = Instance.new("TextLabel")
		row.Name = "Feature_" .. i
		row.LayoutOrder = i
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 34)
		row.FontFace = WorldSignStyle.Fonts.Subtitle
		row.Text = "• " .. feature
		row.TextColor3 = WHITE
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextWrapped = true
		fit(row, 20)
		stroke(row, INK, 2)
		row.Parent = list
	end

	local footerY = 204
	if window then
		text(card, "Window", window, 18, GOLD_BRIGHT, footerY, 22)
		footerY += 24
	end
	text(card, "Footer", "Follow our Roblox community for updates.", 16, MUTED, footerY, 22)
end

local function buildWhatsNext(origin: CFrame, parent: Instance, index: number, announcement: AnnouncementRules.Announcement)
	local model, _, card = buildFrame(if index == 1 then "WhatsNextBoard" else "WhatsNextBoard_Plot_" .. index, origin, parent, WHATS_NEXT_THEME)
	drawWhatsNext(card, announcement)
	CollectionService:AddTag(model, CommunityBoards.WHATS_NEXT_TAG)
	table.insert(whatsNextModels, model)
end

local function boardOrigin(chest: CFrame, spot: { X: number, Z: number, Yaw: number }): CFrame
	return chest * CFrame.new(spot.X, 0, spot.Z) * CFrame.Angles(0, math.rad(spot.Yaw), 0)
end

-- Brings every What's next board in line with the announcement: built, redrawn or removed.
function CommunityBoards.RefreshWhatsNext()
	local parent = parentOf
	if not parent then return end
	local announcement = AnnouncementRules.Current()
	if not announcement.Visible then
		for _, model in whatsNextModels do model:Destroy() end
		table.clear(whatsNextModels)
		return
	end
	if #whatsNextModels == 0 then
		for i, chest in chestOrigins do
			buildWhatsNext(boardOrigin(chest, HubLayout.CommunityBoards.WhatsNext), parent, i, announcement)
		end
		return
	end
	for _, model in whatsNextModels do
		local panel = model:FindFirstChild("Panel")
		local gui = panel and panel:FindFirstChild("BoardGui")
		local card = gui and gui:FindFirstChild("Card")
		if card and card:IsA("Frame") then drawWhatsNext(card, announcement) end
	end
end

local function watchAnnouncement()
	if watching then return end
	watching = true
	for key in AnnouncementConfig.Keys do
		ReplicatedStorage:GetAttributeChangedSignal(AnnouncementConfig.AttributeName(key)):Connect(function()
			if redrawQueued then return end
			redrawQueued = true
			task.defer(function()
				redrawQueued = false
				CommunityBoards.RefreshWhatsNext()
			end)
		end)
	end
end

-- (Re)builds both boards beside each chest. `chests` are the chests' origins in the order RewardsService built them
-- (Plot_1 first). Old boards under `parent` are removed first.
function CommunityBoards.Build(parent: Instance, chests: { CFrame })
	for _, child in parent:GetChildren() do
		if CollectionService:HasTag(child, CommunityBoards.COMMUNITY_TAG) or CollectionService:HasTag(child, CommunityBoards.WHATS_NEXT_TAG) then
			child:Destroy()
		end
	end
	table.clear(whatsNextModels)
	chestOrigins = table.clone(chests)
	parentOf = parent
	for i, chest in chestOrigins do
		buildCommunity(boardOrigin(chest, HubLayout.CommunityBoards.Community), parent, i)
	end
	CommunityBoards.RefreshWhatsNext()
	watchAnnouncement()
end

return CommunityBoards
