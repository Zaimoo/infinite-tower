-- tests/attunement-reference.spec.luau
-- Economy Step 3 (E1, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §6): with EconomyTuning AttunementPerHero on, the Rift
-- Attunement cap is 1.25x the on-curve hero two floors ahead (extrapolated past Floor 50) instead of a whole floor's mob
-- power over the squad size. Values come from the econ model (difficulty.py build_attunement_caps). Off, today's caps.
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local F=require(nodes["ReplicatedStorage.Shared.Util.StatFormulas"])
local Floors=require(nodes["ReplicatedStorage.Shared.Config.TowerFloorConfig"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
	Tuning.Override("AttunementPerHero",nil);Tuning.Override("UnifiedCurve",nil)
end
local function near(a,b) return math.abs(a-b)<=math.max(1,math.abs(b))*1e-9 end
local function caps(expected)
	for floor,value in expected do
		local cap=F.GetAttunementCap(floor)
		assert(near(cap,value),string.format("F%d cap %.0f, model %.0f",floor,cap,value))
	end
end

test("Off: today's caps (a floor's mob power / squad size, clamped at Floor 50)",function()
	caps({[1]=43750,[9]=1250000,[10]=1250000,[30]=400000000,[49]=6250000000000,[50]=6250000000000})
end)

test("Per-hero reference on today's curve",function()
	Tuning.Override("AttunementPerHero",true)
	assert(Floors.AttunementReferencePower(3)==12000 and Floors.AttunementReferencePower(12)==390000)
	assert(Floors.AttunementReferencePower(52)==3900000000000,"extrapolated past Floor 50")
	caps({[1]=15000,[9]=337500,[10]=487500,[30]=200000000,[49]=2750000000000,[50]=4875000000000})
end)

test("Per-hero reference on the unified curve (the v3 proposal)",function()
	Tuning.Override("AttunementPerHero",true);Tuning.Override("UnifiedCurve",true)
	assert(Floors.AttunementReferencePower(3)==36000 and Floors.AttunementReferencePower(12)==490000)
	assert(Floors.AttunementReferencePower(52)==16000000000000)
	caps({[1]=45000,[9]=437500,[10]=612500,[30]=650000000,[49]=11000000000000,[50]=20000000000000})
end)

test("The cap never falls as a Master climbs, and switching back restores today's",function()
	Tuning.Override("AttunementPerHero",true);Tuning.Override("UnifiedCurve",true)
	local prev=0
	for floor=1,50 do local cap=F.GetAttunementCap(floor);assert(cap>=prev,"F"..floor);prev=cap end
	Tuning.Override("AttunementPerHero",nil);Tuning.Override("UnifiedCurve",nil)
	assert(near(F.GetAttunementCap(10),1250000))
end)

assert(failed==0,failed.." Attunement reference test(s) failed")
print(passed.." Attunement reference tests passed")
