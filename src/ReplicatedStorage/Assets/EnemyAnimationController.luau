--!strict
local Rigs = require(script.Parent.TowerEnemyRigs)
local Clips = require(script.Parent.TowerEnemyClips)
local EnemyAnimator = require(script.Parent.EnemyAnimator)
local RaidRigs = require(script.Parent.RaidBossRigs)
local RigFactory = require(script.Parent.EnemyRigFactory)
local Config = require(game.ReplicatedStorage.Shared.Config.FirstBiomeCombat)
local Controller = {}
local effects: { [string]: any } = {}
local MAX_EFFECTS = 12
-- Support kits (Phase D) draw in their own calm colours, never the orange/red of a danger telegraph.
local KIT_COLORS = {
	MEND = Color3.fromRGB(120, 245, 150),
	WARD = Color3.fromRGB(110, 210, 255),
	ROUSE = Color3.fromRGB(255, 196, 80),
}
local SHIELD_FLAG, ROUSE_FLAG, AFFIX_FLAG = 8, 16, 32
local AFFIX_COLOR = Color3.fromRGB(255, 120, 70)

local sfxCallback: ((soundKey: string, pos: Vector3, pitch: number?, volumeScale: number?) -> ())? = nil
local rigEnemyIds: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any
local rigAudioState: { [any]: { AwakenPlayed: boolean?, LastStepAt: number? } } = setmetatable({}, { __mode = "k" }) :: any

function Controller.SetSfxCallback(cb: ((soundKey: string, pos: Vector3, pitch: number?, volumeScale: number?) -> ())?)
	sfxCallback = cb
end

-- Step 5 telegraph lock: where a tracked target is drawn (world position), so a tracking telegraph can follow it.
local targetResolver: ((netId: number) -> Vector3?)? = nil
local LOCK_GRACE = 0.5 -- keep following this long past LockAt while the LOCK message is in flight
local LOCK_FLASH = Color3.fromRGB(255, 250, 235)

function Controller.SetTargetResolver(fn: ((netId: number) -> Vector3?)?)
	targetResolver = fn
end

-- Memoised per enemy id: the classifier is string matching and is asked every frame per mob.
local audioKindCache: { [string]: any } = {}
local classifyAudioUncached: (enemyId: string?) -> any
function Controller.ClassifyAudio(enemyId: string?): "CONSTRUCT" | "COLOSSUS" | "SLIME" | "BEAST" | "BOSS" | "BIPED"
	local key = enemyId or ""
	local cached = audioKindCache[key]
	if cached then return cached end
	local kind = classifyAudioUncached(enemyId)
	audioKindCache[key] = kind
	return kind
end

function classifyAudioUncached(enemyId: string?): "CONSTRUCT" | "COLOSSUS" | "SLIME" | "BEAST" | "BOSS" | "BIPED"
	local spec: any = if enemyId then Config.Get(enemyId) else nil
	local fam = string.upper(tostring((spec and (spec.RigFamily or spec.CatalogFamily)) or ""))
	local idLower = string.lower(tostring(enemyId or ""))
	local isBoss = (spec and spec.Role == "BOSS") or false
	if string.find(idLower, "slime", 1, true) or string.find(idLower, "ooze", 1, true)
		or string.find(fam, "SLIME", 1, true) or string.find(fam, "OOZE", 1, true) then
		return "SLIME"
	elseif string.find(idLower, "construct", 1, true) or string.find(idLower, "golem", 1, true)
		or string.find(idLower, "automaton", 1, true) or string.find(idLower, "clockwork", 1, true)
		or string.find(fam, "FORGE", 1, true) or fam == "CONSTRUCT" then
		return "CONSTRUCT"
	elseif string.find(fam, "COLOSSUS", 1, true) then
		return "COLOSSUS"
	elseif fam == "QUADRUPED" or string.find(idLower, "wolf", 1, true) or string.find(idLower, "hound", 1, true)
		or string.find(idLower, "beast", 1, true) or string.find(idLower, "lion", 1, true) or string.find(idLower, "drake", 1, true) then
		return "BEAST"
	elseif isBoss then
		return "BOSS"
	end
	return "BIPED"
end

local function emitSfx(soundKey: string, pos: Vector3?, pitch: number?, volumeScale: number?)
	if sfxCallback and pos then
		sfxCallback(soundKey, pos, pitch, volumeScale)
	end
end

local function getNodeEnemyId(node: any): string?
	if node and node.EnemyAction and node.EnemyAction.EnemyId then
		return node.EnemyAction.EnemyId
	end
	local rig = node and node.EnemyRig
	if rig and rigEnemyIds[rig] then
		return rigEnemyIds[rig]
	end
	return node and node.EnemyId
end

local function clearEffect(key: string)
	local effect = effects[key]
	if effect then
		effect.Model:Destroy()
		effects[key] = nil
	end
end

local function groundPart(parent: Instance, size: Vector3, cf: CFrame, color: Color3, alpha: number): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = alpha
	p.CastShadow = false
	p.Parent = parent
	return p
end

function Controller.Clear()
	for key in pairs(effects) do
		clearEffect(key)
	end
end

function Controller.Attach(model: Model, root: BasePart, enemyId: string)
	local clips = assert(Clips[enemyId], "Missing enemy clips: " .. enemyId)
	for _, slot in Config.Get(enemyId).RequiredSlots do
		assert(clips[slot], "Missing enemy clip " .. enemyId .. "/" .. slot)
	end
	-- Raid bosses use their Blender meshes once uploaded (RaidBossAssets); until then the stand-in rig.
	local rig = if RaidRigs.BossFor(enemyId) then RaidRigs.Build(model, root, enemyId) else RigFactory.Build(model, root, enemyId)
	if rig then
		rigEnemyIds[rig] = enemyId
	end
	return rig
end

function Controller.Action(node: any, action: any, origin: Vector3, now: number)
	if not node.EnemyRig or node.DeathAt then return end
	node.EnemyAction = action
	local due = action.StartServerTime + action.ImpactOffsetSeconds
	local key = tostring(node.NetId) .. ":" .. action.ActionSequence
	node.EnemyEffectKey = key
	if now >= due then return end -- late observers seek pose without a fresh warning or impact burst

	if not node.AnimFar and (now - action.StartServerTime) <= 0.25 then
		local worldOrigin = origin + action.Origin + Vector3.new(0, 1.5, 0)
		local kind = Controller.ClassifyAudio(action.EnemyId or getNodeEnemyId(node))
		if action.Shape == "ALLY_BEAM" or action.Shape == "ALLY_AURA" then
			emitSfx("MagicSpark", worldOrigin, 0.9, 0.65)
		elseif kind == "CONSTRUCT" then
			emitSfx("ConstructArmSwing", worldOrigin, nil, 0.78)
		elseif kind == "COLOSSUS" or kind == "BOSS" then
			emitSfx("BossAwakenRoar", worldOrigin, nil, 0.75)
		elseif kind == "BEAST" then
			emitSfx("BeastRoar", worldOrigin, nil, 0.72)
		elseif kind == "SLIME" then
			emitSfx("SlimeAttackSquish", worldOrigin, nil, 0.7)
		elseif action.Shape == "PROJECTILE" then
			emitSfx("BowDraw", worldOrigin, 0.95, 0.65)
		else
			emitSfx("AirWhoosh", worldOrigin, 0.92, 0.58)
		end
	end

	local n = 0
	for _ in pairs(effects) do n += 1 end
	if n >= MAX_EFFECTS then return end

	local model = Instance.new("Model")
	model.Name = "EnemyWarning_" .. key
	local worldOrigin = origin + action.Origin + Vector3.new(0, .13, 0)
	local worldAim = origin + action.Aim + Vector3.new(0, .13, 0)
	local spec = Config.Get(action.EnemyId)
	local kitColor = spec and spec.Support and KIT_COLORS[spec.Support]
	local color = if kitColor then kitColor
		elseif action.Shape == "PROJECTILE" then Color3.fromRGB(168, 120, 255)
		elseif action.Shape == "SELF_DISC" then Color3.fromRGB(255, 92, 68)
		else Color3.fromRGB(240, 136, 56)

	local progressDisc: Part? = nil
	local projectileOrb: Part? = nil

	if action.Shape == "ALLY_BEAM" then
		-- A thin rising beam from the caster to the ally it is mending or warding, and a ring under the ally.
		local from, to = worldOrigin + Vector3.new(0, 3, 0), worldAim + Vector3.new(0, 3, 0)
		local length = math.max(.5, (to - from).Magnitude)
		groundPart(model, Vector3.new(.3, .3, length), CFrame.lookAt((from + to) / 2, to), color, .25)
		for i = 0, 11 do
			local a = i * math.pi / 6
			groundPart(model, Vector3.new(1.4, .08, .2), CFrame.new(worldAim + Vector3.new(math.sin(a) * 3, 0, math.cos(a) * 3)) * CFrame.Angles(0, a, 0), color, .2)
		end
	elseif action.Shape == "ALLY_AURA" then
		-- A ring at the aura's edge: allies inside it are roused.
		local radius = action.Radius or 18
		for i = 0, 23 do
			local a = i * math.pi / 12
			groundPart(model, Vector3.new(radius * .27, .08, .22), CFrame.new(worldOrigin + Vector3.new(math.sin(a) * radius, 0, math.cos(a) * radius)) * CFrame.Angles(0, a, 0), color, .25)
		end
	elseif action.Shape == "ARC" then
		local cf = CFrame.new(worldOrigin) * CFrame.Angles(0, action.Yaw, 0)
		for i = 0, 10 do
			local a = -math.pi * .47 + i * math.pi * .94 / 10
			local pos = Vector3.new(math.sin(a) * action.Range, 0, -math.cos(a) * action.Range)
			groundPart(model, Vector3.new(action.Range * .27, .09, .24), cf * CFrame.new(pos) * CFrame.Angles(0, -a, 0), color, .12)
		end
		for _, side in { -1, 1 } do
			groundPart(model, Vector3.new(.18, .09, action.Range), cf * CFrame.Angles(0, side * math.pi * .47, 0) * CFrame.new(0, 0, -action.Range / 2), color, .3)
		end
	elseif action.Shape == "PROJECTILE" then
		local delta = Vector3.new(worldAim.X - worldOrigin.X, 0, worldAim.Z - worldOrigin.Z)
		local len = math.max(.5, delta.Magnitude)
		local mid = worldOrigin:Lerp(worldAim, .5)
		local dirCF = CFrame.lookAt(mid, mid + (delta.Magnitude > .01 and delta.Unit or Vector3.new(0, 0, -1)))
		local radius = math.max(1.5, action.Radius or 2.4)
		groundPart(model, Vector3.new(radius * 1.4, .06, len), dirCF, color, .78)
		for _, side in { -1, 1 } do
			groundPart(model, Vector3.new(.16, .09, len), dirCF * CFrame.new(side * radius * .7, 0, 0), color, .22)
		end
		local aimDisc = groundPart(model, Vector3.new(.08, radius * 2, radius * 2), CFrame.new(worldAim) * CFrame.Angles(0, 0, math.pi / 2), color, .65)
		aimDisc.Shape = Enum.PartType.Cylinder
		local orb = groundPart(model, Vector3.new(1.3, 1.3, 1.3), CFrame.new(worldOrigin + Vector3.new(0, 3.1, 0)), color, .08)
		orb.Shape = Enum.PartType.Ball
		projectileOrb = orb
	else
		local radius = action.Radius
		local disc = groundPart(model, Vector3.new(.07, radius * 2, radius * 2), CFrame.new(worldAim) * CFrame.Angles(0, 0, math.pi / 2), color, .86)
		disc.Shape = Enum.PartType.Cylinder
		local fill = groundPart(model, Vector3.new(.09, .4, .4), CFrame.new(worldAim) * CFrame.Angles(0, 0, math.pi / 2), color, .58)
		fill.Shape = Enum.PartType.Cylinder
		progressDisc = fill
		for i = 0, 11 do
			local a = i * math.pi / 6
			groundPart(model, Vector3.new(radius * .51, .1, .22), CFrame.new(worldAim + Vector3.new(math.sin(a) * radius, 0, math.cos(a) * radius)) * CFrame.Angles(0, a, 0), color, .14)
		end
	end

	-- Step 5: a tracking TARGET_DISC / ARC (the server sent LockAt) moves as one model about its centre or caster.
	local tracking = (action.Shape == "TARGET_DISC" or action.Shape == "ARC") and type(action.LockAt) == "number"
		and not action.Locked and type(action.Target) == "table"
	model.WorldPivot = if action.Shape == "ARC" then CFrame.new(worldOrigin) * CFrame.Angles(0, action.Yaw, 0) else CFrame.new(worldAim)
	model.Parent = workspace.ClientVisualEntities
	effects[key] = {
		Shape = action.Shape,
		Origin = worldOrigin,
		AimY = worldAim.Y,
		TrackNetId = if tracking then action.Target.NetId else nil,
		LockAt = if tracking then action.LockAt else nil,
		Model = model,
		EndAt = due,
		Started = action.StartServerTime,
		ReleaseAt = action.StartServerTime + (action.WindupSeconds or (action.ImpactOffsetSeconds * .65)),
		Due = due,
		Radius = action.Radius or 2.4,
		ProgressDisc = progressDisc,
		ProjectileOrb = projectileOrb,
		StartPos = worldOrigin + Vector3.new(0, 3.1, 0),
		EndPos = worldAim + Vector3.new(0, 2.2, 0),
	}
end

-- Places a telegraph for a disc centre (TARGET_DISC) or a point the arc faces (ARC), in world space.
local function pivotTowards(effect: any, point: Vector3)
	if effect.Shape == "ARC" then
		local dx, dz = point.X - effect.Origin.X, point.Z - effect.Origin.Z
		if dx * dx + dz * dz > .0001 then
			effect.Model:PivotTo(CFrame.new(effect.Origin) * CFrame.Angles(0, math.atan2(-dx, -dz), 0))
		end
	else
		effect.Model:PivotTo(CFrame.new(point.X, effect.AimY, point.Z))
	end
end

-- Step 5: the server's LOCK. The telegraph snaps to the final aim and flashes, with a sound: move now.
function Controller.Lock(node: any, action: any, origin: Vector3, now: number)
	local key = tostring(node.NetId) .. ":" .. action.ActionSequence
	local effect = effects[key]
	if not effect or effect.Locked then return end
	effect.Locked = true
	if effect.Shape == "ARC" then
		effect.Model:PivotTo(CFrame.new(effect.Origin) * CFrame.Angles(0, action.Yaw, 0))
	else
		local aim = origin + action.Aim
		effect.Model:PivotTo(CFrame.new(aim.X, effect.AimY, aim.Z))
	end
	if now - action.LockAt > .4 then return end -- a late LOCK snaps without a stale cue
	local tween = game:GetService("TweenService")
	for _, part in effect.Model:GetChildren() do
		if part:IsA("BasePart") then
			local p = part :: BasePart
			local color, alpha = p.Color, p.Transparency
			p.Color, p.Transparency = LOCK_FLASH, math.min(alpha, .05)
			tween:Create(p, TweenInfo.new(.3), { Color = color, Transparency = alpha }):Play()
		end
	end
	local centre = effect.Model:GetPivot().Position
	local size = if effect.Shape == "ARC" then (action.Range or 10) * 2 else math.max(4, (action.Radius or 2) * 2)
	local ring = groundPart(workspace.ClientVisualEntities, Vector3.new(.12, size * .6, size * .6),
		CFrame.new(centre.X, effect.AimY + .05, centre.Z) * CFrame.Angles(0, 0, math.pi / 2), LOCK_FLASH, .1)
	ring.Shape = Enum.PartType.Cylinder
	tween:Create(ring, TweenInfo.new(.25), { Size = Vector3.new(.06, size * 1.1, size * 1.1), Transparency = 1 }):Play()
	game:GetService("Debris"):AddItem(ring, .3)
	emitSfx("TelegraphLock", centre)
end

function Controller.Cancel(node: any)
	if node.EnemyEffectKey then clearEffect(node.EnemyEffectKey) end
	node.EnemyAction = nil
end

function Controller.Contact(node: any, action: any, origin: Vector3, now: number)
	local key = tostring(node.NetId) .. ":" .. action.ActionSequence
	clearEffect(key)
	if now - (action.StartServerTime + action.ImpactOffsetSeconds) > .4 then return end
	local aimPos = origin + action.Aim + Vector3.new(0, .2, 0)
	if not node.AnimFar then
		local kind = Controller.ClassifyAudio(action.EnemyId or getNodeEnemyId(node))
		if action.Shape == "PROJECTILE" then
			emitSfx("VoidBeamDetonation", aimPos, nil, 0.65)
		elseif action.Shape == "SELF_DISC" or action.Shape == "TARGET_DISC" then
			local soundKey = if (action.Radius or 0) >= 10 then "LargeExplosion" else "ExplosiveWaveShock"
			emitSfx(soundKey, aimPos, nil, 0.72)
		elseif kind == "SLIME" then
			emitSfx("SlimeAttackSquish", aimPos, nil, 0.78)
		elseif kind == "CONSTRUCT" or kind == "COLOSSUS" then
			emitSfx("HammerImpact", aimPos, nil, 0.72)
		else
			emitSfx("HitIncoming", aimPos, nil, 0.62)
		end
	end
	local burstColor = if action.Shape == "PROJECTILE" then Color3.fromRGB(190, 145, 255) else Color3.fromRGB(174, 239, 109)
	local p = groundPart(workspace.ClientVisualEntities, Vector3.new(.2, 2, 2), CFrame.new(aimPos) * CFrame.Angles(0, 0, math.pi / 2), burstColor, .25)
	p.Shape = Enum.PartType.Cylinder
	local diameter = math.max(4, (action.Radius or 2) * 2)
	game:GetService("TweenService"):Create(p, TweenInfo.new(.3), { Size = Vector3.new(.1, diameter, diameter), Transparency = 1 }):Play()
	game:GetService("Debris"):AddItem(p, .35)
end

function Controller.Hit(node: any, now: number)
	if node and node.EnemyRig and not node.DeathAt then
		node.HitAt = now
		if not node.AnimFar and node.RootPart and Controller.ClassifyAudio(getNodeEnemyId(node)) == "CONSTRUCT" then
			emitSfx("ConstructStagger", node.RootPart.Position, nil, 0.55)
		end
	end
end

function Controller.Death(node: any, at: number)
	Controller.Cancel(node)
	node.DeathAt = at
	node.DeathEnd = at + 1.6
	if node.RootPart then
		local bb = node.RootPart:FindFirstChild("UnitBillboard")
		if bb and bb:IsA("BillboardGui") then bb.Enabled = false end
	end
	for _, p in node.EnemyRig.Parts do p.CanQuery = false end
end

-- A WARD shield bubble and a ROUSE glow, shown while the snapshot flags say so (Phase D).
local function supportGlow(node: any, rig: any)
	local flags = node.Flags or 0
	local shielded = bit32.band(flags, SHIELD_FLAG) ~= 0 and not node.DeathAt
	local roused = bit32.band(flags, ROUSE_FLAG) ~= 0 and not node.DeathAt
	if (shielded or roused) and not rig.SupportBubble then
		local size = math.max(rig.Spec.Width or 5, rig.Spec.Height or 6) + 2
		local bubble = Instance.new("Part")
		bubble.Name = "SupportBubble"
		bubble.Shape = Enum.PartType.Ball
		bubble.Size = Vector3.new(size, size, size)
		bubble.Material = Enum.Material.ForceField
		bubble.CanCollide, bubble.CanTouch, bubble.CanQuery, bubble.CastShadow = false, false, false, false
		bubble.Massless = true
		bubble.CFrame = rig.Root.CFrame * CFrame.new(0, (rig.Spec.Height or 6) / 2 - (rig.Spec.RootHeight or 3), 0)
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = rig.Root, bubble
		weld.Parent = bubble
		local glow = Instance.new("PointLight")
		glow.Range, glow.Brightness = 10, 1.2
		glow.Parent = bubble
		bubble.Parent = rig.Model
		rig.SupportBubble = bubble
		rig.SupportBubbleLight = glow
	end
	local bubble = rig.SupportBubble
	if bubble then
		bubble.Transparency = if shielded or roused then .35 else 1
		bubble.Color = if shielded then KIT_COLORS.WARD else KIT_COLORS.ROUSE
		local light = rig.SupportBubbleLight
		if light then
			light.Enabled = shielded or roused
			light.Color = bubble.Color
		end
	end
end

-- An affixed Elite (Phase F) stands in a slowly turning crimson-gold ring, so it reads at a distance.
local function affixGlow(node: any, rig: any, now: number)
	local affixed = bit32.band(node.Flags or 0, AFFIX_FLAG) ~= 0 and not node.DeathAt
	if affixed and not rig.AffixRing then
		local radius = math.max(rig.Spec.Width or 5, rig.Spec.Depth or 5) * 0.8 + 1.5
		local ring = Instance.new("Part")
		ring.Name = "AffixRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.15, radius * 2, radius * 2)
		ring.Material = Enum.Material.Neon
		ring.Color = AFFIX_COLOR
		ring.CanCollide, ring.CanTouch, ring.CanQuery, ring.CastShadow = false, false, false, false
		ring.Massless = true
		local weld = Instance.new("WeldConstraint")
		ring.CFrame = rig.Root.CFrame * CFrame.new(0, 0.1 - (rig.Spec.RootHeight or 3), 0) * CFrame.Angles(0, 0, math.pi / 2)
		weld.Part0, weld.Part1 = rig.Root, ring
		weld.Parent = ring
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness = AFFIX_COLOR, 14, 1.6
		light.Parent = ring
		ring.Parent = rig.Model
		rig.AffixRing = ring
		rig.AffixRingLight = light
	end
	if rig.AffixRing then
		rig.AffixRing.Transparency = if affixed then 0.55 + 0.2 * math.sin(now * 3) else 1
		local light = rig.AffixRingLight
		if light then light.Enabled = affixed end
	end
end

function Controller.Step(node: any, dt: number, now: number)
	local rig = node.EnemyRig
	if not rig then return end
	supportGlow(node, rig)
	affixGlow(node, rig, now)
	local anim = rig.Animator
	if not anim then
		anim = EnemyAnimator.new(rig, node.NetId)
		rig.Animator = anim
	end
	local action = node.EnemyAction
	if action and not node.DeathAt and now - action.StartServerTime >= action.ImpactOffsetSeconds + action.RecoverySeconds then
		Controller.Cancel(node)
		action = nil
	end
	local input = rig.AnimInput
	if not input then
		input = {}
		rig.AnimInput = input
	end
	input.Moved = (node.CurrentPos - (rig.LastPos or node.CurrentPos)).Magnitude
	-- Walk/idle follows the snapshot glide speed (EntityRenderer moves enemies at a constant speed between
	-- 5 Hz snapshots), held through the segment plus EnemyAnimator.MOVE_GRACE, so late snapshots do not drop to idle.
	local segStart = node.SegStart
	input.Speed = if segStart and os.clock() - segStart <= (node.SegDuration or 0.2) then node.SegSpeed or 0 else 0
	rig.LastPos = node.CurrentPos
	input.Action = action
	input.HitAt = node.HitAt
	input.DeathAt = node.DeathAt
	input.BornAt = node.BornAt
	input.AwakenSeconds = 2.2
	input.Far = node.AnimFar == true
	anim:Step(now, input)
	if not node.DeathAt and not input.Far and node.CurrentPos then
		local kind = Controller.ClassifyAudio(getNodeEnemyId(node))
		if kind == "CONSTRUCT" or kind == "COLOSSUS" or kind == "BOSS" then
			local state = rigAudioState[rig]
			if not state then
				state = {}
				rigAudioState[rig] = state
			end
			if not state.AwakenPlayed and (now - (node.BornAt or 0)) < 1.2 then
				state.AwakenPlayed = true
				emitSfx(if kind == "CONSTRUCT" then "ConstructAwaken" else "BossAwakenRoar", node.CurrentPos, nil, 0.85)
			end
			if input.Speed > 2 then
				local interval = if kind == "CONSTRUCT" then 0.75 else 1.1
				if now - (state.LastStepAt or 0) >= interval then
					state.LastStepAt = now
					if kind == "CONSTRUCT" then
						emitSfx("ConstructMoveStep", node.CurrentPos, nil, 0.48)
					else
						emitSfx("ColossusFootsteps", node.CurrentPos, nil, 0.65)
					end
				end
			end
		end
	end
	-- Written on transitions only: property writes every frame per mob added up.
	local flashing = node.HitAt ~= nil and now - node.HitAt < .15
	if node.Highlight and node.HitFlashShown ~= flashing then
		node.HitFlashShown = flashing
		if flashing then
			node.Highlight.FillColor = Color3.fromRGB(235, 255, 190)
			node.Highlight.FillTransparency = .45
			node.Highlight.Enabled = true
		else
			node.Highlight.FillTransparency = 1
			node.Highlight.Enabled = false
		end
	end
	if node.DeathAt then
		local alpha = math.clamp((now - node.DeathAt - 1.1) / .5, 0, 1)
		for _, p in rig.Parts do p.Transparency = alpha end
	end
end

function Controller.StepEffects(now: number)
	for key, effect in pairs(effects) do
		if now >= effect.EndAt then
			clearEffect(key)
		else
			if effect.TrackNetId and not effect.Locked and now < effect.LockAt + LOCK_GRACE and targetResolver then
				local at = targetResolver(effect.TrackNetId)
				if at then pivotTowards(effect, at) end
			end
			local total = math.max(.05, effect.Due - effect.Started)
			local progress = math.clamp((now - effect.Started) / total, 0, 1)
			if effect.ProgressDisc then
				local d = math.max(.4, effect.Radius * 2 * progress)
				effect.ProgressDisc.Size = Vector3.new(.09, d, d)
			end
			if effect.ProjectileOrb then
				if now < effect.ReleaseAt then
					local charge = math.clamp((now - effect.Started) / math.max(.05, effect.ReleaseAt - effect.Started), .25, 1)
					local s = 1.3 * charge
					effect.ProjectileOrb.Size = Vector3.new(s, s, s)
					effect.ProjectileOrb.CFrame = CFrame.new(effect.StartPos)
				else
					local flightAlpha = math.clamp((now - effect.ReleaseAt) / math.max(.05, effect.Due - effect.ReleaseAt), 0, 1)
					effect.ProjectileOrb.Size = Vector3.new(1.4, 1.4, 1.4)
					effect.ProjectileOrb.CFrame = CFrame.new(effect.StartPos:Lerp(effect.EndPos, flightAlpha))
				end
			end
		end
	end
end

return Controller
