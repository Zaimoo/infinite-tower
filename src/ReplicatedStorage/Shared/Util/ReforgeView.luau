--!strict
-- ReplicatedStorage/Shared/Util/ReforgeView.luau
-- Pure selectors behind the Reforge window (StarterPlayerScripts/UI/Reforge, GDD §7.6): the weapon cards
-- (who equips each one, filters, order), the current-vs-new comparison, the pity meter, the odds and the
-- reasons a roll is blocked. No Roblox services, so tests/reforge-view.spec.luau runs it directly.
-- Nothing here grants anything: the server (Core/ReforgeService + ReforgeRules) repeats every rule.

local Config = require(script.Parent.Parent.Config.ReforgeConfig)
local B = require(script.Parent.Parent.Config.StatBalance)
local Rules = require(script.Parent.ReforgeRules)

local View = {}

export type Filter = "ALL" | "EQUIPPED" | "SPARE" | "BARE"
export type Verdict = "UPGRADE" | "DOWNGRADE" | "SIDEGRADE" | "SAME"
export type Entry = {
	UUID: string,
	Artifact: any,
	Owner: any?, -- the hero holding this weapon, when there is one
	Slot: number?, -- the owner's squad slot, when deployed
	Pending: boolean, -- this weapon has a roll waiting to be kept or discarded
}

View.Filters = table.freeze({ "ALL", "EQUIPPED", "SPARE", "BARE" } :: { Filter })
View.FilterLabels = table.freeze({ ALL = "All", EQUIPPED = "Equipped", SPARE = "Spare", BARE = "No enchant" } :: { [string]: string })

-- The cycle the Auto-Reforge enchantment target steps through.
View.AutoEnchantCycle = table.freeze({ "ANY", "KEEN", "VIGOR", "SWIFT", "FOCUS" })

local function pendingOf(profile: any): any?
	local state = type(profile) == "table" and profile.Reforge or nil
	local pending = type(state) == "table" and state.Pending or nil
	if type(pending) == "table" and type(pending.UUID) == "string" and Rules.IsEnchantment(pending.Enchantment) then
		return pending
	end
	return nil
end
View.Pending = pendingOf

-- The squad slot of a deployed hero ("SQUAD_SLOT_2" -> 2).
function View.SquadSlot(hero: any): number?
	if type(hero) ~= "table" or type(hero.Assignment) ~= "string" then return nil end
	local slot = tonumber(string.match(hero.Assignment, "^SQUAD_SLOT_(%d+)$"))
	return if slot and slot >= 1 then slot else nil
end

-- The hero holding `uuid`. The artifact's pointer wins; otherwise any hero that points back at it
-- (lowest UUID first, so the answer is stable when the two pointers disagree).
function View.Owner(profile: any, uuid: string): any?
	if type(profile) ~= "table" then return nil end
	local heroes = if type(profile.Heroes) == "table" then profile.Heroes else {}
	local artifacts = if type(profile.Artifacts) == "table" then profile.Artifacts else {}
	local artifact = artifacts[uuid]
	if type(artifact) == "table" and type(artifact.EquippedHeroUUID) == "string" then
		local hero = heroes[artifact.EquippedHeroUUID]
		if type(hero) == "table" then return hero end
	end
	local best: any? = nil
	local bestId: string? = nil
	for id, hero in heroes do
		if type(hero) == "table" and hero.EquippedArtifactUUID == uuid and (bestId == nil or tostring(id) < bestId) then
			best, bestId = hero, tostring(id)
		end
	end
	return best
end

local function matches(entry: Entry, filter: Filter): boolean
	if filter == "EQUIPPED" then return entry.Owner ~= nil end
	if filter == "SPARE" then return entry.Owner == nil end
	if filter == "BARE" then return not Rules.IsEnchantment(entry.Artifact.Enchantment) end
	return true
end

-- Every weapon as a card entry, filtered, in display order: weapons in the squad first (by slot), then
-- other equipped weapons, then spares; within each group by rarity, stars, name and id. The order does
-- not depend on rolls, so a card never jumps while the Master is rolling on it.
function View.Entries(profile: any, filter: Filter?): { Entry }
	local wanted: Filter = filter or "ALL"
	local pending = pendingOf(profile)
	local list: { Entry } = {}
	local artifacts = if type(profile) == "table" and type(profile.Artifacts) == "table" then profile.Artifacts else {}
	for uuid, artifact in artifacts do
		if type(uuid) == "string" and type(artifact) == "table" then
			local owner = View.Owner(profile, uuid)
			local entry: Entry = {
				UUID = uuid, Artifact = artifact, Owner = owner, Slot = View.SquadSlot(owner),
				Pending = pending ~= nil and pending.UUID == uuid,
			}
			if matches(entry, wanted) then table.insert(list, entry) end
		end
	end
	local function group(entry: Entry): number
		if entry.Slot then return entry.Slot end
		if entry.Owner then return 100 end
		return 200
	end
	table.sort(list, function(a: Entry, b: Entry): boolean
		local ga, gb = group(a), group(b)
		if ga ~= gb then return ga < gb end
		local ra, rb = tonumber(a.Artifact.Rarity) or 1, tonumber(b.Artifact.Rarity) or 1
		if ra ~= rb then return ra > rb end
		local sa, sb = tonumber(a.Artifact.Star) or 1, tonumber(b.Artifact.Star) or 1
		if sa ~= sb then return sa > sb end
		local na, nb = tostring(a.Artifact.DisplayName or ""), tostring(b.Artifact.DisplayName or "")
		if na ~= nb then return na < nb end
		return a.UUID < b.UUID
	end)
	return list
end

-- How many weapons each filter would show (for the chip counts).
function View.Counts(profile: any): { [string]: number }
	local counts: { [string]: number } = { ALL = 0, EQUIPPED = 0, SPARE = 0, BARE = 0 }
	for _, entry in View.Entries(profile, "ALL") do
		for _, filter in View.Filters do
			if matches(entry, filter) then counts[filter] += 1 end
		end
	end
	return counts
end

-- The weapon to show when the window opens or the selection disappears: the one with a waiting roll,
-- else the previous choice if it still exists (and is visible under the filter), else the first card.
function View.PickSelection(profile: any, entries: { Entry }, previous: string?): string?
	local pending = pendingOf(profile)
	local artifacts = if type(profile) == "table" and type(profile.Artifacts) == "table" then profile.Artifacts else {}
	if pending and type(artifacts[pending.UUID]) == "table" then return pending.UUID end
	if previous and type(artifacts[previous]) == "table" then
		for _, entry in entries do
			if entry.UUID == previous then return previous end
		end
	end
	return if entries[1] then entries[1].UUID else nil
end

--------------------------------------------------------------------------------------------------------
-- Enchantment text
--------------------------------------------------------------------------------------------------------

function View.GradeName(enchantment: any): string?
	return if Rules.IsEnchantment(enchantment) then Config.Grades[enchantment.Grade].Name else nil
end

function View.GradeColor(enchantment: any): Color3?
	return if Rules.IsEnchantment(enchantment) then Config.Grades[enchantment.Grade].Color else nil
end

function View.EnchantName(enchantment: any): string?
	return if Rules.IsEnchantment(enchantment) then Config.Enchantments[enchantment.Id].Name else nil
end

-- "+9% damage", or nil.
function View.Effect(enchantment: any): string?
	if not Rules.IsEnchantment(enchantment) then return nil end
	local def = Config.Enchantments[enchantment.Id]
	return string.format(def.Summary, def.Values[enchantment.Grade])
end

-- "Keen +9%" for a card's enchantment strip, or nil.
function View.Short(enchantment: any): string?
	if not Rules.IsEnchantment(enchantment) then return nil end
	return string.format("%s +%d%%", Config.Enchantments[enchantment.Id].Name, Rules.Value(enchantment))
end

-- How a new roll compares with the weapon's enchantment, by grade. A weapon without one is always an upgrade.
function View.Compare(current: any, new: any): Verdict?
	if not Rules.IsEnchantment(new) then return nil end
	if not Rules.IsEnchantment(current) then return "UPGRADE" end
	if new.Grade > current.Grade then return "UPGRADE" end
	if new.Grade < current.Grade then return "DOWNGRADE" end
	return if new.Id == current.Id then "SAME" else "SIDEGRADE"
end

View.VerdictLabels = table.freeze({
	UPGRADE = "Higher grade", DOWNGRADE = "Lower grade", SIDEGRADE = "Same grade", SAME = "Same enchantment",
} :: { [string]: string })

-- True when throwing the waiting roll away (Keep Old, Roll Again, Auto-Roll) loses something worth a
-- confirmation: an Epic-or-better roll (the pity grade) that is a higher grade than the weapon has now.
function View.DiscardNeedsConfirm(current: any, pending: any): boolean
	if not Rules.IsEnchantment(pending) or pending.Grade < Config.PityGrade then return false end
	return View.Compare(current, pending) == "UPGRADE"
end

--------------------------------------------------------------------------------------------------------
-- Pity, odds, cost and blockers
--------------------------------------------------------------------------------------------------------

export type PityInfo = { Count: number, Remaining: number, Fraction: number, Ready: boolean, Label: string }

-- The pity meter. `Remaining` counts this roll: 1 means the next roll is guaranteed.
function View.Pity(pity: any): PityInfo
	local count = if B.Integer(pity, 0, 1e9) then pity else 0
	local ready = Rules.PityReady(count)
	local remaining = math.max(1, Config.PityRolls - count)
	local pityName = Config.Grades[Config.PityGrade].Name
	return {
		Count = count,
		Remaining = remaining,
		Fraction = math.clamp(count / math.max(1, Config.PityRolls - 1), 0, 1),
		Ready = ready,
		Label = if ready then string.format("Next roll: %s or better guaranteed", pityName)
			else string.format("%s or better guaranteed within %d rolls", pityName, remaining),
	}
end

-- "50", "1.8", "0.2": a chance in [0, 1] as a percent with at most one decimal.
function View.FormatPercent(chance: number): string
	local tenths = math.round(chance * 1000)
	return if tenths % 10 == 0 then tostring(tenths // 10) else string.format("%d.%d", tenths // 10, tenths % 10)
end

export type OddsRow = { Grade: number, Name: string, Color: Color3, Percent: string }

function View.Odds(): { OddsRow }
	local rows: { OddsRow } = {}
	for i, chance in Rules.GradeChances() do
		local grade = Config.Grades[i]
		table.insert(rows, { Grade = i, Name = grade.Name, Color = grade.Color, Percent = View.FormatPercent(chance) })
	end
	return rows
end

-- "Epic+ · Any" / "Godly · Keen": the Auto-Reforge stop target.
function View.AutoTargetText(minGrade: any, enchantmentId: any): string
	local cleanGrade, cleanEnchant = Rules.SanitizeAutoFilter(minGrade, enchantmentId)
	local grade = cleanGrade or Config.DefaultAutoMinGrade
	local enchant = cleanEnchant or Config.DefaultAutoEnchantment
	local gradeText = Config.Grades[grade].Name .. (if grade < #Config.Grades then "+" else "")
	local enchantText = if enchant == "ANY" then "Any" else Config.Enchantments[enchant].Name
	return gradeText .. " · " .. enchantText
end

-- Why `uuid` cannot be rolled right now, or nil when it can. Mirrors ReforgeRules.Roll's checks.
function View.RollBlock(profile: any, uuid: string?): string?
	if type(profile) ~= "table" or not uuid then return "Choose a weapon." end
	local artifact = type(profile.Artifacts) == "table" and profile.Artifacts[uuid] or nil
	if type(artifact) ~= "table" then return "That weapon is not in your Backpack." end
	local pending = pendingOf(profile)
	if pending and pending.UUID ~= uuid then
		local other = profile.Artifacts[pending.UUID]
		local name = if type(other) == "table" and type(other.DisplayName) == "string" then other.DisplayName else "another weapon"
		return string.format("Keep or discard your roll on %s first.", name)
	end
	local gold = if type(profile.Currencies) == "table" and B.Finite(profile.Currencies.Gold) then profile.Currencies.Gold else 0
	local cost = Rules.Cost(artifact)
	if gold < cost then return string.format("Need %s more Gold.", B.Format(cost - gold)) end
	return nil
end

return table.freeze(View)
