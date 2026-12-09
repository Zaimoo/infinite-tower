--!strict
-- What counts as ground for a hero or enemy walking on a tower floor (HeroNavigation). Pure, so the spec runner can
-- check it: HeroNavigation feeds it what a ray hit.
--
-- Playtests found squads stuck "on top of a bump or an asset": every collidable part was ground, so heroes stepped
-- onto crates, rails and lamp bases, their formation slots landed on prop tops, and the strict slope rule turned
-- bumpy terrain into walls. These rules let a ground ray pass through narrow scenery props and accept the slopes a
-- Humanoid walks.
local Rules = {}

-- A scenery prop narrower than this (its smaller world footprint, in studs) is never ground: a crate, barrel, post,
-- railing, lamp base or rubble block. Walkable decks and wide rocks are wider and stay ground.
Rules.MIN_PROP_FOOTPRINT = 4
-- Steepest ground an actor stands on, as the minimum up-component of the surface normal.
Rules.PART_MIN_NORMAL_Y = 0.65 -- about 49 degrees, for built parts (unchanged)
Rules.TERRAIN_MIN_NORMAL_Y = 0.5 -- 60 degrees on terrain, which is lumpy voxel ground a Humanoid walks over
-- How many props a ground ray may pass through before it gives up.
Rules.MAX_PASS_THROUGH = 3
-- A step needs ground under this many of the four shoulder probes around the body (one may hang over an edge
-- or land on a bump).
Rules.SHOULDERS_REQUIRED = 3

-- The smaller of a part's world-space X and Z extents.
function Rules.Footprint(cframe: CFrame, size: Vector3): number
	-- LookVector is -Z, which doesn't matter under abs.
	local right, up, look = cframe.RightVector, cframe.UpVector, cframe.LookVector
	local ex = math.abs(right.X) * size.X + math.abs(up.X) * size.Y + math.abs(look.X) * size.Z
	local ez = math.abs(right.Z) * size.X + math.abs(up.Z) * size.Y + math.abs(look.Z) * size.Z
	return math.min(ex, ez)
end

export type Surface = {
	IsTerrain: boolean,
	IsStructure: boolean, -- a ramp, stair tread, landing or deck the room builder marked NavigationStructure
	InTowerRoom: boolean,
	IsProp: boolean, -- built as scenery: SolidScenery attribute, a KitCollider, or inside a PropKind model
	Footprint: number,
}

-- A surface a ground ray should pass through: narrow scenery inside a tower room. Everything else (terrain, room
-- structure, set pieces, wide props, the hub and plots) is ground as before.
function Rules.IsIncidental(surface: Surface): boolean
	if surface.IsTerrain or surface.IsStructure or not surface.InTowerRoom or not surface.IsProp then
		return false
	end
	return surface.Footprint < Rules.MIN_PROP_FOOTPRINT
end

function Rules.Standable(normalY: number, isTerrain: boolean): boolean
	return normalY >= (if isTerrain then Rules.TERRAIN_MIN_NORMAL_Y else Rules.PART_MIN_NORMAL_Y)
end

function Rules.ShouldersSupported(supported: number): boolean
	return supported >= Rules.SHOULDERS_REQUIRED
end

return Rules
