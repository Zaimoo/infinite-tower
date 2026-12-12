--!strict
-- ReplicatedStorage/Assets/CombatVfx/SkillVfx.luau
-- Plays a hero attack's visuals from its HERO_CUE (docs/projectile-skill-vfx-plan.md, section 6).
-- EntityRenderer calls Play at the attack clip's Release marker. Impacts land at the cue's
-- release + travel time, the server time at which the server applies the hit, so effects and
-- damage numbers arrive together. The tier recipe's Style (SkillVfxCatalog) picks the player.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArchetypeCombatSkills = require(Shared:WaitForChild("Config"):WaitForChild("ArchetypeCombatSkills"))
local SkillVfxCatalog = require(Shared:WaitForChild("Config"):WaitForChild("SkillVfxCatalog"))
local HeroActionTiming = require(Shared:WaitForChild("Util"):WaitForChild("HeroActionTiming"))
local VfxMath = require(script.Parent:WaitForChild("VfxMath"))
local VfxPool = require(script.Parent:WaitForChild("VfxPool"))
local VfxPrimitives = require(script.Parent:WaitForChild("VfxPrimitives"))
local ProjectileVfx = require(script.Parent:WaitForChild("ProjectileVfx"))
local MirrorClones = require(script.Parent:WaitForChild("MirrorClones"))
local HeroClips = require(script.Parent.Parent:WaitForChild("HeroRig"):WaitForChild("HeroClips"))
local HeroAnimator = require(script.Parent.Parent:WaitForChild("HeroRig"):WaitForChild("HeroAnimator"))

local SkillVfx = {}

local TIERS = table.freeze({ "BASIC", "SPECIAL", "SKILL" })
local RAIN_FALL_SECONDS = 0.28
local SIGIL_LINGER = 0.45
-- Melee blows land on their release frame, which is when Play runs; accept a cue this late.
local LATE_GRACE = 0.2
-- Secondary hits (chains, splash) reach the client a moment after the impact.
local HIT_LOOKUP_DELAY = 0.2
-- Size of every crescent slash, on top of the recipe's Scale (one knob for all melee cuts).
local SLASH_SIZE = 1.7

export type PlayArgs = {
	HeroId: string?,
	WeaponType: string?,
	Cue: any, -- TowerProtocol.DecodeHeroCue result
	Origin: Vector3, -- where a projectile leaves the weapon (the bow's Nock, else the chest)
	-- Live position of a named cast point (a recipe's Origin, e.g. "LEFT_HAND"), or nil when
	-- the rig has none; the effect then uses Origin.
	OriginOf: ((name: string) -> Vector3?)?,
	Target: () -> Vector3, -- live target body centre, or the cue's aim when the target is gone
	-- Ground-level positions (the server's entity positions are at the feet, like Cue.Aim):
	Self: (() -> Vector3)?, -- the attacker's feet
	Allies: (() -> { Vector3 })?, -- the attacker's squad (healing effects)
	-- Positions the server reported hits ("HIT") or heals ("HEAL") at, near `center`, since `since`.
	RecentHits: ((kind: string, center: Vector3, radius: number, since: number) -> { Vector3 })?,
	-- TWIN: live body centre of the second target the server picked when the attack started
	-- (its TWIN_MARK), or nil when there is none.
	Twin: (() -> Vector3?)?,
	-- The attacker's rendered rig (SHATTERDANCE copies it into mirror clones), when available.
	Rig: Model?,
	-- Positions of the enemies currently drawn within `radius` of `center` (LOOKING_GLASS marks
	-- the taunted ones). Cosmetic: the server decides who is taunted.
	Enemies: ((center: Vector3, radius: number) -> { Vector3 })?,
	-- Draws the attacker at `position` (ground level) facing `yaw` between server times `from`
	-- and `to` (MIRROR_STEP's blink). Cosmetic: the server position is unchanged.
	Blink: ((position: Vector3, yaw: number, from: number, to: number) -> ())?,
	Now: number, -- server time
	Shake: ((magnitude: number) -> ())?, -- set only for the local player's own heroes
	Sfx: ((soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?) -> ())?,
}

type Recipe = SkillVfxCatalog.TierRecipe
type Palette = SkillVfxCatalog.Palette
type Context = {
	Pool: VfxPool.VfxPool,
	Args: PlayArgs,
	Recipe: Recipe,
	Palette: Palette,
	StartAt: number, -- when the effect may begin (release, or now if that has passed)
	ArriveAt: number, -- server impact time
}

type Projectile = {
	Kind: string,
	Build: () -> Model,
	Prepare: (Model) -> (),
}

local function projectile(recipe: Recipe, palette: Palette, scale: number?): Projectile
	local kind = recipe.Projectile or "ARROW"
	local key, build = ProjectileVfx.Key(kind, scale or recipe.Scale)
	return {
		Kind = key,
		Build = build,
		Prepare = function(model: Model)
			ProjectileVfx.Paint(model, kind, palette, recipe.Trail)
		end,
	}
end

local function fly(pool: VfxPool.VfxPool, body: Projectile, from: Vector3, to: () -> Vector3, startAt: number, endAt: number, lift: number, onArrive: ((Vector3) -> ())?)
	VfxPrimitives.Flight(pool, {
		Kind = body.Kind,
		Build = body.Build,
		Prepare = body.Prepare,
		From = from,
		To = to,
		StartAt = startAt,
		EndAt = endAt,
		Lift = lift,
		OnArrive = onArrive,
	})
end

local function fixed(point: Vector3): () -> Vector3
	return function(): Vector3
		return point
	end
end

-- Body height above a ground-level position.
local function chest(point: Vector3): Vector3
	return point + Vector3.new(0, 2, 0)
end

-- Horizontal direction from the attacker to the target (the way the blow travels).
local function heading(ctx: Context): Vector3
	local from = if ctx.Args.Self then ctx.Args.Self() else ctx.Args.Origin
	local delta = ctx.Args.Cue.Aim - from
	local flat = Vector3.new(delta.X, 0, delta.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
end

-- A slash frame on the target, facing back at the attacker and rolled for a diagonal cut.
local function slashFrame(ctx: Context, at: Vector3, roll: number): CFrame
	return CFrame.lookAt(at, at - heading(ctx)) * CFrame.Angles(0, 0, math.rad(roll))
end

local function shake(ctx: Context, at: number)
	local callback = ctx.Args.Shake
	local magnitude = ctx.Recipe.Shake
	if callback and magnitude then
		VfxPrimitives.At(ctx.Pool, at, function()
			callback(magnitude)
		end)
	end
end

-- Runs `fn` with the server's reported hit positions once they have arrived.
local function afterHits(ctx: Context, kind: string, center: () -> Vector3, radius: number, fn: ({ Vector3 }) -> ())
	local lookup = ctx.Args.RecentHits
	if not lookup then
		return
	end
	local since = ctx.ArriveAt - 0.1
	VfxPrimitives.At(ctx.Pool, ctx.ArriveAt + HIT_LOOKUP_DELAY, function()
		fn(lookup(kind, center(), radius, since))
	end)
end

-- Where this recipe's projectile leaves the hero: its named Origin if the rig has one, else
-- the default (the bow's nock, else the chest).
local function originOf(args: PlayArgs, recipe: Recipe): Vector3
	local name = recipe.Origin
	if name and name ~= "CHEST" and args.OriginOf then
		local point = args.OriginOf(name)
		if point then
			return point
		end
	end
	return args.Origin
end

-- Hit layers (A8 step 5) ---------------------------------------------------------------------
-- The shared styles land in layers rather than one burst: a coloured burst, a white core flash
-- and a glint, plus sparks and a ground shockwave as the tier goes up. `weight`: 1 a Basic (kept
-- light: it plays on every attack), 2 a Special, 3 a Skill.
local function pop(pool: VfxPool.VfxPool, palette: Palette, point: Vector3, size: number, at: number, weight: number)
	VfxPrimitives.Burst(pool, point, palette.Primary, size * 1.15, at, 0.2 + 0.06 * weight)
	VfxPrimitives.Burst(pool, point, palette.Core, size * 0.55, at, 0.12)
	VfxPrimitives.Flare(pool, fixed(point), size * (1.1 + 0.35 * weight), palette.Secondary, at, 0.14 + 0.06 * weight)
	if weight >= 2 then
		VfxPrimitives.Motes(pool, point, palette.Secondary, at, 2 + 2 * weight, 0.5)
	end
end

-- A shockwave rolling out along the ground from `ground` (a ground-level point). A Skill adds a
-- second, inner ring a beat later and a flash on the floor.
local function shockwave(pool: VfxPool.VfxPool, palette: Palette, ground: Vector3, radius: number, at: number, weight: number)
	VfxPrimitives.Ring(pool, { Center = ground, From = 0.5, To = radius, Color = palette.Primary, StartAt = at, EndAt = at + 0.32 + 0.06 * weight, Width = 0.4 + 0.25 * weight })
	if weight >= 3 then
		VfxPrimitives.Ring(pool, { Center = ground, From = 0.3, To = radius * 0.6, Color = palette.Secondary, StartAt = at + 0.08, EndAt = at + 0.5, Width = 0.5 })
		VfxPrimitives.Disc(pool, { CFrame = CFrame.new(ground + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.45, Color = palette.Core, StartAt = at, EndAt = at + 0.3, Grow = 0.3, Transparency = 0.45 })
	end
end

-- Basic -------------------------------------------------------------------------------------

local IMPLODE_SECONDS = 0.14

-- SHOT / BOLT: one projectile to the target, bursting on arrival. ImpactStyle IMPLODE swallows
-- the hit instead: a pinpoint flash, a sphere collapsing onto it, then a small burst.
local function playProjectile(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local from = originOf(args, recipe)
	local impact = recipe.Impact or 1.6
	-- A small flash where it leaves the weapon.
	VfxPrimitives.Burst(pool, from, palette.Core, math.max(0.5, impact * 0.35), ctx.StartAt, 0.1)
	fly(pool, projectile(recipe, palette), from, args.Target, ctx.StartAt, ctx.ArriveAt, VfxMath.ArcLift(from, args.Cue.Aim, recipe.Arc), function(at: Vector3)
		if recipe.ImpactStyle == "IMPLODE" then
			VfxPrimitives.Burst(pool, at, palette.Core, impact * 0.35, ctx.ArriveAt, 0.08)
			VfxPrimitives.Implode(pool, at, palette.Primary, impact * 1.3, ctx.ArriveAt, IMPLODE_SECONDS)
			VfxPrimitives.Burst(pool, at, palette.Core, impact, ctx.ArriveAt + IMPLODE_SECONDS, 0.15)
		else
			pop(pool, palette, at, impact, ctx.ArriveAt, 1)
		end
	end)
end

-- SLASH: a crescent across the target as the blow lands.
local function playSlash(ctx: Context)
	local pool, palette = ctx.Pool, ctx.Palette
	local at = ctx.Args.Target()
	local scale = ctx.Recipe.Scale or 1
	local roll = if ctx.Args.Cue.NetId % 2 == 0 then 25 else -25
	local frame = slashFrame(ctx, at, roll)
	-- The cut, a wider afterimage a beat behind it, and the hit.
	VfxPrimitives.SlashArc(pool, frame, 2.2 * scale * SLASH_SIZE, palette.Primary, ctx.ArriveAt)
	VfxPrimitives.SlashArc(pool, frame * CFrame.new(0, 0, 0.2), 2.5 * scale * SLASH_SIZE, palette.Secondary, ctx.ArriveAt + 0.03, 0.3)
	pop(pool, palette, at, ctx.Recipe.Impact or 1.4, ctx.ArriveAt + 0.04, 1)
end

-- Special -----------------------------------------------------------------------------------

-- VOLLEY: the centre arrow hits the target and carries on (pierce); the others fan out past it.
local function playVolley(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local cue = args.Cue
	local origin = args.Origin
	local startAt, arriveAt = ctx.StartAt, ctx.ArriveAt
	local body = projectile(recipe, palette)
	local flightTime = math.max(0.05, arriveAt - startAt)
	local distance = math.max(1, VfxMath.Distance(origin, cue.Aim))
	local speed = distance / flightTime
	local pierce = recipe.Pierce or 0
	local impact = recipe.Impact or 2.4

	-- The bow cracks: a ring and a flash at the string.
	VfxPrimitives.FlightRing(pool, origin, cue.Aim - origin, 0.9 * (recipe.Scale or 1), palette.Secondary, startAt)
	VfxPrimitives.Burst(pool, origin, palette.Core, 1.2, startAt, 0.12)
	fly(pool, body, origin, args.Target, startAt, arriveAt, VfxMath.ArcLift(origin, cue.Aim, recipe.Arc), function(at: Vector3)
		pop(pool, palette, at, impact, arriveAt, 2)
		shockwave(pool, palette, cue.Aim, impact * 1.6, arriveAt, 2)
		if pierce > 0 then
			local exit = VfxMath.Extend(origin, at, pierce)
			fly(pool, body, at, fixed(exit), arriveAt, arriveAt + pierce / speed, 0, nil)
		end
	end)

	if recipe.Rings then
		local direction = cue.Aim - origin
		for _, f in { 0.3, 0.6, 0.9 } do
			VfxPrimitives.FlightRing(pool, VfxMath.Lerp(origin, cue.Aim, f), direction, 0.55 * (recipe.Scale or 1), palette.Secondary, startAt + f * flightTime)
		end
	end

	local count = recipe.Count or 1
	local spread = recipe.Spread or 6
	local sideEnd = startAt + flightTime * (distance + pierce) / distance
	for i = 1, count - 1 do
		local side = if i % 2 == 1 then 1 else -1
		local degrees = side * spread * math.ceil(i / 2)
		local tip = VfxMath.Fan(origin, cue.Aim, degrees, pierce)
		fly(pool, projectile(recipe, palette, (recipe.Scale or 1) * 0.85), origin, fixed(tip), startAt, sideEnd, 0, function(at: Vector3)
			VfxPrimitives.Burst(pool, at, palette.Primary, impact * 0.45, sideEnd, 0.15)
		end)
	end
end

-- The deep colour a palette's nebula cools to: its Accent, else a darkened Primary.
local function nebula(palette: Palette): Color3
	return palette.Accent or palette.Primary:Lerp(Color3.new(0.1, 0.05, 0.3), 0.55)
end

-- PIERCER: one heavy bolt. It cracks off the bow through two shock rings, punches through the
-- target and carries on, and leaves a two-tone ribbon along its whole path that spreads and
-- fades after it has gone (Astrea's Nebula Piercer).
local function playPiercer(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local cue = args.Cue
	local origin = originOf(args, recipe)
	local startAt, arriveAt = ctx.StartAt, ctx.ArriveAt
	local scale = recipe.Scale or 1
	local impact = recipe.Impact or 3
	local pierce = recipe.Pierce or 0
	local body = projectile(recipe, palette)
	local flightTime = math.max(0.05, arriveAt - startAt)
	local aimed = args.Target()
	local distance = math.max(1, VfxMath.Distance(origin, aimed))
	local speed = distance / flightTime
	local exit = VfxMath.Extend(origin, aimed, pierce)
	local exitAt = arriveAt + pierce / speed
	local direction = aimed - origin
	local seed = cue.NetId % 17

	-- Muzzle: a flash, a star glint and two rings thrown forward off the string.
	VfxPrimitives.Burst(pool, origin, palette.Core, 1.5 * scale, startAt, 0.14)
	VfxPrimitives.Flare(pool, fixed(origin), 3 * scale, palette.Secondary, startAt, 0.2)
	if direction.Magnitude > 1e-3 then
		local unit = direction.Unit
		VfxPrimitives.FlightRing(pool, origin + unit * 0.8, unit, 0.9 * scale, palette.Core, startAt)
		VfxPrimitives.FlightRing(pool, origin + unit * 2, unit, 1.5 * scale, palette.Primary, startAt + 0.05)
		if recipe.Rings then
			for _, f in { 0.4, 0.75 } do
				VfxPrimitives.FlightRing(pool, VfxMath.Lerp(origin, aimed, f), unit, 0.6 * scale, palette.Secondary, startAt + f * flightTime)
			end
		end
	end

	fly(pool, body, origin, args.Target, startAt, arriveAt, VfxMath.ArcLift(origin, cue.Aim, recipe.Arc), function(at: Vector3)
		VfxPrimitives.Burst(pool, at, palette.Core, impact, arriveAt, 0.18)
		VfxPrimitives.Burst(pool, at, palette.Primary, impact * 1.6, arriveAt + 0.03, 0.38)
		VfxPrimitives.Flare(pool, fixed(at), impact * 2.2, palette.Secondary, arriveAt, 0.24)
		VfxPrimitives.FlightRing(pool, at, direction, impact * 0.75, palette.Secondary, arriveAt)
		if pierce > 0 then
			fly(pool, body, at, fixed(exit), arriveAt, exitAt, 0, function(tail: Vector3)
				VfxPrimitives.Burst(pool, tail, palette.Primary, impact * 0.6, exitAt, 0.2)
			end)
		end
	end)

	-- The nebula: a wide violet wake and a thin bright thread inside it.
	local width = recipe.Width or 1.1
	local linger = recipe.Linger or 0.7
	VfxPrimitives.Ribbon(pool, { From = origin, To = exit, StartAt = startAt, EndAt = exitAt, Width = width, Inner = palette.Primary, Outer = nebula(palette), Linger = linger, Seed = seed })
	VfxPrimitives.Ribbon(pool, { From = origin, To = exit, StartAt = startAt, EndAt = exitAt, Width = width * 0.3, Inner = palette.Core, Outer = palette.Secondary, Linger = linger * 0.6, Seed = seed + 4.2 })

	-- Everything else the server says the bolt went through flashes as it passes.
	local mid = VfxMath.Lerp(origin, exit, 0.5)
	local reach = VfxMath.Distance(origin, exit) / 2 + 3
	afterHits(ctx, "HIT", fixed(mid), reach, function(points: { Vector3 })
		local now = arriveAt + HIT_LOOKUP_DELAY
		for i, point in points do
			if i > 6 then
				break
			end
			local hit = chest(point)
			if VfxMath.Distance(hit, aimed) > 2 then
				VfxPrimitives.Burst(pool, hit, palette.Primary, impact * 0.7, now, 0.2)
				VfxPrimitives.Flare(pool, fixed(hit), impact * 1.2, palette.Secondary, now, 0.18)
			end
		end
	end)
	shake(ctx, arriveAt)
end

-- WHIRL: a full-circle spin. On each server damage tick a pair of crescents sweeps a third of
-- the way round the attacker (so three ticks close the circle), a shockwave rolls out to the
-- spin's reach on the first and last, and every mob the server reports hit flashes (Rhyman's
-- Reaver's Whirl). It follows the attacker, who may still be sliding into range.
local function playWhirl(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local self = args.Self or function(): Vector3
		return args.Origin - Vector3.new(0, 2, 0)
	end
	local radius = recipe.Radius or 9
	local scale = recipe.Scale or 1
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Special)
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, if gap > 0 then gap else 0.1)
	local first, last = waves[1], waves[#waves]
	local yaw = VfxPrimitives.Yaw(heading(ctx))
	local turn = math.pi * 2 / #waves
	local feet = self()
	for k, at in waves do
		-- The spin turns left, so each tick's crescent starts where the last one ended.
		local facing = yaw + (k - 0.5) * turn - math.pi / 2
		local waist = CFrame.new(feet + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, facing, math.rad(if k % 2 == 0 then 5 else -5))
		VfxPrimitives.SlashArc(pool, waist, radius * 0.72 * scale, palette.Primary, at - 0.05, 0.34)
		VfxPrimitives.SlashArc(pool, waist * CFrame.new(0, 0.25, 0), radius * 0.5 * scale, palette.Core, at - 0.03, 0.26)
		VfxPrimitives.SlashArc(pool, waist * CFrame.new(0, -0.5, 0), radius * 0.9 * scale, palette.Secondary, at, 0.42)
	end
	VfxPrimitives.Ring(pool, { Center = feet, From = 1.5, To = radius, Color = palette.Primary, StartAt = first, EndAt = first + 0.4, Width = 0.8 })
	VfxPrimitives.Ring(pool, { Center = feet, From = radius * 0.4, To = radius * 1.05, Color = palette.Core, StartAt = last, EndAt = last + 0.35, Width = 0.5 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(feet + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT, Radius = radius, Color = palette.Secondary, StartAt = first - 0.05, EndAt = last + 0.3, Grow = 0.3, Transparency = 0.6 })
	VfxPrimitives.Motes(pool, feet + Vector3.new(0, 0.6, 0), palette.Secondary, first, 5, 0.6)

	local lookup = args.RecentHits
	if lookup then
		for k, at in waves do
			VfxPrimitives.At(pool, at + HIT_LOOKUP_DELAY, function()
				local now = at + HIT_LOOKUP_DELAY
				for i, point in lookup("HIT", feet, radius + 3, at - 0.1) do
					if i > 6 then
						break
					end
					local body = chest(point)
					local away = body - (feet + Vector3.new(0, 2, 0))
					local frame = if away.Magnitude > 0.5 then CFrame.lookAt(body, body + away) else CFrame.new(body)
					VfxPrimitives.SlashArc(pool, frame * CFrame.Angles(0, 0, math.rad(if (i + k) % 2 == 0 then 20 else -20)), 1.6 * SLASH_SIZE, palette.Core, now, 0.22)
					VfxPrimitives.Burst(pool, body, palette.Primary, recipe.Impact or 2, now, 0.18)
				end
			end)
		end
	end
	shake(ctx, first)
end

-- CLEAVE: a wide slash and a shockwave cone sweeping out in front of the Vanguard.
local function playCleave(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local at = ctx.Args.Target()
	local from = if ctx.Args.Self then ctx.Args.Self() else ctx.Args.Origin
	local scale = recipe.Scale or 1
	local impact = recipe.Impact or 2.2
	local radius = recipe.Radius or 10
	local frame = slashFrame(ctx, at, 0)
	-- A wide crescent with a trailing afterimage, the cone sweeping out in two bands, and the hit.
	VfxPrimitives.SlashArc(pool, frame, 2.8 * scale * SLASH_SIZE, palette.Primary, ctx.ArriveAt, 0.38)
	VfxPrimitives.SlashArc(pool, frame * CFrame.new(0, 0, 0.3), 3.2 * scale * SLASH_SIZE, palette.Secondary, ctx.ArriveAt + 0.05, 0.42)
	VfxPrimitives.Ring(pool, { Center = from, From = 1.5, To = radius, Color = palette.Secondary, StartAt = ctx.ArriveAt, EndAt = ctx.ArriveAt + 0.4, Arc = 110, Facing = VfxPrimitives.Yaw(heading(ctx)), Width = 0.9 })
	VfxPrimitives.Ring(pool, { Center = from, From = 1, To = radius * 0.7, Color = palette.Primary, StartAt = ctx.ArriveAt + 0.08, EndAt = ctx.ArriveAt + 0.45, Arc = 90, Facing = VfxPrimitives.Yaw(heading(ctx)), Width = 0.5 })
	pop(pool, palette, at, impact, ctx.ArriveAt + 0.04, 2)
	shockwave(pool, palette, ctx.Args.Cue.Aim, impact * 1.5, ctx.ArriveAt + 0.04, 2)
end

-- CROSS: two crescents crossing on the target, the second a beat after the first.
local function playCross(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local at = ctx.Args.Target()
	local scale = recipe.Scale or 1
	local impact = recipe.Impact or 1.8
	-- Two crescents crossing on the target, each with a faint afterimage, then an X-shaped glint
	-- where they meet and the hit.
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, at, 40), 2.4 * scale * SLASH_SIZE, palette.Primary, ctx.ArriveAt - 0.06)
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, at, 40) * CFrame.new(0, 0, 0.2), 2.7 * scale * SLASH_SIZE, palette.Core, ctx.ArriveAt - 0.03, 0.25)
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, at, -40), 2.4 * scale * SLASH_SIZE, palette.Secondary, ctx.ArriveAt + 0.04)
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, at, -40) * CFrame.new(0, 0, 0.2), 2.7 * scale * SLASH_SIZE, palette.Core, ctx.ArriveAt + 0.07, 0.25)
	VfxPrimitives.Flare(pool, fixed(at), impact * 2.6, palette.Core, ctx.ArriveAt + 0.05, 0.3)
	pop(pool, palette, at, impact, ctx.ArriveAt + 0.06, 2)
	shockwave(pool, palette, ctx.Args.Cue.Aim, impact * 1.6, ctx.ArriveAt + 0.06, 2)
end

-- PLUNGE: two near-vertical crescents falling on the target side by side, one per damage tick,
-- with a puff of smoke rolling out along the ground where the blades land.
local function playPlunge(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = args.Target()
	local ground = args.Cue.Aim
	local scale = recipe.Scale or 1
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Special)
	local side = heading(ctx):Cross(Vector3.yAxis)
	for k, hitAt in VfxMath.WaveTimes(ctx.ArriveAt, math.max(2, ticks), if gap > 0 then gap else 0.08) do
		local sign = if k % 2 == 1 then -1 else 1
		local frame = slashFrame(ctx, at + side * (0.55 * sign * scale) + Vector3.new(0, 0.6, 0), 90 + 10 * sign)
		VfxPrimitives.SlashArc(pool, frame, 2.3 * scale * SLASH_SIZE, if k % 2 == 1 then palette.Primary else palette.Core, hitAt - 0.05, 0.3)
		VfxPrimitives.SlashArc(pool, frame * CFrame.new(0, 0, 0.25), 2.6 * scale * SLASH_SIZE, palette.Secondary, hitAt - 0.02, 0.42)
	end
	local radius = recipe.Radius or 4
	VfxPrimitives.Ring(pool, { Center = ground, From = 0.6, To = radius, Color = palette.Secondary, StartAt = ctx.ArriveAt, EndAt = ctx.ArriveAt + 0.45, Width = 1.1 })
	VfxPrimitives.Ring(pool, { Center = ground, From = 0.3, To = radius * 0.7, Color = palette.Primary, StartAt = ctx.ArriveAt + 0.05, EndAt = ctx.ArriveAt + 0.4, Width = 0.35 })
	VfxPrimitives.Motes(pool, ground + Vector3.new(0, 0.8, 0), palette.Secondary, ctx.ArriveAt, 6, 0.7)
	VfxPrimitives.Burst(pool, at, palette.Core, recipe.Impact or 2, ctx.ArriveAt + 0.03, 0.2)
	shake(ctx, ctx.ArriveAt)
end

-- TREMOR: a ground shockwave from the target with a few spikes of rock and crystal.
local function playTremor(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local center: Vector3 = ctx.Args.Cue.Aim
	local radius = recipe.Radius or 8
	local spikes = recipe.Spikes or 3
	local at = ctx.ArriveAt
	-- The ground cracks: a flash on the floor, two shockwaves, an inner ring of tall spikes and an
	-- outer ring of small ones a beat later, dust thrown up, and the hit at the centre.
	VfxPrimitives.Ring(pool, { Center = center, From = 1, To = radius, Color = palette.Primary, StartAt = at, EndAt = at + 0.45, Width = 1.0 })
	VfxPrimitives.Ring(pool, { Center = center, From = 0.5, To = radius * 0.65, Color = palette.Secondary, StartAt = at + 0.1, EndAt = at + 0.5, Width = 0.6 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(center + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.6, Color = palette.Secondary, StartAt = at, EndAt = at + 0.5, Grow = 0.2, Transparency = 0.5 })
	for i = 1, spikes do
		local angle = i / spikes * math.pi * 2 + ctx.Args.Cue.NetId
		local base = center + Vector3.new(math.cos(angle) * radius * 0.35, 0, math.sin(angle) * radius * 0.35)
		VfxPrimitives.Spike(pool, base, 2.6, palette.Primary, at + 0.03 * i, 0.3, i)
		local outer = angle + math.pi / spikes
		local far = center + Vector3.new(math.cos(outer) * radius * 0.7, 0, math.sin(outer) * radius * 0.7)
		VfxPrimitives.Spike(pool, far, 1.5, palette.Secondary, at + 0.12 + 0.03 * i, 0.22, i + 5)
	end
	VfxPrimitives.Motes(pool, center + Vector3.new(0, 0.6, 0), palette.Secondary, at, 7, 0.6)
	pop(pool, palette, center + Vector3.new(0, 1, 0), recipe.Impact or 2.4, at, 2)
end

-- CHAIN: a bolt to the target, then lightning to each enemy the server chained to.
local function playChain(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local impact = recipe.Impact or 2
	playProjectile(ctx)
	local target = ctx.Args.Target
	VfxPrimitives.Flare(pool, target, impact * 2, palette.Secondary, ctx.ArriveAt, 0.3)
	VfxPrimitives.Motes(pool, target(), palette.Secondary, ctx.ArriveAt, 5, 0.5)
	afterHits(ctx, "HIT", target, recipe.Radius or 14, function(points: { Vector3 })
		local from = target()
		local now = ctx.ArriveAt + HIT_LOOKUP_DELAY
		local drawn = 0
		for i, point in points do
			if VfxMath.Distance(point, from) > 1 and drawn < 3 then
				drawn += 1
				local to = point + Vector3.new(0, 1.5, 0)
				-- A thick bolt and a thin white core twisting round it.
				VfxPrimitives.Beam(pool, from, to, palette.Secondary, now, 0.32, i + ctx.Args.Cue.NetId)
				VfxPrimitives.Beam(pool, from, to, palette.Core, now, 0.2, i * 7 + ctx.Args.Cue.NetId)
				pop(pool, palette, to, impact * 0.7, now, 2)
			end
		end
	end)
end

-- A ring of light lying flat on the ground under `point` (a landing shockwave).
local function groundRing(pool: VfxPool.VfxPool, point: Vector3, radius: number, color: Color3, at: number, duration: number)
	local ground = CFrame.new(point.X, point.Y - 1.8, point.Z) * CFrame.Angles(0, 0, math.pi / 2)
	VfxPrimitives.Disc(pool, { CFrame = ground, Radius = radius, Color = color, StartAt = at, EndAt = at + duration, Grow = 0.15, Transparency = 0.3 })
end

-- A bright, layered hit: a big burst, a gold glint, a ground shockwave and rising sparks.
local function bigHit(pool: VfxPool.VfxPool, palette: Palette, point: Vector3, size: number, at: number)
	VfxPrimitives.Burst(pool, point, palette.Primary, size * 1.3, at, 0.4)
	VfxPrimitives.Burst(pool, point, palette.Core, size * 0.7, at, 0.25)
	VfxPrimitives.Flare(pool, fixed(point), size * 1.7, palette.Secondary, at, 0.4)
	groundRing(pool, point, size * 1.1, palette.Primary, at, 0.55)
	VfxPrimitives.Motes(pool, point, palette.Secondary, at, 8, 0.6)
end

-- RICOCHET: the arrow strikes the target with a big gilt glint and shockwave, then bounces on to
-- each enemy the server carried the hit to (Isabelle's Ricochet): a full-size arrow trailing a
-- glowing crimson wake from the target to each, nearest first, up to Bounces, landing in a flash.
local function playRicochet(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local impact = recipe.Impact or 2.4
	playProjectile(ctx)
	local target = ctx.Args.Target
	VfxPrimitives.Flare(pool, target, impact * 2.2, palette.Secondary, ctx.ArriveAt, 0.35)
	VfxPrimitives.Burst(pool, target(), palette.Core, impact * 1.4, ctx.ArriveAt, 0.35)
	afterHits(ctx, "HIT", target, recipe.Radius or 14, function(points: { Vector3 })
		local from = target()
		local now = ctx.ArriveAt + HIT_LOOKUP_DELAY
		local others = {}
		for _, point in points do
			if VfxMath.Distance(point, from) > 1.5 then
				table.insert(others, point)
			end
		end
		table.sort(others, function(a: Vector3, b: Vector3): boolean
			return VfxMath.Distance(a, from) < VfxMath.Distance(b, from)
		end)
		local body = projectile(recipe, palette, (recipe.Scale or 1) * 1.15)
		for i = 1, math.min(#others, recipe.Bounces or 1) do
			local point = others[i] + Vector3.new(0, 1.5, 0)
			local travel = math.clamp(VfxMath.Distance(from, point) / 40, 0.2, 0.4)
			-- The deflection: a glass ring on the target, facing the way the arrow leaves.
			VfxPrimitives.FlightRing(pool, from, point - from, 2.2, palette.Secondary, now)
			VfxPrimitives.Ribbon(pool, { From = from, To = point, StartAt = now, EndAt = now + travel, Width = 0.7,
				Inner = palette.Primary, Outer = palette.Accent or palette.Secondary, Linger = 0.6, Seed = ctx.Args.Cue.NetId + i })
			fly(pool, body, from, fixed(point), now, now + travel, 1.2, function(at: Vector3)
				bigHit(pool, palette, at, impact, now + travel)
			end)
		end
	end)
end

-- MEND: a bolt to the enemy, then motes of light rising from whoever the server healed.
local function playMend(ctx: Context)
	local pool, palette = ctx.Pool, ctx.Palette
	playProjectile(ctx)
	local self = ctx.Args.Self or function(): Vector3
		return ctx.Args.Origin
	end
	afterHits(ctx, "HEAL", self, 40, function(points: { Vector3 })
		local now = ctx.ArriveAt + HIT_LOOKUP_DELAY
		for _, point in points do
			-- A shaft of light on each healed hero, a ring at their feet and motes rising.
			VfxPrimitives.Pillar(pool, point, 0.9, 9, palette.Secondary, now, now + 0.12, 0.35)
			VfxPrimitives.Ring(pool, { Center = point, From = 0.4, To = 3, Color = palette.Secondary, StartAt = now, EndAt = now + 0.45, Width = 0.4 })
			VfxPrimitives.Motes(pool, point + Vector3.new(0, 1, 0), palette.Secondary, now, 6)
			VfxPrimitives.Flare(pool, fixed(point + Vector3.new(0, 1.8, 0)), 2.4, palette.Core, now + 0.05, 0.3)
		end
	end)
end

-- Skill -------------------------------------------------------------------------------------

-- STORM: a flare climbs from the bow, a sigil opens over the aim point, then one wave of arrows
-- falls per server damage tick.
local function playStorm(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local cue = args.Cue
	local origin = args.Origin
	local aim: Vector3 = cue.Aim
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Skill)
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, gap)
	local lastWave = waves[#waves]
	local radius = recipe.SigilRadius or 16
	local impact = recipe.Impact or 2

	local flareTop = origin + Vector3.new(0, recipe.FlareHeight or 26, 0)
	fly(pool, projectile(recipe, palette, (recipe.Scale or 1) * 1.15), origin, fixed(flareTop), ctx.StartAt, ctx.ArriveAt, 0, function(at: Vector3)
		VfxPrimitives.Burst(pool, at, palette.Secondary, 3, ctx.ArriveAt, 0.35)
		VfxPrimitives.Flare(pool, fixed(at), 6, palette.Core, ctx.ArriveAt, 0.35)
	end)
	VfxPrimitives.Sigil(pool, aim, radius, palette, ctx.StartAt, lastWave + SIGIL_LINGER)

	local perWave = recipe.RainPerWave or 4
	local height = recipe.RainHeight or 30
	local body = projectile(recipe, palette)
	local seedBase = (cue.NetId % 97) * 0.37
	for k, waveAt in waves do
		for _, point in VfxMath.RainPoints(aim, radius, perWave, seedBase + k * 1.7) do
			local from = point + Vector3.new(1.5, height, 1)
			fly(pool, body, from, fixed(point), waveAt - RAIN_FALL_SECONDS, waveAt, 0, function(at: Vector3)
				VfxPrimitives.Burst(pool, at, palette.Primary, impact, waveAt, 0.2)
				VfxPrimitives.Ring(pool, { Center = at, From = 0.3, To = impact * 1.2, Color = palette.Secondary, StartAt = waveAt, EndAt = waveAt + 0.3, Width = 0.35 })
			end)
		end
	end
	-- The last wave lands with a flash over the whole sigil.
	pop(pool, palette, aim + Vector3.new(0, 1.5, 0), impact * 1.4, lastWave, 3)
	shockwave(pool, palette, aim, radius, lastWave, 3)
	shake(ctx, waves[1])
end

-- TWIN: one large glowing arrow leaves the bow. Ahead of it a gilt mirror pane forms in the air;
-- the arrow strikes it in a big gold flash and a spray of sparks, and splits in two. One half
-- flies on into the target, the other to the second target the server picked (or, for a lone
-- target, arcing over and into the same one), each trailing a crimson wake, and both land
-- together in bright hits while the pane lingers and fades (Isabelle's Twin Reflection).
local MIRROR_FORM = 0.25 -- the pane appears this long before the arrow reaches it
local MIRROR_LINGER = 0.7 -- and stays this long after the split

local function playTwin(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local origin = originOf(args, recipe)
	local startAt, arriveAt = ctx.StartAt, ctx.ArriveAt
	local split = recipe.Split or 0.42
	local splitAt = startAt + (arriveAt - startAt) * split
	local aim = args.Target()
	local splitPoint = origin:Lerp(aim, split) + Vector3.new(0, 1, 0)
	local impact = recipe.Impact or 3
	local lead = projectile(recipe, palette, (recipe.Scale or 1) * 1.6)
	local half = projectile(recipe, palette, (recipe.Scale or 1) * 1.25)
	local twin = args.Twin and args.Twin()
	local lone = twin == nil or VfxMath.Distance(twin :: Vector3, aim) < 2
	local function secondTo(): Vector3
		local live = args.Twin and args.Twin()
		return if live then live else args.Target()
	end

	-- The mirror pane: a glass disc facing along the flight inside a wider gilt rim.
	local direction = aim - origin
	if direction.Magnitude > 1e-3 then
		local frame = CFrame.lookAt(splitPoint, splitPoint + direction) * CFrame.Angles(0, math.pi / 2, 0)
		local formAt = math.max(startAt, splitAt - MIRROR_FORM)
		VfxPrimitives.Disc(pool, { CFrame = frame, Radius = 4.2, Color = palette.Secondary, StartAt = formAt, EndAt = splitAt + MIRROR_LINGER, Grow = 0.1, Transparency = 0.45 })
		VfxPrimitives.Disc(pool, { CFrame = frame * CFrame.new(0.05, 0, 0), Radius = 3.4, Color = palette.Accent or palette.Core, StartAt = formAt, EndAt = splitAt + MIRROR_LINGER, Grow = 0.1, Transparency = 0.25 })
	end

	fly(pool, lead, origin, fixed(splitPoint), startAt, splitAt, 0.2, function(at: Vector3)
		-- The split: a big gold flash, a white core flash, a shockwave ring and a spray of sparks.
		VfxPrimitives.Flare(pool, fixed(at), 10, palette.Secondary, splitAt, 0.55)
		VfxPrimitives.Flare(pool, fixed(at), 6, palette.Core, splitAt, 0.35)
		VfxPrimitives.Burst(pool, at, palette.Core, impact * 1.4, splitAt, 0.4)
		VfxPrimitives.Burst(pool, at, palette.Primary, impact * 2, splitAt + 0.05, 0.5)
		VfxPrimitives.FlightRing(pool, at, direction, 5, palette.Secondary, splitAt)
		VfxPrimitives.Motes(pool, at, palette.Secondary, splitAt, 16, 0.8)
		VfxPrimitives.Motes(pool, at, palette.Core, splitAt, 10, 0.6)
		local function land(point: Vector3)
			bigHit(pool, palette, point, impact, arriveAt)
		end
		local seed = args.Cue.NetId
		VfxPrimitives.Ribbon(pool, { From = at, To = aim, StartAt = splitAt, EndAt = arriveAt, Width = 0.9,
			Inner = palette.Primary, Outer = palette.Secondary, Linger = 0.7, Seed = seed })
		fly(pool, half, at, args.Target, splitAt, arriveAt, 0.4, land)
		local second = secondTo()
		if not lone then
			VfxPrimitives.Ribbon(pool, { From = at, To = second, StartAt = splitAt, EndAt = arriveAt, Width = 0.9,
				Inner = palette.Primary, Outer = palette.Secondary, Linger = 0.7, Seed = seed + 3 })
		end
		fly(pool, half, at, if lone then args.Target else secondTo, splitAt, arriveAt, if lone then 4 else 1.4, land)
	end)
	shake(ctx, splitAt)
	shake(ctx, arriveAt)
end

local STAR_FALL_SECONDS = 0.24
-- The figure is finished this long before its first stars fall, so it reads whole for a beat.
local FIGURE_HOLD = 0.1

-- CONSTELLATION: an arrow is loosed into the sky and bursts; over the aim point a constellation
-- then draws itself star by star and line by line, and once it is whole its stars fall as
-- bolts, one wave per server damage tick, each landing under where it hung (Astrea's
-- Constellation Judgment). The last wave closes with a shockwave over the whole area.
local function playConstellation(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local cue = args.Cue
	local origin = originOf(args, recipe)
	local aim: Vector3 = cue.Aim
	local radius = recipe.Radius or 16
	local height = recipe.RainHeight or 20
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Skill)
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, gap)
	local first, last = waves[1], waves[#waves]
	local startAt = ctx.StartAt
	local towards = heading(ctx)
	local sky = aim + Vector3.new(0, height, 0)
	local figure = VfxMath.ARCHER

	-- The shot: straight up off the bow, leaning a little towards the target, and gone in a flash.
	local window = math.max(0.1, first - STAR_FALL_SECONDS - startAt)
	local flareAt = startAt + math.min(0.16, window * 0.3)
	local flareHeight = recipe.FlareHeight or 30
	local flareTop = origin + Vector3.new(0, flareHeight, 0) + towards * (flareHeight * 0.2)
	fly(pool, projectile(recipe, palette, (recipe.Scale or 1) * 1.3), origin, fixed(flareTop), startAt, flareAt, 0, function(at: Vector3)
		VfxPrimitives.Burst(pool, at, palette.Core, 3.5, flareAt, 0.3)
		VfxPrimitives.Flare(pool, fixed(at), 7, palette.Secondary, flareAt, 0.3)
	end)
	VfxPrimitives.Burst(pool, origin, palette.Core, 1.4, startAt, 0.14)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(origin + Vector3.new(0, 1.2, 0)) * VfxPrimitives.FLAT, Radius = 1.4, Color = palette.Secondary, StartAt = startAt, EndAt = startAt + 0.35, Grow = 0.3, Transparency = 0.25 })

	-- The sky answers: a glint where the figure will hang, then it draws itself.
	local drawnAt = math.max(flareAt + 0.05, first - STAR_FALL_SECONDS - FIGURE_HOLD)
	local lineStarts, lineSeconds, starAt = VfxMath.FigureTrace(figure, flareAt, drawnAt)
	local ground = VfxMath.FigurePoints(figure, aim, radius * 0.9, towards)
	local stars = table.create(#ground)
	local dropAt = table.create(#ground)
	local landAt = table.create(#ground)
	for i, point in ground do
		local wave = waves[(i - 1) % #waves + 1]
		-- Stars of one wave land a few hundredths apart, so a wave patters instead of clapping.
		local land = wave + ((i * 7) % 5) * 0.012
		table.insert(stars, point + Vector3.new(0, height, 0))
		table.insert(landAt, land)
		table.insert(dropAt, land - STAR_FALL_SECONDS)
	end
	local endAt = last + SIGIL_LINGER
	VfxPrimitives.Flare(pool, fixed(sky), radius * 0.9, palette.Core, flareAt, 0.3)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(sky - Vector3.new(0, 0.4, 0)) * VfxPrimitives.FLAT, Radius = radius, Color = nebula(palette), StartAt = flareAt, EndAt = endAt, Grow = 0.15, Transparency = 0.72 })
	VfxPrimitives.Constellation(pool, { Stars = stars, Lines = figure.Lines, LineStarts = lineStarts, LineSeconds = lineSeconds, StarAt = starAt, DropAt = dropAt, EndAt = endAt, StarSize = 1.1, Palette = palette })

	-- The ground under it: the area marked by a rim of light while the stars are overhead.
	VfxPrimitives.Ring(pool, { Center = aim, From = 1, To = radius, Color = palette.Secondary, StartAt = flareAt, EndAt = flareAt + 0.35, Width = 0.5 })
	VfxPrimitives.Ring(pool, { Center = aim, From = radius * 0.97, To = radius, Color = palette.Primary, StartAt = flareAt + 0.3, EndAt = endAt, Width = 0.35 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(aim + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT, Radius = radius, Color = palette.Primary, StartAt = flareAt, EndAt = endAt, Grow = 0.2, Transparency = 0.7 })

	-- The fall. A bolt lands a little past the point under its star, so it never drops dead
	-- vertical (a projectile has no heading to face straight down).
	local body = projectile(recipe, palette)
	local impact = recipe.Impact or 2.4
	local slant = towards * 1.6
	for i, point in ground do
		local land = landAt[i]
		fly(pool, body, stars[i], fixed(point + slant), dropAt[i], land, 0, function(at: Vector3)
			VfxPrimitives.Burst(pool, at + Vector3.new(0, 0.6, 0), palette.Core, impact, land, 0.16)
			VfxPrimitives.Burst(pool, at + Vector3.new(0, 0.6, 0), palette.Primary, impact * 1.5, land + 0.02, 0.3)
			VfxPrimitives.Ring(pool, { Center = at, From = 0.4, To = impact * 1.2, Color = palette.Secondary, StartAt = land, EndAt = land + 0.3, Width = 0.3 })
		end)
	end
	for _, wave in waves do
		VfxPrimitives.Motes(pool, aim + Vector3.new(0, 0.8, 0), palette.Secondary, wave, 3, 0.6)
	end

	-- The verdict: the empty sky flashes and a shockwave closes the area on the last wave.
	VfxPrimitives.Flare(pool, fixed(chest(aim)), radius * 0.7, palette.Core, last, 0.3)
	VfxPrimitives.Ring(pool, { Center = aim, From = radius * 0.3, To = radius * 1.08, Color = palette.Core, StartAt = last, EndAt = last + 0.4, Width = 0.9 })
	shake(ctx, first)
	local callback, magnitude = args.Shake, recipe.Shake
	if callback and magnitude then
		VfxPrimitives.At(pool, last, function()
			callback(magnitude * 0.7)
		end)
	end
end

-- EXECUTE: one blow from above. A blade of light drops along the axe's path onto the target,
-- two tall crescents cut it top to bottom, the ground cracks in a line past it and a crater of
-- dark dust lingers (Rhyman's Headsman's Verdict). One target: nothing else is touched.
local function playExecute(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local body = args.Target()
	local ground = Vector3.new(body.X, args.Cue.Aim.Y, body.Z)
	local towards = heading(ctx)
	local radius = recipe.Radius or 4
	local scale = recipe.Scale or 1
	local height = recipe.PillarHeight or 16
	local impact = recipe.Impact or 4.5
	local linger = recipe.Linger or 0.9
	local accent = palette.Accent or palette.Core

	-- The blade: from above and a little behind (the axe's own arc, and never dead vertical).
	local top = ground + Vector3.new(0, height, 0) - towards * (height * 0.14)
	VfxPrimitives.Lance(pool, top, ground, 1.5 * scale, palette, at - 0.05, 0.05, 0.07, 0.32)
	VfxPrimitives.Beam(pool, top, ground, accent, at, 0.2, args.Cue.NetId % 11)

	-- The cut: two tall crescents down through the target, a hair apart.
	local cut = slashFrame(ctx, body + Vector3.new(0, 1.2, 0), 90)
	VfxPrimitives.SlashArc(pool, cut, 3.4 * scale * SLASH_SIZE, palette.Core, at - 0.04, 0.34)
	VfxPrimitives.SlashArc(pool, cut * CFrame.new(0, 0, 0.3), 3.9 * scale * SLASH_SIZE, palette.Primary, at - 0.01, 0.46)
	VfxPrimitives.SlashArc(pool, cut * CFrame.new(0, 0, 0.6), 4.3 * scale * SLASH_SIZE, palette.Secondary, at + 0.02, 0.6)
	VfxPrimitives.Burst(pool, body, palette.Core, impact, at, 0.16)
	VfxPrimitives.Burst(pool, body, palette.Primary, impact * 1.7, at + 0.03, 0.4)
	VfxPrimitives.Flare(pool, fixed(body), impact * 2.6, accent, at, 0.26)

	-- The ground: a shockwave, a crater of dark dust, and a crack running on past the target.
	VfxPrimitives.Ring(pool, { Center = ground, From = 0.6, To = radius * 1.6, Color = palette.Primary, StartAt = at, EndAt = at + 0.4, Width = 1.1 })
	VfxPrimitives.Ring(pool, { Center = ground, From = 0.3, To = radius, Color = palette.Core, StartAt = at + 0.05, EndAt = at + 0.35, Width = 0.4 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(ground + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT, Radius = radius, Color = palette.Secondary, StartAt = at, EndAt = at + linger, Grow = 0.3, Transparency = 0.35 })
	local crackFrom = ground - towards * 1.5 + Vector3.new(0, 0.3, 0)
	local crackTo = ground + towards * (radius * 2.2) + Vector3.new(0, 0.3, 0)
	VfxPrimitives.Beam(pool, crackFrom, crackTo, palette.Primary, at, linger * 0.7, args.Cue.NetId % 7 + 2)
	VfxPrimitives.Beam(pool, crackFrom, crackTo, palette.Core, at + 0.02, linger * 0.4, args.Cue.NetId % 5 + 6)
	for i = 1, 3 do
		local along = ground + towards * (radius * 0.55 * i)
		VfxPrimitives.Spike(pool, along, 1.4 + 0.5 * (i % 2), palette.Secondary, at + 0.04 * i, linger * 0.5, i + args.Cue.NetId % 9)
	end
	VfxPrimitives.Motes(pool, ground + Vector3.new(0, 0.8, 0), palette.Secondary, at, 8, 0.8)
	shake(ctx, at)
end

-- BULWARK: a barrier shell around the Vanguard for the barrier's duration, and a taunt
-- shockwave rolling out to the taunt radius.
local function playBulwark(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local self = ctx.Args.Self or function(): Vector3
		return ctx.Args.Origin
	end
	local at = ctx.ArriveAt
	local impact = recipe.Impact or 3
	-- A shaft of light drops onto the hero, the shell forms round them and the taunt rolls out.
	VfxPrimitives.Pillar(pool, self(), 1.8, 18, palette.Secondary, ctx.StartAt, at, 0.4)
	VfxPrimitives.Shell(pool, function(): Vector3
		return chest(self())
	end, 3.6, palette.Secondary, at, at + (recipe.Linger or 6))
	VfxPrimitives.Ring(pool, { Center = self(), From = 2, To = recipe.Radius or 25, Color = palette.Primary, StartAt = at, EndAt = at + 0.7, Width = 1.2 })
	VfxPrimitives.Ring(pool, { Center = self(), From = 1, To = (recipe.Radius or 25) * 0.6, Color = palette.Secondary, StartAt = at + 0.12, EndAt = at + 0.8, Width = 0.7 })
	pop(pool, palette, chest(self()), impact, at, 3)
	shockwave(pool, palette, self(), impact * 2.2, at, 3)
	shake(ctx, at)
end

-- TEMPEST: a storm of crescents around the target and a shockwave over the skill radius.
-- With Implode, a sphere first collapses into the target (a rift tearing open).
local function playTempest(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local center = ctx.Args.Cue.Aim
	local radius = recipe.Radius or 12
	local at = ctx.ArriveAt
	if recipe.Implode then
		VfxPrimitives.Shell(pool, fixed(center + Vector3.new(0, 1.5, 0)), 5, palette.Secondary, ctx.StartAt, at)
	end
	local slashes = recipe.Slashes or 6
	for i = 1, slashes do
		local angle = (i / slashes) * math.pi * 2
		local offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * radius * 0.3
		local frame = CFrame.new(center + offset + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, angle, math.rad(if i % 2 == 0 then 35 else -35))
		local slashAt = at - 0.25 + i * (0.25 / slashes)
		VfxPrimitives.SlashArc(pool, frame, radius * 0.3 * SLASH_SIZE, if i % 2 == 0 then palette.Primary else palette.Secondary, slashAt, 0.35)
		VfxPrimitives.Burst(pool, center + offset + Vector3.new(0, 1.5, 0), palette.Core, 0.9, slashAt + 0.05, 0.12)
	end
	-- The storm closes: a glint, the hit, and two shockwaves over the skill radius.
	VfxPrimitives.Flare(pool, fixed(center + Vector3.new(0, 1.5, 0)), 7, palette.Core, at, 0.35)
	pop(pool, palette, center + Vector3.new(0, 1.5, 0), recipe.Impact or 3, at, 3)
	shockwave(pool, palette, center, radius, at, 3)
	shake(ctx, at)
end

-- Caspian's kit (the Gilded Mirror) -----------------------------------------------------------

-- DIAGONAL_SLASH (Caspian's Gilt Edge): one diagonal cut that slices through the target, matching
-- his swing from high on his right down across to his left. A bright cut line shoots through the
-- target along that diagonal and leaves a short glowing wake, a large crescent sweeps along the
-- same line, and the target flashes with a burst and a spray of gilt sparks.
local function playDiagonalSlash(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local target = args.Target()
	local forward = heading(ctx)
	local right = forward:Cross(Vector3.yAxis).Unit -- the attacker's right
	local scale = recipe.Scale or 1
	local reach = 2.4 * scale
	-- High on his right, slightly in front of the target, through it to low on his left, past it.
	local from = target + right * reach + Vector3.new(0, reach * 0.95, 0) - forward * 0.6
	local to = target - right * reach - Vector3.new(0, reach * 0.75, 0) + forward * 0.9
	VfxPrimitives.Lance(pool, from, to, 0.24 * scale, palette, at - 0.05, 0.07, 0.05, 0.22)
	VfxPrimitives.Ribbon(pool, { From = from, To = to, StartAt = at - 0.05, EndAt = at + 0.02, Width = 0.45 * scale,
		Inner = palette.Core, Outer = palette.Primary, Linger = 0.35, Seed = args.Cue.NetId })
	-- The crescent lies in the cut's plane: roll the target-facing frame so its X runs along the
	-- line (the frame's X is the attacker's left, so the cut down to his left is about -42 deg).
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, target, -42), 2.4 * scale * SLASH_SIZE, palette.Primary, at - 0.03, 0.3)
	VfxPrimitives.Burst(pool, target, palette.Core, recipe.Impact or 1.8, at, 0.22)
	VfxPrimitives.Flare(pool, fixed(target), 2.6, palette.Secondary, at, 0.22)
	VfxPrimitives.Motes(pool, target, palette.Secondary, at, 6, 0.45)
end

-- POLISHED_BASH: his polished shield flashes like a mirror as he drives it in, a violet
-- shockwave fans out over the stagger cone, and every enemy the bash staggered sparks.
local function playPolishedBash(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local target = args.Target()
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local shield = (args.OriginOf and args.OriginOf("LEFT_HAND")) or chest(feet)
	local radius = recipe.Radius or 10
	local impact = recipe.Impact or 2.6
	VfxPrimitives.Flare(pool, fixed(shield), 5.5, palette.Core, at - 0.04, 0.35)
	VfxPrimitives.Flare(pool, fixed(shield), 3.5, palette.Secondary, at, 0.4)
	VfxPrimitives.FlightRing(pool, shield, target - shield, 2.4, palette.Accent or palette.Core, at)
	VfxPrimitives.Ring(pool, { Center = feet, From = 1.5, To = radius, Color = palette.Primary, StartAt = at, EndAt = at + 0.45,
		Arc = 100, Facing = VfxPrimitives.Yaw(heading(ctx)), Width = 1.2 })
	VfxPrimitives.Ring(pool, { Center = feet, From = 1, To = radius * 0.65, Color = palette.Secondary, StartAt = at + 0.06, EndAt = at + 0.5,
		Arc = 80, Facing = VfxPrimitives.Yaw(heading(ctx)), Width = 0.7 })
	VfxPrimitives.Burst(pool, target, palette.Primary, impact * 1.3, at, 0.35)
	VfxPrimitives.Burst(pool, target, palette.Core, impact * 0.7, at, 0.25)
	afterHits(ctx, "HIT", function(): Vector3 return feet end, radius + 1, function(points: { Vector3 })
		local now = ctx.ArriveAt + HIT_LOOKUP_DELAY
		for _, point in points do
			VfxPrimitives.Motes(pool, point + Vector3.new(0, 1.5, 0), palette.Primary, now, 6, 0.5)
			VfxPrimitives.Flare(pool, fixed(point + Vector3.new(0, 1.5, 0)), 2.2, palette.Secondary, now, 0.25)
		end
	end)
	shake(ctx, at)
end

-- LOOKING_GLASS (Looking-Glass Bulwark): he plants his shield and a glass wall of mirror panes
-- rises in an arc in front of him with a ground shockwave; a taunting shockwave rolls out over
-- the skill's radius and a violet tether and mark snap to every enemy in it; the wall shatters
-- into a glass barrier that stays around him for the barrier's duration. Reflections while it
-- lasts are drawn by SkillVfx.PlayReflect (the server's REFLECT message).
local WALL_PANES = 5
local WALL_HOLD = 1.2
local function playLookingGlass(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local self = args.Self or function(): Vector3
		return args.Origin - Vector3.new(0, 2, 0)
	end
	local feet = self()
	local forward = heading(ctx)
	local radius = recipe.Radius or 25
	local impact = recipe.Impact or 3.4
	-- The plant: a ground shockwave and a burst at the shield.
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.5, To = 7, Color = palette.Secondary, StartAt = at, EndAt = at + 0.4, Width = 1.2 })
	VfxPrimitives.Burst(pool, feet + forward * 1.5 + Vector3.new(0, 1, 0), palette.Core, impact, at, 0.35)
	-- The glass wall: mirror panes in an arc in front of him, each facing out.
	for i = 1, WALL_PANES do
		local angle = math.rad(-60 + (i - 1) * 30)
		local dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(forward)
		local pane = feet + dir * 2.8 + Vector3.new(0, 2.2, 0)
		local frame = CFrame.lookAt(pane, pane + dir) * CFrame.Angles(0, math.pi / 2, 0)
		local rise = at + (i - 1) * 0.04
		VfxPrimitives.Disc(pool, { CFrame = frame, Radius = 1.8, Color = palette.Secondary, StartAt = rise, EndAt = at + WALL_HOLD, Grow = 0.05, Transparency = 0.45 })
		VfxPrimitives.Disc(pool, { CFrame = frame * CFrame.new(0.05, 0, 0), Radius = 1.55, Color = palette.Primary, StartAt = rise, EndAt = at + WALL_HOLD, Grow = 0.05, Transparency = 0.3 })
		VfxPrimitives.Flare(pool, fixed(pane), 3, palette.Core, rise + 0.1, 0.25)
		-- It shatters into the barrier.
		VfxPrimitives.Burst(pool, pane, palette.Primary, 2.4, at + WALL_HOLD, 0.3)
		VfxPrimitives.Motes(pool, pane, palette.Core, at + WALL_HOLD, 6, 0.6)
	end
	-- The taunt: a shockwave over the radius, and a tether and mark on every enemy in it.
	VfxPrimitives.Ring(pool, { Center = feet, From = 2, To = radius, Color = palette.Primary, StartAt = at + 0.1, EndAt = at + 0.8, Width = 1.4 })
	if args.Enemies then
		local from = chest(feet)
		local marked = 0
		for i, enemy in args.Enemies(feet, radius) do
			if marked >= 12 then
				break
			end
			marked += 1
			local head = enemy + Vector3.new(0, 2.5, 0)
			VfxPrimitives.Beam(pool, from, head, palette.Primary, at + 0.15 + i * 0.02, 0.45, args.Cue.NetId + i)
			VfxPrimitives.Flare(pool, fixed(head), 3, palette.Secondary, at + 0.2 + i * 0.02, 0.5)
			VfxPrimitives.Burst(pool, head, palette.Primary, 1.8, at + 0.2 + i * 0.02, 0.3)
		end
	end
	-- The barrier: a glass shell that follows him for the barrier's duration.
	VfxPrimitives.Shell(pool, function(): Vector3
		return chest(self())
	end, 3.6, palette.Accent or palette.Primary, at + WALL_HOLD - 0.1, at + (recipe.Linger or 6))
	VfxPrimitives.Flare(pool, function(): Vector3
		return chest(self())
	end, 7, palette.Secondary, at, 0.5)
	shake(ctx, at)
end

-- Halcyon's kit (the Lighthouse Warden) ------------------------------------------------------

-- Where the Beacon's lamp burns, over his head (cosmetic; the costume's lamp is on his back).
local function beaconPoint(feet: Vector3): Vector3
	return chest(feet) + Vector3.new(0, 3, 0)
end

-- BEACON_BASH (Beacon Bash): he drives his shield in and it flares like a lighthouse lens: a
-- white-gold flash and lens rings at the shield, a cone of light over the target, and a glint on
-- every enemy the flash hit (the target plus up to 2 more within the radius).
local function playBeaconBash(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local target = args.Target()
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local shield = (args.OriginOf and args.OriginOf("LEFT_HAND")) or chest(feet)
	local radius = recipe.Radius or 10
	local impact = recipe.Impact or 2.8
	local facing = VfxPrimitives.Yaw(heading(ctx))
	-- The lens: a hard white flash, then gilt rings flying off the shield's face.
	VfxPrimitives.Flare(pool, fixed(shield), 6.5, palette.Core, at - 0.04, 0.3)
	VfxPrimitives.Flare(pool, fixed(shield), 4, palette.Primary, at, 0.45)
	VfxPrimitives.FlightRing(pool, shield, target - shield, 2.6, palette.Secondary, at)
	VfxPrimitives.FlightRing(pool, shield, target - shield, 1.6, palette.Core, at + 0.06)
	-- The cone of light over the flash's reach.
	VfxPrimitives.Ring(pool, { Center = feet, From = 1, To = radius, Color = palette.Primary, StartAt = at, EndAt = at + 0.4, Arc = 70, Facing = facing, Width = 1.6 })
	VfxPrimitives.Ring(pool, { Center = feet, From = 1, To = radius * 0.7, Color = palette.Core, StartAt = at + 0.04, EndAt = at + 0.4, Arc = 50, Facing = facing, Width = 0.8 })
	VfxPrimitives.Burst(pool, target, palette.Primary, impact * 1.2, at, 0.32)
	VfxPrimitives.Burst(pool, target, palette.Core, impact * 0.6, at, 0.22)
	afterHits(ctx, "HIT", function(): Vector3 return target end, radius + 1, function(points: { Vector3 })
		local now = ctx.ArriveAt + HIT_LOOKUP_DELAY
		for _, point in points do
			VfxPrimitives.Flare(pool, fixed(point + Vector3.new(0, 1.5, 0)), 2.6, palette.Core, now, 0.3)
			VfxPrimitives.Motes(pool, point + Vector3.new(0, 1.5, 0), palette.Secondary, now, 5, 0.45)
		end
	end)
	shake(ctx, at)
end

-- LIGHTHOUSE (The Last Lighthouse): he plants his sword and lifts his shield; the Beacon blazes
-- over his head and a beam of white-gold light sweeps one full circle over the skill's radius
-- (every enemy it passes is taunted, so each gets a gilt mark), then a white-gold barrier shell
-- stays around him for the barrier's duration. What is left of it when it ends heals the squad:
-- the server's HARBOR_LIGHT messages, drawn by SkillVfx.PlayHarborLight.
local SWEEP_STEPS = 16
local SWEEP_SECONDS = 0.9
local function playLighthouse(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local self = args.Self or function(): Vector3
		return args.Origin - Vector3.new(0, 2, 0)
	end
	local feet = self()
	local radius = recipe.Radius or 25
	local impact = recipe.Impact or 3.4
	local start = VfxPrimitives.Yaw(heading(ctx))
	local lamp = beaconPoint(feet)
	-- The plant and the beacon blazing.
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.5, To = 6, Color = palette.Secondary, StartAt = at, EndAt = at + 0.4, Width = 1.2 })
	VfxPrimitives.Flare(pool, fixed(lamp), 8, palette.Core, at, 0.4)
	VfxPrimitives.Flare(pool, fixed(lamp), 5, palette.Primary, at + 0.1, SWEEP_SECONDS + 0.3)
	-- The beam: narrow fans of light thrown out in turn, one full circle.
	for i = 0, SWEEP_STEPS - 1 do
		local t = at + 0.1 + i * (SWEEP_SECONDS / SWEEP_STEPS)
		local yaw = start + (i / SWEEP_STEPS) * 2 * math.pi
		VfxPrimitives.Ring(pool, { Center = feet, From = 2, To = radius, Color = palette.Primary, StartAt = t, EndAt = t + 0.18, Arc = 18, Facing = yaw, Width = 2.2 })
		VfxPrimitives.Ring(pool, { Center = feet, From = 2, To = radius * 0.8, Color = palette.Core, StartAt = t, EndAt = t + 0.14, Arc = 8, Facing = yaw, Width = 0.8 })
	end
	-- A gilt mark on every enemy in range, as the beam reaches it.
	if args.Enemies then
		local marked = 0
		for _, enemy in args.Enemies(feet, radius) do
			if marked >= 12 then
				break
			end
			marked += 1
			local delta = enemy - feet
			local turn = (VfxPrimitives.Yaw(delta) - start) % (2 * math.pi)
			local when = at + 0.1 + SWEEP_SECONDS * turn / (2 * math.pi)
			local head = enemy + Vector3.new(0, 2.5, 0)
			VfxPrimitives.Flare(pool, fixed(head), 3, palette.Secondary, when, 0.5)
			VfxPrimitives.Burst(pool, head, palette.Primary, 1.8, when, 0.3)
		end
	end
	-- The barrier: a white-gold shell that follows him for its duration.
	VfxPrimitives.Shell(pool, function(): Vector3
		return chest(self())
	end, 3.6, palette.Primary, at + 0.2, at + (recipe.Linger or 6))
	VfxPrimitives.Burst(pool, chest(feet), palette.Core, impact, at, 0.35)
	shake(ctx, at)
end

-- Nyx's kit (the Gilded Mirror) ---------------------------------------------------------------

-- Ticks and gap of one of the attacking hero's tiers ("Basic" | "Special" | "Skill").
local function tierTicks(args: PlayArgs, tier: string): (number, number)
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype) :: any
	return HeroActionTiming.Ticks(profile[tier])
end

-- GILT_CUT: an X of crescents across the target, teal then gilt, one per damage tick, with a
-- glint and a spray of sparks on the second.
local function playGiltCut(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = args.Target()
	local scale = recipe.Scale or 1
	local ticks, gap = tierTicks(args, "Basic")
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, math.max(2, ticks), if gap > 0 then gap else 0.1)
	for k, hitAt in waves do
		local roll = if k % 2 == 1 then 42 else -42
		VfxPrimitives.SlashArc(pool, slashFrame(ctx, at, roll), 2.3 * scale * SLASH_SIZE, if k % 2 == 1 then palette.Primary else palette.Secondary, hitAt, 0.28)
		VfxPrimitives.Burst(pool, at, palette.Core, (recipe.Impact or 1.6) * 0.8, hitAt, 0.18)
	end
	local last = waves[#waves]
	VfxPrimitives.Flare(pool, fixed(at), 3, palette.Secondary, last, 0.25)
	VfxPrimitives.Motes(pool, at, palette.Primary, last, 6, 0.45)
end

-- Where Mirror Step lands: just behind the target, along the line from Nyx through it.
local function behindTarget(ctx: { Args: PlayArgs }, target: Vector3): Vector3
	local args = ctx.Args
	local from = if args.Self then args.Self() else args.Origin
	local delta = Vector3.new(target.X - from.X, 0, target.Z - from.Z)
	local dir = if delta.Magnitude > 1e-3 then delta.Unit else Vector3.new(0, 0, -1)
	return target + dir * 2.6
end

-- MIRROR_STEP's strike, from behind the target where she blinked to (chargeMirrorStep): a
-- teal lance stabbing through it, and a crit-bright burst of teal and gilt sparks.
local function playMirrorStep(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local target = args.Target()
	local behind = behindTarget(ctx, target)
	local impact = recipe.Impact or 2.4
	local at = ctx.ArriveAt
	VfxPrimitives.Lance(pool, behind, target + (target - behind).Unit * 2.2, 0.55, palette, at, 0.05, 0.12, 0.3)
	VfxPrimitives.Burst(pool, target, palette.Core, impact * 1.3, at, 0.35)
	VfxPrimitives.Burst(pool, target, palette.Primary, impact * 1.8, at + 0.04, 0.4)
	VfxPrimitives.Flare(pool, fixed(target), 4.5, palette.Core, at, 0.3)
	VfxPrimitives.Motes(pool, target, palette.Secondary, at, 12, 0.6)
	VfxPrimitives.Motes(pool, target, palette.Primary, at, 8, 0.5)
	shake(ctx, at)
end

-- Shatterdance: five glass copies of Nyx (MirrorClones) stand in a ring around the target, each
-- in front of a mirror pane. On each damage tick one winds up, lunges in, slashes across the
-- target and shatters with its pane. Deterministic from the cue, so the charge (which raises the
-- panes and clones) and the strike use the same places.
local CLONE_RADIUS = 4.4
local PANE_RADIUS = 5.4
local CLONE_LUNGE = 1.7 -- how close to the target a clone's lunge ends
local CLONE_WINDUP = 0.2
local CLONE_HOLD = 0.14 -- strike pose held before the clone shatters
local CLONE_FADE_IN = 0.25

local function ringAngles(args: PlayArgs, count: number): { number }
	local spin = (args.Cue.NetId % 360) * math.pi / 180
	local out = table.create(count)
	for i = 1, count do
		table.insert(out, spin + (i - 1) / count * math.pi * 2)
	end
	return out
end

local function ringPoint(center: Vector3, angle: number, radius: number): Vector3
	return center + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
end

local function drawPane(pool: VfxPool.VfxPool, palette: Palette, pane: Vector3, center: Vector3, startAt: number, endAt: number, grow: number)
	local facing = Vector3.new(center.X - pane.X, 0, center.Z - pane.Z)
	if facing.Magnitude < 1e-3 then
		return
	end
	local frame = CFrame.lookAt(pane, pane + facing) * CFrame.Angles(0, math.pi / 2, 0)
	VfxPrimitives.Disc(pool, { CFrame = frame, Radius = 2.1, Color = palette.Secondary, StartAt = startAt, EndAt = endAt, Grow = grow, Transparency = 0.5 })
	VfxPrimitives.Disc(pool, { CFrame = frame * CFrame.new(0.05, 0, 0), Radius = 1.85, Color = palette.Primary, StartAt = startAt, EndAt = endAt, Grow = grow, Transparency = 0.35 })
end

-- The clones' poses, from the hero's own clips: ready (Idle), wind-up and strike (Gilt Cut).
local function clonePoses(args: PlayArgs): ({ [string]: CFrame }, { [string]: CFrame }, { [string]: CFrame })
	local idle = HeroClips.Get(args.HeroId, args.WeaponType, "Idle")
	local cut = HeroClips.Get(args.HeroId, args.WeaponType, "AttackBasic")
	local ready = if idle then HeroAnimator.Sample(idle, 0) else {}
	local windup = if cut then HeroAnimator.Sample(cut, 0.25) else ready
	local strike = if cut then HeroAnimator.Sample(cut, 0.56) else ready
	return ready, windup, strike
end

-- Height of the rig's pivot above its feet, so clones stand on the ground under the target.
local function pivotHeight(args: PlayArgs): number
	local rig = args.Rig
	if rig and args.Self then
		return math.clamp(rig:GetPivot().Position.Y - args.Self().Y, 1, 6)
	end
	return 3
end

type ClonePlan = { Clones: { MirrorClones.Clone? }, Expire: number }
-- Clones raised by a charge, waiting for that cue's strike (keyed by the attacker's NetId).
local pendingClones: { [number]: ClonePlan } = {}

local function destroyPlan(plan: ClonePlan)
	for _, clone in plan.Clones do
		if clone then
			clone.Destroy()
		end
	end
end

-- Raises the clones around `center`, fading in from `appearAt`, in the ready pose.
local function raiseClones(pool: VfxPool.VfxPool, args: PlayArgs, palette: Palette, center: Vector3, count: number, appearAt: number): ClonePlan
	local rig = args.Rig
	local clones: { MirrorClones.Clone? } = {}
	if rig and rig.Parent then
		local ground = Vector3.new(center.X, args.Cue.Aim.Y + pivotHeight(args), center.Z)
		local ready = clonePoses(args)
		for i, angle in ringAngles(args, count) do
			local spot = ringPoint(ground, angle, CLONE_RADIUS)
			local clone = MirrorClones.Make(rig, pool.Folder, palette.Primary, palette.Secondary)
			if clone then
				clone.Pose(CFrame.lookAt(spot, Vector3.new(ground.X, spot.Y, ground.Z)), ready)
			end
			clones[i] = clone
		end
		pool:Run({
			Update = function(now: number): boolean
				local t = VfxMath.Progress(appearAt, appearAt + CLONE_FADE_IN, now)
				for _, clone in clones do
					if clone then
						clone.Fade(1 - t)
					end
				end
				return t >= 1
			end,
		})
	end
	return { Clones = clones, Expire = appearAt + 4 }
end

-- One clone's cut: wind up toward the target, lunge in and slash at `hitAt`, hold, then fade as
-- it shatters.
local function cloneCut(pool: VfxPool.VfxPool, clone: MirrorClones.Clone, home: CFrame, center: Vector3, poses: { any }, hitAt: number)
	local ready, windup, strike = poses[1], poses[2], poses[3]
	local target = Vector3.new(center.X, home.Position.Y, center.Z)
	local towards = (target - home.Position)
	local lungeTo = if towards.Magnitude > CLONE_LUNGE then target - towards.Unit * CLONE_LUNGE else home.Position
	local state = 0
	pool:Run({
		Update = function(now: number): boolean
			if now < hitAt - CLONE_WINDUP then
				return false
			elseif now < hitAt then
				if state < 1 then
					state = 1
					clone.Pose(home, windup)
				end
				return false
			elseif now < hitAt + CLONE_HOLD then
				local t = VfxMath.Progress(hitAt, hitAt + 0.08, now)
				local frame = CFrame.lookAt(home.Position:Lerp(lungeTo, t), target)
				if state < 2 then
					state = 2
					clone.Pose(frame, strike)
				else
					clone.Move(frame)
				end
				return false
			end
			local t = VfxMath.Progress(hitAt + CLONE_HOLD, hitAt + CLONE_HOLD + 0.18, now)
			clone.Fade(t)
			return t >= 1
		end,
		Cleanup = function()
			clone.Destroy()
		end,
	})
	local _ = ready
end

-- SHATTERDANCE: mirror panes and five glass clones of Nyx stand around the target (raised at
-- the charge). On each damage tick one clone winds up, lunges in and slashes across the target,
-- then shatters with its pane in glass and gilt. After the last cut a shockwave rolls out over
-- the skill's radius with a big gilt flash.
local function playShatterdance(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local center = args.Target()
	local ticks, gap = tierTicks(args, "Skill")
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, if gap > 0 then gap else 0.15)
	local angles = ringAngles(args, #waves)
	local impact = recipe.Impact or 3
	local plan = pendingClones[args.Cue.NetId]
	pendingClones[args.Cue.NetId] = nil
	if not plan then
		plan = raiseClones(pool, args, palette, center, #waves, ctx.StartAt - CLONE_WINDUP)
	end
	local ground = Vector3.new(center.X, args.Cue.Aim.Y + pivotHeight(args), center.Z)
	local ready, windup, strike = clonePoses(args)
	local poses = { ready, windup, strike }
	for i, hitAt in waves do
		local angle = angles[i]
		local pane = ringPoint(center, angle, PANE_RADIUS)
		drawPane(pool, palette, pane, center, ctx.StartAt, hitAt + 0.1, 1)
		local clone = plan.Clones[i]
		local spot = ringPoint(ground, angle, CLONE_RADIUS)
		if clone then
			cloneCut(pool, clone, CFrame.lookAt(spot, Vector3.new(ground.X, spot.Y, ground.Z)), center, poses, hitAt)
		end
		local frame = CFrame.lookAt(center, center + (center - spot)) * CFrame.Angles(0, 0, math.rad(if i % 2 == 0 then 38 else -38))
		VfxPrimitives.SlashArc(pool, frame, 2.8 * SLASH_SIZE, if i % 2 == 0 then palette.Primary else palette.Secondary, hitAt, 0.32)
		VfxPrimitives.Burst(pool, center, palette.Core, impact * 0.6, hitAt, 0.2)
		-- The clone and its pane shatter.
		local shatterAt = hitAt + CLONE_HOLD
		local shardAt = spot:Lerp(Vector3.new(center.X, spot.Y, center.Z), 0.5)
		VfxPrimitives.Burst(pool, shardAt, palette.Primary, 3.2, shatterAt, 0.35)
		VfxPrimitives.Flare(pool, fixed(shardAt), 3.6, palette.Core, shatterAt, 0.25)
		VfxPrimitives.Motes(pool, shardAt, palette.Core, shatterAt, 10, 0.6)
		VfxPrimitives.Burst(pool, pane, palette.Secondary, 2.4, hitAt + 0.1, 0.3)
		VfxPrimitives.Motes(pool, pane, palette.Secondary, hitAt + 0.1, 6, 0.5)
	end
	local finale = waves[#waves] + CLONE_HOLD + 0.08
	local floor = Vector3.new(center.X, args.Cue.Aim.Y, center.Z)
	VfxPrimitives.Ring(pool, { Center = floor, From = 1, To = recipe.Radius or 12, Color = palette.Primary, StartAt = finale, EndAt = finale + 0.55, Width = 1.2 })
	VfxPrimitives.Ring(pool, { Center = floor, From = 0.5, To = (recipe.Radius or 12) * 0.7, Color = palette.Secondary, StartAt = finale + 0.06, EndAt = finale + 0.6, Width = 0.7 })
	VfxPrimitives.Flare(pool, fixed(center), 8, palette.Secondary, finale, 0.45)
	VfxPrimitives.Burst(pool, center, palette.Core, impact * 1.4, finale, 0.4)
	VfxPrimitives.Motes(pool, center, palette.Secondary, finale, 16, 0.8)
	shake(ctx, waves[1])
	shake(ctx, finale)
end

-- REFRACTION: a glass prism flies from the staff tip and strikes the target in a burst of light
-- inside a spinning triangle of glass rings; it splits into three shards that fly on to the
-- (up to) three enemies the server carried the hit to, nearest first, each trailing a ribbon of
-- light and landing in a flash (Seraphine's Refraction).
local function playRefraction(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local impact = recipe.Impact or 2.6
	playProjectile(ctx)
	local target = args.Target
	local at = ctx.ArriveAt
	local aim = target()
	local from = originOf(args, recipe)
	local direction = aim - from
	-- The prism breaks: three glass rings at a third of a turn to each other, a white core flash
	-- and a gilt glint, a ground shockwave and sparks.
	for i = 0, 2 do
		local tilt = CFrame.Angles(0, 0, i * math.pi * 2 / 3)
		local axis = if direction.Magnitude > 1e-3 then (CFrame.lookAt(aim, aim + direction) * tilt).UpVector else Vector3.yAxis
		VfxPrimitives.FlightRing(pool, aim, axis, 2.6 + 0.4 * i, if i == 1 then palette.Secondary else palette.Core, at + 0.03 * i)
	end
	bigHit(pool, palette, aim, impact, at)
	VfxPrimitives.Flare(pool, target, impact * 2.4, palette.Core, at, 0.3)
	local shard = projectile({ Style = "BOLT", Projectile = "SHARD", Scale = (recipe.Scale or 1) * 0.9, Trail = 0.3 } :: any, palette)
	afterHits(ctx, "HIT", target, recipe.Radius or 14, function(points: { Vector3 })
		local origin = target()
		local now = at + HIT_LOOKUP_DELAY
		local others = {}
		for _, point in points do
			if VfxMath.Distance(point, origin) > 1.5 then
				table.insert(others, point)
			end
		end
		table.sort(others, function(a: Vector3, b: Vector3): boolean
			return VfxMath.Distance(a, origin) < VfxMath.Distance(b, origin)
		end)
		for i = 1, math.min(#others, recipe.Bounces or 3) do
			local point = others[i] + Vector3.new(0, 1.5, 0)
			local travel = math.clamp(VfxMath.Distance(origin, point) / 45, 0.18, 0.35)
			local leave = now + 0.04 * (i - 1)
			VfxPrimitives.Ribbon(pool, { From = origin, To = point, StartAt = leave, EndAt = leave + travel, Width = 0.55,
				Inner = palette.Core, Outer = palette.Primary, Linger = 0.5, Seed = args.Cue.NetId + i })
			fly(pool, shard, origin, fixed(point), leave, leave + travel, 0.9, function(hit: Vector3)
				VfxPrimitives.Burst(pool, hit, palette.Primary, impact * 0.9, leave + travel, 0.3)
				VfxPrimitives.Flare(pool, fixed(hit), impact * 1.3, palette.Core, leave + travel, 0.25)
				VfxPrimitives.Motes(pool, hit, palette.Secondary, leave + travel, 6, 0.5)
			end)
		end
	end)
	shake(ctx, at)
end

-- HALL_OF_MIRRORS: four mirror crystals burst up around the target (a tall crystal and a mirror
-- pane facing in at each corner) over a glowing floor ring, and fire for the whole skill: on
-- every server damage tick each crystal shoots a beam into the target, the beams meet in a
-- flash, and thinner beams strike every enemy inside the area. On the last tick the crystals
-- shatter and a shockwave rolls out (Seraphine's Hall of Mirrors).
local HALL_CRYSTAL_RADIUS = 7
local function playHallOfMirrors(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local radius = recipe.Radius or 16
	local impact = recipe.Impact or 3
	local count = recipe.Spikes or 4
	local ticks, gap = tierTicks(args, "Skill")
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, if gap > 0 then gap else 0.5)
	local riseAt = ctx.StartAt
	local last = waves[#waves]
	local finale = last + 0.25
	local floor: Vector3 = args.Cue.Aim
	local hold = finale - riseAt
	-- The hall: a floor sigil over the area and a ring marking its edge, for the whole skill.
	VfxPrimitives.Sigil(pool, floor, radius * 0.9, palette, riseAt, finale)
	VfxPrimitives.Ring(pool, { Center = floor, From = 1, To = radius, Color = palette.Secondary, StartAt = riseAt, EndAt = riseAt + 0.5, Width = 1.0 })
	local crystals = {}
	for i, angle in ringAngles(args, count) do
		local base = ringPoint(floor, angle, HALL_CRYSTAL_RADIUS)
		VfxPrimitives.Spike(pool, base, 6, palette.Primary, riseAt + 0.06 * i, hold - 0.06 * i, i)
		VfxPrimitives.Spike(pool, base + Vector3.new(0.6, 0, 0.4), 3.6, palette.Core, riseAt + 0.06 * i + 0.04, hold - 0.06 * i, i + 11)
		drawPane(pool, palette, base + Vector3.new(0, 3.2, 0), floor + Vector3.new(0, 3.2, 0), riseAt + 0.06 * i, finale, 0.2)
		VfxPrimitives.Burst(pool, base + Vector3.new(0, 1, 0), palette.Secondary, 3, riseAt + 0.06 * i, 0.3)
		VfxPrimitives.Motes(pool, base, palette.Core, riseAt + 0.06 * i, 6, 0.6)
		table.insert(crystals, base + Vector3.new(0, 4.6, 0))
	end
	shake(ctx, riseAt)
	-- The pulses: every crystal fires into the target, then at every enemy in the hall.
	for w, hitAt in waves do
		local center = args.Target()
		for i, crystal in crystals do
			VfxPrimitives.Lance(pool, crystal, center, 0.9, palette, hitAt - 0.08, 0.08, 0.1, 0.18)
			VfxPrimitives.Flare(pool, fixed(crystal), 2.4, palette.Core, hitAt - 0.08, 0.2)
		end
		VfxPrimitives.Burst(pool, center, palette.Core, impact * 0.8, hitAt, 0.22)
		VfxPrimitives.Flare(pool, args.Target, impact * 1.6, palette.Secondary, hitAt, 0.22)
		local enemies = if args.Enemies then args.Enemies(floor, radius) else {}
		local drawn = 0
		for k, enemy in enemies do
			local body = enemy + Vector3.new(0, 1.5, 0)
			if VfxMath.Distance(body, center) > 2 and drawn < 8 then
				drawn += 1
				local crystal = crystals[(k + w) % #crystals + 1]
				VfxPrimitives.Beam(pool, crystal, body, palette.Primary, hitAt, 0.2, k + w)
				VfxPrimitives.Burst(pool, body, palette.Primary, impact * 0.45, hitAt, 0.2)
			end
		end
	end
	-- The finale: the crystals shatter and a shockwave crosses the hall.
	for _, crystal in crystals do
		VfxPrimitives.Burst(pool, crystal, palette.Primary, 4, finale, 0.4)
		VfxPrimitives.Flare(pool, fixed(crystal), 4, palette.Core, finale, 0.3)
		VfxPrimitives.Motes(pool, crystal, palette.Secondary, finale, 10, 0.7)
	end
	VfxPrimitives.Ring(pool, { Center = floor, From = 1, To = radius, Color = palette.Primary, StartAt = finale, EndAt = finale + 0.6, Width = 1.2 })
	bigHit(pool, palette, args.Target(), impact, finale)
	shake(ctx, finale)
end

-- WAKE (Han's Abyssal Wake): he flashes from point to point round the skill circle, one flash per
-- server damage tick, alternating low leaps and cuts high in the air. The points walk an
-- eight-pointed star (135 degrees apart), so every streak cuts back through the middle; the
-- first leaves from where he stands and crosses the target. Each flash draws a streak of light
-- from the last point, a crescent where it crosses the circle, a burst where he lands, and a
-- crescent rain inside the circle; he is drawn at each point (PlayArgs.Blink) with glowing
-- trails on his body and blades and a fading afterimage left behind, then flashes home.
-- Cosmetic: the server never moves him.
local WAKE_AIR = { 0.8, 4.5, 1.2, 5.8, 0.6, 3.6, 1.4, 6.2 } -- each flash's height off the ground
local WAKE_RING = 0.72 -- flash points, as a fraction of the radius
local WAKE_AFTERIMAGES = 3 -- glass copies cycled through the flash points
local WAKE_AFTERIMAGE_FADE = 0.24
local WAKE_TRAIL_LIFE = 0.35

-- Glowing trails on the rendered rig (body and both hands) between `from` and `to`. A rig that
-- is redrawn somewhere else draws its trail straight across the gap, so each flash leaves a streak.
local function rigTrails(pool: VfxPool.VfxPool, rig: Model?, palette: Palette, from: number, to: number)
	if not rig or not rig.Parent then
		return
	end
	local made: { Instance } = {}
	local trails: { Trail } = {}
	local function add(partName: string, half: number, width: number, color: Color3)
		local part = rig:FindFirstChild(partName)
		if not part or not part:IsA("BasePart") then
			return
		end
		local a0 = Instance.new("Attachment")
		a0.Name = "WakeTrailTop"
		a0.Position = Vector3.new(0, half, 0)
		a0.Parent = part
		local a1 = Instance.new("Attachment")
		a1.Name = "WakeTrailBottom"
		a1.Position = Vector3.new(0, -half, 0)
		a1.Parent = part
		local trail = Instance.new("Trail")
		trail.Name = "WakeTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.FaceCamera = true
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.Lifetime = WAKE_TRAIL_LIFE
		trail.MinLength = 0.02
		trail.Color = ColorSequence.new(palette.Core, color)
		trail.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.5, 0.45), NumberSequenceKeypoint.new(1, 1) })
		trail.WidthScale = NumberSequence.new(width, 0.15)
		trail.Enabled = false
		trail.Parent = part
		table.insert(made, a0)
		table.insert(made, a1)
		table.insert(made, trail)
		table.insert(trails, trail)
	end
	add("UpperTorso", 0.9, 1, palette.Primary)
	add("RightHand", 0.35, 0.8, palette.Primary)
	add("LeftHand", 0.35, 0.8, palette.Primary)
	pool:Run({
		Update = function(now: number): boolean
			local on = now >= from and now < to
			for _, trail in trails do
				if trail.Enabled ~= on then
					trail.Enabled = on
				end
			end
			return now >= to + WAKE_TRAIL_LIFE
		end,
		Cleanup = function()
			for _, inst in made do
				inst:Destroy()
			end
		end,
	})
end

local function playWake(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local cue = args.Cue
	local center: Vector3 = cue.Aim
	local radius = recipe.Radius or 12
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Skill)
	gap = if gap > 0 then gap else 0.1
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, gap)
	local first, last = waves[1], waves[#waves]
	local back = last + gap
	local linger = recipe.Linger or 0.35
	local up = Vector3.new(0, 1.6, 0)
	local lift = pivotHeight(args) -- the rig's pivot above its feet, for the afterimages

	-- The flash points: an eight-pointed star round the circle, the first across the target
	-- from where he stands, alternating low leaps and high cuts.
	local home = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local away = Vector3.new(home.X - center.X, 0, home.Z - center.Z)
	local start = if away.Magnitude > 1e-3 then math.atan2(away.Z, away.X) + math.pi else 0
	local points: { Vector3 } = {}
	local yaws: { number } = {}
	for k = 1, #waves do
		local angle = start + (k - 1) * math.rad(135)
		local spot = center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * (radius * WAKE_RING)
		points[k] = spot + Vector3.new(0, WAKE_AIR[(k - 1) % #WAKE_AIR + 1], 0)
		local face = Vector3.new(center.X - spot.X, 0, center.Z - spot.Z)
		yaws[k] = if face.Magnitude > 1e-3 then math.atan2(-face.X, -face.Z) else 0
	end

	-- The wake: a dark disc with a blue rim, held until he flashes home.
	local ground = CFrame.new(center + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT
	VfxPrimitives.Disc(pool, { CFrame = ground, Radius = radius, Color = palette.Secondary, StartAt = first - 0.05, EndAt = back + linger, Grow = 0.25, Transparency = 0.3 })
	VfxPrimitives.Ring(pool, { Center = center, From = 1, To = radius, Color = palette.Primary, StartAt = first, EndAt = first + 0.3, Width = 0.5 })
	VfxPrimitives.Ring(pool, { Center = center, From = radius * 0.96, To = radius, Color = palette.Primary, StartAt = first + 0.28, EndAt = back + linger, Width = 0.35 })

	-- He vanishes from where he stands.
	VfxPrimitives.Burst(pool, home + up, palette.Primary, 3, first - 0.02, 0.3)
	VfxPrimitives.Flare(pool, fixed(home + up), 4.2, palette.Core, first - 0.02, 0.25)
	VfxPrimitives.Motes(pool, home + up, palette.Primary, first, 8, 0.5)

	-- His afterimages (copied before the trails go on him), and trails on him while he flashes.
	local rig = args.Rig
	local skillClip = HeroClips.Get(args.HeroId, args.WeaponType, "AttackSkill")
	local images: { MirrorClones.Clone } = {}
	if rig and rig.Parent and skillClip then
		for i = 1, WAKE_AFTERIMAGES do
			local clone = MirrorClones.Make(rig, pool.Folder, palette.Primary, palette.Core)
			if clone then
				clone.Fade(1)
				table.insert(images, clone)
			end
		end
	end
	rigTrails(pool, rig, palette, first - 0.03, back + 0.05)

	local perWave = recipe.Slashes or 3
	local seedBase = (cue.NetId % 89) * 0.41
	local previous = home + Vector3.new(0, 0.6, 0)
	for k, waveAt in waves do
		local point = points[k]
		local leaveAt = waves[k + 1] or back
		-- The streak from the last point, and the crescent where it crosses the circle.
		VfxPrimitives.Ribbon(pool, { From = previous + up, To = point + up, StartAt = waveAt - 0.04, EndAt = waveAt, Width = 0.9,
			Inner = palette.Core, Outer = palette.Primary, Linger = 0.4, Seed = cue.NetId + k })
		VfxPrimitives.Beam(pool, previous + up, point + up, palette.Primary, waveAt - 0.04, 0.16, (cue.NetId + k) % 13)
		local path = (point - previous)
		local mid = (previous + point) / 2 + up
		if path.Magnitude > 1e-3 then
			local frame = CFrame.lookAt(mid, mid + path.Unit) * CFrame.Angles(0, 0, math.rad(if k % 2 == 0 then 50 else -50))
			VfxPrimitives.SlashArc(pool, frame, radius * 0.34 * SLASH_SIZE, if k % 3 == 0 then palette.Core else palette.Primary, waveAt - 0.02, 0.3)
			VfxPrimitives.SlashArc(pool, frame * CFrame.new(0, -0.1, 0.25), radius * 0.38 * SLASH_SIZE, palette.Secondary, waveAt, 0.4)
		end
		-- Where he lands: a flash and a ring of light around him.
		VfxPrimitives.Burst(pool, point + up, palette.Primary, 2.2, waveAt, 0.22)
		VfxPrimitives.Flare(pool, fixed(point + up), 3.4, palette.Core, waveAt, 0.18)
		VfxPrimitives.FlightRing(pool, point + up, path, 1.8, palette.Primary, waveAt)
		if args.Blink then
			args.Blink(point, yaws[k], waveAt, leaveAt)
		end
		if args.Sfx then
			args.Sfx("BlinkVanish", point + up, math.max(0, waveAt - args.Now), 0.9 + 0.06 * (k % 4), 0.45)
		end
		-- The afterimage he leaves at this point as he flashes on.
		local image = images[(k - 1) % math.max(1, #images) + 1]
		if image and skillClip then
			local fraction = math.clamp((waveAt + 0.25 * gap - cue.StartServerTime) / math.max(0.05, cue.CastSeconds), 0, 1)
			local frame = CFrame.new(point + Vector3.new(0, lift, 0)) * CFrame.Angles(0, yaws[k], 0)
			local pose = HeroAnimator.Sample(skillClip, fraction)
			local shown = false
			pool:Run({
				Update = function(now: number): boolean
					if now < leaveAt then
						return false
					end
					if not shown then
						shown = true
						image.Pose(frame, pose)
					end
					local t = VfxMath.Progress(leaveAt, leaveAt + WAKE_AFTERIMAGE_FADE, now)
					image.Fade(0.35 + 0.65 * t)
					return t >= 1
				end,
			})
		end
		-- The cuts he leaves inside the circle.
		for i, spot in VfxMath.RainPoints(center, radius * 0.92, perWave, seedBase + k * 2.1) do
			local yaw = seedBase + k * 1.3 + i * 2.4
			local roll = math.rad(if (i + k) % 2 == 0 then 38 else -38)
			local frame = CFrame.new(spot + up) * CFrame.Angles(0, yaw, roll)
			local size = radius * (0.18 + 0.05 * ((i + k) % 3)) * SLASH_SIZE
			VfxPrimitives.SlashArc(pool, frame, size, if (i + k) % 3 == 0 then palette.Core else palette.Primary, waveAt + 0.02 + i * 0.012, 0.3)
		end
		previous = point
	end
	if #images > 0 then
		pool:Run({
			Update = function(now: number): boolean
				return now >= back + WAKE_AFTERIMAGE_FADE + 0.1
			end,
			Cleanup = function()
				for _, image in images do
					image.Destroy()
				end
			end,
		})
	end

	-- He flashes home: a streak back, a burst where he lands, and the circle's last shockwave.
	VfxPrimitives.Ribbon(pool, { From = previous + up, To = home + up, StartAt = back - 0.03, EndAt = back + 0.02, Width = 1.0,
		Inner = palette.Core, Outer = palette.Primary, Linger = 0.45, Seed = cue.NetId + 31 })
	VfxPrimitives.Burst(pool, home + up, palette.Secondary, 3.2, back + 0.02, 0.35)
	VfxPrimitives.Motes(pool, home + up, palette.Core, back + 0.02, 12, 0.6)
	VfxPrimitives.Burst(pool, center + up, palette.Core, recipe.Impact or 3, last, 0.3)
	shockwave(pool, palette, center, radius, last + 0.05, 3)
	VfxPrimitives.Ring(pool, { Center = center, From = radius * 0.4, To = radius * 1.05, Color = palette.Core, StartAt = back, EndAt = back + linger, Width = 0.6 })
	shake(ctx, first)
	shake(ctx, last)
end

-- CRYSTALS: a cluster of crystal spikes at the centre, then one under each enemy the server hit.
local function playCrystals(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local center: Vector3 = ctx.Args.Cue.Aim
	local radius = recipe.Radius or 18
	local hold = recipe.Linger or 1.2
	local at = ctx.ArriveAt
	local count = recipe.Spikes or 5
	VfxPrimitives.Spike(pool, center, 5, palette.Primary, at, hold, 0)
	for i = 1, count - 1 do
		local angle = i / (count - 1) * math.pi * 2
		VfxPrimitives.Spike(pool, center + Vector3.new(math.cos(angle) * 1.6, 0, math.sin(angle) * 1.6), 3.2, palette.Primary, at + 0.04 * i, hold, i)
	end
	VfxPrimitives.Ring(pool, { Center = center, From = 1, To = radius, Color = palette.Secondary, StartAt = at, EndAt = at + 0.5, Width = 1.0 })
	pop(pool, palette, center + Vector3.new(0, 2.5, 0), recipe.Impact or 3, at, 3)
	shockwave(pool, palette, center, radius * 0.7, at + 0.06, 3)
	-- The cluster shatters as it fades.
	VfxPrimitives.Burst(pool, center + Vector3.new(0, 2.5, 0), palette.Secondary, 3.4, at + hold, 0.3)
	VfxPrimitives.Motes(pool, center + Vector3.new(0, 2.5, 0), palette.Primary, at + hold, 8, 0.6)
	afterHits(ctx, "HIT", fixed(ctx.Args.Cue.Aim), radius, function(points: { Vector3 })
		local now = at + HIT_LOOKUP_DELAY
		for i, point in points do
			if i > 10 then
				break
			end
			VfxPrimitives.Spike(pool, point, 3.6, palette.Primary, now + 0.03 * i, hold * 0.8, i + 7)
			VfxPrimitives.Burst(pool, point + Vector3.new(0, 1.5, 0), palette.Core, 1.6, now + 0.03 * i, 0.15)
		end
	end)
	shake(ctx, at)
end

-- PILLAR: a column of fire or light reaches down onto the aim point, bursts, and leaves burning
-- ground for the skill's linger time.
local function playPillar(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local center: Vector3 = ctx.Args.Cue.Aim
	local radius = recipe.Radius or 20
	local at = ctx.ArriveAt
	local linger = recipe.Linger or 3
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(center + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.4, Color = palette.Secondary, StartAt = ctx.StartAt, EndAt = at, Grow = 0.3, Transparency = 0.55 })
	VfxPrimitives.Pillar(pool, center, radius * 0.18, recipe.PillarHeight or 40, palette.Primary, ctx.StartAt, at, 0.5)
	VfxPrimitives.Pillar(pool, center, radius * 0.08, (recipe.PillarHeight or 40) * 1.1, palette.Core, ctx.StartAt, at, 0.3)
	pop(pool, palette, center + Vector3.new(0, 2, 0), recipe.Impact or 4, at, 3)
	shockwave(pool, palette, center, radius, at, 3)
	VfxPrimitives.Motes(pool, center + Vector3.new(0, 1, 0), palette.Primary, at + 0.2, 10, 1.2)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(center + Vector3.new(0, 0.2, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.8, Color = palette.Primary, StartAt = at, EndAt = at + linger, Grow = 0.4, Transparency = 0.5 })
	shake(ctx, at)
end

-- SANCTUARY: a healing circle around the healer and a column of light on every squad hero.
local function playSanctuary(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local self = ctx.Args.Self or function(): Vector3
		return ctx.Args.Origin
	end
	local center = self()
	local radius = recipe.Radius or 25
	local at = ctx.ArriveAt
	local linger = recipe.Linger or 1.2
	VfxPrimitives.Sigil(pool, center, radius, palette, ctx.StartAt, at + linger)
	VfxPrimitives.Ring(pool, { Center = center, From = 1, To = radius, Color = palette.Secondary, StartAt = at, EndAt = at + 0.6, Width = 1.0 })
	VfxPrimitives.Flare(pool, fixed(chest(center)), 7, palette.Core, at, 0.4)
	local allies = if ctx.Args.Allies then ctx.Args.Allies() else { self() }
	for i, ally in allies do
		local landAt = at + 0.04 * i
		VfxPrimitives.Pillar(pool, ally, 1.2, recipe.PillarHeight or 14, palette.Secondary, at, landAt + 0.15, linger)
		VfxPrimitives.Ring(pool, { Center = ally, From = 0.5, To = 3.5, Color = palette.Primary, StartAt = landAt + 0.15, EndAt = landAt + 0.6, Width = 0.45 })
		VfxPrimitives.Flare(pool, fixed(chest(ally)), 3, palette.Core, landAt + 0.15, 0.3)
		VfxPrimitives.Motes(pool, chest(ally), palette.Primary, landAt + 0.1, 8, 1.0)
	end
end

-- Liora (Battle Pass) ------------------------------------------------------------------------

-- TWIN_WICKS: two lantern flames leave the tome side by side and curl in on the target, one
-- high and one low, landing together; then a mote flies from Liora to each ally the server
-- healed and blooms on them.
local function playTwinWicks(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local from = originOf(args, recipe)
	local impact = recipe.Impact or 2.2
	local side = heading(ctx):Cross(Vector3.yAxis)
	local lift = VfxMath.ArcLift(from, args.Cue.Aim, recipe.Arc)
	local body = projectile(recipe, palette)
	VfxPrimitives.Burst(pool, from, palette.Core, math.max(0.5, impact * 0.35), ctx.StartAt, 0.12)
	for i, offset in { -1.1, 1.1 } do
		local start = from + side * offset
		fly(pool, body, start, args.Target, ctx.StartAt, ctx.ArriveAt, lift + (if i == 1 then 1.6 else 0.3), function(at: Vector3)
			if i == 1 then
				pop(pool, palette, at, impact, ctx.ArriveAt, 2)
				VfxPrimitives.Flare(pool, fixed(at), impact * 1.6, palette.Core, ctx.ArriveAt, 0.25)
			end
		end)
	end
	local self = args.Self or function(): Vector3
		return args.Origin
	end
	local mote = projectile({ Style = "BOLT", Projectile = "ORB", Scale = 0.55, Trail = 0.25 } :: any, palette)
	afterHits(ctx, "HEAL", self, 40, function(points: { Vector3 })
		local now = ctx.ArriveAt + HIT_LOOKUP_DELAY
		for i, point in points do
			local leave = now + 0.06 * (i - 1)
			local land = leave + math.clamp(VfxMath.Distance(chest(self()), chest(point)) / 45, 0.15, 0.45)
			fly(pool, mote, chest(self()), fixed(chest(point)), leave, land, 2.2, function(at: Vector3)
				VfxPrimitives.Ring(pool, { Center = point, From = 0.4, To = 3, Color = palette.Secondary, StartAt = land, EndAt = land + 0.45, Width = 0.4 })
				VfxPrimitives.Flare(pool, fixed(at), 2.6, palette.Core, land, 0.3)
				VfxPrimitives.Motes(pool, at, palette.Primary, land, 6, 0.8)
			end)
		end
	end)
end

-- ROAD_HOME: Liora raises her lantern. A warm column comes down on her, a sigil opens at her
-- feet and a slow shockwave rolls out, and a shaft of lantern light lands on every squad hero.
-- The Waystone lanterns themselves arrive as the server's WAYSTONE messages (PlayWaystone).
local function playRoadHome(ctx: Context)
	local pool, recipe, palette = ctx.Pool, ctx.Recipe, ctx.Palette
	local self = ctx.Args.Self or function(): Vector3
		return ctx.Args.Origin
	end
	local center = self()
	local at = ctx.ArriveAt
	local linger = recipe.Linger or 1.4
	local lamp = center + Vector3.new(0, 5.5, 0)
	VfxPrimitives.Orb(pool, { Center = fixed(lamp), Diameter = function(now: number): number
		return 1.6 * VfxMath.Progress(ctx.StartAt, at, now) * (1 - VfxMath.Progress(at + linger * 0.6, at + linger, now))
	end, Color = palette.Primary, Neon = true, Transparency = 0.15, StartAt = ctx.StartAt, EndAt = at + linger })
	VfxPrimitives.Flare(pool, fixed(lamp), 9, palette.Core, at, 0.5)
	VfxPrimitives.Pillar(pool, center, 1.6, recipe.PillarHeight or 16, palette.Primary, ctx.StartAt, at, linger)
	VfxPrimitives.Sigil(pool, center, 7, palette, ctx.StartAt, at + linger)
	shockwave(pool, palette, center, 16, at, 3)
	local allies = if ctx.Args.Allies then ctx.Args.Allies() else { center }
	for i, ally in allies do
		local landAt = at + 0.05 * i
		VfxPrimitives.Pillar(pool, ally, 1.1, recipe.PillarHeight or 16, palette.Secondary, at, landAt + 0.15, linger)
		VfxPrimitives.Ring(pool, { Center = ally, From = 0.5, To = 3.5, Color = palette.Primary, StartAt = landAt + 0.15, EndAt = landAt + 0.6, Width = 0.45 })
		VfxPrimitives.Flare(pool, fixed(chest(ally)), 3, palette.Core, landAt + 0.15, 0.3)
		VfxPrimitives.Motes(pool, chest(ally), palette.Primary, landAt + 0.1, 8, 1.0)
	end
	shake(ctx, at)
end

-- Vane (docs/vane-spell-animations-plan.md §3) -----------------------------------------------

local UP = Vector3.new(0, 2, 0)
local STREAKS_PER_WAVE = 8

-- Unit direction and far end of a BEAM: from the attacker's feet through the target, `length`
-- studs, flat (the server's BEAM_LINE segment, HeroSkillEffects).
function SkillVfx.BeamLine(feet: Vector3, target: Vector3, length: number): (Vector3, Vector3)
	local flat = Vector3.new(target.X - feet.X, 0, target.Z - feet.Z)
	local direction = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	return direction, feet + direction * length
end

-- BEAM: an instant straight laser off the staff tip, through the target and out to the kit's
-- length. A muzzle shockwave, jagged arcs wrapping the core, a swallowed hit on every mob the
-- server reports along it (rippling outward with distance) and a fading afterimage.
local function playBeam(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = ctx.ArriveAt
	local feet = if args.Self then args.Self() else args.Origin - UP
	local length = recipe.Length or 36
	local width = recipe.Width or 4
	local direction, far = SkillVfx.BeamLine(feet, args.Target(), length)
	local muzzle = originOf(args, recipe)
	local tail = far + UP
	VfxPrimitives.Lance(pool, muzzle, tail, width * 0.55, palette, at, 0.06, 0.08, recipe.Linger or 0.3)
	VfxPrimitives.Beam(pool, muzzle, tail, palette.Primary, at, 0.22, args.Cue.NetId % 13)
	VfxPrimitives.Beam(pool, muzzle, tail, palette.Accent or palette.Core, at + 0.03, 0.18, args.Cue.NetId % 7 + 5)
	VfxPrimitives.Burst(pool, muzzle, palette.Core, 1.4, at, 0.12)
	VfxPrimitives.FlightRing(pool, muzzle + direction * 0.6, direction, 1.2, palette.Core, at)
	VfxPrimitives.FlightRing(pool, muzzle + direction * 1.4, direction, 2.0, palette.Primary, at + 0.08)
	-- Afterimage: motes drift off the line as it thins.
	for i = 1, 6 do
		local point = feet + direction * (length * (i - 0.5) / 6) + UP * 0.8
		VfxPrimitives.Motes(pool, point, palette.Primary, at + 0.1 + i * 0.01, 1, 0.45)
	end
	local mid = feet + direction * (length / 2)
	afterHits(ctx, "HIT", fixed(mid), length / 2 + width, function(points: { Vector3 })
		local now = at + HIT_LOOKUP_DELAY
		for i, point in points do
			if i > 10 then
				break
			end
			local dx, dz = point.X - feet.X, point.Z - feet.Z
			local along = dx * direction.X + dz * direction.Z
			local across = math.abs(dx * direction.Z - dz * direction.X)
			if along >= -1 and along <= length + 1 and across <= width then
				local hitAt = now + along * 0.004
				local body = point + UP
				VfxPrimitives.Implode(pool, body, palette.Primary, (recipe.Impact or 2) * 1.2, hitAt, 0.12)
				VfxPrimitives.Burst(pool, body, palette.Core, recipe.Impact or 2, hitAt + 0.12, 0.14)
			end
		end
	end)
	shake(ctx, at)
end

-- SINGULARITY: a black hole floating over the aim point for the skill's ticks. It is born on
-- the first tick (a flash, an inward fold of space, the event sphere and its gold accretion
-- ring), breathes on every tick while the server's hits streak towards it, and collapses on the
-- last: shrink, a beat of nothing, then the burst.
local function playSingularity(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local center: Vector3 = args.Cue.Aim
	local hole = center + Vector3.new(0, 3, 0)
	local radius = recipe.Radius or 16
	local core = recipe.Core or 2.6
	local linger = recipe.Linger or 0.4
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Skill)
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, gap)
	local first, last = waves[1], waves[#waves]
	local shrinkAt, burstAt = last, last + 0.17
	local accent = palette.Accent or palette.Core

	-- The event sphere: grows in 0.15 s, swells 12% for 0.1 s on each tick, shrinks to a point.
	local function sphere(scale: number): (number) -> number
		return function(now: number): number
			local grow = VfxMath.Progress(first, first + 0.15, now)
			local shrink = 1 - VfxMath.Progress(shrinkAt, shrinkAt + 0.12, now)
			local breath = 0
			for _, wave in waves do
				local since = now - wave
				if since >= 0 and since < 0.1 then
					breath = math.max(breath, 0.12 * (1 - since / 0.1))
				end
			end
			return core * scale * grow * shrink * (1 + breath)
		end
	end
	local holeAt = fixed(hole)
	VfxPrimitives.Burst(pool, hole, palette.Core, core * 0.6, first, 0.1)
	VfxPrimitives.Orb(pool, { Center = holeAt, Diameter = sphere(1), Color = palette.Secondary, StartAt = first, EndAt = shrinkAt + 0.12 })
	VfxPrimitives.Orb(pool, { Center = holeAt, Diameter = sphere(1.25), Color = palette.Primary, Neon = true, Transparency = 0.6, StartAt = first, EndAt = shrinkAt + 0.12 })
	VfxPrimitives.Accretion(pool, { Center = hole, Radius = core * 1.15, Tilt = math.rad(18), Inner = palette.Primary, Outer = accent, StartAt = first, EndAt = shrinkAt + 0.12, Spin = 1.2, Pulses = waves })
	-- Space folds in: a ring runs from the edge to the core, and the floor darkens under it.
	VfxPrimitives.Ring(pool, { Center = center, From = radius, To = core, Color = palette.Primary, StartAt = first, EndAt = first + 0.3, Width = 0.9 })
	local ground = CFrame.new(center + Vector3.new(0, 0.15, 0)) * VfxPrimitives.FLAT
	VfxPrimitives.Disc(pool, { CFrame = ground, Radius = radius, Color = palette.Secondary, StartAt = first - 0.05, EndAt = burstAt + linger, Grow = 0.6, Transparency = 0.35 })
	VfxPrimitives.Ring(pool, { Center = center, From = radius * 0.97, To = radius, Color = palette.Primary, StartAt = first + 0.2, EndAt = burstAt, Width = 0.35 })
	local callback = args.Shake
	local magnitude = recipe.Shake
	if callback and magnitude then
		VfxPrimitives.At(pool, first, function()
			callback(magnitude * 0.6)
		end)
	end

	-- Each tick: debris drawn in from the rim, and a streak from every mob it hit to the hole.
	local lookup = args.RecentHits
	for k, wave in waves do
		VfxPrimitives.Converge(pool, holeAt, if k % 2 == 0 then accent else palette.Primary, radius * 0.75, 5, wave, wave + gap * 0.9, k * 1.7 + args.Cue.NetId % 5)
		if lookup then
			VfxPrimitives.At(pool, wave + HIT_LOOKUP_DELAY, function()
				for i, point in lookup("HIT", center, radius + 2, wave - 0.1) do
					if i > STREAKS_PER_WAVE then
						break
					end
					local now = wave + HIT_LOOKUP_DELAY
					VfxPrimitives.Beam(pool, point + UP, hole, palette.Primary, now, 0.22, i + k * 3)
					VfxPrimitives.Burst(pool, point + UP, palette.Core, 0.9, now, 0.12)
				end
			end)
		end
	end

	-- Collapse.
	VfxPrimitives.Burst(pool, hole, palette.Core, recipe.Impact or 5, burstAt, 0.3)
	VfxPrimitives.Ring(pool, { Center = center, From = 1, To = radius * 1.1, Color = palette.Core, StartAt = burstAt, EndAt = burstAt + 0.45, Width = 1.2 })
	VfxPrimitives.Motes(pool, hole, palette.Primary, burstAt, 10, 0.6)
	shake(ctx, burstAt)
end

-- Rook's kit (the Gilded Mirror, Berserker) ---------------------------------------------------

-- GILT_CLEAVE: each swing's own path through the target. The forehand is a flat sweep, the
-- backhand a rising diagonal (the rig's BasicSwing attribute, set by HeroAnimator, says which):
-- a wide hot-rose crescent with a gilt one inside it and a thin white edge, a wake of light
-- left along the swing, a glint and a spray of gilt sparks off the blade.
local function playGiltCleave(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local at = args.Target()
	local scale = recipe.Scale or 1.4
	local swing = if args.Rig then args.Rig:GetAttribute("BasicSwing") else nil
	local backhand = swing == 2
	local roll = if backhand then 38 else 6
	local frame = slashFrame(ctx, at, roll)
	local t = ctx.ArriveAt
	VfxPrimitives.SlashArc(pool, frame, 2.7 * scale * SLASH_SIZE, palette.Primary, t, 0.36)
	VfxPrimitives.SlashArc(pool, frame * CFrame.new(0, 0, 0.25), 2.25 * scale * SLASH_SIZE, palette.Secondary, t + 0.02, 0.32)
	VfxPrimitives.SlashArc(pool, frame * CFrame.new(0, 0, 0.45), 1.9 * scale * SLASH_SIZE, palette.Core, t + 0.03, 0.2)
	-- The wake: along the frame's X axis (across the cut), in the direction he swings.
	local across = frame.RightVector * (if backhand then -1 else 1)
	VfxPrimitives.Ribbon(pool, { From = at + across * 4.5, To = at - across * 4.5, StartAt = t - 0.04, EndAt = t + 0.06, Width = 0.7,
		Inner = palette.Core, Outer = palette.Primary, Linger = 0.45, Seed = args.Cue.NetId })
	VfxPrimitives.Flare(pool, fixed(at), (recipe.Impact or 2.4) * 1.2, palette.Secondary, t, 0.22)
	VfxPrimitives.Burst(pool, at, palette.Core, recipe.Impact or 2.4, t + 0.02, 0.2)
	VfxPrimitives.Motes(pool, at, palette.Secondary, t, 10, 0.5)
end

-- LAST_STAND, on landing: a vertical blade of light drops onto the target as the axe buries
-- itself, a tall crescent, a crack of shards running out along his heading and splaying to the
-- sides, two shockwaves over the stagger radius and a layered flash. (The leap itself is drawn
-- by its charger.)
local function playLastStand(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local center: Vector3 = args.Cue.Aim
	local radius = recipe.Radius or 8
	local at = ctx.ArriveAt
	local impact = recipe.Impact or 3.2
	local forward = heading(ctx)
	local side = Vector3.new(-forward.Z, 0, forward.X)
	VfxPrimitives.Lance(pool, center + Vector3.new(0, 10, 0), center, 0.7, palette, at - 0.06, 0.06, 0.08, 0.3)
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, center + Vector3.new(0, 1.5, 0), 88), 3.0 * SLASH_SIZE, palette.Primary, at - 0.02, 0.36)
	VfxPrimitives.SlashArc(pool, slashFrame(ctx, center + Vector3.new(0, 1.5, 0), 88) * CFrame.new(0, 0, 0.3), 2.5 * SLASH_SIZE, palette.Secondary, at, 0.3)
	-- The crack: shards rising one after another along his heading, with shorter ones off to the sides.
	for i = 1, 5 do
		local base = center + forward * (1.2 * i)
		VfxPrimitives.Spike(pool, base, 3.2 - 0.35 * i, if i % 2 == 0 then palette.Secondary else palette.Primary, at + 0.035 * i, 0.35, i)
		VfxPrimitives.Spike(pool, center + side * (1.1 * i) * (if i % 2 == 0 then 1 else -1) + forward * 0.4 * i, 2.2 - 0.25 * i, palette.Primary, at + 0.04 * i, 0.3, i + 5)
	end
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(center + Vector3.new(0, 0.14, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.75, Color = palette.Secondary, StartAt = at, EndAt = at + 0.6, Grow = 0.2, Transparency = 0.45 })
	VfxPrimitives.Ring(pool, { Center = center, From = 1.2, To = radius, Color = palette.Primary, StartAt = at, EndAt = at + 0.45, Width = 1.3 })
	VfxPrimitives.Ring(pool, { Center = center, From = 0.6, To = radius * 0.65, Color = palette.Secondary, StartAt = at + 0.06, EndAt = at + 0.5, Width = 0.8 })
	bigHit(pool, palette, center + Vector3.new(0, 1.2, 0), impact, at)
	VfxPrimitives.Flare(pool, fixed(center + Vector3.new(0, 1.2, 0)), impact * 2.4, palette.Core, at, 0.3)
	shake(ctx, at)
end

-- GILDED_FRENZY: the slam (the first tick) sends a gold-and-rose shockwave across the whole
-- radius with arcs of lightning and shards bursting up under every enemy hit; then a whirlwind
-- round him, one ring of three rose and gilt crescents per spin tick with a ground ring over
-- SpinRadius and a flash on each enemy the spin hit; then the roar: a burst of light on him
-- and a wave rolling out as the frenzy takes hold (the 4 s aura on the axe is MirrorHeroFx).
local function playGildedFrenzy(ctx: Context)
	local pool, recipe, palette, args = ctx.Pool, ctx.Recipe, ctx.Palette, ctx.Args
	local center: Vector3 = args.Cue.Aim
	local radius = recipe.Radius or 18
	local spinRadius = recipe.SpinRadius or 12
	local at = ctx.ArriveAt
	local hold = recipe.Linger or 1.2
	local impact = recipe.Impact or 3.8
	-- The slam.
	VfxPrimitives.Ring(pool, { Center = center, From = 2, To = radius, Color = palette.Secondary, StartAt = at, EndAt = at + 0.55, Width = 1.4 })
	VfxPrimitives.Ring(pool, { Center = center, From = 1, To = radius * 0.6, Color = palette.Primary, StartAt = at + 0.04, EndAt = at + 0.5, Width = 1.0 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(center + Vector3.new(0, 0.16, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.5, Color = palette.Primary, StartAt = at, EndAt = at + 0.65, Grow = 0.25, Transparency = 0.45 })
	VfxPrimitives.Lance(pool, center + Vector3.new(0, 12, 0), center, 1.0, palette, at - 0.06, 0.06, 0.08, 0.3)
	VfxPrimitives.Spike(pool, center, 5.6, palette.Secondary, at, hold, 0)
	local count = recipe.Spikes or 8
	for i = 1, count - 1 do
		local angle = i / (count - 1) * math.pi * 2
		local base = center + Vector3.new(math.cos(angle) * 2.2, 0, math.sin(angle) * 2.2)
		VfxPrimitives.Spike(pool, base, 3.8, if i % 2 == 0 then palette.Primary else palette.Secondary, at + 0.03 * i, hold, i)
		VfxPrimitives.Beam(pool, center + Vector3.new(0, 1.2, 0), center + Vector3.new(math.cos(angle) * 6, 4.5, math.sin(angle) * 6), palette.Primary, at + 0.02 * i, 0.3, i + args.Cue.NetId)
	end
	bigHit(pool, palette, center + Vector3.new(0, 1.5, 0), impact, at)
	afterHits(ctx, "HIT", fixed(center), radius, function(points: { Vector3 })
		local now = at + HIT_LOOKUP_DELAY
		for i, point in points do
			if i > 10 then
				break
			end
			VfxPrimitives.Spike(pool, point, 3.8, if i % 2 == 0 then palette.Primary else palette.Secondary, now + 0.025 * i, hold * 0.85, i + 11)
		end
	end)
	shake(ctx, at)
	-- The whirlwind: one ring of crescents per spin tick, centred on him as he edges forward.
	local ticks, gap = tierTicks(args, "Skill")
	local waves = VfxMath.WaveTimes(at, ticks, if gap > 0 then gap else 0.3)
	local self = args.Self or function(): Vector3
		return center
	end
	local lookup = args.RecentHits
	for w = 2, #waves do
		local hitAt = waves[w]
		VfxPrimitives.At(pool, hitAt - 0.12, function()
			local feet = self()
			local body = feet + Vector3.new(0, 1.6, 0)
			for k = 0, 2 do
				local yaw = w * 1.3 + k * math.pi * 2 / 3
				local frame = CFrame.new(body) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(math.rad(if k == 1 then 8 else -6), 0, 0)
				VfxPrimitives.SlashArc(pool, frame, 4.6 * SLASH_SIZE * 0.6, if k == 1 then palette.Secondary else palette.Primary, hitAt - 0.12 + 0.04 * k, 0.3)
			end
			VfxPrimitives.Ring(pool, { Center = feet, From = 2, To = spinRadius, Color = palette.Primary, StartAt = hitAt, EndAt = hitAt + 0.35, Width = 0.7 })
			VfxPrimitives.Motes(pool, body, palette.Secondary, hitAt, 6, 0.4)
		end)
		if lookup then
			VfxPrimitives.At(pool, hitAt + HIT_LOOKUP_DELAY, function()
				for i, point in lookup("HIT", self(), spinRadius + 2, hitAt - 0.1) do
					if i > 8 then
						break
					end
					VfxPrimitives.Burst(pool, point + Vector3.new(0, 1.5, 0), palette.Primary, impact * 0.45, hitAt + HIT_LOOKUP_DELAY, 0.2)
				end
			end)
		end
	end
	-- The roar.
	local roarAt = waves[#waves] + 0.3
	VfxPrimitives.At(pool, roarAt, function()
		local body = self() + Vector3.new(0, 2.2, 0)
		VfxPrimitives.Flare(pool, fixed(body), 7, palette.Secondary, roarAt, 0.45)
		VfxPrimitives.Burst(pool, body, palette.Core, impact * 1.2, roarAt, 0.35)
		VfxPrimitives.Burst(pool, body, palette.Primary, impact * 1.8, roarAt + 0.04, 0.45)
		VfxPrimitives.Ring(pool, { Center = self(), From = 1, To = 9, Color = palette.Accent or palette.Secondary, StartAt = roarAt, EndAt = roarAt + 0.5, Width = 1.0 })
		VfxPrimitives.Motes(pool, body, palette.Primary, roarAt, 16, 0.8)
	end)
	shake(ctx, roarAt)
end

-- Roster expansion (docs/hero-roster-expansion-concept.md) --------------------------------

-- Seeded points round `center` for strikes that should not all land on the same spot: the first
-- on the centre, the rest spread out round it at up to `spread` studs.
local function strikePoints(center: Vector3, count: number, spread: number, seed: number): { Vector3 }
	local points = { center }
	for i = 2, count do
		local angle = seed * 2.4 + i * 2.39996 -- golden-angle spacing
		local reach = spread * (0.55 + 0.45 * math.abs(math.sin(seed + i * 1.7)))
		table.insert(points, center + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach))
	end
	return points
end

-- THUNDERHEAD (Orin's Highland Tempest): a hammered-copper storm ring opens high over the aim
-- point while the ground below darkens; then one thunderbolt per server damage tick cracks down
-- out of the ring (a forked lightning beam, a bright lance core and a flash where it lands, with a
-- shockwave and sparks), the first on the aim point and the rest rolling out across the zone. The
-- last strike throws a shockwave over the skill radius and leaves the ground scorched.
local function playThunderhead(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local cue = args.Cue
	local aim: Vector3 = cue.Aim
	local archetype = args.WeaponType and SkillVfxCatalog.WeaponArchetype[args.WeaponType]
	local profile = ArchetypeCombatSkills.GetSkillProfile(args.HeroId, archetype)
	local ticks, gap = HeroActionTiming.Ticks(profile.Skill)
	local waves = VfxMath.WaveTimes(ctx.ArriveAt, ticks, gap)
	local lastWave = waves[#waves]
	local radius = recipe.Radius or 20
	local height = recipe.RainHeight or 26
	local impact = recipe.Impact or 3.2
	local linger = recipe.Linger or 2
	local cloud = aim + Vector3.new(0, height, 0)
	local accent = palette.Accent or palette.Secondary

	-- The storm ring: a copper glyph turning overhead, a dark disc under it and a shadow on the floor.
	VfxPrimitives.Glyph(pool, function(): CFrame
		return CFrame.new(cloud) * CFrame.Angles(math.pi / 2, 0, 0)
	end, radius * 0.42, palette, ctx.StartAt, lastWave + 0.35)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(cloud + Vector3.new(0, 0.6, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.5, Color = accent, StartAt = ctx.StartAt, EndAt = lastWave + 0.4, Grow = 0.2, Transparency = 0.45 })
	VfxPrimitives.Ring(pool, { Center = cloud, From = radius * 0.1, To = radius * 0.5, Color = palette.Secondary, StartAt = ctx.StartAt, EndAt = ctx.ArriveAt, Width = 0.7 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(aim + Vector3.new(0, 0.12, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.7, Color = accent, StartAt = ctx.StartAt, EndAt = lastWave + 0.3, Grow = 0.4, Transparency = 0.7 })

	local seed = (cue.NetId % 97) * 0.37
	local points = strikePoints(aim, #waves, radius * 0.45, seed)
	for k, waveAt in waves do
		local ground = points[k] or aim
		local top = cloud + (ground - aim) * 0.35
		-- The bolt: two forked beams and a lance core shooting down out of the cloud.
		VfxPrimitives.Beam(pool, top, ground, palette.Core, waveAt - 0.04, 0.28, seed + k)
		VfxPrimitives.Beam(pool, top + Vector3.new(0.8, 0, -0.6), ground, palette.Primary, waveAt - 0.02, 0.32, seed + k * 3.1)
		VfxPrimitives.Lance(pool, top, ground, 0.9, palette, waveAt - 0.05, 0.05, 0.06, 0.18)
		-- Where it lands: the layered hit, a ring and a spray of copper sparks.
		pop(pool, palette, ground + Vector3.new(0, 1.2, 0), impact, waveAt, 3)
		VfxPrimitives.Ring(pool, { Center = ground, From = 0.5, To = radius * 0.45, Color = palette.Primary, StartAt = waveAt, EndAt = waveAt + 0.35, Width = 0.6 })
		VfxPrimitives.Motes(pool, ground + Vector3.new(0, 0.8, 0), palette.Secondary, waveAt, 8, 0.55)
		VfxPrimitives.Flare(pool, fixed(top), 5, palette.Core, waveAt - 0.04, 0.2)
		if args.Sfx then
			args.Sfx("LightningArc", ground, math.max(0, waveAt - args.Now), 0.86 + 0.08 * k, 0.9)
		end
		local callback = args.Shake
		local magnitude = recipe.Shake
		if callback and magnitude then
			VfxPrimitives.At(pool, waveAt, function()
				callback(magnitude * (if k == #waves then 1 else 0.6))
			end)
		end
	end
	-- The last strike rolls a shockwave over the whole zone and leaves the floor scorched.
	shockwave(pool, palette, aim, radius, lastWave + 0.02, 3)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(aim + Vector3.new(0, 0.2, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.6, Color = palette.Primary, StartAt = lastWave, EndAt = lastWave + linger, Grow = 0.5, Transparency = 0.6 })
end

-- STARFALL (Wren's Fallen Almanac): a brass star-chart opens and turns over the aim point while
-- its figure draws itself on the floor below; a blazing star-shard falls out of the chart onto
-- the centre (the AREA travel time), lands in a big layered flash and a shockwave over the skill
-- radius, and leaves a field of starfire glowing on the ground.
local function playStarfall(ctx: Context)
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local aim: Vector3 = args.Cue.Aim
	local radius = recipe.Radius or 20
	local height = recipe.RainHeight or 30
	local impact = recipe.Impact or 4.5
	local linger = recipe.Linger or 3
	local at = ctx.ArriveAt
	local chart = aim + Vector3.new(0, height, 0)
	VfxPrimitives.Glyph(pool, function(): CFrame
		return CFrame.new(chart) * CFrame.Angles(math.pi / 2, 0, 0)
	end, radius * 0.35, palette, ctx.StartAt - 0.25, at + 0.2)
	VfxPrimitives.Ring(pool, { Center = chart, From = radius * 0.2, To = radius * 0.38, Color = palette.Secondary, StartAt = ctx.StartAt - 0.2, EndAt = at, Width = 0.5 })
	VfxPrimitives.Sigil(pool, aim, radius * 0.6, palette, ctx.StartAt - 0.2, at + 0.5)
	-- The star-shard falls, slightly slanted, with a long trail.
	local from = chart + Vector3.new(4, 0, 3)
	fly(pool, projectile(recipe, palette, (recipe.Scale or 1) * 2.2), from, fixed(aim + Vector3.new(0, 0.5, 0)), ctx.StartAt, at, 0)
	VfxPrimitives.Flare(pool, fixed(from), 6, palette.Core, ctx.StartAt, 0.3)
	-- Impact: the layered hit, a white flash, two shockwaves and starfire left burning.
	pop(pool, palette, aim + Vector3.new(0, 2, 0), impact, at, 3)
	VfxPrimitives.Flare(pool, fixed(aim + Vector3.new(0, 2, 0)), 10, palette.Core, at, 0.4)
	shockwave(pool, palette, aim, radius, at, 3)
	VfxPrimitives.Motes(pool, aim + Vector3.new(0, 1.5, 0), palette.Secondary, at + 0.05, 14, 1.1)
	VfxPrimitives.Motes(pool, aim + Vector3.new(0, 1, 0), palette.Primary, at + 0.3, 10, 1.4)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(aim + Vector3.new(0, 0.2, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.75, Color = palette.Primary, StartAt = at, EndAt = at + linger, Grow = 0.4, Transparency = 0.55 })
	shake(ctx, at)
end

local PLAYERS: { [string]: (Context) -> () } = {
	SHOT = playProjectile,
	BOLT = playProjectile,
	SLASH = playSlash,
	VOLLEY = playVolley,
	PIERCER = playPiercer,
	WHIRL = playWhirl,
	CLEAVE = playCleave,
	CROSS = playCross,
	PLUNGE = playPlunge,
	BEAM = playBeam,
	TREMOR = playTremor,
	CHAIN = playChain,
	RICOCHET = playRicochet,
	TWIN = playTwin,
	MEND = playMend,
	STORM = playStorm,
	CONSTELLATION = playConstellation,
	EXECUTE = playExecute,
	BULWARK = playBulwark,
	TEMPEST = playTempest,
	GILT_CUT = playGiltCut,
	GILT_CLEAVE = playGiltCleave,
	LAST_STAND = playLastStand,
	GILDED_FRENZY = playGildedFrenzy,
	POLISHED_BASH = playPolishedBash,
	DIAGONAL_SLASH = playDiagonalSlash,
	LOOKING_GLASS = playLookingGlass,
	BEACON_BASH = playBeaconBash,
	LIGHTHOUSE = playLighthouse,
	MIRROR_STEP = playMirrorStep,
	SHATTERDANCE = playShatterdance,
	REFRACTION = playRefraction,
	HALL_OF_MIRRORS = playHallOfMirrors,
	WAKE = playWake,
	CRYSTALS = playCrystals,
	PILLAR = playPillar,
	SANCTUARY = playSanctuary,
	SINGULARITY = playSingularity,
	TWIN_WICKS = playTwinWicks,
	ROAD_HOME = playRoadHome,
	THUNDERHEAD = playThunderhead,
	STARFALL = playStarfall,
}
SkillVfx.Styles = table.freeze(table.clone(PLAYERS))

-- Charge (wind-up) ----------------------------------------------------------------------------
-- Played at an attack clip's Charge marker, before Release. Every charge effect ends at the
-- release time, so an interrupted cast leaves nothing behind. Cosmetic only.

type ChargeContext = {
	Pool: VfxPool.VfxPool,
	Args: PlayArgs,
	Recipe: Recipe,
	Palette: Palette,
	StartAt: number, -- now
	ReleaseAt: number, -- server release time
}

-- BOLT from the left hand: a glyph spins up in front of the palm, facing the target, while
-- motes are drawn into it; it pops as the bolt leaves.
local function chargeGlyph(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	if recipe.Origin ~= "LEFT_HAND" or not args.OriginOf or not args.OriginOf("LEFT_HAND") then
		return false
	end
	local function hand(): Vector3
		return originOf(args, recipe)
	end
	local function frame(): CFrame
		local at = hand()
		local target = args.Target()
		local delta = target - at
		return if delta.Magnitude > 1e-3 then CFrame.lookAt(at, target) else CFrame.new(at)
	end
	local scale = recipe.Scale or 1
	VfxPrimitives.Glyph(pool, frame, 0.45 * scale, palette, ctx.StartAt, ctx.ReleaseAt)
	VfxPrimitives.Converge(pool, hand, palette.Core, 1.5, 3, ctx.StartAt, ctx.ReleaseAt, args.Cue.NetId % 11)
	VfxPrimitives.Burst(pool, hand(), palette.Core, 0.6 * scale, ctx.ReleaseAt, 0.12)
	return true
end

-- BEAM off the staff tip: motes stream into the tip, a dark well grows there inside a bright
-- rim, and a gold glint flashes just before it fires (the tell).
local function chargeTip(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local function tip(): Vector3
		return originOf(args, recipe)
	end
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local function well(scale: number): (number) -> number
		return function(now: number): number
			return 0.6 * scale * VfxMath.Progress(from, to, now)
		end
	end
	VfxPrimitives.Converge(pool, tip, palette.Primary, 3, 8, from, to, args.Cue.NetId % 9)
	VfxPrimitives.Orb(pool, { Center = tip, Diameter = well(1), Color = palette.Secondary, StartAt = from, EndAt = to })
	VfxPrimitives.Orb(pool, { Center = tip, Diameter = well(1.35), Color = palette.Core, Neon = true, Transparency = 0.7, StartAt = from, EndAt = to })
	VfxPrimitives.Flare(pool, tip, 2.2, palette.Accent or palette.Core, math.max(from, to - 0.1), 0.16)
	return true
end

-- SINGULARITY: at the aim point, the edge of the area closes in, motes spiral to where the hole
-- will open and the floor dims; with Tether, a thin line flickers from the caster's left hand.
local function chargeWell(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local center: Vector3 = args.Cue.Aim
	local hole = center + Vector3.new(0, 3, 0)
	local radius = recipe.Radius or 16
	local from, to = ctx.StartAt, ctx.ReleaseAt
	VfxPrimitives.Ring(pool, { Center = center, From = radius, To = 1, Color = palette.Primary, StartAt = from, EndAt = to, Width = 0.8 })
	VfxPrimitives.Converge(pool, fixed(hole), palette.Primary, radius * 0.6, 12, from, to, args.Cue.NetId % 7)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(center + Vector3.new(0, 0.12, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.8, Color = palette.Secondary, StartAt = from, EndAt = to + 0.05, Grow = 0.3, Transparency = 0.5 })
	local originFn = args.OriginOf
	if recipe.Tether and originFn then
		local hand = originFn("LEFT_HAND")
		if hand then
			local span = to - from
			for i = 0, 2 do
				VfxPrimitives.Beam(pool, hand, hole, palette.Primary, from + span * (0.2 + 0.27 * i), span * 0.3, i + 2)
			end
		end
	end
	return true
end

-- PIERCER on a drawn bow: starlight is pulled into the arrow. Motes stream to the nock, a core
-- of light swells there inside a trembling violet shell, a star glyph spins up in front of the
-- bow facing the target, the ground under the archer draws in, and a glint flashes on the
-- arrow just before it leaves (the tell).
local function chargeBolt(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local function nock(): Vector3
		return originOf(args, recipe)
	end
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local span = to - from
	local scale = recipe.Scale or 1
	local seed = args.Cue.NetId % 11
	local function swell(size: number, tremble: number): (number) -> number
		return function(now: number): number
			local grown = VfxMath.Progress(from, to, now)
			return size * scale * grown * (1 + tremble * grown * math.sin(now * 46))
		end
	end
	VfxPrimitives.Converge(pool, nock, palette.Primary, 3.4, 8, from, to, seed)
	VfxPrimitives.Converge(pool, nock, palette.Secondary, 2.2, 4, from + span * 0.3, to, seed + 3)
	VfxPrimitives.Orb(pool, { Center = nock, Diameter = swell(0.55, 0), Color = palette.Core, Neon = true, StartAt = from, EndAt = to })
	VfxPrimitives.Orb(pool, { Center = nock, Diameter = swell(1.2, 0.14), Color = palette.Primary, Neon = true, Transparency = 0.6, StartAt = from, EndAt = to })
	VfxPrimitives.Glyph(pool, function(): CFrame
		local at = nock()
		local delta = args.Target() - at
		if delta.Magnitude < 1e-3 then
			return CFrame.new(at)
		end
		return CFrame.lookAt(at + delta.Unit * 1.4, at + delta.Unit * 2.4)
	end, 1.15 * scale, palette, from, to)
	if args.Self then
		VfxPrimitives.Ring(pool, { Center = args.Self(), From = 5, To = 0.8, Color = palette.Primary, StartAt = from, EndAt = to, Width = 0.45 })
	end
	VfxPrimitives.Flare(pool, nock, 2.8 * scale, palette.Secondary, math.max(from, to - 0.1), 0.18)
	return true
end

-- CONSTELLATION during the spin: two crescents of starlight sweep round the archer, one behind
-- the other, a ring rolls out from her feet, and motes gather on the bow for the shot.
local function chargeStars(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local span = to - from
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local yaw = VfxPrimitives.Yaw(args.Cue.Aim - feet)
	local waist = CFrame.new(feet + Vector3.new(0, 2.3, 0)) * CFrame.Angles(0, yaw, 0)
	local sweep = math.min(0.34, span * 0.55)
	VfxPrimitives.SlashArc(pool, waist * CFrame.Angles(0, math.pi / 2, math.rad(8)), 3.4, palette.Primary, from, sweep)
	VfxPrimitives.SlashArc(pool, waist * CFrame.Angles(0, -math.pi / 2, math.rad(-8)), 3.8, palette.Secondary, from + sweep * 0.4, sweep)
	VfxPrimitives.SlashArc(pool, waist * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, math.pi / 2, math.rad(-6)), 3, palette.Core, from + sweep * 0.8, sweep * 0.8)
	VfxPrimitives.Ring(pool, { Center = feet, From = 1, To = 6, Color = palette.Primary, StartAt = from, EndAt = from + sweep * 1.4, Width = 0.5 })
	VfxPrimitives.Motes(pool, feet + Vector3.new(0, 1, 0), palette.Secondary, from + sweep * 0.5, 6, 0.6)
	VfxPrimitives.Converge(pool, function(): Vector3
		return originOf(args, recipe)
	end, palette.Secondary, 3, 8, from + span * 0.45, to, args.Cue.NetId % 13)
	return true
end

-- WHIRL while he coils: the ground draws in round his feet and dust lifts.
local function chargeWhirl(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	VfxPrimitives.Ring(pool, { Center = feet, From = (recipe.Radius or 9) * 0.6, To = 1.2, Color = palette.Primary, StartAt = ctx.StartAt, EndAt = ctx.ReleaseAt, Width = 0.5 })
	VfxPrimitives.Motes(pool, feet + Vector3.new(0, 0.6, 0), palette.Secondary, ctx.StartAt, 4, math.max(0.2, ctx.ReleaseAt - ctx.StartAt))
	return true
end

-- EXECUTE through the crouch and the leap: dust kicks out from under him as he leaves the
-- ground, and the target is marked: a ring closes on it and a thin line of light stands over
-- it, with a glint at the top just before the blow (the tell).
local function chargeExecute(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local span = to - from
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local radius = recipe.Radius or 4
	local height = recipe.PillarHeight or 16
	local accent = palette.Accent or palette.Core
	local leapAt = from + span * 0.3
	VfxPrimitives.Ring(pool, { Center = feet, From = 3.5, To = 0.8, Color = palette.Secondary, StartAt = from, EndAt = leapAt, Width = 0.5 })
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.8, To = 5, Color = palette.Primary, StartAt = leapAt, EndAt = leapAt + 0.35, Width = 0.7 })
	VfxPrimitives.Motes(pool, feet + Vector3.new(0, 0.6, 0), palette.Secondary, leapAt, 6, 0.6)
	local function mark(): Vector3
		local body = args.Target()
		return Vector3.new(body.X, args.Cue.Aim.Y, body.Z)
	end
	local marked = mark()
	VfxPrimitives.Ring(pool, { Center = marked, From = radius * 1.6, To = 0.8, Color = palette.Primary, StartAt = from, EndAt = to, Width = 0.45 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(marked + Vector3.new(0, 0.12, 0)) * VfxPrimitives.FLAT, Radius = radius, Color = palette.Secondary, StartAt = from, EndAt = to + 0.05, Grow = 0.4, Transparency = 0.55 })
	VfxPrimitives.Pillar(pool, marked, 0.12, height, accent, leapAt, to, 0.05)
	VfxPrimitives.Flare(pool, function(): Vector3
		return mark() + Vector3.new(0, height, 0)
	end, 5, accent, math.max(from, to - 0.14), 0.2)
	return true
end

-- MIRROR_STEP's blink (Nyx): at the wind-up she leaves a glass clone of herself where she
-- stands and blinks behind the target in a streak of teal light; she stabs from there (the
-- strike), then blinks back to her place as the clone shatters. The renderer draws her at the
-- blink spot (PlayArgs.Blink); the server never moves her.
local BLINK_OUT = 0.05 -- after the charge marker
local BLINK_BACK = 0.82 -- of the cast
local function blinkFlash(pool: VfxPool.VfxPool, palette: Palette, at: Vector3, time: number)
	VfxPrimitives.Burst(pool, at, palette.Primary, 3, time, 0.3)
	VfxPrimitives.Flare(pool, fixed(at), 4.2, palette.Core, time, 0.28)
	VfxPrimitives.Motes(pool, at, palette.Primary, time, 10, 0.6)
end

local function chargeMirrorStep(ctx: ChargeContext): boolean
	local pool, palette, args = ctx.Pool, ctx.Palette, ctx.Args
	local cue = args.Cue
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local from = feet + Vector3.new(0, 2, 0)
	local target = args.Target()
	local behind = behindTarget(ctx, target)
	local behindFeet = Vector3.new(behind.X, cue.Aim.Y, behind.Z)
	local out = ctx.StartAt + BLINK_OUT
	local back = math.max(ctx.ReleaseAt + 0.2, cue.StartServerTime + cue.CastSeconds * BLINK_BACK)
	local face = Vector3.new(target.X - behind.X, 0, target.Z - behind.Z)
	local yaw = if face.Magnitude > 1e-3 then math.atan2(-face.X, -face.Z) else 0

	-- The clone she leaves behind: a glass copy of her, standing in her guard where she was.
	local rig = args.Rig
	local clone = if rig and rig.Parent then MirrorClones.Make(rig, pool.Folder, palette.Primary, palette.Secondary) else nil
	if clone and rig then
		local idle = HeroClips.Get(args.HeroId, args.WeaponType, "Idle")
		if idle then
			clone.Pose(rig:GetPivot(), HeroAnimator.Sample(idle, 0))
		end
		local shown = false
		pool:Run({
			Update = function(now: number): boolean
				if now < out then
					return false
				end
				if not shown then
					shown = true
					clone.Fade(0)
				end
				if now < back then
					return false
				end
				local t = VfxMath.Progress(back, back + 0.2, now)
				clone.Fade(t)
				return t >= 1
			end,
			Cleanup = function()
				clone.Destroy()
			end,
		})
	end

	-- Out: a flash where she stood, a streak to behind the target, a flash where she appears.
	blinkFlash(pool, palette, from, out)
	VfxPrimitives.FlightRing(pool, from, target - from, 2.2, palette.Secondary, out)
	VfxPrimitives.Ribbon(pool, { From = from, To = behind, StartAt = out, EndAt = out + 0.1, Width = 0.8,
		Inner = palette.Core, Outer = palette.Primary, Linger = 0.45, Seed = cue.NetId })
	VfxPrimitives.Flare(pool, fixed(behind), 5, palette.Secondary, out + 0.08, 0.32)
	VfxPrimitives.Burst(pool, behind, palette.Primary, 2.4, out + 0.08, 0.3)
	if args.Blink then
		args.Blink(behindFeet, yaw, out + 0.06, back)
	end

	-- Back: a flash behind the target, a streak home, and the clone shatters as she arrives.
	blinkFlash(pool, palette, behind, back)
	VfxPrimitives.Ribbon(pool, { From = behind, To = from, StartAt = back, EndAt = back + 0.1, Width = 0.8,
		Inner = palette.Core, Outer = palette.Primary, Linger = 0.45, Seed = cue.NetId + 7 })
	VfxPrimitives.Burst(pool, from, palette.Secondary, 3.2, back + 0.08, 0.35)
	VfxPrimitives.Motes(pool, from, palette.Core, back + 0.08, 14, 0.7)
	VfxPrimitives.FlightRing(pool, from, from - behind, 2.4, palette.Primary, back + 0.08)
	return true
end

-- SHATTERDANCE's wind-up: the mirror panes rise around the target from slivers and the glass
-- clones fade in before them, waiting for the strike (which takes them over).
local function chargeShatterdance(ctx: ChargeContext): boolean
	local args, pool, palette = ctx.Args, ctx.Pool, ctx.Palette
	local center = args.Target()
	local ticks = tierTicks(args, "Skill")
	for _, angle in ringAngles(args, ticks) do
		local pane = ringPoint(center, angle, PANE_RADIUS)
		drawPane(pool, palette, pane, center, ctx.StartAt, ctx.ReleaseAt, 0.1)
		VfxPrimitives.Motes(pool, pane, palette.Primary, ctx.StartAt, 4, 0.5)
	end
	local old = pendingClones[args.Cue.NetId]
	if old then
		destroyPlan(old)
	end
	local plan = raiseClones(pool, args, palette, center, ticks, ctx.StartAt)
	pendingClones[args.Cue.NetId] = plan
	-- If the strike never comes (the hero died, the room changed), the clones go anyway.
	VfxPrimitives.At(pool, plan.Expire, function()
		if pendingClones[args.Cue.NetId] == plan then
			pendingClones[args.Cue.NetId] = nil
			destroyPlan(plan)
		end
	end)
	return true
end

-- REFRACTION while the staff is drawn back: the three halo shards fly down to the staff tip and
-- join into a spinning prism of light there, which flashes just before the thrust.
local function chargePrism(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local function tip(): Vector3
		return originOf(args, recipe)
	end
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local span = to - from
	local originOfPoint = args.OriginOf
	local exactStarts: { Vector3? } = {
		originOfPoint and originOfPoint("HALO_TOP"),
		originOfPoint and originOfPoint("HALO_L"),
		originOfPoint and originOfPoint("HALO_R"),
	}
	local halo = (originOfPoint and originOfPoint("HALO")) or (args.Origin + Vector3.new(0, 2.5, 0))
	local shard = projectile({ Style = "BOLT", Projectile = "SHARD", Scale = 0.85, Trail = 0.25 } :: any, palette)
	for i = 1, 3 do
		local angle = (i - 1) * math.pi * 2 / 3
		local start = exactStarts[i] or (halo + Vector3.new(math.cos(angle) * 1.1, 0.3 * math.sin(angle), math.sin(angle) * 1.1))
		fly(pool, shard, start, tip, from, from + span * 0.55, 0.45, nil)
	end
	local function grow(size: number): (number) -> number
		return function(now: number): number
			return size * VfxMath.Progress(from + span * 0.5, to, now)
		end
	end
	VfxPrimitives.Orb(pool, { Center = tip, Diameter = grow(0.9), Color = palette.Core, Neon = true, StartAt = from + span * 0.5, EndAt = to })
	VfxPrimitives.Orb(pool, { Center = tip, Diameter = grow(1.8), Color = palette.Primary, Neon = true, Transparency = 0.65, StartAt = from + span * 0.5, EndAt = to })
	VfxPrimitives.Converge(pool, tip, palette.Secondary, 2.4, 6, from, to, args.Cue.NetId % 9)
	VfxPrimitives.Flare(pool, tip, 3, palette.Core, math.max(from, to - 0.1), 0.18)
	return true
end

-- HALL_OF_MIRRORS while the staff is held overhead: light gathers on the staff tip, the hall's
-- edge closes in around the target and four columns of motes rise where the crystals will.
local function chargeHall(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local floor: Vector3 = args.Cue.Aim
	local radius = recipe.Radius or 16
	VfxPrimitives.Ring(pool, { Center = floor, From = radius, To = HALL_CRYSTAL_RADIUS, Color = palette.Primary, StartAt = from, EndAt = to, Width = 0.8 })
	for i, angle in ringAngles(args, recipe.Spikes or 4) do
		local base = ringPoint(floor, angle, HALL_CRYSTAL_RADIUS)
		VfxPrimitives.Converge(pool, fixed(base + Vector3.new(0, 2, 0)), palette.Secondary, 2.5, 4, from, to, i)
	end
	local tip = function(): Vector3
		return originOf(args, { Origin = "STAFF_TIP" } :: any)
	end
	VfxPrimitives.Converge(pool, tip, palette.Primary, 3, 8, from, to, args.Cue.NetId % 7)
	VfxPrimitives.Orb(pool, { Center = tip, Diameter = function(now: number): number
		return 1.4 * VfxMath.Progress(from, to, now)
	end, Color = palette.Core, Neon = true, Transparency = 0.3, StartAt = from, EndAt = to })
	VfxPrimitives.Flare(pool, tip, 3.4, palette.Secondary, math.max(from, to - 0.1), 0.2)
	return true
end

-- LAST_STAND / GILDED_FRENZY wind-up: the leap. Sparks gather on the axe through the crouch;
-- at take-off a burst of dust and a ground ring kick up from his feet and a rose streak follows
-- him up to the top of the leap, where a gilt glint marks the roar; for Last Stand (a leap
-- toward the target) a second streak falls from there onto the target as the release lands.
-- Timings are fractions of the Charge-to-Release window, matching the clips (HeroClips).
local LEAP = {
	LAST_STAND = { TakeOff = 0.18, Apex = 0.65, Height = 6.5, Forward = 1.8 },
	GILDED_FRENZY = { TakeOff = 0.2, Apex = 0.73, Height = 8, Forward = 0.4 },
	-- Han's Nightfall Fangs: a short, high front flip that dives onto the target.
	PLUNGE = { TakeOff = 0.2, Apex = 0.6, Height = 4.5, Forward = 1.0 },
}
local function chargeLeap(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local leap = LEAP[recipe.Style] or LEAP.LAST_STAND
	local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
	local delta = args.Cue.Aim - feet
	local flat = Vector3.new(delta.X, 0, delta.Z)
	local forward = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local span = to - from
	local takeOff = from + span * leap.TakeOff
	local apexAt = from + span * leap.Apex
	local hand = feet + Vector3.new(0, 2.6, 0)
	local apex = feet + forward * leap.Forward + Vector3.new(0, leap.Height, 0)
	VfxPrimitives.Converge(pool, fixed(hand), palette.Primary, 2.8, 6, from, takeOff, args.Cue.NetId % 11)
	VfxPrimitives.Burst(pool, feet + Vector3.new(0, 0.5, 0), palette.Accent or palette.Secondary, 3, takeOff, 0.3)
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.6, To = 5, Color = palette.Accent or palette.Secondary, StartAt = takeOff, EndAt = takeOff + 0.35, Width = 0.8 })
	VfxPrimitives.Motes(pool, feet, palette.Secondary, takeOff, 8, 0.5)
	VfxPrimitives.Ribbon(pool, { From = feet + Vector3.new(0, 1, 0), To = apex, StartAt = takeOff, EndAt = apexAt, Width = 0.8,
		Inner = palette.Core, Outer = palette.Primary, Linger = 0.5, Seed = args.Cue.NetId })
	VfxPrimitives.Flare(pool, fixed(apex), 4, palette.Secondary, apexAt, 0.3)
	if recipe.Style == "LAST_STAND" or recipe.Style == "PLUNGE" then
		local landing = args.Cue.Aim + Vector3.new(0, 1, 0)
		VfxPrimitives.Ribbon(pool, { From = apex, To = landing, StartAt = apexAt, EndAt = to, Width = 1.0,
			Inner = palette.Core, Outer = palette.Primary, Linger = 0.4, Seed = args.Cue.NetId + 3 })
	end
	return true
end

-- The shared styles' wind-up (A8 step 5), played at the weapon Special and Skill clips' Charge
-- marker: light is drawn into the weapon's head (the bow's nock), a glow swells there and glints
-- just before release. Area attacks also mark the ground they will hit, closing in on it, and
-- self-centred Skills (BULWARK, SANCTUARY) gather at the hero's feet.
local AREA_CHARGE: { [string]: boolean } = { STORM = true, TEMPEST = true, CRYSTALS = true, PILLAR = true, TREMOR = true, WAKE = true }
local SELF_CHARGE: { [string]: boolean } = { BULWARK = true, SANCTUARY = true, ROAD_HOME = true }

local function chargeGather(ctx: ChargeContext): boolean
	local args, recipe, palette, pool = ctx.Args, ctx.Recipe, ctx.Palette, ctx.Pool
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local pointName = if args.WeaponType == "BOW" then "NOCK" else "STAFF_TIP"
	local function point(): Vector3
		return (args.OriginOf and args.OriginOf(pointName)) or args.Origin
	end
	VfxPrimitives.Converge(pool, point, palette.Primary, 2.6, 6, from, to, args.Cue.NetId % 13)
	VfxPrimitives.Orb(pool, { Center = point, Diameter = function(now: number): number
		return 0.9 * VfxMath.Progress(from, to, now)
	end, Color = palette.Core, Neon = true, Transparency = 0.35, StartAt = from, EndAt = to })
	VfxPrimitives.Flare(pool, point, 2.4, palette.Secondary, math.max(from, to - 0.08), 0.14)
	local style = recipe.Style
	if AREA_CHARGE[style] then
		local aim: Vector3 = args.Cue.Aim
		local radius = recipe.SigilRadius or recipe.Radius or 10
		VfxPrimitives.Disc(pool, { CFrame = CFrame.new(aim + Vector3.new(0, 0.12, 0)) * VfxPrimitives.FLAT, Radius = radius * 0.9, Color = palette.Secondary, StartAt = from, EndAt = to, Grow = 0.2, Transparency = 0.72 })
		VfxPrimitives.Ring(pool, { Center = aim, From = radius, To = radius * 0.25, Color = palette.Primary, StartAt = from, EndAt = to, Width = 0.4 })
	elseif SELF_CHARGE[style] then
		local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
		VfxPrimitives.Ring(pool, { Center = feet, From = 6, To = 1, Color = palette.Secondary, StartAt = from, EndAt = to, Width = 0.5 })
		VfxPrimitives.Motes(pool, feet + Vector3.new(0, 0.5, 0), palette.Primary, from, 6, math.max(0.2, to - from))
	end
	return true
end

-- LIGHTHOUSE: the Beacon over his head gathers light before it blazes.
local function chargeBeacon(ctx: ChargeContext): boolean
	local args, palette, pool = ctx.Args, ctx.Palette, ctx.Pool
	local from, to = ctx.StartAt, ctx.ReleaseAt
	local function lamp(): Vector3
		local feet = if args.Self then args.Self() else args.Origin - Vector3.new(0, 2, 0)
		return beaconPoint(feet)
	end
	VfxPrimitives.Converge(pool, lamp, palette.Primary, 3, 8, from, to, args.Cue.NetId % 13)
	VfxPrimitives.Orb(pool, { Center = lamp, Diameter = function(now: number): number
		return 1.4 * VfxMath.Progress(from, to, now)
	end, Color = palette.Core, Neon = true, Transparency = 0.3, StartAt = from, EndAt = to })
	VfxPrimitives.Flare(pool, lamp, 3.2, palette.Secondary, math.max(from, to - 0.1), 0.18)
	return true
end

local CHARGERS: { [string]: (ChargeContext) -> boolean } = {
	LIGHTHOUSE = chargeBeacon,
	BEACON_BASH = chargeGather, -- the shield gathers light before the flash
	MIRROR_STEP = chargeMirrorStep,
	SHATTERDANCE = chargeShatterdance,
	REFRACTION = chargePrism,
	HALL_OF_MIRRORS = chargeHall,
	WHIRL = chargeWhirl,
	EXECUTE = chargeExecute,
	LAST_STAND = chargeLeap,
	GILDED_FRENZY = chargeLeap,
	PLUNGE = chargeLeap, -- Han's flip onto the target
	BOLT = chargeGlyph,
	PIERCER = chargeBolt,
	CONSTELLATION = chargeStars,
	BEAM = chargeTip,
	TWIN = chargeTip, -- the held, glowing draw
	SINGULARITY = chargeWell,
	-- The shared styles (A8 step 5): every weapon Special and Skill clip carries a Charge marker.
	VOLLEY = chargeGather,
	CLEAVE = chargeGather,
	CROSS = chargeGather,
	TREMOR = chargeGather,
	CHAIN = chargeGather,
	MEND = chargeGather,
	STORM = chargeGather,
	BULWARK = chargeGather,
	TEMPEST = chargeGather,
	CRYSTALS = chargeGather,
	PILLAR = chargeGather,
	SANCTUARY = chargeGather,
	TWIN_WICKS = chargeGather, -- Liora: the flames kindle over the tome
	ROAD_HOME = chargeGather, -- Liora: light gathers at her feet as she lifts the lantern
	THUNDERHEAD = chargeGather, -- Orin: the storm gathers on his staff as he raises it
	STARFALL = chargeGather, -- Wren: starlight gathers as he opens the chart
	WAKE = chargeGather, -- Han's crossed blades; the wake's circle closes in
}
SkillVfx.Chargers = table.freeze(table.clone(CHARGERS))

-- Audio dispatch tables ----------------------------------------------------------------------
type StyleExtraSfx = {
	Key: string,
	DelayFromStart: number?,
	AtTarget: boolean?,
	Pitch: number?,
	VolumeScale: number?,
}

type StyleSfxSpec = {
	Cast: string?,
	CastPitch: number?,
	CastVolume: number?,
	Impact: string?,
	ImpactPitch: number?,
	ImpactVolume: number?,
	Extra: { StyleExtraSfx }?,
}

local STYLE_CHARGE_SFX: { [string]: string } = {
	BEAM = "BeamChargeBlast",
	CONSTELLATION = "ChronoEchoChime",
	SINGULARITY = "VaneChronoTick",
	LOOKING_GLASS = "ManaFlowLoop",
	LIGHTHOUSE = "ManaFlowLoop",
	MIRROR_STEP = "ManaFlowLoop",
	SHATTERDANCE = "ManaFlowLoop",
	REFRACTION = "ManaFlowLoop",
	HALL_OF_MIRRORS = "ManaFlowLoop",
	WHIRL = "SwordUnsheath",
	EXECUTE = "KatanaUnsheath",
	LAST_STAND = "SwordUnsheath",
	GILDED_FRENZY = "SwordUnsheath",
	PIERCER = "BowDraw",
	TWIN = "BowDraw",
}

-- Wind-up sound per artifact weapon type (CLAUDE.md: SWORD_SHIELD, DAGGERS, BOW, AXE, STAFF, TOME).
local WEAPON_CHARGE_SFX: { [string]: string } = {
	BOW = "BowDraw",
	CROSSBOW = "BowDraw",
	KATANA = "KatanaUnsheath",
	GREATSWORD = "SwordUnsheath",
	SWORD = "SwordUnsheath",
	SWORD_SHIELD = "SwordUnsheath",
	DAGGERS = "KatanaUnsheath", -- a short, sharp blade draw
	AXE = "AirWhoosh", -- the greataxe hauled back
	STAFF = "MagicSpark",
	TOME = "MagicSpark",
	ORB = "MagicSpark",
}

-- Styles whose cast sound already carries the attack: no separate wind-up sound, so a mage's
-- Basic is one clean bolt instead of a spark then a bolt every second.
local SILENT_CHARGE: { [string]: boolean } = {
	BOLT = true,
}

-- Hero weapon attacks (Basic and Special) play at 80%: they repeat constantly and sat above the
-- rest of the mix. Skills (tier 3) keep their full weight.
local WEAPON_ATTACK_VOLUME = 0.8

local STYLE_SFX: { [string]: StyleSfxSpec } = {
	BOLT = { Cast = "ScholarBasic", CastVolume = 0.85 },
	-- Marksman (Bow): Piercing Volley & Rain of Arrows
	VOLLEY = { Cast = "MarksmanSpecial", CastVolume = 0.92 },
	PIERCER = { Cast = "RailBeamPierce", CastVolume = 0.95, Impact = "VoidBeamDetonation", ImpactVolume = 0.85 },
	WHIRL = { Cast = "WhirlwindSpin", CastVolume = 0.9 },
	-- Vanguard (Sword & Shield): Shield Bash
	CLEAVE = { Cast = "VanguardSpecial", CastVolume = 0.92 },
	-- Striker (Daggers): Flurry Cross
	CROSS = { Cast = "StrikerSpecial", CastVolume = 0.90 },
	PLUNGE = { Cast = "HeroDashJump", CastVolume = 0.8, Impact = "HammerImpact", ImpactVolume = 0.95 },
	BEAM = { Cast = "AstralLaserBurst", CastVolume = 0.95, Impact = "VoidBeamDetonation", ImpactVolume = 0.85 },
	-- Berserker (Greataxe): Seismic Slam
	TREMOR = { Cast = "BerserkerSpecial", CastVolume = 0.94 },
	-- Scholar (Staff): Chain Lightning
	CHAIN = { Cast = "ScholarSpecial", CastVolume = 0.94 },
	RICOCHET = { Cast = "KunaiThrow", CastVolume = 0.85, Impact = "MirrorShatterEmp", ImpactVolume = 0.75 },
	TWIN = {
		Cast = "MarksmanBasic",
		CastVolume = 0.9,
		Extra = { { Key = "MarksmanBasic", DelayFromStart = 0.12, Pitch = 1.12, VolumeScale = 0.85 } },
		Impact = "MarkDetonation",
		ImpactVolume = 0.82,
	},
	-- Healer (Tome): Radiant Pulse
	MEND = { Cast = "HealerSpecial", CastVolume = 0.90 },
	-- Marksman (Bow): Rain of Arrows
	STORM = { Cast = "MarksmanSkill", CastVolume = 0.96 },
	CONSTELLATION = { Cast = "HeroAscensionTransform", CastVolume = 0.88, Impact = "MarkDetonation", ImpactVolume = 0.95 },
	EXECUTE = { Cast = "KatanaUnsheath", CastVolume = 0.95, Impact = "MarkDetonation", ImpactVolume = 0.95 },
	-- Vanguard (Sword & Shield): Fortress Aegis
	BULWARK = { Cast = "VanguardSkill", CastVolume = 0.96 },
	-- Striker (Daggers): Blade Tempest
	TEMPEST = { Cast = "StrikerSkill", CastVolume = 0.96 },
	GILT_CUT = { Cast = "SlashSword", CastPitch = 1.12, CastVolume = 0.88 },
	GILT_CLEAVE = { Cast = "SlashSword", CastPitch = 0.88, CastVolume = 0.9, Impact = "HammerImpact", ImpactVolume = 0.8 },
	LAST_STAND = { Cast = "HeroDashJump", CastVolume = 0.85, Impact = "SeismicCataclysm", ImpactVolume = 0.98 },
	GILDED_FRENZY = {
		Cast = "AuraPowerUp",
		CastVolume = 0.92,
		Extra = { { Key = "HeavyFlurryBarrage", DelayFromStart = 0.25, VolumeScale = 0.92 } },
		Impact = "LargeExplosion",
		ImpactVolume = 0.95,
	},
	POLISHED_BASH = { Cast = "VanguardSpecial", CastVolume = 0.88, Impact = "FortressAegis", ImpactVolume = 0.78 },
	DIAGONAL_SLASH = { Cast = "WhipCrack", CastVolume = 0.9 },
	LOOKING_GLASS = { Cast = "EyeFocusTrigger", CastVolume = 0.9, Impact = "DimensionalShiftGlitch", ImpactVolume = 0.85 },
	BEACON_BASH = { Cast = "VanguardSpecial", CastVolume = 0.88, Impact = "FortressAegis", ImpactVolume = 0.78 },
	LIGHTHOUSE = { Cast = "LightChimeSparkle", CastVolume = 0.92, Impact = "VanguardSkill", ImpactVolume = 0.85 },
	MIRROR_STEP = { Cast = "ShadowStepTechnique", CastVolume = 0.9, Impact = "StrikerBasic", ImpactVolume = 0.82 },
	SHATTERDANCE = {
		Cast = "MirrorShatterEmp",
		CastVolume = 0.95,
		Extra = { { Key = "ChronoParadoxGlitch", DelayFromStart = 0.3, VolumeScale = 0.88 } },
		Impact = "FlurryEightStrikes",
		ImpactVolume = 0.9,
	},
	REFRACTION = { Cast = "WhipCrack", CastVolume = 0.88, Impact = "MirrorShatterEmp", ImpactVolume = 0.82 },
	HALL_OF_MIRRORS = { Cast = "ChronoEchoChime", CastVolume = 0.95, Impact = "AbyssalNukeDetonation", ImpactVolume = 0.98 },
	WAKE = { Cast = "ShadowStepTechnique", CastVolume = 0.92, Impact = "ExplosiveWaveShock", ImpactVolume = 0.92 },
	-- Berserker (Greataxe): Crystalline Cataclysm
	CRYSTALS = { Cast = "BerserkerSkill", CastVolume = 0.96 },
	-- Scholar (Staff): Supernova Cataclysm
	PILLAR = { Cast = "ScholarSkill", CastVolume = 0.98 },
	-- Healer (Tome): Sanctuary Miracle
	SANCTUARY = { Cast = "HealerSkill", CastVolume = 0.96 },
	TWIN_WICKS = { Cast = "LightChimeSparkle", CastPitch = 0.92, CastVolume = 0.88 },
	-- Orin: the storm ring opens with a power-up; each bolt plays its own crack (playThunderhead).
	THUNDERHEAD = { Cast = "AuraPowerUp", CastPitch = 0.9, CastVolume = 0.85, Impact = "ExplosiveWaveShock", ImpactVolume = 0.8 },
	STARFALL = { Cast = "ScholarSkill", CastVolume = 0.9, Impact = "LargeExplosion", ImpactVolume = 0.9 },
	ROAD_HOME = { Cast = "SanctuaryMiracle", CastPitch = 0.94, CastVolume = 0.95 },
	SINGULARITY = {
		Cast = "TeleportWarp",
		CastVolume = 0.95,
		Extra = { { Key = "ChronoParadoxGlitch", DelayFromStart = 0.35, VolumeScale = 0.9 } },
		Impact = "VoidBeamDetonation",
		ImpactVolume = 0.98,
	},
}

local function emitChargeSfx(args: PlayArgs, recipe: Recipe, tierNum: number?)
	local sfx = args.Sfx
	if not sfx then
		return
	end
	if SILENT_CHARGE[recipe.Style] then
		return
	end
	local weapon = string.upper(tostring(args.WeaponType or ""))
	local own = recipe.Sound and recipe.Sound.Charge
	local soundKey = own or STYLE_CHARGE_SFX[recipe.Style] or WEAPON_CHARGE_SFX[weapon] or "AbilityActivation"
	local scale = if (tierNum or 1) >= 2 then 0.78 else 0.55
	if (tierNum or 1) < 3 then
		scale *= WEAPON_ATTACK_VOLUME
	end
	sfx(soundKey, args.Origin, 0, nil, scale)
end

local function resolveWeaponStyleSfx(style: string, weaponType: string?): StyleSfxSpec?
	local weapon = string.upper(tostring(weaponType or ""))
	if style == "SHOT" then
		if weapon == "BOW" then
			return { Cast = "MarksmanBasic", CastVolume = 0.85 }
		elseif weapon == "CROSSBOW" or weapon == "PISTOL" or weapon == "GUN" then
			return { Cast = "GunShotCannon", CastVolume = 0.82 }
		end
		return { Cast = "KunaiThrow", CastVolume = 0.82 }
	elseif style == "SLASH" then
		if weapon == "DAGGERS" or weapon == "DAGGER" or weapon == "DUAL_DAGGER" or weapon == "CLAW" then
			return { Cast = "StrikerBasic", CastVolume = 0.85 }
		elseif weapon == "AXE" then
			return { Cast = "BerserkerBasic", CastVolume = 0.88 }
		elseif weapon == "GREATSWORD" then
			return { Cast = "VanguardBasic", CastPitch = 0.86, CastVolume = 0.9 }
		elseif weapon == "HAMMER" or weapon == "MACE" then
			return { Cast = "BerserkerBasic", CastPitch = 0.92, CastVolume = 0.88 }
		end
		return { Cast = "VanguardBasic", CastVolume = 0.85 }
	elseif style == "BOLT" then
		if weapon == "STAFF" or weapon == "ORB" then
			return { Cast = "ScholarBasic", CastVolume = 0.85 }
		elseif weapon == "TOME" then
			return { Cast = "HealerBasic", CastVolume = 0.82 }
		end
	end
	return STYLE_SFX[style]
end

local function emitStyleSfx(args: PlayArgs, recipe: Recipe, startAt: number, arriveAt: number, now: number, tierNum: number?)
	local sfx = args.Sfx
	if not sfx then
		return
	end
	-- A hero's own sounds (SkillVfxCatalog TierRecipe.Sound) win over the style's.
	local spec: StyleSfxSpec? = (recipe.Sound :: any) or resolveWeaponStyleSfx(recipe.Style, args.WeaponType)
	if not spec then
		return
	end
	local tierMult = if (tierNum or 1) >= 3 then 1.0 elseif tierNum == 2 then 0.88 * WEAPON_ATTACK_VOLUME else 0.76 * WEAPON_ATTACK_VOLUME
	local castDelay = math.max(0, startAt - now)
	local impactDelay = math.max(0, arriveAt - now)

	if spec.Cast then
		sfx(spec.Cast, args.Origin, castDelay, spec.CastPitch, (spec.CastVolume or 1.0) * tierMult)
	end
	local targetPos: Vector3? = nil
	if spec.Extra then
		for _, extra in ipairs(spec.Extra) do
			local p = args.Origin
			if extra.AtTarget then
				targetPos = targetPos or args.Target()
				p = targetPos
			end
			sfx(extra.Key, p, castDelay + (extra.DelayFromStart or 0), extra.Pitch, (extra.VolumeScale or 1.0) * tierMult)
		end
	end
	if spec.Impact then
		targetPos = targetPos or args.Target()
		sfx(spec.Impact, targetPos, impactDelay, spec.ImpactPitch, (spec.ImpactVolume or 1.0) * tierMult)
	end
end

-- Plays the wind-up for the cue's attack, if its style has one. Returns false when there is
-- nothing to play or release has already passed.
function SkillVfx.PlayCharge(pool: VfxPool.VfxPool, args: PlayArgs): boolean
	local cue = args.Cue
	local tier = TIERS[cue.Tier]
	local recipe, palette = SkillVfxCatalog.Get(args.HeroId, args.WeaponType, tier or "")
	if not tier or not recipe or not palette then
		return false
	end
	local charger = CHARGERS[recipe.Style]
	local releaseAt = VfxMath.FlightWindow(cue)
	if not charger or args.Now >= releaseAt or not pool:Visible(args.Origin) then
		return false
	end
	local ok = charger({
		Pool = pool,
		Args = args,
		Recipe = recipe,
		Palette = palette,
		StartAt = args.Now,
		ReleaseAt = releaseAt,
	})
	if ok then
		emitChargeSfx(args, recipe, cue.Tier)
	end
	return ok
end

export type WindupArgs = {
	HeroId: string?,
	WeaponType: string?,
	Feet: Vector3, -- the ground under the hero
	Chest: () -> Vector3, -- followed live
	Tip: (() -> Vector3?)?, -- the weapon's head (VfxTip), followed live; nil or nil result: no weapon glow
	Height: number, -- the hero's height, studs (sizes scale with it)
	StartAt: number, -- server time the wind-up starts
	EndAt: number, -- server time the Skill strikes (its Release); the charge runs until then
	Lite: boolean?, -- fewer motes, rings and glints (other Masters' heroes), for frame rate
	Sfx: ((soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?) -> ())?,
	Shake: ((magnitude: number) -> ())?,
}

local WINDUP_FALLBACK: SkillVfxCatalog.Palette = {
	Primary = Color3.fromRGB(255, 214, 120),
	Secondary = Color3.fromRGB(240, 186, 82),
	Core = Color3.fromRGB(255, 250, 230),
}

local function windupPalette(heroId: string?, weaponType: string?): SkillVfxCatalog.Palette
	local _, found = SkillVfxCatalog.Get(heroId, weaponType, "SKILL")
	return found or WINDUP_FALLBACK
end

local function windupScale(height: number): number
	return math.clamp(height / 5, 0.8, 1.6)
end

-- The Skill wind-up's charge (HeroClips.Windup, the opening of every Skill), in the hero's Skill
-- palette. It runs from the wind-up through the Skill's own clip up to the moment it strikes, where
-- PlayWindupRelease bursts it out: a shockwave and a flash as it starts, a sigil and a glow under
-- the hero's feet, an aura shell and a spinning ring around it that flash on every pulse, light
-- streaming into its chest and its weapon's head, and motes rising off the ground.
function SkillVfx.PlayWindup(pool: VfxPool.VfxPool, args: WindupArgs): boolean
	if not pool:Visible(args.Feet) then
		return false
	end
	local palette = windupPalette(args.HeroId, args.WeaponType)
	local accent = palette.Accent or palette.Secondary
	local s, e = args.StartAt, math.max(args.StartAt + 0.4, args.EndAt)
	local k = windupScale(args.Height)
	local feet = args.Feet
	local chest = args.Chest
	local flat = VfxPrimitives.FLAT

	-- Ignition: a flash in the chest, a lens glint and a shockwave along the ground.
	VfxPrimitives.Burst(pool, chest(), palette.Core, 3.4 * k, s, 0.24)
	VfxPrimitives.Flare(pool, chest, 6 * k, palette.Core, s, 0.3)
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.6, To = 8 * k, Color = palette.Primary, StartAt = s, EndAt = s + 0.45, Width = 1.0 })
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.3, To = 5.5 * k, Color = palette.Core, StartAt = s + 0.05, EndAt = s + 0.4, Width = 0.45 })

	-- The ground: a turning sigil and a soft glow that spreads under it.
	VfxPrimitives.Sigil(pool, feet, 4.2 * k, palette, s, e + 0.15)
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(feet + Vector3.new(0, 0.1, 0)) * flat, Radius = 6 * k, Color = accent, StartAt = s, EndAt = e + 0.2, Grow = 0.3, Transparency = 0.6 })

	-- The aura: a shell round the hero and a spinning ring at the waist that flash on each pulse,
	-- the pulses quickening as the charge builds.
	local pulses: { number } = {}
	local beat = s + 0.2
	while beat < e do
		table.insert(pulses, beat)
		beat += math.max(0.12, 0.24 - 0.06 * (beat - s))
	end
	VfxPrimitives.Shell(pool, chest, 2.4 * k, palette.Primary, s + 0.05, e + 0.1)
	VfxPrimitives.Accretion(pool, { Center = feet + Vector3.new(0, 1.6 * k, 0), Radius = 3 * k, Tilt = math.rad(14), Inner = palette.Primary, Outer = palette.Core,
		StartAt = s, EndAt = e + 0.12, Spin = 1.8, Pulses = pulses })
	local lite = args.Lite == true
	for i, at in pulses do
		if i % 2 == 0 and not lite then
			VfxPrimitives.Ring(pool, { Center = feet, From = 1.2 * k, To = 4.8 * k, Color = palette.Secondary, StartAt = at, EndAt = at + 0.35, Width = 0.5 })
		end
	end

	-- Light streaming in: waves of motes into the chest, and a core there that swells and throbs.
	local wave, seed = s, 0
	while wave < e - 0.3 do
		local closeAt = math.min(e, wave + 1.1)
		VfxPrimitives.Converge(pool, chest, palette.Primary, 7.5 * k, if lite then 6 else 12, wave, closeAt, seed)
		if not lite then
			VfxPrimitives.Converge(pool, chest, palette.Core, 5 * k, 6, wave + 0.15, closeAt, seed + 1.3)
		end
		wave += 0.8
		seed += 0.7
	end
	VfxPrimitives.Orb(pool, {
		Center = chest,
		Diameter = function(now: number): number
			local t = VfxMath.Progress(s, e, now)
			return k * (0.5 + 1.8 * t) * (1 + 0.15 * math.sin((now - s) * 28))
		end,
		Color = palette.Core,
		Neon = true,
		Transparency = 0.25,
		StartAt = s,
		EndAt = e,
	})

	-- The weapon's head charges too.
	local tip = args.Tip
	if tip and tip() and not lite then
		local function tipAt(): Vector3
			return tip() or chest()
		end
		VfxPrimitives.Orb(pool, {
			Center = tipAt,
			Diameter = function(now: number): number
				return k * (0.35 + 0.8 * VfxMath.Progress(s, e, now)) * (1 + 0.2 * math.sin((now - s) * 34))
			end,
			Color = palette.Primary,
			Neon = true,
			Transparency = 0.2,
			StartAt = s + 0.1,
			EndAt = e,
		})
		VfxPrimitives.Converge(pool, tipAt, palette.Secondary, 3 * k, 8, s + 0.1, e, 2.6)
		for _, at in pulses do
			VfxPrimitives.Flare(pool, tipAt, 2.2 * k, palette.Core, at, 0.16)
		end
	end

	-- Motes rising off the ground all the way through.
	local rise = s
	while rise < e - 0.1 do
		VfxPrimitives.Motes(pool, feet + Vector3.new(0, 0.6, 0), palette.Primary, rise, if lite then 4 else 6, 0.7)
		rise += if lite then 0.45 else 0.3
	end

	local sfx = args.Sfx
	if sfx then
		sfx("AuraPowerUp", chest(), 0, nil, 0.9)
	end
	if args.Shake then
		args.Shake(0.22)
	end
	return true
end

export type WindupReleaseArgs = {
	HeroId: string?,
	WeaponType: string?,
	Feet: Vector3,
	Chest: () -> Vector3,
	Height: number,
	At: number, -- server time the Skill strikes (its cue's StartServerTime + ReleaseSeconds)
	Sfx: ((soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?) -> ())?,
	Shake: ((magnitude: number) -> ())?,
}

-- The end of the wind-up's charge, on the Skill's strike: the gathered light collapses into the
-- chest and bursts out with a flash, a glint and a wide double shockwave.
function SkillVfx.PlayWindupRelease(pool: VfxPool.VfxPool, args: WindupReleaseArgs, now: number): boolean
	if not pool:Visible(args.Feet) then
		return false
	end
	local palette = windupPalette(args.HeroId, args.WeaponType)
	local accent = palette.Accent or palette.Secondary
	local k = windupScale(args.Height)
	local at = math.max(now, args.At)
	local feet, chest = args.Feet, args.Chest
	VfxPrimitives.Implode(pool, chest(), palette.Core, 4.5 * k, math.max(now, at - 0.12), 0.12)
	VfxPrimitives.At(pool, at, function()
		VfxPrimitives.Burst(pool, chest(), palette.Core, 5.5 * k, at, 0.32)
	end)
	VfxPrimitives.Flare(pool, chest, 9 * k, palette.Core, at, 0.35)
	VfxPrimitives.Ring(pool, { Center = feet, From = 1, To = 11 * k, Color = palette.Primary, StartAt = at, EndAt = at + 0.5, Width = 1.2 })
	VfxPrimitives.Ring(pool, { Center = feet, From = 0.5, To = 7.5 * k, Color = accent, StartAt = at + 0.05, EndAt = at + 0.5, Width = 0.6 })
	local sfx = args.Sfx
	if sfx then
		sfx("AbilityActivation", chest(), math.max(0, at - now - 0.05), nil, 0.85)
	end
	local shake = args.Shake
	if shake then
		VfxPrimitives.At(pool, at, function()
			shake(0.34)
		end)
	end
	return true
end

-- One share of The Last Lighthouse's leftover barrier (the server's HARBOR_LIGHT message): a mote
-- of white-gold light flies from Halcyon to the ally it heals and blooms there.
function SkillVfx.PlayHarborLight(
	pool: VfxPool.VfxPool,
	heroId: string?,
	from: Vector3,
	to: Vector3,
	now: number,
	sfx: ((soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?) -> ())?
)
	if not pool:Visible(from, to) then
		return
	end
	local recipe = heroId and SkillVfxCatalog.Heroes[heroId]
	local palette = (recipe and recipe.Palette) or SkillVfxCatalog.Weapons.SWORD_SHIELD.Palette
	local travel = math.clamp(VfxMath.Distance(from, to) / 50, 0.12, 0.45)
	VfxPrimitives.Flare(pool, fixed(from), 3, palette.Core, now, 0.25)
	if sfx then
		sfx("LightChimeSparkle", to, travel, 1.1, 0.7)
	end
	local body = projectile({ Style = "SHOT", Projectile = "BOLT", Scale = 0.7, Trail = 0.3 } :: any, palette)
	fly(pool, body, from, fixed(to), now, now + travel, 1.2, function(at: Vector3)
		VfxPrimitives.Flare(pool, fixed(at), 3.2, palette.Primary, now + travel, 0.4)
		VfxPrimitives.Motes(pool, at, palette.Secondary, now + travel, 6, 0.6)
	end)
end

-- A reflected hit (Caspian's Looking-Glass Bulwark, the server's REFLECT message): a mirror glint
-- on the hero and a bolt of light flying back into the shooter, in the hero's palette.
function SkillVfx.PlayReflect(
	pool: VfxPool.VfxPool,
	heroId: string?,
	from: Vector3,
	to: Vector3,
	now: number,
	sfx: ((soundKey: string, pos: Vector3, delaySeconds: number?, pitch: number?, volumeScale: number?) -> ())?
)
	if not pool:Visible(from, to) then
		return
	end
	local recipe = heroId and SkillVfxCatalog.Heroes[heroId]
	local palette = (recipe and recipe.Palette) or SkillVfxCatalog.Weapons.SWORD_SHIELD.Palette
	local travel = math.clamp(VfxMath.Distance(from, to) / 80, 0.1, 0.3)
	VfxPrimitives.Flare(pool, fixed(from), 4, palette.Core, now, 0.3)
	VfxPrimitives.FlightRing(pool, from, to - from, 1.8, palette.Secondary, now)
	if sfx then
		sfx("MirrorShatterEmp", from, 0, 1.2, 0.72)
	end
	local body = projectile({ Style = "SHOT", Projectile = "BOLT", Scale = 0.9, Trail = 0.25 } :: any, palette)
	fly(pool, body, from, fixed(to), now, now + travel, 0.4, function(at: Vector3)
		VfxPrimitives.Burst(pool, at, palette.Primary, 2.6, now + travel, 0.3)
		VfxPrimitives.Flare(pool, fixed(at), 2.6, palette.Secondary, now + travel, 0.25)
	end)
end

-- A Waystone lantern (Liora's The Road Home, the server's WAYSTONE message): a mote of light flies
-- from her to the spot, then a brass lantern on a post lights up there with a warm glow and a
-- ring over its healing radius that pulses on each of the server's heal ticks, and goes out when
-- the lanterns expire. `ground` is the server's lantern position (hero foot height).
local LANTERN_POST, LANTERN_GLOW = Color3.fromRGB(120, 86, 52), Color3.fromRGB(255, 178, 74)

local function buildWaystone(): Model
	local model = Instance.new("Model")
	model.Name = "VfxWaystone"
	local post = VfxPrimitives.NewPart("Post", Enum.PartType.Cylinder, Enum.Material.Wood)
	post.Size = Vector3.new(2.6, 0.22, 0.22)
	post.Color = LANTERN_POST
	post.Parent = model
	local cap = VfxPrimitives.NewPart("Cap", Enum.PartType.Block, Enum.Material.Metal)
	cap.Size = Vector3.new(0.7, 0.16, 0.7)
	cap.Color = Color3.fromRGB(196, 150, 72)
	cap.Parent = model
	local glow = VfxPrimitives.NewPart("Glow", Enum.PartType.Block, Enum.Material.Neon)
	glow.Size = Vector3.new(0.5, 0.6, 0.5)
	glow.Color = LANTERN_GLOW
	glow.Parent = model
	local base = VfxPrimitives.NewPart("Base", Enum.PartType.Block, Enum.Material.Metal)
	base.Size = Vector3.new(0.62, 0.1, 0.62)
	base.Color = Color3.fromRGB(196, 150, 72)
	base.Parent = model
	local light = Instance.new("PointLight")
	light.Color = LANTERN_GLOW
	light.Range = 12
	light.Shadows = false
	light.Parent = glow
	model.PrimaryPart = post
	return model
end

function SkillVfx.PlayWaystone(pool: VfxPool.VfxPool, heroId: string?, from: Vector3, ground: Vector3, now: number)
	if not pool:Visible(from, ground) then
		return
	end
	local recipe = heroId and SkillVfxCatalog.Heroes[heroId]
	local palette = (recipe and recipe.Palette) or SkillVfxCatalog.Weapons.TOME.Palette
	local skill = ArchetypeCombatSkills.GetSkillProfile(heroId, "Healer").Skill
	local radius = skill.Radius or 10
	local duration = skill.Duration or 6
	local travel = math.clamp(VfxMath.Distance(from, ground) / 40, 0.2, 0.5)
	local lit = now + travel
	local out = lit + duration + 0.3
	local mote = projectile({ Style = "BOLT", Projectile = "ORB", Scale = 0.7, Trail = 0.3 } :: any, palette)
	fly(pool, mote, from, fixed(ground + Vector3.new(0, 2.2, 0)), now, lit, 3, nil)
	VfxPrimitives.Flare(pool, fixed(ground + Vector3.new(0, 2.2, 0)), 4, palette.Core, lit, 0.35)
	VfxPrimitives.Ring(pool, { Center = ground, From = 0.5, To = radius, Color = palette.Primary, StartAt = lit, EndAt = lit + 0.5, Width = 0.5 })
	VfxPrimitives.Disc(pool, { CFrame = CFrame.new(ground + Vector3.new(0, 0.1, 0)) * VfxPrimitives.FLAT, Radius = radius, Color = palette.Secondary, StartAt = lit, EndAt = out, Grow = 0.25, Transparency = 0.8 })
	for pulse = 1, math.floor(duration) do
		local at = lit + pulse - travel -- the server heals a second after the cast, then every second
		if at > lit then
			VfxPrimitives.Ring(pool, { Center = ground, From = radius * 0.2, To = radius, Color = palette.Primary, StartAt = at, EndAt = at + 0.5, Width = 0.35 })
			VfxPrimitives.Motes(pool, ground + Vector3.new(0, 2.4, 0), palette.Primary, at, 3, 0.7)
		end
	end
	local model = pool:Acquire("WAYSTONE", buildWaystone)
	local post = model:FindFirstChild("Post") :: BasePart
	local cap = model:FindFirstChild("Cap") :: BasePart
	local glow = model:FindFirstChild("Glow") :: BasePart
	local base = model:FindFirstChild("Base") :: BasePart
	local light = glow:FindFirstChildOfClass("PointLight") :: PointLight
	local seed = (ground.X * 7.3 + ground.Z * 3.1) % (math.pi * 2)
	local function place(t: number, show: number)
		local rise = 1 - (1 - math.min(1, t)) ^ 2
		local origin = ground + Vector3.new(0, -2.6 * (1 - rise), 0)
		post.CFrame = CFrame.new(origin + Vector3.new(0, 1.3, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		local sway = CFrame.Angles(0, 0, math.sin(seed + t * 2) * 0.08)
		local head = CFrame.new(origin + Vector3.new(0, 2.6, 0)) * sway
		cap.CFrame = head * CFrame.new(0, -0.1, 0)
		glow.CFrame = head * CFrame.new(0, -0.5, 0)
		base.CFrame = head * CFrame.new(0, -0.85, 0)
		for _, part in { post, cap, base } do
			part.Transparency = 1 - show
		end
		glow.Transparency = 1 - show * (0.85 + 0.15 * math.sin(t * 9 + seed))
		light.Brightness = 1.6 * show
	end
	place(0, 0)
	pool:Show(model)
	pool:Run({
		Update = function(t: number): boolean
			if t < lit then
				return false
			end
			local fadeOut = 1 - VfxMath.Progress(out - 0.4, out, t)
			place((t - lit) / 0.35, fadeOut)
			return t >= out
		end,
		Cleanup = function()
			light.Brightness = 0
			pool:Release(model)
		end,
	})
end

-- Pilgrim's Lantern (Liora's passive, the server's LANTERN_MEND message): a small ember of
-- lantern light drifts from her to the ally it healed and blooms there.
function SkillVfx.PlayLanternMend(pool: VfxPool.VfxPool, heroId: string?, from: Vector3, to: Vector3, now: number)
	if not pool:Visible(from, to) then
		return
	end
	local recipe = heroId and SkillVfxCatalog.Heroes[heroId]
	local palette = (recipe and recipe.Palette) or SkillVfxCatalog.Weapons.TOME.Palette
	local travel = math.clamp(VfxMath.Distance(from, to) / 30, 0.25, 0.8)
	local ember = projectile({ Style = "BOLT", Projectile = "ORB", Scale = 0.4, Trail = 0.35 } :: any, palette)
	fly(pool, ember, from, fixed(to), now, now + travel, 1.6, function(at: Vector3)
		VfxPrimitives.Flare(pool, fixed(at), 1.6, palette.Core, now + travel, 0.25)
		VfxPrimitives.Motes(pool, at, palette.Primary, now + travel, 3, 0.6)
	end)
end

-- Plays the cue's attack. Returns false when this hero has no recipe, the hit already landed,
-- or the whole effect is too far from the camera.
function SkillVfx.Play(pool: VfxPool.VfxPool, args: PlayArgs): boolean
	local cue = args.Cue
	local tier = TIERS[cue.Tier]
	local recipe, palette = SkillVfxCatalog.Get(args.HeroId, args.WeaponType, tier or "")
	if not tier or not recipe or not palette then
		return false
	end
	local player = PLAYERS[recipe.Style]
	if not player or (recipe.Projectile and not ProjectileVfx.Has(recipe.Projectile)) then
		return false
	end
	local releaseAt, arriveAt = VfxMath.FlightWindow(cue)
	if args.Now > arriveAt + LATE_GRACE or not pool:Visible(args.Origin, cue.Aim) then
		return false
	end
	local startAt = math.max(releaseAt, args.Now)
	player({
		Pool = pool,
		Args = args,
		Recipe = recipe,
		Palette = palette,
		StartAt = startAt,
		ArriveAt = arriveAt,
	})
	emitStyleSfx(args, recipe, startAt, arriveAt, args.Now, cue.Tier)
	return true
end

return table.freeze(SkillVfx)
