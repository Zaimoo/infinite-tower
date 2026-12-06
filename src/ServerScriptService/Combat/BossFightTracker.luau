--!strict
-- ServerScriptService/Combat/BossFightTracker.luau
-- Per-Master ledger of Biome Boss and floor Alpha fights, for the `tower_boss_fight` telemetry
-- (docs/balance/ECONOMY_ESTIMATES_PLAN.md §8). Bookkeeping only: TowerEncounterRuntime and CombatSimulation report
-- what happens, and nothing here changes combat.
--
-- A fight opens when a boss or Alpha starts a move on one of the Master's heroes, and ends with a clear (the mob
-- dies), a wipe (the squad is down), a reset (the mob gave up and healed, CombatResets), or an abandon (the Master
-- leaves the floor, leaves the game or goes quiet).
-- For every Special or Signature it records which heroes stood in the shape when the wind-up started, then sorts
-- the ones that were not hit at impact by what saved them: a Recall, an auto-evade, or moving away (the Master
-- pulling the squad out, or the hero walking off). Chase time (the mob has nobody in reach: kiting), leash and
-- no-target resets, and hero-seconds healed in a sanctuary mid-fight flag the exploits the plan lists (§4.3).
-- Attempts are counted per session; they are not saved. They also drive the mercy buff (MercyRules, plan Step 10).
local RS = game:GetService("ReplicatedStorage")
local Timeline = require(RS.Shared.Util.AttackTimeline)
local MercyRules = require(RS.Shared.Util.MercyRules)

local Tracker = {}
Tracker.__index = Tracker

-- A fight with no event for this long is abandoned (the squad walked off and the mob went home).
Tracker.IDLE_TIMEOUT = 90
-- Action records whose impact never came (cancelled outside Step) are dropped after this long.
Tracker.ACTION_TTL = 30

export type Summary = {
	FloorId: number,
	Role: string, -- "BOSS" | "ALPHA"
	Result: string, -- "clear" | "wipe" | "reset" | "abandon"
	Duration: number,
	Attempt: number,
	PowerRatio: number?, -- tower squad power / RecommendedPower when the fight opened
	Downs: number,
	SignatureCasts: number, -- Specials and Signatures aimed at this Master's heroes
	SignatureHits: number, -- hero hits taken from them
	DodgedByRecall: number,
	DodgedByEvade: number,
	DodgedByMove: number,
	Recalls: number,
	PerfectRecalls: number, -- Recalls that took a hero out of a Special or Signature within 0.5 s of impact
	Overdrives: number,
	ChaseSeconds: number,
	SanctuarySeconds: number, -- hero-seconds healed in a sanctuary while the fight was open
	Resets: number,
	Mercy: number, -- mercy level (0-3) the heroes had when the fight opened (MercyRules; 0 with BossMercy off)
	Leaps: number, -- gap-closer leaps the mob cast (AntiKiteRules; plan Step 9)
	Enraged: number, -- 1 if the mob's enrage started during the fight (BossEnrageSeconds), else 0
}

export type Deps = {
	PowerRatio: (player: Player, floorId: number) -> number?,
	OnEnd: (player: Player, summary: Summary) -> (),
	OnOpen: ((player: Player) -> ())?, -- a new fight opened (CombatTuning enrolls the player on their first)
	MercyEnabled: ((player: Player) -> boolean)?, -- CombatTuning BossMercy for this player
}

type Fight = {
	Player: Player,
	Mob: any,
	StartedAt: number,
	LastEventAt: number,
	Summary: Summary,
}

type ActionRecord = {
	Mob: any,
	Start: number,
	Threat: boolean,
	Threatened: { any },
	Hit: { [any]: boolean },
	Owners: { [Player]: boolean },
}

function Tracker.new(deps: Deps): any
	local self = setmetatable({}, Tracker)
	self.Deps = deps
	self.Fights = {} :: { [Player]: Fight }
	self.Actions = {} :: { [any]: ActionRecord }
	self.Attempts = {} :: { [Player]: { [number]: number } }
	return self
end

function Tracker.IsTracked(mob: any, isAlpha: boolean?): boolean
	return mob ~= nil and mob.TowerEnemy == true and not mob.RaidBoss and not mob.RaidAdd
		and (mob.Role == "BOSS" or isAlpha == true)
end

function Tracker:Open(player: Player, mob: any, role: string, now: number): Fight
	local fight = self.Fights[player]
	if fight and fight.Mob == mob then
		fight.LastEventAt = now
		return fight
	end
	if fight then
		self:Close(player, "abandon", now)
	end
	local floorId = mob.FloorId or 0
	local byFloor = self.Attempts[player]
	if not byFloor then
		byFloor = {}
		self.Attempts[player] = byFloor
	end
	local failed = byFloor[floorId] or 0 -- a clear forgets the floor, so every earlier attempt failed
	local mercyOk, mercyOn = pcall(self.Deps.MercyEnabled or function() return false end, player)
	byFloor[floorId] = failed + 1
	local ok, ratio = pcall(self.Deps.PowerRatio, player, floorId)
	local summary: Summary = {
		FloorId = floorId,
		Role = role,
		Result = "open",
		Duration = 0,
		Attempt = byFloor[floorId],
		PowerRatio = if ok then ratio else nil,
		Downs = 0,
		SignatureCasts = 0,
		SignatureHits = 0,
		DodgedByRecall = 0,
		DodgedByEvade = 0,
		DodgedByMove = 0,
		Recalls = 0,
		PerfectRecalls = 0,
		Overdrives = 0,
		ChaseSeconds = 0,
		SanctuarySeconds = 0,
		Resets = 0,
		Mercy = if mercyOk and mercyOn == true then MercyRules.Level(failed) else 0,
		Leaps = 0,
		Enraged = 0,
	}
	local created: Fight = { Player = player, Mob = mob, StartedAt = now, LastEventAt = now, Summary = summary }
	self.Fights[player] = created
	if self.Deps.OnOpen then
		pcall(self.Deps.OnOpen, player)
	end
	return created
end

-- Attempts on `floorId` this session that did not clear, not counting a fight still open there. Mercy reads this.
function Tracker:FailedAttempts(player: Player, floorId: number): number
	local byFloor = self.Attempts[player]
	local count = byFloor and byFloor[floorId] or 0
	local open = self.Fights[player]
	if open and open.Summary.FloorId == floorId then
		count -= 1
	end
	return math.max(0, count)
end

function Tracker:Close(player: Player, result: string, now: number)
	local fight = self.Fights[player]
	if not fight then
		return
	end
	self.Fights[player] = nil
	local summary = fight.Summary
	summary.Result = result
	summary.Duration = math.max(0, now - fight.StartedAt)
	if result == "clear" and self.Attempts[player] then
		self.Attempts[player][summary.FloorId] = nil
	end
	pcall(self.Deps.OnEnd, player, summary)
end

local function fightOn(self: any, hero: any, mob: any): Fight?
	local owner = hero and hero.Owner
	local fight = owner and self.Fights[owner]
	if fight and fight.Mob == mob then
		return fight
	end
	return nil
end

-- A boss or Alpha started a move. `heroes` are the possible victims (TowerEncounterRuntime:Targets()).
function Tracker:ActionStarted(mob: any, role: string, action: any, definition: any, heroes: { any }, now: number)
	local threat = definition.AnimationKey ~= "BasicAttack"
	local record: ActionRecord = { Mob = mob, Start = action.StartServerTime or now, Threat = threat, Threatened = {}, Hit = {}, Owners = {} }
	for _, hero in heroes do
		local owner = hero.Owner
		if not owner then
			continue
		end
		local isTarget = Timeline.Matches(hero, action.Target)
		local inShape = Timeline.Contains(action, mob, hero, definition)
		if not (isTarget or inShape) then
			continue
		end
		local fight = self:Open(owner, mob, role, now)
		if threat and not record.Owners[owner] then
			record.Owners[owner] = true
			fight.Summary.SignatureCasts += 1
		end
		if threat and inShape then
			table.insert(record.Threatened, hero)
		end
	end
	self.Actions[action] = record
end

function Tracker:Hit(mob: any, hero: any, action: any)
	local record = self.Actions[action]
	if record then
		record.Hit[hero] = true
	end
	local fight = fightOn(self, hero, mob)
	if fight and record and record.Threat then
		fight.Summary.SignatureHits += 1
	end
end

-- `result` is what AttackTimeline.Step returned: "IMPACT", "CANCEL" or "COMPLETE".
function Tracker:ActionResolved(mob: any, action: any, result: string, now: number)
	local record = self.Actions[action]
	if not record then
		return
	end
	if result == "IMPACT" then
		for _, hero in record.Threatened do
			if record.Hit[hero] or not Timeline.Alive(hero) then
				continue
			end
			local fight = fightOn(self, hero, mob)
			if not fight then
				continue
			end
			local s = fight.Summary
			if (hero.LastRecallAt or -math.huge) >= record.Start then
				s.DodgedByRecall += 1
			elseif (hero.LastEvadeAt or -math.huge) >= record.Start then
				s.DodgedByEvade += 1
			else
				s.DodgedByMove += 1
			end
			fight.LastEventAt = now
		end
	end
	if result == "IMPACT" or result == "CANCEL" then
		self.Actions[action] = nil
	end
end

function Tracker:Recall(player: Player, now: number)
	local fight = self.Fights[player]
	if fight then
		fight.Summary.Recalls += 1
		fight.LastEventAt = now
	end
end

function Tracker:PerfectRecall(player: Player, now: number)
	local fight = self.Fights[player]
	if fight then
		fight.Summary.PerfectRecalls += 1
		fight.LastEventAt = now
	end
end

function Tracker:Overdrive(player: Player, now: number)
	local fight = self.Fights[player]
	if fight then
		fight.Summary.Overdrives += 1
		fight.LastEventAt = now
	end
end

function Tracker:HeroDowned(hero: any, now: number)
	local owner = hero and hero.Owner
	local fight = owner and self.Fights[owner]
	if fight then
		fight.Summary.Downs += 1
		fight.LastEventAt = now
	end
end

-- The mob has a target but no move in reach and is walking after it.
function Tracker:Chase(mob: any, dt: number)
	if dt <= 0 then
		return
	end
	for _, fight in self.Fights do
		if fight.Mob == mob then
			fight.Summary.ChaseSeconds += dt
		end
	end
end

-- Step 9: the mob leapt at a squad that stayed out of reach.
function Tracker:Leap(mob: any, now: number)
	for _, fight in self.Fights do
		if fight.Mob == mob then
			fight.Summary.Leaps += 1
			fight.LastEventAt = now
		end
	end
end

-- Step 9: the mob's enrage started (every hero now takes a flat pulse each second).
function Tracker:Enraged(mob: any, now: number)
	for _, fight in self.Fights do
		if fight.Mob == mob then
			fight.Summary.Enraged = 1
			fight.LastEventAt = now
		end
	end
end

-- The mob gave up (leash, or every hero safe) and walks home. `reason` is kept for future fields.
function Tracker:Reset(mob: any, _reason: string, now: number)
	for _, fight in self.Fights do
		if fight.Mob == mob then
			fight.Summary.Resets += 1
			fight.LastEventAt = now
		end
	end
end

function Tracker:Sanctuary(player: Player, dt: number)
	local fight = self.Fights[player]
	if fight and dt > 0 then
		fight.Summary.SanctuarySeconds += dt
	end
end

function Tracker:MobDied(mob: any, now: number)
	local cleared = {}
	for player, fight in self.Fights do
		if fight.Mob == mob then
			table.insert(cleared, player)
		end
	end
	for _, player in cleared do
		self:Close(player, "clear", now)
	end
end

-- The boss or Alpha gave up and healed (CombatResets): every fight on it ends as "reset".
function Tracker:MobReset(mob: any, now: number)
	local reset = {}
	for player, fight in self.Fights do
		if fight.Mob == mob then
			table.insert(reset, player)
		end
	end
	for _, player in reset do
		self:Close(player, "reset", now)
	end
end

function Tracker:Wipe(player: Player, now: number)
	self:Close(player, "wipe", now)
end

-- `floorOf(player)` is the floor the Master is on (nil when not in the tower).
function Tracker:Sweep(now: number, floorOf: (Player) -> number?)
	local stale = {}
	for player, fight in self.Fights do
		local mob = fight.Mob
		if player.Parent == nil or floorOf(player) ~= fight.Summary.FloorId or now - fight.LastEventAt > Tracker.IDLE_TIMEOUT
			or mob.IsAlive == false then
			table.insert(stale, player)
		end
	end
	for _, player in stale do
		self:Close(player, "abandon", now)
	end
	-- Attempts outlive fights (a cleared or wiped fight leaves its counters), so prune leavers here.
	for player in self.Attempts do
		if player.Parent == nil and not self.Fights[player] then
			self.Attempts[player] = nil
		end
	end
	for action, record in self.Actions do
		if now - record.Start > Tracker.ACTION_TTL then
			self.Actions[action] = nil
		end
	end
end

return Tracker
