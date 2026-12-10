-- tests/gem-reanchor.spec.luau
-- Economy Step 9 (E3, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §12): with EconomyTuning GemReanchor on, kill Gems stay
-- at today's rates (a sent squad earns them too), relics pay the model's `proposed_relics`, pedestal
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
	assert(r.BaseGems==1 and r.Gems==4) -- round(1.18 x 3)
	assert(Floors.GetKillRewards(50,"BOSS").Gems==math.round(50*1.98*3))
	local urn=Relics.Items[Relics.Biomes[2].DropTable[2]]
	assert(Relics.PayoutOf(urn).Gold==1950 and Relics.PayoutOf(urn).Gems==152)
	assert(Catalog.GetPedestalCost(seedOf(2,false))==5260 and Catalog.GetPedestalCost(seedOf(7,true))==900000)
	assert(Floors.FirstClearGems(10)==30 and Floors.BiomeBossFirstClearGems(2)==600)
end)

test("On: kill Gems stay at today's rates, so a sent squad earns the same",function()
	local off={}
	for _,f in {1,10,26,50} do for _,role in {"REGULAR","ELITE","ALPHA","BOSS"} do off[f..role]=Floors.GetKillRewards(f,role).Gems end end
	Tuning.Override("GemReanchor",true)
	for _,f in {1,10,26,50} do for _,role in {"REGULAR","ELITE","ALPHA","BOSS"} do
		assert(Floors.GetKillRewards(f,role).Gems==off[f..role],"kill Gems changed at F"..f.." "..role)
	end end
	assert(Floors.GetKillRewards(1,"REGULAR").Gems==3 and Floors.GetKillRewards(50,"BOSS").Gems==297)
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
	-- The re-anchored Urn Gold, times the patrol Gold ratio on the re-anchored table (FrontierIncome.PatrolGoldRatio).
	local std={1740,3910,8000,14700,38900,111000,272000}
	local enh={2260,5080,10400,19100,50600,144000,354000}
	for tier=1,7 do
		assert(Catalog.GetPedestalCost(seedOf(tier,false))==std[tier],"Standard tier "..tier)
		assert(Catalog.GetPedestalCost(seedOf(tier,true))==enh[tier],"Enhanced tier "..tier)
	end
	local s,e=Catalog.PedestalCostTables()
	assert(s[7]==272000 and e[7]==354000)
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
