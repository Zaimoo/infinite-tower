--!strict
-- ServerScriptService/Core/FortressTreeService.luau
-- Server owner of profile.FortressTree (Phase 4 §5.5). The only writer of the support facilities'
-- Facilities[name].Level, which every facility formula still reads.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.FortressTreeConfig)
local FortressTree = require(ReplicatedStorage.Shared.Util.FortressTree)
local InventoryCapacity = require(ReplicatedStorage.Shared.Util.InventoryCapacity)

export type Dependencies = {
	GetProfile: (Player) -> any,
	SendToast: (Player, string, string?) -> (),
	SyncProfile: (Player) -> (),
	IsUnlocked: (Player, string) -> boolean,
	Report: (Player, string, (string | number)?) -> (),
	UnlockRemote: RemoteFunction,
}

local FortressTreeService = {}
local deps: Dependencies? = nil
local recentRequests: { [Player]: { number } } = {}

local MAX_REQUESTS_PER_SECOND = 4

local function allowRequest(player: Player): boolean
	local now = os.clock()
	local list = recentRequests[player] or {}
	local kept = {}
	for _, t in list do
		if now - t < 1 then table.insert(kept, t) end
	end
	if #kept >= MAX_REQUESTS_PER_SECOND then
		recentRequests[player] = kept
		return false
	end
	table.insert(kept, now)
	recentRequests[player] = kept
	return true
end

function FortressTreeService.EnsureState(profile: any)
	if type(profile.FortressTree) ~= "table" or type(profile.FortressTree.Nodes) ~= "table" then
		profile.FortressTree = FortressTree.DefaultTree()
	end
	profile.FortressTree.RollLuckRank = FortressTree.RollLuckRank(profile.FortressTree)
	-- Default nodes (root, Frontier Camp) are always owned, even on older saves.
	for _, node in Config.Nodes do
		if node.Default then
			profile.FortressTree.Nodes[node.Id] = true
		end
	end
end

-- Recomputes every gated facility's level from the owned nodes.
function FortressTreeService.ApplyLevels(profile: any)
	FortressTreeService.EnsureState(profile)
	for _, facility in Config.GatedFacilities do
		local data = profile.Facilities and profile.Facilities[facility]
		if data then
			data.Level = FortressTree.FacilityLevel(profile.FortressTree, facility)
		end
	end
end

function FortressTreeService.Unlock(player: Player, nodeId: any): (boolean, string)
	local d = deps
	local profile = d and d.GetProfile(player)
	if not d or not profile then
		return false, "Profile not loaded"
	end
	FortressTreeService.EnsureState(profile)
	local ok, reason = FortressTree.CanUnlock(profile.FortressTree, nodeId, profile.Currencies.Gold or 0,
		profile.HighestClearedFloor or 0, profile.Unlocks)
	if not ok then
		return false, reason or "Cannot unlock that node."
	end
	local node = Config.ById[nodeId :: string]
	local cost = FortressTree.NodeCost(profile.FortressTree, node.Id)
	profile.Currencies.Gold -= cost
	if node.Kind == "REPEATABLE" then
		profile.FortressTree.RollLuckRank = FortressTree.RollLuckRank(profile.FortressTree) + 1
	else
		profile.FortressTree.Nodes[node.Id] = true
	end
	FortressTreeService.ApplyLevels(profile)

	if node.Facility == "ForgePedestals" and (_G :: any).ForgeRollService and (_G :: any).ForgeRollService.OnPedestalUnlocked then
		(_G :: any).ForgeRollService.OnPedestalUnlocked(player)
	end
	if node.Facility == Config.SatchelFacility and (_G :: any).RelicService and (_G :: any).RelicService.RefreshSatchelVisuals then
		(_G :: any).RelicService.RefreshSatchelVisuals(player)
	end

	local message = if node.Facility == "Squad"
		then string.format("%s|Squad slot %d open", node.Name, FortressTree.SquadSlots(profile.FortressTree))
		elseif node.Facility == "ForgePedestals"
		then string.format("%s|Forge Pedestal %d unlocked", node.Name, FortressTree.ForgePedestals(profile.FortressTree))
		elseif node.Facility == "ForgeLuck"
		then string.format("%s|+%d%% Forge Roll Luck", node.Name, math.round(FortressTree.RollLuck(profile.FortressTree) * 100))
		elseif node.Facility == Config.StorageFacility
		then string.format("%s|Holds %d heroes · %d artifacts", node.Name,
			InventoryCapacity.HeroCap(profile.FortressTree), InventoryCapacity.ArtifactCap(profile.FortressTree))
		elseif node.Facility == Config.SatchelFacility
		then string.format("%s|Carry %d relics", node.Name, FortressTree.RelicSatchel(profile.FortressTree))
		elseif node.Kind == "LEVEL" and node.Level == 1
		then string.format("Unlocked|%s", node.Name)
		elseif node.Kind == "LEVEL" then string.format("Built|%s", node.Name)
		else string.format("Perk unlocked|%s", node.Name)
	d.SendToast(player, message, "SUCCESS")
	d.SyncProfile(player)
	d.Report(player, "TreeNodeUnlocked", node.Facility)
	return true, message
end

function FortressTreeService.Init(dependencies: Dependencies)
	deps = dependencies
	dependencies.UnlockRemote.OnServerInvoke = function(player: Player, nodeId: any)
		if not allowRequest(player) then
			return false, "Too many requests. Please wait a moment."
		end
		return FortressTreeService.Unlock(player, nodeId)
	end
end

function FortressTreeService.Forget(player: Player)
	recentRequests[player] = nil
end

return FortressTreeService
