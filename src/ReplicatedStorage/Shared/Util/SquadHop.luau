--!strict
-- The squad's hop when its Master jumps. It is drawn by EntityRenderer for the local player's own heroes only:
-- the server never moves a hero into the air, so a hop can't leave one floating (GDD §4.5).
local SquadHop = {}

SquadHop.DURATION = 0.65 -- seconds from take-off to landing
SquadHop.HEIGHT = 4.8 -- studs at the top of the arc
SquadHop.SLOT_DELAY = 0.05 -- each formation slot takes off this much after the one before
SquadHop.MAX_SLOT = 5
SquadHop.MAX_DISTANCE = 30 -- heroes further than this from the Master (an assigned squad, a far fight) don't hop

-- Seconds from the Master's jump until every slot has landed.
function SquadHop.Length(): number
	return (SquadHop.MAX_SLOT - 1) * SquadHop.SLOT_DELAY + SquadHop.DURATION
end

-- Visual lift in studs for the hero in `slot`, `elapsed` seconds after the Master's jump. Zero before take-off,
-- after landing, and for bad input.
function SquadHop.Offset(elapsed: number, slot: number?): number
	if elapsed ~= elapsed then
		return 0
	end
	local index = math.clamp(math.floor(slot or 1), 1, SquadHop.MAX_SLOT)
	local t = elapsed - (index - 1) * SquadHop.SLOT_DELAY
	if t <= 0 or t >= SquadHop.DURATION then
		return 0
	end
	local p = t / SquadHop.DURATION
	return 4 * SquadHop.HEIGHT * p * (1 - p)
end

-- A new jump restarts the hop only once the last one has fully landed, so bunny-hopping never stacks.
function SquadHop.CanStart(lastStart: number?, now: number): boolean
	return lastStart == nil or now - lastStart >= SquadHop.Length()
end

return SquadHop
