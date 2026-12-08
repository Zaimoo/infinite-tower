-- tests/unified-curve.spec.luau
-- Economy Step 2 (E1, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §5): with EconomyTuning UnifiedCurve on, one anchor
-- curve runs from Floor 1 with its own role multipliers and tower difficulty, RecommendedPower is the on-curve squad's
-- power, and the numbers match the econ model's `proposed` preset. Off (the default), every stat is today's.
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
		{1,3685,364,25789,679,32000},{4,18021,1334,126140,2490,110000},{5,31264,2103,343906,4346,170000},
		{9,112753,6060,789271,11311,680000},{10,181116,9203,1992270,19018,970000},{23,15509550,649923,108566849,1213189,100000000},
		{50,289967590645,8841769429,3189643497103,18272990153,1600000000000},
	} do
		local f=row[1]
		local reg,top=B.GetTowerFloorStats(f,"REGULAR"),B.GetTowerFloorStats(f,apex(f))
		assert(reg.MaxHP==row[2] and reg.ATK==row[3],string.format("F%d Regular %d/%d",f,reg.MaxHP,reg.ATK))
		assert(top.MaxHP==row[4] and top.ATK==row[5],string.format("F%d apex %d/%d",f,top.MaxHP,top.ATK))
		assert(Floors.RecommendedPower(f)==row[6],string.format("F%d RecommendedPower %d",f,Floors.RecommendedPower(f)))
	end
end)

test("On: no floor steps up 1.75x or more, and every biome grows the squad 5x-6.5x",function()
	Tuning.Override("UnifiedCurve",true)
	local worst,prev=0,nil
	for f=1,50 do
		local hp=B.GetTowerFloorStats(f,"REGULAR").MaxHP
		if prev then worst=math.max(worst,hp/prev) end
		prev=hp
	end
	assert(worst<1.75,string.format("worst step %.2fx",worst))
	for f=5,45,5 do
		local jump=B.AnchorAt(f+5).DPS/B.AnchorAt(f).DPS
		assert(jump>=5 and jump<=6.5,string.format("F%d->F%d %.2fx",f,f+5,jump))
	end
	assert(B.ExpectedSquadSize(1)==2 and B.ExpectedSquadSize(5)==3 and B.ExpectedSquadSize(10)==4 and B.ExpectedSquadSize(15)==5)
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
