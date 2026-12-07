--!strict
-- ReplicatedStorage/Shared/Util/GrimoireSummonButton.luau
-- The Gilded Grimoire summon button (hero banners and the Forge's artifact banner): an Action-tone
-- gothic button with a heavy title over an "icon + cost" row (a drawn Gems icon, never an emoji),
-- plus live affordability styling, hover glow, and tactile deny flash support.

local TweenService = game:GetService("TweenService")

local GothicBoxStyle = require(script.Parent:WaitForChild("GothicBoxStyle"))
local GildedGrimoire = require(script.Parent:WaitForChild("GildedGrimoire"))
local GrimoireIcons = require(script.Parent:WaitForChild("GrimoireIcons"))

local GrimoireSummonButton = {}

local COLOR_AFFORD_TEXT = Color3.new(1, 1, 1)
local COLOR_DENY_TEXT = Color3.fromRGB(255, 110, 128)
local COLOR_DENY_BG = Color3.fromRGB(48, 28, 38)
local COLOR_DENY_RAIL = Color3.fromRGB(244, 63, 94)

export type Props = {
	Name: string,
	Title: string,
	Cost: number | string,
	Icon: string?, -- GrimoireIcons name (default "Gems")
	Position: UDim2,
	Size: UDim2,
	AnchorPoint: Vector2?,
	ZIndex: number?,
	OnClick: () -> (),
}

export type Button = {
	Root: TextButton,
	TitleLabel: TextLabel,
	CostLabel: TextLabel,
	DeficitBadge: TextLabel,
	SetCost: (cost: number | string) -> (),
	SetIcon: (iconName: string) -> (),
	SetAffordable: (affordable: boolean, deficitText: string?) -> (),
	FlashDeny: () -> (),
}

function GrimoireSummonButton.new(parent: Instance, props: Props): Button
	local z = props.ZIndex or 54
	local btn = Instance.new("TextButton")
	btn.Name = props.Name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.BorderSizePixel = 0
	btn.AnchorPoint = props.AnchorPoint or Vector2.new(0, 0)
	btn.Position = props.Position
	btn.Size = props.Size
	btn.ZIndex = z
	btn:SetAttribute("FeelRipple", true)
	btn.Parent = parent
	GothicBoxStyle.Apply(btn, { Style = "Button" })

	local defaultBg = btn.BackgroundColor3
	local railStroke = GildedGrimoire.StateStroke(btn)
	local defaultRailColor = if railStroke then railStroke.Color else GildedGrimoire.Tones.Action.Rail

	-- Subtle top inner highlight sheen that brightens on hover
	local sheen = Instance.new("Frame")
	sheen.Name = "TopSheen"
	sheen.BackgroundColor3 = Color3.new(1, 1, 1)
	sheen.BackgroundTransparency = 0.86
	sheen.BorderSizePixel = 0
	sheen.Position = UDim2.fromOffset(4, 3)
	sheen.Size = UDim2.new(1, -8, 0.42, 0)
	sheen.Active = false
	sheen.ZIndex = z + 1
	sheen.Parent = btn
	local sheenCorner = Instance.new("UICorner")
	sheenCorner.CornerRadius = UDim.new(0, math.max(4, GildedGrimoire.Radius.Button - 2))
	sheenCorner.Parent = sheen
	local sheenGrad = Instance.new("UIGradient")
	sheenGrad.Rotation = 90
	sheenGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	sheenGrad.Parent = sheen

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.new(0.5, 0, 0.33, 0)
	title.Size = UDim2.new(1, -16, 0, 24)
	title.Text = props.Title
	title.ZIndex = z + 2
	title.Parent = btn
	GothicBoxStyle.Font.Apply(title, { Role = "Button", Size = 20, Color = Color3.new(1, 1, 1) })

	local currentIcon = props.Icon or "Gems"
	local row, cost = GrimoireIcons.IconText(currentIcon, 22, btn, z + 2)
	row.AnchorPoint = Vector2.new(0.5, 0.5)
	row.Position = UDim2.new(0.5, 0, 0.72, 0)
	cost.Text = tostring(props.Cost)
	cost.TextColor3 = COLOR_AFFORD_TEXT
	cost.TextSize = 19
	GildedGrimoire.StyleText(cost, "Number")
	cost:SetAttribute("Grimoire", true)

	-- Compact top-right deficit pill shown when player doesn't have enough currency
	local deficitBadge = Instance.new("TextLabel")
	deficitBadge.Name = "DeficitBadge"
	deficitBadge.AnchorPoint = Vector2.new(1, 0)
	deficitBadge.Position = UDim2.new(1, -8, 0, 6)
	deficitBadge.Size = UDim2.fromOffset(108, 18)
	deficitBadge.BackgroundColor3 = Color3.fromRGB(127, 29, 44)
	deficitBadge.BackgroundTransparency = 0.12
	deficitBadge.BorderSizePixel = 0
	deficitBadge.Text = ""
	deficitBadge.TextSize = 11
	deficitBadge.Font = Enum.Font.GothamBlack
	deficitBadge.TextColor3 = Color3.fromRGB(255, 214, 220)
	deficitBadge.Visible = false
	deficitBadge.ZIndex = z + 4
	deficitBadge.Parent = btn
	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(1, 0)
	badgeCorner.Parent = deficitBadge
	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = COLOR_DENY_RAIL
	badgeStroke.Thickness = 1.2
	badgeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	badgeStroke.Parent = deficitBadge

	local isAffordable = true

	btn.MouseEnter:Connect(function()
		TweenService:Create(sheen, TweenInfo.new(0.14), { BackgroundTransparency = if isAffordable then 0.72 else 0.88 }):Play()
		if railStroke then
			local targetColor = if isAffordable then Color3.fromRGB(255, 248, 200) else COLOR_DENY_RAIL
			TweenService:Create(railStroke, TweenInfo.new(0.14), { Color = targetColor, Transparency = 0 }):Play()
		end
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(sheen, TweenInfo.new(0.16), { BackgroundTransparency = if isAffordable then 0.86 else 0.94 }):Play()
		if railStroke then
			local targetColor = if isAffordable then defaultRailColor else COLOR_DENY_RAIL
			local targetTrans = if isAffordable then 0.3 else 0.35
			TweenService:Create(railStroke, TweenInfo.new(0.16), { Color = targetColor, Transparency = targetTrans }):Play()
		end
	end)

	local iconFrame: Frame? = nil
	for _, child in row:GetChildren() do
		if child:IsA("Frame") and string.sub(child.Name, 1, 13) == "GrimoireIcon_" then
			iconFrame = child
			break
		end
	end

	local function setIcon(iconName: string)
		if currentIcon == iconName and iconFrame and iconFrame.Parent then
			return
		end
		if iconFrame then
			iconFrame:Destroy()
			iconFrame = nil
		else
			for _, child in row:GetChildren() do
				if child:IsA("Frame") and string.sub(child.Name, 1, 13) == "GrimoireIcon_" then
					child:Destroy()
				end
			end
		end
		currentIcon = iconName
		local newIcon = GrimoireIcons.Create(iconName, 22, row, z + 2)
		newIcon.LayoutOrder = 1
		iconFrame = newIcon
	end

	local function setAffordable(affordable: boolean, deficitText: string?)
		isAffordable = affordable
		btn:SetAttribute("SuppressClickFeel", not affordable)
		cost.TextColor3 = if affordable then COLOR_AFFORD_TEXT else COLOR_DENY_TEXT
		title.TextColor3 = if affordable then Color3.new(1, 1, 1) else Color3.fromRGB(215, 204, 212)
		btn.BackgroundColor3 = if affordable then defaultBg else COLOR_DENY_BG
		sheen.BackgroundTransparency = if affordable then 0.86 else 0.94
		if railStroke then
			railStroke.Color = if affordable then defaultRailColor else COLOR_DENY_RAIL
			railStroke.Transparency = if affordable then 0.3 else 0.35
		end
		if not affordable and type(deficitText) == "string" and deficitText ~= "" then
			deficitBadge.Text = deficitText
			deficitBadge.Visible = true
		else
			deficitBadge.Visible = false
		end
	end

	local function flashDeny()
		if railStroke then
			railStroke.Color = Color3.fromRGB(255, 92, 114)
			railStroke.Transparency = 0
			TweenService:Create(railStroke, TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Color = if isAffordable then defaultRailColor else COLOR_DENY_RAIL,
				Transparency = if isAffordable then 0.3 else 0.35,
			}):Play()
		end
		local costScale = row:FindFirstChildOfClass("UIScale")
		if not costScale then
			costScale = Instance.new("UIScale")
			costScale.Name = "DenyCostScale"
			costScale.Parent = row
		end
		costScale.Scale = 1.22
		TweenService:Create(costScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end

	btn.Activated:Connect(props.OnClick)

	return {
		Root = btn,
		TitleLabel = title,
		CostLabel = cost,
		DeficitBadge = deficitBadge,
		SetCost = function(value: number | string)
			cost.Text = tostring(value)
		end,
		SetIcon = setIcon,
		SetAffordable = setAffordable,
		FlashDeny = flashDeny,
	}
end

return GrimoireSummonButton
