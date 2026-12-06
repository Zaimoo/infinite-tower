--!strict
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config          = require(script.Parent:WaitForChild("DonatedConfig"))
local DataStoreModule = require(script.Parent:WaitForChild("DonatedDataStore"))
local Renderer        = require(script.Parent:WaitForChild("DonatedBoardRenderer"))

local remotesFolder = ReplicatedStorage:FindFirstChild("DonatedRemotes")
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "DonatedRemotes"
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

local RE_RequestDonatedRefresh = getOrCreate("RemoteEvent", "RE_RequestDonatedRefresh") :: RemoteEvent
local RE_DonatedNotify         = getOrCreate("RemoteEvent", "RE_DonatedNotify") :: RemoteEvent

local function isAdmin(player: Player): boolean
	if Config.Admin.AdminUserIds[player.UserId] == true then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	return false
end

local refreshCooldown: { [number]: number } = {}

(_G :: any).DonatedLeaderboard = {
	AddDonated = DataStoreModule.AddDonated,
	SyncFromProfile = DataStoreModule.SyncFromProfile,
	QueueRender = Renderer.QueueRender,
}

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

RE_RequestDonatedRefresh.OnServerEvent:Connect(function(player: Player)
	if not isAdmin(player) then return end
	local last = refreshCooldown[player.UserId] or 0
	if os.clock() - last < Config.Admin.RefreshCooldown then
		RE_DonatedNotify:FireClient(player, "Please Wait", "Refresh is still on cooldown", false)
		return
	end
	refreshCooldown[player.UserId] = os.clock()
	Renderer.FullRender()
	RE_DonatedNotify:FireClient(player, "Leaderboard Updated", "Top Robux Donated refreshed", true)
end)
