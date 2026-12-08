--!strict
-- ReplicatedStorage/Shared/Config/GuideConfig.luau
-- The onboarding lessons (GDD §4.7). `Core` lessons form one linear chain, played in the order of
-- the player's chain (`Chains`, picked by their experiment arm): the player is held to the current
-- one (a spotlight on the control to press, or an arrow to walk along) until it is done. The other
-- lessons are conditional: they appear when their moment comes (carrying a relic, a hero at its
-- level cap, an open raid) and can be put off with "Later". A lesson can be core in one chain and
-- conditional in another (Bank).
--
-- Copy rules: Title is the goal in two to four words. Description says where to go. Action is the
-- two or three words shown beside the highlighted control.

export type Reward = { Gold: number?, Gems: number? }
export type Lesson = {
	Id: string,
	Title: string,
	Description: string,
	Action: string?,
	Target: string?, -- where the cue points: a plot building, "Squad", "Tower", "Hub", "Bank", "Upgrades", "Raid",
	-- "Thief" (the nearest Loot Thief with a public bounty), "Runesmith" (the hub's Reforge station),
	-- "NextFloor" (this floor's Next Floor portal), "RivalRelic" and "Rival" (the Rival lesson's relic and Rival)
	Control: string?, -- a specific control or node, filled in by GuideLessons
	Core: boolean?,
	Index: number?, -- position in the core chain (1-based)
	Total: number?,
	Reward: Reward?,
}

local function lesson(id: string, title: string, description: string, action: string?, target: string?, reward: Reward?): Lesson
	return { Id = id, Title = title, Description = description, Action = action, Target = target, Reward = reward }
end

local Lessons: { [string]: Lesson } = {
	-- Core chain ---------------------------------------------------------------------------------
	Summon = lesson("Summon", "Summon a hero", "Go to the Summoning Altar.", "Summon here", "Summoning", { Gems = 200 }),
	Limited = lesson("Limited", "Try the limited banner", "Pull once on A Star's Arrival.", "Summon once", "Summoning", { Gems = 200 }),
	-- The Rival Master lesson (v5, first-session-and-social-plan.md A7).
	-- Targets: the Rival lesson's relic on the ground, and the Rival itself (both tagged for their player).
	Steal = lesson("Steal", "Steal a relic", "Grab the relic the Rival dropped.", nil, "RivalRelic"),
	Duel = lesson("Duel", "Win the duel", "The Rival is coming to take it back.", nil, "Rival", { Gems = 100 }),
	Squad = lesson("Squad", "Set your squad", "Open Squad and place a hero.", "Pick a hero", "Squad"),
	Visit = lesson("Visit", "Enter the Tower", "Go to Floor 1.", "Choose Floor 1", "Tower"),
	Clear = lesson("Clear", "Clear Floor 1", "Beat the enemies, then the boss.", nil, nil, { Gold = 5000 }),
	Return = lesson("Return", "Return to the Hub", "Take the portal or press Hub.", "Go back", "Hub"),
	Roll = lesson("Roll", "Buy a forged weapon", "Buy a weapon on a Forge pedestal.", "Buy weapon", "Blacksmith"),
	Equip = lesson("Equip", "Equip the weapon", "Open the Forge Smelter and equip it.", "Equip it", "Blacksmith", { Gems = 200 }),
	GuardPost = lesson("GuardPost", "Post a guard", "Guards earn Gold, even offline.", "Assign a hero", "GuardPost", { Gold = 750 }),
	Tree = lesson("Tree", "Upgrade your fortress", "Open Upgrades.", "Build this", "Upgrades", { Gold = 1000 }),
	Synthesis = lesson("Synthesis", "Level up a hero", "Go to The Pit.", "Feed a spare hero", "ThePit", { Gems = 250 }),

	-- Conditional --------------------------------------------------------------------------------
	SendSquad = lesson("SendSquad", "Send your squad", "Your squad can earn Gold and XP on Floor 1 while you visit the Forge.", "Send squad", "Dispatch"),
	Overdrive = lesson("Overdrive", "Use Overdrive", "Speed up your squad's attacks.", "Use Overdrive"),
	Recall = lesson("Recall", "Use Recall", "Call your squad back to dodge hits.", "Use Recall"),
	Ready = lesson("Ready", "Ready your squad", "Place a rested hero.", "Pick a hero", "Squad"),
	Recruit = lesson("Recruit", "Summon a spare hero", "Go to the Summoning Altar.", "Summon here", "Summoning"),
	Bank = lesson("Bank", "Bank your relic", "Carry it to a sanctuary.", nil, "Bank"),
	Upgrade = lesson("Upgrade", "Upgrade a weapon", "Open the Forge Smelter.", "Upgrade it", "Blacksmith", { Gems = 100 }),
	-- Open Forge upgrades in the Fortress Tree (GDD §4.7): the first extra pedestal, the first Roll Luck node.
	Pedestal = lesson("Pedestal", "Add a Forge pedestal", "More weapons on every reroll.", "Build this", "Upgrades"),
	RollLuck = lesson("RollLuck", "Stoke the Forge", "Better odds on every reroll.", "Build this", "Upgrades"),
	Promotion = lesson("Promotion", "Promote a hero", "Go to The Pit.", "Promote", "ThePit", { Gems = 100 }),
	Market = lesson("Market", "Staff the Market", "More Tower loot.", "Assign a hero", "Market"),
	TrainingGrounds = lesson("TrainingGrounds", "Staff the Training Grounds", "More squad power.", "Assign a hero", "TrainingGrounds"),
	GodsBlessing = lesson("GodsBlessing", "Staff God's Blessing", "Better summon luck.", "Assign a hero", "GodsBlessing"),
	Raid = lesson("Raid", "Join the raid", "Enter the Raid Portal.", nil, "Raid"),
	-- v5: after Floor 1, before the Rival lesson; and the stolen relic, after the duel.
	Climb = lesson("Climb", "Climb to Floor 2", "Take the Next Floor portal.", nil, "NextFloor"),
	Haul = lesson("Haul", "Bank the stolen relic", "Carry it to a sanctuary.", nil, "Bank"),
	-- The rest of the game's loop (GDD §4.7, "Teaching the whole loop"): recovering from a wipe, climbing to
	-- the first Biome Boss, claiming someone else's bounty, squad slots, room in the backpack, the Reforge.
	Regroup = lesson("Regroup", "Regroup your squad", "Travel to revive your heroes.", "Go back", "Hub"),
	Ascend = lesson("Ascend", "Climb the Tower", "Clear the next floor.", "Choose a floor", "Tower"),
	Hunt = lesson("Hunt", "Claim a bounty", "Press F beside the Loot Thief.", nil, "Thief", { Gems = 100 }),
	Banner = lesson("Banner", "Open a squad slot", "Two heroes fight at once.", "Build this", "Upgrades"),
	Sell = lesson("Sell", "Make room", "Sell weapons you don't need.", "Sell weapons", "Blacksmith"),
	Reforge = lesson("Reforge", "Reforge a weapon", "Visit the Runesmith's Anvil.", nil, "Runesmith"),
}

-- The linear chains, first to last. v3 is the control arm. v4 (docs/first-session-and-social-plan.md
-- A3) adds the limited banner, makes banking the first relic a core step, and keeps the Forge and
-- fortress lessons for after the first return to the Hub.
local Chains = table.freeze({
	v3 = table.freeze({ "Summon", "Squad", "Visit", "Clear", "Return", "Roll", "Equip", "GuardPost", "Tree", "Synthesis" }),
	v4 = table.freeze({ "Summon", "Limited", "Squad", "Visit", "Clear", "Bank", "Return", "Roll", "Equip", "GuardPost", "Tree", "Synthesis" }),
	-- v5 adds the Rival Master lesson after the first bank (A7): steal its relic, win the duel.
	v5 = table.freeze({ "Summon", "Limited", "Squad", "Visit", "Clear", "Bank", "Steal", "Duel", "Return", "Roll", "Equip", "GuardPost", "Tree", "Synthesis" }),
})
local Chain = Chains.v3

for _, entry in Lessons do
	if entry.Reward then table.freeze(entry.Reward) end
	table.freeze(entry)
end

local GuideConfig: any = table.clone(Lessons)
GuideConfig.Chain = Chain -- the control chain (kept for older callers)
GuideConfig.Chains = Chains

-- Rewards that differ from the lesson's own in a chain. `false` pays nothing. In v4, Equip's
-- 200 Gems move to the Bank step, so they arrive in the first five minutes.
local RewardOverrides: { [string]: { [string]: Reward | false } } = {
	v4 = { Bank = table.freeze({ Gems = 200 }), Equip = false },
	v5 = { Bank = table.freeze({ Gems = 200 }), Equip = false },
}

function GuideConfig.RewardFor(chainId: string, id: string): Reward?
	local override = RewardOverrides[chainId] and RewardOverrides[chainId][id]
	if override == false then return nil end
	if override then return override end
	local entry = Lessons[id]
	return entry and entry.Reward
end

-- A lesson's place in a chain: (index, total), or nil when it is not a core step of that chain.
function GuideConfig.Position(chainId: string, id: string): (number?, number)
	local chain = Chains[chainId] or Chains.v3
	for index, lessonId in chain do
		if lessonId == id then return index, #chain end
	end
	return nil, #chain
end

-- Every lesson, chain first, then the conditional ones (the Guide help panel lists them in this order).
local ordered: { Lesson } = {}
for _, id in Chains.v5 do
	if id ~= "Bank" then table.insert(ordered, Lessons[id]) end
end
for _, id in { "Overdrive", "Recall", "SendSquad", "Bank", "Climb", "Haul", "Regroup", "Ascend", "Hunt", "Banner", "Upgrade", "Pedestal", "RollLuck", "Promotion",
	"Market", "TrainingGrounds", "GodsBlessing", "Raid", "Sell", "Reforge" } do table.insert(ordered, Lessons[id]) end
GuideConfig.Ordered = table.freeze(ordered)

-- Onboarding experiment arms (docs/first-session-and-social-plan.md, A1). A new profile's arm is
-- picked once, on its first join, from the "OnboardingArm" experience config (ConfigService), and
-- saved so the player never changes arms mid-onboarding. Profiles without an arm use DefaultArm.
-- Each arm names its chain and the features it gets. v2r is v2 plus the Rival Master lesson
-- (A7), and is what every new Master plays unless an experiment says otherwise.
export type Arm = { Chain: string, Showcase: boolean, FrameUltimate: boolean, Rival: boolean }
GuideConfig.Arms = table.freeze({
	control = table.freeze({ Chain = "v3", Showcase = false, FrameUltimate = false, Rival = false }),
	v1 = table.freeze({ Chain = "v4", Showcase = false, FrameUltimate = false, Rival = false }),
	v2 = table.freeze({ Chain = "v4", Showcase = true, FrameUltimate = true, Rival = false }),
	v2r = table.freeze({ Chain = "v5", Showcase = true, FrameUltimate = true, Rival = true }),
})
GuideConfig.DefaultArm = "v2r"

return table.freeze(GuideConfig)
