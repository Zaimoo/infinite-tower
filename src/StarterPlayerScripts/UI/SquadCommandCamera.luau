--!strict
-- StarterPlayerScripts/UI/SquadCommandCamera.luau
-- The bird's-eye camera for watching a squad that was sent up the tower (TowerController's [V] view).
-- TowerController owns the input and the Scriptable camera type; this module owns the framing, which
-- only reacts to the squad and the fight:
--   * a smooth, responsive follow of the squad;
--   * auto-fit: the camera backs off as the squad spreads out;
--   * fight framing: the frame leans toward the enemies (more toward a boss), drops to a lower, wider
--     angle and opens the lens a touch while a fight is on.
-- Reduce Motion keeps the plain follow and fit. The maths lives in Shared/Util/TowerCameraMath.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TowerCameraMath = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("TowerCameraMath"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))

local FOLLOW_RATE = 10 -- focus easing (the original bird's-eye follow rate)
local DISTANCE_RATE = 4
local FIGHT_RATE = 3
local SNAP_DISTANCE = 60 -- a focus jump this big (floor change, respawn) cuts instead of gliding
local FIGHT_FOV = 3 -- degrees the lens opens in a full fight

local SquadCommandCamera = {}

-- Player-steered values persist between views.
local zoom = 24
local orbit = 0

local look: Vector3? = nil
local distance: number? = nil
local fight = 0

function SquadCommandCamera.Begin(initialLook: Vector3)
	look = initialLook
	distance = nil
	fight = 0
end

function SquadCommandCamera.Zoom(delta: number)
	zoom = TowerCameraMath.ClampZoom(zoom + delta)
end

function SquadCommandCamera.Orbit(delta: number)
	orbit += delta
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
	local reduced = UIFeel.ReducedMotion()
	local centre = squadCenter or look or Vector3.zero

	local blend = 0
	if threat and not reduced then
		blend = TowerCameraMath.SquadThreatBlend((threat - centre).Magnitude, bossActive)
	end
	local aim = threat or centre
	local fx, fy, fz = TowerCameraMath.SquadFocus(centre.X, centre.Y, centre.Z, aim.X, aim.Y, aim.Z, blend)
	local targetLook = Vector3.new(fx, fy, fz)

	local currentLook = look or targetLook
	if (targetLook - currentLook).Magnitude > SNAP_DISTANCE then
		currentLook = targetLook
	else
		currentLook = currentLook:Lerp(targetLook, TowerCameraMath.DampAlpha(FOLLOW_RATE, dt))
	end
	look = currentLook

	local targetDistance = TowerCameraMath.SquadFitDistance(zoom, spread)
	local currentDistance = distance or targetDistance
	currentDistance += (targetDistance - currentDistance) * TowerCameraMath.DampAlpha(DISTANCE_RATE, dt)
	distance = currentDistance

	local fightTarget = if blend > 0 then math.clamp(blend / 0.35, 0, 1) else 0
	fight += (fightTarget - fight) * TowerCameraMath.DampAlpha(FIGHT_RATE, dt)

	local horiz, vert = TowerCameraMath.SquadOffset(currentDistance, fight)
	local position = currentLook + Vector3.new(horiz * math.sin(orbit), vert, horiz * math.cos(orbit))
	local fovOffset = if reduced then 0 else FIGHT_FOV * fight
	return CFrame.lookAt(position, currentLook), fovOffset
end

return SquadCommandCamera
