--!strict
-- DiscoveryRules (the per-profile Codex behind NEW badges and "Collected X / Y") and the v18 migration.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local DiscoveryRules = require(ReplicatedStorage.Shared.Util.DiscoveryRules)
local ProfileMigrations = require(ServerScriptService.Core.ProfileMigrations)

local function check(cond: any, label: string)
	if not cond then
		error("[FAIL] discovery-rules: " .. label)
	end
end

-- Seeding from the roster is idempotent.
do
	local profile: any = {
		Heroes = { a = { TemplateId = "hero_han" }, b = { TemplateId = "hero_han" }, c = { TemplateId = "hero_jenna" } },
		Artifacts = { x = { TemplateId = "art_one" } },
	}
	check(DiscoveryRules.Seed(profile) == 3, "seed adds each distinct template once")
	check(DiscoveryRules.Seed(profile) == 0, "seed is idempotent")
	check(DiscoveryRules.Has(profile.Codex, "Heroes", "hero_han"), "seeded hero present")
	check(DiscoveryRules.Has(profile.Codex, "Artifacts", "art_one"), "seeded artifact present")
	check(not DiscoveryRules.Has(profile.Codex, "Heroes", "art_one"), "kinds are separate")
end

-- Two copies of a new template in one 10x: only the first is a first discovery.
do
	local profile: any = { Heroes = {}, Artifacts = {} }
	local firsts = DiscoveryRules.Record(profile, "Heroes", {
		{ UUID = "u1", TemplateId = "hero_edis" },
		{ UUID = "u2", TemplateId = "hero_edis" },
		{ UUID = "u3", TemplateId = "hero_han" },
	})
	check(firsts.u1 == true, "first copy is new")
	check(firsts.u2 == nil, "second copy in the same batch is not new")
	check(firsts.u3 == true, "another new template is new")
	local again = DiscoveryRules.Record(profile, "Heroes", { { UUID = "u4", TemplateId = "hero_edis" } })
	check(next(again) == nil, "a later batch does not rediscover")
end

-- A template fed away and pulled again is not new: the Codex outlives the roster.
do
	local profile: any = { Heroes = { h = { TemplateId = "hero_rook" } }, Artifacts = {} }
	DiscoveryRules.Seed(profile)
	profile.Heroes = {}
	local firsts = DiscoveryRules.Record(profile, "Heroes", { { UUID = "n1", TemplateId = "hero_rook" } })
	check(firsts.n1 == nil, "fed-away template stays discovered")
end

-- A damaged Codex is repaired, keeping valid entries.
do
	local profile: any = { Codex = { Heroes = { hero_han = true, [5] = true, bad = "yes" }, Artifacts = "oops" } }
	local codex = DiscoveryRules.EnsureCodex(profile)
	check(codex.Heroes.hero_han == true, "valid entry kept")
	check(codex.Heroes.bad == nil, "non-true value dropped")
	check(type(codex.Artifacts) == "table" and next(codex.Artifacts) == nil, "non-table kind replaced")
	local junk: any = { Codex = 42 }
	check(type(DiscoveryRules.EnsureCodex(junk).Heroes) == "table", "non-table codex replaced")
	check(DiscoveryRules.Record(junk, "Artifacts", nil) ~= nil, "nil items is safe")
end

-- Count for the Hero Index.
do
	local codex = { Heroes = { a = true, b = true }, Artifacts = {} }
	check(DiscoveryRules.Count(codex, "Heroes", { "a", "b", "c" }) == 2, "count")
	check(DiscoveryRules.Count(nil, "Heroes", { "a" }) == 0, "nil codex counts zero")
end

-- v18 migration seeds from the roster before any Record call, once.
do
	local profile: any = {
		SchemaVersion = 17,
		Heroes = { h1 = { TemplateId = "hero_han", Level = 1, Stars = 1 } },
		Artifacts = { a1 = { TemplateId = "art_one", Star = 1, Rarity = 1 } },
		Facilities = {},
	}
	ProfileMigrations.Run(profile)
	check(profile.SchemaVersion >= 18, "schema reaches v18")
	check(ProfileMigrations.CurrentSchema >= 18, "current schema is at least v18")
	check(DiscoveryRules.Has(profile.Codex, "Heroes", "hero_han"), "v18 seeds heroes")
	check(DiscoveryRules.Has(profile.Codex, "Artifacts", "art_one"), "v18 seeds artifacts")
	ProfileMigrations.Run(profile)
	check(DiscoveryRules.Has(profile.Codex, "Heroes", "hero_han"), "re-running keeps the Codex")
end

print("[PASS] discovery-rules")
