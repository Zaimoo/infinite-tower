--!strict
-- StarterPlayerScripts/Input/MasterController.client.luau
-- Handles [Click/Tap] targeting, [Q] Overdrive, [E] Recall, [Shift/L3/Touch] Sprint, and [F] facility HUD prompts.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local CombatRemotes = Remotes:WaitForChild("CombatRemotes")
local TycoonRemotes = Remotes:WaitForChild("TycoonGachaRemotes")

local FocusTargetRemote = CombatRemotes:WaitForChild("FocusTarget") :: RemoteEvent
local WhistleCommandRemote = CombatRemotes:WaitForChild("WhistleCommand") :: RemoteEvent
local DropCarriedItemRemote = CombatRemotes:WaitForChild("DropCarriedItem") :: RemoteEvent
local SprintStateRemote = CombatRemotes:FindFirstChild("SprintState") :: RemoteEvent?
local FacilityInteractEvent = TycoonRemotes:WaitForChild("FacilityInteract") :: RemoteEvent
local AssignHeroRoleFunc = TycoonRemotes:WaitForChild("AssignHeroRole") :: RemoteFunction

local SPRINT_MULTIPLIER = 3.0
local SPRINT_RAMP_RATE = 14.0
local BASE_WALKSPEED = 16.0
local lastAppliedSpeed: number? = nil
local lastReplicatedSprint: boolean? = nil
local lastReplicatedCharacter: Model? = nil
local gamepadSprintToggle = false
local wasMovingWithPadSprint = false

local function isGameplayBlocked(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil
		or (_G.IsAnyMasterModalOpen ~= nil and _G.IsAnyMasterModalOpen() == true)
		or (_G.IsTowerSelectorOpen ~= nil and _G.IsTowerSelectorOpen() == true)
end

-- The HUD toggles this intent. Keep it armed while the thumb lifts to reposition the stick.
local function clearTouchSprint()
	if LocalPlayer:GetAttribute("TouchSprint") == true then
		LocalPlayer:SetAttribute("TouchSprint", false)
	end
end

UserInputService.WindowFocusReleased:Connect(clearTouchSprint)
GuiService.MenuOpened:Connect(clearTouchSprint)
LocalPlayer.CharacterAdded:Connect(clearTouchSprint)

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	if UserInputService.PreferredInput ~= Enum.PreferredInput.Touch then
		clearTouchSprint()
	end
	if UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then
		gamepadSprintToggle = false
		wasMovingWithPadSprint = false
	end
end)

LocalPlayer.CharacterRemoving:Connect(function()
	clearTouchSprint()
	gamepadSprintToggle = false
	wasMovingWithPadSprint = false
	lastAppliedSpeed = nil
	lastReplicatedSprint = nil
	lastReplicatedCharacter = nil
end)

local function stepSprint(dt: number)
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not hum then
		return
	end

	local stunned = char:GetAttribute("IsRelicStunned") == true
	local blocked = stunned or isGameplayBlocked()
	if blocked then
		clearTouchSprint()
		gamepadSprintToggle = false
		wasMovingWithPadSprint = false
	elseif gamepadSprintToggle then
		local moving = hum.MoveDirection.Magnitude > 0.1
		if moving then
			wasMovingWithPadSprint = true
		elseif wasMovingWithPadSprint then
			gamepadSprintToggle = false
			wasMovingWithPadSprint = false
		end
	end

	local sprinting = not blocked
		and (
			UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
			or gamepadSprintToggle
			or (UserInputService.PreferredInput == Enum.PreferredInput.Touch and LocalPlayer:GetAttribute("TouchSprint") == true)
		)

	if stunned then
		if hum.WalkSpeed ~= 0 then
			hum.WalkSpeed = 0
		end
		lastAppliedSpeed = 0
	else
		local relicMultAttr = char:GetAttribute("RelicSpeedMultiplier")
		local relicMult = if type(relicMultAttr) == "number" then math.clamp(relicMultAttr, 0.35, 1.0) else 1.0
		local effectiveBase = BASE_WALKSPEED * relicMult
		local targetSpeed = if sprinting then effectiveBase * SPRINT_MULTIPLIER else effectiveBase
		local currentSpeed = if lastAppliedSpeed ~= nil and math.abs(hum.WalkSpeed - lastAppliedSpeed) < 0.25
			then lastAppliedSpeed
			else hum.WalkSpeed
		local alpha = 1 - math.exp(-SPRINT_RAMP_RATE * math.clamp(dt, 0, 0.1))
		local nextSpeed = currentSpeed + (targetSpeed - currentSpeed) * alpha
		if math.abs(nextSpeed - targetSpeed) < 0.15 then
			nextSpeed = targetSpeed
		end
		if math.abs(hum.WalkSpeed - nextSpeed) > 0.05 then
			hum.WalkSpeed = nextSpeed
		end
		lastAppliedSpeed = nextSpeed
	end

	if sprinting ~= lastReplicatedSprint or char ~= lastReplicatedCharacter then
		lastReplicatedSprint = sprinting
		lastReplicatedCharacter = char
		char:SetAttribute("IsSprinting", sprinting)
		LocalPlayer:SetAttribute("IsSprinting", sprinting)
		if not SprintStateRemote then
			SprintStateRemote = CombatRemotes:FindFirstChild("SprintState") :: RemoteEvent?
		end
		if SprintStateRemote then
			SprintStateRemote:FireServer(sprinting)
		end
	end
end
RunService.RenderStepped:Connect(function(dt: number)
	debug.profilebegin("MasterController.Sprint")
	stepSprint(dt)
	debug.profileend()
end)

-- Visible prompts. Every world prompt uses [F]; Recall only yields [E] to a prompt that is bound to E.
local visibleInteractionPrompts: { [ProximityPrompt]: boolean } = {}
ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
	visibleInteractionPrompts[prompt] = true
end)
ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	visibleInteractionPrompts[prompt] = nil
end)
_G.IsFacilityPromptVisible = function(): boolean
	return next(visibleInteractionPrompts) ~= nil
end

-- Phase 5 §2.1: whistles share one module with the HUD's Right Rail (cooldowns, Tower-floor and duel gating).
local Whistles = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Hud"):WaitForChild("Whistles"))

-- 1. Keyboard Hotkeys: [Q] Overdrive, [E] Recall (yields to visible ProximityPrompts), [R] Drop Carried Loot
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or (_G.IsAnyMasterModalOpen and _G.IsAnyMasterModalOpen()) or (_G.IsTowerSelectorOpen and _G.IsTowerSelectorOpen()) then
		return
	end

	if input.KeyCode == Enum.KeyCode.Q then
		Whistles.Fire("Overdrive")
	elseif input.KeyCode == Enum.KeyCode.E then
		-- Yield [E] only to a visible prompt bound to E (world prompts use F, so Recall works beside them)
		for prompt in visibleInteractionPrompts do
			if prompt.KeyboardKeyCode == Enum.KeyCode.E then
				return
			end
		end
		Whistles.Fire("Recall")
	elseif input.KeyCode == Enum.KeyCode.ButtonL3 then
		gamepadSprintToggle = not gamepadSprintToggle
		wasMovingWithPadSprint = false
	elseif input.KeyCode == Enum.KeyCode.R then
		local char = LocalPlayer.Character
		if char and char:GetAttribute("CarryingRelic") ~= nil then
			DropCarriedItemRemote:FireServer()
		end
	end
end)

-- 2. [Click / Tap] Focus Target Raycast in 3D Viewport
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or (_G.IsAnyMasterModalOpen and _G.IsAnyMasterModalOpen()) or (_G.IsTowerSelectorOpen and _G.IsTowerSelectorOpen()) then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end

	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	local tapPos = input.Position
	local unitRay = cam:ScreenPointToRay(tapPos.X, tapPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include

	local filterList: { Instance } = {}
	local visualFolder = Workspace:FindFirstChild("ClientVisualEntities")
	if visualFolder then
		table.insert(filterList, visualFolder)
	end

	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and p.Character then
			table.insert(filterList, p.Character)
		end
	end

	params.FilterDescendantsInstances = filterList

	local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * 350, params)
	if result and result.Instance then
		local hitInst = result.Instance

		local netId = hitInst:GetAttribute("NetId")
			or (hitInst.Parent and hitInst.Parent:GetAttribute("NetId"))

		if type(netId) == "number" then
			if _G.ClientCombatState then
				_G.ClientCombatState.FocusedNetId = netId
			end
			FocusTargetRemote:FireServer(netId)
			return
		end

		-- Check if an enemy Master character was clicked
		local hitChar = hitInst:FindFirstAncestorOfClass("Model")
		if hitChar then
			local enemyPlayer = Players:GetPlayerFromCharacter(hitChar)
			if enemyPlayer and enemyPlayer ~= LocalPlayer then
				local foundNetId: number? = nil
				if _G.ClientCombatState and _G.ClientCombatState.Metadata then
					for nId, meta in pairs(_G.ClientCombatState.Metadata) do
						if meta.IsHero and meta.OwnerUserId == enemyPlayer.UserId then
							foundNetId = nId
							break
						end
					end
				end

				if _G.ClientCombatState and foundNetId then
					_G.ClientCombatState.FocusedNetId = foundNetId
				end
				FocusTargetRemote:FireServer(foundNetId or 0, enemyPlayer.UserId)
			end
		end
	end
end)

local function isPromptOnOwnedPlot(prompt: Instance): boolean
	local current: Instance? = prompt
	while current and current.Parent do
		if current.Parent.Name == "WaitingRoomPlots" then
			local ownerId = current:GetAttribute("OwnerUserId")
			if ownerId ~= nil and ownerId ~= LocalPlayer.UserId then
				return false
			end
			return true
		end
		current = current.Parent
	end
	return true
end

local OWNED_PLOT_PROMPTS: { [string]: boolean } = {
	FacilityHUDPrompt = true,
	BlacksmithPrompt = true,
	SummonAltarPrompt = true,
	AnvilAutoRollPrompt = true,
	LeverRollPrompt = true,
	BuyArtifactPrompt = true,
}

-- Keep prompts & anvil clicks that cannot open for this player out of Roblox's OnePerButton selection.
-- Keep Enabled under server control so construction reveals and empty pedestals still gate interaction.
task.spawn(function()
	local plots = Workspace:WaitForChild("WaitingRoomPlots")
	local distances: { [Instance]: number } = {}

	local function update(inst: Instance)
		if inst:IsA("ProximityPrompt") then
			if not OWNED_PLOT_PROMPTS[inst.Name] then return end
			if isPromptOnOwnedPlot(inst) then
				local distance = distances[inst]
				if distance then
					inst.MaxActivationDistance = distance
					distances[inst] = nil
				end
			elseif not distances[inst] then
				distances[inst] = inst.MaxActivationDistance
				inst.MaxActivationDistance = 0
			end
		elseif inst:IsA("ClickDetector") and (inst.Name == "AnvilClickDetector" or inst.Name == "LeverClickDetector") then
			if isPromptOnOwnedPlot(inst) then
				local distance = distances[inst]
				if distance then
					inst.MaxActivationDistance = distance
					distances[inst] = nil
				end
			elseif not distances[inst] then
				distances[inst] = inst.MaxActivationDistance
				inst.MaxActivationDistance = 0
			end
		end
	end

	local ownership: { [Instance]: RBXScriptConnection } = {}
	local function watch(plot: Instance)
		local function refresh()
			for _, descendant in plot:GetDescendants() do
				update(descendant)
			end
		end
		ownership[plot] = plot:GetAttributeChangedSignal("OwnerUserId"):Connect(refresh)
		refresh()
	end
	plots.DescendantAdded:Connect(update)
	plots.DescendantRemoving:Connect(function(instance)
		if instance:IsA("ProximityPrompt") or instance:IsA("ClickDetector") then
			local distance = distances[instance]
			if distance then
				(instance :: any).MaxActivationDistance = distance
				distances[instance] = nil
			end
		end
	end)
	plots.ChildAdded:Connect(watch)
	plots.ChildRemoved:Connect(function(plot)
		local connection = ownership[plot]
		if connection then
			connection:Disconnect()
			ownership[plot] = nil
		end
	end)
	for _, plot in plots:GetChildren() do
		watch(plot)
	end
end)

-- 3. Plot Facility ProximityPrompt Handler
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, playerWhoTriggered: Player)
	if playerWhoTriggered ~= LocalPlayer then
		return
	end
	if not isPromptOnOwnedPlot(prompt) then
		return
	end

	local name = prompt.Name
	local open: (() -> ())? = nil
	if name == "FacilityHUDPrompt" then
		local facility = prompt:GetAttribute("FacilityHUD")
		if type(facility) == "string" and _G.OpenFacilityHUD then
			open = function() _G.OpenFacilityHUD(facility) end
		end
	elseif name == "SummonAltarPrompt" then
		if _G.OpenMasterModal then
			open = function() _G.OpenMasterModal("WAITING_ROOM") end
		end
	elseif name == "BlacksmithPrompt" then
		if _G.OpenMasterModal then
			open = function() _G.OpenMasterModal("BLACKSMITH") end
		end
	end
	if not open then return end
	-- Pan the camera onto the station first, then open its window (FacilityCamera.client.luau).
	if _G.FocusFacilityCamera then
		_G.FocusFacilityCamera(prompt, open)
	else
		open()
	end
end)
