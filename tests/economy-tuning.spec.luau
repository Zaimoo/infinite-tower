-- tests/economy-tuning.spec.luau
-- The economy switchboard (docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §4, Step 1): defaults are live behaviour, bad
-- config values fall back, players are enrolled at join, global keys ignore experiment arms and are mirrored for the
-- client, and AtStart keys keep the value the server loaded first.
local Tuning=require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
local Service=require(nodes["ServerScriptService.Combat.CombatTuningService"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end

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
local function holder(name)
	local p={Name=name,Attributes={}}
	function p:SetAttribute(k,v) self.Attributes[k]=v end
	function p:GetAttribute(k) return self.Attributes[k] end
	return p
end
local function economy(config,target,warn)
	return Service.new({ConfigService=config,Registry=Tuning,EnrollAtJoin=true,GlobalTarget=target,Warn=warn})
end

test("Every key defaults to today's live behaviour",function()
	assert(Tuning.Default("UnifiedCurve")==false and Tuning.Default("ReanchorGemScale")==1)
	assert(Tuning.Keys.AttunementPerHero==nil and Tuning.Keys.AttunementHeadroom==nil,"Rift Attunement was removed")
	assert(Tuning.Default("CombatXpCurve")==false and Tuning.Default("RestedXpBonus")==0)
	assert(Tuning.Default("WishlistSpark")==0 and Tuning.Default("GuardPostFrontierShare")==0)
	for key,spec in Tuning.Keys do
		local value,ok=Tuning.Sanitize(key,spec.Default)
		assert(ok and value==spec.Default,key.." default must pass its own bounds")
		assert(spec.Scope=="Global" or spec.Scope=="Player",key.." needs a scope")
		assert(not spec.AtStart or spec.Scope=="Global",key..": AtStart is for global keys")
	end
	for _,key in Tuning.ClientKeys do assert(Tuning.Keys[key] and Tuning.Keys[key].Scope=="Player",key) end
end)

test("Bad config values fall back to the default and warn once",function()
	assert(select(1,Tuning.Sanitize("ReanchorGemScale",-1))==1,"below Min")
	assert(select(1,Tuning.Sanitize("RestedXpBonus",0/0))==0,"NaN")
	assert(select(1,Tuning.Sanitize("UnifiedCurve","true"))==false,"string for a boolean")
	local warnings={}
	local s=economy(fakeConfig(snapshot({RestedXpBonus=-1}),{}),nil,function(m) table.insert(warnings,m) end)
	assert(s:LoadGlobal())
	assert(s:Get("RestedXpBonus")==0 and s:Get("RestedXpBonus")==0 and #warnings==1)
	assert(string.find(warnings[1],"[EconomyTuning]",1,true),"warnings name the switchboard")
	assert(not pcall(function() s:Get("RecallCooldown") end),"combat keys are not economy keys")
end)

test("Players are enrolled at join for player keys",function()
	local p=holder("a")
	local mine=snapshot({RestedXpBonus=2})
	local s=economy(fakeConfig(snapshot({RestedXpBonus=0}),{[p]=mine}))
	s:LoadGlobal();s:AddPlayer(p)
	assert(s:Get("RestedXpBonus",p)==2,"their experiment arm, with no Reached call")
	assert(s:Get("RestedXpBonus")==0,"without a player: the global value")
end)

test("Global keys ignore experiment arms and are mirrored for the client",function()
	local p=holder("b")
	local target=holder("ReplicatedStorage")
	local mine=snapshot({UnifiedCurve=false,PassV3=false})
	local s=economy(fakeConfig(snapshot({UnifiedCurve=true,PassV3=true}),{[p]=mine}),target)
	s:LoadGlobal();s:AddPlayer(p)
	assert(s:Get("UnifiedCurve",p)==true and s:Get("PassV3",p)==true,"the universe value for everyone")
	for key in mine.Reads do assert(not Tuning.IsGlobal(key),"a global key never enrolls anyone: "..key) end
	assert(Tuning.Read("UnifiedCurve",nil,target)==true,"mirrored")
	assert(Tuning.Read("ReanchorGemScale",nil,target)==1,"unset keys mirror their default")
	assert(Tuning.Read("UnifiedCurve",nil,holder("empty"))==false,"default before the server publishes")
end)

test("No ConfigService means the defaults, still mirrored",function()
	local target=holder("ReplicatedStorage")
	local s=economy(fakeConfig("error",{}),target,function() end)
	assert(s:LoadGlobal()==false and s:Get("UnifiedCurve")==false)
	assert(target.Attributes[Tuning.AttributeName("ReanchorGemScale")]==1)
end)

test("AtStart keys keep the first loaded value; other keys refresh",function()
	local target=holder("ReplicatedStorage")
	local global=snapshot({UnifiedCurve=false,GemReanchor=false})
	local s=economy(fakeConfig(global,{}),target)
	s:LoadGlobal()
	assert(s:Get("UnifiedCurve")==false and s:Get("GemReanchor")==false)
	global:Publish({UnifiedCurve=true,GemReanchor=true})
	assert(s:Get("GemReanchor")==true,"a normal global key refreshes")
	assert(s:Get("UnifiedCurve")==false,"the stat curve waits for a new server")
	assert(Tuning.Read("UnifiedCurve",nil,target)==false and Tuning.Read("GemReanchor",nil,target)==true)
end)

assert(failed==0,failed.." economy tuning test(s) failed")
print(passed.." economy tuning tests passed")
