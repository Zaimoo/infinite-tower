--!strict
-- StarterPlayerScripts/UI/AnnouncementModal.client.luau
-- The one-time announcement window (GDD §4.8.1). AnnouncementService sends a returning Master one UPDATE item per
-- UpdateId (NewsRemotes.NewsFeed); this window shows it once the loading screen and the Welcome Back window are gone
-- and no other window is open. It acknowledges the id as it opens (NewsRequest "SEEN_UPDATE").
--
-- Layout: a banner (the configured image, or a drawn one), the title, an optional body, up to three features, the
-- release window, then Join Community (non-members only) and Got it. Every word comes from AnnouncementConfig.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GrimoireIcons = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GrimoireIcons"))

local UI = script.Parent
local CommunityJoin = require(UI:WaitForChild("CommunityJoin"))
local Kit = require(UI:WaitForChild("Kit"))
local ModalFit = require(UI:WaitForChild("ModalFit"))
local UIFeel = require(UI:WaitForChild("UIFeel"))
local WindowManager = require(UI:WaitForChild("WindowManager"))

local Tokens = Kit.Tokens
local New = Tokens.New

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local newsRemotes = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("NewsRemotes")
local feedRemote = newsRemotes:WaitForChild("NewsFeed") :: RemoteEvent
local requestRemote = newsRemotes:WaitForChild("NewsRequest") :: RemoteEvent

local WINDOW_ID = "Announcement"
local WIDTH, HEIGHT = 560, 580
local BANNER_HEIGHT = 210
local GOLD = Color3.fromRGB(245, 216, 138)
local GOLD_DEEP = Color3.fromRGB(198, 146, 48)
local WHITE = Color3.fromRGB(240, 244, 252)
local MUTED = Color3.fromRGB(176, 190, 210)
local VIOLET_TOP = Color3.fromRGB(96, 58, 168)
local VIOLET_BOTTOM = Color3.fromRGB(28, 16, 58)

local function stroke(parent: Instance, color: Color3, thickness: number)
	New("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, parent)
end

local function textStroke(label: TextLabel, thickness: number)
	New("UIStroke", { Color = Tokens.Ink, Thickness = thickness }, label)
end

--== Window ===================================================================================

local gui = New("ScreenGui", {
	Name = "AnnouncementModalGui",
	DisplayOrder = 46,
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
	Name = "AnnouncementRoot",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(WIDTH, HEIGHT),
	Active = true,
	ZIndex = 2,
}, gui) :: Frame
Tokens.Paint(root, Tokens.Surface.Window, 18, 3.5, 0.22)
local scale = New("UIScale", { Scale = 1 }, root) :: UIScale
local fit = ModalFit.Bind(root, scale, WIDTH, HEIGHT, { MaxScale = 1.15 })

local clip = New("Frame", {
	Name = "Clip",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	ClipsDescendants = true,
	ZIndex = 3,
}, root)
New("UICorner", { CornerRadius = UDim.new(0, 18) }, clip)

--== Banner ===================================================================================

local banner = New("Frame", {
	Name = "Banner",
	Size = UDim2.new(1, 0, 0, BANNER_HEIGHT),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ZIndex = 4,
}, clip) :: Frame
New("UIGradient", { Rotation = 90, Color = ColorSequence.new(VIOLET_TOP, VIOLET_BOTTOM) }, banner)

-- The drawn banner: a soft gold glow and two sparkles behind a big title, shown when no image is configured. (No
-- rotated rays: Roblox neither clips nor places rotated children correctly inside a clipped frame.)
local drawn = New("Frame", { Name = "Drawn", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5 }, banner) :: Frame
for i, spec in { { 520, 170, 0.72 }, { 320, 110, 0.6 } } do
	local glow = New("Frame", {
		Name = "Glow_" .. i,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.56),
		Size = UDim2.fromOffset(spec[1], spec[2]),
		BackgroundColor3 = GOLD,
		BackgroundTransparency = spec[3],
		BorderSizePixel = 0,
		ZIndex = 5,
	}, drawn)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, glow)
	-- Fades out toward the sides, so it reads as light rather than a shape.
	New("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, glow)
end
local sparkles: { Frame } = {}
for i, x in { 0.14, 0.86 } do
	local spark = GrimoireIcons.Create("Spark", 34, drawn, 6)
	spark.Name = "Sparkle_" .. i
	spark.AnchorPoint = Vector2.new(0.5, 0.5)
	spark.Position = UDim2.fromScale(x, 0.5)
	table.insert(sparkles, spark)
end
local drawnTitle = Tokens.Label(drawn, "WHAT'S NEXT?", 54, "Title", {
	Name = "DrawnTitle",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.56),
	Size = UDim2.new(1, -40, 0, 64),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = Color3.new(1, 1, 1),
	ZIndex = 7,
})
textStroke(drawnTitle, 4)
New("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), GOLD) }, drawnTitle)

local image = New("ImageLabel", {
	Name = "BannerImage",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	ScaleType = Enum.ScaleType.Crop,
	Visible = false,
	ZIndex = 6,
}, banner) :: ImageLabel

-- Fades the banner's foot into the window so the title below reads as part of it.
local fade = New("Frame", {
	Name = "Fade",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.new(1, 0, 0, 56),
	BackgroundColor3 = Color3.fromRGB(16, 24, 36),
	BorderSizePixel = 0,
	ZIndex = 8,
}, banner)
New("UIGradient", {
	Rotation = 90,
	Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }),
}, fade)

local kicker = New("Frame", {
	Name = "Kicker",
	Position = UDim2.fromOffset(16, 14),
	Size = UDim2.fromOffset(150, 28),
	BackgroundColor3 = Color3.new(1, 1, 1),
	ZIndex = 9,
}, banner)
New("UICorner", { CornerRadius = UDim.new(1, 0) }, kicker)
New("UIGradient", { Rotation = 90, Color = ColorSequence.new(GOLD, GOLD_DEEP) }, kicker)
stroke(kicker, Tokens.Ink, 2.5)
Tokens.Label(kicker, "ANNOUNCEMENT", 14, "Title", {
	Name = "Label",
	Size = UDim2.fromScale(1, 1),
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = Tokens.Ink,
	ZIndex = 10,
})

local closeBtn = New("TextButton", {
	Name = "CloseButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -14, 0, 12),
	Size = UDim2.fromOffset(40, 40),
	Text = "",
	AutoButtonColor = false,
	ZIndex = 10,
}, banner) :: TextButton
Tokens.Paint(closeBtn, Tokens.Intent.Danger, 10, 2.2)
local closeIcon = GrimoireIcons.Create("Close", 18, closeBtn, 11)
closeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
closeIcon.Position = UDim2.fromScale(0.5, 0.5)

--== Body =====================================================================================

local body = New("Frame", {
	Name = "Body",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(28, BANNER_HEIGHT - 6),
	Size = UDim2.new(1, -56, 1, -(BANNER_HEIGHT - 6) - 86),
	ZIndex = 9,
}, clip) :: Frame
New("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, body)

local titleLabel = Tokens.Label(body, "", 28, "Title", {
	Name = "Title",
	LayoutOrder = 1,
	Size = UDim2.new(1, 0, 0, 36),
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.new(1, 1, 1),
	TextScaled = true,
	ZIndex = 10,
})
New("UITextSizeConstraint", { MaxTextSize = 28, MinTextSize = 16 }, titleLabel)
textStroke(titleLabel, 2.4)
New("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), GOLD) }, titleLabel)

local bodyLabel = Tokens.Label(body, "", 15, "Body", {
	Name = "BodyText",
	LayoutOrder = 2,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextColor3 = MUTED,
	ZIndex = 10,
})

local featureList = New("Frame", {
	Name = "Features",
	LayoutOrder = 3,
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	ZIndex = 10,
}, body) :: Frame
New("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, featureList)

local windowPill = New("Frame", {
	Name = "Window",
	LayoutOrder = 4,
	Size = UDim2.fromOffset(0, 30),
	AutomaticSize = Enum.AutomaticSize.X,
	BackgroundColor3 = Color3.fromRGB(46, 36, 20),
	ZIndex = 10,
}, body) :: Frame
New("UICorner", { CornerRadius = UDim.new(1, 0) }, windowPill)
stroke(windowPill, GOLD, 2)
New("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, windowPill)
local windowLabel = Tokens.Label(windowPill, "", 15, "Title", {
	Name = "Label",
	Size = UDim2.fromScale(0, 1),
	AutomaticSize = Enum.AutomaticSize.X,
	TextColor3 = GOLD,
	ZIndex = 11,
})

local function featureRow(text: string, order: number)
	local row = New("Frame", {
		Name = "Feature_" .. order,
		LayoutOrder = order,
		BackgroundColor3 = Color3.fromRGB(22, 32, 50),
		Size = UDim2.new(1, 0, 0, 38),
		ZIndex = 10,
	}, featureList)
	New("UICorner", { CornerRadius = UDim.new(0, 10) }, row)
	stroke(row, Color3.fromRGB(71, 95, 126), 1.5)
	local stud = New("Frame", {
		Name = "Stud",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 20, 0.5, 0),
		Size = UDim2.fromOffset(12, 12),
		Rotation = 45,
		BackgroundColor3 = GOLD,
		ZIndex = 11,
	}, row)
	stroke(stud, Tokens.Ink, 1.5)
	local label = Tokens.Label(row, text, 17, "Title", {
		Name = "Label",
		Position = UDim2.fromOffset(38, 0),
		Size = UDim2.new(1, -48, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = WHITE,
		TextScaled = true,
		ZIndex = 11,
	})
	New("UITextSizeConstraint", { MaxTextSize = 17, MinTextSize = 11 }, label)
end

--== Buttons ==================================================================================

local buttons = New("Frame", {
	Name = "Buttons",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -22),
	Size = UDim2.new(1, -56, 0, 50),
	BackgroundTransparency = 1,
	ZIndex = 9,
}, clip)
New("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	Padding = UDim.new(0, 12),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, buttons)

local joinBusy = false
local joinButton: any
joinButton = Kit.Button.Create(buttons, {
	Name = "JoinCommunity",
	Text = "Join Community",
	Intent = "Travel",
	Size = "M",
	Width = UDim.new(0.5, -6),
	LayoutOrder = 1,
	ZIndex = 10,
	OnActivate = function()
		if joinBusy then return end
		joinBusy = true
		task.spawn(function()
			local result = CommunityJoin.Prompt()
			joinBusy = false
			if result == "JOINED" then
				Kit.Notify.Push("success", "Community joined|Claim the Group Chest at your fortress")
				joinButton.Instance.Visible = false
			elseif result == "PENDING" then
				Kit.Notify.Push("info", "Request sent|Claim the chest once it's accepted")
			elseif result == "FAILED" then
				Kit.Notify.Push("warn", "Prompt unavailable|Try again in a moment")
			end
		end)
	end,
})

Kit.Button.Create(buttons, {
	Name = "GotIt",
	Text = "Got it!",
	Intent = "Primary",
	Size = "M",
	Width = UDim.new(0.5, -6),
	LayoutOrder = 2,
	ZIndex = 10,
	OnActivate = function()
		WindowManager.Close(WINDOW_ID)
	end,
})

--== Showing ==================================================================================

local function render(item: any)
	titleLabel.Text = if type(item.Title) == "string" and item.Title ~= "" then item.Title else "What's next"
	local bodyText = if type(item.Body) == "string" then item.Body else ""
	bodyLabel.Text = bodyText
	bodyLabel.Visible = bodyText ~= ""
	for _, child in featureList:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	local features = if type(item.Features) == "table" then item.Features else {}
	for i, feature in features do
		if i > 3 then break end
		if type(feature) == "string" then featureRow(feature, i) end
	end
	featureList.Visible = #features > 0
	local window = if type(item.Window) == "string" then item.Window else ""
	windowLabel.Text = window
	windowPill.Visible = window ~= ""
	local bannerImage = if type(item.BannerImage) == "string" then item.BannerImage else ""
	image.Image = bannerImage
	image.Visible = bannerImage ~= ""
	drawn.Visible = bannerImage == ""
end

local spinConn: RBXScriptConnection? = nil -- sparkle bob while open

local function close()
	gui.Enabled = false
	if spinConn then
		spinConn:Disconnect()
		spinConn = nil
	end
end

local function open(item: any)
	render(item)
	WindowManager.CloseAll(WINDOW_ID)
	gui.Enabled = true
	UIFeel.WindowIn(scale, fit())
	WindowManager.Opened(WINDOW_ID)
	UIFeel.Sfx("Reward")
	requestRemote:FireServer("SEEN_UPDATE", item.UpdateId)
	if not UIFeel.ReducedMotion() and drawn.Visible then
		-- The sparkles bob gently out of step.
		spinConn = RunService.RenderStepped:Connect(function()
			local t = os.clock()
			for i, spark in sparkles do
				spark.Position = UDim2.new(spark.Position.X.Scale, 0, 0.5, math.sin(t * 2.4 + i * 1.7) * 5)
			end
		end)
	end
	task.spawn(function()
		joinButton.Instance.Visible = not CommunityJoin.IsMember()
	end)
end

closeBtn.Activated:Connect(function()
	UIFeel.Sfx("Click")
	WindowManager.Close(WINDOW_ID)
end)
scrim.Activated:Connect(function()
	WindowManager.Close(WINDOW_ID)
end)

WindowManager.Register(WINDOW_ID, {
	Open = open,
	Close = close,
	IsOpen = function() return gui.Enabled end,
	Root = function() return root end,
	HudCurrency = false,
})

-- Same gate as the Welcome Back window (OfflineRewardModal): the join loading screen sets ClientLoaded as it fades.
local function waitForClientLoaded()
	local waited = 0
	while player:GetAttribute("ClientLoaded") ~= true and (player:GetAttribute("PlotAssignState") == "QUEUED" or waited < 30) do
		local dt = task.wait(0.1)
		if player:GetAttribute("PlotAssignState") ~= "QUEUED" then
			waited += dt
		end
	end
end

-- Waits for a quiet screen: no window open (Welcome Back included) for a moment, so the announcement comes after it
-- rather than on top of whatever the player is doing. Gives up waiting after a few minutes and shows anyway at the
-- next quiet moment.
local function waitForQuietScreen()
	local quietFor = 0
	while quietFor < 1.2 do
		local dt = task.wait(0.2)
		quietFor = if WindowManager.IsAnyOpen() then 0 else quietFor + dt
	end
end

local pendingId: string? = nil
feedRemote.OnClientEvent:Connect(function(item: any)
	if type(item) ~= "table" or item.Kind ~= "UPDATE" or type(item.UpdateId) ~= "string" then return end
	if pendingId == item.UpdateId then return end
	pendingId = item.UpdateId
	task.spawn(function()
		waitForClientLoaded()
		task.wait(1.5) -- the Welcome Back window opens on its own event, just after loading
		waitForQuietScreen()
		if pendingId ~= item.UpdateId then return end -- a newer announcement replaced this one
		pendingId = nil
		if player:GetAttribute("Settings_ShowNews") == false then return end
		open(item)
	end)
end)
