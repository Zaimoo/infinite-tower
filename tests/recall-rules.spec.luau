-- tests/recall-rules.spec.luau
-- RecallRules (COMBAT_IMPLEMENTATION_PLAN.md Step 3: C1, C1b, C1c, C2): the cooldown and pause come from CombatTuning,
-- the squad lands behind the Master away from the boss, and a Recall within 0.5 s of a Special or Signature's impact
-- is a Perfect Recall.
local R=require(nodes["ServerScriptService.Combat.RecallRules"])
local CombatTuning=require(nodes["ReplicatedStorage.Shared.Config.CombatTuning"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function tuning(values)
	return {Get=function(_,key,_player)
		local value=CombatTuning.Sanitize(key,values[key])
		return value
	end}
end
local function near(a,b) return (a-b).Magnitude<1e-6 end

test("Live defaults: 6 s cooldown, 2 s pause, no offset, no Perfect Recall",function()
	local s=R.Settings(tuning({}),nil)
	assert(s.Cooldown==6 and s.Pacify==2 and s.LandingOffset==0 and s.PerfectGauge==0)
end)

test("The v4 values come through CombatTuning, and bad ones fall back",function()
	local s=R.Settings(tuning({RecallCooldown=15,RecallPacify=1,RecallLandingOffset=8,PerfectRecallGauge=20}),nil)
	assert(s.Cooldown==15 and s.Pacify==1 and s.LandingOffset==8 and s.PerfectGauge==20)
	assert(R.Settings(tuning({RecallCooldown=0.2}),nil).Cooldown==6,"below Min falls back to live")
end)

test("The squad lands behind the Master, away from the boss, on the ground plane",function()
	local master=Vector3.new(10,5,0)
	local spot=R.LandingSpot(master,Vector3.new(0,9,0),8)
	assert(near(spot,Vector3.new(18,5,0)),tostring(spot))
	assert(near(R.LandingSpot(master,Vector3.new(10,5,-6),8),Vector3.new(10,5,8)))
	assert(R.LandingSpot(master,nil,8)==master,"no boss: on the Master")
	assert(R.LandingSpot(master,Vector3.new(0,0,0),0)==master,"offset 0 is live")
	assert(R.LandingSpot(master,Vector3.new(10,0,0),8)==master,"boss on top of the Master")
end)

test("Perfect Recall window: 0.49 s before impact counts, 0.51 s does not",function()
	local sig={Shape="SELF_DISC",AnimationKey="Signature1"}
	local function action(start) return {Status="WINDUP",Impacted=false,StartServerTime=start,ImpactOffsetSeconds=2,Shape="SELF_DISC",AnimationKey="Signature1"} end
	assert(R.ThreatLandsWithin(action(0),sig,1.51,R.PERFECT_WINDOW),"0.49 s left")
	assert(not R.ThreatLandsWithin(action(0),sig,1.49,R.PERFECT_WINDOW),"0.51 s left")
	assert(not R.ThreatLandsWithin(action(0),sig,2.01,R.PERFECT_WINDOW),"already past impact")
	local landed=action(0);landed.Impacted=true
	assert(not R.ThreatLandsWithin(landed,sig,1.9,R.PERFECT_WINDOW),"already landed")
end)

test("Basic attacks and ally casts never make a Perfect Recall",function()
	local basic={Status="WINDUP",StartServerTime=0,ImpactOffsetSeconds=1,Shape="ARC",AnimationKey="BasicAttack"}
	assert(not R.ThreatLandsWithin(basic,{Shape="ARC",AnimationKey="BasicAttack"},0.8,0.5))
	local ally={Status="WINDUP",StartServerTime=0,ImpactOffsetSeconds=1,Shape="ALLY_AURA",AnimationKey="Special1"}
	assert(not R.ThreatLandsWithin(ally,{Shape="ALLY_AURA",AnimationKey="Special1"},0.8,0.5))
end)

test("Perfect Recall gauge is capped at 100",function()
	assert(R.PerfectGauge(50,20)==70 and R.PerfectGauge(95,20)==100 and R.PerfectGauge(nil,20)==20)
end)

print(string.format("recall-rules: %d passed, %d failed",passed,failed))
assert(failed==0,failed.." recall rules test(s) failed")
