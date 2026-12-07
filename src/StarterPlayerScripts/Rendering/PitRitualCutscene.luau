--!strict
-- StarterPlayerScripts/Rendering/PitRitualCutscene.luau
-- Client-side 3D cinematics for The Pit's Hero Synthesis ("Arcane Infusion") and
-- Hero Promotion ("Celestial Ascension"), staged inside the player's gothic Building_ThePit
-- rotunda (or an obsidian pocket sanctum when in the Tower) using Blender-sculpted 3D ritual
-- props (PitRitualMeshHydrator) and live animated 3D HeroRigs.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local SummonCutsceneRules = require(Shared:WaitForChild("Util"):WaitForChild("SummonCutsceneRules"))
local PitRitualRules = require(Shared:WaitForChild("Util"):WaitForChild("PitRitualRules"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local GothicFont = require(Shared:WaitForChild("Util"):WaitForChild("GothicFont"))

local Assets = ReplicatedStorage:WaitForChild("Assets")
local PitRitualPropBuilder = require(Assets:WaitForChild("PitRitualPropBuilder"))
local HeroRigFolder = Assets:WaitForChild("HeroRig")
local HeroRigSpec = require(HeroRigFolder:WaitForChild("HeroRigSpec"))
local HeroAnimator = require(HeroRigFolder:WaitForChild("HeroAnimator"))
local HeroLoadout = require(HeroRigFolder:WaitForChild("HeroLoadout"))
local HeroRegistry = require(HeroRigFolder:WaitForChild("HeroRegistry"))

local AudioManager = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("AudioManager"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIFeel"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))

local LocalPlayer = Players.LocalPlayer

local PRE_RENDER_NAME = "PitRitualCutscenePre"
local POST_RENDER_NAME = "PitRitualCutscenePost"
local POCKET_ORIGIN = Vector3.new(260, 4500, 0)

export type SynthesisPayload = {
	Recipient: any,
	Donors: { any }?,
	XPGained: number,
	Before: any?,
	After: any?,
	EquippedArtifact: any?,
}

export type PromotionPayload = {
	Hero: any,
	StoneCount: number,
	OldStars: number,
	NewStars: number,
	Before: any?,
	After: any?,
	IsMirror: boolean?,
	EquippedArtifact: any?,
}

export type CutsceneResult = {
	Skipped: boolean,
}

local PitRitualCutscene = {}
local activeRun = false

local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, transparency: number?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Transparency = transparency or 0
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeWedge(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, transparency: number?): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.CFrame = cf
	w.Color = color
	w.Material = material or Enum.Material.Neon
	w.Transparency = transparency or 0.1
	w.Anchored = true
	w.CanCollide = false
	w.CanTouch = false
	w.CanQuery = false
	w.Massless = true
	w.CastShadow = false
	w.Parent = parent
	return w
end

local function findPlayerPitChamber(): Model?
	if HubPresence.InTower() then
		return nil
	end
	local plots = Workspace:FindFirstChild("WaitingRoomPlots")
	if not plots then
		return nil
	end
	for _, plot in plots:GetChildren() do
		if plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == LocalPlayer.UserId then
			local pit = plot:FindFirstChild("Building_ThePit", true)
			if pit and pit:IsA("Model") then
				return pit
			end
		end
	end
	return nil
end

-- Temporarily hides the center cauldron/lectern inside Building_ThePit so the Blender Altar Pedestal
-- and Hero occupy the center of the rotunda's magic circle cleanly without clipping.
local CENTER_HIDE_NAMES: { [string]: boolean } = {
	Chamber_Center_Pedestal = true,
	PedestalIronTrim = true,
	CauldronLower = true,
	CauldronBelly = true,
	CauldronRuneBand = true,
	CauldronNeck = true,
	CauldronRim = true,
	CauldronElixir = true,
	CauldronHandleRing = true,
	LecternBase = true,
	LecternPillar = true,
	LecternDesk = true,
	GrimoireCover = true,
	GrimoirePage = true,
	GrimoireRuneText = true,
	GrimoireSpine = true,
	SynthesisCore = true,
}

local function resolveRitualStage(vfxFolder: Folder, theme: PitRitualRules.RitualTheme): (CFrame, () -> ())
	local pit = findPlayerPitChamber()
	if pit then
		local root = pit.PrimaryPart or pit:FindFirstChild("PrimaryRoot", true)
		local floorPart = pit:FindFirstChild("SanctumFloor", true)
		local baseCF: CFrame
		if root and root:IsA("BasePart") then
			local floorY: number
			if floorPart and floorPart:IsA("BasePart") then
				-- SanctumFloor is a rotated cylinder (Size.X = thickness, Size.Y/Z = diameter);
				-- project its local axes onto world Y so we get true top-surface height, not radius!
				local fcf = floorPart.CFrame
				local halfY = math.abs(fcf.XVector.Y) * floorPart.Size.X * 0.5
					+ math.abs(fcf.YVector.Y) * floorPart.Size.Y * 0.5
					+ math.abs(fcf.ZVector.Y) * floorPart.Size.Z * 0.5
				floorY = floorPart.Position.Y + halfY + 0.08
			else
				floorY = root.Position.Y + 2.05
			end
			baseCF = CFrame.new(root.Position.X, floorY, root.Position.Z) * (root.CFrame - root.CFrame.Position)
		else
			local piv = pit:GetPivot()
			baseCF = piv * CFrame.new(0, 2.45, 0)
		end

		local hiddenParts: { { Part: BasePart, Trans: number } } = {}
		local hiddenEmitters: { { Emitter: ParticleEmitter, Enabled: boolean } } = {}
		for _, desc in pit:GetDescendants() do
			if desc:IsA("BasePart") and (CENTER_HIDE_NAMES[desc.Name] or string.sub(desc.Name, 1, 12) == "CauldronLeg_") then
				table.insert(hiddenParts, { Part = desc, Trans = desc.LocalTransparencyModifier })
				desc.LocalTransparencyModifier = 1
			elseif desc:IsA("ParticleEmitter") and desc.Name == "SynthesisCoreFlame" then
				table.insert(hiddenEmitters, { Emitter = desc, Enabled = desc.Enabled })
				desc.Enabled = false
			end
		end

		return baseCF, function()
			for _, entry in hiddenParts do
				if entry.Part.Parent then
					entry.Part.LocalTransparencyModifier = entry.Trans
				end
			end
			for _, entry in hiddenEmitters do
				if entry.Emitter.Parent then
					entry.Emitter.Enabled = entry.Enabled
				end
			end
		end
	end

	-- Fallback: obsidian celestial rotunda stage in pocket sky space
	local stage = Instance.new("Model")
	stage.Name = "PitRitualPocketSanctum"
	stage.Parent = vfxFolder
	local baseCF = CFrame.new(POCKET_ORIGIN)

	local floor = makePart(stage, "PocketFloor", Vector3.new(1.0, 32, 32), baseCF * CFrame.new(0, -0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(16, 15, 24), Enum.Material.Slate, 0)
	floor.Shape = Enum.PartType.Cylinder
	local outerRing = makePart(stage, "PocketMagicRing", Vector3.new(0.08, 17.5, 17.5), baseCF * CFrame.new(0, 0.04, 0) * CFrame.Angles(0, 0, math.rad(90)), theme.Secondary, Enum.Material.Neon, 0.35)
	outerRing.Shape = Enum.PartType.Cylinder
	local innerMask = makePart(stage, "PocketInnerMask", Vector3.new(0.10, 16.6, 16.6), baseCF * CFrame.new(0, 0.045, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(18, 17, 28), Enum.Material.Granite, 0)
	innerMask.Shape = Enum.PartType.Cylinder
	local domeBg = makePart(stage, "PocketBackWall", Vector3.new(28, 22, 1.2), baseCF * CFrame.new(0, 10, -14), Color3.fromRGB(12, 11, 18), Enum.Material.Slate, 0)
	domeBg.Transparency = 0.05

	return baseCF, function() end
end

local BYSTANDER_SUPPRESS_STEP = "PitRitualSuppressBystanders"

-- Hides all player characters AND active squad / world entities in Workspace.ClientVisualEntities
-- (including weapons, highlights, nameplates, trails, and particles) so squad followers standing
-- inside Building_ThePit never photobomb the ritual cutscene, then restores exact states on exit.
local function hideLocalCharacter(): () -> ()
	local savedParts: { { Inst: BasePart, Trans: number } } = {}
	local savedEnabled: { { Inst: Instance, Enabled: boolean } } = {}
	local tracked: { [Instance]: boolean } = {}
	local conns: { RBXScriptConnection } = {}

	local function suppressOne(desc: Instance)
		if tracked[desc] then
			return
		end
		if desc:IsA("BasePart") then
			tracked[desc] = true
			table.insert(savedParts, { Inst = desc, Trans = desc.LocalTransparencyModifier })
			desc.LocalTransparencyModifier = 1
		elseif desc:IsA("Highlight") or desc:IsA("BillboardGui") or desc:IsA("ParticleEmitter") or desc:IsA("Trail") or desc:IsA("Beam") or desc:IsA("PointLight") then
			tracked[desc] = true
			local anyInst = desc :: any
			table.insert(savedEnabled, { Inst = desc, Enabled = anyInst.Enabled == true })
			anyInst.Enabled = false
		end
	end

	local function suppressSubtree(root: Instance?)
		if not root then
			return
		end
		for _, desc in root:GetDescendants() do
			suppressOne(desc)
		end
		table.insert(conns, root.DescendantAdded:Connect(suppressOne))
	end

	for _, player in Players:GetPlayers() do
		suppressSubtree(player.Character)
	end
	suppressSubtree(Workspace:FindFirstChild("ClientVisualEntities"))

	-- EntityRenderer can re-enable squad Highlights/Billboards on RenderStepped; keep them
	-- suppressed until cutscene teardown without fighting EntityRenderer's internal state.
	pcall(function()
		RunService:BindToRenderStep(BYSTANDER_SUPPRESS_STEP, Enum.RenderPriority.Camera.Value + 14, function()
			for _, entry in savedEnabled do
				if entry.Inst.Parent then
					(entry.Inst :: any).Enabled = false
				end
			end
			for _, entry in savedParts do
				if entry.Inst.Parent and entry.Inst.LocalTransparencyModifier < 1 then
					entry.Inst.LocalTransparencyModifier = 1
				end
			end
		end)
	end)

	return function()
		pcall(function()
			RunService:UnbindFromRenderStep(BYSTANDER_SUPPRESS_STEP)
		end)
		for _, c in conns do
			pcall(function() c:Disconnect() end)
		end
		for _, entry in savedParts do
			if entry.Inst.Parent then
				entry.Inst.LocalTransparencyModifier = entry.Trans
			end
		end
		for _, entry in savedEnabled do
			if entry.Inst.Parent then
				(entry.Inst :: any).Enabled = entry.Enabled
			end
		end
	end
end

local function resolveHeroDisplayName(heroItem: any): string
	if type(heroItem) == "table" then
		if type(heroItem.DisplayName) == "string" and heroItem.DisplayName ~= "" then
			return heroItem.DisplayName
		end
		if type(heroItem.Name) == "string" and heroItem.Name ~= "" then
			return heroItem.Name
		end
		local templateId = heroItem.TemplateId
		if type(templateId) == "string" then
			local seed = HeroCatalog.Seeds[templateId]
			if type(seed) == "table" then
				if type(seed.DisplayName) == "string" and seed.DisplayName ~= "" then
					return seed.DisplayName
				end
				if type(seed.Name) == "string" and seed.Name ~= "" then
					return seed.Name
				end
			end
		end
	end
	return "Hero"
end

-- Never disable modal host ScreenGuis: toggling MasterHUDScreenGui.Enabled collapses its
-- AbsoluteSize to (0,0) on the frame it re-enables, causing ModalFit/UIFeel.BindOpen to
-- shrink reopened modals (SynthesisModal/PromotionModal) to ~0.001 scale!
local NEVER_HIDE_GUIS: { [string]: boolean } = {
	MasterHUDScreenGui = true,
	ModalFocusScreenGui = true,
	KitNotifyGui = true,
}

-- Hide sibling non-modal PlayerGui overlays (HUD rails, forge bar, onboarding pointers, world labels)
-- so the ritual cutscene plays cleanly in full cinema framing, then restore exact states on exit.
local function hideGameplayGuis(keepGui: ScreenGui?): () -> ()
	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(true)
	end
	local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local saved: { { Gui: LayerCollector, Enabled: boolean } } = {}
	if pg then
		for _, child in pg:GetChildren() do
			if child ~= keepGui and not NEVER_HIDE_GUIS[child.Name] and (child:IsA("ScreenGui") or child:IsA("BillboardGui")) then
				if child.Enabled then
					table.insert(saved, { Gui = child, Enabled = true })
					child.Enabled = false
				end
			end
		end
	end
	return function()
		for _, entry in saved do
			if entry.Gui.Parent then
				entry.Gui.Enabled = entry.Enabled
			end
		end
		if _G.SetCutsceneViewportClear then
			_G.SetCutsceneViewportClear(false)
		end
	end
end

local function buildHeroRigForCutscene(heroItem: any, equippedArtifact: any?, parentFolder: Folder, name: string): (Model, Model, any, string, string)
	local heroId = if type(heroItem) == "table" and type(heroItem.TemplateId) == "string"
		then heroItem.TemplateId
		else "hero_han"
	local seed = HeroCatalog.Seeds[heroId]
	local archetype, weaponType = SummonCutsceneRules.ResolveArchetypeAndWeapon(heroItem, seed)
	local rarity = if type(heroItem) == "table" then StatFormulas.GetHeroRarity(heroItem) else (seed and seed.Rarity or 4)

	local entityModel = Instance.new("Model")
	entityModel.Name = name
	entityModel:SetAttribute("OwnerUserId", LocalPlayer.UserId)
	entityModel:SetAttribute("HeroId", heroId)
	entityModel.Parent = parentFolder

	local rig: Model? = nil
	local okBuild, built = pcall(function()
		return HeroRegistry.Build(heroId)
	end)
	if okBuild and built and built:IsA("Model") then
		rig = built
	else
		local heroesFolder = Assets:FindFirstChild("Heroes")
		local tpl = heroesFolder and (heroesFolder:FindFirstChild(heroId) or heroesFolder:FindFirstChild("hero_han"))
		if tpl and tpl:IsA("Model") then
			rig = tpl:Clone()
		end
	end
	assert(rig, "[PitRitualCutscene] Unable to build HeroRig for " .. tostring(heroId))
	rig:SetAttribute("HeroId", heroId)
	rig.Parent = entityModel

	local artTemplate = if type(equippedArtifact) == "table" and type(equippedArtifact.TemplateId) == "string" then equippedArtifact.TemplateId else nil
	local artType = if type(equippedArtifact) == "table" and type(equippedArtifact.Type) == "string" then equippedArtifact.Type else weaponType
	local artRarity = if type(equippedArtifact) == "table" and type(equippedArtifact.Rarity) == "number" then equippedArtifact.Rarity else rarity
	local resolvedWeapon = HeroLoadout.Equip(entityModel, rig, artTemplate, artType, artRarity) or weaponType

	-- Anchor ONLY HumanoidRootPart so Roblox's simulated Motor6D / Weld / WeldConstraint solver
	-- animates every limb, accessory, bow limb, bowstring, and weapon part smoothly without detaching.
	local hrp = rig:FindFirstChild("HumanoidRootPart")
	for _, desc in rig:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = (desc == hrp)
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = (desc ~= hrp)
		end
	end

	if type(heroItem) == "table" and StatFormulas.IsMirror(heroItem) then
		CollectionService:AddTag(entityModel, "MirrorHero")
	end

	local animator = HeroAnimator.new(rig, { HeroId = heroId, WeaponType = resolvedWeapon })
	animator:SetLocomotion("Idle")
	animator:ApplyPose(animator:Evaluate())
	return entityModel, rig, animator, archetype, resolvedWeapon
end

local function spawnShockwaveRing(folder: Folder, cf: CFrame, color: Color3, startDiam: number, endDiam: number, duration: number)
	local ring = makePart(folder, "ShockwaveRing", Vector3.new(0.14, startDiam, startDiam), cf * CFrame.Angles(0, 0, math.rad(90)), color, Enum.Material.Neon, 0.15)
	ring.Shape = Enum.PartType.Cylinder
	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.05, endDiam, endDiam),
		Transparency = 1,
	}):Play()
	task.delay(duration + 0.05, function()
		if ring.Parent then ring:Destroy() end
	end)
end

local function spawnSkyBeam(folder: Folder, baseCF: CFrame, height: number, radius: number, color: Color3, duration: number)
	local beam = makePart(folder, "AscensionBeam", Vector3.new(height, radius * 1.6, radius * 1.6), baseCF * CFrame.new(0, height * 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.Material.Neon, 0.28)
	beam.Shape = Enum.PartType.Cylinder
	local core = makePart(folder, "AscensionBeamCore", Vector3.new(height, radius * 0.65, radius * 0.65), baseCF * CFrame.new(0, height * 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.new(1, 1, 1), Enum.Material.Neon, 0.16)
	core.Shape = Enum.PartType.Cylinder
	TweenService:Create(beam, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(height, radius * 3.0, radius * 3.0),
		Transparency = 1,
	}):Play()
	TweenService:Create(core, TweenInfo.new(duration * 0.62, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(height, radius * 1.15, radius * 1.15),
		Transparency = 1,
	}):Play()
	task.delay(duration + 0.08, function()
		if beam.Parent then beam:Destroy() end
		if core.Parent then core:Destroy() end
	end)
	return beam, core
end

local function spawnShardExplosion(folder: Folder, originCF: CFrame, primary: Color3, secondary: Color3, count: number)
	for i = 1, count do
		local ang = (i / count) * math.pi * 2 + (math.random() - 0.5) * 0.35
		local dist = 5.5 + math.random() * 7.5
		local elev = 1.2 + math.random() * 6.8
		local shard = makeWedge(
			folder,
			"AscensionShard" .. i,
			Vector3.new(0.22, 0.55 + math.random() * 0.75, 0.45 + math.random() * 0.55),
			originCF * CFrame.new(0, 2.8, 0),
			if i % 2 == 0 then primary else secondary,
			Enum.Material.Neon,
			0.08
		)
		local targetCF = originCF * CFrame.new(math.cos(ang) * dist, elev, math.sin(ang) * dist) * CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		TweenService:Create(shard, TweenInfo.new(0.85 + math.random() * 0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			CFrame = targetCF,
			Transparency = 1,
		}):Play()
		task.delay(1.2, function()
			if shard.Parent then shard:Destroy() end
		end)
	end
end

local function spawnConduitBeam(folder: Folder, fromPos: Vector3, toPos: Vector3, color: Color3, thickness: number): Part
	local delta = toPos - fromPos
	local len = math.max(0.2, delta.Magnitude)
	local mid = (fromPos + toPos) * 0.5
	return makePart(folder, "ConduitBeam", Vector3.new(thickness, thickness, len), CFrame.lookAt(mid, toPos), color, Enum.Material.Neon, 0.25)
end

--============================================================================
-- CINEMATIC HUD BUILDER
--============================================================================

type HudConfig = {
	Theme: PitRitualRules.RitualTheme,
	HeroName: string,
	OldStars: number,
	NewStars: number,
	Headline: string,
	StatLines: { { Label: string, Value: string } },
	ShowExpBar: boolean?,
	StartExpRatio: number?,
	EndExpRatio: number?,
	ExpText: string?,
}

local function buildRitualHud(cfg: HudConfig)
	local theme = cfg.Theme
	local playerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local existing = playerGui:FindFirstChild("PitRitualCutsceneHud")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "PitRitualCutsceneHud"
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 99
	gui.Parent = playerGui

	-- White/Gold full-screen impact flash
	local flash = Instance.new("Frame")
	flash.Name = "ImpactFlash"
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = theme.Beam
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.ZIndex = 15
	flash.Parent = gui

	-- Letterbox bars
	local topBar = Instance.new("Frame")
	topBar.Name = "LetterboxTop"
	topBar.Size = UDim2.new(1, 0, 0, 52)
	topBar.Position = UDim2.new(0, 0, 0, -52)
	topBar.BackgroundColor3 = Color3.fromRGB(9, 10, 16)
	topBar.BorderSizePixel = 0
	topBar.ZIndex = 6
	topBar.Parent = gui
	local topTrim = Instance.new("Frame")
	topTrim.Size = UDim2.new(1, 0, 0, 2)
	topTrim.Position = UDim2.new(0, 0, 1, -2)
	topTrim.BackgroundColor3 = theme.Primary
	topTrim.BorderSizePixel = 0
	topTrim.Parent = topBar

	local bottomBar = Instance.new("Frame")
	bottomBar.Name = "LetterboxBottom"
	bottomBar.Size = UDim2.new(1, 0, 0, 62)
	bottomBar.Position = UDim2.new(0, 0, 1, 0)
	bottomBar.BackgroundColor3 = Color3.fromRGB(9, 10, 16)
	bottomBar.BorderSizePixel = 0
	bottomBar.ZIndex = 6
	bottomBar.Parent = gui
	local bottomTrim = Instance.new("Frame")
	bottomTrim.Size = UDim2.new(1, 0, 0, 2)
	bottomTrim.BackgroundColor3 = theme.Primary
	bottomTrim.BorderSizePixel = 0
	bottomTrim.Parent = bottomBar

	local tapCatcher = Instance.new("TextButton")
	tapCatcher.Name = "TapCatcher"
	tapCatcher.Size = UDim2.fromScale(1, 1)
	tapCatcher.BackgroundTransparency = 1
	tapCatcher.Text = ""
	tapCatcher.AutoButtonColor = false
	tapCatcher.ZIndex = 2
	tapCatcher:SetAttribute("NoFeel", true)
	tapCatcher.Parent = gui

	local skipBtn = Instance.new("TextButton")
	skipBtn.Name = "SkipButton"
	skipBtn.Size = UDim2.fromOffset(108, 34)
	skipBtn.Position = UDim2.new(1, -22, 1, -14)
	skipBtn.AnchorPoint = Vector2.new(1, 1)
	skipBtn.BackgroundColor3 = Color3.fromRGB(22, 20, 34)
	skipBtn.Text = "SKIP »"
	skipBtn.TextColor3 = Color3.fromRGB(248, 242, 224)
	skipBtn.Font = Enum.Font.GothamBold
	skipBtn.TextSize = 13
	skipBtn.ZIndex = 12
	skipBtn.Parent = gui
	local skipCorner = Instance.new("UICorner")
	skipCorner.CornerRadius = UDim.new(0, 8)
	skipCorner.Parent = skipBtn
	local skipStroke = Instance.new("UIStroke")
	skipStroke.Color = theme.Primary
	skipStroke.Thickness = 1.4
	skipStroke.Parent = skipBtn

	local hintLabel = Instance.new("TextLabel")
	hintLabel.Size = UDim2.fromOffset(320, 24)
	hintLabel.Position = UDim2.new(0.5, 0, 1, -18)
	hintLabel.AnchorPoint = Vector2.new(0.5, 1)
	hintLabel.BackgroundTransparency = 1
	hintLabel.Font = Enum.Font.GothamSemibold
	hintLabel.TextSize = 12
	hintLabel.TextColor3 = Color3.fromRGB(214, 208, 194)
	hintLabel.Text = "TAP OR PRESS SPACE TO FAST-FORWARD"
	hintLabel.ZIndex = 10
	hintLabel.Parent = gui

	-- Live EXP progress bar shown during Synthesis absorption
	local expHost: Frame? = nil
	local expFill: Frame? = nil
	local expLabel: TextLabel? = nil
	if cfg.ShowExpBar then
		local h = Instance.new("Frame")
		h.Name = "LiveExpHost"
		h.Size = UDim2.fromOffset(380, 32)
		h.Position = UDim2.new(0.5, 0, 1, -92)
		h.AnchorPoint = Vector2.new(0.5, 1)
		h.BackgroundColor3 = Color3.fromRGB(12, 16, 28)
		h.BackgroundTransparency = 0.12
		h.BorderSizePixel = 0
		h.ZIndex = 9
		h.Parent = gui
		local hc = Instance.new("UICorner")
		hc.CornerRadius = UDim.new(0, 8)
		hc.Parent = h
		local hs = Instance.new("UIStroke")
		hs.Color = theme.Secondary
		hs.Thickness = 1.6
		hs.Parent = h

		local track = Instance.new("Frame")
		track.Size = UDim2.new(1, -12, 0, 14)
		track.Position = UDim2.fromOffset(6, 12)
		track.BackgroundColor3 = Color3.fromRGB(8, 12, 20)
		track.ClipsDescendants = true
		track.BorderSizePixel = 0
		track.ZIndex = 10
		track.Parent = h
		local tc = Instance.new("UICorner")
		tc.CornerRadius = UDim.new(0, 4)
		tc.Parent = track

		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(math.clamp(cfg.StartExpRatio or 0, 0, 1), 1)
		fill.BackgroundColor3 = theme.Primary
		fill.BorderSizePixel = 0
		fill.ZIndex = 11
		fill.Parent = track
		local fg = Instance.new("UIGradient")
		fg.Color = ColorSequence.new(theme.Secondary, theme.Primary)
		fg.Parent = fill

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -16, 0, 14)
		lbl.Position = UDim2.fromOffset(8, 0)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 11
		lbl.TextColor3 = Color3.fromRGB(238, 244, 251)
		lbl.Text = cfg.ExpText or "INFUSING ESSENCE..."
		lbl.ZIndex = 12
		lbl.Parent = h

		expHost, expFill, expLabel = h, fill, lbl
	end

	-- Cinematic Result Splash Card (revealed at climax)
	local splashCard = Instance.new("Frame")
	splashCard.Name = "RitualSplashCard"
	splashCard.Size = UDim2.fromOffset(540, 168)
	splashCard.Position = UDim2.new(0.5, 0, 1, -78)
	splashCard.AnchorPoint = Vector2.new(0.5, 1)
	splashCard.BackgroundColor3 = Color3.fromRGB(13, 16, 26)
	splashCard.BackgroundTransparency = 0.06
	splashCard.Visible = false
	splashCard.ZIndex = 10
	splashCard.Parent = gui
	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 12)
	cardCorner.Parent = splashCard
	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = theme.Primary
	cardStroke.Thickness = 2.2
	cardStroke.Parent = splashCard

	local eyebrow = Instance.new("TextLabel")
	eyebrow.Size = UDim2.new(1, -160, 0, 18)
	eyebrow.Position = UDim2.fromOffset(18, 12)
	eyebrow.BackgroundTransparency = 1
	eyebrow.TextXAlignment = Enum.TextXAlignment.Left
	eyebrow.Font = Enum.Font.GothamBold
	eyebrow.TextSize = 11
	eyebrow.TextColor3 = theme.Primary
	eyebrow.Text = theme.Eyebrow
	eyebrow.ZIndex = 11
	eyebrow.Parent = splashCard

	local badgeLbl = Instance.new("TextLabel")
	badgeLbl.Size = UDim2.fromOffset(134, 24)
	badgeLbl.Position = UDim2.new(1, -16, 0, 12)
	badgeLbl.AnchorPoint = Vector2.new(1, 0)
	badgeLbl.BackgroundColor3 = theme.Primary
	badgeLbl.Font = Enum.Font.GothamBlack
	badgeLbl.TextSize = 11
	badgeLbl.TextColor3 = Color3.fromRGB(14, 14, 20)
	badgeLbl.Text = theme.Badge
	badgeLbl.ZIndex = 11
	badgeLbl.Parent = splashCard
	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 6)
	badgeCorner.Parent = badgeLbl

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Size = UDim2.new(1, -164, 0, 36)
	nameLbl.Position = UDim2.fromOffset(18, 30)
	nameLbl.BackgroundTransparency = 1
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.Font = GothicFont.Title or Enum.Font.Fantasy
	nameLbl.TextSize = 30
	nameLbl.TextColor3 = Color3.fromRGB(252, 246, 232)
	nameLbl.Text = cfg.HeroName
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl.ZIndex = 11
	nameLbl.Parent = splashCard

	local headlineLbl = Instance.new("TextLabel")
	headlineLbl.Size = UDim2.new(1, -36, 0, 22)
	headlineLbl.Position = UDim2.fromOffset(18, 68)
	headlineLbl.BackgroundTransparency = 1
	headlineLbl.TextXAlignment = Enum.TextXAlignment.Left
	headlineLbl.Font = Enum.Font.GothamBlack
	headlineLbl.TextSize = 15
	headlineLbl.TextColor3 = theme.Secondary
	headlineLbl.Text = cfg.Headline
	headlineLbl.RichText = true
	headlineLbl.ZIndex = 11
	headlineLbl.Parent = splashCard

	-- Animated Star Row
	local starRow = Instance.new("Frame")
	starRow.Size = UDim2.new(1, -36, 0, 28)
	starRow.Position = UDim2.fromOffset(18, 92)
	starRow.BackgroundTransparency = 1
	starRow.ZIndex = 11
	starRow.Parent = splashCard
	local starLayout = Instance.new("UIListLayout")
	starLayout.FillDirection = Enum.FillDirection.Horizontal
	starLayout.Padding = UDim.new(0, 3)
	starLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	starLayout.Parent = starRow

	local starLabels: { TextLabel } = {}
	local totalStars = math.clamp(cfg.NewStars, 1, 7)
	for i = 1, totalStars do
		local isNewStar = (i > cfg.OldStars)
		local st = Instance.new("TextLabel")
		st.Size = UDim2.fromOffset(24, 26)
		st.BackgroundTransparency = 1
		st.Font = Enum.Font.GothamBlack
		st.TextSize = if isNewStar then 26 else 22
		st.TextColor3 = if isNewStar then Color3.fromRGB(74, 222, 128) else theme.Primary
		st.Text = "★"
		st.TextTransparency = if isNewStar then 1 else 0
		st.ZIndex = 12
		st.Parent = starRow
		local sc = Instance.new("UIScale")
		sc.Scale = if isNewStar then 0.1 else 1
		sc.Parent = st
		table.insert(starLabels, st)
	end

	-- Stat Deltas Strip
	local statsRow = Instance.new("Frame")
	statsRow.Size = UDim2.new(1, -36, 0, 32)
	statsRow.Position = UDim2.fromOffset(18, 126)
	statsRow.BackgroundColor3 = Color3.fromRGB(18, 24, 38)
	statsRow.BackgroundTransparency = 0.25
	statsRow.BorderSizePixel = 0
	statsRow.ZIndex = 11
	statsRow.Parent = splashCard
	local srCorner = Instance.new("UICorner")
	srCorner.CornerRadius = UDim.new(0, 8)
	srCorner.Parent = statsRow
	local srLayout = Instance.new("UIListLayout")
	srLayout.FillDirection = Enum.FillDirection.Horizontal
	srLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	srLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	srLayout.Padding = UDim.new(0, 18)
	srLayout.Parent = statsRow

	for _, entry in ipairs(cfg.StatLines) do
		local item = Instance.new("TextLabel")
		item.AutomaticSize = Enum.AutomaticSize.X
		item.Size = UDim2.fromOffset(0, 26)
		item.BackgroundTransparency = 1
		item.Font = Enum.Font.GothamBold
		item.TextSize = 13
		item.TextColor3 = Color3.fromRGB(238, 244, 251)
		item.RichText = true
		item.Text = string.format('<font color="#94A3B8">%s</font>  <b>%s</b>', entry.Label, entry.Value)
		item.ZIndex = 12
		item.Parent = statsRow
	end

	local function flashScreen(peakAlpha: number?, dur: number?)
		flash.BackgroundTransparency = math.clamp(1 - (peakAlpha or 0.75), 0.05, 0.95)
		TweenService:Create(flash, TweenInfo.new(dur or 0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		}):Play()
	end

	local splashShown = false
	local function revealSplash()
		if splashShown then return end
		splashShown = true
		if expHost then expHost.Visible = false end
		splashCard.Visible = true
		splashCard.Position = UDim2.new(0.5, 0, 1, -48)
		TweenService:Create(splashCard, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.5, 0, 1, -78),
		}):Play()
		-- Slam in any newly promoted stars!
		for i = cfg.OldStars + 1, totalStars do
			local st = starLabels[i]
			if st then
				local sc = st:FindFirstChildOfClass("UIScale")
				task.delay(0.18 + (i - cfg.OldStars - 1) * 0.14, function()
					if not st.Parent then return end
					st.TextTransparency = 0
					if sc then
						sc.Scale = 2.6
						TweenService:Create(sc, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
					end
					UIFeel.Sfx("StarTick", 1.25, 0.85)
					UIFeel.Haptic("Impact")
					UIFeel.Burst(splashCard, UDim2.fromOffset(26 + (i - 1) * 27, 106), theme.Primary, 10, 14, 72)
				end)
			end
		end
	end

	return {
		Gui = gui,
		TopBar = topBar,
		BottomBar = bottomBar,
		SplashCard = splashCard,
		HintLabel = hintLabel,
		ExpFill = expFill,
		ExpLabel = expLabel,
		FlashScreen = flashScreen,
		RevealSplash = revealSplash,
		OnSkip = function(cb: () -> ()) skipBtn.Activated:Connect(cb) end,
		OnTap = function(cb: () -> ()) tapCatcher.Activated:Connect(cb) end,
	}
end

--============================================================================
-- CUTSCENE 1: HERO SYNTHESIS ("ARCANE INFUSION")
--============================================================================

function PitRitualCutscene.PlaySynthesis(payload: SynthesisPayload): CutsceneResult
	while activeRun do
		task.wait(0.05)
	end
	activeRun = true

	local recipient = payload.Recipient or {}
	local before = payload.Before or {}
	local after = payload.After or before
	local oldLevel = before.Level or recipient.Level or 1
	local newLevel = after.Level or oldLevel
	local levelGain = math.max(0, newLevel - oldLevel)
	local leveledUp = levelGain > 0
	local heroStars = after.Stars or recipient.Stars or 1
	local heroName = resolveHeroDisplayName(recipient)
	local xpGained = math.max(0, math.floor(payload.XPGained or 0))
	local theme = PitRitualRules.ResolveSynthesisTheme(leveledUp, levelGain)
	local reduced = UIFeel.ReducedMotion()

	local donorRigsData, extraCrystalCount = PitRitualRules.BudgetSynthesisDonors(payload.Donors)

	local vfxFolder = Instance.new("Folder")
	vfxFolder.Name = "PitSynthesisCutsceneVfx"
	vfxFolder.Parent = Workspace

	local stageCF, restorePit = resolveRitualStage(vfxFolder, theme)
	local restoreChar = hideLocalCharacter()

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "PitRitualCC"
	cc.TintColor = theme.Tint
	cc.Contrast = 0.08
	cc.Saturation = 0.14
	cc.Parent = Lighting

	-- Blender-sculpted 3D ritual stage props
	local altarModel, altarGlows = PitRitualPropBuilder.BuildProp("AltarPedestal", {
		Parent = vfxFolder,
		CFrame = stageCF,
		Scale = 1.0,
		AccentColor = theme.Secondary,
	})
	local _ = altarModel

	local haloModel, haloGlows = PitRitualPropBuilder.BuildProp("AstrolabeHalo", {
		Parent = vfxFolder,
		CFrame = stageCF * CFrame.new(0, 7.2, 0),
		Scale = 0.85,
		AccentColor = theme.Primary,
	})

	-- 4 Blender Conduit Obelisks around the sanctum perimeter
	local obeliskAnchors: { Vector3 } = {}
	for i = 1, 4 do
		local ang = math.rad(45 + (i - 1) * 90)
		local obCF = stageCF * CFrame.new(math.cos(ang) * 9.8, 0, math.sin(ang) * 9.8) * CFrame.Angles(0, -ang + math.pi * 0.5, 0)
		PitRitualPropBuilder.BuildProp("ConduitObelisk", {
			Parent = vfxFolder,
			CFrame = obCF,
			Scale = 1.0,
			AccentColor = theme.Secondary,
			Name = "ConduitObelisk_" .. i,
		})
		table.insert(obeliskAnchors, (obCF * CFrame.new(0, 6.25, 0)).Position)
	end

	-- Central Recipient 3D HeroRig standing atop the Blender Altar Pedestal (top surface Y = 0.90)
	local altarTopY = 0.90
	local _, recipRig, recipAnim = buildHeroRigForCutscene(recipient, payload.EquippedArtifact, vfxFolder, "SynthesisRecipient")
	local recipHrp = recipRig:FindFirstChild("HumanoidRootPart") :: BasePart?
	local recipBaseCF = stageCF * CFrame.new(0, altarTopY + HeroRigSpec.GROUND_OFFSET, 0) * CFrame.Angles(0, math.pi, 0)
	if recipHrp then recipHrp.CFrame = recipBaseCF end
	recipAnim:ApplyPose(recipAnim:Evaluate())

	local recipGlow = Instance.new("Highlight")
	recipGlow.FillColor = theme.Secondary
	recipGlow.OutlineColor = theme.Primary
	recipGlow.FillTransparency = 1
	recipGlow.OutlineTransparency = 0.75
	recipGlow.Parent = recipRig

	-- Physical 3D Donor HeroRigs fanned behind/beside the Recipient
	type DonorActor = {
		Entity: Model,
		Rig: Model,
		Hrp: BasePart?,
		Animator: any,
		Highlight: Highlight,
		OriginPos: Vector3,
		Crystal: Model?,
		Absorbed: boolean,
	}
	local donorActors: { DonorActor } = {}
	local totalDonorRigs = #donorRigsData
	for idx, donorItem in ipairs(donorRigsData) do
		-- Fan donors across the back/flank semicircle (-Z side) so no donor walks between camera (+Z) and recipient
		local frac = if totalDonorRigs <= 1 then 0.35 else (idx - 1) / (totalDonorRigs - 1)
		local ang = math.rad(-158 + frac * 136)
		local radDist = 6.0
		local dPos = (stageCF * CFrame.new(math.cos(ang) * radDist, HeroRigSpec.GROUND_OFFSET, math.sin(ang) * radDist)).Position
		local lookTarget = (stageCF * CFrame.new(0, HeroRigSpec.GROUND_OFFSET, 0)).Position
		local okDonor, dEntity, dRig, dAnim = pcall(buildHeroRigForCutscene, donorItem, nil, vfxFolder, "SynthesisDonor_" .. idx)
		if okDonor and dEntity and dRig then
			local dHrp = dRig:FindFirstChild("HumanoidRootPart") :: BasePart?
			if dHrp then
				dHrp.CFrame = CFrame.lookAt(dPos, lookTarget)
			end
			if dAnim then dAnim:ApplyPose(dAnim:Evaluate()) end
			local hl = Instance.new("Highlight")
			hl.FillColor = theme.Secondary
			hl.OutlineColor = theme.Primary
			hl.FillTransparency = 0.45
			hl.OutlineTransparency = 0.35
			hl.Parent = dRig
			table.insert(donorActors, {
				Entity = dEntity,
				Rig = dRig,
				Hrp = dHrp,
				Animator = dAnim,
				Highlight = hl,
				OriginPos = dPos,
				Crystal = nil,
				Absorbed = false,
			})
		end
	end

	-- Extra orbiting Blender Soul Crystals (when >6 donors or even for 0-rig edge case)
	local orbCrystals: { { Model: Model, Angle: number, Radius: number, Height: number, Absorbed: boolean } } = {}
	local orbCount = math.max(extraCrystalCount, if #donorActors == 0 then 4 else 2)
	for i = 1, orbCount do
		local ang = (i / orbCount) * math.pi * 2
		local cModel = PitRitualPropBuilder.BuildProp("PromotionCrystal", {
			Parent = vfxFolder,
			CFrame = stageCF * CFrame.new(math.cos(ang) * 5.2, 4.2, math.sin(ang) * 5.2),
			Scale = 0.65,
			AccentColor = theme.Secondary,
			Name = "SoulCrystal_" .. i,
		})
		table.insert(orbCrystals, { Model = cModel, Angle = ang, Radius = 5.2, Height = 4.2 + (i % 2) * 0.7, Absorbed = false })
	end

	-- HUD setup
	local oldMaxXP = math.max(1, StatFormulas.GetXPRequiredForNextLevel(oldLevel, heroStars))
	local newMaxXP = math.max(1, StatFormulas.GetXPRequiredForNextLevel(newLevel, heroStars))
	local startRatio = math.clamp((before.XP or 0) / oldMaxXP, 0, 1)
	local endRatio = if leveledUp then 1 else math.clamp((after.XP or 0) / newMaxXP, startRatio, 1)

	local hpStr = PitRitualRules.FormatStatDelta(before.HP or before.Health, after.HP or after.Health)
	local atkStr = PitRitualRules.FormatStatDelta(before.ATK or before.AttackDamage, after.ATK or after.AttackDamage)
	local headline = if leveledUp
		then string.format('Lv. %d  →  <font color="#4ADE80">Lv. %d</font>   ·   +%s EXP', oldLevel, newLevel, PitRitualRules.FormatNumber(xpGained))
		else string.format('Lv. %d   ·   <font color="#7DD3FC">+%s EXP</font>', newLevel, PitRitualRules.FormatNumber(xpGained))

	local hud = buildRitualHud({
		Theme = theme,
		HeroName = heroName,
		OldStars = heroStars,
		NewStars = heroStars,
		Headline = headline,
		StatLines = {
			{ Label = "HP", Value = hpStr },
			{ Label = "ATK", Value = atkStr },
		},
		ShowExpBar = true,
		StartExpRatio = startRatio,
		EndExpRatio = endRatio,
		ExpText = string.format("INFUSING +%s EXP...", PitRitualRules.FormatNumber(xpGained)),
	})
	local restoreGuis = hideGameplayGuis(hud.Gui)
	TweenService:Create(hud.TopBar, TweenInfo.new(0.24), { Position = UDim2.new(0, 0, 0, 0) }):Play()
	TweenService:Create(hud.BottomBar, TweenInfo.new(0.24), { Position = UDim2.new(0, 0, 1, -62) }):Play()

	local skipped, fastForward = false, false
	hud.OnSkip(function() skipped = true end)
	hud.OnTap(function() fastForward = true end)
	local inputConn = UserInputService.InputBegan:Connect(function(input, gp)
		if gp then return end
		if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
			skipped = true
		elseif input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.ButtonA then
			fastForward = true
		end
	end)

	local camera = Workspace.CurrentCamera
	local savedCamType = if camera then camera.CameraType else Enum.CameraType.Custom
	local savedCamCF = if camera then camera.CFrame else CFrame.identity
	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	local targetCamCF = stageCF * CFrame.new(5.5, 4.2, 13.5)
	local camLookAt = stageCF * CFrame.new(0, 3.6, 0)
	local shakeMag = 0

	RunService:BindToRenderStep(PRE_RENDER_NAME, Enum.RenderPriority.Camera.Value - 1, function() end)
	RunService:BindToRenderStep(POST_RENDER_NAME, Enum.RenderPriority.Camera.Value + 12, function()
		if not camera then return end
		local shake = CFrame.identity
		if shakeMag > 0.001 and not reduced then
			shake = CFrame.new((math.random() - 0.5) * shakeMag, (math.random() - 0.5) * shakeMag, 0)
		end
		camera.CFrame = CFrame.lookAt(targetCamCF.Position, camLookAt.Position) * shake
	end)

	local okRun, errRun = pcall(function()
	-- Phase 1: Gathering Essences
	AudioManager.Play2D("RiftMachinePowerUp", 1.02, 0.72)
	UIFeel.Haptic("Charge")
	local gatherDur = if reduced then 0.2 else theme.GatherDuration
	local t = 0
	while t < gatherDur and not skipped and not fastForward do
		local dt = RunService.RenderStepped:Wait()
		t += dt
		local a = math.clamp(t / gatherDur, 0, 1)
		local yaw = math.rad(-20 + a * 28)
		local dist = 12.2 - a * 1.8
		targetCamCF = stageCF * CFrame.new(math.sin(yaw) * dist, 3.6 + a * 0.6, math.cos(yaw) * dist)
		camLookAt = stageCF * CFrame.new(0, 3.2, 0)
		haloModel:PivotTo(stageCF * CFrame.new(0, 6.8 - a * 1.2, -1.2) * CFrame.Angles(0, t * 1.6, 0))
		for _, oc in orbCrystals do
			local ang = oc.Angle + t * 1.4
			oc.Model:PivotTo(stageCF * CFrame.new(math.cos(ang) * oc.Radius, oc.Height + math.sin(t * 3 + oc.Angle) * 0.25, math.sin(ang) * oc.Radius) * CFrame.Angles(0, ang, math.rad(15)))
		end
		recipAnim:Step(dt)
		for _, actor in donorActors do
			if actor.Animator and actor.Rig.Parent then
				actor.Animator:Step(dt)
			end
		end
	end

	-- Phase 2: Donor Soul Convergence & Live EXP Surge
	if not skipped and not fastForward and not reduced then
		AudioManager.Play2D("SummonCharge", 1.06, 0.65)
		local infuseDur = theme.InfuseDuration
		local it = 0
		local recipChestPos = (stageCF * CFrame.new(0, altarTopY + 3.0, 0)).Position
		local beamParts: { Part } = {}
		for _, anchorPos in obeliskAnchors do
			table.insert(beamParts, spawnConduitBeam(vfxFolder, anchorPos, recipChestPos, theme.Secondary, 0.16))
		end

		local totalCount = math.max(1, #donorActors + #orbCrystals)
		local absorbedCount = 0

		while it < infuseDur and not skipped and not fastForward do
			local dt = RunService.RenderStepped:Wait()
			it += dt
			local a = math.clamp(it / infuseDur, 0, 1)
			local yaw = math.rad(8 + a * 42)
			local dist = 10.4 - a * 1.4
			targetCamCF = stageCF * CFrame.new(math.sin(yaw) * dist, 4.2 - a * 0.7, math.cos(yaw) * dist)
			camLookAt = stageCF * CFrame.new(0, 3.2, 0)
			shakeMag = 0.04 + a * 0.10
			haloModel:PivotTo(stageCF * CFrame.new(0, 5.6 - a * 1.0, -1.6) * CFrame.Angles(math.sin(it * 2.5) * 0.15, (gatherDur + it) * (2.5 + a * 4.5), 0))
			recipAnim:Step(dt)
			for _, actor in donorActors do
				if actor.Animator and actor.Rig.Parent then
					actor.Animator:Step(dt)
				end
			end

			-- Spiral donor heroes into crystals and slam into recipient
			for idx, actor in ipairs(donorActors) do
				local triggerAt = ((idx - 1) / math.max(1, #donorActors)) * 0.72
				if a >= triggerAt then
					local localP = math.clamp((a - triggerAt) / 0.26, 0, 1)
					if not actor.Crystal then
						actor.Rig:Destroy()
						actor.Crystal = PitRitualPropBuilder.BuildProp("PromotionCrystal", {
							Parent = vfxFolder,
							CFrame = CFrame.new(actor.OriginPos),
							Scale = 0.78,
							AccentColor = theme.Primary,
							Name = "DonorSoul_" .. idx,
						})
					end
					if localP < 1 and actor.Crystal then
						local spiralAng = localP * math.pi * 2.2 + idx
						local r = (1 - localP ^ 1.5) * 6.0
						local pos = (stageCF * CFrame.new(math.cos(spiralAng) * r, 2.2 + localP * 1.6 + math.sin(localP * math.pi) * 1.5, math.sin(spiralAng) * r)).Position
						actor.Crystal:PivotTo(CFrame.new(pos) * CFrame.Angles(localP * 6, spiralAng, 0))
					elseif not actor.Absorbed then
						actor.Absorbed = true
						absorbedCount += 1
						if actor.Crystal then actor.Crystal:Destroy() end
						AudioManager.Play2D("StarTick", 0.92 + (absorbedCount / totalCount) * 0.45, 0.55)
						UIFeel.Haptic("Tick")
						spawnShockwaveRing(vfxFolder, stageCF * CFrame.new(0, altarTopY + 0.2, 0), theme.Primary, 1.4, 8.8, 0.36)
						recipGlow.FillTransparency = 0.35
					end
				end
			end

			for idx, oc in ipairs(orbCrystals) do
				local triggerAt = 0.15 + ((idx - 1) / math.max(1, #orbCrystals)) * 0.65
				if a >= triggerAt then
					local localP = math.clamp((a - triggerAt) / 0.22, 0, 1)
					if localP < 1 then
						local ang = oc.Angle + it * 4.5 + localP * 4
						local r = oc.Radius * (1 - localP ^ 1.6)
						oc.Model:PivotTo(stageCF * CFrame.new(math.cos(ang) * r, oc.Height + (3.8 - oc.Height) * localP, math.sin(ang) * r) * CFrame.Angles(localP * 5, ang, 0))
					elseif not oc.Absorbed then
						oc.Absorbed = true
						absorbedCount += 1
						oc.Model:Destroy()
						AudioManager.Play2D("LightChimeSparkle", 1.0 + (absorbedCount / totalCount) * 0.3, 0.42)
						UIFeel.Haptic("Tick")
					end
				else
					local ang = oc.Angle + (gatherDur + it) * 2.8
					oc.Model:PivotTo(stageCF * CFrame.new(math.cos(ang) * oc.Radius, oc.Height, math.sin(ang) * oc.Radius) * CFrame.Angles(0, ang, 0))
				end
			end

			recipGlow.FillTransparency = math.min(1, recipGlow.FillTransparency + dt * 2.5)
			if hud.ExpFill then
				local curRatio = startRatio + (endRatio - startRatio) * a
				hud.ExpFill.Size = UDim2.fromScale(math.clamp(curRatio, 0, 1), 1)
			end
		end

		for _, bp in beamParts do
			if bp.Parent then bp:Destroy() end
		end
	end

	-- Clean up any unabsorbed donor visuals
	for _, actor in donorActors do
		if actor.Entity.Parent then actor.Entity:Destroy() end
		if actor.Crystal and actor.Crystal.Parent then actor.Crystal:Destroy() end
	end
	for _, oc in orbCrystals do
		if oc.Model.Parent then oc.Model:Destroy() end
	end

	-- Phase 3: Power Surge & Climax Pose
	if not skipped then
		for _, g in altarGlows do g.Color = theme.Primary end
		for _, g in haloGlows do g.Color = theme.Primary end
		recipGlow.FillTransparency = 1
		recipGlow.OutlineColor = theme.Primary
		recipGlow.OutlineTransparency = 0.68

		hud.FlashScreen(if leveledUp then 0.72 else 0.50, 0.38)
		AudioManager.Play2D("UpgradeSuccess", 1.0, 0.88)
		if leveledUp then
			AudioManager.Play2D("RelicRevealMagic", 1.06, 0.78)
		end
		UIFeel.Haptic(if leveledUp then "Impact" else "Notify")
		if not reduced then
			shakeMag = if leveledUp then 0.28 else 0.16
			spawnSkyBeam(vfxFolder, stageCF * CFrame.new(0, altarTopY, 0), 18, if leveledUp then 1.9 else 1.25, theme.Beam, 0.58)
			spawnShockwaveRing(vfxFolder, stageCF * CFrame.new(0, altarTopY + 0.15, 0), theme.Primary, 2.0, 15.0, 0.62)
			spawnShardExplosion(vfxFolder, stageCF * CFrame.new(0, altarTopY, 0), theme.Primary, theme.Secondary, if leveledUp then 18 else 10)
		end

		recipAnim:PlayAction(if leveledUp then "SummonPose" else "Victory", theme.ClimaxDuration)
		hud.RevealSplash()
		hud.HintLabel.Text = "TAP OR CLICK TO CONTINUE"
		fastForward = false

		local climaxDur = if reduced then 1.1 else theme.ClimaxDuration
		local ct = 0
		local startCam = targetCamCF
		local goalCam = stageCF * CFrame.new(2.0, 3.3, 9.2)
		local goalLook = stageCF * CFrame.new(0, 2.95, 0)
		while ct < climaxDur and not skipped and not (fastForward and ct >= 0.35) do
			local dt = RunService.RenderStepped:Wait()
			ct += dt
			shakeMag = math.max(0, shakeMag - dt * 1.1)
			local ca = if reduced then 1 else math.clamp(ct / 0.35, 0, 1)
			targetCamCF = startCam:Lerp(goalCam, ca)
			camLookAt = camLookAt:Lerp(goalLook, ca)
			haloModel:PivotTo(stageCF * CFrame.new(0, altarTopY + 3.6, -2.2) * CFrame.Angles(math.rad(90), ct * 0.75, 0))
			recipAnim:Step(dt)
			if recipHrp then recipHrp.CFrame = recipBaseCF end
		end
	end
	if skipped or fastForward then
		RunService.RenderStepped:Wait()
	end
	end)
	if not okRun then
		warn("[PitRitualCutscene] PlaySynthesis runtime error:", errRun)
	end

	-- Guaranteed Teardown
	pcall(function() inputConn:Disconnect() end)
	pcall(function() RunService:UnbindFromRenderStep(PRE_RENDER_NAME) end)
	pcall(function() RunService:UnbindFromRenderStep(POST_RENDER_NAME) end)
	if camera then
		camera.CFrame = savedCamCF
		camera.CameraType = savedCamType
	end
	if hud.Gui.Parent then hud.Gui:Destroy() end
	if cc.Parent then cc:Destroy() end
	if vfxFolder.Parent then vfxFolder:Destroy() end
	pcall(restorePit)
	pcall(restoreChar)
	pcall(restoreGuis)

	activeRun = false
	return { Skipped = skipped }
end

--============================================================================
-- CUTSCENE 2: HERO PROMOTION ("CELESTIAL ASCENSION")
--============================================================================

function PitRitualCutscene.PlayPromotion(payload: PromotionPayload): CutsceneResult
	while activeRun do
		task.wait(0.05)
	end
	activeRun = true

	local hero = payload.Hero or {}
	local before = payload.Before or {}
	local after = payload.After or before
	local oldStars = math.clamp(payload.OldStars or hero.Stars or 1, 1, 7)
	local newStars = math.clamp(payload.NewStars or (oldStars + 1), 1, 7)
	local isMirror = payload.IsMirror == true or StatFormulas.IsMirror(hero)
	local heroName = resolveHeroDisplayName(hero)
	local theme = PitRitualRules.ResolvePromotionTheme(newStars, isMirror)
	local crystalCount = PitRitualRules.ComputePromotionCrystalCount(payload.StoneCount)
	local reduced = UIFeel.ReducedMotion()

	local vfxFolder = Instance.new("Folder")
	vfxFolder.Name = "PitPromotionCutsceneVfx"
	vfxFolder.Parent = Workspace

	local stageCF, restorePit = resolveRitualStage(vfxFolder, theme)
	local restoreChar = hideLocalCharacter()

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "PitPromotionCC"
	cc.TintColor = theme.Tint
	cc.Contrast = 0.12
	cc.Saturation = 0.18
	cc.Brightness = -0.04
	cc.Parent = Lighting

	-- Blender-sculpted 3D Altar Pedestal, Dual Astrolabe Gimbal Rings, 6 Conduit Obelisks, Orbiting Promotion Crystals
	local _, altarGlows = PitRitualPropBuilder.BuildProp("AltarPedestal", {
		Parent = vfxFolder,
		CFrame = stageCF,
		Scale = 1.08,
		AccentColor = theme.Primary,
	})
	local haloOuter, haloOuterGlows = PitRitualPropBuilder.BuildProp("AstrolabeHalo", {
		Parent = vfxFolder,
		CFrame = stageCF * CFrame.new(0, 7.6, 0),
		Scale = 1.05,
		AccentColor = theme.Primary,
		Name = "AstrolabeOuter",
	})
	local haloInner, haloInnerGlows = PitRitualPropBuilder.BuildProp("AstrolabeHalo", {
		Parent = vfxFolder,
		CFrame = stageCF * CFrame.new(0, 7.6, 0),
		Scale = 0.72,
		AccentColor = theme.Secondary,
		Name = "AstrolabeInner",
	})

	local obeliskAnchors: { Vector3 } = {}
	for i = 1, 6 do
		local ang = (i / 6) * math.pi * 2
		local obCF = stageCF * CFrame.new(math.cos(ang) * 10.2, 0, math.sin(ang) * 10.2) * CFrame.Angles(0, -ang + math.pi * 0.5, 0)
		PitRitualPropBuilder.BuildProp("ConduitObelisk", {
			Parent = vfxFolder,
			CFrame = obCF,
			Scale = 1.08,
			AccentColor = if i % 2 == 0 then theme.Primary else theme.Secondary,
			Name = "AscensionObelisk_" .. i,
		})
		table.insert(obeliskAnchors, (obCF * CFrame.new(0, 6.75, 0)).Position)
	end

	-- Orbiting Blender 3D Promotion Crystals
	type PromoCrystal = { Model: Model, BaseAngle: number, Radius: number, Height: number, Absorbed: boolean }
	local crystals: { PromoCrystal } = {}
	for i = 1, crystalCount do
		local ang = (i / crystalCount) * math.pi * 2
		local cModel = PitRitualPropBuilder.BuildProp("PromotionCrystal", {
			Parent = vfxFolder,
			CFrame = stageCF * CFrame.new(math.cos(ang) * 5.6, 1.5, math.sin(ang) * 5.6),
			Scale = 0.78,
			AccentColor = if i % 2 == 0 then theme.Primary else theme.Secondary,
			Name = "PromoCrystal_" .. i,
		})
		table.insert(crystals, { Model = cModel, BaseAngle = ang, Radius = 5.6, Height = 2.6 + (i % 3) * 0.85, Absorbed = false })
	end

	-- Hero Rig on the Altar Dais
	local altarTopY = 0.96
	local _, heroRig, heroAnim = buildHeroRigForCutscene(hero, payload.EquippedArtifact, vfxFolder, "PromotionHero")
	local heroHrp = heroRig:FindFirstChild("HumanoidRootPart") :: BasePart?
	local baseGroundCF = stageCF * CFrame.new(0, altarTopY + HeroRigSpec.GROUND_OFFSET, 0) * CFrame.Angles(0, math.pi, 0)
	if heroHrp then heroHrp.CFrame = baseGroundCF end
	heroAnim:ApplyPose(heroAnim:Evaluate())

	local heroGlow = Instance.new("Highlight")
	heroGlow.FillColor = theme.Primary
	heroGlow.OutlineColor = theme.Rim
	heroGlow.FillTransparency = 1
	heroGlow.OutlineTransparency = 0.68
	heroGlow.Parent = heroRig

	-- HUD setup
	local hpStr = PitRitualRules.FormatStatDelta(before.HP or before.Health, after.HP or after.Health)
	local atkStr = PitRitualRules.FormatStatDelta(before.ATK or before.AttackDamage, after.ATK or after.AttackDamage)
	local capStr = if isMirror
		then string.format("%d%% → %d%%", math.round((before.MirrorPercent or 0.5) * 100), math.round((after.MirrorPercent or 0.52) * 100))
		else string.format("Lv.%d → Lv.%d", StatFormulas.GetMaxLevel(oldStars), StatFormulas.GetMaxLevel(newStars))

	local hud = buildRitualHud({
		Theme = theme,
		HeroName = heroName,
		OldStars = oldStars,
		NewStars = newStars,
		Headline = string.format('%s  →  <font color="#4ADE80">%s</font>', string.rep("★", oldStars), string.rep("★", newStars)),
		StatLines = {
			{ Label = if isMirror then "MIRROR" else "CAP", Value = capStr },
			{ Label = "HP", Value = hpStr },
			{ Label = "ATK", Value = atkStr },
		},
		ShowExpBar = false,
	})
	local restoreGuis = hideGameplayGuis(hud.Gui)
	TweenService:Create(hud.TopBar, TweenInfo.new(0.24), { Position = UDim2.new(0, 0, 0, 0) }):Play()
	TweenService:Create(hud.BottomBar, TweenInfo.new(0.24), { Position = UDim2.new(0, 0, 1, -62) }):Play()

	local skipped, fastForward = false, false
	hud.OnSkip(function() skipped = true end)
	hud.OnTap(function() fastForward = true end)
	local inputConn = UserInputService.InputBegan:Connect(function(input, gp)
		if gp then return end
		if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
			skipped = true
		elseif input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.ButtonA then
			fastForward = true
		end
	end)

	local camera = Workspace.CurrentCamera
	local savedCamType = if camera then camera.CameraType else Enum.CameraType.Custom
	local savedCamCF = if camera then camera.CFrame else CFrame.identity
	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	local targetCamCF = stageCF * CFrame.new(-4.8, 3.6, 13.8)
	local camLookAt = stageCF * CFrame.new(0, 3.8, 0)
	local shakeMag = 0

	RunService:BindToRenderStep(PRE_RENDER_NAME, Enum.RenderPriority.Camera.Value - 1, function() end)
	RunService:BindToRenderStep(POST_RENDER_NAME, Enum.RenderPriority.Camera.Value + 12, function()
		if not camera then return end
		local shake = CFrame.identity
		if shakeMag > 0.001 and not reduced then
			shake = CFrame.new((math.random() - 0.5) * shakeMag, (math.random() - 0.5) * shakeMag, 0)
		end
		camera.CFrame = CFrame.lookAt(targetCamCF.Position, camLookAt.Position) * shake
	end)

	local okRun, errRun = pcall(function()
	-- Phase 1: Awakening the Ritual Circle
	AudioManager.Play2D("SummonCharge", 0.96, 0.8)
	AudioManager.Play2D("AuraPowerUp", 1.0, 0.65)
	UIFeel.Haptic("Charge")
	local gatherDur = if reduced then 0.2 else theme.GatherDuration
	local t = 0
	while t < gatherDur and not skipped and not fastForward do
		local dt = RunService.RenderStepped:Wait()
		t += dt
		local a = math.clamp(t / gatherDur, 0, 1)
		local yaw = math.rad(-24 + a * 28)
		local dist = 12.6 - a * 1.8
		targetCamCF = stageCF * CFrame.new(math.sin(yaw) * dist, 3.2 + a * 0.9, math.cos(yaw) * dist)
		camLookAt = stageCF * CFrame.new(0, 3.4 + a * 0.3, 0)

		haloOuter:PivotTo(stageCF * CFrame.new(0, 7.2 - a * 1.4, -1.0) * CFrame.Angles(a * 0.3, t * 1.8, 0))
		haloInner:PivotTo(stageCF * CFrame.new(0, 7.2 - a * 1.4, -1.0) * CFrame.Angles(-a * 0.4, -t * 2.6, a * 0.3))
		for _, c in crystals do
			local ang = c.BaseAngle + t * 2.2
			local h = 1.2 + (c.Height - 1.2) * a
			c.Model:PivotTo(stageCF * CFrame.new(math.cos(ang) * c.Radius, h, math.sin(ang) * c.Radius) * CFrame.Angles(0, ang * 2, math.rad(14)))
		end
		heroAnim:Step(dt)
	end

	-- Phase 2: Levitation & Blender Crystal Fusion
	local beamParts: { Part } = {}
	if not skipped and not fastForward and not reduced then
		local infuseDur = theme.InfuseDuration
		local it = 0
		local levitateMax = 3.2
		for _, anchorPos in obeliskAnchors do
			table.insert(beamParts, spawnConduitBeam(vfxFolder, anchorPos, (stageCF * CFrame.new(0, altarTopY + 4.4, 0)).Position, theme.Primary, 0.18))
		end

		local absorbed = 0
		while it < infuseDur and not skipped and not fastForward do
			local dt = RunService.RenderStepped:Wait()
			it += dt
			local a = math.clamp(it / infuseDur, 0, 1)
			local liftY = levitateMax * (1 - (1 - a) ^ 2)
			local heroY = altarTopY + HeroRigSpec.GROUND_OFFSET + liftY
			if heroHrp then
				heroHrp.CFrame = stageCF * CFrame.new(0, heroY, 0) * CFrame.Angles(0, math.pi, 0)
			end
			-- Retarget obelisk beams to rising hero chest
			local chestPos = (stageCF * CFrame.new(0, heroY + 0.5, 0)).Position
			for bIdx, bp in ipairs(beamParts) do
				local fromP = obeliskAnchors[bIdx]
				local len = math.max(0.2, (chestPos - fromP).Magnitude)
				bp.Size = Vector3.new(0.18 + a * 0.12, 0.18 + a * 0.12, len)
				bp.CFrame = CFrame.lookAt((fromP + chestPos) * 0.5, chestPos)
			end

			local yaw = math.rad(4 + a * 74)
			local dist = 12.0 - a * 2.8
			targetCamCF = stageCF * CFrame.new(math.sin(yaw) * dist, 4.8 + liftY * 0.65, math.cos(yaw) * dist)
			camLookAt = stageCF * CFrame.new(0, heroY + 0.4, 0)
			shakeMag = 0.06 + a * 0.18

			local gimbalCenter = stageCF * CFrame.new(0, heroY + 0.6, 0)
			haloOuter:PivotTo(gimbalCenter * CFrame.Angles(it * 2.2, it * 4.8, it * 1.4))
			haloInner:PivotTo(gimbalCenter * CFrame.Angles(-it * 3.1, -it * 5.6, it * 2.0))

			for idx, c in ipairs(crystals) do
				local triggerAt = ((idx - 1) / math.max(1, crystalCount)) * 0.76
				if a >= triggerAt then
					local lp = math.clamp((a - triggerAt) / 0.22, 0, 1)
					if lp < 1 then
						local ang = c.BaseAngle + (gatherDur + it) * 4.5 + lp * 3.5
						local r = c.Radius * (1 - lp ^ 1.7)
						local cy = c.Height + (heroY + 0.5 - c.Height) * lp
						c.Model:PivotTo(stageCF * CFrame.new(math.cos(ang) * r, cy, math.sin(ang) * r) * CFrame.Angles(lp * 8, ang, 0))
					elseif not c.Absorbed then
						c.Absorbed = true
						absorbed += 1
						c.Model:Destroy()
						AudioManager.Play2D("StarTick", 0.90 + (absorbed / crystalCount) * 0.55, 0.65)
						AudioManager.Play2D("SummonPulse", 0.95 + (absorbed / crystalCount) * 0.35, 0.42)
						UIFeel.Haptic("Tick")
						spawnShockwaveRing(vfxFolder, stageCF * CFrame.new(0, heroY, 0), theme.Primary, 1.0, 9.5, 0.32)
						heroGlow.FillTransparency = math.max(0.1, 0.65 - a * 0.55)
					end
				else
					local ang = c.BaseAngle + (gatherDur + it) * (2.6 + a * 3.0)
					c.Model:PivotTo(stageCF * CFrame.new(math.cos(ang) * c.Radius, c.Height + liftY * 0.5, math.sin(ang) * c.Radius) * CFrame.Angles(0, ang * 2, math.rad(18)))
				end
			end

			heroAnim:Step(dt)
		end

		-- Dramatic 0.14s compression beat right before Supernova!
		if not skipped and not fastForward then
			local bt = 0
			local coreBall = makePart(vfxFolder, "CompressionStar", Vector3.new(2.2, 2.2, 2.2), stageCF * CFrame.new(0, altarTopY + HeroRigSpec.GROUND_OFFSET + levitateMax, 0), Color3.new(1, 1, 1), Enum.Material.Neon, 0.05)
			coreBall.Shape = Enum.PartType.Ball
			heroGlow.FillTransparency = 0.02
			while bt < theme.BreakDuration and not skipped and not fastForward do
				local dt = RunService.RenderStepped:Wait()
				bt += dt
				local k = 1 - math.clamp(bt / theme.BreakDuration, 0, 1) * 0.65
				coreBall.Size = Vector3.one * (2.2 * k)
				heroAnim:Step(dt)
			end
			coreBall:Destroy()
		end
	end

	for _, bp in beamParts do
		if bp.Parent then bp:Destroy() end
	end
	for _, c in crystals do
		if c.Model.Parent then c.Model:Destroy() end
	end

	-- Phase 3: Celestial Supernova Breakthrough & Heroic Landing Pose
	if not skipped then
		for _, g in altarGlows do g.Color = theme.Beam end
		for _, g in haloOuterGlows do g.Color = theme.Primary end
		for _, g in haloInnerGlows do g.Color = theme.Secondary end

		if heroHrp then heroHrp.CFrame = baseGroundCF end
		heroGlow.FillTransparency = 1
		heroGlow.OutlineColor = theme.Primary
		heroGlow.OutlineTransparency = 0.62
		cc.Brightness = 0.04

		hud.FlashScreen(0.82, 0.45)
		AudioManager.Play2D("HeroAscensionTransform", 1.0, 0.92)
		AudioManager.Play2D("SummonBurstJackpot", 1.04, 0.78)
		UIFeel.Haptic("Impact")
		if not reduced then
			shakeMag = 0.40
			spawnSkyBeam(vfxFolder, stageCF * CFrame.new(0, altarTopY, 0), 20, 2.3, theme.Beam, 0.72)
			spawnShockwaveRing(vfxFolder, stageCF * CFrame.new(0, altarTopY + 0.15, 0), theme.Primary, 2.2, 18.0, 0.70)
			spawnShockwaveRing(vfxFolder, stageCF * CFrame.new(0, altarTopY + 1.8, 0), theme.Secondary, 1.5, 13.5, 0.55)
			spawnShardExplosion(vfxFolder, stageCF * CFrame.new(0, altarTopY + 1.0, 0), theme.Primary, theme.Secondary, 24)
		end

		heroAnim:PlayAction("SummonPose", theme.ClimaxDuration)
		hud.RevealSplash()
		hud.HintLabel.Text = "TAP OR CLICK TO CONTINUE"
		fastForward = false

		local climaxDur = if reduced then 1.25 else theme.ClimaxDuration
		local ct = 0
		local startCam = targetCamCF
		local goalCam = stageCF * CFrame.new(2.0, 3.3, 9.2)
		local goalLook = stageCF * CFrame.new(0, 3.0, 0)
		while ct < climaxDur and not skipped and not (fastForward and ct >= 0.4) do
			local dt = RunService.RenderStepped:Wait()
			ct += dt
			shakeMag = math.max(0, shakeMag - dt * 1.15)
			local ca = if reduced then 1 else math.clamp(ct / 0.35, 0, 1)
			targetCamCF = startCam:Lerp(goalCam, ca)
			camLookAt = camLookAt:Lerp(goalLook, ca)

			-- Position dual Astrolabe rings vertically behind the hero like an angelic celestial crown!
			local crownCenter = stageCF * CFrame.new(0, altarTopY + 3.8, -2.3)
			haloOuter:PivotTo(crownCenter * CFrame.Angles(math.rad(90), ct * 0.65, 0))
			haloInner:PivotTo(crownCenter * CFrame.Angles(math.rad(90), -ct * 1.1, 0))

			heroAnim:Step(dt)
			if heroHrp then heroHrp.CFrame = baseGroundCF end
		end
	end
	if skipped or fastForward then
		RunService.RenderStepped:Wait()
	end
	end)
	if not okRun then
		warn("[PitRitualCutscene] PlayPromotion runtime error:", errRun)
	end

	-- Guaranteed Teardown
	pcall(function() inputConn:Disconnect() end)
	pcall(function() RunService:UnbindFromRenderStep(PRE_RENDER_NAME) end)
	pcall(function() RunService:UnbindFromRenderStep(POST_RENDER_NAME) end)
	if camera then
		camera.CFrame = savedCamCF
		camera.CameraType = savedCamType
	end
	if hud.Gui.Parent then hud.Gui:Destroy() end
	if cc.Parent then cc:Destroy() end
	if vfxFolder.Parent then vfxFolder:Destroy() end
	pcall(restorePit)
	pcall(restoreChar)
	pcall(restoreGuis)

	activeRun = false
	return { Skipped = skipped }
end

(_G :: any).PitRitualCutscene = PitRitualCutscene

return PitRitualCutscene
