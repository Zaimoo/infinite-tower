--!strict
-- Session-only shared room/travel authority. All commits and adapter calls are non-yielding.
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local RunService=game:GetService("RunService")
local Http=game:GetService("HttpService")
local Protocol=require(RS.Shared.Util.TowerProtocol)
local Policy=require(RS.Shared.Util.TowerRequestPolicy)
local DispatchLedger=require(RS.Shared.Util.DispatchLedger)
local Builder=require(script.Parent.TowerRoomBuilder)
local HubLayout=require(RS.Shared.Config.HubLayout)
local TowerFloorConfig=require(RS.Shared.Config.TowerFloorConfig)
local FortressTreeConfig=require(RS.Shared.Config.FortressTreeConfig)
local Service={}
Service.SessionId=Http:GenerateGUID(false):gsub("-",""):lower()
Service.Encounters={} -- retained across geometry retirement; Part 3 owns combat/reward contents
local states: {[Player]:any}={}
local rooms: {[number]:any}={}
local ROOM_BUILD_SECONDS=30 -- longest a floor build may run before a request waiting on it is refused
local READY_SECONDS=8 -- after the room exists, how long the client has to stream it in and answer READY
local generations: {[number]:number}={}
local adapters: {[string]:any}={}
local roomBuilders: {[number]:(number,number)->any}={} -- off-grid locations keyed by room id (the raid arena): their own places, never tower floors
local presenceRevision=0
local started=false
local remotes: any
local function remoteFolder(): any
	local root=RS:WaitForChild("Remotes")
	local f=root:FindFirstChild("TowerRemotes") or Instance.new("Folder");f.Name="TowerRemotes";f.Parent=root
	for _,name in {"Request","Response","Context","Ready","Presence","TowerEntityState","TowerAction","TowerSnapshot","OpenSelector","FloorProgress","SquadDefeated","SquadStatus","SquadLedger","LootContested","DuelState","RunState","RunSummary","GuideMoment","EventTravel"} do
		if not f:FindFirstChild(name) then local e=Instance.new(name=="TowerSnapshot" and "UnreliableRemoteEvent" or "RemoteEvent");e.Name=name;e.Parent=f end
	end
	return f
end
local function getRemotes(): any
	if not remotes then
		remotes = remoteFolder()
	end
	return remotes
end
local function createState(player: Player): any
	local s=states[player]
	if not s then
		s={FloorId=0,RoomGeneration=1,LocationRevision=0,SquadRevision=0,CharacterGeneration=0,ViewEpoch=1,
			SquadFloorId=0,SquadRoomGeneration=1,SquadSize=0,Subscribed=false,SpectatingSquad=false,Ledger={},Order={},Tokens=4,TokenAt=os.clock(),ControlTokens=4,ControlAt=os.clock(),BankArmed=false}
		states[player]=s
	end
	return s
end
function Service.GetState(player: Player): any return createState(player) end
-- The sent squad's ledger (DispatchLedger): one per assignment, added to where each reward is credited, sent to the
-- owner at most once a second, and sent a last time, marked ended, when the assignment ends.
local function sendLedger(player: Player,s: any)
	local ledger=s.SquadLedger
	if not ledger then return end
	s.LedgerSentAt=os.clock()
	getRemotes().SquadLedger:FireClient(player,DispatchLedger.Snapshot(ledger,os.clock()))
end
local function startLedger(s: any,floorId: number)
	s.AssignmentSeq=(s.AssignmentSeq or 0)+1
	s.SquadLedger=DispatchLedger.New(s.AssignmentSeq,floorId,os.clock())
end
local function endLedger(player: Player,s: any,reason: string)
	local ledger=s.SquadLedger
	if not ledger then return end
	DispatchLedger.Finish(ledger,reason,os.clock())
	sendLedger(player,s)
	s.SquadLedger=nil
	local line=DispatchLedger.ReceiptLine(DispatchLedger.Snapshot(ledger,os.clock()))
	local dm=_G.DataManager
	if line~="" and dm and dm.SendToast and player.Parent==Players then
		dm.SendToast(player,string.format("Squad back from Floor %d|%s",ledger.FloorId,line),"SUCCESS")
	end
end
-- Called right after a reward is credited to `player` for something on `floorId` (a kill, a boss, Hero XP, a banked
-- relic). Counts only while the player's squad is assigned to that floor, whether or not the Master is there.
function Service.RecordSquadLoot(player: Player,floorId: number?,kind: string,amount: number?)
	local s=states[player]
	if not s or floorId==nil or s.SquadAssignment~=floorId then return end
	local ledger=s.SquadLedger
	if not ledger or ledger.FloorId~=floorId or not DispatchLedger.Add(ledger,kind,amount) then return end
	if s.LedgerFlushQueued then return end
	-- Coalesce: everything credited this tick (a kill pays Gold, Gems, Pass XP...) goes out in one update.
	s.LedgerFlushQueued=true
	task.delay(math.max(0,(s.LedgerSentAt or -math.huge)+DispatchLedger.SEND_INTERVAL-os.clock()),function()
		s.LedgerFlushQueued=false
		if states[player]==s and s.SquadLedger==ledger then sendLedger(player,s) end
	end)
end
function Service.GetRoom(id: number): any return rooms[id] end
function Service.IsTransitioning(player: Player): boolean local s=states[player];return s~=nil and s.Pending~=nil end
-- Masters whose view is on this floor (at least 1); drives camp scaling in the encounter runtime.
function Service.MastersOnFloor(id: number): number local n=0;for player,s in pairs(states) do if player.Parent==Players and (s.FloorId==id or (s.SpectatingSquad and s.SquadFloorId==id)) then n+=1 end end;return math.max(1,n) end
function Service.RegisterAdapter(name: string,adapter: any) adapters[name]=adapter end
function Service.RegisterRoomBuilder(id: number,build: (number,number)->any) roomBuilders[id]=build end
function Service.EnsureRoom(id: number): any
	if rooms[id] and rooms[id].Status=="READY" then return rooms[id] end
	-- A build already running (another player, or a raid) is waited for, not started again: a second build
	-- replaced the first room's generation, so the first requester's commit failed ROOM_NOT_READY.
	local building=rooms[id]
	if building and building.Status=="BUILDING" then
		local waitUntil=os.clock()+ROOM_BUILD_SECONDS
		while rooms[id]==building and building.Status=="BUILDING" and os.clock()<waitUntil do task.wait(0.1) end
		local room=rooms[id]
		if room and room.Status=="READY" then return room end
		error("Room build did not finish: "..tostring(room and room.Error or "timed out"))
	end
	assert(Protocol.Integer(id,1,50) or roomBuilders[id]~=nil,"Invalid room")
	local gen=(generations[id] or 0)+1;generations[id]=gen
	rooms[id]={FloorId=id,RoomGeneration=gen,Status="BUILDING",Reservations=0}
	local ok,room=pcall(roomBuilders[id] or Builder.Build,id,gen)
	if not ok then rooms[id].Status="FAILED";rooms[id].Error=tostring(room);error(room) end
	room.Status="READY";room.Reservations=0;room.EmptySince=os.clock();rooms[id]=room
	Service.Encounters[id]=Service.Encounters[id] or {Seed=id,BossGeneration=0,PayoutClaims={},EncountersEnabled=false}
	return room
end
local function getViewFloor(s: any): (number, number)
	if s.SpectatingSquad and s.SquadAssignment ~= nil and s.SquadSize > 0 then
		return s.SquadFloorId, s.SquadRoomGeneration
	end
	return s.FloorId, s.RoomGeneration
end
local function playerViewMatches(s: any, context: any): boolean
	if not context or context.FloorId == nil then return false end
	local vf, vg = getViewFloor(s)
	return vf == context.FloorId and (context.RoomGeneration == nil or vg == context.RoomGeneration)
end
function Service.Context(player: Player): any
	local s=createState(player)
	local vf, vg = getViewFloor(s)
	local r=rooms[vf] or rooms[0]
	return {ContractVersion=1,ServerSessionId=Service.SessionId,FloorId=vf,RoomGeneration=vg,ViewEpoch=s.ViewEpoch,
		CharacterGeneration=s.CharacterGeneration,LocationRevision=s.LocationRevision,Origin=r.Origin,Bounds=r.Bounds,Arrival=r.Arrival,
		MasterFloorId=s.FloorId,SquadFloorId=s.SquadFloorId,SpectatingSquad=s.SpectatingSquad}
end
function Service.Same(a: any,b: any): boolean
	return a~=nil and b~=nil and a.FloorId~=nil and a.FloorId==b.FloorId and a.RoomGeneration==b.RoomGeneration
end
function Service.ContextAt(position: Vector3): any?
	for id,r in pairs(rooms) do
		if r.Status=="READY" and Protocol.InBounds(position,r.Origin,r.Bounds) then return {FloorId=id,RoomGeneration=r.RoomGeneration} end
	end
	return nil
end
-- Shared read-only "no zone" answer: GetSafety runs per hero per sim tick, and a fresh {} each miss
-- was pure garbage. Callers only read flags from it (zones themselves are shared room data too).
local NO_ZONE=table.freeze({})
function Service.GetSafety(context: any,position: Vector3): any
	local r=context and rooms[context.FloorId]
	if not r or r.RoomGeneration~=context.RoomGeneration then return NO_ZONE end
	for _,z in r.Zones do if Protocol.InZone(position,r.Origin,z) then return z end end
	return NO_ZONE
end
function Service.GroundDrop(context: any,position: Vector3,halfHeight: number): Vector3
	local r=assert(rooms[context.FloorId],"Drop room absent")
	local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Include;params.IgnoreWater=true
	params.FilterDescendantsInstances=r.Model and {r.Model,workspace.Terrain} or {workspace.BaseOverhaulGeometry,workspace.WaitingRoomPlots}
	local hit=workspace:Raycast(position+Vector3.new(0,8,0),Vector3.new(0,-64,0),params)
	if hit and hit.Normal.Y>.65 and Protocol.InBounds(hit.Position,r.Origin,r.Bounds) then return hit.Position+Vector3.new(0,halfHeight+.2,0) end
	return r.Arrival.Position+Vector3.new(0,halfHeight-3,0)
end
function Service.BroadcastAt(remote: any,context: any,...: any)
	for player,s in pairs(states) do if player.Parent==Players and playerViewMatches(s,context) then remote:FireClient(player,Service.Context(player),...) end end
end
function Service.GetPresence(player: Player): any
	local floors={}
	for id=0,50 do floors[id+1]={FloorId=id,Visitors={},Squads={}} end
	for p,s in pairs(states) do
		if p.Parent==Players then
			local who={UserId=p.UserId,Username=p.Name,DisplayName=p.DisplayName}
			local here=floors[s.FloorId+1] -- nil in the raid arena: it is not a tower floor
			if here then table.insert(here.Visitors,who) end
			local squadAt=floors[s.SquadFloorId+1]
			if s.SquadSize>0 and squadAt then local q=table.clone(who);q.RosterSize=s.SquadSize;q.SquadRevision=s.SquadRevision;table.insert(squadAt.Squads,q) end
		end
	end
	local s=createState(player)
	return {ContractVersion=1,ServerSessionId=Service.SessionId,PresenceRevision=presenceRevision,Floors=floors,
		Self={PlayerLocation={FloorId=s.FloorId,RoomGeneration=s.RoomGeneration},SquadAssignment=s.SquadAssignment,SquadLedger=if s.SquadLedger then DispatchLedger.Snapshot(s.SquadLedger,os.clock()) else nil,
			SquadContext={FloorId=s.SquadFloorId,RoomGeneration=s.SquadRoomGeneration},CharacterGeneration=s.CharacterGeneration,
			LocationRevision=s.LocationRevision,SquadRevision=s.SquadRevision,PendingRequestId=s.Pending and s.Pending.RequestId}}
end
local function publish()
	presenceRevision+=1
	local r = getRemotes()
	if not r then return end
	for p,s in pairs(states) do if p.Parent==Players and s.Subscribed then r.Presence:FireClient(p,Service.GetPresence(p)) end end
end
local function reply(player: Player,id: string,status: string,err: string?): any
	local s=createState(player)
	local r={ContractVersion=1,RequestId=id,Status=status,ErrorCode=err,LocationRevision=s.LocationRevision,SquadRevision=s.SquadRevision}
	local rem = getRemotes()
	if player.Parent==Players and rem and rem:FindFirstChild("Response") then rem.Response:FireClient(player,r) end
	return r
end
local function saveResult(s: any,id: string,fp: string,result: any)
	s.Ledger[id]={Fingerprint=fp,Result=result,At=os.clock()};table.insert(s.Order,id)
	while #s.Order>64 do s.Ledger[table.remove(s.Order,1)]=nil end
end
local function finish(player: Player,status: string,err: string?)
	local s=states[player];local pending=s and s.Pending;if not pending then return end
	s.Pending=nil
	if pending.Room then pending.Room.Reservations=math.max(0,pending.Room.Reservations-1) end
	if status~="COMMITTED" and pending.View and player.Parent==Players then
		local c=Service.Context(player);c.Stage="ABORT";c.RequestId=pending.RequestId
		local rem = getRemotes()
		if rem and rem:FindFirstChild("Context") then rem.Context:FireClient(player,c) end
	end
	saveResult(s,pending.RequestId,pending.Fingerprint,reply(player,pending.RequestId,status,err));publish()
end
function Service.CancelPending(player: Player,err: string?) finish(player,"CANCELED",err or "CANCELED") end
local function alive(player: Player): (Model?,BasePart?)
	local c=player.Character;local h=c and c:FindFirstChildOfClass("Humanoid");local root=c and c:FindFirstChild("HumanoidRootPart")
	if not h or h.Health<=0 or not root or not root:IsA("BasePart") then return nil,nil end
	return c,root
end
-- Declared before commit, which banks carried cargo on a safe arrival (it used to be declared after it,
-- so that call hit a nil global and rolled every such transfer back).
local function storeCargo(player: Player, location: any?)
	for _,a in pairs(adapters) do if a.StoreCargo then a.StoreCargo(player, location) end end
end
-- Boss-portal landing on the Apex, resolved at travel time (the floor's terrain is not raycastable
-- straight after the build). Each candidate column is probed from well above the Apex down: the first
-- collidable, walkable surface within a few studs of the Apex's height that has standing room above it
-- wins. Surfaces outside that band (a canopy above, the base ground under the platform) and ones under
-- an overhang or inside a prop are passed through. nil when no candidate is standable.
local LANDING_ROOM=Vector3.new(3,6,3)
function Service.ApexArrival(room: any): CFrame?
	local landing=room and room.ApexLanding
	if not landing or not room.Model or not room.Model.Parent then return nil end
	local o=room.Origin
	local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Include;params.IgnoreWater=true;params.RespectCanCollide=true
	params.FilterDescendantsInstances={room.Model,workspace.Terrain}
	local overlap=OverlapParams.new();overlap.FilterType=Enum.RaycastFilterType.Include;overlap.RespectCanCollide=true
	overlap.FilterDescendantsInstances={room.Model}
	local lowY,highY=o.Y+landing.SurfaceY-6,o.Y+landing.SurfaceY+16
	for _,spot in landing.Spots do
		local from=Vector3.new(o.X+spot.X,o.Y+landing.SurfaceY+48,o.Z+spot.Y)
		for _=1,16 do
			local hit=workspace:Raycast(from,Vector3.new(0,lowY-from.Y,0),params)
			if not hit then break end
			local y=hit.Position.Y
			if hit.Normal.Y>=.75 and y<=highY
				and not workspace:Raycast(hit.Position+Vector3.new(0,.2,0),Vector3.new(0,7,0),params)
				and #workspace:GetPartBoundsInBox(CFrame.new(hit.Position+Vector3.new(0,.3+LANDING_ROOM.Y/2,0)),LANDING_ROOM,overlap)==0 then
				local at=hit.Position+Vector3.new(0,3.5,0)
				return CFrame.lookAt(at,Vector3.new(o.X+spot.X,at.Y,o.Z+landing.LookZ))
			end
			-- Step through this surface (a part is not hit again from inside; terrain needs a real step).
			from=hit.Position-Vector3.new(0,if hit.Instance==workspace.Terrain then 2 else .05,0)
			if from.Y<=lowY then break end
		end
	end
	return nil
end
-- estimate: the PREPARE stage only needs a point to stream around, so an unresolved Apex streams at its
-- first spot. The commit resolves again and, with no standable spot, lands at the Sanctuary instead.
local function arrivalFor(room: any, spawnAt: string?, estimate: boolean?): CFrame
	if spawnAt == "APEX" and room then
		local apex=Service.ApexArrival(room)
		if apex then return apex end
		local landing=room.ApexLanding
		if estimate and landing then
			local spot=landing.Spots[1]
			return CFrame.new(room.Origin+Vector3.new(spot.X,landing.SurfaceY+3.5,spot.Y))
		end
		if landing then warn(string.format("[TowerFloorService] Floor %s: no standable Apex landing, using the Sanctuary",tostring(room.FloorId))) end
	end
	return room.Arrival
end
local function commit(player: Player)
	local s=states[player];local p=s and s.Pending;if not p then return end
	local char,root=alive(player)
	if not char or not root or char~=p.Character or s.CharacterGeneration~=p.CharacterGeneration then finish(player,"REJECTED","CHARACTER_NOT_READY");return end
	if s.LocationRevision~=p.LocationRevision or s.SquadRevision~=p.SquadRevision then finish(player,"REJECTED","STALE_REVISION");return end
	local r=p.Room
	if os.clock()>p.Deadline or r.Status~="READY" or rooms[r.FloorId]~=r then finish(player,"REJECTED","ROOM_NOT_READY");return end
	local targetArrival = arrivalFor(r, p.SpawnAt)
	-- The arrival is only where the Master lands, so only a request that moves the Master checks it. A squad-only
	-- ASSIGN places heroes at the floor's basin (CombatSimulation Transfer), and failing it here on the Master's
	-- landing pad rejected sends the player never made ("ASSIGN Floor 7 failed: UNSAFE_ARRIVAL").
	if p.View then
		local hitParams=RaycastParams.new();hitParams.FilterType=Enum.RaycastFilterType.Include;hitParams.IgnoreWater=true
		hitParams.FilterDescendantsInstances=r.Model and {r.Model,workspace.Terrain} or {workspace.BaseOverhaulGeometry}
		local hit=workspace:Raycast(targetArrival.Position,Vector3.new(0,-12,0),hitParams)
		if not hit or hit.Normal.Y<.65 or not Protocol.InBounds(targetArrival.Position,r.Origin,r.Bounds) then finish(player,"REJECTED","UNSAFE_ARRIVAL");return end
	end
	local combat=adapters.Combat
	if not combat then finish(player,"REJECTED","PROFILE_NOT_READY");return end
	if not _G.DataManager or not _G.DataManager.GetProfile(player) then finish(player,"REJECTED","PROFILE_NOT_READY");return end
	local movingSquad=not p.View or s.SquadAssignment==nil or p.RecallSquad
	if not combat.ValidateRoster(player) then finish(player,"REJECTED","ROSTER_CHANGED");return end
	if p.Action=="ASSIGN" and combat.Count(player)==0 then finish(player,"REJECTED","NO_ELIGIBLE_SQUAD");return end
	if p.Action=="RECALL" and s.SquadSize==0 and combat.Count(player)==0 then finish(player,"REJECTED","NO_ELIGIBLE_SQUAD");return end
	if (p.Action=="RECALL" or p.RecallSquad) and not combat.CanRecall(player) then finish(player,"REJECTED","RECALL_COOLDOWN");return end
	if p.RecallSquad and (not s.SquadAssignment or combat.Count(player)==0) then finish(player,"REJECTED","NO_ELIGIBLE_SQUAD");return end
	-- Capture live cargo now. Preparation never snapshots HP, cooldowns, or item state.
	local records={}
	if p.View then
		for _,a in pairs(adapters) do
			local items: { any }? = nil
			if a.CaptureCargoAll then
				items = a.CaptureCargoAll(player)
			elseif a.CaptureCargo then
				local single = a.CaptureCargo(player)
				if single then items = { single } end
			end
			if items then
				for _, record in items do
					if not record.Part or not record.Part.Parent or not record.Weld or not record.Weld.Parent or record.Weld.Part0~=root then finish(player,"REJECTED","CARGO_CHANGED");return end
					table.insert(records,{Ref=record,Position=record.Part.CFrame,FloorId=record.FloorId,RoomGeneration=record.RoomGeneration})
				end
			end
		end
		if #records>FortressTreeConfig.MaxRelicSatchel then finish(player,"REJECTED","CARGO_CHANGED");return end
	end
	local sourceFloor = s.FloorId
	local source=char:GetPivot()
	local squadSnapshot=movingSquad and combat.CaptureSquad(player) or nil
	local arrivalSafe = p.View and Service.GetSafety(r, targetArrival.Position).CanBankCargo == true
	local prevSquadAssignment = s.SquadAssignment
	local prevSquadFloorId = s.SquadFloorId
	local prevSquadRoomGen = s.SquadRoomGeneration
	local prevSquadRevision = s.SquadRevision
	if movingSquad then
		if p.Action == "ASSIGN" then
			s.SquadAssignment = r.FloorId
		elseif p.Action == "RECALL" or p.RecallSquad then
			s.SquadAssignment = nil
		end
	end
	local ok,transferError=pcall(function()
		if p.View then
			char:PivotTo(targetArrival)
			root.AssemblyLinearVelocity=Vector3.zero;root.AssemblyAngularVelocity=Vector3.zero
			if arrivalSafe and #records > 0 then
				if p.ServerInitiated then
					storeCargo(player, r)
					records = {}
				else
					error("CARRYING_RELIC")
				end
			else
				for _,entry in records do
					local item=entry.Ref;item.Part.CFrame=targetArrival*(source:ToObjectSpace(entry.Position))
					item.FloorId=r.FloorId;item.RoomGeneration=r.RoomGeneration
				end
			end
		end
		if movingSquad then
			local isStationRecall = (p.Action == "RECALL" or p.RecallSquad == true) and prevSquadAssignment ~= nil
			combat.Transfer(player, r, isStationRecall, (p.View or p.Action == "RECALL") and root.Position or nil)
		end
	end)
	if not ok then
		warn("Tower transfer rolled back: "..tostring(transferError))
		char:PivotTo(source);for _,entry in records do entry.Ref.Part.CFrame=entry.Position;entry.Ref.FloorId=entry.FloorId;entry.Ref.RoomGeneration=entry.RoomGeneration end
		if squadSnapshot then combat.RestoreSquad(squadSnapshot) end
		if movingSquad then
			s.SquadAssignment = prevSquadAssignment
			s.SquadFloorId = prevSquadFloorId
			s.SquadRoomGeneration = prevSquadRoomGen
			s.SquadRevision = prevSquadRevision
		end
		finish(player,"REJECTED","TRANSFER_FAILED");return
	end
	if p.View or p.Action=="RECALL" then
		s.SpectatingSquad = false
		pcall(function() player.ReplicationFocus = nil end)
	end
	if p.View then
		s.FloorId=r.FloorId;s.RoomGeneration=r.RoomGeneration;s.LocationRevision+=1;s.ViewEpoch=p.ViewEpoch;s.BankArmed=(#records > 0)
		char:SetAttribute("TowerFloorId",s.FloorId)
		-- leaderstats.Floor is the highest floor cleared (DataManager.UpdateSquadPower), not where the Master stands.
	end
	if movingSquad then
		s.SquadFloorId=r.FloorId;s.SquadRoomGeneration=r.RoomGeneration;s.SquadRevision+=1
		endLedger(player, s, if p.Action == "ASSIGN" then "ASSIGN" else "RECALL")
		if p.Action == "ASSIGN" then startLedger(s, r.FloorId) end
	end
	if p.View then
		local c=Service.Context(player);c.Arrival=targetArrival;c.Stage="COMMIT";c.RequestId=p.RequestId
		local rem = getRemotes()
		if rem and rem:FindFirstChild("Context") then rem.Context:FireClient(player,c) end
	end
	combat.BootstrapAll()
	finish(player,"COMMITTED")
	local dm = _G.DataManager
	if p.Action == "ASSIGN" and dm and dm.ReportProgress then
		dm.ReportProgress(player, "SquadStationed", r.FloorId)
	elseif p.View and dm and dm.ReportProgress then
		if p.Action == "VISIT" then
			dm.ReportProgress(player, if roomBuilders[r.FloorId] then "RaidEntered" else "FloorVisited", r.FloorId)
		elseif r.FloorId == 0 and sourceFloor > 0 and sourceFloor <= 50 then
			dm.ReportProgress(player, "TowerReturned", s.SquadAssignment)
		end
	end
end
local function take(s: any,control: boolean): boolean
	local tk,at=control and "ControlTokens" or "Tokens",control and "ControlAt" or "TokenAt"
	local now=os.clock();s[tk]=math.min(4,s[tk]+(now-s[at])*2);s[at]=now
	if s[tk]<1 then return false end;s[tk]-=1;return true
end
local function handleRequest(player: Player,r: any,serverInitiated: boolean?,spawnAt: string?)
	local s=createState(player)
	local trusted = serverInitiated == true
	local targetSpawn = if trusted and spawnAt == "APEX" then "APEX" else nil
	local ok,err=Policy.Validate(r)
	if not ok then if take(s,true) then reply(player,type(r)=="table" and type(r.RequestId)=="string" and r.RequestId:sub(1,64) or "INVALID","REJECTED",err) end;return end
	local fp=Policy.Fingerprint(r)
	for id,v in pairs(s.Ledger) do if os.clock()-v.At>60 then s.Ledger[id]=nil end end
	local stored=s.Ledger[r.RequestId]
	if stored then
		local rem = getRemotes()
		if stored.Fingerprint==fp and rem and rem:FindFirstChild("Response") then rem.Response:FireClient(player,stored.Result) else reply(player,r.RequestId,"REJECTED","REQUEST_ID_CONFLICT") end
		return
	end
	if s.Pending and s.Pending.RequestId==r.RequestId then reply(player,r.RequestId,s.Pending.Fingerprint==fp and "PENDING" or "REJECTED",s.Pending.Fingerprint~=fp and "REQUEST_ID_CONFLICT" or nil);return end
	if not take(s,r.Action=="CANCEL") then reply(player,r.RequestId,"REJECTED","RATE_LIMITED");return end
	local function reject(e: string) saveResult(s,r.RequestId,fp,reply(player,r.RequestId,"REJECTED",e)) end
	if r.Action=="CANCEL" then
		if s.Pending and s.Pending.RequestId==r.CancelRequestId then finish(player,"CANCELED","CANCELED") end
		saveResult(s,r.RequestId,fp,reply(player,r.RequestId,"COMMITTED"));return
	end
	if r.Action=="PRESENCE_SUBSCRIBE" or r.Action=="RESYNC" then
		if os.clock()-(s.LastSubscription or -99)<1 then reject("RATE_LIMITED");return end;s.LastSubscription=os.clock()
		if r.Action=="RESYNC" and not Protocol.Same(r,Service.Context(player)) then reject("STALE_REVISION");return end
		s.Subscribed=true
		local rem = getRemotes()
		if r.Action=="PRESENCE_SUBSCRIBE" and rem and rem:FindFirstChild("Context") then local c=Service.Context(player);c.Stage="COMMIT";c.RequestId=r.RequestId;rem.Context:FireClient(player,c) end
		if rem and rem:FindFirstChild("Presence") then rem.Presence:FireClient(player,Service.GetPresence(player)) end
		if adapters.Combat then adapters.Combat.Bootstrap(player) end
		saveResult(s,r.RequestId,fp,reply(player,r.RequestId,"COMMITTED"));return
	elseif r.Action=="PRESENCE_UNSUBSCRIBE" then s.Subscribed=false;saveResult(s,r.RequestId,fp,reply(player,r.RequestId,"COMMITTED"));return end
	if r.Action == "SPECTATE_SQUAD" then
		if s.SquadSize <= 0 or not s.SquadAssignment then
			reject("NO_SQUAD_ASSIGNED")
			return
		end
		local room = rooms[s.SquadFloorId]
		if not room or room.Status ~= "READY" then
			reject("ROOM_NOT_READY")
			return
		end
		s.SpectatingSquad = true
		s.ViewEpoch += 1
		pcall(function()
			local focusPart = room.ArrivalPart
				or (room.Model and (room.Model:FindFirstChild("Ground") or room.Model.PrimaryPart or room.Model:FindFirstChildWhichIsA("BasePart")))
			if focusPart and focusPart:IsA("BasePart") then
				player.ReplicationFocus = focusPart
			end
		end)
		local rem = getRemotes()
		if rem and rem:FindFirstChild("Context") then
			local c = Service.Context(player)
			c.Stage = "COMMIT"
			c.RequestId = r.RequestId
			rem.Context:FireClient(player, c)
		end
		if adapters.Combat then adapters.Combat.Bootstrap(player) end
		saveResult(s, r.RequestId, fp, reply(player, r.RequestId, "COMMITTED"))
		return
	elseif r.Action == "UNSPECTATE_SQUAD" then
		s.SpectatingSquad = false
		s.ViewEpoch += 1
		pcall(function()
			player.ReplicationFocus = nil
		end)
		local rem = getRemotes()
		if rem and rem:FindFirstChild("Context") then
			local c = Service.Context(player)
			c.Stage = "COMMIT"
			c.RequestId = r.RequestId
			rem.Context:FireClient(player, c)
		end
		if adapters.Combat then adapters.Combat.Bootstrap(player) end
		saveResult(s, r.RequestId, fp, reply(player, r.RequestId, "COMMITTED"))
		return
	end
	if s.Pending then reject("BUSY");return end
	if r.CharacterGeneration~=s.CharacterGeneration or r.ExpectedLocationRevision~=s.LocationRevision or r.ExpectedSquadRevision~=s.SquadRevision then reject("STALE_REVISION");return end
	local char=alive(player)
	if not char then reject("CHARACTER_NOT_READY");return end
	local profile = _G.DataManager and _G.DataManager.GetProfile(player)
	if not profile then reject('PROFILE_NOT_READY');return end
	if r.RecallSquad and (s.FloorId ~= 0 or not s.SquadAssignment) then reject("STALE_REVISION");return end
	local id=r.Action=='HUB' and 0 or r.Action=='RECALL' and s.FloorId or r.FloorId
	-- The raid arena only opens with a one-shot pass that RaidService issues after its own entry checks.
	local raidEntry=r.Action=='VISIT' and roomBuilders[id]~=nil
	if raidEntry then
		if s.RaidPass~=id then reject('INVALID_FLOOR');return end
		s.RaidPass=nil
	end
	-- Active bounty duel: block all tower travel, squad assignment, and recall until the duel resolves.
	if (r.Action=='VISIT' or r.Action=='HUB' or r.Action=='ASSIGN' or r.Action=='RECALL') and adapters.Combat and adapters.Combat.IsInDuel and adapters.Combat.IsInDuel(player) then
		if _G.DataManager and _G.DataManager.SendToast then _G.DataManager.SendToast(player,'Travel sealed|Finish your duel first','WARN') end
		reject('IN_DUEL');return
	end
	-- Phase 6 boss lock: once you have hurt a summoned boss, travel and squad reassignment stay sealed until it dies or your squad wipes.
	if (r.Action=='VISIT' or r.Action=='HUB' or r.Action=='ASSIGN' or r.Action=='RECALL') and adapters.Combat and adapters.Combat.BossLocked then
		local lockedHere = s.FloorId > 0 and adapters.Combat.BossLocked(player, s.FloorId)
		local lockedSquad = (r.Action=='ASSIGN' or r.Action=='RECALL' or r.RecallSquad) and s.SquadFloorId > 0 and adapters.Combat.BossLocked(player, s.SquadFloorId)
		if lockedHere or lockedSquad then
			if _G.DataManager and _G.DataManager.SendToast then _G.DataManager.SendToast(player,'Travel sealed|Defeat the boss first','WARN') end
			reject('BOSS_LOCKED');return
		end
	end
	-- Carried relics cannot be remotely teleport-banked via client TowerRemotes.Request; players must extract at the Sanctuary, a Boss Portal, or drop cargo first.
	if (r.Action=='VISIT' or r.Action=='HUB') and not trusted then
		local carrying = char:GetAttribute('CarryingRelic') ~= nil
		if not carrying then
			for _,a in pairs(adapters) do
				if a.CaptureCargoAll then
					local all = a.CaptureCargoAll(player)
					if all and #all > 0 then carrying = true; break end
				elseif a.CaptureCargo and a.CaptureCargo(player) ~= nil then
					carrying = true; break
				end
			end
		end
		if carrying then
			if _G.DataManager and _G.DataManager.SendToast then _G.DataManager.SendToast(player,'Carrying relic|Bank at the Sanctuary or drop it first','WARN') end
			reject('CARRYING_RELIC');return
		end
	end
	if (r.Action=='VISIT' or r.Action=='ASSIGN') and id > 0 and not raidEntry then
		local bypass = TowerFloorConfig.UnlockAllFloorsForTesting == true
			or (RunService:IsStudio() and workspace:GetAttribute('UnlockAllFloors') == true)
		if not bypass then
			-- Phase 4 onboarding: the Tower, and Floor 5 onward, open through the quest chain.
			local dm=_G.DataManager
			if dm and dm.IsUnlocked then
				local gate=if not dm.IsUnlocked(player,'Tower') then 'Tower' elseif id>=5 and not dm.IsUnlocked(player,'TowerFloor5') then 'TowerFloor5' else nil
				if gate then
					dm.SendToast(player,'Locked|'..dm.LockedMessage(gate, player),'WARN')
					reject('SYSTEM_LOCKED')
					return
				end
			end
		end
		if id > Policy.FloorLimit(r.Action, profile, bypass, TowerFloorConfig.FloorCount) then
			reject(if r.Action == "ASSIGN" then "FLOOR_NOT_CLEARED" else "FLOOR_LOCKED")
			return
		end
	end
	if r.Action=="ASSIGN" and s.SquadAssignment==id and s.SquadSize>0 then saveResult(s,r.RequestId,fp,reply(player,r.RequestId,"COMMITTED"));return end
	local p={RequestId=r.RequestId,Fingerprint=fp,Action=r.Action,RecallSquad=r.RecallSquad,View=r.Action=="VISIT" or r.Action=="HUB",ServerInitiated=trusted,SpawnAt=targetSpawn,Character=char,
		CharacterGeneration=s.CharacterGeneration,LocationRevision=s.LocationRevision,SquadRevision=s.SquadRevision,Deadline=os.clock()+READY_SECONDS,ViewEpoch=s.ViewEpoch+1}
	s.Pending=p;reply(player,r.RequestId,"PENDING");publish()
	-- A build that never returns must not leave the request pending for ever (the client waits on it).
	task.delay(ROOM_BUILD_SECONDS,function() if states[player] and states[player].Pending==p and not p.Room then finish(player,"REJECTED","ROOM_NOT_READY") end end)
	local success,room=pcall(function() return id==0 and rooms[0] or Service.EnsureRoom(id) end)
	if states[player]==nil or states[player].Pending~=p then return end -- finished meanwhile (timeout, cancel, leave)
	if not success then warn("Tower room build: "..tostring(room));finish(player,"REJECTED","ROOM_NOT_READY");return end
	p.Room=room;room.Reservations+=1
	p.Deadline=os.clock()+READY_SECONDS -- the ready window starts once the room exists, not before the build
	if not p.View then commit(player);return end
	p.Token=Http:GenerateGUID(false)
	local c={ContractVersion=1,RequestId=p.RequestId,Stage="PREPARE",ServerSessionId=Service.SessionId,FloorId=id,RoomGeneration=room.RoomGeneration,
		ViewEpoch=p.ViewEpoch,CharacterGeneration=s.CharacterGeneration,Origin=room.Origin,Bounds=room.Bounds,Arrival=arrivalFor(room,p.SpawnAt,true),
		ReadyToken=p.Token,ReadyDeadline=workspace:GetServerTimeNow()+math.max(0,p.Deadline-os.clock()),LocationRevision=s.LocationRevision}
	local rem = getRemotes()
	if rem and rem:FindFirstChild("Context") then rem.Context:FireClient(player,c) end
	task.delay(math.max(0,p.Deadline-os.clock()),function() if states[player] and states[player].Pending==p then finish(player,"REJECTED","READY_TIMEOUT") end end)
end
-- Every request gets an answer: an error in a handler (a system it calls threw) rejects it instead of
-- leaving the client on "Pending" with travel blocked (the onboarding Floor 1 hang).
function Service.Request(player: Player,r: any,serverInitiated: boolean?,spawnAt: string?)
	local ok,err=pcall(handleRequest,player,r,serverInitiated,spawnAt)
	if ok then return end
	warn("[TowerFloorService] request failed: "..tostring(err))
	local s=states[player]
	local id=type(r)=="table" and type(r.RequestId)=="string" and r.RequestId:sub(1,64) or nil
	if s and s.Pending and s.Pending.RequestId==id then finish(player,"REJECTED","SERVER_ERROR")
	elseif id then reply(player,id,"REJECTED","SERVER_ERROR") end
end
function Service.Ready(player: Player,r: any)
	local s=states[player];if not s or not take(s,true) or type(r)~="table" then return end
	for k in pairs(r) do if not ({ContractVersion=true,RequestId=true,ReadyToken=true,ViewEpoch=true,CharacterGeneration=true,Result=true})[k] then return end end
	local p=s.Pending
	if not p or not p.View or r.ContractVersion~=1 or r.RequestId~=p.RequestId or r.ReadyToken~=p.Token or r.ViewEpoch~=p.ViewEpoch or r.CharacterGeneration~=p.CharacterGeneration then return end
	if r.Result=="READY" then commit(player) elseif r.Result=="FAILED" then finish(player,"REJECTED","STREAMING_FAILED") end
end
function Service.VisitFloor(player: Player,id: number,request: any?,allowCargoBank: boolean?,spawnAt: string?)
	local s=createState(player)
	local req = request or {ContractVersion=1,RequestId=Http:GenerateGUID(false),Action="VISIT",FloorId=id,CharacterGeneration=s.CharacterGeneration,ExpectedLocationRevision=s.LocationRevision,ExpectedSquadRevision=s.SquadRevision}
	req.Action="VISIT";req.FloorId=id;Service.Request(player,req,allowCargoBank == true,spawnAt)
end
function Service.ReturnToHub(player: Player,request: any?,allowCargoBank: boolean?)
	local s=createState(player)
	local req = request or {ContractVersion=1,RequestId=Http:GenerateGUID(false),Action="HUB",CharacterGeneration=s.CharacterGeneration,ExpectedLocationRevision=s.LocationRevision,ExpectedSquadRevision=s.SquadRevision}
	req.Action="HUB";Service.Request(player,req,allowCargoBank == true)
end
function Service.AssignSquad(player: Player,id: number,request: any?)
	local s=createState(player)
	local req = request or {ContractVersion=1,RequestId=Http:GenerateGUID(false),Action="ASSIGN",FloorId=id,CharacterGeneration=s.CharacterGeneration,ExpectedLocationRevision=s.LocationRevision,ExpectedSquadRevision=s.SquadRevision}
	req.Action="ASSIGN";req.FloorId=id;Service.Request(player,req)
end
function Service.Recall(player: Player,request: any?)
	local s=createState(player)
	Service.Request(player,request or {ContractVersion=1,RequestId=Http:GenerateGUID(false),Action="RECALL",CharacterGeneration=s.CharacterGeneration,
		ExpectedLocationRevision=s.LocationRevision,ExpectedSquadRevision=s.SquadRevision})
end
-- Raid entry (RaidService): the arena is its own location, reached only through the Raid Portal. Drop any tower
-- assignment so the squad travels with its Master, then hop into the arena room with a one-shot pass.
function Service.EnterRaidArena(player: Player,id: number): boolean
	local s=createState(player)
	if s.Pending or not roomBuilders[id] then return false end
	if s.SquadAssignment~=nil then s.SquadAssignment=nil;s.SpectatingSquad=false;pcall(function() player.ReplicationFocus=nil end) end
	endLedger(player,s,"RAID")
	s.RaidPass=id
	Service.VisitFloor(player,id)
	return true
end
function Service.RosterChanged(player: Player,size: number)
	local s=createState(player);Service.CancelPending(player,"ROSTER_CHANGED");s.SquadSize=size;s.SquadRevision+=1
	if size==0 then
		s.SquadAssignment=nil;s.SquadFloorId=s.FloorId;s.SquadRoomGeneration=s.RoomGeneration
		endLedger(player,s,"EMPTY")
		s.SpectatingSquad=false;pcall(function() player.ReplicationFocus=nil end)
	end
	publish()
end
function Service.RecallWipedSquad(player: Player)
	local s=createState(player);Service.CancelPending(player,"SQUAD_WIPED")
	s.SquadAssignment=nil
	endLedger(player,s,"WIPED")
	s.SpectatingSquad=false;pcall(function() player.ReplicationFocus=nil end)
	local targetRoom=rooms[s.FloorId] or rooms[0]
	if adapters.Combat and targetRoom then
		adapters.Combat.Transfer(player,targetRoom,false,player.Character and player.Character:GetPivot().Position)
		s.SquadFloorId=targetRoom.FloorId;s.SquadRoomGeneration=targetRoom.RoomGeneration;s.SquadRevision+=1
		adapters.Combat.BootstrapAll()
	end
	publish()
end
function Service.CommitRespawn(player: Player)
	local s=createState(player);Service.CancelPending(player,"CHARACTER_CHANGED")
	s.FloorId=0;s.RoomGeneration=1;s.LocationRevision+=1;s.ViewEpoch+=1;s.BankArmed=false
	s.SpectatingSquad=false;pcall(function() player.ReplicationFocus=nil end)
	if player.Character then player.Character:SetAttribute("TowerFloorId",0) end
	if not s.SquadAssignment and adapters.Combat then adapters.Combat.Transfer(player,rooms[0],false,player.Character and player.Character:GetPivot().Position);s.SquadFloorId=0;s.SquadRoomGeneration=1;s.SquadRevision+=1 end
	if remotes then local c=Service.Context(player);c.Stage="COMMIT";c.RequestId="RESPAWN";remotes.Context:FireClient(player,c) end
	if adapters.Combat then adapters.Combat.BootstrapAll() end;publish()
end
function Service.ExitToOverworld(player: Player, targetPos: Vector3, isIsland: boolean)
	local s = createState(player)
	local wasOnFloor = s.FloorId > 0
	local prevFloor = s.FloorId
	Service.CancelPending(player, "FAST_TRAVEL")
	s.FloorId = 0
	s.RoomGeneration = 1
	s.LocationRevision += 1
	s.ViewEpoch += 1
	s.BankArmed = false
	s.SpectatingSquad = false
	pcall(function() player.ReplicationFocus = nil end)
	if player.Character then
		player.Character:SetAttribute("TowerFloorId", 0)
	end

	local hasAssignment = s.SquadAssignment ~= nil
	if not hasAssignment then
		s.SquadFloorId = 0
		s.SquadRoomGeneration = 1
		s.SquadRevision += 1
	end

	local profile = _G.DataManager and _G.DataManager.GetProfile(player)
	local ls = player:FindFirstChild("leaderstats")
	local floorStat = ls and ls:FindFirstChild("Floor") :: IntValue?
	if floorStat then
		floorStat.Value = (profile and profile.HighestClearedFloor) or 0
	end

	if wasOnFloor then
		local TowerRuns = require(script.Parent.Parent.Combat.TowerRunService)
		TowerRuns.Bank(player)
		TowerRuns.End(player, "RETURN")
	end

	if adapters.Combat and adapters.Combat.ResetPlayerTowerEncounter then
		adapters.Combat.ResetPlayerTowerEncounter(player, "EXIT_TO_OVERWORLD")
	elseif _G.CombatSimulation and _G.CombatSimulation.ResetPlayerTowerEncounter then
		_G.CombatSimulation.ResetPlayerTowerEncounter(player, "EXIT_TO_OVERWORLD")
	end

	if not hasAssignment then
		if _G.CombatSimulation and _G.CombatSimulation.WarpSquad then
			_G.CombatSimulation.WarpSquad(player, targetPos, isIsland)
		elseif adapters.Combat then
			adapters.Combat.Transfer(player, rooms[0], false, targetPos)
		end
	end

	local rem = getRemotes()
	if rem and rem:FindFirstChild("Context") then
		local c = Service.Context(player)
		c.Stage = "COMMIT"
		c.RequestId = "FAST_TRAVEL"
		rem.Context:FireClient(player, c)
	end
	if adapters.Combat then
		adapters.Combat.BootstrapAll()
	end
	publish()
	local dm = _G.DataManager
	if prevFloor > 0 and prevFloor <= 50 and dm and dm.ReportProgress then
		dm.ReportProgress(player, "TowerReturned", s.SquadAssignment)
	end
end
local function disconnectCargo(player: Player)
	for _,a in pairs(adapters) do if a.DropCargo then a.DropCargo(player) end end
end
Service.DisconnectCargo = disconnectCargo
function Service.Init()
	if started then return end;started=true;remotes=remoteFolder()
	-- Edit-time previews are replaced by the authoritative lazily built rooms in Play.
	if RunService:IsStudio() then
		local previews=workspace:FindFirstChild("TowerReworkPreviews")
		if previews then previews:Destroy() end
	end
	local zones={}
	-- Authored Commons, bridge and causeway polygons (HubLayout) plus bounded plot boxes. Distance from origin grants no privilege.
	for _,zone in HubLayout.BankZonePolygons() do
		local points={};for _,p in zone.Points do table.insert(points,Vector2.new(p[1],p[2])) end
		table.insert(zones,{ZoneId=zone.Id,FloorId=0,RoomGeneration=1,LocalPolygonXZ=points,MinY=-10,MaxY=100,CombatSafe=true,CanBankCargo=true,CanRecoverWipe=true})
	end
	rooms[0]={FloorId=0,RoomGeneration=1,Origin=Vector3.zero,Arrival=CFrame.lookAt(Vector3.new(0,18.5,-360),Vector3.new(0,18.5,-330)),Bounds={Min=Vector3.new(-1600,-100,-2100),Max=Vector3.new(1600,2500,1600)},Zones=zones,Status="READY",Reservations=0}
	local plots=workspace:WaitForChild("WaitingRoomPlots")
	for _,plot in plots:GetChildren() do local spawn=plot:FindFirstChild("PlotSpawn");if spawn and spawn:IsA("BasePart") then
		local p=spawn.Position;table.insert(zones,{ZoneId=plot.Name,FloorId=0,RoomGeneration=1,LocalPolygonXZ={Vector2.new(p.X-60,p.Z-60),Vector2.new(p.X+60,p.Z-60),Vector2.new(p.X+60,p.Z+60),Vector2.new(p.X-60,p.Z+60)},MinY=p.Y-15,MaxY=p.Y+60,CombatSafe=true,CanBankCargo=true,CanRecoverWipe=true})
	end end
	remotes.Request.OnServerEvent:Connect(function(player: Player, r: any) Service.Request(player, r, false) end);remotes.Ready.OnServerEvent:Connect(Service.Ready)
	local function playerAdded(player: Player)
		createState(player)
		local function added(char: Model)
			local s=createState(player);s.CharacterGeneration+=1;Service.CancelPending(player,"CHARACTER_CHANGED")
			local h=char:WaitForChild("Humanoid",10)
			if h then (h :: Humanoid).Died:Connect(function() Service.CancelPending(player,"CHARACTER_DIED");disconnectCargo(player) end) end
		end
		player.CharacterAdded:Connect(added)
		player.CharacterRemoving:Connect(function() Service.CancelPending(player,"CHARACTER_CHANGED");disconnectCargo(player) end)
		if player.Character then task.spawn(added,player.Character) end
	end
	Players.PlayerAdded:Connect(playerAdded);for _,p in Players:GetPlayers() do playerAdded(p) end
	Players.PlayerRemoving:Connect(function(player) Service.CancelPending(player,"DISCONNECTED");disconnectCargo(player);states[player]=nil;publish() end)
	local voidElapsed=0
	local elapsed=0
	RunService.Heartbeat:Connect(function(dt)
		-- Fast space-void recovery for Astral Archives floors 41-45 (VoidCatchY): players who fall off
		-- into the void below are immediately teleported back to the floor's Sanctuary entrance.
		voidElapsed+=dt
		if voidElapsed>=0.12 then
			voidElapsed=0
			for player,s in pairs(states) do
				local r=if s.FloorId~=0 then rooms[s.FloorId] else nil
				local voidY=r and r.VoidCatchY
				if r and voidY~=nil then
					local char,root=alive(player)
					if char and root and (root.Position.Y-r.Origin.Y)<=voidY then
						char:PivotTo(r.Arrival)
						root.AssemblyLinearVelocity=Vector3.zero
						root.AssemblyAngularVelocity=Vector3.zero
					end
				end
			end
		end
		elapsed+=dt;if elapsed<1 then return end;elapsed=0
		for player,s in pairs(states) do
			local char,root=alive(player);local r=rooms[s.FloorId]
			if char and root and r and s.FloorId~=0 and not Protocol.InBounds(root.Position,r.Origin,r.Bounds) then
				char:PivotTo(r.Arrival);root.AssemblyLinearVelocity=Vector3.zero;root.AssemblyAngularVelocity=Vector3.zero
			end
			if root then
				local carrying = char:GetAttribute("CarryingRelic") ~= nil
				if carrying or not Service.GetSafety(s,root.Position).CanBankCargo then s.BankArmed=true end
			end
		end
		for id,r in pairs(rooms) do if id~=0 and r.Status=="READY" then
			local pinned=r.Reservations>0
			for _,s in pairs(states) do if s.FloorId==id or (s.SquadSize>0 and s.SquadFloorId==id) then pinned=true end end
			for _,a in pairs(adapters) do if a.Pins and a.Pins(id,r.RoomGeneration) then pinned=true end end
			if pinned then r.EmptySince=os.clock() elseif os.clock()-r.EmptySince>=60 then
				r.Status="RETIRING";r.Model:Destroy();pcall(Builder.ClearTerrain,id);rooms[id]=nil
			end
		end end
	end)
end
return Service
