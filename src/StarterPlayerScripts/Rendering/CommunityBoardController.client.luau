--!strict
-- StarterPlayerScripts/Rendering/CommunityBoardController.client.luau
-- The Community board beside each Group Chest (GDD §4.8.1, built by ServerScriptService/Core/CommunityBoards).
-- Its prompt runs the same Roblox join prompt as the Group Chest window (UI/CommunityJoin) and answers with a toast.
-- Members see the prompt read "Joined"; pressing it then points them at the chest.
local CollectionService = game:GetService("CollectionService")

local UI = script.Parent.Parent:WaitForChild("UI")
local CommunityJoin = require(UI:WaitForChild("CommunityJoin"))
local Kit = require(UI:WaitForChild("Kit"))
local RewardsStore = require(UI:WaitForChild("Hud"):WaitForChild("RewardsStore"))

local TAG = "CommunityBoard"
local busy = false
local prompts: { [ProximityPrompt]: RBXScriptConnection } = {}

local function chestClaimed(): boolean
	local state: any = RewardsStore.State
	return type(state) == "table" and type(state.GroupChest) == "table" and state.GroupChest.Claimed == true
end

local function nextStep(): string
	return if chestClaimed() then "Thanks for supporting the game" else "Claim the Group Chest beside this board"
end

local function styleAll()
	local member = CommunityJoin.IsMember()
	for prompt in prompts do
		prompt.ActionText = if member then "Joined" elseif CommunityJoin.IsPending() then "Request Sent" else "Join Community"
	end
end

local function onTriggered()
	if busy then return end
	if CommunityJoin.IsMember() then
		Kit.Notify.Push("success", "Community member|" .. nextStep())
		return
	end
	busy = true
	task.spawn(function()
		local result = CommunityJoin.Prompt()
		busy = false
		if result == "JOINED" then
			Kit.Notify.Push("success", "Community joined|" .. nextStep())
		elseif result == "PENDING" then
			Kit.Notify.Push("info", "Request sent|Claim the chest once it's accepted")
		elseif result == "FAILED" then
			Kit.Notify.Push("warn", "Prompt unavailable|Try again in a moment")
		end
		styleAll()
	end)
end

local function bind(model: Instance)
	for _, inst in model:GetDescendants() do
		if inst:IsA("ProximityPrompt") and inst.Name == "CommunityBoardPrompt" and not prompts[inst] then
			prompts[inst] = inst.Triggered:Connect(onTriggered)
		end
	end
	task.spawn(styleAll)
end

local function unbind(model: Instance)
	for prompt, conn in prompts do
		if not prompt:IsDescendantOf(model) and prompt.Parent ~= nil then continue end
		conn:Disconnect()
		prompts[prompt] = nil
	end
end

for _, model in CollectionService:GetTagged(TAG) do
	bind(model)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(function(model)
	-- Atomic streaming delivers the whole board at once, but descendants may land a frame later.
	task.defer(bind, model)
end)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(unbind)
