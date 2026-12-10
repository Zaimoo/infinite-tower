--!strict
--!native
debug.setmemorycategory("CombatSim")
-- ServerScriptService/Combat/CombatSimulation.server.luau
-- 5 Hz (0.20s) Server-Authoritative Tower Combat & Encounter Simulation

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local ArchetypeCombatSkills = require(Shared:WaitForChild("Config"):WaitForChild("ArchetypeCombatSkills"))
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local PitBalance = require(Shared:WaitForChild("Config"):WaitForChild("PitBalanceConfig"))
local CombatXpRules = require(script.Parent:WaitForChild("CombatXpRules"))
local EconomyTuning = require(game:GetService("ServerScriptService"):WaitForChild("Core"):WaitForChild("EconomyTuningService")).Shared()
local GildedGrimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local HeroNavigation = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("HeroNavigation"))

local Tower=require(script.Parent.Parent.Core.TowerFloorService)
Tower.Init()
local Protocol=require(Shared.Util.TowerProtocol)
local SanctuaryRules=require(Shared.Util.TowerSanctuaryRules)
local SupportRules=require(Shared.Util.SupportRules)
local AffixRules=require(Shared.Util.AffixRules)
local FirstBiome=require(Shared.Config.FirstBiomeCombat)
local TowerLayout=require(script.Parent.Parent.Core.TowerLayout)
local PortalAssets=require(Shared.Config.TowerPortalAssets)
local TowerRewards=require(Shared.Config.TowerFloorConfig)
local RelicConfig = require(Shared:WaitForChild("Config"):WaitForChild("RelicConfig"))
local RelicSatchel = require(Shared:WaitForChild("Util"):WaitForChild("RelicSatchel"))
local TowerHardcore=require(Shared.Config.TowerHardcoreConfig)
local StatBalance=require(Shared.Config.StatBalance)
local EncounterRuntime=require(script.Parent.TowerEncounterRuntime)
local BossFightTracker=require(script.Parent.BossFightTracker)
local CombatResets=require(script.Parent.CombatResets)
local RecallRules=require(script.Parent.RecallRules)
local TowerTelemetry=require(script.Parent.TowerTelemetry)
-- Boss and Alpha fight ledger for tower_boss_fight telemetry; created with the encounter runtime below.
local BossFights: any = nil
-- Combat switchboard (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md §4): every key defaults to today's live value.
-- Published config changes wait until the player (or, for global values, everyone) is out of boss fights.
local CombatTuning=require(script.Parent.CombatTuningService).Start({
	CanRefresh = function(player: Player?): boolean
		if not BossFights then return true end
		if player then return BossFights.Fights[player] == nil end
		return next(BossFights.Fights) == nil
	end,
})
local TowerRuns=require(script.Parent.TowerRunService)
local RAID_ROOM=require(game:GetService("ReplicatedStorage").Shared.Config.RaidConfig).ArenaRoomId -- the raid arena's room key: its own location, not a floor (docs/raid-boss-plan.md)
local TowerRun=require(Shared.Util.TowerRun)
local AttackTimeline=require(Shared.Util.AttackTimeline)
local MercyRules=require(Shared.Util.MercyRules)
local HeroActionTiming=require(Shared.Util.HeroActionTiming)
local ReforgeRules=require(Shared.Util.ReforgeRules)
local HeroImpactQueue=require(script.Parent.HeroImpactQueue)
local HeroTargeting=require(script.Parent.HeroTargeting)
local HeroSkillEffects=require(script.Parent.HeroSkillEffects)
local SquadMovement=require(script.Parent.SquadMovement)
local HeroCombatMovement=require(script.Parent.HeroCombatMovement)
local StuckWatchdog=require(script.Parent.StuckWatchdog)
local HeroImpacts=HeroImpactQueue.new()
local TowerProgress=require(Shared.Util.TowerProgress)
local TowerRoomBuilder=require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("TowerRoomBuilder"))
local TowerPortalKit=require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("TowerPortalKit"))
local LootDuel=require(Shared.Util.LootDuel)
local NotorietyRules=require(Shared.Util.NotorietyRules)
local DuelArena=require(script.Parent.DuelArena)
local Encounters: any=nil
local CombatLifecycleRevision=0
local TowerRemotes=ReplicatedStorage.Remotes.TowerRemotes
local CombatRemotes = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CombatRemotes")
local ReplicationTickRemote = CombatRemotes:WaitForChild("ReplicationTick") :: UnreliableRemoteEvent
local FocusTargetRemote = CombatRemotes:WaitForChild("FocusTarget") :: RemoteEvent
local WhistleCommandRemote = CombatRemotes:WaitForChild("WhistleCommand") :: RemoteEvent
local BossTelegraphRemote = CombatRemotes:WaitForChild("BossTelegraph") :: RemoteEvent
local CombatVFXRemote = CombatRemotes:WaitForChild("CombatVFX") :: UnreliableRemoteEvent
local EntityMetadataRemote = CombatRemotes:WaitForChild("EntityMetadataSync") :: RemoteEvent
local LootContestedRemote = TowerRemotes:WaitForChild("LootContested") :: RemoteEvent
-- One-time first-session cues (the first Ultimate, the first boss), drawn by UltimateMomentController.
local GuideMomentRemote = TowerRemotes:WaitForChild("GuideMoment") :: RemoteEvent
local DuelStateRemote = TowerRemotes:WaitForChild("DuelState") :: RemoteEvent
local SquadWipeStateRemote = CombatRemotes:WaitForChild("SquadWipeState") :: RemoteEvent
local FloorProgressRemote = TowerRemotes:WaitForChild("FloorProgress") :: RemoteEvent
local SquadDefeatedRemote = TowerRemotes:WaitForChild("SquadDefeated") :: RemoteEvent
local SquadStatusRemote = TowerRemotes:WaitForChild("SquadStatus") :: RemoteEvent
local ActivePlayerProgress: { [Player]: TowerProgress.PlayerFloorProgress } = {}

local DropCarriedItemRemote = CombatRemotes:FindFirstChild("DropCarriedItem") :: RemoteEvent?
if not DropCarriedItemRemote then
	DropCarriedItemRemote = Instance.new("RemoteEvent")
	DropCarriedItemRemote.Name = "DropCarriedItem"
	DropCarriedItemRemote.Parent = CombatRemotes
end

local SprintStateRemote = CombatRemotes:FindFirstChild("SprintState") :: RemoteEvent?
if not SprintStateRemote then
	SprintStateRemote = Instance.new("RemoteEvent")
	SprintStateRemote.Name = "SprintState"
	SprintStateRemote.Parent = CombatRemotes
end
-- Per-player minimum spacing for chatty remotes (weak keys: leavers are not held).
local RemoteLastAt: { [string]: { [Player]: number } } = {}
local function remoteThrottled(name: string, player: Player, minInterval: number): boolean
	local byPlayer = RemoteLastAt[name]
	if not byPlayer then
		byPlayer = setmetatable({}, { __mode = "k" }) :: any
		RemoteLastAt[name] = byPlayer
	end
	local now = os.clock()
	if now - (byPlayer[player] or -math.huge) < minInterval then return true end
	byPlayer[player] = now
	return false
end

SprintStateRemote.OnServerEvent:Connect(function(player: Player, isSprinting: any)
	local sprinting = isSprinting == true
	-- A repeat of the current state does nothing; only real toggles are rate limited, and only hard.
	if player:GetAttribute("IsSprinting") == sprinting then return end
	if remoteThrottled("Sprint", player, 0.05) then return end
	player:SetAttribute("IsSprinting", sprinting)
	if player.Character then
		player.Character:SetAttribute("IsSprinting", sprinting)
	end
end)

local function getDataManager(): any
	while not _G.DataManager do
		task.wait(0.05)
	end
	return _G.DataManager
end

-- Training Grounds multipliers for ATK and HP, each reduced by Rift Attunement when a hero out-powers what its Master's
-- highest floor allows. Damage and HP are capped apart, so a huge weapon never shrinks the hero's HP.
-- Step 10 (C10): the mercy buff after three failed boss or Alpha attempts on the squad's floor (MercyRules,
-- CombatTuning BossMercy). Also publishes the bonus for the HUD chip.
local function mercyMultiplier(player: Player): number
	local level = 0
	if BossFights and CombatTuning:Get("BossMercy", player) == true then
		local state = Tower.GetState(player)
		local floorId = if state then (if state.SquadAssignment then state.SquadFloorId else state.FloorId) else nil
		if floorId and floorId > 0 then
			level = MercyRules.Level(BossFights:FailedAttempts(player, floorId))
		end
	end
	local pct = MercyRules.Percent(level)
	local shown = if pct > 0 then pct else nil
	if player:GetAttribute(MercyRules.ATTRIBUTE) ~= shown then player:SetAttribute(MercyRules.ATTRIBUTE, shown) end
	return MercyRules.Multiplier(level)
end
-- ATK and HP multipliers (attunement, training, mercy), and the mercy part alone.
local function attunedMultiplier(player: Player, profile: any, hero: any, artifact: any?): (number, number, number)
	local training = getDataManager().GetTrainingMultiplier and getDataManager().GetTrainingMultiplier(player) or 1.0
	local atk, hp = StatFormulas.GetAttunedMultipliers(hero, artifact, training, StatFormulas.GetAttunementCap(profile.MaxFloorReached))
	local mercy = mercyMultiplier(player)
	return atk * mercy, hp * mercy, mercy
end

--============================================================================
-- 1. CONSTANTS & SIMULATION TYPES
--============================================================================

local TICK_INTERVAL = StatBalance.TickSeconds -- 10 Hz server simulation (Phase 6 M6)
-- Snapshots stay at 5 Hz (every second tick) until a Studio profile with six busy floors clears the 25 KB/s client budget.
local SNAPSHOT_EVERY_TICKS = 2
local snapshotTick = 0
local MASTER_FORMATION_RADIUS = 6.0
local FOLLOW_CATCHUP_RADIUS = 14.0
local FOLLOW_CATCHUP_SPAN = 50.0
local FOLLOW_CATCHUP_MAX_BONUS = 0.65
local MASTER_SPRINT_MULTIPLIER = 3.0
local SPRINT_FOLLOW_BUFFER = 1.05
local SPRINT_VELOCITY_THRESHOLD = 22.0
local LEASH_DISTANCE = 160.0
local LEASH_VERTICAL_TELEPORT_DISTANCE = 45.0
-- Effective combat stats come from the profile (level, stars, weapon, training, attunement cap). They
-- change rarely, so each hero re-derives them at most this often instead of every sim tick.
local STAT_REFRESH_SECONDS = 1.0

local OVERDRIVE_COOLDOWN = 20.0
local OVERDRIVE_DURATION = 5.0
local OVERDRIVE_STAMINA_COST = 5.0
local OVERDRIVE_ATK_SPEED_MULT = 1.40

-- Recall's cooldown, pause, landing spot and Perfect Recall come from CombatTuning (RecallRules, plan Step 3).

local COMA_DURATION_DEFAULT = 60

-- VICTORY: a duel's winners strike a pose through its outro (B2); finishDuel puts them back.
export type HeroSimState = "FOLLOW_MASTER" | "MOVE_TO_TARGET" | "ATTACKING" | "COMA" | "VICTORY"

export type SimHero = {
	NetId: number,
	FloorId: number,
	RoomGeneration: number,
	EntityGeneration: number,
	Owner: Player,
	HeroUUID: string,
	TemplateId: string,
	DisplayName: string,
	Stars: number,
	Level: number,
	State: HeroSimState,
	Position: Vector3,
	Yaw: number,
	CurrentHP: number,
	MaxHP: number,
	EffectiveATK: number,
	AttackRange: number,
	AttackInterval: number,
	StatsRefreshAt: number?,
	MoveSpeed: number,
	Stamina: number,
	SlotIndex: number,
	TargetNetId: number?,
	TargetId: number?,
	IsFocusTarget: boolean?,
	FocusOverride: boolean?,
	RecallOverride: boolean?,
	AttackCooldown: number,
	PacifiedUntil: number,
	OverdriveUntil: number,
	EquippedArtifactId: string?,
	EquippedArtifactRarity: number?,
	EquippedArtifactType: string?,
	EquippedArtifactStar: number?,
	ReflectPercent: number?, -- Caspian's Looking-Glass Bulwark: share of ranged damage sent back (HeroSkillEffects)
	ReflectExpires: number?,
	AttackSpeedBonus: number?, -- Rook's Gilded Frenzy: +attack speed until AttackSpeedUntil
	AttackSpeedUntil: number?,
	HarborUntil: number?, -- Halcyon's The Last Lighthouse: when the barrier ends, its rest heals the squad (HeroSkillEffects)
	HarborRadius: number?,
	MirrorSourceUUID: string?, -- a mirror hero's source (the hero it copies), for the client's reflection thread
	Archetype: string?,
	AttackCount: number?,
	BarrierHP: number?,
	BarrierExpires: number?,
	BaseMaxHP: number?,
	MaxHPBuffMult: number?,
	MaxHPBuffExpires: number?,
	TauntedByNetId: number?,
	TauntExpires: number?,
	DuelId: number?, -- set while the hero fights in a bounty duel
	DuelSide: LootDuel.Side?,
	DefenseShredUntil: number?,
	RespawnAt: number?,
}

export type SimMob = {
	NetId: number,
	FloorId: number,
	RoomGeneration: number,
	EntityGeneration: number,
	SpecId: string,
	DisplayName: string,
	MobType: string?,
	RingIndex: number?,
	Position: Vector3,
	HomePosition: Vector3,
	Yaw: number,
	CurrentHP: number,
	MaxHP: number,
	ATK: number,
	AttackInterval: number,
	AttackCooldown: number,
	IsAlive: boolean,
	RespawnAt: number,
	NextAoECastTime: number,
	AoEDetonateTime: number?,
	AoERadius: number,
	Phase: number,
	NextNovaCastTime: number,
	NovaDetonateTime: number?,
	PunishWindowUntil: number,
	DefenseShredUntil: number?,
	TauntedByNetId: number?,
	TauntExpires: number?,
	TargetNetId: number?,
	DespawnAt: number?,
	DamageLedger: { [number]: number },
}

export type MasterCombatState = {
	FocusedTargetNetId: number?,
	TargetEnemyUserId: number?,
	LastOverdriveClock: number,
	LastRecallClock: number,
	DeployedHeroes: { [string]: SimHero },
	CarriedLoot: { Gold: number, Gems: number },
	CanCollectLoot: boolean,
	IsSquadWiped: boolean,
}

-- Contested satchels (GDD 6.1): one contest per defending Master / thief, keyed by SatchelUserId.
local Contests: { [number]: LootDuel.Contest } = {}
local ThiefFlagUntil: { [Player]: number } = {}
local LastChallengeRequest: { [Player]: number } = {}
-- Carry challenges (GDD 6.1, LootDuel.CanChallengeCarrier): the relic holder's shield after a duel,
-- each challenger's cooldown, and the cooldown between the same two Masters (LootDuel.PairKey).
local CarryShieldUntil: { [Player]: number } = {}
local ServerBiomeFirsts: { [number]: boolean } = {} -- floors whose Biome Boss someone in this server has killed
local CarryCooldownUntil: { [Player]: number } = {}
local CarryPairUntil: { [string]: number } = {}

-- `Rival`: a server-run side (first-session-and-social-plan.md A7). Its Player is a stand-in
-- (newRival), never a real Player.
type DuelSquad = { Player: Player, Heroes: { SimHero }, Saved: { [SimHero]: any }, Frozen: any?, Rival: boolean? }
type Duel = {
	Id: number,
	Contest: LootDuel.Contest,
	FloorId: number,
	Center: Vector3,
	Forward: Vector3,
	Arena: Model,
	Phase: "INTRO" | "FIGHT" | "OUTRO",
	FightAt: number,
	EndsAt: number,
	OutroUntil: number,
	Sides: { A: DuelSquad, B: DuelSquad },
	Winner: LootDuel.Side?,
	LockedRelics: { any },
	PrizeRelics: { any }?,
}
local Duels: { [number]: Duel } = {}
local DuelByPlayer: { [Player]: Duel } = {}
local NextDuelId = 1

-- Server-run rival Masters (first-session-and-social-plan.md A7). A rival is a stand-in for a
-- Player with only the fields the hero sim reads: UserId (negative, never a real account),
-- DisplayName, Name, Parent and Character. Parent is a Folder outside Players, so the
-- `Parent == Players` checks skip it for remotes, toasts and profiles, while the
-- `Owner.Parent ~= nil` checks still treat its heroes as live. Character is nil: no body to freeze.
local RivalHolder = Instance.new("Folder")
RivalHolder.Name = "RivalMasters"
local NextRivalUserId = -1000
type Rival = {
	IsRival: boolean, UserId: number, DisplayName: string, Name: string, Parent: Instance, Character: Model?,
	Position: Vector3, FloorId: number, RoomGeneration: number, Heroes: { SimHero }, Gone: boolean?,
	MaxFloorReached: number, -- stands in for a profile's, in the duel's attunement cap
}
local function isRival(owner: any): boolean
	return type(owner) == "table" and owner.IsRival == true
end

local CombatSimulation = {}
local NextNetId = 1
local function allocateNetId(): number
	local id = NextNetId
	NextNetId += 1
	assert(NextNetId < 4294967295, "Entity ID space exhausted")
	return id
end

local ActiveMasters: { [Player]: MasterCombatState } = {}
local MasterVelocityTracking: { [Player]: { LastPos: Vector3, LastClock: number, HorizontalSpeed: number } } = {}
local ActiveHeroesByNetId: { [number]: SimHero } = {}
local ActiveMobsByNetId: { [number]: SimMob } = {}
-- Progression is awarded on a confirmed PvE death, outside the simulation's per-tick work.
-- Only recent, deliberate Master commands qualify; idle auto-attacks do not level a squad.
local ProgressionActivity: { [Player]: number } = {}
local ProgressionHits: { [number]: { [number]: { Damage: number, At: number } } } = {}
local ProgressionAwards: { [number]: number } = {}

--============================================================================
-- 2. METADATA BROADCAST & HELPER FUNCTIONS
--============================================================================

local function buildMetadataTable(): { any }
	-- Send a dense list so despawned IDs cannot create holes in the remote payload.
	local meta: { any } = {}
	for netId, h in pairs(ActiveHeroesByNetId) do
		table.insert(meta, {
			NetId = netId,
			FloorId = 0, RoomGeneration = 1, EntityGeneration = 1,
			IsHero = true,
			OwnerUserId = h.Owner.UserId,
			OwnerName = h.Owner.DisplayName,
			HeroUUID = h.HeroUUID,
			TemplateId = h.TemplateId,
			Name = h.DisplayName,
			Stars = h.Stars,
			Level = h.Level,
			SlotIndex = h.SlotIndex,
			MaxHP = h.MaxHP,
			EquippedArtifactId = h.EquippedArtifactId,
			EquippedArtifactRarity = h.EquippedArtifactRarity,
			EquippedArtifactType = h.EquippedArtifactType,
			EquippedArtifactStar = h.EquippedArtifactStar,
			MirrorSourceUUID = h.MirrorSourceUUID,
			DuelSide = h.DuelSide,
		})
	end
	for netId, m in pairs(ActiveMobsByNetId) do
		if m.IsAlive then
			table.insert(meta, {
				NetId = netId,
			FloorId = 0, RoomGeneration = 1, EntityGeneration = 1,
				IsHero = false,
				SpecId = m.SpecId,
				EnemyId = (m :: any).EnemyId,
				TowerEnemy = (m :: any).TowerEnemy,
				Role = (m :: any).Role,
				BornAt = (m :: any).BornAt,
				MobType = m.MobType,
				Name = m.DisplayName,
				GroundY = m.HomePosition.Y,
				MaxHP = m.MaxHP,
				Phase = m.Phase,
			})
		end
	end
	return meta
end

local BootstrapRevision=0
local SnapshotSequence=0
local function sendBootstrap(player: Player)
 local context=Tower.Context(player)
 local metadata={}
 for _,entry in buildMetadataTable() do
  local e=ActiveHeroesByNetId[entry.NetId] or ActiveMobsByNetId[entry.NetId]
  if e and Tower.Same(e,context) then
   entry.FloorId=e.FloorId;entry.RoomGeneration=e.RoomGeneration;entry.EntityGeneration=e.EntityGeneration;entry.Position=e.Position;entry.IsAlive=(e.CurrentHP or 0)>0 and e.State~="COMA";table.insert(metadata,entry)
  end
 end
 BootstrapRevision+=1
 local count=math.max(1,math.ceil(#metadata/32))
 for i=1,count do
  local chunk={};for j=(i-1)*32+1,math.min(i*32,#metadata) do table.insert(chunk,metadata[j]) end
  TowerRemotes.TowerEntityState:FireClient(player,context,{Kind="BOOTSTRAP",BootstrapRevision=BootstrapRevision,LifecycleRevision=CombatLifecycleRevision,SnapshotSequence=SnapshotSequence,BatchIndex=i,BatchCount=count,Entities=chunk,
   Actions=i==1 and Encounters and Encounters:ActiveActions(context) or {},BossPresentation=Encounters and Encounters:BossPresentation(context) or {Enabled=false}})
 end
 TowerRemotes.TowerEntityState:FireClient(player,context,{Kind="COMPLETE",BootstrapRevision=BootstrapRevision,LifecycleRevision=CombatLifecycleRevision})
end
-- Tower roster changes (kills, waves, boss summons) only concern the players viewing that floor, and
-- several can land in one tick: they are queued per floor and sent once, at the end of the frame or
-- before the next snapshot, whichever comes first. Bootstrapping every player on every kill cost
-- O(kills x players x entities) and flooded every client with full rosters for floors it never sees.
local PendingBootstrapFloors: { [number]: boolean } = {}
local bootstrapFlushQueued = false
local function flushFloorBootstraps()
 bootstrapFlushQueued = false
 if next(PendingBootstrapFloors) == nil then return end
 local floors = PendingBootstrapFloors
 PendingBootstrapFloors = {}
 for _,p in Players:GetPlayers() do
  if floors[Tower.Context(p).FloorId] then sendBootstrap(p) end
 end
end
local function queueFloorBootstrap(floorId: number?)
 if type(floorId) ~= "number" then
  -- Unknown floor: every player, but still coalesced.
  for _,p in Players:GetPlayers() do PendingBootstrapFloors[Tower.Context(p).FloorId] = true end
 else
  PendingBootstrapFloors[floorId] = true
 end
 if not bootstrapFlushQueued then
  bootstrapFlushQueued = true
  task.defer(flushFloorBootstraps)
 end
end
local function bootstrapAll()
 table.clear(PendingBootstrapFloors) -- everyone gets a fresh roster now
 for _,p in Players:GetPlayers() do sendBootstrap(p) end
end
local function broadcastMetadata(targetPlayer: Player?)
	if targetPlayer then sendBootstrap(targetPlayer) else bootstrapAll() end
end

local LastMetadataRequestByPlayer: { [Player]: number } = {}
EntityMetadataRemote.OnServerEvent:Connect(function(player: Player)
	local now = os.clock()
	local lastRequest = LastMetadataRequestByPlayer[player]
	if lastRequest and now - lastRequest < 0.5 then
		return
	end
	LastMetadataRequestByPlayer[player] = now
	local context=Tower.Context(player);context.Stage="COMMIT";context.RequestId="ENTITY_RESYNC"
	TowerRemotes.Context:FireClient(player,context)
	broadcastMetadata(player)
end)

local function getHorizontalDistance(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function getFormationOffset(slotIndex: number): Vector3
	return SquadMovement.RadialOffset(slotIndex)
end

local function getMasterRootPosition(player: Player): Vector3?
	local char = player.Character
	if not char then
		return nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return hrp and hrp.Position or nil
end

local function getMasterGroundPosition(player: Player): Vector3?
	local char = player.Character
	if not char then return nil end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then return nil end
	-- Support, not one ray under the root: a Master standing at a ledge's edge is still on the ledge.
	local feet = hrp.Position - Vector3.new(0, 3, 0)
	return HeroNavigation.Support(feet) or feet
end

local function getAssignedSpawnRoot(room: any): Vector3
	if not room or (room.FloorId or 0) <= 0 or room.FloorId == RAID_ROOM then
		return room and room.Arrival and room.Arrival.Position or Vector3.new(0, 3, 0)
	end
	local idx = ((room.FloorId - 1) % 5) + 1
	local layout = TowerLayout.Get(idx, room.FloorId)
	local basin = layout.Platforms.Basin
	return room.Origin + Vector3.new(basin.X, basin.Y + 3, basin.Z)
end

local function getAssignedFloorAnchorPlan(owner: Player, floorId: number, room: any, masterState: MasterCombatState?, now: number): {
	AnchorPosition: Vector3,
	RegroupAnchor: Vector3,
	ObjectiveNetId: number?,
	ObjectiveMob: any?,
	Retained: boolean,
}
	local basinRoot = getAssignedSpawnRoot(room) - Vector3.new(0, 3, 0)
	if not room or floorId <= 0 then
		return {
			AnchorPosition = basinRoot,
			RegroupAnchor = basinRoot,
			ObjectiveNetId = nil,
			ObjectiveMob = nil,
			Retained = false,
		}
	end
	return SquadMovement.SelectAssignedAnchor(owner, {
		FloorId = floorId,
		RoomGeneration = room.RoomGeneration or room.Generation or 1,
		Origin = room.Origin,
		DefaultSpawnPosition = basinRoot,
		Heroes = masterState and masterState.DeployedHeroes,
		Mobs = ActiveMobsByNetId,
		FocusedTargetNetId = masterState and masterState.FocusedTargetNetId,
		Now = now,
		IsMobEligible = function(mob: any): boolean
			return mob.IsAlive and Tower.Same(mob, room) and not Tower.GetSafety(mob, mob.Position).CombatSafe
		end,
		PlaceOnGround = function(base: Vector3, offset: Vector3): Vector3
			return HeroNavigation.PlaceOnGround(base, offset)
		end,
	})
end

local function getAssignedFloorAnchor(floorId: number, room: any, masterState: MasterCombatState?, owner: Player?, now: number?): Vector3
	local resolvedOwner = owner
	if not resolvedOwner and masterState then
		for _, h in pairs(masterState.DeployedHeroes) do
			resolvedOwner = h.Owner
			break
		end
	end
	if resolvedOwner then
		return getAssignedFloorAnchorPlan(resolvedOwner, floorId, room, masterState, now or os.clock()).AnchorPosition
	end
	return getAssignedSpawnRoot(room) - Vector3.new(0, 3, 0)
end

local function isPlayerJumping(player: Player): boolean
	local char = player.Character
	if not char then return false end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not hrp then return false end
	return hum.FloorMaterial == Enum.Material.Air and hrp.AssemblyLinearVelocity.Y > 2.5
end

-- Refresh progression without rebuilding entities, resetting cooldowns, or healing.
-- Facility output reads StatFormulas from profile data on its existing 1 Hz loop.
function CombatSimulation.RefreshPlayerHeroStats(player: Player)
	local state = ActiveMasters[player]
	local profile = getDataManager().GetProfile(player)
	if not state or not profile then return end
	for uuid, simHero in pairs(state.DeployedHeroes) do
		local hero = profile.Heroes[uuid]
		if hero then
			local atkMult, hpMult = attunedMultiplier(player, profile, hero, StatFormulas.GetEquippedArtifact(profile,hero))
			local atk, hp, _, interval = StatFormulas.GetEffectiveCombatStats(hero, false, false, StatFormulas.GetEquippedArtifact(profile,hero), atkMult, hpMult)
			if simHero.Level ~= hero.Level or simHero.Stars ~= hero.Stars or simHero.MaxHP ~= hp then
				-- Nameplate data only: the players viewing this hero's floor get a fresh roster (coalesced).
				queueFloorBootstrap(simHero.FloorId)
			end
			simHero.Level, simHero.Stars = hero.Level, hero.Stars
			simHero.EffectiveATK, simHero.MaxHP, simHero.AttackInterval = atk, hp, interval
			simHero.CurrentHP = math.min(simHero.CurrentHP, hp)
		end
	end
end

--============================================================================
-- 3. SQUAD MANAGEMENT & COMA RECALL
--============================================================================

local syncSquadStatus: (player: Player) -> ()

function CombatSimulation.RebuildPlayerSquad(player: Player)
	local dm = getDataManager()
	local profile = dm.GetProfile(player)
	if not profile then
		return
	end

	local masterState = ActiveMasters[player]
	if not masterState then
		masterState = {
			FocusedTargetNetId = nil,
			LastOverdriveClock = -99,
			LastRecallClock = -99,
			DeployedHeroes = {},
			CarriedLoot = { Gold = 0, Gems = 0 },
			CanCollectLoot = true,
			IsSquadWiped = false,
		}
		ActiveMasters[player] = masterState
	end

	local towerState=Tower.GetState(player)
	local room=Tower.GetRoom(towerState.SquadFloorId) or Tower.GetRoom(0)
	local masterPos=towerState.SquadAssignment and getAssignedFloorAnchor(towerState.SquadFloorId, room, masterState) or getMasterGroundPosition(player) or (room.Arrival.Position - Vector3.new(0, 3, 0))
		local desiredUUIDs: { [string]: number } = {}

	for slot = 1, 5 do
		local slotTag = "SQUAD_SLOT_" .. tostring(slot)
		for uuid, heroData in pairs(profile.Heroes) do
			if heroData.Assignment == slotTag and (heroData.ComaUntilTimestamp or 0) <= os.time() then
				desiredUUIDs[uuid] = slot
				break
			end
		end
	end

	local rosterChanged=false
	local metadataChanged=false
	-- Remove heroes no longer deployed
	for uuid, simHero in pairs(masterState.DeployedHeroes) do
		if not desiredUUIDs[uuid] then
			rosterChanged=true
			HeroNavigation.Clear(simHero)
			SquadMovement.ClearHero(player, simHero.NetId)
			ProgressionAwards[simHero.NetId] = nil
			ActiveHeroesByNetId[simHero.NetId] = nil
			masterState.DeployedHeroes[uuid] = nil
		end
	end

	-- Add or update deployed heroes
	for uuid, slotIndex in pairs(desiredUUIDs) do
		local heroData = profile.Heroes[uuid]
		local artifact = heroData.EquippedArtifactUUID and profile.Artifacts and profile.Artifacts[heroData.EquippedArtifactUUID]
		local atkMult, hpMult = attunedMultiplier(player, profile, heroData, artifact)
		local effATK, effHP, _, effInterval = StatFormulas.GetEffectiveCombatStats(heroData, false, false, artifact, atkMult, hpMult)
		local existing = masterState.DeployedHeroes[uuid]
		if existing then
			rosterChanged=rosterChanged or existing.SlotIndex~=slotIndex
			-- Fields the bootstrap metadata carries: a change re-sends the roster even when the
			-- squad itself did not change (stamina-only syncs no longer broadcast).
			if existing.Stars ~= heroData.Stars or existing.Level ~= heroData.Level or existing.BaseMaxHP ~= effHP
				or existing.EquippedArtifactId ~= (artifact and artifact.TemplateId)
				or existing.EquippedArtifactStar ~= (artifact and artifact.Star)
				or existing.EquippedArtifactRarity ~= (artifact and artifact.Rarity)
				or existing.TemplateId ~= heroData.TemplateId then
				metadataChanged = true
			end
			existing.Stars = heroData.Stars
			existing.Level = heroData.Level
			existing.EffectiveATK = effATK
			existing.BaseMaxHP = effHP
			local hpBuffMult = if (existing.MaxHPBuffExpires or 0) > os.clock() then (existing.MaxHPBuffMult or 1) else 1
			existing.MaxHP = math.round(effHP * hpBuffMult)
			existing.CurrentHP = math.min(existing.CurrentHP, existing.MaxHP)
			existing.Stamina = heroData.CurrentStamina or existing.Stamina or 0.0
			existing.SlotIndex = slotIndex
			existing.AttackInterval = effInterval
			existing.EquippedArtifactId = artifact and artifact.TemplateId
			existing.EquippedArtifactRarity = artifact and artifact.Rarity
			existing.EquippedArtifactType = artifact and artifact.Type
			existing.EquippedArtifactStar = artifact and artifact.Star
			existing.MirrorSourceUUID = heroData.MirrorSource and heroData.MirrorSource.UUID or nil
			existing.Archetype = (HeroCatalog.Seeds[heroData.TemplateId] and HeroCatalog.Seeds[heroData.TemplateId].Archetype) or "Striker"
			existing.AttackCount = existing.AttackCount or 0
			existing.BarrierHP = existing.BarrierHP or 0
			existing.BarrierExpires = existing.BarrierExpires or 0
		else
			local netId = allocateNetId()
			rosterChanged=true
			local spawnPos = HeroNavigation.PlaceOnGround(masterPos, getFormationOffset(slotIndex))
			local newSim: SimHero = {
				NetId = netId,
			FloorId = 0, RoomGeneration = 1, EntityGeneration = 1,
				Owner = player,
				HeroUUID = uuid,
				TemplateId = heroData.TemplateId,
				DisplayName = heroData.DisplayName,
				Stars = heroData.Stars,
				Level = heroData.Level,
				State = "FOLLOW_MASTER",
				Position = spawnPos,
				Yaw = 0,
				CurrentHP = effHP,
				MaxHP = effHP,
				BaseMaxHP = effHP,
				EffectiveATK = effATK,
				AttackRange = heroData.AttackRange or 6,
				AttackInterval = effInterval,
				MoveSpeed = 20.0,
				Stamina = heroData.CurrentStamina or 0.0,
				SlotIndex = slotIndex,
				TargetNetId = masterState.FocusedTargetNetId,
				TargetId = masterState.FocusedTargetNetId,
				IsFocusTarget = masterState.FocusedTargetNetId ~= nil,
				FocusOverride = nil,
				RecallOverride = nil,
				AttackCooldown = 0.2,
				PacifiedUntil = 0,
				OverdriveUntil = 0,
				EquippedArtifactId = artifact and artifact.TemplateId,
				EquippedArtifactRarity = artifact and artifact.Rarity,
				EquippedArtifactType = artifact and artifact.Type,
				EquippedArtifactStar = artifact and artifact.Star,
				MirrorSourceUUID = heroData.MirrorSource and heroData.MirrorSource.UUID or nil,
				Archetype = (HeroCatalog.Seeds[heroData.TemplateId] and HeroCatalog.Seeds[heroData.TemplateId].Archetype) or "Striker",
				AttackCount = 0,
				BarrierHP = 0,
				BarrierExpires = 0,
			}
			newSim.FloorId=towerState.SquadFloorId;newSim.RoomGeneration=towerState.SquadRoomGeneration
			masterState.DeployedHeroes[uuid] = newSim
			ActiveHeroesByNetId[netId] = newSim
		end
	end

	if masterState.IsSquadWiped then
		local hasAliveHero = false
		for _, h in pairs(masterState.DeployedHeroes) do
			if h.State ~= "COMA" and h.CurrentHP > 0 then
				hasAliveHero = true
				break
			end
		end
		if hasAliveHero then
			masterState.IsSquadWiped = false
			masterState.CanCollectLoot = true
			if player.Character then
				player.Character:SetAttribute("SquadWiped", false)
			end
			SquadWipeStateRemote:FireClient(player, false)
			dm.SendToast(player, "Squad ready|Looting is back on", "SUCCESS")
		end
	end

 local size=0;for _ in pairs(masterState.DeployedHeroes) do size+=1 end
 if rosterChanged or Tower.GetState(player).SquadSize~=size then Tower.RosterChanged(player,size) end
 syncSquadStatus(player)
 -- Only the floor this squad stands on needs a fresh roster, and only when something it shows
 -- changed. The 30 s upkeep sync used to bootstrap every player on every floor, for every player.
 if rosterChanged or metadataChanged then
  queueFloorBootstrap(towerState.SquadFloorId)
  queueFloorBootstrap(Tower.Context(player).FloorId)
 end
end

local registerPickup: (player: Player, dropId: number, killerUserId: number, killerName: string, label: string) -> boolean

DropCarriedItemRemote.OnServerEvent:Connect(function(player: Player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return end
	local dropped = false
	if _G.RelicService and _G.RelicService.DropCarriedRelic then
		dropped = _G.RelicService.DropCarriedRelic(player)
	end
	if dropped then
		getDataManager().SendToast(player, "Dropped|Pick it up again any time", "INFO")
	end
end)

local function knockHeroIntoComa(simHero: SimHero, _baseComaSeconds: number?)
	HeroNavigation.Clear(simHero)
	SquadMovement.ClearHero(simHero.Owner, simHero.NetId)
	local dm = getDataManager()
	local profile = dm.GetProfile(simHero.Owner)

	-- Phase 2 Hard Death Rules: dead heroes collapse in place with CurrentHP = 0, State = "COMA"
	-- No 60-second coma and no hospital/infirmary timers!
	simHero.CurrentHP = 0
	simHero.State = "COMA"
	simHero.TargetNetId = nil
	simHero.TargetId = nil
	simHero.IsFocusTarget = false
	ProgressionAwards[simHero.NetId] = nil

	if profile then
		local heroInstance = profile.Heroes[simHero.HeroUUID]
		if heroInstance then
			heroInstance.ComaUntilTimestamp = 0 -- schema default; nil breaks numeric comparisons
		end
	end

	local towerState = Tower.GetState(simHero.Owner)
	local isStationed = towerState and towerState.SquadAssignment ~= nil and towerState.SquadFloorId == simHero.FloorId

	if isStationed then
		simHero.RespawnAt = os.clock() + TowerHardcore.AssignedRespawnSeconds
		dm.SendToast(
			simHero.Owner,
			string.format("%s down|Back in %ds", simHero.DisplayName, math.round(TowerHardcore.AssignedRespawnSeconds)),
			"WARN"
		)
	else
		simHero.RespawnAt = nil
		dm.SendToast(
			simHero.Owner,
			string.format("%s down|Revives on floor travel", simHero.DisplayName),
			"WARN"
		)
	end
	dm.SyncProfile(simHero.Owner)

	Tower.BroadcastAt(CombatVFXRemote, simHero, "HERO_COMA", simHero.Position, simHero.NetId)
	if BossFights then BossFights:HeroDowned(simHero, workspace:GetServerTimeNow()) end

	local masterState = ActiveMasters[simHero.Owner]

	-- Squad Wipe Detection: Check if ALL deployed heroes are now in Coma (CurrentHP <= 0)
	local hasAliveHero = false
	if masterState then
		for _, h in pairs(masterState.DeployedHeroes) do
			if h.State ~= "COMA" and h.CurrentHP > 0 then
				hasAliveHero = true
				break
			end
		end
	end

	if not hasAliveHero and masterState and not masterState.IsSquadWiped then
		masterState.CanCollectLoot = false
		masterState.IsSquadWiped = true
		if BossFights then BossFights:Wipe(simHero.Owner, workspace:GetServerTimeNow()) end
		if simHero.Owner.Character then
			simHero.Owner.Character:SetAttribute("SquadWiped", true)
		end

		local wipeFloor = if towerState.SquadFloorId and towerState.SquadFloorId > 0 then towerState.SquadFloorId else towerState.FloorId
		local playerOnWipeFloor = (towerState.FloorId == wipeFloor and wipeFloor > 0)

		if isStationed then
			dm.SendToast(
				simHero.Owner,
				string.format("Squad wiped|Floor %d · Respawning", wipeFloor),
				"WARN"
			)
			-- Do not recall or teleport stationed squads; heroes will respawn on their timers and resume farming.
		else
			local hasRunSummary = false
			if playerOnWipeFloor then
				-- Phase 6 wipe loss: a share of the Gold and Gems earned since the last bank is gone, and the run (and streak) ends.
				local run = TowerRuns.Get(simHero.Owner)
				local profile = dm.GetProfile(simHero.Owner)
				local lossGold, lossGems = 0, 0
				if run and profile then
					lossGold, lossGems = TowerRun.WipeLoss(run, profile.Currencies.Gold, profile.Currencies.Gems)
					profile.Currencies.Gold -= lossGold
					profile.Currencies.Gems -= lossGems
					dm.SyncProfile(simHero.Owner)
				end
				if run then
					hasRunSummary = TowerRuns.End(simHero.Owner, "WIPE", lossGold, lossGems) ~= nil
				end
				if _G.RelicService then
					_G.RelicService.FumbleRelicOnAoEHit(simHero.Owner)
				end
				masterState.CarriedLoot = { Gold = 0, Gems = 0 }
			end

			SquadWipeStateRemote:FireClient(simHero.Owner, true)
			if SquadDefeatedRemote then
				SquadDefeatedRemote:FireClient(simHero.Owner, wipeFloor)
			end

			if wipeFloor == RAID_ROOM then
				dm.SendToast(simHero.Owner, "Squad wiped|Your raid damage still counts", "WARN")
			elseif playerOnWipeFloor then
				if not hasRunSummary then
					dm.SendToast(
						simHero.Owner,
						string.format("Squad wiped|Floor %d · Carried loot dropped", wipeFloor),
						"WARN"
					)
				end
			else
				dm.SendToast(
					simHero.Owner,
					string.format("Squad wiped|Floor %d · Recalled and healed", wipeFloor),
					"WARN"
				)
			end

			task.defer(function()
				if Tower.RecallWipedSquad then
					Tower.RecallWipedSquad(simHero.Owner)
				end
				if playerOnWipeFloor then
					-- PlotManager is a Script (not a ModuleScript); it publishes itself as _G.PlotManager.
					local PlotManager = _G.PlotManager
					if PlotManager and PlotManager.TeleportPlayerToPlot then
						PlotManager.TeleportPlayerToPlot(simHero.Owner)
					else
						Tower.CommitRespawn(simHero.Owner)
					end
				end
			end)
		end
	end

	syncSquadStatus(simHero.Owner)
	broadcastMetadata(nil)
end

syncSquadStatus = function(player: Player)
	local masterState = ActiveMasters[player]
	if not masterState then return end
	local total = 0
	local alive = 0
	local fallen = 0
	local fallenNames = {}
	local heroStatuses = {}
	for _, h in pairs(masterState.DeployedHeroes) do
		total += 1
		local isDown = h.State == "COMA" or h.CurrentHP <= 0
		if isDown then
			fallen += 1
			table.insert(fallenNames, h.DisplayName or "Hero")
			table.insert(heroStatuses, { Name = h.DisplayName or "Hero", Alive = false, HpPct = 0 })
		else
			alive += 1
			local pct = math.round((h.CurrentHP / math.max(1, h.MaxHP)) * 100)
			table.insert(heroStatuses, { Name = h.DisplayName or "Hero", Alive = true, HpPct = pct })
		end
	end
	local isWiped = total > 0 and alive == 0
	local towerState = Tower.GetState(player)
	local isStationed = towerState ~= nil and towerState.SquadAssignment ~= nil and towerState.SquadAssignment > 0
	if player.Character then
		player.Character:SetAttribute("AliveHeroCount", alive)
		player.Character:SetAttribute("TotalHeroCount", total)
		player.Character:SetAttribute("FallenHeroCount", fallen)
		player.Character:SetAttribute("SquadWiped", isWiped)
		player.Character:SetAttribute("IsSquadStationed", isStationed)
	end
	if SquadStatusRemote then
		SquadStatusRemote:FireClient(player, {
			TotalCount = total,
			AliveCount = alive,
			FallenCount = fallen,
			IsWiped = isWiped,
			FallenHeroes = fallenNames,
			HeroStatuses = heroStatuses,
			IsStationed = isStationed,
		})
	end
end

local function restoreSquadOnPlot(player: Player)
	local towerState = Tower.GetState(player)
	if towerState and towerState.SquadAssignment ~= nil then
		return
	end
	SquadMovement.Reset(player)
	local masterState = ActiveMasters[player]
	if masterState then
		for _, h in pairs(masterState.DeployedHeroes) do
			h.RespawnAt = nil
			h.CurrentHP = h.MaxHP
			h.State = "FOLLOW_MASTER"
			ActiveHeroesByNetId[h.NetId] = h
		end
		masterState.IsSquadWiped = false
		masterState.CanCollectLoot = true
		if player.Character then
			player.Character:SetAttribute("SquadWiped", false)
		end
		SquadWipeStateRemote:FireClient(player, false)
	end

	local dm = getDataManager()
	local profile = dm.GetProfile(player)
	if profile then
		for _, hero in pairs(profile.Heroes) do
			hero.ComaUntilTimestamp = 0
		end
		dm.SyncProfile(player)
	end
	syncSquadStatus(player)
	broadcastMetadata(nil)
end

-- Phase 6: a floor transition no longer restores the squad. Downed heroes stand back up at a fraction of their HP
-- and standing heroes keep whatever damage they carry. (Going home still calls restoreSquadOnPlot.)
local function reviveDownedOnTransition(player: Player)
	SquadMovement.Reset(player)
	local masterState = ActiveMasters[player]
	if not masterState then return end
	local revived = 0
	for _, h in pairs(masterState.DeployedHeroes) do
		if h.State == "COMA" or h.CurrentHP <= 0 then
			h.CurrentHP = math.max(1, math.floor(h.MaxHP * TowerHardcore.ReviveHPFraction))
			h.State = "FOLLOW_MASTER"
			ActiveHeroesByNetId[h.NetId] = h
			revived += 1
		end
	end
	masterState.IsSquadWiped = false
	masterState.CanCollectLoot = true
	if player.Character then
		player.Character:SetAttribute("SquadWiped", false)
	end
	SquadWipeStateRemote:FireClient(player, false)
	if revived > 0 then
		getDataManager().SendToast(player, string.format("%d hero%s revived|Back at %d%% HP", revived, if revived == 1 then "" else "es", math.round(TowerHardcore.ReviveHPFraction * 100)), "SUCCESS")
	end
	syncSquadStatus(player)
	broadcastMetadata(nil)
end



--============================================================================
--============================================================================
-- PHYSICAL CONTESTED LOOT SYSTEM (3D MESH ASSETS & OVERHEAD HOLDING)
--============================================================================

local challengeThief: (hunter: Player, thief: Player) -> () -- defined with the bounty duels below
local challengeCarrier: (challenger: Player, carrier: Player) -> () -- defined with the bounty duels below
local refreshStealPrompt: (player: Player, now: number) -> () -- defined with the bounty duels below

-- [Loot Thief] marker: a character attribute for game logic, a nameplate everyone can see, and the
-- bounty prompt (F) other Masters use to challenge the thief. The thief's own client hides the prompt.
local function applyThiefTag(player: Player)
	local char = player.Character
	if not char then return end
	local flagged = (ThiefFlagUntil[player] or 0) > os.clock()
	char:SetAttribute("IsLootThief", flagged)
	-- Only a public bounty carries the Claim Bounty prompt: a Rival lesson's theft is private (A7).
	local public = false
	for _, contest in pairs(Contests) do
		if contest.ThiefUserId == player.UserId and contest.Status == "CONTESTED" and not contest.Training and contest.Kind ~= "CARRY" then
			public = true
		end
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	local bountyPrompt = root and root:FindFirstChild("BountyPrompt")
	if bountyPrompt and not public then
		bountyPrompt:Destroy()
		bountyPrompt = nil
	end
	if flagged and public and root and not bountyPrompt then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "BountyPrompt"
		prompt.ActionText = "Claim Bounty"
		prompt.ObjectText = player.DisplayName .. " [Loot Thief]"
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = LootDuel.CHALLENGE_RANGE
		prompt.RequiresLineOfSight = false
		prompt.Triggered:Connect(function(hunter: Player)
			challengeThief(hunter, player)
		end)
		prompt.Parent = root
	elseif not flagged and bountyPrompt then
		bountyPrompt:Destroy()
	end
	local head = char:FindFirstChild("Head")
	local tag = head and head:FindFirstChild("LootThiefTag")
	if flagged and head and not tag then
		local bb = Instance.new("BillboardGui")
		bb.Name = "LootThiefTag"
		bb.Size = UDim2.fromOffset(150, 30)
		bb.StudsOffset = Vector3.new(0, 3.2, 0)
		bb.AlwaysOnTop = true
		bb.MaxDistance = 220
		-- No plate: inked crimson type only, so it never hides the thief's squad.
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = "LOOT THIEF"
		label.TextColor3 = Color3.fromRGB(255, 96, 96)
		label.TextSize = 18
		label.Parent = bb
		GildedGrimoire.StyleText(label, "Title")
		bb.Parent = head
	elseif not flagged and tag then
		tag:Destroy()
	end
end

-- The flag lasts as long as the thief's newest open contest.
local function refreshThiefFlag(player: Player)
	local latest = 0
	for _, contest in pairs(Contests) do
		-- A carry challenge's defender isn't a thief: only a theft's bounty flags one.
		if contest.ThiefUserId == player.UserId and contest.Kind ~= "CARRY" and (contest.Status == "CONTESTED" or contest.Status == "DUELING") then
			latest = math.max(latest, contest.ExpiresAt)
		end
	end
	ThiefFlagUntil[player] = if latest > os.clock() then latest else nil
	applyThiefTag(player)
end

local function closeContestPrompt(contest: LootDuel.Contest)
	local notified: { [number]: boolean } = {}
	for victimId in pairs(contest.Victims) do
		notified[victimId] = true
		local victim = Players:GetPlayerByUserId(victimId)
		if victim then
			LootContestedRemote:FireClient(victim, {
				Kind = "CLEAR",
				ContestId = contest.SatchelUserId,
				ThiefUserId = contest.ThiefUserId,
				DropId = contest.DropId,
			})
		end
	end
	if contest.OwnerUserId ~= 0 and not notified[contest.OwnerUserId] then
		local owner = Players:GetPlayerByUserId(contest.OwnerUserId)
		if owner then
			LootContestedRemote:FireClient(owner, {
				Kind = "CLEAR",
				ContestId = contest.SatchelUserId,
				ThiefUserId = contest.ThiefUserId,
				DropId = contest.DropId,
			})
		end
	end
end

local function findContestForDrop(dropId: number): LootDuel.Contest?
	for _, contest in pairs(Contests) do
		if contest.StolenIds[dropId] or contest.DropId == dropId then
			return contest
		end
	end
	return nil
end

local function victimStillRobbed(contest: LootDuel.Contest, victimUserId: number): boolean
	local relics = _G.RelicService
	for id in pairs(contest.StolenIds) do
		local r = relics and relics.GetRelic and relics.GetRelic(id)
		if r and r.KillerUserId == victimUserId then
			return true
		end
	end
	return false
end

-- Runs on every relic pickup. Returns true when the pickup was a theft (and opened or updated a bounty).
registerPickup = function(player: Player, dropId: number, killerUserId: number, killerName: string, label: string): boolean
	local dm = getDataManager()
	local now = os.clock()
	if not LootDuel.IsTheft(killerUserId, player.UserId) then
		-- The owner took their drop back without a fight: remove it from any thief's contest.
		local contest = findContestForDrop(dropId)
		if contest and contest.Status == "CONTESTED" and contest.Kind ~= "CARRY" then
			local empty = LootDuel.RemoveStolen(contest, dropId)
			if contest.Victims[player.UserId] and not victimStillRobbed(contest, player.UserId) then
				contest.Victims[player.UserId] = nil
				LootContestedRemote:FireClient(player, {
					Kind = "CLEAR",
					ContestId = contest.SatchelUserId,
					ThiefUserId = contest.ThiefUserId,
					DropId = dropId,
				})
			end
			if empty then
				contest.Status = "RESOLVED"
				closeContestPrompt(contest)
				if Contests[contest.SatchelUserId] == contest then
					Contests[contest.SatchelUserId] = nil
				end
				local thief = Players:GetPlayerByUserId(contest.ThiefUserId)
				if thief then refreshThiefFlag(thief) end
			end
		end
		return false
	end

	-- A re-steal moves this drop id off the old thief's contest onto the new thief's satchel contest.
	local previous = findContestForDrop(dropId)
	if previous and previous.SatchelUserId ~= player.UserId and previous.Status == "CONTESTED" and previous.Kind ~= "CARRY" then
		local prevEmpty = LootDuel.RemoveStolen(previous, dropId)
		if prevEmpty then
			previous.Status = "EXPIRED"
			closeContestPrompt(previous)
			if Contests[previous.SatchelUserId] == previous then
				Contests[previous.SatchelUserId] = nil
			end
		end
		local previousThief = Players:GetPlayerByUserId(previous.ThiefUserId)
		if previousThief then refreshThiefFlag(previousThief) end
	end

	local relic = _G.RelicService and _G.RelicService.GetRelic(dropId)
	local isTraining = relic ~= nil and relic.TrainingFor == player.UserId
	local contest = Contests[player.UserId]
	if contest and contest.Status == "CONTESTED" and contest.Kind ~= "CARRY" and (contest.Training == true) == isTraining then
		LootDuel.AddStolen(contest, dropId, killerUserId, now)
	else
		contest = LootDuel.NewContest(dropId, killerUserId, player.UserId, now)
		contest.Training = isTraining
		Contests[player.UserId] = contest
	end
	refreshThiefFlag(player)

	local victimPlayer = Players:GetPlayerByUserId(killerUserId)
	-- The bounty is public: every other Master on the floor can hunt the thief down. A Rival
	-- lesson's bounty is private: only the Rival comes for it.
	local thiefState = Tower.GetState(player)
	for _, other in Players:GetPlayers() do
		if not contest.Training and other ~= player and other ~= victimPlayer and Tower.Same(Tower.GetState(other), thiefState) then
			dm.SendToast(other, string.format("Bounty on %s|Stole %s's %s · Press F nearby", player.DisplayName, killerName, label), "INFO")
		end
	end
	if victimPlayer then
		dm.SendToast(victimPlayer, string.format("%s stolen|%s took it · Press F nearby to duel", label, player.DisplayName), "WARN")
		LootContestedRemote:FireClient(victimPlayer, {
			Kind = "STOLEN",
			ContestId = player.UserId,
			DropId = dropId,
			ThiefUserId = player.UserId,
			ThiefName = player.DisplayName,
			Label = label,
			Seconds = LootDuel.THIEF_FLAG_SECONDS,
		})
	end
	-- A Core or Heart theft is server news with a Hunt button (B1); smaller relics stay floor news.
	local relicSpec = relic and RelicConfig[relic.TierId]
	local baseTier = relicSpec and relicSpec.BaseTierId
	if not contest.Training and (baseTier == "ABYSSAL_CORE" or baseTier == "CALAMITY_HEART") and dm.PostNews then
		dm.PostNews({ Kind = "THEFT", ActorUserId = player.UserId, ActorName = player.DisplayName,
			TargetUserId = killerUserId, TargetName = killerName, ItemName = label, FloorId = thiefState.FloorId },
			LootDuel.THIEF_FLAG_SECONDS)
	end
	if contest.Training then
		dm.SendToast(player, string.format("You're a Loot Thief|%s is coming for it", killerName), "WARN")
	else
		dm.SendToast(player, string.format("You're a Loot Thief|%s's %s · Anyone can duel you for it", killerName, label), "WARN")
	end
	if dm.ReportMilestone then dm.ReportMilestone(player, "FirstTheft") end
	if dm.ReportProgress then dm.ReportProgress(player, "RelicStolen") end -- the guide's Steal step
	-- Reputation (B6): a fair theft counts toward the thief track and Top Thieves (not a lesson, and
	-- not low-floor farming).
	if dm.RecordNotoriety then
		local profile = dm.GetProfile(player)
		local farming = NotorietyRules.Overlevel(if profile then profile.HighestClearedFloor or 0 else 0, thiefState.FloorId)
		dm.RecordNotoriety(player, "THEFT", killerUserId, contest.Training or farming)
	end
	return true
end

-- Relics live in RelicService; it reports every pickup here so stealing one opens or updates a bounty.
-- Contests are keyed by the defending thief's UserId (SatchelUserId).
function CombatSimulation.ReportRelicPickup(player: Player, relicId: number, killerUserId: number?, label: string): boolean
	local killer = killerUserId and Players:GetPlayerByUserId(killerUserId)
	local relic = _G.RelicService and _G.RelicService.GetRelic(relicId)
	local name = if killer then killer.DisplayName elseif relic and relic.KillerName then relic.KillerName else "another Master"
	return registerPickup(player, relicId, killerUserId or 0, name, label)
end

-- 5. MOB DEATH & RELIC DROPS
--============================================================================

local function awardParticipationXP(mob: SimMob)
	local hits = ProgressionHits[mob.NetId]
	ProgressionHits[mob.NetId] = nil
	if not hits then return end
	local now = os.clock()
	local cfg = PitBalance.CombatXP
	local role = (mob :: any).Role
	-- Economy Step 7: amounts per Master (the curve is a per-player key, and a boss's first clear is per Master). Read
	-- now, before the boss reward below records the clear.
	local amounts: { [Player]: { number } } = {}
	local function amountFor(owner: Player): { number }
		local known = amounts[owner]
		if known then return known end
		local settings = { Curve = EconomyTuning:Get("CombatXpCurve", owner) == true, Growth = EconomyTuning:Get("CombatXpFloorGrowth", owner) }
		local firstClear = false
		if role == "BOSS" and settings.Curve then
			local profile = getDataManager().GetProfile and getDataManager().GetProfile(owner)
			firstClear = profile ~= nil and type(mob.FloorId) == "number" and mob.FloorId > (profile.HighestClearedFloor or 0)
		end
		local amount, cap = CombatXpRules.Amount(cfg, role, mob.FloorId, settings, firstClear)
		known = { amount, cap }
		amounts[owner] = known
		return known
	end
	for _, contribution in pairs(hits) do
		if typeof(contribution.Owner) == "Instance" and contribution.Owner:IsA("Player") then amountFor(contribution.Owner) end
	end
	-- Defer profile changes until the current death/tick finishes iterating entities.
	task.defer(function()
		local dm = getDataManager()
		if not dm.GrantCombatXP then return end
		for netId, contribution in pairs(hits) do
			local hero = ActiveHeroesByNetId[netId]
			local owner = hero and hero.Owner
			local character = owner and owner.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if hero and owner and owner.Parent == Players and contribution.Owner==owner and contribution.HeroUUID==hero.HeroUUID and contribution.EntityGeneration==hero.EntityGeneration and Tower.Same(contribution,mob) and humanoid and humanoid.Health > 0
				and hero.State ~= "COMA" and hero.CurrentHP > 0
				and (Tower.GetState(owner).SquadAssignment == mob.FloorId or now - (ProgressionActivity[owner] or -math.huge) <= cfg.ActivityWindow)
				and now - contribution.At <= cfg.ParticipationWindow
				and contribution.Damage >= mob.MaxHP * cfg.MinimumDamageFraction
				and now - (ProgressionAwards[netId] or -math.huge) >= cfg.AwardCooldown then
				ProgressionAwards[netId] = now
				local grant = amountFor(owner)
				local granted, result = dm.GrantCombatXP(owner, hero.HeroUUID, grant[1], grant[2])
				if granted and type(result) == "table" then Tower.RecordSquadLoot(owner, mob.FloorId, "HeroXp", result.Awarded) end
			end
		end
	end)
end

local function handleMobDeath(mob: SimMob, killerPlayer: Player)
	if (mob :: any).TowerEnemy then
		if BossFights then BossFights:MobDied(mob, workspace:GetServerTimeNow()) end
		Encounters:Death(mob,killerPlayer)
		return
	end
	if not mob.IsAlive then return end
	mob.IsAlive = false
	awardParticipationXP(mob)
	ActiveMobsByNetId[mob.NetId] = nil
	broadcastMetadata(nil)
end

--============================================================================
-- 6. MASTER COMMAND HANDLERS ([CLICK] FOCUS, [Q] OVERDRIVE, [E] RECALL)
--============================================================================

--============================================================================
-- 6a. BOUNTY DUELS (GDD 6.1)
-- Any Master except the thief (the robbed owner included) walks up to a [Loot Thief] and presses F;
-- both squads fight on a floating hex arena above the floor while their Masters wait in place.
-- Nobody is wiped, teleported or loses progress: heroes return to their pre-duel HP afterwards, the
-- winner takes the drop and the loser (hunter or thief) is locked out of it.
--============================================================================

local DUEL_MOVE_SPEED = 18.0
local performHeroAttack: (simHero: SimHero, targetPos: Vector3, targetMob: SimMob?, targetEnemyHero: SimHero?, distToTarget: number, now: number, dt: number, isOverdrive: boolean) -> ()

local function duelSquad(duel: Duel, side: LootDuel.Side): DuelSquad
	return if side == "A" then duel.Sides.A else duel.Sides.B
end

local function liveDuelHeroes(squad: DuelSquad): { SimHero }
	local alive = {}
	for _, h in squad.Heroes do
		if ActiveHeroesByNetId[h.NetId] == h and h.State ~= "COMA" and h.CurrentHP > 0 then
			table.insert(alive, h)
		end
	end
	return alive
end

local function squadHpFraction(squad: DuelSquad): number
	local total = 0
	for _, h in liveDuelHeroes(squad) do
		total += h.CurrentHP / math.max(1, h.MaxHP)
	end
	return total
end

local function sendDuelState(duel: Duel, payload: { [string]: any })
	for _, side in { "A", "B" } :: { LootDuel.Side } do
		local squad = duelSquad(duel, side)
		if squad.Player.Parent == Players then
			local message = table.clone(payload)
			message.DuelId = duel.Id
			message.Side = side
			message.AliveA = #liveDuelHeroes(duel.Sides.A)
			message.AliveB = #liveDuelHeroes(duel.Sides.B)
			DuelStateRemote:FireClient(squad.Player, message)
		end
	end
end

-- Masters wait where they stand for the duel: no walking off to bank the contested drop.
local function freezeMaster(squad: DuelSquad)
	local hum = squad.Player.Character and squad.Player.Character:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	squad.Frozen = { Humanoid = hum, WalkSpeed = hum.WalkSpeed, JumpPower = hum.JumpPower, JumpHeight = hum.JumpHeight }
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	hum.JumpHeight = 0
end

local function thawMaster(squad: DuelSquad)
	local frozen = squad.Frozen
	squad.Frozen = nil
	if frozen and frozen.Humanoid.Parent then
		frozen.Humanoid.WalkSpeed = frozen.WalkSpeed
		frozen.Humanoid.JumpPower = frozen.JumpPower
		frozen.Humanoid.JumpHeight = frozen.JumpHeight
	end
end

-- A contested relic either lies on the floor or rides in someone's back satchel.
local function findDrop(dropId: number): (any?, Player?)
	local relics = _G.RelicService
	local relic = relics and relics.GetRelic and relics.GetRelic(dropId)
	if relic then
		return relic, relic.Carrier
	end
	return nil, nil
end

local function collectStolenDrops(contest: LootDuel.Contest): { any }
	local out = {}
	for dropId in pairs(contest.StolenIds) do
		local r = findDrop(dropId)
		if r then
			table.insert(out, r)
		end
	end
	return out
end

local function collectContestSatchel(player: Player): { any }
	local relics = _G.RelicService
	local satchel = if relics and relics.GetSatchel then relics.GetSatchel(player) else {}
	local out = {}
	for _, r in ipairs(satchel) do
		if not r.ProtectedForUserId and not r.TrainingFor then
			table.insert(out, r)
		end
	end
	return out
end

-- Picks the duel's prize relics from the loser's satchel (symmetric stakes).
-- If a defeated thief carries nothing, falls back to their stolen relics still lying on the floor.
local function pickDuelPrize(duel: Duel, winnerSide: LootDuel.Side): { any }
	local contest = duel.Contest
	if contest.Training then
		local r = findDrop(contest.DropId)
		return if r then { r } else {}
	end
	local loserSide: LootDuel.Side = if winnerSide == "A" then "B" else "A"
	local loserSquad = duelSquad(duel, loserSide)
	if loserSquad.Rival then
		return {}
	end
	local loserPlayer = loserSquad.Player
	local pool = collectContestSatchel(loserPlayer)
	if #pool == 0 and loserPlayer.UserId == contest.ThiefUserId and contest.Kind ~= "CARRY" then
		pool = collectStolenDrops(contest)
	end
	return LootDuel.PickPrize(pool)
end

-- A duel side's power as it will fight (after the Attunement clamp): Squad Power's 10 x DPS + HP.
local function duelSidePower(squad: DuelSquad): number
	local total = 0
	for _, h in squad.Heroes do
		total += 10 * h.EffectiveATK / math.max(0.1, h.AttackInterval) + h.MaxHP
	end
	return math.round(total)
end

-- Other Masters on the duel's floor can watch it (B2): they get the arena, and a notice when it ends.
local function notifyWatchers(duel: Duel, payload: { [string]: any })
	local a, b = duel.Sides.A.Player, duel.Sides.B.Player
	for _, other in Players:GetPlayers() do
		if other ~= a and other ~= b and not DuelByPlayer[other] then
			local state = Tower.GetState(other)
			if state.FloorId == duel.FloorId then
				local message = table.clone(payload)
				message.DuelId = duel.Id
				DuelStateRemote:FireClient(other, message)
			end
		end
	end
end

local function startDuel(owner: Player, contest: LootDuel.Contest?): (boolean, string?)
	-- `owner` is the bounty hunter (side A); the thief defends as side B. The hunter may be a
	-- server-run rival (newRival): it has no character, profile or tower state of its own.
	local rival: Rival? = if isRival(owner) then (owner :: any) else nil
	local ok, reason = LootDuel.CanChallenge(contest, owner.UserId, os.clock())
	if not ok or not contest then return false, reason end
	if not ok then return false, reason end
	local thief = Players:GetPlayerByUserId(contest.ThiefUserId)
	if not thief then return false, "The thief has left the server." end
	if DuelByPlayer[owner] or DuelByPlayer[thief] then return false, "One of you is already in a duel." end
	if Tower.IsTransitioning(owner) or Tower.IsTransitioning(thief) then return false, "Wait until both Masters have finished travelling." end
	local ownerState = if rival then { FloorId = rival.FloorId, RoomGeneration = rival.RoomGeneration } else Tower.GetState(owner)
	local thiefState = Tower.GetState(thief)
	if ownerState.FloorId == 0 or not Tower.Same(ownerState, thiefState) then
		return false, string.format("%s is not on your floor.", thief.DisplayName)
	end
	local relics = _G.RelicService
	local defenderSatchel = if relics and relics.GetSatchel then relics.GetSatchel(thief) else {}
	local groundStolen = if contest.Kind ~= "CARRY" then collectStolenDrops(contest) else {}
	if #defenderSatchel == 0 and #groundStolen == 0 then
		return false, "The stolen drop is gone."
	end
	local challengerSatchel = if not rival and relics and relics.GetSatchel then relics.GetSatchel(owner) else {}
	local lockedById: { [number]: any } = {}
	local lockedRelics: { any } = {}
	local function trackLocked(list: { any })
		for _, r in ipairs(list) do
			if r and r.RelicId and not lockedById[r.RelicId] then
				lockedById[r.RelicId] = r
				table.insert(lockedRelics, r)
			end
		end
	end
	trackLocked(defenderSatchel)
	trackLocked(challengerSatchel)
	trackLocked(groundStolen)
	local ownerPos = if rival then rival.Position else getMasterRootPosition(owner)
	local thiefPos = getMasterRootPosition(thief)
	local room = Tower.GetRoom(ownerState.FloorId)
	if (not rival and not ActiveMasters[owner]) or not ActiveMasters[thief] or not ownerPos or not thiefPos or not room then
		return false, "The duel cannot start right now."
	end

	local squads: { [string]: DuelSquad } = {}
	for side, player in { A = owner, B = thief } do
		local heroes = {}
		local roster = if rival and player == owner then rival.Heroes else ActiveMasters[player].DeployedHeroes
		for _, h in pairs(roster) do
			if LootDuel.CanFightAt(h, ownerState) then
				table.insert(heroes, h)
			end
		end
		if #heroes == 0 then
			return false, string.format("%s has no heroes standing on this floor.", if player == owner then "Your squad" else player.DisplayName)
		end
		table.sort(heroes, function(a, b) return a.SlotIndex < b.SlotIndex end)
		squads[side] = { Player = player, Heroes = heroes, Saved = {}, Rival = rival ~= nil and player == owner }
	end

	-- The arena floats just under the room's ceiling bound above the owner, so it stays inside
	-- the room-local replication bounds and clear of all floor geometry.
	local margin = DuelArena.Radius() + 10
	local localPos = ownerPos - room.Origin
	local min, max = room.Bounds.Min, room.Bounds.Max
	local cx = if min.X + margin < max.X - margin then math.clamp(localPos.X, min.X + margin, max.X - margin) else (min.X + max.X) / 2
	local cz = if min.Z + margin < max.Z - margin then math.clamp(localPos.Z, min.Z + margin, max.Z - margin) else (min.Z + max.Z) / 2
	local center = room.Origin + Vector3.new(cx, max.Y - LootDuel.ARENA_LIFT, cz)
	local delta = Vector3.new(thiefPos.X - ownerPos.X, 0, thiefPos.Z - ownerPos.Z)
	local forward = if delta.Magnitude > 0.5 then delta.Unit else Vector3.new(0, 0, 1)

	local id = NextDuelId
	NextDuelId += 1
	local now = os.clock()
	local duel: Duel = {
		Id = id,
		Contest = contest,
		FloorId = ownerState.FloorId,
		Center = center,
		Forward = forward,
		Arena = DuelArena.Build(id, center, forward),
		Phase = "INTRO",
		FightAt = now + LootDuel.DUEL_INTRO_SECONDS,
		EndsAt = now + LootDuel.DUEL_INTRO_SECONDS + LootDuel.DUEL_MAX_SECONDS,
		OutroUntil = 0,
		Sides = { A = squads.A, B = squads.B },
		Winner = nil,
		LockedRelics = lockedRelics,
		PrizeRelics = nil,
	}

	local duelCap = math.huge
	for _, side in { "A", "B" } :: { LootDuel.Side } do
		local squad = duelSquad(duel, side)
		local sideProfile = if squad.Rival then nil else getDataManager().GetProfile(squad.Player)
		local maxFloor = if squad.Rival then (squad.Player :: any).MaxFloorReached else sideProfile and sideProfile.MaxFloorReached
		duelCap = math.min(duelCap, StatFormulas.GetAttunementCap(maxFloor))
	end

	local frame = DuelArena.Frame(center, forward)
	for _, side in { "A", "B" } :: { LootDuel.Side } do
		local squad = duelSquad(duel, side)
		local archetypes = {}
		for i, h in squad.Heroes do
			archetypes[i] = h.Archetype or "Striker"
		end
		local facing = if side == "A" then forward else -forward
		for slot, index in LootDuel.FormationOrder(archetypes) do
			local h = squad.Heroes[index]
			squad.Saved[h] = { HP = h.CurrentHP, State = h.State, Stamina = h.Stamina, BarrierHP = h.BarrierHP,
				BarrierExpires = h.BarrierExpires, AttackCount = h.AttackCount, FloorId = h.FloorId,
				ATK = h.EffectiveATK, MaxHP = h.MaxHP }
			-- Rift Attunement in a duel: both squads are held to the lower of the two Masters' caps, so a premium
			-- squad cannot simply out-power a Master who has climbed less. Restored from Saved when the duel ends.
			local tick = math.ceil(math.max(TICK_INTERVAL, h.AttackInterval) / TICK_INTERVAL - 1e-10) * TICK_INTERVAL
			-- Damage and HP are capped apart (StatFormulas.SplitAttunement), as in the tower.
			local atkF, hpF = StatFormulas.SplitAttunement(10 * (h.EffectiveATK / tick), h.MaxHP, duelCap,
				StatFormulas.GetAttunementHPShare(h.TemplateId))
			if atkF < 1 or hpF < 1 then
				h.EffectiveATK = math.max(1, math.round(h.EffectiveATK * atkF))
				h.MaxHP = math.max(1, math.round(h.MaxHP * hpF))
				h.BaseMaxHP = h.MaxHP
				h.CurrentHP = math.min(h.MaxHP, math.max(1, math.round(h.CurrentHP * hpF)))
			else
				h.BaseMaxHP = h.MaxHP
			end
			if contest.Kind == "CARRY" then
				-- Carry duels start at full HP (restored from Saved afterwards), so nobody can ambush a
				-- carrier whose squad a boss or a camp has just worn down.
				h.CurrentHP = h.MaxHP
			end
			HeroNavigation.Clear(h)
			h.DuelId, h.DuelSide = id, side
			h.Position = frame:PointToWorldSpace(LootDuel.SlotLocal(side, slot)) + Vector3.new(0, DuelArena.StandHeight, 0)
			h.Yaw = math.atan2(-facing.X, -facing.Z)
			h.TargetNetId = nil
			h.State = "FOLLOW_MASTER"
			h.AttackCooldown = 0.4
			h.PacifiedUntil = 0
			h.BarrierHP, h.BarrierExpires = 0, 0
			h.MaxHPBuffMult, h.MaxHPBuffExpires = nil, nil
			h.EntityGeneration += 1
			for _, other in pairs(ActiveHeroesByNetId) do
				if other.TargetNetId == h.NetId and other.DuelId ~= id then other.TargetNetId = nil end
			end
		end
		freezeMaster(squad)
		SquadMovement.Reset(squad.Player)
		DuelByPlayer[squad.Player] = duel
	end

	Duels[id] = duel
	contest.Status = "DUELING"
	contest.ChallengerUserId = owner.UserId
	local duelSpan = LootDuel.DUEL_INTRO_SECONDS + LootDuel.DUEL_MAX_SECONDS + LootDuel.DUEL_OUTRO_SECONDS
	for _, locked in ipairs(lockedRelics) do
		locked.DuelLocked = true
		-- Ground relics push back their despawn clock while fought over (carried relics already pause despawn).
		if locked.Carrier == nil and type(locked.DespawnAt) == "number" then
			locked.DespawnAt += duelSpan
		end
	end
	closeContestPrompt(contest)
	notifyWatchers(duel, {
		Kind = "NEARBY", Center = center, Forward = forward, NameA = owner.DisplayName, NameB = thief.DisplayName,
		EndsAt = Workspace:GetServerTimeNow() + LootDuel.DUEL_INTRO_SECONDS + LootDuel.DUEL_MAX_SECONDS,
	})
	sendDuelState(duel, {
		Kind = "START",
		DuelKind = contest.Kind, -- "CARRY" or nil (a bounty); the HUD titles the duel by it
		UserIdA = owner.UserId, UserIdB = thief.UserId, -- the intro card's headshots (a rival's id is negative)
		PowerA = duelSidePower(duel.Sides.A), PowerB = duelSidePower(duel.Sides.B),
		Center = center,
		Forward = forward,
		Radius = DuelArena.Radius(),
		NameA = owner.DisplayName,
		NameB = thief.DisplayName,
		FightAt = Workspace:GetServerTimeNow() + LootDuel.DUEL_INTRO_SECONDS,
		EndsAt = Workspace:GetServerTimeNow() + LootDuel.DUEL_INTRO_SECONDS + LootDuel.DUEL_MAX_SECONDS,
	})
	local dm = getDataManager()
	local stakesLine = if contest.Training then "Winner takes the drop" else "Winner takes up to 2 relics"
	if not rival then dm.SendToast(owner, string.format("Duel: %s|%s", thief.DisplayName, stakesLine), "WARN") end
	dm.SendToast(thief, string.format("Duel: %s|%s", owner.DisplayName, stakesLine), "WARN")
	if dm.ReportMilestone then
		if not rival then dm.ReportMilestone(owner, "FirstDuel") end
		dm.ReportMilestone(thief, "FirstDuel")
	end
	broadcastMetadata(nil)
	return true, nil
end

-- Hero-vs-hero damage inside a duel. KOs here never trigger a squad wipe.
local function duelDamage(victim: SimHero, amount: number, kind: string, overdrive: boolean)
	local duel = victim.DuelId and Duels[victim.DuelId]
	if not duel or duel.Phase ~= "FIGHT" or victim.State == "COMA" or victim.CurrentHP <= 0 then return end
	local now = os.clock()
	local damage = amount * LootDuel.DUEL_DAMAGE_SCALE
	if victim.DefenseShredUntil and now < victim.DefenseShredUntil then
		damage *= 1.20
	end
	damage = math.max(1, math.round(damage))
	local barrier = victim.BarrierHP or 0
	if barrier > 0 and (victim.BarrierExpires or 0) > now then
		local absorbed = math.min(barrier, damage)
		victim.BarrierHP = barrier - absorbed
		damage -= absorbed
	end
	local actual = math.min(victim.CurrentHP, damage)
	victim.CurrentHP = math.max(0, victim.CurrentHP - damage)
	Tower.BroadcastAt(CombatVFXRemote, victim, kind, victim.Position, actual, overdrive, true)
	if victim.CurrentHP <= 0 then
		HeroNavigation.Clear(victim)
		victim.State = "COMA"
		victim.TargetNetId = nil
		Tower.BroadcastAt(CombatVFXRemote, victim, "HERO_COMA", victim.Position, victim.NetId)
		sendDuelState(duel, { Kind = "SCORE" })
	end
end

-- Duel heroes skip leash, navigation and mob acquisition: they walk straight across the flat
-- arena at the nearest standing enemy (or whoever taunted them) and fight with their own kit.
local function stepDuelHero(simHero: SimHero, dt: number, now: number)
	local duel = simHero.DuelId and Duels[simHero.DuelId]
	if not duel or duel.Phase ~= "FIGHT" or simHero.State == "COMA" then return end
	if simHero.TauntExpires and now >= simHero.TauntExpires then
		if simHero.TargetNetId == simHero.TauntedByNetId then
			simHero.TargetNetId = nil
		end
		simHero.TauntedByNetId = nil
		simHero.TauntExpires = nil
	end
	if simHero.MaxHPBuffExpires and now >= simHero.MaxHPBuffExpires then
		simHero.MaxHPBuffExpires = nil
		simHero.MaxHPBuffMult = nil
		if simHero.BaseMaxHP then
			simHero.MaxHP = simHero.BaseMaxHP
			simHero.CurrentHP = math.min(simHero.CurrentHP, simHero.MaxHP)
		end
	end
	local enemies = liveDuelHeroes(duelSquad(duel, if simHero.DuelSide == "A" then "B" else "A"))
	local target: SimHero? = nil
	for _, enemy in enemies do
		if enemy.NetId == simHero.TargetNetId then target = enemy end
	end
	if not target then
		local best = math.huge
		for _, enemy in enemies do
			local d = getHorizontalDistance(simHero.Position, enemy.Position)
			if d < best then best, target = d, enemy end
		end
	end
	if not target or not Tower.Same(simHero, target) then return end
	simHero.TargetNetId = target.NetId
	local delta = target.Position - simHero.Position
	local flat = Vector3.new(delta.X, 0, delta.Z)
	local dist = flat.Magnitude
	if dist > 0.01 then
		simHero.Yaw = math.atan2(-flat.X, -flat.Z)
	end
	if dist > simHero.AttackRange then
		simHero.State = "MOVE_TO_TARGET"
		local step = math.min(dist - simHero.AttackRange * 0.85, DUEL_MOVE_SPEED * dt)
		simHero.Position += flat.Unit * math.max(0, step)
		return
	end
	simHero.State = "ATTACKING"
	performHeroAttack(simHero, target.Position, nil, target, dist, now, dt, false)
end

-- Skill context for a duel hero: the opposing squad stands in for the mob list.
local function duelSkillContext(simHero: SimHero, now: number): HeroSkillEffects.Context
	local duel = simHero.DuelId and Duels[simHero.DuelId]
	local enemies, allies = {}, {}
	if duel then
		for _, h in liveDuelHeroes(duelSquad(duel, if simHero.DuelSide == "A" then "B" else "A")) do
			enemies[h.NetId] = h
		end
		for _, h in duelSquad(duel, simHero.DuelSide or "A").Heroes do
			allies[h.HeroUUID] = h
		end
	end
	return {
		Mobs = enemies,
		Squad = allies,
		Now = now,
		Same = Tower.Same,
		IsCombatSafe = function(): boolean return false end,
		Broadcast = function(context: any, kind: string, position: Vector3, amount: number, overdrive: boolean, incoming: boolean)
			Tower.BroadcastAt(CombatVFXRemote, context, kind, position, amount, overdrive, incoming)
		end,
		HandleMobDeath = function() end,
		Eligible = function(target: any): boolean
			return target.DuelId == simHero.DuelId and target.State ~= "COMA" and target.CurrentHP > 0
		end,
		Damage = function(target: any, amount: number)
			duelDamage(target, amount, "HIT_SPARK", false)
		end,
		Taunt = function(target: any, attacker: any, duration: number)
			target.TargetNetId = attacker.NetId
			target.TauntedByNetId = attacker.NetId
			target.TauntExpires = now + duration
		end,
	}
end

-- Hands the picked prize relics (highest value + 1 random other) to the duel's winner.
-- The loser is locked out of those prize relics for good (LootDuel.Resolve), while keeping any
-- remaining relics in their satchel. Anything over the winner's capacity lands at their feet.
local function applyDuelOutcome(duel: Duel)
	local contest = duel.Contest
	local winnerSide: LootDuel.Side = duel.Winner or "B"
	local winnerSquad = duelSquad(duel, winnerSide)
	local loserSquad = duelSquad(duel, if winnerSide == "A" then "B" else "A")
	local winner = winnerSquad.Player
	local loser = loserSquad.Player

	-- Unlock every relic from both satchels that was frozen for this duel.
	for _, locked in ipairs(duel.LockedRelics) do
		locked.DuelLocked = nil
	end

	local rawPrizes = duel.PrizeRelics or pickDuelPrize(duel, winnerSide)
	local prizeRelics: { any } = {}
	local prizeIds: { number } = {}
	for _, r in ipairs(rawPrizes) do
		local live = r and r.RelicId and findDrop(r.RelicId)
		if live then
			table.insert(prizeRelics, live)
			table.insert(prizeIds, live.RelicId)
		end
	end

	LootDuel.Resolve(contest, prizeRelics, winner.UserId)
	for _, record in ipairs(prizeRelics) do
		record.KillerName = winner.DisplayName
	end
	if Contests[contest.SatchelUserId] == contest then
		Contests[contest.SatchelUserId] = nil
	end

	local dm = getDataManager()
	local now = os.clock()
	-- A Rival lesson never ends on a loss (A7): the Rival lets the relic go and the thief keeps it,
	-- shielded like any duel's winner.
	if contest.Training and winnerSquad.Rival and loser.Parent == Players then
		for _, record in ipairs(prizeRelics) do
			record.KillerUserId, record.KillerName = loser.UserId, loser.DisplayName
			if record.LockedOut then record.LockedOut[loser.UserId] = nil end
		end
		CarryShieldUntil[loser] = now + LootDuel.CARRY_SHIELD_SECONDS
		dm.SendToast(loser, "Rival lets it go|The relic is yours · Bank it", "INFO")
		if dm.ReportProgress then dm.ReportProgress(loser, "DuelLesson") end
		local thief = Players:GetPlayerByUserId(contest.ThiefUserId)
		if thief then refreshThiefFlag(thief) end
		closeContestPrompt(contest)
		return
	end

	if #prizeIds > 0 and winner.Parent == Players and _G.RelicService then
		if _G.RelicService.GiveRelicsTo then
			_G.RelicService.GiveRelicsTo(winner, prizeIds)
		else
			for _, id in ipairs(prizeIds) do
				_G.RelicService.GiveRelicTo(winner, id)
			end
		end
	end

	-- Whoever wins after a duel is shielded from carry challenges for a while, so they
	-- can make for a sanctuary instead of being pinned by one challenger after another.
	if winner.Parent == Players then
		CarryShieldUntil[winner] = now + LootDuel.CARRY_SHIELD_SECONDS
	end
	if contest.Kind == "CARRY" then
		local challenger = Players:GetPlayerByUserId(contest.ChallengerUserId or 0)
		if challenger then
			CarryCooldownUntil[challenger] = now + (if winner == challenger then LootDuel.CARRY_WIN_COOLDOWN else LootDuel.CARRY_LOSS_COOLDOWN)
		end
	end

	local hunterLost = loser.UserId ~= contest.ThiefUserId
	local prizeCount = #prizeRelics
	local prizeText = RelicSatchel.FormatPrizeName(prizeRelics)
	-- Duel results between two Masters are server news (B2); rival duels are not.
	if winner.Parent == Players and loser.Parent == Players and dm.PostNews then
		local topSpec = prizeRelics[1] and RelicConfig[prizeRelics[1].TierId]
		local newsItemName = if prizeCount == 1 and topSpec then topSpec.DisplayName
			elseif prizeCount > 1 then string.format("%d relics", prizeCount)
			else "satchel"
		local item = { ActorUserId = winner.UserId, ActorName = winner.DisplayName, TargetUserId = loser.UserId,
			TargetName = loser.DisplayName, ItemName = newsItemName }
		if contest.Kind == "CARRY" then
			item.Kind = "RELIC_DUEL"
		elseif hunterLost then
			item.Kind = "ESCAPED" -- the thief beat the hunter
		else
			item.Kind = "BOUNTY_CLAIMED"
		end
		dm.PostNews(item)
	end
	-- Reputation (B6): a bounty duel between two Masters is a bounty claimed for the hunter who
	-- wins it, or an escape for the thief who does. Carry challenges and lessons don't count.
	if contest.Kind ~= "CARRY" and winner.Parent == Players and loser.Parent == Players and dm.RecordNotoriety then
		local profile = dm.GetProfile(winner)
		local farming = NotorietyRules.Overlevel(if profile then profile.HighestClearedFloor or 0 else 0, Tower.GetState(winner).FloorId)
		dm.RecordNotoriety(winner, if hunterLost then "ESCAPE" else "CLAIM", loser.UserId, contest.Training or farming)
	end
	if winner.Parent == Players then
		local detail = if prizeCount > 0
			then string.format("Took %s from %s", prizeText, loser.DisplayName)
			else string.format("Defended your satchel against %s", loser.DisplayName)
		dm.SendToast(winner, "Duel won|" .. detail, "SUCCESS")
		if dm.ReportMilestone then dm.ReportMilestone(winner, "DuelWon") end
		if dm.ReportProgress then dm.ReportProgress(winner, "DuelWon") end -- the guide's Duel step
	end
	if loser.Parent == Players then
		local detail = if prizeCount > 0
			then string.format("%s takes %s", winner.DisplayName, prizeText)
			elseif hunterLost then string.format("%s keeps their satchel", winner.DisplayName)
			else string.format("%s won the duel", winner.DisplayName)
		dm.SendToast(loser, "Duel lost|" .. detail, "WARN")
	end
	local thief = Players:GetPlayerByUserId(contest.ThiefUserId)
	if thief then refreshThiefFlag(thief) end
	closeContestPrompt(contest)
end

-- Ends the duel: squads go back to their Masters at pre-duel HP, the arena is removed and the
-- drop changes hands.
local function finishDuel(duel: Duel)
	if Duels[duel.Id] ~= duel then return end
	Duels[duel.Id] = nil
	local now = os.clock()
	local dm = getDataManager()
	for _, side in { "A", "B" } :: { LootDuel.Side } do
		local squad = duelSquad(duel, side)
		if DuelByPlayer[squad.Player] == duel then DuelByPlayer[squad.Player] = nil end
		if squad.Rival then
			-- A rival's heroes exist only for its duel.
			for _, h in squad.Heroes do
				HeroNavigation.Clear(h)
				ActiveHeroesByNetId[h.NetId] = nil
			end
			continue
		end
		thawMaster(squad)
		SquadMovement.Reset(squad.Player)
		local profile = dm.GetProfile(squad.Player)
		local masterState = Tower.GetState(squad.Player)
		local root = getMasterRootPosition(squad.Player)
		for _, h in squad.Heroes do
			if h.DuelId ~= duel.Id then continue end
			h.DuelId, h.DuelSide = nil, nil
			HeroNavigation.Clear(h)
			local saved = squad.Saved[h]
			if saved then
				h.EffectiveATK, h.MaxHP = saved.ATK, saved.MaxHP -- undo the duel's attunement clamp
				h.BaseMaxHP = saved.MaxHP
				h.MaxHPBuffMult, h.MaxHPBuffExpires = nil, nil
			end
			if saved and h.FloorId == saved.FloorId then
				h.CurrentHP = math.min(saved.HP, h.MaxHP)
				h.State = saved.State
				h.Stamina = saved.Stamina
				h.BarrierHP, h.BarrierExpires = saved.BarrierHP, saved.BarrierExpires
				h.AttackCount = saved.AttackCount
				if profile and profile.Heroes[h.HeroUUID] then
					profile.Heroes[h.HeroUUID].CurrentStamina = h.Stamina
				end
			end
			if h.State ~= "COMA" then h.State = "FOLLOW_MASTER" end
			local room = Tower.GetRoom(h.FloorId)
			if root and Tower.Same(h, masterState) then
				h.Position = HeroNavigation.PlaceNear(root, getFormationOffset(h.SlotIndex))
			elseif room then
				h.Position = room.Arrival.Position - Vector3.new(0, 3.5, 0)
			end
			h.TargetNetId = nil
			h.PacifiedUntil = now + 1.5
			h.EntityGeneration += 1
		end
	end
	duel.Arena:Destroy()
	applyDuelOutcome(duel)
	sendDuelState(duel, { Kind = "CLEAR" })
	notifyWatchers(duel, { Kind = "NEARBY_END" })
	for _, side in { "A", "B" } :: { LootDuel.Side } do
		local player = duelSquad(duel, side).Player
		if player.Parent == Players then syncSquadStatus(player) end
	end
	broadcastMetadata(nil)
end

local function concludeDuel(duel: Duel, winner: LootDuel.Side, reason: string)
	duel.Winner = winner
	duel.Phase = "OUTRO"
	duel.OutroUntil = os.clock() + LootDuel.DUEL_OUTRO_SECONDS
	for _, side in { "A", "B" } :: { LootDuel.Side } do
		for _, h in duelSquad(duel, side).Heroes do
			h.TargetNetId = nil
			if h.State ~= "COMA" then h.State = if side == winner then "VICTORY" else "FOLLOW_MASTER" end
		end
	end
	duel.PrizeRelics = pickDuelPrize(duel, winner)
	local prizeName = RelicSatchel.FormatPrizeName(duel.PrizeRelics)
	sendDuelState(duel, {
		Kind = "END",
		Winner = winner,
		Reason = reason,
		WinnerName = duelSquad(duel, winner).Player.DisplayName,
		OwnerWon = winner == "A",
		OutroSeconds = LootDuel.DUEL_OUTRO_SECONDS,
		DuelKind = duel.Contest.Kind,
		Training = duel.Contest.Training == true, -- a Rival lesson: the player keeps the relic either way
		PrizeName = prizeName,
		PrizeCount = #duel.PrizeRelics,
	})
end

local function duelForfeit(duel: Duel, side: LootDuel.Side): boolean
	local squad = duelSquad(duel, side)
	if squad.Rival then return (squad.Player :: any).Gone == true end
	local player = squad.Player
	return player.Parent ~= Players or Tower.IsTransitioning(player) or Tower.GetState(player).FloorId ~= duel.FloorId
end

local function stepDuels(now: number)
	for _, duel in pairs(Duels) do
		if duel.Phase == "OUTRO" then
			if now >= duel.OutroUntil then finishDuel(duel) end
			continue
		end
		local forfeitA, forfeitB = duelForfeit(duel, "A"), duelForfeit(duel, "B")
		if forfeitA or forfeitB then
			-- Someone left or travelled: no outro, the remaining Master wins at once.
			duel.Winner = if forfeitA then "B" else "A"
			finishDuel(duel)
		elseif duel.Phase == "INTRO" then
			if now >= duel.FightAt then
				duel.Phase = "FIGHT"
				sendDuelState(duel, { Kind = "FIGHT" })
			end
		else
			local a, b = duel.Sides.A, duel.Sides.B
			local timedOut = now >= duel.EndsAt
			local winner = LootDuel.DecideWinner(#liveDuelHeroes(a), #liveDuelHeroes(b), squadHpFraction(a), squadHpFraction(b), timedOut)
			if winner then
				concludeDuel(duel, winner, if timedOut then "TIMEOUT" else "KNOCKOUT")
			end
		end
	end
end

-- Open contests close when their window runs out or every stolen drop is banked or despawns.
local function stepContests(now: number)
	local relics = _G.RelicService
	for satchelUserId, contest in pairs(Contests) do
		if contest.Status == "DUELING" then continue end
		local alive = false
		if contest.Kind == "CARRY" then
			local carrier = Players:GetPlayerByUserId(contest.ThiefUserId)
			alive = carrier ~= nil and relics ~= nil and relics.GetSatchel ~= nil and #relics.GetSatchel(carrier) > 0
		else
			for dropId in pairs(contest.StolenIds) do
				if findDrop(dropId) == nil then
					LootDuel.RemoveStolen(contest, dropId)
				end
			end
			alive = LootDuel.HasStolen(contest)
		end
		if contest.Status == "CONTESTED" and (now >= contest.ExpiresAt or not alive) then
			contest.Status = "EXPIRED"
			closeContestPrompt(contest)
			local thief = Players:GetPlayerByUserId(contest.ThiefUserId)
			if thief then refreshThiefFlag(thief) end
		end
		if contest.Status ~= "CONTESTED" then
			Contests[satchelUserId] = nil
		end
	end
	for player, untilClock in pairs(ThiefFlagUntil) do
		if now >= untilClock then refreshThiefFlag(player) end
	end
	for _, player in Players:GetPlayers() do
		refreshStealPrompt(player, now)
	end
end

-- A sanctuary or other combat-safe spot (tower sanctuaries, the Commons, plots).
local function inSafeZone(state: any, position: Vector3): boolean
	local zone = Tower.GetSafety(state, position)
	return zone.CombatSafe == true or zone.CanBankCargo == true
end

-- Fired by a carrier's Steal Relic [F] prompt: challenge them for their satchel (GDD 6.1).
-- Stakes are symmetric: whoever loses pays their highest-value relic plus one random other.
-- Every rule is re-checked here: the prompt's range and visibility are only client hints.
challengeCarrier = function(challenger: Player, carrier: Player)
	if challenger == carrier or challenger.Parent ~= Players or carrier.Parent ~= Players then return end
	local now = os.clock()
	if now - (LastChallengeRequest[challenger] or -math.huge) < LootDuel.CHALLENGE_COOLDOWN then return end
	LastChallengeRequest[challenger] = now
	local dm = getDataManager()
	local challengerPos, carrierPos = getMasterRootPosition(challenger), getMasterRootPosition(carrier)
	if not challengerPos or not carrierPos or (challengerPos - carrierPos).Magnitude > LootDuel.CHALLENGE_RANGE + 4 then
		dm.SendToast(challenger, string.format("Too far|Get closer to %s", carrier.DisplayName), "WARN")
		return
	end
	local relics = _G.RelicService
	local satchel = if relics and relics.GetSatchel then relics.GetSatchel(carrier) else {}
	if #satchel == 0 then
		dm.SendToast(challenger, "Nothing to take|They aren't carrying a relic", "WARN")
		return
	end
	-- A thief's stolen relics are claimed through their bounty instead.
	local existing = Contests[carrier.UserId]
	if existing and existing.Status == "CONTESTED" and existing.Kind ~= "CARRY" and not existing.Training and existing.ThiefUserId == carrier.UserId then
		LastChallengeRequest[challenger] = nil
		challengeThief(challenger, carrier)
		return
	end
	local topRelic = satchel[#satchel]
	local challengerState, carrierState = Tower.GetState(challenger), Tower.GetState(carrier)
	local profile = dm.GetProfile(challenger)
	local pairKey = LootDuel.PairKey(challenger.UserId, carrier.UserId)
	local challengerSatchel = if relics and relics.GetSatchel then relics.GetSatchel(challenger) else {}
	local ok, reason = LootDuel.CanChallengeCarrier({
		ChallengerUserId = challenger.UserId,
		CarrierUserId = carrier.UserId,
		Drop = topRelic,
		Drops = satchel,
		SameFloor = Tower.Same(challengerState, carrierState),
		FloorId = carrierState.FloorId,
		ChallengerCarrying = #challengerSatchel > 0,
		ChallengerBestFloor = if profile then profile.HighestClearedFloor or 0 else 0,
		ChallengerSafe = inSafeZone(challengerState, challengerPos),
		CarrierSafe = inSafeZone(carrierState, carrierPos),
		CarrierBossLocked = CombatSimulation.IsBossLocked ~= nil and CombatSimulation.IsBossLocked(carrier, carrierState.FloorId),
		Busy = DuelByPlayer[challenger] ~= nil or DuelByPlayer[carrier] ~= nil
			or Tower.IsTransitioning(challenger) or Tower.IsTransitioning(carrier),
		CarrierShieldUntil = CarryShieldUntil[carrier],
		ChallengerCooldownUntil = CarryCooldownUntil[challenger],
		PairCooldownUntil = CarryPairUntil[pairKey],
		Now = now,
	})
	if not ok then
		dm.SendToast(challenger, reason or "Can't challenge|Not now", "WARN")
		return
	end
	local contest = LootDuel.NewCarryContest(topRelic.RelicId, carrier.UserId, challenger.UserId, now)
	Contests[carrier.UserId] = contest
	local started, why = startDuel(challenger, contest)
	if not started then
		Contests[carrier.UserId] = existing
		dm.SendToast(challenger, why or "Duel unavailable", "WARN")
		return
	end
	-- Settled on the result (applyDuelOutcome); a challenger who leaves mid-duel keeps the long one.
	CarryCooldownUntil[challenger] = now + LootDuel.CARRY_LOSS_COOLDOWN
	CarryPairUntil[pairKey] = now + LootDuel.CARRY_PAIR_COOLDOWN
	local spec = topRelic.TierId and RelicConfig[topRelic.TierId]
	if #satchel > 1 then
		dm.SendToast(carrier, string.format("Challenged|%s wants your satchel (%d relics)", challenger.DisplayName, #satchel), "WARN")
	else
		dm.SendToast(carrier, string.format("Challenged|%s wants your %s", challenger.DisplayName, if spec then spec.DisplayName else "relic"), "WARN")
	end
end

-- Every Master carrying relics carries a Steal Relic [F] prompt for the others (hidden on their own
-- client). It is off while it can't be used by anyone: a thief's bounty (claimed through BountyPrompt),
-- only protected/training relics, a duel, a fresh shield, or off the Tower floors.
refreshStealPrompt = function(player: Player, now: number)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local prompt = root:FindFirstChild("StealPrompt") :: ProximityPrompt?
	local relics = _G.RelicService
	local satchel = if relics and relics.GetSatchel then relics.GetSatchel(player) else {}
	if #satchel == 0 then
		if prompt then prompt:Destroy() end
		return
	end
	local hasChallengeable = false
	for _, relic in ipairs(satchel) do
		if not relic.ProtectedForUserId and not relic.TrainingFor and not relic.DuelLocked then
			hasChallengeable = true
			break
		end
	end
	local floorId = Tower.GetState(player).FloorId
	local usable = floorId >= 1 and floorId <= 50 and hasChallengeable
		and DuelByPlayer[player] == nil and (CarryShieldUntil[player] or 0) <= now and (ThiefFlagUntil[player] or 0) <= now
	local objectText = if #satchel > 1 then string.format("%s (%d relics)", player.DisplayName, #satchel) else player.DisplayName
	if not prompt then
		local created = Instance.new("ProximityPrompt")
		created.Name = "StealPrompt"
		created.ActionText = "Steal Relic"
		created.ObjectText = objectText
		created.KeyboardKeyCode = Enum.KeyCode.F
		created.GamepadKeyCode = Enum.KeyCode.ButtonY
		created.HoldDuration = 0.5 -- a short hold, so a stray F can't start a duel
		created.MaxActivationDistance = LootDuel.CHALLENGE_RANGE
		created.RequiresLineOfSight = false
		created.Enabled = usable
		created.Triggered:Connect(function(challenger: Player)
			challengeCarrier(challenger, player)
		end)
		created.Parent = root
	else
		if prompt.Enabled ~= usable then prompt.Enabled = usable end
		if prompt.ObjectText ~= objectText then prompt.ObjectText = objectText end
	end
end

-- Fired by the thief's F prompt. The prompt's range is enforced by the client, so the server re-checks it.
challengeThief = function(hunter: Player, thief: Player)
	if hunter == thief or hunter.Parent ~= Players or thief.Parent ~= Players then return end
	local now = os.clock()
	if now - (LastChallengeRequest[hunter] or -math.huge) < LootDuel.CHALLENGE_COOLDOWN then return end
	LastChallengeRequest[hunter] = now
	local hunterPos, thiefPos = getMasterRootPosition(hunter), getMasterRootPosition(thief)
	if not hunterPos or not thiefPos or (hunterPos - thiefPos).Magnitude > LootDuel.CHALLENGE_RANGE + 4 then
		getDataManager().SendToast(hunter, string.format("Too far|Get closer to %s", thief.DisplayName), "WARN")
		return
	end
	local contest = Contests[thief.UserId]
	local chosen = if contest and contest.Status == "CONTESTED" and contest.Kind ~= "CARRY" and not contest.Training then contest else nil
	local ok, reason = startDuel(hunter, chosen)
	if not ok then
		getDataManager().SendToast(hunter, reason or "Duel unavailable", "WARN")
	else
		local dm = getDataManager()
		if dm.ReportProgress then dm.ReportProgress(hunter, "BountyChallenged") end -- the guide's Hunt lesson
	end
end

FocusTargetRemote.OnServerEvent:Connect(function(player: Player, targetNetId: any, optThiefUserId: any)
 if remoteThrottled("FocusTarget", player, 0.1) then return end
 if Tower.IsTransitioning(player) then return end
 local towerState=Tower.GetState(player)
 if towerState.SquadAssignment and towerState.FloorId~=towerState.SquadFloorId then return end
 local masterState = ActiveMasters[player]
 local masterPos = getMasterRootPosition(player)
 if not masterState or not masterPos then
		return
	end

	local dm = getDataManager()
	local now = os.clock()

	-- 1. Resolve an enemy Master passed as optThiefUserId
	local targetPlayer: Player? = nil
	if Protocol.Integer(optThiefUserId, 1, 2^53) then
		targetPlayer = Players:GetPlayerByUserId(optThiefUserId)
	end

	-- 2. If targetNetId is an enemy hero, resolve enemy player
	if not targetPlayer and type(targetNetId) == "number" then
		local hitHero = ActiveHeroesByNetId[targetNetId]
		if hitHero and hitHero.Owner ~= player then
			targetPlayer = hitHero.Owner
		end
	end

	-- 3. Clicking another Master (or their hero) never starts a fight: squads only meet inside a
	-- bounty duel, which is claimed by walking up to a [Loot Thief] and pressing F.
	if targetPlayer and targetPlayer ~= player then
		if DuelByPlayer[player] then return end
		local targetChar = targetPlayer.Character
		if targetChar and targetChar:GetAttribute("IsLootThief") then
			dm.SendToast(player, string.format("Claim the bounty|Press F next to %s", targetPlayer.DisplayName), "INFO")
		end
		return
	end
	if DuelByPlayer[player] then return end

	-- 4. PvE Mob Targeting
	if type(targetNetId) == "number" then
		local targetMob = ActiveMobsByNetId[targetNetId]
		if targetMob and targetMob.IsAlive and Tower.Same(targetMob,towerState) and not Tower.GetSafety(targetMob,targetMob.Position).CombatSafe then
			if getHorizontalDistance(masterPos, targetMob.Position) <= 95 then
				ProgressionActivity[player] = now
				masterState.TargetEnemyUserId = nil
				masterState.FocusedTargetNetId = targetNetId
				for _, simHero in pairs(masterState.DeployedHeroes) do
					if simHero.State ~= "COMA" then
						simHero.TargetNetId = targetNetId
						simHero.TargetId = targetNetId
						simHero.IsFocusTarget = true
						simHero.FocusOverride = true
						simHero.PacifiedUntil = 0
						simHero.State = "MOVE_TO_TARGET"
					end
				end
			end
		end
	end
end)

WhistleCommandRemote.OnServerEvent:Connect(function(player: Player, commandCode: any)
	if type(commandCode) ~= "number" then
		return
	end
	local masterState = ActiveMasters[player]
	local masterPos = getMasterRootPosition(player)
	if not masterState or not masterPos then
		return
	end

	local now = os.clock()
	local dm = getDataManager()
	local usedWhistle: string? = nil

	if commandCode == 1 then
		-- [Q] OVERDRIVE WHISTLE (20s CD, +40% Attack Speed for 5s to accelerate Skill Charge building)
		if (now - masterState.LastOverdriveClock) < OVERDRIVE_COOLDOWN then
			return
		end
		masterState.LastOverdriveClock = now
		ProgressionActivity[player] = now
		if BossFights then BossFights:Overdrive(player, workspace:GetServerTimeNow()) end

		local profile = dm.GetProfile(player)
		for uuid, simHero in pairs(masterState.DeployedHeroes) do
			if simHero.State ~= "COMA" and simHero.CurrentHP > 0 then
				simHero.OverdriveUntil = now + OVERDRIVE_DURATION
				if simHero.FloorId == 1 then usedWhistle = "Overdrive" end
				if profile and profile.Heroes[uuid] then
					profile.Heroes[uuid].CurrentStamina = simHero.Stamina
				end
			end
		end
		Tower.BroadcastAt(CombatVFXRemote,Tower.GetState(player),"WHISTLE_Q",masterPos)
		dm.SyncLight(player) -- stamina only: no squad rebuild

	elseif commandCode == 2 then
		-- [E] EMERGENCY RECALL WHISTLE (RecallCooldown, active tactical dodge / reposition, DOES NOT HEAL)
		if DuelByPlayer[player] then return end
		local recallRules = RecallRules.Settings(CombatTuning, player)
		if (now - masterState.LastRecallClock) < recallRules.Cooldown then return end
		-- Step 2 (C6): no recalling the squad into a sanctuary while a boss or Alpha fight is open.
		if BossFights and BossFights.Fights[player] and Tower.GetSafety(Tower.Context(player), masterPos).CombatSafe == true then
			dm.SendToast(player, "Can't recall here|Not into the sanctuary during a boss fight", "WARN")
			return
		end
		masterState.LastRecallClock = now
		ProgressionActivity[player] = now
		local recallServerTime = workspace:GetServerTimeNow()
		if BossFights then BossFights:Recall(player, recallServerTime) end

		-- Step 3 (C1c): land behind the Master, away from the boss or Alpha being fought (never into a sanctuary).
		local fight = BossFights and BossFights.Fights[player]
		local fightMob = fight and fight.Mob
		local bossPos = if fightMob and fightMob.IsAlive ~= false then fightMob.Position else nil
		local landing = RecallRules.LandingSpot(masterPos, bossPos, recallRules.LandingOffset)
		if landing ~= masterPos and Tower.GetSafety(Tower.Context(player), landing).CombatSafe == true then
			landing = masterPos
		end

		-- Step 3 (C2): Perfect Recall. Heroes a Special or Signature was about to hit gain skill gauge.
		local perfectHeroes = 0
		if recallRules.PerfectGauge > 0 and Encounters then
			local profile = dm.GetProfile(player)
			for uuid, simHero in pairs(masterState.DeployedHeroes) do
				if simHero.CurrentHP > 0 and simHero.State ~= "COMA"
					and Encounters:PendingImpactsOn(simHero, RecallRules.PERFECT_WINDOW, recallServerTime) > 0 then
					perfectHeroes += 1
					simHero.Stamina = RecallRules.PerfectGauge(simHero.Stamina, recallRules.PerfectGauge)
					if profile and profile.Heroes[uuid] then
						profile.Heroes[uuid].CurrentStamina = simHero.Stamina
					end
				end
			end
		end
		if perfectHeroes > 0 then
			if BossFights then BossFights:PerfectRecall(player, recallServerTime) end
			dm.SendToast(player, string.format("Perfect Recall!|%d %s +%d skill gauge", perfectHeroes,
				if perfectHeroes == 1 then "hero" else "heroes", math.round(recallRules.PerfectGauge)), "SUCCESS")
		end

		SquadMovement.Reset(player)
		masterState.FocusedTargetNetId = nil
		masterState.TargetEnemyUserId = nil

		for _, simHero in pairs(masterState.DeployedHeroes) do
			simHero.TargetNetId = nil
			simHero.TargetId = nil
			simHero.IsFocusTarget = false
			simHero.RecallOverride = true

			if simHero.CurrentHP > 0 and simHero.State ~= "COMA" then
				-- Living hero: reposition to formation at the landing spot, pacify (RecallPacify; NO HEALING)
				simHero.Position = HeroNavigation.PlaceNear(landing, getFormationOffset(simHero.SlotIndex))
				simHero.State = "FOLLOW_MASTER"
				simHero.PacifiedUntil = now + recallRules.Pacify
				if simHero.FloorId == 1 then usedWhistle = "Recall" end
				;(simHero :: any).LastRecallAt = recallServerTime -- BossFightTracker: dodged by Recall
				simHero.ActionSequence = 0
				HeroNavigation.Clear(simHero)

				-- Drop aggro: any enemy or hero targeting this hero drops target
				for _, other in pairs(ActiveHeroesByNetId) do
					if other.TargetNetId == simHero.NetId then
						other.TargetNetId = nil
						if other.CurrentHP > 0 and other.State ~= "COMA" then
							other.State = "FOLLOW_MASTER"
						end
					end
				end
				for _, mob in pairs(ActiveMobsByNetId) do
					if mob.TargetNetId == simHero.NetId then
						mob.TargetNetId = nil
					end
				end
			else
				-- Hero in COMA stays in COMA, does NOT heal or revive
				simHero.State = "COMA"
			end
		end

		Tower.BroadcastAt(CombatVFXRemote, Tower.GetState(player), if perfectHeroes > 0 then "WHISTLE_E_PERFECT" else "WHISTLE_E", masterPos)
		if perfectHeroes > 0 then dm.SyncLight(player) end -- gauge/stamina only
	end
	if usedWhistle and Tower.GetState(player).FloorId == 1 then
		local profile = dm.GetProfile(player)
		local guide = profile and profile.Onboarding and profile.Onboarding.Guide
		if guide and guide.Enabled and not guide.Facts.Clear and not guide.Facts[usedWhistle] then
			dm.ReportProgress(player, usedWhistle .. "Used")
		end
	end
end)

if FloorProgressRemote then
	FloorProgressRemote.OnServerEvent:Connect(function(player: Player)
		if remoteThrottled("FloorProgress", player, 0.25) then return end
		local progress = ActivePlayerProgress[player]
		if progress then
			FloorProgressRemote:FireClient(player, progress)
		else
			local state = Tower.GetState(player)
			if state and state.FloorId and state.FloorId > 0 and state.FloorId ~= RAID_ROOM then
				local newProg = TowerProgress.CreateProgress(state.FloorId)
				ActivePlayerProgress[player] = newProg
				FloorProgressRemote:FireClient(player, newProg)
			end
		end
	end)
end


--============================================================================
-- 8. CORE 5 HZ HERO STATE MACHINE
--============================================================================

-- Mobs a hero may auto-target: alive, in the hero's room generation and outside safe zones.
local function isHostileMob(simHero: SimHero, mob: SimMob): boolean
	return mob.IsAlive and not (mob :: any).Dormant and Tower.Same(simHero, mob) and not Tower.GetSafety(mob, mob.Position).CombatSafe
end

-- A hero attack scheduled by stepHeroSimulation is cancelled if, by its release frame, the
-- hero has fallen, left the room, been recalled or lost its owner. After release it lands.
local function canReleaseHeroImpact(impact: any): boolean
	local simHero: SimHero = impact.Attacker
	return ActiveHeroesByNetId[simHero.NetId] == simHero
		and simHero.State ~= "COMA"
		and simHero.EntityGeneration == impact.AttackerGeneration
		and Tower.Same(simHero, impact)
		and simHero.PacifiedUntil <= impact.ReleaseAt
		and simHero.Owner.Parent ~= nil
end

local function heroSkillContext(simHero: SimHero, now: number): HeroSkillEffects.Context
	if simHero.DuelId then
		return duelSkillContext(simHero, now)
	end
	local masterState = ActiveMasters[simHero.Owner]
	return {
		Mobs = ActiveMobsByNetId,
		Squad = masterState and masterState.DeployedHeroes,
		Now = now,
		Same = Tower.Same,
		IsCombatSafe = function(entity: any): boolean
			return Tower.GetSafety(entity, entity.Position).CombatSafe == true
		end,
		Broadcast = function(context: any, kind: string, position: Vector3, amount: number, overdrive: boolean, incoming: boolean)
			Tower.BroadcastAt(CombatVFXRemote, context, kind, position, amount, overdrive, incoming)
		end,
		HandleMobDeath = function(mob: any, killer: Player)
			handleMobDeath(mob, killer)
		end,
		Absorb = function(mob: any, amount: number): number
			return if Encounters then Encounters:OnMobHit(mob, amount) else amount
		end,
		Taunt = function(mob: any, attacker: any, duration: number)
			mob.TargetNetId = attacker.NetId
			mob.TauntedByNetId = attacker.NetId
			mob.TauntExpires = now + duration
			if Encounters then
				Encounters:Taunt(mob, attacker, duration, now)
			end
		end,
		-- Event Horizon's pull: walk the mob along the ground (stops at walls and ledges) and
		-- drop its current path so it re-plans from where it landed.
		Pull = function(mob: any, destination: Vector3)
			HeroNavigation.Displace(mob, destination)
		end,
	}
end

-- Lands one tick of a hero attack (HeroImpactQueue). Basic and Special fizzle when their target
-- is gone; a Skill's area effects still land around the aim point.
local function resolveHeroImpact(impact: any, tick: number)
	local simHero: SimHero = impact.Attacker
	if simHero.Owner.Parent == nil then
		return
	end
	local now = os.clock()
	local mob: SimMob? = impact.TargetMob
	if mob and not (mob.IsAlive and mob.EntityGeneration == impact.TargetGeneration and Tower.Same(impact, mob) and not Tower.GetSafety(mob, mob.Position).CombatSafe) then
		mob = nil
	end
	-- Hero targets only exist inside a duel, and only an opponent in that same duel counts.
	local enemyHero: SimHero? = impact.TargetHero
	if enemyHero and not (simHero.DuelId ~= nil and enemyHero.DuelId == simHero.DuelId and enemyHero.State ~= "COMA" and enemyHero.CurrentHP > 0 and enemyHero.EntityGeneration == impact.TargetGeneration and Tower.Same(impact, enemyHero)) then
		enemyHero = nil
	end
	if not mob and not enemyHero and impact.Tier ~= "SKILL" then
		return
	end

	local livePos = if mob then mob.Position elseif enemyHero then enemyHero.Position else impact.Aim
	local bonus = HeroSkillEffects.Resolve(heroSkillContext(simHero, now), {
		Impact = impact,
		Attacker = simHero,
		Profile = impact.Profile,
		Tier = impact.Tier,
		Tick = tick,
		Primary = mob or enemyHero,
		Center = if impact.Tier == "SKILL" then impact.Aim else livePos,
	})
	local damage = math.round(impact.Atk * impact.DamageMult * bonus / impact.Ticks)
	local hitKind = if impact.Tier == "SKILL" then "HIT_SKILL" elseif impact.Tier == "SPECIAL" then "HIT_SPECIAL" else "HIT_SPARK"

	if mob and (mob :: any).Dormant then
		return -- a raid boss is untouchable until the fight starts
	end
	if mob then
		if mob.DefenseShredUntil and now < mob.DefenseShredUntil then
			damage = math.round(damage * 1.20)
		end
		if Encounters then
			damage = Encounters:OnMobHit(mob, damage) -- WARD shields soak first; a hit interrupts a support's cast
		end
		if (mob :: any).RaidBoss and _G.RaidService then
			damage = _G.RaidService.ModifyDamage(mob, damage, now) -- Punish Window and enrage weak points
		end
		if impact.Tier == "SKILL" and HeroSkillEffects.Executes(impact.Profile.Skill, mob) then
			damage = math.max(damage, mob.CurrentHP) -- an execute takes whatever is left, shields or not
		end
		local actualDamage = math.min(mob.CurrentHP, damage)
		local participation = ProgressionHits[mob.NetId]
		if not participation then
			participation = {}
			ProgressionHits[mob.NetId] = participation
		end
		local previous = participation[simHero.NetId]
		participation[simHero.NetId] = { Damage = (previous and previous.Damage or 0) + actualDamage, At = now, Owner=simHero.Owner, HeroUUID=simHero.HeroUUID, FloorId=impact.FloorId, RoomGeneration=impact.RoomGeneration, EntityGeneration=impact.AttackerGeneration }
		mob.CurrentHP = math.max(0, mob.CurrentHP - damage)
		mob.DamageLedger[simHero.Owner.UserId] = (mob.DamageLedger[simHero.Owner.UserId] or 0) + damage
		if (mob :: any).RaidBoss and _G.RaidService then
			_G.RaidService.RecordDamage(simHero.Owner, actualDamage) -- overkill never counts
		end

		Tower.BroadcastAt(CombatVFXRemote,mob,hitKind, mob.Position, actualDamage, impact.Overdrive,false)
		if (mob :: any).TowerEnemy then
			CombatLifecycleRevision+=1
			Tower.BroadcastAt(TowerRemotes.TowerAction,mob,{Kind="HIT",Actor=AttackTimeline.Identity(mob),LifecycleRevision=CombatLifecycleRevision,StartServerTime=Workspace:GetServerTimeNow()})
		end

		if mob.CurrentHP <= 0 then
			if simHero.TargetNetId == mob.NetId or simHero.TargetId == mob.NetId then
				simHero.TargetNetId = nil
				simHero.TargetId = nil
				simHero.IsFocusTarget = false
				simHero.State = "FOLLOW_MASTER"
			end
			handleMobDeath(mob, simHero.Owner)
		end
	elseif enemyHero then
		duelDamage(enemyHero, damage, hitKind, impact.Overdrive)
	end
end

-- One swing decision for a hero in range of its target: Basic/Basic/Special cadence, Skill on a
-- full gauge, cosmetic cue now and damage at the impact frame (HeroImpactQueue). Shared by the
-- PvE state machine and duel heroes.
performHeroAttack = function(simHero: SimHero, targetPos: Vector3, targetMob: SimMob?, targetEnemyHero: SimHero?, distToTarget: number, now: number, dt: number, isOverdrive: boolean)
	local profile = getDataManager().GetProfile(simHero.Owner)
	local frenzy = if (simHero.AttackSpeedUntil or 0) > now then 1 + (simHero.AttackSpeedBonus or 0) else 1
	local effectiveInterval = simHero.AttackInterval / (isOverdrive and OVERDRIVE_ATK_SPEED_MULT or 1.0) / frenzy
	simHero.AttackCooldown -= dt
	if simHero.AttackCooldown <= 0 then
		simHero.AttackCooldown = effectiveInterval

		local skillProfile = ArchetypeCombatSkills.GetSkillProfile(simHero.TemplateId, simHero.Archetype)
		local isSkillReady = (simHero.Stamina or 0) >= ArchetypeCombatSkills.Constants.MAX_STAMINA

		local attackType: "BASIC" | "SPECIAL" | "SKILL" = "BASIC"
		if isSkillReady then
			attackType = "SKILL"
		elseif ((simHero.AttackCount or 0) + 1) % skillProfile.Special.Cadence == 0 then
			attackType = "SPECIAL"
		end
		local tierDef: any = if attackType == "SKILL" then skillProfile.Skill elseif attackType == "SPECIAL" then skillProfile.Special else skillProfile.Basic

		-- The gauge moves on the decision so the Basic/Basic/Special cadence stays fixed;
		-- the damage itself waits for the impact (resolveHeroImpact).
		if attackType == "SKILL" then
			simHero.Stamina = 0
			if not targetEnemyHero then
				local dm = getDataManager()
				if dm.ReportMilestone then dm.ReportMilestone(simHero.Owner, "FirstUltimate") end
				-- A new Master's first Ultimate on a tower floor gets its moment (never in a duel or raid).
				local floorId = Tower.GetState(simHero.Owner).FloorId
				if floorId >= 1 and floorId <= 50 and dm.ClaimGuideMoment and dm.ClaimGuideMoment(simHero.Owner, "FirstUltimate") then
					local seed = HeroCatalog.Seeds[simHero.TemplateId]
					GuideMomentRemote:FireClient(simHero.Owner, {
						Kind = "ULTIMATE",
						HeroName = if seed then seed.DisplayName else "Your hero",
						SkillName = skillProfile.Skill.Name,
						Position = simHero.Position,
					})
				end
			end
		else
			simHero.AttackCount = (simHero.AttackCount or 0) + 1
			local gain = tierDef.StaminaGain
			-- Nyx's Gilded Edge: Basic attacks charge more while another of her Master's mirror heroes is close.
			-- Halcyon's Keeper's Watch: the same while a Healer of his squad is.
			local passive = (skillProfile :: any).Passive
			if attackType == "BASIC" and passive and (passive.Effect == "GILDED_EDGE" or passive.Effect == "KEEPERS_WATCH") then
				local masterState = ActiveMasters[simHero.Owner]
				local wantsHealer = passive.Effect == "KEEPERS_WATCH"
				for _, ally in pairs(masterState and masterState.DeployedHeroes or {}) do
					if ally ~= simHero and ally.State ~= "COMA"
						and (if wantsHealer then ally.Archetype == "Healer" else HeroCatalog.IsMirror(ally.TemplateId))
						and (ally.Position - simHero.Position).Magnitude <= (passive.Radius or 8) then
						gain *= 1 + (passive.GaugeBonus or 0.15)
						break
					end
				end
			end
			-- Focus (Weapon Reforge, GDD §7.6): the equipped weapon's enchantment charges the gauge faster.
			local heroRecord = profile and profile.Heroes[simHero.HeroUUID]
			if heroRecord then gain *= ReforgeRules.GaugeMultiplier(StatFormulas.GetEquippedArtifact(profile, heroRecord)) end
			simHero.Stamina = math.clamp((simHero.Stamina or 0) + gain, 0, 100)
		end
		if profile and profile.Heroes[simHero.HeroUUID] then
			profile.Heroes[simHero.HeroUUID].CurrentStamina = simHero.Stamina
		end

		local timing = HeroActionTiming.For(simHero.TemplateId, simHero.EquippedArtifactType, attackType, tierDef, effectiveInterval, distToTarget)
		if attackType == "SKILL" then
			-- Every Skill opens with the hero's wind-up, so its cast, release and impact come later.
			timing = HeroActionTiming.WithSkillWindup(timing)
			-- Ultimates hold the hero for their whole cast so the animation reads.
			simHero.AttackCooldown = math.max(effectiveInterval, timing.CastSeconds)
		end
		-- Combat movement waits for the blow to leave the hero (stepCombatManeuver).
		;(simHero :: any).CastLockUntil = now + (if attackType == "SKILL" then timing.CastSeconds else timing.ReleaseSeconds)
		-- The Skill commits the hero for its whole cast (stepHeroSimulation).
		;(simHero :: any).SkillLockUntil = if attackType == "SKILL" then now + timing.CastSeconds else nil
		local ticks, tickSeconds = HeroActionTiming.Ticks(tierDef)
		local target: any = targetMob or targetEnemyHero

		-- Twin Reflection (Isabelle): pick the second half's target now, so clients can split the
		-- arrow toward it; the hit reuses this pick while it is still valid (HeroSkillEffects).
		local twinTarget: any = nil
		if attackType == "SKILL" and targetMob and skillProfile and skillProfile.Skill.Effect == "TWIN_SHOT" then
			twinTarget = HeroSkillEffects.PickTwinTarget(heroSkillContext(simHero, now),
				{ Impact = { FloorId = simHero.FloorId, RoomGeneration = simHero.RoomGeneration }, Primary = targetMob } :: any,
				simHero.Position, skillProfile.Skill.TwinRange or 30)
			local mark: any = twinTarget or targetMob
			-- Cosmetic: TWIN_MARK carries the attacker's NetId (amount) and the second target's NetId.
			Tower.BroadcastAt(CombatVFXRemote, simHero, "TWIN_MARK", mark.Position, simHero.NetId, mark.NetId)
		end

		-- Cosmetic cue: clients play the tier's clip over the cast time and time the effect to
		-- the same release and travel the impact queue uses (TowerProtocol.EncodeHeroCue).
		Tower.BroadcastAt(CombatVFXRemote, simHero, "HERO_CUE", Protocol.EncodeHeroCue({
			Tier = if attackType == "SKILL" then 3 elseif attackType == "SPECIAL" then 2 else 1,
			Overdrive = isOverdrive,
			NetId = simHero.NetId,
			EntityGeneration = simHero.EntityGeneration,
			TargetNetId = target and target.NetId,
			CastSeconds = timing.CastSeconds,
			ReleaseSeconds = timing.ReleaseSeconds,
			TravelSeconds = timing.TravelSeconds,
			StartServerTime = Workspace:GetServerTimeNow(),
			Aim = targetPos,
		}))

		HeroImpacts:Push({
			ReleaseAt = now + timing.ReleaseSeconds,
			At = now + timing.ImpactSeconds,
			Ticks = ticks,
			TickSeconds = tickSeconds,
			Tick = 0,
			Released = false,
			Attacker = simHero,
			AttackerGeneration = simHero.EntityGeneration,
			FloorId = simHero.FloorId,
			RoomGeneration = simHero.RoomGeneration,
			Tier = attackType,
			Profile = skillProfile,
			Atk = simHero.EffectiveATK,
			DamageMult = tierDef.DamageMultiplier,
			Overdrive = isOverdrive,
			Origin = simHero.Position,
			Aim = targetPos,
			TargetMob = targetMob,
			TargetHero = targetEnemyHero,
			TargetGeneration = target and target.EntityGeneration,
			TwinTarget = twinTarget,
			TwinGeneration = twinTarget and twinTarget.EntityGeneration,
		})
	end
end

local function updateMasterMovementPolicy(player: Player, dt: number, now: number)
	local squadState = Tower.GetState(player)
	local assignedRoom = squadState.SquadAssignment and Tower.GetRoom(squadState.SquadFloorId)
	local floorId = if assignedRoom then squadState.SquadFloorId else (squadState.FloorId or 0)
	local roomGen = if assignedRoom then squadState.SquadRoomGeneration else (squadState.RoomGeneration or 1)
	local room = Tower.GetRoom(floorId)
	local ownerChar = player.Character
	local ownerHum = ownerChar and ownerChar:FindFirstChildOfClass("Humanoid")
	local ownerHrp = ownerChar and ownerChar:FindFirstChild("HumanoidRootPart") :: BasePart?
	local rootPos = ownerHrp and ownerHrp.Position or nil
	local supportedPos = if not assignedRoom and ownerHrp then HeroNavigation.Ground(ownerHrp.Position, nil, 3, 50) else nil
	local isSprintingAttr = player:GetAttribute("IsSprinting") == true or (ownerChar ~= nil and ownerChar:GetAttribute("IsSprinting") == true)
	SquadMovement.UpdateMaster(player, {
		FloorId = floorId,
		RoomGeneration = roomGen,
		Assigned = assignedRoom ~= nil,
		RawRootPosition = rootPos,
		SupportedPosition = supportedPos,
		Origin = room and room.Origin,
		IsJumping = isPlayerJumping(player),
		IsSprintingAttr = isSprintingAttr,
		HumanoidWalkSpeed = ownerHum and ownerHum.WalkSpeed or 16.0,
		RootVelocity = ownerHrp and ownerHrp.AssemblyLinearVelocity or Vector3.zero,
		Now = now,
		DeltaTime = dt,
		CanWalk = function(from: Vector3, goal: Vector3): boolean
			return HeroNavigation.CanShortcut(from, goal)
		end,
	})
end

local lastMasterPolicyClock: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

local function buildFreeSquadAssistList(
	player: Player,
	hero: SimHero,
	masterState: MasterCombatState,
	anchorPos: Vector3,
	now: number,
	maxLeash: number
): { number }
	local list: { number } = {}
	local seen: { [number]: boolean } = {}

	-- 1. Master Focused Target takes top priority
	if masterState.FocusedTargetNetId then
		local focusedMob = ActiveMobsByNetId[masterState.FocusedTargetNetId]
		if focusedMob and focusedMob.IsAlive and isHostileMob(hero, focusedMob) then
			table.insert(list, masterState.FocusedTargetNetId)
			seen[masterState.FocusedTargetNetId] = true
			return list
		end
	end

	-- 2. Squad commitment: if any hero has a valid target, adopt that target and its camp
	local primaryCampId: string? = nil
	local heroes: { SimHero } = {}
	for _, h in pairs(masterState.DeployedHeroes) do
		if h.State ~= "COMA" and h.CurrentHP > 0 then
			table.insert(heroes, h)
		end
	end
	table.sort(heroes, function(a, b)
		return (a.SlotIndex or 99) < (b.SlotIndex or 99)
	end)

	for _, ally in ipairs(heroes) do
		local tId = ally.TargetId or ally.TargetNetId
		if tId and not seen[tId] then
			local mob = ActiveMobsByNetId[tId]
			if mob and mob.IsAlive and isHostileMob(hero, mob) then
				seen[tId] = true
				table.insert(list, tId)
				if not primaryCampId and (mob :: any).CampId then
					primaryCampId = (mob :: any).CampId
				end
			end
		end
	end

	-- If a camp was identified, include remaining alive mobs in the same camp so squad commits together
	if primaryCampId then
		for netId, mob in pairs(ActiveMobsByNetId) do
			if not seen[netId] and (mob :: any).CampId == primaryCampId and mob.IsAlive and isHostileMob(hero, mob) then
				seen[netId] = true
				table.insert(list, netId)
			end
		end
		return list
	end

	-- 3. If no squad hero has an active target (idle squad on ramp, 2 camps spawn simultaneously):
	-- Anchor initial auto-aggro choice to anchorPos (Master's or lead hero's position) using elevation-weighted distance.
	if #list == 0 then
		local ctx: HeroTargeting.Context = {
			MasterPos = anchorPos,
			Assigned = false,
			Leash = maxLeash,
			Now = now,
			SquadAnchorPos = anchorPos,
		}
		local initialTargetNetId = HeroTargeting.Acquire(hero, ActiveMobsByNetId, ctx, isHostileMob, nil)
		if initialTargetNetId then
			table.insert(list, initialTargetNetId)
			local chosenMob = ActiveMobsByNetId[initialTargetNetId]
			local chosenCampId = chosenMob and (chosenMob :: any).CampId
			if chosenCampId then
				for netId, mob in pairs(ActiveMobsByNetId) do
					if netId ~= initialTargetNetId and (mob :: any).CampId == chosenCampId and mob.IsAlive and isHostileMob(hero, mob) then
						table.insert(list, netId)
					end
				end
			end
		end
	end

	return list
end

-- Combat movement (GDD 4.5, HeroCombatMovement): live mobs and enemy telegraphs per room,
-- gathered once per tick and shared by every hero fighting there.
local combatRoomCache: { [number]: { Clock: number, Generation: number, Hostiles: { any }, Threats: { any } } } = {}
local function combatRoomContext(simHero: SimHero, now: number)
	local cached = combatRoomCache[simHero.FloorId]
	if cached and cached.Clock == now and cached.Generation == simHero.RoomGeneration then
		return cached
	end
	local hostiles = {}
	for _, mob in pairs(ActiveMobsByNetId) do
		if isHostileMob(simHero, mob) then
			table.insert(hostiles, mob)
		end
	end
	local fresh = {
		Clock = now,
		Generation = simHero.RoomGeneration,
		Hostiles = hostiles,
		Threats = if Encounters then Encounters:Threats(simHero.FloorId, simHero.RoomGeneration) else {},
	}
	combatRoomCache[simHero.FloorId] = fresh
	return fresh
end

-- Seconds a hero stands still after a manoeuvre before it considers the next one.
local MANEUVER_REST: { [string]: number } = { EVADE = 0, KITE = 0.25, FLANK = 0.6, SPREAD = 0.8 }
local MANEUVER_MAX_SECONDS = 2.5

-- One tick of a hero's fight positioning. Picks a manoeuvre (HeroCombatMovement.Plan), checks
-- its goal against the world, and walks it with the shared solver. Returns what the hero did:
--   "EVADE"  walking out of a telegraph: no attack and no approach this tick
--   "HOLD"   out of the telegraph, waiting for it to land: may attack, must not walk back in
--   "KITE" | "FLANK" | "SPREAD"  repositioned inside its own range and keeps attacking
--   nil      standing still
local function stepCombatManeuver(simHero: SimHero, targetMob: SimMob, inRange: boolean, baseSpeed: number,
	leashCenter: Vector3?, dt: number, now: number): string?
	local h: any = simHero
	local maneuver = h.CombatManeuver
	if maneuver and (maneuver.TargetNetId ~= targetMob.NetId or now >= maneuver.Until
		or (maneuver.Kind ~= "EVADE" and not inRange)) then
		maneuver = nil
		h.CombatManeuver = nil
	end
	-- The hero is mid-swing: it stays put until the blow is released.
	if now < (h.CastLockUntil or 0) then
		return if maneuver and maneuver.Arrived then "HOLD" else nil
	end

	if not maneuver or maneuver.Kind ~= "EVADE" or maneuver.Arrived then
		local positioning = inRange and not maneuver and now >= (h.NextManeuverAt or 0)
		local room = combatRoomContext(simHero, now)
		if positioning or (#room.Threats > 0 and now >= (h.NextEvadeAt or 0)) then
			local allies = {}
			local masterState = ActiveMasters[simHero.Owner]
			for _, other in pairs(masterState and masterState.DeployedHeroes or {}) do
				if other ~= simHero and other.State ~= "COMA" and other.CurrentHP > 0 and not other.DuelId and Tower.Same(simHero, other) then
					table.insert(allies, other)
				end
			end
			local plan = HeroCombatMovement.Plan({
				NetId = simHero.NetId,
				Position = simHero.Position,
				AttackRange = simHero.AttackRange,
				Archetype = simHero.Archetype,
				BaseSpeed = baseSpeed,
				TargetNetId = targetMob.NetId,
				TargetPosition = targetMob.Position,
				TargetYaw = targetMob.Yaw,
				TargetAimsAtHero = (targetMob :: any).TargetNetId == simHero.NetId,
				Allies = allies,
				Hostiles = room.Hostiles,
				Threats = room.Threats,
				LeashCenter = leashCenter,
				LeashRadius = if leashCenter then HeroTargeting.HERO_TETHER - 5 else nil,
				EvadeOnly = not positioning,
				EvadeOnCooldown = now < (h.NextEvadeAt or 0),
				KiteOnCooldown = now < (h.NextKiteAt or 0),
			})
			if plan then
				-- The plan is pure geometry; the world decides whether the spot can be stood on
				-- and walked to, and a positioning goal must still see and reach the target.
				local resolved = HeroNavigation.PlaceOnGround(simHero.Position, plan.Goal - simHero.Position)
				local valid = getHorizontalDistance(resolved, simHero.Position) > 0.75
					and Tower.GetSafety(simHero, resolved).CombatSafe ~= true
				if valid and plan.Kind ~= "EVADE" then
					valid = (resolved - targetMob.Position).Magnitude <= simHero.AttackRange
						and HeroNavigation.CanAttack(resolved, targetMob.Position)
				end
				if valid then
					maneuver = {
						Kind = plan.Kind,
						Goal = resolved,
						Speed = plan.Speed,
						TargetNetId = targetMob.NetId,
						Until = now + (if plan.Deadline then plan.Deadline + 0.15 else MANEUVER_MAX_SECONDS),
					}
					h.CombatManeuver = maneuver
					if plan.Kind == "EVADE" then
						-- The cooldown runs from the start of the dodge; a hero still on it takes the next hit.
						h.NextEvadeAt = now + HeroCombatMovement.Profile(simHero.Archetype).EvadeCooldown
						h.LastEvadeAt = workspace:GetServerTimeNow() -- BossFightTracker: dodged by auto-evade
					elseif plan.Kind == "KITE" then
						-- Like a dodge, the kite cooldown runs from the start of the step back.
						h.NextKiteAt = now + HeroCombatMovement.KITE_COOLDOWN
					end
				elseif plan.Kind == "EVADE" then
					h.NextEvadeAt = now + 0.3
				else
					h.NextManeuverAt = now + 0.5
				end
			elseif positioning then
				h.NextManeuverAt = now + 0.3
			end
		end
	end
	if not maneuver then
		return nil
	end
	if maneuver.Arrived then
		return "HOLD"
	end

	local outcome = HeroNavigation.Step(simHero, maneuver.Goal, maneuver.Speed * dt, now, dt)
	h.NavigationStatus = outcome.Status
	local arrived = outcome.Status == "ARRIVED" or getHorizontalDistance(simHero.Position, maneuver.Goal) < 0.6
	if maneuver.Kind == "EVADE" then
		if arrived or outcome.Status == "BLOCKED" or outcome.Status == "UNREACHABLE" then
			maneuver.Arrived = true -- as far out as it gets: wait there for the hit to resolve
		end
		return "EVADE"
	end
	if arrived or outcome.Status == "BLOCKED" or outcome.Status == "UNREACHABLE" or outcome.Status == "FALLING" then
		h.CombatManeuver = nil
		h.NextManeuverAt = now + (if arrived then MANEUVER_REST[maneuver.Kind] or 0.5 else 1.0)
	end
	return maneuver.Kind
end

-- Healing over time that outlives an attack (Liora): The Road Home's lanterns and Pilgrim's
-- Lantern each pulse once a second. The effect context is built only on a pulse.
local function stepHeroAuras(simHero: SimHero, now: number)
	local hero = simHero :: any
	local waystones = hero.Waystones
	local passive = (ArchetypeCombatSkills.GetSkillProfile(simHero.TemplateId, simHero.Archetype) :: any).Passive
	local lantern = passive ~= nil and passive.Effect == "PILGRIM_LANTERN" and now >= (hero.LanternPulseAt or 0)
	if not lantern and not (waystones and now >= waystones.NextPulse) then
		return
	end
	local ctx = heroSkillContext(simHero, now)
	if waystones then
		HeroSkillEffects.PulseWaystones(ctx, hero)
	end
	if lantern then
		hero.LanternPulseAt = now + (passive.PulseSeconds or 1)
		HeroSkillEffects.PilgrimLantern(ctx, hero, passive)
	end
end

-- A walking hero that has made no progress for several seconds is moved back beside its Master (or its assigned
-- squad's regroup point) with a dust burst on the client. Never during a boss fight (StuckWatchdog).
local function unstickHero(simHero: SimHero, outcome: any, routeLag: number?, feetAnchor: Vector3, now: number, isPacified: boolean)
	local hero = simHero :: any
	if not StuckWatchdog.ShouldUnstick({
		Now = now,
		NoProgressSeconds = outcome and outcome.NoProgressSeconds,
		Status = outcome and outcome.Status,
		RouteLag = routeLag,
		LastUnstickAt = hero.LastUnstickAt,
		Busy = isPacified or simHero.State == "COMA" or (BossFights ~= nil and BossFights.Fights[simHero.Owner] ~= nil),
	}) then
		return
	end
	hero.LastUnstickAt = now
	local from = simHero.Position
	simHero.Position = HeroNavigation.PlaceNear(feetAnchor + Vector3.new(0, 3, 0), getFormationOffset(simHero.SlotIndex))
	HeroNavigation.Clear(simHero)
	Tower.BroadcastAt(CombatVFXRemote, simHero, "HERO_UNSTICK", simHero.Position, simHero.NetId)
	if RunService:IsStudio() then
		print(("[StuckWatchdog] %s moved %.1f studs (status %s, lag %.1f)"):format(simHero.DisplayName or "hero",
			(simHero.Position - from).Magnitude, tostring(outcome and outcome.Status), routeLag or 0))
	end
end

local function stepHeroSimulation(simHero: SimHero, dt: number, now: number)
	local movementHero: any = simHero
	-- Halcyon's The Last Lighthouse: the barrier's rest heals the squad once it ends (even mid-cast or in a duel).
	if simHero.HarborUntil and HeroSkillEffects.HarborDue(simHero, now) then
		HeroSkillEffects.ReleaseHarbor(heroSkillContext(simHero, now), simHero)
	end
	-- A hero casting its Skill does nothing else until the cast ends (GDD §4.7): it doesn't move,
	-- retarget, follow its Master or attack, even if its target dies. Only its attack timer runs on,
	-- so the attack after the Skill isn't late.
	if simHero.State ~= "COMA" and simHero.CurrentHP > 0 and now < ((simHero :: any).SkillLockUntil or 0) then
		simHero.AttackCooldown = math.max(0, simHero.AttackCooldown - dt)
		return
	end
	if simHero.DuelId then
		stepDuelHero(simHero, dt, now)
		return
	end
	if simHero.State == "COMA" then
		local squadState = Tower.GetState(simHero.Owner)
		if squadState and squadState.SquadAssignment ~= nil and simHero.FloorId == squadState.SquadFloorId then
			if not simHero.RespawnAt then
				simHero.RespawnAt = now + TowerHardcore.AssignedRespawnSeconds
			end
			if now >= simHero.RespawnAt then
				simHero.RespawnAt = nil
				local assignedRoom = Tower.GetRoom(squadState.SquadFloorId)
				local spawnBase = if assignedRoom then getAssignedSpawnRoot(assignedRoom) else simHero.Position
				simHero.Position = HeroNavigation.PlaceNear(spawnBase, getFormationOffset(simHero.SlotIndex))
				simHero.CurrentHP = simHero.MaxHP
				simHero.State = "FOLLOW_MASTER"
				simHero.TargetNetId = nil
				simHero.TargetId = nil
				simHero.IsFocusTarget = false
				simHero.PacifiedUntil = now + 1.5
				simHero.EntityGeneration += 1
				HeroNavigation.Clear(simHero)
				SquadMovement.ClearHero(simHero.Owner, simHero.NetId)
				local masterState = ActiveMasters[simHero.Owner]
				if masterState and masterState.IsSquadWiped then
					local hasLiving = false
					for _, h in pairs(masterState.DeployedHeroes) do
						if h.State ~= "COMA" and h.CurrentHP > 0 then
							hasLiving = true
							break
						end
					end
					if hasLiving then
						masterState.IsSquadWiped = false
						masterState.CanCollectLoot = true
						if simHero.Owner.Character then
							simHero.Owner.Character:SetAttribute("SquadWiped", false)
						end
						SquadWipeStateRemote:FireClient(simHero.Owner, false)
					end
				end
				syncSquadStatus(simHero.Owner)
				broadcastMetadata(nil)
			end
		end
		return
	end
	if lastMasterPolicyClock[simHero.Owner] ~= now then
		lastMasterPolicyClock[simHero.Owner] = now
		updateMasterMovementPolicy(simHero.Owner, dt, now)
	end
	local squadState = Tower.GetState(simHero.Owner)
	local assignedRoom = squadState.SquadAssignment and Tower.GetRoom(squadState.SquadFloorId)
	local masterState = ActiveMasters[simHero.Owner]
	local assignedAnchor = if assignedRoom
		then getAssignedFloorAnchorPlan(simHero.Owner, squadState.SquadFloorId, assignedRoom, masterState, now)
		else nil
	local masterPos = if assignedAnchor
		then assignedAnchor.AnchorPosition
		else (getMasterGroundPosition(simHero.Owner) or (masterState and getMasterRootPosition(simHero.Owner)))
	if not masterPos then
		return
	end

	if now >= (simHero.StatsRefreshAt or 0) then
		simHero.StatsRefreshAt = now + STAT_REFRESH_SECONDS
		local profile = getDataManager().GetProfile(simHero.Owner)
		local currentHero = profile and profile.Heroes[simHero.HeroUUID]
		if currentHero then
			local artifact = StatFormulas.GetEquippedArtifact(profile, currentHero)
			local atkMult, hpMult, mercy = attunedMultiplier(simHero.Owner, profile, currentHero, artifact)
			local effATK, effHP, _, interval = StatFormulas.GetEffectiveCombatStats(currentHero, false, false, artifact, atkMult, hpMult)
			simHero.AttackInterval = interval
			simHero.EffectiveATK = effATK
			simHero.BaseMaxHP = effHP
			local hpBuffMult = if (simHero.MaxHPBuffExpires or 0) > now then (simHero.MaxHPBuffMult or 1) else 1
			if hpBuffMult == 1 then
				simHero.MaxHPBuffMult = nil
				simHero.MaxHPBuffExpires = nil
			end
			simHero.MaxHP = math.round(effHP * hpBuffMult)
			-- Mercy changes keep the hero's HP share: +5% max HP heals 5% too, and a clear takes it back.
			local lastMercy = simHero.MercyMult
			if lastMercy ~= mercy then
				simHero.MercyMult = mercy
				if lastMercy and simHero.State ~= "COMA" and simHero.CurrentHP > 0 then
					simHero.CurrentHP = math.max(1, math.round(simHero.CurrentHP * mercy / lastMercy))
				end
			end
		end
	end
	simHero.CurrentHP = math.min(simHero.CurrentHP, simHero.MaxHP)

	local maxLeash = if assignedRoom then TowerProgress.ASSIGNED_SQUAD_LEASH elseif (masterState and masterState.TargetEnemyUserId ~= nil) then 150.0 else LEASH_DISTANCE
	if not assignedRoom and (getHorizontalDistance(simHero.Position, masterPos) > maxLeash or math.abs(simHero.Position.Y - masterPos.Y) > LEASH_VERTICAL_TELEPORT_DISTANCE) then
		simHero.TargetNetId = nil
		simHero.TargetId = nil
		simHero.IsFocusTarget = false
		simHero.State = "FOLLOW_MASTER"
	end

	-- Master sprint & horizontal velocity detection (WalkSpeed, IsSprinting attribute, root velocity, and per-tick displacement)
	local ownerChar = simHero.Owner.Character
	local ownerHum = ownerChar and ownerChar:FindFirstChildOfClass("Humanoid")
	local ownerHrp = ownerChar and ownerChar:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humWalkSpeed = if assignedRoom then 16.0 elseif ownerHum then ownerHum.WalkSpeed else 16.0
	local rootVel = if not assignedRoom and ownerHrp then ownerHrp.AssemblyLinearVelocity else Vector3.zero
	local trackedVel = if not assignedRoom and MasterVelocityTracking[simHero.Owner] then MasterVelocityTracking[simHero.Owner].HorizontalSpeed else 0.0
	local horizVel = math.max(Vector3.new(rootVel.X, 0, rootVel.Z).Magnitude, trackedVel)

	local isMasterSprinting = not assignedRoom and (
		simHero.Owner:GetAttribute("IsSprinting") == true
		or (ownerChar ~= nil and ownerChar:GetAttribute("IsSprinting") == true)
		or humWalkSpeed > SPRINT_VELOCITY_THRESHOLD
		or horizVel > SPRINT_VELOCITY_THRESHOLD
	)
	local effectiveMasterWalkSpeed = if assignedRoom
		then 16.0
		elseif isMasterSprinting and humWalkSpeed <= SPRINT_VELOCITY_THRESHOLD then humWalkSpeed * MASTER_SPRINT_MULTIPLIER
		else humWalkSpeed

	local seed = HeroCatalog.Seeds[simHero.TemplateId]
	local heroBaseSpeed = (seed and seed.MovementSpeed) or 20.0
	simHero.MoveSpeed = heroBaseSpeed
	local isOverdrive = now < simHero.OverdriveUntil
	local overdriveMult = if isOverdrive then 1.20 else 1.0
	local baseFollowSpeed = (if assignedRoom
		then heroBaseSpeed
		else math.max(heroBaseSpeed, effectiveMasterWalkSpeed * SPRINT_FOLLOW_BUFFER, horizVel)) * overdriveMult

	-- Recall's aggro drop and safe zones pacify; HeroTargeting.Select drops the target while it lasts.
	-- Also disengage to follow when the Master sprints away beyond formation catch-up radius without a close focused target.
	local distToMasterFlat = getHorizontalDistance(simHero.Position, masterPos)
	local focusedMob = if masterState and masterState.FocusedTargetNetId then ActiveMobsByNetId[masterState.FocusedTargetNetId] else nil
	local hasCloseFocus = focusedMob ~= nil and focusedMob.IsAlive and getHorizontalDistance(masterPos, focusedMob.Position) <= HeroTargeting.MASTER_DROP_RADIUS
	local sprintDisengage = not assignedRoom and isMasterSprinting and distToMasterFlat > FOLLOW_CATCHUP_RADIUS and not hasCloseFocus
	if sprintDisengage and masterState and masterState.FocusedTargetNetId and not hasCloseFocus then
		masterState.FocusedTargetNetId = nil
	end
	local isPacified = now < simHero.PacifiedUntil
		or Tower.GetSafety(simHero, simHero.Position).CombatSafe == true
		or sprintDisengage

	-- Free-following squads fight around the Master and disengage when the Master walks off;
	-- assigned squads roam the floor up to maxLeash and join squadmates' fights.
	local squadAnchorPos = masterPos
	if not assignedRoom and masterState and not squadAnchorPos then
		local bestSlot = 999
		for _, h in pairs(masterState.DeployedHeroes) do
			if h.State ~= "COMA" and h.CurrentHP > 0 and (h.SlotIndex or 99) < bestSlot then
				squadAnchorPos = h.Position
				bestSlot = h.SlotIndex or 99
			end
		end
	end

	local engage: HeroTargeting.Context = {
		MasterPos = masterPos,
		Assigned = assignedRoom ~= nil,
		Leash = maxLeash,
		Now = now,
		FocusedTargetNetId = masterState and masterState.FocusedTargetNetId,
		SquadAnchorPos = squadAnchorPos,
		RouteCost = if assignedRoom
			then function(from: Vector3, to: Vector3): number
				return SquadMovement.RouteCost(simHero.FloorId, from, to, assignedRoom.Origin)
			end
			else nil,
	}
	local assist: { number }? = nil
	-- A pacified hero (Hub, sanctuary, recall) selects nothing, so its assist list would be discarded:
	-- building it scanned every active tower mob for every idle Hub hero at sim rate.
	if isPacified then
		-- nothing
	elseif assignedRoom and masterState then
		assist = SquadMovement.BuildAssignedAssistList(simHero.Owner, simHero, masterState.DeployedHeroes)
	elseif not assignedRoom and masterState and squadAnchorPos then
		assist = buildFreeSquadAssistList(simHero.Owner, simHero, masterState, squadAnchorPos, now, maxLeash)
	end
	local targetMob: SimMob? = HeroTargeting.Select(simHero, ActiveMobsByNetId, engage, isHostileMob, isPacified, assist)
	simHero.TargetId = simHero.TargetNetId
	local targetPos: Vector3? = targetMob and targetMob.Position
	local targetEnemyHero: SimHero? = nil -- outside duels heroes only ever fight mobs (stepDuelHero handles hero-vs-hero)

	if simHero.State == "FOLLOW_MASTER" or not targetPos then
		movementHero.AlternativeAttackGoal = nil
		movementHero.CombatManeuver = nil
		if not assignedRoom then
			local plan = SquadMovement.PlanActiveFollow(simHero.Owner, simHero, masterPos, now, {
				HeroBaseSpeed = heroBaseSpeed,
				Overdrive = isOverdrive,
				PlaceOnGround = function(base: Vector3, offset: Vector3): Vector3
					return HeroNavigation.PlaceOnGround(base, offset)
				end,
				CanShortcut = function(from: Vector3, goal: Vector3): boolean
					return HeroNavigation.CanShortcut(from, goal)
				end,
			})
			movementHero.ServerRouteLag = plan.RouteLag
			movementHero.FormationTarget = plan.TerminalGoal
			movementHero.TrailGoal = plan.Goal
			local distToTerminal = (plan.TerminalGoal - simHero.Position).Magnitude
			if distToTerminal > .5 then
				local outcome = HeroNavigation.Step(simHero, plan.Goal, plan.FollowSpeed * dt, now, dt)
				movementHero.NavigationStatus = outcome.Status
				unstickHero(simHero, outcome, plan.RouteLag, masterPos, now, isPacified)
			else
				HeroNavigation.Pause(simHero)
			end
		else
			local regroupAnchor = if assignedAnchor then assignedAnchor.RegroupAnchor else masterPos
			local plan = SquadMovement.PlanAssignedRegroup(simHero.Owner, simHero, regroupAnchor, now, {
				HeroBaseSpeed = heroBaseSpeed,
				Overdrive = isOverdrive,
				PlaceOnGround = function(base: Vector3, offset: Vector3): Vector3
					return HeroNavigation.PlaceOnGround(base, offset)
				end,
			})
			movementHero.ServerRouteLag = plan.RouteLag
			movementHero.FormationTarget = plan.TerminalGoal
			movementHero.TrailGoal = plan.Goal
			local distToGoal = (plan.Goal - simHero.Position).Magnitude

			if distToGoal > .5 then
				local outcome = HeroNavigation.Step(simHero, plan.Goal, plan.FollowSpeed * dt, now, dt)
				movementHero.NavigationStatus = outcome.Status
				unstickHero(simHero, outcome, plan.RouteLag, regroupAnchor, now, isPacified)
			else
				HeroNavigation.Pause(simHero)
			end
		end

		return
	end

	SquadMovement.MarkCombat(simHero.Owner, simHero)

	local distToTarget = (simHero.Position - targetPos).Magnitude
	local inRange = distToTarget <= simHero.AttackRange and HeroNavigation.CanAttack(simHero.Position, targetPos)

	-- Fight positioning: sidestep telegraphs, kite, flank and spread between the hero's own attacks.
	local maneuverKind = if targetMob
		then stepCombatManeuver(simHero, targetMob, inRange, heroBaseSpeed * overdriveMult, if assignedRoom then nil else masterPos, dt, now)
		else nil
	if maneuverKind and maneuverKind ~= "HOLD" then
		distToTarget = (simHero.Position - targetPos).Magnitude
		inRange = distToTarget <= simHero.AttackRange and HeroNavigation.CanAttack(simHero.Position, targetPos)
	end
	if maneuverKind == "EVADE" or (maneuverKind == "HOLD" and not inRange) then
		-- Getting clear comes first. The swing timer keeps running so the hero strikes as soon as it is back.
		simHero.State = "MOVE_TO_TARGET"
		simHero.AttackCooldown = math.max(0, simHero.AttackCooldown - dt)
		if maneuverKind == "HOLD" then
			HeroNavigation.Pause(simHero)
			local toTarget = targetPos - simHero.Position
			if toTarget.Magnitude > 0.01 then
				simHero.Yaw = math.atan2(-toTarget.X, -toTarget.Z)
			end
		end
		return
	end

	if not inRange then
		simHero.State = "MOVE_TO_TARGET"
		local moveGoal = targetPos
		local altGoal = movementHero.AlternativeAttackGoal
		if targetMob and altGoal and altGoal.NetId == targetMob.NetId and altGoal.Generation == (targetMob.EntityGeneration or 0) then
			if (altGoal.Position - targetPos).Magnitude <= simHero.AttackRange and HeroNavigation.CanAttack(altGoal.Position, targetPos) then
				moveGoal = altGoal.Position
			else
				movementHero.AlternativeAttackGoal = nil
			end
		end
		local distToGoal = (simHero.Position - moveGoal).Magnitude
		-- Closing on a target: the archetype's approach speed (Strikers run in faster), never slower
		-- than the follow speed that keeps up with a sprinting Master.
		local approachSpeed = math.max(baseFollowSpeed, heroBaseSpeed * overdriveMult * HeroCombatMovement.Profile(simHero.Archetype).ApproachSpeed)
		local stepDist = if moveGoal == targetPos
			then math.min(math.max(.5, distToTarget - simHero.AttackRange * .85), approachSpeed * dt)
			else math.min(math.max(.5, distToGoal), approachSpeed * dt)
		local outcome = HeroNavigation.Step(simHero, moveGoal, stepDist, now, dt)
		movementHero.NavigationStatus = outcome.Status
		if outcome.Status == "UNREACHABLE" and targetMob then
			SquadMovement.HandleCombatMoveOutcome(simHero.Owner, simHero, targetMob, outcome, now, {
				ExcludeSeconds = 5,
				PlaceOnGround = function(base: Vector3, offset: Vector3): Vector3
					return HeroNavigation.PlaceOnGround(base, offset)
				end,
				CanAttack = function(from: Vector3, to: Vector3): boolean
					return HeroNavigation.CanAttack(from, to)
				end,
				CanShortcut = function(from: Vector3, to: Vector3): boolean
					return HeroNavigation.CanShortcut(from, to)
				end,
				ClearNavigation = function(h: any)
					HeroNavigation.Clear(h)
				end,
			})
		elseif outcome.Status == "ARRIVED" then
			movementHero.AlternativeAttackGoal = nil
		end
	else
		if not maneuverKind or maneuverKind == "HOLD" then
			HeroNavigation.Pause(simHero)
		end
		simHero.State = "ATTACKING"
		local delta = targetPos - simHero.Position
		if delta.Magnitude > 0.01 then
			simHero.Yaw = math.atan2(-delta.X, -delta.Z)
		end

		performHeroAttack(simHero, targetPos, targetMob, targetEnemyHero, distToTarget, now, dt, isOverdrive)
	end
end

--============================================================================
-- 9. COMPACT BINARY BUFFER SERIALIZATION & 5 HZ HEARTBEAT
--============================================================================

local STATE_TO_ENUM: { [HeroSimState]: number } = {
	FOLLOW_MASTER = 1,
	MOVE_TO_TARGET = 2,
	ATTACKING = 3,
	COMA = 4,
	VICTORY = 5, -- EntityRenderer plays the hero's Victory clip
}

local ENEMY_STATE_TO_ENUM: { [string]: number } = { IDLE = 20, CHASE = 21, WINDUP = 22, RECOVERY = 23, RESET = 24, PATROL = 25 }
-- One reused wire record per sim entity (weak keys, so despawned entities drop out). The encoder only
-- reads these fields, so cloning the whole sim table every snapshot was wasted allocation.
local SnapshotRecords: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
local function broadcastReplicationSnapshot(now: number)
 -- Rosters queued this tick go out before the snapshot that carries their entities.
 flushFloorBootstraps()
 SnapshotSequence=(SnapshotSequence+1)%4294967296
 local serverNow=Workspace:GetServerTimeNow()
 local byFloor={}
 for _,collection in {ActiveHeroesByNetId,ActiveMobsByNetId} do for _,e in pairs(collection) do
  if e.IsAlive==false then continue end
  local room=Tower.GetRoom(e.FloorId)
  if not room or room.RoomGeneration~=e.RoomGeneration then continue end
  if not Protocol.InBounds(e.Position,room.Origin,room.Bounds) or (room.VoidCatchY~=nil and (e.Position.Y-room.Origin.Y)<=room.VoidCatchY) then
   warn("Tower entity recovered outside bounds",e.NetId);e.Position=room.Arrival.Position-Vector3.new(0,3.5,0);HeroNavigation.Clear(e)
  end
  local hero=e.Owner~=nil
  local entry=SnapshotRecords[e];if not entry then entry={};SnapshotRecords[e]=entry end
  entry.NetId=e.NetId;entry.EntityGeneration=e.EntityGeneration;entry.Position=e.Position;entry.Yaw=e.Yaw
  entry.CurrentHP=e.CurrentHP;entry.MaxHP=e.MaxHP;entry.Stamina=e.Stamina;entry.ActionSequence=e.ActionSequence
  entry.StateEnum=hero and (STATE_TO_ENUM[e.State] or 1) or (e.TowerEnemy and ENEMY_STATE_TO_ENUM[e.State] or (10+(e.Phase or 1)))
  entry.Flags=hero and (1+(now<e.OverdriveUntil and 2 or 0)+(now<e.PacifiedUntil and 4 or 0))
   or (e.TowerEnemy and (((SupportRules.Shielded(e,serverNow) or (e.AffixShield or 0)>0) and 8 or 0)+(SupportRules.Roused(e,serverNow) and 16 or 0)
    +(AffixRules.IsAffixed(e) and 32 or 0))) or 0
  local list=byFloor[e.FloorId];if not list then list={};byFloor[e.FloorId]=list end
  table.insert(list,entry)
 end end
 -- Encode once per floor + room generation; players there differ only by ViewEpoch in the header.
 local encoded={}
 for _,p in Players:GetPlayers() do
  local c=Tower.Context(p)
  local key=`{c.FloorId}:{c.RoomGeneration}`
  local shared=encoded[key]
  if not shared then
   shared={ViewEpoch=c.ViewEpoch,Packets=Protocol.Encode(c,byFloor[c.FloorId] or {},SnapshotSequence,serverNow)}
   encoded[key]=shared
  end
  local packets=if shared.ViewEpoch==c.ViewEpoch then shared.Packets else Protocol.WithViewEpoch(shared.Packets,c.ViewEpoch)
  for _,packet in packets do TowerRemotes.TowerSnapshot:FireClient(p,packet) end
 end
end
-- Summons (or joins) the floor boss for a player whose own kill threshold is met. At most one boss is alive per floor.
local function summonFloorBoss(player: Player, progress: TowerProgress.PlayerFloorProgress)
 if not Encounters then return end
 local floorId = progress.FloorId
 local existing = Encounters:GetActiveBoss(floorId)
 local bossMob = existing or Encounters:SpawnBoss(floorId, player)
 -- If the room is not ready, leave the summon armed so the next kill retries it.
 progress.BossSpawned = bossMob ~= nil
 progress.BossNetId = bossMob and bossMob.NetId or nil
 if FloorProgressRemote then FloorProgressRemote:FireClient(player, progress) end
 local dm = getDataManager()
 if existing then
  dm.SendToast(player, string.format("Boss is awake|Defeat it to open Floor %d", floorId + 1), "WARN")
 elseif bossMob then
  dm.SendToast(player, string.format("Boss summoned|Defeat it to open Floor %d", floorId + 1), "WARN")
 end
 -- First boss: a one-time hint that the Overdrive whistle is for its recovery after a Signature.
 if bossMob and dm.ClaimGuideMoment and dm.ClaimGuideMoment(player, "WhistleHint") then
  GuideMomentRemote:FireClient(player, { Kind = "HINT_WHISTLE" })
 end
end

local function resetPlayerTowerEncounter(player: Player, reason: string?)
	local progress = ActivePlayerProgress[player]
	local state = Tower.GetState(player)
	local floorId = (progress and progress.FloorId) or (state and state.FloorId) or 0
	ActivePlayerProgress[player] = nil

	if floorId > 0 and Encounters then
		local others = 0
		for p, _ in pairs(ActiveMasters) do
			if p ~= player and p.Parent == Players and Tower.GetState(p).FloorId == floorId then
				others += 1
			end
		end
		if others == 0 then
			Encounters:ClearFloorBoss(floorId)
		end
	end

	if FloorProgressRemote and player.Parent == Players then
		FloorProgressRemote:FireClient(player, TowerProgress.CreateProgress(0))
	end
end

-- Phase H: when a floor's boss falls, two portals rise at the back of the Apex (TowerLayout.PortalSpots),
-- built with TowerPortalKit in the biome's colours: Ascend (or Return to Hub on floor 50) and Rerun,
-- which sends the Master back to this floor's Sanctuary with a fresh kill counter. Both need the Master
-- to have cleared this floor themselves; both are hold-to-use prompts with a debounce.
local function spawnFloorAscensionPortal(floorId: number, _position: Vector3?)
	local room = Tower.GetRoom(floorId)
	if not room or not room.Model then return end
	if room.Model:FindFirstChild("FloorAscensionPortal") then return end
	local floorSpec = TowerRewards.Get(floorId)
	if not floorSpec then return end

	local nextFloorId = floorId + 1
	local isMaxFloor = floorId >= TowerRewards.FloorCount
	local theme = TowerRoomBuilder.Theme(floorSpec.BiomeId)
	local stone, gold = TowerPortalKit.Palette(theme)
	local spots = TowerLayout.PortalSpots(floorSpec.IndexInBiome, floorId)

	local holder = Instance.new("Model")
	holder.Name = "FloorAscensionPortal"
	holder.Parent = room.Model

	-- Weak keys: a Player who leaves is not held alive by this per-room table.
	local debounce: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
	local function travelRequest(state: any): any
		return {
			ContractVersion = 1,
			RequestId = HttpService:GenerateGUID(false),
			CharacterGeneration = state.CharacterGeneration,
			ExpectedLocationRevision = state.LocationRevision,
			ExpectedSquadRevision = state.SquadRevision,
		}
	end
	-- Shared gate: on this floor, not travelling, cleared it themselves, and not spamming.
	local function allowed(player: Player): any
		local now = os.clock()
		if (debounce[player] or 0) > now then return nil end
		debounce[player] = now + 4.0
		local state = Tower.GetState(player)
		if not state or state.FloorId ~= floorId or Tower.IsTransitioning(player) then return nil end
		local profile = getDataManager().GetProfile(player)
		if not profile or (profile.HighestClearedFloor or 0) < floorId then
			getDataManager().SendToast(player, "Portal locked|Defeat this floor's boss first", "WARN")
			return nil
		end
		return state
	end

	local function portal(spotName: string, glow: Color3, actionText: string, objectText: string, onUse: (Player, any) -> ())
		local spot = spots[spotName]
		local ground = HeroNavigation.Ground(room.Origin + Vector3.new(spot.X, spot.Y + 6, spot.Z), nil, 2, 12)
			or room.Origin + Vector3.new(spot.X, spot.Y, spot.Z)
		local _, trigger = TowerPortalKit.Build(holder, CFrame.new(ground), {
			Name = "BossPortal_" .. spotName,
			TriggerName = "PortalTrigger",
			Scale = PortalAssets.BossScale,
			Glow = glow,
			Stone = stone,
			Gold = gold,
			StoneMaterial = theme.TrimMaterial,
		})
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = spotName .. "Prompt"
		prompt.ActionText = actionText
		prompt.ObjectText = objectText
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.HoldDuration = 0.35
		prompt.MaxActivationDistance = 15
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("TowerPortalAction", if spotName == "Rerun" then "RERUN" elseif isMaxFloor then "RETURN" else "ASCEND")
		prompt:SetAttribute("TowerPortalFloorId", floorId)
		prompt:SetAttribute("TowerPortalDestination", if spotName == "Rerun" then floorId elseif isMaxFloor then 0 else nextFloorId)
		prompt.Parent = trigger
		prompt.Triggered:Connect(function(player: Player)
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not hrp or (hrp.Position - trigger.Position).Magnitude > 28 then return end
			local state = allowed(player)
			if state then onUse(player, state) end
		end)
	end

	portal("Ascend", theme.LightColor, if isMaxFloor then "Return to Hub" else string.format("Ascend to Floor %d", nextFloorId), "Floor Portal",
		function(player, state)
			if isMaxFloor then
				Tower.ReturnToHub(player, travelRequest(state), true)
			else
				-- Land at the next floor's Sanctuary (its normal arrival), where carried relics bank on arrival.
				Tower.VisitFloor(player, nextFloorId, travelRequest(state), true)
			end
		end)

	portal("Rerun", Color3.fromRGB(120, 245, 150), string.format("Rerun Floor %d", floorId), "Floor Portal",
		function(player, state)
			-- Rerunning the floor revives KO'd heroes just like transitioning floors.
			reviveDownedOnTransition(player)
			-- A fresh kill counter for this floor, no leftover surge pack, landing on the boss platform
			-- (TowerFloorService.ApexArrival) so carried relics stay in the satchel until hauled to the Sanctuary.
			local progress = TowerProgress.CreateProgress(floorId)
			ActivePlayerProgress[player] = progress
			if FloorProgressRemote then FloorProgressRemote:FireClient(player, progress) end
			local ledger = Tower.Encounters and Tower.Encounters[floorId]
			if ledger and ledger.Surge then
				for netId, m in pairs(ledger.Surge) do
					if m.SummonedByUserId == player.UserId then
						ActiveMobsByNetId[netId] = nil
						ProgressionHits[netId] = nil
						ledger.Surge[netId] = nil
					end
				end
			end
			local carrying = if _G.RelicService and _G.RelicService.GetSatchel then #_G.RelicService.GetSatchel(player) else 0
			local detail = if carrying > 0 then "Kill counter reset · Haul relics to Sanctuary to bank" else "Kill counter reset"
			getDataManager().SendToast(player, string.format("Floor %d again|%s", floorId, detail), "INFO")
			Tower.VisitFloor(player, floorId, travelRequest(state), true, "APEX")
		end)

	for _, p in Players:GetPlayers() do
		local state = Tower.GetState(p)
		if state and state.FloorId == floorId then
			local choices = if isMaxFloor then "Return to Hub or Rerun" else "Ascend or Rerun"
			getDataManager().SendToast(p, "Portals open|" .. choices, "SUCCESS")
		end
	end
end
local function squadCount(player: Player): number
 local state=ActiveMasters[player];local n=0
 if state then for _,h in pairs(state.DeployedHeroes) do if h.CurrentHP>0 and h.State~="COMA" then n+=1 end end end
 return n
end
Tower.RegisterAdapter("Combat",{
 Count=squadCount,
 -- isPlayerInDuel is a local declared further down; reaching it from here read a nil global and threw on
 -- every VISIT/HUB/ASSIGN/RECALL (the request never got a reply). CombatSimulation.IsInDuel is set by then.
 IsInDuel=function(player)
  return CombatSimulation.IsInDuel ~= nil and CombatSimulation.IsInDuel(player)
 end,
 -- Phase 6 boss lock: true while a summoned boss this Master has damaged is alive and the squad has not wiped.
 BossLocked=function(player,floorId)
  local boss=Encounters and Encounters:GetActiveBoss(floorId)
  if not boss then return false end
  if ((boss.DamageLedger and boss.DamageLedger[player.UserId]) or 0)<=0 then return false end
  local m=ActiveMasters[player]
  return m~=nil and not m.IsSquadWiped
 end,
 ValidateRoster=function(player)
  local m=ActiveMasters[player];local profile=_G.DataManager.GetProfile(player)
  if not m or not profile then return false end
  for uuid,h in pairs(m.DeployedHeroes) do
   local data=profile.Heroes[uuid]
   -- Downed (COMA) heroes still belong to the roster; partial squads may travel.
   if not data or data.Assignment~="SQUAD_SLOT_"..h.SlotIndex or (data.ComaUntilTimestamp or 0)>os.time() then return false end
  end
  return true
 end,
 CaptureSquad=function(player)
  local m=ActiveMasters[player];if not m then return {} end
  local saved={Master=m,FocusedTargetNetId=m.FocusedTargetNetId,TargetEnemyUserId=m.TargetEnemyUserId,LastRecallClock=m.LastRecallClock,Heroes={}}
  for _,h in pairs(m.DeployedHeroes) do table.insert(saved.Heroes,{Ref=h,Position=h.Position,FloorId=h.FloorId,RoomGeneration=h.RoomGeneration,EntityGeneration=h.EntityGeneration,
   TargetNetId=h.TargetNetId,State=h.State,PacifiedUntil=h.PacifiedUntil,ActionSequence=h.ActionSequence}) end
  return saved
 end,
 RestoreSquad=function(saved)
  if not saved.Master then return end
  saved.Master.FocusedTargetNetId=saved.FocusedTargetNetId;saved.Master.TargetEnemyUserId=saved.TargetEnemyUserId;saved.Master.LastRecallClock=saved.LastRecallClock
  for _,entry in saved.Heroes do for _,key in {"Position","FloorId","RoomGeneration","EntityGeneration","TargetNetId","State","PacifiedUntil","ActionSequence"} do entry.Ref[key]=entry[key] end;HeroNavigation.Clear(entry.Ref);SquadMovement.Reset(entry.Ref.Owner) end
 end,
 CanRecall=function(player) local m=ActiveMasters[player];return m~=nil and os.clock()-m.LastRecallClock>=CombatTuning:Get("RecallCooldown",player) end,
  Transfer=function(player,room,recall,anchor)
   local m=ActiveMasters[player];if not m then return end
   SquadMovement.Reset(player)
   m.FocusedTargetNetId=nil;m.TargetEnemyUserId=nil
   if recall then m.LastRecallClock=os.clock();ProgressionActivity[player]=os.clock() end
   local changedFloor=false
   for _,h in pairs(m.DeployedHeroes) do
    if h.FloorId~=room.FloorId then changedFloor=true end
    h.FloorId=room.FloorId;h.RoomGeneration=room.RoomGeneration;h.EntityGeneration+=1
    local spawnBase = anchor or (if room.FloorId > 0 then getAssignedSpawnRoot(room) else room.Arrival.Position)
    h.Position=HeroNavigation.PlaceNear(spawnBase,getFormationOffset(h.SlotIndex))
    h.TargetNetId=nil;h.TargetId=nil;h.IsFocusTarget=false;h.RecallOverride=true
    h.RespawnAt = nil
    if recall and room.FloorId == 0 then
     h.CurrentHP = h.MaxHP
     h.State = "FOLLOW_MASTER"
    elseif h.CurrentHP > 0 and h.State ~= "COMA" then
     h.State = "FOLLOW_MASTER"
    else
     h.State = "COMA"
    end
    h.PacifiedUntil=os.clock()+2;h.ActionSequence=0;HeroNavigation.Clear(h)
    for _,other in pairs(ActiveHeroesByNetId) do if other.TargetNetId==h.NetId then other.TargetNetId=nil;if other.CurrentHP > 0 and other.State ~= "COMA" then other.State="FOLLOW_MASTER" end end end
   end
   if recall and room.FloorId == 0 then
    m.IsSquadWiped = false
    m.CanCollectLoot = true
    if player.Character then
     player.Character:SetAttribute("SquadWiped", false)
    end
    SquadWipeStateRemote:FireClient(player, false)
    local profile = getDataManager().GetProfile(player)
    if profile then
     for _, hero in pairs(profile.Heroes) do
      hero.ComaUntilTimestamp = 0
     end
     getDataManager().SyncProfile(player)
    end
   end
   if room.FloorId == 0 then
    resetPlayerTowerEncounter(player, "EXIT_TO_HUB_OR_PLOT")
    restoreSquadOnPlot(player)
   else
    -- Moving between floors revives downed heroes at a fraction of their HP; it no longer heals anyone
    -- (same-floor recalls do nothing). The tower sanctuary is where standing heroes recover.
    if changedFloor then
     reviveDownedOnTransition(player)
    end
    local existing = ActivePlayerProgress[player]
    if not existing or existing.FloorId ~= room.FloorId or changedFloor then
     local progress = TowerProgress.CreateProgress(room.FloorId)
     ActivePlayerProgress[player] = progress
     if FloorProgressRemote then
      FloorProgressRemote:FireClient(player, progress)
     end
    else
     if existing.CurrentKills >= existing.RequiredKills and not existing.BossDefeated then
      local activeBoss = Encounters and Encounters:GetActiveBoss(room.FloorId)
      if not activeBoss then
       summonFloorBoss(player, existing)
      end
     end
     if FloorProgressRemote then
      FloorProgressRemote:FireClient(player, existing)
     end
    end
   end
   syncSquadStatus(player)
  end,
 Pins=function(id,gen)
  if Encounters and Encounters:Pins(id,gen) then return true end
  return false
 end,
 ResetPlayerTowerEncounter=resetPlayerTowerEncounter,
 Bootstrap=sendBootstrap,BootstrapAll=bootstrapAll,
})
if RunService:IsStudio() then CombatSimulation.DebugEntities=function() return ActiveHeroesByNetId,ActiveMobsByNetId end end
if RunService:IsStudio() then
 -- Phase 0 harness invokes the unchanged native state machine with isolated actors.
 CombatSimulation.DebugStepHero=stepHeroSimulation
 CombatSimulation.DebugStuckTracking=function(netId: number)
  return HeroNavigation.DebugTracking(netId)
 end
end

BossFights=BossFightTracker.new({
 PowerRatio=function(player: Player, floorId: number): number?
  local profile=getDataManager().GetProfile(player)
  local recommended=TowerRewards.RecommendedPower(floorId)
  if not profile or not recommended or recommended<=0 then return nil end
  return StatFormulas.GetTowerSquadPower(profile)/recommended
 end,
 OnEnd=function(player: Player, summary: any) TowerTelemetry.BossFight(player, summary) end,
 -- A player's first boss or Alpha fight enrolls them in any CombatTuning experiment they meet.
 OnOpen=function(player: Player) CombatTuning:Reached(player) end,
 MercyEnabled=function(player: Player) return CombatTuning:Get("BossMercy",player)==true end,
})
Encounters=EncounterRuntime.new({Tower=Tower,Heroes=ActiveHeroesByNetId,Mobs=ActiveMobsByNetId,Navigation=HeroNavigation,Allocate=allocateNetId,
 Tuning=CombatTuning,
 BossFight=BossFights,
 Changed=queueFloorBootstrap,
 OnRaidSignature=function(mob,now) if _G.RaidService then _G.RaidService.OnSignature(mob,now) end end,
 Announce=function(floorId,text)
  for _,p in Players:GetPlayers() do
   local s=Tower.GetState(p)
   if s and s.FloorId==floorId then getDataManager().SendToast(p,text,"WARN") end
  end
 end,
 Send=function(context,message)
  CombatLifecycleRevision+=1;message.LifecycleRevision=CombatLifecycleRevision
  Tower.BroadcastAt(TowerRemotes.TowerAction,context,message)
 end,
 Damage=function(victim,damage,mob,ranged)
  if victim.Player then return end -- The commander is not a combatant.
  if victim.DuelId then return end -- Mobs leave duelling squads alone.
  if not Tower.Same(victim,mob) or Tower.GetSafety(victim,victim.Position).CombatSafe then return end
  if victim.Player then
   local hp=victim.Humanoid.Health;victim.Humanoid:TakeDamage(damage)
   Tower.BroadcastAt(CombatVFXRemote,victim,"HIT_SPARK",victim.Position,hp-victim.Humanoid.Health,false,true)
  else
   -- Caspian's Looking-Glass Bulwark: part of a ranged hit goes back to the shooter.
   if ranged and mob and (victim.ReflectExpires or 0) > os.clock() and (victim.ReflectPercent or 0) > 0 and (mob.CurrentHP or 0) > 0 then
    local back = math.max(1, math.round(damage * victim.ReflectPercent))
    if Encounters then back = Encounters:OnMobHit(mob, back) end
    mob.CurrentHP = math.max(0, mob.CurrentHP - back)
    if mob.DamageLedger and victim.Owner then mob.DamageLedger[victim.Owner.UserId] = (mob.DamageLedger[victim.Owner.UserId] or 0) + back end
    Tower.BroadcastAt(CombatVFXRemote, mob, "HIT_SPARK", mob.Position, back, false, false)
    -- Cosmetic: clients draw the reflection from the hero back to the shooter (amount = hero NetId).
    Tower.BroadcastAt(CombatVFXRemote, victim, "REFLECT", mob.Position, victim.NetId, back)
    if mob.CurrentHP <= 0 and victim.Owner then handleMobDeath(mob, victim.Owner) end
   end
   local heroBarrier = victim.BarrierHP or 0
   if heroBarrier > 0 and (victim.BarrierExpires or 0) > os.clock() then
       local absorbed = math.min(heroBarrier, damage)
       victim.BarrierHP = heroBarrier - absorbed
       damage -= absorbed
   end
   local actualDamage=math.min(victim.CurrentHP,damage)
   if damage>0 then victim.LastDamagedAt=os.clock() end -- CombatResets: sanctuary healing waits after a hit
   victim.CurrentHP=math.max(0,victim.CurrentHP-damage)
   Tower.BroadcastAt(CombatVFXRemote,victim,"HIT_SPARK",victim.Position,actualDamage,false,true)
   if victim.CurrentHP<=0 then knockHeroIntoComa(victim,COMA_DURATION_DEFAULT) end
  end
 end,
  Reward=function(mob,killer)
   if (mob :: any).RaidBoss or (mob :: any).RaidAdd then
    -- Raid payouts are by damage share at the end of the fight (RaidService), never per kill.
    if (mob :: any).RaidBoss and _G.RaidService then _G.RaidService.OnBossDeath(mob,killer) end
    return
   end
   awardParticipationXP(mob)
   local dm = getDataManager()
   local isBoss = (mob :: any).Role == "BOSS"

   if not isBoss then
    if killer and killer.Parent == Players then
     -- Phase 6: an assigned squad farms Gold, gems and XP anywhere; relics and floor progress need its Master on the floor.
     local masterHere = Tower.GetState(killer).FloorId == mob.FloorId
     local marketMult = dm.GetMarketMultiplier and dm.GetMarketMultiplier(killer) or 1.0
     marketMult *= dm.GetFriendBoostMultiplier and dm.GetFriendBoostMultiplier(killer) or 1.0 -- friend boost (GDD §4.8)
     marketMult *= dm.GetPotionMultiplier and dm.GetPotionMultiplier(killer, "Gold") or 1.0 -- Gold Potion (GDD §4.9)
     local profile = dm.GetProfile(killer)
     if profile then
      local reward = TowerRewards.GetKillRewards(mob.FloorId, mob.Role)
      local eventMods = (mob :: any).EventMods -- stamped at spawn by a timed tower event (Phase G)
      local killGold = math.round(reward.Gold * marketMult * AffixRules.GoldMultiplierFor(mob) * (eventMods and eventMods.GoldMult or 1))
      local rawGems = reward.Gems * (dm.GetPotionMultiplier and dm.GetPotionMultiplier(killer, "Gems") or 1.0) -- Gem Potion
      local killGems = math.round(rawGems)
      profile.Currencies.Gold += killGold
      profile.Currencies.Gems += killGems
      -- The sent squad's ledger (DispatchLedger) counts what was credited, wherever the Master is.
      Tower.RecordSquadLoot(killer, mob.FloorId, "Gold", killGold)
      Tower.RecordSquadLoot(killer, mob.FloorId, "Gems", killGems)
      Tower.RecordSquadLoot(killer, mob.FloorId, "Kills", 1)
      -- The Master's own run counts only what happens on their floor; a squad farming elsewhere has its ledger.
      if masterHere then TowerRuns.AddEarnings(killer, killGold, killGems, 1) end
      -- Battle Pass XP by enemy role (GDD §4.9); it travels with the SyncLight below.
      if dm.AddPassXp then
       Tower.RecordSquadLoot(killer, mob.FloorId, "PassXp", dm.AddPassXp(killer, if mob.Role == "ALPHA" then "KillAlpha" elseif mob.Role == "ELITE" then "KillElite" else "KillRegular"))
      end
      local stones = TowerRewards.RollPromotionStones(mob.FloorId, mob.Role, math.random(), math.random())
      if stones > 0 then
       Tower.RecordSquadLoot(killer, mob.FloorId, "Stones", stones)
       profile.PitMaterials = profile.PitMaterials or {}
       profile.PitMaterials.PromotionStone = (profile.PitMaterials.PromotionStone or 0) + stones
       dm.SendToast(killer, string.format("Loot|+%d Promotion Stone%s", stones, if stones == 1 then "" else "s"), "SUCCESS")
      end
      dm.SyncLight(killer) -- Gold, Gems and stones only: no squad rebuild per kill
      -- An affixed Elite (Phase F) drops relics far more often; tiers stay by role, so Cores stay Elite-only.
      local tier = TowerRewards.RollRelic(mob.FloorId, mob.Role, AffixRules.DropRoll(mob, math.random()), math.random(), eventMods)
      if masterHere and tier and _G.RelicService then
       _G.RelicService.SpawnRelic(tier, mob.Position, killer.UserId)
      end
     end

     local progress = ActivePlayerProgress[killer]
     if masterHere then
     if not progress or progress.FloorId ~= mob.FloorId then
      progress = TowerProgress.CreateProgress(mob.FloorId)
      ActivePlayerProgress[killer] = progress
      if FloorProgressRemote then
       FloorProgressRemote:FireClient(killer, progress)
      end
     end
     if progress and progress.FloorId == mob.FloorId and not (mob :: any).NoKillCredit then
      local stamped = (mob :: any).EventMods
      local shouldSpawn = TowerProgress.RecordKill(progress, mob.Role, stamped and stamped.KillMult or nil)
      if not shouldSpawn and TowerProgress.CheckSurge(progress) then
       Encounters:SpawnSurge(mob.FloorId, killer, mob.Position)
       getDataManager().SendToast(killer, "Surge pack|Heading for your squad", "WARN")
      end
      local activeBoss = Encounters and Encounters:GetActiveBoss(mob.FloorId)
      if (shouldSpawn or (progress.CurrentKills >= progress.RequiredKills and not activeBoss and not progress.BossDefeated)) then
       summonFloorBoss(killer, progress)
      end
      if FloorProgressRemote then
       FloorProgressRemote:FireClient(killer, progress)
      end
     end
     end
    end
   else
    -- Boss Defeated: distribute full copies of uncontestable rewards to participants with >= 3% damage
    -- The contested relic goes to the killer, or to the top present participant when the killer's Master isn't on the floor.
    local relicCandidates = {}
    for p, _ in pairs(ActiveMasters) do
     if Tower.GetState(p).FloorId == mob.FloorId and p.Parent == Players then
      table.insert(relicCandidates, { UserId = p.UserId, Damage = (mob.DamageLedger and mob.DamageLedger[p.UserId]) or 0, IsKiller = p == killer })
     end
    end
    local relicOwnerId = TowerProgress.PickRelicOwner(relicCandidates, mob.MaxHP)
    for p, _ in pairs(ActiveMasters) do
     local s = Tower.GetState(p)
     if s.FloorId == mob.FloorId and p.Parent == Players then -- Phase 6: only a Master standing on the floor can clear it
      local damage = (mob.DamageLedger and mob.DamageLedger[p.UserId]) or 0
      if TowerProgress.CheckParticipation(damage, mob.MaxHP, p == killer) then
       local marketMult = dm.GetMarketMultiplier and dm.GetMarketMultiplier(p) or 1.0
       marketMult *= dm.GetFriendBoostMultiplier and dm.GetFriendBoostMultiplier(p) or 1.0 -- friend boost (GDD §4.8)
       marketMult *= dm.GetPotionMultiplier and dm.GetPotionMultiplier(p, "Gold") or 1.0 -- Gold Potion (GDD §4.9)
       local profile = dm.GetProfile(p)
       local reward = TowerRewards.GetKillRewards(mob.FloorId, "BOSS")
       -- Phase 6 M4: the first clear of a floor is the big payout (Gold x3, gems that grow with depth, a guaranteed relic);
       -- repeat kills only pay Gold and a coin-flip relic, so a cleared floor is a farm, not a gem fountain.
       local firstClear = profile ~= nil and mob.FloorId > (profile.HighestClearedFloor or 0)
       local bossTier = if mob.FloorId % 5 == 0 then math.floor(mob.FloorId / 5) else 0
       local firstBiomeClear = bossTier > 0 and profile ~= nil and bossTier > (profile.HighestClearedBiomeBoss or 0)
       local bossEventMods = (mob :: any).EventMods
       local bossGold = math.round(reward.Gold * marketMult * (if firstClear then 3 else 1) * (bossEventMods and bossEventMods.GoldMult or 1))
       -- Kill gems: Biome Bosses pay the BOSS rate, other floor bosses the ALPHA rate, plus first-clear bonuses.
       local bossKill = TowerRewards.GetKillRewards(mob.FloorId, if bossTier > 0 then "BOSS" else "ALPHA")
       -- Gem Potion: the kill rate only; the first-clear bonuses below are fixed.
       local rawBossGems = bossKill.Gems * (dm.GetPotionMultiplier and dm.GetPotionMultiplier(p, "Gems") or 1.0)
       local bossGems = math.round(rawBossGems)
       -- Economy Step 9 (GemReanchor): first clears carry the Gems (25 + 5 x floor, 500 per Biome Boss tier).
       if firstClear then bossGems += TowerRewards.FirstClearGems(mob.FloorId) end
       if firstBiomeClear then bossGems += TowerRewards.BiomeBossFirstClearGems(bossTier) end
       local stoneRole = if bossTier > 0 then "BOSS" else "ALPHA"
       local bossStones = if firstClear
        then TowerRewards.GetFirstClearPromotionStones(mob.FloorId, stoneRole)
        else TowerRewards.RollPromotionStones(mob.FloorId, stoneRole, math.random(), math.random())
       if profile then
        profile.Currencies.Gold += bossGold
        profile.Currencies.Gems += bossGems
        if bossStones > 0 then
         profile.PitMaterials = profile.PitMaterials or {}
         profile.PitMaterials.PromotionStone = (profile.PitMaterials.PromotionStone or 0) + bossStones
        end
        profile.HighestClearedFloor = math.max(profile.HighestClearedFloor or 0, mob.FloorId)
        profile.MaxFloorReached = math.max(profile.MaxFloorReached or 0, mob.FloorId + 1)
        if dm.ReportProgress then dm.ReportProgress(p, "FloorCleared", mob.FloorId) end
        Tower.RecordSquadLoot(p, mob.FloorId, "Gold", bossGold)
        Tower.RecordSquadLoot(p, mob.FloorId, "Gems", bossGems)
        Tower.RecordSquadLoot(p, mob.FloorId, "Stones", bossStones)
        Tower.RecordSquadLoot(p, mob.FloorId, "Bosses", 1)
        if dm.AddPassXp then
         Tower.RecordSquadLoot(p, mob.FloorId, "PassXp", dm.AddPassXp(p, if bossTier > 0 then "BiomeBoss" else "FloorBoss"))
         if firstClear then Tower.RecordSquadLoot(p, mob.FloorId, "PassXp", dm.AddPassXp(p, "FirstClear")) end
        end
        dm.SyncProfile(p)
        TowerRuns.AddEarnings(p, bossGold, bossGems, 0)
        TowerRuns.RecordFloorClear(p, mob.FloorId, firstClear)
        CombatSimulation.RefreshPlayerHeroStats(p) -- a new highest floor raises the Rift Attunement cap
       end

       -- One contested relic roll per boss kill, tagged to the killer: guaranteed on a first clear, the boss's drop
       -- chance afterwards. Alphas (floors 1-4 of a biome) and Biome Bosses drop the Calamity Heart; the first
       -- clear of every floor's boss pays at least a Cursed Urn (a Geode roll is upgraded).
       -- A new Master's first Floor 1 clear always pays them a relic, even when someone else landed
       -- the kill, and nobody else can carry it (first-session-and-social-plan.md A4).
       local firstRelic = firstClear and mob.FloorId == 1
       local relicOwner = p.UserId == relicOwnerId
       if (relicOwner or firstRelic) and _G.RelicService then
        local relicRole = if bossTier > 0 then "BOSS" else "ALPHA"
        local relicTier = TowerRewards.RollRelic(mob.FloorId, relicRole, if firstClear then 0 else math.random(), math.random(),
         bossEventMods) -- Stamped at spawn (Alpha Hunt raises the Heart share; Calamity Hour raises tiers)
        if relicTier and firstClear then
         local biome = RelicConfig.GetBiomeForFloor(mob.FloorId)
         if biome and relicTier == biome.DropTable[1] then
          relicTier = biome.DropTable[2]
         elseif relicTier == "MANA_GEODE" then
          relicTier = "CURSED_URN"
         end
        end
        if relicTier then
         local at = if relicOwner then mob.Position else mob.Position + Vector3.new(math.random(-4, 4), 0, math.random(-4, 4))
         _G.RelicService.SpawnRelic(relicTier, at, p.UserId, firstRelic)
        end
       end

       if bossTier > 0 then
        dm.RecordBiomeBossClear(p, bossTier)
        -- The first kill of each Biome Boss in this server is news (B3).
        if p == killer and not ServerBiomeFirsts[mob.FloorId] and dm.PostNews then
         ServerBiomeFirsts[mob.FloorId] = true
         dm.PostNews({ Kind = "BIOME_FIRST", ActorUserId = p.UserId, ActorName = p.DisplayName, ItemName = mob.DisplayName, FloorId = mob.FloorId })
        end
       end

       local progress = ActivePlayerProgress[p]
       if not progress or progress.FloorId ~= mob.FloorId then
        progress = TowerProgress.CreateProgress(mob.FloorId)
        ActivePlayerProgress[p] = progress
       end
       progress.BossDefeated = true
       progress.BossSpawned = true
       progress.CurrentKills = progress.RequiredKills
       if FloorProgressRemote then
        FloorProgressRemote:FireClient(p, progress)
       end

       local stoneText = if bossStones > 0 then string.format(" · +%d Stone%s", bossStones, if bossStones == 1 then "" else "s") else ""
       local nextStep = if mob.FloorId < TowerRewards.FloorCount then string.format(" · Floor %d open", mob.FloorId + 1) else ""
       dm.SendToast(p, string.format("Floor %d cleared|+%d Gold · +%d Gems%s%s", mob.FloorId, bossGold, bossGems, stoneText, nextStep), "SUCCESS")
      end
     end
    end
    spawnFloorAscensionPortal(mob.FloorId, mob.Position)
    -- Players who earned this boss through their own threshold but fell short of 3% damage
    -- keep their earned summon: a fresh boss appears for them once this one is cleaned up.
    for p, progress in pairs(ActivePlayerProgress) do
     if progress.FloorId == mob.FloorId and progress.BossSpawned and not progress.BossDefeated then
      progress.BossNetId = nil
      task.delay(3.5, function()
       if ActivePlayerProgress[p] == progress and p.Parent == Players and not progress.BossDefeated then
        summonFloorBoss(p, progress)
       end
      end)
     end
    end
   end
  end,
})
if RunService:IsStudio() then
 CombatSimulation.DebugEncounters=Encounters
 CombatSimulation.DebugBossFights=BossFights -- tests/studio-boss-bench.luau reads fight summaries
 CombatSimulation.DebugBootstrap=bootstrapAll
 CombatSimulation.DebugKillTowerMob=function(mob,killer) assert(mob.TowerEnemy);Encounters:Death(mob,killer) end
end

-- Initialize Mobs & Loop
-- Legacy tower population disabled for the isolated-room migration.

local function bindCharacterCargoListeners(player: Player, char: Model)
	-- A respawned thief keeps the [Loot Thief] nameplate until the flag runs out.
	task.spawn(function()
		if char:WaitForChild("Head", 5) and player.Character == char then
			applyThiefTag(player)
		end
	end)
end

local function handlePlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(char)
		SquadMovement.Reset(player)
		bindCharacterCargoListeners(player, char)
	end)
	if player.Character then
		bindCharacterCargoListeners(player, player.Character)
	end
	player.CharacterRemoving:Connect(function()
		SquadMovement.Reset(player)
	end)
	task.delay(1.0, function()
		CombatSimulation.RebuildPlayerSquad(player)
		broadcastMetadata(player)
	end)
end

Players.PlayerAdded:Connect(handlePlayerAdded)
for _, p in ipairs(Players:GetPlayers()) do
	handlePlayerAdded(p)
end

Players.PlayerRemoving:Connect(function(player: Player)
	ActivePlayerProgress[player] = nil
	-- Leaving forfeits a running duel; the drop is settled before the leaver's cargo spills.
	local duel = DuelByPlayer[player]
	if duel then
		duel.Winner = if duel.Sides.A.Player == player then "B" else "A"
		finishDuel(duel)
	end
	for _, contest in pairs(Contests) do
		if contest.Status == "CONTESTED" and (contest.OwnerUserId == player.UserId or contest.ThiefUserId == player.UserId) then
			contest.Status = "EXPIRED"
			closeContestPrompt(contest)
		end
	end
	ThiefFlagUntil[player] = nil
	LastChallengeRequest[player] = nil
	CarryShieldUntil[player] = nil
	CarryCooldownUntil[player] = nil
	ProgressionActivity[player] = nil
	LastMetadataRequestByPlayer[player] = nil
	-- Pair cooldowns are keyed by both UserIds; drop the leaver's and any that already expired.
	do
		local now = os.clock()
		local uid = tostring(player.UserId)
		for key, untilAt in pairs(CarryPairUntil) do
			local a, b = string.match(key, "^(%d+):(%d+)$")
			if untilAt <= now or a == uid or b == uid then CarryPairUntil[key] = nil end
		end
		-- Hit ledgers for mobs that despawned without a confirmed death.
		for netId in pairs(ProgressionHits) do
			if not ActiveMobsByNetId[netId] then ProgressionHits[netId] = nil end
		end
	end
	local masterState = ActiveMasters[player]
	if masterState then
		for _, simHero in pairs(masterState.DeployedHeroes) do
			HeroNavigation.Clear(simHero)

			ProgressionAwards[simHero.NetId] = nil
			ActiveHeroesByNetId[simHero.NetId] = nil
		end
		ActiveMasters[player] = nil
	end
	SquadMovement.Reset(player)
	lastMasterPolicyClock[player] = nil
	MasterVelocityTracking[player] = nil
end)

local accumulator = 0.0
local function stepCombatHeartbeat(deltaTime: number)
	-- Movement/acquisition stays at 5 Hz; scheduled contacts resolve each heartbeat.
	Encounters:StepActions()
	HeroImpacts:Drain(os.clock(), canReleaseHeroImpact, resolveHeroImpact)
	accumulator += deltaTime
	if accumulator < TICK_INTERVAL then
		return
	end

	local dt = accumulator
	accumulator = 0.0
	local now = os.clock()
	debug.profilebegin("CombatSim.Encounters")
	Encounters:Tick(dt)
	BossFights:Sweep(workspace:GetServerTimeNow(), function(player: Player): number?
		local state = Tower.GetState(player)
		return state and state.FloorId or nil
	end)
	CombatTuning:Step() -- applies config changes held back while fights ran
	debug.profileend()

	for player in pairs(ActiveMasters) do
		local rootPos = getMasterRootPosition(player)
		if rootPos then
			local prev = MasterVelocityTracking[player]
			if prev and dt > 0.001 then
				local stepHoriz = getHorizontalDistance(rootPos, prev.LastPos)
				local instSpeed = stepHoriz / dt
				-- Ignore cross-room / recall teleports (> 120 studs/s) when estimating movement velocity
				if instSpeed <= 120.0 then
					prev.HorizontalSpeed = instSpeed
				else
					prev.HorizontalSpeed = 0.0
				end
				prev.LastPos = rootPos
				prev.LastClock = now
			else
				MasterVelocityTracking[player] = { LastPos = rootPos, LastClock = now, HorizontalSpeed = 0.0 }
			end
		else
			MasterVelocityTracking[player] = nil
		end
		lastMasterPolicyClock[player] = now
		updateMasterMovementPolicy(player, dt, now)
	end

	debug.profilebegin("CombatSim.Heroes")
	for _, simHero in pairs(ActiveHeroesByNetId) do
		stepHeroSimulation(simHero, dt, now)
		stepHeroAuras(simHero, now)
		-- Phase 6: the tower sanctuary is where standing heroes recover. Downed heroes only stand back up on a transition.
		if simHero.FloorId > 0 and simHero.State ~= "COMA" and simHero.CurrentHP > 0 and simHero.CurrentHP < simHero.MaxHP
			and not simHero.DuelId and Tower.GetSafety(simHero, simHero.Position).CanRecoverWipe == true
			and CombatResets.SanctuaryHealAllowed(simHero, now, BossFights ~= nil and BossFights.Fights[simHero.Owner] ~= nil) then
			simHero.CurrentHP = math.min(simHero.MaxHP, simHero.CurrentHP + simHero.MaxHP * TowerHardcore.SanctuaryHealPerSecond * dt)
			if BossFights then BossFights:Sanctuary(simHero.Owner, dt) end
		end
	end
	debug.profileend()
	stepDuels(now)
	stepContests(now)

	-- Sanctuary banking is scoped to the cargo's authoritative floor/generation.
	for player, masterState in pairs(ActiveMasters) do
		local rootPos = getMasterRootPosition(player)
		if rootPos then
			local location=Tower.GetState(player)
			local safety=Tower.GetSafety(location,rootPos)
			-- Phase 6 run lifecycle: a run starts on a tower floor and ends when the Master is back in the hub or on the plot.
			if not Tower.IsTransitioning(player) then
				if location.FloorId == RAID_ROOM then
					-- raids are not tower runs: no streak, no wipe loss
				elseif location.FloorId > 0 then
					TowerRuns.Ensure(player, location.FloorId)
				elseif TowerRuns.Get(player) then
					TowerRuns.Bank(player)
					TowerRuns.End(player, "RETURN")
				end
			end
			if safety.CanBankCargo and not Tower.IsTransitioning(player) and not DuelByPlayer[player] then
				TowerRuns.Bank(player) -- the sanctuary makes unbanked earnings safe from a wipe

				if safety.CanRecoverWipe and masterState.IsSquadWiped then
					local hasHealthyHero = false
					for _, h in pairs(masterState.DeployedHeroes) do
						if h.State ~= "COMA" and h.CurrentHP > 0 then
							hasHealthyHero = true
							break
						end
					end
					if hasHealthyHero then
						masterState.IsSquadWiped = false
						masterState.CanCollectLoot = true
						if player.Character then
							player.Character:SetAttribute("SquadWiped", false)
						end
						SquadWipeStateRemote:FireClient(player, false)
						local dm = getDataManager()
						dm.SendToast(player, "Squad ready|Looting is back on", "SUCCESS")
					end
				end
			end
		end
	end

	-- Carried loot does not despawn while held by a player.
	snapshotTick += 1
	if snapshotTick % SNAPSHOT_EVERY_TICKS == 0 then
		debug.profilebegin("CombatSim.Snapshot")
		broadcastReplicationSnapshot(now)
		debug.profileend()
	end
end
RunService.Heartbeat:Connect(function(deltaTime: number)
	debug.profilebegin("CombatSim.Heartbeat")
	stepCombatHeartbeat(deltaTime)
	debug.profileend()
end)

local function warpSquad(player: Player, targetPos: Vector3, isIsland: boolean)
	local towerState = Tower.GetState(player)
	if towerState and towerState.SquadAssignment ~= nil then
		return
	end
	SquadMovement.Reset(player)
	local masterState = ActiveMasters[player]
	if not masterState then return end
	masterState.FocusedTargetNetId = nil
	masterState.TargetEnemyUserId = nil
	for _, h in pairs(masterState.DeployedHeroes) do
		h.FloorId = 0
		h.RoomGeneration = 1
		h.EntityGeneration += 1
		h.Position = HeroNavigation.PlaceNear(targetPos, getFormationOffset(h.SlotIndex))
		h.TargetNetId = nil
		if h.CurrentHP > 0 and h.State ~= "COMA" then
			h.State = "FOLLOW_MASTER"
		else
			h.State = "COMA"
		end
		h.PacifiedUntil = os.clock() + 2
		h.ActionSequence = 0
		HeroNavigation.Clear(h)
		for _, other in pairs(ActiveHeroesByNetId) do
			if other.TargetNetId == h.NetId then
				other.TargetNetId = nil
				if other.CurrentHP > 0 and other.State ~= "COMA" then
					other.State = "FOLLOW_MASTER"
				end
			end
		end
	end
	restoreSquadOnPlot(player)
	resetPlayerTowerEncounter(player, if isIsland then "WARP_ISLAND" else "WARP_HUB")
end

local function isPlayerInDuel(player: Player): boolean
	return DuelByPlayer[player] ~= nil
end

local function isBossLocked(player: Player, floorId: number): boolean
	local boss = Encounters and Encounters:GetActiveBoss(floorId)
	if not boss then return false end
	if ((boss.DamageLedger and boss.DamageLedger[player.UserId]) or 0) <= 0 then return false end
	local m = ActiveMasters[player]
	return m ~= nil and not m.IsSquadWiped
end

local addRivalHeroes: (rival: Rival, roster: { { TemplateId: string, Level: number? } }) -> ()
-- A server-run rival Master (A7) standing at `position`, with a squad of fresh 1★ heroes. Its
-- heroes are live sim heroes (ActiveHeroesByNetId), so they replicate and render like any other;
-- they are removed when its duel ends (finishDuel) or by dismissRival.
local function newRival(name: string, position: Vector3, floorId: number, roomGeneration: number, roster: { { TemplateId: string, Level: number? } }, maxFloor: number?): Rival
	local rival: Rival = {
		IsRival = true, UserId = NextRivalUserId, DisplayName = name, Name = name, Parent = RivalHolder, Character = nil,
		Position = position, FloorId = floorId, RoomGeneration = roomGeneration, Heroes = {}, MaxFloorReached = maxFloor or floorId,
	}
	NextRivalUserId -= 1
	addRivalHeroes(rival, roster)
	return rival
end

-- Gives a rival its squad. A rival's heroes are only stepped inside a duel (stepDuelHero), so
-- arm it right before StartRivalDuel; a rival waiting for its lesson has none.
addRivalHeroes = function(rival: Rival, roster: { { TemplateId: string, Level: number? } })
	local dm = getDataManager()
	local floorId, roomGeneration, position = rival.FloorId, rival.RoomGeneration, rival.Position
	for _, spec in roster do
		local slot = #rival.Heroes + 1
		local uuid, heroData = dm.CreateHeroFromSeed(spec.TemplateId, 1.0)
		heroData.Level = spec.Level or 1
		local effATK, effHP, _, effInterval = StatFormulas.GetEffectiveCombatStats(heroData, false, false, nil, 1, 1)
		local seed = HeroCatalog.Seeds[heroData.TemplateId]
		local sim: SimHero = {
			NetId = allocateNetId(), FloorId = floorId, RoomGeneration = roomGeneration, EntityGeneration = 1,
			Owner = rival :: any,
			HeroUUID = uuid, TemplateId = heroData.TemplateId, DisplayName = heroData.DisplayName,
			Stars = heroData.Stars, Level = heroData.Level,
			State = "FOLLOW_MASTER", Position = position, Yaw = 0,
			CurrentHP = effHP, MaxHP = effHP, BaseMaxHP = effHP, EffectiveATK = effATK,
			AttackRange = heroData.AttackRange or 6, AttackInterval = effInterval, MoveSpeed = 20.0,
			Stamina = 0, SlotIndex = slot,
			AttackCooldown = 0.2, PacifiedUntil = 0, OverdriveUntil = 0,
			Archetype = (seed and seed.Archetype) or "Striker",
			AttackCount = 0, BarrierHP = 0, BarrierExpires = 0,
		}
		ActiveHeroesByNetId[sim.NetId] = sim
		table.insert(rival.Heroes, sim)
	end
	broadcastMetadata(nil)
end

local function dismissRival(rival: Rival)
	rival.Gone = true
	for _, h in rival.Heroes do
		if not h.DuelId then
			HeroNavigation.Clear(h)
			ActiveHeroesByNetId[h.NetId] = nil
		end
	end
	broadcastMetadata(nil)
end

-- A7 spike, Studio only: the player steals a rival Master's relic on their floor, and the rival
-- claims the bounty at once, starting a real bounty duel against its server-run squad.
-- `roster` defaults to one level 1 Shurn. Returns (ok, reason).
function CombatSimulation.DebugRivalDuel(player: Player, roster: { { TemplateId: string, Level: number? } }?): (boolean, string?)
	if not RunService:IsStudio() then return false, "Studio only" end
	local state = Tower.GetState(player)
	local root = getMasterRootPosition(player)
	local relics = _G.RelicService
	if state.FloorId < 1 or state.FloorId > 50 or not root or not relics then return false, "Stand on a tower floor first" end
	local rival = newRival("Rival Master", root + Vector3.new(6, 0, 6), state.FloorId, state.RoomGeneration,
		roster or { { TemplateId = "hero_shurn", Level = 1 } })
	local relic = relics.SpawnRelic("MANA_GEODE", root, rival.UserId)
	relic.LockedUserId, relic.LockExpiresAt, relic.LockKind = nil, 0, nil -- skip the spawn seal for the test
	if relic.Prompt then relic.Prompt.Enabled = true end
	if not relics.TryPickupRelic(player, relic) then
		dismissRival(rival)
		return false, "Could not pick up the rival's relic"
	end
	local ok, reason = startDuel(rival :: any, Contests[player.UserId])
	if not ok then dismissRival(rival) end
	return ok, reason
end

-- Every open public bounty, for the Wanted list (NewsService, B1): not training or carry contests.
-- EndsAt is server time (GetServerTimeNow).
CombatSimulation.PublicBounties = function(): { any }
	local now, serverNow = os.clock(), Workspace:GetServerTimeNow()
	local relics = _G.RelicService
	local list = {}
	for _, contest in pairs(Contests) do
		if contest.Status == "CONTESTED" and not contest.Training and contest.Kind ~= "CARRY" and contest.ExpiresAt > now then
			local thief = Players:GetPlayerByUserId(contest.ThiefUserId)
			if thief then
				local satchel = if relics and relics.GetSatchel then relics.GetSatchel(thief) else {}
				local pool = if #satchel > 0 then satchel else collectStolenDrops(contest)
				if #pool > 0 then
					local itemName: string
					if #pool > 1 then
						local totalGems = RelicSatchel.Value(pool)
						itemName = string.format("%d relics · %s Gems", #pool, RelicSatchel.FormatGems(totalGems))
					else
						local spec = RelicConfig[pool[1].TierId]
						itemName = if spec then spec.DisplayName else "relic"
					end
					table.insert(list, {
						ThiefUserId = thief.UserId,
						ThiefName = thief.DisplayName,
						ItemName = itemName,
						FloorId = Tower.GetState(thief).FloorId,
						EndsAt = serverNow + (contest.ExpiresAt - now),
					})
				end
			end
		end
	end
	table.sort(list, function(a, b) return a.EndsAt < b.EndsAt end)
	return list
end

-- The Rival Master lesson (RivalLesson.server.luau) drives rivals through these.
CombatSimulation.CreateRival = newRival
CombatSimulation.ArmRival = function(rival: any, roster: { { TemplateId: string, Level: number? } })
	if isRival(rival) then addRivalHeroes(rival, roster) end
end
CombatSimulation.DismissRival = dismissRival
CombatSimulation.StartRivalDuel = function(rival: any, contest: LootDuel.Contest?): (boolean, string?)
	if not isRival(rival) then return false, "Not a rival" end
	return startDuel(rival, contest)
end

CombatSimulation.Contests = Contests
CombatSimulation.StartDuel = startDuel
CombatSimulation.WarpSquad = warpSquad
CombatSimulation.IsInDuel = isPlayerInDuel
CombatSimulation.IsBossLocked = isBossLocked
CombatSimulation.RestoreSquadOnPlot = restoreSquadOnPlot
-- Timed tower events reset every camp on the floors they touch (TowerEventService). Server only.
CombatSimulation.ResetTowerCamps = function(floors: { number }): number
	if not Encounters then return 0 end
	local now = os.clock()
	local removed = 0
	for _, floorId in floors do removed += Encounters:ResetCamps(floorId, now) end
	return removed
end
CombatSimulation.ResetPlayerTowerEncounter = resetPlayerTowerEncounter

-- Raid bosses (RaidService, docs/raid-boss-plan.md). Server only.
-- The deployed squad's sustained DPS (ATK / attack interval of every standing hero): the HP budget input.
CombatSimulation.SquadDPS = function(player: Player): number
	local m = ActiveMasters[player]
	if not m then return 0 end
	local dps = 0
	for _, h in pairs(m.DeployedHeroes) do
		if h.State ~= "COMA" and h.CurrentHP > 0 and (h.AttackInterval or 0) > 0 then
			dps += (h.EffectiveATK or 0) / h.AttackInterval
		end
	end
	return dps
end
-- Heroes able to fight right now (not in a coma); with `at` (a FloorId + RoomGeneration location), only those there.
CombatSimulation.StandingHeroes = function(player: Player, at: any?): number
	local m = ActiveMasters[player]
	local n = 0
	if m then for _, h in pairs(m.DeployedHeroes) do if LootDuel.CanFightAt(h, at) then n += 1 end end end
	return n
end
-- Spawn a raid mob (boss or add) from a FirstBiomeCombat entry. `fields` overrides the defaults.
CombatSimulation.SpawnRaidMob = function(room: any, enemyId: string, position: Vector3, fields: { [string]: any }): any
	local netId = allocateNetId()
	local now = workspace:GetServerTimeNow()
	local mob: any = {
		NetId = netId, EntityGeneration = 1, FloorId = room.FloorId, RoomGeneration = room.RoomGeneration,
		EnemyId = enemyId, SpecId = enemyId, DisplayName = enemyId, TowerEnemy = true, Role = "REGULAR",
		MobType = "RING2_ELITE", RingIndex = 3, Slot = 90000 + netId, LifeGeneration = 1,
		CurrentHP = 1, MaxHP = 1, ATK = 1, GoldReward = 0, IsAlive = true, State = "IDLE", Yaw = 0, Phase = 1,
		DamageLedger = {}, Cooldowns = {}, ActionCounter = 0, ActionSequence = 0, RespawnAt = math.huge, BornAt = now,
		HomePosition = position, Position = position, LocalPosition = position - room.Origin, LeashRadius = 400,
		Summoned = true, NoKillCredit = true,
	}
	for k, v in fields do mob[k] = v end
	ActiveMobsByNetId[netId] = mob
	if Encounters then
		Encounters.API.Send(mob, { Kind = "BOSS_SPAWN", Actor = AttackTimeline.Identity(mob), EnemyId = enemyId, StartServerTime = now })
	end
	bootstrapAll()
	return mob
end
-- Remove every raid mob on a floor (the fight ended or the room is being reset).
CombatSimulation.ClearRaidMobs = function(floorId: number)
	local changed = false
	for netId, m in pairs(ActiveMobsByNetId) do
		local mob: any = m
		if mob.FloorId == floorId and (mob.RaidBoss or mob.RaidAdd) then
			if Encounters then Encounters:Cancel(mob, "DESPAWNED") end
			mob.IsAlive = false
			mob.State = "DEAD"
			HeroNavigation.Clear(mob)
			ActiveMobsByNetId[netId] = nil
			ProgressionHits[netId] = nil
			changed = true
		end
	end
	if changed then bootstrapAll() end
end
CombatSimulation.KillRaidMob = function(mob: any)
	if Encounters and mob.IsAlive then Encounters:Death(mob, nil) end
end
_G.CombatSimulation = CombatSimulation
