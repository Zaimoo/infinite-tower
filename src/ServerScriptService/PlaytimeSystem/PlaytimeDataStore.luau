--!strict
local Players           = game:GetService("Players")
local DataStoreService  = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config           = require(script.Parent:WaitForChild("PlaytimeConfig"))
local Utils            = require(script.Parent:WaitForChild("PlaytimeUtils"))
local LeaderboardRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("LeaderboardRules"))

local DataStoreModule = {}

local ORDERED: OrderedDataStore? = nil
local MAIN: DataStore? = nil
local available = false
do
	local ok, ord, main = pcall(function()
		return DataStoreService:GetOrderedDataStore(Config.DS_ORDERED_NAME, Config.DS_SCOPE),
			DataStoreService:GetDataStore(Config.DS_MAIN_NAME, Config.DS_SCOPE)
	end)
	if ok then
		ORDERED = ord
		MAIN = main
		available = true
	else
		warn("[PlaytimeDataStore] DataStores unavailable:", ord)
	end
end

local sessionStart: { [number]: number } = {}
local totalCache:   { [number]: number } = {}
local loadedUsers:  { [number]: boolean } = {}
local pendingSaves = 0

local function keyOf(userId: number): string
	return "pt_" .. userId
end

local function isFiniteNumber(v: any): boolean
	return typeof(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function loadRaw(userId: number): (boolean, number)
	if userId <= 0 or not available or not MAIN then
		return false, 0
	end
	local mainStore = MAIN :: DataStore
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return mainStore:GetAsync(keyOf(userId))
		end)
		if ok then
			local num = if isFiniteNumber(result) and result > 0 then result else 0
			return true, num
		end
		if tostring(result):find("Studio access to APIs is not allowed") then
			available = false
			return false, 0
		end
		warn("[PlaytimeDataStore] Load failed attempt", attempt, result)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return false, 0
end

-- Monotonic UpdateAsync write (never overwrites a larger total) with GDPR userId linkage.
local function saveMaxRaw(userId: number, totalSeconds: number): boolean
	if userId <= 0 or not isFiniteNumber(totalSeconds) or totalSeconds <= 0 then
		return false
	end
	if not available or not MAIN or not ORDERED then
		return false
	end
	local mainStore = MAIN :: DataStore
	local orderedStore = ORDERED :: OrderedDataStore
	local intSec = math.floor(totalSeconds)
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			mainStore:UpdateAsync(keyOf(userId), function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				if intSec <= base then
					return nil
				end
				return intSec, { userId }
			end)
			orderedStore:UpdateAsync("u" .. userId, function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				if intSec <= base then
					return nil
				end
				return intSec
			end)
		end)
		if ok then
			return true
		end
		if tostring(err):find("Studio access to APIs is not allowed") then
			available = false
			return false
		end
		warn("[PlaytimeDataStore] Save failed attempt", attempt, err)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return false
end

local function addRaw(userId: number, addSeconds: number): number?
	if userId <= 0 or not isFiniteNumber(addSeconds) or addSeconds <= 0 then
		return nil
	end
	if not available or not MAIN or not ORDERED then
		return nil
	end
	local mainStore = MAIN :: DataStore
	local orderedStore = ORDERED :: OrderedDataStore
	local intAdd = math.floor(addSeconds)
	local newTotal: number? = nil
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			mainStore:UpdateAsync(keyOf(userId), function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				newTotal = base + intAdd
				return newTotal, { userId }
			end)
			orderedStore:UpdateAsync("u" .. userId, function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				return math.max(base + intAdd, newTotal or 0)
			end)
		end)
		if ok then
			return newTotal
		end
		if tostring(err):find("Studio access to APIs is not allowed") then
			available = false
			return nil
		end
		warn("[PlaytimeDataStore] AddRaw failed attempt", attempt, err)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return nil
end

local function sessionSeconds(userId: number): number
	local start = sessionStart[userId]
	if not start then return 0 end
	return math.max(0, os.clock() - start)
end

function DataStoreModule.GetTotalSeconds(userId: number): number
	return (totalCache[userId] or 0) + sessionSeconds(userId)
end

function DataStoreModule.IsTracked(userId: number): boolean
	return sessionStart[userId] ~= nil
end

function DataStoreModule.OnPlayerAdded(player: Player)
	local userId = player.UserId
	if userId <= 0 then return end
	task.spawn(function()
		local ok, stored = loadRaw(userId)
		if player.Parent ~= Players then
			return
		end
		if ok then
			loadedUsers[userId] = true
			totalCache[userId] = stored
			sessionStart[userId] = os.clock()
		else
			-- Never mark loaded on failed DataStore read so autosave/leave cannot overwrite with 0.
			loadedUsers[userId] = nil
			totalCache[userId] = 0
			sessionStart[userId] = os.clock()
		end
	end)
end

function DataStoreModule.OnPlayerRemoving(player: Player)
	local userId = player.UserId
	if userId <= 0 then return end
	local canSave = loadedUsers[userId] == true and sessionStart[userId] ~= nil
	local total = DataStoreModule.GetTotalSeconds(userId)
	loadedUsers[userId] = nil
	sessionStart[userId] = nil
	totalCache[userId] = nil
	if canSave and total > 0 then
		pendingSaves += 1
		task.spawn(function()
			saveMaxRaw(userId, total)
			pendingSaves -= 1
		end)
	end
end

function DataStoreModule.BindToCloseSaveAll()
	for _, player in ipairs(Players:GetPlayers()) do
		local userId = player.UserId
		if userId > 0 and loadedUsers[userId] == true and sessionStart[userId] ~= nil then
			local total = DataStoreModule.GetTotalSeconds(userId)
			loadedUsers[userId] = nil
			if total > 0 then
				pendingSaves += 1
				task.spawn(function()
					saveMaxRaw(userId, total)
					pendingSaves -= 1
				end)
			end
		end
	end
	local waited = 0
	while pendingSaves > 0 and waited < 25 do
		task.wait(0.25)
		waited += 0.25
	end
end

function DataStoreModule.StartAutoSaveLoop()
	task.spawn(function()
		-- Random phase so the three leaderboard stores do not all write on the same tick.
		task.wait(math.random() * Config.SAVE_INTERVAL)
		while true do
			task.wait(Config.SAVE_INTERVAL)
			local players = Players:GetPlayers()
			for i, player in ipairs(players) do
				local userId = player.UserId
				if loadedUsers[userId] == true and sessionStart[userId] ~= nil then
					local total = DataStoreModule.GetTotalSeconds(userId)
					totalCache[userId] = total
					sessionStart[userId] = os.clock()
					task.delay((i - 1) * 0.15, function()
						saveMaxRaw(userId, total)
					end)
				end
			end
		end
	end)
end

function DataStoreModule.AddPlaytimeManual(userId: number, addSeconds: number): (boolean, string)
	if not isFiniteNumber(userId) or userId < 1 or userId % 1 ~= 0 then
		return false, "Invalid userId"
	end
	if not isFiniteNumber(addSeconds) or addSeconds <= 0 then
		return false, "Duration must be greater than 0"
	end

	local player = Players:GetPlayerByUserId(userId)
	if player and loadedUsers[userId] == true and sessionStart[userId] ~= nil then
		totalCache[userId] = (totalCache[userId] or 0) + math.floor(addSeconds)
		local flushTotal = DataStoreModule.GetTotalSeconds(userId)
		task.spawn(function()
			saveMaxRaw(userId, flushTotal)
		end)
		return true, string.format("+%s added to %s (online)", Utils.formatHM(addSeconds), player.Name)
	end

	local newTotal = addRaw(userId, addSeconds)
	if newTotal == nil then
		return false, "Failed to save to DataStore, please try again"
	end
	return true, string.format("+%s added (offline), total: %s", Utils.formatHM(addSeconds), Utils.formatHM(newTotal))
end

-- Last good top page from the OrderedDataStore (userId -> stored value). Only FetchTop touches the
-- store, once per LeaderboardRules.REFRESH_INTERVAL; a failed read keeps this page.
local storedTop: { [number]: number } = {}

function DataStoreModule.FetchTop(count: number): boolean
	if not available or not ORDERED then
		return false
	end
	local orderedStore = ORDERED :: OrderedDataStore
	local ok, page = pcall(function()
		return orderedStore:GetSortedAsync(false, count):GetCurrentPage()
	end)
	if not ok or typeof(page) ~= "table" then
		if tostring(page):find("Studio access to APIs is not allowed") then
			available = false
		end
		warn("[PlaytimeDataStore] Top fetch failed, keeping last good page:", page)
		return false
	end
	local fresh: { [number]: number } = {}
	for _, e in ipairs(page) do
		local uid = Utils.parseUserId(e.key)
		if uid and uid > 0 and isFiniteNumber(e.value) and e.value > 0 then
			fresh[uid] = math.max(fresh[uid] or 0, e.value)
		end
	end
	storedTop = fresh
	return true
end

-- Board rows: the last fetched page merged with live in-server values. Never touches the store.
function DataStoreModule.GetSortedTop(count: number): { { UserId: number, Seconds: number } }
	local live: { [number]: number } = {}
	for userId, _ in pairs(sessionStart) do
		if loadedUsers[userId] then
			live[userId] = DataStoreModule.GetTotalSeconds(userId)
		end
	end
	local merged = LeaderboardRules.MergeTop(storedTop, live, count)
	local result = table.create(#merged)
	for i, e in ipairs(merged) do
		result[i] = { UserId = e.UserId, Seconds = e.Value }
	end
	return result
end

return DataStoreModule
