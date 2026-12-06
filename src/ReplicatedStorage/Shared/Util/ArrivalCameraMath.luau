--!strict
-- ReplicatedStorage/Shared/Util/ArrivalCameraMath.luau
-- Pure math for one-time camera yaw alignment on successful fast travel (hub-polish Step 2).
-- Preserves zoom distance, clamps pitch into comfortable bounds, takes the shortest angular path,
-- and refuses to fight first-person, shift-lock, or custom/scripted cameras.

export type AlignGuard = {
	CameraType: string,
	Distance: number,
	LockedFirstPerson: boolean?,
	MouseLocked: boolean?,
	FlatTargetDistance: number,
}

export type Plan = {
	StartAzimuth: number,
	DeltaAzimuth: number,
	StartPitch: number,
	TargetPitch: number,
	Distance: number,
}

local ArrivalCameraMath = {}

ArrivalCameraMath.MIN_ZOOM_DISTANCE = 2.5 -- below this counts as first-person
ArrivalCameraMath.MIN_PITCH_RAD = math.rad(10)
ArrivalCameraMath.MAX_PITCH_RAD = math.rad(34)
ArrivalCameraMath.MIN_TARGET_FLAT_DIST = 1.0
ArrivalCameraMath.SKIP_DELTA_RAD = math.rad(2.5) -- already facing landmark

-- Wraps an angle in radians to (-pi, pi].
function ArrivalCameraMath.WrapPi(angle: number): number
	local wrapped = (angle + math.pi) % (2 * math.pi) - math.pi
	if wrapped <= -math.pi then
		wrapped += 2 * math.pi
	end
	return wrapped
end

function ArrivalCameraMath.ShouldAlign(g: AlignGuard): boolean
	if g.CameraType ~= "Custom" then
		return false
	end
	if g.LockedFirstPerson or g.MouseLocked then
		return false
	end
	if g.Distance < ArrivalCameraMath.MIN_ZOOM_DISTANCE then
		return false
	end
	if g.FlatTargetDistance < ArrivalCameraMath.MIN_TARGET_FLAT_DIST then
		return false
	end
	return true
end

-- Computes an alignment plan from the camera's current position around `subjectPos` toward `lookAtPos`.
-- Returns nil when the camera is already aligned or cannot safely align.
function ArrivalCameraMath.ComputePlan(
	camPos: { X: number, Y: number, Z: number },
	subjectPos: { X: number, Y: number, Z: number },
	lookAtPos: { X: number, Y: number, Z: number }
): Plan?
	local ox = camPos.X - subjectPos.X
	local oy = camPos.Y - subjectPos.Y
	local oz = camPos.Z - subjectPos.Z
	local dist = math.sqrt(ox * ox + oy * oy + oz * oz)
	if dist < ArrivalCameraMath.MIN_ZOOM_DISTANCE then
		return nil
	end

	local lx = lookAtPos.X - subjectPos.X
	local lz = lookAtPos.Z - subjectPos.Z
	local flatLen = math.sqrt(lx * lx + lz * lz)
	if flatLen < ArrivalCameraMath.MIN_TARGET_FLAT_DIST then
		return nil
	end

	local startAzimuth = math.atan2(ox, oz)
	-- Place camera behind the subject (opposite the landmark direction).
	local targetAzimuth = math.atan2(-lx, -lz)
	local deltaAzimuth = ArrivalCameraMath.WrapPi(targetAzimuth - startAzimuth)

	local startPitch = math.asin(math.clamp(oy / dist, -0.98, 0.98))
	local targetPitch = math.clamp(startPitch, ArrivalCameraMath.MIN_PITCH_RAD, ArrivalCameraMath.MAX_PITCH_RAD)

	if math.abs(deltaAzimuth) < ArrivalCameraMath.SKIP_DELTA_RAD and math.abs(targetPitch - startPitch) < 0.02 then
		return nil
	end

	return {
		StartAzimuth = startAzimuth,
		DeltaAzimuth = deltaAzimuth,
		StartPitch = startPitch,
		TargetPitch = targetPitch,
		Distance = dist,
	}
end

-- Evaluates offset (X, Y, Z) from `subjectPos` at normalized progress alpha in [0, 1].
function ArrivalCameraMath.SampleOffset(plan: Plan, alpha: number): (number, number, number)
	local t = math.clamp(alpha, 0, 1)
	local az = plan.StartAzimuth + plan.DeltaAzimuth * t
	local pitch = plan.StartPitch + (plan.TargetPitch - plan.StartPitch) * t
	local cosP = math.cos(pitch)
	return math.sin(az) * cosP * plan.Distance, math.sin(pitch) * plan.Distance, math.cos(az) * cosP * plan.Distance
end

return ArrivalCameraMath
