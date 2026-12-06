--!strict
-- ReplicatedStorage/Shared/Util/WorldSignStyle.luau
-- Unified modern bold RPG badge system for Hub landmarks, stations, and Plot facility titles.
-- Uses large, clean world-scaled (stud-sized) rounded badges with FredokaOne typography,
-- vibrant domain accent borders, crisp rounded ink outlines, and smooth distance fade budgets
-- so titles are immediately readable up close without cluttering the distant Hub skyline.

export type ThemeSpec = {
	BgTop: Color3,
	BgBottom: Color3,
	Accent: Color3,
	TitleTop: Color3,
	TitleBottom: Color3,
	SubText: Color3,
	Kicker: string?,
}

export type DistanceBudget = {
	MaxDistance: number,
	FadeStart: number,
	CompactThreshold: number,
}

export type PlaqueOptions = {
	Name: string,
	Adornee: Instance,
	Parent: Instance,
	Theme: string,
	Title: string,
	Subtitle: string?,
	Kicker: string?,
	StudsWidth: number,
	StudsHeight: number,
	StudsOffsetWorldSpace: Vector3?,
	MaxDistance: number,
	AlwaysOnTop: boolean?,
	IconElement: GuiObject?,
	TitleName: string?,
	SubtitleName: string?,
}

export type PlaqueHandles = {
	Billboard: BillboardGui,
	Canvas: CanvasGroup,
	Plaque: Frame,
	AccentRail: UIStroke,
	CrownBar: Frame,
	LeftPip: Frame?,
	RightPip: Frame?,
	KickerLabel: TextLabel?,
	TitleLabel: TextLabel,
	SubtitleLabel: TextLabel,
	StatusBand: Frame,
}

local WorldSignStyle = {}

local INK = Color3.fromRGB(8, 12, 20)
local CARD_TOP = Color3.fromRGB(26, 36, 54)
local CARD_BOT = Color3.fromRGB(14, 20, 32)
local WHITE_BRIGHT = Color3.fromRGB(255, 255, 255)
local GOLD_SOFT = Color3.fromRGB(255, 232, 152)
local SUB_WHITE = Color3.fromRGB(238, 244, 255)

WorldSignStyle.Ink = INK

local function loadEnumFont(enumFont: Enum.Font): Font
	local ok, f = pcall(function()
		return Font.fromEnum(enumFont)
	end)
	if ok and f then
		return f
	end
	return (enumFont :: any)
end

local function loadFamilyFont(family: string, weight: Enum.FontWeight, fallback: Enum.Font): Font
	local ok, f = pcall(function()
		return Font.new("rbxasset://fonts/families/" .. family .. ".json", weight)
	end)
	if ok and f then
		return f
	end
	return loadEnumFont(fallback)
end

-- Bold, friendly, high-readability typography matching the game's HUD (FredokaOne + GothamSSm).
WorldSignStyle.Fonts = table.freeze({
	Title = loadEnumFont(Enum.Font.FredokaOne),
	Subtitle = loadEnumFont(Enum.Font.FredokaOne),
	Kicker = loadFamilyFont("GothamSSm", Enum.FontWeight.ExtraBold, Enum.Font.FredokaOne),
	Number = loadEnumFont(Enum.Font.FredokaOne),
})

WorldSignStyle.Themes = table.freeze({
	Raid = table.freeze({
		BgTop = Color3.fromRGB(36, 24, 56),
		BgBottom = Color3.fromRGB(18, 12, 32),
		Accent = Color3.fromRGB(196, 136, 255),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(238, 214, 255),
		SubText = Color3.fromRGB(255, 234, 158),
		Kicker = nil,
	}),
	Reforge = table.freeze({
		BgTop = Color3.fromRGB(42, 30, 22),
		BgBottom = Color3.fromRGB(20, 14, 10),
		Accent = Color3.fromRGB(255, 178, 64),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(255, 224, 156),
		SubText = Color3.fromRGB(255, 236, 188),
		Kicker = nil,
	}),
	GroupChest = table.freeze({
		BgTop = Color3.fromRGB(20, 40, 64),
		BgBottom = Color3.fromRGB(12, 22, 38),
		Accent = Color3.fromRGB(82, 212, 255),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(190, 240, 255),
		SubText = Color3.fromRGB(255, 228, 128),
		Kicker = nil,
	}),
	Market = table.freeze({
		BgTop = CARD_TOP,
		BgBottom = CARD_BOT,
		Accent = Color3.fromRGB(248, 204, 92),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = GOLD_SOFT,
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	TrainingGrounds = table.freeze({
		BgTop = Color3.fromRGB(44, 24, 32),
		BgBottom = Color3.fromRGB(22, 12, 18),
		Accent = Color3.fromRGB(255, 112, 108),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(255, 206, 198),
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	GuardPost = table.freeze({
		BgTop = Color3.fromRGB(20, 42, 36),
		BgBottom = Color3.fromRGB(11, 24, 20),
		Accent = Color3.fromRGB(86, 228, 148),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(196, 255, 220),
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	Blacksmith = table.freeze({
		BgTop = Color3.fromRGB(46, 28, 20),
		BgBottom = Color3.fromRGB(22, 14, 10),
		Accent = Color3.fromRGB(255, 156, 68),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(255, 220, 174),
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	ThePit = table.freeze({
		BgTop = Color3.fromRGB(36, 24, 54),
		BgBottom = Color3.fromRGB(18, 12, 30),
		Accent = Color3.fromRGB(192, 134, 255),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(232, 206, 255),
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	Summoning = table.freeze({
		BgTop = Color3.fromRGB(18, 38, 64),
		BgBottom = Color3.fromRGB(10, 22, 38),
		Accent = Color3.fromRGB(68, 198, 255),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(194, 238, 255),
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	GodsBlessing = table.freeze({
		BgTop = Color3.fromRGB(42, 36, 22),
		BgBottom = Color3.fromRGB(22, 18, 12),
		Accent = Color3.fromRGB(255, 224, 96),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = Color3.fromRGB(255, 244, 184),
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
	Landmark = table.freeze({
		BgTop = CARD_TOP,
		BgBottom = CARD_BOT,
		Accent = Color3.fromRGB(240, 202, 108),
		TitleTop = WHITE_BRIGHT,
		TitleBottom = GOLD_SOFT,
		SubText = SUB_WHITE,
		Kicker = nil,
	}),
} :: { [string]: ThemeSpec })

-- Distance budgets (studs): signs never cut across the distant Hub skyline.
WorldSignStyle.Budgets = table.freeze({
	RaidCalm = table.freeze({ MaxDistance = 124, FadeStart = 88, CompactThreshold = 56 }),
	RaidOpen = table.freeze({ MaxDistance = 152, FadeStart = 108, CompactThreshold = 74 }),
	Reforge = table.freeze({ MaxDistance = 136, FadeStart = 90, CompactThreshold = 58 }),
	GroupChest = table.freeze({ MaxDistance = 72, FadeStart = 48, CompactThreshold = 34 }),
	PlotFacility = table.freeze({ MaxDistance = 108, FadeStart = 76, CompactThreshold = 46 }),
} :: { [string]: DistanceBudget })

function WorldSignStyle.GetTheme(key: string?): ThemeSpec
	if key and WorldSignStyle.Themes[key] then
		return WorldSignStyle.Themes[key]
	end
	return WorldSignStyle.Themes.Landmark
end

-- Smoothstep opacity curve in [0, 1] for CanvasGroup.GroupTransparency (0 = fully visible, 1 = hidden).
function WorldSignStyle.DistanceTransparency(distance: number, fadeStart: number, maxDistance: number): number
	if distance <= fadeStart then
		return 0
	end
	if distance >= maxDistance or maxDistance <= fadeStart then
		return 1
	end
	local t = (distance - fadeStart) / (maxDistance - fadeStart)
	return t * t * (3 - 2 * t)
end

-- Applies a crisp rounded dark ink UIStroke and clears Roblox's jagged 1px legacy TextStroke.
function WorldSignStyle.ApplyTextOutline(label: TextLabel, thickness: number?, transparency: number?)
	label.TextStrokeTransparency = 1
	local existing = label:FindFirstChild("SignTextInk") :: UIStroke?
	local stroke = existing or Instance.new("UIStroke")
	stroke.Name = "SignTextInk"
	stroke.Color = INK
	stroke.Thickness = thickness or 2.8
	stroke.Transparency = transparency or 0.04
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Parent = label
end

-- Recolors a badge's accent border and highlight bar (e.g. Raid boss accent color).
function WorldSignStyle.SetAccent(root: Instance, color: Color3)
	local rail = root:FindFirstChild("AccentRail", true)
	if rail and rail:IsA("UIStroke") then
		rail.Color = color
	end
	for _, name in { "CrownBar", "Kicker" } do
		local found = root:FindFirstChild(name, true)
		if found then
			if found:IsA("Frame") then
				found.BackgroundColor3 = color
			elseif found:IsA("TextLabel") then
				found.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.25)
			end
		end
	end
end

-- Builds a large, clean, bold rounded floating sign BillboardGui (matching the game's HUD style).
function WorldSignStyle.BuildBillboardPlaque(opts: PlaqueOptions): PlaqueHandles
	local theme = WorldSignStyle.GetTheme(opts.Theme)
	local kickerText = if opts.Kicker ~= nil then opts.Kicker else theme.Kicker
	local hasKicker = kickerText ~= nil and kickerText ~= ""
	local hasSubtitle = opts.Subtitle ~= nil and opts.Subtitle ~= ""

	local billboard = Instance.new("BillboardGui")
	billboard.Name = opts.Name
	billboard.Adornee = opts.Adornee
	billboard.Size = UDim2.fromScale(opts.StudsWidth, opts.StudsHeight)
	billboard.SizeOffset = Vector2.new(0, 0.5)
	if opts.StudsOffsetWorldSpace then
		billboard.StudsOffsetWorldSpace = opts.StudsOffsetWorldSpace
	end
	billboard.MaxDistance = opts.MaxDistance
	billboard.AlwaysOnTop = opts.AlwaysOnTop == true
	billboard.LightInfluence = 0
	billboard.ClipsDescendants = false
	billboard.ResetOnSpawn = false
	billboard:SetAttribute("WorldSignPlaque", true)
	billboard:SetAttribute("WorldSignTheme", opts.Theme)

	local canvas = Instance.new("CanvasGroup")
	canvas.Name = "SignCanvas"
	canvas.Size = UDim2.fromScale(1, 1)
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.GroupTransparency = 0
	canvas.Parent = billboard

	-- Clean modern rounded pill card with vibrant accent rim
	local plaque = Instance.new("Frame")
	plaque.Name = "Plaque"
	plaque.AnchorPoint = Vector2.new(0.5, 0.5)
	plaque.Position = UDim2.fromScale(0.5, 0.5)
	plaque.Size = UDim2.fromScale(0.95, 0.90)
	plaque.BackgroundColor3 = Color3.new(1, 1, 1)
	plaque.BackgroundTransparency = 0.20
	plaque.BorderSizePixel = 0
	plaque.ClipsDescendants = true
	plaque.Parent = canvas

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.28, 0)
	corner.Parent = plaque

	local bgGrad = Instance.new("UIGradient")
	bgGrad.Rotation = 90
	bgGrad.Color = ColorSequence.new(theme.BgTop, theme.BgBottom)
	bgGrad.Parent = plaque

	local accentRail = Instance.new("UIStroke")
	accentRail.Name = "AccentRail"
	accentRail.Color = theme.Accent
	accentRail.Thickness = 3.2
	accentRail.Transparency = 0.08
	accentRail.LineJoinMode = Enum.LineJoinMode.Round
	accentRail.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	accentRail.Parent = plaque

	-- Clean glossy top accent bar
	local crownBar = Instance.new("Frame")
	crownBar.Name = "CrownBar"
	crownBar.AnchorPoint = Vector2.new(0.5, 0)
	crownBar.Position = UDim2.fromScale(0.5, 0)
	crownBar.Size = UDim2.new(1, 0, 0.08, 0)
	crownBar.BackgroundColor3 = theme.Accent
	crownBar.BackgroundTransparency = 0.25
	crownBar.BorderSizePixel = 0
	crownBar.ZIndex = 2
	crownBar.Parent = plaque

	-- Inner content container
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.AnchorPoint = Vector2.new(0.5, 0.5)
	content.Position = UDim2.fromScale(0.5, 0.52)
	content.Size = UDim2.fromScale(0.92, 0.84)
	content.BackgroundTransparency = 1
	content.ClipsDescendants = true
	content.ZIndex = 3
	content.Parent = plaque

	local kickerLabel: TextLabel? = nil
	if hasKicker then
		local k = Instance.new("TextLabel")
		k.Name = "Kicker"
		k.BackgroundTransparency = 1
		k.Position = UDim2.fromScale(0.02, 0.0)
		k.Size = UDim2.fromScale(0.96, 0.22)
		k.FontFace = WorldSignStyle.Fonts.Kicker
		k.Text = string.upper(kickerText :: string)
		k.TextColor3 = theme.Accent:Lerp(Color3.new(1, 1, 1), 0.30)
		k.TextScaled = true
		k.TextWrapped = true
		k:SetAttribute("Grimoire", true)
		k:SetAttribute("KeepFont", true)
		WorldSignStyle.ApplyTextOutline(k, 1.8, 0.15)
		k.ZIndex = 4
		k.Parent = content
		kickerLabel = k
	end

	-- Large, bold primary Title row (gets maximum vertical share so text is big and easy to read)
	local titleTop = if hasKicker then 0.20 elseif hasSubtitle then 0.03 else 0.08
	local titleHeight = if hasKicker then 0.44 elseif hasSubtitle then 0.58 else 0.84
	local titleRow = Instance.new("Frame")
	titleRow.Name = "TitleRow"
	titleRow.BackgroundTransparency = 1
	titleRow.Position = UDim2.fromScale(0.02, titleTop)
	titleRow.Size = UDim2.fromScale(0.96, titleHeight)
	titleRow.ZIndex = 4
	titleRow.Parent = content

	local title = Instance.new("TextLabel")
	title.Name = opts.TitleName or "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 1)
	title.FontFace = WorldSignStyle.Fonts.Title
	title.Text = opts.Title
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextScaled = true
	title.TextWrapped = true
	title.TextXAlignment = Enum.TextXAlignment.Center
	title:SetAttribute("Grimoire", true)
	title:SetAttribute("KeepFont", true)
	WorldSignStyle.ApplyTextOutline(title, 3.0, 0.02)

	local titleGrad = Instance.new("UIGradient")
	titleGrad.Name = "TitleGradient"
	titleGrad.Rotation = 90
	titleGrad.Color = ColorSequence.new(theme.TitleTop, theme.TitleBottom)
	titleGrad.Parent = title
	title.Parent = titleRow

	-- Clean readable bottom subtitle row (no tight nested border shrinking the font)
	local statusBand = Instance.new("Frame")
	statusBand.Name = "StatusBand"
	statusBand.AnchorPoint = Vector2.new(0.5, 1)
	statusBand.Position = UDim2.fromScale(0.5, 0.99)
	statusBand.Size = UDim2.fromScale(0.96, 0.36)
	statusBand.BackgroundColor3 = Color3.fromRGB(8, 12, 22)
	statusBand.BackgroundTransparency = 0.52
	statusBand.BorderSizePixel = 0
	statusBand.ClipsDescendants = true
	statusBand.Visible = hasSubtitle
	statusBand.ZIndex = 4
	statusBand.Parent = content

	local bandCorner = Instance.new("UICorner")
	bandCorner.CornerRadius = UDim.new(0.40, 0)
	bandCorner.Parent = statusBand

	local subtitle = Instance.new("TextLabel")
	subtitle.Name = opts.SubtitleName or "Subtitle"
	subtitle.BackgroundTransparency = 1
	subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
	subtitle.Position = UDim2.fromScale(0.5, 0.5)
	subtitle.Size = UDim2.fromScale(0.94, 0.88)
	subtitle.FontFace = WorldSignStyle.Fonts.Subtitle
	subtitle.Text = opts.Subtitle or ""
	subtitle.TextColor3 = theme.SubText
	subtitle.TextScaled = true
	subtitle.TextWrapped = true
	subtitle:SetAttribute("Grimoire", true)
	subtitle:SetAttribute("KeepFont", true)
	WorldSignStyle.ApplyTextOutline(subtitle, 2.2, 0.08)
	subtitle.Parent = statusBand

	billboard.Parent = opts.Parent

	return {
		Billboard = billboard,
		Canvas = canvas,
		Plaque = plaque,
		AccentRail = accentRail,
		CrownBar = crownBar,
		LeftPip = nil,
		RightPip = nil,
		KickerLabel = kickerLabel,
		TitleLabel = title,
		SubtitleLabel = subtitle,
		StatusBand = statusBand,
	}
end

-- Builds a clean, bold, high-contrast SurfaceGui nameplate (for SouthGate, signposts, arches, plot gates).
function WorldSignStyle.BuildSurfacePlaque(
	part: BasePart,
	face: Enum.NormalId,
	titleText: string,
	subtitleText: string?,
	accentColor: Color3?,
	pixelsPerStud: number?
): SurfaceGui
	local accent = accentColor or GOLD_SOFT
	local gui = Instance.new("SurfaceGui")
	gui.Name = "ArchitecturalPlaque_" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud or 48
	gui.LightInfluence = 0.12
	gui.AlwaysOnTop = false

	local bg = Instance.new("Frame")
	bg.Name = "Plate"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.new(1, 1, 1)
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new(CARD_TOP, CARD_BOT)
	grad.Parent = bg

	local borderFrame = Instance.new("Frame")
	borderFrame.Name = "AccentFrame"
	borderFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	borderFrame.Position = UDim2.fromScale(0.5, 0.5)
	borderFrame.Size = UDim2.new(1, -10, 1, -10)
	borderFrame.BackgroundTransparency = 1
	borderFrame.Parent = bg

	local frameCorner = Instance.new("UICorner")
	frameCorner.CornerRadius = UDim.new(0.18, 0)
	frameCorner.Parent = borderFrame

	local borderStroke = Instance.new("UIStroke")
	borderStroke.Color = accent
	borderStroke.Thickness = 3.5
	borderStroke.Transparency = 0.08
	borderStroke.LineJoinMode = Enum.LineJoinMode.Round
	borderStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	borderStroke.Parent = borderFrame

	local hasSub = subtitleText ~= nil and subtitleText ~= ""
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, if hasSub then 0.37 else 0.5)
	title.Size = UDim2.fromScale(0.92, if hasSub then 0.58 else 0.78)
	title.FontFace = WorldSignStyle.Fonts.Title
	title.Text = titleText
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextScaled = true
	title.TextWrapped = true
	title:SetAttribute("Grimoire", true)
	title:SetAttribute("KeepFont", true)
	WorldSignStyle.ApplyTextOutline(title, 3.2, 0.03)

	local tGrad = Instance.new("UIGradient")
	tGrad.Rotation = 90
	tGrad.Color = ColorSequence.new(WHITE_BRIGHT, accent:Lerp(WHITE_BRIGHT, 0.35))
	tGrad.Parent = title
	title.Parent = borderFrame

	if hasSub then
		local sub = Instance.new("TextLabel")
		sub.Name = "Subtitle"
		sub.BackgroundTransparency = 1
		sub.AnchorPoint = Vector2.new(0.5, 0.5)
		sub.Position = UDim2.fromScale(0.5, 0.78)
		sub.Size = UDim2.fromScale(0.88, 0.30)
		sub.FontFace = WorldSignStyle.Fonts.Subtitle
		sub.Text = subtitleText :: string
		sub.TextColor3 = SUB_WHITE
		sub.TextScaled = true
		sub.TextWrapped = true
		sub:SetAttribute("Grimoire", true)
		sub:SetAttribute("KeepFont", true)
		WorldSignStyle.ApplyTextOutline(sub, 2.0, 0.10)
		sub.Parent = borderFrame
	end

	gui.Parent = part
	return gui
end

return WorldSignStyle
