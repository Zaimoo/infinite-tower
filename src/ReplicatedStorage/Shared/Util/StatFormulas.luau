--!strict
-- ReplicatedStorage/Shared/Util/StatFormulas.luau
-- Pure Mathematical Formulas from Document 1 (Section 4) & Document 3

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HeroCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("HeroCatalog"))
local ArtifactCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local PitBalanceConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("PitBalanceConfig"))

local B = require(ReplicatedStorage.Shared.Config.StatBalance)
local ReforgeRules = require(ReplicatedStorage.Shared.Util.ReforgeRules)
local TowerFloorConfig = require(ReplicatedStorage.Shared.Config.TowerFloorConfig)
local EconomyTuning = require(ReplicatedStorage.Shared.Config.EconomyTuning)
local FacilityConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("FacilityConfig"))
local StatFormulas = {}

-- Each star rank has its own Lv 1-10 track; promotion resets the hero to Lv 1 of the next star.
-- Stats and EXP use the effective level (S-1)*10 + L, so 3★ Lv 5 equals the old 3★ Lv 25.
StatFormulas.LevelsPerStar = 10
function StatFormulas.GetMaxLevel(_stars: number?): number
	return StatFormulas.LevelsPerStar
end

function StatFormulas.GetEffectiveLevel(stars: number?, level: number?): number
	local s = if type(stars) == "number" then math.clamp(math.floor(stars), 1, PitBalanceConfig.MaxStars) else 1
	local l = if type(level) == "number" then math.clamp(math.floor(level), 1, StatFormulas.LevelsPerStar) else 1
	return (s - 1) * StatFormulas.LevelsPerStar + l
end

function StatFormulas.GetEquippedArtifact(profile: any, hero: any): any?
 return profile and profile.Artifacts and hero and hero.EquippedArtifactUUID and profile.Artifacts[hero.EquippedArtifactUUID] or nil
end

-- XP Required for Level L -> L + 1 at star S: round(50 * (E ^ 1.45)), E = effective level, so every star costs more.
function StatFormulas.GetXPRequiredForNextLevel(level: number, stars: number?): number
	return math.round(50 * (StatFormulas.GetEffectiveLevel(stars, level) ^ 1.45))
end

-- Synthesis ("The Pit") Fodder XP: (100 * 3^(FodderStars - 1)) + (25 * FodderLevel)
function StatFormulas.CalculateSynthesisXP(fodderStars: number, fodderLevel: number): number
	local config = PitBalanceConfig.Synthesis
	return (config.BaseXP * (config.StarMultiplier ^ (fodderStars - 1))) + (config.LevelXP * fodderLevel)
end

-- Star Promotion Multipliers: 1.5^(S-1) Combat, 1.35^(S-1) Labor (heroes are summoned at 1★)
function StatFormulas.GetPromotionCombatMult(stars: number): number
	return PitBalanceConfig.Promotion.CombatMultiplier ^ (stars - 1)
end

function StatFormulas.GetPromotionLaborMult(stars: number): number
	return PitBalanceConfig.Promotion.LaborMultiplier ^ (stars - 1)
end

-- Promotion Gold cost from `currentStars`, scaled by the hero's inherent rarity (StatBalance.RarityGoldFactor).
function StatFormulas.GetPromotionGoldCost(currentStars: number, rarity: number?): number
	local cost = PitBalanceConfig.Promotion[currentStars]
	return if cost then math.round(cost.Gold * B.RarityGoldFactor(rarity)) else 9999999
end

-- Promotion Stone cost from `currentStars`, scaled by the hero's inherent rarity (StatBalance.RarityStoneFactor),
-- rounded up so every tier above Common costs more than the base.
function StatFormulas.GetPromotionStoneCost(currentStars: number, rarity: number?): number
	local cost = PitBalanceConfig.Promotion[currentStars]
	return if cost then math.ceil(cost.PromotionStone * B.RarityStoneFactor(rarity) - 1e-7) else 9999999
end

-- Inherent rarity tier (Phase 4 §7). Saves without the field fall back to the template's rarity.
function StatFormulas.GetHeroRarity(hero: any): number
	local rarity = hero and hero.Rarity
	if B.Integer(rarity, 1, 16) then
		return rarity
	end
	return HeroCatalog.RarityOf(hero and hero.TemplateId)
end

-- Mirror heroes (The Gilded Mirror, docs/gilded-mirror-plan.md §2.1) have no stats of their own. Their base power is
-- GetMirrorPercent of their source: the Master's best NORMAL hero by power without a weapon or Training Grounds.
-- That power is split into HP and ATK by the mirror hero's own archetype shape (its seed's HP, ATK and interval), so
-- 10 x DPS + HP before the weapon equals the target. Their own weapon and Training Grounds then apply as usual.
-- The server stores the source on each mirror hero (RefreshMirrorSources) so snapshots don't need the profile.
function StatFormulas.IsMirror(hero: any): boolean
	return hero ~= nil and HeroCatalog.IsMirror(hero.TemplateId)
end

function StatFormulas.GetMirrorPercent(hero: any): number
	local base = B.MirrorBase[StatFormulas.GetHeroRarity(hero)] or B.MirrorBase[7]
	local stars = if B.Integer(hero and hero.Stars, 1, PitBalanceConfig.MaxStars) then hero.Stars else 1
	return base + B.MirrorPerStar * (stars - 1)
end

export type MirrorSource = { UUID: string, Name: string, Stars: number, Level: number, Power: number, Labor: number }

-- Used only if a mirror hero has no source yet (a client copy before the first refresh). The server keeps one
-- normal hero in every roster (PitService), so this is a safety net: a 1★ Lv 1 Common.
local FALLBACK_SOURCE_HERO = { UUID = "", TemplateId = "hero_gide", DisplayName = "", Stars = 1, Level = 1, Rarity = 1, QualityScalar = 1 }
local fallbackSource: MirrorSource? = nil

function StatFormulas.DescribeMirrorSource(source: any): MirrorSource
	return { UUID = source.UUID or "", Name = source.DisplayName or "", Stars = source.Stars or 1, Level = source.Level or 1,
		Power = StatFormulas.GetHeroPower(source, nil, 1), Labor = StatFormulas.GetEffectiveLabor(source, "") }
end

-- The Master's best normal hero: highest power without a weapon (ties go to the lower UUID, so the pick is stable).
function StatFormulas.GetMirrorSource(profile: any): any?
	local best, bestPower = nil, -1
	for uuid, hero in pairs(profile and profile.Heroes or {}) do
		if not StatFormulas.IsMirror(hero) then
			local power = StatFormulas.GetHeroPower(hero, nil, 1)
			if power > bestPower or (power == bestPower and best and tostring(uuid) < tostring(best.UUID)) then
				best, bestPower = hero, power
			end
		end
	end
	return best
end

-- Writes the current source onto every mirror hero. Returns true when any mirror hero's source changed.
function StatFormulas.RefreshMirrorSources(profile: any): boolean
	local source = StatFormulas.GetMirrorSource(profile)
	local info = source and StatFormulas.DescribeMirrorSource(source)
	local changed = false
	for _, hero in pairs(profile and profile.Heroes or {}) do
		if StatFormulas.IsMirror(hero) then
			local old = hero.MirrorSource
			local same = old ~= nil and info ~= nil and old.UUID == info.UUID and old.Power == info.Power and old.Labor == info.Labor
				and old.Stars == info.Stars and old.Level == info.Level and old.Name == info.Name
			if not same and not (old == nil and info == nil) then
				hero.MirrorSource = if info then table.clone(info) else nil
				changed = true
			end
		end
	end
	return changed
end

-- The short level label every hero list shows: "Lv.5", or "Mirror 152%" for a mirror hero (they don't level).
function StatFormulas.LevelText(hero: any): string
	if StatFormulas.IsMirror(hero) then
		return string.format("Mirror %d%%", math.round(StatFormulas.GetMirrorPercent(hero) * 100))
	end
	return string.format("Lv.%d", if hero and type(hero.Level) == "number" then hero.Level else 1)
end

-- "Copies 152% of Astrea's power" for a mirror hero, nil for anyone else.
function StatFormulas.MirrorDescription(hero: any): string?
	if not StatFormulas.IsMirror(hero) then return nil end
	local source = hero.MirrorSource
	local name = if type(source) == "table" and type(source.Name) == "string" and source.Name ~= "" then source.Name .. "'s" else "your best hero's"
	return string.format("Copies %d%% of %s power", math.round(StatFormulas.GetMirrorPercent(hero) * 100), name)
end

local function mirrorSourceOf(hero: any): MirrorSource
	local source = hero.MirrorSource
	if type(source) == "table" and B.Finite(source.Power) and source.Power >= 0 and B.Finite(source.Labor) then
		return source
	end
	if not fallbackSource then fallbackSource = StatFormulas.DescribeMirrorSource(FALLBACK_SOURCE_HERO) end
	return fallbackSource :: MirrorSource
end

-- HP and ATK before the weapon and Training Grounds.
function StatFormulas.GetMirrorBase(hero: any): (number, number)
	local seed = HeroCatalog.Seeds[hero.TemplateId]
	local target = mirrorSourceOf(hero).Power * StatFormulas.GetMirrorPercent(hero)
	local h, a = seed.BaseHP_1Star, seed.BaseATK_1Star
	local k = target / (10 * a / B.ScheduledInterval(seed.AttackInterval) + h)
	return k * h, k * a
end

-- Canonical four-stat snapshot. Legacy base fields are never multiplied again.
-- trainingMultiplier: from The Training Grounds (GDD Section 4.3.2.C)
-- hpMultiplier: optional separate HP factor (Rift Attunement caps ATK and HP apart); defaults to trainingMultiplier.
function StatFormulas.GetCombatSnapshot(hero: any, artifact: any?, inOverdrive: boolean?, _inBloodPact: boolean?, trainingMultiplier: number?, hpMultiplier: number?): any
 local seed=HeroCatalog.Seeds[hero.TemplateId]
 local stars=B.Integer(hero.Stars,1,PitBalanceConfig.MaxStars) and hero.Stars or 1
 local level=StatFormulas.GetEffectiveLevel(stars,hero.Level)
 local quality=B.Finite(hero.QualityScalar) and math.clamp(hero.QualityScalar,.9,1.15) or 1
 local growth=B.HeroPromotionMultiplier^(stars-1)*B.LevelMultiplier^(level-1)*B.HeroRarityCombat(StatFormulas.GetHeroRarity(hero))
 local power,speed=0,0
 if artifact then power,speed=ArtifactCatalog.CalculateEffectiveStats(artifact.Star,artifact.Rarity,nil,artifact.TemplateId) end
 -- Weapon Reforge enchantment (GDD §7.6): Keen multiplies damage, Vigor HP, Swift adds attack speed. Applied before
 -- Rift Attunement, which reads this snapshot, so the cap still holds.
 local enchantmentATK,enchantmentHP,enchantmentSpeed=ReforgeRules.Bonuses(artifact)
 speed+=enchantmentSpeed
 local mult = trainingMultiplier or 1.0
 local baseATK,baseHP=(seed and seed.BaseATK_1Star or 35)*quality*growth,(seed and seed.BaseHP_1Star or 280)*quality*growth
 if seed and (seed :: any).Mirror then baseHP,baseATK=StatFormulas.GetMirrorBase(hero) end
 local damage=math.round(baseATK*(1+power/B.WeaponPowerDivisor)*mult*enchantmentATK)
 local health=math.round(baseHP*(1+power/B.WeaponHPDivisor)*(hpMultiplier or mult)*enchantmentHP)
 local baseInterval=seed and seed.AttackInterval or hero.AttackInterval or 1
 local interval=math.max(.2,baseInterval/(1+speed))
 local tickInterval=B.ScheduledInterval(interval)
 local exhaustion=if (hero.ComaUntilTimestamp or 0)>os.time() then 0 else 1
 return {AttackDamage=damage,Health=health,AttackSpeed=1/interval,MovementSpeed=seed and seed.MovementSpeed or 20,
  AttackInterval=interval,TickInterval=tickInterval,DPS=math.round(damage/tickInterval*exhaustion*10)/10,
  ATK=damage,HP=health,WeaponPower=power}
end

-- Rift Attunement (Phase 6): in the tower, one hero's power is capped by how far its Master has climbed, so a lucky or premium
-- pull is felt without skipping a biome. The pull itself (hero, star, rarity) is never changed, and labor is not capped.
-- The cap is AttunementHeadroom x an on-curve hero two floors ahead of the highest floor reached, and rises with every new floor.
-- Economy Step 3 (EconomyTuning AttunementPerHero): the reference is already one on-curve hero, two floors ahead even
-- past Floor 50 (TowerFloorConfig extrapolates), so it is not divided by the squad size. Live clamps at Floor 50.
-- Combat Step 12 (economy Step 5): the headroom is EconomyTuning AttunementHeadroom (global, live 1.25). With UnifiedCurve and
-- AttunementPerHero on, 1.13 keeps the cap about 2.6x an on-curve hero through Floor 35; the accelerating top biomes make
-- two floors ahead a bigger step, up to about 3.9x on Floor 50 (tools/econ-model --verify).
function StatFormulas.GetAttunementHeadroom(): number
 return EconomyTuning.Read("AttunementHeadroom") :: number
end
StatFormulas.AttunementFloorsAhead = 2
local attunementCaps: { [string]: { number } } = {} -- one table per setting combination (curve x reference x headroom)
function StatFormulas.GetAttunementCap(maxFloorReached: number?): number
 local floor=math.clamp(math.floor(maxFloorReached or 1),1,TowerFloorConfig.FloorCount)
 local perHero=EconomyTuning.Read("AttunementPerHero")==true
 local headroom=StatFormulas.GetAttunementHeadroom()
 local key=(if perHero then "h" else "m")..(if B.UnifiedCurveOn() then "u" else "l")..tostring(headroom)
 local caps=attunementCaps[key]
 if not caps then
  -- Climbing never lowers the cap, even where the sawtooth or a bigger expected squad would: take the running maximum.
  local built,best={},0
  for f=1,TowerFloorConfig.FloorCount do
   local reference
   if perHero then
    reference=TowerFloorConfig.AttunementReferencePower(f+StatFormulas.AttunementFloorsAhead)
   else
    reference=TowerFloorConfig.AttunementReferencePower(math.min(TowerFloorConfig.FloorCount,f+StatFormulas.AttunementFloorsAhead))/B.ExpectedSquadSize(f)
   end
   best=math.max(best,headroom*reference)
   built[f]=best
  end
  caps=built
  attunementCaps[key]=built
 end
 return caps[floor]
end
-- HP's share of a hero's power from its own archetype shape (seed HP, ATK and interval, before weapon and training).
function StatFormulas.GetAttunementHPShare(templateId: string?): number
 local seed=templateId and HeroCatalog.Seeds[templateId]
 local h,a=seed and seed.BaseHP_1Star or 280,seed and seed.BaseATK_1Star or 35
 local dmg=10*a/B.ScheduledInterval(seed and seed.AttackInterval or 1)
 return if dmg+h>0 then h/(dmg+h) else .5
end
-- Splits `cap` between the damage term (10 x DPS) and HP so one inflated stat never drains the other. Each side gets
-- the hero's archetype share of the cap, and whatever one side does not use flows to the other. Returns the factors to
-- apply to ATK and HP (1 and 1 when under the cap). The attuned power still lands exactly on the cap.
function StatFormulas.SplitAttunement(damagePower: number, hp: number, cap: number?, hpShare: number): (number, number)
 if not cap or damagePower+hp<=cap or damagePower+hp<=0 then return 1,1 end
 local hpBudget,dmgBudget=cap*hpShare,cap*(1-hpShare)
 if hp<hpBudget then dmgBudget=cap-hp elseif damagePower<dmgBudget then hpBudget=cap-damagePower end
 return (if damagePower>0 then math.min(1,dmgBudget/damagePower) else 1),(if hp>0 then math.min(1,hpBudget/hp) else 1)
end
-- The ATK and HP multipliers to apply for one hero: the Training Grounds multiplier, each reduced if the hero would
-- exceed `cap`. Damage and HP are capped apart (SplitAttunement), so a huge weapon cannot shrink the hero's HP.
function StatFormulas.GetAttunedMultipliers(hero: any, artifact: any?, trainingMultiplier: number?, cap: number?): (number, number)
 local mult=trainingMultiplier or 1
 if not cap then return mult,mult end
 local v=StatFormulas.GetCombatSnapshot(hero,artifact,false,false,mult)
 local atkF,hpF=StatFormulas.SplitAttunement(10*v.AttackDamage/v.TickInterval,v.Health,cap,StatFormulas.GetAttunementHPShare(hero.TemplateId))
 return mult*atkF,mult*hpF
end
function StatFormulas.GetEffectiveCombatStats(hero: any, inBloodPact: boolean?, inOverdrive: boolean?, artifact: any?, trainingMultiplier: number?, hpMultiplier: number?): (number,number,number,number)
 local v=StatFormulas.GetCombatSnapshot(hero,artifact,inOverdrive,inBloodPact,trainingMultiplier,hpMultiplier)
 return v.AttackDamage,v.Health,v.DPS,v.AttackInterval
end
function StatFormulas.GetEffectiveLabor(hero: any, targetFacilityAssignment: string?): number
 local seed=HeroCatalog.Seeds[hero.TemplateId]
 local stars=B.Integer(hero.Stars,1,PitBalanceConfig.MaxStars) and hero.Stars or 1
 local level=StatFormulas.GetEffectiveLevel(stars,hero.Level)
 local q=B.Finite(hero.QualityScalar) and math.clamp(hero.QualityScalar,.9,1.15) or 1
 local pref=seed and seed.PreferredFacility or ""
 local target=targetFacilityAssignment or hero.Assignment or ""
 local synergy=pref=="ALL" or (pref~="" and pref==target) or (target=="FACILITY_GODS_BLESSING" and (hero.Archetype or seed and seed.Archetype)=="Healer")
 -- Mirror heroes copy their source's labor at 100%; their own facility synergy still applies.
 if seed and (seed :: any).Mirror then return math.round(mirrorSourceOf(hero).Labor*(synergy and 1.25 or 1)*100)/100 end
 local rarity=B.HeroRarityLabor(StatFormulas.GetHeroRarity(hero))
 local labor=(seed and seed.BaseLabor_1Star or 14)*q*rarity*PitBalanceConfig.Promotion.LaborMultiplier^(stars-1)*(1+.05*(level-1))*(synergy and 1.25 or 1)
 return math.round(labor*100)/100
end

-- Passive Gold Rate: (BaseRate + 0.85 * sum(EffectiveLabor)) * (1 + 0.15 * BiomeBossTier)
-- `perks` is FortressTree.PerkBonuses(profile.FortressTree); omitted means no perks.
function StatFormulas.GetPassiveGoldRate(guardPostLevel: number, sumEffectiveLabor: number, biomeBossTier: number?, perks: any?): number
	if guardPostLevel <= 0 then return 0 end
	local cfg = FacilityConfig.UpgradeTable.GuardPost[guardPostLevel]
	local baseRate = (cfg and cfg.BaseGoldPerMin or 30) * (1 + (perks and perks.GuardPostRate or 0))
	local bossTier = math.clamp(biomeBossTier or 0, 0, 10)
	local rate = (baseRate + FacilityConfig.Constants.GuardPostLaborMultiplier * sumEffectiveLabor) * (1 + FacilityConfig.Constants.BiomeBossTierMultiplier * bossTier)
	return math.round(rate * 100) / 100
end

-- Offline Gold Accumulation: min(ElapsedMinutes, MaxOfflineCapMinutes) * PassiveGoldPerMin * OfflineEfficiency
function StatFormulas.CalculateOfflineGold(guardPostLevel: number, passiveGoldPerMin: number, elapsedMinutes: number, perks: any?): (number, number)
	if guardPostLevel <= 0 or passiveGoldPerMin <= 0 or elapsedMinutes <= 0 then
		return 0, 0
	end
	local cfg = FacilityConfig.UpgradeTable.GuardPost[guardPostLevel]
	if not cfg then return 0, 0 end
	local cappedMinutes = math.min(elapsedMinutes, cfg.MaxOfflineMinutes + (perks and perks.OfflineMinutes or 0))
	local gold = math.floor(cappedMinutes * passiveGoldPerMin * cfg.OfflineEfficiency)
	return gold, cappedMinutes
end

-- Market Loot Multiplier: 1 + BaseBonus + (0.005 * sum(EffectiveLabor))
function StatFormulas.GetMarketLootMultiplier(marketLevel: number, sumEffectiveLabor: number, perks: any?): number
	if marketLevel <= 0 then return 1.0 end
	local cfg = FacilityConfig.UpgradeTable.Market[marketLevel]
	local baseBonus = (cfg and cfg.BaseBonus or 0) + (perks and perks.MarketBonus or 0)
	local mult = 1.0 + baseBonus + (FacilityConfig.Constants.MarketLaborMultiplier * sumEffectiveLabor)
	return math.round(mult * 1000) / 1000
end

-- Training Combat Multiplier: 1 + BaseBonus + (0.004 * sum(EffectiveLabor))
function StatFormulas.GetTrainingCombatMultiplier(trainingLevel: number, sumEffectiveLabor: number, perks: any?): number
	if trainingLevel <= 0 then return 1.0 end
	local cfg = FacilityConfig.UpgradeTable.TrainingGrounds[trainingLevel]
	local baseBonus = (cfg and cfg.BaseBonus or 0) + (perks and perks.TrainingBonus or 0)
	local mult = 1.0 + baseBonus + (FacilityConfig.Constants.TrainingLaborMultiplier * sumEffectiveLabor)
	return math.round(mult * 1000) / 1000
end

-- Squad Power (Phase 5 §2.3): HeroPower = round(10 x DPS + Health), summed over deployed heroes.
-- DPS ignores coma (a downed hero still counts toward the squad's strength).
function StatFormulas.GetHeroPower(hero: any, artifact: any?, trainingMultiplier: number?): number
	local v = StatFormulas.GetCombatSnapshot(hero, artifact, false, false, trainingMultiplier)
	return math.round(10 * (v.AttackDamage / v.TickInterval) + v.Health)
end

function StatFormulas.GetSquadPower(profile: any, trainingMultiplier: number?): (number, { [string]: number })
	local total, perHero = 0, {}
	for uuid, hero in pairs(profile and profile.Heroes or {}) do
		if string.find(hero.Assignment or "", "^SQUAD_SLOT_") then
			local power = StatFormulas.GetHeroPower(hero, StatFormulas.GetEquippedArtifact(profile, hero), trainingMultiplier)
			perHero[uuid] = power
			total += power
		end
	end
	return total, perHero
end

-- The floor selector compares against the power the deployed heroes can bring into the tower.
function StatFormulas.GetTowerSquadPower(profile: any): number
	if not profile then return 0 end
	if not profile.SquadPowerByHero then return profile.SquadPower or 0 end
	local cap = StatFormulas.GetAttunementCap(profile.MaxFloorReached)
	local total = 0
	for _, power in pairs(profile.SquadPowerByHero) do
		total += math.min(power, cap)
	end
	return math.round(total)
end

-- Worker slots for a support facility: level table plus Fortress Tree perk slots. 0 while locked.
local WORKER_PERKS = { Market = "MarketWorkers", TrainingGrounds = "TrainingWorkers", GodsBlessing = "BlessingWorkers" }
function StatFormulas.GetFacilityMaxWorkers(facility: string, level: number, perks: any?): number
	if level <= 0 then return 0 end
	local tableForFacility = (FacilityConfig.UpgradeTable :: any)[facility]
	local cfg = tableForFacility and tableForFacility[level]
	local perkKey = WORKER_PERKS[facility]
	return (cfg and cfg.MaxWorkers or 1) + (if perkKey and perks then perks[perkKey] or 0 else 0)
end

return StatFormulas
