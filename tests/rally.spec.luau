-- tests/rally.spec.luau
-- Rally (COMBAT_IMPLEMENTATION_PLAN.md Step 11): when a squad fields no Healer, every hero Skill also heals each
-- standing squad hero by CombatTuning NoHealerRally (v4 0.10) of max HP, once per cast. Squads with a Healer, Specials,
-- later ticks of a multi-tick Skill, downed heroes and duels (no Rally in the context) get nothing.
local E=require(nodes["ServerScriptService.Combat.HeroSkillEffects"])
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.CombatTuning"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function hero(arch,hp,max,state)
	return {Archetype=arch,CurrentHP=hp,MaxHP=max,State=state or "ATTACKING",Position=Vector3.zero}
end
local function ctx(squad,rally)
	local heals={}
	return {Squad=squad,Rally=rally,Now=0,Broadcast=function(_,kind,_,amount) table.insert(heals,{kind,amount}) end},heals
end
local function hit(attacker,tier,tick) return {Attacker=attacker,Tier=tier,Tick=tick or 1} end

test("The key exists, off by default, capped at 0.3",function()
	local spec=Tuning.Keys.NoHealerRally
	assert(spec and Tuning.Default("NoHealerRally")==0 and spec.Max==.3 and spec.Step==11)
end)
test("No Healer fielded: a Skill heals every standing hero 10% of max HP",function()
	local a,b,c=hero("Striker",500,1000),hero("Vanguard",100,2000),hero("Scholar",790,800)
	local x,heals=ctx({A=a,B=b,C=c},.10)
	assert(E.Rally(x,hit(a,"SKILL"))==.10)
	assert(a.CurrentHP==600 and b.CurrentHP==300 and c.CurrentHP==800,"healed, never past max")
	assert(#heals==3 and heals[1][1]=="HEAL_SPARK")
end)
test("A fielded Healer turns Rally off, even a downed one",function()
	local a,h=hero("Striker",500,1000),hero("Healer",0,900,"COMA")
	local x=ctx({A=a,H=h},.10)
	assert(E.SquadHasHealer({A=a,H=h}) and E.Rally(x,hit(a,"SKILL"))==0 and a.CurrentHP==500)
end)
test("Only a Skill's first tick, never Specials or Basics; downed heroes stay down",function()
	local a,d=hero("Marksman",500,1000),hero("Berserker",0,1000,"COMA")
	local x=ctx({A=a,D=d},.10)
	assert(E.Rally(x,hit(a,"SKILL",2))==0 and E.Rally(x,hit(a,"SPECIAL"))==0 and E.Rally(x,hit(a,"BASIC"))==0)
	assert(E.Rally(x,hit(a,"SKILL",1))==.10 and a.CurrentHP==600 and d.CurrentHP==0)
end)
test("Off at 0 or nil (duels pass no Rally), and capped at 0.3",function()
	local a=hero("Striker",100,1000)
	assert(E.Rally(ctx({A=a},0),hit(a,"SKILL"))==0 and E.Rally(ctx({A=a},nil),hit(a,"SKILL"))==0 and a.CurrentHP==100)
	assert(E.Rally(ctx({A=a},.9),hit(a,"SKILL"))==.3 and a.CurrentHP==400)
end)
print(string.format("rally: %d passed, %d failed",passed,failed));assert(failed==0)
