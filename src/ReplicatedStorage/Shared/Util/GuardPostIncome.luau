--!strict
-- ReplicatedStorage/Shared/Util/GuardPostIncome.luau
-- Economy Step 12 (E5), docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §15 and GDD §4.3. With the player EconomyTuning key
-- GuardPostFrontierShare above 0, the Guard Post pays at least that share of the Master's frontier Gold per minute
-- (FrontierIncome) at Lv.1, +2 points a level (v3 0.10: 10% at Lv.1 to 18% at Lv.5). The live labor formula still
-- applies when it pays more. The rate covers online Gold and the offline (welcome-back) claim alike. 0 = live.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local FrontierIncome = require(ReplicatedStorage.Shared.Util.FrontierIncome)
local EconomyTuning = require(ReplicatedStorage.Shared.Config.EconomyTuning)

local GuardPostIncome = {}

GuardPostIncome.SHARE_PER_LEVEL = 0.02

-- The share of frontier income a Guard Post of `level` pays, given the Lv.1 share; 0 when off or unbuilt.
function GuardPostIncome.Share(level: number, levelOneShare: number?): number
	local base = if type(levelOneShare) == "number" and levelOneShare == levelOneShare then levelOneShare else 0
	if base <= 0 or level <= 0 then return 0 end
	return base + GuardPostIncome.SHARE_PER_LEVEL * (level - 1)
end

-- The Gold per minute the Guard Post pays: the larger of the labor formula (`formulaRate`) and the frontier share.
-- `highestFloor` is the Master's highest cleared floor.
function GuardPostIncome.Rate(formulaRate: number, level: number, levelOneShare: number?, highestFloor: any): number
	local share = GuardPostIncome.Share(level, levelOneShare)
	if share <= 0 then return formulaRate end
	local frontier = math.round(FrontierIncome.GoldPerMinute(highestFloor) * share * 100) / 100
	return math.max(formulaRate, frontier)
end

-- Client panels: the local player's share (a ClientKey the server publishes to player attributes).
function GuardPostIncome.LocalShare(level: number): number
	return GuardPostIncome.Share(level, EconomyTuning.Read("GuardPostFrontierShare", game:GetService("Players").LocalPlayer))
end

-- Client panels: the rate the server pays the local player (same rule as DataManager.GuardPostRate).
function GuardPostIncome.LocalRate(formulaRate: number, level: number, profile: any): number
	return GuardPostIncome.Rate(formulaRate, level, EconomyTuning.Read("GuardPostFrontierShare", game:GetService("Players").LocalPlayer),
		profile and profile.HighestClearedFloor)
end

return table.freeze(GuardPostIncome)
