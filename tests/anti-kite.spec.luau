-- tests/anti-kite.spec.luau
-- Anti-kite for tower bosses and Alphas (COMBAT_IMPLEMENTATION_PLAN.md Step 9, C14 and C15): a Leap once nothing has
-- been castable for 1 s and the target is past basic reach (BossGapCloser), and an enrage that, from
-- BossEnrageSeconds into the fight, hits every hero for the boss's ATK each second.
local R=require(nodes["ServerScriptService.Combat.AntiKiteRules"])
local Runtime=require(nodes["ServerScriptService.Combat.TowerEncounterRuntime"])
local Tracker=require(nodes["ServerScriptService.Combat.BossFightTracker"])
local Ladder=require(nodes["ServerScriptService.Combat.WindupLadder"])
local C=require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function near(a,b) return a~=nil and b~=nil and math.abs(a-b)<1e-6 end

test("Every boss and Alpha kit has one Leap with the simulator's numbers; other mobs have none",function()
	local bosses,alphas=0,0
	for enemyId,e in C.Entries do
		local leaps={}
		for _,a in e.Attacks do if a.Leap then table.insert(leaps,a) end end
		if e.Raid then assert(#leaps==0,enemyId)
		elseif e.Role=="BOSS" or e.Alpha then
			if e.Role=="BOSS" then bosses+=1 else alphas+=1 end
			assert(#leaps==1,enemyId);local l=leaps[1]
			assert(l.Shape=="TARGET_DISC" and l.WindupSeconds==R.LEAP.WindupSeconds and l.RecoverySeconds==R.LEAP.RecoverySeconds
				and l.Range==R.LEAP.Range and l.Radius==R.LEAP.Radius and l.DamageMultiplier==R.LEAP.DamageMultiplier
				and l.CooldownSeconds==R.LEAP.CooldownSeconds,enemyId)
			assert(l.AnimationKey==(if e.Role=="BOSS" then "Awakening" else "Special"),enemyId)
			assert(Ladder.Windup(l,50)==nil,"the leap keeps its 1.0 s wind-up")
			assert(R.LeapMove(e.Attacks)==l)
		else assert(#leaps==0,enemyId) end
	end
	assert(bosses==10 and alphas==10,bosses.." bosses, "..alphas.." Alphas")
end)
test("ShouldLeap: only after 1 s with nothing castable, past basic reach, within 45, off cooldown, key on",function()
	local leap=R.LeapMove(C.Get("boss_mossbound_guardian").Attacks)
	local m={Cooldowns={}}
	assert(not R.ShouldLeap(m,leap,30,13,10,true) and m.OutOfReachSince==10,"the clock starts")
	assert(not R.ShouldLeap(m,leap,30,13,10.9,true))
	assert(R.ShouldLeap(m,leap,30,13,11,true))
	assert(not R.ShouldLeap(m,leap,12,13,11,true),"in basic reach")
	assert(not R.ShouldLeap(m,leap,46,13,11,true),"too far")
	assert(not R.ShouldLeap(m,leap,30,13,11,false),"key off")
	m.Cooldowns[leap.Id]=15;assert(not R.ShouldLeap(m,leap,30,13,11,true),"on cooldown")
end)
test("The pulse adds up to ATK per second and scales with ATK",function()
	for _,atk in {66,1234,7} do
		local m={ATK=atk};local total=0
		for _=1,10 do total+=R.PulseDamage(m,.1) end
		assert(math.abs(total-atk)<=1,atk.." -> "..total)
		for _=1,90 do total+=R.PulseDamage(m,.1) end
		assert(math.abs(total-atk*10)<=1,"10 s: "..total)
	end
	assert(R.EnrageAt({FightStartedAt=5})==nil and R.EnrageAt({FightStartedAt=5,EnrageSeconds=0})==nil)
	assert(R.EnrageAt({FightStartedAt=5,EnrageSeconds=120})==125)
end)

-- The runtime: a boss and one hero 30 studs away. Its Signatures are held back, so nothing is castable: only the
-- Leap (45) reaches.
local function fight(keys,atk)
	local sent,damaged,changed,displaced,calls={}, {}, {}, {}, {}
	local hero={NetId=101,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=1e6,MaxHP=1e6,IsAlive=true,Position=Vector3.new(0,0,-30),Yaw=0}
	local boss={NetId=201,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=1000,MaxHP=1000,ATK=atk or 66,
		IsAlive=true,Position=Vector3.zero,HomePosition=Vector3.zero,Yaw=0,EnemyId="boss_mossbound_guardian",TowerEnemy=true,
		Role="BOSS",Phase=1,BornAt=0,Cooldowns={},ActionCounter=0,ActionSequence=0}
	local kit=C.Get(boss.EnemyId).Attacks
	boss.Cooldowns[kit[2].Id]=1e9;boss.Cooldowns[kit[3].Id]=1e9
	local api={Heroes={[101]=hero},Mobs={[201]=boss},
		Tuning={Get=function(_,key) if keys[key]~=nil then return keys[key] end;return key=="BossResetHeal" end},
		Tower={GetRoom=function() return {RoomGeneration=1,Origin=Vector3.zero} end,
			Same=function(a,b) return a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration end,
			GetSafety=function() return {CombatSafe=false} end},
		Navigation={CanAttack=function() return true end,Step=function() end,Clear=function() end,
			Displace=function(m,to) table.insert(displaced,to);m.Position=to end},
		BossFight=setmetatable({},{__index=function(_,k) return function() table.insert(calls,k) end end}),
		Send=function(_,message) table.insert(sent,message) end,Damage=function(v,amount) table.insert(damaged,amount) end,
		Changed=function(f) table.insert(changed,f) end}
	return Runtime.new(api),boss,hero,{Sent=sent,Damaged=damaged,Changed=changed,Displaced=displaced,Calls=calls}
end
local function count(list,value) local n=0;for _,v in list do if v==value then n+=1 end end;return n end
test("Runtime, key on: the leap starts only after 1 s out of reach",function()
	local runtime,boss,hero,log=fight({BossGapCloser=true})
	runtime:Step(boss,.1,10,{hero});assert(boss.Action==nil and boss.State=="CHASE")
	runtime:Step(boss,.1,10.5,{hero});assert(boss.Action==nil)
	runtime:Step(boss,.1,11.05,{hero})
	assert(boss.Action and boss.Action.AttackId=="boss_mossbound_guardian_leap" and boss.Action.AnimationKey=="Awakening")
	assert(log.Sent[1].Kind=="START" and count(log.Calls,"Leap")==1)
	assert(boss.FightStartedAt==11.05,"the leap is the fight's first action")
end)
test("Runtime: the boss lands at the locked aim, not where the hero went",function()
	local runtime,boss,hero,log=fight({BossGapCloser=true,TelegraphLockLead=.8})
	runtime:Step(boss,.1,10,{hero});runtime:Step(boss,.1,11,{hero})
	local a=boss.Action;assert(a and near(a.LockAt,11+1-.8))
	hero.Position=Vector3.new(4,0,-30);runtime:Step(boss,0,11.25,{hero}) -- locks here
	local locked=a.Aim;assert(a.Locked and locked==Vector3.new(4,0,-30))
	hero.Position=Vector3.new(20,0,-30) -- runs after the lock
	runtime:Step(boss,0,12.01,{hero})
	assert(#log.Displaced==1 and log.Displaced[1]==locked and boss.Position==locked)
end)
test("Runtime, key off: no leap; the boss walks",function()
	local runtime,boss,hero=fight({BossGapCloser=false})
	for i=0,30 do runtime:Step(boss,.1,10+i*.1,{hero}) end
	assert(boss.Action==nil and boss.State=="CHASE" and boss.FightStartedAt==nil)
end)
test("Runtime: the enrage starts at 120 s, scales with ATK, and the boss's reset clears it",function()
	for _,atk in {66,132} do
		local runtime,boss,hero,log=fight({BossEnrageSeconds=120},atk)
		runtime:StartFight(boss,hero,10)
		assert(boss.EnrageSeconds==120 and count(log.Changed,5)==1,"the HUD learns EnrageAt")
		assert(runtime:BossPresentation({FloorId=5,RoomGeneration=1}).EnrageAt==130)
		runtime:StepEnrage(boss,.1,129.9,{hero});assert(#log.Damaged==0,"not before 120 s")
		local total=0
		for i=0,9 do runtime:StepEnrage(boss,.1,130+i*.1,{hero}) end
		for _,d in log.Damaged do total+=d end
		assert(math.abs(total-atk)<=1,"one ATK per second: "..total)
		assert(boss.EnragedAt==130 and count(log.Calls,"Enraged")==1 and count(log.Changed,5)==2)
		assert(runtime:BossPresentation({FloorId=5,RoomGeneration=1}).Enraged==true)
		-- every hero gone: after the 5 s grace the boss resets (CombatResets) and the clock with it
		runtime:Step(boss,.1,131,{});runtime:Step(boss,.1,136.5,{})
		assert(boss.FightStartedAt==nil and boss.EnragedAt==nil)
		assert(runtime:BossPresentation({FloorId=5,RoomGeneration=1}).EnrageAt==nil and count(log.Changed,5)==3)
		local before=#log.Damaged;runtime:StepEnrage(boss,.1,140,{hero});assert(#log.Damaged==before)
	end
end)
test("Runtime, enrage off: no clock and no pulse",function()
	local runtime,boss,hero,log=fight({BossEnrageSeconds=0})
	runtime:StartFight(boss,hero,10)
	assert(boss.EnrageSeconds==nil and #log.Changed==0)
	runtime:StepEnrage(boss,.1,500,{hero});assert(#log.Damaged==0)
end)
test("Telemetry: the fight summary counts leaps and the enrage",function()
	local ended={}
	local t=Tracker.new({PowerRatio=function() return 1 end,OnEnd=function(_,s) table.insert(ended,s) end})
	local p={Name="m",Parent=true}
	local boss={TowerEnemy=true,Role="BOSS",FloorId=5,RoomGeneration=1,NetId=900,EntityGeneration=1,Position=Vector3.zero,Yaw=0,CurrentHP=1000,MaxHP=1000,IsAlive=true}
	local hero={Owner=p,FloorId=5,RoomGeneration=1,NetId=1,EntityGeneration=1,Position=Vector3.new(5,0,0),CurrentHP=100,MaxHP=100,State="ATTACKING"}
	local leap=R.LeapMove(C.Get("boss_mossbound_guardian").Attacks)
	local A=require(nodes["ReplicatedStorage.Shared.Util.AttackTimeline"])
	t:ActionStarted(boss,"BOSS",A.Start(boss,hero,leap,0),leap,{hero},0)
	t:Leap(boss,0);t:Enraged(boss,120);t:Wipe(p,130)
	assert(ended[1].Leaps==1 and ended[1].Enraged==1)
end)
print(string.format("anti-kite: %d passed, %d failed",passed,failed));assert(failed==0)
