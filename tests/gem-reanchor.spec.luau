-- tests/gem-reanchor.spec.luau
-- Economy Step 9 (E3, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §12): with EconomyTuning GemReanchor on, kill Gems are
-- 0.15/1/5/30 with 2% floor scaling (paid by rolling the fraction), relics pay the model's `proposed_relics`, pedestal
-- prices follow the re-anchored Urn Gold, first clears pay 25 + 5 x floor and 500 per Biome Boss tier, and finishing
-- the daily quests pays 120 Gems. Values match the econ model's proposed preset. Off, today's numbers.
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local Floors=require(nodes["ReplicatedStorage.Shared.Config.TowerFloorConfig"])
local Relics=require(nodes["ReplicatedStorage.Shared.Config.RelicConfig"])
local Catalog=require(nodes["ReplicatedStorage.Shared.Config.ArtifactCatalog"])
local PassConfig=require(nodes["ReplicatedStorage.Shared.Config.BattlePassConfig"])
local PassRules=require(nodes["ReplicatedStorage.Shared.Util.BattlePassRules"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
	Tuning.Override("GemReanchor",nil)
end
local function near(a,b) return math.abs(a-b)<1e-9 end
local function seedOf(tier,enhanced)
	for id,seed in Catalog.Seeds do
		if seed.RarityTier==tier and seed.IsHighStat==enhanced and seed.Variant~="Gildforged" then return seed end
	end
	error("no seed for tier "..tier)
end

test("Off: today's kill Gems, relic payouts, pedestal prices and first-clear Gems",function()
	assert(Tuning.Default("GemReanchor")==false)
	local r=Floors.GetKillRewards(10,"REGULAR")
	assert(r.Gems==1 and not r.GemsFractional)
	assert(Floors.GetKillRewards(50,"BOSS").Gems==math.round(50*1.98))
	local urn=Relics.Items[Relics.Biomes[2].DropTable[2]]
	assert(Relics.PayoutOf(urn).Gold==1950 and Relics.PayoutOf(urn).Gems==152)
	assert(Catalog.GetPedestalCost(seedOf(2,false))==2630 and Catalog.GetPedestalCost(seedOf(7,true))==2280000)
	assert(Floors.FirstClearGems(10)==30 and Floors.BiomeBossFirstClearGems(2)==600)
end)

test("On: kill Gems are the model's expected values",function()
	Tuning.Override("GemReanchor",true)
	local r=Floors.GetKillRewards(1,"REGULAR")
	assert(r.GemsFractional and near(r.Gems,0.15))
	assert(near(Floors.GetKillRewards(11,"ELITE").Gems,1.2) and near(Floors.GetKillRewards(50,"BOSS").Gems,30*1.98))
	assert(near(Floors.GetKillRewards(26,"ALPHA").Gems,5*1.5))
end)

test("RoundGems pays the fraction by chance",function()
	assert(Floors.RoundGems(0.15,0.10)==1 and Floors.RoundGems(0.15,0.20)==0)
	assert(Floors.RoundGems(7.5,0.49)==8 and Floors.RoundGems(7.5,0.5)==7)
	assert(Floors.RoundGems(0/0,0)==0 and Floors.RoundGems(-1,0)==0)
	local total=0
	for i=0,999 do total+=Floors.RoundGems(0.15,(i+0.5)/1000) end
	assert(total==150,"the average is exact: "..total)
end)

test("On: relics pay the re-anchored table; base tiers are unchanged",function()
	Tuning.Override("GemReanchor",true)
	local urn=Relics.Items[Relics.Biomes[2].DropTable[2]]
	assert(Relics.PayoutOf(urn).Gold==1350 and Relics.PayoutOf(urn).Gems==22 and Relics.PayoutOf(urn).PromotionStones==0)
	local heart=Relics.Items[Relics.Biomes[10].DropTable[4]]
	assert(Relics.PayoutOf(heart).Gold==300000 and Relics.PayoutOf(heart).Gems==880 and Relics.PayoutOf(heart).PromotionStones==4)
	local base=Relics.MANA_GEODE
	assert(Relics.PayoutOf(base)==base.Payout)
end)

test("On: pedestal prices follow the re-anchored Urn (model StandardGold / EnhancedGold)",function()
	Tuning.Override("GemReanchor",true)
	local std={625,1820,4590,10500,44700,171000,559000}
	local enh={813,2370,5970,13700,58100,222000,727000}
	for tier=1,7 do
		assert(Catalog.GetPedestalCost(seedOf(tier,false))==std[tier],"Standard tier "..tier)
		assert(Catalog.GetPedestalCost(seedOf(tier,true))==enh[tier],"Enhanced tier "..tier)
	end
	local s,e=Catalog.PedestalCostTables()
	assert(s[7]==559000 and e[7]==727000)
end)

test("On: first clears and the daily quests carry the Gems",function()
	Tuning.Override("GemReanchor",true)
	assert(Floors.FirstClearGems(10)==75 and Floors.FirstClearGems(50)==275)
	assert(Floors.BiomeBossFirstClearGems(2)==1000 and Floors.BiomeBossFirstClearGems(10)==5000)
	assert(PassConfig.DailyQuestCompletionGems==120)
end)

test("AllDailyClaimed needs every daily quest claimed",function()
	local now=1800000000
	local state=PassRules.EnsureState({},now)
	assert(not PassRules.AllDailyClaimed(state))
	for _,quest in PassConfig.DailyQuests do PassRules.QuestRecord(state,quest.Metric,quest.Goal) end
	for i,quest in PassConfig.DailyQuests do
		assert(not PassRules.AllDailyClaimed(state),"not before the last claim")
		assert(PassRules.QuestClaim(state,quest.Id))
	end
	assert(PassRules.AllDailyClaimed(state))
end)

assert(failed==0,failed.." Gem re-anchor test(s) failed")
print(passed.." Gem re-anchor tests passed")
