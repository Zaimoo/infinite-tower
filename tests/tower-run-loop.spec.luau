-- Phase 6 tower run-loop specs. Bundled by run.ps1 after the module list; `nodes`, `register` and `require` come from the shim.
local CampWaves = require(nodes["ServerScriptService.Combat.CampWaves"])
local Combat = require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local Layout = require(nodes["ServerScriptService.Core.TowerLayout"])
local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end
local function role(enemyId: string): string?
	local e = Combat.Get(enemyId)
	return e and e.Role or nil
end
local function count(t: any): number
	local n = 0
	for _ in t do n += 1 end
	return n
end

test("Phase 6 M1: a camp respawns as one wave after its last member dies", function()
	local now = 100
	-- Others in the camp still live: keep waiting.
	assert(CampWaves.ScheduleRespawn(95, true, now) == nil)
	-- Everyone is dead: the whole camp returns CampRespawnSeconds later.
	assert(CampWaves.ScheduleRespawn(95, false, now) == now + Combat.CampRespawnSeconds)
	-- A lone survivor cannot hold the wave back past CampMaxWaitSeconds.
	assert(CampWaves.ScheduleRespawn(now - Combat.CampMaxWaitSeconds, true, now) == now)
	assert(CampWaves.ScheduleRespawn(now - Combat.CampMaxWaitSeconds + 1, true, now) == nil)
end)

test("Phase 6 M1: extra Masters scale camps up inside the live-mob budget", function()
	assert(CampWaves.ExtraCount(5, 1) == 0)
	assert(CampWaves.ExtraCount(5, 2) == 2)
	assert(CampWaves.ExtraCount(5, 3) == 4)
	for index = 1, 5 do
		local biomeCamps = Combat.Floors[index] -- biome 1, floors 1-5
		local base = 0
		for _, p in biomeCamps do
			local r = role(p.EnemyId)
			if r ~= "BOSS" and p.CampId ~= "CAMP_APEX_SANCTUM" then base += 1 end
		end
		local solo = CampWaves.EffectivePlacements(index, biomeCamps, 1, role)
		assert(count(solo) == #biomeCamps, "one Master changes nothing")
		for masters = 2, 6 do
			local merged = CampWaves.EffectivePlacements(index, biomeCamps, masters, role)
			local live = 0
			for slot, p in merged do
				local r = role(p.EnemyId)
				if r ~= "BOSS" and p.CampId ~= "CAMP_APEX_SANCTUM" then live += 1 end
				if slot >= Combat.ExtraSlotBase then
					assert(r == "REGULAR", "scaled-in members are Regulars")
					local camp
					for _, c in Layout.Get(index).Camps do if "CAMP_" .. c.Id == p.CampId then camp = c end end
					local terrace = Layout.Get(index).Platforms[camp.Platform]
					assert(math.abs(p.X - terrace.X) + 4 < terrace.Width / 2 and math.abs(p.Z - terrace.Z) + 4 < terrace.Depth / 2, "extra member stays on its terrace")
				else
					assert(slot <= #biomeCamps, "layout slots keep their index")
				end
			end
			assert(live <= math.max(Combat.MaxLiveMobsPerFloor, base), string.format("floor %d with %d Masters has %d live mobs", index, masters, live))
			assert(live >= base, "more Masters never means fewer mobs")
		end
	end
	-- Floor 1 (16 mobs) with 3 Masters grows; floor 4 (35 mobs) with 6 Masters is clamped at the budget.
	local f1 = CampWaves.EffectivePlacements(1, Combat.Floors[1], 3, role, 1)
	assert(count(f1) > #Combat.Floors[1])
	local f4 = CampWaves.EffectivePlacements(4, Combat.Floors[4], 6, role, 4)
	local live4 = 0
	for _, p in f4 do
		if role(p.EnemyId) ~= "BOSS" and p.CampId ~= "CAMP_APEX_SANCTUM" then live4 += 1 end
	end
	assert(live4 == Combat.MaxLiveMobsPerFloor, "floor 4 clamps at the budget, got " .. live4)
end)


local StatFormulas = require(nodes["ReplicatedStorage.Shared.Util.StatFormulas"])
local Floors = require(nodes["ReplicatedStorage.Shared.Config.TowerFloorConfig"])
local Balance = require(nodes["ReplicatedStorage.Shared.Config.StatBalance"])
local Hardcore = require(nodes["ReplicatedStorage.Shared.Config.TowerHardcoreConfig"])

test("Floor 1 fits starter Han and the first-pull Superior carries the first biome; a lone Rare does not", function()
	local han = { TemplateId = "hero_han", Stars = 1, Level = 1, QualityScalar = 1.05 }
	local dagger = { Star = 1, Rarity = 1, TemplateId = "art_rusty_daggers" }
	local catio = { TemplateId = "hero_catio", Stars = 1, Level = 1, QualityScalar = 0.9 }
	local aeli = { TemplateId = "hero_aeli", Stars = 1, Level = 1, QualityScalar = 0.9 }
	local hanStats = StatFormulas.GetCombatSnapshot(han, dagger)
	local hanPower = StatFormulas.GetHeroPower(han, dagger)
	local floorOne = Balance.GetTowerFloorStats(1, "ALPHA")

	assert(floorOne.MaxHP / hanStats.DPS < 24, "Han can take on the first Alpha with his starter gear")
	assert(floorOne.ATK * 8 < hanStats.Health, "Han can survive several hits")
	assert(hanPower >= Floors.RecommendedPower(1), "the starter should meet the first recommendation")
	-- Floors 1-9 were raised once the first ten-pull guaranteed a Superior (StatBalance.towerCombatScale).
	assert(StatFormulas.GetHeroPower(aeli) >= Floors.RecommendedPower(5),
		"an unequipped low-quality Superior gives the early squad enough power for the first biome")
	assert(StatFormulas.GetHeroPower(catio) < Floors.RecommendedPower(5),
		"an unequipped Rare alone no longer meets the Floor 5 recommendation")
	assert(Hardcore.StarterGems == 900)
end)

test("Tower combat scales the reference curve by TowerDifficulty and keeps Floors 1-9 relief", function()
	local difficulty = Balance.TowerDifficulty
	assert(difficulty.HP > 1 and difficulty.ATK > 1, "tower floors run harder than the anchor squads")
	local hp50, atk50 = Balance.TowerDifficultyAt(50)
	assert(hp50 == difficulty.HP and atk50 == 1, "Floor 50 keeps the HP bump; its ATK stays at the 7-star survival gate")
	for _, role in { "REGULAR", "ELITE", "ALPHA", "BOSS" } do
		for floor = 1, 50 do
			local stats = Balance.GetTowerFloorStats(floor, role)
			local reference = Balance.GetFloorStats(floor, role)
			if floor < Balance.CurveStartFloor then
				assert(stats.MaxHP < reference.MaxHP and stats.ATK <= reference.ATK, "Floors 1-9 keep their early relief")
			else
				local hpScale, atkScale = Balance.TowerDifficultyAt(floor)
				assert(stats.MaxHP == math.round(reference.MaxHP * hpScale)
					and stats.ATK == math.max(1, math.round(reference.ATK * atkScale)),
					"tower fights follow the scaled reference from Floor 10")
			end
		end
	end
	-- Enemy damage keeps climbing through the last biome instead of flattening after Floor 40.
	assert(Balance.GetFloorStats(50, "BOSS").ATK > 10 * Balance.GetFloorStats(40, "BOSS").ATK)
end)

-- A squad "clears" a floor when it kills the floor's Alpha (Biome Boss on the 5th floor) within 60 s and its
-- weakest hero survives at least 2.8 of its basic hits (backline ranged glass cannons take ~3 hits, frontliners 4-15),
-- with Lv 5 Training Grounds and attunement at that floor.
local function highestCleared(templates: { string }, stars: number, level: number, weapon: { number }): number
	local cleared = Balance.CurveStartFloor - 1
	for floor = Balance.CurveStartFloor, 50 do
		local cap = StatFormulas.GetAttunementCap(floor)
		local dps, weakest = 0, math.huge
		for _, id in templates do
			local hero = { TemplateId = id, Stars = stars, Level = level, QualityScalar = 1 }
			local artifact = { Star = weapon[2], Rarity = weapon[1] }
			local atk, hp = StatFormulas.GetAttunedMultipliers(hero, artifact, 1.4, cap)
			local v = StatFormulas.GetCombatSnapshot(hero, artifact, false, false, atk, hp)
			dps += v.AttackDamage / v.TickInterval
			weakest = math.min(weakest, v.Health)
		end
		local apex = Balance.GetTowerFloorStats(floor, if floor % 5 == 0 then "BOSS" else "ALPHA")
		if apex.MaxHP / dps > 60 or weakest / apex.ATK < 2.8 then break end
		cleared = floor
	end
	return cleared
end

test("Floor 50 needs a full 7-star Exalted/Mythical squad and Floor 10 needs promotion", function()
	local hybrid = { "hero_han", "hero_astrea", "hero_edis", "hero_solaris", "hero_rhyman" }
	local legendary = { "hero_archon", "hero_ignis", "hero_diran", "hero_valeria", "hero_archon" }
	local rare = { "hero_catio", "hero_eolka", "hero_aaron", "hero_velkist", "hero_catio" }
	assert(highestCleared(hybrid, 7, 10, { 6, 5 }) == 50, "7★ Exalted/Mythical squad clears Floor 50")
	assert(highestCleared(hybrid, 6, 10, { 6, 5 }) < 50, "a 6★ squad on Exalted 5★ weapons cannot clear Floor 50")
	assert(highestCleared(hybrid, 5, 10, { 6, 3 }) < 48, "a 5★ squad stalls in the last biome")
	assert(highestCleared(legendary, 4, 10, { 5, 3 }) < 45, "a 4★ Legendary squad stalls before the last biome")
	assert(highestCleared(rare, 1, 10, { 3, 1 }) < 10, "an unpromoted Rare/Uncommon squad cannot clear Floor 10")
	assert(highestCleared(rare, 2, 5, { 3, 1 }) >= 10, "promoting to 2★ opens Floor 10")
end)

test("RecommendedPower rises monotonically across Floors 1-50 and Floor 19 threatens under-powered Mythicals", function()
	local prev = 0
	for floor = 1, 50 do
		local rec = Floors.RecommendedPower(floor)
		assert(rec >= prev and rec > 0, string.format("F%d rec %d regressed below %d", floor, rec, prev))
		prev = rec
	end
	-- On Floor 19, a 1★ Lv.1 Mythical Han with starter gear sits well below RecommendedPower and takes real hits.
	local han = { TemplateId = "hero_han", Stars = 1, Level = 1, QualityScalar = 1 }
	local starterDaggers = { Star = 1, Rarity = 1, TemplateId = "art_rusty_daggers" }
	local snap = StatFormulas.GetCombatSnapshot(han, starterDaggers)
	local reg19 = Balance.GetTowerFloorStats(19, "REGULAR")
	local alpha19 = Balance.GetTowerFloorStats(19, "ALPHA")
	assert(2 * StatFormulas.GetHeroPower(han, starterDaggers) < Floors.RecommendedPower(19), "2x bare-geared Han < F19 rec")
	assert(snap.Health / reg19.ATK < 12, string.format("F19 Regular must threaten 1★ Han (got %.1f hits)", snap.Health / reg19.ATK))
	assert(snap.Health / alpha19.ATK < 6, string.format("F19 Alpha must threaten 1★ Han (got %.1f hits)", snap.Health / alpha19.ATK))
end)

test("Tower enemy stats rise within each biome", function()
	assert(Balance.ExpectedSquadSize(1) == 2 and Balance.ExpectedSquadSize(5) == 3 and Balance.ExpectedSquadSize(10) == 4)
	assert(Balance.ExpectedSquadSize(15) == 5 and Balance.ExpectedSquadSize(50) == 5)
	for biome = 0, 9 do
		for _, role in { "REGULAR", "ELITE", "ALPHA", "BOSS" } do
			local last
			for i = 1, 5 do
				local s = Balance.GetTowerFloorStats(biome * 5 + i, role)
				assert(s.MaxHP > 0 and s.ATK > 0)
				if last then assert(s.MaxHP >= last.MaxHP and s.ATK >= last.ATK, role .. " should not get easier inside a biome") end
				last = s
			end
		end
	end
	-- The sawtooth: the first floor of the next biome is a breather compared with the boss floor's jump, not a reset.
	local boss5, reg6 = Balance.GetTowerFloorStats(5, "REGULAR"), Balance.GetTowerFloorStats(6, "REGULAR")
	assert(reg6.MaxHP >= boss5.MaxHP * 0.8, "next biome never starts far below the boss floor")
	assert(Balance.GetFloorStats(1, "ALPHA").MaxHP > Balance.GetFloorStats(1, "ELITE").MaxHP)
	assert(Balance.GetFloorStats(1, "ALPHA").MaxHP < Balance.GetFloorStats(1, "BOSS").MaxHP)
end)

local Mobs = require(nodes["ReplicatedStorage.Shared.Config.MobCatalog"])
local TowerProgress = require(nodes["ReplicatedStorage.Shared.Util.TowerProgress"])

test("Phase 6 M3b: each biome has one Alpha, used as the boss of floors 1-4 only", function()
	for biomeIndex, biome in ipairs(Mobs.Biomes) do
		local alpha, elite = Mobs.Get(biome.AlphaEnemyId), Mobs.Get(biome.EliteEnemyId)
		assert(alpha and alpha.Alpha == true and alpha.Role == "ELITE" and alpha.BiomeId == biome.Id)
		assert(alpha.Id ~= elite.Id and alpha.DisplayName ~= elite.DisplayName, "Alpha is a different enemy from the camp Elite")
		assert(alpha.Rig.ProposedFamily == elite.Rig.ProposedFamily and alpha.Bounds.Height > elite.Bounds.Height)
		local kit = Combat.Get(alpha.Id)
		assert(kit.Alpha == true and #kit.Attacks == 4 and kit.Attacks[4].Leap == true, "Alpha kit: cleave, targeted disc, self quake and the Step 9 Leap")
		local hasQuake = false
		for _, a in kit.Attacks do if a.Shape == "SELF_DISC" then hasQuake = true end end
		assert(hasQuake)
		for i = 1, 5 do
			local id = (biomeIndex - 1) * 5 + i
			local floor = Floors.Get(id)
			local listed = false
			for _, e in floor.Encounters do if e.EnemyId == biome.AlphaEnemyId then listed = true end end
			assert(listed == (i < 5), "Alpha is on floors 1-4 of its biome only")
			assert(TowerProgress.GetFloorBossEnemyId(id) == (if i == 5 then biome.BossEnemyId else biome.AlphaEnemyId))
			local stats = Floors.GetEnemyStats(id, biome.AlphaEnemyId)
			assert((stats ~= nil) == (i < 5))
			if stats then
				local eliteStats = Floors.GetEnemyStats(id, biome.EliteEnemyId)
				assert(stats.MaxHP > eliteStats.MaxHP and stats.ATK > eliteStats.ATK, "Alpha out-stats the camp Elite")
			end
		end
	end
end)

local RelicConfig = require(nodes["ReplicatedStorage.Shared.Config.RelicConfig"])

local function expectedRelicPayout(floorId: number, role: string, currency: string): number
	local reward = Floors.GetKillRewards(floorId, role)
	local biome = RelicConfig.GetBiomeForFloor(floorId)
	local chances = { 1 - reward.UrnChance - reward.CoreChance - reward.HeartChance,
		reward.UrnChance, reward.CoreChance, reward.HeartChance }
	local expected = 0
	for tier, chance in chances do
		expected += chance * RelicConfig.Items[biome.DropTable[tier]].Payout[currency]
	end
	local multiplier = if currency == "Gems" then reward.GemMultiplier else reward.RelicMultiplier
	return reward.RelicChance * expected * multiplier
end

test("Early relics pay more and every later floor gives better repeat relic returns per kill", function()
	local verdant = RelicConfig.Items.VERDANT_GEODE.Payout
	local fungal = RelicConfig.Items.FUNGAL_GEODE.Payout
	local ashen = RelicConfig.Items.ASHEN_GEODE.Payout
	assert(verdant.Gems == 94 and verdant.Gold >= 300)
	assert(fungal.Gems > verdant.Gems and fungal.Gold >= 1400)
	assert(ashen.Gems > fungal.Gems)
	assert(Floors.GetKillRewards(1, "REGULAR").RelicChance >= 0.04)
	assert(Floors.GetKillRewards(1, "ELITE").RelicChance >= 0.16)

	for _, currency in { "Gold", "Gems" } do
		for _, role in { "REGULAR", "ELITE", "ALPHA", "BOSS" } do
			for floorId = 2, 50 do
				assert(expectedRelicPayout(floorId, role, currency) > expectedRelicPayout(floorId - 1, role, currency))
			end
		end
	end
end)

test("Rare relics outpay shards in deeper biomes even after floor scaling", function()
	local function bankedGems(floorId: number, tier: number): number
		local biome = RelicConfig.GetBiomeForFloor(floorId)
		local _, multiplier = Floors.RelicFloorMultipliers(floorId)
		return math.round(RelicConfig.Items[biome.DropTable[tier]].Payout.Gems * multiplier)
	end

	assert(bankedGems(1, 3) > bankedGems(15, 1), "Verdant Tier 3 beats Ashen shards, including Floor 12")
	assert(bankedGems(1, 4) > bankedGems(20, 1), "Verdant Tier 4 beats Frozen shards, including Floor 16")
	for firstFloor = 6, 31, 5 do
		assert(bankedGems(firstFloor, 3) > bankedGems(firstFloor + 19, 1), "Tier 3 beats shards three biomes up")
	end
	for firstFloor = 1, 46, 5 do
		assert(bankedGems(firstFloor, 4) >= 1.30 * bankedGems(firstFloor, 3), "Tier 4 keeps a payout premium")
	end
	assert(RelicConfig.Items.THRONE_HEART.Payout.Gems == 7000, "Floor 50 Heart base payout")
end)

local TowerRun = require(nodes["ReplicatedStorage.Shared.Util.TowerRun"])

test("Phase 6 M5: the climb streak grows on consecutive clears, restarts on a gap and ignores repeats", function()
	local run = TowerRun.New(3, 0)
	assert(run.Streak == 0 and TowerRun.StreakMultiplier(0) == 1)
	assert(TowerRun.RecordFloorClear(run, 3) == 1, "the first clear starts the streak")
	assert(TowerRun.RecordFloorClear(run, 3) == 1, "clearing the same floor again changes nothing")
	assert(TowerRun.RecordFloorClear(run, 4) == 2 and TowerRun.RecordFloorClear(run, 5) == 3)
	assert(run.FloorsCleared == 3 and run.BestStreak == 3)
	assert(TowerRun.RecordFloorClear(run, 9) == 1, "a gap restarts the streak at 1")
	assert(run.BestStreak == 3, "the best streak is remembered")
	assert(math.abs(TowerRun.StreakMultiplier(3) - 1.15) < 1e-9)
	assert(TowerRun.StreakMultiplier(19) < 2 and TowerRun.StreakMultiplier(20) == 2 and TowerRun.StreakMultiplier(40) == 2, "+5% a floor caps at +100% after 20 floors")
end)

test("portal hints preview the next clear using this run's last credited floor", function()
	assert(TowerRun.PortalHint("ASCEND", 14, 3, 13) == "Clear Floor 14 for +20% relic rewards")
	assert(TowerRun.PortalHint("RERUN", 13, 3, 13) == "Rerun Floor 13 · Keeps +15%")
	assert(TowerRun.PortalHint("ASCEND", 13, 3, 13) == "Clear Floor 13 · Keeps +15%")
	assert(TowerRun.PortalHint("ASCEND", 15, 3, 13) == "Clearing this floor starts a new streak")
	assert(TowerRun.PortalHint("RERUN", 12, 3, 13) == "Clearing this floor starts a new streak")
	assert(TowerRun.PortalHint("ASCEND", 24, 20, 23) == "Clear Floor 24 · Relic bonus stays at max")
	assert(TowerRun.PortalHint("RETURN", 0, 3, 50) == "Return to Hub · Ends your run")
	assert(TowerRun.PortalHint("RERUN", 50, 0, nil) == "Clear Floor 50 for +5% relic rewards")
	local run = TowerRun.New(48, 0)
	for floor = 48, 50 do TowerRun.RecordFloorClear(run, floor) end
	assert(TowerRun.RecordFloorClear(run, 50) == 3)
	assert(TowerRun.PortalHint("RERUN", 50, run.Streak, run.LastClearedFloor) == "Rerun Floor 50 · Keeps +15%")
	assert(TowerRun.RecordFloorClear(run, 48) == 1)
end)

test("relic receipts separate the streak contribution using the rounded credit and rounded base", function()
	local goldFactor, gemFactor = Floors.RelicFloorMultipliers(50)
	local apex = RelicConfig.Items.THRONE_HEART.Payout
	local gems, streakGems = TowerRun.RelicCredit(apex.Gems * gemFactor, TowerRun.StreakMultiplier(3))
	assert(gems == math.round(apex.Gems * gemFactor * 1.15))
	assert(gems - streakGems == math.round(apex.Gems * gemFactor))
	local baseGold = apex.Gold * 0.75 * 1.25 * goldFactor -- extraction scalar and Market multiplier
	local gold, streakGold = TowerRun.RelicCredit(baseGold, TowerRun.StreakMultiplier(21))
	assert(gold == math.round(baseGold * 2) and gold - streakGold == math.round(baseGold))
	local noStreak, noBonus = TowerRun.RelicCredit(10.6, TowerRun.StreakMultiplier(0))
	assert(noStreak == 11 and noBonus == 0)
	local rounded, contribution = TowerRun.RelicCredit(10.6, TowerRun.StreakMultiplier(1))
	assert(rounded == 11 and contribution == 0, "a rounded base must not be multiplied again (11 x 1.05 would round to 12)")
end)

test("Phase 6 M5: banking makes earnings safe without touching the streak; a wipe takes 25% of what is unbanked", function()
	local run = TowerRun.New(1, 0)
	TowerRun.AddEarnings(run, 1000, 41, 12)
	TowerRun.AddRelicPayout(run, 250, 10)
	TowerRun.RecordFloorClear(run, 1)
	assert(run.UnbankedGold == 1000 and run.GoldEarned == 1000 and run.Kills == 12)
	assert(run.UnbankedGems == 41 and run.RelicGold == 250 and run.RelicGems == 10, "relic payouts are banked, not at risk")
	local lossGold, lossGems = TowerRun.WipeLoss(run, 5000, 500)
	assert(lossGold == 250 and lossGems == 10, "25% of unbanked, rounded down")
	-- Never more than the balance holds.
	local capGold, capGems = TowerRun.WipeLoss(run, 100, 3)
	assert(capGold == 100 and capGems == 3)
	local bankedGold, bankedGems = TowerRun.Bank(run)
	assert(bankedGold == 1000 and bankedGems == 41 and run.UnbankedGold == 0 and run.UnbankedGems == 0)
	assert(run.Streak == 1, "banking does not reset the streak")
	local afterGold, afterGems = TowerRun.WipeLoss(run, 5000, 500)
	assert(afterGold == 0 and afterGems == 0, "banked earnings cannot be lost")
	local summary = TowerRun.Summary(run, "WIPE", 90, 250, 10)
	assert(summary.Reason == "WIPE" and summary.Seconds == 90 and summary.LossGold == 250 and summary.BestStreak == 1 and summary.Streak == 1)
end)


test("Phase 6: Rift Attunement caps one hero's tower power by the Master's highest floor and rises as they climb", function()
	local astrea = { TemplateId = "hero_astrea", Stars = 1, Level = 1, QualityScalar = 1, Rarity = 7, ComaUntilTimestamp = 0 }
	local weapon = { Star = 1, Rarity = 1, TemplateId = "art_hunters_shortbow" }
	local raw = StatFormulas.GetHeroPower(astrea, weapon)
	local last = 0
	for floorReached = 1, 50 do
		local cap = StatFormulas.GetAttunementCap(floorReached)
		assert(cap >= last, "the cap never falls as the Master climbs")
		last = cap
	end
	local cap10 = StatFormulas.GetAttunementCap(10)
	assert(StatFormulas.GetAttunementCap(1) == 43750 and cap10 == 1250000, "retuning floor guidance preserves the cap")
	assert(StatFormulas.GetTowerSquadPower({
		MaxFloorReached = 10, SquadPower = 3 * cap10, SquadPowerByHero = { a = 2.5 * cap10, b = 0.5 * cap10 },
	}) == 1.5 * cap10, "the selector counts each deployed hero at their own capped power")
	assert(raw > cap10, string.format("a Mythical pull must exceed what floor 10 allows: raw %d cap10 %d", raw, cap10))
	local atkMult, hpMult = StatFormulas.GetAttunedMultipliers(astrea, weapon, 1, cap10)
	assert(atkMult < 1 and atkMult > 0 and hpMult <= 1 and hpMult > 0, string.format("mults %s %s", atkMult, hpMult))
	-- ATK and HP get their own factors, landing the hero exactly on the cap and keeping its attack speed.
	local full = StatFormulas.GetCombatSnapshot(astrea, weapon, false, false, 1)
	local capped = StatFormulas.GetCombatSnapshot(astrea, weapon, false, false, atkMult, hpMult)
	local attuned = 10 * capped.AttackDamage / capped.TickInterval + capped.Health
	assert(math.abs(attuned - cap10) / cap10 < 0.001, string.format("attuned %d vs cap %d", attuned, cap10))
	assert(capped.AttackInterval == full.AttackInterval and capped.AttackSpeed == full.AttackSpeed)
	assert(math.abs(capped.Health / full.Health - hpMult) < 1e-3 and math.abs(capped.AttackDamage / full.AttackDamage - atkMult) < 1e-3)
	-- Heroes under the cap are untouched, and the starter pair is under floor 1's cap.
	local catio = { TemplateId = "hero_catio", Stars = 1, Level = 1, QualityScalar = 1, Rarity = 3, ComaUntilTimestamp = 0 }
	local ca, ch = StatFormulas.GetAttunedMultipliers(catio, { Star = 1, Rarity = 1, TemplateId = "art_miner_pickaxe" }, 1.2, StatFormulas.GetAttunementCap(1))
	assert(ca == 1.2 and ch == 1.2)
	local na, nh = StatFormulas.GetAttunedMultipliers(astrea, weapon, 1.2, nil)
	assert(na == 1.2 and nh == 1.2, "no cap means no change")
	-- Labor is not capped: the effective labor formula does not take the cap at all.
	assert(StatFormulas.GetEffectiveLabor(astrea, "FACILITY_GUARD_POST") > 0)
end)


test("Rift Attunement caps damage and HP apart, so a huge weapon cannot shrink a hero's HP", function()
	local split = StatFormulas.SplitAttunement
	-- Both over budget: each side lands on its own share of the cap.
	local a, h = split(9000, 3000, 1000, 0.4)
	assert(math.abs(9000 * a - 600) < 1e-6 and math.abs(3000 * h - 400) < 1e-6)
	-- Weapon-inflated damage with modest HP: HP keeps its full value and damage takes the rest of the cap.
	a, h = split(1e9, 200, 1000, 0.4)
	assert(h == 1 and math.abs(1e9 * a - 800) < 1e-6, "HP is untouched when only damage is over budget")
	-- HP-heavy hero: damage is untouched and HP takes the rest.
	a, h = split(100, 5000, 1000, 0.4)
	assert(a == 1 and math.abs(5000 * h - 900) < 1e-6)
	-- Under the cap: no change.
	a, h = split(300, 300, 1000, 0.4)
	assert(a == 1 and h == 1)
	-- A real hero with a top weapon keeps its archetype HP share cleanly when attuned (at least as much as a single factor).
	local astrea = { TemplateId = "hero_astrea", Stars = 1, Level = 1, QualityScalar = 1, Rarity = 7, ComaUntilTimestamp = 0 }
	local weapon = { Star = 7, Rarity = 8, TemplateId = "art_hunters_shortbow" }
	local cap = StatFormulas.GetAttunementCap(8)
	local full = StatFormulas.GetCombatSnapshot(astrea, weapon, false, false, 1)
	local power = 10 * full.AttackDamage / full.TickInterval + full.Health
	assert(power > cap * 10, "the weapon must push the hero far over the cap")
	local _, hpMult = StatFormulas.GetAttunedMultipliers(astrea, weapon, 1, cap)
	local share = StatFormulas.GetAttunementHPShare("hero_astrea")
	assert(share > 0 and share < 1)
	assert(full.Health * hpMult >= math.min(full.Health, cap * share) - 1, "HP keeps its archetype share of the cap")
	assert(full.Health * hpMult >= full.Health * (cap / power), "split attunement never leaves less HP than a single factor")
end)


test("Phase 6 M6: the sim runs at 10 Hz and finer ticks let weapon attack-speed bonuses show", function()
	assert(Balance.TickSeconds == 0.1)
	assert(Balance.ScheduledInterval(0.85) == 0.9 and Balance.ScheduledInterval(0.79) == 0.8 and Balance.ScheduledInterval(0.05) == 0.1)
	local han = { TemplateId = "hero_han", Stars = 1, Level = 1, QualityScalar = 1, Rarity = 1, ComaUntilTimestamp = 0 }
	local bare = StatFormulas.GetCombatSnapshot(han, nil)
	local uncommon = StatFormulas.GetCombatSnapshot(han, { Star = 1, Rarity = 2, TemplateId = "art_rusty_daggers" })
	-- At 5 Hz (0.2 s steps) an Uncommon weapon's +7.5% left Han at a 1.0 s tick; at 10 Hz it now drops him from 0.9 s to 0.8 s.
	assert(bare.TickInterval == 0.9 and uncommon.TickInterval == 0.8, string.format("bare %.1f uncommon %.1f", bare.TickInterval, uncommon.TickInterval))
	assert(uncommon.DPS > bare.DPS)
end)

print("Phase 6 run-loop tests: " .. passed .. " passed")
