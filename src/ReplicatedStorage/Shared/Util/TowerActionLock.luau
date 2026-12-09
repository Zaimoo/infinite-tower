--!strict
-- ReplicatedStorage/Shared/Util/TowerActionLock.luau
-- Hub-only actions that are locked while the Master is on a tower floor (GDD §4.6, Hero Index): Gem hero summons and
-- the Forge (the Open Forge's rolls, pedestal buys and Auto-Roll, and the Forge Smelter workbench). Pure, so
-- the server handlers, the client buttons and the spec share one rule.
--   * The server asks with TowerFloorService.GetState(player).FloorId and never trusts the client.
--   * The client asks with the replicated "TowerFloorId" character attribute (HubPresence.InTower()) only to
--     disable buttons and explain why; the server check is the real gate.
-- Floor ids 1-50 are tower floors and 60 is the raid arena; 0 (or nil) is the hub and the Fortress Plots.

export type Action = "SUMMON" | "FORGE"

local TowerActionLock = {}

-- The refusal code the server answers with, next to the message (like SQUAD_LOCKED_TOWER).
TowerActionLock.CODE = "LOCKED_IN_TOWER"

local MESSAGES: { [string]: string } = {
	SUMMON = "You can't summon in the tower. Return to the hub first.",
	FORGE = "The Forge is closed while you're in the tower. Return to the hub first.",
}

-- Short button / toast lines for the client.
local SHORT: { [string]: string } = {
	SUMMON = "Return to the hub to summon",
	FORGE = "Return to the hub to use the Forge",
}

-- True for any tower floor or the raid arena: a finite number above 0.
function TowerActionLock.IsTowerFloor(floorId: any): boolean
	return type(floorId) == "number" and floorId == floorId and floorId > 0 and floorId ~= math.huge
end

-- (allowed, message, code). Unknown actions are refused so a typo can't open a gate.
function TowerActionLock.Check(action: any, floorId: any): (boolean, string?, string?)
	local message = if type(action) == "string" then MESSAGES[action] else nil
	if message == nil then
		return false, "Unknown action.", "BAD_REQUEST"
	end
	if TowerActionLock.IsTowerFloor(floorId) then
		return false, message, TowerActionLock.CODE
	end
	return true, nil, nil
end

function TowerActionLock.ShortReason(action: Action): string
	return SHORT[action] or "Return to the hub first"
end

-- Forge Auto-Roll can always be switched off; only switching it on is a Forge action.
function TowerActionLock.CheckAutoRoll(payload: any, floorId: any): (boolean, string?, string?)
	if type(payload) == "table" and payload.Enabled == true then
		return TowerActionLock.Check("FORGE", floorId)
	end
	return true, nil, nil
end

-- The Forge workbench remote: reading state and reconciling receipts stay open everywhere (a pending
-- receipt must always settle); every EXECUTE (promote, auto-promote, equip, lock, undo) is the Forge.
function TowerActionLock.CheckWorkbench(action: any, floorId: any): (boolean, string?, string?)
	if action == "STATE" or action == "RECONCILE" then
		return true, nil, nil
	end
	return TowerActionLock.Check("FORGE", floorId)
end

-- The Wishlist Spark remote: saving the wishlist choice is fine anywhere; claiming the hero is a summon.
function TowerActionLock.CheckWishlist(action: any, floorId: any): (boolean, string?, string?)
	if action == "CLAIM" then
		return TowerActionLock.Check("SUMMON", floorId)
	end
	return true, nil, nil
end

return table.freeze(TowerActionLock)
