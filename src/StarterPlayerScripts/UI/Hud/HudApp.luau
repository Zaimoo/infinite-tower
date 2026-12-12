--!strict
-- StarterPlayerScripts/UI/Hud/HudApp.luau
-- Phase 5 HUD root (§2): travel row (top centre), Left Rail (menus), Right Rail (offers, combat), Next Goal card, Squad Status Card,
-- Squad Power badge and the Hero Index modal. Zones are placed from the live screen size so they
-- never overlap: the Right Rail starts below the goal card and stops above the power badge, the
-- Left Rail stops above the status card, and rail buttons shrink (never below 44 px) to fit. The
-- player list is Roblox's default CoreGui PlayerList (Tab toggles it).

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local ReactRoblox = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("ReactRoblox"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local TreeConfig = require(Shared:WaitForChild("Config"):WaitForChild("FortressTreeConfig"))
local FortressTree = require(Shared:WaitForChild("Util"):WaitForChild("FortressTree"))
local HubLayout = require(Shared:WaitForChild("Config"):WaitForChild("HubLayout"))
local HudLayoutMath = require(Shared:WaitForChild("Util"):WaitForChild("HudLayoutMath"))
local BillboardBudgetRules = require(Shared:WaitForChild("Util"):WaitForChild("BillboardBudgetRules"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))

local Theme = require(script.Parent:WaitForChild("Theme"))
local Store = require(script.Parent:WaitForChild("Store"))
local WindowManager = require(script.Parent.Parent:WaitForChild("WindowManager"))
local Whistles = require(script.Parent:WaitForChild("Whistles"))
local Components = require(script.Parent:WaitForChild("Components"))
local TouchHud = require(script.Parent:WaitForChild("TouchHud"))
local HeroIndex = require(script.Parent:WaitForChild("HeroIndex"))
local BackpackPanel = require(script.Parent:WaitForChild("BackpackPanel"))
local FacilityPanel = require(script.Parent:WaitForChild("FacilityPanel"))
local ShopPanel = require(script.Parent:WaitForChild("ShopPanel"))
local RewardsPanel = require(script.Parent:WaitForChild("RewardsPanel"))
local RewardsStore = require(script.Parent:WaitForChild("RewardsStore"))
local BattlePassPanel = require(script.Parent:WaitForChild("BattlePassPanel"))
local BoostStrip = require(script.Parent:WaitForChild("BoostStrip"))
local SquadBar = require(script.Parent:WaitForChild("SquadBar"))
local RelicSatchel = require(Shared:WaitForChild("Util"):WaitForChild("RelicSatchel"))
local BattlePassRules = require(Shared:WaitForChild("Util"):WaitForChild("BattlePassRules"))
local TowerEventHud = require(script.Parent:WaitForChild("TowerEventHud"))
local RaidHud = require(script.Parent:WaitForChild("RaidHud"))

-- Support facilities shown in the Phase 5 gothic panel.
local PANEL_FACILITIES = { GuardPost = true, Market = true, TrainingGrounds = true, GodsBlessing = true }

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TeleportRequest: RemoteEvent? = Remotes:FindFirstChild("TeleportRequest") :: RemoteEvent?
if not TeleportRequest then
	task.spawn(function()
		TeleportRequest = Remotes:WaitForChild("TeleportRequest", 10) :: RemoteEvent?
	end)
end

local lastTeleportClock = 0
local pendingTeleportDest: string? = nil
local pendingTeleportRequestId: string? = nil
local pendingTeleportChanged = Instance.new("BindableEvent")
local teleportListenerBound = false

local function setPendingTeleport(dest: string?, reqId: string?)
	if pendingTeleportDest == dest and pendingTeleportRequestId == reqId then
		return
	end
	pendingTeleportDest = dest
	pendingTeleportRequestId = reqId
	pendingTeleportChanged:Fire()
end

local requestTeleport: (destination: "Island" | "Hub" | "Tower" | "TowerGate", confirmOpts: { ConfirmToken: string?, ConfirmRelicId: number?, ConfirmSatchelKey: string? }?) -> ()

local function bindTeleportListener(remote: RemoteEvent)
	if teleportListenerBound then
		return
	end
	teleportListenerBound = true
	remote.OnClientEvent:Connect(function(resp: any)
		if type(resp) ~= "table" then
			return
		end
		if resp.RequestId ~= nil and pendingTeleportRequestId ~= nil and resp.RequestId ~= pendingTeleportRequestId then
			return
		end
		setPendingTeleport(nil, nil)
		if resp.Status == "OK" then
			lastTeleportClock = os.clock()
			return
		end
		if resp.Status == "CONFIRM_RELIC_DROP" and type(resp.ConfirmToken) == "string" then
			local dest = (resp.Destination or "Hub") :: "Island" | "Hub" | "Tower" | "TowerGate"
			local relicCount = if type(resp.RelicCount) == "number" and resp.RelicCount > 1 then math.floor(resp.RelicCount) else 1
			local relicName = if type(resp.RelicName) == "string" and resp.RelicName ~= "" then resp.RelicName else "your relic"
			local reasonNote = if resp.Reason == "RELIC_CHANGED"
				then (if relicCount > 1 then "Your carried satchel changed. " else "Your carried relic changed. ")
				elseif resp.Reason == "TOKEN_EXPIRED" then "Confirmation timed out. "
				else ""
			local okKit, Kit = pcall(require, script.Parent.Parent:WaitForChild("Kit"))
			if okKit and Kit and Kit.Confirm then
				Kit.Confirm.Ask({
					Tier = "Soft",
					Title = if relicCount > 1 then string.format("Drop %d relics?", relicCount) else "Leave your relic behind?",
					Body = if relicCount > 1
						then string.format("%sFast travel drops all %d carried relics where you stand. Carry them to a sanctuary to bank safely.", reasonNote, relicCount)
						else string.format("%sFast travel drops %s where you stand. Carry it to a sanctuary to bank it safely.", reasonNote, relicName),
					CancelText = if relicCount > 1 then "Keep relics" else "Keep relic",
					ConfirmText = "Drop & travel",
					ConfirmIntent = "Danger",
					OnConfirm = function()
						requestTeleport(dest, {
							ConfirmToken = resp.ConfirmToken,
							ConfirmRelicId = resp.RelicId,
							ConfirmSatchelKey = resp.SatchelKey,
						})
					end,
				})
			end
		end
	end)
end

if TeleportRequest then
	bindTeleportListener(TeleportRequest)
else
	task.spawn(function()
		local remote = Remotes:WaitForChild("TeleportRequest", 10) :: RemoteEvent?
		if remote then
			TeleportRequest = remote
			bindTeleportListener(remote)
		end
	end)
end

requestTeleport = function(destination: "Island" | "Hub" | "Tower" | "TowerGate", confirmOpts: { ConfirmToken: string?, ConfirmRelicId: number?, ConfirmSatchelKey: string? }?)
	local now = os.clock()
	if not confirmOpts and (now - lastTeleportClock < 1.5 or pendingTeleportDest ~= nil) then
		return
	end
	if _G.SetViewSquad and _G.IsViewingSquad and _G.IsViewingSquad() then
		_G.SetViewSquad(false)
	end
	if not TeleportRequest then
		TeleportRequest = Remotes:FindFirstChild("TeleportRequest") :: RemoteEvent?
	end
	if TeleportRequest then
		bindTeleportListener(TeleportRequest)
		local reqId = HttpService:GenerateGUID(false)
		setPendingTeleport(destination, reqId)
		TeleportRequest:FireServer(destination, {
			RequestId = reqId,
			ConfirmToken = if confirmOpts then confirmOpts.ConfirmToken else nil,
			ConfirmRelicId = if confirmOpts then confirmOpts.ConfirmRelicId else nil,
			ConfirmSatchelKey = if confirmOpts then confirmOpts.ConfirmSatchelKey else nil,
		})
		-- Bounded timeout so travel buttons never remain stuck if a reply is lost.
		task.delay(4.0, function()
			if pendingTeleportRequestId == reqId then
				setPendingTeleport(nil, nil)
			end
		end)
	else
		warn("[HudApp] TeleportRequest remote not found!")
	end
end

local e = React.createElement
local L = Theme.Layout
local LocalPlayer = Players.LocalPlayer

local HERO_STATES = { [1] = "Idle", [2] = "Moving", [3] = "Fighting", [4] = "Down" }

local function call(name: string, ...: any)
	local fn = (_G :: any)[name]
	if type(fn) == "function" then fn(...) end
end

-- Live combat data for this player's heroes, keyed by hero UUID.
local function liveHeroes(): { [string]: any }
	local state = _G.ClientCombatState
	local out = {}
	if not state or not state.Metadata or not state.VisualNodes then return out end
	for netId, meta in pairs(state.Metadata) do
		if meta.IsHero and meta.OwnerUserId == LocalPlayer.UserId and meta.HeroUUID then
			local node = state.VisualNodes[netId]
			if node and node.HpPermille then
				out[meta.HeroUUID] = { Node = node, Meta = meta }
			end
		end
	end
	return out
end

local function buildRows(profile: any): ({ any }, string?)
	local open = FortressTree.SquadSlots(profile and profile.FortressTree)
	local bySlot: { [number]: any } = {}
	for uuid, hero in pairs(profile and profile.Heroes or {}) do
		local slot = tonumber(string.match(hero.Assignment or "", "^SQUAD_SLOT_(%d+)$"))
		if slot then bySlot[slot] = hero end
	end
	local live = liveHeroes()
	local now = os.time()
	local recalled = Whistles.Remaining("Recall") > Whistles.CooldownOf("Recall") - Whistles.RecallPause()
	local rows = {}
	for slot = 1, open do
		local hero = bySlot[slot]
		if not hero then
			table.insert(rows, { Slot = slot })
		else
			local seed = HeroCatalog.Seeds[hero.TemplateId]
			local rarity = StatFormulas.GetHeroRarity(hero)
			local row: any = {
				Slot = slot, Hero = true, Name = hero.DisplayName, TemplateId = hero.TemplateId, Archetype = hero.Archetype or (seed and seed.Archetype) or "Striker",
				Rarity = rarity, RarityName = HeroCatalog.RarityName(rarity), Stars = hero.Stars or 1, Level = hero.Level or 1,
				LevelText = StatFormulas.LevelText(hero),
			}
			local info = live[hero.UUID]
			local comaLeft = (hero.ComaUntilTimestamp or 0) - now
			if info then
				row.HpFraction = info.Node.HpPermille / 1000
				row.Gauge = info.Node.Stamina or 0
				row.State = if info.Meta.DuelSide then "Dueling" else HERO_STATES[info.Node.StateEnum or 1] or "Idle"
				if row.State ~= "Down" and row.State ~= "Dueling" and recalled then row.State = "Recalled" end
			else
				row.ShowStamina = true
				row.HpFraction = (hero.CurrentStamina or 100) / math.max(1, hero.MaxStamina or 100)
				row.Gauge = 0
				row.State = if Store.SquadAssignment ~= nil then ("Floor " .. tostring(Store.SquadAssignment)) else "Resting"
			end
			if comaLeft > 0 then
				row.State = "Down"
				row.DownSeconds = comaLeft
			end
			table.insert(rows, row)
		end
	end
	local lockedText = nil
	if open < TreeConfig.MaxSquadSlots then
		lockedText = string.format("Slots %d–%d · unlock in Upgrades", open + 1, TreeConfig.MaxSquadSlots)
	end
	return rows, lockedText
end

-- The legacy squad alerts (HUDController) that should open the Squad drawer while they show.
local function squadAlertShowing(): boolean
	local hud = LocalPlayer:FindFirstChild("PlayerGui") and LocalPlayer.PlayerGui:FindFirstChild("MasterHUDScreenGui")
	if not hud then return false end
	for _, name in { "PartiallyDefeatedSquadBanner", "SquadWipeRecoveryBanner" } do
		local banner = hud:FindFirstChild(name)
		if banner and banner:IsA("GuiObject") and banner.Visible then return true end
	end
	return false
end

local function isFloorBossBannerVisible(): boolean
	local hud = LocalPlayer:FindFirstChild("PlayerGui") and LocalPlayer.PlayerGui:FindFirstChild("MasterHUDScreenGui")
	local banner = hud and hud:FindFirstChild("FloorBossTopBanner")
	return banner ~= nil and banner:IsA("GuiObject") and banner.Visible
end

-- Heroes on the bench and fit to fight (the Squad rail badge).
local function benchedHeroes(profile: any): number
	local count, now = 0, os.time()
	for _, hero in pairs(profile and profile.Heroes or {}) do
		if hero.Assignment == "BENCHED" and (hero.ComaUntilTimestamp or 0) <= now then count += 1 end
	end
	return count
end

-- True when artifacts or heroes fill 90% or more of their backpack cap (the Backpack rail badge).
local function backpackNearlyFull(profile: any): boolean
	if not profile then return false end
	local InventoryCapacity = require(Shared:WaitForChild("Util"):WaitForChild("InventoryCapacity"))
	local artifacts = InventoryCapacity.ArtifactCount(profile) / math.max(1, InventoryCapacity.ArtifactCap(profile.FortressTree))
	local heroes = InventoryCapacity.HeroCount(profile) / math.max(1, InventoryCapacity.HeroCap(profile.FortressTree))
	return artifacts >= 0.9 or heroes >= 0.9
end

local function buildableNodes(profile: any): number
	if not profile or not (profile.Unlocks and profile.Unlocks.FortressTree) then return 0 end
	local tree = profile.FortressTree
	local gold = profile.Currencies and profile.Currencies.Gold or 0
	local floor = profile.HighestClearedFloor or 0
	local count = 0
	for _, node in TreeConfig.Nodes do
		if (node.Kind ~= "LEVEL" and node.Kind ~= "REPEATABLE") or node.Default then
			continue
		end
		local cost = FortressTree.NodeCost(tree, node.Id)
		if cost <= 0 or gold < cost then
			continue
		end
		if FortressTree.CanUnlock(tree, node.Id, gold, floor, profile.Unlocks) then
			count += 1
		end
	end
	return count
end

local function railSize(count: number, available: number): number
	if count <= 0 then return L.RailButton end
	-- Each button is the icon plus ~20% for the label that overlaps its foot.
	local per = (available - (count - 1) * L.RailGap) / count / 1.2
	return math.clamp(math.floor(per), L.RailButtonMin, L.RailButton)
end

-- A rail of `size` buttons inside `available` px of height. When even 44 px buttons don't fit in one
-- column (short screens), the rail wraps into extra columns, growing inward from its screen edge,
-- so it never runs into the cards below it.
local function rail(name: string, side: "Left" | "Right", top: number, bottom: number, size: number, available: number, buttons: { any }, screenY: number)
	local cellW = size + 24
	local cellH = size + math.floor(math.floor(size * 0.36) * 0.55) -- RailButton's own height
	local perColumn = math.max(1, math.floor((available + L.RailGap) / (cellH + L.RailGap)))
	local columns = math.max(1, math.ceil(#buttons / perColumn))
	local rows = math.min(#buttons, perColumn)
	local totalW = columns * cellW + (columns - 1) * L.RailGap
	local totalH = rows * cellH + (rows - 1) * L.RailGap

	-- Vertically center the rail on the screen, clamped safely between top and bottom boundaries
	local desiredCenterY = screenY * 0.5
	local minY = top + totalH / 2
	local maxY = bottom - totalH / 2
	local centerY = if maxY >= minY then math.clamp(desiredCenterY, minY, maxY) else (top + bottom) / 2

	local children: { [string]: any } = {
		Layout = e("UIGridLayout", {
			CellSize = UDim2.fromOffset(cellW, cellH),
			CellPadding = UDim2.fromOffset(L.RailGap, L.RailGap),
			FillDirection = Enum.FillDirection.Vertical,
			FillDirectionMaxCells = perColumn,
			SortOrder = Enum.SortOrder.LayoutOrder,
			StartCorner = if side == "Left" then Enum.StartCorner.TopLeft else Enum.StartCorner.TopRight,
		}),
	}
	for i, b in buttons do
		b.Order = i
		b.Size = size
		b.TipSide = if side == "Left" then "Right" else "Left"
		children["B" .. i] = e(Components.RailButton, b)
	end
	return e("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(if side == "Left" then 0 else 1, 0.5),
		Position = if side == "Left" then UDim2.fromOffset(L.Edge, math.round(centerY)) else UDim2.new(1, -L.Edge, 0, math.round(centerY)),
		Size = UDim2.fromOffset(totalW, totalH),
		BackgroundTransparency = 1,
	}, children)
end

-- The travel row: teleport pills side by side inside Roblox's top bar, at the very top of the
-- screen. The HUD root stops under the top bar (CoreUISafeInsets), so the row gets its own
-- full-screen layer. Each pill is a rounded rectangle with bold text and no icon. When the top
-- bar has no room for the row (a narrow phone), it sits just under the bar instead.
local TRAVEL_GAP = 8
local TOPBAR_SETTINGS_RESERVE = 118 -- Settings gear + People toggle beside Roblox's topbar
local function travelPillSize(count: number, compact: boolean, screenX: number, inBar: boolean): (number, number)
	local w, h = HudLayoutMath.TravelPillSize(compact, inBar, screenX, count, TRAVEL_GAP)
	if inBar and UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		local room = GuiService.TopbarInset.Width - TOPBAR_SETTINGS_RESERVE - 16 - (count - 1) * TRAVEL_GAP
		return math.clamp(math.floor(room / count), 64, w), 44
	end
	return w, h
end
local function travelFitsTopbar(count: number, compact: boolean, screenX: number): boolean
	local bar = GuiService.TopbarInset
	local pillW, pillH = travelPillSize(count, compact, screenX, true)
	local rowW = count * pillW + (count - 1) * TRAVEL_GAP
	return bar.Height >= pillH and (bar.Width - TOPBAR_SETTINGS_RESERVE) >= rowW + 16
end
local function travelRow(buttons: { any }, compact: boolean, screenX: number, below: number, pendingDest: string?, currentLocation: string?)
	local inBar = travelFitsTopbar(#buttons, compact, screenX)
	local pillW, pillH = travelPillSize(#buttons, compact, screenX, inBar)
	local width = #buttons * pillW + (#buttons - 1) * TRAVEL_GAP
	local bar = GuiService.TopbarInset
	local centerX = if inBar then math.clamp(screenX / 2, bar.Min.X + TOPBAR_SETTINGS_RESERVE + width / 2 + 8, bar.Max.X - width / 2 - 8) else screenX / 2
	local top = if inBar then bar.Min.Y + math.floor((bar.Height - pillH) / 2) else bar.Max.Y + below
	local children: { [string]: any } = {
		Layout = e("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, TRAVEL_GAP),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}
	for i, b in buttons do
		local accent: Color3 = b.Accent
		local isPending = pendingDest ~= nil and (pendingDest == b.Destination or (pendingDest == "TowerGate" and b.Destination == "Tower"))
		local isHere = currentLocation ~= nil and currentLocation == b.Destination
		children["B" .. i] = e("TextButton", {
			Name = b.ButtonName, -- preserved for OnboardingGuide ("IslandRailButton", "HubRailButton", "TowerRailButton")
			LayoutOrder = i,
			Size = UDim2.fromOffset(pillW, pillH),
			BackgroundColor3 = accent,
			BackgroundTransparency = if isPending then 0.25 else 0,
			AutoButtonColor = not isPending,
			Text = "",
			[React.Event.Activated] = b.OnActivated,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
			Shade = e("UIGradient", {
				Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 176, 176)),
				Rotation = 90,
			}),
			Edge = e("UIStroke", {
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				Color = if isPending or isHere then Color3.fromRGB(255, 232, 160) else Color3.fromRGB(6, 10, 16),
				Thickness = if isPending or isHere then 2.5 else 2,
			}),
			Pin = if isHere and not isPending then e("Frame", {
				Name = "LocationPin",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -2),
				Size = UDim2.fromOffset(18, 3),
				BackgroundColor3 = Color3.fromRGB(255, 238, 176),
				BorderSizePixel = 0,
				ZIndex = 5,
			}, { Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }) }) else nil,
			Label = Components.HeavyLabel({
				Size = UDim2.new(1, -10, 1, -8),
				Position = UDim2.fromOffset(5, 3),
				Text = if isPending then "..." else string.upper(b.Label),
				Gold = false,
				Outline = 2,
				MaxSize = if compact then 14 else 16,
			}),
		})
	end
	return ReactRoblox.createPortal(e("ScreenGui", {
		Name = "TravelRowGui",
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		DisplayOrder = 1,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, {
		TravelRow = e("Frame", {
			Name = "TravelRow",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromOffset(centerX, top),
			Size = UDim2.fromOffset(width, pillH),
			BackgroundTransparency = 1,
		}, children),
	}), LocalPlayer:WaitForChild("PlayerGui"))
end

local currentFacilityOpen: string? = nil
local currentIndexOpen = false
local currentShopOpen = false
local currentRewardsOpen = false
local currentPassOpen = false
local currentBackpackOpen = false

local function HudApp(props: { Root: GuiObject, Overlay: GuiObject? })
	local _, setRevision = React.useState(0)
	local _, setTick = React.useState(0)
	local screen, setScreen = React.useState(props.Root.AbsoluteSize)
	local preferredInput, setPreferredInput = React.useState(UserInputService.PreferredInput)
	local touch = preferredInput == Enum.PreferredInput.Touch
	local touchGoalOpen, setTouchGoalOpen = React.useState(false)
	local pendingDest, setPendingDest = React.useState(pendingTeleportDest)
	-- Re-render when any window opens or closes (the HUD currency bar follows the top window).
	local _, setWindowTick = React.useState(0)
	React.useEffect(function()
		local conn = WindowManager.Changed:Connect(function() setWindowTick(function(n: number) return n + 1 end) end)
		local inputConn = UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			setPreferredInput(UserInputService.PreferredInput)
		end)
		local travelConn = pendingTeleportChanged.Event:Connect(function()
			setPendingDest(pendingTeleportDest)
		end)
		return function()
			conn:Disconnect()
			inputConn:Disconnect()
			travelConn:Disconnect()
		end
	end, {})
	local indexOpen, setIndexOpen = React.useState(false)
	local indexInitialMode, setIndexInitialMode = React.useState("HEROES" :: "HEROES" | "ARTIFACTS" | "RELICS")
	local facilityOpen, setFacilityOpen = React.useState(nil :: string?)
	local shopOpen, setShopOpen = React.useState(false)
	local rewardsOpen, setRewardsOpen = React.useState(false)
	local passOpen, setPassOpen = React.useState(false)
	local backpackOpen, setBackpackOpen = React.useState(false)
	local backpackInitialTab, setBackpackInitialTab = React.useState(nil :: ("Artifacts" | "Heroes" | "Materials" | "Potions")?)
	local backpackButton = React.useRef(nil :: GuiButton?)
	local closeBackpack = React.useCallback(function()
		if not currentBackpackOpen and not backpackOpen then return end
		currentBackpackOpen = false
		setBackpackOpen(false)
		call("SetModalFocusMode", false)
	end, { backpackOpen })
	local returnBackpackFocus = React.useCallback(function()
		local button = backpackButton.current
		if button and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = button
		end
	end, {})
	local knownTemplates = React.useRef(nil :: { [string]: boolean }?)
	local newHeroes, setNewHeroes = React.useState(0)
	-- Squad drawer: the player's choice (kept in Store), plus a danger auto-expand that collapses
	-- 4 s after the danger clears. `layoutOpen` trails a collapse until the slide finishes, so the
	-- Left Rail never grows into the drawer mid-tween.
	local userOpen, setUserOpen = React.useState(Store.DrawerExpanded)
	local autoOpen, setAutoOpen = React.useState(false)
	local suppressAuto, setSuppressAuto = React.useState(false)
	local layoutOpen, setLayoutOpen = React.useState(Store.DrawerExpanded)
	local toggleRef = React.useRef(nil :: (() -> ())?)
	-- Re-render when Roblox's top bar changes (the layout reads GuiService.TopbarInset live).
	React.useEffect(function()
		local conn = GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(function() setTick(os.clock()) end)
		return function() conn:Disconnect() end
	end, {})

	React.useEffect(function()
		local conns = {
			Store.Changed:Connect(function(rev) setRevision(rev) end),
			Whistles.Changed:Connect(function() setTick(os.clock()) end),
			props.Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() setScreen(props.Root.AbsoluteSize) end),
		}
		-- Adaptive tick: 5 Hz while combat, whistles, duels, raids or coma countdowns are active;
		-- 1 Hz when calm in the Hub to eliminate idle HUD tree churn.
		local alive = true
		task.spawn(function()
			while alive do
				local active = Whistles.OnFloor()
					or Whistles.InDuel()
					or Whistles.Remaining("Overdrive") > 0
					or Whistles.Remaining("Recall") > 0
					or Store.SquadAssignment ~= nil
					or Store.ViewingSquad
				if not active and Store.Profile and Store.Profile.Heroes then
					local nowSec = os.time()
					for _, hero in pairs(Store.Profile.Heroes) do
						if (hero.ComaUntilTimestamp or 0) > nowSec then
							active = true
							break
						end
					end
				end
				task.wait(if active then 0.2 else 1.0)
				if alive and not Store.ModalFocus then
					setTick(os.clock())
				end
			end
		end)
		return function()
			alive = false
			for _, c in conns do c:Disconnect() end
		end
	end, {})

	React.useEffect(function()
		_G.OpenBackpack = function(initialTab: string?)
			currentFacilityOpen = nil
			currentShopOpen = false
			currentRewardsOpen = false
			currentPassOpen = false
			currentIndexOpen = false
			currentBackpackOpen = true
			call("OpenMasterModal", "BACKPACK")
			setFacilityOpen(nil)
			setShopOpen(false)
			setRewardsOpen(false)
			setPassOpen(false)
			setIndexOpen(false)
			if initialTab == "Artifacts" or initialTab == "Heroes" or initialTab == "Materials" or initialTab == "Potions" then
				setBackpackInitialTab(initialTab :: any)
			else
				setBackpackInitialTab(nil)
			end
			setBackpackOpen(true)
			call("SetModalFocusMode", true)
		end
		_G.IsBackpackOpen = function() return currentBackpackOpen end
		_G.CloseBackpack = closeBackpack
		return function()
			_G.OpenBackpack = nil
			_G.IsBackpackOpen = nil
			_G.CloseBackpack = nil
		end
	end, { backpackOpen, closeBackpack })

	React.useEffect(function()
		_G.OpenHeroIndex = function(mode: string?)
			currentFacilityOpen = nil
			currentShopOpen = false
			currentRewardsOpen = false
			currentPassOpen = false
			currentIndexOpen = true
			call("OpenMasterModal", "INDEX")
			if mode == "ARTIFACTS" or mode == "HEROES" or mode == "RELICS" then
				setIndexInitialMode(mode :: any)
			end
			setFacilityOpen(nil)
			setShopOpen(false)
			setRewardsOpen(false)
			setPassOpen(false)
			setIndexOpen(true)
			setNewHeroes(0)
			call("SetModalFocusMode", true)
		end
		_G.OpenArtifactIndex = function()
			currentFacilityOpen = nil
			currentShopOpen = false
			currentRewardsOpen = false
			currentPassOpen = false
			currentIndexOpen = true
			call("OpenMasterModal", "INDEX")
			setIndexInitialMode("ARTIFACTS")
			setFacilityOpen(nil)
			setShopOpen(false)
			setRewardsOpen(false)
			setPassOpen(false)
			setIndexOpen(true)
			call("SetModalFocusMode", true)
		end
		_G.IsHeroIndexOpen = function() return currentIndexOpen or currentShopOpen or currentRewardsOpen or currentPassOpen end
		_G.IsFacilityPanelOpen = function(): boolean
			return currentFacilityOpen ~= nil
		end
		_G.CloseFacilityPanel = function()
			if currentFacilityOpen == nil and facilityOpen == nil then return end
			currentFacilityOpen = nil
			setFacilityOpen(nil)
			call("SetModalFocusMode", false)
		end
		_G.CloseHeroIndex = function()
			if not currentIndexOpen and not currentShopOpen and not currentRewardsOpen and not currentPassOpen
				and not indexOpen and not shopOpen and not rewardsOpen and not passOpen then return end
			currentIndexOpen = false
			currentShopOpen = false
			currentRewardsOpen = false
			currentPassOpen = false
			setIndexOpen(false)
			setShopOpen(false)
			setRewardsOpen(false)
			setPassOpen(false)
			call("SetModalFocusMode", false)
		end
		-- Robux Store (Phase 5): the Shop button on the Right Rail.
		_G.OpenRobuxShop = function()
			currentFacilityOpen = nil
			currentIndexOpen = false
			currentShopOpen = true
			currentRewardsOpen = false
			currentPassOpen = false
			call("OpenMasterModal", "SHOP")
			setIndexOpen(false)
			setFacilityOpen(nil)
			setRewardsOpen(false)
			setPassOpen(false)
			setShopOpen(true)
			call("SetModalFocusMode", true)
		end
		-- Rewards (GDD §4.8): shares the Index / Store panel slot.
		_G.OpenRewards = function()
			currentFacilityOpen = nil
			currentIndexOpen = false
			currentShopOpen = false
			currentRewardsOpen = true
			currentPassOpen = false
			call("OpenMasterModal", "SHOP")
			setIndexOpen(false)
			setFacilityOpen(nil)
			setShopOpen(false)
			setPassOpen(false)
			setRewardsOpen(true)
			call("SetModalFocusMode", true)
		end
		-- Battle Pass (GDD §4.9): shares the Index / Store / Rewards panel slot.
		_G.OpenBattlePass = function()
			currentFacilityOpen = nil
			currentIndexOpen = false
			currentShopOpen = false
			currentRewardsOpen = false
			currentPassOpen = true
			call("OpenMasterModal", "SHOP")
			setIndexOpen(false)
			setFacilityOpen(nil)
			setShopOpen(false)
			setRewardsOpen(false)
			setPassOpen(true)
			call("SetModalFocusMode", true)
		end
		_G.OpenFacilityPanel = function(facility: string): boolean
			if not PANEL_FACILITIES[facility] then return false end
			currentFacilityOpen = facility
			currentIndexOpen = false
			currentShopOpen = false
			currentRewardsOpen = false
			currentPassOpen = false
			call("OpenMasterModal", "FACILITY")
			setIndexOpen(false)
			setShopOpen(false)
			setRewardsOpen(false)
			setPassOpen(false)
			setFacilityOpen(facility)
			call("SetModalFocusMode", true)
			return true
		end
	end, { indexOpen, facilityOpen, shopOpen, rewardsOpen, passOpen })

	local raid = RaidHud.useRaid() -- raid arena state: swaps the Right Rail for the damage leaderboard
	local profile = Store.Profile
	local unlocks = profile and profile.Unlocks or {}

	-- Index badge: hero templates first owned since the session started and not yet viewed.
	React.useEffect(function()
		if not profile then return end
		local seen = {}
		for _, hero in pairs(profile.Heroes or {}) do seen[hero.TemplateId] = true end
		if not knownTemplates.current then
			knownTemplates.current = seen
			return
		end
		local fresh = 0
		for id in seen do
			if not knownTemplates.current[id] then
				knownTemplates.current[id] = true
				fresh += 1
			end
		end
		if fresh > 0 and not indexOpen then setNewHeroes(newHeroes + fresh) end
	end, { Store.Revision })

	local goal = Store.Goal
	local rows, lockedText = buildRows(profile)
	local emptySlots = 0
	for _, r in rows do if not r.Hero then emptySlots += 1 end end
	local lockedRange = if lockedText then string.format("%d–%d", #rows + 1, TreeConfig.MaxSquadSlots) else nil

	-- Danger (a hero Down, or a squad alert) opens the drawer; phones stay collapsed unless tapped.
	local phone = touch or screen.X < 700
	local danger = squadAlertShowing()
	for _, r in rows do if r.State == "Down" then danger = true end end
	local drawerOpen = userOpen or (autoOpen and not phone)
	local raidChip = RaidHud.ChipVisible(raid.Phase, raid.InRaid)
	local goalCompact = touch or HudLayoutMath.IsCompact(screen.X, screen.Y)
	local header = HudLayoutMath.TouchHeader(screen.X, screen.Y)
	local goalCollapsed = if touch then not touchGoalOpen else Store.GoalCollapsed
	local goalWidth, goalHeight = Components.GoalCardSize(goal, Store.GuideV2, goalCompact, screen.X, goalCollapsed)
	if touch and goal then
		goalWidth = header.GoalWidth
		if goalCollapsed then goalHeight = 44 end
	end
	local layout = HudLayoutMath.Solve({
		ScreenX = screen.X,
		ScreenY = screen.Y,
		Edge = L.Edge,
		TopZone = L.TopZone,
		GoalHeight = goalHeight,
		ZoneGap = L.ZoneGap,
		StackGap = L.StackGap,
		OpenSlots = math.max(1, #rows),
		HasLocked = lockedText ~= nil,
		DrawerExpanded = drawerOpen or layoutOpen,
		HasRaidChip = raidChip,
		RaidChipHeight = RaidHud.ChipHeight,
		Touch = touch,
	})
	local compact = touch or layout.Compact
	local tileWidth = layout.TileWidth
	local cardHeight = layout.CardHeight
	React.useEffect(function()
		if danger then
			if not suppressAuto then setAutoOpen(true) end
			return nil
		end
		setSuppressAuto(false)
		local alive = true
		task.delay(4, function() if alive then setAutoOpen(false) end end)
		return function() alive = false end
	end, { danger })
	React.useEffect(function()
		if drawerOpen then
			setLayoutOpen(true)
			return nil
		end
		local alive = true
		task.delay(Components.DrawerTween, function() if alive then setLayoutOpen(false) end end)
		return function() alive = false end
	end, { drawerOpen })
	toggleRef.current = function()
		if drawerOpen then
			-- Closing during danger keeps it closed until that danger clears.
			setUserOpen(false)
			setAutoOpen(false)
			if danger then setSuppressAuto(true) end
			Store.DrawerExpanded = false
		else
			setUserOpen(true)
			Store.DrawerExpanded = true
		end
	end
	-- C / gamepad Y toggle the drawer. They pass through while a modal is open, and Y also passes
	-- while a ProximityPrompt (which uses Y on gamepads) is on screen.
	React.useEffect(function()
		local prompts: { [ProximityPrompt]: boolean } = {}
		local conns = {
			ProximityPromptService.PromptShown:Connect(function(prompt) prompts[prompt] = true end),
			ProximityPromptService.PromptHidden:Connect(function(prompt) prompts[prompt] = nil end),
		}
		ContextActionService:BindAction("HudSquadDrawer", function(_, state, input)
			if state ~= Enum.UserInputState.Begin then return Enum.ContextActionResult.Pass end
			local modal = _G.IsAnyMasterModalOpen and _G.IsAnyMasterModalOpen()
			if modal or (input.KeyCode == Enum.KeyCode.ButtonY and next(prompts) ~= nil) then return Enum.ContextActionResult.Pass end
			if toggleRef.current then toggleRef.current() end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.C, Enum.KeyCode.ButtonY)
		return function()
			ContextActionService:UnbindAction("HudSquadDrawer")
			for _, c in conns do c:Disconnect() end
		end
	end, {})

	local openSquad = function() call("OpenMasterModal", "SQUAD") end
	local passState = BattlePassRules.Read(profile)
	local passClaimable = if passState then BattlePassRules.ClaimableCount(passState) + BattlePassRules.QuestClaimableCount(passState) else 0
	-- Left Rail: the Master's own things (squad, bag, collection, fortress).
	local leftButtons = {
		{
			Name = "SquadRailButton",
			Icon = "Squad",
			Label = "Squad",
			Accent = Color3.fromRGB(56, 189, 248), -- #38BDF8 Azure
			-- "!" while a slot is open and a hero is free to fill it.
			Badge = if emptySlots > 0 and benchedHeroes(profile) > 0 then "!" else nil,
			OnActivated = openSquad,
		},
		{
			Icon = "Backpack",
			Label = "Backpack",
			-- "!" when artifacts or heroes are at 90% of capacity (summons and drops start failing when full).
			Badge = if backpackNearlyFull(profile) then "!" else nil,
			Accent = Color3.fromRGB(243, 199, 119),
			ButtonRef = backpackButton,
			OnActivated = function()
				if _G.OpenBackpack then
					_G.OpenBackpack()
				else
					currentBackpackOpen = true
					call("OpenMasterModal", "BACKPACK")
					setBackpackOpen(true)
					call("SetModalFocusMode", true)
				end
			end,
		},
		{
			Icon = "Index",
			Label = "Index",
			Accent = Color3.fromRGB(251, 191, 36), -- #FBBF24 Amber / Gold
			Badge = newHeroes,
			BadgeTone = "Info",
			OnActivated = function()
				if _G.OpenHeroIndex then
					_G.OpenHeroIndex()
				end
			end,
		},
		{
			Icon = "Fortress",
			Label = "Upgrades",
			Accent = Color3.fromRGB(56, 189, 248), -- #38BDF8 Ice Cyan
			Badge = buildableNodes(profile),
			BadgeTone = "Info",
			OnActivated = function()
				call("OpenFacilityHUD", "FortressTree")
			end,
		},
	}

	local overdriveBlocked = Whistles.Blocked("Overdrive")
	local recallBlocked = Whistles.Blocked("Recall")
	local preferredName = preferredInput.Name
	local overdriveHint = HudLayoutMath.ResolveKeyHint(preferredName, "Q", "LB")
	local recallHint = HudLayoutMath.ResolveKeyHint(preferredName, "E", "RB")
	local showWhistles = Whistles.OnFloor() or Whistles.InDuel()
	-- Right Rail: calm Store/Pass/Rewards in Home/Hub; combat whistles appear only on Tower floors or duels.
	local rightButtons: { any } = {
		{
			Icon = "Shop",
			Label = "Store",
			Accent = Color3.fromRGB(250, 204, 21), -- #FACC15 Gold
			Wiggle = false,
			OnActivated = function()
				if _G.OpenRobuxShop then
					_G.OpenRobuxShop()
				end
			end,
		},
		{
			Name = "PassRailButton",
			Icon = "Pass",
			Label = "Pass",
			Accent = Color3.fromRGB(244, 63, 94), -- #F43F5E Crimson Alert
			-- Battle Pass rewards ready to claim.
			Badge = passClaimable,
			OnActivated = function()
				if _G.OpenBattlePass then
					_G.OpenBattlePass()
				end
			end,
		},
		{
			Name = "RewardsRailButton",
			Icon = "Gems",
			Label = "Rewards",
			Accent = Color3.fromRGB(74, 222, 128), -- #4ADE80 Green
			-- Daily, weekly and playtime rewards ready to claim.
			Badge = RewardsStore.Claimable(),
			OnActivated = function()
				if _G.OpenRewards then
					_G.OpenRewards()
				end
			end,
		},
	}
	if showWhistles then
		table.insert(rightButtons, {
			Icon = "Overdrive",
			Label = "Overdrive",
			Accent = Color3.fromRGB(245, 158, 11),
			KeyHint = overdriveHint,
			Cooldown = Whistles.Remaining("Overdrive"),
			CooldownTotal = Whistles.CooldownOf("Overdrive"),
			Disabled = overdriveBlocked ~= nil,
			DisabledReason = overdriveBlocked,
			OnActivated = function()
				Whistles.Fire("Overdrive")
			end,
		})
		table.insert(rightButtons, {
			Icon = "Recall",
			Label = "Recall",
			Accent = Color3.fromRGB(34, 211, 238),
			KeyHint = recallHint,
			Cooldown = Whistles.Remaining("Recall"),
			CooldownTotal = Whistles.CooldownOf("Recall"),
			Disabled = recallBlocked ~= nil,
			DisabledReason = recallBlocked,
			OnActivated = function()
				Whistles.Fire("Recall")
			end,
		})
	end
	-- Travel row (top centre): Home, Hub and Tower Gate (keeps legacy ButtonName for OnboardingGuide).
	local travelButtons = {
		{
			Label = "Home",
			ButtonName = "IslandRailButton",
			Destination = "Island",
			Accent = Color3.fromRGB(52, 211, 153), -- #34D399 Emerald
			OnActivated = function()
				requestTeleport("Island")
			end,
		},
		{
			Label = "Hub",
			ButtonName = "HubRailButton",
			Destination = "Hub",
			Accent = Color3.fromRGB(245, 158, 11), -- #F59E0B Royal Amber
			OnActivated = function()
				requestTeleport("Hub")
			end,
		},
		{
			Label = "Tower Gate",
			ButtonName = "TowerRailButton",
			Destination = "Tower",
			Accent = Color3.fromRGB(239, 68, 68), -- #EF4444 Crimson
			OnActivated = function()
				requestTeleport("Tower")
			end,
		},
	}

	local currentLocation: string? = nil
	do
		local char = LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local plotIdx = profile and profile.PlotIndex
			local plotCentre = if type(plotIdx) == "number" and HubLayout.PlotSlots[plotIdx] then HubLayout.PlotCentre(plotIdx) else nil
			currentLocation = BillboardBudgetRules.ClassifyHubLocation(
				root.Position.X,
				root.Position.Z,
				Store.PlayerFloorId,
				if plotCentre then plotCentre.X else nil,
				if plotCentre then plotCentre.Z else nil,
				(HubLayout.TowerClearRadius or 420) + 20,
				HubLayout.CausewayParkZ() + 10
			)
		end
	end

	-- Single layout owner (HudLayoutMath): guarantees non-overlapping bottom/side zones on all screens.
	local floorBanner = isFloorBossBannerVisible()
	local travelBelow = if floorBanner and (not touch or header.Stacked) then 96 else 8
	local travelShown = not (_G.IsDuelActive and _G.IsDuelActive())
	local travelInBar = travelFitsTopbar(#travelButtons, compact, screen.X)
	local _, travelPillH = HudLayoutMath.TravelPillSize(compact, travelInBar, screen.X, #travelButtons, TRAVEL_GAP)
	local topSafeClear = if travelShown and not travelInBar then travelBelow + travelPillH + 8 else L.Edge
	local leftTop = math.max(layout.LeftTop, topSafeClear)
	local leftBottom = layout.LeftBottom
	local goalTop = math.max(layout.GoalTop, topSafeClear)
	local touchTop = if floorBanner and header.Stacked then math.max(80, topSafeClear) else topSafeClear
	if touch then
		goalTop = if header.Stacked then touchTop + 58 else touchTop + 4
	end
	local rightTop = goalTop + (if goalHeight > 0 then goalHeight + layout.GoalGap else 0)
	local rightBottom = layout.RightBottom
	Store.DrawerRight = layout.Rects.Drawer.X + layout.Rects.Drawer.W + (if layout.AssignMode == "BesideDrawer" then 8 + layout.AssignWidth else 0)
	Store.DrawerTop = layout.CurrencyBottom + layout.CurrencyHeight
	local leftSize = railSize(#leftButtons, leftBottom - leftTop)
	local viewSquadTop = if travelShown and not travelInBar then travelBelow + travelPillH + 10 else travelBelow + 6
	if touch then
		viewSquadTop = if header.Stacked then goalTop + goalHeight + 8 elseif floorBanner then header.BannerTop + 68 else touchTop + 60
	end
	local rightSize = railSize(#rightButtons, rightBottom - rightTop)

	local breakdown = {}
	for uuid, power in pairs(profile and profile.SquadPowerByHero or {}) do
		local hero = profile.Heroes and profile.Heroes[uuid]
		table.insert(breakdown, { Name = hero and hero.DisplayName or "Hero", Power = power })
	end
	table.sort(breakdown, function(a, b) return a.Power > b.Power end)

	local hasSquadHeroes = false
	for _, r in rows do
		if r.Hero then hasSquadHeroes = true break end
	end

	local modalFocus = Store.ModalFocus
	local desktopHud = not modalFocus and not touch
	local function openPotions()
		if _G.OpenBackpack then _G.OpenBackpack("Potions") end
	end

	return e("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, {
		Touch = if touch and not modalFocus then e(TouchHud, {
			Screen = screen, Top = touchTop, Stacked = header.Stacked,
			CurrencyInMenu = header.SmallWide or (floorBanner and not header.Stacked),
			Left = leftButtons, Right = rightButtons, Profile = profile,
			Rows = rows, LockedText = lockedText, LockedRange = lockedRange, Breakdown = breakdown,
			RaidChip = raidChip, InRaid = raid.InRaid, OnPotions = openPotions,
			Assign = {
				Name = "AssignSquadButton", Icon = "Tower",
				Label = if Store.SquadAssignment then `F{Store.SquadAssignment}` else "Send",
				Accent = Color3.fromRGB(56, 189, 248),
				OnActivated = function() call("OpenTowerSelector", "ASSIGN") end,
			},
		}) else nil,
		Goal = if not modalFocus then e(Components.NextGoalCard, {
			Goal = goal, Top = goalTop, GuideAction = if Store.GuideV2 then Store.GuideAction else nil, GuideVisible = Store.GuideVisible,
			Compact = goalCompact, Width = goalWidth, Height = goalHeight, Collapsed = goalCollapsed,
			OnToggle = function()
				if touch then setTouchGoalOpen(not touchGoalOpen) else Store.SetGoalCollapsed(not Store.GoalCollapsed) end
			end,
		}) else nil,
		Travel = if not modalFocus and travelShown then travelRow(travelButtons, compact, screen.X, travelBelow, pendingDest, currentLocation) else nil,
		LeftRail = if desktopHud then rail("LeftRail", "Left", leftTop, leftBottom, leftSize, leftBottom - leftTop, leftButtons, screen.Y) else nil,
		RightRail = if not desktopHud then nil
			elseif raid.InRaid then e(RaidHud.Leaderboard, { Top = rightTop, Bottom = rightBottom, Compact = compact })
			else rail("RightRail", "Right", rightTop, rightBottom, rightSize, rightBottom - rightTop, rightButtons, screen.Y),
		-- Raid: Leave sits bottom centre, just above the Squad Status card (it tracks the drawer's slide).
		RaidLeave = if not modalFocus and raid.InRaid then e(RaidHud.LeaveButton, {
			Bottom = if touch then screen.Y - viewSquadTop - RaidHud.LeaveSize.Y else L.Edge + layout.DrawerHeight + 12,
		}) else nil,
		RaidChip = if desktopHud and raidChip then e(RaidHud.HubChip, {
			Bottom = layout.RaidChipBottom,
			Compact = compact,
			Width = layout.EventWidth,
		}) else nil,
		Status = if desktopHud and profile then e(Components.SquadDrawer, {
			Rows = rows, LockedText = lockedText, LockedRange = lockedRange, Compact = compact, TileWidth = tileWidth,
			CardWidth = layout.CardWidth, CardHeight = cardHeight,
			StripSlotSize = layout.StripSlotSize, StripGap = layout.StripGap, CollapsedWidth = layout.DrawerCollapsedWidth,
			CurrencyWidth = layout.CurrencyWidth,
			Expanded = drawerOpen,
			SquadAssignment = Store.SquadAssignment,
			AssignMode = layout.AssignMode,
			OnAssignSquad = function() call("OpenTowerSelector", "ASSIGN") end,
			OnToggle = function() if toggleRef.current then toggleRef.current() end end,
			OnRow = openSquad,
			OnLocked = function() call("OpenFacilityHUD", "FortressTree") end,
			Above = e(Components.CurrencyBar, {
				Gold = profile.Currencies and profile.Currencies.Gold or 0,
				Gems = profile.Currencies and profile.Currencies.Gems or 0,
				Position = UDim2.fromScale(0, 1),
				Width = layout.CurrencyWidth,
				ChipWidth = layout.CurrencyChipWidth,
			}),
		}) else nil,
		DockedAssign = if desktopHud and profile and layout.AssignMode == "RightDock" then e(Components.RailButton, {
			Name = "AssignSquadButton",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -L.Edge, 1, -L.Edge + 2),
			Icon = "Squad",
			Label = if Store.SquadAssignment then `Fighting · F{Store.SquadAssignment}` else "Send Squad",
			Accent = Color3.fromRGB(56, 189, 248),
			Order = 1,
			Size = layout.AssignButtonSize,
			OnActivated = function() call("OpenTowerSelector", "ASSIGN") end,
		}) else nil,
		-- The sent squad's bar and sheet (SquadBar, GDD §4.6). Hidden under windows, in duels and with no squad sent.
		ViewSquad = if not modalFocus and not (touch and raid.InRaid) and hasSquadHeroes and Store.SquadAssignment ~= nil and not (_G.IsDuelActive and _G.IsDuelActive()) then e(SquadBar.Bar, {
			SquadAssignment = Store.SquadAssignment,
			Ledger = Store.SquadLedger,
			LedgerReceivedAt = Store.SquadLedgerReceivedAt,
			PlayerFloorId = Store.PlayerFloorId,
			ViewingSquad = Store.ViewingSquad,
			Compact = compact,
			PreferredInput = preferredInput,
			SatchelCapacity = RelicSatchel.Capacity(profile and profile.FortressTree),
			Top = viewSquadTop,
			SheetBottom = if touch then math.min(screen.Y - 12, viewSquadTop + 300) else layout.Rects.Drawer.Y - 8,
			SheetWidth = math.min(if touch then 320 else SquadBar.SHEET_WIDTH, screen.X - 24),
			OnToggleView = function() call("ToggleViewSquad") end,
			OnVisit = function() call("TowerVisitSquad") end,
			OnRecall = function() call("TowerRecallSquad") end,
		}) else nil,
		TowerEvent = if desktopHud then e(TowerEventHud.Badge, {
			Compact = compact,
			Bottom = layout.EventBottom,
			Width = layout.EventWidth,
			Height = layout.EventHeight,
		}) else nil,
		-- Running potion boosts (GDD §4.9): compact cards beside the currency bar (or above it on narrow screens).
		Boosts = if desktopHud and profile then e(BoostStrip.Strip, {
			Left = layout.BoostLeft,
			Bottom = layout.BoostBottom,
			MaxWidth = layout.BoostMaxWidth,
			Profile = profile,
			OnActivated = openPotions,
		}) else nil,
		Power = if desktopHud and profile then e(Components.SquadPowerBadge, {
			Power = profile.SquadPower or 0,
			Breakdown = breakdown,
			Compact = compact,
			Width = layout.PowerWidth,
			Height = layout.PowerHeight,
			Bottom = layout.PowerBottom,
			TooltipMaxWidth = layout.Rects.Power.X - L.Edge - 8,
		}) else nil,
		-- Screens and the Pit tabs render above the building screens; the zones above stay behind them.
		Overlay = ReactRoblox.createPortal({
		-- Over an open window, only when that window has no currency display of its own (Forge, Store,
		-- Index and the Pit draw theirs or spend nothing): the HUD bar used to overlap their corners.
		FocusCurrency = if modalFocus and profile and WindowManager.WantsHudCurrency() then e("Frame", {
			Name = "ModalFocusCurrencyWrapper",
			Position = UDim2.new(0, L.Edge, 1, -L.Edge),
			AnchorPoint = Vector2.new(0, 1),
			Size = UDim2.fromOffset(Components.CurrencyBarWidth, Components.CurrencyBarHeight),
			BackgroundTransparency = 1,
			ZIndex = 50,
		}, {
			Bar = e(Components.CurrencyBar, {
				Gold = profile.Currencies and profile.Currencies.Gold or 0,
				Gems = profile.Currencies and profile.Currencies.Gems or 0,
				Position = UDim2.fromScale(0, 1),
				Width = Components.CurrencyBarWidth,
			}),
		}) else nil,
		-- Close buttons go through WindowManager, which shrinks the panel out and then calls the
		-- _G.Close* function that clears the state (the same path Backspace takes).
		Facility = if facilityOpen then e(FacilityPanel, { Facility = facilityOpen, Profile = profile, Screen = screen,
			OnClose = function() WindowManager.Close("FacilityPanel") end,
		}) else nil,
		Shop = if shopOpen then e(ShopPanel, { Profile = profile, Width = screen.X, OnClose = function() WindowManager.Close("Index") end }) else nil,
		Rewards = if rewardsOpen then e(RewardsPanel, { Width = screen.X, OnClose = function() WindowManager.Close("Index") end }) else nil,
		BattlePass = if passOpen then e(BattlePassPanel, { Profile = profile, Width = screen.X, Height = screen.Y, OnClose = function() WindowManager.Close("Index") end }) else nil,
		TowerEventPopup = e(TowerEventHud.Popup, { Blocked = facilityOpen ~= nil or shopOpen or rewardsOpen or passOpen or indexOpen or modalFocus }),
		RaidResults = e(RaidHud.ResultsCard, { Blocked = facilityOpen ~= nil or shopOpen or rewardsOpen or passOpen or indexOpen or modalFocus }),
		Index = if indexOpen then e(HeroIndex, { Profile = profile, Width = screen.X, InitialMode = indexInitialMode, OnClose = function() WindowManager.Close("Index") end }) else nil,
		Backpack = if backpackOpen then e(BackpackPanel, {
			Width = screen.X, Height = screen.Y, InitialTab = backpackInitialTab,
			OnClose = function()
				if WindowManager.IsOpen("Backpack") then
					WindowManager.Close("Backpack")
				else
					closeBackpack()
				end
			end,
			ReturnFocus = returnBackpackFocus,
		}) else nil,
		}, props.Overlay or props.Root),
	})
end

return HudApp
