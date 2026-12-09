--!strict
local Players           = game:GetService("Players")
local DataStoreService  = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config           = require(script.Parent:WaitForChild("DonatedConfig"))
local Utils            = require(script.Parent:WaitForChild("DonatedUtils"))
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
		warn("[DonatedDataStore] DataStores unavailable:", ord)
	end
end

local liveDonated:  { [number]: number } = {}
local lastSaveTime: { [number]: number } = {}
local pendingSaves = 0

local onChangedCallback: ((userId: number, amount: number) -> ())? = nil

function DataStoreModule.SetOnChangedCallback(cb: (userId: number, amount: number) -> ())
	onChangedCallback = cb
end

local function keyOf(userId: number): string
	return "don_" .. userId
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
		warn("[DonatedDataStore] Load failed attempt", attempt, result)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return false, 0
end

local function saveMaxRaw(userId: number, totalDonated: number): boolean
	if userId <= 0 or not isFiniteNumber(totalDonated) or totalDonated <= 0 then
		return false
	end
	if not available or not MAIN or not ORDERED then
		return false
	end
	local mainStore = MAIN :: DataStore
	local orderedStore = ORDERED :: OrderedDataStore
	local intVal = math.floor(totalDonated)
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			mainStore:UpdateAsync(keyOf(userId), function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				if intVal <= base then
					return nil
				end
				return intVal, { userId }
			end)
			orderedStore:UpdateAsync("u" .. userId, function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				if intVal <= base then
					return nil
				end
				return intVal
			end)
		end)
		if ok then
			lastSaveTime[userId] = os.clock()
			return true
		end
		if tostring(err):find("Studio access to APIs is not allowed") then
			available = false
			return false
		end
		warn("[DonatedDataStore] Save failed attempt", attempt, err)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return false
end

local function incrementRaw(userId: number, deltaAmount: number)
	if userId <= 0 or not isFiniteNumber(deltaAmount) or deltaAmount <= 0 then
		return
	end
	if not available or not MAIN or not ORDERED then
		return
	end
	local mainStore = MAIN :: DataStore
	local orderedStore = ORDERED :: OrderedDataStore
	local intDelta = math.floor(deltaAmount)
	local updatedTotal: number? = nil
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			mainStore:UpdateAsync(keyOf(userId), function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				updatedTotal = base + intDelta
				return updatedTotal, { userId }
			end)
			orderedStore:UpdateAsync("u" .. userId, function(old: any)
				local base = if isFiniteNumber(old) then old else 0
				return math.max(base + intDelta, updatedTotal or 0)
			end)
		end)
		if ok then
			lastSaveTime[userId] = os.clock()
			if updatedTotal and Players:GetPlayerByUserId(userId) then
				liveDonated[userId] = math.max(liveDonated[userId] or 0, updatedTotal)
				if onChangedCallback then
					onChangedCallback(userId, liveDonated[userId])
				end
			end
			return
		end
		if tostring(err):find("Studio access to APIs is not allowed") then
			available = false
			return
		end
		warn("[DonatedDataStore] Increment failed attempt", attempt, err)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
end

function DataStoreModule.RecordTotal(userId: number, totalAmount: number)
	if userId <= 0 or not isFiniteNumber(totalAmount) or totalAmount <= 0 then return end
	if not Players:GetPlayerByUserId(userId) then return end
	local best = math.max(liveDonated[userId] or 0, math.floor(totalAmount))
	if liveDonated[userId] ~= best then
		liveDonated[userId] = best
		if onChangedCallback then
			onChangedCallback(userId, best)
		end
		local last = lastSaveTime[userId] or 0
		if os.clock() - last >= 15 then
			lastSaveTime[userId] = os.clock()
			task.spawn(saveMaxRaw, userId, best)
		end
	end
end

function DataStoreModule.AddDonated(userId: number, deltaAmount: number)
	if userId <= 0 or not isFiniteNumber(deltaAmount) or deltaAmount <= 0 then return end
	local intDelta = math.floor(deltaAmount)
	if Players:GetPlayerByUserId(userId) then
		local nextTotal = (liveDonated[userId] or 0) + intDelta
		liveDonated[userId] = nextTotal
		if onChangedCallback then
			onChangedCallback(userId, nextTotal)
		end
	end
	-- Atomic UpdateAsync increment so purchases occurring before OnPlayerAdded finishes never wipe history.
	task.spawn(incrementRaw, userId, intDelta)
end

function DataStoreModule.SyncFromProfile(userId: number, profileTotal: number)
	if userId <= 0 or not isFiniteNumber(profileTotal) or profileTotal <= 0 then return end
	DataStoreModule.RecordTotal(userId, profileTotal)
end

function DataStoreModule.GetDonated(userId: number): number
	return liveDonated[userId] or 0
end

function DataStoreModule.IsTracked(userId: number): boolean
	return liveDonated[userId] ~= nil
end

function DataStoreModule.OnPlayerAdded(player: Player)
	local userId = player.UserId
	if userId <= 0 then return end
	task.spawn(function()
		local ok, stored = loadRaw(userId)
		if player.Parent ~= Players then
			return
		end
		local profileTotal = 0
		local dm = (_G :: any).DataManager
		if dm and dm.GetProfile then
			local prof = dm.GetProfile(player)
			if prof and isFiniteNumber(prof.TotalRobuxDonated) then
				profileTotal = prof.TotalRobuxDonated
			end
		end
		local best = math.max(if ok then stored else 0, profileTotal, liveDonated[userId] or 0)
		if best > 0 then
			DataStoreModule.RecordTotal(userId, best)
		end
	end)
end

function DataStoreModule.OnPlayerRemoving(player: Player)
	local userId = player.UserId
	local amount = liveDonated[userId]
	liveDonated[userId] = nil
	lastSaveTime[userId] = nil
	if amount and amount > 0 then
		pendingSaves += 1
		task.spawn(function()
			saveMaxRaw(userId, amount)
			pendingSaves -= 1
		end)
	end
end

function DataStoreModule.BindToCloseSaveAll()
	for _, player in ipairs(Players:GetPlayers()) do
		local userId = player.UserId
		local amount = liveDonated[userId]
		liveDonated[userId] = nil
		if amount and amount > 0 then
			pendingSaves += 1
			task.spawn(function()
				saveMaxRaw(userId, amount)
				pendingSaves -= 1
			end)
		end
	end
	local waited = 0
	while pendingSaves > 0 and waited < 25 do
		task.wait(0.25)
		waited += 0.25
	end
end

local autosavedValue: { [number]: number } = {}
Players.PlayerRemoving:Connect(function(player: Player)
	autosavedValue[player.UserId] = nil
end)

function DataStoreModule.StartAutoSaveLoop()
	task.spawn(function()
		-- Random phase so the three leaderboard stores do not all write on the same tick.
		task.wait(math.random() * Config.SAVE_INTERVAL)
		while true do
			task.wait(Config.SAVE_INTERVAL)
			local players = Players:GetPlayers()
			for i, player in ipairs(players) do
				local uid = player.UserId
				local amount = liveDonated[uid]
				-- Dirty check: an unchanged value would cost two UpdateAsync calls for nothing.
				if amount and amount > 0 and math.floor(amount) ~= autosavedValue[uid] then
					autosavedValue[uid] = math.floor(amount)
					task.delay((i - 1) * 0.15, function()
						saveMaxRaw(uid, amount)
					end)
				end
			end
		end
	end)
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
		warn("[DonatedDataStore] Top fetch failed, keeping last good page:", page)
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
function DataStoreModule.GetSortedTop(count: number): { { UserId: number, Donated: number } }
	local merged = LeaderboardRules.MergeTop(storedTop, liveDonated, count)
	local result = table.create(#merged)
	for i, e in ipairs(merged) do
		result[i] = { UserId = e.UserId, Donated = e.Value }
	end
	return result
end

return DataStoreModule
