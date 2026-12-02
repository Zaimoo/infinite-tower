--!strict
-- ServerScriptService/Combat/CombatTuningService.luau
-- Server reader for the combat switchboard (Shared/Config/CombatTuning; docs/balance/COMBAT_IMPLEMENTATION_PLAN.md §4).
--
-- * Global values come from ConfigService:GetConfigAsync(). Published changes are applied with Refresh() only when
--   CanRefresh() says no boss fight is running, so a fight never changes rules halfway.
-- * Experiments: each player gets one GetConfigForPlayerAsync snapshot at join. Fetching it does not enroll anyone;
--   the first GetValue does. So until Reached(player) is called (the player's first boss or Alpha fight), Get
--   answers from the global values, and only players who meet a boss are enrolled.
-- * Any failure (no ConfigService, nil value, wrong type, out of range) gives the CombatTuning default, which is
--   today's live behaviour. A rejected value is warned about once per key.
-- * In Studio, set values with ConfigService:SetTestingValue(key, value); it fires UpdateAvailable on snapshots.
-- * Keys in CombatTuning.ClientKeys are copied to player attributes for the client.
--
-- The same class reads the economy switchboard (Core/EconomyTuningService): pass `Registry` (a module shaped like
-- CombatTuning), `EnrollAtJoin` (players are enrolled when they join, not at their first boss) and `GlobalTarget`
-- (keys with Scope "Global" never read a player's snapshot and are mirrored to that instance's attributes; `AtStart`
-- ones keep their first loaded value).
local CombatTuning = require(game:GetService("ReplicatedStorage").Shared.Config.CombatTuning)

local Service = {}
Service.__index = Service

export type Deps = {
	ConfigService: any?, -- injected by tests; the real service otherwise
	Registry: any?, -- the key registry; CombatTuning by default
	EnrollAtJoin: boolean?, -- true: a player's own snapshot answers from join (no Reached call needed)
	GlobalTarget: any?, -- Instance that receives the Scope "Global" keys as attributes
	CanRefresh: ((player: Player?) -> boolean)?, -- false while a fight that the refresh would touch is running
	Warn: ((message: string) -> ())?,
}

type PlayerState = {
	Snapshot: any?,
	Pending: boolean,
	Reached: boolean,
	Cache: { [string]: { Value: any } },
}

function Service.new(deps: Deps?): any
	local self = setmetatable({}, Service)
	self.Deps = deps or {}
	self.Global = nil :: any
	self.GlobalPending = false
	self.GlobalCache = {} :: { [string]: { Value: any } }
	self.Players = {} :: { [Player]: PlayerState }
	self.Warned = {} :: { [string]: boolean }
	return self
end

local function configService(self: any): any
	return self.Deps.ConfigService or game:GetService("ConfigService")
end

local function registry(self: any): any
	return self.Deps.Registry or CombatTuning
end

local function specOf(self: any, key: string): any
	local spec = registry(self).Keys[key]
	assert(spec, "Unknown " .. (registry(self).NAME or "CombatTuning") .. " key " .. tostring(key))
	return spec
end

-- Clears cached global values, except AtStart keys that already have one.
local function clearGlobalCache(self: any)
	for key in self.GlobalCache do
		local spec = registry(self).Keys[key]
		if not (spec and spec.AtStart) then
			self.GlobalCache[key] = nil
		end
	end
end

local function warnOnce(self: any, key: string, message: string)
	if self.Warned[key] then return end
	self.Warned[key] = true
	local sink = self.Deps.Warn or warn
	sink("[" .. (registry(self).NAME or "CombatTuning") .. "] " .. message)
end

local function canRefresh(self: any, player: Player?): boolean
	local check = self.Deps.CanRefresh
	if not check then return true end
	local ok, result = pcall(check, player)
	return ok and result == true
end

local function read(snapshot: any, key: string): any
	local ok, value = pcall(function()
		return snapshot:GetValue(key)
	end)
	return if ok then value else nil
end

local function onUpdate(snapshot: any, callback: () -> ())
	pcall(function()
		snapshot.UpdateAvailable:Connect(callback)
	end)
end

-- Yields. Returns false (and keeps the defaults) when configs cannot be read.
function Service:LoadGlobal(): boolean
	local ok, snapshot = pcall(function()
		return configService(self):GetConfigAsync()
	end)
	if not ok or snapshot == nil then
		warnOnce(self, "<global>", "ConfigService unavailable; using defaults (" .. tostring(snapshot) .. ")")
		self:PublishGlobal()
		return false
	end
	self.Global = snapshot
	clearGlobalCache(self)
	onUpdate(snapshot, function()
		self.GlobalPending = true
		self:Step()
	end)
	self:PublishGlobal()
	for player in self.Players do
		self:Publish(player)
	end
	return true
end

-- Yields. Fetching the player's snapshot does not enroll them in any experiment.
function Service:AddPlayer(player: Player)
	local state: PlayerState = { Snapshot = nil, Pending = false, Reached = self.Deps.EnrollAtJoin == true, Cache = {} }
	self.Players[player] = state
	local ok, snapshot = pcall(function()
		return configService(self):GetConfigForPlayerAsync(player)
	end)
	if self.Players[player] ~= state then
		return -- left while the snapshot loaded
	end
	if ok and snapshot ~= nil then
		state.Snapshot = snapshot
		onUpdate(snapshot, function()
			state.Pending = true
			self:Step()
		end)
	end
	self:Publish(player)
end

-- True once the player's experiment snapshot has loaded (it may never load: callers time out).
function Service:HasSnapshot(player: Player): boolean
	local state = self.Players[player]
	return state ~= nil and state.Snapshot ~= nil
end

function Service:RemovePlayer(player: Player)
	self.Players[player] = nil
end

-- The player reached their first boss or Alpha fight: from now on their own snapshot answers, which enrolls them
-- in any experiment on the keys that are read.
function Service:Reached(player: Player)
	local state = self.Players[player]
	if not state or state.Reached then return end
	state.Reached = true
	table.clear(state.Cache)
	self:Publish(player)
end

function Service:Get(key: string, player: Player?): any
	local spec = specOf(self, key)
	local raw: any = nil
	local state = if player and spec.Scope ~= "Global" then self.Players[player] else nil
	if state and state.Reached and state.Snapshot then
		local cached = state.Cache[key]
		if not cached then
			cached = { Value = read(state.Snapshot, key) }
			state.Cache[key] = cached
		end
		raw = cached.Value
	elseif self.Global then
		local cached = self.GlobalCache[key]
		if not cached then
			cached = { Value = read(self.Global, key) }
			self.GlobalCache[key] = cached
		end
		raw = cached.Value
	end
	local value, accepted = registry(self).Sanitize(key, raw)
	if not accepted then
		warnOnce(self, key, string.format("%s = %s rejected; using default %s", key, tostring(raw), tostring(value)))
	end
	return value
end

-- Copies the client keys to the player's attributes.
function Service:Publish(player: Player)
	local reg = registry(self)
	for _, key in reg.ClientKeys do
		pcall(function()
			player:SetAttribute(reg.AttributeName(key), self:Get(key, player))
		end)
	end
end

-- Mirrors every Scope "Global" key to GlobalTarget's attributes (no-op without a target).
function Service:PublishGlobal()
	local target = self.Deps.GlobalTarget
	if not target then return end
	local reg = registry(self)
	for key, spec in reg.Keys do
		if spec.Scope == "Global" then
			pcall(function()
				target:SetAttribute(reg.AttributeName(key), self:Get(key))
			end)
		end
	end
end

-- Applies published config changes that were held back while fights were running. Cheap; call it every tick.
function Service:Step()
	if self.GlobalPending and self.Global and canRefresh(self, nil) then
		self.GlobalPending = false
		pcall(function()
			self.Global:Refresh()
		end)
		clearGlobalCache(self)
		self:PublishGlobal()
		for player in self.Players do
			self:Publish(player)
		end
	end
	for player, state in self.Players do
		if state.Pending and state.Snapshot and canRefresh(self, player) then
			state.Pending = false
			pcall(function()
				state.Snapshot:Refresh()
			end)
			table.clear(state.Cache)
			self:Publish(player)
		end
	end
end

-- The server's shared instance. CombatSimulation starts it once at boot.
local shared: any = nil
function Service.Shared(): any
	if not shared then
		shared = Service.new()
	end
	return shared
end

function Service.Start(deps: Deps?): any
	return Service.StartInstance(Service.Shared(), deps)
end

-- Starts any instance: tracks players and loads the global config. Idempotent.
function Service.StartInstance(self: any, deps: Deps?): any
	if self.Started then return self end
	self.Started = true
	if deps then
		for k, v in deps :: any do
			self.Deps[k] = v
		end
	end
	local Players = game:GetService("Players")
	Players.PlayerAdded:Connect(function(player)
		self:AddPlayer(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		self:RemovePlayer(player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(self.AddPlayer, self, player)
	end
	task.spawn(self.LoadGlobal, self)
	return self
end

return Service
