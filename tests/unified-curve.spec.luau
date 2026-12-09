-- tests/unified-curve.spec.luau
-- Economy Step 2 (E1, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §5): with EconomyTuning UnifiedCurve on, one anchor
-- curve runs from Floor 1 with its own role multipliers and tower difficulty, RecommendedPower is the on-curve squad's
-- power, and the numbers match the econ model's `proposed` preset. Every floor is harder than the one below (no
-- sawtooth) and the climb accelerates from Floor 35 to ~24T on Floor 50. Off (the default), every stat is today's.
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local B=require(nodes["ReplicatedStorage.Shared.Config.StatBalance"])
local Floors=require(nodes["ReplicatedStorage.Shared.Config.TowerFloorConfig"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
	Tuning.Override("UnifiedCurve",nil)
end
local function apex(floor) return if floor%5==0 then "BOSS" else "ALPHA" end

test("Off: today's curve, Floors 1-9 relief and RecommendedPower",function()
	assert(not B.UnifiedCurveOn())
	assert(B.GetFloorStats(50,"BOSS").MaxHP==12908996447831,"forge spec's live Floor 50 boss")
	assert(Floors.RecommendedPower(10)==730000,"econ model live F10")
	assert(B.ExpectedSquadSize(1)==2 and B.ExpectedSquadSize(10)==4)
	local reg9,reg10=B.GetTowerFloorStats(9,"REGULAR").MaxHP,B.GetTowerFloorStats(10,"REGULAR").MaxHP
	assert(reg9==10628 and reg10==160495,"the live Floor 10 cliff (15.1x)")
end)

test("On: tower stats and RecommendedPower match the econ model's proposed preset",function()
	Tuning.Override("UnifiedCurve",true)
	assert(B.UnifiedCurveOn())
	-- {floor, Regular HP, Regular ATK, apex HP, apex ATK, RecommendedPower} from tools/econ-model (difficulty.py).
	for _,row in {
		{1,4334,428,30339,799,32000},{4,15670,1161,109687,2165,110000},{5,24050,1617,343906,4346,170000},
		{9,98047,5269,686323,9835,680000},{10,139320,7079,1992270,19018,970000},{23,14771000,618974,103396999,1155418,100000000},
		{40,10986939345,455043006,157113232634,1222548877,76000000000},{45,167119278356,4588066209,2389805680497,12326604549,1100000000000},
		{50,3594404054765,98729040292,51399977983145,265252021585,24000000000000},
	} do
		local f=row[1]
		local reg,top=B.GetTowerFloorStats(f,"REGULAR"),B.GetTowerFloorStats(f,apex(f))
		assert(reg.MaxHP==row[2] and reg.ATK==row[3],string.format("F%d Regular %d/%d",f,reg.MaxHP,reg.ATK))
		assert(top.MaxHP==row[4] and top.ATK==row[5],string.format("F%d apex %d/%d",f,top.MaxHP,top.ATK))
		assert(Floors.RecommendedPower(f)==row[6],string.format("F%d RecommendedPower %d",f,Floors.RecommendedPower(f)))
	end
end)

test("On: every floor is harder than the one below, and the climb accelerates from Floor 35",function()
	Tuning.Override("UnifiedCurve",true)
	local steps,prev={},nil
	for f=1,50 do
		local hp=B.GetTowerFloorStats(f,"REGULAR").MaxHP
		if prev then
			steps[f]=hp/prev
			assert(steps[f]>1.3,string.format("F%d is only %.2fx F%d (no sawtooth breather)",f,steps[f],f-1))
			assert(steps[f]<1.9,string.format("F%d steps up %.2fx",f,steps[f]))
		end
		prev=hp
	end
	for f=6,35 do assert(steps[f]<1.5,string.format("F%d steps up %.2fx before the acceleration",f,steps[f])) end
	-- Biomes 8-10 each step up more per floor than the biome before.
	assert(steps[36]>steps[35]+.1 and steps[41]>steps[40]+.1 and steps[46]>steps[45]+.1,"the top biomes accelerate")
	for f=5,30,5 do
		local jump=B.AnchorAt(f+5).DPS/B.AnchorAt(f).DPS
		assert(jump>=5 and jump<=6.5,string.format("F%d->F%d %.2fx",f,f+5,jump))
	end
	local j8,j9,j10=B.AnchorAt(40).DPS/B.AnchorAt(35).DPS,B.AnchorAt(45).DPS/B.AnchorAt(40).DPS,B.AnchorAt(50).DPS/B.AnchorAt(45).DPS
	assert(j8>9.5 and j8<11 and j9>14 and j9<16.5 and j10>20 and j10<23,string.format("top biomes %.1fx %.1fx %.1fx",j8,j9,j10))
	assert(B.ExpectedSquadSize(1)==2 and B.ExpectedSquadSize(5)==3 and B.ExpectedSquadSize(10)==4 and B.ExpectedSquadSize(15)==5)
end)

test("On: only the Biome Boss keeps the boss floor's x1.3; raids keep today's sawtooth",function()
	Tuning.Override("UnifiedCurve",true)
	local a=B.AnchorAt(20)
	local boss,alpha=B.GetFloorStats(20,"BOSS"),B.GetFloorStats(19,"ALPHA")
	assert(boss.MaxHP==math.round(a.DPS*B.UnifiedRoleMultipliers.BOSS[1]*B.UnifiedBossStep),"boss HP")
	assert(alpha.MaxHP==math.round(B.AnchorAt(19).DPS*B.UnifiedRoleMultipliers.ALPHA[1]),"Alpha HP has no step")
	local raid=B.GetFloorStats(16,"REGULAR",true)
	assert(raid.MaxHP==math.round(B.AnchorAt(16,true).DPS*B.RoleMultipliers.REGULAR[1]*B.BiomeStep[1]))
end)

test("On: raids keep the live curve; the switch is the only difference",function()
	local live=B.GetFloorStats(30,"BOSS")
	Tuning.Override("UnifiedCurve",true)
	local raid=B.GetFloorStats(30,"BOSS",true)
	assert(raid.MaxHP==live.MaxHP and raid.ATK==live.ATK,"raids follow player power, not the curve")
	assert(B.GetFloorStats(30,"BOSS").MaxHP~=live.MaxHP)
	Tuning.Override("UnifiedCurve",false)
	assert(B.GetFloorStats(30,"BOSS").MaxHP==live.MaxHP,"turning it off restores today's stats")
end)

assert(failed==0,failed.." unified curve test(s) failed")
print(passed.." unified curve tests passed")
