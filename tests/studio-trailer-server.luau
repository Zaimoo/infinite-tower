--!nocheck
-- tests/studio-trailer-server.luau: server half of the trailer shot director (Studio playtests only).
--
-- Studio MCP's execute_luau has its own _G, so this source goes into a Script in ServerScriptService (it then shares
-- the game's _G and require cache). It creates ServerStorage.TrailerServerBridge (BindableFunction); call it from the
-- Server datamodel with Invoke(command, args) to set up each shot.
--
-- The first call snapshots the player's Studio profile and patches ProfilePersistence.Save to write that snapshot
-- back, so nothing granted for the trailer ever persists to the Studio save.
assert(game:GetService("RunService"):IsStudio(), "Studio only")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Persistence = require(ServerScriptService.Core.ProfilePersistence)
local Tower = require(ServerScriptService.Core.TowerFloorService)
local FortressTreeConfig = require(ReplicatedStorage.Shared.Config.FortressTreeConfig)
local ArtifactCatalog = require(ReplicatedStorage.Shared.Config.ArtifactCatalog)

local function deepCopy(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in v do t[deepCopy(k)] = deepCopy(x) end
	return t
end

local snapshots = {}
local originalSave = Persistence.Save
Persistence.Save = function(userId, profile, release)
	local snap = snapshots[userId]
	return originalSave(userId, if snap then deepCopy(snap) else profile, release)
end

local function player(): Player
	return assert(Players:GetPlayers()[1], "no player")
end
local function dm() return assert(_G.DataManager, "DataManager") end
local function combat() return assert(_G.CombatSimulation, "CombatSimulation") end
local function profile()
	local p = dm().GetProfile(player())
	if p and not snapshots[player().UserId] then snapshots[player().UserId] = deepCopy(p) end
	return assert(p, "profile")
end

-- Best weapon template of each type, by inherent rarity tier.
local function bestWeapon(weaponType: string, maxTier: number?): string?
	local best, bestTier = nil, -1
	for id, seed in ArtifactCatalog.Seeds do
		local tier = seed.RarityTier or 1
		if seed.Type == weaponType and tier > bestTier and tier <= (maxTier or 99) then best, bestTier = id, tier end
	end
	return best
end

local WEAPON_FOR = { Vanguard = "SWORD_SHIELD", Striker = "DAGGERS", Marksman = "BOW", Berserker = "AXE", Scholar = "STAFF", Healer = "TOME" }

local commands = {}

function commands.snapshot()
	profile()
	return "snapshot held"
end

-- Unlocks every Fortress Tree node, gives currencies and a five-hero level 50, 7★ squad holding 7★ top weapons.
function commands.squad(args)
	local p = profile()
	local roster = (args and args.Heroes) or { "hero_halcyon", "hero_han", "hero_astrea", "hero_seraphine", "hero_liora" }
	p.FortressTree = p.FortressTree or { Nodes = {}, RollLuckRank = 0 }
	p.FortressTree.Nodes = p.FortressTree.Nodes or {}
	for _, node in FortressTreeConfig.Nodes do
		if node.Kind ~= "REPEATABLE" then p.FortressTree.Nodes[node.Id] = true end
	end
	p.FortressTree.RollLuckRank = math.max(p.FortressTree.RollLuckRank or 0, 25)
	p.Currencies.Gold = math.max(p.Currencies.Gold, 50_000_000)
	p.Currencies.Gems = math.max(p.Currencies.Gems, 200_000)
	p.HighestClearedFloor = 50
	p.MaxFloorReached = 50
	p.HighestClearedBiomeBoss = 10
	if p.Unlocks then for k in p.Unlocks do p.Unlocks[k] = true end end
	pcall(function() require(ServerScriptService.Core.OnboardingService).UnlockAll(player()) end)
	for _, h in p.Heroes do
		if type(h.Assignment) == "string" and string.find(h.Assignment, "^SQUAD_SLOT_") then h.Assignment = "BENCHED" end
	end
	local made = {}
	for slot, heroId in roster do
		local uuid, hero = dm().CreateHeroFromSeed(heroId, 1.15)
		hero.Level, hero.Stars, hero.Assignment, hero.Locked = 50, 7, "SQUAD_SLOT_" .. slot, true
		hero.CurrentStamina = hero.MaxStamina
		p.Heroes[uuid] = hero
		local weaponId = bestWeapon(WEAPON_FOR[hero.Archetype], args and args.MaxWeaponTier)
		if weaponId then
			local aUuid, art = dm().CreateArtifact(weaponId, 7)
			art.EquippedHeroUUID, art.Locked = uuid, true
			p.Artifacts[aUuid] = art
			hero.EquippedArtifactUUID = aUuid
		end
		table.insert(made, hero.DisplayName .. " / " .. tostring(weaponId))
	end
	dm().SyncProfile(player())
	pcall(function() dm().UpdateSquadPower(player()) end)
	return made
end

function commands.gems(args)
	local p = profile()
	p.Currencies.Gems += (args and args.Amount) or 20000
	p.Currencies.Gold += (args and args.Gold) or 0
	dm().SyncProfile(player())
	return p.Currencies.Gems
end

-- Forces the next summon batch to land a given hero on its last pull (default Mythical Astrea).
function commands.rigSummon(args)
	local heroId = (args and args.HeroId) or "hero_astrea"
	local d = dm()
	local original = d.__TrailerRollSummons or d.RollSummons
	d.__TrailerRollSummons = original
	d.RollSummons = function(pl, bannerId, count)
		local list, bestTier, luck, banner, key, limited = original(pl, bannerId, count)
		d.RollSummons = original -- one rigged batch only
		local p = d.GetProfile(pl)
		local last = list[#list]
		if last and p then
			p.Heroes[last.UUID] = nil
			local uuid, hero = d.CreateHeroFromSeed(heroId)
			p.Heroes[uuid] = hero
			list[#list] = hero
			bestTier = math.max(bestTier, hero.Rarity or 7)
		end
		return list, bestTier, luck, banner, key, limited
	end
	return "next summon rigged to " .. heroId
end

-- Visits a tower floor (0 = hub). opts.Spawn is passed through to VisitFloor.
function commands.floor(args)
	workspace:SetAttribute("UnlockAllFloors", true)
	local id = args.Floor
	if id == 0 then
		local ok = pcall(function() Tower.VisitFloor(player(), 0) end)
		return ok
	end
	Tower.VisitFloor(player(), id, nil, nil, args.Spawn)
	local t0 = os.clock()
	while os.clock() - t0 < 30 do
		local s = Tower.GetState(player())
		if s and s.FloorId == id and not Tower.IsTransitioning(player()) then return "on floor " .. id end
		task.wait(0.25)
	end
	return "timeout"
end

function commands.state()
	local s = Tower.GetState(player())
	local heroes, mobs = combat().DebugEntities()
	local hs, ms = {}, {}
	for _, h in heroes do if h.Owner == player() then table.insert(hs, { h.TemplateId or h.HeroId, h.State, h.CurrentHP }) end end
	local n = 0
	for _, m in mobs do if m.IsAlive and m.FloorId == s.FloorId then n += 1 end end
	return { Floor = s.FloorId, Heroes = hs, MobsAlive = n }
end

-- Lists the live mobs on the player's floor, nearest first: id, enemy, role, position.
function commands.mobs(args)
	local s = Tower.GetState(player())
	local root = player().Character and player().Character:FindFirstChild("HumanoidRootPart")
	local _, mobs = combat().DebugEntities()
	local out = {}
	for netId, m in mobs do
		if m.IsAlive and m.FloorId == s.FloorId then
			local pos = m.Position or (m.CFrame and m.CFrame.Position)
			table.insert(out, { Net = netId, Enemy = m.EnemyId, Role = m.Role, Pos = pos and { math.round(pos.X), math.round(pos.Y), math.round(pos.Z) },
				D = (pos and root) and math.round((pos - root.Position).Magnitude) or nil })
		end
	end
	table.sort(out, function(a, b) return (a.D or 1e9) < (b.D or 1e9) end)
	local limit = (args and args.Limit) or 12
	while #out > limit do table.remove(out) end
	return out
end

-- Teleports the Master (and squad) to a world position.
function commands.tp(args)
	local char = player().Character
	local pos = Vector3.new(args.X, args.Y, args.Z)
	char:PivotTo(CFrame.new(pos) * (args.Yaw and CFrame.Angles(0, math.rad(args.Yaw), 0) or CFrame.identity))
	local heroes = combat().DebugEntities()
	local i = 0
	for _, h in heroes do
		if h.Owner == player() and h.Position then
			i += 1
			local offset = Vector3.new(math.cos(i * 1.25) * 6, 0, math.sin(i * 1.25) * 6)
			h.Position = pos + offset
			if h.Velocity then h.Velocity = Vector3.zero end
		end
	end
	return "ok"
end

-- Heals and revives the squad and refills the skill gauge.
function commands.heal()
	local heroes = combat().DebugEntities()
	for _, h in heroes do
		if h.Owner == player() then
			if h.State == "COMA" then h.State = "FOLLOW_MASTER" end
			h.RespawnAt = nil
			h.CurrentHP = h.MaxHP
			if h.SkillGauge then h.SkillGauge = 100 end
			if h.Gauge then h.Gauge = 100 end
		end
	end
	return "healed"
end

-- Makes the squad (near) invulnerable so long takes never wipe.
function commands.godmode(args)
	local on = not (args and args.Off)
	local heroes = combat().DebugEntities()
	for _, h in heroes do
		if h.Owner == player() then
			h.__TrailerMax = h.__TrailerMax or h.MaxHP
			h.MaxHP = if on then h.__TrailerMax * 50 else h.__TrailerMax
			h.CurrentHP = h.MaxHP
		end
	end
	return on
end

function commands.rivalDuel(args)
	local roster = (args and args.Roster) or {
		{ TemplateId = "hero_rook", Level = 50 }, { TemplateId = "hero_caspian", Level = 50 }, { TemplateId = "hero_nyx", Level = 50 },
		{ TemplateId = "hero_isabelle", Level = 50 }, { TemplateId = "hero_valeria", Level = 50 },
	}
	return combat().DebugRivalDuel(player(), roster)
end

function commands.spawnRelic(args)
	local relics = assert(_G.RelicService, "RelicService")
	local root = player().Character.HumanoidRootPart.Position
	local at = if args and args.X then Vector3.new(args.X, args.Y, args.Z) else root + Vector3.new(0, 2, 10)
	local relic = relics.SpawnRelic((args and args.Kind) or "CALAMITY_HEART", at, nil)
	if relic then relic.LockedUserId, relic.LockExpiresAt, relic.LockKind = nil, 0, nil end
	if relic and relic.Prompt then relic.Prompt.Enabled = true end
	return relic ~= nil
end

-- Runs a ModuleScript (returning function(args)) inside this Script's VM, so it sees the game's server _G.
function commands.run(args)
	local fn = require(args.Module)
	return fn(args.Args)
end

local bridge = ServerStorage:FindFirstChild("TrailerServerBridge") or Instance.new("BindableFunction")
bridge.Name = "TrailerServerBridge"
bridge.Parent = ServerStorage
bridge.OnInvoke = function(command: string, args: any)
	local fn = commands[command]
	if not fn then return { Ok = false, Error = "unknown command " .. tostring(command) } end
	local ok, result = pcall(fn, args)
	return { Ok = ok, Result = if ok then result else nil, Error = if ok then nil else tostring(result) }
end
_G.TrailerDirector = commands
print("[Trailer] server bridge ready")
