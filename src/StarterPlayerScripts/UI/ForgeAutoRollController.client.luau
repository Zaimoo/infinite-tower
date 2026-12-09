--!strict
-- StarterPlayerScripts/UI/ForgeAutoRollController.client.luau
-- The Master Anvil's Auto-Roll panel (GDD §7.4). The Anvil's [F] prompt or a click on it opens this window;
-- rolling by hand is done at the Forge Lever in front of the terrace. The panel sets the Auto-Roll filter
-- (stop rarity, weapon types, variant, jackpot guard, roll limit), shows the live odds for that filter at
-- the Master's Roll Luck, the current pedestals, and the current run's stats, and starts or stops the
-- server's Auto-Roll (Forge Auto-Roll GamePass). Every change goes through
-- ArtifactRemotes.SetAutoRollConfig; the server validates it (ForgeRollRules.ApplyConfig) and the saved
-- filter comes back in the profile sync.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local ShopConfig = require(Shared.Config:WaitForChild("ShopConfig"))
local TreeConfig = require(Shared.Config:WaitForChild("FortressTreeConfig"))
local FortressTree = require(Shared:WaitForChild("Util"):WaitForChild("FortressTree"))
local ForgeRollRules = require(Shared.Util:WaitForChild("ForgeRollRules"))
local RollLuck = require(Shared.Util:WaitForChild("RollLuck"))
local GildedGrimoire = require(Shared.Util:WaitForChild("GildedGrimoire"))

local UI = script.Parent
local UIFeel = require(UI:WaitForChild("UIFeel"))
local ModalFit = require(UI:WaitForChild("ModalFit"))
local WindowManager = require(UI:WaitForChild("WindowManager"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local profileSync = remotes:WaitForChild("SyndicateRemotes"):WaitForChild("ProfileDeltaSync") :: RemoteEvent

local G = GildedGrimoire.Glass
local T = GildedGrimoire.Text
local WIDTH, HEIGHT = 800, 580
local WINDOW_ID = "ForgeAutoRoll"
local PROMPT_NAME = "AnvilAutoRollPrompt"
local CLICK_NAME = "AnvilClickDetector"

local PASS_CONFIG = ShopConfig.Passes and ShopConfig.Passes.ForgeAutoRoll
local PASS_ATTR = if PASS_CONFIG then PASS_CONFIG.Attribute else "OwnsForgeAutoRoll"
local livePassPrice = if PASS_CONFIG then PASS_CONFIG.RobuxPrice else 199

local TYPE_LABEL: { [string]: string } = {
	SWORD_SHIELD = "Sword & Shield",
	DAGGERS = "Daggers",
	BOW = "Bow",
	AXE = "Greataxe",
	STAFF = "Staff",
	TOME = "Tome",
}
local ARCHETYPE_OF: { [string]: string } = {}
for archetype, weaponType in ArtifactCatalog.ArchetypeWeaponType do
	ARCHETYPE_OF[weaponType] = archetype
end

local STOP_REASON: { [string]: string } = {
	MATCH = "Target rolled! Walk to the glowing pedestal to buy it.",
	LIMIT = "Roll limit reached with no target this run.",
	AWAY = "Paused: you walked away from the Open Forge.",
	MANUAL = "Auto-Roll stopped.",
	LEVER = "Stopped: you pulled the Forge Lever.",
	BOUGHT = "Stopped: you bought a weapon.",
	PASS = "Stopped: the Forge Auto-Roll pass was not found.",
}

local render: () -> ()

if PASS_CONFIG and PASS_CONFIG.GamePassId ~= 0 then
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(PASS_CONFIG.GamePassId, Enum.InfoType.GamePass)
		end)
		if ok and type(info) == "table" and type((info :: any).PriceInRobux) == "number" then
			livePassPrice = (info :: any).PriceInRobux
			if render then
				render()
			end
		end
	end)
end

local function ownsPass(): boolean
	if player:GetAttribute(PASS_ATTR) == true then
		return true
	end
	if RunService:IsStudio() then
		return player:GetAttribute("StudioGrantAutoRoll") == true or Workspace:GetAttribute("StudioGrantAutoRoll") == true
	end
	return false
end

local function isActive(): boolean
	return player:GetAttribute("ForgeAutoRollActive") == true
end

local function profile(): any
	return (_G :: any).CurrentProfile
end

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local obj = Instance.new(class)
	for key, value in props do
		(obj :: any)[key] = value
	end
	if parent then
		obj.Parent = parent
	end
	return obj
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = T.Parchment,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		RichText = true,
	}
	for key, value in props do
		defaults[key] = value
	end
	return new("TextLabel", defaults, parent)
end

local function button(parent: Instance, label: string, primary: boolean, props: { [string]: any }): TextButton
	local b = new("TextButton", { Text = label, Font = Enum.Font.GothamBlack, TextSize = 15, AutoButtonColor = false }, parent)
	for key, value in props do
		(b :: any)[key] = value
	end
	GildedGrimoire.GlassFrame(b, { Raised = not primary })
	if primary then
		b.BackgroundColor3 = G.Royal
		b.BackgroundTransparency = 0
		b.TextColor3 = G.Base
	else
		b.TextColor3 = T.Parchment
	end
	UIFeel.Attach(b)
	return b
end

local function pct(x: number): string
	local v = x * 100
	if v >= 10 then
		return string.format("%.0f%%", v)
	elseif v >= 1 then
		return string.format("%.1f%%", v)
	elseif v >= 0.1 then
		return string.format("%.2f%%", v)
	end
	return string.format("%.3f%%", v)
end

local function duration(seconds: number): string
	seconds = math.max(0, math.floor(seconds + 0.5))
	if seconds < 60 then
		return string.format("%ds", seconds)
	elseif seconds < 3600 then
		return string.format("%dm %02ds", seconds // 60, seconds % 60)
	end
	return string.format("%dh %02dm", seconds // 3600, (seconds % 3600) // 60)
end

local function hex(c: Color3): string
	return c:ToHex()
end

local function rarityName(tier: number): string
	return ArtifactCatalog.GetRarityInfo(tier).Name
end

-- Weapon types of the heroes in the Master's squad (GuideLessons.StarterWeaponType reads squads the same way).
local function squadTypes(p: any): { string }
	local seen: { [string]: boolean } = {}
	for _, hero in (p and p.Heroes) or {} do
		if type(hero) == "table" and string.match(hero.Assignment or "", "^SQUAD_SLOT_%d+$") then
			local wt = ArtifactCatalog.ArchetypeWeaponType[hero.Archetype]
			if wt then
				seen[wt] = true
			end
		end
	end
	local out = {}
	for _, wt in ArtifactCatalog.ArchetypeTypes do
		if seen[wt] then
			table.insert(out, wt)
		end
	end
	return out
end

--------------------------------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------------------------------
local gui = new("ScreenGui", {
	Name = "ForgeAutoRollWindow",
	ResetOnSpawn = false,
	DisplayOrder = 40,
	Enabled = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)
local root = new("Frame", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(WIDTH, HEIGHT),
}, gui)
GildedGrimoire.GlassFrame(root, { Transparency = 0.06 })
local scale = new("UIScale", {}, root)
local fit = ModalFit.Bind(root, scale, WIDTH, HEIGHT)

local title = text(root, {
	Position = UDim2.fromOffset(24, 16),
	Size = UDim2.new(1, -96, 0, 32),
	Font = Enum.Font.GothamBlack,
	TextSize = 24,
	Text = "MASTER ANVIL · AUTO-ROLL",
	TextColor3 = T.Gold,
})
GildedGrimoire.GlassText(title, "Title")
text(root, {
	Position = UDim2.fromOffset(24, 48),
	Size = UDim2.new(1, -96, 0, 20),
	TextSize = 13,
	TextColor3 = T.Muted,
	Text = "The Anvil rerolls your pedestals for you and stops when your target lands. Pull the Forge Lever to roll by hand.",
})
local close = button(root, "X", false, {
	Name = "CloseButton",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 16),
	Size = UDim2.fromOffset(40, 40),
})

-- Left: the filter.
local filters = new("ScrollingFrame", {
	Name = "Filters",
	Position = UDim2.fromOffset(20, 84),
	Size = UDim2.fromOffset(450, HEIGHT - 104),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 6,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, root)
new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, filters)
new("UIPadding", { PaddingRight = UDim.new(0, 12) }, filters)

-- Right: odds, this run, pedestals, start/stop.
local detail = new("Frame", { Name = "Detail", Position = UDim2.fromOffset(486, 84), Size = UDim2.new(1, -506, 1, -104) }, root)
GildedGrimoire.GlassFrame(detail, { Raised = true })
local function header(parent: Instance, y: number, label: string): TextLabel
	return text(parent, {
		Position = UDim2.fromOffset(16, y),
		Size = UDim2.new(1, -32, 0, 18),
		Font = Enum.Font.GothamBlack,
		TextSize = 12,
		TextColor3 = T.Gold,
		Text = label,
	})
end
header(detail, 12, "ODDS FOR THIS FILTER")
local oddsLabel = text(detail, { Position = UDim2.fromOffset(16, 32), Size = UDim2.new(1, -32, 0, 76), TextSize = 13, LineHeight = 1.1 })
header(detail, 114, "THIS RUN")
local runLabel = text(detail, { Position = UDim2.fromOffset(16, 134), Size = UDim2.new(1, -32, 0, 58), TextSize = 13, LineHeight = 1.1 })
header(detail, 198, "YOUR PEDESTALS")
local pedestalList = new("Frame", { Name = "Pedestals", Position = UDim2.fromOffset(16, 218), Size = UDim2.new(1, -32, 0, 120), BackgroundTransparency = 1 }, detail)
new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, pedestalList)
local statusLabel = text(detail, {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 16, 1, -64),
	Size = UDim2.new(1, -32, 0, 34),
	TextSize = 12,
	TextColor3 = T.Muted,
	TextYAlignment = Enum.TextYAlignment.Bottom,
})
local startButton = button(detail, "START AUTO-ROLL", true, {
	Name = "StartButton",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 16, 1, -14),
	Size = UDim2.new(1, -32, 0, 46),
	TextSize = 16,
})
GildedGrimoire.GlassTexts(root)

--------------------------------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------------------------------
local busy = false
local lastMessage = ""

local function rollState(): any
	local p = profile()
	if not p then
		return ForgeRollRules.NewState()
	end
	return ForgeRollRules.EnsureState(p)
end

local remote: RemoteFunction? = nil
local function invokeConfig(payload: { [string]: any }): (boolean, string?)
	if not remote then
		local folder = remotes:FindFirstChild("ArtifactRemotes")
		remote = folder and folder:FindFirstChild("SetAutoRollConfig") :: RemoteFunction?
	end
	if not remote then
		return false, "The Anvil is not ready yet."
	end
	local ok, success, message = pcall((remote :: RemoteFunction).InvokeServer, remote, payload)
	if not ok then
		return false, "The Anvil did not answer. Try again."
	end
	return success == true, if type(message) == "string" then message else nil
end

-- Filter edits apply locally at once (same validation as the server) and are confirmed by the sync.
local function updateFilter(payload: { [string]: any })
	local p = profile()
	if p then
		local ok = ForgeRollRules.ApplyConfig(ForgeRollRules.EnsureState(p), payload)
		if not ok then
			return
		end
	end
	UIFeel.Sfx("Click")
	lastMessage = ""
	render()
	task.spawn(function()
		local ok, message = invokeConfig(payload)
		if not ok then
			lastMessage = message or "Could not save the filter."
		end
		if gui.Enabled then
			render()
		end
	end)
end

--------------------------------------------------------------------------------------------------------
-- Filter sections
--------------------------------------------------------------------------------------------------------
local function section(order: number, label: string, hint: string): Frame
	-- The glass frame adds its own decoration children, so the layout lives in a separate inner frame.
	local shell = new("Frame", { Name = "Section" .. order, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, filters)
	GildedGrimoire.GlassFrame(shell, {})
	local box = new("Frame", { Name = "Content", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, shell)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 12),
	}, box)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, box)
	text(box, {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 18),
		Font = Enum.Font.GothamBlack,
		TextSize = 13,
		TextColor3 = T.Gold,
		Text = label,
	})
	text(box, { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 11, TextColor3 = T.Muted, Text = hint })
	local row = new("Frame", { Name = "Chips", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, box)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Wraps = true,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)
	return row
end

local function chip(row: Frame, order: number, label: string, sub: string?, selected: boolean, accent: Color3?, width: number, onClick: () -> ())
	-- The wrapping layout sizes the fixed slot, not the button, so the hover pop can't push a chip onto the next row.
	local slot = new("Frame", {
		Name = "Chip" .. order,
		LayoutOrder = order,
		Size = UDim2.fromOffset(width, if sub then 42 else 32),
		BackgroundTransparency = 1,
	}, row)
	local b = new("TextButton", {
		Name = "Button",
		Size = UDim2.fromScale(1, 1),
		Text = "",
		AutoButtonColor = false,
	}, slot)
	GildedGrimoire.GlassFrame(b, { Raised = selected, Accent = if selected then (accent or G.Arcane) else nil, Radius = 8 })
	if selected then
		b.BackgroundColor3 = (accent or G.Arcane):Lerp(G.Base, 0.45)
		b.BackgroundTransparency = 0.15
	end
	local color = if selected then Color3.new(1, 1, 1) else (accent or T.Parchment)
	text(b, {
		Position = UDim2.fromOffset(6, if sub then 4 else 0),
		Size = UDim2.new(1, -12, 0, if sub then 20 else 32),
		Font = Enum.Font.GothamBlack,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = color,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = label,
	})
	if sub then
		text(b, {
			Position = UDim2.fromOffset(6, 22),
			Size = UDim2.new(1, -12, 0, 16),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = if selected then Color3.fromRGB(235, 240, 248) else T.Muted,
			TextWrapped = false,
			Text = sub,
		})
	end
	b.Activated:Connect(function()
		if busy then
			return
		end
		onClick()
	end)
	UIFeel.Attach(b)
end

local function renderFilters(state: any, rates: { number })
	for _, child in filters:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	-- 1. Stop rarity (each chip shows the per-pedestal chance of that tier or better at the Master's Roll Luck).
	local rarityRow = section(1, "STOP ON RARITY", "Stop when a pedestal rolls this rarity or better.")
	for tier = 2, 7 do
		local tail = 0
		for t = tier, 7 do
			tail += rates[t] or 0
		end
		local info = ArtifactCatalog.GetRarityInfo(tier)
		chip(rarityRow, tier, info.Name .. (if tier < 7 then "+" else ""), pct(tail) .. " / pedestal", state.MinRarity == tier, info.Color, 134, function()
			updateFilter({ MinRarity = tier })
		end)
	end

	-- 2. Weapon types (multi-select; none or all = any).
	local types = ForgeRollRules.FilterTypes(state)
	local typeRow = section(2, "WEAPON TYPES", "Pick one or more types. Any keeps every type.")
	chip(typeRow, 0, "Any type", nil, #types == 0, G.Arcane, 134, function()
		updateFilter({ WeaponTypes = {} })
	end)
	for i, wt in ArtifactCatalog.ArchetypeTypes do
		local selected = table.find(types, wt) ~= nil
		chip(typeRow, i, TYPE_LABEL[wt] or wt, ARCHETYPE_OF[wt], selected, nil, 134, function()
			local nextTypes = table.clone(types)
			local idx = table.find(nextTypes, wt)
			if idx then
				table.remove(nextTypes, idx)
			else
				table.insert(nextTypes, wt)
			end
			updateFilter({ WeaponTypes = nextTypes })
		end)
	end
	local mySquad = squadTypes(profile())
	chip(typeRow, 10, "Match my squad", if #mySquad > 0 then string.format("%d type%s", #mySquad, if #mySquad == 1 then "" else "s") else "No squad yet", false, T.Good, 134, function()
		if #mySquad == 0 then
			lastMessage = "Put heroes in your squad first."
			UIFeel.Deny(startButton)
			render()
			return
		end
		updateFilter({ WeaponTypes = mySquad })
	end)

	-- 3. Variant.
	local variantRow = section(3, "VARIANT", "Enhanced weapons have 1.20× stats (40% of rolls).")
	chip(variantRow, 1, "Any variant", nil, state.Variant ~= "ENHANCED", G.Arcane, 134, function()
		updateFilter({ Variant = "ANY" })
	end)
	chip(variantRow, 2, "Enhanced only", nil, state.Variant == "ENHANCED", Color3.fromRGB(140, 220, 255), 134, function()
		updateFilter({ Variant = "ENHANCED" })
	end)

	-- 4. Jackpot guard: always stop for a weapon this good, whatever its type or variant.
	local guardRow = section(4, "ALWAYS STOP FOR", "A jackpot guard: never roll past a weapon this good, even if it misses the filter above.")
	for i, tier in ForgeRollRules.ALWAYS_STOP_TIERS do
		local label = if tier == 0 then "Off" else rarityName(tier) .. (if tier < 7 then "+" else "")
		local accent = if tier == 0 then T.Muted else ArtifactCatalog.GetRarityInfo(tier).Color
		chip(guardRow, i, label, nil, (state.AlwaysStopTier or 0) == tier, accent, 100, function()
			updateFilter({ AlwaysStopTier = tier })
		end)
	end

	-- 5. Roll limit.
	local limitRow = section(5, "ROLL LIMIT", "Stop after this many rolls if nothing matches.")
	for i, limit in ForgeRollRules.ROLL_LIMITS do
		chip(limitRow, i, if limit == 0 then "No limit" else tostring(limit), nil, (state.RollLimit or 0) == limit, G.Arcane, 66, function()
			updateFilter({ RollLimit = limit })
		end)
	end

	GildedGrimoire.GlassTexts(filters)
end

--------------------------------------------------------------------------------------------------------
-- Detail
--------------------------------------------------------------------------------------------------------
local function renderRun()
	local active = isActive()
	local rolls = tonumber(player:GetAttribute("ForgeAutoRollRolls")) or 0
	local best = tonumber(player:GetAttribute("ForgeAutoRollBest")) or 0
	local startedAt = tonumber(player:GetAttribute("ForgeAutoRollStartedAt"))
	local stop = player:GetAttribute("ForgeAutoRollStop")
	local lines = {}
	if active then
		table.insert(lines, '<font color="#4ADE80">● Auto-rolling…</font>')
	elseif type(stop) == "string" and STOP_REASON[stop] then
		table.insert(lines, STOP_REASON[stop])
	else
		table.insert(lines, "Not started yet.")
	end
	if active or rolls > 0 then
		local bestText = if best > 0
			then string.format('<font color="#%s">%s</font>', hex(ArtifactCatalog.GetRarityInfo(best).Color), rarityName(best))
			else "—"
		local elapsed = if startedAt and active then "  ·  " .. duration(Workspace:GetServerTimeNow() - startedAt) else ""
		table.insert(lines, string.format("Rolls: <b>%d</b>%s", rolls, elapsed))
		table.insert(lines, "Best this run: " .. bestText)
	end
	runLabel.Text = table.concat(lines, "\n")
end

local function renderPedestals(p: any, state: any, pedestals: number)
	for _, child in pedestalList:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local maxPedestals = TreeConfig.MaxForgePedestals or 6
	for slot = 1, maxPedestals do
		local line: string
		if slot > pedestals then
			line = string.format('<font color="#64748B">#%d  Locked · Fortress Tree</font>', slot)
		else
			local templateId = state.Slots and state.Slots[tostring(slot)]
			local seed = if type(templateId) == "string" then ArtifactCatalog.Seeds[templateId] else nil
			if seed then
				local info = ArtifactCatalog.GetRarityInfo(seed.RarityTier or 1)
				local matched = ForgeRollRules.MatchesFilter(state, templateId)
				line = string.format(
					'#%d  <font color="#%s">%s</font>%s%s',
					slot,
					hex(info.Color),
					seed.DisplayName,
					if seed.IsHighStat then ' <font color="#8CDCFF">· Enh</font>' else "",
					if matched then '  <font color="#4ADE80">✔ TARGET</font>' else ""
				)
			else
				line = string.format('<font color="#94A3B8">#%d  Empty</font>', slot)
			end
		end
		text(pedestalList, {
			LayoutOrder = slot,
			Size = UDim2.new(1, 0, 0, 18),
			TextSize = 12,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = line,
		})
	end
	GildedGrimoire.GlassTexts(pedestalList)
end

render = function()
	local p = profile()
	local state = rollState()
	local tree = p and p.FortressTree
	local pedestals = FortressTree.ForgePedestals(tree)
	local luck = if p then RollLuck.ForProfile(p) else 0
	local rates = RollLuck.ApplyLuck(ArtifactCatalog.RollRates, luck)

	renderFilters(state, rates)

	-- Odds.
	local slotChance = ForgeRollRules.SlotMatchChance(state, luck)
	local batchChance = ForgeRollRules.BatchMatchChance(slotChance, pedestals)
	local expectedRolls = if batchChance > 0 then 1 / batchChance else math.huge
	local perRoll = ForgeRollRules.EstimatedAutoRollSeconds(pedestals)
	oddsLabel.Text = string.format(
		"Per pedestal: <b>%s</b>\nPer roll (%d pedestal%s): <b>%s</b>\nExpected: <b>~%s rolls</b> (~%s)\nRoll Luck: <font color=\"#4ADE80\">+%d%%</font>",
		pct(slotChance),
		pedestals,
		if pedestals == 1 then "" else "s",
		pct(batchChance),
		if expectedRolls < 1e6 then tostring(math.max(1, math.round(expectedRolls))) else "∞",
		if expectedRolls < 1e6 then duration(expectedRolls * perRoll) else "∞",
		math.round(luck * 100)
	)

	renderRun()
	renderPedestals(p, state, pedestals)

	-- Start / stop.
	local forgeUnlocked = p and p.Unlocks and p.Unlocks.Forge == true
	local active = isActive()
	startButton.Active = not busy
	if active then
		startButton.Text = "STOP AUTO-ROLL"
		startButton.BackgroundColor3 = Color3.fromRGB(185, 48, 56)
		startButton.TextColor3 = Color3.new(1, 1, 1)
	elseif not ownsPass() then
		local livePass = PASS_CONFIG ~= nil and PASS_CONFIG.GamePassId ~= 0
		startButton.Text = if livePass then string.format("UNLOCK AUTO-ROLL · %d R$", livePassPrice) else "AUTO-ROLL · COMING SOON"
		startButton.BackgroundColor3 = Color3.fromRGB(196, 128, 28)
		startButton.TextColor3 = Color3.fromRGB(255, 248, 220)
	elseif not forgeUnlocked then
		startButton.Text = "CLEAR FLOOR 1 FIRST"
		startButton.BackgroundColor3 = Color3.fromRGB(70, 78, 92)
		startButton.TextColor3 = T.Muted
	else
		startButton.Text = if busy then "STARTING…" else "START AUTO-ROLL"
		startButton.BackgroundColor3 = Color3.fromRGB(36, 148, 86)
		startButton.TextColor3 = Color3.new(1, 1, 1)
	end
	startButton.BackgroundTransparency = 0

	local note = "Stay near the Open Forge while it rolls. Pulling the lever or buying a weapon stops it."
	if not ownsPass() then
		note = "Forge Auto-Roll GamePass: set your filter now, then unlock to let the Anvil roll for you."
	end
	statusLabel.Text = if lastMessage ~= "" then lastMessage else note
end

--------------------------------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------------------------------
startButton.Activated:Connect(function()
	if busy then
		return
	end
	if isActive() then
		busy = true
		render()
		task.spawn(function()
			local _, message = invokeConfig({ Enabled = false })
			busy = false
			lastMessage = if message and message ~= "Updated" then message else ""
			if gui.Enabled then
				render()
			end
		end)
		return
	end
	if not ownsPass() then
		if PASS_CONFIG and PASS_CONFIG.GamePassId ~= 0 then
			lastMessage = "Confirm Forge Auto-Roll in the Roblox prompt…"
			render()
			pcall(function()
				MarketplaceService:PromptGamePassPurchase(player, PASS_CONFIG.GamePassId)
			end)
		else
			lastMessage = "The Forge Auto-Roll GamePass is coming soon."
			UIFeel.Deny(startButton)
			render()
		end
		return
	end
	local p = profile()
	if not (p and p.Unlocks and p.Unlocks.Forge == true) then
		UIFeel.Deny(startButton)
		return
	end
	busy = true
	render()
	task.spawn(function()
		local ok, message = invokeConfig({ Enabled = true })
		busy = false
		if ok and (isActive() or message == "Updated") then
			-- Close so the Master watches the pedestals; the forge dock shows the run and can stop it.
			UIFeel.Sfx("UpgradeSuccess")
			lastMessage = ""
			WindowManager.Close(WINDOW_ID)
			return
		end
		lastMessage = if ok then (message or "") else (message or "Could not start Auto-Roll.")
		if not ok then
			UIFeel.Deny(startButton)
		end
		if gui.Enabled then
			render()
		end
	end)
end)

local function isOpen(): boolean
	return gui.Enabled
end
local function closeWindow()
	gui.Enabled = false
	if (_G :: any).SetModalFocusMode then
		(_G :: any).SetModalFocusMode(false)
	end
end
local function openWindow()
	if gui.Enabled then
		return
	end
	WindowManager.CloseAll()
	lastMessage = ""
	busy = false
	gui.Enabled = true
	if (_G :: any).SetModalFocusMode then
		(_G :: any).SetModalFocusMode(true)
	end
	render()
	UIFeel.WindowIn(scale, fit())
	WindowManager.Opened(WINDOW_ID)
end
close.Activated:Connect(function()
	WindowManager.Close(WINDOW_ID)
end)

WindowManager.Register(WINDOW_ID, {
	Open = openWindow,
	Close = closeWindow,
	IsOpen = isOpen,
	Root = function()
		return root
	end,
	HudCurrency = true,
})
-- The forge dock's AUTO-ROLL button opens the panel too.
;(_G :: any).OpenForgeAutoRoll = function()
	if WindowManager.IsOpen(WINDOW_ID) then
		return
	end
	openWindow()
end

local function onOwnedPlot(inst: Instance): boolean
	local current: Instance? = inst
	while current do
		if current:IsA("Model") and current:GetAttribute("OwnerUserId") ~= nil then
			return current:GetAttribute("OwnerUserId") == player.UserId
		end
		current = current.Parent
	end
	return false
end

local function toggleFromWorld(source: Instance)
	if not onOwnedPlot(source) then
		return
	end
	if WindowManager.IsOpen(WINDOW_ID) then
		WindowManager.Close(WINDOW_ID)
	else
		openWindow()
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player or prompt.Name ~= PROMPT_NAME then
		return
	end
	toggleFromWorld(prompt)
end)

-- Clicking the Anvil opens the panel as well (the server no longer rolls on Anvil clicks).
task.spawn(function()
	local plots = Workspace:WaitForChild("WaitingRoomPlots")
	local bound: { [Instance]: boolean } = {}
	local function bind(inst: Instance)
		if bound[inst] or not inst:IsA("ClickDetector") or inst.Name ~= CLICK_NAME then
			return
		end
		bound[inst] = true
		inst.MouseClick:Connect(function(who: Player)
			if who == player then
				toggleFromWorld(inst)
			end
		end)
		inst.Destroying:Once(function()
			bound[inst] = nil
		end)
	end
	for _, desc in plots:GetDescendants() do
		bind(desc)
	end
	plots.DescendantAdded:Connect(bind)
end)

profileSync.OnClientEvent:Connect(function()
	-- HUDController patches _G.CurrentProfile on the same event; read it after that.
	if not gui.Enabled then
		return
	end
	task.defer(function()
		if gui.Enabled then
			render()
		end
	end)
end)

local function onAttr()
	if gui.Enabled then
		render()
	end
end
for _, attr in { "ForgeAutoRollActive", "ForgeAutoRollStop", PASS_ATTR } do
	player:GetAttributeChangedSignal(attr):Connect(onAttr)
end
-- Roll count and best tier change every roll: refresh only the run card.
for _, attr in { "ForgeAutoRollRolls", "ForgeAutoRollBest" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		if gui.Enabled then
			renderRun()
		end
	end)
end
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(who, passId, purchased)
	if who == player and PASS_CONFIG and PASS_CONFIG.GamePassId ~= 0 and passId == PASS_CONFIG.GamePassId then
		lastMessage = if purchased then "Forge Auto-Roll unlocked!" else "Purchase closed."
		onAttr()
	end
end)
if RunService:IsStudio() then
	player:GetAttributeChangedSignal("StudioGrantAutoRoll"):Connect(onAttr)
	Workspace:GetAttributeChangedSignal("StudioGrantAutoRoll"):Connect(onAttr)
end

-- Elapsed time on the run card.
task.spawn(function()
	while true do
		task.wait(1)
		if gui.Enabled and isActive() then
			renderRun()
		end
	end
end)
