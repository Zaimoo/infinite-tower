--!strict
-- ServerScriptService/Core/GlobalAnnounceService.luau
-- Developer announcements to every running server (GDD §4.8.2), shown to every Master as a toast.
--
-- * Every server subscribes to GlobalAnnounceRules.TOPIC on MessagingService. Each message is cleaned
--   (GlobalAnnounceRules.Decode) and sent to all clients as a SystemToast of kind ANNOUNCE.
-- * Studio only: the chat command `/announce Headline | detail` (or `/announce detail`) shows the toast in this
--   session straight away and publishes it to the topic. The echo of its own message is dropped by id.
-- * From outside Roblox: Open Cloud publishMessage on the same topic, with a "Headline | detail" string or the JSON
--   Encode writes, reaches live servers without opening Studio (see GDD §4.8.2 for the request).
-- Delivery is best effort (MessagingService): fine for notices, never for anything a Master must receive.
local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local GlobalAnnounceRules = require(ReplicatedStorage.Shared.Util.GlobalAnnounceRules)

export type Dependencies = {
	BroadcastToast: (string, string?) -> (), -- DataManager.BroadcastToast
	SendToast: (Player, string, string?) -> (), -- DataManager.SendToast, for command feedback
}

local GlobalAnnounceService = {}

local deps: Dependencies? = nil
local seen: { string } = {}
local lastCommandAt: { [Player]: number } = {}

local SUBSCRIBE_ATTEMPTS = 5

local function show(announcement: GlobalAnnounceRules.Announcement)
	local d = deps
	if not d or not GlobalAnnounceRules.Remember(seen, announcement.Id) then return end
	local text = if announcement.Detail ~= "" then announcement.Headline .. "|" .. announcement.Detail else announcement.Headline
	d.BroadcastToast(text, GlobalAnnounceRules.TOAST_KIND)
end

local function onMessage(message: any)
	local data = if type(message) == "table" then message.Data else nil
	local announcement = GlobalAnnounceRules.Decode(data, function(json: string)
		return HttpService:JSONDecode(json)
	end, HttpService:GenerateGUID(false))
	if announcement then show(announcement) end
end

-- Shows the announcement on this server now, then publishes it to every other server. Returns whether the publish
-- succeeded and, if not, why.
function GlobalAnnounceService.Announce(headline: string, detail: string): (boolean, string?)
	local announcement: GlobalAnnounceRules.Announcement = { Id = HttpService:GenerateGUID(false), Headline = headline, Detail = detail }
	show(announcement)
	local payload = GlobalAnnounceRules.Encode(announcement, function(value: any)
		return HttpService:JSONEncode(value)
	end)
	if not payload then return false, "message too long" end
	local ok, err = pcall(function()
		MessagingService:PublishAsync(GlobalAnnounceRules.TOPIC, payload)
	end)
	return ok, if ok then nil else tostring(err)
end

local function subscribe()
	for attempt = 1, SUBSCRIBE_ATTEMPTS do
		local ok, err = pcall(function()
			MessagingService:SubscribeAsync(GlobalAnnounceRules.TOPIC, onMessage)
		end)
		if ok then return end
		warn(string.format("[GlobalAnnounce] subscribe failed (%d/%d): %s", attempt, SUBSCRIBE_ATTEMPTS, tostring(err)))
		task.wait(2 ^ attempt)
	end
end

-- `/announce Headline | detail`, Studio only: the command does not exist on live servers.
local function createStudioCommand(d: Dependencies)
	local command = Instance.new("TextChatCommand")
	command.Name = "DevGlobalAnnounce"
	command.PrimaryAlias = "/announce"
	command.Parent = TextChatService
	command.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		if not player then return end
		local now = os.clock()
		if now - (lastCommandAt[player] or -math.huge) < GlobalAnnounceRules.COMMAND_COOLDOWN then
			d.SendToast(player, "Wait a moment before announcing again", "WARN")
			return
		end
		local headline, detail = GlobalAnnounceRules.ParseText(GlobalAnnounceRules.CommandArgs(message))
		if not headline then
			d.SendToast(player, "Usage: /announce Headline | detail, e.g. /announce Restart soon | Bank your relics", "WARN")
			return
		end
		lastCommandAt[player] = now
		local ok, err = GlobalAnnounceService.Announce(headline, detail :: string)
		if ok then
			d.SendToast(player, "[Dev] Announcement published to every server", "SUCCESS")
		else
			d.SendToast(player, "[Dev] Shown here only; publish failed: " .. tostring(err), "WARN")
		end
	end)
end

function GlobalAnnounceService.Init(dependencies: Dependencies)
	deps = dependencies
	task.spawn(subscribe)
	Players.PlayerRemoving:Connect(function(player)
		lastCommandAt[player] = nil
	end)
	if RunService:IsStudio() then createStudioCommand(dependencies) end
end

return GlobalAnnounceService
