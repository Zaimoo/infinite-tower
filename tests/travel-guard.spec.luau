--!strict
-- tests/travel-guard.spec.luau
-- Guarded relic fast travel (hub-polish Step 1B): single-tap ordinary travel, rejection of
-- unconfirmed/legacy requests while carrying, single-use tokens tied to player + destination + RelicId,
-- expiry, same-tier swaps, late pickups, cancellation, and retries.

local TravelGuard = require(nodes["ReplicatedStorage.Shared.Util.TravelGuard"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function makeGuard()
	local n = 0
	return TravelGuard.new({
		TtlSeconds = 15,
		NextToken = function()
			n += 1
			return "tok_" .. tostring(n)
		end,
	})
end

local RELIC_A = { RelicId = 101, TierId = "APEX_CORE", DisplayName = "Apex Core" }
local RELIC_B_SAME_TIER = { RelicId = 102, TierId = "APEX_CORE", DisplayName = "Apex Core" }

test("ordinary travel without a relic stays single-tap", function()
	local g = makeGuard()
	local d = g:Evaluate(1, "Hub", 100, nil, nil)
	assert(d.Action == "ALLOW" and not d.ShouldDropRelic and d.Destination == "Hub")
	local t = g:Evaluate(1, "Tower", 101, nil, nil)
	assert(t.Action == "ALLOW" and t.Destination == "TowerGate")
end)

test("unconfirmed and legacy requests while carrying are rejected without dropping", function()
	local g = makeGuard()
	-- Legacy client sends nil opts
	local d = g:Evaluate(1, "Island", 100, nil, RELIC_A)
	assert(d.Action == "REQUIRE_CONFIRM" and not d.ShouldDropRelic)
	assert(d.Reason == "CARRYING_RELIC")
	assert(d.ConfirmToken == "tok_1" and d.RelicId == 101 and d.RelicName == "Apex Core")
end)

test("matching confirmation allows travel, drops relic, and consumes token once", function()
	local g = makeGuard()
	local first = g:Evaluate(1, "Tower", 100, nil, RELIC_A)
	assert(first.ConfirmToken == "tok_1")

	-- Tower and TowerGate normalize to the same destination
	local ok = g:Evaluate(1, "TowerGate", 105, { ConfirmToken = "tok_1", ConfirmRelicId = 101 }, RELIC_A)
	assert(ok.Action == "ALLOW" and ok.ShouldDropRelic and ok.ExpectedRelicId == 101)
	assert(g:PendingCount() == 0, "token consumed")

	-- Replaying the exact same token on retry must never drop again
	local replay = g:Evaluate(1, "TowerGate", 106, { ConfirmToken = "tok_1", ConfirmRelicId = 101 }, RELIC_A)
	assert(replay.Action == "REQUIRE_CONFIRM" and not replay.ShouldDropRelic and replay.Reason == "TOKEN_INVALID")
end)

test("same-tier relic swap aborts drop and re-challenges for the new relic", function()
	local g = makeGuard()
	local first = g:Evaluate(1, "Hub", 100, nil, RELIC_A)
	assert(first.ConfirmToken == "tok_1")

	local swapped = g:Evaluate(1, "Hub", 102, { ConfirmToken = "tok_1", ConfirmRelicId = 101 }, RELIC_B_SAME_TIER)
	assert(swapped.Action == "REQUIRE_CONFIRM" and not swapped.ShouldDropRelic)
	assert(swapped.Reason == "RELIC_CHANGED", tostring(swapped.Reason))
	assert(swapped.RelicId == 102 and swapped.ConfirmToken == "tok_2")
end)

test("destination mismatch and expiry refuse drop", function()
	local g = makeGuard()
	g:Evaluate(1, "Hub", 100, nil, RELIC_A)
	local wrongDest = g:Evaluate(1, "Island", 102, { ConfirmToken = "tok_1", ConfirmRelicId = 101 }, RELIC_A)
	assert(wrongDest.Action == "REQUIRE_CONFIRM" and not wrongDest.ShouldDropRelic and wrongDest.Reason == "DESTINATION_MISMATCH")

	local expired = g:Evaluate(1, "Island", 200, { ConfirmToken = wrongDest.ConfirmToken, ConfirmRelicId = 101 }, RELIC_A)
	assert(expired.Action == "REQUIRE_CONFIRM" and not expired.ShouldDropRelic and expired.Reason == "TOKEN_EXPIRED")
end)

test("tokens are isolated per player and cleared on Cancel/Forget", function()
	local g = makeGuard()
	local p1 = g:Evaluate(1, "Hub", 100, nil, RELIC_A)
	local steal = g:Evaluate(2, "Hub", 101, { ConfirmToken = p1.ConfirmToken, ConfirmRelicId = 101 }, RELIC_A)
	assert(steal.Action == "REQUIRE_CONFIRM" and not steal.ShouldDropRelic and steal.Reason == "TOKEN_INVALID")
	g:Cancel(1)
	g:Forget(2)
	assert(g:PendingCount() == 0)
end)

test("ParseRequestOptions rejects malformed values safely", function()
	local bad = TravelGuard.ParseRequestOptions({
		RequestId = 123,
		ConfirmToken = string.rep("x", 100),
		ConfirmRelicId = 0 / 0,
	})
	assert(bad.RequestId == nil and bad.ConfirmToken == nil and bad.ConfirmRelicId == nil)
	local good = TravelGuard.ParseRequestOptions({
		RequestId = "req-1",
		ConfirmToken = "tok_9",
		ConfirmRelicId = 42,
		ConfirmSatchelKey = "101,102,105",
	})
	assert(good.RequestId == "req-1" and good.ConfirmToken == "tok_9" and good.ConfirmRelicId == 42 and good.ConfirmSatchelKey == "101,102,105")
end)

test("multi-relic satchel binds confirmation token to sorted relic ids and reports count", function()
	local g = makeGuard()
	local r1 = { RelicId = 305, TierId = "MANA_GEODE", DisplayName = "Mana Geode" }
	local r2 = { RelicId = 101, TierId = "CURSED_URN", DisplayName = "Cursed Urn" }
	local r3 = { RelicId = 204, TierId = "ABYSSAL_CORE", DisplayName = "Abyssal Core" }
	local r4 = { RelicId = 409, TierId = "MANA_GEODE", DisplayName = "Mana Geode" }

	local first = g:Evaluate(1, "Hub", 100, nil, { r1, r2, r3 })
	assert(first.Action == "REQUIRE_CONFIRM" and first.RelicCount == 3 and first.RelicName == "3 relics")
	assert(first.SatchelKey == "101,204,305", "sorted satchel key, got " .. tostring(first.SatchelKey))

	-- Picking up a 4th relic invalidates the confirmation token with RELIC_CHANGED
	local changed = g:Evaluate(1, "Hub", 102, { ConfirmToken = first.ConfirmToken, ConfirmSatchelKey = first.SatchelKey }, { r1, r2, r3, r4 })
	assert(changed.Action == "REQUIRE_CONFIRM" and not changed.ShouldDropRelic and changed.Reason == "RELIC_CHANGED")
	assert(changed.RelicCount == 4 and changed.SatchelKey == "101,204,305,409")

	-- Confirming with the exact satchel set (even in a different pickup order) allows and drops all
	local ok = g:Evaluate(1, "Hub", 105, { ConfirmToken = changed.ConfirmToken, ConfirmSatchelKey = changed.SatchelKey }, { r4, r2, r1, r3 })
	assert(ok.Action == "ALLOW" and ok.ShouldDropRelic and ok.ExpectedRelicCount == 4)
end)

print(string.format("travel-guard.spec: %d passed", passed))
