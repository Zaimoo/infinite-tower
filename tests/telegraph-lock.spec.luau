-- tests/telegraph-lock.spec.luau
-- The telegraph lock (COMBAT_IMPLEMENTATION_PLAN.md Step 5, C12): a Biome Boss's or Alpha's TARGET_DISC centre and ARC
-- facing follow the target until TelegraphLockLead seconds before impact, then freeze, and the runtime sends one LOCK.
-- With the key at 0 (live), telegraphs stay where they start (tower-combat.spec "Ground cast aim remains fixed").
local A=require(nodes["ReplicatedStorage.Shared.Util.AttackTimeline"])
local Runtime=require(nodes["ServerScriptService.Combat.TowerEncounterRuntime"])
local C=require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function near(a,b) return math.abs(a-b)<1e-6 end
local function actor(id,x,z)
	return {NetId=id,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=100,IsAlive=true,Position=Vector3.new(x,0,z),Yaw=0,EnemyId="boss_mossbound_guardian"}
end
local function safe(e) return e.Safe==true end
local kit=C.Get("boss_mossbound_guardian").Attacks
local CRUSH,QUAKE,ROOTS=kit[1],kit[2],kit[3] -- ARC basic, SELF_DISC Signature 1, TARGET_DISC Signature 2
local LEAD=.8

test("Only TARGET_DISC and ARC track, and only with a lead shorter than the cast",function()
	assert(ROOTS.Shape=="TARGET_DISC" and CRUSH.Shape=="ARC" and QUAKE.Shape=="SELF_DISC")
	local m,h=actor(1,0,0),actor(2,0,-30)
	assert(near(A.Start(m,h,ROOTS,10,{LockLeadSeconds=LEAD}).LockAt,10+ROOTS.ImpactOffsetSeconds-LEAD))
	assert(near(A.Start(m,h,CRUSH,10,{LockLeadSeconds=LEAD}).LockAt,10+CRUSH.ImpactOffsetSeconds-LEAD))
	assert(A.Start(m,h,QUAKE,10,{LockLeadSeconds=LEAD}).LockAt==nil,"a self quake is centred on the caster")
	assert(A.Start(m,h,ROOTS,10).LockAt==nil and A.Start(m,h,ROOTS,10,{LockLeadSeconds=0}).LockAt==nil,"key off: fixed")
	assert(A.Start(m,h,ROOTS,10,{LockLeadSeconds=ROOTS.ImpactOffsetSeconds}).LockAt==nil,"a lead as long as the cast never tracks")
	assert(A.LockAt("PROJECTILE",10,1,.5)==nil and A.LockAt("TARGET_DISC",10,1,0/0)==nil)
end)
test("A disc follows its target until LockAt, then stays, and the impact uses the locked aim",function()
	local m,h=actor(1,0,0),actor(2,0,-30)
	local a=A.Start(m,h,ROOTS,10,{LockLeadSeconds=LEAD});local lockAt=a.LockAt
	local never=function() error("no hit before impact") end
	h.Position=Vector3.new(10,0,-30)
	assert(A.Step(a,m,h,ROOTS,10.5,safe,{h},never)==nil and a.Aim==h.Position and not a.Locked,"following")
	h.Position=Vector3.new(20,0,-30)
	assert(A.Step(a,m,h,ROOTS,lockAt+.05,safe,{h},never)=="LOCK" and a.Locked,"locks on the first step at LockAt")
	local locked=a.Aim;assert(locked==Vector3.new(20,0,-30))
	h.Position=Vector3.new(20+ROOTS.Radius+5,0,-30) -- moves on the lock, out of the disc
	assert(A.Step(a,m,h,ROOTS,lockAt+.3,safe,{h},never)==nil and a.Aim==locked,"LOCK is returned once and the aim stays")
	local bystander=actor(3,20,-30);local hits={}
	assert(A.Step(a,m,h,ROOTS,10+ROOTS.ImpactOffsetSeconds+.01,safe,{h,bystander},function(v) table.insert(hits,v.NetId) end)=="IMPACT")
	assert(#hits==1 and hits[1]==3,"the hit lands where it locked, not where the target went")
end)
test("An arc turns the caster to follow its target until LockAt",function()
	local m,h=actor(1,0,0),actor(2,0,-8)
	local a=A.Start(m,h,CRUSH,10,{LockLeadSeconds=LEAD})
	h.Position=Vector3.new(8,0,0)
	assert(A.Step(a,m,h,CRUSH,a.LockAt,safe,{h},function() end)=="LOCK")
	assert(near(a.Yaw,math.atan2(-8,0)) and m.Yaw==a.Yaw,"faces the target at the lock")
	h.Position=Vector3.new(-8,0,0) -- steps behind it after the lock
	local hits={};A.Step(a,m,h,CRUSH,10+CRUSH.ImpactOffsetSeconds+.01,safe,{h},function(v) table.insert(hits,v) end)
	assert(#hits==0)
end)

-- The runtime: a boss on Floor 5 and a hero 30 studs away, out of reach of all but Signature 2 (TARGET_DISC, 55).
local function fight(lead)
	local sent,damaged={},{}
	local hero={NetId=101,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=1e6,MaxHP=1e6,IsAlive=true,Position=Vector3.new(0,0,-30),Yaw=0}
	local boss={NetId=201,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=1000,MaxHP=1000,ATK=10,
		IsAlive=true,Position=Vector3.zero,HomePosition=Vector3.zero,Yaw=0,EnemyId="boss_mossbound_guardian",TowerEnemy=true,
		Role="BOSS",Phase=1,BornAt=0,Cooldowns={},ActionCounter=0,ActionSequence=0}
	local api={Heroes={[101]=hero},Mobs={[201]=boss},
		Tuning={Get=function(_,key) if key=="TelegraphLockLead" then return lead end;return key=="BossResetHeal" end},
		Tower={GetRoom=function() return {RoomGeneration=1,Origin=Vector3.zero} end,
			Same=function(a,b) return a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration end,
			GetSafety=function() return {CombatSafe=false} end},
		Navigation={CanAttack=function() return true end,Step=function() end},
		Send=function(_,message) table.insert(sent,message) end,Damage=function(v) table.insert(damaged,v) end,Changed=function() end}
	local runtime=Runtime.new(api)
	runtime:Step(boss,.1,10,{hero})
	return runtime,boss,hero,sent,damaged
end
local function kinds(sent,kind) local n=0;for _,s in sent do if s.Kind==kind then n+=1 end end;return n end
test("Runtime, key on: the START carries LockAt, the disc tracks, one LOCK is sent and the hit uses it",function()
	local runtime,boss,hero,sent,damaged=fight(LEAD)
	assert(boss.Action and boss.Action.AttackId==ROOTS.Id,"Signature 2 should start")
	local lockAt=10+ROOTS.ImpactOffsetSeconds-LEAD
	assert(sent[1].Kind=="START" and near(sent[1].LockAt,lockAt) and sent[1].Locked==false)
	for i=1,math.floor(ROOTS.ImpactOffsetSeconds*10)-1 do -- 10 Hz, up to just before the impact
		local t=10+i*.1;hero.Position+=Vector3.new(2,0,0)
		runtime:Step(boss,.1,t,{hero})
		if t<lockAt then assert(boss.Action.Aim==hero.Position,"the disc follows the hero") end
	end
	assert(kinds(sent,"LOCK")==1,"one LOCK message, got "..kinds(sent,"LOCK"))
	local lock;for _,s in sent do if s.Kind=="LOCK" then lock=s end end
	assert(lock.Locked==true and lock.Aim==boss.Action.Aim and lock.Aim.X<hero.Position.X)
	assert((runtime.Metrics.Locks or 0)==1)
	hero.Position=lock.Aim -- walks back into it: hit
	runtime:Step(boss,.1,10+ROOTS.ImpactOffsetSeconds+.01,{hero})
	assert(kinds(sent,"IMPACT")==1 and #damaged==1)
end)
test("Runtime, key off: live behaviour, no LockAt, no LOCK, the disc stays put",function()
	local runtime,boss,hero,sent=fight(0)
	assert(sent[1].Kind=="START" and sent[1].LockAt==nil)
	local start=boss.Action.Aim
	for i=1,20 do hero.Position+=Vector3.new(2,0,0);runtime:Step(boss,.1,10+i*.1,{hero}) end
	assert(kinds(sent,"LOCK")==0 and boss.Action.Aim==start)
end)
print(string.format("telegraph-lock: %d passed, %d failed",passed,failed));assert(failed==0)
