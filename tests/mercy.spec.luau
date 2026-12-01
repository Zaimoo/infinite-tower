-- tests/mercy.spec.luau
-- The mercy buff (COMBAT_IMPLEMENTATION_PLAN.md Step 10, C10): +5% ATK and HP per attempt after the 3rd failed one on
-- a floor, up to +15%, gone on a clear. Levels come from BossFightTracker's per-session attempts.
local M=require(nodes["ReplicatedStorage.Shared.Util.MercyRules"])
local Tracker=require(nodes["ServerScriptService.Combat.BossFightTracker"])
local Timeline=require(nodes["ReplicatedStorage.Shared.Util.AttackTimeline"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function near(a,b) return math.abs(a-b)<1e-9 end
local ARC={Id="basic",AnimationKey="BasicAttack",Shape="ARC",Range=14,Radius=0,HalfArcCos=.05}

test("Levels: nothing for three failed attempts, then +5% a time up to +15%",function()
	local want={[0]=0,[1]=0,[2]=0,[3]=1,[4]=2,[5]=3,[6]=3,[20]=3}
	for failedCount,level in want do assert(M.Level(failedCount)==level,"failed "..failedCount) end
	assert(near(M.Multiplier(0),1) and near(M.Multiplier(1),1.05) and near(M.Multiplier(3),1.15) and near(M.Multiplier(9),1.15))
	assert(M.Percent(0)==0 and M.Percent(2)==10 and M.Percent(3)==15)
end)

-- A tracker with one Master on floor 10 and a boss to fight; `enabled` is CombatTuning BossMercy.
local function setup(enabled)
	local ended={}
	local t=Tracker.new({PowerRatio=function() return 1 end,OnEnd=function(_,s) table.insert(ended,s) end,
		MercyEnabled=function() return enabled end})
	local p={Name="m",Parent=true}
	local boss={TowerEnemy=true,Role="BOSS",FloorId=10,RoomGeneration=1,NetId=900,EntityGeneration=1,Position=Vector3.zero,Yaw=0,CurrentHP=1000,MaxHP=1000,IsAlive=true}
	local hero={Owner=p,FloorId=10,RoomGeneration=1,NetId=1,EntityGeneration=1,Position=Vector3.new(5,0,0),CurrentHP=100,MaxHP=100,State="ATTACKING"}
	local function open(now) t:ActionStarted(boss,"BOSS",Timeline.Start(boss,hero,ARC,now),ARC,{hero},now) end
	return t,p,boss,open,ended
end

test("Failed attempts count wipes, resets and abandons, not the fight still open",function()
	local t,p,_,open,ended=setup(true)
	assert(t:FailedAttempts(p,10)==0)
	open(0);assert(t:FailedAttempts(p,10)==0,"the open fight is not a failure yet")
	t:Wipe(p,10);assert(t:FailedAttempts(p,10)==1)
	open(20);t:Close(p,"reset",30)
	open(40);t:Close(p,"abandon",50)
	assert(t:FailedAttempts(p,10)==3 and M.Level(t:FailedAttempts(p,10))==1,"the 4th attempt gets +5%")
	open(60)
	assert(t:FailedAttempts(p,10)==3 and t.Fights[p].Summary.Attempt==4)
	assert(t:FailedAttempts(p,15)==0,"other floors keep their own count")
	t:Wipe(p,70)
	assert(ended[4].Mercy==1 and ended[1].Mercy==0,"the summary carries the level the fight opened with")
end)
test("The buff climbs to +15% and a clear removes it",function()
	local t,p,boss,open,ended=setup(true)
	for i=0,5 do open(i*20);t:Wipe(p,i*20+10) end
	assert(M.Level(t:FailedAttempts(p,10))==3)
	open(200);assert(t.Fights[p].Summary.Mercy==3)
	t:MobDied(boss,230)
	assert(ended[#ended].Result=="clear" and ended[#ended].Mercy==3)
	assert(t:FailedAttempts(p,10)==0 and M.Level(t:FailedAttempts(p,10))==0,"cleared: mercy is gone")
end)
test("With BossMercy off, the summary records no mercy",function()
	local t,p,_,open,ended=setup(false)
	for i=0,4 do open(i*20);t:Wipe(p,i*20+10) end
	assert(ended[5].Mercy==0)
	assert(t:FailedAttempts(p,10)==5) -- the count is still kept: the server checks the key before buffing
end)
print(string.format("mercy: %d passed, %d failed",passed,failed));assert(failed==0)
