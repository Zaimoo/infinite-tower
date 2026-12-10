--!strict
-- StarterPlayerScripts/UI/ReforgeController.client.luau
-- Host for the Runesmith's Anvil window (Weapon Reforge, GDD §7.6). The station's prompt on the Cloister
-- Commons opens it; the window itself is React (UI/Reforge/App: weapon cards with their holders, the
-- current-vs-new comparison, pity, odds and actions). This script owns the ScreenGui, the remote and the
-- open/close lifecycle. Every action goes through ReforgeRemotes.ReforgeRequest and is validated on the
-- server; the balance, enchantments and the waiting roll come back in the profile sync.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Packages = ReplicatedStorage:WaitForChild("Packages")
local React = require(Packages:WaitForChild("React"))
local ReactRoblox = require(Packages:WaitForChild("ReactRoblox"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"):WaitForChild("ReforgeConfig"))
local ShopConfig = require(Shared.Config:WaitForChild("ShopConfig"))
local Rules = require(Shared:WaitForChild("Util"):WaitForChild("ReforgeRules"))

local UI = script.Parent
local WindowManager = require(UI:WaitForChild("WindowManager"))
local Kit = require(UI:WaitForChild("Kit"))
local App = require(UI:WaitForChild("Reforge"):WaitForChild("App"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local syndicate = remotes:WaitForChild("SyndicateRemotes")
local profileSync = syndicate:WaitForChild("ProfileDeltaSync") :: RemoteEvent

local PASS_CONFIG = ShopConfig.Passes and ShopConfig.Passes.ReforgeAutoRoll
local PASS_ATTR = if PASS_CONFIG then PASS_CONFIG.Attribute else "OwnsReforgeAutoRoll"
local PASS_LIVE = PASS_CONFIG ~= nil and PASS_CONFIG.GamePassId ~= 0

-- The ScreenGui keeps its name: the onboarding guide finds the window (and its CloseButton) by it.
local gui = Instance.new("ScreenGui")
gui.Name = "ReforgeWindow"
gui.ResetOnSpawn = false
gui.DisplayOrder = 40
gui.Enabled = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.Parent = playerGui
local reactRoot = ReactRoblox.createRoot(gui)

local open = false
local busy = false
local version = 0
local rollSequence = 0
local lastSeenRolls: number? = nil -- the server's roll count already revealed in the window
local lastSelection: string? = nil
local backHandler: (() -> boolean)? = nil
local livePassPrice = if PASS_CONFIG then PASS_CONFIG.RobuxPrice else 199
local render: () -> ()

local function profile(): any
	return (_G :: any).CurrentProfile
end

local function reforgeState(): any
	local p = profile()
	return if type(p) == "table" and type(p.Reforge) == "table" then p.Reforge else nil
end

local function ownsAutoPass(): boolean
	if player:GetAttribute(PASS_ATTR) == true then return true end
	if RunService:IsStudio() then
		return player:GetAttribute("StudioGrantReforgeAutoRoll") == true
			or Workspace:GetAttribute("StudioGrantReforgeAutoRoll") == true
	end
	return false
end

local function autoUUID(): string?
	if player:GetAttribute("ReforgeAutoRollActive") ~= true then return nil end
	local uuid = player:GetAttribute("ReforgeAutoRollUUID")
	return if type(uuid) == "string" and uuid ~= "" then uuid else nil
end

local function screenSize(): Vector2
	local size = gui.AbsoluteSize
	if size.X >= 64 and size.Y >= 64 then return size end
	local camera = Workspace.CurrentCamera
	return if camera then camera.ViewportSize else Vector2.new(1280, 720)
end

local function setModalFocus(on: boolean)
	local setter = (_G :: any).SetModalFocusMode
	if type(setter) == "function" then setter(on) end
end

if PASS_LIVE and PASS_CONFIG then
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

--------------------------------------------------------------------------------------------------------
-- Requests
--------------------------------------------------------------------------------------------------------
local remote: RemoteFunction? = nil
local function request(action: string, ...: any): any
	if not remote then
		local folder = remotes:FindFirstChild("ReforgeRemotes")
		local found = folder and folder:FindFirstChild("ReforgeRequest")
		remote = if found and found:IsA("RemoteFunction") then found :: RemoteFunction else nil
	end
	if not remote then return { Ok = false, Message = "The anvil is not ready yet." } end
	local ok, result = pcall((remote :: RemoteFunction).InvokeServer, remote, action, ...)
	if not ok or type(result) ~= "table" then return { Ok = false, Message = "The anvil did not answer. Try again." } end
	return result
end

-- Shows a roll the server has counted (once, whichever of the reply or the profile sync lands first).
local function reveal(rolls: number)
	if lastSeenRolls ~= nil and rolls <= lastSeenRolls then return end
	lastSeenRolls = rolls
	rollSequence += 1
end

local function refuse(result: any)
	local message = tostring(result.Message or "")
	Kit.Notify.Push("warn", if message ~= "" then message else "The anvil refused.")
end

local function roll(uuid: string)
	if busy or not open then return end
	local state = reforgeState()
	local rollsBefore = if state and type(state.Rolls) == "number" then state.Rolls else 0
	busy = true
	render()
	local result = request("ROLL", uuid)
	busy = false
	if result.Ok and Rules.IsEnchantment(result.Enchantment) then
		-- Show the roll at once; the profile sync that follows confirms it.
		local p = profile()
		if type(p) == "table" then
			p.Reforge = if type(p.Reforge) == "table" then p.Reforge else {}
			p.Reforge.Pending = { UUID = uuid, Enchantment = { Id = result.Enchantment.Id, Grade = result.Enchantment.Grade } }
		end
		reveal(rollsBefore + 1)
	elseif not result.Ok then
		refuse(result)
	end
	render()
end

local function choose(uuid: string, keepNew: boolean)
	if busy or not open then return end
	local state = reforgeState()
	local pending = if state and type(state.Pending) == "table" and state.Pending.UUID == uuid then state.Pending else nil
	busy = true
	render()
	local result = request("CHOOSE", uuid, if keepNew then "NEW" else "OLD")
	busy = false
	if result.Ok then
		local p = profile()
		if type(p) == "table" and type(p.Reforge) == "table" then p.Reforge.Pending = nil end
		local artifact = type(p) == "table" and type(p.Artifacts) == "table" and p.Artifacts[uuid] or nil
		if keepNew and pending and type(artifact) == "table" and Rules.IsEnchantment(pending.Enchantment) then
			artifact.Enchantment = { Id = pending.Enchantment.Id, Grade = pending.Enchantment.Grade }
			Kit.Notify.Push("success", "Enchantment applied|" .. Rules.Describe(pending.Enchantment))
		else
			Kit.Notify.Push("info", "Roll discarded")
		end
	else
		refuse(result)
	end
	render()
end

local function autoStart(uuid: string)
	if busy or not open then return end
	busy = true
	render()
	local result = request("AUTO_START", uuid)
	busy = false
	if not result.Ok then refuse(result) end
	render()
end

local function autoStop()
	task.spawn(function()
		local result = request("AUTO_STOP")
		if open and result.Ok then Kit.Notify.Push("info", "Auto-Roll stopped") end
		render()
	end)
end

local function autoConfig(payload: { MinGrade: number?, Enchantment: string? })
	if busy or not open or autoUUID() ~= nil or not ownsAutoPass() then return end
	local state = reforgeState()
	local p = profile()
	if type(p) ~= "table" then return end
	if not state then
		state = {}
		p.Reforge = state
	end
	local before = { MinGrade = state.AutoMinGrade, Enchantment = state.AutoEnchantment }
	-- Change it on screen at once; put it back if the server says no (it syncs only on success).
	if payload.MinGrade then state.AutoMinGrade = payload.MinGrade end
	if payload.Enchantment then state.AutoEnchantment = payload.Enchantment end
	render()
	task.spawn(function()
		local result = request("AUTO_CONFIG", payload)
		if not result.Ok then
			if payload.MinGrade then state.AutoMinGrade = before.MinGrade end
			if payload.Enchantment then state.AutoEnchantment = before.Enchantment end
			refuse(result)
		end
		render()
	end)
end

local function buyPass()
	if not (PASS_LIVE and PASS_CONFIG) then
		Kit.Notify.Push("info", "Reforge Auto-Roll is coming soon.")
		return
	end
	pcall(function()
		MarketplaceService:PromptGamePassPurchase(player, PASS_CONFIG.GamePassId)
	end)
end

--------------------------------------------------------------------------------------------------------
-- Rendering and the open/close lifecycle
--------------------------------------------------------------------------------------------------------
render = function()
	if not open then return end
	version += 1
	reactRoot:render(React.createElement(App, {
		Profile = profile(),
		Version = version,
		Screen = screenSize(),
		Busy = busy,
		AutoUUID = autoUUID(),
		OwnsPass = ownsAutoPass(),
		PassLive = PASS_LIVE,
		PassPrice = livePassPrice,
		RollSequence = rollSequence,
		InitialSelection = lastSelection,
		OnSelection = function(uuid: string?) lastSelection = uuid end,
		OnRoll = function(uuid: string) task.spawn(roll, uuid) end,
		OnChoose = function(uuid: string, keepNew: boolean) task.spawn(choose, uuid, keepNew) end,
		OnAutoStart = function(uuid: string) task.spawn(autoStart, uuid) end,
		OnAutoStop = autoStop,
		OnAutoConfig = autoConfig,
		OnBuyPass = buyPass,
		OnClose = function() WindowManager.Close("Reforge") end,
		BindBack = function(handler: (() -> boolean)?) backHandler = handler end,
	}))
end

local function isOpen(): boolean
	return open
end

local function closeWindow()
	if not open then return end
	open = false
	busy = false
	reactRoot:render(nil)
	gui.Enabled = false
	setModalFocus(false)
	if autoUUID() ~= nil or player:GetAttribute("ReforgeAutoRollActive") == true then
		task.spawn(request, "AUTO_STOP")
	end
end

local function openWindow()
	if open then return end
	WindowManager.CloseAll("Reforge")
	local state = reforgeState()
	lastSeenRolls = if state and type(state.Rolls) == "number" then state.Rolls else nil
	open = true
	gui.Enabled = true
	setModalFocus(true)
	render()
	WindowManager.Opened("Reforge")
end

WindowManager.Register("Reforge", {
	Open = openWindow,
	Close = closeWindow,
	IsOpen = isOpen,
	-- The Odds & Effects dialog closes first; otherwise Backspace / B closes the window.
	Back = function(): boolean
		local handler = backHandler
		return handler ~= nil and handler()
	end,
	Root = function(): GuiObject?
		local window = gui:FindFirstChild("Window")
		return if window and window:IsA("GuiObject") then window else nil
	end,
	HudCurrency = false, -- the window shows its own Gems
})

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player or prompt.Name ~= Config.PromptName then return end
	if open then WindowManager.Close("Reforge") else openWindow() end
end)

profileSync.OnClientEvent:Connect(function()
	-- HUDController patches _G.CurrentProfile on the same event; read it after that.
	if not open then return end
	task.defer(function()
		if not open then return end
		local state = reforgeState()
		local rolls = if state and type(state.Rolls) == "number" then state.Rolls else nil
		local pending = if state and type(state.Pending) == "table" and Rules.IsEnchantment(state.Pending.Enchantment) then state.Pending else nil
		if rolls ~= nil then
			if lastSeenRolls == nil then
				lastSeenRolls = rolls
			elseif rolls > lastSeenRolls and pending then
				reveal(rolls) -- Auto-Reforge rolls, and manual rolls whose reply is still on its way
			end
		end
		render()
	end)
end)

gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	if open then render() end
end)

local function onAttrChanged()
	if open then render() end
end
player:GetAttributeChangedSignal("ReforgeAutoRollActive"):Connect(onAttrChanged)
player:GetAttributeChangedSignal("ReforgeAutoRollUUID"):Connect(onAttrChanged)
player:GetAttributeChangedSignal(PASS_ATTR):Connect(onAttrChanged)
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(who, passId, purchased)
	if who == player and PASS_LIVE and PASS_CONFIG and passId == PASS_CONFIG.GamePassId and purchased then
		Kit.Notify.Push("success", "Reforge Auto-Roll unlocked!")
		if open then render() end
	end
end)
if RunService:IsStudio() then
	player:GetAttributeChangedSignal("StudioGrantReforgeAutoRoll"):Connect(onAttrChanged)
	Workspace:GetAttributeChangedSignal("StudioGrantReforgeAutoRoll"):Connect(onAttrChanged)
end
