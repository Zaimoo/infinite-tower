--!strict
-- tests/reforge-view.spec.luau
-- The Reforge window's selectors (Shared/Util/ReforgeView, GDD §7.6): weapon cards with their owners,
-- filters and order, the opening selection, the current-vs-new comparison, discard confirmations,
-- the pity meter, the odds text and the roll blockers.

local Config = require(nodes["ReplicatedStorage.Shared.Config.ReforgeConfig"])
local Rules = require(nodes["ReplicatedStorage.Shared.Util.ReforgeRules"])
local View = require(nodes["ReplicatedStorage.Shared.Util.ReforgeView"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function profile(): any
	return {
		Currencies = { Gold = 1e9, Gems = 0 },
		Heroes = {
			h1 = { UUID = "h1", DisplayName = "Aria", TemplateId = "hero_a", Archetype = "Vanguard", Level = 10, Stars = 3, Assignment = "SQUAD_SLOT_2", EquippedArtifactUUID = "sword" },
			h2 = { UUID = "h2", DisplayName = "Bram", TemplateId = "hero_b", Archetype = "Marksman", Level = 4, Stars = 1, Assignment = "SQUAD_SLOT_1", EquippedArtifactUUID = "bow" },
			h3 = { UUID = "h3", DisplayName = "Cale", TemplateId = "hero_c", Archetype = "Healer", Level = 1, Stars = 1, Assignment = "IDLE", EquippedArtifactUUID = "tome" },
		},
		Artifacts = {
			sword = { UUID = "sword", DisplayName = "Rusty Sword", Type = "SWORD_SHIELD", Rarity = 1, Star = 1, EquippedHeroUUID = "h1" },
			bow = { UUID = "bow", DisplayName = "Old Bow", Type = "BOW", Rarity = 2, Star = 1, EquippedHeroUUID = "h2", Enchantment = { Id = "KEEN", Grade = 3 } },
			-- Only the hero points at the tome: the owner is still found.
			tome = { UUID = "tome", DisplayName = "Tome", Type = "TOME", Rarity = 1, Star = 1 },
			axe = { UUID = "axe", DisplayName = "Great Axe", Type = "AXE", Rarity = 5, Star = 2 },
			dagger = { UUID = "dagger", DisplayName = "Dagger", Type = "DAGGERS", Rarity = 5, Star = 4, Enchantment = { Id = "SWIFT", Grade = 1 } },
		},
		Reforge = { Pity = 0, Rolls = 0 },
	}
end

local function ids(entries: { any }): string
	local out = {}
	for _, entry in entries do table.insert(out, entry.UUID) end
	return table.concat(out, ",")
end

test("reforge view: owners come from either pointer, and squad slots are read from the assignment", function()
	local p = profile()
	assert(View.Owner(p, "sword").UUID == "h1", "artifact pointer")
	assert(View.Owner(p, "tome").UUID == "h3", "hero pointer alone still finds the owner")
	assert(View.Owner(p, "axe") == nil, "spare weapon has no owner")
	p.Artifacts.axe.EquippedHeroUUID = "missing"
	assert(View.Owner(p, "axe") == nil, "a pointer to a missing hero is no owner")
	assert(View.SquadSlot(p.Heroes.h1) == 2 and View.SquadSlot(p.Heroes.h3) == nil and View.SquadSlot(nil) == nil)
end)

test("reforge view: cards list squad weapons by slot, then other equipped, then spares by rarity and stars", function()
	local p = profile()
	assert(ids(View.Entries(p)) == "bow,sword,tome,dagger,axe", ids(View.Entries(p)))
	local first = View.Entries(p)[1]
	assert(first.Owner.UUID == "h2" and first.Slot == 1 and first.Pending == false)
	-- A waiting roll marks its card but never reorders the list.
	p.Reforge.Pending = { UUID = "axe", Enchantment = { Id = "FOCUS", Grade = 2 } }
	local entries = View.Entries(p)
	assert(ids(entries) == "bow,sword,tome,dagger,axe")
	assert(entries[5].Pending == true and entries[1].Pending == false)
end)

test("reforge view: filters and their counts", function()
	local p = profile()
	assert(ids(View.Entries(p, "EQUIPPED")) == "bow,sword,tome")
	assert(ids(View.Entries(p, "SPARE")) == "dagger,axe")
	assert(ids(View.Entries(p, "BARE")) == "sword,tome,axe")
	local counts = View.Counts(p)
	assert(counts.ALL == 5 and counts.EQUIPPED == 3 and counts.SPARE == 2 and counts.BARE == 3)
	for _, filter in View.Filters do assert(View.FilterLabels[filter], "label for " .. filter) end
	assert(#View.Entries({}) == 0 and #View.Entries(nil) == 0, "no profile, no cards")
end)

test("reforge view: the opening selection prefers the waiting roll, then the last pick, then the first card", function()
	local p = profile()
	local all = View.Entries(p)
	assert(View.PickSelection(p, all, nil) == "bow")
	assert(View.PickSelection(p, all, "axe") == "axe")
	assert(View.PickSelection(p, all, "sold") == "bow", "a weapon that is gone falls back to the first card")
	assert(View.PickSelection(p, View.Entries(p, "SPARE"), "bow") == "dagger", "a pick hidden by the filter falls back")
	p.Reforge.Pending = { UUID = "tome", Enchantment = { Id = "VIGOR", Grade = 1 } }
	assert(View.PickSelection(p, View.Entries(p, "SPARE"), "axe") == "tome", "the waiting roll always wins")
	assert(View.PickSelection({ Artifacts = {} }, {}, nil) == nil)
end)

test("reforge view: comparison verdicts and when discarding asks first", function()
	local rare = { Id = "KEEN", Grade = 3 }
	local epic = { Id = "VIGOR", Grade = 4 }
	assert(View.Compare(nil, rare) == "UPGRADE")
	assert(View.Compare(rare, epic) == "UPGRADE")
	assert(View.Compare(epic, rare) == "DOWNGRADE")
	assert(View.Compare(rare, { Id = "FOCUS", Grade = 3 }) == "SIDEGRADE")
	assert(View.Compare(rare, { Id = "KEEN", Grade = 3 }) == "SAME")
	assert(View.Compare(rare, nil) == nil and View.Compare(rare, { Id = "NOPE", Grade = 2 }) == nil)
	for _, verdict in { "UPGRADE", "DOWNGRADE", "SIDEGRADE", "SAME" } do assert(View.VerdictLabels[verdict]) end
	-- Only a better roll at the pity grade or above is worth a confirmation.
	assert(View.DiscardNeedsConfirm(nil, epic) == true)
	assert(View.DiscardNeedsConfirm(rare, epic) == true)
	assert(View.DiscardNeedsConfirm(nil, rare) == false, "below Epic never asks")
	assert(View.DiscardNeedsConfirm({ Id = "KEEN", Grade = 5 }, epic) == false, "a worse roll never asks")
	assert(View.DiscardNeedsConfirm(epic, { Id = "KEEN", Grade = 4 }) == false, "same grade never asks")
	assert(Config.PityGrade == 4)
end)

test("reforge view: enchantment text", function()
	local keen = { Id = "KEEN", Grade = 4 }
	assert(View.Short(keen) == "Keen +9%", tostring(View.Short(keen)))
	assert(View.Effect(keen) == "+9% damage", tostring(View.Effect(keen)))
	assert(View.EnchantName(keen) == "Keen" and View.GradeName(keen) == "Epic")
	assert(View.GradeColor(keen) == Config.Grades[4].Color)
	assert(View.Effect({ Id = "FOCUS", Grade = 6 }) == "+25% Skill Gauge charge")
	assert(View.Short(nil) == nil and View.Effect(nil) == nil and View.GradeName(nil) == nil and View.GradeColor(nil) == nil)
end)

test("reforge view: the pity meter counts down to the guaranteed roll", function()
	local fresh = View.Pity(0)
	assert(fresh.Remaining == Config.PityRolls and fresh.Fraction == 0 and not fresh.Ready)
	assert(fresh.Label == "Epic or better guaranteed within 50 rolls", fresh.Label)
	local ready = View.Pity(Config.PityRolls - 1)
	assert(ready.Ready and ready.Fraction == 1 and ready.Remaining == 1)
	assert(ready.Label == "Next roll: Epic or better guaranteed", ready.Label)
	assert(View.Pity(nil).Count == 0 and View.Pity(-3).Count == 0 and View.Pity(0 / 0).Count == 0, "damaged values read as 0")
	-- Agrees with the rules: the roll the meter calls guaranteed is the one RollGrade forces.
	for pity = 0, Config.PityRolls do
		assert(View.Pity(pity).Ready == Rules.PityReady(pity))
	end
end)

test("reforge view: odds rows match the rules and read cleanly", function()
	local rows = View.Odds()
	assert(#rows == #Config.Grades)
	local text = {}
	for _, row in rows do table.insert(text, row.Name .. " " .. row.Percent) end
	assert(table.concat(text, ", ") == "Common 50, Uncommon 28, Rare 14, Epic 6, Legendary 1.8, Godly 0.2", table.concat(text, ", "))
	assert(View.FormatPercent(0.5) == "50" and View.FormatPercent(0.018) == "1.8" and View.FormatPercent(0.002) == "0.2")
end)

test("reforge view: auto target text and the enchantment cycle", function()
	assert(View.AutoTargetText(4, "ANY") == "Epic+ · Any")
	assert(View.AutoTargetText(6, "keen") == "Godly · Keen", "the top grade has no plus, ids are case-insensitive")
	assert(View.AutoTargetText(nil, nil) == "Epic+ · Any", "defaults")
	assert(View.AutoTargetText(99, "NOPE") == "Epic+ · Any", "damaged values fall back to defaults")
	for _, id in View.AutoEnchantCycle do
		local _, clean = Rules.SanitizeAutoFilter(nil, id)
		assert(clean == id, "every cycle step is a valid target: " .. id)
	end
end)

test("reforge view: roll blockers mirror the rules", function()
	local p = profile()
	assert(View.RollBlock(p, "axe") == nil)
	assert(View.RollBlock(p, nil) == "Choose a weapon.")
	assert(View.RollBlock(p, "sold") == "That weapon is not in your Backpack.")
	p.Reforge.Pending = { UUID = "bow", Enchantment = { Id = "KEEN", Grade = 1 } }
	assert(View.RollBlock(p, "axe") == "Keep or discard your roll on Old Bow first.")
	assert(View.RollBlock(p, "bow") == nil, "rolling again on the waiting weapon is allowed")
	p.Reforge.Pending = nil
	local cost = Rules.Cost(p.Artifacts.axe)
	p.Currencies.Gold = cost - 1
	assert(View.RollBlock(p, "axe") == "Need 1 more Gold.", tostring(View.RollBlock(p, "axe")))
	p.Currencies.Gold = cost
	assert(View.RollBlock(p, "axe") == nil)
	-- Whatever the view says, the rules agree.
	local ok = Rules.Roll(p, "axe", 0.1, 0.1)
	assert(ok == true)
	assert(View.RollBlock(p, "sword") ~= nil and select(1, Rules.Roll(p, "sword", 0.1, 0.1)) == false)
end)

print(string.format("reforge-view.spec: %d passed", passed))
