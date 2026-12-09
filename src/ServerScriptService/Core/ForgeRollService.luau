--!strict
-- ServerScriptService/Core/ForgeRollService.luau
-- Server-authoritative Open Forge pedestal rolling, relic-scaled Gold purchases, world prompt/click
-- wiring, and the permanent Robux Auto-Roll GamePass loop. The Forge Lever (front of the terrace) is
-- the free manual reroll; the Master Anvil opens the Auto-Roll panel on the client
-- (ForgeAutoRollController) and strikes on every Auto-Roll.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local StatBalance = require(Shared:WaitForChild("Config"):WaitForChild("StatBalance"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local FortressTree = require(Shared:WaitForChild("Util"):WaitForChild("FortressTree"))
local ForgeRollRules = require(Shared:WaitForChild("Util"):WaitForChild("ForgeRollRules"))
local ForgeRevealRules = require(Shared:WaitForChild("Util"):WaitForChild("ForgeRevealRules"))
local TowerActionLock = require(Shared:WaitForChild("Util"):WaitForChild("TowerActionLock"))
local PlotBuildings = require(script.Parent:WaitForChild("PlotBuildings"))

export type Dependencies = {
	-- The Master's tower floor from server state (0 in the hub / on plots); the Forge is hub-only.
	TowerFloorOf: ((Player) -> number)?,
	GetProfile: (Player) -> any,
	SyncProfile: (Player, boolean?) -> (),
	SendToast: (Player, string, string?) -> (),
	CreateArtifact: (string, number?, number?) -> (string, any),
	IsUnlocked: (Player, string) -> boolean,
	StarterWeaponType: (Player) -> string?,
	ReportOnboarding: (Player, string) -> (),
	ProgressBattlePass: (Player, string, number) -> (),
	PostNews: (any) -> (),
	ArtifactRemotes: Folder,
}

local AUTO_ROLL_POLL_SECONDS = 0.15
local MAX_LEVER_DIST = 30
local MAX_AUTOROLL_FORGE_DIST = 55

local ForgeRollService = {}
local deps: Dependencies? = nil
local rollLockedUntil: { [Player]: number } = {}
local nextAutoRollAt: { [Player]: number } = {}
local autoRollActive: { [Player]: boolean } = {}
local lastPassRecheck: { [Player]: number } = {}
local boundForgeModels: { [Instance]: { RBXScriptConnection } } = {}

-- TowerActionLock for the Forge: refused on a tower floor (server state, never the client's attribute).
local function forgeTowerLock(d: Dependencies, player: Player): string?
	local floor = if d.TowerFloorOf then d.TowerFloorOf(player) else 0
	local ok, message = TowerActionLock.Check("FORGE", floor)
	return if ok then nil else message
end

-- Tier-aware roll schedule (ForgeRevealRules): better weapons roll longer, so each pedestal's Buy
-- prompt unlocks at its own end offset and the Anvil stays locked for the whole batch.
local function computeRollSchedule(state: any, pedestalCount: number, isAuto: boolean): ({ number }, { number }, number)
	local tiers = {}
	for idx = 1, math.clamp(pedestalCount, 1, ForgeRevealRules.MAX_SLOTS) do
		local templateId = state and state.Slots and state.Slots[tostring(idx)]
		local seed = if type(templateId) == "string" then ArtifactCatalog.Seeds[templateId] else nil
		tiers[idx] = if seed then (seed.RarityTier or 1) else 1
	end
	local durations = ForgeRevealRules.SlotDurations(tiers, isAuto)
	local _, ends, total = ForgeRevealRules.Schedule(durations, isAuto)
	return durations, ends, total
end

local function ensureRemote(folder: Folder, name: string): RemoteFunction
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local rf = Instance.new("RemoteFunction")
	rf.Name = name
	rf.Parent = folder
	return rf
end

local function getOwnedPlot(player: Player): Model?
	local pm = (_G :: any).PlotManager
	if not pm or not pm.GetPlayerPlotModel or not pm.IsPlayerPlotOwner then
		return nil
	end
	if not pm.IsPlayerPlotOwner(player) then
		return nil
	end
	return pm.GetPlayerPlotModel(player)
end

local function getForgeModel(plotModel: Instance?): Model?
	local buildings = plotModel and plotModel:FindFirstChild("PlotBuildings")
	local forge = buildings and buildings:FindFirstChild("Building_Blacksmith")
	return if forge and forge:IsA("Model") then forge else nil
end

local function ownsAutoRollPass(player: Player): boolean
	local pass = ShopConfig.Passes and ShopConfig.Passes.ForgeAutoRoll
	local attr = if pass then pass.Attribute else "OwnsForgeAutoRoll"
	if player:GetAttribute(attr) == true then
		return true
	end
	if pass and pass.GamePassId ~= 0 and os.clock() - (lastPassRecheck[player] or 0) >= 10 then
		lastPassRecheck[player] = os.clock()
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.GamePassId)
		if ok and owns == true and player.Parent == Players then
			player:SetAttribute(attr, true)
			return true
		end
	end
	return false
end

-- Auto-Roll session attributes the Anvil panel and the forge dock read:
--   ForgeAutoRollActive, ForgeAutoRollRolls (rolls this run), ForgeAutoRollBest (best tier seen this run),
--   ForgeAutoRollStartedAt (server time), ForgeAutoRollStop (why the last run ended: MATCH, LIMIT, AWAY,
--   MANUAL, LEVER, BOUGHT, PASS).
local function setAutoRollState(player: Player, enabled: boolean, stopReason: string?)
	local wasActive = autoRollActive[player] == true
	autoRollActive[player] = if enabled then true else nil
	if player.Parent ~= Players then
		return
	end
	if enabled and not wasActive then
		player:SetAttribute("ForgeAutoRollRolls", 0)
		player:SetAttribute("ForgeAutoRollBest", 0)
		player:SetAttribute("ForgeAutoRollStartedAt", Workspace:GetServerTimeNow())
		player:SetAttribute("ForgeAutoRollStop", "")
	elseif not enabled and (wasActive or stopReason == "MATCH") then
		player:SetAttribute("ForgeAutoRollStop", stopReason or "MANUAL")
	end
	player:SetAttribute("ForgeAutoRollActive", enabled)
end

local function getLeverPart(forge: Instance?): BasePart?
	local lever = forge and forge:FindFirstChild("LeverInteraction", true)
	return if lever and lever:IsA("BasePart") then lever else nil
end

local function isNearPart(player: Player, target: BasePart?, maxDist: number): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hrp and hrp:IsA("BasePart") and target) then
		return false
	end
	return (hrp.Position - target.Position).Magnitude <= maxDist
end

function ForgeRollService.ClearPlotPedestals(plotModel: Instance?)
	local forge = getForgeModel(plotModel)
	local pedestals = forge and forge:FindFirstChild("Pedestals")
	if not pedestals then
		return
	end
	for idx = 1, 6 do
		local ped = pedestals:FindFirstChild("Pedestal_" .. idx)
		if ped then
			ped:SetAttribute("Unlocked", idx == 1)
			ped:SetAttribute("TemplateId", "")
			ped:SetAttribute("Cost", 0)
			ped:SetAttribute("TargetMatched", false)
			local prompt = ped:FindFirstChild("BuyArtifactPrompt", true)
			if prompt and prompt:IsA("ProximityPrompt") then
				prompt.Enabled = false
			end
		end
	end
end

function ForgeRollService.SyncPlotPedestals(
	player: Player,
	plotModelOverride: Instance?,
	bumpRollSeq: boolean?,
	matchedLookup: { [number]: boolean }?,
	isAutoRoll: boolean?
)
	local d = deps
	if not d then
		return
	end
	local profile = d.GetProfile(player)
	local plotModel = plotModelOverride or getOwnedPlot(player)
	if not profile or not plotModel then
		return
	end

	-- Only auto-roll once on a brand-new uninitialized profile; bought pedestals stay empty until rerolled!
	ForgeRollRules.EnsureUnlockedPopulated(profile, nil, d.StarterWeaponType(player))
	local state = ForgeRollRules.EnsureState(profile)
	local pedestalCount = FortressTree.ForgePedestals(profile.FortressTree)

	local forge = getForgeModel(plotModel)
	if not forge then
		return
	end

	local pedestals = forge:FindFirstChild("Pedestals")
	if not pedestals then
		return
	end

	local batchSeq = tonumber(forge:GetAttribute("RollBatchSeq")) or 0
	local slotDurations, slotEnds, totalDur = computeRollSchedule(state, pedestalCount, isAutoRoll == true)
	if bumpRollSeq then
		batchSeq += 1
		-- Manual rolls pull the Forge Lever; Auto-Roll strikes the Master Anvil (client FX listen to these).
		local signal = if isAutoRoll then "AnvilStrikeSeq" else "LeverPullSeq"
		forge:SetAttribute(signal, (tonumber(forge:GetAttribute(signal)) or 0) + 1)
		forge:SetAttribute("RollSlotDuration", slotDurations[1] or 0.42)
		forge:SetAttribute("RollSlotSchedule", ForgeRevealRules.Encode(slotDurations))
		forge:SetAttribute("RollTotalDuration", totalDur)
		forge:SetAttribute("RollUnlockedCount", pedestalCount)
		forge:SetAttribute("RollAnimUntil", Workspace:GetServerTimeNow() + totalDur)
		-- Lock the Forge Lever until the sequential reveal animation completes
		local leverPrompt = forge:FindFirstChild("LeverRollPrompt", true)
		if leverPrompt and leverPrompt:IsA("ProximityPrompt") then
			leverPrompt.Enabled = false
			local thisBatch = batchSeq
			task.delay(totalDur, function()
				if forge.Parent and leverPrompt.Parent and (tonumber(forge:GetAttribute("RollBatchSeq")) or 0) == thisBatch then
					leverPrompt.Enabled = true
				end
			end)
		end
	end

	for idx = 1, 6 do
		local ped = pedestals:FindFirstChild("Pedestal_" .. idx)
		if not ped then
			continue
		end
		local unlocked = idx <= pedestalCount
		local templateId = if unlocked then (state.Slots[tostring(idx)] or "") else ""
		local seed = if templateId ~= "" then ArtifactCatalog.Seeds[templateId] else nil
		local cost = if seed then ArtifactCatalog.GetPedestalCost(seed) else 0
		local isMatch = matchedLookup ~= nil and matchedLookup[idx] == true

		if ped:GetAttribute("Unlocked") ~= unlocked then
			ped:SetAttribute("Unlocked", unlocked)
		end
		if ped:GetAttribute("TemplateId") ~= templateId then
			ped:SetAttribute("TemplateId", templateId)
		end
		if ped:GetAttribute("Cost") ~= cost then
			ped:SetAttribute("Cost", cost)
		end
		if matchedLookup ~= nil or ped:GetAttribute("TargetMatched") == nil then
			ped:SetAttribute("TargetMatched", isMatch)
		end
		if bumpRollSeq then
			ped:SetAttribute("RollSeq", (tonumber(ped:GetAttribute("RollSeq")) or 0) + 1)
		end

		local prompt = ped:FindFirstChild("BuyArtifactPrompt", true)
		if prompt and prompt:IsA("ProximityPrompt") then
			if unlocked and seed then
				local rarityInfo = ArtifactCatalog.GetRarityInfo(seed.RarityTier or 1)
				local variantTag = if seed.IsHighStat then " · Enhanced" else ""
				prompt.ObjectText = string.format("%s (%s%s)", seed.DisplayName, rarityInfo.Name, variantTag)
				prompt.ActionText = string.format("Buy · %s Gold", StatBalance.Format(cost))
				prompt.HoldDuration = if (seed.RarityTier or 1) >= 5 then 0.35 else 0
				if bumpRollSeq then
					-- Hide Buy prompt while this pedestal is still queued/rolling; reveal once its turn lands
					prompt.Enabled = false
					local thisBatch = batchSeq
					local expectedId = templateId
					task.delay(slotEnds[idx] or totalDur, function()
						if
							forge.Parent
							and prompt.Parent
							and (tonumber(forge:GetAttribute("RollBatchSeq")) or 0) == thisBatch
							and ped:GetAttribute("TemplateId") == expectedId
							and ped:GetAttribute("Unlocked") == true
						then
							prompt.Enabled = true
						end
					end)
				else
					prompt.Enabled = true
				end
			else
				prompt.Enabled = false
			end
		end
	end

	-- Fire RollBatchSeq LAST so all pedestal TemplateId / Unlocked / Cost attributes are already updated
	if bumpRollSeq then
		forge:SetAttribute("RollBatchSeq", batchSeq)
	end
end

function ForgeRollService.OnPedestalUnlocked(player: Player)
	local d = deps
	local profile = d and d.GetProfile(player)
	if profile then
		local newSlot = FortressTree.ForgePedestals(profile.FortressTree)
		ForgeRollRules.PopulateSlot(profile, newSlot, nil)
	end
	local plotModel = getOwnedPlot(player)
	ForgeRollService.SyncPlotPedestals(player, plotModel, false, nil)
end

function ForgeRollService.Reroll(player: Player, fromAutoRoll: boolean?): (boolean, string?, { [number]: string }?)
	local d = deps
	if not d then
		return false, "Service unavailable", nil
	end
	local profile = d.GetProfile(player)
	if not profile then
		return false, "Profile not loaded", nil
	end
	local towerLock = forgeTowerLock(d, player)
	if towerLock then
		return false, towerLock, nil
	end
	local plotModel = getOwnedPlot(player)
	if not plotModel then
		return false, "Return to your Fortress Plot to use the Forge", nil
	end
	if not d.IsUnlocked(player, "Forge") then
		d.SendToast(player, "Clear Floor 1 first|Unlocks the Open Forge", "WARN")
		return false, "Clear Floor 1 first", nil
	end

	local now = os.clock()
	if now < (rollLockedUntil[player] or 0) then
		return false, "Rolling in progress…", nil
	end
	if not fromAutoRoll and autoRollActive[player] then
		setAutoRollState(player, false, "LEVER")
	end

	local pedestalCount = FortressTree.ForgePedestals(profile.FortressTree)
	local rolled = ForgeRollRules.RollAll(profile, nil, d.StarterWeaponType(player))
	local _, _, animDuration = computeRollSchedule(ForgeRollRules.EnsureState(profile), pedestalCount, fromAutoRoll == true)
	rollLockedUntil[player] = now + animDuration
	if fromAutoRoll then
		nextAutoRollAt[player] = now + math.max(0.85, animDuration + 0.12)
	end
	local clearMatches: { [number]: boolean } = {}
	ForgeRollService.SyncPlotPedestals(player, plotModel, true, clearMatches, fromAutoRoll == true)
	d.SyncProfile(player, true)
	return true, "Rerolled", rolled
end

function ForgeRollService.BuyPedestal(player: Player, slotIndex: any): (boolean, string?, any?)
	local d = deps
	if not d then
		return false, "Service unavailable", nil
	end
	local profile = d.GetProfile(player)
	if not profile then
		return false, "Profile not loaded", nil
	end
	local towerLock = forgeTowerLock(d, player)
	if towerLock then
		return false, towerLock, nil
	end
	local plotModel = getOwnedPlot(player)
	if not plotModel then
		return false, "Plot ownership validation failed", nil
	end
	if not d.IsUnlocked(player, "Forge") then
		d.SendToast(player, "Clear Floor 1 first|Unlocks the Open Forge", "WARN")
		return false, "Clear Floor 1 first", nil
	end

	local ok, reason, seed, cost = ForgeRollRules.ValidatePurchase(profile, slotIndex)
	if not ok or not seed or not cost then
		d.SendToast(player, tostring(reason or "Cannot buy artifact"), "WARN")
		return false, reason, nil
	end

	if autoRollActive[player] then
		setAutoRollState(player, false, "BOUGHT")
	end

	-- Atomic deduction, slot clear, and 1★ instantiation
	profile.Currencies.Gold -= cost
	local state = ForgeRollRules.EnsureState(profile)
	state.Slots[tostring(slotIndex)] = nil

	if not profile.Artifacts then
		profile.Artifacts = {}
	end
	local uuid, artifact = d.CreateArtifact(seed.TemplateId, 1, seed.RarityTier)
	profile.Artifacts[uuid] = artifact

	ForgeRollService.SyncPlotPedestals(player, plotModel, false, {})
	d.ProgressBattlePass(player, "Artifacts", 1)
	d.SyncProfile(player, false)
	d.ReportOnboarding(player, "ArtifactSummoned")

	local rarityInfo = ArtifactCatalog.GetRarityInfo(seed.RarityTier or 1)
	d.SendToast(
		player,
		string.format("Forged %s|%s 1★ (-%s Gold)", seed.DisplayName, rarityInfo.Name, StatBalance.Format(cost)),
		"SUCCESS"
	)

	if (seed.RarityTier or 1) >= 5 then
		d.PostNews({
			Kind = "BIG_FORGE",
			ActorUserId = player.UserId,
			ActorName = player.DisplayName,
			ItemName = seed.DisplayName,
			Tier = seed.RarityTier,
		})
	end

	return true, "Purchased " .. seed.DisplayName, artifact
end

function ForgeRollService.ConfigureAutoRoll(player: Player, payload: any): (boolean, string?)
	local d = deps
	if not d then
		return false, "Service unavailable"
	end
	local profile = d.GetProfile(player)
	if not profile then
		return false, "Profile not loaded"
	end
	if type(payload) ~= "table" then
		return false, "Invalid request"
	end
	-- Switching Auto-Roll off (or changing its filters) works anywhere; switching it on is a Forge action.
	local floor = if d.TowerFloorOf then d.TowerFloorOf(player) else 0
	local autoOk, autoLockMessage = TowerActionLock.CheckAutoRoll(payload, floor)
	if not autoOk then
		return false, autoLockMessage
	end

	local state = ForgeRollRules.EnsureState(profile)
	local applied, applyError = ForgeRollRules.ApplyConfig(state, payload)
	if not applied then
		return false, applyError
	end

	if type(payload.Enabled) == "boolean" then
		if payload.Enabled then
			if not ownsAutoRollPass(player) then
				setAutoRollState(player, false)
				return false, "Requires the Forge Auto-Roll GamePass"
			end
			if not d.IsUnlocked(player, "Forge") then
				setAutoRollState(player, false)
				return false, "Clear Floor 1 first"
			end
			local plotModel = getOwnedPlot(player)
			local forge = getForgeModel(plotModel)
			local anvil = forge and forge:FindFirstChild("AnvilInteraction")
			if not plotModel or not isNearPart(player, if anvil and anvil:IsA("BasePart") then anvil else nil, MAX_AUTOROLL_FORGE_DIST) then
				setAutoRollState(player, false)
				return false, "Stand near your Open Forge to start Auto-Roll"
			end
			-- Guard: if an existing pedestal ALREADY satisfies the filter, highlight it instead of rolling over it!
			local alreadyMatched = ForgeRollRules.MatchingSlots(profile)
			if #alreadyMatched > 0 then
				setAutoRollState(player, false, "MATCH")
				local matchedSet: { [number]: boolean } = {}
				for _, s in ipairs(alreadyMatched) do
					matchedSet[s] = true
				end
				ForgeRollService.SyncPlotPedestals(player, plotModel, false, matchedSet)
				local hitSlot = alreadyMatched[1]
				local hitSeed = ArtifactCatalog.Seeds[state.Slots[tostring(hitSlot)]]
				local hitName = if hitSeed then hitSeed.DisplayName else "Target Artifact"
				d.SendToast(player, string.format("Already on Pedestal #%d!|Walk over to buy %s", hitSlot, hitName), "SUCCESS")
				d.SyncProfile(player, true)
				return true, "Target already on pedestal"
			end
			setAutoRollState(player, true)
		else
			setAutoRollState(player, false, "MANUAL")
		end
	end

	d.SyncProfile(player, true)
	return true, "Updated"
end

local function isPlayerNearForge(player: Player, plotModel: Model): boolean
	local forge = getForgeModel(plotModel)
	local anvil = forge and forge:FindFirstChild("AnvilInteraction")
	return isNearPart(player, if anvil and anvil:IsA("BasePart") then anvil else nil, MAX_AUTOROLL_FORGE_DIST)
end

local function bindForgeInteractions(forge: Model)
	if boundForgeModels[forge] then
		return
	end
	local conns: { RBXScriptConnection } = {}
	boundForgeModels[forge] = conns

	-- Forges saved in the place file predate the lever: add it and swap the Anvil's prompt first.
	local okUpgrade, upgradeError = pcall(PlotBuildings.EnsureOpenForge, forge)
	if not okUpgrade then
		warn("[ForgeRollService] Open Forge upgrade failed: " .. tostring(upgradeError))
	end

	local function connectDescendant(inst: Instance)
		-- The Anvil's prompt and click open the Auto-Roll panel on the client; only the lever rolls here.
		if inst:IsA("ProximityPrompt") then
			if inst.Name == "LeverRollPrompt" then
				table.insert(conns, inst.Triggered:Connect(function(who: Player)
					local plot = getOwnedPlot(who)
					if plot and forge:IsDescendantOf(plot) then
						ForgeRollService.Reroll(who, false)
					end
				end))
			elseif inst.Name == "BuyArtifactPrompt" then
				-- The pedestal's card sits above the weapon; ActionPrompt hangs this prompt below it.
				-- Set here, not in PlotBuildings, so plots reused from the place file get it too.
				inst:SetAttribute("PromptHang", "Below")
				table.insert(conns, inst.Triggered:Connect(function(who: Player)
					local plot = getOwnedPlot(who)
					if plot and forge:IsDescendantOf(plot) then
						local slotIdx = tonumber(inst:GetAttribute("SlotIndex"))
						ForgeRollService.BuyPedestal(who, slotIdx)
					end
				end))
			end
		elseif inst:IsA("ClickDetector") and inst.Name == "LeverClickDetector" then
			table.insert(conns, inst.MouseClick:Connect(function(who: Player)
				local plot = getOwnedPlot(who)
				if not (plot and forge:IsDescendantOf(plot)) then
					return
				end
				local parentPart = inst.Parent
				if not (parentPart and parentPart:IsA("BasePart") and isNearPart(who, parentPart, MAX_LEVER_DIST)) then
					return
				end
				ForgeRollService.Reroll(who, false)
			end))
		end
	end

	for _, desc in ipairs(forge:GetDescendants()) do
		connectDescendant(desc)
	end
	table.insert(conns, forge.DescendantAdded:Connect(connectDescendant))
	table.insert(conns, forge.Destroying:Connect(function()
		local list = boundForgeModels[forge]
		boundForgeModels[forge] = nil
		if list then
			for _, c in ipairs(list) do
				c:Disconnect()
			end
		end
	end))
end

function ForgeRollService.Init(dependencies: Dependencies)
	deps = dependencies

	Players.PlayerRemoving:Connect(function(player: Player)
		lastPassRecheck[player] = nil
	end)

	local rerollRemote = ensureRemote(dependencies.ArtifactRemotes, "RerollForge")
	local buyRemote = ensureRemote(dependencies.ArtifactRemotes, "BuyPedestalArtifact")
	local autoRemote = ensureRemote(dependencies.ArtifactRemotes, "SetAutoRollConfig")

	-- Rolling is done at the Forge Lever: the remote (gamepad/touch fallbacks) needs the Master beside it.
	rerollRemote.OnServerInvoke = function(player: Player)
		local plotModel = getOwnedPlot(player)
		if plotModel and not isNearPart(player, getLeverPart(getForgeModel(plotModel)), MAX_LEVER_DIST) then
			return false, "Pull the Forge Lever at the front of the Open Forge", nil
		end
		return ForgeRollService.Reroll(player, false)
	end
	buyRemote.OnServerInvoke = function(player: Player, slotIndex: any)
		return ForgeRollService.BuyPedestal(player, slotIndex)
	end
	autoRemote.OnServerInvoke = function(player: Player, payload: any)
		return ForgeRollService.ConfigureAutoRoll(player, payload)
	end

	-- Bind world prompts & ClickDetectors across all current and rebuilt plots
	task.spawn(function()
		local plots = Workspace:WaitForChild("WaitingRoomPlots")
		for _, desc in ipairs(plots:GetDescendants()) do
			if desc:IsA("Model") and desc.Name == "Building_Blacksmith" then
				bindForgeInteractions(desc)
			end
		end
		plots.DescendantAdded:Connect(function(desc)
			if desc:IsA("Model") and desc.Name == "Building_Blacksmith" then
				bindForgeInteractions(desc)
			end
		end)
	end)

	-- Server-paced Auto-Roll loop (waits for the sequential roll animation to finish before next roll)
	task.spawn(function()
		while true do
			task.wait(AUTO_ROLL_POLL_SECONDS)
			local d = deps
			if not d then
				continue
			end
			local now = os.clock()
			for player in pairs(autoRollActive) do
				if player.Parent ~= Players or not ownsAutoRollPass(player) then
					setAutoRollState(player, false, "PASS")
					continue
				end
				if now < (nextAutoRollAt[player] or 0) or now < (rollLockedUntil[player] or 0) then
					continue
				end
				local plotModel = getOwnedPlot(player)
				if not plotModel or not isPlayerNearForge(player, plotModel) then
					setAutoRollState(player, false, "AWAY")
					if player.Parent == Players then
						d.SendToast(player, "Auto-Roll paused|Stepped away from the Open Forge", "INFO")
					end
					continue
				end

				local ok = ForgeRollService.Reroll(player, true)
				if not ok then
					continue
				end

				local profile = d.GetProfile(player)
				local rollState = if profile then ForgeRollRules.EnsureState(profile) else nil
				local rolls = (tonumber(player:GetAttribute("ForgeAutoRollRolls")) or 0) + 1
				player:SetAttribute("ForgeAutoRollRolls", rolls)
				if rollState then
					local best = tonumber(player:GetAttribute("ForgeAutoRollBest")) or 0
					for _, templateId in pairs(rollState.Slots) do
						local seed = ArtifactCatalog.Seeds[templateId]
						if seed and (seed.RarityTier or 1) > best then
							best = seed.RarityTier or 1
						end
					end
					player:SetAttribute("ForgeAutoRollBest", best)
				end
				local matched = if profile then ForgeRollRules.MatchingSlots(profile) else {}
				local limit = if rollState then rollState.RollLimit or 0 else 0
				if #matched == 0 and limit > 0 and rolls >= limit then
					setAutoRollState(player, false, "LIMIT")
					d.SendToast(player, string.format("Auto-Roll finished|%d rolls · no target this run", rolls), "INFO")
					continue
				end
				if #matched > 0 and profile then
					setAutoRollState(player, false, "MATCH")
					local matchedSet: { [number]: boolean } = {}
					for _, s in ipairs(matched) do
						matchedSet[s] = true
					end
					ForgeRollService.SyncPlotPedestals(player, plotModel, false, matchedSet)
					local hitSlot = matched[1]
					local state = ForgeRollRules.EnsureState(profile)
					local seed = ArtifactCatalog.Seeds[state.Slots[tostring(hitSlot)]]
					if seed then
						local rInfo = ArtifactCatalog.GetRarityInfo(seed.RarityTier or 1)
						d.SendToast(
							player,
							string.format("Target Rolled!|%s (%s) on Pedestal #%d", seed.DisplayName, rInfo.Name, hitSlot),
							"SUCCESS"
						)
					end
				end
			end
		end
	end)
end

function ForgeRollService.Forget(player: Player)
	rollLockedUntil[player] = nil
	nextAutoRollAt[player] = nil
	lastPassRecheck[player] = nil
	autoRollActive[player] = nil
end

_G.ForgeRollService = ForgeRollService

return ForgeRollService
