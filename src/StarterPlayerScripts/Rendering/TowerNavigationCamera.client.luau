--!strict
-- StarterPlayerScripts/Rendering/TowerNavigationCamera.client.luau
-- Dynamic layer over the default player camera while the Master walks a tower floor. The camera
-- stays Custom, so mouse/touch/gamepad orbit and zoom keep working; after the camera module runs
-- each frame this reacts to what the Master is doing:
--   * movement: the lens opens and the camera backs off a little as the Master speeds up;
--   * fights: the lens opens and the camera backs off further with enemies close (more for a boss);
--   * hits: a short jolt when the Master takes damage, scaled by how hard the hit was.
-- There are no scripted shots. Lens changes go through SettingsGraphicsEngine.setCinematicFov so they
-- sit on the player's FOV setting. Nothing runs in the hub, in first person, in the squad view, in a
-- duel or under another script's Scriptable camera, and Reduce Motion turns the layer off. The maths
-- is in TowerCameraMath.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TowerCameraMath = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("TowerCameraMath"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))
local UI = script.Parent.Parent:WaitForChild("UI")
local UIFeel = require(UI:WaitForChild("UIFeel"))
local SettingsGraphicsEngine = require(UI:WaitForChild("Settings"):WaitForChild("SettingsGraphicsEngine"))

local player = Players.LocalPlayer

local BIND_NAME = "TowerNavigationCamera"
local FOV_RATE, PULL_RATE, THREAT_RATE = 5, 4, 2.2
local THREAT_SCAN_INTERVAL = 0.1 -- enemy search runs at 10 Hz; the smoothing hides the steps
local THREAT_SCAN_RANGE = 90
local FIRST_PERSON_DISTANCE = 2.5 -- camera closer than this to the Master counts as first person

local engaged = false
local fovOffset, pullBack, threat, impact = 0, 0, 0, 0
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
	fovOffset, pullBack, threat, impact = 0, 0, 0, 0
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
	-- Effects fade out as the player zooms toward first person.
	local weight = math.clamp(((cf.Position - subject).Magnitude - FIRST_PERSON_DISTANCE) / 4, 0, 1)

	scanEnemies(rootPart.Position, now)
	local velocity = rootPart.AssemblyLinearVelocity
	local speedRatio = TowerCameraMath.NavSpeedRatio(Vector3.new(velocity.X, 0, velocity.Z).Magnitude)
	threat += (TowerCameraMath.NavThreat(nearestEnemy, bossNearby) - threat) * TowerCameraMath.DampAlpha(THREAT_RATE, dt)

	local fovTarget, pullTarget = TowerCameraMath.NavTargets(speedRatio, threat)
	fovOffset += (fovTarget - fovOffset) * TowerCameraMath.DampAlpha(FOV_RATE, dt)
	pullBack += (pullTarget - pullBack) * TowerCameraMath.DampAlpha(PULL_RATE, dt)
	impact = TowerCameraMath.ImpactDecay(impact, dt)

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

	if impact > 0.01 then
		local shakeX, shakeY = TowerCameraMath.ImpactShake(now, impact * weight)
		cf = cf * CFrame.new(shakeX, shakeY, 0)
	end

	camera.CFrame = cf
	SettingsGraphicsEngine.setCinematicFov(fovOffset * weight)
end

RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 3, step)

-- A hit on the Master kicks the camera in proportion to the damage.
local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	local lastHealth = humanoid.Health
	humanoid.HealthChanged:Connect(function(health: number)
		local drop = lastHealth - health
		lastHealth = health
		if drop > 0 and humanoid.MaxHealth > 0 and HubPresence.InTower() then
			impact = math.max(impact, TowerCameraMath.ImpactStrength(drop / humanoid.MaxHealth))
		end
	end)
end

if player.Character then
	task.spawn(watchCharacter, player.Character)
end
player.CharacterAdded:Connect(watchCharacter)
player.CharacterRemoving:Connect(disengage)
