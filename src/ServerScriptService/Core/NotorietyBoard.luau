--!strict
-- ServerScriptService/Core/NotorietyBoard.luau
-- The Notoriety board in the Hall of Masters (GDD §6.1): this week's Top Thieves and Top Hunters side by
-- side on a gothic notice board beside the leaderboard monuments (HubLayout.NotorietyBoardCFrame).
-- NotorietyService builds it once and calls Render with every board read (LeaderboardRules cadence).
-- Names are Roblox display names and the rest is server-chosen, so nothing here needs text filtering.
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HubLayout = require(ReplicatedStorage.Shared.Config.HubLayout)
local WorldSignStyle = require(ReplicatedStorage.Shared.Util.WorldSignStyle)

local NotorietyBoard = {}

local PANEL_SIZE = Vector3.new(13, 9.6, 0.4)
local PANEL_BOTTOM = 2.6
local POST_WIDTH = 1.1
local PIXELS_PER_STUD = 50
local MAX_DISTANCE = 110
local ROWS = 10
local ROW_HEIGHT = 30

local INK = WorldSignStyle.Ink
local SLATE = Color3.fromRGB(38, 40, 52)
local SLATE_DARK = Color3.fromRGB(24, 24, 34)
local GOLD = Color3.fromRGB(214, 172, 88)
local GOLD_BRIGHT = Color3.fromRGB(255, 220, 128)
local BLOOD = Color3.fromRGB(240, 96, 96)
local WARM_GLOW = Color3.fromRGB(255, 186, 96)
local WHITE = Color3.fromRGB(240, 236, 228)
local MUTED = Color3.fromRGB(160, 170, 190)

type Column = { Rows: Frame, Accent: Color3, Unit: string, Empty: string }

local columns: { [string]: Column } = {}

local function part(props: { [string]: any }): BasePart
	local p = Instance.new(props.ClassName or "Part") :: BasePart
	props.ClassName = nil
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

local function label(parent: Instance, text: string, size: number, color: Color3, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font or WorldSignStyle.Fonts.Subtitle
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color
	l.TextTruncate = Enum.TextTruncate.AtEnd
	stroke(l, INK, 2)
	l.Parent = parent
	return l
end

-- Posts on plinths, a slate panel framed in gold, a gabled cap and two lanterns.
local function buildFrame(origin: CFrame, parent: Instance): BasePart
	local model = Instance.new("Model")
	model.Name = "NotorietyBoard"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	local centreY = PANEL_BOTTOM + PANEL_SIZE.Y / 2
	local topY = PANEL_BOTTOM + PANEL_SIZE.Y
	local postX = PANEL_SIZE.X / 2 + POST_WIDTH / 2
	local postHeight = topY + 1.4
	for i, side in { -1, 1 } do
		local x = side * postX
		part({ Name = "Plinth_" .. i, Size = Vector3.new(1.8, 1.1, 1.8), CFrame = origin * CFrame.new(x, 0.35, 0),
			Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = model })
		part({ Name = "Post_" .. i, Size = Vector3.new(POST_WIDTH, postHeight, POST_WIDTH), CFrame = origin * CFrame.new(x, postHeight / 2, 0),
			Color = SLATE, Material = Enum.Material.Slate, Parent = model })
		for j, y in { 1.2, topY - 0.4 } do
			part({ Name = "PostBand_" .. i .. "_" .. j, Size = Vector3.new(POST_WIDTH + 0.16, 0.22, POST_WIDTH + 0.16),
				CFrame = origin * CFrame.new(x, y, 0), Color = GOLD, Material = Enum.Material.Metal, CanCollide = false, Parent = model })
		end
		part({ Name = "PostCap_" .. i, Size = Vector3.new(1.5, 0.45, 1.5), CFrame = origin * CFrame.new(x, postHeight + 0.22, 0),
			Color = SLATE_DARK, Material = Enum.Material.Slate, CanCollide = false, Parent = model })
		local orb = part({ Name = "Lantern_" .. i, Shape = Enum.PartType.Ball, Size = Vector3.new(0.8, 0.8, 0.8),
			CFrame = origin * CFrame.new(x, postHeight + 0.85, 0), Color = WARM_GLOW, Material = Enum.Material.Neon,
			CanCollide = false, CanQuery = false, CanTouch = false, Parent = model })
		if i == 1 then
			local light = Instance.new("PointLight")
			light.Color, light.Brightness, light.Range, light.Shadows = WARM_GLOW, 1.2, 18, false
			light.Parent = orb
		end
	end

	local panel = part({ Name = "Panel", Size = PANEL_SIZE, CFrame = origin * CFrame.new(0, centreY, 0),
		Color = SLATE_DARK, Material = Enum.Material.Slate, Parent = model })
	part({ Name = "TrimTop", Size = Vector3.new(PANEL_SIZE.X + 0.3, 0.3, 0.6), CFrame = origin * CFrame.new(0, topY + 0.15, 0),
		Color = GOLD, Material = Enum.Material.Metal, CanCollide = false, Parent = model })
	part({ Name = "TrimBottom", Size = Vector3.new(PANEL_SIZE.X + 0.3, 0.3, 0.6), CFrame = origin * CFrame.new(0, PANEL_BOTTOM - 0.15, 0),
		Color = GOLD, Material = Enum.Material.Metal, CanCollide = false, Parent = model })

	-- Gabled cap: a lintel and two pitched slabs meeting over the centre.
	local lintelY = postHeight + 0.2
	part({ Name = "Lintel", Size = Vector3.new(PANEL_SIZE.X + POST_WIDTH * 2 + 0.8, 0.6, 1.6), CFrame = origin * CFrame.new(0, lintelY, 0),
		Color = SLATE, Material = Enum.Material.Slate, CanCollide = false, Parent = model })
	local pitch = math.rad(18)
	local slabLength = (PANEL_SIZE.X / 2 + POST_WIDTH + 0.6) / math.cos(pitch)
	for i, side in { -1, 1 } do
		local cx = side * slabLength * math.cos(pitch) / 2
		local cy = lintelY + 0.45 + slabLength * math.sin(pitch) / 2
		part({ Name = "Roof_" .. i, Size = Vector3.new(slabLength, 0.45, 2.0),
			CFrame = origin * CFrame.new(cx, cy, 0) * CFrame.Angles(0, 0, -side * pitch),
			Color = SLATE_DARK, Material = Enum.Material.Slate, CanCollide = false, Parent = model })
	end
	part({ Name = "RoofFinial", Shape = Enum.PartType.Ball, Size = Vector3.new(0.7, 0.7, 0.7),
		CFrame = origin * CFrame.new(0, lintelY + 0.75 + slabLength * math.sin(pitch), 0),
		Color = GOLD, Material = Enum.Material.Metal, CanCollide = false, Parent = model })

	local glow = Instance.new("SurfaceLight")
	glow.Face, glow.Color, glow.Brightness, glow.Range, glow.Angle, glow.Shadows = Enum.NormalId.Front, GOLD_BRIGHT, 0.5, 8, 70, false
	glow.Parent = panel

	model.PrimaryPart = panel
	model.Parent = parent
	return panel
end

local function buildColumn(card: Frame, key: string, title: string, accent: Color3, x: number, unit: string, empty: string)
	local col = Instance.new("Frame")
	col.Name = key
	col.BackgroundColor3 = INK
	col.BackgroundTransparency = 0.35
	col.Position = UDim2.new(x, if x == 0 then 14 else 7, 0, 88)
	col.Size = UDim2.new(0.5, -21, 1, -102)
	col.Parent = card
	corner(col, 12)
	stroke(col, accent, 2, true)

	local header = label(col, title, 24, accent, WorldSignStyle.Fonts.Title)
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 38)

	local rows = Instance.new("Frame")
	rows.Name = "Rows"
	rows.BackgroundTransparency = 1
	rows.Position = UDim2.fromOffset(8, 40)
	rows.Size = UDim2.new(1, -16, 1, -46)
	rows.Parent = col
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 2)
	layout.Parent = rows

	columns[key] = { Rows = rows, Accent = accent, Unit = unit, Empty = empty }
end

local function row(column: Column, entry: any, order: number)
	local frame = Instance.new("Frame")
	frame.Name = "Rank_" .. order
	frame.LayoutOrder = order
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	frame.Parent = column.Rows

	local rank = label(frame, tostring(order), 20, if order <= 3 then column.Accent else MUTED, WorldSignStyle.Fonts.Number)
	rank.Size = UDim2.new(0, 28, 1, 0)

	local userId = tonumber(entry.UserId) or 0
	local face = Instance.new("ImageLabel")
	face.BackgroundColor3 = INK
	face.Position = UDim2.fromOffset(32, 2)
	face.Size = UDim2.fromOffset(ROW_HEIGHT - 4, ROW_HEIGHT - 4)
	face.Image = if userId > 0 then string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48", userId) else ""
	face.Parent = frame
	corner(face, (ROW_HEIGHT - 4) // 2)

	local name = label(frame, tostring(entry.Name or "Master"), 18, WHITE)
	name.Position = UDim2.fromOffset(64, 0)
	name.Size = UDim2.new(1, -150, 1, 0)
	name.TextXAlignment = Enum.TextXAlignment.Left

	local value = label(frame, string.format("%d %s", tonumber(entry.Value) or 0, column.Unit), 18, column.Accent, WorldSignStyle.Fonts.Number)
	value.AnchorPoint = Vector2.new(1, 0)
	value.Position = UDim2.fromScale(1, 0)
	value.Size = UDim2.new(0, 84, 1, 0)
	value.TextXAlignment = Enum.TextXAlignment.Right
end

local function fill(column: Column?, entries: any)
	if not column then return end
	for _, child in column.Rows:GetChildren() do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local list = if type(entries) == "table" then entries else {}
	local shown = 0
	for _, entry in list do
		if shown >= ROWS then break end
		if type(entry) == "table" then
			shown += 1
			row(column, entry, shown)
		end
	end
	if shown == 0 then
		local l = label(column.Rows, column.Empty, 18, MUTED)
		l.Size = UDim2.new(1, 0, 0, ROW_HEIGHT * 2)
		l.TextWrapped = true
	end
end

-- Builds the board once, empty until the first read.
function NotorietyBoard.Build()
	if next(columns) then return end
	local panel = buildFrame(HubLayout.NotorietyBoardCFrame(), Workspace)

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
	stroke(card, GOLD, 4, true)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(Color3.fromRGB(44, 30, 40), Color3.fromRGB(14, 12, 22))
	gradient.Parent = card

	local title = label(card, "NOTORIETY", 44, GOLD_BRIGHT, WorldSignStyle.Fonts.Title)
	title.Name = "Title"
	title.Position = UDim2.fromOffset(0, 8)
	title.Size = UDim2.new(1, 0, 0, 48)
	local subtitle = label(card, "This week's most wanted and their hunters · resets Monday (UTC)", 17, MUTED)
	subtitle.Name = "Subtitle"
	subtitle.Position = UDim2.fromOffset(16, 56)
	subtitle.Size = UDim2.new(1, -32, 0, 24)

	buildColumn(card, "Thieves", "TOP THIEVES", BLOOD, 0, "stolen", "No thefts yet this week")
	buildColumn(card, "Hunters", "TOP HUNTERS", GOLD_BRIGHT, 0.5, "claimed", "No bounties claimed yet this week")
	NotorietyBoard.Render(nil)
end

-- Redraws both columns from NotorietyService's { Week, Thieves, Hunters } (nil draws them empty).
function NotorietyBoard.Render(boards: any)
	local b = if type(boards) == "table" then boards else {}
	fill(columns.Thieves, b.Thieves)
	fill(columns.Hunters, b.Hunters)
end

return NotorietyBoard
