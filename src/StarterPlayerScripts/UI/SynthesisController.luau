--!strict
-- StarterPlayerScripts/UI/SynthesisController.luau
-- Focused Synthesis HUD opened from the Synthesis chamber's [F] prompt.
-- Layout:
--   * Left column: a big card for the recipient (the hero being levelled), with SELECT / REMOVE HERO,
--     its name, level preview and live animated XP bar.
--   * Right column: the material heroes to synthesize with, sortable (Power/Stars/Level), with a
--     "HIDE PROTECTED" filter (on by default), and cards displaying power, archetype, stars and chips.
--   * Multi-select materials (up to PitBalanceConfig.MaxDonors). Quick select (FodderSelectRules): the
--     Common / Uncommon / Rare chips and FILL TO CAP add safe fodder weakest first, stopping at the level cap.
--   * Each material card has a lock toggle (PitRequest LOCK); locked heroes are never used.
--   * Deployed, facility-assigned, locked, coma, and recipient heroes are protected. A material hero
--     that carries a weapon can be used: the weapon returns to the backpack (the confirm says so).
-- Authoritative PitRequest remote: STATE -> PREVIEW -> COMMIT.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local HeroSelectionDrawer = require(script.Parent.HeroSelectionDrawer)
local HeroCard = require(script.Parent:WaitForChild("HeroCard"))
local ModalFit = require(script.Parent:WaitForChild("ModalFit"))
local Theme = require(script.Parent:WaitForChild("Hud"):WaitForChild("Theme"))
local GothicBoxStyle = require(Shared:WaitForChild("Util"):WaitForChild("GothicBoxStyle"))
local GildedGrimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local GrimoireIcons = require(Shared:WaitForChild("Util"):WaitForChild("GrimoireIcons"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local PitBalanceConfig = require(Shared:WaitForChild("Config"):WaitForChild("PitBalanceConfig"))
local PitMath = require(Shared:WaitForChild("Util"):WaitForChild("PitMath"))
local EconomyTuning = require(Shared:WaitForChild("Config"):WaitForChild("EconomyTuning"))
local AutoSynthRules = require(Shared:WaitForChild("Util"):WaitForChild("AutoSynthRules"))
local FodderSelectRules = require(Shared:WaitForChild("Util"):WaitForChild("FodderSelectRules"))
local HeroPickerFilter = require(Shared:WaitForChild("Util"):WaitForChild("HeroPickerFilter"))
local Kit = require(script.Parent:WaitForChild("Kit"))
local PitTabs = require(script.Parent:WaitForChild("PitTabs"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))
local CeremonyClient = require(script.Parent:WaitForChild("CeremonyClient"))
local CeremonyRules = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("CeremonyRules"))

local function getPitCutscene(): any
	local existing = (_G :: any).PitRitualCutscene
	if existing then return existing end
	local rendering = script.Parent.Parent:FindFirstChild("Rendering")
	local mod = rendering and rendering:FindFirstChild("PitRitualCutscene")
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok then return res end
	end
	return nil
end

local Synth = {}
Synth.__index = Synth

local BAR_TWEEN_INFO = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local WIDTH, HEIGHT = 920, 600
local LEFT_W = 300 -- recipient column; the materials roster fills the rest
local CARD_W, CARD_H = 124, 160
local Z = 40
local INK = GildedGrimoire.Ink
local TEXT = GildedGrimoire.Text

local C = {
	Scrim = Color3.fromRGB(6, 10, 16),
	Panel = Color3.fromRGB(11, 16, 24),
	Slot = Color3.fromRGB(16, 25, 40),
	Line = Color3.fromRGB(56, 189, 248),
	LineDim = Color3.fromRGB(51, 65, 85),
	Text = Color3.fromRGB(238, 244, 251),
	Muted = Color3.fromRGB(148, 163, 184),
	Plus = Color3.fromRGB(100, 116, 139),
	Blue = Color3.fromRGB(56, 189, 248),
	Green = Color3.fromRGB(57, 232, 30),
	Danger = Color3.fromRGB(239, 128, 120),
	Good = Color3.fromRGB(150, 230, 160),
}

local FACILITY_LABELS: { [string]: string } = {
	FACILITY_GUARD_POST = "Guard Post",
	FACILITY_MARKET = "Market",
	FACILITY_TRAINING = "Training",
	FACILITY_GODS_BLESSING = "Blessing",
}

type Sort = "Power" | "Stars" | "Level"

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(className)
	for k, v in pairs(props) do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end

local function stroke(parent: Instance, color: Color3, thickness: number?, transparency: number?): UIStroke
	return new("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
	}, parent)
end

local function label(parent: Instance, role: string, props: { [string]: any }): TextLabel
	local l = new("TextLabel", {
		BackgroundTransparency = 1,
		TextColor3 = TEXT.Parchment,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		RichText = true,
	}, nil)
	for k, v in pairs(props) do
		(l :: any)[k] = v
	end
	l:SetAttribute("Grimoire", true)
	GildedGrimoire.StyleText(l, role)
	l.Parent = parent
	return l
end

local function gold(l: TextLabel)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), TEXT.Gold) }, l)
end

local function button(parent: Instance, tone: string, text: string, props: { [string]: any }): (TextButton, TextLabel)
	local b = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		ZIndex = Z + 4,
	}, nil)
	for k, v in pairs(props) do
		(b :: any)[k] = v
	end
	b.Parent = parent
	GildedGrimoire.Frame(b, { Class = "Button", Tone = tone, ZIndex = b.ZIndex })
	local l = label(b, "Title", {
		Name = "Label",
		Position = UDim2.fromOffset(4, 2),
		Size = UDim2.new(1, -8, 1, -4),
		TextSize = 14,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.None,
		TextColor3 = Color3.new(1, 1, 1),
		Text = text,
		ZIndex = b.ZIndex + 2,
	})
	local scale = new("UIScale", {}, b)
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1.05 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	return b, l
end

local function retone(b: TextButton, l: TextLabel, tone: string, text: string)
	local t = GildedGrimoire.Tones[tone]
	if not t then return end
	local fill = b:FindFirstChild("GrimoireFill") :: UIGradient?
	if fill then fill.Color = ColorSequence.new(t.Top, t.Bottom) end
	local rail = GildedGrimoire.StateStroke(b)
	if rail then rail.Color = t.Rail end
	l.Text = text
	l.TextColor3 = Color3.new(1, 1, 1)
end

local function chip(parent: Instance, props: { [string]: any }): (Frame, TextLabel)
	local c = new("Frame", {
		BackgroundColor3 = Color3.fromRGB(16, 25, 40),
		BorderSizePixel = 0,
		ZIndex = Z + 6,
	}, nil)
	for k, v in pairs(props) do
		(c :: any)[k] = v
	end
	c.Parent = parent
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, c)
	new("UIStroke", { Color = INK, Thickness = 1.8, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, c)
	local l = label(c, "Title", {
		Size = UDim2.new(1, -8, 1, 0),
		Position = UDim2.fromOffset(4, 0),
		TextScaled = true,
		Text = "",
		ZIndex = c.ZIndex + 1,
	})
	new("UITextSizeConstraint", { MaxTextSize = 11 }, l)
	return c, l
end

local function abbreviate(n: number): string
	for _, unit in { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } } do
		if n >= unit[1] then
			return (string.gsub(string.format("%.1f%s", n / unit[1], unit[2]), "%.0(%a)$", "%1"))
		end
	end
	return tostring(math.round(n))
end

local function powerOf(profile: any, hero: any, mult: number): number
	local known = profile and profile.SquadPowerByHero and profile.SquadPowerByHero[hero.UUID]
	if known then return known end
	return StatFormulas.GetHeroPower(hero, StatFormulas.GetEquippedArtifact(profile, hero), mult)
end

local function setArchetype(holder: Frame, rendered: string, archetype: string?): string
	local key = archetype or ""
	if key == rendered then return rendered end
	holder:ClearAllChildren()
	if archetype then
		GrimoireIcons.Create(archetype, 26, holder, holder.ZIndex)
	end
	return key
end

local function stars(n: number?): string
	return string.rep("★", math.clamp(n or 1, 1, 7))
end

local function xpRatio(level: number?, xp: number?, stars: number?): number
	return math.clamp((xp or 0) / StatFormulas.GetXPRequiredForNextLevel(level or 1, stars), 0, 1)
end

local function restingSeconds(hero: any): number
	return math.max(0, (hero.ComaUntilTimestamp or 0) - os.time())
end

local function isStationed(hero: any): boolean
	local uuid = hero and hero.UUID
	if not uuid then return false end

	local profile: any = _G.CurrentProfile
	local profileHero = profile and profile.Heroes and profile.Heroes[uuid]
	local effectiveHero = profileHero or hero

	local assignment = effectiveHero.Assignment or hero.Assignment or ""
	if string.find(assignment, "^FACILITY") then
		return true
	end
	if profile and profile.Facilities then
		for _, facility in pairs(profile.Facilities) do
			if facility.AssignedHeroUUIDs and table.find(facility.AssignedHeroUUIDs, uuid) then
				return true
			end
		end
	end
	return false
end

local function isSquad(hero: any): boolean
	local uuid = hero and hero.UUID
	if not uuid then return false end

	local profile: any = _G.CurrentProfile
	local profileHero = profile and profile.Heroes and profile.Heroes[uuid]
	local effectiveHero = profileHero or hero

	local assignment = effectiveHero.Assignment or hero.Assignment or ""
	if string.find(assignment, "^SQUAD") then
		return true
	end
	if profile and profile.DeployedSquadOrder and table.find(profile.DeployedSquadOrder, uuid) then
		return true
	end
	if effectiveHero.InCombat or effectiveHero.IsInCombat or effectiveHero.ActiveCombat
		or hero.InCombat or hero.IsInCombat or hero.ActiveCombat then
		return true
	end
	return false
end

local isDeployed = isSquad

local function checkDonorEligibility(hero: any, recipientUUID: string?): (boolean, string, string)
	local uuid = hero and hero.UUID
	if not hero or not uuid then
		return false, "Invalid hero.", "Unavailable"
	end
	if recipientUUID and uuid == recipientUUID then
		return false, "A hero cannot be its own material.", "Recipient"
	end

	local profile: any = _G.CurrentProfile
	local profileHero = profile and profile.Heroes and profile.Heroes[uuid]
	local effectiveHero = profileHero or hero
	local assignment = effectiveHero.Assignment or hero.Assignment or ""

	-- 1. A hero carrying a weapon is allowed: the server hands the weapon back on commit.

	-- 2. Squad deployment check
	if isSquad(hero) then
		return false, "In your squad. Bench it first.", "Equipped"
	end

	-- 3. Building / facility check (stationed in a building)
	if isStationed(hero) then
		return false, "Working at a facility. Unassign it first.", "Stationed"
	end

	-- 4. Any other non-benched assignment
	if assignment ~= "" and assignment ~= "BENCHED" then
		return false, "Assigned elsewhere. Bench it first.", "Assigned"
	end

	-- 5. Locked / Favorited
	if effectiveHero.Locked or effectiveHero.Favorite or effectiveHero.Favorited
		or hero.Locked or hero.Favorite or hero.Favorited then
		return false, "Locked. Unlock it first.", "Locked"
	end

	-- 6. Coma / Recovering
	local coma = math.max(effectiveHero.ComaUntilTimestamp or 0, hero.ComaUntilTimestamp or 0)
	if coma > os.time() or effectiveHero.IsHardAuditComa or hero.IsHardAuditComa then
		return false, "Recovering from Coma.", "Recovering"
	end

	-- 7. Unique / Protected (hero_archon and all summonable heroes up to 7★ are allowed as materials)
	if effectiveHero.Unique or effectiveHero.IsUnique or effectiveHero.Protected
		or hero.Unique or hero.IsUnique or hero.Protected then
		return false, "Unique heroes can't be used.", "Protected"
	end

	-- 8. Authoritative PitStatus check from server
	if hero.PitStatus and hero.PitStatus.EligibleDonor == false and hero.PitStatus.Status ~= "Equipped" then
		local st = hero.PitStatus.Status or "Unavailable"
		if st == "Facility Worker" then st = "Stationed" end
		if st == "Deployed" then st = "Equipped" end
		return false, hero.PitStatus.Reason or "Can't be used as material.", st
	end

	return true, "", "Ready"
end

--============================================================================
-- CONSTRUCTION
--============================================================================

function Synth.new(gui: ScreenGui, remote: RemoteFunction)
	local self: any = setmetatable({}, Synth)
	self.Remote = remote
	self.State = { Heroes = {} }
	self.Recipient = nil :: string?
	self.Donors = {} :: { string }
	self.Preview = nil
	self.Busy = false
	self.InCutscene = false
	self.PreviewSerial = 0
	self.SessionSerial = 0
	self.Message = ""
	self.Tweens = {}
	self.LastRecipientUID = nil :: string?
	self.LastBaseRatio = 0 :: number
	self.LastTotalRatio = 0 :: number
	self.ActivePreviewTween = nil :: Tween?
	self.Sort = "Power" :: Sort
	self.HideProtected = true -- squad, facility, Coma and other unusable heroes stay out of the grid (locked ones show)
	self.LockBusy = {} :: { [string]: boolean }
	self.RosterCards = {}

	self.Scrim = new("TextButton", {
		Name = "SynthesisScrim", Text = "", AutoButtonColor = false, BackgroundColor3 = C.Scrim,
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = Z - 2,
	}, gui)

	local root = new("TextButton", {
		Name = "SynthesisModal", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WIDTH, HEIGHT), BackgroundColor3 = C.Panel, BorderSizePixel = 0,
		Text = "", AutoButtonColor = false,
		Visible = false, Active = true, ZIndex = Z - 1,
	}, gui)
	root.Activated:Connect(function() end)
	self.Root = root

	GildedGrimoire.Watch(root)
	GothicBoxStyle.Apply(root, { Style = "Window" })
	self.Scale = new("UIScale", {}, root)

	-- Header
	local icon = GrimoireIcons.Create("Summon", 46, root, Z + 2)
	icon.Position = UDim2.fromOffset(22, 10)
	local title = label(root, "Title", {
		Position = UDim2.fromOffset(76, 14), Size = UDim2.fromOffset(124, 32),
		TextSize = 26, TextXAlignment = Enum.TextXAlignment.Left, Text = "THE PIT", TextColor3 = Color3.new(1, 1, 1), ZIndex = Z + 2,
	})
	gold(title)
	-- Synthesis | Promotion live in the header, like the Forge's tabs.
	local tabs = PitTabs.Create(root, "Synthesis", Z + 2, function(tab)
		if self.Busy or self.Picker.Visible then return end
		if _G.OpenFacilityHUD then _G.OpenFacilityHUD(tab) end
	end)
	tabs.Position = UDim2.fromOffset(204, 11)

	GothicBoxStyle.CreateCloseButton(root, function() if not self.Busy then self:Close() end end)
	-- The player's Gold, beside the close button (Synthesis spends it).
	local _, renderGold = PitTabs.CreateGoldChip(root, Z + 2)
	self.RenderGoldChip = renderGold

	-- LEFT COLUMN: the recipient as a big card, with a button to select or change it.
	local recipientPanel = new("Frame", {
		Name = "RecipientPanel", Position = UDim2.fromOffset(16, 62), Size = UDim2.fromOffset(LEFT_W, 474),
		BorderSizePixel = 0, ZIndex = Z,
	}, root)
	GildedGrimoire.Frame(recipientPanel, { Class = "Panel", Tone = "Deep", ZIndex = Z })
	self.RecipientPanel = recipientPanel

	local recipHeading = label(recipientPanel, "Title", {
		Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -28, 0, 20), TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left, Text = "HERO TO LEVEL UP", ZIndex = Z + 2,
	})
	gold(recipHeading)

	-- Auto-feed mark (economy Step 11, AutoSynthFodder): spare Commons and Uncommons past the hero cap feed this hero.
	local autoBtn, autoLabel = button(recipientPanel, "Slate", "AUTO-FEED", {
		Name = "AutoFeedButton", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 6),
		Size = UDim2.fromOffset(112, 24), Visible = false, ZIndex = Z + 3,
	})
	autoLabel.TextSize = 12
	autoBtn.Activated:Connect(function() self:ToggleAutoFeed() end)
	self.AutoFeedButton, self.AutoFeedLabel = autoBtn, autoLabel

	-- Big portrait card; clicking it opens the hero picker too.
	local recipCard = new("TextButton", {
		Name = "RecipientSlot", Text = "", AutoButtonColor = false, BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, 34), Size = UDim2.new(1, -24, 0, 232), ZIndex = Z + 2,
	}, recipientPanel)
	GildedGrimoire.Frame(recipCard, { Class = "Card", Tone = "Violet", ZIndex = Z + 2 })
	local recipRail = GildedGrimoire.StateStroke(recipCard) :: UIStroke

	local recipPortrait = new("Frame", {
		Name = "PortraitHost", Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 1, -16),
		BackgroundColor3 = Color3.fromRGB(9, 14, 23), ClipsDescendants = true, ZIndex = Z + 3,
	}, recipCard)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, recipPortrait)
	local recipRing = new("UIStroke", { Color = INK, Thickness = 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, recipPortrait)

	local recipPlus = label(recipPortrait, "Title", {
		Size = UDim2.new(1, 0, 1, -30), TextSize = 64, TextColor3 = TEXT.Muted, Text = "+", ZIndex = Z + 4,
	})
	local recipHint = label(recipPortrait, "Body", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -28), Size = UDim2.new(1, 0, 0, 18),
		TextSize = 13, TextColor3 = TEXT.Muted, Text = "Choose a hero", ZIndex = Z + 4,
	})

	local recipArch = new("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -6, 1, -6), Size = UDim2.fromOffset(36, 36),
		BackgroundTransparency = 1, ZIndex = Z + 6,
	}, recipCard)

	recipCard.Activated:Connect(function()
		if self.Busy or self.Picker.Visible then return end
		self:OpenPicker("RECIPIENT", recipCard)
	end)

	-- Recipient details: name, rarity line, level preview, live XP bar and the EXP summary.
	self.RecipientName = label(recipientPanel, "Title", {
		Position = UDim2.fromOffset(14, 272), Size = UDim2.new(1, -28, 0, 24),
		TextSize = 20, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT.Parchment, Text = "No Hero Selected", ZIndex = Z + 2,
	})
	gold(self.RecipientName)

	self.RecipientInfo = label(recipientPanel, "Body", {
		Position = UDim2.fromOffset(14, 298), Size = UDim2.new(1, -28, 0, 16),
		TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT.Muted, Text = "", ZIndex = Z + 2,
	})

	self.LevelLabel = label(recipientPanel, "Title", {
		Position = UDim2.fromOffset(14, 318), Size = UDim2.new(1, -28, 0, 20),
		TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT.Parchment, Text = "Lv. —", ZIndex = Z + 2,
	})

	-- Live XP Bar
	local bar = new("Frame", {
		Name = "XPBar", BackgroundColor3 = Color3.fromRGB(9, 14, 23), BorderSizePixel = 0, ClipsDescendants = true,
		Position = UDim2.fromOffset(14, 342), Size = UDim2.new(1, -28, 0, 20), ZIndex = Z + 2,
	}, recipientPanel)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, bar)
	new("UIStroke", { Color = INK, Thickness = 1.8, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, bar)

	-- Gold EXP bar (Brighter Grimoire) with a translucent gold ghost for the EXP about to be gained.
	local barTone = Kit.Tokens.BarTone.Gold
	self.GainFill = new("Frame", { Name = "Gain", BackgroundColor3 = barTone.Top, BackgroundTransparency = 0.5, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = Z + 3 }, bar)
	self.CurrentFill = new("Frame", { Name = "Current", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = Z + 4 }, bar)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(barTone.Top, barTone.Bottom) }, self.CurrentFill)

	self.XPText = label(bar, "Body", {
		Position = UDim2.new(0, 0, 0, 0), Size = UDim2.fromScale(1, 1),
		TextSize = 13, TextColor3 = Color3.new(1, 1, 1), Text = "", ZIndex = Z + 5,
		TextStrokeColor3 = INK, TextStrokeTransparency = 0,
	})

	self.SummaryLine = label(recipientPanel, "Body", {
		Position = UDim2.fromOffset(14, 366), Size = UDim2.new(1, -28, 0, 44), TextWrapped = true,
		TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = TEXT.Muted,
		Text = "", ZIndex = Z + 2,
	})

	local pickBtn, pickLabel = button(recipientPanel, "Gold", "SELECT HERO", {
		Name = "SelectRecipientButton", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -14),
		Size = UDim2.new(1, -28, 0, 42), ZIndex = Z + 2,
	})
	pickBtn.Activated:Connect(function()
		if self.Recipient then
			self:RemoveRecipient()
		else
			self:OpenPicker("RECIPIENT")
		end
	end)

	self.RecipientSlot = {
		Card = recipCard, Rail = recipRail, Portrait = recipPortrait, Ring = recipRing,
		Plus = recipPlus, Hint = recipHint, Arch = recipArch, ArchRendered = "",
		Button = pickBtn, BtnLabel = pickLabel,
		HeroUUID = nil :: string?, Rendered = "__UNSET__",
	}

	-- RIGHT COLUMN: material heroes to synthesize with.
	local rosterPanel = new("Frame", {
		Name = "RosterPanel", Position = UDim2.fromOffset(16 + LEFT_W + 10, 62), Size = UDim2.new(1, -(16 + LEFT_W + 10 + 16), 0, 474),
		BorderSizePixel = 0, ZIndex = Z,
	}, root)
	GildedGrimoire.Frame(rosterPanel, { Class = "Panel", Tone = "Deep", ZIndex = Z })
	self.RosterPanel = rosterPanel

	-- Empty state: what to do first, with the primary action right there (plan §5.4).
	local empty = new("Frame", {
		Name = "NoRecipientPrompt", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(340, 230), BackgroundTransparency = 1, ZIndex = Z + 2,
	}, rosterPanel)
	local emptyIcon = GrimoireIcons.Create("Summon", 72, empty, Z + 3)
	emptyIcon.AnchorPoint = Vector2.new(0.5, 0)
	emptyIcon.Position = UDim2.fromScale(0.5, 0)
	local emptyTitle = label(empty, "Title", {
		Position = UDim2.fromOffset(0, 80), Size = UDim2.new(1, 0, 0, 30), TextSize = 22, Text = "Pick a hero to level up", ZIndex = Z + 3,
	})
	gold(emptyTitle)
	label(empty, "Body", {
		Position = UDim2.fromOffset(0, 114), Size = UDim2.new(1, 0, 0, 40), TextSize = 14, TextWrapped = true, TextColor3 = TEXT.Muted,
		Text = "Spare heroes become its EXP.", ZIndex = Z + 3,
	})
	Kit.Button.Create(empty, {
		Name = "EmptySelectHeroButton", Text = "Select Hero", Intent = "Primary", Size = "L", Icon = "Add",
		Position = UDim2.new(0.5, 0, 1, -56), AnchorPoint = Vector2.new(0.5, 0), Width = UDim.new(0, 260), ZIndex = Z + 4,
		OnActivate = function()
			if self.Busy or self.Picker.Visible then return end
			self:OpenPicker("RECIPIENT")
		end,
	})
	self.NoRecipientPrompt = empty

	self.RosterHeader = label(rosterPanel, "Title", {
		Position = UDim2.fromOffset(14, 8), Size = UDim2.fromOffset(236, 20), TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left, Text = "MATERIALS", ZIndex = Z + 2,
	})
	gold(self.RosterHeader)

	-- Sort and filter chips (Power, Stars, Level, Hide Protected)
	local controls = new("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 6), Size = UDim2.fromOffset(296, 24),
		BackgroundTransparency = 1, ZIndex = Z + 2,
	}, rosterPanel)
	self.RosterControls = controls
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center,
	}, controls)

	self.SortButtons = {}
	for order, key in { "Power", "Stars", "Level" } do
		local b, l = button(controls, "Slate", string.upper(key), { LayoutOrder = order, Size = UDim2.fromOffset(54, 24), ZIndex = Z + 3 })
		l.TextSize = 11
		b.Activated:Connect(function()
			if self.Busy or self.Picker.Visible or not self.Recipient then return end
			self.Sort = key :: Sort
			self:Render()
		end)
		self.SortButtons[key] = { Button = b, Label = l }
	end

	local fb, fl = button(controls, "Slate", "HIDE PROTECTED", { LayoutOrder = 4, Size = UDim2.fromOffset(119, 24), ZIndex = Z + 3 })
	fl.TextSize = 11
	fb.Activated:Connect(function()
		if self.Busy or self.Picker.Visible or not self.Recipient then return end
		self.HideProtected = not self.HideProtected
		self:Render()
	end)
	self.FilterButton = { Button = fb, Label = fl }

	-- Quick select (FodderSelectRules): one chip per rarity adds (or, when lit, removes) its safe fodder;
	-- FILL TO CAP takes any of them, weakest first, until the recipient reaches its level cap.
	local quick = new("Frame", {
		Name = "QuickSelect", Position = UDim2.fromOffset(12, 36), Size = UDim2.new(1, -24, 0, 26),
		BackgroundTransparency = 1, ZIndex = Z + 2,
	}, rosterPanel)
	self.QuickRow = quick
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, quick)
	self.QuickButtons = {}
	for order, bucket in FodderSelectRules.Buckets do
		local b, l = button(quick, "Slate", string.upper(FodderSelectRules.BucketNames[bucket]), {
			Name = "Quick" .. bucket, LayoutOrder = order, Size = UDim2.fromOffset(122, 26), ZIndex = Z + 3,
		})
		l.TextSize = 12
		b.Activated:Connect(function() self:QuickSelect(bucket) end)
		self.QuickButtons[bucket] = { Button = b, Label = l }
	end
	local fillBtn, fillLabel = button(quick, "Violet", "FILL TO CAP", {
		Name = "QuickFillToCap", LayoutOrder = 10, Size = UDim2.fromOffset(122, 26), ZIndex = Z + 3,
	})
	fillLabel.TextSize = 12
	fillBtn.Activated:Connect(function() self:QuickSelect(nil) end)
	self.FillButton = { Button = fillBtn, Label = fillLabel }

	self.RosterScroll = new("ScrollingFrame", {
		Name = "RosterScroll", Position = UDim2.fromOffset(8, 66), Size = UDim2.new(1, -16, 1, -72),
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5,
		ScrollBarImageColor3 = Color3.fromRGB(240, 196, 110), ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = Z + 2,
	}, rosterPanel)
	new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 12), PaddingBottom = UDim.new(0, 8) }, self.RosterScroll)
	new("UIGridLayout", {
		CellSize = UDim2.fromOffset(CARD_W, CARD_H), CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, self.RosterScroll)

	self.EmptyLabel = label(rosterPanel, "Body", {
		Position = UDim2.fromOffset(16, 90), Size = UDim2.new(1, -32, 1, -98), TextSize = 14, TextWrapped = true, TextColor3 = TEXT.Muted,
		Text = "No material heroes available.", Visible = false, ZIndex = Z + 3,
	})

	-- Footer: a callout next to the actions (plan §4.4), Clear selection, Confirm Synthesize button.
	-- self.Status stays as a hidden label so older code that reads it keeps working.
	self.Status = label(root, "Body", {
		Position = UDim2.fromOffset(22, 546), Size = UDim2.new(1, -410, 0, 42), TextSize = 13, Visible = false,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, TextColor3 = TEXT.Muted, ZIndex = Z + 2, Text = "",
	})
	self.StatusCallout = Kit.Callout.Create(root, {
		Name = "StatusCallout", Position = UDim2.fromOffset(16, 546), Width = UDim.new(1, -394), Height = 42, ZIndex = Z + 2,
	})

	local clearBtn, clearLabel = button(root, "Slate", "CLEAR", {
		Name = "ClearButton",
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -232, 0, 546), Size = UDim2.fromOffset(130, 40), ZIndex = Z + 2,
	})
	clearBtn.Activated:Connect(function()
		if self.Busy or self.Picker.Visible or self.Popup.Visible then return end
		if #self.Donors > 0 then
			self.Donors = {}
			self.Message = ""
			self:QueuePreview()
		end
	end)
	self.ClearButton = { Button = clearBtn, Label = clearLabel }

	local confirmBtn, confirmLabel = button(root, "Action", "SYNTHESIZE", {
		Name = "ConfirmButton",
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 546), Size = UDim2.fromOffset(206, 40), ZIndex = Z + 2,
	})
	confirmBtn.Activated:Connect(function() self:Confirm() end)
	self.ConfirmButton = { Button = confirmBtn, Label = confirmLabel }

	self:BuildPicker()
	self:BuildPopup()

	-- Fit the window inside the safe area; on large screens it grows up to 1.25x. The Synthesis |
	-- Promotion tabs are part of the header, so nothing floats above the window.
	ModalFit.Bind(root, self.Scale, WIDTH, HEIGHT, { MaxScale = 1.25, FillWidth = true })

	self:Render()
	return self
end

function Synth.BuildPopup(self: any)
	local popupZ = Z + 40
	local popup = new("TextButton", {
		Name = "SynthesisPopup", Text = "", AutoButtonColor = false, Selectable = false, Active = true,
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.Scrim, BackgroundTransparency = 0.25,
		BorderSizePixel = 0, Visible = false, ZIndex = popupZ,
	}, self.Root)
	local panel = new("Frame", {
		Name = "Dialog", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(544, 290), BackgroundColor3 = C.Panel, BorderSizePixel = 0, ZIndex = popupZ + 1,
		SelectionGroup = true,
		SelectionBehaviorUp = Enum.SelectionBehavior.Stop, SelectionBehaviorDown = Enum.SelectionBehavior.Stop,
		SelectionBehaviorLeft = Enum.SelectionBehavior.Stop, SelectionBehaviorRight = Enum.SelectionBehavior.Stop,
	}, popup)
	GothicBoxStyle.Apply(panel, { Style = "Window" })
	self.PopupTitle = label(panel, "Title", {
		Name = "Title", Position = UDim2.fromOffset(22, 16), Size = UDim2.new(1, -44, 0, 28),
		TextSize = 22, TextColor3 = TEXT.Gold, ZIndex = popupZ + 2,
	})
	self.PopupMessage = label(panel, "Body", {
		Name = "Message", Position = UDim2.fromOffset(24, 50), Size = UDim2.new(1, -48, 0, 170),
		TextScaled = true, TextWrapped = true, TextTruncate = Enum.TextTruncate.None, RichText = false,
		ZIndex = popupZ + 2,
	})
	new("UITextSizeConstraint", { MinTextSize = 12, MaxTextSize = 17 }, self.PopupMessage)
	self.PopupDismiss, self.PopupDismissLabel = button(panel, "Slate", "OK", {
		Name = "Dismiss", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, -60),
		Size = UDim2.fromOffset(146, 44), ZIndex = popupZ + 2,
	})
	self.PopupProceed, self.PopupProceedLabel = button(panel, "Action", "SYNTHESIZE", {
		Name = "Proceed", Position = UDim2.new(0.5, -2, 1, -60),
		Size = UDim2.fromOffset(208, 44), ZIndex = popupZ + 2,
	})
	self.PopupDismiss.Activated:Connect(function() self:DismissPopup() end)
	self.PopupProceed.Activated:Connect(function()
		local proceed = self.PopupAction
		self:DismissPopup()
		if proceed then proceed() end
	end)
	self.Popup = popup
end

function Synth.ShowPopup(self: any, title: string, message: string, proceedText: string?, proceed: (() -> ())?)
	-- Refusals and notices are toasts now (the material card already shakes); questions use the
	-- kit's confirm dialog.
	if not proceed then
		Kit.Notify.Push("warn", (string.gsub(message, "%s*\n+%s*", " ")))
		return
	end
	Kit.Confirm.Ask({ Tier = "Soft", Title = title, Body = message, ConfirmText = proceedText or "Continue", OnConfirm = proceed })
end

-- The old in-window popup (no longer shown; kept so the guards that read Popup.Visible still work).
function Synth.ShowLegacyPopup(self: any, title: string, message: string, proceedText: string?, proceed: (() -> ())?)
	self.PopupTitle.Text = title
	self.PopupMessage.Text = message
	self.PopupAction = proceed
	self.PopupProceed.Visible = proceed ~= nil
	self.PopupDismissLabel.Text = if proceed then "CANCEL" else "OK"
	self.PopupDismiss.Position = UDim2.new(0.5, if proceed then -87 else 0, 1, -60)
	if proceedText then self.PopupProceedLabel.Text = proceedText end
	self.Popup.Visible = true
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		GuiService.SelectedObject = self.PopupDismiss
	end
end

function Synth.DismissPopup(self: any)
	if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(self.Popup) then
		GuiService.SelectedObject = nil
	end
	self.Popup.Visible = false
	self.PopupAction = nil
end

--============================================================================
-- HERO PICKER (Overlay used to pick the Recipient Hero)
--============================================================================

local function recipientStatus(hero: any): (boolean, string)
	local status = hero.RecipientStatus
	if status and status.Eligible == false then return false, status.Reason or "Unavailable" end
	if hero.ReservedBy or hero.Reserved or hero.OperationReserved or hero.ReservedOperationId then
		return false, "Reserved by another operation"
	end
	if (hero.ComaUntilTimestamp or 0) > os.time() or hero.IsHardAuditComa then
		return false, "Recovering from coma"
	end
	return true, "Ready to receive EXP"
end

function Synth.BuildPicker(self: any)
	self.HeroDrawer = HeroSelectionDrawer.new(self.Root.Parent, Z + 50, function()
		self:Render()
	end)
	self.Picker = self.HeroDrawer.Root
end

function Synth.OpenPicker(self: any, mode: string, returnFocus: GuiObject?)
	if self.Busy or self.Popup.Visible or self.Picker.Visible or not self.Root.Visible then return end
	self.PickerMode = mode
	self:RenderPicker()
	self.HeroDrawer:Open(returnFocus or self.RecipientSlot.Button)
	self:Render()
end

function Synth.RemoveRecipient(self: any)
	if self.Busy or self.Popup.Visible or self.Picker.Visible or not self.Root.Visible or not self.Recipient then return end
	self.Recipient = nil
	self.Donors = {}
	self.Message = ""
	self:QueuePreview()
end

function Synth.Pick(self: any, uuid: string)
	if self.Busy or not self.HeroDrawer.Opened or not self.Root.Visible then return end
	local hero = self.State.Heroes[uuid]
	if not hero or not recipientStatus(hero) then return end
	if self.Recipient ~= uuid then
		self.Recipient = uuid
		self.Donors = {}
		self.Message = ""
		self:QueuePreview() -- advances PreviewSerial before any delayed response can apply
	end
	self.HeroDrawer:Close()
	self:Render()
end

function Synth.RenderPicker(self: any)
	local entries = {}
	for uuid, hero in self.State.Heroes do
		local eligible, status = recipientStatus(hero)
		table.insert(entries, {
			UUID = uuid, Hero = hero, Selected = uuid == self.Recipient, Disabled = not eligible,
			Status = status, Action = if uuid == self.Recipient then "SELECTED" else "SELECT",
		})
	end
	table.sort(entries, function(a, b)
		if a.Selected ~= b.Selected then return a.Selected end
		local ah, bh = a.Hero, b.Hero
		if (ah.Level or 1) ~= (bh.Level or 1) then return (ah.Level or 1) > (bh.Level or 1) end
		if (ah.Stars or 1) ~= (bh.Stars or 1) then return (ah.Stars or 1) > (bh.Stars or 1) end
		if (ah.DisplayName or "") ~= (bh.DisplayName or "") then return (ah.DisplayName or "") < (bh.DisplayName or "") end
		return a.UUID < b.UUID
	end)
	self.HeroDrawer:SetContent("SELECT HERO TO LEVEL UP", "Choose the hero who will receive EXP.", entries, function(uuid)
		self:Pick(uuid)
	end)
end

--============================================================================
-- MATERIAL CARD (right column)
--============================================================================

function Synth.BuildRosterCard(self: any, hero: any): any
	local uuid = hero.UUID
	local card = new("TextButton", {
		Name = "Hero_" .. uuid, Text = "", AutoButtonColor = false, BorderSizePixel = 0, ZIndex = Z + 2,
	}, self.RosterScroll)
	GildedGrimoire.Frame(card, { Class = "Card", Tone = "Violet", ZIndex = Z + 2 })
	local rail = GildedGrimoire.StateStroke(card) :: UIStroke

	local portraitHost = new("Frame", {
		Name = "PortraitHost", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(76, 76),
		BackgroundColor3 = Color3.fromRGB(9, 14, 23), ClipsDescendants = true, ZIndex = Z + 3,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, portraitHost)
	local ring = new("UIStroke", { Color = INK, Thickness = 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, portraitHost)
	HeroCard.Portrait(portraitHost, hero)

	local arch = new("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(0.5, 46, 0, 90), Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1, ZIndex = Z + 7,
	}, card)

	local chipFrame, chipLabel = chip(card, {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(84, 18), Visible = false,
	})

	-- Lock toggle, mirroring the archetype badge: a locked hero is never used as material (PitRequest LOCK).
	-- It sits above the shade, so a locked card can be unlocked right here.
	local lockBtn = new("TextButton", {
		Name = "LockToggle", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0.5, -46, 0, 90), Size = UDim2.fromOffset(24, 24),
		Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.fromRGB(9, 14, 23), BorderSizePixel = 0, ZIndex = Z + 11,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, lockBtn)
	local lockRing = stroke(lockBtn, INK, 1.5, 0)
	local lockIcon = GrimoireIcons.Create("Lock", 18, lockBtn, Z + 12)
	lockIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	lockIcon.Position = UDim2.fromScale(0.5, 0.5)
	-- Dims the padlock while the hero is unlocked.
	local lockDim = new("Frame", {
		Name = "Dim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(9, 14, 23), BackgroundTransparency = 0.35,
		BorderSizePixel = 0, ZIndex = Z + 18,
	}, lockBtn)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, lockDim)
	lockBtn.Activated:Connect(function() self:ToggleLock(uuid) end)

	local name = label(card, "Title", {
		Position = UDim2.fromOffset(4, 88), Size = UDim2.new(1, -8, 0, 17), TextScaled = true, Text = "", ZIndex = Z + 5,
	})
	new("UITextSizeConstraint", { MaxTextSize = 13 }, name)

	local info = label(card, "Body", {
		Position = UDim2.fromOffset(4, 105), Size = UDim2.new(1, -8, 0, 14), TextSize = 11, Text = "", ZIndex = Z + 5,
	})

	local power = label(card, "Number", {
		Position = UDim2.fromOffset(4, 120), Size = UDim2.new(1, -8, 0, 16), TextSize = 13, TextColor3 = TEXT.Gold, Text = "", ZIndex = Z + 5,
	})

	-- "EQUIPPED" indicator at the bottom of the hero card, just below the power level
	local equippedPill = new("Frame", {
		Name = "EquippedPill",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 139),
		Size = UDim2.fromOffset(78, 16),
		BackgroundColor3 = Color3.fromRGB(22, 32, 48),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = Z + 9,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, equippedPill)
	stroke(equippedPill, Color3.fromRGB(215, 175, 95), 1, 0)

	local equippedLabel = label(equippedPill, "Title", {
		Size = UDim2.fromScale(1, 1),
		TextSize = 10,
		TextColor3 = Color3.fromRGB(250, 215, 120),
		Text = "IN SQUAD",
		ZIndex = Z + 10,
	})

	-- Dims heroes that cannot be used as materials
	local shade = new("Frame", {
		Name = "Shade", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(6, 10, 16), BackgroundTransparency = 0.45,
		BorderSizePixel = 0, Visible = false, ZIndex = Z + 8,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, shade)

	-- Golden tint when selected as material
	local selectedTint = new("Frame", {
		Name = "SelectedTint", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(255, 215, 80),
		BackgroundTransparency = 0.88, BorderSizePixel = 0, Visible = false, ZIndex = Z + 8,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, selectedTint)

	-- Green checkmark badge when selected as material
	local selectedBadge = new("Frame", {
		Name = "SelectedBadge", BackgroundColor3 = Color3.fromRGB(46, 175, 75),
		BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 6), Size = UDim2.fromOffset(22, 22),
		ZIndex = Z + 9, Visible = false,
	}, card)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, selectedBadge)
	stroke(selectedBadge, Color3.fromRGB(240, 255, 240), 1.5, 0)

	local stem1 = new("Frame", {
		Name = "CheckStem1", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(8, 12),
		Size = UDim2.fromOffset(3, 8), Rotation = -45, ZIndex = Z + 10,
	}, selectedBadge)
	new("UICorner", { CornerRadius = UDim.new(0, 1) }, stem1)

	local stem2 = new("Frame", {
		Name = "CheckStem2", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(13, 10),
		Size = UDim2.fromOffset(3, 14), Rotation = 45, ZIndex = Z + 10,
	}, selectedBadge)
	new("UICorner", { CornerRadius = UDim.new(0, 1) }, stem2)

	local scale = new("UIScale", {}, card)
	card.MouseEnter:Connect(function() TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1.04 }):Play() end)
	card.MouseLeave:Connect(function() TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play() end)
	card.Activated:Connect(function() self:PressRosterHero(uuid) end)

	return {
		Card = card, Rail = rail, Ring = ring, Arch = arch, ArchRendered = "",
		Chip = chipFrame, ChipLabel = chipLabel, Name = name, Info = info, Power = power,
		EquippedPill = equippedPill, EquippedLabel = equippedLabel,
		Shade = shade, SelectedTint = selectedTint, SelectedBadge = selectedBadge,
		Lock = lockBtn, LockRing = lockRing, LockDim = lockDim,
	}
end

function Synth.GetProjectedState(self: any): (number, number, boolean)
	if not self.Recipient then return 1, 0, false end
	local profile: any = _G.CurrentProfile
	local heroMap = self.State.Heroes
	if (not heroMap or next(heroMap) == nil) and profile and profile.Heroes then
		heroMap = profile.Heroes
	end
	local recipient = heroMap and heroMap[self.Recipient]
	if not recipient then return 1, 0, false end
	local maxLevel = StatFormulas.GetMaxLevel(recipient.Stars)
	if (recipient.Level or 1) >= maxLevel then
		return recipient.Level or 1, recipient.XP or 0, true
	end
	if #self.Donors == 0 then
		return recipient.Level or 1, recipient.XP or 0, false
	end
	local research = profile and profile.UnlockedResearch or {}
	local totalXP = 0
	for _, donorUUID in ipairs(self.Donors) do
		local donor = heroMap and heroMap[donorUUID]
		if donor then
			local breakdown = PitMath.GetSynthesisXP(donor, recipient, research)
			totalXP += breakdown.Final
		end
	end
	local projLevel, projXP, isCap = PitMath.GetProjectedLevel(recipient, totalXP)
	return projLevel, projXP, isCap
end

function Synth.PressRosterHero(self: any, uuid: string)
	if self.Busy or self.Popup.Visible or self.Picker.Visible or not self.Recipient then return end
	local hero = self.State.Heroes[uuid]
	if not hero then return end

	-- 1. If this hero is the recipient:
	if uuid == self.Recipient then
		self:ShowPopup("MATERIAL UNAVAILABLE", "This hero is the recipient and cannot be used as its own material.")
		return
	end

	-- 2. If this hero is equipped in your squad:
	if isSquad(hero) then
		self:ShowPopup("MATERIAL UNAVAILABLE", "This hero is equipped in your squad and cannot be used as material.")
		return
	end

	-- 3. If already selected as a material: deselect it!
	local donorIdx = table.find(self.Donors, uuid)
	if donorIdx then
		table.remove(self.Donors, donorIdx)
		self.Message = ""
		self:QueuePreview()
		return
	end

	-- 4. Check if recipient is already at MaxLevel
	local recipient = self.State.Heroes[self.Recipient]
	if recipient then
		local maxLevel = StatFormulas.GetMaxLevel(recipient.Stars)
		if (recipient.Level or 1) >= maxLevel then
			self:ShowPopup("MAX LEVEL REACHED", "Max level. Promote this hero to raise the cap.")
			return
		end
	end

	-- 5. Check if projected level has already reached MaxLevel
	local projLevel, _, isCap = self:GetProjectedState()
	if isCap then
		self:ShowPopup("MAX LEVEL REACHED", "The recipient will already reach their current Star Level Cap with the selected materials.\n\nPromote their star tier after synthesis, or unselect materials to choose others.")
		return
	end

	-- 6. Check eligibility as a donor material:
	local eligible, reason, _ = checkDonorEligibility(hero, self.Recipient)
	if not eligible then
		self:ShowPopup("MATERIAL UNAVAILABLE", reason)
		return
	end

	-- 7. Check against server limit
	local maxLimit = PitBalanceConfig.MaxDonors or 100
	if #self.Donors >= maxLimit then
		self:ShowPopup("MATERIAL LIMIT", string.format("Maximum material limit (%d) reached.", maxLimit))
		return
	end

	-- 8. Add to materials!
	table.insert(self.Donors, uuid)
	self.Message = ""
	self:QueuePreview()
end

local function isArmed(hero: any): boolean
	local profile: any = _G.CurrentProfile
	local live = profile and profile.Heroes and profile.Heroes[hero.UUID] or hero
	return live.EquippedArtifactUUID ~= nil and live.EquippedArtifactUUID ~= ""
end

-- Safe fodder for quick select, weakest first (FodderSelectRules.Pool).
function Synth.QuickPool(self: any): { any }
	local list = {}
	for uuid, hero in self.State.Heroes or {} do
		if uuid ~= self.Recipient and not isStationed(hero) then table.insert(list, hero) end
	end
	return FodderSelectRules.Pool(list, function(hero)
		return (checkDonorEligibility(hero, self.Recipient))
	end, isArmed)
end

-- A rarity chip (bucket) or FILL TO CAP (nil). A lit chip removes that rarity's materials instead.
function Synth.QuickSelect(self: any, bucket: string?)
	if self.Busy or self.Popup.Visible or self.Picker.Visible or not self.Recipient then return end
	local heroes = self.State.Heroes or {}
	local recipient = heroes[self.Recipient]
	if not recipient then return end
	local pool = self:QuickPool()
	local name = if bucket then FodderSelectRules.BucketNames[bucket] else nil
	if bucket then
		local counts = FodderSelectRules.Counts(pool, self.Donors, heroes)
		if counts[bucket].Selected > 0 then
			local left, removed = FodderSelectRules.Remove(self.Donors, heroes, bucket :: any)
			self.Donors = left
			self.Message = ""
			Kit.Notify.Push("info", string.format("%s cleared|%d removed", name :: string, removed))
			self:QueuePreview()
			return
		end
	end
	local profile: any = _G.CurrentProfile
	local donors, added, stop = FodderSelectRules.Add(recipient, pool, self.Donors, heroes, {
		Bucket = bucket :: any, MaxDonors = PitBalanceConfig.MaxDonors, Research = profile and profile.UnlockedResearch or {},
	})
	if added == 0 then
		UIFeel.Deny(if bucket then self.QuickButtons[bucket].Button else self.FillButton.Button)
		if stop == "CAP" then
			Kit.Notify.Push("warn", "Level cap reached|Promote this hero to feed more")
		elseif stop == "LIMIT" then
			Kit.Notify.Push("warn", string.format("Material limit|%d heroes at most", PitBalanceConfig.MaxDonors))
		else
			Kit.Notify.Push("warn", string.format("No spare %s|Locked and armed heroes are skipped",
				if name then name .. "s" else "fodder"))
		end
		return
	end
	self.Donors = donors
	self.Message = ""
	local headline = string.format("%d %s added", added, if name then name .. (if added == 1 then "" else "s") else (if added == 1 then "hero" else "heroes"))
	local detail = if stop == "CAP" then "Level cap reached" elseif stop == "LIMIT" then "Material limit reached" else "Weakest first"
	Kit.Notify.Push("success", headline .. "|" .. detail)
	self:QueuePreview()
end

-- Locks or unlocks a hero from its material card (PitRequest LOCK). A locked hero leaves the selection.
function Synth.ToggleLock(self: any, uuid: string)
	if self.Busy or self.Popup.Visible or self.Picker.Visible or self.LockBusy[uuid] then return end
	local hero = self.State.Heroes[uuid]
	if not hero then return end
	local locked = not (hero.Locked or hero.Favorite or hero.Favorited)
	self.LockBusy[uuid] = true
	local session = self.SessionSerial
	task.spawn(function()
		local response = self:Request("LOCK", { Hero = uuid, Locked = locked })
		if not response.Success and tostring(response.Message):find("wait") then
			task.wait(0.3)
			response = self:Request("LOCK", { Hero = uuid, Locked = locked })
		end
		self.LockBusy[uuid] = nil
		if session ~= self.SessionSerial or not self.Root.Visible then return end
		if not response.Success then
			Kit.Notify.Push("warn", "Can't change lock|" .. tostring(response.Message or "Try again."))
			return
		end
		local delta = response.Delta
		local updated = delta and delta.Heroes and delta.Heroes[uuid]
		if updated then
			self.State.Heroes[uuid] = updated
		else
			hero.Locked = locked
			if not locked then hero.Favorite, hero.Favorited = false, nil end
		end
		if locked then
			local index = table.find(self.Donors, uuid)
			if index then table.remove(self.Donors, index) end
		end
		self:QueuePreview()
	end)
end

--============================================================================
-- SERVER REQUESTS
--============================================================================

function Synth.Request(self: any, command: string, payload: any?): any
	local ok, response = pcall(function() return self.Remote:InvokeServer(command, payload) end)
	if not ok or type(response) ~= "table" then return { Success = false, Message = "The Synthesis chamber could not respond. Please try again." } end
	return response
end

function Synth.Refresh(self: any, attempt: number?)
	local session = self.SessionSerial
	task.spawn(function()
		local response = self:Request("STATE")
		if not self.Root.Visible or session ~= self.SessionSerial then return end
		if not response.Success then
			if (attempt or 0) < 3 then task.delay(0.5, function() if session == self.SessionSerial and self.Root.Visible then self:Refresh((attempt or 0) + 1) end end) end
			return
		end
		self.State = response.State or { Heroes = {} }
		self.State.Heroes = self.State.Heroes or {}
		if self.Recipient and not self.State.Heroes[self.Recipient] then
			self.Recipient = nil
			self.Donors = {}
			self.Message = ""
		end
		for i = #self.Donors, 1, -1 do
			local uuid = self.Donors[i]
			local hero = self.State.Heroes[uuid]
			if not hero or not checkDonorEligibility(hero, self.Recipient) then
				table.remove(self.Donors, i)
			end
		end
		self:QueuePreview()
		if self.Picker.Visible then self:RenderPicker() end
	end)
end

function Synth.ComputeOptimisticPreview(self: any): any?
	if not self.Recipient or #self.Donors == 0 then return nil end
	local profile: any = _G.CurrentProfile
	local heroMap = self.State.Heroes
	if (not heroMap or next(heroMap) == nil) and profile and profile.Heroes then
		heroMap = profile.Heroes
	end
	local recipient = heroMap and heroMap[self.Recipient]
	if not recipient then return nil end

	local donorList = {}
	for _, uuid in ipairs(self.Donors) do
		local donor = heroMap and heroMap[uuid]
		if donor then
			table.insert(donorList, donor)
		end
	end
	if #donorList == 0 then return nil end

	local ok, preview = pcall(function()
		local research = profile and profile.UnlockedResearch or {}
		local xp = { Base = 0, Final = 0, Efficiency = 1, ResearchBonus = 0, Breakdown = {} }
		for _, donor in ipairs(donorList) do
			local breakdown = PitMath.GetSynthesisXP(donor, recipient, research)
			breakdown.UUID, breakdown.Name = donor.UUID, donor.DisplayName
			xp.Base += breakdown.Base
			xp.Final += breakdown.Final
			xp.ResearchBonus = breakdown.ResearchBonus
			table.insert(xp.Breakdown, breakdown)
		end
		if xp.Base > 0 then
			local weighted = 0
			for _, part in ipairs(xp.Breakdown) do weighted += part.Base * part.Efficiency end
			xp.Efficiency = weighted / xp.Base
		end
		local after, overflow = PitMath.AdvanceXP(recipient, xp.Final)
		xp.Applied = math.max(0, xp.Final - overflow.Rejected)

		local warnings = {}
		if xp.Efficiency < 1 then
			table.insert(warnings, "Low-level materials give reduced EXP.")
		end

		return {
			Action = "SYNTHESIS",
			CanCommit = true,
			Reason = "",
			Recipient = PitMath.Copy(recipient),
			Before = PitMath.Snapshot(recipient, profile),
			After = PitMath.Snapshot(after, profile),
			XP = xp,
			Costs = { Gold = PitMath.GetSynthesisGoldCost(xp.Applied) },
			Donors = donorList,
			Warnings = warnings,
			RequiresRareConfirmation = false,
			RequiresOverflowConfirmation = (overflow and overflow.Rejected > 0),
			SuccessChance = 1,
		}
	end)

	if ok and preview then
		return preview
	end
	return nil
end

function Synth.QueuePreview(self: any)
	self.PreviewSerial += 1
	local serial = self.PreviewSerial

	self.Loading = self.Recipient ~= nil and #self.Donors > 0
	self.Preview = if self.Loading then self:ComputeOptimisticPreview() else nil
	self.PreviewError = nil
	self:Render()

	if not self.Loading then return end

	task.delay(0.15, function()
		if serial ~= self.PreviewSerial or not self.Root.Visible then return end
		local response = self:Request("PREVIEW", { Action = "SYNTHESIS", Recipient = self.Recipient, Donors = table.clone(self.Donors) })
		if serial ~= self.PreviewSerial then return end
		if not response.Success and tostring(response.Message):find("wait") then
			task.delay(0.3, function() if serial == self.PreviewSerial then self:QueuePreview() end end)
			return
		end
		self.Loading = false
		if response.Success and type(response.Preview) == "table" then
			self.Preview = response.Preview
		else
			self.PreviewError = response.Message or "Preview unavailable."
		end
		self:Render()
	end)
end

function Synth.Confirm(self: any)
	if self.Busy or self.Loading or self.Popup.Visible or self.Picker.Visible then return end
	local preview = self.Preview
	if not self.Recipient then
		self:ShowPopup("SYNTHESIS UNAVAILABLE", "Pick a hero to level up first.")
		return
	end
	local recipient = self.State.Heroes[self.Recipient]
	if recipient and (recipient.Level or 1) >= StatFormulas.GetMaxLevel(recipient.Stars) then
		self:ShowPopup("MAX LEVEL REACHED", "Max level. Promote this hero to raise the cap.")
		return
	end
	if #self.Donors == 0 then
		self:ShowPopup("SYNTHESIS UNAVAILABLE", "Pick at least one material hero.")
		return
	end
	if self.PreviewError then
		self:QueuePreview()
		return
	end
	if not preview or not preview.CanCommit or not preview.Token then
		local reason = (preview and preview.Reason and preview.Reason ~= "" and preview.Reason) or "Not enough Gold or requirements not met."
		UIFeel.Deny(self.ConfirmButton and self.ConfirmButton.Button)
		Kit.Notify.Push("warn", "Cannot synthesize|" .. reason)
		return
	end
	if #preview.Warnings > 0 then
		-- Rare donors are a Hard confirm (plan §6): arms after a second and lists who is consumed.
		-- Other warnings (EXP past the level cap) are a Soft confirm.
		local overflow = preview.RequiresOverflowConfirmation == true
		local rareTier = Kit.Rules.ConfirmTier("SYNTHESIS", { RequiresRareConfirmation = preview.RequiresRareConfirmation })
		local items = {}
		for _, donor in preview.Donors or {} do
			table.insert(items, string.format("%s · %s Lv.%d", donor.DisplayName or "Hero", stars(donor.Stars), donor.Level or 1))
		end
		Kit.Confirm.Ask({
			Tier = if rareTier ~= "None" then rareTier else "Soft",
			Title = if overflow then "EXP past the level cap" else "Consume these heroes?",
			Body = table.concat(preview.Warnings, "\n"),
			Items = items,
			ConfirmText = if overflow then "Synthesize anyway" else "Synthesize",
			OnConfirm = function() self:Commit(preview) end,
		})
		return
	end
	self:Commit(preview)
end

-- A fresh preview that still promises what the player confirmed (same EXP, same warnings).
local function sameResult(old: any, fresh: any): boolean
	if type(fresh) ~= "table" or not fresh.CanCommit or not fresh.Token then return false end
	local oldXP, newXP = old.XP or {}, fresh.XP or {}
	return #(fresh.Donors or {}) == #(old.Donors or {}) and #(fresh.Warnings or {}) == #(old.Warnings or {})
		and (newXP.Applied or newXP.Final) == (oldXP.Applied or oldXP.Final)
		and (fresh.After and fresh.After.Level) == (old.After and old.After.Level)
end

function Synth.Commit(self: any, preview: any)
	if self.Busy or self.Loading or self.Picker.Visible or not self.Root.Visible then return end
	if not preview.Token or preview ~= self.Preview or #preview.Donors ~= #self.Donors then
		self.Message = "Selection changed. Confirm again."
		self:QueuePreview()
		return
	end
	local recipientSnapshot = self.State.Heroes and self.Recipient and self.State.Heroes[self.Recipient]
	local donorSnapshots: { any } = {}
	for _, dUUID in ipairs(self.Donors) do
		local d = self.State.Heroes and self.State.Heroes[dUUID]
		if d then table.insert(donorSnapshots, table.clone(d)) end
	end
	local profile: any = _G.CurrentProfile
	local equippedArt = if recipientSnapshot and recipientSnapshot.EquippedArtifactUUID and profile and profile.Artifacts
		then profile.Artifacts[recipientSnapshot.EquippedArtifactUUID]
		else nil

	self.Busy = true
	UIFeel.Haptic("Charge")
	self:Render()
	task.spawn(function()
		local function send(p: any): any
			return self:Request("COMMIT", {
				Token = p.Token,
				ConfirmRare = p.RequiresRareConfirmation == true,
				ConfirmOverflow = p.RequiresOverflowConfirmation == true,
			})
		end
		local response = send(preview)
		if not response.Success and response.Stale then
			-- The token aged out or the roster moved. Ask again; when the result is the one the
			-- player already confirmed, finish the synthesis without a second click.
			local request = { Action = "SYNTHESIS", Recipient = self.Recipient, Donors = table.clone(self.Donors) }
			local again = self:Request("PREVIEW", request)
			if not again.Success and tostring(again.Message):find("wait") then
				task.wait(0.4)
				again = self:Request("PREVIEW", request)
			end
			if again.Success and sameResult(preview, again.Preview) then
				response = send(again.Preview)
			elseif again.Success and type(again.Preview) == "table" then
				self.Busy, self.Preview = false, again.Preview
				self.PreviewError = nil
				self.Message = "The result changed. Confirm again."
				self:Render()
				return
			end
		end
		self.Preview = nil
		if response.Success then
			local result = response.Result or {}
			local gained = result.XP and (result.XP.Applied or result.XP.Final) or 0
			local before, after = result.Before, result.After
			self.Message = string.format("Synthesis complete! +%d EXP%s", gained,
				(before and after and after.Level > before.Level) and string.format("  ·  Lv. %d → Lv. %d", before.Level, after.Level) or "")
			local returned = #(result.Unequips or {})
			local delta = response.Delta
			if delta then
				for uuid, hero in delta.Heroes or {} do self.State.Heroes[uuid] = hero end
				for _, uuid in delta.Removed or {} do self.State.Heroes[uuid] = nil end
			end
			self.Donors = {}
			if self.ActivePreviewTween then
				self.ActivePreviewTween:Cancel()
				self.ActivePreviewTween = nil
			end
			local leveledUp = (before ~= nil and after ~= nil and after.Level > before.Level)

			-- Play the 3D Arcane Infusion cutscene inside The Pit!
			local cutscene = getPitCutscene()
			local updatedRecipient = (self.Recipient and self.State.Heroes[self.Recipient]) or recipientSnapshot
			-- The Pit Ceremony level (GDD §4.1.1): New only plays the ritual for a level-up; Quick shows the 2D result.
			local wantsRitual = CeremonyRules.ResolvePit(CeremonyClient.Level("Pit"), "SYNTHESIS", leveledUp, CeremonyClient.ForcesQuick())
			if wantsRitual and cutscene and cutscene.PlaySynthesis and self.Root.Parent and self.Root.Visible and updatedRecipient then
				self.InCutscene = true
				self.Root.Visible = false
				self.Scrim.Visible = false
				local okCut, errCut = pcall(function()
					local res = cutscene.PlaySynthesis({
						Recipient = updatedRecipient,
						Donors = donorSnapshots,
						XPGained = gained,
						Before = before,
						After = after,
						EquippedArtifact = equippedArt,
					})
					CeremonyClient.NoteSkip("Pit", type(res) == "table" and res.Skipped == true)
				end)
				if not okCut then
					warn("[SynthesisController] PitRitualCutscene.PlaySynthesis failed:", errCut)
				end
				self.InCutscene = false
				if self.Root.Parent then
					local parentGui = self.Root:FindFirstAncestorOfClass("ScreenGui")
					if parentGui then parentGui.Enabled = true end
					self.Root.Visible = true
					self.Scrim.Visible = true
					if self.Scale and self.Scale.Scale < 0.25 then
						self.Scale.Scale = 1
					end
				end
			else
				self:Celebrate(leveledUp)
			end
			self.Busy = false
			if returned > 0 then
				Kit.Notify.Push("info", string.format("Weapons returned|%d back in your backpack", returned))
			end
		else
			self.Busy = false
			UIFeel.Deny(self.ConfirmButton and self.ConfirmButton.Button)
			self:ShowPopup("SYNTHESIS UNAVAILABLE", response.Message or "Synthesis failed. Check your selection.")
			self:QueuePreview()
		end
		if not self.Root.Parent then return end
		self:Render()
		if response.Success then
			UIFeel.Pop(self.RecipientSlot.Card, 0.08)
		end
		task.delay(0.5, function() if self.Root.Visible and not self.Busy then self:Refresh() end end)
	end)
end

--============================================================================
-- RENDERING
--============================================================================

-- The auto-feed button: shown while AutoSynthFodder is on and a recipient is chosen; ON when it is the marked hero.
function Synth.RenderAutoFeed(self: any)
	local on = EconomyTuning.Read("AutoSynthFodder", game:GetService("Players").LocalPlayer) == true
	self.AutoFeedButton.Visible = on and self.Recipient ~= nil
	if not self.AutoFeedButton.Visible then return end
	local marked = self.State.AutoSynthTarget ~= nil and self.State.AutoSynthTarget == self.Recipient
	self.AutoFeedLabel.Text = if marked then "AUTO-FEED ✓" else "SET AUTO-FEED"
	self.AutoFeedLabel.TextColor3 = if marked then Color3.fromRGB(255, 226, 150) else Color3.new(1, 1, 1)
end

-- Marks the chosen recipient as the auto-feed hero, or clears the mark when it already is.
function Synth.ToggleAutoFeed(self: any)
	if self.Busy or not self.Recipient then return end
	local clear = self.State.AutoSynthTarget == self.Recipient
	self.Busy = true
	task.spawn(function()
		local response = self:Request("AUTO_TARGET", { Hero = if clear then nil else self.Recipient })
		self.Busy = false
		if response.Success then
			self.State.AutoSynthTarget = response.AutoSynthTarget
		end
		self.Message = tostring(response.Message or "")
		self:Render()
	end)
end

function Synth.Render(self: any)
	local profile: any = _G.CurrentProfile
	local heroes = self.State.Heroes or {}
	self:RenderAutoFeed()

	-- Prune any donors that have become ineligible
	for i = #self.Donors, 1, -1 do
		local uuid = self.Donors[i]
		local hero = heroes[uuid]
		local eligible = hero and checkDonorEligibility(hero, self.Recipient)
		if not eligible then
			table.remove(self.Donors, i)
		end
	end

	-- Training multiplier for hero power calculation
	local mult = 1
	for uuid, reported in pairs(profile and profile.SquadPowerByHero or {}) do
		local h = heroes[uuid]
		local base = h and StatFormulas.GetHeroPower(h, StatFormulas.GetEquippedArtifact(profile, h))
		if base and base > 0 then mult = reported / base break end
	end

	local recipient = self.Recipient and heroes[self.Recipient]
	local recipientMaxLevel = if recipient then StatFormulas.GetMaxLevel(recipient.Stars) else 10
	local isRecipientMaxLevel = if recipient then (recipient.Level or 1) >= recipientMaxLevel else false

	if isRecipientMaxLevel and #self.Donors > 0 then
		self.Donors = {}
	end

	local projLevel, projXP, isProjectedMax = self:GetProjectedState()

	-- 1. Left column: the recipient card and its details
	local recipSlot = self.RecipientSlot
	recipSlot.Plus.Visible = recipient == nil
	recipSlot.Hint.Visible = recipient == nil

	local recipKey = if recipient then recipient.UUID else "__EMPTY__"
	if recipSlot.Rendered ~= recipKey then
		recipSlot.Rendered = recipKey
		for _, c in recipSlot.Portrait:GetChildren() do
			if c:IsA("GuiObject") and c ~= recipSlot.Plus and c ~= recipSlot.Hint then c:Destroy() end
		end
		if recipient then
			HeroCard.Portrait(recipSlot.Portrait, recipient)
		end
	end
	recipSlot.ArchRendered = setArchetype(recipSlot.Arch, recipSlot.ArchRendered, recipient and recipient.Archetype)

	local recipRarity = recipient and Theme.RarityColor(StatFormulas.GetHeroRarity(recipient)) or INK
	recipSlot.Ring.Color = if recipient then recipRarity else INK
	-- Secondary: the empty state on the right carries the primary "Select Hero".
	retone(recipSlot.Button, recipSlot.BtnLabel, if recipient then "Slate" else "Violet", if recipient then "REMOVE HERO" else "SELECT HERO")
	recipSlot.Rail.Color = if recipient then TEXT.Gold else Color3.fromRGB(96, 146, 190)

	local preview = self.Preview
	local before = preview and preview.Before
	local after = preview and preview.After
	local gained = if #self.Donors > 0 and preview and preview.XP then (preview.XP.Applied or preview.XP.Final or 0) else 0

	if recipient then
		self.RecipientName.Text = recipient.DisplayName or "Hero"
		self.RecipientInfo.Text = string.format("%s  ·  %s  ·  %s", stars(recipient.Stars), recipient.Archetype or "", abbreviate(powerOf(profile, recipient, mult)) .. " PWR")
		self.RecipientInfo.TextColor3 = recipRarity

		local currentLevel, currentExp = recipient.Level or 1, recipient.XP or 0
		local currentMaxExp = StatFormulas.GetXPRequiredForNextLevel(currentLevel, recipient.Stars)
		local safeMax = math.max(1, currentMaxExp)

		if isRecipientMaxLevel then
			if self.ActivePreviewTween then
				self.ActivePreviewTween:Cancel()
				self.ActivePreviewTween = nil
			end
			self.CurrentFill.Size = UDim2.fromScale(1, 1)
			self.GainFill.Size = UDim2.fromScale(1, 1)
			self.GainFill.Visible = false
			self.LastRecipientUID = recipient.UUID
			self.LastBaseRatio = 1
			self.LastTotalRatio = 1

			self.LevelLabel.Text = string.format("Lv. %d  (CAP: Lv. %d — MAX)", currentLevel, recipientMaxLevel)
			self.XPText.Text = "MAX LEVEL REACHED"
			self.SummaryLine.Text = '<font color="#EF8078"><b>MAX LEVEL</b></font><br/><font color="#94A3B8">Promote this hero to keep levelling.</font>'
		else
			local baseRatio = math.clamp(currentExp / safeMax, 0, 1)
			local targetTotalRatio = baseRatio

			if #self.Donors > 0 and gained > 0 then
				targetTotalRatio = math.clamp((currentExp + gained) / safeMax, baseRatio, 1)
			end

			local isSameHero = (self.LastRecipientUID == recipient.UUID)

			-- 1. Blue Base EXP Bar:
			-- Locked steadily at baseRatio. Never snaps to 0 or resets when materials are added/removed.
			self.CurrentFill.Size = UDim2.fromScale(baseRatio, 1)

			-- 2. Labels update
			if before and after and #self.Donors > 0 then
				local levelGain = after.Level - before.Level
				if isProjectedMax then
					self.LevelLabel.Text = string.format('Lv. %d  <font color="#39E81E">→  Lv. %d (CAP)</font>', before.Level, after.Level)
					local displayMax = StatFormulas.GetXPRequiredForNextLevel(after.Level, after.Stars or recipient.Stars)
					self.XPText.Text = string.format("%d / %d EXP (+%d EXP) [CAP REACHED]", after.XP or 0, displayMax, gained)
					self.SummaryLine.Text = string.format('<b><font color="#4ADE80">MAX LEVEL REACHED (Lv. %d)</font></b>  ·  +%s EXP from %d material%s<br/><font color="#94A3B8">Level cap reached.</font>',
						recipientMaxLevel, abbreviate(gained), #self.Donors, if #self.Donors == 1 then "" else "s")
				else
					self.LevelLabel.Text = string.format('Lv. %d  <font color="#39E81E">→  Lv. %d</font>%s', before.Level, after.Level,
						if levelGain > 0 then string.format(" (+%d Lvl%s)", levelGain, if levelGain == 1 then "" else "s") else "")
					local displayMax = StatFormulas.GetXPRequiredForNextLevel(after.Level, after.Stars or recipient.Stars)
					self.XPText.Text = string.format("%d / %d EXP (+%d EXP)", after.XP or 0, displayMax, gained)
					if preview and preview.XP then
						self.SummaryLine.Text = string.format('<b><font color="#4ADE80">+%s EXP</font></b> from %d material%s  ·  Efficiency: %d%%',
							abbreviate(gained), #self.Donors, if #self.Donors == 1 then "" else "s", math.floor((preview.XP.Efficiency or 1) * 100 + 0.5))
					end
				end
			else
				self.LevelLabel.Text = string.format("Lv. %d  (Cap: Lv. %d)", currentLevel, recipientMaxLevel)
				self.XPText.Text = string.format("%d / %d EXP", currentExp, safeMax)
				self.SummaryLine.Text = '<font color="#94A3B8">Pick material heroes on the right.</font>'
			end

			-- 3. Green Preview EXP Bar Tweening
			if not isSameHero then
				if self.ActivePreviewTween then
					self.ActivePreviewTween:Cancel()
					self.ActivePreviewTween = nil
				end
				self.GainFill.Size = UDim2.fromScale(baseRatio, 1)
				self.GainFill.Visible = (targetTotalRatio > baseRatio)
				self.LastRecipientUID = recipient.UUID
				self.LastBaseRatio = baseRatio
				self.LastTotalRatio = baseRatio

				if targetTotalRatio > baseRatio then
					local tween = TweenService:Create(self.GainFill, BAR_TWEEN_INFO, {
						Size = UDim2.fromScale(targetTotalRatio, 1),
					})
					self.ActivePreviewTween = tween
					tween.Completed:Connect(function(playbackState)
						if playbackState == Enum.PlaybackState.Completed and self.ActivePreviewTween == tween then
							self.ActivePreviewTween = nil
						end
					end)
					tween:Play()
					self.LastTotalRatio = targetTotalRatio
				end
			else
				local targetChanged = math.abs(self.LastTotalRatio - targetTotalRatio) > 0.0005
				if targetChanged then
					if self.ActivePreviewTween then
						self.ActivePreviewTween:Cancel()
						self.ActivePreviewTween = nil
					end

					self.GainFill.Visible = true

					local tween = TweenService:Create(self.GainFill, BAR_TWEEN_INFO, {
						Size = UDim2.fromScale(targetTotalRatio, 1),
					})
					self.ActivePreviewTween = tween

					tween.Completed:Connect(function(playbackState)
						if playbackState == Enum.PlaybackState.Completed then
							if self.ActivePreviewTween == tween then
								self.ActivePreviewTween = nil
							end
							if #self.Donors == 0 and self.GainFill.Size.X.Scale <= baseRatio + 0.005 then
								self.GainFill.Visible = false
							end
						end
					end)

					tween:Play()
					self.LastTotalRatio = targetTotalRatio
				end
			end
		end
	else
		self.RecipientName.Text = "No Hero Selected"
		self.RecipientInfo.Text = "Receives EXP"
		self.RecipientInfo.TextColor3 = TEXT.Muted
		self.LevelLabel.Text = '<font color="#94A3B8">Lv. —</font>'
		if self.ActivePreviewTween then
			self.ActivePreviewTween:Cancel()
			self.ActivePreviewTween = nil
		end
		self.CurrentFill.Size = UDim2.fromScale(0, 1)
		self.GainFill.Size = UDim2.fromScale(0, 1)
		self.GainFill.Visible = false
		self.XPText.Text = ""
		self.SummaryLine.Text = '<font color="#94A3B8">Pick a hero to level up.</font>'
		self.LastRecipientUID = nil
		self.LastBaseRatio = 0
		self.LastTotalRatio = 0
	end

	local hasRecipient = recipient ~= nil
	local materialEnabled = hasRecipient and not self.Busy and not self.Picker.Visible and not isRecipientMaxLevel
	self.ScreenState = if self.Busy then "Submitting" elseif self.Picker.Visible then "PickerOpen"
		elseif not recipient then "NoRecipient" elseif #self.Donors > 0 then "MaterialsSelected" else "RecipientSelected"
	self.NoRecipientPrompt.Visible = not hasRecipient
	self.RosterHeader.Visible = hasRecipient
	self.RosterControls.Visible = hasRecipient
	self.QuickRow.Visible = hasRecipient
	self.RosterScroll.Visible = hasRecipient
	self.RecipientSlot.Button.Interactable = not self.Busy and not self.Picker.Visible
	self.RecipientSlot.Card.Interactable = not self.Busy and not self.Picker.Visible
	self.RosterScroll.ScrollingEnabled = materialEnabled
	self.ClearButton.Button.Interactable = materialEnabled
	self.FilterButton.Button.Interactable = materialEnabled
	for _, item in self.SortButtons do item.Button.Interactable = materialEnabled end
	for _, item in self.QuickButtons do item.Button.Interactable = materialEnabled end
	self.FillButton.Button.Interactable = materialEnabled

	-- 2. Sort / filter buttons
	for key, b in self.SortButtons do
		retone(b.Button, b.Label, if self.Sort == key then "Gold" else "Slate", string.upper(key))
	end
	retone(self.FilterButton.Button, self.FilterButton.Label, if self.HideProtected then "Gold" else "Slate", "HIDE PROTECTED")

	-- Quick select chips: "COMMON ×11" when off; lit as "COMMON 4/11" (selected / safe) when some are picked.
	if hasRecipient then
		local counts = FodderSelectRules.Counts(self:QuickPool(), self.Donors, heroes)
		for bucket, item in self.QuickButtons do
			local count = counts[bucket]
			local name = string.upper(FodderSelectRules.BucketNames[bucket])
			if count.Selected > 0 then
				retone(item.Button, item.Label, "Gold", string.format("%s %d/%d", name, count.Selected, math.max(count.Total, count.Selected)))
			else
				retone(item.Button, item.Label, "Slate", string.format("%s ×%d", name, count.Total))
				if count.Total == 0 then item.Label.TextColor3 = TEXT.Muted end
			end
		end
	end

	-- 3. Right column: material hero cards
	local heroList = {}
	local hiddenCount = 0
	local heroPower: { [string]: number } = {}
	local materialHeroes = if hasRecipient then heroes else {}
	for _, h in pairs(materialHeroes) do
		-- The selected recipient hero never shows in the material heroes section, even if equipped in squad
		if self.Recipient and h.UUID == self.Recipient then
			continue
		end
		-- Heroes stationed in buildings (Training, Guard Post, Market, Blessing, etc.) never show up
		if isStationed(h) then
			continue
		end
		heroPower[h.UUID] = powerOf(profile, h, mult)
		if self.HideProtected then
			-- Locked heroes stay visible so their lock can be undone from the card.
			local eligible, _, tag = checkDonorEligibility(h, self.Recipient)
			if not eligible and tag ~= "Locked" then
				hiddenCount += 1
				continue
			end
		end
		table.insert(heroList, h)
	end

	table.sort(heroList, function(a, b)
		local ka = if self.Sort == "Stars" then (a.Stars or 1) elseif self.Sort == "Level" then (a.Level or 1) else heroPower[a.UUID]
		local kb = if self.Sort == "Stars" then (b.Stars or 1) elseif self.Sort == "Level" then (b.Level or 1) else heroPower[b.UUID]
		if ka ~= kb then return ka > kb end
		if (a.DisplayName or "") ~= (b.DisplayName or "") then
			return (a.DisplayName or "") < (b.DisplayName or "")
		end
		return a.UUID < b.UUID
	end)

	local selectedCount = #self.Donors
	if isRecipientMaxLevel then
		self.RosterHeader.Text = "MATERIALS  ·  MAX LEVEL"
	elseif isProjectedMax then
		self.RosterHeader.Text = string.format("MATERIALS  (%d)  ·  %d SELECTED  ·  CAP", #heroList, selectedCount)
	else
		self.RosterHeader.Text = string.format("MATERIALS  (%d)%s", #heroList,
			if selectedCount > 0 then string.format("  ·  %d SELECTED", selectedCount) else "")
	end

	self.EmptyLabel.Visible = hasRecipient and #heroList == 0
	self.EmptyLabel.Text = if self.HideProtected and hiddenCount > 0
		then string.format("%d protected hero%s hidden (squad, facility or recovering). Tap HIDE PROTECTED to show them.", hiddenCount, if hiddenCount == 1 then "" else "es")
		else "No spare heroes yet."

	local seen: { [string]: boolean } = {}
	for order, hero in ipairs(heroList) do
		seen[hero.UUID] = true
		local entry = self.RosterCards[hero.UUID] or self:BuildRosterCard(hero)
		self.RosterCards[hero.UUID] = entry
		entry.Card.LayoutOrder = order
		entry.Card.Visible = true

		local isRecipient = (hero.UUID == self.Recipient)
		local isSelected = (table.find(self.Donors, hero.UUID) ~= nil)
		local eligible, reason, tagText = checkDonorEligibility(hero, self.Recipient)
		local inSquad = isSquad(hero)
		local resting = restingSeconds(hero)
		local rarity = Theme.RarityColor(StatFormulas.GetHeroRarity(hero))

		entry.Name.Text = hero.DisplayName or "Hero"
		entry.Info.Text = string.format("%s · Lv.%d", stars(hero.Stars), hero.Level or 1)
		entry.Info.TextColor3 = rarity
		entry.Power.Text = abbreviate(heroPower[hero.UUID] or 0) .. " PWR"
		entry.Ring.Color = rarity
		entry.ArchRendered = setArchetype(entry.Arch, entry.ArchRendered, hero.Archetype)

		-- Squad indicator at the bottom of the hero card, with the slot number (same as the picker's ribbon)
		entry.EquippedPill.Visible = inSquad
		if inSquad then
			local _, slot = HeroPickerFilter.Classify(profile and profile.Heroes and profile.Heroes[hero.UUID] or hero, profile)
			entry.EquippedLabel.Text = if slot then string.format("SQUAD %d", slot) else "IN SQUAD"
		end

		-- Lock toggle: gold padlock when locked, dimmed when not; unique heroes are always protected.
		local isLocked = hero.Locked == true or hero.Favorite == true or hero.Favorited == true
		local unique = hero.TemplateId == "hero_archon" or hero.Unique or hero.IsUnique or hero.Protected
		entry.Lock.Visible = not unique
		entry.Lock.Interactable = not self.Busy and not self.Picker.Visible and not self.LockBusy[hero.UUID]
		entry.LockDim.Visible = not isLocked
		entry.LockRing.Color = if isLocked then TEXT.Gold else INK

		-- Status chip badge at the top
		local chipText, chipColor = "", TEXT.Parchment
		if isRecipient then
			chipText, chipColor = "RECIPIENT", TEXT.Gold
		elseif resting > 0 then
			chipText, chipColor = string.format("RESTING %ds", resting), TEXT.Bad
		elseif tagText == "Locked" then
			chipText, chipColor = "LOCKED", Color3.fromRGB(186, 230, 253)
		else
			local live = profile and profile.Heroes and profile.Heroes[hero.UUID] or hero
			if live.EquippedArtifactUUID and live.EquippedArtifactUUID ~= "" then
				chipText, chipColor = "HAS WEAPON", TEXT.Gold
			end
		end

		entry.Chip.Visible = (chipText ~= "")
		entry.ChipLabel.Text = chipText
		entry.ChipLabel.TextColor3 = chipColor

		-- Selection visual (Gold highlighted rail & check badge, matching Image 2's Sovereign Archon highlight)
		entry.SelectedTint.Visible = isSelected
		entry.SelectedBadge.Visible = isSelected

		if isRecipientMaxLevel then
			entry.Card.Interactable = false
			entry.Shade.Visible = true
			entry.Rail.Color = Color3.fromRGB(51, 65, 85)
			entry.Rail.Thickness = 1.4
			entry.Rail.Transparency = 0.6
		elseif isSelected then
			entry.Card.Interactable = true
			entry.Shade.Visible = false
			entry.Rail.Color = TEXT.Gold
			entry.Rail.Thickness = 2.6
			entry.Rail.Transparency = 0
		elseif isProjectedMax then
			entry.Card.Interactable = true
			entry.Shade.Visible = true
			entry.Rail.Color = Color3.fromRGB(51, 65, 85)
			entry.Rail.Thickness = 1.4
			entry.Rail.Transparency = 0.6
		else
			local canUse = eligible and not inSquad and not isRecipient
			-- A locked card stays pressable: its padlock must be reachable, and a tap says how to unlock it.
			entry.Card.Interactable = materialEnabled and (canUse or isLocked)
			entry.Shade.Visible = not materialEnabled or isRecipient or inSquad or not eligible
			entry.Rail.Color = if canUse then Color3.fromRGB(200, 160, 96) else Color3.fromRGB(51, 65, 85)
			entry.Rail.Thickness = 1.4
			entry.Rail.Transparency = if canUse then 0.2 else 0.6
		end
	end

	for uuid, entry in pairs(self.RosterCards) do
		if not seen[uuid] then
			if heroes[uuid] then
				entry.Card.Visible = false
			else
				entry.Card:Destroy()
				self.RosterCards[uuid] = nil
			end
		end
	end

	-- 4. Bottom Footer (Clear & Confirm Synthesize buttons)
	if isRecipientMaxLevel then
		self.ConfirmButton.Button.Interactable = false
		retone(self.ConfirmButton.Button, self.ConfirmButton.Label, "Slate", "MAX LEVEL")
		self.ClearButton.Button.Visible = false
		self:SetStatus("Max level. Promote to keep levelling.", "block")
	else
		local canAct = materialEnabled and #self.Donors > 0 and not self.Loading
		local retry = canAct and self.PreviewError ~= nil
		local ready = canAct and not retry and preview ~= nil and preview.CanCommit and preview.Token ~= nil

		-- Synthesis costs Gold for the EXP it applies (PitMath.GetSynthesisGoldCost); the button shows it.
		local goldCost = if #self.Donors > 0 and preview and preview.Costs then tonumber(preview.Costs.Gold) or 0 else 0
		local synthLabel = if goldCost > 0 then "SYNTHESIZE · " .. abbreviate(goldCost) .. " GOLD" else "SYNTHESIZE"

		self.ConfirmButton.Button.Interactable = canAct
		self.ConfirmButton.Button:SetAttribute("SuppressClickFeel", not (ready or retry))
		self.ClearButton.Button.Visible = #self.Donors > 0
		self.ClearButton.Label.Text = string.format("CLEAR (%d)", #self.Donors)

		if self.Busy then
			retone(self.ConfirmButton.Button, self.ConfirmButton.Label, "Slate", "SYNTHESIZING…")
		elseif self.Loading then
			retone(self.ConfirmButton.Button, self.ConfirmButton.Label, "Slate", "CHECKING EXP…")
		elseif retry then
			retone(self.ConfirmButton.Button, self.ConfirmButton.Label, "Gold", "RETRY")
		elseif ready then
			retone(self.ConfirmButton.Button, self.ConfirmButton.Label, "Gold", synthLabel) -- the window's primary action
		else
			retone(self.ConfirmButton.Button, self.ConfirmButton.Label, "Slate", synthLabel)
		end

		-- Status line
		local status, color = self.Message, TEXT.Muted
		if self.Loading then
			status = "Checking…"
		elseif self.PreviewError then
			status, color = self.PreviewError, TEXT.Bad
		elseif preview and not preview.CanCommit and preview.Reason and preview.Reason ~= "" then
			status, color = preview.Reason, TEXT.Bad
		elseif status:find("complete") then
			color = C.Good
		end
		local severity = if color == TEXT.Bad then "block" elseif color == C.Good then "success" else "info"
		if #self.Donors > 0 and severity ~= "block" then
			-- What happens on confirm, said before it happens.
			status = if status ~= "" then status .. " · " else ""
			if goldCost > 0 then status ..= string.format("Costs %s Gold. ", abbreviate(goldCost)) end
			status ..= string.format("Uses up %d hero%s.", #self.Donors, if #self.Donors == 1 then "" else "es")
			local armed = 0
			for _, uuid in self.Donors do
				local donor = heroes[uuid]
				local live = profile and profile.Heroes and profile.Heroes[uuid] or donor
				if live and live.EquippedArtifactUUID and live.EquippedArtifactUUID ~= "" then armed += 1 end
			end
			if armed > 0 then
				status ..= string.format(" %d weapon%s unequipped.", armed, if armed == 1 then " is" else "s are")
			end
			severity = "warn"
		end
		self:SetStatus(status, severity)
	end
end

-- The footer callout (and the hidden legacy label). Empty text hides the callout.
function Synth.SetStatus(self: any, text: string, severity: string)
	self.Status.Text = text
	self.StatusCallout.Update({ Text = if text ~= "" then text else nil, Severity = severity })
end

function Synth.Celebrate(self: any, leveledUp: boolean?)
	UIFeel.Sfx("UpgradeSuccess", nil, 0.85)
	if leveledUp then
		task.delay(0.2, function()
			if self.Root and self.Root.Parent and self.Root.Visible then
				UIFeel.Sfx("RelicRevealMagic", 1.05, 0.75)
			end
		end)
	end
	local flash = new("Frame", {
		BackgroundColor3 = C.Line, BackgroundTransparency = 0.2, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = Z + 15,
	}, self.RecipientSlot.Card)
	local tween = TweenService:Create(flash, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 })
	tween:Play()
	tween.Completed:Connect(function() flash:Destroy() end)
end

--============================================================================
-- VISIBILITY
--============================================================================

function Synth.Open(self: any)
	self.SessionSerial += 1
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(true)
	end
	self:DismissPopup()
	self.Root.Visible, self.Scrim.Visible = true, true
	self.HeroDrawer:Close(true)
	self.Recipient = nil
	self.Donors = {}
	self.Preview, self.PreviewError = nil, nil
	self.Message = ""
	self.Loading = false
	if self.ActivePreviewTween then
		self.ActivePreviewTween:Cancel()
		self.ActivePreviewTween = nil
	end
	self.LastRecipientUID = nil
	self.LastBaseRatio = 0
	self.LastTotalRatio = 0
	self:RenderGold()
	self:Render()
	self:Refresh()
end

function Synth.Close(self: any)
	if self.Busy then return end
	self.SessionSerial += 1
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(false)
	end
	self:DismissPopup()
	self.HeroDrawer:Close(true)
	self.Root.Visible, self.Scrim.Visible = false, false
	self.PreviewSerial += 1
	self.Loading = false
	self.Recipient = nil
	self.Donors = {}
	self.Preview, self.PreviewError = nil, nil
	self.Message = ""
	if self.ActivePreviewTween then
		self.ActivePreviewTween:Cancel()
		self.ActivePreviewTween = nil
	end
	self.LastRecipientUID = nil
	self.LastBaseRatio = 0
	self.LastTotalRatio = 0
	self:Render()
end

-- Repaints the Gold chip from the cached profile (no request); the HUD calls this when Gold changes.
function Synth.RenderGold(self: any)
	if self.RenderGoldChip then self.RenderGoldChip(PitTabs.ProfileGold()) end
end

function Synth.IsOpen(self: any): boolean
	return self.Root.Visible or self.InCutscene == true
end

return Synth
