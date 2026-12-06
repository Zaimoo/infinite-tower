--!strict
-- StarterPlayerScripts/UI/CommunityJoin.luau
-- The Roblox community join flow shared by the Group Chest window (GroupChestModal) and the Community board beside
-- each chest (Rendering/CommunityBoardController). GDD §4.8.1.
--
-- * Target: the experience's owning group when it is group-owned, otherwise RewardsConfig.GroupId.
-- * Membership: any of RewardsConfig.GroupIds or the owning group counts (the server checks again on claim).
-- * Prompt results: "JOINED" (now a member), "PENDING" (the community approves joins and the request is waiting),
--   "DECLINED" (closed or refused) or "FAILED" (the prompt could not open).
local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local RewardsConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("RewardsConfig"))

export type Result = "JOINED" | "PENDING" | "DECLINED" | "FAILED"

local CommunityJoin = {}

local localPlayer = Players.LocalPlayer
local verified = false
local pending = false

function CommunityJoin.TargetGroupId(): number
	if game.CreatorType == Enum.CreatorType.Group and game.CreatorId > 0 then
		return game.CreatorId
	end
	return RewardsConfig.GroupId
end

-- Yields (IsInGroup is cached by Roblox after the first call).
function CommunityJoin.IsMember(): boolean
	if RunService:IsStudio() and Workspace:GetAttribute("DebugInGroup") ~= nil then
		return Workspace:GetAttribute("DebugInGroup") == true
	end
	if verified then
		return true
	end
	local ids: { number } = table.clone(RewardsConfig.GroupIds) :: any
	if game.CreatorType == Enum.CreatorType.Group and game.CreatorId > 0 then
		table.insert(ids, game.CreatorId)
	end
	for _, id in ids do
		local ok, inGroup = pcall(function()
			return localPlayer:IsInGroup(id)
		end)
		if ok and inGroup == true then
			verified = true
			return true
		end
	end
	return false
end

-- True after a join request came back pending this session.
function CommunityJoin.IsPending(): boolean
	return pending and not verified
end

-- Yields until the player closes Roblox's join prompt.
function CommunityJoin.Prompt(): Result
	local ok, status = pcall(function()
		return GroupService:PromptJoinAsync(CommunityJoin.TargetGroupId())
	end)
	if ok and (status == Enum.GroupMembershipStatus.Joined or status == Enum.GroupMembershipStatus.AlreadyMember) then
		verified = true
		return "JOINED"
	end
	if ok and status == Enum.GroupMembershipStatus.JoinRequestPending then
		pending = true
		return "PENDING"
	end
	if CommunityJoin.IsMember() then
		return "JOINED"
	end
	return if ok then "DECLINED" else "FAILED"
end

-- Status lines both callers show for a result.
CommunityJoin.Messages = table.freeze({
	JOINED = "Community joined! Claim the Group Chest for your reward.",
	PENDING = "Join request sent! Claim the chest once it's accepted.",
	DECLINED = "Join our Roblox Community to unlock the Group Chest!",
	FAILED = "Couldn't open the community prompt. Try again in a moment.",
})

return CommunityJoin
