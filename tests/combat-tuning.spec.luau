-- tests/combat-tuning.spec.luau
-- The combat switchboard (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md §4): defaults are live behaviour, bad config
-- values fall back, experiments only enroll players who reach a boss, and config changes wait for fights to end.
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.CombatTuning"])
local Service=require(nodes["ServerScriptService.Combat.CombatTuningService"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end

-- A fake ConfigSnapshot: `values` is what is published, `next` what Refresh() will apply. Counts GetValue reads
-- (each read on a player snapshot is an enrollment in the real service).
local function snapshot(values)
	local snap={Values=values,Next=nil,Reads={},Listeners={}}
	function snap:GetValue(key) self.Reads[key]=(self.Reads[key] or 0)+1;return self.Values[key] end
	function snap:Refresh() if self.Next then self.Values=self.Next;self.Next=nil end end
	snap.UpdateAvailable={Connect=function(_,fn) table.insert(snap.Listeners,fn) end}
	function snap:Publish(values) self.Next=values;for _,fn in self.Listeners do fn() end end
	return snap
end
local function fakeConfig(global,perPlayer)
	return {
		GetConfigAsync=function() if global=="error" then error("offline") end;return global end,
		GetConfigForPlayerAsync=function(_,player) return perPlayer[player] end,
	}
end
local function player(name)
	local p={Name=name,Attributes={}}
	function p:SetAttribute(k,v) self.Attributes[k]=v end
	function p:GetAttribute(k) return self.Attributes[k] end
	return p
end
local function quiet() local warnings={};return warnings,function(m) table.insert(warnings,m) end end

test("Every key defaults to today's live behaviour",function()
	assert(Tuning.Default("RecallCooldown")==6 and Tuning.Default("RecallPacify")==2)
	assert(Tuning.Default("TelegraphLockLead")==0 and Tuning.Default("SignatureDamageScale")==0)
	assert(Tuning.Default("BossGapCloser")==false and Tuning.Default("BossEnrageSeconds")==0)
	assert(Tuning.Default("BossResetHeal")==true,"the exploit fix ships on")
	for key,spec in Tuning.Keys do
		local value,ok=Tuning.Sanitize(key,spec.Default)
		assert(ok and value==spec.Default,key.." default must pass its own bounds")
	end
	for _,key in Tuning.ClientKeys do assert(Tuning.Keys[key],key) end
end)

test("Bad config values fall back to the default and warn once",function()
	assert(select(1,Tuning.Sanitize("RecallCooldown",15))==15)
	assert(select(1,Tuning.Sanitize("RecallCooldown",0))==6,"below Min")
	assert(select(1,Tuning.Sanitize("RecallCooldown",0/0))==6,"NaN")
	assert(select(1,Tuning.Sanitize("RecallCooldown","15"))==6,"string")
	assert(select(1,Tuning.Sanitize("BossPhase2",1))==false,"number for a boolean")
	local warnings,sink=quiet()
	local s=Service.new({ConfigService=fakeConfig(snapshot({RecallCooldown=999}),{}),Warn=sink})
	assert(s:LoadGlobal())
	assert(s:Get("RecallCooldown")==6 and s:Get("RecallCooldown")==6)
	assert(#warnings==1,"warned "..#warnings.." times")
	assert(not pcall(function() s:Get("NoSuchKey") end),"unknown keys are programming errors")
end)

test("No ConfigService means the defaults",function()
	local warnings,sink=quiet()
	local s=Service.new({ConfigService=fakeConfig("error",{}),Warn=sink})
	assert(s:LoadGlobal()==false and s:Get("RecallCooldown")==6 and #warnings==1)
end)

test("Players are only enrolled once they reach a boss",function()
	local p=player("a")
	local global=snapshot({RecallCooldown=6})
	local mine=snapshot({RecallCooldown=15})
	local s=Service.new({ConfigService=fakeConfig(global,{[p]=mine})})
	s:LoadGlobal();s:AddPlayer(p)
	assert(s:Get("RecallCooldown",p)==6,"before the first boss: the published value")
	assert(next(mine.Reads)==nil,"no GetValue on the player's snapshot yet, so no enrollment")
	s:Reached(p)
	assert(s:Get("RecallCooldown",p)==15 and s:Get("RecallCooldown",p)==15,"their experiment arm")
	assert(mine.Reads.RecallCooldown==1,"read once and cached")
	assert(s:Get("RecallCooldown")==6,"without a player: the global value")
end)

test("Client keys are published as attributes",function()
	local p=player("b")
	local s=Service.new({ConfigService=fakeConfig(snapshot({TelegraphLockLead=0.8}),{[p]=snapshot({TelegraphLockLead=0.6})})})
	s:LoadGlobal();s:AddPlayer(p)
	assert(p:GetAttribute(Tuning.AttributeName("TelegraphLockLead"))==0.8)
	assert(p:GetAttribute(Tuning.AttributeName("BossEnrageSeconds"))==0)
	assert(Tuning.ReadAttribute(p,"RecallCooldown")==6)
	s:Reached(p)
	assert(Tuning.ReadAttribute(p,"TelegraphLockLead")==0.6,"republished on reaching a boss")
end)

test("Config changes wait until no fight is running",function()
	local fighting=true
	local p=player("c")
	local global=snapshot({BossEnrageSeconds=0})
	local s=Service.new({ConfigService=fakeConfig(global,{}),CanRefresh=function() return not fighting end})
	s:LoadGlobal();s:AddPlayer(p)
	assert(s:Get("BossEnrageSeconds")==0)
	global:Publish({BossEnrageSeconds=120})
	assert(s:Get("BossEnrageSeconds")==0,"held back mid-fight")
	s:Step()
	assert(s:Get("BossEnrageSeconds")==0,"still held")
	fighting=false
	s:Step()
	assert(s:Get("BossEnrageSeconds")==120,"applied between fights")
	assert(p:GetAttribute(Tuning.AttributeName("BossEnrageSeconds"))==120,"and republished to clients")
end)

assert(failed==0,failed.." combat tuning test(s) failed")
print(passed.." combat tuning tests passed")
