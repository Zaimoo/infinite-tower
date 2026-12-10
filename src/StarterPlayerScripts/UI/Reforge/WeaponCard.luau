--!strict
-- StarterPlayerScripts/UI/Reforge/WeaponCard.luau
-- One weapon in the Reforge window's grid (GDD §7.6): a rarity-lit stage with the 3D weapon, its stars and
-- rarity, its name, its enchantment strip (grade colour + name, so colour is never the only cue) and the
-- hero who holds it (portrait, name, level and squad slot). Gold outline = selected; a badge marks the
-- weapon with a waiting roll or the one Auto-Reforge is working on.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Catalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local Stats = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local View = require(Shared.Util:WaitForChild("ReforgeView"))

local UI = script.Parent.Parent
local ArtifactPreview = require(UI:WaitForChild("ArtifactPreview"))
local Portrait = require(UI:WaitForChild("Hud"):WaitForChild("Portrait"))
local UIFeel = require(UI:WaitForChild("UIFeel"))
local C = require(UI:WaitForChild("ForgeWorkbench"):WaitForChild("Components"))
local T = require(UI.ForgeWorkbench:WaitForChild("Tokens"))
local Kit = require(UI:WaitForChild("Kit"))

local e = React.createElement

local STAGE_DARK = Color3.fromRGB(16, 25, 40)
local WEAPON_TYPE_LABEL: { [string]: string } = {
	SWORD_SHIELD = "Sword", DAGGERS = "Daggers", BOW = "Bow", AXE = "Axe", STAFF = "Staff", TOME = "Tome",
}

local WeaponCard = {}

-- Fixed rows under the stage: name, rarity line, enchantment strip, owner row and padding.
WeaponCard.InfoHeight = 124

function WeaponCard.StageHeight(width: number): number
	return math.floor(width * 0.6)
end

function WeaponCard.Height(width: number): number
	return WeaponCard.StageHeight(width) + WeaponCard.InfoHeight
end

function WeaponCard.TypeLabel(weaponType: any): string
	return WEAPON_TYPE_LABEL[weaponType] or tostring(weaponType or "Weapon")
end

-- A small pill on the stage (stars, rarity, status).
local function pill(props: { Text: string, Color: Color3, Fill: Color3?, Anchor: Vector2, Position: UDim2, Name: string })
	return e("Frame", {
		Name = props.Name, AnchorPoint = props.Anchor, Position = props.Position,
		Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = props.Fill or T.Theme.Ink, BackgroundTransparency = if props.Fill then 0 else 0.2, BorderSizePixel = 0, ZIndex = 4,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
		Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }),
		Label = e(C.Text, {
			Text = props.Text, TextSize = 13, FontFace = T.Theme.Fonts.Number, TextColor3 = props.Color, TextWrapped = false,
			Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 5,
		}),
	})
end

-- The enchantment strip shared by the cards and the detail panel: "Keen +9%" with the grade on the right.
function WeaponCard.EnchantStrip(props: { Enchantment: any, Height: number?, Position: UDim2?, Size: UDim2?, Order: number?, TextSize: number? })
	local short = View.Short(props.Enchantment)
	local color = View.GradeColor(props.Enchantment)
	local size = props.TextSize or 13
	return e("Frame", {
		Name = "EnchantStrip", Position = props.Position, Size = props.Size or UDim2.new(1, 0, 0, props.Height or 26), LayoutOrder = props.Order,
		BackgroundColor3 = if color then color:Lerp(STAGE_DARK, 0.62) else T.Theme.Tones.Deep.Bottom, BorderSizePixel = 0,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 7) }),
		Edge = e("UIStroke", { Color = color or T.Theme.Tones.Slate.Rail, Thickness = if color then 1.6 else 1, Transparency = if color then 0 else 0.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }),
		-- The grade keeps its full width; the effect takes what is left and truncates.
		Row = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		Effect = e("Frame", { Name = "EffectSlot", LayoutOrder = 1, Size = UDim2.fromScale(if short then 0 else 1, 1), BackgroundTransparency = 1 }, {
			Flex = if short then e("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill }) else nil,
			Label = e(C.Text, {
				Name = "Effect", Text = short or "No enchantment", TextSize = size, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
				TextColor3 = if short then T.Text else T.Muted, Size = UDim2.fromScale(1, 1),
				TextXAlignment = if short then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center,
			}),
		}),
		Grade = if short then e(C.Text, {
			Name = "Grade", LayoutOrder = 2, Text = string.upper(View.GradeName(props.Enchantment) or ""), TextSize = size - 1, FontFace = T.Theme.Fonts.Number,
			TextColor3 = color, TextWrapped = false, TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X,
		}) else nil,
	})
end

-- "Aria" / "Lv.10 · Squad 2" next to a portrait, or "Not equipped".
function WeaponCard.OwnerRow(props: { Owner: any?, Slot: number?, Size: UDim2?, Position: UDim2?, Order: number?, Large: boolean? })
	local owner = props.Owner
	local face = if props.Large then 44 else 36
	local detail = if owner then Stats.LevelText(owner) .. (if props.Slot then " · Squad " .. props.Slot else " · Benched") else "Spare weapon"
	return e("Frame", {
		Name = "OwnerRow", Position = props.Position, Size = props.Size or UDim2.new(1, 0, 0, face), LayoutOrder = props.Order, BackgroundTransparency = 1,
	}, {
		Face = e("Frame", {
			Name = "OwnerPortrait", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(face, face),
			BackgroundColor3 = T.Background, BorderSizePixel = 0, ClipsDescendants = true,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 8) }),
			Ring = e("UIStroke", { Color = if owner then (if props.Slot then T.Good else T.Equipped) else T.Theme.Tones.Slate.Rail, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
			Image = if owner then e(Portrait, { TemplateId = owner.TemplateId, Archetype = owner.Archetype, Stars = owner.Stars })
				else e(C.Text, { Text = "—", TextSize = 18, TextColor3 = T.Muted, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) }),
		}),
		Name = e(C.Text, {
			Name = "OwnerName", Text = if owner then tostring(owner.DisplayName or "Hero") else "Not equipped",
			TextSize = if props.Large then 17 else 14, TextColor3 = if owner then T.Text else T.Muted, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.new(0, face + 8, 0.5, -1), AnchorPoint = Vector2.new(0, 1), Size = UDim2.new(1, -(face + 8), 0, if props.Large then 22 else 18),
		}),
		Detail = e(C.Text, {
			Name = "OwnerDetail", Text = detail, TextSize = if props.Large then 14 else 12,
			TextColor3 = if props.Slot then T.Good else T.Muted, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.new(0, face + 8, 0.5, 1), Size = UDim2.new(1, -(face + 8), 0, if props.Large then 20 else 16),
		}),
	})
end

-- The rarity-lit stage with the 3D weapon. `Show` false skips the viewport (cards scrolled out of view).
function WeaponCard.Stage(props: { Artifact: any, Show: boolean?, Size: UDim2, Position: UDim2?, Children: { [string]: any }? })
	local artifact = props.Artifact
	local hostRef = React.useRef(nil)
	local show = props.Show ~= false
	React.useEffect(function()
		local host = hostRef.current
		if not host or not show then return end
		local shown = ArtifactPreview.Show(host, artifact.TemplateId, { Stars = artifact.Star })
		local fallback = host:FindFirstChild("Fallback")
		if fallback and fallback:IsA("GuiObject") then fallback.Visible = not shown end
		return function()
			local view = host:FindFirstChild("ArtifactModelPreview")
			if view then view:Destroy() end
			if fallback and fallback:IsA("GuiObject") then fallback.Visible = true end
		end
	end, { artifact.TemplateId, artifact.Star, show } :: { any })
	local color = Catalog.GetRarityInfo(artifact.Rarity or 1).Color
	local children: { [string]: any } = {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 9) }),
		Fill = e("UIGradient", { Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.08), color:Lerp(STAGE_DARK, 0.72)), Rotation = 90 }),
		Glow = e("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.52), Size = UDim2.fromScale(0.8, 0.8),
			BackgroundColor3 = color, BackgroundTransparency = 0.8, BorderSizePixel = 0,
		}, {
			Aspect = e("UIAspectRatioConstraint", { AspectRatio = 1 }),
			Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
		}),
		Model = e("Frame", { ref = hostRef, Name = "ModelHost", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2 }, {
			Fallback = e(C.Text, {
				Name = "Fallback", Text = WeaponCard.TypeLabel(artifact.Type), TextSize = 16, TextColor3 = T.Text,
				TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
			}),
		}),
	}
	for key, child in props.Children or {} do children[key] = child end
	return e("Frame", { Name = "Stage", Position = props.Position, Size = props.Size, BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ClipsDescendants = true }, children)
end

export type Props = {
	Entry: View.Entry,
	Selected: boolean,
	Auto: boolean, -- Auto-Reforge is rolling this weapon
	Locked: boolean, -- selection is locked (a request is in flight or Auto-Reforge runs)
	ShowPreview: boolean,
	Width: number,
	Order: number,
	OnSelect: (uuid: string) -> (),
}

function WeaponCard.Card(props: Props)
	local entry = props.Entry
	local artifact = entry.Artifact
	local rarity = Catalog.GetRarityInfo(artifact.Rarity or 1)
	local hovered, setHovered = React.useState(false)
	local focused, setFocused = React.useState(false)
	local stageHeight = WeaponCard.StageHeight(props.Width)
	local lifted = (hovered or focused) and not props.Selected
	local status = if entry.Pending then pill({ Name = "PendingBadge", Text = "NEW ROLL", Color = T.Theme.Ink, Fill = Kit.Tokens.Intent.Primary.Top, Anchor = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 6) })
		elseif props.Auto then pill({ Name = "AutoBadge", Text = "AUTO", Color = T.Theme.Ink, Fill = Kit.Tokens.Intent.Confirm.Top, Anchor = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 6) })
		else nil

	-- The grid sizes the cell; the button is centred in it so the hover lift grows from the middle.
	return e("Frame", {
		Name = "WeaponCard_" .. entry.UUID, LayoutOrder = props.Order, BackgroundTransparency = 1,
		ZIndex = if lifted or props.Selected then 2 else 1,
	}, { Button = e("TextButton", {
		Name = "CardButton", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
		Text = "", AutoButtonColor = false,
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Selectable = true, SelectionOrder = props.Order,
		[React.Event.MouseEnter] = function() setHovered(true) end,
		[React.Event.MouseLeave] = function() setHovered(false) end,
		[React.Event.SelectionGained] = function() setFocused(true) end,
		[React.Event.SelectionLost] = function() setFocused(false) end,
		[React.Event.Activated] = function(button: GuiButton)
			if props.Locked and not props.Selected then
				UIFeel.Deny(button)
				return
			end
			if props.Selected then return end
			UIFeel.Sfx("Click")
			props.OnSelect(entry.UUID)
		end,
	}, {
		Lift = e("UIScale", { Scale = if lifted then 1.03 else 1 }),
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 12) }),
		Fill = e("UIGradient", { Rotation = 90, Color = ColorSequence.new(Kit.Tokens.Surface.Inset.Top, Kit.Tokens.Surface.Inset.Bottom) }),
		Outline = e("UIStroke", {
			Color = if props.Selected then T.Gold elseif lifted then rarity.Color else T.Theme.Ink,
			Thickness = if props.Selected then 3.5 else 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
		Stage = e(WeaponCard.Stage, {
			Artifact = artifact, Show = props.ShowPreview,
			Position = UDim2.fromOffset(5, 5), Size = UDim2.new(1, -10, 0, stageHeight),
			Children = {
				Stars = pill({ Name = "Stars", Text = "★" .. tostring(artifact.Star or 1), Color = Color3.fromRGB(255, 214, 120), Anchor = Vector2.zero, Position = UDim2.fromOffset(6, 6) }),
				Status = status,
			},
		}),
		Name = e(C.Text, {
			Name = "WeaponName", Text = tostring(artifact.DisplayName or "Weapon"), TextSize = 16, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(10, stageHeight + 10), Size = UDim2.new(1, -20, 0, 20),
		}),
		Rarity = e(C.Text, {
			Name = "WeaponRarity", Text = string.format("%s · %s", rarity.Name, WeaponCard.TypeLabel(artifact.Type)),
			TextSize = 13, TextColor3 = rarity.Color, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(10, stageHeight + 30), Size = UDim2.new(1, -20, 0, 16),
		}),
		Enchant = e(WeaponCard.EnchantStrip, {
			Enchantment = artifact.Enchantment, Position = UDim2.fromOffset(8, stageHeight + 52), Size = UDim2.new(1, -16, 0, 26),
		}),
		Owner = e(WeaponCard.OwnerRow, {
			Owner = entry.Owner, Slot = entry.Slot, Position = UDim2.fromOffset(8, stageHeight + 84), Size = UDim2.new(1, -16, 0, 36),
		}),
	}) })
end

return WeaponCard
