--!strict
-- StarterPlayerScripts/UI/NewsFeedController.client.luau
-- Server-wide headlines (docs/first-session-and-social-plan.md B0, B1, B3).
--   NewsFeed: one headline at a time (the server paces them, NewsRules.MIN_GAP), shown for
--     NewsRules.SHOW_SECONDS under the toast band, with the Master's headshot. A bounty headline
--     counts down and offers Hunt. Settings > Server News (Settings_ShowNews) hides the banner.
--     A big pull also raises a light column over that Master's Summoning Altar.
--   Hunt (on a bounty headline) asks the server to travel to the thief's floor (it checks everything,
--     NewsService).
--   UPDATE items (GDD §4.8.1) are not headlines: AnnouncementModal opens its window for them.
--   The weekly Top Thieves / Top Hunters boards (B6) are a world board in the Hall of Masters
--     (ServerScriptService/Core/NotorietyBoard), not HUD.
-- Decorative only: the server decides everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GildedGrimoire = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local NewsRules = require(ReplicatedStorage.Shared.Util:WaitForChild("NewsRules"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("NewsRemotes")
local feedRemote = remotes:WaitForChild("NewsFeed") :: RemoteEvent
local requestRemote = remotes:WaitForChild("NewsRequest") :: RemoteEvent

local GOLD = Color3.fromRGB(255, 214, 120)
local BLOOD = Color3.fromRGB(235, 80, 80)
local INK = Color3.fromRGB(6, 10, 16)
local PANEL = Color3.fromRGB(11, 16, 24)

local gui = Instance.new("ScreenGui")
gui.Name = "NewsFeed"
gui.ResetOnSpawn = false
gui.DisplayOrder = 30 -- under first-session moments (40) and windows
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, font: Font, size: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color
	b.FontFace = GildedGrimoire.Fonts.Title
	b.Text = text
	b.TextSize = 14
	b.TextColor3 = INK
	b.Parent = parent
	corner(b, 6)
	return b
end

-- Headshots, fetched once per Master (never for server-run rivals, whose ids are negative).
local headshots: { [number]: string } = {}
local function headshot(userId: number?): string
	if not userId or userId <= 0 then return "" end
	local cached = headshots[userId]
	if cached then return cached end
	local ok, url = pcall(function()
		return (Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size60x60))
	end)
	headshots[userId] = if ok and url then url else ""
	return headshots[userId]
end

local function clock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function hunt(thiefUserId: number?)
	if thiefUserId then requestRemote:FireServer("HUNT", thiefUserId) end
end

--== Headline banner ==========================================================================

local banner = Instance.new("Frame")
banner.Name = "Banner"
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0.18, 36) -- under the toast band and the floor bar
banner.Size = UDim2.fromOffset(440, 64)
banner.BackgroundColor3 = PANEL
banner.BackgroundTransparency = 0.12
banner.Visible = false
banner.Parent = gui
corner(banner, 10)
local bannerStroke = Instance.new("UIStroke")
bannerStroke.Color = GOLD
bannerStroke.Thickness = 1.5
bannerStroke.Transparency = 0.2
bannerStroke.Parent = banner
local bannerScale = Instance.new("UISizeConstraint")
bannerScale.MaxSize = Vector2.new(440, 64)
bannerScale.Parent = banner

local avatar = Instance.new("ImageLabel")
avatar.Name = "Avatar"
avatar.BackgroundColor3 = INK
avatar.Position = UDim2.fromOffset(8, 8)
avatar.Size = UDim2.fromOffset(48, 48)
avatar.Parent = banner
corner(avatar, 24)

local headlineLabel = label(banner, GildedGrimoire.Fonts.Title, 17, GOLD)
headlineLabel.Name = "Headline"
headlineLabel.Position = UDim2.fromOffset(66, 9)
headlineLabel.Size = UDim2.new(1, -150, 0, 24)
local detailLabel = label(banner, GildedGrimoire.Fonts.Body, 13, Color3.fromRGB(238, 244, 251))
detailLabel.Name = "Detail"
detailLabel.Position = UDim2.fromOffset(66, 35)
detailLabel.Size = UDim2.new(1, -150, 0, 20)

local huntButton = button(banner, "HUNT", BLOOD)
huntButton.Name = "Hunt"
huntButton.AnchorPoint = Vector2.new(1, 0.5)
huntButton.Position = UDim2.new(1, -10, 0.5, 0)
huntButton.Size = UDim2.fromOffset(72, 32)
huntButton.Visible = false

local current: any = nil
local shownUntil = 0
local function showHeadline(item: any)
	if player:GetAttribute("Settings_ShowNews") == false then return end
	current = item
	local headline, detail = NewsRules.Format(item)
	headlineLabel.Text = headline
	detailLabel.Text = detail
	avatar.Image = headshot(item.ActorUserId)
	local spec = NewsRules.Kinds[item.Kind]
	local canHunt = spec ~= nil and spec.Hunt == true and item.ActorUserId ~= player.UserId
	huntButton.Visible = canHunt
	bannerStroke.Color = if spec and spec.Hunt then BLOOD else GOLD
	shownUntil = os.clock() + NewsRules.SHOW_SECONDS + (if canHunt then 3 else 0)
	banner.Visible = true
	if UIFeel.ReducedMotion() then
		banner.Position = UDim2.new(0.5, 0, 0.18, 36)
	else
		banner.Position = UDim2.new(0.5, 0, 0.18, 16)
		TweenService:Create(banner, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.5, 0, 0.18, 36) }):Play()
	end
end
huntButton.Activated:Connect(function()
	if current then hunt(current.ActorUserId) end
end)

-- A big pull lights a column over the puller's Summoning Altar for everyone in the hub to see.
local function lightColumn(userId: number?)
	if not userId or userId <= 0 then return end
	local plots = Workspace:FindFirstChild("WaitingRoomPlots")
	if not plots then return end
	for _, plot in plots:GetChildren() do
		if plot:GetAttribute("OwnerUserId") == userId then
			local altar = plot:FindFirstChild("Building_Summoning", true)
			if altar and altar:IsA("Model") then
				local base = altar:GetPivot().Position
				local column = Instance.new("Part")
				column.Name = "NewsLightColumn"
				column.Anchored, column.CanCollide, column.CanQuery, column.CanTouch, column.CastShadow = true, false, false, false, false
				column.Shape = Enum.PartType.Cylinder
				column.Material = Enum.Material.Neon
				column.Color = GOLD
				column.Transparency = 0.25
				column.Size = Vector3.new(220, 4, 4)
				column.CFrame = CFrame.new(base + Vector3.new(0, 110, 0)) * CFrame.Angles(0, 0, math.rad(90))
				local glow = Instance.new("PointLight")
				glow.Color, glow.Brightness, glow.Range = GOLD, 3, 30
				glow.Parent = column
				column.Parent = Workspace
				TweenService:Create(column, TweenInfo.new(7, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{ Transparency = 1, Size = Vector3.new(220, 1, 1) }):Play()
				task.delay(7.2, function() column:Destroy() end)
			end
			return
		end
	end
end

feedRemote.OnClientEvent:Connect(function(item: any)
	if type(item) ~= "table" or type(item.Kind) ~= "string" or item.Kind == "UPDATE" then return end
	showHeadline(item)
	if item.Kind == "BIG_PULL" then lightColumn(item.ActorUserId) end
end)

--== Clocks ===================================================================================

task.spawn(function()
	while true do
		task.wait(0.5)
		local now, serverNow = os.clock(), Workspace:GetServerTimeNow()
		if banner.Visible then
			if now >= shownUntil or player:GetAttribute("Settings_ShowNews") == false then
				banner.Visible = false
				current = nil
			elseif current and current.EndsAt then
				local _, detail = NewsRules.Format(current)
				detailLabel.Text = string.format("%s · %s", detail, clock(current.EndsAt - serverNow))
			end
		end
	end
end)
