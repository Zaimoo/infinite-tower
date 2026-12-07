--!strict
-- ReplicatedStorage/Shared/Util/TravelGuard.luau
-- Pure server-authoritative guard for fast travel while carrying contested relics (hub-polish Step 1B,
-- Relic Satchel). Rejects unconfirmed travel (including legacy clients) without dropping cargo,
-- mints a short-lived single-use confirmation token bound to (player, destination, sorted satchel
-- relic ids), and detects stale tokens, expired tokens, destination changes, and satchel swaps.

export type NormalizedDestination = "Island" | "Hub" | "TowerGate"

export type CarriedRelic = {
	RelicId: number,
	TierId: string,
	DisplayName: string,
}

export type CarriedInput = CarriedRelic | { CarriedRelic }

export type RequestOptions = {
	RequestId: string?,
	ConfirmToken: string?,
	ConfirmRelicId: number?,
	ConfirmSatchelKey: string?,
}

export type Decision = {
	Action: "ALLOW" | "REQUIRE_CONFIRM" | "DENY",
	Destination: NormalizedDestination?,
	ShouldDropRelic: boolean,
	ExpectedRelicId: number?,
	ExpectedRelicCount: number?,
	SatchelKey: string?,
	Reason: string?,
	ConfirmToken: string?,
	RelicId: number?,
	RelicTierId: string?,
	RelicName: string?,
	RelicCount: number?,
}

type PendingConsent = {
	Token: string,
	Destination: NormalizedDestination,
	SatchelKey: string,
	RelicId: number,
	RelicCount: number,
	ExpiresAt: number,
}

export type Guard = {
	Evaluate: (
		self: Guard,
		userId: number,
		destination: any,
		now: number,
		opts: RequestOptions?,
		carriedRelic: CarriedInput?
	) -> Decision,
	Cancel: (self: Guard, userId: number) -> (),
	Forget: (self: Guard, userId: number) -> (),
	PendingCount: (self: Guard) -> number,
}

local TravelGuard = {}

TravelGuard.CONFIRM_TTL_SECONDS = 15

local VALID_DESTINATIONS: { [string]: NormalizedDestination } = {
	Island = "Island",
	Hub = "Hub",
	Tower = "TowerGate",
	TowerGate = "TowerGate",
}

function TravelGuard.NormalizeDestination(destination: any): NormalizedDestination?
	if type(destination) ~= "string" then
		return nil
	end
	return VALID_DESTINATIONS[destination]
end

local function cleanShortString(value: any, maxLen: number): string?
	if type(value) ~= "string" then
		return nil
	end
	if #value == 0 or #value > maxLen then
		return nil
	end
	return value
end

-- Accepts either a single CarriedRelic or an array of CarriedRelic records.
local function normalizeCarried(raw: any): { CarriedRelic }?
	if type(raw) ~= "table" then
		return nil
	end
	if raw.RelicId ~= nil then
		return { raw :: CarriedRelic }
	end
	if #raw == 0 then
		return nil
	end
	return raw :: { CarriedRelic }
end

-- Deterministic token binding key: sorted RelicIds joined by commas (e.g. "101,104,109").
function TravelGuard.SatchelKey(relics: { CarriedRelic }): string
	local ids = table.create(#relics)
	for i, relic in ipairs(relics) do
		ids[i] = relic.RelicId
	end
	table.sort(ids)
	local parts = table.create(#ids)
	for i, id in ipairs(ids) do
		parts[i] = tostring(id)
	end
	return table.concat(parts, ",")
end

function TravelGuard.ParseRequestOptions(raw: any): RequestOptions
	if type(raw) ~= "table" then
		return {}
	end
	local relicId = raw.ConfirmRelicId
	local validRelicId: number? = nil
	if type(relicId) == "number" and relicId == relicId and math.abs(relicId) ~= math.huge and relicId > 0 and math.floor(relicId) == relicId then
		validRelicId = relicId
	end
	return {
		RequestId = cleanShortString(raw.RequestId, 64),
		ConfirmToken = cleanShortString(raw.ConfirmToken, 64),
		ConfirmRelicId = validRelicId,
		ConfirmSatchelKey = cleanShortString(raw.ConfirmSatchelKey, 128),
	}
end

function TravelGuard.new(config: { TtlSeconds: number?, NextToken: (() -> string)? }?): Guard
	local ttl = if config and type(config.TtlSeconds) == "number" and config.TtlSeconds > 0
		then config.TtlSeconds
		else TravelGuard.CONFIRM_TTL_SECONDS
	local serial = 0
	local nextToken = if config and type(config.NextToken) == "function"
		then config.NextToken
		else function(): string
			serial += 1
			return string.format("tg_%d_%d", serial, math.random(100000, 999999))
		end

	local pendingByUser: { [number]: PendingConsent } = {}

	local function issueConfirmation(
		userId: number,
		dest: NormalizedDestination,
		now: number,
		relics: { CarriedRelic },
		satchelKey: string,
		reason: string
	): Decision
		local token = nextToken()
		local count = #relics
		local top = relics[count]
		pendingByUser[userId] = {
			Token = token,
			Destination = dest,
			SatchelKey = satchelKey,
			RelicId = top.RelicId,
			RelicCount = count,
			ExpiresAt = now + ttl,
		}
		return {
			Action = "REQUIRE_CONFIRM",
			Destination = dest,
			ShouldDropRelic = false,
			Reason = reason,
			ConfirmToken = token,
			SatchelKey = satchelKey,
			RelicId = top.RelicId,
			RelicTierId = top.TierId,
			RelicName = if count == 1 then top.DisplayName else string.format("%d relics", count),
			RelicCount = count,
		}
	end

	local guard = {} :: any

	function guard:Evaluate(
		userId: number,
		destination: any,
		now: number,
		opts: RequestOptions?,
		carriedRelic: CarriedInput?
	): Decision
		local normDest = TravelGuard.NormalizeDestination(destination)
		if not normDest then
			return {
				Action = "DENY",
				ShouldDropRelic = false,
				Reason = "INVALID_DESTINATION",
			}
		end

		local relics = normalizeCarried(carriedRelic)
		-- Ordinary travel (not carrying any relic): always 1-tap, clears any leftover consent.
		if relics == nil then
			pendingByUser[userId] = nil
			return {
				Action = "ALLOW",
				Destination = normDest,
				ShouldDropRelic = false,
			}
		end

		local satchelKey = TravelGuard.SatchelKey(relics)
		local token = if opts then opts.ConfirmToken else nil
		if token == nil then
			-- Unconfirmed request (including legacy clients): never drop cargo automatically.
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "CARRYING_RELIC")
		end

		-- Consume any pending consent on every confirmation attempt (single-use).
		local pending = pendingByUser[userId]
		pendingByUser[userId] = nil

		if not pending or pending.Token ~= token then
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "TOKEN_INVALID")
		end
		if now > pending.ExpiresAt then
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "TOKEN_EXPIRED")
		end
		if pending.Destination ~= normDest then
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "DESTINATION_MISMATCH")
		end
		if pending.SatchelKey ~= satchelKey then
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "RELIC_CHANGED")
		end
		if opts and opts.ConfirmSatchelKey ~= nil and opts.ConfirmSatchelKey ~= satchelKey then
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "RELIC_CHANGED")
		end
		if opts and opts.ConfirmSatchelKey == nil and opts.ConfirmRelicId ~= nil and (#relics ~= 1 or opts.ConfirmRelicId ~= relics[1].RelicId) then
			return issueConfirmation(userId, normDest, now, relics, satchelKey, "RELIC_CHANGED")
		end

		local top = relics[#relics]
		return {
			Action = "ALLOW",
			Destination = normDest,
			ShouldDropRelic = true,
			ExpectedRelicId = top.RelicId,
			ExpectedRelicCount = #relics,
			SatchelKey = satchelKey,
		}
	end

	function guard:Cancel(userId: number)
		pendingByUser[userId] = nil
	end

	function guard:Forget(userId: number)
		pendingByUser[userId] = nil
	end

	function guard:PendingCount(): number
		local n = 0
		for _ in pendingByUser do
			n += 1
		end
		return n
	end

	return guard :: Guard
end

return TravelGuard
