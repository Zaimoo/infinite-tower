--!strict
-- ReplicatedStorage/Shared/Util/ForgeRevealRules.luau
-- Pure rules for how an Open Forge pedestal rolls and reveals its weapon (GDD §7.4.1).
-- Shared by ForgeRollService (per-slot timing, Buy prompt unlock, roll lock) and
-- ForgePedestalController (colour climb, reveal motion, tier VFX), so both sides agree on timing.
-- No Roblox types or services: the spec suite runs it under the plain Luau CLI.

export type Grade = "COMMON" | "UNCOMMON" | "RARE" | "SUPERIOR" | "LEGENDARY" | "EXALTED" | "MYTHIC"
export type Motion = "STAB" | "TWIN_SPIN" | "DRAW" | "SLAM" | "LEVITATE" | "PAGE_FAN"
export type Variant = "Standard" | "Enhanced" | "Gildforged"

export type Profile = {
	Tier: number,
	Grade: Grade,
	Rank: number, -- 1 (Common) .. 7 (Mythical and above)
	Variant: Variant,
	Motion: Motion,
	SlotSeconds: number, -- manual roll: time this pedestal spends rolling before it reveals
	AutoSlotSeconds: number, -- Forge Auto-Roll: same, kept short
	RevealSeconds: number,
	Burst: number, -- spark count at the reveal
	Rings: number, -- shockwave rings at the reveal
	RingDiameter: number,
	Crack: boolean, -- the rolling core cracks white just before the reveal
	Pillar: boolean, -- light pillar from the pedestal at the reveal
	Embers: boolean, -- ember fountain at the reveal
	GodRays: boolean,
	Crown: boolean, -- orbiting crown ring over the weapon while it rests
	Lightning: boolean,
	RiftFlash: boolean,
	Shards: boolean, -- orbiting crystal shards while it rests
	IdleAura: number, -- 0 = none; else particles/s of the resting aura
	RunicSheen: boolean, -- Enhanced: rune ring + sheen sweep
	Filigree: boolean, -- Gildforged: gold filigree burst + gold glints
	Shake: number, -- camera shake strength for the owner (0..1)
}

local ForgeRevealRules = {}

ForgeRevealRules.MANUAL_SETTLE_SECONDS = 0.30
ForgeRevealRules.AUTO_SETTLE_SECONDS = 0.28
ForgeRevealRules.REDUCED_SLOT_SECONDS = 0.06
ForgeRevealRules.MAX_SLOTS = 6

local GRADES: { Grade } = { "COMMON", "UNCOMMON", "RARE", "SUPERIOR", "LEGENDARY", "EXALTED", "MYTHIC" }
ForgeRevealRules.Grades = table.freeze(table.clone(GRADES))

-- Manual roll seconds per rank. Junk rolls are quicker than before (0.42 s flat); good rolls get suspense.
local SLOT_SECONDS = { 0.34, 0.38, 0.42, 0.56, 0.84, 1.12, 1.40 }
local AUTO_SLOT_SECONDS = { 0.14, 0.14, 0.14, 0.18, 0.26, 0.34, 0.42 }
local REVEAL_SECONDS = { 0.36, 0.36, 0.40, 0.46, 0.58, 0.70, 0.82 }
local BURST = { 14, 18, 24, 32, 44, 56, 72 }
local RINGS = { 1, 1, 1, 1, 2, 2, 3 }
local RING_DIAMETER = { 3.6, 4.0, 4.6, 5.2, 6.4, 7.6, 9.0 }
local IDLE_AURA = { 0, 0, 0, 0, 6, 9, 12 }
local SHAKE = { 0, 0, 0, 0, 0.25, 0.45, 0.70 }

local MOTIONS: { [string]: Motion } = {
	SWORD_SHIELD = "STAB",
	DAGGERS = "TWIN_SPIN",
	BOW = "DRAW",
	AXE = "SLAM",
	STAFF = "LEVITATE",
	TOME = "PAGE_FAN",
}
ForgeRevealRules.Motions = table.freeze(table.clone(MOTIONS))

-- Where in the reveal (0..1) each motion lands its hit: the impact ring, sound and shake fire here.
local IMPACT_AT: { [Motion]: number } = {
	STAB = 0.42,
	TWIN_SPIN = 0.55,
	DRAW = 0.58,
	SLAM = 0.62,
	LEVITATE = 0.70,
	PAGE_FAN = 0.50,
}

local function clampTier(tier: any): number
	local n = tonumber(tier) or 1
	if n ~= n then
		n = 1
	end
	return math.clamp(math.floor(n), 1, 16)
end

-- Launch tiers 1..7 map to ranks 1..7; anything past Mythical rolls as Mythical.
function ForgeRevealRules.Rank(tier: any): number
	return math.min(clampTier(tier), 7)
end

function ForgeRevealRules.Grade(tier: any): Grade
	return GRADES[ForgeRevealRules.Rank(tier)]
end

function ForgeRevealRules.MotionFor(weaponType: any): Motion
	return if type(weaponType) == "string" and MOTIONS[weaponType] then MOTIONS[weaponType] else "LEVITATE"
end

function ForgeRevealRules.ImpactAt(motion: Motion): number
	return IMPACT_AT[motion] or 0.5
end

local function normalizeVariant(variant: any, isHighStat: any): Variant
	if variant == "Gildforged" then
		return "Gildforged"
	end
	if variant == "Enhanced" or isHighStat == true then
		return "Enhanced"
	end
	return "Standard"
end

function ForgeRevealRules.Profile(tier: any, weaponType: any, variant: any?, isHighStat: any?): Profile
	local t = clampTier(tier)
	local rank = ForgeRevealRules.Rank(t)
	local v = normalizeVariant(variant, isHighStat)
	local enhanced = v == "Enhanced"
	local gild = v == "Gildforged"
	return {
		Tier = t,
		Grade = GRADES[rank],
		Rank = rank,
		Variant = v,
		Motion = ForgeRevealRules.MotionFor(weaponType),
		SlotSeconds = SLOT_SECONDS[rank],
		AutoSlotSeconds = AUTO_SLOT_SECONDS[rank],
		RevealSeconds = REVEAL_SECONDS[rank],
		Burst = BURST[rank] + (if gild then 24 elseif enhanced then 8 else 0),
		Rings = RINGS[rank] + (if enhanced or gild then 1 else 0),
		RingDiameter = RING_DIAMETER[rank],
		Crack = rank >= 5,
		Pillar = rank >= 5 or gild,
		Embers = rank >= 5,
		GodRays = rank >= 6,
		Crown = rank >= 6,
		Lightning = rank >= 7,
		RiftFlash = rank >= 7,
		Shards = rank >= 7,
		IdleAura = IDLE_AURA[rank],
		RunicSheen = enhanced,
		Filigree = gild,
		Shake = SHAKE[rank],
	}
end

-- Rolling core colour: climbs one rarity at a time from Common up to the rolled tier, never past it
-- (an upgrade-only climb, like the summon tease). The last 20% of the roll holds the final colour.
function ForgeRevealRules.ClimbTier(targetTier: any, progress: number): number
	local target = clampTier(targetTier)
	if target <= 1 then
		return 1
	end
	local p = math.clamp(if progress ~= progress then 0 else progress, 0, 1)
	local climb = math.clamp(p / 0.8, 0, 1)
	return math.clamp(1 + math.floor(climb * (target - 1) + 1e-6), 1, target)
end

-- Pose offsets for a reveal at progress u (0..1). The weapon ends at rest: Y 0, Tilt 0, Scale 1.
-- Spin is extra yaw on top of the idle spin; Tilt is pitch in radians; Y is studs above the anchor.
export type Pose = { Y: number, Spin: number, Tilt: number, Scale: number }

local function backOut(t: number): number
	local c1 = 1.85
	local c3 = c1 + 1
	local u = t - 1
	return 1 + c3 * u * u * u + c1 * u * u
end

function ForgeRevealRules.MotionPose(motion: Motion, u: number): Pose
	local p = math.clamp(if u ~= u then 1 else u, 0, 1)
	local rest = 1 - p
	if motion == "STAB" then
		-- Falls point-first from above, bites in at the impact, then rights itself.
		local hit = IMPACT_AT.STAB
		if p < hit then
			local f = p / hit
			return { Y = 2.6 * (1 - f * f), Spin = 0, Tilt = math.pi, Scale = 0.6 + 0.4 * f }
		end
		local f = (p - hit) / (1 - hit)
		return { Y = 0, Spin = 0, Tilt = math.pi * (1 - backOut(f)), Scale = 1 }
	elseif motion == "TWIN_SPIN" then
		-- Rises in a fast twin spin that brakes hard.
		return { Y = -1.2 * rest * rest * rest, Spin = 6 * math.pi * rest * rest, Tilt = 0, Scale = math.max(0.05, backOut(p)) }
	elseif motion == "DRAW" then
		-- Rises tilted back like a drawn string, then snaps forward past upright and settles.
		local hit = IMPACT_AT.DRAW
		local tilt = if p < hit then -0.55 * (p / hit) else -0.55 * (1 - backOut((p - hit) / (1 - hit)))
		return { Y = -1.0 * rest * rest, Spin = 0, Tilt = tilt, Scale = math.max(0.05, 0.3 + 0.7 * math.min(1, p / hit)) }
	elseif motion == "SLAM" then
		-- Lifts high, hangs, then slams down onto the pedestal.
		local hit = IMPACT_AT.SLAM
		local apex = 0.45
		if p < apex then
			local f = p / apex
			return { Y = 2.2 * math.sin(f * math.pi * 0.5), Spin = 1.5 * math.pi * (1 - f), Tilt = 0, Scale = 0.5 + 0.5 * f }
		elseif p < hit then
			local f = (p - apex) / (hit - apex)
			return { Y = 2.2 * (1 - f * f), Spin = 0, Tilt = 0, Scale = 1 }
		end
		local f = (p - hit) / (1 - hit)
		return { Y = 0.18 * math.sin(f * math.pi) * (1 - f), Spin = 0, Tilt = 0, Scale = 1 }
	elseif motion == "PAGE_FAN" then
		-- Wobbles up like a book flung open.
		return { Y = -1.1 * rest * rest, Spin = math.pi * rest, Tilt = 0.35 * math.sin(p * math.pi * 3) * rest, Scale = math.max(0.05, backOut(p)) }
	end
	-- LEVITATE: slow, weightless rise with a gentle half-turn.
	local ease = 1 - rest * rest * rest
	return { Y = -1.6 * (1 - ease), Spin = math.pi * rest, Tilt = 0, Scale = math.max(0.05, 0.2 + 0.8 * ease) }
end

-- Forge roll entrance scene (GDD §7.4.1): an Exalted+ (rank 5+) weapon landing on the owner's pedestal gets its own
-- arrival, staged like a hero's summon arrival. Settings > Overview > "Forge Roll Cinematics" turns it off, and Reduce
-- Motion always skips it.
--   GLIMPSE (Exalted): a forge rift tears open over the pedestal, the weapon burns through its silhouette in place,
--                      then strikes its pose.
--   FULL (Legendary+): the rift opens with the weapon as a dark silhouette inside, the weapon descends out of it onto
--                      the pedestal, then strikes its pose (side beams; Mythical+ adds a sky beam).
-- The pose is per weapon type (ForgeRevealRules.PoseFor).
export type Arrival = "GLIMPSE" | "FULL"
export type ArrivalTiming = { In: number, Breach: number, Emerge: number, Pose: number, Out: number }
export type ShowPose = "PLANTED" | "CROSSED" | "DRAWN" | "CLEAVED" | "RAISED" | "OPENED"

ForgeRevealRules.CINEMATIC_MIN_RANK = 5
ForgeRevealRules.CINEMATIC_FULL_RANK = 6
ForgeRevealRules.CINEMATIC_MAX_QUEUE = 3 -- a batch with more Exalted+ pulls than this keeps only the best ones

local ARRIVAL_TIMINGS: { [Arrival]: ArrivalTiming } = {
	GLIMPSE = table.freeze({ In = 0.45, Breach = 0.7, Emerge = 0, Pose = 2.0, Out = 0.5 }),
	FULL = table.freeze({ In = 0.5, Breach = 1.3, Emerge = 1.5, Pose = 2.4, Out = 0.55 }),
}
ForgeRevealRules.ArrivalTimings = table.freeze(table.clone(ARRIVAL_TIMINGS))

local POSES: { [string]: ShowPose } = {
	SWORD_SHIELD = "PLANTED", -- point-down in the pedestal, guard up
	DAGGERS = "CROSSED", -- twin blades crossed in an X
	BOW = "DRAWN", -- upright, string facing the camera
	AXE = "CLEAVED", -- head buried in the pedestal at an angle
	STAFF = "RAISED", -- upright and floating, head high
	TOME = "OPENED", -- floating open, pages to the camera
}

function ForgeRevealRules.WantsCinematic(tier: any, enabled: boolean?, reducedMotion: boolean?, owned: boolean?): boolean
	if enabled == false or reducedMotion == true or owned ~= true then
		return false
	end
	return ForgeRevealRules.Rank(tier) >= ForgeRevealRules.CINEMATIC_MIN_RANK
end

-- The arrival a rolled tier earns (nil below Exalted).
function ForgeRevealRules.CinematicArrival(tier: any): Arrival?
	local rank = ForgeRevealRules.Rank(tier)
	if rank >= ForgeRevealRules.CINEMATIC_FULL_RANK then
		return "FULL"
	elseif rank >= ForgeRevealRules.CINEMATIC_MIN_RANK then
		return "GLIMPSE"
	end
	return nil
end

function ForgeRevealRules.PoseFor(weaponType: any): ShowPose
	return if type(weaponType) == "string" and POSES[weaponType] then POSES[weaponType] else "RAISED"
end

-- Full length of the entrance scene (camera in, breach, emergence, pose, camera out); 0 below Exalted. Better
-- grades hold the pose a little longer.
function ForgeRevealRules.CinematicSeconds(tier: any): number
	local arrival = ForgeRevealRules.CinematicArrival(tier)
	if not arrival then
		return 0
	end
	local t = ARRIVAL_TIMINGS[arrival]
	local extra = if ForgeRevealRules.Rank(tier) >= 7 then 0.5 else 0
	return t.In + t.Breach + t.Emerge + t.Pose + extra + t.Out
end

-- Per-slot roll seconds for a batch: index i is pedestal i's roll time.
function ForgeRevealRules.SlotDurations(tiers: { any }, isAuto: boolean): { number }
	local out = {}
	for i = 1, math.min(#tiers, ForgeRevealRules.MAX_SLOTS) do
		local rank = ForgeRevealRules.Rank(tiers[i])
		out[i] = if isAuto then AUTO_SLOT_SECONDS[rank] else SLOT_SECONDS[rank]
	end
	return out
end

-- Start offsets, end offsets and the batch total (including the settle) for a sequential roll.
-- A pedestal's Buy prompt unlocks at its end offset; the Forge Lever and auto-roll stay locked for the total.
function ForgeRevealRules.Schedule(durations: { number }, isAuto: boolean): ({ number }, { number }, number)
	local starts, ends = {}, {}
	local t = 0
	for i, d in ipairs(durations) do
		starts[i] = t
		t += math.max(0, d)
		ends[i] = t
	end
	local settle = if isAuto then ForgeRevealRules.AUTO_SETTLE_SECONDS else ForgeRevealRules.MANUAL_SETTLE_SECONDS
	if #durations == 0 then
		return starts, ends, settle
	end
	return starts, ends, t + settle
end

-- Attribute encoding for the per-slot durations ("0.34,0.84,0.42"): written on Building_Blacksmith
-- before RollBatchSeq so the client plays the exact server schedule.
function ForgeRevealRules.Encode(durations: { number }): string
	local parts = table.create(#durations)
	for i, d in ipairs(durations) do
		parts[i] = string.format("%.2f", d)
	end
	return table.concat(parts, ",")
end

function ForgeRevealRules.Decode(text: any): { number }
	local out: { number } = {}
	if type(text) ~= "string" then
		return out
	end
	for piece in string.gmatch(text, "[^,]+") do
		local n = tonumber(piece)
		if not n or n ~= n or n < 0 or n > 5 then
			return {}
		end
		table.insert(out, n)
		if #out >= ForgeRevealRules.MAX_SLOTS then
			break
		end
	end
	return out
end

return table.freeze(ForgeRevealRules)
