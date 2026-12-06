--!strict
-- ServerScriptService/Core/AnnouncementService.luau
-- The "What's next?" announcement and its one-time update alert (GDD §4.8.1).
--
-- * Reads AnnouncementConfig's keys from the experience's configs (ConfigService) with the shared tuning reader
--   (Combat/CombatTuningService) and mirrors them onto ReplicatedStorage attributes. A config published in the Creator
--   Hub reaches running servers through UpdateAvailable; any failure keeps the AnnouncementConfig defaults.
-- * Boards (Core/CommunityBoards) and this service read those attributes, so editing them in Studio during a
--   playtest previews a change live.
-- * Alert: once a returning Master's save has been loaded for AnnouncementRules.ALERT_DELAY seconds, a live UpdateId
--   they have not seen goes to them once per session as an UPDATE item on NewsRemotes.NewsFeed. The client
--   (UI/AnnouncementModal) opens the announcement window after the Welcome Back window and acknowledges it as it
--   opens (NewsRequest "SEEN_UPDATE"); only then is profile.LastSeenUpdateId saved. Masters who turned off Server
--   News are skipped and keep it for later.
-- * Studio preview: the Workspace attribute DebugAnnouncementAlways = true sends the window on every join (once per
--   session), ignoring what the profile has seen and the Floor 1 requirement. Studio only.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local AnnouncementConfig = require(ReplicatedStorage.Shared.Config.AnnouncementConfig)
local AnnouncementRules = require(ReplicatedStorage.Shared.Util.AnnouncementRules)
local TuningService = require(ServerScriptService.Combat.CombatTuningService)

export type Dependencies = {
	GetProfile: (Player) -> any,
	SendTo: (Player, { [string]: any }) -> (),
}

local AnnouncementService = {}

local deps: Dependencies? = nil
local reader: any = nil
local loadedAt: { [Player]: number } = {}
local sentThisSession: { [Player]: string } = {}

local TICK = 2

function AnnouncementService.Current(): AnnouncementRules.Announcement
	return AnnouncementRules.Current()
end

-- The client showed the alert for `id`. Only the live id is saved.
function AnnouncementService.MarkSeen(player: Player, id: any)
	local d = deps
	if not d then return end
	local profile = d.GetProfile(player)
	if not profile or not AnnouncementRules.ValidSeen(AnnouncementRules.Current(), id) then return end
	profile.LastSeenUpdateId = id
end

local function step(d: Dependencies)
	local now = os.clock()
	local announcement = AnnouncementRules.Current()
	local preview = RunService:IsStudio() and workspace:GetAttribute("DebugAnnouncementAlways") == true
	for _, player in Players:GetPlayers() do
		local profile = d.GetProfile(player)
		if not profile then
			loadedAt[player] = nil
			continue
		end
		local since = loadedAt[player]
		if not since then
			loadedAt[player] = now
			continue
		end
		if now - since < AnnouncementRules.ALERT_DELAY then continue end
		if sentThisSession[player] == announcement.UpdateId then continue end
		if player:GetAttribute("Settings_ShowNews") == false then continue end
		local lastSeen = if preview then "" else profile.LastSeenUpdateId
		local eligible = preview or AnnouncementRules.Eligible(profile)
		if AnnouncementRules.AlertDue(announcement, lastSeen, eligible) then
			sentThisSession[player] = announcement.UpdateId
			d.SendTo(player, AnnouncementRules.AlertItem(announcement))
		end
	end
end

function AnnouncementService.Init(dependencies: Dependencies)
	deps = dependencies
	-- Defaults first, so boards built before ConfigService answers already read real values.
	reader = TuningService.new({ Registry = AnnouncementConfig, GlobalTarget = ReplicatedStorage })
	reader:PublishGlobal()
	task.spawn(reader.LoadGlobal, reader)

	Players.PlayerRemoving:Connect(function(player)
		loadedAt[player] = nil
		sentThisSession[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(step, dependencies)
			if not ok then warn("[AnnouncementService] " .. tostring(err)) end
		end
	end)
end

return AnnouncementService
