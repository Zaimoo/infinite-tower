--!strict
-- StarterPlayerScripts/Rendering/GroupChestCinematic.luau
-- Over-the-top simulator/gacha-style cinematic VFX sequence for live Group Chest claims:
--   * Smooth Pre/Post RenderStep camera orbit + anticipation push-in + impact shake (never touches FOV).
--   * Black cinematic letterbox bars with neon cyan/gold trim + dim vignette + impact whiteout flash.
--   * Implosion charge rings, towering sky pillar god-ray, twin shockwaves + rising halo ring.
--   * 26 lightweight anchored 3D Gold Coins & Cyan Diamond Gems erupting in a bouncing fountain.
--   * Center-screen Gilded Grimoire reward reveal banner with spinning sunburst rays and rolling counters.
--   * Respects Settings > Reduce Motion (skips camera movement & shake, keeps banner and gentle VFX).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GildedGrimoire = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local AudioManager = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("AudioManager"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIFeel"))

local GroupChestCinematic = {}

export type PlayOptions = {
	Origin: CFrame,
	GoldAmount: number,
	GemsAmount: number,
	ChargeDuration: number,
	HoldOpenDuration: number,
	CloseDuration: number,
	OnBlast: (() -> ())?,
	OnCloseStart: (() -> ())?,
	OnCloseLatch: (() -> ())?,
}

local COLOR_GOLD = Color3.fromRGB(255, 214, 92)
local COLOR_GOLD_DEEP = Color3.fromRGB(232, 168, 44)
local COLOR_CYAN = Color3.fromRGB(64, 216, 255)
local COLOR_ELECTRIC = Color3.fromRGB(46, 128, 255)
local COLOR_ICE = Color3.fromRGB(210, 246, 255)
local COLOR_INK = GildedGrimoire.Ink

local PRE_STEP = "GroupChestCinematicPre"
local POST_STEP = "GroupChestCinematicPost"
local BAR_HEIGHT = 0.095
local PAN_IN = 0.28
local PAN_OUT = 0.55

local rng = Random.new()
local localPlayer = Players.LocalPlayer
local isPlaying = false

local function formatNumber(n: number): string
	local s = tostring(math.max(0, math.floor(n)))
	while true do
		local replaced, count = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
		s = replaced
		if count == 0 then
			break
		end
	end
	return s
end

local function smoothstep(x: number): number
	local k = math.clamp(x, 0, 1)
	return k * k * (3 - 2 * k)
end

local occlusionParams = RaycastParams.new()
occlusionParams.FilterType = Enum.RaycastFilterType.Exclude
occlusionParams.IgnoreWater = true

local function unoccluded(from: Vector3, to: Vector3, ignoreExtra: { Instance }): Vector3
	local ignore: { Instance } = table.clone(ignoreExtra)
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	local offset = to - from
	for _ = 1, 6 do
		occlusionParams.FilterDescendantsInstances = ignore
		local hit = Workspace:Raycast(from, offset, occlusionParams)
		if not hit then
			return to
		end
		local part = hit.Instance
		if part:IsA("BasePart") and (not part.CanCollide or part.Transparency > 0.55) then
			table.insert(ignore, part)
		else
			return hit.Position - offset.Unit * 0.9
		end
	end
	return to
end

local function makeVfxPart(
	parent: Instance,
	name: string,
	shape: Enum.PartType,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	transparency: number
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Transparency = transparency
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

--============================================================================
-- Persistent ScreenGui (letterbox bars, flash, dim, sunburst reward banner)
--============================================================================

type CinematicUi = {
	Gui: ScreenGui,
	TopBar: Frame,
	BottomBar: Frame,
	Dim: Frame,
	Flash: Frame,
	BannerRoot: Frame,
	BannerScale: UIScale,
	Sunburst: Frame,
	GoldValue: TextLabel,
	GemsValue: TextLabel,
	Eyebrow: TextLabel,
	Title: TextLabel,
}

local cachedUi: CinematicUi? = nil

local function makeStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = transparency or 0
	stroke.Parent = parent
	return stroke
end

local function getUi(): CinematicUi
	if cachedUi and cachedUi.Gui.Parent then
		return cachedUi
	end

	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("GroupChestCinematic")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "GroupChestCinematic"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 42
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	gui.Parent = playerGui

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.fromRGB(4, 9, 18)
	dim.BackgroundTransparency = 1
	dim.BorderSizePixel = 0
	dim.ZIndex = 1
	dim.Parent = gui

	local function createLetterboxBar(name: string, anchorY: number, trimAnchorY: number): Frame
		local bar = Instance.new("Frame")
		bar.Name = name
		bar.BackgroundColor3 = Color3.fromRGB(4, 7, 13)
		bar.BorderSizePixel = 0
		bar.AnchorPoint = Vector2.new(0, anchorY)
		bar.Position = UDim2.fromScale(0, anchorY)
		bar.Size = UDim2.fromScale(1, 0)
		bar.ClipsDescendants = true
		bar.ZIndex = 4
		bar.Parent = gui

		local trim = Instance.new("Frame")
		trim.Name = "NeonTrim"
		trim.BorderSizePixel = 0
		trim.BackgroundColor3 = COLOR_CYAN
		trim.AnchorPoint = Vector2.new(0, trimAnchorY)
		trim.Position = UDim2.fromScale(0, trimAnchorY)
		trim.Size = UDim2.new(1, 0, 0, 2)
		trim.ZIndex = 5
		trim.Parent = bar

		local grad = Instance.new("UIGradient")
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, COLOR_ELECTRIC),
			ColorSequenceKeypoint.new(0.5, COLOR_GOLD),
			ColorSequenceKeypoint.new(1, COLOR_CYAN),
		})
		grad.Parent = trim

		return bar
	end

	local topBar = createLetterboxBar("TopBar", 0, 1)
	local bottomBar = createLetterboxBar("BottomBar", 1, 0)

	local bannerRoot = Instance.new("Frame")
	bannerRoot.Name = "RewardBanner"
	bannerRoot.BackgroundTransparency = 1
	bannerRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	bannerRoot.Position = UDim2.fromScale(0.5, 0.34)
	bannerRoot.Size = UDim2.fromOffset(560, 210)
	bannerRoot.Visible = false
	bannerRoot.ZIndex = 6
	bannerRoot.Parent = gui

	local bannerScale = Instance.new("UIScale")
	bannerScale.Scale = 0.01
	bannerScale.Parent = bannerRoot

	-- Spinning radiant sunburst behind the reward card
	local sunburst = Instance.new("Frame")
	sunburst.Name = "Sunburst"
	sunburst.BackgroundTransparency = 1
	sunburst.AnchorPoint = Vector2.new(0.5, 0.5)
	sunburst.Position = UDim2.fromScale(0.5, 0.5)
	sunburst.Size = UDim2.fromOffset(440, 440)
	sunburst.ZIndex = 5
	sunburst.Parent = bannerRoot

	for rayIdx = 1, 8 do
		local ray = Instance.new("Frame")
		ray.Name = "Ray_" .. rayIdx
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.new(0, if rayIdx % 2 == 0 then 28 else 16, 1, 0)
		ray.Rotation = (rayIdx - 1) * 22.5
		ray.BackgroundColor3 = if rayIdx % 2 == 0 then COLOR_GOLD else COLOR_CYAN
		ray.BackgroundTransparency = 0.55
		ray.BorderSizePixel = 0
		ray.ZIndex = 5
		ray.Parent = sunburst

		local rayGrad = Instance.new("UIGradient")
		rayGrad.Rotation = 90
		rayGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.35, 0.35),
			NumberSequenceKeypoint.new(0.5, 0.15),
			NumberSequenceKeypoint.new(0.65, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		})
		rayGrad.Parent = ray
	end

	-- Main obsidian/gilded banner card
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(520, 174)
	card.BackgroundColor3 = Color3.fromRGB(12, 20, 34)
	card.BackgroundTransparency = 0.08
	card.BorderSizePixel = 0
	card.ZIndex = 7
	card.Parent = bannerRoot

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 18)
	cardCorner.Parent = card

	local cardGrad = Instance.new("UIGradient")
	cardGrad.Rotation = 90
	cardGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(28, 52, 86)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(12, 22, 38)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 14, 24)),
	})
	cardGrad.Parent = card
	makeStroke(card, COLOR_INK, 4, 0)

	local innerRail = Instance.new("Frame")
	innerRail.Name = "InnerRail"
	innerRail.BackgroundTransparency = 1
	innerRail.Position = UDim2.fromOffset(4, 4)
	innerRail.Size = UDim2.new(1, -8, 1, -8)
	innerRail.ZIndex = 8
	innerRail.Parent = card

	local railCorner = Instance.new("UICorner")
	railCorner.CornerRadius = UDim.new(0, 14)
	railCorner.Parent = innerRail

	local railStroke = makeStroke(innerRail, COLOR_GOLD, 2.5, 0.1)
	local railGrad = Instance.new("UIGradient")
	railGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLOR_CYAN),
		ColorSequenceKeypoint.new(0.5, COLOR_GOLD),
		ColorSequenceKeypoint.new(1, COLOR_CYAN),
	})
	railGrad.Parent = railStroke

	local eyebrow = Instance.new("TextLabel")
	eyebrow.Name = "Eyebrow"
	eyebrow.BackgroundTransparency = 1
	eyebrow.Position = UDim2.new(0, 16, 0, 12)
	eyebrow.Size = UDim2.new(1, -32, 0, 22)
	eyebrow.FontFace = GildedGrimoire.Fonts.Body
	eyebrow.TextSize = 15
	eyebrow.TextColor3 = COLOR_CYAN
	eyebrow.Text = "★  GROUP REWARD UNLOCKED  ★"
	eyebrow.ZIndex = 9
	eyebrow.Parent = card
	makeStroke(eyebrow, COLOR_INK, 2, 0.15)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Position = UDim2.new(0, 16, 0, 34)
	title.Size = UDim2.new(1, -32, 0, 42)
	title.FontFace = GildedGrimoire.Fonts.Title
	title.TextScaled = true
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Text = "GROUP CHEST!"
	title.ZIndex = 9
	title.Parent = card
	makeStroke(title, COLOR_INK, 3, 0)
	local titleGrad = Instance.new("UIGradient")
	titleGrad.Rotation = 90
	titleGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.55, COLOR_ICE),
		ColorSequenceKeypoint.new(1, COLOR_CYAN),
	})
	titleGrad.Parent = title

	local pillsRow = Instance.new("Frame")
	pillsRow.Name = "RewardsRow"
	pillsRow.BackgroundTransparency = 1
	pillsRow.Position = UDim2.new(0, 18, 0, 88)
	pillsRow.Size = UDim2.new(1, -36, 0, 66)
	pillsRow.ZIndex = 9
	pillsRow.Parent = card

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Padding = UDim.new(0, 14)
	rowLayout.Parent = pillsRow

	local function createRewardPill(name: string, accent: Color3, bgTop: Color3, bgBottom: Color3, subtitleText: string): TextLabel
		local pill = Instance.new("Frame")
		pill.Name = name
		pill.Size = UDim2.fromOffset(226, 62)
		pill.BackgroundColor3 = bgTop
		pill.BorderSizePixel = 0
		pill.ZIndex = 9
		pill.Parent = pillsRow

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = pill

		local grad = Instance.new("UIGradient")
		grad.Rotation = 90
		grad.Color = ColorSequence.new(bgTop, bgBottom)
		grad.Parent = pill

		makeStroke(pill, accent, 2.2, 0.15)

		local valueLabel = Instance.new("TextLabel")
		valueLabel.Name = "Value"
		valueLabel.BackgroundTransparency = 1
		valueLabel.Position = UDim2.new(0, 8, 0, 4)
		valueLabel.Size = UDim2.new(1, -16, 0, 34)
		valueLabel.FontFace = GildedGrimoire.Fonts.Number
		valueLabel.TextScaled = true
		valueLabel.TextColor3 = accent
		valueLabel.Text = "+0"
		valueLabel.ZIndex = 10
		valueLabel.Parent = pill
		makeStroke(valueLabel, COLOR_INK, 2.5, 0)

		local subLabel = Instance.new("TextLabel")
		subLabel.Name = "Kind"
		subLabel.BackgroundTransparency = 1
		subLabel.Position = UDim2.new(0, 8, 0, 38)
		subLabel.Size = UDim2.new(1, -16, 0, 18)
		subLabel.FontFace = GildedGrimoire.Fonts.Body
		subLabel.TextSize = 13
		subLabel.TextColor3 = Color3.fromRGB(225, 238, 250)
		subLabel.Text = subtitleText
		subLabel.ZIndex = 10
		subLabel.Parent = pill
		makeStroke(subLabel, COLOR_INK, 1.8, 0.25)

		return valueLabel
	end

	local goldValue = createRewardPill(
		"GoldPill",
		COLOR_GOLD,
		Color3.fromRGB(76, 52, 16),
		Color3.fromRGB(30, 18, 8),
		"GOLD"
	)
	local gemsValue = createRewardPill(
		"GemsPill",
		COLOR_CYAN,
		Color3.fromRGB(16, 56, 86),
		Color3.fromRGB(8, 22, 42),
		"GEMS"
	)

	local flash = Instance.new("Frame")
	flash.Name = "ImpactFlash"
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = COLOR_ICE
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.ZIndex = 20
	flash.Parent = gui

	local ui: CinematicUi = {
		Gui = gui,
		TopBar = topBar,
		BottomBar = bottomBar,
		Dim = dim,
		Flash = flash,
		BannerRoot = bannerRoot,
		BannerScale = bannerScale,
		Sunburst = sunburst,
		GoldValue = goldValue,
		GemsValue = gemsValue,
		Eyebrow = eyebrow,
		Title = title,
	}
	cachedUi = ui
	return ui
end

--============================================================================
-- 3D World VFX helpers
--============================================================================

local function spawnImplosionRings(vfxFolder: Folder, origin: CFrame, chargeDuration: number)
	local ringSpecs = {
		{ Delay = 0.00, StartR = 13.0, Color = COLOR_ELECTRIC, Height = 1.6 },
		{ Delay = 0.22, StartR = 11.5, Color = COLOR_CYAN, Height = 2.4 },
		{ Delay = 0.44, StartR = 10.0, Color = COLOR_GOLD, Height = 3.0 },
	}
	for idx, spec in ringSpecs do
		task.delay(spec.Delay, function()
			if not vfxFolder.Parent then
				return
			end
			local dur = math.max(0.24, chargeDuration - spec.Delay)
			local cf = origin * CFrame.new(0, spec.Height, 0) * CFrame.Angles(0, 0, math.rad(90))
			local ring = makeVfxPart(
				vfxFolder,
				"ImplosionRing_" .. idx,
				Enum.PartType.Cylinder,
				Vector3.new(0.14, spec.StartR, spec.StartR),
				cf,
				spec.Color,
				Enum.Material.Neon,
				0.72
			)
			TweenService:Create(ring, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Size = Vector3.new(0.22, 1.4, 1.4),
				Transparency = 0.08,
			}):Play()
			task.delay(dur, function()
				if ring.Parent then
					ring:Destroy()
				end
			end)
		end)
	end
end

local function spawnSkyPillarAndShockwaves(vfxFolder: Folder, origin: CFrame)
	local mouthCF = origin * CFrame.new(0, 2.7, -0.15)

	-- Towering sky pillar (inner white core + outer cyan aura)
	local corePillar = makeVfxPart(
		vfxFolder,
		"SkyPillarCore",
		Enum.PartType.Cylinder,
		Vector3.new(4, 1.2, 1.2),
		mouthCF * CFrame.new(0, 2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		COLOR_ICE,
		Enum.Material.Neon,
		0.05
	)
	local outerPillar = makeVfxPart(
		vfxFolder,
		"SkyPillarOuter",
		Enum.PartType.Cylinder,
		Vector3.new(4, 2.6, 2.6),
		mouthCF * CFrame.new(0, 2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		COLOR_CYAN,
		Enum.Material.Neon,
		0.32
	)
	local goldHalo = makeVfxPart(
		vfxFolder,
		"RisingGoldHalo",
		Enum.PartType.Cylinder,
		Vector3.new(0.24, 3.0, 3.0),
		mouthCF * CFrame.Angles(0, 0, math.rad(90)),
		COLOR_GOLD,
		Enum.Material.Neon,
		0.15
	)

	-- Rapid skyward eruption
	TweenService:Create(corePillar, TweenInfo.new(0.28, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out), {
		Size = Vector3.new(72, 3.2, 3.2),
		CFrame = mouthCF * CFrame.new(0, 36, 0) * CFrame.Angles(0, 0, math.rad(90)),
	}):Play()
	TweenService:Create(outerPillar, TweenInfo.new(0.32, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out), {
		Size = Vector3.new(76, 6.4, 6.4),
		CFrame = mouthCF * CFrame.new(0, 38, 0) * CFrame.Angles(0, 0, math.rad(90)),
	}):Play()

	-- Smooth beam narrow & dissolve
	task.delay(0.34, function()
		if corePillar.Parent then
			TweenService:Create(corePillar, TweenInfo.new(1.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Size = Vector3.new(78, 0.15, 0.15),
				Transparency = 1,
			}):Play()
		end
		if outerPillar.Parent then
			TweenService:Create(outerPillar, TweenInfo.new(1.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Size = Vector3.new(80, 0.35, 0.35),
				Transparency = 1,
			}):Play()
		end
	end)

	-- Rising golden halo ring
	TweenService:Create(goldHalo, TweenInfo.new(1.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.08, 15.5, 15.5),
		CFrame = mouthCF * CFrame.new(0, 20, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Transparency = 1,
	}):Play()

	-- Twin ground shockwave rings (cyan + gold)
	local groundCF = origin * CFrame.new(0, 0.35, 0) * CFrame.Angles(0, 0, math.rad(90))
	local cyanWave = makeVfxPart(
		vfxFolder,
		"GroundShockwaveCyan",
		Enum.PartType.Cylinder,
		Vector3.new(0.18, 3.0, 3.0),
		groundCF,
		COLOR_CYAN,
		Enum.Material.Neon,
		0.15
	)
	local goldWave = makeVfxPart(
		vfxFolder,
		"GroundShockwaveGold",
		Enum.PartType.Cylinder,
		Vector3.new(0.14, 2.2, 2.2),
		groundCF * CFrame.new(0.08, 0, 0),
		COLOR_GOLD,
		Enum.Material.Neon,
		0.18
	)

	TweenService:Create(cyanWave, TweenInfo.new(0.72, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.06, 24.0, 24.0),
		Transparency = 1,
	}):Play()
	TweenService:Create(goldWave, TweenInfo.new(0.58, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.05, 18.0, 18.0),
		Transparency = 1,
	}):Play()

	Debris:AddItem(corePillar, 1.65)
	Debris:AddItem(outerPillar, 1.75)
	Debris:AddItem(goldHalo, 1.15)
	Debris:AddItem(cyanWave, 0.80)
	Debris:AddItem(goldWave, 0.65)
end

local function spawnLatchSealRing(vfxFolder: Folder, origin: CFrame)
	local cf = origin * CFrame.new(0, 2.85, 0) * CFrame.Angles(0, 0, math.rad(90))
	local ring = makeVfxPart(
		vfxFolder,
		"LatchSealRing",
		Enum.PartType.Cylinder,
		Vector3.new(0.12, 4.6, 4.6),
		cf,
		COLOR_GOLD,
		Enum.Material.Neon,
		0.25
	)
	TweenService:Create(ring, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.04, 9.2, 9.2),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.38)
end

type LootPiece = {
	Part: Part,
	Pos: Vector3,
	Vel: Vector3,
	Spin: Vector3,
	Rot: Vector3,
	BornAt: number,
	Lifetime: number,
	BaseSize: Vector3,
	Bounced: boolean,
}

-- Erupts 26 anchored 3D Gold Coins & Cyan Diamond Gems along parabolic gravity arcs with ground bounce.
local function spawnLootFountain(vfxFolder: Folder, origin: CFrame, reducedMotion: boolean)
	local count = if reducedMotion then 12 else 26
	local groundY = origin.Position.Y + 0.42
	local pieces: { LootPiece } = {}
	local now = os.clock()

	for i = 1, count do
		local isGem = (i % 3 == 0)
		local angle = (i / count) * math.pi * 2 + rng:NextNumber(-0.22, 0.22)
		local radialSpeed = rng:NextNumber(4.5, 13.5)
		local upSpeed = rng:NextNumber(19.0, 31.0)
		local spawnPos = origin:PointToWorldSpace(Vector3.new(
			rng:NextNumber(-1.6, 1.6),
			rng:NextNumber(2.6, 3.2),
			rng:NextNumber(-1.0, 1.0)
		))
		local localDir = Vector3.new(math.cos(angle) * radialSpeed, upSpeed, math.sin(angle) * radialSpeed)
		local worldVel = origin:VectorToWorldSpace(localDir)

		local size = if isGem
			then Vector3.new(0.68, 0.92, 0.68) * rng:NextNumber(0.85, 1.2)
			else Vector3.new(0.22, 1.02, 1.02) * rng:NextNumber(0.85, 1.18)

		local part = makeVfxPart(
			vfxFolder,
			if isGem then "LootGem_" .. i else "LootCoin_" .. i,
			if isGem then Enum.PartType.Block else Enum.PartType.Cylinder,
			size,
			CFrame.new(spawnPos),
			if isGem then (if i % 2 == 0 then COLOR_CYAN else COLOR_ICE) else (if i % 2 == 0 then COLOR_GOLD else COLOR_GOLD_DEEP),
			if isGem then Enum.Material.Neon else Enum.Material.Neon,
			0
		)

		table.insert(pieces, {
			Part = part,
			Pos = spawnPos,
			Vel = worldVel,
			Spin = Vector3.new(rng:NextNumber(-9, 9), rng:NextNumber(-12, 12), rng:NextNumber(-9, 9)),
			Rot = Vector3.new(rng:NextNumber(0, 6.28), rng:NextNumber(0, 6.28), rng:NextNumber(0, 6.28)),
			BornAt = now,
			Lifetime = rng:NextNumber(1.35, 1.95),
			BaseSize = size,
			Bounced = false,
		})
	end

	-- Rapid coin clink cascade audio as loot rains down
	for tickIdx = 1, 6 do
		task.delay(0.10 + tickIdx * 0.13, function()
			if vfxFolder.Parent then
				AudioManager.Play2D(if tickIdx % 2 == 0 then "LightChimeSparkle" else "CoinClink")
			end
		end)
	end

	local conn: RBXScriptConnection? = nil
	conn = RunService.Heartbeat:Connect(function(dt: number)
		if not vfxFolder.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end
		local tNow = os.clock()
		local aliveCount = 0
		local stepDt = math.min(dt, 0.05)

		for _, piece in pieces do
			if not piece.Part.Parent then
				continue
			end
			local age = tNow - piece.BornAt
			if age >= piece.Lifetime then
				piece.Part:Destroy()
				continue
			end
			aliveCount += 1

			piece.Vel += Vector3.new(0, -48 * stepDt, 0)
			piece.Pos += piece.Vel * stepDt
			piece.Rot += piece.Spin * stepDt

			if piece.Pos.Y <= groundY then
				piece.Pos = Vector3.new(piece.Pos.X, groundY, piece.Pos.Z)
				if not piece.Bounced then
					piece.Bounced = true
					piece.Vel = Vector3.new(piece.Vel.X * 0.55, math.abs(piece.Vel.Y) * 0.42, piece.Vel.Z * 0.55)
				else
					piece.Vel = Vector3.new(piece.Vel.X * 0.82, 0, piece.Vel.Z * 0.82)
					piece.Spin *= 0.90
				end
			end

			local fadeStart = piece.Lifetime * 0.68
			if age > fadeStart then
				local f = math.clamp((age - fadeStart) / (piece.Lifetime - fadeStart), 0, 1)
				piece.Part.Transparency = f
				piece.Part.Size = piece.BaseSize * (1 - f * 0.65)
			end
			piece.Part.CFrame = CFrame.new(piece.Pos) * CFrame.Angles(piece.Rot.X, piece.Rot.Y, piece.Rot.Z)
		end

		if aliveCount == 0 and conn then
			conn:Disconnect()
		end
	end)
end

--============================================================================
-- Main Cinematic Orchestrator
--============================================================================

function GroupChestCinematic.IsPlaying(): boolean
	return isPlaying
end

function GroupChestCinematic.Play(opts: PlayOptions)
	if isPlaying then
		return
	end
	isPlaying = true

	local reducedMotion = UIFeel.ReducedMotion()
	local origin = opts.Origin
	local chargeDuration = opts.ChargeDuration
	local holdOpenDuration = opts.HoldOpenDuration
	local closeDuration = opts.CloseDuration
	local totalDuration = chargeDuration + holdOpenDuration + closeDuration + 0.35

	local vfxFolder = Instance.new("Folder")
	vfxFolder.Name = "GroupChestCinematicVfx"
	vfxFolder.Parent = Workspace

	local ui = getUi()
	ui.Gui.Enabled = true
	ui.Dim.BackgroundTransparency = 1
	ui.Flash.BackgroundTransparency = 1
	ui.TopBar.Size = UDim2.fromScale(1, 0)
	ui.BottomBar.Size = UDim2.fromScale(1, 0)
	ui.BannerRoot.Visible = false
	ui.BannerScale.Scale = 0.01
	ui.GoldValue.Text = "+0"
	ui.GemsValue.Text = "+0"

	-- Camera state (Pre/Post RenderStep overlay: never mutates FOV or fights default camera)
	local camera = Workspace.CurrentCamera
	local baseCamCF: CFrame? = nil
	local startClock = os.clock()
	local blastClock = startClock + chargeDuration
	local outStartClock = startClock + chargeDuration + holdOpenDuration + closeDuration * 0.45
	local endClock = startClock + totalDuration
	local shakeMag = 0
	local shakeStart = 0
	local shakeDur = 0.42
	local smoothReach = 1
	local camBound = false
	local sunburstConn: RBXScriptConnection? = nil

	local function unbindCamera()
		if not camBound then
			return
		end
		camBound = false
		RunService:UnbindFromRenderStep(PRE_STEP)
		RunService:UnbindFromRenderStep(POST_STEP)
		if baseCamCF and camera and Workspace.CurrentCamera == camera then
			camera.CFrame = baseCamCF
		end
	end

	local function cleanupAll()
		unbindCamera()
		if sunburstConn then
			sunburstConn:Disconnect()
			sunburstConn = nil
		end
		task.delay(0.5, function()
			if vfxFolder.Parent then
				vfxFolder:Destroy()
			end
		end)
		isPlaying = false
	end

	-- Slide letterbox bars in + subtle dark vignette
	TweenService:Create(ui.TopBar, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(1, BAR_HEIGHT),
	}):Play()
	TweenService:Create(ui.BottomBar, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(1, BAR_HEIGHT),
	}):Play()
	TweenService:Create(ui.Dim, TweenInfo.new(chargeDuration * 0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0.62,
	}):Play()

	if not reducedMotion and camera then
		camBound = true
		local ignoreList: { Instance } = { vfxFolder }

		RunService:BindToRenderStep(PRE_STEP, Enum.RenderPriority.Camera.Value - 1, function()
			if baseCamCF and Workspace.CurrentCamera == camera then
				camera.CFrame = baseCamCF
			end
		end)

		RunService:BindToRenderStep(POST_STEP, Enum.RenderPriority.Camera.Value + 10, function(dt: number)
			if Workspace.CurrentCamera ~= camera then
				unbindCamera()
				return
			end
			local now = os.clock()
			if now >= endClock then
				unbindCamera()
				return
			end

			local currentCF = camera.CFrame
			baseCamCF = currentCF

			local elapsed = now - startClock
			local eyeLocal: Vector3
			local lookLocal: Vector3

			if now < blastClock then
				-- Phase 1: Dramatic front-left push-in toward the trembling chest
				local p = smoothstep(elapsed / math.max(0.01, chargeDuration))
				eyeLocal = Vector3.new(-5.4, 4.3, -13.6):Lerp(Vector3.new(-1.6, 3.4, -10.4), p)
				lookLocal = Vector3.new(0, 2.5, 0):Lerp(Vector3.new(0, 2.9, 0), p)
			else
				-- Phase 2 & 3: Punch back to heroic wide angle to frame sky pillar & coin fountain
				local postT = now - blastClock
				local punch = smoothstep(postT / 0.26)
				local drift = smoothstep(postT / math.max(0.01, holdOpenDuration + closeDuration))
				local startPostEye = Vector3.new(-1.6, 3.4, -10.4)
				local wideEye = Vector3.new(2.8 + drift * 3.4, 5.6 - drift * 0.6, -16.8 + drift * 1.6)
				eyeLocal = startPostEye:Lerp(wideEye, punch)
				lookLocal = Vector3.new(0, 2.9, 0):Lerp(Vector3.new(0, 4.1 - drift * 1.1, 0), punch)
			end

			local lookWorld = origin:PointToWorldSpace(lookLocal)
			local wantedEye = origin:PointToWorldSpace(eyeLocal)
			local clearEye = unoccluded(lookWorld, wantedEye, ignoreList)
			local totalDist = math.max(0.01, (wantedEye - lookWorld).Magnitude)
			local clearFrac = (clearEye - lookWorld).Magnitude / totalDist
			smoothReach = if clearFrac < smoothReach
				then clearFrac
				else smoothReach + (clearFrac - smoothReach) * (1 - math.exp(-7 * dt))
			local finalEye = lookWorld:Lerp(wantedEye, smoothReach)
			local shot = CFrame.lookAt(finalEye, lookWorld)

			local inW = smoothstep(elapsed / PAN_IN)
			local outW = if now < outStartClock then 1 else 1 - smoothstep((now - outStartClock) / PAN_OUT)
			local weight = math.min(inW, outW)
			local blended = currentCF:Lerp(shot, weight)

			local shakeAge = now - shakeStart
			if shakeMag > 0 and shakeAge < shakeDur then
				local decay = (1 - shakeAge / shakeDur) ^ 1.5
				local m = shakeMag * decay * weight
				blended *= CFrame.new((math.random() - 0.5) * 2 * m, (math.random() - 0.5) * 2 * m, 0)
			end

			camera.CFrame = blended
		end)
	end

	-- Run timeline safely so cleanup always executes
	local ok, err = pcall(function()
		-- Phase 1: Anticipation implosion rings + rising audio pulses
		spawnImplosionRings(vfxFolder, origin, chargeDuration)
		local chestPos = origin:PointToWorldSpace(Vector3.new(0, 2.6, 0))
		AudioManager.Play3D("SummonCharge", chestPos)
		for pulseIdx = 1, 3 do
			local delaySec = chargeDuration * (0.24 * pulseIdx)
			task.delay(delaySec, function()
				if vfxFolder.Parent then
					AudioManager.Play3D("SummonPulse", chestPos)
				end
			end)
		end

		-- Wait through charge-up
		task.wait(chargeDuration)

		-- Phase 2: JACKPOT BLAST!
		shakeMag = 0.55
		shakeStart = os.clock()
		shakeDur = 0.44

		-- Impact whiteout flash & lift dim
		ui.Flash.BackgroundColor3 = COLOR_ICE
		ui.Flash.BackgroundTransparency = if reducedMotion then 0.55 else 0.06
		TweenService:Create(ui.Flash, TweenInfo.new(0.52, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		}):Play()
		TweenService:Create(ui.Dim, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 0.82,
		}):Play()

		-- Fire controller callback (swings lid open + echo lids + emitters + light flare)
		if opts.OnBlast then
			opts.OnBlast()
		end

		-- Audio explosion + victory fanfare
		AudioManager.Play3D("SummonBurstJackpot", chestPos)
		AudioManager.Play3D("MysteryChestPop", chestPos)
		AudioManager.Play2D("VictoryFanfare")

		-- Sky pillar, twin shockwaves, rising halo, 3D coin/gem fountain
		spawnSkyPillarAndShockwaves(vfxFolder, origin)
		spawnLootFountain(vfxFolder, origin, reducedMotion)

		-- Pop in the center-screen Gilded Grimoire reward banner with spinning sunburst & rolling counters
		ui.BannerRoot.Visible = true
		ui.BannerScale.Scale = if reducedMotion then 1 else 0.32
		if not reducedMotion then
			TweenService:Create(ui.BannerScale, TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Scale = 1,
			}):Play()
		end

		sunburstConn = RunService.RenderStepped:Connect(function(dt: number)
			if ui.Sunburst.Parent then
				ui.Sunburst.Rotation = (ui.Sunburst.Rotation + dt * 38) % 360
			end
		end)

		-- Roll numbers rapidly from 0 to target reward over 0.65s
		local rollStart = os.clock()
		local rollDuration = 0.65
		while os.clock() - rollStart < rollDuration do
			local p = math.clamp((os.clock() - rollStart) / rollDuration, 0, 1)
			local eased = 1 - (1 - p) ^ 3
			ui.GoldValue.Text = "+" .. formatNumber(math.round(opts.GoldAmount * eased))
			ui.GemsValue.Text = "+" .. formatNumber(math.round(opts.GemsAmount * eased))
			RunService.Heartbeat:Wait()
		end
		ui.GoldValue.Text = "+" .. formatNumber(opts.GoldAmount)
		ui.GemsValue.Text = "+" .. formatNumber(opts.GemsAmount)

		-- Hold banner & celebration while coins rain down
		local remainingHold = math.max(0.15, holdOpenDuration - rollDuration)
		task.wait(remainingHold)

		-- Phase 3: Smoothly close lid back down & dismiss banner/letterbox
		if opts.OnCloseStart then
			opts.OnCloseStart()
		end

		TweenService:Create(ui.BannerScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
			Scale = 0.01,
		}):Play()
		task.delay(0.28, function()
			ui.BannerRoot.Visible = false
		end)

		task.wait(closeDuration)

		-- Lid latch moment!
		spawnLatchSealRing(vfxFolder, origin)
		AudioManager.Play3D("LightChimeSparkle", chestPos)
		if opts.OnCloseLatch then
			opts.OnCloseLatch()
		end

		-- Slide letterbox bars & dim away cleanly as camera finishes easing back
		TweenService:Create(ui.TopBar, TweenInfo.new(0.34, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = UDim2.fromScale(1, 0),
		}):Play()
		TweenService:Create(ui.BottomBar, TweenInfo.new(0.34, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = UDim2.fromScale(1, 0),
		}):Play()
		TweenService:Create(ui.Dim, TweenInfo.new(0.34, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		}):Play()

		task.wait(0.36)
		ui.Gui.Enabled = false
	end)

	cleanupAll()
	if not ok then
		warn("[GroupChestCinematic] Failed: " .. tostring(err))
	end
end

return GroupChestCinematic
