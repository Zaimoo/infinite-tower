--!strict
-- ReplicatedStorage/Shared/Util/FortressTree.luau
-- Pure rules for the Fortress Development Tree (Phase 4 §5). The server is the only writer of
-- profile.FortressTree; the client uses the same checks to draw owned, buyable and locked nodes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.FortressTreeConfig)
local FrontierIncome = require(ReplicatedStorage.Shared.Util.FrontierIncome)

export type Tree = {
	Nodes: { [string]: boolean },
	RollLuckRank: number?,
}
export type Perks = {
	OfflineMinutes: number,
	GuardPostRate: number,
	MarketWorkers: number,
	MarketBonus: number,
	TrainingWorkers: number,
	TrainingBonus: number,
	BlessingWorkers: number,
	BlessingLuck: number,
	RollLuck: number,
}

local FortressTree = {}

local function roundSignificant(value: number): number
	if value < 1000 then
		return math.round(value)
	end
	local step = 10 ^ (math.floor(math.log10(value)) - 2)
	return math.round(value / step) * step
end

function FortressTree.DefaultTree(): Tree
	local owned = {}
	for _, node in Config.Nodes do
		if node.Default then
			owned[node.Id] = true
		end
	end
	return { Nodes = owned, RollLuckRank = 0 }
end

function FortressTree.Owns(tree: Tree?, nodeId: string): boolean
	return tree ~= nil and type(tree.Nodes) == "table" and tree.Nodes[nodeId] == true
end

function FortressTree.RollLuckRank(tree: Tree?): number
	local rank = tree and tree.RollLuckRank
	if type(rank) == "number" and rank == rank and rank > 0 and rank < math.huge then
		return math.floor(rank)
	end
	return 0
end

-- A node's price before repeat ranks: its fixed Gold, or for an income-priced node `IncomeMinutes` of frontier Gold
-- income at its gate floor (never below the fixed Gold), times FrontierIncome.PatrolGoldRatio at the gate floor, so
-- it costs the same minutes of play as before kill rewards tripled (GDD §4.3). Income and the ratio are measured on
-- the base relic payout table, so the price is the same whether GemReanchor is on or off, and the same on client
-- and server.
function FortressTree.BaseCost(node: any): number
	local price = node.Gold
	local minutes = node.IncomeMinutes
	if type(minutes) == "number" and minutes > 0 then
		price = math.max(price, minutes * FrontierIncome.GoldPerMinute(node.FloorGate, true))
	end
	if price <= 0 then return 0 end
	return roundSignificant(price * FrontierIncome.PatrolGoldRatio(node.FloorGate))
end

-- Dynamic Gold cost of `nodeId` (scales exponentially for REPEATABLE nodes like Eternal Stoking).
function FortressTree.NodeCost(tree: Tree?, nodeId: string): number
	local node = Config.ById[nodeId]
	if not node then
		return 0
	end
	local base = FortressTree.BaseCost(node)
	if node.Kind == "REPEATABLE" then
		local rank = FortressTree.RollLuckRank(tree)
		local growth = node.Growth or 1.22
		return roundSignificant(base * (growth ^ rank))
	end
	return base
end

-- Level = consecutive LEVEL nodes owned from level 1, so a hole in a bad save can't skip levels.
function FortressTree.FacilityLevel(tree: Tree?, facility: string): number
	local levels: { [number]: string } = {}
	for _, node in Config.Nodes do
		if node.Kind == "LEVEL" and node.Facility == facility and node.Level then
			levels[node.Level] = node.Id
		end
	end
	local level = 0
	while levels[level + 1] and FortressTree.Owns(tree, levels[level + 1]) do
		level += 1
	end
	return level
end

-- Open squad slots: the base slot plus one per Command level owned.
function FortressTree.SquadSlots(tree: Tree?): number
	return math.min(Config.MaxSquadSlots, Config.BaseSquadSlots + FortressTree.FacilityLevel(tree, "Squad"))
end

-- Active Open Forge pedestals: 1 starter pedestal plus one per ForgePedestals level owned (up to 6 max).
function FortressTree.ForgePedestals(tree: Tree?): number
	return math.min(
		Config.MaxForgePedestals,
		Config.BaseForgePedestals + FortressTree.FacilityLevel(tree, "ForgePedestals")
	)
end

-- Relic Satchel capacity from the tree: 1 starter relic plus one per Satchel level owned (up to 6 max).
function FortressTree.RelicSatchel(tree: Tree?): number
	return math.clamp(
		Config.BaseRelicSatchel + FortressTree.FacilityLevel(tree, Config.SatchelFacility),
		Config.BaseRelicSatchel,
		Config.MaxRelicSatchel
	)
end

function FortressTree.PerkBonuses(tree: Tree?): Perks
	local perks: Perks = {
		OfflineMinutes = 0,
		GuardPostRate = 0,
		MarketWorkers = 0,
		MarketBonus = 0,
		TrainingWorkers = 0,
		TrainingBonus = 0,
		BlessingWorkers = 0,
		BlessingLuck = 0,
		RollLuck = 0,
	}
	for _, node in Config.Nodes do
		local perk = node.Perk
		if perk and FortressTree.Owns(tree, node.Id) then
			(perks :: any)[perk.Key] += perk.Value
		end
	end
	return perks
end

-- The perks of a fully built tree: the most each perk can ever add (e.g. the facility worker slot ceiling).
function FortressTree.MaxPerkBonuses(): Perks
	local all: { [string]: boolean } = {}
	for _, node in Config.Nodes do
		all[node.Id] = true
	end
	return FortressTree.PerkBonuses({ Nodes = all })
end

-- Total uncapped Forge Roll Luck (0.05 = +5%), summing rl_1..rl_4 and endless Eternal Stoking ranks.
function FortressTree.RollLuck(tree: Tree?): number
	local perks = FortressTree.PerkBonuses(tree)
	local endless = Config.ById[Config.EndlessLuckNodeId]
	local step = if endless and endless.LuckStep then endless.LuckStep else 0.05
	return perks.RollLuck + FortressTree.RollLuckRank(tree) * step
end

-- Why a node's onboarding system is still closed, keyed by the node's System.
local SYSTEM_HINTS: { [string]: string } = {
	FortressTree = "Upgrades unlock after you upgrade a weapon at the Forge.",
	Squad = "Summon your first hero to unlock squad slots.",
	Forge = "Clear Floor 1 of the Tower to unlock the Forge.",
}

-- `gold`, `highestClearedFloor` and `unlocks` (profile.Unlocks) come from the profile. Each node
-- needs its own onboarding system: "FortressTree" unless the node names another (squad slots / forge).
function FortressTree.CanUnlock(tree: Tree?, nodeId: any, gold: number, highestClearedFloor: number, unlocks: { [string]: boolean }?): (boolean, string?)
	if type(nodeId) ~= "string" then
		return false, "Unknown node."
	end
	local node = Config.ById[nodeId]
	if not node then
		return false, "Unknown node."
	end
	local system = node.System or "FortressTree"
	if not (unlocks and unlocks[system]) then
		return false, SYSTEM_HINTS[system] or "This part of the tree is still locked."
	end
	if node.Kind ~= "REPEATABLE" and FortressTree.Owns(tree, nodeId) then
		return false, node.Name .. " is already built."
	end
	for _, required in node.Requires do
		if not FortressTree.Owns(tree, required) then
			local previous = Config.ById[required]
			return false, "Requires " .. (if previous then previous.Name else required) .. " first."
		end
	end
	if highestClearedFloor < node.FloorGate then
		return false, string.format("Clear Floor %d of the Tower first.", node.FloorGate)
	end
	local cost = FortressTree.NodeCost(tree, node.Id)
	if gold < cost then
		return false, string.format("Need %d Gold for %s.", cost, node.Name)
	end
	return true, nil
end

-- Save migration: grant the LEVEL nodes matching facility levels the player already bought, and
-- enough Command nodes to keep every squad slot a saved hero occupies. Perks are never granted.
-- The Guard Post always keeps its default level 1 node.
function FortressTree.NodesFromFacilityLevels(facilities: any, highestSquadSlot: number?): Tree
	local tree = FortressTree.DefaultTree()
	for _, node in Config.Nodes do
		if node.Kind == "LEVEL" and node.Facility and node.Level then
			local data = type(facilities) == "table" and facilities[node.Facility]
			local saved = if node.Facility == "Squad" then (highestSquadSlot or 0) - Config.BaseSquadSlots
				elseif type(data) == "table" and type(data.Level) == "number" then data.Level
				else 0
			if node.Level <= saved then
				tree.Nodes[node.Id] = true
			end
		end
	end
	return tree
end

return table.freeze(FortressTree)
