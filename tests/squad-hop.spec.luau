-- tests/squad-hop.spec.luau
-- SquadHop (docs/squad-patrol-plan PR-1): the squad's hop when the Master jumps is a client-drawn lift, so every
-- slot starts and ends on the ground, slots take off in order, and repeated jumps never stack the lift.
local Hop=require(nodes["ReplicatedStorage.Shared.Util.SquadHop"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end

test("Every slot is on the ground before take-off and after landing",function()
	for slot=1,Hop.MAX_SLOT do
		assert(Hop.Offset(0,slot)==0,"slot "..slot.." at the jump")
		assert(Hop.Offset(-1,slot)==0,"slot "..slot.." before the jump")
		assert(Hop.Offset(Hop.Length(),slot)==0,"slot "..slot.." at the end")
		assert(Hop.Offset(Hop.Length()+5,slot)==0,"slot "..slot.." long after")
	end
end)

test("The arc peaks at HEIGHT halfway through each slot's hop",function()
	for slot=1,Hop.MAX_SLOT do
		local mid=(slot-1)*Hop.SLOT_DELAY+Hop.DURATION/2
		assert(math.abs(Hop.Offset(mid,slot)-Hop.HEIGHT)<1e-9,"slot "..slot.." peak")
	end
end)

test("Slots take off in order: slot 1 first, slot 5 last",function()
	local t=Hop.SLOT_DELAY*0.5
	assert(Hop.Offset(t,1)>0,"slot 1 is already up")
	assert(Hop.Offset(t,2)==0,"slot 2 is still waiting")
	local lastTakeOff=(Hop.MAX_SLOT-1)*Hop.SLOT_DELAY
	assert(Hop.Offset(lastTakeOff-0.001,Hop.MAX_SLOT)==0 and Hop.Offset(lastTakeOff+0.01,Hop.MAX_SLOT)>0)
end)

test("Bad slot and time input never lifts a hero or throws",function()
	assert(Hop.Offset(0/0,1)==0,"NaN time")
	assert(Hop.Offset(Hop.DURATION/2,nil)==Hop.Offset(Hop.DURATION/2,1),"nil slot reads as slot 1")
	assert(Hop.Offset(Hop.DURATION/2,-3)==Hop.Offset(Hop.DURATION/2,1),"slot below 1 clamps")
	assert(Hop.Offset(Hop.Length()-0.01,99)>=0,"slot above 5 clamps")
end)

test("A new jump restarts the hop only after every slot has landed",function()
	assert(Hop.CanStart(nil,10))
	assert(not Hop.CanStart(10,10+Hop.Length()-0.01),"mid-hop jumps are ignored")
	assert(Hop.CanStart(10,10+Hop.Length()+1e-6),"a jump right after the last landing starts a new hop")
end)

test("Ten jumps in a row never lift a hero above HEIGHT",function()
	local start,highest=nil,0
	for frame=0,600 do
		local now=frame/60
		if frame%6==0 and Hop.CanStart(start,now)then start=now end
		if start then for slot=1,Hop.MAX_SLOT do highest=math.max(highest,Hop.Offset(now-start,slot))end end
	end
	assert(highest<=Hop.HEIGHT+1e-9,"highest "..highest)
end)

print(("squad-hop: %d passed, %d failed"):format(passed,failed))
if failed>0 then error("squad-hop spec failed") end
