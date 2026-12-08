--!strict
-- tests/global-announce.spec.luau
-- Developer announcements to every server (GDD §4.8.2): parsing "Headline | detail", cleaning untrusted
-- MessagingService payloads, the JSON round trip and dropping this server's own echo (GlobalAnnounceRules).

local Rules = require(nodes["ReplicatedStorage.Shared.Util.GlobalAnnounceRules"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

-- A stand-in for HttpService JSON: Encode's table is kept by its string so Decode can hand it back.
local encoded: { [string]: any } = {}
local function encode(value: any): string
	local key = "{json:" .. tostring(value.id) .. "}"
	encoded[key] = value
	return key
end
local function decode(json: string): any
	local value = encoded[json]
	if value == nil then error("bad json") end
	return value
end

test("global-announce: text splits on the first bar, or is all detail", function()
	local h, d = Rules.ParseText("Restart soon | Bank your relics | now")
	assert(h == "Restart soon" and d == "Bank your relics | now", tostring(h) .. " / " .. tostring(d))
	h, d = Rules.ParseText("Double Gold weekend has started")
	assert(h == Rules.DEFAULT_HEADLINE and d == "Double Gold weekend has started")
	h, d = Rules.ParseText("Patch live |")
	assert(h == "Patch live" and d == "", "a headline alone is fine")
	h, d = Rules.ParseText("   |   ")
	assert(h == nil and d == nil, "nothing to show")
	assert(Rules.ParseText(nil) == nil and Rules.ParseText(42) == nil, "non-strings are ignored")
end)

test("global-announce: command arguments drop the alias", function()
	assert(Rules.CommandArgs("/announce Restart soon | Save  ") == "Restart soon | Save")
	assert(Rules.CommandArgs("/announce") == "")
end)

test("global-announce: text is cleaned and cut to length", function()
	assert(Rules.Clean("a\nb\t\tc\0d", 40) == "a b c d", "control characters become single spaces")
	assert(Rules.Clean("\255bad", 40) == nil, "invalid UTF-8 is rejected")
	local long = string.rep("é", Rules.MAX_DETAIL + 20)
	local cut = Rules.Clean(long, Rules.MAX_DETAIL) :: string
	assert(utf8.len(cut) == Rules.MAX_DETAIL, "cut by characters, not bytes")
	local h = Rules.ParseText(string.rep("H", 100) .. "|x")
	assert(#(h :: string) == Rules.MAX_HEADLINE)
end)

test("global-announce: the JSON payload round-trips with its id", function()
	local payload = Rules.Encode({ Id = "abc", Headline = "Restart soon", Detail = "Bank your relics" }, encode) :: string
	local a = Rules.Decode(payload, decode, "fallback") :: Rules.Announcement
	assert(a.Id == "abc" and a.Headline == "Restart soon" and a.Detail == "Bank your relics")
	assert(Rules.Encode({ Id = "x", Headline = "h", Detail = "d" }, function() return string.rep("x", 1200) end) == nil,
		"over the 1 kB message limit is refused")
end)

test("global-announce: untrusted payloads are made safe or ignored", function()
	local a = Rules.Decode("Server restart in 5 minutes | Bank your relics", decode, "plain") :: Rules.Announcement
	assert(a.Id == "plain" and a.Headline == "Server restart in 5 minutes" and a.Detail == "Bank your relics", "Open Cloud plain text")
	assert(Rules.Decode(nil, decode, "f") == nil and Rules.Decode({}, decode, "f") == nil, "non-strings are ignored")
	assert(Rules.Decode("", decode, "f") == nil, "empty is ignored")
	assert(Rules.Decode(string.rep("x", 1100), decode, "f") == nil, "oversized is ignored")
	local odd = Rules.Decode("{not json", decode, "f") :: Rules.Announcement
	assert(odd.Detail == "{not json", "text that only looks like JSON is shown as text")
	encoded["{wrong}"] = { v = 1, h = 7, d = { "x" } }
	assert(Rules.Decode("{wrong}", decode, "f") == nil, "wrong field types leave nothing to show")
	encoded["{noid}"] = { v = 1, d = "Only detail" }
	local noid = Rules.Decode("{noid}", decode, "f") :: Rules.Announcement
	assert(noid.Id == "f" and noid.Headline == Rules.DEFAULT_HEADLINE and noid.Detail == "Only detail")
end)

test("global-announce: the echo of this server's own message is dropped", function()
	local seen = {}
	assert(Rules.Remember(seen, "a") and not Rules.Remember(seen, "a"), "second sight of an id is the echo")
	for i = 1, Rules.SEEN_LIMIT + 5 do Rules.Remember(seen, "id" .. i) end
	assert(#seen == Rules.SEEN_LIMIT, "the list stays bounded")
	assert(Rules.Remember(seen, "a"), "the oldest ids are forgotten")
end)

print(string.format("global-announce: %d tests passed", passed))
