--!strict
-- StarterPlayerScripts/UI/PitTabs.luau
-- The Pit's Synthesis | Promotion tabs, built into each window's header (like the Forge's
-- Artifacts | Summon tabs). They used to float in Roblox's top bar, where they covered the window on
-- large screens. Both windows build the same pair, so the tabs sit in the same place on either.
-- Both windows also show the player's Gold beside the close button (`PitTabs.CreateGoldChip`), styled
-- like the Forge's chip.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GildedGrimoire = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local GrimoireIcons = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GrimoireIcons"))
local StatBalance = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("StatBalance"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))

export type Tab = "Synthesis" | "Promotion"

local PitTabs = {}

PitTabs.TabWidth = 128
PitTabs.Height = 40
PitTabs.Gap = 8
PitTabs.Width = PitTabs.TabWidth * 2 + PitTabs.Gap
PitTabs.GoldChipWidth = 150
PitTabs.GoldChipHeight = 34
-- Top-right, just left of GothicBoxStyle's close button (32 wide, 14 in from the edge), like the Forge.
PitTabs.GoldChipPosition = UDim2.new(1, -70, 0, 16)

local TABS: { Tab } = { "Synthesis", "Promotion" }

-- Builds the pair under `parent`. `active` is the window the tabs live in; pressing the other tab
-- calls `onSelect` (which may refuse, e.g. while a commit is in flight).
function PitTabs.Create(parent: GuiObject, active: Tab, zIndex: number, onSelect: (Tab) -> ()): Frame
	local holder = Instance.new("Frame")
	holder.Name = "PitTabs"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromOffset(PitTabs.Width, PitTabs.Height)
	holder.ZIndex = zIndex

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, PitTabs.Gap)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = holder

	for order, tab in TABS do
		local selected = tab == active
		local button = Instance.new("TextButton")
		button.Name = tab .. "Tab"
		button.LayoutOrder = order
		button.Size = UDim2.fromOffset(PitTabs.TabWidth, PitTabs.Height)
		button.Text = ""
		button.AutoButtonColor = false
		button.BorderSizePixel = 0
		button.Selectable = true
		button.ZIndex = zIndex
		button.Parent = holder
		GildedGrimoire.Frame(button, { Class = "Button", Tone = if selected then "Gold" else "Slate", ZIndex = zIndex })

		local label = Instance.new("TextLabel")
		label.Name = "Label"
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(4, 2)
		label.Size = UDim2.new(1, -8, 1, -4)
		label.Text = string.upper(tab)
		label.TextSize = 14
		label.TextColor3 = if selected then Color3.new(1, 1, 1) else GildedGrimoire.Text.Muted
		label.ZIndex = zIndex + 2
		label:SetAttribute("Grimoire", true)
		GildedGrimoire.StyleText(label, "Title")
		label.Parent = button

		button.Activated:Connect(function()
			if not selected then onSelect(tab) end
		end)
	end

	holder.Parent = parent
	return holder
end

-- The player's Gold, read from the cached profile. Reading it costs no request, so the windows can
-- repaint it on every Gold change without fetching Pit STATE.
function PitTabs.ProfileGold(): number
	local profile: any = (_G :: any).CurrentProfile
	local currencies = profile and profile.Currencies
	return tonumber(currencies and currencies.Gold) or 0
end

-- A Gold chip in `parent`'s top-right corner, beside the close button. Returns the chip and a
-- `render(gold)` that repaints it (and pops it when the amount changed).
function PitTabs.CreateGoldChip(parent: GuiObject, zIndex: number): (Frame, (number) -> ())
	local chip = Instance.new("Frame")
	chip.Name = "GoldChip"
	chip.AnchorPoint = Vector2.new(1, 0)
	chip.Position = PitTabs.GoldChipPosition
	chip.Size = UDim2.fromOffset(PitTabs.GoldChipWidth, PitTabs.GoldChipHeight)
	chip.BorderSizePixel = 0
	chip.ZIndex = zIndex
	chip.Parent = parent
	GildedGrimoire.Frame(chip, { Class = "Compact", Tone = "Bronze", ZIndex = zIndex })

	local row, text = GrimoireIcons.IconText("Gold", 22, chip, zIndex + 2)
	row.AnchorPoint = Vector2.new(0.5, 0.5)
	row.Position = UDim2.fromScale(0.5, 0.5)
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextSize = 17
	GildedGrimoire.StyleText(text, "Number")
	text:SetAttribute("Grimoire", true)

	local last: number? = nil
	local function render(gold: number)
		if gold == last then return end
		text.Text = StatBalance.Format(gold)
		if last ~= nil and chip.Visible then UIFeel.Pop(chip, 0.1) end
		last = gold
	end
	render(PitTabs.ProfileGold())
	return chip, render
end

return PitTabs
