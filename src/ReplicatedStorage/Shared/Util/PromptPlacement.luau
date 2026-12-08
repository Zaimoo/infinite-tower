--!strict
-- ReplicatedStorage/Shared/Util/PromptPlacement.luau
-- Where the custom action-prompt card (UI/ActionPrompt) sits around a facility. Many prompts hang
-- off anchors in the middle of their facility (the fountain's centre, the raid portal's ring), so
-- a card drawn right on the anchor lands inside the model and the model hides it. The card is
-- pulled horizontally toward the player, out to the edge of the facility's footprint on the side
-- they approach from, without passing them: it never comes closer than STANDOFF studs to the
-- player and never travels further than MAX_PULL.
-- Pure math on plain numbers (no Vector3) so the spec suite can run it in the Luau CLI.

local PromptPlacement = {}

PromptPlacement.STANDOFF = 4 -- studs kept between the card and the player
PromptPlacement.MAX_PULL = 10 -- hard cap, so huge models (the tower) don't fling the card out
PromptPlacement.EDGE_PAD = 1 -- studs past the footprint edge

-- Distance from a point (px, pz) inside a centred box of half-sizes (hx, hz) to the box edge along
-- the direction (dx, dz), all in the box's own frame. 0 when the point is outside the box or the
-- direction is zero.
function PromptPlacement.ExitDistance(px: number, pz: number, dx: number, dz: number, hx: number, hz: number): number
	if math.abs(px) > hx or math.abs(pz) > hz then
		return 0
	end
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 1e-6 then
		return 0
	end
	dx, dz = dx / len, dz / len
	local t = math.huge
	if dx > 1e-6 then
		t = math.min(t, (hx - px) / dx)
	elseif dx < -1e-6 then
		t = math.min(t, (-hx - px) / dx)
	end
	if dz > 1e-6 then
		t = math.min(t, (hz - pz) / dz)
	elseif dz < -1e-6 then
		t = math.min(t, (-hz - pz) / dz)
	end
	return if t == math.huge then 0 else math.max(0, t)
end

-- How far the card may travel from the anchor, given the footprint exit distance: the exit plus a
-- pad, capped at MAX_PULL. 0 when the anchor already sits outside its footprint.
function PromptPlacement.Reach(exitDistance: number): number
	if exitDistance <= 0 then
		return 0
	end
	return math.min(PromptPlacement.MAX_PULL, exitDistance + PromptPlacement.EDGE_PAD)
end

-- World-space horizontal offset (dx, dz) from the anchor toward the viewer: up to `reach` studs,
-- and always at least STANDOFF studs short of the viewer.
function PromptPlacement.Offset(anchorX: number, anchorZ: number, viewerX: number, viewerZ: number, reach: number): (number, number)
	local dx, dz = viewerX - anchorX, viewerZ - anchorZ
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist < 1e-3 or reach <= 0 then
		return 0, 0
	end
	local pull = math.clamp(dist - PromptPlacement.STANDOFF, 0, reach)
	return dx / dist * pull, dz / dist * pull
end

return PromptPlacement
