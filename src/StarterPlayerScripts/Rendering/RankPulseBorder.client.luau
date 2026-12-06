--!strict
-- Pulses the rank 1 border on the Playtime and Power leaderboard stands. The server only tags the
-- UIStroke; running the tween here keeps a 60 Hz property change off the network.
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local TAG = "RankPulseBorder"
local PULSE = TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local active: { [Instance]: Tween } = {}

local function start(inst: Instance)
	if active[inst] or not inst:IsA("UIStroke") then return end
	local tween = TweenService:Create(inst, PULSE, { Transparency = 0.6 })
	active[inst] = tween
	tween:Play()
end

local function stop(inst: Instance)
	local tween = active[inst]
	if tween then
		tween:Cancel()
		active[inst] = nil
	end
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(start)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(stop)
for _, inst in CollectionService:GetTagged(TAG) do start(inst) end
