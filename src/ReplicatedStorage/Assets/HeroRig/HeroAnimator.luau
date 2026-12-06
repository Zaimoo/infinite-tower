--!strict
--!native
-- ReplicatedStorage/Assets/HeroRig/HeroAnimator.luau
-- Client-side clip player for hero rigs (hero-rig-rebuild-plan.md, Phase 4). Drives
-- Motor6D.Transform directly; rigs carry no Animator.
--
--   local animator = HeroAnimator.new(rig, { HeroId = "hero_jenna", WeaponType = "BOW" })
--   animator:SetLocomotion("Move")          -- Idle | Move | Coma | Carry | Sleep | Labor
--   animator:PlayAction("AttackBasic", 0.8) -- AttackBasic | AttackSpecial | AttackSkill | Hit
--   animator.OnMarker = function(name, action) end -- clip markers ("Release", "Nock"), then "End"
--   animator:Step(dt)                       -- every frame
--
-- The locomotion clip loops underneath; an action plays once on top with short fades. While
-- moving, actions only drive the upper body so the legs keep walking. OnMarker fires as the
-- action passes each clip marker, and "End" when the action finishes or is replaced, so a
-- caller can always undo what a marker did (e.g. show the bow arrow again).
--
-- Two-handed weapons (HeroSockets.OFFHAND, the Berserker greataxe): clips pose the welded arm;
-- the other arm is solved here each frame so its hand closes on the weapon's OffhandGrip.

local HeroRigSpec = require(script.Parent:WaitForChild("HeroRigSpec"))
local HeroRigBuilder = require(script.Parent:WaitForChild("HeroRigBuilder"))
local HeroClips = require(script.Parent:WaitForChild("HeroClips"))
local HeroSockets = require(script.Parent:WaitForChild("HeroSockets"))
local HeroBowString = require(script.Parent:WaitForChild("HeroBowString"))

export type Options = { HeroId: string?, WeaponType: string? }

export type Action = {
	Clip: HeroClips.Clip,
	Started: number,
	Duration: number,
	Name: string,
	Fraction: number, -- how far markers have been fired (0..1)
	Data: any?, -- caller data passed to PlayAction (e.g. the server's attack cue)
}

local HeroAnimator = {}
HeroAnimator.__index = HeroAnimator

HeroAnimator.FADE = 0.08 -- action fade in/out, seconds
HeroAnimator.SMOOTHING = 18 -- exponential smoothing rate of Transform writes (state changes)

-- Locomotion states in which the off hand holds a two-handed weapon. In the others (Coma,
-- Carry, Sleep, facility work) the clip owns both arms.
HeroAnimator.OFFHAND_STATES = table.freeze({ Idle = true, Move = true })
-- Where the off-hand elbow points, in UpperTorso space: down, out to its own side, a little back.
local OFFHAND_POLE = { Left = Vector3.new(-0.5, -0.8, 0.35), Right = Vector3.new(0.5, -0.8, 0.35) }

export type HeroAnimator = typeof(setmetatable({} :: {
	Rig: Model,
	Joints: { [string]: Motor6D },
	HeroId: string?,
	WeaponType: string,
	Locomotion: string,
	LocomotionClip: HeroClips.Clip?,
	LocomotionTime: number,
	Action: Action?,
	Clock: number,
	OnMarker: ((name: string, action: Action) -> ())?,
	OffhandWeapon: Instance?, -- the EquippedWeapon the two fields below were read from
	OffhandWeld: Weld?,
	OffhandAttachment: Attachment?,
	Alternations: { [string]: number }, -- per state, how many times it has played (alternate clips)
	BowHeld: boolean, -- the draw hand holds the bowstring this frame (SolveBowDraw -> HeroBowString)
	Halo: { Head: BasePart, Spec: HaloRing, Shards: { BasePart }, Welds: { Weld }, Phases: { number } }?,
}, HeroAnimator))

export type HaloRing = { Center: Vector3, Rx: number, Ry: number, Axis: Vector3, Normal: Vector3 }

local HALO_ORBIT_SPEED = 1.35 -- rad/s (~4.65 s per loop around the halo)
local HALO_SHARD_NAMES = { "HaloShardTop", "HaloShardL", "HaloShardR" }

-- Derives Seraphine's tilted halo ring ellipse in Head-local space from the rest shard positions
-- so both the orbiting shards (Step) and the glowing Beam ring (MirrorHeroFx) share one curve.
function HeroAnimator.HaloRingSpec(pTop: Vector3, pL: Vector3, pR: Vector3): HaloRing
	local rx = math.max(math.abs(pL.X), math.abs(pR.X)) * 1.12
	local center = Vector3.new(0, pTop.Y * 0.94, pTop.Z * 0.36)
	local uVec = Vector3.new(0, pTop.Y * 0.12, pTop.Z * 0.90)
	local ry = uVec.Magnitude
	local axis = if ry > 1e-4 then uVec.Unit else Vector3.zAxis
	local normal = Vector3.xAxis:Cross(axis)
	normal = if normal.Magnitude > 1e-4 then normal.Unit else Vector3.yAxis
	return { Center = center, Rx = rx, Ry = ry, Axis = axis, Normal = normal }
end

-- Local-space CFrame of one halo shard at orbit phase `theta` and bob time `clock`.
function HeroAnimator.HaloOrbitCFrame(spec: HaloRing, theta: number, clock: number?): CFrame
	local cosT, sinT = math.cos(theta), math.sin(theta)
	local bob = math.sin(theta * 2 + (clock or 0)) * 0.03
	local pos = spec.Center + Vector3.xAxis * (spec.Rx * cosT) + spec.Axis * (spec.Ry * sinT) + spec.Normal * bob
	local radial = (Vector3.xAxis * cosT + spec.Axis * sinT).Unit
	local tangent = (-Vector3.xAxis * (spec.Rx * sinT) + spec.Axis * (spec.Ry * cosT)).Unit
	local upAxis = (radial * 0.7 + Vector3.yAxis * 0.5).Unit
	local zAxis = (-tangent):Cross(upAxis).Unit
	local right = upAxis:Cross(zAxis)
	return CFrame.fromMatrix(pos, right, upAxis, zAxis)
end

local function findHaloRig(rig: Model): { Head: BasePart, Spec: HaloRing, Shards: { BasePart }, Welds: { Weld }, Phases: { number } }?
	local head = rig:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return nil
	end
	local shards: { BasePart } = {}
	local welds: { Weld } = {}
	local pos: { Vector3 } = {}
	for i, name in HALO_SHARD_NAMES do
		local part = rig:FindFirstChild(name, true)
		local weld = part and part:FindFirstChild("CostumeWeld")
		if not (part and part:IsA("BasePart") and weld and weld:IsA("Weld") and weld.Part0 == head) then
			return nil
		end
		shards[i] = part
		welds[i] = weld
		pos[i] = (weld.C0 * weld.C1:Inverse()).Position
	end
	local spec = HeroAnimator.HaloRingSpec(pos[1], pos[2], pos[3])
	local base = math.pi * 0.5
	return {
		Head = head,
		Spec = spec,
		Shards = shards,
		Welds = welds,
		Phases = { base, base + math.pi * 2 / 3, base + math.pi * 4 / 3 },
	}
end

local function stepHalo(self: HeroAnimator)
	local halo = self.Halo
	if not halo or self.Locomotion == "Coma" then
		return
	end
	local phaseShift = self.Clock * HALO_ORBIT_SPEED
	for i, weld in halo.Welds do
		local c0 = HeroAnimator.HaloOrbitCFrame(halo.Spec, halo.Phases[i] + phaseShift, phaseShift) * weld.C1
		weld.C0 = c0
		local shard = halo.Shards[i]
		if shard.Anchored then
			shard.CFrame = halo.Head.CFrame * c0 * weld.C1:Inverse()
		end
	end
end

local function toCFrame(rotation: { number }?, offset: { number }?): CFrame
	local r = rotation or { 0, 0, 0 }
	local base = if offset then CFrame.new(offset[1], offset[2], offset[3]) else CFrame.identity
	return base * CFrame.Angles(math.rad(r[1]), math.rad(r[2]), math.rad(r[3]))
end

-- Joint -> CFrame for a clip at normalized time t (0..1), interpolating between keys.
function HeroAnimator.Sample(clip: HeroClips.Clip, t: number): { [string]: CFrame }
	local keys = clip.Keys
	local a, b = keys[1], keys[#keys]
	for i = 1, #keys - 1 do
		if t >= keys[i].T and t <= keys[i + 1].T then
			a, b = keys[i], keys[i + 1]
			break
		end
	end
	local span = b.T - a.T
	local alpha = if span > 0 then math.clamp((t - a.T) / span, 0, 1) else 0
	-- Ease in and out between keys, unless the key asks to be approached at a steady rate.
	if not b.Linear then
		alpha = alpha * alpha * (3 - 2 * alpha)
	end

	local result: { [string]: CFrame } = {}
	local joints: { [string]: boolean } = {}
	for joint in a.Pose do joints[joint] = true end
	for joint in b.Pose do joints[joint] = true end
	joints.RootOffset = nil
	for joint in joints do
		local fromOffset = if joint == "Root" then a.Pose.RootOffset else nil
		local toOffset = if joint == "Root" then b.Pose.RootOffset else nil
		result[joint] = toCFrame(a.Pose[joint], fromOffset):Lerp(toCFrame(b.Pose[joint], toOffset), alpha)
	end
	-- A RootOffset without a Root rotation still moves the root.
	if not result.Root and (a.Pose.RootOffset or b.Pose.RootOffset) then
		result.Root = toCFrame(nil, a.Pose.RootOffset):Lerp(toCFrame(nil, b.Pose.RootOffset), alpha)
	end
	return result
end

function HeroAnimator.new(rig: Model, options: Options?): HeroAnimator
	local opts = options or {}
	local self = setmetatable({
		Rig = rig,
		Joints = HeroRigBuilder.GetJoints(rig),
		HeroId = opts.HeroId or (rig:GetAttribute("HeroId") :: string?),
		WeaponType = opts.WeaponType or (rig:GetAttribute("EquippedWeaponType") :: string?) or "UNARMED",
		Locomotion = "Idle",
		LocomotionClip = nil :: HeroClips.Clip?,
		LocomotionTime = 0,
		Action = nil :: Action?,
		Clock = 0,
		OnMarker = nil :: ((name: string, action: Action) -> ())?,
		OffhandWeapon = nil :: Instance?,
		OffhandWeld = nil :: Weld?,
		OffhandAttachment = nil :: Attachment?,
		Alternations = {} :: { [string]: number },
		BowHeld = false,
		Halo = findHaloRig(rig),
	}, HeroAnimator)
	self.LocomotionClip = HeroClips.Get(self.HeroId, self.WeaponType, "Idle")
	return self
end

function HeroAnimator.SetWeaponType(self: HeroAnimator, weaponType: string?)
	self.WeaponType = weaponType or "UNARMED"
	self.LocomotionClip = HeroClips.Get(self.HeroId, self.WeaponType, self.Locomotion)
end

function HeroAnimator.SetLocomotion(self: HeroAnimator, state: string)
	if state == self.Locomotion then
		return
	end
	assert(HeroClips.LOCOMOTION_STATES[state], `HeroAnimator: {state} is not a locomotion state`)
	self.Locomotion = state
	self.LocomotionClip = HeroClips.Get(self.HeroId, self.WeaponType, state)
	self.LocomotionTime = 0
end

local function fire(self: HeroAnimator, name: string, action: Action)
	local callback = self.OnMarker
	if callback then
		callback(name, action)
	end
end

-- Plays an action once. Duration defaults to the clip's own length (attacks are passed the
-- server's cast time so the swing lines up with the hit). startOffset starts the clip that many
-- seconds in, for a cue that arrived late; markers before that point are skipped.
function HeroAnimator.PlayAction(self: HeroAnimator, state: string, duration: number?, startOffset: number?, data: any?)
	local clip = HeroClips.Get(self.HeroId, self.WeaponType, state)
	-- A hero with an alternate clip for the state plays the two in turn (Rook's forehand and
	-- backhand). The rig's BasicSwing attribute (1 or 2) tells the attack VFX which one played.
	local alternate = HeroClips.Alternate(self.HeroId, self.WeaponType, state)
	if alternate then
		self.Alternations[state] = (self.Alternations[state] or 0) + 1
		local second = self.Alternations[state] % 2 == 0
		if second then
			clip = alternate
		end
		if state == "AttackBasic" then
			self.Rig:SetAttribute("BasicSwing", if second then 2 else 1)
		end
	end
	if not clip then
		return
	end
	local length = math.max(0.1, duration or clip.Duration)
	local offset = math.clamp(startOffset or 0, 0, length)
	local previous = self.Action
	self.Action = {
		Clip = clip,
		Started = self.Clock - offset,
		Duration = length,
		Name = state,
		Fraction = offset / length,
		Data = data,
	}
	if previous then
		fire(self, "End", previous)
	end
end

local function jointCFrame(motor: Motor6D, transform: CFrame?): CFrame
	return motor.C0 * (transform or CFrame.identity) * motor.C1:Inverse()
end

-- Two-bone arm solve in UpperTorso space: the shoulder and elbow Transforms that put the hand's
-- grip attachment on `target`, with the elbow swung towards `pole`. A target out of reach
-- leaves the arm stretched towards it. Nil when the arm is degenerate.
local function solveArm(shoulder: Motor6D, elbow: Motor6D, wrist: Motor6D, gripAttachment: Attachment, target: Vector3, pole: Vector3): (CFrame?, CFrame?)
	-- Arm segments hang down -Y at rest: shoulder -> elbow, then elbow -> grip with a straight wrist.
	local upper = (elbow.C0.Position - shoulder.C1.Position).Magnitude
	local lower = ((wrist.C0.Position - elbow.C1.Position) + (gripAttachment.Position - wrist.C1.Position)).Magnitude
	local reach = target - shoulder.C0.Position
	if upper < 1e-3 or lower < 1e-3 or reach.Magnitude < 1e-3 then
		return nil, nil
	end
	local distance = math.clamp(reach.Magnitude, math.abs(upper - lower) + 0.02, upper + lower - 0.02)
	local direction = reach.Unit
	local flex = math.pi - math.acos(math.clamp((upper * upper + lower * lower - distance * distance) / (2 * upper * lower), -1, 1))

	-- The bent arm in its own frame, then the rotation carrying it onto the target with the
	-- elbow swung towards the pole.
	local gripLocal = Vector3.new(0, -upper - lower * math.cos(flex), -lower * math.sin(flex)).Unit
	local elbowLocal = Vector3.new(0, -upper, 0)
	local bendLocal = elbowLocal - gripLocal * elbowLocal:Dot(gripLocal)
	bendLocal = if bendLocal.Magnitude > 1e-4 then bendLocal.Unit else Vector3.zAxis
	local bend = pole - direction * pole:Dot(direction)
	if bend.Magnitude < 1e-3 then
		bend = Vector3.zAxis - direction * direction.Z
	end
	bend = bend.Unit
	local shoulderRotation = CFrame.fromMatrix(Vector3.zero, direction, bend, direction:Cross(bend))
		* CFrame.fromMatrix(Vector3.zero, gripLocal, bendLocal, gripLocal:Cross(bendLocal)):Inverse()
	return shoulderRotation, CFrame.Angles(flex, 0, 0)
end

-- Two-bone solve for the hand that is not welded to a two-handed weapon. Works in UpperTorso
-- space (both shoulders hang off it): follows the welded arm's pose down to the weapon, finds
-- the weapon's off-hand grip, then overwrites that arm's shoulder, elbow and wrist in `pose`
-- so its grip attachment lands there. A grip out of reach leaves the arm stretched towards it.
function HeroAnimator.SolveOffhand(self: HeroAnimator, pose: { [string]: CFrame })
	local offhand = HeroSockets.OFFHAND[self.WeaponType]
	if not offhand or not HeroAnimator.OFFHAND_STATES[self.Locomotion] then
		return
	end
	if not self.Action or self.Action.Name == "Hit" then
		local grip = HeroSockets.GripFor(self.HeroId, self.WeaponType, nil)
		if grip and grip.OneHandCarry then
			return
		end
	end
	local weapon = self.Rig:FindFirstChild(HeroSockets.EQUIPPED_NAME)
	if weapon ~= self.OffhandWeapon then
		self.OffhandWeapon = weapon
		self.OffhandWeld, self.OffhandAttachment = nil, nil
		local primary = if weapon and weapon:IsA("Model") then weapon.PrimaryPart else nil
		if primary then
			local weld = primary:FindFirstChild(HeroSockets.WELD_PREFIX .. "Grip")
			local attachment = primary:FindFirstChild(offhand.WeaponAttachment)
			if weld and weld:IsA("Weld") and attachment and attachment:IsA("Attachment") then
				self.OffhandWeld, self.OffhandAttachment = weld, attachment
			end
		end
	end
	local weld, attachment = self.OffhandWeld, self.OffhandAttachment
	if not weld or not attachment then
		return
	end

	local side = offhand.Side
	local main = if side == "Left" then "Right" else "Left"
	local joints = self.Joints
	local mainShoulder, mainElbow, mainWrist = joints[main .. "Shoulder"], joints[main .. "Elbow"], joints[main .. "Wrist"]
	local shoulder, elbow, wrist = joints[side .. "Shoulder"], joints[side .. "Elbow"], joints[side .. "Wrist"]
	local hand = wrist and wrist.Part1
	local gripAttachment = hand and hand:FindFirstChild(side .. "GripAttachment")
	if not (mainShoulder and mainElbow and mainWrist and shoulder and elbow and wrist and gripAttachment and gripAttachment:IsA("Attachment")) then
		return
	end

	-- Welded hand -> weapon handle -> off-hand grip, all in UpperTorso space.
	local mainHand = jointCFrame(mainShoulder, pose[main .. "Shoulder"])
		* jointCFrame(mainElbow, pose[main .. "Elbow"])
		* jointCFrame(mainWrist, pose[main .. "Wrist"])
	local target = mainHand * weld.C0 * weld.C1:Inverse() * attachment.CFrame

	local shoulderRotation, elbowRotation = solveArm(shoulder, elbow, wrist, gripAttachment, target.Position, OFFHAND_POLE[side])
	if not shoulderRotation or not elbowRotation then
		return
	end

	-- Roll the fist about the forearm so its knuckle line (hand -Z) follows the haft.
	local haft = (shoulderRotation * elbowRotation):VectorToObjectSpace(target.UpVector)
	local roll = if math.abs(haft.X) + math.abs(haft.Z) > 1e-3 then math.atan2(-haft.X, -haft.Z) else 0

	pose[side .. "Shoulder"] = shoulderRotation
	pose[side .. "Elbow"] = elbowRotation
	pose[side .. "Wrist"] = CFrame.Angles(0, roll, 0)
end

-- The bow draw (docs/hero-creation-pipeline.md §7): during a bow attack the draw hand takes the
-- string, pulls it back along the arrow to an anchor under the chin and lets go at the Release.
-- It works on any bow clip whatever its stance: the bow arm's keyed pose places the bow, and the
-- right arm is solved onto the string from there. Over the last BOW_REACH of the way to the clip's
-- Draw Set the hand blends from its keyed pose onto the resting string (earlier keys, such as a
-- gather, play as keyed); Set -> Full pulls it back (as far as the anchor's place along the arrow,
-- never deeper than the bow allows); after the Release the keyed follow-through takes the hand
-- back over BOW_LET_GO of the clip. Sets self.BowHeld (Set to Release) for HeroBowString.
local BOW_REACH = 0.4
local BOW_LET_GO = 0.08
-- Under the chin, a touch to the draw side: Head space, as fractions of the head's size. A clip's
-- Draw.Anchor replaces it (a higher anchor at the cheek, a deeper one past the jaw).
local BOW_ANCHOR = Vector3.new(0.08, -0.4, -0.42)
-- Where the draw elbow points, added to "behind along the arrow": out to its side and up a little.
local BOW_ELBOW_POLE = Vector3.new(0.35, 0.25, 0)

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function HeroAnimator.SolveBowDraw(self: HeroAnimator, pose: { [string]: CFrame })
	self.BowHeld = false
	local action = self.Action
	if self.WeaponType ~= "BOW" or not action or string.sub(action.Name, 1, 6) ~= "Attack" then
		return
	end
	local set, full, release = HeroClips.DrawTiming(action.Clip)
	local t = math.clamp((self.Clock - action.Started) / action.Duration, 0, 1)
	local reachFrom = set * (1 - BOW_REACH)
	local weight = if t < set then smooth((t - reachFrom) / (set - reachFrom))
		elseif t <= release then 1
		else 1 - smooth((t - release) / BOW_LET_GO)
	if weight <= 0 then
		return
	end
	local draw = if t < set then 0 else smooth((t - set) / math.max(full - set, 1e-3))

	local weapon = self.Rig:FindFirstChild(HeroSockets.EQUIPPED_NAME)
	local geometry = HeroBowString.Geometry(weapon)
	local primary = if weapon and weapon:IsA("Model") then weapon.PrimaryPart else nil
	local weld = primary and primary:FindFirstChild(HeroSockets.WELD_PREFIX .. "Grip")
	local joints = self.Joints
	local neck = joints.Neck
	local lShoulder, lElbow, lWrist = joints.LeftShoulder, joints.LeftElbow, joints.LeftWrist
	local shoulder, elbow, wrist = joints.RightShoulder, joints.RightElbow, joints.RightWrist
	local hand = wrist and wrist.Part1
	local gripAttachment = hand and hand:FindFirstChild("RightGripAttachment")
	if not (geometry and weld and weld:IsA("Weld") and neck and lShoulder and lElbow and lWrist and shoulder and elbow and wrist) then
		return
	end
	if not (gripAttachment and gripAttachment:IsA("Attachment")) then
		return
	end

	-- The bow handle and the anchor in UpperTorso space, from this frame's pose.
	local bowHand = jointCFrame(lShoulder, pose.LeftShoulder) * jointCFrame(lElbow, pose.LeftElbow) * jointCFrame(lWrist, pose.LeftWrist)
	local handle = bowHand * weld.C0 * weld.C1:Inverse()
	local head = neck.Part1
	local headSize = if head and head:IsA("BasePart") then head.Size else Vector3.one
	local drawSpec = action.Clip.Draw
	local anchorSpec = drawSpec and drawSpec.Anchor
	local anchorFraction = if anchorSpec then Vector3.new(anchorSpec[1], anchorSpec[2], anchorSpec[3]) else BOW_ANCHOR
	local anchor = jointCFrame(neck, pose.Neck) * (anchorFraction * headSize)
	local stringRest = handle * geometry.StringRestH
	local arrow = handle:VectorToWorldSpace(geometry.ArrowH)

	-- Full draw brings the string back level with the anchor, measured along the arrow.
	local fullPull = math.clamp((stringRest - anchor):Dot(arrow), 0, geometry.MaxPull)
	local target = stringRest - arrow * (fullPull * draw)
	local shoulderRotation, elbowRotation = solveArm(shoulder, elbow, wrist, gripAttachment, target, -arrow + BOW_ELBOW_POLE)
	if not shoulderRotation or not elbowRotation then
		return
	end
	pose.RightShoulder = (pose.RightShoulder or CFrame.identity):Lerp(shoulderRotation, weight)
	pose.RightElbow = (pose.RightElbow or CFrame.identity):Lerp(elbowRotation, weight)
	pose.RightWrist = (pose.RightWrist or CFrame.identity):Lerp(CFrame.identity, weight)
	self.BowHeld = t >= set and t <= release
end

-- Target pose for this frame (joint -> Transform), without smoothing. Exposed for tests.
function HeroAnimator.Evaluate(self: HeroAnimator): { [string]: CFrame }
	local pose: { [string]: CFrame } = {}
	local loco = self.LocomotionClip
	if loco then
		local t = if loco.Looped then (self.LocomotionTime / loco.Duration) % 1 else math.clamp(self.LocomotionTime / loco.Duration, 0, 1)
		pose = HeroAnimator.Sample(loco, t)
	end

	local action = self.Action
	if action then
		local elapsed = self.Clock - action.Started
		local t = math.clamp(elapsed / action.Duration, 0, 1)
		local weight = math.min(1, elapsed / HeroAnimator.FADE, (action.Duration - elapsed) / HeroAnimator.FADE)
		weight = math.clamp(weight, 0, 1)
		local actionPose = HeroAnimator.Sample(action.Clip, t)
		local upperOnly = self.Locomotion == "Move"
		for joint in self.Joints do
			if upperOnly and not HeroClips.UPPER_BODY[joint] then
				continue
			end
			local base = pose[joint] or CFrame.identity
			local target = actionPose[joint] or CFrame.identity
			pose[joint] = base:Lerp(target, weight)
		end
	end
	HeroAnimator.SolveOffhand(self, pose)
	HeroAnimator.SolveBowDraw(self, pose)
	return pose
end

function HeroAnimator.Step(self: HeroAnimator, dt: number, moveSpeedScale: number?)
	self.Clock += dt
	local locoScale = if self.Locomotion == "Move" then math.clamp(moveSpeedScale or 1.0, 0.5, 2.2) else 1.0
	self.LocomotionTime += dt * locoScale
	local action = self.Action
	if action then
		local elapsed = self.Clock - action.Started
		local t = math.clamp(elapsed / action.Duration, 0, 1)
		local from = action.Fraction
		action.Fraction = t
		for _, name in HeroClips.MarkersBetween(action.Clip, from, t) do
			fire(self, name, action)
		end
		if elapsed >= action.Duration and self.Action == action then
			self.Action = nil
			fire(self, "End", action)
		end
	end
	local pose = self:Evaluate()
	local alpha = 1 - math.exp(-HeroAnimator.SMOOTHING * dt)
	for joint, motor in self.Joints do
		motor.Transform = motor.Transform:Lerp(pose[joint] or CFrame.identity, alpha)
	end
	stepHalo(self)
	if self.WeaponType == "BOW" then
		HeroBowString.Step(self.Rig, self.Rig:FindFirstChild(HeroSockets.EQUIPPED_NAME), self.BowHeld, self.Clock)
	end
end

-- Applies a pose immediately with no smoothing (rigs in the simulated world).
function HeroAnimator.ApplyPose(self: HeroAnimator, pose: { [string]: CFrame })
	for joint, motor in self.Joints do
		motor.Transform = pose[joint] or CFrame.identity
	end
end

-- Poses a rig whose parts are all anchored, such as a clone in a ViewportFrame where joints
-- are never simulated: writes part CFrames down the joint chain, then moves every part held
-- by a Weld (costume pieces, socketed weapon handles) after its Part0.
-- Welds per rig, in descendant order, cached so per-frame callers (FacilityPanel dioramas) do not
-- walk the whole rig every frame. Any descendant added or removed drops the cache.
local staticPoseWelds: { [Model]: { Weld } } = setmetatable({}, { __mode = "k" }) :: any
local function weldsOf(rig: Model): { Weld }
	local cached = staticPoseWelds[rig]
	if cached then return cached end
	local list: { Weld } = {}
	for _, weld in rig:GetDescendants() do
		if weld:IsA("Weld") then table.insert(list, weld) end
	end
	staticPoseWelds[rig] = list
	local connections: { RBXScriptConnection } = {}
	local function invalidate()
		staticPoseWelds[rig] = nil
		for _, c in connections do c:Disconnect() end
	end
	table.insert(connections, rig.DescendantAdded:Connect(invalidate))
	table.insert(connections, rig.DescendantRemoving:Connect(invalidate))
	return list
end

function HeroAnimator.ApplyStaticPose(rig: Model, pose: { [string]: CFrame })
	local joints = HeroRigBuilder.GetJoints(rig)
	for _, spec in HeroRigSpec.JOINTS do
		local motor = joints[spec.Name]
		if motor and motor.Part0 and motor.Part1 then
			motor.Part1.CFrame = motor.Part0.CFrame * motor.C0 * (pose[spec.Name] or CFrame.identity) * motor.C1:Inverse()
		end
	end
	for _, weld in weldsOf(rig) do
		if weld.Part0 and weld.Part1 then
			weld.Part1.CFrame = weld.Part0.CFrame * weld.C0 * weld.C1:Inverse()
		end
	end
end

return HeroAnimator
