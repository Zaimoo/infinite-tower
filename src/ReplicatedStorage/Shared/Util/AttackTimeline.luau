--!strict
-- Pure authority: no timers, remotes, markers, or client-owned damage.
-- `definition` (the kit move) still supplies DamageMultiplier; timings and shape come from the action.
local A={}
function A.Same(a: any,b: any): boolean
	return a~=nil and b~=nil and a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration
end
function A.Identity(e: any): any
	return {NetId=e.NetId,EntityGeneration=e.EntityGeneration,FloorId=e.FloorId,RoomGeneration=e.RoomGeneration}
end
function A.Matches(e: any,id: any): boolean
	return A.Same(e,id) and e.NetId==id.NetId and e.EntityGeneration==id.EntityGeneration
end
function A.Alive(e: any): boolean
	return e~=nil and e.CurrentHP>0 and e.IsAlive~=false and e.State~="COMA"
end
local function distance(a,b)
	local x,z=a.X-b.X,a.Z-b.Z;return math.sqrt(x*x+z*z)
end
local function segmentDistance(p,a,b)
	local vx,vz=b.X-a.X,b.Z-a.Z
	local wx,wz=p.X-a.X,p.Z-a.Z
	local len2=vx*vx+vz*vz
	if len2<.0001 then return distance(p,a) end
	local t=math.clamp((wx*vx+wz*vz)/len2,0,1)
	local dx,dz=p.X-(a.X+t*vx),p.Z-(a.Z+t*vz)
	return math.sqrt(dx*dx+dz*dz)
end
-- Each action carries its own timings and shape, copied from the kit at Start, so a cast can differ from the shared
-- definition (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md Step 4). `overrides` (optional):
--   WindupSeconds: the wind-up for this cast (Step 6 shortens it with depth); otherwise the kit's.
--   WindupScale:   multiplies the wind-up (after WindupSeconds).
--   LockLeadSeconds: Step 5 telegraph lock (CombatTuning TelegraphLockLead). A TARGET_DISC's centre and an ARC's facing
--                    follow the target until this long before impact (LockAt), then freeze. 0 or nil: fixed at Start.
-- Flight time (ImpactOffsetSeconds - WindupSeconds) is kept, so the impact moves with the wind-up.
function A.Start(actor: any,target: any,definition: any,now: number,overrides: any?): any
	assert(A.Alive(actor) and A.Alive(target) and A.Same(actor,target))
	actor.ActionCounter=(actor.ActionCounter or 0)+1
	assert(actor.ActionCounter<4294967296,"Action identity exhausted")
	local aim=definition.Shape=="SELF_DISC" and actor.Position or target.Position
	local windup,impact=definition.WindupSeconds,definition.ImpactOffsetSeconds
	if overrides and windup then
		local w=(overrides.WindupSeconds or windup)*(overrides.WindupScale or 1)
		assert(w==w and w>=0,"Invalid wind-up override")
		impact+=w-windup;windup=w
	end
	return {Actor=A.Identity(actor),Target=A.Identity(target),ActionSequence=actor.ActionCounter,
		EnemyId=actor.EnemyId,AttackId=definition.Id,AnimationKey=definition.AnimationKey,
		StartServerTime=now,WindupSeconds=windup,TravelSeconds=definition.TravelSeconds or 0,
		ImpactOffsetSeconds=impact,RecoverySeconds=definition.RecoverySeconds,
		MaxLatenessSeconds=definition.MaxLatenessSeconds,
		Origin=actor.Position,Aim=aim,Yaw=actor.Yaw,Shape=definition.Shape,Range=definition.Range,
		Radius=definition.Radius,HalfArcCos=definition.HalfArcCos,Status="WINDUP",Impacted=false,Hits={},
		LockAt=A.LockAt(definition.Shape,now,impact,overrides and overrides.LockLeadSeconds),Locked=false}
end
-- When a tracking telegraph locks, or nil when it is fixed from the start (other shapes, no lead, or a lead as long
-- as the whole cast).
function A.LockAt(shape: string,now: number,impactOffset: number,lead: number?): number?
	if not lead or lead~=lead or lead<=0 or (shape~="TARGET_DISC" and shape~="ARC") or impactOffset-lead<=0 then return nil end
	return now+impactOffset-lead
end
-- Re-aims a tracking telegraph at its target: a disc's centre moves under it, an arc (and the caster) turns to face it.
function A.Track(action: any,actor: any,target: any)
	local dx,dz=target.Position.X-action.Origin.X,target.Position.Z-action.Origin.Z
	if action.Shape=="TARGET_DISC" then action.Aim=target.Position end
	if dx*dx+dz*dz>.0001 then action.Yaw=math.atan2(-dx,-dz);actor.Yaw=action.Yaw end
end
function A.Cancel(action: any,reason: string): boolean
	if action.Status=="CANCELED" or action.Status=="COMPLETE" then return false end
	action.Status="CANCELED";action.CancelReason=reason;return true
end
function A.Contains(action: any,actor: any,target: any,definition: any): boolean
	if not A.Alive(target) or not A.Same(actor,target) or not A.Matches(actor,action.Actor) then return false end
	if math.abs(actor.Position.Y-target.Position.Y)>11 then return false end
	if action.Shape=="ARC" then
		local d=distance(action.Origin,target.Position)
		if d>action.Range then return false end
		if d<.01 then return true end
		local dot=((target.Position.X-action.Origin.X)*-math.sin(action.Yaw)+(target.Position.Z-action.Origin.Z)*-math.cos(action.Yaw))/d
		return dot>=(action.HalfArcCos or definition.HalfArcCos)
	elseif action.Shape=="PROJECTILE" then
		return segmentDistance(target.Position,action.Origin,action.Aim)<=action.Radius
	end
	return distance(action.Aim,target.Position)<=action.Radius
end
-- Calls can be repeated or skipped. An action never applies an impact twice.
-- Long stalls cancel rather than delivering an untelegraphed catch-up hit.
function A.Step(action: any,actor: any,target: any,definition: any,now: number,safe: any,candidates: any,hit: any): string?
	if action.Status=="CANCELED" or action.Status=="COMPLETE" then return nil end
	if not A.Alive(actor) or not A.Matches(actor,action.Actor) or not A.Alive(target)
		or not A.Matches(target,action.Target) or not A.Same(actor,target) or safe(actor) or safe(target) then
		A.Cancel(action,"INVALID_IDENTITY_OR_SAFETY");return "CANCEL"
	end
	-- A tracking telegraph follows its target until LockAt, then freezes; the step that freezes it returns "LOCK"
	-- (once) unless the impact lands in the same step.
	local locked=false
	if action.LockAt and not action.Locked then
		A.Track(action,actor,target)
		if now>=action.LockAt then action.Locked=true;locked=true end
	end
	local elapsed,impactAt=now-action.StartServerTime,action.ImpactOffsetSeconds
	if not action.Impacted and elapsed>=impactAt then
		if elapsed-impactAt>(action.MaxLatenessSeconds or definition.MaxLatenessSeconds) then A.Cancel(action,"MISSED_IMPACT_DEADLINE");return "CANCEL" end
		action.Impacted=true;action.Status="RECOVERY"
		for _,victim in candidates do
			local key=tostring(victim.NetId)..":"..tostring(victim.EntityGeneration)
			if not action.Hits[key] and not safe(victim) and A.Contains(action,actor,victim,definition) then
				action.Hits[key]=true;hit(victim,definition.DamageMultiplier,action)
			end
		end
		return "IMPACT"
	end
	if elapsed>=impactAt+action.RecoverySeconds then action.Status="COMPLETE";return "COMPLETE" end
	return if locked then "LOCK" else nil
end
return table.freeze(A)
