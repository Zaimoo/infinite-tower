--!strict
-- ReplicatedFirst/LoadingScreen/LoadingProgress.luau
-- Pure progress accumulator for the join loading screen. Combines the parallel loading phases
-- (DataModel replication, critical asset preload, critical hub stream, character/plot readiness)
-- into a single monotonic [0, 1] fraction and user-facing status line.

export type Tracker = {
	SetGameLoaded: (self: Tracker, fraction: number) -> (),
	SetPreload: (self: Tracker, completed: number, total: number) -> (),
	SetHubStream: (self: Tracker, fraction: number) -> (),
	SetSpawnReady: (self: Tracker, fraction: number) -> (),
	Finish: (self: Tracker) -> (),
	Value: (self: Tracker) -> number,
	Status: (self: Tracker) -> string,
}

local WEIGHT_LOADED = 0.10
local WEIGHT_PRELOAD = 0.45
local WEIGHT_STREAM = 0.30
local WEIGHT_SPAWN = 0.15

local LoadingProgress = {}

local function clamp01(value: number): number
	if value ~= value then -- NaN guard
		return 0
	end
	return math.clamp(value, 0, 1)
end

function LoadingProgress.new(): Tracker
	local loaded = 0
	local preload = 0
	local stream = 0
	local spawnReady = 0
	local finished = false
	local peak = 0

	local self = {} :: Tracker

	local function recompute(): number
		if finished then
			peak = 1
			return 1
		end
		local raw = loaded * WEIGHT_LOADED
			+ preload * WEIGHT_PRELOAD
			+ stream * WEIGHT_STREAM
			+ spawnReady * WEIGHT_SPAWN
		peak = math.max(peak, clamp01(raw))
		return peak
	end

	function self.SetGameLoaded(_: Tracker, fraction: number)
		loaded = math.max(loaded, clamp01(fraction))
		recompute()
	end

	function self.SetPreload(_: Tracker, completed: number, total: number)
		local fraction = if total <= 0 then 1 else clamp01(completed / total)
		preload = math.max(preload, fraction)
		recompute()
	end

	function self.SetHubStream(_: Tracker, fraction: number)
		stream = math.max(stream, clamp01(fraction))
		recompute()
	end

	function self.SetSpawnReady(_: Tracker, fraction: number)
		spawnReady = math.max(spawnReady, clamp01(fraction))
		recompute()
	end

	function self.Finish(_: Tracker)
		finished = true
		loaded = 1
		preload = 1
		stream = 1
		spawnReady = 1
		peak = 1
	end

	function self.Value(_: Tracker): number
		return recompute()
	end

	function self.Status(_: Tracker): string
		if finished or peak >= 0.999 then
			return "Ready!"
		end
		if loaded < 1 then
			return "Connecting to world..."
		end
		if preload < 1 then
			return "Loading assets..."
		end
		if stream < 1 then
			return "Loading the Hub..."
		end
		return "Entering your island..."
	end

	return self
end

return LoadingProgress
