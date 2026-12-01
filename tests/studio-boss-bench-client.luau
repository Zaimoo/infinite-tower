-- tests/studio-boss-bench-client.luau (client half of tests/studio-boss-bench.luau). Paste into the Client datamodel
-- of the same playtest; it returns at once and keeps playing in the background.
--
-- Reads workspace attribute BossBenchPolicy on every telegraph the server starts (TowerAction START):
--   "none"    does nothing (auto-evade and skills only)
--   "recall"  presses Recall 0.6 s into every Special or Signature (the "Recall reflex" policy)
--   "perfect" presses Recall 0.3 s before every Special or Signature lands (Perfect Recall, combat plan Step 3)
--   "kite"    0.35 s into every telegraph, basics included, sprints the Master 22 studs away from the boss so the
--             squad disengages and follows, then walks back after the impact (the "Kite only" policy)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local whistle = remotes:WaitForChild("CombatRemotes"):WaitForChild("WhistleCommand") :: RemoteEvent
local towerAction = remotes:WaitForChild("TowerRemotes"):WaitForChild("TowerAction") :: RemoteEvent

if _G.BossBenchClient then _G.BossBenchClient:Disconnect() end
local busyUntil = 0
_G.BossBenchClient = towerAction.OnClientEvent:Connect(function(_context, message)
	if type(message) ~= "table" or message.Kind ~= "START" then return end
	local policy = workspace:GetAttribute("BossBenchPolicy")
	local basic = message.AnimationKey == "BasicAttack"
	local impactIn = (message.StartServerTime + message.ImpactOffsetSeconds) - workspace:GetServerTimeNow()
	if policy == "recall" and not basic then
		task.delay(math.max(0, math.min(0.6, impactIn - 0.15)), function()
			whistle:FireServer(2)
		end)
	elseif policy == "perfect" and not basic then
		task.delay(math.max(0, impactIn - 0.3), function()
			whistle:FireServer(2)
		end)
	elseif policy == "kite" and os.clock() >= busyUntil then
		busyUntil = os.clock() + math.max(0.5, impactIn) + 1.5
		task.delay(math.max(0, math.min(0.35, impactIn - 0.3)), function()
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not hum or not root then return end
			local start = root.Position
			local bossPos = workspace:GetAttribute("BossBenchBossPos") -- published by the server half
			local d = if typeof(bossPos) == "Vector3" then start - bossPos else Vector3.zero
			local away = if Vector3.new(d.X, 0, d.Z).Magnitude > 0.1 then Vector3.new(d.X, 0, d.Z).Unit else -root.CFrame.LookVector
			player:SetAttribute("IsSprinting", true)
			char:SetAttribute("IsSprinting", true)
			hum.WalkSpeed = 48
			hum:MoveTo(start + away * 22)
			task.wait(math.max(0.4, impactIn - 0.35) + 0.4)
			player:SetAttribute("IsSprinting", false)
			char:SetAttribute("IsSprinting", false)
			hum.WalkSpeed = 16
			hum:MoveTo(start)
		end)
	end
end)
return "boss bench client armed"
