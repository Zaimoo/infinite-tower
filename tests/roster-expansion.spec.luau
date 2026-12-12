-- tests/roster-expansion.spec.luau
-- The eleven Common-Superior heroes of docs/hero-roster-expansion-concept.md (GDD §4.1, §4.4): seeds and
-- banner pools at their rarity, kits on the archetype budget, the three budget-neutral twists (Orin's three
-- bolts, Corvin's two cuts, Celeste's split mend), and attack clips that land on the server's beats.
local Catalog = require(nodes["ReplicatedStorage.Shared.Config.HeroCatalog"])
local Skills = require(nodes["ReplicatedStorage.Shared.Config.ArchetypeCombatSkills"])
local Effects = require(nodes["ServerScriptService.Combat.HeroSkillEffects"])
local HeroClips = require(nodes["ReplicatedStorage.Assets.HeroRig.HeroClips"])
local HeroActionTiming = require(nodes["ReplicatedStorage.Shared.Util.HeroActionTiming"])

local passed, failed = 0, 0
local function check(condition, message)
	assert(condition, message or "Expected condition to be true")
end
local function near(a, b, message)
	check(math.abs(a - b) < 1e-6, `{message} ({a} vs {b})`)
end
local function test(name, callback)
	local ok, result = pcall(callback)
	if ok then passed += 1; print("PASS " .. name)
	else failed += 1; print("FAIL " .. name .. "\n" .. tostring(result)) end
end

local WEAPON = { Vanguard = "SWORD_SHIELD", Striker = "DAGGERS", Marksman = "BOW", Berserker = "AXE", Scholar = "STAFF", Healer = "TOME" }
-- heroId, banner, rarity, archetype, Basic, Special, Skill
local ROSTER = {
	{ "hero_bram", "STANDARD", 1, "Vanguard", "Watchman's Cut", "Gatebreaker Shove", "Palisade Stand" },
	{ "hero_kestrel", "STANDARD", 1, "Marksman", "Featherline Shot", "Split-Shaft Volley", "Watchfire Rain" },
	{ "hero_corvin", "STANDARD", 2, "Striker", "Gutter Flick", "Cross-Street Feint", "Cobblestone Flurry" },
	{ "hero_tamsin", "STANDARD", 3, "Healer", "Lampfire Bolt", "Oil-Wick Balm", "Lampkeeper's Vigil" },
	{ "hero_orin", "STANDARD", 4, "Scholar", "Copper-Arc Spark", "Forked Cairn-Bolt", "Highland Tempest" },
	{ "hero_pell", "LIMITED", 1, "Vanguard", "Starplate Slash", "Astrolabe Bash", "Halcyr Ward" },
	{ "hero_mira", "LIMITED", 1, "Striker", "Comet Nick", "Shooting-Star Cross", "Meteor Dash" },
	{ "hero_wren", "LIMITED", 1, "Scholar", "Star-Ink Dart", "Constellation Snap", "Fallen Almanac" },
	{ "hero_draxen", "LIMITED", 2, "Berserker", "Sky-Iron Hew", "Crater Drop", "Starfall Rupture" },
	{ "hero_lyra", "LIMITED", 3, "Marksman", "Dusk-Feather Arrow", "Moon-Pierce Volley", "Lunar Hail" },
	{ "hero_celeste", "LIMITED", 4, "Healer", "Vesper Chime", "Twin Star-Hymn", "Starlight Sanctuary" },
}

local function contains(list, value)
	for _, v in list or {} do
		if v == value then return true end
	end
	return false
end

test("each new hero has a seed, a banner slot at its rarity and an epithet", function()
	for _, row in ROSTER do
		local id, banner, rarity, archetype = row[1], row[2], row[3], row[4]
		local seed = Catalog.Seeds[id]
		check(seed ~= nil, id .. " seed")
		check(seed.HeroId == id and seed.BannerOrigin == banner and seed.Rarity == rarity and seed.Archetype == archetype, id .. " seed fields")
		check(Catalog.RarityOf(id) == rarity, id .. " RarityOf")
		local pool = if banner == "STANDARD" then Catalog.PermanentBanner.HeroesPoolByStar else Catalog.LimitedBanner.HeroesPoolByStar
		check(contains(pool[rarity], id), id .. " is in its banner's tier pool")
		local other = if banner == "STANDARD" then Catalog.LimitedBanner.HeroesPoolByStar else Catalog.PermanentBanner.HeroesPoolByStar
		check(not contains(other[rarity], id), id .. " is on one banner only")
		check(contains(Catalog.PoolByStar[rarity], id), id .. " is in PoolByStar")
		check(type(Catalog.Epithets[id]) == "string" and #Catalog.Epithets[id] > 0, id .. " epithet")
	end
end)

test("each kit carries its own names on the archetype's numbers", function()
	for _, row in ROSTER do
		local id, archetype = row[1], row[4]
		local profile = Skills.GetSkillProfile(id, archetype)
		local base = Skills.GetSkillProfile(archetype)
		check(profile.Archetype == archetype, id .. " archetype")
		check(profile.Basic.Name == row[5] and profile.Special.Name == row[6] and profile.Skill.Name == row[7], id .. " names")
		for _, tier in { "Basic", "Special", "Skill" } do
			near(profile[tier].DamageMultiplier, base[tier].DamageMultiplier, `{id} {tier} keeps the archetype budget`)
		end
		check(profile.Skill.Radius == base.Skill.Radius, id .. " skill radius")
		check(type(profile.Skill.Description) == "string" and #profile.Skill.Description > 0, id .. " skill promise")
	end
end)

test("Highland Tempest falls as three bolts 0.2s apart with the Scholar's total", function()
	local skill = Skills.GetSkillProfile("hero_orin", "Scholar").Skill
	local ticks, gap = HeroActionTiming.Ticks(skill)
	check(ticks == 3 and gap == 0.2 and skill.CastSeconds == 1.25, "3 ticks, 0.2s, 1.25s cast")
	near(skill.DamageMultiplier, 3.5, "3.50x split over the three")
	-- The clip, stretched to the cast, strikes on each tick.
	local clip = HeroClips.Overrides.hero_orin.AttackSkill
	local cast = HeroActionTiming.CastSeconds(skill, 1.0)
	local release = HeroClips.Marker(clip, "Release", -1)
	local strikes = {}
	for _, key in clip.Keys do
		if key.T >= release - 1e-6 and key.Linear then table.insert(strikes, key.T) end
	end
	check(#strikes == 3, "three strike keys from the Release")
	for i = 2, 3 do
		check(math.abs((strikes[i] - strikes[i - 1]) * cast - gap) < 0.011, `strike {i} lands one tick after the last`)
	end
end)

test("Cross-Street Feint lands the Striker's 1.60x as two cuts", function()
	local special = Skills.GetSkillProfile("hero_corvin", "Striker").Special
	local ticks, gap = HeroActionTiming.Ticks(special)
	check(ticks == 2 and gap == 0.08, "two ticks 0.08s apart")
	near(special.DamageMultiplier, 1.6, "1.60x in total")
end)

local function ally(id, x, hp)
	return { NetId = id, State = "COMBAT", CurrentHP = hp or 1000, MaxHP = 1000, Position = Vector3.new(x, 0, 0) }
end

test("Twin Star-Hymn mends the two most wounded allies for 4% Max HP each", function()
	local profile = Skills.GetSkillProfile("hero_celeste", "Healer")
	local special = profile.Special
	check(special.SecondaryEffect == "TWIN_MEND" and special.SecondaryParam == 0.04 and special.MendTargets == 2, "TWIN_MEND at 4%")
	local a, b, c, full = ally(1, 0, 500), ally(2, 2, 200), ally(3, 4, 900), ally(4, 6, 1000)
	local caster = ally(99, 0, 1000)
	caster.Owner = { UserId = 1 }
	caster.Archetype = "Healer"
	caster.TemplateId = "hero_celeste"
	local sent = {}
	local ctx = {
		Mobs = {}, Squad = { a, b, c, full, caster }, Now = 100, Same = function() return true end, IsCombatSafe = function() return false end,
		Broadcast = function(_, kind) table.insert(sent, kind) end, HandleMobDeath = function() end,
	}
	Effects.Resolve(ctx, { Impact = { Atk = 100, DamageMult = special.DamageMultiplier, Ticks = 1, Origin = caster.Position },
		Attacker = caster, Profile = profile, Tier = "SPECIAL", Tick = 1, Primary = { Position = Vector3.new(10, 0, 0) }, Center = caster.Position })
	check(b.CurrentHP == 240 and a.CurrentHP == 540, "the two most wounded heal 40 each")
	check(c.CurrentHP == 900 and full.CurrentHP == 1000, "the rest are untouched")
	check(#sent == 2, "a heal spark on each")
end)

test("each new hero has its own idle and attack clips on its weapon", function()
	for _, row in ROSTER do
		local id, weapon = row[1], WEAPON[row[4]]
		local set = HeroClips.Overrides[id]
		check(set ~= nil, id .. " clip overrides")
		check(set.Idle and set.Idle.Looped, id .. " idle loops")
		for _, state in { "AttackBasic", "AttackSpecial", "AttackSkill" } do
			check(set[state] ~= nil, `{id} {state}`)
			check(HeroClips.Get(id, weapon, state) == set[state], `{id} {state} plays with the {weapon}`)
			check(HeroClips.Get(id, "UNARMED", state) ~= set[state], `{id} {state} needs the {weapon}`)
		end
		for _, state in { "AttackSpecial", "AttackSkill" } do
			local charge = HeroClips.Marker(set[state], "Charge", -1)
			check(charge > 0 and charge < HeroClips.Marker(set[state], "Release", -1), `{id} {state} winds up before it lands`)
		end
	end
end)

print(`roster-expansion.spec: {passed} passed, {failed} failed`)
if failed > 0 then
	error("roster-expansion.spec failed")
end
