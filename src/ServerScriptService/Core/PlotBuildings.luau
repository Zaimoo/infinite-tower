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
local CrownfireSmithy = require(script.Parent:WaitForChild("CrownfireSmithy"))
local StarwatchDrillCourt = require(script.Parent:WaitForChild("StarwatchDrillCourt"))
local OutskirtsBuilder = require(script.Parent:WaitForChild("OutskirtsEnvironmentBuilder"))
local FacilityPresence = require(script.Parent:WaitForChild("FacilityPresence"))
local StaticGeometry = require(script.Parent:WaitForChild("StaticGeometry"))
local EnvironmentSpawner = require(script.Parent.Parent:WaitForChild("BaseOverhaul"):WaitForChild("EnvironmentSpawner"))
local FacilityConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("FacilityConfig"))

-- Don't bump for small additions: live plots come from the place file (a runtime rebuild cannot
-- write SurfaceAppearance maps), so add new pieces in place instead (see ensureOpenForge / MigrateCompassCourt).
local VERSION = 62 -- Compass Court facility origins and entrance headings.

local PlotFacilityPrompts = require(script.Parent:WaitForChild("PlotFacilityPrompts"))
local attachPrompt = PlotFacilityPrompts.Attach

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

local layout = FacilityConfig.FacilityLayout
local movedFacilities = {
	Summoning = layout.SummoningPortal,
	ThePit = layout.SynthesisChamber,
	Market = layout.Market,
	Blacksmith = layout.BlacksmithForge,
	TrainingGrounds = layout.TrainingArea,
}

-- Version 61 already has the interactive models, art, and tier state. Move them
-- in place, including any models temporarily stashed by the occupancy system.
function Buildings.MigrateCompassCourt(plot: Instance): boolean
	local folder = plot:FindFirstChild("PlotBuildings")
	if not folder then
		return false
	end
	if folder:GetAttribute("Version") == VERSION then
		return true
	end
	local origin = folder:GetAttribute("Origin")
	if folder:GetAttribute("Version") ~= 61 or typeof(origin) ~= "CFrame" then
		return false
	end

	local moves: { { model: Model, delta: CFrame, prompt: BasePart, name: string } } = {}
	local aliases: { Model } = {}
	for name, placement in movedFacilities do
		local model = FacilityPresence.GetBuilding(plot, name)
		local root = model and model:FindFirstChild("PrimaryRoot")
		local prompt = model and model:FindFirstChild("FacilityInteraction")
		if not model or not root or not root:IsA("BasePart") or not prompt or not prompt:IsA("BasePart") then
			return false
		end
		local oldFloor = root.CFrame * CFrame.new(0, -root.Size.Y / 2, 0)
		local newFloor = origin * CFrame.new(placement.Offset) * CFrame.Angles(0, placement.RotationY, 0)
		table.insert(moves, { model = model, delta = newFloor * oldFloor:Inverse(), prompt = prompt, name = name })
	end
	for _, name in { "Synthesis", "Promotion" } do
		local alias = FacilityPresence.GetBuilding(plot, name)
		if not alias or not alias.PrimaryPart then
			return false
		end
		table.insert(aliases, alias)
	end

	for _, move in moves do
		move.model:PivotTo(move.delta * move.model:GetPivot())
		if move.name == "Summoning" or move.name == "ThePit" then
			-- These animation endpoints are stored in world space. PivotTo carries
			-- the doors, but their controllers also need the relocated endpoints.
			for _, door in move.model:GetDescendants() do
				for attribute, value in door:GetAttributes() do
					if typeof(value) == "CFrame" and (attribute == "ClosedPivot" or attribute == "ClosedCFrame"
						or attribute == "OpenCFrame" or attribute == "HingeCFrame") then
						door:SetAttribute(attribute, move.delta * value)
					end
				end
			end
		end
		if move.name == "ThePit" then
			for _, alias in aliases do
				alias:PivotTo(move.delta * alias:GetPivot())
			end
			syncPlotFacilityAnchor(plot, "Synthesis", move.prompt.CFrame)
			syncPlotFacilityAnchor(plot, "Promotion", move.prompt.CFrame)
		else
			syncPlotFacilityAnchor(plot, move.name, move.prompt.CFrame)
		end
	end
	folder:SetAttribute("Version", VERSION)
	return true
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
	if existing and existing:GetAttribute("Version") == 61 and sameOrigin(existing:GetAttribute("Origin"), origin) then
		Buildings.MigrateCompassCourt(plot)
	end
	local existingMarket = FacilityPresence.GetBuilding(plot, "Market")
	local existingTG = FacilityPresence.GetBuilding(plot, "TrainingGrounds")
	StarwatchDrillCourt.Refresh(existingTG)
	local existingTGFloor = existingTG and existingTG:FindFirstChild("Arena_Floor", true)
	local existingGP = FacilityPresence.GetBuilding(plot, "GuardPost")
	if existing and existing:GetAttribute("Version") == VERSION
		and sameOrigin(existing:GetAttribute("Origin"), origin)
		and existingMarket ~= nil
		and existingMarket:FindFirstChildWhichIsA("MeshPart", true) ~= nil
		and existingTG ~= nil
		and existingTG:FindFirstChildWhichIsA("MeshPart", true) ~= nil
		and existingTGFloor ~= nil and existingTGFloor:IsA("BasePart")
		and (existingTG:FindFirstChild(StarwatchDrillCourt.ArtName) or existingTGFloor.Position.Y >= origin.Position.Y - 0.05)
		and existingGP ~= nil
		and existingGP:FindFirstChildWhichIsA("MeshPart", true) ~= nil then
		local forge = existing:FindFirstChild("Building_Blacksmith")
		if forge then
			ensureOpenForge(forge)
			CrownfireSmithy.Refresh(forge)
		end
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "PlotBuildings_Updating"
	folder:SetAttribute("Version", VERSION)
	folder:SetAttribute("Origin", origin)
	folder.Parent = plot

	-- 1. Build Eastern Forested Outskirts (28 layered conical pines, craggy rocks, winding Ground trail)
	OutskirtsBuilder.Build(folder, origin)
	EnvironmentSpawner.UpgradeExistingScene({ folder })

	-- Summoning portal on the rear arcane approach.
	local summonCfg = layout.SummoningPortal
	local summonCF = origin * CFrame.new(summonCfg.Offset) * CFrame.Angles(0, summonCfg.RotationY, 0)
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

	-- Three market counters beside the Group Chest reading court.
	local marketCfg = layout.Market
	local marketCF = origin * CFrame.new(marketCfg.Offset) * CFrame.Angles(0, marketCfg.RotationY, 0)
	local marketInteract = Architecture.BuildMarket(folder, marketCF)
	local marketModel = folder:FindFirstChild("Building_Market")
	if marketModel and marketModel:IsA("Model") then
		PlotFacilityPrompts.EnsureMarket(marketModel)
	end
	syncPlotFacilityAnchor(plot, "Market", marketInteract.CFrame)

	-- 5. Synthesis Chamber / The Pit (Monumental Enterable Domed Arcane Rotunda in SW Corner)
	local pitCfg = layout.SynthesisChamber
	local pitCF = origin * CFrame.new(pitCfg.Offset) * CFrame.Angles(0, pitCfg.RotationY, 0)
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
	local forgeCF = origin * CFrame.new(forgeCfg.Offset) * CFrame.Angles(0, forgeCfg.RotationY, 0)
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

	-- Starwatch drill court, with its gate facing the fountain circuit.
	local trainCfg = layout.TrainingArea
	local trainCF = origin * CFrame.new(trainCfg.Offset) * CFrame.Angles(0, trainCfg.RotationY, 0)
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
