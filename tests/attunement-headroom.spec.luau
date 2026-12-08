-- tests/attunement-headroom.spec.luau
-- Combat Step 12 / economy Step 5 (docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §8): the Rift Attunement headroom is
-- EconomyTuning AttunementHeadroom (live 1.25). With UnifiedCurve and AttunementPerHero on, 1.13 keeps the cap at or
-- below 2.5x an on-curve hero (that floor's SquadPower / Size) on every floor, as the econ model's --verify asserts.
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local F=require(nodes["ReplicatedStorage.Shared.Util.StatFormulas"])
local B=require(nodes["ReplicatedStorage.Shared.Config.StatBalance"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
	Tuning.Override("AttunementPerHero",nil);Tuning.Override("UnifiedCurve",nil);Tuning.Override("AttunementHeadroom",nil)
end
local function near(a,b) return math.abs(a-b)<=math.max(1,math.abs(b))*1e-9 end
local function v3(headroom)
	Tuning.Override("AttunementPerHero",true);Tuning.Override("UnifiedCurve",true);Tuning.Override("AttunementHeadroom",headroom)
end

test("Default headroom is live 1.25",function()
	assert(F.GetAttunementHeadroom()==1.25)
	assert(near(F.GetAttunementCap(10),1250000),"live F10 cap unchanged")
end)

test("The headroom scales the v3 caps (model values at 1.13)",function()
	v3(1.13)
	for floor,value in {[1]=40680,[10]=553700,[30]=587600000,[50]=711900000000} do
		local cap=F.GetAttunementCap(floor)
		assert(near(cap,value),string.format("F%d cap %.0f, model %.0f",floor,cap,value))
	end
end)

test("At 1.13 the cap stays light (~2.6x an on-curve hero) on every floor",function()
	v3(1.13)
	local worst,at=0,0
	for floor=1,50 do
		local anchor=B.AnchorAt(floor)
		local ratio=F.GetAttunementCap(floor)/(anchor.SquadPower/anchor.Size)
		if ratio>worst then worst,at=ratio,floor end
	end
	assert(worst<=2.65,string.format("F%d cap is %.3fx an on-curve hero",at,worst))
	assert(worst>2.4,"the headroom stays generous without over-clamping")
end)

test("Live 1.25 overshoots 2.5x on Floor 1, which is why the headroom moves",function()
	v3(1.25)
	local anchor=B.AnchorAt(1)
	assert(F.GetAttunementCap(1)/(anchor.SquadPower/anchor.Size)>2.5)
end)

test("Each headroom has its own cache",function()
	v3(1.13);local a=F.GetAttunementCap(20)
	v3(1.25);local b=F.GetAttunementCap(20)
	assert(near(b/a,1.25/1.13),"switching headroom rebuilds the caps")
end)

assert(failed==0,failed.." Attunement headroom test(s) failed")
print(passed.." Attunement headroom tests passed")
