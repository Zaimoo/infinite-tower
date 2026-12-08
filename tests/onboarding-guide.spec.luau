--!strict
-- tests/onboarding-guide.spec.luau
-- The onboarding guide's lesson choice (GDD §4.7): recovering from a wipe, the Forge step that is
-- never passed over in silence, Equip by the Equip Best rule, the step counter, and the lessons that
-- teach the rest of the loop (Hunt, Banner, Sell, Ascend).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Onboarding = require(ReplicatedStorage.Shared.Util.Onboarding)
local GuideConfig = require(ReplicatedStorage.Shared.Config.GuideConfig)
local ArtifactCatalog = require(ReplicatedStorage.Shared.Config.ArtifactCatalog)
local Capacity = require(ReplicatedStorage.Shared.Util.InventoryCapacity)
local FortressTree = require(ReplicatedStorage.Shared.Util.FortressTree)
local GuideLessons = require(nodes["ServerScriptService.Core.GuideLessons"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function bow(id: string, rarity: number, owner: string?)
	return { UUID = id, TemplateId = "art_crystal_greatbow", DisplayName = "Crystal Greatbow", Type = "BOW", Rarity = rarity, Star = 1, Locked = false, EquippedHeroUUID = owner }
end

local function marksman(id: string, assignment: string, weapon: string?)
	return { UUID = id, TemplateId = "hero_jenna", DisplayName = "Jenna", Archetype = "Marksman", Stars = 1, Level = 10, Assignment = assignment, EquippedArtifactUUID = weapon, ComaUntilTimestamp = 0 }
end

-- A Master past the core chain: every core step done, so only conditional lessons can show.
local function veteran(): (any, any)
	local state = Onboarding.NewState()
	local guide = Onboarding.EnsureGuide(state)
	for _, id in GuideConfig.Chains.v5 do guide.Facts[id] = true end
	guide.Facts.Climb, guide.Facts.Haul = true, true
	local profile: any = {
		Onboarding = state,
		Unlocks = { Squad = true, Tower = true, Forge = true, Facilities = true, FortressTree = true, Pit = true },
		Currencies = { Gold = 0, Gems = 0 },
		Heroes = { a = marksman("a", "SQUAD_SLOT_1", "w") },
		Artifacts = { w = bow("w", 1, "a") },
		FortressTree = FortressTree.DefaultTree(),
		HighestClearedFloor = 5,
		MaxFloorReached = 6,
	}
	return profile, guide
end

local function idOf(lesson: any): string?
	return lesson and lesson.Id
end

local function context(overrides: { [string]: any }?): any
	local ctx: any = { Chain = "v5", Floor = 0, Ready = true, Carrying = false, CanRaid = false, Now = 100, PitLesson = function() return nil end }
	for key, value in overrides or {} do ctx[key] = value end
	return ctx
end

test("Send Squad is an optional homecoming for new and returning Masters", function()
	for _, finishedForge in { false, true } do
		local profile, guide = veteran()
		guide.Facts.Roll = finishedForge
		local function selectGoal(extra)
			extra.DispatchInvitation = true
			return GuideLessons.Select(profile, context(extra))
		end
		local invite = selectGoal({})
		assert(invite.Id == "SendSquad" and not invite.Core and not invite.Reward)
		assert(idOf(selectGoal({ Floor = 1 })) ~= "SendSquad")
		assert(idOf(selectGoal({ Ready = false })) ~= "SendSquad")
		assert(idOf(GuideLessons.Select(profile, context())) ~= "SendSquad")
		guide.Snoozed.SendSquad = 200
		assert(idOf(selectGoal({})) ~= "SendSquad")
		guide.Snoozed.SendSquad, guide.Facts.SendSquad = nil, true
		assert(idOf(selectGoal({})) ~= "SendSquad")
	end
end)

test("A wipe on Floor 1 before the first clear sends the player to travel, not at the boss", function()
	local state = Onboarding.NewState()
	local guide = Onboarding.EnsureGuide(state)
	guide.Facts.Summon, guide.Facts.Limited, guide.Facts.Squad, guide.Facts.Visit = true, true, true, true
	local profile: any = { Onboarding = state, Unlocks = { Tower = true }, Currencies = { Gold = 0, Gems = 0 }, Heroes = {}, Artifacts = {} }
	local lesson = GuideLessons.Select(profile, context({ Floor = 1 }))
	assert(lesson.Id == "Overdrive" and not lesson.Core)
	guide.Facts.Recall = true -- a player may use the whistles in either order
	assert(GuideLessons.Select(profile, context({ Floor = 1 })).Id == "Overdrive")
	guide.Facts.Overdrive = true
	assert(GuideLessons.Select(profile, context({ Floor = 1 })).Id == "Clear")
	lesson = GuideLessons.Select(profile, context({ Floor = 1, Wiped = true }))
	assert(lesson.Id == "Regroup" and lesson.Target == "Hub" and not lesson.Core, "a downed squad is told to travel")
	guide.Snoozed.Regroup = 1000
	assert(GuideLessons.Select(profile, context({ Floor = 1, Wiped = true })).Id == "Regroup", "Later cannot hide the only way out before Floor 1 is cleared")
end)

test("After the first clear, Regroup is a moment that Later puts off", function()
	local profile, guide = veteran()
	assert(GuideLessons.Select(profile, context({ Floor = 3, Wiped = true })).Id == "Regroup")
	guide.Snoozed.Regroup = 1000
	assert(GuideLessons.Select(profile, context({ Floor = 3, Wiped = true })) == nil)
	assert(GuideLessons.Select(profile, context({ Floor = 0, Wiped = true })) == nil, "only on a tower floor")
end)

test("The Forge step says what makes it possible instead of going silent", function()
	local state = Onboarding.NewState()
	local guide = Onboarding.EnsureGuide(state)
	for _, id in { "Summon", "Limited", "Squad", "Visit", "Clear", "Bank", "Steal", "Duel", "Return" } do guide.Facts[id] = true end
	local profile: any = {
		Onboarding = state, Unlocks = { Squad = true, Tower = true, Forge = true },
		Currencies = { Gold = 0, Gems = 0 }, Heroes = {}, Artifacts = {}, FortressTree = FortressTree.DefaultTree(),
		HighestClearedFloor = 1,
	}
	local lesson = GuideLessons.Select(profile, context())
	assert(lesson.Id == "Roll" and lesson.Core and lesson.Target == "Tower", "short of Gold: earn it in the Tower")
	assert(string.find(lesson.Description, tostring(ArtifactCatalog.RarityStandardPedestalCost[1]), 1, true), "names the price")
	assert(GuideLessons.Select(profile, context({ Ready = false })) == nil, "never sends an empty squad up the Tower")
	for i = 1, Capacity.ArtifactCap(profile.FortressTree) do profile.Artifacts["x" .. i] = bow("x" .. i, 1, nil) end
	profile.Currencies.Gold = 1e6
	lesson = GuideLessons.Select(profile, context())
	assert(lesson.Id == "Roll" and lesson.Action == "Sell weapons" and lesson.Target == "Blacksmith", "a full backpack: sell first")
end)

test("Equip follows the Equip Best rule: an armed hero is offered a better spare", function()
	local state = Onboarding.NewState()
	local guide = Onboarding.EnsureGuide(state)
	for _, id in { "Summon", "Limited", "Squad", "Visit", "Clear", "Bank", "Steal", "Duel", "Return", "Roll" } do guide.Facts[id] = true end
	local profile: any = {
		Onboarding = state, Unlocks = { Squad = true, Tower = true, Forge = true },
		Currencies = { Gold = 0, Gems = 0 },
		Heroes = { a = marksman("a", "SQUAD_SLOT_1", "old") },
		Artifacts = { old = bow("old", 1, "a"), new = bow("new", 6, nil) },
		FortressTree = FortressTree.DefaultTree(), HighestClearedFloor = 5,
	}
	local lesson = GuideLessons.Select(profile, context())
	assert(lesson and lesson.Id == "Equip", "a starter-armed hero still gets the Equip step for a better weapon")
	profile.Artifacts.new.Rarity = 1
	profile.Artifacts.old.Rarity = 6
	assert(idOf(GuideLessons.Select(profile, context())) ~= "Equip", "a worse spare is not an Equip step (Equip Best would do nothing)")
end)

test("The step counter never goes back down when a later step finished first", function()
	local state = Onboarding.NewState()
	local guide = Onboarding.EnsureGuide(state)
	for _, id in { "Summon", "Limited", "Squad", "Visit", "Clear", "Bank", "Return" } do guide.Facts[id] = true end
	local profile: any = {
		Onboarding = state, Unlocks = { Squad = true, Tower = true, Forge = true },
		Currencies = { Gold = 0, Gems = 0 }, Heroes = {}, Artifacts = {}, FortressTree = FortressTree.DefaultTree(), HighestClearedFloor = 1,
	}
	local lesson = GuideLessons.Select(profile, context({ Floor = 2, RivalRelic = true }))
	assert(lesson.Id == "Steal" and lesson.Index == 8 and lesson.Total == #GuideConfig.Chains.v5, "six steps before it plus Return done early: step 8, not 7 after a step 9")
end)

test("A public bounty on the floor teaches claiming it, once a squad can fight", function()
	local profile, guide = veteran()
	local lesson = GuideLessons.Select(profile, context({ Floor = 3, BountyNearby = true }))
	assert(lesson.Id == "Hunt" and lesson.Target == "Thief" and lesson.Reward and lesson.Reward.Gems == 100)
	assert(idOf(GuideLessons.Select(profile, context({ Floor = 3, BountyNearby = true, Carrying = true }))) ~= "Hunt", "never while carrying")
	assert(idOf(GuideLessons.Select(profile, context({ Floor = 3, BountyNearby = true, Wiped = true }))) ~= "Hunt", "never with a downed squad")
	guide.Facts.Hunt = true
	assert(GuideLessons.Select(profile, context({ Floor = 3, BountyNearby = true })) == nil, "taught once")
end)

test("The Fortress Tree step and the Banner lesson open the second squad slot first", function()
	local profile, guide = veteran()
	guide.Facts.Tree = nil
	profile.Currencies.Gold = 100000
	local tree = GuideLessons.Select(profile, context())
	assert(tree.Id == "Tree" and tree.Control == "sq_1", "the core Tree step builds Second Banner when it can")
	guide.Facts.Tree = true
	profile.Heroes.b = marksman("b", "BENCHED", nil)
	local banner = GuideLessons.Select(profile, context())
	assert(banner.Id == "Banner" and banner.Control == "sq_1", "after the Tree step, with a hero waiting on the bench")
	profile.FortressTree.Nodes.sq_1 = true
	assert(idOf(GuideLessons.Select(profile, context())) ~= "Banner", "never once the slot is open")
end)

test("A nearly full backpack teaches selling; nothing else to do points at the first Biome Boss", function()
	local profile, guide = veteran()
	for i = 1, Capacity.ArtifactCap(profile.FortressTree) - 2 do profile.Artifacts["x" .. i] = bow("x" .. i, 1, nil) end
	-- The spares are no better than the equipped bow, so Equip Best has nothing to do.
	assert(GuideLessons.Select(profile, context()).Id == "Sell")
	guide.Facts.Sell = true
	assert(GuideLessons.Select(profile, context()) == nil, "past Floor 5 there is no Ascend")
	profile.HighestClearedFloor = 2
	local climb = GuideLessons.Select(profile, context())
	assert(climb.Id == "Ascend" and climb.Description == "Clear Floor 3." and climb.Target == "Tower")
	assert(GuideLessons.Select(profile, context({ Ready = false })) == nil, "not with an empty squad")
end)

test("Every beat of the Rival lesson says what is happening and points at it", function()
	local state = Onboarding.NewState()
	local guide = Onboarding.EnsureGuide(state)
	for _, id in { "Summon", "Limited", "Squad", "Visit", "Clear", "Bank", "Return" } do guide.Facts[id] = true end
	local profile: any = {
		Onboarding = state, Unlocks = { Squad = true, Tower = true, Forge = true },
		Currencies = { Gold = 0, Gems = 0 }, Heroes = {}, Artifacts = {}, FortressTree = FortressTree.DefaultTree(), HighestClearedFloor = 1,
	}
	local climb = GuideLessons.Select(profile, context({ Floor = 1, RivalSoon = true }))
	assert(climb.Id == "Climb" and climb.Target == "NextFloor", "Floor 1: a trail to the Next Floor portal")
	assert(idOf(GuideLessons.Select(profile, context({ Floor = 1, RivalSoon = false }))) ~= "Climb", "no promise of a rival that cannot come")
	local near = GuideLessons.Select(profile, context({ Floor = 2, RivalSoon = true }))
	assert(near.Id == "Steal" and near.Target == false and string.find(near.Description, "sanctuary", 1, true), "Floors 2-4: step out of the sanctuary")
	local arriving = GuideLessons.Select(profile, context({ Floor = 2, RivalSoon = true, RivalPhase = "ARRIVING" }))
	assert(arriving.Id == "Steal" and arriving.Target == "Rival", "the Rival walking in is pointed at")
	local waiting = GuideLessons.Select(profile, context({ Floor = 2, RivalPhase = "WAITING", RivalRelic = true }))
	assert(waiting.Id == "Steal" and waiting.Target == "RivalRelic" and waiting.Core, "its relic on the ground is pointed at")
	guide.Facts.Steal = true
	local hunting = GuideLessons.Select(profile, context({ Floor = 2, RivalPhase = "HUNTING", RivalActive = true, Carrying = true }))
	assert(hunting.Id == "Duel" and hunting.Target == "Rival", "the Rival coming back is pointed at")
	local dueling = GuideLessons.Select(profile, context({ Floor = 2, RivalPhase = "DUELING", RivalActive = true, Carrying = true }))
	assert(dueling.Id == "Duel" and string.find(dueling.Description, "keep the relic", 1, true), "the duel says what winning does")
end)

test("Haul only appears for a stolen relic and never repeats on own drops after Bank is done", function()
	local profile, guide = veteran()
	guide.Facts.Haul = nil
	assert(GuideLessons.Select(profile, context({ Floor = 3, Carrying = true, CarryingStolen = false })) == nil,
		"carrying your own relic must not re-show Haul after Bank is completed")
	local haul = GuideLessons.Select(profile, context({ Floor = 3, Carrying = true, CarryingStolen = true }))
	assert(haul and haul.Id == "Haul", "carrying a stolen relic after Duel still shows Haul")
	guide.Facts.Haul = true
	assert(GuideLessons.Select(profile, context({ Floor = 3, Carrying = true, CarryingStolen = true })) == nil,
		"once Haul is completed it never reappears")
end)

print(string.format("onboarding-guide.spec: %d passed", passed))
