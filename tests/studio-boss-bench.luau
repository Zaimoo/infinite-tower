--!strict
-- tests/studio-boss-bench.luau (server half). ECONOMY_ESTIMATES_PLAN.md §4.10: measures real boss fights so the fight
-- model (tools/econ-model/combat.py) can be calibrated, and probes the sanctuary and leash exploits (§4.3).
--
-- Run in a disposable Studio playtest with one player who has a deployed squad (use a 5-hero on-curve test profile
-- for calibration runs). Studio MCP's execute_luau has its own _G, so load this file as a ModuleScript in
-- ServerScriptService and require it from a Script you parent there, which shares the game's _G; pass options in and
-- read results out through workspace attributes (JSON). Drive the player from the Client datamodel with
-- tests/studio-boss-bench-client.luau (policies "none", "recall", "perfect" and "kite" read the workspace attribute
-- BossBenchPolicy, which this script sets). opts: Floor (a boss floor), Fights, R, TTK, BasicHits, Timeout,
-- Policy, Probe ("none" | "sanctuary" | "leash": at 60% boss HP, move the Master and squad into the Arrival
-- sanctuary, or 125 studs out past the leash, for 12 s and compare HP before and after).
--
-- The boss is normalised to the squad the tester actually has, so any test profile gives an on-curve fight:
--   boss MaxHP = squad DPS x TTK / R      boss ATK = squad geometric-mean HP / BasicHits / R
-- TTK and BasicHits come from the model (ECONOMY_ESTIMATES.md §2.1 / §2.3). The boss uses the floor's own kit and
-- the live leash (105 studs). Each fight's numbers come from BossFightTracker, the same ledger as the telemetry.
return function(opts: any): any
	assert(game:GetService("RunService"):IsStudio(), "Studio validation only")
	local combat = assert(_G.CombatSimulation, "Combat must be initialized")
	local tracker = assert(combat.DebugBossFights, "BossFightTracker debug export missing (sync src/ first)")
	local tower = require(game.ServerScriptService.Core.TowerFloorService)
	local player = assert(game.Players:GetPlayers()[1], "One test player required")
	local floorId: number = opts.Floor or 10
	local fights: number = opts.Fights or 5
	local r: number = opts.R or 1.0
	local ttk: number = opts.TTK or 45
	local basicHits: number = opts.BasicHits or 6
	local timeout: number = opts.Timeout or 240
	local probe: string = opts.Probe or "none"
	local policy: string = opts.Policy or "none"
	local results: any = { Floor = floorId, R = r, TTK = ttk, BasicHits = basicHits, Policy = policy, Probe = probe, Fights = {}, Notes = {} }

	local function heroes()
		local list = {}
		local all = combat.DebugEntities()
		for _, h in all do
			if h.Owner == player then table.insert(list, h) end
		end
		return list
	end
	local function root(): BasePart?
		local c = player.Character
		return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
	end
	local function waitFor(cond: () -> boolean, seconds: number): boolean
		local t0 = os.clock()
		while os.clock() - t0 < seconds do
			if cond() then return true end
			task.wait(0.2)
		end
		return cond()
	end
	local function onFloor(): boolean
		local s = tower.GetState(player)
		return s ~= nil and s.FloorId == floorId and not tower.IsTransitioning(player) and #heroes() > 0
	end
	local function ready()
		if not onFloor() then
			workspace:SetAttribute("UnlockAllFloors", true)
			tower.VisitFloor(player, floorId)
			assert(waitFor(onFloor, 30), "Could not reach floor " .. floorId)
			task.wait(2)
		end
		for _, h in heroes() do -- bench only: every fight starts from a full, standing squad
			if h.State == "COMA" then h.State = "FOLLOW_MASTER" end
			h.RespawnAt = nil
			h.CurrentHP = h.MaxHP
		end
	end

	-- Park every mob on the floor (bosses only spawn once their arena opens) and fight the biome's boss kit on an
	-- Elite's spot, which is known to be on walkable ground.
	ready()
	local _, mobs = combat.DebugEntities()
	local parked = {}
	local home: Vector3? = nil
	local eliteId: string? = nil
	for _, m in mobs do
		if m.TowerEnemy and m.FloorId == floorId and m.IsAlive then
			if m.Role == "ELITE" and not home then home, eliteId = m.HomePosition, m.EnemyId end
			table.insert(parked, { Mob = m, Position = m.Position })
			m.Dormant = true
			m.Position = m.HomePosition + Vector3.new(0, -400, 0)
		end
	end
	assert(home, "No Elite on floor " .. floorId .. " to borrow an arena spot from")
	local kits = require(game.ReplicatedStorage.Shared.Config.FirstBiomeCombat)
	local biome = kits.Entries[eliteId].BiomeId
	local enemyId: string? = nil
	for id, entry in kits.Entries do
		if entry.Role == "BOSS" and entry.BiomeId == biome and string.sub(id, 1, 5) ~= "raid_" then enemyId = id end
	end
	assert(enemyId, "No boss entry for biome " .. tostring(biome))
	local room = assert(tower.GetRoom(floorId))
	local arrival: Vector3 = room.Arrival.Position
	local towardArrival = (Vector3.new(arrival.X, home.Y, arrival.Z) - home)
	towardArrival = if towardArrival.Magnitude > 1 then towardArrival.Unit else Vector3.new(0, 0, 1)

	local captured: any = nil
	local originalOnEnd = tracker.Deps.OnEnd
	tracker.Deps.OnEnd = function(p: Player, s: any)
		if p == player then captured = table.clone(s) end
		originalOnEnd(p, s)
	end
	workspace:SetAttribute("BossBenchPolicy", policy)

	local ok, failure = pcall(function()
		for i = 1, fights do
			ready()
			local hs = heroes()
			local dps = combat.SquadDPS(player)
			local logHp = 0
			for _, h in hs do logHp += math.log(math.max(1, h.MaxHP)) end
			local geoHp = math.exp(logHp / #hs)
			local hp = math.max(1, math.round(dps * ttk / r))
			local atk = math.max(1, math.round(geoHp / basicHits / r))
			local r0 = root()
			if r0 then r0.CFrame = CFrame.new(home + towardArrival * 25 + Vector3.new(0, 4, 0)) end
			task.wait(1.5)
			captured = nil
			local now = workspace:GetServerTimeNow()
			local boss = combat.SpawnRaidMob(room, enemyId, home, {
				Role = "BOSS", MaxHP = hp, CurrentHP = hp, ATK = atk, LeashRadius = 105, BornAt = now,
				Summoned = true, NoKillCredit = true, Phase = 1,
			})
			local fight: any = { Index = i, BossHP = hp, BossATK = atk, SquadDPS = dps, GeoHeroHP = geoHp, Heroes = #hs }
			local t0 = os.clock()
			local probed = false
			while os.clock() - t0 < timeout do
				task.wait(0.25)
				workspace:SetAttribute("BossBenchBossPos", boss.Position)
				if not boss.IsAlive or combat.StandingHeroes(player) == 0 then break end
				if not probed and probe ~= "none" and boss.CurrentHP <= boss.MaxHP * 0.6 then
					probed = true
					local before = { BossHP = boss.CurrentHP, HeroHP = 0, HeroMax = 0 }
					for _, h in heroes() do before.HeroHP += h.CurrentHP; before.HeroMax += h.MaxHP end
					local spot: Vector3
					if probe == "sanctuary" then
						spot = arrival -- Recall has no range check: the squad lands wherever the Master stands
					else
						spot = home + towardArrival * 125 -- past the 105-stud leash
					end
					local r1 = root()
					if r1 then r1.CFrame = CFrame.new(spot + Vector3.new(0, 4, 0)) end
					for k, h in heroes() do
						if h.State ~= "COMA" then
							h.Position = spot + Vector3.new((k - 3) * 3, 0, 0)
							h.PacifiedUntil = os.clock() + 2
							h.TargetNetId = nil
						end
					end
					task.wait(12)
					local after = { BossHP = boss.CurrentHP, BossState = boss.State, HeroHP = 0, HeroMax = 0 }
					for _, h in heroes() do after.HeroHP += h.CurrentHP; after.HeroMax += h.MaxHP end
					fight.Probe = {
						Kind = probe,
						BossHPBefore = before.BossHP, BossHPAfter = after.BossHP, BossStateAfter = after.BossState,
						SquadHPBefore = before.HeroHP / math.max(1, before.HeroMax), SquadHPAfter = after.HeroHP / math.max(1, after.HeroMax),
						-- Exploit if the squad recovered while the boss kept its damage.
						Exploit = after.HeroHP > before.HeroHP and after.BossHP <= before.BossHP,
					}
					local r2 = root()
					if r2 then r2.CFrame = CFrame.new(home + towardArrival * 25 + Vector3.new(0, 4, 0)) end
				end
			end
			fight.Seconds = os.clock() - t0
			fight.BossAlive = boss.IsAlive
			fight.BossHPLeft = boss.CurrentHP / boss.MaxHP
			fight.Standing = combat.StandingHeroes(player)
			if boss.IsAlive then -- timeout or wipe: despawn the bench boss
				combat.DebugEncounters:Cancel(boss, "DESPAWNED")
				boss.IsAlive = false
				local _, all = combat.DebugEntities()
				all[boss.NetId] = nil
				combat.DebugBootstrap()
				local s = tower.GetState(player)
				tracker:Sweep(workspace:GetServerTimeNow(), function() return if s then s.FloorId else nil end)
			end
			waitFor(function() return captured ~= nil end, 3)
			fight.Summary = captured
			-- The tracker's verdict wins: a wipe recalls and heals the squad at once, so Standing is not reliable.
			fight.Result = if captured then captured.Result
				elseif not boss.IsAlive and fight.BossHPLeft <= 0 then "clear" else "timeout"
			table.insert(results.Fights, fight)
			task.wait(3)
		end
	end)
	tracker.Deps.OnEnd = originalOnEnd
	workspace:SetAttribute("BossBenchPolicy", "none")
	for _, p in parked do
		p.Mob.Dormant = nil
		p.Mob.Position = p.Position
	end
	if not ok then results.Error = tostring(failure) end

	local clears, secs, downs = 0, 0, 0
	for _, f in results.Fights do
		if f.Result == "clear" then clears += 1; secs += f.Seconds end
		downs += f.Summary and f.Summary.Downs or 0
	end
	results.ClearRate = clears / math.max(1, #results.Fights)
	results.MeanClearSeconds = if clears > 0 then secs / clears else nil
	results.MeanDowns = downs / math.max(1, #results.Fights)
	return results
end
