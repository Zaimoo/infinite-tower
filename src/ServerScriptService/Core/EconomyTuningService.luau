--!strict
-- ServerScriptService/Core/EconomyTuningService.luau
-- Server reader for the economy switchboard (Shared/Config/EconomyTuning; docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md
-- §4). The same ConfigService reader as the combat switchboard (Combat/CombatTuningService), with three differences:
-- * players are enrolled in experiments when they join (the economy touches every session, not just boss fights);
-- * Scope "Global" keys never read a player's snapshot and are mirrored to ReplicatedStorage attributes, so shared
--   modules read them with EconomyTuning.Read on both sides;
-- * global keys marked AtStart keep the value this server loaded first.
-- Any failure gives the EconomyTuning default, which is today's live behaviour.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local EconomyTuning = require(ReplicatedStorage.Shared.Config.EconomyTuning)
local TuningService = require(ServerScriptService.Combat.CombatTuningService)

local EconomyTuningService = {}

function EconomyTuningService.new(deps: any?): any
	local merged: any = { Registry = EconomyTuning, EnrollAtJoin = true, GlobalTarget = ReplicatedStorage }
	for k, v in (deps or {}) :: any do
		merged[k] = v
	end
	return TuningService.new(merged)
end

-- The server's shared instance. DataManager starts it once at boot.
local shared: any = nil
function EconomyTuningService.Shared(): any
	if not shared then
		shared = EconomyTuningService.new()
	end
	return shared
end

function EconomyTuningService.Start(): any
	return TuningService.StartInstance(EconomyTuningService.Shared(), nil)
end

return EconomyTuningService
