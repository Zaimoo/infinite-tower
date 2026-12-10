--!strict
-- Selects the one lesson to show, from the player's committed progress and what they can do now.
-- Order of business (GDD §4.7):
--   1. a carried relic (bank it);
--   2. the core chain of the player's arm (GuideConfig.Chains), strictly in order. A step whose
--      action is not possible yet is passed over (never shown as a dead end) and comes back when
--      it is;
--   3. conditional lessons: promotion, raid, weapon upgrade, Forge upgrades, the other facilities.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config.GuideConfig)
local HeroCatalog = require(Shared.Config.HeroCatalog)
local ArtifactCatalog = require(Shared.Config.ArtifactCatalog)
local TreeConfig = require(Shared.Config.FortressTreeConfig)
local Balance = require(Shared.Config.StatBalance)
local FortressTree = require(Shared.Util.FortressTree)
local Stats = require(Shared.Util.StatFormulas)
local Capacity = require(Shared.Util.InventoryCapacity)
local ForgeRollRules = require(Shared.Util.ForgeRollRules)
local EquipBest = require(Shared.Util.EquipBest)
local ReforgeRules = require(Shared.Util.ReforgeRules)

export type Lesson = Config.Lesson
export type Context = {
	Floor: number,
	Carrying: boolean,
	CarryingStolen: boolean?, -- true when carrying a stolen relic (nil defaults to Carrying for unit tests)
	TravelSealed: boolean?,
	Ready: boolean,
	DispatchInvitation: boolean?,
	CanRaid: boolean,
	Chain: string?, -- "v3" (control), "v4" or "v5" (v4 with the Rival lesson); nil means v3
	OwnRelic: boolean?, -- a relic this player owns lies on their floor, waiting to be carried
	RivalRelic: boolean?, -- the Rival lesson's relic lies on this player's floor (RivalLesson)
	RivalActive: boolean?, -- the Rival is coming for its relic, or duelling for it
	RivalPhase: string?, -- the running Rival lesson's phase (RivalLesson.Phase), nil when none runs
	RivalSoon: boolean?, -- the Rival lesson can still start this session (nil: unknown)
	Wiped: boolean?, -- the squad is down on this tower floor (it stands back up only on a transition)
	BountyNearby: boolean?, -- another Master with a public bounty is on this floor
	Now: number,
	PitLesson: (any, boolean, boolean) -> string?,
}

local GuideLessons = {}

-- A lesson with its text or target adjusted for the moment.
local function with(lesson: Lesson, changes: { [string]: any }): Lesson
	local copy: any = table.clone(lesson)
	for key, value in changes do copy[key] = value end
	return copy
end

local function upgradeCandidate(profile: any): string?
	local usable, equipped = {}, {}
	for _, hero in profile.Heroes do
		if hero.EquippedArtifactUUID then equipped[hero.EquippedArtifactUUID] = true end
	end
	local best: string? = nil
	local lowestCost = math.huge
	for uuid, artifact in profile.Artifacts do
		-- Donors are spare 1★ weapons of the same rarity (economy Step 6, WeaponPromotion.IsDonorFor).
		if not artifact.Locked and not artifact.EquippedHeroUUID and not equipped[uuid] and (artifact.Star or 1) == 1 then
			usable[artifact.Rarity] = (usable[artifact.Rarity] or 0) + 1
		end
	end
	for uuid, artifact in profile.Artifacts do
		local rule = Balance.WeaponPromotionCost(artifact.Star, artifact.Rarity)
		if rule and profile.Currencies.Gold >= rule.Gold and profile.Currencies.Gems >= rule.Gems then
			local selfCount = if artifact.Locked or artifact.EquippedHeroUUID or equipped[uuid] or (artifact.Star or 1) ~= 1 then 0 else 1
			if (usable[artifact.Rarity] or 0) - selfCount >= rule.Donors
				and (rule.Gold < lowestCost or (rule.Gold == lowestCost and (best == nil or uuid < best))) then
				best, lowestCost = uuid, rule.Gold
			end
		end
	end
	return best
end

-- Equip Best would change a squad hero's weapon: an unarmed hero gets one, or an armed one gets a
-- better one. The same rule as the Forge's Equip Best button, so the step never lights a button that
-- does nothing (the starter heroes come armed, so "a hero with no weapon" alone often skipped it).
local function canEquip(profile: any): boolean
	local plan = EquipBest.Plan(profile.Heroes or {}, profile.Artifacts or {})
	return plan.HasChanges == true and (plan.ChangeCount or 0) > 0
end

local function canSummon(profile: any): boolean
	return (profile.Currencies.Gems or 0) >= HeroCatalog.PermanentBanner.Cost1X
		and Capacity.HeroCount(profile) < Capacity.HeroCap(profile.FortressTree)
end

local function canSummonLimited(profile: any): boolean
	return (profile.Currencies.Gems or 0) >= HeroCatalog.LimitedBanner.Cost1X
		and Capacity.HeroCount(profile) < Capacity.HeroCap(profile.FortressTree)
end

local function backpackFull(profile: any): boolean
	return Capacity.ArtifactCount(profile) >= Capacity.ArtifactCap(profile.FortressTree)
end

local function canRoll(profile: any): boolean
	return (profile.Currencies.Gold or 0) >= ArtifactCatalog.RarityStandardPedestalCost[1] and not backpackFull(profile)
end

-- A pedestal holds a weapon the player can buy right now (else the next move is a free reroll).
local function canBuyPedestal(profile: any): boolean
	if type(profile.ForgeRoll) ~= "table" then return false end
	for slot = 1, FortressTree.ForgePedestals(profile.FortressTree) do
		if ForgeRollRules.ValidatePurchase(profile, slot) then return true end
	end
	return false
end

-- The Open Forge upgrade lessons: each teaches the first node of its Fortress Tree branch, and only
-- while that branch is unbuilt and its first node can be bought.
local FORGE_UPGRADES = {
	{ Lesson = Config.Pedestal, Facility = "ForgePedestals", Node = "fp_1" },
	{ Lesson = Config.RollLuck, Facility = "ForgeLuck", Node = "rl_1" },
}

-- A hero on the bench and fit to work or fight.
local function spareHero(profile: any, now: number): boolean
	for _, hero in profile.Heroes do
		if hero.Assignment == "BENCHED" and (hero.ComaUntilTimestamp or 0) <= now then return true end
	end
	return false
end

local function staffable(profile: any, lesson: Lesson): boolean
	local facility = profile.Facilities and profile.Facilities[lesson.Id]
	if not facility or facility.Level <= 0 or #facility.AssignedHeroUUIDs > 0 then return false end
	return Stats.GetFacilityMaxWorkers(lesson.Id, facility.Level, FortressTree.PerkBonuses(profile.FortressTree)) > 0
end

local SQUAD_SLOT_NODE = "sq_1" -- Second Banner: the first extra squad slot

local function buildableNode(profile: any): any
	-- The second squad slot first: a second hero in the fight is the biggest jump a new Master can buy.
	if FortressTree.CanUnlock(profile.FortressTree, SQUAD_SLOT_NODE, profile.Currencies.Gold, profile.HighestClearedFloor or 0, profile.Unlocks) then
		for _, node in TreeConfig.Nodes do
			if node.Id == SQUAD_SLOT_NODE then return node end
		end
	end
	for _, node in TreeConfig.Nodes do
		if FortressTree.CanUnlock(profile.FortressTree, node.Id, profile.Currencies.Gold, profile.HighestClearedFloor or 0, profile.Unlocks) then
			return node
		end
	end
	return nil
end

local OTHER_FACILITIES = { Config.Market, Config.TrainingGrounds, Config.GodsBlessing }
local FIRST_BIOME_BOSS = 5
local SELL_MARGIN = 2 -- "Make room" appears this many weapons before the backpack is full

-- An equipped weapon without an enchantment whose first Reforge roll the player can pay for.
local function canReforge(profile: any): boolean
	local gems = profile.Currencies.Gems or 0
	for _, artifact in profile.Artifacts or {} do
		if artifact.EquippedHeroUUID and not ReforgeRules.IsEnchantment(artifact.Enchantment) and gems >= ReforgeRules.Cost(artifact) then
			return true
		end
	end
	return false
end

local function selectLesson(profile: any, context: Context): Lesson?
	local guide = profile.Onboarding.Guide
	local facts = guide.Facts
	local unlocks = profile.Unlocks or {}
	local now = context.Now
	local atHub = context.Floor == 0
	local v4 = context.Chain == "v4" or context.Chain == "v5" -- v5 is v4 plus the Rival lesson
	local rival = context.Chain == "v5"
	local function open(lesson: Lesson): boolean
		return not facts[lesson.Id]
	end
	-- Conditional lessons can be put off; the core chain cannot.
	local function available(lesson: Lesson): boolean
		return open(lesson) and (guide.Snoozed[lesson.Id] or 0) <= now
	end

	-- v5: the relic won from the Rival goes home too (only while carrying a stolen relic, never own drops).
	local carryingStolen = if context.CarryingStolen ~= nil then context.CarryingStolen else context.Carrying
	if context.Carrying and carryingStolen and rival and facts.Duel and not context.RivalActive and available(Config.Haul) then
		if context.TravelSealed then
			return with(Config.Haul, { Description = "Bank it on this floor." })
		end
		return Config.Haul
	end
	-- Someone else's public bounty on this floor: claim it (never while carrying, or with a downed squad).
	if context.BountyNearby and not context.Carrying and not context.Wiped and context.Ready and facts.Clear and available(Config.Hunt) then
		return Config.Hunt
	end
	-- Bank is a core step in v4, so Later does not put it off there.
	if context.Carrying and (if v4 then open(Config.Bank) else available(Config.Bank)) then
		if context.TravelSealed then
			return with(Config.Bank, { Description = "Travel is sealed. Bank it on this floor." })
		end
		return Config.Bank
	end

	-- A downed squad cannot fight or loot until it travels (heroes stand back up on a transition), so
	-- no other lesson can be done here: send the player through a portal first. Before Floor 1 is
	-- cleared this is the only way out of a wipe, so Later does not put it off then.
	if context.Wiped and context.Floor > 0 and context.Floor <= 50 and (open(Config.Clear) or available(Config.Regroup)) then
		if context.Floor == 1 and open(Config.Clear) then
			return with(Config.Regroup, { Description = "Travel to the Hub, then try Floor 1 again." })
		end
		return Config.Regroup
	end

	-- Core chain ---------------------------------------------------------------------------------
	if atHub and open(Config.Summon) and canSummon(profile) then return Config.Summon end
	-- v4: step 1's Gems pay for one pull on A Star's Arrival, the banner worth saving for.
	if v4 and atHub and facts.Summon and open(Config.Limited) and canSummonLimited(profile) then return Config.Limited end
	if atHub and open(Config.Squad) and open(Config.Clear) and spareHero(profile, now) then return Config.Squad end
	-- No hero fit to fight: only nudge once before the squad tutorial / Floor 1 is done (and allow
	-- Later to dismiss it). Afterward, pause pre-Floor-1 Tower cues until a hero is placed rather
	-- than repeating "Ready your squad" whenever the player empties their squad. (A wipe on a floor
	-- is the Regroup lesson above.)
	if not context.Ready then
		if atHub and open(Config.Squad) and open(Config.Clear) and available(Config.Ready) then
			return Config.Ready
		end
		if open(Config.Clear) then
			return nil
		end
	end
	if open(Config.Clear) then
		if context.Floor == 1 then
			if available(Config.Overdrive) then return Config.Overdrive end
			if available(Config.Recall) then return Config.Recall end
			return Config.Clear
		end
		return if atHub then Config.Visit else nil
	end
	-- v4: the first relic is a core step. Carrying it is handled above; here it still lies on the
	-- floor (sealed for a few seconds). With no relic to carry the step is passed over.
	if v4 and facts.Clear and open(Config.Bank) and context.Floor > 0 and context.OwnRelic then
		return with(Config.Bank, { Description = "Pick up your relic, then carry it to a sanctuary." })
	end
	-- v5: the Rival Master lesson. Its relic appears on the player's first Floor 2-4 visit after
	-- the first clear; until then, on Floor 1, point the way up (put off with Later).
	-- Every beat says what is happening and points at it: the Rival walking in, its relic on the
	-- ground, the Rival coming back for it, the duel.
	if rival and facts.Clear then
		if open(Config.Steal) then
			if context.RivalPhase == "ARRIVING" then
				return with(Config.Steal, { Description = "A Rival Master is coming. Watch it.", Target = "Rival" })
			end
			if context.RivalRelic then return Config.Steal end
			if context.Floor == 1 and context.Ready and not context.Carrying and context.RivalSoon ~= false and available(Config.Climb) then
				return Config.Climb
			end
			-- Floors 2-4: the Rival only comes once the player is out of the sanctuary.
			if context.Floor >= 2 and context.Floor <= 4 and context.RivalSoon == true and context.RivalPhase == nil
				and context.Ready and not context.Carrying and not context.Wiped then
				return with(Config.Steal, { Description = "Leave the sanctuary. A rival is near.", Target = false })
			end
		elseif open(Config.Duel) and context.RivalActive then
			if context.RivalPhase == "DUELING" then
				return with(Config.Duel, { Description = "Beat its squad to keep the relic.", Target = false })
			end
			return Config.Duel
		end
	end
	if open(Config.Return) and context.Floor > 0 and context.Floor <= 50 then return Config.Return end
	if not atHub then return nil end

	if context.DispatchInvitation and context.Ready and not context.Carrying and available(Config.SendSquad) then
		return Config.SendSquad
	end
	if open(Config.Roll) then
		if canRoll(profile) then
			-- Pedestals start filled; when none holds a weapon the player can buy, a free reroll comes first.
			if canBuyPedestal(profile) then return Config.Roll end
			return with(Config.Roll, { Description = "Pull the Forge Lever to reroll free, then buy." })
		end
		-- Not possible yet. Facilities, the Fortress Tree and The Pit open with this step, so passing it
		-- over in silence left a Master with no goal at all: say what makes it possible.
		if backpackFull(profile) then
			return with(Config.Roll, { Description = "Your backpack is full. Sell a weapon first.", Action = "Sell weapons" })
		end
		if context.Ready then -- never send an empty squad up the Tower
			return with(Config.Roll, {
				Description = `Earn {ArtifactCatalog.RarityStandardPedestalCost[1]} Gold in the Tower, then buy.`,
				Action = "Choose a floor", Target = "Tower",
			})
		end
	end
	if open(Config.Equip) and canEquip(profile) then return Config.Equip end
	if open(Config.GuardPost) and unlocks.Facilities and staffable(profile, Config.GuardPost) then
		if spareHero(profile, now) then return Config.GuardPost end
		if canSummon(profile) then return Config.Recruit end
	end
	if open(Config.Tree) and unlocks.FortressTree then
		local node = buildableNode(profile)
		if node then
			return with(Config.Tree, { Control = node.Id, Description = `Build {node.Name}.` })
		end
	end
	local pit: string? = nil
	if unlocks.Pit then
		pit = context.PitLesson(profile, available(Config.Promotion), open(Config.Synthesis))
		if pit == "Synthesis" then return Config.Synthesis end
		-- Nothing to feed: a spare hero makes the lesson possible.
		if pit == nil and open(Config.Synthesis) and not spareHero(profile, now) and canSummon(profile) then return Config.Recruit end
	end

	-- Conditional --------------------------------------------------------------------------------
	if pit == "Promotion" and available(Config.Promotion) then return Config.Promotion end
	if facts.Clear and context.Ready and context.CanRaid and available(Config.Raid) then return Config.Raid end
	-- A second squad slot, once the Fortress Tree step is done and a hero waits on the bench (before the
	-- Forge upgrades: a second hero in the fight matters more than another pedestal).
	if facts.Tree and available(Config.Banner) and FortressTree.FacilityLevel(profile.FortressTree, "Squad") == 0 and spareHero(profile, now)
		and FortressTree.CanUnlock(profile.FortressTree, SQUAD_SLOT_NODE, profile.Currencies.Gold, profile.HighestClearedFloor or 0, unlocks) then
		return with(Config.Banner, { Control = SQUAD_SLOT_NODE })
	end
	if unlocks.Forge and available(Config.Upgrade) then
		local artifact = upgradeCandidate(profile)
		if artifact then
			-- The player picks which weapon; the guide lights the grid until they do (GDD §4.7).
			return with(Config.Upgrade, { Description = "Pick a weapon, then upgrade it." })
		end
	end
	if unlocks.FortressTree and facts.Roll and facts.Tree then
		for _, entry in FORGE_UPGRADES do
			if available(entry.Lesson) and FortressTree.FacilityLevel(profile.FortressTree, entry.Facility) == 0
				and FortressTree.CanUnlock(profile.FortressTree, entry.Node, profile.Currencies.Gold, profile.HighestClearedFloor or 0, unlocks) then
				return with(entry.Lesson, { Control = entry.Node })
			end
		end
	end
	if unlocks.Facilities and spareHero(profile, now) then
		for _, lesson in OTHER_FACILITIES do
			if available(lesson) and staffable(profile, lesson) then return lesson end
		end
	end
	if unlocks.Forge and available(Config.Sell) and Capacity.ArtifactCount(profile) >= Capacity.ArtifactCap(profile.FortressTree) - SELL_MARGIN then
		return Config.Sell
	end
	if facts.Roll and available(Config.Reforge) and canReforge(profile) then return Config.Reforge end
	-- Nothing else to do: climb to the first Biome Boss.
	local cleared = profile.HighestClearedFloor or 0
	if facts.Clear and context.Ready and cleared < FIRST_BIOME_BOSS and available(Config.Ascend) then
		local nextFloor = cleared + 1
		return with(Config.Ascend, {
			Description = if nextFloor == FIRST_BIOME_BOSS then "Beat the Biome Boss on Floor 5." else `Clear Floor {nextFloor}.`,
		})
	end
	return nil
end

-- The lesson to show, marked with its place in the player's chain (Core, Index, Total).
function GuideLessons.Select(profile: any, context: Context): Lesson?
	local lesson = selectLesson(profile, context)
	if not lesson then return nil end
	local chainId = context.Chain or "v3"
	local index, total = Config.Position(chainId, lesson.Id)
	local marked: any = with(lesson, { Core = index ~= nil, Total = total })
	if index then
		-- Steps can finish out of chain order (Return happens on the first trip home, before the Rival
		-- lesson), so the number counts the steps behind this one: those earlier in the chain plus
		-- those already done. The counter then never goes back down when a later step finished first.
		local behind = 0
		for position, id in Config.Chains[chainId] or Config.Chains.v3 do
			if position < index or (position > index and profile.Onboarding.Guide.Facts[id]) then behind += 1 end
		end
		index = math.min(behind + 1, total)
	end
	marked.Index = index
	marked.Reward = Config.RewardFor(chainId, lesson.Id) -- a chain can move a lesson's reward
	return marked
end

-- The weapon type a first Forge roll should produce: one a squad hero can hold (a hero with no
-- weapon first), so the "Equip the weapon" step that follows always has something to equip.
function GuideLessons.StarterWeaponType(profile: any): string?
	local fallback: string? = nil
	local slots: { { Slot: number, Hero: any } } = {}
	for _, hero in profile.Heroes do
		local slot = tonumber(string.match(hero.Assignment or "", "^SQUAD_SLOT_(%d+)$"))
		if slot then table.insert(slots, { Slot = slot, Hero = hero }) end
	end
	table.sort(slots, function(a, b) return a.Slot < b.Slot end)
	for _, entry in slots do
		local allowed = ArtifactCatalog.ArchetypeRestrictions[entry.Hero.Archetype]
		local weaponType = allowed and allowed[1]
		if weaponType then
			if not entry.Hero.EquippedArtifactUUID then return weaponType end
			fallback = fallback or weaponType
		end
	end
	return fallback
end

return GuideLessons
