--!strict
debug.setmemorycategory("ForgePedestals")
-- StarterPlayerScripts/Rendering/ForgePedestalController.client.luau
-- Renders 3D rolled weapons and plated Rarity + Name + Cost cards above Open Forge pedestals
-- (Pedestal_1..6 across Workspace.WaitingRoomPlots).
-- Driven by Building_Blacksmith's RollBatchSeq for a strict sequential 1-pedestal-at-a-time rolling
-- animation (Pedestal 1 rolls -> reveals -> Pedestal 2 rolls -> reveals -> ... -> Pedestal N),
-- setting LocalPlayer:SetAttribute("ForgeRollAnimating", true) until the final pedestal finishes.
-- ForgeRevealRules sets each pedestal's look by tier and weapon type (GDD §7.4.1): the rolling core
-- climbs rarity colours up to the rolled tier, better weapons roll longer and crack before the reveal,
-- each weapon type has its own reveal motion, Legendary+ keeps a resting aura, and Enhanced /
-- Gildforged variants add a rune ring / gold filigree.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local BillboardThemes = require(Shared:WaitForChild("Config"):WaitForChild("BillboardThemes"))
local StatBalance = require(Shared:WaitForChild("Config"):WaitForChild("StatBalance"))
local ForgeRevealRules = require(Shared:WaitForChild("Util"):WaitForChild("ForgeRevealRules"))
local AudioManager = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("AudioManager"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))
local ForgeRollCinematic = require(script.Parent:WaitForChild("ForgeRollCinematic"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIFeel"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local Tokens = Kit.Tokens
local New = Tokens.New

local MAX_RENDER_DISTANCE = 140
local VFX_CULL_DISTANCE = 65
local LABEL_MAX_DISTANCE = 68
-- Every pedestal shows its full card at any distance. Size = studs + a pixel floor: the stud part
-- shrinks with distance like the pedestal, the pixel part keeps the text readable from across the
-- courtyard. From far away or looking down a row, cards can overlap; the nearer card's plate then
-- covers the one behind it cleanly. The owner's card has a price line.
local LABEL_SIZE = UDim2.new(4.4, 50, 1.4, 16)
local LABEL_SIZE_UNPRICED = UDim2.new(4.4, 50, 1.03, 12)
local SPIN_SPEED = 0.85
local BOB_HEIGHT = 0.20
local BOB_SPEED = 2.0
local BRONZE_DEFAULT = Color3.fromRGB(186, 138, 68)
local SPARK_TEXTURE = "rbxassetid://243660364"

local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

local DEFAULT_SLOT_ROLL_SECONDS = 0.42
local CRACK_AT = 0.82 -- roll progress where Legendary+ cores crack white before the reveal
local WHITE = Color3.new(1, 1, 1)
local ENHANCED_COLOR = Color3.fromRGB(140, 220, 255)
local GILD_COLOR = Color3.fromRGB(255, 214, 110)
local DEFAULT_PROFILE = ForgeRevealRules.Profile(1, nil)

local CLIMB_COLORS: { Color3 } = {}
for t = 1, 16 do
	CLIMB_COLORS[t] = ArtifactCatalog.GetRarityInfo(t).Color
end

-- Grade sting at the reveal, by rank (1 Common .. 7 Mythical+).
local GRADE_SFX = { "Click", "Click", "SummonBurstCommon", "SummonBurstRare", "SummonBurstRare", "SummonBurstJackpot", "SummonBurstJackpot" }
-- Impact sound per reveal motion (ForgeRevealRules.MotionFor).
local MOTION_SFX: { [string]: string } = {
	STAB = "SwordUnsheath",
	TWIN_SPIN = "SlashDagger",
	DRAW = "BowRelease",
	SLAM = "HammerImpact",
	LEVITATE = "MagicSpark",
	PAGE_FAN = "LightChimeSparkle",
}

local billboardFolder = New("Folder", { Name = "ForgePedestalLabels" }, PlayerGui)
local worldVisualFolder = Workspace:FindFirstChild("ClientForgePedestalVisuals") :: Folder?
if not worldVisualFolder then
	local created = Instance.new("Folder")
	created.Name = "ClientForgePedestalVisuals"
	created.Parent = Workspace
	worldVisualFolder = created
end

type AnimPhase = "IDLE" | "QUEUED" | "ROLLING" | "REVEALING"

type Orbiter = { Part: BasePart, Kind: string, Index: number, Count: number }

type PedestalVisual = {
	Pedestal: Model,
	Forge: Model?,
	Plot: Instance?,
	SlotIndex: number,
	Anchor: Attachment,
	RuneRing: BasePart?,
	WeaponModel: Model?,
	PendingWeaponModel: Model?,
	PendingHalfHeight: number,
	PendingBaseScale: number,
	PendingEmitters: { ParticleEmitter },
	RollCore: Model?,
	RollOuterPart: BasePart?,
	RollInnerPart: BasePart?,
	RollSegments: { Orbiter & { Ring: number } },
	RollMotes: ParticleEmitter?,
	RollColumn: Beam?,
	EmitterList: { ParticleEmitter },
	Light: PointLight?,
	BurstPart: Part,
	BurstEmitter: ParticleEmitter,
	TargetBeam: Beam,
	Billboard: BillboardGui,
	RarityLabel: TextLabel,
	NameLabel: TextLabel,
	PriceLabel: TextLabel,
	PlateStroke: UIStroke,
	TemplateId: string,
	LoadingTemplateId: string,
	LoadToken: number,
	BaseScale: number,
	ModelHalfHeight: number,
	TargetTier: number,
	TargetColor: Color3,
	TargetLightBrightness: number,
	TargetLightRange: number,
	TargetMatched: boolean,
	AnimPhase: AnimPhase,
	RollStartAt: number,
	RollEndAt: number,
	RevealStart: number,
	LastClimbTier: number,
	Profile: ForgeRevealRules.Profile,
	RevealDuration: number,
	ImpactFired: boolean,
	CrackFired: boolean,
	LastBoltAt: number,
	IdleFx: Model?,
	IdleOrbiters: { Orbiter },
	IdleEmitters: { ParticleEmitter },
	IdleBeams: { Beam },
	IdleShown: number, -- -1 unknown, 0 hidden, 1 static (Reduce Motion), 2 full
	GlowShown: number, -- -1 unknown, 0 culled (far), 1 shown: the weapon Highlight and pedestal light
	Phase: number,
	Connections: { RBXScriptConnection },
}

local activePedestals: { [Model]: PedestalVisual } = {}
local localRollEndAt = 0

type PreparedPrefab = {
	Template: Model,
	HalfHeight: number,
	BaseScale: number,
}
local preparedCache: { [string]: PreparedPrefab } = {}
local cachedWeaponsFolder: Folder? = nil
local cachedBuilder: any = nil
local builderChecked = false

local function setLocalRollAnimating(active: boolean)
	if LocalPlayer:GetAttribute("ForgeRollAnimating") ~= active then
		LocalPlayer:SetAttribute("ForgeRollAnimating", active)
	end
end
setLocalRollAnimating(false)

local function getPlotAncestor(inst: Instance): Instance?
	local cur: Instance? = inst
	while cur and cur.Parent do
		if cur.Parent.Name == "WaitingRoomPlots" then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end

local function getForgeAncestor(inst: Instance): Model?
	local cur: Instance? = inst.Parent
	while cur do
		if cur:IsA("Model") and cur.Name == "Building_Blacksmith" then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end

local function isOwnedByLocalPlayer(plot: Instance?): boolean
	if not plot then
		return false
	end
	return plot:GetAttribute("OwnerUserId") == LocalPlayer.UserId
end

local function setPedestalStoneVisible(pedestal: Model, unlocked: boolean)
	for _, child in pedestal:GetChildren() do
		if child:IsA("BasePart") then
			if child.Name == "PedestalRoot" then
				child.CanCollide = unlocked
				child.Transparency = 1
			else
				child.Transparency = if unlocked then 0 else 1
			end
		end
	end
end

local function getWeaponsFolder(waitTime: number?): Folder?
	if cachedWeaponsFolder and cachedWeaponsFolder.Parent then
		return cachedWeaponsFolder
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
		or (if waitTime then ReplicatedStorage:WaitForChild("Assets", waitTime) else nil)
	if not assets then
		return nil
	end
	local weapons = assets:FindFirstChild("Weapons")
		or (if waitTime then assets:WaitForChild("Weapons", waitTime) else nil)
	if weapons and weapons:IsA("Folder") then
		cachedWeaponsFolder = weapons
		return weapons
	end
	return nil
end

local function getWeaponModelBuilder(): any
	if builderChecked then
		return cachedBuilder
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local builderMod = assets and assets:FindFirstChild("WeaponModelBuilder")
	if builderMod then
		builderChecked = true
		local ok, mod = pcall(require, builderMod)
		if ok then
			cachedBuilder = mod
		end
	end
	return cachedBuilder
end

local function cloneRawWeaponModel(modelAssetId: string): Model?
	local builder = getWeaponModelBuilder()
	if builder and builder.IsGildedTemplate and builder.IsGildedTemplate(modelAssetId) then
		return builder.CloneOrBuildPrefab(modelAssetId)
	end
	local weapons = getWeaponsFolder()
	local source = weapons and weapons:FindFirstChild(modelAssetId)
	if source and source:IsA("Model") then
		-- A prefab's invisible handle can replicate before its mesh. Never cache a handle-only copy.
		for _, part in source:GetDescendants() do
			if part:IsA("BasePart") and part.Transparency < 0.98 then
				return source:Clone()
			end
		end
	end
	return nil
end

-- Poses a cloned weapon assembly upright & centered around CFrame.identity for 3D pedestal display.
local function prepareWeaponForPedestal(model: Model): (number, number, { ParticleEmitter })
	local emitters: { ParticleEmitter } = {}
	local visibleParts: { BasePart } = {}

	local shield = model:FindFirstChild("OffhandShield")
	local leftDagger = model:FindFirstChild("LeftDagger")
	if shield and shield:IsA("Model") then
		shield:PivotTo(model:GetPivot() * CFrame.new(-0.95, -0.2, 0.35) * CFrame.Angles(0, math.rad(22), 0))
	end
	if leftDagger and leftDagger:IsA("Model") then
		leftDagger:PivotTo(model:GetPivot() * CFrame.new(-0.75, 0, 0) * CFrame.Angles(0, 0, math.rad(-26)))
	end

	for _, desc in model:GetDescendants() do
		if desc:IsA("LuaSourceContainer") or desc:IsA("WeldConstraint") or desc:IsA("Weld") or desc:IsA("Motor6D") or desc:IsA("Trail") then
			desc:Destroy()
		elseif desc:IsA("ParticleEmitter") then
			table.insert(emitters, desc)
		elseif desc:IsA("Highlight") then
			-- Imported weapon art can carry its own Highlight; keep it behind walls like the mesh.
			desc.DepthMode = Enum.HighlightDepthMode.Occluded
		elseif desc:IsA("BillboardGui") then
			desc.AlwaysOnTop = false
		elseif desc:IsA("Light") then
			-- WeaponVfx / WeaponModelBuilder glows are shadowless; unshadowed they light the far side of a wall.
			desc.Shadows = true
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.CastShadow = false
			if desc.Transparency < 0.98 then
				table.insert(visibleParts, desc)
			end
		end
	end

	local bounds, size = model:GetBoundingBox()
	local maxExtent = math.max(size.X, size.Y, size.Z)
	local targetScale = if maxExtent > 5.0 then 4.6 / maxExtent elseif maxExtent > 0.1 and maxExtent < 2.4 then 2.6 / maxExtent else 1.0
	if math.abs(targetScale - 1.0) > 0.04 then
		model:ScaleTo(model:GetScale() * targetScale)
		bounds, size = model:GetBoundingBox()
	end

	local axes = {
		{ Dir = bounds.RightVector, Len = size.X, NativeUp = false },
		{ Dir = bounds.UpVector, Len = size.Y, NativeUp = true },
		{ Dir = bounds.LookVector, Len = size.Z, NativeUp = false },
	}
	table.sort(axes, function(a, b)
		return a.Len > b.Len
	end)
	local long, mid, thin = axes[1], axes[2], axes[3]
	if long.Len >= mid.Len * 1.45 then
		local up = long.Dir
		if not long.NativeUp then
			local weight, moment = 0, 0
			for _, p in visibleParts do
				local vol = p.Size.X * p.Size.Y * p.Size.Z
				weight += vol
				moment += vol * (p.Position - bounds.Position):Dot(up)
			end
			if weight > 0 and moment < 0 then
				up = -up
			end
		end
		local orient = CFrame.fromMatrix(bounds.Position, up:Cross(thin.Dir), up, thin.Dir)
		local display = CFrame.Angles(math.rad(10), 0, math.rad(-18))
		model:PivotTo(display * orient:Inverse() * model:GetPivot())
	else
		local display = CFrame.Angles(math.rad(16), math.rad(-24), 0)
		model:PivotTo(display * bounds:Inverse() * model:GetPivot())
	end

	model.PrimaryPart = nil
	local finalBounds, finalSize = model:GetBoundingBox()
	model:PivotTo(CFrame.new(-finalBounds.Position) * model:GetPivot())
	model.WorldPivot = CFrame.identity
	return math.max(1.2, finalSize.Y * 0.5), model:GetScale(), emitters
end

local function collectEmitters(model: Model): { ParticleEmitter }
	local emitters: { ParticleEmitter } = {}
	for _, desc in model:GetDescendants() do
		if desc:IsA("ParticleEmitter") then
			table.insert(emitters, desc)
		end
	end
	return emitters
end

-- Builds and caches a showcase-ready template for `modelAssetId` so subsequent pedestal clones are instant.
local function getOrBuildPreparedPrefab(modelAssetId: string): PreparedPrefab?
	local existing = preparedCache[modelAssetId]
	if existing then
		return existing
	end
	local raw = cloneRawWeaponModel(modelAssetId)
	if not raw then
		return nil
	end
	local halfH, baseScale = prepareWeaponForPedestal(raw)
	local entry: PreparedPrefab = {
		Template = raw,
		HalfHeight = halfH,
		BaseScale = baseScale,
	}
	preparedCache[modelAssetId] = entry
	return entry
end

-- Background warmup: preloads every Open Forge weapon's meshes/textures via ContentProvider:PreloadAsync
-- and pre-poses showcase templates so the very first roll of any artifact renders with zero delay.
task.spawn(function()
	local weapons = getWeaponsFolder(20)
	if not weapons then
		return
	end
	local preloadedIds: { [string]: boolean } = {}
	local function warmId(modelAssetId: string)
		if preloadedIds[modelAssetId] then
			return
		end
		local src = weapons:FindFirstChild(modelAssetId)
		if not (src and src:IsA("Model") and src:FindFirstChildWhichIsA("BasePart", true)) then
			return
		end
		preloadedIds[modelAssetId] = getOrBuildPreparedPrefab(modelAssetId) ~= nil
	end

	-- Pass 1: warm all 84 Open Forge catalog weapons in small non-blocking batches + PreloadAsync GPU assets
	local batch: { Instance } = {}
	local builtCount = 0
	for _, id in ipairs(ArtifactCatalog.CatalogOrder) do
		local seed = ArtifactCatalog.Seeds[id]
		if seed and type(seed.ModelAssetId) == "string" then
			local src = weapons:FindFirstChild(seed.ModelAssetId)
			if src then
				table.insert(batch, src)
			end
			warmId(seed.ModelAssetId)
			builtCount += 1
			if #batch >= 12 then
				local toPreload = batch
				batch = {}
				task.spawn(function()
					pcall(function()
						ContentProvider:PreloadAsync(toPreload)
					end)
				end)
			end
			if builtCount % 6 == 0 then
				task.wait()
			end
		end
	end
	if #batch > 0 then
		local toPreload = batch
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync(toPreload)
			end)
		end)
	end

	-- Pass 2: if server finishes populating any remaining weapon models after client join, warm them immediately
	weapons.ChildAdded:Connect(function(child)
		if child:IsA("Model") and not preloadedIds[child.Name] then
			task.defer(function()
				if not child.Parent then
					return
				end
				warmId(child.Name)
				pcall(function()
					ContentProvider:PreloadAsync({ child })
				end)
			end)
		end
	end)
end)

local function createRollCore(pos: Vector3): (Model, Part, Part)
	local core = Instance.new("Model")
	core.Name = "ForgeRollCore"

	local outer = Instance.new("Part")
	outer.Name = "OuterCrystal"
	outer.Size = Vector3.new(1.65, 1.65, 1.65)
	outer.Material = Enum.Material.Neon
	outer.Color = Color3.fromRGB(255, 196, 72)
	outer.Transparency = 0.22
	outer.Anchored = true
	outer.CanCollide = false
	outer.CanTouch = false
	outer.CanQuery = false
	outer.CastShadow = false
	outer.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(45), 0, math.rad(45))
	outer.Parent = core

	local inner = Instance.new("Part")
	inner.Name = "InnerEmber"
	inner.Shape = Enum.PartType.Ball
	inner.Size = Vector3.new(0.92, 0.92, 0.92)
	inner.Material = Enum.Material.Neon
	inner.Color = Color3.new(1, 1, 1)
	inner.Transparency = 0.05
	inner.Anchored = true
	inner.CanCollide = false
	inner.CanTouch = false
	inner.CanQuery = false
	inner.CastShadow = false
	inner.CFrame = CFrame.new(pos)
	inner.Parent = core

	core.WorldPivot = CFrame.new(pos)
	core.Parent = worldVisualFolder
	return core, outer, inner
end

local function fxPart(name: string, shape: Enum.PartType?, color: Color3, size: Vector3, cf: CFrame, transparency: number): Part
	local part = Instance.new("Part")
	part.Name = name
	if shape then
		part.Shape = shape
	end
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = transparency
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Size = size
	part.CFrame = cf
	part.Parent = worldVisualFolder
	return part
end

local function tweenOut(inst: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?)
	local tw = TweenService:Create(inst, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tw.Completed:Connect(function()
		inst:Destroy()
	end)
	tw:Play()
end

local function later(delaySec: number, fn: () -> ())
	if delaySec <= 0 then
		fn()
	else
		task.delay(delaySec, fn)
	end
end

-- Flat expanding shockwave ring at the pedestal base.
local function spawnRing(pos: Vector3, color: Color3, diameter: number, delaySec: number)
	later(delaySec, function()
		local base = pos - Vector3.new(0, 1.2, 0)
		local flat = CFrame.Angles(0, 0, math.rad(90))
		local ring = fxPart("ForgeRevealRing", Enum.PartType.Cylinder, color, Vector3.new(0.14, 1.6, 1.6), CFrame.new(base) * flat, 0.12)
		tweenOut(ring, 0.36 + diameter * 0.02, {
			Size = Vector3.new(0.06, diameter, diameter),
			Transparency = 1,
			CFrame = CFrame.new(base + Vector3.new(0, 0.35, 0)) * flat,
		})
	end)
end

-- Legendary+: a column of light shooting up from the pedestal.
local function spawnPillar(pos: Vector3, color: Color3, height: number, seconds: number)
	local base = pos - Vector3.new(0, 1.2, 0)
	local upright = CFrame.Angles(0, 0, math.rad(90))
	local pillar = fxPart("ForgeRevealPillar", Enum.PartType.Cylinder, color, Vector3.new(0.4, 1.2, 1.2), CFrame.new(base) * upright, 0.05)
	local core = fxPart("ForgeRevealPillarCore", Enum.PartType.Cylinder, WHITE, Vector3.new(0.4, 0.5, 0.5), CFrame.new(base) * upright, 0)
	local top = CFrame.new(base + Vector3.new(0, height * 0.5, 0)) * upright
	TweenService:Create(pillar, TweenInfo.new(seconds * 0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(height, 2.6, 2.6), CFrame = top }):Play()
	TweenService:Create(core, TweenInfo.new(seconds * 0.35, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(height, 0.9, 0.9), CFrame = top }):Play()
	task.delay(seconds * 0.35, function()
		if pillar.Parent then
			tweenOut(pillar, seconds * 0.65, { Size = Vector3.new(height, 0.2, 0.2), Transparency = 1 })
		end
		if core.Parent then
			tweenOut(core, seconds * 0.5, { Size = Vector3.new(height, 0.05, 0.05), Transparency = 1 })
		end
	end)
end

local function spawnOneShotEmitter(pos: Vector3, count: number, configure: (ParticleEmitter) -> (), lifetime: number)
	local host = fxPart("ForgeRevealEmitter", nil, WHITE, Vector3.new(0.2, 0.2, 0.2), CFrame.new(pos), 1)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	configure(emitter)
	emitter.Parent = host
	emitter:Emit(count)
	task.delay(lifetime, function()
		host:Destroy()
	end)
end

-- Legendary+: embers fountaining up and drifting down.
local function spawnEmbers(pos: Vector3, color: Color3, count: number)
	spawnOneShotEmitter(pos - Vector3.new(0, 1.0, 0), count, function(e)
		e.Texture = SPARK_TEXTURE
		e.Color = ColorSequence.new(WHITE, color)
		e.Lifetime = NumberRange.new(0.9, 1.6)
		e.Speed = NumberRange.new(9, 15)
		e.SpreadAngle = Vector2.new(22, 22)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = Vector3.new(0, -14, 0)
		e.Drag = 0.6
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.32), NumberSequenceKeypoint.new(1, 0) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	end, 2.0)
end

-- Exalted+: rays fanning out from behind the weapon.
local function spawnGodRays(pos: Vector3, color: Color3, count: number)
	for i = 1, count do
		local yaw = (i / count) * math.pi * 2
		local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(0, 0, math.rad(55)) * CFrame.new(0, 3.2, 0)
		local ray = fxPart("ForgeRevealRay", nil, color:Lerp(WHITE, 0.35), Vector3.new(0.22, 0.4, 0.05), cf, 0.15)
		tweenOut(ray, 0.95, {
			Size = Vector3.new(0.5, 6.4, 0.05),
			Transparency = 1,
			CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw + 0.5, 0) * CFrame.Angles(0, 0, math.rad(55)) * CFrame.new(0, 4.4, 0),
		}, Enum.EasingStyle.Sine)
	end
end

-- Mythical+: a white rift flash that swallows the pedestal for a beat.
local function spawnRiftFlash(pos: Vector3, color: Color3)
	local flash = fxPart("ForgeRevealRift", Enum.PartType.Ball, WHITE, Vector3.new(1, 1, 1), CFrame.new(pos), 0.05)
	tweenOut(flash, 0.32, { Size = Vector3.new(8.5, 8.5, 8.5), Transparency = 1, Color = color })
end

-- Mythical+: a short jagged bolt near the pedestal.
local function spawnBolt(pos: Vector3, color: Color3, radius: number)
	local a = pos + Vector3.new((math.random() - 0.5) * radius, (math.random() - 0.2) * radius, (math.random() - 0.5) * radius)
	local b = pos + Vector3.new((math.random() - 0.5) * radius * 0.4, (math.random() - 0.5) * 0.6, (math.random() - 0.5) * radius * 0.4)
	local mid = (a + b) * 0.5 + Vector3.new((math.random() - 0.5) * 0.8, (math.random() - 0.5) * 0.8, (math.random() - 0.5) * 0.8)
	for _, seg in ipairs({ { a, mid }, { mid, b } }) do
		local from, to = seg[1], seg[2]
		local len = (to - from).Magnitude
		if len > 0.05 then
			local bolt = fxPart("ForgeRollBolt", nil, color:Lerp(WHITE, 0.55), Vector3.new(0.07, 0.07, len), CFrame.lookAt((from + to) * 0.5, to), 0)
			tweenOut(bolt, 0.12, { Transparency = 1 })
		end
	end
end

-- Enhanced: a ring of runes that flares out from the base. Staves reuse it as their arcane circle.
local function spawnRuneSheen(pos: Vector3, color: Color3)
	local base = pos - Vector3.new(0, 1.15, 0)
	local count = 10
	for i = 1, count do
		local yaw = (i / count) * math.pi * 2
		local rune = fxPart("ForgeRevealRune", nil, color, Vector3.new(0.34, 0.05, 0.14), CFrame.new(base) * CFrame.Angles(0, yaw, 0) * CFrame.new(0.6, 0, 0), 0.05)
		tweenOut(rune, 0.7, {
			CFrame = CFrame.new(base + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, yaw + 1.2, 0) * CFrame.new(2.1, 0, 0),
			Transparency = 1,
		}, Enum.EasingStyle.Quint)
	end
	spawnOneShotEmitter(pos, 14, function(e)
		e.Texture = SPARKLE_TEXTURE
		e.Color = ColorSequence.new(WHITE, color)
		e.Lifetime = NumberRange.new(0.5, 0.9)
		e.Speed = NumberRange.new(2, 4)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	end, 1.2)
end

-- Gildforged: gold filigree burst.
local function spawnFiligree(pos: Vector3)
	spawnOneShotEmitter(pos, 36, function(e)
		e.Texture = SPARKLE_TEXTURE
		e.Color = ColorSequence.new(Color3.fromRGB(255, 250, 225), GILD_COLOR)
		e.Lifetime = NumberRange.new(0.6, 1.2)
		e.Speed = NumberRange.new(4, 9)
		e.Drag = 2
		e.SpreadAngle = Vector2.new(180, 180)
		e.RotSpeed = NumberRange.new(-180, 180)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.4, 0.35), NumberSequenceKeypoint.new(1, 0) })
	end, 1.5)
	spawnRing(pos, GILD_COLOR, 5.6, 0.12)
end

-- Daggers: a crossed pair of slashes.
local function spawnSlashX(pos: Vector3, color: Color3)
	for _, roll in ipairs({ math.rad(40), math.rad(-40) }) do
		local cf = CFrame.lookAt(pos, Workspace.CurrentCamera and Workspace.CurrentCamera.CFrame.Position or pos + Vector3.zAxis) * CFrame.Angles(0, 0, roll)
		local slash = fxPart("ForgeRevealSlash", nil, color:Lerp(WHITE, 0.5), Vector3.new(0.1, 0.4, 0.05), cf, 0)
		tweenOut(slash, 0.24, { Size = Vector3.new(0.04, 4.2, 0.05), Transparency = 1 })
	end
end

-- Bows: a streak loosed straight up.
local function spawnStreak(pos: Vector3, color: Color3)
	local streak = fxPart("ForgeRevealStreak", nil, color:Lerp(WHITE, 0.45), Vector3.new(0.12, 1.4, 0.12), CFrame.new(pos + Vector3.new(0, 1.2, 0)), 0)
	tweenOut(streak, 0.3, { CFrame = CFrame.new(pos + Vector3.new(0, 11, 0)), Size = Vector3.new(0.05, 3.2, 0.05), Transparency = 1 })
end

-- Tomes: pages fanning out.
local function spawnPages(pos: Vector3, color: Color3)
	spawnOneShotEmitter(pos, 16, function(e)
		e.Color = ColorSequence.new(Color3.fromRGB(255, 248, 230), color:Lerp(WHITE, 0.6))
		e.LightEmission = 0.4
		e.Lifetime = NumberRange.new(0.7, 1.2)
		e.Speed = NumberRange.new(3, 6)
		e.Drag = 2.5
		e.SpreadAngle = Vector2.new(70, 70)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = Vector3.new(0, -2, 0)
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-220, 220)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.32), NumberSequenceKeypoint.new(1, 0.18) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.7, 0.2), NumberSequenceKeypoint.new(1, 1) })
	end, 1.5)
end

-- Owner-only camera shake for heavy reveals (skipped with Reduce Motion).
local shakeUntil, shakeDuration, shakeStrength = 0, 0.01, 0
local function addShake(strength: number, duration: number)
	if strength <= 0 or UIFeel.ReducedMotion() then
		return
	end
	local now = os.clock()
	shakeStrength = math.max(if now < shakeUntil then shakeStrength else 0, strength)
	shakeDuration = math.max(0.01, duration)
	shakeUntil = now + shakeDuration
end
RunService:BindToRenderStep("ForgeRevealShake", Enum.RenderPriority.Camera.Value + 1, function()
	local now = os.clock()
	if now >= shakeUntil then
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local k = (shakeUntil - now) / shakeDuration
	local a = math.rad(1.8) * shakeStrength * k
	camera.CFrame *= CFrame.Angles((math.random() - 0.5) * a, (math.random() - 0.5) * a, (math.random() - 0.5) * a * 0.5)
end)

local function playOwnerSfx(owned: boolean, name: string, pitch: number?)
	if owned then
		UIFeel.Sfx(name, pitch)
	end
end

-- Roll extras around the core, scaled by grade: gyroscope rings of neon segments (1 ring Common-Uncommon,
-- 2 Rare-Superior, 3 Legendary+), a rune circle on the pedestal that tightens as the roll goes on, motes pulled
-- into the core, and a light column that widens. All parented to the core model, so destroyRollCore clears them.
local function buildRollExtras(state: PedestalVisual, core: Model, pos: Vector3)
	local p = state.Profile
	state.RollSegments = {}
	local ringCount = if p.Rank >= 5 then 3 elseif p.Rank >= 3 then 2 else 1
	local segCount = 8 + p.Rank
	for r = 1, ringCount do
		for i = 1, segCount do
			local seg = fxPart("RollRingSeg", nil, WHITE, Vector3.new(0.09, 0.09, 0.42), CFrame.new(pos), 0.05)
			seg.Parent = core
			table.insert(state.RollSegments, { Part = seg, Kind = "RING", Index = i, Count = segCount, Ring = r })
		end
	end
	local runeCount = 6 + p.Rank
	for i = 1, runeCount do
		local rune = fxPart("RollRune", nil, WHITE, Vector3.new(0.42, 0.05, 0.14), CFrame.new(pos), 0.15)
		rune.Parent = core
		table.insert(state.RollSegments, { Part = rune, Kind = "RUNE", Index = i, Count = runeCount, Ring = 0 })
	end

	local host = Instance.new("Part")
	host.Name = "RollFxHost"
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanTouch = false
	host.CanQuery = false
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.CFrame = CFrame.new(pos)
	host.Parent = core

	local motes = Instance.new("ParticleEmitter")
	motes.Name = "RollMotes"
	motes.Texture = SPARK_TEXTURE
	motes.Shape = Enum.ParticleEmitterShape.Sphere
	motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	motes.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
	motes.Rate = 10
	motes.Lifetime = NumberRange.new(0.35, 0.5)
	motes.Speed = NumberRange.new(6, 9)
	motes.LightEmission = 1
	motes.LightInfluence = 0
	motes.Color = ColorSequence.new(WHITE)
	motes.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.6, 0.22), NumberSequenceKeypoint.new(1, 0) })
	motes.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.1), NumberSequenceKeypoint.new(1, 0.4) })
	-- The sphere shape takes its radius from the host part's size.
	host.Size = Vector3.new(6, 6, 6)
	motes.Parent = host
	state.RollMotes = motes

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, -1.2, 0)
	a0.Parent = host
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, 6 + p.Rank, 0)
	a1.Parent = host
	local column = Instance.new("Beam")
	column.Name = "RollColumn"
	column.Attachment0 = a0
	column.Attachment1 = a1
	column.FaceCamera = true
	column.LightEmission = 1
	column.LightInfluence = 0
	column.Width0 = 0.2
	column.Width1 = 0.05
	column.Color = ColorSequence.new(WHITE)
	column.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	column.Parent = host
	state.RollColumn = column
end

local function paintRollExtras(state: PedestalVisual, color: Color3)
	for _, o in state.RollSegments do
		o.Part.Color = if o.Kind == "RUNE" then color:Lerp(WHITE, 0.2) else color
	end
	if state.RollMotes then
		state.RollMotes.Color = ColorSequence.new(WHITE, color)
	end
	if state.RollColumn then
		state.RollColumn.Color = ColorSequence.new(color:Lerp(WHITE, 0.4), color)
	end
end

-- Per frame: rings gyrate faster as the roll goes on, runes close in, the column widens, motes thicken.
local function updateRollExtras(state: PedestalVisual, basePos: Vector3, corePos: Vector3, a: number, progress: number)
	local rank = state.Profile.Rank
	for _, o in state.RollSegments do
		local theta = (o.Index - 1) / o.Count * math.pi * 2
		if o.Kind == "RING" then
			local dir = if o.Ring % 2 == 0 then -1 else 1
			local tilt = CFrame.Angles(math.rad(60 * o.Ring) + a * 0.35 * o.Ring, a * 0.5, math.rad(25 * o.Ring))
			local radius = 1.25 + 0.22 * o.Ring + 0.15 * math.sin(a * 3 + o.Ring)
			local ang = theta + a * (1.6 + 0.5 * o.Ring) * dir
			local local_ = Vector3.new(math.cos(ang) * radius, 0, math.sin(ang) * radius)
			local tangent = Vector3.new(-math.sin(ang), 0, math.cos(ang)) * dir
			local worldPos = corePos + tilt:VectorToWorldSpace(local_)
			o.Part.CFrame = CFrame.lookAt(worldPos, worldPos + tilt:VectorToWorldSpace(tangent))
		else
			local radius = 2.1 - 0.7 * progress
			local ang = theta + a * 0.6
			local center = basePos + Vector3.new(math.cos(ang) * radius, -1.15, math.sin(ang) * radius)
			o.Part.CFrame = CFrame.new(center) * CFrame.Angles(0, -ang, 0)
		end
	end
	if state.RollMotes then
		state.RollMotes.Rate = 8 + progress * (10 + 8 * rank)
	end
	if state.RollColumn then
		state.RollColumn.Width0 = 0.15 + progress * (0.4 + 0.18 * rank)
	end
end

local function destroyRollCore(state: PedestalVisual)
	if state.RollCore then
		state.RollCore:Destroy()
		state.RollCore = nil
		state.RollOuterPart = nil
		state.RollInnerPart = nil
	end
	state.RollSegments = {}
	state.RollMotes = nil
	state.RollColumn = nil
end

local function destroyPendingWeapon(state: PedestalVisual)
	if state.PendingWeaponModel then
		state.PendingWeaponModel:Destroy()
		state.PendingWeaponModel = nil
	end
	state.PendingEmitters = {}
end

local function destroyIdleFx(state: PedestalVisual)
	if state.IdleFx then
		state.IdleFx:Destroy()
	end
	state.IdleFx = nil
	state.IdleOrbiters = {}
	state.IdleEmitters = {}
	state.IdleBeams = {}
	state.IdleShown = -1
end

-- Resting look for the weapon on its pedestal: Legendary+ rising embers, Exalted+ light shaft and an
-- orbiting crown, Mythical+ orbiting shards, Enhanced a circling rune ring, Gildforged gold glints.
local function buildIdleFx(state: PedestalVisual)
	destroyIdleFx(state)
	local p = state.Profile
	if p.IdleAura <= 0 and not p.RunicSheen and not p.Filigree then
		return
	end
	local color = state.TargetColor
	local pos = state.Anchor.WorldPosition
	local fx = Instance.new("Model")
	fx.Name = "PedestalIdleFx_" .. state.Pedestal.Name

	local host = Instance.new("Part")
	host.Name = "AuraHost"
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanTouch = false
	host.CanQuery = false
	host.Size = Vector3.new(2.4, 0.2, 2.4)
	host.CFrame = CFrame.new(pos - Vector3.new(0, 1.1, 0))
	host.Parent = fx

	local function addOrbiter(kind: string, index: number, count: number, part: BasePart)
		part.Parent = fx
		table.insert(state.IdleOrbiters, { Part = part, Kind = kind, Index = index, Count = count })
	end

	if p.IdleAura > 0 then
		local embers = Instance.new("ParticleEmitter")
		embers.Name = "IdleEmbers"
		embers.Texture = SPARK_TEXTURE
		embers.Rate = p.IdleAura
		embers.Lifetime = NumberRange.new(1.2, 2.0)
		embers.Speed = NumberRange.new(1.0, 2.2)
		embers.SpreadAngle = Vector2.new(16, 16)
		embers.EmissionDirection = Enum.NormalId.Top
		embers.Acceleration = Vector3.new(0, 0.5, 0)
		embers.Color = ColorSequence.new(WHITE, color)
		embers.LightEmission = 1
		embers.LightInfluence = 0
		embers.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 0) })
		embers.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
		embers.Parent = host
		table.insert(state.IdleEmitters, embers)
	end

	if p.GodRays then
		local a0 = Instance.new("Attachment")
		a0.Parent = host
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, 7.5, 0)
		a1.Parent = host
		local shaft = Instance.new("Beam")
		shaft.Name = "IdleShaft"
		shaft.Attachment0 = a0
		shaft.Attachment1 = a1
		shaft.FaceCamera = true
		shaft.LightEmission = 1
		shaft.LightInfluence = 0
		shaft.Width0 = 2.2
		shaft.Width1 = 0.5
		shaft.Color = ColorSequence.new(color:Lerp(WHITE, 0.3))
		shaft.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.72), NumberSequenceKeypoint.new(1, 1) })
		shaft.Parent = host
		table.insert(state.IdleBeams, shaft)
	end

	local function orbitPart(name: string, size: Vector3, partColor: Color3, transparency: number): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Material = Enum.Material.Neon
		part.Color = partColor
		part.Transparency = transparency
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Size = size
		part.CFrame = CFrame.new(pos)
		return part
	end

	if p.Crown then
		for i = 1, 5 do
			addOrbiter("CROWN", i, 5, orbitPart("CrownGem", Vector3.new(0.2, 0.2, 0.2), color:Lerp(WHITE, 0.25), 0.05))
		end
	end
	if p.Shards then
		for i = 1, 3 do
			addOrbiter("SHARD", i, 3, orbitPart("OrbitShard", Vector3.new(0.16, 0.75, 0.3), color:Lerp(WHITE, 0.15), 0.1))
		end
	end
	if p.RunicSheen then
		for i = 1, 8 do
			addOrbiter("RUNE", i, 8, orbitPart("RuneGlyph", Vector3.new(0.3, 0.04, 0.12), ENHANCED_COLOR, 0.25))
		end
		local glint = Instance.new("ParticleEmitter")
		glint.Name = "IdleRuneGlint"
		glint.Texture = SPARKLE_TEXTURE
		glint.Rate = 3
		glint.Lifetime = NumberRange.new(0.6, 1.1)
		glint.Speed = NumberRange.new(0.3, 0.8)
		glint.SpreadAngle = Vector2.new(180, 180)
		glint.Color = ColorSequence.new(WHITE, ENHANCED_COLOR)
		glint.LightEmission = 1
		glint.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.4, 0.28), NumberSequenceKeypoint.new(1, 0) })
		glint.Parent = host
		table.insert(state.IdleEmitters, glint)
	end
	if p.Filigree then
		local att = Instance.new("Attachment")
		att.Position = Vector3.new(0, 1.1, 0)
		att.Parent = host
		local gold = Instance.new("ParticleEmitter")
		gold.Name = "IdleGildGlint"
		gold.Texture = SPARKLE_TEXTURE
		gold.Rate = 2.5
		gold.Shape = Enum.ParticleEmitterShape.Sphere
		gold.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		gold.Lifetime = NumberRange.new(0.5, 0.9)
		gold.Speed = NumberRange.new(0, 0.2)
		gold.RotSpeed = NumberRange.new(-120, 120)
		gold.Color = ColorSequence.new(Color3.fromRGB(255, 250, 225), GILD_COLOR)
		gold.LightEmission = 1
		gold.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.4, 0.45), NumberSequenceKeypoint.new(1, 0) })
		gold.Parent = att
		table.insert(state.IdleEmitters, gold)
	end

	fx.Parent = worldVisualFolder
	state.IdleFx = fx
end

-- Moves crown gems, shards and runes around the resting weapon.
local function updateIdleOrbiters(state: PedestalVisual, basePos: Vector3, t: number, reduced: boolean)
	local time = if reduced then 0 else t
	for _, o in state.IdleOrbiters do
		local frac = (o.Index - 1) / o.Count * math.pi * 2
		local cf: CFrame
		if o.Kind == "CROWN" then
			local yaw = time * 1.3 + frac
			local center = basePos + Vector3.new(0, state.ModelHalfHeight + 0.4, 0)
			cf = CFrame.new(center + Vector3.new(math.cos(yaw) * 0.75, math.sin(time * 2 + frac) * 0.06, math.sin(yaw) * 0.75))
				* CFrame.Angles(math.rad(45), time * 2, math.rad(45))
		elseif o.Kind == "SHARD" then
			local yaw = -time * 0.9 + frac
			local center = basePos + Vector3.new(math.cos(yaw) * 1.9, math.sin(time * 1.6 + frac) * 0.35, math.sin(yaw) * 1.9)
			cf = CFrame.lookAt(center, basePos) * CFrame.Angles(0, 0, math.sin(time + frac) * 0.4)
		else
			local yaw = time * 0.55 + frac
			local center = basePos + Vector3.new(math.cos(yaw) * 1.5, -1.15, math.sin(yaw) * 1.5)
			cf = CFrame.new(center) * CFrame.Angles(0, -yaw, 0)
		end
		o.Part.CFrame = cf
	end
end

-- Particles and the shaft hide with distance or Reduce Motion; runes and gems hide only with distance.
local function setIdleFxVisible(state: PedestalVisual, visible: boolean, reduced: boolean)
	local key = if not visible then 0 elseif reduced then 1 else 2
	if state.IdleShown == key then
		return
	end
	state.IdleShown = key
	for _, e in state.IdleEmitters do
		e.Enabled = key == 2
	end
	for _, b in state.IdleBeams do
		b.Enabled = key == 2
	end
	for _, o in state.IdleOrbiters do
		o.Part.Transparency = if visible then (if o.Kind == "RUNE" then 0.25 elseif o.Kind == "SHARD" then 0.1 else 0.05) else 1
	end
end

-- The reveal moment, scaled by grade and variant (ForgeRevealRules.Profile).
local function fireRevealFx(state: PedestalVisual, pos: Vector3, owned: boolean)
	local p = state.Profile
	local color = state.TargetColor
	local accent = if p.Filigree then GILD_COLOR elseif p.RunicSheen then ENHANCED_COLOR else color:Lerp(WHITE, 0.4)
	state.BurstEmitter.Color = ColorSequence.new(WHITE, color)
	state.BurstPart.Position = pos
	state.BurstEmitter:Emit(p.Burst)
	for i = 1, p.Rings do
		spawnRing(pos, if i == 1 then color else accent, p.RingDiameter * (1 + 0.18 * (i - 1)), (i - 1) * 0.09)
	end
	if p.Pillar then
		spawnPillar(pos, if p.Filigree then GILD_COLOR else color, 9 + 3 * math.max(0, p.Rank - 5), 0.55 + 0.12 * math.max(0, p.Rank - 5))
	end
	if p.Embers then
		spawnEmbers(pos, color, 16 + 10 * (p.Rank - 5))
	end
	if p.GodRays then
		spawnGodRays(pos, color, if p.Rank >= 7 then 10 else 7)
	end
	if p.RiftFlash then
		spawnRiftFlash(pos, color)
		for _ = 1, 3 do
			spawnBolt(pos, color, 4.5)
		end
	end
	if p.RunicSheen then
		spawnRuneSheen(pos, ENHANCED_COLOR)
	end
	if p.Filigree then
		spawnFiligree(pos)
	end

	local sting = GRADE_SFX[p.Rank] or "Click"
	if owned then
		UIFeel.Sfx(sting)
		if p.Rank >= 5 then
			UIFeel.Sfx("AuraPowerUp")
		end
		if p.Rank >= 7 then
			UIFeel.Sfx("LightningArc")
		end
		if p.Rank >= 6 then
			UIFeel.Haptic("Impact")
		end
	elseif p.Rank >= 6 then
		-- Nearby Masters hear an Exalted+ pull land.
		pcall(function()
			AudioManager.Play3D(sting, pos)
		end)
	end
end

-- The weapon-type hit partway through the reveal (ForgeRevealRules.ImpactAt).
local function fireImpactFx(state: PedestalVisual, pos: Vector3, owned: boolean, showFx: boolean)
	local p = state.Profile
	local color = state.TargetColor
	if showFx then
		if p.Motion == "STAB" then
			spawnRing(pos, color:Lerp(WHITE, 0.5), 2.8, 0)
			state.BurstEmitter.Color = ColorSequence.new(WHITE, color)
			state.BurstEmitter:Emit(10)
		elseif p.Motion == "TWIN_SPIN" then
			spawnSlashX(pos, color)
		elseif p.Motion == "DRAW" then
			spawnStreak(pos, color)
		elseif p.Motion == "SLAM" then
			spawnRing(pos, color, p.RingDiameter * 0.85, 0)
			state.BurstEmitter.Color = ColorSequence.new(WHITE, color)
			state.BurstEmitter:Emit(16)
		elseif p.Motion == "LEVITATE" then
			spawnRuneSheen(pos, color:Lerp(WHITE, 0.2))
		elseif p.Motion == "PAGE_FAN" then
			spawnPages(pos, color)
		end
	end
	if owned then
		playOwnerSfx(owned, MOTION_SFX[p.Motion] or "Click")
		-- Every reveal lands with a hit; heavier for the axe and for better tiers.
		local shake = 0.14 + 0.05 * p.Rank + p.Shake + (if p.Motion == "SLAM" then 0.2 else 0)
		addShake(shake, 0.3 + 0.15 * p.Shake)
	end
end

local function clearGradient(label: TextLabel)
	local existing = label:FindFirstChild("TierGradient")
	if existing then
		existing:Destroy()
	end
end

local WEAPON_TYPE_NAMES: { [string]: string } = {
	SWORD_SHIELD = "Sword & Shield",
	DAGGERS = "Daggers",
	BOW = "Bow",
	AXE = "Greataxe",
	STAFF = "Staff",
	TOME = "Tome",
}

-- Exalted+ on the local Master's own pedestal: queue the camera close-up (ForgeRollCinematic checks the
-- Overview toggle and Reduce Motion).
local function queueCinematic(state: PedestalVisual)
	if state.Profile.Rank < ForgeRevealRules.CINEMATIC_MIN_RANK or not isOwnedByLocalPlayer(state.Plot) then
		return
	end
	local templateId = state.Pedestal:GetAttribute("TemplateId")
	local seed = if type(templateId) == "string" then ArtifactCatalog.Seeds[templateId] else nil
	local rarityInfo = ArtifactCatalog.GetRarityInfo(state.TargetTier)
	local typeName = if seed and seed.Type then (WEAPON_TYPE_NAMES[seed.Type] or seed.Type) else "Weapon"
	local variant = state.Profile.Variant
	ForgeRollCinematic.Queue({
		Tier = state.TargetTier,
		Pedestal = state.Pedestal,
		Anchor = state.Anchor,
		Color = state.TargetColor,
		GradeName = string.upper(rarityInfo.Name),
		WeaponName = if seed then seed.DisplayName else state.NameLabel.Text,
		Subtitle = if variant ~= "Standard" then string.format("%s  ·  %s", string.upper(typeName), string.upper(variant)) else string.upper(typeName),
		Model = state.WeaponModel,
		Scale = state.BaseScale,
		WeaponType = if seed then seed.Type else nil,
		Line = if seed then seed.Description else nil,
	})
end

local function revealPedestalWeapon(state: PedestalVisual, playVfx: boolean)
	destroyRollCore(state)
	local model = state.PendingWeaponModel
	if not model then
		state.AnimPhase = "IDLE"
		return
	end
	state.PendingWeaponModel = nil

	if state.WeaponModel then
		state.WeaponModel:Destroy()
	end
	state.WeaponModel = model
	state.BaseScale = state.PendingBaseScale
	state.ModelHalfHeight = state.PendingHalfHeight
	state.EmitterList = state.PendingEmitters
	state.PendingEmitters = {}

	local pos = state.Anchor.WorldPosition
	state.Billboard.StudsOffsetWorldSpace = Vector3.new(0, state.ModelHalfHeight + 0.85, 0)

	if state.RuneRing then
		state.RuneRing.Color = state.TargetColor
	end
	if state.Light then
		state.Light.Color = state.TargetColor
		state.Light.Range = state.TargetLightRange
		state.Light.Brightness = if playVfx then state.TargetLightBrightness * 2.4 else state.TargetLightBrightness
		state.Light.Enabled = true
	end
	state.GlowShown = -1 -- re-apply the distance cull to the new weapon next frame

	local reduced = UIFeel.ReducedMotion()
	if reduced or not playVfx then
		model:ScaleTo(state.BaseScale)
		model:PivotTo(CFrame.new(pos))
		model.Parent = worldVisualFolder
		state.AnimPhase = "IDLE"
	else
		local pose = ForgeRevealRules.MotionPose(state.Profile.Motion, 0)
		model:ScaleTo(math.max(0.05, state.BaseScale * pose.Scale))
		model:PivotTo(CFrame.new(pos + Vector3.new(0, pose.Y, 0)) * CFrame.Angles(pose.Tilt, 0, 0))
		model.Parent = worldVisualFolder
		state.AnimPhase = "REVEALING"
		state.RevealStart = os.clock()
		state.RevealDuration = state.Profile.RevealSeconds
		state.ImpactFired = false
	end
	buildIdleFx(state)

	local modalOpen = (_G :: any).IsAnyMasterModalOpen ~= nil and (_G :: any).IsAnyMasterModalOpen()
	state.Billboard.Enabled = not modalOpen
	state.TargetBeam.Color = ColorSequence.new(state.TargetColor)
	state.TargetBeam.Enabled = state.TargetMatched

	if playVfx and not reduced then
		fireRevealFx(state, pos, isOwnedByLocalPlayer(state.Plot))
	elseif playVfx and isOwnedByLocalPlayer(state.Plot) then
		UIFeel.Sfx(GRADE_SFX[state.Profile.Rank] or "Click")
	end
	if playVfx then
		queueCinematic(state)
	end
end

-- Lays out the card: rarity + variant, name and, on the owner's plot, a price line.
local function layoutLabel(state: PedestalVisual, priced: boolean)
	state.PriceLabel.Visible = priced
	state.Billboard.Size = if priced then LABEL_SIZE else LABEL_SIZE_UNPRICED
	state.RarityLabel.Size = UDim2.fromScale(1, if priced then 0.27 else 0.38)
	state.NameLabel.Size = UDim2.fromScale(1, if priced then 0.43 else 0.62)
	state.PriceLabel.Size = UDim2.fromScale(1, 0.3)
end

local function updatePedestalMetadata(state: PedestalVisual): (boolean, ArtifactCatalog.ArtifactSeed?, string)
	local pedestal = state.Pedestal
	local unlocked = pedestal:GetAttribute("Unlocked") == true
	setPedestalStoneVisible(pedestal, unlocked)

	local templateId = if unlocked and type(pedestal:GetAttribute("TemplateId")) == "string"
		then (pedestal:GetAttribute("TemplateId") :: string)
		else ""
	local seed = if templateId ~= "" then ArtifactCatalog.Seeds[templateId] else nil

	if not unlocked or not seed then
		destroyRollCore(state)
		destroyPendingWeapon(state)
		destroyIdleFx(state)
		if state.WeaponModel then
			state.WeaponModel:Destroy()
			state.WeaponModel = nil
		end
		state.EmitterList = {}
		state.TemplateId = ""
		state.LoadingTemplateId = ""
		state.LoadToken += 1
		state.AnimPhase = "IDLE"
		state.Billboard.Enabled = false
		state.TargetBeam.Enabled = false
		if state.Light then
			state.Light.Enabled = false
		end
		if state.RuneRing then
			state.RuneRing.Color = BRONZE_DEFAULT
		end
		return false, nil, ""
	end

	local tier = math.clamp(math.floor(seed.RarityTier or 1), 1, 16)
	local rarityInfo = ArtifactCatalog.GetRarityInfo(tier)
	local theme = BillboardThemes.Hero(tier)
	local costAttr = pedestal:GetAttribute("Cost")
	local cost = if type(costAttr) == "number" and costAttr > 0 then costAttr else ArtifactCatalog.GetPedestalCost(seed)
	local power = ArtifactCatalog.CalculateEffectiveStats(1, tier, nil, seed.TemplateId)

	state.TargetTier = tier
	state.TargetColor = rarityInfo.Color
	state.Profile = ForgeRevealRules.Profile(tier, seed.Type, seed.Variant, seed.IsHighStat)
	state.TargetLightBrightness = if tier >= 6 then 2.2 elseif tier >= 4 then 1.5 else 0.9
	state.TargetLightRange = if tier >= 6 then 13 else 9
	state.TargetMatched = pedestal:GetAttribute("TargetMatched") == true

	clearGradient(state.RarityLabel)
	local rarityText = string.upper(rarityInfo.Name)
	if state.Profile.Variant == "Gildforged" then
		rarityText ..= " · GILDFORGED"
	elseif state.Profile.Variant == "Enhanced" then
		rarityText ..= " · ENHANCED"
	end
	state.RarityLabel.Text = rarityText
	BillboardThemes.PaintTitle(state.RarityLabel, theme)
	if tier < 5 then
		state.RarityLabel.TextColor3 = rarityInfo.Color:Lerp(Color3.new(1, 1, 1), 0.28)
	end
	state.PlateStroke.Color = rarityInfo.Color

	state.NameLabel.Text = seed.DisplayName
	local owned = isOwnedByLocalPlayer(state.Plot)
	layoutLabel(state, owned)
	if owned then
		state.PriceLabel.Text = string.format("%s Gold · %s PWR", StatBalance.Format(cost), StatBalance.Format(power))
	end

	return true, seed, templateId
end

local function applyTierHighlight(cloned: Model, tier: number, targetColor: Color3)
	if tier >= 5 then
		local hl = Instance.new("Highlight")
		-- Highlight defaults to AlwaysOnTop, which drew Exalted+ weapons through the castle walls.
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.FillColor = targetColor
		hl.OutlineColor = targetColor:Lerp(Color3.new(1, 1, 1), 0.35)
		hl.FillTransparency = 0.88
		hl.OutlineTransparency = 0.15
		hl.Adornee = cloned
		hl.Parent = cloned
	end
end

local function queueWeaponClone(state: PedestalVisual, seed: ArtifactCatalog.ArtifactSeed, templateId: string)
	destroyPendingWeapon(state)
	state.TemplateId = templateId
	state.LoadToken += 1
	local myToken = state.LoadToken
	local tier = state.TargetTier
	local targetColor = state.TargetColor

	state.LoadingTemplateId = templateId
	local function install(entry: PreparedPrefab)
		if state.LoadToken ~= myToken then return end
		local cloned = entry.Template:Clone()
		applyTierHighlight(cloned, tier, targetColor)
		state.PendingWeaponModel = cloned
		state.PendingHalfHeight = entry.HalfHeight
		state.PendingBaseScale = entry.BaseScale
		state.PendingEmitters = collectEmitters(cloned)
		state.LoadingTemplateId = ""

		-- The roll may already have timed out, or a previous offer may still be revealing.
		if state.AnimPhase == "ROLLING" and os.clock() >= state.RollEndAt then
			revealPedestalWeapon(state, true)
		elseif state.AnimPhase ~= "QUEUED" and state.AnimPhase ~= "ROLLING" then
			revealPedestalWeapon(state, false)
		end
	end
	local cached = preparedCache[seed.ModelAssetId]
	if cached then
		install(cached)
		return
	end
	task.spawn(function()
		local retryDelay = 0.25
		while state.LoadToken == myToken do
			local entry = getOrBuildPreparedPrefab(seed.ModelAssetId)
			if entry then
				install(entry)
				return
			end
			task.wait(retryDelay)
			retryDelay = math.min(5, retryDelay * 2)
		end
	end)
end

local function refreshPedestalVisual(state: PedestalVisual)
	local ok, seed, templateId = updatePedestalMetadata(state)
	if not ok or not seed then
		return
	end

	local inRollSequence = state.AnimPhase == "QUEUED" or state.AnimPhase == "ROLLING"
	local alreadyLoaded = state.TemplateId == templateId and (state.WeaponModel ~= nil or state.PendingWeaponModel ~= nil)
	local alreadyLoading = state.LoadingTemplateId == templateId

	if inRollSequence then
		-- If TemplateId replicated slightly after RollBatchSeq, swap the pending clone without disrupting roll timing!
		if not alreadyLoaded and not alreadyLoading then
			queueWeaponClone(state, seed, templateId)
		end
		return
	end

	if alreadyLoaded or alreadyLoading then
		local modalOpen = (_G :: any).IsAnyMasterModalOpen ~= nil and (_G :: any).IsAnyMasterModalOpen()
		state.Billboard.Enabled = not modalOpen
		state.TargetBeam.Color = ColorSequence.new(state.TargetColor)
		state.TargetBeam.Enabled = state.TargetMatched
		return
	end

	queueWeaponClone(state, seed, templateId)
end

-- Starts a sequential 1-by-1 rolling animation across all unlocked pedestals of `forge`:
-- Pedestal 1 rolls -> reveals -> Pedestal 2 rolls -> reveals -> ... -> Pedestal N.
local function startSequentialForgeRoll(forge: Model)
	local slotDur = tonumber(forge:GetAttribute("RollSlotDuration")) or DEFAULT_SLOT_ROLL_SECONDS
	local totalDur = tonumber(forge:GetAttribute("RollTotalDuration"))
	-- Per-slot seconds from the server (ForgeRevealRules): better weapons roll longer.
	local schedule = ForgeRevealRules.Decode(forge:GetAttribute("RollSlotSchedule"))
	local reduced = UIFeel.ReducedMotion()

	local list: { PedestalVisual } = {}
	for _, state in activePedestals do
		if state.Forge == forge and state.Pedestal:GetAttribute("Unlocked") == true then
			table.insert(list, state)
		end
	end
	table.sort(list, function(a, b)
		return a.SlotIndex < b.SlotIndex
	end)
	if #list == 0 then
		return
	end

	local now = os.clock()
	local function slotSeconds(orderIdx: number): number
		if reduced then
			return ForgeRevealRules.REDUCED_SLOT_SECONDS
		end
		return schedule[orderIdx] or slotDur
	end
	local batchDuration = totalDur
	if not batchDuration then
		local sum = 0
		for i = 1, #list do
			sum += slotSeconds(i)
		end
		batchDuration = sum + ForgeRevealRules.MANUAL_SETTLE_SECONDS
	end
	local cursor = 0

	local plot = getPlotAncestor(forge)
	if isOwnedByLocalPlayer(plot) then
		localRollEndAt = math.max(localRollEndAt, now + batchDuration)
		setLocalRollAnimating(true)
	end

	for orderIdx, state in ipairs(list) do
		-- Clear previous weapon & hide billboard immediately across all pedestals
		destroyRollCore(state)
		destroyPendingWeapon(state)
		if state.WeaponModel then
			state.WeaponModel:Destroy()
			state.WeaponModel = nil
		end
		state.EmitterList = {}
		destroyIdleFx(state)
		state.Billboard.Enabled = false
		state.TargetBeam.Enabled = false
		if state.RuneRing then
			state.RuneRing.Color = BRONZE_DEFAULT
		end
		if state.Light then
			state.Light.Enabled = false
		end

		local dur = slotSeconds(orderIdx)
		local ok, seed, templateId = updatePedestalMetadata(state)
		if ok and seed then
			state.AnimPhase = "QUEUED"
			state.RollStartAt = now + cursor
			state.RollEndAt = state.RollStartAt + dur
			state.LastClimbTier = -1
			state.CrackFired = false
			state.LastBoltAt = 0
			-- Force a fresh clone even if the exact same TemplateId rolled again
			queueWeaponClone(state, seed, templateId)
		else
			state.AnimPhase = "IDLE"
		end
		cursor += dur
	end
end

local function detachPedestal(pedestal: Model)
	local state = activePedestals[pedestal]
	if not state then
		return
	end
	activePedestals[pedestal] = nil
	state.LoadToken += 1
	for _, conn in state.Connections do
		conn:Disconnect()
	end
	destroyRollCore(state)
	destroyPendingWeapon(state)
	destroyIdleFx(state)
	if state.WeaponModel then
		state.WeaponModel:Destroy()
	end
	state.BurstPart:Destroy()
	state.Billboard:Destroy()
end

local function attachPedestal(pedestal: Model)
	local root = pedestal:FindFirstChild("PedestalRoot")
	local anchor = root and root:FindFirstChild("DisplayAnchor")
	local existing = activePedestals[pedestal]
	if existing and existing.Anchor == anchor then
		return
	end
	if existing then detachPedestal(pedestal) end
	if not pedestal:IsDescendantOf(Workspace) then
		return
	end
	if not (root and root:IsA("BasePart") and anchor and anchor:IsA("Attachment")) then
		return
	end

	local runeRing = pedestal:FindFirstChild("RuneRing") :: BasePart?
	local burstPart = Instance.new("Part")
	burstPart.Name = "PedestalFx_" .. pedestal.Name
	burstPart.Size = Vector3.new(0.5, 0.5, 0.5)
	burstPart.Transparency = 1
	burstPart.Anchored = true
	burstPart.CanCollide = false
	burstPart.CanTouch = false
	burstPart.CanQuery = false
	burstPart.Position = anchor.WorldPosition
	burstPart.Parent = worldVisualFolder

	local light = Instance.new("PointLight")
	light.Enabled = false
	-- Shadowed so the rarity glow stops at the forge walls instead of bleeding onto their outer faces.
	light.Shadows = true
	light.Parent = burstPart

	local burstEmitter = Instance.new("ParticleEmitter")
	burstEmitter.Texture = SPARK_TEXTURE
	burstEmitter.LightEmission = 1
	burstEmitter.Rate = 0
	burstEmitter.Lifetime = NumberRange.new(0.28, 0.58)
	burstEmitter.Speed = NumberRange.new(5, 14)
	burstEmitter.SpreadAngle = Vector2.new(180, 180)
	burstEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.44),
		NumberSequenceKeypoint.new(1, 0),
	})
	burstEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.08),
		NumberSequenceKeypoint.new(1, 1),
	})
	burstEmitter.Parent = burstPart

	local beamAtt0 = Instance.new("Attachment")
	beamAtt0.Position = Vector3.new(0, -1.8, 0)
	beamAtt0.Parent = burstPart
	local beamAtt1 = Instance.new("Attachment")
	beamAtt1.Position = Vector3.new(0, 9.5, 0)
	beamAtt1.Parent = burstPart
	local targetBeam = Instance.new("Beam")
	targetBeam.Attachment0 = beamAtt0
	targetBeam.Attachment1 = beamAtt1
	targetBeam.FaceCamera = true
	targetBeam.LightEmission = 1
	targetBeam.LightInfluence = 0
	targetBeam.Width0 = 1.6
	targetBeam.Width1 = 0.2
	targetBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	targetBeam.Enabled = false
	targetBeam.Parent = burstPart

	-- Plated card (rarity, name, owner price) sized in studs. SizeOffset keeps the bottom edge on a
	-- fixed baseline above the weapon so the card grows upward, clear of the buy prompt hung below.
	-- Not tagged UnitNameplate: this controller already hides pedestal labels while a modal is open.
	local billboard: BillboardGui = New("BillboardGui", {
		Name = "PedestalLabel_" .. pedestal.Name,
		Adornee = anchor,
		Size = LABEL_SIZE,
		SizeOffset = Vector2.new(0, 0.5),
		StudsOffsetWorldSpace = Vector3.new(0, 2.35, 0),
		MaxDistance = LABEL_MAX_DISTANCE,
		AlwaysOnTop = false,
		LightInfluence = 0,
		ClipsDescendants = false,
		ResetOnSpawn = false,
		Enabled = false,
	}, billboardFolder)

	local plate: Frame = New("Frame", {
		Name = "Plate",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = BillboardThemes.Ink,
		BackgroundTransparency = 0.18,
		BorderSizePixel = 0,
	}, billboard)
	New("UICorner", { CornerRadius = UDim.new(0, 8) }, plate)
	local plateStroke: UIStroke = New("UIStroke", {
		Color = BRONZE_DEFAULT,
		Thickness = 1.5,
		Transparency = 0.1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, plate)
	New("UIPadding", {
		PaddingLeft = UDim.new(0.05, 0),
		PaddingRight = UDim.new(0.05, 0),
		PaddingTop = UDim.new(0.1, 0),
		PaddingBottom = UDim.new(0.1, 0),
	}, plate)
	New("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, plate)

	-- Text scales down to fit instead of truncating ("COMMO..."). TextScaled must be set last and
	-- TextWrapped left alone: TextScaled forces TextWrapped on, and setting TextWrapped = false
	-- afterwards silently turns TextScaled back off (the old labels' truncation bug).
	local function makeWorldLabel(name: string, order: number, font: Font, color: Color3, maxSize: number): TextLabel
		local lbl = BillboardThemes.Text(plate, font, "", maxSize, color)
		lbl.Name = name
		lbl.LayoutOrder = order
		lbl.AutomaticSize = Enum.AutomaticSize.None
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.TextTruncate = Enum.TextTruncate.None
		lbl.TextScaled = true
		New("UITextSizeConstraint", { MaxTextSize = maxSize }, lbl)
		return lbl
	end

	local rarityLabel = makeWorldLabel("Rarity", 1, Tokens.Fonts.Number, Tokens.Text.Gold, 18)
	local nameLabel = makeWorldLabel("ArtifactName", 2, Tokens.Fonts.Title, Tokens.Text.White, 24)
	local priceLabel = makeWorldLabel("Price", 3, Tokens.Fonts.Number, Tokens.Text.Gold, 16)
	priceLabel.Visible = false

	local plot = getPlotAncestor(pedestal)
	local forge = getForgeAncestor(pedestal)
	local slotIdx = math.clamp(tonumber(pedestal:GetAttribute("SlotIndex")) or 1, 1, 6)
	local state: PedestalVisual = {
		Pedestal = pedestal,
		Forge = forge,
		Plot = plot,
		SlotIndex = slotIdx,
		Anchor = anchor,
		RuneRing = runeRing,
		WeaponModel = nil,
		PendingWeaponModel = nil,
		PendingHalfHeight = 1.6,
		PendingBaseScale = 1,
		PendingEmitters = {},
		RollCore = nil,
		RollOuterPart = nil,
		RollSegments = {},
		RollMotes = nil,
		RollColumn = nil,
		RollInnerPart = nil,
		EmitterList = {},
		Light = light,
		BurstPart = burstPart,
		BurstEmitter = burstEmitter,
		TargetBeam = targetBeam,
		Billboard = billboard,
		RarityLabel = rarityLabel,
		NameLabel = nameLabel,
		PriceLabel = priceLabel,
		PlateStroke = plateStroke,
		TemplateId = "",
		LoadingTemplateId = "",
		LoadToken = 0,
		BaseScale = 1,
		ModelHalfHeight = 1.6,
		TargetTier = 1,
		TargetColor = BRONZE_DEFAULT,
		TargetLightBrightness = 0.9,
		TargetLightRange = 9,
		TargetMatched = false,
		AnimPhase = "IDLE",
		RollStartAt = 0,
		RollEndAt = 0,
		RevealStart = 0,
		LastClimbTier = -1,
		Profile = DEFAULT_PROFILE,
		RevealDuration = DEFAULT_PROFILE.RevealSeconds,
		ImpactFired = true,
		CrackFired = false,
		LastBoltAt = 0,
		IdleFx = nil,
		IdleOrbiters = {},
		IdleEmitters = {},
		IdleBeams = {},
		IdleShown = -1,
		GlowShown = -1,
		Phase = slotIdx * 0.95,
		Connections = {},
	}
	activePedestals[pedestal] = state

	-- Imported display meshes can stream in after the logical pedestal and its attachments.
	table.insert(state.Connections, pedestal.ChildAdded:Connect(function(child)
		if child:IsA("BasePart") and (child.Name == "RuneRing" or child.Name:match("^Crown_Pedestal_%d+$")) then
			child.Transparency = if pedestal:GetAttribute("Unlocked") == true then 0 else 1
			if child.Name == "RuneRing" then
				state.RuneRing = child
				child.Color = state.TargetColor
			end
		end
	end))
	for _, attr in ipairs({ "Unlocked", "TemplateId", "Cost", "TargetMatched" }) do
		table.insert(state.Connections, pedestal:GetAttributeChangedSignal(attr):Connect(function()
			refreshPedestalVisual(state)
		end))
	end
	if plot then
		table.insert(state.Connections, plot:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
			refreshPedestalVisual(state)
		end))
	end
	table.insert(state.Connections, pedestal.Destroying:Connect(function()
		detachPedestal(pedestal)
	end))
	table.insert(state.Connections, anchor.AncestryChanged:Connect(function()
		if not anchor:IsDescendantOf(pedestal) or not pedestal:IsDescendantOf(Workspace) then
			if activePedestals[pedestal] ~= state then return end
			detachPedestal(pedestal)
		end
	end))

	refreshPedestalVisual(state)
end

-- Forge Lever pull (LeverPullSeq, manual rerolls): the handle swings PullAngle degrees toward the Master
-- about its hinge and springs back, the rune face throws sparks and the ember conduit to the gallery flares.
-- Purely local: the server never moves the handle, so its rest pivot is cached on first use.
local leverRestPivot: { [Model]: CFrame } = {}
local leverPullToken: { [Model]: number } = {}

local function flashPart(target: Instance?, peakTransparency: number, restTransparency: number, seconds: number)
	if not (target and target:IsA("BasePart")) then
		return
	end
	target.Transparency = peakTransparency
	TweenService:Create(target, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = restTransparency,
	}):Play()
end

local function playLeverPull(forge: Model)
	local lever = forge:FindFirstChild("ForgeLever")
	local handle = lever and lever:FindFirstChild("LeverHandle")
	if not (handle and handle:IsA("Model")) then
		return
	end
	local runeFace = lever:FindFirstChild("LeverRuneFace")
	local owned = isOwnedByLocalPlayer(getPlotAncestor(forge))
	pcall(function()
		AudioManager.Play3D("ForgeHammer", handle:GetPivot().Position, 0.72)
	end)
	flashPart(lever:FindFirstChild("LeverConduit"), 0, 0.35, 0.9)
	if UIFeel.ReducedMotion() then
		return
	end
	local sparks = runeFace and runeFace:FindFirstChild("LeverSparks")
	if sparks and sparks:IsA("ParticleEmitter") then
		sparks:Emit(18)
	end
	if owned then
		addShake(0.16, 0.12)
	end

	local rest = leverRestPivot[handle]
	if not rest then
		rest = handle:GetPivot()
		leverRestPivot[handle] = rest
		handle.Destroying:Once(function()
			leverRestPivot[handle] = nil
			leverPullToken[handle] = nil
		end)
	end
	local token = (leverPullToken[handle] or 0) + 1
	leverPullToken[handle] = token
	local pullAngle = math.rad(tonumber(handle:GetAttribute("PullAngle")) or 75)
	local DOWN, HOLD, UP = 0.14, 0.1, 0.5
	task.spawn(function()
		local started = os.clock()
		while leverPullToken[handle] == token and handle.Parent do
			local t = os.clock() - started
			local angle: number
			if t < DOWN then
				local a = t / DOWN
				angle = pullAngle * a * a
			elseif t < DOWN + HOLD then
				angle = pullAngle
			elseif t < DOWN + HOLD + UP then
				local a = (t - DOWN - HOLD) / UP
				angle = pullAngle * (1 - TweenService:GetValue(a, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
			else
				handle:PivotTo(rest :: CFrame)
				break
			end
			handle:PivotTo((rest :: CFrame) * CFrame.Angles(angle, 0, 0))
			RunService.Heartbeat:Wait()
		end
	end)
end

-- Watch each Open Forge building for lever pulls, Anvil (Auto-Roll) strikes AND RollBatchSeq sequential rolls
local watchedForges: { [Instance]: { RBXScriptConnection } } = {}
local function watchForgeBuilding(forge: Model)
	if watchedForges[forge] then
		return
	end
	local conns: { RBXScriptConnection } = {}
	watchedForges[forge] = conns

	table.insert(conns, forge:GetAttributeChangedSignal("AnvilStrikeSeq"):Connect(function()
		local anvilFace = forge:FindFirstChild("AnvilFace", true)
		if anvilFace and anvilFace:IsA("BasePart") then
			local burst = anvilFace:FindFirstChild("AnvilStrikeBurst")
			if burst and burst:IsA("ParticleEmitter") and not UIFeel.ReducedMotion() then
				burst:Emit(24)
			end
			pcall(function()
				AudioManager.Play3D("ForgeHammer", anvilFace.Position)
			end)
			if isOwnedByLocalPlayer(getPlotAncestor(forge)) then
				addShake(0.22, 0.16)
			end
		end
	end))

	table.insert(conns, forge:GetAttributeChangedSignal("LeverPullSeq"):Connect(function()
		playLeverPull(forge)
	end))

	table.insert(conns, forge:GetAttributeChangedSignal("RollBatchSeq"):Connect(function()
		startSequentialForgeRoll(forge)
	end))

	table.insert(conns, forge.Destroying:Connect(function()
		local list = watchedForges[forge]
		watchedForges[forge] = nil
		if list then
			for _, c in list do
				c:Disconnect()
			end
		end
	end))
end

local function isPedestalModel(inst: Instance?): boolean
	return inst ~= nil
		and inst:IsA("Model")
		and inst.Parent ~= nil
		and inst.Parent.Name == "Pedestals"
		and string.sub(inst.Name, 1, 9) == "Pedestal_"
end

local function considerDescendant(inst: Instance)
	if inst:IsA("Model") then
		if inst.Name == "Building_Blacksmith" then
			watchForgeBuilding(inst)
		elseif isPedestalModel(inst) then
			task.spawn(attachPedestal, inst)
		end
	elseif inst.Name == "DisplayAnchor" and inst:IsA("Attachment") then
		local root = inst.Parent
		local ped = root and root.Parent
		if isPedestalModel(ped) then
			task.spawn(attachPedestal, ped :: Model)
		end
	end
end

task.spawn(function()
	local plots = Workspace:WaitForChild("WaitingRoomPlots")
	for _, desc in plots:GetDescendants() do
		considerDescendant(desc)
	end
	plots.DescendantAdded:Connect(considerDescendant)
end)

-- Hub-only: parked while the local player is on a tower floor (HubPresence).
RunService.RenderStepped:Connect(function()
	if HubPresence.InTower() then return end
	debug.profilebegin("ForgePedestals")
	local now = os.clock()
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	local reduced = UIFeel.ReducedMotion()
	local modalOpen = (_G :: any).IsAnyMasterModalOpen ~= nil and (_G :: any).IsAnyMasterModalOpen()
	local anyLocalRolling = false

	for pedestal, state in activePedestals do
		if not pedestal.Parent then
			detachPedestal(pedestal)
			continue
		end
		local basePos = state.Anchor.WorldPosition
		state.BurstPart.Position = basePos
		local dist = (basePos - eye).Magnitude
		local owned = isOwnedByLocalPlayer(state.Plot)

		if state.AnimPhase == "QUEUED" then
			if owned then
				anyLocalRolling = true
			end
			state.Billboard.Enabled = false
			if now >= state.RollStartAt then
				-- This pedestal's turn! Spawn the rolling Forge Core right here.
				state.AnimPhase = "ROLLING"
				state.LastClimbTier = -1
				if not reduced then
					destroyRollCore(state)
					local core, outer, inner = createRollCore(basePos)
					state.RollCore = core
					state.RollOuterPart = outer
					state.RollInnerPart = inner
					buildRollExtras(state, core, basePos)
					paintRollExtras(state, CLIMB_COLORS[1])
					-- The forge thumps as the core ignites.
					if owned then
						addShake(0.1 + 0.03 * state.Profile.Rank, 0.18)
						UIFeel.Sfx("SummonCharge", 0.9 + 0.05 * state.Profile.Rank)
					end
					if state.Light then
						state.Light.Enabled = true
						state.Light.Range = 10
						state.Light.Brightness = 1.8
					end
				end
			end
			continue
		end

		if state.AnimPhase == "ROLLING" then
			if owned then
				anyLocalRolling = true
			end
			state.Billboard.Enabled = false
			if now >= state.RollEndAt and (state.PendingWeaponModel ~= nil or now >= state.RollEndAt + 1.5) then
				revealPedestalWeapon(state, true)
			elseif state.RollCore and state.RollOuterPart and state.RollInnerPart and dist <= MAX_RENDER_DISTANCE then
				local profile = state.Profile
				local elapsed = math.max(0, now - state.RollStartAt)
				local span = math.max(0.05, state.RollEndAt - state.RollStartAt)
				local progress = math.clamp(elapsed / span, 0, 1)
				local nearFx = dist <= VFX_CULL_DISTANCE
				-- Upgrade-only climb: the core steps through rarity colours up to the rolled tier.
				local climb = ForgeRevealRules.ClimbTier(state.TargetTier, progress)
				local color = CLIMB_COLORS[climb] or state.TargetColor
				if climb ~= state.LastClimbTier then
					state.LastClimbTier = climb
					if not state.CrackFired then
						state.RollOuterPart.Color = color
					end
					if state.RuneRing then
						state.RuneRing.Color = color
					end
					if state.Light then
						state.Light.Color = color
						state.Light.Brightness = 1.4 + 0.25 * climb
					end
					if nearFx then
						state.BurstEmitter.Color = ColorSequence.new(WHITE, color)
						state.BurstEmitter:Emit(2 + climb)
					end
					paintRollExtras(state, color)
					if climb > 1 then
						playOwnerSfx(owned, "StarTick", 0.85 + 0.08 * climb)
						if owned then
							-- Each colour step lands with a knock that grows with the step.
							addShake(0.06 + 0.04 * climb, 0.14)
						end
					end
				end
				-- Legendary+: the core cracks white just before the reveal and starts to shudder.
				local cracked = profile.Crack and progress >= CRACK_AT
				if cracked and not state.CrackFired then
					state.CrackFired = true
					state.RollOuterPart.Color = WHITE
					state.RollInnerPart.Color = color
					if state.Light then
						state.Light.Color = WHITE
						state.Light.Brightness = 4 + profile.Rank * 0.4
					end
					if nearFx then
						state.BurstEmitter.Color = ColorSequence.new(WHITE, color)
						state.BurstEmitter:Emit(18 + 6 * (profile.Rank - 5))
					end
					playOwnerSfx(owned, if profile.Rank >= 6 then "VoidRiftCrack" else "SummonPulse")
					if owned then
						addShake(0.3 + profile.Shake * 0.6, 0.28)
					end
				end
				-- Mythical+: lightning crawls around the core in the back half of the roll.
				if profile.Lightning and progress >= 0.5 and nearFx and now - state.LastBoltAt > 0.1 then
					state.LastBoltAt = now
					spawnBolt(basePos, color, 3.2)
				end
				-- Spin accelerates over the roll, harder for better tiers; the core grows with the grade.
				local rush = 1 + progress * progress * (0.4 + 0.22 * profile.Rank)
				local size = 1.3 + 0.07 * profile.Rank
				local pulse = 1 + (0.1 + 0.025 * profile.Rank) * math.sin(elapsed * (24 + 4 * progress * profile.Rank))
				local hop = math.abs(math.sin(elapsed * 12)) * 0.48 - 0.15
				local jitter = if cracked
					then Vector3.new((math.random() - 0.5) * 0.14, (math.random() - 0.5) * 0.14, (math.random() - 0.5) * 0.14)
					else Vector3.zero
				local pos = basePos + Vector3.new(0, hop, 0) + jitter
				local a = elapsed * rush
				state.RollOuterPart.Size = Vector3.new(size, size, size) * pulse
				state.RollOuterPart.CFrame = CFrame.new(pos) * CFrame.Angles(a * 8.0, a * 14.5, a * 5.5)
				state.RollInnerPart.CFrame = CFrame.new(pos) * CFrame.Angles(-a * 9.5, a * 11.5, 0)
				if nearFx then
					updateRollExtras(state, basePos, pos, a, progress)
				end
				-- A low rumble builds under Superior+ rolls.
				if owned and profile.Rank >= 4 and progress > 0.35 then
					addShake(0.03 + 0.12 * progress * (profile.Rank - 3) / 4, 0.08)
				end
			end
			continue
		end

		state.Billboard.Enabled = state.TemplateId ~= "" and not modalOpen

		local model = state.WeaponModel
		if not model then
			continue
		end
		-- Far pedestals drop their tier Highlight and rarity light (cheap; only flips on change).
		local glow = if dist <= VFX_CULL_DISTANCE then 1 else 0
		if glow ~= state.GlowShown then
			state.GlowShown = glow
			local hl = model:FindFirstChildOfClass("Highlight")
			if hl then
				hl.Enabled = glow == 1
			end
			if state.Light then
				state.Light.Enabled = glow == 1
			end
		end
		if dist > MAX_RENDER_DISTANCE then
			continue
		end

		local t = now + state.Phase
		if state.AnimPhase == "REVEALING" then
			if owned then
				anyLocalRolling = true
			end
			local u = math.clamp((now - state.RevealStart) / math.max(0.05, state.RevealDuration), 0, 1)
			local oneMinusU = 1 - u
			-- Each weapon type has its own entrance (ForgeRevealRules.MotionPose).
			local pose = ForgeRevealRules.MotionPose(state.Profile.Motion, u)
			if not state.ImpactFired and u >= ForgeRevealRules.ImpactAt(state.Profile.Motion) then
				state.ImpactFired = true
				fireImpactFx(state, basePos, owned, dist <= VFX_CULL_DISTANCE and not reduced)
			end
			local bob = if reduced then 0 else math.sin(t * BOB_SPEED) * BOB_HEIGHT * u
			local spin = (if reduced then 0.4 else (t * SPIN_SPEED)) + pose.Spin

			model:ScaleTo(state.BaseScale * math.max(0.05, pose.Scale))
			model:PivotTo(CFrame.new(basePos + Vector3.new(0, pose.Y + bob, 0)) * CFrame.Angles(0, spin, 0) * CFrame.Angles(pose.Tilt, 0, 0))
			if state.Light then
				state.Light.Brightness = state.TargetLightBrightness * (1 + 1.4 * oneMinusU * oneMinusU)
			end
			if u >= 1 then
				model:ScaleTo(state.BaseScale)
				if state.Light then
					state.Light.Brightness = state.TargetLightBrightness
				end
				state.AnimPhase = "IDLE"
			end
		else
			local bob = if reduced then 0 else math.sin(t * BOB_SPEED) * BOB_HEIGHT
			local spin = if reduced then 0.4 else (t * SPIN_SPEED) % (math.pi * 2)
			model:PivotTo(CFrame.new(basePos + Vector3.new(0, bob, 0)) * CFrame.Angles(0, spin, 0))
		end

		local showVfx = dist <= VFX_CULL_DISTANCE and not reduced
		for _, emit in state.EmitterList do
			if emit.Parent then
				emit.Enabled = showVfx
			end
		end
		if state.IdleFx then
			local showIdle = dist <= VFX_CULL_DISTANCE
			setIdleFxVisible(state, showIdle, reduced)
			if showIdle and #state.IdleOrbiters > 0 then
				updateIdleOrbiters(state, basePos, t, reduced)
			end
		end
	end

	setLocalRollAnimating(anyLocalRolling or now < localRollEndAt)
	debug.profileend()
end)
