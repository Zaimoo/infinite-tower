--!strict
-- ServerScriptService/Core/OnboardingService.luau
-- Server owner of profile.Onboarding and profile.Unlocks (Phase 4 §2.2). Gameplay handlers call
-- Report(player, event) after an authoritative success; locked systems are checked with IsUnlocked.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuideConfig = require(ReplicatedStorage.Shared.Config.GuideConfig)
local ArtifactCatalog = require(ReplicatedStorage.Shared.Config.ArtifactCatalog)
local Onboarding = require(ReplicatedStorage.Shared.Util.Onboarding)
local OnboardingFunnel = require(ReplicatedStorage.Shared.Util.OnboardingFunnel)
local GuideLessons = require(script.Parent.GuideLessons)

export type Dependencies = {
	GetProfile: (Player) -> any,
	SendToast: (Player, string, string?) -> (),
	SyncProfile: (Player) -> (),
	SyncLight: (Player) -> (),
	SyncRemote: RemoteEvent,
	PitLesson: (any, boolean, boolean) -> string?,
}

local OnboardingService = {}
local deps: Dependencies? = nil
local latest: { [Player]: any } = {}
local lastRequest: { [Player]: number } = {}
local sessionStarted: { [Player]: number } = {}
local offered: { [Player]: { [string]: boolean } } = {}
local clearedThisTrip: { [Player]: boolean } = {}
local dispatchInvitation: { [Player]: number } = {} -- expiration of the optional prompt
local armPending: { [Player]: boolean } = {}
local ARM_LOOKUP_ATTEMPTS = 3

-- Analytics never reach Creator Hub from Studio. Set the Workspace attribute
-- DebugOnboardingTelemetry to print them to Output instead (playtest timing checks).
local function studioDebug(player: Player, event: string, label: string, detail: string, value: number?): boolean
	if not RunService:IsStudio() then return false end
	if workspace:GetAttribute("DebugOnboardingTelemetry") == true then
		print(string.format("[Onboarding] %s %s %s %s = %s", player.Name, event, label, detail, tostring(value or 1)))
	end
	return true
end

local function telemetry(player: Player, event: string, label: string, version: string, value: number?)
	if studioDebug(player, event, label, version, value) then return end
	task.defer(function()
		if player.Parent ~= Players then return end
		pcall(AnalyticsService.LogCustomEvent, AnalyticsService, player, event, value or 1, {
			[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = label,
			[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = version,
		})
	end)
end

-- The experiment arm a profile plays (GuideConfig.Arms).
function OnboardingService.ArmOf(profile: any): string
	local arm = profile.Onboarding and profile.Onboarding.Arm
	return if type(arm) == "string" and GuideConfig.Arms[arm] then arm else GuideConfig.DefaultArm
end

-- Kept for backwards compatibility; the first ten-pull Superior (Aeli) guarantee was removed.
function OnboardingService.ShowcaseFirstPull(_profile: any): boolean
	return false
end

-- One-time first-session moments (first-session-and-social-plan.md A5): true the first time `fact`
-- is claimed by a profile in an arm that frames them (FrameUltimate). Both moments come before the
-- first Floor 1 clear, so a Master who has cleared it never gets them. The fact is a guide fact,
-- saved with the profile, so it needs no migration.
function OnboardingService.ClaimMoment(player: Player, fact: string): boolean
	local d = deps
	local profile = d and d.GetProfile(player)
	local guide = profile and profile.Onboarding and profile.Onboarding.Guide
	if not guide or not guide.Enabled or guide.Facts[fact] then return false end
	if (profile.HighestClearedFloor or 0) >= 1 then return false end
	-- The Overdrive hint teaches a control every Master needs; only framing the first Ultimate is an
	-- experiment (FrameUltimate).
	if fact ~= "WhistleHint" and not GuideConfig.Arms[OnboardingService.ArmOf(profile)].FrameUltimate then return false end
	guide.Facts[fact] = true
	return true
end

-- The Rival Master lesson is due (A7): the arm has it, Floor 1 is cleared, nothing stolen yet.
function OnboardingService.RivalLessonDue(profile: any): boolean
	local guide = profile.Onboarding and profile.Onboarding.Guide
	if not guide or not guide.Enabled or guide.Facts.Steal or not guide.Facts.Clear then return false end
	return GuideConfig.Arms[OnboardingService.ArmOf(profile)].Rival == true
end

-- The guide chain a profile plays ("v3" control, "v4", "v5"), from its arm.
function OnboardingService.ChainOf(profile: any): string
	return GuideConfig.Arms[OnboardingService.ArmOf(profile)].Chain
end

-- First-session funnel (OnboardingFunnel, GDD §4.7): logs every funnel step up to `name` once per
-- profile, plus the seconds from first join to this milestone. Only profiles created after the
-- funnel shipped have a first-join time, so older players never enter first-session metrics.
local function milestone(player: Player, profile: any, name: string)
	local state = profile.Onboarding
	local joined = state and state.FirstJoinAt
	if type(joined) ~= "number" or joined <= 0 then return end
	local steps = OnboardingFunnel.StepsToLog(state.Funnel or 0, name)
	if #steps == 0 then return end
	state.Funnel = steps[#steps]
	local arm = OnboardingService.ArmOf(profile)
	local seconds = math.max(0, os.time() - joined)
	if studioDebug(player, "OnboardingMilestone", name, arm, seconds) then return end
	task.defer(function()
		if player.Parent ~= Players then return end
		for _, step in steps do
			pcall(AnalyticsService.LogOnboardingFunnelStepEvent, AnalyticsService, player, step, OnboardingFunnel.Milestones[step])
		end
		pcall(AnalyticsService.LogCustomEvent, AnalyticsService, player, "OnboardingMilestone", seconds, {
			[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = name,
			[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = arm,
		})
	end)
end

-- For milestones that are not guide events (an Ultimate, a relic pickup, a theft, a duel).
function OnboardingService.Milestone(player: Player, name: string)
	local d = deps
	local profile = d and d.GetProfile(player)
	if profile and profile.Onboarding then milestone(player, profile, name) end
end

-- Picks a new profile's arm once: the Studio override (Workspace attribute OnboardingArmForce),
-- else the player's "OnboardingArm" experience config value, else GuideConfig.DefaultArm.
local function assignArm(player: Player, profile: any)
	local state = profile.Onboarding
	if state.Arm ~= nil or armPending[player] or type(state.FirstJoinAt) ~= "number" or state.FirstJoinAt <= 0 then return end
	armPending[player] = true
	task.spawn(function()
		local arm: any = if RunService:IsStudio() then workspace:GetAttribute("OnboardingArmForce") else nil
		local source = if arm ~= nil then "force" else "fallback"
		-- A failed lookup is retried: saving the default on one hiccup would put every failure in one arm.
		local attempt = 0
		while arm == nil and attempt < ARM_LOOKUP_ATTEMPTS and player.Parent == Players do
			attempt += 1
			local ok, config = pcall(function()
				return (game:GetService("ConfigService") :: any):GetConfigForPlayerAsync(player)
			end)
			if ok and config then
				local got, value = pcall(function() return config:GetValue("OnboardingArm") end)
				if got then arm, source = value, "config" end
				break
			end
			if attempt < ARM_LOOKUP_ATTEMPTS then task.wait(2 * attempt) end
		end
		armPending[player] = nil
		local d = deps
		if player.Parent ~= Players or d == nil or d.GetProfile(player) ~= profile or state.Arm ~= nil then return end
		local picked = if type(arm) == "string" and GuideConfig.Arms[arm] then arm else GuideConfig.DefaultArm
		-- Until the lookup answers, the player plays the default arm. Once they have summoned under it
		-- (the showcase ten-pull is arm-specific), moving them would change arms mid-onboarding: keep it.
		local guide = state.Guide
		if picked ~= GuideConfig.DefaultArm and guide and guide.Facts.Summon then
			picked, source = GuideConfig.DefaultArm, "late"
		end
		state.Arm = picked
		telemetry(player, "OnboardingArm", state.Arm, source)
		OnboardingService.Push(player, true)
	end)
end

-- Human-readable hint for each gated system, shown when a locked action is rejected.
local LOCK_HINTS: { [string]: string } = {
	Squad = "Summon a hero first",
	Tower = "Set your squad first",
	Forge = "Clear Floor 1 first",
	Facilities = "Upgrade a weapon first",
	FortressTree = "Upgrade a weapon first",
	Pit = "Staff a facility first",
	TowerFloor5 = "Level a hero in The Pit first",
}

function OnboardingService.Init(dependencies: Dependencies)
	deps = dependencies
	dependencies.SyncRemote.OnServerEvent:Connect(function(player: Player, action: any, id: any)
		local now = os.clock()
		if now - (lastRequest[player] or -math.huge) < 0.35 then return end
		lastRequest[player] = now
		local profile = dependencies.GetProfile(player)
		if not profile then return end
		local guide = profile.Onboarding.Guide
		if action == "Refresh" then
			OnboardingService.Push(player, true)
		elseif guide and guide.Enabled and action == "Skip" then
			dispatchInvitation[player] = nil
			-- Leave the tutorial: every core lesson counts as seen (no rewards) and nothing stays locked.
			local chainId = OnboardingService.ChainOf(profile)
			for _, lessonId in GuideConfig.Chains[chainId] do
				if not guide.Facts[lessonId] then
					guide.Facts[lessonId] = true
					telemetry(player, "GuideSkipped", lessonId, chainId)
				end
			end
			guide.Facts.Ready = true
			if chainId == "v5" then
				guide.Facts.Climb = true
				guide.Facts.Haul = true
			end
			OnboardingService.Push(player, true)
			dependencies.SyncProfile(player)
		elseif guide and guide.Enabled and action == "Snooze" and type(id) == "string"
			and latest[player] and latest[player].Step and latest[player].Step.Id == id
			and not latest[player].Step.Core then -- the core chain cannot be put off
			if id == "SendSquad" then dispatchInvitation[player] = nil end
			guide.Snoozed[id] = os.time() + 900
			telemetry(player, "GuideSnoozed", id, "v2")
			OnboardingService.Push(player)
		elseif guide and guide.Enabled and action == "Resume" then
			table.clear(guide.Snoozed)
			OnboardingService.Push(player, true)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		latest[player] = nil
		lastRequest[player] = nil
		sessionStarted[player] = nil
		offered[player] = nil
		clearedThisTrip[player] = nil
		dispatchInvitation[player] = nil
		armPending[player] = nil
	end)
	-- Ready heroes can recover and raids can open without a profile transaction.
	task.spawn(function()
		while true do
			task.wait(3)
			for _, player in Players:GetPlayers() do
				local profile = dependencies.GetProfile(player)
				if profile and profile.Onboarding.Guide and profile.Onboarding.Guide.Enabled then
					OnboardingService.Push(player)
				end
			end
		end
	end)
end

function OnboardingService.EnsureState(profile: any)
	if type(profile.Onboarding) ~= "table" then
		profile.Onboarding = Onboarding.NewState()
	end
	if type(profile.Unlocks) ~= "table" then
		profile.Unlocks = { Summon = true }
	end
	-- Profiles from before the first-session funnel have no first-join time: 0 keeps them out of it.
	if type(profile.Onboarding.FirstJoinAt) ~= "number" then profile.Onboarding.FirstJoinAt = 0 end
	local guide = Onboarding.EnsureGuide(profile.Onboarding)
	-- Profiles saved before `Seeded` existed ran the seeding below when Enabled was first set.
	if guide.Seeded == nil then guide.Seeded = guide.Enabled ~= nil end
	-- OnboardingV2 = false is an emergency switch, so it is read on every load rather than saved:
	-- a profile created while it was off used to stay on the old quest chain for good.
	guide.Enabled = workspace:GetAttribute("OnboardingV2") ~= false
	if not guide.Seeded then
		guide.Seeded = true
		-- Progress from an older build is evidence for access and lesson placement, not a payout.
		if (profile.HighestClearedFloor or 0) >= 1 or (profile.MaxFloorReached or 0) >= 2 then
			guide.Facts.Ready = true
			guide.Facts.Visit = true
			guide.Facts.Clear = true
			guide.Facts.Return = true
		end
		local completed = profile.Onboarding.CompletedSteps
		guide.Facts.Summon = completed.step_summon
		guide.Facts.Upgrade = completed.step_forge
		guide.Facts.Tree = completed.step_tree
		for _, facility in { "GuardPost", "Market", "TrainingGrounds", "GodsBlessing" } do
			local data = profile.Facilities and profile.Facilities[facility]
			if data and #(data.AssignedHeroUUIDs or {}) > 0 then guide.Facts[facility] = true end
		end
		if profile.Raid and (profile.Raid.Participations or 0) > 0 then guide.Facts.Raid = true end
	end
	local guideVersion = (guide :: any).Version or 0
	if guide.Enabled and guideVersion < 3 then
		-- Linear chain (v3): credit what an existing player has plainly already done, so only the
		-- lessons they never met are played. Runs once per profile.
		(guide :: any).Version = 3
		local facts = guide.Facts
		local cleared = facts.Clear or (profile.HighestClearedFloor or 0) >= 1 or (profile.MaxFloorReached or 0) >= 2
		if cleared then
			facts.Summon = true
			facts.Squad = true
			-- They had every system before the chain existed: keep it that way.
			profile.Unlocks.Forge, profile.Unlocks.Facilities, profile.Unlocks.FortressTree, profile.Unlocks.Pit = true, true, true, true
			if facts.Upgrade or facts.Equip then facts.Roll = true end
			for _, hero in profile.Heroes or {} do
				if string.match(hero.Assignment or "", "^SQUAD_SLOT_%d+$") and hero.EquippedArtifactUUID then
					facts.Roll, facts.Equip = true, true
				end
			end
		end
	end
	if guide.Enabled and ((guide :: any).Version or 0) < 4 then
		-- v4 chain (limited banner, core Bank step): a player past Floor 1 has met both moments
		-- already. Credited lessons pay nothing. Runs once per profile.
		(guide :: any).Version = 4
		local facts = guide.Facts
		if facts.Clear or (profile.HighestClearedFloor or 0) >= 1 or (profile.MaxFloorReached or 0) >= 2 then
			facts.Limited = true
			facts.Bank = true
		end
	end
	if guide.Enabled and ((guide :: any).Version or 0) < 5 then
		-- v5 chain (the Rival Master lesson): a player past Floor 2 has met relics and bounties
		-- already. Credited lessons pay nothing. Runs once per profile.
		(guide :: any).Version = 5
		if (profile.HighestClearedFloor or 0) >= 2 then
			guide.Facts.Steal, guide.Facts.Duel, guide.Facts.Haul, guide.Facts.Climb = true, true, true, true
		end
	end
	if guide.Enabled then Onboarding.UpdateAccess(profile, Onboarding.HasReadySquad(profile, os.time()), guide.Facts) end
end

-- The weapon type the player's first Forge roll is steered to (nil once that lesson is done).
function OnboardingService.StarterWeaponType(player: Player): string?
	local d = deps
	local profile = d and d.GetProfile(player)
	if not profile then return nil end
	local guide = profile.Onboarding and profile.Onboarding.Guide
	if not guide or not guide.Enabled or guide.Facts.Roll then return nil end
	return GuideLessons.StarterWeaponType(profile)
end

function OnboardingService.IsUnlocked(player: Player, key: string): boolean
	local d = deps
	local profile = d and d.GetProfile(player)
	if profile and key == "Tower" and profile.Onboarding.Guide and profile.Onboarding.Guide.Enabled then
		Onboarding.UpdateAccess(profile, Onboarding.HasReadySquad(profile, os.time()), profile.Onboarding.Guide.Facts)
	end
	return profile ~= nil and Onboarding.IsUnlocked(profile.Unlocks, key)
end

local V2_LOCK_HINTS: { [string]: string } = {
	Tower = "Place a rested hero in Squad",
	TowerFloor5 = "Clear Floor 4 first",
	Forge = "Clear Floor 1 first",
	Facilities = "Forge your first weapon",
	FortressTree = "Forge your first weapon",
	Pit = "Forge your first weapon",
}

function OnboardingService.LockedMessage(key: string, player: Player?): string
	local d = deps
	local profile = d and player and d.GetProfile(player)
	if profile and profile.Onboarding.Guide and profile.Onboarding.Guide.Enabled and V2_LOCK_HINTS[key] then
		return V2_LOCK_HINTS[key]
	end
	return LOCK_HINTS[key] or "Not unlocked yet"
end

-- Rejects with a toast when `key` is locked. Returns true when the action may proceed.
function OnboardingService.Require(player: Player, key: string): boolean
	if OnboardingService.IsUnlocked(player, key) then
		return true
	end
	local d = deps
	if d then
		d.SendToast(player, "Locked|" .. OnboardingService.LockedMessage(key, player), "WARN")
	end
	return false
end

local function mark(player: Player, facts: { [string]: boolean }, id: string, version: string): boolean
	if facts[id] then return false end
	facts[id] = true
	telemetry(player, "GuideCompleted", id, version)
	local started = sessionStarted[player]
	if started and (id == "Visit" or id == "Clear" or id == "Return") then
		telemetry(player, "GuideTimeFromJoin", id, version, os.clock() - started)
	end
	return true
end

-- Another Master on `floor` carries a public bounty (CombatSimulation puts the Claim Bounty prompt on
-- their root only then: a Rival lesson's training theft has none).
local function bountyOnFloor(player: Player, floor: number): boolean
	for _, other in Players:GetPlayers() do
		local char = other ~= player and other.Character
		if char and char:GetAttribute("TowerFloorId") == floor and char:GetAttribute("IsLootThief") == true then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root and root:FindFirstChild("BountyPrompt") then return true end
		end
	end
	return false
end

-- v5: the Duel step needs the Rival lesson's duel. With "Steal" done and no lesson running (the player
-- left mid-lesson, or stole from a real Master instead), nothing can ever complete it: credit it, so its
-- reward is not lost and the step is not open for good.
local function settleDuelStep(player: Player, profile: any)
	local guide = profile.Onboarding.Guide
	if not guide.Enabled or not guide.Facts.Steal or guide.Facts.Duel then return end
	if not GuideConfig.Arms[OnboardingService.ArmOf(profile)].Rival then return end
	local rivalLesson, combat = _G.RivalLesson, _G.CombatSimulation
	if rivalLesson and rivalLesson.Active and rivalLesson.Active(player) then return end
	if combat and combat.IsInDuel and combat.IsInDuel(player) then return end
	task.defer(OnboardingService.Report, player, "DuelLesson")
end

function OnboardingService.Push(player: Player, force: boolean?)
	local d = deps
	local profile = d and d.GetProfile(player)
	if not d or not profile then return end
	OnboardingService.EnsureState(profile)
	local guide = profile.Onboarding.Guide
	local now = os.time()
	sessionStarted[player] = sessionStarted[player] or os.clock()
	milestone(player, profile, "Joined")
	assignArm(player, profile)
	local chainId = OnboardingService.ChainOf(profile)
	local version = if guide.Enabled then chainId else "legacy"
	local ready = Onboarding.HasReadySquad(profile, now)
	mark(player, guide.Facts, "Bootstrap", version)
	if ready then mark(player, guide.Facts, "Ready", version) end
	settleDuelStep(player, profile)
	local step: any
	if guide.Enabled then
		local character = player.Character
		local floor = if character then (character:GetAttribute("TowerFloorId") :: number? or 0) else 0
		local carrying = character ~= nil and character:GetAttribute("CarryingRelic") ~= nil
		local combat = _G.CombatSimulation
		local raid = _G.RaidService
		local relics = _G.RelicService
		local rivalLesson = _G.RivalLesson
		step = GuideLessons.Select(profile, {
			Chain = chainId,
			OwnRelic = floor > 0 and not carrying and relics ~= nil and relics.HasOwnRelicOnFloor ~= nil and relics.HasOwnRelicOnFloor(player),
			RivalRelic = rivalLesson ~= nil and rivalLesson.RelicWaiting(player),
			RivalActive = rivalLesson ~= nil and rivalLesson.Hunting(player),
			RivalPhase = if rivalLesson and rivalLesson.Phase then rivalLesson.Phase(player) else nil,
			RivalSoon = if rivalLesson and rivalLesson.CanStart then rivalLesson.CanStart(player) else nil,
			Floor = floor,
			Carrying = carrying,
			CarryingStolen = carrying and relics ~= nil and relics.IsCarryingStolenRelic ~= nil and relics.IsCarryingStolenRelic(player),
			Wiped = floor > 0 and character ~= nil and character:GetAttribute("SquadWiped") == true,
			BountyNearby = floor > 0 and floor <= 50 and bountyOnFloor(player, floor),
			TravelSealed = carrying and floor > 0 and combat ~= nil and combat.IsBossLocked ~= nil and combat.IsBossLocked(player, floor),
			Ready = ready,
			DispatchInvitation = (dispatchInvitation[player] or 0) > now,
			CanRaid = raid ~= nil and raid.CanGuide ~= nil and not guide.Facts.Raid and raid.CanGuide(player),
			Now = now,
			PitLesson = d.PitLesson,
		})
	else
		local legacy = Onboarding.ActiveStep(profile.Onboarding)
		step = legacy and {
			Id = legacy.Id,
			Index = profile.Onboarding.StepIndex,
			Total = #Onboarding.Steps,
			Title = legacy.Title,
			Description = legacy.Description,
			Progress = profile.Onboarding.StepProgress,
			TargetCount = legacy.TargetCount,
			Reward = legacy.Reward,
		} or nil
	end
	local previous = latest[player]
	local old = previous and previous.Step
	local same = old == nil and step == nil or old and step and old.Id == step.Id
		and old.Description == step.Description and old.Control == step.Control and old.Progress == step.Progress
	if previous and same and not force then return end
	if step then
		if step.Id == "SendSquad" then guide.Facts.DispatchInvited = true end
		local seen = offered[player] or {}
		offered[player] = seen
		if not seen[step.Id] then
			seen[step.Id] = true
			telemetry(player, "GuideOffered", step.Id, version)
		end
	end
	local message = { Step = step, V2 = guide.Enabled, Revision = if previous then previous.Revision + 1 else 1 }
	latest[player] = message
	d.SyncRemote:FireClient(player, message)
end

local GUIDE_EVENTS: { [string]: string } = {
	HeroSummoned = "Summon", LimitedSummoned = "Limited", SquadDeployed = "Squad",
	OverdriveUsed = "Overdrive", RecallUsed = "Recall",
	RelicStolen = "Steal", DuelWon = "Duel", DuelLesson = "Duel", ArtifactSummoned = "Roll", ArtifactUpgraded = "Upgrade",
	ArtifactEquipped = "Equip", TreeNodeUnlocked = "Tree", RelicBanked = "Bank", RaidEntered = "Raid",
	BountyChallenged = "Hunt", ArtifactsSold = "Sell", ArtifactReforged = "Reforge",
}
local PIT_EVENTS: { [string]: string } = { SYNTHESIS = "Synthesis", PROMOTION = "Promotion" }
-- Fortress Tree branches whose node completes an Open Forge lesson (once the core Tree step is done).
local FORGE_TREE_LESSONS: { [string]: string } = { ForgePedestals = "Pedestal", ForgeLuck = "RollLuck", Squad = "Banner" }
local WORKERS: { [string]: boolean } = { GuardPost = true, Market = true, TrainingGrounds = true, GodsBlessing = true }
-- Rewards are paid once per lesson. Lessons that replaced a step of the old quest chain share its
-- CompletedSteps key, so a reward paid under the old chain is not paid again.
local LEGACY_STEP: { [string]: string } = {
	Summon = "step_summon", Clear = "step_floor1", Upgrade = "step_forge", GuardPost = "step_facilities",
	Synthesis = "step_pit", Tree = "step_tree",
}

function OnboardingService.Report(player: Player, eventName: string, detail: (string | number)?)
	local d = deps
	local profile = d and d.GetProfile(player)
	if not d or not profile then return end
	OnboardingService.EnsureState(profile)
	for _, name in OnboardingFunnel.FromEvent(eventName, detail) do milestone(player, profile, name) end
	local guide = profile.Onboarding.Guide
	if eventName == "SquadStationed" then
		dispatchInvitation[player] = nil
		local version = OnboardingService.ChainOf(profile)
		if not guide.Facts.SendSquad then
			mark(player, guide.Facts, "SendSquad", version)
		elseif not guide.Facts.DispatchedAgain then
			mark(player, guide.Facts, "DispatchedAgain", version)
		end
		OnboardingService.Push(player)
		return
	elseif eventName == "FloorCleared" and not guide.Facts.DispatchInvited and not guide.Facts.SendSquad then
		clearedThisTrip[player] = true
	elseif eventName == "TowerReturned" then
		if clearedThisTrip[player] and detail == nil and not guide.Facts.DispatchInvited and not guide.Facts.SendSquad
			and Onboarding.HasReadySquad(profile, os.time()) then
			dispatchInvitation[player] = os.time() + 30
		end
		clearedThisTrip[player] = nil
	elseif eventName == "ArtifactSummoned" or eventName == "FloorVisited" or eventName == "RaidEntered" then
		dispatchInvitation[player] = nil
	end
	local completed: any
	local completedTitle: string?
	local reward: { Gold: number?, Gems: number? }? = nil
	local id = GUIDE_EVENTS[eventName]
	if eventName == "FloorCleared" and detail == 1 then id = "Clear" end
	if eventName == "FloorVisited" and detail == 1 then id = "Visit" end
	-- Reaching Floor 2 is what "Climb to Floor 2" asks (it was never marked, so it came back on every Floor 1 visit).
	if eventName == "FloorVisited" and type(detail) == "number" and detail >= 2 and detail <= 50 then id = "Climb" end
	if eventName == "FloorCleared" and type(detail) == "number" and detail >= 5 and detail <= 50 then id = "Ascend" end
	if eventName == "TowerReturned" and guide.Facts.Clear then id = "Return" end
	if eventName == "PitUsed" and type(detail) == "string" then id = PIT_EVENTS[detail] end
	if eventName == "TreeNodeUnlocked" and guide.Facts.Tree and type(detail) == "string" and FORGE_TREE_LESSONS[detail] then
		id = FORGE_TREE_LESSONS[detail]
	end
	-- A stolen (or duel-won) relic banked after the first bank completes the Haul lesson.
	-- Once Bank and Duel are both done, banking any relic also closes Haul so it cannot linger
	-- if the Rival's relic was dropped, lost, or skipped before banking.
	if eventName == "RelicBanked" and guide.Facts.Bank and (detail == "Stolen" or guide.Facts.Duel) then id = "Haul" end
	if eventName == "FacilityAssigned" and type(detail) == "string" and WORKERS[detail] then id = detail end
	local chainId = OnboardingService.ChainOf(profile)
	local version = if guide.Enabled then chainId else "legacy"
	local first = id ~= nil and mark(player, guide.Facts, id, version)
	-- Banking a stolen relic after the Rival duel satisfies Haul as well, even if Bank was not done yet.
	if eventName == "RelicBanked" and id == "Bank" and detail == "Stolen" and guide.Facts.Duel then
		mark(player, guide.Facts, "Haul", version)
	end
	if guide.Enabled then
		if not id or not first then
			OnboardingService.Push(player)
			return
		end
		if id == "Overdrive" or id == "Recall" then
			-- Only a guide fact changed. Keep the combat squad in its current whistle state.
			d.SyncLight(player)
			OnboardingService.Push(player)
			return
		end
		local lesson = (GuideConfig :: any)[id]
		local key = LEGACY_STEP[id] or ("guide_" .. id)
		local lessonReward = GuideConfig.RewardFor(chainId, id)
		if lesson and lessonReward and not profile.Onboarding.CompletedSteps[key] then
			profile.Onboarding.CompletedSteps[key] = true
			completed, completedTitle = lesson, lesson.Title
			reward = table.clone(lessonReward)
			if id == "Clear" then
				-- The next lesson is buying a forged weapon: make sure the Gold for a starter pedestal is there.
				local short = ArtifactCatalog.RarityStandardPedestalCost[1] - (profile.Currencies.Gold or 0)
				reward.Gold = math.max(reward.Gold or 0, short)
			end
		end
		-- A finished lesson can open the next system.
		Onboarding.UpdateAccess(profile, Onboarding.HasReadySquad(profile, os.time()), guide.Facts)
		if not completed then
			OnboardingService.Push(player)
			d.SyncProfile(player)
			return
		end
	else
		if eventName == "FloorCleared" and detail ~= 1 then return end
		completed = Onboarding.Report(profile.Onboarding, profile.Unlocks, eventName)
		if completed then
			telemetry(player, "GuideCompleted", completed.Id, "legacy")
			reward = completed.Reward
		end
	end
	if not completed then return end
	local parts = {}
	if reward then
		if reward.Gold then
			profile.Currencies.Gold += reward.Gold
			table.insert(parts, string.format("+%d Gold", reward.Gold))
		end
		if reward.Gems then
			profile.Currencies.Gems += reward.Gems
			table.insert(parts, string.format("+%d Gems", reward.Gems))
		end
	end
	local detailLine = if #parts > 0 then "|" .. table.concat(parts, " · ") else ""
	d.SendToast(player, (completedTitle or completed.Title) .. detailLine, "SUCCESS")
	d.SyncProfile(player)
	OnboardingService.Push(player)
end

-- Studio prototype helper: open every system and finish the quest chain.
function OnboardingService.UnlockAll(player: Player)
	local d = deps
	local profile = d and d.GetProfile(player)
	if not d or not profile then return end
	OnboardingService.EnsureState(profile)
	for _, step in Onboarding.Steps do
		for _, key in step.Unlocks do
			profile.Unlocks[key] = true
		end
		profile.Onboarding.CompletedSteps[step.Id] = true
	end
	profile.Onboarding.StepIndex = #Onboarding.Steps + 1
	profile.Onboarding.StepProgress = 0
	for _, lesson in GuideConfig.Ordered do profile.Onboarding.Guide.Facts[lesson.Id] = true end
	profile.Onboarding.Guide.Facts.Ready = true
	profile.Unlocks.Facilities, profile.Unlocks.FortressTree, profile.Unlocks.Pit = true, true, true
	OnboardingService.Push(player)
end

return OnboardingService
