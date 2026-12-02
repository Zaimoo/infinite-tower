-- tests/combat-xp-curve.spec.luau
-- Economy Step 7 (E4, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §10): combat XP per kill. Live amounts with Alphas
-- fixed to the Elite amount; with CombatXpCurve on, 7/20/35/65 x growth^(floor - 1) and 5x on a boss's first clear,
-- matching the econ model's proposed preset (inputs.py combat_xp, combat_xp_floor_growth, boss_first_clear_xp_mult).
local Rules=require(nodes["ServerScriptService.Combat.CombatXpRules"])
local Pit=require(nodes["ReplicatedStorage.Shared.Config.PitBalanceConfig"])
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local live=Pit.CombatXP
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local OFF={Curve=false,Growth=1.033}
local ON={Curve=true,Growth=Tuning.Default("CombatXpFloorGrowth")}

test("Keys default to live behaviour",function()
	assert(Tuning.Default("CombatXpCurve")==false and Tuning.Default("CombatXpFloorGrowth")==1.033)
	assert(Tuning.Keys.CombatXpCurve.Scope=="Player")
end)

test("Live amounts, with the Alpha bug fixed",function()
	local function amount(role) local a,cap=Rules.Amount(live,role,30,OFF,true);assert(cap==live.MaxGrant);return a end
	assert(amount("REGULAR")==25 and amount("ELITE")==65 and amount("BOSS")==150)
	assert(amount("ALPHA")==65,"Alphas grant the Elite amount, not the Regular one")
	assert(amount(nil)==25,"a mob without a role is a Regular")
end)

test("Curve: base amounts on Floor 1 and growth with depth",function()
	assert(Rules.Amount(live,"REGULAR",1,ON,false)==7 and Rules.Amount(live,"ELITE",1,ON,false)==20)
	assert(Rules.Amount(live,"ALPHA",1,ON,false)==35 and Rules.Amount(live,"BOSS",1,ON,false)==65)
	local a,cap=Rules.Amount(live,"REGULAR",50,ON,false)
	assert(a==math.round(7*1.033^49) and cap==a,"F50 Regular "..a)
	assert(Rules.Amount(live,"BOSS",50,ON,false)==math.round(65*1.033^49))
	assert(Rules.Amount(live,"REGULAR",nil,ON,false)==7,"no floor reads as Floor 1")
end)

test("Curve: 5x on a boss's first clear only",function()
	local first,cap=Rules.Amount(live,"BOSS",10,ON,true)
	assert(first==math.round(65*1.033^9*5) and cap==first,"first clear "..first)
	assert(Rules.Amount(live,"BOSS",10,ON,false)==math.round(65*1.033^9),"repeat clear")
	assert(Rules.Amount(live,"ELITE",10,ON,true)==math.round(20*1.033^9),"only bosses get the bonus")
	assert(first>live.MaxGrant,"the cap follows the amount, not the live 150")
end)

assert(failed==0,failed.." combat XP curve test(s) failed")
print(passed.." combat XP curve tests passed")
