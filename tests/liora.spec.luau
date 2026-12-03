-- tests/liora.spec.luau
-- Liora, the Lantern Pilgrim (Battle Pass, GDD §4.4): Twin Wicks mends the two most wounded allies,
-- The Road Home heals the squad and lights three Waystone lanterns that heal each second, and
-- Pilgrim's Lantern mends the most wounded ally each second.
local Skills = require(nodes["ReplicatedStorage.Shared.Config.ArchetypeCombatSkills"])
local Effects = require(nodes["ServerScriptService.Combat.HeroSkillEffects"])

local passed, failed = 0, 0
local function check(condition, message)
	assert(condition, message or "Expected condition to be true")
end
local function test(name, callback)
	local ok, result = pcall(callback)
	if ok then passed += 1; print("PASS " .. name)
	else failed += 1; print("FAIL " .. name .. "\n" .. tostring(result)) end
end

local function ally(id, x, hp, z)
	return { NetId = id, State = "COMBAT", CurrentHP = hp or 1000, MaxHP = 1000, Position = Vector3.new(x, 0, z or 0) }
end
local function liora(x)
	local h = ally(99, x or 0, 1000)
	h.Owner = { UserId = 1 }
	h.Archetype = "Healer"
	h.TemplateId = "hero_liora"
	return h
end
local function context(squad, now)
	local sent = {}
	return {
		Mobs = {}, Squad = squad, Now = now or 100, Same = function() return true end, IsCombatSafe = function() return false end,
		Broadcast = function(_, kind, position, amount) table.insert(sent, { Kind = kind, Position = position, Amount = amount }) end,
		HandleMobDeath = function() end,
	}, sent
end
local function resolve(ctx, caster, tier, primary)
	local profile = Skills.GetSkillProfile("hero_liora", "Healer")
	local def = if tier == "SKILL" then profile.Skill else profile.Special
	return Effects.Resolve(ctx, { Impact = { Atk = 100, DamageMult = def.DamageMultiplier, Ticks = 1, Origin = caster.Position },
		Attacker = caster, Profile = profile, Tier = tier, Tick = 1, Primary = primary, Center = caster.Position })
end

test("Liora's kit: Wayfarer's Spark, Twin Wicks, The Road Home and Pilgrim's Lantern", function()
	local profile = Skills.GetSkillProfile("hero_liora", "Healer") :: any
	check(profile.Archetype == "Healer" and profile.Basic.Name == "Wayfarer's Spark" and profile.Basic.DamageMultiplier == 1.0, "Basic")
	local special = profile.Special
	check(special.Name == "Twin Wicks" and special.DamageMultiplier == 1.2 and special.SecondaryEffect == "TWIN_MEND"
		and special.SecondaryParam == 0.05 and special.MendTargets == 2, "Special: 1.20x ATK, mends two allies for 5%")
	local skill = profile.Skill
	check(skill.Name == "The Road Home" and skill.Effect == "WAYSTONES" and skill.HealPercent == 0.30 and skill.Waystones == 3
		and skill.Radius == 10 and skill.Duration == 6 and skill.WaystoneHealPercent == 0.02 and skill.DamageMultiplier == 0, "Skill")
	local passive = profile.Passive
	check(passive and passive.Effect == "PILGRIM_LANTERN" and passive.HealPercent == 0.01 and passive.PulseSeconds == 1 and passive.Radius == 40, "Passive")
	check(Skills.GetSkillProfile("hero_valeria", "Healer").Passive == nil, "other Healers have no passive")
end)

test("MostWounded orders by HP share, skips full, downed and out-of-range heroes", function()
	local a, b, c, full, down, far = ally(1, 0, 600), ally(2, 2, 300), ally(3, 4, 800), ally(4, 6, 1000), ally(5, 8, 100), ally(6, 90, 50)
	down.State = "COMA"
	local squad = { a, b, c, full, down, far }
	local two = Effects.MostWounded(squad, 2)
	check(#two == 2 and two[1] == far and two[2] == b, "the two lowest shares, the far one included without a range")
	local near = Effects.MostWounded(squad, 5, Vector3.new(0, 0, 0), 40)
	check(#near == 3 and near[1] == b and near[2] == a and near[3] == c, "within range, most wounded first")
	check(#Effects.MostWounded(nil, 2) == 0, "no squad, no one")
end)

test("Twin Wicks mends the two most wounded allies for 5% Max HP each", function()
	local a, b, c, full = ally(1, 0, 500), ally(2, 2, 200), ally(3, 4, 900), ally(4, 6, 1000)
	local caster = liora()
	local ctx, sent = context({ a, b, c, full, caster })
	local bonus = resolve(ctx, caster, "SPECIAL", { Position = Vector3.new(10, 0, 0) })
	check(bonus == 1, "no extra multiplier on the hit")
	check(b.CurrentHP == 250 and a.CurrentHP == 550, "the two most wounded heal 50 each")
	check(c.CurrentHP == 900 and full.CurrentHP == 1000, "the rest are untouched")
	check(#sent == 2 and sent[1].Kind == "HEAL_SPARK", "a heal spark on each")
end)

test("The Road Home heals every hero 30% and lights three lanterns around the squad", function()
	local a, b = ally(1, 4, 400), ally(2, -4, 100)
	local caster = liora(0)
	caster.CurrentHP = 500
	local ctx, sent = context({ a, b, caster }, 100)
	resolve(ctx, caster, "SKILL", { Position = Vector3.new(20, 0, 0) })
	check(a.CurrentHP == 700 and b.CurrentHP == 400 and caster.CurrentHP == 800, "30% Max HP to every living hero")
	local w = caster.Waystones
	check(w and #w.Positions == 3 and w.Radius == 10 and w.HealPercent == 0.02 and w.PulsesLeft == 6 and w.NextPulse == 101, "three lanterns, six pulses")
	for _, position in w.Positions do
		check(math.abs((position - Vector3.new(0, 0, 0)).Magnitude - 7) < 1e-6, "each lantern 7 studs from the squad's centre")
	end
	local lanterns = 0
	for _, message in sent do
		if message.Kind == "WAYSTONE" then
			lanterns += 1
			check(message.Amount == caster.NetId, "WAYSTONE carries Liora's NetId")
		end
	end
	check(lanterns == 3, "one WAYSTONE message per lantern")
end)

test("Waystone lanterns heal 2% a second for 6 seconds, once a pulse, only within 10 studs", function()
	local caster = liora(0)
	local inside, far = ally(1, 0, 500), ally(2, 50, 500)
	caster.Waystones = { Positions = { Vector3.new(0, 0, 7), Vector3.new(0, 0, -7), Vector3.new(6, 0, 0) }, Radius = 10, HealPercent = 0.02, NextPulse = 101, PulsesLeft = 6 }
	local ctx = context({ inside, far, caster }, 100.5)
	check(Effects.PulseWaystones(ctx, caster) == 0 and inside.CurrentHP == 500, "nothing before the first second")
	ctx.Now = 101
	Effects.PulseWaystones(ctx, caster)
	check(inside.CurrentHP == 520, "one 2% heal even inside three lanterns")
	check(far.CurrentHP == 500, "too far from every lantern")
	ctx.Now = 103.2 -- a slow stretch: catch up on the missed pulses
	Effects.PulseWaystones(ctx, caster)
	check(inside.CurrentHP == 560, "pulses at 102 and 103 land")
	ctx.Now = 120
	Effects.PulseWaystones(ctx, caster)
	check(inside.CurrentHP == 620 and caster.Waystones == nil, "six pulses in all, then the lanterns go out")
end)

test("Pilgrim's Lantern mends the most wounded ally within 40 studs for 1% Max HP", function()
	local passive = (Skills.GetSkillProfile("hero_liora", "Healer") :: any).Passive
	local caster = liora(0)
	local a, b, far = ally(1, 10, 700), ally(2, 20, 400), ally(3, 80, 100)
	local ctx, sent = context({ a, b, far, caster })
	check(Effects.PilgrimLantern(ctx, caster, passive) == b and b.CurrentHP == 410, "the most wounded in range")
	check(far.CurrentHP == 100 and a.CurrentHP == 700, "others untouched")
	check(#sent == 1 and sent[1].Kind == "LANTERN_MEND" and sent[1].Amount == caster.NetId, "a LANTERN_MEND, no heal number")
	caster.State = "COMA"
	check(Effects.PilgrimLantern(ctx, caster, passive) == nil and b.CurrentHP == 410, "no mending while she is down")
	caster.State = "COMBAT"
	local ctxFull = context({ ally(4, 1, 1000), caster })
	check(Effects.PilgrimLantern(ctxFull, caster, passive) == nil, "nobody to mend at full HP")
end)

test("Other Healers keep the archetype mini-heal and sanctuary", function()
	local profile = Skills.GetSkillProfile("hero_valeria", "Healer")
	local a, b = ally(1, 0, 500), ally(2, 2, 200)
	local ctx = context({ a, b })
	Effects.Resolve(ctx, { Impact = { Atk = 100, DamageMult = 1.2, Ticks = 1, Origin = Vector3.zero }, Attacker = { Archetype = "Healer", Position = Vector3.zero },
		Profile = profile, Tier = "SPECIAL", Tick = 1, Primary = nil, Center = Vector3.zero })
	check(b.CurrentHP == 280 and a.CurrentHP == 500, "8% to the most wounded only")
end)

print(string.format("liora: %d passed, %d failed", passed, failed))
if failed > 0 then error(string.format("%d liora tests failed", failed)) end
