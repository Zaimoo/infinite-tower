--!strict
-- ReplicatedFirst/LoadingScreen (LocalScript)
-- The join loading screen. Replaces Roblox's default loader, covers the HUD while the game loads,
-- preloads the critical assets in PreloadManifest, then executes the diagonal curtain wipe-across
-- reveal and sets the LocalPlayer attribute "ClientLoaded" so popups (OfflineRewardModal,
-- OnboardingGuide) wait for it.
-- The screen stays up until the critical assets and the hub have finished loading. Skip appears after
-- SKIP_AFTER seconds, and HARD_CAP is only a safety net against a stalled connection. Background
-- assets keep preloading after the reveal.
-- The phases run side by side, not one after another: the critical preload, PreviewWarmup (renders
-- every hero and weapon template so their meshes decode before a card shows them) and the critical
-- hub stream (the Commons centre and the player's own plot) all start together once the game loads.
-- The rest of the hub (HubLayout.StreamPreloadPoints) streams after the reveal, so walking past plots
-- and the tower later does not hitch; the place keeps it loaded (StreamOutBehavior = LowMemory).
-- A stream request can return before its area has fully arrived, so the critical stream counts as
-- done once its requests are done and no hub part has streamed in for HUB_SETTLE_QUIET seconds.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local SKIP_AFTER = 8 -- seconds before the Skip button appears
local HARD_CAP = 90 -- safety net: seconds before the screen closes no matter what
local LOADED_GUARD = 15 -- longest wait for game.Loaded
local CHARACTER_GUARD = 3 -- brief wait for character / Waiting Room camera to settle
local POST_ASSIGN_TELEPORT_GUARD = 6 -- longest wait for PlotTeleported after leaving the queue
local MIN_VISIBLE = 1.35 -- keep the centered logo up long enough to read cleanly, even on warm cache
local CHUNK = 10 -- assets per PreloadAsync call (keeps progress bar ticking smoothly)
local PRELOAD_WORKERS = 4 -- PreloadAsync calls in flight at once, so one slow asset does not stall the rest
local WIPE_TIME = 0.60
local BAR_FINISH_GUARD = 0.35 -- brief glide so the bar reaches 100% cleanly before the curtain wipes
local WARMUP_DISPLAY_ORDER = -1000 -- under the HUD as well as under this screen
local WARMUP_LINGER = 2 -- seconds the warm-up keeps rendering after the critical pass
local HUB_STREAM_PARALLEL = 6 -- stream requests in flight at once
local HUB_REQUEST_TIMEOUT = 30 -- longest a single stream request may take
local HUB_SETTLE_QUIET = 0.5 -- seconds with no hub part arriving before the critical hub counts as loaded
-- Server-built hub geometry; client effects live elsewhere, so arrivals here are streaming.
local HUB_CONTAINERS = { "WaitingRoomPlots", "BaseOverhaulGeometry" }

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local LoadingProgress = require(script:WaitForChild("LoadingProgress"))
local LoadingScreenView = require(script:WaitForChild("LoadingScreenView"))
local PreviewWarmup = require(script:WaitForChild("PreviewWarmup"))
local progress = LoadingProgress.new()
local view = LoadingScreenView.new(playerGui)

local function syncProgress()
	view:SetProgress(progress:Value(), progress:Status())
end
syncProgress()

local startedAt = os.clock()
local finished = false
local closing = false -- true once the diagonal wipe reveal begins; prevents warmup grid peeking

local function finish()
	progress:Finish()
	syncProgress()
	finished = true
end

local function isQueued(): boolean
	return player:GetAttribute("PlotAssignState") == "QUEUED"
end

local function syncQueueUI()
	if isQueued() then
		finished = false
		local pos = tonumber(player:GetAttribute("PlotQueuePosition")) or 1
		local total = tonumber(player:GetAttribute("PlotQueueTotal")) or pos
		view:SetSkipAllowed(false)
		view:SetQueueStatus(true, pos, total)
	else
		view:SetQueueStatus(false)
		view:SetSkipAllowed(true)
	end
end

local queueConns: { RBXScriptConnection } = {
	player:GetAttributeChangedSignal("PlotAssignState"):Connect(syncQueueUI),
	player:GetAttributeChangedSignal("PlotQueuePosition"):Connect(syncQueueUI),
	player:GetAttributeChangedSignal("PlotQueueTotal"):Connect(syncQueueUI),
}
syncQueueUI()

-- Preload the loading screen's own stickman cutout logo so it reveals razor-sharp without pop-in.
-- Bounded, so a slow logo fetch cannot hold up the loader below.
do
	local logoDone = false
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(view.PreloadTargets)
		end)
		logoDone = true
	end)
	local logoStart = os.clock()
	while not logoDone and os.clock() - logoStart < 1.5 do
		task.wait()
	end
end
view:RevealLogo()

local failedIds: { string } = {}
-- Chunks are pulled by PRELOAD_WORKERS threads; returns once every chunk is done.
local function preload(list: { any }, onProgress: ((completed: number, total: number) -> ())?)
	local total = #list
	if total == 0 then
		if onProgress then
			onProgress(1, 1)
		end
		return
	end
	local nextStart = 1
	local completed = 0
	local running = 0
	local function worker()
		while nextStart <= total do
			local first = nextStart
			nextStart += CHUNK
			local last = math.min(first + CHUNK - 1, total)
			local chunkSize = last - first + 1
			local chunk = table.move(list, first, last, 1, {})
			local chunkSeen = 0
			pcall(function()
				ContentProvider:PreloadAsync(chunk, function(contentId: string, fetchStatus: Enum.AssetFetchStatus)
					-- Ignore empty contentId callbacks emitted by Roblox for TextLabels using custom FontFamily assets.
					if contentId == "" then
						return
					end
					if fetchStatus == Enum.AssetFetchStatus.Failure or fetchStatus == Enum.AssetFetchStatus.TimedOut then
						table.insert(failedIds, contentId)
					end
					if onProgress and chunkSeen < chunkSize then
						chunkSeen += 1
						completed += 1
						onProgress(completed, total)
					end
				end)
			end)
			if onProgress and chunkSeen < chunkSize then
				completed += (chunkSize - chunkSeen)
				onProgress(completed, total)
			end
		end
		running -= 1
	end
	for _ = 1, math.min(PRELOAD_WORKERS, math.ceil(total / CHUNK)) do
		running += 1
		task.spawn(worker)
	end
	while running > 0 do
		task.wait(0.05)
	end
end

local backgroundTargets: { any } = {}
local backgroundReady = false
local warmup: PreviewWarmup.Warmup? = nil
local warmupSettled = false -- startWarmup returned (with or without a warm-up)
local criticalDone = false
local deferredStreamPoints: { Vector3 } = {}

-- Render every hero and weapon template behind the screen (see PreviewWarmup).
local function startWarmup()
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local folders: { Instance } = {}
	for _, name in { "Heroes", "Weapons" } do
		local folder = assets and assets:FindFirstChild(name)
		if folder then
			table.insert(folders, folder)
		end
	end
	local ok, result = pcall(PreviewWarmup.Start, playerGui, WARMUP_DISPLAY_ORDER, folders)
	warmupSettled = true
	if not ok then
		warn(`[LoadingScreen] preview warm-up failed: {result}`)
		return
	end
	warmup = result
	if closing then
		result.Shrink() -- reveal started while building: keep it tucked out of sight
	end
end

-- The player's own plot, once the server has handed it out (plots carry OwnerUserId).
local function ownPlotPosition(): Vector3?
	local plots = workspace:FindFirstChild("WaitingRoomPlots")
	if not plots then
		return nil
	end
	for _, plot in plots:GetChildren() do
		if plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == player.UserId then
			local anchor = plot:FindFirstChild("PlotBeaconAnchor")
			local part = anchor and (anchor:FindFirstChild("AnchorPart") or (if anchor:IsA("BasePart") then anchor else nil))
			if part and part:IsA("BasePart") then
				return part.Position
			end
			return plot:GetPivot().Position
		end
	end
	return nil
end

-- Streams the hub in behind the screen, a few points at a time, and returns once it has all arrived (every
-- request done, then HUB_SETTLE_QUIET seconds without a hub part streaming in) or the player skips.
local function streamHub(configFolder: Instance?)
	local module = configFolder and configFolder:WaitForChild("HubLayout", 10)
	if not (module and module:IsA("ModuleScript")) then
		return
	end
	local ok, result = pcall(function()
		return (require :: any)(module).StreamPreloadPoints()
	end)
	if not ok then
		warn(`[LoadingScreen] hub stream points failed: {result}`)
		return
	end
	local all = result :: { Vector3 }
	-- Behind the curtain: the player's own plot and the Commons centre. Every other point streams
	-- after the reveal (streamDeferred), instead of holding the screen for the whole hub.
	local points: { Vector3 } = {}
	local own = ownPlotPosition()
	if own then
		table.insert(points, own)
	end
	local nearestToCentre: Vector3? = nil
	for _, point in all do
		if not nearestToCentre or point.Magnitude < (nearestToCentre :: Vector3).Magnitude then
			nearestToCentre = point
		end
	end
	for _, point in all do
		if point == nearestToCentre then
			table.insert(points, point)
		else
			table.insert(deferredStreamPoints, point)
		end
	end

	local lastArrival = os.clock()
	local connections: { RBXScriptConnection } = {}
	for _, name in HUB_CONTAINERS do
		local container = workspace:FindFirstChild(name)
		if container then
			table.insert(connections, container.DescendantAdded:Connect(function(inst)
				if inst:IsA("BasePart") then
					lastArrival = os.clock()
				end
			end))
		end
	end

	local nextIndex = 1
	local completedRequests = 0
	local totalPoints = #points
	local inFlight = 0
	local function worker()
		while nextIndex <= totalPoints and not finished do
			local point = points[nextIndex]
			nextIndex += 1
			local requested, err = pcall(player.RequestStreamAroundAsync, player, point, HUB_REQUEST_TIMEOUT)
			if not requested then
				warn(`[LoadingScreen] hub stream request failed: {err}`)
			end
			completedRequests += 1
			if totalPoints > 0 then
				progress:SetHubStream((completedRequests / totalPoints) * 0.75)
				syncProgress()
			end
		end
		inFlight -= 1
	end
	for _ = 1, math.min(HUB_STREAM_PARALLEL, totalPoints) do
		inFlight += 1
		task.spawn(worker)
	end
	while not finished and (inFlight > 0 or os.clock() - lastArrival < HUB_SETTLE_QUIET) do
		if inFlight == 0 then
			local settleAlpha = math.clamp((os.clock() - lastArrival) / HUB_SETTLE_QUIET, 0, 1)
			progress:SetHubStream(0.75 + settleAlpha * 0.25)
			syncProgress()
		end
		task.wait(0.05)
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	progress:SetHubStream(1)
	syncProgress()
end

task.spawn(function()
	-- Wait for the DataModel to finish its first replication.
	if not game:IsLoaded() then
		local loadedAt = os.clock()
		while not game:IsLoaded() and os.clock() - loadedAt < LOADED_GUARD do
			progress:SetGameLoaded(math.min(0.85, (os.clock() - loadedAt) / 4))
			syncProgress()
			task.wait(0.05)
		end
	end
	progress:SetGameLoaded(1)
	syncProgress()

	local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared", 10)

	-- Three phases at once: the critical hub stream, the preview warm-up and the critical preload.
	local streamDone = false
	task.spawn(function()
		streamHub(Shared and Shared:FindFirstChild("Config"))
		progress:SetHubStream(1)
		syncProgress()
		streamDone = true
	end)
	task.spawn(startWarmup)

	local utilFolder = Shared and Shared:WaitForChild("Util", 10)
	local manifestModule = utilFolder and utilFolder:WaitForChild("PreloadManifest", 10)
	if manifestModule and manifestModule:IsA("ModuleScript") then
		local ok, result = pcall(function()
			return require(manifestModule :: ModuleScript).Collect()
		end)
		if ok then
			backgroundTargets = result.Background
			preload(result.Critical, function(done: number, total: number)
				progress:SetPreload(done, total)
				syncProgress()
			end)
		else
			warn(`[LoadingScreen] manifest failed: {result}`)
		end
	end
	progress:SetPreload(1, 1)
	syncProgress()
	backgroundReady = true
	criticalDone = true

	while not streamDone and not finished do
		task.wait(0.05)
	end

	-- Give the player character / Waiting Room camera a brief moment to spawn behind the curtain.
	local charWaitStart = os.clock()
	while not finished and not player.Character and os.clock() - charWaitStart < CHARACTER_GUARD do
		task.wait(0.05)
	end
	progress:SetSpawnReady(0.35)
	syncProgress()

	-- Hold the loading screen while the server is full and wait until the character is placed on its plot.
	while isQueued() do
		task.wait(0.1)
	end

	local assignState = player:GetAttribute("PlotAssignState")
	local teleportDeadline = os.clock() + if assignState == "ASSIGNED" or assignState == "PENDING" then POST_ASSIGN_TELEPORT_GUARD else 4
	while not finished and player:GetAttribute("PlotTeleported") ~= true and os.clock() < teleportDeadline do
		if isQueued() then
			while isQueued() do
				task.wait(0.1)
			end
			teleportDeadline = os.clock() + POST_ASSIGN_TELEPORT_GUARD
		else
			task.wait(0.05)
		end
	end
	progress:SetSpawnReady(1)
	syncProgress()

	finish()
end)

-- Skip after SKIP_AFTER non-queued seconds; close by HARD_CAP non-queued seconds regardless.
local activeLoadElapsed = 0
local lastStep = os.clock()
while (not finished or isQueued()) and activeLoadElapsed < HARD_CAP do
	task.wait(0.05)
	local now = os.clock()
	if not isQueued() then
		activeLoadElapsed += now - lastStep
		if activeLoadElapsed >= SKIP_AFTER and not finished then
			view:ShowSkip(finish)
		end
	end
	lastStep = now
end

progress:Finish()
syncProgress()

for _, conn in queueConns do
	conn:Disconnect()
end

local remaining = MIN_VISIBLE - (os.clock() - startedAt)
if remaining > 0 then
	task.wait(remaining)
end

-- Let the smoothed progress bar reach 100% cleanly before sweeping the diagonal curtain.
local barFinishStart = os.clock()
while view:GetDisplayedProgress() < 0.995 and os.clock() - barFinishStart < BAR_FINISH_GUARD do
	task.wait()
end

-- Shrink PreviewWarmup before the diagonal curtain uncovers the 3D world so no warmup grid peeks through.
closing = true
if warmup then
	warmup.Shrink()
end

view:FadeOut(WIPE_TIME)
view:Destroy()
player:SetAttribute("ClientLoaded", true)

task.spawn(function()
	while not criticalDone or not warmupSettled do
		task.wait(0.25)
	end
	task.wait(WARMUP_LINGER)
	if warmup then
		warmup.Destroy()
	end
end)

-- The rest of the hub (other plots, the Commons ring, the causeway and tower plaza), a couple of
-- requests at a time so it does not compete with the first seconds of play.
task.spawn(function()
	while not criticalDone do
		task.wait(0.25)
	end
	local nextIndex = 1
	local function worker()
		while nextIndex <= #deferredStreamPoints do
			local point = deferredStreamPoints[nextIndex]
			nextIndex += 1
			pcall(player.RequestStreamAroundAsync, player, point, HUB_REQUEST_TIMEOUT)
		end
	end
	for _ = 1, 2 do
		task.spawn(worker)
	end
end)

if #failedIds > 0 then
	warn(`[LoadingScreen] {#failedIds} asset(s) failed to preload: {table.concat(failedIds, ", ", 1, math.min(#failedIds, 12))}`)
end

-- Background assets: no UI, no cap. Wait for the critical pass's targets to be known if skipped early.
task.spawn(function()
	local waited = 0
	while not backgroundReady and waited < 30 do
		task.wait(0.5)
		waited += 0.5
	end
	preload(backgroundTargets)
end)
