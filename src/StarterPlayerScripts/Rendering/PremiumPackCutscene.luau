--!strict
-- Orchestrates upgraded cutscenes for all Robux Premium Packs and Spark claims:
--   * Star's Arrival Pack & The Gilded Mirror -> upgraded SummonReveal + SummonPortalCutscene
--   * The Gilded Anvil & Anvil Spark         -> 3D Sovereign Forge & Gildforged Weapon Ascension + SummonReveal
--   * Gems / Gold / BattlePass / AutoRoll    -> 3D Sovereign Treasury Fountain & Crest Reveal

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local ArtifactCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local WeaponModelBuilder = require(ReplicatedStorage:WaitForChild("Assets"):WaitForChild("WeaponModelBuilder"))
local SummonCutsceneRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("SummonCutsceneRules"))
local GothicFont = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GothicFont"))

local AudioManager = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("AudioManager"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIFeel"))
local SummonReveal = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("SummonReveal"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))

local LocalPlayer = Players.LocalPlayer

local FORGE_PRE_RENDER = "PremiumForgeCutscenePre"
local FORGE_POST_RENDER = "PremiumForgeCutscenePost"
local TREASURY_PRE_RENDER = "PremiumTreasuryCutscenePre"
local TREASURY_POST_RENDER = "PremiumTreasuryCutscenePost"

export type RevealPayload = {
	EventId: string?,
	OfferId: string?,
	PackKind: string,
	BannerId: string?,
	Label: string?,
	SubLabel: string?,
	CurrencyKind: string?,
	CurrencyAmount: number?,
	Items: { any }?,
	NewUUIDs: { [string]: boolean }?,
	FocusType: string?,
}

local PremiumPackCutscene = {}

local queue: { RevealPayload } = {}
local seenEventIds: { [string]: boolean } = {}
local processing = false
local dedicatedReveal: any = nil

local function getDedicatedReveal(): any
	if dedicatedReveal then
		return dedicatedReveal
	end
	local playerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local gui = playerGui:FindFirstChild("PremiumPackRevealGui") :: ScreenGui?
	if not gui then
		gui = Instance.new("ScreenGui")
		gui.Name = "PremiumPackRevealGui"
		gui.IgnoreGuiInset = true
		gui.ScreenInsets = Enum.ScreenInsets.None
		gui.DisplayOrder = 96
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.ResetOnSpawn = false
		gui.Enabled = false
		gui:SetAttribute("DedicatedRevealGui", true)
		gui.Parent = playerGui
	end
	dedicatedReveal = SummonReveal.new(gui)
	return dedicatedReveal
end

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

local function findPlayerBlacksmith(): Model?
	if HubPresence.InTower() then
		return nil
	end
	local plots = Workspace:FindFirstChild("WaitingRoomPlots")
	if not plots then return nil end
	for _, plot in plots:GetChildren() do
		if plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == LocalPlayer.UserId then
			local smith = plot:FindFirstChild("Building_Blacksmith", true)
			if smith and smith:IsA("Model") then
				return smith
			end
		end
	end
	return nil
end

local function resolveAnvilStage(): (CFrame, boolean)
	local smith = findPlayerBlacksmith()
	if smith then
		local face = smith:FindFirstChild("AnvilFace", true)
		if face and face:IsA("BasePart") then
			-- Face toward +Z courtyard/camera
			return CFrame.new(face.Position) * CFrame.Angles(0, math.pi, 0), false
		end
		local root = smith:FindFirstChild("PrimaryRoot", true)
		if root and root:IsA("BasePart") then
			return root.CFrame * CFrame.new(-11.5, 3.62, 5.2) * CFrame.Angles(0, math.pi, 0), false
		end
		return smith:GetPivot() * CFrame.new(0, 3.5, 4.0), false
	end
	return CFrame.new(250, 4500, 0), true
end

local function hideLocalCharacter(): () -> ()
	local character = LocalPlayer.Character
	if not character then return function() end end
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

local function createLetterboxHud(name: string, accent: Color3, eyebrowText: string, titleText: string, subtitleText: string, isNew: boolean): {
	Gui: ScreenGui,
	TitleLabel: TextLabel,
	SubLabel: TextLabel,
	Card: Frame,
	ShowCard: () -> (),
	OnSkip: (cb: () -> ()) -> (),
	OnTap: (cb: () -> ()) -> (),
}
	local playerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local old = playerGui:FindFirstChild(name)
	if old then old:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 98
	gui.Parent = playerGui

	local topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, 0, 0, 56)
	topBar.BackgroundColor3 = Color3.fromRGB(10, 9, 14)
	topBar.BorderSizePixel = 0
	topBar.ZIndex = 5
	topBar.Parent = gui
	local topLine = Instance.new("Frame")
	topLine.Size = UDim2.new(1, 0, 0, 2)
	topLine.Position = UDim2.new(0, 0, 1, -2)
	topLine.BackgroundColor3 = accent
	topLine.BorderSizePixel = 0
	topLine.Parent = topBar

	local bottomBar = Instance.new("Frame")
	bottomBar.Size = UDim2.new(1, 0, 0, 64)
	bottomBar.Position = UDim2.new(0, 0, 1, -64)
	bottomBar.BackgroundColor3 = Color3.fromRGB(10, 9, 14)
	bottomBar.BorderSizePixel = 0
	bottomBar.ZIndex = 5
	bottomBar.Parent = gui
	local bottomLine = Instance.new("Frame")
	bottomLine.Size = UDim2.new(1, 0, 0, 2)
	bottomLine.BackgroundColor3 = accent
	bottomLine.BorderSizePixel = 0
	bottomLine.Parent = bottomBar

	local tapBtn = Instance.new("TextButton")
	tapBtn.Size = UDim2.fromScale(1, 1)
	tapBtn.BackgroundTransparency = 1
	tapBtn.Text = ""
	tapBtn.AutoButtonColor = false
	tapBtn.ZIndex = 2
	tapBtn.Parent = gui

	local skipBtn = Instance.new("TextButton")
	skipBtn.Size = UDim2.fromOffset(104, 34)
	skipBtn.Position = UDim2.new(1, -24, 1, -15)
	skipBtn.AnchorPoint = Vector2.new(1, 1)
	skipBtn.BackgroundColor3 = Color3.fromRGB(24, 20, 32)
	skipBtn.Text = "SKIP »"
	skipBtn.TextColor3 = Color3.fromRGB(250, 244, 224)
	skipBtn.Font = Enum.Font.GothamBold
	skipBtn.TextSize = 13
	skipBtn.ZIndex = 12
	skipBtn.Parent = gui
	local skCorner = Instance.new("UICorner")
	skCorner.CornerRadius = UDim.new(0, 8)
	skCorner.Parent = skipBtn
	local skStroke = Instance.new("UIStroke")
	skStroke.Color = accent
	skStroke.Thickness = 1.4
	skStroke.Parent = skipBtn

	local card = Instance.new("Frame")
	card.Size = UDim2.fromOffset(540, 118)
	card.Position = UDim2.new(0.5, 0, 1, -74)
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.BackgroundColor3 = Color3.fromRGB(16, 14, 22)
	card.BackgroundTransparency = 0.08
	card.Visible = false
	card.ZIndex = 9
	card.Parent = gui
	local cCorner = Instance.new("UICorner")
	cCorner.CornerRadius = UDim.new(0, 10)
	cCorner.Parent = card
	local cStroke = Instance.new("UIStroke")
	cStroke.Color = accent
	cStroke.Thickness = 2
	cStroke.Parent = card

	local eye = Instance.new("TextLabel")
	eye.Size = UDim2.new(1, -36, 0, 20)
	eye.Position = UDim2.fromOffset(18, 12)
	eye.BackgroundTransparency = 1
	eye.TextXAlignment = Enum.TextXAlignment.Left
	eye.Font = Enum.Font.GothamBold
	eye.TextSize = 12
	eye.TextColor3 = accent
	eye.Text = eyebrowText
	eye.ZIndex = 10
	eye.Parent = card

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Size = UDim2.new(1, -110, 0, 44)
	titleLbl.Position = UDim2.fromOffset(18, 34)
	titleLbl.BackgroundTransparency = 1
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Font = GothicFont.Title or Enum.Font.Fantasy
	titleLbl.TextSize = 32
	titleLbl.TextColor3 = Color3.fromRGB(252, 246, 232)
	titleLbl.Text = titleText
	titleLbl.ZIndex = 10
	titleLbl.Parent = card

	local subLbl = Instance.new("TextLabel")
	subLbl.Size = UDim2.new(1, -36, 0, 24)
	subLbl.Position = UDim2.fromOffset(18, 82)
	subLbl.BackgroundTransparency = 1
	subLbl.TextXAlignment = Enum.TextXAlignment.Left
	subLbl.Font = Enum.Font.GothamSemibold
	subLbl.TextSize = 14
	subLbl.TextColor3 = Color3.fromRGB(224, 212, 186)
	subLbl.Text = subtitleText
	subLbl.ZIndex = 10
	subLbl.Parent = card

	if isNew then
		local nb = Instance.new("TextLabel")
		nb.Size = UDim2.fromOffset(68, 24)
		nb.Position = UDim2.new(1, -18, 0, 16)
		nb.AnchorPoint = Vector2.new(1, 0)
		nb.BackgroundColor3 = accent
		nb.Font = Enum.Font.GothamBold
		nb.TextSize = 12
		nb.TextColor3 = Color3.fromRGB(16, 12, 18)
		nb.Text = "NEW!"
		nb.ZIndex = 10
		nb.Parent = card
		local nbCorner = Instance.new("UICorner")
		nbCorner.CornerRadius = UDim.new(0, 6)
		nbCorner.Parent = nb
	end

	return {
		Gui = gui,
		TitleLabel = titleLbl,
		SubLabel = subLbl,
		Card = card,
		ShowCard = function()
			if card.Visible then return end
			card.Visible = true
			card.Position = UDim2.new(0.5, 0, 1, -52)
			TweenService:Create(card, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Position = UDim2.new(0.5, 0, 1, -80),
			}):Play()
		end,
		OnSkip = function(cb: () -> ())
			skipBtn.Activated:Connect(cb)
		end,
		OnTap = function(cb: () -> ())
			tapBtn.Activated:Connect(cb)
		end,
	}
end

local function playGildedAnvilForge(showcaseArt: any, payload: RevealPayload)
	local theme = SummonCutsceneRules.ResolveCutsceneTheme(8, payload.PackKind)
	local reduced = UIFeel.ReducedMotion()
	local templateId = if type(showcaseArt) == "table" and type(showcaseArt.TemplateId) == "string"
		then showcaseArt.TemplateId
		else "art_gild_dawnwarden_oath"
	local seed = ArtifactCatalog.Seeds[templateId]
	local displayName = if type(showcaseArt) == "table" and type(showcaseArt.DisplayName) == "string"
		then showcaseArt.DisplayName
		elseif seed and type(seed.DisplayName) == "string" then seed.DisplayName
		else "Gildforged Relic"
	local weaponType = if type(showcaseArt) == "table" and type(showcaseArt.Type) == "string"
		then showcaseArt.Type
		elseif seed and type(seed.Type) == "string" then seed.Type
		else "SWORD_SHIELD"
	local isNew = type(payload.NewUUIDs) == "table" and type(showcaseArt) == "table" and type(showcaseArt.UUID) == "string" and payload.NewUUIDs[showcaseArt.UUID] == true

	local anvilCF, needsStage = resolveAnvilStage()
	local vfxFolder = Instance.new("Folder")
	vfxFolder.Name = "GildedAnvilCutsceneVfx"
	vfxFolder.Parent = Workspace

	if needsStage then
		makePart(vfxFolder, "ForgePlinth", Vector3.new(20, 1.5, 20), anvilCF * CFrame.new(0, -1.5, 0), Color3.fromRGB(16, 14, 20), Enum.Material.Slate, 0)
		makePart(vfxFolder, "AnvilBlock", Vector3.new(3.8, 1.8, 2.2), anvilCF * CFrame.new(0, -0.2, 0), Color3.fromRGB(40, 36, 48), Enum.Material.Metal, 0)
		makePart(vfxFolder, "AnvilGoldTrim", Vector3.new(4.1, 0.28, 2.4), anvilCF * CFrame.new(0, 0.6, 0), theme.Primary, Enum.Material.Metal, 0)
	end

	-- Floor seal ring & sky pillar
	local seal = makePart(vfxFolder, "ForgeFloorSeal", Vector3.new(0.12, 9.5, 9.5), anvilCF * CFrame.new(0, -0.6, 0) * CFrame.Angles(0, 0, math.rad(90)), theme.Primary, Enum.Material.Neon, 0.45)
	seal.Shape = Enum.PartType.Cylinder

	-- Spectral Gilded Hammer poised high above the anvil
	local hammerHead = makePart(vfxFolder, "SpectralHammerHead", Vector3.new(2.2, 1.9, 4.4), anvilCF * CFrame.new(0, 11.5, 0), theme.Primary, Enum.Material.Neon, if reduced then 1 else 0.15)
	local hammerHandle = makePart(vfxFolder, "SpectralHammerHandle", Vector3.new(0.45, 5.2, 0.45), anvilCF * CFrame.new(0, 14.2, 0), theme.Rim, Enum.Material.Neon, if reduced then 1 else 0.25)

	-- Actual 3D Gildforged weapon (Band-6 live animated model + GildedAnvilFx sigil)
	local weaponModel = WeaponModelBuilder.CloneOrBuildPrefab(templateId)
	if weaponModel then
		weaponModel.Name = "ShowcaseGildforgedWeapon"
		weaponModel:SetAttribute("GildTemplateId", templateId)
		weaponModel:SetAttribute("GildElement", weaponType)
		for _, desc in weaponModel:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.Massless = true
			end
		end
		weaponModel:PivotTo(anvilCF * CFrame.new(0, 2.8, 0))
		weaponModel.Parent = vfxFolder
		CollectionService:AddTag(weaponModel, "GildforgedWeapon")
	end

	local restoreChar = hideLocalCharacter()
	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(true)
	end

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "GildedAnvilCC"
	cc.TintColor = Color3.fromRGB(255, 242, 214)
	cc.Contrast = 0.12
	cc.Parent = Lighting

	local hud = createLetterboxHud(
		"GildedAnvilCutsceneHud",
		theme.Primary,
		theme.Eyebrow,
		displayName,
		string.format("%s · GILDFORGED RELIC", weaponType),
		isNew
	)

	local skipped = false
	local fastForward = false
	hud.OnSkip(function() skipped = true end)
	hud.OnTap(function() fastForward = true end)
	local inp = UserInputService.InputBegan:Connect(function(i, gp)
		if gp then return end
		if i.KeyCode == Enum.KeyCode.Escape then skipped = true elseif i.KeyCode == Enum.KeyCode.Space then fastForward = true end
	end)

	local cam = Workspace.CurrentCamera
	local camPos = (anvilCF * CFrame.new(3.2, 3.8, 9.2)).Position
	local lookPos = (anvilCF * CFrame.new(0, 2.2, 0)).Position
	local shake = 0

	RunService:BindToRenderStep(FORGE_PRE_RENDER, Enum.RenderPriority.Camera.Value - 1, function() end)
	RunService:BindToRenderStep(FORGE_POST_RENDER, Enum.RenderPriority.Camera.Value + 12, function()
		if not cam then return end
		local off = if shake > 0.001 and not reduced then Vector3.new((math.random() - 0.5) * shake, (math.random() - 0.5) * shake, 0) else Vector3.zero
		cam.CFrame = CFrame.lookAt(camPos + off, lookPos)
	end)

	-- Strike phase
	AudioManager.Play2D("ForgePowerUp", 1.0, 0.78)
	if not reduced and not skipped and not fastForward then
		TweenService:Create(hammerHead, TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = anvilCF * CFrame.new(0, 2.2, 0),
		}):Play()
		TweenService:Create(hammerHandle, TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = anvilCF * CFrame.new(0, 4.9, 0),
		}):Play()
		local t = 0
		while t < 0.45 and not skipped and not fastForward do
			t += RunService.RenderStepped:Wait()
		end
	end

	if not skipped then
		AudioManager.Play2D("ForgeHammer", 1.0, 0.9)
		hammerHead.Transparency = 1
		hammerHandle.Transparency = 1
		if not reduced then
			shake = 0.5
			local shock = makePart(vfxFolder, "MoltenShock", Vector3.new(0.2, 2.0, 2.0), anvilCF * CFrame.new(0, 1.0, 0) * CFrame.Angles(0, 0, math.rad(90)), theme.Secondary, Enum.Material.Neon, 0.1)
			shock.Shape = Enum.PartType.Cylinder
			TweenService:Create(shock, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.08, 18, 18),
				Transparency = 1,
			}):Play()
			for s = 1, 14 do
				local ang = (s / 14) * math.pi * 2
				local sp = makePart(vfxFolder, "ForgeSpark" .. s, Vector3.new(0.24, 0.24, 0.7), anvilCF * CFrame.new(0, 1.5, 0), theme.Primary, Enum.Material.Neon, 0)
				TweenService:Create(sp, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = (anvilCF * CFrame.new(math.cos(ang) * 5.2, 4.5 + math.random() * 2.5, math.sin(ang) * 5.2)).Position,
					Transparency = 1,
				}):Play()
			end
		end

		hud.ShowCard()
		local hold = 0
		local holdDur = if reduced then 1.0 else 2.2
		fastForward = false
		while hold < holdDur and not skipped and not fastForward do
			local dt = RunService.RenderStepped:Wait()
			hold += dt
			shake = math.max(0, shake - dt * 1.4)
			local orbitA = hold * 1.25
			if weaponModel then
				local lift = math.sin(hold * 2.0) * 0.22 + math.min(hold * 2.2, 1.4)
				weaponModel:PivotTo(anvilCF * CFrame.new(0, 2.6 + lift, 0) * CFrame.Angles(math.rad(14), orbitA, 0))
			end
			camPos = (anvilCF * CFrame.new(math.sin(orbitA * 0.4) * 3.8, 3.8, 7.6)).Position
			lookPos = (anvilCF * CFrame.new(0, 3.4, 0)).Position
		end
	end

	inp:Disconnect()
	RunService:UnbindFromRenderStep(FORGE_PRE_RENDER)
	RunService:UnbindFromRenderStep(FORGE_POST_RENDER)
	if hud.Gui.Parent then hud.Gui:Destroy() end
	if cc.Parent then cc:Destroy() end
	if vfxFolder.Parent then vfxFolder:Destroy() end
	restoreChar()
end

local function playTreasuryGrant(payload: RevealPayload)
	local theme = SummonCutsceneRules.ResolveCutsceneTheme(8, "TREASURY")
	local reduced = UIFeel.ReducedMotion()
	local isGold = payload.CurrencyKind == "Gold"
	local isGems = payload.CurrencyKind == "Gems"
	local mainColor = if isGems then Color3.fromRGB(96, 208, 255) elseif isGold then Color3.fromRGB(255, 208, 72) else theme.Primary

	local cam = Workspace.CurrentCamera
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local baseCF = if hrp and not HubPresence.InTower() then hrp.CFrame * CFrame.new(0, -2.5, -9.0) else CFrame.new(-250, 4500, 0)

	local vfxFolder = Instance.new("Folder")
	vfxFolder.Name = "TreasuryCutsceneVfx"
	vfxFolder.Parent = Workspace
	local restoreChar = hideLocalCharacter()

	local pillar = makePart(vfxFolder, "TreasuryPillar", Vector3.new(120, 4.4, 4.4), baseCF * CFrame.new(0, 60, 0) * CFrame.Angles(0, 0, math.rad(90)), mainColor, Enum.Material.Neon, 0.55)
	pillar.Shape = Enum.PartType.Cylinder
	local crest = makePart(vfxFolder, "TreasuryCrest", Vector3.new(2.2, 2.2, 2.2), baseCF * CFrame.new(0, 3.2, 0), mainColor, Enum.Material.Neon, 0.1)

	local title = payload.Label or "Sovereign Treasury Grant"
	local targetAmount = payload.CurrencyAmount or 0
	local initialSub = if targetAmount > 0 then "+0" else (payload.SubLabel or "PERMANENT SOVEREIGN UNLOCK")

	local hud = createLetterboxHud(
		"TreasuryCutsceneHud",
		mainColor,
		theme.Eyebrow,
		title,
		initialSub,
		true
	)
	hud.ShowCard()

	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(true)
	end

	local skipped = false
	local fastForward = false
	hud.OnSkip(function() skipped = true end)
	hud.OnTap(function() fastForward = true end)
	local inp = UserInputService.InputBegan:Connect(function(i, gp)
		if gp then return end
		if i.KeyCode == Enum.KeyCode.Escape then skipped = true elseif i.KeyCode == Enum.KeyCode.Space then fastForward = true end
	end)

	local camPos = (baseCF * CFrame.new(0, 4.5, 11.5)).Position
	local lookPos = (baseCF * CFrame.new(0, 3.2, 0)).Position
	if cam then
		RunService:BindToRenderStep(TREASURY_PRE_RENDER, Enum.RenderPriority.Camera.Value - 1, function() end)
		RunService:BindToRenderStep(TREASURY_POST_RENDER, Enum.RenderPriority.Camera.Value + 12, function()
			cam.CFrame = CFrame.lookAt(camPos, lookPos)
		end)
	end

	AudioManager.Play2D("VictoryFanfare", 1.0, 0.78)
	AudioManager.Play2D("CoinClink", 1.0, 0.8)

	local coins: { { Part: Part, Vel: Vector3, Pos: Vector3 } } = {}
	if not reduced then
		for i = 1, 24 do
			local c = makePart(
				vfxFolder,
				"Coin" .. i,
				if isGold then Vector3.new(0.22, 0.9, 0.9) else Vector3.new(0.65, 0.95, 0.65),
				baseCF * CFrame.new(0, 2.2, 0),
				mainColor,
				Enum.Material.Neon,
				0.1
			)
			if isGold then c.Shape = Enum.PartType.Cylinder end
			local ang = (i / 24) * math.pi * 2
			table.insert(coins, {
				Part = c,
				Pos = (baseCF * CFrame.new(0, 2.2, 0)).Position,
				Vel = Vector3.new(math.cos(ang) * (4 + (i % 5)), 12 + (i % 6) * 1.5, math.sin(ang) * (4 + (i % 5))),
			})
		end
	end

	local t = 0
	local totalDur = if reduced then 1.25 else 2.6
	while t < totalDur and not skipped and not fastForward do
		local dt = RunService.RenderStepped:Wait()
		t += dt
		crest.CFrame = baseCF * CFrame.new(0, 3.2 + math.sin(t * 3.0) * 0.25, 0) * CFrame.Angles(t * 1.2, t * 2.1, math.rad(45))
		for _, item in coins do
			item.Vel += Vector3.new(0, -28 * dt, 0)
			item.Pos += item.Vel * dt
			item.Part.CFrame = CFrame.new(item.Pos) * CFrame.Angles(t * 4, t * 3, 0)
		end
		if targetAmount > 0 then
			local pct = math.clamp(t / (totalDur * 0.65), 0, 1)
			local val = math.floor(targetAmount * pct + 0.5)
			hud.SubLabel.Text = string.format("+%d %s", val, payload.CurrencyKind or "")
		end
	end
	if targetAmount > 0 and hud.SubLabel.Parent then
		hud.SubLabel.Text = string.format("+%d %s", targetAmount, payload.CurrencyKind or "")
	end

	inp:Disconnect()
	RunService:UnbindFromRenderStep(TREASURY_PRE_RENDER)
	RunService:UnbindFromRenderStep(TREASURY_POST_RENDER)
	if hud.Gui.Parent then hud.Gui:Destroy() end
	if vfxFolder.Parent then vfxFolder:Destroy() end
	restoreChar()
end

local function processPayload(payload: RevealPayload)
	local wasShopOpen = (_G.IsHeroIndexOpen and _G.IsHeroIndexOpen() == true)
	if wasShopOpen and _G.CloseHeroIndex then
		_G.CloseHeroIndex()
	end
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(true)
	end
	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(true)
	end

	local kind = string.upper(payload.PackKind or "TREASURY")
	local items = payload.Items or {}
	local newMap = payload.NewUUIDs or {}

	if kind == "TREASURY" or #items == 0 then
		playTreasuryGrant(payload)
	else
		local doneSignal = Instance.new("BindableEvent")
		local finished = false
		local function markDone()
			if not finished then
				finished = true
				doneSignal:Fire()
			end
		end

		if kind == "GILDED_ANVIL" or kind == "ANVIL_SPARK" then
			local showcase = SummonCutsceneRules.SelectShowcaseArtifact(items, payload.FocusType)
			playGildedAnvilForge(showcase or items[1], payload)
			local reveal = getDedicatedReveal()
			reveal:Play(items, true, {
				PackKind = kind,
				PackTheme = "GILDED_ANVIL",
				BannerId = payload.BannerId,
				PrecomputedNew = newMap,
				IsNew = function(raw: any): boolean
					return type(raw) == "table" and type(raw.UUID) == "string" and newMap[raw.UUID] == true
				end,
				OnContinue = markDone,
			})
		else
			local themeMode = if kind == "STAR_PACK" then "STAR_PACK" else "GILDED_MIRROR"
			local reveal = getDedicatedReveal()
			reveal:Play(items, false, {
				PackKind = kind,
				PackTheme = themeMode,
				BannerId = payload.BannerId,
				PrecomputedNew = newMap,
				IsNew = function(raw: any): boolean
					return type(raw) == "table" and type(raw.UUID) == "string" and newMap[raw.UUID] == true
				end,
				OnContinue = markDone,
			})
		end

		if not finished then
			doneSignal.Event:Wait()
		end
		doneSignal:Destroy()
	end

	if _G.SetCutsceneViewportClear then
		_G.SetCutsceneViewportClear(false)
	end
	if _G.SetModalFocusMode then
		_G.SetModalFocusMode(false)
	end
	if wasShopOpen and not HubPresence.InTower() and _G.OpenRobuxShop then
		task.defer(function()
			_G.OpenRobuxShop()
		end)
	end
end

local function drainQueue()
	if processing then return end
	processing = true
	while #queue > 0 do
		local nextPayload = table.remove(queue, 1) :: RevealPayload
		local ok, err = pcall(processPayload, nextPayload)
		if not ok then
			warn("[PremiumPackCutscene] Failed playing pack reveal: " .. tostring(err))
			if _G.SetCutsceneViewportClear then
				_G.SetCutsceneViewportClear(false)
			end
		end
	end
	processing = false
end

function PremiumPackCutscene.Enqueue(payload: any)
	if type(payload) ~= "table" then return end
	if type(payload.EventId) == "string" and payload.EventId ~= "" then
		if seenEventIds[payload.EventId] then
			return
		end
		seenEventIds[payload.EventId] = true
	end
	table.insert(queue, payload :: RevealPayload)
	task.spawn(drainQueue)
end

function PremiumPackCutscene.CloseActive()
	if dedicatedReveal then
		dedicatedReveal:Close(true)
	end
end

(_G :: any).PremiumPackCutscene = PremiumPackCutscene

return PremiumPackCutscene
