--!strict
-- tests/arrival-camera.spec.luau
-- Pure math checks for one-time arrival camera yaw alignment (hub-polish Step 2).

local ArrivalCameraMath = require(nodes["ReplicatedStorage.Shared.Util.ArrivalCameraMath"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

test("camera at HubArrival looking west aligns behind avatar facing north toward the Dais", function()
	local subject = { X = 0, Y = 16, Z = -735 }
	local dais = { X = 0, Y = 16, Z = -796 } -- north (-Z)
	-- Camera starts to the east (+X), looking west across the red runner
	local camPos = { X = 18, Y = 22, Z = -735 }
	local plan = ArrivalCameraMath.ComputePlan(camPos, subject, dais)
	assert(plan ~= nil, "expected alignment plan")
	local ox, oy, oz = ArrivalCameraMath.SampleOffset(plan :: any, 1.0)
	assert(math.abs(ox) < 0.01, `expected X≈0 behind avatar, got {ox}`)
	assert(oz > 10, `expected camera south (+Z) of avatar facing north, got {oz}`)
	assert(oy > 0, `expected camera elevated above subject, got {oy}`)
	local endDist = math.sqrt(ox * ox + oy * oy + oz * oz)
	local startDist = math.sqrt(18 * 18 + 6 * 6)
	assert(math.abs(endDist - startDist) < 0.01, "zoom distance must be preserved")
end)

test("shortest angular path wraps across +-pi without spinning 340 degrees", function()
	local delta = ArrivalCameraMath.WrapPi(math.rad(-170) - math.rad(170))
	assert(math.abs(math.deg(delta) - 20) < 0.01, `expected +20 deg, got {math.deg(delta)}`)
end)

test("guards block first-person, shift-lock, and scripted cameras", function()
	assert(not ArrivalCameraMath.ShouldAlign({ CameraType = "Scriptable", Distance = 16, FlatTargetDistance = 40 }))
	assert(not ArrivalCameraMath.ShouldAlign({ CameraType = "Custom", Distance = 1.5, FlatTargetDistance = 40 }))
	assert(not ArrivalCameraMath.ShouldAlign({ CameraType = "Custom", Distance = 16, LockedFirstPerson = true, FlatTargetDistance = 40 }))
	assert(not ArrivalCameraMath.ShouldAlign({ CameraType = "Custom", Distance = 16, MouseLocked = true, FlatTargetDistance = 40 }))
	assert(ArrivalCameraMath.ShouldAlign({ CameraType = "Custom", Distance = 16, FlatTargetDistance = 40 }))
end)

test("returns nil when already facing the landmark", function()
	local subject = { X = 0, Y = 16, Z = -735 }
	local dais = { X = 0, Y = 16, Z = -796 }
	local camPos = { X = 0, Y = 22, Z = -719 } -- already south looking north at comfortable pitch
	assert(ArrivalCameraMath.ComputePlan(camPos, subject, dais) == nil)
end)

print(string.format("arrival-camera.spec: %d passed", passed))
