--!strict
-- Decides when a walking hero is stuck badly enough to be moved back beside its Master (or its assigned squad's
-- regroup point). Pure: CombatSimulation passes in what HeroNavigation and SquadMovement report.
--
-- Navigation already tries a lateral escape on every blocked step; this is the next rung, for a hero that has made
-- no progress at all for several seconds. It is rate-limited per hero and never runs during a boss fight, so it
-- can't be used to slip out of a telegraph.
local Watchdog = {}

Watchdog.NO_PROGRESS_SECONDS = 4 -- seconds without progress along its route before a hero counts as stuck
Watchdog.ROUTE_LAG = 8 -- studs behind its formation slot (along the route) that make a stall matter
Watchdog.COOLDOWN = 8 -- seconds between two moves of the same hero

export type Input = {
	Now: number,
	NoProgressSeconds: number?,
	Status: string?, -- HeroNavigation status: MOVING, BLOCKED, REPATH, UNREACHABLE, FALLING ...
	RouteLag: number?,
	LastUnstickAt: number?,
	Busy: boolean?, -- in a boss fight, downed, pacified or recalling: never move the hero
}

function Watchdog.ShouldUnstick(input: Input): boolean
	if input.Busy == true or input.Status == "FALLING" then
		return false
	end
	if input.LastUnstickAt ~= nil and input.Now - input.LastUnstickAt < Watchdog.COOLDOWN then
		return false
	end
	local stalled = (input.NoProgressSeconds or 0) >= Watchdog.NO_PROGRESS_SECONDS
	if not stalled then
		return false
	end
	return input.Status == "UNREACHABLE" or (input.RouteLag or 0) > Watchdog.ROUTE_LAG
end

return Watchdog
