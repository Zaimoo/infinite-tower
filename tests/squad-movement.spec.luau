local SquadMovement = require(nodes["ServerScriptService.Combat.SquadMovement"])
local Layout = require(nodes["ServerScriptService.Core.TowerLayout"])
local passed = 0
local function test(name, fn)
	fn()
	passed += 1
	print("PASS " .. name)
end
local function v3(x, y, z)
	return Vector3.new(x, y, z)
end
local function dist(a, b)
	local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end
local function flatDist(a, b)
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

test("Player trail stays bounded, ignores airborne frames, and resets on teleports and lifecycle changes", function()
	local owner = {}
	SquadMovement.Reset(owner)
	local origin = v3(0, 0, 0)
	for i = 1, 80 do
		local pos = v3(i * 3, 0, 0)
		SquadMovement.UpdateMaster(owner, {
			FloorId = 18,
			RoomGeneration = 1,
			Assigned = false,
			RawRootPosition = pos + v3(0, 3, 0),
			SupportedPosition = pos,
			Origin = origin,
			Now = i * 0.1,
			DeltaTime = 0.1,
		})
	end
	local dbg = SquadMovement.DebugState(owner)
	assert(dbg.TrailCount == SquadMovement.MAX_TRAIL_POINTS, "Trail exceeded max bound")

	-- Airborne frames must not add unsupported points
	local seqBefore = dbg.Sequence
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Assigned = false,
		RawRootPosition = v3(245, 12, 0),
		SupportedPosition = nil,
		IsJumping = true,
		Origin = origin,
		Now = 9.0,
		DeltaTime = 0.1,
	})
	assert(SquadMovement.DebugState(owner).Sequence == seqBefore, "Airborne frame recorded as trail point")

	-- Cross-room or recall teleport (> 36 studs in one tick) resets trail instead of linking segment
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Assigned = false,
		RawRootPosition = v3(500, 3, 500),
		SupportedPosition = v3(500, 0, 500),
		Origin = origin,
		Now = 9.1,
		DeltaTime = 0.1,
	})
	assert(SquadMovement.DebugState(owner).TrailCount == 1, "Teleport did not reset walkable trail")

	-- Room generation change resets trail
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 2,
		Assigned = false,
		RawRootPosition = v3(10, 3, 10),
		SupportedPosition = v3(10, 0, 10),
		Origin = origin,
		Now = 9.2,
		DeltaTime = 0.1,
	})
	assert(SquadMovement.DebugState(owner).RoomGeneration == 2 and SquadMovement.DebugState(owner).Sequence == 1)
	SquadMovement.Reset(owner)
	assert(SquadMovement.DebugState(owner) == nil)
end)

test("Formation slots compress inside ramp usable width and expand on platforms without collapsing", function()
	local fwd = v3(0, 0, 1)
	local anchor = v3(0, 0, 0)
	local platformGoals = {}
	local rampGoals = {}
	local rampWidth = 8.0
	local maxAllowedLat = rampWidth * 0.5 - 1.6 + 0.001

	for slot = 1, 5 do
		local pGoal = SquadMovement.ResolveSlotGoal(anchor, slot, fwd, nil, 0, function(base, off)
			return base + off
		end)
		local rGoal = SquadMovement.ResolveSlotGoal(anchor, slot, fwd, rampWidth, 0, function(base, off)
			return base + off
		end)
		platformGoals[slot] = pGoal
		rampGoals[slot] = rGoal
		assert(math.abs(rGoal.X) <= maxAllowedLat, "Slot " .. slot .. " exceeded ramp usable width")
		if math.abs(pGoal.X) > 0.1 then
			assert(math.abs(rGoal.X) < math.abs(pGoal.X), "Slot " .. slot .. " did not compress laterally on ramp")
		end
	end

	for i = 1, 5 do
		for j = i + 1, 5 do
			assert(flatDist(platformGoals[i], platformGoals[j]) >= 1.5, "Platform slots collapsed")
			assert(flatDist(rampGoals[i], rampGoals[j]) >= 1.2, "Ramp slots collapsed")
		end
	end

	-- Narrow ledge fallback: when wide lateral offsets fail support, slots still stay distinct along the centerline
	local narrowGoals = {}
	for slot = 1, 5 do
		narrowGoals[slot] = SquadMovement.ResolveSlotGoal(anchor, slot, fwd, nil, 0, function(base, off)
			if math.abs(off.X) > 1.5 then
				return base -- simulate unsupported wide shoulder
			end
			return base + off
		end)
	end
	for i = 1, 5 do
		for j = i + 1, 5 do
			assert(flatDist(narrowGoals[i], narrowGoals[j]) >= 0.5, "Fallback slots collapsed to single point")
		end
	end
end)

test("Forward lookahead follows corners, skips U-turn loops, and falls back to graph across jumped gaps", function()
	local owner = {}
	local layout = Layout.Get(3)
	local basin = layout.Platforms.Basin
	local origin = v3(0, 0, 0)

	-- Record an L-shaped corner trail on Basin
	local pts = {
		v3(basin.X - 12, basin.Y, basin.Z - 10),
		v3(basin.X - 6, basin.Y, basin.Z - 10),
		v3(basin.X, basin.Y, basin.Z - 10),
		v3(basin.X, basin.Y, basin.Z - 4),
		v3(basin.X, basin.Y, basin.Z + 2),
	}
	for idx, pt in ipairs(pts) do
		SquadMovement.UpdateMaster(owner, {
			FloorId = 18,
			RoomGeneration = 1,
			Assigned = false,
			RawRootPosition = pt + v3(0, 3, 0),
			SupportedPosition = pt,
			Origin = origin,
			Now = idx * 0.2,
			DeltaTime = 0.2,
		})
	end

	local hero = { NetId = 1, SlotIndex = 1, FloorId = 18, RoomGeneration = 1, EntityGeneration = 1, Position = pts[1], MoveSpeed = 20 }
	-- When direct shortcut to the final point is blocked by a corner, lookahead stops at the corner sample
	local blockedPlan = SquadMovement.PlanActiveFollow(owner, hero, pts[#pts], 1.2, {
		PlaceOnGround = function(base, off) return base + off end,
		CanShortcut = function(from, goal)
			return math.abs(from.Z - goal.Z) < 1.0 -- only along the first leg before the corner
		end,
	})
	assert(blockedPlan.CursorSeq <= 3, "Lookahead cut through blocked corner")

	-- U-turn: Master walks back near pts[2]; follower near pts[1] skips the far turnaround loop
	local returnPt = v3(basin.X - 9, basin.Y, basin.Z - 10)
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Assigned = false,
		RawRootPosition = returnPt + v3(0, 3, 0),
		SupportedPosition = returnPt,
		Origin = origin,
		Now = 2.0,
		DeltaTime = 0.2,
	})
	local uturnPlan = SquadMovement.PlanActiveFollow(owner, hero, returnPt, 2.0, {
		PlaceOnGround = function(base, off) return base + off end,
		CanShortcut = function() return true end,
	})
	assert(flatDist(uturnPlan.Goal, uturnPlan.TerminalGoal) < 0.01, "U-turn did not skip obsolete turnaround points")

	-- Jumped gap: player jumps across an unwalkable chasm; follower at gap edge triggers graph fallback
	SquadMovement.Reset(owner)
	local preGap = v3(basin.X, basin.Y, basin.Z)
	local postGap = v3(basin.X + 18, basin.Y, basin.Z)
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Assigned = false,
		RawRootPosition = preGap + v3(0, 3, 0),
		SupportedPosition = preGap,
		Origin = origin,
		Now = 1.0,
		DeltaTime = 0.1,
	})
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Assigned = false,
		RawRootPosition = preGap + v3(9, 8, 0),
		SupportedPosition = nil,
		IsJumping = true,
		Origin = origin,
		Now = 1.2,
		DeltaTime = 0.2,
	})
	SquadMovement.UpdateMaster(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Assigned = false,
		RawRootPosition = postGap + v3(0, 3, 0),
		SupportedPosition = postGap,
		Origin = origin,
		Now = 1.4,
		DeltaTime = 0.2,
		CanWalk = function() return false end,
	})
	hero.Position = preGap
	local gapPlan = SquadMovement.PlanActiveFollow(owner, hero, postGap, 1.4, {
		PlaceOnGround = function(base, off) return base + off end,
		CanShortcut = function() return false end,
	})
	assert(gapPlan.UseGraphFallback == true, "Jumped gap did not fall back to connector graph")
	SquadMovement.Reset(owner)
end)

test("Combat disengagement rejoins a forward trail point and server route lag excludes formation spacing", function()
	local owner = {}
	local origin = v3(0, 0, 0)
	for i = 1, 10 do
		local p = v3(0, 0, i * 4)
		SquadMovement.UpdateMaster(owner, {
			FloorId = 1,
			RoomGeneration = 1,
			Assigned = false,
			RawRootPosition = p + v3(0, 3, 0),
			SupportedPosition = p,
			Origin = origin,
			Now = i * 0.1,
			DeltaTime = 0.1,
			IsSprintingAttr = true,
			HumanoidWalkSpeed = 16,
		})
	end
	local head = v3(0, 0, 40)
	local hero = { NetId = 5, SlotIndex = 5, FloorId = 1, RoomGeneration = 1, EntityGeneration = 1, Position = v3(6, 0, 28), MoveSpeed = 20 }
	SquadMovement.MarkCombat(owner, hero)
	local rejoinPlan = SquadMovement.PlanActiveFollow(owner, hero, head, 1.1, {
		PlaceOnGround = function(base, off) return base + off end,
		CanShortcut = function(from, goal) return flatDist(from, goal) <= 16 end,
	})
	assert(rejoinPlan.CursorSeq >= 7, "Combat rejoin returned to obsolete early trail entrance")
	assert(rejoinPlan.IsSprinting == true and rejoinPlan.FollowSpeed > 48, "Sprint follow speed not preserved")

	-- Hero standing right at its formation slot has 0 server route lag despite 6-stud offset from Master
	hero.Position = rejoinPlan.TerminalGoal
	local settledPlan = SquadMovement.PlanActiveFollow(owner, hero, head, 1.2, {
		PlaceOnGround = function(base, off) return base + off end,
		CanShortcut = function() return true end,
	})
	assert(settledPlan.RouteLag < 0.01 and flatDist(hero.Position, head) > 5.0, "Server route lag conflated with formation spacing")
	SquadMovement.Reset(owner)
end)

test("Assigned anchor retains valid objective, uses connector route cost across chasms, and ignores stranded-hero drag", function()
	local owner = {}
	SquadMovement.Reset(owner)
	local layout = Layout.Get(3) -- Floor 18 uses variant 3
	local origin = v3(0, 0, 0)
	local basin = layout.Platforms.Basin
	local east = layout.Platforms.EastGallery
	local apex = layout.Platforms.Apex
	local basinPos = v3(basin.X, basin.Y, basin.Z)
	local eastPos = v3(east.X, east.Y, east.Z)
	local apexPos = v3(apex.X, apex.Y, apex.Z)

	local h1 = { NetId = 1, SlotIndex = 1, FloorId = 18, RoomGeneration = 1, Position = basinPos + v3(2, 0, 0), CurrentHP = 100, State = "FOLLOW_MASTER", MoveSpeed = 20 }
	local h2 = { NetId = 2, SlotIndex = 2, FloorId = 18, RoomGeneration = 1, Position = basinPos + v3(-2, 0, 0), CurrentHP = 100, State = "FOLLOW_MASTER", MoveSpeed = 20 }
	-- Stranded hero far away on Apex in UNREACHABLE state must not drag the squad reference point away from Basin
	local h3 = { NetId = 3, SlotIndex = 3, FloorId = 18, RoomGeneration = 1, Position = apexPos, CurrentHP = 100, State = "FOLLOW_MASTER", NavigationStatus = "UNREACHABLE", NoProgressSeconds = 3.5, MoveSpeed = 20 }
	local heroes = { h1, h2, h3 }

	local mobEast = { NetId = 101, FloorId = 18, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, Position = eastPos }
	local mobApex = { NetId = 102, FloorId = 18, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, Position = apexPos }
	local mobs = { [101] = mobEast, [102] = mobApex }

	-- Route cost from Basin to EastGallery (direct ramp) is shorter than Basin -> Crossing -> Apex
	local costEast = SquadMovement.RouteCost(18, basinPos, eastPos, origin)
	local costApex = SquadMovement.RouteCost(18, basinPos, apexPos, origin)
	assert(costEast < costApex, "RouteCost did not prefer direct ramp over multi-hop path")

	local sel1 = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.0,
	})
	assert(sel1.ObjectiveNetId == 101, "Assigned anchor did not pick lowest route-cost objective from healthy cluster")

	-- Same-tick cache returns identical table without recomputing
	local selSameTick = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.0,
	})
	assert(selSameTick == sel1, "Assigned anchor did not reuse per-tick cached result")

	-- Retain current objective on the next tick while nothing stands in the squad's path
	-- (a mob the squad walks past is fought first: see the en-route test below)
	local selRetained = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.2,
	})
	assert(selRetained.ObjectiveNetId == 101 and selRetained.Retained == true, "Valid assigned objective was not retained")

	-- When retained objective dies, advance to next reachable objective (102)
	mobEast.IsAlive = false
	local selNext = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 18,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.4,
	})
	assert(selNext.ObjectiveNetId == 102 and selNext.Retained == false, "Did not transition to next eligible objective after target death")

	-- Assist list is deterministic and leads with the squad's chosen objective
	h2.TargetNetId = 102
	local assist = SquadMovement.BuildAssignedAssistList(owner, h1, heroes)
	assert(#assist == 1 and assist[1] == 102, "Assist list did not deduplicate and lead with squad objective")

	-- Regroup speed operates independently of owner sprint attributes
	local regroupPlan = SquadMovement.PlanAssignedRegroup(owner, h1, selNext.RegroupAnchor, 1.4, {
		HeroBaseSpeed = 20,
		Overdrive = false,
		PlaceOnGround = function(base, off) return base + off end,
	})
	assert(regroupPlan.IsSprinting == false and regroupPlan.BaseFollowSpeed == 20, "Assigned regroup depended on owner sprint state")
	SquadMovement.Reset(owner)
end)

test("Assigned squad fights mobs in its path on the way to its camp, then resumes the tour", function()
	local owner = {}
	SquadMovement.Reset(owner)
	local floorId = 18
	local origin = v3(0, 0, 0)
	local layout = Layout.Get(3, floorId)
	local basin = layout.Platforms.Basin
	local basinPos = v3(basin.X, basin.Y, basin.Z)
	local order = SquadMovement.PatrolOrder(floorId, origin, basinPos)
	local target = order[1]

	local heroes = {}
	for slot = 1, 3 do
		heroes[slot] = { NetId = slot, SlotIndex = slot, FloorId = floorId, RoomGeneration = 1, Position = basinPos + v3(slot, 0, 0), CurrentHP = 100, State = "FOLLOW_MASTER", MoveSpeed = 20 }
	end
	local function mob(netId, pos, campId)
		return { NetId = netId, FloorId = floorId, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, CampId = campId, Position = pos }
	end
	-- The squad's camp, far enough that it has to walk there.
	local campMob = mob(501, target.Position + v3(0, 0, 0), target.CampId)
	local mobs = { [501] = campMob }
	local clock = 1.0
	local function select()
		clock += 0.2
		return SquadMovement.SelectAssignedAnchor(owner, {
			FloorId = floorId, RoomGeneration = 1, Origin = origin, DefaultSpawnPosition = basinPos,
			Heroes = heroes, Mobs = mobs, Now = clock,
		})
	end
	local function moveSquad(pos)
		for slot, h in ipairs(heroes) do
			h.Position = pos + v3(slot, 0, 0)
		end
	end
	-- Put the squad somewhere on the Basin well away from its camp.
	local start = basinPos
	if flatDist(start, target.Position) <= SquadMovement.ENROUTE_ENGAGE_RADIUS * 2 then
		start = basinPos + (basinPos - target.Position).Unit * (SquadMovement.ENROUTE_ENGAGE_RADIUS * 2)
		start = v3(start.X, basinPos.Y, start.Z)
	end
	moveSquad(start)
	local sel = select()
	assert(sel.ObjectiveNetId == 501 and sel.PatrolCampId == target.CampId, "Squad did not head for its first camp")

	-- A roaming mob a few studs ahead on the same level is fought on the way.
	local stray = mob(601, start + v3(12, 0, 0), nil)
	-- One just as close but far above (a terrace overhead) is left alone.
	local above = mob(602, start + v3(-10, 40, 0), nil)
	mobs[601], mobs[602] = stray, above
	sel = select()
	assert(sel.ObjectiveNetId == 601, "Squad walked past a mob in its path: " .. tostring(sel.ObjectiveNetId))
	local assist = SquadMovement.BuildAssignedAssistList(owner, heroes[1], heroes)
	assert(assist[1] == 601, "Heroes' assist list does not lead with the mob in the path")

	-- While fighting it, the squad stays on it.
	sel = select()
	assert(sel.ObjectiveNetId == 601 and sel.Retained, "Squad dropped the en-route fight")

	-- A mob already attacking the squad counts from further out than one minding its own business.
	stray.IsAlive = false
	local idle = mob(603, start + v3(0, 0, SquadMovement.ENROUTE_ENGAGE_RADIUS + 8), nil)
	mobs[603] = idle
	sel = select()
	assert(sel.ObjectiveNetId == 501, "Squad chased an idle mob outside the en-route radius: " .. tostring(sel.ObjectiveNetId))
	idle.TargetNetId = 2
	moveSquad(start) -- back off the camp
	sel = select()
	assert(sel.ObjectiveNetId == 603, "Squad ignored a mob attacking it on the way: " .. tostring(sel.ObjectiveNetId))

	-- Once the path is clear the tour resumes at the camp it was walking to.
	idle.IsAlive = false
	sel = select()
	assert(sel.ObjectiveNetId == 501 and sel.PatrolCampId == target.CampId, "Tour did not resume at its camp after the detour")

	-- At its camp, a mob of another camp close by does not pull the squad away mid-fight.
	moveSquad(target.Position)
	local neighbour = mob(604, target.Position + v3(14, 0, 0), "CAMP_SOMEWHERE_ELSE")
	mobs[604] = neighbour
	sel = select()
	assert(sel.ObjectiveNetId == 501, "Squad left its camp's fight for a neighbouring mob")
	SquadMovement.Reset(owner)
end)

test("Combat move outcome tries alternative supported attack position before generation-scoped target rejection", function()
	local owner = {}
	SquadMovement.Reset(owner)
	local hero = {
		NetId = 1,
		SlotIndex = 1,
		FloorId = 18,
		RoomGeneration = 1,
		Position = v3(0, 0, 0),
		AttackRange = 14,
		State = "MOVE_TO_TARGET",
		TargetNetId = 55,
	}
	local mob = {
		NetId = 55,
		FloorId = 18,
		RoomGeneration = 1,
		EntityGeneration = 3,
		IsAlive = true,
		Position = v3(20, 0, 0),
	}

	-- First UNREACHABLE outcome for a ranged hero finds an alternative attack position within AttackRange
	local firstOutcome = SquadMovement.HandleCombatMoveOutcome(owner, hero, mob, { Status = "UNREACHABLE" }, 10.0, {
		ExcludeSeconds = 5.0,
		PlaceOnGround = function(base, off) return base + off end,
		CanAttack = function(from, to) return dist(from, to) <= 14 end,
		CanShortcut = function() return true end,
	})
	assert(firstOutcome.Action == "RETRY_ALTERNATIVE" and firstOutcome.Goal ~= nil, "Did not attempt alternative attack position first")
	assert(hero.AlternativeAttackGoal ~= nil and hero.TargetNetId == 55, "Cleared target prematurely before trying alternative attack position")

	-- Second UNREACHABLE outcome on the same target generation rejects the target for ExcludeSeconds
	local secondOutcome = SquadMovement.HandleCombatMoveOutcome(owner, hero, mob, { Status = "UNREACHABLE" }, 11.0, {
		ExcludeSeconds = 5.0,
		PlaceOnGround = function(base, off) return base + off end,
		CanAttack = function(from, to) return dist(from, to) <= 14 end,
		CanShortcut = function() return true end,
	})
	assert(secondOutcome.Action == "REJECTED", "Did not reject target after alternative attack position also failed")
	assert(hero.TargetNetId == nil and hero.State == "FOLLOW_MASTER", "Rejected target did not return hero to FOLLOW_MASTER")
	local rej = hero.NavigationRejectedTargets and hero.NavigationRejectedTargets[55]
	assert(rej ~= nil and rej.Until == 16.0 and rej.Generation == 3, "Generation-scoped target exclusion not recorded")
	SquadMovement.Reset(owner)
end)

test("Assigned squad on diagonal ramp stays committed to current camp until cleared when both end camps spawn", function()
	local owner = {}
	SquadMovement.Reset(owner)
	local layout = Layout.Get(1)
	local origin = v3(0, 0, 0)
	local basin = layout.Platforms.Basin
	local west = layout.Platforms.WestGallery
	local basinPos = v3(basin.X, basin.Y, basin.Z)

	-- 5 heroes spread along the Basin_WestGallery diagonal ramp
	local link
	for _, l in ipairs(layout.Links) do
		if l.From == "Basin" and l.To == "WestGallery" then
			link = l
			break
		end
	end
	assert(link ~= nil, "Missing Basin_WestGallery ramp")
	local rampA = v3(link.AX, link.AY, link.AZ)
	local rampB = v3(link.BX, link.BY, link.BZ)

	local heroes = {}
	for slot = 1, 5 do
		local t = 0.85 - (slot - 1) * 0.18
		heroes[slot] = {
			NetId = slot,
			SlotIndex = slot,
			FloorId = 1,
			RoomGeneration = 1,
			Position = rampA:Lerp(rampB, t),
			CurrentHP = 100,
			State = "MOVE_TO_TARGET",
			MoveSpeed = 20,
		}
	end

	-- Camp at WestGallery (top of ramp) has 2 mobs; Camp at BasinWest (bottom of ramp) spawns 2 mobs
	local mobUpper1 = { NetId = 201, FloorId = 1, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, CampId = "CAMP_WEST_GALLERY", Position = v3(west.X, west.Y, west.Z) }
	local mobUpper2 = { NetId = 202, FloorId = 1, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, CampId = "CAMP_WEST_GALLERY", Position = v3(west.X - 12, west.Y, west.Z - 10) }
	local mobLower1 = { NetId = 101, FloorId = 1, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, CampId = "CAMP_BASIN_WEST", Position = v3(basin.X - 60, basin.Y, basin.Z - 10) }
	local mobLower2 = { NetId = 102, FloorId = 1, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, CampId = "CAMP_BASIN_WEST", Position = v3(basin.X - 70, basin.Y, basin.Z) }

	-- Initially only upper camp is alive; squad commits to CAMP_WEST_GALLERY (201)
	local mobs = { [201] = mobUpper1, [202] = mobUpper2 }
	local sel1 = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 1,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.0,
	})
	assert(sel1.ObjectiveNetId == 201 and sel1.ObjectiveCampId == "CAMP_WEST_GALLERY", "Did not lock upper camp")

	-- Now lower camp spawns behind the squad while trailing heroes (slots 3, 4, 5) are still on the lower ramp closer to lower camp,
	-- and mobUpper1 dies. Squad must NOT flip to CAMP_BASIN_WEST while mobUpper2 in CAMP_WEST_GALLERY is still alive!
	mobs[101] = mobLower1
	mobs[102] = mobLower2
	mobUpper1.IsAlive = false

	local sel2 = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 1,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.2,
	})
	assert(sel2.ObjectiveNetId == 202 and sel2.ObjectiveCampId == "CAMP_WEST_GALLERY" and sel2.Retained == true, "Squad flipped to lower camp before finishing committed upper camp")

	-- Assist list only contains mobs from the committed camp, never mixing camps
	heroes[5].TargetNetId = 101 -- even if a trailing hero had a stale target id from the other camp
	local assist = SquadMovement.BuildAssignedAssistList(owner, heroes[1], heroes)
	for _, id in ipairs(assist) do
		assert(id == 202, "Assist list leaked target from uncommitted camp: " .. tostring(id))
	end

	-- Once the entire upper camp is cleared, squad cleanly transitions to CAMP_BASIN_WEST
	mobUpper2.IsAlive = false
	local sel3 = SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = 1,
		RoomGeneration = 1,
		Origin = origin,
		DefaultSpawnPosition = basinPos,
		Heroes = heroes,
		Mobs = mobs,
		Now = 1.4,
	})
	assert(sel3.ObjectiveCampId == "CAMP_BASIN_WEST" and (sel3.ObjectiveNetId == 101 or sel3.ObjectiveNetId == 102), "Squad did not transition to lower camp after upper camp cleared")
	SquadMovement.Reset(owner)
end)

test("Assigned squad patrols camps in tour order, skips empty camps and walks on while the floor is clear", function()
	local owner = {}
	SquadMovement.Reset(owner)
	local floorId = 18
	local origin = v3(0, 0, 0)
	local layout = Layout.Get(3, floorId)
	local basin = layout.Platforms.Basin
	local basinPos = v3(basin.X, basin.Y, basin.Z)

	local order = SquadMovement.PatrolOrder(floorId, origin, basinPos)
	assert(#order >= 4, "Patrol tour needs at least four camps on floor 18, got " .. #order)
	local nearest = math.huge
	for _, stop in ipairs(order) do
		assert(stop.CampId ~= "CAMP_APEX_SANCTUM", "Patrol tour includes the boss summon point")
		nearest = math.min(nearest, flatDist(stop.Position, basinPos))
	end
	assert(math.abs(flatDist(order[1].Position, basinPos) - nearest) < 0.01, "Patrol tour does not start at the camp nearest the arrival")

	local heroes = {}
	for slot = 1, 3 do
		heroes[slot] = { NetId = slot, SlotIndex = slot, FloorId = floorId, RoomGeneration = 1, Position = basinPos + v3(slot, 0, 0), CurrentHP = 100, State = "FOLLOW_MASTER", MoveSpeed = 20 }
	end
	local function mob(netId, stop, dx)
		return { NetId = netId, FloorId = floorId, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, CampId = stop.CampId, Position = stop.Position + v3(dx, 0, 0) }
	end
	local first1, first2 = mob(301, order[1], 0), mob(302, order[1], 4)
	local third = mob(303, order[3], 0)
	local mobs = { [301] = first1, [302] = first2, [303] = third }
	local clock = 1.0
	local function select()
		clock += 0.2
		return SquadMovement.SelectAssignedAnchor(owner, {
			FloorId = floorId, RoomGeneration = 1, Origin = origin, DefaultSpawnPosition = basinPos,
			Heroes = heroes, Mobs = mobs, Now = clock,
		})
	end

	local sel = select()
	assert(sel.ObjectiveCampId == order[1].CampId and sel.PatrolCampId == order[1].CampId, "Patrol did not start with the first camp of the tour")

	first1.IsAlive = false
	sel = select()
	assert(sel.ObjectiveNetId == 302 and sel.Retained, "Patrol left its camp before clearing it")

	-- The second camp has nobody alive: the patrol skips it for the third.
	first2.IsAlive = false
	sel = select()
	assert(sel.ObjectiveNetId == 303 and sel.PatrolCampId == order[3].CampId, "Patrol did not skip the empty camp for the next live one")

	-- Floor clear: hold the route at the current stop until the squad gets there, then walk on.
	third.IsAlive = false
	sel = select()
	assert(sel.ObjectiveNetId == nil and sel.PatrolCampId == order[3].CampId, "Idle patrol did not head for its current stop")
	assert(flatDist(sel.RegroupAnchor, order[3].Position) < 0.01, "Idle patrol regroup anchor is not the camp")
	for _, h in ipairs(heroes) do
		h.Position = order[3].Position
	end
	sel = select()
	assert(sel.ObjectiveNetId == nil and sel.PatrolCampId == order[4].CampId, "Patrol did not walk on after reaching a cleared camp")

	-- A mob the connector graph cannot route to is still hunted rather than skipped.
	local stray = { NetId = 401, FloorId = floorId, RoomGeneration = 1, EntityGeneration = 1, IsAlive = true, Position = v3(5000, 900, 5000) }
	mobs = { [401] = stray }
	sel = select()
	assert(sel.ObjectiveNetId == 401, "Off-graph mob was ignored by the assigned squad")
	SquadMovement.Reset(owner)
end)

print(string.format("Squad movement tests: %d passed", passed))
