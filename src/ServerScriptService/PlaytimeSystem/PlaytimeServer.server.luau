local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config          = require(script.Parent:WaitForChild("PlaytimeConfig"))
local DataStoreModule  = require(script.Parent:WaitForChild("PlaytimeDataStore"))
local Renderer         = require(script.Parent:WaitForChild("PlaytimeBoardRenderer"))

local remotesFolder = ReplicatedStorage:FindFirstChild("PlaytimeRemotes")
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "PlaytimeRemotes"
	remotesFolder.Parent = ReplicatedStorage
end

local function getOrCreate(className: string, name: string): Instance
	local existing = remotesFolder:FindFirstChild(name)
	if existing then return existing end
	local inst = Instance.new(className)
	inst.Name = name
	inst.Parent = remotesFolder
	return inst
end

local RF_IsAdmin          = getOrCreate("RemoteFunction", "RF_IsAdmin") :: RemoteFunction
local RF_GetOnlinePlayers = getOrCreate("RemoteFunction", "RF_GetOnlinePlayers") :: RemoteFunction
local RE_AddPlaytime      = getOrCreate("RemoteEvent", "RE_AddPlaytime") :: RemoteEvent
local RE_RequestRefresh   = getOrCreate("RemoteEvent", "RE_RequestRefresh") :: RemoteEvent
local RE_Notify           = getOrCreate("RemoteEvent", "RE_Notify") :: RemoteEvent

local function isAdmin(player: Player): boolean
	if Config.Admin.AdminUserIds[player.UserId] == true then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	return false
end

local function isFiniteNumber(v: any): boolean
	return typeof(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local refreshCooldown: { [number]: number } = {}

Players.PlayerAdded:Connect(DataStoreModule.OnPlayerAdded)
Players.PlayerRemoving:Connect(function(player: Player)
	refreshCooldown[player.UserId] = nil
	DataStoreModule.OnPlayerRemoving(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	DataStoreModule.OnPlayerAdded(player)
end

game:BindToClose(function()
	DataStoreModule.BindToCloseSaveAll()
end)

DataStoreModule.StartAutoSaveLoop()

Renderer.Start()

RF_IsAdmin.OnServerInvoke = function(player: Player): boolean
	return isAdmin(player)
end

RF_GetOnlinePlayers.OnServerInvoke = function(player: Player)
	if not isAdmin(player) then return {} end
	local list = {}
	for _, p in ipairs(Players:GetPlayers()) do
		table.insert(list, {
			UserId      = p.UserId,
			Name        = p.Name,
			DisplayName = p.DisplayName,
		})
	end
	table.sort(list, function(a, b) return a.Name < b.Name end)
	return list
end

RE_RequestRefresh.OnServerEvent:Connect(function(player: Player)
	if not isAdmin(player) then return end
	local last = refreshCooldown[player.UserId] or 0
	if os.clock() - last < Config.Admin.RefreshCooldown then
		RE_Notify:FireClient(player, "Please Wait", "Refresh is still on cooldown", false)
		return
	end
	refreshCooldown[player.UserId] = os.clock()
	Renderer.FullRender()
	RE_Notify:FireClient(player, "Leaderboard Updated", "Playtime leaderboard refreshed", true)
end)

RE_AddPlaytime.OnServerEvent:Connect(function(player: Player, targetUserId: any, hours: any, minutes: any)
	if not isAdmin(player) then
		RE_Notify:FireClient(player, "Access Denied", "You do not have permission for this action", false)
		return
	end
	if not isFiniteNumber(targetUserId) or not isFiniteNumber(hours) or not isFiniteNumber(minutes) then
		return
	end
	if targetUserId < 1 or targetUserId % 1 ~= 0 then
		return
	end
	local safeHours   = math.clamp(math.floor(hours), 0, 100000)
	local safeMinutes = math.clamp(math.floor(minutes), 0, 100000)
	local addSeconds  = (safeHours * 3600) + (safeMinutes * 60)
	if addSeconds <= 0 then
		return
	end

	local ok, message = DataStoreModule.AddPlaytimeManual(targetUserId, addSeconds)
	RE_Notify:FireClient(player, if ok then "Success" else "Failed", message, ok)

	if ok then
		Renderer.FullRender()
	end
end)
