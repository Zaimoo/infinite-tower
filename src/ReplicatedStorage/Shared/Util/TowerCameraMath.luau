--!strict
-- ReplicatedStorage/Shared/Util/TowerCameraMath.luau
-- Pure math for the two tower cameras. Plain numbers in and out, so the CLI test suite can run it
-- with no DataModel. The navigation cam only reacts to play (no scripted shots); the squad command
-- cam is semi-cinematic.
--   * Navigation cam (TowerNavigationCamera): the Master walking a floor. Opens the lens and backs
--     off with speed and with nearby enemies, and kicks briefly when the Master is hit.
--   * Squad command cam (SquadCommandCamera): the bird's-eye view while the squad fights. Fits the
--     squad's spread, leans toward the threat and drops to a wider angle in a fight, cranes in on
--     entry, drifts in a slow orbit when the player stops steering and banks on sideways pans.

local TowerCameraMath = {}

-- ===== Shared ================================================================

-- Frame-rate independent smoothing factor for `lerp(current, target, alpha)`.
function TowerCameraMath.DampAlpha(rate: number, dt: number): number
	return 1 - math.exp(-math.max(rate, 0) * math.max(dt, 0))
end

function TowerCameraMath.SmoothStep(x: number, lo: number, hi: number): number
	if hi <= lo then
		return if x >= hi then 1 else 0
	end
	local t = math.clamp((x - lo) / (hi - lo), 0, 1)
	return t * t * (3 - 2 * t)
end

-- 1 at the start of an intro, easing to 0 at `duration`: the share of the establishing shot left.
function TowerCameraMath.IntroRemaining(elapsed: number, duration: number): number
	if duration <= 0 then
		return 0
	end
	local t = math.clamp(elapsed / duration, 0, 1)
	return (1 - t) ^ 3
end

-- ===== Navigation cam ========================================================

TowerCameraMath.NAV_REFERENCE_SPEED = 16 -- default WalkSpeed, studs/s
TowerCameraMath.NAV_FOV_RUN = 7 -- degrees added at a full run
TowerCameraMath.NAV_FOV_THREAT = 4 -- degrees added in a fight
TowerCameraMath.NAV_PULLBACK_RUN = 1.6 -- studs of extra distance at a full run
TowerCameraMath.NAV_PULLBACK_THREAT = 3.2
TowerCameraMath.NAV_THREAT_RANGE = { Near = 38, Far = 64 } -- enemy distance that counts as "a fight"
TowerCameraMath.IMPACT_DECAY_RATE = 9 -- per second; a hit kick is gone in ~0.3 s
TowerCameraMath.IMPACT_SHAKE_STUDS = 0.35 -- peak sideways jolt of a full-strength hit

-- Walking speed as a 0..1.6 share of a full run.
function TowerCameraMath.NavSpeedRatio(planarSpeed: number): number
	return math.clamp(planarSpeed / TowerCameraMath.NAV_REFERENCE_SPEED, 0, 1.6)
end

-- Fight intensity 0..1 from the nearest enemy distance (nil: nothing around). A boss reads as a
-- full fight from further away.
function TowerCameraMath.NavThreat(nearestEnemyDistance: number?, bossNearby: boolean): number
	if nearestEnemyDistance == nil then
		return 0
	end
	local range = TowerCameraMath.NAV_THREAT_RANGE
	local reach = if bossNearby then 1.3 else 1
	return 1 - TowerCameraMath.SmoothStep(nearestEnemyDistance, range.Near * reach, range.Far * reach)
end

-- (fovKick degrees, pullBack studs) the navigation cam is easing toward.
function TowerCameraMath.NavTargets(speedRatio: number, threat: number): (number, number)
	local run = TowerCameraMath.SmoothStep(speedRatio, 0.35, 1.2)
	local t = math.clamp(threat, 0, 1)
	local fov = TowerCameraMath.NAV_FOV_RUN * run + TowerCameraMath.NAV_FOV_THREAT * t
	local pull = TowerCameraMath.NAV_PULLBACK_RUN * run + TowerCameraMath.NAV_PULLBACK_THREAT * t
	return fov, pull
end

-- Strength 0..1 of the camera kick for a hit that took `damageFraction` of max health. Chip damage
-- still registers; a quarter of the health bar or more is a full kick. No damage, no kick.
function TowerCameraMath.ImpactStrength(damageFraction: number): number
	if damageFraction <= 0 then
		return 0
	end
	return math.clamp(damageFraction * 4, 0.15, 1)
end

-- The kick left after `dt` seconds.
function TowerCameraMath.ImpactDecay(strength: number, dt: number): number
	return math.max(strength, 0) * math.exp(-TowerCameraMath.IMPACT_DECAY_RATE * math.max(dt, 0))
end

-- Camera-space jolt (right, up) in studs for a kick of `strength` at `time`. Deterministic.
function TowerCameraMath.ImpactShake(time: number, strength: number): (number, number)
	local amp = TowerCameraMath.IMPACT_SHAKE_STUDS * math.clamp(strength, 0, 1)
	return math.sin(time * 47) * amp, math.sin(time * 39 + 1.7) * amp * 0.7
end

-- ===== Squad command cam =====================================================

TowerCameraMath.SQUAD_ZOOM_MIN = 10
TowerCameraMath.SQUAD_ZOOM_MAX = 36
TowerCameraMath.SQUAD_INTRO_DURATION = 1.5
TowerCameraMath.SQUAD_IDLE_BEFORE_DRIFT = 2.5 -- seconds of no manual input before the slow drift fades in
TowerCameraMath.SQUAD_THREAT_REACH = { Near = 45, Far = 70 }
TowerCameraMath.SQUAD_MAX_SHIFT = 14 -- studs the framing may lean toward the threat

function TowerCameraMath.ClampZoom(zoom: number): number
	return math.clamp(zoom, TowerCameraMath.SQUAD_ZOOM_MIN, TowerCameraMath.SQUAD_ZOOM_MAX)
end

-- Pull the camera back as the squad spreads out so every hero stays in frame.
function TowerCameraMath.SquadFitDistance(zoom: number, spread: number): number
	local extra = math.clamp(spread - 8, 0, 18) * 0.8
	return TowerCameraMath.ClampZoom(zoom) + extra
end

-- How far toward the threat the frame leans, 0..0.5. No threat, or one out of reach, is 0.
function TowerCameraMath.SquadThreatBlend(threatDistance: number?, bossActive: boolean): number
	if threatDistance == nil then
		return 0
	end
	local reach = TowerCameraMath.SQUAD_THREAT_REACH
	local full = if bossActive then 0.5 else 0.35
	return full * (1 - TowerCameraMath.SmoothStep(threatDistance, reach.Near, reach.Far))
end

-- The point the squad cam looks at: the squad centre leaned toward the threat, capped.
function TowerCameraMath.SquadFocus(
	sx: number, sy: number, sz: number,
	tx: number, ty: number, tz: number,
	blend: number
): (number, number, number)
	local dx, dy, dz = (tx - sx) * blend, (ty - sy) * blend, (tz - sz) * blend
	local len = math.sqrt(dx * dx + dy * dy + dz * dz)
	local cap = TowerCameraMath.SQUAD_MAX_SHIFT
	if len > cap then
		local k = cap / len
		dx, dy, dz = dx * k, dy * k, dz * k
	end
	return sx + dx, sy + dy, sz + dz
end

-- Camera offset from the focus for a distance and fight level (0 calm .. 1 fighting): a high,
-- tidy angle when calm that drops lower and wider in a fight. Returns (horizontal, vertical).
function TowerCameraMath.SquadOffset(distance: number, fight: number): (number, number)
	local f = math.clamp(fight, 0, 1)
	return distance * (0.65 + 0.13 * f), distance * (0.72 - 0.14 * f)
end

-- Slow orbit drift in radians, fading in after `idleSeconds` without manual input.
function TowerCameraMath.SquadDrift(idleSeconds: number, time: number): number
	local ramp = TowerCameraMath.SmoothStep(
		idleSeconds,
		TowerCameraMath.SQUAD_IDLE_BEFORE_DRIFT,
		TowerCameraMath.SQUAD_IDLE_BEFORE_DRIFT + 2.5
	)
	return ramp * 0.12 * math.sin(time * 0.4)
end

-- Banking roll radians from the focus' sideways speed (studs/s along the camera's right).
function TowerCameraMath.SquadRoll(lateralSpeed: number): number
	return math.clamp(lateralSpeed / 20, -1, 1) * math.rad(1.6)
end

-- Establishing crane on entering the view: (azimuthRadians, distanceMultiplier, fovDegrees) for
-- `remaining` from IntroRemaining; neutral (0, 1, 0) at remaining = 0.
function TowerCameraMath.SquadIntro(remaining: number): (number, number, number)
	local r = math.clamp(remaining, 0, 1)
	return math.rad(55) * r, 1 + 0.75 * r, -8 * r
end

return TowerCameraMath
