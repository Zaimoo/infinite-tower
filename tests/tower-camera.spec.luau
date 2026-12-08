--!strict
-- tests/tower-camera.spec.luau
-- Pure math checks for the two semi-cinematic tower cameras (navigation + squad command).

local TowerCameraMath = require(nodes["ReplicatedStorage.Shared.Util.TowerCameraMath"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

test("damping is frame-rate independent and bounded", function()
	assert(TowerCameraMath.DampAlpha(6, 0) == 0)
	assert(TowerCameraMath.DampAlpha(-3, 0.5) == 0, "negative rate must not push away from the target")
	local oneStep = TowerCameraMath.DampAlpha(6, 1 / 30)
	local twoSteps = 1 - (1 - TowerCameraMath.DampAlpha(6, 1 / 60)) ^ 2
	assert(near(oneStep, twoSteps), "two 60 Hz frames must equal one 30 Hz frame")
	assert(TowerCameraMath.DampAlpha(6, 100) <= 1)
end)

test("smoothstep clamps and handles a degenerate range", function()
	assert(TowerCameraMath.SmoothStep(-1, 0, 1) == 0)
	assert(TowerCameraMath.SmoothStep(2, 0, 1) == 1)
	assert(near(TowerCameraMath.SmoothStep(0.5, 0, 1), 0.5))
	assert(TowerCameraMath.SmoothStep(5, 3, 3) == 1)
	assert(TowerCameraMath.SmoothStep(1, 3, 3) == 0)
end)

test("intro starts fully offset and lands exactly neutral", function()
	assert(TowerCameraMath.IntroRemaining(0, 1.7) == 1)
	assert(TowerCameraMath.IntroRemaining(1.7, 1.7) == 0)
	assert(TowerCameraMath.IntroRemaining(9, 1.7) == 0)
	assert(TowerCameraMath.IntroRemaining(1, 0) == 0, "a zero-length intro must not divide by zero")
	local prev = 1
	for i = 1, 17 do
		local r = TowerCameraMath.IntroRemaining(i * 0.1, 1.7)
		assert(r <= prev, "the intro must only ever move toward neutral")
		prev = r
	end
	local az, mul, lift, fov = TowerCameraMath.NavIntro(0)
	assert(az == 0 and mul == 1 and lift == 0 and fov == 0, "nav intro must be neutral at 0")
	local sAz, sMul, sFov = TowerCameraMath.SquadIntro(0)
	assert(sAz == 0 and sMul == 1 and sFov == 0, "squad intro must be neutral at 0")
	local _, startMul, startLift = TowerCameraMath.NavIntro(1)
	assert(startMul > 1 and startLift > 0, "nav intro must start wide and high")
	local _, squadMul = TowerCameraMath.SquadIntro(1)
	assert(squadMul > 1, "squad intro must start wide")
end)

test("intro inputs outside 0..1 are clamped", function()
	local _, mulA = TowerCameraMath.NavIntro(5)
	local _, mulB = TowerCameraMath.NavIntro(1)
	assert(mulA == mulB)
	local _, mulC = TowerCameraMath.NavIntro(-3)
	assert(mulC == 1)
end)

test("sway is deterministic and scales with amplitude", function()
	local y1, p1, r1 = TowerCameraMath.Sway(3.2, 0.01)
	local y2, p2, r2 = TowerCameraMath.Sway(3.2, 0.01)
	assert(y1 == y2 and p1 == p2 and r1 == r2)
	local y0, p0, r0 = TowerCameraMath.Sway(3.2, 0)
	assert(y0 == 0 and p0 == 0 and r0 == 0, "zero amplitude must not move the camera")
	assert(math.abs(y1) <= 0.01 and math.abs(p1) <= 0.007 and math.abs(r1) <= 0.005)
end)

test("navigation speed ratio is capped and never negative", function()
	assert(TowerCameraMath.NavSpeedRatio(0) == 0)
	assert(near(TowerCameraMath.NavSpeedRatio(16), 1))
	assert(TowerCameraMath.NavSpeedRatio(500) == 1.6)
	assert(TowerCameraMath.NavSpeedRatio(-4) == 0)
end)

test("fight intensity rises as enemies close in, and a boss reaches further", function()
	assert(TowerCameraMath.NavThreat(nil, false) == 0)
	assert(TowerCameraMath.NavThreat(10, false) == 1)
	assert(TowerCameraMath.NavThreat(200, false) == 0)
	local mid = 50
	assert(TowerCameraMath.NavThreat(mid, true) > TowerCameraMath.NavThreat(mid, false), "a boss counts from further away")
	local prev = 1
	for d = 38, 64, 2 do
		local t = TowerCameraMath.NavThreat(d, false)
		assert(t <= prev, "threat must fall as distance grows")
		prev = t
	end
end)

test("navigation targets: standing still is neutral, a run kicks the lens, a fight opens it further", function()
	local fov0, pull0, roll0 = TowerCameraMath.NavTargets(0, 0, 0)
	assert(fov0 == 0 and pull0 == 0 and roll0 == 0, "idle must add nothing")
	local fovRun, pullRun = TowerCameraMath.NavTargets(1, 0, 0)
	assert(fovRun > 5 and pullRun > 1)
	local fovFight, pullFight = TowerCameraMath.NavTargets(0, 0, 1)
	assert(fovFight > 0 and pullFight > pullRun, "a fight backs off further than a run")
	local fovBoth = TowerCameraMath.NavTargets(1, 0, 1)
	assert(fovBoth > fovRun and fovBoth > fovFight)
	assert(fovBoth <= TowerCameraMath.NAV_FOV_RUN + TowerCameraMath.NAV_FOV_THREAT + 1e-9, "kick must stay inside its caps")
end)

test("banking leans with sideways speed, is bounded and fades at low speed", function()
	local _, _, rollRight = TowerCameraMath.NavTargets(1, 1, 0)
	local _, _, rollLeft = TowerCameraMath.NavTargets(1, -1, 0)
	assert(rollRight > 0 and rollLeft < 0 and near(rollRight, -rollLeft))
	local _, _, rollHuge = TowerCameraMath.NavTargets(1.6, 9, 0)
	assert(near(rollHuge, TowerCameraMath.NAV_MAX_ROLL), "roll must not exceed its cap")
	local _, _, rollSlow = TowerCameraMath.NavTargets(0.2, 1, 0)
	assert(rollSlow < rollRight)
end)

test("squad zoom is clamped and the fit distance grows with spread", function()
	assert(TowerCameraMath.ClampZoom(1) == TowerCameraMath.SQUAD_ZOOM_MIN)
	assert(TowerCameraMath.ClampZoom(99) == TowerCameraMath.SQUAD_ZOOM_MAX)
	assert(TowerCameraMath.SquadFitDistance(24, 0) == 24)
	assert(TowerCameraMath.SquadFitDistance(24, 8) == 24, "a tight squad needs no extra distance")
	assert(TowerCameraMath.SquadFitDistance(24, 20) > 24)
	assert(TowerCameraMath.SquadFitDistance(24, 400) == 24 + 18 * 0.8, "the fit allowance is capped")
	assert(TowerCameraMath.SquadFitDistance(500, 0) == TowerCameraMath.SQUAD_ZOOM_MAX, "a wild zoom is clamped first")
end)

test("squad threat lean: none without a threat, stronger for a boss, fades with distance", function()
	assert(TowerCameraMath.SquadThreatBlend(nil, false) == 0)
	assert(near(TowerCameraMath.SquadThreatBlend(5, false), 0.35))
	assert(near(TowerCameraMath.SquadThreatBlend(5, true), 0.5))
	assert(TowerCameraMath.SquadThreatBlend(500, true) == 0)
	assert(TowerCameraMath.SquadThreatBlend(60, false) < TowerCameraMath.SquadThreatBlend(46, false))
end)

test("squad focus leans toward the threat but never further than the cap", function()
	local x, y, z = TowerCameraMath.SquadFocus(0, 0, 0, 10, 0, 0, 0.5)
	assert(near(x, 5) and near(y, 0) and near(z, 0))
	local nx, ny, nz = TowerCameraMath.SquadFocus(3, 4, 5, 100, 100, 100, 0)
	assert(nx == 3 and ny == 4 and nz == 5, "zero blend must leave the focus on the squad")
	local fx, fy, fz = TowerCameraMath.SquadFocus(0, 0, 0, 300, 0, 400, 0.5)
	local shift = math.sqrt(fx * fx + fy * fy + fz * fz)
	assert(near(shift, TowerCameraMath.SQUAD_MAX_SHIFT, 1e-6), "the lean is capped")
	assert(near(fz / fx, 400 / 300, 1e-6), "the cap must keep the direction")
end)

test("squad angle drops and widens in a fight and stays ahead of the ground", function()
	local calmH, calmV = TowerCameraMath.SquadOffset(24, 0)
	local fightH, fightV = TowerCameraMath.SquadOffset(24, 1)
	assert(fightV < calmV and fightH > calmH)
	assert(fightV > 0, "the camera must stay above the squad")
	local overH, overV = TowerCameraMath.SquadOffset(24, 7)
	assert(overH == fightH and overV == fightV, "fight level is clamped")
end)

test("squad drift waits for the player to stop steering", function()
	assert(TowerCameraMath.SquadDrift(0, 12.7) == 0)
	assert(TowerCameraMath.SquadDrift(TowerCameraMath.SQUAD_IDLE_BEFORE_DRIFT, 12.7) == 0)
	local early = math.abs(TowerCameraMath.SquadDrift(3.2, 12.7))
	local settled = math.abs(TowerCameraMath.SquadDrift(30, 12.7))
	assert(settled >= early)
	assert(settled <= 0.12 + 1e-9, "drift amplitude is capped")
end)

test("squad roll is signed, bounded and zero when the shot is still", function()
	assert(TowerCameraMath.SquadRoll(0) == 0)
	assert(TowerCameraMath.SquadRoll(8) > 0 and TowerCameraMath.SquadRoll(-8) < 0)
	assert(near(TowerCameraMath.SquadRoll(1e6), math.rad(1.6)))
	assert(near(TowerCameraMath.SquadRoll(-1e6), -math.rad(1.6)))
end)

print(string.format("tower-camera.spec: %d tests passed", passed))
