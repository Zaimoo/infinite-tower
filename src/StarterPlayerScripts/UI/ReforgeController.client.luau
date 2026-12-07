--!strict
-- StarterPlayerScripts/UI/ReforgeController.client.luau
-- The Runesmith's Anvil window (Weapon Reforge, GDD §7.6). Opened by the station's prompt on the Cloister
-- Commons. Pick a weapon, pay Gold to roll an enchantment, then keep the new enchantment or the old one. Every action goes
-- through ReforgeRemotes.ReforgeRequest; the balance, enchantments and the pending roll come back in the profile sync.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"):WaitForChild("ReforgeConfig"))
local ArtifactCatalog = require(Shared.Config:WaitForChild("ArtifactCatalog"))
local Balance = require(Shared.Config:WaitForChild("StatBalance"))
local ShopConfig = require(Shared.Config:WaitForChild("ShopConfig"))
local Rules = require(Shared:WaitForChild("Util"):WaitForChild("ReforgeRules"))
local GildedGrimoire = require(Shared.Util:WaitForChild("GildedGrimoire"))

local UI = script.Parent
local UIFeel = require(UI:WaitForChild("UIFeel"))
local ModalFit = require(UI:WaitForChild("ModalFit"))
local WindowManager = require(UI:WaitForChild("WindowManager"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local syndicate = remotes:WaitForChild("SyndicateRemotes")
local profileSync = syndicate:WaitForChild("ProfileDeltaSync") :: RemoteEvent

local G = GildedGrimoire.Glass
local T = GildedGrimoire.Text
local WIDTH, HEIGHT = 760, 560

local PASS_CONFIG = ShopConfig.Passes and ShopConfig.Passes.ReforgeAutoRoll
local PASS_ATTR = if PASS_CONFIG then PASS_CONFIG.Attribute else "OwnsReforgeAutoRoll"
local ENCHANT_CYCLE = { "ANY", "KEEN", "VIGOR", "SWIFT", "FOCUS" }
local livePassPrice = if PASS_CONFIG then PASS_CONFIG.RobuxPrice else 199
local render: () -> ()

if PASS_CONFIG and PASS_CONFIG.GamePassId ~= 0 then
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(PASS_CONFIG.GamePassId, Enum.InfoType.GamePass)
		end)
		if ok and type(info) == "table" and type((info :: any).PriceInRobux) == "number" then
			livePassPrice = (info :: any).PriceInRobux
			if render then render() end
		end
	end)
end

local function ownsAutoPass(): boolean
	if player:GetAttribute(PASS_ATTR) == true then return true end
	if RunService:IsStudio() then
		return player:GetAttribute("StudioGrantReforgeAutoRoll") == true
			or Workspace:GetAttribute("StudioGrantReforgeAutoRoll") == true
	end
	return false
end

local function isAutoActive(): boolean
	return player:GetAttribute("ReforgeAutoRollActive") == true
end

local function profile(): any
	return (_G :: any).CurrentProfile
end

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local obj = Instance.new(class)
	for key, value in props do (obj :: any)[key] = value end
	if parent then obj.Parent = parent end
	return obj
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = { BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = T.Parchment,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, RichText = true }
	for key, value in props do defaults[key] = value end
	return new("TextLabel", defaults, parent)
end

local function button(parent: Instance, label: string, primary: boolean, props: { [string]: any }): TextButton
	local b = new("TextButton", { Text = label, Font = Enum.Font.GothamBlack, TextSize = 15, AutoButtonColor = false }, parent)
	for key, value in props do (b :: any)[key] = value end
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

--------------------------------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------------------------------
local gui = new("ScreenGui", { Name = "ReforgeWindow", ResetOnSpawn = false, DisplayOrder = 40, Enabled = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, playerGui)
local root = new("Frame", { Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(WIDTH, HEIGHT) }, gui)
GildedGrimoire.GlassFrame(root, { Transparency = 0.06 })
local scale = new("UIScale", {}, root)
local fit = ModalFit.Bind(root, scale, WIDTH, HEIGHT)

local title = text(root, { Position = UDim2.fromOffset(24, 16), Size = UDim2.new(1, -96, 0, 32), Font = Enum.Font.GothamBlack, TextSize = 24,
	Text = "RUNESMITH'S ANVIL", TextColor3 = T.Gold })
GildedGrimoire.GlassText(title, "Title")
text(root, { Position = UDim2.fromOffset(24, 48), Size = UDim2.new(1, -96, 0, 20), TextSize = 13, TextColor3 = T.Muted,
	Text = "Weapon Reforge · pay Gold to roll one enchantment onto a weapon, then keep the new enchantment or the old one" })
local close = button(root, "X", false, { Name = "CloseButton", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 16), Size = UDim2.fromOffset(40, 40) })

-- Left: the weapon list.
local listFrame = new("ScrollingFrame", { Name = "Weapons", Position = UDim2.fromOffset(20, 84), Size = UDim2.fromOffset(300, HEIGHT - 104),
	BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }, root)
new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, listFrame)
new("UIPadding", { PaddingRight = UDim.new(0, 10) }, listFrame)

-- Right: the selected weapon.
local detail = new("Frame", { Name = "Detail", Position = UDim2.fromOffset(336, 84), Size = UDim2.new(1, -356, 1, -104) }, root)
GildedGrimoire.GlassFrame(detail, { Raised = true })
local weaponLabel = text(detail, { Position = UDim2.fromOffset(18, 14), Size = UDim2.new(1, -36, 0, 26), Font = Enum.Font.GothamBlack, TextSize = 19 })
local currentLabel = text(detail, { Position = UDim2.fromOffset(18, 44), Size = UDim2.new(1, -36, 0, 22), TextSize = 14 })
local resultCard = new("Frame", { Name = "Result", Position = UDim2.fromOffset(18, 76), Size = UDim2.new(1, -36, 0, 96) }, detail)
GildedGrimoire.GlassFrame(resultCard, {})
local resultGrade = text(resultCard, { Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -28, 0, 24), Font = Enum.Font.GothamBlack, TextSize = 18,
	TextXAlignment = Enum.TextXAlignment.Center })
local resultText = text(resultCard, { Position = UDim2.fromOffset(14, 38), Size = UDim2.new(1, -28, 0, 48), TextSize = 15,
	TextXAlignment = Enum.TextXAlignment.Center })
local costLabel = text(detail, { Position = UDim2.fromOffset(18, 178), Size = UDim2.new(1, -36, 0, 22), TextSize = 15, TextColor3 = T.Gold })
local rollButton = button(detail, "ROLL", true, { Position = UDim2.fromOffset(18, 206), Size = UDim2.new(0.56, -22, 0, 44) })
local autoButton = button(detail, "AUTO-ROLL", false, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 206), Size = UDim2.new(0.44, -22, 0, 44), TextSize = 13 })
-- Paywalled Auto-Reforge filter controls: hidden until the player owns the Reforge Auto-Roll GamePass.
local autoFilterRow = new("Frame", { Name = "AutoFilterRow", Position = UDim2.fromOffset(18, 256), Size = UDim2.new(1, -36, 0, 34),
	BackgroundTransparency = 1, Visible = false }, detail)
local gradeFilterBtn = button(autoFilterRow, "Grade: Epic+", false, { Position = UDim2.fromOffset(0, 0), Size = UDim2.new(0.5, -4, 1, 0), TextSize = 13 })
local enchantFilterBtn = button(autoFilterRow, "Enchant: Any", false, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0.5, -4, 1, 0), TextSize = 13 })
local keepNew = button(detail, "KEEP NEW", false, { Position = UDim2.fromOffset(18, 298), Size = UDim2.new(0.5, -22, 0, 40) })
local keepOld = button(detail, "KEEP OLD", false, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 298), Size = UDim2.new(0.5, -22, 0, 40) })
local statusLabel = text(detail, { Position = UDim2.fromOffset(18, 346), Size = UDim2.new(1, -36, 0, 22), TextSize = 13, TextColor3 = T.Muted })
local pityLabel = text(detail, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 18, 1, -40), Size = UDim2.new(1, -36, 0, 20), TextSize = 13, TextColor3 = T.Muted })
local oddsLabel = text(detail, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 18, 1, -10), Size = UDim2.new(1, -36, 0, 30), TextSize = 11, TextColor3 = T.Muted })
GildedGrimoire.GlassTexts(root)

do -- The odds never change, so write them once (the odds are disclosed before any roll).
	local parts = {}
	for i, chance in Rules.GradeChances() do
		local grade = Config.Grades[i]
		table.insert(parts, string.format('<font color="#%s">%s</font> %s%%', grade.Color:ToHex(), grade.Name, tostring(math.round(chance * 1000) / 10)))
	end
	oddsLabel.Text = "Odds per roll: " .. table.concat(parts, " · ")
end

--------------------------------------------------------------------------------------------------------
-- State and rendering
--------------------------------------------------------------------------------------------------------
local selected: string? = nil
local busy = false
local lastMessage = ""
local lastSeenRolls: number? = nil

local function gradeColor(enchantment: any): Color3
	return if Rules.IsEnchantment(enchantment) then Config.Grades[enchantment.Grade].Color else T.Muted
end

local function sortedWeapons(p: any): { any }
	local list = {}
	for uuid, artifact in p and p.Artifacts or {} do
		if type(artifact) == "table" then table.insert(list, { UUID = uuid, Artifact = artifact }) end
	end
	table.sort(list, function(a, b)
		local ea, eb = a.Artifact.EquippedHeroUUID ~= nil, b.Artifact.EquippedHeroUUID ~= nil
		if ea ~= eb then return ea end
		if (a.Artifact.Rarity or 1) ~= (b.Artifact.Rarity or 1) then return (a.Artifact.Rarity or 1) > (b.Artifact.Rarity or 1) end
		if (a.Artifact.Star or 1) ~= (b.Artifact.Star or 1) then return (a.Artifact.Star or 1) > (b.Artifact.Star or 1) end
		return a.UUID < b.UUID
	end)
	return list
end

local function weaponRow(order: number, uuid: string, artifact: any)
	local rarity = ArtifactCatalog.GetRarityInfo(artifact.Rarity or 1)
	local row = new("TextButton", { Name = uuid, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 54), Text = "", AutoButtonColor = false }, listFrame)
	GildedGrimoire.GlassFrame(row, { Raised = uuid == selected, Accent = rarity.Color })
	if uuid == selected then row.BackgroundColor3 = G.Arcane; row.BackgroundTransparency = 0.55 end
	text(row, { Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 20), TextSize = 14, TextColor3 = rarity.Color, TextTruncate = Enum.TextTruncate.AtEnd,
		Text = string.format("%s %s%s", artifact.DisplayName or "Weapon", string.rep("★", artifact.Star or 1), if artifact.EquippedHeroUUID then "  <font color=\"#4ADE80\">E</font>" else "") })
	text(row, { Position = UDim2.fromOffset(12, 28), Size = UDim2.new(1, -24, 0, 18), TextSize = 12, TextColor3 = gradeColor(artifact.Enchantment),
		TextTruncate = Enum.TextTruncate.AtEnd, Text = Rules.Describe(artifact.Enchantment) })
	row.Activated:Connect(function()
		if busy or isAutoActive() then return end
		selected = uuid
		lastMessage = ""
		render()
	end)
end

render = function()
	local p = profile()
	for _, child in listFrame:GetChildren() do
		if child:IsA("GuiButton") then child:Destroy() end
	end
	local state: any = if p and type(p.Reforge) == "table" then p.Reforge else {}
	local pending = if type(state.Pending) == "table" and Rules.IsEnchantment(state.Pending.Enchantment) then state.Pending else nil
	if pending and p.Artifacts and p.Artifacts[pending.UUID] then selected = pending.UUID end
	local weapons = sortedWeapons(p)
	if (not selected or not (p and p.Artifacts and p.Artifacts[selected])) and weapons[1] then selected = weapons[1].UUID end
	for i, entry in weapons do weaponRow(i, entry.UUID, entry.Artifact) end

	local artifact = selected and p and p.Artifacts and p.Artifacts[selected]
	if not artifact then
		weaponLabel.Text = "No weapons"
		currentLabel.Text = "Summon weapons at the Blacksmith Forge first."
		resultGrade.Text, resultText.Text, costLabel.Text = "", "", ""
		rollButton.Visible, autoButton.Visible, autoFilterRow.Visible = false, false, false
		keepNew.Visible, keepOld.Visible = false, false
		return
	end
	local rarity = ArtifactCatalog.GetRarityInfo(artifact.Rarity or 1)
	weaponLabel.Text = string.format('<font color="#%s">%s</font> %s', rarity.Color:ToHex(), artifact.DisplayName or "Weapon", string.rep("★", artifact.Star or 1))
	currentLabel.Text = "Current: " .. Rules.Describe(artifact.Enchantment)
	currentLabel.TextColor3 = gradeColor(artifact.Enchantment)

	local mine = pending and pending.UUID == selected
	if mine then
		local grade = Config.Grades[pending.Enchantment.Grade]
		resultGrade.Text = string.upper(grade.Name)
		resultGrade.TextColor3 = grade.Color
		resultText.Text = Rules.Describe(pending.Enchantment)
	else
		resultGrade.Text = ""
		resultText.Text = if pending then "Keep or discard your roll on your other weapon first." else "Roll to see a new enchantment."
	end
	local cost = Rules.Cost(artifact)
	local gold = p and p.Currencies and p.Currencies.Gold or 0
	costLabel.Text = string.format("Roll cost: %s Gold  ·  You have %s", Balance.Format(cost), Balance.Format(gold))
	costLabel.TextColor3 = if gold >= cost then T.Gold else T.Bad

	local ownsPass = ownsAutoPass()
	local autoRunning = isAutoActive()
	local cleanGrade, cleanEnchant = Rules.SanitizeAutoFilter(state.AutoMinGrade, state.AutoEnchantment)
	local minGrade = cleanGrade or Config.DefaultAutoMinGrade
	local targetEnchant = cleanEnchant or Config.DefaultAutoEnchantment
	local gradeInfo = Config.Grades[minGrade] or Config.Grades[Config.DefaultAutoMinGrade]

	rollButton.Visible = true
	rollButton.Text = if mine then "ROLL AGAIN" else "ROLL"
	rollButton.Active = not busy and not autoRunning and (not pending or mine)

	autoButton.Visible = true
	autoButton.Active = not busy
	if autoRunning then
		autoButton.Text = "STOP AUTO"
		autoButton.BackgroundColor3 = Color3.fromRGB(185, 48, 56)
		autoButton.BackgroundTransparency = 0
		autoButton.TextColor3 = Color3.new(1, 1, 1)
	elseif ownsPass then
		autoButton.Text = "AUTO-ROLL"
		autoButton.BackgroundColor3 = Color3.fromRGB(36, 148, 86)
		autoButton.BackgroundTransparency = 0
		autoButton.TextColor3 = Color3.new(1, 1, 1)
	else
		local livePass = PASS_CONFIG ~= nil and PASS_CONFIG.GamePassId ~= 0
		autoButton.Text = if livePass then string.format("AUTO-ROLL · %d R$", livePassPrice) else "AUTO-ROLL · PASS"
		autoButton.BackgroundColor3 = Color3.fromRGB(196, 128, 28)
		autoButton.BackgroundTransparency = 0
		autoButton.TextColor3 = Color3.fromRGB(255, 248, 220)
	end

	-- Target filters remain completely hidden behind the paywall until the GamePass is owned.
	autoFilterRow.Visible = ownsPass
	if ownsPass then
		local plus = if minGrade < #Config.Grades then "+" else ""
		gradeFilterBtn.Text = string.format("Stop: %s%s", gradeInfo.Name, plus)
		gradeFilterBtn.TextColor3 = gradeInfo.Color
		gradeFilterBtn.Active = not busy and not autoRunning
		local enchantLabel = if targetEnchant == "ANY" then "Any"
			elseif Config.Enchantments[targetEnchant] then Config.Enchantments[targetEnchant].Name
			else "Any"
		enchantFilterBtn.Text = "Enchant: " .. enchantLabel
		enchantFilterBtn.TextColor3 = T.Parchment
		enchantFilterBtn.Active = not busy and not autoRunning
	end

	local keepY = if ownsPass then 298 else 260
	keepNew.Position = UDim2.fromOffset(18, keepY)
	keepOld.Position = UDim2.new(1, -18, 0, keepY)
	statusLabel.Position = UDim2.fromOffset(18, keepY + 48)

	keepNew.Visible = mine and not autoRunning
	keepOld.Visible = mine and not autoRunning
	local pity = if type(state.Pity) == "number" then state.Pity else 0
	pityLabel.Text = if Rules.PityReady(pity) then "Next roll: Epic or better guaranteed"
		else string.format("Epic or better guaranteed within %d rolls", Config.PityRolls - pity)
	statusLabel.Text = if autoRunning then string.format("Auto-rolling until %s%s (%s)...", gradeInfo.Name, if minGrade < #Config.Grades then "+" else "",
		if targetEnchant == "ANY" then "Any enchantment" elseif Config.Enchantments[targetEnchant] then Config.Enchantments[targetEnchant].Name else "Any")
		else lastMessage
end

local remote: RemoteFunction? = nil
local function request(action: string, ...: any): any
	if not remote then
		local folder = remotes:FindFirstChild("ReforgeRemotes")
		remote = folder and folder:FindFirstChild("ReforgeRequest") :: RemoteFunction?
	end
	if not remote then return { Ok = false, Message = "The anvil is not ready yet." } end
	local ok, result = pcall((remote :: RemoteFunction).InvokeServer, remote, action, ...)
	if not ok or type(result) ~= "table" then return { Ok = false, Message = "The anvil did not answer. Try again." } end
	return result
end

local function act(action: string, choice: any?)
	if busy or not selected then return end
	busy = true
	render()
	local uuid = selected :: string
	local result = request(action, uuid, choice)
	busy = false
	lastMessage = tostring(result.Message or "")
	if result.Ok and action == "ROLL" and type(result.Enchantment) == "table" and Rules.IsEnchantment(result.Enchantment) then
		-- Show the roll at once; the profile sync that follows confirms it.
		local p = profile()
		if p then
			p.Reforge = p.Reforge or {}
			p.Reforge.Pending = { UUID = uuid, Enchantment = result.Enchantment }
			lastSeenRolls = if type(p.Reforge.Rolls) == "number" then p.Reforge.Rolls + 1 else lastSeenRolls
		end
		UIFeel.Pop(resultCard, if result.Enchantment.Grade >= Config.PityGrade then 0.25 else 0.12)
		UIFeel.Sfx(if result.Enchantment.Grade >= Config.PityGrade then "UpgradeSuccess" else "StarTick")
		if result.Enchantment.Grade >= Config.PityGrade then
			UIFeel.Burst(resultCard, UDim2.fromScale(0.5, 0.5), Config.Grades[result.Enchantment.Grade].Color, 14, resultCard.ZIndex + 2, 140)
		end
	elseif result.Ok and action == "CHOOSE" then
		local p = profile()
		if p and p.Reforge then p.Reforge.Pending = nil end
		UIFeel.Sfx("Click")
	elseif not result.Ok then
		UIFeel.Deny(if action == "AUTO_START" then autoButton else rollButton)
	end
	render()
end

local function updateAutoFilter(payload: { MinGrade: number?, Enchantment: string? })
	if busy or isAutoActive() or not ownsAutoPass() then return end
	local p = profile()
	if p then
		p.Reforge = p.Reforge or {}
		if payload.MinGrade then p.Reforge.AutoMinGrade = payload.MinGrade end
		if payload.Enchantment then p.Reforge.AutoEnchantment = payload.Enchantment end
	end
	UIFeel.Sfx("Click")
	render()
	task.spawn(function()
		local result = request("AUTO_CONFIG", payload)
		if not result.Ok then
			lastMessage = tostring(result.Message or "")
		end
		if gui.Enabled then render() end
	end)
end

rollButton.Activated:Connect(function()
	if isAutoActive() then return end
	act("ROLL")
end)

autoButton.Activated:Connect(function()
	if busy then return end
	if isAutoActive() then
		task.spawn(function()
			local result = request("AUTO_STOP")
			lastMessage = tostring(result.Message or "Auto-Reforge stopped.")
			if gui.Enabled then render() end
		end)
		return
	end
	if not ownsAutoPass() then
		if PASS_CONFIG and PASS_CONFIG.GamePassId ~= 0 then
			lastMessage = "Confirm Reforge Auto-Roll in the Roblox prompt..."
			render()
			pcall(function()
				MarketplaceService:PromptGamePassPurchase(player, PASS_CONFIG.GamePassId)
			end)
		else
			lastMessage = "Reforge Auto-Roll GamePass is coming soon."
			UIFeel.Deny(autoButton)
			render()
		end
		return
	end
	act("AUTO_START")
end)

gradeFilterBtn.Activated:Connect(function()
	if busy or isAutoActive() or not ownsAutoPass() then return end
	local p = profile()
	local state: any = if p and type(p.Reforge) == "table" then p.Reforge else {}
	local cleanGrade = Rules.SanitizeAutoFilter(state.AutoMinGrade, nil)
	local current = cleanGrade or Config.DefaultAutoMinGrade
	local nextGrade = if current >= #Config.Grades then 1 else current + 1
	updateAutoFilter({ MinGrade = nextGrade })
end)

enchantFilterBtn.Activated:Connect(function()
	if busy or isAutoActive() or not ownsAutoPass() then return end
	local p = profile()
	local state: any = if p and type(p.Reforge) == "table" then p.Reforge else {}
	local _, cleanEnchant = Rules.SanitizeAutoFilter(nil, state.AutoEnchantment)
	local current = cleanEnchant or Config.DefaultAutoEnchantment
	local idx = table.find(ENCHANT_CYCLE, current) or 1
	local nextEnchant = ENCHANT_CYCLE[(idx % #ENCHANT_CYCLE) + 1]
	updateAutoFilter({ Enchantment = nextEnchant })
end)

keepNew.Activated:Connect(function() act("CHOOSE", "NEW") end)
keepOld.Activated:Connect(function() act("CHOOSE", "OLD") end)

local function isOpen(): boolean return gui.Enabled end
local function closeWindow()
	gui.Enabled = false
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(false)
	end
	if isAutoActive() then
		task.spawn(function()
			request("AUTO_STOP")
		end)
	end
end
local function openWindow()
	if gui.Enabled then return end
	WindowManager.CloseAll()
	lastMessage = ""
	local p = profile()
	lastSeenRolls = if p and type(p.Reforge) == "table" and type(p.Reforge.Rolls) == "number" then p.Reforge.Rolls else nil
	gui.Enabled = true
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(true)
	end
	render()
	UIFeel.WindowIn(scale, fit())
	WindowManager.Opened("Reforge")
end
close.Activated:Connect(function() WindowManager.Close("Reforge") end)

WindowManager.Register("Reforge", {
	Open = openWindow,
	Close = closeWindow,
	IsOpen = isOpen,
	Root = function() return root end,
	HudCurrency = true,
})

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player or prompt.Name ~= Config.PromptName then return end
	if WindowManager.IsOpen("Reforge") then WindowManager.Close("Reforge") else openWindow() end
end)

profileSync.OnClientEvent:Connect(function()
	-- HUDController patches _G.CurrentProfile on the same event; read it after that.
	if not gui.Enabled then return end
	task.defer(function()
		if not gui.Enabled then return end
		local p = profile()
		local state: any = if p and type(p.Reforge) == "table" then p.Reforge else nil
		local rolls = if state and type(state.Rolls) == "number" then state.Rolls else nil
		local pending = if state and type(state.Pending) == "table" and Rules.IsEnchantment(state.Pending.Enchantment) then state.Pending else nil
		if rolls ~= nil and lastSeenRolls ~= nil and rolls > lastSeenRolls and pending then
			local grade = pending.Enchantment.Grade
			UIFeel.Pop(resultCard, if grade >= Config.PityGrade then 0.22 else 0.08)
			UIFeel.Sfx(if grade >= Config.PityGrade then "UpgradeSuccess" else "StarTick")
			if grade >= Config.PityGrade then
				UIFeel.Burst(resultCard, UDim2.fromScale(0.5, 0.5), Config.Grades[grade].Color, 14, resultCard.ZIndex + 2, 140)
			end
		end
		lastSeenRolls = rolls
		render()
	end)
end)

local function onAttrChanged()
	if gui.Enabled then render() end
end
player:GetAttributeChangedSignal("ReforgeAutoRollActive"):Connect(onAttrChanged)
player:GetAttributeChangedSignal("ReforgeAutoRollUUID"):Connect(onAttrChanged)
player:GetAttributeChangedSignal(PASS_ATTR):Connect(onAttrChanged)
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(who, passId, purchased)
	if who == player and PASS_CONFIG and PASS_CONFIG.GamePassId ~= 0 and passId == PASS_CONFIG.GamePassId then
		lastMessage = if purchased then "Reforge Auto-Roll unlocked!" else "Purchase closed."
		if gui.Enabled then render() end
	end
end)
if RunService:IsStudio() then
	player:GetAttributeChangedSignal("StudioGrantReforgeAutoRoll"):Connect(onAttrChanged)
	Workspace:GetAttributeChangedSignal("StudioGrantReforgeAutoRoll"):Connect(onAttrChanged)
end
