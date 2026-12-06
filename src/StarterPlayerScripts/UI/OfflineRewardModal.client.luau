--!strict
-- StarterPlayerScripts/UI/OfflineRewardModal.client.luau
-- Displays "Welcome Back, Master!" Offline Accumulation Modal (GDD Sections 2.4 & 4.3)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TycoonRemotes = Remotes:WaitForChild("TycoonGachaRemotes")
local OfflineRewardEvent = TycoonRemotes:WaitForChild("OfflineRewardClaimed") :: RemoteEvent
local Util = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util")
local GildedGrimoire = require(Util:WaitForChild("GildedGrimoire"))
local GrimoireIcons = require(Util:WaitForChild("GrimoireIcons"))
local ModalFit = require(script.Parent:WaitForChild("ModalFit"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))
local WindowManager = require(script.Parent:WaitForChild("WindowManager"))

local C = {
	Scrim = Color3.fromRGB(6, 10, 16),
	Panel = Color3.fromRGB(11, 16, 24),
	CardBg = Color3.fromRGB(16, 25, 40),
	Border = Color3.fromRGB(229, 196, 112),
	BorderGlow = Color3.fromRGB(229, 196, 112),
	BorderCard = Color3.fromRGB(51, 65, 85),
	Text = Color3.fromRGB(238, 244, 251),
	TextMuted = Color3.fromRGB(148, 163, 184),
	GoldYellow = Color3.fromRGB(229, 196, 112),
	Green = Color3.fromRGB(74, 222, 128),
}

local function createModalGui(): (ScreenGui, TextButton, Frame, UIScale, TextLabel, TextLabel, TextLabel, TextButton)
	local gui = Instance.new("ScreenGui")
	gui.Name = "OfflineRewardScreenGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 100
	gui.Parent = PlayerGui

	local scrim = Instance.new("TextButton")
	scrim.Name = "Scrim"
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.BackgroundColor3 = C.Scrim
	scrim.BackgroundTransparency = 0.45
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.Active = true
	scrim.Visible = false
	scrim:SetAttribute("NoFeel", true)
	scrim.Parent = gui

	local modal = Instance.new("Frame")
	modal.Name = "ModalFrame"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromOffset(560, 420)
	modal.BackgroundColor3 = C.Panel
	modal.BorderSizePixel = 0
	modal.Active = true
	modal.Visible = false
	modal.Parent = gui

	local scale = Instance.new("UIScale")
	scale.Name = "ModalScale"
	scale.Scale = 1
	scale.Parent = modal

	-- Clear Glass: the HUD glass, near-opaque so the summary reads on its own; Montserrat type.
	GildedGrimoire.GlassFrame(modal, { Transparency = 0.12 })

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -40, 0, 36)
	title.Position = UDim2.fromOffset(20, 24)
	title.BackgroundTransparency = 1
	title.Text = "WELCOME BACK!"
	title.Font = Enum.Font.GothamBlack
	title.TextSize = 22
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Parent = modal
	local titleGold = Instance.new("UIGradient")
	titleGold.Rotation = 90
	titleGold.Color = ColorSequence.new(Color3.new(1, 1, 1), GildedGrimoire.Text.Gold)
	titleGold.Parent = title

	local sub = Instance.new("TextLabel")
	sub.Name = "Subtitle"
	sub.Size = UDim2.new(1, -40, 0, 22)
	sub.Position = UDim2.fromOffset(20, 62)
	sub.BackgroundTransparency = 1
	sub.Text = "OFFLINE EARNINGS"
	sub.Font = Enum.Font.GothamBold
	sub.TextSize = 12
	sub.TextColor3 = C.TextMuted
	sub.Parent = modal

	local card = Instance.new("Frame")
	card.Name = "RewardCard"
	card.Size = UDim2.new(1, -48, 0, 190)
	card.Position = UDim2.fromOffset(24, 100)
	card.BackgroundColor3 = C.CardBg
	card.BorderSizePixel = 0
	card.Parent = modal

	GildedGrimoire.GlassFrame(card, { Raised = true, Accent = GildedGrimoire.Glass.Royal })
	-- A drawn gold-coin stack beside the amount.
	local coin = GrimoireIcons.Create("Gold", 52, card, 3)
	coin.AnchorPoint = Vector2.new(0, 0.5)
	coin.Position = UDim2.new(0, 24, 0, 50)

	local goldDisplay = Instance.new("TextLabel")
	goldDisplay.Name = "GoldDisplay"
	goldDisplay.Size = UDim2.new(1, -20, 0, 60)
	goldDisplay.Position = UDim2.fromOffset(10, 20)
	goldDisplay.BackgroundTransparency = 1
	goldDisplay.Text = "+0 GOLD"
	goldDisplay.Font = Enum.Font.GothamBlack
	goldDisplay.TextSize = 34
	goldDisplay.TextColor3 = C.GoldYellow
	goldDisplay.Parent = card

	local details = Instance.new("TextLabel")
	details.Name = "Details"
	details.Size = UDim2.new(1, -24, 0, 80)
	details.Position = UDim2.fromOffset(12, 90)
	details.BackgroundTransparency = 1
	details.Text = ""
	details.Font = Enum.Font.GothamMedium
	details.TextSize = 14
	details.TextColor3 = C.Text
	details.RichText = true
	details.Parent = card

	local claimBtn = Instance.new("TextButton")
	claimBtn.Name = "ClaimButton"
	claimBtn.AnchorPoint = Vector2.new(0.5, 1)
	claimBtn.Position = UDim2.new(0.5, 0, 1, -24)
	claimBtn.Size = UDim2.fromOffset(260, 46)
	claimBtn.BackgroundColor3 = Color3.fromRGB(22, 32, 48)
	claimBtn.BorderSizePixel = 0
	claimBtn.Text = "CONTINUE"
	claimBtn.Font = Enum.Font.GothamBold
	claimBtn.TextSize = 15
	claimBtn.TextColor3 = C.GoldYellow
	claimBtn.AutoButtonColor = true
	claimBtn.Parent = modal

	claimBtn.AutoButtonColor = false
	-- The primary call to action: a solid Royal button with dark text.
	GildedGrimoire.GlassFrame(claimBtn)
	claimBtn.BackgroundColor3 = GildedGrimoire.Glass.Royal
	claimBtn.BackgroundTransparency = 0
	claimBtn.TextColor3 = GildedGrimoire.Glass.Base
	GildedGrimoire.GlassTexts(modal)
	GildedGrimoire.GlassText(title, "Title")
	GildedGrimoire.GlassText(claimBtn, "Title")
	claimBtn.TextStrokeTransparency = 1
	claimBtn:SetAttribute("NoReadabilityStroke", true)

	return gui, scrim, modal, scale, title, sub, details, claimBtn
end

local gui, scrim, modal, modalScale, titleLbl, subLbl, detailsLbl, claimBtn = createModalGui()
ModalFit.Bind(modal, modalScale, 560, 420)
local goldDisplayLbl = modal:WaitForChild("RewardCard"):WaitForChild("GoldDisplay") :: TextLabel
local showToken = 0
local isOpen = false

local function formatTime(minutes: number): string
	local h = math.floor(minutes / 60)
	local m = minutes % 60
	if h > 0 and m > 0 then
		return string.format("%d hours %d minutes", h, m)
	elseif h > 0 then
		return string.format("%d hours", h)
	end
	return string.format("%d minutes", m)
end

-- The join loading screen (ReplicatedFirst/LoadingScreen) sets ClientLoaded when it fades; open
-- only after that so the count-up isn't played behind it. Capped so the popup can't be lost.
local function waitForClientLoaded()
	local waited = 0
	while LocalPlayer:GetAttribute("ClientLoaded") ~= true and (LocalPlayer:GetAttribute("PlotAssignState") == "QUEUED" or waited < 30) do
		local dt = task.wait(0.1)
		if LocalPlayer:GetAttribute("PlotAssignState") ~= "QUEUED" then
			waited += dt
		end
	end
end

OfflineRewardEvent.OnClientEvent:Connect(function(payload: any)
	if not payload or type(payload.GoldEarned) ~= "number" then return end
	waitForClientLoaded()

	local gold = payload.GoldEarned
	local offlineMin = payload.OfflineMinutes or 0
	local cappedMin = payload.CappedMinutes or offlineMin
	local rate = payload.RatePerMin or 0
	local level = payload.GuardPostLevel or 1
	local bossTier = payload.BiomeBossTier or 0

	goldDisplayLbl.Text = "+0 GOLD"

	local timeText = formatTime(offlineMin)
	local capNotice = ""
	if offlineMin > cappedMin then
		capNotice = string.format(" <font color=\"#EF4444\">(Capped at %s)</font>", formatTime(cappedMin))
	end

	local bossBonusText = bossTier > 0 and string.format("  •  Boss Tier %d (+%d%%)", bossTier, bossTier * 15) or ""

	detailsLbl.Text = string.format(
		"Offline: <b>%s</b>%s\nGuard Post: <b>Lv.%d</b>%s\nIncome: <b>%.1f Gold / min</b>\n<font color=\"#4ADE80\">Gold added to your balance.</font>",
		timeText,
		capNotice,
		level,
		bossBonusText,
		rate
	)

	showToken += 1
	local token = showToken
	isOpen = true
	scrim.Visible = true
	modal.Visible = true
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(true)
	end
	-- The total ticks up, then lands with a pop, a coin burst and the reward sound.
	task.delay(0.25, function()
		if showToken ~= token or not modal.Visible then return end
		UIFeel.CountUp(goldDisplayLbl, 0, gold, 0.9, "+%d GOLD")
		task.wait(0.9)
		if showToken ~= token or not modal.Visible then return end
		goldDisplayLbl.Text = string.format("+%d GOLD", gold)
		UIFeel.Pop(goldDisplayLbl, 0.2)
		UIFeel.Sfx("Reward")
		UIFeel.Haptic("Notify")
		local card = goldDisplayLbl.Parent
		if card and card:IsA("GuiObject") then
			UIFeel.Burst(card, UDim2.fromScale(0.5, 0.5), C.GoldYellow, 12, goldDisplayLbl.ZIndex + 1, 120)
		end
	end)
end)

local function closeModal()
	if not isOpen and not modal.Visible then return end
	showToken += 1
	isOpen = false
	scrim.Visible = false
	modal.Visible = false
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(false)
	end
end

claimBtn.Activated:Connect(function()
	WindowManager.Close("OfflineReward")
end)
scrim.Activated:Connect(function()
	WindowManager.Close("OfflineReward")
end)

-- A window like any other for WindowManager: opening another window, or Backspace / B, dismisses it
-- (the Gold is already in the balance), so it never sits on top of the Index or a facility.
WindowManager.Register("OfflineReward", {
	IsOpen = function() return modal.Visible end,
	Close = closeModal,
	Root = function() return modal end,
})
modal:GetPropertyChangedSignal("Visible"):Connect(function()
	if modal.Visible then WindowManager.Opened("OfflineReward") end
end)
