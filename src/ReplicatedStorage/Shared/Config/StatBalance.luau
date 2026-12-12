--!strict
-- Stat/progression data only. No banner, drop, reward or navigation settings.
local EconomyTuning = require(script.Parent.EconomyTuning)
local B = {}
B.Version = 2
B.TickSeconds = 0.10 -- Phase 6 M6: 10 Hz simulation (was 5 Hz). Attack intervals round up to this tick.
-- Every hero is summoned at 1★; promotion at The Pit multiplies combat by 1.5 per star (was 3).
B.HeroSummonStar = 1
B.HeroPromotionMultiplier = 1.5
B.LevelMultiplier = 1.08
-- Inherent hero rarity (Phase 4 §7). Heroes used to be summoned at a star equal to their tier, so tier t carried
-- 3^(t-1) from stars on top of 1.35^(t-1) (labor: 1.35^(t-1) on top of 1.12^(t-1)). Now that every pull is 1★,
-- the rarity factor folds that old star bonus in, scaled by RarityStarCompensation: Common to Rare keep 100% of their
-- old summoned power (so the early floors stay easy), Superior and above get 50%.
B.HeroRarityCombatMultiplier = 1.35
B.HeroRarityLaborMultiplier = 1.12
B.LegacySummonCombatMultiplier = 3
B.LegacySummonLaborMultiplier = 1.35
B.RarityStarCompensationFullTier = 3 -- tiers up to and including this one keep 100%
B.RarityStarCompensation = 0.5 -- tiers above it
function B.RarityCompensation(tier: number): number
	return if tier <= B.RarityStarCompensationFullTier then 1 else B.RarityStarCompensation
end
function B.HeroRarityCombat(tier: number): number
	return B.RarityCompensation(tier) * (B.LegacySummonCombatMultiplier * B.HeroRarityCombatMultiplier) ^ (tier - 1)
end
function B.HeroRarityLabor(tier: number): number
	return B.RarityCompensation(tier) * (B.LegacySummonLaborMultiplier * B.HeroRarityLaborMultiplier) ^ (tier - 1)
end
-- Mirror heroes (The Gilded Mirror, docs/gilded-mirror-plan.md) have no stats of their own: their base power is a
-- share of the Master's best normal hero. The share is set by rarity and rises by MirrorPerStar for every star above 1★.
B.MirrorBase = table.freeze({ [7] = 1.10, [8] = 1.20, [9] = 1.30, [10] = 1.40, [11] = 1.50 } :: { [number]: number })
B.MirrorPerStar = 0.02
B.MovementSpeed = 20
B.MaxAttackSpeed = 5
B.MaxHeroInventory = 50
B.MaxArtifactInventory = 50
B.WeaponPowerDivisor = 40
B.WeaponHPDivisor = 40
B.WeaponStarMultipliers = table.freeze({1, 1.6, 2.5, 4, 6.5, 10, 16})
B.RarityPower = table.freeze({20, 60, 180, 540, 1400, 3500, 7000, 10000, 14000, 20000, 28000, 40000, 56000, 80000, 112000, 160000})
B.RaritySpeed = table.freeze({.05, .075, .10, .13, .165, .20, .30, .35, .40, .45, .50, .55, .60, .65, .70, .75})
B.WeaponPromotionCosts = table.freeze({
	[1] = table.freeze({Donors=1, Gold=500, Gems=0}),
	[2] = table.freeze({Donors=2, Gold=2000, Gems=0}),
	[3] = table.freeze({Donors=3, Gold=8000, Gems=0}),
	[4] = table.freeze({Donors=4, Gold=25000, Gems=50}),
	[5] = table.freeze({Donors=5, Gold=75000, Gems=150}),
	[6] = table.freeze({Donors=6, Gold=250000, Gems=500}),
})
-- Promotion Gold scales with inherent rarity, for heroes at The Pit and weapons at the Forge, so late-game
-- promotions keep pace with late-game income. Tier 7 and above (Mythical, mirror heroes, Gildforged weapons)
-- use the Mythical factor. Gems and donors are not scaled.
B.RarityGoldMultiplier = table.freeze({1, 1, 1.5, 3, 8, 25, 60})
function B.RarityGoldFactor(tier: any): number
	local t = if B.Integer(tier, 1, 16) then tier else 1
	return B.RarityGoldMultiplier[math.min(t, #B.RarityGoldMultiplier)]
end
-- A hero's Promotion Stone cost scales with its inherent rarity too (each step rounded up), so a higher-tier
-- hero takes more Stones to promote: x1 Common up to x5 Mythical. Tier 7 and above (Mythical, mirror heroes)
-- use the Mythical factor. Weapons promote with donors and never use Stones.
B.RarityStoneMultiplier = table.freeze({1, 1.25, 1.5, 2, 3, 4, 5})
function B.RarityStoneFactor(tier: any): number
	local t = if B.Integer(tier, 1, 16) then tier else 1
	return B.RarityStoneMultiplier[math.min(t, #B.RarityStoneMultiplier)]
end
-- The cost to promote a weapon of `rarity` from `star` to star + 1, or nil at 7★.
function B.WeaponPromotionCost(star: any, rarity: any): any?
	local rule = if B.Integer(star, 1, 6) then B.WeaponPromotionCosts[star] else nil
	if not rule then return nil end
	return table.freeze({Donors=rule.Donors, Gold=math.round(rule.Gold*B.RarityGoldFactor(rarity)), Gems=rule.Gems})
end
function B.Finite(value: any): boolean
	return type(value)=="number" and value==value and math.abs(value)<math.huge
end
function B.Integer(value: any, low: number, high: number): boolean
	return B.Finite(value) and value%1==0 and value>=low and value<=high
end
function B.ScheduledInterval(interval: number): number
	return math.ceil(math.max(B.TickSeconds,interval)/B.TickSeconds-1e-10)*B.TickSeconds
end
function B.Format(value: any): string
	if not B.Finite(value) then return "0" end
	local magnitude=math.abs(value)
	for _,unit in {{1e12,"T"},{1e9,"B"},{1e6,"M"},{1e3,"K"}} do
		if magnitude>=unit[1] then return string.format("%.2f%s",value/unit[1],unit[2]) end
	end
	return value%1==0 and string.format("%.0f",value) or string.format("%.1f",value)
end
-- Expected builds are stat fixtures, never grants or acquisition restrictions.
-- Floors 1-9 keep the Phase 6 legacy rows (summoned at star = tier, 3x per star) and their playtested
-- towerCombatScale below. Each legacy row is {floor, squad size, hero stars, hero level, hero rarity tier,
-- weapon rarity tier, weapon stars}; the Floor 10 row only shapes floors 6-9 and never sets Floor 10 itself.
local legacyBuilds={{1,2,2,5,2,1,1},{5,3,2,10,2,2,1},{10,4,3,10,3,3,1}}
local legacyAnchors={}
for _,v in legacyBuilds do
	local g=B.LegacySummonCombatMultiplier^(v[3]-1)*B.LevelMultiplier^(v[4]-1)*B.HeroRarityCombatMultiplier^(v[5]-1)
	local power=B.RarityPower[v[6]]*B.WeaponStarMultipliers[v[7]]
	local damage=math.round(40*g*(1+power/B.WeaponPowerDivisor))
	local hp=math.round(300*g*(1+power/B.WeaponHPDivisor))
	local interval=B.ScheduledInterval(.85/(1+B.RaritySpeed[v[6]]))
	table.insert(legacyAnchors,{Floor=v[1],DPS=v[2]*damage/interval,HP=hp,MinHP=hp,Size=v[2],
		SquadPower=v[2]*math.round(10*damage/interval+hp)})
end
-- From Floor 10 the curve follows the squad a Master is expected to field under today's rules: every hero is
-- summoned at 1★, promotes x1.5 per star, levels 1-10 per star, and its rarity factor is HeroRarityCombat.
-- Each hero is {rarity tier, stars, level within the star}; Weapon is {rarity tier, stars}.
-- Floor 10 needs a promoted Rare, Floor 30 a squad of 3★ Legendaries, and Floor 50 a full squad of 7★ Lv 10
-- Exalted/Mythical heroes (two Mythicals, three Exalteds) with Exalted 5★ weapons.
-- Squad DPS is the sum of the heroes; enemy ATK keys off the geometric mean of their HP, so the squad's
-- weaker heroes still have to be built up.
B.ExpectedSquads=table.freeze({
	{Floor=10,Heroes={{3,2,5},{3,2,1},{3,1,10},{2,1,10}},Weapon={3,1}},
	{Floor=15,Heroes={{4,2,5},{3,2,10},{3,2,5},{3,2,5},{3,1,10}},Weapon={4,1}},
	{Floor=20,Heroes={{4,3,1},{4,2,10},{3,3,1},{3,2,10},{3,2,10}},Weapon={4,2}},
	{Floor=25,Heroes={{5,2,5},{4,3,5},{4,3,1},{4,2,10},{3,3,5}},Weapon={5,1}},
	{Floor=30,Heroes={{5,3,10},{5,3,5},{5,3,5},{4,3,10},{4,4,1}},Weapon={5,2}},
	{Floor=35,Heroes={{6,3,10},{5,4,5},{5,4,5},{5,4,1},{5,3,10}},Weapon={5,3}},
	{Floor=40,Heroes={{6,4,10},{6,4,5},{5,5,5},{5,5,1},{5,4,10}},Weapon={6,2}},
	{Floor=45,Heroes={{7,6,1},{6,6,1},{6,5,10},{6,5,10},{6,5,10}},Weapon={6,4}},
	{Floor=50,Heroes={{7,7,10},{7,7,10},{6,7,10},{6,7,10},{6,7,10}},Weapon={6,5}},
})
B.CurveStartFloor=10 -- the first floor set by ExpectedSquads
-- Economy Step 2 (E1, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md), behind EconomyTuning UnifiedCurve: one anchor list
-- from Floor 1 (the econ model's `proposed` squads, tools/econ-model/inputs.py). Every floor is harder than the one
-- below (no sawtooth, see UnifiedBossStep), and the climb accelerates: Floors 5-35 grow the on-curve squad about 5.8x-6.3x
-- a biome (about x1.43 a floor), then x10.2, x15.2 and x21.5 (x1.59, x1.72, x1.85 a floor), so Floor 50 asks for about
-- 24T squad power: two 7★ Mythicals and three 7★ Legendaries with 7★ Mythical weapons (a maxed free squad is ~57T).
-- Live: Floor 10 is 15.1x Floor 9. It comes with its own role multipliers and tower difficulty, and drops the Floors 1-9
-- legacy scale.
B.UnifiedSquads=table.freeze({
	{Floor=1,Heroes={{3,1,5},{2,1,6}},Weapon={1,1}},
	{Floor=5,Heroes={{4,1,4},{3,1,6},{3,1,2}},Weapon={2,1}},
	{Floor=10,Heroes={{4,1,9},{3,2,1},{3,1,9},{3,1,8}},Weapon={2,4}},
	{Floor=15,Heroes={{4,2,7},{4,2,4},{3,2,9},{3,2,8},{3,2,7}},Weapon={3,3}},
	{Floor=20,Heroes={{4,3,3},{4,2,10},{4,2,9},{3,3,3},{3,3,3}},Weapon={4,3}},
	{Floor=25,Heroes={{5,2,9},{4,3,9},{4,3,7},{4,3,6},{4,3,6}},Weapon={4,5}},
	{Floor=30,Heroes={{5,3,10},{5,3,9},{5,3,7},{4,4,7},{4,4,7}},Weapon={5,4}},
	{Floor=35,Heroes={{6,3,4},{5,4,3},{5,4,2},{5,4,1},{5,4,1}},Weapon={5,6}},
	{Floor=40,Heroes={{6,4,5},{6,4,4},{6,4,4},{5,5,4},{5,5,4}},Weapon={6,6}},
	{Floor=45,Heroes={{7,6,4},{6,6,3},{6,6,2},{6,6,1},{6,6,1}},Weapon={7,4}},
	{Floor=50,Heroes={{7,7,5},{7,7,5},{6,7,10},{6,7,4},{6,7,4}},Weapon={7,7}},
})
-- Squad DPS is the sum of the heroes, HP the geometric mean, MinHP the weakest, SquadPower the sum of hero power
-- (10 x DPS + HP, the units StatFormulas.GetHeroPower uses).
local function buildAnchors(rows: { any }): { any }
	local list={}
	for _,row in rows do
		local w=row.Weapon
		local power=B.RarityPower[w[1]]*B.WeaponStarMultipliers[w[2]]
		local interval=B.ScheduledInterval(.85/(1+B.RaritySpeed[w[1]]))
		local dps,logHP,minHP,squadPower=0,0,math.huge,0
		for _,h in row.Heroes do
			local g=B.HeroRarityCombat(h[1])*B.HeroPromotionMultiplier^(h[2]-1)*B.LevelMultiplier^((h[2]-1)*10+h[3]-1)
			local heroDPS=math.round(40*g*(1+power/B.WeaponPowerDivisor))/interval
			local heroHP=math.round(300*g*(1+power/B.WeaponHPDivisor))
			dps+=heroDPS
			logHP+=math.log(heroHP)
			minHP=math.min(minHP,heroHP)
			squadPower+=math.round(10*heroDPS+heroHP)
		end
		table.insert(list,{Floor=row.Floor,DPS=dps,HP=math.exp(logHP/#row.Heroes),MinHP=minHP,Size=#row.Heroes,SquadPower=squadPower})
	end
	return list
end
local anchors=buildAnchors(B.ExpectedSquads)
local unifiedAnchors=buildAnchors(B.UnifiedSquads)
-- True while the unified curve is on (EconomyTuning UnifiedCurve, a global key the server mirrors for the client).
function B.UnifiedCurveOn(): boolean
	return EconomyTuning.Read("UnifiedCurve") == true
end
-- Sawtooth inside each 5-floor biome: floor 1 is a breather after the previous boss, floor 4 and the boss floor are walls.
B.BiomeStep=table.freeze({.85,.95,1.05,1.15,1.3})
-- The unified curve has no sawtooth, so every floor is harder than the one below. Only the Biome Boss keeps the boss
-- floor's x1.3, so it stays as tough against its floor as before.
B.UnifiedBossStep=1.3
-- Enemy HP = squad DPS x first number (seconds one enemy survives a full squad); ATK = one hero's HP x second number.
B.RoleMultipliers=table.freeze({REGULAR=table.freeze({2,.085}),ELITE=table.freeze({8,.135}),ALPHA=table.freeze({15,.155}),BOSS=table.freeze({25,.165})})
B.UnifiedRoleMultipliers=table.freeze({REGULAR=table.freeze({2,.075}),ELITE=table.freeze({7.5,.12}),ALPHA=table.freeze({14,.14}),BOSS=table.freeze({22,.155})})
function B.ActiveRoleMultipliers(): any
	return if B.UnifiedCurveOn() then B.UnifiedRoleMultipliers else B.RoleMultipliers
end
-- `live` forces today's curve whatever the key says (Raids read it: their bosses follow player power, not the curve).
local function anchorsFor(floor: number, live: boolean?): { any }
	if not live and B.UnifiedCurveOn() then return unifiedAnchors end
	return if floor<B.CurveStartFloor then legacyAnchors else anchors
end
function B.ExpectedSquadSize(floor: number): number
	local list=anchorsFor(floor)
	local a=list[1]
	for _,v in list do if v.Floor<=floor then a=v end end
	return a.Size
end
-- The on-curve squad at `floor`, interpolated between anchor rows: DPS (sum), HP (geometric mean), MinHP (weakest hero),
-- SquadPower (sum of hero power) and Size (heroes in the squad).
function B.AnchorAt(floor: number, live: boolean?): {DPS: number, HP: number, MinHP: number, SquadPower: number, Size: number}
	local list=anchorsFor(floor,live)
	local a,b=list[1],list[#list]
	for _,v in list do if v.Floor<=floor then a=v end;if v.Floor>=floor then b=v;break end end
	local t=a.Floor==b.Floor and 0 or (floor-a.Floor)/(b.Floor-a.Floor)
	return {DPS=a.DPS*(b.DPS/a.DPS)^t,HP=a.HP*(b.HP/a.HP)^t,MinHP=a.MinHP*(b.MinHP/a.MinHP)^t,
		SquadPower=a.SquadPower*(b.SquadPower/a.SquadPower)^t,Size=a.Size}
end
-- The anchor rows of the active curve (read-only), for checks and the Attunement reference.
function B.ActiveAnchors(): { any }
	return if B.UnifiedCurveOn() then unifiedAnchors else anchors
end
function B.GetFloorStats(floor: number, role: string, live: boolean?): any?
	if not B.Integer(floor,1,50) then return nil end
	local multipliers=(if live then B.RoleMultipliers else B.ActiveRoleMultipliers())[role]
	if not multipliers then return nil end
	local anchor=B.AnchorAt(floor,live)
	local step: number
	if not live and B.UnifiedCurveOn() then
		step=if role=="BOSS" then B.UnifiedBossStep else 1
	else
		step=B.BiomeStep[(floor-1)%5+1]
	end
	return {MaxHP=math.round(anchor.DPS*multipliers[1]*step),ATK=math.round(anchor.HP*multipliers[2]*step)}
end
-- Step 7 (C3b, C3c) boss curve, docs/balance/COMBAT_IMPLEMENTATION_PLAN.md: a Biome Boss's fixed stats from the
-- on-curve squad, as in the fight simulator (tools/econ-model/combat.py `boss_ttk_seconds`, `boss_basic_hits`).
--   MaxHP = squad DPS x BossCurveUptime x fightSeconds (how long the on-curve squad takes with no dodging)
--   ATK   = squad geometric-mean hero HP x basicShare  (0.125: a basic is 1/8 of a typical hero's HP)
-- Either part at 0 keeps today's value (`live`). CombatTuning BossFightSeconds and BossBasicShare.
-- Guard: ATK is capped so a full v4 Signature 2 (x BossSignature2Mult, BossCurveRules) deals at most BossSignatureCap of
-- the weakest on-curve hero's HP. The simulator's squads (economy v3) keep it under 91% from the geometric mean alone;
-- today's ExpectedSquads spread wider (geometric mean up to 3.9x the weakest on Floor 10), so the cap does the work there.
B.BossCurveUptime=.75
B.BossSignature2Mult=3.9
B.BossSignatureCap=.91
function B.BossCurveStats(floor: number, live: {MaxHP: number, ATK: number}, fightSeconds: number?, basicShare: number?): {MaxHP: number, ATK: number}
	local anchor=B.AnchorAt(floor)
	local hp,atk=live.MaxHP,live.ATK
	if fightSeconds and fightSeconds>0 then hp=math.max(1,math.round(anchor.DPS*B.BossCurveUptime*fightSeconds)) end
	if basicShare and basicShare>0 then
		local cap=math.floor(anchor.MinHP*B.BossSignatureCap/B.BossSignature2Mult)
		atk=math.max(1,math.min(math.round(anchor.HP*basicShare),cap))
	end
	return {MaxHP=hp,ATK=atk}
end

-- Floors 1-9 scale tower fights below the legacy reference: Floor 1 fits the starter pair, Floors 5-9 a
-- developing squad. The Floor 10 entry only shapes the interpolation for floors 6-9.
-- Raised x1.5 HP and x1.25 ATK (on top of TowerDifficulty) back when a new Master's first ten-pull guaranteed a
-- Superior. That guarantee has since been removed (OnboardingService.ShowcaseFirstPull is always false); the raised
-- values were kept, so the first biome is still sized to a Superior-led pair.
local towerCombatScale = {
	{ Floor = 1, HP = 0.225, ATK = 0.12 },
	{ Floor = 2, HP = 0.24, ATK = 0.18 },
	{ Floor = 3, HP = 0.27, ATK = 0.28 },
	{ Floor = 4, HP = 0.30, ATK = 0.36 },
	{ Floor = 5, HP = 0.32, ATK = 0.45 },
	{ Floor = 10, HP = 0.13, ATK = 0.32 },
}
function B.EarlyReliefAt(floor: number): (number, number)
	if floor >= B.CurveStartFloor or B.UnifiedCurveOn() then
		return 1, 1
	end
	for i = 2, #towerCombatScale do
		local upper = towerCombatScale[i]
		if floor <= upper.Floor then
			local lower = towerCombatScale[i - 1]
			local t = (floor - lower.Floor) / (upper.Floor - lower.Floor)
			return lower.HP * (upper.HP / lower.HP) ^ t, lower.ATK * (upper.ATK / lower.ATK) ^ t
		end
	end
	return 1, 1
end
-- Every tower floor (1-50) multiplies the curve by this, so enemies outpace the anchor squads a little:
-- the guaranteed first-pull Superior and promoted squads were clearing floors faster than intended.
-- The ATK bump tapers off from AtkTaperFrom to nothing at Floor 50, whose boss is already tuned to the
-- full 7-star squad's survival (4 hits). Raids read GetFloorStats directly and are not affected.
B.TowerDifficulty = table.freeze({ HP = 1.35, ATK = 1.2, AtkTaperFrom = 40 })
B.UnifiedTowerDifficulty = table.freeze({ HP = 1.15, ATK = 1.10, AtkTaperFrom = 35 })
function B.TowerDifficultyAt(floor: number): (number, number)
	local d = if B.UnifiedCurveOn() then B.UnifiedTowerDifficulty else B.TowerDifficulty
	local share = math.clamp((50 - floor) / (50 - d.AtkTaperFrom), 0, 1)
	return d.HP, 1 + (d.ATK - 1) * share
end

function B.GetTowerFloorStats(floor: number, role: string): any?
	local stats = B.GetFloorStats(floor, role)
	if not stats then return nil end
	local hpScale, atkScale = B.TowerDifficultyAt(floor)
	local earlyHP, earlyATK = B.EarlyReliefAt(floor)
	hpScale *= earlyHP
	atkScale *= earlyATK
	stats.MaxHP = math.round(stats.MaxHP * hpScale)
	stats.ATK = math.max(1, math.round(stats.ATK * atkScale))
	return stats
end
return table.freeze(B)
