--!strict
-- ReplicatedStorage/Shared/Util/GlobalAnnounceRules.luau
-- Developer announcements to every running server (GDD §4.8.2). Pure: ServerScriptService/Core/GlobalAnnounceService
-- publishes and subscribes on MessagingService and shows each one as a toast on every client (UI/HUDController).
--
-- A message on TOPIC is either the JSON Encode writes ({ v, id, h, d }) or plain text, so an Open Cloud
-- publishMessage call can send "Headline | detail" with no tooling. Everything shown is the developer's own text,
-- so it is not filtered; it is still treated as untrusted input: type-checked, UTF-8 checked, stripped of control
-- characters and cut to length.

local GlobalAnnounceRules = {}

GlobalAnnounceRules.TOPIC = "GlobalAnnounce"
GlobalAnnounceRules.MAX_MESSAGE_BYTES = 1000 -- MessagingService allows 1 kB per message
GlobalAnnounceRules.MAX_HEADLINE = 60
GlobalAnnounceRules.MAX_DETAIL = 200
GlobalAnnounceRules.MAX_ID = 40
GlobalAnnounceRules.DEFAULT_HEADLINE = "Announcement"
GlobalAnnounceRules.TOAST_HOLD = 10 -- seconds the toast stays up (longer than a normal toast)
GlobalAnnounceRules.TOAST_KIND = "ANNOUNCE" -- the SystemToast colour type clients draw as an announcement
GlobalAnnounceRules.COMMAND_COOLDOWN = 3 -- seconds between /announce uses per Master
GlobalAnnounceRules.SEEN_LIMIT = 64 -- ids remembered to drop the echo of this server's own message

export type Announcement = {
	Id: string,
	Headline: string,
	Detail: string,
}

local function trim(s: string): string
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- Valid UTF-8 with control characters (and newlines) turned into spaces and runs of spaces collapsed, cut to
-- `max` characters. Nil when the text is not valid UTF-8.
function GlobalAnnounceRules.Clean(text: any, max: number): string?
	if type(text) ~= "string" or utf8.len(text) == nil then return nil end
	local clean = string.gsub(text, "%c", " ")
	clean = trim((string.gsub(clean, "%s+", " ")))
	local length = utf8.len(clean) :: number
	if length > max then
		clean = trim(string.sub(clean, 1, utf8.offset(clean, max + 1) - 1))
	end
	return clean
end

-- "Headline | detail" or just "detail". The first "|" splits; text with no "|" is the detail under the default
-- headline. Nil when nothing is left to show.
function GlobalAnnounceRules.ParseText(text: any): (string?, string?)
	if type(text) ~= "string" then return nil, nil end
	local head, rest = string.match(text, "^([^|]*)|(.*)$")
	local headline, detail
	if head then
		headline = GlobalAnnounceRules.Clean(head, GlobalAnnounceRules.MAX_HEADLINE)
		detail = GlobalAnnounceRules.Clean(rest, GlobalAnnounceRules.MAX_DETAIL)
	else
		detail = GlobalAnnounceRules.Clean(text, GlobalAnnounceRules.MAX_DETAIL)
	end
	if headline == "" then headline = nil end
	if detail == "" then detail = nil end
	if not headline and not detail then return nil, nil end
	return headline or GlobalAnnounceRules.DEFAULT_HEADLINE, detail or ""
end

-- The text after a chat command's alias ("/announce Restart soon | Save your runs").
function GlobalAnnounceRules.CommandArgs(message: string): string
	return string.match(message, "^%S+%s*(.-)%s*$") or ""
end

-- The payload to publish, or nil if it would not fit. `encode` is HttpService JSONEncode (injectable for tests).
function GlobalAnnounceRules.Encode(announcement: Announcement, encode: (any) -> string): string?
	local ok, json = pcall(encode, { v = 1, id = announcement.Id, h = announcement.Headline, d = announcement.Detail })
	if not ok or type(json) ~= "string" or #json > GlobalAnnounceRules.MAX_MESSAGE_BYTES then return nil end
	return json
end

-- A received MessagingService payload made safe, or nil to ignore it. `decode` turns JSON into a table (HttpService
-- JSONDecode on the server; injectable for tests); `fallbackId` names plain-text messages, which carry no id.
function GlobalAnnounceRules.Decode(data: any, decode: (string) -> any, fallbackId: string): Announcement?
	if type(data) ~= "string" or #data == 0 or #data > GlobalAnnounceRules.MAX_MESSAGE_BYTES then return nil end
	if string.sub(data, 1, 1) == "{" then
		local ok, parsed = pcall(decode, data)
		if ok and type(parsed) == "table" and parsed.v == 1 then
			local headline = GlobalAnnounceRules.Clean(parsed.h, GlobalAnnounceRules.MAX_HEADLINE) or ""
			local detail = GlobalAnnounceRules.Clean(parsed.d, GlobalAnnounceRules.MAX_DETAIL) or ""
			if headline == "" and detail == "" then return nil end
			if headline == "" then headline = GlobalAnnounceRules.DEFAULT_HEADLINE end
			local id = GlobalAnnounceRules.Clean(parsed.id, GlobalAnnounceRules.MAX_ID)
			return { Id = if id and id ~= "" then id else fallbackId, Headline = headline, Detail = detail }
		end
	end
	local headline, detail = GlobalAnnounceRules.ParseText(data)
	if not headline then return nil end
	return { Id = fallbackId, Headline = headline, Detail = detail :: string }
end

-- Records `id` in `seen` (a bounded list, oldest dropped). False when it was already there: the echo of a message
-- this server showed when it published.
function GlobalAnnounceRules.Remember(seen: { string }, id: string): boolean
	if table.find(seen, id) then return false end
	table.insert(seen, id)
	while #seen > GlobalAnnounceRules.SEEN_LIMIT do table.remove(seen, 1) end
	return true
end

return table.freeze(GlobalAnnounceRules)
