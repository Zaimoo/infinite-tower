--!strict
-- ReplicatedStorage/Shared/Util/BillboardBudgetRules.luau
-- Pure distance-tier hysteresis, candidate ranking, safe-area nameplate suppression, and hub
-- location classification (hub-polish Step 2).

export type Band = "Far" | "Approaching" | "Nearby"

export type Candidate = {
	Id: string,
	Distance: number,
	Priority: number?, -- higher wins (e.g. tracked goal / critical)
	Band: Band,
}

export type HeroNameplateState = {
	InTower: boolean,
	HpFraction: number,
	IsDown: boolean,
	IsFighting: boolean,
	IsDueling: boolean,
}

export type HubLocation = "Island" | "Hub" | "Tower" | "Floor"

local BillboardBudgetRules = {}

BillboardBudgetRules.APPROACH_DISTANCE = 120
BillboardBudgetRules.NEARBY_DISTANCE = 35
BillboardBudgetRules.HYSTERESIS = 6
BillboardBudgetRules.MAX_EXPANDED_NONCRITICAL = 2

-- Transitions between Far / Approaching / Nearby with a hysteresis buffer so walking near a boundary
-- never causes sign flicker.
function BillboardBudgetRules.ResolveBand(
	distance: number,
	previousBand: Band?,
	approachDist: number?,
	nearbyDist: number?,
	hysteresis: number?
): Band
	local approach = approachDist or BillboardBudgetRules.APPROACH_DISTANCE
	local nearby = nearbyDist or BillboardBudgetRules.NEARBY_DISTANCE
	local h = hysteresis or BillboardBudgetRules.HYSTERESIS

	if previousBand == "Nearby" then
		if distance <= nearby + h then
			return "Nearby"
		elseif distance <= approach then
			return "Approaching"
		end
		return "Far"
	elseif previousBand == "Approaching" then
		if distance <= nearby - h then
			return "Nearby"
		elseif distance <= approach + h then
			return "Approaching"
		end
		return "Far"
	elseif previousBand == "Far" then
		if distance <= nearby then
			return "Nearby"
		elseif distance <= approach - h then
			return "Approaching"
		end
		return "Far"
	end

	-- Initial classification (no prior state)
	if distance <= nearby then
		return "Nearby"
	elseif distance <= approach then
		return "Approaching"
	end
	return "Far"
end

-- Assigns display mode ("Full" | "Compact" | "Hidden") for non-critical world signs, capping
-- simultaneously expanded signs to `maxExpanded` (closest / highest-priority win).
function BillboardBudgetRules.AssignModes(candidates: { Candidate }, maxExpanded: number?): { [string]: "Full" | "Compact" | "Hidden" }
	local cap = if type(maxExpanded) == "number" then math.max(0, math.floor(maxExpanded)) else BillboardBudgetRules.MAX_EXPANDED_NONCRITICAL
	local sorted = table.clone(candidates)
	table.sort(sorted, function(a: Candidate, b: Candidate)
		local pa, pb = a.Priority or 0, b.Priority or 0
		if pa ~= pb then
			return pa > pb
		end
		if a.Distance ~= b.Distance then
			return a.Distance < b.Distance
		end
		return a.Id < b.Id
	end)

	local modes: { [string]: "Full" | "Compact" | "Hidden" } = {}
	local expanded = 0
	for _, c in sorted do
		if c.Band == "Far" then
			modes[c.Id] = "Hidden"
		elseif c.Band == "Nearby" then
			if expanded < cap then
				modes[c.Id] = "Full"
				expanded += 1
			else
				modes[c.Id] = "Compact"
			end
		else
			modes[c.Id] = "Compact"
		end
	end
	return modes
end

-- In safe areas (Home / Commons), healthy idle heroes keep the view clean; the bottom squad strip
-- already shows their portrait, rarity, stars and stamina. Combat, injury, coma, duels or Tower
-- floors always restore the overhead nameplate.
function BillboardBudgetRules.ShouldShowHeroNameplate(state: HeroNameplateState): boolean
	if state.InTower or state.IsDueling or state.IsFighting or state.IsDown then
		return true
	end
	if state.HpFraction < 0.99 then
		return true
	end
	return false
end

-- Classifies the player's current overworld zone for the Travel bar's active location pin.
function BillboardBudgetRules.ClassifyHubLocation(
	x: number,
	z: number,
	floorId: number,
	ownPlotX: number?,
	ownPlotZ: number?,
	towerRadius: number?,
	causewayNorthZ: number?
): HubLocation
	if floorId > 0 then
		return "Floor"
	end
	if ownPlotX ~= nil and ownPlotZ ~= nil then
		local dx = math.abs(x - ownPlotX)
		local dz = math.abs(z - ownPlotZ)
		-- Plot island footprint (~184 x 234 studs around PlotCentre)
		if dx <= 110 and dz <= 145 then
			return "Island"
		end
	end
	-- Tower walkway & gate threshold (south of causeway midpoint, derived from HubLayout when provided)
	local towerEdge = towerRadius or 440
	local southEdge = causewayNorthZ or -465
	local distFromTower = math.sqrt(x * x + z * z)
	if distFromTower <= towerEdge or z > southEdge then
		return "Tower"
	end
	return "Hub"
end

return BillboardBudgetRules
