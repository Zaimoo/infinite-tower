--!strict
-- tests/prompt-placement.spec.luau
-- The action-prompt card slides out of its facility toward the player (Util/PromptPlacement):
-- footprint exit distances, the reach cap, and the standoff that keeps it short of the player.

local P = require(nodes["ReplicatedStorage.Shared.Util.PromptPlacement"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

test("exit distance from the centre of a box follows the approach direction", function()
	-- A portal-like footprint: wide (hx 10) and shallow (hz 3).
	assert(near(P.ExitDistance(0, 0, 0, 1, 10, 3), 3)) -- approached head-on: out the front face
	assert(near(P.ExitDistance(0, 0, 0, -1, 10, 3), 3)) -- from behind: out the back face
	assert(near(P.ExitDistance(0, 0, 1, 0, 10, 3), 10)) -- from the side: along the long axis
	assert(near(P.ExitDistance(0, 0, 1, 1, 10, 3), 3 * math.sqrt(2))) -- diagonal hits the short face first
	-- Direction length does not matter.
	assert(near(P.ExitDistance(0, 0, 0, 40, 10, 3), 3))
end)

test("exit distance from an off-centre anchor and from outside the box", function()
	assert(near(P.ExitDistance(0, 2, 0, 1, 10, 3), 1)) -- anchor already near the front face
	assert(near(P.ExitDistance(0, 2, 0, -1, 10, 3), 5)) -- the far face is further
	assert(P.ExitDistance(0, 5, 0, 1, 10, 3) == 0) -- anchor outside the footprint: no pull
	assert(P.ExitDistance(0, 0, 0, 0, 10, 3) == 0) -- no direction
end)

test("reach pads the exit and caps huge models", function()
	assert(P.Reach(0) == 0)
	assert(near(P.Reach(3), 3 + P.EDGE_PAD))
	assert(P.Reach(500) == P.MAX_PULL) -- the tower must not fling the card across the hub
end)

test("offset pulls toward the viewer, up to reach, and stays short of them", function()
	-- Viewer 18 studs out along +Z, reach 9: the full reach is used.
	local dx, dz = P.Offset(0, 0, 0, 18, 9)
	assert(near(dx, 0) and near(dz, 9))
	-- Viewer only 6 studs away: the card stops STANDOFF studs short of them.
	dx, dz = P.Offset(0, 0, 6, 0, 9)
	assert(near(dx, 6 - P.STANDOFF) and near(dz, 0))
	-- Viewer inside the standoff: no pull at all.
	dx, dz = P.Offset(0, 0, 0, 2, 9)
	assert(near(dx, 0) and near(dz, 0))
	-- Diagonal approach keeps the direction.
	dx, dz = P.Offset(10, 10, 20, 20, 5)
	assert(near(dx, 5 / math.sqrt(2)) and near(dz, 5 / math.sqrt(2)))
	-- No reach (point anchor outside any footprint): stays on the anchor.
	dx, dz = P.Offset(0, 0, 0, 18, 0)
	assert(dx == 0 and dz == 0)
end)

test("fountain: the card lands on the basin rim on the player's side", function()
	-- PromptReach = rim radius + 1.5; player at the 18-stud activation edge on the -X side.
	local rimRadius = 11
	local dx, dz = P.Offset(0, 0, -18, 0, rimRadius + 1.5)
	assert(near(dx, -(rimRadius + 1.5)) and near(dz, 0))
	-- Walking around to +Z moves the card with them.
	dx, dz = P.Offset(0, 0, 0, 16, rimRadius + 1.5)
	assert(near(dx, 0) and near(dz, 12))
end)

print(string.format("prompt-placement: %d tests passed", passed))
