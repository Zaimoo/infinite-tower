-- tests/boss-curve.spec.luau
-- Boss damage and HP curve (COMBAT_IMPLEMENTATION_PLAN.md Step 7, C3, C3b, C3c): SignatureDamageScale blends boss
-- Signatures (1.2/1.4 -> 3.25/3.9) and Alpha Specials (1.3/1.2 -> 2.25/2.0); BossFightSeconds and BossBasicShare set a
-- boss's fixed HP and ATK from the on-curve squad. The guard: a full v4 Signature 2 never one-shots the weakest
-- on-curve hero on any boss floor.
local R=require(nodes["ServerScriptService.Combat.BossCurveRules"])
local B=require(nodes["ReplicatedStorage.Shared.Config.StatBalance"])
local Runtime=require(nodes["ServerScriptService.Combat.TowerEncounterRuntime"])
local C=require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function near(a,b) return a~=nil and b~=nil and math.abs(a-b)<1e-6 end
local boss=C.Get("boss_mossbound_guardian").Attacks
local CRUSH,SIG1,SIG2,LEAP=boss[1],boss[2],boss[3],boss[4]
local alphaKit
for _,e in C.Entries do if e.Alpha then alphaKit=e.Attacks;break end end
local A_SPECIAL,A_QUAKE=alphaKit[2],alphaKit[3]
local ELITE_SPECIAL=C.Get("elite_vinebound").Attacks[2]

test("SignatureDamageScale blends live to v4: 0 keeps the kit, 1 is the v4 multiplier",function()
	assert(SIG1.DamageMultiplier==1.2 and SIG2.DamageMultiplier==1.4 and A_SPECIAL.DamageMultiplier==1.3 and A_QUAKE.DamageMultiplier==1.2)
	assert(R.Multiplier(SIG1,"BOSS",0)==1.2 and R.Multiplier(SIG2,"BOSS",nil)==1.4)
	assert(near(R.Multiplier(SIG1,"BOSS",1),3.25) and near(R.Multiplier(SIG2,"BOSS",1),3.9))
	assert(near(R.Multiplier(SIG1,"BOSS",.5),1.2+(3.25-1.2)*.5) and near(R.Multiplier(SIG2,"BOSS",.25),1.4+2.5*.25))
	assert(near(R.Multiplier(A_SPECIAL,"ALPHA",1),2.25) and near(R.Multiplier(A_QUAKE,"ALPHA",1),2.0))
	assert(near(R.Multiplier(SIG2,"BOSS",3),3.9),"the scale is clamped to 1")
end)
test("Basics, the Leap, camp Elites and casts outside a boss fight keep their kits",function()
	assert(R.Multiplier(CRUSH,"BOSS",1)==CRUSH.DamageMultiplier and R.Multiplier(LEAP,"BOSS",1)==LEAP.DamageMultiplier)
	assert(R.Multiplier(alphaKit[4],"ALPHA",1)==2.0 and alphaKit[4].Leap,"the Alpha Leap stays at its own 2.0")
	assert(R.Multiplier(ELITE_SPECIAL,nil,1)==ELITE_SPECIAL.DamageMultiplier and R.Multiplier(SIG2,nil,1)==1.4)
end)
test("Boss curve: 0 keeps today's stats; HP = squad DPS x 0.75 x seconds, ATK = geometric-mean HP x share",function()
	for _,floor in {5,10,30,50} do
		local live=B.GetTowerFloorStats(floor,"BOSS")
		local same=B.BossCurveStats(floor,live,0,0)
		assert(same.MaxHP==live.MaxHP and same.ATK==live.ATK)
		local a=B.AnchorAt(floor)
		local v4=B.BossCurveStats(floor,live,50,.125)
		local cap=math.floor(a.MinHP*B.BossSignatureCap/B.BossSignature2Mult)
		assert(v4.MaxHP==math.round(a.DPS*.75*50) and v4.ATK==math.min(math.round(a.HP*.125),cap),"floor "..floor)
		local hpOnly=B.BossCurveStats(floor,live,50,0)
		assert(hpOnly.ATK==live.ATK and hpOnly.MaxHP==v4.MaxHP)
	end
end)
test("AnchorAt is the curve GetFloorStats reads (no change to live stats)",function()
	for floor=1,50 do
		local a=B.AnchorAt(floor);local step=B.BiomeStep[(floor-1)%5+1]
		local s=B.GetFloorStats(floor,"REGULAR")
		assert(s.MaxHP==math.round(a.DPS*B.RoleMultipliers.REGULAR[1]*step) and s.ATK==math.round(a.HP*B.RoleMultipliers.REGULAR[2]*step),"floor "..floor)
		assert(a.MinHP<=a.HP+1e-6)
	end
end)
test("Guard: at BossBasicShare 0.125, a full Signature 2 (x3.9) stays under the weakest on-curve hero's HP",function()
	assert(B.BossSignature2Mult==R.BOSS.Signature2,"StatBalance's guard uses the v4 Signature 2 multiplier")
	assert(B.AnchorAt(5).HP*.125==B.AnchorAt(5).HP/8)
	local capped=0
	for floor=5,50,5 do
		local a=B.AnchorAt(floor)
		if B.BossCurveStats(floor,B.GetTowerFloorStats(floor,"BOSS"),0,.125).ATK<math.round(a.HP*.125) then capped+=1 end
	end
	print(string.format("  the cap trims boss ATK on %d of 10 boss floors (today's ExpectedSquads)",capped))
	local worst,worstFloor=0,0
	for floor=5,50,5 do
		local a=B.AnchorAt(floor)
		local atk=B.BossCurveStats(floor,B.GetTowerFloorStats(floor,"BOSS"),0,.125).ATK
		local ratio=atk*R.BOSS.Signature2/a.MinHP
		assert(ratio<1,string.format("floor %d: Signature 2 is %.0f%% of the weakest hero",floor,ratio*100))
		if ratio>worst then worst,worstFloor=ratio,floor end
	end
	print(string.format("  worst: floor %d, Signature 2 = %.0f%% of the weakest hero's HP",worstFloor,worst*100))
end)

-- The runtime: a boss and a hero 30 studs away, so Signature 2 is cast; its impact uses the blended multiplier.
-- Uses a hero whose MaxHP (250) sits below the flat Signature hit so the test isolates SignatureDamageScale.
local function cast(scale, heroMaxHP)
	local damaged={}
	local hp=heroMaxHP or 250
	local hero={NetId=101,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=hp,MaxHP=hp,IsAlive=true,Position=Vector3.new(0,0,-30),Yaw=0}
	local m={NetId=201,EntityGeneration=1,FloorId=5,RoomGeneration=1,CurrentHP=1000,MaxHP=1000,ATK=100,
		IsAlive=true,Position=Vector3.zero,HomePosition=Vector3.zero,Yaw=0,EnemyId="boss_mossbound_guardian",TowerEnemy=true,
		Role="BOSS",Phase=1,BornAt=0,Cooldowns={},ActionCounter=0,ActionSequence=0}
	local api={Heroes={[101]=hero},Mobs={[201]=m},
		Tuning={Get=function(_,key) if key=="SignatureDamageScale" then return scale end;return key=="BossResetHeal" end},
		Tower={GetRoom=function() return {RoomGeneration=1,Origin=Vector3.zero} end,
			Same=function(a,b) return a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration end,
			GetSafety=function() return {CombatSafe=false} end},
		Navigation={CanAttack=function() return true end,Step=function() end},
		Send=function() end,Damage=function(_,amount) table.insert(damaged,amount) end,Changed=function() end}
	local runtime=Runtime.new(api)
	runtime:Step(m,.1,10,{hero})
	assert(m.Action and m.Action.AttackId==SIG2.Id)
	runtime:Step(m,0,10+SIG2.ImpactOffsetSeconds+.01,{hero})
	return damaged[1],m
end
test("Runtime: a Signature 2 hit deals ATK x the blended multiplier (140 live, 390 at scale 1)",function()
	assert(cast(0)==140)
	assert(cast(1)==390)
	assert(cast(.5)==math.round(100*(1.4+2.5*.5)))
end)
test("Telegraph floor: red-zone specials enforce a % MaxHP floor capped at 2.5x flat damage",function()
	-- Boss Signature 2 has a 45% MaxHP floor, capped at 2.5x flat (140 * 2.5 = 350).
	assert(R.ApplyTelegraphFloor(140, 500, SIG2, "BOSS") == 225, "45% of 500 = 225 > 140")
	assert(R.ApplyTelegraphFloor(140, 1e6, SIG2, "BOSS") == 350, "capped at 2.5x flat so early bosses never chunk endgame heroes")
	assert(cast(0, 500) == 225 and cast(0, 1e6) == 350, "runtime applies the capped telegraph floor")
	-- Basics and Leaps never receive a % MaxHP floor.
	assert(R.ApplyTelegraphFloor(100, 1e6, CRUSH, "BOSS") == 100)
	assert(R.ApplyTelegraphFloor(200, 1e6, LEAP, "BOSS") == 200)
	-- Camp Elite Special (25%), Alpha Special/Quake (30%), Boss Signature 1 (35%).
	assert(R.ApplyTelegraphFloor(100, 800, ELITE_SPECIAL, "ELITE") == 200)
	assert(R.ApplyTelegraphFloor(100, 800, A_SPECIAL, "ALPHA") == 240)
	assert(R.ApplyTelegraphFloor(100, 800, A_QUAKE, "ALPHA") == 240)
	assert(R.ApplyTelegraphFloor(100, 600, SIG1, "BOSS") == 210)
end)
print(string.format("boss-curve: %d passed, %d failed",passed,failed));assert(failed==0)
