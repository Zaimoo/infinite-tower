--!strict
-- StarterPlayerScripts/Rendering/TowerNavigationCamera.client.luau
-- Semi-cinematic layer over the default player camera while the Master walks a tower floor. The
-- camera stays Custom, so mouse/touch/gamepad orbit and zoom keep working; after the camera module
-- runs each frame this adds:
--   * a floor-arrival crane: the shot starts high and wide, rotated off the Master, and settles behind
--     them in ~1.7 s (any manual camera input skips to the end);
--   * a run kick: the lens opens and the camera backs off a little as the Master speeds up;
--   * banking: a small roll into sideways movement;
--   * fight framing: the lens opens and the camera backs off further with enemies close (more for a boss);
--   * a slow handheld sway while standing still.
-- Lens changes go through SettingsGraphicsEngine.setCinematicFov so they sit on the player's FOV setting.
-- Nothing runs in the hub, in first person, in the squad view, in a duel or under another script's
-- Scriptable camera, and Reduce Motion turns the whole layer off. The maths is in TowerCameraMath.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local TowerCameraMath = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("TowerCameraMath"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))
local UI = script.Parent.Parent:WaitForChild("UI")
local UIFeel = require(UI:WaitForChild("UIFeel"))
local SettingsGraphicsEngine = require(UI:WaitForChild("Settings"):WaitForChild("SettingsGraphicsEngine"))

local player = Players.LocalPlayer

local BIND_NAME = "TowerNavigationCamera"
local FOV_RATE, PULL_RATE, ROLL_RATE, THREAT_RATE, SWAY_RATE = 5, 4, 6, 2.2, 2
local THREAT_SCAN_INTERVAL = 0.1 -- enemy search runs at 10 Hz; the smoothing hides the steps
local THREAT_SCAN_RANGE = 90
local FIRST_PERSON_DISTANCE = 2.5 -- camera closer than this to the Master counts as first person
local SWAY_AMPLITUDE = math.rad(0.16)
local INTRO_SKIP_FRACTION = 0.6 -- manual input jumps the intro to this share of its length

local engaged = false
local fovOffset, pullBack, roll, threat, swayWeight = 0, 0, 0, 0, 1
local introStart: number? = nil
local lastScan = 0
local nearestEnemy: number? = nil
local bossNearby = false

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

local function disengage()
	if not engaged then
		return
	end
	engaged = false
	fovOffset, pullBack, roll, threat, swayWeight = 0, 0, 0, 0, 1
	nearestEnemy, bossNearby = nil, false
	SettingsGraphicsEngine.setCinematicFov(0)
end

local function subjectPosition(character: Model, root: BasePart): Vector3
	local head = character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head.Position else root.Position + Vector3.new(0, 1.5, 0)
end

-- Nearest living enemy to the Master (and whether a boss is in reach), refreshed at 10 Hz.
local function scanEnemies(origin: Vector3, now: number)
	if now - lastScan < THREAT_SCAN_INTERVAL then
		return
	end
	lastScan = now
	nearestEnemy, bossNearby = nil, false
	local state = (_G :: any).ClientCombatState
	local nodes = state and state.VisualNodes
	if not nodes then
		return
	end
	local floorBoss = state.FloorBoss
	local bossNetId = if floorBoss and floorBoss.Enabled == true then floorBoss.NetId else nil
	local best = THREAT_SCAN_RANGE
	for netId, node in pairs(nodes) do
		if node.IsHero or node.StateEnum == 4 or (node.HpPermille ~= nil and node.HpPermille <= 0) then
			continue
		end
		local pos = node.CurrentPos or node.GoalPos
		if typeof(pos) ~= "Vector3" then
			continue
		end
		local dist = (pos - origin).Magnitude
		if dist < best then
			best = dist
			nearestEnemy = dist
		end
		if netId == bossNetId and dist < THREAT_SCAN_RANGE then
			bossNearby = true
		end
	end
end

local function skipIntro()
	local started = introStart
	if started == nil then
		return
	end
	local latest = os.clock() - TowerCameraMath.NAV_INTRO_DURATION * INTRO_SKIP_FRACTION
	if started > latest then
		introStart = latest
	end
end

local function step(dt: number)
	local camera = Workspace.CurrentCamera
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if
		not camera
		or not character
		or not root
		or not root:IsA("BasePart")
		or not humanoid
		or humanoid.Health <= 0
		or camera.CameraType ~= Enum.CameraType.Custom
		or not HubPresence.InTower()
		or UIFeel.ReducedMotion()
		or ((_G :: any).IsViewingSquad and (_G :: any).IsViewingSquad())
		or ((_G :: any).IsDuelActive and (_G :: any).IsDuelActive())
	then
		disengage()
		return
	end
	engaged = true

	local rootPart = root :: BasePart
	local now = os.clock()
	local subject = subjectPosition(character, rootPart)
	local cf = camera.CFrame
	local distance = (cf.Position - subject).Magnitude
	-- Effects fade out as the player zooms toward first person.
	local weight = math.clamp((distance - FIRST_PERSON_DISTANCE) / 4, 0, 1)

	scanEnemies(rootPart.Position, now)
	local velocity = rootPart.AssemblyLinearVelocity
	local planar = Vector3.new(velocity.X, 0, velocity.Z)
	local speedRatio = TowerCameraMath.NavSpeedRatio(planar.Magnitude)
	local lateral = planar:Dot(cf.RightVector) / TowerCameraMath.NAV_REFERENCE_SPEED
	threat += (TowerCameraMath.NavThreat(nearestEnemy, bossNearby) - threat) * TowerCameraMath.DampAlpha(THREAT_RATE, dt)

	local fovTarget, pullTarget, rollTarget = TowerCameraMath.NavTargets(speedRatio, lateral, threat)
	fovOffset += (fovTarget - fovOffset) * TowerCameraMath.DampAlpha(FOV_RATE, dt)
	pullBack += (pullTarget - pullBack) * TowerCameraMath.DampAlpha(PULL_RATE, dt)
	roll += (rollTarget - roll) * TowerCameraMath.DampAlpha(ROLL_RATE, dt)
	-- Sway only while the Master stands still.
	swayWeight += ((if speedRatio < 0.1 then 1 else 0) - swayWeight) * TowerCameraMath.DampAlpha(SWAY_RATE, dt)

	-- Floor-arrival crane, blended over the camera module's normal pose.
	local introRemaining = 0
	if introStart then
		introRemaining = TowerCameraMath.IntroRemaining(now - introStart, TowerCameraMath.NAV_INTRO_DURATION)
		if introRemaining <= 0.001 then
			introStart = nil
			introRemaining = 0
		end
	end
	local introFov = 0
	if introRemaining > 0 then
		local azimuth, distanceMul, lift, fovDelta = TowerCameraMath.NavIntro(introRemaining)
		introFov = fovDelta
		local offset = CFrame.Angles(0, azimuth, 0):VectorToWorldSpace(cf.Position - subject) * distanceMul
		local craneCF = CFrame.lookAt(subject + offset + Vector3.new(0, lift, 0), subject + Vector3.new(0, 1.5, 0))
		cf = cf:Lerp(craneCF, introRemaining)
	end

	-- Back off along the view axis, stopping short of any solid wall behind the camera.
	local extra = pullBack * weight
	if extra > 0.05 then
		rayParams.FilterDescendantsInstances = { character }
		local hit = Workspace:Raycast(cf.Position, -cf.LookVector * (extra + 0.6), rayParams)
		if hit then
			extra = math.max(0, (hit.Position - cf.Position).Magnitude - 0.6)
		end
		cf = cf * CFrame.new(0, 0, extra)
	end

	local swayYaw, swayPitch, swayRoll = TowerCameraMath.Sway(now, SWAY_AMPLITUDE * swayWeight * weight)
	-- Negative roll leans the camera into a move to its right.
	camera.CFrame = cf * CFrame.Angles(swayPitch, swayYaw, swayRoll - roll * weight)
	SettingsGraphicsEngine.setCinematicFov((fovOffset * weight) + introFov)
end

RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 3, step)

-- Arriving on a floor (or respawning into one) plays the crane.
local function watchCharacter(character: Model)
	local function onFloorChanged()
		local floorId = character:GetAttribute("TowerFloorId")
		if type(floorId) == "number" and floorId > 0 and not UIFeel.ReducedMotion() then
			introStart = os.clock()
		else
			introStart = nil
		end
	end
	character:GetAttributeChangedSignal("TowerFloorId"):Connect(onFloorChanged)
end

if player.Character then
	watchCharacter(player.Character)
end
player.CharacterAdded:Connect(watchCharacter)
player.CharacterRemoving:Connect(function()
	introStart = nil
	disengage()
end)

-- Taking the camera yourself ends the crane early.
UserInputService.InputBegan:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		skipIntro()
	end
end)
UserInputService.InputChanged:Connect(function(input: InputObject)
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseWheel then
		skipIntro()
	elseif kind == Enum.UserInputType.Touch and input.Delta.Magnitude > 2 then
		skipIntro()
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 and input.Position.Magnitude > 0.15 then
		skipIntro()
	end
end)
