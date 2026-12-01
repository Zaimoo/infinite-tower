-- tests/boss-phase.spec.luau
-- BossPhaseRules and its runtime wiring (COMBAT_IMPLEMENTATION_PLAN.md Step 8, C5): real Phase 2 starts at 55% HP and
-- holds until a reset, Signature cooldowns are cut to 0.75x, and from Biome 3 a Signature 1 impact readies
-- Signature 2. With CombatTuning BossPhase2 off, Phase 2 stays cosmetic at 50%.
local R=require(nodes["ServerScriptService.Combat.BossPhaseRules"])
local Runtime=require(nodes["ServerScriptService.Combat.TowerEncounterRuntime"])
local C=require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function near(a,b) return math.abs(a-b)<1e-6 end

test("Live: Phase 2 at 50% HP and it ends if the boss heals over",function()
	local m={CurrentHP=51,MaxHP=100,Phase=1}
	assert(R.Phase(m,false)==1)
	m.CurrentHP=50;assert(R.Phase(m,false)==2)
	m.Phase=2;m.CurrentHP=60;assert(R.Phase(m,false)==1)
	assert(R.Phase({CurrentHP=100,MaxHP=100,Enraged=true},false)==2) -- raid enrage
end)
test("Real: Phase 2 from 55% HP, held until the boss is back at full",function()
	local m={CurrentHP=56,MaxHP=100,Phase=1}
	assert(R.Phase(m,true)==1)
	m.CurrentHP=55;m.Phase=R.Phase(m,true);assert(m.Phase==2)
	m.CurrentHP=80;assert(R.Phase(m,true)==2) -- a heal does not undo it
	m.CurrentHP=100;assert(R.Phase(m,true)==1) -- a reset does
end)
test("Signature cooldowns are cut to 0.75x in real Phase 2 only",function()
	local kit=C.Get("boss_mossbound_guardian").Attacks
	local basic,sig1,sig2=kit[1],kit[2],kit[3]
	assert(R.IsSignature(sig1) and R.IsSignature(sig2) and not R.IsSignature(basic))
	assert(R.CooldownScale(sig1,2,true)==.75 and R.CooldownScale(sig2,2,true)==.75)
	assert(R.CooldownScale(basic,2,true)==1 and R.CooldownScale(sig1,1,true)==1 and R.CooldownScale(sig1,2,false)==1)
	assert(R.IsSignature({Signature=true})) -- raid-style flag
end)
test("The combo: from Biome 3, Signature 1 readies Signature 2",function()
	local kit=C.Get("boss_mossbound_guardian").Attacks
	assert(R.Biome(10)==2 and R.Biome(11)==3 and R.Biome(50)==10)
	assert(R.ComboFollowUp(kit,kit[2],2,15,true)==kit[3].Id)
	assert(R.ComboFollowUp(kit,kit[2],2,10,true)==nil) -- Biome 2
	assert(R.ComboFollowUp(kit,kit[2],1,15,true)==nil) -- Phase 1
	assert(R.ComboFollowUp(kit,kit[2],2,15,false)==nil) -- key off
	assert(R.ComboFollowUp(kit,kit[3],2,15,true)==nil) -- Signature 2 does not chain
end)

-- The runtime: a boss on `floorId` with HP at `hpShare`, one hero inside Signature 1's quake.
local function fight(floorId,hpShare,phase2)
	local changed={}
	local hero={NetId=101,EntityGeneration=1,FloorId=floorId,RoomGeneration=1,CurrentHP=1e6,MaxHP=1e6,IsAlive=true,Position=Vector3.new(0,0,6),Yaw=0}
	local boss={NetId=201,EntityGeneration=1,FloorId=floorId,RoomGeneration=1,CurrentHP=hpShare*1000,MaxHP=1000,ATK=10,
		IsAlive=true,Position=Vector3.zero,HomePosition=Vector3.zero,Yaw=0,EnemyId="boss_mossbound_guardian",TowerEnemy=true,
		Role="BOSS",Phase=1,BornAt=0,Cooldowns={},ActionCounter=0,ActionSequence=0}
	local api={Heroes={[101]=hero},Mobs={[201]=boss},
		Tuning={Get=function(_,key) if key=="BossPhase2" then return phase2 end;return key=="BossResetHeal" end},
		Tower={GetRoom=function() return {RoomGeneration=1,Origin=Vector3.zero} end,
			Same=function(a,b) return a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration end,
			GetSafety=function() return {CombatSafe=false} end},
		Navigation={CanAttack=function() return true end,Step=function() end},
		Send=function() end,Damage=function() end,Changed=function(f) table.insert(changed,f) end}
	local kit=C.Get(boss.EnemyId).Attacks
	boss.Cooldowns[kit[3].Id]=1e9 -- keep Signature 2 back so Signature 1 is the first move
	local runtime=Runtime.new(api)
	runtime:Step(boss,.1,10,{hero})
	return runtime,boss,hero,kit,changed
end
test("Runtime, key on: Phase 2 at 54%, Signature 1 on a 0.75x cooldown, the combo on Biome 3",function()
	local runtime,boss,hero,kit,changed=fight(15,.54,true)
	assert(boss.Phase==2 and boss.Phase2Rules==true and #changed==1 and changed[1]==15)
	assert(boss.Action and boss.Action.AttackId==kit[2].Id,"Signature 1 should start")
	assert(near(boss.Cooldowns[kit[2].Id],10+kit[2].CooldownSeconds*.75))
	runtime:Step(boss,0,10+kit[2].ImpactOffsetSeconds+.01,{hero})
	assert(boss.Action and boss.Action.Impacted,"Signature 1 should land")
	assert(near(boss.Cooldowns[kit[3].Id],10+kit[2].ImpactOffsetSeconds+.01),"Signature 2 should be ready at once")
	assert(runtime:BossPresentation({FloorId=15,RoomGeneration=1}).Phase2Rules==true)
end)
test("Runtime, key on, Biome 2: the cooldown cut but no combo",function()
	local runtime,boss,hero,kit=fight(10,.54,true)
	assert(boss.Phase==2 and near(boss.Cooldowns[kit[2].Id],10+kit[2].CooldownSeconds*.75))
	runtime:Step(boss,0,10+kit[2].ImpactOffsetSeconds+.01,{hero})
	assert(boss.Cooldowns[kit[3].Id]==1e9)
end)
test("Runtime, key off: live behaviour, Phase 1 at 54% and full cooldowns",function()
	local runtime,boss,hero,kit,changed=fight(15,.54,false)
	assert(boss.Phase==1 and boss.Phase2Rules==false and #changed==0)
	assert(near(boss.Cooldowns[kit[2].Id],10+kit[2].CooldownSeconds))
	runtime:Step(boss,0,10+kit[2].ImpactOffsetSeconds+.01,{hero})
	assert(boss.Cooldowns[kit[3].Id]==1e9)
	local _,low=fight(15,.5,false)
	assert(low.Phase==2 and near(low.Cooldowns[kit[2].Id],10+kit[2].CooldownSeconds)) -- cosmetic Phase 2
end)
print(string.format("boss-phase: %d passed, %d failed",passed,failed));assert(failed==0)
