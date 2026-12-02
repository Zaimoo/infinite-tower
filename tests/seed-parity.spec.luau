-- tests/seed-parity.spec.luau
-- Economy Step 4 (E1, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §7): Call of the Rift seeds are no longer
-- 0.41x-0.57x Han's damage. Values from the econ model's `proposed` seeds (tools/econ-model/inputs.py).
local HeroCatalog=require(nodes["ReplicatedStorage.Shared.Config.HeroCatalog"])
local B=require(nodes["ReplicatedStorage.Shared.Config.StatBalance"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function dps(id) local s=HeroCatalog.Seeds[id];return s.BaseATK_1Star/B.ScheduledInterval(s.AttackInterval) end

test("The four raised seeds match the model",function()
	for id,v in {hero_aaron={36,450,1.00},hero_catio={38,300,0.95},hero_ignis={40,450,1.00},hero_diran={44,300,0.90}} do
		local s=HeroCatalog.Seeds[id]
		assert(s.BaseATK_1Star==v[1] and s.BaseHP_1Star==v[2] and math.abs(s.AttackInterval-v[3])<1e-9,id)
	end
end)

test("No permanent-banner seed deals under 0.75x Han's 1★ damage",function()
	local han=dps("hero_han")
	for _,id in {"hero_aaron","hero_catio","hero_ignis","hero_diran"} do
		assert(dps(id)/han>=0.75,string.format("%s %.2fx Han",id,dps(id)/han))
	end
end)

assert(failed==0,failed.." seed parity test(s) failed")
print(passed.." seed parity tests passed")
