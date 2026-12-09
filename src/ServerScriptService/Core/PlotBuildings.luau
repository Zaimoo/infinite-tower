--!strict
-- ServerScriptService/Core/PlotBuildings.luau
-- Waiting Room Plot Island Redesign (Phase 2 & 3):
-- Builds all redesigned gothic fortress courtyard facilities & Outskirts Guardpost,
-- populates the facility prefabs (SummoningPortal in ReplicatedStorage.Assets.PlotFacilities, the rest in
-- ServerStorage.PlotFacilities), and removes legacy Infirmary instances.
-- The world leaderboards live in the Masters' Commons pavilion (BaseOverhaul/SharedLeaderboards).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Buildings = {}
local Architecture = require(script.Parent:WaitForChild("PlotFacilityArchitecture"))
local OutskirtsBuilder = require(script.Parent:WaitForChild("OutskirtsEnvironmentBuilder"))
local FacilityPresence = require(script.Parent:WaitForChild("FacilityPresence"))
local StaticGeometry = require(script.Parent:WaitForChild("StaticGeometry"))
local EnvironmentSpawner = require(script.Parent.Parent:WaitForChild("BaseOverhaul"):WaitForChild("EnvironmentSpawner"))
local FacilityConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("FacilityConfig"))

-- Don't bump for small additions: live plots come from the place file (a runtime rebuild cannot
-- write SurfaceAppearance maps), so add new pieces in place instead (see ensureOpenForge).
local VERSION = 61 -- 61: Even 3x2 pedestal spacing (7.75 x 10.0 studs) + 5.8-stud BuyArtifactPrompt radius

local function attachPrompt(
	parent: Instance,
	name: string,
	hudAttr: string,
	objectText: string,
	actionText: string,
	keyCode: Enum.KeyCode,
	maxDist: number?,
	uiOffset: Vector2?
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt:SetAttribute("FacilityHUD", hudAttr)
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.MaxActivationDistance = maxDist or 15
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = keyCode
	prompt.GamepadKeyCode = if keyCode == Enum.KeyCode.E then Enum.KeyCode.ButtonY else Enum.KeyCode.ButtonX
	prompt.ClickablePrompt = true
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	if uiOffset then
		prompt.UIOffset = uiOffset
	end
	prompt.Parent = parent
	return prompt
end

-- Open Forge interactions that newer builds have (idempotent; ForgeRollService also runs it on every
-- forge it binds, which covers plots saved in the place file):
-- the Forge Lever and its prompt (free reroll), and the Master Anvil's Auto-Roll prompt, which
-- replaces the old AnvilRollPrompt (the Anvil used to reroll).
local function ensureOpenForge(forgeModel: Instance)
	Architecture.UpgradeOpenForge(forgeModel)
	local anvilInteract = forgeModel:FindFirstChild("AnvilInteraction")
	if anvilInteract then
		local legacy = anvilInteract:FindFirstChild("AnvilRollPrompt")
		if legacy then
			legacy:Destroy()
		end
		if not anvilInteract:FindFirstChild("AnvilAutoRollPrompt") then
			-- Opens the Auto-Roll panel (ForgeAutoRollController); rolling itself is the lever's job.
			attachPrompt(anvilInteract, "AnvilAutoRollPrompt", "", "Master Anvil", "Auto-Roll", Enum.KeyCode.F, 9.5)
		end
	end
	local leverInteract = forgeModel:FindFirstChild("LeverInteraction", true)
	if leverInteract and not leverInteract:FindFirstChild("LeverRollPrompt") then
		attachPrompt(leverInteract, "LeverRollPrompt", "", "Forge Lever", "Pull · Reroll (Free)", Enum.KeyCode.F, 7)
	end
end

Buildings.EnsureOpenForge = ensureOpenForge

local function syncPlotFacilityAnchor(plot: Instance, name: string, cf: CFrame)
	local existing = plot:FindFirstChild("Facility_" .. name)
	if existing and existing:IsA("BasePart") then
		existing.CFrame = cf
		existing.CanCollide = false
		existing.CanTouch = false
		existing.CanQuery = false
		existing.Transparency = 1
		-- Remove duplicate bare prompts on legacy Facility_* anchors so only the styled building prompts show
		for _, child in ipairs(existing:GetChildren()) do
			if child:IsA("ProximityPrompt") then
				child:Destroy()
			end
		end
	end
end

-- True when two origins match closely enough that cached buildings are still in place.
local function sameOrigin(a: any, b: CFrame): boolean
	return typeof(a) == "CFrame" and (a.Position - b.Position).Magnitude < 0.5 and a.LookVector:Dot(b.LookVector) > 0.999
end

function Buildings.Build(plot: Instance)
	-- Ensure standardized facility prefabs exist (ReplicatedStorage.Assets / ServerStorage .PlotFacilities)
	Architecture.EnsureFacilityPrefabs()

	-- Always purge removed Infirmary and legacy CommandPost/ArchitectTable anchors from plot
	for _, legacyName in ipairs({ "Facility_Infirmary", "Facility_SquadManagement", "Facility_ArchitectTable" }) do
		local oldAnchor = plot:FindFirstChild(legacyName)
		if oldAnchor then
			oldAnchor:Destroy()
		end
	end

	local spawn = plot:FindFirstChild("PlotSpawn")
	if not spawn or not spawn:IsA("BasePart") then
		return nil
	end
	local island = plot:FindFirstChild("FloatingFortressIsland")
	local top = island and island:FindFirstChild("IslandTopSurface")
	local surfaceY = if top and top:IsA("BasePart")
		then top.Position.Y + top.Size.Y / 2
		else spawn.Position.Y - spawn.Size.Y / 2

	local origin: CFrame
	if top and top:IsA("BasePart") then
		origin = CFrame.new(top.Position.X, surfaceY, top.Position.Z) * top.CFrame.Rotation
	else
		origin = CFrame.new(spawn.Position.X, surfaceY, spawn.Position.Z) * spawn.CFrame.Rotation * CFrame.new(0, 0, 38)
	end

	-- Half-finished builds from an interrupted session
	for _, child in plot:GetChildren() do
		if child.Name == "PlotBuildings_Updating" then
			child:Destroy()
		end
	end

	-- Reuse cached buildings only if they were built for this version and this island position
	-- (including support facilities temporarily stashed off-tree by FacilityPresence).
	local existing = plot:FindFirstChild("PlotBuildings")
	local existingMarket = FacilityPresence.GetBuilding(plot, "Market")
	local existingTG = FacilityPresence.GetBuilding(plot, "TrainingGrounds")
	local existingTGFloor = existingTG and existingTG:FindFirstChild("Arena_Floor", true)
	local existingGP = FacilityPresence.GetBuilding(plot, "GuardPost")
	if existing and existing:GetAttribute("Version") == VERSION
		and sameOrigin(existing:GetAttribute("Origin"), origin)
		and existingMarket ~= nil
		and existingMarket:FindFirstChildWhichIsA("MeshPart", true) ~= nil
		and existingTG ~= nil
		and existingTG:FindFirstChildWhichIsA("MeshPart", true) ~= nil
		and existingTGFloor ~= nil and existingTGFloor:IsA("BasePart")
		and existingTGFloor.Position.Y >= origin.Position.Y - 0.05
		and existingGP ~= nil
		and existingGP:FindFirstChildWhichIsA("MeshPart", true) ~= nil then
		local forge = existing:FindFirstChild("Building_Blacksmith")
		if forge then
			ensureOpenForge(forge)
		end
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "PlotBuildings_Updating"
	folder:SetAttribute("Version", VERSION)
	folder:SetAttribute("Origin", origin)
	folder.Parent = plot

	local layout = FacilityConfig.FacilityLayout

	-- 1. Build Eastern Forested Outskirts (28 layered conical pines, craggy rocks, winding Ground trail)
	OutskirtsBuilder.Build(folder, origin)
	EnvironmentSpawner.UpgradeExistingScene({ folder })

	-- 2. Summoning Portal (Circular Stone Stargate in NW / Bridge-Right Quadrant)
	local summonCfg = layout.SummoningPortal
	local summonCF = origin * CFrame.new(summonCfg.Offset) * CFrame.Angles(0, summonCfg.RotationY or math.rad(-135), 0)
	local summonInteract = Architecture.BuildSummoning(folder, summonCF)
	local summonModel = folder:FindFirstChild("Building_Summoning")
	if summonModel then
		summonModel:SetAttribute("Facility", "Summoning")
	end
	attachPrompt(
		summonInteract,
		"FacilityHUDPrompt",
		"Summoning",
		"Summoning Portal",
		summonCfg.PromptText or "Summon Heroes",
		summonCfg.Keybind or Enum.KeyCode.F,
		16
	)
	syncPlotFacilityAnchor(plot, "Summoning", summonInteract.CFrame)

	-- 4. Market Cluster (4-Stall Merchant Bazaar in NE Corner)
	local marketCfg = layout.Market
	local marketCF = origin * CFrame.new(marketCfg.Offset) * CFrame.Angles(0, marketCfg.RotationY or math.atan2(-50, -36), 0)
	local marketInteract = Architecture.BuildMarket(folder, marketCF)
	local marketModel = folder:FindFirstChild("Building_Market")
	if marketModel then
		marketModel:SetAttribute("Facility", "Market")
	end
	attachPrompt(
		marketInteract,
		"FacilityHUDPrompt",
		"Market",
		"The Market",
		marketCfg.PromptText or "Open Market",
		marketCfg.Keybind or Enum.KeyCode.F,
		16
	)
	syncPlotFacilityAnchor(plot, "Market", marketInteract.CFrame)

	-- 5. Synthesis Chamber / The Pit (Monumental Enterable Domed Arcane Rotunda in SW Corner)
	local pitCfg = layout.SynthesisChamber
	local pitCF = origin * CFrame.new(pitCfg.Offset) * CFrame.Angles(0, pitCfg.RotationY or math.rad(42), 0)
	local pitInteract = Architecture.BuildThePit(folder, pitCF)
	local pitModel = folder:FindFirstChild("Building_ThePit")
	if pitModel then
		pitModel:SetAttribute("Facility", "ThePit")
	end
	-- Attach the [F] prompt inside the rotunda on the central Synthesis Anvil (or PromptAnchor attachment).
	local pitPromptParent: Instance = pitInteract
	if pitModel and pitModel.PrimaryPart and pitCfg.PromptAttachmentName then
		local promptAtt = pitModel.PrimaryPart:FindFirstChild(pitCfg.PromptAttachmentName)
		if promptAtt and promptAtt:IsA("Attachment") then
			pitPromptParent = promptAtt
		end
	end
	attachPrompt(
		pitPromptParent,
		"FacilityHUDPrompt",
		"Pit",
		"The Pit",
		pitCfg.PromptText or "Synthesis & Promotion",
		pitCfg.Keybind or Enum.KeyCode.F,
		pitCfg.ActivationDistance or 12
	)
	syncPlotFacilityAnchor(plot, "Synthesis", pitInteract.CFrame)
	-- Strip the old Promotion Altar anchor's bare prompt as well.
	syncPlotFacilityAnchor(plot, "Promotion", pitInteract.CFrame)

	-- 6. Open Forge (Smelter for Artifacts & Upgrade, Lever for Free Rerolls, Anvil for Auto-Roll, 6 Pedestals)
	local forgeCfg = layout.BlacksmithForge
	local forgeCF = origin * CFrame.new(forgeCfg.Offset) * CFrame.Angles(0, forgeCfg.RotationY or math.rad(-90), 0)
	local forgeInteract = Architecture.BuildBlacksmith(folder, forgeCF)
	local forgeModel = folder:FindFirstChild("Building_Blacksmith")
	if forgeModel then
		forgeModel:SetAttribute("Facility", "Blacksmith")
	end
	attachPrompt(
		forgeInteract,
		"BlacksmithPrompt",
		"Forge",
		"Forge Smelter",
		forgeCfg.PromptText or "Artifacts & Upgrade",
		forgeCfg.Keybind or Enum.KeyCode.F,
		9.5
	)
	if forgeModel then
		ensureOpenForge(forgeModel)
		local pedestalsFolder = forgeModel:FindFirstChild("Pedestals")
		if pedestalsFolder then
			for idx = 1, 6 do
				local ped = pedestalsFolder:FindFirstChild("Pedestal_" .. idx)
				local root = ped and ped:FindFirstChild("PedestalRoot")
				local att = root and root:FindFirstChild("PromptAnchor")
				if att then
					local buyPrompt = attachPrompt(
						att,
						"BuyArtifactPrompt",
						"",
						"Artifact Pedestal",
						"Buy Artifact",
						Enum.KeyCode.F,
						5.8
					)
					buyPrompt:SetAttribute("SlotIndex", idx)
					buyPrompt.Enabled = false
				end
			end
		end
	end
	syncPlotFacilityAnchor(plot, "Blacksmith", forgeInteract.CFrame)

	-- 7. Training Area (28-Stud Circular Cobblestone Ring in SE Corner)
	local trainCfg = layout.TrainingArea
	local trainCF = origin * CFrame.new(trainCfg.Offset) * CFrame.Angles(0, trainCfg.RotationY or 0, 0)
	local trainInteract = Architecture.BuildTrainingGrounds(folder, trainCF)
	local trainModel = folder:FindFirstChild("Building_TrainingGrounds")
	if trainModel then
		trainModel:SetAttribute("Facility", "TrainingGrounds")
	end
	attachPrompt(
		trainInteract,
		"FacilityHUDPrompt",
		"TrainingGrounds",
		"Training Grounds",
		trainCfg.PromptText or "Training Grounds",
		trainCfg.Keybind or Enum.KeyCode.F,
		16
	)
	syncPlotFacilityAnchor(plot, "TrainingGrounds", trainInteract.CFrame)

	-- 8. Guardpost Outskirts (Timber Palisade Watch-Post & Campfire in Eastern Forest)
	local gpCfg = layout.Guardpost
	local gpCF = origin * CFrame.new(gpCfg.Offset) * CFrame.Angles(0, gpCfg.RotationY or 0, 0)
	local gpInteract = Architecture.BuildGuardPost(folder, gpCF)
	local gpModel = folder:FindFirstChild("Building_GuardPost")
	if gpModel then
		gpModel:SetAttribute("Facility", "GuardPost")
	end
	attachPrompt(
		gpInteract,
		"FacilityHUDPrompt",
		"GuardPost",
		"Outskirts Guard Post",
		gpCfg.PromptText or "Guardpost",
		gpCfg.Keybind or Enum.KeyCode.F,
		18
	)
	syncPlotFacilityAnchor(plot, "GuardPost", gpInteract.CFrame)

	-- Compatibility alias models for external references (Onboarding arrows & HeroNavigation)
	for _, aliasDef in ipairs({
		{ Name = "Building_Synthesis", Fac = "Synthesis", Ref = pitInteract },
		{ Name = "Building_Promotion", Fac = "Promotion", Ref = pitInteract },
	}) do
		local alias = Instance.new("Model")
		alias.Name = aliasDef.Name
		alias:SetAttribute("Facility", aliasDef.Fac)
		local p = Instance.new("Part")
		p.Name = "FacilityInteraction"
		p.Size = Vector3.new(1, 1, 1)
		p.CFrame = aliasDef.Ref.CFrame
		p.Anchored = true
		p.Transparency = 1
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Parent = alias
		alias.PrimaryPart = p
		alias.Parent = folder
	end

	if existing then
		existing:Destroy()
	end
	StaticGeometry.Apply(folder)
	StaticGeometry.ThinEmitters(folder)
	folder.Name = "PlotBuildings"
	if RunService:IsRunning() then
		FacilityPresence.Reapply(plot)
	end
	return folder
end

return Buildings
