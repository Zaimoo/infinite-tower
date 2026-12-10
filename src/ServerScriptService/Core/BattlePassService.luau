--!strict
-- ServerScriptService/Core/BattlePassService.luau
-- Server owner of profile.BattlePass (GDD §4.9). The rules are pure (Shared/Util/BattlePassRules);
-- this module adds the clock, the remote, the rate limit, XP grants from gameplay and the season
-- rollover.
--
-- Remote (ReplicatedStorage.Remotes.BattlePassRemotes):
--   BattlePassRequest (RemoteFunction): action "CLAIM" (track "Free" | "Premium", level) or
--       "CLAIM_ALL"; "CLAIM_CHESTS" (PassV3 Bonus Chests); "QUEST_CLAIM" (quest id) or "QUEST_CLAIM_ALL" for quest XP. Returns
--       { Ok, Message }. The state itself reaches the client in the profile
--       sync (profile.BattlePass).
-- Premium is unlocked only by ShopService, from a granted Robux receipt (UnlockPremium). In Studio
-- the action "DEV_UNLOCK" does the same so the premium row can be play-tested without a product.
--
-- The client only sends requests; seasons use the server clock (os.time, UTC).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.BattlePassConfig)
local BattlePassRules = require(ReplicatedStorage.Shared.Util.BattlePassRules)
local RewardRules = require(ReplicatedStorage.Shared.Util.RewardRules)
local EconomyTuning = require(ReplicatedStorage.Shared.Config.EconomyTuning)
local FrontierIncome = require(ReplicatedStorage.Shared.Util.FrontierIncome)

export type Dependencies = {
	GetProfile: (Player) -> any,
	SendToast: (Player, string, string?) -> (),
	SyncProfile: (Player) -> (), -- progression-only sync: balances changed, the squad did not
	XpMultiplier: (Player) -> number, -- Pass XP Potion
	-- Pass heroes (Reward.Heroes): room left under the roster cap, and a grant that adds new 1★ heroes (past the
	-- cap when it must: the season rollover never drops a hero). Returns the display names added.
	HeroSpace: (Player) -> number,
	GrantHeroes: (Player, { string }) -> { string },
}

local BattlePassService = {}
local deps: Dependencies? = nil

local SEASON_CHECK = 5
local MAX_REQUESTS_PER_SECOND = 4

local recentRequests: { [Player]: { number } } = {}

local function allowRequest(player: Player): boolean
	local now = os.clock()
	local kept = {}
	for _, t in recentRequests[player] or {} do
		if now - t < 1 then table.insert(kept, t) end
	end
	local allowed = #kept < MAX_REQUESTS_PER_SECOND
	if allowed then table.insert(kept, now) end
	recentRequests[player] = kept
	return allowed
end

-- A pass reward with its income minutes (PassV3 rows) turned into Gold at the Master's frontier rate.
local function resolve(profile: any, reward: BattlePassRules.Reward): BattlePassRules.Reward
	return RewardRules.Resolve(reward, FrontierIncome.GoldPerMinute(profile.HighestClearedFloor))
end

-- Pays a resolved reward: balances through RewardRules, heroes through the server's grant.
local function pay(player: Player, profile: any, reward: BattlePassRules.Reward)
	RewardRules.Grant(profile, reward)
	local d = deps
	if d and reward.Heroes and #reward.Heroes > 0 then
		d.GrantHeroes(player, reward.Heroes)
	end
end

-- Moves the profile to the current season. A finished season's unlocked, unclaimed rewards are
-- granted here, in the same step that resets the track, so they are paid exactly once.
local function rollover(player: Player, profile: any, state: BattlePassRules.State, now: number)
	local owed = BattlePassRules.Rollover(state, now)
	if not owed then return end
	local d = deps
	if #owed > 0 then
		local reward = resolve(profile, RewardRules.Merge(owed))
		pay(player, profile, reward)
		if d then d.SendToast(player, "Season ended|Unclaimed rewards delivered: " .. RewardRules.Describe(reward), "SUCCESS") end
	end
	if d then
		d.SendToast(player, "Battle Pass|" .. BattlePassRules.SeasonName(state.Season) .. " has begun", "INFO")
		d.SyncProfile(player)
	end
end

-- Quest XP with the Pass XP Potion applied.
local function boosted(player: Player, xp: number): number
	local d = deps
	return math.round(xp * (if d then d.XpMultiplier(player) else 1))
end

local function current(player: Player): (any, BattlePassRules.State?)
	local d = deps
	local profile = d and d.GetProfile(player)
	if not profile then return nil, nil end
	local now = os.time()
	local state = BattlePassRules.EnsureState(profile, now)
	-- Quests reset before the season does: XP from finished quests of the day or week that just
	-- ended lands in the season it was earned in.
	local questsReset, owedXp = BattlePassRules.QuestReset(state, now)
	if owedXp > 0 then
		local xp = boosted(player, owedXp)
		BattlePassRules.AddXp(state, xp)
		if d then d.SendToast(player, string.format("Quests reset|+%d Battle Pass XP from finished quests", xp), "SUCCESS") end
	end
	rollover(player, profile, state, now)
	if questsReset and d then d.SyncProfile(player) end
	return profile, state
end

-- Counts an action towards the quests that track `metric`. Returns true when one finished.
local function recordQuests(player: Player, state: BattlePassRules.State, metric: string, count: number): boolean
	local finished = BattlePassRules.QuestRecord(state, metric, count)
	local d = deps
	if d then
		for _, quest in finished do
			d.SendToast(player, string.format("Quest complete|%s · +%d XP to claim", quest.Text, BattlePassRules.QuestXp(quest)), "SUCCESS")
		end
	end
	return #finished > 0
end

-- Old saves gain profile.BattlePass here too (ProfileMigrations v11 also adds it).
function BattlePassService.EnsureState(profile: any)
	BattlePassRules.EnsureState(profile, os.time())
end

-- Battle Pass XP for a gameplay action (a key of BattlePassConfig.Xp). The caller syncs the profile
-- as part of its own reward; a level-up syncs here so the rail badge appears at once.
-- Returns the Pass XP actually added (after the daily combat soft cap), 0 when none.
function BattlePassService.AddXp(player: Player, source: string, count: number?): number
	local base = BattlePassRules.XpFor(source)
	local d = deps
	if not base or not d then return 0 end
	local profile, state = current(player)
	if not profile or not state then return 0 end
	local times = math.max(1, count or 1)
	local amount = math.round(base * times * d.XpMultiplier(player))
	-- Kills and relics soft-cap per UTC day (BattlePassConfig.DailyCombatSoftCap).
	if BattlePassRules.IsCombatSource(source) then
		amount = BattlePassRules.CapCombatXp(state, amount, os.time())
	end
	local gained = BattlePassRules.AddXp(state, amount)
	local questDone = false
	for _, metric in Config.QuestMetrics[source] or {} do
		if recordQuests(player, state, metric, times) then questDone = true end
	end
	if gained > 0 then
		local level = BattlePassRules.LevelOf(state.Xp)
		d.SendToast(player, string.format("Battle Pass|Level %d reached · reward ready", level), "SUCCESS")
	end
	if gained > 0 or questDone then d.SyncProfile(player) end
	return math.max(0, math.floor(amount))
end

-- Quest progress for an action that pays no XP of its own: "Heroes" and "Artifacts" (summons).
-- The caller syncs the profile; a finished quest syncs here.
function BattlePassService.Progress(player: Player, metric: string, count: number?)
	local d = deps
	if not d then return end
	local _, state = current(player)
	if not state then return end
	if recordQuests(player, state, metric, math.max(1, count or 1)) then d.SyncProfile(player) end
end

-- Unlocks the premium row for the current season (ShopService, after a granted receipt). Returns
-- the toast line. A second unlock in one season is paid as XP, so a receipt never buys nothing.
function BattlePassService.UnlockPremium(player: Player): string
	local profile, state = current(player)
	assert(profile and state, "profile not loaded")
	if BattlePassRules.UnlockPremium(state) then
		return "Premium Pass unlocked: " .. BattlePassRules.SeasonName(state.Season)
	end
	BattlePassRules.AddXp(state, Config.DuplicatePremiumLevels * BattlePassRules.XpPerLevel())
	return string.format("Premium Pass already owned: +%d Battle Pass levels", Config.DuplicatePremiumLevels)
end

local function handle(player: Player, action: any, track: any, level: any): any
	local d = deps
	if not d or not d.GetProfile(player) then return { Ok = false, Message = "Your save is still loading." } end
	if not allowRequest(player) then return { Ok = false, Message = "Slow down." } end
	if type(action) ~= "string" then return { Ok = false, Message = "Unknown request." } end
	local profile, state = current(player)
	if not profile or not state then return { Ok = false, Message = "Your save is still loading." } end

	local reward: BattlePassRules.Reward
	local heldBack = 0
	if action == "CLAIM" then
		local claimed, problem = BattlePassRules.Claim(state, track, level, d.HeroSpace(player))
		if not claimed then return { Ok = false, Message = problem or "Not available." } end
		reward = claimed
	elseif action == "CLAIM_ALL" then
		local rewards, held = BattlePassRules.ClaimAll(state, d.HeroSpace(player))
		heldBack = held
		if #rewards == 0 then
			return { Ok = false, Message = if held > 0 then "Your hero roster is full. Make room to claim the pass hero." else "Nothing to claim yet." }
		end
		reward = RewardRules.Merge(rewards)
	elseif action == "CLAIM_CHESTS" then
		local rewards = BattlePassRules.ClaimChests(state)
		if #rewards == 0 then return { Ok = false, Message = "No Bonus Chest ready yet." } end
		reward = RewardRules.Merge(rewards)
	elseif action == "QUEST_CLAIM" or action == "QUEST_CLAIM_ALL" then
		-- The quest id travels in the `track` argument. The claim is recorded and the XP added
		-- in the same step, so a repeated request can never pay twice.
		local xp: number
		local dailyDoneBefore = BattlePassRules.AllDailyClaimed(state)
		if action == "QUEST_CLAIM" then
			local claimed, problem = BattlePassRules.QuestClaim(state, track)
			if not claimed then return { Ok = false, Message = problem or "Not available." } end
			xp = claimed
		else
			xp = BattlePassRules.QuestClaimAll(state)
			if xp == 0 then return { Ok = false, Message = "No quests to claim yet." } end
		end
		xp = boosted(player, xp)
		local gained = BattlePassRules.AddXp(state, xp)
		local text = string.format("+%d Battle Pass XP", xp)
		if gained > 0 then text ..= string.format(" · Level %d reached", BattlePassRules.LevelOf(state.Xp)) end
		-- Economy Step 9 (GemReanchor): the claim that finishes the day's dailies pays Gems, once a day (a quest can
		-- only be claimed once, and the day's claims clear at the UTC reset).
		if not dailyDoneBefore and BattlePassRules.AllDailyClaimed(state) and EconomyTuning.Read("GemReanchor") == true then
			if type(profile.Currencies) == "table" then
				profile.Currencies.Gems = (profile.Currencies.Gems or 0) + Config.DailyQuestCompletionGems
				text ..= string.format(" · +%d Gems for today's quests", Config.DailyQuestCompletionGems)
			end
		end
		d.SendToast(player, "Quest|" .. text, "SUCCESS")
		d.SyncProfile(player)
		return { Ok = true, Message = text }
	elseif action == "DEV_UNLOCK" and RunService:IsStudio() then
		local message = BattlePassService.UnlockPremium(player)
		d.SyncProfile(player)
		return { Ok = true, Message = message }
	else
		return { Ok = false, Message = "Unknown request." }
	end

	-- The claim was recorded and the reward is granted in the same step (nothing yields between
	-- them), so a repeated request can never pay twice.
	reward = resolve(profile, reward)
	pay(player, profile, reward)
	local text = RewardRules.Describe(reward)
	d.SendToast(player, "Battle Pass|" .. text, "SUCCESS")
	if heldBack > 0 then
		d.SendToast(player, "Heroes full|Make room on your roster to claim the pass hero", "WARN")
	end
	d.SyncProfile(player)
	return { Ok = true, Message = text }
end

function BattlePassService.Init(dependencies: Dependencies)
	deps = dependencies

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local folder = remotes:FindFirstChild("BattlePassRemotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "BattlePassRemotes"
		folder.Parent = remotes
	end
	local request = folder:FindFirstChild("BattlePassRequest") :: RemoteFunction?
	if not request then
		request = Instance.new("RemoteFunction")
		request.Name = "BattlePassRequest"
		request.Parent = folder
	end
	;(request :: RemoteFunction).OnServerInvoke = handle

	Players.PlayerRemoving:Connect(function(player) recentRequests[player] = nil end)

	-- A season can end while a player is online: check every loaded profile on a slow tick. This
	-- also rolls a save that was last played in an earlier season, shortly after it loads.
	task.spawn(function()
		while true do
			task.wait(SEASON_CHECK)
			for _, player in Players:GetPlayers() do
				current(player)
			end
		end
	end)
end

return BattlePassService
