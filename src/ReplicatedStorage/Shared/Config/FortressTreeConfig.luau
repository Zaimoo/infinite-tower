--!strict
-- ReplicatedStorage/Shared/Config/FortressTreeConfig.luau
-- Fortress Development Tree (docs/rework-plan/PHASE_4_ONBOARDING_AND_PROGRESSION.md §5).
-- The only way to unlock and level the support facilities. A facility's level is the number of
-- LEVEL nodes owned in its branch; PERK nodes hang off level 3 and level 5.

export type NodeKind = "ROOT" | "LEVEL" | "PERK" | "REPEATABLE"
export type PerkKey =
	"OfflineMinutes"
	| "GuardPostRate"
	| "MarketWorkers"
	| "MarketBonus"
	| "TrainingWorkers"
	| "TrainingBonus"
	| "BlessingWorkers"
	| "BlessingLuck"
	| "RollLuck"

export type Node = {
	Id: string,
	Branch: string,
	Facility: string?,
	Kind: NodeKind,
	Level: number?, -- LEVEL nodes only
	Name: string,
	Description: string,
	Gold: number, -- the fixed price; for an income-priced node, the least it ever costs
	IncomeMinutes: number?, -- priced as this many minutes of frontier Gold income at FloorGate (FortressTree.BaseCost)
	Growth: number?, -- REPEATABLE cost multiplier per rank
	LuckStep: number?, -- REPEATABLE roll luck added per rank
	FloorGate: number, -- HighestClearedFloor required
	Requires: { string },
	Perk: { Key: PerkKey, Value: number }?,
	Default: boolean?, -- owned by every profile from the start
	System: string?, -- onboarding unlock this node needs; defaults to "FortressTree"
}

export type Branch = { Id: string, Title: string, Facility: string, Color: Color3 }

local FortressTreeConfig = {}

FortressTreeConfig.RootId = "root"

FortressTreeConfig.Branches = table.freeze({
	{ Id = "Outskirts", Title = "OUTSKIRTS", Facility = "GuardPost", Color = Color3.fromRGB(130, 205, 95) },
	{ Id = "Commerce", Title = "COMMERCE", Facility = "Market", Color = Color3.fromRGB(245, 195, 75) },
	{ Id = "Martial", Title = "MARTIAL", Facility = "TrainingGrounds", Color = Color3.fromRGB(235, 80, 80) },
	{ Id = "Divine", Title = "DIVINE", Facility = "GodsBlessing", Color = Color3.fromRGB(255, 226, 150) },
	{ Id = "Command", Title = "COMMAND", Facility = "Squad", Color = Color3.fromRGB(56, 189, 248) },
	{ Id = "Storage", Title = "STORAGE", Facility = "Storage", Color = Color3.fromRGB(196, 140, 84) },
	{ Id = "ForgePedestals", Title = "PEDESTALS", Facility = "ForgePedestals", Color = Color3.fromRGB(249, 115, 22) },
	{ Id = "ForgeLuck", Title = "FORGE LUCK", Facility = "ForgeLuck", Color = Color3.fromRGB(251, 191, 36) },
	{ Id = "Satchel", Title = "SATCHEL", Facility = "Satchel", Color = Color3.fromRGB(45, 212, 191) },
} :: { Branch })

local nodes: { Node } = {
	{ Id = "root", Branch = "Root", Kind = "ROOT", Name = "Citadel Charter", Description = "The founding charter of your fortress.", Gold = 0, FloorGate = 0, Requires = {}, Default = true },
}

local function level(prefix: string, branch: string, facility: string, lv: number, name: string, gold: number, gate: number, description: string, system: string?)
	table.insert(nodes, {
		Id = prefix .. "_" .. lv,
		Branch = branch,
		Facility = facility,
		Kind = "LEVEL",
		Level = lv,
		Name = name,
		Description = description,
		Gold = gold,
		FloorGate = gate,
		Requires = { if lv == 1 then "root" else prefix .. "_" .. (lv - 1) },
		Default = if gold == 0 then true else nil,
		System = system,
	})
end

local function perk(id: string, branch: string, facility: string, after: string, name: string, gold: number, gate: number, key: PerkKey, value: number, description: string)
	table.insert(nodes, {
		Id = id,
		Branch = branch,
		Facility = facility,
		Kind = "PERK",
		Name = name,
		Description = description,
		Gold = gold,
		FloorGate = gate,
		Requires = { after },
		Perk = { Key = key, Value = value },
	})
end

-- Command: squad slots. Every Master starts with one slot; each level opens the next one.
-- These need only the Squad system (unlocked by the first summon), not the full Fortress Tree.
level("sq", "Command", "Squad", 1, "Second Banner", 500, 0, "Opens squad slot 2.", "Squad")
level("sq", "Command", "Squad", 2, "Third Banner", 2000, 0, "Opens squad slot 3.", "Squad")
level("sq", "Command", "Squad", 3, "Fourth Banner", 6000, 5, "Opens squad slot 4.", "Squad")
level("sq", "Command", "Squad", 4, "Fifth Banner", 15000, 10, "Opens squad slot 5, a full squad.", "Squad")

-- Storage: backpack capacity. Odd levels add hero slots, even levels artifact slots (InventoryCapacity).
level("st", "Storage", "Storage", 1, "Barracks Annex", 1500, 0, "+25 hero capacity.")
level("st", "Storage", "Storage", 2, "Armory Racks", 4000, 0, "+25 artifact capacity.")
level("st", "Storage", "Storage", 3, "Officers' Wing", 12000, 5, "+25 hero capacity.")
level("st", "Storage", "Storage", 4, "Vaulted Arsenal", 30000, 15, "+25 artifact capacity.")
level("st", "Storage", "Storage", 5, "Grand Quarters", 75000, 25, "+25 hero capacity.")
level("st", "Storage", "Storage", 6, "Reliquary Vault", 100000, 25, "+25 artifact capacity.")

-- Satchel: relic carrying capacity (starts at 1, +1 per node up to 6 max).
level("rs", "Satchel", "Satchel", 1, "Leather Strap", 2000, 0, "Carry up to 2 relics at once.")
level("rs", "Satchel", "Satchel", 2, "Lashed Frame", 8000, 5, "Carry up to 3 relics at once.")
level("rs", "Satchel", "Satchel", 3, "Iron-Bound Pack", 30000, 10, "Carry up to 4 relics at once.")
level("rs", "Satchel", "Satchel", 4, "Runed Harness", 100000, 20, "Carry up to 5 relics at once.")
level("rs", "Satchel", "Satchel", 5, "Reliquary Carrier", 300000, 30, "Carry up to 6 relics at once (maximum).")

-- Outskirts: Guard Post (level 1 is owned from the start so idle Gold works immediately)
level("gp", "Outskirts", "GuardPost", 1, "Frontier Camp", 0, 0, "Guard Post Lv.1: a lean-to and campfire on the southern trail.")
level("gp", "Outskirts", "GuardPost", 2, "Timber Shack", 1500, 0, "Guard Post Lv.2: 2 Adventurers, 75 Gold/min base.")
level("gp", "Outskirts", "GuardPost", 3, "Stone Bastion", 6000, 5, "Guard Post Lv.3: 3 Adventurers, 160 Gold/min base.")
perk("gp_night_watch", "Outskirts", "GuardPost", "gp_3", "Night Watch", 8000, 5, "OfflineMinutes", 120, "+2 hours of offline Gold cap.")
level("gp", "Outskirts", "GuardPost", 4, "Fortified Outpost", 20000, 15, "Guard Post Lv.4: 4 Adventurers, 300 Gold/min base.")
level("gp", "Outskirts", "GuardPost", 5, "Frontier Barbican", 60000, 25, "Guard Post Lv.5: 5 Adventurers, 550 Gold/min base.")
perk("gp_long_patrols", "Outskirts", "GuardPost", "gp_5", "Long Patrols", 75000, 25, "GuardPostRate", 0.10, "+10% Guard Post base Gold rate.")

-- Commerce: The Market
level("mk", "Commerce", "Market", 1, "Open the Market", 1000, 0, "Builds the Market: +5% tower loot Gold.")
level("mk", "Commerce", "Market", 2, "Twin Stalls", 3500, 0, "Market Lv.2: +10% tower loot Gold.")
level("mk", "Commerce", "Market", 3, "Bazaar Pavilion", 12000, 5, "Market Lv.3: 2 Merchants, +18% tower loot Gold.")
perk("mk_extra_stall", "Commerce", "Market", "mk_3", "Extra Stall", 15000, 5, "MarketWorkers", 1, "+1 Market worker slot.")
level("mk", "Commerce", "Market", 4, "Exchange Depot", 35000, 15, "Market Lv.4: +28% tower loot Gold.")
level("mk", "Commerce", "Market", 5, "Merchant Exchange", 90000, 25, "Market Lv.5: 3 Merchants, +40% tower loot Gold.")
perk("mk_appraiser", "Commerce", "Market", "mk_5", "Appraiser's Eye", 110000, 25, "MarketBonus", 0.05, "+5% Market base bonus.")

-- Martial: Training Grounds
level("tg", "Martial", "TrainingGrounds", 1, "Raise the Grounds", 1200, 0, "Builds the Training Grounds: +4% squad ATK and HP.")
level("tg", "Martial", "TrainingGrounds", 2, "Training Yard", 4000, 0, "Training Grounds Lv.2: +8% squad ATK and HP.")
level("tg", "Martial", "TrainingGrounds", 3, "Cobblestone Arena", 14000, 5, "Training Grounds Lv.3: 2 Trainers, +14%.")
perk("tg_drill_sergeant", "Martial", "TrainingGrounds", "tg_3", "Drill Sergeant", 18000, 5, "TrainingWorkers", 1, "+1 Training Grounds worker slot.")
level("tg", "Martial", "TrainingGrounds", 4, "War Pavilion", 40000, 15, "Training Grounds Lv.4: +22% squad ATK and HP.")
level("tg", "Martial", "TrainingGrounds", 5, "Martial Amphitheater", 100000, 25, "Training Grounds Lv.5: 3 Trainers, +32%.")
perk("tg_veteran_drills", "Martial", "TrainingGrounds", "tg_5", "Veteran Drills", 125000, 25, "TrainingBonus", 0.03, "+3% Training Grounds base bonus.")

-- Divine: God's Blessing (the whole branch needs the first Biome Boss)
level("gb", "Divine", "GodsBlessing", 1, "Consecrate the Angel", 2500, 5, "Raises the angel on the Plaza Fountain: +4% summon luck.")
level("gb", "Divine", "GodsBlessing", 2, "Gilded Wings", 8000, 5, "God's Blessing Lv.2: +8% summon luck.")
level("gb", "Divine", "GodsBlessing", 3, "Choir of Light", 25000, 5, "God's Blessing Lv.3: 2 Acolytes, +14% summon luck.")
perk("gb_votive_candles", "Divine", "GodsBlessing", "gb_3", "Votive Candles", 30000, 5, "BlessingWorkers", 1, "+1 God's Blessing worker slot.")
level("gb", "Divine", "GodsBlessing", 4, "Radiant Halo", 70000, 15, "God's Blessing Lv.4: +22% summon luck.")
level("gb", "Divine", "GodsBlessing", 5, "Seraph Ascendant", 180000, 25, "God's Blessing Lv.5: 3 Acolytes, +32% summon luck.")
perk("gb_saints_favor", "Divine", "GodsBlessing", "gb_5", "Saint's Favor", 200000, 25, "BlessingLuck", 0.03, "+3% summon luck (still capped at +50%).")

-- ForgePedestals: additional Open Forge display pedestals (starts at 1, up to 6 max).
level("fp", "ForgePedestals", "ForgePedestals", 1, "Second Plinth", 1500, 0, "Unlocks Open Forge Pedestal 2.", "Forge")
level("fp", "ForgePedestals", "ForgePedestals", 2, "Third Plinth", 6000, 5, "Unlocks Open Forge Pedestal 3.", "Forge")
level("fp", "ForgePedestals", "ForgePedestals", 3, "Fourth Plinth", 25000, 15, "Unlocks Open Forge Pedestal 4.", "Forge")
level("fp", "ForgePedestals", "ForgePedestals", 4, "Fifth Plinth", 90000, 25, "Unlocks Open Forge Pedestal 5.", "Forge")
level("fp", "ForgePedestals", "ForgePedestals", 5, "Grand Display Arc", 350000, 35, "Unlocks Open Forge Pedestal 6 (maximum).", "Forge")

-- ForgeLuck: dedicated Open Forge Roll Luck branch, independent from Summon Luck and uncapped at the tip.
table.insert(nodes, {
	Id = "rl_1", Branch = "ForgeLuck", Facility = "ForgeLuck", Kind = "LEVEL", Level = 1,
	Name = "Stoked Bellows", Description = "+5% Forge Roll Luck.", Gold = 2000, FloorGate = 0,
	Requires = { "root" }, Perk = { Key = "RollLuck", Value = 0.05 }, System = "Forge",
})
table.insert(nodes, {
	Id = "rl_2", Branch = "ForgeLuck", Facility = "ForgeLuck", Kind = "LEVEL", Level = 2,
	Name = "Runed Tuyere", Description = "+10% Forge Roll Luck (+15% total).", Gold = 7500, FloorGate = 5,
	Requires = { "rl_1" }, Perk = { Key = "RollLuck", Value = 0.10 }, System = "Forge",
})
table.insert(nodes, {
	Id = "rl_3", Branch = "ForgeLuck", Facility = "ForgeLuck", Kind = "LEVEL", Level = 3,
	Name = "Flux Crucible", Description = "+15% Forge Roll Luck (+30% total).", Gold = 25000, FloorGate = 10,
	Requires = { "rl_2" }, Perk = { Key = "RollLuck", Value = 0.15 }, System = "Forge",
})
table.insert(nodes, {
	Id = "rl_4", Branch = "ForgeLuck", Facility = "ForgeLuck", Kind = "LEVEL", Level = 4,
	Name = "Astral Coal", Description = "+20% Forge Roll Luck (+50% total).", Gold = 65000, FloorGate = 20,
	Requires = { "rl_3" }, Perk = { Key = "RollLuck", Value = 0.20 }, System = "Forge",
})
table.insert(nodes, {
	Id = "rl_endless", Branch = "ForgeLuck", Facility = "ForgeLuck", Kind = "REPEATABLE",
	Name = "Eternal Stoking", Description = "+5% Forge Roll Luck per rank (no maximum).",
	Gold = 50000, Growth = 1.22, LuckStep = 0.05, FloorGate = 20,
	Requires = { "rl_4" }, System = "Forge",
})

-- Income pricing: the deep nodes cost minutes of the frontier Gold income at their own gate floor (Util/FrontierIncome,
-- GDD §4.3), so their price keeps pace with relic Gold instead of shrinking to seconds of a late-floor run. Nodes not
-- listed keep their fixed Gold price; listed nodes never cost less than it. The early nodes (gate 0 and 5) and the
-- Command squad slots stay fixed so onboarding is untouched.
local INCOME_MINUTES: { [string]: number } = {
	rs_3 = 15, rl_3 = 15, -- gate 10
	st_4 = 20, gp_4 = 20, mk_4 = 20, tg_4 = 20, gb_4 = 25, fp_3 = 20, -- gate 15
	rs_4 = 30, rl_4 = 30, rl_endless = 20, -- gate 20 (rl_endless: the rank-0 price)
	st_5 = 40, st_6 = 45, gp_5 = 45, mk_5 = 45, tg_5 = 45, gb_5 = 50, fp_4 = 45, -- gate 25 levels
	gp_long_patrols = 60, mk_appraiser = 60, tg_veteran_drills = 60, gb_saints_favor = 60, -- gate 25 perks
	rs_5 = 60, -- gate 30
	fp_5 = 75, -- gate 35
}
for index, node in nodes do
	local minutes = INCOME_MINUTES[node.Id]
	if minutes then
		local priced = table.clone(node)
		priced.IncomeMinutes = minutes
		nodes[index] = priced
		INCOME_MINUTES[node.Id] = nil
	end
end
assert(next(INCOME_MINUTES) == nil, "INCOME_MINUTES names a node that does not exist")

local byId: { [string]: Node } = {}
for _, node in nodes do
	if node.Perk then
		table.freeze(node.Perk)
	end
	table.freeze(node.Requires)
	table.freeze(node)
	byId[node.Id] = node
end

FortressTreeConfig.Nodes = table.freeze(nodes)
FortressTreeConfig.ById = table.freeze(byId)

-- One squad slot is always open; the Command branch adds the rest.
FortressTreeConfig.BaseSquadSlots = 1
FortressTreeConfig.MaxSquadSlots = 5

-- Open Forge pedestals: every Master starts with 1 pedestal; ForgePedestals branch unlocks up to 6 max.
FortressTreeConfig.BaseForgePedestals = 1
FortressTreeConfig.MaxForgePedestals = 6
FortressTreeConfig.EndlessLuckNodeId = "rl_endless"

-- Storage branch: each LEVEL node adds this many slots to the hero or artifact cap.
FortressTreeConfig.StorageFacility = "Storage"
FortressTreeConfig.StorageStep = 25

-- Satchel branch: every Master starts able to carry 1 relic; Satchel nodes raise that up to 6.
FortressTreeConfig.SatchelFacility = "Satchel"
FortressTreeConfig.BaseRelicSatchel = 1
FortressTreeConfig.MaxRelicSatchel = 6

-- Facilities gated by the tree; anything else on the plot is a Core Main Building.
FortressTreeConfig.GatedFacilities = table.freeze({ "GuardPost", "Market", "TrainingGrounds", "GodsBlessing" })

return table.freeze(FortressTreeConfig)
