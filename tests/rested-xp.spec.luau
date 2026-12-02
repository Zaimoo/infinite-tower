-- tests/rested-xp.spec.luau
-- Economy Step 8 (E4, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §11): Rested XP. Each UTC day away adds minutes to a
-- pool capped at RestedXpCapMinutes; tower time drains it; while it lasts combat XP is x(1 + RestedXpBonus) instead of
-- the Hero XP Potion. The v3 values (30 a day, 90 cap, +200%) match the econ model's proposed preset.
local Rules=require(nodes["ReplicatedStorage.Shared.Util.RestedXpRules"])
local Service=require(nodes["ServerScriptService.Core.RestedXpService"])
local Migrations=require(nodes["ServerScriptService.Core.ProfileMigrations"])
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local DAY=86400
local T0=20000*DAY+3600 -- a UTC day, 01:00

test("Keys default to off with the v3 accrual and cap",function()
	assert(Tuning.Default("RestedXpBonus")==0 and Tuning.Default("RestedXpMinutesPerDay")==30 and Tuning.Default("RestedXpCapMinutes")==90)
end)

test("A new or damaged pool starts empty on today's date",function()
	local p={}
	Rules.EnsureState(p,T0)
	assert(p.RestedXp.Minutes==0 and p.RestedXp.LastAccrualDay==20000)
	p.RestedXp={Minutes=0/0,LastAccrualDay=99999}
	Rules.EnsureState(p,T0)
	assert(p.RestedXp.Minutes==0 and p.RestedXp.LastAccrualDay==20000,"NaN minutes and a future date repaired")
end)

test("Accrual: 30 a UTC day away, capped at 90, nothing twice in one day",function()
	local p={RestedXp={Minutes=0,LastAccrualDay=20000}}
	assert(Rules.Accrue(p,T0,30,90)==0,"same day")
	assert(Rules.Accrue(p,T0+DAY,30,90)==30 and p.RestedXp.Minutes==30)
	assert(Rules.Accrue(p,T0+DAY+3600,30,90)==0,"second login that day")
	assert(Rules.Accrue(p,T0+5*DAY,30,90)==60 and p.RestedXp.Minutes==90,"capped")
	p.RestedXp.Minutes=120 -- banked under an older, higher cap: never taken away
	Rules.Accrue(p,T0+6*DAY,30,90)
	assert(p.RestedXp.Minutes==120)
end)

test("Drain and multiplier",function()
	local p={RestedXp={Minutes=1,LastAccrualDay=20000}}
	assert(Rules.Multiplier(p,2)==3 and Rules.Multiplier(p,0)==1)
	assert(not Rules.Drain(p,30) and math.abs(p.RestedXp.Minutes-0.5)<1e-9)
	assert(Rules.Drain(p,60) and p.RestedXp.Minutes==0,"runs out")
	assert(Rules.Multiplier(p,2)==1,"empty pool: no bonus")
end)

test("Schema 13 adds the pool to old saves",function()
	assert(Migrations.CurrentSchema>=13)
	local old={SchemaVersion=12}
	Migrations.ToV13(old)
	assert(old.SchemaVersion==13 and old.RestedXp and old.RestedXp.Minutes==0)
end)

test("Service: accrues on the first tick, drains only on a tower floor, publishes the chip",function()
	local attrs={}
	local player={GetAttribute=function(_,k) return attrs[k] end,SetAttribute=function(_,k,v) attrs[k]=v end}
	local profile={RestedXp={Minutes=0,LastAccrualDay=19998}}
	local settings={RestedXpBonus=2,RestedXpMinutesPerDay=30,RestedXpCapMinutes=90}
	local onFloor=false
	Service.Init({GetProfile=function() return profile end,Get=function(k) return settings[k] end,
		OnTowerFloor=function() return onFloor end,Now=function() return T0 end},true)
	Service.Step(player,1)
	assert(profile.RestedXp.Minutes==60 and attrs[Rules.ATTRIBUTE_MINUTES]==60 and attrs[Rules.ATTRIBUTE_BONUS]==200)
	Service.Step(player,60)
	assert(profile.RestedXp.Minutes==60,"no drain in the hub")
	onFloor=true
	Service.Step(player,60)
	assert(profile.RestedXp.Minutes==59 and attrs[Rules.ATTRIBUTE_MINUTES]==59)
	assert(Service.Multiplier(player)==3)
	settings.RestedXpBonus=0
	Service.Step(player,60)
	assert(profile.RestedXp.Minutes==59 and attrs[Rules.ATTRIBUTE_MINUTES]==0 and Service.Multiplier(player)==1,"off: no drain, no chip")
	Service.Forget(player)
end)

assert(failed==0,failed.." Rested XP test(s) failed")
print(passed.." Rested XP tests passed")
