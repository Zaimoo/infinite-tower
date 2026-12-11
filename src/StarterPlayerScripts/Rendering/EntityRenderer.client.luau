--!strict
debug.setmemorycategory("EntityRenderer")
-- StarterPlayerScripts/Rendering/EntityRenderer.client.luau
-- Unpacks 5 Hz Binary Buffer Snapshots & Interpolates Hero/Mob/Boss Visuals at 60 FPS (RenderStepped)

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local GildedGrimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local BillboardBudgetRules = require(Shared:WaitForChild("Util"):WaitForChild("BillboardBudgetRules"))
local BillboardThemes = require(Shared.Config:WaitForChild("BillboardThemes"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))
local HudStore = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Hud"):WaitForChild("Store"))

local CombatRemotes = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CombatRemotes")
local ReplicationTickRemote = CombatRemotes:WaitForChild("ReplicationTick") :: UnreliableRemoteEvent
local BossTelegraphRemote = CombatRemotes:WaitForChild("BossTelegraph") :: RemoteEvent
local CombatVFXRemote = CombatRemotes:WaitForChild("CombatVFX") :: UnreliableRemoteEvent
local EntityMetadataRemote = CombatRemotes:WaitForChild("EntityMetadataSync") :: RemoteEvent

local Protocol=require(Shared.Util.TowerProtocol)
local FirstBiome=require(Shared.Config.FirstBiomeCombat)
local ActionState=require(Shared.Util.EnemyActionState)
local EnemyAnimation=require(ReplicatedStorage.Assets.EnemyAnimationController)
local EnemyRigFactory=require(ReplicatedStorage.Assets.EnemyRigFactory)
local Actions=ActionState.New()
local PendingActions={}
local DyingNodes={}
local ActionMetrics={Started=0,Canceled=0,Deaths=0,Rejected=0,Seeks=0}
local TowerRemotes=ReplicatedStorage.Remotes:WaitForChild("TowerRemotes")
local View: any=nil
local LastBootstrap=0
local Assembly: any=nil
local Bootstrapped=false
local Buffered={}
local EntitySequences: {[number]:number}={}
local Generations: {[number]:number}={}
-- When each actor's snapshot first showed an action this client has not received (see consume).
local UnexpectedSince: {[string]:number}={}
local UNEXPECTED_ACTION_GRACE=0.5
local VisualFolder = Workspace:WaitForChild("ClientVisualEntities")
local RenderGroundParams = RaycastParams.new()
RenderGroundParams.FilterType = Enum.RaycastFilterType.Exclude
RenderGroundParams.IgnoreWater = true

local CombatFeedback=require(ReplicatedStorage.Assets.CombatFeedback).new(VisualFolder)
local CombatVfx = ReplicatedStorage.Assets:WaitForChild("CombatVfx")
local SkillVfx = require(CombatVfx:WaitForChild("SkillVfx"))
-- Own folder: clearView empties VisualFolder, and pooled VFX must survive that.
local CombatVfxPool = require(CombatVfx:WaitForChild("VfxPool")).new(Workspace)
-- The skill cutscene's wind-up gets a pool of its own, so a busy fight's effects (the shared pool
-- refuses new effects past VfxPool.MAX_EFFECTS) can never crowd it out.
local WindupVfxPool = require(CombatVfx:WaitForChild("VfxPool")).new(Workspace)
local ArtPackVisuals = require(ReplicatedStorage:WaitForChild("Assets"):WaitForChild("ArtPackVisuals"))
local HeroRig = ReplicatedStorage.Assets:WaitForChild("HeroRig")
local HeroRigSpec = require(HeroRig:WaitForChild("HeroRigSpec"))
local HeroAnimator = require(HeroRig:WaitForChild("HeroAnimator"))
local HeroLoadout = require(HeroRig:WaitForChild("HeroLoadout"))
local HeroSockets = require(HeroRig:WaitForChild("HeroSockets"))
local HeroClips = require(HeroRig:WaitForChild("HeroClips"))
local ArchetypeCombatSkills = require(Shared.Config:WaitForChild("ArchetypeCombatSkills"))
local SkillCutscene = require(script.Parent:WaitForChild("SkillCutscene"))
local OutskirtsSquadBridge = require(script.Parent:WaitForChild("OutskirtsSquadBridge"))
local SquadHop = require(Shared.Util:WaitForChild("SquadHop"))

-- When the local Master jumps, their following heroes hop with them. It is drawn here only: the server keeps every
-- hero's feet on the ground, so a hop can never leave one floating.
local squadHopStart: number? = nil
local function watchJumps(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	humanoid.StateChanged:Connect(function(_, new)
		local now = os.clock()
		if new == Enum.HumanoidStateType.Jumping and SquadHop.CanStart(squadHopStart, now) then
			squadHopStart = now
		end
	end)
end
if LocalPlayer then
	LocalPlayer.CharacterAdded:Connect(watchJumps)
	if LocalPlayer.Character then
		task.spawn(watchJumps, LocalPlayer.Character)
	end
end

local AudioFolder = script.Parent.Parent:WaitForChild("Audio")
local AudioManager = require(AudioFolder:WaitForChild("AudioManager"))
local MusicController = require(AudioFolder:WaitForChild("MusicController"))

local function playCombatSfx(soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?)
	if delaySeconds and delaySeconds > 0.01 then
		AudioManager.PlayDelayed3D(delaySeconds, soundKey, pos, pitch, volumeScale)
	else
		AudioManager.Play3D(soundKey, pos, pitch, volumeScale)
	end
end

EnemyAnimation.SetSfxCallback(function(soundKey: string, pos: Vector3, pitch: number?, volumeScale: number?)
	AudioManager.Play3D(soundKey, pos, pitch, volumeScale)
end)

-- Attack tier codes in the HERO_CUE (TowerProtocol.EncodeHeroCue) -> HeroClips action states.
local ATTACK_TIER_STATES = { [1] = "AttackBasic", [2] = "AttackSpecial", [3] = "AttackSkill" }

-- The hero's and its Skill's names for the first-skill cutscene's caption.
local function cutsceneNames(meta: any): (string, string)
	local seed = HeroCatalog.Seeds[meta.TemplateId]
	local profile = ArchetypeCombatSkills.GetSkillProfile(meta.TemplateId, seed and (seed :: any).Archetype)
	return meta.Name or (seed and (seed :: any).Name) or "Hero", profile.Skill.Name
end

-- Hero walk/idle switching (studs of interpolation gap, seconds of grace).
local MOVE_START_GAP = 0.3
local MOVE_KEEP_GAP = 0.05
local MOVE_GRACE = 0.35
local TELEPORT_SNAP_DISTANCE = 85.0

-- Distance LOD: past LOD_FULL_RATE_DISTANCE a node's pose and animation update at LOD_STEP_SECONDS
-- instead of every frame (interpolation math still runs every frame, so nothing drifts), and its
-- Highlight turns off past HIGHLIGHT_DISTANCE (Highlights are costly and capped per client).
local LOD_FULL_RATE_DISTANCE = 140
local LOD_STEP_SECONDS = 1 / 15
local HIGHLIGHT_DISTANCE = 180

local function clampInterpolatedGroundY(pos: Vector3, fromPos: Vector3, goalPos: Vector3, model: Model): Vector3
	if math.abs(goalPos.Y - fromPos.Y) < 0.35 then
		return pos
	end
	local flatSpan = Vector3.new(goalPos.X - fromPos.X, 0, goalPos.Z - fromPos.Z).Magnitude
	if flatSpan < 0.25 or flatSpan > TELEPORT_SNAP_DISTANCE then
		return pos
	end
	local filter = { VisualFolder, model }
	if LocalPlayer and LocalPlayer.Character then
		table.insert(filter, LocalPlayer.Character)
	end
	RenderGroundParams.FilterDescendantsInstances = filter
	local hit = Workspace:Raycast(pos + Vector3.new(0, 3.2, 0), Vector3.new(0, -6.4, 0), RenderGroundParams)
	if hit and hit.Instance and hit.Instance.CanCollide and hit.Normal.Y >= 0.65 then
		local minY = math.min(fromPos.Y, goalPos.Y) - 0.6
		local maxY = math.max(fromPos.Y, goalPos.Y) + 1.6
		if hit.Position.Y >= minY and hit.Position.Y <= maxY and math.abs(hit.Position.Y - pos.Y) <= 2.2 then
			return Vector3.new(pos.X, math.max(pos.Y, hit.Position.Y), pos.Z)
		end
	end
	return pos
end

-- The hero rig inside a rendered entity when it was built by HeroRegistry (Phase 3 rigs).
local function heroRig(model: Model): Model?
	local art = model:FindFirstChild("ArtPackVisual")
	if art and art:IsA("Model") and art:GetAttribute("HeroRigVersion") ~= nil then
		return art
	end
	return nil
end

-- Hides the nocked arrow on an equipped bow (WeaponModelBuilder's HunterArrow) while a shot is
-- in the air: from an attack's Release marker until its Nock marker or the end of the action.
local function setBowArrowHidden(rig: Model, hidden: boolean)
	local weapon = rig:FindFirstChild(HeroSockets.EQUIPPED_NAME)
	local arrow = weapon and weapon:FindFirstChild("HunterArrow", true)
	if not arrow then
		return
	end
	for _, part in arrow:GetDescendants() do
		if part:IsA("BasePart") then
			part.LocalTransparencyModifier = if hidden then 1 else 0
		end
	end
end

local haloShardToken: { [BasePart]: number } = setmetatable({}, { __mode = "k" }) :: any

-- Animates Seraphine's halo shards dissolving off her head when launched (Basic / Special)
-- and smoothly reforming back into place once the action finishes or is interrupted.
local function animateHaloShards(rig: Model, shardNames: { string }, hidden: boolean)
	local target = if hidden then 1 else 0
	local duration = if hidden then 0.09 else 0.18
	for _, shardName in shardNames do
		local shard = rig:FindFirstChild(shardName, true)
		if not (shard and shard:IsA("BasePart")) then
			continue
		end
		local token = (haloShardToken[shard] or 0) + 1
		haloShardToken[shard] = token
		shard:SetAttribute("HaloHidden", hidden)
		local startAlpha = shard.LocalTransparencyModifier
		if math.abs(startAlpha - target) < 1e-3 then
			shard.LocalTransparencyModifier = target
			continue
		end
		task.spawn(function()
			local started = os.clock()
			while haloShardToken[shard] == token and shard.Parent do
				local a = math.clamp((os.clock() - started) / duration, 0, 1)
				local eased = if hidden then a * a else 1 - (1 - a) * (1 - a)
				shard.LocalTransparencyModifier = startAlpha + (target - startAlpha) * eased
				if a >= 1 then
					break
				end
				RunService.RenderStepped:Wait()
			end
			if haloShardToken[shard] == token then
				shard.LocalTransparencyModifier = target
			end
		end)
	end
end

-- Where a shot leaves the hero: the equipped bow's Nock attachment, else the rig's chest.
local function shotOrigin(rig: Model): Vector3
	local weapon = rig:FindFirstChild(HeroSockets.EQUIPPED_NAME)
	local nock = weapon and weapon:FindFirstChild("Nock", true)
	if nock and nock:IsA("Attachment") then
		return nock.WorldPosition
	end
	return rig:GetPivot().Position + Vector3.new(0, 1.5, 0)
end

-- Heroes without a HeroRegistry rig (template missing, placeholder body) carry no weapon.
local function equipHero(model: Model, meta: any)
	local rig = heroRig(model)
	if not rig then return end
	local artifactId = meta and meta.EquippedArtifactId
	if artifactId == "" then artifactId = nil end
	local ok, err = pcall(function()
		if artifactId or (meta and meta.EquippedArtifactType and meta.EquippedArtifactType ~= "") then
			HeroLoadout.Equip(model, rig, artifactId, meta.EquippedArtifactType, meta.EquippedArtifactRarity, meta.EquippedArtifactStar)
		else
			HeroLoadout.Unequip(model, rig)
		end
	end)
	if not ok then
		warn(`EntityRenderer: equipHero failed for entity {model.Name}: {err}`)
	end
end

type VisualNode = {
	NetId: number,
	IsHero: boolean,
	Model: Model,
	RootPart: BasePart,
	GoalPos: Vector3,
	GoalYaw: number,
	CurrentPos: Vector3,
	CurrentYaw: number,
	HPBarFill: Frame?,
	StamBarFill: Frame?,
	TitleLabel: TextLabel?,
	StarsLabel: TextLabel?,
	StateLabel: TextLabel?,
	Highlight: Highlight?,
	LastSeenClock: number,
	HpPermille: number,
	Stamina: number,
	StateEnum: number,
	Flags: number,
}

local MetadataByNetId: { [number]: any } = {}
local VisualNodesByNetId: { [number]: VisualNode } = {}
-- Step 5 telegraph lock: a tracking boss telegraph follows its target as drawn here.
EnemyAnimation.SetTargetResolver(function(netId: number): Vector3?
	local node = VisualNodesByNetId[netId]
	return if node and node.RootPart.Parent then node.RootPart.Position else nil
end)
local LastMetadataRequestClock = -math.huge
local METADATA_REQUEST_INTERVAL = 1.0

local function requestEntityMetadata()
	local now = os.clock()
	if now - LastMetadataRequestClock < METADATA_REQUEST_INTERVAL then
		return
	end
	LastMetadataRequestClock = now
	EntityMetadataRemote:FireServer()
end

-- Expose shared client state for HUD & Input controllers
_G.ClientCombatState = {
	EnemyActions=Actions,ActionMetrics=ActionMetrics,
	VisualNodes = VisualNodesByNetId,
	Metadata = MetadataByNetId,
	FocusedNetId = nil :: number?,
}

-- Legacy getGroundY removed in Phase 0; elevations derive from room context and Vector3 positions

-- Starts a hero attack's VFX at its Release marker (CombatVfx/SkillVfx). Declared after
-- VisualNodesByNetId so the target lookup sees that local. The projectile follows
-- the target's rendered body while it exists and falls back to the server's aim point.
-- Where the server reported hits and heals in the last moment, so area effects (chains, crystal
-- spikes, mends) land on the enemies and allies the server actually picked.
local RECENT_HIT_LIMIT = 64
local RecentHits: { { Kind: string, Position: Vector3, At: number } } = {}

local function recordHit(kind: string, position: any)
	if typeof(position) ~= "Vector3" then
		return
	end
	table.insert(RecentHits, { Kind = kind, Position = position, At = Workspace:GetServerTimeNow() })
	if #RecentHits > RECENT_HIT_LIMIT then
		table.remove(RecentHits, 1)
	end
end

-- Twin Reflection's second target per attacker NetId (the server's TWIN_MARK, sent with the cue).
local TwinMarks: { [number]: { NetId: number, Position: Vector3, At: number } } = {}
local TWIN_MARK_SECONDS = 3

local function recentHits(kind: string, center: Vector3, radius: number, since: number): { Vector3 }
	local found: { Vector3 } = {}
	for _, hit in RecentHits do
		if hit.Kind == kind and hit.At >= since and (hit.Position - center).Magnitude <= radius then
			table.insert(found, hit.Position)
		end
	end
	return found
end

-- Named cast points a recipe's Origin can ask for (SkillVfxCatalog), live while the clip moves.
local function castPoint(rig: Model, name: string): Vector3?
	if name == "LEFT_HAND" then
		local hand = rig:FindFirstChild("LeftHand")
		local grip = hand and hand:FindFirstChild("LeftGripAttachment")
		if grip and grip:IsA("Attachment") then
			return grip.WorldPosition
		end
	elseif name == "NOCK" then
		local weapon = rig:FindFirstChild(HeroSockets.EQUIPPED_NAME)
		local nock = weapon and weapon:FindFirstChild("Nock", true)
		if nock and nock:IsA("Attachment") then
			return nock.WorldPosition
		end
	elseif name == "HALO" then
		-- The costume's top halo shard (Seraphine), else a point above the head.
		local shard = rig:FindFirstChild("HaloShardTop", true)
		if shard and shard:IsA("BasePart") then
			return shard.Position
		end
		local head = rig:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			return head.Position + Vector3.new(0, 1.6, 0)
		end
	elseif name == "HALO_TOP" or name == "HALO_L" or name == "HALO_R" then
		local partName = if name == "HALO_L" then "HaloShardL" elseif name == "HALO_R" then "HaloShardR" else "HaloShardTop"
		local shard = rig:FindFirstChild(partName, true)
		if shard and shard:IsA("BasePart") then
			return shard.Position
		end
	elseif name == "STAFF_TIP" then
		-- WeaponVfx puts VfxTip on every equipped weapon's head; prefabs may carry their own Tip.
		local weapon = rig:FindFirstChild(HeroSockets.EQUIPPED_NAME)
		local tip = weapon and (weapon:FindFirstChild("VfxTip", true) or weapon:FindFirstChild("Tip", true))
		if tip and tip:IsA("Attachment") then
			return tip.WorldPosition
		end
	end
	return nil
end

local function attackArgs(rig: Model, animator: any, meta: any, cue: any): any
	if cue and cue.IsOutskirtsCosmetic then
		return {
			HeroId = meta and meta.TemplateId,
			WeaponType = animator.WeaponType,
			Cue = cue,
			Origin = shotOrigin(rig),
			OriginOf = function(name: string): Vector3?
				if not rig.Parent then
					return nil
				end
				return castPoint(rig, name)
			end,
			Target = cue.OutskirtsTargetFn,
			Self = cue.OutskirtsSelfFn,
			Allies = cue.OutskirtsAlliesFn,
			RecentHits = nil,
			Rig = rig,
			Enemies = cue.OutskirtsEnemiesFn,
			Blink = function(position: Vector3, yaw: number, from: number, to: number)
				local node = VisualNodesByNetId[cue.NetId] :: any
				if node then
					local blinks = node.Blinks or {}
					table.insert(blinks, { Position = position, Yaw = yaw, From = from, To = to })
					node.Blinks = blinks
				end
			end,
			Twin = nil,
			Now = Workspace:GetServerTimeNow(),
			Shake = nil,
			Sfx = function(soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?)
				playCombatSfx(soundKey, pos, delaySeconds, pitch, (volumeScale or 1) * 0.75)
			end,
		}
	end
	local targetNetId = cue.TargetNetId
	local ownerUserId = meta and meta.OwnerUserId
	return {
		HeroId = meta and meta.TemplateId,
		WeaponType = animator.WeaponType,
		Cue = cue,
		Origin = shotOrigin(rig),
		OriginOf = function(name: string): Vector3?
			if not rig.Parent then
				return nil
			end
			return castPoint(rig, name)
		end,
		Target = function(): Vector3
			local target = targetNetId and VisualNodesByNetId[targetNetId]
			if target and target.RootPart.Parent then
				return target.RootPart.Position
			end
			return cue.Aim
		end,
		Self = function(): Vector3
			local node = VisualNodesByNetId[cue.NetId]
			return if node then node.CurrentPos else rig:GetPivot().Position
		end,
		Allies = function(): { Vector3 }
			local positions: { Vector3 } = {}
			for netId, node in VisualNodesByNetId do
				local entry = MetadataByNetId[netId]
				if node.IsHero and node.StateEnum ~= 4 and entry and entry.OwnerUserId == ownerUserId then
					table.insert(positions, node.CurrentPos)
				end
			end
			return positions
		end,
		RecentHits = recentHits,
		Rig = rig,
		Enemies = function(center: Vector3, radius: number): { Vector3 }
			local out: { Vector3 } = {}
			for _, node in VisualNodesByNetId do
				if not node.IsHero and node.RootPart.Parent then
					local p = node.RootPart.Position
					if Vector3.new(p.X - center.X, 0, p.Z - center.Z).Magnitude <= radius then
						table.insert(out, p)
					end
				end
			end
			return out
		end,
		Blink = function(position: Vector3, yaw: number, from: number, to: number)
			local node = VisualNodesByNetId[cue.NetId] :: any
			if node then
				-- A queue, so one skill can chain blinks (Han's Abyssal Wake flashes round the circle).
				local blinks = node.Blinks or {}
				table.insert(blinks, { Position = position, Yaw = yaw, From = from, To = to })
				node.Blinks = blinks
			end
		end,
		Twin = function(): Vector3?
			local mark = TwinMarks[cue.NetId]
			if not mark or os.clock() - mark.At > TWIN_MARK_SECONDS then
				return nil
			end
			local node = VisualNodesByNetId[mark.NetId]
			if node and node.RootPart.Parent then
				return node.RootPart.Position
			end
			return mark.Position + Vector3.new(0, 2, 0)
		end,
		Now = Workspace:GetServerTimeNow(),
		Shake = if meta and meta.OwnerUserId == LocalPlayer.UserId then function(magnitude: number)
			-- In a skill cutscene the cutscene camera shakes instead (it would overwrite this one).
			if not SkillCutscene.Shake(magnitude) then
				CombatFeedback:ScreenShake(magnitude)
			end
		end else nil,
		Sfx = playCombatSfx,
	}
end

local function playAttackVfx(rig: Model, animator: any, meta: any, cue: any)
	local args = attackArgs(rig, animator, meta, cue)
	local played = SkillVfx.Play(CombatVfxPool, args)
	if not played and args.Origin then
		local weapon = string.upper(tostring(animator.WeaponType or ""))
		local fallbackKey = if weapon == "BOW" then "MarksmanBasic"
			elseif weapon == "DAGGERS" or weapon == "DAGGER" or weapon == "DUAL_DAGGER" then "StrikerBasic"
			elseif weapon == "TOME" then "HealerBasic"
			elseif weapon == "STAFF" or weapon == "ORB" then "ScholarBasic"
			elseif weapon == "AXE" or weapon == "HAMMER" then "BerserkerBasic"
			else "VanguardBasic"
		AudioManager.Play3D(fallbackKey, args.Origin, nil, 0.72 * 0.8) -- weapon attacks sit 20% lower (SkillVfx)
	end
	if _G.GildedAnvilCombatFx and _G.GildedAnvilCombatFx.OnRelease then
		_G.GildedAnvilCombatFx.OnRelease(rig, meta, args)
	end
end

-- Wind-up effects at an attack clip's Charge marker (cosmetic; the server ignores it).
local function playChargeVfx(rig: Model, animator: any, meta: any, cue: any)
	local args = attackArgs(rig, animator, meta, cue)
	SkillVfx.PlayCharge(CombatVfxPool, args)
end

-- A Skill's cue (GDD §4.4): every Skill opens with the hero's wind-up (HeroClips.Windup) and its
-- charge effects for HeroClips.WINDUP_SECONDS, then plays its own clip; the server added the
-- wind-up to the cue's cast and release, so the strike still lines up. The Skill's clip and its
-- effects get the cue shifted past the wind-up (their own timeline, as SkillVfx expects it).
local function playSkillCue(node: any, animator: any, cue: any, elapsed: number)
	if elapsed >= cue.CastSeconds then
		return
	end
	local meta = MetadataByNetId[cue.NetId]
	local windup = math.min(HeroClips.WINDUP_SECONDS, math.max(0, cue.CastSeconds - 0.1))
	local clipCue = table.clone(cue)
	clipCue.StartServerTime = cue.StartServerTime + windup
	clipCue.CastSeconds = cue.CastSeconds - windup
	clipCue.ReleaseSeconds = math.max(0, cue.ReleaseSeconds - windup)
	node.PendingSkillCue = nil
	if elapsed < windup then
		animator:PlayAction(HeroClips.WINDUP_STATE, windup, elapsed)
		node.PendingSkillCue = clipCue
		-- The charge runs from the cue until the Skill strikes, then bursts out on the strike.
		local rig = animator.Rig
		local height = 5
		local okSize, size = pcall(function() return rig:GetExtentsSize() end)
		if okSize then height = size.Y end
		local function chest(): Vector3
			local torso = rig:FindFirstChild("UpperTorso")
			return if torso and torso:IsA("BasePart") then torso.Position else node.RootPart.Position
		end
		local feetPos = if cue.OutskirtsSelfFn then cue.OutskirtsSelfFn() else node.CurrentPos
		local own = meta ~= nil and meta.OwnerUserId == LocalPlayer.UserId
		local shake = if own and not cue.IsOutskirtsCosmetic then function(magnitude: number)
			if not SkillCutscene.Shake(magnitude) then
				CombatFeedback:ScreenShake(magnitude)
			end
		end else nil
		local sfxFn = if cue.IsOutskirtsCosmetic then function(soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?)
			playCombatSfx(soundKey, pos, delaySeconds, pitch, (volumeScale or 1) * 0.75)
		end else playCombatSfx
		local strikeAt = clipCue.StartServerTime + clipCue.ReleaseSeconds
		local ok, err = pcall(function()
			if SkillVfx.PlayWindup(WindupVfxPool, {
				HeroId = meta and meta.TemplateId,
				WeaponType = animator.WeaponType,
				Feet = feetPos,
				Chest = chest,
				Tip = function(): Vector3?
					return castPoint(rig, "STAFF_TIP")
				end,
				Height = height,
				StartAt = cue.StartServerTime,
				EndAt = strikeAt,
				Lite = not own,
				Sfx = sfxFn,
				Shake = shake,
			}) then
				SkillVfx.PlayWindupRelease(WindupVfxPool, {
					HeroId = meta and meta.TemplateId,
					WeaponType = animator.WeaponType,
					Feet = feetPos,
					Chest = chest,
					Height = height,
					At = strikeAt,
					Sfx = sfxFn,
					Shake = shake,
				}, Workspace:GetServerTimeNow())
			end
		end)
		if not ok then
			warn(`CombatVfx: wind-up effect failed: {err}`)
		end
	else
		animator:PlayAction("AttackSkill", clipCue.CastSeconds, elapsed - windup, clipCue)
	end
end

-- A small dust ring where a stuck hero reappears beside its Master (HERO_UNSTICK).
local function playUnstickPuff(feet: Vector3)
	local ring = Instance.new("Part")
	ring.Name = "UnstickPuff"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.2, 1.5, 1.5)
	ring.CFrame = CFrame.new(feet.X, feet.Y + 0.15, feet.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = Color3.fromRGB(225, 215, 195)
	ring.Material = Enum.Material.SmoothPlastic
	ring.Transparency = 0.35
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.CastShadow = false
	ring.Parent = VisualFolder
	TweenService:Create(ring, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.2, 7, 7), Transparency = 1 }):Play()
	Debris:AddItem(ring, 0.45)
end

local function playComaVFX(node: any)
	if not node or not node.RootPart or not node.Model or not node.Model.Parent then return end
	if node.ComaBillboard and node.ComaBillboard.Parent then return end
	local now = os.clock()
	if (node.LastComaVfxTime or 0) + 1.0 > now then return end
	node.LastComaVfxTime = now

	local root = node.RootPart
	local pos = root.Position

	-- 1. Ground shockwave ring: expanding crimson circle that dissipates rapidly
	local ring = Instance.new("Part")
	ring.Name = "ComaShockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.2, 2.5, 2.5)
	ring.CFrame = CFrame.new(pos.X, pos.Y - 1.2, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = Color3.fromRGB(245, 45, 55)
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.25
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.CastShadow = false
	ring.Parent = VisualFolder

	TweenService:Create(
		ring,
		TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.2, 22, 22), Transparency = 1.0 }
	):Play()
	Debris:AddItem(ring, 0.50)
	task.delay(0.55, function()
		if ring.Parent then ring:Destroy() end
	end)

	-- 2. One-shot ember burst (does not loop; emitted once and cleaned up)
	local att = Instance.new("Attachment")
	att.Name = "ComaAttachment"
	att.Position = Vector3.new(0, 2.5, 0)
	att.Parent = root

	local pe = Instance.new("ParticleEmitter")
	pe.Name = "ComaParticles"
	pe.Texture = "rbxassetid://241685484" -- red embers
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.8),
		NumberSequenceKeypoint.new(0.5, 1.2),
		NumberSequenceKeypoint.new(1, 0),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 60, 70), Color3.fromRGB(180, 20, 30))
	pe.Rate = 0
	pe.Lifetime = NumberRange.new(0.5, 0.9)
	pe.Speed = NumberRange.new(4, 10)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.VelocitySpread = 180
	pe.Acceleration = Vector3.new(0, 2, 0)
	pe.Drag = 3
	pe.LightEmission = 0.8
	pe.LightInfluence = 0
	pe.Orientation = Enum.ParticleOrientation.FacingCamera
	pe.Enabled = false
	pe.Parent = att

	pe:Emit(14)
	Debris:AddItem(att, 1.0)
	task.delay(1.05, function()
		if att.Parent then att:Destroy() end
	end)

	-- 3. Stylized "COMA" announcement pop-up (plays entrance animation and STAYS while in Coma)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ComaAnnouncement"
	billboard.Adornee = root
	billboard.Size = UDim2.fromOffset(260, 80)
	billboard.StudsOffset = Vector3.new(0, 4.0, 0)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = 200
	billboard.ResetOnSpawn = false
	billboard.Parent = root
	node.ComaBillboard = billboard

	local label = Instance.new("TextLabel")
	label.Name = "ComaLabel"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Font = Enum.Font.FredokaOne
	label.Text = "COMA"
	label.TextSize = 34
	label.TextColor3 = Color3.fromRGB(255, 50, 60)
	label.TextStrokeColor3 = Color3.fromRGB(15, 0, 0)
	label.TextStrokeTransparency = 0
	label.ZIndex = 20
	label.Parent = billboard

	local scale = Instance.new("UIScale")
	scale.Scale = 1.35
	scale.Parent = label

	-- Punch pop scale animation (intro)
	TweenService:Create(
		scale,
		TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1.0 }
	):Play()

	-- Float upward smoothly to resting position (and stays there!)
	TweenService:Create(
		billboard,
		TweenInfo.new(0.60, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ StudsOffset = Vector3.new(0, 5.6, 0) }
	):Play()
end

local function removeKOVFX(node: any)
	if not node then return end
	local bb = node.ComaBillboard
	if bb then
		node.ComaBillboard = nil
		local label = bb:FindFirstChild("ComaLabel")
		if label then
			TweenService:Create(label, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
			task.delay(0.25, function()
				if bb.Parent then bb:Destroy() end
			end)
		else
			bb:Destroy()
		end
	end

	-- Cleanup any legacy attachment if present
	local att = node.KOAttachment
	if att then
		node.KOAttachment = nil
		att:Destroy()
	end
end

local attachKOVFX = playComaVFX

-- Hero star rank under the bars: earned stars in gold, the rest of the 7 as dim slots.
local HERO_MAX_STARS = 7
local function heroStars(stars: number?): string
	local n = math.clamp(math.floor(tonumber(stars) or 1), 1, HERO_MAX_STARS)
	local empty = if n < HERO_MAX_STARS then string.format("<font color=\"#4A4458\">%s</font>", string.rep("★", HERO_MAX_STARS - n)) else ""
	return string.rep("★", n) .. empty
end

-- Hero nameplate text: the name with a small level beside it (the stars sit under the bars).
local function heroTitle(name: string?, level: number?): string
	local safe = string.gsub(name or "Hero", "[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" })
	return string.format("%s <font size=\"10\" color=\"#F2ECFF\">%d</font>", safe, level or 1)
end

local function createEntityModel(netId: number, meta: any, initPos: Vector3): VisualNode
	local isHero = (meta and meta.IsHero) or false
	local model = Instance.new("Model")
	model.Name = string.format("Entity_%d_%s", netId, meta and meta.Name or "Unit")
	model:SetAttribute("NetId", netId)
	model:SetAttribute("IsHero", isHero)
	model:SetAttribute("EntityGeneration",meta.EntityGeneration)
	model:SetAttribute("FloorId",meta.FloorId)
	model:SetAttribute("RoomGeneration",meta.RoomGeneration)
	-- Hero identity, for MirrorHeroFx (a mirror hero draws a gold thread to the hero it copies).
	if isHero and meta then
		model:SetAttribute("HeroUUID", meta.HeroUUID)
		model:SetAttribute("OwnerUserId", meta.OwnerUserId)
		model:SetAttribute("MirrorSourceUUID", meta.MirrorSourceUUID)
		if HeroCatalog.IsMirror(meta.TemplateId) then game:GetService("CollectionService"):AddTag(model, "MirrorHero") end
	end

	local bodySize = Vector3.new(2.4, 3.4, 1.4)
	local bodyColor = Color3.fromRGB(90, 170, 255)
	local isBoss = (meta and meta.Role == "BOSS") or false

	if isHero then
		local seed = meta and HeroCatalog.Seeds[meta.TemplateId]
		bodyColor = (seed and seed.Color) or Color3.fromRGB(85, 175, 255)
	end

	local enemySpec = meta.EnemyId and FirstBiome.Get(meta.EnemyId)
	if enemySpec then
		if enemySpec.Role == "BOSS" then
			isBoss = true
		end
		-- Remodelled enemies draw taller than their combat Height: lift the nameplate and HP bar with them.
		bodySize = Vector3.new(isBoss and 13 or 5, enemySpec.Height * EnemyRigFactory.HeightScale(meta.EnemyId), 5)
		bodyColor = if isBoss then Color3.fromRGB(150, 45, 60) else Color3.fromRGB(106, 149, 89)
	elseif isBoss then
		bodySize = Vector3.new(13, 16, 5)
		bodyColor = Color3.fromRGB(150, 45, 60)
	end
	local rootOffsetY = enemySpec and enemySpec.RootHeight or isHero and HeroRigSpec.GROUND_OFFSET or (bodySize.Y * 0.5)
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = isHero and Vector3.new(2, 2, 1) or bodySize
	root.Position = initPos + Vector3.new(0, rootOffsetY, 0)
	root.Color = bodyColor
	root.Material = isBoss and Enum.Material.Neon or Enum.Material.SmoothPlastic
	root.Anchored = true
	root.CanCollide = false
	root.Transparency = 1
	root:SetAttribute("NetId", netId)
	root.Parent = model

	-- Only add fallback Head for non-heroes without art packs
	local head = nil
	if not isHero and not enemySpec and meta and meta.SpecId ~= "mob_mana_node" then
		head = Instance.new("Part")
		head.Name = "Head"
		head.Shape = Enum.PartType.Ball
		local hScale = isBoss and 4.5 or 1.6
		head.Size = Vector3.new(hScale, hScale, hScale)
		head.Color = bodyColor:Lerp(Color3.new(1, 1, 1), 0.25)
		head.Material = isBoss and Enum.Material.Neon or Enum.Material.SmoothPlastic
		head.Anchored = true
		head.CanCollide = false
		head:SetAttribute("NetId", netId)
		head.Position = root.Position + Vector3.new(0, (bodySize.Y * 0.5) + (hScale * 0.45), 0)
		head.Parent = model
	end

	local enemyRig = nil
	if enemySpec then
		local ok, rig = pcall(function()
			return EnemyAnimation.Attach(model, root, meta.EnemyId)
		end)
		if ok then
			enemyRig = rig
		else
			warn("[EntityRenderer] Failed to attach enemy rig for " .. tostring(meta.EnemyId) .. ": " .. tostring(rig))
		end
	end

	local art = not enemyRig and not isBoss and ArtPackVisuals.Attach(model, meta or {}, root, bodySize) or nil

	if isBoss and not enemyRig then
		-- Construct fallback scaled procedural boss rig
		root.Transparency = 0
		root.Material = Enum.Material.Neon
		root.Color = bodyColor
		root.Size = bodySize

		local bossHead = Instance.new("Part")
		bossHead.Name = "Head"
		bossHead.Shape = Enum.PartType.Ball
		bossHead.Size = Vector3.new(4.5, 4.5, 4.5)
		bossHead.Color = Color3.fromRGB(255, 120, 140)
		bossHead.Material = Enum.Material.Neon
		bossHead.Anchored = true
		bossHead.CanCollide = false
		bossHead:SetAttribute("NetId", netId)
		bossHead.Position = root.Position + Vector3.new(0, (bodySize.Y * 0.5) + 2.2, 0)
		bossHead.Parent = model

		local crown = Instance.new("Part")
		crown.Name = "BossCrown"
		crown.Size = Vector3.new(5.0, 1.5, 5.0)
		crown.Color = Color3.fromRGB(255, 215, 80)
		crown.Material = Enum.Material.Neon
		crown.Anchored = true
		crown.CanCollide = false
		crown.Position = bossHead.Position + Vector3.new(0, 2.5, 0)
		crown.Parent = model
	elseif art and head then
		head:Destroy()
	elseif isHero and not art then
		-- Fallback visual rig if hero model is missing or loading
		root.Transparency = 0
		root.Material = Enum.Material.SmoothPlastic
		head = Instance.new("Part")
		head.Name = "Head"
		head.Shape = Enum.PartType.Ball
		head.Size = Vector3.new(1.4, 1.4, 1.4)
		head.Color = Color3.fromRGB(255, 224, 196)
		head.Material = Enum.Material.SmoothPlastic
		head.Anchored = true
		head.CanCollide = false
		head:SetAttribute("NetId", netId)
		head.Position = root.Position + Vector3.new(0, 1.8, 0)
		head.Parent = model
	end
	-- Heroes are themed by inherent rarity, mobs by tier (Normal, Elite, Alpha, Biome Boss).
	local theme = if isHero then BillboardThemes.Hero(HeroCatalog.RarityOf(meta and meta.TemplateId))
		elseif isBoss then BillboardThemes.Mob.BIOME_BOSS
		else BillboardThemes.Mob[BillboardThemes.MobTier(enemySpec)]
	if not isHero and not enemySpec and meta and (meta.MobType == "WORLD_BOSS" or meta.MobType == "RIFT_BOSS") then theme = BillboardThemes.Mob.BIOME_BOSS end

	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = bodyColor
	hl.OutlineColor = theme.Accent:Lerp(Color3.new(1, 1, 1), if isHero then 0.45 else 0.2)
	hl.FillTransparency = 1
	hl.OutlineTransparency = 1
	hl.Enabled = false
	hl.Adornee = art or model
	hl.Parent = model

	-- World-space nameplate with no plate: the name over a slim HP bar, both in the quality colour
	-- (hero rarity or mob tier), plus a thin gold skill gauge for heroes.
	local bb = Instance.new("BillboardGui")
	bb.Name = "UnitBillboard"
	-- Heroes get one extra line under the bars for the star row.
	bb.Size = BillboardThemes.BillboardSize(theme) + (if isHero then UDim2.fromOffset(0, 12) else UDim2.new())
	bb.StudsOffset = Vector3.new(0, (bodySize.Y * 0.5) + (isBoss and 5.5 or 3.2), 0)
	bb.MaxDistance = theme.MaxDistance
	bb.AlwaysOnTop = theme.AlwaysOnTop or (isHero and meta ~= nil and meta.DuelSide ~= nil)
	bb.LightInfluence = 0
	-- Tagged so FacilityLabelController can hide every nameplate while a window is open.
	game:GetService("CollectionService"):AddTag(bb, "UnitNameplate")
	bb.Parent = root

	local stack = Instance.new("UIListLayout")
	stack.HorizontalAlignment = Enum.HorizontalAlignment.Center
	stack.VerticalAlignment = Enum.VerticalAlignment.Bottom
	stack.Padding = UDim.new(0, 2)
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.Parent = bb

	-- In a bounty duel each viewer sees their own squad in green and the other in orange.
	local duelColor = isHero and meta and meta.DuelSide and (if meta.OwnerUserId == LocalPlayer.UserId then Color3.fromRGB(120, 235, 120) else Color3.fromRGB(255, 160, 70)) or nil
	local titleText = if isHero then heroTitle(meta and meta.Name, meta and meta.Level)
		else ((meta and meta.Name) or "Ruin Entity") .. (if enemySpec and enemySpec.Support then " ✚" else "") -- Phase D: ✚ marks the support mob to focus first
	local title = BillboardThemes.Text(bb, GildedGrimoire.Fonts.Title, titleText, theme.NameSize, theme.Title)
	title.RichText = isHero
	title.LayoutOrder = 1
	if duelColor then title.TextColor3 = duelColor else BillboardThemes.PaintTitle(title, theme) end

	local hpFill: Frame? = nil
	if theme.BarHeight > 0 then
		local track, fill = BillboardThemes.Bar(bb, duelColor or theme.Accent, theme.BarHeight)
		track.LayoutOrder = 2
		hpFill = fill
	end

	-- Skill gauge for heroes (gold; it glows when full).
	local stamFill: Frame? = nil
	if isHero then
		local track, fill = BillboardThemes.Bar(bb, Color3.fromRGB(255, 210, 55), 3)
		track.LayoutOrder = 3
		stamFill = fill
	end

	-- Star rank (1-7) under the bars, gold with an ink outline like the rest of the plate.
	local starsLabel: TextLabel? = nil
	if isHero then
		local s = BillboardThemes.Text(bb, GildedGrimoire.Fonts.Title, heroStars(meta and meta.Stars), 10, Color3.fromRGB(255, 214, 70))
		s.Name = "Stars"
		s.RichText = true
		s.Size = UDim2.new(1, 0, 0, 10)
		s.LayoutOrder = 4
		starsLabel = s
	end

	if isHero then
		equipHero(model, meta)
	end

	model.PrimaryPart = root
	model.Parent = VisualFolder

	if Bootstrapped and View and (View.FloorId or 0) > 0 then
		if isHero and meta and meta.OwnerUserId == LocalPlayer.UserId then
			AudioManager.Play3D("HeroSpawnLanding", initPos, nil, 0.75)
		elseif isBoss and meta and not EnemyAnimation.ClassifyAudio then
			AudioManager.Play3D("BossAwakenRoar", initPos)
		elseif isBoss and meta then
			local kind = EnemyAnimation.ClassifyAudio(meta.EnemyId)
			AudioManager.Play3D(if kind == "CONSTRUCT" then "ConstructAwaken" else "BossAwakenRoar", initPos)
		end
	end

	-- Rigs built by HeroRegistry are posed by HeroAnimator on this client (Motor6D.Transform
	-- does not replicate, so every client animates its own copy).
	local rig = isHero and heroRig(model) or nil
	local animator = rig and HeroAnimator.new(rig, { HeroId = meta and meta.TemplateId }) or nil
	if animator and rig then
		rig:GetAttributeChangedSignal("EquippedWeaponType"):Connect(function()
			animator:SetWeaponType(rig:GetAttribute("EquippedWeaponType") :: string?)
		end)
		animator.OnMarker = function(marker: string, action: any)
			if marker == "Release" and action.Data then
				-- Cosmetic: a VFX fault must not break this frame's animation and rendering.
				local ok, err = pcall(playAttackVfx, rig, animator, meta, action.Data)
				if not ok then
					warn(`CombatVfx: attack effect failed: {err}`)
				end
				if action.Data.OutskirtsOnRelease then
					local okHit, errHit = pcall(action.Data.OutskirtsOnRelease, Workspace:GetServerTimeNow())
					if not okHit then
						warn(`OutskirtsSkirmish: release callback failed: {errHit}`)
					end
				end
			elseif marker == "Charge" and action.Data then
				local ok, err = pcall(playChargeVfx, rig, animator, meta, action.Data)
				if not ok then
					warn(`CombatVfx: charge effect failed: {err}`)
				end
			end
			if animator.WeaponType == "BOW" then
				if marker == "Release" then
					setBowArrowHidden(rig, true)
				elseif marker == "Nock" or marker == "End" then
					setBowArrowHidden(rig, false)
				end
			elseif animator.WeaponType == "STAFF" then
				if action.Name == "AttackBasic" then
					if marker == "Release" then
						animateHaloShards(rig, { "HaloShardTop" }, true)
					elseif marker == "End" then
						animateHaloShards(rig, { "HaloShardTop", "HaloShardL", "HaloShardR" }, false)
					end
				elseif action.Name == "AttackSpecial" then
					if marker == "Charge" then
						animateHaloShards(rig, { "HaloShardTop", "HaloShardL", "HaloShardR" }, true)
					elseif marker == "End" then
						animateHaloShards(rig, { "HaloShardTop", "HaloShardL", "HaloShardR" }, false)
					end
				end
			elseif meta and meta.TemplateId == "hero_rook" and action.Name == "AttackSkill" and marker == "Release" then
				model:SetAttribute("FrenzyUntil", os.clock() + 4.0)
			end
		end
	end

	return {
		HeroAnimator = animator,
		EnemyRig=enemyRig,RootHeight=rootOffsetY,BornAt=meta.BornAt,
		NetId = netId,
		IsHero = isHero,
		Model = model,
		RootPart = root,
		GoalPos = initPos,
		GoalYaw = 0,
		CurrentPos = initPos,
		CurrentYaw = 0,
		HPBarFill = hpFill,
		StamBarFill = stamFill,
		Billboard = bb,
		DuelSide = if meta then meta.DuelSide else nil,
		TitleLabel = title,
		StarsLabel = starsLabel,
		StateLabel = nil,
		Highlight = hl,
		LastSeenClock = os.clock(),
		HpPermille = 1000,
		Stamina = 100,
		StateEnum = 1,
		Flags = 0,
		WasKnockedOut = false,
		ComaBillboard = nil :: BillboardGui?,
	}
end

local function clearView()
 OutskirtsSquadBridge.ClearAll()
 CombatFeedback:Clear()
 CombatVfxPool:Clear()
 WindupVfxPool:Clear()
 table.clear(RecentHits)
 EnemyAnimation.Clear()
 for _,node in pairs(DyingNodes) do node.Model:Destroy() end;table.clear(DyingNodes)
 Actions=ActionState.New();_G.ClientCombatState.EnemyActions=Actions;table.clear(PendingActions)
 for _,node in pairs(VisualNodesByNetId) do node.Model:Destroy() end
 table.clear(VisualNodesByNetId);table.clear(MetadataByNetId);table.clear(EntitySequences);table.clear(Generations);table.clear(UnexpectedSince)
 VisualFolder:ClearAllChildren();_G.ClientCombatState.Metadata=MetadataByNetId
 _G.ClientCombatState.FocusedNetId=nil;_G.ClientCombatState.FloorBoss=nil
 Assembly=nil;Bootstrapped=false;table.clear(Buffered);LastBootstrap=0
end
TowerRemotes.Context.OnClientEvent:Connect(function(c)
 if c.Stage~="COMMIT" then return end
 -- The server answers every metadata request with a COMMIT of the unchanged view (ENTITY_RESYNC) and a
 -- fresh roster; the bootstrap reconciles the nodes in place. Clearing here as well destroyed and rebuilt
 -- every hero rig in the hub on each resync.
 local resync = c.RequestId == "ENTITY_RESYNC" and Protocol.Same(c,View)
 if not resync and (not Protocol.Same(c,View) or c.FloorId == 0) then clearView() end
 View=c;_G.TowerView=c
end)
local function retireVisual(id,at)
 local node=VisualNodesByNetId[id];if not node then return end
 local meta = MetadataByNetId[id]
 VisualNodesByNetId[id]=nil
 if node.EnemyRig and at+1.6>Workspace:GetServerTimeNow() then
  local pos = node.CurrentPos or (node.RootPart and node.RootPart.Position)
  local isAffixed = node.Flags and bit32.band(node.Flags, 4) ~= 0
  if pos then
   if _G.GildedAnvilCombatFx then _G.GildedAnvilCombatFx.OnKill(pos) end
   local kind = EnemyAnimation.ClassifyAudio(meta and meta.EnemyId)
   if kind == "CONSTRUCT" then
    AudioManager.Play3D("ConstructDeath", pos)
   elseif kind == "SLIME" then
    AudioManager.Play3D("SlimeAttackSquish", pos, 0.85, 0.9)
   elseif isAffixed then
    AudioManager.Play3D("EliteDeath", pos)
   else
    AudioManager.Play3D("MobDeath", pos)
   end
  end
  EnemyAnimation.Death(node,at);DyingNodes[ActionState.Key({NetId=id,EntityGeneration=node.Model:GetAttribute("EntityGeneration")})]=node
 else node.Model:Destroy() end
end
local function applyAction(message)
 local id=message.Actor;local now=Workspace:GetServerTimeNow()
 if message.Kind=="HIT" then
  local node=id and VisualNodesByNetId[id.NetId]
  if node and node.Model:GetAttribute("EntityGeneration")==id.EntityGeneration and now-message.StartServerTime<.3 then EnemyAnimation.Hit(node,now) end
  return
 end
 if message.Kind=="IMPACT" then
  local node=id and VisualNodesByNetId[id.NetId]
  local active=Actions.Actors[ActionState.Key(id)]
  if node and not node.DeathAt and node.Model:GetAttribute("EntityGeneration")==id.EntityGeneration and active and not active.Terminal
   and active.Sequence==message.ActionSequence and not active.ImpactShown then
   active.ImpactShown=true;EnemyAnimation.Contact(node,message,View.Origin,now)
  end
  return
 end
 if message.Kind=="LOCK" then -- Step 5: a tracking telegraph froze; it does not change the action's lifecycle
  local node=id and VisualNodesByNetId[id.NetId]
  local active=Actions.Actors[ActionState.Key(id)]
  if node and not node.DeathAt and node.Model:GetAttribute("EntityGeneration")==id.EntityGeneration and active and not active.Terminal
   and active.Sequence==message.ActionSequence then
   EnemyAnimation.Lock(node,message,View.Origin,now)
  end
  return
 end
 if not ActionState.Receive(Actions,message,MetadataByNetId,now) then ActionMetrics.Rejected+=1;return end
 local node=id and VisualNodesByNetId[id.NetId]
 if node and node.Model:GetAttribute("EntityGeneration")~=id.EntityGeneration then node=nil end
 if message.Kind=="DEATH" then
  ActionMetrics.Deaths+=1
  if _G.ClientCombatState.FloorBoss and _G.ClientCombatState.FloorBoss.NetId==id.NetId then
   _G.ClientCombatState.FloorBoss.Enabled=false
   AudioManager.Play2D("BossDefeat")
   MusicController.PlayStinger("VictoryFanfare", 5.0)
  end
  if node then retireVisual(id.NetId,message.StartServerTime) end
 elseif message.Kind=="START" then
  ActionMetrics.Started+=1;if now-message.StartServerTime>.15 then ActionMetrics.Seeks+=1 end
  if node then EnemyAnimation.Action(node,message,View.Origin,now) end
 elseif node then ActionMetrics.Canceled+=1;EnemyAnimation.Cancel(node) end
end
TowerRemotes.TowerAction.OnClientEvent:Connect(function(context,message)
 if not Protocol.Same(context,View) or type(message)~="table" or type(message.Actor)~="table" then return end
 if message.Actor.FloorId~=View.FloorId or message.Actor.RoomGeneration~=View.RoomGeneration then return end
 if Assembly or not Bootstrapped or (message.Kind=="START" and not MetadataByNetId[message.Actor.NetId]) then
  if #PendingActions<128 then table.insert(PendingActions,message) else table.clear(PendingActions);requestEntityMetadata() end
  if not Assembly then requestEntityMetadata() end
  return
 end
 applyAction(message)
end)
local function consume(buf: buffer)
 local packet=Protocol.Decode(buf,View)
 if not packet then return end
 if not Bootstrapped then if #Buffered<2 then table.insert(Buffered,buf) else requestEntityMetadata() end;return end
 local now=os.clock()
 for _,e in packet.Entities do
  local id=e.NetId;local meta=MetadataByNetId[id]
  if Actions.Tombstones[ActionState.Key(e)] then continue end
  if not meta or meta.EntityGeneration~=e.EntityGeneration then requestEntityMetadata();continue end
  if EntitySequences[id]~=nil and not Protocol.Newer(packet.Sequence,EntitySequences[id]) then continue end
  EntitySequences[id]=packet.Sequence
  local node=VisualNodesByNetId[id]
  if not node then
   node=createEntityModel(id,meta,e.Position);VisualNodesByNetId[id]=node
   local active=Actions.Actors[ActionState.Key(e)]
   if active and not active.Terminal and active.Action then EnemyAnimation.Action(node,active.Action,View.Origin,Workspace:GetServerTimeNow()) end
  end
  if (node.IsHero or (node :: any).EnemyRig) and e.Position~=node.GoalPos then
   -- Heroes and enemy rigs glide at constant speed from where they are now to the new snapshot over one
   -- snapshot interval, so they arrive as the next one lands (no surge-and-stall at 5 Hz).
   local clock=os.clock();local n=node :: any
   local segDist=(e.Position-node.CurrentPos).Magnitude
   n.SegFrom=node.CurrentPos;n.SegStart=clock
   n.SegDuration=math.clamp(clock-(n.LastSnapshotAt or (clock-0.2)),0.1,0.4);n.LastSnapshotAt=clock
   n.SegSpeed=if segDist<=TELEPORT_SNAP_DISTANCE then segDist/n.SegDuration else 0
  end
  node.GoalPos=e.Position;node.GoalYaw=e.Yaw;node.HpPermille=e.HpPermille;node.Stamina=e.Stamina
  if node.IsHero and node.Model:GetAttribute("HpPermille")~=e.HpPermille then node.Model:SetAttribute("HpPermille",e.HpPermille) end -- read by GildedAnvilFx
  if node.IsHero and View and (View.FloorId or 0) > 0 and meta and meta.OwnerUserId == LocalPlayer.UserId
   and not node.WasKnockedOut and e.StateEnum ~= 4 and e.HpPermille > 0 and e.HpPermille <= 260 then
   local hbKey = if e.HpPermille <= 120 then "LowHpHeartbeatUrgent" else "LowHpHeartbeat"
   AudioManager.Play2D(hbKey, nil, 0.72)
  end
  node.StateEnum=e.StateEnum;node.Flags=e.Flags;node.LastSeenClock=now
  if node.HPBarFill then node.HPBarFill.Size=UDim2.fromScale(e.HpPermille/1000,1) end
  if node.StamBarFill then
   node.StamBarFill.Size=UDim2.fromScale(math.clamp(e.Stamina/100,0,1),1)
   if e.Stamina >= 100 then
    local pulse = (math.sin(now * 8) + 1) * 0.5
    node.StamBarFill.BackgroundColor3 = Color3.fromRGB(255, 215, 60):Lerp(Color3.fromRGB(255, 250, 180), pulse)
   else
    node.StamBarFill.BackgroundColor3 = Color3.fromRGB(255, 210, 55)
   end
  end
  -- Snapshots are unreliable and actions reliable, so a snapshot often lands just before the START it
  -- already counts. Only a gap that outlives that race means a lost action and is worth a full resync.
  local actionKey=ActionState.Key(e)
  if ActionState.Expected(Actions,e,e.ActionSequence) then
   UnexpectedSince[actionKey]=nil
  else
   local since=UnexpectedSince[actionKey]
   if not since then UnexpectedSince[actionKey]=now
   elseif now-since>=UNEXPECTED_ACTION_GRACE then UnexpectedSince[actionKey]=nil;requestEntityMetadata() end
  end
 end
end
-- Step 8 (combat plan): a boss in real Phase 2 glows red. The server sends Phase with each floor bootstrap and
-- re-sends it when the phase changes; live (cosmetic) Phase 2 keeps today's look.
local PHASE2_TINT="Phase2Tint"
local function applyBossPhaseTint(boss)
 local tinted=boss and boss.Enabled==true and boss.Phase2Rules==true and (boss.Phase or 1)>=2
 for id,node in pairs(VisualNodesByNetId) do
  local hl=node.Model:FindFirstChild(PHASE2_TINT)
  local want=tinted and id==boss.NetId
  if want and not hl then
   hl=Instance.new("Highlight");hl.Name=PHASE2_TINT;hl.DepthMode=Enum.HighlightDepthMode.Occluded
   hl.FillColor=Color3.fromRGB(255,60,40);hl.FillTransparency=.72;hl.OutlineColor=Color3.fromRGB(255,90,60);hl.OutlineTransparency=.15
   hl.Adornee=if node.Highlight then node.Highlight.Adornee else node.Model;hl.Parent=node.Model
  elseif hl and not want then hl:Destroy() end
 end
end
TowerRemotes.TowerSnapshot.OnClientEvent:Connect(consume)
TowerRemotes.TowerEntityState.OnClientEvent:Connect(function(context,message)
 if not Protocol.Same(context,View) or type(message)~="table" then return end
 local revision=message.BootstrapRevision
 if type(revision)~="number" or revision<=LastBootstrap then return end
 if message.Kind=="BOOTSTRAP" then
  if not Protocol.Integer(message.BatchCount,1,512) or not Protocol.Integer(message.BatchIndex,1,message.BatchCount) or type(message.Entities)~="table" or #message.Entities>32 then return end
  if Assembly and revision<Assembly.Revision then return end
  if not Assembly or Assembly.Revision~=revision then Assembly={Revision=revision,Count=message.BatchCount,Chunks={},Actions={},Started=os.clock()} end
  if Assembly.Count~=message.BatchCount then Assembly=nil;requestEntityMetadata();return end
  Assembly.Chunks[message.BatchIndex]=message.Entities
  Assembly.Actions[message.BatchIndex]=message.Actions or {}
  Assembly.Boss=message.BossPresentation
 elseif message.Kind=="COMPLETE" then
  if not Assembly or Assembly.Revision~=revision then requestEntityMetadata();return end
  local nextMetadata={}
  for i=1,Assembly.Count do
   local chunk=Assembly.Chunks[i];if not chunk then Assembly=nil;requestEntityMetadata();return end
   for _,entry in chunk do
    if not Protocol.Integer(entry.NetId,1,4294967295) or not Protocol.Integer(entry.EntityGeneration,1,4294967295) or nextMetadata[entry.NetId] then Assembly=nil;requestEntityMetadata();return end
    if entry.EntityGeneration<(Generations[entry.NetId] or 0) then continue end
    nextMetadata[entry.NetId]=entry
   end
  end
  for id,node in pairs(VisualNodesByNetId) do
   local new=nextMetadata[id];local old=MetadataByNetId[id]
   if not new or not old or new.EntityGeneration~=old.EntityGeneration then
    if not new and node.EnemyRig then
     Actions.Tombstones[ActionState.Key(old)]=true;retireVisual(id,Workspace:GetServerTimeNow())
    else OutskirtsSquadBridge.ClearHero(id);EnemyAnimation.Cancel(node);node.Model:Destroy();VisualNodesByNetId[id]=nil end
    EntitySequences[id]=nil
   end
  end
  for id,entry in pairs(nextMetadata) do
   Generations[id]=entry.EntityGeneration
   local node=VisualNodesByNetId[id]
   if node and not node.EnemyRig and (node.Model:GetAttribute("ArtPackAssetId")~=ArtPackVisuals.Resolve(entry) or node.IsHero~=(entry.IsHero==true)) then
    local replacement=createEntityModel(id,entry,node.CurrentPos)
    for _,key in {"GoalPos","GoalYaw","CurrentYaw","LastSeenClock","HpPermille","Stamina","StateEnum","Flags"} do (replacement :: any)[key]=(node :: any)[key] end
    node.Model:Destroy();node=replacement;VisualNodesByNetId[id]=node
   end
   if node then
    if node.TitleLabel then
     local spec = entry.EnemyId and FirstBiome.Get(entry.EnemyId)
     local suffix = if not entry.IsHero and spec and spec.Support then " ✚" else ""
     node.TitleLabel.Text = if entry.IsHero then heroTitle(entry.Name,entry.Level) else (entry.Name or "Mob") .. suffix
    end
    if node.StarsLabel then node.StarsLabel.Text = heroStars(entry.Stars) end
    if entry.IsHero then
     local currentArtId = node.Model:GetAttribute("EquippedArtifactId")
     local nextArtId = entry.EquippedArtifactId
     if nextArtId == "" then nextArtId = nil end
     -- Re-equip on a new weapon or a promotion, so the star layers (WeaponVfxConfig.StarLayers) update.
     local starChanged = nextArtId ~= nil and (node.Model:GetAttribute("EquippedArtifactStar") or 1) ~= (entry.EquippedArtifactStar or 1)
     if currentArtId ~= nextArtId or starChanged then
      equipHero(node.Model, entry)
      local animator = (node :: any).HeroAnimator
      if animator then animator:SetWeaponType(node.Model:GetAttribute("EquippedArtifactType")) end
     end
    end
   end
  end
  MetadataByNetId=nextMetadata;_G.ClientCombatState.Metadata=MetadataByNetId
  local bootstrapActions=Assembly.Actions
  _G.ClientCombatState.FloorBoss=Assembly.Boss
  applyBossPhaseTint(Assembly.Boss)
  LastBootstrap=revision;Assembly=nil;Bootstrapped=true;table.clear(UnexpectedSince)
  for _,chunk in pairs(bootstrapActions) do for _,action in chunk do applyAction(action) end end
  local queued=PendingActions;PendingActions={};for _,action in queued do applyAction(action) end
  local pending=Buffered;Buffered={};for _,buf in pending do consume(buf) end
 end
end)
-- Reliable full roster cuts define existence. Packet loss only freezes poses and requests resync.
local NextStaleScan=0
local function stepResyncCheck()
 local now=os.clock()
 if Assembly and now-Assembly.Started>3 then Assembly=nil;requestEntityMetadata() end
 if now<NextStaleScan then return end
 NextStaleScan=now+0.25
 for _,node in pairs(VisualNodesByNetId) do if now-node.LastSeenClock>1 then requestEntityMetadata();break end end
end
RunService.Heartbeat:Connect(function()
	debug.profilebegin("EntityRenderer.Resync")
	stepResyncCheck()
	debug.profileend()
end)
requestEntityMetadata()

-- 60 FPS Smooth Interpolation Loop
local function stepRender(dt: number)
	CombatFeedback:Step(os.clock())
	local serverNow=Workspace:GetServerTimeNow();EnemyAnimation.StepEffects(serverNow)
	CombatVfxPool:Step(serverNow)
	WindupVfxPool:Step(serverNow)
	for key,node in pairs(DyingNodes) do
		if serverNow>=node.DeathEnd then node.Model:Destroy();DyingNodes[key]=nil else EnemyAnimation.Step(node,dt,serverNow) end
	end
	local alpha = math.clamp(dt * 12.0, 0, 1)
	local camera = Workspace.CurrentCamera
	local camPos = if camera then camera.CFrame.Position else nil
	local floorId = if View then (View.FloorId or 0) else 0
	local hopElapsed: number? = nil
	local hopRoot: Vector3? = nil
	if squadHopStart then
		hopElapsed = os.clock() - squadHopStart
		if hopElapsed >= SquadHop.Length() then
			squadHopStart = nil
			hopElapsed = nil
		else
			local character = LocalPlayer and LocalPlayer.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			hopRoot = if root and root:IsA("BasePart") then root.Position else nil
		end
	end
	for _, node in pairs(VisualNodesByNetId) do
		local n = node :: any
		local yaw = node.GoalYaw
		if n.UnstickTo and (os.clock() > n.UnstickExpires or (node.GoalPos - n.UnstickTo).Magnitude < 2) then
			-- The server moved a stuck hero back beside its Master (HERO_UNSTICK): appear there, don't slide.
			if os.clock() <= n.UnstickExpires then
				node.CurrentPos = node.GoalPos
				n.SegStart = nil
				n.SegSpeed = 0
				playUnstickPuff(node.GoalPos)
			end
			n.UnstickTo = nil
		end
		if (node.GoalPos - node.CurrentPos).Magnitude > TELEPORT_SNAP_DISTANCE then
			node.CurrentPos = node.GoalPos
			n.SegStart = nil
			n.SegSpeed = 0
		elseif (node.IsHero or n.EnemyRig) and n.SegStart then
			local t = math.clamp((os.clock() - n.SegStart) / n.SegDuration, 0, 1)
			local lerped = n.SegFrom:Lerp(node.GoalPos, t)
			node.CurrentPos = clampInterpolatedGroundY(lerped, n.SegFrom, node.GoalPos, node.Model)
		else
			node.CurrentPos = node.CurrentPos:Lerp(node.GoalPos, alpha)
		end
		if node.IsHero then
			-- Turn smoothly toward the snapshot yaw along the shortest arc.
			local diff = (node.GoalYaw - node.CurrentYaw + math.pi) % (2 * math.pi) - math.pi
			node.CurrentYaw += diff * math.clamp(dt * 12, 0, 1)
			yaw = node.CurrentYaw
		end
		local override = if node.IsHero and floorId == 0 then OutskirtsSquadBridge.GetOverride(node.NetId) else nil
		if override and (node.StateEnum ~= 1 or node.HpPermille <= 0 or node.WasKnockedOut) then
			OutskirtsSquadBridge.ClearHero(node.NetId)
			override = nil
		end
		if not override and n.PendingSkillCue and n.PendingSkillCue.IsOutskirtsCosmetic then
			n.PendingSkillCue = nil
		end
		local renderPos = if override then override.VisualPos else node.CurrentPos
		-- Following heroes (not fighting, not downed) near the Master hop when the Master jumps.
		if hopElapsed and hopRoot and node.IsHero and not override and node.StateEnum == 1 then
			local meta = MetadataByNetId[node.NetId]
			if meta and meta.OwnerUserId == LocalPlayer.UserId
				and Vector3.new(renderPos.X - hopRoot.X, 0, renderPos.Z - hopRoot.Z).Magnitude <= SquadHop.MAX_DISTANCE then
				local lift = SquadHop.Offset(hopElapsed, meta.SlotIndex)
				if lift > 0 then
					renderPos += Vector3.new(0, lift, 0)
				end
			end
		end
		local renderYaw = if override then override.VisualYaw else yaw
		local camDist = if camPos then (renderPos - camPos).Magnitude else 0
		local highlight = node.Highlight
		if highlight and highlight.Enabled and camDist > HIGHLIGHT_DISTANCE then
			highlight.Enabled = false
		end
		local stepDt = dt
		n.AnimFar = camDist > LOD_FULL_RATE_DISTANCE -- EnemyAnimator rests springs out here
		if camDist > LOD_FULL_RATE_DISTANCE then
			n.LodAccum = (n.LodAccum or 0) + dt
			if n.LodAccum < LOD_STEP_SECONDS then
				continue
			end
			stepDt = math.min(n.LodAccum, 0.15)
		end
		n.LodAccum = 0
		local bodyH = (node :: any).RootHeight or node.IsHero and HeroRigSpec.GROUND_OFFSET or (node.RootPart.Size.Y * 0.5)
		local cf = CFrame.new(renderPos + Vector3.new(0, bodyH, 0)) * CFrame.Angles(0, renderYaw, 0)
		-- A skill effect (Nyx's Mirror Step) can draw the hero somewhere else for a moment; the
		-- server position, and everything that reads it, is untouched.
		-- Positions may sit above the ground (a blink into the air). The latest blink that has
		-- started wins; finished ones drop out.
		local blinks = n.Blinks
		if blinks then
			local active: any = nil
			for i = #blinks, 1, -1 do
				local blink = blinks[i]
				if serverNow >= blink.To then
					table.remove(blinks, i)
				elseif serverNow >= blink.From and (not active or blink.From > active.From) then
					active = blink
				end
			end
			if #blinks == 0 then
				n.Blinks = nil
			end
			if active then
				cf = CFrame.new(active.Position + Vector3.new(0, bodyH, 0)) * CFrame.Angles(0, active.Yaw, 0)
			end
		end
		node.Model:PivotTo(cf)
		local animator = (node :: any).HeroAnimator
		if (node :: any).EnemyRig then
			EnemyAnimation.Step(node,stepDt,serverNow)
		elseif animator then
			debug.profilebegin("HeroAnimator.Step")
			local isKnockedOut = node.StateEnum == 4 or (node.HpPermille ~= nil and node.HpPermille <= 0)
			local walking = false
			local moveSpeedScale = 1.0
			if override then
				local req = override.PendingAttack
				if req then
					override.PendingAttack = nil
					if not isKnockedOut then
						if req.Tier == 3 then
							playSkillCue(node, animator, req.Cue, 0)
						else
							animator:PlayAction(req.ActionState, req.CastSeconds, 0, req.Cue)
						end
					end
				end
				walking = override.Walking
				moveSpeedScale = if walking then math.clamp(override.MoveSpeedScale or 1.0, 1.0, 2.2) else 1.0
				animator:SetLocomotion(if isKnockedOut then "Coma" elseif walking then "Move" else "Idle")
			else
				-- Hysteresis: positions arrive at 5 Hz, so the lerp gap dips below any single
				-- threshold between snapshots. Start walking on a clear gap and keep walking until
				-- the hero has been still for MOVE_GRACE, so Move/Idle do not flicker every frame.
				local gap = (node.GoalPos - node.CurrentPos).Magnitude
				local now = os.clock()
				if gap > MOVE_START_GAP or ((node :: any).WalkingUntil and gap > MOVE_KEEP_GAP) then
					(node :: any).WalkingUntil = now + MOVE_GRACE
				end
				walking = ((node :: any).WalkingUntil or 0) > now
				-- StateEnum 5: a duel's winner posing through the outro (CombatSimulation VICTORY).
				local cheering = node.StateEnum == 5 and not isKnockedOut
				animator:SetLocomotion(if isKnockedOut then "Coma" elseif cheering then "Victory" elseif walking then "Move" else "Idle")
				moveSpeedScale = if walking then math.clamp((n.SegSpeed or 20.0) / 20.0, 0.55, 2.2) else 1.0
			end
			-- A Skill opens with its wind-up; its own clip starts once the wind-up's time is up.
			local pendingSkill = (node :: any).PendingSkillCue
			if pendingSkill and serverNow >= pendingSkill.StartServerTime then
				(node :: any).PendingSkillCue = nil
				local into = serverNow - pendingSkill.StartServerTime
				if into < pendingSkill.CastSeconds and not isKnockedOut then
					animator:PlayAction("AttackSkill", pendingSkill.CastSeconds, into, pendingSkill)
				end
			end
			animator:Step(stepDt, moveSpeedScale)
			debug.profileend()
		else
			n.AnimSpeedScale = math.clamp((n.SegSpeed or 20.0) / 20.0, 0.55, 2.2)
			ArtPackVisuals.Animate(node, stepDt, os.clock())
		end
		if highlight then
			if override and os.clock() < override.HitFlashUntil and camDist <= HIGHLIGHT_DISTANCE then
				highlight.FillColor = Color3.fromRGB(255, 245, 210)
				highlight.FillTransparency = 0.55
				highlight.Enabled = true
				n.OutskirtsFlashing = true
			elseif n.OutskirtsFlashing then
				highlight.FillTransparency = 1
				highlight.Enabled = false
				n.OutskirtsFlashing = false
			end
		end
		if node.IsHero then
			local isKnockedOut = node.StateEnum == 4 or (node.HpPermille ~= nil and node.HpPermille <= 0)
			if isKnockedOut then
				if not (node :: any).WasKnockedOut or not (node :: any).ComaBillboard then
					(node :: any).WasKnockedOut = true
					playComaVFX(node)
					node.Model:SetAttribute("HeroDown", true) -- MirrorHeroFx shatters a mirror hero's glass
				end
			else
				if (node :: any).WasKnockedOut or (node :: any).ComaBillboard then
					(node :: any).WasKnockedOut = false
					removeKOVFX(node)
					node.Model:SetAttribute("HeroDown", false)
				end
			end
			-- Quiet safe-area nameplates: hide overhead HP/stars for healthy idle companions in Home/Hub
			-- (the bottom squad strip shows party status); restore immediately in Tower, duels, combat or injury.
			local bb = (node :: any).Billboard :: BillboardGui?
			if bb then
				local inTower = HubPresence.InTower() or (View ~= nil and (View.FloorId or 0) > 0)
				local hpFrac = if node.HpPermille ~= nil then node.HpPermille / 1000 else 1
				local showPlate = BillboardBudgetRules.ShouldShowHeroNameplate({
					InTower = inTower,
					HpFraction = hpFrac,
					IsDown = isKnockedOut,
					IsFighting = node.StateEnum == 3 or (override ~= nil and override.PendingAttack ~= nil),
					IsDueling = (node :: any).DuelSide ~= nil or (_G.IsDuelActive ~= nil and _G.IsDuelActive() == true),
				})
				local wantEnabled = showPlate and not (HudStore.ModalFocus == true)
				if bb.Enabled ~= wantEnabled then
					bb.Enabled = wantEnabled
				end
			end
		end
	end
end
RunService.RenderStepped:Connect(function(dt: number)
	debug.profilebegin("EntityRenderer.Render")
	stepRender(dt)
	debug.profileend()
end)

--============================================================================
-- TELEGRAPH VFX (DEVOURING NOVA, ELITE AOES & WHISTLE RINGS)
--============================================================================

BossTelegraphRemote.OnClientEvent:Connect(function(context: any, telegraphType: number, origin: any, radius: number, durationMs: number)
	if not Protocol.Same(context,View) then return end
	local durationSec = durationMs / 1000.0
	local ox: number, oy: number, oz: number
	if typeof(origin) == "Vector3" then
		ox, oy, oz = origin.X, origin.Y + 0.25, origin.Z
	elseif typeof(origin) == "Vector2int16" or typeof(origin) == "Vector2" then
		ox, oz = origin.X, origin.Y
		local floorY = (View and View.Origin and View.Origin.Y) or 0
		oy = floorY + 0.25
	else
		return
	end

	local posVec = Vector3.new(ox, oy, oz)
	if telegraphType == 1 then
		-- DEVOURING NOVA (3.0s Red Telegraph on Ring 3, R = 85 studs)
		_G.ClientCombatState.NovaCastStartClock = os.clock()
		_G.ClientCombatState.NovaCastDuration = durationSec
		AudioManager.Play3D("BossTelegraphMachine", posVec)
		AudioManager.PlayDelayed3D(math.max(0.05, durationSec - 0.15), "SupernovaCataclysm", posVec)
	elseif telegraphType == 3 then
		AudioManager.Play3D("SilenceDisruptPulse", posVec, nil, 0.85)
	end

	if telegraphType == 1 or telegraphType == 3 then
		local tint = if telegraphType == 1 then Color3.fromRGB(255, 25, 55) else Color3.fromRGB(255, 95, 40)
		local goalDiameter = radius * 2

		-- Static outer boundary disc so players immediately read the full safe-edge radius.
		local outerPart = Instance.new("Part")
		outerPart.Name = "AoETelegraphBoundary"
		outerPart.Shape = Enum.PartType.Cylinder
		outerPart.Size = Vector3.new(0.16, goalDiameter, goalDiameter)
		outerPart.CFrame = CFrame.new(ox, oy - 0.06, oz) * CFrame.Angles(0, 0, math.rad(90))
		outerPart.Color = tint
		outerPart.Material = Enum.Material.Neon
		outerPart.Transparency = 0.78
		outerPart.Anchored = true
		outerPart.CanCollide = false
		outerPart.CanQuery = false
		outerPart.CanTouch = false
		outerPart.CastShadow = false
		outerPart.Parent = VisualFolder

		local ringPart = Instance.new("Part")
		ringPart.Name = "AoETelegraphDisk"
		ringPart.Shape = Enum.PartType.Cylinder
		ringPart.Size = Vector3.new(0.3, 2, 2)
		ringPart.CFrame = CFrame.new(ox, oy, oz) * CFrame.Angles(0, 0, math.rad(90))
		ringPart.Color = tint
		ringPart.Material = Enum.Material.Neon
		ringPart.Transparency = 0.45
		ringPart.Anchored = true
		ringPart.CanCollide = false
		ringPart.CanQuery = false
		ringPart.CanTouch = false
		ringPart.CastShadow = false
		ringPart.Parent = VisualFolder

		local tween = TweenService:Create(
			ringPart,
			TweenInfo.new(durationSec, Enum.EasingStyle.Linear),
			{ Size = Vector3.new(0.35, goalDiameter, goalDiameter), Transparency = 0.15 }
		)
		tween:Play()
		task.delay(durationSec + 0.15, function()
			ringPart:Destroy()
			outerPart:Destroy()
		end)
	end
end)

CombatVFXRemote.OnClientEvent:Connect(function(context: any, vfxType: string, pos: Vector3, amount: number?, isOverdrive: any, incoming: any)
	if not Protocol.Same(context,View) then return end
	if vfxType=="HERO_CUE" then
		-- Cosmetic attack cue: play the tier's clip over the server's cast time, starting late if
		-- the cue arrived late. The animator's markers then time the bow arrow (and, later, VFX).
		local cue = Protocol.DecodeHeroCue(pos)
		local node = cue and VisualNodesByNetId[cue.NetId]
		local animator = node and (node :: any).HeroAnimator
		if cue and animator and node.Model:GetAttribute("EntityGeneration") == cue.EntityGeneration then
			local elapsed = math.max(0, Workspace:GetServerTimeNow() - cue.StartServerTime)
			if cue.Tier == 3 then
				playSkillCue(node, animator, cue, elapsed)
			elseif elapsed < cue.CastSeconds then
				animator:PlayAction(ATTACK_TIER_STATES[cue.Tier] or "AttackBasic", cue.CastSeconds, elapsed, cue)
			end
			if elapsed < cue.CastSeconds then
				-- A Skill of this Master's heroes gets its cutscene, if one is due, or a cut-in banner when
				-- another hero's Skill has the camera (SkillCutscene.OnSkill).
				local meta = MetadataByNetId[cue.NetId]
				if cue.Tier == 3 and meta and meta.OwnerUserId == LocalPlayer.UserId and meta.TemplateId then
					local heroName, skillName = cutsceneNames(meta)
					local ok, err = pcall(SkillCutscene.OnSkill, {
						Key = meta.TemplateId,
						HeroName = heroName,
						SkillName = skillName,
						Root = node.RootPart,
						Aim = cue.Aim,
						CastSeconds = cue.CastSeconds,
						ReleaseSeconds = cue.ReleaseSeconds,
						Elapsed = elapsed,
						WeaponType = animator.WeaponType,
					})
					if not ok then warn(`SkillCutscene failed: {err}`) end
				end
			end
		end
		return
	elseif vfxType=="REFLECT" then
		-- Caspian's Looking-Glass Bulwark sent part of a ranged hit back: amount = his NetId.
		local node = type(amount) == "number" and VisualNodesByNetId[amount]
		local meta = type(amount) == "number" and MetadataByNetId[amount]
		if node and meta and typeof(pos) == "Vector3" then
			pcall(SkillVfx.PlayReflect, CombatVfxPool, meta.TemplateId, node.RootPart.Position + Vector3.new(0, 0.5, 0),
				pos + Vector3.new(0, 2, 0), Workspace:GetServerTimeNow(), playCombatSfx)
		end
		return
	elseif vfxType=="WAYSTONE" then
		-- Liora's The Road Home lit a Waystone lantern at pos (foot height): amount = her NetId.
		if typeof(pos) == "Vector3" then
			local node = type(amount) == "number" and VisualNodesByNetId[amount]
			local meta = type(amount) == "number" and MetadataByNetId[amount]
			local from = if node and node.RootPart.Parent then node.RootPart.Position + Vector3.new(0, 3, 0) else pos + Vector3.new(0, 6, 0)
			pcall(SkillVfx.PlayWaystone, CombatVfxPool, if meta then meta.TemplateId else nil, from, pos, Workspace:GetServerTimeNow())
		end
		return
	elseif vfxType=="LANTERN_MEND" then
		-- Liora's Pilgrim's Lantern healed the ally at pos: amount = her NetId. No number or sound:
		-- it pulses every second.
		local node = type(amount) == "number" and VisualNodesByNetId[amount]
		local meta = type(amount) == "number" and MetadataByNetId[amount]
		if node and meta and node.RootPart.Parent and typeof(pos) == "Vector3" then
			pcall(SkillVfx.PlayLanternMend, CombatVfxPool, meta.TemplateId, node.RootPart.Position + Vector3.new(0, -0.4, 0),
				pos + Vector3.new(0, 2, 0), Workspace:GetServerTimeNow())
		end
		return
	elseif vfxType=="HEAL_TICK" then
		-- A heal over time (Waystone lanterns): the number only, without the heal chime.
		CombatFeedback:Heal(pos,amount)
		return
	elseif vfxType=="HARBOR_LIGHT" then
		-- One share of Halcyon's leftover barrier healing an ally: amount = his NetId, pos = the ally.
		local node = type(amount) == "number" and VisualNodesByNetId[amount]
		local meta = type(amount) == "number" and MetadataByNetId[amount]
		if node and meta and typeof(pos) == "Vector3" then
			pcall(SkillVfx.PlayHarborLight, CombatVfxPool, meta.TemplateId, node.RootPart.Position + Vector3.new(0, 1.5, 0),
				pos + Vector3.new(0, 2, 0), Workspace:GetServerTimeNow(), playCombatSfx)
		end
		return
	elseif vfxType=="TWIN_MARK" then
		-- amount = the attacker's NetId, isOverdrive = the second target's NetId (cosmetic).
		if type(amount) == "number" and type(isOverdrive) == "number" and typeof(pos) == "Vector3" then
			TwinMarks[amount] = { NetId = isOverdrive, Position = pos, At = os.clock() }
		end
		return
	elseif vfxType=="HERO_UNSTICK" then
		-- amount = the hero's NetId, pos = where the server placed it; the render step snaps it there.
		local node = type(amount) == "number" and VisualNodesByNetId[amount]
		if node and typeof(pos) == "Vector3" then
			(node :: any).UnstickTo = pos;(node :: any).UnstickExpires = os.clock() + 1
		end
		return
	elseif vfxType=="HERO_COMA" or vfxType=="HERO_KO" then
		local node = VisualNodesByNetId[amount or -1]
		if node then
			(node :: any).WasKnockedOut = true
			playComaVFX(node)
			AudioManager.Play2D("HeroDowned")
		end
		return
	elseif vfxType=="HIT_SPARK" then
		recordHit("HIT",pos)
		CombatFeedback:Hit(pos,amount,isOverdrive,incoming)
		AudioManager.Play3D(if incoming then "HitIncoming" else "HitLight", pos)
		if not incoming and _G.GildedAnvilCombatFx then
			_G.GildedAnvilCombatFx.OnHit(pos, "BASIC", isOverdrive == true)
		end
		return
	elseif vfxType=="HIT_SPECIAL" then
		recordHit("HIT",pos)
		CombatFeedback:Special(pos,amount,isOverdrive,incoming)
		AudioManager.Play3D("HitCrit", pos)
		if not incoming and _G.GildedAnvilCombatFx then
			_G.GildedAnvilCombatFx.OnHit(pos, "SPECIAL", isOverdrive == true)
		end
		return
	elseif vfxType=="HIT_SKILL" then
		recordHit("HIT",pos)
		CombatFeedback:Skill(pos,amount,vfxType)
		AudioManager.Play3D("HitSkill", pos)
		return
	elseif vfxType=="SKILL_CAST" or vfxType=="SKILL_TEMPEST" or vfxType=="SKILL_METEOR" or vfxType=="SKILL_ARROWS" or vfxType=="SKILL_CRYSTAL" or vfxType=="SKILL_SHIELD" or vfxType=="BARRIER_APPLIED" then
		CombatFeedback:Skill(pos,amount,vfxType)
		if vfxType == "BARRIER_APPLIED" or vfxType == "SKILL_SHIELD" then
			AudioManager.Play3D("BarrierApplied", pos)
		else
			AudioManager.Play3D("HitSkill", pos)
		end
		return
	elseif vfxType=="HEAL_SPARK" or vfxType=="HEAL_BURST" then
		recordHit("HEAL",pos)
		CombatFeedback:Heal(pos,amount)
		AudioManager.Play3D("Heal", pos)
		return
	end
	if vfxType == "WHISTLE_Q" or vfxType == "WHISTLE_E" or vfxType == "WHISTLE_E_PERFECT" then
		-- WHISTLE_E_PERFECT: a Perfect Recall (combat plan Step 3), the Recall pulse in gold and wider.
		local perfect = vfxType == "WHISTLE_E_PERFECT"
		if vfxType == "WHISTLE_Q" then
			AudioManager.Play2D("WhistleOverdrive")
		else
			AudioManager.Play2D("WhistleRecall")
		end
		local pulse = Instance.new("Part")
		pulse.Shape = Enum.PartType.Cylinder
		pulse.Size = Vector3.new(0.3, 4, 4)
		pulse.CFrame = CFrame.new(pos.X, pos.Y - 1.5, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
		pulse.Color = if vfxType == "WHISTLE_Q" then Color3.fromRGB(255, 185, 35)
			elseif perfect then Color3.fromRGB(255, 225, 90)
			else Color3.fromRGB(55, 240, 255)
		pulse.Material = Enum.Material.Neon
		pulse.Transparency = 0.25
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.Parent = VisualFolder

		TweenService:Create(
			pulse,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = if perfect then Vector3.new(0.3, 40, 40) else Vector3.new(0.3, 28, 28), Transparency = 1.0 }
		):Play()
		task.delay(0.5, function()
			pulse:Destroy()
		end)
	end
end)


