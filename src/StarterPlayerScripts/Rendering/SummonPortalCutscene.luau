--!strict
-- Client-side 3D Portal Walk-Out & Signature Pose Cutscene for Exalted/Mythical summons and
-- upgraded Robux Premium Packs (Star's Arrival Pack & The Gilded Mirror).

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local HeroCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("HeroCatalog"))
local SummonCutsceneRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("SummonCutsceneRules"))
local GothicFont = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GothicFont"))

local HeroRigFolder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("HeroRig")
local HeroRigSpec = require(HeroRigFolder:WaitForChild("HeroRigSpec"))
local HeroAnimator = require(HeroRigFolder:WaitForChild("HeroAnimator"))
local HeroLoadout = require(HeroRigFolder:WaitForChild("HeroLoadout"))
local HeroRegistry = require(HeroRigFolder:WaitForChild("HeroRegistry"))

local AudioManager = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("AudioManager"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIFeel"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))
local PortalEffectController = require(script.Parent:WaitForChild("PortalEffectController"))
local MusicController = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("MusicController"))

local LocalPlayer = Players.LocalPlayer

local PRE_RENDER_NAME = "SummonPortalCutscenePre"
local POST_RENDER_NAME = "SummonPortalCutscenePost"
local POCKET_ORIGIN = Vector3.new(0, 4500, 0)

local MIRROR_HERO_IDS: { [string]: boolean } = {
	hero_isabelle = true,
	hero_nyx = true,
	hero_caspian = true,
	hero_seraphine = true,
	hero_rook = true,
}

export type PlayOptions = {
	PackKind: string?,
	BannerId: string?,
	IsNew: boolean?,
	ShowSkip: boolean?,
	-- docs/summon-ceremony-plan.md §3: FULL (first-discovery shot list), GLIMPSE (breach + pose, no walk) or POSE
	-- (a repeat, quicker). Nil keeps the original breach / walk / pose.
	Arrival: ("FULL" | "GLIMPSE" | "POSE")?,
}

export type PlayResult = {
	Skipped: boolean,
}

local SummonPortalCutscene = {}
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
	w.Material = material or Enum.Material.Glass
	w.Transparency = transparency or 0.15
	w.Anchored = true
	w.CanCollide = false
	w.CanTouch = false
	w.CanQuery = false
	w.Massless = true
	w.CastShadow = false
	w.TopSurface = Enum.SurfaceType.Smooth
	w.BottomSurface = Enum.SurfaceType.Smooth
	w.Parent = parent
	return w
end

local function findPlayerPlot(): Model?
	local plots = Workspace:FindFirstChild("WaitingRoomPlots")
	if not plots then
		return nil
	end
	for _, plot in plots:GetChildren() do
		if plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == LocalPlayer.UserId then
			return plot
		end
	end
	return nil
end

local function createSanctumStage(parentFolder: Folder, theme: SummonCutsceneRules.CutsceneTheme): (CFrame, Model?)
	local stage = Instance.new("Model")
	stage.Name = "AstralSanctumStage"
	stage.Parent = parentFolder

	local baseCF = CFrame.new(POCKET_ORIGIN)
	-- Obsidian-gilt plinth matching Building_Summoning front courtyard (+Z forward).
	makePart(stage, "PlinthFloor", Vector3.new(24, 2, 26), baseCF * CFrame.new(0, 1, 5), Color3.fromRGB(16, 15, 22), Enum.Material.Slate, 0)
	makePart(stage, "TrimLeft", Vector3.new(0.6, 0.35, 22), baseCF * CFrame.new(-7.5, 2.15, 5), theme.Primary, Enum.Material.Metal, 0)
	makePart(stage, "TrimRight", Vector3.new(0.6, 0.35, 22), baseCF * CFrame.new(7.5, 2.15, 5), theme.Primary, Enum.Material.Metal, 0)
	makePart(stage, "RuneCarpet", Vector3.new(5.6, 0.08, 12.5), baseCF * CFrame.new(0, 2.04, 3.8), theme.PortalCore, Enum.Material.Neon, 0.55)

	local portalClone: Model? = nil
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local plotFacilities = assets and assets:FindFirstChild("PlotFacilities")
	local prefab = plotFacilities and plotFacilities:FindFirstChild("SummoningPortal")
	if prefab and prefab:IsA("Model") then
		portalClone = prefab:Clone()
		portalClone.Parent = stage
		local pr = portalClone:FindFirstChild("PrimaryRoot", true)
		if pr and pr:IsA("BasePart") then
			local delta = (baseCF * CFrame.new(0, 1.0, 0)) * pr.CFrame:Inverse()
			for _, d in portalClone:GetDescendants() do
				if d:IsA("BasePart") then
					d.CFrame = delta * d.CFrame
					d.Anchored = true
					d.CanCollide = false
				end
			end
		else
			portalClone:PivotTo(baseCF * CFrame.new(0, 1.0, 0))
		end
	else
		-- Minimal neo-gothic arch fallback when PlotFacilities prefab is absent.
		makePart(stage, "ArchLeft", Vector3.new(1.8, 13, 1.8), baseCF * CFrame.new(-5.2, 8.5, 0), Color3.fromRGB(28, 25, 36), Enum.Material.Cobblestone, 0)
		makePart(stage, "ArchRight", Vector3.new(1.8, 13, 1.8), baseCF * CFrame.new(5.2, 8.5, 0), Color3.fromRGB(28, 25, 36), Enum.Material.Cobblestone, 0)
		makePart(stage, "ArchTop", Vector3.new(12.2, 2.0, 2.0), baseCF * CFrame.new(0, 15.2, 0), Color3.fromRGB(32, 28, 42), Enum.Material.Cobblestone, 0)
		makePart(stage, "ArchCore", Vector3.new(8.4, 12.0, 0.4), baseCF * CFrame.new(0, 8.2, -0.2), theme.PortalCore, Enum.Material.Neon, 0.25)
	end

	return baseCF, portalClone
end

local function resolveStage(): (CFrame, Model?, (() -> ())?)
	if not HubPresence.InTower() then
		local plot = findPlayerPlot()
		local building = plot and plot:FindFirstChild("Building_Summoning", true)
		if building and building:IsA("Model") then
			local root = building:FindFirstChild("PrimaryRoot", true)
			if root and root:IsA("BasePart") then
				return root.CFrame * CFrame.new(0, -1.0, 0), building, nil
			end
			return building:GetPivot() * CFrame.new(0, -1.0, 0), building, nil
		end
	end
	return CFrame.new(POCKET_ORIGIN), nil, nil
end

local function samplePlinthY(centerCF: CFrame, z: number, portal: Model?, stageParent: Instance?): number
	local filter: { Instance } = {}
	if portal then table.insert(filter, portal) end
	if stageParent then table.insert(filter, stageParent) end
	if #filter == 0 then
		return 2.0
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = filter
	local origin = (centerCF * CFrame.new(0, 4.4, z)).Position
	local result = Workspace:Raycast(origin, centerCF.UpVector * -8.0, params)
	if result then
		local localHit = centerCF:PointToObjectSpace(result.Position)
		if localHit.Y >= 0.4 and localHit.Y <= 3.6 then
			return localHit.Y
		end
	end
	return 2.0
end

local function computeHeroRootCF(centerCF: CFrame, groundY: number, z: number): CFrame
	-- Building_Summoning faces +Z into the courtyard; HeroRig faces -Z, so rotate yaw by math.pi.
	return centerCF * CFrame.new(0, groundY + HeroRigSpec.GROUND_OFFSET, z) * CFrame.Angles(0, math.pi, 0)
end

local function hideLocalCharacter(): () -> ()
	local character = LocalPlayer.Character
	if not character then
		return function() end
	end
	local saved: { { Inst: Instance, Trans: number } } = {}
	for _, desc in character:GetDescendants() do
		if desc:IsA("BasePart") or desc:IsA("Decal") or desc:IsA("Texture") then
			local inst = desc :: any
			table.insert(saved, { Inst = desc, Trans = inst.LocalTransparencyModifier })
			inst.LocalTransparencyModifier = 1
		end
	end
	return function()
		for _, entry in saved do
			if entry.Inst.Parent then
				local inst = entry.Inst :: any
				inst.LocalTransparencyModifier = entry.Trans
			end
		end
	end
end

-- FULL arrivals open over the Master's shoulder: a stand-in copy of the local character (the real one stays where it
-- is, hidden, so nothing moves on the server) placed on the runway's near end, facing the portal.
local function buildMasterStandIn(parentFolder: Folder, cf: CFrame): Model?
	local character = LocalPlayer.Character
	if not character then
		return nil
	end
	local wasArchivable = character.Archivable
	character.Archivable = true
	local ok, copy = pcall(function() return character:Clone() end)
	character.Archivable = wasArchivable
	if not ok or not copy then
		return nil
	end
	for _, d in copy:GetDescendants() do
		if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("Sound") or d:IsA("ProximityPrompt") or d:IsA("BillboardGui") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.LocalTransparencyModifier = 0
		end
	end
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	copy.Name = "MasterStandIn"
	copy.Parent = parentFolder
	pcall(function() copy:PivotTo(cf) end)
	return copy
end

-- Rim-lit "eyes only" for the FULL breach: two small neon points welded to the hero's head.
local function addSilhouetteEyes(rig: Model, color: Color3): { BasePart }
	local head = rig:FindFirstChild("Head", true)
	local eyes: { BasePart } = {}
	if not head or not head:IsA("BasePart") then
		return eyes
	end
	for _, side in { -1, 1 } do
		local eye = Instance.new("Part")
		eye.Name = "SilhouetteEye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.new(0.16, 0.12, 0.12)
		eye.Material = Enum.Material.Neon
		eye.Color = color
		eye.CanCollide, eye.CanQuery, eye.CanTouch, eye.Massless, eye.CastShadow = false, false, false, true, false
		eye.Anchored = false
		eye.CFrame = head.CFrame * CFrame.new(side * head.Size.X * 0.18, head.Size.Y * 0.08, -head.Size.Z * 0.5)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = eye
		weld.Parent = eye
		eye.Parent = rig
		table.insert(eyes, eye)
	end
	return eyes
end

local function buildCutsceneHeroRig(heroId: string, weaponType: string, rarity: number, theme: SummonCutsceneRules.CutsceneTheme, parentFolder: Folder): (Model, Model, any)
	local entityModel = Instance.new("Model")
	entityModel.Name = "CutsceneHeroEntity"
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
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local heroes = assets and assets:FindFirstChild("Heroes")
		local tpl = heroes and heroes:FindFirstChild(heroId)
		if tpl and tpl:IsA("Model") then
			rig = tpl:Clone()
		end
	end
	assert(rig, "[SummonPortalCutscene] Unable to build HeroRig for " .. tostring(heroId))
	rig:SetAttribute("HeroId", heroId)
	rig.Parent = entityModel

	HeroLoadout.Equip(entityModel, rig, nil, weaponType, rarity)

	for _, desc in rig:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = true
		end
	end

	if MIRROR_HERO_IDS[heroId] or theme.Mode == "GILDED_MIRROR" then
		CollectionService:AddTag(entityModel, "MirrorHero")
	end

	local animator = HeroAnimator.new(rig, { HeroId = heroId, WeaponType = weaponType })
	animator:SetLocomotion("Idle")
	return entityModel, rig, animator
end

local function addBeamPillar(folder: Folder, cf: CFrame, height: number, radius: number, color: Color3, transparency: number): Part
	local cyl = makePart(
		folder,
		"SkyPillar",
		Vector3.new(height, radius * 2, radius * 2),
		cf * CFrame.new(0, height * 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)),
		color,
		Enum.Material.Neon,
		transparency
	)
	cyl.Shape = Enum.PartType.Cylinder
	return cyl
end

local function spawnFootstepRipple(folder: Folder, pos: Vector3, upVec: Vector3, color: Color3)
	local ring = makePart(folder, "StepRipple", Vector3.new(0.08, 0.8, 0.8), CFrame.lookAlong(pos + upVec * 0.06, upVec) * CFrame.Angles(0, math.rad(90), 0), color, Enum.Material.Neon, 0.25)
	ring.Shape = Enum.PartType.Cylinder
	TweenService:Create(ring, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.04, 4.2, 4.2),
		Transparency = 1,
	}):Play()
	task.delay(0.48, function()
		if ring.Parent then ring:Destroy() end
	end)
end

local function spawnArchetypePoseVfx(
	folder: Folder,
	centerCF: CFrame,
	groundY: number,
	z: number,
	vfxStyle: string,
	theme: SummonCutsceneRules.CutsceneTheme,
	reduced: boolean
)
	local baseCF = centerCF * CFrame.new(0, groundY, z)
	if vfxStyle == "BASTION" then
		-- Vanguard: rising translucent shield-wall barrier + bastion ring
		local wall = makePart(folder, "VanguardBastionWall", Vector3.new(5.8, 4.2, 0.28), baseCF * CFrame.new(0, 1.8, 1.4), theme.Primary, Enum.Material.ForceField, 0.15)
		local trim = makePart(folder, "VanguardBastionTrim", Vector3.new(6.1, 0.26, 0.42), baseCF * CFrame.new(0, 3.9, 1.4), theme.Rim, Enum.Material.Neon, 0.1)
		if not reduced then
			wall.Size = Vector3.new(4.2, 0.4, 0.28)
			TweenService:Create(wall, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Size = Vector3.new(5.8, 4.2, 0.28),
				CFrame = baseCF * CFrame.new(0, 2.2, 1.6),
			}):Play()
			TweenService:Create(trim, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				CFrame = baseCF * CFrame.new(0, 4.3, 1.6),
			}):Play()
		end
	elseif vfxStyle == "TWIN_SLASH" then
		-- Striker: twin crossed diagonal X-slash blades sweeping forward
		for idx, ang in ipairs({ 38, -38 }) do
			local slash = makePart(folder, "StrikerSlash" .. idx, Vector3.new(0.24, 5.4, 0.55), baseCF * CFrame.new(0, 2.3, 0.8) * CFrame.Angles(0, 0, math.rad(ang)), theme.Secondary, Enum.Material.Neon, 0.08)
			if not reduced then
				TweenService:Create(slash, TweenInfo.new(0.55, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					CFrame = baseCF * CFrame.new(0, 2.3, 2.3) * CFrame.Angles(0, 0, math.rad(ang)),
					Size = Vector3.new(0.16, 6.6, 0.28),
					Transparency = 0.72,
				}):Play()
			end
		end
	elseif vfxStyle == "STAR_ARROW" then
		-- Marksman: astral arrow beam extending along the draw line + wind ring
		local shaft = makePart(folder, "MarksmanArrowBeam", Vector3.new(0.22, 0.22, 7.5), baseCF * CFrame.new(-0.3, 4.0, 2.6) * CFrame.Angles(math.rad(-12), math.rad(28), 0), theme.Secondary, Enum.Material.Neon, 0.1)
		local wind = makePart(folder, "MarksmanWindRing", Vector3.new(0.14, 3.2, 3.2), baseCF * CFrame.new(-0.2, 3.8, 1.5) * CFrame.Angles(0, math.rad(62), 0), theme.Primary, Enum.Material.Neon, 0.25)
		wind.Shape = Enum.PartType.Cylinder
		if not reduced then
			TweenService:Create(shaft, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.14, 0.14, 12.0),
				Transparency = 0.55,
			}):Play()
			TweenService:Create(wind, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.08, 6.0, 6.0),
				Transparency = 0.88,
			}):Play()
		end
	elseif vfxStyle == "EARTH_SLAM" then
		-- Berserker: radial volcanic ground fissures + erupting stone shards
		for i = 1, 6 do
			local ang = (i / 6) * math.pi * 2
			local dx, dz = math.cos(ang), math.sin(ang)
			local fissure = makePart(folder, "BerserkerFissure" .. i, Vector3.new(0.32, 0.14, 3.8), baseCF * CFrame.new(dx * 2.2, 0.08, dz * 2.2) * CFrame.Angles(0, -ang + math.pi * 0.5, 0), theme.Primary, Enum.Material.Neon, 0.1)
			local shard = makePart(folder, "BerserkerShard" .. i, Vector3.new(0.65, 2.1, 0.65), baseCF * CFrame.new(dx * 2.6, 0.8, dz * 2.6) * CFrame.Angles(dz * 0.4, ang, -dx * 0.4), theme.Secondary, Enum.Material.Neon, 0.2)
			if not reduced then
				TweenService:Create(fissure, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = Vector3.new(0.24, 0.12, 6.4),
					Transparency = 0.65,
				}):Play()
				TweenService:Create(shard, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
					Size = Vector3.new(0.55, 2.9, 0.55),
					CFrame = baseCF * CFrame.new(dx * 3.1, 1.4, dz * 3.1) * CFrame.Angles(dz * 0.48, ang, -dx * 0.48),
				}):Play()
			end
		end
	elseif vfxStyle == "ARCANE_ORBIT" then
		-- Scholar: dual tilted arcane rings + floating focus orb while levitating
		local r1 = makePart(folder, "ScholarArcaneRing1", Vector3.new(0.16, 6.2, 6.2), baseCF * CFrame.new(0, 4.3, 0.2) * CFrame.Angles(math.rad(68), math.rad(16), 0), theme.Primary, Enum.Material.Neon, 0.22)
		r1.Shape = Enum.PartType.Cylinder
		local r2 = makePart(folder, "ScholarArcaneRing2", Vector3.new(0.14, 5.2, 5.2), baseCF * CFrame.new(0, 4.3, 0.2) * CFrame.Angles(math.rad(112), math.rad(-18), 0), theme.Secondary, Enum.Material.Neon, 0.22)
		r2.Shape = Enum.PartType.Cylinder
		local orb = makePart(folder, "ScholarFocusOrb", Vector3.new(1.05, 1.05, 1.05), baseCF * CFrame.new(-1.1, 5.2, 0.9), theme.Rim, Enum.Material.Neon, 0.08)
		orb.Shape = Enum.PartType.Ball
		if not reduced then
			TweenService:Create(r1, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				CFrame = baseCF * CFrame.new(0, 4.5, 0.2) * CFrame.Angles(math.rad(76), math.rad(160), 0),
			}):Play()
			TweenService:Create(r2, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				CFrame = baseCF * CFrame.new(0, 4.5, 0.2) * CFrame.Angles(math.rad(104), math.rad(-160), 0),
			}):Play()
		end
	elseif vfxStyle == "SANCTUARY_HALO" then
		-- Healer: overhead angelic sanctuary halo + rising blessing pillars
		local halo = makePart(folder, "HealerHalo", Vector3.new(0.18, 4.4, 4.4), baseCF * CFrame.new(0, 6.4, 0) * CFrame.Angles(0, 0, math.rad(90)), theme.Primary, Enum.Material.Neon, 0.15)
		halo.Shape = Enum.PartType.Cylinder
		for i = 1, 3 do
			local ang = (i / 3) * math.pi * 2
			local pillar = makePart(folder, "SanctuaryPillar" .. i, Vector3.new(9.0, 0.45, 0.45), baseCF * CFrame.new(math.cos(ang) * 2.5, 4.5, math.sin(ang) * 2.5) * CFrame.Angles(0, 0, math.rad(90)), theme.Secondary, Enum.Material.Neon, 0.45)
			pillar.Shape = Enum.PartType.Cylinder
			if not reduced then
				TweenService:Create(pillar, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = Vector3.new(14.0, 0.3, 0.3),
					Transparency = 0.78,
				}):Play()
			end
		end
	end
end

local function buildCutsceneHud(theme: SummonCutsceneRules.CutsceneTheme, displayName: string, rarity: number, isNew: boolean, showSkip: boolean, archSubtitle: string?): {
	Gui: ScreenGui,
	TopBar: Frame,
	BottomBar: Frame,
	SplashCard: Frame,
	SkipBtn: TextButton,
	HintLabel: TextLabel,
	StarRow: Frame,
	RevealSplash: () -> (),
	OnSkip: (cb: () -> ()) -> (),
	OnTap: (cb: () -> ()) -> (),
}
	local playerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local existing = playerGui:FindFirstChild("SummonCutsceneHud")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "SummonCutsceneHud"
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 98
	gui.Parent = playerGui

	local topBar = Instance.new("Frame")
	topBar.Name = "LetterboxTop"
	topBar.Size = UDim2.new(1, 0, 0, 56)
	topBar.Position = UDim2.new(0, 0, 0, -56)
	topBar.BackgroundColor3 = Color3.fromRGB(10, 9, 14)
	topBar.BorderSizePixel = 0
	topBar.ZIndex = 5
	topBar.Parent = gui

	local topTrim = Instance.new("Frame")
	topTrim.Size = UDim2.new(1, 0, 0, 2)
	topTrim.Position = UDim2.new(0, 0, 1, -2)
	topTrim.BackgroundColor3 = theme.Primary
	topTrim.BorderSizePixel = 0
	topTrim.Parent = topBar

	local bottomBar = Instance.new("Frame")
	bottomBar.Name = "LetterboxBottom"
	bottomBar.Size = UDim2.new(1, 0, 0, 64)
	bottomBar.Position = UDim2.new(0, 0, 1, 0)
	bottomBar.BackgroundColor3 = Color3.fromRGB(10, 9, 14)
	bottomBar.BorderSizePixel = 0
	bottomBar.ZIndex = 5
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
	tapCatcher.Parent = gui

	local skipBtn = Instance.new("TextButton")
	skipBtn.Name = "SkipButton"
	skipBtn.Size = UDim2.fromOffset(104, 34)
	skipBtn.Position = UDim2.new(1, -24, 1, -15)
	skipBtn.AnchorPoint = Vector2.new(1, 1)
	skipBtn.BackgroundColor3 = Color3.fromRGB(24, 20, 32)
	skipBtn.Text = "SKIP »"
	skipBtn.TextColor3 = Color3.fromRGB(248, 240, 220)
	skipBtn.Font = Enum.Font.GothamBold
	skipBtn.TextSize = 13
	skipBtn.Visible = showSkip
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
	hintLabel.Size = UDim2.fromOffset(280, 24)
	hintLabel.Position = UDim2.new(0.5, 0, 1, -18)
	hintLabel.AnchorPoint = Vector2.new(0.5, 1)
	hintLabel.BackgroundTransparency = 1
	hintLabel.Font = Enum.Font.GothamSemibold
	hintLabel.TextSize = 12
	hintLabel.TextColor3 = Color3.fromRGB(210, 202, 186)
	hintLabel.Text = "TAP TO FAST-FORWARD"
	hintLabel.ZIndex = 10
	hintLabel.Parent = gui

	local splashCard = Instance.new("Frame")
	splashCard.Name = "SplashCard"
	splashCard.Size = UDim2.fromOffset(520, 144)
	splashCard.Position = UDim2.new(0.5, -24, 1, -82)
	splashCard.AnchorPoint = Vector2.new(0.5, 1)
	splashCard.BackgroundColor3 = Color3.fromRGB(16, 14, 22)
	splashCard.BackgroundTransparency = 0.08
	splashCard.Visible = false
	splashCard.ZIndex = 9
	splashCard.Parent = gui
	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 10)
	cardCorner.Parent = splashCard
	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = theme.Primary
	cardStroke.Thickness = 2
	cardStroke.Parent = splashCard

	local eyebrow = Instance.new("TextLabel")
	eyebrow.Size = UDim2.new(1, -36, 0, 20)
	eyebrow.Position = UDim2.fromOffset(18, 12)
	eyebrow.BackgroundTransparency = 1
	eyebrow.TextXAlignment = Enum.TextXAlignment.Left
	eyebrow.Font = Enum.Font.GothamBold
	eyebrow.TextSize = 12
	eyebrow.TextColor3 = theme.Primary
	eyebrow.Text = theme.Eyebrow
	eyebrow.ZIndex = 10
	eyebrow.Parent = splashCard

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Size = UDim2.new(1, -150, 0, 42)
	nameLbl.Position = UDim2.fromOffset(18, 32)
	nameLbl.BackgroundTransparency = 1
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.Font = GothicFont.Title or Enum.Font.Fantasy
	nameLbl.TextSize = 32
	nameLbl.TextScaled = false
	nameLbl.TextColor3 = Color3.fromRGB(252, 246, 232)
	nameLbl.Text = displayName
	nameLbl.ZIndex = 10
	nameLbl.Parent = splashCard

	local tierLbl = Instance.new("TextLabel")
	tierLbl.Size = UDim2.fromOffset(132, 24)
	tierLbl.Position = UDim2.new(1, -16, 0, 14)
	tierLbl.AnchorPoint = Vector2.new(1, 0)
	tierLbl.BackgroundColor3 = theme.Primary
	tierLbl.BackgroundTransparency = 0.12
	tierLbl.Font = Enum.Font.GothamBold
	tierLbl.TextSize = 11
	tierLbl.TextColor3 = Color3.fromRGB(16, 12, 18)
	tierLbl.Text = theme.TierLabel
	tierLbl.ZIndex = 10
	tierLbl.Parent = splashCard
	local tierCorner = Instance.new("UICorner")
	tierCorner.CornerRadius = UDim.new(0, 6)
	tierCorner.Parent = tierLbl

	if isNew then
		local newBadge = Instance.new("TextLabel")
		newBadge.Size = UDim2.fromOffset(66, 22)
		newBadge.Position = UDim2.new(1, -16, 0, 44)
		newBadge.AnchorPoint = Vector2.new(1, 0)
		newBadge.BackgroundColor3 = theme.Secondary
		newBadge.Font = Enum.Font.GothamBold
		newBadge.TextSize = 12
		newBadge.TextColor3 = Color3.fromRGB(16, 12, 18)
		newBadge.Text = "NEW!"
		newBadge.ZIndex = 10
		newBadge.Parent = splashCard
		local newCorner = Instance.new("UICorner")
		newCorner.CornerRadius = UDim.new(0, 6)
		newCorner.Parent = newBadge
	end

	local archLbl = Instance.new("TextLabel")
	archLbl.Size = UDim2.new(1, -150, 0, 18)
	archLbl.Position = UDim2.fromOffset(18, 76)
	archLbl.BackgroundTransparency = 1
	archLbl.TextXAlignment = Enum.TextXAlignment.Left
	archLbl.Font = Enum.Font.GothamBold
	archLbl.TextSize = 12
	archLbl.TextColor3 = theme.Secondary
	archLbl.Text = archSubtitle or ""
	archLbl.ZIndex = 10
	archLbl.Parent = splashCard

	local starRow = Instance.new("Frame")
	starRow.Size = UDim2.new(1, -36, 0, 32)
	starRow.Position = UDim2.fromOffset(18, 98)
	starRow.BackgroundTransparency = 1
	starRow.ZIndex = 10
	starRow.Parent = splashCard
	local starLayout = Instance.new("UIListLayout")
	starLayout.FillDirection = Enum.FillDirection.Horizontal
	starLayout.Padding = UDim.new(0, 4)
	starLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	starLayout.Parent = starRow

	local starCount = math.clamp(rarity, 1, 11)
	for i = 1, starCount do
		local st = Instance.new("TextLabel")
		st.Size = UDim2.fromOffset(22, 26)
		st.BackgroundTransparency = 1
		st.Font = Enum.Font.GothamBold
		st.TextSize = 22
		st.TextColor3 = theme.Primary
		st.Text = "★"
		st.TextTransparency = 1
		st.ZIndex = 10
		st.Parent = starRow
	end

	local function revealSplash()
		if splashCard.Visible then return end
		splashCard.Visible = true
		splashCard.Position = UDim2.new(0.5, -24, 1, -60)
		TweenService:Create(splashCard, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.5, 0, 1, -82),
		}):Play()
		local idx = 0
		for _, child in starRow:GetChildren() do
			if child:IsA("TextLabel") then
				idx += 1
				local d = (idx - 1) * 0.04
				task.delay(d, function()
					if child.Parent then
						TweenService:Create(child, TweenInfo.new(0.18), { TextTransparency = 0 }):Play()
					end
				end)
			end
		end
	end

	return {
		Gui = gui,
		TopBar = topBar,
		BottomBar = bottomBar,
		SplashCard = splashCard,
		SkipBtn = skipBtn,
		HintLabel = hintLabel,
		StarRow = starRow,
		RevealSplash = revealSplash,
		OnSkip = function(cb: () -> ())
			skipBtn.Activated:Connect(cb)
		end,
		OnTap = function(cb: () -> ())
			tapCatcher.Activated:Connect(cb)
		end,
	}
end

function SummonPortalCutscene.Play(heroItem: any, options: PlayOptions?): PlayResult
	while activeRun do
		task.wait(0.05)
	end
	activeRun = true

	local opts: PlayOptions = options or {}
	local heroId = if type(heroItem) == "table" and type(heroItem.TemplateId) == "string"
		then heroItem.TemplateId
		else (if type(heroItem) == "string" then heroItem else "hero_astrea")
	local seed = HeroCatalog.Seeds[heroId]
	local rarity = if type(heroItem) == "table" and type(heroItem.Rarity) == "number"
		then heroItem.Rarity
		elseif seed and type(seed.Rarity) == "number" then seed.Rarity
		else 6
	local displayName = if type(heroItem) == "table" and type(heroItem.DisplayName) == "string"
		then heroItem.DisplayName
		elseif seed and type(seed.DisplayName) == "string" then seed.DisplayName
		else heroId
	local archetype, weaponType = SummonCutsceneRules.ResolveArchetypeAndWeapon(heroItem, seed)
	local archPres = SummonCutsceneRules.ResolveArchetypePresentation(archetype)
	local isNew = opts.IsNew == true or (type(heroItem) == "table" and heroItem.IsNew == true)
	local theme = SummonCutsceneRules.ResolveCutsceneTheme(rarity, opts.PackKind or opts.BannerId, isNew)
	local reduced = UIFeel.ReducedMotion()
	local arrival = opts.Arrival
	local timing = arrival and SummonCutsceneRules.ARRIVAL_TIMINGS[arrival]
	local isFull = arrival == "FULL"
	-- The hub music ducks for the whole cinematic; a FULL arrival plays the showcase theme under it.
	MusicController.Duck()
	local stopShowcase = if isFull then MusicController.PlayOverlay("SummonShowcaseTheme") else nil

	local vfxFolder = Instance.new("Folder")
	vfxFolder.Name = "SummonPortalCutsceneVfx"
	vfxFolder.Parent = Workspace

	local centerCF, portalModel = resolveStage()
	if not portalModel then
		centerCF, portalModel = createSanctumStage(vfxFolder, theme)
	end
	local groundY = samplePlinthY(centerCF, 3.0, portalModel, vfxFolder)

	if portalModel then
		PortalEffectController.SetState(portalModel, "Active", reduced)
		pcall(function()
			PortalEffectController.TriggerSummonBurst(portalModel, rarity)
		end)
	end

	local restoreChar = hideLocalCharacter()
	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(true)
	end

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "SummonCutsceneCC"
	cc.Parent = Lighting

	local entityModel, rig, animator = buildCutsceneHeroRig(heroId, weaponType, rarity, theme, vfxFolder)
	local hrp = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		hrp.CFrame = computeHeroRootCF(centerCF, groundY, -0.8)
	end
	HeroAnimator.ApplyStaticPose(rig, animator:Evaluate())

	local silhouette = Instance.new("Highlight")
	-- FULL: a dark figure with a rim of light and only the eyes lit. Otherwise the portal-coloured silhouette.
	silhouette.FillColor = if isFull then Color3.fromRGB(8, 6, 14) else theme.PortalCore
	silhouette.OutlineColor = theme.Rim
	silhouette.FillTransparency = if reduced then 1 else 0.05
	silhouette.OutlineTransparency = if reduced then 1 else (if isFull then 0 else 0.25)
	silhouette.Parent = rig
	local eyes = if isFull and not reduced then addSilhouetteEyes(rig, theme.Rim) else {}
	local function clearEyes()
		for _, eye in eyes do
			if eye.Parent then eye:Destroy() end
		end
		table.clear(eyes)
	end
	-- FULL shot 1: the Master stands on the runway's near end, back to the camera, facing the portal.
	local masterStandIn: Model? = nil
	if isFull then
		local masterPos = (centerCF * CFrame.new(0, groundY + 3.0, 11.5)).Position
		local facing = (centerCF * CFrame.new(0, groundY + 3.0, 0)).Position
		masterStandIn = buildMasterStandIn(vfxFolder, CFrame.lookAt(masterPos, facing))
	end

	-- ShowSkip = false (single pulls, Legendary+ arrivals in a 10x) also locks the Escape key.
	local canSkip = opts.ShowSkip ~= false
	local hud = buildCutsceneHud(theme, displayName, rarity, isNew, canSkip, archPres.SplashSubtitle)
	TweenService:Create(hud.TopBar, TweenInfo.new(0.25), { Position = UDim2.new(0, 0, 0, 0) }):Play()
	TweenService:Create(hud.BottomBar, TweenInfo.new(0.25), { Position = UDim2.new(0, 0, 1, -64) }):Play()

	local skipped = false
	local fastForward = false
	hud.OnSkip(function()
		skipped = true
	end)
	hud.OnTap(function()
		fastForward = true
	end)
	local inputConn = UserInputService.InputBegan:Connect(function(input, gp)
		if gp then return end
		if input.KeyCode == Enum.KeyCode.Escape and canSkip then
			skipped = true
		elseif input.KeyCode == Enum.KeyCode.Space then
			fastForward = true
		end
	end)

	-- Set-piece construction per theme.mode
	local astrolabeRings: { Part } = {}
	local mirrorPane: Part? = nil
	local mirrorFrameParts: { Part } = {}
	local mirrorCrackParts: { Part } = {}
	local meteorTask: thread? = nil

	-- Plinth magic circle
	local sigilDisc = makePart(vfxFolder, "PlinthSigil", Vector3.new(0.1, 7.6, 7.6), centerCF * CFrame.new(0, groundY + 0.05, 5.0) * CFrame.Angles(0, 0, math.rad(90)), theme.Primary, Enum.Material.Neon, 0.52)
	sigilDisc.Shape = Enum.PartType.Cylinder

	if theme.Mode == "LEGENDARY" or theme.Mode == "MYTHICAL" or theme.Mode == "STAR_PACK" then
		addBeamPillar(vfxFolder, centerCF * CFrame.new(-4.8, groundY, 2.2), 26, 0.45, theme.Primary, 0.35)
		addBeamPillar(vfxFolder, centerCF * CFrame.new(4.8, groundY, 2.2), 26, 0.45, theme.Primary, 0.35)
	end
	if theme.Mode == "MYTHICAL" then
		addBeamPillar(vfxFolder, centerCF * CFrame.new(0, groundY, 0.2), 180, 1.85, theme.Secondary, 0.45)
		cc.TintColor = Color3.fromRGB(255, 224, 230)
		cc.Saturation = 0.22
	elseif theme.Mode == "STAR_PACK" then
		cc.TintColor = Color3.fromRGB(218, 228, 255)
		cc.Brightness = -0.06
		addBeamPillar(vfxFolder, centerCF * CFrame.new(0, groundY, 0.4), 190, 2.0, theme.Primary, 0.42)
		makePart(vfxFolder, "StarlightCarpet", Vector3.new(4.8, 0.06, 10.5), centerCF * CFrame.new(0, groundY + 0.03, 3.4), theme.Primary, Enum.Material.Neon, 0.48)
		for idx, rad in ipairs({ 7.2, 5.8, 4.4 }) do
			local ring = makePart(vfxFolder, "Astrolabe" .. idx, Vector3.new(0.24, rad * 2, rad * 2), centerCF * CFrame.new(0, groundY + 6.5, 0.6), theme.Primary, Enum.Material.Neon, 0.28)
			ring.Shape = Enum.PartType.Cylinder
			table.insert(astrolabeRings, ring)
		end
		if not reduced then
			meteorTask = task.spawn(function()
				for m = 1, 8 do
					if skipped then break end
					local startP = (centerCF * CFrame.new((m % 2 == 0 and 1 or -1) * (10 + m * 2), 28 + m * 2, 16)).Position
					local endP = (centerCF * CFrame.new(math.sin(m * 1.9) * 3.5, groundY + 4.5, 0.4)).Position
					local star = makePart(vfxFolder, "ShootingStar" .. m, Vector3.new(0.7, 0.7, 2.8), CFrame.lookAt(startP, endP), if m % 2 == 0 then theme.Primary else theme.Secondary, Enum.Material.Neon, 0)
					TweenService:Create(star, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
						CFrame = CFrame.lookAt(endP, endP + (endP - startP)),
						Transparency = 0.9,
					}):Play()
					task.delay(0.48, function()
						if star.Parent then star:Destroy() end
					end)
					task.wait(0.16)
				end
			end)
		end
	elseif theme.Mode == "GILDED_MIRROR" then
		cc.TintColor = Color3.fromRGB(255, 232, 240)
		cc.Contrast = 0.14
		makePart(vfxFolder, "MirrorRunway", Vector3.new(4.6, 0.05, 10.2), centerCF * CFrame.new(0, groundY + 0.03, 3.5), theme.Primary, Enum.Material.Glass, 0.2)
		-- 16-stud ornate gilded mirror positioned at z = 0.4
		mirrorPane = makePart(vfxFolder, "MirrorPane", Vector3.new(7.8, 14.0, 0.22), centerCF * CFrame.new(0, groundY + 7.2, 0.4), Color3.fromRGB(220, 236, 255), Enum.Material.Glass, 0.22)
		table.insert(mirrorFrameParts, makePart(vfxFolder, "MirrorTop", Vector3.new(9.2, 1.1, 0.65), centerCF * CFrame.new(0, groundY + 14.5, 0.4), theme.Primary, Enum.Material.Metal, 0))
		table.insert(mirrorFrameParts, makePart(vfxFolder, "MirrorLeft", Vector3.new(0.9, 14.5, 0.65), centerCF * CFrame.new(-4.3, groundY + 7.2, 0.4), theme.Primary, Enum.Material.Metal, 0))
		table.insert(mirrorFrameParts, makePart(vfxFolder, "MirrorRight", Vector3.new(0.9, 14.5, 0.65), centerCF * CFrame.new(4.3, groundY + 7.2, 0.4), theme.Primary, Enum.Material.Metal, 0))
	end

	local camera = Workspace.CurrentCamera
	local targetCamCF = centerCF * CFrame.new(3.6, groundY + 2.8, 12.2)
	local camLookAt = centerCF * CFrame.new(0, groundY + 4.4, 0.2)
	local shakeMag = 0
	local poseDone = false
	local poseHitTriggered = false

	RunService:BindToRenderStep(PRE_RENDER_NAME, Enum.RenderPriority.Camera.Value - 1, function() end)
	RunService:BindToRenderStep(POST_RENDER_NAME, Enum.RenderPriority.Camera.Value + 12, function()
		if not camera then return end
		local shake = CFrame.identity
		if shakeMag > 0.001 and not reduced then
			shake = CFrame.new((math.random() - 0.5) * shakeMag, (math.random() - 0.5) * shakeMag, 0)
		end
		camera.CFrame = CFrame.lookAt(targetCamCF.Position, camLookAt.Position) * shake
	end)

	local mirrorShattered = false
	local function shatterMirror()
		if mirrorShattered then return end
		mirrorShattered = true
		AudioManager.Play2D("MirrorShatterEmp", 1.0, 0.85)
		if mirrorPane then mirrorPane:Destroy() mirrorPane = nil end
		for _, cp in mirrorCrackParts do
			if cp.Parent then cp:Destroy() end
		end
		for _, fp in mirrorFrameParts do
			TweenService:Create(fp, TweenInfo.new(0.35), { Transparency = 1 }):Play()
		end
		if not reduced then
			for i = 1, 36 do
				local ox = (math.random() - 0.5) * 7.2
				local oy = groundY + 1.2 + math.random() * 12.2
				local shard = makeWedge(vfxFolder, "Shard" .. i, Vector3.new(0.18, 0.7 + math.random() * 1.0, 0.7 + math.random() * 0.9), centerCF * CFrame.new(ox, oy, 0.4), if i % 4 == 0 then theme.Primary else Color3.fromRGB(225, 240, 255), Enum.Material.Glass, 0.12)
				local flyTo = (centerCF * CFrame.new(ox * 2.4, oy + (math.random() - 0.35) * 6.0, 5.5 + math.random() * 8.0)).Position
				local spin = CFrame.Angles(math.random() * 5, math.random() * 5, math.random() * 5)
				TweenService:Create(shard, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					CFrame = CFrame.new(flyTo) * spin,
					Transparency = 1,
				}):Play()
			end
		end
	end

	local function triggerPoseHit()
		if poseHitTriggered then return end
		poseHitTriggered = true
		AudioManager.Play2D(if theme.IsPremium then "SummonJackpotWoah" else "SummonBurstJackpot", 1.0, 0.85)
		if heroId == "hero_rook" then
			entityModel:SetAttribute("FrenzyUntil", os.clock() + 3.0)
		end
		if not reduced then
			shakeMag = 0.42
		end
		spawnFootstepRipple(vfxFolder, (centerCF * CFrame.new(0, groundY + 0.05, 5.0)).Position, centerCF.UpVector, theme.Secondary)
		spawnArchetypePoseVfx(vfxFolder, centerCF, groundY, 5.0, archPres.VfxStyle, theme, reduced)
		hud.RevealSplash()
		if isFull then
			-- FULL: the hero's epithet under the name card.
			local epithet = Instance.new("TextLabel")
			epithet.Name = "Epithet"
			epithet.AnchorPoint = Vector2.new(0.5, 1)
			epithet.Position = UDim2.new(0.5, 0, 1, -236)
			epithet.Size = UDim2.new(0.8, 0, 0, 30)
			epithet.BackgroundTransparency = 1
			epithet.Font = Enum.Font.GothamMedium
			epithet.TextSize = 20
			epithet.TextColor3 = theme.Rim
			epithet.TextStrokeTransparency = 0.4
			epithet.Text = "“" .. HeroCatalog.Epithet(heroId) .. "”"
			epithet.TextTransparency = 1
			epithet.ZIndex = 12
			epithet.Parent = hud.Gui
			TweenService:Create(epithet, TweenInfo.new(0.5), { TextTransparency = 0 }):Play()
		end
	end

	-- Phase 1: Breach (0 -> 0.65s)
	AudioManager.Play2D("SummonCharge", 1.0, 0.8)
	local phaseT = 0
	local breachDur = if reduced then 0.25 elseif timing then timing.Breach else SummonCutsceneRules.BREACH_DURATION
	if isFull and not reduced then
		-- A rising sound under the long breach.
		task.delay(breachDur * 0.45, function() AudioManager.Play2D("SummonCharge", 1.15, 0.7) end)
		task.delay(breachDur * 0.8, function() AudioManager.Play2D("SummonPulse", 1.3, 0.6) end)
	end
	local crackedSpawned = false
	while phaseT < breachDur and not skipped and not fastForward do
		local dt = RunService.RenderStepped:Wait()
		phaseT += dt
		local alpha = math.clamp(phaseT / breachDur, 0, 1)
		for idx, ring in astrolabeRings do
			ring.CFrame = centerCF * CFrame.new(0, groundY + 6.5, 0.6) * CFrame.Angles(phaseT * idx * 0.9, phaseT * 1.4, phaseT * 0.7)
		end
		if theme.Mode == "GILDED_MIRROR" and not crackedSpawned and alpha >= 0.4 then
			crackedSpawned = true
			for k = 1, 6 do
				local crack = makePart(vfxFolder, "Crack" .. k, Vector3.new(0.1, 7.5, 0.28), centerCF * CFrame.new(0, groundY + 7.2, 0.55) * CFrame.Angles(0, 0, k * math.pi / 6), theme.Secondary, Enum.Material.Neon, 0.1)
				table.insert(mirrorCrackParts, crack)
			end
		end
		if isFull and masterStandIn then
			-- Over the Master's shoulder, pushing in slowly on the silhouette in the portal.
			targetCamCF = centerCF * CFrame.new(1.7 - alpha * 0.4, groundY + 5.4, 15.6 - alpha * 1.2)
			camLookAt = centerCF * CFrame.new(0, groundY + 4.6, 0)
		else
			targetCamCF = (centerCF * CFrame.new(3.6 - alpha * 0.6, groundY + 2.8, 12.2 - alpha * 1.0))
			camLookAt = centerCF * CFrame.new(0, groundY + 4.4, 0.2)
		end
	end
	if theme.Mode == "GILDED_MIRROR" then
		shatterMirror()
	end

	-- Phase 2: Portal Walk-Out (z = -0.8 -> z = 5.0 over 1.60s)
	local walkDur = if timing then timing.Walk else theme.WalkDuration
	local noWalk = reduced or walkDur <= 0
	local currentZ = if noWalk then 5.0 else -0.8
	if noWalk and not skipped then
		-- GLIMPSE / POSE: the hero is already through; the silhouette burns off as the breach ends.
		clearEyes()
		if not reduced then
			TweenService:Create(silhouette, TweenInfo.new(0.35), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
		end
	end
	if not skipped and not fastForward and not noWalk then
		animator:SetLocomotion("Move")
		local walkT = 0
		local nextStepAt = 0.28
		while walkT < walkDur and not skipped and not fastForward do
			local dt = RunService.RenderStepped:Wait()
			walkT += dt
			local alpha = math.clamp(walkT / walkDur, 0, 1)
			currentZ = -0.8 + (5.0 - (-0.8)) * alpha
			if walkT >= nextStepAt then
				nextStepAt += 0.36
				AudioManager.Play2D("LightChimeSparkle", 0.95 + alpha * 0.18, 0.45)
				spawnFootstepRipple(vfxFolder, (centerCF * CFrame.new(0, groundY + 0.04, currentZ)).Position, centerCF.UpVector, theme.Primary)
			end
			local silFade = math.clamp((currentZ - 0.3) / 1.4, 0, 1)
			silhouette.FillTransparency = silFade
			silhouette.OutlineTransparency = if isFull then silFade else math.max(silFade, 0.2)
			if silFade >= 0.95 then clearEyes() end

			if hrp then
				hrp.CFrame = computeHeroRootCF(centerCF, groundY, currentZ)
			end
			animator:Step(dt, 0.88)
			HeroAnimator.ApplyStaticPose(rig, animator:Evaluate())

			for idx, ring in astrolabeRings do
				ring.CFrame = centerCF * CFrame.new(0, groundY + 6.5, 0.6) * CFrame.Angles((breachDur + walkT) * idx * 0.9, (breachDur + walkT) * 1.4, 0)
			end
			if isFull then
				-- A low tracking shot on the feet and the weapon.
				targetCamCF = centerCF * CFrame.new(2.6, groundY + 1.1, currentZ + 3.8)
				camLookAt = centerCF * CFrame.new(-0.2, groundY + 1.4, currentZ)
			else
				targetCamCF = centerCF * CFrame.new(3.0 - alpha * 1.2, groundY + 3.2 + alpha * 0.5, currentZ + 7.4 - alpha * 1.4)
				camLookAt = centerCF * CFrame.new(0, groundY + 3.6, currentZ)
			end
		end
	end

	-- Snap to podium center for Phase 3: SummonPose & Climax Splash
	if not skipped then
		currentZ = 5.0
		silhouette.FillTransparency = 1
		silhouette.OutlineTransparency = 1
		clearEyes()
		if hrp then
			hrp.CFrame = computeHeroRootCF(centerCF, groundY, currentZ)
		end
		animator:SetLocomotion("Idle")
		animator.OnMarker = function(markerName: string)
			if markerName == "PoseHit" then
				triggerPoseHit()
			end
		end
		local poseLength = if timing then timing.Pose else theme.PoseDuration
		animator:PlayAction("SummonPose", poseLength)
		hud.HintLabel.Text = "TAP OR CLICK TO CONTINUE"

		local poseT = 0
		local poseDur = if fastForward or reduced then 1.05 else poseLength
		if fastForward or reduced then
			-- Jump right onto climax showcase
			if not reduced then
				animator:Step(poseLength * 0.46)
			end
			triggerPoseHit()
		end
		fastForward = false
		local startCam = targetCamCF
		local startLook = camLookAt
		local goalCam = centerCF * CFrame.new(archPres.CameraOffset[1], groundY + archPres.CameraOffset[2], archPres.CameraOffset[3])
		local goalLook = centerCF * CFrame.new(archPres.LookOffset[1], groundY + archPres.LookOffset[2], archPres.LookOffset[3])
		while poseT < poseDur and not skipped and not (fastForward and poseHitTriggered) do
			local dt = RunService.RenderStepped:Wait()
			poseT += dt
			shakeMag = math.max(0, shakeMag - dt * 1.4)
			animator:Step(dt)
			if hrp then
				hrp.CFrame = computeHeroRootCF(centerCF, groundY, currentZ)
			end
			HeroAnimator.ApplyStaticPose(rig, animator:Evaluate())
			if poseT >= poseLength * 0.48 then
				triggerPoseHit()
			end
			local camAlpha = if fastForward or reduced then 1 else math.clamp(poseT / 0.28, 0, 1)
			targetCamCF = startCam:Lerp(goalCam, camAlpha)
			camLookAt = startLook:Lerp(goalLook, camAlpha)
		end
		poseDone = true

		-- FULL shot 5, the contract beat: the hero pledges to the Master (HeroClips "Pledge", per weapon). A side shot
		-- frames both of them.
		if isFull and timing and timing.Pledge > 0 and not skipped and not reduced then
			local pledged = false
			animator.OnMarker = function(markerName: string)
				if markerName == "PledgeHit" and not pledged then
					pledged = true
					AudioManager.Play2D("LightChimeSparkle", 0.8, 0.7)
					spawnFootstepRipple(vfxFolder, (centerCF * CFrame.new(0, groundY + 0.05, currentZ)).Position, centerCF.UpVector, theme.Rim)
				end
			end
			animator:PlayAction("Pledge", timing.Pledge)
			hud.HintLabel.Text = "TAP OR CLICK TO CONTINUE"
			fastForward = false
			local pledgeT = 0
			local sideCam = centerCF * CFrame.new(9.5, groundY + 3.4, (currentZ + 11.5) * 0.5 + 1.0)
			local sideLook = centerCF * CFrame.new(0, groundY + 2.6, (currentZ + 11.5) * 0.5)
			local fromCam, fromLook = targetCamCF, camLookAt
			while pledgeT < timing.Pledge and not skipped and not fastForward do
				local dt = RunService.RenderStepped:Wait()
				pledgeT += dt
				animator:Step(dt)
				if hrp then
					hrp.CFrame = computeHeroRootCF(centerCF, groundY, currentZ)
				end
				HeroAnimator.ApplyStaticPose(rig, animator:Evaluate())
				local a = math.clamp(pledgeT / 0.45, 0, 1)
				targetCamCF = fromCam:Lerp(sideCam, a)
				camLookAt = fromLook:Lerp(sideLook, a)
			end
		end
	end

	if not poseDone and not skipped then
		hud.RevealSplash()
	end

	-- Clean teardown
	if stopShowcase then stopShowcase() end
	MusicController.Unduck()
	clearEyes()
	inputConn:Disconnect()
	RunService:UnbindFromRenderStep(PRE_RENDER_NAME)
	RunService:UnbindFromRenderStep(POST_RENDER_NAME)
	if meteorTask then
		pcall(task.cancel, meteorTask)
	end
	if portalModel and portalModel.Name == "Building_Summoning" then
		PortalEffectController.SetState(portalModel, "Closed", true)
	end
	if hud.Gui.Parent then hud.Gui:Destroy() end
	if cc.Parent then cc:Destroy() end
	if vfxFolder.Parent then vfxFolder:Destroy() end
	restoreChar()
	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(false)
	end

	activeRun = false
	return { Skipped = skipped }
end

function SummonPortalCutscene.PreviewHero(heroId: string, packKind: string?, isNew: boolean?, arrival: ("FULL" | "GLIMPSE" | "POSE")?): PlayResult
	local seed = HeroCatalog.Seeds[heroId]
	local archetype, weaponType = SummonCutsceneRules.ResolveArchetypeAndWeapon(nil, seed)
	return SummonPortalCutscene.Play({
		TemplateId = heroId,
		DisplayName = if seed then seed.DisplayName else heroId,
		Rarity = if seed then seed.Rarity else 6,
		Archetype = archetype,
		WeaponType = weaponType,
		IsNew = isNew == true,
	}, {
		PackKind = packKind or "NORMAL",
		IsNew = isNew == true,
		Arrival = arrival,
		ShowSkip = true,
	})
end

(_G :: any).SummonPortalCutscene = SummonPortalCutscene

return SummonPortalCutscene
