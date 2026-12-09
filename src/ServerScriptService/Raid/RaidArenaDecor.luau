--!strict
-- Raid arena set dressing (docs/raid-boss-plan.md §7). RaidArenaBuilder owns the playable geometry (floor disc,
-- rim, invisible fence, staging pad, gate); this module only dresses it, so nothing here changes where heroes,
-- the boss or Masters can stand:
--   * Shared (BuildShared, once per arena): a floating-island underside, a rune circle and flagstone ring inlaid in
--     the floor, a stepped boss dais ringed by rune obelisks, a gothic rift gate behind the boss, a colonnade of
--     arches with banners and braziers on the rim, floating rocks and ruined spires out in the void, a fog sea far
--     below, and drifting motes over the floor.
--   * Per boss (BuildBossLayer, on every Retheme): the Hollow King's broken throne and grave-swords, the
--     Thousand-Eyed's floating eyes and void rifts, the Broodmother's webs, egg sacs and bones, the Shardbound's
--     crystal clusters and gold veins.
-- Every piece is anchored and non-colliding, non-queryable and non-touchable (it never blocks a path, a ground
-- raycast or a hit). Colours come from the boss palette through the RaidTheme attribute (Paint).
local RS = game:GetService("ReplicatedStorage")
local RaidConfig = require(RS.Shared.Config.RaidConfig)

local Decor = {}

local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local FLOOR_TOP = 0.36 -- top of the arena's inner floor (RaidArenaBuilder)

type Role = "Floor" | "FloorDark" | "FloorLight" | "Trim" | "TrimDark" | "Glow" | "GlowSoft" | "Fog" | "Rock" | "Banner"

-- Role colour for a boss palette.
function Decor.RoleColor(role: string, boss: RaidConfig.Boss): Color3?
	local a = boss.Arena
	if role == "Floor" then return a.Floor
	elseif role == "FloorDark" then return a.Floor:Lerp(BLACK, 0.4)
	elseif role == "FloorLight" then return a.Floor:Lerp(WHITE, 0.1)
	elseif role == "Trim" then return a.Trim
	elseif role == "TrimDark" then return a.Trim:Lerp(BLACK, 0.45)
	elseif role == "Glow" then return boss.Accent
	elseif role == "GlowSoft" then return boss.Accent:Lerp(WHITE, 0.35)
	elseif role == "Fog" then return a.Fog
	elseif role == "Rock" then return a.Floor:Lerp(Color3.fromRGB(58, 54, 62), 0.55)
	elseif role == "Banner" then return boss.Accent:Lerp(BLACK, 0.45)
	end
	return nil
end

local function deco(parent: Instance, name: string, size: Vector3, cf: CFrame, role: Role?, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Material = material or Enum.Material.Slate
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = size.Magnitude > 14
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then p.Shape = shape end
	if role then p:SetAttribute("RaidTheme", role) end
	p.Parent = parent
	return p
end

local function wedge(parent: Instance, name: string, size: Vector3, cf: CFrame, role: Role?, material: Enum.Material?): WedgePart
	local p = Instance.new("WedgePart")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Material = material or Enum.Material.Slate
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = size.Magnitude > 14
	if role then p:SetAttribute("RaidTheme", role) end
	p.Parent = parent
	return p
end

-- A flat disc lying on the floor (cylinders run along X, so turn them onto their side).
local function disc(parent: Instance, name: string, radius: number, thick: number, cf: CFrame, role: Role?, material: Enum.Material?): Part
	return deco(parent, name, Vector3.new(thick, radius * 2, radius * 2), cf * CFrame.Angles(0, 0, math.rad(90)), role, material, Enum.PartType.Cylinder)
end

local function light(parent: Instance, range: number, brightness: number, role: Role?)
	local l = Instance.new("PointLight")
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	if role then l:SetAttribute("RaidTheme", role) end
	l.Parent = parent
end

local function fire(parent: Instance, size: number, heat: number)
	local f = Instance.new("Fire")
	f.Size = size
	f.Heat = heat
	f:SetAttribute("RaidTheme", "Glow")
	f.Parent = parent
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.LightEmission = 1
	e.LightInfluence = 0
	for k, v in props do (e :: any)[k] = v end
	e:SetAttribute("RaidTheme", "Glow")
	e.Parent = parent
	return e
end

-- Shared dressing -------------------------------------------------------------------------------------------------
function Decor.BuildShared(model: Model, origin: Vector3, bossHome: Vector3, stagingHalfWidth: number)
	local R = RaidConfig.ArenaRadius
	local folder = Instance.new("Folder")
	folder.Name = "Decor"
	folder.Parent = model
	local rng = Random.new(6060)
	local at = function(x: number, y: number, z: number): CFrame return CFrame.new(origin + Vector3.new(x, y, z)) end
	local inStagingGap = function(x: number, z: number, pad: number): boolean
		return z > R - RaidConfig.StagingDepth - 6 and math.abs(x) < stagingHalfWidth + pad
	end

	-- 1. Floating-island underside: stacked, narrowing rock tiers hang below the floor disc.
	local under = Instance.new("Folder")
	under.Name = "Underside"
	under.Parent = folder
	local tiers = { { R + 4, 10 }, { R * 0.86, 16 }, { R * 0.66, 20 }, { R * 0.44, 24 }, { R * 0.22, 26 } }
	local y = -6
	for i, t in tiers do
		local radius, h = t[1], t[2]
		disc(under, "UnderTier" .. i, radius, h, at(0, y - h / 2, 0), if i % 2 == 0 then "Rock" else "FloorDark", Enum.Material.Rock)
		y -= h - 2
	end
	-- Jagged rock teeth hanging off the rim of the island.
	for i = 0, 27 do
		local a = (i + rng:NextNumber(-0.3, 0.3)) / 28 * math.pi * 2
		local r = R + rng:NextNumber(-6, 2)
		local h = rng:NextNumber(14, 34)
		local w = rng:NextNumber(10, 18)
		local cf = CFrame.lookAt(origin + Vector3.new(math.sin(a) * r, -6 - h / 2, math.cos(a) * r), origin + Vector3.new(0, -6 - h / 2, 0))
		wedge(under, "Tooth", Vector3.new(w, h, w * 0.8), cf * CFrame.Angles(math.pi, 0, 0), "Rock", Enum.Material.Rock)
	end
	-- Glowing crystals hanging from the underside, catching the boss's light.
	for i = 0, 9 do
		local a = (i + 0.5) / 10 * math.pi * 2
		local r = R * 0.6
		local h = rng:NextNumber(8, 16)
		local cf = CFrame.new(origin + Vector3.new(math.sin(a) * r, -30 - h / 2, math.cos(a) * r)) * CFrame.Angles(math.pi, a, 0)
		local crystal = wedge(under, "UnderCrystal", Vector3.new(3, h, 3), cf, "Glow", Enum.Material.Neon)
		crystal.Transparency = 0.2
	end

	-- 2. Floor inlay: a rune circle in the centre and a flagstone ring around it (flush, purely visual).
	local inlay = Instance.new("Folder")
	inlay.Name = "Inlay"
	inlay.Parent = folder
	for _, ring in { { 18, 0.9 }, { 44, 1.2 }, { 48, 0.6 }, { 92, 1.4 } } do
		local r, w = ring[1], ring[2]
		local segs = math.max(24, math.floor(r * 0.9))
		for i = 0, segs - 1 do
			local a = (i + 0.5) / segs * math.pi * 2
			local cf = CFrame.lookAt(origin + Vector3.new(math.sin(a) * r, FLOOR_TOP + 0.04, math.cos(a) * r), origin + Vector3.new(0, FLOOR_TOP + 0.04, 0))
			deco(inlay, "RuneRing", Vector3.new(2 * math.pi * r / segs + 0.15, 0.08, w), cf, "Glow", Enum.Material.Neon).Transparency = 0.35
		end
	end
	-- Spokes and rune glyph bars between the inner rings.
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		local mid = 31
		local cf = CFrame.lookAt(origin + Vector3.new(math.sin(a) * mid, FLOOR_TOP + 0.04, math.cos(a) * mid), origin + Vector3.new(0, FLOOR_TOP + 0.04, 0))
		deco(inlay, "Spoke", Vector3.new(0.7, 0.08, 26), cf, "Glow", Enum.Material.Neon).Transparency = 0.45
		for g = 0, 2 do
			local ga = a + (g - 1) * 0.07 + math.pi / 12
			local gr = 46
			local gcf = CFrame.lookAt(origin + Vector3.new(math.sin(ga) * gr, FLOOR_TOP + 0.05, math.cos(ga) * gr), origin + Vector3.new(0, FLOOR_TOP + 0.05, 0))
			deco(inlay, "Glyph", Vector3.new(0.6, 0.08, 2.2 + g % 2), gcf * CFrame.Angles(0, (g - 1) * 0.6, 0), "GlowSoft", Enum.Material.Neon).Transparency = 0.3
		end
	end
	-- Flagstones: alternating slabs between the rune circle and the outer ring, with a few cracked out.
	for ringIdx, ring in { { 58, 10 }, { 70, 10 }, { 82, 10 } } do
		local r, depth = ring[1], ring[2]
		local segs = math.floor(r * 0.42)
		for i = 0, segs - 1 do
			if rng:NextNumber() < 0.08 then continue end
			local a = (i + 0.5 + ringIdx * 0.33) / segs * math.pi * 2
			local cf = CFrame.lookAt(origin + Vector3.new(math.sin(a) * r, FLOOR_TOP + 0.03, math.cos(a) * r), origin + Vector3.new(0, FLOOR_TOP + 0.03, 0))
			local role: Role = if (i + ringIdx) % 3 == 0 then "FloorLight" elseif (i + ringIdx) % 3 == 1 then "Floor" else "FloorDark"
			deco(inlay, "Flagstone", Vector3.new(2 * math.pi * r / segs - 0.5, 0.06, depth - 0.6), cf * CFrame.Angles(0, rng:NextNumber(-0.03, 0.03), 0), role, Enum.Material.Cobblestone)
		end
	end
	-- Cracks across the outer floor.
	for _ = 1, 26 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(96, R - 10)
		local x, z = math.sin(a) * r, math.cos(a) * r
		if inStagingGap(x, z, 4) then continue end
		local len = rng:NextNumber(6, 16)
		deco(inlay, "Crack", Vector3.new(rng:NextNumber(0.25, 0.6), 0.06, len), at(x, FLOOR_TOP + 0.04, z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0), "FloorDark", Enum.Material.Basalt)
	end

	-- 3. Boss dais: stepped tiers, a glowing lip and rune obelisks around it.
	local dais = Instance.new("Folder")
	dais.Name = "Dais"
	dais.Parent = folder
	local home = bossHome
	disc(dais, "DaisStep", 28, 0.5, at(home.X, FLOOR_TOP + 0.05, home.Z), "TrimDark", Enum.Material.Marble)
	disc(dais, "DaisLip", 23.4, 0.3, at(home.X, 1.85, home.Z), "Glow", Enum.Material.Neon).Transparency = 0.5
	disc(dais, "DaisSeal", 14, 0.25, at(home.X, 2.0, home.Z), "Trim", Enum.Material.Marble)
	disc(dais, "DaisSealRune", 10, 0.27, at(home.X, 2.02, home.Z), "Glow", Enum.Material.Neon).Transparency = 0.55
	for i = 0, 7 do
		local a = (i + 0.5) / 8 * math.pi * 2
		local r = 31
		local x, z = home.X + math.sin(a) * r, home.Z + math.cos(a) * r
		local h = if i % 2 == 0 then 16 else 11
		local cf = CFrame.lookAt(origin + Vector3.new(x, FLOOR_TOP + h / 2, z), origin + Vector3.new(home.X, FLOOR_TOP + h / 2, home.Z))
		deco(dais, "Obelisk", Vector3.new(2.6, h, 2.6), cf, "Floor", Enum.Material.Slate)
		wedge(dais, "ObeliskCap", Vector3.new(2.6, 2.4, 2.6), cf * CFrame.new(0, h / 2 + 1.2, 0), "TrimDark", Enum.Material.Slate)
		local rune = deco(dais, "ObeliskRune", Vector3.new(0.8, h * 0.55, 0.3), cf * CFrame.new(0, 0.5, -1.35), "Glow", Enum.Material.Neon)
		rune.Transparency = 0.15
		if i % 2 == 0 then light(rune, 14, 0.9, "Glow") end
	end

	-- 4. The rift gate behind the boss: twin towers, an arch and a swirling rift between them.
	local gate = Instance.new("Folder")
	gate.Name = "RiftGate"
	gate.Parent = folder
	local gz = -R - 26
	for _, side in { -1, 1 } do
		local tx = side * 34
		deco(gate, "GateTower", Vector3.new(16, 78, 16), at(tx, 33, gz), "Floor", Enum.Material.Slate)
		deco(gate, "GateBand", Vector3.new(17, 3, 17), at(tx, 24, gz), "TrimDark", Enum.Material.Slate)
		deco(gate, "GateBand", Vector3.new(17, 3, 17), at(tx, 52, gz), "TrimDark", Enum.Material.Slate)
		wedge(gate, "GateSpire", Vector3.new(16, 22, 8), at(tx, 83, gz - 4) * CFrame.Angles(0, 0, 0), "Floor", Enum.Material.Slate)
		wedge(gate, "GateSpire", Vector3.new(16, 22, 8), at(tx, 83, gz + 4) * CFrame.Angles(0, math.pi, 0), "Floor", Enum.Material.Slate)
		local lamp = deco(gate, "GateLamp", Vector3.new(4, 6, 4), at(tx - side * 8.6, 40, gz + 6), "Glow", Enum.Material.Neon)
		light(lamp, 30, 1.6, "Glow")
	end
	deco(gate, "GatePlinth", Vector3.new(104, 12, 34), at(0, -6, gz + 4), "Rock", Enum.Material.Rock)
	wedge(gate, "GatePlinthKeel", Vector3.new(90, 30, 30), at(0, -27, gz + 4) * CFrame.Angles(math.pi, 0, 0), "Rock", Enum.Material.Rock)
	deco(gate, "GateStair", Vector3.new(40, 1, 10), at(0, 0.5, gz + 16), "TrimDark", Enum.Material.Slate)
	-- Arch: a ring of blocks over the opening.
	for i = 0, 12 do
		local a = i / 12 * math.pi
		local ax, ay = math.cos(a) * 26, math.sin(a) * 26
		deco(gate, "ArchStone", Vector3.new(7.5, 6, 12), at(ax, 50 + ay, gz) * CFrame.Angles(0, 0, a + math.pi / 2), if i % 2 == 0 then "Floor" else "FloorLight", Enum.Material.Slate)
	end
	local keystone = deco(gate, "Keystone", Vector3.new(6, 9, 13), at(0, 80, gz), "Trim", Enum.Material.Marble)
	light(keystone, 26, 1.2, "Glow")
	local rift = deco(gate, "Rift", Vector3.new(0.6, 74, 46), at(0, 38, gz) * CFrame.Angles(0, math.rad(90), 0), "Glow", Enum.Material.Neon, Enum.PartType.Cylinder)
	rift.Transparency = 0.45
	local riftCore = deco(gate, "RiftCore", Vector3.new(0.8, 48, 30), at(0, 38, gz + 0.4) * CFrame.Angles(0, math.rad(90), 0), "Fog", Enum.Material.Neon, Enum.PartType.Cylinder)
	riftCore.Transparency = 0.1
	light(rift, 60, 2.2, "Glow")
	emitter(rift, {
		Rate = 30, Lifetime = NumberRange.new(2, 3.5), Speed = NumberRange.new(4, 9), SpreadAngle = Vector2.new(60, 60),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) }),
		EmissionDirection = Enum.NormalId.Back,
	})
	-- Wall stubs tying the gate into the rim.
	for _, side in { -1, 1 } do
		deco(gate, "GateWall", Vector3.new(40, 22, 7), at(side * 60, 11, gz + 8) * CFrame.Angles(0, side * 0.35, 0), "Floor", Enum.Material.Slate)
	end

	-- 5. Colonnade on the rim: dressed pillars with braziers and banners, arches between them, broken stumps.
	local colonnade = Instance.new("Folder")
	colonnade.Name = "Colonnade"
	colonnade.Parent = folder
	local segments = 32
	local pillarAngles: { number } = {}
	for i = 0, segments - 1, 4 do
		local a = (i + 0.5) / segments * math.pi * 2
		local x, z = math.sin(a) * (R + 2), math.cos(a) * (R + 2)
		if inStagingGap(x, z, 6) then continue end
		table.insert(pillarAngles, a)
		local cf = CFrame.lookAt(origin + Vector3.new(x, 0, z), origin)
		deco(colonnade, "PillarBase", Vector3.new(8, 3, 8), cf * CFrame.new(0, 1.5, 0), "TrimDark", Enum.Material.Slate)
		deco(colonnade, "PillarCapital", Vector3.new(7.5, 2.5, 7.5), cf * CFrame.new(0, 25, 0), "Trim", Enum.Material.Marble)
		deco(colonnade, "PillarBowl", Vector3.new(3, 6, 6), cf * CFrame.new(0, 27.2, 0) * CFrame.Angles(0, 0, math.rad(90)), "TrimDark", Enum.Material.Metal, Enum.PartType.Cylinder)
		local banner = deco(colonnade, "Banner", Vector3.new(4.2, 13, 0.25), cf * CFrame.new(0, 13, -2.7), "Banner", Enum.Material.Fabric)
		banner.CastShadow = false
		deco(colonnade, "BannerRod", Vector3.new(5, 0.4, 0.4), cf * CFrame.new(0, 19.6, -2.8), "Trim", Enum.Material.Metal)
		wedge(colonnade, "BannerTail", Vector3.new(4.2, 2.4, 0.25), cf * CFrame.new(0, 5.3, -2.7) * CFrame.Angles(0, 0, math.pi), "Banner", Enum.Material.Fabric)
		deco(colonnade, "BannerSigil", Vector3.new(1.6, 1.6, 0.3), cf * CFrame.new(0, 14, -2.85) * CFrame.Angles(0, 0, math.rad(45)), "Glow", Enum.Material.Neon)
	end
	-- Arches between neighbouring pillars (outside the fence, purely skyline).
	for i = 1, #pillarAngles - 1 do
		local a0, a1 = pillarAngles[i], pillarAngles[i + 1]
		if a1 - a0 > math.pi / 3 then continue end -- the gap over the staging pad
		local mid = (a0 + a1) / 2
		local half = (R + 2) * math.sin((a1 - a0) / 2)
		local base = CFrame.lookAt(origin + Vector3.new(math.sin(mid) * (R + 2) * math.cos((a1 - a0) / 2), 0, math.cos(mid) * (R + 2) * math.cos((a1 - a0) / 2)), origin)
		for k = 1, 9 do
			local t = k / 10 * math.pi
			local ax, ay = math.cos(t) * half, math.sin(t) * half * 0.42
			deco(colonnade, "ArchStone", Vector3.new(half * 0.36, 2.6, 3.6), base * CFrame.new(ax, 22 + ay, 0) * CFrame.Angles(0, 0, t + math.pi / 2), "Floor", Enum.Material.Slate)
		end
		local apex = 22 + half * 0.42
		deco(colonnade, "ArchChain", Vector3.new(0.35, 9, 0.35), base * CFrame.new(0, apex - 4.5, 0), "TrimDark", Enum.Material.Metal)
		local lantern = deco(colonnade, "ArchLantern", Vector3.new(1.4, 2, 1.4), base * CFrame.new(0, apex - 10, 0), "Glow", Enum.Material.Neon)
		light(lantern, 16, 0.8, "Glow")
	end
	-- Broken pillar stumps and rubble between the standing pillars.
	for i = 0, segments - 1 do
		if i % 4 == 0 or i % 2 == 1 then continue end
		local a = (i + 0.5) / segments * math.pi * 2
		local x, z = math.sin(a) * (R + 9), math.cos(a) * (R + 9)
		if inStagingGap(x, z, 10) then continue end
		local h = rng:NextNumber(6, 13)
		local cf = CFrame.lookAt(origin + Vector3.new(x, h / 2, z), origin + Vector3.new(0, h / 2, 0)) * CFrame.Angles(rng:NextNumber(-0.12, 0.12), 0, rng:NextNumber(-0.15, 0.15))
		deco(colonnade, "Stump", Vector3.new(5, h, 5), cf, "Floor", Enum.Material.Slate)
		for _ = 1, 3 do
			local rx, rz = x + rng:NextNumber(-5, 5), z + rng:NextNumber(-5, 5)
			local s = rng:NextNumber(1.2, 3)
			deco(colonnade, "Rubble", Vector3.new(s, s * 0.7, s), at(rx, s * 0.3, rz) * CFrame.Angles(rng:NextNumber(0, 1), rng:NextNumber(0, 3), 0), "FloorDark", Enum.Material.Slate)
		end
	end

	-- 6. The void: floating rocks, ruined spires on the horizon and a fog sea far below.
	local void = Instance.new("Folder")
	void.Name = "Void"
	void.Parent = folder
	for i = 1, 22 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(R + 70, R + 300)
		local x, z = math.sin(a) * r, math.cos(a) * r
		if z > R and math.abs(x) < 120 then continue end -- keep the view out of the staging pad clear
		local yy = rng:NextNumber(-70, 50)
		local s = rng:NextNumber(10, 30)
		local cf = at(x, yy, z) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6.28), rng:NextNumber(-0.3, 0.3))
		deco(void, "Isle", Vector3.new(s, s * 0.45, s * 0.85), cf, "Rock", Enum.Material.Rock)
		wedge(void, "IsleKeel", Vector3.new(s * 0.8, s * 0.9, s * 0.7), cf * CFrame.new(0, -s * 0.66, 0) * CFrame.Angles(math.pi, 0, 0), "Rock", Enum.Material.Rock)
		if i % 3 == 0 then
			deco(void, "IsleRuin", Vector3.new(2.5, s * 0.6, 2.5), cf * CFrame.new(s * 0.2, s * 0.5, 0), "Floor", Enum.Material.Slate)
		end
		if i % 4 == 0 then
			local shard = deco(void, "IsleShard", Vector3.new(1.4, s * 0.4, 1.4), cf * CFrame.new(-s * 0.2, s * 0.4, s * 0.1) * CFrame.Angles(0.3, 0, 0.2), "Glow", Enum.Material.Neon)
			light(shard, 18, 0.7, "Glow")
		end
	end
	for i = 1, 9 do
		local a = (i / 9) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local r = rng:NextNumber(R + 340, R + 460)
		local x, z = math.sin(a) * r, math.cos(a) * r
		local h = rng:NextNumber(110, 210)
		local w = rng:NextNumber(18, 30)
		local base = at(x, -120 + h / 2, z)
		deco(void, "Spire", Vector3.new(w, h, w), base * CFrame.Angles(0, a, rng:NextNumber(-0.06, 0.06)), "Rock", Enum.Material.Slate)
		deco(void, "SpireTop", Vector3.new(w * 0.6, h * 0.25, w * 0.6), base * CFrame.new(0, h * 0.62, 0) * CFrame.Angles(0, a + 0.4, 0), "Floor", Enum.Material.Slate)
		wedge(void, "SpireTip", Vector3.new(w * 0.6, h * 0.2, w * 0.6), base * CFrame.new(0, h * 0.84, 0), "Floor", Enum.Material.Slate)
		local beacon = deco(void, "SpireBeacon", Vector3.new(3, 3, 3), base * CFrame.new(0, h * 0.5 + 2, -w * 0.31), "Glow", Enum.Material.Neon, Enum.PartType.Ball)
		beacon.CastShadow = false
	end
	local sea = deco(void, "FogSea", Vector3.new(2048, 2, 2048), at(0, -260, 0), "Fog", Enum.Material.SmoothPlastic)
	sea.Transparency = 0.15
	sea.CastShadow = false
	local sea2 = deco(void, "FogSeaHigh", Vector3.new(2048, 1, 2048), at(0, -190, 0), "Fog", Enum.Material.ForceField)
	sea2.Transparency = 0.4
	sea2.CastShadow = false

	-- 7. Drifting motes over the battle floor and embers rising off the rim.
	local motes = deco(folder, "Motes", Vector3.new(R * 1.6, 1, R * 1.6), at(0, 3, 0), nil, Enum.Material.SmoothPlastic)
	motes.Transparency = 1
	emitter(motes, {
		Rate = 22, Lifetime = NumberRange.new(6, 10), Speed = NumberRange.new(0.6, 2.2), SpreadAngle = Vector2.new(25, 25),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.2, 0.45), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) }),
		EmissionDirection = Enum.NormalId.Top, Drag = 0.4,
	})
	local rimEmbers = deco(folder, "RimEmbers", Vector3.new(R * 2.1, 1, R * 2.1), at(0, -8, 0), nil, Enum.Material.SmoothPlastic)
	rimEmbers.Transparency = 1
	emitter(rimEmbers, {
		Rate = 14, Lifetime = NumberRange.new(5, 8), Speed = NumberRange.new(3, 6), SpreadAngle = Vector2.new(10, 10),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) }),
		EmissionDirection = Enum.NormalId.Top,
	})
end

-- Gives the builder's pillar flame orbs real fire and embers (they keep their Glow role and light).
function Decor.DressFlames(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name == "PillarFlame" and not d:FindFirstChildOfClass("Fire") then
			d.Transparency = 0.35
			fire(d, 7, 12)
			emitter(d, {
				Rate = 6, Lifetime = NumberRange.new(1.5, 2.5), Speed = NumberRange.new(3, 6), SpreadAngle = Vector2.new(18, 18),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 0) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
				EmissionDirection = Enum.NormalId.Top,
			})
		end
	end
end

-- Per-boss layer -------------------------------------------------------------------------------------------------
local function hollowKing(f: Folder, origin: Vector3, home: Vector3, rng: Random, accent: Color3)
	local at = function(x: number, y: number, z: number): CFrame return CFrame.new(origin + Vector3.new(x, y, z)) end
	-- The broken throne behind the dais.
	local tz = home.Z - 20
	local throne = at(home.X, 2, tz)
	deco(f, "ThroneSeat", Vector3.new(12, 4, 9), throne * CFrame.new(0, 2, 0), "FloorDark", Enum.Material.Marble)
	deco(f, "ThroneBack", Vector3.new(12, 26, 3), throne * CFrame.new(0, 13, -4.5) * CFrame.Angles(0.08, 0, 0.06), "FloorDark", Enum.Material.Marble)
	for _, side in { -1, 1 } do
		deco(f, "ThroneArm", Vector3.new(2.4, 6, 9), throne * CFrame.new(side * 6.6, 3, 0), "Trim", Enum.Material.Marble)
		wedge(f, "ThroneSpike", Vector3.new(2, 10, 2.4), throne * CFrame.new(side * 4.8, 30, -4.6), "Trim", Enum.Material.Metal)
	end
	wedge(f, "ThroneCrownSpike", Vector3.new(2.4, 13, 2.6), throne * CFrame.new(0, 32, -4.6), "Trim", Enum.Material.Metal)
	local gem = deco(f, "ThroneGem", Vector3.new(2.4, 2.4, 2.4), throne * CFrame.new(0, 22, -2.9), "Glow", Enum.Material.Neon, Enum.PartType.Ball)
	light(gem, 22, 1.4, "Glow")
	deco(f, "ThroneShard", Vector3.new(5, 7, 2.6), throne * CFrame.new(7, 1, -6) * CFrame.Angles(0.5, 0.4, 0.9), "FloorDark", Enum.Material.Marble)
	-- Grave-swords planted around the outer floor, and crimson pennants on the dais.
	for i = 1, 16 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(104, RaidConfig.ArenaRadius - 8)
		local x, z = math.sin(a) * r, math.cos(a) * r
		if z > RaidConfig.ArenaRadius - RaidConfig.StagingDepth - 10 and math.abs(x) < 44 then continue end
		local cf = at(x, 3, z) * CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(0, 6.28), rng:NextNumber(-0.25, 0.25))
		deco(f, "GraveBlade", Vector3.new(0.35, 7, 1.2), cf, nil, Enum.Material.Metal).Color = Color3.fromRGB(150, 146, 152)
		deco(f, "GraveGuard", Vector3.new(0.5, 0.5, 3.2), cf * CFrame.new(0, 3.6, 0), "Trim", Enum.Material.Metal)
		deco(f, "GraveHilt", Vector3.new(0.45, 1.6, 0.45), cf * CFrame.new(0, 4.6, 0), "FloorDark", Enum.Material.Wood)
		if i % 4 == 0 then
			local skull = deco(f, "Skull", Vector3.new(1.3, 1.3, 1.3), at(x + 1.2, FLOOR_TOP + 0.5, z + 0.6), nil, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
			skull.Color = Color3.fromRGB(214, 206, 186)
		end
	end
	for i = 0, 3 do
		local a = (i + 0.5) / 4 * math.pi * 2
		local x, z = home.X + math.sin(a) * 25, home.Z + math.cos(a) * 25
		deco(f, "PennantPole", Vector3.new(0.4, 14, 0.4), at(x, 7, z), "Trim", Enum.Material.Metal)
		local flag = deco(f, "Pennant", Vector3.new(0.15, 5, 3.4), at(x, 11.5, z) * CFrame.new(0, 0, 1.8), nil, Enum.Material.Fabric)
		flag.Color = accent:Lerp(BLACK, 0.3)
	end
end

local function thousandEyed(f: Folder, origin: Vector3, home: Vector3, rng: Random, _accent: Color3)
	local at = function(x: number, y: number, z: number): CFrame return CFrame.new(origin + Vector3.new(x, y, z)) end
	local R = RaidConfig.ArenaRadius
	-- Floating eyes watching the floor.
	for i = 1, 14 do
		local a = (i / 14) * math.pi * 2 + rng:NextNumber(-0.15, 0.15)
		local r = rng:NextNumber(R * 0.55, R + 30)
		local pos = origin + Vector3.new(math.sin(a) * r, rng:NextNumber(26, 58), math.cos(a) * r)
		local s = rng:NextNumber(3, 7)
		local look = CFrame.lookAt(pos, origin + Vector3.new(home.X, 4, home.Z * 0.3))
		local ball = deco(f, "Eye", Vector3.new(s, s, s), look, nil, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		ball.Color = Color3.fromRGB(236, 228, 240)
		local iris = deco(f, "Iris", Vector3.new(s * 0.62, s * 0.62, s * 0.62), look * CFrame.new(0, 0, -s * 0.24), "Glow", Enum.Material.Neon, Enum.PartType.Ball)
		iris.CastShadow = false
		deco(f, "Pupil", Vector3.new(s * 0.3, s * 0.3, s * 0.3), look * CFrame.new(0, 0, -s * 0.44), nil, Enum.Material.SmoothPlastic, Enum.PartType.Ball).Color = BLACK
		if i % 3 == 0 then light(iris, 24, 1, "Glow") end
	end
	-- Void rifts standing outside the rim, and violet crystals along it.
	for i = 0, 5 do
		local a = (i + 0.5) / 6 * math.pi * 2
		local x, z = math.sin(a) * (R + 30), math.cos(a) * (R + 30)
		if z > R then continue end
		local cf = CFrame.lookAt(origin + Vector3.new(x, 20, z), origin + Vector3.new(0, 20, 0))
		local outer = deco(f, "VoidRift", Vector3.new(0.5, 16, 16), cf * CFrame.Angles(0, math.rad(90), 0), "Glow", Enum.Material.Neon, Enum.PartType.Cylinder)
		outer.Transparency = 0.35
		deco(f, "VoidRiftCore", Vector3.new(0.7, 10, 10), cf * CFrame.Angles(0, math.rad(90), 0), nil, Enum.Material.Neon, Enum.PartType.Cylinder).Color = Color3.fromRGB(10, 4, 20)
	end
	for _ = 1, 18 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = R - rng:NextNumber(4, 12)
		local x, z = math.sin(a) * r, math.cos(a) * r
		if z > R - RaidConfig.StagingDepth - 10 and math.abs(x) < 44 then continue end
		local h = rng:NextNumber(4, 10)
		local c = deco(f, "VoidCrystal", Vector3.new(h * 0.35, h, h * 0.35), at(x, h / 2 - 0.5, z) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6), rng:NextNumber(-0.4, 0.4)), "Glow", Enum.Material.Glass)
		c.Transparency = 0.25
	end
end

local function broodmother(f: Folder, origin: Vector3, home: Vector3, rng: Random, _accent: Color3)
	local at = function(x: number, y: number, z: number): CFrame return CFrame.new(origin + Vector3.new(x, y, z)) end
	local R = RaidConfig.ArenaRadius
	local silk = Color3.fromRGB(222, 226, 210)
	-- Web strands strung between points on the rim, high over the floor.
	for i = 0, 11 do
		local a0 = (i + 0.5) / 12 * math.pi * 2
		local a1 = a0 + rng:NextNumber(0.8, 1.6)
		local p0 = origin + Vector3.new(math.sin(a0) * (R + 2), rng:NextNumber(18, 26), math.cos(a0) * (R + 2))
		local p1 = origin + Vector3.new(math.sin(a1) * (R + 2), rng:NextNumber(18, 26), math.cos(a1) * (R + 2))
		local mid = (p0 + p1) / 2 - Vector3.new(0, 4, 0)
		for _, seg in { { p0, mid }, { mid, p1 } } do
			local len = (seg[2] - seg[1]).Magnitude
			local strand = deco(f, "WebStrand", Vector3.new(0.18, 0.18, len), CFrame.lookAt((seg[1] + seg[2]) / 2, seg[2]), nil, Enum.Material.Neon)
			strand.Color = silk
			strand.Transparency = 0.35
		end
	end
	-- Ground webs: radial strands and rings in the outer floor.
	for k = 0, 2 do
		local a = k / 3 * math.pi * 2 + 0.6
		local cx, cz = math.sin(a) * 120, math.cos(a) * 120
		if cz > R - RaidConfig.StagingDepth - 16 then cx, cz = -cx, -cz end
		for s = 0, 7 do
			local sa = s / 8 * math.pi * 2
			local strand = deco(f, "GroundWeb", Vector3.new(0.15, 0.06, 18), at(cx + math.sin(sa) * 9, FLOOR_TOP + 0.06, cz + math.cos(sa) * 9) * CFrame.Angles(0, sa, 0), nil, Enum.Material.Neon)
			strand.Color = silk
			strand.Transparency = 0.45
		end
		for ring = 1, 3 do
			local rr = ring * 3
			for s = 0, 7 do
				local sa = (s + 0.5) / 8 * math.pi * 2
				local strand = deco(f, "GroundWebRing", Vector3.new(0.12, 0.06, 2 * math.pi * rr / 8), at(cx + math.sin(sa) * rr, FLOOR_TOP + 0.07, cz + math.cos(sa) * rr) * CFrame.Angles(0, sa + math.pi / 2, 0), nil, Enum.Material.Neon)
				strand.Color = silk
				strand.Transparency = 0.5
			end
		end
	end
	-- Egg-sac clusters and bone piles around the edge of the floor.
	for i = 1, 12 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = R - rng:NextNumber(6, 16)
		local x, z = math.sin(a) * r, math.cos(a) * r
		if z > R - RaidConfig.StagingDepth - 10 and math.abs(x) < 44 then continue end
		local lastEgg: Part? = nil
		for _ = 1, 3 do
			local s = rng:NextNumber(1.6, 3.2)
			local egg = deco(f, "EggSac", Vector3.new(s, s, s), at(x + rng:NextNumber(-2, 2), s * 0.45, z + rng:NextNumber(-2, 2)), "Glow", Enum.Material.Glass, Enum.PartType.Ball)
			egg.Transparency = 0.3
			lastEgg = egg
		end
		if i % 3 == 0 and lastEgg then light(lastEgg, 14, 0.8, "Glow") end
		for _ = 1, 4 do
			local bone = deco(f, "Bone", Vector3.new(0.4, rng:NextNumber(2, 4), 0.4), at(x + rng:NextNumber(-4, 4), FLOOR_TOP + 0.25, z + rng:NextNumber(-4, 4)) * CFrame.Angles(math.rad(90), rng:NextNumber(0, 6.28), 0), nil, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
			bone.Color = Color3.fromRGB(226, 218, 196)
		end
	end
	-- Cocoons hanging behind the dais.
	for i = 0, 4 do
		local x = home.X + (i - 2) * 9
		local z = home.Z - 30 - (i % 2) * 4
		deco(f, "CocoonThread", Vector3.new(0.15, 14, 0.15), at(x, 25, z), nil, Enum.Material.Neon).Color = silk
		deco(f, "Cocoon", Vector3.new(3, 7, 3), at(x, 15, z), nil, Enum.Material.Fabric, Enum.PartType.Ball).Color = Color3.fromRGB(196, 200, 176)
	end
end

local function shardbound(f: Folder, origin: Vector3, home: Vector3, rng: Random, _accent: Color3)
	local at = function(x: number, y: number, z: number): CFrame return CFrame.new(origin + Vector3.new(x, y, z)) end
	local R = RaidConfig.ArenaRadius
	-- Crystal clusters along the rim and big ones behind the dais.
	local function cluster(x: number, z: number, scale: number)
		for _ = 1, 4 do
			local h = rng:NextNumber(5, 12) * scale
			local c = deco(f, "Crystal", Vector3.new(h * 0.3, h, h * 0.3), at(x + rng:NextNumber(-2, 2) * scale, h / 2 - 1, z + rng:NextNumber(-2, 2) * scale)
				* CFrame.Angles(rng:NextNumber(-0.45, 0.45), rng:NextNumber(0, 6.28), rng:NextNumber(-0.45, 0.45)), "Glow", Enum.Material.Glass)
			c.Transparency = 0.2
		end
	end
	for i = 0, 13 do
		local a = (i + 0.5) / 14 * math.pi * 2
		local r = R - 8
		local x, z = math.sin(a) * r, math.cos(a) * r
		if z > R - RaidConfig.StagingDepth - 10 and math.abs(x) < 44 then continue end
		cluster(x, z, 1)
	end
	cluster(home.X - 18, home.Z - 22, 2.2)
	cluster(home.X + 18, home.Z - 22, 2.2)
	local heart = deco(f, "ShardHeart", Vector3.new(5, 5, 5), at(home.X, 30, home.Z - 24) * CFrame.Angles(0.6, 0.6, 0), "Glow", Enum.Material.Neon)
	light(heart, 40, 2, "Glow")
	-- Gold veins across the floor.
	for _ = 1, 20 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(96, R - 12)
		local x, z = math.sin(a) * r, math.cos(a) * r
		if z > R - RaidConfig.StagingDepth - 10 and math.abs(x) < 44 then continue end
		deco(f, "GoldVein", Vector3.new(0.35, 0.07, rng:NextNumber(6, 14)), at(x, FLOOR_TOP + 0.05, z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0), "Trim", Enum.Material.Neon).Transparency = 0.2
	end
	-- Floating shards over the floor.
	for i = 1, 12 do
		local a = i / 12 * math.pi * 2
		local r = rng:NextNumber(60, R)
		local s = rng:NextNumber(2, 4)
		local shard = deco(f, "FloatShard", Vector3.new(s * 0.5, s * 1.6, s * 0.5), at(math.sin(a) * r, rng:NextNumber(22, 44), math.cos(a) * r) * CFrame.Angles(rng:NextNumber(0, 1), rng:NextNumber(0, 6), 0), "Glow", Enum.Material.Neon)
		shard.Transparency = 0.15
		shard.CastShadow = false
	end
end

local LAYERS: { [string]: (Folder, Vector3, Vector3, Random, Color3) -> () } = {
	HOLLOW_KING = hollowKing,
	THOUSAND_EYED = thousandEyed,
	BROODMOTHER = broodmother,
	SHARDBOUND = shardbound,
}

-- Replaces the arena's per-boss layer with `boss`'s.
function Decor.BuildBossLayer(model: Model, origin: Vector3, bossHome: Vector3, boss: RaidConfig.Boss)
	local old = model:FindFirstChild("BossDecor")
	if old then old:Destroy() end
	local layer = LAYERS[boss.Id]
	if not layer then return end
	local f = Instance.new("Folder")
	f.Name = "BossDecor"
	f:SetAttribute("BossId", boss.Id)
	local seed = 0
	for i = 1, #boss.Id do seed += string.byte(boss.Id, i) * i end
	layer(f, origin, bossHome, Random.new(seed), boss.Accent)
	f.Parent = model
end

-- Paints every RaidTheme-tagged part, light, fire and emitter in the model with the boss palette.
function Decor.Paint(model: Instance, boss: RaidConfig.Boss)
	for _, d in model:GetDescendants() do
		local role = d:GetAttribute("RaidTheme")
		if type(role) ~= "string" then continue end
		local color = Decor.RoleColor(role, boss)
		if not color then continue end
		if d:IsA("BasePart") then
			d.Color = color
		elseif d:IsA("PointLight") then
			d.Color = color
		elseif d:IsA("Fire") then
			d.Color = color
			d.SecondaryColor = color:Lerp(WHITE, 0.5)
		elseif d:IsA("ParticleEmitter") then
			d.Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color)
		end
	end
end

return Decor
