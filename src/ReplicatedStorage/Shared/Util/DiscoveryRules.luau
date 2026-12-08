--!strict
-- ReplicatedStorage/Shared/Util/DiscoveryRules.luau
-- The discovery Codex (docs/summon-ceremony-plan.md §PR 1, GDD §4.2): every hero and weapon template this Master
-- has ever owned. "First discovery" (the NEW badge and the big arrival cinematic) is decided against the Codex, not
-- the current roster, because synthesis and auto-feed consume duplicates and a roster check would repeat NEW.
-- Pure: the server owns profile.Codex, the client only reads it to count the Hero Index.

local DiscoveryRules = {}

export type Kind = "Heroes" | "Artifacts"
export type Codex = { Heroes: { [string]: boolean }, Artifacts: { [string]: boolean } }

local KINDS: { Kind } = { "Heroes", "Artifacts" }

local function cleanSet(value: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if type(value) ~= "table" then
		return out
	end
	for k, v in pairs(value) do
		if type(k) == "string" and v == true then
			out[k] = true
		end
	end
	return out
end

-- Repairs profile.Codex into { Heroes = { [templateId] = true }, Artifacts = { ... } }. Keeps every valid entry.
function DiscoveryRules.EnsureCodex(profile: any): Codex
	local raw = if type(profile.Codex) == "table" then profile.Codex else {}
	local codex: Codex = { Heroes = cleanSet(raw.Heroes), Artifacts = cleanSet(raw.Artifacts) }
	profile.Codex = codex
	return codex
end

-- Adds every template in profile.Heroes and profile.Artifacts. Idempotent; returns how many were added.
function DiscoveryRules.Seed(profile: any): number
	local codex = DiscoveryRules.EnsureCodex(profile)
	local added = 0
	for _, kind in KINDS do
		local roster = profile[kind]
		if type(roster) == "table" then
			local set = codex[kind]
			for _, entry in pairs(roster) do
				local id = type(entry) == "table" and entry.TemplateId
				if type(id) == "string" and not set[id] then
					set[id] = true
					added += 1
				end
			end
		end
	end
	return added
end

-- Marks the first item of each template that is not yet in the Codex, then records it. Returns { [uuid] = true }.
-- Two copies of a new template in one batch: only the first is new.
function DiscoveryRules.Record(profile: any, kind: Kind, items: { any }?): { [string]: boolean }
	local codex = DiscoveryRules.EnsureCodex(profile)
	local set = codex[kind]
	local firsts: { [string]: boolean } = {}
	if type(items) ~= "table" then
		return firsts
	end
	for _, item in ipairs(items) do
		if type(item) == "table" and type(item.TemplateId) == "string" and not set[item.TemplateId] then
			set[item.TemplateId] = true
			if type(item.UUID) == "string" then
				firsts[item.UUID] = true
			end
		end
	end
	return firsts
end

function DiscoveryRules.Has(codex: any, kind: Kind, templateId: string?): boolean
	if type(codex) ~= "table" or type(templateId) ~= "string" then
		return false
	end
	local set = codex[kind]
	return type(set) == "table" and set[templateId] == true
end

-- How many of `templateIds` the Codex holds (Hero Index "Collected X / Y").
function DiscoveryRules.Count(codex: any, kind: Kind, templateIds: { string }): number
	local n = 0
	for _, id in templateIds do
		if DiscoveryRules.Has(codex, kind, id) then
			n += 1
		end
	end
	return n
end

return DiscoveryRules
