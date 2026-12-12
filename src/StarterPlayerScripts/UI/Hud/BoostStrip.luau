--!strict
-- StarterPlayerScripts/UI/Hud/BoostStrip.luau
-- Running potion boosts on the HUD (GDD §4.9): one compact card per boost with its flask, bonus and
-- time left, beside the currency bar. Cards share one width measured from their text and sit side by
-- side, stacking upward in rows when the room beside the currency bar runs out (HudLayoutMath.BoostGrid).
-- Each boost's end time is a player attribute set by the server (PotionConfig.Attribute, on the
-- server clock), so the cards count down with no messages. Tapping a potion card opens the Backpack,
-- where potions are drunk. The strip also carries the boss mercy chip ("+10%", MercyRules.ATTRIBUTE) while the server grants it
-- (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 10), and the Rested XP chip ("Rested 45m") while the pool has
-- minutes (RestedXpRules attributes, economy Step 8).

local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local PotionConfig = require(Shared:WaitForChild("Config"):WaitForChild("PotionConfig"))
local PotionRules = require(Shared:WaitForChild("Util"):WaitForChild("PotionRules"))
local MercyRules = require(Shared:WaitForChild("Util"):WaitForChild("MercyRules"))
local RestedXpRules = require(Shared:WaitForChild("Util"):WaitForChild("RestedXpRules"))
local RelicSatchel = require(Shared:WaitForChild("Util"):WaitForChild("RelicSatchel"))
local Grimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local HudLayoutMath = require(Shared:WaitForChild("Util"):WaitForChild("HudLayoutMath"))
local Components = require(script.Parent:WaitForChild("Components"))

local e = React.createElement
local Tones = Grimoire.Tones
local INK = Color3.fromRGB(6, 10, 16)
local WHITE = Color3.fromRGB(245, 248, 255)

local BoostStrip = {}

BoostStrip.Height = HudLayoutMath.BOOST_CARD_HEIGHT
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

type Line = { Text: string, Size: number, Number: boolean?, Color: Color3 }
type Card = {
	Name: string,
	Order: number,
	Accent: Color3,
	Mix: number,
	Icon: string,
	Lines: { Line },
	Ratio: number?,
	OnActivated: (() -> ())?,
}

-- Width of one text line as drawn (Fredoka for numbers, GothamBlack for tags). Digits are measured as
-- "0" so a ticking clock doesn't resize its card every second.
local function lineWidth(line: Line): number
	local text = if line.Number then (string.gsub(line.Text, "%d", "0")) else line.Text
	local font = if line.Number then Enum.Font.FredokaOne else Enum.Font.GothamBlack
	local ok, size = pcall(TextService.GetTextSize, TextService, text, line.Size, font, Vector2.new(1000, 100))
	return if ok then size.X + 3 else #text * line.Size * 0.62 -- + ink outline
end

-- One compact boost card: flask, label lines and an optional time-left bar. The grid sizes the card.
local function card(c: Card)
	local labels: { [string]: any } = {
		Stack = e("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical, HorizontalAlignment = Enum.HorizontalAlignment.Left,
			VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}
	for i, line in c.Lines do
		labels["Line" .. i] = e("TextLabel", {
			LayoutOrder = i, Size = UDim2.new(1, 0, 0, line.Size), BackgroundTransparency = 1,
			Font = if line.Number then nil else Enum.Font.GothamBlack, FontFace = if line.Number then Components.NumberFont else nil,
			TextSize = line.Size, TextColor3 = line.Color, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd, Text = line.Text, ZIndex = 5,
		}, {
			Ink = e("UIStroke", { Color = INK, Thickness = 1.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }),
		})
	end
	local ratio = c.Ratio
	return Components.Panel({
		Class = if c.OnActivated then "TextButton" else "Frame", Name = c.Name, LayoutOrder = c.Order, Radius = 10,
		Text = if c.OnActivated then "" else nil, AutoButtonColor = if c.OnActivated then false else nil,
		Selectable = if c.OnActivated then false else nil,
		Top = Tones.Slate.Top:Lerp(c.Accent, c.Mix), Bottom = Tones.Deep.Bottom, Rail = c.Accent,
		[React.Event.Activated] = c.OnActivated,
	}, {
		Content = e("Frame", { Size = UDim2.new(1, 0, 1, if ratio then -4 else 0), BackgroundTransparency = 1, ZIndex = 4 }, {
			Pad = e("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 9) }),
			Row = e("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
				Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
			}),
			IconWrap = e("Frame", { LayoutOrder = 1, Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1, ZIndex = 4 }, {
				Art = Components.IconAt(c.Icon, 24, { Position = UDim2.fromOffset(0, 0), ZIndex = 5 }),
			}),
			Labels = e("Frame", { LayoutOrder = 2, Size = UDim2.new(1, -29, 1, 0), BackgroundTransparency = 1, ZIndex = 4 }, labels),
		}),
		BarTrack = if ratio then e("Frame", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 6, 1, -3), Size = UDim2.new(1, -12, 0, 3),
			BackgroundColor3 = Color3.fromRGB(11, 16, 24), BackgroundTransparency = 0.25, BorderSizePixel = 0, ZIndex = 4,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
			Fill = e("Frame", {
				Size = UDim2.fromScale(ratio, 1), BackgroundColor3 = c.Accent, BorderSizePixel = 0, ZIndex = 5,
			}, { Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }) }),
		}) else nil,
	})
end

-- Every boost running now, in display order (satchel, Rested XP, mercy, then potions).
function BoostStrip.Cards(profile: any?, onActivated: (() -> ())?): { Card }
	local cards: { Card } = {}
	local satchelCount = BoostStrip.SatchelCount()
	if satchelCount > 0 then
		local cap = RelicSatchel.Capacity(profile and profile.FortressTree)
		local full = satchelCount >= cap
		local accent = if full then SATCHEL_FULL_TINT else SATCHEL_TINT
		table.insert(cards, {
			Name = "Boost_Satchel", Order = -2, Accent = accent, Mix = 0.22, Icon = "Satchel",
			Lines = {
				{ Text = if full then "SATCHEL FULL" else "SATCHEL", Size = 10, Color = WHITE },
				{ Text = string.format("%d / %d", satchelCount, cap), Size = 13, Number = true, Color = accent },
			},
		})
	end
	local restedMinutes, restedPct = BoostStrip.Rested()
	if restedMinutes > 0 then
		table.insert(cards, {
			Name = "Boost_Rested", Order = -1, Accent = RESTED_TINT, Mix = 0.16, Icon = "PotionXp",
			Lines = {
				{ Text = string.format("+%d%% RESTED", restedPct), Size = 10, Color = WHITE },
				{ Text = string.format("%dm left", restedMinutes), Size = 12, Number = true, Color = RESTED_TINT },
			},
		})
	end
	local mercy = BoostStrip.Mercy()
	if mercy > 0 then
		table.insert(cards, {
			Name = "Boost_Mercy", Order = 0, Accent = MERCY_TINT, Mix = 0.16, Icon = "Blessing",
			Lines = { { Text = string.format("+%d%%", mercy), Size = 14, Number = true, Color = MERCY_TINT } },
		})
	end
	for order, id in PotionConfig.Order do
		local potion = PotionConfig.Potions[id]
		local left = BoostStrip.Remaining(potion.Effect, profile)
		if left <= 0 then continue end
		local accent = if left <= 60 then EXPIRING_TINT else potion.Tint
		table.insert(cards, {
			Name = "Boost_" .. potion.Effect, Order = order, Accent = accent, Mix = 0.24, Icon = potion.Icon,
			Lines = {
				{ Text = BoostStrip.EffectTag(potion), Size = 10, Color = WHITE },
				{ Text = BoostStrip.Clock(left), Size = 13, Number = true, Color = accent },
			},
			Ratio = math.clamp(left / math.max(1, potion.Minutes * 60), 0, 1),
			OnActivated = onActivated,
		})
	end
	return cards
end

-- Running boosts as compact cards of one shared width, side by side from Left and stacking upward
-- in rows when MaxWidth runs out (HudLayoutMath.BoostGrid). The strip is only as big as its cards.
function BoostStrip.Strip(props: { Left: number, Bottom: number, Top: number?, MaxWidth: number?, Profile: any?, OnActivated: () -> () })
	BoostStrip.useClock()
	local cards = BoostStrip.Cards(props.Profile, props.OnActivated)
	if #cards == 0 then return nil end
	local textWidth = 0
	for _, c in cards do
		for _, line in c.Lines do textWidth = math.max(textWidth, lineWidth(line)) end
	end
	local grid = HudLayoutMath.BoostGrid(#cards, HudLayoutMath.BoostCardWidth(textWidth), props.MaxWidth or math.huge)
	local children: { [string]: any } = {
		Grid = e("UIGridLayout", {
			CellSize = UDim2.fromOffset(grid.CardWidth, BoostStrip.Height),
			CellPadding = UDim2.fromOffset(HudLayoutMath.BOOST_CARD_GAP, HudLayoutMath.BOOST_CARD_GAP),
			FillDirection = Enum.FillDirection.Horizontal,
			StartCorner = Enum.StartCorner.BottomLeft,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}
	for _, c in cards do children[c.Name] = card(c) end
	return e("Frame", {
		Name = "BoostStrip",
		AnchorPoint = Vector2.new(0, if props.Top then 0 else 1),
		Position = if props.Top then UDim2.fromOffset(props.Left, props.Top) else UDim2.new(0, props.Left, 1, -props.Bottom),
		Size = UDim2.fromOffset(grid.Width, grid.Height),
		BackgroundTransparency = 1,
		Active = false,
	}, children)
end

return BoostStrip
