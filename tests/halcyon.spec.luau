-- tests/halcyon.spec.luau
-- Halcyon, the Lighthouse Warden (GDD §4.1, §4.4, §4.9): the Premium Battle Pass's Lv.50 hero. His seed, his
-- kit (the Vanguard numbers), The Last Lighthouse's barrier-to-healing release and Keeper's Watch.
local Catalog = require(nodes["ReplicatedStorage.Shared.Config.HeroCatalog"])
local Skills = require(nodes["ReplicatedStorage.Shared.Config.ArchetypeCombatSkills"])
local Effects = require(nodes["ServerScriptService.Combat.HeroSkillEffects"])
local PassConfig = require(nodes["ReplicatedStorage.Shared.Config.BattlePassConfig"])

local passed, failed = 0, 0
local function check(condition, message)
	assert(condition, message or "Expected condition to be true")
end
local function test(name, callback)
	local ok, result = pcall(callback)
	if ok then passed += 1; print("PASS " .. name)
	else failed += 1; print("FAIL " .. name .. "\n" .. tostring(result)) end
end

local function mob(id, x, hp)
	return { NetId = id, IsAlive = true, CurrentHP = hp or 1000, MaxHP = hp or 1000, Position = Vector3.new(x, 0, 0), DamageLedger = {} }
end
local function ally(netId, x, hp, maxHp, archetype)
	return { NetId = netId, State = "ENGAGED", Archetype = archetype or "Striker", CurrentHP = hp, MaxHP = maxHp or 1000, Position = Vector3.new(x, 0, 0) }
end
local function context(mobs, squad, broadcasts)
	return { Mobs = mobs, Squad = squad, Now = 100, Same = function() return true end, IsCombatSafe = function() return false end,
		Broadcast = function(_, kind, position, amount)
			if broadcasts then table.insert(broadcasts, { Kind = kind, Position = position, Amount = amount }) end
		end,
		HandleMobDeath = function() end }
end
local function halcyon()
	return { Owner = { UserId = 1 }, Archetype = "Vanguard", TemplateId = "hero_halcyon", State = "ENGAGED", MaxHP = 1000, CurrentHP = 1000,
		NetId = 7, Position = Vector3.new(0, 0, 0) }
end
local function castSkill(ctx, hero, target)
	local profile = Skills.GetSkillProfile("hero_halcyon", "Vanguard")
	Effects.Resolve(ctx :: any, { Impact = { Atk = 100, DamageMult = profile.Skill.DamageMultiplier, Ticks = 1, Origin = Vector3.new(0, 0, 0) },
		Attacker = hero, Profile = profile, Tier = "SKILL", Tick = 1, Primary = target, Center = target.Position })
end

test("Halcyon is a Mythical Vanguard on no banner, and the Premium row's Lv.50 reward", function()
	local seed = Catalog.Seeds.hero_halcyon
	check(seed and seed.Rarity == 7 and seed.Archetype == "Vanguard" and seed.BannerOrigin == "BATTLE_PASS", "seed")
	check(not seed.Mirror and seed.DropWeight == 0, "a normal hero with no banner weight")
	for _, banner in { Catalog.PermanentBanner, Catalog.LimitedBanner, Catalog.MirrorBanner } do
		for _, id in banner.HeroesByStar do check(id ~= "hero_halcyon", "not on a banner") end
		for _, pool in banner.HeroesPoolByStar or {} do
			for _, id in pool do check(id ~= "hero_halcyon", "not in a banner pool") end
		end
	end
	for _, pool in Catalog.PoolByStar do
		for _, id in pool do check(id ~= "hero_halcyon", "not in the fallback pools") end
	end
	local han = Catalog.Seeds.hero_han
	check(seed.NativeATK / seed.AttackInterval < 0.75 * han.NativeATK / han.AttackInterval, "a tank: well under Han's damage")
	check(seed.NativeHP > han.NativeHP, "and tougher than him")
	local top = PassConfig.Premium[PassConfig.MaxLevel]
	check(top.Heroes and top.Heroes[1] == "hero_halcyon", "Premium Lv.50")
end)

test("his kit keeps the Vanguard numbers under his own names", function()
	local profile = Skills.GetSkillProfile("hero_halcyon", "Vanguard") :: any
	local base = Skills.Profiles.Vanguard :: any
	check(profile.Basic.Name == "Harbor Cut" and profile.Special.Name == "Beacon Bash" and profile.Skill.Name == "The Last Lighthouse", "names")
	check(profile.Basic.DamageMultiplier == base.Basic.DamageMultiplier and profile.Special.DamageMultiplier == base.Special.DamageMultiplier, "basic and special budget")
	check(profile.Skill.DamageMultiplier == 0 and profile.Skill.BarrierPercent == 0.40 and profile.Skill.Radius == 25 and profile.Skill.TauntDuration == 4, "skill budget")
	check(profile.Skill.Effect == "LIGHTHOUSE" and profile.Skill.HealRadius == 25 and profile.Skill.CastSeconds == 1.4, "lighthouse")
	check(profile.Passive and profile.Passive.Effect == "KEEPERS_WATCH" and profile.Passive.GaugeBonus == 0.15 and profile.Passive.Radius == 12, "Keeper's Watch")
end)

test("The Last Lighthouse taunts, raises the barrier and arms the harbor release", function()
	local hero = halcyon()
	local target, near, far = mob(1, 5), mob(2, 20), mob(3, 40)
	castSkill(context({ target, near, far }, {}), hero, target)
	check(hero.BarrierHP == 400 and hero.BarrierExpires == 106, "40% Max HP for 6s")
	check(target.TauntedByNetId == 7 and near.TauntedByNetId == 7 and far.TauntedByNetId == nil, "taunts within 25 studs")
	check(hero.HarborUntil == 106 and hero.HarborRadius == 25, "release armed for the barrier's end")
	check(not Effects.HarborDue(hero, 105.9) and Effects.HarborDue(hero, 106), "due when the barrier expires")
	hero.BarrierHP = 0
	check(Effects.HarborDue(hero, 101), "or as soon as it breaks")
end)

test("the barrier left over heals the squad in range, split evenly and capped at Max HP", function()
	local hero = halcyon()
	hero.CurrentHP = 900
	local hurt = ally(2, 10, 200)
	local nearlyFull = ally(3, -10, 990)
	local out = ally(4, 40, 100)
	local down = ally(5, 3, 0)
	down.State = "COMA"
	local squad = { a = hero, b = hurt, c = nearlyFull, d = out, e = down }
	local sent = {}
	local ctx = context({}, squad, sent)
	castSkill(context({ mob(1, 5) }, squad), hero, mob(1, 5))
	hero.BarrierHP = 300 -- he took 100 through the barrier
	local restored = Effects.ReleaseHarbor(ctx :: any, hero)
	check(hero.CurrentHP == 1000 and hurt.CurrentHP == 300 and nearlyFull.CurrentHP == 1000, "100 each to the three in range")
	check(out.CurrentHP == 100 and down.CurrentHP == 0, "nobody out of range or down")
	check(restored == 100 + 100 + 10, "returns the HP restored (overheal is lost)")
	local lights = 0
	for _, b in sent do if b.Kind == "HARBOR_LIGHT" and b.Amount == 7 then lights += 1 end end
	check(lights == 3, "one HARBOR_LIGHT per share, carrying Halcyon's NetId")
	check(hero.HarborUntil == nil and hero.BarrierHP == 0, "released once")
	check(Effects.ReleaseHarbor(ctx :: any, hero) == 0, "a second release heals nothing")
end)

test("a broken barrier, or Halcyon down, heals nothing", function()
	local hero = halcyon()
	local hurt = ally(2, 5, 100)
	local squad = { a = hero, b = hurt }
	castSkill(context({ mob(1, 5) }, squad), hero, mob(1, 5))
	hero.BarrierHP = 0
	check(Effects.ReleaseHarbor(context({}, squad) :: any, hero) == 0 and hurt.CurrentHP == 100, "broken")
	castSkill(context({ mob(1, 5) }, squad), hero, mob(1, 5))
	hero.State, hero.CurrentHP = "COMA", 0
	check(Effects.ReleaseHarbor(context({}, squad) :: any, hero) == 0 and hurt.CurrentHP == 100 and hero.HarborUntil == nil, "down: disarmed, no heal")
end)

test("other Vanguards keep the plain barrier with no release", function()
	local aaron = halcyon()
	aaron.TemplateId = "hero_aaron"
	local profile = Skills.GetSkillProfile("hero_aaron", "Vanguard")
	local target = mob(1, 5)
	Effects.Resolve(context({ target }, {}) :: any, { Impact = { Atk = 100, DamageMult = 0, Ticks = 1, Origin = Vector3.new(0, 0, 0) },
		Attacker = aaron, Profile = profile, Tier = "SKILL", Tick = 1, Primary = target, Center = target.Position })
	check(aaron.BarrierHP == 400 and aaron.HarborUntil == nil, "no harbor")
end)

print(string.format("halcyon: %d passed, %d failed", passed, failed))
if failed > 0 then error(string.format("%d halcyon tests failed", failed)) end
