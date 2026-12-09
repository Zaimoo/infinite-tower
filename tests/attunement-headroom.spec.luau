-- tests/attunement-headroom.spec.luau
-- Combat Step 12 / economy Step 5 (docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §8): the Rift Attunement headroom is
-- EconomyTuning AttunementHeadroom (live 1.25). With UnifiedCurve and AttunementPerHero on, 1.13 keeps the cap about 2.6x
-- an on-curve hero (that floor's SquadPower / Size) through Floor 35; on the accelerating top biomes two floors ahead is a
-- bigger multiple, so it reaches ~3.9x by Floor 50.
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
	for floor,value in {[1]=40680,[10]=553700,[30]=587600000,[50]=18080000000000} do
		local cap=F.GetAttunementCap(floor)
		assert(near(cap,value),string.format("F%d cap %.0f, model %.0f",floor,cap,value))
	end
end)

test("At 1.13 the cap is 1.13x an on-curve hero two floors ahead: ~2.6x through Floor 35, under 4x on the steep top",function()
	v3(1.13)
	local worst,at,early=0,0,0
	for floor=1,50 do
		local anchor=B.AnchorAt(floor)
		local ratio=F.GetAttunementCap(floor)/(anchor.SquadPower/anchor.Size)
		if ratio>worst then worst,at=ratio,floor end
		if floor<=33 then early=math.max(early,ratio) end
	end
	assert(early<=2.65 and early>2.4,string.format("Floors 1-33: %.3fx an on-curve hero",early))
	-- The accelerating top floors make two floors ahead a bigger multiple (x1.85 a floor on Biome 10): still two floors.
	assert(worst<=3.95,string.format("F%d cap is %.3fx an on-curve hero",at,worst))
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
