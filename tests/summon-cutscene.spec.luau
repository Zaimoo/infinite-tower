--!strict
-- Offline regression tests for SummonCutsceneRules and HeroClips.SummonPose clips.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SummonCutsceneRules = require(ReplicatedStorage.Shared.Util.SummonCutsceneRules)
local HeroClips = require(ReplicatedStorage.Assets.HeroRig.HeroClips)

local passed, failed = 0, 0
local function check(cond: any, label: string)
	if cond then
		passed += 1
	else
		failed += 1
		error("[FAIL] summon-cutscene: " .. label)
	end
end

-- 1. Standard banner eligibility (Tier 5 false, Tier 6 & 7 true)
do
	local batch = {
		{ UUID = "u1", TemplateId = "hero_jenna", Rarity = 4, Power = 100 },
		{ UUID = "u2", TemplateId = "hero_valeria", Rarity = 5, Power = 250 },
		{ UUID = "u3", TemplateId = "hero_edis", Rarity = 6, Power = 500 },
		{ UUID = "u4", TemplateId = "hero_astrea", Rarity = 7, Power = 900 },
	}
	local plan = SummonCutsceneRules.ComputeHeroWalkoutPlan(batch, { BannerId = "CALL_OF_THE_RIFT" })
	check(plan[1] == false, "Normal Tier 4 skips 3D walkout")
	check(plan[2] == false, "Normal Tier 5 skips 3D walkout")
	check(plan[3] == true, "Normal Tier 6 Exalted gets 3D walkout")
	check(plan[4] == true, "Normal Tier 7 Mythical gets 3D walkout")
end

-- 2. Star's Arrival Pack climax promotion when no pull is >= 6
do
	local lowBatch = {
		{ UUID = "s1", TemplateId = "hero_jenna", Rarity = 2, Power = 40 },
		{ UUID = "s2", TemplateId = "hero_valeria", Rarity = 5, Power = 220 },
		{ UUID = "s3", TemplateId = "hero_kaelen", Rarity = 4, Power = 120 },
	}
	local plan = SummonCutsceneRules.ComputeHeroWalkoutPlan(lowBatch, { PackKind = "STAR_PACK" })
	check(plan[1] == false and plan[2] == true and plan[3] == false, "STAR_PACK promotes best low-rarity pull to guaranteed 3D walkout")
end

-- 3. Gilded Mirror 1x, Spark, and 10x highlight rules
do
	check(SummonCutsceneRules.ShouldPlayHeroWalkout({ Rarity = 7 }, { PackKind = "MIRROR_SPARK" }) == true, "MIRROR_SPARK always plays 3D walkout")
	check(SummonCutsceneRules.ShouldPlayHeroWalkout({ Rarity = 7 }, { PackKind = "GILDED_MIRROR", BatchCount = 1 }) == true, "GILDED_MIRROR 1x always plays 3D walkout")

	local mirror10 = {
		{ UUID = "m1", TemplateId = "hero_isabelle", Rarity = 7, Power = 300 },
		{ UUID = "m2", TemplateId = "hero_nyx", Rarity = 8, Power = 500 },
		{ UUID = "m3", TemplateId = "hero_nyx", Rarity = 8, Power = 520 },
		{ UUID = "m4", TemplateId = "hero_caspian", Rarity = 9, Power = 900 },
		{ UUID = "m5", TemplateId = "hero_isabelle", Rarity = 7, Power = 310 },
	}
	local newMap = { m2 = true }
	local plan = SummonCutsceneRules.ComputeHeroWalkoutPlan(mirror10, {
		PackKind = "GILDED_MIRROR",
		IsNewMap = newMap,
	})
	check(plan[1] == false, "GILDED_MIRROR 10x skips duplicate Tier 7 when higher tiers exist")
	check(plan[2] == true, "GILDED_MIRROR 10x includes newly unlocked hero")
	check(plan[3] == false, "GILDED_MIRROR 10x skips duplicate Tier 8 already owned")
	check(plan[4] == true, "GILDED_MIRROR 10x includes Tier 9+ Ascendant/best pull")
end

-- 4. Theme resolution
do
	local tLeg = SummonCutsceneRules.ResolveCutsceneTheme(6, "CALL_OF_THE_RIFT")
	local tMyth = SummonCutsceneRules.ResolveCutsceneTheme(7, "A_STARS_ARRIVAL")
	local tStar = SummonCutsceneRules.ResolveCutsceneTheme(6, "STAR_PACK")
	local tMir = SummonCutsceneRules.ResolveCutsceneTheme(10, "GILDED_MIRROR")
	local tAnv = SummonCutsceneRules.ResolveCutsceneTheme(8, "GILDED_ANVIL")
	local tTr = SummonCutsceneRules.ResolveCutsceneTheme(1, "TREASURY")
	check(tLeg.Mode == "LEGENDARY" and not tLeg.IsPremium, "Normal Tier 6 resolves LEGENDARY")
	check(tMyth.Mode == "MYTHICAL" and not tMyth.IsPremium, "Normal Tier 7 resolves MYTHICAL")
	check(tStar.Mode == "STAR_PACK" and tStar.IsPremium, "STAR_PACK resolves premium theme")
	check(tMir.Mode == "GILDED_MIRROR" and tMir.IsPremium, "GILDED_MIRROR resolves premium theme")
	check(tAnv.Mode == "GILDED_ANVIL" and tAnv.IsPremium, "GILDED_ANVIL resolves premium theme")
	check(tTr.Mode == "TREASURY" and tTr.IsPremium, "TREASURY resolves premium theme")
end

-- 5. Showcase artifact & non-mutating IsNew stamp
do
	local arts = {
		{ UUID = "a1", TemplateId = "art_gild_wyrmheart_cleaver", Type = "AXE", Rarity = 8, Power = 950 },
		{ UUID = "a2", TemplateId = "art_gild_aurora_skyhook", Type = "BOW", Rarity = 8, Power = 820 },
		{ UUID = "a3", TemplateId = "art_gild_wyrmheart_cleaver", Type = "AXE", Rarity = 8, Power = 960 },
	}
	local chosen, idx = SummonCutsceneRules.SelectShowcaseArtifact(arts, "BOW")
	check(idx == 2 and chosen and chosen.TemplateId == "art_gild_aurora_skyhook", "SelectShowcaseArtifact prioritizes Focus weapon")

	local ownedBefore = SummonCutsceneRules.CollectOwnedTemplates({
		existing = { TemplateId = "art_gild_aurora_skyhook" },
	})
	local newMap = SummonCutsceneRules.StampNewMap(ownedBefore, arts)
	check(newMap.a1 == true, "First newly unlocked Wyrmheart Cleaver flagged NEW")
	check(newMap.a2 == nil, "Already owned Aurora Skyhook is not flagged NEW")
	check(newMap.a3 == nil, "Second copy in same 10-pull is not flagged NEW")
	check((arts[1] :: any).IsNew == nil, "StampNewMap does not mutate saved artifact instances")
end

-- 6. Weapon archetypes + 12 bespoke hero SummonPose clips & PoseHit markers
do
	for _, weaponType in HeroClips.WEAPON_TYPES do
		local c = HeroClips.Get(nil, weaponType, "SummonPose")
		check(c ~= nil and c.Markers and type(c.Markers.PoseHit) == "number" and c.Markers.PoseHit > 0 and c.Markers.PoseHit < 1,
			"ByWeapon." .. weaponType .. " has SummonPose with PoseHit marker")
	end
	local bespoke = {
		{ "hero_astrea", "BOW" },
		{ "hero_han", "DAGGERS" },
		{ "hero_edis", "DAGGERS" },
		{ "hero_rhyman", "AXE" },
		{ "hero_solaris", "STAFF" },
		{ "hero_vane", "STAFF" },
		{ "hero_isabelle", "BOW" },
		{ "hero_nyx", "DAGGERS" },
		{ "hero_caspian", "SWORD_SHIELD" },
		{ "hero_seraphine", "STAFF" },
		{ "hero_rook", "AXE" },
		{ "hero_halcyon", "SWORD_SHIELD" },
	}
	for _, pair in bespoke do
		local heroId, wType = pair[1], pair[2]
		local c = HeroClips.Get(heroId, wType, "SummonPose")
		local ov = HeroClips.Overrides[heroId] and HeroClips.Overrides[heroId].SummonPose
		check(ov ~= nil and c == ov, heroId .. " has dedicated SummonPose override")
		check(c.Markers and type(c.Markers.PoseHit) == "number" and c.Markers.PoseHit > 0 and c.Markers.PoseHit < 1,
			heroId .. " SummonPose has PoseHit marker")
	end
end

-- 7. Archetype-to-weapon resolution & distinct archetype poses/presentations
do
	local archetypes = {
		{ "Vanguard", "SWORD_SHIELD", "BASTION" },
		{ "Striker", "DAGGERS", "TWIN_SLASH" },
		{ "Marksman", "BOW", "STAR_ARROW" },
		{ "Berserker", "AXE", "EARTH_SLAM" },
		{ "Scholar", "STAFF", "ARCANE_ORBIT" },
		{ "Healer", "TOME", "SANCTUARY_HALO" },
	}
	local seenVfx: { [string]: boolean } = {}
	local poseSigs: { [string]: string } = {}
	for _, entry in archetypes do
		local arch, expectedWep, expectedVfx = entry[1], entry[2], entry[3]
		local resolvedArch, resolvedWep = SummonCutsceneRules.ResolveArchetypeAndWeapon({ Archetype = arch }, nil)
		check(resolvedArch == arch and resolvedWep == expectedWep,
			arch .. " Archetype maps to " .. expectedWep .. " without BOW fallback")
		local seedArch, seedWep = SummonCutsceneRules.ResolveArchetypeAndWeapon(nil, { Archetype = arch })
		check(seedArch == arch and seedWep == expectedWep,
			arch .. " seed Archetype maps cleanly to " .. expectedWep)
		local pres = SummonCutsceneRules.ResolveArchetypePresentation(arch)
		check(pres.VfxStyle == expectedVfx and not seenVfx[pres.VfxStyle], arch .. " has unique VfxStyle")
		seenVfx[pres.VfxStyle] = true

		local clip = HeroClips.ByWeapon[expectedWep].SummonPose
		local hitT = clip.Markers and clip.Markers.PoseHit
		local hitPose: any = nil
		for _, k in clip.Keys do
			if math.abs(k.T - hitT) < 0.01 then
				hitPose = k.Pose
				break
			end
		end
		check(hitPose ~= nil, arch .. " SummonPose has climax key at PoseHit")
		local r = hitPose.RootOffset or { 0, 0, 0 }
		local rs = hitPose.RightShoulder or { 0, 0, 0 }
		local lk = hitPose.LeftKnee or { 0, 0, 0 }
		local sig = string.format("%.2f,%.2f,%.2f|%.1f,%.1f,%.1f|%.1f", r[1], r[2], r[3], rs[1], rs[2], rs[3], lk[1])
		for prevArch, prevSig in pairs(poseSigs) do
			check(sig ~= prevSig, arch .. " PoseHit silhouette differs from " .. prevArch)
		end
		poseSigs[arch] = sig
	end
end

-- Arrival tiers (summon-ceremony-plan PR 4): FULL for a first Exalted+, POSE for a repeat, GLIMPSE for a first
-- Superior/Legendary, CARD otherwise; packs keep their walk-out rule.
do
	local R = SummonCutsceneRules
	local ctx = { BannerId = "CALL_OF_THE_RIFT" }
	local function arrival(rarity: number, isNew: boolean): string
		return R.ResolveArrival({ UUID = "x", TemplateId = "hero_x", Rarity = rarity }, { BannerId = ctx.BannerId, IsNew = isNew })
	end
	check(arrival(7, true) == "FULL", "new Mythical is FULL")
	check(arrival(6, true) == "FULL", "new Exalted is FULL")
	check(arrival(6, false) == "POSE", "repeat Exalted is POSE")
	check(arrival(5, true) == "GLIMPSE", "new Legendary is GLIMPSE")
	check(arrival(5, false) == "POSE", "repeat Legendary is POSE")
	check(arrival(4, true) == "GLIMPSE", "new Superior is GLIMPSE")
	check(arrival(4, false) == "CARD", "repeat Superior is a card")
	check(arrival(3, true) == "CARD", "new Rare is a card")

	local batch = {
		{ UUID = "a", TemplateId = "hero_a", Rarity = 6 },
		{ UUID = "b", TemplateId = "hero_b", Rarity = 4 },
		{ UUID = "c", TemplateId = "hero_c", Rarity = 2 },
	}
	local plan = R.ComputeArrivalPlan(batch, { BannerId = "CALL_OF_THE_RIFT", IsNewMap = { a = true, b = true } })
	check(plan[1] == "FULL" and plan[2] == "GLIMPSE" and plan[3] == "CARD", "batch arrival plan follows IsNewMap")

	for _, kind in { "FULL", "GLIMPSE", "POSE" } do
		local t = R.ARRIVAL_TIMINGS[kind]
		check(t ~= nil and t.Breach > 0 and t.Pose > 0, kind .. " has breach and pose timings")
	end
	check(string.find(R.ResolveCutsceneTheme(5, "CALL_OF_THE_RIFT", false).Eyebrow, "FIRST DISCOVERY", 1, true) == nil, "repeat Legendary eyebrow claims no discovery")
	check(string.find(R.ResolveCutsceneTheme(5, "CALL_OF_THE_RIFT", true).Eyebrow, "FIRST DISCOVERY", 1, true) ~= nil, "new Legendary eyebrow is a discovery")
	check(R.ARRIVAL_TIMINGS.FULL.Walk > 0 and R.ARRIVAL_TIMINGS.GLIMPSE.Walk == 0, "only FULL walks the runway")
	check((R.ARRIVAL_TIMINGS.FULL :: any).Pledge > 0, "FULL ends on the Pledge beat")
	check(HeroClips.Shared.Pledge ~= nil, "shared Pledge clip exists")
end

print(string.format("Summon cutscene tests: %d passed, %d failed", passed, failed))
