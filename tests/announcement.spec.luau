--!strict
-- tests/announcement.spec.luau
-- The "What's next?" board and the one-time update alert (GDD §4.8.1): config sanitizing, board and alert wording,
-- who gets the alert and when, the client's acknowledgement, the live config reader, and the v17 save migration.

local Config = require(nodes["ReplicatedStorage.Shared.Config.AnnouncementConfig"])
local Rules = require(nodes["ReplicatedStorage.Shared.Util.AnnouncementRules"])
local NewsRules = require(nodes["ReplicatedStorage.Shared.Util.NewsRules"])
local Service = require(nodes["ServerScriptService.Combat.CombatTuningService"])
local Migrations = require(nodes["ServerScriptService.Core.ProfileMigrations"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function reader(values: { [string]: any }): (key: string) -> any
	return function(key: string): any
		return (Config.Sanitize(key, values[key]))
	end
end

test("announcement: every default passes its own sanitizer and is a global key", function()
	for key, spec in Config.Keys do
		local value, ok = Config.Sanitize(key, spec.Default)
		assert(ok and value == spec.Default, key .. " default must sanitize to itself")
		assert(spec.Scope == "Global", key .. " is global")
		assert(string.sub(key, 1, 9) == "Announce_", key .. " keeps the Announce_ prefix in the universe's configs")
		assert(Config.AttributeName(key) == key)
	end
	assert(#Config.ClientKeys == 0)
	local a = Rules.Current(reader({}))
	assert(a.Visible and a.AlertEnabled and a.UpdateId ~= "", "the board and alert are on out of the box")
	assert(#a.Features >= 2 and #a.Features <= Rules.MAX_FEATURES, "two or three default features")
end)

test("announcement: bad config values fall back, strings are trimmed and capped", function()
	assert(select(1, Config.Sanitize("Announce_Visible", "false")) == true, "a string for a boolean")
	assert(select(2, Config.Sanitize("Announce_Visible", "false")) == false, "and is reported")
	assert(select(1, Config.Sanitize("Announce_Headline", 42)) == Config.Default("Announce_Headline"))
	assert(select(1, Config.Sanitize("Announce_Headline", "  Big news  ")) == "Big news")
	local long = string.rep("a", 200)
	local cut = Config.Sanitize("Announce_Headline", long)
	assert(#cut == Config.Keys.Announce_Headline.MaxLength, "cut to MaxLength")
	assert(select(1, Config.Sanitize("Announce_Headline", "\255\254")) == Config.Default("Announce_Headline"), "invalid UTF-8")
	local accented = Config.Sanitize("Announce_Window", string.rep("é", 40))
	assert(utf8.len(accented) == Config.Keys.Announce_Window.MaxLength, "cut by characters, not bytes")
end)

test("announcement: features split on | and newlines, blanks dropped, three at most", function()
	local f = Rules.SplitFeatures(" One | |Two\nThree|Four")
	assert(#f == 3 and f[1] == "One" and f[2] == "Two" and f[3] == "Three")
	assert(#Rules.SplitFeatures("") == 0)
end)

test("announcement: board lines and alert text", function()
	local a = Rules.Current(reader({ Announce_Headline = "Winter is coming", Announce_Features = "Frost biome|Ice heroes", Announce_Window = "Mid-December" }))
	local headline, features, window = Rules.BoardLines(a)
	assert(headline == "Winter is coming" and #features == 2 and window == "Coming Mid-December")
	local h, d = Rules.AlertText(a)
	assert(h == "What's next: Winter is coming", h)
	assert(d == "Frost biome · Ice heroes · Mid-December", d)
	local custom = Rules.Current(reader({ Announce_AlertHeadline = "Update 1.4 is live", Announce_AlertDetail = "See the board by your chest" }))
	h, d = Rules.AlertText(custom)
	assert(h == "Update 1.4 is live" and d == "See the board by your chest")
	assert(select(3, Rules.BoardLines(Rules.Current(reader({})))) == nil, "no window line by default")
end)

test("announcement: the alert goes once per UpdateId, to returning Masters only", function()
	local a = Rules.Current(reader({ Announce_UpdateId = "v2" }))
	assert(Rules.AlertDue(a, "", true) and Rules.AlertDue(a, "v1", true))
	assert(not Rules.AlertDue(a, "v2", true), "already seen")
	assert(not Rules.AlertDue(a, "", false), "still in the first-session guide")
	assert(not Rules.AlertDue(Rules.Current(reader({ Announce_UpdateId = "v2", Announce_AlertEnabled = false })), "", true), "alert off")
	assert(not Rules.AlertDue(Rules.Current(reader({ Announce_UpdateId = "" })), "", true), "no id, no alert")
	assert(Rules.Eligible({ HighestClearedFloor = 1 }))
	assert(not Rules.Eligible({ HighestClearedFloor = 0, Onboarding = { Guide = { Enabled = true } } }))
	assert(Rules.Eligible({ HighestClearedFloor = 0, Onboarding = { Guide = { Enabled = false } } }), "guide off")
	assert(not Rules.Eligible(nil))
end)

test("announcement: only the live id is accepted as seen", function()
	local a = Rules.Current(reader({ Announce_UpdateId = "v2" }))
	assert(Rules.ValidSeen(a, "v2"))
	assert(not Rules.ValidSeen(a, "v1") and not Rules.ValidSeen(a, 2) and not Rules.ValidSeen(a, ""))
	assert(not Rules.ValidSeen(a, string.rep("x", 500)))
end)

test("announcement: the alert carries the window's content", function()
	local item = Rules.AlertItem(Rules.Current(reader({
		Announce_UpdateId = "v3", Announce_AlertHeadline = "Hello", Announce_AlertDetail = "Two sentences of news.",
		Announce_Features = "A|B", Announce_Window = "Soon", Announce_BannerImage = "12345",
	})))
	assert(item.Kind == "UPDATE" and item.UpdateId == "v3" and NewsRules.Kinds.UPDATE ~= nil)
	assert(item.Title == "Hello" and item.Body == "Two sentences of news." and item.Window == "Coming Soon")
	assert(#item.Features == 2 and item.BannerImage == "rbxassetid://12345")
	local headline, detail = NewsRules.Format(item :: any)
	assert(headline == "Hello" and #detail > 0, "it still reads as one line")
	local plain = Rules.AlertItem(Rules.Current(reader({ Announce_Headline = "Board headline" })))
	assert(plain.Title == "Board headline" and plain.Body == "" and plain.Window == "" and plain.BannerImage == "")
end)

test("announcement: banner image ids are normalized, anything else draws the built-in banner", function()
	assert(Rules.BannerImage("rbxassetid://987") == "rbxassetid://987")
	assert(Rules.BannerImage("987") == "rbxassetid://987")
	assert(Rules.BannerImage("http://www.roblox.com/asset/?id=987") == "rbxassetid://987")
	assert(Rules.BannerImage("https://example.com/x.png") == "")
	assert(Rules.BannerImage("rbxassetid://12abc") == "" and Rules.BannerImage("") == "")
end)

test("announcement: configs are read live and mirrored to attributes", function()
	local listeners = {}
	local snap: any = { Values = { Announce_Headline = "From the Creator Hub" }, Next = nil }
	function snap:GetValue(key) return self.Values[key] end
	function snap:Refresh() if self.Next then self.Values = self.Next; self.Next = nil end end
	snap.UpdateAvailable = { Connect = function(_, fn) table.insert(listeners, fn) end }
	local target: any = { Attributes = {} }
	function target:SetAttribute(k, v) self.Attributes[k] = v end
	local s = Service.new({
		ConfigService = { GetConfigAsync = function() return snap end },
		Registry = Config,
		GlobalTarget = target,
		Warn = function() end,
	})
	s:PublishGlobal()
	assert(target.Attributes.Announce_Headline == Config.Default("Announce_Headline"), "defaults before configs load")
	assert(s:LoadGlobal())
	assert(target.Attributes.Announce_Headline == "From the Creator Hub")
	assert(target.Attributes.Announce_Visible == true, "unset keys keep their default")
	snap.Next = { Announce_Headline = "Changed live", Announce_Visible = false }
	for _, fn in listeners do fn() end
	assert(target.Attributes.Announce_Headline == "Changed live" and target.Attributes.Announce_Visible == false, "a publish applies straight away")
end)

test("announcement: v17 gives older saves an empty LastSeenUpdateId", function()
	assert(Migrations.CurrentSchema >= 17)
	local old: any = { SchemaVersion = 16 }
	Migrations.ToV17(old)
	assert(old.LastSeenUpdateId == "" and old.SchemaVersion == 17)
	local kept: any = { SchemaVersion = 16, LastSeenUpdateId = "v1" }
	Migrations.ToV17(kept)
	assert(kept.LastSeenUpdateId == "v1", "a value already there is kept")
end)

print(string.format("announcement.spec: %d passed", passed))
