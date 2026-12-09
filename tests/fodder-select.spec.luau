--!strict
-- tests/fodder-select.spec.luau
-- The Pit's quick select (GDD §4.2a): Common / Uncommon / Rare chips and Fill to Cap (FodderSelectRules),
-- plus the picker's squad sections (HeroPickerFilter.Classify / Group).

local Rules = require(nodes["ReplicatedStorage.Shared.Util.FodderSelectRules"])
local Filter = require(nodes["ReplicatedStorage.Shared.Util.HeroPickerFilter"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function hero(uuid: string, rarity: number, stars: number, level: number, fields: any?): any
	local h = { UUID = uuid, TemplateId = "hero_catio", Archetype = "Striker", Rarity = rarity, Stars = stars, Level = level, XP = 0, OverflowXP = 0 }
	for k, v in fields or {} do h[k] = v end
	return h
end

local heroes = {
	hero("c1", 1, 1, 3),
	hero("c0", 1, 1, 1),
	hero("c2", 1, 2, 1),
	hero("u", 2, 1, 1),
	hero("r1", 3, 1, 1),
	hero("r3", 3, 3, 1), -- effective 5★: asks for confirmation, never auto-picked
	hero("s", 4, 1, 1), -- Superior: no chip
	hero("locked", 1, 1, 1, { Locked = true }),
	hero("armed", 1, 1, 1, { EquippedArtifactUUID = "w1" }),
	hero("mirror", 1, 1, 1, { TemplateId = "hero_isabelle" }),
}
local byId: { [string]: any } = {}
for _, h in heroes do byId[h.UUID] = h end
local function eligible(h: any): boolean return not h.Locked end
local function armed(h: any): boolean return h.EquippedArtifactUUID ~= nil end
local pool = Rules.Pool(heroes, eligible, armed)

local function ids(list: { any }): string
	local out = {}
	for _, v in list do table.insert(out, if type(v) == "table" then v.UUID else v) end
	return table.concat(out, ",")
end

test("chips map Common, Uncommon and Rare; Superior and up have none", function()
	assert(Rules.Bucket(byId.c0) == "COMMON" and Rules.Bucket(byId.u) == "UNCOMMON" and Rules.Bucket(byId.r1) == "RARE")
	assert(Rules.Bucket(byId.s) == nil)
end)

test("only safe heroes are pooled, weakest first", function()
	-- c0 (eff 1, Lv1), c1 (eff 1, Lv3), then eff 2 by id: c2, u; then r1 (eff 3).
	assert(ids(pool) == "c0,c1,c2,u,r1", ids(pool))
	assert(not Rules.IsSafe(byId.r3, true, false), "5★ effective needs the manual confirm")
	assert(not Rules.IsSafe(byId.armed, true, true) and not Rules.IsSafe(byId.locked, false, false))
	assert(not Rules.IsSafe(byId.mirror, true, false), "mirror heroes are never fodder picks")
end)

test("a chip stops once the recipient reaches its level cap", function()
	-- Lv 9 with 1,000 / 1,210 EXP: c0 gives 116 EXP (92.5% efficiency), so c1 (171) is needed to reach the cap.
	local recipient = hero("rec", 3, 1, 9, { XP = 1000, Archetype = "Healer" })
	local donors, added, stop = Rules.Add(recipient, pool, {}, byId, { Bucket = "COMMON" })
	assert(ids(donors) == "c0,c1" and added == 2 and stop == "CAP", ids(donors) .. " " .. stop)
	local again, more, stop2 = Rules.Add(recipient, pool, donors, byId, { Bucket = "UNCOMMON" })
	assert(ids(again) == "c0,c1" and more == 0 and stop2 == "CAP", "already capped adds nothing")
end)

test("fill to cap takes every chip and respects the donor limit", function()
	local recipient = hero("rec", 3, 1, 1, { Archetype = "Healer" })
	local donors, added, stop = Rules.Add(recipient, pool, {}, byId, { MaxDonors = 3 })
	assert(ids(donors) == "c0,c1,c2" and added == 3 and stop == "LIMIT", ids(donors))
	local all, count, stop2 = Rules.Add(recipient, pool, { "s" }, byId)
	assert(ids(all) == "s,c0,c1,c2,u,r1" and count == 5 and stop2 == "NONE", ids(all))
end)

test("counts per chip and removing one chip's heroes", function()
	local counts = Rules.Counts(pool, { "c0", "armed", "u" }, byId)
	assert(counts.COMMON.Total == 3 and counts.COMMON.Selected == 2, "hand-picked armed Common counts as selected")
	assert(counts.UNCOMMON.Total == 1 and counts.UNCOMMON.Selected == 1 and counts.RARE.Total == 1 and counts.RARE.Selected == 0)
	local left, removed = Rules.Remove({ "c0", "u", "armed", "s" }, byId, "COMMON")
	assert(ids(left) == "u,s" and removed == 2, ids(left))
end)

test("picker sections: squad by slot, facilities, bench", function()
	local profile = { DeployedSquadOrder = { "legacy" }, Facilities = { F = { AssignedHeroUUIDs = { "worker2" } } } }
	local function classify(uuid: string, assignment: string?): (string, number?)
		return Filter.Classify({ UUID = uuid, Assignment = assignment }, profile)
	end
	local s, slot = classify("a", "SQUAD_SLOT_3")
	assert(s == "SQUAD" and slot == 3)
	s, slot = classify("legacy", "BENCHED")
	assert(s == "SQUAD" and slot == 1, "DeployedSquadOrder index is the fallback slot")
	assert(classify("w", "FACILITY_MARKET") == "FACILITY" and classify("worker2", "BENCHED") == "FACILITY")
	assert(classify("b", "BENCHED") == "BENCH" and classify("n", nil) == "BENCH")

	local entries = {
		{ UUID = "b1", Section = "BENCH" }, { UUID = "q2", Section = "SQUAD", SquadSlot = 2 },
		{ UUID = "f1", Section = "FACILITY" }, { UUID = "q1", Section = "SQUAD", SquadSlot = 1 }, { UUID = "b2" },
	}
	local groups = Filter.Group(entries)
	assert(#groups == 3 and groups[1].Key == "SQUAD" and groups[2].Key == "BENCH" and groups[3].Key == "FACILITY")
	assert(ids(groups[1].Entries) == "q1,q2", "squad keeps slot order")
	assert(ids(groups[2].Entries) == "b1,b2", "no section means the bench")
	assert(#Filter.Group({ { UUID = "x", Section = "BENCH" } }) == 1, "empty sections are dropped")
end)

print(string.format("fodder-select: %d passed", passed))
