--!strict
-- StarterPlayerScripts/UI/SquadCommandCamera.luau
-- The bird's-eye camera for watching a squad that was sent up the tower (TowerController's [V] view).
-- TowerController owns the input and the Scriptable camera type; this module owns the framing:
--   * a crane-in on entry (high, wide and rotated, settling behind the squad in ~1.5 s);
--   * a lazy, critically damped follow so the shot trails the squad instead of being nailed to it;
--   * auto-fit: the camera backs off as the squad spreads out;
--   * threat framing: the frame leans toward the enemies (more toward a boss), drops to a lower, wider
--     angle and opens the lens a touch while a fight is on;
--   * a slow orbit drift once the player stops steering, and a small bank when the shot pans sideways.
-- Reduce Motion turns the intro, drift, bank and lens changes off and keeps the plain follow.
-- The maths lives in Shared/Util/TowerCameraMath (unit-tested).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TowerCameraMath = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("TowerCameraMath"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))

local FOLLOW_RATE = 6 -- focus easing; lower trails further behind
local DISTANCE_RATE = 3.2
local FIGHT_RATE = 2.5
local ROLL_RATE = 4
local SNAP_DISTANCE = 60 -- a focus jump this big (floor change, respawn) cuts instead of gliding
local FIGHT_FOV = 3 -- degrees the lens opens in a full fight

local SquadCommandCamera = {}

-- Player-steered values persist between views, like the old zoom/orbit did.
local zoom = 24
local orbit = 0

local look: Vector3? = nil
local distance: number? = nil
local fight = 0
local roll = 0
local startedAt = 0
local lastManualInput = 0

function SquadCommandCamera.Begin(initialLook: Vector3)
	look = initialLook
	distance = nil
	fight = 0
	roll = 0
	startedAt = os.clock()
	lastManualInput = startedAt
end

function SquadCommandCamera.Zoom(delta: number)
	zoom = TowerCameraMath.ClampZoom(zoom + delta)
	lastManualInput = os.clock()
end

function SquadCommandCamera.Orbit(delta: number)
	orbit += delta
	lastManualInput = os.clock()
end

-- One frame. `squadCenter` is nil when no hero position is known (the shot holds its last focus),
-- `spread` is the largest hero distance from that centre, `threat` the enemies' focus point (or nil).
-- Returns the camera CFrame and the degrees to add to the player's FOV setting (apply through
-- SettingsGraphicsEngine.setCinematicFov).
function SquadCommandCamera.Step(
	dt: number,
	squadCenter: Vector3?,
	spread: number,
	threat: Vector3?,
	bossActive: boolean
): (CFrame, number)
	local now = os.clock()
	local reduced = UIFeel.ReducedMotion()
	local centre = squadCenter or look or Vector3.zero

	local blend = 0
	if threat and not reduced then
		blend = TowerCameraMath.SquadThreatBlend((threat - centre).Magnitude, bossActive)
	end
	local aim = threat or centre
	local fx, fy, fz = TowerCameraMath.SquadFocus(centre.X, centre.Y, centre.Z, aim.X, aim.Y, aim.Z, blend)
	local targetLook = Vector3.new(fx, fy, fz)

	local previousLook = look or targetLook
	local currentLook = previousLook
	if (targetLook - currentLook).Magnitude > SNAP_DISTANCE then
		currentLook = targetLook
	else
		currentLook = currentLook:Lerp(targetLook, TowerCameraMath.DampAlpha(FOLLOW_RATE, dt))
	end
	look = currentLook

	local targetDistance = TowerCameraMath.SquadFitDistance(zoom, spread)
	local currentDistance = distance or targetDistance
	distance = currentDistance + (targetDistance - currentDistance) * TowerCameraMath.DampAlpha(DISTANCE_RATE, dt)

	local fightTarget = if blend > 0 then math.clamp(blend / 0.35, 0, 1) else 0
	fight += (fightTarget - fight) * TowerCameraMath.DampAlpha(FIGHT_RATE, dt)

	local introRemaining = 0
	local drift = 0
	if not reduced then
		introRemaining = TowerCameraMath.IntroRemaining(now - startedAt, TowerCameraMath.SQUAD_INTRO_DURATION)
		drift = TowerCameraMath.SquadDrift(now - lastManualInput, now)
	end
	local introAz, introMul, introFov = TowerCameraMath.SquadIntro(introRemaining)

	local az = orbit + introAz + drift
	local horiz, vert = TowerCameraMath.SquadOffset((distance :: number) * introMul, fight)
	local position = currentLook + Vector3.new(horiz * math.sin(az), vert, horiz * math.cos(az))

	-- Bank into a sideways pan: the camera's right axis for this azimuth is (cos az, 0, -sin az), and a
	-- negative roll leans the camera to its right.
	local rollTarget = 0
	if not reduced and dt > 1e-4 then
		local velocity = (currentLook - previousLook) / dt
		rollTarget = TowerCameraMath.SquadRoll(velocity.X * math.cos(az) - velocity.Z * math.sin(az))
	end
	roll += (rollTarget - roll) * TowerCameraMath.DampAlpha(ROLL_RATE, dt)

	local fovOffset = if reduced then 0 else introFov + FIGHT_FOV * fight
	return CFrame.lookAt(position, currentLook) * CFrame.Angles(0, 0, -roll), fovOffset
end

return SquadCommandCamera
