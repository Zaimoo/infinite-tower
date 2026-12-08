-- tests/tower-action-lock.spec.luau
-- TowerActionLock: Gem summons and the Forge are refused on any tower floor or the raid arena, allowed in the
-- hub and on plots, and junk floor ids or actions never open the gate.
local L=require(nodes["ReplicatedStorage.Shared.Util.TowerActionLock"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end

test("Hub and plots (floor 0 or no floor) allow summons and the Forge",function()
	for _,floor in {0,nil,-1} do
		for _,action in {"SUMMON","FORGE"} do
			local ok,msg,code=L.Check(action,floor)
			assert(ok and msg==nil and code==nil,action.." "..tostring(floor))
		end
	end
end)

test("Every tower floor and the raid arena refuse with LOCKED_IN_TOWER",function()
	for _,floor in {1,5,25,50,60} do
		for _,action in {"SUMMON","FORGE"} do
			local ok,msg,code=L.Check(action,floor)
			assert(not ok and type(msg)=="string" and #msg>0 and code==L.CODE,action.." "..floor)
		end
	end
	assert(L.CODE=="LOCKED_IN_TOWER")
end)

test("Junk floor ids are not tower floors",function()
	for _,floor in {"5",true,{},0/0,math.huge,-math.huge} do
		assert(not L.IsTowerFloor(floor),tostring(floor))
	end
	assert(L.IsTowerFloor(1) and L.IsTowerFloor(60))
end)

test("Unknown actions are refused even in the hub",function()
	for _,action in {"summon","RAID",nil,7,{}} do
		local ok,_,code=L.Check(action,0)
		assert(not ok and code=="BAD_REQUEST",tostring(action))
	end
end)

test("Forge workbench: STATE and RECONCILE stay open in the tower, EXECUTE does not",function()
	assert(L.CheckWorkbench("STATE",12) and L.CheckWorkbench("RECONCILE",12))
	local ok,_,code=L.CheckWorkbench("EXECUTE",12)
	assert(not ok and code==L.CODE)
	assert(L.CheckWorkbench("EXECUTE",0))
end)

test("Auto-Roll: switching on is refused in the tower, switching off or filters are not",function()
	local ok,_,code=L.CheckAutoRoll({Enabled=true},3)
	assert(not ok and code==L.CODE)
	assert(L.CheckAutoRoll({Enabled=false},3))
	assert(L.CheckAutoRoll({MinRarity=4},3))
	assert(L.CheckAutoRoll("junk",3))
	assert(L.CheckAutoRoll({Enabled=true},0))
end)

test("Wishlist Spark: SET is fine in the tower, CLAIM is a summon",function()
	assert(L.CheckWishlist("SET",8))
	local ok,_,code=L.CheckWishlist("CLAIM",8)
	assert(not ok and code==L.CODE)
	assert(L.CheckWishlist("CLAIM",0))
end)

test("Short reasons exist for both actions",function()
	assert(L.ShortReason("SUMMON"):find("summon") and L.ShortReason("FORGE"):find("Forge"))
end)

print(string.format("tower-action-lock: %d passed, %d failed",passed,failed))
assert(failed==0,failed.." tower action lock test(s) failed")
