--!strict
local Players           = game:GetService("Players")
local DataStoreService  = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config           = require(script.Parent:WaitForChild("PowerConfig"))
local Utils            = require(script.Parent:WaitForChild("PowerUtils"))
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
		warn("[PowerDataStore] DataStores unavailable:", ord)
	end
end

local livePower:    { [number]: number } = {}
local lastSaveTime: { [number]: number } = {}
local playerConns:  { [number]: { RBXScriptConnection } } = {}
local pendingSaves = 0

local onPowerChangedCallback: ((userId: number, power: number) -> ())? = nil

function DataStoreModule.SetOnPowerChangedCallback(cb: (userId: number, power: number) -> ())
	onPowerChangedCallback = cb
end

local function keyOf(userId: number): string
	return "pwr_" .. userId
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
		warn("[PowerDataStore] Load failed attempt", attempt, result)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return false, 0
end

local function saveMaxRaw(userId: number, totalPower: number): boolean
	if userId <= 0 or not isFiniteNumber(totalPower) or totalPower <= 0 then
		return false
	end
	if not available or not MAIN or not ORDERED then
		return false
	end
	local mainStore = MAIN :: DataStore
	local orderedStore = ORDERED :: OrderedDataStore
	local intVal = math.floor(totalPower)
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
		warn("[PowerDataStore] Save failed attempt", attempt, err)
		task.wait(0.5 * attempt + math.random() * 0.25)
	end
	return false
end

function DataStoreModule.RecordPower(userId: number, power: number)
	if userId <= 0 or not isFiniteNumber(power) or power <= 0 then return end
	if not Players:GetPlayerByUserId(userId) then return end
	local best = math.max(livePower[userId] or 0, math.floor(power))
	if livePower[userId] ~= best then
		livePower[userId] = best
		if onPowerChangedCallback then
			onPowerChangedCallback(userId, best)
		end

		local last = lastSaveTime[userId] or 0
		if os.clock() - last >= 30 then
			lastSaveTime[userId] = os.clock()
			task.spawn(saveMaxRaw, userId, best)
		end
	end
end

function DataStoreModule.GetPower(userId: number): number
	return livePower[userId] or 0
end

function DataStoreModule.IsTracked(userId: number): boolean
	return livePower[userId] ~= nil
end

local function clearConnections(userId: number)
	local conns = playerConns[userId]
	if conns then
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
		playerConns[userId] = nil
	end
end

function DataStoreModule.OnPlayerAdded(player: Player)
	local userId = player.UserId
	if userId <= 0 then return end
	task.spawn(function()
		local ok, stored = loadRaw(userId)
		if player.Parent ~= Players then
			return
		end
		if ok and stored > (livePower[userId] or 0) then
			livePower[userId] = stored
		end

		clearConnections(userId)
		local conns: { RBXScriptConnection } = {}
		playerConns[userId] = conns

		local function bindPowerStat(pwrStat: Instance)
			if pwrStat:IsA("NumberValue") or pwrStat:IsA("IntValue") then
				if pwrStat.Value > 0 then
					DataStoreModule.RecordPower(userId, pwrStat.Value)
				end
				table.insert(conns, pwrStat:GetPropertyChangedSignal("Value"):Connect(function()
					if pwrStat.Value > 0 then
						DataStoreModule.RecordPower(userId, pwrStat.Value)
					end
				end))
			end
		end

		local function bindLeaderstats(ls: Instance)
			local existing = ls:FindFirstChild("Power")
			if existing then
				bindPowerStat(existing)
			end
			table.insert(conns, ls.ChildAdded:Connect(function(child)
				if child.Name == "Power" then
					bindPowerStat(child)
				end
			end))
		end

		local ls = player:FindFirstChild("leaderstats")
		if ls then
			bindLeaderstats(ls)
		else
			local conn: RBXScriptConnection? = nil
			conn = player.ChildAdded:Connect(function(child)
				if child.Name == "leaderstats" then
					if conn then
						conn:Disconnect()
						conn = nil
					end
					bindLeaderstats(child)
				end
			end)
			if conn then
				table.insert(conns, conn)
			end
		end
	end)
end

function DataStoreModule.OnPlayerRemoving(player: Player)
	local userId = player.UserId
	clearConnections(userId)
	local pwr = livePower[userId]
	livePower[userId] = nil
	lastSaveTime[userId] = nil
	if pwr and pwr > 0 then
		pendingSaves += 1
		task.spawn(function()
			saveMaxRaw(userId, pwr)
			pendingSaves -= 1
		end)
	end
end

function DataStoreModule.BindToCloseSaveAll()
	for _, player in ipairs(Players:GetPlayers()) do
		local userId = player.UserId
		local pwr = livePower[userId]
		livePower[userId] = nil
		if pwr and pwr > 0 then
			pendingSaves += 1
			task.spawn(function()
				saveMaxRaw(userId, pwr)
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
				local pwr = livePower[uid]
				-- Dirty check: an unchanged value would cost two UpdateAsync calls for nothing.
				if pwr and pwr > 0 and math.floor(pwr) ~= autosavedValue[uid] then
					autosavedValue[uid] = math.floor(pwr)
					task.delay((i - 1) * 0.15, function()
						saveMaxRaw(uid, pwr)
					end)
				end
			end
		end
	end)
end

function DataStoreModule.SetPowerManual(userId: number, power: number): (boolean, string)
	if not isFiniteNumber(userId) or userId < 1 or userId % 1 ~= 0 then
		return false, "Invalid userId"
	end
	if not isFiniteNumber(power) or power < 0 then
		return false, "Power cannot be negative"
	end
	if Players:GetPlayerByUserId(userId) then
		livePower[userId] = math.floor(power)
	end
	task.spawn(saveMaxRaw, userId, power)
	local player = Players:GetPlayerByUserId(userId)
	local name = if player then player.Name else ("User" .. tostring(userId))
	return true, string.format("Power for %s updated to %s", name, Utils.formatPower(power))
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
		warn("[PowerDataStore] Top fetch failed, keeping last good page:", page)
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
function DataStoreModule.GetSortedTop(count: number): { { UserId: number, Power: number } }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.UserId > 0 then
			local ls = p:FindFirstChild("leaderstats")
			local pwr = ls and ls:FindFirstChild("Power") :: NumberValue?
			if pwr and isFiniteNumber(pwr.Value) and pwr.Value > 0 then
				livePower[p.UserId] = math.max(livePower[p.UserId] or 0, math.floor(pwr.Value))
			end
		end
	end

	local merged = LeaderboardRules.MergeTop(storedTop, livePower, count)
	local result = table.create(#merged)
	for i, e in ipairs(merged) do
		result[i] = { UserId = e.UserId, Power = e.Value }
	end
	return result
end

-- Kept as a no-op for caller compatibility; online players sync live power via RecordPower on join.
function DataStoreModule.SyncHistoricalProfiles()
end

return DataStoreModule
