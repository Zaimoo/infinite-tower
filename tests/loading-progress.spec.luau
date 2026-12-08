--!strict
-- tests/loading-progress.spec.luau
-- LoadingProgress: monotonic phase-weighted progress and status labels for the join loading screen.

local LoadingProgress = require(nodes["ReplicatedFirst.LoadingScreen.LoadingProgress"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function approx(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-4)
end

test("loading progress starts at zero and advances across every phase to 1.0", function()
	local tracker = LoadingProgress.new()
	assert(approx(tracker:Value(), 0), "starts at 0")
	assert(tracker:Status() == "Connecting to world...", "initial status")

	tracker:SetGameLoaded(1)
	assert(approx(tracker:Value(), 0.10), "GameLoaded contributes 10%")
	assert(tracker:Status() == "Loading assets...", "moves to assets status")

	tracker:SetPreload(5, 10)
	assert(approx(tracker:Value(), 0.325), "half preload contributes 22.5%")

	tracker:SetPreload(10, 10)
	assert(approx(tracker:Value(), 0.55), "full preload reaches 55%")
	assert(tracker:Status() == "Loading the Hub...", "moves to Hub stream status")

	tracker:SetHubStream(0.5)
	assert(approx(tracker:Value(), 0.70), "half hub stream reaches 70%")

	tracker:SetHubStream(1)
	assert(approx(tracker:Value(), 0.85), "full hub stream reaches 85%")
	assert(tracker:Status() == "Entering your island...", "moves to island entry status")

	tracker:SetSpawnReady(1)
	assert(approx(tracker:Value(), 1.0), "full spawn ready reaches 100%")
	assert(tracker:Status() == "Ready!", "status becomes Ready!")
end)

test("loading progress is strictly monotonic and guards NaN or out-of-range inputs", function()
	local tracker = LoadingProgress.new()
	tracker:SetGameLoaded(1)
	tracker:SetPreload(8, 10)
	local peak = tracker:Value()

	tracker:SetGameLoaded(0)
	tracker:SetPreload(2, 10)
	tracker:SetHubStream(-5)
	tracker:SetSpawnReady(0 / 0) -- NaN
	assert(approx(tracker:Value(), peak), "progress never regresses on smaller, negative, or NaN inputs")

	tracker:SetPreload(999, 10)
	assert(tracker:Value() <= 1, "progress is clamped at 1")
end)

test("empty preload list completes preload immediately and Finish snaps to 100%", function()
	local tracker = LoadingProgress.new()
	tracker:SetPreload(0, 0)
	assert(approx(tracker:Value(), 0.45), "zero total items marks preload complete")

	tracker:Finish()
	assert(approx(tracker:Value(), 1.0), "Finish snaps progress to 1.0")
	assert(tracker:Status() == "Ready!", "Finish sets Ready! status")
end)

print(string.format("loading-progress.spec: %d passed", passed))
