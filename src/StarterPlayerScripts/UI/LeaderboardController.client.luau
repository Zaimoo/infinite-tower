--!strict
-- StarterPlayerScripts/UI/LeaderboardController.client.luau
-- 1:1 replica of the native Roblox CoreGui PlayerList ("People" panel):
-- - Permanently disables default CoreGui PlayerList so Roblox never renders a duplicate leaderboard
-- - Opts out of TextReadability (NoTextReadability = true) to keep crisp Regular-weight BuilderSans
--   with zero bolding and zero text outline, matching Roblox's native leaderboard typography
-- - Exact header-to-row column alignment, top-right margins, spacing, and slide animation
-- - Exposes _G.SetCustomLeaderboardVisible / _G.ToggleCustomLeaderboard for HUD topbar toggle

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- 1. Permanently disable default Roblox CoreGui PlayerList so no duplicate leaderboard ever appears
local function disableCorePlayerList()
	pcall(function()
		if StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList) then
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end
	end)
end

task.spawn(function()
	for _ = 1, 15 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end)
		if ok then
			break
		end
		task.wait(0.25)
	end
	-- Keep guarding briefly during client boot in case another init script touches CoreGui
	for _ = 1, 10 do
		task.wait(0.5)
		disableCorePlayerList()
	end
end)

-- 2. Number formatting helper (compact K/M/B/T for high Endgame Power values)
local function formatPower(val: number?): string
	local n = tonumber(val) or 0
	if n <= 0 then
		return "0"
	end
	if n >= 1e12 then
		local s = string.format("%.1fT", n / 1e12)
		return s:gsub("%.0T", "T")
	elseif n >= 1e9 then
		local s = string.format("%.1fB", n / 1e9)
		return s:gsub("%.0B", "B")
	elseif n >= 1e6 then
		local s = string.format("%.1fM", n / 1e6)
		return s:gsub("%.0M", "M")
	elseif n >= 1e3 then
		local s = string.format("%.1fK", n / 1e3)
		return s:gsub("%.0K", "K")
	else
		return tostring(math.floor(n))
	end
end

-- Exact native Roblox PlayerList font: BuilderSans Regular (never bold, no outline)
local ROBLOX_PLAYERLIST_FONT = Font.new(
	"rbxasset://fonts/families/BuilderSans.json",
	Enum.FontWeight.Regular,
	Enum.FontStyle.Normal
)

local function styleRobloxText(label: TextLabel, size: number, transparency: number, xAlign: Enum.TextXAlignment)
	label:SetAttribute("NoTextReadability", true)
	label:SetAttribute("KeepFont", true)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextTransparency = transparency
	label.TextStrokeTransparency = 1
	label.TextSize = size
	label.FontFace = ROBLOX_PLAYERLIST_FONT
	label.TextXAlignment = xAlign
	label.TextYAlignment = Enum.TextYAlignment.Center
end

-- 3. ScreenGui Container
local oldGui = PlayerGui:FindFirstChild("CustomLeaderboardGui")
if oldGui then
	oldGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CustomLeaderboardGui"
screenGui:SetAttribute("NoTextReadability", true)
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 8
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
if _G.IsModalFocusMode and _G.IsModalFocusMode() then
	screenGui.Enabled = false
end

-- 4. Main Leaderboard Card (Exact native Roblox PlayerList geometry & column alignment)
local CARD_WIDTH = 316
local DISMISS_BAR_HEIGHT = 20
local TITLE_BAR_HEIGHT = 22
local HEADER_TOTAL_HEIGHT = DISMISS_BAR_HEIGHT + TITLE_BAR_HEIGHT -- 42px
local ROW_HEIGHT = 44 -- 43px content + 1px hairline divider
local LEFT_PAD = 16
local AVATAR_SIZE = 22
local NAME_START_X = LEFT_PAD + AVATAR_SIZE + 10 -- 48px
local NAME_COL_WIDTH = 176
local FLOOR_COL_X = NAME_COL_WIDTH
local FLOOR_COL_WIDTH = 64
local POWER_COL_X = FLOOR_COL_X + FLOOR_COL_WIDTH -- 240
local POWER_COL_WIDTH = CARD_WIDTH - POWER_COL_X - 8 -- 68 (clean 8px right margin)

local modal = Instance.new("Frame")
modal.Name = "LeaderboardModal"
modal.AnchorPoint = Vector2.new(1, 0)
modal.Size = UDim2.fromOffset(CARD_WIDTH, HEADER_TOTAL_HEIGHT + ROW_HEIGHT + 4)
modal.BackgroundColor3 = Color3.fromRGB(25, 27, 29)
modal.BackgroundTransparency = 0.2
modal.BorderSizePixel = 0
modal.ClipsDescendants = true
modal.Parent = screenGui

local modalCorner = Instance.new("UICorner")
modalCorner.CornerRadius = UDim.new(0, 8)
modalCorner.Parent = modal

-- Dismiss Button (Exact native Roblox thin X at top-left)
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn:SetAttribute("NoTextReadability", true)
closeBtn:SetAttribute("NoFeel", true)
closeBtn.Size = UDim2.fromOffset(28, 24)
closeBtn.Position = UDim2.fromOffset(0, 0)
closeBtn.BackgroundTransparency = 1
closeBtn.Text = ""
closeBtn.AutoButtonColor = false
closeBtn.Parent = modal

local closeIcon = Instance.new("ImageLabel")
closeIcon.Name = "CloseIcon"
closeIcon.Size = UDim2.fromOffset(11, 11)
closeIcon.Position = UDim2.fromOffset(10, 7)
closeIcon.BackgroundTransparency = 1
closeIcon.Image = "rbxasset://textures/ui/InspectMenu/x.png"
closeIcon.ImageColor3 = Color3.fromRGB(255, 255, 255)
closeIcon.ImageTransparency = 0.1
closeIcon.Parent = closeBtn

closeBtn.MouseEnter:Connect(function()
	closeIcon.ImageTransparency = 0
end)
closeBtn.MouseLeave:Connect(function()
	closeIcon.ImageTransparency = 0.1
end)

-- TitleBar Row (People | Floor | Power — exact column X alignment with player rows!)
local header = Instance.new("Frame")
header.Name = "Header"
header.Position = UDim2.fromOffset(0, DISMISS_BAR_HEIGHT)
header.Size = UDim2.new(1, 0, 0, TITLE_BAR_HEIGHT)
header.BackgroundTransparency = 1
header.Parent = modal

local peopleHeader = Instance.new("TextLabel")
peopleHeader.Name = "PeopleHeader"
peopleHeader.Position = UDim2.fromOffset(LEFT_PAD, 0)
peopleHeader.Size = UDim2.new(0, NAME_COL_WIDTH - LEFT_PAD, 1, 0)
peopleHeader.Text = "People"
styleRobloxText(peopleHeader, 14, 0.28, Enum.TextXAlignment.Left)
peopleHeader.Parent = header

local floorHeader = Instance.new("TextLabel")
floorHeader.Name = "FloorHeader"
floorHeader.Position = UDim2.fromOffset(FLOOR_COL_X, 0)
floorHeader.Size = UDim2.new(0, FLOOR_COL_WIDTH, 1, 0)
floorHeader.Text = "Floor"
styleRobloxText(floorHeader, 14, 0.28, Enum.TextXAlignment.Center)
floorHeader.Parent = header

local powerHeader = Instance.new("TextLabel")
powerHeader.Name = "PowerHeader"
powerHeader.Position = UDim2.fromOffset(POWER_COL_X, 0)
powerHeader.Size = UDim2.new(0, POWER_COL_WIDTH, 1, 0)
powerHeader.Text = "Power"
styleRobloxText(powerHeader, 14, 0.28, Enum.TextXAlignment.Center)
powerHeader.Parent = header

-- 5. Scrolling Player List (Zero horizontal offset so every stat column aligns 1:1 with headers!)
local scrollList = Instance.new("ScrollingFrame")
scrollList.Name = "PlayerScrollList"
scrollList.Position = UDim2.fromOffset(0, HEADER_TOTAL_HEIGHT)
scrollList.Size = UDim2.new(1, 0, 1, -HEADER_TOTAL_HEIGHT - 2)
scrollList.BackgroundTransparency = 1
scrollList.BorderSizePixel = 0
scrollList.ScrollBarThickness = 4
scrollList.ScrollBarImageColor3 = Color3.fromRGB(255, 255, 255)
scrollList.ScrollBarImageTransparency = 0.65
scrollList.CanvasSize = UDim2.new(0, 0, 0, 0)
scrollList.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollList.Parent = modal

local listLayout = Instance.new("UIListLayout")
listLayout.Name = "ListLayout"
listLayout.FillDirection = Enum.FillDirection.Vertical
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 0)
listLayout.Parent = scrollList

local function updateModalHeight(playerCount: number)
	local count = math.max(1, playerCount)
	local targetH = math.clamp(HEADER_TOTAL_HEIGHT + count * ROW_HEIGHT + 4, HEADER_TOTAL_HEIGHT + ROW_HEIGHT + 4, 360)
	modal.Size = UDim2.fromOffset(CARD_WIDTH, targetH)
end

-- 6. Player Tracking & Row Building
type PlayerRowData = {
	Frame: Frame,
	Divider: Frame,
	Player: Player,
	FloorLabel: TextLabel,
	PowerLabel: TextLabel,
	FloorValue: number,
	PowerValue: number,
	Connections: { [string]: RBXScriptConnection },
}

local playerRows: { [Player]: PlayerRowData } = {}

local function refreshSorting()
	local entries: { PlayerRowData } = {}
	for _, row in pairs(playerRows) do
		table.insert(entries, row)
	end

	table.sort(entries, function(a, b)
		if a.FloorValue ~= b.FloorValue then
			return a.FloorValue > b.FloorValue
		end
		if a.PowerValue ~= b.PowerValue then
			return a.PowerValue > b.PowerValue
		end
		return a.Player.Name < b.Player.Name
	end)

	local total = #entries
	for order, row in ipairs(entries) do
		row.Frame.LayoutOrder = order
		row.Divider.Visible = order < total
	end

	updateModalHeight(total)
end

local function createPlayerRow(player: Player): PlayerRowData
	local isLocal = player == LocalPlayer
	local baseBgTransparency = if isLocal then 0.94 else 1

	local row = Instance.new("Frame")
	row.Name = `Row_{player.UserId}`
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	row.BackgroundTransparency = baseBgTransparency
	row.BorderSizePixel = 0
	row.Parent = scrollList

	row.MouseEnter:Connect(function()
		row.BackgroundTransparency = 0.90
	end)
	row.MouseLeave:Connect(function()
		row.BackgroundTransparency = baseBgTransparency
	end)

	-- Circular Avatar Headshot aligned cleanly under People header left edge
	local avatar = Instance.new("ImageLabel")
	avatar.Name = "Avatar"
	avatar.Size = UDim2.fromOffset(AVATAR_SIZE, AVATAR_SIZE)
	avatar.Position = UDim2.new(0, LEFT_PAD, 0.5, -math.floor(AVATAR_SIZE / 2))
	avatar.BackgroundTransparency = 1
	avatar.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", player.UserId)
	avatar.Parent = row

	local avatarCorner = Instance.new("UICorner")
	avatarCorner.CornerRadius = UDim.new(1, 0)
	avatarCorner.Parent = avatar

	-- Player Display Name (BuilderSans Regular 15px, exact Roblox feel)
	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Position = UDim2.fromOffset(NAME_START_X, 0)
	nameLabel.Size = UDim2.new(0, NAME_COL_WIDTH - NAME_START_X - 4, 1, -1)
	nameLabel.Text = player.DisplayName
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	styleRobloxText(nameLabel, 15, 0.04, Enum.TextXAlignment.Left)
	nameLabel.Parent = row

	-- Floor Stat Label (centered on exact FLOOR_COL_X / FLOOR_COL_WIDTH)
	local floorLabel = Instance.new("TextLabel")
	floorLabel.Name = "FloorLabel"
	floorLabel.Position = UDim2.fromOffset(FLOOR_COL_X, 0)
	floorLabel.Size = UDim2.new(0, FLOOR_COL_WIDTH, 1, -1)
	floorLabel.Text = "0"
	styleRobloxText(floorLabel, 15, 0.04, Enum.TextXAlignment.Center)
	floorLabel.Parent = row

	-- Power Stat Label (centered on exact POWER_COL_X / POWER_COL_WIDTH)
	local powerLabel = Instance.new("TextLabel")
	powerLabel.Name = "PowerLabel"
	powerLabel.Position = UDim2.fromOffset(POWER_COL_X, 0)
	powerLabel.Size = UDim2.new(0, POWER_COL_WIDTH, 1, -1)
	powerLabel.Text = "0"
	styleRobloxText(powerLabel, 15, 0.04, Enum.TextXAlignment.Center)
	powerLabel.Parent = row

	-- Subtle 1px horizontal divider between rows (hidden on last row)
	local rowDivider = Instance.new("Frame")
	rowDivider.Name = "RowDivider"
	rowDivider.Position = UDim2.new(0, LEFT_PAD, 1, -1)
	rowDivider.Size = UDim2.new(1, -LEFT_PAD * 2, 0, 1)
	rowDivider.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	rowDivider.BackgroundTransparency = 0.88
	rowDivider.BorderSizePixel = 0
	rowDivider.Parent = row

	local rowData: PlayerRowData = {
		Frame = row,
		Divider = rowDivider,
		Player = player,
		FloorLabel = floorLabel,
		PowerLabel = powerLabel,
		FloorValue = 0,
		PowerValue = 0,
		Connections = {},
	}

	local function bindLeaderstats(leaderstats: Folder)
		local floorVal = leaderstats:FindFirstChild("Floor") :: IntValue?
		local powerVal = leaderstats:FindFirstChild("Power") :: NumberValue?

		local function onFloorChanged()
			local f = floorVal and floorVal.Value or 0
			rowData.FloorValue = f
			rowData.FloorLabel.Text = tostring(f)
			refreshSorting()
		end

		local function onPowerChanged()
			local p = powerVal and powerVal.Value or 0
			rowData.PowerValue = p
			rowData.PowerLabel.Text = formatPower(p)
			refreshSorting()
		end

		if floorVal then
			onFloorChanged()
			rowData.Connections["FloorChanged"] = floorVal.Changed:Connect(onFloorChanged)
		else
			rowData.Connections["FloorAdded"] = leaderstats.ChildAdded:Connect(function(child)
				if child.Name == "Floor" and child:IsA("IntValue") then
					floorVal = child :: IntValue
					onFloorChanged()
					rowData.Connections["FloorChanged"] = floorVal.Changed:Connect(onFloorChanged)
				end
			end)
		end

		if powerVal then
			onPowerChanged()
			rowData.Connections["PowerChanged"] = powerVal.Changed:Connect(onPowerChanged)
		else
			rowData.Connections["PowerAdded"] = leaderstats.ChildAdded:Connect(function(child)
				if child.Name == "Power" and child:IsA("NumberValue") then
					powerVal = child :: NumberValue
					onPowerChanged()
					rowData.Connections["PowerChanged"] = powerVal.Changed:Connect(onPowerChanged)
				end
			end)
		end
	end

	local leaderstats = player:FindFirstChild("leaderstats") :: Folder?
	if leaderstats then
		bindLeaderstats(leaderstats)
	else
		rowData.Connections["LeaderstatsAdded"] = player.ChildAdded:Connect(function(child)
			if child.Name == "leaderstats" and child:IsA("Folder") then
				bindLeaderstats(child :: Folder)
			end
		end)
	end

	return rowData
end

local function addPlayer(player: Player)
	if playerRows[player] then
		return
	end
	local rowData = createPlayerRow(player)
	playerRows[player] = rowData
	refreshSorting()
end

local function removePlayer(player: Player)
	local rowData = playerRows[player]
	if not rowData then
		return
	end
	for _, conn in pairs(rowData.Connections) do
		conn:Disconnect()
	end
	rowData.Frame:Destroy()
	playerRows[player] = nil
	refreshSorting()
end

for _, p in ipairs(Players:GetPlayers()) do
	addPlayer(p)
end

Players.PlayerAdded:Connect(addPlayer)
Players.PlayerRemoving:Connect(removePlayer)

-- 7. Smooth Slide Animation from the right (exact native Roblox top-right offset)
local isOpen = true
local currentTween: Tween? = nil
local onVisibilityChangedCallbacks: { (boolean) -> () } = {}

local TOP_MARGIN = 4
local RIGHT_MARGIN = 4

local function getTargetPositions(): (UDim2, UDim2)
	local camera = workspace.CurrentCamera
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	if vp.X < 500 then
		local openPos = UDim2.new(0.5, 0, 0, TOP_MARGIN)
		local closedPos = UDim2.new(1, CARD_WIDTH + 40, 0, TOP_MARGIN)
		return openPos, closedPos
	else
		local openPos = UDim2.new(1, -RIGHT_MARGIN, 0, TOP_MARGIN)
		local closedPos = UDim2.new(1, CARD_WIDTH + 40, 0, TOP_MARGIN)
		return openPos, closedPos
	end
end

local openPos, closedPos = getTargetPositions()
modal.Position = openPos
modal.Visible = true

local function setVisibility(visible: boolean)
	disableCorePlayerList()
	if currentTween then
		currentTween:Cancel()
		currentTween = nil
	end

	isOpen = visible
	for _, cb in ipairs(onVisibilityChangedCallbacks) do
		pcall(cb, isOpen)
	end

	local currentOpenPos, currentClosedPos = getTargetPositions()

	if visible then
		modal.Visible = true
		currentTween = TweenService:Create(
			modal,
			TweenInfo.new(0.24, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out),
			{ Position = currentOpenPos }
		)
		currentTween:Play()
	else
		currentTween = TweenService:Create(
			modal,
			TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = currentClosedPos }
		)
		currentTween.Completed:Connect(function(playbackState)
			if playbackState == Enum.PlaybackState.Completed and not isOpen then
				modal.Visible = false
			end
		end)
		currentTween:Play()
	end
end

-- Expose clean hooks so HUDController's topbar People button controls THIS leaderboard (never CoreGui PlayerList!)
_G.SetCustomLeaderboardVisible = setVisibility
_G.ToggleCustomLeaderboard = function(): boolean
	setVisibility(not isOpen)
	return isOpen
end
_G.IsCustomLeaderboardVisible = function(): boolean
	return isOpen
end
_G.OnCustomLeaderboardVisibilityChanged = function(cb: (boolean) -> ())
	table.insert(onVisibilityChangedCallbacks, cb)
	pcall(cb, isOpen)
end

closeBtn.Activated:Connect(function()
	setVisibility(false)
end)

-- Keyboard Tab keybind (standard Roblox PC playerlist toggle)
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.Tab and not gameProcessed then
		setVisibility(not isOpen)
	end
end)

-- Responsive positioning adjustments
local function updateLayoutForScreen()
	local currentOpenPos, currentClosedPos = getTargetPositions()
	local camera = workspace.CurrentCamera
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	if vp.X < 500 then
		modal.AnchorPoint = Vector2.new(0.5, 0)
	else
		modal.AnchorPoint = Vector2.new(1, 0)
	end

	if isOpen then
		modal.Position = currentOpenPos
	else
		modal.Position = currentClosedPos
	end
end

if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateLayoutForScreen)
end

-- On phones (narrower than 700 px or shorter than 480 px, which covers every phone in landscape),
-- start closed: open, it covers the Next Goal card and the Right Rail. HUDController's People
-- button applies the same rule once it loads.
do
	local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
	if vp and (vp.X < 700 or vp.Y < 480) then
		modal.Position = closedPos
		modal.Visible = false
		isOpen = false
	end
end

-- Mount Gui
screenGui.Parent = PlayerGui

-- Clean up when script is destroyed
script.Destroying:Connect(function()
	if currentTween then
		currentTween:Cancel()
	end
	for _, row in pairs(playerRows) do
		for _, conn in pairs(row.Connections) do
			conn:Disconnect()
		end
	end
	if screenGui then
		screenGui:Destroy()
	end
end)
