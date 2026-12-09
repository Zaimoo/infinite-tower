--!strict
-- StarterPlayerScripts/Rendering/ForgeRollCinematic.luau
-- Open Forge roll entrance scene (GDD §7.4.1). When an Exalted+ weapon (ForgeRevealRules.CINEMATIC_MIN_RANK) lands
-- on the local Master's own pedestal it gets an arrival staged like a hero's summon arrival (SummonPortalCutscene),
-- played at the pedestal itself:
--   in      the camera eases from where the player was to a low shot of the pedestal, letterbox bars slide in, the
--           Master is hidden and the music ducks;
--   breach  a forge rift tears open over the pedestal while a rune circle spins up under it and motes pour in.
--           FULL (Legendary+): the weapon hangs inside the rift as a dark silhouette with a rim of light.
--           GLIMPSE (Exalted): the weapon is already on the pedestal, burning in its rarity colour;
--   emerge  FULL only: the weapon descends out of the rift onto the pedestal, its silhouette burning off, embers
--           trailing, the camera following it down;
--   pose    the weapon strikes its weapon-type pose (ForgeRevealRules.PoseFor: the sword plants, the daggers cross,
--           the bow turns to draw, the axe cleaves in, the staff rises, the tome falls open) with a shockwave, a
--           flash and a jolt; Legendary+ raise light pillars either side, Mythical+ a sky beam. The camera orbits
--           slowly while the title card shows the grade, the weapon's name, its type and variant, and its line;
--   out     the camera eases back and everything is put back as it was.
-- Tap / click / Space fast-forwards the current stage; SKIP, Escape or gamepad B ends the scene. Settings > Overview >
-- "Forge Roll Cinematics" turns it off (Settings_ForgeCinematics) and Reduce Motion always skips it. Purely local:
-- the roll, its timing and the Buy prompt are the server's and never wait on this. Several Exalted+ pulls in one
-- batch queue up best first (at most CINEMATIC_MAX_QUEUE).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ForgeRevealRules = require(Shared:WaitForChild("Util"):WaitForChild("ForgeRevealRules"))
local GothicFont = require(Shared:WaitForChild("Util"):WaitForChild("GothicFont"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIFeel"))
local MusicController = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("MusicController"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))

local LocalPlayer = Players.LocalPlayer

export type Shot = {
	Tier: number,
	Pedestal: Model, -- for a still-there check before a queued shot plays
	Anchor: Attachment, -- the pedestal's weapon anchor
	Model: Model?, -- the weapon on the pedestal (cloned for the scene, hidden while it plays)
	Scale: number?, -- the weapon's resting scale (the pedestal model may still be mid scale-in when the scene starts)
	WeaponType: string?,
	Color: Color3,
	GradeName: string, -- "EXALTED", "LEGENDARY", ...
	WeaponName: string,
	Subtitle: string, -- weapon type / variant line
	Line: string?, -- the weapon's description
}

local ForgeRollCinematic = {}

local RENDER_NAME = "ForgeRollCinematic"
local BAR_SCALE = 0.11
local FOV_SHOT = 46
local RIFT_HEIGHT = 7 -- studs above the weapon anchor
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

local queue: { Shot } = {}
local playing = false

local function enabled(): boolean
	return LocalPlayer:GetAttribute("Settings_ForgeCinematics") ~= false
end

-- True when another system owns the camera or a window is up: the scene is dropped, never forced over it.
local function blocked(): boolean
	local camera = Workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom then
		return true
	end
	if HubPresence.InTower() then
		return true
	end
	local g = _G :: any
	if g.IsAnyMasterModalOpen and g.IsAnyMasterModalOpen() then
		return true
	end
	if g.IsViewingSquad and g.IsViewingSquad() then
		return true
	end
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid == nil or humanoid.Health <= 0
end

local function smooth(t: number): number
	local u = math.clamp(t, 0, 1)
	return u * u * (3 - 2 * u)
end

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function fxPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	return new("Part", {
		Name = name, Size = size, CFrame = cf, Color = color, Material = Enum.Material.Neon, Transparency = transparency,
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
		Shape = shape or Enum.PartType.Block,
	}, parent)
end

local function tween(inst: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?)
	TweenService:Create(inst, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props):Play()
end

-- Hides the local Master for the scene (the real character stays put: nothing moves on the server).
local function hideCharacter(): () -> ()
	local character = LocalPlayer.Character
	local saved: { { Inst: any, Value: number } } = {}
	if character then
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") or d:IsA("Texture") then
				table.insert(saved, { Inst = d, Value = (d :: any).LocalTransparencyModifier })
				;(d :: any).LocalTransparencyModifier = 1
			end
		end
	end
	return function()
		for _, e in saved do
			if e.Inst.Parent then e.Inst.LocalTransparencyModifier = e.Value end
		end
	end
end

-- Hides the real pedestal weapon (parts and its own emitters) while its stand-in plays the scene.
local function hideModel(model: Model?): () -> ()
	if not model then
		return function() end
	end
	local parts: { { Inst: BasePart, Value: number } } = {}
	local emitters: { ParticleEmitter } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, { Inst = d, Value = d.LocalTransparencyModifier })
			d.LocalTransparencyModifier = 1
		elseif d:IsA("ParticleEmitter") and d.Enabled then
			table.insert(emitters, d)
			d.Enabled = false
		end
	end
	return function()
		for _, e in parts do
			if e.Inst.Parent then e.Inst.LocalTransparencyModifier = e.Value end
		end
		for _, em in emitters do
			if em.Parent then em.Enabled = true end
		end
	end
end

-- The stand-in weapon: a clone of the pedestal model, anchored and inert, pivoted as one.
local function cloneWeapon(model: Model?, scale: number?, parent: Instance): Model?
	if not model then
		return nil
	end
	local ok, copy = pcall(function() return model:Clone() end)
	if not ok or not copy then
		return nil
	end
	for _, d in copy:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.LocalTransparencyModifier = 0
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	if scale and scale > 0 then
		pcall(function() copy:ScaleTo(scale) end)
	end
	copy.Name = "ForgeEntranceWeapon"
	copy.Parent = parent
	return copy
end

-- The weapon-type pose, as an offset from the pedestal anchor in the stage frame (+Z toward the camera).
local function poseOffset(pose: string, t: number): CFrame
	local bob = math.sin(t * 2.2) * 0.12
	if pose == "PLANTED" then
		return CFrame.new(0, -0.35, 0) * CFrame.Angles(math.pi, 0, 0)
	elseif pose == "CROSSED" then
		return CFrame.new(0, 0.3 + bob, 0) * CFrame.Angles(0, 0, math.rad(32))
	elseif pose == "DRAWN" then
		return CFrame.new(0, 0.4 + bob, 0) * CFrame.Angles(0, math.rad(90), math.rad(-8))
	elseif pose == "CLEAVED" then
		return CFrame.new(0.2, -0.45, 0) * CFrame.Angles(math.rad(-12), 0, math.rad(-34))
	elseif pose == "OPENED" then
		return CFrame.new(0, 0.7 + bob, 0) * CFrame.Angles(math.rad(-48), 0, 0)
	end
	-- RAISED: floats high, turning slowly.
	return CFrame.new(0, 0.9 + bob, 0) * CFrame.Angles(0, t * 0.7, 0)
end

-- Letterbox, edge tint, flash, title card and the SKIP button.
local function buildOverlay(shot: Shot): (ScreenGui, { [string]: any })
	local gui = new("ScreenGui", {
		Name = "ForgeRollCinematic", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 60,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	local top = new("Frame", {
		Name = "BarTop", BackgroundColor3 = BLACK, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 0), Size = UDim2.fromScale(1, BAR_SCALE), ZIndex = 5,
	}, gui)
	local bottom = new("Frame", {
		Name = "BarBottom", BackgroundColor3 = BLACK, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, BAR_SCALE), ZIndex = 5,
	}, gui)
	local tint = new("Frame", {
		Name = "Tint", BackgroundColor3 = shot.Color, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 1,
	}, gui)
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.28, 1),
			NumberSequenceKeypoint.new(0.72, 1), NumberSequenceKeypoint.new(1, 0.5),
		}),
	}, tint)
	local flash = new("Frame", {
		Name = "Flash", BackgroundColor3 = WHITE, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 8,
	}, gui)

	local card = new("Frame", {
		Name = "Card", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.06, 0, 1 - BAR_SCALE - 0.03, 0), Size = UDim2.new(0.62, 0, 0.26, 0), ZIndex = 10,
	}, gui)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2), VerticalAlignment = Enum.VerticalAlignment.Bottom }, card)
	local function cardLabel(name: string, order: number, height: number, text: string, color: Color3): TextLabel
		return new("TextLabel", {
			Name = name, BackgroundTransparency = 1, LayoutOrder = order, Size = UDim2.new(1, 0, height, 0),
			Text = text, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = color, TextTransparency = 1, ZIndex = 10,
		}, card)
	end
	local kicker = cardLabel("Kicker", 1, 0.12, "FORGED AT THE OPEN FORGE", Color3.fromRGB(240, 226, 196))
	local grade = cardLabel("Grade", 2, 0.36, shot.GradeName, WHITE)
	local shimmer = new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, shot.Color),
			ColorSequenceKeypoint.new(0.45, shot.Color:Lerp(WHITE, 0.7)),
			ColorSequenceKeypoint.new(0.55, shot.Color:Lerp(WHITE, 0.7)),
			ColorSequenceKeypoint.new(1, shot.Color),
		}),
		Offset = Vector2.new(-1, 0),
	}, grade)
	local gradeStroke = new("UIStroke", { Color = BLACK, Thickness = 2, Transparency = 1 }, grade)
	local name = cardLabel("WeaponName", 3, 0.24, shot.WeaponName, WHITE)
	local nameStroke = new("UIStroke", { Color = BLACK, Thickness = 1.5, Transparency = 1 }, name)
	local sub = cardLabel("Sub", 4, 0.12, shot.Subtitle, shot.Color:Lerp(WHITE, 0.45))
	local line = cardLabel("Line", 5, 0.1, if shot.Line and shot.Line ~= "" then "“" .. shot.Line .. "”" else "", Color3.fromRGB(226, 216, 196))
	for _, label in { kicker, grade, name, sub } do
		pcall(function() GothicFont.Apply(label, {} :: any) end)
		label.TextScaled = true
	end
	line.Font = Enum.Font.GothamMedium
	line.TextScaled = true

	local skip = new("TextButton", {
		Name = "Skip", AutoButtonColor = true, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0.97, 0, BAR_SCALE / 2, 0), Size = UDim2.new(0.11, 0, BAR_SCALE * 0.5, 0),
		BackgroundColor3 = Color3.fromRGB(24, 20, 30), BackgroundTransparency = 0.2, BorderSizePixel = 0,
		Text = "SKIP  »", TextScaled = true, TextColor3 = Color3.fromRGB(240, 226, 196), ZIndex = 12,
	}, gui)
	new("UICorner", { CornerRadius = UDim.new(0.3, 0) }, skip)
	new("UIStroke", { Color = shot.Color, Thickness = 1, Transparency = 0.3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, skip)
	new("UITextSizeConstraint", { MaxTextSize = 22 }, skip)
	local hint = new("TextLabel", {
		Name = "Hint", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0.97, 0, 1 - BAR_SCALE / 2, 0), Size = UDim2.new(0.24, 0, BAR_SCALE * 0.26, 0),
		Text = "TAP TO SPEED UP", TextScaled = true, TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.fromRGB(200, 190, 170), TextTransparency = 1, ZIndex = 9,
	}, gui)
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	return gui, {
		Top = top, Bottom = bottom, Tint = tint, Flash = flash, Kicker = kicker, Grade = grade, Shimmer = shimmer,
		GradeStroke = gradeStroke, Name = name, NameStroke = nameStroke, Sub = sub, Line = line, Skip = skip, Hint = hint,
	}
end

-- The pedestal top under the anchor (the rune circle and shockwave sit on it).
local function groundUnder(shot: Shot, anchorPos: Vector3): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { shot.Pedestal }
	local hit = Workspace:Raycast(anchorPos + Vector3.new(0, 0.5, 0), Vector3.new(0, -12, 0), params)
	return if hit then hit.Position.Y else anchorPos.Y - 2
end

local function play(shot: Shot)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local arrival = ForgeRevealRules.CinematicArrival(shot.Tier) or "GLIMPSE"
	local timing = ForgeRevealRules.ArrivalTimings[arrival]
	local rank = ForgeRevealRules.Rank(shot.Tier)
	local isFull = arrival == "FULL"
	local pose = ForgeRevealRules.PoseFor(shot.WeaponType)
	local poseHold = timing.Pose + (if rank >= 7 then 0.5 else 0)
	local color = shot.Color

	local anchorPos = shot.Anchor.WorldPosition
	local savedType = camera.CameraType
	local savedCF = camera.CFrame
	local savedFov = camera.FieldOfView
	-- The stage faces the side the player was looking from, so the shot never crosses the pedestal.
	local toCam = savedCF.Position - anchorPos
	local flat = Vector3.new(toCam.X, 0, toCam.Z)
	if flat.Magnitude < 0.1 then flat = Vector3.new(0, 0, 1) end
	local stage = CFrame.lookAt(anchorPos, anchorPos - flat.Unit) -- +Z (back vector) points at the camera
	local groundY = groundUnder(shot, anchorPos)
	local groundOff = groundY - anchorPos.Y
	local startYaw = math.atan2(flat.X, flat.Z)

	local gui, ui = buildOverlay(shot)
	local folder = new("Folder", { Name = "ForgeEntranceVfx" }, Workspace)
	local restoreChar = hideCharacter()
	local restoreModel = hideModel(shot.Model)
	pcall(MusicController.Duck)

	local skipped, fastForward = false, false
	ui.Skip.Activated:Connect(function() skipped = true end)
	local inputConn = UserInputService.InputBegan:Connect(function(input, processed)
		local k = input.KeyCode
		if k == Enum.KeyCode.Escape or k == Enum.KeyCode.ButtonB then
			skipped = true
			return
		end
		if processed then return end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
			or k == Enum.KeyCode.Space or k == Enum.KeyCode.Return or k == Enum.KeyCode.ButtonA then
			fastForward = true
		end
	end)

	-- Set pieces ------------------------------------------------------------------------------------------------
	local riftCF = stage * CFrame.new(0, RIFT_HEIGHT, 0) * CFrame.Angles(0, math.rad(90), 0) -- cylinder axis at the camera
	local riftRing = fxPart(folder, "RiftRing", Vector3.new(0.35, 0.1, 0.1), riftCF, color:Lerp(WHITE, 0.35), 0.1, Enum.PartType.Cylinder)
	local riftCore = fxPart(folder, "RiftCore", Vector3.new(0.25, 0.1, 0.1), riftCF * CFrame.new(-0.05, 0, 0), color:Lerp(BLACK, 0.7), 0.05, Enum.PartType.Cylinder)
	local riftLight = new("PointLight", { Color = color, Range = 22, Brightness = 0 }, riftRing)
	local motes = new("ParticleEmitter", {
		Texture = SPARK_TEXTURE, LightEmission = 1, LightInfluence = 0, Rate = 0,
		Color = ColorSequence.new(WHITE, color), Lifetime = NumberRange.new(0.5, 0.9), Speed = NumberRange.new(6, 10),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
		Shape = Enum.ParticleEmitterShape.Sphere, ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
	}, riftRing)

	local circleCF = stage * CFrame.new(0, groundOff + 0.06, 0) * CFrame.Angles(0, 0, math.rad(90))
	local circle = fxPart(folder, "RuneCircle", Vector3.new(0.08, 0.1, 0.1), circleCF, color, 0.35, Enum.PartType.Cylinder)
	local circleInner = fxPart(folder, "RuneCircleInner", Vector3.new(0.09, 0.1, 0.1), circleCF, color:Lerp(BLACK, 0.55), 0.2, Enum.PartType.Cylinder)
	local spokes: { Part } = {}
	for i = 0, 5 do
		local spoke = fxPart(folder, "RuneSpoke", Vector3.new(0.12, 0.1, 3.2), stage * CFrame.new(0, groundOff + 0.08, 0), color:Lerp(WHITE, 0.3), 1)
		spoke:SetAttribute("Angle", i / 6 * math.pi * 2)
		table.insert(spokes, spoke)
	end

	-- The stand-in weapon starts in the rift (FULL) or on the pedestal (GLIMPSE).
	local weapon = cloneWeapon(shot.Model, shot.Scale, folder)
	local weaponPivot = if weapon then weapon:GetPivot() else CFrame.new(anchorPos)
	local baseRot = weaponPivot - weaponPivot.Position -- the pedestal's own rotation of the model
	local silhouette: Highlight? = nil
	if weapon then
		silhouette = new("Highlight", {
			FillColor = if isFull then Color3.fromRGB(8, 6, 14) else color:Lerp(WHITE, 0.2),
			OutlineColor = color:Lerp(WHITE, 0.4),
			FillTransparency = 0.02, OutlineTransparency = 0,
			DepthMode = Enum.HighlightDepthMode.Occluded,
		}, weapon)
	end
	local embers = new("ParticleEmitter", {
		Texture = SPARK_TEXTURE, LightEmission = 1, LightInfluence = 0, Rate = 0,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color), Lifetime = NumberRange.new(0.6, 1.1),
		Speed = NumberRange.new(1, 3), SpreadAngle = Vector2.new(180, 180), Drag = 2,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) }),
	})
	local emberHost = fxPart(folder, "EmberHost", Vector3.new(1, 1, 1), CFrame.new(anchorPos), color, 1)
	embers.Parent = emberHost

	local function placeWeapon(cf: CFrame)
		if weapon then
			weapon:PivotTo(cf * baseRot)
		end
		emberHost.CFrame = CFrame.new(cf.Position)
	end
	local riftPos = (stage * CFrame.new(0, RIFT_HEIGHT, 0)).Position
	if isFull then
		placeWeapon(CFrame.new(riftPos) * (stage - stage.Position))
	else
		placeWeapon(stage * poseOffset(pose, 0))
	end

	-- Camera -----------------------------------------------------------------------------------------------------
	local camEye: Vector3 = savedCF.Position
	local camLook: Vector3 = savedCF.Position + savedCF.LookVector
	local shake = 0
	camera.CameraType = Enum.CameraType.Scriptable
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 5, function(dt: number)
		shake = math.max(0, shake - dt * 0.6)
		local jitter = if shake > 0.001 then CFrame.new((math.random() - 0.5) * shake, (math.random() - 0.5) * shake, 0) else CFrame.identity
		camera.CFrame = CFrame.lookAt(camEye, camLook) * jitter
	end)

	local function breachEye(a: number): Vector3
		return (stage * CFrame.new(2.2 - 0.8 * a, groundOff + 1.4 + 0.4 * a, 10.5 - 2 * a)).Position
	end
	local function orbitEye(t: number): Vector3
		local sweep = math.rad(if rank >= 7 then 80 elseif rank >= 6 then 66 else 52)
		local yaw = startYaw + 0.25 + sweep * (t - 0.5)
		local dist = 8.2 - 1.8 * t
		return anchorPos + Vector3.new(math.sin(yaw) * dist, 1.3 + 0.6 * (1 - t), math.cos(yaw) * dist)
	end

	local function run(seconds: number, step: (number, number) -> ()): boolean
		local clock = 0
		fastForward = false
		while clock < seconds and not skipped do
			local dt = RunService.RenderStepped:Wait()
			clock += dt
			if fastForward then
				clock = seconds
			end
			step(math.clamp(clock / seconds, 0, 1), dt)
		end
		return not skipped
	end

	local function spinCircle(a: number, spin: number)
		local d = 1 + 6.5 * smooth(a)
		circle.Size = Vector3.new(0.08, d, d)
		circleInner.Size = Vector3.new(0.09, d * 0.8, d * 0.8)
		circle.CFrame = circleCF * CFrame.Angles(spin, 0, 0)
		for _, spoke in spokes do
			local ang = (spoke:GetAttribute("Angle") :: number) + spin * 0.6
			spoke.Transparency = 1 - 0.65 * a
			spoke.Size = Vector3.new(0.12, 0.08, d * 0.42)
			spoke.CFrame = stage * CFrame.new(math.sin(ang) * d * 0.22, groundOff + 0.08, math.cos(ang) * d * 0.22) * CFrame.Angles(0, ang, 0)
		end
	end

	local ok, err = pcall(function()
		-- IN --------------------------------------------------------------------------------------------------------
		tween(ui.Top, timing.In, { Position = UDim2.fromScale(0, BAR_SCALE) })
		tween(ui.Bottom, timing.In, { Position = UDim2.fromScale(0, 1 - BAR_SCALE) })
		tween(ui.Tint, timing.In, { BackgroundTransparency = 0.4 })
		tween(ui.Hint, 0.6, { TextTransparency = 0.3 })
		UIFeel.Sfx("AirWhoosh", 0.9, 0.7)
		local fromEye, fromLook = camEye, camLook
		local inLook = (stage * CFrame.new(0, RIFT_HEIGHT * 0.55, 0)).Position
		if not run(timing.In, function(a)
			local u = smooth(a)
			camEye = fromEye:Lerp(breachEye(0), u)
			camLook = fromLook:Lerp(inLook, u)
			camera.FieldOfView = savedFov + (FOV_SHOT - savedFov) * u
		end) then return end

		-- BREACH ----------------------------------------------------------------------------------------------------
		UIFeel.Sfx("SummonCharge", 1.0, 0.8)
		if isFull then
			task.delay(timing.Breach * 0.6, function() UIFeel.Sfx("SummonPulse", 1.25, 0.6) end)
		end
		motes.Rate = 60 + 20 * (rank - 5)
		local spin = 0
		if not run(timing.Breach, function(a, dt)
			spin += dt * (1.5 + 4 * a)
			local d = 0.2 + (if isFull then 6.5 else 5) * smooth(math.min(1, a * 1.4))
			riftRing.Size = Vector3.new(0.35, d, d)
			riftCore.Size = Vector3.new(0.25, d * 0.82, d * 0.82)
			riftRing.CFrame = riftCF * CFrame.Angles(spin, 0, 0)
			riftLight.Brightness = 3 * a
			spinCircle(a, spin)
			camEye = breachEye(a)
			camLook = (stage * CFrame.new(0, if isFull then RIFT_HEIGHT * (0.55 + 0.3 * a) else 0.8, 0)).Position
			if not isFull and weapon then
				placeWeapon(stage * poseOffset(pose, a) * CFrame.new(0, -0.3 * (1 - a), 0))
			end
			shake = math.max(shake, 0.04 * a)
		end) then return end

		-- EMERGE (FULL) ---------------------------------------------------------------------------------------------
		if silhouette then
			tween(silhouette, if isFull then timing.Emerge * 0.9 else 0.35, { FillTransparency = 1, OutlineTransparency = 0.6 })
		end
		if isFull then
			embers.Rate = 70
			UIFeel.Sfx("AirWhoosh", 1.2, 0.8)
			local fromCF = CFrame.new(riftPos) * (stage - stage.Position)
			if not run(timing.Emerge, function(a, dt)
				spin += dt * 5.5
				local u = smooth(a)
				local target = stage * poseOffset(pose, 0)
				local turn = CFrame.Angles(0, (1 - u) * math.pi * 2, 0)
				local cf = fromCF:Lerp(target, u) * turn
				placeWeapon(cf)
				riftRing.CFrame = riftCF * CFrame.Angles(spin, 0, 0)
				spinCircle(1, spin)
				local wpos = cf.Position
				camEye = breachEye(1):Lerp((stage * CFrame.new(1.4, groundOff + 1.8, 7.6)).Position, u)
				camLook = wpos
			end) then return end
			embers.Rate = 0
		end

		-- POSE ------------------------------------------------------------------------------------------------------
		motes.Rate = 0
		tween(riftRing, 0.45, { Size = Vector3.new(0.35, 0.1, 0.1), Transparency = 1 })
		tween(riftCore, 0.45, { Size = Vector3.new(0.25, 0.1, 0.1), Transparency = 1 })
		tween(riftLight, 0.45, { Brightness = 0 })
		UIFeel.Sfx(if isFull then "SummonBurstJackpot" else "SummonBurstRare")
		UIFeel.Haptic("Impact")
		shake = 0.35 + 0.1 * (rank - 5)
		ui.Flash.BackgroundTransparency = if isFull then 0.2 else 0.45
		tween(ui.Flash, 0.55, { BackgroundTransparency = 1 })
		embers:Emit(40 + 20 * (rank - 5))
		-- Shockwave rings across the pedestal.
		for i = 0, (if isFull then 2 else 1) do
			local ring = fxPart(folder, "Shockwave", Vector3.new(0.1, 1, 1), circleCF, if i == 0 then WHITE else color, 0.15, Enum.PartType.Cylinder)
			task.delay(i * 0.1, function()
				tween(ring, 0.6, { Size = Vector3.new(0.1, 16 + 5 * i, 16 + 5 * i), Transparency = 1 })
			end)
		end
		if isFull then
			for _, side in { -1, 1 } do
				local pillar = fxPart(folder, "Pillar", Vector3.new(30, 0.1, 0.1), stage * CFrame.new(side * 4.6, groundOff + 15, -0.5) * CFrame.Angles(0, 0, math.rad(90)), color, 0.35, Enum.PartType.Cylinder)
				tween(pillar, 0.35, { Size = Vector3.new(30, 0.9, 0.9) }, Enum.EasingStyle.Back)
			end
		end
		if rank >= 7 then
			local sky = fxPart(folder, "SkyBeam", Vector3.new(180, 0.1, 0.1), stage * CFrame.new(0, groundOff + 90, 0) * CFrame.Angles(0, 0, math.rad(90)), color:Lerp(WHITE, 0.3), 0.3, Enum.PartType.Cylinder)
			tween(sky, 0.4, { Size = Vector3.new(180, 3.2, 3.2) }, Enum.EasingStyle.Back)
			UIFeel.Sfx("LightningArc")
		end
		-- Title card.
		tween(ui.Kicker, 0.3, { TextTransparency = 0.1 })
		tween(ui.Grade, 0.35, { TextTransparency = 0 }, Enum.EasingStyle.Back)
		tween(ui.GradeStroke, 0.35, { Transparency = 0.2 })
		tween(ui.Name, 0.45, { TextTransparency = 0 })
		tween(ui.NameStroke, 0.45, { Transparency = 0.3 })
		tween(ui.Sub, 0.55, { TextTransparency = 0.1 })
		tween(ui.Line, 0.8, { TextTransparency = 0.15 })
		ui.Shimmer.Offset = Vector2.new(-1, 0)
		TweenService:Create(ui.Shimmer, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, false, 0.4), { Offset = Vector2.new(1, 0) }):Play()
		local poseClock = 0
		local fromEye2 = camEye
		run(poseHold, function(a, dt)
			poseClock += dt
			spin += dt * 1.2
			placeWeapon(stage * poseOffset(pose, poseClock))
			spinCircle(1 - 0.4 * a, spin)
			camEye = fromEye2:Lerp(orbitEye(a), smooth(math.min(1, a * 3)))
			camLook = anchorPos + Vector3.new(0, 0.6, 0)
		end)
	end)
	if not ok then
		warn("ForgeRollCinematic: " .. tostring(err))
	end

	-- OUT ---------------------------------------------------------------------------------------------------------
	local outSeconds = if skipped then 0.25 else timing.Out
	tween(ui.Top, outSeconds, { Position = UDim2.fromScale(0, 0) })
	tween(ui.Bottom, outSeconds, { Position = UDim2.fromScale(0, 1) })
	tween(ui.Tint, outSeconds, { BackgroundTransparency = 1 })
	for _, key in { "Kicker", "Grade", "Name", "Sub", "Line", "Hint" } do
		tween(ui[key], 0.2, { TextTransparency = 1 })
	end
	ui.Skip.Visible = false
	local fromEye, fromLook, fromFov = camEye, camLook, camera.FieldOfView
	local clock = 0
	while clock < outSeconds do
		clock += RunService.RenderStepped:Wait()
		local u = smooth(clock / outSeconds)
		camEye = fromEye:Lerp(savedCF.Position, u)
		camLook = fromLook:Lerp(savedCF.Position + savedCF.LookVector, u)
		camera.FieldOfView = fromFov + (savedFov - fromFov) * u
	end

	RunService:UnbindFromRenderStep(RENDER_NAME)
	inputConn:Disconnect()
	camera.FieldOfView = savedFov
	camera.CFrame = savedCF
	camera.CameraType = if savedType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else savedType
	restoreModel()
	restoreChar()
	pcall(MusicController.Unduck)
	folder:Destroy()
	gui:Destroy()
end

local function pump()
	if playing then
		return
	end
	playing = true
	task.spawn(function()
		while #queue > 0 do
			local shot = table.remove(queue, 1) :: Shot
			if not enabled() or UIFeel.ReducedMotion() or blocked() or not shot.Pedestal.Parent or not shot.Anchor.Parent then
				continue
			end
			local ok, err = pcall(play, shot)
			if not ok then
				warn("ForgeRollCinematic: " .. tostring(err))
				pcall(function() RunService:UnbindFromRenderStep(RENDER_NAME) end)
				local camera = Workspace.CurrentCamera
				if camera and camera.CameraType == Enum.CameraType.Scriptable then
					camera.CameraType = Enum.CameraType.Custom
				end
			end
		end
		playing = false
	end)
end

-- Queue an entrance for a weapon that just landed. Callers pass only the local Master's own pedestals; the rules
-- (grade, the Overview toggle, Reduce Motion) are checked here.
function ForgeRollCinematic.Queue(shot: Shot)
	if not ForgeRevealRules.WantsCinematic(shot.Tier, enabled(), UIFeel.ReducedMotion(), true) then
		return
	end
	table.insert(queue, shot)
	-- Best first among the ones still waiting, capped (the playing one is already out of the queue).
	table.sort(queue, function(a, b) return a.Tier > b.Tier end)
	while #queue > ForgeRevealRules.CINEMATIC_MAX_QUEUE do
		table.remove(queue)
	end
	pump()
end

function ForgeRollCinematic.IsPlaying(): boolean
	return playing
end

return ForgeRollCinematic
