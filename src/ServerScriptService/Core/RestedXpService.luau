--!strict
-- ServerScriptService/Core/RestedXpService.luau
-- Server owner of profile.RestedXp (economy Step 8, E4; rules in Shared/Util/RestedXpRules). The first tick after a
-- profile loads accrues the UTC days since the last accrual; after that, every second a Master spends on a tower floor
-- drains the pool while the bonus is on. Off by default: EconomyTuning RestedXpBonus is 0 (then nothing accrues or
-- drains, only the date moves on). Publishes RestedXpRules' attributes for the HUD.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rules = require(ReplicatedStorage.Shared.Util.RestedXpRules)

export type Dependencies = {
	GetProfile: (Player) -> any,
	Get: (string, Player) -> any, -- EconomyTuningService:Get
	OnTowerFloor: (Player) -> boolean,
	Ready: ((Player) -> boolean)?, -- the player's tuning snapshot has loaded (accrual waits up to READY_TIMEOUT for it)
	Now: (() -> number)?,
}

local RestedXpService = {}
local deps: Dependencies? = nil
local TICK = 1
local READY_TIMEOUT = 15
local started: { [Player]: number } = {}
local waiting: { [Player]: number } = {}

local function bonusFor(player: Player): number
	local d = deps
	local bonus = d and d.Get("RestedXpBonus", player)
	return if type(bonus) == "number" and bonus > 0 then bonus else 0
end

local function publish(player: Player, profile: any)
	local bonus = bonusFor(player)
	local minutes = if bonus > 0 then math.ceil(Rules.Minutes(profile)) else 0
	if player:GetAttribute(Rules.ATTRIBUTE_MINUTES) ~= minutes then player:SetAttribute(Rules.ATTRIBUTE_MINUTES, minutes) end
	local pct = math.round(bonus * 100)
	if player:GetAttribute(Rules.ATTRIBUTE_BONUS) ~= pct then player:SetAttribute(Rules.ATTRIBUTE_BONUS, pct) end
end

-- The combat XP multiplier for this player right now (1 when not rested).
function RestedXpService.Multiplier(player: Player): number
	local d = deps
	local profile = d and d.GetProfile(player)
	if not profile then return 1 end
	return Rules.Multiplier(profile, bonusFor(player))
end

-- One tick for one player; `elapsed` seconds since the last one. Exposed for specs.
function RestedXpService.Step(player: Player, elapsed: number)
	local d = deps
	local profile = d and d.GetProfile(player)
	if not d or not profile then return end
	local now = if d.Now then d.Now() else os.time()
	local bonus = bonusFor(player)
	if not started[player] then
		-- Accrue once the player's own settings are known (an experiment arm may differ from the universe value).
		local clock = os.clock()
		waiting[player] = waiting[player] or clock
		if d.Ready and not d.Ready(player) and clock - waiting[player] < READY_TIMEOUT then return end
		waiting[player] = nil
		started[player] = now
		if bonus > 0 then
			Rules.Accrue(profile, now, d.Get("RestedXpMinutesPerDay", player), d.Get("RestedXpCapMinutes", player))
		else
			Rules.EnsureState(profile, now)
			profile.RestedXp.LastAccrualDay = Rules.Day(now)
		end
	elseif bonus > 0 and d.OnTowerFloor(player) then
		Rules.Drain(profile, elapsed)
	end
	publish(player, profile)
end

function RestedXpService.Forget(player: Player)
	started[player] = nil
	waiting[player] = nil
end

function RestedXpService.Init(dependencies: Dependencies, noLoop: boolean?)
	deps = dependencies
	if noLoop then return end
	Players.PlayerRemoving:Connect(RestedXpService.Forget)
	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(TICK)
			local clock = os.clock()
			local elapsed = math.min(clock - last, TICK * 3)
			last = clock
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(RestedXpService.Step, player, elapsed)
				if not ok then warn("[RestedXpService] " .. tostring(err)) end
			end
		end
	end)
end

return RestedXpService
