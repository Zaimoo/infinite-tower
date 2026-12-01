-- tests/windup-ladder.spec.luau
-- Wind-ups shorten with depth (COMBAT_IMPLEMENTATION_PLAN.md Step 6, C4): with TelegraphWindupScale on, boss
-- Signatures and Elite/Alpha Specials wind up faster from Biome 3, reaching the short wind-ups on Biome 10. F10 keeps
-- the live wind-ups; F50 uses the short ones; never below 1.0 s.
local L=require(nodes["ServerScriptService.Combat.WindupLadder"])
local Runtime=require(nodes["ServerScriptService.Combat.TowerEncounterRuntime"])
local C=require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function near(a,b) return a~=nil and b~=nil and math.abs(a-b)<1e-6 end
local boss=C.Get("boss_mossbound_guardian").Attacks
local CRUSH,SIG1,SIG2=boss[1],boss[2],boss[3]
local ROOT_BLOOM=C.Get("elite_vinebound").Attacks[2]
local alphaKit
for _,e in C.Entries do if e.Alpha then alphaKit=e.Attacks;break end end
local ALPHA_QUAKE=alphaKit[3]

test("The depth: Biomes 1-2 keep the kit, Biome 10 is the bottom of the ladder",function()
	assert(L.Depth(1)==0 and L.Depth(10)==0 and L.Depth(11)==1/8 and near(L.Depth(30),.5) and L.Depth(46)==1 and L.Depth(50)==1)
end)
test("F10 keeps the live wind-ups",function()
	for _,move in {CRUSH,SIG1,SIG2,ROOT_BLOOM,ALPHA_QUAKE} do assert(L.Windup(move,10)==nil,move.Id) end
	assert(SIG1.WindupSeconds==1.8 and SIG2.WindupSeconds==2.2 and ROOT_BLOOM.WindupSeconds==1.4 and ALPHA_QUAKE.WindupSeconds==1.6)
end)
test("F50 uses the short ones: Signatures 1.2/1.4 s, Specials 1.0 s, the Alpha quake about 1.14 s",function()
	assert(near(L.Windup(SIG1,50),1.2) and near(L.Windup(SIG2,50),1.4) and near(L.Windup(ROOT_BLOOM,50),1.0))
	assert(near(L.Windup(ALPHA_QUAKE,50),1.6*(1-.4/1.4)))
	assert(L.Windup(CRUSH,50)==nil,"basic attacks keep the kit")
end)
test("Halfway (F30) and the 1.0 s floor",function()
	assert(near(L.Windup(SIG1,30),1.5) and near(L.Windup(SIG2,30),1.8) and near(L.Windup(ROOT_BLOOM,30),1.2))
	assert(L.Windup({AnimationKey="Special",WindupSeconds=1.05},50)==1.0,"never below 1.0 s")
	assert(L.Windup({AnimationKey="Special",WindupSeconds=.9},50)==nil,"never longer than the kit")
	assert(L.Windup({AnimationKey="Signature1"},50)==nil)
end)

-- The runtime: a boss and one hero 30 studs away, so Signature 2 (TARGET_DISC, range 55) is the move it starts.
local function cast(floorId,keys,raid)
	local sent={}
	local hero={NetId=101,EntityGeneration=1,FloorId=floorId,RoomGeneration=1,CurrentHP=1e6,MaxHP=1e6,IsAlive=true,Position=Vector3.new(0,0,-30),Yaw=0}
	local m={NetId=201,EntityGeneration=1,FloorId=floorId,RoomGeneration=1,CurrentHP=1000,MaxHP=1000,ATK=10,
		IsAlive=true,Position=Vector3.zero,HomePosition=Vector3.zero,Yaw=0,EnemyId="boss_mossbound_guardian",TowerEnemy=true,
		Role="BOSS",Phase=1,BornAt=0,Cooldowns={},ActionCounter=0,ActionSequence=0,RaidBoss=raid}
	local api={Heroes={[101]=hero},Mobs={[201]=m},
		Tuning={Get=function(_,key) if keys[key]~=nil then return keys[key] end;return key=="BossResetHeal" end},
		Tower={GetRoom=function() return {RoomGeneration=1,Origin=Vector3.zero} end,
			Same=function(a,b) return a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration end,
			GetSafety=function() return {CombatSafe=false} end},
		Navigation={CanAttack=function() return true end,Step=function() end},
		Send=function(_,message) table.insert(sent,message) end,Damage=function() end,Changed=function() end,OnRaidSignature=function() end}
	Runtime.new(api):Step(m,.1,10,{hero})
	assert(m.Action and m.Action.AttackId==SIG2.Id,"Signature 2 should start")
	return m.Action,sent[1]
end
test("Runtime, key on: F50 Signature 2 winds up in 1.4 s and the START says so; F10 keeps 2.2 s",function()
	local a,start=cast(50,{TelegraphWindupScale=true})
	assert(near(a.WindupSeconds,1.4) and near(a.ImpactOffsetSeconds,1.4) and near(start.WindupSeconds,1.4) and near(start.ImpactOffsetSeconds,1.4))
	local b=cast(10,{TelegraphWindupScale=true})
	assert(b.WindupSeconds==2.2 and b.ImpactOffsetSeconds==2.2)
end)
test("Runtime, key off: live wind-ups on every floor",function()
	local a=cast(50,{TelegraphWindupScale=false})
	assert(a.WindupSeconds==2.2 and a.ImpactOffsetSeconds==2.2)
end)
test("Runtime: the telegraph lock counts back from the shortened impact; raid bosses keep their kits",function()
	local a=cast(50,{TelegraphWindupScale=true,TelegraphLockLead=.8})
	assert(near(a.LockAt,10+1.4-.8))
	local r=cast(50,{TelegraphWindupScale=true},true)
	assert(r.WindupSeconds==2.2)
end)
print(string.format("windup-ladder: %d passed, %d failed",passed,failed));assert(failed==0)
