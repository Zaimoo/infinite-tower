-- tests/combat-resets.spec.luau
-- CombatResets (COMBAT_IMPLEMENTATION_PLAN.md Step 2, C6): a boss or Alpha left with nobody to fight heals and
-- resets after 5 s, and sanctuary healing waits after a hit and never runs during a boss fight.
local R=require(nodes["ServerScriptService.Combat.CombatResets"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function boss() return {CurrentHP=400,MaxHP=1000,Phase=2,Cooldowns={sig2=50}} end

test("A boss with nobody to fight heals and resets after the grace",function()
	local m=boss()
	assert(R.StepBoss(m,100,false,true)=="WAITING")
	assert(R.StepBoss(m,104.9,false,true)=="WAITING" and m.CurrentHP==400,"not before 5 s")
	assert(R.StepBoss(m,105,false,true)=="RESET","heals at 5 s")
	assert(m.CurrentHP==1000 and m.Phase==1 and next(m.Cooldowns)==nil)
	assert(R.StepBoss(m,106,false,true)=="IDLE","only once")
end)

test("Finding a hero again restarts the grace",function()
	local m=boss()
	R.StepBoss(m,0,false,true)
	assert(R.StepBoss(m,3,true,true)=="ENGAGED" and m.OutOfCombatSince==nil)
	assert(R.StepBoss(m,4,false,true)=="WAITING")
	assert(R.StepBoss(m,8.5,false,true)=="WAITING" and m.CurrentHP==400,"a short dodge out of reach does not reset")
	assert(R.StepBoss(m,9,false,true)=="RESET")
end)

test("BossResetHeal off keeps the live behaviour",function()
	local m=boss()
	R.StepBoss(m,0,false,false)
	assert(R.StepBoss(m,60,false,false)=="IDLE" and m.CurrentHP==400 and m.Cooldowns.sig2==50)
end)

test("Sanctuary healing waits after a hit and never runs in a boss fight",function()
	local hero={LastDamagedAt=10}
	assert(not R.SanctuaryHealAllowed(hero,17.9,false),"inside the pause")
	assert(R.SanctuaryHealAllowed(hero,18,false),"after 8 s")
	assert(not R.SanctuaryHealAllowed(hero,100,true),"boss fight open")
	assert(R.SanctuaryHealAllowed({},0,false),"never hit")
end)

assert(failed==0,failed.." combat resets test(s) failed")
print(passed.." combat resets tests passed")
