-- tests/boss-fight-tracker.spec.luau
-- BossFightTracker: the tower_boss_fight ledger (ECONOMY_ESTIMATES_PLAN.md §8). Dodges are sorted by what saved the
-- hero, fights end as clear / wipe / abandon, attempts count per floor until a clear.
local Tracker=require(nodes["ServerScriptService.Combat.BossFightTracker"])
local Timeline=require(nodes["ReplicatedStorage.Shared.Util.AttackTimeline"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function v(x,z) return Vector3.new(x,0,z) end
local function player(name) return {Name=name,Parent=true} end
local function boss(floor) return {TowerEnemy=true,Role="BOSS",FloorId=floor,RoomGeneration=1,NetId=900,EntityGeneration=1,Position=v(0,0),Yaw=0,CurrentHP=1000,MaxHP=1000,IsAlive=true} end
local function hero(owner,netId,x) return {Owner=owner,FloorId=10,RoomGeneration=1,NetId=netId,EntityGeneration=1,Position=v(x,0),CurrentHP=100,MaxHP=100,State="ATTACKING"} end
local SELF_DISC={Id="sig1",AnimationKey="Signature1",Shape="SELF_DISC",Range=22,Radius=22,HalfArcCos=.05}
local ARC={Id="basic",AnimationKey="BasicAttack",Shape="ARC",Range=14,Radius=0,HalfArcCos=.05}
local function new()
	local ended={}
	local t=Tracker.new({PowerRatio=function() return 1.1 end,OnEnd=function(p,s) table.insert(ended,{Player=p,Summary=s}) end})
	return t,ended
end

test("A Signature's untouched heroes are sorted into Recall, auto-evade and moved dodges",function()
	local t,ended=new()
	local p=player("a")
	local m=boss(10)
	local h1,h2,h3,h4=hero(p,1,5),hero(p,2,8),hero(p,3,10),hero(p,4,12)
	local far=hero(p,5,40) -- outside the 22-stud quake: neither threatened nor dodging
	local action=Timeline.Start(m,h1,SELF_DISC,100)
	t:ActionStarted(m,"BOSS",action,SELF_DISC,{h1,h2,h3,h4,far},100)
	h1.LastRecallAt=101
	h2.LastEvadeAt=100.5
	h4.LastRecallAt=99 -- recalled before this wind-up: does not count for it
	t:Hit(m,h4,action)
	t:ActionResolved(m,action,"IMPACT",101.8)
	local s=t.Fights[p].Summary
	assert(s.SignatureCasts==1,"one cast per Master, not per hero")
	assert(s.SignatureHits==1,"h4 was hit")
	assert(s.DodgedByRecall==1 and s.DodgedByEvade==1 and s.DodgedByMove==1,
		("recall %d evade %d move %d"):format(s.DodgedByRecall,s.DodgedByEvade,s.DodgedByMove))
	assert(#ended==0,"the fight is still open")
	assert(t.Actions[action]==nil,"the action record is dropped after impact")
end)

test("A basic attack opens the fight but is not a Signature cast",function()
	local t=new()
	local p=player("b")
	local m=boss(10)
	local h=hero(p,1,5)
	local action=Timeline.Start(m,h,ARC,10)
	t:ActionStarted(m,"BOSS",action,ARC,{h},10)
	t:Hit(m,h,action)
	t:ActionResolved(m,action,"IMPACT",11.1)
	local s=t.Fights[p].Summary
	assert(s.SignatureCasts==0 and s.SignatureHits==0 and s.Attempt==1 and s.PowerRatio==1.1)
end)

test("Wipe, then clear: attempts count per floor and reset on the clear",function()
	local t,ended=new()
	local p=player("c")
	local m=boss(15)
	local h=hero(p,1,5);h.FloorId=15
	local function start(now)
		local action=Timeline.Start(m,h,ARC,now)
		t:ActionStarted(m,"BOSS",action,ARC,{h},now)
	end
	start(0)
	t:Recall(p,5);t:PerfectRecall(p,5);t:Overdrive(p,6);t:HeroDowned(h,20)
	t:Wipe(p,20)
	assert(#ended==1 and ended[1].Summary.Result=="wipe" and ended[1].Summary.Duration==20)
	assert(ended[1].Summary.Recalls==1 and ended[1].Summary.PerfectRecalls==1 and ended[1].Summary.Overdrives==1 and ended[1].Summary.Downs==1)
	start(100)
	assert(t.Fights[p].Summary.Attempt==2,"second attempt on the floor")
	t:Chase(m,3);t:Reset(m,"leash",120);t:Sanctuary(p,4)
	t:MobDied(m,150)
	local s=ended[2].Summary
	assert(s.Result=="clear" and s.Attempt==2 and s.Duration==50)
	assert(s.ChaseSeconds==3 and s.Resets==1 and s.SanctuarySeconds==4)
	start(200)
	assert(t.Fights[p].Summary.Attempt==1,"a clear resets the floor's attempts")
end)

test("Sweep abandons fights the Master walked away from or left",function()
	local t,ended=new()
	local p,q=player("d"),player("e")
	local m=boss(10)
	for _,owner in {p,q} do
		local h=hero(owner,if owner==p then 1 else 2,5)
		t:ActionStarted(m,"BOSS",Timeline.Start(m,h,ARC,0),ARC,{h},0)
	end
	t:Sweep(10,function(pl) return if pl==p then 9 else 10 end)
	assert(#ended==1 and ended[1].Player==p and ended[1].Summary.Result=="abandon","p left the floor")
	t:Sweep(10+Tracker.IDLE_TIMEOUT+1,function() return 10 end)
	assert(#ended==2 and ended[2].Player==q,"q went quiet past the idle timeout")
end)

test("OnOpen fires once per new fight (CombatTuning enrolls on the first)",function()
	local opened={}
	local t=Tracker.new({PowerRatio=function() return 1 end,OnEnd=function() end,OnOpen=function(p) table.insert(opened,p) end})
	local p=player("f")
	local m=boss(10)
	local h=hero(p,1,5)
	t:ActionStarted(m,"BOSS",Timeline.Start(m,h,ARC,0),ARC,{h},0)
	t:ActionStarted(m,"BOSS",Timeline.Start(m,h,ARC,3),ARC,{h},3)
	assert(#opened==1 and opened[1]==p,"same fight: one call")
	t:MobDied(m,10)
	local m2=boss(10);m2.NetId=901
	t:ActionStarted(m2,"BOSS",Timeline.Start(m2,h,ARC,20),ARC,{h},20)
	assert(#opened==2,"a new fight calls again")
end)

test("A boss reset ends every fight on it as reset",function()
	local t,ended=new()
	local p,q=player("g"),player("h")
	local m=boss(10)
	for _,owner in {p,q} do
		local h=hero(owner,if owner==p then 1 else 2,5)
		t:ActionStarted(m,"BOSS",Timeline.Start(m,h,ARC,0),ARC,{h},0)
	end
	t:MobReset(m,30)
	assert(#ended==2 and ended[1].Summary.Result=="reset" and ended[2].Summary.Result=="reset")
	assert(next(t.Fights)==nil,"no fight left open, so sanctuary healing resumes")
end)

test("Raid bosses and plain mobs are not tracked",function()
	assert(Tracker.IsTracked(boss(10)))
	local raid=boss(10);raid.RaidBoss=true
	assert(not Tracker.IsTracked(raid))
	local elite=boss(12);elite.Role="ELITE"
	assert(not Tracker.IsTracked(elite) and Tracker.IsTracked(elite,true),"an Alpha is an Elite flagged Alpha")
end)

assert(failed==0,failed.." boss fight tracker test(s) failed")
print(passed.." boss fight tracker tests passed")
