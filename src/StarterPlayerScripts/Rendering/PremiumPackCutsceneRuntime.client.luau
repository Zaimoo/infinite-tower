--!strict
-- Connects server PremiumPackReveal events to PremiumPackCutscene on the client.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
if (_G :: any).__PremiumPackCutsceneRuntimeBound or (localPlayer and localPlayer:GetAttribute("__PremiumPackCutsceneRuntimeBound") == true) then
	return
end
(_G :: any).__PremiumPackCutsceneRuntimeBound = true
if localPlayer then
	localPlayer:SetAttribute("__PremiumPackCutsceneRuntimeBound", true)
end

local PremiumPackCutscene = require(script.Parent:WaitForChild("PremiumPackCutscene"))
local SummonPortalCutscene = require(script.Parent:WaitForChild("SummonPortalCutscene"))

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
	local progression = remotes and remotes:WaitForChild("ProgressionRemotes", 15)
	local revealEvent = progression and progression:WaitForChild("PremiumPackReveal", 15)
	if revealEvent and revealEvent:IsA("RemoteEvent") then
		revealEvent.OnClientEvent:Connect(function(payload: any)
			PremiumPackCutscene.Enqueue(payload)
		end)
	end
end)

if RunService:IsStudio() then
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	pg:GetAttributeChangedSignal("StudioClosePremiumReveal"):Connect(function()
		PremiumPackCutscene.CloseActive()
	end)
	pg:GetAttributeChangedSignal("StudioPreviewHero"):Connect(function()
		local heroId = pg:GetAttribute("StudioPreviewHero")
		if type(heroId) == "string" and heroId ~= "" then
			task.spawn(function()
				SummonPortalCutscene.PreviewHero(heroId, "NORMAL", true)
			end)
		end
	end)
end
