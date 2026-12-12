--!strict
-- Touch gameplay keeps the bottom corners free for Roblox's controls. The menu
-- collects the desktop rails and status cards without a full-screen input sink.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Layout = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("HudLayoutMath"))
local Components = require(script.Parent:WaitForChild("Components"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local BoostStrip = require(script.Parent:WaitForChild("BoostStrip"))
local TowerEventHud = require(script.Parent:WaitForChild("TowerEventHud"))
local RaidHud = require(script.Parent:WaitForChild("RaidHud"))

local e = React.createElement
local player = Players.LocalPlayer
local colors = Theme.Colors
local glass = Theme.Glass

-- React to rotation, late creation, and replacement of the native button.
-- Never alter, clone, or simulate Jump: movement locks still belong to Roblox.
local function useJumpRect()
	local bounds, setBounds = React.useState(nil :: Layout.Rect?)
	React.useEffect(function()
		local gui = player:WaitForChild("PlayerGui")
		local connections: { RBXScriptConnection } = {}
		local current: GuiObject? = nil
		local function detach()
			for _, connection in connections do connection:Disconnect() end
			table.clear(connections)
			current = nil
		end
		local function attach(button: Instance)
			if button.Name ~= "JumpButton" or not button:IsA("GuiObject") or not button:FindFirstAncestor("TouchGui") then return end
			detach()
			current = button
			local function measure()
				local pos, size = button.AbsolutePosition, button.AbsoluteSize
				if size.X > 0 and size.Y > 0 then
					setBounds({ X = pos.X, Y = pos.Y, W = size.X, H = size.Y })
				end
			end
			table.insert(connections, button:GetPropertyChangedSignal("AbsolutePosition"):Connect(measure))
			table.insert(connections, button:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure))
			measure()
		end
		local added = gui.DescendantAdded:Connect(attach)
		local removed = gui.DescendantRemoving:Connect(function(child)
			if child == current then detach() setBounds(nil) end
		end)
		local native = gui:FindFirstChild("TouchGui")
		local jump = native and native:FindFirstChild("JumpButton", true)
		if jump then attach(jump) end
		return function()
			added:Disconnect()
			removed:Disconnect()
			detach()
		end
	end, {})
	return bounds
end

local function Sprint(props: { Rect: Layout.Rect })
	local on, setOn = React.useState(player:GetAttribute("TouchSprint") == true)
	React.useEffect(function()
		local connection = player:GetAttributeChangedSignal("TouchSprint"):Connect(function()
			setOn(player:GetAttribute("TouchSprint") == true)
		end)
		return function() connection:Disconnect() end
	end, {})
	local rect = props.Rect
	local accent = if on then colors.Gold else colors.Text
	local children: { [string]: any } = {
		Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
		Rim = e("UIStroke", { Color = accent, Thickness = if on then 3 else 2,
			Transparency = if on then 0 else 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		Label = e("TextLabel", {
			Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromScale(1, 0.32),
			BackgroundTransparency = 1, TextColor3 = accent, FontFace = glass.Fonts.Number,
			TextSize = if rect.W > 60 then 16 else 13, Text = if on then "ON" else "Sprint",
		}),
	}
	for row = 1, 2 do
		for _, side in { -1, 1 } do
			children[`Arrow{row}_{side}`] = e("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5 + side * 0.08, 0.13 + row * 0.135),
				Size = UDim2.new(0.21, 0, 0, 3), Rotation = side * 32,
				BorderSizePixel = 0, BackgroundColor3 = accent,
			}, { Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }) })
		end
	end
	return e("TextButton", {
		Name = "SprintButton", Text = "", Selectable = false,
		Position = UDim2.fromOffset(rect.X, rect.Y), Size = UDim2.fromOffset(rect.W, rect.H),
		BackgroundColor3 = if on then Color3.fromRGB(20, 93, 103) else colors.Panel,
		BackgroundTransparency = if on then 0.08 else 0.25,
		[React.Event.Activated] = function()
			player:SetAttribute("TouchSprint", player:GetAttribute("TouchSprint") ~= true)
		end,
	}, children)
end

local function railButton(info: any, x: number, y: number)
	local button = table.clone(info)
	button.Position = UDim2.fromOffset(x, y)
	button.Size, button.Order = 44, 1
	button.TipSide = "Left"
	return e(Components.RailButton, button)
end

type Props = {
	Screen: Vector2,
	Top: number,
	Stacked: boolean,
	CurrencyInMenu: boolean,
	Left: { any },
	Right: { any },
	Assign: any,
	Profile: any,
	Rows: { any },
	LockedText: string?,
	LockedRange: string?,
	Breakdown: { { Name: string, Power: number } },
	RaidChip: boolean,
	InRaid: boolean,
	OnPotions: () -> (),
}

local function menu(props: Props, rect: Layout.Rect)
	local width = rect.W
	local content = width - 24
	local profile = props.Profile
	local children: { [string]: any } = {}
	for i, info in { props.Left[2], props.Left[3], props.Left[4], props.Right[1], props.Right[2], props.Right[3] } do
		local column = (i - 1) % 3
		children[info.Icon] = railButton(info, math.floor(width * (column + 0.5) / 3) - 34, if i <= 3 then 12 else 76)
	end
	if profile and not props.InRaid then
		children.Squad = e(Components.SquadStatusCard, {
			Rows = props.Rows, LockedText = props.LockedText, LockedRange = props.LockedRange,
			Position = UDim2.fromOffset(12, 204), MaxWidth = content, Compact = true,
			OnRow = props.Left[1].OnActivated, OnLocked = props.Left[4].OnActivated,
		})
		-- The event and power badges normally anchor to the bottom of the HUD.
		-- Give them a local row so their popovers still open into the panel.
		children.Event = e("Frame", {
			BackgroundTransparency = 1, Size = UDim2.fromOffset(width, 52),
			Position = UDim2.fromOffset(0, 214), ZIndex = 3,
		}, {
			Badge = e(TowerEventHud.Badge, { Bottom = 0, Compact = false, Width = content, Height = 52, TooltipWidth = content }),
		})
		children.Stats = e("Frame", {
			BackgroundTransparency = 1, Size = UDim2.fromOffset(width, 44),
			Position = UDim2.fromOffset(0, 274), ZIndex = 4,
		}, {
			Title = Components.SectionLabel("Squad Power", { Position = UDim2.fromOffset(18, 0), Size = UDim2.new(1, -158, 1, 0) }),
			Power = e(Components.SquadPowerBadge, {
				Power = profile.SquadPower or 0, Breakdown = props.Breakdown, Compact = true,
				Width = 110, Height = 44, Bottom = 0, TooltipMaxWidth = content - 118,
			}),
		})
	end
	if profile then
		local nextRow = if props.RaidChip then 380 else 328
		if props.CurrencyInMenu and profile.Currencies then
			children.Currency = e(Components.CurrencyBar, {
				Position = UDim2.fromOffset(12, nextRow + 40), Width = content,
				Gold = profile.Currencies.Gold or 0, Gems = profile.Currencies.Gems or 0,
			})
			nextRow += 50
		end
		children.Boosts = e(BoostStrip.Strip, {
			Left = 12, Top = nextRow, Bottom = 0,
			MaxWidth = content, Profile = profile, OnActivated = props.OnPotions,
		})
	end
	if props.RaidChip then
		children.Raid = e("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 328), Size = UDim2.fromOffset(width, 40) }, {
			Chip = e(RaidHud.HubChip, { Width = content, Bottom = 0, Compact = false }),
		})
	end
	if props.InRaid then
		children.Board = e(RaidHud.Leaderboard, { Top = 138, Bottom = 318, Compact = true })
	end
	return e("Frame", {
		Name = "TouchMenu",
		Position = UDim2.fromOffset(rect.X, rect.Y), Size = UDim2.fromOffset(width, rect.H),
		BackgroundColor3 = colors.Panel, BackgroundTransparency = 0.04, BorderSizePixel = 0, ZIndex = 20,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 14) }),
		Edge = e("UIStroke", { Color = colors.Gold, Thickness = 1.5, Transparency = 0.3 }),
		Scroll = e("ScrollingFrame", {
			Name = "MenuItems", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
			BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageColor3 = colors.Gold,
			ScrollingDirection = Enum.ScrollingDirection.Y, AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.fromOffset(0, 328),
		}, children),
	})
end

local function menuIcon(open: boolean)
	local lines = {}
	for i = -1, 1 do
		if open and i == 0 then continue end
		lines["Bar" .. i] = e("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, if open then 15 else 15 + i * 6),
			Size = UDim2.fromOffset(22, 3), Rotation = if open then i * 45 else 0,
			BorderSizePixel = 0, BackgroundColor3 = colors.Gold,
		}, { Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	end
	return e("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, lines)
end

local function TouchHud(props: Props)
	local screen = props.Screen
	local controls = Layout.TouchControls(screen.X, screen.Y, useJumpRect())
	local open, setOpen = React.useState(false)
	local narrow = props.Stacked
	local top = props.Top
	local sheet = Layout.TouchMenu(screen.X, screen.Y, top, controls.Jump)
	local showCombat = not open or not Layout.Intersects(sheet, controls.Overdrive)
	local actionsY = if narrow then top + 54 else top
	local alert = false
	for _, group in { props.Left, props.Right } do
		for _, info in group do
			if info.Badge == "!" or (type(info.Badge) == "number" and info.Badge > 0) then alert = true end
		end
	end
	local currencies = props.Profile and props.Profile.Currencies
	local currencyX = if narrow then 76 else 218
	local currencyW = math.min(236, screen.X - currencyX - (if narrow then 12 else 224))
	return e("Frame", {
		Name = "TouchHud", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 12,
	}, {
		MenuToggle = e("TextButton", {
			Name = "TouchMenuButton", Position = UDim2.fromOffset(8, top + 2), Size = UDim2.fromOffset(56, 48),
			Text = "", BackgroundColor3 = if open then colors.PanelSoft else colors.Panel,
			BackgroundTransparency = 0.1, BorderSizePixel = 0,
			[React.Event.Activated] = function() setOpen(not open) end,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 12) }),
			Rim = e("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = colors.Gold, Thickness = 1.5 }),
			Lines = menuIcon(open),
			Label = e("TextLabel", {
				BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 20),
				Text = if open then "Close" else "Menu", TextColor3 = colors.Text, TextSize = 14, FontFace = glass.Fonts.Number,
			}),
			Alert = if alert and not open then e("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -2, 0, 2),
				Size = UDim2.fromOffset(12, 12), BackgroundColor3 = colors.Badge, BorderSizePixel = 0,
			}, { Round = e("UICorner", { CornerRadius = UDim.new(1, 0) }) }) else nil,
		}),
		Squad = railButton(props.Left[1], if narrow then 6 else 70, actionsY),
		Send = if props.Profile and not props.InRaid then railButton(props.Assign,
			if narrow then 78 else 142, actionsY) else nil,
		Currency = if currencies and not props.CurrencyInMenu then e(Components.CurrencyBar, {
			Position = UDim2.fromOffset(currencyX, top + 44), Width = currencyW,
			Gold = currencies.Gold or 0, Gems = currencies.Gems or 0,
		}) else nil,
		Sprint = e(Sprint, { Rect = controls.Sprint }),
		Overdrive = if showCombat and props.Right[4] then railButton(props.Right[4], controls.Overdrive.X, controls.Overdrive.Y) else nil,
		Recall = if showCombat and props.Right[5] then railButton(props.Right[5], controls.Recall.X, controls.Recall.Y) else nil,
		Menu = if open then menu(props, sheet) else nil,
	})
end

return TouchHud
