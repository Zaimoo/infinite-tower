--!strict
-- StarterPlayerScripts/UI/Hud/BoostStrip.luau
-- Running potion boosts on the HUD (GDD §4.9): one chip per boost with its flask and the time
-- left, beside the currency bar. Each boost's end time is a player attribute set by the server
-- (PotionConfig.Attribute, on the server clock), so the chips count down with no messages.
-- Tapping the strip opens the Backpack, where potions are drunk.
-- The strip also carries the boss mercy chip ("+10%", MercyRules.ATTRIBUTE) while the server grants it
-- (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 10), and the Rested XP chip ("Rested 45m") while the pool has
-- minutes (RestedXpRules attributes, economy Step 8).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local PotionConfig = require(Shared:WaitForChild("Config"):WaitForChild("PotionConfig"))
local PotionRules = require(Shared:WaitForChild("Util"):WaitForChild("PotionRules"))
local MercyRules = require(Shared:WaitForChild("Util"):WaitForChild("MercyRules"))
local RestedXpRules = require(Shared:WaitForChild("Util"):WaitForChild("RestedXpRules"))
local RelicSatchel = require(Shared:WaitForChild("Util"):WaitForChild("RelicSatchel"))
local Grimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local Components = require(script.Parent:WaitForChild("Components"))

local e = React.createElement
local Tones = Grimoire.Tones
local INK = Color3.fromRGB(6, 10, 16)

local BoostStrip = {}

BoostStrip.ChipWidth = 104
BoostStrip.Height = 38
local MERCY_TINT = Color3.fromRGB(255, 196, 120)
local RESTED_TINT = Color3.fromRGB(150, 205, 255)
local EXPIRING_TINT = Color3.fromRGB(255, 118, 102)
local SATCHEL_TINT = Color3.fromRGB(45, 212, 191)
local SATCHEL_FULL_TINT = Color3.fromRGB(251, 191, 36)

local EFFECT_LABELS: { [string]: string } = {
	Gold = "GOLD",
	Gems = "GEMS",
	Luck = "LUCK",
	HeroXP = "HERO XP",
	PassXP = "PASS XP",
}

-- Short readable bonus label for a potion chip, e.g. "+50% GOLD", "+25% LUCK", "+100% HERO XP".
function BoostStrip.EffectTag(potion: PotionConfig.Potion): string
	local pct = math.round(potion.Amount * 100)
	local name = EFFECT_LABELS[potion.Effect] or string.upper(potion.Effect)
	return string.format("+%d%% %s", pct, name)
end

-- Rested XP minutes left for the local player (0 when the pool is empty or the bonus is off), and the bonus in %.
function BoostStrip.Rested(): (number, number)
	local player = Players.LocalPlayer
	local minutes = player and player:GetAttribute(RestedXpRules.ATTRIBUTE_MINUTES)
	local pct = player and player:GetAttribute(RestedXpRules.ATTRIBUTE_BONUS)
	if type(minutes) ~= "number" or minutes <= 0 or type(pct) ~= "number" or pct <= 0 then return 0, 0 end
	return minutes, pct
end

-- The mercy bonus in whole percent for the local player (0 when none).
function BoostStrip.Mercy(): number
	local player = Players.LocalPlayer
	local pct = player and player:GetAttribute(MercyRules.ATTRIBUTE)
	return if type(pct) == "number" and pct > 0 then pct else 0
end

-- Seconds left on an effect's boost for the local player (0 when it is off).
function BoostStrip.Remaining(effect: string, profile: any?): number
	local player = Players.LocalPlayer
	local untilTime = player and player:GetAttribute(PotionConfig.Attribute(effect))
	if type(untilTime) == "number" then
		return math.max(0, untilTime - workspace:GetServerTimeNow())
	end
	if profile then
		return PotionRules.Remaining(profile, effect)
	end
	return 0
end

-- "12:05" under an hour, "1h 05m" above it.
function BoostStrip.Clock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	if s >= 3600 then return string.format("%dh %02dm", s // 3600, s % 3600 // 60) end
	return string.format("%d:%02d", s // 60, s % 60)
end

-- Carried relic count for the local player (0 when not carrying).
function BoostStrip.SatchelCount(): number
	local player = Players.LocalPlayer
	local char = player and player.Character
	if not char then
		return 0
	end
	local count = char:GetAttribute("CarryingRelicCount")
	if type(count) == "number" and count > 0 then
		return math.floor(count)
	end
	return if char:GetAttribute("CarryingRelic") ~= nil then 1 else 0
end

-- Re-renders the caller once a second and whenever a boost or satchel attribute changes.
function BoostStrip.useClock()
	local _, setTick = React.useState(0)
	React.useEffect(function()
		local alive = true
		local player = Players.LocalPlayer
		local conns: { RBXScriptConnection } = {}
		local charConns: { RBXScriptConnection } = {}
		local function bindCharacter(char: Model?)
			for _, c in charConns do c:Disconnect() end
			table.clear(charConns)
			if not char then return end
			for _, attr in { "CarryingRelic", "CarryingRelicCount" } do
				table.insert(charConns, char:GetAttributeChangedSignal(attr):Connect(function()
					setTick(os.clock())
				end))
			end
			setTick(os.clock())
		end
		bindCharacter(player.Character)
		table.insert(conns, player.CharacterAdded:Connect(bindCharacter))
		table.insert(conns, player.CharacterRemoving:Connect(function()
			bindCharacter(nil)
		end))
		for _, id in PotionConfig.Order do
			table.insert(conns, player:GetAttributeChangedSignal(PotionConfig.Attribute(PotionConfig.Potions[id].Effect)):Connect(function()
				setTick(os.clock())
			end))
		end
		for _, attribute in { MercyRules.ATTRIBUTE, RestedXpRules.ATTRIBUTE_MINUTES, RestedXpRules.ATTRIBUTE_BONUS } do
			table.insert(conns, player:GetAttributeChangedSignal(attribute):Connect(function()
				setTick(os.clock())
			end))
		end
		task.spawn(function()
			while alive do
				task.wait(1)
				setTick(os.clock())
			end
		end)
		return function()
			alive = false
			for _, c in conns do c:Disconnect() end
			for _, c in charConns do c:Disconnect() end
		end
	end, {})
end

function BoostStrip.Strip(props: { Left: number, Bottom: number, MaxWidth: number?, Profile: any?, OnActivated: () -> () })
	BoostStrip.useClock()
	local chips: { [string]: any } = {
		Layout = e("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Bottom,
			Wraps = true,
		}),
	}
	local count = 0
	for order, id in PotionConfig.Order do
		local potion = PotionConfig.Potions[id]
		local left = BoostStrip.Remaining(potion.Effect, props.Profile)
		if left <= 0 then continue end
		count += 1
		local expiring = left <= 60
		local accent = if expiring then EXPIRING_TINT else potion.Tint
		local durationRatio = math.clamp(left / math.max(1, potion.Minutes * 60), 0, 1)
		chips[id] = Components.Panel({
			Class = "TextButton", Name = "Boost_" .. potion.Effect, Text = "", AutoButtonColor = false, Selectable = false, LayoutOrder = order,
			AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, BoostStrip.Height), Radius = 10,
			Top = Tones.Slate.Top:Lerp(accent, 0.24), Bottom = Tones.Deep.Bottom, Rail = accent,
			[React.Event.Activated] = props.OnActivated,
		}, {
			Content = e("Frame", {
				AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, -4), BackgroundTransparency = 1, ZIndex = 4,
			}, {
				Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 9) }),
				Row = e("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
				}),
				IconWrap = e("Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1, ZIndex = 4 }, {
					Art = Components.IconAt(potion.Icon, 24, { Position = UDim2.fromOffset(0, 0), ZIndex = 5 }),
				}),
				Labels = e("Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, ZIndex = 4 }, {
					Stack = e("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical, HorizontalAlignment = Enum.HorizontalAlignment.Left,
						VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder,
					}),
					Effect = e("TextLabel", {
						LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1,
						Font = Enum.Font.GothamBlack, TextSize = 10, TextColor3 = Color3.fromRGB(245, 248, 255),
						TextXAlignment = Enum.TextXAlignment.Left, Text = BoostStrip.EffectTag(potion), ZIndex = 5,
					}, {
						Ink = e("UIStroke", { Color = INK, Thickness = 1.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }),
					}),
					Time = e("TextLabel", {
						LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1,
						FontFace = Components.NumberFont, TextSize = 13, TextColor3 = accent,
						TextXAlignment = Enum.TextXAlignment.Left, Text = BoostStrip.Clock(left), ZIndex = 5,
					}, {
						Ink = e("UIStroke", { Color = INK, Thickness = 1.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }),
					}),
				}),
			}),
			BarTrack = e("Frame", {
				AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 6, 1, -3), Size = UDim2.new(1, -12, 0, 3),
				BackgroundColor3 = Color3.fromRGB(11, 16, 24), BackgroundTransparency = 0.25, BorderSizePixel = 0, ZIndex = 4,
			}, {
				Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
				Fill = e("Frame", {
					Size = UDim2.fromScale(durationRatio, 1), BackgroundColor3 = accent, BorderSizePixel = 0, ZIndex = 5,
				}, { Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }) }),
			}),
		})
	end
	local mercy = BoostStrip.Mercy()
	if mercy > 0 then
		count += 1
		chips.Mercy = Components.Panel({
			Name = "Boost_Mercy", LayoutOrder = 0, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, BoostStrip.Height), Radius = 10,
			Top = Tones.Slate.Top:Lerp(MERCY_TINT, 0.16), Bottom = Tones.Deep.Bottom, Rail = MERCY_TINT,
		}, {
			Content = e("Frame", { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1), BackgroundTransparency = 1, ZIndex = 4 }, {
				Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 9) }),
				Row = e("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
				}),
				IconWrap = e("Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, ZIndex = 4 }, {
					Art = Components.IconAt("Blessing", 22, { Position = UDim2.fromOffset(0, 0), ZIndex = 5 }),
				}),
				Value = e("TextLabel", {
					LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, FontFace = Components.NumberFont,
					TextSize = 14, TextColor3 = MERCY_TINT, TextXAlignment = Enum.TextXAlignment.Left, Text = string.format("+%d%%", mercy), ZIndex = 5,
				}),
			}),
		})
	end
	local restedMinutes, restedPct = BoostStrip.Rested()
	if restedMinutes > 0 then
		count += 1
		chips.Rested = Components.Panel({
			Name = "Boost_Rested", LayoutOrder = -1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, BoostStrip.Height), Radius = 10,
			Top = Tones.Slate.Top:Lerp(RESTED_TINT, 0.16), Bottom = Tones.Deep.Bottom, Rail = RESTED_TINT,
		}, {
			Content = e("Frame", { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1), BackgroundTransparency = 1, ZIndex = 4 }, {
				Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 9) }),
				Row = e("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
				}),
				IconWrap = e("Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, ZIndex = 4 }, {
					Art = Components.IconAt("PotionXp", 22, { Position = UDim2.fromOffset(0, 0), ZIndex = 5 }),
				}),
				Labels = e("Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, ZIndex = 4 }, {
					Stack = e("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical, HorizontalAlignment = Enum.HorizontalAlignment.Left,
						VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder,
					}),
					Tag = e("TextLabel", {
						LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1,
						Font = Enum.Font.GothamBlack, TextSize = 10, TextColor3 = Color3.fromRGB(245, 248, 255),
						Text = string.format("+%d%% RESTED", restedPct), ZIndex = 5,
					}),
					Time = e("TextLabel", {
						LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, FontFace = Components.NumberFont,
						TextSize = 12, TextColor3 = RESTED_TINT, Text = string.format("%dm left", restedMinutes), ZIndex = 5,
					}),
				}),
			}),
		})
	end
	local satchelCount = BoostStrip.SatchelCount()
	if satchelCount > 0 then
		count += 1
		local cap = RelicSatchel.Capacity(props.Profile and props.Profile.FortressTree)
		local full = satchelCount >= cap
		local accent = if full then SATCHEL_FULL_TINT else SATCHEL_TINT
		chips.Satchel = Components.Panel({
			Name = "Boost_Satchel", LayoutOrder = -2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, BoostStrip.Height), Radius = 10,
			Top = Tones.Slate.Top:Lerp(accent, 0.22), Bottom = Tones.Deep.Bottom, Rail = accent,
		}, {
			Content = e("Frame", { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1), BackgroundTransparency = 1, ZIndex = 4 }, {
				Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 9) }),
				Row = e("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
				}),
				IconWrap = e("Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, ZIndex = 4 }, {
					Art = Components.IconAt("Satchel", 22, { Position = UDim2.fromOffset(0, 0), ZIndex = 5 }),
				}),
				Labels = e("Frame", { LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, ZIndex = 4 }, {
					Stack = e("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical, HorizontalAlignment = Enum.HorizontalAlignment.Left,
						VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder,
					}),
					Tag = e("TextLabel", {
						LayoutOrder = 1, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1,
						Font = Enum.Font.GothamBlack, TextSize = 10, TextColor3 = Color3.fromRGB(245, 248, 255),
						Text = if full then "SATCHEL FULL" else "SATCHEL", ZIndex = 5,
					}, {
						Ink = e("UIStroke", { Color = INK, Thickness = 1.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }),
					}),
					Count = e("TextLabel", {
						LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, FontFace = Components.NumberFont,
						TextSize = 13, TextColor3 = accent, Text = string.format("%d / %d", satchelCount, cap), ZIndex = 5,
					}, {
						Ink = e("UIStroke", { Color = INK, Thickness = 1.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }),
					}),
				}),
			}),
		})
	end
	if count == 0 then return nil end
	local maxWidth = props.MaxWidth
	return e("Frame", {
		Name = "BoostStrip",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, props.Left, 1, -props.Bottom),
		Size = if maxWidth then UDim2.fromOffset(maxWidth, 0) else UDim2.fromOffset(0, BoostStrip.Height),
		AutomaticSize = if maxWidth then Enum.AutomaticSize.Y else Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		Active = false,
	}, chips)
end

return BoostStrip
