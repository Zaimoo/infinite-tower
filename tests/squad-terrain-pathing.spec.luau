-- tests/squad-terrain-pathing.spec.luau
-- docs/squad-patrol-plan PR-2: squads cross bumps, props and height changes. Ground rays pass through narrow
-- scenery and accept terrain slopes (NavGroundRules), a stalled hero is moved back to its Master (StuckWatchdog),
-- and on terrain floors a hero's graph location doesn't flicker on every bump (TowerNavigationGraph).
local Rules=require(nodes["ServerScriptService.Core.NavGroundRules"])
local Watchdog=require(nodes["ServerScriptService.Combat.StuckWatchdog"])
local Graph=require(nodes["ServerScriptService.Core.TowerNavigationGraph"])
local Layout=require(nodes["ServerScriptService.Core.TowerLayout"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function v(x,y,z)return {X=x,Y=y,Z=z}end
local axisAligned={RightVector=v(1,0,0),UpVector=v(0,1,0),LookVector=v(0,0,1)}
local function surface(over)
	local s={IsTerrain=false,IsStructure=false,InTowerRoom=true,IsProp=true,Footprint=2}
	for k,value in over or {}do s[k]=value end
	return s
end

test("A crate, post or lamp base in a tower room is passed through",function()
	assert(Rules.IsIncidental(surface()))
	assert(Rules.IsIncidental(surface({Footprint=3.9})))
end)

test("Terrain, ramps and stairs, wide rocks and anything outside the tower stay ground",function()
	assert(not Rules.IsIncidental(surface({IsTerrain=true})),"terrain")
	assert(not Rules.IsIncidental(surface({IsStructure=true})),"ramp or stair tread")
	assert(not Rules.IsIncidental(surface({Footprint=Rules.MIN_PROP_FOOTPRINT})),"wide prop")
	assert(not Rules.IsIncidental(surface({InTowerRoom=false})),"hub or plot")
	assert(not Rules.IsIncidental(surface({IsProp=false})),"room deck")
end)

test("Footprint is the smaller world extent, and follows rotation",function()
	assert(math.abs(Rules.Footprint(axisAligned,v(2,6,10))-2)<1e-9)
	-- A 10 x 1 x 2 rail rotated 90 degrees about Y spans 2 in X and 10 in Z.
	local turned={RightVector=v(0,0,-1),UpVector=v(0,1,0),LookVector=v(1,0,0)}
	assert(math.abs(Rules.Footprint(turned,v(10,1,2))-2)<1e-9)
	-- A tall post lying on its side: its length is now horizontal.
	local lying={RightVector=v(1,0,0),UpVector=v(0,0,1),LookVector=v(0,-1,0)}
	assert(math.abs(Rules.Footprint(lying,v(1,8,1))-1)<1e-9)
end)

test("Terrain slopes up to 60 degrees are standable, built parts keep 49",function()
	local slope55=math.cos(math.rad(55))
	assert(Rules.Standable(slope55,true),"55 degree terrain")
	assert(not Rules.Standable(slope55,false),"55 degree part")
	assert(Rules.Standable(math.cos(math.rad(45)),false),"45 degree part")
	assert(not Rules.Standable(math.cos(math.rad(65)),true),"65 degree terrain")
end)

test("A step needs three of four shoulders on ground",function()
	assert(Rules.ShouldersSupported(4) and Rules.ShouldersSupported(3))
	assert(not Rules.ShouldersSupported(2))
end)

local function stuck(over)
	local input={Now=100,NoProgressSeconds=Watchdog.NO_PROGRESS_SECONDS,Status="BLOCKED",RouteLag=Watchdog.ROUTE_LAG+1}
	for k,value in over or {}do input[k]=value end
	return input
end

test("A hero stalled far behind its slot is moved back",function()
	assert(Watchdog.ShouldUnstick(stuck()))
	assert(Watchdog.ShouldUnstick(stuck({Status="UNREACHABLE",RouteLag=0})),"unreachable at any lag")
end)

test("A short stall or a hero close to its slot is left alone",function()
	assert(not Watchdog.ShouldUnstick(stuck({NoProgressSeconds=Watchdog.NO_PROGRESS_SECONDS-.1})))
	assert(not Watchdog.ShouldUnstick(stuck({RouteLag=Watchdog.ROUTE_LAG})))
	assert(not Watchdog.ShouldUnstick({Now=100,Status="BLOCKED",RouteLag=Watchdog.ROUTE_LAG+1}),"no progress report")
end)

test("Never during a boss fight, while falling, or twice within the cooldown",function()
	assert(not Watchdog.ShouldUnstick(stuck({Busy=true})),"busy")
	assert(not Watchdog.ShouldUnstick(stuck({Status="FALLING"})),"falling")
	assert(not Watchdog.ShouldUnstick(stuck({LastUnstickAt=100-Watchdog.COOLDOWN+.1})),"cooldown")
	assert(Watchdog.ShouldUnstick(stuck({LastUnstickAt=100-Watchdog.COOLDOWN})),"after cooldown")
end)

local function terrainLayout()
	for floor=1,50 do
		local layout=Layout.Get((floor-1)%5+1,floor)
		if layout.DirectTerrain==true then return layout end
	end
	return nil
end

test("On a terrain floor a hero on a bump still counts as on its terrace",function()
	local layout=terrainLayout()
	assert(layout,"no DirectTerrain layout")
	local g=Graph.new(layout)
	for id,platform in layout.Platforms do
		local loc=Graph.Locate(g,v(platform.X,platform.Y+1.8,platform.Z))
		if loc.Link==nil then
			assert(loc.Key=="P:"..id,"bump on "..id.." located as "..loc.Key)
		end
	end
end)

test("Built floors keep their exact height tests",function()
	for i=1,5 do
		local layout=Layout.Get(i)
		if layout.DirectTerrain~=true then
			local g=Graph.new(layout)
			assert(g.Tolerance==Graph.BUILT_TOLERANCE,"floor layout "..i)
		end
	end
end)

print(("squad-terrain-pathing: %d passed, %d failed"):format(passed,failed))
if failed>0 then error("squad-terrain-pathing spec failed")end
